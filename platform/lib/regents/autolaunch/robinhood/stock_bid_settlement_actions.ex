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

  @spec prepare(map(), String.t(), keyword()) :: {:ok, map()} | {:error, term()}
  def prepare(request, address, opts) do
    with {:ok, %{account: account, signer: signer}} <-
           LaunchOperations.signed_in_wallet(address, opts),
         do: review(request, signer, account.wallet_addresses)
  end

  @spec review(map(), String.t(), [String.t()]) :: {:ok, map()} | {:error, term()}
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

  @spec result(map(), String.t(), [map()]) :: map() | nil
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

  @spec return_status(map()) :: {:ok, term()} | {:error, term()}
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
