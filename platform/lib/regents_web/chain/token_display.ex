defmodule RegentsWeb.Chain.TokenDisplay do
  @moduledoc """
  How the Stake, Redeem and Account pages write a figure.

  A token amount is written to four significant digits with a thousand,
  million, billion or trillion suffix: 9.76k, 101.4k, 76.75 million,
  1.044 billion. USDC is money and is always written in full to two decimals
  with thousands separators: 10,432.12. Digits beyond what is shown are
  dropped, never rounded up, so a figure never says more than the position
  behind it. A count such as a block number is a whole number with separators.
  Wherever a figure was shortened, the exact figure stays readable to
  assistive technology and on hover. The figure on screen is marked
  `data-count`, so a part of the page that rolls its figures can find them.
  """
  use Phoenix.Component

  alias Regents.Chain.Format

  @significant_digits 4
  @scales [
    {Decimal.new(1_000_000_000_000), " trillion"},
    {Decimal.new(1_000_000_000), " billion"},
    {Decimal.new(1_000_000), " million"},
    {Decimal.new(1_000), "k"}
  ]

  attr :amount, :any, default: nil
  attr :unit, :string, default: nil

  @doc """
  A read-only figure. It is shortened on screen while the exact amount stays
  readable to assistive technology and on hover. Never an input.

  A figure the last reading could not get is `:unavailable` and is written out
  in words, so nobody reads a missing figure as a zero. An approval with no
  practical limit is `:unlimited` and is written as that word.
  """
  def amount(%{amount: nil} = assigns) do
    ~H"""
    —
    """
  end

  def amount(%{amount: :unavailable} = assigns) do
    ~H"""
    <span class="figure-unavailable">Unavailable right now</span>
    """
  end

  def amount(%{amount: :unlimited} = assigns) do
    ~H"""
    Unlimited
    """
  end

  def amount(assigns) do
    assigns
    |> assign(
      exact: assigns.amount |> delimit() |> with_unit(assigns.unit),
      shown: assigns.amount |> shown(assigns.unit) |> with_unit(assigns.unit)
    )
    |> figure()
  end

  defp figure(%{exact: same, shown: same} = assigns) do
    ~H"""
    <span data-count>{@exact}</span>
    """
  end

  defp figure(assigns) do
    ~H"""
    <span aria-hidden="true" title={@exact} data-count>{@shown}</span>
    <span class="visually-hidden">{@exact}</span>
    """
  end

  defp with_unit(figure, nil), do: figure
  defp with_unit(figure, unit), do: "#{figure} #{unit}"

  @doc "The figure as the page writes it: money for USDC, a compact amount otherwise."
  def shown(amount, "USDC"), do: money(amount)
  def shown(amount, _unit), do: compact(amount)

  @doc "A whole count such as a block number, with thousands separators."
  def count(value) when is_integer(value), do: Format.group_int(value)
  def count(other), do: Format.group_int(other)

  @doc ~S[Formats a USD value or `%Decimal{}` with `$` prefix and thousands separators ("$1,234.56" or "-$12.34").]
  defdelegate usd(value), to: Format, as: :usd_display

  @doc "Formats a decimal balance string with commas, capped fractional digits (default 6), and `<0.000001` for positive dust."
  def compact_decimal(value, max_frac \\ 6), do: Format.compact_decimal(value, max_frac)

  @doc "Formats a swap/quote amount with adaptive decimal precision (6/4/2 decimals) and thousands separators."
  defdelegate quote_amount(value), to: Format

  @doc """
  Money: always two decimals with thousands separators, as in 10,432.12. The
  third decimal is dropped, never rounded up, so a balance is never overstated.
  """
  def money(amount) do
    amount
    |> Decimal.new()
    |> Decimal.round(2, :down)
    |> Decimal.to_string(:normal)
    |> delimit()
  end

  @doc """
  A token amount to four significant digits, suffixed by its scale: 9.76k,
  10.45k, 101.4k, 76.75 million, 755.5 million, 1.044 billion. Trailing zeros
  are dropped, so 67,000 is 67k and 100,000,000,000 is 100 billion. The digits
  beyond the fourth are dropped, never rounded up: the figure shown is allowed
  to say less than the position, never more, so a customer who types exactly
  what they read is never refused for exceeding it.
  """
  def compact(amount) do
    rounded = amount |> Decimal.new() |> significant(@significant_digits)

    {scale, suffix} =
      Enum.find(@scales, {Decimal.new(1), ""}, fn {scale, _suffix} ->
        rounded |> Decimal.abs() |> Decimal.gte?(scale)
      end)

    rounded
    |> Decimal.div(scale)
    |> Decimal.normalize()
    |> Decimal.to_string(:normal)
    |> Kernel.<>(suffix)
  end

  @short_scales [
    {Decimal.new(1_000_000_000), "b"},
    {Decimal.new(1_000_000), "m"},
    {Decimal.new(1_000), "k"}
  ]

  @doc """
  A figure to three significant digits with a letter suffix: 510k, 1.04m, 12.3b.
  Values under a thousand are a plain integer. Trailing zeros after the point
  are dropped. Digits beyond the third are dropped, never rounded up.
  """
  def short(amount) do
    rounded = amount |> Decimal.new() |> significant(3)

    if Decimal.lt?(Decimal.abs(rounded), Decimal.new(1_000)) do
      rounded
      |> Decimal.round(0, :down)
      |> Decimal.to_string(:normal)
    else
      {scale, suffix} =
        Enum.find(@short_scales, fn {scale, _suffix} ->
          rounded |> Decimal.abs() |> Decimal.gte?(scale)
        end)

      rounded
      |> Decimal.div(scale)
      |> Decimal.normalize()
      |> Decimal.to_string(:normal)
      |> Kernel.<>(suffix)
    end
  end

  @doc "The price of one token, to three significant figures: 0.0000158 or 3.14."
  def price(amount) do
    amount |> Decimal.new() |> significant(3) |> Decimal.normalize() |> Decimal.to_string(:normal)
  end

  defp significant(%Decimal{coef: 0} = zero, _digits), do: zero

  # The exponent of the leading digit decides how many decimal places keep
  # exactly `digits` significant ones; a negative count drops whole digits.
  defp significant(%Decimal{coef: coef, exp: exp} = decimal, digits) do
    magnitude = exp + length(Integer.digits(coef)) - 1
    Decimal.round(decimal, digits - 1 - magnitude, :down)
  end

  # Only the whole part is grouped: 1234567.89 reads 1,234,567.89.
  defp delimit(figure), do: Format.group_decimal(figure)
end
