defmodule RegentsWeb.KeyfleetTradingParityTest do
  use ExUnit.Case, async: true

  alias Regents.Keyfleet.Capabilities
  alias RegentsWeb.Keyfleet.AgentTools
  alias RegentsWeb.Keyfleet.AgentTools.Public.Answer
  alias RegentsWeb.Keyfleet.Plugs.AgentRequest
  alias RegentsWeb.{McpConnectors, Router}

  @public ~w(fleet_season fleet_seasons_leaderboard fleet_trading_takes)
  @signed ~w(personal_fleets_list seasons_leaderboard trading_takes_list trading_takes_open
    trading_takes_revise trading_takes_fork trading_takes_verify trading_takes_falsify
    trading_takes_critique trading_paper_order trading_paper_ledger)

  test "the CLI operations resolve to the hosted actions, HTTP routes and OpenAPI inputs" do
    public = Application.app_dir(:regents, "priv/keyfleet/public")
    cli = public |> Path.join("commands.json") |> File.read!() |> Jason.decode!()
    api = public |> Path.join("openapi.json") |> File.read!() |> Jason.decode!()
    manifest = Map.new(Capabilities.tools(), &{&1["name"], &1})
    hosted = MapSet.new(AshAi.Info.tools(AgentTools), &Atom.to_string(&1.name))

    for name <- @public ++ @signed do
      tool = Map.fetch!(manifest, name)
      command = Enum.find(cli["commands"], &(&1["webmcp"] == name))
      operation = api["paths"][command["path"]][String.downcase(command["method"])]
      assert tool["route"] == command["method"] <> " " <> command["path"]
      assert operation["operationId"] == command["operation_id"]
      assert "keyfleet_#{name}" in hosted
      assert McpConnectors.auth_required_tool?(:keyfleet, "keyfleet_#{name}") == name in @signed
      assert operation["security"] == [] == name in @public

      parameters =
        (operation["parameters"] || [])
        |> Enum.map(fn
          %{"$ref" => "#/components/parameters/" <> ref} ->
            get_in(api, ["components", "parameters", ref])

          param ->
            param
        end)
        |> Enum.filter(&(&1["in"] in ["path", "query"]))
        |> Enum.map(& &1["name"])

      body =
        get_in(operation, ["requestBody", "content", "application/json", "schema", "properties"])

      assert Enum.sort(parameters ++ Map.keys(body || %{})) ==
               Enum.sort(Map.keys(tool["input_schema"]["properties"]))

      path = Regex.replace(~r/\{[^}]+\}/, command["path"], "1")
      assert %{plug: _} = Phoenix.Router.route_info(Router, command["method"], path, "regents.sh")
    end

    assert McpConnectors.auth_required_tool?(:keyfleet, "unknown_future_write")
  end

  test "public reads on a private slug or unknown fleet return the same refusal even with a caller" do
    for action <- [:fleet_trading_takes, :fleet_seasons_leaderboard],
        fleet_id <- ["pf_unlisted", "unknown_fleet"] do
      assert {404, %{error: %{code: "fleet_unknown"}}, nil} =
               Answer.answer(action, %{"fleet_id" => fleet_id}, %{role: :system}, nil)
    end
  end

  test "signed trading requests accept their fields and reject extra fields and invalid types" do
    base = "/api/v1/keyfleet/agent/fleets/trading_alpha"
    path = base <> "/trading/takes"
    take = %{"symbol" => "BTC-USD", "title" => "Thesis", "thesis" => "Evidence"}
    assert :ok == AgentRequest.check_body(path, take)
    assert :invalid == AgentRequest.check_body(path, Map.put(take, "actor", "owner"))
    assert :invalid == AgentRequest.check_body(path, Map.put(take, "confidence_bps", "8000"))
    assert :out_of_range == AgentRequest.check_body(path, Map.put(take, "confidence_bps", 10_001))

    assert :ok ==
             AgentRequest.check_body(base <> "/seasons/leaderboard/read", %{"horizon" => "all"})

    assert :invalid == AgentRequest.check_body(base <> "/seasons/show", %{"horizon" => "all"})
    assert :ok == AgentRequest.check_body(path <> "/list", %{"state" => "verified"})
  end
end
