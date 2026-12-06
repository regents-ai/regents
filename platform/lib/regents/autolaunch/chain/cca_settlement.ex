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

  def tokens_claimed_signature, do: @tokens_claimed

  def bid(v, a, bid_id) do
    with {:ok, next_id} <- Rpc.call_uint(a, LabAbi.selector("nextBidId()"), v.block, v.opts),
         :ok <- if(bid_id < next_id, do: :ok, else: {:error, :bid_not_found}),
         {:ok, [sb, _, eb, mp, o_w, amt_q96, filled]} <-
           call_words(v, a, "bids(uint256)", [bid_id], @bid_record_words),
         {:ok, owner} <- Abi.word_address(o_w) do
      {:ok,
       %{
         id: bid_id,
         start_block: sb,
         exited_block: eb,
         max_price_q96: mp,
         owner: owner,
         amount: div(amt_q96, @q96),
         tokens_filled: filled
       }}
    else
      :error -> {:error, :invalid_chain_response}
      err -> err
    end
  end

  def graduated(a, blk, opts) do
    calls = [
      %{to: a, data: LabAbi.selector("checkpoint()")},
      %{to: a, data: LabAbi.selector("isGraduated()")}
    ]

    with {:ok, [_, g]} <- simulate_calls(%{rpc_url: opts[:rpc_url], block: blk}, calls),
         {:ok, w} <- returned_word(g),
         do: {:ok, w != 0}
  end

  def simulate(v, a, bid, end_blk) do
    ex_d = LabAbi.encode(v.abi, "exitBid(uint256)", [bid.id])
    cl_d = LabAbi.encode(v.abi, "claimTokens(uint256)", [bid.id])

    calls =
      for(
        sig <- ~w[checkpoint() isGraduated() clearingPrice() currencyRaised()],
        do: %{to: a, data: LabAbi.encode(v.abi, sig, [])}
      ) ++
        [%{to: a, data: ex_d, from: bid.owner}, %{to: a, data: cl_d, from: bid.owner}]

    with {:ok, [_, g_c, clr_c, r_c, ex_c, cl_c]} <- simulate_calls(v, calls),
         {:ok, g_w} <- returned_word(g_c),
         {:ok, clr} <- returned_word(clr_c),
         {:ok, raised} <- returned_word(r_c) do
      grad? = g_w != 0

      base = %{
        graduated?: grad?,
        final_clearing_price_q96: clr,
        currency_raised: raised,
        claim: claim_outcome(v.abi, a, cl_c, cl_d)
      }

      case exit_outcome(v.abi, a, ex_c) do
        {:ok, ev} ->
          {:ok, Map.put(base, :exit, exit_step("exitBid(uint256)", ex_d, nil, ev))}

        {:refused, :bid_needs_partial_exit} ->
          partial_exit(v, a, bid, %{clearing_price: clr, final_block: end_blk}, base)

        {:refused, :auction_not_ended} when grad? and clr > bid.max_price_q96 ->
          partial_exit(v, a, bid, %{clearing_price: clr, final_block: nil}, base)

        {:refused, r} ->
          {:ok, Map.put(base, :exit, {:refused, r})}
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
  def return_status(%{exit: {:refused, r}}), do: {:refused, r}

  def read_auction_state(v, a, bid_id, signer, hooks \\ %{}) do
    with :ok <- LabRpc.ensure_contract(a, v.block, v.opts),
         {:ok, eb} <- LabRpc.abi_uint(a, v.abi, "endBlock()", [], v.block, v.opts),
         {:ok, cb} <- LabRpc.abi_uint(a, v.abi, "claimBlock()", [], v.block, v.opts),
         {:ok, cur} <-
           Rpc.call_address(a, LabAbi.encode(v.abi, "currency()", []), v.block, v.opts),
         {:ok, extra} <- run_hook(hooks[:after_currency], cur, {:ok, %{}}),
         {:ok, bid} <- bid(v, a, bid_id),
         :ok <- run_hook(hooks[:check_bid], bid, :ok),
         {:ok, sim} <- simulate(v, a, bid, eb) do
      {:ok,
       sim
       |> Map.merge(%{
         auction: a,
         block: v.block,
         end_block: eb,
         claim_block: cb,
         currency: cur,
         bid: bid,
         signer: signer
       })
       |> Map.merge(extra)}
    else
      {:error, r} -> {:error, r}
      _ -> {:error, :invalid_chain_response}
    end
  end

  defp run_hook(nil, _, default), do: default
  defp run_hook(fun, arg, _), do: fun.(arg)

  def exited(abi, logs, a, id, owner),
    do:
      decode_event(abi, @bid_exited, logs, a, id, owner, fn [f, r], b ->
        %{tokens_filled: f, currency_refunded: r, block: b}
      end)

  def claimed(abi, logs, a, id, owner),
    do:
      decode_event(abi, @tokens_claimed, logs, a, id, owner, fn [t], b ->
        %{tokens_claimed: t, block: b}
      end)

  defp decode_event(abi, sig, logs, a, id, owner, build) do
    with {:ok, blk} <- LabRpc.block_from_logs(logs),
         {:ok, {[^id, o_w], data}} <- LabAbi.event_words(abi, sig, logs, a),
         {:ok, logged} <- Abi.word_address(o_w),
         true <- Address.equal?(logged, owner) do
      {:ok, build.(data, blk)}
    else
      {:error, r} -> {:error, r}
      _ -> :unverified
    end
  end

  defp partial_exit(v, a, bid, terms, base) do
    cl_d = LabAbi.encode(v.abi, "claimTokens(uint256)", [bid.id])

    with {:ok, hints} <- checkpoint_hints(v, a, bid, terms),
         data =
           LabAbi.encode(v.abi, "exitPartiallyFilledBid(uint256,uint64,uint64)", [
             bid.id,
             hints.last_fully_filled_block,
             hints.outbid_block
           ]),
         {:ok, [_, ex_c, cl_c]} <-
           simulate_calls(v, [
             %{to: a, data: LabAbi.encode(v.abi, "checkpoint()", [])},
             %{to: a, data: data, from: bid.owner},
             %{to: a, data: cl_d, from: bid.owner}
           ]) do
      ex =
        case exit_outcome(v.abi, a, ex_c) do
          {:ok, ev} -> exit_step("exitPartiallyFilledBid(uint256,uint64,uint64)", data, hints, ev)
          {:refused, :already_exited} -> {:refused, :already_exited}
          {:refused, _} -> {:refused, :bid_needs_partial_exit_hints_unavailable}
        end

      {:ok, Map.merge(base, %{exit: ex, claim: claim_outcome(v.abi, a, cl_c, cl_d)})}
    else
      {:error, r}
      when r in [
             :bid_needs_partial_exit_hints_unavailable,
             :price_history_long,
             :price_not_recorded
           ] ->
        {:ok, Map.put(base, :exit, {:refused, r})}

      err ->
        err
    end
  end

  defp checkpoint_hints(v, a, bid, terms) do
    max = bid.max_price_q96

    with {:ok, next_id} <- Rpc.call_uint(a, LabAbi.selector("nextBidId()"), v.block, v.opts),
         reads = %{
           bid_start: fn id ->
             with {:ok, [s | _]} <- call_words(v, a, "bids(uint256)", [id], @bid_record_words),
                  do: {:ok, s}
           end,
           checkpoint: fn blk ->
             with {:ok, [p, _, _, _, _, n]} <- call_words(v, a, "checkpoints(uint64)", [blk], 6),
                  do: {:ok, %{price: p, next: n}}
           end,
           last_bid: next_id - 1,
           at: v.block.number,
           key: {:erlang.phash2(v.rpc_url), a}
         },
         {:ok, filled} <-
           CcaLists.crossing(%{reads | key: {reads.key, max, :filled}}, bid, &(&1 < max)),
         {:ok, outbid} <- outbid_block(reads, filled, bid, terms),
         do: {:ok, %{last_fully_filled_block: filled.last, outbid_block: outbid}}
  end

  defp outbid_block(_, _, %{max_price_q96: p}, %{clearing_price: p}), do: {:ok, 0}

  defp outbid_block(reads, filled, %{max_price_q96: max}, %{final_block: final}) do
    case CcaLists.crossing(
           %{reads | key: {reads.key, max, :outbid}},
           %{id: filled.bid, start_block: filled.last},
           &(&1 <= max)
         ) do
      {:ok, %{following: :final}} when is_nil(final) -> {:error, :price_not_recorded}
      {:ok, %{following: :final}} -> {:ok, final}
      {:ok, %{following: outbid}} -> {:ok, outbid}
      err -> err
    end
  end

  defp exit_step(sig, data, hints, ev),
    do: %{
      signature: sig,
      data: data,
      hints: hints,
      tokens_filled: ev.tokens_filled,
      currency_refunded: ev.currency_refunded
    }

  defp exit_outcome(abi, a, %{"status" => "0x1", "logs" => logs}) do
    case LabAbi.event_words(abi, @bid_exited, logs, a) do
      {:ok, {[_, _], [f, r]}} -> {:ok, %{tokens_filled: f, currency_refunded: r}}
      :error -> {:refused, :invalid_chain_response}
    end
  end

  defp exit_outcome(_, _, call), do: {:refused, reverted_reason(call)}

  defp claim_outcome(abi, a, %{"status" => "0x1", "logs" => logs}, data) do
    case LabAbi.event_words(abi, @tokens_claimed, logs, a) do
      {:ok, {[_, _], [t]}} when t > 0 -> %{data: data, tokens_claimed: t}
      _ -> {:refused, :nothing_to_claim}
    end
  end

  defp claim_outcome(_, _, call, _), do: {:refused, reverted_reason(call)}

  defp reverted_reason(call) do
    case get_in(call, ["error", "data"]) || call["returnData"] do
      "0x" <> sel when byte_size(sel) >= 8 ->
        pfx = "0x" <> binary_part(sel, 0, 8)

        Enum.find_value(@errors, :settlement_reverted, fn {sig, r} ->
          LabAbi.selector(sig) == pfx && r
        end)

      _ ->
        :settlement_reverted
    end
  end

  defp returned_word(%{"status" => "0x1", "returnData" => data}) do
    with {:ok, [w]} <- LabAbi.decode_words(data), do: {:ok, w}
  end

  defp returned_word(_), do: {:error, :invalid_chain_response}

  defp simulate_calls(v, calls) do
    req = %{
      jsonrpc: "2.0",
      id: 1,
      method: "eth_simulateV1",
      params: [
        %{blockStateCalls: [%{calls: calls}], validation: false, traceTransfers: false},
        "0x" <> Integer.to_string(v.block.number, 16)
      ]
    }

    case Req.post(v.rpc_url,
           json: req,
           connect_options: [transport_opts: [inet6: true]],
           receive_timeout: @simulate_timeout,
           retry: false
         ) do
      {:ok, %{status: 200, body: %{"result" => [%{"calls" => res}]}}}
      when length(res) == length(calls) ->
        {:ok, res}

      _ ->
        {:error, :chain_unavailable}
    end
  rescue
    _ -> {:error, :chain_unavailable}
  end

  defp call_words(v, a, sig, args, n),
    do: LabRpc.abi_words(a, v.abi, sig, args, n, v.block, v.opts)
end
