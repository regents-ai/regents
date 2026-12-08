defmodule Regents.Chain.Format do
  @moduledoc """
  Pure numeric and token display formatting shared across Regents domains and LiveViews.
  """

  @doc "Inserts thousands commas into an integer or whole-number string, preserving a leading minus sign."
  @spec group_int(integer() | String.t()) :: String.t()
  def group_int(n) when is_integer(n), do: n |> Integer.to_string() |> group_int()
  def group_int("-" <> rest), do: "-" <> group_int(rest)

  def group_int(str) when is_binary(str) do
    Regex.replace(~r/\B(?=(\d{3})+(?!\d))/, str, ",")
  end

  def group_int(other), do: to_string(other)

  @doc "Inserts thousands commas into the whole part of a decimal string."
  @spec group_decimal(String.t()) :: String.t()
  def group_decimal("-" <> rest), do: "-" <> group_decimal(rest)

  def group_decimal(str) when is_binary(str) do
    case String.split(str, ".", parts: 2) do
      [whole, frac] -> "#{group_int(whole)}.#{frac}"
      [whole] -> group_int(whole)
    end
  end

  @doc "Formats a `%Decimal{}` to a plain 2-decimal string without commas (machine-readable JSON contract)."
  @spec usd_plain(Decimal.t()) :: String.t()
  def usd_plain(%Decimal{} = d), do: d |> Decimal.round(2) |> Decimal.to_string(:normal)

  @doc "Formats a `%Decimal{}` to a 2-decimal comma-grouped USD figure without a `$` prefix."
  @spec usd_commas(Decimal.t()) :: String.t()
  def usd_commas(%Decimal{} = d), do: d |> usd_plain() |> group_decimal()

  @doc ~S[Formats a USD value or `%Decimal{}` with `$` prefix and thousands separators (e.g. "$1,234.56" or "-$12.34").]
  @spec usd_display(Decimal.t() | String.t() | term()) :: String.t() | term()
  def usd_display(%Decimal{} = d), do: d |> usd_plain() |> usd_display()
  def usd_display("-" <> rest), do: "-$#{group_decimal(rest)}"
  def usd_display(str) when is_binary(str), do: "$#{group_decimal(str)}"
  def usd_display(other), do: other

  @doc """
  Formats a decimal balance string with thousands separators, capping fractional digits
  at `max_frac` (default 6), trimming trailing zeros, and showing `<0.000001` for positive
  sub-threshold dust.
  """
  @spec compact_decimal(String.t() | term(), pos_integer()) :: String.t() | term()
  def compact_decimal(value, max_frac \\ 6)

  def compact_decimal(str, max_frac)
      when is_binary(str) and is_integer(max_frac) and max_frac > 0 do
    case String.split(str, ".", parts: 2) do
      [whole, frac] -> format_compact_fraction(whole, frac, max_frac)
      [whole] -> group_int(whole)
    end
  end

  def compact_decimal(other, _max_frac), do: other

  defp format_compact_fraction(whole, frac, max_frac) do
    capped = trim_fraction(frac, max_frac)

    cond do
      capped == "" and whole == "0" and String.trim(frac, "0") != "" ->
        "<0." <> String.duplicate("0", max_frac - 1) <> "1"

      capped == "" ->
        group_int(whole)

      true ->
        "#{group_int(whole)}.#{capped}"
    end
  end

  defp trim_fraction(frac, max_frac) when byte_size(frac) > max_frac,
    do: frac |> String.slice(0, max_frac) |> String.trim_trailing("0")

  defp trim_fraction(frac, _max_frac), do: String.trim_trailing(frac, "0")

  @doc """
  Formats a swap/quote amount with adaptive decimal precision (`0.x` up to 6 decimals,
  `1..999` up to 4 decimals, `>=1,000` up to 2 decimals) and thousands separators.
  """
  @spec quote_amount(String.t() | term()) :: String.t() | term()
  def quote_amount(str) when is_binary(str) do
    case String.split(str, ".", parts: 2) do
      [whole, frac] -> format_quote_fraction(str, whole, frac)
      [whole] -> group_int(whole)
    end
  end

  def quote_amount(other), do: other

  defp format_quote_fraction(raw, whole, frac) do
    max_frac = quote_max_fraction(whole)
    capped = frac |> String.slice(0, max_frac) |> String.trim_trailing("0")

    cond do
      capped == "" and whole == "0" and String.trim(frac, "0") != "" -> raw
      capped == "" -> group_int(whole)
      true -> "#{group_int(whole)}.#{capped}"
    end
  end

  defp quote_max_fraction("0"), do: 6
  defp quote_max_fraction(whole) when byte_size(whole) >= 4, do: 2
  defp quote_max_fraction(_whole), do: 4
end
