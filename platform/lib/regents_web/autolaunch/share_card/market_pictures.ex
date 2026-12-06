defmodule RegentsWeb.Autolaunch.ShareCard.MarketPictures do
  @moduledoc """
  Coordinates singleflight drawing of covered-call market and Isolated Exposure
  to After-hours Stocks share pictures (`RegentsWeb.Autolaunch.ShareCard.market_png/3`).

  Cache hits return lock-free straight from `RegentsWeb.Autolaunch.ShareCard.Cache`
  without touching the GenServer mailbox. Cache misses coalesce per `{key, version}`
  and execute `draw.()` asynchronously under `Regents.Autolaunch.TaskSupervisor`,
  replying to all waiting callers via `GenServer.reply/2`. Failures are cached for
  30 seconds in a bounded, self-pruning map so transient errors neither stampede
  nor leak memory.
  """

  use GenServer

  require Logger

  alias RegentsWeb.Autolaunch.ShareCard.Cache

  @failed_ms 30_000
  @wait_ms 60_000
  @max_failed_entries 500
  @tasks Regents.Autolaunch.TaskSupervisor

  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []) do
    name = Keyword.get(opts, :name, __MODULE__)
    GenServer.start_link(__MODULE__, opts, name: name)
  end

  @doc "The picture for `key` at `version`, kept or drawn by `draw`, as `Cache.fetch/3` answers."
  @spec fetch(term(), String.t(), (-> {:ok, binary()} | {:error, term()})) ::
          {:ok, binary()} | {:error, term()}
  def fetch(key, version, draw), do: fetch(__MODULE__, key, version, draw)

  @doc false
  @spec fetch(GenServer.server(), term(), String.t(), (-> {:ok, binary()} | {:error, term()})) ::
          {:ok, binary()} | {:error, term()}
  def fetch(server, key, version, draw) do
    case cache_get(Cache, key, version) do
      {:ok, _png} = hit when server == __MODULE__ ->
        hit

      _miss_or_custom_server ->
        GenServer.call(server, {:fetch, key, version, draw}, @wait_ms)
    end
  end

  @impl true
  def init(opts) do
    {:ok,
     %{
       cache: Keyword.get(opts, :cache, Cache),
       failed_ms: Keyword.get(opts, :failed_ms, @failed_ms),
       max_failed: Keyword.get(opts, :max_failed, @max_failed_entries),
       task_supervisor: Keyword.get(opts, :task_supervisor, @tasks),
       failed: %{},
       in_flight: %{},
       refs: %{},
       prune_timer: nil
     }}
  end

  @impl true
  def handle_call({:fetch, key, version, draw}, from, state) do
    now = System.monotonic_time(:millisecond)
    state = %{state | failed: prune_failed(state.failed, now)}

    case cache_get(state.cache, key, version) do
      {:ok, _png} = hit ->
        {:reply, hit, state}

      :miss ->
        dispatch_miss(state, key, version, draw, from, now)
    end
  end

  defp dispatch_miss(%{failed: failed} = state, key, version, draw, from, now) do
    case failed do
      %{^key => {^version, error, until}} when until > now ->
        {:reply, error, state}

      _not_failed_lately ->
        {:noreply, join_or_start_flight(state, {key, version}, draw, from)}
    end
  end

  defp join_or_start_flight(state, flight, draw, from) do
    case state.in_flight do
      %{^flight => {ref, waiters}} ->
        %{state | in_flight: Map.put(state.in_flight, flight, {ref, [from | waiters]})}

      _not_running ->
        ref = run_async(state.task_supervisor, draw)

        %{
          state
          | in_flight: Map.put(state.in_flight, flight, {ref, [from]}),
            refs: Map.put(state.refs, ref, flight)
        }
    end
  end

  @impl true
  def handle_info({ref, result}, %{refs: refs} = state) when is_map_key(refs, ref) do
    Process.demonitor(ref, [:flush])
    {:noreply, complete_flight(state, ref, result)}
  end

  def handle_info({:DOWN, ref, :process, _pid, reason}, %{refs: refs} = state)
      when is_map_key(refs, ref) do
    if reason != :normal do
      Logger.warning("share card draw crashed: #{inspect(reason)}")
    end

    {:noreply, complete_flight(state, ref, {:error, :draw_failed})}
  end

  def handle_info(:prune_failed, state) do
    now = System.monotonic_time(:millisecond)
    failed = prune_failed(state.failed, now)
    state = %{state | failed: failed, prune_timer: nil}
    {:noreply, maybe_schedule_prune(state)}
  end

  def handle_info(_other, state), do: {:noreply, state}

  defp complete_flight(state, ref, result) do
    {flight, refs} = Map.pop!(state.refs, ref)
    {{^ref, waiters}, in_flight} = Map.pop!(state.in_flight, flight)
    {key, version} = flight
    now = System.monotonic_time(:millisecond)

    {reply, failed} =
      case result do
        {:ok, png} when is_binary(png) ->
          cache_put(state.cache, key, version, png)
          {{:ok, png}, state.failed |> prune_failed(now) |> Map.delete(key)}

        error ->
          updated =
            state.failed
            |> prune_failed(now)
            |> Map.put(key, {version, error, now + state.failed_ms})
            |> cap_failed(state.max_failed)

          {error, updated}
      end

    Enum.each(waiters, &GenServer.reply(&1, reply))

    %{state | refs: refs, in_flight: in_flight, failed: failed}
    |> maybe_schedule_prune()
  end

  defp cache_get(cache, key, version) do
    cache.get(key, version)
  rescue
    ArgumentError -> :miss
  end

  defp cache_put(cache, key, version, png) do
    cache.put(key, version, png)
  rescue
    ArgumentError -> :ok
  end

  defp prune_failed(failed, now) do
    Map.reject(failed, fn {_key, {_version, _error, until}} -> until <= now end)
  end

  defp cap_failed(failed, max_entries) when map_size(failed) <= max_entries, do: failed

  defp cap_failed(failed, max_entries) do
    failed
    |> Enum.sort_by(fn {_key, {_version, _error, until}} -> until end, :desc)
    |> Enum.take(max_entries)
    |> Map.new()
  end

  defp maybe_schedule_prune(%{prune_timer: nil, failed: failed, failed_ms: failed_ms} = state)
       when map_size(failed) > 0 do
    timer = Process.send_after(self(), :prune_failed, failed_ms)
    %{state | prune_timer: timer}
  end

  defp maybe_schedule_prune(state), do: state

  defp run_async(supervisor, fun) do
    if is_atom(supervisor) and Process.whereis(supervisor) != nil do
      Task.Supervisor.async_nolink(supervisor, fun).ref
    else
      parent = self()

      {pid, monitor_ref} =
        spawn_monitor(fn ->
          receive do
            {:go, ref} -> send(parent, {ref, fun.()})
          end
        end)

      send(pid, {:go, monitor_ref})
      monitor_ref
    end
  end
end
