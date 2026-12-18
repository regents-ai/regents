defmodule Regents.Autolaunch.Options.Math do
  @moduledoc false

  alias Regents.Autolaunch.CoveredCalls.Terms

  @decimal_re ~r/\A[0-9]+(?:\.[0-9]+)?\z/
  @max_digits 78
  @bps 10_000
  @usdc_decimals 6
  @wad_decimals 18
  @ray36_decimals 36

  def pow10(0), do: 1
  def pow10(n) when is_integer(n) and n > 0, do: Integer.pow(10, n)

  def ceil_div(0, den) when is_integer(den) and den > 0, do: 0

  def ceil_div(num, den) when is_integer(num) and num > 0 and is_integer(den) and den > 0,
    do: div(num + den - 1, den)

  def parse_decimal_raw(value, decimals)
      when is_binary(value) and is_integer(decimals) and decimals >= 0 do
    with {:ok, whole, frac} <- split_decimal(value),
         true <- byte_size(frac) <= decimals do
      padded = frac <> String.duplicate("0", decimals - byte_size(frac))
      {:ok, String.to_integer(whole <> padded)}
    else
      _invalid -> :error
    end
  end

  def parse_decimal_raw(_value, _decimals), do: :error

  def parse_positive_decimal_raw(value, decimals) do
    case parse_decimal_raw(value, decimals) do
      {:ok, units} when units > 0 -> {:ok, units}
      _other -> :error
    end
  end

  def parse_decimal_rat(value) when is_binary(value) do
    case split_decimal(value) do
      {:ok, whole, frac} ->
        raw_num = String.to_integer(whole <> frac)
        raw_den = pow10(byte_size(frac))
        gcd = Integer.gcd(raw_num, raw_den)
        {:ok, {div(raw_num, gcd), div(raw_den, gcd)}}

      :error ->
        :error
    end
  end

  def parse_decimal_rat(_value), do: :error

  def format_raw(0, decimals) when is_integer(decimals) and decimals >= 0, do: "0"
  def format_raw(units, 0) when is_integer(units) and units > 0, do: Integer.to_string(units)

  def format_raw(units, decimals)
      when is_integer(units) and units < 0 and is_integer(decimals) and decimals >= 0,
      do: "-" <> format_raw(-units, decimals)

  def format_raw(units, decimals)
      when is_integer(units) and units > 0 and is_integer(decimals) and decimals > 0 do
    unit = pow10(decimals)
    whole = div(units, unit)
    frac = rem(units, unit)

    if frac == 0 do
      Integer.to_string(whole)
    else
      trimmed =
        frac
        |> Integer.to_string()
        |> String.pad_leading(decimals, "0")
        |> String.trim_trailing("0")

      "#{whole}.#{trimmed}"
    end
  end

  def format_raw_fixed(units, 0) when is_integer(units) and units >= 0,
    do: Integer.to_string(units)

  def format_raw_fixed(units, decimals)
      when is_integer(units) and units >= 0 and is_integer(decimals) and decimals > 0 do
    unit = pow10(decimals)
    frac = units |> rem(unit) |> Integer.to_string() |> String.pad_leading(decimals, "0")
    "#{div(units, unit)}.#{frac}"
  end

  def encode_strike_raw(option_type, strike_str) do
    with {:ok, side} <- normalize_option_type(option_type),
         {:ok, k18} <- strike_to_wad(strike_str) do
      encode_wad_strike(side, k18)
    end
  end

  def put_collateral_raw(underlying_raw, underlying_decimals, strike_usdc_raw)
      when is_integer(underlying_raw) and underlying_raw >= 0 and
             is_integer(underlying_decimals) and underlying_decimals >= 0 and
             is_integer(strike_usdc_raw) and strike_usdc_raw >= 0 do
    ceil_div(underlying_raw * strike_usdc_raw, pow10(underlying_decimals))
  end

  def call_collateral_raw(underlying_raw) when is_integer(underlying_raw) and underlying_raw >= 0,
    do: underlying_raw

  def put_indication_premium_raw(collateral_raw, indication_str)
      when is_integer(collateral_raw) and collateral_raw >= 0 and is_binary(indication_str) do
    case parse_decimal_rat(indication_str) do
      {:ok, {num, den}} -> {:ok, ceil_div(collateral_raw * num, den)}
      :error -> :error
    end
  end

  def put_indication_premium_raw(_collateral_raw, _indication_str), do: :error

  def call_indication_premium_raw(underlying_raw, underlying_decimals, indication_usdc_str)
      when is_integer(underlying_raw) and underlying_raw >= 0 and
             is_integer(underlying_decimals) and underlying_decimals >= 0 and
             is_binary(indication_usdc_str) do
    case parse_decimal_rat(indication_usdc_str) do
      {:ok, {num, den}} ->
        numer = underlying_raw * num * pow10(@usdc_decimals)
        denom = den * pow10(underlying_decimals)
        {:ok, ceil_div(numer, denom)}

      :error ->
        :error
    end
  end

  def call_indication_premium_raw(_underlying_raw, _underlying_decimals, _indication_usdc_str),
    do: :error

  def fee_comparison(opts) when is_list(opts) or is_map(opts) do
    params = Map.new(opts)
    v2_bps = Map.get(params, :v2_fee_bps, Terms.fee_bps())
    gross = Map.get(params, :gross_premium_usdc_raw)
    greek_bps = Map.get(params, :greek_redemption_fee_bps)
    v2_fee = v2_fee_for(gross, v2_bps)

    %{
      fee_bases_differ: true,
      v2_fee_basis: "premium",
      v2_fee_bps: v2_bps,
      v2_premium_fee_usdc_raw: v2_fee,
      v2_net_premium_usdc_raw: subtract_floor(gross, v2_fee),
      greek_fee_basis: "redemption_payout",
      greek_redemption_fee_bps: greek_bps,
      greek_exercise_fee_usdc_raw: bps_fee(Map.get(params, :strike_usdc_raw), greek_bps),
      greek_return_collateral_fee_raw: bps_fee(Map.get(params, :underlying_raw), greek_bps)
    }
  end

  def exercise_boundary(venue, expiry_s, deadline_s, now_s, paused? \\ false)
      when is_integer(expiry_s) and is_integer(deadline_s) and is_integer(now_s) and
             is_boolean(paused?) do
    {venue_key, boundary} = normalize_venue(venue)
    stage = boundary_stage(venue_key, expiry_s, deadline_s, now_s)
    open? = stage == :exercise and not paused?
    reason = if stage == :exercise and paused?, do: "action_paused", else: nil

    %{
      venue: Atom.to_string(venue_key),
      boundary: boundary,
      stage: stage,
      open: open?,
      paused: paused?,
      reason: reason,
      expiry_s: expiry_s,
      deadline_s: deadline_s,
      now_s: now_s
    }
  end

  def put_summary_text(collateral_raw, underlying_raw, underlying_decimals, symbol) do
    col = format_raw(collateral_raw, @usdc_decimals)
    und = format_raw(underlying_raw, underlying_decimals)

    "You lock #{col} USDC. If fully exercised, you receive approximately #{und} #{symbol}. " <>
      "Its market value could fall below #{col} USDC."
  end

  def outcomes(intent, underlying_raw, underlying_decimals, symbol, collateral_raw, premium_raw) do
    und = format_raw(underlying_raw, underlying_decimals)
    col = format_raw(collateral_raw, @usdc_decimals)
    prem = premium_clause(premium_raw)

    case normalize_intent(intent) do
      :sell_cash_secured_put -> put_outcomes(und, col, symbol, prem)
      :sell_covered_call -> call_outcomes(und, symbol, prem)
    end
  end

  defp split_decimal(value) do
    if Regex.match?(@decimal_re, value) do
      {whole, frac} =
        case String.split(value, ".", parts: 2) do
          [w] -> {w, ""}
          [w, f] -> {w, f}
        end

      if byte_size(whole) + byte_size(frac) <= @max_digits, do: {:ok, whole, frac}, else: :error
    else
      :error
    end
  end

  defp normalize_option_type(type) when type in [:call, "call"], do: {:ok, :call}
  defp normalize_option_type(type) when type in [:put, "put"], do: {:ok, :put}
  defp normalize_option_type(_type), do: :error

  defp strike_to_wad(strike_str) do
    with {:ok, {num, den}} when num > 0 <- parse_decimal_rat(strike_str),
         scaled = num * pow10(@wad_decimals),
         0 <- rem(scaled, den),
         k18 when k18 > 0 <- div(scaled, den) do
      {:ok, k18}
    else
      _invalid -> :error
    end
  end

  defp encode_wad_strike(:call, k18), do: {:ok, k18}

  defp encode_wad_strike(:put, k18) do
    raw = div(pow10(@ray36_decimals), k18)
    if raw > 0, do: {:ok, raw}, else: :error
  end

  defp v2_fee_for(gross, bps) when is_integer(gross) and gross >= 0 and is_integer(bps) do
    if bps == Terms.fee_bps(), do: Terms.fee(gross), else: bps_fee(gross, bps)
  end

  defp v2_fee_for(_gross, _bps), do: nil

  defp bps_fee(amount, bps)
       when is_integer(amount) and amount >= 0 and is_integer(bps) and bps >= 0,
       do: ceil_div(amount * bps, @bps)

  defp bps_fee(_amount, _bps), do: nil

  defp subtract_floor(gross, fee) when is_integer(gross) and is_integer(fee),
    do: max(gross - fee, 0)

  defp subtract_floor(_gross, _fee), do: nil

  defp normalize_venue(venue) when venue in [:greek, "greek"], do: {:greek, "inclusive"}

  defp normalize_venue(venue) when venue in [:covered_calls_v2, "covered_calls_v2"],
    do: {:covered_calls_v2, "exclusive"}

  defp boundary_stage(venue, expiry_s, deadline_s, now_s) do
    cond do
      now_s < expiry_s -> :before_expiry
      in_window?(venue, expiry_s, deadline_s, now_s) -> :exercise
      true -> :closed
    end
  end

  defp in_window?(:greek, expiry_s, deadline_s, now_s),
    do: now_s >= expiry_s and now_s <= deadline_s

  defp in_window?(:covered_calls_v2, expiry_s, deadline_s, now_s),
    do: now_s >= expiry_s and now_s < deadline_s

  defp normalize_intent(intent) when intent in [:sell_cash_secured_put, "sell_cash_secured_put"],
    do: :sell_cash_secured_put

  defp normalize_intent(intent) when intent in [:sell_covered_call, "sell_covered_call"],
    do: :sell_covered_call

  defp premium_clause(raw) when is_integer(raw),
    do: " plus #{format_raw(raw, @usdc_decimals)} USDC gross premium before fees"

  defp premium_clause(_raw), do: ""

  defp put_outcomes(und, col, symbol, prem) do
    %{
      unexercised: "You keep #{col} USDC collateral#{prem}, less any applicable redemption fee.",
      partial:
        "You receive a conditional asset mix of #{symbol} and remaining USDC#{prem}. " <>
          "Pooled Greek Receipts pay exercise consideration first in redemption order.",
      full:
        "You deliver #{col} USDC and receive approximately #{und} #{symbol}#{prem}. " <>
          "Its market value could fall below #{col} USDC."
    }
  end

  defp call_outcomes(und, symbol, prem) do
    %{
      unexercised:
        "You keep #{und} #{symbol} collateral#{prem}, less any applicable redemption fee.",
      partial:
        "You receive a conditional asset mix of USDC strike proceeds and remaining " <>
          "#{symbol}#{prem}. Pooled Greek Receipts pay exercise consideration first " <>
          "in redemption order.",
      full:
        "You deliver #{und} #{symbol} and receive USDC strike proceeds#{prem}. " <>
          "Upside above the strike is capped."
    }
  end
end
