defmodule Regents.Autolaunch.Trade.Spreads do
  @moduledoc false

  alias Regents.Autolaunch.Earn.Amount
  alias Regents.Autolaunch.Trade.{Catalog, Quote}

  @freshness_seconds 120
  @chains [:base, :robinhood]
  @stable %{base: "USDC", robinhood: "USDG"}

  def pairs, do: Catalog.stock_pairs()

  def compute_spread(base, robinhood) do
    with :ok <- validate_leg(base),
         :ok <- validate_leg(robinhood),
         :ok <- compare_legs(base, robinhood) do
      {bn, bd} = price(base)
      {rn, rd} = price(robinhood)
      {left, right} = {bn * rd, rn * bd}
      diff = left - right
      {cheaper, direction} = direction(diff)

      %{
        spread_bps: div(diff * 20_000, left + right),
        cheaper_chain: cheaper,
        direction: direction,
        base_price_usd: Amount.text(div(bn * 10 ** 18, bd), 18),
        robinhood_price_usd: Amount.text(div(rn * 10 ** 18, rd), 18),
        base_price_ratio: %{numerator: Integer.to_string(bn), denominator: Integer.to_string(bd)},
        robinhood_price_ratio: %{
          numerator: Integer.to_string(rn),
          denominator: Integer.to_string(rd)
        }
      }
    end
  end

  defp validate_leg(%{stale: true}), do: {:error, :stale_quote}

  defp validate_leg(%{timestamp: ts}) when not is_integer(ts) or ts < 0,
    do: {:error, :invalid_quote}

  defp validate_leg(%{
         amount_in: inp,
         amount_out: out,
         in_decimals: di,
         decimals: dec,
         symbol: sym
       })
       when is_integer(inp) and is_integer(out) and di in 0..255 and dec in 0..255 and
              is_binary(sym) and sym != "" do
    if min(inp, out) > 0, do: :ok, else: {:error, :nonpositive_quote}
  end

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

  defp price(leg) do
    {n, d} = {leg.amount_in * 10 ** leg.decimals, leg.amount_out * 10 ** leg.in_decimals}
    g = Integer.gcd(n, d)
    {div(n, g), div(d, g)}
  end

  defp direction(delta) when delta > 0, do: {"robinhood", "buy_robinhood_sell_base"}
  defp direction(delta) when delta < 0, do: {"base", "buy_base_sell_robinhood"}
  defp direction(0), do: {"parity", "neutral"}

  def scan(params), do: scan(params, &Quote.quote/1, Regents.Autolaunch.TaskSupervisor)

  def scan(params, read, supervisor) when is_map(params) do
    with true <-
           Enum.all?(Map.keys(params), &(&1 in [:amount, "amount", :symbols, "symbols"])) or
             {:error, :invalid_request},
         {:ok, amount} <- notional(Map.get(params, :amount, Map.get(params, "amount", "100"))),
         {:ok, selected} <- select_pairs(Map.get(params, :symbols, Map.get(params, "symbols"))) do
      requests = for pair <- selected, chain <- @chains, do: {pair, chain}

      results =
        supervisor
        |> Task.Supervisor.async_stream_nolink(
          requests,
          fn {pair, chain} ->
            read.(%{chain: chain, sell: @stable[chain], buy: symbol(pair, chain), amount: amount})
          end,
          max_concurrency: 6,
          timeout: 25_000,
          on_timeout: :kill_task
        )
        |> Enum.zip(requests)
        |> Map.new(fn {out, {pair, chain}} -> {{pair.ticker, chain}, out} end)

      now = System.system_time(:second)
      {spreads, errors} = Enum.reduce(selected, {[], []}, &collect(&1, results, now, amount, &2))

      {:ok,
       %{
         amount: amount,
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
         errors: Enum.reverse(errors)
       }}
    end
  end

  def scan(_, _, _), do: {:error, :invalid_request}

  defp notional(text) when is_binary(text) do
    case Amount.entry(text, 6) do
      {:valid, units} -> {:ok, Amount.text(units, 6)}
      _ -> {:error, :invalid_amount}
    end
  end

  defp notional(_), do: {:error, :invalid_amount}

  defp select_pairs(nil), do: {:ok, pairs()}
  defp select_pairs(text) when is_binary(text), do: select_pairs(String.split(text, ","))

  defp select_pairs(symbols) when is_list(symbols) and symbols != [] do
    if Enum.all?(symbols, &is_binary/1) do
      wanted = MapSet.new(symbols, &String.upcase(String.trim(&1)))

      selected =
        Enum.filter(pairs(), &(&1.ticker in wanted or String.upcase(&1.base_symbol) in wanted))

      known = MapSet.new(Enum.flat_map(selected, &[&1.ticker, String.upcase(&1.base_symbol)]))
      if MapSet.subset?(wanted, known), do: {:ok, selected}, else: {:error, :invalid_symbols}
    else
      {:error, :invalid_symbols}
    end
  end

  defp select_pairs(_), do: {:error, :invalid_symbols}

  defp collect(pair, results, now, amount, {spreads, errors}) do
    case {leg(results[{pair.ticker, :base}], now), leg(results[{pair.ticker, :robinhood}], now)} do
      {{:ok, b}, {:ok, r}} -> collect_pair(pair, b, r, amount, spreads, errors)
      {base, rh} -> {spreads, collect_partial_errors(pair, base, rh, errors)}
    end
  end

  defp collect_pair(pair, b, r, amount, spreads, errors) do
    case compute_spread(b, r) do
      {:error, reason} ->
        {spreads, [error(pair, :pair, reason) | errors]}

      spread ->
        row =
          pair
          |> Map.merge(spread)
          |> Map.merge(%{
            base_stock: b.asset,
            robinhood_stock: r.asset,
            base_block: b.block,
            robinhood_block: r.block,
            prepare: prepare(spread.cheaper_chain, pair, amount, b, r)
          })

        {[row | spreads], errors}
    end
  end

  defp collect_partial_errors(pair, base, rh, errors) do
    failed =
      for {chain, {:error, reason}} <- [base: base, robinhood: rh], do: error(pair, chain, reason)

    partial =
      for {chain, {:ok, l}} <- [base: base, robinhood: rh], into: %{} do
        {chain, %{stock: l.asset, shares: Amount.text(l.amount_out, l.decimals), block: l.block}}
      end

    failed =
      if partial == %{},
        do: failed,
        else: Enum.map(failed, &Map.put(&1, :available_quote, partial))

    Enum.reverse(failed, errors)
  end

  defp leg(
         {:ok,
          {:ok,
           %{
             block: %{timestamp: ts} = block,
             buy: %{symbol: sym, decimals: dec} = buy,
             sell: %{decimals: in_dec},
             amount_in: inp,
             best: %{amount_out: out}
           }}},
         now
       ) do
    l = %{
      symbol: sym,
      asset: Map.take(buy, [:symbol, :chain_id, :address, :decimals]),
      decimals: dec,
      in_decimals: in_dec,
      amount_in: inp,
      amount_out: out,
      block: Map.take(block, [:hash, :number, :timestamp]),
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
  defp leg({:ok, {:error, reason}}, _) when is_atom(reason), do: {:error, reason}
  defp leg({:exit, :timeout}, _), do: {:error, :quote_timeout}
  defp leg(_, _), do: {:error, :quote_unavailable}

  defp error(pair, chain, reason),
    do: %{ticker: pair.ticker, chain: Atom.to_string(chain), reason: Atom.to_string(reason)}

  defp symbol(pair, :base), do: pair.base_symbol
  defp symbol(pair, :robinhood), do: pair.robinhood_symbol

  defp prepare("parity", _, _, _, _), do: nil

  defp prepare("base", pair, amount, b, r),
    do: prepare_legs(:base, :robinhood, pair, amount, b, r)

  defp prepare("robinhood", pair, amount, b, r),
    do: prepare_legs(:robinhood, :base, pair, amount, r, b)

  defp prepare_legs(buy, sell, pair, amount, acquired, other) do
    units = div(acquired.amount_out * 10 ** other.decimals, 10 ** acquired.decimals)
    shares = Amount.text(units, other.decimals)

    if match?({:valid, _}, Amount.entry(shares, other.decimals)) do
      %{
        buy: %{
          chain: Atom.to_string(buy),
          sell: @stable[buy],
          buy: symbol(pair, buy),
          amount: amount
        },
        sell: %{
          chain: Atom.to_string(sell),
          sell: symbol(pair, sell),
          buy: @stable[sell],
          amount: shares
        }
      }
    end
  end
end
