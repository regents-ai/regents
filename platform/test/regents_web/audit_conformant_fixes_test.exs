defmodule RegentsWeb.AuditConformantFixesTest do
  use ExUnit.Case, async: false
  import Phoenix.LiveViewTest, only: [render_component: 2]
  import Plug.Conn
  import Plug.Test

  alias Regents.Patchbay.Probes.{CatalogStore, CatalogWatch}
  alias Regents.Patchbay.TelemetryBoard
  alias RegentsWeb.Account.AgentBodyReader
  alias RegentsWeb.Autolaunch.AccountAnswer
  alias RegentsWeb.Cloak.CloakLive
  alias RegentsWeb.Endpoint
  alias RegentsWeb.Keyfleet.ProposalsLive
  alias RegentsWeb.MarketingProductLive
  alias RegentsWeb.Plugs.LaunchGate
  alias RegentsWeb.PublicPagesController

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

  describe "OAuth and MCP cutover 308 redirects" do
    test "Keyfleet and Techtree /oauth/* redirects return 308 and preserve OAuth query parameters" do
      query =
        "client_id=test-client&state=xyz123&code_challenge=abc&code_challenge_method=S256"

      for {prefix, idx} <- Enum.with_index(["/keyfleet", "/techtree"], 1) do
        conn =
          %{conn(:get, "#{prefix}/oauth/authorize?#{query}") | remote_ip: {10, 248, 1, idx}}
          |> Endpoint.call(Endpoint.init([]))

        assert conn.status == 308
        assert get_resp_header(conn, "location") == ["/oauth/authorize?#{query}"]
      end

      clean_conn =
        %{conn(:post, "/keyfleet/oauth/token") | remote_ip: {10, 248, 1, 3}}
        |> Endpoint.call(Endpoint.init([]))

      assert clean_conn.status == 308
      assert get_resp_header(clean_conn, "location") == ["/oauth/token"]
    end

    test "DELETE /<product>/mcp returns 308 permanent redirect to /mcp preserving query" do
      for {product, idx} <- Enum.with_index(~w(autolaunch keyfleet patchbay techtree), 1) do
        conn =
          %{conn(:delete, "/#{product}/mcp?session=s1") | remote_ip: {10, 248, 2, idx}}
          |> Endpoint.call(Endpoint.init([]))

        assert conn.status == 308
        assert get_resp_header(conn, "location") == ["/mcp?session=s1"]
      end
    end
  end

  describe "LaunchGate and PublicPagesController public routes" do
    test "LaunchGate allows /cloak/download/mac and /contact even when app surfaces are closed" do
      prev = Application.fetch_env!(:regents, :app_surfaces)
      Application.put_env(:regents, :app_surfaces, false)

      on_exit(fn -> Application.put_env(:regents, :app_surfaces, prev) end)

      for path <- ["/cloak/download", "/cloak/download/mac", "/contact"] do
        conn =
          conn(:get, path)
          |> fetch_query_params()
          |> Phoenix.Controller.put_format("html")
          |> LaunchGate.call(LaunchGate.init([]))

        refute conn.halted
      end

      gated =
        conn(:get, "/app")
        |> fetch_query_params()
        |> Phoenix.Controller.put_format("html")
        |> LaunchGate.call(LaunchGate.init([]))

      assert gated.halted
      assert gated.status == 503
    end

    test "PublicPagesController serves docs-cutover via read_page/1 and /api/v1/pages/docs-cutover" do
      assert "docs-cutover" in PublicPagesController.page_names()

      assert {:ok, %{page: "docs-cutover", path: "/docs/cutover", markdown: md}} =
               PublicPagesController.read_page("docs-cutover")

      assert is_binary(md) and byte_size(md) > 50

      conn =
        %{conn(:get, "/api/v1/pages/docs-cutover") | remote_ip: {10, 248, 3, 1}}
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 200
      body = Jason.decode!(conn.resp_body)
      assert body["page"] == "docs-cutover"
      assert body["path"] == "/docs/cutover"
    end
  end

  describe "AgentBodyReader Keyfleet notebook create limit" do
    test "accepts 25 KiB signed payloads on Keyfleet notebook create route" do
      payload = Jason.encode!(%{title: "bench", code: String.duplicate("x = 1\n", 4_200)})
      assert byte_size(payload) > 8_192 and byte_size(payload) < 64 * 1024

      conn =
        conn(
          :post,
          "/api/v1/keyfleet/agent/fleets/test-fleet/projects/p1/notebooks/create",
          payload
        )
        |> put_req_header("content-type", "application/json")

      assert {:ok, ^payload, _conn} = AgentBodyReader.read_body(conn, [])
    end
  end

  describe "Cloak download release snapshot freeze" do
    test "CloakLive.download/1 pins DMG URL and SHA-256 to the passed checksums snapshot" do
      frozen_sha = String.duplicate("b", 64)

      frozen = %{
        tag: "0.3.9-999",
        release: "0.3.9",
        dmg_filename: "Regents-Cloak-0.3.9-999.dmg",
        dmg_sha256: frozen_sha,
        dmg_url:
          "https://github.com/regents-ai/cloak/releases/download/0.3.9-999/Regents-Cloak-0.3.9-999.dmg",
        sums_url:
          "https://github.com/regents-ai/cloak/releases/download/0.3.9-999/SHA256SUMS.txt",
        release_url: "https://github.com/regents-ai/cloak/releases/tag/0.3.9-999",
        team_id: "367G3Z7G3J"
      }

      html =
        render_component(&CloakLive.download/1,
          subscribe_status: :idle,
          subscribe_error: nil,
          subscribe_email: "",
          release_tag: frozen.tag,
          checksums: frozen
        )

      assert html =~ frozen.dmg_url
      assert html =~ frozen_sha
    end

    test "MarketingProductLive ignores async release updates on :cloak_download" do
      frozen = %{tag: "0.3.9-999", dmg_sha256: String.duplicate("c", 64)}

      socket = %Phoenix.LiveView.Socket{
        assigns: %{
          __changed__: %{},
          product: :cloak_download,
          async_gens: %{cloak_latest_release: 1},
          cloak_checksums: frozen,
          cloak_release_tag: frozen.tag
        }
      }

      assert {:noreply, updated} =
               MarketingProductLive.handle_async(
                 {:cloak_latest_release, 1},
                 {:ok, {:ok, %{tag: "0.9.0-1"}}},
                 socket
               )

      assert updated.assigns.cloak_checksums == frozen
      assert updated.assigns.cloak_release_tag == "0.3.9-999"
    end
  end

  describe "Keyfleet proposals voting contract link and catching-up state" do
    test "list hides empty state while catching up and links to voting contract" do
      fleet = hd(Regents.Keyfleet.Fleets.catalog())
      votes_address = "0x1111111111111111111111111111111111111111"

      base_page = %{
        fleet_id: fleet.id,
        fleet_name: fleet.name,
        deployed?: true,
        chain_id: 8453,
        votes_address: votes_address,
        catching_up?: true,
        proposals: [],
        first_page?: true,
        older: nil,
        propose: %{assets: [%{address: "0x0000000000000000000000000000000000000000", name: "ETH"}]}
      }

      catching_up_html =
        render_component(&ProposalsLive.list/1,
          page: base_page,
          actor: nil,
          lease: nil,
          client_tag: "test"
        )

      assert catching_up_html =~ "Voting contract"
      assert catching_up_html =~ "The proposal index is catching up."
      refute catching_up_html =~ "No proposals yet."

      fresh_html =
        render_component(&ProposalsLive.list/1,
          page: %{base_page | catching_up?: false},
          actor: nil,
          lease: nil,
          client_tag: "test"
        )

      assert fresh_html =~ "Voting contract"
      assert fresh_html =~ "No proposals yet."
    end

    test "missing detail shows catching-up notice and voting contract link" do
      fleet = hd(Regents.Keyfleet.Fleets.catalog())
      votes_address = "0x2222222222222222222222222222222222222222"

      html =
        render_component(&ProposalsLive.detail/1,
          page: %{
            fleet_id: fleet.id,
            fleet_name: fleet.name,
            deployed?: true,
            chain_id: 8453,
            votes_address: votes_address,
            catching_up?: true,
            number: 42,
            proposal: nil
          },
          actor: nil,
          lease: nil,
          client_tag: "test"
        )

      assert html =~ "Voting contract"
      assert html =~ "The proposal index is catching up."
      assert html =~ "Proposal 42 is missing from the site’s index."
    end
  end

  describe "Autolaunch AccountAnswer partial-chain resilience and Ash code interface" do
    test "exposes Ash domain code interface list_agent_wallet_bid_positions/2" do
      Code.ensure_loaded!(Regents.Autolaunch)
      assert function_exported?(Regents.Autolaunch, :list_agent_wallet_bid_positions, 2)
    end

    test "returns partial healthy results when Robinhood times out and 503 only if all fail" do
      assert {:ok, %{data: data}} =
               AccountAnswer.combine_wallet_positions(
                 {:ok, {:ok, []}},
                 {:exit, :timeout},
                 {:ok, {:ok, []}}
               )

      assert data.partial == true

      assert data.chain_status == %{
               base: "ok",
               robinhood: "unavailable",
               tokens: "ok"
             }

      assert {:ok, %{data: full}} =
               AccountAnswer.combine_wallet_positions(
                 {:ok, {:ok, []}},
                 {:ok, {:ok, []}},
                 {:ok, {:ok, []}}
               )

      assert full.partial == false
      assert full.chain_status == %{base: "ok", robinhood: "ok", tokens: "ok"}

      assert {:error, %{status: :service_unavailable, code: "chain_unavailable"}} =
               AccountAnswer.combine_wallet_positions(
                 {:ok, {:error, :rpc_down}},
                 {:exit, :timeout},
                 {:ok, {:error, :rpc_down}}
               )
    end
  end

  describe "Patchbay CatalogStore staleness, CatalogWatch timeouts, and TelemetryBoard refresh" do
    test "CatalogStore.expire_if_stale/2 expires readings older than 45 minutes" do
      now = ~U[2026-11-30 12:00:00Z]
      fresh = %{status: "healthy", checked_at: "2026-11-30T11:30:00Z"}
      stale = %{status: "healthy", checked_at: "2026-11-30T11:10:00Z"}
      unchecked = %{status: "unchecked", checked_at: nil}

      assert %{status: "healthy", stale?: false} = CatalogStore.expire_if_stale(fresh, now)
      assert %{status: "stale", stale?: true} = CatalogStore.expire_if_stale(stale, now)
      assert %{status: "unchecked", stale?: false} = CatalogStore.expire_if_stale(unchecked, now)
    end

    test "CatalogWatch.collect_snapshots/3 records failing timeout snapshots instead of dropping them" do
      services = [
        %{"slug" => "fast-svc", "probe_mode" => "discovery_200"},
        %{"slug" => "slow-svc", "probe_mode" => "payment_402"}
      ]

      prober = fn
        %{"slug" => "fast-svc"} ->
          {"fast-svc", %{status: "healthy", mode: "discovery_200"}}

        %{"slug" => "slow-svc"} ->
          Process.sleep(500)
          {"slow-svc", %{status: "healthy", mode: "payment_402"}}
      end

      snapshots = CatalogWatch.collect_snapshots(services, prober, timeout: 40)

      assert snapshots["fast-svc"].status == "healthy"
      assert snapshots["slow-svc"].status == "failing"
      assert snapshots["slow-svc"].browser_ready == false
      assert "probe_timeout" in snapshots["slow-svc"].failing_checks
    end

    test "CatalogWatch.build_payment_snapshot/1 marks passing 402 with failed CORS preflight as degraded" do
      base_result = %{
        status: 402,
        verdict: :pass,
        latency_ms: 85,
        detected_protocols: ["x402"],
        checks: [%{level: :warn, code: "cors_preflight_failed"}],
        checked_at: "2026-11-30T12:00:00Z"
      }

      blocked =
        CatalogWatch.build_payment_snapshot(
          Map.put(base_result, :cors, %{tested?: true, preflight_ok: false})
        )

      assert blocked.status == "degraded"
      assert blocked.protocol_status == "pass"
      assert blocked.browser_ready == false

      ready =
        CatalogWatch.build_payment_snapshot(
          Map.put(base_result, :cors, %{tested?: true, preflight_ok: true})
        )

      assert ready.status == "healthy"
      assert ready.browser_ready == true
    end

    test "TelemetryBoard.refresh_commerce/1 updates commerce fields without touching DB-backed sections" do
      sentinel_cves = [%{id: "cve-1"}]
      sentinel_bounties = [%{id: "bounty-1"}]

      snap = %{
        kpis: %{open_bounties_count: 1},
        charts: %{criticals: [:keep], commerce: [], wallets: [:keep_w]},
        leaderboards: %{criticals: sentinel_cves, services: [], solvers: [:keep_s]},
        cves: sentinel_cves,
        incidents: [:keep_inc],
        bounties: sentinel_bounties
      }

      refreshed = TelemetryBoard.refresh_commerce(snap)

      assert refreshed.cves == sentinel_cves
      assert refreshed.bounties == sentinel_bounties
      assert refreshed.incidents == [:keep_inc]
      assert refreshed.charts.criticals == [:keep]
      assert refreshed.charts.wallets == [:keep_w]
      assert refreshed.leaderboards.solvers == [:keep_s]
      assert refreshed.kpis.open_bounties_count == 1
      assert is_integer(refreshed.kpis.commerce_services) and refreshed.kpis.commerce_services > 0
      assert length(refreshed.leaderboards.services) > 0
    end
  end
end
