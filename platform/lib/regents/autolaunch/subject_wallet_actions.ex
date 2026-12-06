defmodule Regents.Autolaunch.SubjectWalletActions do
  @moduledoc false
  alias RegentChain.{Address, Call, Review}
  alias Regents.Autolaunch.{Auction, BidActions, Lab, LabRpc, Pool}
  alias Regents.Autolaunch.Chain.{Abi, Client, Rpc}
  alias Regents.Autolaunch.Stocks.LaunchOperations

  @chain_id 8453
  @zero "0x0000000000000000000000000000000000000000"
  @protocol_share_bps 200
  @bps_denominator 10_000
  @subject_total_supply 100_000_000_000 * Integer.pow(10, 18)
  @kinds [:pay, :sweep]
  @sweep_reference "0x" <> String.duplicate("0", 64)
  @assets [:subject, :usdc, :regent]
  @decimals %{subject: 18, regent: 18, usdc: 6}
  @transient ~w[chain_unavailable invalid_chain_response invalid_block_header transaction_missing]a
  @splitter_abi_path Application.app_dir(:regents, "priv/autolaunch/abi/subject-splitter-v1.json")
  @receiver_abi_path Application.app_dir(:regents, "priv/autolaunch/abi/payment-receiver-v1.json")
  @external_resource @splitter_abi_path
  @external_resource @receiver_abi_path
  @pay_sig "pay(address,uint256,bytes32)"
  @sweep_sig "sweep(address)"
  @routed_sig "PaymentRouted(bytes32,bytes32,address,uint256,uint256,uint256)"
  @routed_topic "0x5f0ce8735b079c7c808fbe22a1dfe2481245f57da458da9cba18c7fd52f612e8"
  @splitter_reads %{
    subject: {"subject()", "0x0a59a98c"},
    usdc: {"usdc()", "0x3e413bee"},
    regent: {"regent()", "0x35cd696e"},
    treasury: {"treasury()", "0x61d027b3"},
    total_staked: {"totalStaked()", "0x817b1cd2"}
  }
  @receiver_reads %{
    splitter: {"splitter()", "0x3cd8045e"},
    beneficiary: {"beneficiary()", "0x38af3eed"},
    referral_bps: {"referralBps()", "0x1fbb6ff0"},
    note_editor: {"noteEditor()", "0xb73598e7"},
    receiver_note: {"receiverNote()", "0xe5738587"}
  }
  @reads Map.merge(@splitter_reads, @receiver_reads)

  @after_compile __MODULE__
  # sobelow_skip ["Traversal.FileModule"]
  def __after_compile__(_env, _bc) do
    sp = @splitter_abi_path |> File.read!() |> Jason.decode!()
    rc = @receiver_abi_path |> File.read!() |> Jason.decode!()
    for {_, {s, _}} <- @splitter_reads, do: Abi.declared!(sp, "function", s)
    for s <- [@pay_sig, @sweep_sig], do: Abi.declared!(rc, "function", s)
    for {k, {s, _}} <- @reads, k != :total_staked, do: Abi.declared!(rc, "function", s)
    Abi.declared!(rc, "event", @routed_sig)
  end

  def wallet_state(aid, addr) do
    with {:ok, signer} <- LaunchOperations.address(addr, :invalid_address, Auction),
         {:ok, sub} <- launch_split(aid),
         {:ok, snap} <- snapshot(sub, signer, nil, nil) do
      {:ok,
       %{
         signer: signer,
         auction_id: sub.auction_id,
         balances: Map.new(@assets, &{&1, units(snap.balances[&1], &1)}),
         receiver:
           snap.receiver &&
             %{
               address: snap.receiver.address,
               balances: Map.new(@assets, &{&1, units(snap.receiver.balances[&1], &1)})
             }
       }}
    end
  end

  def prepare(aid, addr, kind, params, opts) when kind in @kinds do
    case LaunchOperations.signed_in_wallet(addr, opts, Auction) do
      {:ok, %{signer: s}} -> review(aid, s, kind, params)
      err -> err
    end
  end

  def prepare(_, _, _, _, _), do: unavailable(:unknown_action)

  def review(aid, signer, kind, params) when kind in @kinds do
    with {:ok, asset} <- selected_asset(params),
         {:ok, amt} <- typed_amount(kind, params, asset),
         {:ok, c} <- lab(),
         {:ok, sub} <- actionable(aid),
         {:ok, snap} <- snapshot(sub, signer, kind, asset),
         {:ok, plan} <- planned(kind, asset, amt, snap) do
      tok = Map.fetch!(snap.splitter, asset)

      {:ok,
       %{
         signer: signer,
         chain: Client.chain(c),
         subject: tok,
         steps: steps(plan, snap, tok),
         facts: %{
           auction_id: sub.auction_id,
           kind: kind,
           asset: asset,
           receiver: snap.receiver.address,
           token: tok,
           amount_atomic: plan.amount,
           amount: units(plan.amount, asset),
           payment_reference: plan.payment_reference,
           allocation: allocation(plan, snap)
         }
       }}
    end
  end

  def review(_, _, _, _), do: unavailable(:unknown_action)
  def units(amt, asset) when is_binary(amt), do: amt |> String.to_integer() |> units(asset)
  def units(amt, asset), do: Rpc.format_units(amt, Map.fetch!(@decimals, asset))

  def result(%{kind: k, amount_atomic: rev} = f, logs) do
    with {:ok, {[ref_w, _note_w, tok_w], [g, 0, g]}} when g > 0 <-
           Abi.one_event(logs, @routed_topic, f.receiver, 3, 3),
         {:ok, tok} <- Abi.word_address(tok_w),
         true <- tok == f.token and word_hex(ref_w) == String.downcase(f.payment_reference),
         true <- k == :sweep or g == rev do
      units(g, f.asset)
    else
      _ -> nil
    end
  end

  defp word_hex(v),
    do: "0x" <> (v |> Integer.to_string(16) |> String.downcase() |> String.pad_leading(64, "0"))

  defp read_sel(id), do: @reads |> Map.fetch!(id) |> elem(1)

  defp planned(:pay, asset, amt, snap) do
    if amt <= snap.balances[asset] do
      ref = "0x" <> (32 |> :crypto.strong_rand_bytes() |> Base.encode16(case: :lower))
      data = Call.encode(@pay_sig, [snap.splitter[asset], amt, ref])
      {:ok, %{amount: amt, spender: snap.receiver.address, payment_reference: ref, data: data}}
    else
      unavailable(:amount_above_balance)
    end
  end

  defp planned(:sweep, asset, _, snap) do
    held = snap.receiver.balances[asset]

    if held > 0 do
      data = Call.encode(@sweep_sig, [snap.splitter[asset]])
      {:ok, %{amount: held, payment_reference: @sweep_reference, data: data}}
    else
      unavailable(:nothing_to_sweep)
    end
  end

  defp steps(plan, snap, tok) do
    appr =
      if is_binary(plan[:spender]),
        do: LabRpc.erc20_approve("approval", tok, plan.spender, plan.amount, snap.allowance),
        else: []

    appr ++ [Review.step("action", snap.receiver.address, plan.data)]
  end

  defp allocation(%{amount: g}, %{splitter: %{total_staked: staked}}) do
    skim = div(g * @protocol_share_bps, @bps_denominator)
    net = g - skim
    stakers = div(net * staked, @subject_total_supply)
    %{gross: g, skim: skim, net: net, stakers: stakers, treasury: net - stakers}
  end

  defp lab do
    case Lab.current() do
      {:ok, c} -> {:ok, c}
      {:error, _} -> unavailable(:chain_unavailable)
    end
  end

  defp snapshot(sub, signer, kind, asset) do
    req = %{
      splitter: sub.splitter_address,
      receiver: sub.canonical_receiver_address,
      signer: signer,
      token: asset && subject_asset_address(sub, asset),
      spender: if(kind == :pay, do: sub.canonical_receiver_address)
    }

    case rpc_snapshot(req) do
      {:ok, snap} -> snap |> put_addresses(sub) |> proved(sub, kind)
      err -> LaunchOperations.chain(err, Auction)
    end
  end

  defp proved(snap, sub, kind) do
    checks = [
      {snap.splitter.subject, sub.token_address, :splitter_subject_mismatch},
      {snap.splitter.usdc, Abi.usdc_address(), :splitter_usdc_mismatch},
      {snap.splitter.regent, Abi.regent_address(), :splitter_regent_mismatch},
      {snap.splitter.treasury, sub.treasury_address, :splitter_treasury_mismatch}
    ]

    with :ok <- check_bounds(checks),
         :ok <- canonical_receiver(snap, sub, kind),
         do: {:ok, snap}
  end

  defp canonical_receiver(%{receiver: nil}, _, k) when k in @kinds,
    do: unavailable(:canonical_receiver_unavailable)

  defp canonical_receiver(%{receiver: nil}, _, _), do: :ok

  defp canonical_receiver(%{receiver: r, splitter: s}, sub, _) do
    checks = [
      {r.splitter, s.address, :receiver_splitter_mismatch},
      {r.subject, sub.token_address, :receiver_subject_mismatch},
      {r.usdc, Abi.usdc_address(), :receiver_usdc_mismatch},
      {r.regent, Abi.regent_address(), :receiver_regent_mismatch},
      {r.treasury, s.treasury, :receiver_treasury_mismatch},
      {r.beneficiary, s.treasury, :receiver_not_canonical},
      {r.note_editor, s.treasury, :receiver_not_canonical}
    ]

    case check_bounds(checks) do
      :ok -> if r.referral_bps == 0, do: :ok, else: unavailable(:receiver_not_canonical)
      err -> err
    end
  end

  defp check_bounds(checks) do
    Enum.reduce_while(checks, :ok, fn {a, e, r}, :ok ->
      if is_binary(e) and Address.equal?(a, e), do: {:cont, :ok}, else: {:halt, unavailable(r)}
    end)
  end

  defp put_addresses(snap, sub) do
    {:ok, sp} = Address.normalize(sub.splitter_address)
    snap = put_in(snap, [:splitter, :address], sp)

    if snap.receiver do
      {:ok, rc} = Address.normalize(sub.canonical_receiver_address)
      put_in(snap, [:receiver, :address], rc)
    else
      snap
    end
  end

  defp launch_split(aid) do
    with {:ok, sub} <- launch_subject(aid),
         :ok <- if(sub.chain_id == @chain_id, do: :ok, else: unavailable(:subject_not_on_base)),
         :ok <- standard(sub.token_address, :subject_token_unavailable),
         :ok <- standard(sub.splitter_address, :subject_splitter_unavailable),
         :ok <- standard(sub.treasury_address, :subject_treasury_unavailable),
         do: {:ok, sub}
  end

  defp actionable(aid) do
    with {:ok, sub} <- launch_split(aid),
         :ok <- standard(sub.canonical_receiver_address, :canonical_receiver_unavailable),
         do: {:ok, sub}
  end

  defp launch_subject(aid) do
    with {:ok, a} <- revstake_launch(aid),
         {:ok, c} <- lab(),
         :ok <- if(c.chain_id == a.chain_id, do: :ok, else: unavailable(:review_network_mismatch)),
         {:ok, addrs} <- launch_addresses(a) do
      {:ok,
       %{
         auction_id: a.id,
         chain_id: a.chain_id,
         token_address: addrs.token,
         splitter_address: addrs.splitter,
         treasury_address: addrs.treasury,
         canonical_receiver_address: addrs.receiver
       }}
    end
  end

  defp revstake_launch(aid) do
    case Regents.Autolaunch.get_listed_auction(aid, actor: nil) do
      {:ok, %{kind: :agent} = a} -> {:ok, a}
      {:ok, _} -> unavailable(:subject_not_found)
      {:error, _} -> unavailable(:subject_unavailable)
    end
  end

  defp launch_addresses(a) do
    case Pool.payment_addresses(a) do
      {:ok, addrs} -> {:ok, addrs}
      {:error, :not_graduated} -> unavailable(:subject_splitter_unavailable)
      {:error, r} when r in @transient -> unavailable(:chain_unavailable)
      {:error, _} -> unavailable(:subject_unavailable)
    end
  end

  defp standard(addr, reason) do
    case Address.normalize(addr) do
      {:ok, a} when a != @zero -> :ok
      _ -> unavailable(reason)
    end
  end

  defp selected_asset(%{"asset" => a}) when a in ["subject", "usdc", "regent"],
    do: {:ok, String.to_existing_atom(a)}

  defp selected_asset(_), do: unavailable(:unsupported_asset)
  defp typed_amount(:sweep, _, _), do: {:ok, nil}

  defp typed_amount(:pay, params, asset) do
    amt = BidActions.atomic_amount(params["amount"], Map.fetch!(@decimals, asset))
    LaunchOperations.refusable(amt, Auction)
  end

  defp subject_asset_address(s, :subject), do: s.token_address
  defp subject_asset_address(_, :usdc), do: Abi.usdc_address()
  defp subject_asset_address(_, :regent), do: Abi.regent_address()
  defp unavailable(r), do: LaunchOperations.unavailable(r, Auction)

  defp rpc_snapshot(req) do
    with {:ok, c} <- Lab.current(),
         o = LabRpc.opts(c, "autolaunch payment card"),
         {:ok, blk} <- Rpc.latest_block(o),
         {:ok, sp} <- rpc_splitter(req.splitter, blk, o),
         {:ok, rc} <- rpc_receiver(req.receiver, sp, blk, o),
         {:ok, bals} <- per_asset(sp, &balance_of(&1, req.signer, blk, o)),
         {:ok, allow} <- allowance(req, blk, o),
         do: {:ok, %{splitter: sp, receiver: rc, balances: bals, allowance: allow}}
  end

  defp rpc_splitter(addr, blk, o) do
    with {:ok, b} <- addresses(addr, [:subject, :usdc, :regent, :treasury], blk, o),
         {:ok, st} <- Rpc.call_uint(addr, read_sel(:total_staked), blk, o),
         do: {:ok, Map.put(b, :total_staked, st)}
  end

  defp rpc_receiver(nil, _, _, _), do: {:ok, nil}

  defp rpc_receiver(addr, sp, blk, o) do
    keys = [:splitter, :subject, :usdc, :regent, :treasury, :beneficiary, :note_editor]

    with {:ok, b} <- addresses(addr, keys, blk, o),
         {:ok, bps} <- Rpc.call_uint(addr, read_sel(:referral_bps), blk, o),
         {:ok, [note]} <- Rpc.call_words(addr, read_sel(:receiver_note), blk, 1, o),
         {:ok, bals} <- per_asset(sp, &balance_of(&1, addr, blk, o)) do
      {:ok, Map.merge(b, %{referral_bps: bps, note: word_hex(note), balances: bals})}
    end
  end

  defp allowance(%{token: t, spender: s, signer: sg}, blk, o) when is_binary(t) and is_binary(s),
    do: Rpc.call_uint(t, Abi.encode_erc20("allowance", [sg, s]), blk, o)

  defp allowance(_, _, _), do: {:ok, 0}

  defp balance_of(tok, h, blk, o),
    do: Rpc.call_uint(tok, Abi.encode_erc20("balance_of", [h]), blk, o)

  defp addresses(c, reads, blk, o) do
    Enum.reduce_while(reads, {:ok, %{}}, fn r, {:ok, acc} ->
      case Rpc.call_address(c, read_sel(r), blk, o) do
        {:ok, a} -> {:cont, {:ok, Map.put(acc, r, String.downcase(a))}}
        err -> {:halt, err}
      end
    end)
  end

  defp per_asset(bound, read) do
    Enum.reduce_while(@assets, {:ok, %{}}, fn a, {:ok, acc} ->
      case read.(Map.fetch!(bound, a)) do
        {:ok, v} -> {:cont, {:ok, Map.put(acc, a, v)}}
        err -> {:halt, err}
      end
    end)
  end
end
