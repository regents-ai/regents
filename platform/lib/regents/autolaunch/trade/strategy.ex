defmodule Regents.Autolaunch.Trade.Strategy do
  @moduledoc false
  alias RegentChain.BuilderCode
  alias Regents.Autolaunch.Earn.Amount
  alias Regents.Autolaunch.Earn.Catalog, as: EarnCatalog
  alias Regents.Autolaunch.Trade.{Catalog, ExecutionComparison, Spreads}

  @goals ~w(optimize_yield idle_cash_to_tbill_sgov stock_rotation best_stock_execution)
  @fields ~w(goal amount chain sell buy symbol slippage_bps asset preference current_apy_bps gas_usd vault_apys current_product execution_quotes)a
  @allowed_keys @fields ++ Enum.map(@fields, &Atom.to_string/1)
  @goal_fields %{
    "optimize_yield" => ~w(chain asset current_apy_bps gas_usd vault_apys current_product)a,
    "idle_cash_to_tbill_sgov" => ~w(chain asset preference slippage_bps)a,
    "stock_rotation" => ~w(chain sell buy slippage_bps)a,
    "best_stock_execution" => ~w(symbol slippage_bps execution_quotes)a
  }
  @browser_tools %{
    "earn_products" => "autolaunch_earn_products",
    "earn_positions" => "autolaunch_earn_positions",
    "earn_quote" => "autolaunch_earn_quote",
    "prepare_earn" => "autolaunch_earn_prepare"
  }
  @max_safe_integer 9_007_199_254_740_991
  @steakhouse "robinhood-morpho-steakhouse-usdg"

  def goals, do: @goals

  def plan(params) when is_map(params) do
    input = Map.new(@fields, &{&1, Map.get(params, &1, Map.get(params, Atom.to_string(&1)))})
    goal = input.goal

    with true <- Enum.all?(Map.keys(params), &(&1 in @allowed_keys)) or {:error, :invalid_request},
         true <- goal in @goals or {:error, :unknown_goal},
         :ok <- validate_goal_fields(input, params),
         {:ok, slip} <- integer_in(input.slippage_bps, 1..1000, 50, :invalid_slippage),
         {:ok, chain} <- Catalog.normalize_filter(input.chain),
         {:ok, result} <- build(goal, %{input | slippage_bps: slip, chain: chain}) do
      {:ok,
       Map.merge(result, %{
         goal: goal,
         status: "conditional",
         non_custodial: true,
         builder_code: BuilderCode.code(),
         builder_suffix: BuilderCode.suffix(),
         guards: [
           "Stop on missing liquidity, stale quotes, a blocked response, or a wallet or chain mismatch.",
           "Compare the fresh unsigned prepare result to the reviewed quote. Check exact spend, recipients, token addresses and minimum output.",
           "Verify the ERC-8021 Builder Code suffix on every approval and swap or deposit. Only the owner's wallet can authorize and broadcast each transaction."
         ]
       })}
    end
  end

  def plan(_), do: {:error, :invalid_request}

  defp validate_goal_fields(input, params) do
    allowed = [:goal, :amount | @goal_fields[input.goal]]

    unique? =
      Enum.all?(
        @fields,
        &(not (Map.has_key?(params, &1) and Map.has_key?(params, Atom.to_string(&1))))
      )

    if unique? and Enum.all?(input, fn {k, v} -> is_nil(v) or k in allowed end),
      do: :ok,
      else: {:error, :invalid_request}
  end

  defp build("optimize_yield", input) do
    products = Enum.filter(EarnCatalog.products(), &(&1.asset in ["USDC", "USDG"]))

    with {:ok, amount, units} <- amount(input.amount, 6),
         :ok <- earn_units(units),
         {:ok, baseline} <- integer_in(input.current_apy_bps, 0..1_000_000, nil, :invalid_rate),
         {:ok, gas} <- gas_units(input.gas_usd),
         {:ok, rates} <- observations(input.vault_apys, products),
         {:ok, eligible} <- eligible_products(products, input),
         {:ok, current} <- current_product(eligible, input.current_product),
         :ok <- consistent_baseline(current, rates, baseline) do
      baseline = baseline || rates[input.current_product]
      rates = if current && baseline, do: Map.put(rates, current.id, baseline), else: rates

      rows =
        eligible
        |> Enum.filter(&same_funding?(&1, current))
        |> Enum.map(&yield_row(&1, current, rates, baseline, units, gas))

      {decision, target} = select_yield(rows)

      {:ok,
       %{
         amount: amount,
         comparison: %{
           candidates: rows,
           decision: decision,
           current_product: input.current_product,
           breakeven_assumption:
             "Whole days rounded up, assuming the settlement stablecoin is worth one USD and the observed rate difference persists.",
           selected: target,
           current_apy_bps: baseline,
           rate_source:
             "Caller observations. Refresh against earn_products before choosing a vault.",
           risk_delta:
             "Compare withdrawal liquidity, capacity, protocol and curator exposure with the current position. A different chain or asset also changes funding and stablecoin risk.",
           rule:
             "Use open, funded markets with sufficient capacity. When cash is already invested, require positive uplift and a holding period longer than gas breakeven. Include withdrawal costs. Never assume a bridge, a swap or a USD peg."
         },
         steps:
           [
             step(
               "earn_products",
               %{},
               "Read the current rates, liquidity, capacity, block and risks."
             ),
             step(
               "earn_positions",
               %{},
               "Confirm the funded chain, settlement asset and current position."
             )
           ] ++ migration_steps(decision, current, target, units)
       }}
    end
  end

  defp build("idle_cash_to_tbill_sgov", input) do
    choice = input.preference || "sgov"

    with true <- input.chain in [:all, :robinhood] or {:error, :unknown_chain},
         true <- input.asset in [nil, "USDG"] or {:error, :unknown_asset},
         true <- choice in ["sgov", "steakhouse"] or {:error, :invalid_preference},
         {:ok, amount, units} <- amount(input.amount, 6),
         :ok <- if(choice == "steakhouse", do: earn_units(units), else: :ok) do
      steps =
        if choice == "sgov" do
          args = trade_args(:robinhood, "USDG", "SGOV", amount, input.slippage_bps)

          [
            quote_step(args, "Read the live price and minimum output."),
            prepare(args, "Only after reviewing a positive minimum and the route's liquidity.")
          ]
        else
          [
            step(
              "earn_products",
              %{},
              "Verify the Steakhouse USDG vault is open with room for the deposit."
            )
          ] ++
            deposit_steps(@steakhouse, units)
        end

      {:ok,
       %{
         amount: amount,
         comparison: %{
           selected: choice,
           sgov:
             "SGOV is a tokenized short-term Treasury ETF. Compare the quoted spread, token issuer risk and exit liquidity.",
           steakhouse:
             "Steakhouse lends USDG through Morpho. Compare its variable yield, curator and contract risk, and available withdrawals.",
           funding: "Already-held USDG on Robinhood Chain."
         },
         steps: steps
       }}
    end
  end

  defp build("stock_rotation", input) do
    chain = if input.chain == :all, do: :robinhood, else: input.chain

    with {:ok, sell} <- stock(chain, input.sell),
         {:ok, buy} <- stock(chain, input.buy),
         true <- sell.address != buy.address or {:error, :same_asset},
         {:ok, amount, _} <- amount(input.amount, sell.decimals),
         {:ok, result} <- rotation(chain, sell.symbol, buy.symbol, amount, input.slippage_bps),
         do: {:ok, Map.put(result, :amount, amount)}
  end

  defp build("best_stock_execution", input) do
    with {:ok, pair} <- shared_pair(input.symbol),
         {:ok, amount, units} <- amount(input.amount, 6),
         {:ok, obs} <- ExecutionComparison.compare(input.execution_quotes, pair, units) do
      base = trade_args(:base, "USDC", pair.base_symbol, amount, input.slippage_bps)
      rh = trade_args(:robinhood, "USDG", pair.robinhood_symbol, amount, input.slippage_bps)

      {:ok,
       %{
         amount: amount,
         comparison:
           Map.merge(obs, %{
             ticker: pair.ticker,
             rule:
               "Compare total USD spend including gas per guaranteed share for equal stablecoin notionals. Verify USDC/USDG conversion, stock backing and decimals. Omit unavailable or unfunded venues. If costs or backing cannot be compared, report the quotes without naming a winner.",
             liquidity:
               "Compare minimum output at this exact size. A price from a smaller trade does not establish liquidity.",
             availability:
               "Confirm live Base DEX pool liquidity and Robinhood 24/7 route availability at their reported blocks. A spread alone cannot authorize a cross-chain trade."
           }),
         steps:
           [
             step(
               "autolaunch_trade_spreads",
               %{symbols: pair.ticker, amount: amount},
               "Read both chains' observations."
             ),
             quote_step(base, "Quote the Base issuer's shares against USDC."),
             quote_step(rh, "Quote the Robinhood issuer's shares against USDG.")
           ] ++ execution_prepares([base, rh], obs)
       }}
    end
  end

  defp execution_prepares(_routes, %{decision: "no_eligible_venue"}), do: []

  defp execution_prepares(routes, %{selected: selected}) do
    for args <- routes, selected in [nil, args.chain] do
      prepare(
        args,
        "Only if the refreshed comparison selects #{args.chain}, the issuer is acceptable, and the wallet can fund the spend plus gas. Choose only one venue."
      )
    end
  end

  defp rotation(_chain, _sell, _buy, _amount, 1), do: {:error, :insufficient_leg_slippage}

  defp rotation(chain, sell, buy, amount, slip) do
    cash = if chain == :base, do: "USDC", else: "USDG"
    first_bps = div(slip, 2)
    first = trade_args(chain, sell, cash, amount, first_bps)
    second = trade_args(chain, cash, buy, nil, slip - first_bps) |> Map.delete(:amount)
    quote_bind = %{amount: "First quote's buy.min_amount, in human #{cash}."}
    settled_bind = %{amount: "Confirmed first swap's net #{cash} proceeds, in human #{cash}."}

    {:ok,
     %{
       comparison: %{
         route: [sell, cash, buy],
         slippage_bps: slip,
         leg_slippage_bps: [first_bps, slip - first_bps],
         partial_fill:
           "Separate swaps may leave #{cash} in the wallet. Recheck the second venue after the first receipt. On retry resume with the remaining cash and never replay a settled sale. Stop if its guaranteed output falls below the original end-to-end minimum."
       },
       steps: [
         quote_step(first, "Preview the sale and its minimum #{cash} proceeds."),
         Map.put(
           quote_step(
             second,
             "Preview the purchase at the minimum sale proceeds. Record buy.min_amount_units as the end-to-end floor."
           ),
           :bindings,
           quote_bind
         ),
         prepare(first, "Only after both quotes and their combined floor have been reviewed."),
         Map.put(
           quote_step(
             second,
             "Requote with the exact attributable #{cash} received after the first swap succeeds."
           ),
           :bindings,
           settled_bind
         ),
         Map.put(
           prepare(
             second,
             "Only if the fresh minimum output still meets the original end-to-end floor."
           ),
           :bindings,
           settled_bind
         )
       ]
     }}
  end

  defp stock(chain, id) when is_binary(id) do
    ids = if chain == :base, do: [id, String.trim(id) <> "c"], else: [id]

    found =
      Enum.find_value(ids, fn candidate ->
        case Catalog.find_asset(chain, candidate) do
          {:ok, %{category: "stock"} = asset} -> asset
          _ -> nil
        end
      end)

    if found, do: {:ok, found}, else: {:error, :unknown_asset}
  end

  defp stock(_, _), do: {:error, :unknown_asset}

  defp shared_pair(id) when is_binary(id) do
    sym = id |> String.trim() |> String.upcase()

    case Enum.find(
           Spreads.pairs(),
           &(sym in [String.upcase(&1.ticker), String.upcase(&1.base_symbol)])
         ) do
      nil -> {:error, :unknown_asset}
      pair -> {:ok, pair}
    end
  end

  defp shared_pair(_), do: {:error, :unknown_asset}

  defp eligible_products(products, input) do
    cid = %{all: nil, base: 8453, robinhood: 4663}[input.chain]

    case Enum.filter(products, &(input.asset in [nil, &1.asset] and cid in [nil, &1.chain_id])) do
      [] -> {:error, :unknown_asset}
      eligible -> {:ok, eligible}
    end
  end

  defp current_product(_eligible, nil), do: {:ok, nil}

  defp current_product(eligible, id) do
    case Enum.find(eligible, &(&1.id == id)) do
      nil -> {:error, :invalid_current_product}
      current -> {:ok, current}
    end
  end

  defp consistent_baseline(nil, _, _), do: :ok

  defp consistent_baseline(current, rates, baseline),
    do:
      if(is_integer(baseline) and rates[current.id] not in [nil, baseline],
        do: {:error, :invalid_rate},
        else: :ok
      )

  defp earn_units(u) when u <= @max_safe_integer, do: :ok
  defp earn_units(_), do: {:error, :invalid_amount}
  defp same_funding?(_, nil), do: true
  defp same_funding?(p, c), do: p.asset == c.asset and p.chain_id == c.chain_id
  defp risk_delta(_, nil), do: %{baseline: "unknown"}

  defp risk_delta(p, c) do
    %{
      baseline: c.id,
      changes_protocol: p.protocol != c.protocol,
      changes_pool: p.pool != c.pool,
      changes_adapter: EarnCatalog.kind(p) != EarnCatalog.kind(c),
      changes_morpho_vault: p.protocol == "Morpho" and p.id != c.id
    }
  end

  defp observations(nil, _), do: {:ok, %{}}

  defp observations(json, products) when is_binary(json) and byte_size(json) <= 8192 do
    case Jason.decode(json) do
      {:ok, %{} = rates} -> observations(rates, products)
      _ -> {:error, :invalid_rates}
    end
  end

  defp observations(rates, products) when is_map(rates) do
    ids = MapSet.new(products, & &1.id)

    if Enum.all?(rates, fn {id, r} ->
         MapSet.member?(ids, id) and is_integer(r) and r in 0..1_000_000
       end),
       do: {:ok, rates},
       else: {:error, :invalid_rates}
  end

  defp observations(_, _), do: {:error, :invalid_rates}

  defp yield_row(p, current, rates, baseline, principal, gas) do
    rate = rates[p.id]
    uplift = if is_integer(rate) and is_integer(baseline), do: rate - baseline

    breakeven =
      if is_integer(uplift) and uplift > 0 and is_integer(gas),
        do: div(gas * 365 * 10_000 + principal * uplift - 1, principal * uplift)

    %{
      product: p.id,
      chain_id: p.chain_id,
      asset: p.asset,
      protocol: p.protocol,
      observed_apy_bps: rate,
      uplift_bps: uplift,
      gas_breakeven_days: breakeven,
      risk_delta: risk_delta(p, current),
      risks: EarnCatalog.risks(p)
    }
  end

  defp select_yield(rows) do
    comparable? =
      Enum.all?(rows, &is_integer(&1.uplift_bps)) and match?([_], Enum.uniq_by(rows, & &1.asset))

    if comparable? do
      case Enum.min_by(rows, &{-&1.uplift_bps, &1.product}) do
        %{uplift_bps: u, product: p} when u > 0 -> {"verify_candidate", p}
        _ -> {"hold", nil}
      end
    else
      {"compare_live", nil}
    end
  end

  defp migration_steps("hold", _, _, _), do: []
  defp migration_steps(_, nil, target, units), do: deposit_steps(target, units)

  defp migration_steps(_, current, target, units) do
    args = %{kind: "withdraw", product: current.id, amount: units}

    [
      step(
        "earn_quote",
        args,
        "Only after selecting a distinct, funded destination on the same chain with positive net uplift. Verify current position and withdrawable liquidity cover the exact amount."
      ),
      step(
        "prepare_earn",
        args,
        "Only for an unblocked withdrawal quote after reviewing both vaults and gas. Confirm receipt into the owner's wallet before depositing."
      )
    ] ++ deposit_steps(target, units)
  end

  defp deposit_steps(product, units) do
    args =
      if product,
        do: %{kind: "deposit", amount: units, product: product},
        else: %{kind: "deposit", amount: units}

    calls = [
      step(
        "earn_quote",
        args,
        "Only if the principal is already free in the wallet, including a confirmed withdrawal if needed. Check current rate, risk, capacity and gas breakeven."
      ),
      step(
        "prepare_earn",
        args,
        "Only if the same vault's fresh deposit quote is unblocked and its exact amount is funded."
      )
    ]

    if product,
      do: calls,
      else:
        Enum.map(
          calls,
          &Map.put(&1, :bindings, %{product: "Chosen eligible product id from earn_products."})
        )
  end

  defp quote_step(args, cond_text), do: step("autolaunch_trade_quote", args, cond_text)
  defp prepare(args, cond_text), do: step("autolaunch_trade_prepare", args, cond_text)

  defp step(tool, args, cond_text),
    do: %{
      tool: tool,
      webmcp: Map.get(@browser_tools, tool, tool),
      arguments: args,
      condition: cond_text
    }

  defp trade_args(chain, sell, buy, amt, slip),
    do: %{chain: Atom.to_string(chain), sell: sell, buy: buy, amount: amt, slippage_bps: slip}

  defp amount(raw, dec) when is_binary(raw) and byte_size(raw) <= 100 do
    case Amount.entry(raw, dec) do
      {:valid, units} -> {:ok, Amount.text(units, dec), units}
      _ -> {:error, :invalid_amount}
    end
  end

  defp amount(_, _), do: {:error, :invalid_amount}
  defp gas_units(nil), do: {:ok, nil}

  defp gas_units(text) when is_binary(text) and byte_size(text) <= 100 do
    case Amount.entry(text, 6) do
      {:valid, units} -> {:ok, units}
      {:invalid, :zero} -> {:ok, 0}
      _ -> {:error, :invalid_gas}
    end
  end

  defp gas_units(_), do: {:error, :invalid_gas}
  defp integer_in(nil, _range, default, _err), do: {:ok, default}

  defp integer_in(text, range, default, err) when is_binary(text) and byte_size(text) <= 10 do
    case Integer.parse(text) do
      {v, ""} -> integer_in(v, range, default, err)
      _ -> {:error, err}
    end
  end

  defp integer_in(v, range, _default, err),
    do: if(is_integer(v) and v in range, do: {:ok, v}, else: {:error, err})
