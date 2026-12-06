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
    input = Map.new(@fields, &{&1, Map.get(params, &1, Map.get(params, "#{&1}"))})
    goal = input.goal

    with true <- Enum.all?(Map.keys(params), &(&1 in @allowed_keys)) or {:error, :invalid_request},
         true <- goal in @goals or {:error, :unknown_goal},
         :ok <- validate_goal_fields(input, params),
         {:ok, slip} <- integer_in(input.slippage_bps, 1..1000, 50, :invalid_slippage),
         {:ok, chain} <- Catalog.normalize_filter(input.chain),
         {:ok, res} <- build(goal, %{input | slippage_bps: slip, chain: chain}) do
      {:ok,
       Map.merge(res, %{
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
      Enum.all?(@fields, &(not (Map.has_key?(params, &1) and Map.has_key?(params, "#{&1}"))))

    if unique? and Enum.all?(input, fn {k, v} -> is_nil(v) or k in allowed end),
      do: :ok,
      else: {:error, :invalid_request}
  end

  defp build("optimize_yield", inp) do
    prods = Enum.filter(EarnCatalog.products(), &(&1.asset in ["USDC", "USDG"]))

    with {:ok, amt, units} <- amount(inp.amount, 6),
         :ok <- earn_units(units),
         {:ok, base} <- integer_in(inp.current_apy_bps, 0..1_000_000, nil, :invalid_rate),
         {:ok, gas} <- gas_units(inp.gas_usd),
         {:ok, rates} <- observations(inp.vault_apys, prods),
         {:ok, elig} <- eligible_products(prods, inp),
         {:ok, cur} <- current_product(elig, inp.current_product),
         :ok <- consistent_baseline(cur, rates, base) do
      base = base || rates[inp.current_product]
      rates = if cur && base, do: Map.put(rates, cur.id, base), else: rates
      rows = for p <- elig, same_funding?(p, cur), do: yield_row(p, cur, rates, base, units, gas)
      {dec, tgt} = select_yield(rows)

      {:ok,
       %{
         amount: amt,
         comparison: %{
           candidates: rows,
           decision: dec,
           current_product: inp.current_product,
           breakeven_assumption:
             "Whole days rounded up, assuming the settlement stablecoin is worth one USD and the observed rate difference persists.",
           selected: tgt,
           current_apy_bps: base,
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
           ] ++ migration_steps(dec, cur, tgt, units)
       }}
    end
  end

  defp build("idle_cash_to_tbill_sgov", inp) do
    choice = inp.preference || "sgov"

    with true <- inp.chain in [:all, :robinhood] or {:error, :unknown_chain},
         true <- inp.asset in [nil, "USDG"] or {:error, :unknown_asset},
         true <- choice in ["sgov", "steakhouse"] or {:error, :invalid_preference},
         {:ok, amt, units} <- amount(inp.amount, 6),
         :ok <- if(choice == "steakhouse", do: earn_units(units), else: :ok) do
      steps =
        if choice == "sgov" do
          args = trade_args(:robinhood, "USDG", "SGOV", amt, inp.slippage_bps)

          [
            qstep(args, "Read the live price and minimum output."),
            prep(args, "Only after reviewing a positive minimum and the route's liquidity.")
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
         amount: amt,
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

  defp build("stock_rotation", inp) do
    ch = if inp.chain == :all, do: :robinhood, else: inp.chain

    with {:ok, sell} <- stock(ch, inp.sell),
         {:ok, buy} <- stock(ch, inp.buy),
         true <- sell.address != buy.address or {:error, :same_asset},
         {:ok, amt, _} <- amount(inp.amount, sell.decimals),
         {:ok, res} <- rotation(ch, sell.symbol, buy.symbol, amt, inp.slippage_bps),
         do: {:ok, Map.put(res, :amount, amt)}
  end

  defp build("best_stock_execution", inp) do
    with {:ok, pair} <- shared_pair(inp.symbol),
         {:ok, amt, units} <- amount(inp.amount, 6),
         {:ok, obs} <- ExecutionComparison.compare(inp.execution_quotes, pair, units) do
      base = trade_args(:base, "USDC", pair.base_symbol, amt, inp.slippage_bps)
      rh = trade_args(:robinhood, "USDG", pair.robinhood_symbol, amt, inp.slippage_bps)

      {:ok,
       %{
         amount: amt,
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
               %{symbols: pair.ticker, amount: amt},
               "Read both chains' observations."
             ),
             qstep(base, "Quote the Base issuer's shares against USDC."),
             qstep(rh, "Quote the Robinhood issuer's shares against USDG.")
           ] ++ exec_prepares([base, rh], obs)
       }}
    end
  end

  defp exec_prepares(_, %{decision: "no_eligible_venue"}), do: []

  defp exec_prepares(routes, %{selected: sel}) do
    for a <- routes, sel in [nil, a.chain] do
      prep(
        a,
        "Only if the refreshed comparison selects #{a.chain}, the issuer is acceptable, and the wallet can fund the spend plus gas. Choose only one venue."
      )
    end
  end

  defp rotation(_, _, _, _, 1), do: {:error, :insufficient_leg_slippage}

  defp rotation(ch, sell, buy, amt, slip) do
    cash = if ch == :base, do: "USDC", else: "USDG"
    b1 = div(slip, 2)
    f1 = trade_args(ch, sell, cash, amt, b1)
    f2 = trade_args(ch, cash, buy, nil, slip - b1) |> Map.delete(:amount)
    qb = %{amount: "First quote's buy.min_amount, in human #{cash}."}
    sb = %{amount: "Confirmed first swap's net #{cash} proceeds, in human #{cash}."}

    {:ok,
     %{
       comparison: %{
         route: [sell, cash, buy],
         slippage_bps: slip,
         leg_slippage_bps: [b1, slip - b1],
         partial_fill:
           "Separate swaps may leave #{cash} in the wallet. Recheck the second venue after the first receipt. On retry resume with the remaining cash and never replay a settled sale. Stop if its guaranteed output falls below the original end-to-end minimum."
       },
       steps: [
         qstep(f1, "Preview the sale and its minimum #{cash} proceeds."),
         Map.put(
           qstep(
             f2,
             "Preview the purchase at the minimum sale proceeds. Record buy.min_amount_units as the end-to-end floor."
           ),
           :bindings,
           qb
         ),
         prep(f1, "Only after both quotes and their combined floor have been reviewed."),
         Map.put(
           qstep(
             f2,
             "Requote with the exact attributable #{cash} received after the first swap succeeds."
           ),
           :bindings,
           sb
         ),
         Map.put(
           prep(
             f2,
             "Only if the fresh minimum output still meets the original end-to-end floor."
           ),
           :bindings,
           sb
         )
       ]
     }}
  end

  defp stock(ch, id) when is_binary(id) do
    ids = if ch == :base, do: [id, String.trim(id) <> "c"], else: [id]

    found =
      Enum.find_value(ids, fn cand ->
        case Catalog.find_asset(ch, cand) do
          {:ok, %{category: "stock"} = a} -> a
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
      p -> {:ok, p}
    end
  end

  defp shared_pair(_), do: {:error, :unknown_asset}

  defp eligible_products(prods, inp) do
    cid = %{all: nil, base: 8453, robinhood: 4663}[inp.chain]

    case Enum.filter(prods, &(inp.asset in [nil, &1.asset] and cid in [nil, &1.chain_id])) do
      [] -> {:error, :unknown_asset}
      elig -> {:ok, elig}
    end
  end

  defp current_product(_, nil), do: {:ok, nil}

  defp current_product(elig, id) do
    case Enum.find(elig, &(&1.id == id)) do
      nil -> {:error, :invalid_current_product}
      cur -> {:ok, cur}
    end
  end

  defp consistent_baseline(nil, _, _), do: :ok

  defp consistent_baseline(cur, rates, base),
    do:
      if(is_integer(base) and rates[cur.id] not in [nil, base],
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

  defp observations(json, prods) when is_binary(json) and byte_size(json) <= 8192 do
    case Jason.decode(json) do
      {:ok, %{} = rates} -> observations(rates, prods)
      _ -> {:error, :invalid_rates}
    end
  end

  defp observations(rates, prods) when is_map(rates) do
    ids = MapSet.new(prods, & &1.id)

    if Enum.all?(rates, fn {id, r} ->
         MapSet.member?(ids, id) and is_integer(r) and r in 0..1_000_000
       end),
       do: {:ok, rates},
       else: {:error, :invalid_rates}
  end

  defp observations(_, _), do: {:error, :invalid_rates}

  defp yield_row(p, cur, rates, base, principal, gas) do
    rate = rates[p.id]
    up = if is_integer(rate) and is_integer(base), do: rate - base

    be =
      if is_integer(up) and up > 0 and is_integer(gas),
        do: div(gas * 365 * 10_000 + principal * up - 1, principal * up)

    %{
      product: p.id,
      chain_id: p.chain_id,
      asset: p.asset,
      protocol: p.protocol,
      observed_apy_bps: rate,
      uplift_bps: up,
      gas_breakeven_days: be,
      risk_delta: risk_delta(p, cur),
      risks: EarnCatalog.risks(p)
    }
  end

  defp select_yield(rows) do
    if Enum.all?(rows, &is_integer(&1.uplift_bps)) and match?([_], Enum.uniq_by(rows, & &1.asset)) do
      case Enum.min_by(rows, &{-&1.uplift_bps, &1.product}) do
        %{uplift_bps: u, product: p} when u > 0 -> {"verify_candidate", p}
        _ -> {"hold", nil}
      end
    else
      {"compare_live", nil}
    end
  end

  defp migration_steps("hold", _, _, _), do: []
  defp migration_steps(_, nil, tgt, u), do: deposit_steps(tgt, u)

  defp migration_steps(_, cur, tgt, u) do
    args = %{kind: "withdraw", product: cur.id, amount: u}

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
    ] ++ deposit_steps(tgt, u)
  end

  defp deposit_steps(prod, u) do
    args =
      if prod,
        do: %{kind: "deposit", amount: u, product: prod},
        else: %{kind: "deposit", amount: u}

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

    if prod,
      do: calls,
      else:
        Enum.map(
          calls,
          &Map.put(&1, :bindings, %{product: "Chosen eligible product id from earn_products."})
        )
  end

  defp qstep(args, cond_text), do: step("autolaunch_trade_quote", args, cond_text)
  defp prep(args, cond_text), do: step("autolaunch_trade_prepare", args, cond_text)

  defp step(tool, args, cond_text),
    do: %{
      tool: tool,
      webmcp: Map.get(@browser_tools, tool, tool),
      arguments: args,
      condition: cond_text
    }

  defp trade_args(ch, sell, buy, amt, slip),
    do: %{chain: "#{ch}", sell: sell, buy: buy, amount: amt, slippage_bps: slip}

  defp amount(raw, dec) when is_binary(raw) and byte_size(raw) <= 100 do
    case Amount.entry(raw, dec) do
      {:valid, u} -> {:ok, Amount.text(u, dec), u}
      _ -> {:error, :invalid_amount}
    end
  end

  defp amount(_, _), do: {:error, :invalid_amount}
  def gas_units(nil), do: {:ok, nil}

  def gas_units(t) when is_binary(t) and byte_size(t) <= 100 do
    case Amount.entry(t, 6) do
      {:valid, u} -> {:ok, u}
      {:invalid, :zero} -> {:ok, 0}
      _ -> {:error, :invalid_gas}
    end
  end

  def gas_units(_), do: {:error, :invalid_gas}
  defp integer_in(nil, _, def_v, _), do: {:ok, def_v}

  defp integer_in(t, r, def_v, err) when is_binary(t) and byte_size(t) <= 10 do
    case Integer.parse(t) do
      {v, ""} -> integer_in(v, r, def_v, err)
      _ -> {:error, err}
    end
  end

  defp integer_in(v, r, _, err),
    do: if(is_integer(v) and v in r, do: {:ok, v}, else: {:error, err})
end

defmodule Regents.Autolaunch.Trade.ExecutionComparison do
  @moduledoc false
  alias Regents.Autolaunch.Earn.Amount
  alias Regents.Autolaunch.Trade.{Catalog, Strategy}

  @chains ["base", "robinhood"]
  @quote_fields ~w(symbol amount min_shares gas_usd timestamp funded)

  def compare(nil, _, _), do: {:ok, %{selected: nil, decision: "compare_live", venues: []}}

  def compare(json, pair, notional) when is_binary(json) and byte_size(json) <= 8192 do
    case Jason.decode(json) do
      {:ok, %{} = data} -> compare(data, pair, notional)
      _ -> {:error, :invalid_execution_quotes}
    end
  end

  def compare(%{"as_of" => now} = data, pair, notional) when is_integer(now) and now > 0 do
    with true <- Enum.all?(Map.keys(data), &(&1 in ["as_of" | @chains])),
         {:ok, b} <- venue(:base, pair.base_symbol, data["base"], notional, now),
         {:ok, r} <- venue(:robinhood, pair.robinhood_symbol, data["robinhood"], notional, now) do
      {dec, win} = choose(b, r)

      {:ok,
       %{
         as_of: now,
         decision: dec,
         selected: win,
         venues: Enum.map([b, r], &Map.drop(&1, [:cost, :shares, :scale]))
       }}
    else
      _ -> {:error, :invalid_execution_quotes}
    end
  end

  def compare(_, _, _), do: {:error, :invalid_execution_quotes}
  defp venue(ch, sym, nil, _, _), do: {:ok, %{chain: "#{ch}", symbol: sym, status: "missing"}}

  defp venue(
         ch,
         sym,
         %{"symbol" => sym, "timestamp" => at, "funded" => funded} = q,
         notional,
         now
       )
       when is_integer(at) and at > 0 and is_boolean(funded) do
    with true <- Enum.all?(Map.keys(q), &(&1 in @quote_fields)),
         {:ok, asset} <- Catalog.find_asset(ch, sym),
         {:valid, ^notional} <- units(q["amount"], 6),
         {:valid, sh} <- units(q["min_shares"], asset.decimals),
         true <- is_binary(q["gas_usd"]),
         {:ok, gas} <- Strategy.gas_units(q["gas_usd"]) do
      cost = notional + gas
      scale = 10 ** asset.decimals
      price = div(cost * scale * 10 ** 12, sh)

      {:ok,
       %{
         chain: "#{ch}",
         symbol: sym,
         timestamp: at,
         status: eligibility(at, now, funded),
         estimated_gas_usd: Amount.text(gas, 6),
         min_shares: Amount.text(sh, asset.decimals),
         total_cost_usd: Amount.text(cost, 6),
         usd_per_min_share: Amount.text(price, 18),
         cost: cost,
         shares: sh,
         scale: scale
       }}
    else
      _ -> {:error, :invalid_execution_quotes}
    end
  end

  defp venue(_, _, _, _, _), do: {:error, :invalid_execution_quotes}
  defp eligibility(at, now, _) when at > now or now - at > 120, do: "stale"
  defp eligibility(_, _, false), do: "unfunded"
  defp eligibility(_, _, true), do: "eligible"

  defp choose(%{status: "eligible"} = a, %{status: "eligible"} = b) do
    {l, r} = {a.cost * a.scale * b.shares, b.cost * b.scale * a.shares}

    cond do
      l < r -> {"lower_total_cost", a.chain}
      r < l -> {"lower_total_cost", b.chain}
      true -> {"parity", nil}
    end
  end

  defp choose(%{status: "eligible", chain: c}, _), do: {"only_eligible_venue", c}
  defp choose(_, %{status: "eligible", chain: c}), do: {"only_eligible_venue", c}
  defp choose(_, _), do: {"no_eligible_venue", nil}
  defp units(t, dec) when is_binary(t) and byte_size(t) <= 100, do: Amount.entry(t, dec)
  defp units(_, _), do: :invalid
end
