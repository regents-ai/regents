defmodule Regents.Keyfleet.Checks.AgentActor do
  @moduledoc false
  use Ash.Policy.SimpleCheck

  @impl true
  def describe(_), do: "actor is a verified Keyfleet wallet principal"

  @impl true
  def match?(actor, _context, _opts),
    do: Application.fetch_env!(:regents, :policy_adapters).agent_actor.valid?(actor)
end
