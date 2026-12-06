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
    prev = snapshot()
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

    snap = %{
      services: annotated,
      total: Map.get(incoming, :total, length(annotated)),
      new_count: Enum.count(annotated, &(&1["is_new"] == true)),
      newly_discovered_ids: newly_discovered_ids,
      synced_at: Map.get(incoming, :synced_at) || DateTime.utc_now() |> DateTime.to_iso8601()
    }

    write_local(snap)

    if Process.whereis(Regents.PubSub) do
      Phoenix.PubSub.broadcast(Regents.PubSub, @topic, {:agentic_market_updated, snap})
    end

    {:ok, snap}
  end

  @doc "Reset stored snapshot (primarily for tests)."
  @spec clear() :: :ok
  def clear do
    if :ets.whereis(@table) != :undefined do
      :ets.delete_all_objects(@table)
    end

    :ok
  end

  @impl true
  def init(opts) do
    ensure_table()

    if Process.whereis(Regents.PubSub) do
      Phoenix.PubSub.subscribe(Regents.PubSub, @topic)
    end

    serving? = Keyword.get(opts, :serving?, false)

    if serving? and not Regents.read_only?() and
         Application.get_env(:regents, :folded_crons_enabled, true) do
      Process.send_after(self(), :warmup, @warmup_delay_ms)
    end

    {:ok, %{}}
  end

  @impl true
  def handle_info(:warmup, state) do
    if snapshot().synced_at == nil do
      Task.start(fn -> Regents.Patchbay.Commerce.AgenticMarket.refresh_now() end)
    end

    {:noreply, state}
  end

  def handle_info({:agentic_market_updated, snap}, state) when is_map(snap) do
    write_local(snap)
    {:noreply, state}
  end

  def handle_info(_message, state), do: {:noreply, state}

  defp write_local(snap) do
    ensure_table()
    :ets.insert(@table, {:snapshot, snap})
    :ok
  end

  defp ensure_table do
    Regents.EtsOwner.ensure_table(@table, [:named_table, :public, :set, read_concurrency: true])
    :ok
  end
end
