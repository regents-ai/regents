defmodule Regents.Keyfleet.Onboarding.Guard do
  @moduledoc """
  ETS-backed blast-radius shield and rate limiter for Personal Fleet Onboarding
  Passes (`kfp_...`).

  Protects Postgres and fleet owners from:
    * **Code brute-force**: caps failed pairing attempts per client IP (`10 / 60s`).
    * **Pass issuance spam**: caps new passes per fleet owner (`8 / 10m`, `25 / 1h`).
    * **1M-follower viral leak stampede**:
        1. Caches terminal pass states (`:revoked`, `:expired`, `:exhausted`,
           `:locked_abuse`, `:unknown`) in ETS so subsequent attempts fail fast
           in microseconds without touching Postgres or `FOR UPDATE` row locks.
        2. Caps global burst traffic per pass hash (`30 attempts / 60s`).
        3. Tracks distinct client IP tags per pass over a 5-minute window and
           failure spikes over a 2-minute window; breaching either trips the
           automatic abuse circuit breaker (`:trip_abuse_lock`) to lock the
           leaked pass immediately before slots or DB connections are exhausted.
  """

  use GenServer

  @table __MODULE__
  @topic "keyfleet:onboarding_guard"

  @default_config %{
    ip_failure_limit: 10,
    ip_failure_window_s: 60,
    pass_burst_limit: 30,
    pass_burst_window_s: 60,
    distinct_ip_limit: 6,
    distinct_ip_window_s: 300,
    failure_spike_limit: 15,
    failure_spike_window_s: 120,
    owner_issue_short_limit: 8,
    owner_issue_short_window_s: 600,
    owner_issue_hour_limit: 25,
    owner_issue_hour_window_s: 3_600,
    negative_cache_ttl_s: 60,
    unknown_cache_ttl_s: 15,
    max_entries: 50_000
  }

  @type terminal_reason ::
          :pass_revoked
          | :pass_expired
          | :pass_exhausted
          | :pass_locked_abuse
          | :invalid_onboarding_pass

  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(_opts) do
    GenServer.start_link(__MODULE__, nil, name: __MODULE__)
  end

  @doc "Runtime configuration (overridable in tests via `:regents, __MODULE__`)."
  @spec config() :: map()
  def config do
    overrides = Application.get_env(:regents, __MODULE__, []) |> Map.new()
    Map.merge(@default_config, overrides)
  end

  @doc "Clears all ETS entries (for tests)."
  @spec reset!() :: :ok
  def reset! do
    if :ets.whereis(@table) != :undefined do
      :ets.delete_all_objects(@table)
    end

    :ok
  end

  @doc """
  Enforces per-owner pass issuance anti-spam budgets (`8 / 10m` and `25 / 1h`).
  Returns `:ok` or `{:error, :issue_rate_limited, retry_after_seconds}`.
  """
  @spec check_issue_budget(integer()) :: :ok | {:error, :issue_rate_limited, pos_integer()}
  def check_issue_budget(owner_account_id) when is_integer(owner_account_id) do
    if ensure_table() do
      cfg = config()

      with :ok <-
             admit_counter(
               {:issue_short, owner_account_id},
               cfg.owner_issue_short_limit,
               cfg.owner_issue_short_window_s
             ),
           :ok <-
             admit_counter(
               {:issue_hour, owner_account_id},
               cfg.owner_issue_hour_limit,
               cfg.owner_issue_hour_window_s
             ) do
        :ok
      else
        {:rate_limited, retry_after} -> {:error, :issue_rate_limited, retry_after}
      end
    else
      :ok
    end
  end

  @doc """
  Fast-path pre-transaction guard executed BEFORE touching Postgres or `FOR UPDATE`.

  Returns:
    * `:ok` — caller may proceed to Postgres redemption.
    * `{:error, :pass_rate_limited, retry_after}` — IP failure cap or pass burst cap hit.
    * `{:error, terminal_reason}` — cached revoked/expired/exhausted/locked/unknown pass.
    * `{:trip_abuse_lock, reason}` — multi-IP spike detected; caller should lock pass in DB.
  """
  @spec precheck(String.t(), String.t() | nil) ::
          :ok
          | {:trip_abuse_lock, String.t()}
          | {:error, :pass_rate_limited, pos_integer()}
          | {:error, terminal_reason()}
  def precheck(pass_hash, client_tag \\ nil) when is_binary(pass_hash) do
    if ensure_table() do
      cfg = config()
      now = System.monotonic_time(:second)

      with :ok <- check_ip_failures(client_tag, cfg, now),
           :ok <- check_negative_cache(pass_hash, now),
           :ok <- check_pass_burst(pass_hash, cfg, now) do
        check_distinct_ips(pass_hash, client_tag, cfg, now)
      end
    else
      :ok
    end
  end

  @doc """
  Records a failed redemption attempt against the client IP and (when known) the
  pass hash. Returns `{:trip_abuse_lock, "failure_spike"}` if the pass just hit
  its failure-spike threshold, otherwise `:ok`.
  """
  @spec record_failure(String.t(), String.t() | nil, atom()) ::
          :ok | {:trip_abuse_lock, String.t()}
  def record_failure(pass_hash, client_tag, reason) when is_binary(pass_hash) do
    if ensure_table() do
      cfg = config()
      maybe_increment_ip_failure(client_tag, cfg.ip_failure_window_s)
      maybe_cache_terminal(pass_hash, reason, cfg)
      check_failure_spike(pass_hash, reason, cfg)
    else
      :ok
    end
  end

  defp maybe_increment_ip_failure(client_tag, window)
       when is_binary(client_tag) and client_tag != "" do
    _ = increment_counter({:ip_fail, client_tag}, window)
    :ok
  end

  defp maybe_increment_ip_failure(_client_tag, _window), do: :ok

  defp check_failure_spike(_pass_hash, reason, _cfg)
       when reason in [:invalid_onboarding_pass, :pass_revoked, :pass_locked_abuse],
       do: :ok

  defp check_failure_spike(pass_hash, _reason, cfg) do
    case admit_counter(
           {:pass_fail, pass_hash},
           cfg.failure_spike_limit,
           cfg.failure_spike_window_s
         ) do
      :ok -> :ok
      {:rate_limited, _retry} -> {:trip_abuse_lock, "failure_spike"}
    end
  end

  @doc "Immediately poisons ETS cache for a pass hash locally and across peers (called on revoke / abuse-lock / exhaust)."
  @spec mark_terminal(String.t(), terminal_reason()) :: :ok
  def mark_terminal(pass_hash, reason) when is_binary(pass_hash) do
    apply_mark_terminal(pass_hash, reason)
    broadcast({:guard_terminal, pass_hash, reason})
    :ok
  end

  @doc "Clears any cached terminal state for a pass hash locally and across peers (e.g., if capacity was raised)."
  @spec clear_terminal(String.t()) :: :ok
  def clear_terminal(pass_hash) when is_binary(pass_hash) do
    apply_clear_terminal(pass_hash)
    broadcast({:guard_clear_terminal, pass_hash})
    :ok
  end

  defp apply_mark_terminal(pass_hash, reason) do
    if ensure_table() do
      cfg = config()

      ttl =
        if reason == :invalid_onboarding_pass,
          do: cfg.unknown_cache_ttl_s,
          else: cfg.negative_cache_ttl_s

      key = {:terminal, pass_hash}

      if has_capacity_for?(key, cfg) do
        expires_at = System.monotonic_time(:second) + ttl
        :ets.insert(@table, {key, reason, expires_at})
      end
    end
  end

  defp apply_clear_terminal(pass_hash) do
    if :ets.whereis(@table) != :undefined do
      :ets.delete(@table, {:terminal, pass_hash})
    end
  end

  defp broadcast(message) do
    if pid = Process.whereis(Regents.PubSub) do
      _ = pid
      Phoenix.PubSub.broadcast(Regents.PubSub, @topic, message)
    end
  end

  defp check_ip_failures(nil, _cfg, _now), do: :ok
  defp check_ip_failures("", _cfg, _now), do: :ok

  defp check_ip_failures(client_tag, cfg, now) do
    window = cfg.ip_failure_window_s
    bucket = Integer.floor_div(now, window)
    row = {:counter, window, {:ip_fail, client_tag}, bucket}

    case :ets.lookup(@table, row) do
      [{^row, count}] when count >= cfg.ip_failure_limit ->
        {:error, :pass_rate_limited, max((bucket + 1) * window - now, 1)}

      _other ->
        :ok
    end
  end

  defp check_negative_cache(pass_hash, now) do
    case :ets.lookup(@table, {:terminal, pass_hash}) do
      [{{:terminal, ^pass_hash}, reason, expires_at}] when expires_at > now ->
        {:error, reason}

      [{{:terminal, ^pass_hash}, _reason, _expired}] ->
        :ets.delete(@table, {:terminal, pass_hash})
        :ok

      [] ->
        :ok
    end
  end

  defp check_pass_burst(pass_hash, cfg, _now) do
    case admit_counter({:pass_burst, pass_hash}, cfg.pass_burst_limit, cfg.pass_burst_window_s) do
      :ok -> :ok
      {:rate_limited, retry_after} -> {:error, :pass_rate_limited, retry_after}
    end
  end

  defp check_distinct_ips(_pass_hash, nil, _cfg, _now), do: :ok
  defp check_distinct_ips(_pass_hash, "", _cfg, _now), do: :ok

  defp check_distinct_ips(pass_hash, client_tag, cfg, now) do
    window = cfg.distinct_ip_window_s
    bucket = Integer.floor_div(now, window)
    ip_key = {:pass_ip, window, pass_hash, bucket, client_tag}

    cond do
      :ets.member(@table, ip_key) ->
        :ok

      not has_capacity_for?(ip_key, cfg) ->
        {:error, :pass_rate_limited, 15}

      :ets.insert_new(@table, {ip_key, true}) ->
        count_key = {:pass_ip_count, window, pass_hash, bucket}
        distinct = :ets.update_counter(@table, count_key, {2, 1}, {count_key, 0})

        if distinct >= cfg.distinct_ip_limit do
          {:trip_abuse_lock, "multi_ip_spike"}
        else
          :ok
        end

      true ->
        :ok
    end
  end

  defp maybe_cache_terminal(pass_hash, reason, cfg)
       when reason in [
              :pass_revoked,
              :pass_expired,
              :pass_exhausted,
              :pass_locked_abuse,
              :invalid_onboarding_pass
            ] do
    key = {:terminal, pass_hash}

    if has_capacity_for?(key, cfg) do
      ttl =
        if reason == :invalid_onboarding_pass,
          do: cfg.unknown_cache_ttl_s,
          else: cfg.negative_cache_ttl_s

      :ets.insert(@table, {key, reason, System.monotonic_time(:second) + ttl})
    end

    :ok
  end

  defp maybe_cache_terminal(_pass_hash, _reason, _cfg), do: :ok

  defp admit_counter(key, limit, window) do
    case increment_counter(key, window) do
      {:saturated, retry_after} -> {:rate_limited, retry_after}
      {count, _retry_after} when count <= limit -> :ok
      {_count, retry_after} -> {:rate_limited, retry_after}
    end
  end

  defp increment_counter(key, window) do
    now = System.monotonic_time(:second)
    bucket = Integer.floor_div(now, window)
    row = {:counter, window, key, bucket}
    retry_after = max((bucket + 1) * window - now, 1)

    if has_capacity_for?(row, config()) do
      count = :ets.update_counter(@table, row, {2, 1}, {row, 0})
      {count, retry_after}
    else
      {:saturated, min(retry_after, 15)}
    end
  end

  defp has_capacity_for?(key, cfg) do
    size = :ets.info(@table, :size)

    cond do
      not is_integer(size) or size < cfg.max_entries ->
        true

      :ets.member(@table, key) ->
        true

      true ->
        request_async_sweep()
        false
    end
  end

  defp request_async_sweep do
    if pid = Regents.Runtime.whereis(__MODULE__), do: send(pid, :request_sweep)
  end

  defp ensure_table do
    case :ets.whereis(@table) do
      :undefined ->
        Regents.EtsOwner.ensure_table(@table, [
          :named_table,
          :public,
          :set,
          read_concurrency: true,
          write_concurrency: true
        ]) != :undefined

      _ref ->
        true
    end
  end

  @impl true
  def init(nil) do
    :ets.new(@table, [
      :named_table,
      :public,
      :set,
      read_concurrency: true,
      write_concurrency: true
    ])

    if Process.whereis(Regents.PubSub) do
      :ok = Phoenix.PubSub.subscribe(Regents.PubSub, @topic)
    end

    schedule_sweep()
    {:ok, %{sweep_pending?: false}}
  end

  @impl true
  def handle_info({:guard_terminal, pass_hash, reason}, state) do
    apply_mark_terminal(pass_hash, reason)
    {:noreply, state}
  end

  def handle_info({:guard_clear_terminal, pass_hash}, state) do
    apply_clear_terminal(pass_hash)
    {:noreply, state}
  end

  def handle_info(:request_sweep, %{sweep_pending?: true} = state), do: {:noreply, state}

  def handle_info(:request_sweep, state) do
    send(self(), :emergency_sweep)
    {:noreply, %{state | sweep_pending?: true}}
  end

  def handle_info(:emergency_sweep, state) do
    sweep_expired()
    {:noreply, %{state | sweep_pending?: false}}
  end

  def handle_info(:sweep, state) do
    sweep_expired()
    schedule_sweep()
    {:noreply, %{state | sweep_pending?: false}}
  end

  def handle_info(_other, state), do: {:noreply, state}

  defp schedule_sweep, do: Process.send_after(self(), :sweep, :timer.seconds(60))

  defp sweep_expired do
    now = System.monotonic_time(:second)

    :ets.select_delete(@table, [
      {{{:terminal, :_}, :_, :"$1"}, [{:"=<", :"$1", now}], [true]}
    ])

    for window <- [60, 120, 300, 600, 3_600] do
      current_bucket = Integer.floor_div(now, window)

      :ets.select_delete(@table, [
        {{{:counter, window, :_, :"$1"}, :_}, [{:<, :"$1", current_bucket}], [true]},
        {{{:pass_ip, window, :_, :"$1", :_}, :_}, [{:<, :"$1", current_bucket}], [true]},
        {{{:pass_ip_count, window, :_, :"$1"}, :_}, [{:<, :"$1", current_bucket}], [true]}
      ])
    end

    :ok
  end
end
