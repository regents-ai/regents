defmodule Regents.Autolaunch.Bid.Checks.VerifiedWalletOwner do
  @moduledoc false
  use Ash.Policy.FilterCheck
  alias Regents.Account.Accounts
  alias Regents.Account.Accounts.VerifiedSession
  alias Regents.Account.Actors.{Agent, Human, System}

  @wallet ~r/\A0x[0-9a-fA-F]{40}\z/
  @impl true
  def describe(_), do: "bid belongs to one of the signed-in human's verified wallets"

  @impl true
  def filter(%Human{} = actor, _, _) do
    case Accounts.get_human_account(actor.human_account_id, actor: actor) do
      {:ok, %{} = a} -> owned_by(a)
      _ -> false
    end
  end

  def filter(%Agent{privy_user_id: did, human_account_id: id}, _, _) do
    case Accounts.get_by_privy_did(did, actor: %System{}) do
      {:ok, %{id: ^id} = a} -> owned_by(a)
      _ -> false
    end
  end

  def filter(_, _, _), do: false

  defp owned_by(account) do
    with true <- VerifiedSession.current?(account),
         ws when ws != [] <- verified_wallets(account) do
      expr(string_downcase(owner_address) in ^ws)
    else
      _ -> false
    end
  end

  defp verified_wallets(account),
    do:
      account.wallet_addresses
      |> Enum.map(&normalize_wallet/1)
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()

  defp normalize_wallet(w) when is_binary(w) do
    w = String.trim(w)
    if Regex.match?(@wallet, w), do: String.downcase(w)
  end

  defp normalize_wallet(_), do: nil
end

defmodule Regents.Autolaunch.Bid.Changes.NormalizeOwnerAddress do
  @moduledoc false
  use Ash.Resource.Change

  @impl true
  def change(cs, _, _) do
    case Ash.Changeset.get_attribute(cs, :owner_address) do
      a when is_binary(a) ->
        Ash.Changeset.change_attribute(cs, :owner_address, String.downcase(a))

      _ ->
        cs
    end
  end
end

