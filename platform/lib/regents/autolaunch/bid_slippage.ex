defmodule Regents.Autolaunch.BidSlippage do
  @moduledoc false

  def default, do: "5"

  def parse(value) when is_binary(value) and byte_size(value) <= 5 do
    if Regex.match?(~r/\A\d{1,2}(?:\.\d{1,2})?\z/, value) do
      [whole, fraction] = String.split(value <> ".", ".") |> Enum.take(2)

      {:ok,
       String.to_integer(whole) * 100 + String.to_integer(String.pad_trailing(fraction, 2, "0"))}
    else
      {:error, :invalid_slippage}
    end
  end

  def parse(_value), do: {:error, :invalid_slippage}

  def minimum(quote, bps) when is_integer(quote) and quote > 0 and bps in 0..9_999,
    do: quote - div(quote * bps, 10_000)

  def percent(bps),
    do:
      bps
      |> Decimal.new()
      |> Decimal.div(100)
      |> Decimal.normalize()
      |> Decimal.to_string(:normal)
end
