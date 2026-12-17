defmodule Regents.Keyfleet.InfluencerCurve do
  @moduledoc """
  Exact 6-decimal micro-USDC bonding curve arithmetic matching
  `KeyfleetInfluencer.sol` bit-for-bit.

  Paid subscriber steps are 0-indexed (`s = 0, 1, 2, ...`) with marginal price:

      P(s) = base_price + quad_slope * s^2

  Exact closed-form cumulative reserve for `n` paid Keys (`R(0) = 0`):

      R(n) = n * base_price + quad_slope * div((n - 1) * n * (2 * n - 1), 6)

  Every buy adds 5% in fees (`2%` Creator, `2%` Active Key Holders, `1%`
  `REGENT` Stakers) and every sell deducts the same 5% from principal.
  """

  @usdc_decimals 6
  @usdc_scale 1_000_000

  @default_base_price 1_000_000
  @default_quad_slope 10_000
  @min_base_price 100_000
  @max_base_price 1_000_000_000
  @min_quad_slope 100
  @max_quad_slope 1_000_000
  @max_paid_supply 1_000_000

  @creator_fee_bps 200
  @holders_fee_bps 200
  @stakers_fee_bps 100
  @bps_denominator 10_000

  @checkpoint_keys [1, 10, 50, 100]

  @type quote_buy_result :: %{
          principal: non_neg_integer(),
          creator_fee: non_neg_integer(),
          holders_fee: non_neg_integer(),
          stakers_fee: non_neg_integer(),
          total_cost: non_neg_integer(),
          new_spot_price: non_neg_integer()
        }

  @type quote_sell_result :: %{
          principal: non_neg_integer(),
          creator_fee: non_neg_integer(),
          holders_fee: non_neg_integer(),
          stakers_fee: non_neg_integer(),
          net_payout: non_neg_integer(),
          remaining_reserve: non_neg_integer()
        }

  @type checkpoint :: %{
          key_number: pos_integer(),
          step: non_neg_integer(),
          price: non_neg_integer(),
          price_formatted: String.t(),
          reserve: non_neg_integer(),
          reserve_formatted: String.t()
        }

  @spec usdc_decimals() :: 6
  def usdc_decimals, do: @usdc_decimals

  @spec default_base_price() :: 1_000_000
  def default_base_price, do: @default_base_price

  @spec default_quad_slope() :: 10_000
  def default_quad_slope, do: @default_quad_slope

  @spec min_base_price() :: 100_000
  def min_base_price, do: @min_base_price

  @spec max_base_price() :: 1_000_000_000
  def max_base_price, do: @max_base_price

  @spec min_quad_slope() :: 100
  def min_quad_slope, do: @min_quad_slope

  @spec max_quad_slope() :: 1_000_000
  def max_quad_slope, do: @max_quad_slope

  @spec max_paid_supply() :: 1_000_000
  def max_paid_supply, do: @max_paid_supply

  @spec creator_fee_bps() :: 200
  def creator_fee_bps, do: @creator_fee_bps

  @spec holders_fee_bps() :: 200
  def holders_fee_bps, do: @holders_fee_bps

  @spec stakers_fee_bps() :: 100
  def stakers_fee_bps, do: @stakers_fee_bps

  @spec bps_denominator() :: 10_000
  def bps_denominator, do: @bps_denominator

  @doc """
  Marginal USDC price `P(step)` in 6-decimal atomic USDC for 0-indexed paid step `step`.
  """
  @spec price_at(non_neg_integer(), pos_integer(), pos_integer()) :: pos_integer()
  def price_at(step, base_price \\ @default_base_price, quad_slope \\ @default_quad_slope)
      when is_integer(step) and step >= 0 and is_integer(base_price) and is_integer(quad_slope) do
    base_price + quad_slope * step * step
  end

  @doc """
  Exact cumulative USDC reserve `R(supply)` in 6-decimal atomic USDC for `supply` paid Keys.
  """
  @spec reserve_at(non_neg_integer(), pos_integer(), pos_integer()) :: non_neg_integer()
  def reserve_at(supply, base_price \\ @default_base_price, quad_slope \\ @default_quad_slope)

  def reserve_at(0, base_price, quad_slope)
      when is_integer(base_price) and is_integer(quad_slope),
      do: 0

  def reserve_at(supply, base_price, quad_slope)
      when is_integer(supply) and supply > 0 and is_integer(base_price) and
             is_integer(quad_slope) do
    sum_squares = div((supply - 1) * supply * (2 * supply - 1), 6)
    supply * base_price + quad_slope * sum_squares
  end

  @doc """
  Quotes principal, exact `2% / 2% / 1%` fee split, total cost, and post-trade spot price
  for buying `amount` whole subscriber Keys at `current_supply`.
  """
  @spec quote_buy(non_neg_integer(), integer(), integer(), integer()) ::
          {:ok, quote_buy_result()} | {:error, atom()}
  def quote_buy(
        current_supply,
        amount,
        base_price \\ @default_base_price,
        quad_slope \\ @default_quad_slope
      ) do
    with :ok <- validate_curve_params(base_price, quad_slope),
         :ok <- validate_supply(current_supply),
         :ok <- validate_amount(amount),
         :ok <- validate_buy_cap(current_supply, amount) do
      new_supply = current_supply + amount

      principal =
        reserve_at(new_supply, base_price, quad_slope) -
          reserve_at(current_supply, base_price, quad_slope)

      {creator_fee, holders_fee, stakers_fee} = compute_fees(principal)
      total_cost = principal + creator_fee + holders_fee + stakers_fee
      new_spot_price = price_at(new_supply, base_price, quad_slope)

      {:ok,
       %{
         principal: principal,
         creator_fee: creator_fee,
         holders_fee: holders_fee,
         stakers_fee: stakers_fee,
         total_cost: total_cost,
         new_spot_price: new_spot_price
       }}
    end
  end

  @doc """
  Quotes principal, exact `2% / 2% / 1%` fee split, net payout, and remaining curve reserve
  for selling `amount` whole subscriber Keys at `current_supply`.
  """
  @spec quote_sell(non_neg_integer(), integer(), integer(), integer()) ::
          {:ok, quote_sell_result()} | {:error, atom()}
  def quote_sell(
        current_supply,
        amount,
        base_price \\ @default_base_price,
        quad_slope \\ @default_quad_slope
      ) do
    with :ok <- validate_curve_params(base_price, quad_slope),
         :ok <- validate_supply(current_supply),
         :ok <- validate_amount(amount),
         :ok <- validate_sell_supply(current_supply, amount) do
      remaining_reserve = reserve_at(current_supply - amount, base_price, quad_slope)
      principal = reserve_at(current_supply, base_price, quad_slope) - remaining_reserve
      {creator_fee, holders_fee, stakers_fee} = compute_fees(principal)
      net_payout = principal - creator_fee - holders_fee - stakers_fee

      {:ok,
       %{
         principal: principal,
         creator_fee: creator_fee,
         holders_fee: holders_fee,
         stakers_fee: stakers_fee,
         net_payout: net_payout,
         remaining_reserve: remaining_reserve
       }}
    end
  end

  @doc """
  Marginal price and cumulative reserve checkpoints for Paid Keys `#1`, `#10`, `#50`, and `#100`.
  """
  @spec sample_checkpoints(pos_integer(), pos_integer()) :: [checkpoint()]
  def sample_checkpoints(base_price \\ @default_base_price, quad_slope \\ @default_quad_slope) do
    Enum.map(@checkpoint_keys, fn key_number ->
      step = key_number - 1
      price = price_at(step, base_price, quad_slope)
      reserve = reserve_at(key_number, base_price, quad_slope)

      %{
        key_number: key_number,
        step: step,
        price: price,
        price_formatted: format_usdc(price),
        reserve: reserve,
        reserve_formatted: format_usdc(reserve)
      }
    end)
  end

  @doc """
  Formats a 6-decimal micro-USDC integer as a USD string with exact decimal precision
  (at least 2 decimal places, preserving sub-cent digits up to 6 places when non-zero).
  """
  @spec format_usdc(integer()) :: String.t()
  def format_usdc(micro_usdc) when is_integer(micro_usdc) do
    sign = if micro_usdc < 0, do: "-", else: ""
    abs_val = abs(micro_usdc)
    whole = div(abs_val, @usdc_scale)
    frac = rem(abs_val, @usdc_scale)

    whole_str =
      whole
      |> Integer.to_string()
      |> then(&Regex.replace(~r/\B(?=(\d{3})+(?!\d))/, &1, ","))

    frac_str = format_fraction(frac)

    "#{sign}$#{whole_str}.#{frac_str}"
  end

  @doc """
  Parses a decimal USDC string (e.g. `"1.00"`, `"0.01"`, `"$25.50"`) into an exact
  6-decimal micro-USDC non-negative integer without floating-point arithmetic.
  """
  @spec parse_usdc(String.t() | integer()) :: {:ok, non_neg_integer()} | :error
  def parse_usdc(value) when is_integer(value) and value >= 0, do: {:ok, value * @usdc_scale}

  def parse_usdc(value) when is_binary(value) do
    cleaned =
      value
      |> String.trim()
      |> String.trim_leading("$")
      |> String.replace(",", "")

    case Regex.run(~r/\A(\d+)(?:\.(\d*))?\z/, cleaned) do
      [_, whole_str] ->
        {:ok, String.to_integer(whole_str) * @usdc_scale}

      [_, whole_str, frac_str] ->
        padded_frac =
          frac_str
          |> String.pad_trailing(@usdc_decimals, "0")
          |> binary_part(0, @usdc_decimals)

        {:ok, String.to_integer(whole_str) * @usdc_scale + String.to_integer(padded_frac)}

      _other ->
        :error
    end
  end

  def parse_usdc(_other), do: :error

  defp compute_fees(principal) do
    creator_fee = div(principal * @creator_fee_bps, @bps_denominator)
    holders_fee = div(principal * @holders_fee_bps, @bps_denominator)
    stakers_fee = div(principal * @stakers_fee_bps, @bps_denominator)
    {creator_fee, holders_fee, stakers_fee}
  end

  defp validate_curve_params(base_price, quad_slope) do
    cond do
      not is_integer(base_price) or base_price < @min_base_price or base_price > @max_base_price ->
        {:error, :base_price_out_of_bounds}

      not is_integer(quad_slope) or quad_slope < @min_quad_slope or quad_slope > @max_quad_slope ->
        {:error, :quad_slope_out_of_bounds}

      true ->
        :ok
    end
  end

  defp validate_supply(supply)
       when is_integer(supply) and supply >= 0 and supply <= @max_paid_supply,
       do: :ok

  defp validate_supply(_supply), do: {:error, :invalid_supply}

  defp validate_amount(amount) when is_integer(amount) and amount > 0, do: :ok
  defp validate_amount(_amount), do: {:error, :zero_amount}

  defp validate_buy_cap(current_supply, amount)
       when amount <= @max_paid_supply - current_supply,
       do: :ok

  defp validate_buy_cap(_current_supply, _amount), do: {:error, :max_supply_exceeded}

  defp validate_sell_supply(current_supply, amount) when amount <= current_supply, do: :ok
  defp validate_sell_supply(_current_supply, _amount), do: {:error, :insufficient_supply}

  defp format_fraction(frac) do
    six_digits =
      frac
      |> Integer.to_string()
      |> String.pad_leading(@usdc_decimals, "0")

    trimmed = String.trim_trailing(six_digits, "0")

    if byte_size(trimmed) < 2 do
      binary_part(six_digits, 0, 2)
    else
      trimmed
    end
  end
end
