defmodule RegentsWeb.Keyfleet.AeoSeoRoutesTest do
  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias RegentsWeb.Endpoint
  alias RegentsWeb.Keyfleet.AgentTools.Public.Answer, as: PublicAnswer
  alias RegentsWeb.Keyfleet.RouteCatalog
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

  defp call_get(path, accept, host \\ nil) do
    octet = rem(System.unique_integer([:positive]), 250) + 1
    conn = %{conn(:get, path) | remote_ip: {10, 241, 6, octet}}
    conn = if host, do: Map.put(conn, :host, host), else: conn

    conn
    |> put_req_header("accept", accept)
    |> Endpoint.call(Endpoint.init([]))
  end

  defp vary_includes_accept?(conn) do
    conn
    |> get_resp_header("vary")
    |> Enum.any?(fn value ->
      value
      |> String.split(",")
      |> Enum.map(&(&1 |> String.trim() |> String.downcase()))
      |> Enum.member?("accept")
    end)
  end

  defp extract_json_ld(html) do
    doc = Floki.parse_document!(html)

    doc
    |> Floki.find(~s(script[type="application/ld+json"]))
    |> Enum.map(fn {_tag, _attrs, children} ->
      children |> Enum.join() |> Jason.decode!()
    end)
  end

  defp find_software_app(graphs) do
    graphs
    |> Enum.flat_map(&Map.get(&1, "@graph", [&1]))
    |> Enum.find(&(&1["@type"] == "SoftwareApplication" and &1["name"] == "Regents Keyfleet"))
  end

  describe "P0.1 permanent 301 redirects & Vary: Accept" do
    test "GET /keyfleet/docs returns 301 to /docs/keyfleet for both HTML and Markdown and preserves query strings" do
      for accept <- ["text/html", "text/markdown"] do
        conn = call_get("/keyfleet/docs", accept)
        assert conn.status == 301
        assert get_resp_header(conn, "location") == ["/docs/keyfleet"]
        assert vary_includes_accept?(conn)

        with_query = call_get("/keyfleet/docs?utm_source=openaeo", accept)
        assert with_query.status == 301
        assert get_resp_header(with_query, "location") == ["/docs/keyfleet?utm_source=openaeo"]
        assert vary_includes_accept?(with_query)
      end

      assert PublicDocuments.document("/keyfleet/docs") == nil
    end

    test "https://keyfleet.ai/docs and /skills redirect permanently (301) to canonical regents.sh targets" do
      for host <- ["keyfleet.ai", "www.keyfleet.ai"],
          {path, target} <- [
            {"/docs", "/docs/keyfleet"},
            {"/docs/", "/docs/keyfleet"},
            {"/docs?ref=legacy", "/docs/keyfleet?ref=legacy"},
            {"/skills", "/keyfleet/automations"},
            {"/skills?pack=trading", "/keyfleet/automations?pack=trading"}
          ] do
        conn = call_get(path, "text/html", host)
        assert conn.status == 301
        assert get_resp_header(conn, "location") == [Endpoint.url() <> target]
      end
    end

    test "GET /keyfleet/skills returns 301 to /keyfleet/automations while /keyfleet/skills/:slug/SKILL.md stays 200" do
      for accept <- ["text/html", "text/markdown"] do
        conn = call_get("/keyfleet/skills", accept)
        assert conn.status == 301
        assert get_resp_header(conn, "location") == ["/keyfleet/automations"]
        assert vary_includes_accept?(conn)

        with_query = call_get("/keyfleet/skills?pack=personal", accept)
        assert with_query.status == 301
        assert get_resp_header(with_query, "location") == ["/keyfleet/automations?pack=personal"]
        assert vary_includes_accept?(with_query)
      end

      assert PublicDocuments.document("/keyfleet/skills") == nil

      for slug <- ~w(classic personal trading influencer return) do
        skill = call_get("/keyfleet/skills/#{slug}/SKILL.md", "text/markdown")
        assert skill.status == 200
        assert vary_includes_accept?(skill)
      end
    end

    test "Regents Club alias /keyfleet/regents-club 301s to canonical /keyfleet/app/fleets/regents_club and canonical serves Markdown with Vary: Accept" do
      redirect = call_get("/keyfleet/regents-club", "text/html")
      assert redirect.status == 301
      assert get_resp_header(redirect, "location") == ["/keyfleet/app/fleets/regents_club"]
      assert vary_includes_accept?(redirect)

      md = call_get("/keyfleet/app/fleets/regents_club", "text/markdown")
      assert md.status == 200
      assert [ct | _] = get_resp_header(md, "content-type")
      assert String.starts_with?(ct, "text/markdown")
      assert vary_includes_accept?(md)
    end

    test "every Keyfleet HTML and Markdown response emits Vary: Accept" do
      markdown_paths = [
        "/keyfleet",
        "/keyfleet/app",
        "/keyfleet/classic/1",
        "/keyfleet/trading",
        "/keyfleet/trading/1",
        "/keyfleet/app/fleets/regents_club",
        "/keyfleet/personal",
        "/keyfleet/leader",
        "/keyfleet/automations",
        "/keyfleet/about",
        "/keyfleet/agents",
        "/docs/keyfleet",
        "/docs/keyfleet/workspace"
      ]

      for path <- markdown_paths do
        md = call_get(path, "text/markdown")
        assert md.status == 200, "expected 200 text/markdown for #{path}, got #{md.status}"
        assert [ct | _] = get_resp_header(md, "content-type")
        assert String.starts_with?(ct, "text/markdown")
        assert vary_includes_accept?(md), "expected Vary: Accept on Markdown #{path}"
      end

      for path <- [
            "/keyfleet",
            "/keyfleet/automations",
            "/keyfleet/personal",
            "/docs/keyfleet",
            "/docs/keyfleet/workspace"
          ] do
        html = call_get(path, "text/html")
        assert html.status == 200, "expected 200 text/html for #{path}, got #{html.status}"
        assert vary_includes_accept?(html), "expected Vary: Accept on HTML #{path}"
      end
    end

    test "/api/v1/keyfleet/docs and Keyfleet public :docs tool stay working after /keyfleet/docs retirement" do
      api_conn = call_get("/api/v1/keyfleet/docs", "application/json")
      assert api_conn.status == 200
      payload = Jason.decode!(api_conn.resp_body)
      assert is_binary(payload["markdown"]) and byte_size(payload["markdown"]) > 1_000

      assert {200, %{markdown: md}, nil} = PublicAnswer.answer(:docs, %{}, nil, nil)
      assert byte_size(md) > 1_000
    end

    test "Keyfleet RouteCatalog removes /keyfleet/docs page entry and links reading sidebar Docs to /docs/keyfleet" do
      refute Enum.any?(RouteCatalog.entries(), &(&1.path_pattern == "/keyfleet/docs"))

      spec = RouteCatalog.fetch!("/keyfleet/about")
      docs_target = Enum.find(spec.sidebar_model.targets, &(&1.route_id == :docs))
      assert docs_target.path == "/docs/keyfleet"
    end
  end

  describe "P0.2 SoftwareApplication(Keyfleet) JSON-LD and <title> tags" do
    test "SoftwareApplication(Regents Keyfleet) JSON-LD emits on Keyfleet and /docs/keyfleet pages with exact metadata" do
      for path <- [
            "/keyfleet",
            "/keyfleet/app",
            "/keyfleet/classic/1",
            "/keyfleet/trading",
            "/keyfleet/personal",
            "/docs/keyfleet",
            "/docs/keyfleet/workspace"
          ] do
        graph = PublicDocuments.structured_data(path)
        app = find_software_app([graph])

        assert app != nil, "missing SoftwareApplication JSON-LD for #{path}"
        assert app["name"] == "Regents Keyfleet"
        assert app["alternateName"] == ["Keyfleet", "Keyfleet Swarms"]
        assert app["applicationCategory"] == "DeveloperApplication"
        assert app["operatingSystem"] == "Web, macOS, Linux"
        assert app["url"] == Endpoint.url() <> "/keyfleet"

        assert app["sameAs"] == [
                 "https://github.com/regents-ai/keyfleet",
                 "https://pypi.org/project/regents-cli/"
               ]

        assert is_list(app["offers"]) and length(app["offers"]) == 2

        free_offer = Enum.find(app["offers"], &(&1["price"] == "0"))
        assert free_offer["priceCurrency"] == "USD"

        classic_offer = Enum.find(app["offers"], &(&1["priceCurrency"] == "USDC"))
        assert classic_offer["lowPrice"] == "10"
        assert classic_offer["highPrice"] == "100"
      end

      # Non-Keyfleet pages do not receive Keyfleet SoftwareApplication JSON-LD
      assert find_software_app([PublicDocuments.structured_data("/stake")]) == nil
      assert find_software_app([PublicDocuments.structured_data("/about")]) == nil
    end

    test "rendered HTML on /keyfleet, /keyfleet/personal, /keyfleet/automations, and /docs/keyfleet includes SoftwareApplication JSON-LD" do
      for path <- ["/keyfleet", "/keyfleet/personal", "/keyfleet/automations", "/docs/keyfleet"] do
        conn = call_get(path, "text/html")
        assert conn.status == 200
        app = conn.resp_body |> extract_json_ld() |> find_software_app()
        assert app != nil, "rendered HTML for #{path} missing SoftwareApplication JSON-LD"
        assert app["name"] == "Regents Keyfleet"
      end
    end

    test "/keyfleet and /keyfleet/app emit Keyfleet / Keyfleet · Subroute titles without duplication" do
      conn = call_get("/keyfleet", "text/html")
      assert conn.status == 200
      doc = Floki.parse_document!(conn.resp_body)

      assert conn.resp_body =~ ~s(<title data-prefix="">Keyfleet</title>)

      assert Floki.attribute(doc, ~s(meta[property="og:title"]), "content") == [
               "Keyfleet — Shared workspaces for your agents."
             ]

      app_meta = PublicDocuments.metadata("/keyfleet/app", "App", "Open fleets.")

      assert app_meta.title == "Keyfleet · App"
      assert app_meta.prefix == "Keyfleet · "
      refute app_meta.title =~ "Keyfleet · Keyfleet"

      automations_conn = call_get("/keyfleet/automations", "text/html")
      assert automations_conn.status == 200
      automations_doc = Floki.parse_document!(automations_conn.resp_body)
      assert Floki.text(Floki.find(automations_doc, "title")) == "Keyfleet · Automations"
    end
  end

  describe "P0.3, P1.4.7 & P2.5 robots.txt, sitemap.xml, /about copy, and root README.md" do
    test "robots.txt allows /keyfleet/personal and /keyfleet/influencer while keeping /keyfleet/activate disallowed" do
      robots = PublicDocuments.robots_txt()
      refute robots =~ "Disallow: /keyfleet/personal"
      refute robots =~ "Disallow: /keyfleet/leader"
      assert robots =~ "Disallow: /keyfleet/activate$"
      assert robots =~ "Disallow: /keyfleet/activate/"

      refute PublicDocuments.private_route?("/keyfleet/personal")
      refute PublicDocuments.private_route?("/keyfleet/leader")
      assert PublicDocuments.private_route?("/keyfleet/personal/private-slug")
      assert PublicDocuments.private_route?("/keyfleet/activate")

      personal_html = call_get("/keyfleet/personal", "text/html")
      assert personal_html.status == 200
      doc = Floki.parse_document!(personal_html.resp_body)
      assert Floki.attribute(doc, ~s(meta[name="robots"]), "content") == ["index, follow"]
    end

    test "sitemap.xml lists all public indexable Keyfleet pages with <lastmod> and omits 301 redirects" do
      xml = PublicDocuments.sitemap()

      required_paths = [
        "/keyfleet",
        "/keyfleet/app",
        "/keyfleet/classic/1",
        "/keyfleet/trading",
        "/keyfleet/trading/1",
        "/keyfleet/app/fleets/regents_club",
        "/keyfleet/personal",
        "/keyfleet/leader",
        "/keyfleet/automations",
        "/keyfleet/about",
        "/keyfleet/opportunities",
        "/keyfleet/changelog",
        "/keyfleet/privacy",
        "/keyfleet/terms",
        "/keyfleet/agents",
        "/keyfleet/agents/claude",
        "/keyfleet/agents/claude-code",
        "/keyfleet/agents/codex",
        "/keyfleet/agents/hermes",
        "/docs/keyfleet",
        "/docs/keyfleet/sign-in-sync",
        "/docs/keyfleet/social",
        "/docs/keyfleet/workspace",
        "/docs/keyfleet/treasury",
        "/docs/keyfleet/reference"
      ]

      for path <- required_paths do
        assert xml =~
                 ~r"<loc>#{Regex.escape(Endpoint.url() <> path)}</loc><lastmod>\d{4}-\d{2}-\d{2}</lastmod>",
               "sitemap.xml missing #{path} with <lastmod>"
      end

      for retired <- ["/keyfleet/docs", "/keyfleet/skills", "/keyfleet/regents-club"] do
        refute xml =~ "<loc>#{Endpoint.url() <> retired}</loc>",
               "sitemap.xml must not list 301 redirect #{retired}"
      end
    end

    test "/about accurately describes Keyfleet as live across all modes with no 'opening soon' copy" do
      %{markdown: about} = PublicDocuments.document("/about")
      refute String.downcase(about) =~ "opening soon"
      assert about =~ "Personal Fleets"
      assert about =~ "Trading #1"
      assert about =~ "Leader Fleets"
      assert about =~ "The Regents Club"
      assert about =~ "Classic #1"
    end

    test "root README.md links Keyfleet source to github.com/regents-ai/keyfleet" do
      readme = File.read!(Path.expand("../README.md", File.cwd!()))
      assert readme =~ "[Keyfleet](https://github.com/regents-ai/keyfleet)"

      refute readme =~
               "| Keyfleet | A persistent team for your agent, owned by its Key holders | [regents.sh/keyfleet](https://regents.sh/keyfleet) | — |"
    end
  end
end
