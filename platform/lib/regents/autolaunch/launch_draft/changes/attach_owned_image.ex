defmodule Regents.Autolaunch.LaunchDraft.Changes.AttachOwnedImage do
  @moduledoc false
  use Ash.Resource.Change

  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.LaunchDraftImageStorage

  @impl true
  def change(changeset, opts, %{actor: %Human{human_account_id: owner_id} = actor}) do
    {image_field, draft_field, fetch} = lane(Keyword.get(opts, :lane, :revstake))
    image_id = Ash.Changeset.get_argument(changeset, image_field)
    draft_id = changeset.data.id

    case fetch.(draft_id, image_id, actor: actor) do
      {:ok, %{id: ^image_id, human_account_id: ^owner_id} = image} ->
        url = LaunchDraftImageStorage.public_url(image)

        if Map.get(image, draft_field) == draft_id and String.valid?(url) and
             byte_size(url) <= 256 do
          changeset
          |> Ash.Changeset.change_attribute(image_field, image.id)
          |> Ash.Changeset.change_attribute(:image, url)
        else
          unavailable(changeset, image_field)
        end

      _not_owned ->
        unavailable(changeset, image_field)
    end
  end

  def change(changeset, opts, _context) do
    {image_field, _, _} = lane(Keyword.get(opts, :lane, :revstake))
    unavailable(changeset, image_field)
  end

  defp lane(:revstake),
    do:
      {:launch_draft_image_id, :launch_draft_id,
       &Regents.Autolaunch.get_my_launch_draft_image_by_id/3}

  defp lane(:stocks),
    do:
      {:stock_launch_draft_image_id, :stock_launch_draft_id,
       &Regents.Autolaunch.get_my_stock_launch_draft_image_by_id/3}

  defp unavailable(changeset, field),
    do: Ash.Changeset.add_error(changeset, field: field, message: "image is unavailable")
end
