defmodule Regents.Autolaunch.Trade.Spreads do
  @moduledoc false
  alias Regents.Autolaunch.Earn.Amount
  alias Regents.Autolaunch.Trade.{Catalog, Quote}

  @freshness_seconds 120
  @chains [:base, :robinhood]
  @stable %{base: "USDC", robinhood: "USDG"}

  def pairs, do: Catalog.stock_pairs()

  def compute_spread(b, r) do
    with :ok <- validate_leg(b),
         :ok <- validate_leg(r),
         :ok <- compare_legs(b, r) do
      {{bn, bd}, {rn, rd}} = {price(b), price(r)}
      {left, right} = {bn * rd, rn * bd}
      diff = left - right
      {cheaper, dir} = direction(diff)

      %{
        spread_bps: div(diff * 20_000, left + right),
        cheaper_chain: cheaper,
        direction: dir,
        base_price_usd: Amount.text(div(bn * 10 ** 18, bd), 18),
        robinhood_price_usd: Amount.text(div(rn * 10 ** 18, rd), 18),
        base_price_ratio: %{numerator: "#{bn}", denominator: "#{bd}"},
        robinhood_price_ratio: %{numerator: "#{rn}", denominator: "#{rd}"}
      }
    end
  end

  defp validate_leg(%{stale: true}), do: {:error, :stale_quote}

  defp validate_leg(%{timestamp: ts}) when not is_integer(ts) or ts < 0,
    do: {:error, :invalid_quote}

  defp validate_leg(%{amount_in: i, amount_out: o, in_decimals: di, decimals: d, symbol: s})
       when is_integer(i) and is_integer(o) and di in 0..255 and d in 0..255 and is_binary(s) and
              s != "",
       do: if(min(i, o) > 0, do: :ok, else: {:error, :nonpositive_quote})

  defp validate_leg(_), do: {:error, :invalid_quote}

  defp compare_legs(a, b) do
    cond do
      String.replace_suffix(a.symbol, "c", "") != b.symbol ->
        {:error, :mismatched_symbols}

      a.amount_in * 10 ** b.in_decimals != b.amount_in * 10 ** a.in_decimals ->
        {:error, :unbalanced_notional}

      is_integer(a[:timestamp]) and is_integer(b[:timestamp]) and
          abs(a.timestamp - b.timestamp) > @freshness_seconds ->
        {:error, :stale_quote}

      true ->
        :ok
    end
  end

  defp price(l) do
    {n, d} = {l.amount_in * 10 ** l.decimals, l.amount_out * 10 ** l.in_decimals}
    g = Integer.gcd(n, d)
    {div(n, g), div(d, g)}
  end

  defp direction(d) when d > 0, do: {"robinhood", "buy_robinhood_sell_base"}
  defp direction(d) when d < 0, do: {"base", "buy_base_sell_robinhood"}
  defp direction(0), do: {"parity", "neutral"}
  def scan(params), do: scan(params, &Quote.quote/1, Regents.Autolaunch.TaskSupervisor)

  def scan(params, read, sup) when is_map(params) do
    with true <-
           Enum.all?(Map.keys(params), &(&1 in [:amount, "amount", :symbols, "symbols"])) or
             {:error, :invalid_request},
         {:ok, amt} <- notional(Map.get(params, :amount, Map.get(params, "amount", "100"))),
         {:ok, sel} <- select_pairs(Map.get(params, :symbols, Map.get(params, "symbols"))) do
      reqs = for p <- sel, ch <- @chains, do: {p, ch}

      res =
        sup
        |> Task.Supervisor.async_stream_nolink(
          reqs,
          fn {p, ch} -> read.(%{chain: ch, sell: @stable[ch], buy: sym(p, ch), amount: amt}) end,
          max_concurrency: 6,
          timeout: 25_000,
          on_timeout: :kill_task
        )
        |> Enum.zip(reqs)
        |> Map.new(fn {out, {p, ch}} -> {{p.ticker, ch}, out} end)

      now = System.system_time(:second)
      {spreads, errs} = Enum.reduce(sel, {[], []}, &collect(&1, res, now, amt, &2))

      {:ok,
       %{
         amount: amt,
         basis: "equal_notional_buy_quotes",
         assumptions: [
           "USDC and USDG valued at one USD each",
           "One token represents comparable equity exposure on each chain"
         ],
         execution: %{
           tool: "autolaunch_trade_prepare",
           requires: [
             "Verify issuer terms, token addresses and share backing on both chains.",
             "Confirm independent cash and stock inventory on the respective chains.",
             "Quote the sell leg at the proposed size. Compare its minimum proceeds with the buy cost, gas and fees.",
             "Requote before preparing each unsigned leg. Check both block times and the owner's wallet."
           ]
         },
         spreads: Enum.sort_by(spreads, &{-abs(&1.spread_bps), &1.ticker}),
         errors: Enum.reverse(errs)
       }}
    end
  end

  def scan(_, _, _), do: {:error, :invalid_request}

  defp notional(t) when is_binary(t) do
    case Amount.entry(t, 6) do
      {:valid, u} -> {:ok, Amount.text(u, 6)}
      _ -> {:error, :invalid_amount}
    end
  end

  defp notional(_), do: {:error, :invalid_amount}
  defp select_pairs(nil), do: {:ok, pairs()}
  defp select_pairs(t) when is_binary(t), do: select_pairs(String.split(t, ","))

  defp select_pairs(syms) when is_list(syms) and syms != [] do
    if Enum.all?(syms, &is_binary/1) do
      wanted = MapSet.new(syms, &String.upcase(String.trim(&1)))

      sel =
        Enum.filter(pairs(), &(&1.ticker in wanted or String.upcase(&1.base_symbol) in wanted))

      known = MapSet.new(Enum.flat_map(sel, &[&1.ticker, String.upcase(&1.base_symbol)]))
      if MapSet.subset?(wanted, known), do: {:ok, sel}, else: {:error, :invalid_symbols}
    else
      {:error, :invalid_symbols}
    end
  end

  defp select_pairs(_), do: {:error, :invalid_symbols}

  defp collect(p, res, now, amt, {sps, errs}) do
    case {leg(res[{p.ticker, :base}], now), leg(res[{p.ticker, :robinhood}], now)} do
      {{:ok, b}, {:ok, r}} -> collect_pair(p, b, r, amt, sps, errs)
      {b, r} -> {sps, collect_partial_errors(p, b, r, errs)}
    end
  end

  defp collect_pair(p, b, r, amt, sps, errs) do
    case compute_spread(b, r) do
      {:error, reason} ->
        {sps, [error(p, :pair, reason) | errs]}

      sp ->
        row =
          p
          |> Map.merge(sp)
          |> Map.merge(%{
            base_stock: b.asset,
            robinhood_stock: r.asset,
            base_block: b.block,
            robinhood_block: r.block,
            prepare: prepare(sp.cheaper_chain, p, amt, b, r)
          })

        {[row | sps], errs}
    end
  end

  defp collect_partial_errors(p, b, r, errs) do
    failed = for {ch, {:error, reason}} <- [base: b, robinhood: r], do: error(p, ch, reason)

    partial =
      for {ch, {:ok, l}} <- [base: b, robinhood: r], into: %{} do
        {ch, %{stock: l.asset, shares: Amount.text(l.amount_out, l.decimals), block: l.block}}
      end

    failed =
      if partial == %{},
        do: failed,
        else: Enum.map(failed, &Map.put(&1, :available_quote, partial))

    Enum.reverse(failed, errs)
  end

  defp leg(
         {:ok,
          {:ok,
           %{
             block: %{timestamp: ts} = blk,
             buy: %{symbol: s, decimals: d} = buy,
             sell: %{decimals: id},
             amount_in: inp,
             best: %{amount_out: out}
           }}},
         now
       ) do
    l = %{
      symbol: s,
      asset: Map.take(buy, [:symbol, :chain_id, :address, :decimals]),
      decimals: d,
      in_decimals: id,
      amount_in: inp,
      amount_out: out,
      block: Map.take(blk, [:hash, :number, :timestamp]),
      timestamp: ts
    }

    with :ok <- validate_leg(l),
         do:
           if(ts in (now - @freshness_seconds)..(now + 15),
             do: {:ok, l},
             else: {:error, :stale_quote}
           )
  end

  defp leg({:ok, {:ok, _}}, _), do: {:error, :invalid_quote}
  defp leg({:ok, {:error, r}}, _) when is_atom(r), do: {:error, r}
  defp leg({:exit, :timeout}, _), do: {:error, :quote_timeout}
  defp leg(_, _), do: {:error, :quote_unavailable}
  defp error(p, ch, r), do: %{ticker: p.ticker, chain: "#{ch}", reason: "#{r}"}
  defp sym(p, :base), do: p.base_symbol
  defp sym(p, :robinhood), do: p.robinhood_symbol
  defp prepare("parity", _, _, _, _), do: nil
  defp prepare("base", p, a, b, r), do: prepare_legs(:base, :robinhood, p, a, b, r)
  defp prepare("robinhood", p, a, b, r), do: prepare_legs(:robinhood, :base, p, a, r, b)

  defp prepare_legs(buy, sell, p, amt, acq, oth) do
    sh = Amount.text(div(acq.amount_out * 10 ** oth.decimals, 10 ** acq.decimals), oth.decimals)

    if match?({:valid, _}, Amount.entry(sh, oth.decimals)) do
      %{
        buy: %{chain: "#{buy}", sell: @stable[buy], buy: sym(p, buy), amount: amt},
        sell: %{chain: "#{sell}", sell: sym(p, sell), buy: @stable[sell], amount: sh}
      }
    end
  end
end
