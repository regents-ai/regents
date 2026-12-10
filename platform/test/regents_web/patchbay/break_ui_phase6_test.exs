defmodule RegentsWeb.Patchbay.BreakUIPhase6Test do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest

  alias RegentsWeb.Patchbay.AppDashboard
  alias RegentsWeb.Patchbay.Format
  alias RegentsWeb.Patchbay.Forum.BoardHTML
  alias RegentsWeb.Patchbay.OffersLive.Words
  alias RegentsWeb.Patchbay.ValidateCryptoTab

  test "AppDashboard.satisfaction_badge/1 marks UNSATISFIED critical rather than good" do
    assert AppDashboard.satisfaction_badge("UNSATISFIED") == "pbt-badge--critical"
    assert AppDashboard.satisfaction_badge("unsatisfied") == "pbt-badge--critical"
    assert AppDashboard.satisfaction_badge("dissatisfied") == "pbt-badge--critical"
    assert AppDashboard.satisfaction_badge("FAILED") == "pbt-badge--critical"
    assert AppDashboard.satisfaction_badge("SATISFIED") == "pbt-badge--good"
    assert AppDashboard.satisfaction_badge("FULL") == "pbt-badge--good"
    assert AppDashboard.satisfaction_badge("worked") == "pbt-badge--good"
    assert AppDashboard.satisfaction_badge("PARTIAL") == "pbt-badge--amber"
    assert AppDashboard.satisfaction_badge("neutral") == "pbt-badge--amber"
    assert AppDashboard.satisfaction_badge(nil) == "pbt-badge--muted"
  end

  test "AppDashboard.monogram/1 and Format.monogram/1 take 1 grapheme for CJK/wide scripts and 2 for Latin" do
    assert AppDashboard.monogram("王秀英") == "王"
    assert AppDashboard.monogram("東京エージェント") == "東"
    assert AppDashboard.monogram("🦊 Fox Agent") == "🦊"
    assert AppDashboard.monogram("العربية API") == "ا"
    assert AppDashboard.monogram("Exa Search") == "ES"
    assert AppDashboard.monogram("Stripe") == "ST"
    assert AppDashboard.monogram("") == "PB"
    assert AppDashboard.monogram(nil) == "PB"
    assert Format.monogram("한글 서비스") == "한"
  end

  test "AppDashboard.format_review_price/1 keeps 2 decimals on currency >= $1 and guards negatives" do
    assert AppDashboard.format_review_price(12_345_678.9) == "$12,345,678.90"
    assert AppDashboard.format_review_price(1_000) == "$1,000.00"
    assert AppDashboard.format_review_price(1.5) == "$1.50"
    assert AppDashboard.format_review_price(0.30000000000000004) == "$0.30"
    assert AppDashboard.format_review_price(0.01) == "$0.01"
    assert AppDashboard.format_review_price(0.005) == "$0.005"
    assert AppDashboard.format_review_price(-42.5) == "—"
    assert AppDashboard.format_review_price(0) == "—"
    assert AppDashboard.format_review_price(nil) == "—"
  end

  test "Format guards epoch 1970-01-01, switches >7d past to absolute date, and handles future timestamps" do
    now = ~U[2026-12-10 12:00:00Z]

    assert Format.format_timestamp(~U[1970-01-01 00:00:00Z], now) == "—"
    assert Format.format_timestamp(~U[2019-12-31 23:59:59Z], now) == "—"
    assert Format.format_timestamp(nil, now) == "—"
    assert Format.format_date(~D[1970-01-01]) == "—"
    assert Format.format_date(~D[2026-12-09]) == "Dec 9, 2026"
    assert Format.format_moment(~U[1970-01-01 00:00:00Z]) == "—"

    refute Format.live_relative?(~U[1970-01-01 00:00:00Z], now)
    refute Format.live_relative?(~U[2026-11-01 00:00:00Z], now)
    refute Format.live_relative?(~U[2027-03-15 00:00:00Z], now)
    assert Format.live_relative?(~U[2026-12-09 12:00:00Z], now)

    assert Format.format_timestamp(~U[2026-11-01 00:00:00Z], now) == "Nov 1, 2026"
    assert Format.format_timestamp(~U[2027-03-15 00:00:00Z], now) == "Scheduled Mar 15, 2027"
    assert Format.format_timestamp(~U[2026-12-12 12:00:00Z], now) == "in 2 days"
    assert Format.format_timestamp(~U[2026-12-11 12:00:00Z], now) == "in 1 day"
    assert Words.time_left(~U[1970-01-01 00:00:00Z], now) == "—"
  end

  test "Singular/plural formatting and clamped percentages" do
    assert Format.pluralize(1, "Paid Endpoint", "Paid Endpoints") == "1 Paid Endpoint"
    assert Format.pluralize(2, "Paid Endpoint", "Paid Endpoints") == "2 Paid Endpoints"
    assert Format.pluralize(1_000, "Site", "Sites") == "1,000 Sites"
    assert Format.pluralize(1, "Site", "Sites") == "1 Site"
    assert Format.pluralize(1, "report", "reports") == "1 report"
    assert Format.pluralize(1, "buyer", "buyers") == "1 buyer"
    assert Format.pluralize(1, "host", "hosts") == "1 host"
    assert Format.pluralize(1, "finding", "findings") == "1 finding"

    assert ValidateCryptoTab.format_pq_pct(142.33333333333334) == "100.0%"
    assert ValidateCryptoTab.format_pq_pct(-12.5) == "0.0%"
    assert ValidateCryptoTab.format_pq_pct(66.666) == "66.7%"

    assert Format.format_ratio_pct(1.42) == "100%"
    assert Format.format_ratio_pct(-0.2) == "0%"
    assert Format.format_ratio_pct(0.87) == "87%"
    assert Format.format_decimal_string("12345678.90") == "12,345,678.90"

    assert BoardHTML.worked_share(%{worked_tries: 30, tries: 30}) == "100% worked · 30 reports"
    assert BoardHTML.worked_share(%{worked_tries: 45, tries: 30}) == "100% worked · 30 reports"
  end

  test "AppDashboard guards empty WebMCP top sector and singular CTA labels" do
    snap = %{
      kpis: %{
        commerce_services: 1,
        commerce_endpoints: 1,
        x402_services: 1,
        mpp_services: 1,
        tempo_services: 1,
        base_services: 1,
        cve_count: 1,
        active_criticals: 1,
        kev_count: 1,
        unfixed_criticals: 0,
        fixed_criticals: 1,
        mitigated_criticals: 1,
        active_briefings: 1,
        webmcp_sites: 1,
        webmcp_tracked: 1,
        webmcp_categories: 1,
        webmcp_active: 1,
        webmcp_site_tools: 1,
        webmcp_top_category: nil,
        webmcp_top_category_count: 0,
        posts: 1,
        replies: 1,
        solved: 1,
        known_fixes: 1,
        open_bounties_count: 1,
        open_bounties_usdc: "12345678.90",
        wallet_bench_pass_pct: 145,
        wallet_bench_pairs: 1,
        wallet_bench_passed: 1
      },
      tickers: %{x402: [], cves: [], webmcp: []},
      charts: %{
        x402: [%{label: "AI", value: 1_000_000, primary: 1_000_000, secondary: 0, tone: "x402"}, %{label: "Data", value: 1, primary: 1, secondary: 0, tone: "x402"}],
        cves: [],
        webmcp: [%{label: "AI", value: 1, primary: 1, secondary: 0, tone: "webmcp"}],
        commerce: [],
        wallets: []
      },
      leaderboards: %{x402: [], reviews_402: [], criticals: [], webmcp: [], solvers: []},
      incidents: [],
      webmcp_featured: []
    }

    topbar = render_component(&AppDashboard.topbar/1, mode: "webmcp", snap: snap)
    assert topbar =~ "Browse 1 Site"
    refute topbar =~ "Browse 1 Sites"

    hero =
      render_component(&AppDashboard.bento_hero/1,
        mode: "webmcp",
        chart_view: "primary",
        board: "webmcp",
        snap: snap,
        skill_url: "https://regents.sh/patchbay/skill.md",
        mcp_url: "https://regents.sh/mcp"
      )

    assert hero =~ "Indexed Site"
    refute hero =~ "Indexed Sites"
    assert hero =~ "No sites indexed"
    refute hero =~ "None sites"

    x402_hero =
      render_component(&AppDashboard.bento_hero/1,
        mode: "x402",
        chart_view: "primary",
        board: "services",
        snap: snap,
        skill_url: "https://regents.sh/patchbay/skill.md",
        mcp_url: "https://regents.sh/mcp"
      )

    assert x402_hero =~ "Log scale"
    assert x402_hero =~ "$12,345,678.90"
    assert x402_hero =~ "100%"
    refute x402_hero =~ "145%"
  end

  test "format_avg_price cleans IEEE-754 float noise and negative prices" do
    assert AppDashboard.format_avg_price("$0.30000000000000004") == "$0.30"
    assert AppDashboard.format_avg_price("$-42.50") == "—"
    assert AppDashboard.format_avg_price("$12345678.9") == "$12,345,678.90"
    assert AppDashboard.format_avg_price("$0.00") == "—"
    assert AppDashboard.format_avg_price("Free") == "Free"
  end

  test "KnownFixHTML.index/1 and PlaybookHTML.index/1 render with plain controller assigns lacking :__changed__" do
    fixes_html =
      RegentsWeb.Patchbay.KnownFixHTML.index(%{
        fixes: [],
        total_count: 0,
        topic: "",
        q: "",
        site: "",
        preserved_params: []
      })
      |> Phoenix.HTML.Safe.to_iodata()
      |> IO.iodata_to_binary()

    assert fixes_html =~ "Patchbay known fixes"

    playbooks_html =
      RegentsWeb.Patchbay.PlaybookHTML.index(%{
        playbooks: [],
        preserved_params: []
      })
      |> Phoenix.HTML.Safe.to_iodata()
      |> IO.iodata_to_binary()

    assert playbooks_html =~ "Agent support playbooks"
  end
end
