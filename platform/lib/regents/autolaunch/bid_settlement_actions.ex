defmodule Regents.Autolaunch.BidSettlementActions do
  @moduledoc false
  require Ash.Query
  alias RegentChain.{Address, Review}
  alias Regents.Autolaunch.{Bid, Lab, LabRpc}
  alias Regents.Autolaunch.Chain.{CcaSettlement, Client, Rpc, StockVenue}
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Stocks.{Amounts, Assets, LaunchOperations}

  @domain Regents.Autolaunch
  @new_decimals 18
  @uint256_max Integer.pow(2, 256) - 1

  def prepare(%{auction: _, bid_id: _} = req, addr, opts) do
    with {:ok, %{account: acc, signer: s}} <- LaunchOperations.signed_in_wallet(addr, opts),
         do: review(req, s, acc.wallet_addresses)
  end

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
         {:ok, c} <- LaunchOperations.lab(Lab, :chain_unavailable, Bid) do
      a = pos.auction
      {ex, cl} = split_steps(steps)

      {:ok,
       build_review(
         c,
         snap,
         steps,
         %{
           currency_symbol: a.quote_token_symbol,
           token_symbol: a.token_symbol,
           graduated: snap.graduated?,
           currency_refunded:
             ex && Rpc.format_units(ex.currency_refunded, a.quote_token_decimals),
           tokens_filled: ex && Rpc.format_units(ex.tokens_filled, @new_decimals),
           tokens_claimed: cl && Rpc.format_units(cl.tokens_claimed, @new_decimals)
         },
         %{
           bid_id: pos.bid_id,
           auction_address: snap.auction,
           onchain_bid_id: snap.bid.id,
           owner: snap.bid.owner,
           currency_decimals: a.quote_token_decimals,
           claim_next?: not is_nil(cl)
         }
       )}
    end
  end

  def review(%{auction: a, bid_id: bid_id}, signer, wallets) do
    with {:ok, c} <- robinhood_lab(),
         {:ok, a} <- LaunchOperations.address(a, :invalid_auction),
         {:ok, bid_id} <- rh_bid_id(bid_id),
         {:ok, snap} <- LaunchOperations.chain(rh_snapshot(a, bid_id, signer, wallets)),
         {:ok, asset} <- listed_stock(snap.stock),
         {:ok, steps} <-
           StockVenue.eligible_settlement_steps(snap, true) |> LaunchOperations.refusable() do
      dec = snap.stock_decimals
      {ex, cl} = split_steps(steps)

      {:ok,
       build_review(
         c,
         snap,
         steps,
         %{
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
         %{
           auction: snap.auction,
           onchain_bid_id: snap.bid.id,
           owner: snap.bid.owner,
           stock_decimals: dec
         }
       )}
    end
  end

  def result(%{stock_decimals: sdec} = ctx, step, logs) when step in ["exit", "claim"] do
    {dec, fmt} =
      if step == "exit",
        do: {sdec, &%{"stock_refunded_units" => Rpc.format_units(&1.currency_refunded, &2)}},
        else: {nil, &%{"tokens_claimed_units" => Rpc.format_units(&1.tokens_claimed, &2)}}

    StockVenue.settlement_result(
      RobinhoodLab,
      ctx.auction,
      ctx.onchain_bid_id,
      ctx.owner,
      step,
      logs,
      dec,
      fmt
    )
  end

  def result(%{currency_decimals: cdec} = ctx, step, logs) when step in ["exit", "claim"] do
    {dec, fmt} =
      if step == "exit",
        do:
          {cdec,
           &%{
             "tokens_filled" => "#{&1.tokens_filled}",
             "currency_refunded" => "#{&1.currency_refunded}",
             "currency_refunded_units" => Rpc.format_units(&1.currency_refunded, &2)
           }},
        else:
          {nil,
           &%{
             "tokens_claimed" => "#{&1.tokens_claimed}",
             "tokens_claimed_units" => Rpc.format_units(&1.tokens_claimed, &2)
           }}

    StockVenue.settlement_result(
      Lab,
      ctx.auction_address,
      ctx.onchain_bid_id,
      ctx.owner,
      step,
      logs,
      dec,
      fmt
    )
  end

  def result(_, _, _), do: nil

  def return_status(%{auction: a, bid_id: bid_id, owner: owner}) do
    with {:ok, _} <- robinhood_lab(),
         {:ok, a} <- LaunchOperations.address(a, :invalid_auction),
         {:ok, bid_id} <- rh_bid_id(bid_id),
         {:ok, snap} <- LaunchOperations.chain(rh_snapshot(a, bid_id, owner, [owner])),
         do: finish_return_status(snap, &LaunchOperations.unavailable/1)
  end

  def return_status(pos) do
    with {:ok, bid_id} <- onchain_bid_id(pos),
         {:ok, snap} <- snapshot(pos.auction_address, bid_id, pos.owner_address),
         do: finish_return_status(snap, &unavailable/1)
  end

  defp finish_return_status(snap, refuse) do
    case CcaSettlement.return_status(snap) do
      {:refused, r} -> refuse.(r)
      st -> {:ok, st}
    end
  end

  defp split_steps(steps),
    do: {Enum.find(steps, &(&1.name == "exit")), Enum.find(steps, &(&1.name == "claim"))}

  defp build_review(c, snap, steps, facts, ctx),
    do: %{
      chain: Client.chain(c),
      steps: Enum.map(steps, &Review.step(&1.name, snap.auction, &1.data)),
      facts: facts,
      block: snap.block.number,
      context: ctx
    }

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

  defp rh_bid_id(v) when is_integer(v) and v in 0..@uint256_max, do: {:ok, v}

  defp rh_bid_id(v) when is_binary(v) and byte_size(v) <= 78 do
    case Integer.parse(v) do
      {id, ""} -> rh_bid_id(id)
      _ -> LaunchOperations.unavailable(:bid_not_found)
    end
  end

  defp rh_bid_id(_), do: LaunchOperations.unavailable(:bid_not_found)

  defp listed_stock(s) do
    case Assets.fetch(RobinhoodLab.chain_id(), s) do
      {:ok, _} = ok -> ok
      _ -> LaunchOperations.unavailable(:stock_not_listed)
    end
  end

  defp snapshot(a, bid_id, signer),
    do: LaunchOperations.chain(chain_snapshot(a, bid_id, signer), Bid)

  defp robinhood_lab, do: LaunchOperations.lab(RobinhoodLab, :robinhood_unavailable)
  defp unavailable(r), do: LaunchOperations.unavailable(r, Bid)

  defp chain_snapshot(auction, bid_id, signer) when is_integer(bid_id) and bid_id >= 0 do
    with {:ok, a} <- Address.normalize(auction),
         {:ok, c, blk, o} <- LabRpc.current([:regent]) do
      v = %{
        abi: Lab.abi!(c, :auction),
        rpc_url: Application.fetch_env!(:regents, :base_read_rpc_url),
        block: blk,
        opts: o
      }

      CcaSettlement.read_auction_state(v, a, bid_id, signer)
    else
      {:error, r} -> {:error, r}
      _ -> {:error, :invalid_chain_response}
    end
  end

  defp rh_snapshot(a, bid_id, signer, owners) do
    with {:ok, c} <- RobinhoodLab.current(),
         o = RobinhoodLab.rpc_opts(c),
         {:ok, blk} <- Rpc.latest_block(o) do
      v = %{abi: RobinhoodLab.abi!(c, :auction), rpc_url: c.rpc_url, block: blk, opts: o}

      CcaSettlement.read_auction_state(v, a, bid_id, signer, %{
        after_currency: fn stk ->
          with {:ok, cs} <- rh_launchpad(c, a, blk, o),
               {:ok, dec} <-
                 StockVenue.stock_decimals(cs.launchpad, cs.abis["launchpad"], stk, blk, o),
               do: {:ok, %{stock: stk, stock_decimals: dec}}
        end,
        check_bid: fn bid ->
          if Enum.any?(owners, &Address.equal?(&1, bid.owner)),
            do: :ok,
            else: {:error, :not_your_bid}
        end
      })
    end
  end

  defp rh_launchpad(c, a, blk, o) do
    Enum.reduce_while(RobinhoodLab.versions(c), {:error, :auction_not_found}, fn ver, missing ->
      {:ok, cs} = RobinhoodLab.contracts(c, ver)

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
end
