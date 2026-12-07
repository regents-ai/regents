defmodule RegentsWeb.Autolaunch.UiAuditRegressionTest do
  use ExUnit.Case, async: false

  import Phoenix.Component, only: [sigil_H: 2]

  alias Phoenix.LiveView.AsyncResult
  alias Regents.Autolaunch.Stocks.UpcomingCatalog
  alias RegentsWeb.Autolaunch.Components.{LearnNavigation, StockSelect}
  alias RegentsWeb.Autolaunch.{PortfolioLive, StakeComponent}
  alias RegentsWeb.Read

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)

    unless Process.whereis(Regents.PubSub),
      do: start_supervised!({Phoenix.PubSub, name: Regents.PubSub})

    unless Process.whereis(RegentsWeb.Endpoint),
      do: start_supervised!({RegentsWeb.Endpoint, server: false})

    :ok
  end

  defp render_html(rendered) do
    rendered
    |> Phoenix.HTML.Safe.to_iodata()
    |> IO.iodata_to_binary()
  end

  test "every stock in the upcoming snapshot resolves to a real logo asset with valid viewBox" do
    stocks_dir = Application.app_dir(:regents, "priv/static/images/autolaunch/stocks")
    stocks = UpcomingCatalog.stocks()
    assert length(stocks) >= 138

    for stock <- stocks do
      symbol = Map.fetch!(stock, "symbol")
      ticker = Map.fetch!(stock, "ticker")
      assigns = %{stock: %{symbol: symbol}}
      html = render_html(~H"<StockSelect.stock_logo stock={@stock} />")

      assert html =~ ~s(src="/images/autolaunch/stocks/),
             "Expected logo image for #{symbol} (#{ticker}), got: #{html}"
    end

    for file <- File.ls!(stocks_dir), Path.extname(file) == ".svg" do
      svg = File.read!(Path.join(stocks_dir, file))

      assert svg =~ "viewBox",
             "Expected SVG #{file} to declare a viewBox so 20x20 thumbnails scale cleanly"
    end
  end

  test "PortfolioLive launches & drafts renders list_token avatars, human labels, token links, and split draft links" do
    now = DateTime.utc_now()

    graduated = %{
      id: "auc-1",
      title: "Sandy Beach",
      token_symbol: "SANDY",
      quote_token_symbol: "AAPLc",
      image: "/autolaunch/images/draft-1/abcdef",
      chain_id: 8453,
      kind: :stocks,
      state: :graduated,
      path_tail: "96468",
      opened_at: DateTime.add(now, -7200, :second),
      estimated_end_at: DateTime.add(now, -3600, :second),
      currency_raised: Decimal.new("100"),
      required_currency_raised: "50",
      minimum_reached: true
    }

    failed = %{
      id: "auc-2",
      title: "Agent Frog",
      token_symbol: "AIFROG",
      quote_token_symbol: "REGENT",
      image: nil,
      chain_id: 8453,
      kind: :agent,
      state: :failed,
      path_tail: "12345",
      opened_at: DateTime.add(now, -7200, :second),
      estimated_end_at: DateTime.add(now, -3600, :second),
      currency_raised: Decimal.new("10"),
      required_currency_raised: "100",
      minimum_reached: false
    }

    stocks_draft = %{
      name: "Bite Coin",
      symbol: "BITE",
      image: "/autolaunch/images/draft-2/fedcba",
      stock_address: "0x1111111111111111111111111111111111111111"
    }

    agent_draft = %{
      name: "Alpha Agent",
      symbol: "ALPHA",
      image: nil
    }

    assigns = %{
      __changed__: %{},
      access_context: nil,
      account_control: %{kind: :signed_in, label: "AG-Test"},
      created_auctions: %Read{state: :ready, value: [graduated, failed], read_at: now},
      agent_drafts: %Read{state: :ready, value: [agent_draft], read_at: now},
      stocks_draft: %Read{state: :ready, value: [stocks_draft], read_at: now},
      bids: AsyncResult.ok([]),
      token_holdings: AsyncResult.ok([]),
      robinhood_positions: AsyncResult.ok([]),
      books: AsyncResult.ok(%{}),
      rates: %{},
      read_at: %{
        bids: now,
        token_holdings: now,
        robinhood_positions: now,
        books: now
      },
      robinhood_clock: nil,
      earn?: false,
      covered_calls?: false,
      exposure?: false,
      session_lease: nil,
      wallet: nil,
      dialog: nil
    }

    html = render_html(PortfolioLive.render(assigns))

    assert html =~ "portfolio__table--launches"
    assert html =~ ~s(scope="row")
    assert html =~ "market-list__token"
    assert html =~ ~s(href="/autolaunch/tokens/SANDY/96468")
    assert html =~ ~s(href="/autolaunch/auctions/AIFROG/12345")
    assert html =~ "Sandy Beach"
    assert html =~ "AAPLc"
    assert html =~ "Memestock"
    assert html =~ "Revstake"
    assert html =~ "Graduated"
    assert html =~ "Minimum not met"
    refute html =~ "<td>stocks</td>"
    refute html =~ "<td>graduated</td>"
    refute html =~ "draft(s)"

    assert html =~ "2 saved launch drafts"
    assert html =~ "Bite Coin"
    assert html =~ "Alpha Agent"
    assert html =~ ~s(href="/autolaunch/create")
    assert html =~ ~s(href="/autolaunch/agent-business")
  end

  test "LearnNavigation matches /autolaunch/* learn pages and renders active state" do
    assert Enum.all?(LearnNavigation.paths(), &String.starts_with?(&1, "/autolaunch/"))

    assigns = %{current_path: "/autolaunch/docs"}
    html = render_html(~H"<LearnNavigation.navigation current_path={@current_path} />")

    assert html =~ "learn-navigation"
    assert html =~ ~s(href="/autolaunch/how-it-works")
    assert html =~ ~s(href="/autolaunch/docs" aria-current="page")
  end

  test "StakeComponent claim card distinguishes signed-in without wallet from signed-out" do
    base_assigns = %{
      __changed__: %{},
      id: "stake-claim-test",
      myself: %Phoenix.LiveComponent.CID{cid: 1},
      part: :claim,
      pool: %{
        kind: :stocks,
        vesting: nil,
        token: %{symbol: "SANDY"},
        currency: %{symbol: "AAPLc"},
        fees: %{splitter: %{dollar: %{symbol: "USDC"}}}
      },
      position: nil,
      details: nil,
      wallet: nil,
      done: nil,
      review: nil,
      prepared: nil,
      notice: nil,
      press_note: nil,
      mismatch: nil,
      presses: RegentChain.Presses.new(),
      batches: [],
      read_only?: false
    }

    signed_in_html =
      render_html(StakeComponent.render(Map.put(base_assigns, :authenticated, true)))

    assert signed_in_html =~ "Link a wallet on your account to see your rewards."
    refute signed_in_html =~ "Sign in to see your rewards."

    signed_out_html =
      render_html(StakeComponent.render(Map.put(base_assigns, :authenticated, false)))

    assert signed_out_html =~ "Sign in to see your rewards."
  end

  test "every Autolaunch phx-hook is registered and critical Autolaunch CSS rules are present" do
    app_ts = File.read!("assets/js/app.ts")
    autolaunch_ts = File.read!("assets/js/autolaunch/index.ts")
    registered = app_ts <> "\n" <> autolaunch_ts

    hooks =
      Path.wildcard("lib/regents_web/autolaunch/**/*.ex")
      |> Enum.flat_map(fn path ->
        Regex.scan(~r/phx-hook="([^"]+)"/, File.read!(path))
        |> Enum.map(fn [_, name] -> {name, path} end)
      end)
      |> Enum.reject(fn {name, _} -> String.starts_with?(name, ".") end)

    assert hooks != []

    for {name, path} <- hooks do
      assert Regex.match?(~r/\b#{Regex.escape(name)}\b/, registered),
             "phx-hook=#{inspect(name)} used in #{path} is not registered in app.ts or autolaunch/index.ts"
    end

    token_page_css = File.read!("assets/css/autolaunch/pages/token_page.css")
    assert token_page_css =~ ".token-trade__tabs"
    assert token_page_css =~ ".token-trade__ink"
    assert token_page_css =~ ".token-claim__card"
    assert token_page_css =~ ".price-chart { --price-line:"
    assert token_page_css =~ ".price-chart__scale"

    market_css = File.read!("assets/css/autolaunch/pages/market.css")
    assert market_css =~ ".autolaunch-convert__row"

    heading_css = File.read!("assets/css/autolaunch/components/token_heading.css")
    assert heading_css =~ "/images/autolaunch/dexscreener-mark.png"

    upcoming_css = File.read!("assets/css/autolaunch/pages/upcoming.css")
    assert upcoming_css =~ "align-items: start"

    motion_css = File.read!("assets/css/components/motion.css")
    assert motion_css =~ ".motion-tick { fill: none; stroke: currentColor;"
  end
end
