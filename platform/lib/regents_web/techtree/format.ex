defmodule RegentsWeb.Techtree.Format do
  @moduledoc """
  Shared number, currency, byte-size, duration, pluralization, date/epoch-guard,
  and pagination helpers for Techtree web views.
  """

  @epoch_floor_dt ~U[2020-01-01 00:00:00Z]
  @epoch_floor_ndt ~N[2020-01-01 00:00:00]
  @epoch_floor_date ~D[2020-01-01]

  @doc "Formats an integer with thousands commas (e.g. `1_000_000` -> `\"1,000,000\"`)."
  @spec int(integer() | nil) :: String.t()
  def int(n) when is_integer(n) and n < 0,
    do: "-" <> RegentFormat.add_delimiters(Integer.to_string(abs(n)))

  def int(n) when is_integer(n),
    do: RegentFormat.add_delimiters(Integer.to_string(n))

  def int(_), do: "—"

  @doc """
  Formats a number cleanly without IEEE 754 floating-point noise and with
  thousands separators on the integer part.
  """
  @spec number(number() | Decimal.t() | nil, non_neg_integer()) :: String.t()
  def number(nil, _decimals), do: "—"
  def number(n, _decimals) when is_integer(n), do: int(n)

  def number(%Decimal{} = d, decimals) do
    rounded = d |> Decimal.round(decimals) |> Decimal.normalize()

    if Decimal.eq?(rounded, 0) do
      "0"
    else
      format_numeric_string(Decimal.to_string(rounded, :normal))
    end
  end

  def number(n, decimals) when is_float(n) do
    rounded = Float.round(n, decimals)

    if rounded == 0.0 do
      "0"
    else
      bin = :erlang.float_to_binary(rounded, decimals: decimals)
      trimmed = trim_trailing_zeros(bin)
      format_numeric_string(trimmed)
    end
  end

  def number(_, _), do: "—"

  @doc "Formats a number to fixed decimal places with thousands commas."
  @spec fixed(number() | nil, non_neg_integer()) :: String.t()
  def fixed(n, decimals) when is_number(n) and is_integer(decimals) and decimals >= 0 do
    f = Float.round(n / 1, decimals)
    f = if f == 0.0, do: 0.0, else: f
    format_numeric_string(:erlang.float_to_binary(f, decimals: decimals))
  end

  def fixed(_, _), do: "—"

  @doc "Formats a numeric USD value with thousands commas (`$12,345,678.90`)."
  @spec usd(number() | nil, keyword()) :: String.t()
  def usd(value, opts \\ [])

  def usd(value, opts) when is_number(value) do
    subdollar_3? = Keyword.get(opts, :subdollar_3?, false)
    sign = if value < 0, do: "-", else: ""
    mag = abs(value)
    decimals = if subdollar_3? and mag > 0 and mag < 1, do: 3, else: 2
    sign <> "$" <> fixed(mag, decimals)
  end

  def usd(_, _opts), do: "—"

  @doc "Formats a `Decimal` USD amount with thousands commas, preserving `\"under $0.01\"`."
  @spec usd_decimal(Decimal.t() | nil) :: String.t()
  def usd_decimal(nil), do: "$0.00"

  def usd_decimal(%Decimal{} = amount) do
    rounded = Decimal.round(amount, 2)

    cond do
      Decimal.eq?(rounded, 0) and Decimal.gt?(amount, 0) ->
        "under $0.01"

      Decimal.lt?(rounded, 0) ->
        "-$" <> format_numeric_string(Decimal.to_string(Decimal.abs(rounded), :normal))

      true ->
        "$" <> format_numeric_string(Decimal.to_string(rounded, :normal))
    end
  end

  @doc "Formats integer USD cents with thousands commas (`123456` -> `\"$1,234.56\"`)."
  @spec cents(integer() | nil) :: String.t()
  def cents(value) when is_integer(value) do
    sign = if value < 0, do: "-", else: ""
    mag = abs(value)
    dollars = div(mag, 100)
    rem_cents = rem(mag, 100)

    sign <>
      "$" <>
      RegentFormat.add_delimiters(Integer.to_string(dollars)) <>
      "." <> String.pad_leading(Integer.to_string(rem_cents), 2, "0")
  end

  def cents(_), do: "—"

  @doc """
  Formats a byte count, rolling cleanly through bytes, KB, MB, and GB,
  and using singular `\"1 byte\"`.
  """
  @spec bytes(integer() | nil) :: String.t()
  def bytes(b) when is_integer(b) and b <= 0, do: "0 bytes"
  def bytes(1), do: "1 byte"
  def bytes(b) when is_integer(b) and b < 1024, do: "#{int(b)} bytes"
  def bytes(b) when is_integer(b) and b < 1_048_576, do: "#{fixed(b / 1024, 1)} KB"
  def bytes(b) when is_integer(b) and b < 1_073_741_824, do: "#{fixed(b / 1_048_576, 1)} MB"
  def bytes(b) when is_integer(b), do: "#{fixed(b / 1_073_741_824, 2)} GB"
  def bytes(_), do: "—"

  @doc "Formats a count with proper singular/plural agreement and thousands commas."
  @spec plural(integer() | nil, String.t(), String.t()) :: String.t()
  def plural(1, singular, _plural), do: "1 #{singular}"
  def plural(n, _singular, plural_word) when is_integer(n), do: "#{int(n)} #{plural_word}"
  def plural(_, _singular, plural_word), do: "0 #{plural_word}"

  @doc "Clamps a numeric percentage to `0.0..100.0`."
  @spec clamp_pct(number() | nil) :: float()
  def clamp_pct(v) when is_number(v), do: (v * 1.0) |> max(0.0) |> min(100.0)
  def clamp_pct(_), do: 0.0

  @doc "Computes a clamped percentage in `0.0..100.0`, guarding zero denominators."
  @spec share_pct(number() | nil, number() | nil) :: float()
  def share_pct(solved, attempts)
      when is_number(solved) and is_number(attempts) and attempts > 0 do
    clamp_pct(solved * 100.0 / attempts)
  end

  def share_pct(_, _), do: 0.0

  @doc """
  Formats elapsed seconds, rolling `>= 60m` up to hours and days
  (e.g. `4_622_400` -> `\"53d 12h\"`, `142` -> `\"2m 22s\"`).
  """
  @spec duration_elapsed(number() | nil) :: String.t()
  def duration_elapsed(sec) when is_number(sec) and sec >= 0 do
    total = trunc(sec)

    cond do
      total < 60 ->
        "#{total}s"

      total < 3_600 ->
        "#{div(total, 60)}m #{rem(total, 60)}s"

      total < 86_400 ->
        hours = div(total, 3_600)
        mins = div(rem(total, 3_600), 60)
        if mins == 0, do: "#{hours}h", else: "#{hours}h #{mins}m"

      true ->
        days = div(total, 86_400)
        hours = div(rem(total, 86_400), 3_600)
        if hours == 0, do: "#{int(days)}d", else: "#{int(days)}d #{hours}h"
    end
  end

  def duration_elapsed(_), do: "—"

  @doc """
  Formats a compact duration for grids (`45s`, `3m`, `1h 30m`, `53d 12h`),
  rolling `>= 60m` up to hours and days.
  """
  @spec duration_compact(number() | nil) :: String.t()
  def duration_compact(sec) when is_number(sec) and sec >= 0 do
    if sec < 60 do
      "#{round(sec)}s"
    else
      total_mins = round(sec / 60)

      cond do
        total_mins < 60 ->
          "#{total_mins}m"

        total_mins < 1_440 ->
          hours = div(total_mins, 60)
          mins = rem(total_mins, 60)
          if mins == 0, do: "#{hours}h", else: "#{hours}h #{mins}m"

        true ->
          days = div(total_mins, 1_440)
          hours = div(rem(total_mins, 1_440), 60)
          if hours == 0, do: "#{int(days)}d", else: "#{int(days)}d #{hours}h"
      end
    end
  end

  def duration_compact(_), do: "—"

  @doc "Returns true when a Date/DateTime/ISO string is at or after 2020-01-01 (not an epoch sentinel)."
  @spec valid_timestamp?(DateTime.t() | NaiveDateTime.t() | Date.t() | String.t() | nil) ::
          boolean()
  def valid_timestamp?(%DateTime{} = dt), do: DateTime.compare(dt, @epoch_floor_dt) != :lt
  def valid_timestamp?(%NaiveDateTime{} = ndt), do: NaiveDateTime.compare(ndt, @epoch_floor_ndt) != :lt
  def valid_timestamp?(%Date{} = d), do: Date.compare(d, @epoch_floor_date) != :lt

  def valid_timestamp?(iso) when is_binary(iso) do
    case parse_iso(iso) do
      {:ok, dt} -> valid_timestamp?(dt)
      :error -> false
    end
  end

  def valid_timestamp?(_), do: false

  @doc """
  Formats a `Date` or `DateTime` as a calendar day, returning `\"—\"` for epoch
  sentinels (`< 2020-01-01`) and prefixing future dates with `\"Scheduled \"`
  unless `allow_future?: true`.
  """
  @spec format_date(Date.t() | DateTime.t() | NaiveDateTime.t() | nil, keyword()) :: String.t()
  def format_date(value, opts \\ []) do
    fmt = Keyword.get(opts, :format, "%-d %b %Y")
    allow_future? = Keyword.get(opts, :allow_future?, false)
    fallback = Keyword.get(opts, :fallback, "—")

    case to_date(value) do
      nil ->
        fallback

      %Date{} = d ->
        cond do
          Date.compare(d, @epoch_floor_date) == :lt ->
            fallback

          not allow_future? and Date.compare(d, Date.utc_today()) == :gt ->
            "Scheduled " <> Calendar.strftime(d, fmt)

          true ->
            Calendar.strftime(d, fmt)
        end
    end
  end

  @doc """
  Formats a `DateTime` with time, guarding epoch sentinels (`< 2020-01-01`)
  and marking future timestamps cleanly unless `allow_future?: true`.
  """
  @spec format_datetime(DateTime.t() | NaiveDateTime.t() | nil, keyword()) :: String.t()
  def format_datetime(value, opts \\ []) do
    fmt = Keyword.get(opts, :format, "%-d %b %Y, %H:%M UTC")
    allow_future? = Keyword.get(opts, :allow_future?, false)
    fallback = Keyword.get(opts, :fallback, "—")

    case to_datetime(value) do
      nil ->
        fallback

      %DateTime{} = dt ->
        dt = DateTime.truncate(dt, :second)

        cond do
          DateTime.compare(dt, @epoch_floor_dt) == :lt ->
            fallback

          not allow_future? and DateTime.compare(dt, DateTime.utc_now()) == :gt ->
            "Scheduled " <> Calendar.strftime(dt, fmt)

          true ->
            Calendar.strftime(dt, fmt)
        end
    end
  end

  @doc """
  Formats an ISO 8601 timestamp string (e.g. `ev[\"at\"]`), returning `nil` for
  invalid or epoch sentinel timestamps (`< 2020-01-01`).
  """
  @spec format_iso_at(String.t() | DateTime.t() | nil, keyword()) :: String.t() | nil
  def format_iso_at(value, opts \\ [])

  def format_iso_at(%DateTime{} = dt, opts) do
    if valid_timestamp?(dt), do: format_datetime(dt, opts), else: nil
  end

  def format_iso_at(iso, opts) when is_binary(iso) do
    case parse_iso(iso) do
      {:ok, dt} ->
        if valid_timestamp?(dt), do: format_datetime(dt, opts), else: nil

      :error ->
        nil
    end
  end

  def format_iso_at(_, _opts), do: nil

  @doc "Slices a list into a clamped 1-indexed page with range metadata."
  @spec paginate(list(), integer() | String.t() | nil, pos_integer()) :: %{
          items: list(),
          page: pos_integer(),
          page_size: pos_integer(),
          total: non_neg_integer(),
          total_pages: pos_integer(),
          start_index: non_neg_integer(),
          end_index: non_neg_integer(),
          paginated?: boolean()
        }
  def paginate(list, page, page_size) when is_list(list) and is_integer(page_size) and page_size > 0 do
    total = length(list)
    total_pages = max(1, ceil(total / page_size))
    current = page |> parse_page() |> max(1) |> min(total_pages)
    offset = (current - 1) * page_size
    items = list |> Enum.drop(offset) |> Enum.take(page_size)
    count = length(items)

    %{
      items: items,
      page: current,
      page_size: page_size,
      total: total,
      total_pages: total_pages,
      start_index: if(count == 0, do: 0, else: offset + 1),
      end_index: offset + count,
      paginated?: total > page_size
    }
  end

  @doc "Parses a page parameter from LiveView events or query strings."
  @spec parse_page(term()) :: pos_integer()
  def parse_page(n) when is_integer(n) and n >= 1, do: n

  def parse_page(bin) when is_binary(bin) do
    case Integer.parse(String.trim(bin)) do
      {n, ""} when n >= 1 -> n
      _ -> 1
    end
  end

  def parse_page(_), do: 1

  # -- Internals ------------------------------------------------------------

  defp format_numeric_string("-" <> rest), do: "-" <> format_positive_numeric_string(rest)
  defp format_numeric_string(str), do: format_positive_numeric_string(str)

  defp format_positive_numeric_string(str) do
    case String.split(str, ".", parts: 2) do
      [whole] -> RegentFormat.add_delimiters(whole)
      [whole, frac] -> RegentFormat.add_delimiters(whole) <> "." <> frac
    end
  end

  defp trim_trailing_zeros(bin) do
    if String.contains?(bin, ".") do
      bin |> String.trim_trailing("0") |> String.trim_trailing(".")
    else
      bin
    end
  end

  defp to_date(%Date{} = d), do: d
  defp to_date(%DateTime{} = dt), do: DateTime.to_date(dt)
  defp to_date(%NaiveDateTime{} = ndt), do: NaiveDateTime.to_date(ndt)
  defp to_date(_), do: nil

  defp to_datetime(%DateTime{} = dt), do: dt
  defp to_datetime(%NaiveDateTime{} = ndt), do: DateTime.from_naive!(ndt, "Etc/UTC")
  defp to_datetime(_), do: nil

  defp parse_iso(iso) do
    trimmed = String.trim(iso)

    case DateTime.from_iso8601(trimmed) do
      {:ok, dt, _offset} ->
        {:ok, dt}

      _ ->
        case NaiveDateTime.from_iso8601(trimmed) do
          {:ok, ndt} -> {:ok, DateTime.from_naive!(ndt, "Etc/UTC")}
          _ -> :error
        end
    end
  end
end
