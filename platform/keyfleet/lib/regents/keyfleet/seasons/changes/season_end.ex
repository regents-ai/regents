defmodule Regents.Keyfleet.Seasons.Changes.SeasonEnd do
  @moduledoc "Sets a new season's end according to its `horizon` (`3h`, `24h`, or `7d`)."
  use Ash.Resource.Change

  @impl true
  def change(changeset, _opts, _context) do
    horizon = Ash.Changeset.get_attribute(changeset, :horizon) || "3h"

    case Ash.Changeset.get_attribute(changeset, :starts_at) do
      %DateTime{} = starts_at ->
        Ash.Changeset.force_change_attribute(
          changeset,
          :ends_at,
          Regents.Keyfleet.Seasons.ends_at(starts_at, horizon)
        )

      nil ->
        changeset
    end
  end
end
