defmodule Regents.Autolaunch.Earn.Chain do
  @moduledoc false
  alias RegentChain.Call
  alias Regents.Autolaunch.Chain.{DefiCodec, Multicall, Rpc}
  alias Regents.Autolaunch.Earn.{Catalog, States}

  @ray 10 ** 27
  @seconds_per_year 31_536_000
  @probe_address "0x0000000000000000000000000000000000000001"
  @morpho_api "https://blue-api.morpho.org/graphql"
  @merkl_api "https://api.merkl.xyz/v4/opportunities?chainId=8453&items=100"
  @external_rate_ttl_ms 60_000

  def latest(p, lab) do
    opts = Catalog.rpc_opts(p, lab)
    with {:ok, blk} <- Rpc.latest_block(opts), do: {:ok, blk, opts}
  end

  def latest(lab), do: latest(%{chain_id: 8453}, lab)

  def read(p, lab, w) do
    case Catalog.kind(p) do
      :aave_v3 -> read_aave_v3(p, lab, w)
      :erc4626 -> read_erc4626(p, lab, w)
      :compound_v3 -> read_compound_v3(p, lab, w)
    end
  end

  def parse_merkl_opportunities(items) when is_list(items) do
    Enum.reduce(items, %{}, &accumulate_merkl_item/2)
  end

  def parse_merkl_opportunities(_), do: %{}

  defp accumulate_merkl_item(%{"identifier" => id, "apr" => apr}, acc)
       when is_binary(id) and is_number(apr) and apr > 0 do
    case Regex.run(~r/\A(0x[0-9a-fA-F]{40})/, id) do
      [_, addr] ->
        key = String.downcase(addr)
        ray = trunc(apr / 100.0 * @ray)
        Map.update(acc, key, ray, &max(&1, ray))

      _ ->
        acc
    end
  end

  defp accumulate_merkl_item(_, acc), do: acc

  defp read_aave_v3(p, lab, w) do
    with {:ok, blk, opts} <- latest(p, lab),
         {:ok, res, idx, avail} <- reserve(p, blk, opts),
         reads =
           [
             {res.a_token, Call.encode("totalSupply()", [])},
             {res.a_token, Call.encode("scaledTotalSupply()", [])}
           ] ++ wallet_reads(res.a_token, p, w),
         {:ok, [sup, scaled | held]} <- DefiCodec.amounts(reads, blk, opts) do
      cap =
        States.capacity(%{
          cap: res.cap,
          decimals: p.decimals,
          scaled: scaled + res.accrued_to_treasury,
          index: idx
        })

      reward = merkl_reward_ray(p, res.a_token)

      {:ok,
       terms(blk, res.a_token, States.status(res), {res.rate, reward}, sup, avail, res.cap, cap),
       holding_map(w, held)}
    end
  end

  defp reserve(p, blk, opts) do
    reads =
      for sig <-
            ~w|getReserveData(address) getReserveNormalizedIncome(address) getVirtualUnderlyingBalance(address)|,
          do: {p.pool, Call.encode(sig, [p.asset_address])}

    with {:ok, [raw_r, raw_i, raw_a]} <- Multicall.read(reads, blk, opts),
         {:ok, ws} <- DefiCodec.words(raw_r, 15),
         %{decimals: dec} = res <- decode(ws),
         true <- dec == p.decimals || {:error, :invalid_chain_response},
         {:ok, idx} <- DefiCodec.uint(raw_i),
         {:ok, avail} <- DefiCodec.uint(raw_a),
         do: {:ok, res, idx, avail}
  end

  def decode([cfg, _, rate, _, _, _, _, _, a_tok, _, _, _, accrued, _, _]) do
    %{
      decimals: bits(cfg, 48, 8),
      active: bits(cfg, 56, 1) == 1,
      frozen: bits(cfg, 57, 1) == 1,
      paused: bits(cfg, 60, 1) == 1,
      cap: bits(cfg, 116, 36),
      rate: rate,
      a_token: DefiCodec.word_address(a_tok),
      accrued_to_treasury: accrued
    }
  end

  defp terms(blk, a_tok, st, {base_rate, reward_rate}, sup, avail, cap, capacity),
    do: %{
      block: blk,
      a_token: a_tok,
      status: st,
      base_rate: base_rate,
      reward_rate: reward_rate,
      rate: base_rate + reward_rate,
      supplied: sup,
      available: avail,
      cap: cap,
      capacity: capacity
    }

  defp bits(w, from, cnt), do: w |> Bitwise.bsr(from) |> Bitwise.band(2 ** cnt - 1)
  defp wallet_reads(_, _, nil), do: []

  defp wallet_reads(mtok, p, w) do
    [
      {mtok, Call.encode("balanceOf(address)", [w])},
      {p.asset_address, Call.encode("balanceOf(address)", [w])},
      {p.asset_address, Call.encode("allowance(address,address)", [w, p.pool])}
    ]
  end

  defp holding_map(nil, []), do: nil

  defp holding_map(w, [bal, u, allow]),
    do: %{wallet: w, balance: bal, position: States.position(bal), usdc: u, allowance: allow}

  defp read_erc4626(p, lab, w) do
    probe = w || @probe_address

    base = [
      {p.pool, Call.encode("asset()", [])},
      {p.pool, Call.encode("totalAssets()", [])},
      {p.pool, Call.encode("maxDeposit(address)", [probe])},
      {p.pool, Call.encode("convertToAssets(uint256)", [Integer.pow(10, 18)])}
    ]

    w_reads =
      if w,
        do: [{p.pool, Call.encode("maxWithdraw(address)", [w])} | wallet_reads(p.pool, p, w)],
        else: []

    with {:ok, blk, opts} <- latest(p, lab),
         {:ok, [asset_w, tot, max_dep, sh_a | w_words]} <-
           DefiCodec.amounts(base ++ w_reads, blk, opts),
         :ok <- verify_address(asset_w, p.asset_address),
         {:ok, hold, avail} <- erc4626_holding(p, w, w_words, tot, blk, opts) do
      st = if max_dep == 0 and tot == 0, do: :paused, else: :open
      {base_rate, reward_rate} = erc4626_rates_ray(p, sh_a, blk, opts)

      {:ok,
       terms(
         blk,
         p.pool,
         st,
         {base_rate, reward_rate},
         tot,
         avail,
         0,
         erc4626_cap(max_dep, p.decimals)
       ), hold}
    end
  end

  defp erc4626_holding(_, nil, [], tot, _, _), do: {:ok, nil, tot}

  defp erc4626_holding(p, w, [max_w, sh, bal, allow], tot, blk, opts) do
    with {:ok, assets} <- convert_shares(p, sh, blk, opts) do
      {:ok, w |> holding_map([assets, bal, allow]) |> Map.put(:shares, sh),
       if(sh > 0, do: max_w, else: tot)}
    end
  end

  defp convert_shares(_, 0, _, _), do: {:ok, 0}

  defp convert_shares(p, sh, blk, opts),
    do: Rpc.call_uint(p.pool, Call.encode("convertToAssets(uint256)", [sh]), blk, opts)

  # MetaMorpho vaults often report curator supply caps as large sentinels (e.g. type(uint184).max
  # or 10^14+ tokens) to mean uncapped. Treat >= 1 billion whole tokens as uncapped.
  defp erc4626_cap(0, _decimals), do: :full

  defp erc4626_cap(m, decimals) do
    if m >= 1_000_000_000 * Integer.pow(10, decimals), do: :uncapped, else: {:left, m}
  end

  defp erc4626_rates_ray(p, now_a, blk, opts) do
    onchain_base =
      case historical_share_rate_ray(p, now_a, blk, opts) do
        {:ok, ray} -> ray
        :unavailable -> nil
      end

    {morpho_base, morpho_reward} = morpho_api_rates_ray(p)
    base_rate = onchain_base || morpho_base
    reward_rate = max(morpho_reward, merkl_reward_ray(p, p.pool))
    {base_rate, reward_rate}
  end

  defp historical_share_rate_ray(p, now_a, blk, opts) when now_a > 0 do
    past_n = max(blk.number - if(p.chain_id == 4663, do: 200_000, else: 43_200), 1)
    data = Call.encode("convertToAssets(uint256)", [Integer.pow(10, 18)])

    with {:ok, %{"timestamp" => "0x" <> ts_hex, "hash" => ph}} <-
           Rpc.request(
             "eth_getBlockByNumber",
             ["0x" <> Integer.to_string(past_n, 16), false],
             opts
           ),
         {pts, ""} <- Integer.parse(ts_hex, 16),
         dt when dt > 60 <- blk.timestamp - pts,
         {:ok, past_a} when past_a > 0 <-
           Rpc.call_uint(p.pool, data, %{number: past_n, hash: ph}, opts) do
      if now_a >= past_a,
        do: {:ok, div((now_a - past_a) * @seconds_per_year * @ray, past_a * dt)},
        else: {:ok, 0}
    else
      _ -> :unavailable
    end
  end

  defp historical_share_rate_ray(_, _, _, _), do: :unavailable

  defp external_rewards_enabled?,
    do: Application.get_env(:regents, :earn_external_rewards, true) == true

  defp morpho_api_rates_ray(%{protocol: "Morpho", pool: pool, chain_id: cid}) do
    if external_rewards_enabled?() do
      cached_external({:morpho_rates, cid, String.downcase(pool)}, fn ->
        fetch_morpho_rates_ray(pool, cid)
      end)
    else
      {0, 0}
    end
  end

  defp morpho_api_rates_ray(_), do: {0, 0}

  defp fetch_morpho_rates_ray(pool, cid) do
    q =
      "query($addr: String!, $chain: Int!) { vaultByAddress(address: $addr, chainId: $chain) { state { apy netApy } } }"

    case Req.post(@morpho_api,
           json: %{query: q, variables: %{addr: pool, chain: cid}},
           receive_timeout: 3_000,
           retry: false
         ) do
      {:ok, %{status: 200, body: %{"data" => %{"vaultByAddress" => %{"state" => state}}}}}
      when is_map(state) ->
        base = to_ray(state["apy"])
        net = to_ray(state["netApy"])
        {base, max(net - base, 0)}

      _ ->
        {0, 0}
    end
  rescue
    _ -> {0, 0}
  end

  defp merkl_reward_ray(%{chain_id: 8453, pool: pool}, market_token) do
    if external_rewards_enabled?() do
      table = cached_external(:merkl_base_rewards, &fetch_merkl_base_rewards/0)

      max(
        Map.get(table, String.downcase(pool), 0),
        Map.get(table, String.downcase(market_token), 0)
      )
    else
      0
    end
  end

  defp merkl_reward_ray(_, _), do: 0

  defp fetch_merkl_base_rewards do
    case Req.get(@merkl_api, receive_timeout: 3_000, retry: false) do
      {:ok, %{status: 200, body: items}} when is_list(items) ->
        parse_merkl_opportunities(items)

      _ ->
        %{}
    end
  rescue
    _ -> %{}
  end

  defp cached_external(key, fetch_fn) do
    now_ms = System.monotonic_time(:millisecond)

    case :persistent_term.get(key, nil) do
      {val, exp} when exp > now_ms ->
        val

      _ ->
        val = fetch_fn.()
        :persistent_term.put(key, {val, now_ms + @external_rate_ttl_ms})
        val
    end
  end

  defp to_ray(v) when is_number(v) and v > 0, do: trunc(v * @ray)
  defp to_ray(_), do: 0

  defp read_compound_v3(p, lab, w) do
    base = [
      {p.pool, Call.encode("baseToken()", [])},
      {p.pool, Call.encode("totalSupply()", [])},
      {p.pool, Call.encode("getUtilization()", [])},
      {p.pool, Call.encode("isSupplyPaused()", [])},
      {p.pool, Call.encode("isWithdrawPaused()", [])},
      {p.asset_address, Call.encode("balanceOf(address)", [p.pool])}
    ]

    with {:ok, blk, opts} <- latest(p, lab),
         {:ok, [b_tok, sup, util, sp, wp, avail | held]} <-
           DefiCodec.amounts(base ++ wallet_reads(p.pool, p, w), blk, opts),
         :ok <- verify_address(b_tok, p.asset_address),
         {:ok, rps} <-
           Rpc.call_uint(p.pool, Call.encode("getSupplyRate(uint256)", [util]), blk, opts) do
      st = compound_status(sp, wp)
      base_rate = rps * @seconds_per_year * Integer.pow(10, 9)
      reward_rate = merkl_reward_ray(p, p.pool)

      {:ok, terms(blk, p.pool, st, {base_rate, reward_rate}, sup, avail, 0, :uncapped),
       holding_map(w, held)}
    end
  end

  defp compound_status(sp, wp) when sp != 0 and wp != 0, do: :paused
  defp compound_status(sp, _wp) when sp != 0, do: :frozen
  defp compound_status(_sp, _wp), do: :open

  defp verify_address(w, exp) do
    if String.downcase(DefiCodec.word_address(w)) == String.downcase(exp),
      do: :ok,
      else: {:error, :invalid_chain_response}
  end
end
