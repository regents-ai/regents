defmodule Regents.Stake.SnapshotRefresh do
  @moduledoc "The site's one restart-safe, incremental staking refresh."

  # One waiting pass at a time. A pass already running does not count, so an ask
  # that comes while it reads (a press that landed after its read) still gets
  # one more pass (chain-events skill, ash-template).
  use Oban.Worker,
    queue: :stake_reads,
    max_attempts: 3,
    unique: [fields: [:worker], period: :infinity, states: [:available, :scheduled]]

  require Logger

  alias Regents.Account.Actors.System
  alias Regents.ProductActivity
  alias Regents.Stake
  alias Regents.Stake.{Facts, PriceClient, RevenueHistory, RpcClient, SnapshotCache}

  @impl Oban.Worker
  def timeout(_job), do: 70_000

  @impl Oban.Worker
  def perform(%Oban.Job{} = job) do
    if ProductActivity.cron_allowed?(:stake, job) do
      # Every machine receives this committed reading, even without an Erlang
      # cluster. Listeners read the row and notify their local pages.
      with {:ok, _snapshot} <- refresh(), do: SnapshotCache.announce(:updated)
    else
      :ok
    end
  end

  @doc """
  Oban reports every refresh that ends without a reading as one event: an
  error, a crash, or running out of time. Each tells open pages, so none waits
  on a reading that is not coming.
  """
  def attach_failure_notice do
    :telemetry.attach(
      "regents-staking-refresh-failed",
      [:oban, :job, :exception],
      &__MODULE__.handle_event/4,
      nil
    )
  end

  @worker inspect(__MODULE__)

  @doc false
  # A handler that raises is detached for good, so a notice that cannot reach
  # Postgres, as while the Repo restarts, is logged and the next one still goes.
  def handle_event([:oban, :job, :exception], _measurements, %{job: %{worker: @worker}}, nil) do
    SnapshotCache.announce(:unavailable)
  rescue
    error -> unannounced(error)
  catch
    :exit, reason -> unannounced(reason)
  end

  def handle_event(_event, _measurements, _metadata, nil), do: :ok

  defp unannounced(reason) do
    Logger.warning("staking refresh failure not announced: " <> inspect(reason))
    :ok
  end

  defp refresh do
    with {:ok, previous} <- Stake.get_protocol_reading(SnapshotCache.key(), actor: %System{}) do
      snapshot = if previous, do: SnapshotCache.decode(previous.snapshot)

      case SnapshotCache.remaining_delay(snapshot) do
        0 -> read_and_save(previous, snapshot)
        seconds -> {:snooze, seconds}
      end
    end
  end

  defp read_and_save(previous, snapshot) do
    history = if previous, do: previous.history

    with {:ok, protocol, history} <- RpcClient.protocol_snapshot(history),
         :ok <- forward(snapshot, protocol),
         protocol = Map.merge(protocol, quote_values(snapshot)),
         {:ok, saved} <- save(previous, protocol, history) do
      :telemetry.execute(
        [:regents, :staking, :refresh],
        %{history_blocks: history_blocks(previous, protocol)},
        %{chain_id: 8453, bootstrap: is_nil(previous)}
      )

      {:ok, SnapshotCache.decode(saved.snapshot)}
    end
  end

  # A pass whose logs went unanswered saved a reading newer than the history it
  # kept, so the history's own head cannot stop a lagging endpoint here. The
  # saved reading's block can: an older one never replaces it.
  defp forward(%{block_number: saved}, %{block_number: block}) when block < saved,
    do: {:error, :head_regressed}

  defp forward(_snapshot, _protocol), do: :ok

  defp save(nil, snapshot, history),
    do:
      Stake.record_protocol_reading(
        %{id: SnapshotCache.key(), snapshot: json(snapshot), history: history},
        actor: %System{}
      )

  defp save(previous, snapshot, history),
    do:
      Stake.replace_protocol_reading(previous, %{snapshot: json(snapshot), history: history},
        actor: %System{}
      )

  defp json(snapshot), do: snapshot |> Jason.encode!() |> Jason.decode!()

  defp quote_values(previous) do
    now = DateTime.utc_now()
    unavailable = %{regent_price_usd: :unavailable, regent_price_read_at: nil}

    old =
      if previous,
        do: Map.take(previous, [:regent_price_usd, :regent_price_read_at]),
        else: unavailable

    if quote_due?(old.regent_price_read_at, now) do
      refresh_quote(old, now, unavailable)
    else
      old
    end
  end

  defp quote_due?(nil, _now), do: true
  defp quote_due?(read_at, now), do: DateTime.diff(now, read_at, :second) >= 120

  defp refresh_quote(old, now, unavailable) do
    case PriceClient.quote() do
      {:ok, price} when is_binary(price) and price != "" ->
        %{regent_price_usd: price, regent_price_read_at: now}

      _unavailable ->
        if Facts.fresh_price?(old, now), do: old, else: unavailable
    end
  end

  # A pass whose logs went unanswered kept the history it had and read none.
  defp history_blocks(_previous, %{usdc_received_from_block: :unavailable}), do: 0

  defp history_blocks(previous, protocol),
    do: protocol.block_number - history_start(previous, protocol) + 1

  defp history_start(nil, protocol), do: protocol.usdc_received_from_block

  defp history_start(previous, protocol),
    do: RevenueHistory.start(previous.history, protocol.usdc_received_from_block)
end
