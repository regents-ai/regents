defmodule RegentsWeb.Cloak.AccountController do
  @moduledoc """
  Linked-device Bearer endpoints for read-only account summaries and desktop
  keyboard presence updates:
  - `GET /api/v1/cloak/account/summary`
  - `POST /api/v1/cloak/presence`
  """

  use RegentsWeb, :controller

  alias Regents.Cloak
  alias Regents.Cloak.TrioWorkflows
  alias RegentsWeb.Cloak.Auth

  def summary(conn, _params) do
    conn = Auth.put_private_headers(conn)

    case Auth.authenticate(conn, [:device_token]) do
      {:ok, %{human: human, account: account}} ->
        case Cloak.list_linked_devices_for_human(actor: human) do
          {:ok, devices} ->
            json(conn, TrioWorkflows.build_account_summary(account, devices))

          {:error, _reason} ->
            Auth.send_error(conn, 503, "account_unavailable", "Unable to load linked devices.")
        end

      {:error, reason} ->
        Auth.send_auth_error(conn, reason)
    end
  end

  def presence(conn, params) do
    conn = Auth.put_private_headers(conn)

    case Auth.authenticate(conn, [:device_token]) do
      {:ok, %{human: human, device: device}} ->
        do_update_presence(conn, params, human, device)

      {:error, reason} ->
        Auth.send_auth_error(conn, reason)
    end
  end

  defp do_update_presence(conn, params, human, device) do
    with {:ok, active_at_keyboard} <- parse_boolean(params["activeAtKeyboard"]),
         :ok <- validate_idle_seconds(params["idleSeconds"]),
         {:ok, optional_attrs} <- parse_optional_presence_attrs(params),
         {:ok, result} <-
           TrioWorkflows.update_presence(device, human, active_at_keyboard, optional_attrs) do
      json(conn, %{
        ok: true,
        activeAtKeyboard: result.active_at_keyboard,
        suppressMobilePush: result.suppress_mobile_push
      })
    else
      {:error, :invalid_params, message} ->
        Auth.send_error(conn, 422, "invalid_presence_payload", message)

      {:error, %Ash.Error.Invalid{} = error} ->
        message =
          error
          |> Auth.ash_error_messages()
          |> List.first() || "Invalid presence payload."

        Auth.send_error(conn, 422, "invalid_presence_payload", message)

      {:error, _reason} ->
        Auth.send_error(conn, 503, "presence_unavailable", "Unable to record device presence.")
    end
  end

  defp parse_boolean(val) when is_boolean(val), do: {:ok, val}
  defp parse_boolean(_other), do: {:error, :invalid_params, "activeAtKeyboard must be a boolean."}

  defp validate_idle_seconds(nil), do: :ok
  defp validate_idle_seconds(sec) when is_integer(sec) and sec >= 0, do: :ok

  defp validate_idle_seconds(_other),
    do: {:error, :invalid_params, "idleSeconds must be a non-negative integer."}

  defp parse_optional_presence_attrs(params) do
    with {:ok, acc} <-
           put_optional_nullable_string(%{}, params, "tailscaleOrigin", :tailscale_origin, 264) do
      put_optional_nullable_string(acc, params, "fingerprint", :fingerprint, 128)
    end
  end

  defp put_optional_nullable_string(acc, params, json_key, attr_key, max_len) do
    case Map.fetch(params, json_key) do
      :error ->
        {:ok, acc}

      {:ok, nil} ->
        {:ok, Map.put(acc, attr_key, nil)}

      {:ok, val} when is_binary(val) ->
        put_trimmed_optional_string(acc, val, json_key, attr_key, max_len)

      {:ok, _other} ->
        {:error, :invalid_params, "#{json_key} must be a string or null."}
    end
  end

  defp put_trimmed_optional_string(acc, val, json_key, attr_key, max_len) do
    trimmed = String.trim(val)

    if byte_size(trimmed) <= max_len do
      {:ok, Map.put(acc, attr_key, if(trimmed == "", do: nil, else: trimmed))}
    else
      {:error, :invalid_params, "#{json_key} exceeds maximum length."}
    end
  end
end
