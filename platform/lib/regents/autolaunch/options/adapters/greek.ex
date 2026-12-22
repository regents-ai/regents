defmodule Regents.Autolaunch.Options.Adapters.Greek do
  @moduledoc false

  alias Regents.Autolaunch.Chain.DeploymentLoader
  alias Regents.Autolaunch.Options.Adapters.GreekHoldings
  alias Regents.BoundedTask

  @live_snapshot_ttl_ms :timer.seconds(15)
  @holdings_fresh_ttl_ms :timer.minutes(5)
  @holdings_stale_ttl_ms :timer.hours(24)
  alias Regents.Autolaunch.Options.{Config, Math}

  @default_limit 200
  @default_max_pages 20
  @default_multiplier "1000000000000000000"
  @req_opts [
    redirect: false,
    retry: false,
    receive_timeout: 5_000,
    connect_options: [timeout: 2_000]
  ]
  @forbidden_keys ~w(
    calldata private_key signature transaction_request steps spender authorization
  )

  def from_fixture(path) when is_binary(path) do
    path
    |> Path.expand()
    |> DeploymentLoader.read_json()
    |> DeploymentLoader.unwrap!("Autolaunch options fixture is invalid")
    |> from_fixture()
  end

  def from_fixture(data) when is_map(data) do
    raw = Config.stringify_keys(data)
    version = raw["marketVersion"] || %{}
    chain_id = to_int(version["chainId"]) || Config.base_chain_id()
    factory = Config.downcase_address(version["factory"])
    quote_asset = Config.downcase_address(version["usdc"]) || Config.usdc_address()
    source_time = raw["observedAtUtc"] || get_in(raw, ["native", "read_at"])

    ctx = %{
      chain_id: chain_id,
      factory: factory,
      quote_asset: quote_asset,
      source_time: source_time
    }

    series =
      raw
      |> Map.get("marketRows", [])
      |> Enum.map(&normalize_fixture_row(&1, ctx))
      |> flag_symbol_collisions()

    %{
      market_version: normalize_market_version(version),
      series: series,
      retired_series: [],
      quotable_assets: normalize_fixture_quotable(raw, chain_id),
      observed: raw["observed"] || %{},
      retired_factories: normalize_addr_list(version["retiredFactories"]),
      incomplete: false,
      source_time: source_time
    }
  end

  def fetch_instruments(opts \\ []) do
    base_url = opts |> Keyword.get(:base_url, Config.base_url()) |> String.trim_trailing("/")
    limit = Keyword.get(opts, :limit, @default_limit)
    max_pages = Keyword.get(opts, :max_pages, @default_max_pages)
    active = opts |> Keyword.get(:active_factories, Config.active_factories()) |> addr_set()
    retired = opts |> Keyword.get(:retired_factories, Config.retired_factories()) |> addr_set()
    state = %{base_url: base_url, limit: limit, max_pages: max_pages, opts: opts}

    case paginate_instruments(state, nil, 1, MapSet.new(), [], nil) do
      {:ok, raw_rows, pages, incomplete?, reason, source_time} ->
        all_rows =
          raw_rows
          |> Enum.map(&normalize_live_instrument(&1, active, retired, source_time))
          |> Enum.reject(&is_nil/1)
          |> Enum.uniq_by(&{&1.chain_id, &1.instrument})
          |> flag_symbol_collisions()

        retired_rows = Enum.filter(all_rows, & &1.retired)

        {:ok,
         %{
           series: all_rows,
           retired_series: retired_rows,
           pages: pages,
           incomplete: incomplete?,
           reason: reason,
           source_time: source_time
         }}

      {:error, reason} ->
        {:error, reason}
    end
  end

  def fetch_maker_options(opts \\ []) do
    url = "#{resolve_base_url(opts)}/greek/v1/base/options"

    case request(:get, url, nil, opts) do
      {:ok, body} ->
        raw = Config.stringify_keys(body)
        rows = extract_list(raw, ["options", "items", "data", "rows"])
        {:ok, %{rows: rows, source_time: extract_timestamp(raw)}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  def merge_maker_indications(series, maker_rows, opts \\ [])
      when is_list(series) and is_list(maker_rows) do
    now_s = Keyword.get(opts, :now_s, System.system_time(:second))
    max_age_s = Keyword.get(opts, :max_age_s, Config.indicative_max_age_s())
    fallback_ts = Keyword.get(opts, :source_time)
    index = index_maker_rows(maker_rows)
    merge_ctx = %{now_s: now_s, max_age_s: max_age_s, fallback_ts: fallback_ts}

    Enum.map(
      series,
      &apply_maker_row(&1, Map.get(index, {&1.chain_id, &1.instrument}), merge_ctx)
    )
  end

  def fetch_assets(opts \\ []) do
    url = "#{resolve_base_url(opts)}/greek/v1/base/assets"

    case request(:get, url, nil, opts) do
      {:ok, body} ->
        raw = Config.stringify_keys(body)
        items = extract_list(raw, ["assets", "items", "data", "stocks"])
        assets = items |> Enum.map(&normalize_asset(&1, "greek_api")) |> Enum.reject(&is_nil/1)
        quotable = Enum.filter(assets, & &1.quotable)
        {:ok, %{assets: assets, quotable_assets: quotable, source_time: extract_timestamp(raw)}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  def fetch_chains(opts \\ []) do
    url = "#{resolve_base_url(opts)}/greek/v1/chains"

    case request(:get, url, nil, opts) do
      {:ok, body} ->
        raw = Config.stringify_keys(body)
        items = extract_list(raw, ["chains", "items", "data"])
        chains = Enum.map(items, &normalize_chain/1)

        {:ok, %{chains: chains, atomic_roll_enabled: false, source_time: extract_timestamp(raw)}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  def preview_market(params, opts \\ []) when is_map(params) do
    url = "#{resolve_base_url(opts)}/greek/v1/base/markets/preview"

    case request(:post, url, Config.stringify_keys(params), opts) do
      {:ok, %{"indicative" => true} = body} ->
        cleaned = body |> Config.stringify_keys() |> strip_forbidden()

        {:ok,
         Map.merge(cleaned, %{
           "venue" => "greek",
           "price_kind" => "indicative",
           "executable" => false,
           "atomic_roll_enabled" => false
         })}

      {:ok, _other} ->
        {:error, :source_unavailable}

      {:error, reason} ->
        {:error, reason}
    end
  end

  # An indication has no wallet, order or deployed series. Only attach a price
  # when the maker echoed the requested terms.
  def indicate_call(preview, opts) do
    params = %{
      "collateral" => preview.underlying,
      "consideration" => Config.usdc_address(),
      "expirationDate" => preview.expiry_s,
      "strike" => preview.strike_raw,
      "isPut" => false,
      "isEuro" => true,
      "windowSeconds" => 3_600
    }

    chain = Config.base_chain_id()

    with {:ok,
          %{
            "chainId" => ^chain,
            "params" => echoed,
            "quotable" => true,
            "price" => %{"bid" => bid}
          } = response} <-
           preview_market(%{"chainId" => chain, "params" => params}, opts),
         true <- is_map(echoed) and same_call?(params, echoed),
         false <- match?(%{"reference" => %{"stale" => true}}, response),
         observed when is_integer(observed) <-
           response |> extract_timestamp() |> parse_timestamp_s(),
         true <-
           (System.system_time(:second) - observed) in 0..(Config.indicative_max_age_s() - 1),
         rate = stringify(bid),
         true <- positive_decimal?(rate),
         {:ok, gross} <-
           Math.call_indication_premium_raw(
             String.to_integer(preview.underlying_amount_raw),
             preview.underlying_decimals,
             rate
           ) do
      %{
        status: :available,
        gross_usdc_raw: Integer.to_string(gross),
        expiry_s: preview.expiry_s,
        exercise_deadline_s: preview.expiry_s + 3_600,
        observed_at_s: observed
      }
    else
      {:ok, %{"quotable" => true, "price" => %{"bid" => bid}}} when bid in [0, 0.0, "0", nil] ->
        %{status: :no_bid}

      _ ->
        %{status: :unavailable}
    end
  end

  defp same_call?(params, echoed) do
    Enum.all?(params, fn
      {k, v} when k in ["collateral", "consideration"] -> Config.downcase_address(echoed[k]) == v
      {k, v} -> echoed[k] == v
    end)
  end

  def fetch_wallet_positions(wallet, opts \\ [])

  def fetch_wallet_positions(wallet, opts) when is_binary(wallet) do
    case Config.normalize_address(wallet) do
      {:ok, normalized} -> do_fetch_wallet_positions(normalized, opts)
      :error -> {:error, :invalid_wallet}
    end
  end

  def fetch_wallet_positions(_wallet, _opts), do: {:error, :invalid_wallet}

  def load_snapshot(opts \\ []) do
    cond do
      is_map(Keyword.get(opts, :fixture_data)) ->
        {:ok, opts |> Keyword.fetch!(:fixture_data) |> from_fixture() |> snapshot_from_fixture()}

      Keyword.has_key?(opts, :fixture) ->
        load_fixture_snapshot(Keyword.get(opts, :fixture))

      Config.greek_enabled?() ->
        load_live_snapshot(opts)

      true ->
        {:disabled, disabled_snapshot()}
    end
  end

  def strip_forbidden(%_struct{} = value), do: value

  def strip_forbidden(map) when is_map(map) do
    for {key, val} <- map, to_string(key) not in @forbidden_keys, into: %{} do
      {key, strip_forbidden(val)}
    end
  end

  def strip_forbidden(list) when is_list(list), do: Enum.map(list, &strip_forbidden/1)
  def strip_forbidden(value), do: value

  # Only an injected provider replay supplies pre-reconciled wallet rows.
  # Live requests never send a signed-in person's address to the dealer.
  defp do_fetch_wallet_positions(wallet, opts) do
    if opts[:transport] && !opts[:rpc_url] do
      replay_wallet_positions(wallet, opts)
    else
      with {:ok, catalog} <- holdings_catalog(opts) do
        GreekHoldings.read(wallet, catalog, opts)
      end
    end
  end

  # Retain public discovery metadata only. Even during an outage, current
  # ownership must be read again at a canonical block.
  defp holdings_catalog(opts) do
    key = {resolve_base_url(opts), Config.active_factories(), Config.retired_factories()}

    if cache_enabled?(opts) do
      fresh_key = {:holdings_fresh, key}
      load = fn _ -> fetch_holdings_catalog_for_cache(key, opts) end

      case Cachex.fetch(GreekHoldings, fresh_key, load) do
        {status, {:ok, catalog}} when status in [:ok, :commit] ->
          {:ok, catalog}

        {:ignore, result} ->
          result

        {:error, _} ->
          fetch_holdings_catalog_uncached(key, opts, true)
      end
    else
      fetch_holdings_catalog_uncached(key, opts, false)
    end
  end

  defp fetch_holdings_catalog_for_cache(key, opts) do
    case fetch_instruments(Keyword.put(opts, :holdings, true)) do
      {:ok, %{incomplete: false, series: [_ | _]} = catalog} ->
        Cachex.put(GreekHoldings, key, catalog, expire: @holdings_stale_ttl_ms)
        {:commit, {:ok, catalog}, expire: @holdings_fresh_ttl_ms}

      other ->
        cached = Cachex.get(GreekHoldings, key)
        {:ignore, partial_catalog(other, cached)}
    end
  end

  defp fetch_holdings_catalog_uncached(key, opts, cache?) do
    case fetch_instruments(Keyword.put(opts, :holdings, true)) do
      {:ok, %{incomplete: false, series: [_ | _]} = catalog} ->
        if cache?, do: Cachex.put(GreekHoldings, key, catalog, expire: @holdings_stale_ttl_ms)
        {:ok, catalog}

      other ->
        cached = if cache?, do: Cachex.get(GreekHoldings, key)
        partial_catalog(other, cached)
    end
  end

  defp cache_enabled?(opts) do
    Process.whereis(GreekHoldings) != nil and
      (Keyword.get(opts, :use_cache, false) or !opts[:transport])
  end

  defp partial_catalog(result, {:ok, %{series: previous} = catalog}) do
    recent =
      case result do
        {:ok, data} -> data.series
        _ -> []
      end

    rows = Enum.uniq_by(recent ++ previous, & &1.instrument)
    {:ok, Map.merge(catalog, %{series: rows, incomplete: true, dealer_offline: recent == []})}
  end

  defp partial_catalog({:ok, %{series: []}}, _), do: {:error, :source_unavailable}
  defp partial_catalog(result, _), do: result

  defp replay_wallet_positions(wallet, opts) do
    url = "#{resolve_base_url(opts)}/greek/v1/base/wallets/#{wallet}/positions"
    active = opts |> Keyword.get(:active_factories, Config.active_factories()) |> addr_set()
    retired = opts |> Keyword.get(:retired_factories, Config.retired_factories()) |> addr_set()

    case request(:get, url, nil, opts) do
      {:ok, body} ->
        raw = Config.stringify_keys(body)
        items = extract_list(raw, ["positions", "items", "data"])
        source_time = extract_timestamp(raw)

        positions =
          items
          |> Enum.filter(&wallet_position?(&1, wallet))
          |> Enum.map(&normalize_position(&1, wallet, active, retired, source_time))
          |> Enum.reject(&is_nil/1)

        {positions, incomplete} = position_terms(positions, opts)
        partial = incomplete or (is_map(raw) and is_binary(raw["nextCursor"]))

        {:ok,
         %{
           positions: positions,
           source_time: source_time,
           dealer_offline: false,
           partial: partial,
           status: if(partial, do: "partial", else: "ok")
         }}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp wallet_position?(item, wallet) do
    is_map(item) and
      (is_nil(item["takerAddress"]) or Config.downcase_address(item["takerAddress"]) == wallet) and
      (is_nil(item["chainId"]) or to_int(item["chainId"]) == Config.base_chain_id())
  end

  # The wallet feed can identify a series by instrument alone. Its opening
  # amount does not establish who owns the long or the Receipt today.
  defp position_terms(positions, opts) do
    with true <- Enum.any?(positions, &is_nil(&1.exercise_deadline_s)),
         {:ok, catalog} <- fetch_instruments(opts) do
      terms = Map.new(catalog.series, &{{&1.chain_id, &1.instrument}, &1})
      enriched = Enum.map(positions, &with_series_terms(&1, terms[{&1.chain_id, &1.instrument}]))
      {enriched, catalog.incomplete or Enum.any?(enriched, &is_nil(&1.exercise_deadline_s))}
    else
      false -> {positions, false}
      {:error, _} -> {positions, true}
    end
  end

  defp with_series_terms(pos, nil), do: pos

  defp with_series_terms(pos, row) do
    fields = ~w(underlying_symbol underlying_decimals option_type expiry_s exercise_deadline_s
                strike_usdc_per_underlying underlying receipt factory)a

    pos
    |> Map.merge(Map.take(row, fields))
    |> Map.put(:paused, pos.paused or row.paused)
    |> Map.put(:retired, pos.retired or row.retired)
    |> Map.put(:settlement_only, pos.retired or row.retired)
  end

  defp load_fixture_snapshot(data) when is_map(data),
    do: {:ok, data |> from_fixture() |> snapshot_from_fixture()}

  defp load_fixture_snapshot(path) when is_binary(path) do
    case path |> Path.expand() |> DeploymentLoader.read_json() do
      {:ok, decoded} -> {:ok, decoded |> from_fixture() |> snapshot_from_fixture()}
      {:error, _reason} -> {:error, :source_unavailable}
    end
  end

  defp load_fixture_snapshot(_other), do: {:error, :source_unavailable}

  defp snapshot_from_fixture(fixture) do
    %{
      series: fixture.series,
      retired_series: fixture.retired_series,
      quotable_assets: fixture.quotable_assets,
      market_version: fixture.market_version,
      atomic_roll_enabled: false,
      status: "ok",
      partial: false,
      incomplete: false,
      incomplete_reasons: [],
      source_time: fixture.source_time
    }
  end

  defp disabled_snapshot do
    %{
      series: [],
      retired_series: [],
      quotable_assets: [],
      atomic_roll_enabled: false,
      status: "disabled",
      partial: false,
      incomplete: false,
      incomplete_reasons: [],
      source_time: nil
    }
  end

  defp load_live_snapshot(opts) do
    if cache_enabled?(opts) do
      key =
        {:live_snapshot, resolve_base_url(opts), Config.active_factories(),
         Config.retired_factories()}

      load = fn _ -> fetch_live_snapshot_for_cache(opts) end

      case Cachex.fetch(GreekHoldings, key, load) do
        {status, {:ok, snapshot}} when status in [:ok, :commit] -> {:ok, snapshot}
        {:ignore, result} -> result
        {:error, _} -> fetch_live_snapshot(opts)
      end
    else
      fetch_live_snapshot(opts)
    end
  end

  defp fetch_live_snapshot_for_cache(opts) do
    case fetch_live_snapshot(opts) do
      {:ok, snapshot} -> {:commit, {:ok, snapshot}, expire: @live_snapshot_ttl_ms}
      other -> {:ignore, other}
    end
  end

  defp fetch_live_snapshot(opts) do
    tasks = [
      {:chains, fn -> fetch_chains(opts) end},
      {:instruments, fn -> fetch_instruments(opts) end},
      {:assets, fn -> fetch_assets(opts) end},
      {:maker, fn -> fetch_maker_options(opts) end}
    ]

    results =
      tasks
      |> BoundedTask.async_stream(
        fn {tag, fun} -> {tag, fun.()} end,
        max_concurrency: 4,
        timeout: 25_000,
        on_timeout: :kill_task
      )
      |> Enum.zip(tasks)
      |> Map.new(fn
        {{:ok, {tag, res}}, _} -> {tag, res}
        {{:exit, _reason}, {tag, _}} -> {tag, {:error, :source_unavailable}}
      end)

    chains_res = Map.get(results, :chains, {:error, :source_unavailable})
    inst_res = Map.get(results, :instruments, {:error, :source_unavailable})
    assets_res = Map.get(results, :assets, {:error, :source_unavailable})
    maker_res = Map.get(results, :maker, {:error, :source_unavailable})

    if match?({:error, _}, inst_res) do
      {:error, :source_unavailable}
    else
      {:ok, build_live_snapshot(chains_res, inst_res, maker_res, assets_res, opts)}
    end
  end

  defp build_live_snapshot(chains_res, {:ok, inst}, maker_res, assets_res, opts) do
    chain_reasons = deployment_reasons(chains_res, opts)
    pricing = if chain_reasons == [], do: maker_res, else: {:error, :unverified_deployment}
    {merged, maker_reasons, maker_ts} = apply_maker_result(inst.series, pricing, opts)
    {active, retired} = Enum.split_with(merged, &(not &1.retired))
    {quotable, asset_reasons} = extract_quotable_result(assets_res)
    inst_reasons = if inst.incomplete and inst.reason, do: [inst.reason], else: []
    reasons = inst_reasons ++ maker_reasons ++ asset_reasons ++ chain_reasons
    partial? = reasons != []

    %{
      series: active,
      retired_series: retired,
      quotable_assets: quotable,
      atomic_roll_enabled: false,
      status: if(partial?, do: "partial", else: "ok"),
      partial: partial?,
      incomplete: inst.incomplete,
      incomplete_reasons: reasons,
      source_time: maker_ts || inst.source_time
    }
  end

  defp deployment_reasons({:ok, %{chains: chains}}, opts) do
    active = Keyword.get(opts, :active_factories, Config.active_factories())
    retired = Keyword.get(opts, :retired_factories, Config.retired_factories())

    with %{} = chain <-
           Enum.find(chains, &(is_map(&1) and &1["chainId"] == Config.base_chain_id())),
         true <- Config.downcase_address(chain["factory"]) in normalize_addr_list(active),
         true <- Config.downcase_address(chain["usdc"]) == Config.usdc_address(),
         true <- addr_set(chain["retiredFactories"]) == addr_set(retired) do
      []
    else
      _ -> ["deployment_mismatch"]
    end
  end

  defp deployment_reasons(_, _), do: ["chains_unavailable"]

  defp apply_maker_result(series, {:ok, %{rows: rows, source_time: ts}}, opts) do
    # Read the clock after all pages have arrived, not when the request started.
    opts = if opts[:transport], do: opts, else: Keyword.delete(opts, :now_s)
    merged = merge_maker_indications(series, rows, Keyword.put_new(opts, :source_time, ts))
    {merged, [], ts}
  end

  defp apply_maker_result(series, {:error, _reason}, opts),
    do: {merge_maker_indications(series, [], opts), ["maker_options_unavailable"], nil}

  defp extract_quotable_result({:ok, %{quotable_assets: quotable}}), do: {quotable, []}
  defp extract_quotable_result({:error, _reason}), do: {[], ["assets_unavailable"]}

  defp paginate_instruments(state, cursor, page, seen, acc, prev_ts) do
    url = instruments_url(state.base_url, state.limit, cursor)

    url =
      if state.opts[:holdings],
        do: url <> "&includeExpired=true&includeRetiredFactories=true",
        else: url

    case request(:get, url, nil, state.opts) do
      {:ok, body} ->
        raw = Config.stringify_keys(body)
        rows = extract_list(raw, ["items", "instruments", "data", "rows"])
        next_cursor = fetch_any(raw, ["nextCursor", "next_cursor"])
        source_time = prev_ts || extract_timestamp(raw)
        next_acc = Enum.reverse(rows, acc)
        advance_cursor(state, next_cursor, page, seen, next_acc, source_time)

      {:error, reason} ->
        if page == 1,
          do: {:error, reason},
          else: {:ok, Enum.reverse(acc), page - 1, true, "source_unavailable", prev_ts}
    end
  end

  defp advance_cursor(state, cursor, page, seen, acc, source_time) do
    cond do
      cursor in [nil, ""] ->
        {:ok, Enum.reverse(acc), page, false, nil, source_time}

      MapSet.member?(seen, cursor) ->
        {:ok, Enum.reverse(acc), page, true, "repeated_cursor", source_time}

      page >= state.max_pages ->
        {:ok, Enum.reverse(acc), page, true, "max_pages_exceeded", source_time}

      true ->
        next_seen = MapSet.put(seen, cursor)
        paginate_instruments(state, cursor, page + 1, next_seen, acc, source_time)
    end
  end

  defp instruments_url(base_url, limit, nil),
    do: "#{base_url}/options/base/v1/instruments?limit=#{limit}"

  defp instruments_url(base_url, limit, cursor),
    do:
      "#{base_url}/options/base/v1/instruments?limit=#{limit}&cursor=#{URI.encode_www_form(cursor)}"

  defp normalize_market_version(version) do
    caps = version["capabilities"] || %{}

    %{
      chain_id: to_int(version["chainId"]) || Config.base_chain_id(),
      segment: version["segment"],
      source: version["source"],
      settlement: Config.downcase_address(version["settlement"]),
      usdc: Config.downcase_address(version["usdc"]),
      factory: Config.downcase_address(version["factory"]),
      retired_factories: normalize_addr_list(version["retiredFactories"]),
      quote_lifetime_s: to_int(version["quoteLifetimeSeconds"]),
      maker_address: Config.downcase_address(version["makerAddress"]),
      atomic_roll_enabled: false,
      capabilities: Map.put(caps, "roll", false)
    }
  end

  defp normalize_fixture_row(row, ctx) do
    instrument = Config.downcase_address(row["instrument"])
    option_type = normalize_side(row["optionType"])
    has_pos = row["hasPositiveIndicativeBid"] == true

    %{
      id: "greek:#{ctx.chain_id}:#{instrument}",
      venue: "greek",
      chain_id: ctx.chain_id,
      instrument: instrument,
      receipt: Config.downcase_address(row["receipt"]),
      factory: ctx.factory,
      underlying: Config.downcase_address(row["underlying"]),
      underlying_symbol: row["underlyingSymbol"],
      underlying_decimals:
        underlying_decimals(option_type, row["collateralDecimals"], row["settlementDecimals"]),
      collateral: Config.downcase_address(row["collateral"]),
      collateral_decimals: to_int(row["collateralDecimals"]),
      settlement_asset: Config.downcase_address(row["settlement"]),
      settlement_decimals: to_int(row["settlementDecimals"]),
      quote_asset: ctx.quote_asset,
      option_type: option_type,
      direction: "sell",
      style: normalize_lower(row["exerciseStyle"], "european"),
      delivery_terms: "physical",
      multiplier: @default_multiplier,
      strike_usdc_per_underlying: stringify(row["strike"]),
      strike_raw: stringify(row["strikeRaw"]),
      expiry_s: to_int(row["expiration"]),
      exercise_deadline_s: to_int(row["exerciseDeadline"]),
      exercise_window_s: to_int(row["exerciseWindowSeconds"]),
      boundary: "inclusive",
      can_sell: row["canSell"] == true,
      can_buy: row["canBuy"] == true,
      has_positive_indicative_bid: has_pos,
      indicative_bid: nil,
      indicative_ask: nil,
      price_kind: if(has_pos, do: "indicative_price", else: "none"),
      amount_raw: nil,
      retired: false,
      new_orders_allowed: false,
      buy_to_open_enabled: false,
      atomic_roll_enabled: false,
      fee_basis: "redemption_payout",
      redemption_fee_bps: nil,
      paused: false,
      stale: false,
      reason: if(has_pos, do: nil, else: "no_bid"),
      source: "greek_fixture",
      source_time: ctx.source_time,
      historical_fixture: true,
      symbol_collision: false,
      executable: false
    }
  end

  defp normalize_live_instrument(raw, active, retired, fallback_ts) when is_map(raw) do
    instrument =
      raw
      |> fetch_any(["instrument", "optionAddress", "option", "address"])
      |> Config.downcase_address()

    if is_binary(instrument) and instrument != "" do
      build_live_instrument(raw, instrument, active, retired, fallback_ts)
    else
      nil
    end
  end

  defp normalize_live_instrument(_raw, _active, _retired, _ts), do: nil

  defp build_live_instrument(raw, instrument, active, retired, fallback_ts) do
    chain_id = to_int(fetch_any(raw, ["chainId", "chain_id"])) || Config.base_chain_id()
    option_type = normalize_side(fetch_any(raw, ["optionType", "option_type", "side"]))
    factory = raw |> fetch_any(["factory", "factoryAddress"]) |> Config.downcase_address()
    retired? = factory_retired?(factory, active, retired, raw["retired"] == true)
    col_dec = to_int(fetch_any(raw, ["collateralDecimals", "collateral_decimals"]))
    set_dec = to_int(fetch_any(raw, ["settlementDecimals", "settlement_decimals"]))
    exp_s = to_int(fetch_any(raw, ["expiration", "expiry", "expiry_s"]))
    dl_s = to_int(fetch_any(raw, ["exerciseDeadline", "exercise_deadline"]))
    win_s = resolve_window(raw, exp_s, dl_s)
    has_pos = fetch_any(raw, ["hasPositiveIndicativeBid", "has_positive_indicative_bid"]) == true

    %{
      id: "greek:#{chain_id}:#{instrument}",
      venue: "greek",
      chain_id: chain_id,
      instrument: instrument,
      receipt: raw |> fetch_any(["receipt", "receiptAddress"]) |> Config.downcase_address(),
      factory: factory,
      underlying: resolve_underlying(raw, option_type),
      underlying_symbol: resolve_underlying_symbol(raw, option_type),
      underlying_decimals: underlying_decimals(option_type, col_dec, set_dec),
      collateral: Config.downcase_address(raw["collateral"]),
      collateral_decimals: col_dec,
      settlement_asset:
        raw |> fetch_any(["settlement", "settlement_asset"]) |> Config.downcase_address(),
      settlement_decimals: set_dec,
      quote_asset:
        raw |> fetch_any(["quote", "quoteAsset"]) |> Config.downcase_address() ||
          Config.usdc_address(),
      option_type: option_type,
      direction: "sell",
      style: normalize_lower(fetch_any(raw, ["exerciseStyle", "style"]), "european"),
      delivery_terms: "physical",
      multiplier: stringify(fetch_any(raw, ["multiplier"])) || @default_multiplier,
      strike_usdc_per_underlying: stringify(fetch_any(raw, ["strike", "strikeUsdc"])),
      strike_raw: stringify(fetch_any(raw, ["strikeRaw", "strike_raw"])),
      expiry_s: exp_s,
      exercise_deadline_s: dl_s,
      exercise_window_s: win_s,
      boundary: "inclusive",
      can_sell: fetch_any(raw, ["canSell", "can_sell"]) == true,
      can_buy: fetch_any(raw, ["canBuy", "can_buy"]) == true,
      has_positive_indicative_bid: has_pos,
      indicative_bid: nil,
      indicative_ask: nil,
      price_kind: if(has_pos, do: "indicative_price", else: "none"),
      amount_raw: nil,
      retired: retired?,
      new_orders_allowed: false,
      buy_to_open_enabled: false,
      atomic_roll_enabled: false,
      fee_basis: "redemption_payout",
      redemption_fee_bps: to_int(fetch_any(raw, ["redemptionFeeBps", "redemption_fee_bps"])),
      paused: raw["paused"] == true,
      stale: false,
      reason: initial_reason(retired?, has_pos),
      source: "greek_api",
      source_time: extract_timestamp(raw) || fallback_ts,
      historical_fixture: false,
      symbol_collision: false,
      executable: false
    }
  end

  defp normalize_fixture_quotable(raw, chain_id) do
    items =
      case {raw["greekStock"], raw["greekStocks"]} do
        {%{} = stock, _} -> [stock]
        {_, list} when is_list(list) -> list
        _other -> []
      end

    items
    |> Enum.map(&normalize_asset(Map.put_new(&1, "chainId", chain_id), "greek_fixture"))
    |> Enum.reject(&is_nil/1)
  end

  defp normalize_asset(raw, source) when is_map(raw) do
    address = Config.downcase_address(fetch_any(raw, ["address", "tokenAddress"]))

    if is_binary(address) and address != "" do
      %{
        chain_id: to_int(fetch_any(raw, ["chainId", "chain_id"])) || Config.base_chain_id(),
        address: address,
        symbol: raw["symbol"],
        decimals: to_int(raw["decimals"]),
        quotable: raw["quotable"] == true,
        updated_at: fetch_any(raw, ["updatedAt", "updated_at"]),
        source: source,
        venue: "greek"
      }
    else
      nil
    end
  end

  defp normalize_asset(_raw, _source), do: nil

  defp normalize_chain(raw) when is_map(raw) do
    cleaned = strip_forbidden(raw)
    caps = cleaned["capabilities"] || %{}

    cleaned
    |> Map.put("atomic_roll_enabled", false)
    |> Map.put("roll_reported_by_upstream", caps["roll"] == true or cleaned["roll"] == true)
    |> Map.put("capabilities", Map.put(caps, "roll", false))
  end

  defp normalize_chain(other), do: other

  defp normalize_position(raw, wallet, active, retired, fallback_ts) when is_map(raw) do
    cleaned = strip_forbidden(raw)

    instrument =
      cleaned |> fetch_any(["instrument", "optionAddress", "option"]) |> Config.downcase_address()

    factory = cleaned |> fetch_any(["factory", "factoryAddress"]) |> Config.downcase_address()
    retired? = position_retired?(factory, active, retired, cleaned["retired"] == true)
    exp_s = to_int(fetch_any(cleaned, ["expiration", "expiry", "expiry_s"]))

    dl_s =
      to_int(fetch_any(cleaned, ["exerciseDeadline", "exercise_deadline", "exercise_deadline_s"]))

    %{
      id: "greek:pos:#{instrument || fetch_any(cleaned, ["id"]) || "unknown"}",
      venue: "greek",
      chain_id: to_int(fetch_any(cleaned, ["chainId", "chain_id"])) || Config.base_chain_id(),
      wallet: wallet,
      instrument: instrument,
      receipt: cleaned |> fetch_any(["receipt", "receiptAddress"]) |> Config.downcase_address(),
      factory: factory,
      underlying: cleaned |> fetch_any(["underlying"]) |> Config.downcase_address(),
      underlying_symbol: fetch_any(cleaned, ["underlyingSymbol", "underlying_symbol"]),
      option_type: normalize_side(fetch_any(cleaned, ["optionType", "option_type", "side"])),
      role:
        fetch_any(cleaned, ["role", "positionType"]) ||
          if(cleaned["rtBalance"], do: "writer", else: "holder"),
      underlying_decimals:
        to_int(fetch_any(cleaned, ["underlyingDecimals", "underlying_decimals"])),
      long_balance_raw: stringify(fetch_any(cleaned, ["longBalance", "long_balance_raw"])),
      receipt_balance_raw:
        stringify(fetch_any(cleaned, ["rtBalance", "receiptBalance", "receipt_balance_raw"])),
      exercise_payment_raw:
        stringify(fetch_any(cleaned, ["exercisePayment", "exercise_payment_raw"])),
      redeemable_usdc_raw:
        stringify(fetch_any(cleaned, ["redeemableUsdc", "redeemable_usdc_raw"])),
      redeemable_underlying_raw:
        stringify(fetch_any(cleaned, ["redeemableUnderlying", "redeemable_underlying_raw"])),
      locked_backing_raw: stringify(fetch_any(cleaned, ["lockedBacking", "locked_backing_raw"])),
      balance_raw:
        stringify(fetch_any(cleaned, ["balance", "balanceRaw", "amount", "amount_raw"])),
      strike_usdc_per_underlying:
        stringify(fetch_any(cleaned, ["strike", "strike_usdc_per_underlying"])),
      expiry_s: exp_s,
      exercise_deadline_s: dl_s,
      boundary: "inclusive",
      paused: cleaned["paused"] == true,
      retired: retired?,
      new_orders_allowed: false,
      settlement_only: retired?,
      funding_needed_raw: stringify(fetch_any(cleaned, ["fundingNeeded", "funding_needed_raw"])),
      source_time: extract_timestamp(cleaned) || fallback_ts,
      executable: false
    }
  end

  defp normalize_position(_raw, _wallet, _active, _retired, _ts), do: nil

  defp index_maker_rows(rows) do
    for raw <- rows,
        is_map(raw),
        norm = Config.stringify_keys(raw),
        inst =
          norm
          |> fetch_any(["instrument", "optionAddress", "option", "address"])
          |> Config.downcase_address(),
        is_binary(inst) and inst != "",
        chain_id = to_int(fetch_any(norm, ["chainId", "chain_id"])) || Config.base_chain_id(),
        into: %{} do
      {{chain_id, inst}, norm}
    end
  end

  defp apply_maker_row(row, nil, _ctx) do
    %{
      row
      | indicative_bid: nil,
        indicative_ask: nil,
        has_positive_indicative_bid: false,
        price_kind: "none",
        reason: if(row.retired, do: "retired_market", else: "no_bid")
    }
  end

  defp apply_maker_row(row, maker, ctx) do
    bid = fetch_any(maker, ["bid", "indicativeBid", "bestBid", "bidPrice"]) |> stringify()
    ask = fetch_any(maker, ["ask", "indicativeAsk", "bestAsk", "askPrice"]) |> stringify()
    ts = extract_timestamp(maker) || ctx.fallback_ts
    ts_s = parse_timestamp_s(ts)
    stale? = is_nil(ts_s) or ctx.now_s - ts_s >= ctx.max_age_s or ts_s > ctx.now_s
    current? = not row.retired and not stale?
    has_pos = current? and positive_decimal?(bid)
    fee_bps = to_int(fetch_any(maker, ["redemptionFeeBps", "redemption_fee_bps"]))

    %{
      row
      | indicative_bid: if(has_pos, do: bid),
        indicative_ask: current_ask(ask, current?),
        has_positive_indicative_bid: has_pos,
        price_kind: if(has_pos, do: "indicative_price", else: "none"),
        stale: stale?,
        reason: merged_reason(row.retired, stale?, has_pos),
        redemption_fee_bps: fee_bps || row.redemption_fee_bps,
        source_time: ts
    }
  end

  defp current_ask(ask, true), do: if(positive_decimal?(ask), do: ask)
  defp current_ask(_, false), do: nil

  defp merged_reason(true, _stale?, _has_pos), do: "retired_market"
  defp merged_reason(false, true, _has_pos), do: "stale_source"
  defp merged_reason(false, false, false), do: "no_bid"
  defp merged_reason(false, false, true), do: nil

  defp flag_symbol_collisions(rows) do
    colliding =
      rows
      |> Enum.group_by(& &1.underlying_symbol)
      |> Enum.flat_map(fn
        {nil, _group} -> []
        {symbol, group} -> colliding_symbol(symbol, group)
      end)
      |> MapSet.new()

    Enum.map(rows, fn row ->
      %{row | symbol_collision: MapSet.member?(colliding, row.underlying_symbol)}
    end)
  end

  defp colliding_symbol(symbol, group) do
    addrs = group |> Enum.map(& &1.underlying) |> Enum.reject(&is_nil/1) |> Enum.uniq()
    if match?([_, _ | _], addrs), do: [symbol], else: []
  end

  defp factory_retired?(factory, active, retired, flag?) do
    flag? or MapSet.member?(retired, factory) or not MapSet.member?(active, factory)
  end

  defp position_retired?(nil, _active, _retired, flag?), do: flag?

  defp position_retired?(factory, active, retired, flag?),
    do: factory_retired?(factory, active, retired, flag?)

  defp resolve_underlying(raw, option_type) do
    raw
    |> fetch_any(["underlying"])
    |> case do
      nil -> if option_type == "put", do: raw["settlement"], else: raw["collateral"]
      addr -> addr
    end
    |> Config.downcase_address()
  end

  defp resolve_underlying_symbol(raw, option_type) do
    fetch_any(raw, ["underlyingSymbol", "underlying_symbol"]) ||
      if option_type == "put", do: raw["settlementSymbol"], else: raw["collateralSymbol"]
  end

  defp underlying_decimals("put", _col_dec, set_dec), do: to_int(set_dec)
  defp underlying_decimals(_call, col_dec, _set_dec), do: to_int(col_dec)

  defp resolve_window(raw, exp_s, dl_s) do
    case to_int(fetch_any(raw, ["exerciseWindowSeconds", "exercise_window_s"])) do
      win when is_integer(win) -> win
      nil -> if is_integer(exp_s) and is_integer(dl_s), do: dl_s - exp_s, else: nil
    end
  end

  defp initial_reason(true, _has_pos), do: "retired_market"
  defp initial_reason(false, false), do: "no_bid"
  defp initial_reason(false, true), do: nil

  defp resolve_base_url(opts),
    do: opts |> Keyword.get(:base_url, Config.base_url()) |> String.trim_trailing("/")

  defp request(method, url, body, opts) do
    opts
    |> Keyword.get(:transport)
    |> invoke_transport(method, url, body, opts)
    |> decode_response()
  end

  defp invoke_transport(fun, method, url, body, opts) when is_function(fun, 4),
    do: fun.(method, url, body, opts)

  defp invoke_transport(fun, method, url, body, _opts) when is_function(fun, 3),
    do: fun.(method, url, body)

  defp invoke_transport(fun, _method, url, _body, opts) when is_function(fun, 2),
    do: fun.(url, opts)

  defp invoke_transport(fun, _method, url, _body, _opts) when is_function(fun, 1), do: fun.(url)
  defp invoke_transport(nil, method, url, body, _opts), do: http_request(method, url, body)

  defp http_request(:get, url, _body), do: Req.get(url, @req_opts)
  defp http_request(:post, url, body), do: Req.post(url, Keyword.put(@req_opts, :json, body))

  defp decode_response({:ok, %Req.Response{status: status, body: body} = res})
       when status in 200..299 and is_map(body) do
    {:ok, Map.put_new(body, "responseTime", response_time(res))}
  end

  defp decode_response({:ok, %{status: status, body: body}}) when status in 200..299 do
    if is_binary(body), do: Jason.decode(body), else: {:ok, body}
  end

  defp decode_response({:ok, %{status: status}}), do: {:error, {:http_status, status}}
  defp decode_response({:ok, body}) when is_map(body) or is_list(body), do: {:ok, body}
  defp decode_response({:error, reason}), do: {:error, reason}
  defp decode_response(_other), do: {:error, :source_unavailable}

  # The Base options feed has no row timestamp. Date identifies the HTTP
  # representation. A cached response must never become younger on refresh.
  defp response_time(res) do
    with [date] <- Req.Response.get_header(res, "date"),
         {:ok, time} <- Req.Utils.parse_http_date(date),
         age when is_integer(age) and age >= 0 <-
           to_int(List.first(Req.Response.get_header(res, "age"), "0")) do
      min(DateTime.to_unix(time), System.system_time(:second) - age)
      |> DateTime.from_unix!()
      |> DateTime.to_iso8601()
    else
      _ -> nil
    end
  end

  defp extract_list(list, _keys) when is_list(list), do: list

  defp extract_list(map, keys) when is_map(map) do
    Enum.find_value(keys, [], fn key ->
      val = Map.get(map, key)
      if is_list(val), do: val, else: nil
    end)
  end

  defp extract_list(_other, _keys), do: []

  defp extract_timestamp(map) when is_map(map),
    do:
      fetch_any(map, [
        "updatedAt",
        "updated_at",
        "timestamp",
        "observedAt",
        "asOf",
        "responseTime"
      ])

  defp extract_timestamp(_other), do: nil

  defp parse_timestamp_s(ts) when is_integer(ts), do: ts

  defp parse_timestamp_s(ts) when is_binary(ts) do
    case DateTime.from_iso8601(ts) do
      {:ok, dt, _offset} -> DateTime.to_unix(dt, :second)
      _other -> nil
    end
  end

  defp parse_timestamp_s(_ts), do: nil

  defp positive_decimal?(val) when is_binary(val) do
    match?({:ok, {num, _den}} when num > 0, Math.parse_decimal_rat(val))
  end

  defp positive_decimal?(_val), do: false

  defp normalize_addr_list(items) when is_list(items) do
    items |> Enum.map(&Config.downcase_address/1) |> Enum.reject(&is_nil/1) |> Enum.uniq()
  end

  defp normalize_addr_list(_items), do: []

  defp addr_set(items), do: items |> normalize_addr_list() |> MapSet.new()

  defp normalize_side(side) when is_binary(side), do: String.downcase(side)

  defp normalize_side(_side), do: nil

  defp normalize_lower(val, _default) when is_binary(val), do: String.downcase(val)
  defp normalize_lower(_val, default), do: default

  defp fetch_any(_map, []), do: nil

  defp fetch_any(map, [key | rest]) do
    case Map.fetch(map, key) do
      {:ok, nil} -> fetch_any(map, rest)
      {:ok, val} -> val
      :error -> fetch_any(map, rest)
    end
  end

  defp to_int(val) when is_integer(val), do: val

  defp to_int(val) when is_binary(val) do
    case Integer.parse(val) do
      {num, ""} -> num
      _other -> nil
    end
  end

  defp to_int(_val), do: nil

  defp stringify(nil), do: nil
  defp stringify(val) when is_binary(val), do: val
  defp stringify(val) when is_integer(val), do: Integer.to_string(val)

  defp stringify(val) when is_float(val),
    do: val |> Decimal.from_float() |> Decimal.to_string(:normal)

  defp stringify(_val), do: nil
end
