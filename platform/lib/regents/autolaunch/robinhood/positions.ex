defmodule Regents.Autolaunch.Robinhood.Positions do
  @moduledoc false
  alias RegentChain.Address
  alias Regents.Account.Actors.System
  alias Regents.Autolaunch.{AuctionBook, LabAbi, LabRpc}
  alias Regents.Autolaunch.Chain.{CcaSettlement, LogScanner, Multicall, Rpc, StockVenue}
  alias Regents.Autolaunch.Robinhood.{Lab, Launchpad}
  alias Regents.Autolaunch.Stocks.Amounts

  @token_decimals 18
  @type standing ::
          AuctionBook.standing()
          | :ended
          | :refundable
          | :graduated
          | :returned
          | :filled
          | :claimable
          | :claimed
  @type position :: map()

  def read_wallet(w) when is_binary(w) do
    with {:ok, pos} <- if(Lab.configured?(), do: read_positions(w), else: {:ok, []}),
         {:ok, ls} <- listings(pos) do
      {:ok, Enum.map(pos, &Map.merge(&1, Map.fetch!(ls, &1.auction)))}
    else
      _ -> {:error, :unavailable}
    end
  end

  defp listings(pos) do
    pos
    |> Enum.map(& &1.auction)
    |> Enum.uniq()
    |> Enum.reduce_while({:ok, %{}}, fn a, {:ok, acc} ->
      with {:ok, l} <- Regents.Autolaunch.get_held_robinhood_auction(a, actor: %System{}),
           {:ok, t} <- listed_token(l) do
        {:cont, {:ok, Map.put(acc, a, %{listing: l, token: t})}}
      else
        err -> {:halt, err}
      end
    end)
  end

  defp listed_token(%{hidden: true}), do: {:ok, nil}

  defp listed_token(%{state: :graduated, token_address: t}),
    do: Regents.Autolaunch.get_robinhood_token(t, actor: nil)

  defp listed_token(_), do: {:ok, nil}

  defp read_positions(w) do
    with {:ok, head} <- Launchpad.head(),
         {:ok, as} <- Launchpad.auctions(head),
         v = Map.put(head, :abi, Lab.abi!(head.config, :auction)),
         {:ok, pos} <- collect(as, &wallet_positions(&1, w, v)),
         {:ok, true} <- Rpc.canonical?(v.block, v.opts) do
      {:ok, pos}
    else
      _ -> {:error, :invalid_chain_response}
    end
  end

  defp wallet_positions(a, w, v) do
    with {:ok, bs} <- wallet_bids(a.auction, w, v),
         do: LogScanner.map_ok(bs, &position(&1, a, w, v))
  end

  defp collect(items, read) do
    Enum.reduce_while(items, {:ok, []}, fn item, {:ok, acc} ->
      case read.(item) do
        {:ok, list} -> {:cont, {:ok, acc ++ list}}
        err -> {:halt, err}
      end
    end)
  end

  defp wallet_bids(a, w, v) do
    with {:ok, n} <- LabRpc.abi_uint(a, v.abi, "nextBidId()", [], v.block, v.opts),
         do: read_bids(a, n, w, v)
  end

  defp read_bids(_, 0, _, _), do: {:ok, []}

  defp read_bids(a, n, w, v) do
    reads = for id <- 0..(n - 1), do: {a, LabAbi.encode(v.abi, "bids(uint256)", [id])}
    with {:ok, raws} <- Multicall.read(reads, v.block, v.opts), do: decode_wallet_bids(raws, w)
  end

  defp decode_wallet_bids(raws, w) do
    raws
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, []}, fn {raw, id}, {:ok, kept} ->
      case decode_bid_record(raw, id) do
        {:ok, %{owner: o} = b} ->
          {:cont, {:ok, if(Address.equal?(o, w), do: [b | kept], else: kept)}}

        err ->
          {:halt, err}
      end
    end)
    |> case do
      {:ok, bs} -> {:ok, Enum.reverse(bs)}
      err -> err
    end
  end

  defp decode_bid_record(raw, id) when is_binary(raw) and byte_size(raw) == 7 * 32 do
    with {:ok, dec} <- StockVenue.decode_bid_words(for(<<w::256 <- raw>>, do: w)),
         do: {:ok, Map.put(dec, :bid_id, id)}
  end

  defp decode_bid_record(:reverted, _), do: {:error, :chain_unavailable}
  defp decode_bid_record(_, _), do: {:error, :invalid_chain_response}

  defp position(b, a, w, v) do
    with {:ok, st, ref, cb} <- standing(b, a, v) do
      {:ok,
       %{
         auction: a.auction,
         name: a.name,
         symbol: a.symbol,
         image: a.image,
         stock_symbol: a.stock.symbol,
         bid_id: "#{b.bid_id}",
         wallet: w,
         committed: Rpc.format_units(b.amount, a.stock.decimals),
         max_price: Amounts.format_cca_price(b.max_price_q96, a.stock.decimals, @token_decimals),
         standing: st,
         refundable: ref && Rpc.format_units(ref, a.stock.decimals),
         claim_block: cb
       }}
    end
  end

  defp standing(%{exited_block: 0} = b, %{state: s} = a, _) when s in [:created, :active],
    do:
      {:ok, AuctionBook.standing(b.max_price_q96, %{clearing_q96: a.clearing_price_q96}), nil,
       nil}

  defp standing(%{exited_block: 0}, %{state: :ended}, _), do: {:ok, :ended, nil, nil}

  defp standing(%{exited_block: 0, amount: amt}, %{state: :failed}, _),
    do: {:ok, :refundable, amt, nil}

  defp standing(%{exited_block: 0}, %{state: :graduated}, _), do: {:ok, :graduated, nil, nil}

  defp standing(%{tokens_filled: 0} = b, a, v) do
    with {:ok, cl?} <- claimed?(b, a.auction, v),
         do: {:ok, if(cl?, do: :claimed, else: :returned), nil, nil}
  end

  defp standing(_, a, v) do
    with {:ok, cb} <- LabRpc.abi_uint(a.auction, v.abi, "claimBlock()", [], v.block, v.opts),
         do: {:ok, if(v.clock >= cb, do: :claimable, else: :filled), nil, cb}
  end

  defp claimed?(b, a, v) do
    topics = [
      LabAbi.topic(CcaSettlement.tokens_claimed_signature()),
      LogScanner.word_hex(b.bid_id),
      LogScanner.address_topic(b.owner)
    ]

    with {:ok, logs} <- Rpc.logs(a, topics, 0, v.block.number, v.opts),
         do: claimed_in?(logs, b, a, v)
  end

  defp claimed_in?(logs, b, a, v) do
    Enum.reduce_while(logs, {:ok, false}, fn log, {:ok, cl?} ->
      case claimed_log(log, b, a, v) do
        {:ok, t} -> {:cont, {:ok, cl? or t > 0}}
        err -> {:halt, err}
      end
    end)
  end

  defp claimed_log(log, b, a, v) do
    with %{"removed" => false, "blockNumber" => "0x" <> n} <- log,
         {n, ""} <- Integer.parse(n, 16),
         true <- n >= 0 and n <= v.block.number,
         {:ok, %{tokens_claimed: t}} <- CcaSettlement.claimed(v.abi, [log], a, b.bid_id, b.owner),
         do: {:ok, t},
         else: (_ -> {:error, :invalid_chain_response})
  end
end
