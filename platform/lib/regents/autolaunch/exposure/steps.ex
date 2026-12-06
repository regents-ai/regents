defmodule Regents.Autolaunch.Exposure.Steps do
  @moduledoc false
  alias Regents.Autolaunch.Chain.{Client, DefiCodec}
  alias Regents.Autolaunch.Exposure.{Chain, Deployment}

  @kinds [:buy, :sell, :mint, :redeem, :update, :end]
  @usdc_decimals 6
  @slippage_bps 200
  @swap_window 20 * 60
  @swap "swapExactTokensForTokens(uint256,uint256,(address,address,bool,address)[],address,uint256)"
  @max_staleness 84 * 3_600

  def kinds, do: @kinds

  def prepare(%{kind: kind, series: addr} = req, signer) when kind in @kinds do
    with {:ok, cfg} <- Deployment.current(),
         {:ok, addr} <- Deployment.series(addr),
         {:ok, blk, opts} <- Chain.latest(cfg.lab),
         {:ok, s} <- Chain.series(addr, cfg, blk, opts),
         {:ok, built} <- build(kind, req, s, cfg, signer, blk, opts),
         do: {:ok, Map.merge(built, %{kind: kind, chain: Client.chain(cfg.lab)})}
  end

  def prepare(_, _), do: {:error, :unknown_action}

  defp build(k, req, s, cfg, sg, blk, opts) when k in [:buy, :sell],
    do: trade(k, req, s, cfg, sg, blk, opts)

  defp build(k, req, s, _, sg, blk, opts), do: build(k, req, s, sg, blk, opts)

  defp build(:mint, req, s, signer, blk, opts) do
    with {:ok, amt} <- pos(req[:amount]),
         {:ok, w} <- Chain.holdings(s, signer, blk, opts) do
      room = max(s.deposit_cap - s.accounted, 0)

      blocked =
        Enum.find_value(
          [
            {s.status == :pending, :not_open},
            {s.status == :ended, :ended},
            {s.held < s.accounted, :backing_short},
            {amt > room, :above_cap},
            {w.stock < amt, :not_enough_stock},
            {w.allowance < amt, :approve_first}
          ],
          fn {c?, r} -> c? && r end
        )

      {:ok,
       built(
         [
           DefiCodec.approve_step("stock_approval", s.stock.address, s.address, amt),
           DefiCodec.call_step("mint", s.address, "mint(uint256)", [amt])
         ],
         blocked,
         %{amount: amt, room: room},
         w.allowance >= amt
       )}
    end
  end

  defp build(:redeem, req, s, signer, blk, opts) do
    with {:ok, on, ses} <- amounts(req),
         {:ok, w} <- Chain.holdings(s, signer, blk, opts) do
      owed = owed(s, on, ses)
      paid = owed && Chain.ledger_paid(owed, s.held, s.accounted)

      {:ok,
       built(
         [DefiCodec.call_step("redeem", s.address, "redeem(uint256,uint256)", [on, ses])],
         redeem_blocked(w, {on, ses}, owed, paid),
         %{overnight: on, session: ses, paid: paid}
       )}
    end
  end

  defp build(k, _, %{next: nil}, _, _, _) when k in [:update, :end],
    do: {:ok, built([], :ended, %{})}

  defp build(:update, _, %{next: next} = s, _, blk, opts) do
    with {:ok, p} <- Chain.recorded(s, next.at, next.index, blk, opts) do
      cond do
        not next.due? -> {:ok, update([settle(s)], :too_early, next, nil)}
        p.price != 0 -> {:ok, update([settle(s)], late(p, next), next, p)}
        blk.timestamp > next.deadline -> {:ok, update([settle(s)], :missed_deadline, next, nil)}
        true -> record(s, next, blk, opts)
      end
    end
  end

  defp build(:end, _, %{next: next} = s, _, blk, opts) do
    with {:ok, p} <- Chain.recorded(s, next.at, next.index, blk, opts) do
      blocked =
        cond do
          p.price != 0 and p.finalized_at <= next.deadline -> :price_available
          blk.timestamp <= next.deadline -> :not_overdue
          true -> nil
        end

      {:ok,
       built(
         [DefiCodec.call_step("end", s.address, "endOnMissingPrint()", [])],
         blocked,
         %{at: next.at, deadline: next.deadline}
       )}
    end
  end

  defp trade(k, req, s, cfg, signer, blk, opts) do
    with {:ok, leg} <- leg(req[:leg]),
         {:ok, amt} <- pos(req[:amount]),
         {:ok, w} <- Chain.trade_position(s, cfg, leg, signer, blk, opts),
         sd = side(k, Map.fetch!(s, leg).address, cfg, w),
         {:ok, out} <-
           if(w.pool, do: Chain.amount_out(w.pool, amt, sd.token_in, blk, opts), else: {:ok, nil}) do
      min_o = least(out)

      {:ok,
       built(
         swap(k, sd, amt, min_o, cfg, signer, blk),
         trade_blocked(k, {out, min_o}, sd, amt),
         %{
           leg: leg,
           amount: amt,
           expected: out,
           minimum: min_o,
           usdc_decimals: @usdc_decimals,
           slippage_bps: @slippage_bps
         },
         sd.allowance >= amt
       )}
    end
  end

  defp side(k, tok, cfg, w) do
    {tin, tout, h, al, ap} =
      if k == :buy,
        do: {cfg.usdc, tok, w.usdc, w.usdc_allowance, "usdc_approval"},
        else: {tok, cfg.usdc, w.leg, w.leg_allowance, "token_approval"}

    %{token_in: tin, token_out: tout, held: h, allowance: al, approval: ap}
  end

  defp least(nil), do: nil

  defp least(out) do
    case div(out * (10_000 - @slippage_bps), 10_000) do
      0 -> nil
      m -> m
    end
  end

  defp swap(_, _, _, nil, _, _, _), do: []

  defp swap(k, sd, amt, min_o, cfg, sg, blk) do
    route = {sd.token_in, sd.token_out, false, cfg.pool_factory}

    [
      DefiCodec.approve_step(sd.approval, sd.token_in, cfg.router, amt),
      DefiCodec.call_step("#{k}", cfg.router, @swap, [
        amt,
        min_o,
        [route],
        sg,
        blk.timestamp + @swap_window
      ])
    ]
  end

  defp trade_blocked(_, {nil, _}, _, _), do: :no_liquidity
  defp trade_blocked(_, {_, nil}, _, _), do: :too_small
  defp trade_blocked(:buy, _, %{held: h}, a) when h < a, do: :not_enough_usdc
  defp trade_blocked(:sell, _, %{held: h}, a) when h < a, do: :more_than_held
  defp trade_blocked(_, _, %{allowance: al}, a) when al < a, do: :approve_first
  defp trade_blocked(_, _, _, _), do: nil
  defp leg(l) when l in [:overnight, :session], do: {:ok, l}
  defp leg(_), do: {:error, :leg_required}
  defp owed(%{status: :ended} = s, o, se), do: Chain.owed(s, o, se)
  defp owed(s, p, p), do: Chain.owed(s, p, p)
  defp owed(_, _, _), do: nil

  defp redeem_blocked(w, {o, se}, owed, paid) do
    cond do
      is_nil(owed) -> :pair_required
      o > w.overnight or se > w.session -> :more_than_held
      paid == 0 and owed != 0 -> :backing_short
      true -> nil
    end
  end

  defp late(%{finalized_at: at}, %{deadline: dl}) when at > dl, do: :missed_deadline
  defp late(_, _), do: nil

  defp record(s, next, blk, opts) do
    case Chain.round_in_force(s, next.at, blk, opts) do
      {:ok, %{round: r, updated_at: upd}} ->
        st =
          DefiCodec.call_step("record", s.oracle, "record(uint64,bool,uint64)", [
            next.at,
            next.open?,
            r
          ])

        {:ok,
         update([st, settle(s)], if(next.at - upd > @max_staleness, do: :price_too_old), next, %{
           round: r,
           updated_at: upd
         })}

      {:error, :no_round} ->
        {:ok, update([settle(s)], :price_too_old, next, nil)}

      err ->
        err
    end
  end

  defp settle(s), do: DefiCodec.call_step("settle", s.address, "settle()", [])

  defp built(steps, blocked, facts, approved \\ true),
    do: %{steps: steps, blocked: blocked, approved: approved, facts: facts}

  defp update(steps, blocked, next, src),
    do:
      built(steps, blocked, %{
        at: next.at,
        kind: if(next.open?, do: :open, else: :close),
        recordable_at: next.recordable_at,
        source: src && Map.take(src, [:round, :round_id, :updated_at, :price])
      })

  defp amounts(%{overnight: o, session: s})
       when is_integer(o) and is_integer(s) and o >= 0 and s >= 0 and o + s > 0, do: {:ok, o, s}

  defp amounts(_), do: {:error, :invalid_amount}
  defp pos(v) when is_integer(v) and v > 0, do: {:ok, v}
  defp pos(_), do: {:error, :invalid_amount}
end
