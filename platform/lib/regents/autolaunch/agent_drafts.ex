defmodule Regents.Autolaunch.AgentDrafts do
  @moduledoc false

  alias Regents.Account.Actors.{Agent, Human}
  alias Regents.Autolaunch.{LaunchDraft, LaunchDraftImageStorage}
  alias Regents.Autolaunch.Stocks.LaunchDraft, as: StocksDraft
  alias Regents.Autolaunch.Stocks.LaunchDraftImageStorage, as: StocksImageStorage

  @kinds %{
    "revstake" => {LaunchDraft, LaunchDraftImageStorage},
    "memestock" => {StocksDraft, StocksImageStorage}
  }
  @shared_keys [
    :id,
    :name,
    :symbol,
    :description,
    :website,
    :telegram,
    :discord,
    :other_link_1,
    :other_link_2,
    :other_link_3,
    :image,
    :agent_set_fields,
    :updated_at,
    :last_agent_pairing_id
  ]

  def subscribe(kind, human_id),
    do: Phoenix.PubSub.subscribe(Regents.PubSub, "#{kind}_agent_draft:#{human_id}")

  def fields(kind) do
    {resource, _} = Map.fetch!(@kinds, kind)
    Enum.map(resource.agent_fields(), &Atom.to_string/1) ++ ["image"]
  end

  def read(kind, %Agent{} = actor) do
    with {:ok, {resource, _}} <- kind(kind),
         do: resource |> Ash.Query.for_read(:agent_read, %{}, actor: actor) |> Ash.read_one()
  end

  def save(kind, params, %Agent{} = actor) do
    with {:ok, {resource, storage}} <- kind(kind),
         {:ok, fields, image} <- split(kind, params),
         {:ok, draft} <-
           Ash.DataLayer.transaction(resource, fn ->
             write(resource, storage, fields, image, actor)
           end) do
      Phoenix.PubSub.broadcast(
        Regents.PubSub,
        "#{kind}_agent_draft:#{actor.human_account_id}",
        {:agent_draft_saved, kind}
      )

      {:ok, draft}
    end
  end

  def present(nil), do: nil

  def present(%StocksDraft{} = draft),
    do: Map.take(draft, @shared_keys ++ [:chain, :stock_address])

  def present(%LaunchDraft{} = draft),
    do: Map.take(draft, @shared_keys ++ [:treasury, :treasury_path])

  defp write(resource, storage, fields, image, actor) do
    with {:ok, draft} <-
           resource |> Ash.Changeset.for_create(:agent_create, %{}, actor: actor) |> Ash.create(),
         {:ok, draft} <- save_fields(draft, fields, actor),
         {:ok, draft} <- save_image(draft, image, storage, actor) do
      draft
    else
      {:error, reason} when reason in [:invalid_image, :image_too_large] ->
        Ash.DataLayer.rollback(resource, reason)

      {:error, :too_many_pixels} ->
        Ash.DataLayer.rollback(resource, :image_too_large)

      _ ->
        Ash.DataLayer.rollback(resource, :invalid_draft)
    end
  end

  defp kind(k), do: with(:error <- Map.fetch(@kinds, k), do: {:error, :invalid_draft})

  defp split(kind, params) when is_map(params) and map_size(params) > 0 do
    {image, fields} = Map.pop(params, "image")
    allowed = fields(kind)

    with true <- Enum.all?(fields, fn {k, v} -> k in allowed and is_binary(v) end),
         {:ok, image} <- picture(image) do
      {:ok, fields, image}
    else
      _ -> {:error, :invalid_draft}
    end
  end

  defp split(_, _), do: {:error, :invalid_draft}

  defp picture(nil), do: {:ok, nil}

  defp picture(%{"content_type" => type, "data" => data} = image)
       when map_size(image) == 2 and is_binary(type) and is_binary(data) do
    with {:ok, bytes} <- Base.decode64(data), do: {:ok, %{content_type: type, bytes: bytes}}
  end

  defp picture(_), do: {:error, :invalid_draft}

  defp save_fields(draft, fields, _actor) when map_size(fields) == 0, do: {:ok, draft}

  defp save_fields(draft, fields, actor),
    do: draft |> Ash.Changeset.for_update(:agent_save, fields, actor: actor) |> Ash.update()

  defp save_image(draft, nil, _storage, _actor), do: {:ok, draft}

  defp save_image(draft, image, storage, actor) do
    owner = %Human{human_account_id: actor.human_account_id}

    with {:ok, %{draft: stored}} <-
           storage.store_and_attach(
             draft,
             image.bytes,
             image.content_type,
             "agent-picture",
             owner
           ) do
      stored |> Ash.Changeset.for_update(:agent_mark_image, %{}, actor: actor) |> Ash.update()
    end
  end
end
