defmodule Regents.Cloak.Changes.UpdateDevicePresence do
  @moduledoc """
  Atomically refreshes `last_seen_at` and updates `active_at_keyboard_at` based
  on the `:active_at_keyboard` boolean argument.
  """

  use Ash.Resource.Change

  @impl true
  def change(changeset, _opts, _context) do
    now = DateTime.utc_now()
    active_at = if Ash.Changeset.get_argument(changeset, :active_at_keyboard), do: now, else: nil

    changeset
    |> Ash.Changeset.force_change_attribute(:last_seen_at, now)
    |> Ash.Changeset.force_change_attribute(:active_at_keyboard_at, active_at)
  end

  @impl true
  def atomic(changeset, _opts, _context) do
    now = DateTime.utc_now()
    active_at = if Ash.Changeset.get_argument(changeset, :active_at_keyboard), do: now, else: nil

    {:atomic,
     %{
       last_seen_at: expr(^now),
       active_at_keyboard_at: expr(^active_at)
     }}
  end
end
