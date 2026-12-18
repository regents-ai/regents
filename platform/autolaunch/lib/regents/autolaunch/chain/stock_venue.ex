defmodule Regents.Autolaunch.Chain.StockVenue do
  @moduledoc false
  alias RegentChain.Address
  alias Regents.Autolaunch.Chain.{Abi, CcaLists, CcaSettlement, Rpc}
  alias Regents.Autolaunch.{LabAbi, LabRpc}

  @new_decimals 18

  def stock_admission([adm, dec, rt], strict?) when adm in [0, 1] and dec in 0..255 do
    case {adm, Abi.word_address(rt), rt, strict?} do
      {1, {:ok, a}, _, _} -> {:ok, %{admitted: true, decimals: dec, route: a}}
      {0, {:ok, a}, _, _} -> {:ok, %{admitted: false, decimals: dec, route: a}}
      {0, :error, 0, _} -> {:ok, %{admitted: false, decimals: dec, route: nil}}
      {1, :error, 0, false} -> {:ok, %{admitted: true, decimals: dec, route: nil}}
      _ -> :error
    end
  end

  def stock_admission([adm, dec, rt], false) do
    case {Abi.word_address(rt), rt} do
      {{:ok, a}, _} -> {:ok, %{admitted: adm != 0, decimals: dec, route: a}}
      {:error, 0} -> {:ok, %{admitted: adm != 0, decimals: dec, route: nil}}
      _ -> :error
    end
  end

  def stock_admission(_, _), do: :error

  def launch_snapshot(%{
        lab: lab,
        launchpad_key: lp_k,
        hook_key: hk,
        stock: stk,
        strict?: strict?
      }) do
    with {:ok, c} <- lab.current(),
         {opts, lp, abi} = {lab.rpc_opts(c), lab.address!(c, lp_k), lab.abi!(c, lp_k)},
         {:ok, blk} <- Rpc.latest_block(opts),
         :ok <- LabRpc.ensure_contract(lp, blk, opts),
         {:ok, paused} <- LabRpc.abi_bool(lp, abi, "launchesPaused()", [], blk, opts),
         {:ok, ws} <- LabRpc.abi_words(lp, abi, "stockAdmission(address)", [stk], 3, blk, opts),
         {:ok, adm} <- stock_admission(ws, strict?) do
      {:ok,
       %{launchpad: lp, hook: lab.address!(c, hk), paused: paused, block: blk, admission: adm}}
    else
      {:error, r} -> {:error, r}
      _ -> {:error, :invalid_chain_response}
    end
  end

  def verify_launch(_, st, _, _, _) when st in [:pending, :reverted], do: {:ok, %{outcome: st}}

  def verify_launch(spec, {:success, logs}, signer, facts, c) do
    {lp, abi, opts, shape} =
      {spec.lab.address!(c, spec.launchpad_key), spec.lab.abi!(c, spec.launchpad_key),
       spec.lab.rpc_opts(c), spec.shape.(c)}

    with {:ok, blk} <- LabRpc.block_from_logs(logs),
         {:ok, ev} <- launch_created(logs, abi, spec.event_sig, lp),
         true <- Address.equal?(ev.launcher, signer) and Address.equal?(ev.stock, facts["stock"]),
         {:ok, ws} <-
           LabRpc.abi_words(
             lp,
             abi,
             "launches(uint256)",
             [ev.launch_id],
             shape.record_words,
             blk,
             opts
           ),
         true <- record_matches?(spec.record.(shape, ws), ev, spec.stock_field),
         {:ok, lid} <-
           LabRpc.abi_uint(lp, abi, "launchIdOfAuction(address)", [ev.auction], blk, opts),
         true <- lid == ev.launch_id do
      {:ok,
       %{
         outcome: :confirmed,
         result: %{
           "launch_id" => "#{ev.launch_id}",
           "new_token" => ev.new_token,
           "auction" => ev.auction,
           "stock" => ev.stock,
           "start_block" => "#{ev.start_block}",
           "end_block" => "#{ev.end_block}",
           "auction_inventory" => "#{ev.auction_inventory}",
           "migration_reserve" => "#{ev.migration_reserve}",
           "creator_vesting" => "#{ev.creator_vesting}",
           "local_block_hash" => blk.hash
         }
       }}
    else
      {:error, r} -> {:error, r}
      _ -> {:ok, %{outcome: :unverified}}
    end
  end

  def launch_created(logs, abi, sig, lp) do
    with {:ok, {[lid, lw, nw], [sw, aw, sb, eb, inv, res, vest]}} <-
           LabAbi.event_words(abi, sig, logs, lp),
         {:ok, lr} <- Abi.word_address(lw),
         {:ok, nt} <- Abi.word_address(nw),
         {:ok, stk} <- Abi.word_address(sw),
         {:ok, a} <- Abi.word_address(aw) do
      {:ok,
       %{
         launch_id: lid,
         launcher: lr,
         new_token: nt,
         stock: stk,
         auction: a,
         start_block: sb,
         end_block: eb,
         auction_inventory: inv,
         migration_reserve: res,
         creator_vesting: vest
       }}
    else
      _ -> :error
    end
  end

  defp record_matches?(rec, ev, stk_f) do
    pairs = [
      {:launcher, :launcher},
      {:new_token, :new_token},
      {:auction, :auction},
      {stk_f, :stock}
    ]

    Enum.all?(pairs, fn {f, k} ->
      match?({:ok, a} when a != "", Abi.word_address(Map.fetch!(rec, f))) and
        Address.equal?(elem(Abi.word_address(Map.fetch!(rec, f)), 1), Map.fetch!(ev, k))
    end) and rec.start_block == ev.start_block and rec.end_block == ev.end_block
  end

  def tick_predecessor(abi, a, max_p, blk, opts) do
    read_next = fn p ->
      with {:ok, [n, _]} <- LabRpc.abi_words(a, abi, "ticks(uint256)", [p], 2, blk, opts),
           do: {:ok, n}
    end

    with {:ok, fl} <- LabRpc.abi_uint(a, abi, "floorPrice()", [], blk, opts),
         {:ok, na} <- Rpc.call_uint(a, LabAbi.selector("nextActiveTickPrice()"), blk, opts),
         do: CcaLists.tick_hint(read_next, fl, na, max_p)
  end

  def address_logs(addr, sig, "0x" <> hex, blk, rpc) do
    f = %{
      address: addr,
      fromBlock: "0x0",
      toBlock: "0x" <> Integer.to_string(blk.number, 16),
      topics: [LabAbi.topic(sig), nil, "0x" <> String.pad_leading(hex, 64, "0")]
    }

    case Rpc.request("eth_getLogs", [f], rpc) do
      {:ok, logs} when is_list(logs) -> {:ok, logs}
      {:ok, _} -> {:error, :invalid_chain_response}
      err -> err
    end
  end

  def simulated_clearing(_, _, sb, clk, _, _) when clk < sb, do: {:ok, nil}

  def simulated_clearing(abi, a, _, _, blk, opts) do
    with {:ok, [cl | _]} <- LabRpc.abi_words(a, abi, "checkpoint()", [], 6, blk, opts),
         do: {:ok, cl}
  end

  def eligible_settlement_steps(snap, failed_ret? \\ false) do
    case snap do
      %{
        graduated?: false,
        exit: {:refused, :already_exited},
        bid: %{exited_block: eb, tokens_filled: 0}
      }
      when failed_ret? and eb > 0 ->
        {:error, :failed_bid_returned}

      %{exit: {:refused, :already_exited}, claim: %{} = cl} ->
        {:ok, [claim_step(cl)]}

      %{exit: {:refused, :price_not_recorded}} ->
        {:ok, [%{name: "record", data: LabAbi.selector("checkpoint()")}]}

      %{exit: %{} = ex, claim: %{} = cl} ->
        {:ok, [exit_step(ex), claim_step(cl)]}

      %{exit: %{} = ex, claim: {:refused, _}} ->
        {:ok, [exit_step(ex)]}

      %{exit: {:refused, :already_exited}, claim: {:refused, r}} ->
        {:error, r}

      %{exit: {:refused, r}} ->
        {:error, r}
    end
  end

  defp exit_step(ex),
    do: %{
      name: "exit",
      data: ex.data,
      tokens_filled: ex.tokens_filled,
      currency_refunded: ex.currency_refunded
    }

  defp claim_step(cl), do: %{name: "claim", data: cl.data, tokens_claimed: cl.tokens_claimed}

  def settlement_result(lab, a, bid_id, owner, "exit", logs, dec, refund_keys) do
    with {:ok, c} <- lab.current(),
         {:ok, ex} <- CcaSettlement.exited(lab.abi!(c, :auction), logs, a, bid_id, owner) do
      Map.merge(
        %{"tokens_filled_units" => Rpc.format_units(ex.tokens_filled, @new_decimals)},
        refund_keys.(ex, dec)
      )
    else
      _ -> nil
    end
  end

  def settlement_result(lab, a, bid_id, owner, "claim", logs, _, claim_keys) do
    with {:ok, c} <- lab.current(),
         {:ok, cl} <- CcaSettlement.claimed(lab.abi!(c, :auction), logs, a, bid_id, owner),
         do: claim_keys.(cl, @new_decimals),
         else: (_ -> nil)
  end

  def settlement_result(_, _, _, _, _, _, _, _), do: nil

  def decode_bid_words([_, _, eb, mp, o_w, amt_q96, filled]) do
    case Abi.word_address(o_w) do
      {:ok, owner} ->
        {:ok,
         %{
           owner: owner,
           exited_block: eb,
           exited: eb != 0,
           max_price_q96: mp,
           amount: Bitwise.bsr(amt_q96, 96),
           tokens_filled: filled
         }}

      :error ->
        {:error, :invalid_chain_response}
    end
  end

  def decode_bid_words(_), do: {:error, :invalid_chain_response}

  def stock_decimals(lp, abi, stk, blk, opts) do
    with {:ok, [_, dec, _]} <-
           LabRpc.abi_words(lp, abi, "stockAdmission(address)", [stk], 3, blk, opts),
         true <- dec in 0..255 do
      {:ok, dec}
    else
      {:error, r} -> {:error, r}
      _ -> {:error, :invalid_chain_response}
    end
  end
end
