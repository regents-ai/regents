defmodule Regents.Autolaunch.SubjectWalletActions do
  @moduledoc false
  alias RegentChain.{Address, Review}
  alias Regents.Autolaunch.{Auction, BidActions, Lab, Pool, SubjectWalletRpcClient}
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
  @transient [
    :chain_unavailable,
    :invalid_chain_response,
    :invalid_block_header,
    :transaction_missing
  ]

  def wallet_state(auction_id, address) do
    with {:ok, signer} <- LaunchOperations.address(address, :invalid_address, Auction),
         {:ok, subject} <- launch_split(auction_id),
         {:ok, snapshot} <- snapshot(subject, signer, nil, nil) do
      {:ok,
       %{
         signer: signer,
         auction_id: subject.auction_id,
         balances: Map.new(@assets, &{&1, units(snapshot.balances[&1], &1)}),
         receiver:
           snapshot.receiver &&
             %{
               address: snapshot.receiver.address,
               balances: Map.new(@assets, &{&1, units(snapshot.receiver.balances[&1], &1)})
             }
       }}
    end
  end

  def prepare(auction_id, address, kind, params, opts) when kind in @kinds do
    with {:ok, %{signer: signer}} <- LaunchOperations.signed_in_wallet(address, opts, Auction),
         do: review(auction_id, signer, kind, params)
  end

  def prepare(_auction_id, _address, _kind, _params, _opts), do: unavailable(:unknown_action)

  def review(auction_id, signer, kind, params) when kind in @kinds do
    with {:ok, asset} <- selected_asset(params),
         {:ok, amount} <- typed_amount(kind, params, asset),
         {:ok, config} <- lab(),
         {:ok, subject} <- actionable(auction_id),
         {:ok, snapshot} <- snapshot(subject, signer, kind, asset),
         {:ok, plan} <- planned(kind, asset, amount, snapshot) do
      {:ok,
       %{
         signer: signer,
         chain: Client.chain(config),
         subject: Map.fetch!(snapshot.splitter, asset),
         steps: steps(plan, snapshot, asset),
         facts: %{
           auction_id: subject.auction_id,
           kind: kind,
           asset: asset,
           receiver: snapshot.receiver.address,
           token: Map.fetch!(snapshot.splitter, asset),
           amount_atomic: plan.amount,
           amount: units(plan.amount, asset),
           payment_reference: plan.payment_reference,
           allocation: allocation(plan, snapshot)
         }
       }}
    end
  end

  def review(_auction_id, _signer, _kind, _params), do: unavailable(:unknown_action)

  def units(amount, asset) when is_binary(amount),
    do: amount |> String.to_integer() |> units(asset)

  def units(amount, asset), do: Rpc.format_units(amount, SubjectAbi.decimals(asset))

  def result(%{kind: kind, amount_atomic: reviewed} = facts, logs) do
    case SubjectAbi.payment_routed(logs, facts.receiver, facts.payment_reference, facts.token) do
      {:ok, %{gross: gross}} when kind == :sweep or gross == reviewed -> units(gross, facts.asset)
      _ -> nil
    end
  end

  defp planned(:pay, asset, amount, snapshot) do
    if amount <= snapshot.balances[asset] do
      ref = "0x" <> (32 |> :crypto.strong_rand_bytes() |> Base.encode16(case: :lower))

      {:ok,
       %{
         amount: amount,
         spender: snapshot.receiver.address,
         payment_reference: ref,
         data: SubjectAbi.encode_pay(Map.fetch!(snapshot.splitter, asset), amount, ref)
       }}
    else
      unavailable(:amount_above_balance)
    end
  end

  defp planned(:sweep, asset, _amount, snapshot) do
    held = snapshot.receiver.balances[asset]

    if held > 0 do
      {:ok,
       %{
         amount: held,
         payment_reference: @sweep_reference,
         data: SubjectAbi.encode_sweep(Map.fetch!(snapshot.splitter, asset))
       }}
    else
      unavailable(:nothing_to_sweep)
    end
  end

  defp steps(plan, snapshot, asset) do
    approval =
      if is_binary(plan[:spender]) and snapshot.allowance < plan.amount do
        [
          Review.step(
            "approval",
            Map.fetch!(snapshot.splitter, asset),
            Abi.encode_erc20("approve", [plan.spender, plan.amount])
          )
        ]
      else
        []
      end

    approval ++ [Review.step("action", snapshot.receiver.address, plan.data)]
  end

  defp allocation(%{amount: gross}, %{splitter: %{total_staked: staked}}) do
    skim = div(gross * @protocol_share_bps, @bps_denominator)
    net = gross - skim
    stakers = div(net * staked, @subject_total_supply)
    %{gross: gross, skim: skim, net: net, stakers: stakers, treasury: net - stakers}
  end

  defp lab do
    case Lab.current() do
      {:ok, config} -> {:ok, config}
      {:error, _} -> unavailable(:chain_unavailable)
    end
  end

  defp snapshot(subject, signer, kind, asset) do
    request = %{
      splitter: subject.splitter_address,
      receiver: subject.canonical_receiver_address,
      signer: signer,
      token: asset && subject_asset_address(subject, asset),
      spender: if(kind == :pay, do: subject.canonical_receiver_address)
    }

    case SubjectWalletRpcClient.snapshot(request) do
      {:ok, snapshot} -> snapshot |> put_addresses(subject) |> proved(subject, kind)
      error -> LaunchOperations.chain(error, Auction)
    end
  end

  defp proved(snapshot, subject, kind) do
    with :ok <-
           bound(snapshot.splitter.subject, subject.token_address, :splitter_subject_mismatch),
         :ok <- bound(snapshot.splitter.usdc, Abi.usdc_address(), :splitter_usdc_mismatch),
         :ok <- bound(snapshot.splitter.regent, Abi.regent_address(), :splitter_regent_mismatch),
         :ok <-
           bound(
             snapshot.splitter.treasury,
             subject.treasury_address,
             :splitter_treasury_mismatch
           ),
         :ok <- canonical_receiver(snapshot, subject, kind),
         do: {:ok, snapshot}
  end

  defp canonical_receiver(%{receiver: nil}, _, kind) when kind in @kinds,
    do: unavailable(:canonical_receiver_unavailable)

  defp canonical_receiver(%{receiver: nil}, _, _), do: :ok

  defp canonical_receiver(%{receiver: r, splitter: s}, subject, _) do
    with :ok <- bound(r.splitter, s.address, :receiver_splitter_mismatch),
         :ok <- bound(r.subject, subject.token_address, :receiver_subject_mismatch),
         :ok <- bound(r.usdc, Abi.usdc_address(), :receiver_usdc_mismatch),
         :ok <- bound(r.regent, Abi.regent_address(), :receiver_regent_mismatch),
         :ok <- bound(r.treasury, s.treasury, :receiver_treasury_mismatch),
         :ok <- bound(r.beneficiary, s.treasury, :receiver_not_canonical),
         :ok <- bound(r.note_editor, s.treasury, :receiver_not_canonical),
         do: if(r.referral_bps == 0, do: :ok, else: unavailable(:receiver_not_canonical))
  end

  defp bound(actual, expected, reason) do
    if is_binary(expected) and Address.equal?(actual, expected),
      do: :ok,
      else: unavailable(reason)
  end

  defp put_addresses(snapshot, subject) do
    {:ok, splitter} = Address.normalize(subject.splitter_address)
    snapshot = put_in(snapshot, [:splitter, :address], splitter)

    if snapshot.receiver do
      {:ok, receiver} = Address.normalize(subject.canonical_receiver_address)
      put_in(snapshot, [:receiver, :address], receiver)
    else
      snapshot
    end
  end

  defp launch_split(auction_id) do
    with {:ok, subject} <- launch_subject(auction_id),
         :ok <-
           if(subject.chain_id == @chain_id, do: :ok, else: unavailable(:subject_not_on_base)),
         :ok <- standard(subject.token_address, :subject_token_unavailable),
         :ok <- standard(subject.splitter_address, :subject_splitter_unavailable),
         :ok <- standard(subject.treasury_address, :subject_treasury_unavailable),
         do: {:ok, subject}
  end

  defp actionable(auction_id) do
    with {:ok, subject} <- launch_split(auction_id),
         :ok <- standard(subject.canonical_receiver_address, :canonical_receiver_unavailable),
         do: {:ok, subject}
  end

  defp launch_subject(auction_id) do
    with {:ok, auction} <- revstake_launch(auction_id),
         {:ok, config} <- lab(),
         :ok <-
           if(config.chain_id == auction.chain_id,
             do: :ok,
             else: unavailable(:review_network_mismatch)
           ),
         {:ok, addresses} <- launch_addresses(auction) do
      {:ok,
       %{
         auction_id: auction.id,
         chain_id: auction.chain_id,
         token_address: addresses.token,
         splitter_address: addresses.splitter,
         treasury_address: addresses.treasury,
         canonical_receiver_address: addresses.receiver
       }}
    end
  end

  defp revstake_launch(auction_id) do
    case Regents.Autolaunch.get_listed_auction(auction_id, actor: nil) do
      {:ok, %{kind: :agent} = auction} -> {:ok, auction}
      {:ok, _} -> unavailable(:subject_not_found)
      {:error, _} -> unavailable(:subject_unavailable)
    end
  end

  defp launch_addresses(auction) do
    case Pool.payment_addresses(auction) do
      {:ok, addresses} -> {:ok, addresses}
      {:error, :not_graduated} -> unavailable(:subject_splitter_unavailable)
      {:error, reason} when reason in @transient -> unavailable(:chain_unavailable)
      {:error, _} -> unavailable(:subject_unavailable)
    end
  end

  defp standard(address, reason) do
    case Address.normalize(address) do
      {:ok, addr} when addr != @zero -> :ok
      _ -> unavailable(reason)
    end
  end

  defp selected_asset(%{"asset" => "subject"}), do: {:ok, :subject}
  defp selected_asset(%{"asset" => "usdc"}), do: {:ok, :usdc}
  defp selected_asset(%{"asset" => "regent"}), do: {:ok, :regent}
  defp selected_asset(_), do: unavailable(:unsupported_asset)
  defp typed_amount(:sweep, _, _), do: {:ok, nil}

  defp typed_amount(:pay, params, asset) do
    LaunchOperations.refusable(
      BidActions.atomic_amount(Map.get(params, "amount"), SubjectAbi.decimals(asset)),
      Auction
    )
  end

  defp subject_asset_address(subject, :subject), do: subject.token_address
  defp subject_asset_address(_, :usdc), do: Abi.usdc_address()
  defp subject_asset_address(_, :regent), do: Abi.regent_address()
  defp unavailable(reason), do: LaunchOperations.unavailable(reason, Auction)
