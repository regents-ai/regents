defmodule Regents.Patchbay.Commerce.Reviews402Store do
  @moduledoc """
  ETS-backed cache of live x402 & MPP API buyer reviews polled from
  `https://api.402reviews.xyz/v1/leaderboard` and `/v1/check`.

  Updated every 15 minutes by `Regents.Patchbay.Commerce.Reviews402` (Oban cron)
  and synchronized across nodes via `Regents.PubSub`, with a bounded startup
  warm-up in serving environments so `/patchbay/app`, `/api/v1/patchbay/services`,
  CLI, WebMCP, and hosted `/mcp` surface real buyer ratings and verdicts on boot.
  """

  use GenServer

  @table :patchbay_reviews_402
  @topic "patchbay:reviews_402"
  @warmup_delay_ms 4_000
  @tasks Regents.Patchbay.Commerce.Tasks
  @fallback_tasks Regents.TaskSupervisor

  @empty_snapshot %{
    by_domain: %{},
    top: [],
    recent: [],
    total_reviews: 0,
    total_apis: 0,
    ranked_apis: 0,
    synced_at: nil
  }

  @doc "PubSub topic notified whenever 402reviews.xyz ratings refresh."
  @spec topic() :: String.t()
  def topic, do: @topic

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc "Return the current live 402reviews.xyz snapshot."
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

  @doc "Filter the ranked APIs and recent reviews in the current snapshot."
  @spec list(map()) :: {:ok, map()} | {:error, String.t()}
  def list(params) do
    filters = Map.new(params, fn {key, value} -> {to_string(key), value} end)
    verdict = filters["verdict"]
    domain = Map.get(filters, "domain", "") || ""
    limit = if filters["limit"] in [nil, ""], do: 25, else: filters["limit"]

    with true <- verdict in [nil, "", "use", "caution", "avoid"],
         true <- is_binary(domain),
         {:ok, n} when n in 1..100 <- Ecto.Type.cast(:integer, limit) do
      snap = snapshot()
      needle = domain |> String.trim() |> String.downcase()

      select = fn rows ->
        rows
        |> Stream.filter(&matches?(&1, snap.by_domain, needle, verdict))
        |> Enum.take(n)
      end

      {:ok,
       snap
       |> Map.drop([:by_domain])
       |> Map.merge(%{top: select.(snap.top), recent: select.(snap.recent)})}
    else
      _ ->
        {:error,
         "Use a domain string, a verdict of use, caution or avoid, and a limit from 1 to 100."}
    end
  end

  defp matches?(row, ratings, domain, verdict) do
    host = row["domain"]
    row_verdict = row["verdict"] || get_in(ratings, [host, "verdict"])
    String.contains?(host, domain) and (verdict in [nil, ""] or row_verdict == verdict)
  end

  @doc "Look up the 402reviews rating for an exact host or registrable domain."
  @spec rating_for_domain(String.t() | nil) :: map() | nil
  def rating_for_domain(domain) when is_binary(domain) and domain != "" do
    by_domain = snapshot().by_domain
    clean = domain |> String.trim() |> String.downcase() |> String.replace_prefix("www.", "")
    Map.get(by_domain, clean) || Map.get(by_domain, registrable_domain(clean))
  end

  def rating_for_domain(_other), do: nil

  @doc "Store a refreshed 402reviews.xyz snapshot locally and broadcast across nodes."
  @spec put_snapshot(map()) :: {:ok, map()}
  def put_snapshot(incoming) when is_map(incoming) do
    snap = %{
      by_domain: Map.get(incoming, :by_domain, %{}),
      top: Map.get(incoming, :top, []),
      recent: Map.get(incoming, :recent, []),
      total_reviews: Map.get(incoming, :total_reviews, 0),
      total_apis: Map.get(incoming, :total_apis, 0),
      ranked_apis: Map.get(incoming, :ranked_apis, 0),
      synced_at: Map.get(incoming, :synced_at) || DateTime.utc_now() |> DateTime.to_iso8601()
    }

    write_local(snap)

    Regents.Runtime.broadcast(@topic, {:reviews_402_updated, snap})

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

    Regents.Runtime.subscribe(@topic)

    if warmup_enabled?(opts) and snapshot().synced_at == nil do
      Process.send_after(self(), :warmup, @warmup_delay_ms)
    end

    {:ok, %{warmup_ref: nil}}
  end

  @impl true
  def handle_info(:warmup, %{warmup_ref: nil} = state) do
    warmup_ref =
      if snapshot().synced_at == nil do
        start_supervised_task(fn -> Regents.Patchbay.Commerce.Reviews402.refresh_now() end)
      end

    {:noreply, %{state | warmup_ref: warmup_ref}}
  end

  def handle_info(:warmup, state), do: {:noreply, state}

  def handle_info({:DOWN, ref, :process, _pid, _reason}, %{warmup_ref: ref} = state) do
    {:noreply, %{state | warmup_ref: nil}}
  end

  def handle_info({:reviews_402_updated, snap}, state) when is_map(snap) do
    write_local(snap)
    {:noreply, state}
  end

  def handle_info(_message, state), do: {:noreply, state}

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

  defp write_local(snap) do
    ensure_table()
    :ets.insert(@table, {:snapshot, snap})
    :ok
  end

  defp ensure_table do
    Regents.EtsOwner.ensure_table(@table, [:named_table, :public, :set, read_concurrency: true])
    :ok
  end

  defp registrable_domain(host) do
    case String.split(host, ".", trim: true) do
      [_, _] = pair -> Enum.join(pair, ".")
      [_, _, _ | _] = parts -> parts |> Enum.take(-2) |> Enum.join(".")
      other -> Enum.join(other, ".")
    end
  end
end
