defmodule Regents.Keyfleet.Trading.Validations.EvidenceRequired do
  @moduledoc """
  When a fleet enables `evidence_gate_required` (such as `Trading #1`),
  requires a Take to attach an `evidence_url` or `notebook_commit_ref` before
  opening or verifying.
  """
  use Ash.Resource.Validation

  alias Regents.Keyfleet.Fleets

  @impl true
  def validate(changeset, _opts, _context) do
    fleet_id = Ash.Changeset.get_attribute(changeset, :fleet_id)
    fleet = Fleets.get_fleet_record(fleet_id)
    required? = fleet != nil and Map.get(fleet, :evidence_gate_required, false) == true

    evidence_url = Ash.Changeset.get_attribute(changeset, :evidence_url)
    commit_ref = Ash.Changeset.get_attribute(changeset, :notebook_commit_ref)
    has_evidence? = present?(evidence_url) or present?(commit_ref)

    if required? and not has_evidence? do
      {:error,
       field: :notebook_commit_ref,
       message:
         "This Trading Fleet enforces an evidence gate: attach a notebook_commit_ref or evidence_url linking your backtest or source data."}
    else
      :ok
    end
  end

  defp present?(value), do: is_binary(value) and String.trim(value) != ""
end
