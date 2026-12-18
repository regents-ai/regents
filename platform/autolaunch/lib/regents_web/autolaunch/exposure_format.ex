defmodule RegentsWeb.Autolaunch.ExposureFormat do
  @moduledoc false
  alias Regents.Autolaunch.Chain.Rpc
  alias Regents.Autolaunch.Stocks.Amounts

  @wad 1_000_000_000_000_000_000
  @usdc_unit 1_000_000
  @zone "America/New_York"
  @min_valid_unix 1_577_836_800

  def usd(nil), do: "—"
  def usd(wad) when is_integer(wad) and wad < 0, do: "-" <> usd(-wad)
  def usd(wad) when is_integer(wad), do: cents(div(wad * 100 + div(@wad, 2), @wad))
  def usdc(nil), do: "—"
  def usdc(micro) when is_integer(micro) and micro < 0, do: "-" <> usdc(-micro)

  def usdc(micro) when is_integer(micro),
    do: cents(div(micro * 100 + div(@usdc_unit, 2), @usdc_unit))

  def tokens(raw, decimals) when is_integer(raw) and is_integer(decimals),
    do:
      raw
      |> Rpc.format_units(decimals)
      |> RegentsWeb.Autolaunch.Components.AutolaunchHelpers.grouped_decimal_str()

  def parse_tokens(text, decimals) when is_binary(text) do
    with {decimal, ""} <- Decimal.parse(String.trim(text)),
         true <- Decimal.gt?(decimal, 0),
         scaled = Decimal.mult(decimal, Integer.pow(10, decimals)),
         true <- Decimal.integer?(scaled) do
      Decimal.to_integer(scaled)
    else
      _ -> nil
    end
  end

  def parse_tokens(_, _), do: nil
  def times(_, ledger) when not is_integer(ledger) or ledger <= 0, do: "—"

  def times(price, ledger) do
    tenths = div(price * 10 + div(ledger, 2), ledger)
    "#{Amounts.grouped(Integer.to_string(div(tenths, 10)))}.#{rem(tenths, 10)}×"
  end

  def moment(unix) when is_integer(unix) and unix < @min_valid_unix, do: "—"
  def moment(unix) when is_integer(unix), do: format_ny(unix, "%a %-d %b, %-I:%M")
  def time(unix) when is_integer(unix) and unix < @min_valid_unix, do: "—"
  def time(unix) when is_integer(unix), do: format_ny(unix, "%-I:%M")

  def days(first, last)
      when is_integer(first) and is_integer(last) and
             (first < @min_valid_unix or last < @min_valid_unix),
      do: "—"

  def days(first, last) when is_integer(first) and is_integer(last) do
    [from, to] = Enum.map([first, last], &at_ny/1)

    if from.month == to.month,
      do: "#{from.day}–#{Calendar.strftime(to, "%-d %b")}",
      else: "#{Calendar.strftime(from, "%-d %b")}–#{Calendar.strftime(to, "%-d %b")}"
  end

  defp at_ny(unix), do: unix |> DateTime.from_unix!() |> DateTime.shift_zone!(@zone)

  defp format_ny(unix, fmt) do
    at = at_ny(unix)
    Calendar.strftime(at, fmt) <> String.downcase(Calendar.strftime(at, "%p"))
  end

  def cents(c) when is_integer(c) and c < 0, do: "-" <> cents(-c)

  def cents(c) when is_integer(c) do
    "$#{Amounts.grouped(Integer.to_string(div(c, 100)))}." <>
      String.pad_leading(Integer.to_string(rem(c, 100)), 2, "0")
  end
end
