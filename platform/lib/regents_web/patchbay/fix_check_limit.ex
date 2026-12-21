defmodule RegentsWeb.Patchbay.FixCheckLimit do
  @moduledoc """
  Counts, for each connection, the different addresses the post form was
  pointed at where Patchbay found no WebMCP tools in the last hour. The one
  that makes it more than three starts a wait of a full hour from that
  moment, during which the connection is not checked for. Every check a
  connection asks for is also counted, so the check is never a way to have
  Patchbay fetch pages in bulk.

  It lives in this node's memory, which is the whole of Patchbay: the site
  runs on one machine. Rows carry the moment they lapse and are swept once
  a minute; a lapsed row is never read as a live one. Table growth is
  bounded by `max_entries/0`; when full even after sweeping lapsed rows,
  new entries shed load with `{:wait, 60}`.
  """

  use GenServer

  @table __MODULE__
  @misses_allowed 3
  @hour :timer.hours(1)
  @checks_allowed 30
  @check_window :timer.minutes(10)
  @sweep_every :timer.minutes(1)
  @max_entries 10_000
  @overload_wait_seconds 60

  def start_link(_opts), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  @doc "Maximum ETS entries permitted before sweeping expired rows and shedding load."
  @spec max_entries() :: pos_integer()
  def max_entries do
    Application.get_env(:regents, __MODULE__, [])
    |> Keyword.get(:max_entries, @max_entries)
  end

  @doc "Draws one check for the connection; `{:wait, seconds}` when it may not check now."
  @spec draw(String.t(), integer()) :: :ok | {:wait, pos_integer()}
  def draw(visitor, now \\ now()) do
    case :ets.lookup(@table, {:waiting, visitor}) do
      [{_key, until}] when until > now -> {:wait, seconds(until - now)}
      _not_waiting -> checked(visitor, now)
    end
  end

  @doc """
  Counts an address without tools against the connection, once in any hour
  however often it is asked about: how many the connection has had in the
  last hour, or `{:wait, seconds}` when that is more than three.
  """
  @spec missed(String.t(), String.t(), integer()) ::
          {:ok, non_neg_integer()} | {:wait, pos_integer()}
  def missed(visitor, site_url, now \\ now()) do
    key = {:misses, visitor}

    case :ets.lookup(@table, key) do
      [{^key, urls, _max_expires_at}] ->
        urls
        |> prune_urls(now)
        |> record_miss(key, visitor, site_url, now)

      [] ->
        if ensure_capacity(now) == :ok do
          record_miss(%{}, key, visitor, site_url, now)
        else
          {:wait, @overload_wait_seconds}
        end
    end
  end

  @doc "How many addresses without tools the connection has had in the last hour."
  @spec misses(String.t(), integer()) :: non_neg_integer()
  def misses(visitor, now \\ now()) do
    key = {:misses, visitor}

    case :ets.lookup(@table, key) do
      [{^key, urls, _max_expires_at}] ->
        live = prune_urls(urls, now)
        sync_pruned_misses(key, urls, live)
        map_size(live)

      [] ->
        0
    end
  end

  @doc "Deletes expired waiting, check-window, and per-visitor miss tuples as of `now` (ms)."
  @spec sweep(integer()) :: non_neg_integer()
  def sweep(now \\ now()) do
    :ets.select_delete(@table, [
      {{{:waiting, :_}, :"$1"}, [{:"=<", :"$1", now}], [true]},
      {{{:checks, :_, :_}, :"$1", :_}, [{:"=<", :"$1", now}], [true]},
      {{{:misses, :_}, :_, :"$1"}, [{:"=<", :"$1", now}], [true]}
    ])
  end

  @impl GenServer
  def init(nil) do
    :ets.new(@table, [
      :named_table,
      :public,
      :set,
      read_concurrency: true,
      write_concurrency: true
    ])

    schedule_sweep()
    {:ok, nil}
  end

  @impl GenServer
  def handle_info(:sweep, state) do
    sweep(now())
    schedule_sweep()
    {:noreply, state}
  end

  defp record_miss(live, key, visitor, site_url, now) do
    updated =
      if map_size(live) > @misses_allowed do
        live
      else
        Map.put_new(live, site_url, now + @hour)
      end

    :ets.insert(@table, {key, updated, max_expiry(updated)})

    case map_size(updated) do
      count when count > @misses_allowed ->
        start_wait(visitor, now)

      count ->
        {:ok, count}
    end
  end

  defp start_wait(visitor, now) do
    waiting_key = {:waiting, visitor}

    if :ets.member(@table, waiting_key) or ensure_capacity(now) == :ok do
      :ets.insert(@table, {waiting_key, now + @hour})
      {:wait, seconds(@hour)}
    else
      {:wait, @overload_wait_seconds}
    end
  end

  defp sync_pruned_misses(key, _urls, live) when map_size(live) == 0 do
    :ets.delete(@table, key)
  end

  defp sync_pruned_misses(key, urls, live) when map_size(live) < map_size(urls) do
    :ets.insert(@table, {key, live, max_expiry(live)})
  end

  defp sync_pruned_misses(_key, _urls, _live), do: :ok

  defp prune_urls(urls, now) do
    Map.filter(urls, fn {_site_url, expires_at} -> expires_at > now end)
  end

  defp max_expiry(urls) do
    urls
    |> Map.values()
    |> Enum.max()
  end

  # Checks are counted in ten-minute windows of the clock.
  defp checked(visitor, now) do
    window = div(now, @check_window)
    lapses = (window + 1) * @check_window
    key = {:checks, visitor, window}

    if :ets.member(@table, key) or ensure_capacity(now) == :ok do
      if :ets.update_counter(@table, key, {3, 1}, {key, lapses, 0}) > @checks_allowed,
        do: {:wait, seconds(lapses - now)},
        else: :ok
    else
      {:wait, @overload_wait_seconds}
    end
  end

  defp ensure_capacity(now) do
    limit = max_entries()

    cond do
      :ets.info(@table, :size) < limit -> :ok
      sweep_for_capacity(now, limit) -> :ok
      true -> :full
    end
  end

  defp sweep_for_capacity(now, limit) do
    sweep(now)
    :ets.info(@table, :size) < limit
  end

  defp schedule_sweep, do: Process.send_after(self(), :sweep, @sweep_every)

  defp now, do: System.system_time(:millisecond)

  defp seconds(milliseconds), do: RegentsWeb.Patchbay.RateLimitHeaders.seconds(milliseconds)
end
