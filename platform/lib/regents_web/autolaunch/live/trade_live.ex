defmodule RegentsWeb.Autolaunch.TradeLive do
  @moduledoc false

  use RegentsWeb, :live_view

  import RegentsWeb.Autolaunch.Components.AutolaunchHelpers, only: [current_human_id: 1]

  alias Phoenix.LiveView.{AsyncResult, JS}
  alias Regent.Primitives, as: P
  alias Regents.Autolaunch.{Automations, MarketIntelligence}
  alias Regents.Autolaunch.Chain.{Abi, Multicall, Rpc}
  alias Regents.Autolaunch.Earn.Amount
  alias Regents.Autolaunch.Stocks.MarketData
  alias Regents.Autolaunch.Trade.{Answer, Catalog, Quote, Spreads}
  alias RegentsWeb.Autolaunch.Components.StockSelect
  alias RegentsWeb.Autolaunch.{PublicDocuments, StockLive, TradeAnswer, TradeComponent, UsdValue}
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

    defp report_review(socket) do
      if connected?(socket) and changed?(socket, :review) do
        open? = not is_nil(socket.assigns.review)
        Process.put({__MODULE__, :review_open?}, open?)
        send(self(), {:trade_review, open?})
      end

      socket
    end
  end

  @stable %{base: "USDC", robinhood: "USDG"}
  @popular %{base: ~w(NVDAc PLTRc TSLAc AAPLc WETH), robinhood: ~w(NVDA PLTR TSLA AAPL SGOV SPY)}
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

  def mount(params, _session, socket) do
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
       strategy_inputs: %{"goal" => "best_stock_execution", "amount" => "100", "symbol" => "NVDA"},
       automations: automations,
       done: nil
     )
     |> schedule_refresh()}
  end

  def handle_params(params, _uri, socket) do
    pair = pair_from_params(params, socket.assigns.chains)
    ticker = if params["buy"] && !params["sell"], do: dual_ticker(pair.chain, pair.buy)

    {:noreply,
     socket
     |> assign(spread_symbol: ticker, picker: nil)
     |> assign_metadata(pair, params)
     |> apply_pair(pair)
     |> schedule_refresh()}
  end

  def handle_event("select_chain", %{"chain" => req}, socket) do
    with {:ok, chain} <- Catalog.normalize_chain(req),
         true <- chain in socket.assigns.chains and chain != socket.assigns.chain do
      change_pair(socket, pair_from_params(%{"chain" => req}, socket.assigns.chains))
    else
      _ -> {:noreply, socket}
    end
  end

  def handle_event("toggle_rate", _, socket),
    do: {:noreply, update(socket, :rate_flipped?, &(!&1))}

  def handle_event("select_preset", %{"preset" => goal}, socket) do
    case List.keyfind(@strategy_presets, goal, 0) do
      {^goal, _, defaults} ->
        handle_event("preview_strategy", Map.put(defaults, "goal", goal), socket)

      nil ->
        {:noreply, socket}
    end
  end

  def handle_event("open_picker", %{"leg" => leg}, socket) when leg in ["sell", "buy"],
    do:
      {:noreply, socket |> assign(picker: leg, search: "", category: "all") |> schedule_refresh()}

  def handle_event("close_picker", _, socket),
    do: {:noreply, socket |> assign(picker: nil) |> schedule_refresh()}

  def handle_event("search_assets", %{"search" => s}, socket) when is_binary(s),
    do: {:noreply, assign(socket, search: String.slice(s, 0, 80))}

  def handle_event("filter_assets", %{"category" => c}, socket)
      when c in ["all", "stocks", "crypto"],
      do: {:noreply, assign(socket, category: c)}

  def handle_event("select_asset", %{"symbol" => s}, socket),
    do: select_asset(socket, socket.assigns.picker, s)

  def handle_event("select_sell", %{"sell" => s}, socket), do: select_asset(socket, "sell", s)
  def handle_event("select_buy", %{"buy" => s}, socket), do: select_asset(socket, "buy", s)

  def handle_event("swap_direction", _, socket),
    do: change_pair(socket, %{sell: socket.assigns.buy, buy: socket.assigns.sell})

  def handle_event("change_amount", %{"amount" => amt}, socket)
      when is_binary(amt) and byte_size(amt) <= 64 do
    if valid_amount?(amt, socket.assigns.sell_asset.decimals),
      do: change_pair(socket, %{amount: String.trim(amt)}, true),
      else: {:noreply, socket |> assign(amount: amt) |> fetch_quote()}
  end

  def handle_event("portion", %{"percent" => pct}, socket)
      when pct in ["25", "50", "75", "100"] do
    case socket.assigns.balances.sell do
      bal when is_integer(bal) and bal > 0 ->
        amt =
          Amount.text(div(bal * String.to_integer(pct), 100), socket.assigns.sell_asset.decimals)

        handle_event("change_amount", %{"amount" => amt}, socket)

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("select_slippage", %{"bps" => v}, socket) do
    case slippage(v) do
      nil -> {:noreply, socket}
      bps -> change_pair(socket, %{slippage_bps: bps}, true)
    end
  end

  def handle_event("scan_spreads", params, socket) do
    p = params |> Map.take(~w(amount symbols)) |> Map.reject(&(elem(&1, 1) == ""))

    {:noreply,
     socket
     |> cancel_async(:scan)
     |> assign(scan: :loading)
     |> start_async(:scan, fn -> TradeAnswer.spreads(p) end)}
  end

  def handle_event("strategy_inputs", params, socket),
    do: {:noreply, assign(socket, strategy_inputs: Map.delete(params, "_target"), plan: nil)}

  def handle_event("preview_strategy", params, socket) do
    inputs =
      params
      |> Map.delete("_csrf_token")
      |> Map.reject(fn {_, v} -> is_binary(v) and String.trim(v) == "" end)

    {:noreply, assign(socket, strategy_inputs: params, plan: TradeAnswer.plan(inputs))}
  end

  def handle_event("refresh", %{"amount" => amt}, socket) when amt != socket.assigns.amount,
    do: handle_event("change_amount", %{"amount" => amt}, socket)

  def handle_event("refresh", _, socket),
    do: {:noreply, socket |> fetch_quote() |> fetch_balances()}

  def handle_event("dismiss_done", _, socket), do: {:noreply, assign(socket, done: nil)}
  def handle_event(_, _, socket), do: {:noreply, socket}

  def handle_info(:auto_refresh_quote, socket) do
    socket =
      if connected?(socket) and not paused?(socket.assigns) and
           is_nil(socket.assigns.quote.loading),
         do: fetch_quote(socket, :background),
         else: socket

    {:noreply, schedule_refresh(socket)}
  end

  def handle_info({:trade_review, open?}, socket) when is_boolean(open?),
    do: {:noreply, socket |> assign(prepare_open?: open?) |> schedule_refresh()}

  def handle_info({:trade_done, done}, socket),
    do: {:noreply, socket |> assign(done: done) |> fetch_balances()}

  def handle_info({:trade_wallet, addr}, socket),
    do: {:noreply, socket |> assign(wallet: addr) |> fetch_balances()}

  def handle_info(_, socket), do: {:noreply, socket}

  def handle_async(:balances, {:ok, {w, bal}}, %{assigns: %{wallet: w}} = socket),
    do: {:noreply, assign(socket, balances: bal)}

  def handle_async(:balances, {:ok, _}, socket), do: {:noreply, socket}

  def handle_async(:balances, {:exit, _}, socket),
    do: {:noreply, assign(socket, balances: @empty_balances)}

  def handle_async(:scan, {:ok, res}, socket) do
    StockLive.cache_spreads(res)

    socket =
      case res do
        {:ok, scan} -> assign(socket, last_scan: %{scan | spreads: ranked(scan.spreads)})
        _ -> socket
      end

    {:noreply, assign(socket, scan: res)}
  end

  def handle_async(:scan, {:exit, {:shutdown, :cancel}}, socket), do: {:noreply, socket}
  def handle_async(:scan, {:exit, _}, socket), do: {:noreply, assign(socket, scan: :failed)}

  def handle_async(:counterpart, {:ok, {:ok, other}}, socket),
    do: {:noreply, assign(socket, counterpart: if(paused?(socket.assigns), do: nil, else: other))}

  def handle_async(:counterpart, _, socket), do: {:noreply, assign(socket, counterpart: nil)}

  def handle_async(:quote, _, %{assigns: %{quote: %{loading: nil}}} = socket),
    do: {:noreply, socket}

  def handle_async(:quote, res, socket) do
    if socket.assigns.quote.loading == :background and paused?(socket.assigns),
      do: {:noreply, freeze_background_quote(socket)},
      else: finish_quote(res, socket)
  end

  defp finish_quote({:ok, {:ok, q}}, socket),
    do: {:noreply, assign(socket, quote: AsyncResult.ok(q), quote_error: nil)}

  defp finish_quote({:ok, {:error, reason}}, socket) do
    {_, msg} = Answer.refusal(reason)

    {:noreply,
     assign(socket, quote: AsyncResult.failed(AsyncResult.loading(), reason), quote_error: msg)}
  end

  defp finish_quote({:exit, {:shutdown, :cancel}}, socket), do: {:noreply, socket}

  defp finish_quote({:exit, _}, socket),
    do:
      {:noreply,
       assign(socket,
         quote: AsyncResult.failed(AsyncResult.loading(), :chain_unavailable),
         quote_error: "Could not read live quotes just now. Try refreshing."
       )}

  defp paused?(a),
    do: !!(a.picker || a.prepare_open? || a[:review] || Process.get({WalletPanel, :review_open?}))

  defp schedule_refresh(socket) do
    cancel_timer(socket.assigns.refresh_timer)

    if connected?(socket) and not paused?(socket.assigns) do
      timer = Process.send_after(self(), :auto_refresh_quote, 15_000)
      assign(socket, refresh_timer: timer, refresh_at: System.system_time(:millisecond))
    else
      socket |> freeze_background_quote() |> assign(refresh_timer: nil, refresh_at: nil)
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

  defp fetch_quote(socket, mode \\ :new) do
    %{chain: chain, sell: sell, buy: buy, amount: amount, slippage_bps: bps} = socket.assigns
    trimmed = String.trim(amount)

    socket =
      if mode == :new,
        do: socket |> cancel_async(:counterpart) |> assign(counterpart: nil),
        else: socket

    read = socket.assigns.quote_reader

    if valid_amount?(trimmed, socket.assigns.sell_asset.decimals) do
      req = %{chain: chain, sell: sell, buy: buy, amount: trimmed, slippage_bps: bps}

      q =
        if mode == :background and socket.assigns.quote.ok?,
          do: AsyncResult.loading(socket.assigns.quote, :background),
          else: AsyncResult.loading()

      socket
      |> cancel_async(:quote)
      |> assign(quote: q, quote_error: nil)
      |> start_async(:quote, fn -> read.(req) end)
      |> fetch_counterpart(req)
    else
      msg = if trimmed != "", do: elem(Answer.refusal(:invalid_amount), 1)

      socket
      |> cancel_async(:quote)
      |> assign(
        quote: AsyncResult.failed(AsyncResult.loading(), :invalid_amount),
        quote_error: msg
      )
    end
  end

  defp fetch_counterpart(%{assigns: %{counterpart: :loading}} = s, _), do: s

  defp fetch_counterpart(socket, req) do
    other = if req.chain == :base, do: :robinhood, else: :base

    with true <- req.sell == @stable[req.chain] and other in socket.assigns.chains,
         %{} = pair <- dual_pair(req.chain, req.buy) do
      request = %{req | chain: other, sell: @stable[other], buy: stock_symbol(pair, other)}
      read = socket.assigns.quote_reader

      socket
      |> assign(counterpart: :loading)
      |> start_async(:counterpart, fn -> read.(request) end)
    else
      _ -> socket
    end
  end

  defp stock_symbol(p, :base), do: p.base_symbol
  defp stock_symbol(p, :robinhood), do: p.robinhood_symbol

  defp assign_metadata(socket, pair, params) do
    if params["buy"] || params["sell"] do
      name = Catalog.chain_name(pair.chain)

      assign(socket,
        page_title: "Trade #{pair.sell} → #{pair.buy} on #{name}",
        page_description:
          "Compare live quotes for #{pair.sell} to #{pair.buy} on #{name}, including venue prices and minimum receive."
      )
    else
      assign(socket, PublicDocuments.page("/autolaunch/trade"))
    end
  end

  defp pair_from_params(params, chains) do
    req = normalize_chain(params["chain"])
    chain = if req in chains, do: req, else: List.first(chains, :base)

    {sell, buy} =
      resolve_assets(chain, if(is_nil(params["chain"]) or chain == req, do: params, else: %{}))

    %{
      chain: chain,
      assets: Catalog.assets(chain),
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

  defp resolve_assets(chain, params) do
    {ds, db} = if chain == :base, do: {"USDC", "WETH"}, else: {"USDG", "NVDA"}

    with {:ok, sell} <- Catalog.find_asset(chain, Map.get(params, "sell", ds)),
         {:ok, buy} <- Catalog.find_asset(chain, Map.get(params, "buy", db)),
         true <- sell.symbol != buy.symbol do
      {sell, buy}
    else
      _ ->
        {:ok, sell} = Catalog.find_asset(chain, ds)
        {:ok, buy} = Catalog.find_asset(chain, db)
        {sell, buy}
    end
  end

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

  defp dual_ticker(chain, sym), do: with(%{} = p <- dual_pair(chain, sym), do: p.ticker)

  defp dual_pair(chain, sym),
    do: Enum.find(Catalog.stock_pairs(), &(stock_symbol(&1, chain) == sym))

  defp select_asset(socket, leg, req) when leg in ["sell", "buy"] do
    %{chain: chain, sell: sell, buy: buy} = socket.assigns

    case Catalog.find_asset(chain, req) do
      {:ok, %{symbol: sym}} ->
        pair =
          if leg == "sell",
            do: %{sell: sym, buy: if(sym == buy, do: sell, else: buy)},
            else: %{buy: sym, sell: if(sym == sell, do: buy, else: sell)}

        change_pair(socket, pair)

      _ ->
        {:noreply, socket}
    end
  end

  defp select_asset(socket, _, _), do: {:noreply, socket}

  defp change_pair(socket, changes, replace \\ false) do
    pair = Map.merge(socket.assigns, changes)
    {:ok, sell} = Catalog.find_asset(pair.chain, pair.sell)

    params = %{
      "chain" => Atom.to_string(pair.chain),
      "sell" => pair.sell,
      "buy" => pair.buy,
      "amount" => normalized_amount(pair.amount, sell.decimals),
      "slippage" => Integer.to_string(pair.slippage_bps)
    }

    if connected?(socket),
      do:
        {:noreply,
         push_patch(socket,
           to: "/autolaunch/trade?" <> URI.encode_query(params),
           replace: replace
         )},
      else: handle_params(params, nil, socket)
  end

  defp apply_pair(socket, pair) do
    key = {pair.chain, pair.sell, pair.buy}
    reload? = socket.assigns.asset_pair != key

    socket =
      socket
      |> assign(pair)
      |> assign(asset_pair: key, rate_flipped?: !reload? and socket.assigns.rate_flipped?)
      |> fetch_quote()

    if reload?, do: socket |> fetch_balances() |> fetch_rate(), else: socket
  end

  defp fetch_balances(socket) do
    %{wallet: w, chain: chain, sell_asset: sell, buy_asset: buy} = socket.assigns
    socket = socket |> cancel_async(:balances) |> assign(balances: @empty_balances)

    if w,
      do:
        start_async(socket, :balances, fn ->
          {w, bounded_balances(chain, w, sell.address, buy.address)}
        end),
      else: socket
  end

  defp bounded_balances(chain, wallet, sell, buy) do
    res =
      Task.Supervisor.async_stream_nolink(
        Regents.Autolaunch.TaskSupervisor,
        [{sell, buy}],
        fn {s, b} -> read_balances(chain, wallet, s, b) end,
        timeout: 3_000,
        on_timeout: :kill_task
      )

    case Enum.to_list(res) do
      [{:ok, bal}] -> bal
      _ -> @empty_balances
    end
  end

  defp read_balances(chain, wallet, sell, buy) do
    call = Abi.encode_erc20("balance_of", [wallet])

    with {:ok, lab} <- Catalog.lab(chain),
         opts = Catalog.rpc_opts(chain, lab),
         {:ok, head} <- Rpc.latest_block(opts),
         {:ok, [s, b]} <- Multicall.read([{sell, call}, {buy, call}], head, opts) do
      %{sell: balance_units(s), buy: balance_units(b)}
    else
      _ -> @empty_balances
    end
  end

  defp balance_units(<<u::256>>), do: u
  defp balance_units(_), do: nil

  defp fetch_rate(%{assigns: %{chain: chain, sell_asset: sell, buy_asset: buy}} = socket) do
    asset = priced_asset(sell, buy)
    assign_async(socket, :rate, fn -> {:ok, %{rate: asset_rate(chain, asset)}} end, reset: true)
  end

  defp asset_rate(_, nil), do: nil

  defp asset_rate(chain, asset) do
    case Catalog.lab(chain) do
      {:ok, %{chain_id: id}} when id == asset.chain_id ->
        if asset.category == "stock",
          do: MarketData.stock_price(chain, asset.symbol),
          else: Decimal.new(1)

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

  defp format_rate(unit, price, cur, %{result: %Decimal{} = rate}) when cur in ["USDC", "USDG"] do
    v = Decimal.mult(price, rate)
    "1 #{unit} ≈ #{UsdValue.dollars(if Decimal.gte?(v, 1), do: Decimal.round(v, 2), else: v)}"
  end

  defp format_rate(unit, price, cur, _) do
    r = Decimal.round(price, 8, :down)

    txt =
      if Decimal.equal?(r, 0),
        do: "<0.00000001",
        else: r |> Decimal.normalize() |> Decimal.to_string(:normal)

    "1 #{unit} ≈ #{txt} #{cur}"
  end

  defp best_chain(%{ok?: true, loading: nil, result: q}, other, amt, slip) when is_map(other) do
    with true <- q.sell.symbol == @stable[q.chain],
         ticker when is_binary(ticker) <- dual_ticker(q.chain, q.buy.symbol),
         true <- other.chain != q.chain and other.sell.symbol == @stable[other.chain],
         ^ticker <- dual_ticker(other.chain, other.buy.symbol),
         legs = %{q.chain => spread_leg(q), other.chain => spread_leg(other)},
         true <-
           Enum.all?(legs, fn {_, leg} ->
             (System.system_time(:second) - leg.timestamp) in -15..120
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

  defp buy_url(chain, sym, amt, extra \\ []),
    do:
      "/autolaunch/trade?" <>
        URI.encode_query([chain: chain, sell: @stable[chain], buy: sym, amount: amt] ++ extra)

  defp usd_summary(q, %{ok?: true, result: %Decimal{} = rate}) do
    {label, amt} =
      if priced_asset(q.sell, q.buy) == q.buy,
        do: {"Estimated value ", q.best.formatted_out},
        else: {"Sell value ", q.formatted_in}

    if v = positive_decimal(amt), do: label <> UsdValue.dollars(Decimal.mult(v, rate))
  end

  defp usd_summary(_, _), do: nil

  defp savings([best, next | _]) when is_integer(next.amount_out) and next.amount_out > 0,
    do: %{
      bps: div((best.amount_out - next.amount_out) * 10_000, next.amount_out),
      label: next.label,
      tied?: best.amount_out == next.amount_out
    }

  defp savings(_), do: nil

  defp popular_assets(chain, assets),
    do: for(sym <- @popular[chain], a <- assets, a.symbol == sym, do: a)

  defp presets(s) when s in ["USDC", "USDG", "EURC"], do: ["10", "100", "1000"]
  defp presets("cbBTC"), do: ["0.005", "0.01", "0.05"]
  defp presets(_), do: ["0.1", "1", "5"]

  defp slippage_options(bps),
    do:
      if(List.keymember?(@slippage_options, bps, 0),
        do: @slippage_options,
        else: Enum.sort([{bps, Rpc.format_units(bps, 2) <> "%"} | @slippage_options])
      )

  def render(assigns) do
    assigns =
      assign(assigns,
        stable_symbol: @stable[assigns.chain],
        human_id: current_human_id(assigns[:access_context]),
        slippage_options: slippage_options(assigns.slippage_bps)
      )

    ~H"""
    <article class="trade">
      <aside :if={@done} id="trade-done" class="token-swap__toast" role="status">
        <div>
          <strong>{@done.title}</strong><p>{@done.line}</p>
        </div>
        <P.button type="button" variant="quiet" phx-click="dismiss_done" aria-label="Dismiss"><Regent.Icons.icon
          name="x"
          class="dismiss-icon"
        /></P.button>
      </aside>
      <header class="trade__header">
        <div class="trade__intro">
          <h1>Trade</h1>
          <p>
            Compare live swap quotes on Base and Robinhood Chain.
            <.link navigate={~p"/autolaunch/stocks"}>Browse stocks</.link>
          </p>
        </div>
        <P.last_read
          id="trade-read"
          at={@quote.ok? && DateTime.from_unix!(@quote.result.block.timestamp)}
          phx-click="refresh"
          label="Refresh live quotes"
        />
      </header>
      <div class="trade__chains" role="group" aria-label="Network">
        <button
          :for={c <- @chains}
          type="button"
          class="trade__pill"
          aria-pressed={to_string(@chain == c)}
          phx-click="select_chain"
          phx-value-chain={Atom.to_string(c)}
        >{Catalog.chain_name(c)}</button>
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
              phx-click="swap_direction"
              aria-label="Swap sell and buy assets"
              title="Swap direction"
            >↔</button>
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
                >{if @sell in ["USDC", "USDG"], do: "$"}{p}</button>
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
              >{label}</button>
            </div>
          </div>
          <.live_component
            module={WalletPanel}
            id="trade-wallet-panel"
            chain={@chain}
            sell={@sell}
            buy={@buy}
            amount={@amount}
            slippage_bps={@slippage_bps}
            quote_ready?={@quote.ok?}
            session_lease={@session_lease}
            current_human_id={@human_id}
          />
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
                <strong>{@quote.result.best.formatted_out} {@quote.result.buy.symbol}</strong>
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
                <small>Min receive {@quote.result.formatted_min_out} {@quote.result.buy.symbol}</small>
              </div>
              <aside
                :if={b = best_chain(@quote, @counterpart, @amount, @slippage_bps)}
                class="trade__cross-chain"
              >
                <strong>{b.chain} is {b.bps} bps cheaper for ${@amount} {b.ticker}</strong>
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
                <strong :if={s.bps > 0}>+{s.bps} bps better than {s.label}</strong>
                <span :if={s.bps == 0}>{if s.tied?,
                  do: "Same output as",
                  else: "Less than 1 bp better than"} {s.label}</span>
                <span :if={s.bps >= 100} class="trade__spread-warning">Wide venue spread · Review the minimum receive.</span>
              </div>
              <div class="trade__venues">
                <div
                  :for={v <- @quote.result.quotes}
                  class={[
                    "trade__venue",
                    v.amount_out == @quote.result.best.amount_out && "trade__venue--best"
                  ]}
                >
                  <div>
                    <strong>{v.label}</strong>
                    <span :if={v.kind == :robinhood_two_hop} class="trade__muted">via {v.params.formatted_usdg_out} USDG</span>
                  </div>
                  <div class="trade__venue-out">
                    <span>{v.formatted_out} {@quote.result.buy.symbol}</span>
                    <small>{if v.amount_out == @quote.result.best.amount_out,
                      do: "Best",
                      else: "#{v.bps_vs_best} bps"}</small>
                  </div>
                </div>
              </div>
              <p class="trade__block">
                Quoted at block {Integer.to_string(@quote.result.block.number)}, <time datetime={
                  DateTime.to_iso8601(DateTime.from_unix!(@quote.result.block.timestamp))
                }>{Calendar.strftime(DateTime.from_unix!(@quote.result.block.timestamp), "%-d %b %Y, %H:%M:%S UTC")}</time>.
              </p>
            </div>
          </section>
        </div>
      </section>
      <.research
        spread_symbol={@spread_symbol}
        scan={@scan}
        last_scan={@last_scan}
        chains={@chains}
        plan={@plan}
        strategy_inputs={@strategy_inputs}
      />
      <section id="automations" class="trade__agent" aria-label="Recurring agent reads">
        <h2>Automations</h2>
        <ul>
          <li :for={item <- @automations}>
            <a href={item.bundle_url}>{item.title}</a> · <code>{item.cron}</code> UTC
          </li>
        </ul>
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
          on <code>/mcp/autolaunch</code>
          and browser WebMCP.
        </p>
        <pre><code>regents autolaunch trade quote --chain {@chain} --sell {@sell} --buy {@buy} --amount {@amount} --slippage-bps {@slippage_bps}</code></pre>
      </section>
    </article>
    """
  end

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
        <span class="trade__asset-copy"><strong>{@asset.symbol}</strong><small>{@asset.name}</small></span>
        <Regent.Icons.icon name="chevron-down" class="trade__chevron" />
      </button>
      <small :if={is_integer(@balance)} class="trade__balance">Balance {Rpc.format_units(
        @balance,
        @asset.decimals
      )} {@asset.symbol}</small>
    </form>
    """
  end

  defp asset_picker(assigns) do
    q = assigns.search |> String.trim() |> String.downcase()

    matches =
      Enum.filter(assigns.assets, fn a ->
        matches_category?(a.category, assigns.category) and
          String.contains?(String.downcase("#{a.symbol} #{a.name} #{a.category}"), q)
      end)

    assigns = assign(assigns, :matches, matches)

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
          aria-label="Search by symbol, name or category"
          placeholder="Search by symbol, name or category"
          maxlength="64"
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
        <li :for={a <- @matches}>
          <button
            type="button"
            class="trade__option"
            aria-pressed={to_string(a.symbol == @selected)}
            phx-click={picker_action("select_asset", @leg)}
            phx-value-symbol={a.symbol}
          >
            <.asset_mark asset={a} />
            <span class="trade__asset-copy"><strong>{a.symbol}</strong><small>{a.name}</small></span>
            <span class="trade__category">{a.category}</span>
          </button>
        </li>
      </ul>
      <p :if={@matches == []} class="trade__empty" role="status">No matching assets.</p>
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

  defp coin_mark(s) when s in ["USDC", "USDG"], do: "$"
  defp coin_mark(s) when s in ["WETH", "cbETH", "wstETH"], do: "Ξ"
  defp coin_mark("cbBTC"), do: "₿"
  defp coin_mark("EURC"), do: "€"
  defp coin_mark(s), do: String.first(s)

  defp ranked(rows), do: Enum.sort_by(rows, &{-abs(&1.spread_bps), &1.ticker})

  defp board_price(text) do
    with %Decimal{} = v <- positive_decimal(text),
         true <- Decimal.gte?(v, 1),
         do: v |> Decimal.round(2) |> Decimal.normalize() |> Decimal.to_string(:normal),
         else: (_ -> text)
  end

  defp cheaper_trade(row, amt, chains) do
    with {:ok, chain} <- Catalog.normalize_chain(row[:cheaper_chain]),
         true <- chain in chains,
         %{} = pair <- Enum.find(Catalog.stock_pairs(), &(&1.ticker == row.ticker)),
         do: %{
           name: Catalog.chain_name(chain),
           url: buy_url(chain, stock_symbol(pair, chain), amt)
         },
         else: (_ -> nil)
  end

  @doc false
  def research(assigns) do
    scan =
      case assigns.scan do
        {:ok, s} -> s
        _ -> assigns[:last_scan] || %{amount: "100", spreads: [], errors: []}
      end

    assigns =
      assign(assigns,
        board: scan,
        rows: ranked(scan.spreads),
        chains: Map.get_lazy(assigns, :chains, &Catalog.active_chains/0),
        strategy_presets: @strategy_presets,
        strategy_goals: @strategy_goals,
        yield_inputs: @yield_inputs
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
              required
            />
          </div>
          <div>
            <label for="spread-symbols">Stock symbols</label><input
              id="spread-symbols"
              name="symbols"
              value={assigns[:spread_symbol]}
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
          Prices per share for a ${@board.amount} buy. Positive spreads mean Base costs more.
        </p>
        <ol class="trade__board" aria-label="Spreads ranked by size">
          <li :for={row <- @rows}>
            <strong class="trade__ticker"><StockSelect.stock_logo stock={%{symbol: row.ticker}} />{row.ticker}</strong>
            <span title={row.base_price_usd}><small>Base</small>{board_price(row.base_price_usd)} USDC</span>
            <span title={row.robinhood_price_usd}><small>Robinhood</small>{board_price(
              row.robinhood_price_usd
            )} USDG</span>
            <b class="trade__badge">{if row.spread_bps > 0, do: "+"}{row.spread_bps} bps</b>
            <div :if={t = cheaper_trade(row, @board.amount, @chains)} class="trade__route">
              <strong>{t.name}</strong>
              <.link patch={t.url} aria-label={"Trade #{row.ticker} on #{t.name}"}>Trade cheaper chain →</.link>
            </div>
            <span :if={row[:cheaper_chain] == "parity"}>Same price</span>
          </li>
        </ol>
        <p :for={err <- @board.errors} class="trade__label">
          {err.ticker} · {err.chain} · {String.replace(err.reason, "_", " ")}
        </p>
      </section>
      <section id="strategy" class="trade__research" aria-labelledby="strategy-title">
        <h2 id="strategy-title">AiFi strategy presets</h2>
        <div class="trade__strategies">
          <button
            :for={{goal, label, _} <- @strategy_presets}
            type="button"
            phx-click="select_preset"
            phx-value-preset={goal}
            aria-pressed={to_string(match?({:ok, %{goal: ^goal}}, @plan))}
          >
            {label}<span aria-hidden="true">→</span>
          </button>
        </div>
        <details class="trade__customize">
          <summary>Customize parameters</summary>
          <form phx-change="strategy_inputs" phx-submit="preview_strategy" class="rg-field">
            <label for="strategy-goal">Goal</label>
            <select id="strategy-goal" name="goal">
              <option
                :for={{k, l} <- @strategy_goals}
                value={k}
                selected={@strategy_inputs["goal"] == k}
              >
                {l}
              </option>
            </select>
            <label for="strategy-amount">{if @strategy_inputs["goal"] == "stock_rotation",
              do: "Shares held",
              else: "Cash amount"}</label>
            <input
              id="strategy-amount"
              name="amount"
              value={@strategy_inputs["amount"]}
              inputmode="decimal"
              required
            />
            <div :if={@strategy_inputs["goal"] == "best_stock_execution"} class="rg-field">
              <label for="strategy-symbol">Stock</label>
              <input
                id="strategy-symbol"
                name="symbol"
                value={@strategy_inputs["symbol"] || "NVDA"}
                required
              />
            </div>
            <details :if={@strategy_inputs["goal"] == "best_stock_execution"}>
              <summary>Quote observations</summary>
              <p>
                Compare recent minimum shares and gas for funded venues, or preview the steps to collect quotes.
              </p>
              <label for="strategy-observations">Quote JSON</label>
              <textarea id="strategy-observations" name="execution_quotes">{@strategy_inputs["execution_quotes"]}</textarea>
            </details>
            <div :if={@strategy_inputs["goal"] == "stock_rotation"} class="rg-field">
              <label for="strategy-chain">Network</label>
              <select id="strategy-chain" name="chain">
                <option value="robinhood" selected={@strategy_inputs["chain"] != "base"}>
                  Robinhood
                </option>
                <option value="base" selected={@strategy_inputs["chain"] == "base"}>Base</option>
              </select>
              <label for="strategy-sell">Sell stock</label>
              <input
                id="strategy-sell"
                name="sell"
                value={@strategy_inputs["sell"] || "AAPL"}
                required
              />
              <label for="strategy-buy">Buy stock</label>
              <input id="strategy-buy" name="buy" value={@strategy_inputs["buy"] || "NVDA"} required />
            </div>
            <div :if={@strategy_inputs["goal"] == "idle_cash_to_tbill_sgov"} class="rg-field">
              <label for="strategy-destination">Destination</label>
              <select id="strategy-destination" name="preference">
                <option value="sgov" selected={@strategy_inputs["preference"] != "steakhouse"}>
                  SGOV
                </option>
                <option value="steakhouse" selected={@strategy_inputs["preference"] == "steakhouse"}>
                  Steakhouse USDG
                </option>
              </select>
            </div>
            <div :if={@strategy_inputs["goal"] == "optimize_yield"} class="rg-field">
              <label for="strategy-asset">Deposit asset</label>
              <select id="strategy-asset" name="asset">
                <option value="" selected={@strategy_inputs["asset"] in [nil, ""]}>
                  USDC and USDG
                </option>
                <option value="USDC" selected={@strategy_inputs["asset"] == "USDC"}>USDC</option>
                <option value="USDG" selected={@strategy_inputs["asset"] == "USDG"}>USDG</option>
              </select>
              <%= for {id, name, label, mode, placeholder} <- @yield_inputs do %>
                <label for={id}>{label}</label>
                <input
                  id={id}
                  name={name}
                  value={@strategy_inputs[name]}
                  inputmode={mode}
                  placeholder={placeholder}
                />
              <% end %>
            </div>
            <div :if={@strategy_inputs["goal"] != "optimize_yield"} class="rg-field">
              <label for="strategy-slippage">Slippage (bps)</label>
              <input
                id="strategy-slippage"
                name="slippage_bps"
                value={@strategy_inputs["slippage_bps"] || "50"}
                inputmode="numeric"
              />
            </div>
            <P.button type="submit">Preview plan</P.button>
          </form>
        </details>
        <p :for={{:error, err} <- [@plan]} role="alert">{err.message}</p>
        <div :for={{:ok, plan} <- [@plan]} aria-live="polite">
          <p>Conditional plan · {plan.amount} · Owner signs each transaction.</p>
          <p :if={plan.comparison[:selected]}>Selected destination · {plan.comparison.selected}</p>
          <p :if={plan.comparison[:rule]}>{plan.comparison.rule}</p>
          <ul :if={plan.comparison[:candidates]}>
            <li :for={row <- plan.comparison.candidates}>
              {row.product} · {if row.uplift_bps,
                do: "#{row.uplift_bps} bps uplift",
                else: "APY needed"}
              <span :if={row.gas_breakeven_days}> · {row.gas_breakeven_days} days to recover gas</span>
            </li>
          </ul>
          <ol>
            <li :for={step <- plan.steps}>
              <code>{step.tool}</code> · {step.condition}
              <pre>{Jason.encode!(step.arguments)}</pre>
              <span :for={{f, s} <- step[:bindings] || %{}}>{f} · {s}</span>
            </li>
          </ol>
          <details>
            <summary>Full plan</summary><pre>{Jason.encode!(plan, pretty: true)}</pre>
          </details>
        </div>
      </section>
    </section>
    """
  end
end
