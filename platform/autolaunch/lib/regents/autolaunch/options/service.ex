defmodule Regents.Autolaunch.Options.Service do
  @moduledoc false

  alias Regents.Autolaunch.CoveredCalls.Signer
  alias Regents.Autolaunch.Options.Adapters.{Greek, V2}
  alias Regents.Autolaunch.Options.{Compare, Config, Math, Refused}

  @v2_url "/autolaunch/stock/covered-call"
  @default_limit 50
  @max_limit 200
  @max_decimals 36
  @max_bps 10_000
  @usdc_decimals 6
  @deadline_warn_s 48 * 3_600
  @recently_lapsed_s 7 * 86_400
  @default_multiplier "1000000000000000000"
  @forbidden_keys ~w(
    calldata private_key signature transaction_request steps spender authorization
  )
  @forbidden_preview_keys ["wallet" | @forbidden_keys]

  def markets(params, opts \\ []) when is_map(params) do
    raw = Config.stringify_keys(params)
    now_s = Keyword.get(opts, :now_s, System.system_time(:second))
    read_opts = Keyword.put_new(opts, :now_s, now_s)

    with {:ok, query} <- validate_markets_params(raw),
         {:ok, loaded} <- load_market_venues(query.venue, read_opts) do
      {:ok, build_markets_response(query, loaded, now_s)}
    end
  end

  def preview(params, opts \\ []) when is_map(params) do
    raw = Config.stringify_keys(params)
    now_s = Keyword.get(opts, :now_s, System.system_time(:second))
    read_opts = Keyword.put_new(opts, :now_s, now_s)

    with {:ok, req} <- validate_preview_params(raw),
         loaded = load_preview_venues(req.venue, read_opts),
         {:ok, asset} <- resolve_underlying(req, loaded),
         {:ok, calc} <- compute_preview_math(req, asset) do
      response =
        req
        |> build_preview_response(asset, calc, loaded)
        |> maybe_check_price(read_opts)
        |> assert_clean_preview!()

      {:ok, response}
    end
  end

  defp maybe_check_price(
         %{intent: "sell_covered_call", indicative_preview_supported: true, expiry_s: expiry} =
           preview,
         opts
       )
       when is_integer(expiry) do
    if Keyword.get(opts, :check_indicative, false) and Config.greek_enabled?() and
         expiry > opts[:now_s] do
      Map.put(preview, :indication, Greek.indicate_call(preview, opts))
    else
      preview
    end
  end

  defp maybe_check_price(preview, _opts), do: preview

  def positions(actor, params, opts \\ []) when is_map(params) do
    raw = Config.stringify_keys(params)
    now_s = Keyword.get(opts, :now_s, System.system_time(:second))
    read_opts = Keyword.put_new(opts, :now_s, now_s)

    with {:ok, query} <- validate_positions_params(raw),
         {:ok, wallet} <- resolve_wallet(actor, raw["wallet"], opts),
         {:ok, loaded} <- load_position_venues(actor, wallet, query.venue, read_opts) do
      {:ok, build_positions_response(wallet, query, loaded, now_s)}
    end
  end

  defp validate_markets_params(raw) do
    with {:ok, filters} <- validate_markets_filters(raw),
         {:ok, paging} <- validate_markets_paging(raw) do
      {:ok, Map.merge(filters, paging)}
    end
  end

  defp validate_markets_filters(raw) do
    with {:ok, _chain} <- validate_chain_id(raw["chain_id"]),
         {:ok, side} <- validate_optional_side(raw["side"]),
         {:ok, venue} <- validate_venue(raw["venue"]),
         {:ok, token_address} <- validate_optional_address(raw["token_address"], "token_address"),
         {:ok, expiry_s} <- validate_optional_non_neg_int(raw["expiry_s"], "expiry_s") do
      {:ok, %{side: side, venue: venue, token_address: token_address, expiry_s: expiry_s}}
    end
  end

  defp validate_markets_paging(raw) do
    with {:ok, limit} <- validate_limit(raw["limit"]),
         {:ok, include_retired} <- validate_bool(raw["include_retired"], false, "include_retired"),
         {:ok, offset} <- decode_cursor(raw["cursor"]) do
      {:ok, %{limit: limit, include_retired: include_retired, offset: offset}}
    end
  end

  defp load_market_venues(venue, opts) do
    v2_res = if venue in ["all", "covered_calls_v2"], do: V2.load_markets(opts), else: :skipped
    greek_res = if venue in ["all", "greek"], do: Greek.load_snapshot(opts), else: :skipped
    v2_info = classify_venue(v2_res)
    greek_info = classify_venue(greek_res)

    if all_failed?([v2_info, greek_info]) do
      {:error,
       refused(
         503,
         "source_unavailable",
         "All requested options venues are currently unavailable.",
         retryable: true
       )}
    else
      {:ok, %{v2: v2_info, greek: greek_info}}
    end
  end

  defp build_markets_response(query, loaded, now_s) do
    v2_rows = get_in_data(loaded.v2, :offers, [])
    greek_rows = greek_market_rows(loaded.greek, query.include_retired)

    rows =
      (v2_rows ++ greek_rows) |> filter_rows(query) |> sort_rows() |> Enum.map(&drop_forbidden/1)

    total = length(rows)
    page = rows |> Enum.drop(query.offset) |> Enum.take(query.limit)

    quotable =
      filter_quotable(get_in_data(loaded.greek, :quotable_assets, []), query.token_address)

    incomplete_reasons = get_in_data(loaded.greek, :incomplete_reasons, [])
    partial? = venue_partial?(loaded.v2) or venue_partial?(loaded.greek)
    reasons = collect_market_reasons(loaded.v2, loaded.greek, incomplete_reasons)

    %{
      chain_id: Config.base_chain_id(),
      observed_at: iso_now(now_s),
      partial: partial?,
      incomplete: get_in_data(loaded.greek, :incomplete, false),
      venues: %{
        covered_calls_v2: venue_summary(loaded.v2),
        greek: venue_summary(loaded.greek)
      },
      markets: page,
      quotable_assets: quotable,
      total: total,
      next_cursor: encode_cursor(query.offset + query.limit, total),
      warnings: incomplete_warnings(incomplete_reasons, loaded.v2, loaded.greek),
      reasons: Enum.uniq(reasons),
      atomic_roll_enabled: false,
      buy_to_open_enabled: false,
      executable: false
    }
  end

  defp greek_market_rows(%{status: status, data: data}, include_retired)
       when status in ["ok", "partial"] do
    base = data.series || []
    if include_retired, do: base ++ (data.retired_series || []), else: base
  end

  defp greek_market_rows(_info, _include_retired), do: []

  defp filter_rows(rows, query) do
    Enum.filter(rows, fn row ->
      matches_opt?(row.underlying, query.token_address) and
        matches_opt?(row.option_type, query.side) and
        matches_opt?(row.expiry_s, query.expiry_s) and
        (query.include_retired or not row.retired)
    end)
  end

  defp matches_opt?(_value, nil), do: true
  defp matches_opt?(value, expected), do: value == expected

  defp sort_rows(rows) do
    Enum.sort_by(rows, fn row ->
      {
        row.expiry_s || 0,
        row.underlying_symbol || "",
        row.option_type || "",
        row.strike_usdc_per_underlying || "",
        row.venue || "",
        row.id || ""
      }
    end)
  end

  defp filter_quotable(assets, nil), do: assets
  defp filter_quotable(assets, addr), do: Enum.filter(assets, &(&1.address == addr))

  defp validate_preview_params(raw) do
    with {:ok, core} <- validate_preview_core(raw),
         {:ok, timing} <- validate_preview_timing(raw),
         {:ok, pricing} <- validate_preview_pricing(raw) do
      {:ok, core |> Map.merge(timing) |> Map.merge(pricing)}
    end
  end

  defp validate_preview_core(raw) do
    with {:ok, intent} <- validate_intent(raw["intent"]),
         {:ok, underlying} <- validate_required_string(raw["underlying"], "underlying"),
         {:ok, amount} <- validate_required_string(raw["amount"], "amount"),
         {:ok, strike} <-
           validate_required_string(
             raw["strike_usdc_per_underlying"],
             "strike_usdc_per_underlying"
           ),
         {:ok, _chain} <- validate_chain_id(raw["chain_id"]) do
      {:ok,
       %{
         intent: intent,
         option_type: if(intent == "sell_covered_call", do: :call, else: :put),
         underlying: underlying,
         amount: amount,
         strike: strike
       }}
    end
  end

  defp validate_preview_timing(raw) do
    with {:ok, decimals} <-
           validate_optional_range(
             raw["underlying_decimals"],
             0..@max_decimals,
             "underlying_decimals"
           ),
         {:ok, expiry_s} <- validate_optional_non_neg_int(raw["expiry_s"], "expiry_s"),
         {:ok, deadline_s} <-
           validate_optional_non_neg_int(raw["exercise_deadline_s"], "exercise_deadline_s"),
         :ok <- validate_deadline_order(expiry_s, deadline_s) do
      {:ok, %{underlying_decimals: decimals, expiry_s: expiry_s, exercise_deadline_s: deadline_s}}
    end
  end

  defp validate_preview_pricing(raw) do
    with {:ok, fee_bps} <-
           validate_optional_range(raw["redemption_fee_bps"], 0..@max_bps, "redemption_fee_bps"),
         {:ok, venue} <- validate_optional_venue(raw["venue"]),
         {:ok, ind} <-
           validate_optional_decimal(
             raw["indication_per_collateral_unit"],
             "indication_per_collateral_unit"
           ),
         {:ok, gross} <-
           validate_optional_decimal(raw["gross_premium_usdc"], "gross_premium_usdc"),
         {:ok, mult} <- validate_optional_multiplier(raw["multiplier"]) do
      {:ok,
       %{
         redemption_fee_bps: fee_bps,
         venue: venue,
         indication: ind,
         gross_premium_usdc: gross,
         multiplier: mult
       }}
    end
  end

  defp load_preview_venues(venue, opts) do
    v2_res =
      if venue in [nil, "all", "covered_calls_v2"], do: V2.load_markets(opts), else: :skipped

    greek_res = if venue in [nil, "all", "greek"], do: Greek.load_snapshot(opts), else: :skipped
    %{v2: classify_venue(v2_res), greek: classify_venue(greek_res)}
  end

  defp resolve_underlying(req, loaded) do
    candidates = collect_asset_candidates(loaded)
    match = find_asset_match(candidates, req.underlying)
    resolve_asset(req, match)
  end

  defp resolve_asset(_req, :ambiguous) do
    {:error,
     invalid_field("underlying", "More than one token uses that symbol. Choose its Base address.")}
  end

  defp resolve_asset(req, match) do
    decimals = (match && match.decimals) || req.underlying_decimals

    if is_integer(decimals) do
      address = resolve_asset_address(req.underlying, match)
      symbol = (match && match.symbol) || req.underlying
      {:ok, %{address: address, symbol: symbol, decimals: decimals}}
    else
      {:error,
       refused(422, "invalid_request", "Could not determine decimals for underlying asset.",
         field: "underlying_decimals",
         hint: "Specify underlying_decimals when previewing an unlisted asset."
       )}
    end
  end

  defp collect_asset_candidates(loaded) do
    admitted =
      for {addr, meta} <- Config.admitted_assets() do
        %{address: addr, symbol: meta.symbol, decimals: meta.decimals}
      end

    books =
      for book <- get_in_data(loaded.v2, :books, []) do
        %{address: book.underlying, symbol: book.symbol, decimals: book.decimals}
      end

    series =
      for row <- get_in_data(loaded.greek, :series, []) do
        %{
          address: row.underlying,
          symbol: row.underlying_symbol,
          decimals: row.underlying_decimals
        }
      end

    quotable =
      for asset <- get_in_data(loaded.greek, :quotable_assets, []) do
        %{address: asset.address, symbol: asset.symbol, decimals: asset.decimals}
      end

    admitted ++ books ++ series ++ quotable
  end

  defp find_asset_match(candidates, input) do
    lower = String.downcase(input)

    case Config.normalize_address(input) do
      {:ok, addr} ->
        Enum.find(candidates, &(&1.address == addr))

      :error ->
        matches =
          candidates
          |> Enum.filter(&(downcase_safe(&1.symbol) == lower))
          |> Enum.uniq_by(& &1.address)

        case matches do
          [] -> nil
          [asset] -> asset
          _ -> :ambiguous
        end
    end
  end

  defp resolve_asset_address(input, match) do
    case Config.normalize_address(input) do
      {:ok, addr} -> addr
      :error -> match && match.address
    end
  end

  defp compute_preview_math(req, asset) do
    with {:ok, und_raw} <- parse_positive(req.amount, asset.decimals, "amount"),
         {:ok, strike_usdc_raw} <-
           parse_positive(req.strike, @usdc_decimals, "strike_usdc_per_underlying"),
         {:ok, strike_raw} <- encode_strike(req.option_type, req.strike),
         {collateral, col_dec, col_raw} =
           collateral_for(req.option_type, und_raw, asset, strike_usdc_raw, req.underlying),
         {:ok, premium_raw} <- compute_premium(req, und_raw, asset.decimals, col_raw) do
      notional_raw = Math.put_collateral_raw(und_raw, asset.decimals, strike_usdc_raw)

      fees =
        Math.fee_comparison(
          strike_usdc_raw: notional_raw,
          gross_premium_usdc_raw: premium_raw,
          underlying_raw: und_raw,
          greek_redemption_fee_bps: req.redemption_fee_bps
        )

      {:ok,
       %{
         underlying_raw: und_raw,
         strike_raw: strike_raw,
         collateral: collateral,
         collateral_decimals: col_dec,
         collateral_raw: col_raw,
         notional_raw: notional_raw,
         premium_raw: premium_raw,
         effective_cost_raw: effective_cost(req.option_type, col_raw, premium_raw),
         fee_comparison: fees
       }}
    end
  end

  defp collateral_for(:put, und_raw, asset, strike_usdc_raw, _input) do
    {Config.usdc_address(), @usdc_decimals,
     Math.put_collateral_raw(und_raw, asset.decimals, strike_usdc_raw)}
  end

  defp collateral_for(:call, und_raw, asset, _strike_usdc_raw, input) do
    {asset.address || input, asset.decimals, Math.call_collateral_raw(und_raw)}
  end

  defp compute_premium(%{gross_premium_usdc: gross}, _und, _dec, _col) when is_binary(gross) do
    case Math.parse_decimal_raw(gross, @usdc_decimals) do
      {:ok, val} -> {:ok, val}
      :error -> {:error, invalid_field("gross_premium_usdc", "Invalid USDC premium amount.")}
    end
  end

  defp compute_premium(%{indication: ind, option_type: :put}, _und, _dec, col_raw)
       when is_binary(ind) do
    case Math.put_indication_premium_raw(col_raw, ind) do
      {:ok, val} -> {:ok, val}
      :error -> {:error, invalid_field("indication_per_collateral_unit", "Invalid indication.")}
    end
  end

  defp compute_premium(%{indication: ind, option_type: :call}, und_raw, dec, _col_raw)
       when is_binary(ind) do
    case Math.call_indication_premium_raw(und_raw, dec, ind) do
      {:ok, val} -> {:ok, val}
      :error -> {:error, invalid_field("indication_per_collateral_unit", "Invalid indication.")}
    end
  end

  defp compute_premium(_req, _und, _dec, _col), do: {:ok, nil}

  defp effective_cost(:put, col_raw, premium_raw) when is_integer(premium_raw),
    do: col_raw - premium_raw

  defp effective_cost(_type, _col_raw, _premium_raw), do: nil

  defp build_preview_response(req, asset, calc, loaded) do
    underlying_out = asset.address || req.underlying
    side_str = Atom.to_string(req.option_type)
    candidates = matching_asset_offers(loaded, asset, side_str, req.venue)
    target = preview_target(req, underlying_out, side_str, calc.underlying_raw)
    partitioned = partition_preview_offers(target, candidates, calc.underlying_raw)

    book =
      Enum.find(get_in_data(loaded.v2, :books, []), &same_asset?(&1.underlying, &1.symbol, asset))

    empty_book? =
      req.option_type == :call and match?(%{stale: false, bids_total: 0, listings_total: 0}, book)

    quotable? = req.option_type == :call and quotable_asset?(loaded.greek, asset)
    price_kind = preview_price_kind(req, calc.premium_raw, partitioned.matched)
    reasons = preview_reasons(loaded, empty_book?, partitioned.matched)

    %{
      chain_id: Config.base_chain_id(),
      venue: resolve_preview_venue(req.venue, partitioned.matched),
      intent: req.intent,
      price_kind: price_kind,
      price_label: Compare.price_label(price_kind),
      underlying: underlying_out,
      underlying_symbol: asset.symbol,
      underlying_decimals: asset.decimals,
      underlying_amount_raw: Integer.to_string(calc.underlying_raw),
      stock_exposure: V2.stock_exposure(book, calc.underlying_raw),
      collateral: calc.collateral,
      collateral_symbol: if(req.option_type == :put, do: "USDC", else: asset.symbol),
      collateral_decimals: calc.collateral_decimals,
      collateral_amount_raw: Integer.to_string(calc.collateral_raw),
      strike_usdc_per_underlying: req.strike,
      strike_raw: Integer.to_string(calc.strike_raw),
      style: "european",
      expiry_s: req.expiry_s,
      exercise_deadline_s: req.exercise_deadline_s,
      exercise_window_s: target.exercise_window_s,
      gross_premium_usdc_raw: int_to_string(calc.premium_raw),
      redemption_fee_bps: req.redemption_fee_bps,
      effective_cost_before_fees_usdc_raw: int_to_string(calc.effective_cost_raw),
      summary_text: preview_summary(req.option_type, calc, asset),
      outcomes:
        Math.outcomes(
          req.intent,
          calc.underlying_raw,
          asset.decimals,
          asset.symbol,
          calc.collateral_raw,
          calc.premium_raw
        ),
      fee_comparison: format_fee_comparison(calc.fee_comparison),
      matching_offers: Enum.map(partitioned.matched, &with_size_estimate(&1, calc)),
      different_terms: partitioned.different_terms,
      best_price_offer_id: partitioned.best_price_offer_id,
      empty_book_notice: if(empty_book?, do: "No funded bids for these terms", else: nil),
      v2_list_url: if(empty_book?, do: @v2_url, else: nil),
      indicative_preview_supported: quotable?,
      venues: %{
        covered_calls_v2: venue_summary(loaded.v2),
        greek: venue_summary(loaded.greek)
      },
      reasons: Enum.uniq(reasons),
      warnings: preview_warnings(loaded),
      source_time: loaded.v2.source_time || loaded.greek.source_time,
      executable: false
    }
  end

  # A positive indicative bid prices one unit of collateral. It says
  # nothing about the amount a buyer would take at that rate.
  defp with_size_estimate(%{venue: "greek", indicative_bid: bid} = offer, calc)
       when is_binary(bid) do
    case Math.call_indication_premium_raw(calc.collateral_raw, calc.collateral_decimals, bid) do
      {:ok, gross} -> Map.put(offer, :indicative_gross_usdc_raw, to_string(gross))
      :error -> offer
    end
  end

  defp with_size_estimate(offer, _), do: offer

  defp matching_asset_offers(loaded, asset, side_str, venue_filter) do
    v2_offers = get_in_data(loaded.v2, :offers, [])
    greek_offers = get_in_data(loaded.greek, :series, [])

    (v2_offers ++ greek_offers)
    |> Enum.filter(fn offer ->
      not offer.retired and offer.option_type == side_str and
        same_asset?(offer.underlying, offer.underlying_symbol, asset) and
        (venue_filter in [nil, "all"] or offer.venue == venue_filter)
    end)
    |> Enum.map(&drop_forbidden/1)
  end

  defp same_asset?(addr, symbol, asset) do
    if is_binary(asset.address) do
      addr == asset.address
    else
      is_binary(symbol) and downcase_safe(symbol) == downcase_safe(asset.symbol)
    end
  end

  defp preview_target(req, underlying_out, side_str, underlying_raw) do
    window_s =
      if is_integer(req.expiry_s) and is_integer(req.exercise_deadline_s),
        do: req.exercise_deadline_s - req.expiry_s,
        else: nil

    settlement = if req.option_type == :call, do: Config.usdc_address(), else: underlying_out

    %{
      chain_id: Config.base_chain_id(),
      venue: req.venue,
      underlying: underlying_out,
      settlement_asset: settlement,
      quote_asset: Config.usdc_address(),
      option_type: side_str,
      direction: "sell",
      amount_raw: Integer.to_string(underlying_raw),
      strike_usdc_per_underlying: req.strike,
      style: "european",
      expiry_s: req.expiry_s,
      exercise_deadline_s: req.exercise_deadline_s,
      exercise_window_s: window_s,
      multiplier: req.multiplier,
      delivery_terms: "physical"
    }
  end

  defp partition_preview_offers(target, offers, underlying_raw) do
    size_str = Integer.to_string(underlying_raw)

    prepared =
      Enum.map(offers, fn offer ->
        if is_nil(offer.amount_raw),
          do: {Map.put(offer, :amount_raw, size_str), true},
          else: {offer, false}
      end)

    unsized_ids = for {offer, true} <- prepared, into: MapSet.new(), do: offer.id
    partitioned = Compare.partition_offers(target, Enum.map(prepared, &elem(&1, 0)))

    %{
      partitioned
      | best_price_offer_id:
          if(MapSet.member?(unsized_ids, partitioned.best_price_offer_id),
            do: nil,
            else: partitioned.best_price_offer_id
          ),
        matched: restore_unsized(partitioned.matched, unsized_ids),
        different_terms: restore_unsized(partitioned.different_terms, unsized_ids)
    }
  end

  defp restore_unsized(offers, unsized_ids) do
    Enum.map(offers, fn offer ->
      if MapSet.member?(unsized_ids, offer.id), do: Map.put(offer, :amount_raw, nil), else: offer
    end)
  end

  defp quotable_asset?(%{status: status, data: %{quotable_assets: assets}}, asset)
       when status in ["ok", "partial"] do
    Enum.any?(assets, &(&1.quotable and same_asset?(&1.address, &1.symbol, asset)))
  end

  defp quotable_asset?(_info, _asset), do: false

  defp preview_price_kind(req, premium_raw, matched) do
    matched = Enum.reject(matched, & &1[:stale])

    cond do
      is_integer(premium_raw) or is_binary(req.indication) -> "indicative"
      Enum.any?(matched, &(&1.price_kind == "funded_bid")) -> "funded_bid"
      Enum.any?(matched, &(&1.price_kind in ["indicative_price", "indicative"])) -> "indicative"
      true -> "none"
    end
  end

  defp resolve_preview_venue(venue, _matched) when venue in ["greek", "covered_calls_v2"],
    do: venue

  defp resolve_preview_venue(_venue, matched) do
    case matched |> Enum.map(& &1.venue) |> Enum.uniq() do
      [single] -> single
      _other -> "all"
    end
  end

  defp preview_summary(:put, calc, asset),
    do:
      Math.put_summary_text(
        calc.collateral_raw,
        calc.underlying_raw,
        asset.decimals,
        asset.symbol
      )

  defp preview_summary(:call, calc, asset) do
    col = Math.format_raw(calc.collateral_raw, asset.decimals)
    und = Math.format_raw(calc.underlying_raw, asset.decimals)
    notional = Math.format_raw(calc.notional_raw, @usdc_decimals)

    "You lock #{col} #{asset.symbol}. If fully exercised, you deliver #{und} #{asset.symbol} " <>
      "for #{notional} USDC before fees. You give up gains above the strike and still bear losses if the price falls."
  end

  defp format_fee_comparison(fees) do
    %{
      fees
      | v2_premium_fee_usdc_raw: int_to_string(fees.v2_premium_fee_usdc_raw),
        v2_net_premium_usdc_raw: int_to_string(fees.v2_net_premium_usdc_raw),
        greek_exercise_fee_usdc_raw: int_to_string(fees.greek_exercise_fee_usdc_raw),
        greek_return_collateral_fee_raw: int_to_string(fees.greek_return_collateral_fee_raw)
    }
  end

  defp preview_reasons(loaded, empty_book?, matched) do
    base = if empty_book? and matched == [], do: ["no_bid"], else: []
    v2_err = if loaded.v2.status == "unavailable", do: ["source_unavailable"], else: []
    greek_err = if loaded.greek.status == "unavailable", do: ["source_unavailable"], else: []
    base ++ v2_err ++ greek_err
  end

  defp preview_warnings(loaded) do
    incomplete_warnings(
      get_in_data(loaded.greek, :incomplete_reasons, []),
      loaded.v2,
      loaded.greek
    )
  end

  defp validate_positions_params(raw) do
    with {:ok, venue} <- validate_venue(raw["venue"]),
         {:ok, include_retired} <- validate_bool(raw["include_retired"], true, "include_retired") do
      {:ok, %{venue: venue, include_retired: include_retired}}
    end
  end

  defp resolve_wallet(actor, candidate, opts) do
    resolver = Keyword.get(opts, :wallet_resolver, &Signer.wallet/2)

    case resolver.(actor, candidate) do
      {:ok, wallet} when is_binary(wallet) ->
        {:ok, String.downcase(wallet)}

      {:error, :wrong_signer} ->
        {:error,
         refused(
           403,
           "wrong_wallet",
           "Requested wallet does not belong to the signed-in account."
         )}

      {:error, :authentication_required} ->
        {:error, refused(401, "authentication_required", "Sign in to view options positions.")}

      {:error, :wallet_required} ->
        {:error, refused(409, "wrong_wallet", "No verified wallet is connected to this account.")}

      _other ->
        {:error, refused(403, "wrong_wallet", "Wallet could not be verified.")}
    end
  end

  defp load_position_venues(actor, wallet, venue, opts) do
    v2_res =
      if venue in ["all", "covered_calls_v2"],
        do: V2.load_positions(actor, Keyword.put(opts, :verified_wallet, wallet)),
        else: :skipped

    greek_res =
      if venue in ["all", "greek"], do: load_greek_positions(wallet, opts), else: :skipped

    v2_info = classify_venue(v2_res)
    greek_info = classify_venue(greek_res)

    if all_failed?([v2_info, greek_info]) do
      {:error,
       refused(
         503,
         "source_unavailable",
         "All requested options venues are currently unavailable.",
         retryable: true
       )}
    else
      {:ok,
       %{
         v2: v2_info,
         greek: greek_info,
         chain_unavailable: greek_res == {:error, :chain_unavailable}
       }}
    end
  end

  defp load_greek_positions(wallet, opts) do
    cond do
      Keyword.has_key?(opts, :greek_positions_reader) ->
        invoke_greek_positions(Keyword.get(opts, :greek_positions_reader), wallet, opts)

      Config.greek_enabled?() ->
        Greek.fetch_wallet_positions(wallet, opts)

      true ->
        {:disabled, %{positions: [], status: "disabled", source_time: nil, dealer_offline: false}}
    end
  end

  defp invoke_greek_positions(fun, wallet, opts) when is_function(fun, 2), do: fun.(wallet, opts)
  defp invoke_greek_positions(fun, wallet, _opts) when is_function(fun, 1), do: fun.(wallet)
  defp invoke_greek_positions(_other, _wallet, _opts), do: {:error, :source_unavailable}

  defp build_positions_response(wallet, query, loaded, now_s) do
    dealer_offline? =
      (loaded.greek.status == "unavailable" and not loaded.chain_unavailable) or
        get_in_data(loaded.greek, :dealer_offline, false)

    raw_positions =
      get_in_data(loaded.v2, :positions, []) ++ get_in_data(loaded.greek, :positions, [])

    positions =
      raw_positions
      |> Enum.filter(&(query.include_retired or not (Map.get(&1, :retired) == true)))
      |> Enum.map(&enrich_position(&1, now_s))
      |> Enum.map(&drop_forbidden/1)

    %{
      chain_id: Config.base_chain_id(),
      wallet: wallet,
      observed_at: iso_now(now_s),
      partial: venue_partial?(loaded.v2) or venue_partial?(loaded.greek),
      dealer_offline: dealer_offline?,
      venues: %{
        covered_calls_v2: venue_summary(loaded.v2),
        greek: venue_summary(loaded.greek)
      },
      positions: positions,
      deadline_warnings: build_deadline_warnings(positions, now_s),
      v2_manage_url: @v2_url,
      executable: false
    }
  end

  defp enrich_position(pos, now_s) do
    expiry_s = Map.get(pos, :expiry_s)
    deadline_s = Map.get(pos, :exercise_deadline_s)
    paused? = Map.get(pos, :paused) == true
    retired? = Map.get(pos, :retired) == true
    venue = Map.get(pos, :venue, "greek")
    now_s = pos[:chain_time_s] || now_s
    stage = position_stage(venue, expiry_s, deadline_s, now_s, paused?, Map.get(pos, :stage))

    pos
    |> Map.put(:exercise_stage, stage)
    |> Map.put(:next_action, position_action(pos, stage, retired?, paused?))
    |> Map.put_new(:funding_needed_raw, nil)
    |> Map.put(:buyback_available, false)
    |> Map.put(:executable, false)
  end

  defp position_stage(venue, expiry_s, deadline_s, now_s, paused?, _fallback)
       when is_integer(expiry_s) and is_integer(deadline_s) and
              venue in ["greek", "covered_calls_v2"] do
    Math.exercise_boundary(venue, expiry_s, deadline_s, now_s, paused?).stage
  end

  defp position_stage(_venue, _exp, _dl, _now, _paused?, fallback), do: fallback || :unknown

  defp position_action(%{role: "writer"}, _stage, _, _), do: "settle_or_redeem"

  defp position_action(%{role: role}, _stage, _, _) when role in ["seller", "bidder"],
    do: "inspect"

  defp position_action(%{chain_time_s: t, role: "holder"}, stage, _, paused?) when is_integer(t),
    do: next_action_for(stage, false, paused?)

  defp position_action(_, stage, retired?, paused?), do: next_action_for(stage, retired?, paused?)

  defp next_action_for(_stage, true, _paused?), do: "settle_or_redeem"
  defp next_action_for(:exercise, false, true), do: "wait_for_unpause"
  defp next_action_for(:exercise, false, false), do: "exercise"
  defp next_action_for(:closed, false, _paused?), do: "settle_or_claim"
  defp next_action_for(:before_expiry, false, _paused?), do: "hold"
  defp next_action_for(_stage, false, _paused?), do: "inspect"

  defp build_deadline_warnings(positions, now_s) do
    for pos <- positions,
        dl = Map.get(pos, :exercise_deadline_s),
        is_integer(dl),
        pos[:role] not in ["writer", "seller", "bidder", "receipt"],
        (pos[:long_balance_raw] || pos[:balance_raw]) != "0",
        warning = deadline_warning(pos, dl, pos[:chain_time_s] || now_s),
        not is_nil(warning) do
      Map.merge(
        warning,
        Map.take(pos, [
          :underlying_symbol,
          :underlying_decimals,
          :option_type,
          :paused,
          :funding_needed_raw,
          :role
        ])
      )
    end
  end

  defp deadline_warning(pos, dl, now_s) do
    cond do
      pos.exercise_stage != :closed and dl - now_s <= @deadline_warn_s ->
        %{
          position_id: Map.get(pos, :id),
          venue: Map.get(pos, :venue),
          kind: "deadline_approaching",
          deadline_s: dl,
          seconds_remaining: dl - now_s,
          message: "Exercise deadline is within 48 hours."
        }

      pos.exercise_stage == :closed and now_s - dl <= @recently_lapsed_s ->
        %{
          position_id: Map.get(pos, :id),
          venue: Map.get(pos, :venue),
          kind: "recently_lapsed",
          deadline_s: dl,
          seconds_since_deadline: now_s - dl,
          message: "Exercise deadline has passed."
        }

      true ->
        nil
    end
  end

  defp classify_venue({:ok, data}) do
    %{
      status: Map.get(data, :status, "ok"),
      data: data,
      source_time: Map.get(data, :source_time),
      partial: Map.get(data, :partial, false)
    }
  end

  defp classify_venue({:disabled, data}),
    do: %{status: "disabled", data: data, source_time: nil, partial: false}

  defp classify_venue({:error, _reason}),
    do: %{status: "unavailable", data: nil, source_time: nil, partial: false}

  defp classify_venue(:skipped),
    do: %{status: "skipped", data: nil, source_time: nil, partial: false}

  defp all_failed?(infos) do
    attempted = Enum.reject(infos, &(&1.status in ["skipped", "disabled"]))
    attempted != [] and Enum.all?(attempted, &(&1.status == "unavailable"))
  end

  defp venue_partial?(%{status: "unavailable"}), do: true
  defp venue_partial?(%{status: "partial"}), do: true
  defp venue_partial?(%{partial: true}), do: true
  defp venue_partial?(_info), do: false

  defp venue_summary(info), do: %{status: info.status, source_time: info.source_time}

  defp collect_market_reasons(v2, greek, incomplete_reasons) do
    v2_r = if v2.status == "unavailable", do: ["source_unavailable"], else: []
    greek_r = if greek.status == "unavailable", do: ["source_unavailable"], else: []
    v2_r ++ greek_r ++ incomplete_reasons
  end

  defp incomplete_warnings(reasons, v2, greek) do
    w1 = if v2.status == "unavailable", do: ["CoveredCallsV2 data is unavailable."], else: []
    w2 = if greek.status == "unavailable", do: ["Greek data is unavailable."], else: []
    w3 = if reasons == [], do: [], else: ["Some Greek market data is missing."]
    w1 ++ w2 ++ w3
  end

  defp validate_chain_id(nil), do: {:ok, Config.base_chain_id()}
  defp validate_chain_id(8453), do: {:ok, 8453}
  defp validate_chain_id("8453"), do: {:ok, 8453}

  defp validate_chain_id(_other) do
    {:error,
     refused(422, "unsupported_chain", "Only Base (chain 8453) is supported.", field: "chain_id")}
  end

  defp validate_optional_side(nil), do: {:ok, nil}
  defp validate_optional_side(""), do: {:ok, nil}

  defp validate_optional_side(side) when is_binary(side) do
    case String.downcase(side) do
      val when val in ["call", "put"] -> {:ok, val}
      _other -> {:error, invalid_field("side", "Side must be call or put.")}
    end
  end

  defp validate_optional_side(_other),
    do: {:error, invalid_field("side", "Side must be call or put.")}

  defp validate_venue(nil), do: {:ok, "all"}
  defp validate_venue(""), do: {:ok, "all"}
  defp validate_venue(v) when v in ["all", "greek", "covered_calls_v2"], do: {:ok, v}

  defp validate_venue(_other),
    do: {:error, invalid_field("venue", "Venue must be all, greek, or covered_calls_v2.")}

  defp validate_optional_venue(nil), do: {:ok, nil}
  defp validate_optional_venue(""), do: {:ok, nil}
  defp validate_optional_venue(v), do: validate_venue(v)

  defp validate_limit(nil), do: {:ok, @default_limit}
  defp validate_limit(val) when is_integer(val) and val in 1..@max_limit, do: {:ok, val}

  defp validate_limit(val) when is_binary(val) do
    case Integer.parse(val) do
      {num, ""} when num in 1..@max_limit -> {:ok, num}
      _other -> {:error, invalid_field("limit", "Limit must be between 1 and 200.")}
    end
  end

  defp validate_limit(_other),
    do: {:error, invalid_field("limit", "Limit must be between 1 and 200.")}

  defp validate_bool(nil, default, _field), do: {:ok, default}
  defp validate_bool(val, _default, _field) when is_boolean(val), do: {:ok, val}
  defp validate_bool("true", _default, _field), do: {:ok, true}
  defp validate_bool("false", _default, _field), do: {:ok, false}

  defp validate_bool(_other, _default, field),
    do: {:error, invalid_field(field, "#{field} must be a boolean.")}

  defp validate_optional_address(nil, _field), do: {:ok, nil}
  defp validate_optional_address("", _field), do: {:ok, nil}

  defp validate_optional_address(val, field) do
    case Config.normalize_address(val) do
      {:ok, addr} -> {:ok, addr}
      :error -> {:error, invalid_field(field, "#{field} must be a valid 0x address.")}
    end
  end

  defp validate_optional_non_neg_int(nil, _field), do: {:ok, nil}
  defp validate_optional_non_neg_int("", _field), do: {:ok, nil}

  defp validate_optional_non_neg_int(val, _field) when is_integer(val) and val >= 0,
    do: {:ok, val}

  defp validate_optional_non_neg_int(val, field) when is_binary(val) do
    case Integer.parse(val) do
      {num, ""} when num >= 0 -> {:ok, num}
      _other -> {:error, invalid_field(field, "#{field} must be a non-negative integer.")}
    end
  end

  defp validate_optional_non_neg_int(_other, field),
    do: {:error, invalid_field(field, "#{field} must be a non-negative integer.")}

  defp validate_optional_range(nil, _range, _field), do: {:ok, nil}

  defp validate_optional_range(val, range, field) do
    case validate_optional_non_neg_int(val, field) do
      {:ok, num} when is_integer(num) ->
        if num in range,
          do: {:ok, num},
          else: {:error, invalid_field(field, "#{field} is out of allowed range.")}

      other ->
        other
    end
  end

  defp validate_deadline_order(exp, dl) when is_integer(exp) and is_integer(dl) and dl < exp,
    do: {:error, invalid_field("exercise_deadline_s", "Deadline cannot precede expiry.")}

  defp validate_deadline_order(_exp, _dl), do: :ok

  defp validate_intent(intent) when intent in ["sell_covered_call", "sell_cash_secured_put"],
    do: {:ok, intent}

  defp validate_intent(_other) do
    {:error,
     invalid_field("intent", "Intent must be sell_covered_call or sell_cash_secured_put.")}
  end

  defp validate_required_string(val, _field) when is_binary(val) and val != "", do: {:ok, val}

  defp validate_required_string(_val, field),
    do: {:error, invalid_field(field, "#{field} is required.")}

  defp validate_optional_decimal(nil, _field), do: {:ok, nil}
  defp validate_optional_decimal("", _field), do: {:ok, nil}

  defp validate_optional_decimal(val, field) do
    case Math.parse_decimal_rat(val) do
      {:ok, _rat} -> {:ok, val}
      :error -> {:error, invalid_field(field, "#{field} must be a valid base-10 decimal.")}
    end
  end

  defp validate_optional_multiplier(nil), do: {:ok, @default_multiplier}
  defp validate_optional_multiplier(""), do: {:ok, @default_multiplier}

  defp validate_optional_multiplier(val) when is_binary(val) do
    case Math.parse_decimal_rat(val) do
      {:ok, {num, _den}} when num > 0 -> {:ok, val}
      _other -> {:error, invalid_field("multiplier", "Multiplier must be positive.")}
    end
  end

  defp validate_optional_multiplier(_other),
    do: {:error, invalid_field("multiplier", "Multiplier must be positive.")}

  defp parse_positive(str, decimals, field) do
    case Math.parse_positive_decimal_raw(str, decimals) do
      {:ok, val} -> {:ok, val}
      :error -> {:error, invalid_field(field, "#{field} must be a positive base-10 decimal.")}
    end
  end

  defp encode_strike(option_type, strike_str) do
    case Math.encode_strike_raw(option_type, strike_str) do
      {:ok, raw} -> {:ok, raw}
      :error -> {:error, invalid_field("strike_usdc_per_underlying", "Invalid strike encoding.")}
    end
  end

  defp decode_cursor(nil), do: {:ok, 0}
  defp decode_cursor(""), do: {:ok, 0}

  defp decode_cursor(cursor) when is_binary(cursor) do
    with {:ok, raw} <- Base.url_decode64(cursor, padding: false),
         {offset, ""} when offset >= 0 <- Integer.parse(raw) do
      {:ok, offset}
    else
      _invalid -> {:error, invalid_field("cursor", "Invalid pagination cursor.")}
    end
  end

  defp decode_cursor(_other), do: {:error, invalid_field("cursor", "Invalid pagination cursor.")}

  defp encode_cursor(next_offset, total) when next_offset < total,
    do: next_offset |> Integer.to_string() |> Base.url_encode64(padding: false)

  defp encode_cursor(_next_offset, _total), do: nil

  defp drop_forbidden(map) when is_map(map) do
    for {key, val} <- map, to_string(key) not in @forbidden_keys, into: %{} do
      {key, drop_forbidden_val(val)}
    end
  end

  defp drop_forbidden_val(%_struct{} = val), do: val
  defp drop_forbidden_val(val) when is_map(val), do: drop_forbidden(val)
  defp drop_forbidden_val(val) when is_list(val), do: Enum.map(val, &drop_forbidden_val/1)
  defp drop_forbidden_val(val), do: val

  defp assert_clean_preview!(map) do
    if contains_forbidden?(map, @forbidden_preview_keys) do
      raise "Forbidden execution key found in R1 options preview response"
    else
      map
    end
  end

  defp contains_forbidden?(%_struct{}, _keys), do: false

  defp contains_forbidden?(map, keys) when is_map(map) do
    Enum.any?(map, fn {key, val} ->
      to_string(key) in keys or contains_forbidden?(val, keys)
    end)
  end

  defp contains_forbidden?(list, keys) when is_list(list),
    do: Enum.any?(list, &contains_forbidden?(&1, keys))

  defp contains_forbidden?(_val, _keys), do: false

  defp get_in_data(%{data: data}, key, default) when is_map(data), do: Map.get(data, key, default)
  defp get_in_data(_info, _key, default), do: default

  defp invalid_field(field, message), do: refused(422, "invalid_request", message, field: field)

  defp refused(status, code, message, extra \\ []) do
    Refused.exception(
      status: status,
      code: code,
      message: message,
      hint: Keyword.get(extra, :hint),
      error_field: Keyword.get(extra, :field),
      retryable: Keyword.get(extra, :retryable, false),
      source_time: Keyword.get(extra, :source_time)
    )
  end

  defp iso_now(now_s), do: now_s |> DateTime.from_unix!() |> DateTime.to_iso8601()
  defp int_to_string(nil), do: nil
  defp int_to_string(val) when is_integer(val), do: Integer.to_string(val)
  defp downcase_safe(val) when is_binary(val), do: String.downcase(val)
  defp downcase_safe(_val), do: nil
end
