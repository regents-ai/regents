defmodule Regents.Keyfleet.AccessCache do
  @moduledoc """
  Who was let into one of a fleet's private places lately (`:notebooks`,
  `:code`), so its gateway checks key ownership at most once in that place's
  time for each of them, and who was made an editor of the fleet's hub
  projects (`:hub_editor`), so the hub is not asked again. Only a yes is
  kept, with what the check found.

  `end_access/3` clears one subject at once and `end_fleet/2` everyone in one
  place of a fleet, on this machine only; this process owns the table and
  hears both. While a release runs two site machines, the other one keeps
  what it let in until it checks again or stops: within `access_ttl_ms` (30
  seconds) for notebooks and code, `editor_ttl_ms` (10 minutes) for a hub
  editor.
  """
  use GenServer

  @table __MODULE__
  @topic "keyfleet:fleet_access"
  @sweep_interval_ms :timer.minutes(1)
  @max_entries 5_000

  def start_link(_options), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  @doc "What was found when `subject` was last let into `place` of the fleet, while it still holds: `{:ok, found}` or `:none`."
  def lookup(place, fleet_id, subject) do
    case :ets.lookup(@table, {place, fleet_id, subject}) do
      [{_key, until, found}] -> if until > now(), do: {:ok, found}, else: :none
      [] -> :none
    end
  end

  @doc "Records that `subject` was just let into `place` of the fleet, for `ttl_ms`."
  def admit(place, fleet_id, subject, found, ttl_ms) do
    key = {place, fleet_id, subject}
    size = :ets.info(@table, :size)

    if is_integer(size) and size >= @max_entries * 2 and not :ets.member(@table, key) do
      maybe_schedule_eviction()
      :ok
    else
      :ets.insert(@table, {key, now() + ttl_ms, found})
      maybe_schedule_eviction()
      :ok
    end
  end

  @doc "Ends `subject`'s admission to `place` of the fleet immediately locally and across peers."
  def end_access(place, fleet_id, subject) do
    if :ets.whereis(@table) != :undefined do
      :ets.delete(@table, {place, fleet_id, subject})
    end

    Regents.Runtime.broadcast(@topic, {:end_access, place, fleet_id, subject})
  end

  @doc "Ends everyone's admission to `place` of the fleet immediately locally and across peers."
  def end_fleet(place, fleet_id) do
    if :ets.whereis(@table) != :undefined do
      :ets.match_delete(@table, {{place, fleet_id, :_}, :_, :_})
    end

    Regents.Runtime.broadcast(@topic, {:end_fleet, place, fleet_id})
  end

  @impl GenServer
  def init(nil) do
    :ets.new(@table, [:named_table, :public, :set, read_concurrency: true])
    :ok = Phoenix.PubSub.subscribe(Regents.PubSub, @topic)
    schedule_sweep()
    {:ok, %{trim_scheduled?: false}}
  end

  @impl GenServer
  def handle_info({:end_access, place, fleet_id, subject}, state) do
    :ets.delete(@table, {place, fleet_id, subject})
    {:noreply, state}
  end

  def handle_info({:end_fleet, place, fleet_id}, state) do
    :ets.match_delete(@table, {{place, fleet_id, :_}, :_, :_})
    {:noreply, state}
  end

  def handle_info(:sweep, state) do
    sweep_expired()
    trim_to_cap()
    schedule_sweep()
    {:noreply, %{state | trim_scheduled?: false}}
  end

  def handle_info(:request_trim, %{trim_scheduled?: true} = state) do
    {:noreply, state}
  end

  def handle_info(:request_trim, state) do
    send(self(), :trim)
    {:noreply, %{state | trim_scheduled?: true}}
  end

  def handle_info(:trim, state) do
    sweep_expired()
    trim_to_cap()
    {:noreply, %{state | trim_scheduled?: false}}
  end

  defp schedule_sweep, do: Process.send_after(self(), :sweep, @sweep_interval_ms)

  defp maybe_schedule_eviction do
    if :ets.info(@table, :size) > @max_entries do
      if pid = Regents.Runtime.whereis(__MODULE__), do: send(pid, :request_trim)
    end
  end

  defp sweep_expired do
    cutoff = now()
    :ets.select_delete(@table, [{{:_, :"$1", :_}, [{:"=<", :"$1", cutoff}], [true]}])
  end

  defp trim_to_cap do
    size = :ets.info(@table, :size)

    if is_integer(size) and size > @max_entries do
      @table
      |> :ets.tab2list()
      |> Enum.sort_by(&elem(&1, 1))
      |> Enum.take(size - @max_entries)
      |> Enum.each(fn {key, _, _} -> :ets.delete(@table, key) end)
    end
  end

  defp now, do: System.monotonic_time(:millisecond)
end
