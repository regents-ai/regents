defmodule Regents.Autolaunch.BidPrice do
  @moduledoc false
  @uint256_max Integer.pow(2, 256) - 1

  def decimal(q96, currency_decimals),
    do:
      (q96 * Integer.pow(5, 96) * Integer.pow(10, 18))
      |> plain(-(96 + currency_decimals))
      |> Decimal.to_string(:normal)

  defp plain(0, _exp), do: Decimal.new(0)
  defp plain(coef, exp) when rem(coef, 10) == 0, do: plain(div(coef, 10), exp + 1)
  defp plain(coef, exp), do: Decimal.new(1, coef, exp)

  defguardp is_positive_uint256(value) when is_integer(value) and value in 1..@uint256_max
  defguardp is_uint256(value) when is_integer(value) and value in 0..@uint256_max

  def align(maximum, %{
        tick_spacing_q96: spacing,
        floor_price_q96: floor,
        clearing_price_q96: clearing,
        max_bid_price_q96: cap
      })
      when is_positive_uint256(maximum) and is_positive_uint256(spacing) and
             is_positive_uint256(floor) and is_uint256(clearing) and is_positive_uint256(cap) do
    price = div(min(maximum, cap), spacing) * spacing
    admissible(price, spacing, floor, clearing)
  end

  def align(_, _), do: {:error, :bid_preparation_unavailable}

  defp admissible(price, spacing, floor, clearing) do
    if rem(floor, spacing) == 0 and price >= floor and price > clearing and price > 0,
      do: {:ok, price},
      else: {:error, :price_below_admissible_tick}
  end

  def default_slippage, do: "5"

  def parse_slippage(v) when is_binary(v) and byte_size(v) <= 5 do
    if v =~ ~r/\A\d{1,2}(?:\.\d{1,2})?\z/ do
      [w, f] = String.split(v <> ".", ".") |> Enum.take(2)
      {:ok, String.to_integer(w) * 100 + String.to_integer(String.pad_trailing(f, 2, "0"))}
    else
      {:error, :invalid_slippage}
    end
  end

  def parse_slippage(_), do: {:error, :invalid_slippage}

  def min_slippage(q, bps) when is_integer(q) and q > 0 and bps in 0..9_999,
    do: q - div(q * bps, 10_000)

  def slippage_percent(bps),
    do:
      bps
      |> Decimal.new()
      |> Decimal.div(100)
      |> Decimal.normalize()
      |> Decimal.to_string(:normal)
end
