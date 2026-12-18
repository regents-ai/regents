defmodule RegentsWeb.Autolaunch.DiscoveryPagesTest do
  use ExUnit.Case, async: false

  alias Phoenix.LiveView.Socket

  alias RegentsWeb.Autolaunch.{
    HowItWorksLive,
    LaunchesLive,
    PublicDocuments,
    RegentLive,
    StockLive,
    TradeLive,
    UpcomingLive
  }

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)

    unless Process.whereis(Regents.PubSub),
      do: start_supervised!({Phoenix.PubSub, name: Regents.PubSub})

    unless Process.whereis(RegentsWeb.Endpoint),
      do: start_supervised!({RegentsWeb.Endpoint, server: false})

    :ok
  end

  setup do
    for {key, value} <- [
          autolaunch_base_deployment:
            Application.app_dir(:regents, "priv/autolaunch/deployment/base.json"),
          autolaunch_base_deployment_id: "base-mainnet",
          autolaunch_base_stocks_deployment:
            Application.app_dir(:regents, "priv/autolaunch/deployment/base-stocks.json"),
          autolaunch_robinhood_deployment:
            Application.app_dir(:regents, "priv/autolaunch/deployment/robinhood.json"),
          prelaunch_read_only: true,
          earn: :off
        ] do
      previous = Application.fetch_env(:regents, key)
      Application.put_env(:regents, key, value)

      on_exit(fn ->
        case previous do
          {:ok, old} -> Application.put_env(:regents, key, old)
          :error -> Application.delete_env(:regents, key)
        end
      end)
    end

    :ok
  end

  test "stock search renders both chain identities and their distinct trade destinations" do
    page = directory(%{"q" => "NVDA"})
    assert Floki.text(Floki.find(page, "#stock-directory-count")) =~ "2 stocks"
    assert Floki.find(page, "form[phx-change=filter]") != []

    assert Floki.attribute(page, ".upcoming-stock__actions a", "href") == [
             "/autolaunch/trade?chain=base&buy=NVDAc",
             "/autolaunch/trade?chain=robinhood&buy=NVDA"
           ]

    assert Floki.find(page, "#home-products") == []
  end

  test "empty search keeps reset available and removes stock actions" do
    page = directory(%{"q" => "no such listed ticker"})
    assert Floki.text(Floki.find(page, "[role=status]")) =~ "No stocks match"
    assert Floki.find(page, "#stock-directory-filters a[href='/autolaunch/stocks']") != []
    assert Floki.find(page, ".upcoming-stock__actions") == []
  end

  test "stock detail, sibling, and trade form agree about which asset is selected" do
    for {stock, chain, sibling} <- [{"AAPLc", :base, "AAPL"}, {"AAPL", :robinhood, "AAPLc"}] do
      {:ok, socket} = StockLive.mount(%{"symbol" => stock}, %{}, %Socket{})
      page = parse(StockLive.render(socket.assigns))
      [href] = Floki.attribute(page, ".upcoming-details__action .rg-button--primary", "href")
      {:ok, trade} = TradeLive.mount(URI.decode_query(URI.parse(href).query), %{}, %Socket{})
      assert {trade.assigns.chain, trade.assigns.buy} == {chain, stock}
      assert Floki.find(page, "a[href='/autolaunch/stocks/#{sibling}']") != []
      assert Floki.find(page, "a[href^='/autolaunch/create']") == []
    end
  end

  test "disallowed stock routes and unknown query values cannot select an invalid trade pair" do
    {:ok, socket} = StockLive.mount(%{"symbol" => "COINc"}, %{}, %Socket{})

    assert Floki.find(parse(StockLive.render(socket.assigns)), "nav a[href^='/autolaunch/trade']") ==
             []

    assert_raise RegentsWeb.NotFoundError, fn ->
      StockLive.mount(%{"symbol" => "unknown"}, %{}, %Socket{})
    end

    for params <- [
          %{"chain" => "invalid", "buy" => "no token"},
          %{"chain" => "base", "buy" => "USDC"}
        ] do
      {:ok, trade} = TradeLive.mount(params, %{}, %Socket{})

      assert {trade.assigns.chain, trade.assigns.sell, trade.assigns.buy} ==
               {:base, "USDC", "ETH"}
    end
  end

  test "historical pool observations render valid UTC timestamps" do
    {:ok, socket} = StockLive.mount(%{"symbol" => "NVDAc"}, %{}, %Socket{})

    page = parse(StockLive.render(socket.assigns))
    assert length(Floki.find(page, "#stock-pools tbody tr")) == length(socket.assigns.stock.pools)
    assert Floki.find(page, "#stock-pools thead th[scope=col]") != []
    assert Floki.text(Floki.find(page, "#stock-pools")) =~ "Historical"
    dates = Floki.attribute(page, "#stock-pools .upcoming-details__pool time", "datetime")

    assert dates != []
    assert Enum.all?(dates, &match?({:ok, _, 0}, DateTime.from_iso8601(&1)))
  end

  test "every auction guide jump leads to exactly one section heading" do
    {:ok, socket} = HowItWorksLive.mount(%{}, %{}, %Socket{endpoint: RegentsWeb.Endpoint})
    page = parse(HowItWorksLive.render(socket.assigns))
    jumps = Floki.attribute(page, "nav[aria-label='On this page'] a", "href")
    assert length(jumps) == 6
    for jump <- jumps, do: assert([{"h2", _, _}] = Floki.find(page, jump))
    assert Floki.text(Floki.find(page, "#how-it-works-defi")) =~ "Base DeFi"
  end

  test "LaunchesLive switches between Auctions and Launched Tokens and handles empty states" do
    options =
      RegentsWeb.Autolaunch.HomeMarket.options(%{"view" => "auctions", "state" => "active"})

    assigns = %{
      __changed__: nil,
      live_action: :auctions,
      options: options,
      all: %{},
      loading: false,
      failed: false,
      records: [],
      has_more: false,
      revstake_stats: %Phoenix.LiveView.AsyncResult{},
      memestock_stats: %Phoenix.LiveView.AsyncResult{}
    }

    for {read_only, destination} <- [
          {true, "/autolaunch/how-it-works"},
          {false, "/autolaunch/create"}
        ] do
      Application.put_env(:regents, :prelaunch_read_only, read_only)
      page = parse(LaunchesLive.render(assigns))
      assert Floki.find(page, "#launches-tabs a[href='/autolaunch/auctions'][aria-current=page]") != []
      assert Floki.find(page, "#launches-tabs a[href='/autolaunch/tokens']") != []
      assert Floki.text(Floki.find(page, ".market-list__empty h2")) == "No live auctions"
      assert Floki.find(page, ".market-list__empty a[href='#{destination}']") != []
      assert [_single_status_control] = Floki.find(page, "select[name=state]")
    end

    token_options = RegentsWeb.Autolaunch.HomeMarket.options(%{"view" => "tokens"})

    tokens_page =
      parse(LaunchesLive.render(%{assigns | live_action: :tokens, options: token_options}))

    assert Floki.find(tokens_page, "#launches-tabs a[href='/autolaunch/tokens'][aria-current=page]") != []
    assert Floki.text(Floki.find(tokens_page, ".market-list__empty h2")) == "No tokens yet"
    assert Floki.find(tokens_page, ".market-list__empty a[href='/autolaunch/auctions']") != []
    assert Floki.find(tokens_page, "#auction-stats") == []
  end

  test "RegentLive renders Overview and Fee Converter tabs cleanly" do
    base_assigns = %{
      __changed__: %{},
      live_action: :regent,
      active_tab: :regent,
      local_lab?: false,
      revenue_sources: [],
      facts: %Phoenix.LiveView.AsyncResult{},
      base_lane: %Phoenix.LiveView.AsyncResult{},
      robinhood_lane: %Phoenix.LiveView.AsyncResult{},
      convert_base: %Phoenix.LiveView.AsyncResult{},
      convert_robinhood: %Phoenix.LiveView.AsyncResult{},
      convert_base_names: [],
      convert_robinhood_names: [],
      account_control: %{kind: :signed_out},
      access_context: nil,
      session_lease: nil
    }

    overview_page = parse(RegentLive.render(base_assigns))
    assert Floki.find(overview_page, "#regent-tabs a[href='/autolaunch/regent'][aria-current=page]") != []
    assert Floki.find(overview_page, "#regent-tabs a[href='/autolaunch/convert']") != []
    assert Floki.text(Floki.find(overview_page, "h1")) =~ "REGENT"

    fee_page = parse(RegentLive.render(%{base_assigns | live_action: :convert, active_tab: :convert}))
    assert Floki.find(fee_page, "#regent-tabs a[href='/autolaunch/convert'][aria-current=page]") != []
    assert Floki.find(fee_page, "#autolaunch-convert") != []
    assert Floki.text(Floki.find(fee_page, "h1")) =~ "REGENT Fees"

    socket = %Socket{
      endpoint: RegentsWeb.Endpoint,
      assigns: Map.merge(base_assigns, %{overview_loaded?: true, convert_loaded?: true})
    }

    {:noreply, switched} = RegentLive.handle_event("switch_tab", %{"tab" => "convert"}, socket)
    assert switched.assigns.active_tab == :convert
    assert switched.assigns.page_title == "Convert fees"
  end

  test "agents and developer guides advertise Earn and Trade independently" do
    for markdown <- [
          PublicDocuments.document("/autolaunch/agents").markdown,
          PublicDocuments.docs_markdown()
        ] do
      assert markdown =~ "### Trade\n"
      refute markdown =~ "### Earn\n"
    end

    Application.put_env(:regents, :earn, :on)
    Application.delete_env(:regents, :autolaunch_base_deployment)
    Application.delete_env(:regents, :autolaunch_robinhood_deployment)

    for markdown <- [
          PublicDocuments.document("/autolaunch/agents").markdown,
          PublicDocuments.docs_markdown()
        ] do
      assert markdown =~ "### Earn\n"
      refute markdown =~ "### Trade\n"
    end
  end

  defp directory(params) do
    {:ok, socket} = UpcomingLive.mount(params, %{}, %Socket{})
    {:noreply, socket} = UpcomingLive.handle_params(params, "/autolaunch/stocks", socket)
    parse(UpcomingLive.render(socket.assigns))
  end

  defp parse(rendered),
    do:
      rendered
      |> Phoenix.HTML.Safe.to_iodata()
      |> IO.iodata_to_binary()
      |> Floki.parse_fragment!()
end
