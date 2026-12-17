defmodule Regents.Keyfleet.Trading.PaperMath do
  @moduledoc """
  Exact-Decimal paper-trading math and deterministic SHA-256 audit digests for
  Keyfleet Trading Fleets (`Regents.Keyfleet.Trading`).

  Keyfleet paper trading is strictly simulated against public spot prices —
  never floats, never live order routing, never user custody.
  """

  @zero Decimal.new(0)
  @hundred Decimal.new(100)

  @doc "Deterministic SHA-256 digest of a Take version's canonical payload."
  @spec content_sha256(map()) :: String.t()
  def content_sha256(fields) when is_map(fields) do
    canonical =
      [
        Map.get(fields, :fleet_id, ""),
        Map.get(fields, :title, ""),
        Map.get(fields, :thesis, ""),
        to_string(Map.get(fields, :symbol, "")),
        to_string(Map.get(fields, :direction, "")),
        to_string(Map.get(fields, :horizon, "")),
        to_string(Map.get(fields, :evidence_ref) || ""),
        to_string(Map.get(fields, :version_number, 1))
      ]
      |> Enum.join("\n")

    :crypto.hash(:sha256, canonical) |> Base.encode16(case: :lower)
  end

  @doc """
  Computes unrealized percentage return for a directional Take from `entry_price`
  to `mark_price`:

    * `:long` -> `(mark - entry) / entry * 100`
    * `:short` -> `(entry - mark) / entry * 100`
    * `:neutral` -> `0`
  """
  @spec take_pnl_pct(atom(), Decimal.t() | nil, Decimal.t() | nil) :: Decimal.t() | nil
  def take_pnl_pct(:neutral, _entry, _mark), do: @zero

  def take_pnl_pct(direction, %Decimal{} = entry, %Decimal{} = mark)
      when direction in [:long, :short] do
    if Decimal.compare(entry, @zero) == :gt do
      diff =
        if direction == :long,
          do: Decimal.sub(mark, entry),
          else: Decimal.sub(entry, mark)

      diff
      |> Decimal.div(entry)
      |> Decimal.mult(@hundred)
      |> Decimal.round(4)
    end
  end

  def take_pnl_pct(_direction, _entry, _mark), do: nil

  @doc """
  Computes net paper positions, realized USD P/L, unrealized USD P/L (given
  `mark_prices` map `%{"BTC-USD" => Decimal}`), and order counts from an
  ordered list of `PaperOrder` records.
  """
  @spec portfolio_summary([map()], %{optional(String.t()) => Decimal.t()}) :: map()
  def portfolio_summary(orders, mark_prices \\ %{}) do
    ordered =
      Enum.sort_by(orders, fn order ->
        ts =
          case order.inserted_at do
            %DateTime{} = dt -> DateTime.to_unix(dt, :microsecond)
            other -> other
          end

        {ts, order.id}
      end)

    {positions, realized_pnl, closed_trades, winning_trades} =
      Enum.reduce(ordered, {%{}, @zero, 0, 0}, &apply_order/2)

    {open_positions_count, marked_positions_count, unmarked_positions_count, unrealized_pnl} =
      Enum.reduce(positions, {0, 0, 0, @zero}, &accumulate_position_mark(&1, &2, mark_prices))

    total_pnl = Decimal.add(realized_pnl, unrealized_pnl)

    %{
      orders_count: length(ordered),
      open_positions_count: open_positions_count,
      marked_positions_count: marked_positions_count,
      unmarked_positions_count: unmarked_positions_count,
      positions: format_positions(positions, mark_prices),
      realized_pnl_usd: Decimal.round(realized_pnl, 4),
      unrealized_pnl_usd: Decimal.round(unrealized_pnl, 4),
      total_pnl_usd: Decimal.round(total_pnl, 4),
      closed_trades: closed_trades,
      winning_trades: winning_trades,
      win_rate_bps:
        if(closed_trades > 0, do: div(winning_trades * 10_000, closed_trades), else: 0)
    }
  end

  @doc "Ranks Keys in a fleet by simulated paper portfolio P/L descending."
  @spec rank_by_key([map()], %{optional(String.t()) => Decimal.t()}) :: [map()]
  def rank_by_key(orders, mark_prices \\ %{}) do
    orders
    |> Enum.group_by(& &1.token_id)
    |> Enum.map(fn {token_id, key_orders} ->
      summary = portfolio_summary(key_orders, mark_prices)
      Map.put(summary, :token_id, token_id)
    end)
    |> Enum.sort(fn a, b ->
      case Decimal.compare(a.total_pnl_usd, b.total_pnl_usd) do
        :gt -> true
        :lt -> false
        :eq -> a.token_id <= b.token_id
      end
    end)
    |> Enum.with_index(1)
    |> Enum.map(fn {entry, rank} -> Map.put(entry, :rank, rank) end)
  end

  defp apply_order(%{side: :buy, symbol: sym, quantity: qty, fill_price: price}, acc) do
    open_or_add(acc, sym, qty, price)
  end

  defp apply_order(%{side: :short, symbol: sym, quantity: qty, fill_price: price}, acc) do
    open_or_add(acc, sym, Decimal.negate(qty), price)
  end

  defp apply_order(%{side: :sell, symbol: sym, quantity: qty, fill_price: price}, acc) do
    close_portion(acc, sym, qty, price, :long)
  end

  defp apply_order(%{side: :cover, symbol: sym, quantity: qty, fill_price: price}, acc) do
    close_portion(acc, sym, qty, price, :short)
  end

  defp open_or_add({positions, realized, closed, wins}, sym, signed_qty, price) do
    current = Map.get(positions, sym, %{qty: @zero, avg_entry: @zero})
    new_qty = Decimal.add(current.qty, signed_qty)

    updated =
      if Decimal.eq?(new_qty, @zero) do
        %{qty: @zero, avg_entry: @zero}
      else
        old_cost = Decimal.mult(Decimal.abs(current.qty), current.avg_entry)
        add_cost = Decimal.mult(Decimal.abs(signed_qty), price)
        avg = Decimal.div(Decimal.add(old_cost, add_cost), Decimal.abs(new_qty))
        %{qty: new_qty, avg_entry: Decimal.round(avg, 8)}
      end

    {Map.put(positions, sym, updated), realized, closed, wins}
  end

  defp close_portion({positions, realized, closed, wins}, sym, qty, price, :long) do
    current = Map.get(positions, sym, %{qty: @zero, avg_entry: price})
    close_qty = Decimal.min(qty, Decimal.max(current.qty, @zero))
    pnl = Decimal.mult(Decimal.sub(price, current.avg_entry), close_qty)
    rem_qty = Decimal.sub(current.qty, close_qty)

    new_pos =
      if Decimal.eq?(rem_qty, @zero),
        do: %{qty: @zero, avg_entry: @zero},
        else: %{current | qty: rem_qty}

    win_inc = if Decimal.compare(pnl, @zero) == :gt, do: 1, else: 0
    closed_inc = if Decimal.compare(close_qty, @zero) == :gt, do: 1, else: 0

    {Map.put(positions, sym, new_pos), Decimal.add(realized, pnl), closed + closed_inc,
     wins + win_inc}
  end

  defp close_portion({positions, realized, closed, wins}, sym, qty, price, :short) do
    current = Map.get(positions, sym, %{qty: @zero, avg_entry: price})
    short_abs = Decimal.max(Decimal.negate(current.qty), @zero)
    close_qty = Decimal.min(qty, short_abs)
    pnl = Decimal.mult(Decimal.sub(current.avg_entry, price), close_qty)
    rem_qty = Decimal.add(current.qty, close_qty)

    new_pos =
      if Decimal.eq?(rem_qty, @zero),
        do: %{qty: @zero, avg_entry: @zero},
        else: %{current | qty: rem_qty}

    win_inc = if Decimal.compare(pnl, @zero) == :gt, do: 1, else: 0
    closed_inc = if Decimal.compare(close_qty, @zero) == :gt, do: 1, else: 0

    {Map.put(positions, sym, new_pos), Decimal.add(realized, pnl), closed + closed_inc,
     wins + win_inc}
  end

  defp accumulate_position_mark({symbol, pos}, {open, marked, unmarked, acc}, mark_prices) do
    if Decimal.eq?(pos.qty, @zero) do
      {open, marked, unmarked, acc}
    else
      mark_open_position(symbol, pos, {open, marked, unmarked, acc}, mark_prices)
    end
  end

  defp mark_open_position(symbol, pos, {open, marked, unmarked, acc}, mark_prices) do
    case Map.get(mark_prices, symbol) do
      %Decimal{} = mark ->
        {open + 1, marked + 1, unmarked, Decimal.add(acc, position_unrealized(pos, mark))}

      _ ->
        {open + 1, marked, unmarked + 1, acc}
    end
  end

  defp position_unrealized(%{qty: qty, avg_entry: avg}, mark) do
    cond do
      Decimal.compare(qty, @zero) == :gt ->
        Decimal.mult(Decimal.sub(mark, avg), qty)

      Decimal.compare(qty, @zero) == :lt ->
        Decimal.mult(Decimal.sub(avg, mark), Decimal.abs(qty))

      true ->
        @zero
    end
  end

  defp format_positions(positions, mark_prices) do
    for {sym, %{qty: qty, avg_entry: avg}} <- positions,
        not Decimal.eq?(qty, @zero),
        into: %{} do
      mark =
        case Map.get(mark_prices, sym) do
          %Decimal{} = decimal_mark -> decimal_mark
          _ -> nil
        end

      side = if Decimal.compare(qty, @zero) == :gt, do: :long, else: :short

      {sym,
       %{
         side: side,
         quantity: Decimal.abs(qty),
         avg_entry: avg,
         mark_price: mark,
         unrealized_pnl_usd:
           if(mark, do: Decimal.round(position_unrealized(%{qty: qty, avg_entry: avg}, mark), 4))
       }}
    end
  end
end
