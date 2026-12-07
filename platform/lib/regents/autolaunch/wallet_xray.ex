defmodule Regents.Autolaunch.WalletXray do
  @moduledoc false
  alias RegentChain.{Address, Call}
  alias Regents.Autolaunch.Chain.{Abi, Client, DefiCodec, Multicall, Rpc}
  alias Regents.Autolaunch.CoveredCalls.Signer
  alias Regents.Autolaunch.Earn.Answer, as: EarnAnswer
  alias Regents.Autolaunch.Earn.{Catalog, SharedTerms}
  alias Regents.Autolaunch.Stocks.MarketData
  alias Regents.Autolaunch.Trade.Catalog, as: TradeCatalog
  alias Regents.Autolaunch.Trade.Quote, as: TradeQuote

  @cache :autolaunch_stocks_assets
  @ttl_ms :timer.seconds(15)
  @zero_address "0x0000000000000000000000000000000000000000"
  @unlimited_threshold Integer.pow(2, 255)
  @aave_pool "0xa238dd80c259a72e81d7e4664a9801593f98d1c5"
  @basenames_l2_resolver "0xc6d566a56a1aff6508b41f6c90ff131615583bcd"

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
  @idle_cash_symbols ~w(USDC USDS DAI USDT WETH ETH EURC cbBTC)

  @refusals %{
    invalid_address:
      {:unprocessable_entity, "Enter a valid 0x wallet address, .eth name, or .base.eth name."},
    ens_unavailable:
      {:unprocessable_entity,
       "Could not resolve that .eth or .base.eth name right now. Paste the 0x address instead."},
    invalid_token:
      {:unprocessable_entity, "Send token and spender as valid non-zero Base 0x addresses."},
    wrong_signer: {:forbidden, "That wallet is not one of this account's own wallets."},
    wallet_required:
      {:conflict, "Pass a Base 0x signer address or connect a wallet to prepare revoke steps."},
    authentication_required:
      {:unauthorized, "Pass signer or sign in to prepare unsigned revoke steps."},
    chain_unavailable:
      {:service_unavailable, "The Base RPC could not be reached just now. Try again shortly."},
    invalid_chain_response:
      {:service_unavailable, "The Base RPC returned an unexpected answer. Try again shortly."}
  }

  def refusal(reason), do: Map.get(@refusals, reason, @refusals.chain_unavailable)

  def scan(input, opts \\ []) when is_binary(input) do
    with {:ok, lab} <- TradeCatalog.lab(:base),
         rpc_opts = TradeCatalog.rpc_opts(:base, lab),
         {:ok, %{address: addr, name: resolved_name}} <- resolve_wallet(input, rpc_opts) do
      fetch_or_scan(addr, resolved_name, rpc_opts, opts)
    end
  end

  defp fetch_or_scan(addr, resolved_name, rpc_opts, opts) do
    case maybe_cached(addr, opts) do
      {:ok, cached} ->
        {:ok, Map.put(cached, :input_name, resolved_name || cached[:input_name])}

      :miss ->
        with {:ok, blk} <- Rpc.latest_block(rpc_opts),
             {:ok, snapshot} <- run_scan(addr, resolved_name, blk, rpc_opts) do
          maybe_put_cached(addr, snapshot)
          {:ok, snapshot}
        end
    end
  end

  def prepare_revoke_for_actor(params, actor) when is_map(params) do
    with {:ok, signer} <- Signer.public_or_step_wallet(actor, params[:signer]) do
      prepare_revoke(params[:token], params[:spender], signer)
    end
  end

  def prepare_revoke(token, spender, signer)
      when is_binary(token) and is_binary(spender) and is_binary(signer) do
    with {:ok, tok} <- valid_contract_address(token),
         {:ok, sp} <- valid_contract_address(spender),
         {:ok, sig} <- valid_contract_address(signer),
         true <- tok != TradeCatalog.native_address() or {:error, :invalid_token},
         {:ok, lab} <- TradeCatalog.lab(:base) do
      step = DefiCodec.approve_step("revoke", tok, sp, 0)

      {:ok,
       %{
         network: %{id: "base", chain_id: 8453, name: "Base"},
         signer: sig,
         token: tok,
         spender: sp,
         chain: Client.chain(lab),
         approved: false,
         blocked: nil,
         steps: [step]
       }}
    end
  end

  def prepare_revoke(_, _, _), do: {:error, :invalid_token}

  defp valid_contract_address(addr) when is_binary(addr) do
    case Address.normalize(String.trim(addr)) do
      {:ok, norm} when norm != @zero_address -> {:ok, norm}
      _ -> {:error, :invalid_token}
    end
  end

  defp resolve_wallet(raw, rpc_opts) do
    clean = String.trim(raw)

    cond do
      clean == "" ->
        {:error, :invalid_address}

      match?({:ok, _}, Address.normalize(clean)) ->
        {:ok, addr} = Address.normalize(clean)

        if addr == @zero_address,
          do: {:error, :invalid_address},
          else: {:ok, %{address: addr, name: nil}}

      String.ends_with?(String.downcase(clean), ".base.eth") ->
        resolve_basename(String.downcase(clean), rpc_opts)

      String.ends_with?(String.downcase(clean), ".eth") ->
        resolve_mainnet_ens(String.downcase(clean))

      true ->
        {:error, :invalid_address}
    end
  end

  defp resolve_basename(name, rpc_opts) do
    with {:ok, node} <- AgentEns.Verify.namehash(name),
         node_hex = "0x" <> Base.encode16(node, case: :lower),
         {:ok, blk} <- Rpc.latest_block(rpc_opts),
         {:ok, addr} <-
           Rpc.call_address(
             @basenames_l2_resolver,
             Call.encode("addr(bytes32)", [node_hex]),
             blk,
             rpc_opts
           ),
         true <- addr != @zero_address do
      {:ok, %{address: addr, name: name}}
    else
      _ -> {:error, :ens_unavailable}
    end
  end

  defp resolve_mainnet_ens(name) do
    case Application.get_env(:regents, :ethereum_read_rpc_url) do
      url when is_binary(url) and url != "" ->
        case AgentEns.read_name(%{
               ens_name: name,
               chain_id: 1,
               rpc_url: url,
               rpc_module: AgentEns.Internal.RPC,
               text_keys: [],
               include_contenthash?: false
             }) do
          {:ok, %{eth_address: addr}} when is_binary(addr) and addr != @zero_address ->
            {:ok, %{address: String.downcase(addr), name: name}}

          _ ->
            {:error, :ens_unavailable}
        end

      _ ->
        {:error, :ens_unavailable}
    end
  rescue
    _ -> {:error, :ens_unavailable}
  end

  defp run_scan(addr, name, blk, rpc_opts) do
    base_assets = TradeCatalog.assets(:base)
    base_products = base_earn_products()
    spenders = known_spenders(base_products)
    approval_pairs = approval_pairs(base_assets, spenders)

    bal_call = Call.encode("balanceOf(address)", [addr])
    eth_call = DefiCodec.eth_balance_call(addr)
    latest_round = Call.encode("latestRoundData()", [])

    feed_keys = [:eth_usd, :btc_usd, :usdc_usd, :cbeth_usd]
    feed_reads = Enum.map(feed_keys, &{@chainlink_feeds[&1], latest_round})

    spot_reads =
      Enum.map(base_assets, fn a ->
        if TradeCatalog.native?(a), do: eth_call, else: {a.address, bal_call}
      end)

    earn_reads = Enum.map(base_products, &earn_balance_call(&1, bal_call))

    aave_read = [{@aave_pool, Call.encode("getUserAccountData(address)", [addr])}]

    comet_borrow_call = Call.encode("borrowBalanceOf(address)", [addr])

    comet_reads =
      Enum.map(@compound_comets, fn {_, _, _, comet} -> {comet, comet_borrow_call} end)

    approval_reads =
      Enum.map(approval_pairs, fn {tok, {_label, spender}} ->
        {tok.address, Call.encode("allowance(address,address)", [addr, spender])}
      end)

    all_reads =
      feed_reads ++ spot_reads ++ earn_reads ++ aave_read ++ comet_reads ++ approval_reads

    with {:ok, raws} <- Multicall.read(all_reads, blk, rpc_opts) do
      {feed_raws, rest} = Enum.split(raws, length(feed_reads))
      {spot_raws, rest} = Enum.split(rest, length(spot_reads))
      {earn_raws, rest} = Enum.split(rest, length(earn_reads))
      {[aave_raw], rest} = Enum.split(rest, 1)
      {comet_raws, approval_raws} = Enum.split(rest, length(comet_reads))

      prices = decode_prices(feed_keys, feed_raws)
      {spot_pos, spot_failed} = positive_spot_rows(base_assets, spot_raws)
      {earn_pos, earn_bal_failed} = positive_earn_rows(base_products, earn_raws)
      {comet_pos, comet_failed} = positive_comet_rows(@compound_comets, comet_raws)

      prices =
        enrich_dex_prices(
          prices,
          unpriced_dex_assets(spot_pos, earn_pos, comet_pos, base_assets, prices),
          blk,
          rpc_opts
        )

      spot = format_spot_rows(spot_pos, prices, base_products)
      {earn, earn_conv_failed} = finish_earn_rows(earn_pos, prices, blk, rpc_opts)
      earn_failed = earn_bal_failed + earn_conv_failed
      aave = decode_aave(aave_raw)
      comets = Enum.map(comet_pos, fn {comet, debt} -> format_comet_row(comet, debt, prices) end)
      {approvals, approval_failed} = decode_approvals(approval_pairs, approval_raws)

      reads = %{
        spot_complete?: spot_failed == 0,
        earn_complete?: earn_failed == 0,
        aave_failed?: aave.status == "unknown",
        comet_failed?: comet_failed > 0,
        approvals_status: approvals_status(approval_failed, length(approval_pairs))
      }

      summary = build_summary(spot, earn, aave, comets, approvals, reads)
      recommendations = build_recommendations(spot, earn, aave, approvals, base_products, summary)

      {:ok,
       %{
         network: %{id: "base", chain_id: 8453, name: "Base"},
         address: addr,
         input_name: name,
         summary: summary,
         spot_balances: Enum.map(spot, &Map.delete(&1, :usd_dec)),
         earn_positions: Enum.map(earn, &Map.delete(&1, :usd_dec)),
         borrow_positions: %{
           aave_v3: Map.drop(aave, [:debt_usd_dec]),
           compound_v3: Enum.map(comets, &Map.delete(&1, :usd_dec))
         },
         approvals: approvals,
         recommendations: recommendations,
         block: DefiCodec.block_summary(blk)
       }}
    end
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
      {"Aerodrome V2 Router", r.aerodrome_v2_router},
      {"Aave V3 Base Pool", @aave_pool}
    ]

    vaults =
      Enum.map(base_products, fn p ->
        {p.market, String.downcase(p.pool)}
      end)

    (routers ++ vaults)
    |> Enum.uniq_by(&elem(&1, 1))
  end

  defp approval_pairs(base_assets, spenders) do
    tokens = Enum.filter(base_assets, &(&1.symbol in @approval_tokens))
    for tok <- tokens, sp <- spenders, do: {tok, sp}
  end

  defp decode_prices(keys, raws) do
    keys
    |> Enum.zip(raws)
    |> Map.new(fn {k, raw} ->
      price =
        case DefiCodec.words(raw, 5) do
          {:ok, [_, answer, _, _, _]} when answer > 0 and answer < @unlimited_threshold ->
            Decimal.div(Decimal.new(answer), Decimal.new(100_000_000))

          _ ->
            nil
        end

      {k, price}
    end)
  end

  defp asset_usd_price(%{symbol: sym, category: "stock"}, prices) do
    MarketData.stock_price(:base, sym) || get_in(prices, [:dex, sym])
  end

  defp asset_usd_price(%{symbol: sym}, prices) when sym in ~w(USDC USDS sUSDS DAI USDT) do
    prices[:usdc_usd] || Decimal.new(1)
  end

  defp asset_usd_price(%{symbol: "EURC"}, prices) do
    # Conservative USD estimate when EUR feed isn't present; falls back cleanly to ~1.08 USD.
    if prices[:usdc_usd], do: Decimal.mult(prices[:usdc_usd], Decimal.new("1.08")), else: nil
  end

  defp asset_usd_price(%{symbol: "cbETH"}, prices), do: prices[:cbeth_usd] || prices[:eth_usd]

  defp asset_usd_price(%{symbol: sym}, prices) when sym in ~w(ETH WETH wstETH weETH rETH),
    do: prices[:eth_usd]

  defp asset_usd_price(%{symbol: sym}, prices) when sym in ~w(cbBTC tBTC), do: prices[:btc_usd]
  defp asset_usd_price(%{symbol: sym}, %{dex: dex}) when is_map(dex), do: Map.get(dex, sym)
  defp asset_usd_price(_, _), do: nil

  @chainlink_covered_symbols ~w(USDC USDS sUSDS DAI USDT EURC cbETH ETH WETH wstETH weETH rETH cbBTC tBTC)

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
          |> Task.async_stream(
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

  defp positive_spot_rows(assets, raws) do
    {rows, failed} =
      assets
      |> Enum.zip(raws)
      |> Enum.reduce({[], 0}, fn {asset, raw}, {acc, err_count} ->
        case DefiCodec.uint(raw) do
          {:ok, 0} -> {acc, err_count}
          {:ok, bal} -> {[{asset, bal} | acc], err_count}
          {:error, _} -> {acc, err_count + 1}
        end
      end)

    {Enum.reverse(rows), failed}
  end

  defp format_spot_rows(spot_pos, prices, base_products) do
    earn_assets = MapSet.new(base_products, & &1.asset)

    spot_pos
    |> Enum.map(fn {asset, bal} -> format_spot_row(asset, bal, prices, earn_assets) end)
    |> Enum.sort_by(fn row -> {-Decimal.to_float(row.usd_dec), row.symbol} end)
  end

  defp format_spot_row(asset, bal, prices, earn_assets) do
    price = asset_usd_price(asset, prices)
    usd = usd_value(bal, asset.decimals, price)
    earnable? = MapSet.member?(earn_assets, asset.symbol) or asset.symbol == "ETH"

    %{
      symbol: asset.symbol,
      name: asset.name,
      address: asset.address,
      decimals: asset.decimals,
      category: asset.category,
      native?: TradeCatalog.native?(asset),
      balance_units: Integer.to_string(bal),
      balance: Rpc.format_units(bal, asset.decimals),
      usd_value: if(price, do: format_usd(usd), else: nil),
      usd_dec: usd,
      trade_url:
        "/autolaunch/trade?chain=base&sell=#{asset.symbol}&buy=#{if asset.symbol == "USDC", do: "ETH", else: "USDC"}",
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

  defp positive_earn_rows(products, raws) do
    {rows, failed} =
      products
      |> Enum.zip(raws)
      |> Enum.reduce({[], 0}, fn {p, raw}, {acc, err_count} ->
        case DefiCodec.uint(raw) do
          {:ok, 0} -> {acc, err_count}
          {:ok, amount} -> {[{p, amount} | acc], err_count}
          {:error, _} -> {acc, err_count + 1}
        end
      end)

    {Enum.reverse(rows), failed}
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
      usd_value: if(price, do: format_usd(usd), else: nil),
      usd_dec: usd,
      apy_percent: peek_product_apy_pct(p.id),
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
      pool: @aave_pool,
      collateral_usd: format_usd(coll_dec),
      debt_usd: format_usd(debt_dec),
      debt_usd_dec: debt_dec,
      available_borrows_usd: format_usd(avail_dec),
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
      pool: @aave_pool,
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

  defp positive_comet_rows(comets, raws) do
    {rows, failed} =
      comets
      |> Enum.zip(raws)
      |> Enum.reduce({[], 0}, fn {comet, raw}, {acc, err_count} ->
        case DefiCodec.uint(raw) do
          {:ok, 0} -> {acc, err_count}
          {:ok, debt} -> {[{comet, debt} | acc], err_count}
          {:error, _} -> {acc, err_count + 1}
        end
      end)

    {Enum.reverse(rows), failed}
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
      usd_value: if(price, do: format_usd(usd), else: nil),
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
    unlimited? = allow >= @unlimited_threshold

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
  defp maybe_format_usd(%Decimal{} = d), do: format_usd(d)
  defp maybe_format_usd(%Decimal{} = d, true), do: format_usd(d)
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

  defp build_recommendations(spot, earn, aave, approvals, base_products, summary) do
    best_by_asset = best_apy_by_asset(base_products)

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
        action_label: "Repay on Earn",
        action_url: "/autolaunch/earn"
      }
    ]
  end

  defp health_recommendations(_), do: []

  defp idle_cash_recommendations(spot, best_by_asset) do
    candidate =
      Enum.find(spot, fn row ->
        row.symbol in @idle_cash_symbols and Decimal.gte?(row.usd_dec, Decimal.new(50))
      end)

    case candidate do
      %{symbol: sym, usd_dec: usd} ->
        target_asset = if sym == "ETH", do: "WETH", else: sym
        format_idle_recommendation(sym, usd, Map.get(best_by_asset, target_asset))

      nil ->
        []
    end
  end

  defp format_idle_recommendation(sym, usd, %{apy_pct: apy} = best) when apy > 0.0 do
    yearly = Decimal.mult(usd, Decimal.from_float(apy / 100.0))

    [
      %{
        kind: "idle_cash",
        severity: "opportunity",
        title:
          "Idle #{sym} ($#{format_usd(usd)}) could earn ~#{:erlang.float_to_binary(apy, decimals: 2)}% APY",
        detail:
          "Depositing into #{best.market} adds an estimated $#{format_usd(yearly)}/yr at today's rate.",
        action_label: "Earn yield",
        action_url: "/autolaunch/earn?product=#{best.id}"
      }
    ]
  end

  defp format_idle_recommendation(_, _, _), do: []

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
          "Switching into #{best.market} adds an estimated $#{format_usd(yearly)}/yr at current rates.",
        action_label: "Compare vaults",
        action_url: "/autolaunch/earn?product=#{best.id}"
      }
    ]
  end

  defp rebalance_row(_, _), do: []

  defp approval_recommendations(approvals) do
    case Enum.count(approvals, & &1.unlimited?) do
      0 ->
        []

      count ->
        [
          %{
            kind: "approval_hygiene",
            severity: "medium",
            title:
              "#{count} unlimited Base token #{if count == 1, do: "approval", else: "approvals"} active",
            detail:
              "Revoke stale unlimited ERC-20 allowances in one signature to reduce contract exposure.",
            action_label: "Review approvals",
            action_url: "#wallet-xray-approvals"
          }
        ]
    end
  end

  defp best_apy_by_asset(products) do
    products
    |> Enum.map(fn p ->
      %{
        id: p.id,
        market: p.market,
        protocol: p.protocol,
        asset: p.asset,
        apy_pct: peek_product_apy_pct(p.id) || 0.0
      }
    end)
    |> Enum.filter(&(&1.apy_pct > 0.0))
    |> Enum.group_by(& &1.asset)
    |> Map.new(fn {asset, list} -> {asset, Enum.max_by(list, & &1.apy_pct)} end)
  end

  defp peek_product_apy_pct(product_id) do
    case SharedTerms.peek(product_id) do
      {:ok, %{status: :open, rate: rate}} when is_integer(rate) and rate > 0 ->
        case Float.parse(EarnAnswer.yearly_percent(rate)) do
          {v, _} -> v
          _ -> nil
        end

      _ ->
        nil
    end
  rescue
    _ -> nil
  end

  defp idle_cash_usd(spot) do
    spot
    |> Enum.filter(&(&1.symbol in @idle_cash_symbols))
    |> sum_usd()
  end

  defp sum_usd(rows) do
    Enum.reduce(rows, Decimal.new(0), fn row, acc -> Decimal.add(acc, row.usd_dec) end)
  end

  defp format_usd(%Decimal{} = d) do
    d |> Decimal.round(2) |> Decimal.to_string(:normal)
  end

  defp maybe_cached(addr, opts) do
    if Keyword.get(opts, :fresh, false) or not cache_alive?() do
      :miss
    else
      case Cachex.get(@cache, {:wallet_xray, addr}) do
        {:ok, %{} = val} -> {:ok, val}
        _ -> :miss
      end
    end
  end

  defp maybe_put_cached(addr, %{summary: %{incomplete_reads: []}} = val),
    do: put_cached(addr, val)

  defp maybe_put_cached(_addr, _val), do: :ok

  defp put_cached(addr, val) do
    if cache_alive?() do
      Cachex.put(@cache, {:wallet_xray, addr}, val, ttl: @ttl_ms)
    end

    :ok
  end

  defp cache_alive?, do: not is_nil(Process.whereis(@cache))
end
