defmodule Regents.Techtree.Factory.WorkerStatus do
  @moduledoc """
  Tracks live `uplift-factory` `OrderBridge` worker heartbeats and configured
  provider readiness in ETS.

  Updated automatically when `OrderBridge` calls
  `POST /api/v1/techtree/factory/heartbeat` or polls
  `GET /api/v1/techtree/factory/orders` with optional worker capability headers.
  Exposes honest online status and per-model direct-API availability to
  discovery JSON endpoints and self-serve browser checkout pages.
  """

  use GenServer

  @table :techtree_factory_worker_status
  @stale_after_seconds 180
  @allowed_providers ~w(anthropic gemini openai colab ollama openrouter)
  @allowed_gpus ~w(T4 L4 G4 A100 H100)

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, :ok, name: __MODULE__)
  end

  @impl true
  def init(:ok) do
    ensure_table()
    {:ok, %{}}
  end

  @doc "Records a live worker heartbeat."
  @spec record_heartbeat(map()) :: :ok
  def record_heartbeat(attrs) when is_map(attrs) do
    ensure_table()
    norm = Map.new(attrs, fn {k, v} -> {to_string(k), v} end)
    worker_id = normalize_worker_id(Map.get(norm, "worker_id"))
    providers = normalize_list(Map.get(norm, "providers"), @allowed_providers)
    gpus = normalize_list(Map.get(norm, "gpus"), @allowed_gpus)
    host = normalize_short_string(Map.get(norm, "host"), 120)
    version = normalize_short_string(Map.get(norm, "version"), 64)
    now = System.system_time(:second)

    record = %{
      worker_id: worker_id,
      providers: providers,
      gpus: gpus,
      host: host,
      version: version,
      seen_unix: now,
      seen_at: DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()
    }

    :ets.insert(@table, {worker_id, record})
    :ok
  rescue
    ArgumentError -> :ok
  end

  @doc "Returns the current live worker & provider readiness summary."
  @spec snapshot() :: map()
  def snapshot do
    now = System.system_time(:second)
    cutoff = now - @stale_after_seconds

    records =
      case :ets.whereis(@table) do
        :undefined ->
          []

        _tid ->
          @table
          |> :ets.tab2list()
          |> Enum.map(fn {_id, rec} -> rec end)
      end

    active = Enum.filter(records, &(&1.seen_unix >= cutoff))
    latest = Enum.max_by(records, & &1.seen_unix, fn -> nil end)

    providers =
      active
      |> Enum.flat_map(& &1.providers)
      |> Enum.uniq()
      |> Enum.sort()

    gpus =
      active
      |> Enum.flat_map(& &1.gpus)
      |> Enum.uniq()
      |> Enum.sort()

    online? = active != []

    note =
      cond do
        online? and providers != [] ->
          "Uplift Factory worker online (#{length(active)} active). Direct providers: #{Enum.join(providers, ", ")}."

        online? ->
          "Uplift Factory worker online (#{length(active)} active). Orders are picked up automatically."

        latest != nil ->
          "No active worker heartbeat in the last #{div(@stale_after_seconds, 60)} minutes (last seen #{latest.seen_at}). Paid orders queue safely and start as soon as the worker reconnects."

        true ->
          "No worker heartbeat recorded on this node yet. Paid orders queue safely in Postgres and start automatically when the worker polls."
      end

    %{
      online: online?,
      active_workers: length(active),
      last_seen_at: latest && latest.seen_at,
      stale_after_seconds: @stale_after_seconds,
      live_providers: providers,
      live_gpus: gpus,
      note: note
    }
  rescue
    ArgumentError ->
      %{
        online: false,
        active_workers: 0,
        last_seen_at: nil,
        stale_after_seconds: @stale_after_seconds,
        live_providers: [],
        live_gpus: [],
        note: "Worker status unavailable on this node."
      }
  end

  @doc """
  Annotates each entry of `SkillsX402Promo.supported_models/0` with honest
  `live_api` and `execution_mode` fields derived from active worker heartbeats.
  """
  @spec annotate_models([map()], map() | nil) :: [map()]
  def annotate_models(models, status \\ nil) when is_list(models) do
    status = status || snapshot()
    live_providers = MapSet.new(status.live_providers || [])
    live_gpus = MapSet.new(status.live_gpus || [])
    Enum.map(models, &annotate_model(&1, status.online, live_providers, live_gpus))
  end

  defp annotate_model(
         %{kind: "frontier_target", api_provider: provider} = model,
         online?,
         providers,
         _gpus
       ) do
    direct? = online? and is_binary(provider) and MapSet.member?(providers, provider)

    Map.merge(model, %{
      live_api: direct?,
      execution_mode: if(direct?, do: "direct_api", else: "surrogate_if_unkeyed")
    })
  end

  defp annotate_model(
         %{kind: "open_weight", recommended_gpu: gpu} = model,
         online?,
         providers,
         gpus
       ) do
    gpu_ready? = online? and (MapSet.member?(providers, "colab") or MapSet.member?(gpus, gpu))
    Map.merge(model, %{live_api: gpu_ready?, execution_mode: "open_weight_gpu"})
  end

  defp annotate_model(model, online?, _providers, _gpus) do
    Map.merge(model, %{live_api: online?, execution_mode: "standard"})
  end

  @doc "Parses comma-separated header values cleanly."
  @spec parse_csv(String.t() | nil) :: [String.t()]
  def parse_csv(nil), do: []

  def parse_csv(raw) when is_binary(raw) do
    raw
    |> String.split(",", trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
  end

  def parse_csv(_), do: []

  defp ensure_table do
    case :ets.whereis(@table) do
      :undefined ->
        :ets.new(@table, [:named_table, :public, :set, read_concurrency: true])

      _tid ->
        @table
    end
  rescue
    ArgumentError -> @table
  end

  defp normalize_worker_id(raw) when is_binary(raw) do
    cleaned =
      raw
      |> String.trim()
      |> String.replace(~r/[^A-Za-z0-9_.:-]/, "")
      |> String.slice(0, 80)

    if cleaned == "", do: "order-bridge-default", else: cleaned
  end

  defp normalize_worker_id(_), do: "order-bridge-default"

  defp normalize_list(items, allowed) when is_list(items) do
    items
    |> Enum.filter(&is_binary/1)
    |> Enum.map(&String.trim/1)
    |> Enum.filter(&(&1 in allowed))
    |> Enum.uniq()
  end

  defp normalize_list(raw, allowed) when is_binary(raw),
    do: raw |> parse_csv() |> normalize_list(allowed)

  defp normalize_list(_, _), do: []

  defp normalize_short_string(raw, max_len) when is_binary(raw) do
    trimmed = String.trim(raw)
    if trimmed == "", do: nil, else: String.slice(trimmed, 0, max_len)
  end

  defp normalize_short_string(_, _), do: nil
end
