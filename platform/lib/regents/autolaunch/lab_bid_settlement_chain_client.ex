defmodule Regents.Autolaunch.LabBidSettlementChainClient do
  @moduledoc false

  alias RegentChain.Address
  alias Regents.Autolaunch.Chain.{CcaSettlement, Rpc}
  alias Regents.Autolaunch.{Lab, LabAbi, LabRpc}

  @spec snapshot(map()) :: {:ok, map()} | {:error, atom()}
  def snapshot(%{auction: auction, bid_id: bid_id, signer: signer})
      when is_integer(bid_id) and bid_id >= 0 do
    with {:ok, auction} <- Address.normalize(auction),
         {:ok, config, block, opts} <- LabRpc.current([:regent]),
         :ok <- LabRpc.ensure_contract(auction, block, opts),
         venue <- %{
           abi: Lab.abi!(config, :auction),
           rpc_url: Application.fetch_env!(:regents, :base_read_rpc_url),
           block: block,
           opts: opts
         },
         {:ok, end_block} <- call_uint(venue, auction, "endBlock()"),
         {:ok, claim_block} <- call_uint(venue, auction, "claimBlock()"),
         {:ok, currency} <-
           Rpc.call_address(auction, LabAbi.encode(venue.abi, "currency()", []), block, opts),
         {:ok, bid} <- CcaSettlement.bid(venue, auction, bid_id),
         {:ok, simulated} <- CcaSettlement.simulate(venue, auction, bid, end_block) do
      {:ok,
       Map.merge(simulated, %{
         auction: auction,
         block: block,
         end_block: end_block,
         claim_block: claim_block,
         currency: currency,
         bid: bid,
         signer: signer
       })}
    else
      :error -> {:error, :invalid_chain_response}
      {:error, reason} -> {:error, reason}
      _other -> {:error, :invalid_chain_response}
    end
  end

  defp call_uint(venue, address, sig),
    do: Rpc.call_uint(address, LabAbi.encode(venue.abi, sig, []), venue.block, venue.opts)
end
