defmodule Regents.Autolaunch.Robinhood.Positions do
  @moduledoc false

  alias RegentChain.Address
  alias Regents.Account.Actors.System
  alias Regents.Autolaunch.{AuctionBook, LabAbi}
  alias Regents.Autolaunch.Chain.{CcaSettlement, Multicall, Rpc, StockVenue}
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

  @spec read_wallet(String.t()) :: {:ok, [position()]} | {:error, :unavailable}
  def read_wallet(wallet) when is_binary(wallet) do
    with {:ok, positions} <- if(Lab.configured?(), do: read_positions(wallet), else: {:ok, []}),
         {:ok, listings} <- listings(positions) do
      {:ok, Enum.map(positions, &Map.merge(&1, Map.fetch!(listings, &1.auction)))}
    else
      _ -> {:error, :unavailable}
    end
  end

  defp listings(positions) do
    positions
    |> Enum.map(& &1.auction)
    |> Enum.uniq()
    |> Enum.reduce_while({:ok, %{}}, fn auction, {:ok, found} ->
      with {:ok, listing} <-
             Regents.Autolaunch.get_held_robinhood_auction(auction, actor: %System{}),
           {:ok, token} <- listed_token(listing) do
        {:cont, {:ok, Map.put(found, auction, %{listing: listing, token: token})}}
      else
        error -> {:halt, error}
      end
    end)
  end

  defp listed_token(%{hidden: true}), do: {:ok, nil}

  defp listed_token(%{state: :graduated, token_address: token}),
    do: Regents.Autolaunch.get_robinhood_token(token, actor: nil)

  defp listed_token(_), do: {:ok, nil}

  defp read_positions(wallet) do
    with {:ok, head} <- Launchpad.head(),
         {:ok, auctions} <- Launchpad.auctions(head),
         venue = Map.put(head, :abi, Lab.abi!(head.config, :auction)),
         {:ok, positions} <- collect(auctions, &wallet_positions(&1, wallet, venue)),
         {:ok, true} <- Rpc.canonical?(venue.block, venue.opts) do
      {:ok, positions}
    else
      _ -> {:error, :invalid_chain_response}
    end
  end

  defp wallet_positions(auction, wallet, venue) do
    with {:ok, bids} <- wallet_bids(auction.auction, wallet, venue),
         do: collect(bids, &one_position(&1, auction, wallet, venue))
  end

  defp one_position(bid, auction, wallet, venue) do
    with {:ok, pos} <- position(bid, auction, wallet, venue), do: {:ok, [pos]}
  end

  defp collect(items, read) do
    Enum.reduce_while(items, {:ok, []}, fn item, {:ok, acc} ->
      case read.(item) do
        {:ok, list} -> {:cont, {:ok, acc ++ list}}
        error -> {:halt, error}
      end
    end)
  end

  defp wallet_bids(auction, wallet, venue) do
    with {:ok, next_id} <-
           Rpc.call_uint(
             auction,
             LabAbi.encode(venue.abi, "nextBidId()", []),
             venue.block,
             venue.opts
           ) do
      read_bids(auction, next_id, wallet, venue)
    end
  end

  defp read_bids(_auction, 0, _wallet, _venue), do: {:ok, []}

  defp read_bids(auction, next_id, wallet, venue) do
    reads =
      for id <- 0..(next_id - 1), do: {auction, LabAbi.encode(venue.abi, "bids(uint256)", [id])}

    with {:ok, raw_bids} <- Multicall.read(reads, venue.block, venue.opts),
         do: decode_wallet_bids(raw_bids, wallet)
  end

  defp decode_wallet_bids(raw_bids, wallet) do
    raw_bids
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, []}, fn {raw, bid_id}, {:ok, kept} ->
      case decode_bid_record(raw, bid_id) do
        {:ok, %{owner: owner} = bid} ->
          {:cont, {:ok, if(Address.equal?(owner, wallet), do: [bid | kept], else: kept)}}

        error ->
          {:halt, error}
      end
    end)
    |> case do
      {:ok, bids} -> {:ok, Enum.reverse(bids)}
      error -> error
    end
  end

  defp decode_bid_record(raw, bid_id) when is_binary(raw) and byte_size(raw) == 7 * 32 do
    words = for <<word::256 <- raw>>, do: word

    with {:ok, decoded} <- StockVenue.decode_bid_words(words),
         do: {:ok, Map.put(decoded, :bid_id, bid_id)}
  end

  defp decode_bid_record(:reverted, _bid_id), do: {:error, :chain_unavailable}
  defp decode_bid_record(_raw, _bid_id), do: {:error, :invalid_chain_response}

  defp position(bid, auction, wallet, venue) do
    with {:ok, standing, refundable, claim_block} <- standing(bid, auction, venue) do
      {:ok,
       %{
         auction: auction.auction,
         name: auction.name,
         symbol: auction.symbol,
         image: auction.image,
         stock_symbol: auction.stock.symbol,
         bid_id: Integer.to_string(bid.bid_id),
         wallet: wallet,
         committed: Rpc.format_units(bid.amount, auction.stock.decimals),
         max_price:
           Amounts.format_cca_price(bid.max_price_q96, auction.stock.decimals, @token_decimals),
         standing: standing,
         refundable: refundable && Rpc.format_units(refundable, auction.stock.decimals),
         claim_block: claim_block
       }}
    end
  end

  defp standing(%{exited_block: 0} = bid, %{state: state} = auction, _venue)
       when state in [:created, :active],
       do:
         {:ok,
          AuctionBook.standing(bid.max_price_q96, %{clearing_q96: auction.clearing_price_q96}),
          nil, nil}

  defp standing(%{exited_block: 0}, %{state: :ended}, _venue), do: {:ok, :ended, nil, nil}

  defp standing(%{exited_block: 0, amount: amount}, %{state: :failed}, _venue),
    do: {:ok, :refundable, amount, nil}

  defp standing(%{exited_block: 0}, %{state: :graduated}, _venue), do: {:ok, :graduated, nil, nil}

  defp standing(%{tokens_filled: 0} = bid, auction, venue) do
    with {:ok, claimed?} <- claimed?(bid, auction.auction, venue),
         do: {:ok, if(claimed?, do: :claimed, else: :returned), nil, nil}
  end

  defp standing(_bid, auction, venue) do
    with {:ok, claim_block} <-
           Rpc.call_uint(
             auction.auction,
             LabAbi.encode(venue.abi, "claimBlock()", []),
             venue.block,
             venue.opts
           ) do
      {:ok, if(venue.clock >= claim_block, do: :claimable, else: :filled), nil, claim_block}
    end
  end

  defp claimed?(bid, auction, venue) do
    topics = [
      LabAbi.topic(CcaSettlement.tokens_claimed_signature()),
      "0x" <> String.pad_leading(Integer.to_string(bid.bid_id, 16), 64, "0"),
      "0x" <> String.pad_leading(String.slice(bid.owner, 2..-1//1), 64, "0")
    ]

    with {:ok, logs} <- Rpc.logs(auction, topics, 0, venue.block.number, venue.opts),
         do: claimed_in?(logs, bid, auction, venue)
  end

  defp claimed_in?(logs, bid, auction, venue) do
    Enum.reduce_while(logs, {:ok, false}, fn log, {:ok, claimed?} ->
      case claimed_log(log, bid, auction, venue) do
        {:ok, tokens} -> {:cont, {:ok, claimed? or tokens > 0}}
        error -> {:halt, error}
      end
    end)
  end

  defp claimed_log(log, bid, auction, venue) do
    with %{"removed" => false, "blockNumber" => "0x" <> number} <- log,
         {number, ""} <- Integer.parse(number, 16),
         true <- number >= 0 and number <= venue.block.number,
         {:ok, %{tokens_claimed: tokens}} <-
           CcaSettlement.claimed(venue.abi, [log], auction, bid.bid_id, bid.owner) do
      {:ok, tokens}
    else
      _ -> {:error, :invalid_chain_response}
    end
  end
end
