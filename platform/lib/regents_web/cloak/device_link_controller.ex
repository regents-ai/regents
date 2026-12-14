defmodule RegentsWeb.Cloak.DeviceLinkController do
  @moduledoc """
  HTTP API controller for PKCE S256 + Ed25519 Cloak Desktop device linking:
  - `POST /api/v1/cloak/device-link/start`
  - `POST /api/v1/cloak/device-link/poll`
  - `GET /api/v1/cloak/device-link/:link_id`
  - `POST /api/v1/cloak/device-link/:link_id/decision`
  - `POST /api/v1/cloak/device-link/revoke`
  """

  use RegentsWeb, :controller

  alias Regents.Account.Accounts
  alias Regents.Account.Actors.{Human, System}
  alias Regents.Cloak
  alias Regents.Cloak.{Crypto, DeviceLinkChallenge, LinkedDevice, TrioWorkflows}
  alias RegentsWeb.Cloak.Auth

  @poll_interval_seconds 2
  @qr_base_url "https://regents.sh/device-link/"

  def start(conn, params) do
    conn = Auth.put_private_headers(conn)

    case Auth.admit_rate_limit(conn, :cloak_device_link_start) do
      :ok ->
        do_start(conn, params)

      {:error, :rate_limited, retry_after} ->
        conn
        |> put_resp_header("retry-after", to_string(retry_after))
        |> Auth.send_error(
          429,
          "rate_limited",
          "Too many device-link requests. Try again shortly."
        )
    end
  end

  def poll(conn, params) do
    conn = Auth.put_private_headers(conn)

    case Auth.admit_rate_limit(conn, :cloak_device_link_poll) do
      :ok ->
        do_poll(conn, params)

      {:error, :rate_limited, retry_after} ->
        conn
        |> put_resp_header("retry-after", to_string(retry_after))
        |> Auth.send_error(429, "rate_limited", "Too many poll requests. Slow down and retry.")
    end
  end

  def show(conn, %{"link_id" => link_id}) do
    conn = Auth.put_private_headers(conn)

    case Auth.authenticate(conn, [:privy_pair, :browser_session]) do
      {:ok, %{human: human}} ->
        case TrioWorkflows.lookup_challenge(link_id, human) do
          {:ok, %DeviceLinkChallenge{} = challenge} ->
            json(conn, %{challenge: DeviceLinkChallenge.present(challenge)})

          {:ok, nil} ->
            Auth.send_error(
              conn,
              404,
              "challenge_not_found",
              "Device-link challenge was not found."
            )

          {:error, _reason} ->
            Auth.send_error(
              conn,
              503,
              "device_link_unavailable",
              "Unable to read challenge right now."
            )
        end

      {:error, reason} ->
        Auth.send_auth_error(conn, reason)
    end
  end

  def decision(conn, %{"link_id" => link_id} = params) do
    conn = Auth.put_private_headers(conn)

    case Auth.authenticate(conn, [:privy_pair, :browser_session]) do
      {:ok, ctx} ->
        do_decision(conn, link_id, params, ctx)

      {:error, reason} ->
        Auth.send_auth_error(conn, reason)
    end
  end

  def revoke(conn, params) do
    conn = Auth.put_private_headers(conn)

    case Auth.authenticate(conn, [:device_token, :privy_pair, :browser_session]) do
      {:ok, ctx} ->
        do_revoke(conn, params, ctx)

      {:error, reason} ->
        Auth.send_auth_error(conn, reason)
    end
  end

  defp do_start(conn, params) do
    with {:ok, attrs} <- build_start_attrs(params),
         {:ok, challenge} <- Cloak.start_device_link_challenge(attrs, actor: %System{}) do
      json(conn, %{
        linkId: challenge.link_id,
        shortCode: challenge.short_code,
        qrUrl: @qr_base_url <> challenge.link_id,
        pollIntervalSeconds: @poll_interval_seconds,
        expiresAtUnix: DateTime.to_unix(challenge.expires_at)
      })
    else
      {:error, :invalid_params, message} ->
        Auth.send_error(conn, 422, "invalid_device_link_request", message)

      {:error, %Ash.Error.Invalid{} = error} ->
        message =
          error
          |> Auth.ash_error_messages()
          |> List.first() || "Invalid device-link request."

        Auth.send_error(conn, 422, "invalid_device_link_request", message)

      {:error, _reason} ->
        Auth.send_error(conn, 503, "device_link_unavailable", "Unable to start device link.")
    end
  end

  defp do_poll(conn, params) do
    with {:ok, link_id} <- require_string(params["linkId"], 128),
         {:ok, pkce_verifier} <- require_string(params["pkceVerifier"], 128),
         device_sig <- params["deviceSignatureB64Url"],
         {:ok, %DeviceLinkChallenge{} = challenge} <-
           Cloak.get_device_link_by_link_id(link_id, actor: %System{}) do
      if valid_poll_proof?(challenge, link_id, pkce_verifier, device_sig) do
        render_poll_state(conn, challenge)
      else
        Auth.send_error(
          conn,
          403,
          "invalid_device_proof",
          "PKCE verifier or Ed25519 signature verification failed."
        )
      end
    else
      {:ok, nil} ->
        Auth.send_error(conn, 404, "challenge_not_found", "Device-link challenge was not found.")

      {:error, :invalid_string} ->
        Auth.send_error(conn, 400, "invalid_poll_request", "Provide linkId and pkceVerifier.")

      {:error, _reason} ->
        Auth.send_error(conn, 503, "device_link_unavailable", "Unable to poll device link.")
    end
  end

  defp render_poll_state(conn, challenge) do
    case DeviceLinkChallenge.effective_status(challenge) do
      "expired" ->
        conn |> put_status(410) |> json(%{status: "expired"})

      "pending" ->
        json(conn, %{status: "pending", expiresAtUnix: DateTime.to_unix(challenge.expires_at)})

      "denied" ->
        json(conn, %{status: "denied"})

      "consumed" ->
        json(conn, %{status: "consumed"})

      "approved" ->
        consume_and_respond(conn, challenge)
    end
  end

  defp consume_and_respond(conn, challenge) do
    case TrioWorkflows.consume_device_link(challenge) do
      {:ok, %{device: device, device_session_token: token}} ->
        with {:ok, account, human} <- load_owner_account(device.human_account_id),
             {:ok, devices} <- Cloak.list_linked_devices_for_human(actor: human) do
          json(conn, %{
            status: "approved",
            deviceId: device.device_id,
            deviceSessionToken: token,
            sessionExpiresAtUnix: DateTime.to_unix(device.session_expires_at),
            account: TrioWorkflows.build_account_summary(account, devices)
          })
        else
          {:error, _reason} ->
            Auth.send_error(conn, 503, "account_unavailable", "Unable to load account summary.")
        end

      {:error, %Ash.Error.Invalid{} = error} ->
        messages = Auth.ash_error_messages(error)

        cond do
          "challenge_expired" in messages ->
            conn |> put_status(410) |> json(%{status: "expired"})

          "challenge_not_approved" in messages ->
            json(conn, %{status: "consumed"})

          true ->
            Auth.send_error(conn, 409, "challenge_conflict", "Challenge could not be consumed.")
        end

      {:error, _reason} ->
        Auth.send_error(conn, 503, "device_link_unavailable", "Unable to complete device link.")
    end
  end

  defp do_decision(conn, link_id, params, %{auth_mode: auth_mode, human: human, account: account}) do
    decision = params["decision"]
    biometric_verified = params["biometricVerified"]

    cond do
      decision not in ["approve", "deny"] ->
        Auth.send_error(conn, 400, "invalid_decision", "Provide decision as approve or deny.")

      auth_mode == :privy_pair and decision == "approve" and biometric_verified != true ->
        Auth.send_error(
          conn,
          403,
          "biometric_verification_required",
          "Biometric verification is required to approve a device link from mobile."
        )

      true ->
        apply_decision(conn, link_id, decision, params["deviceName"], human, account)
    end
  end

  defp apply_decision(conn, link_id, decision, device_name, human, account) do
    case TrioWorkflows.lookup_challenge(link_id, human) do
      {:ok, %DeviceLinkChallenge{} = challenge} ->
        run_decision(conn, challenge, decision, device_name, human, account)

      {:ok, nil} ->
        Auth.send_error(conn, 404, "challenge_not_found", "Device-link challenge was not found.")

      {:error, _reason} ->
        Auth.send_error(conn, 503, "device_link_unavailable", "Unable to update challenge.")
    end
  end

  defp run_decision(conn, challenge, "approve", device_name, human, account) do
    opts = if is_binary(device_name), do: [device_label: device_name], else: []

    case TrioWorkflows.approve_device_link(challenge, human, account, opts) do
      {:ok, %{challenge: approved, linked_device: device}} ->
        json(conn, %{
          challenge: DeviceLinkChallenge.present(approved),
          linkedDevice: LinkedDevice.present_summary(device)
        })

      {:error, %Ash.Error.Invalid{} = error} ->
        render_decision_error(conn, error)

      {:error, _reason} ->
        Auth.send_error(conn, 503, "device_link_unavailable", "Unable to approve challenge.")
    end
  end

  defp run_decision(conn, challenge, "deny", _device_name, human, _account) do
    case TrioWorkflows.deny_device_link(challenge, human) do
      {:ok, denied} ->
        json(conn, %{
          challenge: DeviceLinkChallenge.present(denied),
          linkedDevice: nil
        })

      {:error, %Ash.Error.Invalid{} = error} ->
        render_decision_error(conn, error)

      {:error, _reason} ->
        Auth.send_error(conn, 503, "device_link_unavailable", "Unable to deny challenge.")
    end
  end

  defp render_decision_error(conn, error) do
    messages = Auth.ash_error_messages(error)

    cond do
      "challenge_expired" in messages ->
        Auth.send_error(conn, 410, "challenge_expired", "Device-link challenge has expired.")

      "challenge_already_used" in messages ->
        Auth.send_error(
          conn,
          409,
          "challenge_already_used",
          "Device-link challenge was already used."
        )

      true ->
        Auth.send_error(conn, 422, "invalid_decision", "Challenge decision could not be saved.")
    end
  end

  defp do_revoke(conn, params, %{human: human, device: caller_device}) do
    case resolve_revoke_target(params["deviceId"], caller_device, human) do
      {:ok, %LinkedDevice{} = target} ->
        perform_revoke(conn, target, human)

      {:ok, nil} ->
        Auth.send_error(conn, 404, "device_not_found", "Linked device was not found.")

      {:error, :missing_device_id} ->
        Auth.send_error(conn, 400, "invalid_revoke_request", "Provide deviceId to revoke.")

      {:error, _reason} ->
        Auth.send_error(conn, 503, "revoke_failed", "Unable to revoke device.")
    end
  end

  defp resolve_revoke_target(device_id, _caller_device, human)
       when is_binary(device_id) and device_id != "" do
    Cloak.get_linked_device_by_device_id(String.trim(device_id), actor: human)
  end

  defp resolve_revoke_target(nil, %LinkedDevice{} = caller_device, _human),
    do: {:ok, caller_device}

  defp resolve_revoke_target(_device_id, _caller_device, _human),
    do: {:error, :missing_device_id}

  defp perform_revoke(conn, target, human) do
    case Cloak.revoke_linked_device(target, actor: human) do
      {:ok, _revoked} -> json(conn, %{ok: true})
      {:error, _reason} -> Auth.send_error(conn, 503, "revoke_failed", "Unable to revoke device.")
    end
  end

  defp valid_poll_proof?(challenge, link_id, pkce_verifier, device_sig) do
    pkce_ok? = Crypto.verify_pkce_s256?(pkce_verifier, challenge.pkce_challenge_s256)

    sig_ok? =
      if is_binary(challenge.device_signing_pub_key_b64_url) do
        Crypto.verify_ed25519_link_signature?(
          link_id,
          pkce_verifier,
          device_sig,
          challenge.device_signing_pub_key_b64_url
        )
      else
        true
      end

    pkce_ok? and sig_ok?
  end

  defp build_start_attrs(params) when is_map(params) do
    with {:ok, scopes} <- parse_scopes(params["requestedScopes"]) do
      attrs =
        %{
          device_label: trim_or_nil(params["deviceLabel"]),
          platform: trim_or_nil(params["platform"]),
          cloak_version: trim_or_nil(params["cloakVersion"]),
          device_signing_pub_key_b64_url: trim_or_nil(params["deviceSigningPubKeyB64Url"]),
          device_box_pub_key_b64_url: trim_or_nil(params["deviceBoxPubKeyB64Url"]),
          pkce_challenge_s256: trim_or_nil(params["pkceChallengeS256"]),
          requested_scopes: scopes,
          tailscale_origin: trim_or_nil(params["tailscaleOrigin"]),
          fingerprint: trim_or_nil(params["fingerprint"])
        }
        |> maybe_put(:target, trim_or_nil(params["target"]))
        |> maybe_put(:origin, trim_or_nil(params["origin"]))

      {:ok, attrs}
    end
  end

  defp parse_scopes(nil), do: {:ok, []}

  defp parse_scopes(scopes) when is_list(scopes) do
    if Enum.all?(scopes, &is_binary/1) do
      {:ok, Enum.map(scopes, &String.trim/1)}
    else
      {:error, :invalid_params, "requestedScopes must be a list of strings."}
    end
  end

  defp parse_scopes(_other),
    do: {:error, :invalid_params, "requestedScopes must be a list of strings."}

  defp load_owner_account(human_account_id) do
    case Accounts.accounts_by_ids([human_account_id], actor: %System{}) do
      {:ok, [base]} ->
        human = Human.for_account(base)

        case Accounts.get_human_account(base.id, actor: human) do
          {:ok, full} -> {:ok, full, Human.for_account(full)}
          {:error, _reason} -> {:ok, base, human}
        end

      _ ->
        {:error, :account_unavailable}
    end
  end

  defp require_string(value, max_len) when is_binary(value) do
    trimmed = String.trim(value)

    if trimmed != "" and byte_size(trimmed) <= max_len,
      do: {:ok, trimmed},
      else: {:error, :invalid_string}
  end

  defp require_string(_value, _max_len), do: {:error, :invalid_string}

  defp trim_or_nil(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp trim_or_nil(_other), do: nil

  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, key, val), do: Map.put(map, key, val)
end
