defmodule Regents.Autolaunch.CoveredCalls.Steps do
  @moduledoc false

  alias Regents.Autolaunch.Chain.{Client, DefiCodec}
  alias Regents.Autolaunch.CoveredCalls.{Chain, Deployment, Terms}

  @kinds ~w(list fill cancel exercise claim collect_strike bid raise_bid cancel_bid refund_bid sell_to_bid)a
  @type prepared :: map()

  def kinds, do: @kinds

  def prepare(%{kind: kind, symbol: symbol} = request, signer) when kind in @kinds do
    with {:ok, config} <- Deployment.current(),
         {:ok, market} <- Deployment.market(symbol),
         {:ok, block, opts} <- Chain.latest(config.lab),
         {:ok, built} <- build(kind, request, market, signer, block, opts) do
      {:ok,
       Map.merge(built, %{
         kind: kind,
         chain: Client.chain(config.lab),
         market: Deployment.identity(market)
       })}
    end
  end

  def prepare(_request, _signer), do: {:error, :unknown_action}

  defp build(:list, req, market, signer, block, opts) do
    with {:ok, amount} <- positive(req[:amount]),
         {:ok, strike} <- positive(req[:strike_per_token]),
         {:ok, premium} <- positive(req[:premium_per_token]),
         {:ok, expiry} <- expiry(req[:expiry], block),
         {:ok, _unit} <- Chain.unit(market, block, opts),
         {:ok, eff} <- Chain.effective_at(market, block, opts),
         {:ok, stock} <- Chain.funds(market.stock, signer, market.contract, block, opts) do
      blocked =
        first_block([
          {Terms.corporate_action?(eff, expiry, block.timestamp), :corporate_action},
          {stock.balance < amount, :not_enough_stock},
          {stock.allowance < amount, :approve_first}
        ])

      approved_call(
        {"stock_approval", market.stock, amount, stock.allowance},
        {"list", "list(uint256,uint256,uint256,uint64)", [amount, strike, premium, expiry]},
        market,
        blocked,
        %{amount: amount, strike_per_token: strike, premium_per_token: premium, expiry: expiry}
      )
    end
  end

  defp build(:fill, req, market, signer, block, opts) do
    with {:ok, amount} <- positive(req[:amount]),
         {:ok, l} <- listing(market, req, block, opts),
         {:ok, unit} <- Chain.unit(market, block, opts),
         {:ok, eff} <- Chain.effective_at(market, block, opts),
         {:ok, usdc} <- usdc(market, signer, block, opts) do
      premium = Terms.usdc_for(amount, l.premium_per_token, unit)

      blocked =
        first_block([
          {block.timestamp >= l.expiry, :fills_closed},
          {Terms.corporate_action?(eff, l.expiry, block.timestamp), :corporate_action},
          {Terms.available(l) < amount, :sold_out},
          {usdc.balance < premium, :not_enough_usdc},
          {usdc.allowance < premium, :approve_first}
        ])

      approved_call(
        {"usdc_approval", usdc.token, premium, usdc.allowance},
        {"fill", "fill(uint256,uint256)", [l.id, amount]},
        market,
        blocked,
        %{
          listing_id: l.id,
          amount: amount,
          premium: premium,
          fee: Terms.fee(premium),
          strike: Terms.usdc_for(amount, l.strike_per_token, unit),
          expiry: l.expiry
        }
      )
    end
  end

  defp build(:exercise, req, market, signer, block, opts) do
    with {:ok, amount} <- positive(req[:amount]),
         {:ok, l} <- listing(market, req, block, opts),
         {:ok, pos} <- Chain.position(market, l.id, signer, block, opts),
         {:ok, unit} <- Chain.unit(market, block, opts),
         {:ok, usdc} <- usdc(market, signer, block, opts) do
      strike = Terms.usdc_for(amount, l.strike_per_token, unit)

      blocked =
        first_block([
          {block.timestamp < l.expiry, :exercise_not_open},
          {Terms.stage(l, block.timestamp) == :closed, :exercise_closed},
          {pos.held < amount, :more_than_held},
          {usdc.balance < strike, :not_enough_usdc},
          {usdc.allowance < strike, :approve_first}
        ])

      approved_call(
        {"usdc_approval", usdc.token, strike, usdc.allowance},
        {"exercise", "exercise(uint256,uint256)", [l.id, amount]},
        market,
        blocked,
        %{listing_id: l.id, amount: amount, strike: strike, expiry: l.expiry}
      )
    end
  end

  defp build(:cancel, req, market, signer, block, opts) do
    with {:ok, l} <- listing(market, req, block, opts) do
      blocked =
        first_block([
          {l.seller != signer, :not_seller},
          {Terms.available(l) == 0 or l.stock_returned, :nothing_to_cancel}
        ])

      one_call(:cancel, "cancel(uint256)", {:listing_id, l.id}, market, blocked, %{
        unsold: Terms.available(l)
      })
    end
  end

  defp build(:claim, req, market, signer, block, opts) do
    with {:ok, l} <- listing(market, req, block, opts),
         {:ok, pos} <- Chain.position(market, l.id, signer, block, opts) do
      blocked = if pos.claimable == 0, do: :nothing_to_claim

      one_call(:claim, "claim(uint256)", {:listing_id, l.id}, market, blocked, %{
        amount: pos.claimable
      })
    end
  end

  defp build(:collect_strike, req, market, signer, block, opts) do
    with {:ok, l} <- listing(market, req, block, opts) do
      due = Terms.strike_due(l)
      blocked = first_block([{l.seller != signer, :not_seller}, {due == 0, :nothing_to_collect}])

      one_call(:collect_strike, "collectStrike(uint256)", {:listing_id, l.id}, market, blocked, %{
        amount: due
      })
    end
  end

  defp build(:bid, req, market, signer, block, opts) do
    with {:ok, amount} <- positive(req[:amount]),
         {:ok, strike} <- positive(req[:strike_per_token]),
         {:ok, premium} <- positive(req[:premium_per_token]),
         {:ok, expiry} <- expiry(req[:expiry], block),
         {:ok, unit} <- Chain.unit(market, block, opts),
         {:ok, eff} <- Chain.effective_at(market, block, opts),
         {:ok, usdc} <- usdc(market, signer, block, opts) do
      escrow = Terms.usdc_for(amount, premium, unit)
      min_sale = Terms.min_sale(amount, unit)

      blocked =
        first_block([
          {Terms.corporate_action?(eff, expiry, block.timestamp), :corporate_action},
          {usdc.balance < escrow, :not_enough_usdc},
          {usdc.allowance < escrow, :approve_first}
        ])

      approved_call(
        {"usdc_approval", usdc.token, escrow, usdc.allowance},
        {"bid", "bid(uint256,uint256,uint256,uint64,uint256)",
         [amount, strike, premium, expiry, min_sale]},
        market,
        blocked,
        %{
          amount: amount,
          strike_per_token: strike,
          premium_per_token: premium,
          expiry: expiry,
          min_sale: min_sale,
          escrow: escrow
        }
      )
    end
  end

  defp build(:raise_bid, req, market, signer, block, opts) do
    with {:ok, amount} <- positive(req[:amount]),
         {:ok, b} <- bid(market, req, block, opts),
         {:ok, unit} <- Chain.unit(market, block, opts),
         {:ok, eff} <- Chain.effective_at(market, block, opts),
         {:ok, usdc} <- usdc(market, signer, block, opts) do
      escrow = Terms.raise_cost(b, amount, unit)

      blocked =
        first_block([
          {b.bidder != signer, :not_bidder},
          {block.timestamp >= b.expiry, :bid_expired},
          {Terms.corporate_action?(eff, b.expiry, block.timestamp), :corporate_action},
          {usdc.balance < escrow, :not_enough_usdc},
          {usdc.allowance < escrow, :approve_first}
        ])

      approved_call(
        {"usdc_approval", usdc.token, escrow, usdc.allowance},
        {"raise_bid", "raiseBid(uint256,uint256)", [b.id, amount]},
        market,
        blocked,
        %{bid_id: b.id, amount: amount, escrow: escrow, expiry: b.expiry}
      )
    end
  end

  defp build(:sell_to_bid, req, market, signer, block, opts) do
    with {:ok, amount} <- positive(req[:amount]),
         {:ok, b} <- bid(market, req, block, opts),
         {:ok, unit} <- Chain.unit(market, block, opts),
         {:ok, eff} <- Chain.effective_at(market, block, opts),
         {:ok, stock} <- Chain.funds(market.stock, signer, market.contract, block, opts) do
      sale = Terms.sale(b, amount, unit)
      left = Terms.available(b)

      blocked =
        first_block([
          {block.timestamp >= b.expiry, :bid_expired},
          {left < amount, :more_than_bid},
          {amount < b.min_sale and amount != left, :below_minimum_sale},
          {Terms.corporate_action?(eff, b.expiry, block.timestamp), :corporate_action},
          {stock.balance < amount, :not_enough_stock},
          {stock.allowance < amount, :approve_first}
        ])

      approved_call(
        {"stock_approval", market.stock, amount, stock.allowance},
        {"sell_to_bid", "sellToBid(uint256,uint256)", [b.id, amount]},
        market,
        blocked,
        %{
          bid_id: b.id,
          amount: amount,
          premium: sale.premium,
          fee: sale.fee,
          receive: sale.receive,
          strike: Terms.usdc_for(amount, b.strike_per_token, unit),
          expiry: b.expiry
        }
      )
    end
  end

  defp build(:cancel_bid, req, market, signer, block, opts) do
    with {:ok, b} <- bid(market, req, block, opts),
         {:ok, unit} <- Chain.unit(market, block, opts) do
      blocked =
        first_block([
          {b.bidder != signer, :not_bidder},
          {Terms.available(b) == 0, :nothing_to_cancel}
        ])

      one_call(:cancel_bid, "cancelBid(uint256)", {:bid_id, b.id}, market, blocked, %{
        unsold: Terms.available(b),
        released: Terms.escrow_left(b, unit)
      })
    end
  end

  defp build(:refund_bid, req, market, signer, block, opts) do
    with {:ok, b} <- bid(market, req, block, opts),
         {:ok, ref} <- Chain.refundable(market, b.id, block, opts) do
      blocked = first_block([{b.bidder != signer, :not_bidder}, {ref == 0, :nothing_to_refund}])

      one_call(:refund_bid, "refundBid(uint256)", {:bid_id, b.id}, market, blocked, %{amount: ref})
    end
  end

  defp approved_call(
         {app_name, token, spend, allowance},
         {step_name, sig, args},
         market,
         blocked,
         facts
       ) do
    {:ok,
     %{
       steps: [
         DefiCodec.approve_step(app_name, token, market.contract, spend),
         DefiCodec.call_step(step_name, market.contract, sig, args)
       ],
       blocked: blocked,
       approved: allowance >= spend,
       facts: facts
     }}
  end

  defp one_call(kind, sig, {key, id}, market, blocked, facts) do
    {:ok,
     %{
       steps: [DefiCodec.call_step(Atom.to_string(kind), market.contract, sig, [id])],
       blocked: blocked,
       approved: true,
       facts: Map.put(facts, key, id)
     }}
  end

  defp first_block(checks), do: Enum.find_value(checks, fn {cond?, reason} -> cond? && reason end)

  defp listing(market, %{listing_id: id}, block, opts) when is_integer(id) and id > 0,
    do: Chain.listing(market, id, block, opts)

  defp listing(_, _, _, _), do: {:error, :unknown_listing}

  defp bid(market, %{bid_id: id}, block, opts) when is_integer(id) and id > 0,
    do: Chain.bid(market, id, block, opts)

  defp bid(_, _, _, _), do: {:error, :unknown_bid}

  defp usdc(market, signer, block, opts) do
    with {:ok, token} <- Chain.usdc(market, block, opts),
         {:ok, funds} <- Chain.funds(token, signer, market.contract, block, opts),
         do: {:ok, Map.put(funds, :token, token)}
  end

  defp expiry(expiry, block) do
    cond do
      expiry in Terms.expiries(block.timestamp) -> {:ok, expiry}
      is_integer(expiry) and expiry <= block.timestamp -> {:error, :expiry_passed}
      true -> {:error, :expiry_not_offered}
    end
  end

  defp positive(value) when is_integer(value) and value > 0, do: {:ok, value}
  defp positive(_value), do: {:error, :invalid_amount}
end
