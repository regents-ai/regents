defmodule Regents.Autolaunch.WalletXray.Advisor do
  @moduledoc false
  alias Regents.Autolaunch.Earn.Answer, as: EarnAnswer
  alias Regents.Autolaunch.Earn.SharedTerms
  alias Regents.Autolaunch.MarketIntelligence
  alias Regents.Chain.Format

  @idle_cash_symbols ~w(USDC USDS DAI USDT WETH ETH EURC cbBTC)

  def evaluate(chain_data) do
    intel_rates = intelligence_earn_rates()
    earn = Enum.map(chain_data.earn, &attach_apy(&1, intel_rates))

    summary =
      build_summary(
        chain_data.spot,
        earn,
        chain_data.aave,
        chain_data.comets,
        chain_data.approvals,
        chain_data.reads
      )

    recommendations =
      build_recommendations(
        chain_data.spot,
        earn,
        chain_data.aave,
        chain_data.approvals,
        chain_data.base_products,
        intel_rates,
        summary
      )

    %{
      summary: summary,
      spot_balances: Enum.map(chain_data.spot, &Map.delete(&1, :usd_dec)),
      earn_positions: Enum.map(earn, &Map.delete(&1, :usd_dec)),
      borrow_positions: %{
        aave_v3: Map.drop(chain_data.aave, [:debt_usd_dec]),
        compound_v3: Enum.map(chain_data.comets, &Map.delete(&1, :usd_dec))
      },
      approvals: chain_data.approvals,
      recommendations: recommendations
    }
  end

  defp attach_apy(row, intel_rates) do
    apy =
      case product_rate_info(row.product_id, intel_rates) do
        %{apy_pct: pct} -> pct
        _ -> nil
      end

    %{row | apy_percent: apy}
  end

  defp build_summary(spot, earn, aave, comets, approvals, reads) do
    v = valuation_completeness(spot, earn, comets, reads)
    reads = Map.merge(reads, %{prices_complete?: v.prices?, comets_priced?: v.comets_priced?})
    incomplete_reads = incomplete_sections(reads)

    spot_usd = sum_usd(spot)
    earn_usd = sum_usd(earn)
    debt_usd = if v.debt?, do: Decimal.add(aave.debt_usd_dec, sum_usd(comets))
    net_worth = if v.totals?, do: spot_usd |> Decimal.add(earn_usd) |> Decimal.sub(debt_usd)
    {active_approvals, unlimited_approvals} = approval_counts(reads.approvals_status, approvals)

    %{
      net_worth_usd: maybe_format_usd(net_worth),
      spot_usd: maybe_format_usd(spot_usd, v.spot?),
      earn_usd: maybe_format_usd(earn_usd, v.earn?),
      debt_usd: maybe_format_usd(debt_usd),
      idle_cash_usd: maybe_format_usd(idle_cash_usd(spot), v.idle_cash?),
      active_approvals: active_approvals,
      unlimited_approvals: unlimited_approvals,
      approvals_status: reads.approvals_status,
      health_factor: aave.health_factor,
      health_status: aave.status,
      totals_complete?: v.totals?,
      incomplete_reads: incomplete_reads,
      warning: completeness_warning(incomplete_reads, reads, v.totals?)
    }
  end

  defp valuation_completeness(spot, earn, comets, reads) do
    spot_priced? = rows_priced?(spot)
    idle_priced? = spot |> Enum.filter(&(&1.symbol in @idle_cash_symbols)) |> rows_priced?()
    earn_priced? = rows_priced?(earn)
    comets_priced? = rows_priced?(comets)

    spot? = reads.spot_complete? and spot_priced?
    earn? = reads.earn_complete? and earn_priced?
    debt? = Enum.all?([not reads.aave_failed?, not reads.comet_failed?, comets_priced?])

    %{
      spot?: spot?,
      idle_cash?: reads.spot_complete? and idle_priced?,
      earn?: earn?,
      debt?: debt?,
      totals?: Enum.all?([spot?, earn?, debt?]),
      prices?: Enum.all?([spot_priced?, earn_priced?, comets_priced?]),
      comets_priced?: comets_priced?
    }
  end

  defp rows_priced?(rows), do: Enum.all?(rows, &(not is_nil(&1.usd_value)))

  defp approval_counts("ok", approvals),
    do: {length(approvals), Enum.count(approvals, & &1.unlimited?)}

  defp approval_counts(_status, _approvals), do: {nil, nil}

  defp maybe_format_usd(nil), do: nil
  defp maybe_format_usd(%Decimal{} = d), do: Format.usd_plain(d)
  defp maybe_format_usd(%Decimal{} = d, true), do: Format.usd_plain(d)
  defp maybe_format_usd(_, false), do: nil

  defp incomplete_sections(reads) do
    [
      {not reads.spot_complete?, "spot"},
      {not reads.earn_complete?, "earn"},
      {reads.aave_failed?, "aave_v3"},
      {reads.comet_failed?, "compound_v3"},
      {reads.approvals_status != "ok", "approvals"},
      {not reads.prices_complete?, "prices"}
    ]
    |> Enum.flat_map(fn
      {true, section} -> [section]
      {false, _} -> []
    end)
  end

  defp completeness_warning([], _reads, _totals_complete?), do: nil

  defp completeness_warning(["prices"], reads, _totals_complete?) do
    effects =
      [
        if(not reads.comets_priced?, do: "Compound III borrow USD value is unpriced"),
        "net worth totals are incomplete"
      ]
      |> Enum.reject(&is_nil/1)
      |> Enum.join("; ")

    "Base USD totals incomplete (missing price quote for one or more nonzero positions): #{effects}."
  end

  defp completeness_warning(sections, reads, totals_complete?) do
    failed_list = Enum.map_join(sections, ", ", &section_label/1)

    effects =
      [
        debt_effect(reads),
        approvals_effect(reads.approvals_status),
        if(not totals_complete?, do: "net worth totals are incomplete")
      ]
      |> Enum.reject(&is_nil/1)
      |> Enum.join("; ")

    "Base scan incomplete (#{failed_list} reads failed): #{effects}."
  end

  defp section_label("spot"), do: "spot balance"
  defp section_label("earn"), do: "Earn vault"
  defp section_label("aave_v3"), do: "Aave V3 debt/health"
  defp section_label("compound_v3"), do: "Compound III borrow"
  defp section_label("approvals"), do: "token allowance"
  defp section_label("prices"), do: "USD price quote"

  defp debt_effect(%{aave_failed?: true}), do: "debt and health factor are unknown"
  defp debt_effect(%{comet_failed?: true}), do: "Compound III borrow debt is unknown"
  defp debt_effect(%{comets_priced?: false}), do: "Compound III borrow USD value is unpriced"
  defp debt_effect(_), do: nil

  defp approvals_effect("unknown"), do: "active approvals are unknown"
  defp approvals_effect("incomplete"), do: "active approvals are incomplete"
  defp approvals_effect(_), do: nil

  defp build_recommendations(spot, earn, aave, approvals, base_products, intel_rates, summary) do
    best_by_asset = best_apy_by_asset(base_products, intel_rates)

    incomplete_recommendations(summary) ++
      health_recommendations(aave) ++
      idle_cash_recommendations(spot, best_by_asset) ++
      rebalance_recommendations(earn, best_by_asset) ++
      approval_recommendations(approvals)
  end

  defp incomplete_recommendations(%{incomplete_reads: []}), do: []

  defp incomplete_recommendations(%{incomplete_reads: ["prices"], warning: warning}) do
    [
      %{
        kind: "incomplete_scan",
        severity: "high",
        title: "Wallet valuation incomplete — missing USD price quote",
        detail: warning,
        action_label: "Rescan wallet",
        action_url: "#wallet-xray"
      }
    ]
  end

  defp incomplete_recommendations(%{warning: warning}) do
    [
      %{
        kind: "incomplete_scan",
        severity: "high",
        title: "Wallet scan incomplete — some Base reads failed",
        detail: warning,
        action_label: "Rescan wallet",
        action_url: "#wallet-xray"
      }
    ]
  end

  defp health_recommendations(%{status: st} = aave) when st in ["at_risk", "watch"] do
    [
      %{
        kind: "health_factor",
        severity: if(st == "at_risk", do: "high", else: "medium"),
        title: "Aave V3 Health Factor is #{aave.health_factor}",
        detail:
          "Debt is $#{aave.debt_usd} against $#{aave.collateral_usd} collateral. Repay debt or supply collateral to raise safety margin.",
        action_label: "Repay on Portfolio",
        action_url: "/autolaunch/portfolio",
        tool: "prepare_aave_repay"
      }
    ]
  end

  defp health_recommendations(_), do: []

  defp idle_cash_recommendations(spot, best_by_asset) do
    spot
    |> Enum.filter(fn row ->
      row.symbol in @idle_cash_symbols and Decimal.gte?(row.usd_dec, Decimal.new(50))
    end)
    |> Enum.flat_map(&idle_cash_candidate(&1, best_by_asset))
    |> Enum.sort_by(fn {_, yearly, _} -> -Decimal.to_float(yearly) end)
    |> Enum.uniq_by(&elem(&1, 0))
    |> Enum.take(2)
    |> Enum.map(&elem(&1, 2))
  end

  defp idle_cash_candidate(%{symbol: sym, usd_dec: usd}, best_by_asset) do
    target_asset = if sym == "ETH", do: "WETH", else: sym

    case Map.get(best_by_asset, target_asset) do
      %{apy_pct: apy} = best when apy > 0.0 ->
        yearly = Decimal.mult(usd, Decimal.from_float(apy / 100.0))
        [{target_asset, yearly, format_idle_recommendation(sym, usd, yearly, best)}]

      _ ->
        []
    end
  end

  defp format_idle_recommendation(sym, usd, yearly, best) do
    %{
      kind: "idle_cash",
      severity: "opportunity",
      title:
        "Idle #{sym} ($#{Format.usd_commas(usd)}) could earn ~#{:erlang.float_to_binary(best.apy_pct, decimals: 2)}% APY",
      detail:
        "Depositing into #{best.market} adds an estimated $#{Format.usd_commas(yearly)}/yr at today's rate.",
      action_label: "Earn yield",
      action_url: "/autolaunch/earn?product=#{best.id}",
      tool: "prepare_earn",
      product_id: best.id
    }
  end

  defp rebalance_recommendations(earn, best_by_asset) do
    Enum.flat_map(earn, &rebalance_row(&1, Map.get(best_by_asset, &1.asset)))
  end

  defp rebalance_row(
         %{apy_percent: cur, usd_value: usd_value} = pos,
         %{id: best_id, apy_pct: best_apy} = best
       )
       when is_number(cur) and is_binary(usd_value) and best_id != pos.product_id and
              best_apy - cur >= 0.50 do
    delta = best_apy - cur
    yearly = Decimal.mult(pos.usd_dec, Decimal.from_float(delta / 100.0))

    [
      %{
        kind: "yield_rebalance",
        severity: "opportunity",
        title:
          "Move #{pos.asset} from #{pos.protocol} to #{best.protocol} (+#{:erlang.float_to_binary(delta, decimals: 2)}% APY)",
        detail:
          "Switching into #{best.market} adds an estimated $#{Format.usd_commas(yearly)}/yr at current rates.",
        action_label: "Compare vaults",
        action_url: "/autolaunch/earn?product=#{best.id}",
        tool: "prepare_earn_rebalance",
        from_product: pos.product_id,
        to_product: best.id
      }
    ]
  end

  defp rebalance_row(_, _), do: []

  defp approval_recommendations(approvals) do
    case Enum.count(approvals, & &1.unlimited?) do
      0 ->
        []

      count ->
        noun = if count == 1, do: "approval", else: "approvals"

        [
          %{
            kind: "approval_hygiene",
            severity: "medium",
            title: "#{count} unlimited Base token #{noun} active",
            detail:
              "Revoke stale unlimited ERC-20 allowances in one signature to reduce contract exposure.",
            action_label: "Review approvals",
            action_url: "#wallet-xray-approvals",
            tool: "autolaunch_prepare_revoke"
          }
        ]
    end
  end

  defp best_apy_by_asset(products, intel_rates) do
    products
    |> Enum.flat_map(&open_product_rate(&1, intel_rates))
    |> Enum.group_by(& &1.asset)
    |> Map.new(fn {asset, list} -> {asset, Enum.max_by(list, & &1.apy_pct)} end)
  end

  defp open_product_rate(p, intel_rates) do
    case product_rate_info(p.id, intel_rates) do
      %{apy_pct: apy, open_for_deposit?: true} when apy > 0.0 ->
        [%{id: p.id, market: p.market, protocol: p.protocol, asset: p.asset, apy_pct: apy}]

      _ ->
        []
    end
  end

  defp product_rate_info(product_id, intel_rates) do
    peek_shared_terms_rate(product_id) || Map.get(intel_rates, product_id)
  end

  defp peek_shared_terms_rate(product_id) do
    case SharedTerms.peek(product_id) do
      {:ok, %{status: :open, rate: rate} = terms} when is_integer(rate) and rate > 0 ->
        parse_shared_terms_apy(rate, terms)

      _ ->
        nil
    end
  rescue
    _ -> nil
  end

  defp parse_shared_terms_apy(rate, terms) do
    case Float.parse(EarnAnswer.yearly_percent(rate)) do
      {v, _} -> %{apy_pct: v, open_for_deposit?: Map.get(terms, :capacity) != :full}
      _ -> nil
    end
  end

  defp intelligence_earn_rates do
    MarketIntelligence.snapshot(live?: false)
    |> Map.get(:earn_leaders, [])
    |> Enum.reduce(%{}, &collect_intel_rate/2)
  rescue
    _ -> %{}
  end

  defp collect_intel_rate(row, acc) do
    with id when is_binary(id) <- row[:id],
         pct when is_number(pct) and pct > 0 <- parse_intel_apy(row) do
      Map.put(acc, id, %{apy_pct: pct, open_for_deposit?: row[:capacity] != 0})
    else
      _ -> acc
    end
  end

  defp parse_intel_apy(row) do
    raw =
      row[:apy_percent] ||
        row[:annual_rate_percent] ||
        get_in(row, [:rate_now, :yearly_percent])

    case raw do
      v when is_float(v) -> v
      v when is_integer(v) -> v * 1.0
      v when is_binary(v) -> parse_float_or_nil(v)
      _ -> nil
    end
  end

  defp parse_float_or_nil(v) do
    case Float.parse(v) do
      {f, _} -> f
      _ -> nil
    end
  end

  defp idle_cash_usd(spot) do
    spot
    |> Enum.filter(&(&1.symbol in @idle_cash_symbols))
    |> sum_usd()
  end

  defp sum_usd(rows) do
    Enum.reduce(rows, Decimal.new(0), fn row, acc -> Decimal.add(acc, row.usd_dec) end)
  end
end
