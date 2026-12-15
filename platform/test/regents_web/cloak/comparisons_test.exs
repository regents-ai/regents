defmodule RegentsWeb.Cloak.ComparisonsTest do
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Plug.Conn
  import Plug.Test

  alias RegentsWeb.Cloak.{Comparisons, ComparisonsLive}
  alias RegentsWeb.{Endpoint, PublicDocuments}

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

  describe "Cloak comparison catalog, HTML, Markdown, and honesty invariants" do
    test "serves /cloak/vs HTML, /cloak/vs.md, and Accept: text/markdown with all 9 comparisons" do
      expected_slugs = ~w(
        llama-app
        unsloth
        hermes-desktop
        official-websites
        company-web-platforms
        railoxide-wallet
        ollama-open-webui
        lm-studio
        openrouter
      )

      assert Comparisons.slugs() == expected_slugs

      html_conn =
        %{conn(:get, "/cloak/vs") | remote_ip: {10, 241, 95, 1}}
        |> put_req_header("accept", "text/html")
        |> Endpoint.call(Endpoint.init([]))

      assert html_conn.status == 200
      assert html_conn.resp_body =~ "Where Cloak fits"
      assert html_conn.resp_body =~ "What lives inside one app"
      assert html_conn.resp_body =~ "Four parts that work better together"

      for comp <- Comparisons.all() do
        escaped_title = comp.title |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()
        assert html_conn.resp_body =~ escaped_title
        assert html_conn.resp_body =~ Comparisons.comparison_path(comp.slug)
      end

      for {path, accept} <- [{"/cloak/vs.md", "text/markdown"}, {"/cloak/vs", "text/markdown"}] do
        md_conn =
          %{conn(:get, path) | remote_ip: {10, 241, 95, 2}}
          |> put_req_header("accept", accept)
          |> Endpoint.call(Endpoint.init([]))

        assert md_conn.status == 200
        assert get_resp_header(md_conn, "content-type") |> hd() =~ "text/markdown"
        assert md_conn.resp_body =~ "# How Regents Cloak Compares"
        assert md_conn.resp_body =~ "/cloak/capabilities.json"

        for slug <- expected_slugs do
          assert md_conn.resp_body =~ "/cloak/vs/#{slug}"
        end
      end
    end

    test "serves all 9 /cloak/vs/:slug HTML & Markdown pages with verdicts, journeys, agent CLI, and strict honesty bounds" do
      forbidden = [
        "verified hack-free",
        "source code never leaves your machine",
        "zero-secret-leak proof",
        "/releases/latest/"
      ]

      for {comp, idx} <- Enum.with_index(Comparisons.all()) do
        html_path = Comparisons.comparison_path(comp.slug)
        md_path = Comparisons.markdown_path(comp.slug)

        html_conn =
          %{conn(:get, html_path) | remote_ip: {10, 241, 96, idx + 1}}
          |> put_req_header("accept", "text/html")
          |> Endpoint.call(Endpoint.init([]))

        escaped_title = comp.title |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()

        escaped_competitor =
          comp.competitor |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()

        assert html_conn.status == 200, "expected HTML 200 for #{html_path}"
        assert html_conn.resp_body =~ escaped_title
        assert html_conn.resp_body =~ "Quick verdict"
        assert html_conn.resp_body =~ "Where #{escaped_competitor} shines"
        assert html_conn.resp_body =~ "Side-by-side comparison"
        assert html_conn.resp_body =~ "How the pieces work together"
        assert html_conn.resp_body =~ "Built for agents"
        assert html_conn.resp_body =~ "Tradeoffs and limits"
        assert html_conn.resp_body =~ "/cloak/capabilities.json"
        assert [_, _ | _] = comp.journeys
        assert [_, _, _ | _] = comp.competitor_strengths

        md_conn =
          %{conn(:get, md_path) | remote_ip: {10, 241, 97, idx + 1}}
          |> put_req_header("accept", "text/markdown")
          |> Endpoint.call(Endpoint.init([]))

        assert md_conn.status == 200, "expected Markdown 200 for #{md_path}"
        assert get_resp_header(md_conn, "content-type") |> hd() =~ "text/markdown"
        assert md_conn.resp_body =~ "# #{comp.title}"
        assert md_conn.resp_body =~ "## Built for Agents"
        assert md_conn.resp_body =~ "127.0.0.1:8742" or md_conn.resp_body =~ "cloak "

        neg_conn =
          %{conn(:get, html_path) | remote_ip: {10, 241, 98, idx + 1}}
          |> put_req_header("accept", "text/markdown")
          |> Endpoint.call(Endpoint.init([]))

        assert neg_conn.status == 200
        assert get_resp_header(neg_conn, "content-type") |> hd() =~ "text/markdown"
        assert neg_conn.resp_body =~ "# #{comp.title}"

        down_md = String.downcase(md_conn.resp_body)

        for phrase <- forbidden do
          refute String.contains?(down_md, phrase),
                 "found forbidden #{inspect(phrase)} in #{md_path}"
        end
      end
    end

    test "returns 404 for unknown comparison slugs" do
      for path <- ["/cloak/vs/unknown-app", "/cloak/vs/unknown-app.md"] do
        assert_error_sent(404, fn ->
          %{conn(:get, path) | remote_ip: {10, 241, 99, 1}}
          |> put_req_header("accept", "text/html")
          |> Endpoint.call(Endpoint.init([]))
        end)
      end
    end

    test "remains publicly readable when LaunchGate closes app surfaces" do
      prev = Application.get_env(:regents, :app_surfaces)

      try do
        Application.put_env(:regents, :app_surfaces, false)

        for {path, accept} <- [
              {"/cloak/vs", "text/html"},
              {"/cloak/vs.md", "text/markdown"},
              {"/cloak/vs/llama-app", "text/html"},
              {"/cloak/vs/railoxide-wallet.md", "text/markdown"}
            ] do
          resp =
            %{conn(:get, path) | remote_ip: {10, 241, 99, 10}}
            |> put_req_header("accept", accept)
            |> Endpoint.call(Endpoint.init([]))

          assert resp.status == 200, "expected 200 with closed LaunchGate for #{path}"
        end
      after
        if is_nil(prev),
          do: Application.delete_env(:regents, :app_surfaces),
          else: Application.put_env(:regents, :app_surfaces, prev)
      end
    end

    test "filters comparisons by category via query string and LiveView select_category event" do
      wallet_conn =
        %{conn(:get, "/cloak/vs?category=wallet") | remote_ip: {10, 241, 99, 20}}
        |> put_req_header("accept", "text/html")
        |> Endpoint.call(Endpoint.init([]))

      assert wallet_conn.status == 200
      assert wallet_conn.resp_body =~ "cv-card-railoxide-wallet"
      refute wallet_conn.resp_body =~ "cv-card-llama-app"

      cloud_conn =
        %{conn(:get, "/cloak/vs?category=cloud") | remote_ip: {10, 241, 99, 21}}
        |> put_req_header("accept", "text/html")
        |> Endpoint.call(Endpoint.init([]))

      assert cloud_conn.status == 200
      assert cloud_conn.resp_body =~ "cv-card-official-websites"
      assert cloud_conn.resp_body =~ "cv-card-company-web-platforms"
      assert cloud_conn.resp_body =~ "cv-card-openrouter"
      refute cloud_conn.resp_body =~ "cv-card-llama-app"

      local_conn =
        %{conn(:get, "/cloak/vs?category=local") | remote_ip: {10, 241, 99, 22}}
        |> put_req_header("accept", "text/html")
        |> Endpoint.call(Endpoint.init([]))

      assert local_conn.status == 200
      assert local_conn.resp_body =~ "cv-card-hermes-desktop"
      assert local_conn.resp_body =~ "cv-card-llama-app"
      refute local_conn.resp_body =~ "cv-card-company-web-platforms"

      {:ok, socket} = ComparisonsLive.mount(%{}, %{}, %Phoenix.LiveView.Socket{})

      {:noreply, updated} =
        ComparisonsLive.handle_event("select_category", %{"category" => "wallet"}, socket)

      assert updated.assigns.active_category == "wallet"
      assert Enum.map(updated.assigns.comparisons, & &1.slug) == ["railoxide-wallet"]

      assert updated.redirected ==
               {:live, :patch, %{kind: :replace, to: "/cloak/vs?category=wallet"}}

      {:noreply, reset} =
        ComparisonsLive.handle_event("select_category", %{"category" => "all"}, %{
          updated
          | redirected: nil
        })

      assert reset.assigns.active_category == "all"
      assert Enum.count(reset.assigns.comparisons) == 9
      assert reset.redirected == {:live, :patch, %{kind: :replace, to: "/cloak/vs"}}
    end

    test "covers official company web platforms (MCP/WebMCP/protocol CLIs) and Hermes Desktop (+ plugins) specifics" do
      {:ok, company} = Comparisons.fetch("company-web-platforms")
      company_md = Comparisons.markdown(company)
      assert company_md =~ "protocol CLIs"
      assert company_md =~ "WebMCP"
      assert company_md =~ "cloak mcp-proxy"
      assert company_md =~ "op-remote"

      {:ok, hermes} = Comparisons.fetch("hermes-desktop")
      hermes_md = Comparisons.markdown(hermes)
      assert hermes_md =~ "Hermes Desktop (+ Plugins)"
      assert hermes_md =~ "GenUI"
      assert hermes_md =~ "X-Cloak-Session-Id"
      assert hermes_md =~ "cloak-rmcp-"
    end

    test "registers all comparison routes in sitemap, /cloak landing strip, /cloak/llms.txt, and /cloak/agents.md" do
      sitemap = PublicDocuments.sitemap()
      assert sitemap =~ "/cloak/vs</loc>"

      for slug <- Comparisons.slugs() do
        assert sitemap =~ "/cloak/vs/#{slug}</loc>"
      end

      cloak_conn =
        %{conn(:get, "/cloak") | remote_ip: {10, 241, 99, 30}}
        |> put_req_header("accept", "text/html")
        |> Endpoint.call(Endpoint.init([]))

      assert cloak_conn.status == 200
      assert cloak_conn.resp_body =~ "/cloak/vs"
      assert cloak_conn.resp_body =~ "/cloak/vs/llama-app"
      assert cloak_conn.resp_body =~ "/cloak/vs/railoxide-wallet"

      llms_conn =
        %{conn(:get, "/cloak/llms.txt") | remote_ip: {10, 241, 99, 31}}
        |> Endpoint.call(Endpoint.init([]))

      assert llms_conn.status == 200
      assert llms_conn.resp_body =~ "/cloak/vs"

      agents_conn =
        %{conn(:get, "/cloak/agents.md") | remote_ip: {10, 241, 99, 32}}
        |> Endpoint.call(Endpoint.init([]))

      assert agents_conn.status == 200
      assert agents_conn.resp_body =~ "/cloak/vs.md"
    end
  end
end
