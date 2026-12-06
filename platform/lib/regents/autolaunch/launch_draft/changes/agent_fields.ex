defmodule Regents.Autolaunch.LaunchDraft.Changes.AgentFields do
  @moduledoc false
  use Ash.Resource.Change

  @impl true
  def change(changeset, opts, _context) do
    changed =
      opts
      |> Keyword.get(:fields, [])
      |> Enum.filter(&Ash.Changeset.changing_attribute?(changeset, &1))
      |> Enum.map(&field/1)
      |> Enum.concat(Keyword.get(opts, :set, []))

    marked = Ash.Changeset.get_attribute(changeset, :agent_set_fields) || []

    fields =
      if Keyword.fetch!(opts, :mark),
        do: Enum.uniq(marked ++ changed),
        else: marked -- changed

    Ash.Changeset.force_change_attribute(changeset, :agent_set_fields, fields)
  end

  defp field(:launch_draft_image_id), do: :image
  defp field(:stock_launch_draft_image_id), do: :image
  defp field(field), do: field
end