end

defmodule Regents.Autolaunch.SubjectWalletRpcClient do
  @moduledoc false
  alias Regents.Autolaunch.Chain.{Abi, Rpc, SubjectAbi}
  alias Regents.Autolaunch.{Lab, LabRpc}

  @assets [:subject, :usdc, :regent]

  def snapshot(request) do
    with {:ok, config} <- Lab.current(),
         opts = LabRpc.opts(config, "autolaunch payment card"),
         {:ok, block} <- Rpc.latest_block(opts),
         {:ok, splitter} <- splitter(request.splitter, block, opts),
         {:ok, receiver} <- receiver(request.receiver, splitter, block, opts),
         {:ok, balances} <- balances(request.signer, splitter, block, opts),
         {:ok, allowance} <- allowance(request, block, opts) do
      {:ok, %{splitter: splitter, receiver: receiver, balances: balances, allowance: allowance}}
    end
  end

  defp splitter(address, block, opts) do
    with {:ok, bound} <- addresses(address, [:subject, :usdc, :regent, :treasury], block, opts),
         {:ok, total_staked} <- uint(address, :total_staked, [], block, opts) do
      {:ok, Map.put(bound, :total_staked, total_staked)}
    end
  end

  defp receiver(nil, _splitter, _block, _opts), do: {:ok, nil}

  defp receiver(address, splitter, block, opts) do
    with {:ok, bound} <-
           addresses(
             address,
             [:splitter, :subject, :usdc, :regent, :treasury, :beneficiary, :note_editor],
             block,
             opts
           ),
         {:ok, referral_bps} <- uint(address, :referral_bps, [], block, opts),
         {:ok, [note]} <-
           Rpc.call_words(address, SubjectAbi.encode_read(:receiver_note, []), block, 1, opts),
         {:ok, balances} <- per_asset(splitter, &balance_of(&1, address, block, opts)) do
      {:ok,
       Map.merge(bound, %{
         referral_bps: referral_bps,
         note:
           "0x" <>
             (note |> Integer.to_string(16) |> String.downcase() |> String.pad_leading(64, "0")),
         balances: balances
       })}
    end
  end

  defp balances(signer, splitter, block, opts),
    do: per_asset(splitter, &balance_of(&1, signer, block, opts))

  defp allowance(%{token: token, spender: spender, signer: signer}, block, opts)
       when is_binary(token) and is_binary(spender),
       do: Rpc.call_uint(token, Abi.encode_erc20("allowance", [signer, spender]), block, opts)

  defp allowance(_request, _block, _opts), do: {:ok, 0}

  defp balance_of(token, holder, block, opts),
    do: Rpc.call_uint(token, Abi.encode_erc20("balance_of", [holder]), block, opts)

  defp uint(address, read, arguments, block, opts),
    do: Rpc.call_uint(address, SubjectAbi.encode_read(read, arguments), block, opts)

  defp addresses(contract, reads, block, opts) do
    Enum.reduce_while(reads, {:ok, %{}}, fn read, {:ok, found} ->
      case Rpc.call_address(contract, SubjectAbi.encode_read(read, []), block, opts) do
        {:ok, address} -> {:cont, {:ok, Map.put(found, read, String.downcase(address))}}
        error -> {:halt, error}
      end
    end)
  end

  defp per_asset(bound, read) do
    Enum.reduce_while(@assets, {:ok, %{}}, fn asset, {:ok, found} ->
      case read.(Map.fetch!(bound, asset)) do
        {:ok, value} -> {:cont, {:ok, Map.put(found, asset, value)}}
        error -> {:halt, error}
      end
    end)
  end
end
