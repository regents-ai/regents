defmodule RegentsWeb.Autolaunch.ToolManifest do
  @moduledoc false
  @manifest_path Application.app_dir(:regents, "priv/autolaunch/tool_manifest.json")
  @external_resource @manifest_path
  @manifest @manifest_path |> File.read!() |> Jason.decode!()

  @feature_specs [
    {"covered_calls", "covered_calls_tools.json", Regents.Autolaunch.CoveredCalls.Deployment},
    {"exposure", "exposure_tools.json", Regents.Autolaunch.Exposure.Deployment},
    {"earn", "earn_tools.json", Regents.Autolaunch.Earn.Catalog},
    {"trade", "trade_tools.json", Regents.Autolaunch.Trade.Catalog},
    {"agent_bids", "agent_bids_tools.json", Regents.Autolaunch.AgentBid},
    {"agent_robinhood_bids", "agent_robinhood_bids_tools.json",
     Regents.Autolaunch.AgentRobinhoodBid},
    {"agent_launches", "agent_launches_tools.json", Regents.Autolaunch.AgentLaunch},
    {"agent_finish", "agent_finish_tools.json", Regents.Autolaunch.AgentFinish},
    {"agent_staking", "agent_stake_tools.json", Regents.Autolaunch.AgentStake},
    {"agent_swaps", "agent_swap_tools.json", Regents.Autolaunch.AgentSwap},
    {"agent_payments", "agent_payment_tools.json", Regents.Autolaunch.AgentPayment}
  ]

  for {_, file, _} <- @feature_specs,
      do: @external_resource(Application.app_dir(:regents, "priv/autolaunch/" <> file))

  @feature_tools (for {name, file, _} <- @feature_specs do
                    {name,
                     :regents
                     |> Application.app_dir("priv/autolaunch/" <> file)
                     |> File.read!()
                     |> Jason.decode!()
                     |> Map.fetch!("tools")}
                  end)

  def features, do: for({name, _, mod} <- @feature_specs, mod.enabled?(), do: name)

  def current do
    case page_tools() do
      [] -> @manifest
      added -> %{@manifest | "tools" => @manifest["tools"] ++ added}
    end
  end

  def tools, do: current()["tools"]

  def catalog do
    on = MapSet.new(features())

    features =
      Enum.flat_map(@feature_tools, fn {name, tools} ->
        if MapSet.member?(on, name),
          do: tools,
          else: Enum.map(tools, &Map.put(&1, "availability", "unavailable"))
      end)

    %{@manifest | "tools" => @manifest["tools"] ++ features}
  end

  def page_tools do
    on = MapSet.new(features())

    Enum.flat_map(@feature_tools, fn {name, tools} ->
      if MapSet.member?(on, name), do: tools, else: []
    end)
  end
end
