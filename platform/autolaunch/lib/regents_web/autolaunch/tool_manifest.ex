defmodule RegentsWeb.Autolaunch.ToolManifest do
  @moduledoc false
  @manifest_path Application.app_dir(:regents, "priv/autolaunch/tool_manifest.json")
  @external_resource @manifest_path
  @manifest @manifest_path |> File.read!() |> Jason.decode!()

  @feature_files [
    {"covered_calls", "covered_calls_tools.json"},
    {"options", "options_tools.json"},
    {"exposure", "exposure_tools.json"},
    {"earn", "earn_tools.json"},
    {"trade", "trade_tools.json"},
    {"agent_bids", "agent_bids_tools.json"},
    {"agent_robinhood_bids", "agent_robinhood_bids_tools.json"},
    {"agent_launches", "agent_launches_tools.json"},
    {"agent_finish", "agent_finish_tools.json"},
    {"agent_staking", "agent_stake_tools.json"},
    {"agent_swaps", "agent_swap_tools.json"},
    {"agent_payments", "agent_payment_tools.json"}
  ]

  for {_, file} <- @feature_files,
      do: @external_resource(Application.app_dir(:regents, "priv/autolaunch/" <> file))

  @feature_tools (for {name, file} <- @feature_files do
                    {name,
                     :regents
                     |> Application.app_dir("priv/autolaunch/" <> file)
                     |> File.read!()
                     |> Jason.decode!()
                     |> Map.fetch!("tools")}
                  end)

  def features do
    for {name, mod} <- [
          {"covered_calls", Regents.Autolaunch.CoveredCalls.Deployment},
          {"options", Regents.Autolaunch.Options.Config},
          {"exposure", Regents.Autolaunch.Exposure.Deployment},
          {"earn", Regents.Autolaunch.Earn.Catalog},
          {"trade", Regents.Autolaunch.Trade.Catalog},
          {"agent_bids", Regents.Autolaunch.AgentBid},
          {"agent_robinhood_bids", Regents.Autolaunch.AgentRobinhoodBid},
          {"agent_launches", Regents.Autolaunch.AgentLaunch},
          {"agent_finish", Regents.Autolaunch.AgentFinish},
          {"agent_staking", Regents.Autolaunch.AgentStake},
          {"agent_swaps", Regents.Autolaunch.AgentSwap},
          {"agent_payments", Regents.Autolaunch.AgentPayment}
        ],
        mod.enabled?(),
        do: name
  end

  def current do
    case page_tools() do
      [] -> @manifest
      added -> %{@manifest | "tools" => @manifest["tools"] ++ added}
    end
  end

  def tools, do: current()["tools"]

  def catalog do
    Regents.SiteTools.normalize_v2_cli(
      "autolaunch",
      %{@manifest | "tools" => @manifest["tools"] ++ feature_tools(:catalog)}
    )
  end

  def page_tools, do: feature_tools(:active)

  defp feature_tools(mode) do
    on = MapSet.new(features())

    Enum.flat_map(@feature_tools, fn {name, tools} ->
      cond do
        MapSet.member?(on, name) -> tools
        mode == :catalog -> Enum.map(tools, &Map.put(&1, "availability", "unavailable"))
        true -> []
      end
    end)
  end
end
