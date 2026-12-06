defmodule Regents.Autolaunch.MarketIntelligence.Refresher do
  @moduledoc "Warms each serving node's public market caches and announces completed observations."
  use GenServer

  require Logger

  alias Regents.Autolaunch.MarketIntelligence

  @topic "autolaunch:agent_stream"
  @markets [
    spreads: "spread",
    earn_leaders: "earn",
    auctions: "auction",
    covered_calls: "covered_call"
  ]

  def topic, do: @topic
  def next_id, do: System.unique_integer([:positive, :monotonic])

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  @impl true
  def init(opts) do
    Process.send_after(self(), :refresh, Keyword.get(opts, :initial_delay_ms, 5_000))

    {:ok,
     {Keyword.get(opts, :reader, &MarketIntelligence.read_snapshot/0),
      Keyword.get(opts, :interval_ms, 90_000)}}
  end

  @impl true
  def handle_info(:refresh, {reader, interval} = state) do
    refresh(reader)
    Process.send_after(self(), :refresh, interval + :rand.uniform(1 + div(interval, 10)) - 1)
    {:noreply, state}
  end

  defp refresh(reader) do
    previous = MarketIntelligence.snapshot(live?: false)

    %{spreads: spreads, earn_leaders: earn, auctions: auctions, covered_calls: calls} =
      snapshot = reader.()

    true = Enum.all?([spreads, earn, auctions, calls], &valid_rows?/1)
    true = Enum.all?(spreads, &valid_spread?/1)
    {:ok, true} = MarketIntelligence.put_snapshot(snapshot)
    warm_spreads(spreads)
    broadcast("snapshot", snapshot)

    Enum.each(@markets, fn {key, kind} ->
      publish_changes(kind, snapshot[key], previous[key] || [])
    end)
  rescue
    error -> Logger.warning("Autolaunch market refresh failed (#{inspect(error.__struct__)}).")
  catch
    kind, _reason -> Logger.warning("Autolaunch market reader stopped (#{kind}).")
  end

  defp valid_rows?(rows), do: is_list(rows) and Enum.all?(rows, &is_map/1)

  defp valid_spread?(%{ticker: ticker, spread_bps: bps, cheaper_chain: chain}),
    do: is_binary(ticker) and is_integer(bps) and chain in ["base", "robinhood", "parity"]

  defp valid_spread?(_row), do: false

  defp publish_changes(kind, rows, previous) do
    known = MapSet.new(previous, &market_values/1)
    for row <- rows, not MapSet.member?(known, market_values(row)), do: broadcast(kind, row)
  end

  defp market_values(row), do: Map.drop(row, [:observed_at, :base_block, :robinhood_block])

  defp broadcast(kind, data) do
    event = %{id: next_id(), kind: kind, data: data}
    Phoenix.PubSub.local_broadcast(Regents.PubSub, @topic, {:autolaunch_stream, event})
  end

  defp warm_spreads(rows) do
    now = System.system_time(:second)

    for row <- rows, at = observed_unix(row), remaining = at + 120 - now, remaining > 0 do
      key = {:trade_spread, row.ticker}
      ttl = :timer.seconds(remaining)

      put_spread(
        :autolaunch_stocks_assets,
        key,
        {abs(row.spread_bps), row.cheaper_chain, at},
        ttl
      )

      # The stock page and its on-demand scanner share the signed reading.
      put_spread(:autolaunch_stock_market_data, key, {row.spread_bps, row.cheaper_chain, at}, ttl)
    end

    for topic <- ["autolaunch:stock_spreads", "autolaunch:trade:spreads"] do
      Phoenix.PubSub.local_broadcast(Regents.PubSub, topic, :stock_spreads_updated)
    end
  end

  defp observed_unix(%{base_block: %{timestamp: base}, robinhood_block: %{timestamp: rh}})
       when is_integer(base) and is_integer(rh), do: min(base, rh)

  defp observed_unix(%{observed_at: %DateTime{} = at}), do: DateTime.to_unix(at)
  defp observed_unix(_row), do: nil

  defp put_spread(cache, key, reading, ttl) do
    if Regents.Runtime.process_started?(cache) do
      Cachex.transaction(cache, [key], &keep_latest(&1, key, reading, ttl))
    end
  end

  defp keep_latest(cache, key, {_, _, at} = reading, ttl) do
    case Cachex.get(cache, key) do
      {:ok, {_, _, newer}} when newer > at -> :ok
      _ -> Cachex.put(cache, key, reading, expire: ttl)
    end
  end
end
