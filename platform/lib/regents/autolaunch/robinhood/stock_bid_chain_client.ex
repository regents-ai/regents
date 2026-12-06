defmodule Regents.Autolaunch.Robinhood.StockBidChainClient do
  @moduledoc false

  alias RegentChain.Address
  alias Regents.Autolaunch.BidPrice
  alias Regents.Autolaunch.Chain.{Abi, Rpc, StockVenue}
  alias Regents.Autolaunch.{LabAbi, LabRpc}
  alias Regents.Autolaunch.Robinhood.{BlockClock, Lab}
  alias Regents.Autolaunch.Robinhood.LabAbi, as: RobinhoodLabAbi

  @spec snapshot(map()) :: {:ok, map()} | {:error, atom()}
  def snapshot(%{auction: auction, signer: signer, usdg_amount: usdg_amount, max_price_q96: max}) do
    with {:ok, config} <- Lab.current(),
         opts = Lab.rpc_opts(config),
         adapter = Lab.address!(config, :bid_adapter),
         launchpad = Lab.address!(config, :stocks_launchpad),
         usdg = Lab.address!(config, :usdg),
         {:ok, block} <- Rpc.latest_block(opts),
         {:ok, clock} <- BlockClock.read(block, opts),
         :ok <- LabRpc.ensure_contract(adapter, block, opts),
         :ok <- LabRpc.ensure_contract(auction, block, opts),
         :ok <- adapter_bound(config, adapter, launchpad, usdg, block, opts),
         {:ok, stock} <- auction_stock(config, auction, block, opts),
         {:ok, words} <-
           lp_call(config, :words, "stockAdmission(address)", [stock], 3, block, opts),
         {:ok, admission} <- StockVenue.stock_admission(words, true),
         {:ok, route} <-
           if(admission.route,
             do: {:ok, admission.route},
             else: {:error, :stock_route_unavailable}
           ),
         {:ok, usdg_balance} <-
           erc20_uint(config, usdg, "balanceOf(address)", [signer], block, opts),
         {:ok, usdg_allowance} <-
           erc20_uint(config, usdg, "allowance(address,address)", [signer, adapter], block, opts),
         {:ok, stock_quote} <-
           Rpc.call_uint(
             route,
             LabAbi.encode(
               Lab.abi!(config, :stock_route),
               "quoteExactIn(address,address,uint256)",
               [usdg, stock, usdg_amount]
             ),
             block,
             opts
           ),
         {:ok, facts} <- auction_facts(config, auction, clock, block, opts),
         {:ok, aligned} <- if(max, do: BidPrice.align(max, facts), else: {:ok, nil}),
         {:ok, prev_tick} <-
           if(aligned,
             do:
               StockVenue.tick_predecessor(
                 Lab.abi!(config, :auction),
                 auction,
                 aligned,
                 block,
                 opts
               ),
             else: {:ok, 0}
           ) do
      {:ok,
       %{
         adapter: adapter,
         usdg: usdg,
         stock: stock,
         stock_decimals: admission.decimals,
         admission: admission,
         usdg_balance: usdg_balance,
         usdg_allowance: usdg_allowance,
         stock_quote: stock_quote,
         auction: Map.put(facts, :address, auction),
         requested_max_price_q96: max,
         max_price_q96: aligned,
         prev_tick_price_q96: prev_tick,
         predecessor_source: "bounded local auction tick walk",
         block: block,
         clock: clock
       }}
    else
      :error -> {:error, :invalid_chain_response}
      {:error, reason} -> {:error, reason}
      _other -> {:error, :invalid_chain_response}
    end
  end

  defp adapter_bound(config, adapter, launchpad, usdg, block, opts) do
    abi = Lab.abi!(config, :bid_adapter)

    with {:ok, bound_lp} <-
           Rpc.call_address(adapter, LabAbi.encode(abi, "launchpad()", []), block, opts),
         {:ok, bound_usdg} <-
           Rpc.call_address(adapter, LabAbi.encode(abi, "usdg()", []), block, opts),
         true <- Address.equal?(bound_lp, launchpad) and Address.equal?(bound_usdg, usdg) do
      :ok
    else
      false -> {:error, :lab_config_changed}
      {:error, reason} -> {:error, reason}
    end
  end

  defp auction_stock(config, auction, block, opts) do
    with {:ok, launch_id} <-
           lp_call(config, :uint, "launchIdOfAuction(address)", [auction], nil, block, opts),
         true <- launch_id > 0 || {:error, :unknown_auction},
         {:ok, record} <-
           lp_call(
             config,
             :words,
             "launches(uint256)",
             [launch_id],
             RobinhoodLabAbi.launch_record_words(),
             block,
             opts
           ),
         {:ok, stock} <- record |> Enum.at(2) |> Abi.word_address(),
         {:ok, currency} <-
           Rpc.call_address(
             auction,
             LabAbi.encode(Lab.abi!(config, :auction), "currency()", []),
             block,
             opts
           ),
         true <- Address.equal?(stock, currency) do
      {:ok, stock}
    else
      false -> {:error, :invalid_chain_response}
      :error -> {:error, :invalid_chain_response}
      {:error, reason} -> {:error, reason}
    end
  end

  defp auction_facts(config, auction, clock, block, opts) do
    abi = Lab.abi!(config, :auction)
    uint = &Rpc.call_uint(auction, LabAbi.encode(abi, &1, []), block, opts)

    with {:ok, spacing} <- uint.("tickSpacing()"),
         {:ok, floor} <- uint.("floorPrice()"),
         {:ok, cap} <- uint.("MAX_BID_PRICE()"),
         {:ok, stored} <- uint.("clearingPrice()"),
         {:ok, start_block} <- uint.("startBlock()"),
         {:ok, end_block} <- uint.("endBlock()"),
         {:ok, claim_block} <- uint.("claimBlock()"),
         {:ok, graduated} <-
           Rpc.call_bool(auction, LabAbi.encode(abi, "isGraduated()", []), block, opts),
         {:ok, simulated} <- simulated_clearing(abi, auction, start_block, clock, block, opts) do
      {:ok,
       %{
         tick_spacing_q96: spacing,
         floor_price_q96: floor,
         max_bid_price_q96: cap,
         stored_clearing_price_q96: stored,
         simulated_clearing_price_q96: simulated,
         clearing_price_q96: simulated || stored,
         clearing_price_source:
           if(simulated, do: "simulated checkpoint", else: "stored clearingPrice"),
         start_block: start_block,
         end_block: end_block,
         claim_block: claim_block,
         graduated: graduated
       }}
    end
  end

  defp simulated_clearing(_abi, _auction, start_block, clock, _block, _opts)
       when clock < start_block,
       do: {:ok, nil}

  defp simulated_clearing(abi, auction, _start_block, _clock, block, opts) do
    with {:ok, [clearing | _]} <-
           Rpc.call_words(auction, LabAbi.encode(abi, "checkpoint()", []), block, 6, opts),
         do: {:ok, clearing}
  end

  defp lp_call(config, :uint, sig, args, _count, block, opts),
    do:
      Rpc.call_uint(
        Lab.address!(config, :stocks_launchpad),
        LabAbi.encode(Lab.abi!(config, :stocks_launchpad), sig, args),
        block,
        opts
      )

  defp lp_call(config, :words, sig, args, count, block, opts),
    do:
      Rpc.call_words(
        Lab.address!(config, :stocks_launchpad),
        LabAbi.encode(Lab.abi!(config, :stocks_launchpad), sig, args),
        block,
        count,
        opts
      )

  defp erc20_uint(config, token, sig, args, block, opts),
    do: Rpc.call_uint(token, LabAbi.encode(Lab.abi!(config, :erc20), sig, args), block, opts)
end
