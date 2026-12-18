defmodule Regents.Autolaunch.AuctionFinish.Wallet do
  @moduledoc false
  alias RegentChain.Transaction
  alias Regents.Chain.Signer

  @derive {Inspect, only: [:address, :mode]}
  @enforce_keys [:address]
  defstruct [:address, :private_key, mode: :local, signer_opts: []]
  @curve_order 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141

  def configured! do
    case Signer.mode(:autolaunch_finisher) do
      :cdp ->
        {:ok, addr} = Signer.address(:autolaunch_finisher)
        %__MODULE__{address: addr, mode: :cdp}

      :local ->
        {:ok, wallet} = new(Application.fetch_env!(:regents, :auction_finisher_key))
        wallet
    end
  end

  def new(key) do
    with {:ok, pk} <- private_key(key),
         {:ok, addr} <- Transaction.address(pk),
         do: {:ok, %__MODULE__{address: addr, private_key: pk, mode: :local}},
         else: (_ -> {:error, :malformed_key})
  end

  def private_key("0x" <> hex) when byte_size(hex) == 64 do
    case Base.decode16(hex, case: :mixed) do
      {:ok, <<n::256>> = pk} when n > 0 and n < @curve_order -> {:ok, pk}
      _ -> :error
    end
  end

  def private_key(_), do: :error

  def sign(%__MODULE__{} = wallet, tx) do
    {:ok, signed} = sign_tx(wallet, tx)
    signed
  end

  def sign_tx(%__MODULE__{mode: mode, private_key: pk, signer_opts: extra_opts}, tx) do
    opts =
      extra_opts
      |> Keyword.put(:mode, mode)
      |> then(&if(mode == :local, do: Keyword.put(&1, :private_key, pk), else: &1))

    tx_params = %{
      chain_id: tx.chain_id,
      nonce: tx.nonce,
      max_priority_fee_per_gas: tx.max_priority_fee,
      max_fee_per_gas: tx.max_fee,
      gas: tx.gas_limit,
      to: tx.to,
      value: 0,
      data: tx.data,
      allowed_targets: Map.get(tx, :allowed_targets, []),
      allow_local_testnets: Map.get(tx, :allow_local_testnets, false)
    }

    with {:ok, %{raw: raw, hash: hash}} <-
           Signer.sign_transaction(:autolaunch_finisher, tx_params, opts) do
      {:ok, {raw, hash}}
    end
  end
end

defmodule Regents.Autolaunch.AuctionFinish.Discover do
  @moduledoc false
  alias Regents.Account.Actors.System
  alias Regents.Autolaunch.AuctionFinish.Launchpads
  alias Regents.Autolaunch.Chain.Rpc

  def run(_, _), do: Launchpads.discover_all(Launchpads.configured(), &discover/1)

  defp discover(pad) do
    with {:ok, blk} <- Rpc.latest_block(pad.opts),
         {:ok, last} <- Launchpads.last_launch_id(pad, blk),
         {:ok, fs} <-
           Regents.Autolaunch.recorded_auction_finishes(pad.chain_id, pad.contract,
             actor: %System{}
           ) do
      rec = MapSet.new(fs, & &1.launch_id)

      for id <- 1..last//1,
          id not in rec,
          {:error, r} <- [record(pad, id, blk)],
          do: Launchpads.unrecorded("Auction finisher", pad, id, r)
    else
      {:error, r} -> [Launchpads.unrecorded("Auction finisher", pad, :launchpad, r)]
    end
  end

  defp record(pad, id, blk) do
    with {:ok, l} <- Launchpads.launch(pad, id, blk) do
      Regents.Autolaunch.record_auction_finish(
        %{
          launchpad: pad.launchpad,
          chain_id: pad.chain_id,
          contract: pad.contract,
          launch_id: id,
          auction: l.auction,
          migration_block: l.migration_block,
          state: l.state
        },
        actor: %System{}
      )
    end
  end
