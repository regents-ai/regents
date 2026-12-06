defmodule Regents.Autolaunch.LabBidChainClient do
  @moduledoc false

  alias RegentChain.Address
  alias Regents.Autolaunch.{BidPrice, Lab, LabAbi, LabRpc}
  alias Regents.Autolaunch.Chain.{Abi, Rpc, StockVenue}
  alias Regents.Autolaunch.Stocks.Lab, as: StocksLab

  @type snapshot :: map()

  @spec balances(map()) :: {:ok, map()} | {:error, atom()}
  def balances(%{auction: auction, signer: signer, usdc: usdc?}) do
    with {:ok, held} <- currency_balance(auction, signer),
         {:ok, usdc_balance} <- usdc_balance(usdc?, signer, held.block, held.opts) do
      {:ok,
       %{
         currency: held.currency,
         currency_balance: held.currency_balance,
         usdc_balance: usdc_balance
       }}
    else
      :error -> {:error, :invalid_chain_response}
      {:error, reason} -> {:error, reason}
      _other -> {:error, :invalid_chain_response}
    end
  end

  @spec snapshot(%{auction: String.t(), signer: String.t(), max_price_q96: pos_integer()}) ::
          {:ok, snapshot()} | {:error, atom()}
  def snapshot(%{auction: auction, signer: signer, max_price_q96: max_price}) do
    with {:ok,
          %{
            auction: auction,
            config: config,
            block: block,
            opts: opts,
            currency: currency,
            currency_balance: currency_balance
          }} <- currency_balance(auction, signer),
         {:ok, token_allowance} <-
           LabRpc.call_uint(
             config,
             currency,
             "token",
             "allowance(address,address)",
             [signer, Lab.address!(config, :permit2)],
             block,
             opts
           ),
         {:ok, [permit2_amount, permit2_expiration, _nonce]} <-
           LabRpc.words(
             config,
             :permit2,
             "allowance(address,address,address)",
             [signer, currency, auction],
             3,
             block,
             opts
           ),
         {:ok, spacing} <- call_uint(config, auction, "tickSpacing()", [], block, opts),
         {:ok, floor} <- call_uint(config, auction, "floorPrice()", [], block, opts),
         {:ok, start_block} <- call_uint(config, auction, "startBlock()", [], block, opts),
         :ok <- in_time(block, start_block),
         {:ok, end_block} <- call_uint(config, auction, "endBlock()", [], block, opts),
         {:ok, clearing} <- clearing_price(config, auction, start_block, block, opts),
         {:ok, cap} <- call_uint(config, auction, "MAX_BID_PRICE()", [], block, opts),
         limits = %{
           tick_spacing_q96: spacing,
           floor_price_q96: floor,
           clearing_price_q96: clearing,
           max_bid_price_q96: cap
         },
         {:ok, aligned} <- BidPrice.align(max_price, limits),
         {:ok, prev_tick_price_q96} <-
           StockVenue.tick_predecessor(Lab.abi!(config, :auction), auction, aligned, block, opts) do
      {:ok,
       Map.merge(limits, %{
         auction: auction,
         currency: currency,
         currency_balance: currency_balance,
         token_allowance: token_allowance,
         permit2_amount: permit2_amount,
         permit2_expiration: permit2_expiration,
         prev_tick_price_q96: prev_tick_price_q96,
         predecessor_source: "bounded local auction tick walk",
         permit2: Lab.address!(config, :permit2),
         end_block: end_block,
         block: block
       })}
    else
      :error -> {:error, :invalid_chain_response}
      {:error, reason} -> {:error, reason}
      _other -> {:error, :invalid_chain_response}
    end
  end

  def usdc_snapshot(%{stock: stock, signer: signer, usdc_amount: usdc_amount, version: version}) do
    with {:ok, config} <- StocksLab.current(),
         {:ok, %{bid_adapter: adapter, launchpad: launchpad, abis: abis}} <-
           StocksLab.contracts(config, version),
         opts = StocksLab.rpc_opts(config),
         {:ok, block} <- Rpc.latest_block(opts),
         usdc = StocksLab.address!(config, :usdc),
         :ok <- LabRpc.ensure_contract(adapter, block, opts),
         {:ok, [admitted, _decimals, route_word]} <-
           Rpc.call_words(
             launchpad,
             LabAbi.encode(abis["launchpad"], "stockAdmission(address)", [stock]),
             block,
             3,
             opts
           ),
         true <- admitted != 0,
         {:ok, route} <- Abi.word_address(route_word),
         erc20_abi = StocksLab.abi!(config, :erc20),
         {:ok, usdc_balance} <-
           Rpc.call_uint(
             usdc,
             LabAbi.encode(erc20_abi, "balanceOf(address)", [signer]),
             block,
             opts
           ),
         {:ok, usdc_allowance} <-
           Rpc.call_uint(
             usdc,
             LabAbi.encode(erc20_abi, "allowance(address,address)", [signer, adapter]),
             block,
             opts
           ),
         {:ok, stock_quote} <-
           Rpc.call_uint(
             route,
             LabAbi.encode(
               StocksLab.abi!(config, :route),
               "quoteExactIn(address,address,uint256)",
               [usdc, stock, usdc_amount]
             ),
             block,
             opts
           ) do
      {:ok,
       %{
         usdc: usdc,
         adapter: adapter,
         route: route,
         usdc_balance: usdc_balance,
         usdc_allowance: usdc_allowance,
         stock_quote: stock_quote
       }}
    else
      false -> {:error, :stock_not_admitted}
      :error -> {:error, :invalid_chain_response}
      {:error, :stocks_deployment_missing} -> {:error, :usdc_bids_unavailable}
      {:error, reason} -> {:error, reason}
      _other -> {:error, :invalid_chain_response}
    end
  end

  defp currency_balance(auction, signer) do
    with {:ok, auction} <- Address.normalize(auction),
         {:ok, config, block, opts} <- LabRpc.current([:regent, :permit2]),
         :ok <- LabRpc.ensure_contract(auction, block, opts),
         {:ok, currency} <-
           Rpc.call_address(
             auction,
             LabAbi.encode(Lab.abi!(config, :auction), "currency()", []),
             block,
             opts
           ),
         {:ok, currency_balance} <-
           LabRpc.call_uint(
             config,
             currency,
             "token",
             "balanceOf(address)",
             [signer],
             block,
             opts
           ) do
      {:ok,
       %{
         auction: auction,
         config: config,
         block: block,
         opts: opts,
         currency: currency,
         currency_balance: currency_balance
       }}
    end
  end

  defp in_time(%{number: number}, start_block) when number + 1 >= start_block, do: :ok
  defp in_time(_block, _start_block), do: {:error, :bid_preparation_unavailable}

  defp clearing_price(config, auction, start_block, %{number: number} = block, opts)
       when number < start_block,
       do: call_uint(config, auction, "clearingPrice()", [], block, opts)

  defp clearing_price(config, auction, _start_block, block, opts) do
    with {:ok, [clearing | _]} <-
           LabRpc.call_words(config, auction, "auction", "checkpoint()", [], 6, block, opts),
         do: {:ok, clearing}
  end

  defp usdc_balance(false, _signer, _block, _opts), do: {:ok, nil}

  defp usdc_balance(true, signer, block, opts) do
    with {:ok, config} <- StocksLab.current() do
      Rpc.call_uint(
        StocksLab.address!(config, :usdc),
        LabAbi.encode(StocksLab.abi!(config, :erc20), "balanceOf(address)", [signer]),
        block,
        opts
      )
    end
  end

  defp call_uint(config, address, sig, args, block, opts),
    do: LabRpc.call_uint(config, address, "auction", sig, args, block, opts)
end
