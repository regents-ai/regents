defmodule Regents.Autolaunch.Earn.Amount do
  @moduledoc false
  @most 1_000_000_000_000_000_000_000_000_000_000
  @most_digits @most |> Integer.to_string() |> byte_size()
  @type entry :: :empty | {:invalid, reason()} | {:valid, pos_integer()}
  @type reason :: :not_a_number | :too_precise | :zero | :too_large

  def entry(text, decimals) when is_binary(text) or is_nil(text) do
    case String.trim(text || "") do
      "" -> :empty
      typed -> typed |> split() |> units(decimals)
    end
  end

  defp split(typed) do
    case Regex.run(~r/\A(\d*)(?:\.(\d*))?\z/, typed) do
      [_all, whole] when whole != "" -> {:ok, whole, ""}
      [_all, whole, fraction] when whole != "" or fraction != "" -> {:ok, whole, fraction}
      _not_digits -> {:invalid, :not_a_number}
    end
  end

  defp units({:invalid, reason}, _decimals), do: {:invalid, reason}

  defp units({:ok, _whole, fraction}, decimals) when byte_size(fraction) > decimals,
    do: {:invalid, :too_precise}

  defp units({:ok, whole, fraction}, decimals) do
    digits = (whole <> String.pad_trailing(fraction, decimals, "0")) |> String.trim_leading("0")

    case digits do
      "" -> {:invalid, :zero}
      digits when byte_size(digits) > @most_digits -> {:invalid, :too_large}
      digits -> bounded(String.to_integer(digits))
    end
  end

  defp bounded(units) when units > @most, do: {:invalid, :too_large}
  defp bounded(units) when units <= @most, do: {:valid, units}
  def text(units, 0) when is_integer(units) and units >= 0, do: Integer.to_string(units)

  def text(units, decimals) when is_integer(units) and units >= 0 and decimals > 0 do
    digits = units |> Integer.to_string() |> String.pad_leading(decimals + 1, "0")
    {whole, fraction} = String.split_at(digits, -decimals)

    case String.trim_trailing(fraction, "0") do
      "" -> whole
      fraction -> whole <> "." <> fraction
    end
  end
end
