defmodule Regents.Autolaunch.AuctionSnapshot do
  @moduledoc false

  alias Regents.Autolaunch.{AuctionBook, AuctionStage, BidPrice, LabAbi}
  alias Regents.Autolaunch.Chain.{Abi, DefiCodec, Rpc}
  alias Regents.Autolaunch.Robinhood.BlockClock
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab

  @q96 Integer.pow(2, 96)
  @mps 10_000_000
  @no_tick Integer.pow(2, 256) - 1
  @max_ticks 1_000
  @listed 100
  @walk_budget_ms 3_000
  @book [
    :block,
    :clearing_q96,
    :clearing,
    :decimals,
    :tick_spacing_q96,
    :max_bid_price_q96,
    :price_to_beat_q96,
    :price_to_beat
  ]

  def page(
        %{auction_address: addr, quote_token_decimals: dec} = auction,
        state,
        pool,
        block,
        opts,
        held
      )
      when is_binary(addr) and is_integer(dec) do
    with {:ok, snap} <- read(addr, dec, {block, block.number}, opts, held) do
      req = String.to_integer(auction.required_currency_raised)

      {:ok,
       Map.merge(snap, %{
         stage: AuctionStage.read(state, snap, req, pool),
         raised: Rpc.format_units(snap.blocks.raised, dec)
       })}
    end
  end

  def page(_, _, _, _, _, _), do: {:error, :no_auction_contract}

  def book(snapshot), do: Map.take(snapshot, @book)

  def robinhood(addr) when is_binary(addr) do
    with {:ok, cfg} <- RobinhoodLab.current(),
         opts = RobinhoodLab.rpc_opts(cfg),
         {:ok, block} <- Rpc.latest_block(opts),
         {:ok, cur} <- uint(addr, "currency()", block, opts),
         {:ok, cur} <- word_address(cur),
         {:ok, dec} <- uint(cur, "decimals()", block, opts),
         {:ok, clock} <- BlockClock.read(block, opts),
         do: read(addr, dec, {block, clock}, opts, nil)
  end

  def needed_at(price_q96, %{ladder: %{state: st, prices: prices}, decimals: dec})
      when is_integer(price_q96) do
    if price_q96 > st.clearing_q96 do
      above = for <<p::256, d::256 <- prices>>, p >= price_q96, reduce: 0, do: (s -> s + d)
      price_q96 |> needed_q96(above, st) |> currency(dec)
    end
  end

  def needed_at(_, _), do: nil

  def released_mps(steps, at_block) do
    Enum.reduce(steps, 0, fn %{from: f, to: t, mps: m}, sum ->
      sum + m * max(min(at_block, t) - f, 0)
    end)
  end

  defp read(addr, dec, {block, clock}, opts, held) do
    with {:ok, book} <- AuctionBook.read(addr, dec, {block, clock}, opts),
         {:ok, blocks} <- blocks(addr, block, opts),
         {:ok, sched} <- schedule(addr, blocks.start, block, opts),
         {:ok, lad} <- ladder(addr, dec, block, opts, held) do
      {:ok,
       Map.merge(book, %{
         address: addr,
         clock: clock,
         blocks: blocks,
         schedule: sched,
         ladder: lad
       })}
    end
  end

  defp blocks(addr, block, opts) do
    with {:ok, start} <- uint(addr, "startBlock()", block, opts),
         {:ok, fin} <- uint(addr, "endBlock()", block, opts),
         {:ok, claim} <- uint(addr, "claimBlock()", block, opts),
         {:ok, supply} <- uint(addr, "totalSupply()", block, opts),
         {:ok, cleared} <- uint(addr, "totalCleared()", block, opts),
         {:ok, raised} <- uint(addr, "currencyRaised()", block, opts) do
      {:ok,
       %{start: start, end: fin, claim: claim, supply: supply, cleared: cleared, raised: raised}}
    end
  end

  defp schedule(addr, start, block, opts) do
    with {:ok, ptr} <- uint(addr, "pointer()", block, opts),
         {:ok, ptr} <- word_address(ptr),
         {:ok, "0x00" <> hex} <-
           Rpc.request("eth_getCode", [ptr, "0x" <> Integer.to_string(block.number, 16)], opts),
         {:ok, bytes} <- Base.decode16(hex, case: :mixed) do
      {steps, _} =
        Enum.map_reduce(for(<<mps::24, blks::40 <- bytes>>, do: {mps, blks}), start, fn {m, b},
                                                                                        f ->
          {%{from: f, to: f + b, mps: m}, f + b}
        end)

      {:ok, steps}
    else
      {:ok, _} -> {:error, :invalid_chain_response}
      :error -> {:error, :invalid_chain_response}
      err -> err
    end
  end

  defp ladder(addr, dec, block, opts, held) do
    with {:ok, next} <- uint(addr, "nextActiveTickPrice()", block, opts),
         {:ok, cp} <- uint(addr, "lastCheckpointedBlock()", block, opts),
         {:ok, [clearing, _, _, cum_mps, _, _]} <-
           Rpc.call_words(addr, LabAbi.selector("latestCheckpoint()"), block, 6, opts),
         {:ok, rem_sup} <- uint(addr, "remainingSupplyQ96X7()", block, opts),
         {:ok, above} <- uint(addr, "sumCurrencyDemandAboveClearingQ96()", block, opts) do
      state = %{
        checkpoint_block: cp,
        clearing_q96: clearing,
        remaining_mps: @mps - cum_mps,
        remaining_supply_q96x7: rem_sup,
        demand_above_q96: above
      }

      {read, from} = begun(held, state, next)
      until = System.monotonic_time(:millisecond) + @walk_budget_ms

      with {:ok, rungs, done?} <-
             walk(addr, from, block, opts, read, @max_ticks - length(read), until),
           do: {:ok, ladder_view(%{state: state, rungs: rungs, complete?: done?}, dec)}
    end
  end

  defp begun(%{state: hs, prices: <<next::256, _::binary>> = prices} = held, state, next) do
    if Map.take(hs, Map.keys(state)) == state, do: held_walk(held, prices), else: {[], next}
  end

  defp begun(_, _, next), do: {[], next}

  defp held_walk(held, prices) do
    [hi | lo] = Enum.reverse(for <<p::256, d::256 <- prices>>, do: %{price_q96: p, demand_q96: d})
    if held.complete?, do: {[hi | lo], @no_tick}, else: {lo, hi.price_q96}
  end

  defp walk(_, @no_tick, _, _, rungs, _, _), do: {:ok, Enum.reverse(rungs), true}
  defp walk(_, _, _, _, rungs, 0, _), do: {:ok, Enum.reverse(rungs), false}

  defp walk(addr, price, block, opts, rungs, left, until) do
    if System.monotonic_time(:millisecond) < until do
      case Rpc.call_words(
             addr,
             LabAbi.selector("ticks(uint256)") <> DefiCodec.hex_pad(price, 64),
             block,
             2,
             opts
           ) do
        {:ok, [next, dem]} ->
          walk(
            addr,
            next,
            block,
            opts,
            [%{price_q96: price, demand_q96: dem} | rungs],
            left - 1,
            until
          )

        err ->
          err
      end
    else
      {:ok, Enum.reverse(rungs), false}
    end
  end

  defp ladder_view(%{state: st, rungs: rungs, complete?: done?}, dec) do
    {nearest, beyond} = Enum.split(rungs, @listed)

    {listed, _} =
      Enum.map_reduce(nearest, st.demand_above_q96, fn r, run ->
        view = %{
          price_q96: r.price_q96,
          price: BidPrice.decimal(r.price_q96, dec),
          bidding: currency(div(r.demand_q96 * st.remaining_mps, @mps), dec),
          needed: r.price_q96 |> needed_q96(run, st) |> currency(dec)
        }

        {view, max(run - r.demand_q96, 0)}
      end)

    %{
      state: st,
      complete?: done?,
      rungs: listed,
      more: length(beyond),
      highest_q96: with(%{price_q96: hi} <- List.last(rungs), do: hi),
      prices: for(%{price_q96: p, demand_q96: d} <- rungs, into: <<>>, do: <<p::256, d::256>>)
    }
  end

  defp needed_q96(_, _, %{remaining_mps: 0}), do: 0

  defp needed_q96(price, running, st) do
    req = ceil_div(st.remaining_supply_q96x7 * price, @q96 * st.remaining_mps)
    ceil_div(max(req - running, 0) * st.remaining_mps, @mps)
  end

  defp currency(q96, dec), do: q96 |> ceil_div(@q96) |> Rpc.format_units(dec)
  defp ceil_div(a, b), do: div(a + b - 1, b)
  defp uint(addr, sig, block, opts), do: Rpc.call_uint(addr, LabAbi.selector(sig), block, opts)

  defp word_address(v),
    do: with(:error <- Abi.word_address(v), do: {:error, :invalid_chain_response})
end
