defmodule Regents.Autolaunch.LabPositions do
  @moduledoc false

  require Ash.Query
  require Logger

  alias Regents.Account.Actors.System
  alias Regents.Autolaunch.Bid
  alias Regents.Autolaunch.Chain.{Rpc, StockVenue}
  alias Regents.Autolaunch.LabAbi

  @actor %System{}
  @domain Regents.Autolaunch

  @type reading :: %{bid_id: String.t(), status: Bid.status(), position: Bid.t()}

  @spec read([map()], [Bid.t()], String.t(), map(), map(), keyword()) ::
          {:ok, [reading()]} | {:error, term()}
  def read(abi, positions, auction_address, market, block, opts) do
    if block.number >= market.end_block and positions != [] do
      case Rpc.call_uint(auction_address, LabAbi.selector("nextBidId()"), block, opts) do
        {:ok, next_bid_id} ->
          issued_readings(abi, positions, auction_address, market, block, next_bid_id, opts)

        {:error, reason} ->
          Logger.warning(
            "Next bid id not read (#{inspect(reason)}); #{length(positions)} bids wait for the next pass"
          )

          {:ok, []}
      end
    else
      {:ok, []}
    end
  end

  defp issued_readings(abi, positions, auction_address, market, block, next_bid_id, opts) do
    {issued, unissued} =
      Enum.split_with(positions, &(String.to_integer(&1.onchain_bid_id) < next_bid_id))

    if unissued != [] do
      Logger.warning(
        "Auction #{auction_address} has not issued the stored bids " <>
          "#{Enum.map_join(unissued, ", ", & &1.onchain_bid_id)} (its next bid id is #{next_bid_id}); skipped"
      )
    end

    Enum.reduce_while(issued, {:ok, []}, fn position, {:ok, readings} ->
      case chain_bid(abi, auction_address, position, block, opts) do
        {:ok, bid} ->
          {:cont, {:ok, [reading(position, bid, market, block) | readings]}}

        {:error, :chain_unavailable} ->
          Logger.warning(
            "Bid #{position.bid_id} not read (chain_unavailable); " <>
              "#{length(issued) - length(readings)} bids wait for the next pass"
          )

          {:halt, {:ok, readings}}

        {:error, reason} ->
          Logger.warning(
            "Bid #{position.bid_id} not read (#{inspect(reason)}); skipped until the next pass"
          )

          {:cont, {:ok, readings}}
      end
    end)
  end

  @spec positions(String.t()) :: {:ok, [Bid.t()]} | {:error, term()}
  def positions(auction_id) do
    Bid
    # System projection of the fork's own record; no actor.
    |> Ash.Query.for_read(:mine, %{}, domain: @domain, authorize?: false)
    |> Ash.Query.filter(
      auction_id == ^auction_id and not is_nil(onchain_bid_id) and
        status not in [:returned, :claimed]
    )
    # System projection of the fork's own record; no actor.
    |> Ash.read(domain: @domain, authorize?: false)
  end

  @spec project([reading()]) :: {:ok, boolean()} | {:error, term()}
  def project(readings) do
    readings
    |> Enum.filter(&Bid.forward?(&1.position.status, &1.status))
    |> Enum.reduce_while({:ok, false}, fn reading, {:ok, _changed} ->
      case write(reading) do
        {:ok, _bid} -> {:cont, {:ok, true}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp write(%{position: stale, status: status} = reading) do
    Ash.transaction(Bid, fn ->
      with {:ok, position} <- locked(stale.bid_id),
           true <- Bid.forward?(position.status, status),
           {:ok, bid} <- upsert(position, status, reading) do
        bid
      else
        false -> stale
        {:error, reason} -> Ash.DataLayer.rollback(Bid, reason)
      end
    end)
  end

  defp locked(bid_id) do
    Bid
    # System projection of the fork's own record; no actor.
    |> Ash.Query.for_read(:mine, %{}, domain: @domain, authorize?: false)
    |> Ash.Query.filter(bid_id == ^bid_id)
    |> Ash.Query.lock(:for_update)
    # System projection of the fork's own record; no actor.
    |> Ash.read_one(domain: @domain, authorize?: false)
    |> case do
      {:ok, nil} -> {:error, :bid_not_found}
      other -> other
    end
  end

  defp upsert(position, status, reading) do
    filled =
      if reading.exited and reading.tokens_filled > 0,
        do: Rpc.format_units(reading.tokens_filled, 18),
        else: position.tokens_filled

    Bid
    |> Ash.Changeset.for_create(
      :project_lab,
      %{
        bid_id: position.bid_id,
        auction_id: position.auction_id,
        owner_address: position.owner_address,
        amount: position.amount,
        max_price: position.max_price,
        current_clearing_price: position.current_clearing_price,
        estimated_tokens_if_end_now: position.estimated_tokens_if_end_now,
        status: status,
        exited_at:
          if(is_nil(position.exited_at) and reading.exited,
            do: DateTime.utc_now(),
            else: position.exited_at
          ),
        claimed_at:
          if(is_nil(position.claimed_at) and status == :claimed,
            do: DateTime.utc_now(),
            else: position.claimed_at
          ),
        auction_address: position.auction_address,
        onchain_bid_id: position.onchain_bid_id,
        currency_refunded: position.currency_refunded,
        tokens_filled: filled,
        tokens_claimed: position.tokens_claimed
      },
      domain: @domain,
      actor: @actor
    )
    |> Ash.create()
  end

  defp chain_bid(abi, auction_address, position, block, opts) do
    with {:ok, words} <-
           Rpc.call_words(
             auction_address,
             LabAbi.encode(abi, "bids(uint256)", [String.to_integer(position.onchain_bid_id)]),
             block,
             7,
             opts
           ),
         do: StockVenue.decode_bid_words(words)
  end

  defp reading(position, bid, market, block) do
    %{
      bid_id: position.bid_id,
      position: position,
      exited: bid.exited,
      tokens_filled: bid.tokens_filled,
      status: status(position, bid, market, block)
    }
  end

  defp status(_position, %{exited: false}, _market, _block), do: :returnable

  defp status(_position, %{exited: true, tokens_filled: filled}, market, block) when filled > 0,
    do: if(block.number >= market.claim_block, do: :claimable, else: :awaiting_claim)

  defp status(position, %{exited: true, tokens_filled: 0}, _market, _block) do
    if position.status in [:awaiting_claim, :claimable, :claimed] or recorded_fill?(position),
      do: :claimed,
      else: :returned
  end

  defp recorded_fill?(%{tokens_filled: filled}) when is_binary(filled) and filled != "",
    do: Decimal.gt?(Decimal.new(filled), 0)

  defp recorded_fill?(_position), do: false
end
