defmodule Regents.Autolaunch.CoveredCalls.Steps do
  @moduledoc false
  alias Regents.Autolaunch.Chain.{Client, DefiCodec}
  alias Regents.Autolaunch.CoveredCalls.{Chain, Deployment, Terms}

  @kinds ~w(list fill cancel exercise claim collect_strike bid raise_bid cancel_bid refund_bid sell_to_bid)a
  @type prepared :: map()

  def kinds, do: @kinds

  def prepare(%{kind: kind, symbol: sym} = req, signer) when kind in @kinds do
    with {:ok, cfg} <- Deployment.current(),
         {:ok, m} <- Deployment.market(sym),
         {:ok, blk, opts} <- Chain.latest(cfg.lab),
         {:ok, built} <- build(kind, req, m, signer, blk, opts),
         do:
           {:ok,
            Map.merge(built, %{
              kind: kind,
              chain: Client.chain(cfg.lab),
              market: Deployment.identity(m)
            })}
  end

  def prepare(_, _), do: {:error, :unknown_action}

  defp build(:list, req, m, signer, blk, opts) do
    with {:ok, amt} <- pos(req[:amount]),
         {:ok, strike} <- pos(req[:strike_per_token]),
         {:ok, prem} <- pos(req[:premium_per_token]),
         {:ok, exp} <- expiry(req[:expiry], blk),
         {:ok, _} <- Chain.unit(m, blk, opts),
         {:ok, eff} <- Chain.effective_at(m, blk, opts),
         {:ok, stk} <- Chain.funds(m.stock, signer, m.contract, blk, opts) do
      b =
        first_block([
          {Terms.corporate_action?(eff, exp, blk.timestamp), :corporate_action},
          {stk.balance < amt, :not_enough_stock},
          {stk.allowance < amt, :approve_first}
        ])

      approved_call(
        {"stock_approval", m.stock, amt, stk.allowance},
        {"list", "list(uint256,uint256,uint256,uint64)", [amt, strike, prem, exp]},
        m,
        b,
        %{
          amount: amt,
          strike_per_token: strike,
          premium_per_token: prem,
          expiry: exp
        }
      )
    end
  end

  defp build(:fill, req, m, signer, blk, opts) do
    with {:ok, amt} <- pos(req[:amount]),
         {:ok, l} <- listing(m, req, blk, opts),
         {:ok, unit} <- Chain.unit(m, blk, opts),
         {:ok, eff} <- Chain.effective_at(m, blk, opts),
         {:ok, u} <- usdc(m, signer, blk, opts) do
      prem = Terms.usdc_for(amt, l.premium_per_token, unit)

      b =
        first_block([
          {blk.timestamp >= l.expiry, :fills_closed},
          {Terms.corporate_action?(eff, l.expiry, blk.timestamp), :corporate_action},
          {Terms.available(l) < amt, :sold_out},
          {u.balance < prem, :not_enough_usdc},
          {u.allowance < prem, :approve_first}
        ])

      approved_call(
        {"usdc_approval", u.token, prem, u.allowance},
        {"fill", "fill(uint256,uint256)", [l.id, amt]},
        m,
        b,
        %{
          listing_id: l.id,
          amount: amt,
          premium: prem,
          fee: Terms.fee(prem),
          strike: Terms.usdc_for(amt, l.strike_per_token, unit),
          expiry: l.expiry
        }
      )
    end
  end

  defp build(:exercise, req, m, signer, blk, opts) do
    with {:ok, amt} <- pos(req[:amount]),
         {:ok, l} <- listing(m, req, blk, opts),
         {:ok, p} <- Chain.position(m, l.id, signer, blk, opts),
         {:ok, unit} <- Chain.unit(m, blk, opts),
         {:ok, u} <- usdc(m, signer, blk, opts) do
      strike = Terms.usdc_for(amt, l.strike_per_token, unit)

      b =
        first_block([
          {blk.timestamp < l.expiry, :exercise_not_open},
          {Terms.stage(l, blk.timestamp) == :closed, :exercise_closed},
          {p.held < amt, :more_than_held},
          {u.balance < strike, :not_enough_usdc},
          {u.allowance < strike, :approve_first}
        ])

      approved_call(
        {"usdc_approval", u.token, strike, u.allowance},
        {"exercise", "exercise(uint256,uint256)", [l.id, amt]},
        m,
        b,
        %{
          listing_id: l.id,
          amount: amt,
          strike: strike,
          expiry: l.expiry
        }
      )
    end
  end

  defp build(:cancel, req, m, signer, blk, opts) do
    with {:ok, l} <- listing(m, req, blk, opts) do
      avail = Terms.available(l)

      b =
        first_block([
          {l.seller != signer, :not_seller},
          {avail == 0 or l.stock_returned, :nothing_to_cancel}
        ])

      one_call(:cancel, "cancel(uint256)", {:listing_id, l.id}, m, b, %{unsold: avail})
    end
  end

  defp build(:claim, req, m, signer, blk, opts) do
    with {:ok, l} <- listing(m, req, blk, opts),
         {:ok, p} <- Chain.position(m, l.id, signer, blk, opts) do
      one_call(
        :claim,
        "claim(uint256)",
        {:listing_id, l.id},
        m,
        if(p.claimable == 0, do: :nothing_to_claim),
        %{amount: p.claimable}
      )
    end
  end

  defp build(:collect_strike, req, m, signer, blk, opts) do
    with {:ok, l} <- listing(m, req, blk, opts) do
      due = Terms.strike_due(l)
      b = first_block([{l.seller != signer, :not_seller}, {due == 0, :nothing_to_collect}])

      one_call(:collect_strike, "collectStrike(uint256)", {:listing_id, l.id}, m, b, %{
        amount: due
      })
    end
  end

  defp build(:bid, req, m, signer, blk, opts) do
    with {:ok, amt} <- pos(req[:amount]),
         {:ok, strike} <- pos(req[:strike_per_token]),
         {:ok, prem} <- pos(req[:premium_per_token]),
         {:ok, exp} <- expiry(req[:expiry], blk),
         {:ok, unit} <- Chain.unit(m, blk, opts),
         {:ok, eff} <- Chain.effective_at(m, blk, opts),
         {:ok, u} <- usdc(m, signer, blk, opts) do
      esc = Terms.usdc_for(amt, prem, unit)
      min_s = Terms.min_sale(amt, unit)

      b =
        first_block([
          {Terms.corporate_action?(eff, exp, blk.timestamp), :corporate_action},
          {u.balance < esc, :not_enough_usdc},
          {u.allowance < esc, :approve_first}
        ])

      approved_call(
        {"usdc_approval", u.token, esc, u.allowance},
        {"bid", "bid(uint256,uint256,uint256,uint64,uint256)", [amt, strike, prem, exp, min_s]},
        m,
        b,
        %{
          amount: amt,
          strike_per_token: strike,
          premium_per_token: prem,
          expiry: exp,
          min_sale: min_s,
          escrow: esc
        }
      )
    end
  end

  defp build(:raise_bid, req, m, signer, blk, opts) do
    with {:ok, amt} <- pos(req[:amount]),
         {:ok, bid} <- bid(m, req, blk, opts),
         {:ok, unit} <- Chain.unit(m, blk, opts),
         {:ok, eff} <- Chain.effective_at(m, blk, opts),
         {:ok, u} <- usdc(m, signer, blk, opts) do
      esc = Terms.raise_cost(bid, amt, unit)

      b =
        first_block([
          {bid.bidder != signer, :not_bidder},
          {blk.timestamp >= bid.expiry, :bid_expired},
          {Terms.corporate_action?(eff, bid.expiry, blk.timestamp), :corporate_action},
          {u.balance < esc, :not_enough_usdc},
          {u.allowance < esc, :approve_first}
        ])

      approved_call(
        {"usdc_approval", u.token, esc, u.allowance},
        {"raise_bid", "raiseBid(uint256,uint256)", [bid.id, amt]},
        m,
        b,
        %{
          bid_id: bid.id,
          amount: amt,
          escrow: esc,
          expiry: bid.expiry
        }
      )
    end
  end

  defp build(:sell_to_bid, req, m, signer, blk, opts) do
    with {:ok, amt} <- pos(req[:amount]),
         {:ok, bid} <- bid(m, req, blk, opts),
         {:ok, unit} <- Chain.unit(m, blk, opts),
         {:ok, eff} <- Chain.effective_at(m, blk, opts),
         {:ok, stk} <- Chain.funds(m.stock, signer, m.contract, blk, opts) do
      sale = Terms.sale(bid, amt, unit)
      left = Terms.available(bid)

      b =
        first_block([
          {blk.timestamp >= bid.expiry, :bid_expired},
          {left < amt, :more_than_bid},
          {amt < bid.min_sale and amt != left, :below_minimum_sale},
          {Terms.corporate_action?(eff, bid.expiry, blk.timestamp), :corporate_action},
          {stk.balance < amt, :not_enough_stock},
          {stk.allowance < amt, :approve_first}
        ])

      approved_call(
        {"stock_approval", m.stock, amt, stk.allowance},
        {"sell_to_bid", "sellToBid(uint256,uint256)", [bid.id, amt]},
        m,
        b,
        %{
          bid_id: bid.id,
          amount: amt,
          premium: sale.premium,
          fee: sale.fee,
          receive: sale.receive,
          strike: Terms.usdc_for(amt, bid.strike_per_token, unit),
          expiry: bid.expiry
        }
      )
    end
  end

  defp build(:cancel_bid, req, m, signer, blk, opts) do
    with {:ok, bid} <- bid(m, req, blk, opts),
         {:ok, unit} <- Chain.unit(m, blk, opts) do
      avail = Terms.available(bid)
      b = first_block([{bid.bidder != signer, :not_bidder}, {avail == 0, :nothing_to_cancel}])

      one_call(:cancel_bid, "cancelBid(uint256)", {:bid_id, bid.id}, m, b, %{
        unsold: avail,
        released: Terms.escrow_left(bid, unit)
      })
    end
  end

  defp build(:refund_bid, req, m, signer, blk, opts) do
    with {:ok, bid} <- bid(m, req, blk, opts),
         {:ok, ref} <- Chain.refundable(m, bid.id, blk, opts) do
      b = first_block([{bid.bidder != signer, :not_bidder}, {ref == 0, :nothing_to_refund}])
      one_call(:refund_bid, "refundBid(uint256)", {:bid_id, bid.id}, m, b, %{amount: ref})
    end
  end

  defp approved_call({aname, tok, spend, allow}, {sname, sig, args}, m, blocked, facts) do
    {:ok,
     %{
       steps: [
         DefiCodec.approve_step(aname, tok, m.contract, spend),
         DefiCodec.call_step(sname, m.contract, sig, args)
       ],
       blocked: blocked,
       approved: allow >= spend,
       facts: facts
     }}
  end

  defp one_call(kind, sig, {k, id}, m, blocked, facts),
    do:
      {:ok,
       %{
         steps: [DefiCodec.call_step("#{kind}", m.contract, sig, [id])],
         blocked: blocked,
         approved: true,
         facts: Map.put(facts, k, id)
       }}

  defp first_block(cs), do: Enum.find_value(cs, fn {c?, r} -> c? && r end)

  defp listing(m, %{listing_id: id}, blk, opts) when is_integer(id) and id > 0,
    do: Chain.listing(m, id, blk, opts)

  defp listing(_, _, _, _), do: {:error, :unknown_listing}

  defp bid(m, %{bid_id: id}, blk, opts) when is_integer(id) and id > 0,
    do: Chain.bid(m, id, blk, opts)

  defp bid(_, _, _, _), do: {:error, :unknown_bid}

  defp usdc(m, signer, blk, opts) do
    with {:ok, tok} <- Chain.usdc(m, blk, opts),
         {:ok, f} <- Chain.funds(tok, signer, m.contract, blk, opts),
         do: {:ok, Map.put(f, :token, tok)}
  end

  defp expiry(exp, blk) do
    cond do
      exp in Terms.expiries(blk.timestamp) -> {:ok, exp}
      is_integer(exp) and exp <= blk.timestamp -> {:error, :expiry_passed}
      true -> {:error, :expiry_not_offered}
    end
  end

  defp pos(v) when is_integer(v) and v > 0, do: {:ok, v}
  defp pos(_), do: {:error, :invalid_amount}
end
