defmodule Regents.Autolaunch.Bid.Checks.VerifiedWalletOwner do
  @moduledoc false
  use Ash.Policy.FilterCheck
  alias Regents.Account.Accounts
  alias Regents.Account.Accounts.VerifiedSession
  alias Regents.Account.Actors.{Agent, Human, System}

  @wallet ~r/\A0x[0-9a-fA-F]{40}\z/
  @impl true
  def describe(_opts), do: "bid belongs to one of the signed-in human's verified wallets"

  @impl true
  def filter(%Human{} = actor, _context, _opts) do
    case Accounts.get_human_account(actor.human_account_id, actor: actor) do
      {:ok, %{} = account} -> owned_by(account)
      _unread -> false
    end
  end

  def filter(%Agent{privy_user_id: privy_user_id, human_account_id: id}, _context, _opts) do
    case Accounts.get_by_privy_did(privy_user_id, actor: %System{}) do
      {:ok, %{id: ^id} = account} -> owned_by(account)
      _unread_or_another_account -> false
    end
  end

  def filter(_actor, _context, _opts), do: false

  defp owned_by(account) do
    with true <- VerifiedSession.current?(account),
         wallets when wallets != [] <- verified_wallets(account) do
      expr(string_downcase(owner_address) in ^wallets)
    else
      _ -> false
    end
  end

  defp verified_wallets(account) do
    account.wallet_addresses
    |> Enum.map(&normalize_wallet/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
  end

  defp normalize_wallet(wallet) when is_binary(wallet) do
    wallet = String.trim(wallet)
    if Regex.match?(@wallet, wallet), do: String.downcase(wallet)
  end

  defp normalize_wallet(_wallet), do: nil
end

defmodule Regents.Autolaunch.Bid.Changes.NormalizeOwnerAddress do
  @moduledoc false
  use Ash.Resource.Change

  @impl true
  def change(changeset, _opts, _context) do
    case Ash.Changeset.get_attribute(changeset, :owner_address) do
      address when is_binary(address) ->
        Ash.Changeset.change_attribute(changeset, :owner_address, String.downcase(address))

      _address ->
        changeset
    end
  end
end

defmodule Regents.Autolaunch.Bid do
  @moduledoc false
  alias Regents.Autolaunch.BidIdentity

  @statuses [:active, :returnable, :awaiting_claim, :claimable, :returned, :claimed]
  @type status :: :active | :returnable | :awaiting_claim | :claimable | :returned | :claimed
  @rank %{active: 0, returnable: 1, returned: 2, awaiting_claim: 3, claimable: 4, claimed: 5}
  @str100 [max_length: 100, trim?: true]
  @addr [min_length: 42, max_length: 42, match: ~r/\A0x[0-9a-fA-F]{40}\z/]

  def forward?(current, next), do: @rank[next] > @rank[current]

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    notifiers: [Ash.Notifier.PubSub]

  postgres do
    table "bids"
    schema("autolaunch_app")
    repo(Regents.Repo)

    check_constraints do
      check_constraint(:status, "bids_status_known",
        check:
          "status IN ('active', 'returnable', 'awaiting_claim', 'claimable', 'returned', 'claimed')",
        message: "is not a bid status"
      )
    end

    custom_indexes do
      index([:owner_address])
      index([:auction_id])
      index([:status])
    end
  end

  actions do
    read :mine, prepare: build(sort: [inserted_at: :desc, id: :desc], load: [:auction, :token])

    read :mine_by_wallets do
      argument :wallet_addresses, {:array, :string}, allow_nil?: false
      filter expr(owner_address in ^arg(:wallet_addresses))
      prepare build(sort: [inserted_at: :desc, id: :desc], load: [:auction, :token])
    end

    read :to_settle_by_wallets do
      argument :wallet_addresses, {:array, :string}, allow_nil?: false

      filter expr(
               owner_address in ^arg(:wallet_addresses) and status in [:returnable, :claimable]
             )

      prepare build(sort: [inserted_at: :desc, id: :desc], load: [:auction, :token])
    end

    read :agent_mine_by_wallet do
      argument :wallet_address, :string, allow_nil?: false
      filter expr(owner_address == ^arg(:wallet_address))
      prepare build(sort: [inserted_at: :desc, id: :desc], load: [:auction, :token])
    end

    read :owned_by_bid_id do
      get? true
      argument :bid_id, :string, allow_nil?: false, constraints: BidIdentity.constraints()
      filter expr(bid_id == ^arg(:bid_id))
      prepare build(load: [:auction, :token])
    end

    read :agent_by_bid_id do
      get? true
      argument :bid_id, :string, allow_nil?: false, constraints: BidIdentity.constraints()
      filter expr(bid_id == ^arg(:bid_id))
      prepare build(load: [:auction])
    end

    read :by_id do
      get? true
      argument :id, :uuid, allow_nil?: false
      filter expr(id == ^arg(:id))
    end

    create :project_lab do
      accept [
        :bid_id,
        :auction_id,
        :owner_address,
        :amount,
        :max_price,
        :current_clearing_price,
        :estimated_tokens_if_end_now,
        :status,
        :exited_at,
        :claimed_at,
        :auction_address,
        :onchain_bid_id,
        :currency_refunded,
        :tokens_filled,
        :tokens_claimed
      ]

      change Regents.Autolaunch.Bid.Changes.NormalizeOwnerAddress
      upsert? true
      upsert_identity :unique_bid_id

      upsert_fields [
        :auction_id,
        :owner_address,
        :amount,
        :max_price,
        :current_clearing_price,
        :estimated_tokens_if_end_now,
        :status,
        :exited_at,
        :claimed_at,
        :auction_address,
        :onchain_bid_id,
        :currency_refunded,
        :tokens_filled,
        :tokens_claimed
      ]
    end

    create :record_from_chain do
      accept [
        :bid_id,
        :auction_id,
        :owner_address,
        :amount,
        :max_price,
        :auction_address,
        :onchain_bid_id
      ]

      change Regents.Autolaunch.Bid.Changes.NormalizeOwnerAddress
      upsert? true
      upsert_identity :unique_bid_id

      upsert_fields [
        :auction_id,
        :owner_address,
        :amount,
        :max_price,
        :auction_address,
        :onchain_bid_id
      ]

      emit Regents.Autolaunch.Signals, :bid_recorded,
        dynamic?: true,
        description: "Only when this write saved the bid."

      change after_action(fn cs, bid, _ ->
               if Ash.Resource.get_metadata(bid, :upsert_action) == :insert do
                 with :ok <-
                        Ash.Signals.emit(cs, Regents.Autolaunch.Signals, :bid_recorded, %{
                          position_id: bid.id
                        }),
                      do: {:ok, bid}
               else
                 {:ok, bid}
               end
             end)
    end
  end

  policies do
    policy action([:agent_mine_by_wallet, :agent_by_bid_id]) do
      authorize_if {RegentAgents.Checks.Paired, repo: Regents.Repo}
    end

    policy action([:agent_mine_by_wallet, :agent_by_bid_id]) do
      authorize_if Regents.Autolaunch.Bid.Checks.VerifiedWalletOwner
    end

    policy action([:mine, :mine_by_wallets, :to_settle_by_wallets, :owned_by_bid_id]) do
      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.Human)
    end

    policy action([:mine, :mine_by_wallets, :to_settle_by_wallets, :owned_by_bid_id]) do
      authorize_if Regents.Autolaunch.Bid.Checks.VerifiedWalletOwner
    end

    policy action([:project_lab, :record_from_chain, :by_id]) do
      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.System)
    end
  end

  pub_sub do
    module Phoenix.PubSub
    name Regents.PubSub
    transform fn n -> {:autolaunch_bid_changed, n.data.bid_id} end
    publish :project_lab, ["wallet_bids", :owner_address]
    publish :record_from_chain, ["wallet_bids", :owner_address]
  end

  def subscribe_wallet("0x" <> _ = wallet),
    do: Phoenix.PubSub.subscribe(Regents.PubSub, "wallet_bids:" <> wallet)

  attributes do
    uuid_primary_key :id, public?: false

    attribute :bid_id, :string,
      allow_nil?: false,
      public?: true,
      constraints: BidIdentity.constraints()

    attribute :owner_address, :string, allow_nil?: false, public?: true, constraints: @addr

    attribute :amount, :string,
      allow_nil?: false,
      public?: true,
      constraints: [min_length: 1, max_length: 100, trim?: true]

    attribute :max_price, :string, public?: true, constraints: @str100
    attribute :current_clearing_price, :string, public?: true, constraints: @str100
    attribute :estimated_tokens_if_end_now, :string, public?: true, constraints: @str100

    attribute :status, :atom,
      allow_nil?: false,
      public?: true,
      default: :active,
      constraints: [one_of: @statuses]

    attribute :exited_at, :utc_datetime_usec, public?: true
    attribute :claimed_at, :utc_datetime_usec, public?: true
    attribute :auction_address, :string, public?: true, constraints: @addr

    attribute :onchain_bid_id, :string,
      public?: true,
      constraints: [min_length: 1, max_length: 78, trim?: true, match: ~r/\A\d+\z/]

    attribute :currency_refunded, :string, public?: true, constraints: @str100
    attribute :tokens_filled, :string, public?: true, constraints: @str100
    attribute :tokens_claimed, :string, public?: true, constraints: @str100
    timestamps()
  end

  relationships do
    belongs_to :auction, Regents.Autolaunch.Auction,
      allow_nil?: false,
      attribute_public?: true,
      read_action: :listed

    has_one :token, Regents.Autolaunch.Token,
      source_attribute: :auction_id,
      destination_attribute: :auction_id
  end

  identities do
    identity :unique_bid_id, [:bid_id]
  end
end
