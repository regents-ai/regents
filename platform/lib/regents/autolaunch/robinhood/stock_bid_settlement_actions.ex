defmodule Regents.Autolaunch.Robinhood.StockBidSettlementActions do
  @moduledoc false
  import Regents.Autolaunch.Stocks.LaunchOperations,
    only: [address: 2, chain: 1, unavailable: 1]

  alias RegentChain.Review
  alias Regents.Autolaunch.Chain.{CcaSettlement, Client, Rpc, StockVenue}
  alias Regents.Autolaunch.Robinhood.{Lab, StockBidSettlementChainClient}
  alias Regents.Autolaunch.Stocks.{Amounts, Assets, LaunchOperations}

  @new_decimals 18
  @uint256_max Integer.pow(2, 256) - 1

  def prepare(request, address, opts) do
    with {:ok, %{account: account, signer: signer}} <-
           LaunchOperations.signed_in_wallet(address, opts),
         do: review(request, signer, account.wallet_addresses)
  end

  def review(%{auction: auction, bid_id: bid_id}, signer, wallets) do
    with {:ok, config} <- robinhood_lab(),
         {:ok, auction} <- address(auction, :invalid_auction),
         {:ok, bid_id} <- bid_id(bid_id),
         {:ok, snapshot} <- snapshot(auction, bid_id, signer, wallets),
         {:ok, asset} <- listed_stock(snapshot.stock),
         {:ok, steps} <-
           StockVenue.eligible_settlement_steps(snapshot, true) |> refusable() do
      decimals = snapshot.stock_decimals
      exit_step = Enum.find(steps, &(&1.name == "exit"))
      claim_step = Enum.find(steps, &(&1.name == "claim"))

      {:ok,
       %{
         chain: Client.chain(config),
         steps: Enum.map(steps, &Review.step(&1.name, snapshot.auction, &1.data)),
         facts: %{
           stock_symbol: asset.symbol,
           graduated: snapshot.graduated?,
           bid_amount: Rpc.format_units(snapshot.bid.amount, decimals),
           max_price:
             Amounts.format_cca_price(snapshot.bid.max_price_q96, decimals, @new_decimals),
           final_price:
             Amounts.format_cca_price(
               snapshot.final_clearing_price_q96,
               decimals,
               @new_decimals
             ),
           stock_refunded: exit_step && Rpc.format_units(exit_step.currency_refunded, decimals),
           tokens_filled: exit_step && Rpc.format_units(exit_step.tokens_filled, @new_decimals),
           tokens_claimed:
             claim_step && Rpc.format_units(claim_step.tokens_claimed, @new_decimals)
         },
         block: snapshot.block.number,
         context: %{
           auction: snapshot.auction,
           onchain_bid_id: snapshot.bid.id,
           owner: snapshot.bid.owner,
           stock_decimals: decimals
         }
       }}
    end
  end

  def result(context, "exit", logs) do
    StockVenue.settlement_result(
      Lab,
      context.auction,
      context.onchain_bid_id,
      context.owner,
      "exit",
      logs,
      context.stock_decimals,
      fn exit, decimals ->
        %{"stock_refunded_units" => Rpc.format_units(exit.currency_refunded, decimals)}
      end
    )
  end

  def result(context, "claim", logs) do
    StockVenue.settlement_result(
      Lab,
      context.auction,
      context.onchain_bid_id,
      context.owner,
      "claim",
      logs,
      nil,
      fn claim, decimals ->
        %{"tokens_claimed_units" => Rpc.format_units(claim.tokens_claimed, decimals)}
      end
    )
  end

  def result(_context, _record, _logs), do: nil

  def return_status(%{auction: auction, bid_id: bid_id, owner: owner}) do
    with {:ok, _config} <- robinhood_lab(),
         {:ok, auction} <- address(auction, :invalid_auction),
         {:ok, bid_id} <- bid_id(bid_id),
         {:ok, snapshot} <- snapshot(auction, bid_id, owner, [owner]) do
      case CcaSettlement.return_status(snapshot) do
        {:refused, reason} -> unavailable(reason)
        status -> {:ok, status}
      end
    end
  end

  defp bid_id(value) when is_integer(value) and value in 0..@uint256_max, do: {:ok, value}

  defp bid_id(value) when is_binary(value) and byte_size(value) <= 78 do
    case Integer.parse(value) do
      {id, ""} -> bid_id(id)
      _ -> unavailable(:bid_not_found)
    end
  end

  defp bid_id(_value), do: unavailable(:bid_not_found)

  defp listed_stock(stock) do
    case Assets.fetch(Lab.chain_id(), stock) do
      {:ok, asset} -> {:ok, asset}
      _ -> unavailable(:stock_not_listed)
    end
  end

  defp robinhood_lab do
    case Lab.current() do
      {:ok, config} -> {:ok, config}
      {:error, _} -> unavailable(:robinhood_unavailable)
    end
  end

  defp snapshot(auction, bid_id, signer, owners),
    do:
      chain(
        StockBidSettlementChainClient.snapshot(%{
          auction: auction,
          bid_id: bid_id,
          signer: signer,
          owners: owners
        })
      )

  defp refusable({:error, reason}), do: unavailable(reason)
  defp refusable(result), do: result
end

defmodule Regents.Autolaunch.Robinhood.StockBidSettlementChainClient do
  @moduledoc false
  alias RegentChain.Address
  alias Regents.Autolaunch.Chain.{CcaSettlement, Rpc}
  alias Regents.Autolaunch.{LabAbi, LabRpc}
  alias Regents.Autolaunch.Robinhood.Lab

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
