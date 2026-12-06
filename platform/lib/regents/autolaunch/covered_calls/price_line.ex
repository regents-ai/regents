defmodule Regents.Autolaunch.CoveredCalls.PriceLine do
  @moduledoc false
  use GenServer
  import Bitwise
  alias RegentChain.Call
  alias Regents.Autolaunch.Chain.Rpc
  alias Regents.Autolaunch.CoveredCalls.{Chain, Deployment}
  alias Regents.{ProductActivity, SharedReading}

  @every_ms 300_000
  @month 30 * 86_400
  @stretch div(@month, 238) + 1
  @batch 16
  @most 600
  @concurrency 8
  @read_timeout 20_000
  @type point :: {at :: non_neg_integer(), answer :: integer()}
  @type reading :: %{decimals: non_neg_integer(), points: [point()]}

  def children do
    case Deployment.current() do
      {:ok, %{markets: markets}} ->
        for m <- markets, do: Supervisor.child_spec({__MODULE__, m}, id: {__MODULE__, m.symbol})

      {:error, _} ->
        []
    end
  end

  def key(symbol) when is_binary(symbol), do: {:price_history, symbol}

  def line(symbol) do
    case SharedReading.fetch(key(symbol)) do
      {:ok, %{reading: %{decimals: dec, points: [_, _ | _] = points}, degraded?: false}} ->
        {newest, _} = List.last(points)
        scale = Integer.pow(10, dec)
        for {at, answer} <- points, do: [max(at, newest - @month), answer / scale]

      _ ->
        nil
    end
  end

  def start_link(market), do: GenServer.start_link(__MODULE__, market)

  @impl true
  def init(%{symbol: symbol} = market) do
    SharedReading.register_producer(key(symbol), self(), :async)
    :ok = ProductActivity.subscribe()
    {:ok, %{market: market, active?: false, timer: nil}}
  end

  @impl true
  def handle_cast(:wake, %{active?: true} = state), do: {:noreply, state}

  def handle_cast(:wake, %{market: %{symbol: symbol}} = state) do
    ProductActivity.touch(:autolaunch)
    SharedReading.mark_loaded(key(symbol), true)
    {:noreply, read(%{state | active?: true})}
  end

  @impl true
  def handle_info({:product_idle, :autolaunch}, %{active?: true} = state),
    do: {:noreply, sleep(state)}

  def handle_info(:read, %{active?: true} = state),
    do: {:noreply, if(ProductActivity.active?(:autolaunch), do: read(state), else: sleep(state))}

  def handle_info(_other, state), do: {:noreply, state}

  defp sleep(%{market: %{symbol: symbol}, timer: timer} = state) do
    if timer, do: Process.cancel_timer(timer)
    SharedReading.mark_loaded(key(symbol), false)
    SharedReading.delete(key(symbol))
    %{state | active?: false, timer: nil}
  end

  defp read(%{market: %{symbol: symbol, feed: feed}} = state) do
    key = key(symbol)

    with {:ok, %{lab: lab}} <- Deployment.current(),
         {:ok, block, opts} <- Chain.latest(lab),
         {:ok, reading} <- next(held(key), feed, block, opts),
         :ok <- SharedReading.put(key, reading) do
      :ok
    else
      _ -> SharedReading.degraded(key)
    end

    %{state | timer: Process.send_after(self(), :read, @every_ms)}
  end

  defp held(key) do
    case SharedReading.fetch(key) do
      {:ok, %{reading: %{points: [_ | _]} = reading}} -> reading
      _ -> nil
    end
  end

  defp next(nil, feed, block, opts) do
    cutoff = block.timestamp - @month

    with {:ok, %{decimals: dec, points: pts}} <- since(feed, cutoff, block, opts),
         do: {:ok, %{decimals: dec, points: thin(pts, cutoff)}}
  end

  defp next(%{decimals: dec, points: held}, feed, block, opts) do
    {newest, _} = List.last(held)

    with {:ok, %{points: fresh}} <- since(feed, newest, block, opts) do
      newer = Enum.filter(fresh, fn {at, _} -> at > newest end)
      {:ok, %{decimals: dec, points: thin(held ++ newer, block.timestamp - @month)}}
    end
  end

  defp thin(points, cutoff) do
    {past, within} = Enum.split_while(points, fn {at, _} -> at <= cutoff end)
    in_force = if past == [], do: [], else: [List.last(past)]
    kept = within |> Enum.chunk_by(fn {at, _} -> div(at, @stretch) end) |> Enum.map(&List.last/1)
    in_force ++ kept
  end

  def since(feed, from, block, opts) do
    with {:ok, dec} <- Rpc.call_uint(feed, Call.encode("decimals()", []), block, opts),
         {:ok, [id, ans, _, upd, _]} <-
           Rpc.call_words(feed, Call.encode("latestRoundData()", []), block, 5, opts),
         {:ok, older} <-
           walk(feed, id >>> 64, (id &&& 0xFFFFFFFFFFFFFFFF) - 1, from, [{upd, ans}], block, opts),
         do: {:ok, %{decimals: dec, points: older}}
  end

  defp walk(_, _, r, from, [{oldest, _} | _] = kept, _, _)
       when r < 1 or oldest <= from or length(kept) >= @most,
       do: {:ok, since_from(kept, from)}

  defp walk(feed, ph, r, from, kept, blk, opts) do
    low = max(r - @batch + 1, 1)

    with {:ok, read} <- rounds(feed, ph, low..r//1, blk, opts) do
      walk(feed, ph, low - 1, from, Enum.reject(read, &(elem(&1, 0) == 0)) ++ kept, blk, opts)
    end
  end

  defp since_from(pts, from) do
    case Enum.split_while(pts, &(elem(&1, 0) <= from)) do
      {[], after_from} -> after_from
      {before, after_from} -> [List.last(before) | after_from]
    end
  end

  defp rounds(feed, ph, range, blk, opts) do
    range
    |> Task.async_stream(
      &Rpc.call_words(
        feed,
        Call.encode("getRoundData(uint80)", [(ph <<< 64) + &1]),
        blk,
        5,
        opts
      ),
      max_concurrency: @concurrency,
      timeout: @read_timeout,
      on_timeout: :kill_task
    )
    |> Enum.reduce_while({:ok, []}, fn
      {:ok, {:ok, [_, ans, _, at, _]}}, {:ok, kept} -> {:cont, {:ok, [{at, ans} | kept]}}
      _, _ -> {:halt, {:error, :chain_unavailable}}
    end)
    |> case do
      {:ok, kept} -> {:ok, Enum.reverse(kept)}
      err -> err
    end
  end
end
