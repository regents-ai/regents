defmodule RegentsWeb.Autolaunch.AgentTools.FeatureEnabled do
  @moduledoc false
  use Ash.Policy.SimpleCheck

  @flags ~w(exposure agent_bids agent_robinhood_bids agent_launches agent_finish agent_staking)a

  @impl true
  def describe(opts), do: "Autolaunch feature #{Keyword.fetch!(opts, :feature)} is enabled"

  @impl true
  def match?(_actor, _context, opts) do
    case Keyword.fetch!(opts, :feature) do
      :trade ->
        match?({:ok, _}, Application.fetch_env(:regents, :autolaunch_base_deployment)) or
          match?({:ok, _}, Application.fetch_env(:regents, :autolaunch_robinhood_deployment))

      flag when flag in @flags ->
        Application.get_env(:regents, flag, :off) == :on
    end
  end
end
