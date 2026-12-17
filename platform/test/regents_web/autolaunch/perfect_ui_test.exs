defmodule RegentsWeb.Autolaunch.PerfectUITest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias Phoenix.LiveView.{AsyncResult, Socket}
  alias RegentsWeb.Autolaunch.{TradeComponent, TradeLive}
  alias RegentsWeb.Endpoint

  @endpoint Endpoint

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
      autolaunch_base_deployment_id: "base-mainnet",
      autolaunch_base_stocks_deployment:
        Application.app_dir(:regents, "priv/autolaunch/deployment/base-stocks.json"),
      autolaunch_robinhood_deployment:
        Application.app_dir(:regents, "priv/autolaunch/deployment/robinhood.json"),
      prelaunch_read_only: true
    ]

    previous = for {key, _} <- settings, do: {key, Application.fetch_env(:regents, key)}
    Application.put_all_env(regents: settings)

    on_exit(fn ->
      for {key, old} <- previous do
        case old do
          {:ok, value} -> Application.put_env(:regents, key, value)
          :error -> Application.delete_env(:regents, key)
        end
      end
    end)
  end

  test "shared URLs restore canonical asset symbols, exact decimal input and slippage" do
    for {query, chain, sell, buy, amount, bps} <- [
          {"chain=bAsE&sell=usdc&buy=nvdac&amount=250.25&slippage=75", :base, "USDC", "NVDAc",
           "250.25", 75},
          {"chain=ROBINHOOD&sell=tsla&buy=nvda&amount=.125&slippage=1000", :robinhood, "TSLA",
           "NVDA", ".125", 1000},
          {"chain=robinhood&buy=nvda", :robinhood, "USDG", "NVDA", "100", 50}
        ] do
      socket = trade(URI.decode_query(query))
      a = socket.assigns
      assert {a.chain, a.sell, a.buy, a.amount, a.slippage_bps} == {chain, sell, buy, amount, bps}

      assert [selected] =
               Floki.find(trade_page(socket), ".trade__slippage button[aria-pressed=true]")

      assert Floki.attribute(selected, "phx-value-bps") == [Integer.to_string(bps)]
    end
  end

  test "unavailable chains and invalid or identical assets fall back to a usable pair" do
    for params <- [
          %{"chain" => "missing", "sell" => "WETH", "buy" => "USDC"},
          %{"sell" => "bad", "buy" => "NVDAc"},
          %{"buy" => "bad"},
          %{"sell" => "WETH", "buy" => "weth"},
          %{"sell" => %{"bad" => "value"}}
        ] do
      a = trade(params).assigns
      assert {a.chain, a.sell, a.buy} == {:base, "USDC", "ETH"}
    end

    Application.delete_env(:regents, :autolaunch_base_deployment)
    a = trade(%{"chain" => "base", "sell" => "WETH", "buy" => "USDC"}).assigns
    assert {a.chain, a.sell, a.buy} == {:robinhood, "USDG", "NVDA"}
  end

  test "bad decimal and slippage parameters cannot become execution inputs" do
    for value <- [
          "",
          "0",
          "-0.01",
          "NaN",
          "1e99",
          "0.0000001",
          String.duplicate("1", 65),
          %{"value" => "x"}
        ] do
      assert trade(%{"amount" => value}).assigns.amount == "100"
    end

    for value <- ["", "0", "-1", "1001", "1.5", "50bps", %{"bps" => "25"}] do
      assert trade(%{"slippage" => value}).assigns.slippage_bps == 50
    end
  end

  test "flip and chain changes produce shareable URLs and restore the pair on the return visit" do
    original = trade(%{"sell" => "USDC", "buy" => "NVDAc", "amount" => "250", "slippage" => "75"})

    for {event, params, expected} <- [
          {"swap_direction", %{},
           %{
             "chain" => "base",
             "sell" => "NVDAc",
             "buy" => "USDC",
             "amount" => "250",
             "slippage" => "75"
           }},
          {"select_chain", %{"chain" => "robinhood"},
           %{
             "chain" => "robinhood",
             "sell" => "USDG",
             "buy" => "NVDA",
             "amount" => "100",
             "slippage" => "50"
           }}
        ] do
      next = event(%{original | transport_pid: self()}, event, params)
      assert {:live, :patch, %{to: url}} = next.redirected
      assert %URI{path: "/autolaunch/trade", query: query} = URI.parse(url)
      assert URI.decode_query(query) == expected
      revisited = trade(URI.decode_query(query)).assigns
      assert {revisited.sell, revisited.buy} == {expected["sell"], expected["buy"]}
    end

    flipped = event(original, "swap_direction", %{})
    assert {flipped.assigns.sell, flipped.assigns.buy} == {"NVDAc", "USDC"}
  end

  test "the picker filters by name, symbol, category and chain, and selecting the opposite leg swaps" do
    opened = event(trade(%{"tab" => "swap"}), "open_picker", %{"leg" => "sell"})
    assert [_] = Floki.find(trade_page(opened), "#trade-picker[phx-key=Escape]")
    assert Floki.attribute(trade_page(opened), "input[name=sell]", "value") == ["USDC"]

    for {query, category, expected} <- [
          {"nVdA", "stocks", ["NVDAc"]},
          {"Coinbase Wrapped BTC", "crypto", ["cbBTC"]},
          {"stablecoin", "all", ["USDC", "EURC", "USDS", "sUSDS", "DAI", "USDT"]},
          {"lst", "crypto", ["cbETH", "wstETH", "weETH", "rETH"]},
          {"stablecoin", "stocks", []}
        ] do
      filtered =
        opened
        |> event("search_assets", %{"search" => query})
        |> event("filter_assets", %{"category" => category})

      page = trade_page(filtered)
      assert Floki.attribute(page, "#trade-assets button", "phx-value-symbol") == expected

      if expected == [],
        do: assert(Floki.text(Floki.find(page, ".trade__empty")) == "No matching assets.")
    end

    assert Floki.find(trade_page(opened), "#trade-assets img[src*='/images/autolaunch/stocks/']") !=
             []

    swapped = event(opened, "select_asset", %{"symbol" => "eth"})

    assert {swapped.assigns.sell, swapped.assigns.buy, swapped.assigns.picker} ==
             {"ETH", "USDC", nil}

    buy = event(swapped, "open_picker", %{"leg" => "buy"})
    refute event(buy, "close_picker", %{}).assigns.picker
    again = event(buy, "select_asset", %{"symbol" => "ETH"})
    assert {again.assigns.sell, again.assigns.buy} == {"USDC", "ETH"}
    assert event(opened, "select_asset", %{"symbol" => "unknown"}).assigns.sell == "USDC"
  end

  test "percentages round down only at the smallest token unit and preserve full wallet precision" do
    for {symbol, balance, amounts} <- [
          {"USDC", 10_000_003, ["2.5", "5.000001", "7.500002", "10.000003"]},
          {"cbBTC", 100_000_003, ["0.25", "0.50000001", "0.75000002", "1.00000003"]},
          {"WETH", 12_345_678_901_234_567_891,
           [
             "3.086419725308641972",
             "6.172839450617283945",
             "9.259259175925925918",
             "12.345678901234567891"
           ]}
        ] do
      socket = trade(%{"sell" => symbol, "buy" => "NVDAc"})
      funded = Phoenix.Component.assign(socket, balances: %{sell: balance, buy: 0})

      assert Floki.attribute(trade_page(funded), "button[phx-click=portion]", "phx-value-percent") ==
               ~w(25 50 75 100)

      for {percent, amount} <- Enum.zip(~w(25 50 75 100), amounts) do
        assert event(funded, "portion", %{"percent" => percent}).assigns.amount == amount
      end

      for empty <- [nil, 0] do
        no_funds = Phoenix.Component.assign(socket, balances: %{sell: empty, buy: nil})
        assert Floki.find(trade_page(no_funds), "button[phx-click=portion]") == []
        assert Floki.find(trade_page(no_funds), "button[phx-click=change_amount]") != []
        assert event(no_funds, "portion", %{"percent" => "100"}).assigns.amount == "100"
      end
    end
  end

  test "the wallet read batches both ERC-20 contracts at one block and keeps a partial balance" do
    alias Regents.Autolaunch.Chain.{Abi, Multicall}
    supervisor = Regents.Autolaunch.TaskSupervisor
    unless Process.whereis(supervisor), do: start_supervised!({Task.Supervisor, name: supervisor})
    socket = trade(%{"sell" => "USDC", "buy" => "NVDAc"})
    wallet = "0x" <> String.duplicate("7", 40)
    hash = "0x" <> String.duplicate("ab", 32)
    targets = [socket.assigns.sell_asset.address, socket.assigns.buy_asset.address]
    balance_call = Abi.encode_erc20("balance_of", [wallet])
    previous = Req.default_options()
    on_exit(fn -> Req.default_options(previous) end)

    Req.default_options(
      plug: fn conn ->
        answer =
          case conn.body_params do
            %{"method" => "eth_chainId"} ->
              "0x2105"

            %{"method" => "eth_getBlockByNumber", "params" => ["latest", false]} ->
              %{number: "0x42", timestamp: "0x44c", hash: hash}

            %{
              "method" => "eth_call",
              "params" => [call, %{"blockHash" => ^hash, "requireCanonical" => true}]
            } ->
              assert call["to"] == Multicall.address()
              "0x82ad56cb" <> batch = call["data"]

              [reads] =
                ABI.decode(
                  "aggregate3((address,bool,bytes)[])",
                  Base.decode16!(batch, case: :mixed)
                )

              assert Enum.map(reads, fn {address, true, data} ->
                       assert "0x" <> Base.encode16(data, case: :lower) == balance_call
                       "0x" <> Base.encode16(address, case: :lower)
                     end) == targets

              results = [{true, <<12_345_678::256>>}, {false, <<>>}]

              "0x" <>
                Base.encode16(
                  ABI.TypeEncoder.encode([results], [{:array, {:tuple, [:bool, :bytes]}}]),
                  case: :lower
                )
          end

        Req.Test.json(conn, %{jsonrpc: "2.0", id: 1, result: answer})
      end
    )

    {:noreply, reading} =
      TradeLive.handle_info({:trade_wallet, wallet}, %{socket | transport_pid: self()})

    assert reading.assigns.balances == %{sell: nil, buy: nil}
    assert_receive {:phoenix, :async_result, {:start, {_ref, _cid, :balances, result}}}, 4_000
    {:noreply, finished} = TradeLive.handle_async(:balances, result, reading)
    assert finished.assigns.balances == %{sell: 12_345_678, buy: nil}
    assert Floki.text(Floki.find(trade_page(finished), ".trade__balance")) =~ "12.345678 USDC"
  end

  test "an account wallet change clears the old balance and ignores a late response" do
    wallet = "0x" <> String.duplicate("1", 40)
    other = "0x" <> String.duplicate("2", 40)
    socket = trade(%{"tab" => "swap"})
    {:noreply, linked} = TradeLive.handle_info({:trade_wallet, wallet}, socket)
    balances = %{sell: 5_000_000, buy: 0}
    {:noreply, funded} = TradeLive.handle_async(:balances, {:ok, {wallet, balances}}, linked)
    assert funded.assigns.balances == balances
    {:noreply, switched} = TradeLive.handle_info({:trade_wallet, other}, funded)
    {:noreply, latest} = TradeLive.handle_async(:balances, {:ok, {wallet, balances}}, switched)
    assert latest.assigns.balances == %{sell: nil, buy: nil}
    {:noreply, failed} = TradeLive.handle_async(:balances, {:exit, :timeout}, latest)
    assert failed.assigns.balances == latest.assigns.balances
  end

  test "signed-in accounts only read verified wallets; signed-out visitors read their connected wallet directly" do
    primary = "0x" <> String.duplicate("1", 40)
    secondary = "0x" <> String.duplicate("2", 40)
    unknown = "0x" <> String.duplicate("3", 40)

    socket =
      Phoenix.Component.assign(%Socket{transport_pid: self()},
        linked: [primary, secondary],
        signed_in: primary,
        active: nil,
        review: nil
      )

    active = fn socket, wallet ->
      {:noreply, updated} =
        TradeComponent.handle_event("onchain_active_wallet", %{"address" => wallet}, socket)

      updated
    end

    secondary_socket = active.(socket, secondary)
    assert_receive {:trade_wallet, ^secondary}
    _wrong_wallet = active.(secondary_socket, unknown)
    assert_receive {:trade_wallet, ^primary}

    _signed_out =
      active.(Phoenix.Component.assign(secondary_socket, linked: nil, signed_in: nil), unknown)

    assert_receive {:trade_wallet, ^unknown}
  end

  test "venue savings are measured against the runner-up; USD values describe the priced leg" do
    socket = trade(%{"sell" => "USDC", "buy" => "NVDAc"})

    venue = fn label, units ->
      %{label: label, amount_out: units, formatted_out: "1", kind: :uniswap_v3, bps_vs_best: 0}
    end

    best = venue.("Best route", 1_010_000_000_000_000_000_000_000)
    next = venue.("Next route", 1_000_000_000_000_000_000_000_000)

    quote = %{
      best: best,
      quotes: [best, next],
      sell: socket.assigns.sell_asset,
      buy: socket.assigns.buy_asset,
      formatted_in: "250.25",
      execution_price: "2",
      formatted_min_out: "0.99",
      block: %{number: 1, timestamp: 1_790_000_000}
    }

    render = fn quote, rate ->
      socket
      |> Phoenix.Component.assign(quote: AsyncResult.ok(quote), rate: AsyncResult.ok(rate))
      |> trade_page()
      |> Floki.text()
    end

    text = render.(quote, Decimal.new(1))
    assert text =~ "+100 bps better than Next route"
    assert text =~ "Wide venue spread"
    assert text =~ "Sell value $250.25"
    tied = %{quote | quotes: [best, %{next | amount_out: best.amount_out}]}
    assert render.(tied, nil) =~ "Same output as Next route"
    single = %{quote | quotes: [best], sell: quote.buy, buy: quote.sell}
    assert render.(single, Decimal.new(1)) =~ "Estimated value $1"
    refute render.(single, nil) =~ "bps better"
    refute render.(single, :test_network) =~ "Estimated value"
  end

  defp trade(params) do
    {:ok, mounted} = TradeLive.mount(%{}, %{}, %Socket{endpoint: Endpoint})
    {:noreply, socket} = TradeLive.handle_params(params, "/autolaunch/trade", mounted)
    socket
  end

  defp event(socket, name, params) do
    {:noreply, next} = TradeLive.handle_event(name, params, socket)
    next
  end

  defp trade_page(socket),
    do: render_component(&TradeLive.render/1, socket.assigns) |> Floki.parse_fragment!()

  describe "Autolaunch product discovery" do
    alias Regents.Autolaunch.Earn.SharedTerms
    alias RegentsWeb.Autolaunch.Components.HomeProducts
    alias RegentsWeb.Components.AppSidebar

    setup do
      keys = [:covered_calls, :exposure, :earn, :earn_products, :autolaunch_base_deployment]
      previous = Map.new(keys, &{&1, Application.fetch_env(:regents, &1)})

      on_exit(fn ->
        for {key, stored} <- previous do
          case stored do
            {:ok, value} -> Application.put_env(:regents, key, value)
            :error -> Application.delete_env(:regents, key)
          end
        end
      end)
    end

    test "Covered Calls and After-hours appear independently in the Trade flyout and searchable links" do
      for calls <- [:on, :off], afters <- [:on, :off] do
        Application.put_env(:regents, :covered_calls, calls)
        Application.put_env(:regents, :exposure, afters)

        flyout_links =
          AppSidebar.submenu_sections("autolaunch", "/autolaunch/trade")
          |> Enum.flat_map(& &1.links)

        {"autolaunch", _, searchable} =
          Enum.find(AppSidebar.searchable_links(), &(elem(&1, 0) == "autolaunch"))

        assert {"Covered Calls", "/autolaunch/stock/covered-call"} in flyout_links ==
                 (calls == :on)

        assert {"After-hours", "/autolaunch/stock/isolated-afters"} in flyout_links ==
                 (afters == :on)

        assert {"Covered Calls", "/autolaunch/stock/covered-call"} in searchable ==
                 (calls == :on)

        assert {"After-hours", "/autolaunch/stock/isolated-afters"} in searchable ==
                 (afters == :on)
      end
    end

    test "an open home page drops a cached rate at expiry and ignores a late result" do
      socket = %Phoenix.LiveView.Socket{assigns: %{__changed__: %{}, earn_leader: nil}}
      deadline = System.monotonic_time(:millisecond) + 50
      leader = %{expires_at: deadline}
      home = RegentsWeb.Autolaunch.HomeLive

      assert {:noreply, shown} = home.handle_async(:earn_leader, {:ok, leader}, socket)
      assert shown.assigns.earn_leader == leader
      assert_receive :expire_earn_leader, 1_000
      assert {:noreply, cleared} = home.handle_info(:expire_earn_leader, shown)
      assert is_nil(cleared.assigns.earn_leader)
      assert {:noreply, late} = home.handle_async(:earn_leader, {:ok, leader}, cleared)
      assert is_nil(late.assigns.earn_leader)
    end

    test "home links to the best cached open Earn rate and falls back when cold" do
      Application.put_env(:regents, :earn, :on)

      Application.put_env(
        :regents,
        :autolaunch_base_deployment,
        Path.expand("priv/autolaunch/deployment/base.json")
      )

      cache = SharedTerms.cache()
      {:ok, _apps} = Application.ensure_all_started(:cachex)
      unless Process.whereis(cache), do: start_supervised!({Cachex, name: cache})

      suffix = System.unique_integer([:positive])
      aave = %{id: "aave-#{suffix}", protocol: "Aave V3", chain_id: 8453}
      morpho = %{id: "morpho-#{suffix}", protocol: "Morpho", chain_id: 8453}
      Application.put_env(:regents, :earn_products, [aave, morpho])

      render_links = fn ->
        %{
          __changed__: nil,
          earn_leader: HomeProducts.cached_earn_leader(),
          spread_leader: nil
        }
        |> HomeProducts.command_strip()
        |> Phoenix.HTML.Safe.to_iodata()
        |> IO.iodata_to_binary()
      end

      assert render_links.() =~ "Compare Base lending APYs"
      refute render_links.() =~ "% APY ·"

      open = %{status: :open, rate: 425 * 10 ** 23, capacity: :uncapped, block: %{number: 9}}
      higher = %{open | rate: 5129 * 10 ** 22}

      Cachex.put!(cache, {aave.id, 0}, open, expire: 10_000)
      Cachex.put!(cache, {morpho.id, 0}, higher, expire: 10_000)
      assert render_links.() =~ "5.12% APY · Morpho"

      Cachex.put!(cache, {:landed, morpho.id}, 1, expire: 10_000)
      assert render_links.() =~ "4.25% APY · Aave V3"

      Cachex.put!(cache, {morpho.id, 1}, %{higher | status: :paused}, expire: 10_000)
      assert render_links.() =~ "4.25% APY · Aave V3"

      # When SharedTerms is cold, fall back to MarketIntelligence's warm snapshot with an integer deadline.
      Cachex.clear!(cache)
      mi_cache = :autolaunch_market_intelligence

      unless Process.whereis(mi_cache),
        do: start_supervised!(Supervisor.child_spec({Cachex, name: mi_cache}, id: mi_cache))

      on_exit(fn -> if Process.whereis(mi_cache), do: Cachex.clear(mi_cache) end)

      Cachex.put!(
        mi_cache,
        :snapshot,
        %{
          observed_at: DateTime.utc_now(:second),
          spreads: [],
          earn_leaders: [
            %{
              id: morpho.id,
              protocol: "Morpho",
              rate_now: %{ray: Integer.to_string(497 * 10 ** 23)}
            }
          ],
          auctions: [],
          covered_calls: []
        },
        expire: 60_000
      )

      leader = HomeProducts.cached_earn_leader()
      assert is_integer(leader.expires_at)
      assert leader.expires_at > System.monotonic_time(:millisecond)
      assert render_links.() =~ "4.97% APY · Morpho"

      {:noreply, assigned} =
        RegentsWeb.Autolaunch.HomeLive.handle_async(
          :earn_leader,
          {:ok, leader},
          %Socket{assigns: %{__changed__: %{}, earn_leader: nil}}
        )

      assert assigned.assigns.earn_leader == leader

      Application.put_env(:regents, :earn, :off)
      refute render_links.() =~ "/autolaunch/earn"
    end
  end

  test "every directory Trade link uses its chain's stablecoin and the same pair on the stock page" do
    alias Regents.Autolaunch.Trade.Catalog
    alias RegentsWeb.Autolaunch.{StockLive, UpcomingLive}

    {:ok, stocks} = UpcomingLive.mount(%{}, %{}, %Phoenix.LiveView.Socket{})
    {:noreply, stocks} = UpcomingLive.handle_params(%{}, "/autolaunch/stocks", stocks)

    pages = max(1, div(stocks.assigns.count, 25) + 1)

    stocks =
      Enum.reduce(1..pages, stocks, fn _, acc ->
        Enum.reduce(
          for(stage <- ~w(available soon feed_required), chain <- ~w(base robinhood),
            do: "upcoming-#{stage}-#{chain}"
          ),
          acc,
          fn column_id, inner ->
            {:noreply, next} =
              UpcomingLive.handle_event("show_more_column", %{"column" => column_id}, inner)

            next
          end
        )
      end)

    page = discovery_html(UpcomingLive.render(stocks.assigns))

    for {chain, stable} <- [base: "USDC", robinhood: "USDG"],
        %{category: "stock", symbol: symbol} <- Catalog.assets(chain) do
      path = "/autolaunch/trade?chain=#{chain}&sell=#{stable}&buy=#{symbol}"
      assert [link] = Floki.find(page, ".upcoming-stock__trade[href='#{path}']")
      assert Floki.text(link) == "Trade #{symbol}"
      {:ok, stock} = StockLive.mount(%{"symbol" => symbol}, %{}, %Phoenix.LiveView.Socket{})

      assert [_link] =
               Floki.find(
                 discovery_html(StockLive.render(stock.assigns)),
                 "nav a[href='#{path}']"
               )
    end
  end

  test "a cold spread remains actionable and a fresh $100 scan supplies the badge on both stock pages" do
    alias RegentsWeb.Autolaunch.{StockLive, UpcomingLive}

    {:ok, _} = Application.ensure_all_started(:cachex)
    cache = :autolaunch_stock_market_data
    unless Process.whereis(cache), do: start_supervised!({Cachex, name: cache})
    Cachex.del!(cache, {:trade_spread, "NVDA"})
    on_exit(fn -> if Process.whereis(cache), do: Cachex.del(cache, {:trade_spread, "NVDA"}) end)

    render_spreads = fn ->
      params = %{"q" => "NVDA"}
      {:ok, list} = UpcomingLive.mount(params, %{}, %Phoenix.LiveView.Socket{})
      {:noreply, list} = UpcomingLive.handle_params(params, "/autolaunch/stocks", list)
      {:ok, detail} = StockLive.mount(%{"symbol" => "NVDAc"}, %{}, %Phoenix.LiveView.Socket{})

      [UpcomingLive.render(list.assigns), StockLive.render(detail.assigns)]
      |> Enum.map(&discovery_html/1)
      |> Enum.flat_map(&Floki.find(&1, "a.stock-spread"))
    end

    cold = render_spreads.()
    assert [_, _, _] = cold
    assert Enum.all?(cold, &(Floki.text(&1) == "Dual-listed · Compare spread"))

    now = System.system_time(:second)

    row = %{
      ticker: "NVDA",
      spread_bps: 18,
      cheaper_chain: "robinhood",
      base_block: %{timestamp: now},
      robinhood_block: %{timestamp: now}
    }

    StockLive.cache_spreads(
      {:ok, %{amount: "100", spreads: [%{row | base_block: %{timestamp: now - 121}}]}}
    )

    StockLive.cache_spreads({:ok, %{amount: "500", spreads: [row]}})
    assert render_spreads.() == cold
    StockLive.cache_spreads({:ok, %{amount: "100", spreads: [row]}})
    older = %{row | spread_bps: 11, base_block: %{timestamp: now - 1}}
    StockLive.cache_spreads({:ok, %{amount: "100", spreads: [older]}})
    assert Enum.all?(render_spreads.(), &(Floki.text(&1) == "+18 bps · Cheaper on Robinhood"))
  end

  test "Base and Robinhood token trade panels link to the actual quote asset and omit invalid pairs" do
    alias Regents.Autolaunch.Trade.Catalog
    alias RegentsWeb.Autolaunch.{RobinhoodTokenLive, TokenLive}

    for {module, chain, symbol, stable} <- [
          {TokenLive, :base, "AAPLc", "USDC"},
          {RobinhoodTokenLive, :robinhood, "TSLA", "USDG"}
        ] do
      {:ok, asset} = Catalog.find_asset(chain, symbol)

      auction = %{
        chain_id: asset.chain_id,
        quote_token_symbol: String.downcase(symbol),
        quote_token_address: asset.address
      }

      link = fn auction ->
        discovery_html(module.quote_swap(%{__changed__: nil, auction: auction}))
      end

      page = link.(auction)

      assert Floki.attribute(page, "a", "href") == [
               "/autolaunch/trade?chain=#{chain}&sell=#{stable}&buy=#{symbol}"
             ]

      assert Floki.text(page) =~ "Need #{symbol}? Swap #{stable} → #{symbol}"
      assert Floki.find(link.(%{auction | quote_token_symbol: "unknown"}), "a") == []

      assert Floki.find(
               link.(%{
                 auction
                 | quote_token_address: "0x0000000000000000000000000000000000000000"
               }),
               "a"
             ) == []

      assert Floki.find(
               link.(%{auction | quote_token_symbol: stable, quote_token_address: nil}),
               "a"
             ) == []

      assert Floki.find(link.(%{auction | chain_id: 1}), "a") == []
    end
  end

  test "a connected stock detail receives new spread readings and expires them without another scan" do
    alias RegentsWeb.Autolaunch.StockLive

    {:ok, _} = Application.ensure_all_started(:cachex)
    cache = :autolaunch_stock_market_data
    unless Process.whereis(cache), do: start_supervised!({Cachex, name: cache})
    Cachex.del!(cache, {:trade_spread, "AAPL"})

    {:ok, socket} =
      StockLive.mount(%{"symbol" => "AAPLc"}, %{}, %Phoenix.LiveView.Socket{transport_pid: self()})

    at = System.system_time(:second) - 118

    StockLive.cache_spreads(
      {:ok,
       %{
         amount: "100",
         spreads: [
           %{
             ticker: "AAPL",
             spread_bps: -12,
             cheaper_chain: "base",
             base_block: %{timestamp: at},
             robinhood_block: %{timestamp: at}
           }
         ]
       }}
    )

    assert_receive :stock_spreads_updated
    {:noreply, warm} = StockLive.handle_info(:stock_spreads_updated, socket)
    assert warm.assigns.spreads["AAPLc"].label == "-12 bps · Cheaper on Base"
    assert_receive :stock_spreads_updated, 2500
    {:noreply, expired} = StockLive.handle_info(:stock_spreads_updated, warm)
    assert expired.assigns.spreads["AAPLc"].label == "Dual-listed · Compare spread"
  end

  test "expanded dual-listed routes like AMD are admitted to the spread scan and link to compare" do
    alias RegentsWeb.Autolaunch.StockLive

    for {symbol, path} <- [
          {"AMDc", "/autolaunch/trade?chain=base&buy=AMDc"},
          {"AMD", "/autolaunch/trade?chain=robinhood&buy=AMD"}
        ] do
      {:ok, stock} = StockLive.mount(%{"symbol" => symbol}, %{}, %Phoenix.LiveView.Socket{})
      page = discovery_html(StockLive.render(stock.assigns))
      assert Floki.attribute(page, "a.stock-spread", "href") == [path]
      assert Floki.text(Floki.find(page, "a.stock-spread")) =~ "Compare spread"
    end
  end

  defp discovery_html(rendered) do
    rendered
    |> Phoenix.HTML.Safe.to_iodata()
    |> IO.iodata_to_binary()
    |> Floki.parse_fragment!()
  end
end
