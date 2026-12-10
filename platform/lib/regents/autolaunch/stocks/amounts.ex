defmodule Regents.Autolaunch.Stocks.Amounts do
  @moduledoc false
  alias Regents.Autolaunch.Chain.Rpc

  @uint256_max Integer.pow(2, 256) - 1
  @q96 Integer.pow(2, 96)
  @max_input_bytes 512

  def parse_units(value, decimals) when is_integer(decimals) and decimals in 0..255 do
    with {:ok, numerator, scale} <- decimal_ratio(value),
         scaled = numerator * Integer.pow(10, decimals),
         true <- rem(scaled, scale) == 0,
         raw = div(scaled, scale),
         true <- raw <= @uint256_max do
      {:ok, raw}
    else
      false -> {:error, :amount_not_representable}
      error -> error
    end
  end

  def parse_units(_, _), do: {:error, :invalid_decimals}

  def parse_positive_units(value, decimals, max) when is_binary(value) do
    case parse_units(value, decimals) do
      {:ok, a} when a in 1..max//1 -> {:ok, a}
      {:ok, 0} -> {:error, :amount_required}
      {:ok, _} -> {:error, :amount_too_large}
      {:error, r} -> {:error, r}
    end
  end

  def parse_positive_units(_, _, _), do: {:error, :amount_required}

  def cca_price(value, stock_decimals, new_decimals)
      when is_integer(stock_decimals) and stock_decimals in 0..255 and
             is_integer(new_decimals) and new_decimals in 0..255 do
    with {:ok, numerator, denominator} <- decimal_ratio(value),
         scaled = numerator * Integer.pow(10, stock_decimals) * @q96,
         divisor = denominator * Integer.pow(10, new_decimals),
         candidate = div(scaled, divisor),
         true <- candidate in 1..@uint256_max do
      {:ok,
       %{
         entered_stock_per_new: value,
         candidate_price_q96: candidate,
         rounding_remainder: rem(scaled, divisor),
         rounding_denominator: divisor,
         adjustment_required: rem(scaled, divisor) != 0
       }}
    else
      false -> {:error, :price_out_of_range}
      error -> error
    end
  end

  def cca_price(_, _, _), do: {:error, :invalid_decimals}

  def format_cca_price(q96, stock_decimals, new_decimals)
      when is_integer(q96) and q96 in 0..@uint256_max and
             is_integer(stock_decimals) and stock_decimals in 0..255 and
             is_integer(new_decimals) and new_decimals in 0..255 do
    Rpc.format_units(
      q96 * Integer.pow(5, 96) * Integer.pow(10, new_decimals),
      96 + stock_decimals
    )
  end

  def grouped("-" <> rest), do: "-" <> grouped_unsigned(rest)

  def grouped(value) when is_binary(value), do: grouped_unsigned(value)

  defp grouped_unsigned(value) do
    case String.split(value, ".", parts: 2) do
      [whole] -> group_thousands(whole)
      [whole, fraction] -> group_thousands(whole) <> "." <> fraction
    end
  end

  defp group_thousands(digits) do
    digits
    |> String.reverse()
    |> String.graphemes()
    |> Enum.chunk_every(3)
    |> Enum.map_join(",", &Enum.join/1)
    |> String.reverse()
  end

  def decimal_ratio(value) when is_binary(value) and byte_size(value) <= @max_input_bytes do
    if Regex.match?(~r/\A(?:[0-9]+(?:\.[0-9]+)?|\.[0-9]+)\z/, value) do
      case String.split(value, ".", parts: 2) do
        [whole] ->
          {:ok, String.to_integer(whole), 1}

        [whole, fraction] ->
          {:ok, String.to_integer(whole <> fraction), Integer.pow(10, byte_size(fraction))}
      end
    else
      {:error, :invalid_decimal}
    end
  end

  def decimal_ratio(_), do: {:error, :invalid_decimal}
end
