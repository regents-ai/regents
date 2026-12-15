defmodule RegentsWeb.Cloak.Auth do
  @moduledoc """
  Shared authentication, rate-limiting, and JSON refusal helpers for Cloak Trio
  API endpoints.

  Supports three mutually explicit authentication modes per endpoint:
  - `:privy_pair` (`Authorization: Bearer <access>` + `Privy-Id-Token`)
  - `:device_token` (`Authorization: Bearer <deviceSessionToken>`)
  - `:browser_session` (cookie lineage resolved via `SessionAuthority` + CSRF
    token verification on state-changing HTTP methods)
  """

  import Plug.Conn

  alias Regents.Account.Accounts
  alias Regents.Account.Accounts.SessionAuthority
  alias Regents.Account.Actors.{Human, System}
  alias Regents.Cloak.TrioWorkflows
  alias Regents.RateLimiter
  alias RegentsWeb.Account.PrivyPair
  alias RegentsWeb.ClientAddress

  @forms_token Plug.CSRFProtection.init(with: :clear_session)
  @safe_methods ~w(GET HEAD OPTIONS)
  @max_bearer_bytes 512

  @doc "Applies private non-cacheable headers required on every Cloak API response."
  @spec put_private_headers(Plug.Conn.t()) :: Plug.Conn.t()
  def put_private_headers(conn) do
    conn
    |> put_resp_header("cache-control", "private, no-store")
    |> put_resp_header("vary", "Authorization, Privy-Id-Token")
  end

  @doc "Enforces a per-client-address rate limit from `config :regents, :limits`."
  @spec admit_rate_limit(Plug.Conn.t(), atom()) ::
          :ok | {:error, :rate_limited, pos_integer()}
  def admit_rate_limit(conn, limit_name) when is_atom(limit_name) do
    limits = Application.fetch_env!(:regents, :limits)
    spec = Keyword.fetch!(limits, limit_name)
    limit = Keyword.fetch!(spec, :limit)
    window = Keyword.fetch!(spec, :window_seconds)
    {client_key, _source} = ClientAddress.key(conn)

    case RateLimiter.admit({limit_name, client_key}, limit, window) do
      {:ok, _budget} -> :ok
      {:error, :rate_limited, budget} -> {:error, :rate_limited, budget.reset}
    end
  end

  @doc "Authenticates a request using one of `allowed_modes`."
  @spec authenticate(
          Plug.Conn.t(),
          [:privy_pair | :device_token | :privy_bearer | :browser_session]
        ) ::
          {:ok, map()} | {:error, atom()}
  def authenticate(conn, allowed_modes) when is_list(allowed_modes) do
    has_auth_header? = get_req_header(conn, "authorization") != []
    has_privy_id_token? = get_req_header(conn, "privy-id-token") != []

    cond do
      has_auth_header? and has_privy_id_token? ->
        if :privy_pair in allowed_modes,
          do: authenticate_privy_pair(conn),
          else: {:error, :unauthenticated}

      has_auth_header? ->
        authenticate_bearer(conn, allowed_modes)

      :browser_session in allowed_modes ->
        authenticate_browser_session(conn)

      true ->
        {:error, :unauthenticated}
    end
  end

  defp authenticate_bearer(conn, allowed_modes) do
    cond do
      :device_token in allowed_modes and :privy_bearer in allowed_modes ->
        case authenticate_device_token(conn) do
          {:ok, auth} -> {:ok, auth}
          {:error, :unauthenticated} -> authenticate_privy_bearer(conn)
          {:error, reason} -> {:error, reason}
        end

      :device_token in allowed_modes ->
        authenticate_device_token(conn)

      :privy_bearer in allowed_modes ->
        authenticate_privy_bearer(conn)

      true ->
        {:error, :unauthenticated}
    end
  end

  @doc "Resolves a verified Privy session to an existing `HumanAccount` read-only."
  @spec resolve_account_for_privy_session(map()) ::
          {:ok, map(), Human.t()} | {:error, :account_not_found | :account_unavailable}
  def resolve_account_for_privy_session(%{privy_user_id: did} = session) do
    sys = %System{}

    case Accounts.get_by_privy_did(did, actor: sys) do
      {:ok, %{} = account} ->
        load_full_account(account)

      {:ok, nil} ->
        lookup_by_verified_wallets(Map.get(session, :wallet_addresses, []), sys)

      {:error, _reason} ->
        {:error, :account_unavailable}
    end
  end

  @doc "Extracts error messages from an Ash error struct for HTTP status classification."
  @spec ash_error_messages(term()) :: [String.t()]
  def ash_error_messages(%{errors: errors}) when is_list(errors) do
    errors
    |> Enum.map(&Map.get(&1, :message))
    |> Enum.filter(&is_binary/1)
  end

  def ash_error_messages(_error), do: []

  @doc "Sends a structured JSON error payload with `private, no-store` headers."
  @spec send_error(Plug.Conn.t(), non_neg_integer(), String.t(), String.t()) :: Plug.Conn.t()
  def send_error(conn, status, code, message) do
    conn
    |> put_private_headers()
    |> put_status(status)
    |> Phoenix.Controller.json(%{error: code, message: message})
  end

  @doc "Maps an authentication error atom into an HTTP error response."
  @spec send_auth_error(Plug.Conn.t(), atom()) :: Plug.Conn.t()
  def send_auth_error(conn, :unconfigured),
    do: send_error(conn, 503, "auth_unconfigured", "Sign-in checks are not configured.")

  def send_auth_error(conn, :account_not_found),
    do:
      send_error(
        conn,
        404,
        "account_not_found",
        "No Regents account exists for this sign-in yet."
      )

  def send_auth_error(conn, :account_unavailable),
    do:
      send_error(conn, 503, "account_unavailable", "Account service is temporarily unavailable.")

  def send_auth_error(conn, _reason),
    do: send_error(conn, 401, "authentication_required", "Valid authentication is required.")

  defp authenticate_privy_pair(conn) do
    with {:ok, session} <- PrivyPair.verify(conn),
         {:ok, account, human} <- resolve_account_for_privy_session(session) do
      {:ok,
       %{
         auth_mode: :privy_pair,
         human: human,
         account: account,
         device: nil,
         privy_session: session
       }}
    end
  end

  defp authenticate_privy_bearer(conn) do
    with {:ok, session} <- verify_privy_bearer_token(conn),
         {:ok, account, human} <- resolve_account_for_privy_session(session) do
      {:ok,
       %{
         auth_mode: :privy_bearer,
         human: human,
         account: account,
         device: nil,
         privy_session: session
       }}
    end
  end

  defp verify_privy_bearer_token(conn) do
    privy_opts = Application.get_env(:regents, :privy, [])

    with {:ok, access} <- extract_privy_jwt(conn),
         :ok <- ensure_privy_configured(privy_opts),
         {:ok, verified} <- RegentPrivy.verify_token(access, privy_opts),
         true <- get_req_header(conn, "x-privy-user-id") in [[], [verified.privy_user_id]] do
      {:ok, verified}
    else
      {:error, :unconfigured} -> {:error, :unconfigured}
      {:error, :invalid_verification_key} -> {:error, :unconfigured}
      _ -> {:error, :unauthenticated}
    end
  end

  defp extract_privy_jwt(conn) do
    with [header] <- get_req_header(conn, "authorization"),
         [scheme, token] <- String.split(header, " ", parts: 2),
         true <- String.downcase(scheme) == "bearer",
         trimmed <- String.trim(token),
         true <- byte_size(trimmed) in 16..32_768 do
      {:ok, trimmed}
    else
      _ -> {:error, :unauthenticated}
    end
  end

  defp ensure_privy_configured(privy_opts) do
    if is_binary(privy_opts[:app_id]) and privy_opts[:app_id] != "" and
         is_binary(privy_opts[:verification_key]) and privy_opts[:verification_key] != "" do
      :ok
    else
      {:error, :unconfigured}
    end
  end

  defp authenticate_device_token(conn) do
    with {:ok, raw_token} <- extract_bearer_token(conn),
         {:ok, %{} = device} <- TrioWorkflows.resolve_device_by_token(raw_token),
         {:ok, account, human} <- load_account_by_id(device.human_account_id) do
      {:ok,
       %{
         auth_mode: :device_token,
         human: human,
         account: account,
         device: device,
         privy_session: nil
       }}
    else
      {:ok, nil} -> {:error, :unauthenticated}
      {:error, reason} -> {:error, reason}
    end
  end

  defp authenticate_browser_session(conn) do
    case conn.private[:plug_session_fetch] do
      :done ->
        resolve_browser_session(conn)

      fetch_fn when is_function(fetch_fn, 1) ->
        conn |> fetch_session() |> resolve_browser_session()

      _other ->
        {:error, :unauthenticated}
    end
  end

  defp resolve_browser_session(conn) do
    conn = maybe_verify_csrf(conn)

    {_lineage, account} =
      conn |> get_session() |> SessionAuthority.claim() |> SessionAuthority.resolve()

    case account do
      %{} ->
        {:ok, full_account, human} = load_full_account(account)

        {:ok,
         %{
           auth_mode: :browser_session,
           human: human,
           account: full_account,
           device: nil,
           privy_session: nil
         }}

      nil ->
        {:error, :unauthenticated}
    end
  end

  defp maybe_verify_csrf(%{method: method} = conn) when method in @safe_methods, do: conn
  defp maybe_verify_csrf(conn), do: Plug.CSRFProtection.call(conn, @forms_token)

  defp extract_bearer_token(conn) do
    with [header] <- get_req_header(conn, "authorization"),
         [scheme, token] <- String.split(header, " ", parts: 2),
         true <- String.downcase(scheme) == "bearer",
         trimmed <- String.trim(token),
         true <- byte_size(trimmed) in 16..@max_bearer_bytes do
      {:ok, trimmed}
    else
      _ -> {:error, :unauthenticated}
    end
  end

  defp lookup_by_verified_wallets([], _sys), do: {:error, :account_not_found}

  defp lookup_by_verified_wallets(wallets, sys) when is_list(wallets) do
    cleaned = Enum.filter(wallets, &(is_binary(&1) and &1 != ""))

    if cleaned == [] do
      {:error, :account_not_found}
    else
      case Accounts.accounts_holding_wallets(cleaned, actor: sys) do
        {:ok, [single_account]} -> load_full_account(single_account)
        {:ok, _none_or_ambiguous} -> {:error, :account_not_found}
        {:error, _reason} -> {:error, :account_unavailable}
      end
    end
  end

  defp load_account_by_id(human_account_id) do
    case Accounts.accounts_by_ids([human_account_id], actor: %System{}) do
      {:ok, [account]} -> load_full_account(account)
      {:ok, []} -> {:error, :unauthenticated}
      {:error, _reason} -> {:error, :account_unavailable}
    end
  end

  defp load_full_account(base_account) do
    human = Human.for_account(base_account)

    case Accounts.get_human_account(base_account.id, actor: human) do
      {:ok, full_account} -> {:ok, full_account, Human.for_account(full_account)}
      {:error, _reason} -> {:ok, base_account, human}
    end
  end
end
