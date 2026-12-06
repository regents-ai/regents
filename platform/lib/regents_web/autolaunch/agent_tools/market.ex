defmodule RegentsWeb.Autolaunch.AgentTools.Market do
  @moduledoc false

  use Ash.Resource,
    otp_app: :regents,
    domain: RegentsWeb.Autolaunch.AgentTools,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Autolaunch.{Automations, Exposure, Opportunities}
  alias RegentsWeb.Autolaunch.{ApiError, ExposureAnswer, MarketAnswer, Refusal, TradeAnswer}

  @text [allow_empty?: true, trim?: false]
  @raw [trim?: false]
  @chains [one_of: [:all, :base, :robinhood]]
  @kinds [one_of: [:all, :revstake, :memestock]]
  @observation_types [types: [json: [type: :string], object: [type: :map]]]

  actions do
    action :stocks, :map do
      argument :chain, :atom, constraints: @chains

      argument :availability, :atom,
        constraints: [one_of: [:all, :available, :soon, :feed_required]]

      argument :q, :string, constraints: @text
      argument :limit, :integer
      argument :cursor, :string, constraints: @text
      run fn %{arguments: args}, _ -> MarketAnswer.stocks(args) end
    end

    action :stock, :map do
      argument :symbol, :string, allow_nil?: false
      run fn %{arguments: %{symbol: symbol}}, _ -> MarketAnswer.stock(symbol) end
    end

    action :opportunities, :map do
      run fn _, _ -> Opportunities.list() end
    end

    action :automations, :map do
      run fn _, _ -> Automations.list() end
    end

    action :auctions_answer, :map do
      for f <- [:after, :q], do: argument(f, :string, constraints: @text)
      argument :chain, :atom, constraints: @chains
      argument :kind, :atom, constraints: @kinds
      for f <- [:x, :ens, :github], do: argument(f, :boolean)

      argument :state, :atom,
        constraints: [one_of: [:all, :created, :active, :ended, :failed, :graduated, :finished]]

      argument :sort, :atom, constraints: [one_of: [:newest, :ending, :volume]]
      argument :limit, :integer
      run fn input, _ -> input.arguments |> MarketAnswer.params() |> MarketAnswer.auctions() end
    end

    action :auction_answer, :map do
      argument :id, :string, allow_nil?: false, constraints: @raw
      run fn input, _ -> input.arguments |> MarketAnswer.params() |> MarketAnswer.auction() end
    end

    action :counts_answer, :map do
      run fn _, _ ->
        case Regents.Autolaunch.auction_counts(actor: nil) do
          {:ok, counts} ->
            {:ok, counts}

          {:error, _} ->
            {:error,
             Refusal.new(
               :internal_server_error,
               "internal_error",
               "The request could not be completed."
             )}
        end
      end
    end

    action :bid_quote_answer, :map do
      argument :id, :string, allow_nil?: false, constraints: @raw

      for f <- [:amount, :max_price],
          do: argument(f, :string, allow_nil?: false, constraints: @text)

      run fn input, _ ->
        input.arguments |> MarketAnswer.params() |> MarketAnswer.bid_quote() |> ApiError.data()
      end
    end

    action :tokens_answer, :map do
      for f <- [:after, :q], do: argument(f, :string, constraints: @text)
      argument :chain, :atom, constraints: @chains
      argument :kind, :atom, constraints: @kinds
      for f <- [:x, :ens, :github], do: argument(f, :boolean)
      argument :limit, :integer
      run fn input, _ -> input.arguments |> MarketAnswer.params() |> MarketAnswer.tokens() end
    end

    action :token_answer, :map do
      argument :id, :string, allow_nil?: false, constraints: @raw

      run fn input, _ ->
        input.arguments |> MarketAnswer.params() |> MarketAnswer.token() |> ApiError.data()
      end
    end

    action :treasury_answer, :map do
      argument :address, :string, allow_nil?: false, constraints: @raw

      run fn input, _ ->
        input.arguments |> MarketAnswer.params() |> MarketAnswer.treasury() |> ApiError.data()
      end
    end

    action :after_hour_stocks_list, :map do
      run fn _, _ -> Exposure.exposure_series_list(actor: nil) |> ExposureAnswer.answer(:list) end
    end

    action :after_hour_stocks_series, :map do
      argument :series, :string, allow_nil?: false, constraints: @raw

      run fn %{arguments: %{series: series}}, _ ->
        Exposure.exposure_series(series, actor: nil)
        |> ExposureAnswer.answer(:series)
        |> ApiError.data()
      end
    end

    action :trade_assets, :map do
      argument :chain, :atom, constraints: @chains
      run fn %{arguments: args}, _ -> TradeAnswer.assets(args[:chain]) end
    end

    action :trade_spreads, :map do
      argument :amount, :string
      argument :symbols, :string
      run fn input, _ -> TradeAnswer.spreads(input.arguments) end
    end

    action :strategy_plan, :map do
      for f <- [:goal, :amount], do: argument(f, :string, allow_nil?: false)

      for f <- [:chain, :sell, :buy, :symbol, :asset, :preference, :gas_usd, :current_product],
          do: argument(f, :string)

      for f <- [:vault_apys, :execution_quotes],
          do: argument(f, :union, constraints: @observation_types)

      for f <- [:current_apy_bps, :slippage_bps], do: argument(f, :integer)

      run fn input, _ ->
        input.arguments
        |> Map.new(fn
          {k, %Ash.Union{value: v}} -> {k, v}
          kv -> kv
        end)
        |> TradeAnswer.plan()
      end
    end

    action :trade_quote, :map do
      argument :chain, :atom, allow_nil?: false, constraints: [one_of: [:base, :robinhood]]

      for f <- [:sell, :buy, :amount],
          do: argument(f, :string, allow_nil?: false, constraints: @raw)

      argument :slippage_bps, :integer, constraints: [min: 1, max: 1000]
      run fn %{arguments: args}, _ -> TradeAnswer.quote(args) end
    end
  end

  policies do
    policy always() do
      forbid_if actor_attribute_equals(:role, :connected_app)
      authorize_if always()
    end

    policy action([:after_hour_stocks_list, :after_hour_stocks_series]) do
      authorize_if {RegentsWeb.Autolaunch.AgentTools.FeatureEnabled, feature: :exposure}
    end

    policy action([:trade_assets, :trade_quote]) do
      authorize_if {RegentsWeb.Autolaunch.AgentTools.FeatureEnabled, feature: :trade}
    end
  end
end
