defmodule RegentsWeb.AeoUmbrellaFixesTest do
  use ExUnit.Case, async: false
  import Phoenix.ConnTest, only: [assert_error_sent: 2]
  import Phoenix.LiveViewTest, only: [render_component: 2]
  import Plug.Conn
  import Plug.Test

  alias Regents.A2A.Card
  alias RegentsWeb.{Endpoint, HomeLive, ProductDirectory, PublicDocuments}
  alias RegentsWeb.PaperProDaily.Reading
  alias RegentsWeb.Redeem.{Gallery, RedeemGalleryLive}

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

  defp call_get(path, headers \\ []) do
    conn =
      Enum.reduce(headers, conn(:get, path), fn {k, v}, acc ->
        put_req_header(acc, k, v)
      end)

    Endpoint.call(conn, Endpoint.init([]))
  end

  describe "P0 #1: Unified Vary header and distinct per-variant ETags" do
    test "RegentAgentAccess.merge_vary emits one combined Accept, Accept-Encoding value" do
      assert RegentAgentAccess.merge_vary([]) == "Accept, Accept-Encoding"
      assert RegentAgentAccess.merge_vary(["accept-encoding"]) == "accept-encoding, Accept"
      assert RegentAgentAccess.merge_vary(["Origin"]) == "Origin, Accept, Accept-Encoding"
      assert RegentAgentAccess.merge_vary(["*"]) == "*"
    end

    test "HTML and Markdown variants emit unified Vary, distinct ETags, and 304 on If-None-Match" do
      for path <- ["/", "/about", "/docs", "/cloak", "/pricing"] do
        html_conn = call_get(path, [{"accept", "text/html"}])
        md_conn = call_get(path, [{"accept", "text/markdown"}])

        assert html_conn.status == 200, "HTML 200 expected for #{path}"
        assert md_conn.status == 200, "Markdown 200 expected for #{path}"

        for c <- [html_conn, md_conn] do
          assert [vary] = get_resp_header(c, "vary")
          vary_down = String.downcase(vary)
          assert String.contains?(vary_down, "accept")
          assert String.contains?(vary_down, "accept-encoding")
        end

        assert [html_etag] = get_resp_header(html_conn, "etag")
        assert [md_etag] = get_resp_header(md_conn, "etag")
        assert String.starts_with?(html_etag, ~s(W/"html-))
        assert String.starts_with?(md_etag, ~s(W/"md-))
        assert html_etag != md_etag

        not_modified =
          call_get(path, [{"accept", "text/markdown"}, {"if-none-match", md_etag}])

        assert not_modified.status == 304
        assert not_modified.resp_body == ""
      end
    end
  end

  describe "P0 #2: Reading Markdown formatting, rich indexes, and bounded Paper Pro Daily digest" do
    test "single article and paper Markdown render full frontmatter and bodies" do
      post = %{
        slug: "sample-article",
        title: "Agentic Finance on Base",
        description: "How autonomous agents interact with onchain rails.",
        date: ~D[2026-12-01],
        author: "Sean Brennan",
        authors: [%{name: "Sean Brennan", x: "https://x.com/seanwbren"}],
        markdown: "## Overview\n\nFull article body."
      }

      article_md = PublicDocuments.article_markdown(post)
      assert article_md =~ "# Agentic Finance on Base"
      assert article_md =~ "/articles/sample-article"
      assert article_md =~ "/articles/feed.xml"
      assert article_md =~ "Full article body."

      paper = %{
        id: "abcdef12-3456-7890-abcd-ef1234567890",
        title: "Autonomous Market Makers",
        date: ~D[2026-12-01],
        authors: ["Alice Smith", "Bob Jones"],
        arxiv_url: "https://arxiv.org/abs/2612.00001",
        chatgpt_url: "https://chatgpt.com/share/test",
        author: "ChatGPT Pro",
        answer: "### Key Findings\n\nDetailed paper breakdown."
      }

      paper_md = Reading.single_paper_markdown(paper)
      assert paper_md =~ "# Autonomous Market Makers"
      assert paper_md =~ "Paper Pro Daily"
      assert paper_md =~ "/paper-pro-daily/abcdef12"
      assert paper_md =~ "/paper-pro-daily/feed.xml"
      assert paper_md =~ "Detailed paper breakdown."

      digest = Reading.page_markdown([paper], total_count: 150)
      assert digest =~ "Showing the latest 1 of 150 published briefs"
      assert digest =~ "/api/v1/reading/papers?after=<cursor>"
      assert digest =~ "/paper-pro-daily/feed.xml"
    end

    test "index Markdown routes include rich structured content instead of 4-line stubs" do
      lit = call_get("/literature", [{"accept", "text/markdown"}])
      assert lit.status == 200
      assert lit.resp_body =~ "I, Robot"
      assert lit.resp_body =~ "Humanity:"

      stake = call_get("/stake", [{"accept", "text/markdown"}])
      assert stake.status == 200
      assert stake.resp_body =~ "0x6f89bcA4eA5931EdFCB09786267b251DeE752b07"
      assert stake.resp_body =~ "0xb027Dc261636E30Cbc0fE25b2F8e1ed273354AB5"

      articles = call_get("/articles", [{"accept", "text/markdown"}])
      assert articles.status == 200
      assert articles.resp_body =~ "/articles/feed.xml"

      ppd = call_get("/paper-pro-daily", [{"accept", "text/markdown"}])
      assert ppd.status == 200
      assert ppd.resp_body =~ "/paper-pro-daily/feed.xml"
      assert ppd.resp_body =~ "/paper-pro-daily.md"
    end

    test "unknown .md twin falls through cleanly to 404" do
      assert {404, _headers, _body} =
               assert_error_sent(404, fn ->
                 call_get("/articles/definitely-not-a-real-post.md")
               end)
    end
  end

  describe "P1 #4: RSS 2.0 feeds, JSON-LD, and Paper Pro Daily titles" do
    test "Articles and Paper Pro Daily RSS feeds return valid RSS 2.0 XML" do
      for {path, expected_title} <- [
            {"/articles/feed.xml", "Regents Labs Articles"},
            {"/paper-pro-daily/feed.xml", "Paper Pro Daily"}
          ] do
        conn = call_get(path)
        assert conn.status == 200
        assert [ct | _] = get_resp_header(conn, "content-type")
        assert String.starts_with?(ct, "application/rss+xml")
        assert conn.resp_body =~ ~s(<rss version="2.0" xmlns:atom="http://www.w3.org/2005/Atom">)
        assert conn.resp_body =~ expected_title
        assert conn.resp_body =~ "<lastBuildDate>"
        assert conn.resp_body =~ ~s(rel="self" type="application/rss+xml")
      end
    end

    test "homepage HTML head links both RSS feeds and sitemap lists them" do
      home = call_get("/", [{"accept", "text/html"}])
      assert home.status == 200
      assert home.resp_body =~ ~s(type="application/rss+xml")
      assert home.resp_body =~ ~s(href="/articles/feed.xml")
      assert home.resp_body =~ ~s(href="/paper-pro-daily/feed.xml")

      sitemap = PublicDocuments.sitemap()
      assert sitemap =~ "/articles/feed.xml"
      assert sitemap =~ "/paper-pro-daily/feed.xml"
    end

    test "root, About FAQPage, BlogPosting, and ScholarlyArticle JSON-LD emit valid schema.org graphs" do
      root = PublicDocuments.structured_data()
      org = Enum.find(root["@graph"], &(&1["@type"] == "Organization"))
      app = Enum.find(root["@graph"], &(&1["@type"] == "WebApplication"))

      assert org["alternateName"] == ["Regents", "regents.sh"]
      assert org["founder"]["name"] == "Sean Brennan"
      assert app["offers"]["price"] == "0"
      assert app["offers"]["priceCurrency"] == "USD"

      about_assigns = PublicDocuments.page("/about")
      faq = Enum.find(about_assigns[:structured_data]["@graph"], &(&1["@type"] == "FAQPage"))
      assert is_map(faq)
      assert Enum.count_until(faq["mainEntity"], 8) == 8

      blog_assigns =
        PublicDocuments.page(
          {:blog_post,
           %{
             slug: "test-post",
             title: "Test Post",
             description: "Test summary",
             date: ~D[2026-12-01],
             author: "Sean Brennan",
             author_x: "https://x.com/seanwbren",
             authors: [%{name: "Sean Brennan", x: "https://x.com/seanwbren"}],
             image: "/articles/covers/test-post",
             image_alt: "Cover",
             updated_at: ~U[2026-12-01 12:00:00Z]
           }}
        )

      posting =
        Enum.find(blog_assigns[:structured_data]["@graph"], &(&1["@type"] == "BlogPosting"))

      assert posting["headline"] == "Test Post"
      assert posting["datePublished"] == "2026-12-01"

      paper_assigns =
        PublicDocuments.page(
          {:paper,
           %{
             id: "abcdef12-3456-7890-abcd-ef1234567890",
             title: "Paper Title",
             date: ~D[2026-12-01],
             authors: ["Author One"],
             arxiv_url: "https://arxiv.org/abs/2612.00001",
             updated_at: ~U[2026-12-01 12:00:00Z]
           }}
        )

      scholarly =
        Enum.find(
          paper_assigns[:structured_data]["@graph"],
          &(&1["@type"] == "ScholarlyArticle")
        )

      assert scholarly["headline"] == "Paper Title"
      assert scholarly["sameAs"] == ["https://arxiv.org/abs/2612.00001"]
      assert scholarly["isPartOf"]["name"] == "Paper Pro Daily"
    end

    test "Paper Pro Daily index and paper titles include Regents Labs suffix and markdown?" do
      index_meta = PublicDocuments.metadata("/paper-pro-daily", "Paper Pro Daily", "Daily")
      assert index_meta.title == "Paper Pro Daily · Regents Labs"
      assert index_meta.markdown? == true

      paper_meta = PublicDocuments.metadata("/paper-pro-daily/abcdef12", "My Paper", "Daily")
      assert paper_meta.title == "My Paper · Regents Labs"
      assert paper_meta.markdown? == true
    end
  end

  describe "P1 #5: Step 7 coding-agent documentation & A2A card completeness" do
    test "/docs/mcp documents all 6 scoped endpoints and copy-paste client configs" do
      md = PublicDocuments.document("/docs/mcp").markdown

      for endpoint <-
            ~w(/mcp/patchbay /mcp/autolaunch /mcp/techtree /mcp/workspace /mcp/keyfleet /patchbay/chatgpt/mcp) do
        assert md =~ endpoint, "/docs/mcp missing #{endpoint}"
      end

      assert md =~ "claude mcp add"
      assert md =~ "codex mcp add"
      assert md =~ "mcpServers"
    end

    test "/docs/reading names Paper Pro Daily with cursor curl example, schema, and RSS" do
      md = PublicDocuments.document("/docs/reading").markdown
      assert md =~ "Paper Pro Daily"
      assert md =~ "--data-urlencode 'after="
      assert md =~ ~s("next_cursor")
      assert md =~ "/paper-pro-daily/feed.xml"
      assert md =~ "/articles/feed.xml"
    end

    test "/docs/cli and /docs/agent-reads cover return-brief, doctor, and clean table header" do
      cli = PublicDocuments.document("/docs/cli").markdown
      assert cli =~ "regents brief --json"
      assert cli =~ "regents doctor"
      assert cli =~ "| Command | Purpose |"
      refute cli =~ "| Command | What it does |"

      reads = PublicDocuments.document("/docs/agent-reads").markdown
      assert reads =~ "GET /api/agent/v1/return-brief"
      assert reads =~ "regents_return_brief"
    end

    test "/docs/patchbay/tools matches live MCP auth modes" do
      md = PublicDocuments.document("/docs/patchbay/tools").markdown
      assert md =~ "/mcp/patchbay"
      assert md =~ "/patchbay/chatgpt/mcp"
      refute md =~ "Public, no key."
    end

    test "Regents Cloak appears in /agents.md, /docs, and A2A agent-card.json" do
      assert PublicDocuments.agents() =~ "Regents Cloak"

      assert PublicDocuments.document("/docs").markdown =~
               "Keyfleet, Autolaunch, Patchbay, Techtree, and Cloak"

      card = Card.public_card("https://regents.sh")
      assert card["description"] =~ "Regents Cloak"
      assert Enum.any?(card["skills"], &(&1["id"] == "cloak-local-private-ai"))
    end

    test "SIWA docs include wire-level HTTP signature headers and siwa.id disambiguation" do
      for path <- ["/docs/siwa", "/docs/pairing"] do
        md = PublicDocuments.document(path).markdown
        assert md =~ "Signature-Input"
        assert md =~ "Content-Digest"
        assert md =~ "x-siwa-hello-card"
        assert md =~ "siwa.id"
      end

      assert PublicDocuments.agents() =~ "internal SIWA-service-only endpoint"
      assert PublicDocuments.document("/docs/pairing").markdown =~ "POST /api/agents/v1/pair"
      assert PublicDocuments.document("/docs/pairing").markdown =~ "POST /api/agents/v1/pairing"
    end
  end

  describe "P2 #6 & #7: Homepage Markdown, product directory, About, llms-full, gallery pagination, 301s" do
    test "homepage prompt includes Techtree & Cloak; HTML and Markdown link to /start" do
      prompt = HomeLive.agent_prompt()
      assert prompt =~ "Techtree"
      assert prompt =~ "Cloak"

      md = HomeLive.agent_markdown()
      assert md =~ "/start"
      assert md =~ "/agents"

      home = call_get("/", [{"accept", "text/html"}])
      assert home.resp_body =~ ~s(href="/start">Connect an Agent</a>)
      assert home.resp_body =~ ~s(href="https://chainagent.ai")
      assert home.resp_body =~ "Chainagent"
    end

    test "/api/v1/products summaries are rich for Keyfleet, Patchbay, and Cloak" do
      products = Map.new(ProductDirectory.list(), &{&1.slug, &1})

      refute products["keyfleet"].summary == "No boss. No job queue."
      assert products["keyfleet"].summary =~ "Marimo"
      assert products["keyfleet"].summary =~ "treasury"

      assert products["patchbay"].summary =~ "x402"
      assert products["patchbay"].summary =~ "cve.now"

      assert products["cloak"].summary =~ "MIT"
      assert products["cloak"].summary =~ "Cloak Incognito"
      assert products["cloak"].summary =~ "Darkbloom"
      assert products["cloak"].summary =~ "Antseed"
    end

    test "/about contains comparison table, fee-split table, and no pre-cutover phrasing" do
      about = PublicDocuments.document("/about").markdown
      assert about =~ "| Product | Category | Core workflow |"
      assert about =~ "| Revenue source | Fee / contribution flow |"
      refute about =~ "listed on each product's site"
      refute about =~ "read each site's `/llms.txt`"
    end

    test "/llms.txt links per-product guides and /llms-full.txt stays concise under 100 KB" do
      llms = PublicDocuments.llms()
      assert llms =~ "/keyfleet/llms.txt"
      assert llms =~ "/autolaunch/llms.txt"
      assert llms =~ "/patchbay/llms.txt"
      assert llms =~ "/techtree/llms.txt"

      full = PublicDocuments.llms_full()
      assert byte_size(full) < 100_000
      assert full =~ "# Regents Labs"
      assert full =~ "## Versioning and deprecation"
    end

    test "/redeem/gallery paginates 48 passes per page and computes pass jump pages" do
      assert Gallery.page_size() == 48
      assert Gallery.total_pages() == 42
      assert Gallery.page_range(1) == 1..48
      assert Gallery.page_range(42) == 1969..1998
      assert Gallery.page_for_pass(1234) == 26

      html =
        render_component(&RedeemGalleryLive.page/1,
          signed_in: false,
          mine: false,
          owned: %{status: :idle, ids: []},
          page: 1,
          found: nil
        )

      assert byte_size(html) < 45_000
      assert html =~ ~s(id="pass-1")
      assert html =~ ~s(id="pass-48")
      refute html =~ ~s(id="pass-49")
      assert html =~ "Page 1 of 42"
    end

    test "canonical 301 redirects work and reject invalid blog slugs" do
      for {source, dest} <- [
            {"/blog", "/articles"},
            {"/blog/regents-labs-today", "/articles/regents-labs-today"},
            {"/staking", "/stake"},
            {"/products", "/docs/products"},
            {"/security", "/.well-known/security.txt"}
          ] do
        conn = call_get(source)
        assert conn.status == 301, "expected 301 for #{source}, got #{conn.status}"
        assert get_resp_header(conn, "location") == [dest]
      end

      assert {404, _headers, _body} =
               assert_error_sent(404, fn ->
                 call_get("/blog/INVALID_SLUG!")
               end)
    end

    test "news.<host>/* redirects permanently (301) to canonical /articles" do
      host = Endpoint.host()

      for path <- ["/", "/techtree-regens-autolaunch", "/techtree-survey?ref=old"] do
        conn =
          conn(:get, path)
          |> Map.put(:host, "news." <> host)
          |> Endpoint.call(Endpoint.init([]))

        assert conn.status == 301
        assert get_resp_header(conn, "location") == [Endpoint.url() <> "/articles"]
      end

      unrelated =
        conn(:get, "/techtree-regens-autolaunch")
        |> Map.put(:host, "news.unrelated.example")
        |> RegentsWeb.Plugs.CanonicalHost.call(RegentsWeb.Plugs.CanonicalHost.init([]))

      refute unrelated.halted
    end
  end
end
