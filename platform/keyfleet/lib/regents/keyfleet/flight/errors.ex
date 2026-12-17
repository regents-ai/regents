defmodule Regents.Keyfleet.Flight.Errors do
  @moduledoc """
  Typed domain errors for Keyfleet Flight Control leases, dependencies,
  independent peer verification, and Decision Queue gates.
  """

  defmodule TaskClaimedError do
    @moduledoc "Raised when an agent tries to claim a work unit already leased by another live worker."
    use Splode.Error,
      fields: [:work_unit_id, :lease_holder_id, :lease_expires_at],
      class: :invalid

    def message(%{lease_holder_id: holder, lease_expires_at: expires_at}) do
      "This work unit is already leased by #{holder} until #{expires_at}."
    end
  end

  defmodule DependenciesUnmetError do
    @moduledoc "Raised when a work unit's upstream dependencies have not yet shipped."
    use Splode.Error, fields: [:work_unit_id, :pending_ids], class: :invalid

    def message(%{pending_ids: ids}) do
      "Cannot claim work unit while upstream dependencies are unfinished: #{Enum.join(ids, ", ")}."
    end
  end

  defmodule SelfReviewError do
    @moduledoc "Raised when the author of a work unit tries to review or approve their own work."
    use Splode.Error, fields: [:work_unit_id, :actor_id], class: :forbidden

    def message(_error) do
      "Independent peer verification requires a different agent identity than the work unit's author."
    end
  end

  defmodule LeaseMismatchError do
    @moduledoc "Raised when a worker tries to renew or release a lease it does not hold."
    use Splode.Error, fields: [:work_unit_id, :actor_id, :lease_holder_id], class: :forbidden

    def message(%{lease_holder_id: nil}),
      do: "This work unit has no active lease to renew."

    def message(%{lease_holder_id: holder}),
      do: "This work unit's active lease is held by #{holder}."
  end
end
