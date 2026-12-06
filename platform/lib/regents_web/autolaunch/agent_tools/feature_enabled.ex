defmodule RegentsWeb.Autolaunch.AgentTools.FeatureEnabled do
  @moduledoc false
  use Ash.Policy.SimpleCheck

  @impl true
  def describe(opts), do: "Autolaunch feature #{Keyword.fetch!(opts, :feature)} is enabled"

  @impl true
  def match?(_actor, _context, opts) do
    case Keyword.fetch!(opts, :feature) do
      :trade ->
        match?({:ok, _}, Application.fetch_env(:regents, :autolaunch_base_deployment)) or
          match?({:ok, _}, Application.fetch_env(:regents, :autolaunch_robinhood_deployment))

      :exposure ->
        Application.get_env(:regents, :exposure, :off) == :on

      :agent_bids ->
        Application.get_env(:regents, :agent_bids, :off) == :on

      :agent_robinhood_bids ->
        Application.get_env(:regents, :agent_robinhood_bids, :off) == :on

      :agent_launches ->
        Application.get_env(:regents, :agent_launches, :off) == :on

      :agent_finish ->
        Application.get_env(:regents, :agent_finish, :off) == :on

      :agent_staking ->
        Application.get_env(:regents, :agent_staking, :off) == :on
    end
  end
end
