defmodule Regents.Autolaunch.Trade.Quote do
  @moduledoc false
  alias RegentChain.Call
  alias Regents.Autolaunch.Chain.{Multicall, Rpc}
  alias Regents.Autolaunch.Earn.Amount
  alias Regents.Autolaunch.Trade.{Catalog, StockPool}

  @default_slippage_bps 50
  @max_slippage_bps 1000
  @uniswap_v3_fees [{100, "0.01%"}, {500, "0.05%"}, {3000, "0.30%"}, {10_000, "1.00%"}]
  @aerodrome_cl_spacings [1, 10, 50, 100, 200]
  @min_sqrt_ratio_limit 4_295_128_740
  @max_sqrt_ratio_limit 1_461_446_703_485_210_103_287_273_052_203_988_822_378_723_970_341
  @type venue_quote :: map()
  @type result :: map()

  def quote(params) when is_map(params) do
    with {:ok, ch} <- Catalog.normalize_chain(params[:chain]),
         {:ok, sell} <- Catalog.find_asset(ch, params[:sell]),
         {:ok, buy} <- Catalog.find_asset(ch, params[:buy]),
         true <- sell.address != buy.address or {:error, :same_asset},
         {:ok, amt_in} <- parse_amount(params[:amount], sell.decimals),
         {:ok, slip} <- parse_slippage(params[:slippage_bps]),
         {:ok, lab} <- Catalog.lab(ch),
         opts = Catalog.rpc_opts(ch, lab),
         {:ok, blk} <- Rpc.latest_block(opts),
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
    specs = base_venue_specs(sell, buy, amt_in)

    with {:ok, raws} <- Multicall.read(Enum.map(specs, & &1.call), blk, opts) do
      specs
      |> Enum.zip(raws)
      |> Enum.flat_map(fn {s, r} -> decode_venue(s, r, buy.decimals) end)
      |> rank_quotes()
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
          params: %{hops: 1, route: rt}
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
        formatted_usdg_out: Rpc.format_units(u_out, usdg.decimals)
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
    stock? = sell.category == "stock" or buy.category == "stock"

    uni =
      for {fee, lbl} <- @uniswap_v3_fees do
        %{
          venue_id: "uniswap-v3-#{fee}",
          protocol: "Uniswap V3",
          label: "Uniswap V3 (#{lbl})",
          kind: :uniswap_v3,
          router: r.uniswap_v3_router,
          params: %{fee: fee},
          call:
            {r.uniswap_v3_quoter,
             Call.encode("quoteExactInputSingle((address,address,uint256,uint24,uint160))", [
               {sell.address, buy.address, amt_in, fee, 0}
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
          params: %{tick_spacing: sp},
          call:
            {q,
             Call.encode("quoteExactInputSingle((address,address,uint256,int24,uint160))", [
               {sell.address, buy.address, amt_in, sp, 0}
             ])}
        }
      end

    meta =
      if stock? do
        for sp <- [1, 10],
            {:ok, pool} <- [StockPool.meta_address(sell.address, buy.address, sp)] do
          %{
            venue_id: "aerodrome-cl-meta-#{sp}",
            protocol: "Aerodrome Slipstream",
            label: "Aerodrome Slipstream MetaDEX (tick #{sp})",
            kind: :aerodrome_cl,
            quote_format: :metaquoter,
            router: r.aerodrome_meta_router,
            params: %{tick_spacing: sp},
            call:
              {r.aerodrome_meta_quoter,
               Call.encode("quoteExactInputSingleV3(address,address,uint256,uint160)", [
                 pool,
                 sell.address,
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
          params: %{stable: st, factory: r.aerodrome_v2_factory},
          call:
            {r.aerodrome_v2_router,
             Call.encode("getAmountsOut(uint256,(address,address,bool,address)[])", [
               amt_in,
               [{sell.address, buy.address, st, r.aerodrome_v2_factory}]
             ])}
        }
      end

    uni ++ cl ++ meta ++ v2
  end

  defp decode_venue(_, :reverted, _), do: []

  defp decode_venue(%{quote_format: :metaquoter} = s, <<out::256, sq::256, _::256>>, dec)
       when out > 0 and sq > @min_sqrt_ratio_limit and sq < @max_sqrt_ratio_limit,
       do: [venue_entry(s, out, nil, dec)]

  defp decode_venue(%{kind: k} = s, <<out::256, _::256, _::256, gas::256>>, dec)
       when k in [:uniswap_v3, :aerodrome_cl] and out > 0,
       do: [venue_entry(s, out, gas, dec)]

  defp decode_venue(%{kind: :aerodrome_v2} = s, <<32::256, 2::256, _::256, out::256>>, dec)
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
