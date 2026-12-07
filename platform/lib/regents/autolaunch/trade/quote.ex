defmodule Regents.Autolaunch.Trade.Quote do
  @moduledoc false
  alias RegentChain.{Address, Call}
  alias Regents.Autolaunch.Chain.{Multicall, Rpc}
  alias Regents.Autolaunch.Earn.Amount
  alias Regents.Autolaunch.Trade.{Catalog, StockPool}

  @default_slippage_bps 50
  @max_slippage_bps 1000
  @uniswap_v3_fees [{100, "0.01%"}, {500, "0.05%"}, {3000, "0.30%"}, {10_000, "1.00%"}]
  @uniswap_v3_two_hop_fees [
    {500, 500},
    {500, 3000},
    {3000, 500},
    {3000, 3000},
    {100, 500},
    {500, 100}
  ]
  @aerodrome_cl_spacings [1, 10, 50, 100, 200]
  @aerodrome_v2_two_hop_modes [
    {false, false, "Volatile → Volatile"},
    {false, true, "Volatile → Stable"},
    {true, false, "Stable → Volatile"}
  ]
  @min_sqrt_ratio_limit 4_295_128_740
  @max_sqrt_ratio_limit 1_461_446_703_485_210_103_287_273_052_203_988_822_378_723_970_341

  def quote(params) when is_map(params) do
    with {:ok, ch} <- Catalog.normalize_chain(params[:chain]),
         {:ok, slip} <- parse_slippage(params[:slippage_bps]),
         {:ok, {sell, buy, lab, opts, blk}} <- resolve_pair_and_block(ch, params),
         true <- sell.address != buy.address or {:error, :same_asset},
         {:ok, amt_in} <- parse_amount(params[:amount], sell.decimals),
         {:ok, quotes} <- fetch_quotes(ch, sell, buy, amt_in, blk, opts) do
      best = hd(quotes)
      min_out = div(best.amount_out * (10_000 - slip), 10_000)

      {:ok,
       %{
         chain: ch,
         lab: lab,
         rpc_opts: opts,
         block: blk,
         sell: sell,
         buy: buy,
         amount_in: amt_in,
         formatted_in: Rpc.format_units(amt_in, sell.decimals),
         slippage_bps: slip,
         best: best,
         min_amount_out: min_out,
         formatted_min_out: Rpc.format_units(min_out, buy.decimals),
         quotes: quotes,
         execution_price: ratio_string(best.amount_out, buy.decimals, amt_in, sell.decimals),
         inverse_price: ratio_string(amt_in, sell.decimals, best.amount_out, buy.decimals)
       }}
    end
  end

  def quote_base_spot(sell, buy, amt_in, blk, opts) when is_integer(amt_in) and amt_in > 0 do
    case fetch_base_swap_quotes(sell, buy, amt_in, blk, opts) do
      {:ok, [best | _]} -> {:ok, best}
      err -> err
    end
  end

  defp resolve_pair_and_block(ch, params) do
    case {Catalog.find_asset(ch, params[:sell]), Catalog.find_asset(ch, params[:buy])} do
      {{:ok, sell}, {:ok, buy}} ->
        with true <- sell.address != buy.address or {:error, :same_asset},
             {:ok, _} <- parse_amount(params[:amount], sell.decimals),
             {:ok, lab} <- Catalog.lab(ch),
             opts = Catalog.rpc_opts(ch, lab),
             {:ok, blk} <- Rpc.latest_block(opts) do
          {:ok, {sell, buy, lab, opts, blk}}
        end

      _ when ch == :base ->
        with true <-
               (resolvable_identifier?(:base, params[:sell]) and
                  resolvable_identifier?(:base, params[:buy])) or {:error, :unknown_asset},
             {:ok, lab} <- Catalog.lab(:base),
             opts = Catalog.rpc_opts(:base, lab),
             {:ok, blk} <- Rpc.latest_block(opts),
             {:ok, sell} <- Catalog.resolve_asset(:base, params[:sell], blk, opts),
             {:ok, buy} <- Catalog.resolve_asset(:base, params[:buy], blk, opts) do
          {:ok, {sell, buy, lab, opts, blk}}
        end

      _ ->
        {:error, :unknown_asset}
    end
  end

  defp resolvable_identifier?(ch, id) when is_binary(id) do
    match?({:ok, _}, Catalog.find_asset(ch, id)) or
      (ch == :base and match?({:ok, _}, Address.normalize(String.trim(id))))
  end

  defp resolvable_identifier?(_, _), do: false

  defp parse_amount(amt, dec) when is_binary(amt) do
    case Amount.entry(amt, dec) do
      {:valid, u} -> {:ok, u}
      _ -> {:error, :invalid_amount}
    end
  end

  defp parse_amount(_, _), do: {:error, :invalid_amount}
  defp parse_slippage(nil), do: {:ok, @default_slippage_bps}
  defp parse_slippage(bps) when is_integer(bps) and bps in 1..@max_slippage_bps, do: {:ok, bps}

  defp parse_slippage(bps) when is_binary(bps) do
    case Integer.parse(String.trim(bps)) do
      {v, ""} -> parse_slippage(v)
      _ -> {:error, :invalid_slippage}
    end
  end

  defp parse_slippage(_), do: {:error, :invalid_slippage}

  defp fetch_quotes(:base, sell, buy, amt_in, blk, opts) do
    weth = Catalog.weth_address()

    cond do
      Catalog.native?(sell) and buy.address == weth ->
        {:ok,
         [
           venue_entry(
             %{
               venue_id: "weth-wrap",
               protocol: "WETH9",
               label: "Wrap ETH → WETH (1:1)",
               kind: :weth_wrap,
               router: weth,
               params: %{path_symbols: ["ETH", "WETH"]}
             },
             amt_in,
             46_000,
             buy.decimals
           )
         ]}

      sell.address == weth and Catalog.native?(buy) ->
        {:ok,
         [
           venue_entry(
             %{
               venue_id: "weth-unwrap",
               protocol: "WETH9",
               label: "Unwrap WETH → ETH (1:1)",
               kind: :weth_unwrap,
               router: weth,
               params: %{path_symbols: ["WETH", "ETH"]}
             },
             amt_in,
             36_000,
             buy.decimals
           )
         ]}

      true ->
        fetch_base_swap_quotes(sell, buy, amt_in, blk, opts)
    end
  end

  defp fetch_quotes(:robinhood, sell, buy, amt_in, blk, opts) do
    usdg = Catalog.usdg()

    cond do
      sell.address == usdg.address and is_binary(buy.route) ->
        quote_rh_direct(buy.route, sell, buy, amt_in, blk, opts)

      buy.address == usdg.address and is_binary(sell.route) ->
        quote_rh_direct(sell.route, sell, buy, amt_in, blk, opts)

      is_binary(sell.route) and is_binary(buy.route) ->
        quote_rh_two_hop(sell, buy, usdg, amt_in, blk, opts)

      true ->
        {:error, :no_liquidity}
    end
  end

  defp fetch_base_swap_quotes(sell, buy, amt_in, blk, opts) do
    one_hop_specs = base_venue_specs(sell, buy, amt_in)
    two_hop_specs = base_two_hop_specs(sell, buy, amt_in)

    with {:ok, one_pairs} <- batch_read_specs(one_hop_specs, blk, opts) do
      one_hop = Enum.flat_map(one_pairs, fn {s, r} -> decode_venue(s, r, buy.decimals) end)
      two_hop = read_two_hop(two_hop_specs, buy.decimals, blk, opts)
      cross = maybe_quote_base_stock_cross_hop(sell, buy, amt_in, blk, opts)

      (one_hop ++ two_hop ++ cross)
      |> rank_quotes()
    end
  end

  defp read_two_hop(specs, decimals, blk, opts) do
    case batch_read_specs(specs, blk, opts) do
      {:ok, pairs} ->
        pairs
        |> Enum.flat_map(fn {s, r} -> decode_venue(s, r, decimals) end)
        |> best_per_two_hop_group()

      {:error, _} ->
        []
    end
  end

  defp maybe_quote_base_stock_cross_hop(sell, buy, amt_in, blk, opts) do
    usdc_addr = Catalog.usdc_address()
    sell_pool = Catalog.pool_address(sell)
    buy_pool = Catalog.pool_address(buy)
    stock? = sell.category == "stock" or buy.category == "stock"

    if stock? and sell_pool != usdc_addr and buy_pool != usdc_addr do
      with {:ok, usdc} <- Catalog.find_asset(:base, "USDC"),
           {:ok, hop1} <- best_base_one_hop(sell, usdc, amt_in, blk, opts),
           {:ok, hop2} <- best_base_one_hop(usdc, buy, hop1.amount_out, blk, opts) do
        mid_fmt = Rpc.format_units(hop1.amount_out, usdc.decimals)

        spec = %{
          venue_id: "base-cross-usdc",
          protocol: "#{hop1.protocol} + #{hop2.protocol}",
          label: "#{hop1.protocol} → #{hop2.protocol} (via USDC)",
          kind: :base_cross_two_hop,
          router: hop1.router,
          params: %{
            hops: 2,
            mid_symbol: "USDC",
            mid_address: usdc.address,
            mid_out: hop1.amount_out,
            formatted_mid_out: mid_fmt,
            path_symbols: [sell.symbol, "USDC", buy.symbol],
            hop1: hop1,
            hop2: hop2
          }
        }

        gas =
          if is_integer(hop1.gas_estimate) and is_integer(hop2.gas_estimate),
            do: hop1.gas_estimate + hop2.gas_estimate,
            else: nil

        [venue_entry(spec, hop2.amount_out, gas, buy.decimals)]
      else
        _ -> []
      end
    else
      []
    end
  end

  defp best_base_one_hop(sell, buy, amt_in, blk, opts) do
    specs = base_venue_specs(sell, buy, amt_in)

    with {:ok, pairs} <- batch_read_specs(specs, blk, opts),
         entries = Enum.flat_map(pairs, fn {s, r} -> decode_venue(s, r, buy.decimals) end),
         {:ok, [best | _]} <- rank_quotes(entries) do
      {:ok, best}
    end
  end

  defp batch_read_specs([], _blk, _opts), do: {:ok, []}

  defp batch_read_specs(specs, blk, opts) do
    chunks = Enum.chunk_every(specs, 8)

    {pairs, errs} =
      Enum.reduce(chunks, {[], 0}, fn chunk, {acc, err_count} ->
        case Multicall.read(Enum.map(chunk, & &1.call), blk, opts) do
          {:ok, raws} -> {acc ++ Enum.zip(chunk, raws), err_count}
          {:error, _} -> {acc, err_count + 1}
        end
      end)

    if pairs == [] and errs == length(chunks),
      do: {:error, :chain_unavailable},
      else: {:ok, pairs}
  end

  defp best_per_two_hop_group(entries) do
    entries
    |> Enum.group_by(&{&1.kind, &1.params[:mid_symbol]})
    |> Enum.map(fn {_key, group} ->
      Enum.min_by(group, &{-&1.amount_out, &1.gas_estimate || 0})
    end)
  end

  defp quote_rh_direct(rt, sell, buy, amt_in, blk, opts) do
    data =
      Call.encode("quoteExactIn(address,address,uint256)", [sell.address, buy.address, amt_in])

    case Rpc.call_uint(rt, data, blk, opts) do
      {:ok, out} when out > 0 ->
        spec = %{
          venue_id: "robinhood-stock-route",
          protocol: "Robinhood Stock Route",
          label: "Robinhood 24/7 Stock Route",
          kind: :robinhood_direct,
          router: rt,
          params: %{hops: 1, route: rt, path_symbols: [sell.symbol, buy.symbol]}
        }

        {:ok, [venue_entry(spec, out, nil, buy.decimals)]}

      {:ok, 0} ->
        {:error, :no_liquidity}

      err ->
        err
    end
  end

  defp quote_rh_two_hop(sell, buy, usdg, amt_in, blk, opts) do
    sig = "quoteExactIn(address,address,uint256)"

    with {:ok, u_out} when u_out > 0 <-
           Rpc.call_uint(
             sell.route,
             Call.encode(sig, [sell.address, usdg.address, amt_in]),
             blk,
             opts
           ),
         {:ok, out} when out > 0 <-
           Rpc.call_uint(
             buy.route,
             Call.encode(sig, [usdg.address, buy.address, u_out]),
             blk,
             opts
           ) do
      params = %{
        hops: 2,
        hop1_route: sell.route,
        hop2_route: buy.route,
        usdg_address: usdg.address,
        usdg_out: u_out,
        formatted_usdg_out: Rpc.format_units(u_out, usdg.decimals),
        path_symbols: [sell.symbol, "USDG", buy.symbol]
      }

      spec = %{
        venue_id: "robinhood-stock-route-2hop",
        protocol: "Robinhood Stock Route",
        label: "Robinhood 24/7 Stock Route (via USDG)",
        kind: :robinhood_two_hop,
        router: sell.route,
        params: params
      }

      {:ok, [venue_entry(spec, out, nil, buy.decimals)]}
    else
      {:ok, 0} -> {:error, :no_liquidity}
      err -> err
    end
  end

  defp base_venue_specs(sell, buy, amt_in) do
    r = Catalog.base_routers()
    sell_addr = Catalog.pool_address(sell)
    buy_addr = Catalog.pool_address(buy)
    stock? = sell.category == "stock" or buy.category == "stock"
    path_symbols = [sell.symbol, buy.symbol]

    uni =
      for {fee, lbl} <- @uniswap_v3_fees do
        %{
          venue_id: "uniswap-v3-#{fee}",
          protocol: "Uniswap V3",
          label: "Uniswap V3 (#{lbl})",
          kind: :uniswap_v3,
          router: r.uniswap_v3_router,
          params: %{fee: fee, path_symbols: path_symbols},
          call:
            {r.uniswap_v3_quoter,
             Call.encode("quoteExactInputSingle((address,address,uint256,uint24,uint160))", [
               {sell_addr, buy_addr, amt_in, fee, 0}
             ])}
        }
      end

    cl_deps =
      [{r.aerodrome_cl_quoter, r.aerodrome_cl_router, "aerodrome-cl", @aerodrome_cl_spacings}] ++
        if(stock?,
          do: [{r.aerodrome_cl_v3_quoter, r.aerodrome_cl_v3_router, "aerodrome-cl-v3", [1, 10]}],
          else: []
        )

    cl =
      for {q, rt, id, sps} <- cl_deps, sp <- sps do
        %{
          venue_id: "#{id}-#{sp}",
          protocol: "Aerodrome Slipstream",
          label: "Aerodrome Slipstream (tick #{sp})",
          kind: :aerodrome_cl,
          router: rt,
          params: %{tick_spacing: sp, path_symbols: path_symbols},
          call:
            {q,
             Call.encode("quoteExactInputSingle((address,address,uint256,int24,uint160))", [
               {sell_addr, buy_addr, amt_in, sp, 0}
             ])}
        }
      end

    meta =
      if stock? do
        for sp <- [1, 10],
            {:ok, pool} <- [StockPool.meta_address(sell_addr, buy_addr, sp)] do
          %{
            venue_id: "aerodrome-cl-meta-#{sp}",
            protocol: "Aerodrome Slipstream",
            label: "Aerodrome Slipstream MetaDEX (tick #{sp})",
            kind: :aerodrome_cl,
            quote_format: :metaquoter,
            router: r.aerodrome_meta_router,
            params: %{tick_spacing: sp, path_symbols: path_symbols},
            call:
              {r.aerodrome_meta_quoter,
               Call.encode("quoteExactInputSingleV3(address,address,uint256,uint160)", [
                 pool,
                 sell_addr,
                 amt_in,
                 0
               ])}
          }
        end
      else
        []
      end

    v2 =
      for {st, suf, name} <- [{false, "volatile", "Volatile"}, {true, "stable", "Stable"}] do
        %{
          venue_id: "aerodrome-v2-#{suf}",
          protocol: "Aerodrome V2",
          label: "Aerodrome V2 (#{name})",
          kind: :aerodrome_v2,
          router: r.aerodrome_v2_router,
          params: %{stable: st, factory: r.aerodrome_v2_factory, path_symbols: path_symbols},
          call:
            {r.aerodrome_v2_router,
             Call.encode("getAmountsOut(uint256,(address,address,bool,address)[])", [
               amt_in,
               [{sell_addr, buy_addr, st, r.aerodrome_v2_factory}]
             ])}
        }
      end

    uni ++ cl ++ meta ++ v2
  end

  defp base_two_hop_specs(sell, buy, amt_in) do
    r = Catalog.base_routers()
    sell_addr = Catalog.pool_address(sell)
    buy_addr = Catalog.pool_address(buy)

    mids =
      [{"USDC", Catalog.usdc_address()}, {"WETH", Catalog.weth_address()}]
      |> Enum.reject(fn {_sym, addr} -> addr == sell_addr or addr == buy_addr end)

    uni =
      for {mid_sym, mid_addr} <- mids,
          {:ok, sb} <- [Address.decode(sell_addr)],
          {:ok, mb} <- [Address.decode(mid_addr)],
          {:ok, bb} <- [Address.decode(buy_addr)],
          {f1, f2} <- @uniswap_v3_two_hop_fees do
        path =
          "0x" <>
            Base.encode16(
              <<sb::binary-size(20), f1::24, mb::binary-size(20), f2::24, bb::binary-size(20)>>,
              case: :lower
            )

        %{
          venue_id: "uniswap-v3-2hop-#{String.downcase(mid_sym)}-#{f1}-#{f2}",
          protocol: "Uniswap V3",
          label: "Uniswap V3 (via #{mid_sym})",
          kind: :uniswap_v3_two_hop,
          router: r.uniswap_v3_router,
          params: %{
            hops: 2,
            path: path,
            fee_1: f1,
            fee_2: f2,
            mid_symbol: mid_sym,
            mid_address: mid_addr,
            path_symbols: [sell.symbol, mid_sym, buy.symbol]
          },
          call:
            {r.uniswap_v3_quoter, Call.encode("quoteExactInput(bytes,uint256)", [path, amt_in])}
        }
      end

    v2 =
      for {mid_sym, mid_addr} <- mids,
          {s1, s2, mode_lbl} <- @aerodrome_v2_two_hop_modes do
        routes = [
          {sell_addr, mid_addr, s1, r.aerodrome_v2_factory},
          {mid_addr, buy_addr, s2, r.aerodrome_v2_factory}
        ]

        %{
          venue_id:
            "aerodrome-v2-2hop-#{String.downcase(mid_sym)}-#{if s1, do: "s", else: "v"}-#{if s2, do: "s", else: "v"}",
          protocol: "Aerodrome V2",
          label: "Aerodrome V2 (#{mode_lbl} via #{mid_sym})",
          kind: :aerodrome_v2_two_hop,
          router: r.aerodrome_v2_router,
          params: %{
            hops: 2,
            routes: routes,
            mid_symbol: mid_sym,
            mid_address: mid_addr,
            path_symbols: [sell.symbol, mid_sym, buy.symbol]
          },
          call:
            {r.aerodrome_v2_router,
             Call.encode("getAmountsOut(uint256,(address,address,bool,address)[])", [
               amt_in,
               routes
             ])}
        }
      end

    uni ++ v2
  end

  defp decode_venue(_, :reverted, _), do: []

  defp decode_venue(%{quote_format: :metaquoter} = s, <<out::256, sq::256, _::256>>, dec)
       when out > 0 and sq > @min_sqrt_ratio_limit and sq < @max_sqrt_ratio_limit,
       do: [venue_entry(s, out, nil, dec)]

  defp decode_venue(%{kind: k} = s, <<out::256, _::256, _::256, gas::256>>, dec)
       when k in [:uniswap_v3, :aerodrome_cl] and out > 0,
       do: [venue_entry(s, out, gas, dec)]

  defp decode_venue(
         %{kind: :uniswap_v3_two_hop} = s,
         <<out::256, _o1::256, _o2::256, gas::256, _tail::binary>>,
         dec
       )
       when out > 0,
       do: [venue_entry(s, out, gas, dec)]

  defp decode_venue(%{kind: :aerodrome_v2} = s, <<32::256, 2::256, _::256, out::256>>, dec)
       when out > 0,
       do: [venue_entry(s, out, nil, dec)]

  defp decode_venue(
         %{kind: :aerodrome_v2_two_hop} = s,
         <<32::256, 3::256, _::256, _mid::256, out::256>>,
         dec
       )
       when out > 0,
       do: [venue_entry(s, out, nil, dec)]

  defp decode_venue(_, _, _), do: []

  defp venue_entry(s, out, gas, dec) do
    %{
      venue_id: s.venue_id,
      protocol: s.protocol,
      label: s.label,
      kind: s.kind,
      router: s.router,
      amount_out: out,
      formatted_out: Rpc.format_units(out, dec),
      gas_estimate: gas,
      bps_vs_best: 0,
      params: s.params
    }
  end

  defp rank_quotes([]), do: {:error, :no_liquidity}

  defp rank_quotes(qs) do
    sorted = Enum.sort_by(qs, &{-&1.amount_out, &1.gas_estimate || 0})
    best = hd(sorted).amount_out
    {:ok, Enum.map(sorted, &%{&1 | bps_vs_best: div((&1.amount_out - best) * 10_000, best)})}
  end

  defp ratio_string(n, nd, d, dd) when n > 0 and d > 0,
    do: Rpc.format_units(div(n * Integer.pow(10, dd + 8), d * Integer.pow(10, nd)), 8)
end
