defmodule Regents.Autolaunch.AuctionActivity do
  @moduledoc false
  use Oban.Worker,
    queue: :autolaunch_chain,
    max_attempts: 20,
    unique: [keys: [:auction_id], period: :infinity, states: :incomplete]

  @behaviour Regents.Chain.Refresh
  import Ecto.Query
  require Ash.Query
  require Logger
  alias RegentChain.Address
  alias Regents.Account.Actors.System
  alias Regents.Autolaunch.Chain.{LogScanner, Rpc}

  alias Regents.Autolaunch.{
    Auction,
    AuctionPricePoint,
    Bid,
    BidActivity,
    BidPrice,
    BidSettlement,
    LabAbi,
    LaunchChain
  }

  alias Regents.Chain.Refresh, as: ChainRefresh
  alias Regents.Repo

  @actor %System{}
  @unavailable ~w[chain_unavailable invalid_chain_response invalid_block_header wrong_chain
    logs_unavailable header_unavailable headers_unavailable history_unavailable sold_unavailable
    head_moved]a
  @bid "BidSubmitted(uint256,address,uint256,uint128)"
  @checkpoint "CheckpointUpdated(uint256,uint256,uint24)"
  @price "ClearingPriceUpdated(uint256,uint256)"
  @exited "BidExited(uint256,address,uint256,uint256)"
  @claimed "TokensClaimed(uint256,address,uint256)"
  @adapter_bid "StockBidPlaced(address,address,uint256,uint256,uint128,uint256)"
  @token_decimals 18
  @range 2_000

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"auction_id" => id}}) do
    case Ash.get(Auction, id, action: :activity, actor: @actor, not_found_error?: false) do
      {:ok, nil} -> {:cancel, :not_listed}
      {:ok, auction} -> auction |> read() |> next(auction)
      {:error, err} -> {:error, err}
    end
  end

  @impl Oban.Worker
  def backoff(%Oban.Job{}), do: 60
  defp next({:ok, :behind}, _), do: {:snooze, 1}
  defp next({:ok, :caught_up}, %{state: s}) when s in [:graduated, :failed], do: {:snooze, 600}
  defp next({:ok, :caught_up}, _), do: {:snooze, 300}

  defp next({:error, r}, a) when r in @unavailable do
    Logger.warning("Bid activity for auction #{a.id} not read (#{r}); reading again in a minute")
    {:snooze, 60}
  end

  defp next({:error, :superseded}, _), do: {:snooze, 1}
  defp next({:error, r}, _), do: {:error, r}
  def jobs, do: Enum.map(LogScanner.listed_ids(Auction, :activity), &new(%{auction_id: &1.id}))

  @impl ChainRefresh
  def refresh(chain_id) do
    Auction
    |> Ash.Query.filter(chain_id == ^chain_id)
    |> LogScanner.refresh_listed(:activity, &new(%{auction_id: &1}))
  end

  defp read(a) do
    with {:ok, v} <- venue(a),
         {:ok, head} <- Rpc.latest_block(v.opts),
         {:ok, clk} <-
           if(v.chain == :base,
             do: {:ok, head.number},
             else: Regents.Autolaunch.Robinhood.BlockClock.read(head, v.opts)
           ),
         {:ok, start_blk} <- uint(a.auction_address, "startBlock()", head, v.opts),
         {:ok, end_blk} <- uint(a.auction_address, "endBlock()", head, v.opts),
         {:ok, first} <- first_block(a, v, head, start_blk),
         :ok <- LogScanner.cursor_valid(a.activity_next_block, a.activity_last_hash, head, v.opts),
         {:ok, last, logs} <- logs(a, v, first, min(first + @range - 1, head.number)),
         {:ok, hs} <- LogScanner.headers(logs, last, v.opts),
         {:ok, bids, pts, sets} <- events(a, v, logs, hs, first),
         {:ok, %{hash: cur_h}} <- LogScanner.header(head.number, v.opts),
         :ok <- if(cur_h == head.hash, do: :ok, else: {:error, :head_moved}),
         {:ok, open} <- at(start_blk, clk, head, v),
         {:ok, ending} <- at(end_blk, clk, head, v) do
      a
      |> commit(
        first,
        last,
        hs[last].hash,
        {bids, pts, sets},
        {open, ending},
        rate(a, v.chain),
        last == head.number
      )
      |> indexed(a, bids, head.number - last)
    else
      {:error, :cursor_changed} -> invalidate(a)
      err -> err
    end
  end

  defp indexed(:ok, a, bids, behind) do
    LogScanner.emit_lag(:auction_activity, a.chain_id, behind)
    if behind == 0, do: LogScanner.emit_recorded(:bid, a.chain_id, bids, a.activity_next_block)
    {:ok, if(behind == 0, do: :caught_up, else: :behind)}
  end

  defp indexed(err, _, _, _), do: err

  defp venue(a) do
    with {:ok, v} <- LogScanner.venue(a, "auction activity"),
         {:ok, adapter} <- adapter(v.module, v.config, a) do
      {:ok, Map.put(v, :adapter, adapter)}
    else
      _ -> {:error, :chain_unavailable}
    end
  end

  defp adapter(Regents.Autolaunch.Lab, c, _), do: {:ok, c.addresses["bid_adapter"]}

  defp adapter(mod, c, %{contracts_version: ver}) do
    with {:ok, cs} <- mod.contracts(c, ver), do: {:ok, cs.bid_adapter}
  end

  defp at(blk, clk, %{number: made}, %{opts: opts}) when blk <= clk and blk <= made do
    with {:ok, %{timestamp: s}} <- LogScanner.header(blk, opts), do: {:ok, DateTime.from_unix!(s)}
  end

  defp at(blk, clk, head, v),
    do:
      {:ok,
       head.timestamp
       |> DateTime.from_unix!()
       |> DateTime.add(round(LaunchChain.seconds(v.chain, blk - clk)))}

  defp uint(addr, sig, head, opts), do: Rpc.call_uint(addr, LabAbi.selector(sig), head, opts)

  defp first_block(%{activity_next_block: n}, _, head, _) when is_integer(n),
    do: {:ok, min(n, head.number)}

  defp first_block(_, %{chain: :base}, head, start), do: {:ok, min(start, head.number)}

  defp first_block(a, v, head, _),
    do: Rpc.deployment_block(a.auction_address, head.number, v.opts)

  defp logs(a, v, first, last) do
    topics = Enum.map([@bid, @checkpoint, @price, @exited, @claimed], &LabAbi.topic/1)

    LogScanner.narrow_range(first, last, fn from, to ->
      range = %{fromBlock: LogScanner.hex(from), toBlock: LogScanner.hex(to)}
      bid_f = Map.merge(range, %{address: a.auction_address, topics: [topics]})

      fs =
        if v.adapter do
          [
            bid_f,
            Map.merge(range, %{
              address: v.adapter,
              topics: [LabAbi.topic(@adapter_bid), LogScanner.address_topic(a.auction_address)]
            })
          ]
        else
          [bid_f]
        end

      with {:ok, batches} <- LogScanner.map_ok(fs, &LogScanner.get_logs(&1, v.opts)),
           do: check_batch(List.flatten(batches), from, to)
    end)
  end

  defp check_batch(rows, f, t) when f < t,
    do: if(Enum.count_until(rows, 201) > 200, do: :narrow, else: {:ok, rows})

  defp check_batch(rows, _, _), do: {:ok, rows}

  defp events(a, v, logs, hs, first) do
    with {:ok, pos} <-
           logs
           |> Enum.filter(&Address.equal?(&1["address"], a.auction_address))
           |> LogScanner.map_ok(&positioned(&1, hs)),
         {:ok, pt} <- Regents.Autolaunch.latest_price_point_before(a.id, first, actor: @actor),
         {:ok, _clk, {bids, pts, sets}} <-
           read_events(pos, pt && pt.clock_block, &event(a, v, logs, hs, &1, &2, &3)),
         {:ok, pts} <- with_sold(pts, a, hs, v.opts),
         do: {:ok, bids, pts, sets}
  end

  defp positioned(log, hs) do
    with {:ok, n, i, _} <- LogScanner.log_position(log, hs, :invalid_bid_event),
         do: {:ok, {{n, i}, log}}
  end

  defp read_events(pos, clk, read) do
    pos
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.reduce_while({:ok, clk, {[], [], []}}, fn {p, log}, {:ok, c, {bs, ps, ss}} ->
      case read.(p, log, c) do
        {:point, pt} -> {:cont, {:ok, pt.clock_block, {bs, [pt | ps], ss}}}
        {:bid, b} -> {:cont, {:ok, c, {[b | bs], ps, ss}}}
        {:settlement, s} -> {:cont, {:ok, c, {bs, ps, [s | ss]}}}
        err -> {:halt, err}
      end
    end)
  end

  defp event(a, v, logs, hs, {n, i}, log, clk) do
    [cp, pr, bd, ex, cl] =
      Enum.map([@checkpoint, @price, @bid, @exited, @claimed], &LabAbi.topic/1)

    case {log["topics"], LogScanner.words(log["data"])} do
      {[^cp], {:ok, [at, clearing, _]}} ->
        {:point, point(a, n, i, at, clearing)}

      {[^pr], {:ok, [at, clearing]}} ->
        {:point, point(a, n, i, at, clearing)}

      {[^bd, id, owner], {:ok, [mp, atomic]}} when is_integer(clk) ->
        decode_bid(a, v, logs, hs, {n, i}, log, clk, {id, owner, mp, atomic})

      {[^ex, id, owner], {:ok, [filled, refunded]}} ->
        settlement(a, hs, {n, i}, log, {id, owner}, %{
          kind: :exit,
          currency: Decimal.new(Rpc.format_units(refunded, a.quote_token_decimals)),
          tokens: Decimal.new(Rpc.format_units(filled, @token_decimals))
        })

      {[^cl, id, owner], {:ok, [toks]}} ->
        settlement(a, hs, {n, i}, log, {id, owner}, %{
          kind: :claim,
          currency: nil,
          tokens: Decimal.new(Rpc.format_units(toks, @token_decimals))
        })

      _ ->
        {:error, :invalid_bid_event}
    end
  end

  defp decode_bid(a, v, logs, hs, {n, i}, log, clk, {id, owner, mp, atomic}) do
    with {:ok, bid_id} <- LogScanner.quantity(id),
         {:ok, bidder} <- topic_address(owner) do
      amt = Decimal.new(Rpc.format_units(atomic, a.quote_token_decimals))
      {shown, sym} = display(a, v, log, id, logs, amt)

      {:bid,
       Map.merge(log_base(a.id, bid_id, hs, n, i, log), %{
         bidder: bidder,
         clock_block: clk,
         amount: amt,
         display_amount: shown,
         display_symbol: sym,
         max_price: price(mp, a)
       })}
    end
  end

  defp settlement(a, hs, {n, i}, log, {id, owner}, amounts) do
    with {:ok, bid_id} <- LogScanner.quantity(id),
         {:ok, own} <- topic_address(owner),
         do:
           {:settlement,
            Map.merge(amounts, Map.put(log_base(a.id, bid_id, hs, n, i, log), :owner, own))}
  end

  defp log_base(aid, bid_id, hs, n, i, log) do
    %{
      auction_id: aid,
      bid_id: Integer.to_string(bid_id),
      transaction_hash: log["transactionHash"],
      block_hash: hs[n].hash,
      block_number: n,
      log_index: i,
      occurred_at: DateTime.from_unix!(hs[n].timestamp)
    }
  end

  defp with_sold(pts, a, hs, opts) do
    read = fn n ->
      with {:ok, r} <- uint(a.auction_address, "currencyRaised()", hs[n], opts), do: {:ok, {n, r}}
    end

    with {:ok, sold} <-
           LogScanner.read_each(Enum.map(pts, & &1.block_number), read, 15_000, :sold_unavailable) do
      {:ok,
       Enum.map(
         pts,
         &Map.put(
           &1,
           :sold,
           Decimal.new(Rpc.format_units(sold[&1.block_number], a.quote_token_decimals))
         )
       )}
    end
  end

  defp point(a, n, i, at, cl),
    do: %{
      auction_id: a.id,
      block_number: n,
      log_index: i,
      clock_block: at,
      clearing_price: price(cl, a)
    }

  defp price(q96, a),
    do: Decimal.new(BidPrice.decimal(q96, a.quote_token_decimals), max_digits: :infinity)

  defp display(a, v, bid, id, logs, amt) do
    topics = [
      LabAbi.topic(@adapter_bid),
      LogScanner.address_topic(a.auction_address),
      Enum.at(bid["topics"], 2),
      id
    ]

    ev =
      Enum.find(logs, fn l ->
        Address.equal?(l["address"], v.adapter) and l["transactionHash"] == bid["transactionHash"] and
          l["blockHash"] == bid["blockHash"] and l["removed"] == false and l["topics"] == topics
      end)

    case ev do
      %{"data" => "0x" <> <<spent::binary-size(64), _::binary-size(128)>>} ->
        {Decimal.new(Rpc.format_units(String.to_integer(spent, 16), 6)),
         if(v.chain == :base, do: "USDC", else: "USDG")}

      _ ->
        {amt, a.quote_token_symbol}
    end
  end

  defp rate(%{quote_token_symbol: "REGENT"}, _),
    do: Regents.Autolaunch.Stocks.MarketData.regent_price()

  defp rate(a, chain),
    do: Regents.Autolaunch.Stocks.MarketData.stock_price(chain, a.quote_token_symbol)

  defp commit(a, first, last, hash, {bids, pts, sets}, {open, ending}, rate, complete?) do
    Repo.transaction(fn ->
      cur = locked(a)

      for res <- [BidActivity, AuctionPricePoint, BidSettlement],
          do: LogScanner.purge(res, :auction_id, a.id, first)

      LogScanner.bulk_record!(bids, BidActivity)
      LogScanner.bulk_record!(pts, AuctionPricePoint)
      LogScanner.bulk_record!(sets, BidSettlement)
      record_positions(a)

      total =
        BidActivity
        |> Ash.Query.for_read(:projection, %{}, actor: @actor)
        |> Ash.Query.filter(auction_id == ^a.id)
        |> Ash.sum!(:amount) || Decimal.new(0)

      Ash.update!(
        cur,
        Map.merge(volume(total, rate, complete?), %{
          activity_next_block: last + 1,
          activity_last_hash: hash,
          opened_at: open,
          estimated_end_at: ending,
          events_changed: new_events?(cur, bids ++ pts ++ sets)
        }),
        actor: @actor,
        action: :refresh_activity,
        return_notifications?: true
      )
    end)
    |> LogScanner.notified(:ok)
  end

  defp volume(_, _, false), do: %{}
  defp volume(t, nil, true), do: %{bid_volume: t, bid_volume_usd: nil}
  defp volume(t, r, true), do: %{bid_volume: t, bid_volume_usd: Decimal.mult(t, r)}
  defp new_events?(%{activity_next_block: nil}, evs), do: evs != []

  defp new_events?(%{activity_next_block: next}, evs),
    do: Enum.any?(evs, &(&1.block_number >= next))

  defp record_positions(a) do
    unless Regents.Autolaunch.Robinhood.Lab.chain?(a.chain_id) do
      saved =
        from b in Bid,
          where: b.auction_id == ^a.id and not is_nil(b.onchain_bid_id),
          select: b.onchain_bid_id

      # Anti-join subquery over indexed chain tables inside the indexer transaction; writes go through Ash.bulk_create!.
      from(x in BidActivity, where: x.auction_id == ^a.id and x.bid_id not in subquery(saved))
      |> Repo.all(prefix: AshPostgres.DataLayer.Info.schema(BidActivity))
      |> Enum.map(
        &%{
          bid_id: Regents.Autolaunch.LabProjection.bid_identity(a.auction_address, &1.bid_id),
          auction_id: a.id,
          owner_address: &1.bidder,
          amount: Decimal.to_string(&1.amount, :normal),
          max_price: Decimal.to_string(&1.max_price, :normal),
          auction_address: a.auction_address,
          onchain_bid_id: &1.bid_id
        }
      )
      |> Ash.bulk_create!(Bid, :record_from_chain, actor: @actor, return_errors?: true)
    end
  end

  defp invalidate(a) do
    Repo.transaction(fn ->
      cur = locked(a)

      for res <- [BidActivity, AuctionPricePoint, BidSettlement],
          do: LogScanner.purge(res, :auction_id, a.id, nil)

      Ash.update!(
        cur,
        %{
          activity_next_block: nil,
          activity_last_hash: nil,
          bid_volume: nil,
          bid_volume_usd: nil,
          estimated_end_at: nil,
          events_changed: true
        },
        actor: @actor,
        action: :refresh_activity,
        return_notifications?: true
      )
    end)
    |> LogScanner.notified({:ok, :behind})
  end

  defp locked(a) do
    cur =
      Auction
      |> Ash.Query.for_read(
        :by_chain_address,
        %{chain_id: a.chain_id, auction_address: a.auction_address},
        actor: @actor
      )
      |> Ash.Query.lock(:for_update)
      |> Ash.read_one!()

    if cur.activity_next_block != a.activity_next_block, do: Repo.rollback(:superseded), else: cur
  end

  defp topic_address(t) do
    case LogScanner.topic_address(t) do
      {:ok, addr} -> {:ok, addr}
      :error -> {:error, :invalid_bid_event}
    end
  end
end
