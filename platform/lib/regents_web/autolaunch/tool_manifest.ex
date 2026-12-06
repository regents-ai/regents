defmodule RegentsWeb.Autolaunch.ToolManifest do
  @moduledoc false
  @path Application.app_dir(:regents, "priv/autolaunch/tool_manifest.json")
  @external_resource @path
  @manifest @path |> File.read!() |> Jason.decode!()
  @covered_calls_path Application.app_dir(:regents, "priv/autolaunch/covered_calls_tools.json")
  @external_resource @covered_calls_path
  @covered_calls @covered_calls_path |> File.read!() |> Jason.decode!() |> Map.fetch!("tools")
  @exposure_path Application.app_dir(:regents, "priv/autolaunch/exposure_tools.json")
  @external_resource @exposure_path
  @exposure @exposure_path |> File.read!() |> Jason.decode!() |> Map.fetch!("tools")
  @earn_path Application.app_dir(:regents, "priv/autolaunch/earn_tools.json")
  @external_resource @earn_path
  @earn @earn_path |> File.read!() |> Jason.decode!() |> Map.fetch!("tools")
  @trade_path Application.app_dir(:regents, "priv/autolaunch/trade_tools.json")
  @external_resource @trade_path
  @trade @trade_path |> File.read!() |> Jason.decode!() |> Map.fetch!("tools")
  @agent_bids_path Application.app_dir(:regents, "priv/autolaunch/agent_bids_tools.json")
  @external_resource @agent_bids_path
  @agent_bids @agent_bids_path |> File.read!() |> Jason.decode!() |> Map.fetch!("tools")

  @agent_robinhood_bids_path Application.app_dir(
                               :regents,
                               "priv/autolaunch/agent_robinhood_bids_tools.json"
                             )
  @external_resource @agent_robinhood_bids_path
  @agent_robinhood_bids @agent_robinhood_bids_path
                        |> File.read!()
                        |> Jason.decode!()
                        |> Map.fetch!("tools")

  @agent_launches_path Application.app_dir(:regents, "priv/autolaunch/agent_launches_tools.json")
  @external_resource @agent_launches_path
  @agent_launches @agent_launches_path |> File.read!() |> Jason.decode!() |> Map.fetch!("tools")
  @agent_finish_path Application.app_dir(:regents, "priv/autolaunch/agent_finish_tools.json")
  @external_resource @agent_finish_path
  @agent_finish @agent_finish_path |> File.read!() |> Jason.decode!() |> Map.fetch!("tools")
  @agent_stake_path Application.app_dir(:regents, "priv/autolaunch/agent_stake_tools.json")
  @external_resource @agent_stake_path
  @agent_stake @agent_stake_path |> File.read!() |> Jason.decode!() |> Map.fetch!("tools")
  @agent_swap_path Application.app_dir(:regents, "priv/autolaunch/agent_swap_tools.json")
  @external_resource @agent_swap_path
  @agent_swap @agent_swap_path |> File.read!() |> Jason.decode!() |> Map.fetch!("tools")
  @agent_payment_path Application.app_dir(:regents, "priv/autolaunch/agent_payment_tools.json")
  @external_resource @agent_payment_path
  @agent_payment @agent_payment_path |> File.read!() |> Jason.decode!() |> Map.fetch!("tools")

  def features do
    [
      {"covered_calls", Regents.Autolaunch.CoveredCalls.Deployment.enabled?()},
      {"exposure", Regents.Autolaunch.Exposure.Deployment.enabled?()},
      {"earn", Regents.Autolaunch.Earn.Catalog.enabled?()},
      {"trade", Regents.Autolaunch.Trade.Catalog.enabled?()},
      {"agent_bids", Regents.Autolaunch.AgentBid.enabled?()},
      {"agent_robinhood_bids", Regents.Autolaunch.AgentRobinhoodBid.enabled?()},
      {"agent_launches", Regents.Autolaunch.AgentLaunch.enabled?()},
      {"agent_finish", Regents.Autolaunch.AgentFinish.enabled?()},
      {"agent_staking", Regents.Autolaunch.AgentStake.enabled?()},
      {"agent_swaps", Regents.Autolaunch.AgentSwap.enabled?()},
      {"agent_payments", Regents.Autolaunch.AgentPayment.enabled?()}
    ]
    |> Enum.filter(&elem(&1, 1))
    |> Enum.map(&elem(&1, 0))
  end

  def current do
    case page_tools() do
      [] ->
        @manifest

      added ->
        %{@manifest | "tools" => @manifest["tools"] ++ added}
    end
  end

  def tools, do: current()["tools"]

  @feature_tools [
    {"covered_calls", @covered_calls},
    {"exposure", @exposure},
    {"earn", @earn},
    {"trade", @trade},
    {"agent_bids", @agent_bids},
    {"agent_robinhood_bids", @agent_robinhood_bids},
    {"agent_launches", @agent_launches},
    {"agent_finish", @agent_finish},
    {"agent_staking", @agent_stake},
    {"agent_swaps", @agent_swap},
    {"agent_payments", @agent_payment}
  ]

  def catalog do
    enabled = MapSet.new(features())

    features =
      Enum.flat_map(@feature_tools, fn {name, tools} ->
        if MapSet.member?(enabled, name),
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
