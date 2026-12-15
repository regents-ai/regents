defmodule RegentsWeb.Plugs.ScannerTarpit do
  @moduledoc """
  Lightweight ETS sliding-window edge tarpit that runs before rate limits,
  parsers, sessions, and routing to shed high-rate DAST scanners and recon
  probes with instant `429 Too Many Requests` before touching Postgres or Oban.

  Tracks strikes per client IP (normalized via `Fly-Client-IP` behind Fly's
  proxy, `/64` for IPv6, hashed in ETS memory only and never persisted or
  logged). Emits `[:regents, :scanner_tarpit, :blocked]` telemetry counters
  scraped by Fly Sentinel.
  """

  import Plug.Conn

  @behaviour Plug

  @table __MODULE__
  @window_seconds 60
  @heavy_threshold 6
  @status_threshold 90
  @ban_seconds 120

  @behind_fly_proxy Application.compile_env(:regents, :behind_fly_proxy, false)

  @recon_regex ~r/(?:^|\/)(?:\.env(?:\.[^\/]*)?|\.git(?:\/|$)|\.aws(?:\/|$)|\.ssh(?:\/|$)|\.ds_store|wp-login\.php|wp-admin(?:\/|$)|xmlrpc\.php|phpmyadmin(?:\/|$)|cgi-bin(?:\/|$)|vendor\/phpunit|etc\/passwd)(?:$|\/|\?)/i
  @sqli_probe_regex ~r/(?:pg_sleep\s*\(|pg_sleep_\d+|waitfor\s+delay|benchmark\s*\(\s*\d+|union\s+(?:all\s+)?select\b|extractvalue\s*\(|updatexml\s*\()/i

  defmodule Store do
    @moduledoc false
    use GenServer

    @table RegentsWeb.Plugs.ScannerTarpit
    @cleanup_interval_ms :timer.minutes(1)

    def start_link(_opts \\ []) do
      GenServer.start_link(__MODULE__, :ok, name: __MODULE__, hibernate_after: 15_000)
    end

    @impl GenServer
    def init(:ok) do
      :ets.new(@table, [
        :named_table,
        :public,
        :set,
        read_concurrency: true,
        write_concurrency: true
      ])

      schedule_cleanup()
      {:ok, %{}}
    end

    @impl GenServer
    def handle_info(:cleanup, state) do
      now = System.monotonic_time(:second)

      :ets.select_delete(@table, [
        {{{:ban, :_}, :"$1"}, [{:"=<", :"$1", now}], [true]},
        {{{:heavy, :_, :_}, :_, :"$1"}, [{:"=<", :"$1", now}], [true]},
        {{{:status, :_, :_}, :_, :"$1"}, [{:"=<", :"$1", now}], [true]}
      ])

      schedule_cleanup()
      {:noreply, state}
    end

    defp schedule_cleanup, do: Process.send_after(self(), :cleanup, @cleanup_interval_ms)
  end

  def child_spec(opts), do: Store.child_spec(opts)
  def start_link(opts \\ []), do: Store.start_link(opts)

  @doc "Clears all tarpit entries (used in tests)."
  @spec reset!() :: :ok
  def reset! do
    if :ets.whereis(@table) != :undefined do
      :ets.delete_all_objects(@table)
    end

    :ok
  end

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(conn, opts) do
    enabled? =
      Keyword.get_lazy(opts, :enabled, fn ->
        Application.get_env(:regents, :scanner_tarpit_enabled, false)
      end)

    if enabled? and :ets.whereis(@table) != :undefined and not exempt_path?(conn.request_path) do
      key = client_key(conn)
      now = System.monotonic_time(:second)

      case ban_remaining(key, now) do
        remaining when remaining > 0 ->
          emit_blocked(:tarpit_active)
          reject_429(conn, remaining)

        0 ->
          inspect_request(conn, key, now)
      end
    else
      conn
    end
  end

  defp inspect_request(conn, key, now) do
    cond do
      malformed_utf8_request?(conn) ->
        handle_heavy_strike(
          conn,
          key,
          now,
          :malformed_utf8,
          :malformed_utf8_refused,
          &reject_malformed_utf8/1
        )

      recon_probe?(conn) ->
        handle_heavy_strike(conn, key, now, :recon_probe, :recon_probe_refused, &reject_404/1)

      true ->
        register_before_send(conn, &record_response_strike(&1, key))
    end
  end

  defp handle_heavy_strike(conn, key, now, ban_reason, refuse_reason, refuse_fun) do
    if add_strike(:heavy, key, now) >= @heavy_threshold do
      ban(key, now)
      emit_blocked(ban_reason)
      reject_429(conn, @ban_seconds)
    else
      emit_blocked(refuse_reason)
      refuse_fun.(conn)
    end
  end

  defp record_response_strike(%{status: status} = conn, key)
       when status in [400, 401, 404, 422] do
    now = System.monotonic_time(:second)
    if add_strike(:status, key, now) >= @status_threshold, do: ban(key, now)
    conn
  end

  defp record_response_strike(conn, _key), do: conn

  defp malformed_utf8_request?(conn) do
    not valid_utf8_uri?(conn.request_path) or
      not valid_utf8_uri?(conn.query_string) or
      Enum.any?(conn.req_headers, fn {name, value} ->
        String.starts_with?(name, "x-siwa-") and not String.valid?(value)
      end)
  end

  defp valid_utf8_uri?(value) do
    String.valid?(value) and String.valid?(URI.decode(value))
  end

  defp recon_probe?(conn) do
    path = URI.decode(conn.request_path)
    query = URI.decode(conn.query_string)

    String.contains?(conn.request_path, ["\0", "%00", "../", "..%2f", "..%2F"]) or
      String.contains?(path, ["\0", "../"]) or
      Regex.match?(@recon_regex, path) or
      Regex.match?(@sqli_probe_regex, path) or
      Regex.match?(@sqli_probe_regex, query)
  end

  defp exempt_path?(path)
       when path in ["/healthz", "/status", "/api/v1/techtree/stripe/webhook"],
       do: true

  defp exempt_path?(_), do: false

  defp ban_remaining(key, now) do
    case :ets.lookup(@table, {:ban, key}) do
      [{_, until}] when until > now -> until - now
      _ -> 0
    end
  end

  defp add_strike(kind, key, now) do
    bucket = Integer.floor_div(now, @window_seconds)
    expires_at = now + @window_seconds * 2

    :ets.update_counter(
      @table,
      {kind, key, bucket},
      {2, 1},
      {{kind, key, bucket}, 0, expires_at}
    )
  end

  defp ban(key, now) do
    :ets.insert(@table, {{:ban, key}, now + @ban_seconds})
    :ok
  end

  defp reject_429(conn, retry_after) do
    conn
    |> put_resp_content_type("application/json")
    |> put_resp_header("retry-after", Integer.to_string(retry_after))
    |> put_resp_header("cache-control", "no-store")
    |> send_resp(
      429,
      Jason.encode!(%{
        error: "rate_limited",
        message: "Too many invalid requests. Please retry later.",
        retry_after_seconds: retry_after
      })
    )
    |> halt()
  end

  defp reject_malformed_utf8(conn) do
    status = if String.starts_with?(conn.request_path, "/api/"), do: 401, else: 404

    conn
    |> put_resp_content_type("application/json")
    |> put_resp_header("cache-control", "no-store")
    |> send_resp(
      status,
      Jason.encode!(%{
        error: "malformed_utf8",
        message: "Malformed UTF-8 in request path, query, or SIWA headers."
      })
    )
    |> halt()
  end

  defp reject_404(conn) do
    conn
    |> put_resp_content_type("text/plain")
    |> put_resp_header("cache-control", "no-store")
    |> send_resp(404, "Not found")
    |> halt()
  end

  defp emit_blocked(reason) do
    :telemetry.execute([:regents, :scanner_tarpit, :blocked], %{count: 1}, %{reason: reason})
  end

  defp client_key(conn) do
    address = if @behind_fly_proxy, do: fly_client_ip(conn), else: conn.remote_ip
    raw = address |> normalized() |> :inet.ntoa() |> to_string()
    :crypto.hash(:sha256, raw) |> binary_part(0, 16)
  end

  defp fly_client_ip(conn) do
    with [value] <- get_req_header(conn, "fly-client-ip"),
         {:ok, address} <- value |> :binary.bin_to_list() |> :inet.parse_strict_address() do
      address
    else
      _ -> conn.remote_ip
    end
  end

  defp normalized({_, _, _, _} = ipv4), do: ipv4

  defp normalized({0, 0, 0, 0, 0, embedding, high, low}) when embedding in [0, 0xFFFF] do
    <<a, b, c, d>> = <<high::16, low::16>>
    {a, b, c, d}
  end

  defp normalized({a, b, c, d, _, _, _, _}), do: {a, b, c, d, 0, 0, 0, 0}
end
