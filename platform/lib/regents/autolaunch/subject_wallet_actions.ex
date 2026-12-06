defmodule Regents.Autolaunch.SubjectWalletActions do
  @moduledoc false
  alias RegentChain.{Address, Review}
  alias Regents.Autolaunch.{Auction, BidActions, Lab, LabRpc, Pool, SubjectWalletRpcClient}
  alias Regents.Autolaunch.Chain.{Abi, Client, Rpc, SubjectAbi}
  alias Regents.Autolaunch.Stocks.LaunchOperations

  @chain_id 8453
  @zero "0x0000000000000000000000000000000000000000"
  @protocol_share_bps 200
  @bps_denominator 10_000
  @subject_total_supply 100_000_000_000 * Integer.pow(10, 18)
  @kinds [:pay, :sweep]
  @sweep_reference "0x" <> String.duplicate("0", 64)
  @assets [:subject, :usdc, :regent]
  @transient ~w[chain_unavailable invalid_chain_response invalid_block_header transaction_missing]a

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
    with {:ok, %{signer: s}} <- LaunchOperations.signed_in_wallet(addr, opts, Auction),
         do: review(aid, s, kind, params)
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
  def units(amt, asset), do: Rpc.format_units(amt, SubjectAbi.decimals(asset))

  def result(%{kind: k, amount_atomic: rev} = f, logs) do
    case SubjectAbi.payment_routed(logs, f.receiver, f.payment_reference, f.token) do
      {:ok, %{gross: g}} when k == :sweep or g == rev -> units(g, f.asset)
      _ -> nil
    end
  end

  defp planned(:pay, asset, amt, snap) do
    if amt <= snap.balances[asset] do
      ref = "0x" <> (32 |> :crypto.strong_rand_bytes() |> Base.encode16(case: :lower))

      {:ok,
       %{
         amount: amt,
         spender: snap.receiver.address,
         payment_reference: ref,
         data: SubjectAbi.encode_pay(snap.splitter[asset], amt, ref)
       }}
    else
      unavailable(:amount_above_balance)
    end
  end

  defp planned(:sweep, asset, _, snap) do
    held = snap.receiver.balances[asset]

    if held > 0,
      do:
        {:ok,
         %{
           amount: held,
           payment_reference: @sweep_reference,
           data: SubjectAbi.encode_sweep(snap.splitter[asset])
         }},
      else: unavailable(:nothing_to_sweep)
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

    case SubjectWalletRpcClient.snapshot(req) do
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

    with :ok <- check_bounds(checks),
         do: if(r.referral_bps == 0, do: :ok, else: unavailable(:receiver_not_canonical))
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

  defp typed_amount(:pay, params, asset),
    do:
      LaunchOperations.refusable(
        BidActions.atomic_amount(params["amount"], SubjectAbi.decimals(asset)),
        Auction
      )

  defp subject_asset_address(s, :subject), do: s.token_address
  defp subject_asset_address(_, :usdc), do: Abi.usdc_address()
  defp subject_asset_address(_, :regent), do: Abi.regent_address()
  defp unavailable(r), do: LaunchOperations.unavailable(r, Auction)
end

defmodule Regents.Autolaunch.SubjectWalletRpcClient do
  @moduledoc false
  alias Regents.Autolaunch.Chain.{Abi, Rpc, SubjectAbi}
  alias Regents.Autolaunch.{Lab, LabRpc}

  @assets [:subject, :usdc, :regent]

  def snapshot(req) do
    with {:ok, c} <- Lab.current(),
         opts = LabRpc.opts(c, "autolaunch payment card"),
         {:ok, blk} <- Rpc.latest_block(opts),
         {:ok, sp} <- splitter(req.splitter, blk, opts),
         {:ok, rc} <- receiver(req.receiver, sp, blk, opts),
         {:ok, bals} <- per_asset(sp, &balance_of(&1, req.signer, blk, opts)),
         {:ok, allow} <- allowance(req, blk, opts),
         do: {:ok, %{splitter: sp, receiver: rc, balances: bals, allowance: allow}}
  end

  defp splitter(addr, blk, opts) do
    with {:ok, b} <- addresses(addr, [:subject, :usdc, :regent, :treasury], blk, opts),
         {:ok, st} <- Rpc.call_uint(addr, SubjectAbi.encode_read(:total_staked, []), blk, opts),
         do: {:ok, Map.put(b, :total_staked, st)}
  end

  defp receiver(nil, _, _, _), do: {:ok, nil}

  defp receiver(addr, sp, blk, opts) do
    reads = [:splitter, :subject, :usdc, :regent, :treasury, :beneficiary, :note_editor]

    with {:ok, b} <- addresses(addr, reads, blk, opts),
         {:ok, bps} <- Rpc.call_uint(addr, SubjectAbi.encode_read(:referral_bps, []), blk, opts),
         {:ok, [note]} <-
           Rpc.call_words(addr, SubjectAbi.encode_read(:receiver_note, []), blk, 1, opts),
         {:ok, bals} <- per_asset(sp, &balance_of(&1, addr, blk, opts)) do
      hex = note |> Integer.to_string(16) |> String.downcase() |> String.pad_leading(64, "0")
      {:ok, Map.merge(b, %{referral_bps: bps, note: "0x" <> hex, balances: bals})}
    end
  end

  defp allowance(%{token: t, spender: s, signer: sg}, blk, opts)
       when is_binary(t) and is_binary(s),
       do: Rpc.call_uint(t, Abi.encode_erc20("allowance", [sg, s]), blk, opts)

  defp allowance(_, _, _), do: {:ok, 0}

  defp balance_of(tok, h, blk, opts),
    do: Rpc.call_uint(tok, Abi.encode_erc20("balance_of", [h]), blk, opts)

  defp addresses(c, reads, blk, opts) do
    Enum.reduce_while(reads, {:ok, %{}}, fn r, {:ok, acc} ->
      case Rpc.call_address(c, SubjectAbi.encode_read(r, []), blk, opts) do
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
