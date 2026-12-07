defmodule RegentsWeb.AgentReadinessRoutesTest do
  use ExUnit.Case, async: false
  import Phoenix.LiveViewTest, only: [render_component: 2]
  import Plug.Conn
  import Plug.Test

  alias RegentsWeb.Endpoint
  alias RegentsWeb.Patchbay.{AppDashboard, KnownFixMD, WalletBenchController, WalletBenchMD}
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

  describe "Markdown content negotiation across major public routes" do
    test "all major marketing, content, and app routes return 200 text/markdown with Vary: Accept" do
      routes = [
        "/",
        "/cloak",
        "/cloak/download",
        "/cloak/download/mac",
        "/cloak/install",
        "/articles",
        "/paper-pro-daily",
        "/literature",
        "/stake",
        "/redeem",
        "/redeem/gallery",
        "/autolaunch/auctions",
        "/autolaunch/tokens",
        "/autolaunch/stocks",
        "/keyfleet/app",
        "/keyfleet/classic/1",
        "/keyfleet/activate",
        "/keyfleet/personal",
        "/keyfleet/trading",
        "/patchbay/app",
        "/techtree/app",
        "/techtree/formal"
      ]

      for path <- routes do
        conn =
          conn(:get, path)
          |> put_req_header("accept", "text/markdown")
          |> Endpoint.call(Endpoint.init([]))

        assert conn.status == 200, "expected 200 for #{path}, got #{conn.status}"

        assert [content_type | _] = get_resp_header(conn, "content-type")
        assert String.starts_with?(content_type, "text/markdown")

        assert conn
               |> get_resp_header("vary")
               |> Enum.any?(&String.contains?(String.downcase(&1), "accept"))

        assert byte_size(conn.resp_body) > 100
      end
    end
  end

  describe "Patchbay KnownFixController HTML, Markdown, and JSON negotiation" do
    test "GET /patchbay/known-fixes returns 200 HTML for default */* and 200 Markdown for text/markdown" do
      html_conn =
        conn(:get, "/patchbay/known-fixes")
        |> put_req_header("accept", "*/*")
        |> Endpoint.call(Endpoint.init([]))

      assert html_conn.status == 200
      assert [ct | _] = get_resp_header(html_conn, "content-type")
      assert String.starts_with?(ct, "text/html")

      md_conn =
        conn(:get, "/patchbay/known-fixes")
        |> put_req_header("accept", "text/markdown")
        |> Endpoint.call(Endpoint.init([]))

      assert md_conn.status == 200
      assert [md_ct | _] = get_resp_header(md_conn, "content-type")
      assert String.starts_with?(md_ct, "text/markdown")
      assert md_conn.resp_body =~ "# Patchbay Known Fixes"

      json_conn =
        conn(:get, "/api/v1/patchbay/known-fixes")
        |> put_req_header("accept", "application/json")
        |> Endpoint.call(Endpoint.init([]))

      assert json_conn.status == 422
    end

    test "KnownFixMD.show/1 and GET /patchbay/known-fixes/:id render structured Markdown" do
      fix = hd(Regents.Patchbay.Assist.KnownFixes.all())
      md = KnownFixMD.show(%{fix: fix, reports: %{worked: 3, did_not_work: 0}})
      assert md =~ "# "
      assert md =~ fix.id
      assert md =~ "## Steps"

      show_conn =
        conn(:get, "/patchbay/known-fixes/#{fix.id}")
        |> put_req_header("accept", "text/markdown")
        |> Endpoint.call(Endpoint.init([]))

      assert show_conn.status == 200
      assert show_conn.resp_body =~ fix.id
    end
  end

  describe "Patchbay WalletBenchController Markdown view" do
    test "WalletBenchController configures md view and WalletBenchMD uses /patchbay links" do
      conn =
        conn(:get, "/patchbay/wallet-bench")
        |> put_req_header("accept", "text/markdown")
        |> Endpoint.call(Endpoint.init([]))

      # Without a live DB/Board warmup the controller gracefully returns 503 Markdown, never 500.
      assert conn.status in [200, 503]
      assert [ct | _] = get_resp_header(conn, "content-type")
      assert String.starts_with?(ct, "text/markdown")

      rendered =
        WalletBenchMD.index(%{
          read: %{at: DateTime.utc_now(), degraded?: false},
          matrix: %{filters: %{}, options: %{}, grids: [], wallets: [], notes: %{}}
        })

      assert rendered =~ "/patchbay/wallet-bench/how-it-works"
      refute rendered =~ "](/wallet-bench/how-it-works)"
      assert Code.ensure_loaded?(WalletBenchController)
    end
  end

  describe "Patchbay AppDashboard semantic H1, site_type, and OpenAPI lifecycle" do
    test "AppDashboard.topbar renders an H1 element" do
      html =
        render_component(&AppDashboard.topbar/1,
          mode: "x402",
          snap: %{kpis: %{}}
        )

      assert html =~ ~r/<h1[^>]*class="pbt-topbar__title"[^>]*>Patchbay<\/h1>/
    end

    test "PublicDocuments.site_type/1 classifies newer app and content routes accurately" do
      assert PublicDocuments.site_type("/patchbay/known-fixes") == "app"
      assert PublicDocuments.site_type("/patchbay/wallet-bench") == "app"
      assert PublicDocuments.site_type("/patchbay/incidents") == "content"
      assert PublicDocuments.site_type("/keyfleet/opportunities") == "app"
      assert PublicDocuments.site_type("/keyfleet/classic/1") == "app"
      assert PublicDocuments.site_type("/keyfleet/personal") == "app"
      assert PublicDocuments.site_type("/keyfleet/trading") == "app"
      assert PublicDocuments.site_type("/techtree/wallet-bench") == "app"
      assert PublicDocuments.site_type("/techtree/formal") == "app"
    end

    test "PublicDocuments.openapi/0 includes x-api-lifecycle metadata" do
      spec = PublicDocuments.openapi()
      assert spec["x-api-lifecycle"]["current_major_version"] == "v1"

      assert spec["x-api-lifecycle"]["deprecation_policy_url"] =~
               "/docs#versioning-and-deprecation"
    end
  end
end
