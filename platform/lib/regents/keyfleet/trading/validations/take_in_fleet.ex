defmodule Regents.Keyfleet.Trading.Validations.TakeInFleet do
  @moduledoc "The Take a critique answers belongs to the fleet the critique is posted in."
  use Ash.Resource.Validation

  require Ash.Query

  alias Regents.Keyfleet.Trading.Take

  @impl true
  def validate(changeset, _opts, _context) do
    fleet_id = Ash.Changeset.get_attribute(changeset, :fleet_id)
    take_id = Ash.Changeset.get_attribute(changeset, :take_id)

    # Read past the Take's own policies: only whether it is in this fleet decides,
    # and the post itself is authorized on that fleet.
    if Take
       |> Ash.Query.filter(id == ^take_id and fleet_id == ^fleet_id)
       |> Ash.exists?(authorize?: false),
       do: :ok,
       else: {:error, field: :take_id, message: "Take is not in this fleet"}
  end
end
