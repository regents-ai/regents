defmodule RegentsWeb.Cloak.InboxController do
  @moduledoc """
  Unified Trio inbox API:
  - `GET /api/v1/cloak/inbox`
  - `POST /api/v1/cloak/inbox`
  - `POST /api/v1/cloak/inbox/:id/ack`
  """

  use RegentsWeb, :controller

  alias Regents.Cloak
  alias Regents.Cloak.{InboxItem, LinkedDevice, TrioWorkflows}
  alias RegentsWeb.Cloak.Auth

  def index(conn, params) do
    conn = Auth.put_private_headers(conn)

    case Auth.authenticate(conn, [:privy_pair, :device_token]) do
      {:ok, %{human: human}} ->
        now = DateTime.utc_now()

        with {:ok, status} <- parse_optional_status(params["status"]),
             {:ok, limit} <- parse_limit(params["limit"]),
             {:ok, devices} <- Cloak.list_linked_devices_for_human(actor: human),
             {:ok, items} <-
               Cloak.list_inbox_items_for_human(status, limit, %{as_of: now}, actor: human) do
          json(conn, %{
            desktopActiveAtKeyboard: LinkedDevice.desktop_active_at_keyboard?(devices, now),
            items: Enum.map(items, &InboxItem.present(&1, now))
          })
        else
          {:error, :invalid_query, message} ->
            Auth.send_error(conn, 400, "invalid_inbox_query", message)

          {:error, _reason} ->
            Auth.send_error(conn, 503, "inbox_unavailable", "Unable to load inbox items.")
        end

      {:error, reason} ->
        Auth.send_auth_error(conn, reason)
    end
  end

  def create(conn, params) do
    conn = Auth.put_private_headers(conn)

    case Auth.authenticate(conn, [:privy_pair, :device_token]) do
      {:ok, %{human: human, account: account}} ->
        do_create(conn, params, human, account)

      {:error, reason} ->
        Auth.send_auth_error(conn, reason)
    end
  end

  def ack(conn, %{"id" => id} = params) do
    conn = Auth.put_private_headers(conn)

    case Auth.authenticate(conn, [:privy_pair, :device_token]) do
      {:ok, %{human: human}} ->
        do_ack(conn, id, params, human)

      {:error, reason} ->
        Auth.send_auth_error(conn, reason)
    end
  end

  defp do_create(conn, params, human, account) do
    with {:ok, attrs} <- build_create_attrs(params),
         {:ok, item, suppress_mobile_push?} <-
           TrioWorkflows.record_inbox_item(human, account, attrs) do
      conn
      |> put_status(201)
      |> json(%{
        item: InboxItem.present(item),
        suppressMobilePush: suppress_mobile_push?
      })
    else
      {:error, :invalid_params, message} ->
        Auth.send_error(conn, 422, "invalid_inbox_item", message)

      {:error, %Ash.Error.Invalid{} = error} ->
        if unique_external_id_conflict?(error) do
          Auth.send_error(
            conn,
            409,
            "duplicate_external_id",
            "Inbox item externalId already exists."
          )
        else
          message =
            error
            |> Auth.ash_error_messages()
            |> List.first() || "Invalid inbox item."

          Auth.send_error(conn, 422, "invalid_inbox_item", message)
        end

      {:error, _reason} ->
        Auth.send_error(conn, 503, "inbox_unavailable", "Unable to record inbox item.")
    end
  end

  defp do_ack(conn, id, params, human) do
    status = params["status"]

    with true <- status in InboxItem.ack_statuses(),
         {:ok, _uuid} <- Ecto.UUID.cast(id),
         {:ok, updated} <- TrioWorkflows.acknowledge_inbox_item(human, id, status) do
      json(conn, %{item: InboxItem.present(updated)})
    else
      false ->
        Auth.send_error(
          conn,
          400,
          "invalid_ack_status",
          "Provide status as approved, rejected, or acknowledged."
        )

      :error ->
        Auth.send_error(conn, 404, "inbox_item_not_found", "Inbox item was not found.")

      {:error, :not_found} ->
        Auth.send_error(conn, 404, "inbox_item_not_found", "Inbox item was not found.")

      {:error, %Ash.Error.Invalid{} = error} ->
        messages = Auth.ash_error_messages(error)

        cond do
          "inbox_item_expired" in messages ->
            Auth.send_error(conn, 410, "inbox_item_expired", "Inbox item has expired.")

          "inbox_item_already_decided" in messages ->
            Auth.send_error(
              conn,
              409,
              "inbox_item_already_decided",
              "Inbox item has already been decided."
            )

          true ->
            Auth.send_error(conn, 422, "invalid_ack_status", "Unable to update inbox item.")
        end

      {:error, _reason} ->
        Auth.send_error(conn, 503, "inbox_unavailable", "Unable to update inbox item.")
    end
  end

  defp build_create_attrs(params) when is_map(params) do
    with {:ok, metadata} <- parse_metadata(params["metadata"]),
         {:ok, expires_at} <- parse_optional_datetime(params["expiresAt"]) do
      {:ok,
       %{
         kind: trim_or_nil(params["kind"]),
         approval_kind: trim_or_nil(params["approvalKind"]),
         external_id: trim_or_nil(params["externalId"]),
         machine_id: trim_or_nil(params["machineId"]),
         machine_name: trim_or_nil(params["machineName"]),
         title: trim_or_nil(params["title"]),
         summary: trim_or_nil(params["summary"]),
         metadata: metadata,
         expires_at: expires_at
       }}
    end
  end

  defp parse_optional_status(nil), do: {:ok, nil}
  defp parse_optional_status(""), do: {:ok, nil}

  defp parse_optional_status(status)
       when status in ["pending", "approved", "rejected", "acknowledged", "expired"],
       do: {:ok, status}

  defp parse_optional_status(_other),
    do: {:error, :invalid_query, "status filter is not recognized."}

  defp parse_limit(nil), do: {:ok, 50}
  defp parse_limit(limit) when is_integer(limit) and limit in 1..100, do: {:ok, limit}

  defp parse_limit(limit) when is_binary(limit) do
    case Integer.parse(limit) do
      {val, ""} when val in 1..100 -> {:ok, val}
      _ -> {:error, :invalid_query, "limit must be an integer between 1 and 100."}
    end
  end

  defp parse_limit(_other),
    do: {:error, :invalid_query, "limit must be an integer between 1 and 100."}

  defp parse_metadata(nil), do: {:ok, %{}}
  defp parse_metadata(meta) when is_map(meta), do: {:ok, meta}
  defp parse_metadata(_other), do: {:error, :invalid_params, "metadata must be a JSON object."}

  defp parse_optional_datetime(nil), do: {:ok, nil}

  defp parse_optional_datetime(iso) when is_binary(iso) do
    case DateTime.from_iso8601(iso) do
      {:ok, dt, _offset} -> {:ok, dt}
      {:error, _reason} -> {:error, :invalid_params, "expiresAt must be an ISO-8601 timestamp."}
    end
  end

  defp parse_optional_datetime(_other),
    do: {:error, :invalid_params, "expiresAt must be an ISO-8601 timestamp."}

  defp trim_or_nil(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp trim_or_nil(_other), do: nil

  defp unique_external_id_conflict?(%{errors: errors}) when is_list(errors) do
    Enum.any?(errors, fn err ->
      vars = Map.get(err, :private_vars, [])
      vars[:constraint_type] == :unique or Map.get(err, :field) == :external_id
    end)
  end

  defp unique_external_id_conflict?(_error), do: false
end
