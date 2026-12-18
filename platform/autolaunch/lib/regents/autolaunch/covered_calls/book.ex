defmodule Regents.Autolaunch.CoveredCalls.Book do
  @moduledoc false
  use GenServer

  @behaviour Regents.Chain.Refresh

  alias Regents.Autolaunch.CoveredCalls.{Chain, Deployment, Quote, Terms}

  @read_timeout 15_000
  @kept_ms 300_000
  @shown 50
  @table __MODULE__

  def start_link(_), do: GenServer.start_link(__MODULE__, :ok, name: __MODULE__)
  def read(sym), do: call_read(sym)
  def one(sym, kind, id), do: call_read({sym, kind, id})
  def expire(sym), do: GenServer.cast(__MODULE__, {:expire, sym})
  def shown, do: @shown

  def positions(symbol, wallet) do
    with {:ok, config} <- Deployment.current(),
         {:ok, %{contract: contract} = market} <- Deployment.market(symbol),
         {:ok, block, opts} <- Chain.latest(config.lab),
         {:ok, book} <-
           Chain.book(market, block, opts, &read_wallet_again?(contract, wallet, &1, &2)),
         :ok <- keep(contract, book),
         sold =
           with_kept(own(book.listings, :seller, wallet), settled(contract, :listing, wallet)),
         bought = with_kept(book.listings, bought(contract, wallet)),
         placed = Enum.filter(bought, &(&1.seller == wallet or &1.filled > 0)),
         {:ok, holdings} <- Chain.holdings(market, placed, wallet, block, opts),
         {:ok, bids} <-
           Chain.refundables(market, own(book.bids, :bidder, wallet), block, opts),
         {:ok, balance} <- Chain.balance(market.stock, wallet, block, opts) do
      listings = Map.new(placed, &{&1.id, &1})
      settled_bids = Enum.map(settled(contract, :bid, wallet), &Map.put(&1, :refundable, 0))

      {:ok,
       %{
         wallet: wallet,
         market: market,
         unit: book.unit,
         now: block.timestamp,
         block: block,
         read_at: DateTime.utc_now(),
         sold: sold,
         holdings: Enum.map(holdings, &Map.put(&1, :listing, listings[&1.listing_id])),
         bids:
           bids
           |> with_kept(settled_bids)
           |> Enum.reject(&match?(%{amount: 0, refundable: 0}, &1)),
         balance: balance
       }}
    end
  end

  defp with_kept(read, kept), do: (read ++ kept) |> Enum.uniq_by(& &1.id) |> Enum.sort_by(& &1.id)
  defp own(recs, owner, wallet), do: Enum.filter(recs, &(Map.fetch!(&1, owner) == wallet))

  defp read_wallet_again?(c, wallet, kind, id) do
    case {kind, kept(c, kind, id)} do
      {_, nil} -> true
      {_, {_, :settled, _}} -> false
      {_, {^wallet, _, _}} -> true
      {:listing, {_, st, _}} -> st == :live
      {:bid, _} -> false
    end
  end

  defp call_read(key) do
    GenServer.call(__MODULE__, {:read, key}, @read_timeout)
  catch
    :exit, {:timeout, _} -> {:error, :chain_unavailable}
  end

  @impl Regents.Chain.Refresh
  def refresh(cid) do
    case Deployment.current() do
      {:ok, %{chain_id: ^cid}} -> GenServer.cast(__MODULE__, :refresh)
      _ -> :ok
    end
  end

  def kept(contract, kind, id) do
    case :ets.lookup(@table, {contract, kind, id}) do
      [{_, owner, st, rec}] -> {owner, st, rec}
      [] -> nil
    end
  end

  def keep(contract, book) do
    rows =
      for {kind, owner, recs} <- [{:listing, :seller, book.listings}, {:bid, :bidder, book.bids}],
          rec <- recs,
          do: {{contract, kind, rec.id}, Map.fetch!(rec, owner), state(rec, book.now), rec}

    :ets.insert(@table, rows)
    :ok
  end

  def settled(c, kind, w),
    do: :ets.select(@table, [{{{c, kind, :_}, w, :settled, :"$1"}, [], [:"$1"]}])

  def bought(c, w) do
    :ets.select(@table, [
      {{{c, :listing, :_}, :_, :settled, %{filled: :"$1"}}, [{:>, :"$1", 0}], [:"$_"]},
      {{{c, :listing, :_}, :"$2", :closed, %{filled: :"$1"}},
       [{:>, :"$1", 0}, {:"=/=", :"$2", w}], [:"$_"]}
    ])
    |> Enum.map(&elem(&1, 3))
  end

  def reading(book, m) do
    spot =
      case Quote.spot(book),
        do: (
          {:ok, s} -> s
          _ -> nil
        )

    offered = Terms.expiries(book.now)

    ls =
      book.listings
      |> Enum.filter(&(Terms.stage(&1, book.now) == :open and on_offer?(&1, offered, book.unit)))
      |> Enum.sort_by(&Terms.for_buyers/1)

    bs =
      book.bids
      |> Enum.filter(
        &(Terms.bid_stage(&1, book.now) == :open and on_offer?(&1, offered, book.unit))
      )
      |> Enum.sort_by(&Terms.for_sellers(&1, spot))

    Map.merge(book, %{
      market: m,
      read_at: DateTime.utc_now(),
      listings: shown(ls),
      listings_total: length(ls),
      bids: shown(bs),
      bids_total: length(bs)
    })
  end

  defp on_offer?(rec, offered, unit), do: rec.expiry in offered and not Terms.dust?(rec, unit)

  defp shown(recs),
    do: recs |> Enum.chunk_by(& &1.expiry) |> Enum.flat_map(&Enum.take(&1, @shown))

  @impl GenServer
  def init(:ok) do
    :ets.new(@table, [:named_table, :ordered_set, :public, read_concurrency: true])
    {:ok, %{kept: %{}, taking: %{}, waiting: %{}}}
  end

  @impl GenServer
  def handle_cast(:refresh, st) do
    gap = Regents.Chain.Refresh.gap_s() * 1_000

    {:noreply,
     %{
       st
       | kept: Map.new(st.kept, fn {k, {r, at, until}} -> {k, {r, at, min(until, at + gap)}} end)
     }}
  end

  def handle_cast({:expire, sym}, st),
    do: {:noreply, %{st | kept: drop_market(st.kept, sym), taking: drop_market(st.taking, sym)}}

  defp drop_market(map, sym), do: Map.reject(map, fn {k, _} -> market_key(k) == sym end)
  defp market_key({sym, _, _}), do: sym
  defp market_key(sym), do: sym

  @impl GenServer
  def handle_call({:read, key}, from, st) do
    case st.kept do
      %{^key => {r, _, until}} when until > 0 ->
        if until > now_ms(), do: {:reply, {:ok, r}, st}, else: {:noreply, wait(st, key, from)}

      _ ->
        {:noreply, wait(st, key, from)}
    end
  end

  @impl GenServer
  def handle_info({ref, res}, st) when is_map_key(st.waiting, ref) do
    Process.demonitor(ref, [:flush])
    {:noreply, taken(st, ref, res)}
  end

  def handle_info({:DOWN, ref, :process, _, _}, st) when is_map_key(st.waiting, ref),
    do: {:noreply, taken(st, ref, {:error, :chain_unavailable})}

  def handle_info(_, st), do: {:noreply, st}

  defp wait(st, key, from) do
    ref =
      st.taking[key] ||
        Task.Supervisor.async_nolink(Regents.Autolaunch.TaskSupervisor, fn -> take(key) end).ref

    %{
      st
      | taking: Map.put(st.taking, key, ref),
        waiting: Map.update(st.waiting, ref, [from], &[from | &1])
    }
  end

  defp taken(st, ref, res) do
    {waiting, others} = Map.pop(st.waiting, ref)
    key = Enum.find_value(st.taking, fn {k, r} -> r == ref && k end)
    {ans, kept} = store_result(st.kept, key, res)
    Enum.each(waiting, &GenServer.reply(&1, ans))
    %{st | kept: kept, taking: Map.delete(st.taking, key), waiting: others}
  end

  defp store_result(kept, key, {:ok, r}) do
    at = now_ms()

    next =
      if key,
        do:
          kept
          |> Map.reject(fn {_, {_, _, u}} -> u <= at end)
          |> Map.put(key, {r, at, at + lifetime(r)}),
        else: kept

    {{:ok, r}, next}
  end

  defp store_result(kept, _, {:error, _} = err), do: {err, kept}

  defp lifetime(%{record: %{expiry: exp}, now: now}) when exp > now,
    do: min(@kept_ms, (exp - now) * 1_000)

  defp lifetime(_), do: @kept_ms

  defp take({sym, kind, id}) do
    with {:ok, cfg} <- Deployment.current(),
         {:ok, %{contract: c} = m} <- Deployment.market(sym),
         {:ok, blk, opts} <- Chain.latest(cfg.lab),
         {:ok, rec} <-
           if(kind == :listing,
             do: Chain.listing(m, id, blk, opts),
             else: Chain.bid(m, id, blk, opts)
           ) do
      many = if kind == :listing, do: :listings, else: :bids
      keep(c, Map.put(%{listings: [], bids: [], now: blk.timestamp}, many, [rec]))
      {:ok, %{record: rec, now: blk.timestamp, read_at: DateTime.utc_now()}}
    end
  end

  defp take(sym) do
    with {:ok, cfg} <- Deployment.current(),
         {:ok, %{contract: c} = m} <- Deployment.market(sym),
         {:ok, blk, opts} <- Chain.latest(cfg.lab),
         offered = Terms.expiries(blk.timestamp),
         {:ok, book} <- Chain.book(m, blk, opts, &read_again?(c, offered, &1, &2)) do
      keep(c, book)
      {:ok, reading(book, m)}
    end
  end

  defp read_again?(c, offered, kind, id) do
    case kept(c, kind, id) do
      nil -> true
      {_, st, rec} -> st == :live and rec.expiry in offered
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
