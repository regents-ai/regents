defmodule Regents.Patchbay.Probes.CatalogStore do
  @moduledoc """
  ETS-backed cache of live endpoint probe snapshots for Patchbay's curated
  commerce service catalog (`Regents.Patchbay.Commerce.Catalog`).

  Updated automatically by `Regents.Patchbay.Probes.CatalogWatch` (Oban cron)
  and synchronized across nodes via `Regents.PubSub`, with a bounded startup
  warm-up in serving environments so `/patchbay/app` and `/api/v1/patchbay/services`
  report real observed status, latency, and failing checks instead of static
  placeholders.
  """

  use GenServer

  @table :patchbay_catalog_probes
  @topic "patchbay:catalog_probes"
  @warmup_delay_ms 3_500
  @tasks Regents.Patchbay.Commerce.Tasks
  @fallback_tasks Regents.TaskSupervisor
  # CatalogWatch runs every 15 minutes; expire readings older than 45 minutes so
  # an outdated healthy reading cannot linger indefinitely.
  @stale_after_seconds 2_700

  @doc "PubSub topic notified whenever live catalog probe snapshots refresh."
  @spec topic() :: String.t()
  def topic, do: @topic

  @doc "Seconds after which a stored probe reading expires to `stale`."
  @spec stale_after_seconds() :: pos_integer()
  def stale_after_seconds, do: @stale_after_seconds

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc "Fetch the latest observed probe snapshot for a catalog service slug, or `nil`."
  @spec get(String.t(), DateTime.t()) :: map() | nil
  def get(slug, now \\ DateTime.utc_now())

  def get(slug, now) when is_binary(slug) do
    case :ets.whereis(@table) do
      :undefined ->
        nil

      _tid ->
        case :ets.lookup(@table, slug) do
          [{^slug, snapshot}] -> expire_if_stale(snapshot, now)
          [] -> nil
        end
    end
  end

  def get(_other, _now), do: nil

  @doc "Return all observed catalog probe snapshots keyed by service slug."
  @spec all_map(DateTime.t()) :: %{String.t() => map()}
  def all_map(now \\ DateTime.utc_now()) do
    case :ets.whereis(@table) do
      :undefined ->
        %{}

      _tid ->
        @table
        |> :ets.tab2list()
        |> Map.new(fn {slug, snapshot} -> {slug, expire_if_stale(snapshot, now)} end)
    end
  end

  @doc "Marks a probe snapshot `stale` when `checked_at` is older than the staleness window."
  @spec expire_if_stale(map(), DateTime.t()) :: map()
  def expire_if_stale(%{status: "unchecked"} = snap, _now), do: Map.put(snap, :stale?, false)

  def expire_if_stale(%{checked_at: checked_at} = snap, now) when is_binary(checked_at) do
    case DateTime.from_iso8601(checked_at) do
      {:ok, dt, _offset} ->
        if DateTime.diff(now, dt, :second) > @stale_after_seconds do
          snap
          |> Map.put(:status, "stale")
          |> Map.put(:stale?, true)
        else
          Map.put(snap, :stale?, false)
        end

      _invalid ->
        snap
        |> Map.put(:status, "stale")
        |> Map.put(:stale?, true)
    end
  end

  def expire_if_stale(snap, _now) when is_map(snap),
    do: snap |> Map.put(:status, "stale") |> Map.put(:stale?, true)

  @doc "Store a map of `%{slug => snapshot}` locally and broadcast to peer nodes."
  @spec put_all(%{String.t() => map()}) :: :ok
  def put_all(snapshots) when is_map(snapshots) do
    write_local(snapshots)

    Regents.Runtime.broadcast(@topic, {:catalog_probes_updated, snapshots})

    :ok
  end

  @impl true
  def init(opts) do
    ensure_table()

    Regents.Runtime.subscribe(@topic)

    if warmup_enabled?(opts) and all_map() == %{} do
      Process.send_after(self(), :warmup, @warmup_delay_ms)
    end

    {:ok, %{warmup_ref: nil}}
  end

  @impl true
  def handle_info(:warmup, %{warmup_ref: nil} = state) do
    warmup_ref =
      if all_map() == %{} do
        start_supervised_task(fn -> Regents.Patchbay.Probes.CatalogWatch.refresh_now() end)
      end

    {:noreply, %{state | warmup_ref: warmup_ref}}
  end

  def handle_info(:warmup, state), do: {:noreply, state}

  def handle_info({:DOWN, ref, :process, _pid, _reason}, %{warmup_ref: ref} = state) do
    {:noreply, %{state | warmup_ref: nil}}
  end

  def handle_info({:catalog_probes_updated, snapshots}, state) when is_map(snapshots) do
    write_local(snapshots)
    {:noreply, state}
  end

  def handle_info(_other, state), do: {:noreply, state}

  defp warmup_enabled?(opts) do
    Keyword.get(opts, :serving?, false) and not Regents.read_only?() and
      Application.get_env(:regents, :folded_crons_enabled, true)
  end

  defp start_supervised_task(fun) when is_function(fun, 0) do
    with supervisor when not is_nil(supervisor) <- task_supervisor(),
         {:ok, pid} <- Task.Supervisor.start_child(supervisor, fun) do
      Process.monitor(pid)
    else
      _not_started -> nil
    end
  end

  defp task_supervisor do
    cond do
      Regents.Runtime.process_started?(@tasks) -> @tasks
      Regents.Runtime.process_started?(@fallback_tasks) -> @fallback_tasks
      true -> nil
    end
  end

  defp ensure_table do
    Regents.EtsOwner.ensure_table(@table, [:named_table, :public, :set, read_concurrency: true])
    :ok
  end

  # `Regents.EtsOwner` owns `@table` so warm probe snapshots survive GenServer restarts
  # and Oban workers can safely populate the table.
  defp write_local(snapshots) do
    ensure_table()
    Enum.each(snapshots, &insert_snapshot/1)
  end

  defp insert_snapshot({slug, snap}) when is_binary(slug) and is_map(snap),
    do: :ets.insert(@table, {slug, snap})

  defp insert_snapshot(_other), do: :ok
end
