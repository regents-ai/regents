defmodule RegentsWeb.Autolaunch.TradeLive do
  @moduledoc false
  use RegentsWeb, :live_view

  import RegentsWeb.Autolaunch.Components.AutolaunchHelpers,
    only: [
      compact_amount: 1,
      compact_amount: 2,
      current_human_id: 1,
      grouped_decimal_str: 1,
      grouped_int: 1,
      monogram: 1,
      pluralize: 3,
      round_decimal: 2,
      valid_datetime: 1,
      valid_timestamp?: 1
    ]

  alias Phoenix.LiveView.{AsyncResult, JS}
  alias Regent.Primitives, as: P
  alias Regents.Autolaunch.{Automations, MarketIntelligence}
  alias Regents.Autolaunch.Chain.{Abi, Multicall, Rpc}
  alias Regents.Autolaunch.Earn.Amount
  alias Regents.Autolaunch.Stocks.MarketData
  alias Regents.Autolaunch.Trade.{Answer, Catalog, Quote, Spreads}

  alias RegentsWeb.Autolaunch.{
    BreakUiFixtures,
    PublicDocuments,
    StockLive,
    TradeAnswer,
    TradeComponent,
    UsdValue
  }

  alias RegentsWeb.Autolaunch.Components.{StockSelect, SwapForm}
  alias RegentsWeb.Chain.TokenDisplay
  alias RegentsWeb.NotFoundError

  defmodule WalletPanel do
    @moduledoc false
    use Phoenix.LiveComponent

    def mount(socket) do
      {:ok, socket} = TradeComponent.mount(socket)
      {:ok, attach_hook(socket, :quote_clock, :after_render, &report_review/1)}
    end

    defdelegate update(assigns, socket), to: TradeComponent
    defdelegate render(assigns), to: TradeComponent
    defdelegate handle_event(event, params, socket), to: TradeComponent
    defdelegate handle_async(name, result, socket), to: TradeComponent

    defp report_review(s) do
      if connected?(s) and changed?(s, :review) do
        open? = not is_nil(s.assigns.review)
        Process.put({__MODULE__, :review_open?}, open?)
        send(self(), {:trade_review, open?})
      end

      s
    end
  end

  @stable %{base: "USDC", robinhood: "USDG"}
  @popular %{
    base: ~w(ETH WETH cbBTC AERO NVDAc TSLAc),
    robinhood: ~w(NVDA PLTR TSLA AAPL SGOV SPY)
  }
  @strategy_presets [
    {"idle_cash_to_tbill_sgov", "Park idle cash in SGOV",
     %{"amount" => "100", "preference" => "sgov"}},
    {"optimize_yield", "Optimize USDC/USDG yield", %{"amount" => "100"}},
    {"stock_rotation", "Rotate AAPL → NVDA",
     %{"amount" => "1", "chain" => "robinhood", "sell" => "AAPL", "buy" => "NVDA"}},
    {"best_stock_execution", "Best-chain NVDA execution",
     %{"amount" => "100", "symbol" => "NVDA"}}
  ]
  @strategy_goals [
    {"best_stock_execution", "Compare execution"},
    {"optimize_yield", "Compare yields"},
    {"idle_cash_to_tbill_sgov", "Park idle USDG"},
    {"stock_rotation", "Rotate stocks"}
  ]
  @yield_inputs [
    {"strategy-product", "current_product", "Current vault", nil, "Earn product ID, if invested"},
    {"strategy-rate", "current_apy_bps", "Current APY (bps)", "numeric", nil},
    {"strategy-gas", "gas_usd", "Gas (USD)", "decimal", nil},
    {"strategy-observed", "vault_apys", "Observed rates", nil,
     "JSON of Earn product IDs to APY in bps"}
  ]
  @slippage_options [{10, "0.10%"}, {50, "0.50%"}, {100, "1.00%"}, {300, "3.00%"}]
  @empty_balances %{sell: nil, buy: nil}
  @page_size 25

  def mount(params, _session, socket) do
    break_mode = BreakUiFixtures.resolve_mode(params)

    if BreakUiFixtures.active?(break_mode) do
      {:ok,
       socket
       |> assign_new(:quote_reader, fn -> &Quote.quote/1 end)
       |> assign_new(:session_lease, fn -> nil end)
       |> assign(PublicDocuments.page("/autolaunch/trade"))
       |> assign(
         active_tab: trade_tab(params),
         wallet: nil,
         picker: nil,
         search: "",
         category: "all",
         spread_symbol: nil,
         rate_flipped?: false,
         prepare_open?: false,
         strategy_inputs: %{"goal" => "optimize_yield", "amount" => "100"},
         done: nil,
         section_limits: %{},
         break_ui_mode: break_mode
       )
       |> assign(BreakUiFixtures.trade(break_mode))}
    else
      if !Catalog.enabled?(), do: raise(NotFoundError)
      {:ok, %{automations: automations}} = Automations.list()
      chains = Catalog.active_chains()

      {:ok,
       socket
       |> assign_new(:quote_reader, fn -> &Quote.quote/1 end)
       |> assign_new(:session_lease, fn -> nil end)
       |> assign(PublicDocuments.page("/autolaunch/trade"))
       |> assign(pair_from_params(params, chains))
       |> assign(
         active_tab: trade_tab(params),
         chains: chains,
         wallet: nil,
         balances: @empty_balances,
         picker: nil,
         search: "",
         category: "all",
         spread_symbol: nil,
         rate: AsyncResult.loading(),
         asset_pair: nil,
         quote: AsyncResult.loading(),
         quote_error: nil,
         scan: nil,
         last_scan: %{
           amount: "100",
           spreads: ranked(MarketIntelligence.snapshot(live?: false).spreads),
           errors: []
         },
         rate_flipped?: false,
         counterpart: nil,
         prepare_open?: false,
         refresh_timer: nil,
         refresh_at: nil,
         plan: nil,
         strategy_inputs: %{
           "goal" => "best_stock_execution",
           "amount" => "100",
           "symbol" => "NVDA"
         },
         automations: automations,
         done: nil,
         section_limits: %{},
         break_ui_mode: :demo
       )
       |> schedule_refresh()}
    end
  end

  def handle_params(params, _uri, socket) do
    break_mode = BreakUiFixtures.resolve_mode(params, socket.assigns)

    cond do
      BreakUiFixtures.active?(break_mode) ->
        socket =
          socket
          |> assign(active_tab: trade_tab(params), picker: nil)
          |> maybe_apply_trade_break_mode(break_mode)

        {:noreply, socket}

      trade_tab(params) == :overview ->
        {:noreply,
         socket
         |> assign(PublicDocuments.page("/autolaunch/trade"))
         |> assign(active_tab: :overview, picker: nil)
         |> schedule_refresh()}

      true ->
        pair = pair_from_params(params, socket.assigns.chains)
        ticker = if params["buy"] && !params["sell"], do: dual_ticker(pair.chain, pair.buy)

        {:noreply,
         socket
         |> assign(active_tab: trade_tab(params), spread_symbol: ticker, picker: nil)
         |> assign_metadata(pair, params)
         |> apply_pair(pair)
         |> schedule_refresh()}
    end
  end

  defp maybe_apply_trade_break_mode(socket, break_mode) do
    if break_mode != socket.assigns[:break_ui_mode] do
      socket
      |> assign(break_ui_mode: break_mode, section_limits: %{})
      |> assign(BreakUiFixtures.trade(break_mode))
    else
      socket
    end
  end

  def handle_event("switch_tab", %{"tab" => tab}, s) do
    target = normalize_tab(tab)

    if connected?(s) do
      params = trade_query_params(s.assigns, target)
      {:noreply, push_patch(s, to: "/autolaunch/trade?" <> URI.encode_query(params))}
    else
      {:noreply, assign(s, active_tab: target)}
    end
  end

  def handle_event("select_chain", %{"chain" => req}, s) do
    with {:ok, ch} <- Catalog.normalize_chain(req),
         true <- ch in s.assigns.chains and ch != s.assigns.chain do
      change_pair(s, pair_from_params(%{"chain" => req}, s.assigns.chains))
    else
      _ -> {:noreply, s}
    end
  end

  def handle_event("toggle_rate", _, s), do: {:noreply, update(s, :rate_flipped?, &(!&1))}

  def handle_event("select_preset", %{"preset" => goal}, s) do
    case List.keyfind(@strategy_presets, goal, 0) do
      {^goal, _, defaults} -> handle_event("preview_strategy", Map.put(defaults, "goal", goal), s)
      nil -> {:noreply, s}
    end
  end

  def handle_event("open_picker", %{"leg" => leg}, s) when leg in ~w(sell buy),
    do: {:noreply, s |> assign(picker: leg, search: "", category: "all") |> schedule_refresh()}

  def handle_event("close_picker", _, s),
    do: {:noreply, s |> assign(picker: nil) |> schedule_refresh()}

  def handle_event("search_assets", %{"search" => q}, s) when is_binary(q),
    do: {:noreply, assign(s, search: String.slice(q, 0, 80))}

  def handle_event("filter_assets", %{"category" => c}, s) when c in ~w(all stocks crypto),
    do: {:noreply, assign(s, category: c)}

  def handle_event("select_asset", %{"symbol" => sym}, s),
    do: select_asset(s, s.assigns.picker, sym)

  def handle_event("select_sell", %{"sell" => sym}, s), do: select_asset(s, "sell", sym)
  def handle_event("select_buy", %{"buy" => sym}, s), do: select_asset(s, "buy", sym)

  def handle_event("swap_direction", _, s),
    do:
      change_pair(s, %{
        sell: asset_param(s.assigns.buy_asset),
        buy: asset_param(s.assigns.sell_asset)
      })

  def handle_event("change_amount", %{"amount" => amt}, s)
      when is_binary(amt) and byte_size(amt) <= 64 do
    if valid_amount?(amt, s.assigns.sell_asset.decimals),
      do: change_pair(s, %{amount: String.trim(amt)}, true),
      else: {:noreply, s |> assign(amount: amt) |> fetch_quote()}
  end

  def handle_event("portion", %{"percent" => pct}, s) when pct in ~w(25 50 75 100) do
    case s.assigns.balances.sell do
      bal when is_integer(bal) and bal > 0 ->
        amt = Amount.text(div(bal * String.to_integer(pct), 100), s.assigns.sell_asset.decimals)
        handle_event("change_amount", %{"amount" => amt}, s)

      _ ->
        {:noreply, s}
    end
  end

  def handle_event("select_slippage", %{"bps" => v}, s) do
    if bps = slippage(v), do: change_pair(s, %{slippage_bps: bps}, true), else: {:noreply, s}
  end

  def handle_event("scan_spreads", params, s) do
    p = params |> Map.take(~w(amount symbols)) |> Map.reject(&(elem(&1, 1) == ""))

    {:noreply,
     s
     |> cancel_async(:scan)
     |> assign(scan: :loading)
     |> start_async(:scan, fn -> TradeAnswer.spreads(p) end)}
  end

  def handle_event("strategy_inputs", params, s),
    do: {:noreply, assign(s, strategy_inputs: Map.delete(params, "_target"), plan: nil)}

  def handle_event("preview_strategy", params, s) do
    inputs =
      params
      |> Map.delete("_csrf_token")
      |> Map.reject(fn {_, v} -> is_binary(v) and String.trim(v) == "" end)

    {:noreply, assign(s, strategy_inputs: params, plan: TradeAnswer.plan(inputs))}
  end

  def handle_event("refresh", %{"amount" => amt}, s) when amt != s.assigns.amount,
    do: handle_event("change_amount", %{"amount" => amt}, s)

  def handle_event("refresh", _, s) do
    if BreakUiFixtures.active?(s.assigns[:break_ui_mode]),
      do: {:noreply, s},
      else: {:noreply, s |> fetch_quote() |> fetch_balances()}
  end

  def handle_event("dismiss_done", _, s), do: {:noreply, assign(s, done: nil)}

  def handle_event("show_more_trade", %{"section" => section}, s) when is_binary(section) do
    limits =
      Map.update(
        s.assigns[:section_limits] || %{},
        section,
        @page_size * 2,
        &(&1 + @page_size)
      )

    {:noreply, assign(s, :section_limits, limits)}
  end

  def handle_event(_, _, s), do: {:noreply, s}

  def handle_info(:auto_refresh_quote, s) do
    if BreakUiFixtures.active?(s.assigns[:break_ui_mode]) do
      {:noreply, s}
    else
      s =
        if connected?(s) and not paused?(s.assigns) and is_nil(s.assigns.quote.loading),
          do: fetch_quote(s, :background),
          else: s

      {:noreply, schedule_refresh(s)}
    end
  end

  def handle_info({:trade_review, open?}, s) when is_boolean(open?),
    do: {:noreply, s |> assign(prepare_open?: open?) |> schedule_refresh()}

  def handle_info({:trade_done, done}, s),
    do: {:noreply, s |> assign(done: done) |> fetch_balances()}

  def handle_info({:trade_wallet, addr}, s),
    do: {:noreply, s |> assign(wallet: addr) |> fetch_balances()}

  def handle_info(_, s), do: {:noreply, s}

  def handle_async(:balances, {:ok, {w, bal}}, %{assigns: %{wallet: w}} = s),
    do: {:noreply, assign(s, balances: bal)}

  def handle_async(:balances, {:ok, _}, s), do: {:noreply, s}
  def handle_async(:balances, {:exit, _}, s), do: {:noreply, assign(s, balances: @empty_balances)}

  def handle_async(:scan, {:ok, res}, s) do
    StockLive.cache_spreads(res)

    s =
      if match?({:ok, _}, res),
        do: assign(s, last_scan: %{elem(res, 1) | spreads: ranked(elem(res, 1).spreads)}),
        else: s

    {:noreply, assign(s, scan: res)}
  end

  def handle_async(:scan, {:exit, {:shutdown, :cancel}}, s), do: {:noreply, s}
  def handle_async(:scan, {:exit, _}, s), do: {:noreply, assign(s, scan: :failed)}

  def handle_async(:counterpart, {:ok, {:ok, other}}, s),
    do: {:noreply, assign(s, counterpart: if(paused?(s.assigns), do: nil, else: other))}

  def handle_async(:counterpart, _, s), do: {:noreply, assign(s, counterpart: nil)}
  def handle_async(:quote, _, %{assigns: %{quote: %{loading: nil}}} = s), do: {:noreply, s}

  def handle_async(:quote, res, s) do
    if s.assigns.quote.loading == :background and paused?(s.assigns),
      do: {:noreply, freeze_background_quote(s)},
      else: finish_quote(res, s)
  end

  defp finish_quote({:ok, {:ok, q}}, s),
    do: {:noreply, assign(s, quote: AsyncResult.ok(q), quote_error: nil)}

  defp finish_quote({:ok, {:error, r}}, s) do
    {_, msg} = Answer.refusal(r)
    {:noreply, assign(s, quote: AsyncResult.failed(AsyncResult.loading(), r), quote_error: msg)}
  end

  defp finish_quote({:exit, {:shutdown, :cancel}}, s), do: {:noreply, s}

  defp finish_quote({:exit, _}, s),
    do:
      {:noreply,
       assign(s,
         quote: AsyncResult.failed(AsyncResult.loading(), :chain_unavailable),
         quote_error: "Could not read live quotes just now. Try refreshing."
       )}

  defp paused?(a),
    do: !!(a.picker || a.prepare_open? || a[:review] || Process.get({WalletPanel, :review_open?}))

  defp schedule_refresh(s) do
    cancel_timer(s.assigns.refresh_timer)

    if connected?(s) and s.assigns.active_tab != :overview and not paused?(s.assigns) do
      assign(s,
        refresh_timer: Process.send_after(self(), :auto_refresh_quote, 15_000),
        refresh_at: System.system_time(:millisecond)
      )
    else
      s |> freeze_background_quote() |> assign(refresh_timer: nil, refresh_at: nil)
    end
  end

  defp cancel_timer(nil), do: :ok

  defp cancel_timer(timer) do
    if Process.cancel_timer(timer) == false do
      receive do
        :auto_refresh_quote -> :ok
      after
        0 -> :ok
      end
    end
  end

  defp freeze_background_quote(%{assigns: %{quote: %{loading: :background, result: prev}}} = s),
    do: s |> cancel_async(:quote) |> assign(quote: AsyncResult.ok(prev))

  defp freeze_background_quote(s), do: s

  defp fetch_quote(s, mode \\ :new) do
    %{
      chain: ch,
      sell_asset: sell_asset,
      buy_asset: buy_asset,
      amount: amt,
      slippage_bps: bps
    } = s.assigns

    sell = asset_param(sell_asset)
    buy = asset_param(buy_asset)
    trimmed = String.trim(amt)
    s = if mode == :new, do: s |> cancel_async(:counterpart) |> assign(counterpart: nil), else: s
    read = s.assigns.quote_reader

    if valid_amount?(trimmed, s.assigns.sell_asset.decimals) do
      req = %{chain: ch, sell: sell, buy: buy, amount: trimmed, slippage_bps: bps}

      q =
        if mode == :background and s.assigns.quote.ok?,
          do: AsyncResult.loading(s.assigns.quote, :background),
          else: AsyncResult.loading()

      s
      |> cancel_async(:quote)
      |> assign(quote: q, quote_error: nil)
      |> start_async(:quote, fn -> read.(req) end)
      |> fetch_counterpart(req)
    else
      msg = if trimmed != "", do: elem(Answer.refusal(:invalid_amount), 1)

      s
      |> cancel_async(:quote)
      |> assign(
        quote: AsyncResult.failed(AsyncResult.loading(), :invalid_amount),
        quote_error: msg
      )
    end
  end

  defp fetch_counterpart(%{assigns: %{counterpart: :loading}} = s, _), do: s

  defp fetch_counterpart(s, req) do
    other = if req.chain == :base, do: :robinhood, else: :base

    with true <- req.sell == @stable[req.chain] and other in s.assigns.chains,
         %{} = pair <- dual_pair(req.chain, req.buy) do
      request = %{req | chain: other, sell: @stable[other], buy: stock_symbol(pair, other)}
      read = s.assigns.quote_reader
      s |> assign(counterpart: :loading) |> start_async(:counterpart, fn -> read.(request) end)
    else
      _ -> s
    end
  end

  defp stock_symbol(p, :base), do: p.base_symbol
  defp stock_symbol(p, :robinhood), do: p.robinhood_symbol

  defp assign_metadata(s, pair, params) do
    if params["buy"] || params["sell"] do
      name = Catalog.chain_name(pair.chain)

      assign(s,
        page_title: "Trade #{pair.sell} → #{pair.buy} on #{name}",
        page_description:
          "Compare live quotes for #{pair.sell} to #{pair.buy} on #{name}, including venue prices and minimum receive."
      )
    else
      assign(s, PublicDocuments.page("/autolaunch/trade"))
    end
  end

  defp pair_from_params(params, chains) do
    req = normalize_chain(params["chain"])
    ch = if req in chains, do: req, else: List.first(chains, :base)

    {sell, buy} =
      resolve_assets(ch, if(is_nil(params["chain"]) or ch == req, do: params, else: %{}))

    %{
      chain: ch,
      assets: Catalog.assets(ch),
      sell: sell.symbol,
      buy: buy.symbol,
      sell_asset: sell,
      buy_asset: buy,
      amount: normalized_amount(params["amount"], sell.decimals),
      slippage_bps: slippage(params["slippage"]) || 50
    }
  end

  defp normalize_chain(v) when is_binary(v) and byte_size(v) <= 16 do
    case Catalog.normalize_chain(String.downcase(v)) do
      {:ok, c} -> c
      _ -> nil
    end
  end

  defp normalize_chain(_), do: nil

  defp resolve_assets(ch, params) do
    {ds, db} = if ch == :base, do: {"USDC", "ETH"}, else: {"USDG", "NVDA"}

    with {:ok, sell} <- Catalog.resolve_asset(ch, Map.get(params, "sell", ds)),
         {:ok, buy} <- Catalog.resolve_asset(ch, Map.get(params, "buy", db)),
         true <- sell.address != buy.address do
      {sell, buy}
    else
      _ ->
        {:ok, sell} = Catalog.find_asset(ch, ds)
        {:ok, buy} = Catalog.find_asset(ch, db)
        {sell, buy}
    end
  end

  defp asset_param(%{category: "custom", address: addr}), do: addr
  defp asset_param(%{symbol: sym}), do: sym

  defp normalized_amount(amt, dec),
    do: if(valid_amount?(amt, dec), do: String.trim(amt), else: "100")

  defp valid_amount?(a, dec) when is_binary(a) and byte_size(a) <= 64,
    do: match?({:valid, _}, Amount.entry(a, dec))

  defp valid_amount?(_, _), do: false

  defp slippage(v) when is_binary(v) and byte_size(v) <= 4 do
    case Integer.parse(v) do
      {bps, ""} when bps in 1..1000 -> bps
      _ -> nil
    end
  end

  defp slippage(_), do: nil
  defp dual_ticker(ch, sym), do: with(%{} = p <- dual_pair(ch, sym), do: p.ticker)
  defp dual_pair(ch, sym), do: Enum.find(Catalog.stock_pairs(), &(stock_symbol(&1, ch) == sym))

  defp select_asset(s, leg, req) when leg in ~w(sell buy) do
    %{chain: ch, sell_asset: sell_asset, buy_asset: buy_asset} = s.assigns

    case Catalog.resolve_asset(ch, req) do
      {:ok, picked} ->
        picked_id = asset_param(picked)
        sell_id = asset_param(sell_asset)
        buy_id = asset_param(buy_asset)

        pair =
          if leg == "sell",
            do: %{
              sell: picked_id,
              buy: if(picked.address == buy_asset.address, do: sell_id, else: buy_id)
            },
            else: %{
              buy: picked_id,
              sell: if(picked.address == sell_asset.address, do: buy_id, else: sell_id)
            }

        change_pair(s, pair)

      _ ->
        {:noreply, s}
    end
  end

  defp select_asset(s, _, _), do: {:noreply, s}

  defp change_pair(s, changes, replace \\ false) do
    base = %{
      chain: s.assigns.chain,
      sell: asset_param(s.assigns.sell_asset),
      buy: asset_param(s.assigns.buy_asset),
      amount: s.assigns.amount,
      slippage_bps: s.assigns.slippage_bps
    }

    p = Map.merge(base, changes)
    {:ok, sell} = Catalog.resolve_asset(p.chain, p.sell)

    params = %{
      "chain" => Atom.to_string(p.chain),
      "sell" => p.sell,
      "buy" => p.buy,
      "amount" => normalized_amount(p.amount, sell.decimals),
      "slippage" => Integer.to_string(p.slippage_bps)
    }

    if connected?(s),
      do:
        {:noreply,
         push_patch(s, to: "/autolaunch/trade?" <> URI.encode_query(params), replace: replace)},
      else: handle_params(params, nil, s)
  end

  defp apply_pair(s, pair) do
    key = {pair.chain, pair.sell, pair.buy}
    reload? = s.assigns.asset_pair != key

    s =
      s
      |> assign(pair)
      |> assign(asset_pair: key, rate_flipped?: !reload? and s.assigns.rate_flipped?)
      |> fetch_quote()

    if reload?, do: s |> fetch_balances() |> fetch_rate(), else: s
  end

  defp fetch_balances(s) do
    %{wallet: w, chain: ch, sell_asset: sell, buy_asset: buy} = s.assigns
    s = s |> cancel_async(:balances) |> assign(balances: @empty_balances)

    if w,
      do:
        start_async(s, :balances, fn ->
          {w, bounded_balances(ch, w, sell, buy)}
        end),
      else: s
  end

  defp bounded_balances(ch, w, sell, buy) do
    res =
      Task.Supervisor.async_stream_nolink(
        Regents.Autolaunch.TaskSupervisor,
        [{sell, buy}],
        fn {s, b} -> read_balances(ch, w, s, b) end,
        timeout: 3_000,
        on_timeout: :kill_task
      )

    case Enum.to_list(res) do
      [{:ok, bal}] -> bal
      _ -> @empty_balances
    end
  end

  defp read_balances(ch, w, sell, buy) do
    erc20_call = Abi.encode_erc20("balance_of", [w])
    eth_call = {Multicall.address(), RegentChain.Call.encode("getEthBalance(address)", [w])}

    call_for = fn asset ->
      if Catalog.native?(asset),
        do: eth_call,
        else: {asset.address, erc20_call}
    end

    with {:ok, lab} <- Catalog.lab(ch),
         opts = Catalog.rpc_opts(ch, lab),
         {:ok, head} <- Rpc.latest_block(opts),
         {:ok, [s, b]} <- Multicall.read([call_for.(sell), call_for.(buy)], head, opts) do
      %{sell: balance_units(s), buy: balance_units(b)}
    else
      _ -> @empty_balances
    end
  end

  defp balance_units(<<u::256>>), do: u
  defp balance_units(_), do: nil

  defp fetch_rate(%{assigns: %{chain: ch, sell_asset: sell, buy_asset: buy}} = s) do
    asset = priced_asset(sell, buy)
    assign_async(s, :rate, fn -> {:ok, %{rate: asset_rate(ch, asset)}} end, reset: true)
  end

  defp asset_rate(_, nil), do: nil

  defp asset_rate(ch, a) do
    case Catalog.lab(ch) do
      {:ok, %{chain_id: id}} when id == a.chain_id ->
        if a.category == "stock", do: MarketData.stock_price(ch, a.symbol), else: Decimal.new(1)

      _ ->
        nil
    end
  end

  defp priced_asset(sell, buy),
    do:
      Enum.find([buy, sell], &(&1.symbol in ["USDC", "USDG"])) ||
        Enum.find([buy, sell], &(&1.category == "stock"))

  defp unit_rate(q, flipped?, rate) do
    with %Decimal{} = sold <- positive_decimal(q.formatted_in),
         %Decimal{} = bought <- positive_decimal(q.best.formatted_out) do
      if q.sell.symbol in ["USDC", "USDG"] != flipped?,
        do: format_rate(q.buy.symbol, Decimal.div(sold, bought), q.sell.symbol, rate),
        else: format_rate(q.sell.symbol, Decimal.div(bought, sold), q.buy.symbol, rate)
    end
  end

  defp positive_decimal(t) when is_binary(t) and byte_size(t) <= 256 do
    if Regex.match?(~r/\A\d+(?:\.\d+)?\z/, t) do
      v = Decimal.new(t)
      if Decimal.positive?(v), do: v
    end
  end

  defp positive_decimal(_), do: nil

  defp format_rate(u, p, cur, %{result: %Decimal{} = rate}) when cur in ["USDC", "USDG"] do
    v = Decimal.mult(p, rate)
    "1 #{u} ≈ #{UsdValue.dollars(if Decimal.gte?(v, 1), do: Decimal.round(v, 2), else: v)}"
  end

  defp format_rate(u, p, cur, _) do
    r = Decimal.round(p, 8, :down)

    txt =
      if Decimal.equal?(r, 0),
        do: "<0.00000001",
        else: r |> Decimal.normalize() |> Decimal.to_string(:normal)

    "1 #{u} ≈ #{txt} #{cur}"
  end

  defp best_chain(%{ok?: true, loading: nil, result: q}, other, amt, slip) when is_map(other) do
    with true <- q.sell.symbol == @stable[q.chain],
         ticker when is_binary(ticker) <- dual_ticker(q.chain, q.buy.symbol),
         true <- other.chain != q.chain and other.sell.symbol == @stable[other.chain],
         ^ticker <- dual_ticker(other.chain, other.buy.symbol),
         legs = %{q.chain => spread_leg(q), other.chain => spread_leg(other)},
         true <-
           Enum.all?(legs, fn {_, l} ->
             (System.system_time(:second) - l.timestamp) in -15..120
           end),
         %{cheaper_chain: cheaper} <- Spreads.compute_spread(legs.base, legs.robinhood),
         true <- cheaper == Atom.to_string(other.chain),
         bps when bps >= 10 <- discount_bps(q, other) do
      %{
        chain: Catalog.chain_name(other.chain),
        ticker: ticker,
        bps: bps,
        url:
          buy_url(
            other.chain,
            other.buy.symbol,
            amt,
            if(slip == 50, do: [], else: [slippage: slip])
          )
      }
    else
      _ -> nil
    end
  end

  defp best_chain(_, _, _, _), do: nil

  defp discount_bps(q, other) do
    active = q.best.amount_out * 10 ** other.buy.decimals
    alt = other.best.amount_out * 10 ** q.buy.decimals
    div((alt - active) * 10_000, alt)
  end

  defp spread_leg(q),
    do: %{
      symbol: q.buy.symbol,
      amount_in: q.amount_in,
      in_decimals: q.sell.decimals,
      amount_out: q.best.amount_out,
      decimals: q.buy.decimals,
      timestamp: q.block.timestamp
    }

  defp buy_url(ch, sym, amt, extra \\ []),
    do:
      "/autolaunch/trade?" <>
        URI.encode_query([chain: ch, sell: @stable[ch], buy: sym, amount: amt] ++ extra)

  defp usd_summary(q, %{ok?: true, result: %Decimal{} = rate}) do
    {lbl, amt} =
      if priced_asset(q.sell, q.buy) == q.buy,
        do: {"Estimated value ", q.best.formatted_out},
        else: {"Sell value ", q.formatted_in}

    if v = positive_decimal(amt), do: lbl <> UsdValue.dollars(Decimal.mult(v, rate))
  end

  defp usd_summary(_, _), do: nil

  defp savings([best, next | _]) when is_integer(next.amount_out) and next.amount_out > 0,
    do: %{
      bps: div((best.amount_out - next.amount_out) * 10_000, next.amount_out),
      label: next.label,
      tied?: best.amount_out == next.amount_out
    }

  defp savings(_), do: nil

  defp popular_assets(ch, assets),
    do: for(sym <- @popular[ch], a <- assets, a.symbol == sym, do: a)

  defp presets(s) when s in ~w(USDC USDG EURC USDS sUSDS DAI USDT), do: ~w(10 100 1000)
  defp presets(s) when s in ~w(cbBTC tBTC), do: ~w(0.005 0.01 0.05)
  defp presets(s) when s in ~w(ETH WETH cbETH wstETH weETH rETH), do: ~w(0.05 0.25 1)
  defp presets(_), do: ~w(1 10 100)

  defp slippage_options(bps),
    do:
      if(List.keymember?(@slippage_options, bps, 0),
        do: @slippage_options,
        else: Enum.sort([{bps, Rpc.format_units(bps, 2) <> "%"} | @slippage_options])
      )

  defp trade_tab(params) do
    if Enum.any?(~w(tab chain sell buy amount slippage), &Map.has_key?(params, &1)),
      do: normalize_tab(params["tab"]),
      else: :overview
  end

  defp normalize_tab("spreads"), do: :spreads
  defp normalize_tab("automations"), do: :automations
  defp normalize_tab(_), do: :swap

  defp trade_query_params(a, tab) do
    params = %{
      "chain" => Atom.to_string(a.chain),
      "sell" => asset_param(a.sell_asset),
      "buy" => asset_param(a.buy_asset),
      "amount" => normalized_amount(a.amount, a.sell_asset.decimals),
      "slippage" => Integer.to_string(a.slippage_bps)
    }

    if tab == :swap, do: params, else: Map.put(params, "tab", Atom.to_string(tab))
  end

  def render(assigns) do
    wallet_c = %{
      module: WalletPanel,
      id: "trade-wallet-panel",
      chain: assigns.chain,
      sell: asset_param(assigns.sell_asset),
      buy: asset_param(assigns.buy_asset),
      amount: assigns.amount,
      slippage_bps: assigns.slippage_bps,
      quote_ready?: assigns.quote.ok?,
      session_lease: assigns.session_lease,
      current_human_id: current_human_id(assigns[:access_context])
    }

    assigns =
      assign(assigns,
        active_tab: assigns[:active_tab] || :swap,
        section_limits: assigns[:section_limits] || %{},
        stable_symbol: @stable[assigns.chain],
        slippage_options: slippage_options(assigns.slippage_bps),
        wallet_c: wallet_c
      )

    ~H"""
    <article id="trade-workspace" class="trade" phx-hook=".TradeHashTabs">
      <SwapForm.toast :if={@done} id="trade-done" title={@done.title} lines={[@done.line]} />
      <RegentsWeb.Components.TradeGallery.gallery :if={@active_tab == :overview} />
      <header :if={@active_tab != :overview} class="trade__header">
        <div class="trade__intro">
          <.link patch="/autolaunch/trade" class="market-back">← All trade products</.link>
          <h1>
            {%{swap: "Swap", spreads: "Spreads & Planner", automations: "Automations & MCP"}[
              @active_tab
            ]}
          </h1>
          <p :if={@active_tab == :swap}>
            Compare live swap quotes on Base and Robinhood Chain.
            <.link navigate={~p"/autolaunch/stocks"}>Browse stocks</.link>
            <span :if={Regents.Autolaunch.Options.Config.enabled?()}>
              · <.link navigate={~p"/autolaunch/options"}>Compare options</.link>
            </span>
          </p>
        </div>
        <P.last_read
          :if={@active_tab == :swap}
          id="trade-read"
          at={@quote.ok? && valid_datetime(@quote.result.block.timestamp)}
          phx-click="refresh"
          label="Refresh live quotes"
        />
      </header>
      <div
        :if={@active_tab != :overview}
        id="trade-tabs"
        class="autolaunch-tabs"
        role="tablist"
        aria-label="Trade views"
      >
        <button
          :for={
            {key, label} <- [
              {:swap, "Swap"},
              {:spreads, "Spreads & Planner"},
              {:automations, "Automations & MCP"}
            ]
          }
          type="button"
          role="tab"
          id={"trade-tab-#{key}"}
          data-trade-tab={key}
          aria-selected={to_string(@active_tab == key)}
          aria-controls={"trade-panel-#{key}"}
          phx-click="switch_tab"
          phx-value-tab={key}
        >
          {label}
        </button>
      </div>
      <div
        :if={@active_tab == :swap}
        id="trade-panel-swap"
        class="autolaunch-tab-panel"
        role="tabpanel"
        aria-labelledby="trade-tab-swap"
      >
        <div class="trade__chains" role="group" aria-label="Network">
          <button
            :for={c <- @chains}
            type="button"
            class="trade__pill"
            aria-pressed={to_string(@chain == c)}
            phx-click="select_chain"
            phx-value-chain={Atom.to_string(c)}
          >
            {Catalog.chain_name(c)}
          </button>
        </div>
        <section class="trade__grid">
          <div class="trade__card">
            <nav class="trade__popular" aria-label="Popular pairs">
              <span class="trade__label">Popular pairs</span>
              <div class="trade__chips">
                <.link
                  :for={a <- popular_assets(@chain, @assets)}
                  patch={
                    buy_url(@chain, a.symbol, normalized_amount(@amount, 6), slippage: @slippage_bps)
                  }
                  class="trade__pill"
                  aria-current={if @sell == @stable_symbol and @buy == a.symbol, do: "true"}
                >
                  <.asset_mark asset={a} />{a.symbol}
                </.link>
              </div>
            </nav>
            <div class="trade__selectors">
              <.asset_leg
                leg="sell"
                label="Sell"
                asset={@sell_asset}
                balance={@balances[:sell]}
                open={@picker == "sell"}
              />
              <button
                type="button"
                class="trade__flip"
                phx-click={JS.push("swap_direction") |> JS.transition("trade__flip--turn", time: 200)}
                aria-label="Swap sell and buy assets"
                title="Swap direction"
              ><span class="trade__flip-glyph" aria-hidden="true">↔</span></button>
              <.asset_leg
                leg="buy"
                label="Buy"
                asset={@buy_asset}
                balance={@balances[:buy]}
                open={@picker == "buy"}
              />
            </div>
            <.asset_picker
              :if={@picker}
              leg={@picker}
              chain={@chain}
              selected={if @picker == "sell", do: @sell, else: @buy}
              assets={@assets}
              search={@search}
              category={@category}
            />
            <form phx-change="change_amount" phx-submit="refresh" class="rg-field trade__amount">
              <div class="trade__amount-head">
                <label for="trade-amount">Amount ({@sell})</label>
                <div
                  :if={is_integer(@balances[:sell]) and @balances[:sell] > 0}
                  class="trade__presets"
                  role="group"
                  aria-label="Portion of sell balance"
                >
                  <button
                    :for={{p, l} <- [{25, "25%"}, {50, "50%"}, {75, "75%"}, {100, "Max"}]}
                    type="button"
                    class="trade__pill"
                    phx-click="portion"
                    phx-value-percent={p}
                  >{l}</button>
                </div>
              </div>
              <div class="trade__amount-row">
                <input
                  id="trade-amount"
                  name="amount"
                  type="text"
                  value={@amount}
                  inputmode="decimal"
                  maxlength="64"
                  autocomplete="off"
                  spellcheck="false"
                  phx-debounce="300"
                  placeholder="100"
                />
                <div
                  :if={@balances[:sell] in [nil, 0]}
                  class="trade__presets"
                  role="group"
                  aria-label={"Presets in #{@sell}"}
                >
                  <button
                    :for={p <- presets(@sell)}
                    type="button"
                    class="trade__pill"
                    phx-click="change_amount"
                    phx-value-amount={p}
                  >
                    {if @sell in ["USDC", "USDG"], do: "$"}{p}
                  </button>
                </div>
              </div>
            </form>
            <div class="trade__slippage" role="group" aria-label="Max slippage">
              <span class="trade__label">Max slippage</span>
              <div class="trade__presets">
                <button
                  :for={{bps, label} <- @slippage_options}
                  type="button"
                  class="trade__pill"
                  aria-pressed={to_string(@slippage_bps == bps)}
                  phx-click="select_slippage"
                  phx-value-bps={bps}
                >
                  {label}
                </button>
              </div>
            </div>
            <.live_component {@wallet_c} />
          </div>
          <div class="trade__card">
            <div class="trade__card-head">
              <h2>Live quotes</h2><span class="trade__badge">{Catalog.chain_name(@chain)}</span>
            </div>
            <div class="trade__refresh">
              <%= cond do %>
                <% @prepare_open? -> %>
                  Paused while reviewing
                <% @picker -> %>
                  Paused while choosing an asset
                <% @refresh_at -> %>
                  Auto-refreshes every 15s ·
                  <span
                    id="trade-countdown"
                    phx-hook="Countdown"
                    data-format="seconds"
                    data-done="Refreshing…"
                    data-now={@refresh_at}
                    data-closes-at={@refresh_at + 15_000}
                  >15 seconds left</span>
                <% true -> %>
                  Auto-refresh starts when connected
              <% end %>
            </div>
            <section class="trade__quote-results" aria-label="Quote results" tabindex="0">
              <div :if={@quote.loading && !@quote.ok?} class="trade__waiting" aria-busy="true">
                <span class="loading-block"></span>
              </div>
              <p :if={@quote_error} class="trade__error" role="alert">{@quote_error}</p>
              <div :if={@quote.ok?} class="trade__summary">
                <div class="trade__best">
                  <span class="trade__label">Best estimated receive</span>
                  <strong title={"#{@quote.result.best.formatted_out} #{@quote.result.buy.symbol}"}>
                    {TokenDisplay.quote_amount(@quote.result.best.formatted_out)} {@quote.result.buy.symbol}
                  </strong>
                  <small :if={v = usd_summary(@quote.result, @rate)}>{v}</small>
                  <div
                    :if={u = unit_rate(@quote.result, @rate_flipped?, @rate)}
                    class="trade__unit-rate"
                  >
                    <b>{u}</b>
                    <button
                      type="button"
                      class="trade__pill"
                      phx-click="toggle_rate"
                      aria-label="Flip unit price"
                      aria-pressed={to_string(@rate_flipped?)}
                    >Flip rate</button>
                  </div>
                  <small title={"#{@quote.result.formatted_min_out} #{@quote.result.buy.symbol}"}>
                    Min receive {TokenDisplay.quote_amount(@quote.result.formatted_min_out)} {@quote.result.buy.symbol}
                  </small>
                </div>
                <aside
                  :if={b = best_chain(@quote, @counterpart, @amount, @slippage_bps)}
                  class="trade__cross-chain"
                >
                  <strong>{b.chain} is {grouped_int(b.bps)} bps cheaper for ${grouped_decimal_str(
                    @amount
                  )} {b.ticker}</strong>
                  <.link patch={b.url}>Switch to {b.chain} →</.link>
                </aside>
                <p
                  :for={w <- List.wrap(@quote.result[:warnings])}
                  class="trade__spread-warning"
                  role="status"
                >
                  Quote warning · {w}
                </p>
                <p :if={@slippage_bps > 200} class="trade__spread-warning">
                  High slippage tolerance · Check the minimum receive.
                </p>
                <div :if={s = savings(@quote.result.quotes)} class="trade__comparison">
                  <strong :if={s.bps > 0}>+{grouped_int(s.bps)} bps better than {s.label}</strong>
                  <span :if={s.bps == 0}>{if s.tied?,
                    do: "Same output as",
                    else: "Less than 1 bp better than"} {s.label}</span>
                  <span :if={s.bps >= 100} class="trade__spread-warning">Wide venue spread · Review the minimum receive.</span>
                </div>
                <% {viable_quotes, illiquid_quotes} = split_illiquid_quotes(@quote.result) %>
                <% viable_limit = section_limit(@section_limits, "viable") %>
                <% shown_viable = Enum.take(viable_quotes, viable_limit) %>
                <div class="trade__venues">
                  <.trade_venue_row
                    :for={v <- shown_viable}
                    venue={v}
                    best_amount_out={@quote.result.best.amount_out}
                    buy_symbol={@quote.result.buy.symbol}
                  />
                </div>
                <div :if={length(viable_quotes) > length(shown_viable)} class="market-list__more">
                  <p class="trade__label">
                    Showing 1–{grouped_int(length(shown_viable))} of {grouped_int(
                      length(viable_quotes)
                    )} {pluralize(length(viable_quotes), "route", "routes")}.
                  </p>
                  <P.button
                    type="button"
                    variant="secondary"
                    phx-click="show_more_trade"
                    phx-value-section="viable"
                  >
                    Show more routes
                  </P.button>
                </div>
                <P.disclosure
                  :if={illiquid_quotes != []}
                  id="trade-illiquid-venues"
                  summary={"#{grouped_int(length(illiquid_quotes))} illiquid #{pluralize(length(illiquid_quotes), "pool", "pools")} hidden"}
                  phx-mounted={Phoenix.LiveView.JS.ignore_attributes(["open"])}
                >
                  <% illiquid_limit = section_limit(@section_limits, "illiquid") %>
                  <% shown_illiquid = Enum.take(illiquid_quotes, illiquid_limit) %>
                  <div class="trade__venues">
                    <.trade_venue_row
                      :for={v <- shown_illiquid}
                      venue={v}
                      best_amount_out={@quote.result.best.amount_out}
                      buy_symbol={@quote.result.buy.symbol}
                    />
                  </div>
                  <div
                    :if={length(illiquid_quotes) > length(shown_illiquid)}
                    class="market-list__more"
                  >
                    <p class="trade__label">
                      Showing 1–{grouped_int(length(shown_illiquid))} of {grouped_int(
                        length(illiquid_quotes)
                      )} illiquid {pluralize(length(illiquid_quotes), "pool", "pools")}.
                    </p>
                    <P.button
                      type="button"
                      variant="secondary"
                      phx-click="show_more_trade"
                      phx-value-section="illiquid"
                    >
                      Show more pools
                    </P.button>
                  </div>
                </P.disclosure>
                <% ts = valid_datetime(@quote.result.block.timestamp) %>
                <p class="trade__block">
                  Quoted at block {grouped_int(@quote.result.block.number)} (Chain ID {trade_chain_id(
                    @chain
                  )})<span :if={ts}>,
                  <time datetime={DateTime.to_iso8601(ts)}>{Calendar.strftime(
                    ts,
                    "%-d %b %Y, %H:%M:%S UTC"
                  )}</time></span>
                  ·
                  Route: {@quote.result.best.label} ·
                  Sell <code>{@quote.result.sell[:address] || @quote.result.sell.symbol}</code>
                  →
                  Buy <code>{@quote.result.buy[:address] || @quote.result.buy.symbol}</code>.
                  Pre-execution quote only — displayed price does not guarantee pool depth or fill.
                </p>
                <div class="trade__evidence-actions">
                  <P.copy_button
                    id="trade-copy-evidence"
                    text={quote_evidence_json(@chain, @quote.result, ts)}
                    variant="secondary"
                  >
                    Copy quote evidence JSON
                  </P.copy_button>
                </div>
              </div>
            </section>
          </div>
        </section>
      </div>
      <div
        :if={@active_tab == :spreads}
        id="trade-panel-spreads"
        class="autolaunch-tab-panel"
        role="tabpanel"
        aria-labelledby="trade-tab-spreads"
      >
        <.research
          spread_symbol={@spread_symbol}
          scan={@scan}
          last_scan={@last_scan}
          chains={@chains}
          plan={@plan}
          strategy_inputs={@strategy_inputs}
          section_limits={@section_limits}
        />
      </div>
      <div
        :if={@active_tab == :automations}
        id="trade-panel-automations"
        class="autolaunch-tab-panel"
        role="tabpanel"
        aria-labelledby="trade-tab-automations"
      >
        <section id="automations" class="trade__agent" aria-label="Recurring agent reads">
          <h2>Automations</h2>
          <% auto_limit = section_limit(@section_limits, "automations") %>
          <% shown_autos = Enum.take(@automations, auto_limit) %>
          <table class="market-comparison" aria-label="Automation schedules" id="automation-schedules">
            <thead>
              <tr>
                <th scope="col">Automation</th><th scope="col" class="market-comparison__amount">
                  Schedule
                </th>
              </tr>
            </thead>
            <tbody>
              <tr :for={i <- shown_autos}>
                <th scope="row">
                  <a href={i.bundle_url} title={i.title}>{i.title}
                  <Regent.Icons.icon name="arrow-up-right" /></a>
                </th>
                <td data-label="Schedule" class="market-comparison__amount">
                  <span title={"Cron (UTC) · #{i.cron}"}>{i[:cadence] || i.cron}</span>
                </td>
              </tr>
            </tbody>
          </table>
          <div :if={length(@automations) > length(shown_autos)} class="market-list__more">
            <p class="trade__label">
              Showing 1–{grouped_int(length(shown_autos))} of {grouped_int(length(@automations))} {pluralize(
                length(@automations),
                "automation",
                "automations"
              )}.
            </p>
            <P.button
              type="button"
              variant="secondary"
              phx-click="show_more_trade"
              phx-value-section="automations"
            >
              Show more
            </P.button>
          </div>
          <p>
            Subscribe via <a href="/autolaunch/feed.xml">RSS</a>
            or <a href="/api/v1/autolaunch/feed.json">JSON Feed</a>.
          </p>
        </section>
        <section class="trade__agent" aria-label="Agent and CLI access">
          <h2>Automate via MCP, WebMCP, or CLI</h2>
          <p>
            Every quote and non-custodial Builder-Code step on this page is exposed identically via <code>autolaunch_trade_assets</code>, <code>autolaunch_trade_quote</code>, and
            <code>autolaunch_trade_prepare</code>
            on <code>/mcp/autolaunch</code> and browser WebMCP.
          </p>
          <pre><code>regents call autolaunch_trade_quote --scope autolaunch -a chain={@chain} -a sell={@sell} -a buy={@buy} -a amount={@amount} -a slippage_bps={@slippage_bps} --json</code></pre>
        </section>
      </div>
      <script :type={Phoenix.LiveView.ColocatedHook} name=".TradeHashTabs">
        export default {
          mounted() {
            this.syncHash = () => {
              const hash = (window.location.hash || "").slice(1)
              const tabMap = { spreads: "spreads", strategy: "spreads", automations: "automations" }
              const target = tabMap[hash]
              if (!target) return
              const btn = this.el.querySelector(`button[data-trade-tab="${target}"]`)
              if (btn?.getAttribute("aria-selected") !== "true") {
                this.pushEvent("switch_tab", { tab: target }, () => {
                  requestAnimationFrame(() => document.getElementById(hash)?.scrollIntoView())
                })
              } else {
                document.getElementById(hash)?.scrollIntoView()
              }
            }
            this.syncHash()
            window.addEventListener("hashchange", this.syncHash)
          },
          destroyed() {
            window.removeEventListener("hashchange", this.syncHash)
          }
        }
      </script>
    </article>
    """
  end

  defp trade_venue_row(assigns) do
    ~H"""
    <div class={[
      "trade__venue",
      @venue.amount_out == @best_amount_out && "trade__venue--best"
    ]}>
      <div>
        <strong title={@venue.label}>{@venue.label}</strong>
        <span
          :if={@venue.kind == :robinhood_two_hop}
          class="trade__muted"
          title={"#{@venue.params.formatted_usdg_out} USDG"}
        >
          via {TokenDisplay.quote_amount(@venue.params.formatted_usdg_out)} USDG
        </span>
        <span
          :if={@venue.kind == :base_cross_two_hop}
          class="trade__muted"
          title={"#{@venue.params.formatted_mid_out} #{@venue.params.mid_symbol}"}
        >
          {Enum.join(@venue.params.path_symbols, " → ")} (via {TokenDisplay.quote_amount(
            @venue.params.formatted_mid_out
          )} {@venue.params.mid_symbol})
        </span>
        <span
          :if={@venue.kind in [:uniswap_v3_two_hop, :aerodrome_v2_two_hop]}
          class="trade__muted"
        >
          {Enum.join(@venue.params.path_symbols, " → ")}
        </span>
      </div>
      <div class="trade__venue-out">
        <span title={"#{@venue.formatted_out} #{@buy_symbol}"}>
          {TokenDisplay.quote_amount(@venue.formatted_out)} {@buy_symbol}
        </span>
        <small>{if @venue.amount_out == @best_amount_out,
          do: "Best",
          else: "#{grouped_int(@venue.bps_vs_best)} bps"}</small>
      </div>
    </div>
    """
  end

  defp split_illiquid_quotes(%{quotes: quotes, best: %{amount_out: best_out}}) do
    Enum.split_with(quotes, fn v ->
      v.amount_out == best_out or not is_integer(v[:bps_vs_best]) or v.bps_vs_best > -5000
    end)
  end

  defp split_illiquid_quotes(%{quotes: quotes}), do: {quotes, []}

  defp asset_leg(assigns) do
    ~H"""
    <form class="trade__leg" phx-change={"select_#{@leg}"}>
      <label for={"trade-#{@leg}"}>{@label}</label>
      <input type="hidden" name={@leg} value={@asset.symbol} />
      <button
        type="button"
        id={"trade-#{@leg}"}
        class="trade__asset"
        aria-label={"#{@label} asset, #{@asset.symbol}"}
        aria-haspopup="dialog"
        aria-expanded={to_string(@open)}
        aria-controls={if @open, do: "trade-picker"}
        phx-click={if @open, do: "close_picker", else: "open_picker"}
        phx-value-leg={@leg}
      >
        <.asset_mark asset={@asset} />
        <span class="trade__asset-copy"><strong title={@asset.symbol}>{@asset.symbol}</strong><small title={
          @asset.name
        }>{@asset.name}</small></span>
        <Regent.Icons.icon name="chevron-down" class="trade__chevron" />
      </button>
      <small
        :if={is_integer(@balance)}
        class="trade__balance"
        title={"#{Rpc.format_units(@balance, @asset.decimals)} #{@asset.symbol}"}
      >
        Balance {compact_amount(Rpc.format_units(@balance, @asset.decimals), 6)} {@asset.symbol}
      </small>
    </form>
    """
  end

  defp asset_picker(assigns) do
    q = assigns.search |> String.trim() |> String.downcase()

    matches =
      Enum.filter(assigns.assets, fn a ->
        matches_category?(a.category, assigns.category) and
          String.contains?(String.downcase("#{a.symbol} #{a.name} #{a.category} #{a.address}"), q)
      end)

    custom_addr =
      if assigns.chain == :base and matches == [] and Regex.match?(~r/\A0x[0-9a-f]{40}\z/, q) do
        q
      end

    assigns =
      assign(assigns,
        matches: matches,
        custom_addr: custom_addr,
        empty?: matches == [] and is_nil(custom_addr)
      )

    ~H"""
    <section
      id="trade-picker"
      class="trade__picker"
      role="dialog"
      aria-labelledby="trade-picker-title"
      phx-window-keydown={picker_action("close_picker", @leg)}
      phx-key="Escape"
    >
      <div class="trade__card-head">
        <h2 id="trade-picker-title">{if @leg == "sell", do: "Sell asset", else: "Buy asset"}</h2>
        <button
          type="button"
          class="trade__pill"
          aria-label="Close asset picker"
          phx-click={picker_action("close_picker", @leg)}
        >Close</button>
      </div>
      <form phx-change="search_assets" phx-submit="search_assets" role="search">
        <input
          id={"trade-search-#{@leg}"}
          type="search"
          name="search"
          value={@search}
          aria-label="Search by symbol, name, category or 0x token address"
          placeholder="Search symbol, name, or paste Base 0x… address"
          maxlength="80"
          autocomplete="off"
          phx-mounted={JS.focus()}
        />
      </form>
      <div class="trade__presets" role="group" aria-label="Asset category">
        <button
          :for={{k, l} <- [{"all", "All"}, {"stocks", "Stocks"}, {"crypto", "Crypto & Stables"}]}
          type="button"
          class="trade__pill"
          aria-pressed={to_string(@category == k)}
          phx-click="filter_assets"
          phx-value-category={k}
        >{l}</button>
      </div>
      <ul id="trade-assets" class="trade__options">
        <% shown_matches = Enum.take(@matches, 50) %>
        <li :for={a <- shown_matches}>
          <button
            type="button"
            class="trade__option"
            aria-pressed={to_string(a.symbol == @selected)}
            phx-click={picker_action("select_asset", @leg)}
            phx-value-symbol={a.symbol}
          >
            <.asset_mark asset={a} />
            <span class="trade__asset-copy"><strong title={a.symbol}>{a.symbol}</strong><small title={
              a.name
            }>{a.name}</small></span>
            <span class="trade__category">{a.category}</span>
          </button>
        </li>
        <li :if={@custom_addr}>
          <button
            type="button"
            class="trade__option"
            phx-click={picker_action("select_asset", @leg)}
            phx-value-symbol={@custom_addr}
          >
            <span class="trade__coin" aria-hidden="true">0x</span>
            <span class="trade__asset-copy">
              <strong>Use custom Base token</strong>
              <small>{RegentFormat.short_address(@custom_addr)}</small>
            </span>
            <span class="trade__category">custom</span>
          </button>
        </li>
      </ul>
      <p :if={length(@matches) > 50} class="trade__empty" role="status">
        Showing first 50 of {grouped_int(length(@matches))} matching assets — type to narrow.
      </p>
      <p :if={@empty?} class="trade__empty" role="status">No matching assets.</p>
    </section>
    """
  end

  defp matches_category?(_, "all"), do: true
  defp matches_category?(c, "stocks"), do: c == "stock"
  defp matches_category?(c, "crypto"), do: c != "stock"
  defp picker_action(ev, leg), do: JS.push(ev) |> JS.focus(to: "#trade-#{leg}")

  defp asset_mark(assigns) do
    ~H"""
    <StockSelect.stock_logo :if={@asset.category == "stock"} stock={@asset} />
    <span
      :if={@asset.category != "stock"}
      class="trade__coin"
      data-symbol={@asset.symbol}
      aria-hidden="true"
    >{coin_mark(@asset.symbol)}</span>
    """
  end

  defp coin_mark(s) when s in ~w(USDC USDG USDS sUSDS DAI USDT), do: "$"
  defp coin_mark(s) when s in ~w(ETH WETH cbETH wstETH weETH rETH), do: "Ξ"
  defp coin_mark(s) when s in ~w(cbBTC tBTC), do: "₿"
  defp coin_mark("EURC"), do: "€"
  defp coin_mark(s), do: monogram(s)
  defp ranked(rows), do: Enum.sort_by(rows, &{-abs(&1.spread_bps), &1.ticker})

  defp board_price(text) do
    case positive_decimal(text) do
      %Decimal{} = v ->
        places = if Decimal.gte?(v, 1), do: 2, else: 4

        v
        |> Decimal.round(places)
        |> Decimal.normalize()
        |> Decimal.to_string(:normal)
        |> grouped_decimal_str()

      _ ->
        grouped_decimal_str(text)
    end
  end

  defp cheaper_trade(row, amt, chains) do
    with {:ok, ch} <- Catalog.normalize_chain(row[:cheaper_chain]),
         true <- ch in chains,
         %{} = p <- Enum.find(Catalog.stock_pairs(), &(&1.ticker == row.ticker)),
         do: %{name: Catalog.chain_name(ch), url: buy_url(ch, stock_symbol(p, ch), amt)},
         else: (_ -> nil)
  end

  def research(assigns) do
    scan =
      if match?({:ok, _}, assigns.scan),
        do: elem(assigns.scan, 1),
        else: assigns[:last_scan] || %{amount: "100", spreads: [], errors: []}

    assigns =
      assign(assigns,
        board: scan,
        rows: ranked(scan.spreads),
        chains: Map.get_lazy(assigns, :chains, &Catalog.active_chains/0),
        presets: @strategy_presets,
        goals: @strategy_goals,
        yields: @yield_inputs,
        si: assigns.strategy_inputs,
        section_limits: assigns[:section_limits] || %{},
        spread_symbol: assigns[:spread_symbol]
      )

    ~H"""
    <section class="trade__research-grid" aria-label="Market research">
      <section id="spreads" class="trade__research" aria-labelledby="spread-title">
        <div class="trade__card-head">
          <h2 id="spread-title">Cross-chain spreads</h2><span class="trade__badge">Base / Robinhood</span>
        </div>
        <form phx-submit="scan_spreads" class="rg-field trade__scan">
          <div>
            <label for="spread-amount">USD notional</label><input
              id="spread-amount"
              name="amount"
              value={@board.amount}
              inputmode="decimal"
              maxlength="32"
              required
            />
          </div>
          <div>
            <label for="spread-symbols">Stock symbols</label><input
              id="spread-symbols"
              name="symbols"
              value={@spread_symbol}
              maxlength="160"
              placeholder="All 16, or AAPL,NVDA"
            />
          </div>
          <P.button type="submit" disabled={@scan == :loading}>Scan live spreads</P.button>
        </form>
        <p :if={@scan == :loading} role="status">Reading Base and Robinhood quotes…</p>
        <p :if={@scan == :failed} role="alert">The scan was interrupted. Try again.</p>
        <p :for={{:error, err} <- [@scan]} role="alert">{err.message}</p>
        <p :if={@rows == [] && @scan != :loading} class="trade__label">
          No comparable prices available. Scan both chains for current quotes.
        </p>
        <p :if={@rows != []} class="trade__label">
          <strong>{spread_freshness_label(@scan, @rows)}</strong> ·
          Reference prices per share for a ${grouped_decimal_str(@board.amount)} buy (not executable depth — scan or open a live quote before trading). Positive spreads mean Base costs more.
        </p>
        <% spreads_limit = section_limit(@section_limits, "spreads") %>
        <% shown_rows = Enum.take(@rows, spreads_limit) %>
        <table
          :if={shown_rows != []}
          class="market-comparison trade__board"
          aria-label="Spreads ranked by size"
        >
          <thead>
            <tr>
              <th scope="col">Stock</th>
              <th scope="col" class="market-comparison__amount">Base</th>
              <th scope="col" class="market-comparison__amount">Robinhood</th>
              <th scope="col" class="market-comparison__amount">Spread</th>
              <th scope="col">Lower price</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={row <- shown_rows}>
              <th scope="row">
                <span class="trade__ticker" title={row.ticker}><StockSelect.stock_logo stock={
                  %{symbol: row.ticker}
                } />{row.ticker}</span>
              </th>
              <td data-label="Base" class="market-comparison__amount" title={row.base_price_usd}>
                {board_price(row.base_price_usd)} USDC
              </td>
              <td
                data-label="Robinhood"
                class="market-comparison__amount"
                title={row.robinhood_price_usd}
              >
                {board_price(row.robinhood_price_usd)} USDG
              </td>
              <td data-label="Spread" class="market-comparison__amount">
                <b class="trade__badge">{if row.spread_bps > 0, do: "+"}{grouped_int(row.spread_bps)} bps</b>
              </td>
              <td data-label="Lower price">
                <%= if t = cheaper_trade(row, @board.amount, @chains) do %>
                  <.link patch={t.url} aria-label={"Trade #{row.ticker} on #{t.name}"}>
                    {t.name} <Regent.Icons.icon name="arrow-right" />
                  </.link>
                <% else %>
                  {Map.get(
                    %{"base" => "Base", "robinhood" => "Robinhood", "parity" => "Same price"},
                    row[:cheaper_chain],
                    "Unavailable"
                  )}
                <% end %>
              </td>
            </tr>
          </tbody>
        </table>
        <div :if={length(@rows) > length(shown_rows)} class="market-list__more">
          <p class="trade__label">
            Showing 1–{grouped_int(length(shown_rows))} of {grouped_int(length(@rows))} {pluralize(
              length(@rows),
              "spread",
              "spreads"
            )}.
          </p>
          <P.button
            type="button"
            variant="secondary"
            phx-click="show_more_trade"
            phx-value-section="spreads"
          >
            Show more spreads
          </P.button>
        </div>
        <% errors_limit = section_limit(@section_limits, "errors") %>
        <% shown_errors = Enum.take(@board.errors, errors_limit) %>
        <p :for={err <- shown_errors} class="trade__label">
          {err.ticker} · {err.chain} · {String.replace(err.reason, "_", " ")}
        </p>
        <div :if={length(@board.errors) > length(shown_errors)} class="market-list__more">
          <p class="trade__label">
            Showing 1–{grouped_int(length(shown_errors))} of {grouped_int(length(@board.errors))} {pluralize(
              length(@board.errors),
              "error",
              "errors"
            )}.
          </p>
          <P.button
            type="button"
            variant="secondary"
            phx-click="show_more_trade"
            phx-value-section="errors"
          >
            Show more errors
          </P.button>
        </div>
      </section>
      <section id="strategy" class="trade__research" aria-labelledby="strategy-title">
        <h2 id="strategy-title">AiFi strategy presets</h2>
        <div class="trade__strategies">
          <button
            :for={{g, l, _} <- @presets}
            type="button"
            phx-click="select_preset"
            phx-value-preset={g}
            aria-pressed={to_string(match?({:ok, %{goal: ^g}}, @plan))}
          >
            {l}<span aria-hidden="true">→</span>
          </button>
        </div>
        <details
          id="trade-strategy-customize"
          class="trade__customize"
          phx-mounted={Phoenix.LiveView.JS.ignore_attributes(["open"])}
        >
          <summary>Customize parameters</summary>
          <form phx-change="strategy_inputs" phx-submit="preview_strategy" class="rg-field">
            <.select_field
              id="strategy-goal"
              name="goal"
              label="Goal"
              opts={@goals}
              value={@si["goal"]}
            />
            <label for="strategy-amount">{if @si["goal"] == "stock_rotation",
              do: "Shares held",
              else: "Cash amount"}</label>
            <input
              id="strategy-amount"
              name="amount"
              value={@si["amount"]}
              inputmode="decimal"
              maxlength="64"
              required
            />
            <div :if={@si["goal"] == "best_stock_execution"} class="rg-field">
              <label for="strategy-symbol">Stock</label>
              <input
                id="strategy-symbol"
                name="symbol"
                value={@si["symbol"] || "NVDA"}
                maxlength="32"
                required
              />
            </div>
            <details
              :if={@si["goal"] == "best_stock_execution"}
              id="trade-strategy-observations"
              phx-mounted={Phoenix.LiveView.JS.ignore_attributes(["open"])}
            >
              <summary>Quote observations</summary>
              <p>
                Compare recent minimum shares and gas for funded venues, or preview the steps to collect quotes.
              </p>
              <label for="strategy-observations">Quote JSON</label>
              <textarea id="strategy-observations" name="execution_quotes" maxlength="4096">{@si["execution_quotes"]}</textarea>
            </details>
            <div :if={@si["goal"] == "stock_rotation"} class="rg-field">
              <.select_field
                id="strategy-chain"
                name="chain"
                label="Network"
                opts={[{"robinhood", "Robinhood"}, {"base", "Base"}]}
                value={if @si["chain"] == "base", do: "base", else: "robinhood"}
              />
              <label for="strategy-sell">Sell stock</label><input
                id="strategy-sell"
                name="sell"
                value={@si["sell"] || "AAPL"}
                maxlength="32"
                required
              />
              <label for="strategy-buy">Buy stock</label><input
                id="strategy-buy"
                name="buy"
                value={@si["buy"] || "NVDA"}
                maxlength="32"
                required
              />
            </div>
            <div :if={@si["goal"] == "idle_cash_to_tbill_sgov"} class="rg-field">
              <.select_field
                id="strategy-destination"
                name="preference"
                label="Destination"
                opts={[{"sgov", "SGOV"}, {"steakhouse", "Steakhouse USDG"}]}
                value={if @si["preference"] == "steakhouse", do: "steakhouse", else: "sgov"}
              />
            </div>
            <div :if={@si["goal"] == "optimize_yield"} class="rg-field">
              <.select_field
                id="strategy-asset"
                name="asset"
                label="Deposit asset"
                opts={[{"", "USDC and USDG"}, {"USDC", "USDC"}, {"USDG", "USDG"}]}
                value={@si["asset"] || ""}
              />
              <%= for {id, name, label, mode, ph} <- @yields do %>
                <label for={id}>{label}</label>
                <input
                  id={id}
                  name={name}
                  value={@si[name]}
                  inputmode={mode}
                  placeholder={ph}
                  maxlength="64"
                />
              <% end %>
            </div>
            <div :if={@si["goal"] != "optimize_yield"} class="rg-field">
              <label for="strategy-slippage">Slippage (bps)</label>
              <input
                id="strategy-slippage"
                name="slippage_bps"
                value={@si["slippage_bps"] || "50"}
                inputmode="numeric"
                maxlength="6"
              />
            </div>
            <P.button type="submit">Preview plan</P.button>
          </form>
        </details>
        <p :for={{:error, err} <- [@plan]} role="alert">{err.message}</p>
        <div :for={{:ok, plan} <- [@plan]} aria-live="polite">
          <p title={plan.amount}>
            Conditional plan · {compact_amount(plan.amount)} · Owner signs each transaction.
          </p>
          <p :if={plan.comparison[:selected]}>Selected destination · {plan.comparison.selected}</p>
          <p :if={plan.comparison[:rule]}>{plan.comparison.rule}</p>
          <% candidates = plan.comparison[:candidates] || [] %>
          <% cand_limit = section_limit(@section_limits, "candidates") %>
          <% shown_candidates = Enum.take(candidates, cand_limit) %>
          <table :if={candidates != []} class="market-comparison" aria-label="Yield comparison">
            <thead>
              <tr>
                <th scope="col">Product</th>
                <th scope="col" class="market-comparison__amount">Yield change</th>
                <th scope="col" class="market-comparison__amount">Time to recover gas</th>
              </tr>
            </thead>
            <tbody>
              <tr :for={row <- shown_candidates}>
                <th scope="row">{row.product}</th>
                <td data-label="Yield change" class="market-comparison__amount">
                  {if row.uplift_bps, do: "#{grouped_int(row.uplift_bps)} bps", else: "APY needed"}
                </td>
                <td data-label="Time to recover gas" class="market-comparison__amount">
                  <% breakeven = row.gas_breakeven_days && round_decimal(row.gas_breakeven_days, 2) %>
                  {if breakeven,
                    do: "#{breakeven} #{pluralize(breakeven, "day", "days")}",
                    else: "Unknown"}
                </td>
              </tr>
            </tbody>
          </table>
          <div :if={length(candidates) > length(shown_candidates)} class="market-list__more">
            <p class="trade__label">
              Showing 1–{grouped_int(length(shown_candidates))} of {grouped_int(length(candidates))} {pluralize(
                length(candidates),
                "candidate",
                "candidates"
              )}.
            </p>
            <P.button
              type="button"
              variant="secondary"
              phx-click="show_more_trade"
              phx-value-section="candidates"
            >
              Show more candidates
            </P.button>
          </div>
          <% steps_limit = section_limit(@section_limits, "steps") %>
          <% shown_steps = Enum.take(plan.steps, steps_limit) %>
          <ol>
            <li :for={step <- shown_steps}>
              <code>{step.tool}</code> · {step.condition}
              <pre>{Jason.encode!(step.arguments)}</pre>
              <span :for={{f, s} <- step[:bindings] || %{}}>{f} · {s}</span>
            </li>
          </ol>
          <div :if={length(plan.steps) > length(shown_steps)} class="market-list__more">
            <p class="trade__label">
              Showing 1–{grouped_int(length(shown_steps))} of {grouped_int(length(plan.steps))} {pluralize(
                length(plan.steps),
                "step",
                "steps"
              )}.
            </p>
            <P.button
              type="button"
              variant="secondary"
              phx-click="show_more_trade"
              phx-value-section="steps"
            >
              Show more steps
            </P.button>
          </div>
          <details
            id="trade-strategy-full-plan"
            phx-mounted={Phoenix.LiveView.JS.ignore_attributes(["open"])}
          >
            <summary>Full plan</summary><pre>{Jason.encode!(plan, pretty: true)}</pre>
          </details>
        </div>
      </section>
    </section>
    """
  end

  defp select_field(assigns) do
    ~H"""
    <label for={@id}>{@label}</label>
    <select id={@id} name={@name}>
      <option :for={{k, l} <- @opts} value={k} selected={@value == k}>{l}</option>
    </select>
    """
  end

  defp trade_chain_id(:base), do: 8453
  defp trade_chain_id(:robinhood), do: 4663
  defp trade_chain_id(_), do: nil

  defp quote_evidence_json(chain, q, ts) do
    Jason.encode!(%{
      chain: to_string(chain),
      chain_id: trade_chain_id(chain),
      sell_symbol: q.sell.symbol,
      sell_address: q.sell[:address],
      buy_symbol: q.buy.symbol,
      buy_address: q.buy[:address],
      amount_in: q.formatted_in,
      estimated_out: q.best.formatted_out,
      min_out: q.formatted_min_out,
      route_source: q.best.label,
      block_number: q.block.number,
      snapshot_utc: ts && DateTime.to_iso8601(ts),
      execution_state: "quote_only_not_executed"
    })
  end

  defp section_limit(limits, key) when is_map(limits), do: Map.get(limits, key, @page_size)
  defp section_limit(_, _), do: @page_size

  defp spread_freshness_label({:ok, _}, rows) do
    case latest_spread_timestamp(rows) do
      nil -> "Live onchain scan"
      ts -> "Live onchain scan · as of #{Calendar.strftime(ts, "%-d %b %Y %H:%M:%S UTC")}"
    end
  end

  defp spread_freshness_label(_scan, rows) do
    case latest_spread_timestamp(rows) do
      nil -> "Cached reference snapshot (press Scan live spreads for fresh quotes)"
      ts -> "Cached reference snapshot · as of #{Calendar.strftime(ts, "%-d %b %Y %H:%M:%S UTC")}"
    end
  end

  defp latest_spread_timestamp(rows) do
    rows
    |> Enum.flat_map(fn row ->
      [get_in(row, [:base_block, :timestamp]), get_in(row, [:robinhood_block, :timestamp])]
    end)
    |> Enum.filter(&valid_timestamp?/1)
    |> case do
      [] -> nil
      stamps -> stamps |> Enum.min() |> valid_datetime()
    end
  end
end
