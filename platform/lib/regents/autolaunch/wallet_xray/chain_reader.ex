defmodule Regents.Autolaunch.WalletXray.ChainReader do
  @moduledoc false
  alias RegentChain.Call
  alias Regents.Autolaunch.Chain.{Abi, DefiCodec, Multicall, Rpc}
  alias Regents.Autolaunch.Earn.Catalog
  alias Regents.Autolaunch.Stocks.MarketData
  alias Regents.Autolaunch.Trade.Catalog, as: TradeCatalog
  alias Regents.Autolaunch.Trade.Quote, as: TradeQuote
  alias Regents.BoundedTask
  alias Regents.Chain.{BaseSpenders, Format}

  @zero_address "0x0000000000000000000000000000000000000000"

  # Verified Base mainnet Chainlink aggregators (8 decimals).
  @chainlink_feeds %{
    eth_usd: "0x71041dddad3595f9ced3dccfbe3d1f4b0a16bb70",
    btc_usd: "0x64c911996d3c6ac71f9b455b1e8e7266bcbd848f",
    usdc_usd: "0x7e860098f58bbfc8648a4311b374b1d669a2bc6b",
    cbeth_usd: "0xd7818272b9e248357d13057aab0b417af31e817d"
  }

  # Verified Base mainnet Aave V3 aToken addresses (via getReserveData on 2026-12-06).
  @aave_usdc_atoken "0x4e65fe4dba92790696d040ac24aa414708f5c0ab"
  @aave_atokens %{
    "0x4200000000000000000000000000000000000006" => "0xd4a0e0b9149bcee3c920d2e00b5de09138fd8bb7",
    "0xcbb7c0000ab88b473b1f5afd9ef808440eed33bf" => "0xbdb9300b7cde636d9cd4aff00f6f009ffbbc8ee6",
    "0x2ae3f1ec7f1f5012cfeab0185bfc7aa3cf0dec22" => "0xcf3d55c10db69f28fd1a75bd73f3d8a2d9c595ad",
    "0xc1cba3fcea344f92d9239c08c0568f6f2f0ee452" => "0x99cbc45ea5bb7ef3a5bc08fb1b7e56bb2442ef0d",
    "0x04c0599ae5a44757c0af6f9ec3b93da8976c150a" => "0x7c307e128efa31f540f2e2d976c995e0b65f51f6",
    "0x60a3e35cc302bfa44cb288bc5a4f316fdb1adb42" => "0x90da57e0a6c0d166bf15764e03b83745dc90025b"
  }

  # Verified Base mainnet Compound III Comet markets.
  @compound_comets [
    {"Compound III USDC", "USDC", 6, "0xb125e6687d4313864e53df431d5425969c15eb2f"},
    {"Compound III WETH", "WETH", 18, "0x46e6b214b524310239732d51387075e0e70970bf"},
    {"Compound III AERO", "AERO", 18, "0x784efeb622244d2348d4f2522f8860b96fbece89"}
  ]

  @approval_tokens ~w(USDC WETH cbBTC cbETH wstETH EURC AERO USDS DAI USDT)
  @chainlink_covered_symbols ~w(USDC USDS sUSDS DAI USDT EURC cbETH ETH WETH wstETH weETH rETH cbBTC tBTC)
  @feed_keys [:eth_usd, :btc_usd, :usdc_usd, :cbeth_usd]

  def read(addr, blk, rpc_opts) do
    base_assets = TradeCatalog.assets(:base)
    base_products = base_earn_products()
    approval_pairs = approval_pairs(base_assets, known_spenders(base_products))
    batch = build_batch(addr, base_assets, base_products, approval_pairs)

    with {:ok, raws} <- Multicall.read(batch.calls, blk, rpc_opts) do
      {:ok, decode_batch(raws, batch, base_assets, base_products, approval_pairs, blk, rpc_opts)}
    end
  end

  defp build_batch(addr, base_assets, base_products, approval_pairs) do
    bal_call = Call.encode("balanceOf(address)", [addr])
    eth_call = DefiCodec.eth_balance_call(addr)
    latest_round = Call.encode("latestRoundData()", [])
    comet_borrow_call = Call.encode("borrowBalanceOf(address)", [addr])

    feed_reads = Enum.map(@feed_keys, &{@chainlink_feeds[&1], latest_round})
    spot_reads = Enum.map(base_assets, &spot_read(&1, eth_call, bal_call))
    earn_reads = Enum.map(base_products, &earn_balance_call(&1, bal_call))

    aave_read = [
      {BaseSpenders.aave_v3_pool(), Call.encode("getUserAccountData(address)", [addr])}
    ]

    comet_reads =
      Enum.map(@compound_comets, fn {_, _, _, comet} -> {comet, comet_borrow_call} end)

    approval_reads =
      Enum.map(approval_pairs, fn {tok, {_label, spender}} ->
        {tok.address, Call.encode("allowance(address,address)", [addr, spender])}
      end)

    %{
      calls: feed_reads ++ spot_reads ++ earn_reads ++ aave_read ++ comet_reads ++ approval_reads,
      counts: {
        length(feed_reads),
        length(spot_reads),
        length(earn_reads),
        length(comet_reads)
      }
    }
  end

  defp spot_read(asset, eth_call, bal_call) do
    if TradeCatalog.native?(asset), do: eth_call, else: {asset.address, bal_call}
  end

  defp decode_batch(raws, batch, base_assets, base_products, approval_pairs, blk, rpc_opts) do
    {feed_n, spot_n, earn_n, comet_n} = batch.counts
    {feed_raws, rest} = Enum.split(raws, feed_n)
    {spot_raws, rest} = Enum.split(rest, spot_n)
    {earn_raws, rest} = Enum.split(rest, earn_n)
    {[aave_raw], rest} = Enum.split(rest, 1)
    {comet_raws, approval_raws} = Enum.split(rest, comet_n)

    {spot_pos, spot_failed} = positive_uint_rows(base_assets, spot_raws)
    {earn_pos, earn_bal_failed} = positive_uint_rows(base_products, earn_raws)
    {comet_pos, comet_failed} = positive_uint_rows(@compound_comets, comet_raws)

    base_prices = decode_prices(@feed_keys, feed_raws)
    unpriced = unpriced_dex_assets(spot_pos, earn_pos, comet_pos, base_assets, base_prices)
    prices = enrich_dex_prices(base_prices, unpriced, blk, rpc_opts)

    spot = format_spot_rows(spot_pos, prices, base_products)
    {earn, earn_conv_failed} = finish_earn_rows(earn_pos, prices, blk, rpc_opts)
    aave = decode_aave(aave_raw)
    comets = Enum.map(comet_pos, fn {comet, debt} -> format_comet_row(comet, debt, prices) end)
    {approvals, approval_failed} = decode_approvals(approval_pairs, approval_raws)

    %{
      base_products: base_products,
      spot: spot,
      earn: earn,
      aave: aave,
      comets: comets,
      approvals: approvals,
      reads: %{
        spot_complete?: spot_failed == 0,
        earn_complete?: earn_bal_failed + earn_conv_failed == 0,
        aave_failed?: aave.status == "unknown",
        comet_failed?: comet_failed > 0,
        approvals_status: approvals_status(approval_failed, length(approval_pairs))
      }
    }
  end

  defp base_earn_products do
    Catalog.products()
    |> Enum.filter(&(&1.chain_id == 8453))
  end

  defp earn_balance_call(%{kind: :aave_v3, asset_address: asset}, bal_call) do
    case aave_atoken(String.downcase(asset)) do
      nil -> {@zero_address, bal_call}
      atoken -> {atoken, bal_call}
    end
  end

  defp earn_balance_call(%{pool: pool}, bal_call), do: {pool, bal_call}

  defp aave_atoken(addr) do
    if addr == String.downcase(Abi.usdc_address()),
      do: @aave_usdc_atoken,
      else: Map.get(@aave_atokens, addr)
  end

  defp known_spenders(base_products) do
    r = TradeCatalog.base_routers()

    routers = [
      {"Uniswap V3 SwapRouter02", r.uniswap_v3_router},
      {"Aerodrome Slipstream", r.aerodrome_cl_router},
      {"Aerodrome Slipstream V3", r.aerodrome_cl_v3_router},
      {"Aerodrome MetaDEX", r.aerodrome_meta_router},
      {"Aerodrome V2 Router", r.aerodrome_v2_router}
    ]

    vaults = Enum.map(base_products, fn p -> {p.market, String.downcase(p.pool)} end)

    (BaseSpenders.ecosystem_spenders() ++ routers ++ vaults)
    |> Enum.uniq_by(&elem(&1, 1))
  end

  defp approval_pairs(base_assets, spenders) do
    tokens = Enum.filter(base_assets, &(&1.symbol in @approval_tokens))
    for tok <- tokens, sp <- spenders, do: {tok, sp}
  end

  defp decode_prices(keys, raws) do
    keys
    |> Enum.zip(raws)
    |> Map.new(fn {k, raw} -> {k, decode_chainlink_price(raw)} end)
  end

  defp decode_chainlink_price(raw) do
    case DefiCodec.words(raw, 5) do
      {:ok, [_, answer, _, _, _]} when answer > 0 ->
        if BaseSpenders.unlimited?(answer),
          do: nil,
          else: Decimal.div(Decimal.new(answer), Decimal.new(100_000_000))

      _ ->
        nil
    end
  end

  defp asset_usd_price(%{symbol: sym, category: "stock"}, prices) do
    MarketData.stock_price(:base, sym) || get_in(prices, [:dex, sym])
  end

  defp asset_usd_price(%{symbol: sym}, prices) when sym in ~w(USDC USDS sUSDS DAI USDT) do
    prices[:usdc_usd] || Decimal.new(1)
  end

  defp asset_usd_price(%{symbol: "EURC"}, prices) do
    if prices[:usdc_usd], do: Decimal.mult(prices[:usdc_usd], Decimal.new("1.08")), else: nil
  end

  defp asset_usd_price(%{symbol: "cbETH"}, prices), do: prices[:cbeth_usd] || prices[:eth_usd]

  defp asset_usd_price(%{symbol: sym}, prices) when sym in ~w(ETH WETH wstETH weETH rETH),
    do: prices[:eth_usd]

  defp asset_usd_price(%{symbol: sym}, prices) when sym in ~w(cbBTC tBTC), do: prices[:btc_usd]
  defp asset_usd_price(%{symbol: sym}, %{dex: dex}) when is_map(dex), do: Map.get(dex, sym)
  defp asset_usd_price(_, _), do: nil

  defp unpriced_dex_assets(spot_pos, earn_pos, comet_pos, base_assets, prices) do
    by_symbol = Map.new(base_assets, &{&1.symbol, &1})

    symbols =
      Enum.map(spot_pos, fn {a, _} -> a.symbol end) ++
        Enum.map(earn_pos, fn {p, _} -> p.asset end) ++
        Enum.map(comet_pos, fn {{_, sym, _, _}, _} -> sym end)

    symbols
    |> Enum.uniq()
    |> Enum.reject(&(&1 in @chainlink_covered_symbols))
    |> Enum.map(&Map.get(by_symbol, &1))
    |> Enum.filter(&(is_map(&1) and is_nil(asset_usd_price(&1, prices))))
  end

  defp enrich_dex_prices(prices, [], _blk, _rpc_opts), do: prices

  defp enrich_dex_prices(prices, assets, blk, rpc_opts) do
    case TradeCatalog.find_asset(:base, "USDC") do
      {:ok, usdc} ->
        usdc_usd = prices[:usdc_usd] || Decimal.new(1)

        dex =
          assets
          |> BoundedTask.async_stream(
            &quote_token_usd(&1, usdc, usdc_usd, blk, rpc_opts),
            max_concurrency: 6,
            timeout: 5_000,
            on_timeout: :kill_task
          )
          |> Enum.reduce(%{}, fn
            {:ok, {sym, %Decimal{} = usd}}, acc -> Map.put(acc, sym, usd)
            _, acc -> acc
          end)

        Map.put(prices, :dex, dex)

      _ ->
        prices
    end
  end

  defp quote_token_usd(asset, usdc, usdc_usd, blk, rpc_opts) do
    one_unit = Integer.pow(10, asset.decimals)

    case TradeQuote.quote_base_spot(asset, usdc, one_unit, blk, rpc_opts) do
      {:ok, %{amount_out: out}} when is_integer(out) and out > 0 ->
        price =
          out
          |> Decimal.new()
          |> Decimal.div(Decimal.new(Integer.pow(10, usdc.decimals)))
          |> Decimal.mult(usdc_usd)

        {asset.symbol, price}

      _ ->
        {asset.symbol, nil}
    end
  end

  defp usd_value(units, decimals, %Decimal{} = price) when units > 0 do
    units
    |> Decimal.new()
    |> Decimal.div(Decimal.new(Integer.pow(10, decimals)))
    |> Decimal.mult(price)
  end

  defp usd_value(_, _, _), do: Decimal.new(0)

  defp positive_uint_rows(items, raws) do
    {rows, failed} =
      items
      |> Enum.zip(raws)
      |> Enum.reduce({[], 0}, fn {item, raw}, {acc, err_count} ->
        case DefiCodec.uint(raw) do
          {:ok, 0} -> {acc, err_count}
          {:ok, val} -> {[{item, val} | acc], err_count}
          {:error, _} -> {acc, err_count + 1}
        end
      end)

    {Enum.reverse(rows), failed}
  end

  defp format_spot_rows(spot_pos, prices, base_products) do
    earn_assets = MapSet.new(base_products, & &1.asset)

    spot_pos
    |> Enum.map(&format_spot_row(&1, prices, earn_assets))
    |> Enum.sort_by(fn row -> {-Decimal.to_float(row.usd_dec), row.symbol} end)
  end

  defp format_spot_row({asset, bal}, prices, earn_assets) do
    price = asset_usd_price(asset, prices)
    usd = usd_value(bal, asset.decimals, price)
    earnable? = MapSet.member?(earn_assets, asset.symbol) or asset.symbol == "ETH"
    buy_sym = if asset.symbol == "USDC", do: "ETH", else: "USDC"

    %{
      symbol: asset.symbol,
      name: asset.name,
      address: asset.address,
      decimals: asset.decimals,
      category: asset.category,
      native?: TradeCatalog.native?(asset),
      balance_units: Integer.to_string(bal),
      balance: Rpc.format_units(bal, asset.decimals),
      usd_value: if(price, do: Format.usd_plain(usd), else: nil),
      usd_dec: usd,
      trade_url: "/autolaunch/trade?chain=base&sell=#{asset.symbol}&buy=#{buy_sym}",
      earn_url: if(earnable?, do: "/autolaunch/earn", else: nil)
    }
  end

  defp finish_earn_rows(non_zero, prices, blk, rpc_opts) do
    {converted, conv_failed} = convert_erc4626_shares(non_zero, blk, rpc_opts)

    rows =
      non_zero
      |> Enum.map(&format_earn_row(&1, converted, prices))
      |> Enum.sort_by(fn row -> {-Decimal.to_float(row.usd_dec), row.product_id} end)

    {rows, conv_failed}
  end

  defp convert_erc4626_shares(non_zero, blk, rpc_opts) do
    shares = Enum.filter(non_zero, fn {p, _} -> Catalog.kind(p) == :erc4626 end)

    if shares == [] do
      {%{}, 0}
    else
      calls =
        Enum.map(shares, fn {p, sh} ->
          {p.pool, Call.encode("convertToAssets(uint256)", [sh])}
        end)

      decode_converted_shares(shares, Multicall.read(calls, blk, rpc_opts))
    end
  end

  defp decode_converted_shares(shares, {:ok, results}) do
    shares
    |> Enum.zip(results)
    |> Enum.reduce({%{}, 0}, fn {{p, sh}, raw}, {acc, err_count} ->
      case DefiCodec.uint(raw) do
        {:ok, value} -> {Map.put(acc, p.id, value), err_count}
        {:error, _} -> {Map.put(acc, p.id, sh), err_count + 1}
      end
    end)
  end

  defp decode_converted_shares(shares, _), do: {%{}, length(shares)}

  defp format_earn_row({p, raw_amt}, converted, prices) do
    units = if Catalog.kind(p) == :erc4626, do: Map.get(converted, p.id, raw_amt), else: raw_amt
    price = asset_usd_price(%{symbol: p.asset, category: "crypto"}, prices)
    usd = usd_value(units, p.decimals, price)

    %{
      product_id: p.id,
      protocol: p.protocol,
      market: p.market,
      pool: p.pool,
      asset: p.asset,
      decimals: p.decimals,
      balance_units: Integer.to_string(units),
      balance: Rpc.format_units(units, p.decimals),
      usd_value: if(price, do: Format.usd_plain(usd), else: nil),
      usd_dec: usd,
      apy_percent: nil,
      manage_url: "/autolaunch/earn?product=#{p.id}"
    }
  end

  defp decode_aave(raw) do
    case DefiCodec.words(raw, 6) do
      {:ok, [coll, debt, avail, liq_thr, ltv, hf]} ->
        format_aave_position(coll, debt, avail, liq_thr, ltv, hf)

      _ ->
        unknown_aave_position()
    end
  end

  defp format_aave_position(coll, debt, avail, liq_thr, ltv, hf) do
    coll_dec = Decimal.div(Decimal.new(coll), Decimal.new(100_000_000))
    debt_dec = Decimal.div(Decimal.new(debt), Decimal.new(100_000_000))
    avail_dec = Decimal.div(Decimal.new(avail), Decimal.new(100_000_000))
    {status, hf_str} = classify_health_factor(debt, hf)

    %{
      protocol: "Aave V3",
      pool: BaseSpenders.aave_v3_pool(),
      collateral_usd: Format.usd_plain(coll_dec),
      debt_usd: Format.usd_plain(debt_dec),
      debt_usd_dec: debt_dec,
      available_borrows_usd: Format.usd_plain(avail_dec),
      liquidation_threshold_bps: liq_thr,
      ltv_bps: ltv,
      health_factor: hf_str,
      status: status
    }
  end

  defp classify_health_factor(0, _hf), do: {"no_debt", nil}

  defp classify_health_factor(_debt, hf) do
    hf_dec = Decimal.div(Decimal.new(hf), Decimal.new(Integer.pow(10, 18)))
    hf_f = Decimal.to_float(hf_dec)

    status =
      cond do
        hf_f < 1.3 -> "at_risk"
        hf_f < 2.0 -> "watch"
        true -> "safe"
      end

    {status, hf_dec |> Decimal.round(2) |> Decimal.to_string(:normal)}
  end

  defp unknown_aave_position do
    %{
      protocol: "Aave V3",
      pool: BaseSpenders.aave_v3_pool(),
      collateral_usd: nil,
      debt_usd: nil,
      debt_usd_dec: nil,
      available_borrows_usd: nil,
      liquidation_threshold_bps: nil,
      ltv_bps: nil,
      health_factor: nil,
      status: "unknown"
    }
  end

  defp format_comet_row({label, sym, dec, addr}, debt, prices) do
    price = asset_usd_price(%{symbol: sym, category: "crypto"}, prices)
    usd = usd_value(debt, dec, price)

    %{
      protocol: "Compound III",
      market: label,
      comet: addr,
      asset: sym,
      decimals: dec,
      debt_units: Integer.to_string(debt),
      debt: Rpc.format_units(debt, dec),
      usd_value: if(price, do: Format.usd_plain(usd), else: nil),
      usd_dec: usd
    }
  end

  defp decode_approvals(pairs, raws) do
    {rows, failed} =
      pairs
      |> Enum.zip(raws)
      |> Enum.reduce({[], 0}, fn {pair, raw}, {acc, err_count} ->
        case DefiCodec.uint(raw) do
          {:ok, 0} -> {acc, err_count}
          {:ok, allow} -> {[format_approval_row(pair, allow) | acc], err_count}
          {:error, _} -> {acc, err_count + 1}
        end
      end)

    {Enum.sort_by(rows, &{not &1.unlimited?, &1.token_symbol, &1.spender_label}), failed}
  end

  defp format_approval_row({tok, {spender_label, spender_addr}}, allow) do
    unlimited? = BaseSpenders.unlimited?(allow)

    %{
      token_symbol: tok.symbol,
      token_address: tok.address,
      decimals: tok.decimals,
      spender_label: spender_label,
      spender_address: spender_addr,
      allowance_units: Integer.to_string(allow),
      allowance: if(unlimited?, do: "Unlimited", else: Rpc.format_units(allow, tok.decimals)),
      unlimited?: unlimited?,
      risk: if(unlimited?, do: "unlimited", else: "limited")
    }
  end

  defp approvals_status(0, _total), do: "ok"
  defp approvals_status(failed, total) when total > 0 and failed >= total, do: "unknown"
  defp approvals_status(_failed, _total), do: "incomplete"
end
