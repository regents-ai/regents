defmodule RegentsWeb.Autolaunch.ExposureFormat do
  @moduledoc false
  @wad 1_000_000_000_000_000_000
  @usdc_unit 1_000_000
  @zone "America/New_York"

  def usd(nil), do: "—"
  def usd(wad) when is_integer(wad), do: cents(div(wad * 100 + div(@wad, 2), @wad))
  def usdc(nil), do: "—"

  def usdc(micro) when is_integer(micro),
    do: cents(div(micro * 100 + div(@usdc_unit, 2), @usdc_unit))

  def tokens(raw, decimals) when is_integer(raw) and is_integer(decimals),
    do: Regents.Autolaunch.Chain.Rpc.format_units(raw, decimals)

  def parse_tokens(text, decimals) when is_binary(text) do
    with {decimal, ""} <- Decimal.parse(String.trim(text)),
         true <- Decimal.gt?(decimal, 0),
         scaled = Decimal.mult(decimal, Integer.pow(10, decimals)),
         true <- Decimal.integer?(scaled) do
      Decimal.to_integer(scaled)
    else
      _not_an_amount -> nil
    end
  end

  def parse_tokens(_text, _decimals), do: nil
  def times(_price, 0), do: "—"

  def times(price, ledger) do
    tenths = div(price * 10 + div(ledger, 2), ledger)
    "#{div(tenths, 10)}.#{rem(tenths, 10)}×"
  end

  def moment(unix) when is_integer(unix) do
    at = unix |> DateTime.from_unix!() |> DateTime.shift_zone!(@zone)
    Calendar.strftime(at, "%a %-d %b, %-I:%M") <> String.downcase(Calendar.strftime(at, "%p"))
  end

  def time(unix) when is_integer(unix) do
    at = unix |> DateTime.from_unix!() |> DateTime.shift_zone!(@zone)
    Calendar.strftime(at, "%-I:%M") <> String.downcase(Calendar.strftime(at, "%p"))
  end

  def days(first, last) when is_integer(first) and is_integer(last) do
    [from, to] =
      Enum.map([first, last], &(&1 |> DateTime.from_unix!() |> DateTime.shift_zone!(@zone)))

    if from.month == to.month,
      do: "#{from.day}–#{Calendar.strftime(to, "%-d %b")}",
      else: "#{Calendar.strftime(from, "%-d %b")}–#{Calendar.strftime(to, "%-d %b")}"
  end

  defp cents(cents) do
    "$" <>
      group(div(cents, 100)) <>
      "." <> String.pad_leading(Integer.to_string(rem(cents, 100)), 2, "0")
  end

  defp group(dollars) do
    dollars
    |> Integer.to_string()
    |> String.reverse()
    |> String.replace(~r/(\d{3})(?=\d)/, "\\1,")
    |> String.reverse()
  end
end
