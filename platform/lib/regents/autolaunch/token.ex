defmodule Regents.Autolaunch.Token.Calculations.MarketCap do
  @moduledoc false
  use Ash.Resource.Calculation

  @impl true
  def load(_, _, _), do: [:price_quote, auction: [:token_supply]]
  @impl true
  def calculate(tokens, _, _), do: Enum.map(tokens, &market_cap/1)

  defp market_cap(%{price_quote: p, auction: %{token_supply: %Decimal{} = s}}) when is_binary(p),
    do: p |> Decimal.new(max_digits: :infinity) |> Decimal.mult(s)

  defp market_cap(_), do: nil
end

defmodule Regents.Autolaunch.Token do
  @moduledoc false
  alias Regents.Account.Actors.System
  alias Regents.Autolaunch.{Auction, Signals, TreasurySecurityReport}
  alias Regents.Autolaunch.Auction.Preparations.Visibility

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    notifiers: [Ash.Notifier.PubSub],
    primary_read_warning?: false

  require Ash.Query

  @public_reads ~w(read listed list_public home_market public_by_id listed_by_id robinhood_by_address public_by_auction)a
  @system_actions ~w(market project_lab projection_by_auction set_price_snapshot trades refresh_trades)a
  @project_accept ~w(auction_id subject_id name symbol summary graduated_at top_rank treasury_address)a
  @id_re ~r/\A[a-zA-Z0-9][a-zA-Z0-9._:-]{0,127}\z/
  @str100 [max_length: 100, trim?: true]
  @evm [min_length: 42, max_length: 42, match: ~r/\A0x[0-9a-fA-F]{40}\z/]

  postgres do
    table "tokens"
    schema("autolaunch_app")
    repo(Regents.Repo)

    custom_indexes do
      index(["graduated_at DESC", "id"], name: "tokens_graduated_newest_index")
    end
  end

  actions do
    read :read, primary?: true, do: prepare({Visibility, mode: :base_only, path: [:auction]})

    read :listed do
      prepare {Visibility, mode: :listed, path: [:auction]}
      prepare build(sort: [graduated_at: :desc, id: :asc], load: [:auction])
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

    create :project_lab do
      accept @project_accept
      upsert? true
      upsert_identity :unique_auction
      upsert_fields ~w(subject_id name symbol summary graduated_at treasury_address)a

      emit Signals, :token_graduated,
        dynamic?: true,
        description: "Only when this write saved the graduated token."

      change after_action(fn cs, tok, _ ->
               if Ash.Resource.get_metadata(tok, :upsert_action) == :insert do
                 with :ok <- Ash.Signals.emit(cs, Signals, :token_graduated, %{token_id: tok.id}),
                      do: {:ok, tok}
               else
                 {:ok, tok}
               end
             end)
    end

    read :market

    update :set_price_snapshot,
      atomic_upgrade_with: :market,
      accept: [:price_quote, :price_source, :price_updated_at]

    read :trades do
      prepare {Visibility, mode: :listed, path: [:auction]}
      prepare build(load: [:auction])
    end

    update :refresh_trades,
      atomic_upgrade_with: :market,
      accept: [:trades_next_block, :trades_last_hash]
  end

  policies do
    policy action(@public_reads), do: authorize_if(always())
    policy action(@system_actions), do: authorize_if(actor_attribute_equals(:__struct__, System))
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

    attribute :subject_id, :string,
      public?: true,
      constraints: [min_length: 1, max_length: 128, trim?: false, match: @id_re]

    attribute :price_quote, :string, public?: true, constraints: @str100
    attribute :price_source, :string, public?: true, constraints: @str100
    attribute :price_updated_at, :utc_datetime_usec, public?: true
    attribute :trades_next_block, :integer
    attribute :trades_last_hash, :string
    attribute :treasury_address, :string, public?: true, constraints: @evm
    timestamps()
  end

  relationships do
    belongs_to :auction, Auction, read_action: :listed, allow_nil?: false, attribute_public?: true
    belongs_to :treasury_security_report, TreasurySecurityReport, attribute_public?: true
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
      {:ok, %__MODULE__{} = tok} -> {:ok, tok}
      {:ok, nil} -> {:error, :token_not_listed}
      err -> err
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

  code_interface do
    define :list_tokens,
      action: :list_public,
      functions: [:subject, :can, :can?, :action, :action!]

    define :list_listed_tokens,
      action: :listed,
      functions: [:subject, :can, :can?, :action, :action!]

    define :get_public_token,
      action: :public_by_id,
      args: [:id],
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :get_listed_token,
      action: :listed_by_id,
      args: [:id],
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :get_robinhood_token,
      action: :robinhood_by_address,
      args: [:token_address],
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :get_public_token_by_auction,
      action: :public_by_auction,
      args: [:auction_id],
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :get_token_for_projection,
      action: :projection_by_auction,
      args: [:auction_id],
      not_found_error?: false,
      functions: [:subject, :can, :can?, :action, :action!]

    define :set_subject_token_price,
      action: :set_price_snapshot,
      args: [:price_quote, :price_source, :price_updated_at],
      functions: [:subject, :can, :can?, :action, :action!]
  end
end
