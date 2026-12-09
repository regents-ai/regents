defmodule Regents.Cloak.Changes.MaybeSetDeviceLabel do
  @moduledoc """
  Atomically overrides `device_label` during challenge approval when an optional
  non-empty label was supplied by the approving user.
  """

  use Ash.Resource.Change

  @impl true
  def change(changeset, _opts, _context) do
    case trimmed_label(changeset) do
      nil -> changeset
      label -> Ash.Changeset.force_change_attribute(changeset, :device_label, label)
    end
  end

  @impl true
  def atomic(changeset, _opts, _context) do
    case trimmed_label(changeset) do
      nil -> {:ok, changeset}
      label -> {:atomic, %{device_label: expr(^label)}}
    end
  end

  defp trimmed_label(changeset) do
    case Ash.Changeset.get_argument(changeset, :device_label) do
      label when is_binary(label) ->
        trimmed = String.trim(label)
        if trimmed == "", do: nil, else: trimmed

      _ ->
        nil
    end
  end
end
