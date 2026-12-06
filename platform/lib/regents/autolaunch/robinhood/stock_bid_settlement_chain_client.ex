defmodule Regents.Autolaunch.Robinhood.StockBidSettlementChainClient do
  @moduledoc false

  alias RegentChain.Address
  alias Regents.Autolaunch.Chain.{CcaSettlement, Rpc}
  alias Regents.Autolaunch.{LabAbi, LabRpc}
  alias Regents.Autolaunch.Robinhood.Lab

  @spec snapshot(map()) :: {:ok, map()} | {:error, atom()}
  def snapshot(%{auction: auction, bid_id: bid_id, signer: signer, owners: owners}) do
    with {:ok, config} <- Lab.current(),
         opts <- Lab.rpc_opts(config),
         {:ok, block} <- Rpc.latest_block(opts),
         :ok <- LabRpc.ensure_contract(auction, block, opts),
         venue <- %{
           abi: Lab.abi!(config, :auction),
           rpc_url: config.rpc_url,
           block: block,
           opts: opts
         },
         {:ok, end_block} <- call_uint(venue, auction, "endBlock()"),
         {:ok, claim_block} <- call_uint(venue, auction, "claimBlock()"),
         {:ok, stock} <-
           Rpc.call_address(auction, LabAbi.encode(venue.abi, "currency()", []), block, opts),
         {:ok, contracts} <- launchpad(config, auction, block, opts),
         {:ok, decimals} <- stock_decimals(contracts, stock, block, opts),
         {:ok, bid} <- CcaSettlement.bid(venue, auction, bid_id),
         :ok <-
           if(Enum.any?(owners, &Address.equal?(&1, bid.owner)),
             do: :ok,
             else: {:error, :not_your_bid}
           ),
         {:ok, simulated} <- CcaSettlement.simulate(venue, auction, bid, end_block) do
      {:ok,
       Map.merge(simulated, %{
         auction: auction,
         block: block,
         end_block: end_block,
         claim_block: claim_block,
         stock: stock,
         stock_decimals: decimals,
         bid: bid,
         signer: signer
       })}
    else
      :error -> {:error, :invalid_chain_response}
      {:error, reason} -> {:error, reason}
      _other -> {:error, :invalid_chain_response}
    end
  end

  defp launchpad(config, auction, block, opts) do
    Enum.reduce_while(Lab.versions(config), {:error, :auction_not_found}, fn version, missing ->
      {:ok, contracts} = Lab.contracts(config, version)
      data = LabAbi.encode(contracts.abis["launchpad"], "launchIdOfAuction(address)", [auction])

      case Rpc.call_uint(contracts.launchpad, data, block, opts) do
        {:ok, 0} -> {:cont, missing}
        {:ok, _id} -> {:halt, {:ok, contracts}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp stock_decimals(contracts, stock, block, opts) do
    data = LabAbi.encode(contracts.abis["launchpad"], "stockAdmission(address)", [stock])

    with {:ok, [_admitted, decimals, _route]} <-
           Rpc.call_words(contracts.launchpad, data, block, 3, opts),
         true <- decimals in 0..255 do
      {:ok, decimals}
    else
      {:error, reason} -> {:error, reason}
      _ -> {:error, :invalid_chain_response}
    end
  end

  defp call_uint(venue, address, sig),
    do: Rpc.call_uint(address, LabAbi.encode(venue.abi, sig, []), venue.block, venue.opts)
end
