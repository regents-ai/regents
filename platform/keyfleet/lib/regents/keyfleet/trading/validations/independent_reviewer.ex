defmodule Regents.Keyfleet.Trading.Validations.IndependentReviewer do
  @moduledoc """
  Prevents self-verification of Takes and independent rerun verdicts: the
  verifying Key must differ from the Take's authoring Key (except in private
  single-owner Personal Fleets where only synthetic Key #1 exists).
  """
  use Ash.Resource.Validation

  alias Regents.Keyfleet.{Fleets, Keys}

  @impl true
  def validate(changeset, opts, %{actor: actor}) do
    fleet_id = resolve_fleet_id(changeset)
    author_key = resolve_author_key(changeset, opts)

    if Fleets.personal?(fleet_id) do
      :ok
    else
      case Keys.identity(actor, fleet_id) do
        %{token_id: ^author_key} ->
          {:error,
           field: :verified_by_key,
           message:
             "Independent verification required: Key ##{author_key} cannot verify or rerun-confirm its own Take."}

        %{token_id: reviewer_key} when is_integer(reviewer_key) ->
          :ok

        nil ->
          {:error, field: :verified_by_key, message: "member Key required to verify evidence"}
      end
    end
  end

  def validate(_changeset, _opts, _context), do: :ok

  defp resolve_fleet_id(changeset) do
    Ash.Changeset.get_attribute(changeset, :fleet_id) ||
      Ash.Changeset.get_argument(changeset, :fleet_id) ||
      Map.get(changeset.data, :fleet_id)
  end

  defp resolve_author_key(changeset, opts) do
    case Keyword.get(opts, :author_key_field, :token_id) do
      field ->
        Ash.Changeset.get_attribute(changeset, field) || Map.get(changeset.data, field)
    end
  end
end
