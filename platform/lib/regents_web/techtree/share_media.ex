defmodule RegentsWeb.Techtree.ShareMedia do
  @moduledoc """
  Bounded in-memory cache and concurrency-1 single-flight render queue for
  Techtree's shareable media (`Poster` 1200×630 PNG, `Film` 1080×1350 H.264 MP4,
  and `Film` 480×600 animated GIF).

  Two callers asking for the same output share one render pass that produces
  both the MP4 and the GIF together, then caches both in ETS (LRU bounded at
  48 MB, 24h TTL).

  - `:sync` mode (used by social preview crawlers and direct download links)
    waits for the single-flight render and returns `{:ok, bytes}` directly.
  - `:async` mode (used by the interactive Share dialog) returns `{:ok, bytes}`
    immediately when cached or `{:waiting, ahead}` while queued so the modal
    never blocks a LiveView socket.
  """

  use GenServer
  require Logger

  alias RegentsWeb.Techtree.ShareCard.{Film, Poster}

  @table __MODULE__.Cache
  @rate_table __MODULE__.RateLimit
  @max_bytes 48 * 1024 * 1024
  @ttl_ms 24 * 3600 * 1000
  @sync_timeout_ms 45_000
  @max_queue_depth 4
  @rate_window_s 300
  @max_uncached_per_ip 4
  @max_rate_entries 4_096

  @type media_kind :: :mp4 | :gif

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc "Returns cached 1200×630 PNG poster bytes for `story`, drawing once on cache miss."
  @spec poster(map()) :: {:ok, binary()} | {:error, term()}
  def poster(%{cache_key: key} = story) do
    case lookup({:poster, key}) do
      {:ok, png} ->
        {:ok, png}

      :miss ->
        png = Poster.png(story)
        store({:poster, key}, png)
        {:ok, png}
    end
  rescue
    error ->
      Logger.warning("techtree share poster failed for #{key}: #{Exception.message(error)}")
      {:error, :render_failed}
  end

  @doc """
  Fetches cached or freshly rendered `:mp4` or `:gif` bytes for `story`.

  Options:
  - `mode: :sync` (default) — waits for the single-flight render if not cached.
  - `mode: :async` — returns `{:waiting, ahead}` immediately if not cached.
  """
  @spec fetch(map(), media_kind(), keyword()) ::
          {:ok, binary()} | {:waiting, non_neg_integer()} | {:error, term()}
  def fetch(%{cache_key: key} = story, kind, opts \\ []) when kind in [:mp4, :gif] do
    case lookup({kind, key}) do
      {:ok, bytes} -> {:ok, bytes}
      :miss -> fetch_miss(story, kind, opts)
    end
  catch
    :exit, {:timeout, _} -> {:error, :render_timeout}
  end

  defp fetch_miss(story, kind, opts) do
    with :ok <- check_crawler_policy(opts) do
      client_key = Keyword.get(opts, :client_key)

      case Keyword.get(opts, :mode, :sync) do
        :async -> GenServer.call(__MODULE__, {:enqueue_async, story, kind, client_key}, 15_000)
        :sync -> GenServer.call(__MODULE__, {:await, story, kind, client_key}, @sync_timeout_ms)
      end
    end
  end

  @doc "Clears cached entries and per-IP render counters (intended for tests)."
  @spec clear() :: :ok
  def clear do
    for table <- [@table, @rate_table] do
      if :ets.whereis(table) != :undefined do
        :ets.delete_all_objects(table)
      end
    end

    :ok
  end

  # --- GenServer callbacks ----------------------------------------------------

  @impl true
  def init(_opts) do
    configure_vips()

    for table <- [@table, @rate_table] do
      if :ets.whereis(table) == :undefined do
        :ets.new(table, [:named_table, :public, :set, read_concurrency: true])
      end
    end

    {:ok,
     %{
       active: nil,
       queue: :queue.new(),
       queued_keys: MapSet.new(),
       waiters: %{},
       last_pruned_bucket: nil
     }}
  end

  @impl true
  def handle_call({:enqueue_async, %{cache_key: key} = story, kind, client_key}, _from, state) do
    case lookup({kind, key}) do
      {:ok, bytes} ->
        {:reply, {:ok, bytes}, state}

      :miss ->
        case ensure_scheduled(state, story, client_key) do
          {:ok, next_state, ahead} -> {:reply, {:waiting, ahead}, next_state}
          {:error, reason, next_state} -> {:reply, {:error, reason}, next_state}
        end
    end
  end

  @impl true
  def handle_call({:await, %{cache_key: key} = story, kind, client_key}, from, state) do
    case lookup({kind, key}) do
      {:ok, bytes} ->
        {:reply, {:ok, bytes}, state}

      :miss ->
        case ensure_scheduled(state, story, client_key) do
          {:ok, next_state, _ahead} ->
            waiters = Map.update(next_state.waiters, key, [{from, kind}], &[{from, kind} | &1])
            {:noreply, %{next_state | waiters: waiters}}

          {:error, reason, next_state} ->
            {:reply, {:error, reason}, next_state}
        end
    end
  end

  @impl true
  def handle_info({:render_done, key, result}, %{active: %{key: key, ref: ref}} = state) do
    Process.demonitor(ref, [:flush])
    reply_waiters(state.waiters, key, result)

    next_state =
      %{state | active: nil, waiters: Map.delete(state.waiters, key)}
      |> maybe_start_next()

    {:noreply, next_state}
  end

  @impl true
  def handle_info({:DOWN, ref, :process, _pid, reason}, %{active: %{key: key, ref: ref}} = state) do
    Logger.error("techtree share render crashed for #{key}: #{inspect(reason)}")
    reply_waiters(state.waiters, key, {:error, :render_failed})

    next_state =
      %{state | active: nil, waiters: Map.delete(state.waiters, key)}
      |> maybe_start_next()

    {:noreply, next_state}
  end

  def handle_info(_msg, state), do: {:noreply, state}

  # --- Queue & cache internals ------------------------------------------------

  defp ensure_scheduled(%{active: %{key: key}} = state, %{cache_key: key}, _client_key),
    do: {:ok, state, 0}

  defp ensure_scheduled(state, %{cache_key: key} = story, client_key) do
    cond do
      MapSet.member?(state.queued_keys, key) ->
        ahead = queue_position(state.queue, key) + if(state.active, do: 1, else: 0)
        {:ok, state, ahead}

      :queue.len(state.queue) >= @max_queue_depth ->
        {:error, :busy, state}

      true ->
        case check_client_rate(state, client_key) do
          {:ok, state} ->
            ahead = :queue.len(state.queue) + if(state.active, do: 1, else: 0)

            state = %{
              state
              | queue: :queue.in({key, story}, state.queue),
                queued_keys: MapSet.put(state.queued_keys, key)
            }

            {:ok, maybe_start_next(state), ahead}

          {:error, :rate_limited, state} ->
            {:error, :rate_limited, state}
        end
    end
  end

  defp maybe_start_next(%{active: nil} = state) do
    case :queue.out(state.queue) do
      {{:value, {key, story}}, rest} ->
        parent = self()

        {pid, ref} =
          Process.spawn(
            fn ->
              result = run_render(story)
              send(parent, {:render_done, key, result})
            end,
            [:monitor]
          )

        %{
          state
          | active: %{key: key, pid: pid, ref: ref},
            queue: rest,
            queued_keys: MapSet.delete(state.queued_keys, key)
        }

      {:empty, _} ->
        state
    end
  end

  defp maybe_start_next(state), do: state

  defp run_render(%{cache_key: key} = story) do
    renderer = Application.get_env(:regents, :share_media_renderer, Film)

    case renderer.render_both(story) do
      {:ok, %{mp4: mp4, gif: gif, metrics: metrics}} ->
        store({:mp4, key}, mp4)
        store({:gif, key}, gif)

        :telemetry.execute(
          [:techtree, :share_media, :rendered],
          metrics,
          %{kind: story.kind}
        )

        {:ok, %{mp4: mp4, gif: gif}}

      {:error, reason} ->
        Logger.warning("techtree share render error for #{key}: #{inspect(reason)}")
        {:error, reason}
    end
  end

  defp reply_waiters(waiters_map, key, {:ok, %{mp4: mp4, gif: gif}}) do
    waiters_map
    |> Map.get(key, [])
    |> Enum.each(fn
      {from, :mp4} -> GenServer.reply(from, {:ok, mp4})
      {from, :gif} -> GenServer.reply(from, {:ok, gif})
    end)
  end

  defp reply_waiters(waiters_map, key, {:error, reason}) do
    waiters_map
    |> Map.get(key, [])
    |> Enum.each(fn {from, _kind} -> GenServer.reply(from, {:error, reason}) end)
  end

  defp queue_position(queue, target_key) do
    queue
    |> :queue.to_list()
    |> Enum.find_index(fn {k, _story} -> k == target_key end)
    |> Kernel.||(0)
  end

  defp configure_vips do
    # Bound libvips operation cache and native worker concurrency so on-demand
    # share renders never starve /healthz or accumulate hundreds of MB of C heap.
    Vix.Vips.cache_set_max(20)
    Vix.Vips.cache_set_max_mem(24 * 1024 * 1024)
    Vix.Vips.concurrency_set(1)
    :ok
  end

  defp check_crawler_policy(opts) do
    if Keyword.get(opts, :crawler?, false), do: {:error, :crawler_disallowed}, else: :ok
  end

  defp check_client_rate(state, client_key) when is_binary(client_key) do
    if :ets.whereis(@rate_table) == :undefined do
      {:ok, state}
    else
      now = System.monotonic_time(:second)
      bucket = Integer.floor_div(now, @rate_window_s)

      state =
        if state.last_pruned_bucket != bucket do
          prune_expired_rates(bucket - 1)
          %{state | last_pruned_bucket: bucket}
        else
          state
        end

      key = {client_key, bucket}

      if :ets.lookup(@rate_table, key) == [] and
           :ets.info(@rate_table, :size) >= @max_rate_entries do
        {:error, :rate_limited, state}
      else
        count = :ets.update_counter(@rate_table, key, {2, 1}, {key, 0})
        if count > @max_uncached_per_ip, do: {:error, :rate_limited, state}, else: {:ok, state}
      end
    end
  end

  defp check_client_rate(state, _client_key), do: {:ok, state}

  defp prune_expired_rates(cutoff_bucket) do
    :ets.select_delete(@rate_table, [
      {{{:_, :"$1"}, :_}, [{:"=<", :"$1", cutoff_bucket}], [true]}
    ])
  end

  defp lookup(cache_key) do
    if :ets.whereis(@table) == :undefined do
      :miss
    else
      now = System.monotonic_time(:millisecond)

      case :ets.lookup(@table, cache_key) do
        [{^cache_key, bytes, stored_at, _touched_at, _size}] when now - stored_at < @ttl_ms ->
          :ets.update_element(@table, cache_key, {4, now})
          {:ok, bytes}

        [{^cache_key, _bytes, _stored_at, _touched_at, _size}] ->
          :ets.delete(@table, cache_key)
          :miss

        [] ->
          :miss
      end
    end
  end

  defp store(cache_key, bytes) do
    if :ets.whereis(@table) != :undefined do
      now = System.monotonic_time(:millisecond)
      :ets.insert(@table, {cache_key, bytes, now, now, byte_size(bytes)})
      evict_if_over_budget()
    end

    :ok
  end

  defp evict_if_over_budget do
    entries =
      :ets.tab2list(@table)
      |> Enum.map(fn {key, _bytes, _stored, touched, size} -> {key, touched, size} end)

    total = Enum.reduce(entries, 0, fn {_k, _t, size}, acc -> acc + size end)

    if total > @max_bytes do
      entries
      |> Enum.sort_by(&elem(&1, 1))
      |> Enum.reduce_while(total, &evict_entry/2)
    end
  end

  defp evict_entry({key, _touched, size}, remaining) do
    if remaining <= div(@max_bytes * 3, 4) do
      {:halt, remaining}
    else
      :ets.delete(@table, key)
      {:cont, remaining - size}
    end
  end
end
