defmodule Regents.Autolaunch.MarketIntelligence do
  @moduledoc false
  alias Regents.Autolaunch.{CoveredCalls, Earn, HomeMarket}
  alias Regents.Autolaunch.Trade.Spreads

  @cache :autolaunch_market_intelligence
  @ttl_ms :timer.minutes(5)
  @tasks Regents.Autolaunch.TaskSupervisor
  @empty %{observed_at: nil, spreads: [], earn_leaders: [], auctions: [], covered_calls: []}

  def snapshot(opts \\ []) do
    cache = if Regents.Runtime.process_started?(@cache), do: @cache, else: opts[:fallback_cache]
    key = if cache == @cache, do: :snapshot, else: @cache

    with true <- is_atom(cache) and not is_nil(cache),
         pid when is_pid(pid) <- Regents.Runtime.whereis(cache) do
      cached_or_cold(cache, key, Keyword.get(opts, :live?, true))
    else
      _ -> @empty
    end
  catch
    :exit, _ -> @empty
  end

  def put_snapshot(snapshot, ttl_ms \\ @ttl_ms),
    do: Cachex.put(@cache, :snapshot, snapshot, expire: ttl_ms)

  def read_snapshot do
    prev = snapshot(live?: false)

    sources = [
      spreads: &read_spreads/0,
      earn_leaders: &read_earn/0,
      auctions: &read_auctions/0,
      covered_calls: &read_calls/0
    ]

    @tasks
    |> Task.Supervisor.async_stream_nolink(sources, fn {_, read} -> read.() end,
      timeout: 165_000,
      on_timeout: :kill_task
    )
    |> Enum.zip(sources)
    |> Map.new(fn {res, {k, _}} -> {k, readings(res, Map.get(prev, k, []))} end)
    |> Map.put(:observed_at, DateTime.utc_now(:second))
  end

  def rfc2822(value) do
    if dt = datetime(value), do: Calendar.strftime(dt, "%a, %d %b %Y %H:%M:%S +0000")
  end

  def feed_items(origin, snapshot)
      when is_binary(origin) and is_map(snapshot) and not is_struct(snapshot) do
    spreads =
      for(r <- rows(snapshot, :spreads), i = spread(origin, r), do: i)
      |> Enum.sort_by(&{-abs(&1._autolaunch.spread_bps), &1._autolaunch.ticker})

    yields =
      for(r <- rows(snapshot, :earn_leaders), i = yield_item(origin, r), do: i)
      |> Enum.sort_by(& &1.id)
      |> Enum.sort_by(
        &Decimal.new(&1._autolaunch[:apy_percent] || &1._autolaunch.annual_rate_percent),
        {:desc, Decimal}
      )
      |> Enum.sort_by(&Map.has_key?(&1._autolaunch, :annual_rate_percent), :asc)

    auctions = for r <- rows(snapshot, :auctions), i = auction(origin, r), do: i
    calls = for r <- rows(snapshot, :covered_calls), i = call(origin, r), do: i

    (spreads ++ yields ++ auctions ++ calls)
    |> Enum.uniq_by(& &1.id)
    |> Enum.map(&published(&1, snapshot[:observed_at]))
  end

  def feed_items(_, _), do: []

  defp cached_or_cold(cache, key, live?) do
    case Cachex.get(cache, key) do
      {:ok, s} when is_map(s) -> s
      {:ok, nil} -> cold_snapshot(cache, key, live?)
      _ -> @empty
    end
  end

  defp cold_snapshot(cache, key, true) do
    if Regents.Runtime.process_started?(@tasks) and
         not Regents.Runtime.process_started?(__MODULE__.Refresher),
       do: fetch_snapshot_async(cache, key),
       else: @empty
  end

  defp cold_snapshot(_, _, false), do: @empty

  defp fetch_snapshot_async(cache, key) do
    task =
      Task.Supervisor.async_nolink(@tasks, fn ->
        Cachex.fetch(cache, key, fn -> {:commit, read_snapshot(), expire: 30_000} end)
      end)

    case Task.yield(task, 150) || Task.shutdown(task, :brutal_kill) do
      {:ok, {st, snap}} when st in [:ok, :commit] -> snap
      _ -> @empty
    end
  end

  defp readings({:ok, rows}, _) when is_list(rows), do: rows

  defp readings({:ok, {:partial, rows, key, failed}}, prev),
    do: rows ++ Enum.filter(prev, &(&1[key] in failed and recent?(&1)))

  defp readings(_, prev), do: Enum.filter(prev, &recent?/1)

  defp recent?(row) do
    if at = datetime(row[:observed_at]),
      do: DateTime.diff(DateTime.utc_now(), at, :millisecond) < @ttl_ms
  end

  defp read_spreads do
    with {:ok, %{spreads: rows, errors: errs}} <- Spreads.scan(%{}) do
      dated =
        Enum.map(
          rows,
          &Map.put(
            &1,
            :observed_at,
            DateTime.from_unix!(min(&1.base_block.timestamp, &1.robinhood_block.timestamp))
          )
        )

      {:partial, dated, :ticker, Enum.map(errs, & &1.ticker)}
    end
  end

  defp read_earn do
    with true <- Earn.Catalog.enabled?(),
         {:ok, %{products: products}} <- Earn.earn_products(actor: nil) do
      rows = for %{status: :open} = p <- products, do: earn_row(p)

      missing =
        Enum.map(Earn.Catalog.available_products(), & &1.id) -- Enum.map(products, & &1.id)

      {:partial, rows, :id, missing}
    else
      false -> []
      _ -> :unavailable
    end
  end

  defp earn_row(p) do
    row =
      p
      |> Map.take([:id, :protocol, :asset, :rate_now, :kind, :capacity])
      |> Map.merge(%{chain: p.chain_name, observed_at: p.block.read_at})

    case yield_rate(row) do
      {:apy_percent, pct, _} ->
        Map.merge(row, %{apy_percent: pct, apy_basis: "daily_compounding"})

      {:annual_rate_percent, pct, _} ->
        Map.put(row, :annual_rate_percent, pct)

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
      _ -> :unavailable
    end
  end

  defp read_calls do
    case CoveredCalls.Deployment.current() do
      {:ok, %{markets: markets}} ->
        {groups, failed} = Enum.reduce(markets, {[], []}, &read_market_call/2)
        rows = groups |> Enum.reverse() |> List.flatten()
        {:partial, rows, :symbol, Enum.reverse(failed)}

      {:error, :covered_calls_off} ->
        []

      _unavailable ->
        :unavailable
    end
  end

  defp read_market_call(market, {acc_groups, acc_failed}) do
    case CoveredCalls.covered_call_book(market.symbol, actor: nil) do
      {:ok, book} ->
        listings =
          Enum.map(
            book.listings,
            &Map.merge(&1, %{symbol: market.symbol, observed_at: book.read_at})
          )

        {[listings | acc_groups], acc_failed}

      _unavailable ->
        {acc_groups, [market.symbol | acc_failed]}
    end
  end

  defp datetime(%DateTime{} = dt), do: DateTime.shift_zone!(dt, "Etc/UTC")

  defp datetime(v) when is_binary(v) do
    case DateTime.from_iso8601(v) do
      {:ok, dt, _} -> dt
      _ -> nil
    end
  end

  defp datetime(_), do: nil

  defp rows(snap, k) do
    case Map.get(snap, k) do
      list when is_list(list) -> Enum.filter(list, &(is_map(&1) and not is_struct(&1)))
      _ -> []
    end
  end

  defp spread(
         origin,
         %{
           ticker: t,
           spread_bps: bps,
           cheaper_chain: ch,
           base_price_usd: b,
           robinhood_price_usd: rh
         } = r
       )
       when is_integer(bps) do
    with true <- text?(t),
         b when is_binary(b) <- positive_price(b),
         rh when is_binary(rh) <- positive_price(rh),
         {chain, dir, buy} <- direction(ch, t) do
      entry(
        origin <> "/autolaunch/trade?" <> URI.encode_query(chain: chain, buy: buy),
        "spread-" <> t,
        "#{t} Base ↔ Robinhood spread: #{bps} bps (#{dir})",
        "Base: $#{b}. Robinhood: $#{rh}. Equal-notional buy quotes.",
        ["Spread", "Stocks"],
        %{
          ticker: t,
          spread_bps: bps,
          cheaper_chain: ch,
          base_price_usd: b,
          robinhood_price_usd: rh
        },
        r[:observed_at]
      )
    else
      _ -> nil
    end
  end

  defp spread(_, _), do: nil
  defp direction("base", t), do: {"base", "cheaper on Base", t <> "c"}
  defp direction("robinhood", t), do: {"robinhood", "cheaper on Robinhood", t}
  defp direction("parity", t), do: {"base", "equal prices", t <> "c"}
  defp direction(_, _), do: nil

  defp yield_item(origin, %{id: id, protocol: p, asset: a, chain: c} = r) do
    with true <- Enum.all?([id, p, a, c], &text?/1),
         {field, pct, label} <- yield_rate(r) do
      title = "#{p} #{a} on #{c}: #{pct}% #{label}"
      details = Map.put(Map.take(r, [:id, :protocol, :asset, :chain]), field, pct)

      entry(
        origin <> "/autolaunch/earn",
        "yield-" <> id,
        title,
        title,
        ["Yield", "Earn"],
        details,
        r[:observed_at]
      )
    else
      _ -> nil
    end
  end

  defp yield_item(_, _), do: nil

  defp yield_rate(%{apy_percent: pct} = r) do
    if v = number_text(pct),
      do:
        {:apy_percent, v,
         if(r[:apy_basis] == "daily_compounding",
           do: "estimated APY (daily compounding)",
           else: "APY"
         )}
  end

  defp yield_rate(%{kind: k, rate_now: %{ray: ray}})
       when k in ["aave_v3", "compound_v3"] and is_binary(ray) and byte_size(ray) <= 78 do
    case Integer.parse(ray) do
      {rate, ""} when rate >= 0 ->
        basis = 365 * 10 ** 27
        bps = div(10_000 * Integer.pow(basis + rate, 365), Integer.pow(basis, 365)) - 10_000

        {:apy_percent, Decimal.new(1, bps, -2) |> Decimal.to_string(:normal),
         "estimated APY (daily compounding)"}

      _ ->
        nil
    end
  end

  defp yield_rate(%{rate_now: %{yearly_percent: pct}}) do
    if v = number_text(pct), do: {:annual_rate_percent, v, "reported annual rate"}
  end

  defp yield_rate(_), do: nil

  defp auction(origin, %{id: id, title: title} = r) do
    if text?(id) and text?(title) and r[:state] in [nil, :active, "active"] do
      entry(
        origin <> "/api/v1/autolaunch/auctions/" <> seg(id),
        "active-auction",
        title,
        "Active auction. Read its current terms and ending time.",
        ["Auction"],
        %{auction_id: id},
        r[:updated_at] || r[:observed_at]
      )
    end
  end

  defp auction(_, _), do: nil

  defp call(origin, %{id: id, symbol: sym} = r) when is_integer(id) or is_binary(id) do
    if text?(sym) and text?(to_string(id)) do
      entry(
        origin <> "/api/v1/autolaunch/covered-calls/" <> seg(sym),
        "listing-#{id}",
        "#{sym} covered call · listing #{id}",
        "Read the current premium, strike and expiry for listing #{id}.",
        ["Covered Call"],
        %{listing_id: id, symbol: sym},
        r[:observed_at]
      )
    end
  end

  defp call(_, _), do: nil

  defp entry(url, key, title, content, tags, details, date) do
    %{
      id: url <> "#" <> seg(key),
      url: url,
      title: title,
      content_text: content,
      tags: tags,
      _autolaunch: details,
      date_published: date
    }
  end

  defp published(item, obs) do
    case datetime(item.date_published) || datetime(obs) do
      nil ->
        Map.delete(item, :date_published)

      dt ->
        iso = DateTime.to_iso8601(dt)
        %{item | date_published: iso, id: item.id <> "/" <> iso}
    end
  end

  defp seg(t), do: URI.encode(t, &URI.char_unreserved?/1)
  defp text?(t) when is_binary(t), do: String.valid?(t) and String.trim(t) != ""
  defp text?(_), do: false

  defp positive_price(v) do
    with t when is_binary(t) <- number_text(v),
         true <- Decimal.gt?(Decimal.new(t), 0),
         do: t,
         else: (_ -> nil)
  end

  defp number_text(n) when is_integer(n) or is_float(n), do: number_text(to_string(n))

  defp number_text(n) when is_binary(n) and byte_size(n) <= 128,
    do: if(Regex.match?(~r/\A-?[0-9]+(?:\.[0-9]+)?\z/, n), do: n)

  defp number_text(_), do: nil
end
