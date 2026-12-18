defmodule RegentsWeb.Autolaunch.CoveredCallsFormat do
  @moduledoc false
  alias Regents.Autolaunch.Chain.Rpc
  alias Regents.Autolaunch.CoveredCalls.Terms

  @usdc_unit 1_000_000
  @largest 2 ** 128 - 1
  @last_moment 253_402_300_799
  @beyond "After 9999"

  def usd(nil), do: "—"
  def usd(micro) when is_integer(micro), do: "$" <> RegentFormat.token_amount(micro, 6)
  def unit_price(nil), do: "—"
  def unit_price(micro) when rem(micro, 10_000) == 0, do: usd(micro)
  def unit_price(micro), do: "$" <> tokens(micro, @usdc_unit)

  def offer_label(side, symbol, offer) when side in ["Buy", "Sell"] do
    kind = if side == "Buy", do: "listing", else: "bid"

    "#{side} #{symbol} calls, #{kind} #{offer.id}. Premium #{unit_price(offer.premium_per_token)} per token, strike #{unit_price(offer.strike_per_token)} per token."
  end

  def usd_due(nil), do: "—"
  def usd_due(micro) when is_integer(micro), do: usd(div(micro + 9_999, 10_000) * 10_000)

  def tokens(raw, unit) when is_integer(raw) and is_integer(unit),
    do:
      raw
      |> Rpc.format_units(decimals(unit))
      |> RegentsWeb.Autolaunch.Components.AutolaunchHelpers.grouped_decimal_str()

  def parse_tokens(text, unit) when is_binary(text), do: parse(String.trim(text), unit)
  def parse_tokens(_, _), do: nil

  def parse_usd(text) when is_binary(text) do
    with cents when is_integer(cents) <-
           text |> String.trim() |> String.replace_prefix("$", "") |> parse(100),
         micro = cents * div(@usdc_unit, 100),
         true <- micro <= @largest do
      micro
    else
      _ -> nil
    end
  end

  def parse_usd(_), do: nil
  def total(raw, per_token, unit), do: Terms.usdc_for(raw, per_token, unit)
  def expiry(unix) when is_integer(unix), do: at(unix, "%a %-d %b, %H:%M UTC")
  def date(unix) when is_integer(unix), do: at(unix, "%-d %b")
  def utc_time(unix) when is_integer(unix), do: at(unix, "%a %H:%M UTC")
  def window_closes(unix) when is_integer(unix), do: expiry(unix + Terms.exercise_window())
  def window(expiry) when is_integer(expiry) and expiry > @last_moment, do: @beyond

  def window(expiry) when is_integer(expiry),
    do: "#{moment(expiry)} – #{moment(expiry + Terms.exercise_window())}\u00a0UTC"

  def at(unix, format) when is_integer(unix) and unix <= @last_moment,
    do: unix |> DateTime.from_unix!() |> Calendar.strftime(format)

  def at(unix, _) when is_integer(unix), do: @beyond

  def iso(unix) when is_integer(unix) and unix <= @last_moment,
    do: unix |> DateTime.from_unix!() |> DateTime.to_iso8601()

  def iso(unix) when is_integer(unix), do: nil
  def closes_in(s) when s <= 0, do: "Closed"
  def closes_in(s) when s >= 3_600, do: "Closes in #{div(s, 3_600)} h"
  def closes_in(s), do: "Closes in #{max(div(s, 60), 1)} min"

  def plain_usd(micro) when is_integer(micro) do
    cents = div(micro + 5_000, 10_000)
    "#{div(cents, 100)}.#{cents |> rem(100) |> Integer.to_string() |> String.pad_leading(2, "0")}"
  end

  defp moment(unix), do: at(unix, "%a\u00a0%-d\u00a0%b\u00a0%H:%M")
  defp decimals(unit), do: String.length(Integer.to_string(unit)) - 1

  defp parse(text, unit) do
    decimals = decimals(unit)

    with [_, whole | fraction] <- Regex.run(~r/\A(\d*)(?:\.(\d*))?\z/, text),
         fraction = Enum.join(fraction),
         true <- whole <> fraction != "",
         fraction = String.trim_trailing(fraction, "0"),
         true <- String.length(fraction) <= decimals,
         raw =
           String.to_integer("0" <> whole) * unit +
             String.to_integer("0" <> String.pad_trailing(fraction, decimals, "0")),
         true <- raw > 0 and raw <= @largest do
      raw
    else
      _ -> nil
    end
  end
end
