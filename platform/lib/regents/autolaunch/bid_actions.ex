defmodule Regents.Autolaunch.BidActions do
  @moduledoc false
  alias RegentChain.Address
  alias Regents.Account.Actors.Human
  alias Regents.Autolaunch.Chain.{Abi, Client, Rpc, StockVenue}

  alias Regents.Autolaunch.{
    Auction,
    AuctionFigures,
    BidPrice,
    Lab,
    LabAbi,
    LabRpc,
    TreasurySecurity
  }

  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Stocks.Lab, as: StocksLab
  alias Regents.Autolaunch.Stocks.LabAbi, as: StocksLabAbi
  alias Regents.Autolaunch.Stocks.LaunchOperations

  @usdc_decimals 6
  @new_decimals 18
  @usdc_deadline_seconds 900
  @q96 79_228_162_514_264_337_593_543_950_336
  @uint128_max Integer.pow(2, 128) - 1
  @uint256_max Integer.pow(2, 256) - 1
  @token_decimals 18
  @permit2_seconds 1800
  @reuse_seconds 600

  def quote(auction_id, amount, max_price, opts \\ []) do
    with {:ok, a} <- quoted_auction(auction_id, opts),
         {:ok, amt} <- positive_decimal(amount, :invalid_amount),
         {:ok, mp} <- positive_decimal(max_price, :invalid_max_price),
         {:ok, cur} <- stored_price(a.current_clearing_price) do
      proj = if Decimal.gt?(cur, 0), do: cur, else: mp
      reaches? = Decimal.compare(mp, cur) != :lt
      active? = a.state == :active and reaches?
      est = if active? and Decimal.gt?(proj, 0), do: tokens_at(amt, proj), else: Decimal.new(0)

      {:ok,
       %{
         auction_id: a.id,
         amount: decimal_string(amt),
         max_price: decimal_string(mp),
         quote_token: %{
           address: a.quote_token_address,
           symbol: a.quote_token_symbol,
           decimals: a.quote_token_decimals
         },
         current_clearing_price: AuctionFigures.stated(cur),
         projected_clearing_price: AuctionFigures.stated(proj),
         would_be_active_now: active?,
         status_band: status_band(active?, mp, proj),
         estimated_tokens_if_end_now: decimal_string(est),
         warnings:
           for(
             {true, w} <- [
               {a.state != :active, "auction_not_biddable"},
               {not reaches?, "max_price_below_current_clearing_price"}
             ],
             do: w
           )
       }}
    end
  end

  def position(input, %{actor: %Human{}} = ctx) do
    opts = [actor: ctx.actor, context: ctx.source_context]

    with {:ok, %{signer: signer}} <-
           LaunchOperations.signed_in_wallet(input.arguments.expected_signer, opts, Auction),
         {:ok, a} <- auction(input.arguments.auction_id),
         {:ok, addr} <- LaunchOperations.address(a.auction_address, :invalid_address, Auction),
         {:ok, bals} <-
           chain(chain_balances(addr, signer, a.kind == :stocks and StocksLab.configured?())),
         :ok <- bound_currency(bals, a) do
      own = %{
        a.quote_token_symbol => Rpc.format_units(bals.currency_balance, a.quote_token_decimals)
      }

      shown =
        if bals.usdc_balance,
          do: Map.put(own, "USDC", Rpc.format_units(bals.usdc_balance, @usdc_decimals)),
          else: own

      {:ok, %{signer: signer, balances: shown}}
    end
  end

  def position(_, _), do: {:error, :authentication_required}

  def prepare(req, addr, opts) do
    with {:ok, %{signer: s}} <- LaunchOperations.signed_in_wallet(addr, opts, Auction),
         do: review(req, s)
  end

  def review(%{auction_id: aid, amount: amt, max_price: mp} = req, signer) do
    with {:ok, a} <- auction(aid),
         {:ok, mp_q96} <- refusable(price_q96(mp, a.quote_token_decimals)),
         {:ok, pay} <- payment(req, amt, a),
         :ok <- verified_treasury(a),
         {:ok, addr} <- LaunchOperations.address(a.auction_address, :invalid_address, Auction),
         {:ok, snap} <- chain(chain_snapshot(addr, signer, mp_q96)),
         {:ok, mp_q96} <- refusable(BidPrice.align(mp_q96, snap)),
         :ok <- bound_currency(snap, a),
         :ok <- bounded_predecessor(snap, mp_q96),
         bid = %{
           auction: a,
           auction_address: addr,
           signer: signer,
           max_price_q96: mp_q96,
           snapshot: Map.put(snap, :auction, addr)
         },
         {:ok, rev} <- review_bid(bid, pay) do
      {:ok,
       Map.merge(rev, %{
         block: snap.block.number,
         blocked: if(snap.block.number + 1 >= snap.end_block, do: :bidding_ended)
       })}
    end
  end

  defp payment(%{pay_with: "USDC"} = req, typed, a) do
    with {:ok, bps} <-
           refusable(
             BidPrice.parse_slippage(Map.get(req, :slippage_percent, BidPrice.default_slippage()))
           ),
         :ok <- if(a.kind == :stocks, do: :ok, else: unavailable(:usdc_bids_unavailable)),
         {:ok, usdc_amt} <- refusable(atomic_amount(typed, @usdc_decimals)),
         do: {:ok, {:usdc, usdc_amt, bps}}
  end

  defp payment(_, typed, a),
    do:
      with(
        {:ok, amt} <- refusable(atomic_amount(typed, a.quote_token_decimals)),
        do: {:ok, {:currency, amt}}
      )

  defp review_bid(bid, {:currency, amt}), do: currency_bid(bid, amt)
  defp review_bid(bid, {:usdc, amt, bps}), do: usdc_bid(bid, amt, bps)

  def result(ctx, "bid", logs) do
    with {:ok, c} <- Lab.current(),
         {:ok, {[bid_id, owner_w], [price, amt]}} <-
           LabAbi.event_words(
             Lab.abi!(c, :auction),
             "BidSubmitted(uint256,address,uint256,uint128)",
             logs,
             ctx.auction_address
           ),
         {:ok, owner} <- Abi.word_address(owner_w),
         true <-
           Address.equal?(owner, ctx.signer) and price == ctx.max_price_q96 and
             amt == ctx.amount_atomic do
      placed(ctx, bid_id, amt)
    else
      _ -> nil
    end
  end

  def result(ctx, "usdc_bid", logs) do
    with {:ok, s} <- StocksLab.current(),
         {:ok, {[a_w, o_w, bid_id], [spent, committed, price]}} <-
           LabAbi.event_words(
             StocksLab.abi!(s, :bid_adapter),
             StocksLabAbi.bid_placed_signature(),
             logs,
             ctx.adapter
           ),
         {:ok, auction} <- Abi.word_address(a_w),
         {:ok, owner} <- Abi.word_address(o_w),
         true <-
           Address.equal?(auction, ctx.auction_address) and Address.equal?(owner, ctx.signer) and
             price == ctx.max_price_q96 and spent == ctx.usdc_atomic do
      placed(ctx, bid_id, committed)
    else
      _ -> nil
    end
  end

  def result(_, _, _), do: nil

  defp placed(ctx, id, committed),
    do: %{
      "onchain_bid_id" => "#{id}",
      "amount" => Rpc.format_units(committed, ctx.currency_decimals)
    }

  defp currency_bid(
         %{auction: a, auction_address: addr, signer: signer, snapshot: snap} = bid,
         amt
       ) do
    with :ok <-
           if(snap.currency_balance >= amt, do: :ok, else: unavailable(:amount_above_balance)),
         {:ok, c} <- lab(Lab) do
      exp = DateTime.to_unix(DateTime.utc_now()) + @permit2_seconds

      bid_step =
        LabRpc.abi_step(
          "bid",
          addr,
          Lab.abi!(c, :auction),
          "submitBid(uint256,uint128,address,uint256,bytes)",
          [
            bid.max_price_q96,
            amt,
            signer,
            snap.prev_tick_price_q96,
            "0x"
          ]
        )

      steps =
        LabRpc.erc20_approve(
          "token_approval",
          snap.currency,
          snap.permit2,
          amt,
          snap.token_allowance
        ) ++
          permit2_approval(c, snap, amt, exp) ++ [bid_step]

      {:ok,
       %{
         chain: Client.chain(c),
         steps: steps,
         facts:
           facts(bid, Rpc.format_units(amt, a.quote_token_decimals), a.quote_token_symbol, nil),
         context: context(bid, %{currency_symbol: a.quote_token_symbol, amount_atomic: amt})
       }}
    end
  end

  defp usdc_bid(%{auction: a, snapshot: snap, signer: signer} = bid, usdc_amt, bps) do
    with {:ok, u} <- chain(usdc_snapshot(snap.currency, signer, usdc_amt, a.contracts_version)),
         :ok <- if(u.usdc_balance >= usdc_amt, do: :ok, else: unavailable(:amount_above_balance)),
         {:ok, min_out} <- min_stock_out(u.stock_quote, bps),
         min_units = Rpc.format_units(min_out, a.quote_token_decimals),
         {:ok, c} <- lab(StocksLab) do
      deadline = DateTime.to_unix(DateTime.utc_now()) + @usdc_deadline_seconds

      step =
        LabRpc.abi_step(
          "usdc_bid",
          u.adapter,
          StocksLab.abi!(c, :bid_adapter),
          "bidWithUsdc(address,uint256,uint128,uint256,uint256,uint256)",
          [
            bid.auction_address,
            usdc_amt,
            min_out,
            bid.max_price_q96,
            snap.prev_tick_price_q96,
            deadline
          ]
        )

      appr = LabRpc.erc20_approve("usdc_approval", u.usdc, u.adapter, usdc_amt, u.usdc_allowance)

      {:ok,
       %{
         chain: Client.chain(c),
         steps: appr ++ [step],
         facts:
           bid
           |> facts(Rpc.format_units(usdc_amt, @usdc_decimals), "USDC", min_units)
           |> Map.put(:slippage_percent, BidPrice.slippage_percent(bps)),
         context:
           context(bid, %{currency_symbol: "USDC", adapter: u.adapter, usdc_atomic: usdc_amt})
       }}
    end
  end

  defp facts(%{auction: a, max_price_q96: mp}, pay, pay_sym, min_out),
    do: %{
      pay: pay,
      pay_symbol: pay_sym,
      max_price: BidPrice.decimal(mp, a.quote_token_decimals),
      currency_symbol: a.quote_token_symbol,
      token_symbol: a.token_symbol,
      min_stock_out: min_out
    }

  defp context(bid, fields),
    do:
      Map.merge(
        %{
          auction_id: bid.auction.id,
          auction_address: bid.auction_address,
          signer: bid.signer,
          max_price_q96: bid.max_price_q96,
          max_price: BidPrice.decimal(bid.max_price_q96, bid.auction.quote_token_decimals),
          currency_decimals: bid.auction.quote_token_decimals
        },
        fields
      )

  defp min_stock_out(q, bps) when q > 0 do
    case BidPrice.min_slippage(q, bps) do
      m when m in 1..@uint128_max -> {:ok, m}
      _ -> unavailable(:usdc_route_unavailable)
    end
  end

  defp min_stock_out(_, _), do: unavailable(:usdc_route_unavailable)

  defp permit2_approval(c, snap, amt, exp) do
    if snap.permit2_amount >= amt and
         snap.permit2_expiration >= DateTime.to_unix(DateTime.utc_now()) + @reuse_seconds,
       do: [],
       else: [
         LabRpc.abi_step(
           "permit2_approval",
           snap.permit2,
           Lab.abi!(c, :permit2),
           "approve(address,address,uint160,uint48)",
           [snap.currency, snap.auction, amt, exp]
         )
       ]
  end

  defp lab(mod),
    do: with({:error, _} <- mod.current(), do: unavailable(:bid_preparation_unavailable))

  defp bound_currency(%{currency: cur}, %{quote_token_address: rec}),
    do: if(Address.equal?(cur, rec), do: :ok, else: unavailable(:auction_currency_changed))

  defp bounded_predecessor(%{prev_tick_price_q96: h, predecessor_source: s}, mp)
       when h in 0..@uint256_max and h < mp and is_binary(s) and s != "",
       do: :ok

  defp bounded_predecessor(_, _), do: unavailable(:bid_preparation_unavailable)

  defp auction(aid) do
    case Regents.Autolaunch.get_public_auction(aid, actor: nil) do
      {:ok, nil} -> unavailable(:auction_not_found)
      res -> res
    end
  end

  defp quoted_auction(aid, opts) do
    opts = Keyword.put(opts, :actor, nil)

    case Ash.Type.UUID.cast_input(aid, []) do
      {:ok, id} when is_binary(id) ->
        quoted_auction(Regents.Autolaunch.get_public_auction(id, opts), id, opts)

      _ ->
        {:error, :auction_not_found}
    end
  end

  defp quoted_auction({:ok, %Auction{} = a}, _, _), do: {:ok, a}

  defp quoted_auction({:ok, nil}, id, opts) do
    case Regents.Autolaunch.get_listed_auction(id, opts) do
      {:ok, %Auction{chain_id: cid}} ->
        {:error,
         if(RobinhoodLab.chain?(cid), do: :estimate_not_offered, else: :auction_not_found)}

      {:ok, nil} ->
        {:error, :auction_not_found}

      {:error, _} ->
        {:error, :database_unavailable}
    end
  end

  defp quoted_auction({:error, _}, _, _), do: {:error, :database_unavailable}

  defp verified_treasury(a) do
    cond do
      Lab.test_chain?() ->
        with {:ok, _} <- LaunchOperations.address(a.treasury_address, :invalid_address, Auction),
             do: :ok

      a.kind == :stocks ->
        launchpad_treasury(a)

      true ->
        verified_production_treasury(a)
    end
  end

  defp launchpad_treasury(%{treasury_address: addr, contracts_version: ver}) do
    with {:ok, c} <- StocksLab.current(),
         {:ok, cs} <- StocksLab.contracts(c, ver),
         {:ok, lp} <- Address.normalize(cs.launchpad) do
      if Address.equal?(addr, lp), do: :ok, else: unavailable(:treasury_security_changed)
    else
      _ -> unavailable(:bid_preparation_unavailable)
    end
  end

  defp verified_production_treasury(%{treasury_security_report: r})
       when is_nil(r) or is_struct(r, Ash.NotLoaded),
       do: unavailable(:treasury_report_missing)

  defp verified_production_treasury(%{
         treasury_address: a,
         treasury_security_report: %{address: a} = r
       }),
       do: with({:ok, _} <- TreasurySecurity.revalidate_bound(r), do: :ok)

  defp verified_production_treasury(_), do: unavailable(:treasury_security_changed)

  def atomic_amount(v, dec) when is_binary(v) and is_integer(dec) do
    v = String.trim(v)

    with true <- byte_size(v) <= 100 and v =~ ~r/^\d+(?:\.\d{1,#{dec}})?$/,
         [w | frac] <- String.split(v, "."),
         f = String.pad_trailing(List.first(frac) || "", dec, "0"),
         amt when amt in 1..@uint128_max <- String.to_integer(w <> f) do
      {:ok, amt}
    else
      _ -> {:error, :invalid_amount}
    end
  end

  def atomic_amount(_, _), do: {:error, :invalid_amount}

  def price_q96(v, dec) when is_binary(v) and is_integer(dec) do
    v = String.trim(v)

    with true <- byte_size(v) <= 100 and v =~ ~r/^(?:\d+(?:\.\d+)?|\.\d+)\z/,
         [w | frac] <- String.split(v, "."),
         f = List.first(frac) || "",
         num when num > 0 <- String.to_integer(w <> f) do
      q = div(num * @q96 * Integer.pow(10, dec), Integer.pow(10, byte_size(f) + @new_decimals))
      if q in 1..@uint256_max, do: {:ok, q}, else: {:error, :invalid_price}
    else
      _ -> {:error, :invalid_decimal}
    end
  end

  def price_q96(_, _), do: {:error, :invalid_decimal}

  defp positive_decimal(v, refusal) when is_binary(v) do
    v = String.trim(v)

    with true <- byte_size(v) <= 100 and v =~ ~r/^(?:\d+(?:\.\d+)?|\.\d+)$/,
         {d, ""} <- Decimal.parse(v, max_digits: :infinity),
         :gt <- Decimal.compare(d, 0) do
      {:ok, d}
    else
      _ -> {:error, refusal}
    end
  end

  defp positive_decimal(_, refusal), do: {:error, refusal}

  defp stored_price(v) when is_binary(v) do
    with true <- v =~ ~r/^\d+(?:\.\d+)?$/,
         {d, ""} <- Decimal.parse(v, max_digits: :infinity),
         do: {:ok, d},
         else: (_ -> {:error, :price_unreadable})
  end

  defp stored_price(_), do: {:error, :price_unreadable}

  defp tokens_at(%Decimal{coef: a, exp: ae}, %Decimal{coef: p, exp: pe}) do
    sh = ae + @token_decimals - pe
    u = if sh >= 0, do: div(a * Integer.pow(10, sh), p), else: div(a, p * Integer.pow(10, -sh))
    Decimal.new(1, u, -@token_decimals)
  end

  defp decimal_string(%Decimal{coef: c, exp: e} = d) when e < 0 and rem(c, 10) == 0,
    do: decimal_string(%{d | coef: div(c, 10), exp: e + 1})

  defp decimal_string(d), do: Decimal.to_string(d, :normal)
  defp status_band(false, _, _), do: "inactive"

  defp status_band(true, mp, proj),
    do: if(Decimal.equal?(mp, proj), do: "borderline", else: "active")

  defp chain(r), do: LaunchOperations.chain(r, Auction)
  defp refusable(r), do: LaunchOperations.refusable(r, Auction)
  defp unavailable(r), do: LaunchOperations.unavailable(r, Auction)

  # --- Onchain Bid Snapshots ---

  defp chain_balances(auction, signer, usdc?) do
    with {:ok, held} <- currency_balance(auction, signer),
         {:ok, u_bal} <- usdc_balance(usdc?, signer, held.block, held.opts) do
      {:ok,
       %{currency: held.currency, currency_balance: held.currency_balance, usdc_balance: u_bal}}
    else
      {:error, r} -> {:error, r}
      _ -> {:error, :invalid_chain_response}
    end
  end

  defp chain_snapshot(auction, signer, max_price) do
    with {:ok,
          %{auction: a, config: c, block: blk, opts: o, currency: cur, currency_balance: c_bal}} <-
           currency_balance(auction, signer),
         p2 = Lab.address!(c, :permit2),
         {:ok, t_allow} <-
           LabRpc.call_uint(c, cur, "token", "allowance(address,address)", [signer, p2], blk, o),
         {:ok, [p2_amt, p2_exp, _]} <-
           LabRpc.words(
             c,
             :permit2,
             "allowance(address,address,address)",
             [signer, cur, a],
             3,
             blk,
             o
           ),
         au = &LabRpc.call_uint(c, a, "auction", &1, [], blk, o),
         {:ok, spacing} <- au.("tickSpacing()"),
         {:ok, floor} <- au.("floorPrice()"),
         {:ok, sb} <- au.("startBlock()"),
         :ok <- if(blk.number + 1 >= sb, do: :ok, else: {:error, :bid_preparation_unavailable}),
         {:ok, eb} <- au.("endBlock()"),
         {:ok, clearing} <- clearing_price(c, a, sb, blk, o),
         {:ok, cap} <- au.("MAX_BID_PRICE()"),
         limits = %{
           tick_spacing_q96: spacing,
           floor_price_q96: floor,
           clearing_price_q96: clearing,
           max_bid_price_q96: cap
         },
         {:ok, aligned} <- BidPrice.align(max_price, limits),
         {:ok, prev} <- StockVenue.tick_predecessor(Lab.abi!(c, :auction), a, aligned, blk, o) do
      {:ok,
       Map.merge(limits, %{
         auction: a,
         currency: cur,
         currency_balance: c_bal,
         token_allowance: t_allow,
         permit2_amount: p2_amt,
         permit2_expiration: p2_exp,
         prev_tick_price_q96: prev,
         predecessor_source: "bounded local auction tick walk",
         permit2: p2,
         end_block: eb,
         block: blk
       })}
    else
      {:error, r} -> {:error, r}
      _ -> {:error, :invalid_chain_response}
    end
  end

  defp usdc_snapshot(stock, signer, usdc_amt, ver) do
    with {:ok, c} <- StocksLab.current(),
         {:ok, %{bid_adapter: adp, launchpad: lp, abis: abis}} <- StocksLab.contracts(c, ver),
         o = StocksLab.rpc_opts(c),
         {:ok, blk} <- Rpc.latest_block(o),
         usdc = StocksLab.address!(c, :usdc),
         :ok <- LabRpc.ensure_contract(adp, blk, o),
         {:ok, [adm, _, rt_w]} <-
           LabRpc.abi_words(lp, abis["launchpad"], "stockAdmission(address)", [stock], 3, blk, o),
         true <- adm != 0,
         {:ok, rt} <- Abi.word_address(rt_w),
         erc = StocksLab.abi!(c, :erc20),
         {:ok, u_bal} <- LabRpc.abi_uint(usdc, erc, "balanceOf(address)", [signer], blk, o),
         {:ok, u_allow} <-
           LabRpc.abi_uint(usdc, erc, "allowance(address,address)", [signer, adp], blk, o),
         {:ok, sq} <-
           LabRpc.abi_uint(
             rt,
             StocksLab.abi!(c, :route),
             "quoteExactIn(address,address,uint256)",
             [usdc, stock, usdc_amt],
             blk,
             o
           ) do
      {:ok,
       %{
         usdc: usdc,
         adapter: adp,
         route: rt,
         usdc_balance: u_bal,
         usdc_allowance: u_allow,
         stock_quote: sq
       }}
    else
      false -> {:error, :stock_not_admitted}
      {:error, :stocks_deployment_missing} -> {:error, :usdc_bids_unavailable}
      {:error, r} -> {:error, r}
      _ -> {:error, :invalid_chain_response}
    end
  end

  defp currency_balance(auction, signer) do
    with {:ok, a} <- Address.normalize(auction),
         {:ok, c, blk, o} <- LabRpc.current([:regent, :permit2]),
         :ok <- LabRpc.ensure_contract(a, blk, o),
         {:ok, cur} <- LabRpc.abi_address(a, Lab.abi!(c, :auction), "currency()", [], blk, o),
         {:ok, bal} <- LabRpc.call_uint(c, cur, "token", "balanceOf(address)", [signer], blk, o) do
      {:ok, %{auction: a, config: c, block: blk, opts: o, currency: cur, currency_balance: bal}}
    end
  end

  defp clearing_price(c, a, sb, %{number: n} = blk, o) when n < sb,
    do: LabRpc.call_uint(c, a, "auction", "clearingPrice()", [], blk, o)

  defp clearing_price(c, a, _, blk, o),
    do:
      with(
        {:ok, [cl | _]} <- LabRpc.call_words(c, a, "auction", "checkpoint()", [], 6, blk, o),
        do: {:ok, cl}
      )

  defp usdc_balance(false, _, _, _), do: {:ok, nil}

  defp usdc_balance(true, signer, blk, o),
    do:
      with(
        {:ok, c} <- StocksLab.current(),
        do:
          LabRpc.abi_uint(
            StocksLab.address!(c, :usdc),
            StocksLab.abi!(c, :erc20),
            "balanceOf(address)",
            [signer],
            blk,
            o
          )
      )
end
