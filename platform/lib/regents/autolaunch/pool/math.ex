defmodule Regents.Autolaunch.Pool.Math do
  @moduledoc false

  @q96 Integer.pow(2, 96)
  @q192 Integer.pow(2, 192)
  @uint160_max Integer.pow(2, 160) - 1
  @uint256_max Integer.pow(2, 256) - 1
  @max_tick 887_272
  @quote_fraction_digits 18
  @tick_ratios [
    {0x2, 0xFFF97272373D413259A46990580E213A},
    {0x4, 0xFFF2E50F5F656932EF12357CF3C7FDCC},
    {0x8, 0xFFE5CACA7E10E4E61C3624EAA0941CD0},
    {0x10, 0xFFCB9843D60F6159C9DB58835C926644},
    {0x20, 0xFF973B41FA98C081472E6896DFB254C0},
    {0x40, 0xFF2EA16466C96A3843EC78B326B52861},
    {0x80, 0xFE5DEE046A99A2A811C461F1969C3053},
    {0x100, 0xFCBE86C7900A88AEDCFFC83B479AA3A4},
    {0x200, 0xF987A7253AC413176F2B074CF7815E54},
    {0x400, 0xF3392B0822B70005940C7A398E4B70F3},
    {0x800, 0xE7159475A2C29B7443B29C7FA6E889D9},
    {0x1000, 0xD097F3BDFD2022B8845AD8F792AA5825},
    {0x2000, 0xA9F746462D870FDF8A65DC1F90E061E5},
    {0x4000, 0x70D869A156D2A1B890BB3DF62BAF32F7},
    {0x8000, 0x31BE135F97D08FD981231505542FCFA6},
    {0x10000, 0x9AA508B5B7A84E1C677DE54F3E99BC9},
    {0x20000, 0x5D6AF8DEDB81196699C329225EE604},
    {0x40000, 0x2216E584F5FA1EA926041BEDFE98},
    {0x80000, 0x48A170391F7DC42444E8FA2}
  ]

  def q96, do: @q96

  def price_ratio(sq, t0?, td, cd) do
    {s2, up, dn} = {sq * sq, Integer.pow(10, td), Integer.pow(10, cd)}
    if t0?, do: {s2 * up, @q192 * dn}, else: {@q192 * up, s2 * dn}
  end

  def currency_per_token(sq, t0?, td, cd)
      when is_integer(sq) and sq in 1..@uint160_max and is_boolean(t0?) and td in 0..255 and
             cd in 0..255 do
    {num, den} = price_ratio(sq, t0?, td, cd)
    {:ok, rational_decimal(num, den)}
  end

  def currency_per_token(_, _, _, _), do: {:error, :invalid_sqrt_price}

  def rational_decimal(num, den) do
    g = Integer.gcd(num, den)
    {num, den} = {div(num, g), div(den, g)}
    twos = factor_count(den, 2, 0)
    fives = factor_count(div(den, Integer.pow(2, twos)), 5, 0)

    if div(den, Integer.pow(2, twos) * Integer.pow(5, fives)) == 1 do
      d = max(twos, fives)
      %{value: format_units(num * div(Integer.pow(10, d), den), d), exact?: true}
    else
      %{value: format_units(div(num * Integer.pow(10, 36), den), 36) <> "…", exact?: false}
    end
  end

  def range_amounts(%{lower: lo, upper: hi, liquidity: liq}, sq) do
    {l, h} = {sqrt_at_tick(lo), sqrt_at_tick(hi)}
    p = sq |> max(l) |> min(h)
    a0 = if p >= h, do: 0, else: div(div(liq * @q96 * (h - p), h), p)
    a1 = if l >= p, do: 0, else: div(liq * (p - l), @q96)
    {a0, a1}
  end

  def sqrt_at_tick(tick) when is_integer(tick) and abs(tick) <= @max_tick do
    m = abs(tick)

    s =
      if Bitwise.band(m, 1) != 0,
        do: 0xFFFCB933BD6FAD37AA2D162D1A594001,
        else: Integer.pow(2, 128)

    r =
      Enum.reduce(@tick_ratios, s, fn {b, f}, r ->
        if Bitwise.band(m, b) != 0, do: Bitwise.bsr(r * f, 128), else: r
      end)

    r = if tick > 0, do: div(@uint256_max, r), else: r
    Bitwise.bsr(r + Integer.pow(2, 32) - 1, 32)
  end

  def int24(w, off), do: w |> Bitwise.bsr(off) |> Bitwise.band(0xFFFFFF) |> signed(24)

  def signed(v, bits),
    do: if(v >= Integer.pow(2, bits - 1), do: v - Integer.pow(2, bits), else: v)

  def cut(value) do
    case String.split(String.trim_trailing(value, "…"), ".", parts: 2) do
      [whole] ->
        whole

      [whole, frac] ->
        case frac |> String.slice(0, @quote_fraction_digits) |> String.trim_trailing("0") do
          "" -> whole
          kept -> whole <> "." <> kept
        end
    end
  end

  defp factor_count(v, p, c),
    do: if(rem(v, p) == 0, do: factor_count(div(v, p), p, c + 1), else: c)

  defp format_units(value, 0), do: Integer.to_string(value)

  defp format_units(value, decimals) when decimals > 0 do
    digits = value |> Integer.to_string() |> String.pad_leading(decimals + 1, "0")
    {whole, fraction} = String.split_at(digits, -decimals)

    case String.trim_trailing(fraction, "0") do
      "" -> whole
      trimmed -> whole <> "." <> trimmed
    end
  end
end
