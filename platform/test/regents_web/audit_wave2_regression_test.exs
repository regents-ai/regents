defmodule RegentsWeb.AuditWave2RegressionTest do
  use ExUnit.Case, async: true

  import Plug.Conn
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest, only: [render_component: 2]

  @endpoint RegentsWeb.Endpoint

  alias Regents.Patchbay.Forum.SiteDirectory
  alias RegentsWeb.PaperProDaily.Reading
  alias RegentsWeb.Patchbay.ApiError
  alias RegentsWeb.Patchbay.ForumAPI.Reads
  alias RegentsWeb.Plugs.CanonicalHost
  alias RegentsWeb.RegentOpsLive

  describe "#6: Patchbay ChatGPT MCP URL redirects cleanly to canonical discovery endpoint" do
    test "POST /mcp/patchbay/chatgpt/mcp and its OAuth metadata redirect 308 to canonical paths" do
      resp =
        build_conn()
        |> put_req_header("content-type", "application/json")
        |> post("/mcp/patchbay/chatgpt/mcp", Jason.encode!(%{jsonrpc: "2.0", method: "initialize"}))

      assert resp.status == 308
      [location] = get_resp_header(resp, "location")
      assert String.ends_with?(location, "/patchbay/chatgpt/mcp")
      body = Jason.decode!(resp.resp_body)
      assert body["canonical_url"] == location
      assert String.ends_with?(body["discovery_catalog"], "/.well-known/mcp/server-card.json")

      meta = get(build_conn(), "/.well-known/oauth-protected-resource/mcp/patchbay/chatgpt/mcp")
      assert meta.status == 308
      assert get_resp_header(meta, "location") == ["/.well-known/oauth-protected-resource/patchbay/chatgpt/mcp"]
    end
  end

  describe "#18: Legacy Keyfleet OAuth discovery redirects to canonical Regents metadata" do
    test "/keyfleet/.well-known/oauth-* and keyfleet.ai host plug return 308 to canonical paths" do
      for {path, expected} <- [
            {"/keyfleet/.well-known/oauth-protected-resource",
             "/.well-known/oauth-protected-resource/mcp/keyfleet"},
            {"/keyfleet/.well-known/oauth-protected-resource/mcp",
             "/.well-known/oauth-protected-resource/mcp/keyfleet"},
            {"/keyfleet/.well-known/oauth-authorization-server",
             "/.well-known/oauth-authorization-server"},
            {"/keyfleet/.well-known/openid-configuration",
             "/.well-known/oauth-authorization-server"}
          ] do
        resp = get(build_conn(), path)
        assert resp.status == 308
        assert get_resp_header(resp, "location") == [expected]
      end

      direct =
        Plug.Test.conn(:get, "/.well-known/oauth-protected-resource")
        |> Map.put(:host, "keyfleet.ai")
        |> CanonicalHost.call([])

      assert direct.halted
      assert direct.status == 308
      [loc] = get_resp_header(direct, "location")
      assert String.ends_with?(loc, "/.well-known/oauth-protected-resource/mcp/keyfleet")
    end
  end

  describe "#19: Patchbay Sites surfaces exact observed URL, alias/rollup role, and observation status" do
    test "search_listed exposes observed_url, alias_of/domain_rollup?, and observation_status" do
      result = SiteDirectory.search_listed(%{"q" => "openai"})
      assert result.sites != []

      for site <- result.sites do
        assert is_binary(site.observed_url)
        assert site.observation_status == :untested
        assert Map.has_key?(site, :alias_of)
        assert Map.has_key?(site, :domain_rollup?)
      end
    end
  end

  describe "#20: Patchbay ApiError classifies failures with explicit retry guidance and request_id" do
    test "distinguishes retryable vs non-retryable failure classes" do
      Logger.metadata(request_id: "req-test-12345")

      on_exit(fn -> Logger.metadata(request_id: nil) end)

      malformed = ApiError.body("invalid", "Bad filter", "Fix it")
      assert malformed.error.category == "malformed_filter"
      assert malformed.error.retryable == false
      assert malformed.error.retry_guidance =~ "Do not retry unchanged"
      assert malformed.error.request_id == "req-test-12345"

      cursor = ApiError.body("invalid_cursor", "Expired", "Restart")
      assert cursor.error.category == "expired_cursor"
      assert cursor.error.retryable == false

      auth = ApiError.body("connection_required", "Sign in", "Pair first")
      assert auth.error.category == "missing_identity"
      assert auth.error.retryable == false

      busy = ApiError.body("unavailable", "Down", "Wait")
      assert busy.error.category == "unavailable_upstream"
      assert busy.error.retryable == true
      assert busy.error.retry_guidance =~ "Safe to retry unchanged"
    end
  end

  describe "#21: Patchbay forum search rejects unknown filter keys loudly" do
    test "rejects site and site_slug instead of silently returning unscoped results" do
      assert {:error, {:invalid, [msg]}} = Reads.search(%{"site" => "openai.com"}, :full)
      assert msg =~ "site"
      assert msg =~ "origin"

      assert {:error, {:invalid, [msg2]}} = Reads.search(%{"site_slug" => "openai"}, :full)
      assert msg2 =~ "site_slug"
      assert msg2 =~ "origin"

      assert {:error, {:invalid, [msg3]}} = Reads.search(%{"bogus_filter" => "1"}, :full)
      assert msg3 =~ "bogus_filter"
      assert msg3 =~ "unknown filter key"
    end
  end

  describe "#26: iPhone beta docs give a per-device capability answer and download-before-travel warning" do
    test "/docs/iphone clearly separates App compatible vs Offline Inkling compatible" do
      markdown = File.read!(Path.expand("../../priv/public/docs/iphone.md", __DIR__))
      assert markdown =~ "App compatible"
      assert markdown =~ "Offline Inkling compatible"
      assert markdown =~ "iOS 18"
      assert markdown =~ "8 GB"
      assert markdown =~ "13 GB"
      assert markdown =~ "does **not** make your iPhone ready for offline chat"
      assert markdown =~ "download before travel"
    end
  end

  describe "#27: Paper Pro Daily exposes UTC posting date, original paper URL, and source-evidence note" do
    test "Reading.summary/1 includes regents_posted_date_utc, original_paper_url, and source_evidence_note" do
      paper = %{
        id: "12345678-1234-1234-1234-1234567890ab",
        title: "Test Paper",
        date: ~D[2026-12-06],
        authors: ["Alice"],
        arxiv_url: "https://arxiv.org/abs/2612.00001",
        chatgpt_url: "https://chatgpt.com/share/test",
        author: "ChatGPT Astra 6 Pro",
        picture_alt: "Cover",
        updated_at: ~U[2026-12-06 12:00:00Z]
      }

      summary = Reading.summary(paper)
      assert summary.regents_posted_date_utc == ~D[2026-12-06]
      assert summary.date_timezone == "UTC"
      assert summary.original_paper_url == "https://arxiv.org/abs/2612.00001"
      assert summary.source_evidence_note =~ "original_paper_url"
    end
  end

  describe "#28: /app puts Start here ahead of the relationship map and adds access badges to every product" do
    test "every product has an access badge and first safe action, and Start here precedes the map in DOM" do
      products = RegentOpsLive.products()
      assert products != []

      for product <- products do
        assert product.access_badge in ["No account", "Paired", "Owner approves"]
        assert is_binary(product.first_safe_action) and product.first_safe_action != ""
      end

      html =
        render_component(&RegentOpsLive.page/1,
          status: :ready,
          staking: nil,
          notice: nil,
          account_control: %Regents.Account.AccessContext.AccountControl{
            kind: :sign_in,
            label: "Sign in",
            profile_path: nil
          },
          account: nil,
          reading: false,
          keyfleet_activation: nil
        )

      {start_pos, _} = :binary.match(html, "id=\"regent-ops-start-here\"")
      {map_pos, _} = :binary.match(html, "id=\"regent-ops-map\"")
      assert start_pos < map_pos
      assert html =~ "No account"
      assert html =~ "Paired"
      assert html =~ "Owner approves"
      assert html =~ "First safe step:"
    end
  end

  describe "#17: Keyfleet alternate fleet types render role-appropriate tabs and open-proposal badge" do
    test "Classic/DAO shows Work/Chat/Keys/Governance + open-proposal count; Personal shows Work/Chat; Influencer shows Work/Chat/Curve" do
      base_fleet = %{
        fleet_id: "fleet_tech_classic",
        chain_id: 8453,
        name: "Classic #1",
        layout: :classic,
        kind: :classic,
        coming_soon?: false,
        deployed?: true,
        current?: true,
        progress: %{total_minted: 15, max_supply: 100},
        held: nil,
        holders: %{holders: 12},
        agents_here: 4,
        open_proposals: [
          %{
            number: 7,
            status: :open,
            closes_at: DateTime.add(DateTime.utc_now(), 3600, :second),
            actions: [%{text: "Upgrade treasury guardrail", address: nil}],
            yes: 3,
            no: 0,
            abstain: 0,
            counted: 3
          }
        ],
        rooms: [],
        active_agents: []
      }

      render_fleet = fn fleet, place ->
        render_component(&RegentsWeb.Keyfleet.FleetLive.page/1,
          fleet: fleet,
          place: place,
          params: %{},
          connected: true,
          actor: nil,
          account: nil,
          lease: nil,
          client_tag: "test",
          quotes: [],
          room: nil,
          posts: nil,
          room_notice: nil,
          season: nil,
          season_picks: [],
          now: %{empty?: true, earlier: nil, recent_work: []},
          inner_block: []
        )
      end

      # 1. Classic/DAO fleet: Work, Chat, Keys, Governance + open proposal badge (1 open)
      classic_html = render_fleet.(base_fleet, :workspace)
      assert classic_html =~ "id=\"fleet-tab-workspace\""
      assert classic_html =~ "id=\"fleet-tab-hall\""
      assert classic_html =~ "id=\"fleet-tab-keys\""
      assert classic_html =~ "id=\"fleet-tab-governance\""
      assert classic_html =~ "class=\"fleet-tab-count\""
      assert classic_html =~ ~r/class="fleet-tab-count">\s*1<span class="visually-hidden"> open<\/span>/
      refute classic_html =~ "id=\"fleet-tab-curve\""

      # Worldline and Atlas deep-link places keep Work tab active
      worldline_html = render_fleet.(base_fleet, :worldline)
      assert worldline_html =~ "data-view=\"worldline\""
      assert worldline_html =~ "id=\"fleet-tab-workspace\""

      atlas_html = render_fleet.(base_fleet, :atlas)
      assert atlas_html =~ "data-view=\"atlas\""
      assert atlas_html =~ "id=\"fleet-tab-workspace\""

      # 2. Personal fleet: Work and Chat only (no Keys, Governance, or Curve)
      personal_fleet = %{
        base_fleet
        | fleet_id: "fleet_personal_1",
          name: "My Personal Fleet",
          layout: :personal,
          kind: :personal,
          open_proposals: []
      }

      personal_html = render_fleet.(personal_fleet, :workspace)
      assert personal_html =~ "id=\"fleet-tab-workspace\""
      assert personal_html =~ "id=\"fleet-tab-hall\""
      refute personal_html =~ "id=\"fleet-tab-keys\""
      refute personal_html =~ "id=\"fleet-tab-governance\""
      refute personal_html =~ "id=\"fleet-tab-curve\""

      # 3. Creator/Influencer fleet: Work, Chat, and Curve & Keys (no Keys/Governance)
      influencer_fleet = %{
        base_fleet
        | fleet_id: "fleet_influencer_demo",
          name: "Creator Fleet",
          layout: :influencer,
          kind: :influencer,
          open_proposals: []
      }

      influencer_html = render_fleet.(influencer_fleet, :workspace)
      assert influencer_html =~ "id=\"fleet-tab-workspace\""
      assert influencer_html =~ "id=\"fleet-tab-hall\""
      assert influencer_html =~ "id=\"fleet-tab-curve\""
      refute influencer_html =~ "id=\"fleet-tab-keys\""
      refute influencer_html =~ "id=\"fleet-tab-governance\""
    end
  end

  describe "Public, read-only Keyfleet publications index (HTTP, Hosted MCP, WebMCP)" do
    test "refuses private/unknown fleets and invalid params while exposing anonymous MCP tool" do
      alias RegentsWeb.Keyfleet.{AgentTools, PublicPublications}
      alias RegentsWeb.McpConnectors

      # Anonymous hosted MCP admits keyfleet_fleet_publications and exposes it on AgentTools
      refute McpConnectors.auth_required_tool?(:keyfleet, "keyfleet_fleet_publications")
      tool_names = AshAi.Info.tools(AgentTools) |> Enum.map(& &1.name)
      assert :keyfleet_fleet_publications in tool_names

      # Private/personal/unknown fleets return 404 fleet_unknown over HTTP & Answer
      for fleet_id <- ["pf_private_123", "unknown_fleet"] do
        resp = get(build_conn(), "/api/v1/keyfleet/fleets/#{fleet_id}/publications")
        assert resp.status == 404
        assert Jason.decode!(resp.resp_body)["error"]["code"] == "fleet_unknown"
      end

      # Unknown query parameters fail loudly
      bad_query =
        get(build_conn(), "/api/v1/keyfleet/fleets/fleet_tech_classic/publications?bogus=1")

      assert bad_query.status == 400
      assert Jason.decode!(bad_query.resp_body)["error"]["code"] == "invalid_request"

      # Artifact classification returns saved notebook runs & external links, NEVER private editors or unpublished commits
      fleet_id = "fleet_tech_classic"

      saved_run =
        Regents.Keyfleet.Notebooks.url(
          fleet_id,
          "/results/nb-1234567890abcdef/ver_01ARZ3NDEKTSV4RRFFQ69G5FAV/1733500000000"
        )

      live_editor =
        "https://fleet-tech-classic.notebooks.keyfleet.ai/projects/proj-rzdw0y5vw2xyxxsv/notebooks/nb-dhchehrcqapdctx8"

      legacy_short_commit =
        "https://keyfleet.ai/classic/1/code/fleet_tech_classic-virtual-cell/commits/dc2b0df"

      artifacts =
        PublicPublications.classify_item_artifacts(fleet_id, "virtual-cell", %{
          "result_ref" => saved_run,
          "notebook_ref" => live_editor,
          "commit_ref" => legacy_short_commit,
          "source_uri" => "https://github.com/regents-ai/regents"
        })

      by_field = Map.new(artifacts, &{&1.field, &1})
      assert by_field["result_ref"] == %{field: "result_ref", kind: "saved_notebook_run", visibility: "public", url: saved_run}
      assert by_field["notebook_ref"] == %{field: "notebook_ref", kind: "live_notebook_editor", visibility: "members_only", url: nil}
      assert by_field["commit_ref"] == %{field: "commit_ref", kind: "unpublished_commit", visibility: "members_only", url: nil}
      assert by_field["source_uri"] == %{field: "source_uri", kind: "external_link", visibility: "public", url: "https://github.com/regents-ai/regents"}

      # Room post body sanitizer strips private notebook editor and legacy commit URLs while preserving saved runs & external links
      sanitized =
        PublicPublications.sanitize_post_body("""
        [Methods log](#{live_editor}) and bare #{live_editor} and #{legacy_short_commit}
        plus saved run #{saved_run} and https://github.com/regents-ai/regents
        """)

      refute sanitized =~ live_editor
      refute sanitized =~ legacy_short_commit
      assert sanitized =~ "Methods log (live notebook editor — Key holders only)"
      assert sanitized =~ saved_run
      assert sanitized =~ "https://github.com/regents-ai/regents"
    end
  end

  describe "Keyfleet Timeline filter & WebMCP pairing labels" do
    test "WorldlinePage.by/1 parses keys, wallets, free-text queries, and rejects >100 chars" do
      alias RegentsWeb.Keyfleet.WorldlinePage

      assert {:ok, nil} = WorldlinePage.by("")
      assert {:ok, nil} = WorldlinePage.by("   ")
      assert {:ok, {:key, 19}} = WorldlinePage.by("Key 19")
      assert {:ok, {:key, 19}} = WorldlinePage.by("19")

      wallet = "0x" <> String.duplicate("aB", 20)
      assert {:ok, {:wallet, String.downcase(wallet)}} == WorldlinePage.by(wallet)

      assert {:ok, {:text, "Daily split"}} = WorldlinePage.by("  Daily split  ")
      assert {:ok, {:text, "zzzz-nonsense-999"}} = WorldlinePage.by("zzzz-nonsense-999")
      assert :error = WorldlinePage.by(String.duplicate("x", 101))
    end

    test "WorldlinePage.matches_text?/2 matches event kind/title/key and rejects non-matching presence entries" do
      alias RegentsWeb.Keyfleet.WorldlinePage

      daily_split = %{
        what: "Split",
        title: "Daily split released",
        trail: "line",
        key: nil
      }

      presence = %{
        what: "Present",
        title: "Key 3 marked present",
        trail: "line",
        key: 3
      }

      assert WorldlinePage.matches_text?(daily_split, "Daily split")
      refute WorldlinePage.matches_text?(presence, "Daily split")
      refute WorldlinePage.matches_text?(daily_split, "nonsense-query-xyz")
      refute WorldlinePage.matches_text?(presence, "nonsense-query-xyz")
      assert WorldlinePage.matches_text?(presence, "Key 3 present")
    end

    test "WorldlineLive preserves text filter in URLs across Picture/List and renders match count or empty state" do
      alias RegentsWeb.Keyfleet.WorldlineLive

      assert WorldlineLive.worldline_path("fleet_tech_classic", :list, {:text, "Daily split"}) ==
               "/keyfleet/classic/1/worldline?show=list&by=Daily+split"

      assert WorldlineLive.worldline_path("fleet_tech_classic", :picture, {:text, "Daily split"}) ==
               "/keyfleet/classic/1/worldline?by=Daily+split"

      base = %{
        fleet_id: "fleet_tech_classic",
        show: :list,
        state: :read,
        cursor: nil,
        empty?: false,
        shown_count: 2,
        heard: [],
        by: {:text, "Daily split"},
        asked: "Daily split",
        typed: "Daily split",
        wrong?: false,
        legend: []
      }

      matched_html = render_component(&WorldlineLive.page/1, %{worldline: base, events: []})
      assert matched_html =~ ~s(id="worldline-filter-status")
      assert matched_html =~ "2 matching events"
      assert matched_html =~ "/keyfleet/classic/1/worldline?by=Daily+split"
      assert matched_html =~ "/keyfleet/classic/1/worldline?show=list&amp;by=Daily+split"

      empty_html =
        render_component(&WorldlineLive.page/1, %{
          worldline: %{base | empty?: true, shown_count: 0, by: {:text, "nonsense"}, asked: "nonsense", typed: "nonsense"},
          events: []
        })

      assert empty_html =~ "No matching events"
      assert empty_html =~ ~s(id="worldline-empty")
    end

    test "SiteTools.browser_tools/1 labels pairing requirements up front on signed tools" do
      {:ok, regents_tools} = Regents.SiteTools.tools("regents")
      by_name = Map.new(regents_tools, &{&1.name, &1})

      refute String.starts_with?(by_name["regents_health"].description, "[Requires ")
      assert String.starts_with?(by_name["regents_stake_prepare_steps"].description, "[Requires SIWA + pairing] ")
      assert String.starts_with?(by_name["regents_agent_whoami"].description, "[Requires SIWA signer] ")

      {:ok, kf_tools} = Regents.SiteTools.tools("keyfleet")
      kf_by_name = Map.new(kf_tools, &{&1.name, &1})
      refute String.starts_with?(kf_by_name["keyfleet_fleet_publications"].description, "[Requires ")
      assert String.starts_with?(kf_by_name["workspace_edit"].description, "[Requires SIWA + pairing + fleet Key] ")
    end
  end
end
