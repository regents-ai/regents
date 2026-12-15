defmodule RegentsWeb.Autolaunch.AgentTools.Market do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: RegentsWeb.Autolaunch.AgentTools,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Autolaunch.{Automations, Exposure, Opportunities, WalletXray}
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

      for f <- [:q, :cursor], do: argument(f, :string, constraints: @text)
      argument :limit, :integer
      run fn %{arguments: args}, _ -> MarketAnswer.stocks(args) end
    end

    action :stock, :map do
      argument :symbol, :string, allow_nil?: false
      run fn %{arguments: %{symbol: s}}, _ -> MarketAnswer.stock(s) end
    end

    action :opportunities, :map, do: run(fn _, _ -> Opportunities.list() end)
    action :automations, :map, do: run(fn _, _ -> Automations.list() end)

    action :auctions_answer, :map do
      for f <- [:after, :q], do: argument(f, :string, constraints: @text)
      argument :chain, :atom, constraints: @chains
      argument :kind, :atom, constraints: @kinds
      for f <- [:x, :ens, :github], do: argument(f, :boolean)

      argument :state, :atom,
        constraints: [one_of: ~w(all created active ended failed graduated finished)a]

      argument :sort, :atom, constraints: [one_of: [:newest, :ending, :volume]]
      argument :limit, :integer
      run fn i, _ -> market(i, &MarketAnswer.auctions/1) end
    end

    action :auction_answer, :map do
      argument :id, :string, allow_nil?: false, constraints: @raw
      run fn i, _ -> market(i, &MarketAnswer.auction/1) end
    end

    action :counts_answer, :map,
      do: run(fn _, _ -> MarketAnswer.auction_counts(%{}) |> ApiError.data() end)

    action :bid_quote_answer, :map do
      argument :id, :string, allow_nil?: false, constraints: @raw

      for f <- [:amount, :max_price],
          do: argument(f, :string, allow_nil?: false, constraints: @text)

      run fn i, _ -> market(i, &MarketAnswer.bid_quote/1, true) end
    end

    action :tokens_answer, :map do
      for f <- [:after, :q], do: argument(f, :string, constraints: @text)
      argument :chain, :atom, constraints: @chains
      argument :kind, :atom, constraints: @kinds
      for f <- [:x, :ens, :github], do: argument(f, :boolean)
      argument :limit, :integer
      run fn i, _ -> market(i, &MarketAnswer.tokens/1) end
    end

    action :token_answer, :map do
      argument :id, :string, allow_nil?: false, constraints: @raw
      run fn i, _ -> market(i, &MarketAnswer.token/1, true) end
    end

    action :treasury_answer, :map do
      argument :address, :string, allow_nil?: false, constraints: @raw
      run fn i, _ -> market(i, &MarketAnswer.treasury/1, true) end
    end

    action :after_hour_stocks_list, :map,
      do:
        run(fn _, _ ->
          Exposure.exposure_series_list(actor: nil) |> ExposureAnswer.answer(:list)
        end)

    action :after_hour_stocks_series, :map do
      argument :series, :string, allow_nil?: false, constraints: @raw

      run fn %{arguments: %{series: s}}, _ ->
        s
        |> Exposure.exposure_series(actor: nil)
        |> ExposureAnswer.answer(:series)
        |> ApiError.data()
      end
    end

    action :trade_assets, :map do
      argument :chain, :atom, constraints: @chains
      run fn %{arguments: args}, _ -> TradeAnswer.assets(args[:chain]) end
    end

    action :trade_spreads, :map do
      for f <- [:amount, :symbols], do: argument(f, :string)
      run fn i, _ -> TradeAnswer.spreads(i.arguments) end
    end

    action :strategy_plan, :map do
      argument :goal, :atom,
        allow_nil?: false,
        constraints: [
          one_of: [
            :optimize_yield,
            :idle_cash_to_tbill_sgov,
            :stock_rotation,
            :best_stock_execution
          ]
        ],
        description:
          "Strategy goal: optimize_yield, idle_cash_to_tbill_sgov, stock_rotation, or best_stock_execution."

      argument :amount, :string,
        allow_nil?: false,
        description: "Positive decimal amount to evaluate (e.g. \"1000\" USDC or stock units)."

      argument :chain, :atom,
        constraints: [one_of: [:base, :robinhood]],
        description:
          "Optional chain filter: base or robinhood (used by optimize_yield, idle_cash_to_tbill_sgov, stock_rotation)."

      argument :sell, :string,
        description:
          "Token symbol or address to sell (used by stock_rotation, e.g. NVDA or USDC)."

      argument :buy, :string,
        description: "Token symbol or address to buy (used by stock_rotation, e.g. AAPL)."

      argument :symbol, :string,
        description:
          "Stock ticker symbol to route across Base and Robinhood Chain (used by best_stock_execution, e.g. NVDA)."

      argument :asset, :atom,
        constraints: [one_of: [:USDC, :USDG]],
        description:
          "Stablecoin asset symbol (USDC or USDG; used by optimize_yield and idle_cash_to_tbill_sgov)."

      argument :preference, :atom,
        constraints: [one_of: [:sgov, :steakhouse]],
        description:
          "Target instrument preference for idle_cash_to_tbill_sgov: sgov or steakhouse."

      argument :gas_usd, :string,
        description:
          "Optional estimated migration gas cost in USD decimal string for optimize_yield breakeven math."

      argument :current_product, :string,
        description:
          "Optional current Earn product id (from earn_products) when evaluating yield migration in optimize_yield."

      argument :vault_apys, :union,
        constraints: @observation_types,
        description:
          "Optional caller-supplied vault APY observations in bps (map of product_id => integer bps, or JSON string) for optimize_yield."

      argument :execution_quotes, :union,
        constraints: @observation_types,
        description:
          "Optional caller-supplied execution quotes (map or JSON string) for best_stock_execution."

      argument :current_apy_bps, :integer,
        description:
          "Optional current APY in basis points (0..1000000) for optimize_yield comparison."

      argument :slippage_bps, :integer,
        description: "Optional swap slippage tolerance in basis points (1..1000, default 50)."

      run fn i, _ ->
        i.arguments
        |> Map.new(fn
          {k, %Ash.Union{value: v}} -> {k, v}
          {k, v} when is_atom(v) and not is_nil(v) and not is_boolean(v) -> {k, Atom.to_string(v)}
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

    action :wallet_xray, :map do
      description "Scan any Base 0x address, .eth ENS name, or .base.eth Basename at one pinned block via Multicall3. Returns spot balances, Earn positions, Aave V3 Health Factor, Compound III borrows, active ERC-20 allowances, and ranked recommendations. Never fabricates partial totals on RPC or price-feed failures: affected USD totals return null (never 0) with totals_complete?: false and incomplete_reads listing degraded sources."
      argument :address, :string, allow_nil?: false, constraints: @raw
      argument :fresh, :boolean

      run fn %{arguments: args}, _ ->
        case WalletXray.scan(args.address, fresh: args[:fresh] == true) do
          {:ok, snapshot} ->
            {:ok, snapshot}

          {:error, reason} ->
            {status, msg} = WalletXray.refusal(reason)
            {:error, Refusal.new(status, Atom.to_string(reason), msg)}
        end
      end
    end
  end

  defp market(i, fun, unwrap? \\ false) do
    res = i.arguments |> MarketAnswer.params() |> fun.()
    if unwrap?, do: ApiError.data(res), else: res
  end

  policies do
    policy always() do
      forbid_if actor_attribute_equals(:role, :connected_app)
      authorize_if always()
    end

    for {actions, feature} <- [
          {[:after_hour_stocks_list, :after_hour_stocks_series], :exposure},
          {[:trade_assets, :trade_quote], :trade}
        ] do
      policy action(actions) do
        authorize_if {RegentsWeb.Autolaunch.AgentTools.FeatureEnabled, feature: feature}
      end
    end
  end
end