end

defmodule Regents.Autolaunch.Trade.ExecutionComparison do
  @moduledoc false
  alias Regents.Autolaunch.Earn.Amount
  alias Regents.Autolaunch.Trade.Catalog

  @chains ["base", "robinhood"]
  @quote_fields ~w(symbol amount min_shares gas_usd timestamp funded)

  def compare(nil, _pair, _notional),
    do: {:ok, %{selected: nil, decision: "compare_live", venues: []}}

  def compare(json, pair, notional) when is_binary(json) and byte_size(json) <= 8192 do
    case Jason.decode(json) do
      {:ok, %{} = data} -> compare(data, pair, notional)
      _ -> {:error, :invalid_execution_quotes}
    end
  end

  def compare(%{"as_of" => now} = data, pair, notional) when is_integer(now) and now > 0 do
    with true <- Enum.all?(Map.keys(data), &(&1 in ["as_of" | @chains])),
         {:ok, base} <- venue(:base, pair.base_symbol, data["base"], notional, now),
         {:ok, rh} <- venue(:robinhood, pair.robinhood_symbol, data["robinhood"], notional, now) do
      {decision, winner} = choose(base, rh)

      {:ok,
       %{
         as_of: now,
         decision: decision,
         selected: winner,
         venues: Enum.map([base, rh], &Map.drop(&1, [:cost, :shares, :scale]))
       }}
    else
      _ -> {:error, :invalid_execution_quotes}
    end
  end

  def compare(_bad, _pair, _notional), do: {:error, :invalid_execution_quotes}

  defp venue(chain, symbol, nil, _notional, _now),
    do: {:ok, %{chain: Atom.to_string(chain), symbol: symbol, status: "missing"}}

  defp venue(
         chain,
         symbol,
         %{"symbol" => symbol, "timestamp" => at, "funded" => funded} = quote,
         notional,
         now
       )
       when is_integer(at) and at > 0 and is_boolean(funded) do
    with true <- Enum.all?(Map.keys(quote), &(&1 in @quote_fields)),
         {:ok, asset} <- Catalog.find_asset(chain, symbol),
         {:valid, ^notional} <- units(quote["amount"], 6),
         {:valid, shares} <- units(quote["min_shares"], asset.decimals),
         {:ok, gas} <- gas_units(quote["gas_usd"]) do
      cost = notional + gas
      scale = 10 ** asset.decimals
      price = div(cost * scale * 10 ** 12, shares)

      {:ok,
       %{
         chain: Atom.to_string(chain),
         symbol: symbol,
         timestamp: at,
         status: eligibility(at, now, funded),
         estimated_gas_usd: Amount.text(gas, 6),
         min_shares: Amount.text(shares, asset.decimals),
         total_cost_usd: Amount.text(cost, 6),
         usd_per_min_share: Amount.text(price, 18),
         cost: cost,
         shares: shares,
         scale: scale
       }}
    else
      _ -> {:error, :invalid_execution_quotes}
    end
  end

  defp venue(_chain, _symbol, _quote, _notional, _now), do: {:error, :invalid_execution_quotes}
  defp eligibility(at, now, _funded) when at > now or now - at > 120, do: "stale"
  defp eligibility(_at, _now, false), do: "unfunded"
  defp eligibility(_at, _now, true), do: "eligible"

  defp choose(%{status: "eligible"} = a, %{status: "eligible"} = b) do
    left = a.cost * a.scale * b.shares
    right = b.cost * b.scale * a.shares

    cond do
      left < right -> {"lower_total_cost", a.chain}
      right < left -> {"lower_total_cost", b.chain}
      true -> {"parity", nil}
    end
  end

  defp choose(%{status: "eligible", chain: chain}, _), do: {"only_eligible_venue", chain}
  defp choose(_, %{status: "eligible", chain: chain}), do: {"only_eligible_venue", chain}
  defp choose(_, _), do: {"no_eligible_venue", nil}

  defp units(text, decimals) when is_binary(text) and byte_size(text) <= 100,
    do: Amount.entry(text, decimals)

  defp units(_text, _decimals), do: :invalid

  defp gas_units(text) do
    case units(text, 6) do
      {:valid, units} -> {:ok, units}
      {:invalid, :zero} -> {:ok, 0}
      _ -> :invalid
    end
  end
end
