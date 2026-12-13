defmodule RegentsWeb.KeyfleetSkillPacksTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]
  import Plug.Conn
  import Plug.Test

  alias RegentsWeb.{Endpoint, Keyfleet.AutomationsLive, Live.Session}

  @slugs ~w(classic personal leader trading yukon return)
  @start_pages %{
    "classic" => "/keyfleet/classic/1",
    "personal" => "/keyfleet/personal",
    "leader" => "/keyfleet/leader",
    "trading" => "/keyfleet/trading",
    "yukon" => "/docs/keyfleet/yukon",
    "return" => "/keyfleet/automations?pack=return"
  }
  @cadences %{
    "15m" => "*/15 * * * *",
    "1h" => "0 * * * *",
    "3h" => "0 */3 * * *",
    "24h" => "0 0 * * *"
  }

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)

    unless Process.whereis(Regents.PubSub),
      do: start_supervised!({Phoenix.PubSub, name: Regents.PubSub})

    unless Process.whereis(Regents.RateLimiter), do: start_supervised!(Regents.RateLimiter)
    unless Process.whereis(Endpoint), do: start_supervised!({Endpoint, server: false})
    :ok
  end

  test "the catalog installs every advertised pack and matches its YAML identity and scheduler recipes" do
    catalog = get("/api/v1/keyfleet/skills", "application/json")
    assert catalog.status == 200
    assert ["application/json" <> _] = get_resp_header(catalog, "content-type")
    %{"skills" => skills, "handbook_url" => handbook} = Jason.decode!(catalog.resp_body)

    for connector <- ~w(/mcp /mcp/keyfleet) do
      assert hosted_catalog(connector) == Jason.decode!(catalog.resp_body)
    end

    assert Enum.map(skills, & &1["slug"]) == @slugs
    assert get(URI.parse(handbook).path, "text/markdown").status == 200

    for pack <- skills do
      slug = pack["slug"]
      path = URI.parse(pack["install_url"]).path
      assert path == "/keyfleet/skills/#{slug}/SKILL.md"
      file = get(path, "text/markdown")
      assert file.status == 200
      assert ["text/markdown" <> _] = get_resp_header(file, "content-type")
      assert ["", yaml, body] = String.split(file.resp_body, "---\n", parts: 3)

      assert {:ok, %{"name" => name, "description" => description}} =
               YamlElixir.read_from_string(yaml)

      assert name == "regents-#{slug}"
      assert description == pack["description"]
      assert body =~ pack["title"]
      assert body =~ "<https://regents.sh#{@start_pages[slug]}>"
      assert body =~ "checkpoint"
      assert Enum.sort(Map.keys(pack["transports"])) == ~w(cli mcp webmcp)

      for {cadence, cron} <- @cadences do
        assert pack["schedules"][cadence]["cron"] == cron

        assert pack["schedules"][cadence]["schedule"] =~
                 if(cadence == "15m", do: "/loop 15m", else: "/schedule")
      end
    end
  end

  test "unknown packs and invalid download settings return an error instead of installing another recipe" do
    assert get("/keyfleet/skills/missing/SKILL.md").status == 404
    assert get("/keyfleet/skills/classic/SKILL.md?cadence=weekly").status == 400
    assert get("/keyfleet/skills/classic/SKILL.md?transport[]=cli").status == 400
  end

  test "the hub renders the chosen playbook and /keyfleet/skills permanently redirects to /keyfleet/automations" do
    response = get("/keyfleet/automations?pack=personal")
    assert response.status == 200
    doc = Floki.parse_document!(response.resp_body)
    assert Floki.attribute(doc, "[phx-value-pack=personal]", "aria-pressed") == ["true"]
    assert download(doc).path == "/keyfleet/skills/personal/SKILL.md"
    assert Floki.find(doc, "regents-webmcp-readiness[data-product=keyfleet]") != []

    redirect = get("/keyfleet/skills?pack=personal")
    assert redirect.status == 301
    assert get_resp_header(redirect, "location") == ["/keyfleet/automations?pack=personal"]
  end

  test "playbook, transport and cadence controls update the installer, preview and schedule together" do
    socket =
      Phoenix.Component.assign(
        %Phoenix.LiveView.Socket{},
        account_control: Session.account_control(%{}),
        current_path: "/keyfleet/automations"
      )

    {:ok, socket} = AutomationsLive.mount(%{}, %{}, socket)

    for slug <- @slugs, transport <- ~w(cli mcp webmcp), {cadence, cron} <- @cadences do
      selected =
        socket
        |> click("pack", slug)
        |> click("transport", transport)
        |> click("cadence", cadence)

      doc = render_view(selected)
      uri = download(doc)
      assert uri.path == "/keyfleet/skills/#{slug}/SKILL.md"

      if {cadence, transport} == {"1h", "mcp"} do
        assert is_nil(uri.query)
      else
        assert URI.decode_query(uri.query) == %{"cadence" => cadence, "transport" => transport}
      end

      assert text_at(doc, "#return-preview") ==
               get(URI.to_string(uri)).resp_body

      assert text_at(doc, "#return-installer") =~ URI.to_string(uri)
      assert text_at(doc, "#return-cron") == cron
      assert text_at(doc, "#return-schedule") =~ transport

      assert Floki.attribute(doc, "[phx-value-transport=#{transport}]", "aria-pressed") == [
               "true"
             ]
    end

    assert {:noreply, ^socket} =
             AutomationsLive.handle_event("select_transport", %{"transport" => "unknown"}, socket)

    assert {:noreply, ^socket} =
             AutomationsLive.handle_event("select_cadence", %{"cadence" => []}, socket)
  end

  test "every crawler entry links directly to each fleet and installable file" do
    for entry <- ~w(/llms.txt /keyfleet/llms.txt /keyfleet/agents.md /keyfleet/skill.md) do
      response = get(entry)
      assert response.status == 200

      for path <- ~w(personal trading automations),
          do: assert(response.resp_body =~ "/keyfleet/#{path}")

      for slug <- @slugs, do: assert(response.resp_body =~ "/keyfleet/skills/#{slug}/SKILL.md")
    end
  end

  test "product-specific guides and the generated guides lead back to the cross-product pack" do
    for product <- ~w(autolaunch patchbay techtree), file <- ~w(llms.txt skill.md) do
      response = get("/#{product}/#{file}")
      assert response.status == 200
      assert response.resp_body =~ "/keyfleet/skills/return/SKILL.md"
      assert response.resp_body =~ "/keyfleet/automations?pack=return"
    end
  end

  test "the shared kit advertises each product's own MCP, browser and CLI access" do
    settings = [
      autolaunch_base_deployment:
        Application.app_dir(:regents, "priv/autolaunch/deployment/base.json"),
      autolaunch_base_deployment_id: "base-mainnet",
      autolaunch_base_stocks_deployment:
        Application.app_dir(:regents, "priv/autolaunch/deployment/base-stocks.json")
    ]

    previous = for {key, _} <- settings, do: {key, Application.fetch_env(:regents, key)}
    Application.put_all_env(regents: settings)

    on_exit(fn ->
      for {key, old} <- previous do
        case old do
          {:ok, val} -> Application.put_env(:regents, key, val)
          :error -> Application.delete_env(:regents, key)
        end
      end
    end)

    # The Techtree Docs mount reads the active release from Postgres. The index
    # itself, including the access kit, can be rendered with its real page component.
    pages = [
      {"patchbay", page_html("/patchbay/about")},
      {"autolaunch", page_html("/autolaunch/how-it-works")},
      {"techtree", render_component(&RegentsWeb.Techtree.DocsLive.render/1, guide: nil)}
    ]

    for {product, html} <- pages do
      doc = Floki.parse_document!(html)
      assert Floki.find(doc, "regents-webmcp-readiness[data-product=#{product}]") != []
      assert text_at(doc, ".agent-return") =~ "https://regents.sh/mcp/#{product}"
      assert text_at(doc, ".agent-return") =~ "regents tools --scope #{product}"

      assert Floki.attribute(doc, ".agent-return a", "href") == [
               "/api/v1/#{product}/capabilities",
               "/keyfleet/automations?pack=return"
             ]
    end
  end

  defp hosted_catalog(connector) do
    name = "keyfleet_skills_list"
    version = "2026-07-28"

    rpc = %{
      jsonrpc: "2.0",
      id: 1,
      method: "tools/call",
      params: %{
        name: name,
        arguments: %{},
        _meta: %{
          "io.modelcontextprotocol/protocolVersion" => version,
          "io.modelcontextprotocol/clientCapabilities" => %{}
        }
      }
    }

    response =
      %{conn(:post, connector, Jason.encode!(rpc)) | remote_ip: unique_ip()}
      |> put_req_header("content-type", "application/json")
      |> put_req_header("mcp-protocol-version", version)
      |> put_req_header("mcp-method", "tools/call")
      |> put_req_header("mcp-name", name)
      |> Endpoint.call(Endpoint.init([]))

    assert response.status == 200
    assert %{"result" => %{"content" => [%{"text" => json}]}} = Jason.decode!(response.resp_body)
    Jason.decode!(json)
  end

  defp page_html(path) do
    response = get(path)
    assert response.status == 200
    response.resp_body
  end

  defp click(socket, key, value) do
    [button] = Floki.find(render_view(socket), "button[phx-value-#{key}='#{value}']")
    [event] = Floki.attribute(button, "phx-click")
    {:noreply, updated} = AutomationsLive.handle_event(event, %{key => value}, socket)
    updated
  end

  defp render_view(socket),
    do: render_component(&AutomationsLive.render/1, socket.assigns) |> Floki.parse_document!()

  defp text_at(doc, selector), do: doc |> Floki.find(selector) |> Floki.text()

  defp download(doc),
    do: doc |> Floki.attribute("a[download='SKILL.md']", "href") |> List.first() |> URI.parse()

  defp get(path, accept \\ "*/*"),
    do:
      %{conn(:get, path) | remote_ip: unique_ip()}
      |> put_req_header("accept", accept)
      |> Endpoint.call(Endpoint.init([]))

  defp unique_ip do
    n = System.unique_integer([:positive])
    {10, 242, rem(div(n, 250), 250) + 1, rem(n, 250) + 1}
  end
end
