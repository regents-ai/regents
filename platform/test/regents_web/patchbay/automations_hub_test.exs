defmodule RegentsWeb.Patchbay.AutomationsHubTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]
  import Plug.Conn
  import Plug.Test

  alias Regents.Patchbay.Automations
  alias RegentsWeb.{Endpoint, Live.Session}
  alias RegentsWeb.Patchbay.AutomationsLive

  @cadences %{
    "15m" => "*/15 * * * *",
    "1h" => "0 * * * *",
    "6h" => "0 */6 * * *",
    "24h" => "0 9 * * *"
  }

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)

    unless Process.whereis(Regents.PubSub),
      do: start_supervised!({Phoenix.PubSub, name: Regents.PubSub})

    unless Process.whereis(Regents.RateLimiter), do: start_supervised!(Regents.RateLimiter)
    unless Process.whereis(Endpoint), do: start_supervised!({Endpoint, server: false})
    :ok
  end

  test "every advertised Patchbay automation recipe serves a valid YAML SKILL.md download" do
    conn = get("/api/v1/patchbay/automations", "application/json")
    assert conn.status == 200
    %{"automations" => recipes} = Jason.decode!(conn.resp_body)
    assert length(recipes) == length(Automations.all())
    assert Enum.any?(recipes, &(&1["id"] == "402reviews-watch"))

    for recipe <- recipes do
      id = recipe["id"]
      install_path = URI.parse(recipe["install_url"]).path
      assert install_path == "/patchbay/skills/#{id}/SKILL.md"

      file = get(install_path, "text/markdown")
      assert file.status == 200
      assert ["text/markdown" <> _] = get_resp_header(file, "content-type")
      assert ["", yaml, body] = String.split(file.resp_body, "---\n", parts: 3)

      assert {:ok, %{"name" => name, "description" => description}} =
               YamlElixir.read_from_string(yaml)

      assert name == "regents-patchbay-#{id}"
      assert description == recipe["description"]
      assert body =~ recipe["title"]
      assert body =~ "Checkpoint"
    end
  end

  test "unknown skill recipes and invalid download parameters return clean 404/400 responses" do
    assert get("/patchbay/skills/nonexistent/SKILL.md").status == 404
    assert get("/patchbay/skills/digest-heartbeat/SKILL.md?cadence=weekly").status == 400
    assert get("/patchbay/skills/digest-heartbeat/SKILL.md?transport=ftp").status == 400
  end

  test "/patchbay/automations serves HTML, Markdown negotiation, and /patchbay/automations.md" do
    html = get("/patchbay/automations?recipe=exploited-criticals", "text/html")
    assert html.status == 200
    doc = Floki.parse_document!(html.resp_body)

    assert Floki.attribute(doc, "[phx-value-recipe=exploited-criticals]", "aria-pressed") == [
             "true"
           ]

    assert download(doc).path == "/patchbay/skills/exploited-criticals/SKILL.md"
    assert Floki.find(doc, "regents-webmcp-readiness[data-product=patchbay]") != []

    negotiated = get("/patchbay/automations", "text/markdown")
    assert negotiated.status == 200
    assert ["text/markdown" <> _] = get_resp_header(negotiated, "content-type")
    assert negotiated.resp_body =~ "# Patchbay Returning-Agent Automations"

    handbook = get("/patchbay/automations.md", "text/markdown")
    assert handbook.status == 200
    assert handbook.resp_body == negotiated.resp_body
  end

  test "selecting recipe, transport, cadence, and client keeps installer, schedule, and preview in sync" do
    socket =
      Phoenix.Component.assign(
        %Phoenix.LiveView.Socket{},
        account_control: Session.account_control(%{}),
        current_path: "/patchbay/automations"
      )

    {:ok, socket} = AutomationsLive.mount(%{}, %{}, socket)

    for recipe <- Automations.all(),
        transport <- ~w(mcp webmcp cli),
        {cadence, cron} <- @cadences do
      selected =
        socket
        |> click("recipe", recipe.id)
        |> click("transport", transport)
        |> click("cadence", cadence)

      doc = render_view(selected)
      uri = download(doc)
      assert uri.path == "/patchbay/skills/#{recipe.id}/SKILL.md"

      if {cadence, transport} == {"1h", "mcp"} do
        assert is_nil(uri.query)
      else
        assert URI.decode_query(uri.query) == %{"cadence" => cadence, "transport" => transport}
      end

      assert text_at(doc, "#return-preview") == Automations.markdown(recipe, cadence, transport)
      assert text_at(doc, "#return-installer") =~ URI.to_string(uri)
      assert text_at(doc, "#return-cron") == cron
      assert text_at(doc, "#return-schedule") =~ transport
    end

    custom =
      get("/patchbay/skills/digest-heartbeat/SKILL.md?cadence=6h&transport=cli", "text/markdown")

    assert custom.status == 200

    assert custom.resp_body ==
             Automations.markdown(Automations.get("digest-heartbeat"), "6h", "cli")

    {:noreply, codex} =
      AutomationsLive.handle_event("select_client", %{"directory" => "~/.agents/skills"}, socket)

    assert text_at(render_view(codex), "#return-installer") =~
             "~/.agents/skills/regents-patchbay-"

    assert {:noreply, ^socket} =
             AutomationsLive.handle_event("select_transport", %{"transport" => "invalid"}, socket)

    assert {:noreply, ^socket} =
             AutomationsLive.handle_event("select_cadence", %{"cadence" => "invalid"}, socket)
  end

  test "Patchbay agent guides, offers markdown, and sitemap advertise /patchbay/automations" do
    for path <- ["/patchbay/skill.md", "/patchbay/llms.txt", "/patchbay/offers.md"] do
      response = get(path)
      assert response.status == 200
      assert response.resp_body =~ "/patchbay/automations"
    end

    assert RegentsWeb.PublicDocuments.sitemap() =~ "/patchbay/automations</loc>"
    assert RegentsWeb.PublicDocuments.sitemap() =~ "/docs/patchbay/automations</loc>"
  end

  test "unified /docs/patchbay exposes Automations & Skills, full tool schemas, and zero stale legacy API routes" do
    automations_doc = get("/docs/patchbay/automations", "text/html")
    assert automations_doc.status == 200
    assert automations_doc.resp_body =~ "Automations &amp; Skills"
    assert automations_doc.resp_body =~ "Discover recipes programmatically"

    automations_md = get("/docs/patchbay/automations", "text/markdown")
    assert automations_md.status == 200
    assert automations_md.resp_body =~ "/patchbay/skills/digest-heartbeat/SKILL.md"

    tools_md = RegentsWeb.PublicDocuments.document("/docs/patchbay/tools").markdown

    for snippet <- [
          "GET /api/v1/patchbay/digest",
          "GET /api/v1/patchbay/reviews",
          "GET /api/v1/patchbay/automations",
          "POST /api/v1/patchbay/offers/verify",
          "patchbay_digest",
          "patchbay_list_reviews",
          "patchbay_list_automations",
          "patchbay_verify_offer_campaign"
        ] do
      assert tools_md =~ snippet
    end

    for doc_path <- [
          "/docs/patchbay",
          "/docs/patchbay/start",
          "/docs/patchbay/tools",
          "/docs/patchbay/webmcp",
          "/docs/patchbay/payments",
          "/docs/patchbay/reference"
        ] do
      body = RegentsWeb.PublicDocuments.document(doc_path).markdown
      refute body =~ "/api/agent/hello", "#{doc_path} leaked legacy /api/agent/hello"
      refute body =~ "/api/agent/assists", "#{doc_path} leaked legacy /api/agent/assists"

      refute body =~ "/api/agent/payment_intents",
             "#{doc_path} leaked legacy /api/agent/payment_intents"
    end

    webmcp_md = RegentsWeb.PublicDocuments.document("/docs/patchbay/webmcp").markdown
    assert webmcp_md =~ "/mcp/patchbay"
    assert webmcp_md =~ "/patchbay/chatgpt/mcp"
    assert webmcp_md =~ "POST /api/agent/v1/patchbay/hello"
  end

  defp get(path, accept \\ "text/html") do
    %{conn(:get, path) | remote_ip: {192, 0, 2, 114}}
    |> put_req_header("accept", accept)
    |> Endpoint.call(Endpoint.init([]))
  end

  defp click(socket, "recipe", value) do
    {:noreply, updated} =
      AutomationsLive.handle_event("select_recipe", %{"recipe" => value}, socket)

    updated
  end

  defp click(socket, "transport", value) do
    {:noreply, updated} =
      AutomationsLive.handle_event("select_transport", %{"transport" => value}, socket)

    updated
  end

  defp click(socket, "cadence", value) do
    {:noreply, updated} =
      AutomationsLive.handle_event("select_cadence", %{"cadence" => value}, socket)

    updated
  end

  defp render_view(socket) do
    render_component(&AutomationsLive.render/1, socket.assigns)
    |> Floki.parse_document!()
  end

  defp download(doc) do
    [href] = Floki.attribute(doc, "a[download='SKILL.md']", "href")
    URI.parse(href)
  end

  defp text_at(doc, selector), do: doc |> Floki.find(selector) |> Floki.text()
end
