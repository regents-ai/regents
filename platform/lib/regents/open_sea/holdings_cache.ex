defmodule Regents.OpenSea.HoldingsCache do
  @moduledoc false
  use GenServer

  @table :regents_opensea_holdings_cache
  @task_supervisor Regents.TaskSupervisor
  @call_timeout 17_000
  @default_ttl_ms 15_000
  @default_live_lookups_per_minute 60
  @lookup_window_ms 60_000
  @max_entries 512

  def start_link(_options), do: GenServer.start_link(__MODULE__, %{}, name: __MODULE__)

  def fetch(address, loader) when is_binary(address) and is_function(loader, 0) do
    case cached(address, now()) do
      {:hit, result} -> result
      :miss -> GenServer.call(__MODULE__, {:fetch, address, loader}, @call_timeout)
    end
  end

  def invalidate(address) when is_binary(address),
    do: GenServer.call(__MODULE__, {:invalidate, address})

  @impl true
  def init(_) do
    :ets.new(@table, [:named_table, :protected, :set, read_concurrency: true])
    {:ok, empty()}
  end

  @impl true
  # An address may be invalidated once per cache window. A page that just watched
  # a redemption confirm gets the fresh read it needs, while a page repeating the
  # same request only ever gets the one read the window already allowed.
  def handle_call({:invalidate, address}, _from, state) do
    now = now()
    cooldowns = prune(state.cooldowns, now)

    if Map.has_key?(cooldowns, address),
      do: {:reply, :ok, %{state | cooldowns: cooldowns}},
      else: {:reply, :ok, forget(state, address, cooldowns, now)}
  end

  def handle_call({:fetch, address, loader}, from, state) do
    now = now()
    cache = prune_cache(state.cache, now)

    case cache[address] do
      {expires_at, result} when expires_at > now ->
        {:reply, result, %{state | cache: cache}}

      _ ->
        join_or_start(address, loader, from, now, %{state | cache: cache})
    end
  end

  @impl true
  def handle_info({ref, result}, state) when is_reference(ref) do
    case find_in_flight(state.in_flight, ref) do
      {address, %{monitor: monitor, waiters: waiters, stale: stale}} ->
        Process.demonitor(monitor, [:flush])
        Enum.each(waiters, &GenServer.reply(&1, result))

        cache =
          case {stale, result} do
            {false, {:ok, _holdings}} -> cache_result(state.cache, address, result)
            _ -> state.cache
          end

        {:noreply, %{state | cache: cache, in_flight: Map.delete(state.in_flight, address)}}

      nil ->
        {:noreply, state}
    end
  end

  # A loader can die without answering: it is forgotten and its waiters are told
  # the lookup is unavailable, so a dead read never leaves the address looking
  # busy to every page that asks next.
  def handle_info({:DOWN, monitor, :process, _pid, _reason}, state) do
    case Enum.find(state.in_flight, fn {_address, lookup} -> lookup.monitor == monitor end) do
      {address, %{waiters: waiters}} ->
        Enum.each(waiters, &GenServer.reply(&1, {:error, :unavailable}))
        {:noreply, %{state | in_flight: Map.delete(state.in_flight, address)}}

      nil ->
        {:noreply, state}
    end
  end

  defp empty, do: %{cache: %{}, in_flight: %{}, cooldowns: %{}, starts: []}

  defp cached(address, now) do
    case :ets.whereis(@table) do
      :undefined ->
        :miss

      tid ->
        case :ets.lookup(tid, address) do
          [{^address, expires_at, result}] when expires_at > now -> {:hit, result}
          _miss_or_expired -> :miss
        end
    end
  end

  defp find_in_flight(in_flight, ref) do
    Enum.find(in_flight, fn {_address, lookup} -> lookup.ref == ref end)
  end

  defp safely_load(loader) do
    loader.()
  rescue
    _ -> {:error, :unavailable}
  catch
    _, _ -> {:error, :unavailable}
  end

  # Waiting on one address costs nothing beyond the read already running, so a
  # joiner is always welcome, except on a read that started before the address
  # was invalidated: that answer is exactly the one the invalidation said not to
  # trust, so the page is told the lookup is unavailable instead of being handed
  # a collection that predates its own redemption. Only a new read spends the
  # server's minute of live lookups; past that minute the page is told the lookup
  # is unavailable rather than left queued behind reads it cannot see.
  defp join_or_start(address, loader, from, now, state) do
    case state.in_flight[address] do
      %{stale: true} ->
        {:reply, {:error, :unavailable}, state}

      %{waiters: waiters} = lookup ->
        in_flight = Map.put(state.in_flight, address, %{lookup | waiters: [from | waiters]})
        {:noreply, %{state | in_flight: in_flight}}

      nil ->
        starts = Enum.filter(state.starts, &(&1 > now - @lookup_window_ms))

        if length(starts) >= live_lookups_per_minute() do
          {:reply, {:error, :unavailable}, %{state | starts: starts}}
        else
          {:noreply,
           %{
             state
             | in_flight: start_load(state.in_flight, address, loader, from),
               starts: [now | starts]
           }}
        end
    end
  end

  defp start_load(in_flight, address, loader, from) do
    {ref, monitor} =
      case Regents.Runtime.whereis(@task_supervisor) do
        pid when is_pid(pid) ->
          task = Task.Supervisor.async_nolink(pid, fn -> safely_load(loader) end)
          {task.ref, task.ref}

        nil ->
          server = self()
          ref = make_ref()
          {_pid, monitor} = spawn_monitor(fn -> send(server, {ref, safely_load(loader)}) end)
          {ref, monitor}
      end

    Map.put(in_flight, address, %{ref: ref, monitor: monitor, waiters: [from], stale: false})
  end

  # A read that is still running answered from before the invalidation, so its
  # result is no longer worth remembering: it is neither cached nor handed to a
  # page that asks again while it runs.
  defp forget(state, address, cooldowns, now) do
    :ets.delete(@table, address)

    %{
      state
      | cache: Map.delete(state.cache, address),
        in_flight: mark_stale(state.in_flight, address),
        cooldowns: remember(cooldowns, address, {now + ttl(), :invalidated})
    }
  end

  defp mark_stale(in_flight, address) do
    case in_flight[address] do
      nil -> in_flight
      lookup -> Map.put(in_flight, address, %{lookup | stale: true})
    end
  end

  defp cache_result(cache, address, result) do
    expires_at = now() + ttl()
    next = remember(cache, address, {expires_at, result})
    sync_ets(cache, next, address, expires_at, result)
    next
  end

  defp sync_ets(prev, next, address, expires_at, result) do
    :ets.insert(@table, {address, expires_at, result})

    for dropped <- Map.keys(prev), not Map.has_key?(next, dropped) do
      :ets.delete(@table, dropped)
    end
  end

  defp remember(entries, address, entry) do
    entries = Map.put(entries, address, entry)

    if map_size(entries) <= @max_entries,
      do: entries,
      else:
        entries
        |> Enum.sort_by(fn {_address, {expires_at, _value}} -> expires_at end, :desc)
        |> Enum.take(@max_entries)
        |> Map.new()
  end

  defp prune_cache(entries, now) do
    Enum.reduce(entries, %{}, fn {address, {expires_at, _value} = entry}, acc ->
      if expires_at <= now do
        :ets.delete(@table, address)
        acc
      else
        Map.put(acc, address, entry)
      end
    end)
  end

  defp prune(entries, now) do
    Map.reject(entries, fn {_address, {expires_at, _value}} -> expires_at <= now end)
  end

  defp ttl,
    do:
      max(
        Application.get_env(:regents, :opensea_holdings_cache_ttl_ms, @default_ttl_ms),
        0
      )

  defp live_lookups_per_minute,
    do:
      max(
        Application.get_env(
          :regents,
          :opensea_live_lookups_per_minute,
          @default_live_lookups_per_minute
        ),
        0
      )

  defp now, do: System.monotonic_time(:millisecond)
end
