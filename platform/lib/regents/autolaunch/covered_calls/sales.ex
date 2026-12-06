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
  @unavailable [
    :chain_unavailable,
    :invalid_chain_response,
    :invalid_block_header,
    :wrong_chain,
    :history_unavailable,
    :headers_unavailable,
    :head_moved
  ]

  def jobs do
    case Deployment.current() do
      {:ok, config} -> Enum.map(config.markets, &new(%{contract: &1.contract}))
      {:error, _} -> []
    end
  end

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"contract" => contract}}) do
    with {:ok, config} <- Deployment.current(),
         %{} = market <-
           Enum.find(config.markets, &(&1.contract == contract)) || {:error, :unknown_market} do
      market |> read(config.lab) |> next(market)
    else
      {:error, reason} -> {:cancel, reason}
    end
  end

  @impl Oban.Worker
  def backoff(%Oban.Job{}), do: 60

  defp next({:ok, :behind}, _), do: {:snooze, 1}
  defp next({:ok, :caught_up}, _), do: {:snooze, 300}

  defp next({:error, reason}, market) when reason in @unavailable do
    Logger.warning(
      "Covered-call sales on #{market.contract} not read (#{reason}); reading again in a minute"
    )

    {:snooze, 60}
  end

  defp next({:error, reason}, _), do: {:error, reason}

  defp read(market, lab) do
    with {:ok, cursor} <-
           CoveredCalls.covered_call_cursor(market.chain_id, market.contract, actor: @actor),
         {:ok, head, opts} <- Chain.latest(lab) do
      result =
        with {:ok, cursor} <- opened(cursor, market, head, opts),
             do: pass(cursor, market, head, opts)

      lag(market, head)
      result
    end
  end

  defp opened(nil, market, head, opts) do
    with {:ok, block} <- Rpc.deployment_block(market.contract, head.number, opts) do
      CoveredCalls.open_covered_call_cursor(
        %{chain_id: market.chain_id, contract: market.contract, next_block: block},
        actor: @actor
      )
    end
  end

  defp opened(cursor, _, _, _), do: {:ok, cursor}

  defp pass(%{next_block: next}, _, %{number: head}, _) when next > head, do: {:ok, :caught_up}

  defp pass(cursor, market, head, opts) do
    from = max(cursor.next_block - @reread, 0)
    to = min(head.number, from + @stretch - 1)
    topics = Map.new(@events, fn {sig, ev} -> {Event.topic0(sig), ev} end)

    with {:ok, logs} <- Rpc.logs(market.contract, [Map.keys(topics)], from, to, opts),
         {read, unread} = decode(logs, market, topics, cursor.next_block),
         {:ok, headers} <-
           LogScanner.read_each(
             Enum.map(read, & &1.block_number),
             &numbered_header(&1, opts),
             15_000,
             :headers_unavailable
           ),
         {:ok, read} <- LogScanner.map_ok(read, &placed(&1, headers)),
         {:ok, saved} <-
           CoveredCalls.seen_covered_call_sales(
             market.chain_id,
             market.contract,
             from,
             cursor.next_block - 1,
             read |> Enum.map(& &1.transaction_hash) |> Enum.uniq(),
             actor: @actor
           ),
         {fresh, moved} = compare(read, saved, from, to - @reread),
         {:ok, fresh} <- counterparties(fresh, market, head, opts),
         {:ok, cursor} <- commit(cursor, fresh, to, head) do
      Enum.each(unread, &Logger.warning/1)

      for tx <- moved do
        Logger.warning(
          "Covered-call sales on #{market.contract} in transaction #{tx} no longer match the chain; the sales saved first are kept"
        )
      end

      {:ok, if(cursor.next_block > head.number, do: :caught_up, else: :behind)}
    else
      :superseded -> {:ok, :behind}
      {:error, reason} -> {:error, reason}
    end
  end

  defp decode(logs, market, topics, next) do
    decoded = Enum.map(logs, &{&1, decoded(&1, market, topics)})
    sales = for {_, {:ok, s}} <- decoded, do: s

    unread =
      for {log, :error} <- decoded, new?(log, next) do
        tx = if is_binary(log["transactionHash"]), do: log["transactionHash"], else: "unknown"

        "Covered-call log on #{market.contract} in transaction #{tx} skipped: it does not read as a sale"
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

  defp numbered_header(number, opts) do
    with {:ok, %{hash: hash, timestamp: sec}} <- LogScanner.header(number, opts),
         {:ok, at} <- DateTime.from_unix(sec),
         do: {:ok, {number, %{hash: hash, at: at}}}
  end

  defp placed(sale, headers) do
    %{hash: hash, at: at} = headers[sale.block_number]

    if sale.block_hash == hash,
      do: {:ok, Map.put(sale, :occurred_at, at)},
      else: {:error, :head_moved}
  end

  defp compare(read, saved, from, last) do
    saved = Enum.group_by(saved, & &1.transaction_hash)
    read_now = Enum.group_by(read, & &1.transaction_hash)
    fresh = Enum.reject(read, &Map.has_key?(saved, &1.transaction_hash))

    moved =
      for {tx, [%{block_number: blk} | _] = rows} <- saved,
          from <= blk and blk <= last,
          facts(rows) != facts(Map.get(read_now, tx, [])),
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

  defp decoded(%{} = log, market, topics) do
    with false <- log["removed"],
         true <- Address.equal?(log["address"], market.contract),
         {:ok, number} <- LogScanner.quantity(log["blockNumber"]),
         {:ok, index} <- LogScanner.quantity(log["logIndex"]),
         true <- Rpc.valid_hash?(log["transactionHash"]) and Rpc.valid_hash?(log["blockHash"]),
         [topic | indexed] when is_binary(topic) <- log["topics"],
         {:ok, event} <- Map.fetch(topics, String.downcase(topic)),
         {:ok, sides} <- sides(event, indexed),
         {:ok, [amount, premium, fee]} <- LogScanner.words(log["data"]) do
      {:ok,
       Map.merge(
         %{
           chain_id: market.chain_id,
           contract: market.contract,
           stock: market.stock,
           event: event,
           transaction_hash: String.downcase(log["transactionHash"]),
           log_index: index,
           block_number: number,
           block_hash: String.downcase(log["blockHash"]),
           amount: Decimal.new(amount),
           premium: Decimal.new(premium),
           fee: Decimal.new(fee)
         },
         sides
       )}
    else
      _ -> :error
    end
  end

  defp decoded(_, _, _), do: :error

  defp sides(:filled, [listing, buyer]) do
    with {:ok, [listing, buyer]} <- topic_words([listing, buyer]),
         true <- listing > 0,
         {:ok, buyer} <- Event.address(buyer),
         do: {:ok, %{listing_id: listing, bid_id: nil, buyer: buyer}}
  end

  defp sides(:sold_to_bid, [bid, listing, seller]) do
    with {:ok, [bid, listing, seller]} <- topic_words([bid, listing, seller]),
         true <- bid > 0 and listing > 0,
         {:ok, seller} <- Event.address(seller),
         do: {:ok, %{listing_id: listing, bid_id: bid, seller: seller}}
  end

  defp sides(_, _), do: :error

  defp topic_words(topics) do
    LogScanner.map_ok(topics, fn
      "0x" <> w when byte_size(w) == 64 ->
        with {:ok, <<v::256>>} <- Base.decode16(w, case: :mixed), do: {:ok, v}

      _ ->
        :error
    end)
  end

  defp counterparties(sales, market, head, opts) do
    listings = for %{event: :filled, listing_id: id} <- sales, uniq: true, do: id
    bids = for %{event: :sold_to_bid, bid_id: id} <- sales, uniq: true, do: id

    with {:ok, listings} <- Chain.records(market, :listing, listings, head, opts),
         {:ok, bids} <- Chain.records(market, :bid, bids, head, opts) do
      sellers = Map.new(listings, &{&1.id, &1.seller})
      bidders = Map.new(bids, &{&1.id, &1.bidder})

      {:ok,
       Enum.map(sales, fn
         %{event: :filled} = s -> Map.put(s, :seller, sellers[s.listing_id])
         %{event: :sold_to_bid} = s -> Map.put(s, :buyer, bidders[s.bid_id])
       end)}
    end
  end

  defp commit(cursor, sales, to, head) do
    Repo.transaction(fn ->
      with :ok <- record(sales),
           {:ok, cursor} <-
             CoveredCalls.advance_covered_call_cursor(
               cursor,
               %{
                 from: cursor.next_block,
                 next_block: to + 1,
                 head_block: head.number,
                 head_block_hash: head.hash,
                 observed_at: DateTime.utc_now()
               },
               actor: @actor
             ) do
        cursor
      else
        {:error, error} -> Repo.rollback(error)
      end
    end)
    |> case do
      {:ok, cursor} ->
        {:ok, cursor}

      {:error, error} ->
        if Enum.any?(
             Ash.Error.to_error_class(error).errors,
             &match?(%Ash.Error.Changes.StaleRecord{}, &1)
           ),
           do: :superseded,
           else: {:error, error}
    end
  end

  defp record(sales) do
    Enum.reduce_while(sales, :ok, fn sale, :ok ->
      case CoveredCalls.record_covered_call_sale(sale, actor: @actor) do
        {:ok, _} -> {:cont, :ok}
        {:error, error} -> {:halt, {:error, error}}
      end
    end)
  end

  defp lag(market, head) do
    least =
      Cursor
      |> Ash.Query.filter(chain_id == ^market.chain_id)
      |> Ash.min!(:next_block, actor: @actor)

    if least,
      do:
        LogScanner.emit_lag(
          :covered_call_sales,
          market.chain_id,
          max(head.number - (least - 1), 0)
        )
  end
end
