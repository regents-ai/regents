defmodule Regents.Keyfleet.Graph.Checks.KeyActorCheck do
  @moduledoc """
  Leaf `Ash.Policy.SimpleCheck` adapter forwarding to
  `Regents.Keyfleet.Graph.Checks.KeyActor.match?/3` via `:policy_adapters` so
  resources referencing this policy check do not inherit compile-time
  dependencies on the full Keyfleet chain/keys/fleets graph.
  """
  use Ash.Policy.SimpleCheck

  @impl true
  def describe(_opts),
    do:
      "actor owns or holds a shard of the key it acts as, or is an agent paired with " <>
        "its owner, today, while the fleet's ownership is fresh and the key's edits are " <>
        "not restricted"

  @impl true
  def match?(actor, context, opts) do
    Application.fetch_env!(:regents, :policy_adapters).keyfleet_key_actor.match?(
      actor,
      context,
      opts
    )
  end
end
