defmodule Regents.Autolaunch.Chain.CcaSettlement do
  @moduledoc false

  alias RegentChain.Address
  alias Regents.Autolaunch.Chain.{Abi, CcaLists, Rpc}
  alias Regents.Autolaunch.{LabAbi, LabRpc}

  @q96 79_228_162_514_264_337_593_543_950_336
  @simulate_timeout 15_000
  @bid_record_words 7
  @bid_exited "BidExited(uint256,address,uint256,uint256)"
  @tokens_claimed "TokensClaimed(uint256,address,uint256)"

  @errors %{
    "AuctionIsNotOver()" => :auction_not_ended,
    "BidAlreadyExited()" => :already_exited,
    "CannotExitBid()" => :bid_needs_partial_exit,
    "NotClaimable()" => :claim_not_open,
    "NotGraduated()" => :nothing_to_claim,
    "BidNotExited()" => :bid_not_exited,
    "AuctionNotStarted()" => :auction_not_started,
    "InvalidLastFullyFilledCheckpointHint()" => :bid_needs_partial_exit_hints_unavailable,
    "InvalidOutbidBlockCheckpointHint()" => :bid_needs_partial_exit_hints_unavailable,
    "CannotPartiallyExitBidBeforeEndBlock()" => :auction_not_ended,
    "CannotPartiallyExitBidBeforeGraduation()" => :auction_not_ended
  }

  @type venue :: map()
  @type bid :: map()

  def tokens_claimed_signature, do: @tokens_claimed

  def bid(venue, auction, bid_id) do
    with {:ok, next_bid_id} <-
           Rpc.call_uint(auction, LabAbi.selector("nextBidId()"), venue.block, venue.opts),
         :ok <- if(bid_id < next_bid_id, do: :ok, else: {:error, :bid_not_found}),
         {:ok, [start_block, _, exited_block, max_price, owner_w, amount_q96, filled]} <-
           call_words(venue, auction, "bids(uint256)", [bid_id], @bid_record_words),
         {:ok, owner} <- Abi.word_address(owner_w) do
      {:ok,
       %{
         id: bid_id,
         start_block: start_block,
         exited_block: exited_block,
         max_price_q96: max_price,
         owner: owner,
         amount: div(amount_q96, @q96),
         tokens_filled: filled
       }}
    else
      :error -> {:error, :invalid_chain_response}
      {:error, reason} -> {:error, reason}
    end
  end

  def graduated(auction, block, opts) do
    calls = [
      %{to: auction, data: LabAbi.selector("checkpoint()")},
      %{to: auction, data: LabAbi.selector("isGraduated()")}
    ]

    with {:ok, [_, graduated]} <- simulate_calls(%{rpc_url: opts[:rpc_url], block: block}, calls),
         {:ok, word} <- returned_word(graduated),
         do: {:ok, word != 0}
  end

  def simulate(venue, auction, bid, end_block) do
    exit_data = LabAbi.encode(venue.abi, "exitBid(uint256)", [bid.id])
    claim_data = LabAbi.encode(venue.abi, "claimTokens(uint256)", [bid.id])

    calls = [
      %{to: auction, data: LabAbi.encode(venue.abi, "checkpoint()", [])},
      %{to: auction, data: LabAbi.encode(venue.abi, "isGraduated()", [])},
      %{to: auction, data: LabAbi.encode(venue.abi, "clearingPrice()", [])},
      %{to: auction, data: LabAbi.encode(venue.abi, "currencyRaised()", [])},
      %{to: auction, data: exit_data, from: bid.owner},
      %{to: auction, data: claim_data, from: bid.owner}
    ]

    with {:ok, [_, grad_c, clear_c, raised_c, exit_c, claim_c]} <- simulate_calls(venue, calls),
         {:ok, grad_w} <- returned_word(grad_c),
         {:ok, clearing_price} <- returned_word(clear_c),
         {:ok, currency_raised} <- returned_word(raised_c) do
      graduated? = grad_w != 0

      base = %{
        graduated?: graduated?,
        final_clearing_price_q96: clearing_price,
        currency_raised: currency_raised,
        claim: claim_outcome(venue.abi, auction, claim_c, claim_data)
      }

      case exit_outcome(venue.abi, auction, exit_c) do
        {:ok, event} ->
          {:ok, Map.put(base, :exit, exit_step("exitBid(uint256)", exit_data, nil, event))}

        {:refused, :bid_needs_partial_exit} ->
          partial_exit(
            venue,
            auction,
            bid,
            %{clearing_price: clearing_price, final_block: end_block},
            base
          )

        {:refused, :auction_not_ended} when graduated? and clearing_price > bid.max_price_q96 ->
          partial_exit(
            venue,
            auction,
            bid,
            %{clearing_price: clearing_price, final_block: nil},
            base
          )

        {:refused, reason} ->
          {:ok, Map.put(base, :exit, {:refused, reason})}
      end
    end
  end

  def return_status(%{exit: %{}}), do: :now
  def return_status(%{exit: {:refused, :price_not_recorded}}), do: :record

  def return_status(%{
        exit: {:refused, :auction_not_ended},
        graduated?: false,
        currency_raised: r
      }),
      do: {:minimum, r}

  def return_status(%{
        exit: {:refused, :auction_not_ended},
        final_clearing_price_q96: p,
        bid: %{max_price_q96: p}
      }),
      do: :buying

  def return_status(%{exit: {:refused, :auction_not_ended}}), do: :in
  def return_status(%{exit: {:refused, reason}}), do: {:refused, reason}

  def exited(abi, logs, auction, bid_id, owner),
    do:
      decode_event(abi, @bid_exited, logs, auction, bid_id, owner, fn [filled, ref], b ->
        %{tokens_filled: filled, currency_refunded: ref, block: b}
      end)

  def claimed(abi, logs, auction, bid_id, owner),
    do:
      decode_event(abi, @tokens_claimed, logs, auction, bid_id, owner, fn [tokens], b ->
        %{tokens_claimed: tokens, block: b}
      end)

  defp decode_event(abi, sig, logs, auction, bid_id, owner, build) do
    with {:ok, block} <- LabRpc.block_from_logs(logs),
         {:ok, {[^bid_id, owner_w], data}} <- LabAbi.event_words(abi, sig, logs, auction),
         {:ok, logged} <- Abi.word_address(owner_w),
         true <- Address.equal?(logged, owner) do
      {:ok, build.(data, block)}
    else
      {:error, reason} -> {:error, reason}
      _ -> :unverified
    end
  end

  defp partial_exit(venue, auction, bid, terms, base) do
    claim_data = LabAbi.encode(venue.abi, "claimTokens(uint256)", [bid.id])

    with {:ok, hints} <- checkpoint_hints(venue, auction, bid, terms),
         data =
           LabAbi.encode(venue.abi, "exitPartiallyFilledBid(uint256,uint64,uint64)", [
             bid.id,
             hints.last_fully_filled_block,
             hints.outbid_block
           ]),
         {:ok, [_, exit_c, claim_c]} <-
           simulate_calls(venue, [
             %{to: auction, data: LabAbi.encode(venue.abi, "checkpoint()", [])},
             %{to: auction, data: data, from: bid.owner},
             %{to: auction, data: claim_data, from: bid.owner}
           ]) do
      exit =
        case exit_outcome(venue.abi, auction, exit_c) do
          {:ok, event} ->
            exit_step("exitPartiallyFilledBid(uint256,uint64,uint64)", data, hints, event)

          {:refused, :already_exited} ->
            {:refused, :already_exited}

          {:refused, _} ->
            {:refused, :bid_needs_partial_exit_hints_unavailable}
        end

      {:ok,
       Map.merge(base, %{
         exit: exit,
         claim: claim_outcome(venue.abi, auction, claim_c, claim_data)
       })}
    else
      {:error, r}
      when r in [
             :bid_needs_partial_exit_hints_unavailable,
             :price_history_long,
             :price_not_recorded
           ] ->
        {:ok, Map.put(base, :exit, {:refused, r})}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp checkpoint_hints(venue, auction, bid, terms) do
    max = bid.max_price_q96

    with {:ok, next_id} <-
           Rpc.call_uint(auction, LabAbi.selector("nextBidId()"), venue.block, venue.opts),
         reads = %{
           bid_start: fn id ->
             with {:ok, [s | _]} <-
                    call_words(venue, auction, "bids(uint256)", [id], @bid_record_words),
                  do: {:ok, s}
           end,
           checkpoint: fn blk ->
             with {:ok, [p, _, _, _, _, n]} <-
                    call_words(venue, auction, "checkpoints(uint64)", [blk], 6),
                  do: {:ok, %{price: p, next: n}}
           end,
           last_bid: next_id - 1,
           at: venue.block.number,
           key: {:erlang.phash2(venue.rpc_url), auction}
         },
         {:ok, filled} <-
           CcaLists.crossing(%{reads | key: {reads.key, max, :filled}}, bid, &(&1 < max)),
         {:ok, outbid_block} <- outbid_block(reads, filled, bid, terms) do
      {:ok, %{last_fully_filled_block: filled.last, outbid_block: outbid_block}}
    end
  end

  defp outbid_block(_, _, %{max_price_q96: p}, %{clearing_price: p}), do: {:ok, 0}

  defp outbid_block(reads, filled, %{max_price_q96: max}, %{final_block: final_block}) do
    case CcaLists.crossing(
           %{reads | key: {reads.key, max, :outbid}},
           %{id: filled.bid, start_block: filled.last},
           &(&1 <= max)
         ) do
      {:ok, %{following: :final}} when is_nil(final_block) -> {:error, :price_not_recorded}
      {:ok, %{following: :final}} -> {:ok, final_block}
      {:ok, %{following: outbid}} -> {:ok, outbid}
      {:error, reason} -> {:error, reason}
    end
  end

  defp exit_step(sig, data, hints, event),
    do: %{
      signature: sig,
      data: data,
      hints: hints,
      tokens_filled: event.tokens_filled,
      currency_refunded: event.currency_refunded
    }

  defp exit_outcome(abi, auction, %{"status" => "0x1", "logs" => logs}) do
    case LabAbi.event_words(abi, @bid_exited, logs, auction) do
      {:ok, {[_, _], [filled, refunded]}} ->
        {:ok, %{tokens_filled: filled, currency_refunded: refunded}}

      :error ->
        {:refused, :invalid_chain_response}
    end
  end

  defp exit_outcome(_, _, call), do: {:refused, reverted_reason(call)}

  defp claim_outcome(abi, auction, %{"status" => "0x1", "logs" => logs}, data) do
    case LabAbi.event_words(abi, @tokens_claimed, logs, auction) do
      {:ok, {[_, _], [tokens]}} when tokens > 0 -> %{data: data, tokens_claimed: tokens}
      _ -> {:refused, :nothing_to_claim}
    end
  end

  defp claim_outcome(_, _, call, _), do: {:refused, reverted_reason(call)}

  defp reverted_reason(call) do
    data = get_in(call, ["error", "data"]) || call["returnData"]

    case data do
      "0x" <> sel when byte_size(sel) >= 8 ->
        match_error_selector("0x" <> binary_part(sel, 0, 8))

      _ ->
        :settlement_reverted
    end
  end

  defp match_error_selector(prefix),
    do:
      Enum.find_value(@errors, :settlement_reverted, fn {sig, r} ->
        LabAbi.selector(sig) == prefix && r
      end)

  defp returned_word(%{"status" => "0x1", "returnData" => data}) do
    with {:ok, [word]} <- LabAbi.decode_words(data), do: {:ok, word}
  end

  defp returned_word(_), do: {:error, :invalid_chain_response}

  defp simulate_calls(venue, calls) do
    request = %{
      jsonrpc: "2.0",
      id: 1,
      method: "eth_simulateV1",
      params: [
        %{blockStateCalls: [%{calls: calls}], validation: false, traceTransfers: false},
        "0x" <> Integer.to_string(venue.block.number, 16)
      ]
    }

    case Req.post(venue.rpc_url,
           json: request,
           connect_options: [transport_opts: [inet6: true]],
           receive_timeout: @simulate_timeout,
           retry: false
         ) do
      {:ok, %{status: 200, body: %{"result" => [%{"calls" => results}]}}}
      when length(results) == length(calls) ->
        {:ok, results}

      _ ->
        {:error, :chain_unavailable}
    end
  rescue
    _ -> {:error, :chain_unavailable}
  end

  defp call_words(venue, address, sig, args, count),
    do:
      Rpc.call_words(address, LabAbi.encode(venue.abi, sig, args), venue.block, count, venue.opts)
end
