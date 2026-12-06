defmodule Regents.Autolaunch.CoveredCalls.Book do
  @moduledoc false

  use GenServer

  @behaviour Regents.Chain.Refresh

  alias Regents.Autolaunch.CoveredCalls.{Chain, Deployment, Quote, Terms}

  @read_timeout 15_000
  @kept_ms 300_000
  @shown 50
  @table __MODULE__

  def start_link(_options), do: GenServer.start_link(__MODULE__, :ok, name: __MODULE__)

  def read(symbol) do
    GenServer.call(__MODULE__, {:read, symbol}, @read_timeout)
  catch
    :exit, {:timeout, _call} -> {:error, :chain_unavailable}
  end

  def expire(symbol), do: GenServer.cast(__MODULE__, {:expire, symbol})

  @impl Regents.Chain.Refresh
  def refresh(chain_id) do
    case Deployment.current() do
      {:ok, %{chain_id: ^chain_id}} -> GenServer.cast(__MODULE__, :refresh)
      _ -> :ok
    end
  end

  def kept(contract, kind, id) do
    case :ets.lookup(@table, {contract, kind, id}) do
      [{_, owner, state, record}] -> {owner, state, record}
      [] -> nil
    end
  end

  def shown, do: @shown

  def one(symbol, kind, id) do
    GenServer.call(__MODULE__, {:read, {symbol, kind, id}}, @read_timeout)
  catch
    :exit, {:timeout, _call} -> {:error, :chain_unavailable}
  end

  def keep(contract, book) do
    rows =
      for {kind, owner, records} <- [
            {:listing, :seller, book.listings},
            {:bid, :bidder, book.bids}
          ],
          record <- records,
          do:
            {{contract, kind, record.id}, Map.fetch!(record, owner), state(record, book.now),
             record}

    :ets.insert(@table, rows)
    :ok
  end

  def settled(contract, kind, wallet),
    do: :ets.select(@table, [{{{contract, kind, :_}, wallet, :settled, :"$1"}, [], [:"$1"]}])

  def bought(contract, wallet) do
    :ets.select(@table, [
      {{{contract, :listing, :_}, :_, :settled, %{filled: :"$1"}}, [{:>, :"$1", 0}], [:"$_"]},
      {{{contract, :listing, :_}, :"$2", :closed, %{filled: :"$1"}},
       [{:>, :"$1", 0}, {:"=/=", :"$2", wallet}], [:"$_"]}
    ])
    |> Enum.map(&elem(&1, 3))
  end

  def reading(book, market) do
    spot =
      case Quote.spot(book) do
        {:ok, spot} -> spot
        {:error, :price_unavailable} -> nil
      end

    offered = Terms.expiries(book.now)

    listings =
      book.listings
      |> Enum.filter(&(Terms.stage(&1, book.now) == :open and on_offer?(&1, offered, book.unit)))
      |> Enum.sort_by(&Terms.for_buyers/1)

    bids =
      book.bids
      |> Enum.filter(
        &(Terms.bid_stage(&1, book.now) == :open and on_offer?(&1, offered, book.unit))
      )
      |> Enum.sort_by(&Terms.for_sellers(&1, spot))

    Map.merge(book, %{
      market: market,
      read_at: DateTime.utc_now(),
      listings: shown(listings),
      listings_total: length(listings),
      bids: shown(bids),
      bids_total: length(bids)
    })
  end

  defp on_offer?(rec, offered, unit), do: rec.expiry in offered and not Terms.dust?(rec, unit)

  defp shown(records),
    do: records |> Enum.chunk_by(& &1.expiry) |> Enum.flat_map(&Enum.take(&1, @shown))

  @impl GenServer
  def init(:ok) do
    :ets.new(@table, [:named_table, :ordered_set, :public, read_concurrency: true])
    {:ok, %{kept: %{}, taking: %{}, waiting: %{}}}
  end

  @impl GenServer
  def handle_cast(:refresh, state) do
    gap = Regents.Chain.Refresh.gap_s() * 1_000
    kept = Map.new(state.kept, fn {k, {r, at, until}} -> {k, {r, at, min(until, at + gap)}} end)
    {:noreply, %{state | kept: kept}}
  end

  def handle_cast({:expire, symbol}, state),
    do:
      {:noreply,
       %{state | kept: drop_market(state.kept, symbol), taking: drop_market(state.taking, symbol)}}

  defp drop_market(map, symbol), do: Map.reject(map, fn {k, _} -> market_key(k) == symbol end)
  defp market_key({symbol, _, _}), do: symbol
  defp market_key(symbol), do: symbol

  @impl GenServer
  def handle_call({:read, key}, from, state) do
    case state.kept do
      %{^key => {reading, _, good_until}} ->
        if good_until > now_ms(),
          do: {:reply, {:ok, reading}, state},
          else: {:noreply, wait(state, key, from)}

      _ ->
        {:noreply, wait(state, key, from)}
    end
  end

  @impl GenServer
  def handle_info({ref, result}, state) when is_map_key(state.waiting, ref) do
    Process.demonitor(ref, [:flush])
    {:noreply, taken(state, ref, result)}
  end

  def handle_info({:DOWN, ref, :process, _, _}, state) when is_map_key(state.waiting, ref),
    do: {:noreply, taken(state, ref, {:error, :chain_unavailable})}

  def handle_info(_other, state), do: {:noreply, state}

  defp wait(state, key, from) do
    ref =
      state.taking[key] ||
        Task.Supervisor.async_nolink(Regents.Autolaunch.TaskSupervisor, fn -> take(key) end).ref

    %{
      state
      | taking: Map.put(state.taking, key, ref),
        waiting: Map.update(state.waiting, ref, [from], &[from | &1])
    }
  end

  defp taken(state, ref, result) do
    {waiting, others} = Map.pop(state.waiting, ref)
    key = Enum.find_value(state.taking, fn {k, r} -> r == ref && k end)
    {answer, kept} = store_result(state.kept, key, result)
    Enum.each(waiting, &GenServer.reply(&1, answer))
    %{state | kept: kept, taking: Map.delete(state.taking, key), waiting: others}
  end

  defp store_result(kept, key, {:ok, reading}) do
    taken_at = now_ms()
    lifetime = reading_lifetime(reading)

    next =
      if key do
        kept
        |> Map.reject(fn {_, {_, _, until}} -> until <= taken_at end)
        |> Map.put(key, {reading, taken_at, taken_at + lifetime})
      else
        kept
      end

    {{:ok, reading}, next}
  end

  defp store_result(kept, _key, {:error, _} = error), do: {error, kept}

  defp reading_lifetime(%{record: %{expiry: expiry}, now: now}) when expiry > now,
    do: min(@kept_ms, (expiry - now) * 1_000)

  defp reading_lifetime(_), do: @kept_ms

  defp take({symbol, kind, id}) do
    with {:ok, config} <- Deployment.current(),
         {:ok, %{contract: contract} = market} <- Deployment.market(symbol),
         {:ok, block, opts} <- Chain.latest(config.lab),
         {:ok, record} <- fetch_record(kind, market, id, block, opts) do
      many = if kind == :listing, do: :listings, else: :bids
      keep(contract, Map.put(%{listings: [], bids: [], now: block.timestamp}, many, [record]))
      {:ok, %{record: record, now: block.timestamp, read_at: DateTime.utc_now()}}
    end
  end

  defp take(symbol) do
    with {:ok, config} <- Deployment.current(),
         {:ok, %{contract: contract} = market} <- Deployment.market(symbol),
         {:ok, block, opts} <- Chain.latest(config.lab),
         offered = Terms.expiries(block.timestamp),
         {:ok, book} <- Chain.book(market, block, opts, &read_again?(contract, offered, &1, &2)) do
      keep(contract, book)
      {:ok, reading(book, market)}
    end
  end

  defp fetch_record(:listing, market, id, block, opts), do: Chain.listing(market, id, block, opts)
  defp fetch_record(:bid, market, id, block, opts), do: Chain.bid(market, id, block, opts)

  defp read_again?(contract, offered, kind, id) do
    case kept(contract, kind, id) do
      nil -> true
      {_owner, state, rec} -> state == :live and rec.expiry in offered
    end
  end

  defp state(rec, now) do
    cond do
      Terms.settled?(rec, now) -> :settled
      match?(%{seller: _}, rec) and Terms.stage(rec, now) in [:stopped, :closed] -> :closed
      true -> :live
    end
  end

  defp now_ms, do: System.monotonic_time(:millisecond)
end
