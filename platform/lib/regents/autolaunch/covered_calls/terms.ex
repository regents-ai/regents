defmodule Regents.Autolaunch.CoveredCalls.Terms do
  @moduledoc false

  @day 86_400
  @week 7 * @day
  @expiry_offset @day + 21 * 3_600
  @window @day
  @fee_bps 100
  @bps 10_000
  @usdc_unit 1_000_000
  @year 365 * @day
  @shut_fridays [{1, 1}, {6, 18}, {6, 19}, {7, 3}, {7, 4}, {12, 24}, {12, 25}]

  def exercise_window, do: @window
  def fee_bps, do: @fee_bps
  def lapsed_shown, do: 4 * @week

  def expiries(now, count \\ 4) when is_integer(now) and count > 0 do
    first = now - rem(now, @week) + @expiry_offset
    first = if first <= now, do: first + @week, else: first

    first
    |> Stream.iterate(&(&1 + @week))
    |> Stream.reject(&(&1 |> DateTime.from_unix!() |> DateTime.to_date() |> short_friday?()))
    |> Enum.take(count)
  end

  defp short_friday?(%Date{year: y, month: m, day: d} = friday),
    do: {m, d} in @shut_fridays or (m == 11 and d in 23..29) or friday == Date.add(easter(y), -2)

  defp easter(year) do
    {a, b, c} = {rem(year, 19), div(year, 100), rem(year, 100)}
    g = div(b - div(b + 8, 25) + 1, 3)
    h = rem(19 * a + b - div(b, 4) - g + 15, 30)
    l = rem(32 + 2 * rem(b, 4) + 2 * div(c, 4) - h - rem(c, 4), 7)
    m = div(a + 11 * h + 22 * l, 451)
    n = h + l - 7 * m + 114
    Date.new!(year, div(n, 31), rem(n, 31) + 1)
  end

  def term_days(expiry, now) when is_integer(expiry) and is_integer(now) and expiry > now,
    do: max(div(expiry - now + div(@day, 2), @day), 1)

  def usdc_for(amount, per_token, unit), do: ceil_div(amount * per_token, unit)
  def fee(premium), do: ceil_div(premium * @fee_bps, @bps)

  def stage(%{expiry: expiry} = l, now) do
    cond do
      l.amount == 0 -> :stopped
      now < expiry and l.amount > l.filled -> :open
      now < expiry -> :sold
      now < expiry + @window -> :exercise
      true -> :closed
    end
  end

  def corporate_action?(eff, expiry, now), do: eff > now and eff < expiry + @window

  def next_wait(times, now) do
    case for(at <- times, at > now, do: at - now) do
      [] -> nil
      waits -> min(Enum.min(waits), @week)
    end
  end

  def available(rec), do: rec.amount - rec.filled

  def bid_stage(%{expiry: expiry} = b, now) do
    cond do
      b.amount == 0 -> :cancelled
      b.amount == b.filled -> :sold
      now < expiry -> :open
      true -> :expired
    end
  end

  def settled?(%{bidder: _} = b, now),
    do: now >= b.expiry and b.amount == b.filled and b.refund_due == 0

  def settled?(%{seller: _} = l, now),
    do: now >= l.expiry + @window and l.stock_returned and l.strike_paid == l.strike_collected

  def dust?(rec, unit), do: available(rec) < unit
  def for_buyers(l), do: {l.expiry, l.strike_per_token + l.premium_per_token, l.id}

  def for_sellers(b, spot) do
    strike = if spot, do: min(b.strike_per_token, spot), else: b.strike_per_token
    {b.expiry, -(strike + b.premium_per_token), -b.premium_per_token, -b.strike_per_token, b.id}
  end

  def min_sale(amount, unit), do: min(amount, unit)
  def least_sale(b), do: min(b.min_sale, available(b))

  def raise_cost(b, amount, unit),
    do:
      usdc_for(b.amount + amount, b.premium_per_token, unit) -
        usdc_for(b.amount, b.premium_per_token, unit)

  def sale(b, amount, unit) do
    before = usdc_for(b.filled, b.premium_per_token, unit)
    after_sale = usdc_for(b.filled + amount, b.premium_per_token, unit)
    premium = after_sale - before
    fee = fee(after_sale) - fee(before)
    %{premium: premium, fee: fee, receive: premium - fee}
  end

  def escrow_left(b, unit),
    do:
      usdc_for(b.amount, b.premium_per_token, unit) -
        usdc_for(b.filled, b.premium_per_token, unit)

  def strike_due(l), do: l.strike_paid - l.strike_collected

  def suggested_premium(spot, strike, expiry, now, volatility)
      when spot > 0 and strike > 0 and expiry > now and volatility > 0 do
    {s, k, t} = {spot / @usdc_unit, strike / @usdc_unit, (expiry - now) / @year}
    vt = volatility * :math.sqrt(t)
    d1 = (:math.log(s / k) + vt * vt / 2) / vt
    price = s * normal_cdf(d1) - k * normal_cdf(d1 - vt)
    max(round(price * @usdc_unit), 1)
  end

  defp normal_cdf(x), do: 0.5 * (1 + :math.erf(x / :math.sqrt(2)))
  defp ceil_div(num, den), do: div(num + den - 1, den)
end
