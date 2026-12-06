defmodule Regents.Autolaunch.CoveredCalls.Chain do
  @moduledoc false

  alias RegentChain.Call
  alias Regents.Autolaunch.Chain.{Abi, DefiCodec, Multicall, Rpc}
  alias Regents.Autolaunch.CoveredCalls.Terms
  alias Regents.Autolaunch.Lab

  @records %{
    listing: {"listingCount()", "listings(uint256)", 10, :unknown_listing},
    bid: {"bidCount()", "bids(uint256)", 8, :unknown_bid}
  }
  @wad 1_000_000_000_000_000_000

  @type listing :: map()
  @type bid :: map()

  def latest(lab) do
    opts = Lab.rpc_opts(lab, "autolaunch covered calls")
    with {:ok, block} <- Rpc.latest_block(opts), do: {:ok, block, opts}
  end

  def book(market, block, opts, read? \\ fn _kind, _id -> true end) do
    with {:ok, heads} <- heads(market, block, opts),
         {:ok, listings} <-
           records(market, :listing, wanted(:listing, heads.listings, read?), block, opts),
         {:ok, bids} <- records(market, :bid, wanted(:bid, heads.bids, read?), block, opts) do
      {:ok,
       heads
       |> Map.take([:unit, :multiplier, :effective_at, :price])
       |> Map.merge(%{block: block.number, now: block.timestamp, listings: listings, bids: bids})}
    end
  end

  defp wanted(kind, count, read?), do: for(id <- 1..count//1, read?.(kind, id), do: id)

  defp heads(market, block, opts) do
    reads =
      for {contract, sig} <- [
            {market.contract, "listingCount()"},
            {market.contract, "bidCount()"},
            {market.contract, "unit()"},
            {market.stock, "multiplier()"},
            {market.stock, "effectiveAt()"},
            {market.feed, "latestRoundData()"}
          ],
          do: {contract, Call.encode(sig, [])}

    with {:ok, [listings, bids, unit, mult, eff, price_raw]} <- Multicall.read(reads, block, opts),
         {:ok, [listings, bids, unit, mult, eff]} <-
           DefiCodec.each([listings, bids, unit, mult, eff], &DefiCodec.uint/1) do
      {:ok,
       %{
         listings: listings,
         bids: bids,
         unit: unit,
         multiplier: mult,
         effective_at: eff,
         price: price(price_raw)
       }}
    end
  end

  def records(market, kind, ids, block, opts) do
    {_counter, sig, count, _unknown} = Map.fetch!(@records, kind)
    reads = Enum.map(ids, &{market.contract, Call.encode(sig, [&1])})

    with {:ok, answers} <- Multicall.read(reads, block, opts),
         do: ids |> Enum.zip(answers) |> DefiCodec.each(&decode_answer(kind, &1, count))
  end

  defp decode_answer(kind, {id, raw}, count) do
    with {:ok, words} <- DefiCodec.words(raw, count), do: {:ok, decode(kind, id, words)}
  end

  def holdings(market, listings, wallet, block, opts) do
    asks = for l <- listings, view <- views(l, wallet, block.timestamp), do: {l, view}

    reads =
      for {l, view} <- asks,
          do: {market.contract, Call.encode("#{view}(uint256,address)", [l.id, wallet])}

    with {:ok, amounts} <- DefiCodec.amounts(reads, block, opts) do
      {:ok,
       asks
       |> Enum.zip(amounts)
       |> Enum.group_by(fn {{l, _}, _} -> l.id end, fn {{_, view}, amt} -> {view, amt} end)
       |> Enum.map(fn {id, pairs} ->
         Map.merge(%{listing_id: id, held: 0, claimable: 0}, Map.new(pairs))
       end)
       |> Enum.reject(&match?(%{held: 0, claimable: 0}, &1))
       |> Enum.sort_by(& &1.listing_id)}
    end
  end

  defp views(listing, wallet, now) do
    held =
      if now < listing.expiry + Terms.exercise_window() + Terms.lapsed_shown(),
        do: [:held],
        else: []

    claimable = if listing.seller == wallet or listing.exercised > 0, do: [:claimable], else: []
    held ++ claimable
  end

  def listing(market, id, block, opts), do: one(market, :listing, id, block, opts)
  def bid(market, id, block, opts), do: one(market, :bid, id, block, opts)

  def refundable(market, id, block, opts),
    do: uint(market.contract, "refundable(uint256)", [id], block, opts)

  def refundables(market, bids, block, opts) do
    reads = Enum.map(bids, &{market.contract, Call.encode("refundable(uint256)", [&1.id])})

    with {:ok, amounts} <- DefiCodec.amounts(reads, block, opts),
         do: {:ok, Enum.zip_with(bids, amounts, &Map.put(&1, :refundable, &2))}
  end

  def position(market, id, wallet, block, opts) do
    with {:ok, held} <- uint(market.contract, "held(uint256,address)", [id, wallet], block, opts),
         {:ok, claimable} <-
           uint(market.contract, "claimable(uint256,address)", [id, wallet], block, opts),
         do: {:ok, %{held: held, claimable: claimable}}
  end

  def effective_at(market, block, opts), do: uint(market.stock, "effectiveAt()", [], block, opts)
  def unit(market, block, opts), do: uint(market.contract, "unit()", [], block, opts)

  def usdc(market, block, opts) do
    with {:ok, token} <- Rpc.call_address(market.contract, Call.encode("usdc()", []), block, opts),
         do: {:ok, String.downcase(token)}
  end

  def balance(token, wallet, block, opts),
    do: Rpc.call_uint(token, Abi.encode_erc20("balance_of", [wallet]), block, opts)

  def funds(token, wallet, spender, block, opts) do
    with {:ok, bal} <- balance(token, wallet, block, opts),
         {:ok, allow} <-
           Rpc.call_uint(token, Abi.encode_erc20("allowance", [wallet, spender]), block, opts),
         do: {:ok, %{balance: bal, allowance: allow}}
  end

  def shares(raw, multiplier), do: div(raw * multiplier, @wad)

  defp one(market, kind, id, block, opts) do
    {counter, sig, count, unknown} = Map.fetch!(@records, kind)

    with {:ok, total} <- uint(market.contract, counter, [], block, opts),
         true <- id <= total || {:error, unknown},
         {:ok, words} <-
           Rpc.call_words(market.contract, Call.encode(sig, [id]), block, count, opts),
         do: {:ok, decode(kind, id, words)}
  end

  defp decode(:listing, id, [seller, expiry, ret, amt, filled, ex, strike, prem, paid, col]) do
    %{
      id: id,
      seller: DefiCodec.word_address(seller),
      expiry: expiry,
      stock_returned: ret == 1,
      amount: amt,
      filled: filled,
      exercised: ex,
      strike_per_token: strike,
      premium_per_token: prem,
      strike_paid: paid,
      strike_collected: col
    }
  end

  defp decode(:bid, id, [bidder, expiry, amt, filled, strike, prem, min_sale, refund]) do
    %{
      id: id,
      bidder: DefiCodec.word_address(bidder),
      expiry: expiry,
      amount: amt,
      filled: filled,
      strike_per_token: strike,
      premium_per_token: prem,
      min_sale: min_sale,
      refund_due: refund
    }
  end

  defp price(answer) do
    case DefiCodec.words(answer, 5) do
      {:ok, [_, ans, _, updated_at, _]} when ans > 0 ->
        %{answer: ans, decimals: 8, updated_at: updated_at}

      _ ->
        nil
    end
  end

  defp uint(contract, sig, args, block, opts),
    do: Rpc.call_uint(contract, Call.encode(sig, args), block, opts)
end
