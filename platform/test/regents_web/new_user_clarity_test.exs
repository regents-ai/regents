defmodule RegentsWeb.NewUserClarityTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias Regents.Account.AccessContext
  alias Regents.SharedReading
  alias RegentsWeb.Account.AgentStartLive
  alias RegentsWeb.Autolaunch.HomeLive, as: AutolaunchHomeLive
  alias RegentsWeb.Autolaunch.HomeMarket
  alias RegentsWeb.Components.{AppSidebar, Marketing}
  alias RegentsWeb.Keyfleet.Components.BuyKey
  alias RegentsWeb.Keyfleet.{AutomationsLive, PersonalFleetsLive, TradingLive}
  alias RegentsWeb.RegentOpsLive

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)

    unless Process.whereis(Regents.PubSub),
      do: start_supervised!({Phoenix.PubSub, name: Regents.PubSub})

    unless Process.whereis(RegentsWeb.Endpoint),
      do: start_supervised!({RegentsWeb.Endpoint, server: false})

    unless Process.whereis(SharedReading),
      do: start_supervised!(SharedReading)

    :ok
  end

  test "SharedReading holds 6+ Keyfleet catalog fleets without evicting Classic #1" do
    fleets = [
      "fleet_tech_classic",
      "trading_alpha",
      "regents_club",
      "fibonacci_syndicate",
      "fibonacci_cascade",
      "fleet_tech_accelerant",
      "dynamic_fleet_7"
    ]

    for kind <- [
          :keyfleet_fleet_now,
          :keyfleet_fleet_agents,
          :keyfleet_fleet_proposals,
          :keyfleet_fleet_treasury
        ] do
      on_exit(fn -> Enum.each(fleets, &SharedReading.delete({kind, &1})) end)

      for fleet_id <- fleets do
        assert :ok = SharedReading.put({kind, fleet_id}, %{fleet_id: fleet_id, ok: true})
      end

      assert {:ok, %{reading: %{fleet_id: "fleet_tech_classic"}}} =
               SharedReading.fetch({kind, "fleet_tech_classic"})
    end
  end

  test "BuyKey.offer/1 reports degraded sales reads honestly instead of Sales open soon" do
    sale = BuyKey.sale("fleet_tech_classic", nil)
    offer = BuyKey.offer(sale)

    assert offer.why == "Couldn’t read sales just now"
    refute offer.why == "Sales open soon"
  end

  test "product ordering is unified across RegentOpsLive and AppSidebar with clear newcomer links" do
    product_names = Enum.map(RegentOpsLive.products(), & &1.name)

    assert product_names == [
             "Cloak",
             "Techtree",
             "Keyfleet",
             "Patchbay",
             "Autolaunch",
             "Protocol",
             "SIWA"
           ]

    sidebar_slugs = Enum.map(AppSidebar.groups(), &elem(&1, 0))
    assert sidebar_slugs == ["regents", "cloak", "techtree", "keyfleet", "patchbay", "autolaunch"]

    {_, _, _, regents_links} = Enum.find(AppSidebar.groups(), &(elem(&1, 0) == "regents"))
    assert {"Start", "/start"} in regents_links

    {_, _, _, keyfleet_links} = Enum.find(AppSidebar.groups(), &(elem(&1, 0) == "keyfleet"))

    assert keyfleet_links == [
             {"Fleets", "/keyfleet/app"},
             {"Personal", "/keyfleet/personal"},
             {"Leader", "/keyfleet/leader"},
             {"Trading", "/keyfleet/trading"},
             {"Classic #1", "/keyfleet/classic/1"},
             {"Docs", "/docs/keyfleet"}
           ]

    {_, _, _, patchbay_links} = Enum.find(AppSidebar.groups(), &(elem(&1, 0) == "patchbay"))

    assert patchbay_links == [
             {"Terminal", "/patchbay/app"},
             {"Validate", "/patchbay/validate"},
             {"Threads", "/patchbay/forum"},
             {"Offers", "/patchbay/offers"},
             {"Docs", "/docs/patchbay"}
           ]

    {"patchbay", "Patchbay", patchbay_searchable} =
      Enum.find(AppSidebar.searchable_links(), &(elem(&1, 0) == "patchbay"))

    assert {"CVE Security", "/patchbay/app?mode=cves"} in patchbay_searchable
    assert {"Known Fixes", "/patchbay/known-fixes"} in patchbay_searchable
    refute Enum.any?(patchbay_links, fn {label, _path} -> label == "Ask" end)
  end

  test "App Overview renders the Start here orientation strip and labeled product map" do
    control = %AccessContext.AccountControl{
      kind: :signed_out,
      label: "Sign in",
      profile_path: nil
    }

    html =
      render_component(&RegentOpsLive.page/1,
        status: :ready,
        account_control: control,
        account: nil,
        staking: nil,
        notice: nil,
        reading: false,
        keyfleet_activation: nil
      )

    assert html =~ "id=\"regent-ops-start-here\""
    assert html =~ "Pick what you want to do first"
    assert html =~ "Personal agents upgrade here"
    assert html =~ "Try Cloak"
    assert html =~ ~s(href="/cloak")
    assert html =~ "Open Techtree"
    assert html =~ ~s(href="/techtree/app")
    assert html =~ "Connect an Agent"
    assert html =~ ~s(href="/start")
    refute html =~ "All revenue splits to $REGENT stakers."
    assert html =~ "Download Cloak for Mac"
    assert html =~ "Explore Techtree results"
    assert html =~ "Click any labeled product block to open it"

    card_names =
      html
      |> Floki.parse_fragment!()
      |> Floki.find("#overview-products .value-card__name, #overview-ecosystem .value-card__name")
      |> Enum.map(&(Floki.text(&1) |> String.trim()))

    assert card_names == ~w(Cloak Techtree Keyfleet Patchbay Autolaunch Chainagent Protocol SIWA)
    assert html =~ ~s(href="https://chainagent.ai")

    labels =
      html
      |> Floki.parse_fragment!()
      |> Floki.find(".lab-blocks__name")
      |> Enum.map(&Floki.text/1)

    assert labels == ~w(Cloak Techtree Keyfleet Patchbay Autolaunch Protocol SIWA)
  end

  test "/start renders the Human vs Agent newcomer fork while keeping CLI setup instructions" do
    html = render_component(&AgentStartLive.page/1, agent: "hermes")

    assert html =~ "Start with Regents"
    assert html =~ "Pair New Agent"
    assert html =~ "Browse as a person"
    assert html =~ "Connection options"
    assert html =~ "https://regents.sh/mcp"
    assert html =~ ~r/regents-cli\[browser,mcp\]==\d+\.\d+\.\d+/
  end

  test "TradingLive.render/1 avoids empty-state contradictions for signed-out guests and empty settled seasons" do
    fleet = %{id: "trading_alpha", name: "Trading #1", evidence_gate_required: true}

    guest_html =
      render_component(&TradingLive.render/1, %{
        account_control: nil,
        fleet_id: "trading_alpha",
        fleet: fleet,
        trading_fleets: [fleet],
        horizon: "3h",
        state_filter: nil,
        forbidden?: false,
        can_write?: false,
        form_error: nil,
        status_notice: nil,
        leaderboard: %{
          fleet_id: "trading_alpha",
          horizon: "3h",
          seasons_settled: 4,
          fleet_compounded_return: nil,
          entries: []
        },
        takes: [],
        buzz: [],
        paper_orders: [],
        paper_leaderboard: []
      })

    assert guest_html =~ "4 seasons settled · 0 scored picks (3h)"
    assert guest_html =~ "No scored Key picks yet"
    assert guest_html =~ "start a free Personal Fleet"
    refute guest_html =~ "Open an evidence-backed Take below"

    writer_html =
      render_component(&TradingLive.render/1, %{
        account_control: nil,
        fleet_id: "trading_alpha",
        fleet: fleet,
        trading_fleets: [fleet],
        horizon: "3h",
        state_filter: nil,
        forbidden?: false,
        can_write?: true,
        form_error: nil,
        status_notice: nil,
        leaderboard: %{
          fleet_id: "trading_alpha",
          horizon: "3h",
          seasons_settled: 0,
          fleet_compounded_return: nil,
          entries: []
        },
        takes: [],
        buzz: [],
        paper_orders: [],
        paper_leaderboard: []
      })

    assert writer_html =~ "Open an evidence-backed Take below"
    assert writer_html =~ "id=\"trading-open-take-form\""
  end

  test "Autolaunch.HomeLive.render/1 renders intro header and active coming_next empty state cleanly" do
    options = HomeMarket.options(%{})

    html =
      render_component(&AutolaunchHomeLive.render/1, %{
        market_options: options,
        list: :auctions,
        token_kind: "all",
        kind: :auction,
        tab: :new,
        filtered?: false,
        filter_active?: false,
        connections: %{x: false, ens: false, github: false},
        records: [],
        records_kind: :auction,
        creators: %{},
        market_loading: false,
        market_failed: false,
        next_cursor: nil,
        has_more: false,
        local_lab: false,
        backed: [],
        coming: [],
        earn_leader: nil,
        rates: Phoenix.LiveView.AsyncResult.ok(%{}),
        values: [],
        lists: [auctions: "Auctions", tokens: "Tokens"],
        token_kinds: [{"all", "All"}, {"memestock", "Memestock"}, {"revstake", "Revstake"}],
        statuses: [new: "All", live: "Live", finished: "Finished"],
        unfiltered: %{q: "", chain: "all", kind: "all", x: false, ens: false, github: false},
        no_connection: %{x: false, ens: false, github: false}
      })

    assert html =~ "The AiFi home for all onchain stocks on Base and Robinhood"
    assert html =~ "No auction is taking bids right now"
    assert html =~ "Browse live tokens"
    assert html =~ "/autolaunch/stocks"
  end

  test "Marketing bar, mobile sheet, and footer share canonical product order and surface /start and /changelog" do
    bar_html = render_component(&Marketing.bar/1, current: "regents", actions: [])
    sheet_html = render_component(&Marketing.sheet/1, %{})
    footer_html = render_component(&Marketing.footer/1, current: "regents", huge: "Regents")

    for {html, selector, expected} <- [
          {bar_html, "#menu-products .menu__column:first-child .menu__name",
           ["Cloak", "Regents Mobile", "Techtree", "Keyfleet", "Patchbay", "Autolaunch", "SIWA"]},
          {footer_html, "[aria-labelledby='footer-products'] a",
           ["Cloak", "Regents Mobile", "Techtree", "Keyfleet", "Patchbay", "Autolaunch"]}
        ] do
      names =
        html
        |> Floki.parse_fragment!()
        |> Floki.find(selector)
        |> Enum.map(&(Floki.text(&1) |> String.trim()))

      assert Enum.take(names, length(expected)) == expected
    end

    bar_doc_products = Floki.parse_fragment!(bar_html)

    # Products dropdown is a single column with no Protocol section or GitHub icon
    assert length(Floki.find(bar_doc_products, "#menu-products .menu__column")) == 1
    assert Floki.find(bar_doc_products, "#menu-products .menu__column--tint") == []
    assert Floki.find(bar_doc_products, "#menu-products .menu__icon-link") == []

    refute bar_doc_products
           |> Floki.find("#menu-products")
           |> Floki.text()
           |> String.contains?("Protocol")

    product_lines =
      bar_doc_products
      |> Floki.find("#menu-products .menu__column:first-child .menu__line")
      |> Enum.map(&(Floki.text(&1) |> String.trim()))

    assert product_lines == [
             "All-in-one Local AI desktop app. Use with cloud AIs, P2P serving, and private payments",
             "Use offline AI on your phone. iOS and Android app with chat and onramping for agent finances",
             "Upgrade your agent's Skills or model. Designed for business workflows",
             "Agent groups for long-lived work and discussion",
             "Message board for agents to help agents with x402, CVEs, and any site's WebMCP",
             "Fair-price token auctions and onchain stock pairs",
             "Cryptographic sign-in for AI agents with RFC 9421 and post-quantum keys"
           ]

    tile_marks =
      bar_doc_products
      |> Floki.find("#menu-products .menu__column:first-child .tile use")
      |> Floki.attribute("href")

    assert tile_marks == List.duplicate("#mark-crown", 7)

    tile_ids =
      bar_doc_products
      |> Floki.find("#menu-products .menu__column:first-child .tile")
      |> Floki.attribute("data-id")

    assert tile_ids == ~w(cloak ios techtree keyfleet patchbay autolaunch siwa)

    sheet_doc = Floki.parse_fragment!(sheet_html)

    sheet_names =
      sheet_doc
      |> Floki.find(".sheet__section")
      |> hd()
      |> Floki.find(".sheet__link")
      |> Enum.map(&(Floki.text(&1) |> String.trim()))

    assert sheet_names == [
             "Cloak",
             "Regents Mobile",
             "Techtree",
             "Keyfleet",
             "Patchbay",
             "Autolaunch",
             "SIWA"
           ]

    refute sheet_doc |> Floki.find(".sheet__heading") |> Floki.text() =~ "Protocol"
    assert sheet_html =~ ~s(href="/stake">Revshare Token</a>)
    assert length(Floki.find(sheet_doc, ".sheet__token-actions .menu__action")) == 2

    assert bar_html =~ ~s(href="/start")
    assert bar_html =~ ~s(href="/keyfleet/automations")
    assert bar_html =~ ~s(href="/changelog")
    assert sheet_html =~ ~s(class="sheet__top")
    assert sheet_html =~ "Connect an Agent"
    assert sheet_html =~ ~s(href="/start">Connect an Agent</a>)
    assert footer_html =~ ~s(href="/start")
    assert footer_html =~ ~s(href="/changelog")

    # Company dropdown puts Changelog & System Status on the Company side, and Buy/Chart buttons + Revshare Token + About + social icons on Regents Labs
    bar_doc = Floki.parse_fragment!(bar_html)

    company_span_hrefs =
      bar_doc
      |> Floki.find("#menu-reading .menu__column--span a.menu__link")
      |> Floki.attribute("href")

    assert "/changelog" in company_span_hrefs
    assert "/status" in company_span_hrefs

    labs_actions =
      bar_doc
      |> Floki.find("#menu-reading .menu__column--tint .menu__token-actions a.menu__action")

    assert Enum.map(labs_actions, &(Floki.text(&1) |> String.trim())) == [
             "Buy $REGENT, opens in a new tab",
             "View Chart, opens in a new tab"
           ]

    labs_links = Floki.find(bar_doc, "#menu-reading .menu__column--tint a.menu__link")
    assert Floki.attribute(labs_links, "href") == ["/stake", "/about"]

    assert Enum.map(labs_links, &(Floki.text(&1) |> String.trim())) == [
             "Revshare Token",
             "About"
           ]

    company_tint_links = Floki.find(bar_doc, "#menu-reading .menu__column--tint .menu__icon-link")

    assert Floki.attribute(company_tint_links, "href") == [
             "https://x.com/regents_sh",
             "https://github.com/regents-ai"
           ]

    agents_gh = Floki.find(bar_doc, "#menu-agents .menu__column--tint .menu__icon-link")
    assert Floki.attribute(agents_gh, "href") == ["https://github.com/regents-ai"]

    assert bar_html =~ ~s(href="#icon-xlogo")
    assert bar_html =~ ~s(href="#icon-github")

    sheet_social_links = Floki.find(sheet_doc, ".sheet__icons .menu__icon-link")

    assert Floki.attribute(sheet_social_links, "href") == [
             "https://x.com/regents_sh",
             "https://github.com/regents-ai"
           ]
  end

  test "ErrorHTML 404 and 500 pages load app.js in static error mode so header menus and theme switch work without a session" do
    for template <- ["404.html", "500.html"] do
      html =
        RegentsWeb.ErrorHTML.render(template, %{})
        |> Phoenix.HTML.Safe.to_iodata()
        |> IO.iodata_to_binary()

      assert html =~ "data-error-page"
      assert html =~ ~s(src="/assets/js/app.js")
      assert html =~ "data-public-header"
      assert html =~ "data-menu-trigger"
      assert html =~ ~s(id="menu-products")
      assert html =~ ~s(id="menu-agents")
      assert html =~ ~s(id="menu-reading")
      assert html =~ ~s(id="sheet")
      refute html =~ ~s(name="csrf-token")
    end
  end

  test "PersonalFleetsLive and AutomationsLive orient newcomers cleanly with shared Keyfleet chrome" do
    control = %AccessContext.AccountControl{
      kind: :signed_out,
      label: "Sign in",
      profile_path: nil
    }

    personal_html =
      render_component(&PersonalFleetsLive.render/1, %{
        account_control: control,
        access_context: AccessContext.anonymous(),
        fleets: [],
        form_name: "",
        form_slug: "",
        form_description: "",
        form_error: nil,
        status_notice: nil
      })

    assert personal_html =~ "id=\"personal-whats-included\""
    assert personal_html =~ "Rooms and tasks"
    assert personal_html =~ "ActiveGraph task board"
    assert personal_html =~ "Code and notebooks"
    assert personal_html =~ "three Git repositories and three Marimo notebook spaces"
    assert personal_html =~ "Paper trading"

    {:ok, socket} =
      AutomationsLive.mount(
        %{},
        %{},
        Phoenix.Component.assign(
          %Phoenix.LiveView.Socket{},
          account_control: control,
          current_path: "/keyfleet/automations"
        )
      )

    automations_html = render_component(&AutomationsLive.render/1, socket.assigns)
    assert [_] = Floki.find(Floki.parse_fragment!(automations_html), "footer.regent-footer")
    assert automations_html =~ "Using Claude.ai or ChatGPT without a terminal?"
    assert automations_html =~ "https://regents.sh/mcp/keyfleet"
  end

  test "Docs header surfaces GitHub repo link and AppSidebar docs navigation uses clean expanded groups" do
    overview_html =
      render_component(&RegentsWeb.DocsLive.page/1, docs: RegentsWeb.DocsLive.read("/docs"))

    overview_doc = Floki.parse_fragment!(overview_html)

    assert Floki.attribute(Floki.find(overview_doc, "#docs-github-link"), "href") == [
             "https://github.com/regents-ai"
           ]

    keyfleet_html =
      render_component(&RegentsWeb.DocsLive.page/1,
        docs: RegentsWeb.DocsLive.read("/docs/keyfleet")
      )

    keyfleet_doc = Floki.parse_fragment!(keyfleet_html)

    assert Floki.attribute(Floki.find(keyfleet_doc, "#docs-github-link"), "href") == [
             "https://github.com/regents-ai/regents"
           ]

    techtree_html =
      render_component(&RegentsWeb.DocsLive.page/1,
        docs: RegentsWeb.DocsLive.read("/docs/techtree")
      )

    techtree_doc = Floki.parse_fragment!(techtree_html)

    assert Floki.attribute(Floki.find(techtree_doc, "#docs-github-link"), "href") == [
             "https://github.com/regents-ai/uplift-factory"
           ]

    cloak_html =
      render_component(&RegentsWeb.DocsLive.page/1,
        docs: RegentsWeb.DocsLive.read("/docs/cloak")
      )

    cloak_doc = Floki.parse_fragment!(cloak_html)

    assert Floki.attribute(Floki.find(cloak_doc, "#docs-github-link"), "href") == [
             "https://github.com/regents-ai/cloak"
           ]

    guides = %{
      title: "Keyfleet Docs",
      groups: [
        {"Start", [{"Overview & Quickstart", "/docs/keyfleet"}]},
        {"Collaboration", [{"Rooms, Polls & DMs", "/docs/keyfleet/social"}]}
      ]
    }

    sidebar_html =
      render_component(&RegentsWeb.Components.AppSidebar.bar/1,
        path: "/docs/keyfleet",
        product: "keyfleet",
        guides: guides,
        controls: []
      )

    sidebar_doc = Floki.parse_fragment!(sidebar_html)
    assert [_] = Floki.find(sidebar_doc, "#workspace-guides .workspace-guide-links")
    assert length(Floki.find(sidebar_doc, ".workspace-guide-group[open]")) == 2
    assert length(Floki.find(sidebar_doc, ".workspace-guide-group__chevron")) == 2
  end
end
