defmodule Regents.Autolaunch.Earn.Chain do
  @moduledoc false

  alias RegentChain.Call
  alias Regents.Autolaunch.Chain.{DefiCodec, Multicall, Rpc}
  alias Regents.Autolaunch.Earn.{Catalog, States}

  @ray 10 ** 27
  @seconds_per_year 31_536_000
  @max_uint256 2 ** 256 - 1
  @probe_address "0x0000000000000000000000000000000000000001"
  @morpho_api "https://api.morpho.org/graphql"
  @morpho_apy_ttl_ms 60_000

  @type terms :: map()
  @type holding :: map()

  def latest(product, lab) do
    opts = Catalog.rpc_opts(product, lab)
    with {:ok, block} <- Rpc.latest_block(opts), do: {:ok, block, opts}
  end

  def latest(lab), do: latest(%{chain_id: 8453}, lab)

  def read(product, lab, wallet) do
    case Catalog.kind(product) do
      :aave_v3 -> read_aave_v3(product, lab, wallet)
      :erc4626 -> read_erc4626(product, lab, wallet)
      :compound_v3 -> read_compound_v3(product, lab, wallet)
    end
  end

  defp read_aave_v3(product, lab, wallet) do
    with {:ok, block, opts} <- latest(product, lab),
         {:ok, reserve, index, available} <- reserve(product, block, opts),
         {:ok, [supplied, scaled | held]} <-
           DefiCodec.amounts(
             [
               {reserve.a_token, Call.encode("totalSupply()", [])},
               {reserve.a_token, Call.encode("scaledTotalSupply()", [])}
             ] ++ token_wallet_reads(reserve.a_token, product, wallet),
             block,
             opts
           ) do
      capacity =
        States.capacity(%{
          cap: reserve.cap,
          decimals: product.decimals,
          scaled: scaled + reserve.accrued_to_treasury,
          index: index
        })

      {:ok,
       %{
         block: block,
         a_token: reserve.a_token,
         status: States.status(reserve),
         rate: reserve.rate,
         supplied: supplied,
         available: available,
         cap: reserve.cap,
         capacity: capacity
       }, holding_map(wallet, held)}
    end
  end

  defp reserve(product, block, opts) do
    reads =
      for sig <-
            ~w|getReserveData(address) getReserveNormalizedIncome(address) getVirtualUnderlyingBalance(address)|,
          do: {product.pool, Call.encode(sig, [product.asset_address])}

    with {:ok, [raw_res, raw_idx, raw_avail]} <- Multicall.read(reads, block, opts),
         {:ok, words} <- DefiCodec.words(raw_res, 15),
         %{decimals: dec} = res <- decode(words),
         true <- dec == product.decimals || {:error, :invalid_chain_response},
         {:ok, index} <- DefiCodec.uint(raw_idx),
         {:ok, available} <- DefiCodec.uint(raw_avail),
         do: {:ok, res, index, available}
  end

  def decode([config, _index, rate, _, _, _, _, _, a_token, _, _, _, accrued, _, _]) do
    %{
      decimals: bits(config, 48, 8),
      active: bits(config, 56, 1) == 1,
      frozen: bits(config, 57, 1) == 1,
      paused: bits(config, 60, 1) == 1,
      cap: bits(config, 116, 36),
      rate: rate,
      a_token: DefiCodec.word_address(a_token),
      accrued_to_treasury: accrued
    }
  end

  defp bits(word, from, count), do: word |> Bitwise.bsr(from) |> Bitwise.band(2 ** count - 1)

  defp token_wallet_reads(_market_token, _product, nil), do: []

  defp token_wallet_reads(market_token, product, wallet) do
    [
      {market_token, Call.encode("balanceOf(address)", [wallet])},
      {product.asset_address, Call.encode("balanceOf(address)", [wallet])},
      {product.asset_address, Call.encode("allowance(address,address)", [wallet, product.pool])}
    ]
  end

  defp holding_map(nil, []), do: nil

  defp holding_map(wallet, [balance, usdc, allowance]),
    do: %{
      wallet: wallet,
      balance: balance,
      position: States.position(balance),
      usdc: usdc,
      allowance: allowance
    }

  defp read_erc4626(product, lab, wallet) do
    probe = wallet || @probe_address

    base_reads = [
      {product.pool, Call.encode("asset()", [])},
      {product.pool, Call.encode("totalAssets()", [])},
      {product.pool, Call.encode("maxDeposit(address)", [probe])},
      {product.pool, Call.encode("convertToAssets(uint256)", [Integer.pow(10, 18)])}
    ]

    wallet_reads =
      if wallet do
        [
          {product.pool, Call.encode("balanceOf(address)", [wallet])},
          {product.pool, Call.encode("maxWithdraw(address)", [wallet])},
          {product.asset_address, Call.encode("balanceOf(address)", [wallet])},
          {product.asset_address,
           Call.encode("allowance(address,address)", [wallet, product.pool])}
        ]
      else
        []
      end

    with {:ok, block, opts} <- latest(product, lab),
         {:ok, [asset_word, total_assets, max_dep, share_assets | wallet_words]} <-
           DefiCodec.amounts(base_reads ++ wallet_reads, block, opts),
         :ok <- verify_address(asset_word, product.asset_address),
         {:ok, holding, available} <-
           erc4626_holding(product, wallet, wallet_words, total_assets, block, opts) do
      {:ok,
       %{
         block: block,
         a_token: product.pool,
         status: if(max_dep == 0 and total_assets == 0, do: :paused, else: :open),
         rate: erc4626_rate_ray(product, share_assets, block, opts),
         supplied: total_assets,
         available: available,
         cap: 0,
         capacity: erc4626_capacity(max_dep)
       }, holding}
    end
  end

  defp erc4626_holding(_product, nil, [], total_assets, _block, _opts),
    do: {:ok, nil, total_assets}

  defp erc4626_holding(
         product,
         wallet,
         [shares, max_w, asset_bal, allow],
         total_assets,
         block,
         opts
       ) do
    with {:ok, balance} <- convert_shares(product, shares, block, opts) do
      available = if shares > 0, do: max_w, else: total_assets
      holding = wallet |> holding_map([balance, asset_bal, allow]) |> Map.put(:shares, shares)
      {:ok, holding, available}
    end
  end

  defp convert_shares(_product, 0, _block, _opts), do: {:ok, 0}

  defp convert_shares(product, shares, block, opts),
    do:
      Rpc.call_uint(product.pool, Call.encode("convertToAssets(uint256)", [shares]), block, opts)

  defp erc4626_capacity(max_dep) when max_dep >= div(@max_uint256, 2), do: :uncapped
  defp erc4626_capacity(0), do: :full
  defp erc4626_capacity(left), do: {:left, left}

  defp erc4626_rate_ray(product, now_assets, block, opts) do
    case historical_share_rate_ray(product, now_assets, block, opts) do
      {:ok, ray} -> ray
      :unavailable -> morpho_api_rate_ray(product)
    end
  end

  defp historical_share_rate_ray(product, now_assets, block, opts) when now_assets > 0 do
    past_number = max(block.number - if(product.chain_id == 4663, do: 200_000, else: 43_200), 1)
    data = Call.encode("convertToAssets(uint256)", [Integer.pow(10, 18)])

    with {:ok, %{"timestamp" => "0x" <> ts_hex, "hash" => past_hash}} <-
           Rpc.request(
             "eth_getBlockByNumber",
             ["0x" <> Integer.to_string(past_number, 16), false],
             opts
           ),
         {past_ts, ""} <- Integer.parse(ts_hex, 16),
         dt when dt > 60 <- block.timestamp - past_ts,
         {:ok, past_assets} when past_assets > 0 <-
           Rpc.call_uint(product.pool, data, %{number: past_number, hash: past_hash}, opts) do
      if now_assets >= past_assets,
        do: {:ok, div((now_assets - past_assets) * @seconds_per_year * @ray, past_assets * dt)},
        else: {:ok, 0}
    else
      _ -> :unavailable
    end
  end

  defp historical_share_rate_ray(_, _, _, _), do: :unavailable

  defp morpho_api_rate_ray(%{protocol: "Morpho", pool: pool, chain_id: chain_id}) do
    cache_key = {:morpho_apy, chain_id, String.downcase(pool)}
    now_ms = System.monotonic_time(:millisecond)

    case :persistent_term.get(cache_key, nil) do
      {ray, expires_at} when expires_at > now_ms ->
        ray

      _stale ->
        ray = fetch_morpho_apy_ray(pool, chain_id)
        :persistent_term.put(cache_key, {ray, now_ms + @morpho_apy_ttl_ms})
        ray
    end
  end

  defp morpho_api_rate_ray(_product), do: 0

  defp fetch_morpho_apy_ray(pool, chain_id) do
    v2 =
      "query($addr: String!, $chain: Int!) { vaultV2ByAddress(address: $addr, chainId: $chain) { netApy avgNetApy } }"

    v1 =
      "query($addr: String!, $chain: Int!) { vaultByAddress(address: $addr, chainId: $chain) { state { netApy apy } } }"

    case query_morpho_apy(v2, pool, chain_id, [
           ["vaultV2ByAddress", "netApy"],
           ["vaultV2ByAddress", "avgNetApy"]
         ]) do
      ray when ray > 0 ->
        ray

      _ ->
        query_morpho_apy(v1, pool, chain_id, [
          ["vaultByAddress", "state", "netApy"],
          ["vaultByAddress", "state", "apy"]
        ])
    end
  end

  defp query_morpho_apy(query, pool, chain_id, paths) do
    case Req.post(@morpho_api,
           json: %{query: query, variables: %{addr: pool, chain: chain_id}},
           receive_timeout: 4_000,
           retry: false
         ) do
      {:ok, %{status: 200, body: %{"data" => data}}} when is_map(data) ->
        apy = Enum.find_value(paths, 0.0, &get_in(data, &1))
        if is_number(apy) and apy > 0, do: trunc(apy * @ray), else: 0

      _ ->
        0
    end
  rescue
    _error -> 0
  end

  defp read_compound_v3(product, lab, wallet) do
    base_reads = [
      {product.pool, Call.encode("baseToken()", [])},
      {product.pool, Call.encode("totalSupply()", [])},
      {product.pool, Call.encode("getUtilization()", [])},
      {product.pool, Call.encode("isSupplyPaused()", [])},
      {product.pool, Call.encode("isWithdrawPaused()", [])},
      {product.asset_address, Call.encode("balanceOf(address)", [product.pool])}
    ]

    with {:ok, block, opts} <- latest(product, lab),
         {:ok, [base_tok, total_supply, util, s_paused, w_paused, avail | held]} <-
           DefiCodec.amounts(
             base_reads ++ token_wallet_reads(product.pool, product, wallet),
             block,
             opts
           ),
         :ok <- verify_address(base_tok, product.asset_address),
         {:ok, rate_per_sec} <-
           Rpc.call_uint(product.pool, Call.encode("getSupplyRate(uint256)", [util]), block, opts) do
      status =
        cond do
          s_paused != 0 and w_paused != 0 -> :paused
          s_paused != 0 -> :frozen
          true -> :open
        end

      {:ok,
       %{
         block: block,
         a_token: product.pool,
         status: status,
         rate: rate_per_sec * @seconds_per_year * Integer.pow(10, 9),
         supplied: total_supply,
         available: avail,
         cap: 0,
         capacity: :uncapped
       }, holding_map(wallet, held)}
    end
  end

  defp verify_address(word, expected) do
    if String.downcase(DefiCodec.word_address(word)) == String.downcase(expected),
      do: :ok,
      else: {:error, :invalid_chain_response}
  end
end