defmodule Regents.Autolaunch.Bid do
  @moduledoc false
  alias Regents.Account.Actors.{Human, System}
  alias Regents.Autolaunch.{Auction, Signals, Token}
  alias Regents.Autolaunch.Bid.Changes.NormalizeOwnerAddress
  alias Regents.Autolaunch.Bid.Checks.VerifiedWalletOwner

  @statuses ~w(active returnable awaiting_claim claimable returned claimed)a
  @transitions %{
    active: [:returnable, :returned, :awaiting_claim, :claimable, :claimed],
    returnable: [:returned, :awaiting_claim, :claimable, :claimed],
    awaiting_claim: [:claimable, :claimed],
    claimable: [:claimed],
    returned: [],
    claimed: []
  }
  @terminal_statuses [:returned, :claimed]
  @active_next Enum.map(@transitions.active, &Atom.to_string/1)
  @returnable_next Enum.map(@transitions.returnable, &Atom.to_string/1)
  @awaiting_claim_next Enum.map(@transitions.awaiting_claim, &Atom.to_string/1)
  @claimable_next Enum.map(@transitions.claimable, &Atom.to_string/1)
  @str100 [max_length: 100, trim?: true]
  @amt [min_length: 1, max_length: 100, trim?: true]
  @addr [min_length: 42, max_length: 42, match: ~r/\A0x[0-9a-fA-F]{40}\z/]
  @bid_num [min_length: 1, max_length: 78, trim?: true, match: ~r/\A\d+\z/]
  @id_re ~r/\A[a-zA-Z0-9][a-zA-Z0-9._:-]{0,127}\z/
  @id_constraints [min_length: 1, max_length: 128, trim?: false, match: @id_re]
  @proj_upsert ~w(auction_id owner_address amount max_price current_clearing_price estimated_tokens_if_end_now status exited_at claimed_at auction_address onchain_bid_id currency_refunded tokens_filled tokens_claimed)a
  @chain_upsert ~w(auction_id owner_address amount max_price auction_address onchain_bid_id)a
  @human_reads ~w(mine mine_by_wallets to_settle_by_wallets owned_by_bid_id)a

  def forward?(current, next), do: next in Map.get(@transitions, current, [])
  def terminal?(status), do: status in @terminal_statuses
  def terminal_statuses, do: @terminal_statuses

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
    read :mine,
      do: prepare(build(sort: [inserted_at: :desc, id: :desc], load: [:auction, :token]))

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
      argument :bid_id, :string, allow_nil?: false, constraints: @id_constraints
      filter expr(bid_id == ^arg(:bid_id))
      prepare build(load: [:auction, :token])
    end

    read :agent_by_bid_id do
      get? true
      argument :bid_id, :string, allow_nil?: false, constraints: @id_constraints
      filter expr(bid_id == ^arg(:bid_id))
      prepare build(load: [:auction])
    end

    create :project_lab do
      accept [:bid_id | @proj_upsert]
      change NormalizeOwnerAddress
      upsert? true
      upsert_identity :unique_bid_id
      upsert_fields @proj_upsert

      upsert_condition expr(
                         upsert_conflict(:status) == status or
                           (status == :active and
                              fragment(
                                "? = ANY(?::text[])",
                                upsert_conflict(:status),
                                ^@active_next
                              )) or
                           (status == :returnable and
                              fragment(
                                "? = ANY(?::text[])",
                                upsert_conflict(:status),
                                ^@returnable_next
                              )) or
                           (status == :awaiting_claim and
                              fragment(
                                "? = ANY(?::text[])",
                                upsert_conflict(:status),
                                ^@awaiting_claim_next
                              )) or
                           (status == :claimable and
                              fragment(
                                "? = ANY(?::text[])",
                                upsert_conflict(:status),
                                ^@claimable_next
                              ))
                       )
    end

    create :record_from_chain do
      accept [:bid_id | @chain_upsert]
      change NormalizeOwnerAddress
      upsert? true
      upsert_identity :unique_bid_id
      upsert_fields @chain_upsert

      emit Signals, :bid_recorded,
        dynamic?: true,
        description: "Only when this write saved the bid."

      change after_action(fn cs, bid, _ ->
               if Ash.Resource.get_metadata(bid, :upsert_action) == :insert do
                 with :ok <- Ash.Signals.emit(cs, Signals, :bid_recorded, %{position_id: bid.id}),
                      do: {:ok, bid}
               else
                 {:ok, bid}
               end
             end)
    end
  end

  policies do
    policy action([:agent_mine_by_wallet, :agent_by_bid_id]),
      do: authorize_if({RegentAgents.Checks.Paired, repo: Regents.Repo})

    policy action([:agent_mine_by_wallet, :agent_by_bid_id]),
      do: authorize_if(VerifiedWalletOwner)

    policy action(@human_reads), do: authorize_if(actor_attribute_equals(:__struct__, Human))
    policy action(@human_reads), do: authorize_if(VerifiedWalletOwner)

    policy action([:project_lab, :record_from_chain]),
      do: authorize_if(actor_attribute_equals(:__struct__, System))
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
      constraints: @id_constraints

    attribute :owner_address, :string, allow_nil?: false, public?: true, constraints: @addr
    attribute :amount, :string, allow_nil?: false, public?: true, constraints: @amt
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
    attribute :onchain_bid_id, :string, public?: true, constraints: @bid_num
    attribute :currency_refunded, :string, public?: true, constraints: @str100
    attribute :tokens_filled, :string, public?: true, constraints: @str100
    attribute :tokens_claimed, :string, public?: true, constraints: @str100
    timestamps()
  end

  relationships do
    belongs_to :auction, Auction, allow_nil?: false, attribute_public?: true, read_action: :listed
    has_one :token, Token, source_attribute: :auction_id, destination_attribute: :auction_id
  end

  identities do
    identity :unique_bid_id, [:bid_id]
  end

  code_interface do
    define :list_wallet_bid_positions,
      action: :mine_by_wallets,
      args: [:wallet_addresses],
      functions: [:subject, :can, :can?, :action, :action!]

    define :list_agent_wallet_bid_positions,
      action: :agent_mine_by_wallet,
      args: [:wallet_address],
      functions: [:subject, :can, :can?, :action, :action!]

    define :list_wallet_bids_to_settle,
      action: :to_settle_by_wallets,
      args: [:wallet_addresses],
      functions: [:subject, :can, :can?, :action, :action!]

    define :get_my_bid_position,
      action: :owned_by_bid_id,
      args: [:bid_id],
      functions: [:subject, :can, :can?, :action, :action!]

    define :get_agent_bid_position,
      action: :agent_by_bid_id,
      args: [:bid_id],
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]
  end
end
