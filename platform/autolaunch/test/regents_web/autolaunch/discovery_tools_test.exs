defmodule RegentsWeb.Autolaunch.DiscoveryToolsTest do
  use ExUnit.Case, async: true

  alias RegentsWeb.Autolaunch.AgentTools.Market
  alias RegentsWeb.Autolaunch.{DiscoveryController, OpenApi}
  alias RegentsWeb.McpConnectors

  @cli_file Path.expand("../../../../../cli/autolaunch/commands.json", __DIR__)
  @commands File.read!(@cli_file) |> Jason.decode!() |> Map.fetch!("commands")

  defp disabled_tools do
    for {env_key, tool_name} <- [
          agent_finish: "autolaunch_finish_prepare",
          agent_staking: "autolaunch_stake_prepare",
          autolaunch_options: "autolaunch_options_markets",
          autolaunch_options: "autolaunch_options_preview",
          autolaunch_options: "autolaunch_options_positions"
        ],
        Application.get_env(:regents, env_key, :off) != :on,
        into: MapSet.new(),
        do: tool_name
  end

  test "the scoped server includes the hosted counterpart of every Autolaunch browser tool" do
    {:ok, %{"tools" => tools}} = Regents.SiteTools.manifest("autolaunch")
    allowed = McpConnectors.allowed_tools(:autolaunch) |> MapSet.new(&Atom.to_string/1)
    disabled = disabled_tools()

    for tool <- tools, not MapSet.member?(disabled, tool["name"]) do
      assert MapSet.member?(allowed, tool["interfaces"]["mcp"]), tool["name"]
    end
  end

  test "every published CLI command reaches the same OpenAPI operation and Phoenix route" do
    spec = OpenApi.document()

    for command <- @commands do
      %{"operation_id" => operation, "method" => method, "path" => path} = command
      assert get_in(spec, ["paths", path, String.downcase(method), "operationId"]) == operation

      example = Regex.replace(~r/\{\w+\}/, path, "example")
      route = Phoenix.Router.route_info(RegentsWeb.Router, method, example, "regents.sh")
      assert %{plug: _controller} = route, "#{method} #{path}"
    end
  end

  test "each CLI command shares its HTTP route and inputs with its browser and hosted tools" do
    {:ok, %{"tools" => tools}} = Regents.SiteTools.manifest("autolaunch")
    commands = Map.new(@commands, &{&1["webmcp"], &1})
    disabled = disabled_tools()

    hosted =
      :regents
      |> Application.fetch_env!(:ash_domains)
      |> Enum.filter(&(AshAi in Spark.extensions(&1)))
      |> Enum.flat_map(&AshAi.Info.tools/1)
      |> Map.new(&{to_string(&1.name), &1})

    core_cli = %{
      "regents_agent_whoami" => "regents whoami",
      "regents_agent_pair" => "regents pair",
      "regents_return_brief" => "regents brief",
      "regents_account_overview" => "regents overview"
    }

    for tool <- tools, not MapSet.member?(disabled, tool["name"]) do
      cli = Map.fetch!(commands, tool["name"])
      mcp = tool["interfaces"]["mcp"]
      expected_cli = Map.get(core_cli, mcp, "regents call #{mcp} --scope autolaunch")
      assert tool["interfaces"]["cli"]["command"] == expected_cli
      assert tool["route"] == cli["method"] <> " " <> cli["path"]

      fields =
        for key <- ~w(arguments flags stdin_fields),
            input <- Map.get(cli, key, []),
            do: input["field"]

      browser = tool["input_schema"]["properties"] |> Map.keys() |> MapSet.new()
      assert MapSet.new(fields) == browser, tool["name"]

      remote = Map.fetch!(hosted, tool["interfaces"]["mcp"])
      action = Ash.Resource.Info.action(remote.resource, remote.action)
      assert MapSet.new(action.arguments, &to_string(&1.name)) == browser, tool["name"]
    end
  end

  test "the published contract requires a request proof on every protected CLI operation" do
    contract = OpenApi.document()

    for command <- @commands do
      operation = contract["paths"][command["path"]][String.downcase(command["method"])]
      security = Map.get(operation, "security", [])

      case command["authority"] do
        "public" ->
          assert security == []

        level when level in ["signed_agent", "paired_agent"] ->
          assert %{"SiwaProof" => []} in security, command["command"]
      end
    end

    assert contract["components"]["securitySchemes"]["SiwaProof"]["in"] == "header"
  end

  test "the published stock filters and symbol argument match the CLI and the browser" do
    spec = OpenApi.document()
    {:ok, %{"tools" => tools}} = Regents.SiteTools.manifest("autolaunch")

    for cli <- @commands, cli["command"] in ["stocks list", "stocks show <symbol>"] do
      tool = Enum.find(tools, &(&1["name"] == cli["webmcp"]))
      parameters = get_in(spec, ["paths", cli["path"], "get", "parameters"])
      fields = Map.get(cli, "flags", []) ++ Map.get(cli, "arguments", [])

      assert Enum.sort(Map.keys(tool["input_schema"]["properties"])) ==
               Enum.sort(Enum.map(fields, & &1["field"]))

      for param <- parameters do
        field = Enum.find(fields, &(&1["field"] == param["name"]))
        assert field["in"] == param["in"]
        assert field["type"] == param["schema"]["type"]
        assert field["enum"] == param["schema"]["enum"]
      end
    end
  end

  test "filtered HTTP and MCP stock searches return the same records" do
    params = %{"q" => "NVDA", "chain" => "base", "availability" => "available"}
    assert %{status: 200, resp_body: body} = get(:stocks, params)
    assert {:ok, result} = hosted(:stocks, params)
    assert Jason.decode!(body) == json(result)
    assert [%{symbol: "NVDAc"}] = result.stocks
  end

  test "a directory result can be read unchanged by symbol over either interface" do
    assert {:ok, %{stocks: [row | _]}} = hosted(:stocks, %{"chain" => "robinhood", "q" => "NVDA"})
    assert {:ok, ^row} = hosted(:stock, %{symbol: row.symbol})
    assert Jason.decode!(get(:stock, %{"symbol" => row.symbol}).resp_body) == json(row)
  end

  test "stock lookups distinguish an unknown symbol from an empty search" do
    assert %{status: 404, resp_body: missing} = get(:stock, %{"symbol" => "MISSING-STOCK"})
    assert Jason.decode!(missing)["error"]["code"] == "stock_not_found"
    assert %{status: 200, resp_body: list} = get(:stocks, %{"q" => "MISSING-STOCK"})
    assert %{"stocks" => [], "count" => 0} = Jason.decode!(list)
    assert {:error, _} = hosted(:stock, %{symbol: "MISSING-STOCK"})
  end

  test "both stock interfaces refuse unknown filters" do
    assert get(:stocks, %{"chain" => "polygon"}).status == 400
    assert get(:stocks, %{"availability" => "waitlisted"}).status == 400
    assert {:error, _} = hosted(:stocks, %{chain: "polygon"})
    assert {:error, _} = hosted(:stocks, %{availability: "waitlisted"})
  end

  test "read endpoints refuse unexpected inputs instead of ignoring them" do
    for action <- [:stocks, :stock, :opportunities, :automations] do
      assert get(action, %{"unknown" => "value"}).status == 400
      assert {:error, _} = hosted(action, %{"unknown" => "value"})
    end
  end

  test "radar categories, next commands and timestamps are usable through HTTP and MCP" do
    assert {:ok, radar} = hosted(:opportunities, %{})
    assert %{status: 200, resp_body: body} = get(:opportunities, %{})
    response = Jason.decode!(body)
    assert response["opportunities"] == json(radar.opportunities)
    assert {:ok, _instant, 0} = DateTime.from_iso8601(response["generated_at"])
    assert {:ok, _instant, 0} = DateTime.from_iso8601(radar.generated_at)
    allowed = McpConnectors.allowed_tools(:autolaunch) |> MapSet.new(&Atom.to_string/1)
    for row <- radar.opportunities, do: assert(MapSet.member?(allowed, row.mcp.name))
  end

  test "every recurring schedule resolves to the same public operation across its three agent interfaces" do
    {:ok, %{"tools" => tools}} = Regents.SiteTools.manifest("autolaunch")
    assert {:ok, response} = hosted(:automations, %{})
    assert Jason.decode!(get(:automations, %{}).resp_body) == json(response)

    for playbook <- response.automations do
      tool = Enum.find(tools, &(&1["name"] == playbook.webmcp.name))
      assert tool["interfaces"]["mcp"] == playbook.mcp.name
      assert tool["requires"] == "none"
      assert playbook.mcp.arguments == playbook.webmcp.arguments
      command = tool["interfaces"]["cli"]["command"]
      assert String.starts_with?(playbook.cli, command)
    end
  end

  test "every discovery response, including refusals, conforms to its published JSON schema" do
    spec = OpenApi.document()

    cases = [
      {:stocks, %{}, "stocks", 200},
      {:stocks, %{"chain" => "unknown"}, "stocks", 400},
      {:stock, %{"symbol" => "NVDAc"}, "stocks/{symbol}", 200},
      {:stock, %{"symbol" => "MISSING-STOCK"}, "stocks/{symbol}", 404},
      {:stock, %{"symbol" => "NVDAc", "extra" => "1"}, "stocks/{symbol}", 400},
      {:opportunities, %{}, "opportunities", 200},
      {:automations, %{}, "automations", 200}
    ]

    for {action, params, suffix, status} <- cases do
      conn = get(action, params)
      assert conn.status == status
      assert ["application/json" <> _charset] = Plug.Conn.get_resp_header(conn, "content-type")

      response =
        spec["paths"]["/api/v1/autolaunch/" <> suffix]["get"]["responses"][to_string(status)]

      schema =
        Map.put(
          response["content"]["application/json"]["schema"],
          "components",
          spec["components"]
        )

      assert :ok == ExJsonSchema.Validator.validate(schema, Jason.decode!(conn.resp_body))
    end
  end

  test "every component reference in the published product contract resolves locally" do
    contract = OpenApi.document()
    refs = Regex.scan(~r/"\$ref":"([^"]+)"/, Jason.encode!(contract), capture: :all_but_first)
    assert refs != []

    for [ref] <- refs do
      assert "#/" <> path = ref
      assert is_map(get_in(contract, String.split(path, "/"))), ref
    end
  end

  defp get(action, params) do
    apply(DiscoveryController, action, [Plug.Test.conn(:get, "/"), params])
  end

  defp hosted(action, params) do
    Market |> Ash.ActionInput.for_action(action, params) |> Ash.run_action(actor: nil)
  end

  defp json(term), do: term |> Jason.encode!() |> Jason.decode!()
end
