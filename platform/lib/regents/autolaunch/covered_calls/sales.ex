defmodule Regents.Autolaunch.CoveredCalls.Sales do
  @moduledoc false
  use Oban.Worker,
    queue: :autolaunch_chain,
    max_attempts: 20,
    unique: [keys: [:contract], period: :infinity, states: :incomplete]

  require Ash.Query
  require Logger
  alias RegentChain.{Address, Event}
  alias Regents.Account.Actors.System
  alias Regents.Autolaunch.Chain.{LogScanner, Rpc}
  alias Regents.Autolaunch.CoveredCalls
  alias Regents.Autolaunch.CoveredCalls.{Chain, Cursor, Deployment}
  alias Regents.Repo

  @actor %System{}
  @reread 300
  @stretch 10_000
  @events %{
    "Filled(uint256,address,uint256,uint256,uint256)" => :filled,
    "SoldToBid(uint256,uint256,address,uint256,uint256,uint256)" => :sold_to_bid
  }
  @unavailable ~w[chain_unavailable invalid_chain_response invalid_block_header wrong_chain
    history_unavailable headers_unavailable head_moved]a

  def jobs do
    case Deployment.current() do
      {:ok, cfg} -> Enum.map(cfg.markets, &new(%{contract: &1.contract}))
      {:error, _} -> []
    end
  end

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"contract" => contract}}) do
    with {:ok, cfg} <- Deployment.current(),
         %{} = m <-
           Enum.find(cfg.markets, &(&1.contract == contract)) || {:error, :unknown_market} do
      m |> read(cfg.lab) |> next(m)
    else
      {:error, r} -> {:cancel, r}
    end
  end

  @impl Oban.Worker
  def backoff(%Oban.Job{}), do: 60
  defp next({:ok, :behind}, _), do: {:snooze, 1}
  defp next({:ok, :caught_up}, _), do: {:snooze, 300}

  defp next({:error, r}, m) when r in @unavailable do
    Logger.warning(
      "Covered-call sales on #{m.contract} not read (#{r}); reading again in a minute"
    )

    {:snooze, 60}
  end

  defp next({:error, r}, _), do: {:error, r}

  defp read(m, lab) do
    with {:ok, cur} <- CoveredCalls.covered_call_cursor(m.chain_id, m.contract, actor: @actor),
         {:ok, head, opts} <- Chain.latest(lab) do
      res = with {:ok, cur} <- opened(cur, m, head, opts), do: pass(cur, m, head, opts)
      lag(m, head)
      res
    end
  end

  defp opened(nil, m, head, opts) do
    with {:ok, blk} <- Rpc.deployment_block(m.contract, head.number, opts),
         do:
           CoveredCalls.open_covered_call_cursor(
             %{chain_id: m.chain_id, contract: m.contract, next_block: blk},
             actor: @actor
           )
  end

  defp opened(cur, _, _, _), do: {:ok, cur}
  defp pass(%{next_block: n}, _, %{number: h}, _) when n > h, do: {:ok, :caught_up}

  defp pass(cur, m, head, opts) do
    {from, to} =
      {max(cur.next_block - @reread, 0),
       min(head.number, max(cur.next_block - @reread, 0) + @stretch - 1)}

    topics = Map.new(@events, fn {sig, ev} -> {Event.topic0(sig), ev} end)

    with {:ok, logs} <- Rpc.logs(m.contract, [Map.keys(topics)], from, to, opts),
         {read, unread} = decode(logs, m, topics, cur.next_block),
         {:ok, hs} <-
           LogScanner.read_each(
             Enum.map(read, & &1.block_number),
             &numbered_header(&1, opts),
             15_000,
             :headers_unavailable
           ),
         {:ok, read} <- LogScanner.map_ok(read, &placed(&1, hs)),
         txs = read |> Enum.map(& &1.transaction_hash) |> Enum.uniq(),
         {:ok, saved} <-
           CoveredCalls.seen_covered_call_sales(
             m.chain_id,
             m.contract,
             from,
             cur.next_block - 1,
             txs,
             actor: @actor
           ),
         {fresh, moved} = compare(read, saved, from, to - @reread),
         {:ok, fresh} <- counterparties(fresh, m, head, opts),
         {:ok, cur} <- commit(cur, fresh, to, head) do
      Enum.each(unread, &Logger.warning/1)

      for tx <- moved do
        Logger.warning(
          "Covered-call sales on #{m.contract} in transaction #{tx} no longer match the chain; the sales saved first are kept"
        )
      end

      {:ok, if(cur.next_block > head.number, do: :caught_up, else: :behind)}
    else
      :superseded -> {:ok, :behind}
      err -> err
    end
  end

  defp decode(logs, m, topics, next) do
    dec = Enum.map(logs, &{&1, decoded(&1, m, topics)})
    sales = for {_, {:ok, s}} <- dec, do: s

    unread =
      for {log, :error} <- dec, new?(log, next) do
        tx = if is_binary(log["transactionHash"]), do: log["transactionHash"], else: "unknown"

        "Covered-call log on #{m.contract} in transaction #{tx} skipped: it does not read as a sale"
      end

    {sales, unread}
  end

  defp new?(%{"blockNumber" => n}, next) do
    case LogScanner.quantity(n) do
      {:ok, blk} -> blk >= next
      _ -> true
    end
  end

  defp new?(_, _), do: true

  defp numbered_header(num, opts) do
    with {:ok, %{hash: h, timestamp: s}} <- LogScanner.header(num, opts),
         {:ok, at} <- DateTime.from_unix(s),
         do: {:ok, {num, %{hash: h, at: at}}}
  end

  defp placed(sale, hs) do
    %{hash: h, at: at} = hs[sale.block_number]

    if sale.block_hash == h,
      do: {:ok, Map.put(sale, :occurred_at, at)},
      else: {:error, :head_moved}
  end

  defp compare(read, saved, from, last) do
    {saved_g, read_g} =
      {Enum.group_by(saved, & &1.transaction_hash), Enum.group_by(read, & &1.transaction_hash)}

    fresh = Enum.reject(read, &Map.has_key?(saved_g, &1.transaction_hash))

    moved =
      for {tx, [%{block_number: blk} | _] = rows} <- saved_g,
          from <= blk and blk <= last,
          facts(rows) != facts(Map.get(read_g, tx, [])),
          do: tx

    {fresh, Enum.sort(moved)}
  end

  defp facts(sales) do
    sales
    |> Enum.map(fn s ->
      side = if s.event == :filled, do: s.buyer, else: s.seller

      {s.log_index, s.block_number, s.block_hash, s.event, s.listing_id, s.bid_id, side,
       Decimal.to_integer(s.amount), Decimal.to_integer(s.premium), Decimal.to_integer(s.fee)}
    end)
    |> Enum.sort()
  end

  defp decoded(%{} = log, m, topics) do
    with false <- log["removed"],
         true <- Address.equal?(log["address"], m.contract),
         {:ok, num} <- LogScanner.quantity(log["blockNumber"]),
         {:ok, idx} <- LogScanner.quantity(log["logIndex"]),
         true <- Rpc.valid_hash?(log["transactionHash"]) and Rpc.valid_hash?(log["blockHash"]),
         [t | ix] when is_binary(t) <- log["topics"],
         {:ok, ev} <- Map.fetch(topics, String.downcase(t)),
         {:ok, sides} <- sides(ev, ix),
         {:ok, [amt, prem, fee]} <- LogScanner.words(log["data"]) do
      {:ok,
       Map.merge(
         %{
           chain_id: m.chain_id,
           contract: m.contract,
           stock: m.stock,
           event: ev,
           transaction_hash: String.downcase(log["transactionHash"]),
           log_index: idx,
           block_number: num,
           block_hash: String.downcase(log["blockHash"]),
           amount: Decimal.new(amt),
           premium: Decimal.new(prem),
           fee: Decimal.new(fee)
         },
         sides
       )}
    else
      _ -> :error
    end
  end

  defp decoded(_, _, _), do: :error

  defp sides(:filled, [l, b]) do
    with {:ok, [l, b]} <- topic_words([l, b]),
         true <- l > 0,
         {:ok, b} <- Event.address(b),
         do: {:ok, %{listing_id: l, bid_id: nil, buyer: b}}
  end

  defp sides(:sold_to_bid, [b, l, s]) do
    with {:ok, [b, l, s]} <- topic_words([b, l, s]),
         true <- b > 0 and l > 0,
         {:ok, s} <- Event.address(s),
         do: {:ok, %{listing_id: l, bid_id: b, seller: s}}
  end

  defp sides(_, _), do: :error

  defp topic_words(ts) do
    LogScanner.map_ok(ts, fn
      "0x" <> w when byte_size(w) == 64 ->
        with {:ok, <<v::256>>} <- Base.decode16(w, case: :mixed), do: {:ok, v}

      _ ->
        :error
    end)
  end

  defp counterparties(sales, m, head, opts) do
    ls = for %{event: :filled, listing_id: id} <- sales, uniq: true, do: id
    bs = for %{event: :sold_to_bid, bid_id: id} <- sales, uniq: true, do: id

    with {:ok, ls} <- Chain.records(m, :listing, ls, head, opts),
         {:ok, bs} <- Chain.records(m, :bid, bs, head, opts) do
      {sellers, bidders} = {Map.new(ls, &{&1.id, &1.seller}), Map.new(bs, &{&1.id, &1.bidder})}

      {:ok,
       Enum.map(sales, fn
         %{event: :filled} = s -> Map.put(s, :seller, sellers[s.listing_id])
         %{event: :sold_to_bid} = s -> Map.put(s, :buyer, bidders[s.bid_id])
       end)}
    end
  end

  defp commit(cur, sales, to, head) do
    Repo.transaction(fn ->
      params = %{
        from: cur.next_block,
        next_block: to + 1,
        head_block: head.number,
        head_block_hash: head.hash,
        observed_at: DateTime.utc_now()
      }

      with :ok <- record(sales),
           {:ok, cur} <- CoveredCalls.advance_covered_call_cursor(cur, params, actor: @actor) do
        cur
      else
        {:error, err} -> Repo.rollback(err)
      end
    end)
    |> case do
      {:ok, cur} ->
        {:ok, cur}

      {:error, err} ->
        if Enum.any?(
             Ash.Error.to_error_class(err).errors,
             &match?(%Ash.Error.Changes.StaleRecord{}, &1)
           ),
           do: :superseded,
           else: {:error, err}
    end
  end

  defp record(sales) do
    Enum.reduce_while(sales, :ok, fn s, :ok ->
      case CoveredCalls.record_covered_call_sale(s, actor: @actor) do
        {:ok, _} -> {:cont, :ok}
        err -> {:halt, err}
      end
    end)
  end

  defp lag(m, head) do
    least =
      Cursor |> Ash.Query.filter(chain_id == ^m.chain_id) |> Ash.min!(:next_block, actor: @actor)

    if least,
      do: LogScanner.emit_lag(:covered_call_sales, m.chain_id, max(head.number - (least - 1), 0))
  end
end
