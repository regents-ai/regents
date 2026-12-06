defmodule Regents.Autolaunch.Robinhood.StockBidActions do
  @moduledoc false
  import Regents.Autolaunch.Stocks.LaunchOperations, only: [address: 2, chain: 1, unavailable: 1]

  alias RegentChain.Address
  alias Regents.Autolaunch.{BidPrice, LabAbi, LabRpc}
  alias Regents.Autolaunch.Chain.{Abi, Client, Rpc, StockVenue}
  alias Regents.Autolaunch.Robinhood.{BlockClock, Lab}
  alias Regents.Autolaunch.Robinhood.LabAbi, as: RobinhoodLabAbi
  alias Regents.Autolaunch.Stocks.{Amounts, Assets, LaunchOperations}

  @new_decimals 18
  @usdg_decimals 6
  @deadline_seconds 900
  @uint128_max Integer.pow(2, 128) - 1
  @max_header_seconds 253_402_300_799 - @deadline_seconds
  @bid_record_words 7

  def prepare(req, addr, opts) do
    with {:ok, %{signer: s}} <- LaunchOperations.signed_in_wallet(addr, opts), do: review(req, s)
  end

  def review(%{auction: a, usdg_amount: u_amt, max_price: mp} = req, signer) do
    with {:ok, bps} <-
           refusable(
             BidPrice.parse_slippage(Map.get(req, :slippage_percent, BidPrice.default_slippage()))
           ),
         {:ok, c} <- robinhood_lab(),
         {:ok, a} <- address(a, :invalid_auction),
         {:ok, u_amt} <- usdg_amount(u_amt),
         :ok <- price_text(mp),
         {:ok, disc} <- chain(snapshot_chain(a, signer, u_amt, nil)),
         {:ok, price} <- Amounts.cca_price(mp, disc.stock_decimals, @new_decimals) |> refusable(),
         {:ok, snap} <- chain(snapshot_chain(a, signer, u_amt, price.candidate_price_q96)),
         :ok <- consistent(disc, snap),
         {:ok, hdr} <- block_header(snap.block, Lab.rpc_opts(c)),
         {:ok, asset} <- listed_stock(snap.stock),
         {:ok, exec} <- executable(u_amt, price, snap, hdr, bps) do
      {:ok,
       Map.merge(build(exec, asset, snap, c), %{
         block: snap.block.number,
         start_block: snap.auction.start_block,
         blocked: blocked(snap)
       })}
    end
  end

  defp blocked(%{clock: clk, auction: %{start_block: s}}) when clk + 1 < s,
    do: :auction_not_started

  defp blocked(%{clock: clk, auction: %{end_block: e}}) when clk >= e, do: :bidding_ended
  defp blocked(_), do: nil

  def bids(a, addr, opts) do
    with {:ok, %{signer: s}} <- LaunchOperations.signed_in_wallet(addr, opts),
         {:ok, c} <- robinhood_lab(),
         {:ok, a} <- address(a, :invalid_auction),
         rpc = Lab.rpc_opts(c),
         {:ok, blk} <- chain(Rpc.latest_block(rpc)),
         {:ok, clk} <- chain(BlockClock.read(blk, rpc)),
         {:ok, stk, dec} <- stock_decimals(a, blk, c, rpc),
         {:ok, asset} <- listed_stock(stk),
         {:ok, win} <- bidding_window(a, blk, c, rpc),
         {:ok, grad?} <-
           chain(LabRpc.abi_bool(a, Lab.abi!(c, :auction), "isGraduated()", [], blk, rpc)),
         {:ok, logs} <- bid_logs(a, s, blk, rpc),
         {:ok, bs} <- bid_records(logs, a, s, dec, blk, c, rpc),
         {:ok, u_bal} <-
           chain(
             LabRpc.abi_uint(
               Lab.address!(c, :usdg),
               Lab.abi!(c, :erc20),
               "balanceOf(address)",
               [s],
               blk,
               rpc
             )
           ) do
      {:ok,
       %{
         block: blk,
         clock: clk,
         bids: bs,
         usdg_balance: Rpc.format_units(u_bal, @usdg_decimals),
         stock: %{"address" => stk, "symbol" => asset.symbol},
         window: win,
         graduated?: grad?
       }}
    end
  end

  defp usdg_amount(v) when is_binary(v) do
    with {:ok, a} <- Amounts.parse_units(v, @usdg_decimals) |> refusable(),
         true <- a > 0 || unavailable(:amount_required),
         do: {:ok, a}
  end

  defp usdg_amount(_), do: unavailable(:amount_required)

  defp price_text(v) when is_binary(v) do
    case Amounts.decimal_ratio(v) do
      {:ok, 0, _} -> unavailable(:price_out_of_range)
      {:ok, _, _} -> :ok
      err -> refusable(err)
    end
  end

  defp price_text(_), do: unavailable(:max_price_required)

  defp consistent(d, s) do
    if Address.equal?(d.auction.address, s.auction.address) and Address.equal?(d.stock, s.stock) and
         d.stock_decimals == s.stock_decimals,
       do: :ok,
       else: unavailable(:invalid_chain_response)
  end

  defp listed_stock(stk) do
    case Assets.fetch(Lab.chain_id(), stk) do
      {:ok, asset} -> {:ok, asset}
      _ -> unavailable(:stock_not_listed)
    end
  end

  defp executable(u_amt, price, snap, hdr, bps) do
    with :ok <- biddable(u_amt, snap),
         min when is_integer(min) and min in 1..@uint128_max <-
           BidPrice.min_slippage(snap.stock_quote, bps) do
      {:ok,
       %{
         usdg_amount: u_amt,
         stock_quote: snap.stock_quote,
         min_stock_out: min,
         slippage_percent: BidPrice.slippage_percent(bps),
         max_price_entered: price.entered_stock_per_new,
         max_price_q96: snap.max_price_q96,
         max_price_adjusted:
           price.adjustment_required or snap.max_price_q96 != price.candidate_price_q96,
         prev_tick_price_q96: snap.prev_tick_price_q96,
         deadline: hdr.timestamp + @deadline_seconds,
         block_timestamp: hdr.timestamp,
         stock_decimals: snap.stock_decimals
       }}
    else
      {:error, _} = err -> err
      _ -> unavailable(:quote_out_of_range)
    end
  end

  defp biddable(u, %{usdg_balance: b}) when b < u, do: unavailable(:amount_above_balance)
  defp biddable(_, %{stock_quote: 0}), do: unavailable(:usdg_route_unavailable)
  defp biddable(_, _), do: :ok

  defp build(ex, asset, snap, c) do
    appr =
      LabRpc.erc20_approve(
        "usdg_approval",
        snap.usdg,
        snap.adapter,
        ex.usdg_amount,
        snap.usdg_allowance
      )

    step =
      LabRpc.abi_step(
        "usdg_bid",
        snap.adapter,
        Lab.abi!(c, :bid_adapter),
        "bidWithUsdg(address,uint256,uint128,uint256,uint256,uint256)",
        [
          snap.auction.address,
          ex.usdg_amount,
          ex.min_stock_out,
          ex.max_price_q96,
          ex.prev_tick_price_q96,
          ex.deadline
        ]
      )

    %{
      chain: Client.chain(c),
      steps: appr ++ [step],
      facts: %{
        usdg_amount: Rpc.format_units(ex.usdg_amount, @usdg_decimals),
        slippage_percent: ex.slippage_percent,
        stock_symbol: asset.symbol,
        max_price: Amounts.format_cca_price(ex.max_price_q96, ex.stock_decimals, @new_decimals),
        max_price_adjusted: ex.max_price_adjusted,
        max_price_entered: ex.max_price_entered,
        stock_quote: Rpc.format_units(ex.stock_quote, ex.stock_decimals),
        min_stock_out: Rpc.format_units(ex.min_stock_out, ex.stock_decimals)
      }
    }
  end

  defp bid_logs(a, "0x" <> hex, blk, rpc) do
    filter = %{
      address: a,
      fromBlock: "0x0",
      toBlock: "0x" <> Integer.to_string(blk.number, 16),
      topics: [
        LabAbi.topic(RobinhoodLabAbi.bid_submitted_signature()),
        nil,
        "0x" <> String.pad_leading(hex, 64, "0")
      ]
    }

    case Rpc.request("eth_getLogs", [filter], rpc) do
      {:ok, logs} when is_list(logs) -> {:ok, logs}
      {:ok, _} -> unavailable(:invalid_chain_response)
      {:error, r} -> chain({:error, r})
    end
  end

  defp bid_records(logs, a, s, dec, blk, c, rpc) do
    abi = Lab.abi!(c, :auction)

    Enum.reduce_while(logs, {:ok, []}, fn log, {:ok, bs} ->
      with {:ok, sub} <- bid_submitted(abi, log, a, s),
           {:ok, rec} <-
             LabRpc.abi_words(a, abi, "bids(uint256)", [sub.bid_id], @bid_record_words, blk, rpc),
           {:ok, bid} <- bid_record(sub, rec, dec) do
        {:cont, {:ok, [bid | bs]}}
      else
        {:error, :chain_unavailable} -> {:halt, unavailable(:chain_unavailable)}
        _ -> {:halt, unavailable(:invalid_chain_response)}
      end
    end)
    |> case do
      {:ok, bs} -> {:ok, Enum.reverse(bs)}
      err -> err
    end
  end

  defp bid_submitted(abi, log, a, s) do
    with {:ok, {[bid_id, o_w], [p_q96, amt]}} <-
           LabAbi.event_words(abi, RobinhoodLabAbi.bid_submitted_signature(), [log], a),
         {:ok, owner} <- Abi.word_address(o_w),
         true <- Address.equal?(owner, s) do
      {:ok, %{bid_id: bid_id, owner: owner, price_q96: p_q96, amount: amt}}
    else
      _ -> :error
    end
  end

  defp bid_record(sub, [start_b, _, exit_b, mp, o_w, amt_q96, filled], dec) do
    with {:ok, owner} <- Abi.word_address(o_w),
         true <-
           Address.equal?(owner, sub.owner) and mp == sub.price_q96 and
             amt_q96 == Bitwise.bsl(sub.amount, 96) do
      {:ok,
       %{
         "bid_id" => "#{sub.bid_id}",
         "owner" => owner,
         "max_price_q96" => "#{mp}",
         "stock_committed_atomic" => "#{sub.amount}",
         "stock_committed_units" => Rpc.format_units(sub.amount, dec),
         "start_block" => "#{start_b}",
         "exited_block" => "#{exit_b}",
         "tokens_filled_now" => "#{filled}"
       }}
    else
      _ -> :error
    end
  end

  defp bid_record(_, _, _), do: :error

  defp stock_decimals(a, blk, c, rpc) do
    lp = Lab.address!(c, :stocks_launchpad)

    with {:ok, stk} <- LabRpc.abi_address(a, Lab.abi!(c, :auction), "currency()", [], blk, rpc),
         {:ok, [_, dec, _]} <-
           LabRpc.abi_words(
             lp,
             Lab.abi!(c, :stocks_launchpad),
             "stockAdmission(address)",
             [stk],
             3,
             blk,
             rpc
           ),
         true <- dec in 0..255 do
      {:ok, stk, dec}
    else
      {:error, r} -> chain({:error, r})
      _ -> unavailable(:invalid_chain_response)
    end
  end

  defp bidding_window(a, blk, c, rpc) do
    abi = Lab.abi!(c, :auction)

    with {:ok, s} <- LabRpc.abi_uint(a, abi, "startBlock()", [], blk, rpc),
         {:ok, e} <- LabRpc.abi_uint(a, abi, "endBlock()", [], blk, rpc) do
      {:ok, %{"start_block" => s, "end_block" => e}}
    else
      {:error, r} -> chain({:error, r})
    end
  end

  defp robinhood_lab do
    case Lab.current() do
      {:ok, c} -> {:ok, c}
      {:error, _} -> unavailable(:robinhood_unavailable)
    end
  end

  defp snapshot_chain(a, s, u_amt, max) do
    with {:ok, c} <- Lab.current(),
         opts = Lab.rpc_opts(c),
         {adapter, lp, usdg} =
           {Lab.address!(c, :bid_adapter), Lab.address!(c, :stocks_launchpad),
            Lab.address!(c, :usdg)},
         {:ok, blk} <- Rpc.latest_block(opts),
         {:ok, clk} <- BlockClock.read(blk, opts),
         :ok <- LabRpc.ensure_contract(adapter, blk, opts),
         :ok <- LabRpc.ensure_contract(a, blk, opts),
         :ok <- adapter_bound(c, adapter, lp, usdg, blk, opts),
         {:ok, stk} <- auction_stock(c, a, lp, blk, opts),
         {:ok, ws} <-
           LabRpc.abi_words(
             lp,
             Lab.abi!(c, :stocks_launchpad),
             "stockAdmission(address)",
             [stk],
             3,
             blk,
             opts
           ),
         {:ok, adm} <- StockVenue.stock_admission(ws, true),
         {:ok, rt} <-
           if(adm.route, do: {:ok, adm.route}, else: {:error, :stock_route_unavailable}),
         erc = Lab.abi!(c, :erc20),
         {:ok, u_bal} <- LabRpc.abi_uint(usdg, erc, "balanceOf(address)", [s], blk, opts),
         {:ok, u_allow} <-
           LabRpc.abi_uint(usdg, erc, "allowance(address,address)", [s, adapter], blk, opts),
         {:ok, sq} <-
           LabRpc.abi_uint(
             rt,
             Lab.abi!(c, :stock_route),
             "quoteExactIn(address,address,uint256)",
             [usdg, stk, u_amt],
             blk,
             opts
           ),
         {:ok, facts} <- auction_facts(c, a, clk, blk, opts),
         {:ok, aligned} <- if(max, do: BidPrice.align(max, facts), else: {:ok, nil}),
         {:ok, prev} <-
           if(aligned,
             do: StockVenue.tick_predecessor(Lab.abi!(c, :auction), a, aligned, blk, opts),
             else: {:ok, 0}
           ) do
      {:ok,
       %{
         adapter: adapter,
         usdg: usdg,
         stock: stk,
         stock_decimals: adm.decimals,
         admission: adm,
         usdg_balance: u_bal,
         usdg_allowance: u_allow,
         stock_quote: sq,
         auction: Map.put(facts, :address, a),
         requested_max_price_q96: max,
         max_price_q96: aligned,
         prev_tick_price_q96: prev,
         predecessor_source: "bounded local auction tick walk",
         block: blk,
         clock: clk
       }}
    else
      {:error, r} -> {:error, r}
      _ -> {:error, :invalid_chain_response}
    end
  end

  defp adapter_bound(c, adapter, lp, usdg, blk, opts) do
    abi = Lab.abi!(c, :bid_adapter)

    with {:ok, b_lp} <- LabRpc.abi_address(adapter, abi, "launchpad()", [], blk, opts),
         {:ok, b_u} <- LabRpc.abi_address(adapter, abi, "usdg()", [], blk, opts),
         true <- Address.equal?(b_lp, lp) and Address.equal?(b_u, usdg) do
      :ok
    else
      false -> {:error, :lab_config_changed}
      err -> err
    end
  end

  defp auction_stock(c, a, lp, blk, opts) do
    lp_abi = Lab.abi!(c, :stocks_launchpad)

    with {:ok, id} <- LabRpc.abi_uint(lp, lp_abi, "launchIdOfAuction(address)", [a], blk, opts),
         true <- id > 0 || {:error, :unknown_auction},
         {:ok, rec} <-
           LabRpc.abi_words(
             lp,
             lp_abi,
             "launches(uint256)",
             [id],
             RobinhoodLabAbi.launch_record_words(),
             blk,
             opts
           ),
         {:ok, stk} <- rec |> Enum.at(2) |> Abi.word_address(),
         {:ok, cur} <- LabRpc.abi_address(a, Lab.abi!(c, :auction), "currency()", [], blk, opts),
         true <- Address.equal?(stk, cur) do
      {:ok, stk}
    else
      {:error, r} -> {:error, r}
      _ -> {:error, :invalid_chain_response}
    end
  end

  defp auction_facts(c, a, clk, blk, opts) do
    abi = Lab.abi!(c, :auction)
    u = &LabRpc.abi_uint(a, abi, &1, [], blk, opts)

    with {:ok, sp} <- u.("tickSpacing()"),
         {:ok, fl} <- u.("floorPrice()"),
         {:ok, cap} <- u.("MAX_BID_PRICE()"),
         {:ok, stored} <- u.("clearingPrice()"),
         {:ok, sb} <- u.("startBlock()"),
         {:ok, eb} <- u.("endBlock()"),
         {:ok, cb} <- u.("claimBlock()"),
         {:ok, grad} <- LabRpc.abi_bool(a, abi, "isGraduated()", [], blk, opts),
         {:ok, sim} <- simulated_clearing(abi, a, sb, clk, blk, opts) do
      {:ok,
       %{
         tick_spacing_q96: sp,
         floor_price_q96: fl,
         max_bid_price_q96: cap,
         stored_clearing_price_q96: stored,
         simulated_clearing_price_q96: sim,
         clearing_price_q96: sim || stored,
         clearing_price_source: if(sim, do: "simulated checkpoint", else: "stored clearingPrice"),
         start_block: sb,
         end_block: eb,
         claim_block: cb,
         graduated: grad
       }}
    end
  end

  defp simulated_clearing(_, _, sb, clk, _, _) when clk < sb, do: {:ok, nil}

  defp simulated_clearing(abi, a, _, _, blk, opts) do
    with {:ok, [cl | _]} <- LabRpc.abi_words(a, abi, "checkpoint()", [], 6, blk, opts),
         do: {:ok, cl}
  end

  defp block_header(%{hash: hash}, rpc) do
    with {:ok, %{"hash" => hh, "timestamp" => "0x" <> hex}} when is_binary(hh) and is_binary(hex) <-
           Rpc.request("eth_getBlockByHash", [hash, false], rpc),
         true <- String.downcase(hh) == hash and hex =~ ~r/^[0-9a-f]+$/i,
         {ts, ""} when ts in 0..@max_header_seconds <- Integer.parse(hex, 16) do
      {:ok, %{timestamp: ts}}
    else
      {:error, r} -> chain({:error, r})
      _ -> unavailable(:invalid_block_header)
    end
  end

  defp refusable({:error, r}), do: unavailable(r)
  defp refusable(r), do: r
end
