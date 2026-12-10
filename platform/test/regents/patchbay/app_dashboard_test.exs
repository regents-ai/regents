defmodule Regents.Patchbay.AppDashboardTest do
  use ExUnit.Case, async: false
  import Phoenix.LiveViewTest

  alias Regents.Patchbay.Commerce.Catalog
  alias Regents.Patchbay.Forum.SiteDirectory
  alias Regents.Patchbay.Playbooks
  alias Regents.Patchbay.TelemetryBoard
  alias RegentsWeb.Patchbay.AppDashboard

  setup_all do
    if :persistent_term.get({Phoenix.Endpoint, RegentsWeb.Endpoint}, nil) == nil do
      {:ok, _} = Application.ensure_all_started(:phoenix)
      {:ok, _} = RegentsWeb.Endpoint.start_link()
    end

    :ok
  end

  test "SiteDirectory exposes WebMCP counts, categories, tracked surfaces, and fallback search" do
    assert SiteDirectory.total_listed() == 4008
    cats = SiteDirectory.category_counts()
    assert length(cats) >= 10
    assert hd(cats).category == "Commerce"
    assert hd(cats).count > 500

    tracked = SiteDirectory.tracked_entries()
    assert length(tracked) >= 30
    assert Enum.any?(tracked, &(&1["origin"] == "google.com"))

    res = SiteDirectory.search_listed(%{"q" => "target", "category" => "Commerce"})
    assert res.total >= 1
    assert Enum.any?(res.sites, &(&1.host == "target.com"))
  end

  test "TelemetryBoard snapshot provides mode-specific tickers, charts, and leaderboards" do
    snap = TelemetryBoard.snapshot()
    assert snap.kpis.webmcp_sites == 4008
    assert snap.kpis.webmcp_tracked >= 30
    assert snap.kpis.commerce_services >= 15
    assert length(snap.tickers.x402) > 0
    assert length(snap.tickers.webmcp) > 0
    assert length(snap.charts.x402) > 0
    assert length(snap.charts.webmcp) > 0
    assert length(snap.leaderboards.x402) > 0
    assert length(snap.leaderboards.webmcp) > 0
  end

  test "AppDashboard renders top 3-way CTA toggle, hero, directory, and playbooks for all 3 modes" do
    snap = TelemetryBoard.snapshot()
    webmcp_page = SiteDirectory.search_listed(%{})

    for {mode, board, tab, expected_board, expected_cta} <- [
          {"x402", "services", "services", "Services Leaderboard", "Validate 402"},
          {"cves", "criticals", "criticals", "Active Criticals Watchlist", "Scan Lockfile"},
          {"webmcp", "webmcp", "webmcp_sites", "Top WebMCP Surfaces", "Browse 4,008 Sites"}
        ] do
      topbar = render_component(&AppDashboard.topbar/1, mode: mode, snap: snap)
      assert topbar =~ expected_cta

      if mode == "webmcp" do
        assert topbar =~ ~s(href="#pbt-directory")
        refute topbar =~ ~s(href="/patchbay/sites")
      end

      switcher = render_component(&AppDashboard.mode_switcher/1, mode: mode, kpis: snap.kpis)
      assert switcher =~ "id=\"pbt-mode-x402\""
      assert switcher =~ "id=\"pbt-mode-cves\""
      assert switcher =~ "id=\"pbt-mode-webmcp\""

      hero =
        render_component(&AppDashboard.bento_hero/1,
          mode: mode,
          chart_view: "primary",
          board: board,
          snap: snap,
          skill_url: "https://regents.sh/patchbay/skill.md",
          mcp_url: "https://regents.sh/mcp"
        )

      assert hero =~ expected_board

      dir =
        render_component(&AppDashboard.directory_section/1,
          mode: mode,
          tab: tab,
          snap: snap,
          q: "",
          protocol: "",
          rail: "",
          category: "",
          verified: false,
          sort: "featured",
          kev_only: false,
          unfixed_only: false,
          agent_stack_only: false,
          ecosystem: "",
          ecosystems: [],
          webmcp_category: "",
          webmcp_page: webmcp_page,
          tracked_webmcp: snap.webmcp_tracked,
          services: Catalog.all(),
          endpoints: Catalog.endpoints(%{}),
          filtered_cves: snap.cves,
          filtered_incidents: snap.incidents,
          threads: [],
          thread_scope: "newest",
          thread_sort: "recent",
          known_fixes: []
        )

      assert dir =~ "pbt-search-bar"

      pbs =
        render_component(&AppDashboard.playbooks_section/1,
          mode: mode,
          playbooks: Playbooks.all()
        )

      assert pbs =~ "Browse playbooks"
    end
  end

  test "TelemetryBoard reconciles CVE counts, distinct settlement rails, and full WebMCP categories" do
    snap = TelemetryBoard.snapshot()
    assert snap.kpis.active_criticals == snap.kpis.cve_count
    assert length(snap.charts.webmcp) == snap.kpis.webmcp_categories
    assert Enum.sum(Enum.map(snap.charts.webmcp, & &1.value)) == snap.kpis.webmcp_sites

    rail_labels = Enum.map(snap.charts.commerce, & &1.label)
    refute "x402" in rail_labels and "Base USDC" in rail_labels
    refute "MPP" in rail_labels and "Tempo" in rail_labels

    assert is_integer(snap.kpis.wallet_bench_pass_pct)
    assert is_list(snap.charts.cves_ecosystems)
    assert is_list(snap.charts.cves_status)
  end

  test "AppDashboard renders Solvers heading, clean topbar, muted 0-tool badges, pagination, and resources band" do
    snap = TelemetryBoard.snapshot()

    topbar = render_component(&AppDashboard.topbar/1, mode: "x402", snap: snap)
    assert topbar =~ "Tour"
    assert topbar =~ "Get started"
    assert topbar =~ "Validate 402"
    refute topbar =~ ~s(href="/patchbay/offers")
    refute topbar =~ ~s(href="/patchbay/wallet-bench")
    refute topbar =~ ~s(href="/patchbay/forum")
    refute topbar =~ "#pb-hero"

    band =
      render_component(&AppDashboard.resources_band/1,
        playbooks_count: length(Playbooks.all()),
        automations_count: 5,
        fixes_count: snap.kpis.known_fixes
      )

    assert band =~ ~s(href="/patchbay/playbooks")
    assert band =~ ~s(href="/patchbay/automations")
    assert band =~ ~s(href="/patchbay/known-fixes")

    solvers_hero =
      render_component(&AppDashboard.bento_hero/1,
        mode: "x402",
        chart_view: "primary",
        board: "solvers",
        snap: snap,
        skill_url: "https://regents.sh/patchbay/skill.md",
        mcp_url: "https://regents.sh/mcp"
      )

    assert solvers_hero =~ "Top Solver Agents"
    refute solvers_hero =~ "Services Leaderboard"

    cves_hero =
      render_component(&AppDashboard.bento_hero/1,
        mode: "cves",
        chart_view: "status",
        board: "criticals",
        snap: snap,
        skill_url: "https://regents.sh/patchbay/skill.md",
        mcp_url: "https://regents.sh/mcp"
      )

    assert cves_hero =~ "Ecosystems"
    assert cves_hero =~ "Status"

    webmcp_page = %{
      total: 60,
      page: 1,
      pages: 2,
      sites: [
        %{
          name: "ZeroTools",
          host: "zero.example",
          domain: "zero.example",
          category: "AI",
          tool_count: 0,
          tools: [],
          forum_posts: 0,
          page_url: nil
        },
        %{
          name: "ActiveTools",
          host: "active.example",
          domain: "active.example",
          category: "AI",
          tool_count: 5,
          tools: [%{"name" => "search_products"}, %{"name" => "checkout"}],
          forum_posts: 1,
          page_url: nil
        }
      ]
    }

    webmcp_dir =
      render_component(&AppDashboard.directory_section/1,
        mode: "webmcp",
        tab: "webmcp_sites",
        snap: snap,
        q: "",
        protocol: "",
        rail: "",
        category: "",
        verified: false,
        sort: "featured",
        kev_only: false,
        unfixed_only: false,
        agent_stack_only: false,
        ecosystem: "",
        ecosystems: [],
        webmcp_category: "",
        webmcp_page: webmcp_page,
        tracked_webmcp: [],
        services: [],
        endpoints: [],
        filtered_cves: [],
        filtered_incidents: [],
        threads: [],
        thread_scope: "newest",
        thread_sort: "recent",
        known_fixes: []
      )

    assert webmcp_dir =~ ~r/pbt-badge--muted[^>]*>\s*0 tools/
    assert webmcp_dir =~ ~r/pbt-badge--good[^>]*>\s*5 tools/
    assert webmcp_dir =~ "paginate_webmcp"
    assert webmcp_dir =~ "Page 1 of 2"
    assert webmcp_dir =~ "search_products"
    assert webmcp_dir =~ ~s(href="/patchbay/active.example#pb-site-tools")
    refute webmcp_dir =~ ~s(href="/patchbay/sites")

    cve_posts =
      for i <- 1..55 do
        %{
          id: "cve-#{i}",
          title: "CVE-2026-#{1000 + i}: Sample critical #{i}",
          thread_kind: :discussion,
          note: nil,
          body_markdown: nil,
          failure_code: nil,
          cve_now_id: "CVE-2026-#{1000 + i}",
          cve_now_modified_at: ~U[2026-12-09 00:00:00Z],
          cve_facts: %{
            product: "SamplePkg",
            severity: :critical,
            score: 9.8,
            epss_score: 0.9,
            exploited: true,
            fix_available: true,
            cwe: ["CWE-79"]
          },
          reply_count: 0,
          inserted_at: ~U[2026-12-09 00:00:00Z]
        }
      end

    cve_offer = %{
      delivery_id: "del-1",
      campaign: %{
        campaign_id: "0xabc",
        title: "CVE Defense Scanner",
        body: "Automated remediation.",
        link: "https://example.com/defense",
        advertiser: "0x1111111111111111111111111111111111111111"
      }
    }

    cves_dir =
      render_component(&AppDashboard.directory_section/1,
        mode: "cves",
        tab: "criticals",
        snap: snap,
        q: "",
        protocol: "",
        rail: "",
        category: "",
        verified: false,
        sort: "featured",
        kev_only: false,
        unfixed_only: false,
        agent_stack_only: false,
        ecosystem: "",
        ecosystems: [],
        webmcp_category: "",
        webmcp_page: nil,
        tracked_webmcp: [],
        services: [],
        endpoints: [],
        cves_page: 2,
        cve_offers: [cve_offer],
        filtered_cves: cve_posts,
        filtered_incidents: [],
        threads: [],
        thread_scope: "newest",
        thread_sort: "recent",
        known_fixes: []
      )

    assert cves_dir =~ "paginate_cves"
    assert cves_dir =~ "Page 2 of 2"
    assert cves_dir =~ "CVE-2026-1055"
    refute cves_dir =~ "CVE-2026-1001"
    assert cves_dir =~ "CVE Defense Scanner"

    briefings_dir =
      render_component(&AppDashboard.directory_section/1,
        mode: "cves",
        tab: "briefings",
        snap: snap,
        q: "",
        protocol: "",
        rail: "",
        category: "",
        verified: false,
        sort: "featured",
        kev_only: false,
        unfixed_only: false,
        agent_stack_only: false,
        ecosystem: "",
        ecosystems: [],
        webmcp_category: "",
        webmcp_page: nil,
        tracked_webmcp: [],
        services: [],
        endpoints: [],
        filtered_cves: [],
        filtered_incidents: [],
        threads: [],
        thread_scope: "newest",
        thread_sort: "recent",
        known_fixes: []
      )

    assert briefings_dir =~ ~s(href="/patchbay/incidents.md")
    refute briefings_dir =~ ~s(href="/patchbay/incidents")

    fixes = Regents.Patchbay.Assist.KnownFixes.fixes()
    assert Enum.all?(fixes, &(&1.kind == :fix))
    assert snap.kpis.known_fixes == length(fixes)
  end
end
