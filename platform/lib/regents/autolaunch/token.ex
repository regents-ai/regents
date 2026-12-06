defmodule Regents.Autolaunch.Token.Calculations.MarketCap do
  @moduledoc false
  use Ash.Resource.Calculation

  @impl true
  def load(_query, _opts, _context), do: [:price_quote, auction: [:token_supply]]

  @impl true
  def calculate(tokens, _opts, _context), do: Enum.map(tokens, &market_cap/1)

  defp market_cap(%{price_quote: price, auction: %{token_supply: %Decimal{} = supply}})
       when is_binary(price),
       do: price |> Decimal.new(max_digits: :infinity) |> Decimal.mult(supply)

  defp market_cap(_token), do: nil
end

defmodule Regents.Autolaunch.Token do
  @moduledoc false
  alias Regents.Autolaunch.Auction.Preparations.Visibility
  alias Regents.Autolaunch.SubjectIdentity

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    notifiers: [Ash.Notifier.PubSub],
    primary_read_warning?: false

  require Ash.Query

  postgres do
    table "tokens"
    schema("autolaunch_app")
    repo(Regents.Repo)

    custom_indexes do
      index(["graduated_at DESC", "id"], name: "tokens_graduated_newest_index")
    end
  end

  actions do
    read :read do
      primary? true
      prepare {Visibility, mode: :base_only, path: [:auction]}
    end

    read :listed do
      prepare {Visibility, mode: :listed, path: [:auction]}
      prepare build(sort: [graduated_at: :desc, id: :asc], load: [:auction])
    end

    read :sitemap do
      prepare {Visibility, mode: :listed, path: [:auction]}
      prepare {Visibility, mode: :shown, path: [:auction]}

      prepare build(
                sort: [graduated_at: :desc, id: :asc],
                limit: 5_000,
                load: [auction: [:path_tail]]
              )
    end

    read :list_public do
      prepare {Visibility, mode: :base_only, path: [:auction]}

      prepare build(
                sort: [graduated_at: :desc, id: :asc],
                load: [:treasury_security_report, :auction]
              )
    end

    read :home_market do
      argument :x, :boolean, default: false
      argument :ens, :boolean, default: false
      argument :github, :boolean, default: false
      argument :query, :string, default: "", constraints: [allow_empty?: true, max_length: 80]
      argument :chain, :string, default: "all", constraints: [match: ~r/\A(all|base|robinhood)\z/]

      argument :kind, :string,
        default: "all",
        constraints: [match: ~r/\A(all|revstake|memestock)\z/]

      pagination keyset?: true, required?: true, default_limit: 24, max_page_size: 100
      prepare {Visibility, mode: :listed, path: [:auction]}
      prepare {Visibility, mode: :shown, path: [:auction]}
      prepare {Visibility, mode: :home_filters, path: [:auction]}

      prepare fn
        %{valid?: false} = q, _ ->
          q

        q, _ ->
          q
          |> Ash.Query.load([:treasury_security_report, :auction])
          |> Regents.Autolaunch.Search.rank(q.arguments.query, graduated_at: :desc, id: :asc)
      end
    end

    read :top_public do
      filter expr(not is_nil(top_rank))
      prepare {Visibility, mode: :base_only, path: [:auction]}

      prepare build(
                sort: [top_rank: :asc, id: :asc],
                limit: 12,
                load: [:treasury_security_report, :auction]
              )
    end

    read :recently_graduated_public do
      prepare {Visibility, mode: :base_only, path: [:auction]}

      prepare build(
                sort: [graduated_at: :desc, id: :asc],
                limit: 12,
                load: [:treasury_security_report, :auction]
              )
    end

    read :robinhood_by_address do
      get? true
      argument :token_address, :string, allow_nil?: false
      prepare {Visibility, mode: :listed, path: [:auction]}
      prepare build(load: [:auction])

      prepare fn q, _ ->
        Ash.Query.filter(
          q,
          auction.chain_id == ^Regents.Autolaunch.Robinhood.Lab.chain_id() and
            auction.token_address == ^q.arguments.token_address
        )
      end
    end

    read :listed_by_id do
      get? true
      argument :id, :uuid, allow_nil?: false
      filter expr(id == ^arg(:id))
      prepare {Visibility, mode: :listed, path: [:auction]}
      prepare {Visibility, mode: :shown, path: [:auction]}
      prepare build(load: [:treasury_security_report, :auction])
    end

    read :public_by_id do
      get? true
      argument :id, :uuid, allow_nil?: false
      filter expr(id == ^arg(:id))
      prepare {Visibility, mode: :base_only, path: [:auction]}
      prepare {Visibility, mode: :shown, path: [:auction]}
      prepare build(load: [:treasury_security_report, :auction])
    end

    read :projection_by_auction do
      get? true
      argument :auction_id, :uuid, allow_nil?: false
      filter expr(auction_id == ^arg(:auction_id))
    end

    read :public_by_auction do
      get? true
      argument :auction_id, :uuid, allow_nil?: false
      filter expr(auction_id == ^arg(:auction_id))
      prepare {Visibility, mode: :base_only, path: [:auction]}
    end

    read :latest_price_for_subject do
      get? true
      argument :subject_id, :string, allow_nil?: false, constraints: SubjectIdentity.constraints()
      filter expr(subject_id == ^arg(:subject_id) and not is_nil(price_quote))
      prepare {Visibility, mode: :base_only, path: [:auction]}
      prepare build(sort: [price_updated_at: :desc, id: :desc], limit: 1)
    end

    create :project_lab do
      accept [
        :auction_id,
        :subject_id,
        :name,
        :symbol,
        :summary,
        :graduated_at,
        :top_rank,
        :treasury_address
      ]

      upsert? true
      upsert_identity :unique_auction
      upsert_fields [:subject_id, :name, :symbol, :summary, :graduated_at, :treasury_address]

      emit Regents.Autolaunch.Signals, :token_graduated,
        dynamic?: true,
        description: "Only when this write saved the graduated token."

      change after_action(fn cs, token, _ ->
               if Ash.Resource.get_metadata(token, :upsert_action) == :insert do
                 with :ok <-
                        Ash.Signals.emit(cs, Regents.Autolaunch.Signals, :token_graduated, %{
                          token_id: token.id
                        }),
                      do: {:ok, token}
               else
                 {:ok, token}
               end
             end)
    end

    read :market

    update :set_price_snapshot do
      atomic_upgrade_with :market
      accept [:price_quote, :price_source, :price_updated_at]
    end

    read :trades do
      prepare {Visibility, mode: :listed, path: [:auction]}
      prepare build(load: [:auction])
    end

    update :refresh_trades do
      atomic_upgrade_with :market
      accept [:trades_next_block, :trades_last_hash]
    end
  end

  policies do
    policy action([
             :read,
             :listed,
             :sitemap,
             :list_public,
             :home_market,
             :top_public,
             :recently_graduated_public,
             :public_by_id,
             :listed_by_id,
             :robinhood_by_address,
             :public_by_auction,
             :latest_price_for_subject
           ]) do
      authorize_if always()
    end

    policy action([
             :market,
             :project_lab,
             :projection_by_auction,
             :set_price_snapshot,
             :trades,
             :refresh_trades
           ]) do
      authorize_if actor_attribute_equals(:__struct__, Regents.Account.Actors.System)
    end
  end

  pub_sub do
    module Phoenix.PubSub
    name Regents.PubSub
    transform fn n -> {:autolaunch_listings_changed, n.data.auction_id} end
    publish_all :create, "listings"
  end

  attributes do
    uuid_primary_key :id

    attribute :name, :string,
      allow_nil?: false,
      public?: true,
      constraints: [min_length: 1, max_length: 160, trim?: true]

    attribute :symbol, :string,
      allow_nil?: false,
      public?: true,
      constraints: [min_length: 1, max_length: 16, trim?: true]

    attribute :summary, :string, public?: true, constraints: [max_length: 2_000, trim?: true]
    attribute :graduated_at, :utc_datetime_usec, allow_nil?: false, public?: true
    attribute :top_rank, :integer, public?: true, constraints: [min: 1]
    attribute :subject_id, :string, public?: true, constraints: SubjectIdentity.constraints()
    attribute :price_quote, :string, public?: true, constraints: [max_length: 100, trim?: true]
    attribute :price_source, :string, public?: true, constraints: [max_length: 100, trim?: true]
    attribute :price_updated_at, :utc_datetime_usec, public?: true
    attribute :trades_next_block, :integer
    attribute :trades_last_hash, :string

    attribute :treasury_address, :string,
      public?: true,
      constraints: [min_length: 42, max_length: 42, match: ~r/\A0x[0-9a-fA-F]{40}\z/]

    timestamps()
  end

  relationships do
    belongs_to :auction, Regents.Autolaunch.Auction,
      read_action: :listed,
      allow_nil?: false,
      attribute_public?: true

    belongs_to :treasury_security_report, Regents.Autolaunch.TreasurySecurityReport,
      attribute_public?: true
  end

  calculations do
    calculate :market_cap, :decimal, Regents.Autolaunch.Token.Calculations.MarketCap,
      public?: true

    calculate :search_rank,
              :float,
              expr(
                fragment(
                  "greatest(?, word_similarity(?, concat_ws(' ', ?, ?)))",
                  auction.search_rank(term: ^arg(:term), address: ^arg(:address)),
                  ^arg(:term),
                  name,
                  symbol
                )
              ) do
      argument :term, :string, allow_nil?: false
      argument :address, :string
    end
  end

  identities do
    identity :unique_auction, [:auction_id]
  end

  def listed(id) do
    case Regents.Autolaunch.get_listed_token(id, actor: nil) do
      {:ok, %__MODULE__{} = token} -> {:ok, token}
      {:ok, nil} -> {:error, :token_not_listed}
      {:error, error} -> {:error, error}
    end
  end

  def presentation(token) do
    a = loaded_auction(token)

    %{
      name: first_present(field(a, :title), Map.get(token, :name)),
      symbol: first_present(field(a, :token_symbol), Map.get(token, :symbol)),
      summary: first_present(field(a, :summary), Map.get(token, :summary)),
      image: field(a, :image),
      image_color: field(a, :image_color),
      website: field(a, :website),
      auction_address: field(a, :auction_address)
    }
  end

  defp loaded_auction(%{auction: %Ash.NotLoaded{}}), do: nil
  defp loaded_auction(%{auction: m}) when is_map(m), do: m
  defp loaded_auction(_), do: nil
  defp field(nil, _), do: nil
  defp field(m, k), do: Map.get(m, k)
  defp first_present(p, f) when is_binary(p), do: if(String.trim(p) == "", do: f, else: p)
  defp first_present(_, f), do: f
end
