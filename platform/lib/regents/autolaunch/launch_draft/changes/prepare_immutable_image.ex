defmodule Regents.Autolaunch.LaunchDraftImage.Changes.PrepareImmutableImage do
  @moduledoc false
  use Ash.Resource.Change

  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.ImageColor
  alias Regents.Autolaunch.LaunchDraft.ImageValidator

  @impl true
  def change(changeset, opts, %{actor: %Human{} = actor}) do
    {draft_field, fetch} = lane(Keyword.get(opts, :lane, :revstake))
    bytes = Ash.Changeset.get_attribute(changeset, :bytes)
    content_type = Ash.Changeset.get_attribute(changeset, :content_type)
    original_filename = Ash.Changeset.get_attribute(changeset, :original_filename)
    draft_id = Ash.Changeset.get_attribute(changeset, draft_field)

    with :ok <- validate_owned_draft(fetch, draft_id, actor),
         :ok <- validate_filename(original_filename),
         {:ok, _content_type} <- ImageValidator.validate(bytes, content_type),
         {:ok, color} <- ImageColor.dominant(bytes) do
      changeset
      |> Ash.Changeset.change_attribute(:byte_size, byte_size(bytes))
      |> Ash.Changeset.change_attribute(
        :digest,
        :sha256 |> :crypto.hash(bytes) |> Base.encode16(case: :lower)
      )
      |> Ash.Changeset.change_attribute(:color, color)
    else
      {:error, :draft_unavailable} ->
        Ash.Changeset.add_error(changeset, field: draft_field, message: "draft is unavailable")

      {:error, :invalid_filename} ->
        Ash.Changeset.add_error(changeset,
          field: :original_filename,
          message: "must be valid text between 1 and 255 bytes"
        )

      {:error, reason} ->
        Ash.Changeset.add_error(changeset, field: :bytes, message: Atom.to_string(reason))
    end
  end

  def change(changeset, opts, _context) do
    {draft_field, _} = lane(Keyword.get(opts, :lane, :revstake))
    Ash.Changeset.add_error(changeset, field: draft_field, message: "draft is unavailable")
  end

  defp lane(:revstake), do: {:launch_draft_id, &Regents.Autolaunch.get_my_launch_draft/2}

  defp lane(:stocks),
    do: {:stock_launch_draft_id, &Regents.Autolaunch.get_my_stocks_launch_draft_by_id/2}

  defp validate_owned_draft(fetch, draft_id, actor) do
    case fetch.(draft_id, actor: actor) do
      {:ok, %{id: ^draft_id}} -> :ok
      _unavailable -> {:error, :draft_unavailable}
    end
  end

  defp validate_filename(value)
       when is_binary(value) and value != "" and byte_size(value) <= 255 do
    if String.valid?(value), do: :ok, else: {:error, :invalid_filename}
  end

  defp validate_filename(_value), do: {:error, :invalid_filename}
end
