defmodule Regents.Autolaunch.Auction.Calculations.PathTail do
  @moduledoc false
  use Ash.Resource.Calculation

  @impl true
  def load(_, _, _), do: [:token_symbol, :auction_address]

  @impl true
  def calculate(auctions, _, _) do
    syms = auctions |> Enum.map(&symbol_key/1) |> Enum.reject(&is_nil/1) |> Enum.uniq()

    case Regents.Autolaunch.list_path_peers(syms, actor: nil) do
      {:ok, peers} -> {:ok, Enum.map(auctions, &tail(&1, peers))}
      err -> err
    end
  end

  defp tail(a, peers) do
    addr = String.downcase(a.auction_address)
    sym = symbol_key(a)

    shared =
      peers
      |> Enum.filter(&(&1.id != a.id and symbol_key(&1) == sym))
      |> Enum.map(&shared_end(addr, String.downcase(&1.auction_address)))
      |> Enum.max(fn -> 0 end)

    String.slice(addr, -min(max(shared + 1, 5), 40)..-1//1)
  end

  defp symbol_key(%{token_symbol: s}) when is_binary(s), do: String.downcase(s)
  defp symbol_key(_), do: nil

  defp shared_end(l, r) do
    l
    |> String.reverse()
    |> String.to_charlist()
    |> Enum.zip(r |> String.reverse() |> String.to_charlist())
    |> Enum.take_while(fn {a, b} -> a == b end)
    |> length()
  end
end

defmodule Regents.Autolaunch.Auction.Calculations.CreatorIdentities do
  @moduledoc false
  use Ash.Resource.Calculation

  @impl true
  def expression(opts, _), do: answer(opts[:answer], Regents.read_only?())
  defp answer(:linked, true), do: expr(false)
  defp answer(:linked, false), do: expr(exists(creator_identities, provider == ^arg(:provider)))
  defp answer(:names, true), do: expr(type([], {:array, :string}))

  defp answer(:names, false),
    do: expr(fragment("? || ?", creator_identity_names, creator_identity_display_names))

  defp answer(:links, true), do: expr(%{x: nil, ens: nil, github: nil})

  defp answer(:links, false),
    do:
      expr(%{
        x: first(creator_identities, field: :username, query: [filter: provider == :x]),
        ens: first(creator_identities, field: :username, query: [filter: provider == :ens]),
        github: first(creator_identities, field: :username, query: [filter: provider == :github])
      })
end

defmodule Regents.Autolaunch.Auction.Calculations.Fdv do
  @moduledoc false
  use Ash.Resource.Calculation

  @impl true
  def load(_, _, _), do: [:current_clearing_price, :token_supply]
  @impl true
  def calculate(auctions, _, _), do: Enum.map(auctions, &fdv/1)

  defp fdv(%{current_clearing_price: p, token_supply: %Decimal{} = s}) when is_binary(p),
    do: p |> Decimal.new(max_digits: :infinity) |> Decimal.mult(s)

  defp fdv(_), do: nil
end

defmodule Regents.Autolaunch.Auction do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    notifiers: [Ash.Notifier.PubSub],
    primary_read_warning?: false

  alias Regents.Account.Accounts.{HumanAccount, LinkedIdentity}
  alias Regents.Account.Actors.{Human, System}
  alias Regents.Autolaunch.Auction.Calculations.{CreatorIdentities, Fdv, PathTail}
  alias Regents.Autolaunch.Auction.Changes.{ImageColor, JoinMarketState}
  alias Regents.Autolaunch.Auction.Preparations.Visibility

  alias Regents.Autolaunch.{BidActions, Signals, TreasurySecurity, TreasurySecurityReport}
  alias Regents.Autolaunch.XConnection

  alias Regents.Autolaunch.Stocks.Stock
  require Ash.Query

  @projection_accept ~w(kind origin title summary token_symbol website telegram discord links image creator_human_account_id creator_address featured state opened_at auction_address quote_token_address quote_token_symbol quote_token_decimals current_clearing_price required_currency_raised treasury_address chain_id token_address launch_id start_block end_block treasury_security_report_id contracts_version)a
  @activity_figures ~w(bid_volume bid_volume_usd opened_at estimated_end_at)a
  @addr [min_length: 42, max_length: 42, match: ~r/\A0x[0-9a-fA-F]{40}\z/]
  @lower_addr [min_length: 42, max_length: 42, match: ~r/\A0x[0-9a-f]{40}\z/]
  @str256 [max_length: 256, trim?: true]
  @str100 [max_length: 100, trim?: true]
  @public_reads ~w(read listed listed_by_id sitemap robinhood_by_address by_path path_peers home_market public_by_id by_chain_address)a
  @system_actions ~w(activity refresh_activity record_launch robinhood_held_by_address market lab_by_id_for_update refresh_lab_market set_bid_terms)a

  postgres do
    table "auctions"
    schema("autolaunch_app")
    repo(Regents.Repo)

    custom_indexes do
      index([:estimated_end_at, :id], name: "auctions_ending_index")
      index(["bid_volume_usd DESC NULLS LAST", "id"], name: "auctions_bid_volume_index")
      index(["inserted_at DESC", "id"], name: "auctions_home_newest_index")
      index([:kind, :state], name: "auctions_kind_state_index")
      index(["lower(token_symbol)"], name: "auctions_lower_token_symbol_index")
    end
  end

  actions do
    read :activity, do: prepare({Visibility, mode: :listed})

    update :refresh_activity do
      atomic_upgrade_with :market
      accept [:activity_next_block, :activity_last_hash | @activity_figures]
      argument :events_changed, :boolean, allow_nil?: false
    end

    read :read, primary?: true, do: prepare({Visibility, mode: :base_only})

    read :listed do
      prepare {Visibility, mode: :listed}
      prepare build(load: [:path_tail])
    end

    read :sitemap do
      prepare {Visibility, mode: :listed}
      prepare {Visibility, mode: :shown}
      prepare build(sort: [inserted_at: :desc, id: :asc], limit: 5_000, load: [:path_tail])
    end

    read :home_market do
      argument :x, :boolean, default: false
      argument :ens, :boolean, default: false
      argument :github, :boolean, default: false
      argument :query, :string, default: "", constraints: [allow_empty?: true, max_length: 80]
      argument :view, :string, default: "active", constraints: [match: ~r/\A(active|new)\z/]

      argument :state, :string,
        default: "all",
        constraints: [match: ~r/\A(all|created|active|ended|failed|graduated|finished)\z/]

      argument :sort, :string,
        default: "newest",
        constraints: [match: ~r/\A(newest|ending|opening|volume)\z/]

      argument :exclude_failed, :boolean, default: false

      argument :chain, :string, default: "all", constraints: [match: ~r/\A(all|base|robinhood)\z/]

      argument :kind, :string,
        default: "all",
        constraints: [match: ~r/\A(all|revstake|memestock)\z/]

      pagination keyset?: true, required?: true, default_limit: 24, max_page_size: 50
      prepare {Visibility, mode: :listed}
      prepare {Visibility, mode: :shown}
      prepare {Visibility, mode: :home_filters}

      prepare fn
        %{valid?: false} = q, _ ->
          q

        q, _ ->
          base =
            if q.arguments.view == "active",
              do: [:created, :active, :ended],
              else: [:created, :active, :ended, :failed, :graduated]

          st = q.arguments.state

          states =
            Enum.filter(
              base,
              &(st == "all" or "#{&1}" == st or (st == "finished" and &1 in [:graduated, :failed]))
            )

          states =
            if q.arguments.exclude_failed,
              do: Enum.reject(states, &(&1 == :failed)),
              else: states

          order =
            case q.arguments.sort do
              "ending" -> [estimated_end_at: :asc_nils_last, id: :asc]
              "opening" -> [opened_at: :asc_nils_last, id: :asc]
              "volume" -> [bid_volume_usd: :desc_nils_last, id: :asc]
              "newest" -> [inserted_at: :desc, id: :asc]
            end

          q =
            if q.arguments.sort == "ending" do
              now = DateTime.utc_now()

              Ash.Query.filter(
                q,
                state == :active and (is_nil(estimated_end_at) or estimated_end_at > ^now)
              )
            else
              q
            end

          q
          |> Ash.Query.filter(state in ^states)
          |> Ash.Query.load([:treasury_security_report, :path_tail])
          |> Regents.Autolaunch.Search.rank(q.arguments.query, order)
      end
    end

    read :public_by_id do
      get? true
      argument :id, :uuid, allow_nil?: false
      filter expr(id == ^arg(:id))
      prepare {Visibility, mode: :base_only}
      prepare {Visibility, mode: :shown}
      prepare build(load: [:treasury_security_report, :path_tail])
    end

    read :listed_by_id do
      get? true
      argument :id, :uuid, allow_nil?: false
      filter expr(id == ^arg(:id))
      prepare {Visibility, mode: :listed}
      prepare {Visibility, mode: :shown}
      prepare build(load: [:treasury_security_report, :path_tail])
    end

    read :by_path do
      argument :symbol, :string, allow_nil?: false, constraints: [max_length: 16]
      argument :tail, :string, allow_nil?: false, constraints: [match: ~r/\A[0-9a-fA-F]{5,40}\z/]
      filter expr(string_downcase(token_symbol) == string_downcase(^arg(:symbol)))
      prepare {Visibility, mode: :listed}
      prepare {Visibility, mode: :shown}
      prepare build(load: [:path_tail], limit: 2)

      prepare fn q, _ ->
        Ash.Query.filter(q, ilike(auction_address, ^("%" <> q.arguments.tail)))
      end
    end

    read :path_peers do
      argument :symbols, {:array, :string}, allow_nil?: false
      filter expr(string_downcase(token_symbol) in ^arg(:symbols))
      prepare {Visibility, mode: :listed}
      prepare {Visibility, mode: :shown}
    end

    read :robinhood_by_address do
      get? true
      argument :auction_address, :string, allow_nil?: false
      filter expr(auction_address == ^arg(:auction_address))
      prepare {Visibility, mode: :listed}
      prepare {Visibility, mode: :shown}
      prepare build(load: [:path_tail])

      prepare fn q, _ ->
        Ash.Query.filter(q, chain_id == ^Regents.Autolaunch.Robinhood.Lab.chain_id())
      end
    end

    read :robinhood_held_by_address do
      get? true
      argument :auction_address, :string, allow_nil?: false
      filter expr(auction_address == ^arg(:auction_address))
      prepare {Visibility, mode: :listed}
      prepare build(load: [:path_tail])

      prepare fn q, _ ->
        Ash.Query.filter(q, chain_id == ^Regents.Autolaunch.Robinhood.Lab.chain_id())
      end
    end

    read :by_chain_address do
      get? true
      argument :chain_id, :integer, allow_nil?: false
      argument :auction_address, :string, allow_nil?: false
      filter expr(chain_id == ^arg(:chain_id) and auction_address == ^arg(:auction_address))
    end

    read :by_creator do
      prepare {Visibility, mode: :listed}
      filter expr(creator_human_account_id == ^actor(:human_account_id))
      prepare build(sort: [inserted_at: :desc, id: :desc], limit: 25, load: [:path_tail])
    end

    read :market

    read :lab_by_id_for_update do
      get? true
      argument :id, :uuid, allow_nil?: false
      filter expr(id == ^arg(:id))
      prepare build(lock: :for_update)
    end

    create :record_launch do
      accept @projection_accept
      upsert? true
      upsert_identity :chain_auction
      upsert_condition expr(false)
      return_skipped_upsert? true
      change ImageColor
      change fn cs, _ -> TreasurySecurity.associate_report_address(cs) end

      emit Signals, :launch_recorded,
        dynamic?: true,
        description: "Only when this write saved the launch."

      change after_action(fn cs, a, _ ->
               if Ash.Resource.get_metadata(a, :upsert_action) == :insert do
                 with :ok <- Ash.Signals.emit(cs, Signals, :launch_recorded, %{auction_id: a.id}),
                      do: {:ok, a}
               else
                 {:ok, a}
               end
             end)
    end

    update :set_bid_terms,
      atomic_upgrade_with: :market,
      accept:
        ~w(auction_address quote_token_address quote_token_symbol quote_token_decimals current_clearing_price)a

    update :refresh_lab_market do
      atomic_upgrade_with :market

      accept ~w(current_clearing_price minimum_reached currency_raised floor_price token_supply)a

      argument :state, :atom,
        allow_nil?: true,
        constraints: [one_of: ~w(created active ended graduated failed)a]

      change JoinMarketState
    end

    action :counts, :map do
      description "Live and graduated auctions for Revstake on Base and Memestock on Base and Robinhood."
      run fn _, _ -> Regents.Autolaunch.AuctionStats.by_chain() end
    end

    action :bid_position, :map do
      argument :auction_id, :uuid, allow_nil?: false
      argument :expected_signer, :string, allow_nil?: false
      run fn input, ctx -> BidActions.position(input, ctx) end
    end
  end

  policies do
    policy action([:counts]) do
      forbid_if actor_attribute_equals(:role, :connected_app)
      authorize_if always()
    end

    policy action(@public_reads), do: authorize_if(always())
    policy action(@system_actions), do: authorize_if(actor_attribute_equals(:__struct__, System))

    policy action(:by_creator) do
      authorize_if actor_attribute_equals(:__struct__, Human)
      authorize_if {RegentAgents.Checks.Paired, repo: Regents.Repo}
    end

    policy action(:bid_position), do: authorize_if(actor_attribute_equals(:__struct__, Human))
  end

  pub_sub do
    module Phoenix.PubSub
    name Regents.PubSub
    transform fn n -> {:autolaunch_listings_changed, n.data.id} end

    publish_all :create, "listings",
      filter: &(!Ash.Resource.get_metadata(&1.data, :upsert_skipped))

    publish :refresh_activity, "listings",
      filter: fn %{changeset: %{data: before} = cs, data: after_r} ->
        Ash.Changeset.get_argument(cs, :events_changed) or
          Map.take(before, @activity_figures) != Map.take(after_r, @activity_figures)
      end

    publish :set_bid_terms, "listings"

    publish :refresh_lab_market, "listings",
      filter: fn %{changeset: %{data: before}, data: after_r} ->
        before.state != after_r.state or before.minimum_reached != after_r.minimum_reached
      end
  end

  attributes do
    attribute :activity_next_block, :integer
    attribute :activity_last_hash, :string
    attribute :bid_volume, :decimal, public?: true
    attribute :bid_volume_usd, :decimal, public?: true
    attribute :estimated_end_at, :utc_datetime_usec, public?: true
    uuid_primary_key :id

    attribute :title, :string,
      allow_nil?: false,
      public?: true,
      constraints: [min_length: 1, max_length: 160, trim?: true]

    attribute :summary, :string, public?: true, constraints: [max_length: 2_000, trim?: true]
    attribute :token_symbol, :string, public?: true, constraints: [max_length: 16, trim?: true]
    attribute :website, :string, public?: true, constraints: @str256
    attribute :telegram, :string, public?: true, constraints: @str256
    attribute :discord, :string, public?: true, constraints: @str256

    attribute :links, {:array, :string},
      public?: true,
      allow_nil?: false,
      default: [],
      constraints: [max_length: 3, items: @str256]

    attribute :image, :string, public?: true, constraints: @str256

    attribute :image_color, :string,
      public?: true,
      constraints: [match: ~r/\A#[0-9a-f]{6}\z/, max_length: 7]

    attribute :featured, :boolean, allow_nil?: false, public?: true, default: false
    attribute :hidden, :boolean, allow_nil?: false, default: false

    attribute :kind, :atom,
      allow_nil?: false,
      public?: true,
      default: :agent,
      constraints: [one_of: [:agent, :stocks]]

    attribute :contracts_version, :atom,
      allow_nil?: false,
      public?: true,
      constraints: [one_of: [:v1, :v2, :v3]]

    attribute :origin, :atom,
      allow_nil?: false,
      public?: true,
      constraints: [one_of: [:site, :chain]]

    attribute :state, :atom,
      allow_nil?: false,
      public?: true,
      default: :created,
      constraints: [one_of: ~w(created active ended graduated failed)a]

    attribute :minimum_reached, :boolean, allow_nil?: false, public?: true, default: false
    attribute :opened_at, :utc_datetime_usec, public?: true
    attribute :chain_id, :integer, public?: true, allow_nil?: false, constraints: [min: 1]
    attribute :auction_address, :string, public?: true, allow_nil?: false, constraints: @addr
    attribute :quote_token_address, :string, public?: true, constraints: @addr

    attribute :quote_token_symbol, :string,
      public?: true,
      constraints: [min_length: 1, max_length: 32, trim?: true]

    attribute :quote_token_decimals, :integer, public?: true, constraints: [min: 0, max: 36]
    attribute :current_clearing_price, :string, public?: true, constraints: @str100
    attribute :currency_raised, :decimal, public?: true
    attribute :floor_price, :string, public?: true, constraints: @str100
    attribute :token_supply, :decimal, public?: true
    attribute :treasury_address, :string, public?: true, constraints: @addr

    attribute :creator_address, :string,
      public?: true,
      allow_nil?: false,
      constraints: @lower_addr

    attribute :required_currency_raised, :string,
      public?: true,
      allow_nil?: false,
      constraints: [match: ~r/\A[1-9][0-9]{0,38}\z/]

    attribute :token_address, :string, public?: true, constraints: @addr
    attribute :launch_id, :integer, public?: true, constraints: [min: 1]
    attribute :start_block, :integer, public?: true, constraints: [min: 0]
    attribute :end_block, :integer, public?: true, constraints: [min: 0]
    timestamps()
  end

  relationships do
    belongs_to :creator_human_account, HumanAccount,
      allow_nil?: true,
      attribute_public?: true,
      attribute_type: :integer

    has_many :creator_identities, LinkedIdentity,
      source_attribute: :creator_human_account_id,
      destination_attribute: :human_account_id

    has_many :creator_x_connections, XConnection,
      source_attribute: :creator_human_account_id,
      destination_attribute: :human_account_id

    belongs_to :treasury_security_report, TreasurySecurityReport, attribute_public?: true

    has_one :quote_stock, Stock do
      no_attributes? true

      filter expr(
               chain_id == parent(chain_id) and
                 string_downcase(address) == string_downcase(parent(quote_token_address))
             )
    end
  end

  calculations do
    calculate :fdv, :decimal, Fdv, public?: true
    calculate :path_tail, :string, PathTail, public?: true

    calculate :creator_links, :map, {CreatorIdentities, answer: :links},
      constraints: [fields: [x: [type: :string], ens: [type: :string], github: [type: :string]]]

    calculate :search_rank,
              :float,
              expr(
                if not is_nil(^arg(:address)) and
                     (contains(string_downcase(auction_address), ^arg(:address)) or
                        contains(string_downcase(token_address), ^arg(:address)) or
                        contains(creator_address, ^arg(:address))) do
                  1.0
                else
                  fragment(
                    "greatest(word_similarity(?, concat_ws(' ', ?, ?, ?, ?)), 0.9 * word_similarity(?, array_to_string(? || ? || ? || ?, ' ')), 0.7 * word_similarity(?, coalesce(?, '')))",
                    ^arg(:term),
                    title,
                    token_symbol,
                    quote_token_symbol,
                    quote_stock_search_text,
                    ^arg(:term),
                    creator_identity_names,
                    creator_identity_display_names,
                    creator_x_names,
                    creator_x_display_names,
                    ^arg(:term),
                    summary
                  )
                end
              ) do
      argument :term, :string, allow_nil?: false
      argument :address, :string
    end
  end

  aggregates do
    list :creator_identity_names, :creator_identities, :username,
      filter: expr(provider in [:x, :github, :ens])

    list :creator_identity_display_names, :creator_identities, :display_name,
      filter: expr(provider in [:x, :github, :ens])

    list :creator_x_names, :creator_x_connections, :username,
      filter: expr(not is_nil(verified_at))

    list :creator_x_display_names, :creator_x_connections, :display_name,
      filter: expr(not is_nil(verified_at))

    first :quote_stock_search_text, :quote_stock, :search_text
  end

  identities do
    identity :chain_auction, [:chain_id, :auction_address]
  end

  code_interface do
    define :auction_counts, action: :counts, functions: [:subject, :can, :can?, :action, :action!]

    define :list_my_auctions,
      action: :by_creator,
      functions: [:subject, :can, :can?, :action, :action!]

    define :sitemap_auctions,
      action: :sitemap,
      functions: [:subject, :can, :can?, :action, :action!]

    define :get_public_auction,
      action: :public_by_id,
      args: [:id],
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :get_listed_auction,
      action: :listed_by_id,
      args: [:id],
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :get_robinhood_auction,
      action: :robinhood_by_address,
      args: [:auction_address],
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :get_held_robinhood_auction,
      action: :robinhood_held_by_address,
      args: [:auction_address],
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :list_auctions_by_path,
      action: :by_path,
      args: [:symbol, :tail],
      functions: [:subject, :can, :can?, :action, :action!]

    define :list_path_peers,
      action: :path_peers,
      args: [:symbols],
      functions: [:subject, :can, :can?, :action, :action!]

    define :record_launch_auction,
      action: :record_launch,
      functions: [:subject, :can, :can?, :action, :action!]

    define :get_auction_by_chain_address,
      action: :by_chain_address,
      args: [:chain_id, :auction_address],
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :get_lab_market_auction_for_update,
      action: :lab_by_id_for_update,
      args: [:id],
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :refresh_lab_market_auction,
      action: :refresh_lab_market,
      args: [:state, :current_clearing_price],
      functions: [:subject, :can, :can?, :action, :action!]

    define :bid_position,
      args: [:auction_id, :expected_signer],
      functions: [:subject, :can, :can?, :action, :action!]
  end
end
