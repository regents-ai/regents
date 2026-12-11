defmodule RegentsWeb.PageMissLog do
  @moduledoc """
  Tracks HTTP page misses (`400`, `404`, `410`, and `5xx` responses on non-API
  routes) by sanitized `{status, source, destination}` so broken internal links
  and common 404 sources/destinations can be investigated without firing alerts
  on every hit.

  - High-signal misses — any same-origin broken link (`Referer` on this host) or
    any `400`/`5xx` on a matched route — emit one `Logger.warning` line
    (`page_miss status=... route=... source=... destination=...`). Fly Sentinel
    retains `warning` lines for 14 days without raising error alerts.
  - All misses (including external and direct 404s) increment bounded ETS
    counters (capped at 512 buckets with an overflow bucket so random
    scanner traffic cannot grow memory) and emit a single hourly
    `Logger.warning` digest (`page_miss_summary ...`) whenever misses occurred.
  - `/admin/links` (`RegentsWeb.AdminLinksLive`) reads `snapshot/0` live.
  """

  use GenServer

  require Logger

  import Plug.Conn, only: [get_req_header: 2]

  @table :regents_page_miss_log
  @max_buckets 512
  @max_path_len 120
  @max_host_len 80
  @flush_interval_ms :timer.hours(1)
  @top_n 10
  @safe_path ~r/[^A-Za-z0-9_.\/~-]/
  @safe_host ~r/[^A-Za-z0-9.-]/
  @tracked_statuses [400, 404, 410]

  @type source_kind :: :internal | :external | :direct

  def start_link(opts \\ []) do
    name = Keyword.get(opts, :name, __MODULE__)
    GenServer.start_link(__MODULE__, opts, name: name)
  end

  @doc "Whether `status` is tracked as a page miss."
  @spec tracked_status?(integer() | nil) :: boolean()
  def tracked_status?(status) when is_integer(status),
    do: status in @tracked_statuses or status >= 500

  def tracked_status?(_other), do: false

  @doc """
  Records a missed non-API page response into the bounded ETS rollup and logs a
  sanitized warning (no alert) when the miss came from a same-origin link or hit
  a matched route with `400`/`5xx`.
  """
  @spec record(Plug.Conn.t(), String.t()) :: :ok
  def record(%Plug.Conn{status: status} = conn, route) do
    if tracked_status?(status) do
      destination = sanitize_path(conn.request_path)
      {source_kind, source} = extract_source(conn)
      now = System.system_time(:second)

      increment_bucket({status, source_kind, source, destination}, now)

      if high_signal?(status, route, source_kind) do
        Logger.warning(
          "page_miss status=#{status} route=#{sanitize_path(route)} source=#{source} destination=#{destination}"
        )
      end
    end

    :ok
  end

  @doc """
  Returns the current rolling window breakdown of page misses: total count,
  same-origin broken link pairs, top destinations, and top referring sources.
  """
  @spec snapshot(atom()) :: map()
  def snapshot(table \\ @table) do
    if :ets.whereis(table) == :undefined do
      empty_snapshot()
    else
      rows = :ets.tab2list(table)

      started_at =
        case :ets.lookup(table, :__started_at__) do
          [{:__started_at__, ts}] -> ts
          _ -> nil
        end

      entries =
        for {{status, source_kind, source, destination}, count, last_seen} <- rows do
          %{
            status: status,
            source_kind: source_kind,
            source: source,
            destination: destination,
            count: count,
            last_seen: last_seen
          }
        end

      total = Enum.reduce(entries, 0, &(&1.count + &2))

      internal_pairs =
        entries
        |> Enum.filter(&(&1.source_kind == :internal))
        |> Enum.sort_by(&{-&1.count, -&1.last_seen, &1.destination})

      top_destinations =
        entries
        |> Enum.group_by(&{&1.destination, &1.status})
        |> Enum.map(fn {{dest, status}, group} ->
          %{
            destination: dest,
            status: status,
            count: Enum.reduce(group, 0, &(&1.count + &2)),
            internal_count:
              group
              |> Enum.filter(&(&1.source_kind == :internal))
              |> Enum.reduce(0, &(&1.count + &2)),
            last_seen: group |> Enum.map(& &1.last_seen) |> Enum.max(),
            sources:
              group
              |> Enum.sort_by(&(-&1.count))
              |> Enum.map(& &1.source)
              |> Enum.uniq()
              |> Enum.take(3)
          }
        end)
        |> Enum.sort_by(&{-&1.internal_count, -&1.count, &1.destination})

      top_sources =
        entries
        |> Enum.group_by(&{&1.source_kind, &1.source})
        |> Enum.map(fn {{kind, source}, group} ->
          %{
            source_kind: kind,
            source: source,
            count: Enum.reduce(group, 0, &(&1.count + &2)),
            destinations:
              group
              |> Enum.sort_by(&(-&1.count))
              |> Enum.map(& &1.destination)
              |> Enum.uniq()
              |> Enum.take(3)
          }
        end)
        |> Enum.sort_by(&{source_rank(&1.source_kind), -&1.count, &1.source})

      %{
        started_at: started_at,
        total: total,
        internal_total: Enum.reduce(internal_pairs, 0, &(&1.count + &2)),
        internal_pairs: internal_pairs,
        top_destinations: top_destinations,
        top_sources: top_sources
      }
    end
  end

  @doc "Clears rolling counters (used by `/admin/links` and tests)."
  @spec reset(atom()) :: :ok
  def reset(table \\ @table) do
    if :ets.whereis(table) != :undefined do
      :ets.delete_all_objects(table)
      :ets.insert(table, {:__started_at__, DateTime.utc_now()})
    end

    :ok
  end

  @doc "Sanitizes a URL path (no query string, safe ASCII path chars, bounded length)."
  @spec sanitize_path(term()) :: String.t()
  def sanitize_path(path) when is_binary(path) do
    path
    |> String.split("?", parts: 2)
    |> List.first("")
    |> String.split("#", parts: 2)
    |> List.first("")
    |> String.replace(@safe_path, "_")
    |> String.slice(0, @max_path_len)
    |> case do
      "" -> "/"
      clean -> clean
    end
  end

  def sanitize_path(_other), do: "/"

  @doc "Extracts sanitized `{source_kind, source}` from a request's `Referer` header."
  @spec extract_source(Plug.Conn.t()) :: {source_kind(), String.t()}
  def extract_source(%Plug.Conn{} = conn) do
    with [referer | _] <- get_req_header(conn, "referer"),
         %URI{host: host, path: path} when is_binary(host) and host != "" <- URI.parse(referer) do
      clean_host = host |> String.downcase() |> String.replace(@safe_host, "")

      if clean_host == String.downcase(to_string(conn.host)) do
        {:internal, sanitize_path(path || "/")}
      else
        {:external, "external:" <> String.slice(clean_host, 0, @max_host_len)}
      end
    else
      _missing -> {:direct, "direct"}
    end
  end

  @doc false
  def format_summary(%{total: 0}), do: nil

  def format_summary(snap) do
    dests =
      snap.top_destinations
      |> Enum.take(@top_n)
      |> Enum.map_join(", ", &"#{&1.destination}(#{&1.status})x#{&1.count}")

    sources =
      snap.top_sources
      |> Enum.take(@top_n)
      |> Enum.map_join(", ", &"#{&1.source}x#{&1.count}")

    internal =
      snap.internal_pairs
      |> Enum.take(@top_n)
      |> Enum.map_join(", ", &"#{&1.source}->#{&1.destination}(#{&1.status})x#{&1.count}")

    base =
      "page_miss_summary total=#{snap.total} internal=#{snap.internal_total} top_destinations=[#{dests}] top_sources=[#{sources}]"

    if internal == "", do: base, else: base <> " internal_links=[#{internal}]"
  end

  # GenServer

  @impl true
  def init(opts) do
    table = Keyword.get(opts, :table, @table)
    interval = Keyword.get(opts, :flush_interval_ms, @flush_interval_ms)

    :ets.new(table, [:named_table, :public, :set, write_concurrency: true])
    :ets.insert(table, {:__started_at__, DateTime.utc_now()})

    if is_integer(interval) and interval > 0 do
      Process.send_after(self(), :flush_summary, interval)
    end

    {:ok, %{table: table, interval: interval}}
  end

  @impl true
  def handle_info(:flush_summary, %{table: table, interval: interval} = state) do
    snap = snapshot(table)

    if summary = format_summary(snap) do
      Logger.warning(summary)
    end

    if is_integer(interval) and interval > 0 do
      Process.send_after(self(), :flush_summary, interval)
    end

    {:noreply, state}
  end

  defp high_signal?(_status, _route, :internal), do: true
  defp high_signal?(400, route, _kind) when route != "unmatched", do: true
  defp high_signal?(status, route, _kind) when status >= 500 and route != "unmatched", do: true
  defp high_signal?(_status, _route, _kind), do: false

  defp increment_bucket(key, now, table \\ @table) do
    if :ets.whereis(table) != :undefined do
      target_key =
        if :ets.member(table, key) or :ets.info(table, :size) < @max_buckets do
          key
        else
          {status, source_kind, _source, _dest} = key
          {status, source_kind, "(other)", "(other)"}
        end

      :ets.update_counter(table, target_key, [{2, 1}, {3, 0, now, now}], {target_key, 0, now})
      :ets.update_element(table, target_key, {3, now})
    end

    :ok
  rescue
    ArgumentError -> :ok
  end

  defp source_rank(:internal), do: 0
  defp source_rank(:external), do: 1
  defp source_rank(:direct), do: 2

  defp empty_snapshot do
    %{
      started_at: nil,
      total: 0,
      internal_total: 0,
      internal_pairs: [],
      top_destinations: [],
      top_sources: []
    }
  end
end
