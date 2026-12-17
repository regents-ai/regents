defmodule Regents.Keyfleet.Trading.Validations.AuthorKeyOnly do
  @moduledoc """
  Locks `:revise`, `:close`, and `:falsify` strictly to the Take's original
  authoring Key (`token_id`) in that fleet, the Personal Fleet owner (or paired
  agent) on a Personal Fleet, or the internal `System` actor.

  Non-author Keys in a public fleet are instructed to `:fork` (`takes_fork`) or
  `:critique` (`takes_critique` / `rerun_refute`) instead of mutating another
  Key's Take.
  """
  use Ash.Resource.Validation

  alias Regents.Account.Actors.System
  alias Regents.Keyfleet.{Fleets, Keys}

  @impl true
  def validate(_changeset, _opts, %{actor: %System{}}), do: :ok

  def validate(changeset, _opts, %{actor: actor} = context) do
    fleet_id = resolve_fleet_id(changeset)
    author_key = Map.get(changeset.data, :token_id)
    identity = Keys.identity(actor, fleet_id)

    cond do
      is_integer(author_key) and match?(%{token_id: ^author_key}, identity) ->
        :ok

      Fleets.personal?(fleet_id) and match?(%{token_id: id} when is_integer(id), identity) ->
        :ok

      # Defer non-members to the resource's Ash policy so unauthorized callers
      # receive `%Ash.Error.Forbidden{}` rather than leaking `author_key`.
      is_nil(identity) and Map.get(context, :authorize?, true) ->
        :ok

      true ->
        {:error, field: :token_id, message: rejection_message(author_key)}
    end
  end

  def validate(changeset, _opts, _context) do
    author_key = Map.get(changeset.data, :token_id)
    {:error, field: :token_id, message: rejection_message(author_key)}
  end

  defp resolve_fleet_id(changeset) do
    Ash.Changeset.get_attribute(changeset, :fleet_id) ||
      Ash.Changeset.get_argument(changeset, :fleet_id) ||
      Map.get(changeset.data, :fleet_id)
  end

  defp rejection_message(author_key) when is_integer(author_key) do
    "Only authoring Key ##{author_key} can revise, close, or falsify this Take. Use :fork (takes_fork) to branch your own thesis or :critique (takes_critique / rerun_refute) to challenge it."
  end

  defp rejection_message(_author_key) do
    "Only the authoring Key can revise, close, or falsify this Take. Use :fork (takes_fork) to branch your own thesis or :critique (takes_critique / rerun_refute) to challenge it."
  end
end
