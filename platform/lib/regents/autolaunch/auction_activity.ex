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
    ChainWatch,
    LabAbi,
    LaunchChain
  }

  alias Regents.Chain.Refresh, as: ChainRefresh
  alias Regents.Repo

  @actor %System{}
  @unavailable [
    :chain_unavailable,
    :invalid_chain_response,
    :invalid_block_header,
    :wrong_chain,
    :logs_unavailable,
    :header_unavailable,
    :headers_unavailable,
    :history_unavailable,
    :sold_unavailable,
    :head_moved
  ]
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
      {:error, error} -> {:error, error}
    end
  end

  @impl Oban.Worker
  def backoff(%Oban.Job{}), do: 60

  defp next({:ok, :behind}, _), do: {:snooze, 1}
  defp next({:ok, :caught_up}, %{state: s}) when s in [:graduated, :failed], do: {:snooze, 600}
  defp next({:ok, :caught_up}, _), do: {:snooze, 300}

  defp next({:error, reason}, auction) when reason in @unavailable do
    Logger.warning(
      "Bid activity for auction #{auction.id} not read (#{reason}); reading again in a minute"
    )

    {:snooze, 60}
  end

  defp next({:error, :superseded}, _), do: {:snooze, 1}
  defp next({:error, reason}, _), do: {:error, reason}

  def jobs, do: Enum.map(listed(), &new(%{auction_id: &1.id}))

  @impl ChainRefresh
  def refresh(chain_id) do
    if not Regents.Autolaunch.Prelaunch.read_only?() do
      Auction
      |> Ash.Query.filter(chain_id == ^chain_id)
      |> listed()
      |> Enum.each(&ChainWatch.soon(new(%{auction_id: &1.id})))
    end

    :ok
  end

  defp listed(query \\ Auction) do
    query
    |> Ash.Query.for_read(:activity, %{}, actor: @actor)
    |> Ash.Query.select([:id])
    |> Ash.read!()
  end

  defp read(auction) do
    with {:ok, venue} <- venue(auction),
         {:ok, head} <- Rpc.latest_block(venue.opts),
         {:ok, clock} <-
           if(venue.chain == :base,
             do: {:ok, head.number},
             else: Regents.Autolaunch.Robinhood.BlockClock.read(head, venue.opts)
           ),
         {:ok, start_block} <- uint(auction.auction_address, "startBlock()", head, venue.opts),
         {:ok, end_block} <- uint(auction.auction_address, "endBlock()", head, venue.opts),
         {:ok, first} <- first_block(auction, venue, head, start_block),
         :ok <-
           LogScanner.cursor_valid(
             auction.activity_next_block,
             auction.activity_last_hash,
             head,
             venue.opts
           ),
         {:ok, last, logs} <- logs(auction, venue, first, min(first + @range - 1, head.number)),
         {:ok, headers} <- LogScanner.headers(logs, last, venue.opts),
         {:ok, bids, points, settlements} <- events(auction, venue, logs, headers, first),
         {:ok, %{hash: current_hash}} <- LogScanner.header(head.number, venue.opts),
         :ok <- if(current_hash == head.hash, do: :ok, else: {:error, :head_moved}),
         {:ok, opening} <- at(start_block, clock, head, venue),
         {:ok, ending} <- at(end_block, clock, head, venue) do
      auction
      |> commit(
        first,
        last,
        headers[last].hash,
        {bids, points, settlements},
        {opening, ending},
        rate(auction, venue.chain),
        last == head.number
      )
      |> indexed(auction, bids, head.number - last)
    else
      {:error, :cursor_changed} -> invalidate(auction)
      {:error, reason} -> {:error, reason}
    end
  end

  defp indexed(:ok, auction, bids, behind) do
    LogScanner.emit_lag(:auction_activity, auction.chain_id, behind)

    if behind == 0,
      do: LogScanner.emit_recorded(:bid, auction.chain_id, bids, auction.activity_next_block)

    {:ok, if(behind == 0, do: :caught_up, else: :behind)}
  end

  defp indexed(error, _, _, _), do: error

  defp venue(auction) do
    with {:ok, v} <- LogScanner.venue(auction, "auction activity"),
         {:ok, adapter} <- adapter(v.module, v.config, auction) do
      {:ok, Map.put(v, :adapter, adapter)}
    else
      _ -> {:error, :chain_unavailable}
    end
  end

  defp adapter(Regents.Autolaunch.Lab, config, _), do: {:ok, config.addresses["bid_adapter"]}

  defp adapter(module, config, %{contracts_version: version}) do
    with {:ok, contracts} <- module.contracts(config, version), do: {:ok, contracts.bid_adapter}
  end

  defp at(block, clock, %{number: made}, %{opts: opts}) when block <= clock and block <= made do
    with {:ok, %{timestamp: seconds}} <- LogScanner.header(block, opts),
         do: {:ok, DateTime.from_unix!(seconds)}
  end

  defp at(block, clock, head, venue) do
    estimate = round(LaunchChain.seconds(venue.chain, block - clock))
    {:ok, head.timestamp |> DateTime.from_unix!() |> DateTime.add(estimate)}
  end

  defp uint(address, sig, head, opts),
    do: Rpc.call_uint(address, LabAbi.selector(sig), head, opts)

  defp first_block(%{activity_next_block: next}, _, head, _) when is_integer(next),
    do: {:ok, min(next, head.number)}

  defp first_block(_, %{chain: :base}, head, start), do: {:ok, min(start, head.number)}

  defp first_block(auction, venue, head, _),
    do: Rpc.deployment_block(auction.auction_address, head.number, venue.opts)

  defp logs(auction, venue, first, last) do
    LogScanner.narrow_range(first, last, fn from, to ->
      range = %{fromBlock: LogScanner.hex(from), toBlock: LogScanner.hex(to)}
      topics = Enum.map([@bid, @checkpoint, @price, @exited, @claimed], &LabAbi.topic/1)
      bid_filter = Map.merge(range, %{address: auction.auction_address, topics: [topics]})

      filters =
        if venue.adapter do
          [
            bid_filter,
            Map.merge(range, %{
              address: venue.adapter,
              topics: [
                LabAbi.topic(@adapter_bid),
                LogScanner.address_topic(auction.auction_address)
              ]
            })
          ]
        else
          [bid_filter]
        end

      with {:ok, batches} <- LogScanner.map_ok(filters, &LogScanner.get_logs(&1, venue.opts)) do
        check_batch_size(List.flatten(batches), from, to)
      end
    end)
  end

  defp check_batch_size(rows, from, to) when from < to do
    if Enum.count_until(rows, 201) > 200, do: :narrow, else: {:ok, rows}
  end

  defp check_batch_size(rows, _from, _to), do: {:ok, rows}

  defp events(auction, venue, logs, headers, first) do
    with {:ok, positioned} <-
           logs
           |> Enum.filter(&Address.equal?(&1["address"], auction.auction_address))
           |> LogScanner.map_ok(&positioned(&1, headers)),
         {:ok, point} <-
           Regents.Autolaunch.latest_price_point_before(auction.id, first, actor: @actor),
         {:ok, _clock, {bids, points, settlements}} <-
           read_events(
             positioned,
             point && point.clock_block,
             &event(auction, venue, logs, headers, &1, &2, &3)
           ),
         {:ok, points} <- with_sold(points, auction, headers, venue.opts) do
      {:ok, bids, points, settlements}
    end
  end

  defp positioned(log, headers) do
    with {:ok, number, index, _header} <-
           LogScanner.log_position(log, headers, :invalid_bid_event),
         do: {:ok, {{number, index}, log}}
  end

  defp read_events(positioned, clock, read) do
    positioned
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.reduce_while({:ok, clock, {[], [], []}}, fn {pos, log}, {:ok, clk, {bs, ps, ss}} ->
      case read.(pos, log, clk) do
        {:point, p} -> {:cont, {:ok, p.clock_block, {bs, [p | ps], ss}}}
        {:bid, b} -> {:cont, {:ok, clk, {[b | bs], ps, ss}}}
        {:settlement, s} -> {:cont, {:ok, clk, {bs, ps, [s | ss]}}}
        error -> {:halt, error}
      end
    end)
  end

  defp event(auction, venue, logs, headers, {number, index}, log, clock) do
    [cp, pr, bd, ex, cl] =
      Enum.map([@checkpoint, @price, @bid, @exited, @claimed], &LabAbi.topic/1)

    case {log["topics"], LogScanner.words(log["data"])} do
      {[^cp], {:ok, [at, clearing, _]}} ->
        {:point, point(auction, number, index, at, clearing)}

      {[^pr], {:ok, [at, clearing]}} ->
        {:point, point(auction, number, index, at, clearing)}

      {[^bd, id, owner], {:ok, [max_price, atomic]}} when is_integer(clock) ->
        decode_bid(
          auction,
          venue,
          logs,
          headers,
          {number, index},
          log,
          clock,
          {id, owner, max_price, atomic}
        )

      {[^ex, id, owner], {:ok, [filled, refunded]}} ->
        settlement(auction, headers, {number, index}, log, {id, owner}, %{
          kind: :exit,
          currency: Decimal.new(Rpc.format_units(refunded, auction.quote_token_decimals)),
          tokens: Decimal.new(Rpc.format_units(filled, @token_decimals))
        })

      {[^cl, id, owner], {:ok, [tokens]}} ->
        settlement(auction, headers, {number, index}, log, {id, owner}, %{
          kind: :claim,
          currency: nil,
          tokens: Decimal.new(Rpc.format_units(tokens, @token_decimals))
        })

      _ ->
        {:error, :invalid_bid_event}
    end
  end

  defp decode_bid(
         auction,
         venue,
         logs,
         headers,
         {number, index},
         log,
         clock,
         {id, owner, max_price, atomic}
       ) do
    with {:ok, bid_id} <- LogScanner.quantity(id),
         {:ok, bidder} <- topic_address(owner) do
      amount = Decimal.new(Rpc.format_units(atomic, auction.quote_token_decimals))
      {shown, symbol} = display(auction, venue, log, id, logs, amount)

      {:bid,
       %{
         auction_id: auction.id,
         bid_id: Integer.to_string(bid_id),
         bidder: bidder,
         transaction_hash: log["transactionHash"],
         block_hash: headers[number].hash,
         block_number: number,
         log_index: index,
         clock_block: clock,
         occurred_at: DateTime.from_unix!(headers[number].timestamp),
         amount: amount,
         display_amount: shown,
         display_symbol: symbol,
         max_price: price(max_price, auction)
       }}
    end
  end

  defp settlement(auction, headers, {number, index}, log, {id, owner}, amounts) do
    with {:ok, bid_id} <- LogScanner.quantity(id),
         {:ok, owner} <- topic_address(owner) do
      {:settlement,
       Map.merge(amounts, %{
         auction_id: auction.id,
         bid_id: Integer.to_string(bid_id),
         owner: owner,
         transaction_hash: log["transactionHash"],
         block_hash: headers[number].hash,
         block_number: number,
         log_index: index,
         occurred_at: DateTime.from_unix!(headers[number].timestamp)
       })}
    end
  end

  defp with_sold(points, auction, headers, opts) do
    read = fn number ->
      with {:ok, raised} <-
             uint(auction.auction_address, "currencyRaised()", headers[number], opts),
           do: {:ok, {number, raised}}
    end

    with {:ok, sold} <-
           LogScanner.read_each(
             Enum.map(points, & &1.block_number),
             read,
             15_000,
             :sold_unavailable
           ) do
      {:ok,
       Enum.map(points, fn p ->
         raised = Rpc.format_units(sold[p.block_number], auction.quote_token_decimals)
         Map.put(p, :sold, Decimal.new(raised))
       end)}
    end
  end

  defp point(auction, number, index, at, clearing),
    do: %{
      auction_id: auction.id,
      block_number: number,
      log_index: index,
      clock_block: at,
      clearing_price: price(clearing, auction)
    }

  defp price(q96, auction),
    do: Decimal.new(BidPrice.decimal(q96, auction.quote_token_decimals), max_digits: :infinity)

  defp display(auction, venue, bid, id, logs, amount) do
    topics = [
      LabAbi.topic(@adapter_bid),
      LogScanner.address_topic(auction.auction_address),
      Enum.at(bid["topics"], 2),
      id
    ]

    event =
      Enum.find(logs, fn log ->
        Address.equal?(log["address"], venue.adapter) and
          log["transactionHash"] == bid["transactionHash"] and
          log["blockHash"] == bid["blockHash"] and log["removed"] == false and
          log["topics"] == topics
      end)

    case event do
      %{"data" => "0x" <> <<spent::binary-size(64), _::binary-size(128)>>} ->
        {Decimal.new(Rpc.format_units(String.to_integer(spent, 16), 6)),
         if(venue.chain == :base, do: "USDC", else: "USDG")}

      _ ->
        {amount, auction.quote_token_symbol}
    end
  end

  defp rate(%{quote_token_symbol: "REGENT"}, _),
    do: Regents.Autolaunch.Stocks.MarketData.regent_price()

  defp rate(auction, chain),
    do: Regents.Autolaunch.Stocks.MarketData.stock_price(chain, auction.quote_token_symbol)

  defp commit(
         auction,
         first,
         last,
         hash,
         {bids, points, settlements},
         {opening, ending},
         rate,
         complete?
       ) do
    Repo.transaction(fn ->
      current = locked(auction)

      for res <- [BidActivity, AuctionPricePoint, BidSettlement],
          do: purge(res, auction.id, first)

      Ash.bulk_create!(bids, BidActivity, :record, actor: @actor, return_errors?: true)
      Ash.bulk_create!(points, AuctionPricePoint, :record, actor: @actor, return_errors?: true)
      Ash.bulk_create!(settlements, BidSettlement, :record, actor: @actor, return_errors?: true)
      record_positions(auction)

      total =
        BidActivity
        |> Ash.Query.for_read(:projection, %{}, actor: @actor)
        |> Ash.Query.filter(auction_id == ^auction.id)
        |> Ash.sum!(:amount) || Decimal.new(0)

      Ash.update!(
        current,
        Map.merge(volume(total, rate, complete?), %{
          activity_next_block: last + 1,
          activity_last_hash: hash,
          opened_at: opening,
          estimated_end_at: ending,
          events_changed: new_events?(current, bids ++ points ++ settlements)
        }),
        actor: @actor,
        action: :refresh_activity,
        return_notifications?: true
      )
    end)
    |> LogScanner.notified(:ok)
  end

  defp volume(_, _, false), do: %{}
  defp volume(total, nil, true), do: %{bid_volume: total, bid_volume_usd: nil}

  defp volume(total, rate, true),
    do: %{bid_volume: total, bid_volume_usd: Decimal.mult(total, rate)}

  defp new_events?(%{activity_next_block: nil}, events), do: events != []

  defp new_events?(%{activity_next_block: next}, events),
    do: Enum.any?(events, &(&1.block_number >= next))

  defp record_positions(auction) do
    unless Regents.Autolaunch.Robinhood.Lab.chain?(auction.chain_id) do
      saved =
        from b in Bid,
          where: b.auction_id == ^auction.id and not is_nil(b.onchain_bid_id),
          select: b.onchain_bid_id

      # Anti-join subquery over indexed chain tables inside the indexer transaction; writes go through Ash.bulk_create!.
      from(a in BidActivity,
        where: a.auction_id == ^auction.id and a.bid_id not in subquery(saved)
      )
      |> Repo.all(prefix: AshPostgres.DataLayer.Info.schema(BidActivity))
      |> Enum.map(fn a ->
        %{
          bid_id:
            Regents.Autolaunch.LabProjection.bid_identity(auction.auction_address, a.bid_id),
          auction_id: auction.id,
          owner_address: a.bidder,
          amount: Decimal.to_string(a.amount, :normal),
          max_price: Decimal.to_string(a.max_price, :normal),
          auction_address: auction.auction_address,
          onchain_bid_id: a.bid_id
        }
      end)
      |> Ash.bulk_create!(Bid, :record_from_chain, actor: @actor, return_errors?: true)
    end
  end

  defp invalidate(auction) do
    Repo.transaction(fn ->
      current = locked(auction)
      for res <- [BidActivity, AuctionPricePoint, BidSettlement], do: purge(res, auction.id, nil)

      Ash.update!(
        current,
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

  defp purge(resource, auction_id, first) do
    q =
      resource
      |> Ash.Query.for_read(:projection, %{}, actor: @actor)
      |> Ash.Query.filter(auction_id == ^auction_id)

    q = if first, do: Ash.Query.filter(q, block_number >= ^first), else: q
    Ash.bulk_destroy!(q, :purge, %{}, actor: @actor, strategy: :atomic, return_errors?: true)
  end

  defp locked(auction) do
    current =
      Auction
      |> Ash.Query.for_read(
        :by_chain_address,
        %{chain_id: auction.chain_id, auction_address: auction.auction_address},
        actor: @actor
      )
      |> Ash.Query.lock(:for_update)
      |> Ash.read_one!()

    if current.activity_next_block != auction.activity_next_block, do: Repo.rollback(:superseded)
    current
  end

  defp topic_address(topic) do
    case LogScanner.topic_address(topic) do
      {:ok, addr} -> {:ok, addr}
      :error -> {:error, :invalid_bid_event}
    end
  end
end
