defmodule RegentsWeb.Cloak.DirectoryController do
  @moduledoc """
  Read-only unified machine/agent directory and signed machine pass issuance:
  - `GET /api/v1/cloak/directory` (strictly PostgreSQL reads; zero outbound wakes)
  - `POST /api/v1/cloak/directory/machines/:machine_id/pass` (300s HMAC-SHA256
    signed pass with never-wake guard for sleeping cloud sprites on background polls)
  """

  use RegentsWeb, :controller

  alias Regents.Cloak.{LinkedDevice, MachinePass, TrioWorkflows}
  alias RegentsWeb.Cloak.Auth

  @awake_sprite_statuses ["running", "started"]

  def index(conn, _params) do
    conn = Auth.put_private_headers(conn)

    case Auth.authenticate(conn, [:privy_pair, :device_token]) do
      {:ok, %{human: human, account: account}} ->
        case TrioWorkflows.read_directory(human, account) do
          {:ok, payload} ->
            json(conn, payload)

          {:error, _reason} ->
            Auth.send_error(
              conn,
              503,
              "directory_unavailable",
              "Unable to load machine directory."
            )
        end

      {:error, reason} ->
        Auth.send_auth_error(conn, reason)
    end
  end

  def mint_pass(conn, %{"machine_id" => machine_id} = params) do
    conn = Auth.put_private_headers(conn)

    case Auth.authenticate(conn, [:privy_pair, :device_token]) do
      {:ok, %{human: human, account: account}} ->
        do_mint_pass(conn, machine_id, params, human, account)

      {:error, reason} ->
        Auth.send_auth_error(conn, reason)
    end
  end

  defp do_mint_pass(conn, machine_id, params, human, account) do
    with {:ok, target_kind} <- parse_target_kind(params["targetKind"]),
         {:ok, background_poll?} <- parse_background_poll(params["backgroundPoll"]),
         {:ok, machine} <- TrioWorkflows.find_machine(human, target_kind, machine_id) do
      issue_pass_for_machine(
        conn,
        machine,
        machine_id,
        target_kind,
        background_poll?,
        human,
        account
      )
    else
      {:error, :invalid_target_kind} ->
        Auth.send_error(
          conn,
          400,
          "invalid_target_kind",
          "Provide targetKind as cloak_desktop or cloud_sprite."
        )

      {:error, :invalid_background_poll} ->
        Auth.send_error(conn, 400, "invalid_background_poll", "backgroundPoll must be a boolean.")

      {:error, :not_found} ->
        Auth.send_error(conn, 404, "machine_not_found", "Machine was not found for this account.")
    end
  end

  defp issue_pass_for_machine(
         conn,
         {:cloud_sprite, runtime},
         _machine_id,
         "cloud_sprite",
         background_poll?,
         human,
         account
       ) do
    awake? = String.downcase(to_string(runtime.provider_status)) in @awake_sprite_statuses

    if background_poll? and not awake? do
      Auth.send_error(
        conn,
        409,
        "machine_asleep",
        "Sleeping cloud machine is not woken by background polls."
      )
    else
      respond_with_pass(
        conn,
        human,
        account,
        to_string(runtime.id),
        "cloud_sprite",
        runtime.url,
        runtime.provider_status
      )
    end
  end

  defp issue_pass_for_machine(
         conn,
         {:cloak_desktop, device},
         _machine_id,
         "cloak_desktop",
         _background_poll?,
         human,
         account
       ) do
    status = if LinkedDevice.active_at_keyboard?(device), do: "active", else: "online"

    respond_with_pass(
      conn,
      human,
      account,
      device.device_id,
      "cloak_desktop",
      device.tailscale_origin,
      status
    )
  end

  defp respond_with_pass(conn, human, account, canonical_id, target_kind, endpoint_url, status) do
    secret = RegentsWeb.Endpoint.config(:secret_key_base)

    pass =
      MachinePass.mint(
        %{
          sub: account.privy_user_id,
          human_account_id: human.human_account_id,
          machine_id: canonical_id,
          target_kind: target_kind,
          endpoint_url: endpoint_url
        },
        secret
      )

    json(conn, %{
      passToken: pass.pass_token,
      machineId: canonical_id,
      targetKind: target_kind,
      endpointUrl: endpoint_url,
      status: status,
      expiresAtUnix: pass.expires_at_unix,
      ttlSeconds: pass.ttl_seconds
    })
  end

  defp parse_target_kind(kind) when kind in ["cloak_desktop", "cloud_sprite"], do: {:ok, kind}
  defp parse_target_kind(_other), do: {:error, :invalid_target_kind}

  defp parse_background_poll(nil), do: {:ok, false}
  defp parse_background_poll(val) when is_boolean(val), do: {:ok, val}
  defp parse_background_poll(_other), do: {:error, :invalid_background_poll}
end
