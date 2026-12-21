defmodule Regents.Autolaunch.Options.Adapters.V2 do
  @moduledoc false

  alias Regents.Autolaunch.CoveredCalls
  alias Regents.Autolaunch.CoveredCalls.{Answer, Chain, Deployment, Terms}
  alias Regents.Autolaunch.Options.{Config, Math}
  alias Regents.BoundedTask

  @manage_url "/autolaunch/stock/covered-call"
  @default_multiplier "1000000000000000000"
  @usdc_decimals 6
  @read_timeout 15_000

  def normalize_book(book, now_s \\ System.system_time(:second)) when is_map(book) do
    raw = Config.stringify_keys(book)
    ctx = build_book_context(raw, now_s)
    listings = raw |> Map.get("listings", []) |> Enum.map(&normalize_offer(&1, "listing", ctx))
    bids = raw |> Map.get("bids", []) |> Enum.map(&normalize_offer(&1, "bid", ctx))
    offers = listings ++ bids

    %{
      venue: "covered_calls_v2",
      symbol: ctx.symbol,
      underlying: ctx.underlying,
      chain_id: ctx.chain_id,
      contract: ctx.contract,
      decimals: ctx.decimals,
      unit: raw_string(ctx.unit),
      multiplier: raw_string(raw["multiplier"]),
      multiplier_change_at: to_int(raw["multiplier_change_at"]),
      expiries: raw["expiries"] || [],
      series: group_series(offers),
      offers: offers,
      listings_total: to_int(raw["listings_total"]) || length(listings),
      bids_total: to_int(raw["bids_total"]) || length(bids),
      reference_price: raw["reference_price"],
      block: to_int(raw["block"]),
      stale: ctx.stale?,
      source_time: ctx.source_time,
      read_at_s: ctx.read_at_s
    }
  end

  def stock_exposure(%{stale: false} = book, amount) do
    case to_int(book.multiplier) do
      wad when is_integer(wad) and wad > 0 ->
        %{
          contract: book.contract,
          multiplier: book.multiplier,
          multiplier_change_at: book.multiplier_change_at,
          shares_raw: raw_string(Chain.shares(amount, wad)),
          source_time: book.source_time
        }

      _ ->
        nil
    end
  end

  def stock_exposure(_book, _amount), do: nil

  defp build_book_context(raw, now_s) do
    market = raw["market"] || %{}
    unit = to_int(raw["unit"])
    read_at = raw["read_at"]
    read_at_s = to_unix(read_at) || to_int(raw["now"])

    %{
      symbol: raw["symbol"] || market["symbol"],
      chain_id: to_int(market["chain_id"]) || Config.base_chain_id(),
      underlying: Config.downcase_address(market["stock"]),
      contract: Config.downcase_address(market["contract"]),
      unit: unit,
      decimals: unit_to_decimals(unit),
      multiplier: raw_string(raw["multiplier"]) || @default_multiplier,
      quote_asset: Config.usdc_address(),
      read_at_s: read_at_s,
      stale?: is_nil(read_at_s) or now_s - read_at_s >= Config.native_max_age_s(),
      source_time: to_iso(read_at),
      window_s: Terms.exercise_window(),
      fee_bps: Terms.fee_bps()
    }
  end

  def load_markets(opts \\ []) do
    now_s = Keyword.get(opts, :now_s, System.system_time(:second))

    cond do
      Keyword.has_key?(opts, :native_books) ->
        handle_books_input(Keyword.get(opts, :native_books), now_s)

      Keyword.has_key?(opts, :native_reader) ->
        invoke_reader(Keyword.get(opts, :native_reader), opts) |> handle_books_input(now_s)

      true ->
        load_live_markets(now_s)
    end
  end

  def load_positions(actor, opts \\ []) do
    now_s = Keyword.get(opts, :now_s, System.system_time(:second))

    if Keyword.has_key?(opts, :native_positions_reader) do
      opts
      |> Keyword.get(:native_positions_reader)
      |> invoke_positions_reader(actor, opts)
      |> handle_positions_input(now_s)
    else
      load_live_positions(actor, opts[:verified_wallet], now_s)
    end
  end

  defp load_live_markets(now_s) do
    case Deployment.current() do
      {:ok, %{markets: []}} ->
        {:ok, assemble_books([], false)}

      {:ok, %{markets: markets}} ->
        results =
          read_concurrently(markets, &CoveredCalls.covered_call_book(&1.symbol, actor: nil))

        collect_book_results(results, now_s)

      {:error, _disabled} ->
        {:disabled, disabled_markets()}
    end
  end

  defp load_live_positions(actor, wallet, now_s) do
    case Deployment.current() do
      {:ok, %{markets: []}} ->
        {:ok, %{positions: [], status: "ok", partial: false, source_time: nil}}

      {:ok, %{markets: markets}} ->
        results =
          read_concurrently(
            markets,
            &wallet_positions(&1.symbol, actor, wallet)
          )

        collect_position_results(results, now_s)

      {:error, _disabled} ->
        {:disabled, %{positions: [], status: "disabled", partial: false, source_time: nil}}
    end
  end

  # The R1 action has already resolved the wallet. Ask the existing Ash
  # position read to verify it again and use its exact block for USDC.
  defp wallet_positions(symbol, actor, wallet) do
    with {:ok, raw} <-
           CoveredCalls.read_covered_call_positions(symbol, %{wallet: wallet}, actor: actor),
         {:ok, answer} <- Answer.positions({:ok, raw}) do
      if Enum.any?(answer.holdings, &(&1.held > 0 and &1.exercise_closes_at > answer.now)) do
        {:ok, Map.put(answer, :usdc_balance, usdc_balance(raw))}
      else
        {:ok, answer}
      end
    end
  end

  defp usdc_balance(raw) do
    case Chain.balance(Config.usdc_address(), raw.wallet, raw.block,
           expected_chain_id: Config.base_chain_id()
         ) do
      {:ok, balance} -> balance
      _ -> nil
    end
  end

  defp shortfall(payment, funds) when is_integer(payment) and is_integer(funds),
    do: raw_string(max(payment - funds, 0))

  defp shortfall(_, _), do: nil

  defp handle_books_input({:ok, books}, now_s), do: handle_books_input(books, now_s)
  defp handle_books_input({:error, reason}, _now_s), do: {:error, reason}
  defp handle_books_input(book, now_s) when is_map(book), do: handle_books_input([book], now_s)

  defp handle_books_input(books, now_s) when is_list(books) do
    normalized = Enum.map(books, &normalize_book(&1, now_s))
    {:ok, assemble_books(normalized, false)}
  end

  defp handle_books_input(_other, _now_s), do: {:error, :source_unavailable}

  defp collect_book_results(results, now_s) do
    {ok_books, err_count} =
      Enum.reduce(results, {[], 0}, fn
        {:ok, book}, {acc, errs} -> {[normalize_book(book, now_s) | acc], errs}
        {:error, _reason}, {acc, errs} -> {acc, errs + 1}
      end)

    case ok_books do
      [] -> {:error, :source_unavailable}
      books -> {:ok, assemble_books(Enum.reverse(books), err_count > 0)}
    end
  end

  defp assemble_books(books, partial?) do
    expiries =
      for book <- books, is_binary(book.symbol), into: %{}, do: {book.symbol, book.expiries}

    %{
      series: Enum.flat_map(books, & &1.series),
      offers: Enum.flat_map(books, & &1.offers),
      expiries_by_symbol: expiries,
      books: books,
      status: if(partial?, do: "partial", else: "ok"),
      partial: partial?,
      source_time: Enum.find_value(books, & &1.source_time)
    }
  end

  defp disabled_markets do
    %{
      series: [],
      offers: [],
      expiries_by_symbol: %{},
      books: [],
      status: "disabled",
      partial: false,
      source_time: nil
    }
  end

  defp normalize_offer(item, kind, ctx) do
    strike_micro = to_int(item["strike_per_token"])
    strike_str = format_micro_usdc(strike_micro)
    expiry_s = to_int(item["expiry"])
    deadline_s = if is_integer(expiry_s), do: expiry_s + ctx.window_s, else: nil
    is_bid = kind == "bid"

    %{
      id: "v2:#{ctx.chain_id}:#{ctx.contract}:#{kind}:#{raw_string(item["id"])}",
      venue: "covered_calls_v2",
      chain_id: ctx.chain_id,
      contract: ctx.contract,
      offer_id: raw_string(item["id"]),
      kind: kind,
      underlying: ctx.underlying,
      underlying_symbol: ctx.symbol,
      underlying_decimals: ctx.decimals,
      collateral: ctx.underlying,
      collateral_decimals: ctx.decimals,
      settlement_asset: ctx.quote_asset,
      settlement_decimals: @usdc_decimals,
      quote_asset: ctx.quote_asset,
      option_type: "call",
      direction: if(is_bid, do: "sell", else: "buy"),
      style: "european",
      delivery_terms: "physical",
      multiplier: ctx.multiplier,
      strike_per_token_raw: raw_string(strike_micro),
      strike_usdc_per_underlying: strike_str,
      strike_raw: encode_call_strike(strike_str),
      premium_per_token_raw: raw_string(item["premium_per_token"]),
      premium_usdc_per_underlying: format_micro_usdc(to_int(item["premium_per_token"])),
      amount_raw: raw_string(item["amount"]),
      filled_raw: raw_string(item["filled"]),
      available_raw: raw_string(item["available"]),
      min_sale_raw: raw_string(item["min_sale"]),
      expiry_s: expiry_s,
      exercise_deadline_s: deadline_s,
      exercise_window_s: ctx.window_s,
      boundary: "exclusive",
      price_kind: if(is_bid, do: "funded_bid", else: "listing"),
      fee_bps: ctx.fee_bps,
      fee_basis: "premium",
      retired: false,
      new_orders_allowed: false,
      stale: ctx.stale?,
      reason: if(ctx.stale?, do: "stale_source", else: nil),
      source: "covered_calls_v2",
      source_time: ctx.source_time,
      manage_url: @manage_url,
      executable: false
    }
  end

  defp group_series(offers) do
    offers
    |> Enum.group_by(&{&1.expiry_s, &1.strike_usdc_per_underlying})
    |> Enum.map(fn {_key, [first | _rest] = group} ->
      bids = Enum.filter(group, &(&1.kind == "bid"))
      listings = Enum.filter(group, &(&1.kind == "listing"))

      %{
        id:
          "v2:series:#{first.chain_id}:#{first.contract}:#{first.expiry_s}:#{first.strike_per_token_raw}",
        venue: "covered_calls_v2",
        chain_id: first.chain_id,
        contract: first.contract,
        underlying: first.underlying,
        underlying_symbol: first.underlying_symbol,
        underlying_decimals: first.underlying_decimals,
        option_type: "call",
        style: "european",
        expiry_s: first.expiry_s,
        exercise_deadline_s: first.exercise_deadline_s,
        exercise_window_s: first.exercise_window_s,
        boundary: "exclusive",
        strike_usdc_per_underlying: first.strike_usdc_per_underlying,
        strike_raw: first.strike_raw,
        bids_count: length(bids),
        listings_count: length(listings),
        price_kind: if(bids == [], do: "listing", else: "funded_bid"),
        fee_bps: first.fee_bps,
        fee_basis: "premium",
        retired: false,
        stale: first.stale,
        source_time: first.source_time,
        manage_url: @manage_url,
        executable: false
      }
    end)
  end

  defp handle_positions_input({:ok, %{positions: list} = map}, _now_s) when is_list(list) do
    {:ok,
     %{
       positions: Enum.map(list, &tag_v2_position/1),
       status: "ok",
       partial: false,
       source_time: Map.get(map, :source_time)
     }}
  end

  defp handle_positions_input({:ok, items}, now_s) when is_list(items) do
    positions = Enum.flat_map(items, &normalize_positions_item(&1, now_s))
    {:ok, %{positions: positions, status: "ok", partial: false, source_time: nil}}
  end

  defp handle_positions_input({:ok, item}, now_s) when is_map(item) do
    {:ok,
     %{
       positions: normalize_positions_item(item, now_s),
       status: "ok",
       partial: false,
       source_time: nil
     }}
  end

  defp handle_positions_input({:error, reason}, _now_s), do: {:error, reason}

  defp handle_positions_input(items, now_s) when is_list(items),
    do: handle_positions_input({:ok, items}, now_s)

  defp handle_positions_input(_other, _now_s), do: {:error, :source_unavailable}

  defp collect_position_results(results, now_s) do
    {ok_items, err_count} =
      Enum.reduce(results, {[], 0}, fn
        {:ok, item}, {acc, errs} -> {[item | acc], errs}
        {:error, _reason}, {acc, errs} -> {acc, errs + 1}
      end)

    case ok_items do
      [] ->
        {:error, :source_unavailable}

      items ->
        ordered = Enum.reverse(items)
        positions = Enum.flat_map(ordered, &normalize_positions_item(&1, now_s))
        source_time = Enum.find_value(ordered, &extract_read_at_iso/1)
        status = if err_count > 0, do: "partial", else: "ok"

        {:ok,
         %{positions: positions, status: status, partial: err_count > 0, source_time: source_time}}
    end
  end

  defp normalize_positions_item(item, _now_s) when is_map(item) do
    raw = Config.stringify_keys(item)

    if is_list(raw["sold"]) or is_list(raw["holdings"]) or is_list(raw["bids"]) do
      expand_market_positions(raw)
    else
      [tag_v2_position(item)]
    end
  end

  defp expand_market_positions(raw) do
    market = raw["market"] || %{}

    ctx = %{
      symbol: raw["symbol"] || market["symbol"],
      chain_id: to_int(market["chain_id"]) || Config.base_chain_id(),
      underlying: Config.downcase_address(market["stock"]),
      contract: Config.downcase_address(market["contract"]),
      source_time: to_iso(raw["read_at"]),
      unit: to_int(raw["unit"]),
      chain_time_s: to_int(raw["now"]),
      usdc_balance: to_int(raw["usdc_balance"]),
      wallet_balance: raw_string(raw["balance"]),
      window_s: Terms.exercise_window()
    }

    sold = Enum.map(raw["sold"] || [], &build_v2_position(&1, "seller", "listing", ctx))
    holdings = Enum.map(raw["holdings"] || [], &build_v2_position(&1, "holder", "holding", ctx))
    bids = Enum.map(raw["bids"] || [], &build_v2_position(&1, "bidder", "bid", ctx))
    sold ++ holdings ++ bids
  end

  defp build_v2_position(entry, role, kind, ctx) do
    exp_s = to_int(entry["expiry"])
    dl_s = to_int(entry["exercise_closes_at"]) || if(is_integer(exp_s), do: exp_s + ctx.window_s)
    id_val = raw_string(entry["id"] || entry["listing_id"])
    payment = exercise_payment(to_int(entry["held"]), to_int(entry["strike_per_token"]), ctx.unit)
    link = if kind == "bid", do: "tab=bid&bid", else: "listing"

    %{
      id: "v2:pos:#{ctx.chain_id}:#{ctx.contract}:#{kind}:#{id_val}",
      venue: "covered_calls_v2",
      chain_id: ctx.chain_id,
      contract: ctx.contract,
      underlying: ctx.underlying,
      underlying_symbol: ctx.symbol,
      option_type: "call",
      role: role,
      kind: kind,
      balance_raw: raw_string(entry["held"] || entry["amount"]),
      wallet_balance_raw: ctx.wallet_balance,
      chain_time_s: ctx.chain_time_s,
      underlying_decimals: if(ctx.unit, do: unit_to_decimals(ctx.unit)),
      exercise_payment_raw: raw_string(payment),
      strike_due_raw: raw_string(entry["strike_due"]),
      filled_raw: raw_string(entry["filled"]),
      claimable_raw: raw_string(entry["claimable"]),
      refundable_raw: raw_string(entry["refundable"]),
      strike_usdc_per_underlying: format_micro_usdc(to_int(entry["strike_per_token"])),
      expiry_s: exp_s,
      exercise_deadline_s: dl_s,
      boundary: "exclusive",
      stage: entry["stage"],
      paused: false,
      retired: false,
      new_orders_allowed: false,
      settlement_only: false,
      funding_needed_raw: shortfall(payment, ctx.usdc_balance),
      manage_url: if(id_val, do: "#{@manage_url}?#{link}=#{id_val}", else: @manage_url),
      source_time: ctx.source_time,
      executable: false
    }
  end

  defp exercise_payment(held, strike, unit)
       when is_integer(held) and is_integer(strike) and is_integer(unit) and unit > 0,
       do: Terms.usdc_for(held, strike, unit)

  defp exercise_payment(_held, _strike, _unit), do: nil

  defp tag_v2_position(pos) when is_map(pos) do
    pos
    |> Map.put(:venue, "covered_calls_v2")
    |> Map.put(:manage_url, @manage_url)
    |> Map.put_new(:boundary, "exclusive")
    |> Map.put_new(:retired, false)
    |> Map.put(:executable, false)
  end

  defp invoke_reader(fun, _opts) when is_function(fun, 0), do: fun.()
  defp invoke_reader(fun, opts) when is_function(fun, 1), do: fun.(opts)
  defp invoke_reader(_other, _opts), do: {:error, :source_unavailable}

  defp invoke_positions_reader(fun, actor, opts) when is_function(fun, 2), do: fun.(actor, opts)
  defp invoke_positions_reader(fun, actor, _opts) when is_function(fun, 1), do: fun.(actor)
  defp invoke_positions_reader(fun, _actor, _opts) when is_function(fun, 0), do: fun.()
  defp invoke_positions_reader(_other, _actor, _opts), do: {:error, :source_unavailable}

  defp read_concurrently(items, fun) do
    items
    |> BoundedTask.async_stream(fun,
      max_concurrency: 8,
      timeout: @read_timeout,
      on_timeout: :kill_task
    )
    |> Enum.map(fn
      {:ok, result} -> result
      {:exit, _reason} -> {:error, :source_unavailable}
    end)
  end

  defp encode_call_strike(nil), do: nil

  defp encode_call_strike(strike_str) do
    case Math.encode_strike_raw(:call, strike_str) do
      {:ok, raw} -> Integer.to_string(raw)
      :error -> nil
    end
  end

  defp format_micro_usdc(val) when is_integer(val) and val >= 0,
    do: Math.format_raw(val, @usdc_decimals)

  defp format_micro_usdc(_val), do: nil

  defp unit_to_decimals(unit) when is_integer(unit) and unit > 0, do: count_tens(unit, 0)
  defp unit_to_decimals(_unit), do: 18

  defp count_tens(1, acc), do: acc
  defp count_tens(n, acc) when rem(n, 10) == 0, do: count_tens(div(n, 10), acc + 1)
  defp count_tens(_n, acc), do: acc

  defp to_unix(%DateTime{} = dt), do: DateTime.to_unix(dt, :second)
  defp to_unix(ts) when is_integer(ts), do: ts

  defp to_unix(ts) when is_binary(ts) do
    case DateTime.from_iso8601(ts) do
      {:ok, dt, _offset} -> DateTime.to_unix(dt, :second)
      _other -> nil
    end
  end

  defp to_unix(_ts), do: nil

  defp to_iso(%DateTime{} = dt), do: DateTime.to_iso8601(dt)
  defp to_iso(ts) when is_binary(ts), do: ts
  defp to_iso(_ts), do: nil

  defp extract_read_at_iso(item),
    do: item |> Config.stringify_keys() |> Map.get("read_at") |> to_iso()

  defp to_int(val) when is_integer(val), do: val

  defp to_int(val) when is_binary(val) do
    case Integer.parse(val) do
      {num, ""} -> num
      _other -> nil
    end
  end

  defp to_int(_val), do: nil

  defp raw_string(nil), do: nil
  defp raw_string(val) when is_binary(val), do: val
  defp raw_string(val) when is_integer(val), do: Integer.to_string(val)
  defp raw_string(_val), do: nil
end
