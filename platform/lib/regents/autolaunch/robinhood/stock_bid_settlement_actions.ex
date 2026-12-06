defmodule Regents.Autolaunch.Robinhood.StockBidSettlementActions do
  @moduledoc false
  import Regents.Autolaunch.Stocks.LaunchOperations, only: [address: 2, chain: 1, unavailable: 1]

  alias RegentChain.{Address, Review}
  alias Regents.Autolaunch.Chain.{CcaSettlement, Client, Rpc, StockVenue}
  alias Regents.Autolaunch.{LabAbi, LabRpc}
  alias Regents.Autolaunch.Robinhood.Lab
  alias Regents.Autolaunch.Stocks.{Amounts, Assets, LaunchOperations}

  @new_decimals 18
  @uint256_max Integer.pow(2, 256) - 1

  def prepare(req, addr, opts) do
    case LaunchOperations.signed_in_wallet(addr, opts) do
      {:ok, %{account: acc, signer: s}} -> review(req, s, acc.wallet_addresses)
      err -> err
    end
  end

  def review(%{auction: a, bid_id: bid_id}, signer, wallets) do
    with {:ok, c} <- robinhood_lab(),
         {:ok, a} <- address(a, :invalid_auction),
         {:ok, bid_id} <- bid_id(bid_id),
         {:ok, snap} <- chain(chain_snapshot(a, bid_id, signer, wallets)),
         {:ok, asset} <- listed_stock(snap.stock),
         {:ok, steps} <- StockVenue.eligible_settlement_steps(snap, true) |> refusable() do
      dec = snap.stock_decimals
      {ex, cl} = {Enum.find(steps, &(&1.name == "exit")), Enum.find(steps, &(&1.name == "claim"))}

      {:ok,
       %{
         chain: Client.chain(c),
         steps: Enum.map(steps, &Review.step(&1.name, snap.auction, &1.data)),
         facts: %{
           stock_symbol: asset.symbol,
           graduated: snap.graduated?,
           bid_amount: Rpc.format_units(snap.bid.amount, dec),
           max_price: Amounts.format_cca_price(snap.bid.max_price_q96, dec, @new_decimals),
           final_price:
             Amounts.format_cca_price(snap.final_clearing_price_q96, dec, @new_decimals),
           stock_refunded: ex && Rpc.format_units(ex.currency_refunded, dec),
           tokens_filled: ex && Rpc.format_units(ex.tokens_filled, @new_decimals),
           tokens_claimed: cl && Rpc.format_units(cl.tokens_claimed, @new_decimals)
         },
         block: snap.block.number,
         context: %{
           auction: snap.auction,
           onchain_bid_id: snap.bid.id,
           owner: snap.bid.owner,
           stock_decimals: dec
         }
       }}
    end
  end

  def result(ctx, "exit", logs),
    do:
      StockVenue.settlement_result(
        Lab,
        ctx.auction,
        ctx.onchain_bid_id,
        ctx.owner,
        "exit",
        logs,
        ctx.stock_decimals,
        &%{"stock_refunded_units" => Rpc.format_units(&1.currency_refunded, &2)}
      )

  def result(ctx, "claim", logs),
    do:
      StockVenue.settlement_result(
        Lab,
        ctx.auction,
        ctx.onchain_bid_id,
        ctx.owner,
        "claim",
        logs,
        nil,
        &%{"tokens_claimed_units" => Rpc.format_units(&1.tokens_claimed, &2)}
      )

  def result(_, _, _), do: nil

  def return_status(%{auction: a, bid_id: bid_id, owner: owner}) do
    with {:ok, _} <- robinhood_lab(),
         {:ok, a} <- address(a, :invalid_auction),
         {:ok, bid_id} <- bid_id(bid_id),
         {:ok, snap} <- chain(chain_snapshot(a, bid_id, owner, [owner])) do
      case CcaSettlement.return_status(snap) do
        {:refused, r} -> unavailable(r)
        st -> {:ok, st}
      end
    end
  end

  defp bid_id(v) when is_integer(v) and v in 0..@uint256_max, do: {:ok, v}

  defp bid_id(v) when is_binary(v) and byte_size(v) <= 78 do
    case Integer.parse(v) do
      {id, ""} -> bid_id(id)
      _ -> unavailable(:bid_not_found)
    end
  end

  defp bid_id(_), do: unavailable(:bid_not_found)

  defp listed_stock(s) do
    case Assets.fetch(Lab.chain_id(), s) do
      {:ok, _} = ok -> ok
      _ -> unavailable(:stock_not_listed)
    end
  end

  defp robinhood_lab do
    case Lab.current() do
      {:ok, _} = ok -> ok
      _ -> unavailable(:robinhood_unavailable)
    end
  end

  defp refusable({:error, r}), do: unavailable(r)
  defp refusable(r), do: r

  defp chain_snapshot(a, bid_id, signer, owners) do
    with {:ok, c} <- Lab.current(),
         o = Lab.rpc_opts(c),
         {:ok, blk} <- Rpc.latest_block(o),
         :ok <- LabRpc.ensure_contract(a, blk, o),
         v = %{abi: Lab.abi!(c, :auction), rpc_url: c.rpc_url, block: blk, opts: o},
         {:ok, eb} <- LabRpc.abi_uint(a, v.abi, "endBlock()", [], blk, o),
         {:ok, cb} <- LabRpc.abi_uint(a, v.abi, "claimBlock()", [], blk, o),
         {:ok, stk} <- Rpc.call_address(a, LabAbi.encode(v.abi, "currency()", []), blk, o),
         {:ok, cs} <- launchpad(c, a, blk, o),
         {:ok, dec} <- stock_decimals(cs, stk, blk, o),
         {:ok, bid} <- CcaSettlement.bid(v, a, bid_id),
         :ok <-
           if(Enum.any?(owners, &Address.equal?(&1, bid.owner)),
             do: :ok,
             else: {:error, :not_your_bid}
           ),
         {:ok, sim} <- CcaSettlement.simulate(v, a, bid, eb) do
      {:ok,
       Map.merge(sim, %{
         auction: a,
         block: blk,
         end_block: eb,
         claim_block: cb,
         stock: stk,
         stock_decimals: dec,
         bid: bid,
         signer: signer
       })}
    else
      {:error, r} -> {:error, r}
      _ -> {:error, :invalid_chain_response}
    end
  end

  defp launchpad(c, a, blk, o) do
    Enum.reduce_while(Lab.versions(c), {:error, :auction_not_found}, fn ver, missing ->
      {:ok, cs} = Lab.contracts(c, ver)

      case LabRpc.abi_uint(
             cs.launchpad,
             cs.abis["launchpad"],
             "launchIdOfAuction(address)",
             [a],
             blk,
             o
           ) do
        {:ok, 0} -> {:cont, missing}
        {:ok, _} -> {:halt, {:ok, cs}}
        {:error, r} -> {:halt, {:error, r}}
      end
    end)
  end

  defp stock_decimals(cs, stk, blk, o) do
    with {:ok, [_, dec, _]} <-
           LabRpc.abi_words(
             cs.launchpad,
             cs.abis["launchpad"],
             "stockAdmission(address)",
             [stk],
             3,
             blk,
             o
           ),
         true <- dec in 0..255 do
      {:ok, dec}
    else
      {:error, r} -> {:error, r}
      _ -> {:error, :invalid_chain_response}
    end
  end
end
