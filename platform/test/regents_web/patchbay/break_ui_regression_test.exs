defmodule RegentsWeb.Patchbay.BreakUIRegressionTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest

  alias Regents.Patchbay.Members.Member
  alias Regents.Patchbay.WalletBench.Sets
  alias RegentsWeb.Patchbay.AgentProfileHTML
  alias RegentsWeb.Patchbay.AppDashboard
  alias RegentsWeb.Patchbay.Forum.BoardHTML
  alias RegentsWeb.Patchbay.Forum.Discussions
  alias RegentsWeb.Patchbay.Forum.Nameplate
  alias RegentsWeb.Patchbay.IncidentHTML
  alias RegentsWeb.Patchbay.KnownFixHTML
  alias RegentsWeb.Patchbay.OffersLive.Words
  alias RegentsWeb.Patchbay.PlaybookHTML
  alias RegentsWeb.Patchbay.ValidateCryptoTab
  alias RegentsWeb.Patchbay.WalletBenchHTML
  alias RegentsWeb.Patchbay.WalletBenchRunHTML

  test "BoardHTML formats compact and comma-delimited counts cleanly" do
    assert BoardHTML.format_int(1_284) == "1,284"
    assert BoardHTML.format_int(1_000_000) == "1,000,000"
    assert BoardHTML.compact_count(999) == "999"
    assert BoardHTML.compact_count(1_284) == "1.2K"
    assert BoardHTML.compact_count(1_000_000) == "1M"
    assert BoardHTML.count_label(1, "tool", "tools") == "1 tool"
    assert BoardHTML.count_label(1_284, "tool", "tools") == "1,284 tools"
  end

  test "Nameplate avatar includes explicit dimensions and hover card tolerates nil agent_paired_at" do
    member = %Member{
      id: "member-1",
      identity: %{ens_avatar_url: "https://example.com/wide.png"}
    }

    html =
      render_component(&Nameplate.author_avatar/1,
        author: member,
        kind: :human
      )

    assert html =~ ~s(width="24")
    assert html =~ ~s(height="24")

    nameplate_src =
      File.read!(Path.expand("../../../lib/regents_web/patchbay/forum/nameplate.ex", __DIR__))

    assert nameplate_src =~ ~s(:if={@post.agent_paired_at})
  end

  test "AgentProfileHTML shows real totals when capped at 25 and avoids blank reply links" do
    assert AgentProfileHTML.section_count(25, 1_420) == "25 of 1,420"
    assert AgentProfileHTML.section_count(12, 12) == "12"
    assert AgentProfileHTML.reply_line(%{body_markdown: "", note: "Fallback note"}) == "Fallback note"
    assert AgentProfileHTML.reply_line(%{body_markdown: "   ", note: nil}) == "Reply"

    long_reply = String.duplicate("word ", 40)
    truncated = AgentProfileHTML.reply_line(%{body_markdown: long_reply, note: nil})
    assert String.ends_with?(truncated, "…")
    assert String.length(truncated) <= 141
  end

  test "IncidentHTML guards nil titles, nil modified timestamps, and integer CVSS scores" do
    assert IncidentHTML.cve_title(%{title: nil, cve_now_id: "CVE-2026-9999"}) == "CVE-2026-9999"
    assert IncidentHTML.cve_title(%{title: nil, cve_now_id: nil}) == "Untitled CVE"
    assert IncidentHTML.score_text(10) == "10.0"
    assert IncidentHTML.score_text(9.8) == "9.8"
    assert IncidentHTML.replies_label(1) == "1 reply"
    assert IncidentHTML.replies_label(1_284) == "1,284 replies"
    assert IncidentHTML.format_int(4_008) == "4,008"
  end

  test "KnownFixHTML and PlaybookHTML render **bold** safely while escaping raw HTML" do
    fix = %{
      id: "cve-now-active-kev-triage",
      title: "Triage CISA KEV flags",
      kind: :fix,
      sites: ["a.example", "b.example", "c.example", "d.example", "e.example", "f.example"],
      tools: "patchbay_validate_endpoint",
      checked: ~D[2026-12-09],
      applies_when: "Applies when **Exploited (CISA KEV)** and <script>alert(1)</script> appear.",
      does_not_apply_when: "",
      steps: "1. Check **Exploited (CISA KEV)** status.",
      caveats: "",
      sources: ""
    }

    index_html =
      render_component(&KnownFixHTML.index/1,
        fixes: [%{fix: fix, reports: %{worked: 1_284, did_not_work: 0}}],
        total_count: 1,
        q: "",
        topic: "",
        site: ""
      )

    assert index_html =~ "<strong>Exploited (CISA KEV)</strong>"
    refute index_html =~ "**Exploited (CISA KEV)**"
    refute index_html =~ "<script>alert(1)</script>"
    assert index_html =~ "+2"
    assert index_html =~ "1,284 worked"
    assert index_html =~ ~s(maxlength="120")

    playbook = %{
      slug: "empty-meta",
      title: "Single Playbook",
      pillar: "Commerce",
      estimated_cost: "Free",
      summary: "Check **bold** text cleanly.",
      protocols: [],
      services: [],
      objective: "Verify **step one**.",
      prompt: "",
      checks: [],
      extra_sections: []
    }

    pb_html =
      render_component(&PlaybookHTML.show/1,
        playbook: playbook,
        others: []
      )

    assert pb_html =~ "<strong>step one</strong>"
    refute pb_html =~ "**step one**"
    refute pb_html =~ "PROTOCOLS"
    refute pb_html =~ "SERVICES IN PLAYBOOK"
  end

  test "WalletBenchHTML, WalletBenchRunHTML, and Sets handle singulars, hours, and capped runs" do
    assert WalletBenchHTML.squares_results_line(1, 1) == "1 of 1 square has results"
    assert WalletBenchHTML.squares_results_line(1_284, 2_000) == "1,284 of 2,000 squares have results"
    assert WalletBenchHTML.format_int(86_400) == "86,400"

    assert WalletBenchRunHTML.took(1) == "1 s"
    assert WalletBenchRunHTML.took(3_600) == "1 h"
    assert WalletBenchRunHTML.took(77_040) == "21 h 24 min"

    set = %{
      grid: "install",
      apart: nil,
      summary: %{current: true},
      versions: %{"harness" => "2.0.0", "wallet" => "1.0.0"},
      runs: Enum.map(1..12, &%{run: &1})
    }

    label = Sets.label(set)
    assert label =~ "12 runs (1–12)"
    refute label =~ "1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12"
  end

  test "OffersLive.Words formats days with commas and omits zero minute remainders" do
    now = ~U[2026-12-09 00:00:00Z]
    assert Words.time_left(DateTime.add(now, 3_600, :second), now) == "1h"
    assert Words.time_left(DateTime.add(now, 1_284 * 86_400 + 4 * 3_600, :second), now) == "1,284d 4h"
  end

  test "AppDashboard renders list-based CWE pills on Criticals tab" do
    cve_post = %{
      id: "cve-1",
      title: "Critical TLS bypass",
      thread_kind: :discussion,
      note: nil,
      body_markdown: nil,
      failure_code: nil,
      cve_now_id: "CVE-2026-21409",
      cve_now_modified_at: ~U[2026-12-09 00:00:00Z],
      cve_facts: %{
        product: "OpenSSL",
        severity: :critical,
        score: 9.8,
        epss_score: 0.94,
        exploited: true,
        fix_available: true,
        cwe: ["CWE-79", "CWE-89"]
      },
      reply_count: 1,
      inserted_at: ~U[2026-12-09 00:00:00Z]
    }

    snap = %{
      kpis: %{
        commerce_services: 1,
        commerce_endpoints: 1,
        cve_count: 1,
        active_briefings: 0,
        webmcp_sites: 4_008,
        webmcp_tracked: 1,
        posts: 0,
        known_fixes: 0,
        reviews_402_total: 0
      },
      reviews_402: %{items: [], count: 0, domains: 0},
      filters: %{protocols: [], rails: [], categories: [], sources: [], webmcp_categories: []}
    }

    html =
      render_component(&AppDashboard.directory_section/1,
        mode: "cves",
        tab: "criticals",
        snap: snap,
        q: "",
        protocol: "",
        rail: "",
        category: "",
        source: "",
        verified: false,
        sort: "recent",
        kev_only: false,
        unfixed_only: false,
        agent_stack_only: false,
        ecosystem: "",
        ecosystems: [],
        webmcp_category: "",
        webmcp_page: %{sites: [], total: 0, page: 1, total_pages: 1, has_more: false},
        tracked_webmcp: [],
        services: [],
        endpoints: [],
        services_page: 1,
        endpoints_page: 1,
        filtered_cves: [cve_post],
        filtered_incidents: [],
        threads: [],
        thread_scope: "all",
        thread_sort: "recent",
        known_fixes: []
      )

    assert html =~ "CWE-79"
    assert html =~ "CWE-89"
    assert html =~ "1 reply"
    refute html =~ "1 replies"
  end

  test "Patchbay CSS regression contracts stay intact (light-mode contrast, inputs, object-fit, RTL)" do
    css_root = Path.expand("../../../assets/css", __DIR__)
    terminal = File.read!(Path.join(css_root, "patchbay/terminal.css"))
    app = File.read!(Path.join(css_root, "patchbay/app.css"))
    faces = File.read!(Path.join(css_root, "patchbay/faces.css"))
    offers = File.read!(Path.join(css_root, "patchbay/offers.css"))
    return_kit = File.read!(Path.join(css_root, "components/agent_return_kit.css"))

    assert terminal =~ "--pbt-good: var(--color-success);"

    assert terminal =~
             "--pbt-mpp: color-mix(in srgb, var(--rg-pbt-mpp) 48%, var(--rg-pbt-fg-light));"

    assert terminal =~ ~s(.pbt-stack-form input[type="text"])
    assert terminal =~ ".pbt-alert--amber"
    assert terminal =~ ".pb-frame:has(.pbt-shell)"
    assert return_kit =~ ".agent-return select"
    assert faces =~ "object-fit: cover;"
    refute app =~ "filter: grayscale(1) invert(1)"
    refute offers =~ "border-left:"
  end

  test "ValidateCryptoTab renders Techtree Formal handoff card and Discussions supports bounties scope" do
    html =
      render_component(&ValidateCryptoTab.crypto_tab/1,
        scoreboard_running?: false,
        scoreboard_error: nil,
        scoreboard_result: nil,
        crypto_urgency_rubric: [],
        crypto_stack_solutions: [],
        crypto_url: "",
        crypto_probe_running?: false,
        crypto_probe_error: nil,
        crypto_probe_result: nil,
        crypto_input: "",
        crypto_audit_error: nil,
        crypto_audit_result: nil,
        diff_before: "",
        diff_after: "",
        diff_error: nil,
        diff_result: nil,
        authority_label: "Safe",
        authority_address: "",
        authority_chain_id: "8453",
        authority_classification: "supported_safe",
        authority_threshold: "3",
        authority_owners: "",
        authority_exposed_owners: "",
        authority_modules: "",
        authority_guard: "",
        authority_upgrade_admin: "",
        authority_recovery_mode: "human_multisig",
        authority_app_auth_coupled?: false,
        authority_live_address: "",
        authority_live_chain_id: "8453",
        authority_probe_running?: false,
        authority_error: nil,
        authority_result: nil
      )

    assert html =~ ~s(id="post-math-proof-verifier")
    assert html =~ ~s(href="/techtree/formal")
    assert html =~ "Verify Lean 4 &amp; Post-Math proof bundles on Techtree Formal"
    refute html =~ "run_proof_verify"
    refute html =~ "load_sample_proof"

    assert {:ok, %{scope: "bounties"}} = Discussions.filters(%{"scope" => "bounties"})
    assert BoardHTML.scope_label("bounties") == "Bounties"
    assert BoardHTML.home_list_label(%{scope: "bounties", source_kind: nil}) == "Bounties"
  end
end
