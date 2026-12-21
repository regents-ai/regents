defmodule RegentsWeb.Autolaunch.ShareCard.Cache do
  @moduledoc false
  use GenServer

  @default_max_entries 256
  @default_max_bytes 24 * 1024 * 1024

  def start_link(opts \\ []) do
    name = Keyword.get(opts, :name, __MODULE__)
    GenServer.start_link(__MODULE__, Keyword.put(opts, :name, name), name: name)
  end

  def get(key, version), do: get(__MODULE__, key, version)

  def get(table, key, version) do
    case :ets.lookup(table, key) do
      [{^key, ^version, png}] -> {:ok, png}
      _ -> :miss
    end
  rescue
    ArgumentError -> :miss
  end

  def put(key, version, png) when is_binary(png), do: put(__MODULE__, key, version, png)

  def put(server, key, version, png) when is_binary(png) do
    if server_alive?(server) do
      GenServer.call(server, {:put, key, version, png})
    else
      :ok
    end
  end

  def stats(server \\ __MODULE__), do: GenServer.call(server, :stats)

  def fetch(key, version, draw) do
    with :miss <- get(key, version), {:ok, png} = hit <- draw.() do
      put(key, version, png)
      hit
    end
  end

  @impl true
  def init(opts) do
    name = Keyword.fetch!(opts, :name)
    table = Keyword.get(opts, :table, name)
    max_entries = Keyword.get(opts, :max_entries, @default_max_entries)
    max_bytes = Keyword.get(opts, :max_bytes, @default_max_bytes)

    :ets.new(table, [:named_table, :protected, :set, read_concurrency: true])

    {:ok,
     %{
       table: table,
       max_entries: max_entries,
       max_bytes: max_bytes,
       seq: 0,
       bytes: 0,
       entries: %{},
       order: :gb_trees.empty()
     }}
  end

  @impl true
  def handle_call(:stats, _from, state) do
    reply = %{
      entries: map_size(state.entries),
      bytes: state.bytes,
      max_entries: state.max_entries,
      max_bytes: state.max_bytes
    }

    {:reply, reply, state}
  end

  def handle_call({:put, key, version, png}, _from, state) do
    size = byte_size(png)

    if size > state.max_bytes do
      {:reply, :ok, state}
    else
      {:reply, :ok, insert_bounded(state, key, version, png, size)}
    end
  end

  defp insert_bounded(state, key, version, png, size) do
    state = remove_existing(state, key)
    seq = state.seq + 1
    :ets.insert(state.table, {key, version, png})

    %{
      state
      | seq: seq,
        bytes: state.bytes + size,
        entries: Map.put(state.entries, key, {seq, size}),
        order: :gb_trees.insert({seq, key}, true, state.order)
    }
    |> evict_to_budget()
  end

  defp remove_existing(state, key) do
    case Map.pop(state.entries, key) do
      {nil, _entries} ->
        state

      {{old_seq, old_size}, entries} ->
        %{
          state
          | bytes: state.bytes - old_size,
            entries: entries,
            order: :gb_trees.delete_any({old_seq, key}, state.order)
        }
    end
  end

  defp evict_to_budget(state) do
    over_count? = map_size(state.entries) > state.max_entries
    over_bytes? = state.bytes > state.max_bytes

    if (over_count? or over_bytes?) and not :gb_trees.is_empty(state.order) do
      {{_seq, oldest_key}, true, next_order} = :gb_trees.take_smallest(state.order)
      {{_old_seq, old_size}, next_entries} = Map.pop!(state.entries, oldest_key)
      :ets.delete(state.table, oldest_key)

      %{state | order: next_order, entries: next_entries, bytes: state.bytes - old_size}
      |> evict_to_budget()
    else
      state
    end
  end

  defp server_alive?(server) when is_pid(server), do: Process.alive?(server)
  defp server_alive?(server) when is_atom(server), do: not is_nil(Process.whereis(server))
  defp server_alive?(_), do: false
end
