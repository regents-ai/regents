defmodule Regents.SiwaControl.Tokens do
  @moduledoc """
  The control token each signed-in browser traded for at the sign-in service
  (`Regents.SiwaControl.session/1`), keyed by the browser's sign-in topic
  (`Regents.Account.Accounts.SessionAuthority.topic/1`) and bound to the account
  it was traded for.

  When `Regents.Repo` is running (multi-machine production and database-backed
  environments), tokens are encrypted at rest with `Plug.Crypto.encrypt/3`
  (binding the SHA-256 topic digest, account ID, token, and expiry inside the
  authenticated ciphertext) and stored in `regents_app.siwa_control_tokens` so a
  `POST /siwa/session` handled on one Fly machine hands off seamlessly to a
  LiveView connected on another machine, while `forget/1` immediately invalidates
  the token across all machines. When `Regents.Repo` is not started (DB-less unit
  tests), tokens stay in the local Nebulex cache. Nothing else holds the raw
  token: not the page, the browser, a log, an error, or a plaintext database row.
  """
  use Nebulex.Cache, otp_app: :regents, adapter: Nebulex.Adapters.Local

  require Logger

  alias Regents.{Repo, Runtime}

  @salt "siwa control token v1"
  @query_timeout_ms 2_500

  @upsert_sql """
  INSERT INTO regents_app.siwa_control_tokens
    (topic_digest, account_key, encrypted_token, expires_at, inserted_at, updated_at)
  VALUES ($1, $2, $3, $4, NOW() AT TIME ZONE 'utc', NOW() AT TIME ZONE 'utc')
  ON CONFLICT (topic_digest) DO UPDATE
  SET account_key = EXCLUDED.account_key,
      encrypted_token = EXCLUDED.encrypted_token,
      expires_at = EXCLUDED.expires_at,
      updated_at = NOW() AT TIME ZONE 'utc'
  """

  @prune_expired_sql """
  DELETE FROM regents_app.siwa_control_tokens
  WHERE expires_at <= $1
  """

  @fetch_sql """
  SELECT encrypted_token, expires_at
  FROM regents_app.siwa_control_tokens
  WHERE topic_digest = $1 AND account_key = $2 AND expires_at > $3
  """

  @delete_sql """
  DELETE FROM regents_app.siwa_control_tokens
  WHERE topic_digest = $1
  """

  @doc """
  Keeps `token` for the sign-in `topic` and `account_id` until `expires_at`;
  one that has already ended is not kept.
  """
  @spec keep(String.t(), term(), String.t(), DateTime.t()) ::
          :ok | {:error, :ended | :unavailable}
  def keep(topic, account_id, token, %DateTime{} = expires_at)
      when is_binary(topic) and is_binary(token) do
    now = DateTime.utc_now()

    case DateTime.diff(expires_at, now, :millisecond) do
      ttl when ttl > 0 ->
        if db_backed?() do
          keep_in_db(topic, account_id, token, expires_at, now)
        else
          keep_local(topic, account_id, token, ttl)
        end

      _ended ->
        {:error, :ended}
    end
  end

  @doc "The token kept for the sign-in `topic`, when it was traded for `account_id`."
  @spec token(String.t(), term()) :: {:ok, String.t()} | :error
  def token(topic, account_id) when is_binary(topic) do
    if db_backed?() do
      fetch_from_db(topic, account_id)
    else
      fetch_local(topic, account_id)
    end
  end

  @doc "Forgets the token kept for the sign-in `topic`, if any."
  @spec forget(String.t() | nil) :: :ok
  def forget(nil), do: :ok

  def forget(topic) when is_binary(topic) do
    delete_local(topic)

    if db_backed?() do
      delete_from_db(topic)
    end

    :ok
  end

  defp db_backed? do
    Runtime.repo_started?() and not Regents.read_only?()
  end

  defp keep_in_db(topic, account_id, token, expires_at, now) do
    digest = topic_digest(topic)
    exp_us = DateTime.to_unix(expires_at, :microsecond)
    ciphertext = seal({digest, account_id, token, exp_us})
    account_key = to_string(account_id)

    case Repo.query(@upsert_sql, [digest, account_key, ciphertext, expires_at],
           timeout: @query_timeout_ms,
           log: false
         ) do
      {:ok, _result} ->
        delete_local(topic)
        prune_expired_in_db(now)
        :ok

      {:error, _reason} ->
        Logger.warning("SIWA control token persistence failed")
        {:error, :unavailable}
    end
  rescue
    _error ->
      Logger.warning("SIWA control token persistence raised")
      {:error, :unavailable}
  catch
    :exit, _reason ->
      Logger.warning("SIWA control token persistence exited")
      {:error, :unavailable}
  end

  defp prune_expired_in_db(now) do
    _ = Repo.query(@prune_expired_sql, [now], timeout: @query_timeout_ms, log: false)
    :ok
  rescue
    _error -> :ok
  catch
    :exit, _reason -> :ok
  end

  defp fetch_from_db(topic, account_id) do
    digest = topic_digest(topic)
    now = DateTime.utc_now()
    account_key = to_string(account_id)

    case Repo.query(@fetch_sql, [digest, account_key, now],
           timeout: @query_timeout_ms,
           log: false
         ) do
      {:ok, %{rows: [[ciphertext, _expires_at]]}} ->
        open_bound_token(ciphertext, digest, account_id, now)

      _miss_or_error ->
        :error
    end
  rescue
    _error ->
      Logger.warning("SIWA control token read raised")
      :error
  catch
    :exit, _reason ->
      Logger.warning("SIWA control token read exited")
      :error
  end

  defp delete_from_db(topic) do
    digest = topic_digest(topic)
    _ = Repo.query(@delete_sql, [digest], timeout: @query_timeout_ms, log: false)
    :ok
  rescue
    _error ->
      Logger.warning("SIWA control token delete raised")
      :ok
  catch
    :exit, _reason ->
      Logger.warning("SIWA control token delete exited")
      :ok
  end

  defp keep_local(topic, account_id, token, ttl) do
    if cache_started?() do
      put!(topic, {account_id, token}, ttl: ttl)
      :ok
    else
      {:error, :unavailable}
    end
  end

  defp fetch_local(topic, account_id) do
    if cache_started?() do
      case get!(topic) do
        {^account_id, token} -> {:ok, token}
        _none_or_another -> :error
      end
    else
      :error
    end
  end

  defp delete_local(topic) do
    if cache_started?() do
      delete!(topic)
    end

    :ok
  end

  defp cache_started?, do: not is_nil(Process.whereis(__MODULE__))

  defp topic_digest(topic), do: :crypto.hash(:sha256, topic)

  defp seal(payload), do: Plug.Crypto.encrypt(primary_key(), @salt, payload)

  defp open_bound_token(ciphertext, expected_digest, expected_account_id, now)
       when is_binary(ciphertext) do
    now_us = DateTime.to_unix(now, :microsecond)

    Enum.find_value(keyring(), :error, fn key ->
      case Plug.Crypto.decrypt(key, @salt, ciphertext, max_age: :infinity) do
        {:ok, {^expected_digest, ^expected_account_id, token, exp_us}}
        when is_binary(token) and is_integer(exp_us) and exp_us > now_us ->
          {:ok, token}

        _other ->
          nil
      end
    end)
  end

  defp primary_key do
    config = token_keyring_config()
    Keyword.fetch!(config, :primary)
  end

  defp keyring do
    config = token_keyring_config()
    primary = Keyword.fetch!(config, :primary)
    fallbacks = Keyword.get(config, :fallbacks, [])
    Enum.uniq([primary | fallbacks])
  end

  defp token_keyring_config do
    Application.get_env(:regents, :siwa_control_token_keyring) ||
      Application.fetch_env!(:regents, :event_secret_keyring)
  end
end
