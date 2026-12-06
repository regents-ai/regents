defmodule Regents.Autolaunch.MarketIntelligence do
  @moduledoc """
  Read-only market observations for the public feeds. Both formats share one
  short-lived snapshot. Cachex coalesces concurrent misses and finishes the read
  even if a feed request has already returned its directory entries.
  """

  alias Regents.Autolaunch.{CoveredCalls, Earn, HomeMarket}
  alias Regents.Autolaunch.Trade.Spreads

  @cache :autolaunch_market_intelligence
  @ttl_ms :timer.minutes(5)
  @tasks Regents.Autolaunch.TaskSupervisor
  @empty %{observed_at: nil, spreads: [], earn_leaders: [], auctions: [], covered_calls: []}

  @doc """
  Returns a cached snapshot, or an empty one while a cold cache warms.
  Pass `live?: false` for a strictly cache-only read. A serving caller may
  supply its existing public feed cache when the dedicated cache is absent.
  """
  def snapshot(opts \\ []) do
    cache = if Regents.Runtime.process_started?(@cache), do: @cache, else: opts[:fallback_cache]
    key = if cache == @cache, do: :snapshot, else: @cache

    with true <- is_atom(cache) and not is_nil(cache),
         pid when is_pid(pid) <- Regents.Runtime.whereis(cache) do
      case Cachex.get(cache, key) do
        {:ok, snapshot} when is_map(snapshot) -> snapshot
        {:ok, nil} -> cold_snapshot(cache, key, Keyword.get(opts, :live?, true))
        _unavailable -> @empty
      end
    else
      _unavailable -> @empty
    end
  catch
    :exit, _restarting -> @empty
  end

  defp cold_snapshot(cache, key, true) do
    if Regents.Runtime.process_started?(@tasks) &&
         not Regents.Runtime.process_started?(__MODULE__.Refresher) do
      task = Task.Supervisor.async_nolink(@tasks, fn -> Cachex.fetch(cache, key, &refresh/0) end)

      case Task.yield(task, 150) || Task.shutdown(task, :brutal_kill) do
        {:ok, {status, snapshot}} when status in [:ok, :commit] -> snapshot
        _unavailable -> @empty
      end
    else
      @empty
    end
  end

  defp cold_snapshot(_cache, _key, false), do: @empty

  @doc "Stores a completed background reading long enough to cover the next refresh."
  def put_snapshot(snapshot, ttl_ms \\ @ttl_ms) do
    Cachex.put(@cache, :snapshot, snapshot, expire: ttl_ms)
  end

  defp refresh, do: {:commit, read_snapshot(), expire: 30_000}

  @doc "Reads the public markets concurrently, retaining recent observations for failed sources."
  def read_snapshot do
    previous = snapshot(live?: false)

    sources = [
      spreads: &read_spreads/0,
      earn_leaders: &read_earn/0,
      auctions: &read_auctions/0,
      covered_calls: &read_calls/0
    ]

    # Six individual quote requests can run at once, each with a 25-second timeout.
    @tasks
    |> Task.Supervisor.async_stream_nolink(sources, fn {_key, read} -> read.() end,
      timeout: 165_000,
      on_timeout: :kill_task
    )
    |> Enum.zip(sources)
    |> Map.new(fn {result, {key, _read}} ->
      {key, readings(result, Map.get(previous, key, []))}
    end)
    |> Map.put(:observed_at, DateTime.utc_now(:second))
  end

  defp readings({:ok, rows}, _previous) when is_list(rows), do: rows

  defp readings({:ok, {:partial, rows, key, failed}}, previous) do
    rows ++ Enum.filter(previous, &(&1[key] in failed and recent?(&1)))
  end

  defp readings(_unavailable, previous), do: Enum.filter(previous, &recent?/1)

  defp recent?(row) do
    if at = datetime(row[:observed_at]) do
      DateTime.diff(DateTime.utc_now(), at, :millisecond) < @ttl_ms
    end
  end

  defp read_spreads do
    with {:ok, %{spreads: rows, errors: errors}} <- Spreads.scan(%{}) do
      {:partial, Enum.map(rows, &date_spread/1), :ticker, Enum.map(errors, & &1.ticker)}
    end
  end

  defp date_spread(row) do
    timestamp = min(row.base_block.timestamp, row.robinhood_block.timestamp)
    Map.put(row, :observed_at, DateTime.from_unix!(timestamp))
  end

  defp read_earn do
    with true <- Earn.Catalog.enabled?(),
         {:ok, %{products: products}} <- Earn.earn_products(actor: nil) do
      rows = for %{status: :open} = product <- products, do: earn_row(product)
      # The Earn answer omits failed products but includes successfully read closed ones.
      missing =
        Enum.map(Earn.Catalog.available_products(), & &1.id) -- Enum.map(products, & &1.id)

      {:partial, rows, :id, missing}
    else
      false -> []
      _unavailable -> :unavailable
    end
  end

  defp earn_row(product) do
    row =
      product
      |> Map.take([:id, :protocol, :asset, :rate_now, :kind])
      |> Map.merge(%{chain: product.chain_name, observed_at: product.block.read_at})

    case yield_rate(row) do
      {:apy_percent, percent, _label} ->
        Map.merge(row, %{apy_percent: percent, apy_basis: "daily_compounding"})

      {:annual_rate_percent, percent, _label} ->
        Map.put(row, :annual_rate_percent, percent)

      nil ->
        row
    end
  end

  defp read_auctions do
    with true <- Regents.Runtime.repo_started?(),
         {:ok, rows} <- HomeMarket.auctions(%{state: "active", sort: "ending"}, 20) do
      now = DateTime.utc_now(:second)

      Enum.map(
        rows,
        &(Map.take(&1, [:id, :title, :state, :updated_at]) |> Map.put(:observed_at, now))
      )
    else
      _unavailable -> :unavailable
    end
  end

  defp read_calls do
    with {:ok, %{markets: [market | _]}} <- CoveredCalls.Deployment.current(),
         {:ok, book} <- CoveredCalls.covered_call_book(market.symbol, actor: nil) do
      Enum.map(book.listings, &Map.merge(&1, %{symbol: market.symbol, observed_at: book.read_at}))
    else
      {:error, :covered_calls_off} -> []
      _unavailable -> :unavailable
    end
  end

  @doc "Formats a UTC instant for RSS, or returns nil for an invalid or absent date."
  def rfc2822(value) do
    if date = datetime(value), do: Calendar.strftime(date, "%a, %d %b %Y %H:%M:%S +0000")
  end

  defp datetime(%DateTime{} = date), do: DateTime.shift_zone!(date, "Etc/UTC")

  defp datetime(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, date, _offset} -> date
      _invalid -> nil
    end
  end

  defp datetime(_value), do: nil

  @doc "Builds ranked JSON Feed entries from a snapshot, without performing I/O."
  def feed_items(origin, snapshot)
      when is_binary(origin) and is_map(snapshot) and not is_struct(snapshot) do
    spreads = for row <- rows(snapshot, :spreads), item = spread(origin, row), do: item
    yields = for row <- rows(snapshot, :earn_leaders), item = yield_item(origin, row), do: item

    spreads = Enum.sort_by(spreads, &{-abs(&1._autolaunch.spread_bps), &1._autolaunch.ticker})

    yields =
      yields
      |> Enum.sort_by(& &1.id)
      |> Enum.sort_by(
        &Decimal.new(&1._autolaunch[:apy_percent] || &1._autolaunch.annual_rate_percent),
        {:desc, Decimal}
      )
      |> Enum.sort_by(&Map.has_key?(&1._autolaunch, :annual_rate_percent), :asc)

    auctions = for row <- rows(snapshot, :auctions), item = auction(origin, row), do: item
    calls = for row <- rows(snapshot, :covered_calls), item = call(origin, row), do: item

    (spreads ++ yields ++ auctions ++ calls)
    |> Enum.uniq_by(& &1.id)
    |> Enum.map(&published(&1, snapshot[:observed_at]))
  end

  def feed_items(_origin, _snapshot), do: []

  defp rows(snapshot, key) do
    case Map.get(snapshot, key) do
      list when is_list(list) -> Enum.filter(list, &(is_map(&1) and not is_struct(&1)))
      _other -> []
    end
  end

  defp spread(
         origin,
         %{
           ticker: ticker,
           spread_bps: bps,
           cheaper_chain: cheaper,
           base_price_usd: base,
           robinhood_price_usd: rh
         } = row
       )
       when is_integer(bps) do
    with true <- text?(ticker),
         base when is_binary(base) <- positive_price(base),
         rh when is_binary(rh) <- positive_price(rh),
         {chain, direction, buy} <- direction(cheaper, ticker) do
      url = origin <> "/autolaunch/trade?" <> URI.encode_query(chain: chain, buy: buy)
      title = "#{ticker} Base ↔ Robinhood spread: #{bps} bps (#{direction})"

      details = %{
        ticker: ticker,
        spread_bps: bps,
        cheaper_chain: cheaper,
        base_price_usd: base,
        robinhood_price_usd: rh
      }

      entry(
        url,
        "spread-" <> ticker,
        title,
        "Base: $#{base}. Robinhood: $#{rh}. Equal-notional buy quotes.",
        ["Spread", "Stocks"],
        details,
        row[:observed_at]
      )
    else
      _invalid -> nil
    end
  end

  defp spread(_origin, _row), do: nil

  defp direction("base", ticker), do: {"base", "cheaper on Base", ticker <> "c"}
  defp direction("robinhood", ticker), do: {"robinhood", "cheaper on Robinhood", ticker}
  defp direction("parity", ticker), do: {"base", "equal prices", ticker <> "c"}
  defp direction(_, _), do: nil

  defp yield_item(origin, %{id: id, protocol: protocol, asset: asset, chain: chain} = row) do
    with true <- Enum.all?([id, protocol, asset, chain], &text?/1),
         {field, percent, label} <- yield_rate(row) do
      title = "#{protocol} #{asset} on #{chain}: #{percent}% #{label}"
      details = Map.put(Map.take(row, [:id, :protocol, :asset, :chain]), field, percent)

      entry(
        origin <> "/autolaunch/earn",
        "yield-" <> id,
        title,
        title,
        ["Yield", "Earn"],
        details,
        row[:observed_at]
      )
    else
      _invalid -> nil
    end
  end

  defp yield_item(_origin, _row), do: nil

  defp yield_rate(%{apy_percent: percent} = row) do
    if value = number_text(percent) do
      label =
        if row[:apy_basis] == "daily_compounding",
          do: "estimated APY (daily compounding)",
          else: "APY"

      {:apy_percent, value, label}
    end
  end

  # Aave and Compound quote a nominal annual rate in ray units. The estimate
  # assumes the rate holds and compounds daily, rounded down to a basis point.
  defp yield_rate(%{kind: kind, rate_now: %{ray: ray}})
       when kind in ["aave_v3", "compound_v3"] and is_binary(ray) and byte_size(ray) <= 78 do
    case Integer.parse(ray) do
      {rate, ""} when rate >= 0 ->
        basis = 365 * 10 ** 27
        bps = div(10_000 * Integer.pow(basis + rate, 365), Integer.pow(basis, 365)) - 10_000
        percent = Decimal.new(1, bps, -2) |> Decimal.to_string(:normal)
        {:apy_percent, percent, "estimated APY (daily compounding)"}

      _invalid ->
        nil
    end
  end

  # ERC-4626 combines historical share growth and provider rates. Its public
  # answer has no compounding convention, so preserve the reported measure.
  defp yield_rate(%{rate_now: %{yearly_percent: percent}}) do
    if value = number_text(percent), do: {:annual_rate_percent, value, "reported annual rate"}
  end

  defp yield_rate(_row), do: nil

  defp auction(origin, %{id: id, title: title} = row) do
    if text?(id) and text?(title) and row[:state] in [nil, :active, "active"] do
      url = origin <> "/api/v1/autolaunch/auctions/" <> segment(id)

      entry(
        url,
        "active-auction",
        title,
        "Active auction. Read its current terms and ending time.",
        ["Auction"],
        %{auction_id: id},
        row[:updated_at] || row[:observed_at]
      )
    end
  end

  defp auction(_origin, _row), do: nil

  defp call(origin, %{id: id, symbol: symbol} = row) when is_integer(id) or is_binary(id) do
    if text?(symbol) and text?(to_string(id)) do
      url = origin <> "/api/v1/autolaunch/covered-calls/" <> segment(symbol)
      title = "#{symbol} covered call · listing #{id}"

      entry(
        url,
        "listing-#{id}",
        title,
        "Read the current premium, strike and expiry for listing #{id}.",
        ["Covered Call"],
        %{listing_id: id, symbol: symbol},
        row[:observed_at]
      )
    end
  end

  defp call(_origin, _row), do: nil

  defp entry(url, key, title, content, tags, details, date) do
    %{
      id: url <> "#" <> segment(key),
      url: url,
      title: title,
      content_text: content,
      tags: tags,
      _autolaunch: details,
      date_published: date
    }
  end

  defp published(item, observed_at) do
    case datetime(item.date_published) || datetime(observed_at) do
      nil ->
        Map.delete(item, :date_published)

      date ->
        published_at = DateTime.to_iso8601(date)
        %{item | date_published: published_at, id: item.id <> "/" <> published_at}
    end
  end

  defp segment(text), do: URI.encode(text, &URI.char_unreserved?/1)
  defp text?(text) when is_binary(text), do: String.valid?(text) and String.trim(text) != ""
  defp text?(_), do: false

  defp positive_price(value) do
    with text when is_binary(text) <- number_text(value),
         true <- Decimal.gt?(Decimal.new(text), 0) do
      text
    else
      _invalid -> nil
    end
  end

  defp number_text(n) when is_integer(n) or is_float(n), do: number_text(to_string(n))

  defp number_text(n) when is_binary(n) and byte_size(n) <= 128 do
    if Regex.match?(~r/\A-?[0-9]+(?:\.[0-9]+)?\z/, n), do: n
  end

  defp number_text(_), do: nil
end
