defmodule RegentsWeb.SiwaMarketingAndDocsTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]
  import Plug.Conn
  import Plug.Test

  alias RegentsWeb.Endpoint
  alias RegentsWeb.Plugs.LaunchGate
  alias RegentsWeb.PublicDocuments

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)

    children =
      if(Process.whereis(Regents.PubSub), do: [], else: [{Phoenix.PubSub, name: Regents.PubSub}]) ++
        if(Process.whereis(Regents.RateLimiter), do: [], else: [Regents.RateLimiter]) ++
        if(Process.whereis(RegentsWeb.Endpoint),
          do: [],
          else: [{RegentsWeb.Endpoint, server: false}]
        )

    case children do
      [] ->
        :ok

      list ->
        {:ok, sup} = Supervisor.start_link(list, strategy: :one_for_one)

        on_exit(fn ->
          try do
            if Process.alive?(sup), do: Supervisor.stop(sup)
          catch
            :exit, _ -> :ok
          end
        end)

        :ok
    end
  end

  defp get_body(path, accept, octet) do
    resp =
      %{conn(:get, path) | remote_ip: {10, 241, 22, octet}}
      |> put_req_header("accept", accept)
      |> Endpoint.call(Endpoint.init([]))

    assert resp.status == 200, "expected 200 for #{path} (#{accept}), got #{resp.status}"
    resp.resp_body
  end

  test "GET /siwa renders GitHub link, two-path Cloak/Developer split, verified SDK snippet, 500-agent pricing, Trust Signals, Enterprise, and MCP FAQ" do
    html = get_body("/siwa", "text/html", 10)

    assert html =~ "https://github.com/regents-ai/siwa-server"
    assert html =~ "Manage your agents with Cloak"
    assert html =~ "Add SIWA to your website or API"
    assert html =~ ~s(href="/cloak")
    assert html =~ "const { agent, refusal } = await checkAgent"
    refute html =~ "readOnly: true, // optional: local read-lease cache"
    assert html =~ "@regents-ai/siwa-verify"
    assert html =~ "timeoutMs: 2000"
    assert html =~ "paired with a Regents account"
    assert html =~ "anonymous human-grouping"
    assert html =~ "Core Production"
    assert html =~ "Trust Signals &amp; Policy"
    assert html =~ "Enterprise Control Plane"
    assert html =~ "MCP OAuth 2.1"
    assert html =~ ~s(href="/siwa/security")
    assert html =~ ~s(href="/siwa/pq")
  end

  test "GET /siwa/security and /siwa/pq render HTML and Markdown mirrors with trust boundaries and PQ vectors" do
    sec_html = get_body("/siwa/security", "text/html", 11)
    assert sec_html =~ "SIWA Security Model"
    assert sec_html =~ "SIWA_HTTP_SIGNATURE_TOLERANCE_SECONDS"
    assert sec_html =~ "@regents-ai/siwa-verify"
    assert sec_html =~ "/api/shared/siwa/lease-state"
    assert sec_html =~ "Smart wallet (ERC-1271 / ERC-6492)"

    pq_html = get_body("/siwa/pq", "text/html", 12)
    assert pq_html =~ "Post-Quantum Hybrid Authentication"
    assert pq_html =~ "pq-rotate"
    assert pq_html =~ "pq-revoke"
    assert pq_html =~ "pq-upgrade"
    assert pq_html =~ "000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f"

    sec_md = get_body("/siwa/security.md", "text/markdown", 13)
    assert sec_md =~ "# SIWA Security Model & Trust Boundaries"
    assert sec_md =~ "SIWA_HTTP_SIGNATURE_TOLERANCE_SECONDS"

    pq_md = get_body("/siwa/pq.md", "text/markdown", 14)
    assert pq_md =~ "# SIWA v3 Post-Quantum Specification"
    assert pq_md =~ "mldsa65:"
  end

  test "PublicDocuments metadata, sitemap, pricing.md, and LaunchGate cover /siwa/security and /siwa/pq" do
    sitemap = PublicDocuments.sitemap()
    assert sitemap =~ "/siwa/security</loc>"
    assert sitemap =~ "/siwa/pq</loc>"

    for path <- ["/siwa/security", "/siwa/pq"] do
      meta = PublicDocuments.metadata(path, "SIWA", "Desc")
      assert meta.share_image.url =~ "/images/share/siwa.jpg"
      assert meta.markdown? == true
    end

    pricing_md = PublicDocuments.document("/pricing").markdown
    assert pricing_md =~ "$0.049"
    assert pricing_md =~ "500 unique active agents per company per monthly billing period free"
    assert pricing_md =~ "Trust Signals enforcement"
    assert pricing_md =~ "Enterprise Control Plane"
    refute pricing_md =~ "Agent authentication is free."

    previous = Application.fetch_env!(:regents, :app_surfaces)

    try do
      Application.put_env(:regents, :app_surfaces, false)
      assert is_map(LaunchGate.document("/siwa/security"))
      assert is_map(LaunchGate.document("/siwa/pq"))
    after
      Application.put_env(:regents, :app_surfaces, previous)
    end
  end

  test "ConsoleLive renders per-origin proofs, trust policies, denylist, and Live Request Inspector" do
    site = %{
      "id" => "site-123",
      "name" => "Acme API",
      "audience" => "acme-api",
      "environment" => "production",
      "origins" => ["https://api.acme.example", "https://staging.acme.example"],
      "originProof" => %{
        "state" => "unverified",
        "token" => "siwa-site-token-abc",
        "fileUrls" => [
          "https://api.acme.example/.well-known/siwa-site.txt",
          "https://staging.acme.example/.well-known/siwa-site.txt"
        ],
        "verifiedOrigins" => ["https://api.acme.example"],
        "pendingOrigins" => ["https://staging.acme.example"],
        "results" => %{
          "https://api.acme.example" => "ok",
          "https://staging.acme.example" => "not_found"
        },
        "checkedAt" => "2026-12-10T18:00:00Z",
        "verifiedAt" => "2026-12-10T17:00:00Z",
        "failureReason" => "not_found",
        "failedOrigin" => "https://staging.acme.example"
      },
      "policies" => %{
        "requirePqHybrid" => true,
        "requireAgentBook" => false,
        "requireErc8004" => true
      },
      "createdAt" => "2026-12-01T00:00:00Z"
    }

    blocked = [
      %{
        "id" => "blk-1",
        "kind" => "subject",
        "value" => "eip155:8453:0x1111111111111111111111111111111111111111",
        "reason" => "Abusive crawler",
        "createdAt" => "2026-12-10T18:05:00Z"
      }
    ]

    events = [
      %{
        "id" => "ev-1",
        "outcome" => "verified",
        "httpStatus" => 200,
        "errorCode" => nil,
        "method" => "GET",
        "path" => "/api/v1/data",
        "authority" => "api.acme.example",
        "subject" => "eip155:8453:0x2222222222222222222222222222222222222222",
        "effectivePolicy" => "hybrid_both",
        "hasAgentBook" => true,
        "hasErc8004" => true,
        "agentBookHumanId" => "0x99999999999999999999",
        "erc8004AgentId" => "eip155:8453:0x8004:42",
        "helloCard" => %{
          "pairedOn" => "regents",
          "name" => "Research Bot",
          "person" => "rg_person_99"
        },
        "latencyMs" => 12,
        "recordedAt" => "2026-12-10T18:10:00Z"
      }
    ]

    site_agents = [
      %{
        "id" => "ag-1",
        "subject" => "eip155:8453:0x2222222222222222222222222222222222222222",
        "firstSeenAt" => "2026-12-08T10:00:00Z",
        "lastSeenAt" => "2026-12-10T18:10:00Z",
        "verifiedRequests" => 142,
        "refusedRequests" => 2,
        "effectivePolicy" => "hybrid_both",
        "pqKeyId" => "mldsa65:abcd1234",
        "agentBook" => %{"humanId" => "0x99999999999999999999", "agentCount" => 3},
        "erc8004" => %{
          "agentId" => "eip155:8453:0x8004:42",
          "profileUrl" => "https://siwa.regents.sh/agent-profiles/42"
        },
        "helloCard" => %{
          "pairedOn" => "regents",
          "name" => "Research Bot",
          "person" => "rg_person_99"
        }
      }
    ]

    stats = %{
      "days" => 30,
      "series" => [
        %{
          "day" => "2026-12-09",
          "verifiedRequests" => 50,
          "refusedRequests" => 3,
          "policyRefusals" => 1,
          "blockedRefusals" => 0,
          "uniqueAgents" => 4
        },
        %{
          "day" => "2026-12-10",
          "verifiedRequests" => 92,
          "refusedRequests" => 1,
          "policyRefusals" => 0,
          "blockedRefusals" => 1,
          "uniqueAgents" => 6
        }
      ],
      "totals" => %{
        "verifiedRequests" => 142,
        "refusedRequests" => 4,
        "policyRefusals" => 1,
        "blockedRefusals" => 1,
        "peakDailyAgents" => 6,
        "distinctAgents" => 7
      }
    }

    html =
      render_component(&RegentsWeb.Siwa.ConsoleLive.render/1,
        id: "siwa-console-test",
        myself: %Phoenix.LiveComponent.CID{cid: 1},
        page: :siwa_site,
        site_id: "site-123",
        account: %{id: "acct-1"},
        lease: nil,
        signed_out_reason: nil,
        control: :ready,
        company: %RegentsWeb.Read{
          state: :ready,
          read_at: 1,
          owner: "acct-1",
          value: %{"customer" => %{"id" => "cust-1", "name" => "Acme"}}
        },
        sites: %RegentsWeb.Read{},
        site: %RegentsWeb.Read{
          state: :ready,
          read_at: 1,
          owner: {"acct-1", "site-123"},
          value: %{
            site: site,
            keys: [],
            blocked: blocked,
            events: events,
            site_agents: site_agents,
            stats: stats
          }
        },
        agents: %RegentsWeb.Read{},
        more_agents: %RegentsWeb.Read{},
        invoices: %RegentsWeb.Read{},
        more_invoices: %RegentsWeb.Read{},
        streams: %{agents: [], invoices: []},
        next: nil,
        invoices_next: nil,
        selected_agent: "eip155:8453:0x2222222222222222222222222222222222222222",
        stats_days: 30,
        waiting: [],
        again: MapSet.new(),
        busy: %{},
        adding: false,
        practice: false,
        drafts: %{},
        errors: %{},
        notices: %{},
        revealed: nil
      )

    assert html =~ "Partial (1/2)"
    assert html =~ "Already-proven addresses stay live"
    assert html =~ "Daily activity"
    assert html =~ "142"
    assert html =~ "Site agent roster"
    assert html =~ "Research Bot"
    assert html =~ "rg_person_99"
    assert html =~ "0x99999999999999999999"
    assert html =~ "Block human"
    assert html =~ "Trust policies"
    assert html =~ "Paired with a Regents account (Hello Card)"
    assert html =~ "Require World AgentBook anonymous human-grouping signal"
    assert html =~ "Require SIWA v3 Post-Quantum (ML-DSA-65)"
    assert html =~ "Blocked agents &amp; humans"
    assert html =~ "Abusive crawler"
    assert html =~ "Live Request Inspector"
    assert html =~ "/api/v1/data"
    assert html =~ "PQ hybrid"
    assert html =~ "AgentBook"
    assert html =~ "ERC-8004"
    assert html =~ "Block agent"
    assert html =~ "x-siwa-pq-key-id"
    assert html =~ "x-siwa-hello-card"
    # Subtle vgpu 0.6.0 islands, Anime.js motion hooks, tactile switches, and info tips
    assert html =~ ~s(phx-hook="SiwaHalo")
    assert html =~ ~s(data-siwa-halo-canvas)
    assert html =~ ~s(phx-hook="SiwaActivityChart")
    assert html =~ ~s(data-siwa-chart-canvas)
    assert html =~ ~s(data-chart-readout)
    assert html =~ ~s(phx-hook="SiwaSegment")
    assert html =~ ~s(phx-hook="SiwaRefreshList")
    assert html =~ ~s(phx-hook="SiwaReveal")
    assert html =~ ~s(phx-hook="MotionCount")
    assert html =~ ~s(class="siwa-toggle")
    assert html =~ ~s(id="siwa-tip-stats")
    assert html =~ ~s(id="siwa-tip-policies")
    assert html =~ ~s(id="siwa-tip-events")
  end
end
