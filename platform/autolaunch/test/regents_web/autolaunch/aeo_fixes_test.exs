defmodule RegentsWeb.Autolaunch.AeoFixesTest do
  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias RegentsWeb.{Endpoint, PublicDocuments}
  alias RegentsWeb.Autolaunch.PublicDocuments, as: AutolaunchDocuments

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

  setup do
    for {key, value} <- [
          autolaunch_base_deployment:
            Application.app_dir(:regents, "priv/autolaunch/deployment/base.json"),
          autolaunch_robinhood_deployment:
            Application.app_dir(:regents, "priv/autolaunch/deployment/robinhood.json"),
          autolaunch_base_covered_calls_deployment:
            Application.app_dir(:regents, "priv/autolaunch/deployment/covered-calls.json"),
          earn: :on,
          covered_calls: :on,
          exposure: :on
        ] do
      previous = Application.fetch_env(:regents, key)
      Application.put_env(:regents, key, value)

      on_exit(fn ->
        case previous do
          {:ok, old} -> Application.put_env(:regents, key, old)
          :error -> Application.delete_env(:regents, key)
        end
      end)
    end

    :ok
  end

  defp unique_ip do
    n = System.unique_integer([:positive])
    {10, 247, rem(div(n, 250), 250), rem(n, 250) + 1}
  end

  defp call_get(path, headers \\ []) do
    conn =
      Enum.reduce(headers, %{conn(:get, path) | remote_ip: unique_ip()}, fn {k, v}, acc ->
        put_req_header(acc, k, v)
      end)

    Endpoint.call(conn, Endpoint.init([]))
  end

  describe "P0 #1: Markdown negotiation across all 10 core Autolaunch routes" do
    test "Accept: text/markdown returns rich 200 text/markdown with unified Vary header" do
      routes = [
        "/autolaunch/app",
        "/autolaunch/how-it-works",
        "/autolaunch/stock/covered-call",
        "/autolaunch/stock/isolated-afters",
        "/autolaunch/blog",
        "/autolaunch/trade",
        "/autolaunch/earn",
        "/autolaunch/stocks",
        "/autolaunch/auctions",
        "/autolaunch/tokens"
      ]

      for path <- routes do
        conn = call_get(path, [{"accept", "text/markdown"}])

        assert conn.status == 200, "Expected 200 text/markdown on #{path}, got #{conn.status}"
        assert [ct | _] = get_resp_header(conn, "content-type")
        assert String.starts_with?(ct, "text/markdown"), "Expected text/markdown on #{path}"

        assert [vary] = get_resp_header(conn, "vary")
        vary_down = String.downcase(vary)
        assert String.contains?(vary_down, "accept"), "Missing Accept in Vary on #{path}"

        assert String.contains?(vary_down, "accept-encoding"),
               "Missing Accept-Encoding in Vary on #{path}"

        assert byte_size(conn.resp_body) > 700,
               "Expected complete Markdown (> 700B) on #{path}, got #{byte_size(conn.resp_body)}B"
      end
    end
  end

  describe "P0 #2: RSS 2.0 <pubDate> and JSON Feed date_published coverage" do
    test "every <item> in /autolaunch/feed.xml has an RFC 822 UTC <pubDate> and <lastBuildDate>" do
      conn = call_get("/autolaunch/feed.xml")
      assert conn.status == 200
      assert [ct | _] = get_resp_header(conn, "content-type")
      assert String.starts_with?(ct, "application/rss+xml")
      assert conn.resp_body =~ "<lastBuildDate>"

      items = Regex.scan(~r/<item>.*?<\/item>/s, conn.resp_body) |> List.flatten()
      assert items != []

      for item <- items do
        assert item =~
                 ~r/<pubDate>[A-Z][a-z]{2}, \d{2} [A-Z][a-z]{2} \d{4} \d{2}:\d{2}:\d{2} (GMT|\+0000)<\/pubDate>/,
               "Missing valid RFC 822 UTC <pubDate> in RSS item: #{String.slice(item, 0, 200)}"
      end
    end

    test "every item in /api/v1/autolaunch/feed.json includes date_published" do
      conn = call_get("/api/v1/autolaunch/feed.json")
      assert conn.status == 200
      payload = Jason.decode!(conn.resp_body)
      assert is_list(payload["items"]) and payload["items"] != []

      for item <- payload["items"] do
        assert is_binary(item["date_published"]),
               "Missing date_published in JSON feed item #{inspect(item["id"])}"

        assert {:ok, _dt, 0} = DateTime.from_iso8601(item["date_published"])
      end
    end

    test "static catalog items carry the committed catalog date, never the request time" do
      catalog_date = RegentsWeb.Autolaunch.SyndicationController.catalog_published_at()
      payload = call_get("/api/v1/autolaunch/feed.json").resp_body |> Jason.decode!()

      static =
        Enum.filter(payload["items"], fn item ->
          Enum.any?(item["tags"], &(&1 in ["Stock", "Earn", "Automation"])) and
            not String.contains?(item["id"] || "", "#yield-")
        end)

      assert static != []
      assert Enum.all?(static, &(&1["date_published"] == catalog_date))

      rss = call_get("/autolaunch/feed.xml").resp_body

      static_rss_dates =
        ~r/<item><guid[^>]*>([^<]+)<\/guid>.*?<pubDate>([^<]+)<\/pubDate>(.*?)<\/item>/s
        |> Regex.scan(rss, capture: :all_but_first)
        |> Enum.filter(fn [guid, _date, categories] ->
          categories =~ ~r/<category>(Stock|Earn|Automation)<\/category>/ and
            not String.contains?(guid, "#yield-")
        end)
        |> Enum.map(&Enum.at(&1, 1))

      assert static_rss_dates != []
      assert Enum.uniq(static_rss_dates) == ["Mon, 30 Nov 2026 00:00:00 +0000"]
    end
  end

  describe "P0 #3: SoftwareApplication JSON-LD, clean titles, and full landing coverage" do
    test "Autolaunch pages emit SoftwareApplication(Regents Autolaunch) JSON-LD" do
      for path <- [
            "/autolaunch",
            "/autolaunch/app",
            "/autolaunch/stock/covered-call",
            "/autolaunch/earn",
            "/autolaunch/trade",
            "/docs/autolaunch"
          ] do
        graph = PublicDocuments.structured_data_for(path)["@graph"]
        app = Enum.find(graph, &(&1["@type"] == "SoftwareApplication"))
        assert is_map(app), "Missing SoftwareApplication JSON-LD for #{path}"
        assert app["name"] == "Regents Autolaunch"
        assert "Autolaunch" in app["alternateName"]
        assert "https://github.com/regents-ai/regents/tree/main/platform/autolaunch" in app["sameAs"]
        assert "https://pypi.org/project/regents-cli/" in app["sameAs"]
        assert app["@id"] == Endpoint.url() <> "/autolaunch#software"
        assert app["applicationCategory"] == "FinanceApplication"
        assert app["operatingSystem"] == "Web, macOS, Linux"
        assert app["isAccessibleForFree"] == true
        assert app["softwareHelp"] == Endpoint.url() <> "/docs/autolaunch"
        assert Enum.all?(app["offers"], &(&1["price"] == "0" and &1["priceCurrency"] == "USD"))

        assert Enum.count(graph, &(&1["@type"] == "SoftwareApplication")) == 1
      end
    end

    test "/autolaunch and /autolaunch/app titles follow Product / Product · Subroute format with no duplication" do
      home = call_get("/autolaunch", [{"accept", "text/html"}])
      assert home.status == 200

      vary = home |> get_resp_header("vary") |> Enum.join(", ") |> String.downcase()
      assert vary =~ "accept" and vary =~ "accept-encoding"

      assert home.resp_body =~ ~s(<title data-prefix="">Autolaunch</title>)

      assert home.resp_body =~ ~s("@type":"SoftwareApplication")
      assert home.resp_body =~ "Isolated After-Hours"
      assert home.resp_body =~ "Multi-Protocol Earn"
      assert home.resp_body =~ "Robinhood"

      app_page = AutolaunchDocuments.page("/autolaunch/app")

      assert app_page[:page_title] == "App"

      app_meta =
        PublicDocuments.metadata(
          "/autolaunch/app",
          app_page[:page_title],
          app_page[:page_description]
        )

      assert app_meta.title == "Autolaunch · App"
      assert app_meta.prefix == "Autolaunch · "

      surfaces =
        home.resp_body
        |> Floki.parse_document!()
        |> Floki.find("#surfaces a.go")
        |> Floki.attribute("href")

      for href <- [
            "/autolaunch/trade",
            "/autolaunch/stocks",
            "/autolaunch/stock/covered-call",
            "/autolaunch/earn",
            "/autolaunch/auctions",
            "/autolaunch/stock/isolated-afters",
            "/docs/autolaunch",
            "/autolaunch/feed.xml",
            "/api/v1/autolaunch/stream"
          ] do
        assert href in surfaces, "Missing #{href} in the /autolaunch surfaces section"
      end

      assert home.resp_body =~ "new v1 series are paused while v2 is built"
      refute home.resp_body =~ ~s(href="/autolaunch/docs")

      about = AutolaunchDocuments.document("/autolaunch/about").markdown
      assert about =~ "Isolated After-Hours"
      assert about =~ "Multi-Protocol Earn"
      assert about =~ "Base ↔ Robinhood"

      doc = Floki.parse_document!(home.resp_body)

      subbar_hrefs =
        doc
        |> Floki.find(".subbar__links a:not(.subbar__icon)")
        |> Floki.attribute("href")

      assert subbar_hrefs == [
               "/autolaunch/app",
               "/autolaunch/trade",
               "/autolaunch/earn",
               "/autolaunch/portfolio",
               "/docs/autolaunch"
             ]

      assert Floki.attribute(Floki.find(doc, "#autolaunch-hero-actions a.btn--brand"), "href") ==
               [
                 "/autolaunch/app"
               ]

      # Gated Covered Calls and After-Hours cards hide cleanly when disabled so visitors never hit 404s.
      Application.put_env(:regents, :covered_calls, :off)
      Application.put_env(:regents, :exposure, :off)

      gated = call_get("/autolaunch", [{"accept", "text/html"}])
      assert gated.status == 200

      gated_surfaces =
        gated.resp_body
        |> Floki.parse_document!()
        |> Floki.find("#surfaces a.go")
        |> Floki.attribute("href")

      refute "/autolaunch/stock/covered-call" in gated_surfaces
      refute "/autolaunch/stock/isolated-afters" in gated_surfaces
    end
  end

  describe "P0 #4: Sitemap includes all public Autolaunch routes with <lastmod>" do
    test "sitemap.xml contains every indexable Autolaunch product, blog, and agent guide route" do
      sitemap = PublicDocuments.sitemap()

      for expected <- [
            "/autolaunch/stock/covered-call",
            "/autolaunch/stock/isolated-afters",
            "/autolaunch/how-it-works",
            "/autolaunch/blog",
            "/autolaunch/convert",
            "/autolaunch/regent",
            "/autolaunch/changelog",
            "/autolaunch/agents/claude-code",
            "/autolaunch/agents/codex",
            "/autolaunch/agents/hermes",
            "/autolaunch/trade",
            "/autolaunch/earn",
            "/autolaunch/stocks",
            "/autolaunch/feed.xml"
          ] do
        assert sitemap =~ "#{expected}</loc>", "Missing #{expected} in sitemap.xml"
      end

      refute sitemap =~ "/autolaunch/upcoming</loc>"
      refute sitemap =~ "/autolaunch/docs</loc>"
    end
  end

  describe "P1 #5: Step 7 docs parity, capabilities.json, public ABIs, and changelog" do
    test "docs and agents.md document scoped /mcp/autolaunch, CLI setup, 8 Covered Call & Earn tools, and live SSE" do
      docs_overview = call_get("/docs/autolaunch", [{"accept", "text/markdown"}]).resp_body
      docs_agents = call_get("/docs/autolaunch/agents", [{"accept", "text/markdown"}]).resp_body
      docs_ref = call_get("/docs/autolaunch/reference", [{"accept", "text/markdown"}]).resp_body
      agents_md = call_get("/autolaunch/agents.md", [{"accept", "text/markdown"}]).resp_body

      for {label, body} <- [
            {"/docs/autolaunch", docs_overview},
            {"/docs/autolaunch/agents", docs_agents},
            {"/docs/autolaunch/reference", docs_ref},
            {"/autolaunch/agents.md", agents_md}
          ] do
        assert body =~ "/mcp/autolaunch", "Missing scoped /mcp/autolaunch in #{label}"

        assert body =~ "claude mcp add --transport http autolaunch",
               "Missing claude mcp add in #{label}"

        assert body =~ "regents pair --json", "Missing pairing command in #{label}"
        assert body =~ "/api/v1/autolaunch/stream", "Missing SSE stream in #{label}"
        assert body =~ "covered_call_book", "Missing covered_call_book in #{label}"
        assert body =~ "covered_call_quote", "Missing covered_call_quote in #{label}"
        assert body =~ "covered_call_positions", "Missing covered_call_positions in #{label}"
        assert body =~ "prepare_covered_call", "Missing prepare_covered_call in #{label}"
        assert body =~ "earn_products", "Missing earn_products in #{label}"
        assert body =~ "earn_quote", "Missing earn_quote in #{label}"
        assert body =~ "earn_positions", "Missing earn_positions in #{label}"
        assert body =~ "prepare_earn", "Missing prepare_earn in #{label}"
        assert body =~ "cross-chain-stock-spread-watch.md", "Missing playbook in #{label}"
      end

      # Broken root links fixed on /docs/autolaunch
      assert docs_overview =~ "/autolaunch/skill.md"
      assert docs_overview =~ "/autolaunch/agents.md"
      assert docs_overview =~ "/autolaunch/llms.txt"
      refute Regex.match?(~r/\(\/skill\.md\)|\(\/agents\.md\)|\(\/llms\.txt\)/, docs_overview)

      # Cross-page contradictions resolved
      assert docs_agents =~ "OAuth 2.1"
      assert agents_md =~ "OAuth 2.1"
      assert docs_agents =~ "autolaunch_trade_quote"

      # Multi-protocol Earn changelog entry present
      changelog = call_get("/autolaunch/changelog", [{"accept", "text/markdown"}]).resp_body
      assert changelog =~ "Multi-Protocol Earn"
      assert changelog =~ "Morpho"
      assert changelog =~ "Spark"
      assert changelog =~ "Compound III"
    end

    test "GET /autolaunch/capabilities.json returns 200 with Autolaunch docs and stream links" do
      conn = call_get("/autolaunch/capabilities.json", [{"accept", "application/json"}])
      assert conn.status == 200
      assert [ct | _] = get_resp_header(conn, "content-type")
      assert String.starts_with?(ct, "application/json")

      body = Jason.decode!(conn.resp_body)
      assert body["product"] == "autolaunch"
      assert body["docs"]["abi_index"] =~ "/autolaunch/contracts/abi"
      assert body["docs"]["stream"] =~ "/api/v1/autolaunch/stream"
      assert body["docs"]["feed_rss"] =~ "/autolaunch/feed.xml"
      assert body["docs"]["feed_json"] =~ "/api/v1/autolaunch/feed.json"
    end

    test "GET /autolaunch/contracts/abi publishes all 15 ABI files and serves each cleanly" do
      index_conn = call_get("/autolaunch/contracts/abi", [{"accept", "application/json"}])
      assert index_conn.status == 200
      index = Jason.decode!(index_conn.resp_body)
      assert index["count"] == 15
      assert length(index["abis"]) == 15

      abi_conn =
        call_get("/autolaunch/contracts/abi/stocks-launchpad-v3.json", [
          {"accept", "application/json"}
        ])

      assert abi_conn.status == 200
      abi = Jason.decode!(abi_conn.resp_body)
      assert is_list(abi) and abi != []

      missing =
        call_get("/autolaunch/contracts/abi/not-a-real-abi.json", [{"accept", "application/json"}])

      assert missing.status == 404

      for traversal <- [
            "/autolaunch/contracts/abi/..%2F..%2Fdeployment%2Fbase.json",
            "/autolaunch/contracts/abi/%2E%2E%2Fcapabilities.json",
            "/autolaunch/contracts/abi/..%5Ccapabilities"
          ] do
        assert call_get(traversal).status == 404, traversal
      end

      by_name = Map.new(index["abis"], &{&1["filename"], &1})

      assert [
               %{
                 "contract_id" => "permit2",
                 "address" => "0x000000000022D473030F116dDEE9F6B43aC78BA3"
               }
             ] =
               by_name["permit2.json"]["contracts"]

      assert Enum.any?(
               by_name["continuous-clearing-auction.json"]["contracts"],
               &(&1["target"] == "stored_auction_address" and not Map.has_key?(&1, "address"))
             )

      assert Enum.all?(index["abis"], &is_list(&1["contracts"]))
    end
  end

  describe "feature-gated agent prepare routes" do
    test "finish and stake steps are not found while their features are off, like swaps and payments" do
      for {key, path, spec_path} <- [
            {:agent_finish, "/api/agent/v1/autolaunch/auctions/some-auction/finish/steps",
             "/api/agent/v1/autolaunch/auctions/{auction_id}/finish/steps"},
            {:agent_staking, "/api/agent/v1/autolaunch/tokens/some-token/stake/steps",
             "/api/agent/v1/autolaunch/tokens/{token_id}/stake/steps"}
          ] do
        previous = Application.fetch_env(:regents, key)
        Application.put_env(:regents, key, :off)

        try do
          conn =
            %{conn(:post, path, "{}") | remote_ip: unique_ip()}
            |> put_req_header("content-type", "application/json")
            |> Endpoint.call(Endpoint.init([]))

          assert conn.status == 404

          operation = RegentsWeb.Autolaunch.OpenApi.document()["paths"][spec_path]["post"]
          assert operation["x-availability"] == "unavailable"
        after
          case previous do
            {:ok, value} -> Application.put_env(:regents, key, value)
            :error -> Application.delete_env(:regents, key)
          end
        end
      end
    end
  end

  describe "P2 #6: 301 duplicate consolidations and /api/v1/autolaunch/stocks pagination" do
    test "/autolaunch/upcoming 301s to /autolaunch/stocks preserving query params" do
      conn = call_get("/autolaunch/upcoming?chain=base")
      assert conn.status == 301
      assert get_resp_header(conn, "location") == ["/autolaunch/stocks?chain=base"]
    end

    test "/autolaunch/docs and /autolaunch/upcoming 301 for HTML, Markdown and curl alike" do
      for {path, target} <- [
            {"/autolaunch/docs", "/docs/autolaunch"},
            {"/autolaunch/upcoming", "/autolaunch/stocks"}
          ],
          accept <- ["text/html", "text/markdown", "*/*"] do
        conn = call_get(path, [{"accept", accept}])
        assert conn.status == 301, "#{path} (#{accept}) answered #{conn.status}"
        assert get_resp_header(conn, "location") == [target]
      end

      assert PublicDocuments.document("/autolaunch/docs") == nil
      assert PublicDocuments.document("/autolaunch/upcoming") == nil
    end

    test "legacy host autolaunch.sh 301s /docs and /upcoming to canonical regents.sh destinations" do
      origin = Endpoint.url()

      for {path, expected_path} <- [
            {"/docs", "/docs/autolaunch"},
            {"/upcoming", "/autolaunch/stocks"},
            {"/", "/autolaunch"}
          ] do
        conn =
          %{conn(:get, path) | remote_ip: unique_ip()}
          |> Map.put(:host, "autolaunch.sh")
          |> Endpoint.call(Endpoint.init([]))

        assert conn.status == 301
        assert get_resp_header(conn, "location") == [origin <> expected_path]
      end
    end

    test "GET /api/v1/autolaunch/stocks stays unpaginated by default and pages only on request" do
      full_conn = call_get("/api/v1/autolaunch/stocks", [{"accept", "application/json"}])
      assert full_conn.status == 200
      full = Jason.decode!(full_conn.resp_body)

      assert Map.keys(full) |> Enum.sort() == ["count", "snapshot_date", "stocks"]
      assert full["count"] == length(full["stocks"])
      assert full["count"] > 100

      page1_conn =
        call_get("/api/v1/autolaunch/stocks?limit=25", [{"accept", "application/json"}])

      page1 = Jason.decode!(page1_conn.resp_body)
      assert page1["count"] == 25
      assert page1["total_count"] == full["count"]
      assert page1["stocks"] == Enum.take(full["stocks"], 25)
      assert page1["pagination"]["next_cursor"] == "25"

      page2_conn =
        call_get("/api/v1/autolaunch/stocks?limit=25&cursor=25", [{"accept", "application/json"}])

      assert page2_conn.status == 200
      page2 = Jason.decode!(page2_conn.resp_body)
      assert page2["count"] == 25
      assert page2["stocks"] == full["stocks"] |> Enum.drop(25) |> Enum.take(25)
      assert page2["pagination"]["cursor"] == "25"
      assert page2["pagination"]["next_cursor"] == "50"

      for bad <- ["0", "101", "abc"] do
        assert call_get("/api/v1/autolaunch/stocks?limit=" <> bad).status == 400
      end
    end
  end
end
