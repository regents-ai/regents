defmodule Regents.Patchbay.Commerce.AgenticMarketStore do
  @moduledoc """
  ETS-backed store of live x402 services polled from `https://api.agentic.market/v1/services`.

  Updated every 15 minutes by `Regents.Patchbay.Commerce.AgenticMarket` (Oban cron)
  and synchronized across nodes via `Regents.PubSub`, with a bounded startup
  warm-up in serving environments so `/patchbay/app`, `/api/v1/patchbay/services`,
  CLI, WebMCP, and hosted `/mcp` surface newly listed Agentic Market services
  immediately on boot.
  """

  use GenServer

  @table :patchbay_agentic_market
  @topic "patchbay:agentic_market"
  @warmup_delay_ms 2_000
  @tasks Regents.Patchbay.Commerce.Tasks
  @fallback_tasks Regents.TaskSupervisor

  @empty_snapshot %{
    services: [],
    total: 0,
    new_count: 0,
    newly_discovered_ids: [],
    synced_at: nil
  }

  @doc "PubSub topic notified whenever Agentic Market services are refreshed."
  @spec topic() :: String.t()
  def topic, do: @topic

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc "Return the current live Agentic Market sync snapshot."
  @spec snapshot() :: map()
  def snapshot do
    case :ets.whereis(@table) do
      :undefined ->
        @empty_snapshot

      _tid ->
        case :ets.lookup(@table, :snapshot) do
          [{:snapshot, snap}] when is_map(snap) -> snap
          _none -> @empty_snapshot
        end
    end
  end

  @doc "Return all synced Agentic Market service records, or `[]` before first sync."
  @spec services() :: [map()]
  def services, do: snapshot().services

  @doc "Store a newly fetched Agentic Market snapshot locally and broadcast across nodes."
  @spec put_snapshot(map()) :: {:ok, map()}
  def put_snapshot(%{services: services} = incoming) when is_list(services) do
    GenServer.call(__MODULE__, {:put_snapshot, incoming})
  end

  @doc "Reset stored snapshot (primarily for tests)."
  @spec clear() :: :ok
  def clear do
    if Process.whereis(__MODULE__) do
      GenServer.call(__MODULE__, :clear)
    end

    :ok
  end

  @impl true
  def init(opts) do
    ensure_table()

    Regents.Runtime.subscribe(@topic)

    if warmup_enabled?(opts) and snapshot().synced_at == nil do
      Process.send_after(self(), :warmup, @warmup_delay_ms)
    end

    {:ok, %{warmup_ref: nil}}
  end

  @impl true
  def handle_call({:put_snapshot, %{services: services} = incoming}, _from, state) do
    ensure_table()
    snap = build_snapshot(snapshot(), services, incoming)
    :ets.insert(@table, {:snapshot, snap})

    Regents.Runtime.broadcast(@topic, {:agentic_market_updated, snap})

    {:reply, {:ok, snap}, state}
  end

  def handle_call(:clear, _from, state) do
    ensure_table()
    :ets.delete_all_objects(@table)
    {:reply, :ok, state}
  end

  @impl true
  def handle_info(:warmup, %{warmup_ref: nil} = state) do
    warmup_ref =
      if snapshot().synced_at == nil do
        start_supervised_task(fn -> Regents.Patchbay.Commerce.AgenticMarket.refresh_now() end)
      end

    {:noreply, %{state | warmup_ref: warmup_ref}}
  end

  def handle_info(:warmup, state), do: {:noreply, state}

  def handle_info({:DOWN, ref, :process, _pid, _reason}, %{warmup_ref: ref} = state) do
    {:noreply, %{state | warmup_ref: nil}}
  end

  def handle_info({:agentic_market_updated, snap}, state) when is_map(snap) do
    ensure_table()
    :ets.insert(@table, {:snapshot, snap})
    {:noreply, state}
  end

  def handle_info(_message, state), do: {:noreply, state}

  defp ensure_table do
    Regents.EtsOwner.ensure_table(@table, [:named_table, :public, :set, read_concurrency: true])
    :ok
  end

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

  defp build_snapshot(prev, services, incoming) do
    prev_ids = MapSet.new(prev.services, &(&1["external_id"] || &1["slug"]))

    newly_discovered_ids =
      if prev.synced_at == nil do
        services
        |> Enum.filter(&(&1["is_new"] == true))
        |> Enum.map(&(&1["external_id"] || &1["slug"]))
      else
        services
        |> Enum.map(&(&1["external_id"] || &1["slug"]))
        |> Enum.reject(&MapSet.member?(prev_ids, &1))
      end

    newly_set = MapSet.new(newly_discovered_ids)

    annotated =
      Enum.map(services, fn svc ->
        id = svc["external_id"] || svc["slug"]

        if MapSet.member?(newly_set, id) do
          Map.put(svc, "is_new", true)
        else
          svc
        end
      end)

    %{
      services: annotated,
      total: Map.get(incoming, :total, length(annotated)),
      new_count: Enum.count(annotated, &(&1["is_new"] == true)),
      newly_discovered_ids: newly_discovered_ids,
      synced_at: Map.get(incoming, :synced_at) || DateTime.utc_now() |> DateTime.to_iso8601()
    }
  end
end
