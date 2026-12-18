defmodule RegentsWeb.Autolaunch.TradeFlagshipTest do
  use ExUnit.Case, async: false

  import Phoenix.Component, only: [assign: 2]
  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias Phoenix.LiveView.{AsyncResult, Socket}
  alias Regents.Autolaunch.Earn.Amount
  alias Regents.Autolaunch.Trade.Catalog
  alias RegentsWeb.Autolaunch.TradeLive
  alias RegentsWeb.Endpoint

  @endpoint Endpoint
  @cache :autolaunch_market_intelligence

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)

    unless Process.whereis(Regents.PubSub),
      do: start_supervised!({Phoenix.PubSub, name: Regents.PubSub})

    unless Process.whereis(Endpoint), do: start_supervised!({Endpoint, server: false})
    :ok
  end

  setup do
    settings = [
      autolaunch_base_deployment:
        Application.app_dir(:regents, "priv/autolaunch/deployment/base.json"),
      autolaunch_robinhood_deployment:
        Application.app_dir(:regents, "priv/autolaunch/deployment/robinhood.json"),
      prelaunch_read_only: true,
      earn: :on
    ]

    before = for {key, _} <- settings, do: {key, Application.fetch_env(:regents, key)}
    Application.put_all_env(regents: settings)

    on_exit(fn ->
      for {key, previous} <- before do
        case previous do
          {:ok, value} -> Application.put_env(:regents, key, value)
          :error -> Application.delete_env(:regents, key)
        end
      end
    end)
  end

  test "stablecoin buys show dollars per share and flip twice without touching the quote" do
    socket = quoted()
    assert text(socket, ".trade__unit-rate b") == "1 NVDAc ≈ $154.73"
    flipped = event(socket, "toggle_rate")
    assert flipped.assigns.quote == socket.assigns.quote
    assert text(flipped, ".trade__unit-rate b") == "1 USDC ≈ 0.00646293 NVDAc"
    assert attr(flipped, "[phx-click=toggle_rate]", "aria-pressed") == ["true"]
    assert text(event(flipped, "toggle_rate"), ".trade__unit-rate b") == "1 NVDAc ≈ $154.73"
  end

  test "selling a stock retains the per-share direction and missing USD rates use stablecoin units" do
    quote = sample_quote(:robinhood, "NVDA", "USDG", "2", "301")
    socket = quoted(quote)
    assert text(socket, ".trade__unit-rate b") == "1 NVDA ≈ $150.50"

    assert text(assign(socket, rate: AsyncResult.ok(nil)), ".trade__unit-rate b") ==
             "1 NVDA ≈ 150.5 USDG"

    assert text(event(socket, "toggle_rate"), ".trade__unit-rate b") == "1 USDG ≈ 0.00664451 NVDA"
  end

  test "empty, invalid and zero operands omit the rate even with a zero runner-up" do
    for operand <- ["0", "bad", nil], side <- [:buy, :sell] do
      original = sample_quote()
      empty = %{original.best | amount_out: 0, formatted_out: operand}

      quote =
        case side do
          :buy -> %{original | best: empty, quotes: [empty, empty]}
          :sell -> %{original | formatted_in: operand}
        end

      refute attr(quoted(quote), "button", "phx-click") |> Enum.member?("toggle_rate")
    end
  end

  test "venue warnings, wide spreads and high tolerance are visible independently" do
    q = sample_quote()
    peer = %{q.best | amount_out: div(q.best.amount_out, 2), label: "Alternative"}

    assert text(quoted(%{q | quotes: [q.best, peer]}), ".trade__spread-warning") =~
             "Wide venue spread"

    assert text(quoted(Map.put(q, :warnings, ["Thin liquidity"])), ".trade__spread-warning") =~
             "Thin liquidity"

    assert text(assign(quoted(q), slippage_bps: 300), ".trade__spread-warning") =~ "High slippage"
  end

  test "tight venues and normal tolerance leave healthy quotes quiet" do
    q = sample_quote()
    peer = %{q.best | amount_out: q.best.amount_out - 30, label: "Alternative"}
    assert text(quoted(%{q | quotes: [q.best, peer]}), ".trade__spread-warning") == ""
  end

  test "connected dual-listed buys read both chains at the entered notional and switch to the cheaper one" do
    socket = trade(%{"buy" => "NVDAc", "amount" => "250.25"})
    owner = self()

    read = fn req ->
      send(owner, {:request, req})
      out = if req.chain == :base, do: "1", else: "1.004"
      {:ok, sample_quote(req.chain, req.sell, req.buy, req.amount, out)}
    end

    socket = assign(%{socket | transport_pid: self()}, quote_reader: read)
    reading = event(socket, "refresh")
    assert_receive {:request, %{chain: :base, sell: "USDC", buy: "NVDAc", amount: "250.25"}}
    assert_receive {:request, %{chain: :robinhood, sell: "USDG", buy: "NVDA", amount: "250.25"}}
    socket = reading |> finish(:counterpart) |> finish(:quote)

    assert text(socket, ".trade__cross-chain") =~
             "Robinhood Chain is 39 bps cheaper for $250.25 NVDA"

    assert [url] = attr(socket, ".trade__cross-chain a", "href")

    assert query(url) == %{
             "chain" => "robinhood",
             "sell" => "USDG",
             "buy" => "NVDA",
             "amount" => "250.25"
           }

    destination = trade(query(url)).assigns
    assert destination.page_title == "Trade USDG → NVDA on Robinhood Chain"
    assert destination.page_description =~ "USDG to NVDA on Robinhood Chain"
  end

  test "Robinhood can switch to Base and stale, unequal, worse or marginal quotes never signal a saving" do
    q = sample_quote(:robinhood, "USDG", "AAPL", "100", "1")
    base = sample_quote(:base, "USDC", "AAPLc", "100", "1.1")
    socket = assign(quoted(q), slippage_bps: 75)
    opportunity = assign(socket, counterpart: base)
    assert [url] = attr(opportunity, ".trade__cross-chain a", "href")
    assert query(url)["buy"] == "AAPLc"
    assert query(url)["slippage"] == "75"
    assert text(opportunity, ".trade__cross-chain") =~ "Base is 909 bps cheaper"

    for other <- [
          put_in(base.block.timestamp, System.system_time(:second) - 121),
          %{base | amount_in: base.amount_in + 1},
          %{base | best: %{base.best | amount_out: 100_000_010}},
          %{base | best: %{base.best | amount_out: 99_000_000}},
          sample_quote(:base, "USDC", "NVDAc", "100", "2")
        ] do
      assert text(assign(socket, counterpart: other), ".trade__cross-chain") == ""
    end
  end

  test "WETH, SGOV and stock sales never request a counterpart" do
    owner = self()

    for {chain, sold, bought} <- [
          {:base, "USDC", "WETH"},
          {:robinhood, "USDG", "SGOV"},
          {:base, "NVDAc", "USDC"}
        ] do
      socket = trade(%{"chain" => to_string(chain), "sell" => sold, "buy" => bought})

      read = fn req ->
        send(owner, {:read, req.chain})
        {:error, :chain_unavailable}
      end

      connected = assign(%{socket | transport_pid: self()}, quote_reader: read)
      result = connected |> event("refresh") |> finish(:quote)
      assert_receive {:read, ^chain}
      refute_receive {:read, _}, 10
      assert result.assigns.counterpart == nil
      assert text(result, ".trade__cross-chain") == ""
    end
  end

  test "an interrupted counterpart leaves the active quote usable and invalid amounts clear it" do
    socket = quoted()
    {:noreply, failed} = TradeLive.handle_async(:counterpart, {:exit, :timeout}, socket)
    assert failed.assigns.quote == socket.assigns.quote
    assert text(failed, ".trade__cross-chain") == ""
    invalid = event(failed, "change_amount", %{"amount" => "0"})
    {:noreply, late} = TradeLive.handle_async(:quote, {:ok, {:ok, sample_quote()}}, invalid)
    assert late.assigns.quote.failed == :invalid_amount
  end

  test "the connected clock replaces its timer and starts an actual quote read on expiry" do
    socket = quoted()
    refute socket.assigns.refresh_timer
    owner = self()

    read = fn req ->
      send(owner, {:read, req.chain})
      {:error, :chain_unavailable}
    end

    connected = assign(%{socket | transport_pid: self()}, quote_reader: read)
    {:noreply, running} = TradeLive.handle_info({:trade_review, false}, connected)
    first = running.assigns.refresh_timer
    assert Process.read_timer(first) in 1..15_000
    {:noreply, next} = TradeLive.handle_info(:auto_refresh_quote, running)
    refute Process.read_timer(first)
    assert Process.read_timer(next.assigns.refresh_timer) in 1..15_000
    assert next.assigns.quote.loading == :background
    assert_receive {:read, :base}
    assert finish(next, :quote).assigns.quote.failed == :chain_unavailable
  end

  test "wallet review freezes even an already queued refresh and closing review restarts the clock" do
    initial = quoted()
    connected = %{initial | transport_pid: self()}

    panel_socket = %Socket{
      transport_pid: self(),
      private: %{lifecycle: %Phoenix.LiveView.Lifecycle{}, live_temp: %{}}
    }

    {:ok, panel} = TradeLive.WalletPanel.mount(panel_socket)
    panel = assign(panel, review: %{id: "review-1"}, id: "trade-wallet-panel")
    Phoenix.LiveView.Lifecycle.after_render(panel)
    loading = assign(connected, quote: AsyncResult.loading(initial.assigns.quote, :background))

    {:noreply, frozen} =
      TradeLive.handle_async(:quote, {:ok, {:error, :chain_unavailable}}, loading)

    assert frozen.assigns.quote == initial.assigns.quote
    assert_receive {:trade_review, true} = opened
    {:noreply, reviewing} = TradeLive.handle_info(opened, frozen)
    {:noreply, paused} = TradeLive.handle_info(:auto_refresh_quote, reviewing)
    refute paused.assigns.refresh_timer
    assert text(paused, ".trade__refresh") =~ "Paused while reviewing"

    {:noreply, closed} = TradeLive.WalletPanel.handle_event("close_review", %{}, panel)
    Phoenix.LiveView.Lifecycle.after_render(closed)
    assert_receive {:trade_review, false} = dismissed
    {:noreply, resumed} = TradeLive.handle_info(dismissed, paused)
    assert Process.read_timer(resumed.assigns.refresh_timer) in 1..15_000
  end

  test "the picker cancels a running timer and invalidates a pending background result" do
    original = quoted()

    {:noreply, clock} =
      TradeLive.handle_info({:trade_review, false}, %{original | transport_pid: self()})

    loading = assign(clock, quote: AsyncResult.loading(clock.assigns.quote, :background))
    picker = event(loading, "open_picker", %{"leg" => "sell"})
    refute Process.read_timer(clock.assigns.refresh_timer)
    refute picker.assigns.refresh_timer
    {:noreply, late} = TradeLive.handle_async(:quote, {:exit, :timeout}, picker)
    assert late.assigns.quote == original.assigns.quote
    assert text(late, ".trade__refresh") =~ "Paused while choosing"
    assert Process.read_timer(event(late, "close_picker").assigns.refresh_timer) in 1..15_000
  end

  test "popular chips patch to chain-specific stablecoin buys and retain amount and slippage" do
    for {chain, stable, symbols} <- [
          {"base", "USDC", ~w(ETH WETH cbBTC AERO NVDAc TSLAc)},
          {"robinhood", "USDG", ~w(NVDA PLTR TSLA AAPL SGOV SPY)}
        ] do
      socket = trade(%{"chain" => chain, "amount" => "25.75", "slippage" => "75"})
      links = page(socket) |> Floki.find(".trade__chips a[data-phx-link=patch]")
      targets = Enum.map(links, fn link -> link |> Floki.attribute("href") |> hd() |> query() end)
      assert Enum.map(targets, & &1["buy"]) == symbols

      for params <- targets do
        assert {params["chain"], params["sell"], params["amount"], params["slippage"]} ==
                 {chain, stable, "25.75", "75"}

        assert trade(params).assigns.buy == params["buy"]
      end
    end
  end

  test "mount seeds ranked cached spreads, including parity without a trade link" do
    {:ok, _} = Application.ensure_all_started(:cachex)
    unless Process.whereis(@cache), do: start_supervised!({Cachex, name: @cache})
    on_exit(fn -> Cachex.del(@cache, :snapshot) end)
    rows = [row("AAPL", 10, "robinhood"), row("PLTR", 0, "parity"), row("NVDA", -87, "base")]
    {:ok, true} = Cachex.put(@cache, :snapshot, %{spreads: rows})
    socket = trade(%{"tab" => "spreads"})
    assert Enum.map(socket.assigns.last_scan.spreads, & &1.ticker) == ~w(NVDA AAPL PLTR)
    assert text(socket, "#spreads h2") == "Cross-chain spreads"
    assert [base, rh] = attr(socket, ".trade__board a", "href") |> Enum.map(&query/1)
    assert base == %{"chain" => "base", "sell" => "USDC", "buy" => "NVDAc", "amount" => "100"}
    assert rh["buy"] == "AAPL"
    assert text(socket, ".trade__board tbody tr:last-child") =~ "Same price"
    assert length(attr(socket, ".trade__board img", "src")) == 3
  end

  test "live scans replace cached rows at the scanned notional and a failed rescan keeps them visible" do
    rows = [row("NVDA", 50, "robinhood")]
    result = {:ok, %{amount: "275.5", spreads: rows, errors: []}}
    {:noreply, scanned} = TradeLive.handle_async(:scan, {:ok, result}, trade(%{"tab" => "spreads"}))
    assert [url] = attr(scanned, "#spreads a", "href")
    assert query(url)["amount"] == "275.5"
    {:noreply, failed} = TradeLive.handle_async(:scan, {:exit, :timeout}, scanned)
    assert attr(failed, "#spreads a", "href") == [url]
    assert text(failed, "#spreads [role=alert]") =~ "interrupted"
  end

  test "each strategy card builds its named plan in one press and exposes matching manual inputs" do
    socket = trade(%{"tab" => "spreads"})
    presets = attr(socket, "#strategy [phx-click=select_preset]", "phx-value-preset")

    assert presets ==
             ~w(idle_cash_to_tbill_sgov optimize_yield stock_rotation best_stock_execution)

    for goal <- presets do
      selected = event(socket, "select_preset", %{"preset" => goal})
      assert {:ok, %{goal: ^goal, steps: [_ | _]}} = selected.assigns.plan
      assert text(selected, "#strategy ol") != ""
      assert selected.assigns.strategy_inputs["goal"] == goal
      assert text(selected, "#strategy summary") =~ "Customize parameters"
      assert attr(selected, "#strategy-goal option[selected]", "value") == [goal]
    end

    rotated = event(socket, "select_preset", %{"preset" => "stock_rotation"})
    assert rotated.assigns.strategy_inputs["sell"] == "AAPL"
    assert rotated.assigns.strategy_inputs["buy"] == "NVDA"
    assert rotated.assigns.strategy_inputs["amount"] == "1"
  end

  test "an invalid or missing preset preserves the chosen plan and form values" do
    selected =
      event(trade(%{"tab" => "spreads"}), "select_preset", %{"preset" => "best_stock_execution"})

    for params <- [%{}, %{"preset" => "other"}, %{"preset" => %{"goal" => "stock_rotation"}}] do
      assert event(selected, "select_preset", params) == selected
    end
  end

  test "TradeLive switches cleanly across Swap, Spreads & Planner, and Automations & MCP tabs" do
    overview = trade(%{})
    assert overview.assigns.active_tab == :overview
    assert Floki.find(page(overview), "#trade-panel-swap") == []
    assert Floki.find(page(overview), "#trade-read") == []
    gallery_links = attr(overview, "#trade-gallery a", "href")

    for section <-
          RegentsWeb.Components.AppSidebar.submenu_sections("autolaunch", "/autolaunch/trade"),
        {_, path} <- section.links do
      assert path in gallery_links
    end

    assert "/autolaunch/trade?tab=swap" in gallery_links
    assert "/autolaunch/trade?tab=spreads" in gallery_links
    assert "/autolaunch/stocks" in gallery_links
    assert trade(%{"buy" => "NVDAc"}).assigns.active_tab == :swap

    swap = trade(%{"tab" => "swap"})
    assert swap.assigns.active_tab == :swap
    assert Floki.find(page(swap), "#trade-panel-swap") != []
    assert Floki.find(page(swap), "#spreads") == []
    assert Floki.find(page(swap), "#automations") == []

    spreads = event(swap, "switch_tab", %{"tab" => "spreads"})
    assert spreads.assigns.active_tab == :spreads
    assert Floki.find(page(spreads), "#spreads") != []
    assert Floki.find(page(spreads), "#strategy") != []
    assert Floki.find(page(spreads), "#trade-panel-swap") == []

    automations = event(spreads, "switch_tab", %{"tab" => "automations"})
    assert automations.assigns.active_tab == :automations
    assert Floki.find(page(automations), "#automations") != []
    assert Floki.find(page(automations), "#spreads") == []
  end

  defp row(ticker, bps, cheaper),
    do: %{
      ticker: ticker,
      spread_bps: bps,
      cheaper_chain: cheaper,
      base_price_usd: "150",
      robinhood_price_usd: "151"
    }

  defp trade(params) do
    {:ok, mounted} = TradeLive.mount(params, %{}, %Socket{endpoint: Endpoint})
    {:noreply, socket} = TradeLive.handle_params(params, "/autolaunch/trade", mounted)
    socket
  end

  defp sample_quote(
         chain \\ :base,
         sell \\ "USDC",
         buy \\ "NVDAc",
         input \\ "100",
         output \\ "0.64629357"
       ) do
    {:ok, sold} = Catalog.find_asset(chain, sell)
    {:ok, bought} = Catalog.find_asset(chain, buy)
    {:valid, units} = Amount.entry(input, sold.decimals)
    {:valid, received} = Amount.entry(output, bought.decimals)

    best = %{
      kind: :uniswap_v3,
      label: "Best venue",
      amount_out: received,
      formatted_out: output,
      bps_vs_best: 0
    }

    %{
      chain: chain,
      sell: sold,
      buy: bought,
      amount_in: units,
      formatted_in: input,
      best: best,
      formatted_min_out: output,
      quotes: [best],
      block: %{number: 123, timestamp: System.system_time(:second)}
    }
  end

  defp quoted(quote \\ sample_quote()) do
    params = %{
      "chain" => to_string(quote.chain),
      "sell" => quote.sell.symbol,
      "buy" => quote.buy.symbol
    }

    assign(trade(params), quote: AsyncResult.ok(quote), rate: AsyncResult.ok(Decimal.new(1)))
  end

  defp event(socket, name, params \\ %{}) do
    {:noreply, next} = TradeLive.handle_event(name, params, socket)
    next
  end

  defp finish(socket, name) do
    assert_receive {:phoenix, :async_result, {:start, {_ref, _cid, ^name, result}}}, 1_000
    {:noreply, next} = TradeLive.handle_async(name, result, socket)
    next
  end

  defp page(socket),
    do: render_component(&TradeLive.render/1, socket.assigns) |> Floki.parse_fragment!()

  defp text(socket, selector),
    do: socket |> page() |> Floki.find(selector) |> Floki.text() |> String.trim()

  defp attr(socket, selector, key),
    do: socket |> page() |> Floki.find(selector) |> Floki.attribute(key)

  defp query(url) do
    assert %URI{path: "/autolaunch/trade", query: params} = URI.parse(url)
    URI.decode_query(params)
  end
end
