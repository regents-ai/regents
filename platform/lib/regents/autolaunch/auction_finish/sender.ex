defmodule Regents.Autolaunch.AuctionFinish.Sender do
  @moduledoc false

  require Logger

  alias RegentChain.BuilderCode
  alias Regents.Account.Actors.System
  alias Regents.Autolaunch.AuctionFinish.Wallet
  alias Regents.Autolaunch.Chain.Rpc
  alias Regents.Repo

  @actor %System{}

  def settle(pad, finish) do
    case Regents.Autolaunch.unsettled_auction_finish_transaction(finish.id, actor: @actor) do
      {:ok, nil} -> {:ok, :clear}
      {:ok, tx} -> reconcile(pad, tx)
      {:error, r} -> {:error, r}
    end
  end

  def send_call(pad, finish, %{to: to, data: data}) do
    data = BuilderCode.append(data)
    wallet = Wallet.configured!()
    opts = pad.opts

    with {:ok, gas} <-
           quantity("eth_estimateGas", [%{from: wallet.address, to: to, data: data}], opts),
         {:ok, tip} <- quantity("eth_maxPriorityFeePerGas", [], opts),
         {:ok, base_fee} <- base_fee(opts),
         {:ok, tx} <-
           record(pad, finish, wallet, %{
             chain_id: pad.chain_id,
             max_priority_fee: tip,
             max_fee: 2 * base_fee + tip,
             gas_limit: gas + div(gas, 5),
             to: to,
             data: data
           }),
         {:ok, _} <- broadcast(pad, tx),
         do: {:ok, tx}
  end

  defp record(pad, finish, wallet, call) do
    # Advisory transaction lock serializing nonce reservation per chain and finishing wallet.
    Repo.transaction(fn ->
      <<key::signed-64, _::binary>> =
        :crypto.hash(
          :sha256,
          "auction finisher #{pad.chain_id} #{String.downcase(wallet.address)}"
        )

      # Lock key derived from chain_id and signer address.
      Repo.query!("SELECT pg_advisory_xact_lock($1)", [key])

      with {:ok, pending} <-
             quantity("eth_getTransactionCount", [wallet.address, "pending"], pad.opts),
           {:ok, recorded} <- highest_recorded(pad.chain_id, wallet.address),
           nonce = max(pending, recorded + 1),
           {raw, hash} = Wallet.sign(wallet, Map.put(call, :nonce, nonce)),
           {:ok, tx} <-
             Regents.Autolaunch.record_auction_finish_transaction(
               %{
                 auction_finish_id: finish.id,
                 chain_id: pad.chain_id,
                 signer: wallet.address,
                 nonce: nonce,
                 transaction_hash: hash,
                 raw_transaction: raw
               },
               actor: @actor
             ) do
        tx
      else
        {:error, reason} ->
          # Roll back nonce reservation on RPC or persistence failure.
          Repo.rollback(reason)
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
    opts = pad.opts

    with {:ok, mined} <- quantity("eth_getTransactionCount", [tx.signer, "safe"], opts),
         {:ok, receipt} <- Rpc.request("eth_getTransactionReceipt", [tx.transaction_hash], opts),
         {:ok, seen} <- Rpc.request("eth_getTransactionByHash", [tx.transaction_hash], opts) do
      case {receipt, seen} do
        {%{"status" => "0x1"}, _} -> settled(tx, :mined)
        {%{"status" => "0x0"}, _} -> settled(tx, :reverted)
        {nil, %{}} -> {:ok, :waiting}
        {nil, nil} when mined > tx.nonce -> settled(tx, :dropped)
        {nil, nil} -> rebroadcast(pad, tx)
        _ -> {:error, :invalid_chain_response}
      end
    end
  end

  defp settled(tx, outcome) do
    with {:ok, _} <-
           Regents.Autolaunch.settle_auction_finish_transaction(tx, outcome, actor: @actor),
         do: {:ok, :clear}
  end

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

  defp base_fee(opts) do
    case Rpc.request("eth_getBlockByNumber", ["latest", false], opts) do
      {:ok, %{"baseFeePerGas" => bf}} -> parse(bf)
      {:ok, _} -> {:error, :invalid_chain_response}
      {:error, r} -> {:error, r}
    end
  end

  defp quantity(method, params, opts) do
    with {:ok, v} <- Rpc.request(method, params, opts), do: parse(v)
  end

  defp parse("0x" <> hex) when hex != "" do
    case Integer.parse(hex, 16) do
      {v, ""} -> {:ok, v}
      _ -> {:error, :invalid_chain_response}
    end
  end

  defp parse(_), do: {:error, :invalid_chain_response}
end
