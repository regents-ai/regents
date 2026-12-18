defmodule Regents.Autolaunch.AuctionSnapshot do
  @moduledoc false
  alias Regents.Autolaunch.{AuctionBook, BidPrice, LabAbi}
  alias Regents.Autolaunch.Chain.{Abi, CcaSettlement, DefiCodec, Rpc}
  alias Regents.Autolaunch.Robinhood.BlockClock
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab

  @q96 Integer.pow(2, 96)
  @q192 Integer.pow(2, 192)
  @mps 10_000_000
  @no_tick Integer.pow(2, 256) - 1
  @max_ticks 1_000
  @listed 100
  @walk_budget_ms 3_000
  @book ~w(block clearing_q96 clearing decimals tick_spacing_q96 max_bid_price_q96 price_to_beat_q96 price_to_beat)a

  def page(%{auction_address: addr, quote_token_decimals: dec} = a, state, pool, blk, opts, held)
      when is_binary(addr) and is_integer(dec) do
    with {:ok, snap} <- read(addr, dec, {blk, blk.number}, opts, held) do
      req = String.to_integer(a.required_currency_raised)
      st = stage(state, snap, req, pool)
      {:ok, Map.merge(snap, %{stage: st, raised: Rpc.format_units(snap.blocks.raised, dec)})}
    end
  end

  def page(_, _, _, _, _, _), do: {:error, :no_auction_contract}
  def book(snapshot), do: Map.take(snapshot, @book)

  def stage(state, %{clock: clk, blocks: blks}, req, pool) do
    st = stage_name(state, clk, blks, pool)
    locked = if st == :pool_ready, do: positions_locked?(pool)

    facts = %{
      minimum_reached: blks.raised >= req,
      claims_open: st == :pool_ready and clk >= blks.claim,
      refunds_open: st == :failed,
      liquidity_locked: locked
    }

    %{stage: st, facts: facts}
  end

  defp stage_name(:failed, _, _, _), do: :failed
  defp stage_name(_, clk, %{start: s}, _) when clk < s, do: :created
  defp stage_name(_, clk, %{end: e}, _) when clk < e, do: :open
  defp stage_name(:graduated, _, _, {:ok, _}), do: :pool_ready
  defp stage_name(_, _, _, _), do: :finishing
  defp positions_locked?({:ok, %{positions: ps}}), do: ps != [] and Enum.all?(ps, & &1.locked?)
  defp positions_locked?(_), do: nil

  def base_receipt(%{auction_address: addr, quote_token_decimals: dec} = a, bid_id)
      when is_binary(addr) and is_integer(bid_id) and bid_id >= 0 do
    with {:ok, opts} <- AuctionBook.base_opts(a),
         {:ok, blk} <- Rpc.latest_block(opts),
         do: read_receipt(addr, dec, bid_id, blk, opts)
  end

  def robinhood_receipt(addr, dec, bid_id)
      when is_binary(addr) and is_integer(bid_id) and bid_id >= 0 do
    with {:ok, cfg} <- RobinhoodLab.current(),
         opts = RobinhoodLab.rpc_opts(cfg),
         {:ok, blk} <- Rpc.latest_block(opts),
         do: read_receipt(addr, dec, bid_id, blk, opts)
  end

  defp read_receipt(addr, dec, bid_id, blk, opts) do
    with {:ok, next_id} <- uint(addr, "nextBidId()", blk, opts),
         :ok <- if(bid_id < next_id, do: :ok, else: {:error, :bid_not_found}),
         {:ok, bid} <- read_bid(addr, bid_id, blk, opts),
         {:ok, now} <- checkpoint(addr, LabAbi.selector("checkpoint()"), blk, opts),
         cp_data =
           LabAbi.selector("checkpoints(uint64)") <> DefiCodec.hex_pad(bid.start_block, 64),
         {:ok, start} <- checkpoint(addr, cp_data, blk, opts),
         {:ok, fin} <- uint(addr, "endBlock()", blk, opts),
         {:ok, grad?} <- CcaSettlement.graduated(addr, blk, opts) do
      out = receipt_outcome(grad?, blk.number >= fin)

      meta = %{
        id: bid_id,
        block: blk.number,
        bidding_ended?: blk.number >= fin,
        outcome: out,
        deposited: Rpc.format_units(div(bid.amount_q96, @q96), dec),
        max_price: BidPrice.decimal(bid.max_price_q96, dec),
        standing: AuctionBook.standing(bid.max_price_q96, %{clearing_q96: now.clearing})
      }

      {:ok, bid |> Map.merge(meta) |> Map.merge(bid_use(bid, out, start, now, dec))}
    end
  end

  defp receipt_outcome(true, _), do: :graduated
  defp receipt_outcome(false, true), do: :failed
  defp receipt_outcome(false, false), do: :open

  defp read_bid(addr, id, blk, opts) do
    data = LabAbi.selector("bids(uint256)") <> DefiCodec.hex_pad(id, 64)

    with {:ok, [sb, sm, ex, mp, ow, aq, fl]} <- Rpc.call_words(addr, data, blk, 7, opts),
         {:ok, owner} <- word_address(ow) do
      {:ok,
       %{
         start_block: sb,
         start_mps: sm,
         exited_block: if(ex > 0, do: ex),
         max_price_q96: mp,
         owner: owner,
         amount_q96: aq,
         tokens_filled: fl
       }}
    end
  end

  defp checkpoint(addr, data, blk, opts) do
    with {:ok, [cl, _, pp, cm, _, _]} <- Rpc.call_words(addr, data, blk, 6, opts),
         do: {:ok, %{clearing: cl, per_price: pp, cumulative_mps: cm}}
  end

  defp bid_use(%{exited_block: e}, _, _, _, _) when is_integer(e), do: %{state: :withdrawn}
  defp bid_use(_, :failed, _, _, _), do: %{state: :refund}

  defp bid_use(%{max_price_q96: max} = b, _, st, %{clearing: cl} = now, dec) when max > cl do
    rem_mps = @mps - b.start_mps

    spent =
      b.amount_q96
      |> Kernel.*(now.cumulative_mps - st.cumulative_mps)
      |> ceil_div(rem_mps)
      |> ceil_div(@q96)

    toks = div(b.amount_q96 * (now.per_price - st.per_price), @q192 * rem_mps)
    unspent = max(div(b.amount_q96, @q96) - spent, 0)

    %{
      state: :buying,
      used: Rpc.format_units(spent, dec),
      unspent: Rpc.format_units(unspent, dec),
      tokens: Rpc.format_units(toks, 18)
    }
  end

  defp bid_use(%{max_price_q96: max}, _, _, %{clearing: max}, _), do: %{state: :sharing}
  defp bid_use(_, _, _, _, _), do: %{state: :stopped}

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
