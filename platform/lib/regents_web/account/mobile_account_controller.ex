defmodule RegentsWeb.Account.MobileAccountController do
  @moduledoc """
  Authenticated mobile bridge endpoints exposing:
  - `GET /api/v1/mobile/account`: unified Regents Account summary (handle,
    Keyfleet Key badge, linked wallets, paired person wallets)
  - `POST /api/v1/mobile/qr-auth/challenges`: issue an owner-bound QR challenge
  - `GET /api/v1/mobile/qr-auth/:challenge_id`: inspect challenge status
  - `POST /api/v1/mobile/qr-auth/confirm`: confirm or deny with Face ID biometric verification
  """

  use RegentsWeb, :controller

  alias Regents.Account.Accounts
  alias Regents.Account.Accounts.MobileQrChallenge
  alias Regents.Account.Actors.{Human, System}
  alias Regents.Cloak
  alias Regents.Cloak.LinkedDevice
  alias Regents.Keyfleet.{Fleets, Keys}
  alias RegentsWeb.Account.PrivyPair

  @allowed_targets %{
    "regents_web" => :regents_web,
    "cloak_mac" => :cloak_mac
  }

  @allowed_decisions %{
    "approve" => :approve,
    "deny" => :deny
  }

  def show(conn, _params) do
    with_verified_human(conn, fn conn, human, session ->
      keyfleet_key = read_primary_keyfleet_key(human)

      case Accounts.read_mobile_account_summary(keyfleet_key, actor: human) do
        {:ok, summary} ->
          enriched =
            summary
            |> tag_embedded_wallet(session)
            |> Map.put(:pairedDevices, read_paired_devices(human))

          json(conn, %{account: enriched})

        {:error, %{class: :forbidden}} ->
          error(conn, "forbidden")

        {:error, _reason} ->
          error(conn, "account_unavailable")
      end
    end)
  end

  def create_challenge(conn, params) do
    with_verified_human(conn, fn conn, human, _session ->
      with {:ok, target} <- parse_target(params["target"]),
           {:ok, origin} <- parse_origin(params["origin"]),
           {:ok, extra_attrs} <- parse_issue_attrs(params) do
        issue_and_render_challenge(conn, target, origin, extra_attrs, human)
      else
        {:error, :invalid} -> error(conn, "invalid_challenge_request")
      end
    end)
  end

  defp issue_and_render_challenge(conn, target, origin, extra_attrs, human) do
    case Accounts.issue_mobile_qr_challenge(target, origin, extra_attrs, actor: human) do
      {:ok, challenge} ->
        conn
        |> put_status(:created)
        |> json(%{challenge: MobileQrChallenge.present(challenge)})

      {:error, %{class: :forbidden}} ->
        error(conn, "forbidden")

      {:error, %{class: :invalid}} ->
        error(conn, "invalid_challenge_request")

      {:error, _reason} ->
        error(conn, "qr_auth_unavailable")
    end
  end

  def show_challenge(conn, %{"challenge_id" => challenge_id}) do
    with_verified_human(conn, fn conn, human, _session ->
      case Accounts.get_mobile_qr_challenge(challenge_id, actor: human) do
        {:ok, %MobileQrChallenge{} = challenge} ->
          json(conn, %{challenge: MobileQrChallenge.present(challenge)})

        {:ok, nil} ->
          error(conn, "challenge_not_found")

        {:error, %{class: :forbidden}} ->
          error(conn, "forbidden")

        {:error, _reason} ->
          error(conn, "qr_auth_unavailable")
      end
    end)
  end

  def confirm_challenge(conn, params) do
    with_verified_human(conn, fn conn, human, _session ->
      with {:ok, challenge_id} <- parse_challenge_id(params["challengeId"]),
           {:ok, decision} <- parse_decision(params["decision"]),
           {:ok, biometric_verified} <- parse_boolean(params["biometricVerified"]),
           {:ok, extra_attrs} <- parse_confirm_attrs(params) do
        load_and_confirm_challenge(
          conn,
          challenge_id,
          decision,
          biometric_verified,
          extra_attrs,
          human
        )
      else
        {:error, :invalid} -> error(conn, "invalid_confirm_request")
      end
    end)
  end

  defp load_and_confirm_challenge(
         conn,
         challenge_id,
         decision,
         biometric_verified,
         extra_attrs,
         human
       ) do
    case Accounts.get_mobile_qr_challenge(challenge_id, actor: human) do
      {:ok, %MobileQrChallenge{} = challenge} ->
        confirm_loaded_challenge(
          conn,
          challenge,
          decision,
          biometric_verified,
          extra_attrs,
          human
        )

      {:ok, nil} ->
        error(conn, "challenge_not_found")

      {:error, %{class: :forbidden}} ->
        error(conn, "forbidden")

      {:error, _reason} ->
        error(conn, "qr_auth_unavailable")
    end
  end

  defp confirm_loaded_challenge(conn, challenge, decision, biometric_verified, extra_attrs, human) do
    case Accounts.confirm_mobile_qr_challenge(
           challenge,
           decision,
           biometric_verified,
           extra_attrs,
           actor: human
         ) do
      {:ok, updated} ->
        json(conn, %{
          challenge: MobileQrChallenge.present(updated),
          linkedDevice: linked_device_payload(updated)
        })

      {:error, %Ash.Error.Invalid{errors: errors}} ->
        classify_confirm_error(conn, errors)

      {:error, %{class: :forbidden}} ->
        error(conn, "forbidden")

      {:error, _reason} ->
        error(conn, "qr_auth_unavailable")
    end
  end

  defp linked_device_payload(%MobileQrChallenge{status: :approved} = challenge) do
    now_iso =
      if challenge.approved_at,
        do: DateTime.to_iso8601(challenge.approved_at),
        else: DateTime.to_iso8601(DateTime.utc_now())

    %{
      id: "dev_" <> challenge.challenge_id,
      name:
        challenge.device_name ||
          if(challenge.target == :cloak_mac, do: "Cloak on Mac", else: "regents.sh Web"),
      kind: if(challenge.target == :cloak_mac, do: "cloak_mac", else: "web"),
      lastSeenAt: now_iso,
      pairedAt: now_iso
    }
  end

  defp linked_device_payload(_challenge), do: nil

  defp classify_confirm_error(conn, errors) do
    messages = Enum.map(errors, &Map.get(&1, :message))

    cond do
      "biometric_verification_required" in messages ->
        error(conn, "biometric_verification_required")

      "challenge_already_used" in messages ->
        error(conn, "challenge_already_used")

      "challenge_expired" in messages ->
        error(conn, "challenge_expired")

      true ->
        error(conn, "invalid_confirm_request")
    end
  end

  defp with_verified_human(conn, fun) do
    conn =
      conn
      |> put_resp_header("cache-control", "private, no-store")
      |> put_resp_header("vary", "Authorization, Privy-Id-Token")

    case verify_mobile_auth(conn) do
      {:ok, session} ->
        case resolve_human(session) do
          {:ok, %Human{} = human} -> fun.(conn, human, session)
          {:error, :not_found} -> error(conn, "account_not_found")
          {:error, :unavailable} -> error(conn, "account_unavailable")
        end

      {:error, :unconfigured} ->
        error(conn, "auth_unconfigured")

      {:error, :unauthenticated} ->
        error(conn, "authentication_required")
    end
  end

  # Supports both paired Privy headers (Authorization + Privy-Id-Token) and mobile
  # Bearer-only Privy access tokens sent by the Regents iOS and Android apps.
  defp verify_mobile_auth(conn) do
    case get_req_header(conn, "privy-id-token") do
      [_ | _] -> PrivyPair.verify(conn)
      [] -> verify_bearer_access_token(conn)
    end
  end

  defp verify_bearer_access_token(conn) do
    privy_opts = Application.get_env(:regents, :privy, [])

    with ["Bearer " <> access] <- get_req_header(conn, "authorization"),
         true <- byte_size(access) in 1..32_768,
         true <-
           is_binary(privy_opts[:app_id]) and privy_opts[:app_id] != "" and
             is_binary(privy_opts[:verification_key]) and privy_opts[:verification_key] != "",
         {:ok, verified} <- RegentPrivy.verify_token(access, privy_opts),
         true <- get_req_header(conn, "x-privy-user-id") in [[], [verified.privy_user_id]] do
      {:ok, verified}
    else
      false ->
        if is_binary(privy_opts[:app_id]) and privy_opts[:app_id] != "" and
             is_binary(privy_opts[:verification_key]) and privy_opts[:verification_key] != "" do
          {:error, :unauthenticated}
        else
          {:error, :unconfigured}
        end

      {:error, :invalid_verification_key} ->
        {:error, :unconfigured}

      _ ->
        {:error, :unauthenticated}
    end
  end

  defp resolve_human(%{privy_user_id: privy_user_id} = session) do
    sys = %System{}

    case Accounts.get_by_privy_did(privy_user_id, actor: sys) do
      {:ok, %{} = account} ->
        {:ok, Human.for_account(account)}

      {:ok, nil} ->
        resolve_human_by_wallets(Map.get(session, :wallet_addresses, []), sys)

      {:error, _reason} ->
        {:error, :unavailable}
    end
  end

  defp resolve_human_by_wallets(wallets, sys) when is_list(wallets) do
    cleaned = Enum.filter(wallets, &(is_binary(&1) and &1 != ""))

    if cleaned == [] do
      {:error, :not_found}
    else
      case Accounts.accounts_holding_wallets(cleaned, actor: sys) do
        {:ok, [account]} -> {:ok, Human.for_account(account)}
        {:ok, _none_or_many} -> {:error, :not_found}
        {:error, _reason} -> {:error, :unavailable}
      end
    end
  end

  defp resolve_human_by_wallets(_wallets, _sys), do: {:error, :not_found}

  defp read_paired_devices(%Human{} = human) do
    case Cloak.list_linked_devices_for_human(actor: human) do
      {:ok, devices} -> Enum.map(devices, &LinkedDevice.present_mobile_paired/1)
      {:error, _reason} -> []
    end
  end

  defp tag_embedded_wallet(summary, %{embedded_wallet_address: embedded})
       when is_binary(embedded) and embedded != "" do
    downcased = String.downcase(embedded)

    wallets =
      Enum.map(summary.linkedWallets, fn wallet ->
        if String.downcase(wallet.address) == downcased and not wallet.isPrimary do
          %{wallet | kind: "embedded", label: "Embedded Wallet"}
        else
          wallet
        end
      end)

    %{summary | linkedWallets: wallets}
  end

  defp tag_embedded_wallet(summary, _session), do: summary

  defp read_primary_keyfleet_key(%Human{wallet_addresses: []}), do: nil

  defp read_primary_keyfleet_key(%Human{wallet_addresses: wallets}) do
    case Keys.keys_held_everywhere(wallets) do
      {:ok, [first_key | _rest]} ->
        catalog_by_id = Map.new(Fleets.catalog(), &{&1.id, &1})
        fleet_name = catalog_by_id |> Map.get(first_key.fleet_id, %{}) |> Map.get(:name)

        %{
          id: "#{first_key.fleet_id}:#{first_key.token_id}",
          label: "#{fleet_name || "Keyfleet"} ##{first_key.token_id}",
          verified: true,
          fingerprint: "KF-#{first_key.token_id}"
        }

      _ ->
        nil
    end
  rescue
    _ -> nil
  end

  defp parse_target(value) when is_binary(value) do
    case Map.fetch(@allowed_targets, value) do
      {:ok, atom} -> {:ok, atom}
      :error -> {:error, :invalid}
    end
  end

  defp parse_target(_), do: {:error, :invalid}

  defp parse_decision(value) when is_binary(value) do
    case Map.fetch(@allowed_decisions, value) do
      {:ok, atom} -> {:ok, atom}
      :error -> {:error, :invalid}
    end
  end

  defp parse_decision(_), do: {:error, :invalid}

  defp parse_origin(value) when is_binary(value) do
    trimmed = String.trim(value)
    if trimmed != "" and byte_size(trimmed) <= 256, do: {:ok, trimmed}, else: {:error, :invalid}
  end

  defp parse_origin(_), do: {:error, :invalid}

  defp parse_challenge_id(value) when is_binary(value) do
    trimmed = String.trim(value)
    if byte_size(trimmed) in 6..128, do: {:ok, trimmed}, else: {:error, :invalid}
  end

  defp parse_challenge_id(_), do: {:error, :invalid}

  defp parse_boolean(value) when is_boolean(value), do: {:ok, value}
  defp parse_boolean(_), do: {:error, :invalid}

  defp parse_issue_attrs(params) do
    attrs =
      %{}
      |> maybe_put_string(:device_name, params["deviceName"], 80)
      |> maybe_put_string(:location_hint, params["locationHint"], 120)

    case params["ttlSeconds"] do
      nil -> {:ok, attrs}
      ttl when is_integer(ttl) and ttl in 30..600 -> {:ok, Map.put(attrs, :ttl_seconds, ttl)}
      _ -> {:error, :invalid}
    end
  end

  defp parse_confirm_attrs(params) do
    {:ok, maybe_put_string(%{}, :device_name, params["deviceName"], 80)}
  end

  defp maybe_put_string(acc, _key, nil, _max), do: acc

  defp maybe_put_string(acc, key, value, max) when is_binary(value) do
    trimmed = String.trim(value)

    if trimmed != "" and String.length(trimmed) <= max do
      Map.put(acc, key, trimmed)
    else
      acc
    end
  end

  defp maybe_put_string(acc, _key, _other, _max), do: acc

  @errors %{
    "authentication_required" =>
      {401, "Sign in to access your Regents mobile account.",
       "Send the Privy access token as a Bearer token and the identity token in privy-id-token."},
    "auth_unconfigured" => {503, "Sign-in checks are not set up here.", "Try again later."},
    "account_not_found" =>
      {404, "No Regents account exists for this sign-in yet.", "Sign in on regents.sh first."},
    "account_unavailable" =>
      {503, "Your account summary couldn't be read right now.", "Try again in a moment."},
    "forbidden" =>
      {403, "This sign-in cannot access that resource.", "Sign in with the owning account."},
    "invalid_challenge_request" =>
      {400, "Provide target (regents_web or cloak_mac) and a valid http/https origin.",
       "Check the request body and try again."},
    "invalid_confirm_request" =>
      {400, "Provide challengeId, decision (approve or deny), and biometricVerified.",
       "Check the request body and try again."},
    "challenge_not_found" =>
      {404, "This QR sign-in challenge could not be found.", "Scan a fresh QR code."},
    "biometric_verification_required" =>
      {403, "Face ID or Touch ID verification is required to approve this challenge.",
       "Confirm with biometrics on your iPhone and retry."},
    "challenge_already_used" =>
      {409, "This QR sign-in challenge has already been used.", "Request a new QR code."},
    "challenge_expired" =>
      {410, "This QR sign-in challenge has expired.", "Request a new QR code."},
    "qr_auth_unavailable" =>
      {503, "QR authentication is unavailable right now.", "Try again in a moment."}
  }

  defp error(conn, code) do
    {status, message, hint} = Map.fetch!(@errors, code)
    conn |> put_status(status) |> json(%{error: %{code: code, message: message, hint: hint}})
  end
end
