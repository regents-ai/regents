defmodule Regents.Autolaunch.Exposure.Steps do
  @moduledoc false

  alias Regents.Autolaunch.Chain.{Client, DefiCodec}
  alias Regents.Autolaunch.Exposure.{Chain, Deployment, Ledger}

  @kinds [:buy, :sell, :mint, :redeem, :update, :end]
  @usdc_decimals 6
  @slippage_bps 200
  @swap_window 20 * 60
  @swap "swapExactTokensForTokens(uint256,uint256,(address,address,bool,address)[],address,uint256)"
  @max_staleness 84 * 3_600

  @type prepared :: map()

  def kinds, do: @kinds

  def prepare(%{kind: kind, series: address} = request, signer) when kind in @kinds do
    with {:ok, config} <- Deployment.current(),
         {:ok, address} <- Deployment.series(address),
         {:ok, block, opts} <- Chain.latest(config.lab),
         {:ok, series} <- Chain.series(address, config, block, opts),
         {:ok, built} <- build(kind, request, series, config, signer, block, opts) do
      {:ok, Map.merge(built, %{kind: kind, chain: Client.chain(config.lab)})}
    end
  end

  def prepare(_request, _signer), do: {:error, :unknown_action}

  defp build(kind, req, series, config, signer, block, opts) when kind in [:buy, :sell],
    do: trade(kind, req, series, config, signer, block, opts)

  defp build(kind, req, series, _config, signer, block, opts),
    do: build(kind, req, series, signer, block, opts)

  defp build(:mint, req, series, signer, block, opts) do
    with {:ok, amount} <- positive(req[:amount]),
         {:ok, wallet} <- Chain.holdings(series, signer, block, opts) do
      room = max(series.deposit_cap - series.accounted, 0)

      blocked =
        Enum.find_value(
          [
            {series.status == :pending, :not_open},
            {series.status == :ended, :ended},
            {series.held < series.accounted, :backing_short},
            {amount > room, :above_cap},
            {wallet.stock < amount, :not_enough_stock},
            {wallet.allowance < amount, :approve_first}
          ],
          fn {cond?, reason} -> cond? && reason end
        )

      {:ok,
       %{
         steps: [
           DefiCodec.approve_step("stock_approval", series.stock.address, series.address, amount),
           DefiCodec.call_step("mint", series.address, "mint(uint256)", [amount])
         ],
         blocked: blocked,
         approved: wallet.allowance >= amount,
         facts: %{amount: amount, room: room}
       }}
    end
  end

  defp build(:redeem, req, series, signer, block, opts) do
    with {:ok, overnight, session} <- amounts(req),
         {:ok, wallet} <- Chain.holdings(series, signer, block, opts) do
      owed = owed(series, overnight, session)
      paid = owed && Ledger.paid(owed, series.held, series.accounted)

      {:ok,
       %{
         steps: [
           DefiCodec.call_step("redeem", series.address, "redeem(uint256,uint256)", [
             overnight,
             session
           ])
         ],
         blocked: redeem_blocked(wallet, {overnight, session}, owed, paid),
         approved: true,
         facts: %{overnight: overnight, session: session, paid: paid}
       }}
    end
  end

  defp build(kind, _req, %{next: nil}, _signer, _block, _opts) when kind in [:update, :end],
    do: {:ok, %{steps: [], blocked: :ended, approved: true, facts: %{}}}

  defp build(:update, _req, %{next: next} = series, _signer, block, opts) do
    with {:ok, print} <- Chain.recorded(series, next.at, next.index, block, opts) do
      cond do
        not next.due? ->
          {:ok, update([settle(series)], :too_early, next, nil)}

        print.price != 0 ->
          {:ok, update([settle(series)], late(print, next), next, print)}

        block.timestamp > next.deadline ->
          {:ok, update([settle(series)], :missed_deadline, next, nil)}

        true ->
          record(series, next, block, opts)
      end
    end
  end

  defp build(:end, _req, %{next: next} = series, _signer, block, opts) do
    with {:ok, print} <- Chain.recorded(series, next.at, next.index, block, opts) do
      blocked =
        cond do
          print.price != 0 and print.finalized_at <= next.deadline -> :price_available
          block.timestamp <= next.deadline -> :not_overdue
          true -> nil
        end

      {:ok,
       %{
         steps: [DefiCodec.call_step("end", series.address, "endOnMissingPrint()", [])],
         blocked: blocked,
         approved: true,
         facts: %{at: next.at, deadline: next.deadline}
       }}
    end
  end

  defp trade(kind, req, series, config, signer, block, opts) do
    with {:ok, leg} <- leg(req[:leg]),
         {:ok, amount} <- positive(req[:amount]),
         {:ok, wallet} <- Chain.trade_position(series, config, leg, signer, block, opts),
         side = side(kind, Map.fetch!(series, leg).address, config, wallet),
         {:ok, out} <- quote_pool(wallet.pool, amount, side.token_in, block, opts) do
      min_out = least(out)

      {:ok,
       %{
         steps: swap(kind, side, amount, min_out, config, signer, block),
         blocked: trade_blocked(kind, {out, min_out}, side, amount),
         approved: side.allowance >= amount,
         facts: %{
           leg: leg,
           amount: amount,
           expected: out,
           minimum: min_out,
           usdc_decimals: @usdc_decimals,
           slippage_bps: @slippage_bps
         }
       }}
    end
  end

  defp side(:buy, token, config, wallet),
    do: %{
      token_in: config.usdc,
      token_out: token,
      held: wallet.usdc,
      allowance: wallet.usdc_allowance,
      approval: "usdc_approval"
    }

  defp side(:sell, token, config, wallet),
    do: %{
      token_in: token,
      token_out: config.usdc,
      held: wallet.leg,
      allowance: wallet.leg_allowance,
      approval: "token_approval"
    }

  defp least(nil), do: nil

  defp least(out) do
    case div(out * (10_000 - @slippage_bps), 10_000) do
      0 -> nil
      min_out -> min_out
    end
  end

  defp swap(_kind, _side, _amount, nil, _config, _signer, _block), do: []

  defp swap(kind, side, amount, min_out, config, signer, block) do
    route = {side.token_in, side.token_out, false, config.pool_factory}

    [
      DefiCodec.approve_step(side.approval, side.token_in, config.router, amount),
      DefiCodec.call_step(Atom.to_string(kind), config.router, @swap, [
        amount,
        min_out,
        [route],
        signer,
        block.timestamp + @swap_window
      ])
    ]
  end

  defp trade_blocked(_kind, {nil, _}, _side, _amount), do: :no_liquidity
  defp trade_blocked(_kind, {_, nil}, _side, _amount), do: :too_small
  defp trade_blocked(:buy, _, %{held: held}, amount) when held < amount, do: :not_enough_usdc
  defp trade_blocked(:sell, _, %{held: held}, amount) when held < amount, do: :more_than_held
  defp trade_blocked(_, _, %{allowance: allow}, amount) when allow < amount, do: :approve_first
  defp trade_blocked(_, _, _, _), do: nil

  defp quote_pool(nil, _amount, _token_in, _block, _opts), do: {:ok, nil}

  defp quote_pool(pool, amount, token_in, block, opts),
    do: Chain.amount_out(pool, amount, token_in, block, opts)

  defp leg(leg) when leg in [:overnight, :session], do: {:ok, leg}
  defp leg(_), do: {:error, :leg_required}

  defp owed(%{status: :ended} = series, o, s), do: Chain.owed(series, o, s)
  defp owed(series, pairs, pairs), do: Chain.owed(series, pairs, pairs)
  defp owed(_, _, _), do: nil

  defp redeem_blocked(wallet, {o, s}, owed, paid) do
    cond do
      is_nil(owed) -> :pair_required
      o > wallet.overnight or s > wallet.session -> :more_than_held
      paid == 0 and owed != 0 -> :backing_short
      true -> nil
    end
  end

  defp late(%{finalized_at: at}, %{deadline: deadline}) when at > deadline, do: :missed_deadline
  defp late(_, _), do: nil

  defp record(series, next, block, opts) do
    case Chain.round_in_force(series, next.at, block, opts) do
      {:ok, %{round: round, updated_at: updated_at}} ->
        step =
          DefiCodec.call_step("record", series.oracle, "record(uint64,bool,uint64)", [
            next.at,
            next.open?,
            round
          ])

        blocked = if next.at - updated_at > @max_staleness, do: :price_too_old

        {:ok,
         update([step, settle(series)], blocked, next, %{round: round, updated_at: updated_at})}

      {:error, :no_round} ->
        {:ok, update([settle(series)], :price_too_old, next, nil)}

      error ->
        error
    end
  end

  defp settle(series), do: DefiCodec.call_step("settle", series.address, "settle()", [])

  defp update(steps, blocked, next, source) do
    %{
      steps: steps,
      blocked: blocked,
      approved: true,
      facts: %{
        at: next.at,
        kind: if(next.open?, do: :open, else: :close),
        recordable_at: next.recordable_at,
        source: source && Map.take(source, [:round, :round_id, :updated_at, :price])
      }
    }
  end

  defp amounts(%{overnight: o, session: s})
       when is_integer(o) and is_integer(s) and o >= 0 and s >= 0 and o + s > 0,
       do: {:ok, o, s}

  defp amounts(_), do: {:error, :invalid_amount}

  defp positive(v) when is_integer(v) and v > 0, do: {:ok, v}
  defp positive(_), do: {:error, :invalid_amount}
end
