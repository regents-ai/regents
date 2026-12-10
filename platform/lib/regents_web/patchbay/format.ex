defmodule RegentsWeb.Patchbay.Format do
  @moduledoc """
  Shared defensive display formatting helpers for Patchbay:
  thousands-delimited numbers, singular/plural labels, clamped percentages,
  epoch/future-safe timestamps, CJK/wide-script-aware monograms, and list
  pagination metadata.
  """

  @epoch_floor ~U[2020-01-01 00:00:00Z]
  @naive_floor ~N[2020-01-01 00:00:00]
  @date_floor ~D[2020-01-01]
  @seven_days_seconds 7 * 86_400

  @doc "Format an integer with thousands commas (handles negative integers cleanly)."
  def format_int(val) when is_integer(val) and val < 0 do
    "-" <> (abs(val) |> Integer.to_string() |> RegentFormat.add_delimiters())
  end

  def format_int(val) when is_integer(val) do
    val
    |> Integer.to_string()
    |> RegentFormat.add_delimiters()
  end

  def format_int(val) when is_float(val), do: val |> round() |> format_int()
  def format_int(nil), do: "0"
  def format_int(other), do: to_string(other)

  @doc "Format a numeric string such as \"12345678.90\" with thousands commas."
  def format_decimal_string(nil), do: "0.00"

  def format_decimal_string(val) when is_binary(val) do
    trimmed = String.trim(val)

    case Regex.run(~r/\A(-?)([\d,]+)(?:\.(\d+))?\z/, trimmed) do
      [_, sign, whole_raw, frac] ->
        whole = String.replace(whole_raw, ",", "")
        delimited = RegentFormat.add_delimiters(whole)
        if frac == "", do: sign <> delimited, else: "#{sign}#{delimited}.#{frac}"

      [_, sign, whole_raw] ->
        whole = String.replace(whole_raw, ",", "")
        sign <> RegentFormat.add_delimiters(whole)

      _ ->
        trimmed
    end
  end

  def format_decimal_string(val) when is_integer(val), do: "#{format_int(val)}.00"

  def format_decimal_string(val) when is_float(val) do
    val |> :erlang.float_to_binary(decimals: 2) |> format_decimal_string()
  end

  def format_decimal_string(other), do: to_string(other)

  @doc "Format an atomic USDC amount (6 decimals) as \"12,345.67\"."
  def format_usdc_atomic(atomic) when is_integer(atomic) and atomic > 0 do
    whole = div(atomic, 1_000_000)
    cents = div(rem(atomic, 1_000_000), 10_000)
    "#{format_int(whole)}.#{String.pad_leading(Integer.to_string(cents), 2, "0")}"
  end

  def format_usdc_atomic(_zero), do: "0.00"

  @doc "Format a count with correct singular/plural wording and thousands commas."
  def pluralize(1, singular, _plural), do: "1 #{singular}"
  def pluralize(n, _singular, plural) when is_integer(n), do: "#{format_int(n)} #{plural}"
  def pluralize(nil, _singular, plural), do: "0 #{plural}"
  def pluralize(other, _singular, plural), do: "#{format_int(other)} #{plural}"

  @doc "Return the singular or plural noun only (without the leading number)."
  def noun(1, singular, _plural), do: singular
  def noun(_n, _singular, plural), do: plural

  @doc "Clamp a percentage number into 0..100 as an integer."
  def clamp_pct(val) when is_number(val), do: val |> round() |> max(0) |> min(100)
  def clamp_pct(_other), do: 0

  @doc "Clamp a percentage number into 0.0..100.0 as a float."
  def clamp_pct_float(val) when is_number(val), do: (val * 1.0) |> max(0.0) |> min(100.0)
  def clamp_pct_float(_other), do: 0.0

  @doc "Format a 0..100 percentage clamped cleanly to `decimals` places."
  def format_pct(val, decimals \\ 0)

  def format_pct(val, 0) when is_number(val), do: "#{clamp_pct(val)}%"

  def format_pct(val, decimals) when is_number(val) and is_integer(decimals) and decimals > 0 do
    clamped = clamp_pct_float(val)
    :erlang.float_to_binary(clamped, decimals: decimals) <> "%"
  end

  def format_pct(_other, _decimals), do: "—"

  @doc "Format a 0.0..1.0 ratio (such as EPSS or works_for_task) as a clamped 0..100% string."
  def format_ratio_pct(val) when is_number(val), do: "#{clamp_pct(val * 100)}%"
  def format_ratio_pct(_other), do: "—"

  @doc "Whether a datetime is a real modern timestamp (>= 2020-01-01 UTC)."
  def valid_datetime?(%DateTime{} = at), do: DateTime.compare(at, @epoch_floor) != :lt
  def valid_datetime?(%NaiveDateTime{} = at), do: NaiveDateTime.compare(at, @naive_floor) != :lt
  def valid_datetime?(_other), do: false

  @doc "Whether a date or ISO date string is a real modern date (>= 2020-01-01)."
  def valid_date?(%Date{} = d), do: Date.compare(d, @date_floor) != :lt
  def valid_date?(%DateTime{} = dt), do: valid_datetime?(dt)
  def valid_date?(%NaiveDateTime{} = dt), do: valid_datetime?(dt)

  def valid_date?(str) when is_binary(str) do
    case parse_date(str) do
      %Date{} = d -> valid_date?(d)
      _ -> false
    end
  end

  def valid_date?(_other), do: false

  @doc """
  Format a timestamp for human display:
  - Sentinel dates `< 2020-01-01` or `nil` -> `"—"`
  - Recent past (<= 7 days) -> relative time (e.g., `"3 hours ago"`)
  - Older than 7 days -> absolute date (e.g., `"Dec 9, 2026"`)
  - Future dates -> explicit future phrasing (`"in 2 days"` or `"Scheduled Mar 15, 2027"`)
  """
  def format_timestamp(at, now \\ DateTime.utc_now())

  def format_timestamp(%NaiveDateTime{} = at, now) do
    case DateTime.from_naive(at, "Etc/UTC") do
      {:ok, dt} -> format_timestamp(dt, now)
      _ -> "—"
    end
  end

  def format_timestamp(%DateTime{} = at, %DateTime{} = now) do
    if valid_datetime?(at) do
      diff = DateTime.diff(now, at, :second)

      cond do
        diff < -60 ->
          format_future(at, -diff)

        diff <= 59 ->
          "just now"

        diff <= @seven_days_seconds ->
          RegentFormat.relative_time(at, now)

        true ->
          Calendar.strftime(at, "%b %-d, %Y")
      end
    else
      "—"
    end
  end

  def format_timestamp(str, now) when is_binary(str) do
    case DateTime.from_iso8601(String.trim(str)) do
      {:ok, dt, _offset} -> format_timestamp(dt, now)
      _ -> format_date(str)
    end
  end

  def format_timestamp(_other, _now), do: "—"

  defp format_future(_at, ahead) when ahead < 3_600 do
    mins = max(div(ahead, 60), 1)
    "in #{pluralize(mins, "minute", "minutes")}"
  end

  defp format_future(_at, ahead) when ahead < 86_400 do
    hrs = max(div(ahead, 3_600), 1)
    "in #{pluralize(hrs, "hour", "hours")}"
  end

  defp format_future(_at, ahead) when ahead <= @seven_days_seconds do
    days = max(div(ahead, 86_400), 1)
    "in #{pluralize(days, "day", "days")}"
  end

  defp format_future(at, _ahead) do
    "Scheduled #{Calendar.strftime(at, "%b %-d, %Y")}"
  end

  @doc "True only when the timestamp is valid and in the last 7 days (safe for client live-relative ticking)."
  def live_relative?(at, now \\ DateTime.utc_now())

  def live_relative?(%DateTime{} = at, %DateTime{} = now) do
    if valid_datetime?(at) do
      diff = DateTime.diff(now, at, :second)
      diff >= 0 and diff <= @seven_days_seconds
    else
      false
    end
  end

  def live_relative?(_other, _now), do: false

  @doc "Format a full UTC moment for tooltips/detail headers, returning \"—\" for sentinel dates."
  def format_moment(%NaiveDateTime{} = at) do
    case DateTime.from_naive(at, "Etc/UTC") do
      {:ok, dt} -> format_moment(dt)
      _ -> "—"
    end
  end

  def format_moment(%DateTime{} = at) do
    if valid_datetime?(at), do: Calendar.strftime(at, "%-d %b %Y, %H:%M UTC"), else: "—"
  end

  def format_moment(_other), do: "—"

  @doc "Format a Date/DateTime/ISO string as \"Dec 9, 2026\", returning \"—\" for sentinel dates."
  def format_date(%Date{} = d) do
    if valid_date?(d), do: Calendar.strftime(d, "%b %-d, %Y"), else: "—"
  end

  def format_date(%DateTime{} = dt) do
    if valid_datetime?(dt), do: Calendar.strftime(dt, "%b %-d, %Y"), else: "—"
  end

  def format_date(%NaiveDateTime{} = dt) do
    if valid_datetime?(dt), do: Calendar.strftime(dt, "%b %-d, %Y"), else: "—"
  end

  def format_date(str) when is_binary(str) do
    case parse_date(str) do
      %Date{} = d -> format_date(d)
      _ -> "—"
    end
  end

  def format_date(_other), do: "—"

  @doc "Format a Date/ISO string as ISO-8601 if valid (>= 2020-01-01), else nil."
  def valid_iso_date(%Date{} = d), do: if(valid_date?(d), do: Date.to_iso8601(d), else: nil)

  def valid_iso_date(%DateTime{} = dt),
    do: if(valid_datetime?(dt), do: DateTime.to_iso8601(dt), else: nil)

  def valid_iso_date(str) when is_binary(str) do
    case parse_date(str) do
      %Date{} = d -> if valid_date?(d), do: Date.to_iso8601(d), else: nil
      _ -> nil
    end
  end

  def valid_iso_date(_other), do: nil

  defp parse_date(str) do
    trimmed = String.trim(str)

    case Date.from_iso8601(trimmed) do
      {:ok, d} ->
        d

      _ ->
        case DateTime.from_iso8601(trimmed) do
          {:ok, dt, _} -> DateTime.to_date(dt)
          _ -> nil
        end
    end
  end

  @doc """
  Build an avatar monogram. Takes 1 grapheme for CJK, Hangul, Kana, Arabic,
  Hebrew, Indic, and Emoji/wide scripts so glyphs never cramp inside circular
  avatars; takes 2 initials for Latin/Cyrillic/Greek names.
  """
  def monogram(name, fallback \\ "PB")

  def monogram(name, fallback) when is_binary(name) do
    trimmed = name |> String.trim() |> String.replace(~r/^[\p{P}\p{Z}\s]+/u, "")

    case String.first(trimmed) do
      nil ->
        fallback

      first ->
        if wide_or_non_latin_grapheme?(first) do
          first
        else
          latin_monogram(trimmed, fallback)
        end
    end
  end

  def monogram(_other, fallback), do: fallback

  defp wide_or_non_latin_grapheme?(<<cp::utf8, _rest::binary>>) do
    cp > 0x2E7F or
      cp in 0x0590..0x06FF or
      cp in 0x0900..0x109F or
      cp in 0x1100..0x11FF or
      cp in 0x2600..0x27BF
  end

  defp wide_or_non_latin_grapheme?(_other), do: false

  defp latin_monogram(text, fallback) do
    clean = String.replace(text, ~r/[^\p{L}\p{N}\s-]/u, "")

    case String.split(clean, ~r/[\s-]+/u, trim: true) do
      [a, b | _] -> String.upcase((String.first(a) || "") <> (String.first(b) || ""))
      [single] -> single |> String.slice(0, 2) |> String.upcase()
      _ -> fallback
    end
    |> case do
      "" -> fallback
      letters -> letters
    end
  end

  @doc "Slice a list into a deterministic page with `from`/`to`/`total` range metadata."
  def paginate_list(list, requested_page, page_size \\ 25) do
    items_all = List.wrap(list)
    total = length(items_all)
    size = max(page_size, 1)
    pages = max(div(total + size - 1, size), 1)
    page = parse_page(requested_page) |> max(1) |> min(pages)
    offset = (page - 1) * size
    items = Enum.slice(items_all, offset, size)
    from = if total == 0, do: 0, else: offset + 1
    to = if total == 0, do: 0, else: offset + length(items)

    %{
      items: items,
      page: page,
      pages: pages,
      total: total,
      offset: offset,
      from: from,
      to: to,
      page_size: size
    }
  end

  @doc "Format a pagination range summary like \"Showing 1–25 of 1,000\"."
  def showing_summary(%{total: 0}), do: "Showing 0 of 0"

  def showing_summary(%{from: from, to: to, total: total}) do
    "Showing #{format_int(from)}–#{format_int(to)} of #{format_int(total)}"
  end

  @doc "Parse a positive page number from string or integer."
  def parse_page(val) when is_integer(val) and val >= 1, do: val

  def parse_page(val) when is_binary(val) do
    case Integer.parse(String.trim(val)) do
      {n, ""} when n >= 1 -> n
      _ -> 1
    end
  end

  def parse_page(_other), do: 1

  @doc "Return a trimmed non-empty image src string, or nil."
  def nonblank_src(src) when is_binary(src) do
    case String.trim(src) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  def nonblank_src(_other), do: nil

  @doc "Split a tag/pill list into `{visible, overflow}` at `limit` (default 4)."
  def split_tags(list, limit \\ 4) do
    list |> List.wrap() |> Enum.split(limit)
  end
end
