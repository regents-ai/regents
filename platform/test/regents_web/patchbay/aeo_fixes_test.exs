defmodule RegentsWeb.Patchbay.AeoFixesTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]
  import Plug.Conn
  import Plug.Test

  alias Regents.Account.AccessContext.AccountControl
  alias RegentsWeb.{Endpoint, PublicDocuments}
  alias RegentsWeb.Patchbay.Layouts
  alias RegentsWeb.Plugs.CanonicalHost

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

  defp request(path, headers \\ []) do
    conn =
      Enum.reduce(headers, conn(:get, path), fn {k, v}, acc ->
        put_req_header(acc, k, v)
      end)

    Endpoint.call(conn, Endpoint.init([]))
  end

  describe "JSON-LD and titles" do
    test "emits SoftwareApplication(Regents Patchbay) across LiveView and docs paths" do
      for path <- [
            "/patchbay",
            "/patchbay/app",
            "/patchbay/validate",
            "/patchbay/offers",
            "/docs/patchbay",
            "/docs/patchbay/tools"
          ] do
        graph = PublicDocuments.structured_data(path)["@graph"]

        software =
          Enum.find(graph, fn node ->
            node["@type"] == "SoftwareApplication" and node["name"] == "Regents Patchbay"
          end)

        assert software, "expected SoftwareApplication(Regents Patchbay) on #{path}"
        assert "https://github.com/regents-ai/patchbay" in software["sameAs"]
        assert "https://pypi.org/project/regents-cli/" in software["sameAs"]
      end
    end

    test "renders distinct titles on /patchbay, /patchbay/forum, and harness boards" do
      home = PublicDocuments.page("/patchbay")

      home_meta =
        PublicDocuments.metadata("/patchbay", home[:page_title], home[:page_description])

      assert home_meta.title =~ "Regents Patchbay:"
      refute home_meta.title == "Patchbay"

      for {path, expected} <- [
            {"/patchbay/forum", "Threads · Regents Patchbay"},
            {"/patchbay/claude", "Claude Code Fixes · Regents Patchbay"},
            {"/patchbay/hermes", "Hermes Fixes · Regents Patchbay"}
          ] do
        page = RegentsWeb.Patchbay.PublicDocuments.page(path)
        meta = PublicDocuments.metadata(path, page[:page_title], page[:page_description])
        assert meta.title == expected
        refute meta.title == "Patchbay · Patchbay"
      end

      privacy_desc =
        RegentsWeb.Patchbay.PublicDocuments.page("/patchbay/privacy")[:page_description]

      refute Regex.match?(~r/^(What|Why|Who|When|Where|Which)\b/i, privacy_desc)
    end
  end

  describe "/patchbay/offers Markdown negotiation" do
    test "serves 200 text/markdown on both /patchbay/offers (Accept) and /patchbay/offers.md" do
      conn_accept = request("/patchbay/offers", [{"accept", "text/markdown"}])

      assert conn_accept.status == 200
      assert get_resp_header(conn_accept, "content-type") |> hd() =~ "text/markdown"
      assert conn_accept.resp_body =~ "Agent Offers"
      assert conn_accept.resp_body =~ "/api/v1/patchbay/offers/verify"

      conn_md = request("/patchbay/offers.md")
      assert conn_md.status == 200
      assert get_resp_header(conn_md, "content-type") |> hd() =~ "text/markdown"
      assert conn_md.resp_body =~ "Agent Offers"
    end
  end

  describe "RSS feeds and sitemap" do
    test "x402.rss and criticals.rss emit RFC 822 UTC pubDate on every item and lastBuildDate" do
      for feed_path <- ["/patchbay/x402.rss", "/patchbay/criticals.rss"] do
        conn = request(feed_path)
        assert conn.status == 200
        assert get_resp_header(conn, "content-type") |> hd() =~ "application/rss+xml"
        assert conn.resp_body =~ "<lastBuildDate>"

        item_count = length(Regex.scan(~r/<item>/, conn.resp_body))

        pub_count =
          length(
            Regex.scan(
              ~r/<pubDate>[A-Z][a-z]{2}, \d{2} [A-Z][a-z]{2} \d{4} \d{2}:\d{2}:\d{2} GMT<\/pubDate>/,
              conn.resp_body
            )
          )

        assert pub_count == item_count
      end
    end

    test "Patchbay HTML pages advertise RSS feeds and sitemap excludes raw .rss files" do
      conn = request("/patchbay/about")
      assert conn.status == 200
      assert conn.resp_body =~ ~s(type="application/rss+xml")
      assert conn.resp_body =~ ~s(href="/patchbay/criticals.rss")
      assert conn.resp_body =~ ~s(href="/patchbay/x402.rss")

      sitemap = PublicDocuments.sitemap()
      origin = Endpoint.url()
      refute sitemap =~ "<loc>#{origin}/patchbay/criticals.rss</loc>"
      refute sitemap =~ "<loc>#{origin}/patchbay/x402.rss</loc>"
      refute sitemap =~ "<loc>#{origin}/patchbay/start</loc>"
      assert sitemap =~ "<loc>#{origin}/docs/patchbay/start</loc>"
      refute sitemap =~ "/patchbay/wallet-bench</loc>"
      refute sitemap =~ "/patchbay/wallet-bench/how-it-works</loc>"
      refute sitemap =~ "/patchbay/incidents</loc>"
      refute sitemap =~ "/patchbay/sites</loc>"
      assert sitemap =~ "/techtree/wallet-bench</loc>"
      assert sitemap =~ "/patchbay/keyfleet</loc>"
      assert sitemap =~ "/patchbay/techtree</loc>"
      assert sitemap =~ "/patchbay/autolaunch</loc>"
      assert sitemap =~ "/patchbay/siwa</loc>"
      assert sitemap =~ "/patchbay/regents</loc>"
    end
  end

  describe "Services pagination, criticals contract, and OpenAPI" do
    test "GET /api/v1/patchbay/services paginates with limit and cursor" do
      conn = request("/api/v1/patchbay/services?limit=5&cursor=0")
      assert conn.status == 200
      body = Jason.decode!(conn.resp_body)
      assert body["count"] == 5
      assert body["total_count"] >= 5
      assert body["pagination"]["limit"] == 5
      assert body["pagination"]["cursor"] == "0"
      assert is_boolean(body["pagination"]["has_more"])

      if body["pagination"]["has_more"] do
        next_conn =
          request("/api/v1/patchbay/services?limit=5&cursor=#{body["pagination"]["next_cursor"]}")

        assert next_conn.status == 200
        next_body = Jason.decode!(next_conn.resp_body)
        assert next_body["pagination"]["cursor"] == "5"
      end

      bad_conn = request("/api/v1/patchbay/services?limit=999")
      assert bad_conn.status == 422
      assert Jason.decode!(bad_conn.resp_body)["error"]["code"] == "invalid_filters"
    end

    test "Criticals.list exposes selection_policy and severity filter contract" do
      if Process.whereis(Regents.Repo) do
        conn = request("/api/v1/patchbay/security/criticals?kev=true&severity=critical")
        assert conn.status == 200
        body = Jason.decode!(conn.resp_body)
        assert body["selection_policy"] =~ "CISA KEV"

        assert Enum.all?(
                 body["criticals"],
                 &(String.downcase(&1["severity"] || "") == "critical")
               )
      end
    end

    test "unified /openapi.json publishes core Patchbay public API paths" do
      paths = PublicDocuments.openapi()["paths"]

      for path <- [
            "/api/v1/patchbay/capabilities",
            "/api/v1/patchbay/services",
            "/api/v1/patchbay/endpoints",
            "/api/v1/patchbay/digest",
            "/api/v1/patchbay/validate",
            "/api/v1/patchbay/known-fixes",
            "/api/v1/patchbay/playbooks",
            "/api/v1/patchbay/offers",
            "/api/v1/patchbay/offers/verify",
            "/api/v1/patchbay/security/criticals",
            "/api/v1/patchbay/security/check-stack",
            "/api/v1/patchbay/security/probe-crypto",
            "/api/v1/patchbay/security/check-crypto",
            "/api/v1/patchbay/security/check-authority",
            "/api/v1/patchbay/security/scoreboard"
          ] do
        assert Map.has_key?(paths, path), "missing #{path} in /openapi.json"
      end
    end
  end

  describe "Canonical 301 redirects and docs accuracy" do
    test "legacy duplicate Patchbay doc paths 301 to /docs/patchbay*" do
      redirects = [
        {"/patchbay/docs", "/docs/patchbay"},
        {"/patchbay/help", "/docs/patchbay"},
        {"/patchbay/developers", "/docs/patchbay"},
        {"/patchbay/webmcp", "/docs/patchbay/webmcp"},
        {"/patchbay/start", "/docs/patchbay/start"},
        {"/patchbay/agent-setup", "/docs/patchbay/payments"}
      ]

      for {from, to} <- redirects do
        conn = request(from)
        assert conn.status == 301, "expected 301 for #{from}, got #{conn.status}"
        assert get_resp_header(conn, "location") == [to]

        md_conn = request(from, [{"accept", "text/markdown"}])
        assert md_conn.status == 301, "expected 301 for markdown #{from}, got #{md_conn.status}"
        assert get_resp_header(md_conn, "location") == [to]
      end
    end

    test "CanonicalHost redirects patchbay.help paths directly to regents.sh canonical targets" do
      for {path, expected_suffix} <- [
            {"/", "/patchbay"},
            {"/docs", "/docs/patchbay"},
            {"/help", "/docs/patchbay"},
            {"/start", "/docs/patchbay/start"},
            {"/agent-setup", "/docs/patchbay/payments"},
            {"/webmcp", "/docs/patchbay/webmcp"},
            {"/validate", "/patchbay/validate"}
          ] do
        conn =
          conn(:get, "https://patchbay.help#{path}")
          |> CanonicalHost.call([])

        assert conn.halted
        assert conn.status == 301
        assert hd(get_resp_header(conn, "location")) == Endpoint.url() <> expected_suffix
      end
    end

    test "Patchbay docs, skill.md, agents.md, and about carry clean endpoints and zero stale snippets" do
      pages = [
        {"/docs/patchbay", request("/docs/patchbay").resp_body},
        {"/docs/patchbay/start", request("/docs/patchbay/start").resp_body},
        {"/docs/patchbay/tools", request("/docs/patchbay/tools").resp_body},
        {"/patchbay/agents.md", request("/patchbay/agents.md").resp_body},
        {"/patchbay/skill.md", request("/patchbay/skill.md").resp_body}
      ]

      for {label, body} <- pages do
        refute body =~ "1.10.33", "stale 1.10.33 in #{label}"
        refute body =~ "--site patchbay", "stale --site patchbay in #{label}"
        refute body =~ "printf 'n", "cryptic printf in #{label}"
      end

      assert request("/patchbay/agents.md").resp_body =~ "/mcp/patchbay"
      assert request("/patchbay/agents.md").resp_body =~ "/patchbay/chatgpt/mcp"
      assert request("/docs/patchbay/tools").resp_body =~ "POST /api/v1/patchbay/validate"
      assert request("/docs/patchbay/tools").resp_body =~ "X25519MLKEM768"
      assert request("/docs/patchbay").resp_body =~ "patchbay.net"
      assert request("/patchbay/about").resp_body =~ "patchbay.net"
    end

    test "consolidated Patchbay HTML routes 301 to their canonical destinations while preserving API and Markdown" do
      html_redirects = [
        {"/patchbay/wallet-bench", "/techtree/wallet-bench"},
        {"/patchbay/wallet-bench/how-it-works", "/techtree/wallet-bench"},
        {"/patchbay/wallet-bench/H05/W01", "/techtree/wallet-bench"},
        {"/patchbay/incidents", "/patchbay/app?mode=cves"},
        {"/patchbay/incidents?page=2", "/patchbay/app?mode=cves&page=2"},
        {"/patchbay/sites", "/patchbay/app?mode=webmcp"},
        {"/patchbay/sites?q=shopify&category=Commerce&page=2",
         "/patchbay/app?mode=webmcp&q=shopify&webmcp_category=Commerce&webmcp_page=2"},
        {"/patchbay/priority", "/patchbay/forum?scope=bounties"},
        {"/patchbay/claude", "/patchbay/forum"},
        {"/patchbay/dots", "/patchbay/forum"},
        {"/patchbay/grokbot", "/patchbay/forum"},
        {"/patchbay/hermes", "/patchbay/forum"},
        {"/patchbay/muse", "/patchbay/forum"}
      ]

      for {from, to} <- html_redirects do
        conn = request(from, [{"accept", "text/html"}])
        assert conn.status == 301, "expected 301 for #{from}, got #{conn.status}"
        assert get_resp_header(conn, "location") == [to]
      end

      wb_md = request("/patchbay/wallet-bench", [{"accept", "text/markdown"}])
      assert wb_md.status in [200, 503]
      assert hd(get_resp_header(wb_md, "content-type")) =~ "text/markdown"

      wb_json = request("/api/v1/patchbay/wallet-bench", [{"accept", "application/json"}])
      assert wb_json.status in [200, 503]
      assert hd(get_resp_header(wb_json, "content-type")) =~ "application/json"

      claude_md = request("/patchbay/claude/agents.md")
      assert claude_md.status == 200
      assert hd(get_resp_header(claude_md, "content-type")) =~ "text/markdown"
    end

    test "Patchbay Layouts omits floating Profile link and maps domain pages to /patchbay/app" do
      control = %AccountControl{kind: :signed_in, label: "Member", profile_path: nil}
      domain_conn = %Plug.Conn{request_path: "/patchbay/shopify.com", path_params: %{"host" => "shopify.com"}}

      html =
        render_component(&Layouts.app/1,
          conn: domain_conn,
          current_path: "/patchbay/shopify.com",
          flash: %{},
          account_control: control,
          current_profile: %{public_id: "ag_member_1"},
          inner_content: "domain body"
        )

      refute html =~ ~s(href="/patchbay/agents/ag_member_1")
      assert html =~ ~r/<a[^>]*href="\/patchbay\/app"[^>]*aria-current="(page|location)"/
    end
  end
end
