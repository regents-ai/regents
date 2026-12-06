defmodule Regents.Patchbay.OAuth.EventAccess do
  @moduledoc false
  use Ash.Policy.SimpleCheck

  def describe(_), do: "has live event authority and owns this account's client subscription"

  def match?(%{__struct__: Regents.Patchbay.OAuth.Actor} = actor, %{changeset: changeset}, _) do
    adapters = Application.fetch_env!(:regents, :policy_adapters)

    adapters.patchbay_oauth_actor.live?(actor) and
      owner(changeset) in actor.principals and
      case changeset.action.type do
        :create -> Ash.Changeset.get_attribute(changeset, :oauth_client_id) == actor.client_id
        _ -> changeset.data.oauth_client_id == actor.client_id
      end
  end

  def match?(
        %{__struct__: Regents.Patchbay.Agents.Actor} = actor,
        %{changeset: changeset} = context,
        _
      ) do
    repo = Application.fetch_env!(:regents, :policy_adapters).repo

    RegentAgents.Checks.Paired.match?(actor, context, repo: repo) and
      owner(changeset) in actor.principals and
      case changeset.action.type do
        :create -> is_nil(Ash.Changeset.get_attribute(changeset, :oauth_client_id))
        _ -> is_nil(changeset.data.oauth_client_id)
      end
  end

  def match?(_, _, _), do: false

  defp owner(%{action: %{type: :create}} = changeset),
    do: Ash.Changeset.get_attribute(changeset, :owner_id)

  defp owner(changeset), do: changeset.data.owner_id
end
