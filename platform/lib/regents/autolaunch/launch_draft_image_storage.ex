defmodule Regents.Autolaunch.LaunchDraftImageStorage do
  @moduledoc false
  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.{LaunchDraft, LaunchDraftImage, Stocks}
  alias Regents.Autolaunch.LaunchDraft.ImageValidator

  @type stored :: %{
          image: Ash.Resource.record(),
          draft: Ash.Resource.record(),
          reused?: boolean()
        }

  def store_and_attach(
        %struct{human_account_id: owner_id} = draft,
        bytes,
        declared_type,
        original_filename,
        %Human{human_account_id: owner_id} = actor
      )
      when is_binary(bytes) and struct in [LaunchDraft, Stocks.LaunchDraft] do
    lane = lane(struct)

    with {:ok, _type} <- ImageValidator.validate(bytes, declared_type) do
      digest = :sha256 |> :crypto.hash(bytes) |> Base.encode16(case: :lower)

      Ash.DataLayer.transaction(lane.resource, fn ->
        store_transaction(lane, draft, bytes, declared_type, original_filename, digest, actor)
      end)
    end
  end

  def store_and_attach(_draft, _bytes, _declared_type, _filename, _actor),
    do: {:error, :image_unavailable}

  def public_url(%LaunchDraftImage{id: id, digest: digest}),
    do: Regents.Autolaunch.site_url() <> "/autolaunch/images/#{id}/#{digest}"

  def public_url(%Stocks.LaunchDraftImage{id: id, digest: digest}),
    do: Regents.Autolaunch.site_url() <> "/autolaunch/stock-images/#{id}/#{digest}"

  defp lane(LaunchDraft) do
    %{
      resource: LaunchDraft,
      image_field: :launch_draft_image_id,
      lock: &Regents.Autolaunch.get_my_launch_draft_for_update/2,
      reuse: &Regents.Autolaunch.get_my_launch_draft_image_for_reuse/3,
      create: &Regents.Autolaunch.create_launch_draft_image/5,
      attach: &Regents.Autolaunch.attach_launch_draft_image/3,
      reload: &Regents.Autolaunch.get_my_launch_draft/2
    }
  end

  defp lane(Stocks.LaunchDraft) do
    %{
      resource: Stocks.LaunchDraft,
      image_field: :stock_launch_draft_image_id,
      lock: &Regents.Autolaunch.get_my_stocks_launch_draft_for_update/2,
      reuse: &Regents.Autolaunch.get_my_stock_launch_draft_image_for_reuse/3,
      create: &Regents.Autolaunch.create_stock_launch_draft_image/5,
      attach: &Regents.Autolaunch.attach_stocks_launch_draft_image/3,
      reload: &Regents.Autolaunch.get_my_stocks_launch_draft_by_id/2
    }
  end

  defp store_transaction(lane, expected, bytes, content_type, original_filename, digest, actor) do
    with {:ok, draft} <- locked_draft(lane, expected.id, actor),
         :ok <- unchanged_selection(lane.image_field, draft, expected),
         {:ok, image, reused?} <-
           existing_or_store(lane, draft, bytes, content_type, original_filename, digest, actor),
         :ok <- bounded_url(public_url(image)),
         {:ok, _attached} <- lane.attach.(draft, image.id, actor: actor),
         {:ok, attached} <- lane.reload.(draft.id, actor: actor) do
      %{image: image, draft: attached, reused?: reused?}
    else
      {:error, error} -> Ash.DataLayer.rollback(lane.resource, normalize_error(error))
    end
  end

  defp locked_draft(lane, draft_id, actor) do
    case lane.lock.(draft_id, actor: actor) do
      {:ok, nil} -> {:error, :image_unavailable}
      result -> result
    end
  end

  defp existing_or_store(lane, draft, bytes, content_type, original_filename, digest, actor) do
    case lane.reuse.(draft.id, digest, actor: actor) do
      {:ok, nil} ->
        with {:ok, image} <-
               lane.create.(bytes, content_type, original_filename, draft.id, actor: actor),
             do: {:ok, image, false}

      {:ok,
       %{digest: ^digest, content_type: ^content_type, byte_size: size, bytes: ^bytes} = image}
      when size == byte_size(bytes) ->
        {:ok, image, true}

      {:ok, _different} ->
        {:error, :invalid_image}

      {:error, error} ->
        {:error, error}
    end
  end

  defp unchanged_selection(field, draft, expected) do
    if Map.get(draft, field) == Map.get(expected, field), do: :ok, else: {:error, :image_changed}
  end

  defp bounded_url(url) when is_binary(url) and byte_size(url) <= 256, do: :ok
  defp bounded_url(_url), do: {:error, :image_url_too_long}

  defp normalize_error(%{errors: errors} = error) when is_list(errors) do
    cond do
      validation_error?(errors, "invalid_image") -> :invalid_image
      validation_error?(errors, "image_too_large") -> :image_too_large
      true -> error
    end
  end

  defp normalize_error(error), do: error

  defp validation_error?(errors, expected) do
    Enum.any?(errors, fn
      %{message: ^expected} -> true
      error -> inspect(error) =~ expected
    end)
  end
end

defmodule Regents.Autolaunch.Stocks.LaunchDraftImageStorage do
  @moduledoc false
  alias Regents.Autolaunch.LaunchDraftImageStorage

  defdelegate store_and_attach(draft, bytes, declared_type, original_filename, actor),
    to: LaunchDraftImageStorage

  defdelegate public_url(image), to: LaunchDraftImageStorage
end
