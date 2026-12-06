defmodule Regents.Autolaunch.CoveredCalls.Quote do
  @moduledoc false

  alias Regents.Autolaunch.CoveredCalls.{Book, Deployment, Terms}

  @volatility 0.30
  @stale_s 4 * 86_400
  @feed_to_usdc 100
  @cent 10_000
  @presets [2, 5, 10]

  def volatility, do: @volatility

  def read(%{symbol: symbol, expiry: expiry} = req) do
    with {:ok, book} <- Book.read(symbol),
         true <- expiry > book.now || {:error, :expiry_passed},
         true <- expiry in Terms.expiries(book.now) || {:error, :expiry_not_offered},
         {:ok, spot} <- spot(book) do
      amount = req[:amount]
      [_, middle, _] = presets = presets(spot, expiry, book.now)
      strike = req[:strike_per_token] || middle.strike_per_token
      suggested = premium(spot, strike, expiry, book.now)
      prem = req[:premium_per_token] || suggested

      {:ok,
       %{
         symbol: symbol,
         market: Deployment.identity(book.market),
         unit: book.unit,
         spot_per_token: spot,
         price_updated_at: book.price.updated_at,
         volatility: @volatility,
         expiries:
           Enum.map(
             Terms.expiries(book.now),
             &%{
               expiry: &1,
               exercise_opens_at: &1,
               exercise_closes_at: &1 + Terms.exercise_window()
             }
           ),
         presets:
           Enum.map(
             presets,
             &Map.put(
               &1,
               :premium,
               amount && Terms.usdc_for(amount, &1.suggested_premium_per_token, book.unit)
             )
           ),
         expiry: expiry,
         exercise_closes_at: expiry + Terms.exercise_window(),
         term_days: Terms.term_days(expiry, book.now),
         amount: amount,
         strike_per_token: strike,
         suggested_premium_per_token: suggested,
         premium_per_token: prem,
         receipt: receipt(amount, spot, strike, prem, book.unit)
       }}
    end
  end

  def spot(%{price: %{answer: ans, updated_at: at}, now: now})
      when now - at <= @stale_s and ans >= @feed_to_usdc,
      do: {:ok, div(ans, @feed_to_usdc)}

  def spot(_), do: {:error, :price_unavailable}

  def premium(spot, strike, expiry, now) do
    micro =
      Terms.suggested_premium(spot, strike, expiry + Terms.exercise_window(), now, @volatility)

    max(div(micro + div(@cent, 2), @cent) * @cent, @cent)
  end

  defp presets(spot, expiry, now) do
    tick = 10 ** max(length(Integer.digits(spot)) - 3, 4)

    {strikes, _} =
      Enum.map_reduce(@presets, div(spot, tick) * tick, fn pct, below ->
        val = div(spot * (100 + pct) + 99, 100)
        strike = max(div(val + tick - 1, tick) * tick, below + tick)
        {strike, strike}
      end)

    for s <- strikes do
      %{
        strike_per_token: s,
        above_reference: (s - spot) / spot,
        suggested_premium_per_token: premium(spot, s, expiry, now)
      }
    end
  end

  defp receipt(nil, _, _, _, _), do: nil

  defp receipt(amount, spot, strike, prem, unit) do
    value = Terms.usdc_for(amount, spot, unit)
    gross = Terms.usdc_for(amount, prem, unit)
    fee = Terms.fee(gross)

    %{
      reference_value: value,
      premium: gross,
      fee: fee,
      net_premium: gross - fee,
      strike: Terms.usdc_for(amount, strike, unit),
      net_premium_yield: (gross - fee) / value
    }
  end
end
