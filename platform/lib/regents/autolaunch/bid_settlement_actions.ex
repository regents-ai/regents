defmodule Regents.Autolaunch.BidSettlementActions do
  @moduledoc false

  require Ash.Query

  alias RegentChain.{Address, Review}
  alias Regents.Autolaunch.{Bid, Lab, LabBidSettlementChainClient}
  alias Regents.Autolaunch.Chain.{CcaSettlement, Client, Rpc, StockVenue}
  alias Regents.Autolaunch.Stocks.LaunchOperations

  @domain Regents.Autolaunch
  @new_decimals 18

  @spec prepare(String.t(), String.t(), keyword()) :: {:ok, map()} | {:error, term()}
  def prepare(bid_position_id, address, opts) do
    with {:ok, %{actor: actor, signer: signer}} <-
           LaunchOperations.signed_in_wallet(address, opts, Bid),
         {:ok, position} <- owned_position(bid_position_id, actor),
         do: review(position, signer)
  end

  @spec review(Ash.Resource.record(), String.t()) :: {:ok, map()} | {:error, term()}
  def review(position, signer) do
    with {:ok, bid_id} <- onchain_bid_id(position),
         {:ok, snapshot} <- snapshot(position.auction_address, bid_id, signer),
         :ok <-
           if(Address.equal?(snapshot.bid.owner, position.owner_address),
             do: :ok,
             else: unavailable(:not_your_bid)
           ),
         {:ok, steps} <-
           LaunchOperations.refusable(StockVenue.eligible_settlement_steps(snapshot), Bid),
         {:ok, config} <- lab() do
      auction = position.auction
      exit_step = Enum.find(steps, &(&1.name == "exit"))
      claim_step = Enum.find(steps, &(&1.name == "claim"))

      {:ok,
       %{
         chain: Client.chain(config),
         steps: Enum.map(steps, &Review.step(&1.name, snapshot.auction, &1.data)),
         facts: %{
           currency_symbol: auction.quote_token_symbol,
           token_symbol: auction.token_symbol,
           graduated: snapshot.graduated?,
           currency_refunded:
             exit_step &&
               Rpc.format_units(exit_step.currency_refunded, auction.quote_token_decimals),
           tokens_filled: exit_step && Rpc.format_units(exit_step.tokens_filled, @new_decimals),
           tokens_claimed:
             claim_step && Rpc.format_units(claim_step.tokens_claimed, @new_decimals)
         },
         block: snapshot.block.number,
         context: %{
           bid_id: position.bid_id,
           auction_address: snapshot.auction,
           onchain_bid_id: snapshot.bid.id,
           owner: snapshot.bid.owner,
           currency_decimals: auction.quote_token_decimals,
           claim_next?: not is_nil(claim_step)
         }
       }}
    end
  end

  @spec result(map(), String.t(), [map()]) :: map() | nil
  def result(context, "exit", logs) do
    StockVenue.settlement_result(
      Lab,
      context.auction_address,
      context.onchain_bid_id,
      context.owner,
      "exit",
      logs,
      context.currency_decimals,
      fn exit, decimals ->
        %{
          "tokens_filled" => Integer.to_string(exit.tokens_filled),
          "currency_refunded" => Integer.to_string(exit.currency_refunded),
          "currency_refunded_units" => Rpc.format_units(exit.currency_refunded, decimals)
        }
      end
    )
  end

  def result(context, "claim", logs) do
    StockVenue.settlement_result(
      Lab,
      context.auction_address,
      context.onchain_bid_id,
      context.owner,
      "claim",
      logs,
      nil,
      fn claim, decimals ->
        %{
          "tokens_claimed" => Integer.to_string(claim.tokens_claimed),
          "tokens_claimed_units" => Rpc.format_units(claim.tokens_claimed, decimals)
        }
      end
    )
  end

  def result(_context, _record, _logs), do: nil

  @spec return_status(map()) :: {:ok, term()} | {:error, term()}
  def return_status(position) do
    with {:ok, bid_id} <- onchain_bid_id(position),
         {:ok, snapshot} <- snapshot(position.auction_address, bid_id, position.owner_address) do
      case CcaSettlement.return_status(snapshot) do
        {:refused, reason} -> unavailable(reason)
        status -> {:ok, status}
      end
    end
  end

  defp owned_position(bid_position_id, actor) do
    with {:ok, uuid} when not is_nil(uuid) <- Ash.Type.UUID.cast_input(bid_position_id, []),
         {:ok, position} when not is_nil(position) <-
           Bid
           |> Ash.Query.for_read(:mine, %{}, domain: @domain, actor: actor)
           |> Ash.Query.filter(id == ^uuid)
           |> Ash.read_one(domain: @domain, actor: actor) do
      {:ok, position}
    else
      _ -> unavailable(:not_your_bid)
    end
  end

  defp onchain_bid_id(%{onchain_bid_id: id, auction_address: address})
       when is_binary(id) and is_binary(address),
       do: {:ok, String.to_integer(id)}

  defp onchain_bid_id(_position), do: unavailable(:position_not_on_chain)

  defp snapshot(auction_address, bid_id, signer) do
    LaunchOperations.chain(
      LabBidSettlementChainClient.snapshot(%{
        auction: auction_address,
        bid_id: bid_id,
        signer: signer
      }),
      Bid
    )
  end

  defp lab do
    case Lab.current() do
      {:ok, config} -> {:ok, config}
      {:error, _} -> unavailable(:chain_unavailable)
    end
  end

  defp unavailable(reason), do: LaunchOperations.unavailable(reason, Bid)
end