end

defmodule Regents.Autolaunch.AuctionFinish.Finish do
  @moduledoc false
  use Ash.Resource.Change
  require Logger
  alias Ash.Error.Unknown.UnknownError
  alias RegentChain.BuilderCode
  alias Regents.Account.Actors.System
  alias Regents.Autolaunch.AuctionFinish.{Launchpads, Wallet}
  alias Regents.Autolaunch.Chain.Rpc
  alias Regents.Repo

  @actor %System{}

  @impl true
  def change(cs, _, _), do: Ash.Changeset.before_action(cs, &finish/1)

  defp finish(%{data: fin} = cs) do
    pad = Launchpads.for_launch!(fin)

    result =
      with {:ok, :clear} <- settle(pad, fin),
           {:ok, blk} <- Rpc.latest_block(pad.opts),
           {:ok, now} <- Launchpads.clock(pad, blk),
           do: step(pad, fin, blk, now)

    handle_result(cs, result)
  end

  @doc false
  def handle_result(cs, {:ok, :waiting}), do: cs
  def handle_result(cs, {:ok, out}), do: apply_outcome(cs, out)

  def handle_result(%{data: fin} = cs, {:error, :chain_unavailable}) do
    Logger.warning(
      "auction finisher skipped #{fin.launchpad} launch #{fin.launch_id}: chain unavailable"
    )

    cs
  end

  def handle_result(%{data: fin} = cs, {:error, r}) do
    Ash.Changeset.add_error(
      cs,
      UnknownError.exception(
        error: "could not finish #{fin.launchpad} launch #{fin.launch_id}: #{inspect(r)}"
      )
    )
  end

  defp step(_, %{migration_block: mb}, _, now) when now < mb, do: {:ok, :not_yet}

  defp step(pad, fin, blk, _),
    do:
      with(
        {:ok, %{state: st}} <- Launchpads.launch(pad, fin.launch_id, blk),
        do: act(pad, fin, st)
      )

  defp act(pad, fin, :running),
    do:
      with(
        {:ok, tx} <- send_call(pad, fin, Launchpads.migrate_call(pad, fin)),
        do: {:ok, {:sent, tx}}
      )

  defp act(_, _, finished), do: {:ok, {:finished, finished}}
  defp apply_outcome(cs, :not_yet), do: cs

  defp apply_outcome(cs, {:finished, st}),
    do: Ash.Changeset.force_change_attribute(cs, :state, st)

  defp apply_outcome(%{data: fin} = cs, {:sent, tx}) do
    Logger.info(
      "auction finisher sent migrate for #{fin.launchpad} launch #{fin.launch_id}: #{tx.transaction_hash} (nonce #{tx.nonce})"
    )

    cs
  end

  defp settle(pad, fin) do
    case Regents.Autolaunch.unsettled_auction_finish_transaction(fin.id, actor: @actor) do
      {:ok, nil} -> {:ok, :clear}
      {:ok, tx} -> reconcile(pad, tx)
      {:error, r} -> {:error, r}
    end
  end

  defp send_call(pad, fin, %{to: to, data: data}) do
    {data, w, o} = {BuilderCode.append(data), Wallet.configured!(), pad.opts}
    allowed_target = if pad.launchpad == :base_revstake, do: pad.strategy, else: pad.contract
    local_testnet? = pad.chain_id in [31_337, 31_338]

    with {:ok, gas} <- quantity("eth_estimateGas", [%{from: w.address, to: to, data: data}], o),
         {:ok, tip} <- quantity("eth_maxPriorityFeePerGas", [], o),
         {:ok, bf} <- base_fee(o),
         {:ok, tx} <-
           record_tx(pad, fin, w, %{
             chain_id: pad.chain_id,
             max_priority_fee: tip,
             max_fee: 2 * bf + tip,
             gas_limit: gas + div(gas, 5),
             to: to,
             data: data,
             allowed_targets: [allowed_target],
             allow_local_testnets: local_testnet?
           }),
         {:ok, _} <- broadcast(pad, tx),
         do: {:ok, tx}
  end

  defp record_tx(pad, fin, w, call) do
    # Advisory transaction lock serializing nonce reservation per chain and finishing wallet.
    Repo.transaction(fn ->
      <<key::signed-64, _::binary>> =
        :crypto.hash(:sha256, "auction finisher #{pad.chain_id} #{String.downcase(w.address)}")

      Repo.query!("SELECT pg_advisory_xact_lock($1)", [key])

      with {:ok, pending} <- quantity("eth_getTransactionCount", [w.address, "pending"], pad.opts),
           {:ok, rec} <- highest_recorded(pad.chain_id, w.address),
           nonce = max(pending, rec + 1),
           {:ok, {raw, hash}} <- Wallet.sign_tx(w, Map.put(call, :nonce, nonce)),
           {:ok, tx} <-
             Regents.Autolaunch.record_auction_finish_transaction(
               %{
                 auction_finish_id: fin.id,
                 chain_id: pad.chain_id,
                 signer: w.address,
                 nonce: nonce,
                 transaction_hash: hash,
                 raw_transaction: raw
               },
               actor: @actor
             ) do
        tx
      else
        {:error, r} -> Repo.rollback(r)
      end
    end)
  end

  defp highest_recorded(cid, signer) do
    case Regents.Autolaunch.highest_auction_finish_nonce(cid, signer, actor: @actor) do
      {:ok, nil} -> {:ok, -1}
      {:ok, tx} -> {:ok, tx.nonce}
      {:error, r} -> {:error, r}
    end
  end

  defp reconcile(pad, tx) do
    o = pad.opts

    with {:ok, mined} <- quantity("eth_getTransactionCount", [tx.signer, "safe"], o),
         {:ok, rcpt} <- Rpc.request("eth_getTransactionReceipt", [tx.transaction_hash], o),
         {:ok, seen} <- Rpc.request("eth_getTransactionByHash", [tx.transaction_hash], o) do
      case {rcpt, seen} do
        {%{"status" => "0x1"}, _} -> settled(tx, :mined)
        {%{"status" => "0x0"}, _} -> settled(tx, :reverted)
        {nil, %{}} -> {:ok, :waiting}
        {nil, nil} when mined > tx.nonce -> settled(tx, :dropped)
        {nil, nil} -> rebroadcast(pad, tx)
        _ -> {:error, :invalid_chain_response}
      end
    end
  end

  defp settled(tx, out),
    do:
      with(
        {:ok, _} <- Regents.Autolaunch.settle_auction_finish_transaction(tx, out, actor: @actor),
        do: {:ok, :clear}
      )

  defp rebroadcast(pad, tx) do
    case broadcast(pad, tx) do
      {:ok, _} ->
        :ok

      {:error, r} ->
        Logger.warning(
          "auction finisher could not rebroadcast #{tx.transaction_hash}: #{inspect(r)}"
        )
    end

    {:ok, :waiting}
  end

  defp broadcast(pad, tx),
    do: Rpc.request("eth_sendRawTransaction", [tx.raw_transaction], pad.opts)

  defp base_fee(o) do
    case Rpc.request("eth_getBlockByNumber", ["latest", false], o) do
      {:ok, %{"baseFeePerGas" => bf}} -> parse_hex(bf)
      {:ok, _} -> {:error, :invalid_chain_response}
      err -> err
    end
  end

  defp quantity(m, p, o), do: with({:ok, v} <- Rpc.request(m, p, o), do: parse_hex(v))

  defp parse_hex("0x" <> hex) when hex != "" do
    case Integer.parse(hex, 16) do
      {v, ""} -> {:ok, v}
      _ -> {:error, :invalid_chain_response}
    end
  end

  defp parse_hex(_), do: {:error, :invalid_chain_response}
end
