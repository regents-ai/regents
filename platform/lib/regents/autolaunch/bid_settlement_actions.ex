defmodule Regents.Autolaunch.BidSettlementActions do
  @moduledoc false
  require Ash.Query
  alias RegentChain.{Address, Review}
  alias Regents.Autolaunch.{Bid, Lab, LabAbi, LabRpc}
  alias Regents.Autolaunch.Chain.{CcaSettlement, Client, Rpc, StockVenue}
  alias Regents.Autolaunch.Stocks.LaunchOperations

  @domain Regents.Autolaunch
  @new_decimals 18

  def prepare(id, addr, opts) do
    with {:ok, %{actor: actor, signer: signer}} <-
           LaunchOperations.signed_in_wallet(addr, opts, Bid),
         {:ok, pos} <- owned_position(id, actor),
         do: review(pos, signer)
  end

  def review(pos, signer) do
    with {:ok, bid_id} <- onchain_bid_id(pos),
         {:ok, snap} <- snapshot(pos.auction_address, bid_id, signer),
         :ok <-
           if(Address.equal?(snap.bid.owner, pos.owner_address),
             do: :ok,
             else: unavailable(:not_your_bid)
           ),
         {:ok, steps} <-
           LaunchOperations.refusable(StockVenue.eligible_settlement_steps(snap), Bid),
         {:ok, config} <- lab() do
      a = pos.auction
      {ex, cl} = {Enum.find(steps, &(&1.name == "exit")), Enum.find(steps, &(&1.name == "claim"))}

      {:ok,
       %{
         chain: Client.chain(config),
         steps: Enum.map(steps, &Review.step(&1.name, snap.auction, &1.data)),
         facts: %{
           currency_symbol: a.quote_token_symbol,
           token_symbol: a.token_symbol,
           graduated: snap.graduated?,
           currency_refunded:
             ex && Rpc.format_units(ex.currency_refunded, a.quote_token_decimals),
           tokens_filled: ex && Rpc.format_units(ex.tokens_filled, @new_decimals),
           tokens_claimed: cl && Rpc.format_units(cl.tokens_claimed, @new_decimals)
         },
         block: snap.block.number,
         context: %{
           bid_id: pos.bid_id,
           auction_address: snap.auction,
           onchain_bid_id: snap.bid.id,
           owner: snap.bid.owner,
           currency_decimals: a.quote_token_decimals,
           claim_next?: not is_nil(cl)
         }
       }}
    end
  end

  def result(ctx, "exit", logs) do
    StockVenue.settlement_result(
      Lab,
      ctx.auction_address,
      ctx.onchain_bid_id,
      ctx.owner,
      "exit",
      logs,
      ctx.currency_decimals,
      fn ex, dec ->
        %{
          "tokens_filled" => "#{ex.tokens_filled}",
          "currency_refunded" => "#{ex.currency_refunded}",
          "currency_refunded_units" => Rpc.format_units(ex.currency_refunded, dec)
        }
      end
    )
  end

  def result(ctx, "claim", logs) do
    StockVenue.settlement_result(
      Lab,
      ctx.auction_address,
      ctx.onchain_bid_id,
      ctx.owner,
      "claim",
      logs,
      nil,
      fn cl, dec ->
        %{
          "tokens_claimed" => "#{cl.tokens_claimed}",
          "tokens_claimed_units" => Rpc.format_units(cl.tokens_claimed, dec)
        }
      end
    )
  end

  def result(_, _, _), do: nil

  def return_status(pos) do
    with {:ok, bid_id} <- onchain_bid_id(pos),
         {:ok, snap} <- snapshot(pos.auction_address, bid_id, pos.owner_address) do
      case CcaSettlement.return_status(snap) do
        {:refused, r} -> unavailable(r)
        st -> {:ok, st}
      end
    end
  end

  defp owned_position(id, actor) do
    with {:ok, uuid} when not is_nil(uuid) <- Ash.Type.UUID.cast_input(id, []),
         {:ok, pos} when not is_nil(pos) <-
           Bid
           |> Ash.Query.for_read(:mine, %{}, domain: @domain, actor: actor)
           |> Ash.Query.filter(id == ^uuid)
           |> Ash.read_one(domain: @domain, actor: actor) do
      {:ok, pos}
    else
      _ -> unavailable(:not_your_bid)
    end
  end

  defp onchain_bid_id(%{onchain_bid_id: id, auction_address: a})
       when is_binary(id) and is_binary(a), do: {:ok, String.to_integer(id)}

  defp onchain_bid_id(_), do: unavailable(:position_not_on_chain)

  defp snapshot(a, bid_id, signer),
    do: LaunchOperations.chain(chain_snapshot(a, bid_id, signer), Bid)

  defp lab, do: with({:error, _} <- Lab.current(), do: unavailable(:chain_unavailable))
  defp unavailable(r), do: LaunchOperations.unavailable(r, Bid)

  defp chain_snapshot(auction, bid_id, signer) when is_integer(bid_id) and bid_id >= 0 do
    with {:ok, a} <- Address.normalize(auction),
         {:ok, c, blk, o} <- LabRpc.current([:regent]),
         :ok <- LabRpc.ensure_contract(a, blk, o),
         v = %{
           abi: Lab.abi!(c, :auction),
           rpc_url: Application.fetch_env!(:regents, :base_read_rpc_url),
           block: blk,
           opts: o
         },
         {:ok, eb} <- LabRpc.abi_uint(a, v.abi, "endBlock()", [], blk, o),
         {:ok, cb} <- LabRpc.abi_uint(a, v.abi, "claimBlock()", [], blk, o),
         {:ok, cur} <- Rpc.call_address(a, LabAbi.encode(v.abi, "currency()", []), blk, o),
         {:ok, bid} <- CcaSettlement.bid(v, a, bid_id),
         {:ok, sim} <- CcaSettlement.simulate(v, a, bid, eb) do
      {:ok,
       Map.merge(sim, %{
         auction: a,
         block: blk,
         end_block: eb,
         claim_block: cb,
         currency: cur,
         bid: bid,
         signer: signer
       })}
    else
      {:error, r} -> {:error, r}
      _ -> {:error, :invalid_chain_response}
    end
  end
end
