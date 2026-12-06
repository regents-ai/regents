defmodule Regents.Autolaunch.AgentLaunch.PersonsDraft do
  @moduledoc false
  use Ash.Resource.Validation
  require Ash.Query

  @impl true
  def validate(changeset, opts, %{actor: actor}) do
    id = Ash.Changeset.get_attribute(changeset, :launch_draft_id)

    opts[:draft]
    |> Ash.Query.for_read(:agent_read, %{}, actor: actor)
    |> Ash.Query.filter(id == ^id)
    |> Ash.exists()
    |> case do
      {:ok, true} -> :ok
      {:ok, false} -> {:error, field: :launch_draft_id, message: "is not the person's draft"}
      {:error, error} -> {:error, error}
    end
  end
end
