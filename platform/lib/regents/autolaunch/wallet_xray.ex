defmodule Regents.Autolaunch.WalletXray do
  @moduledoc false
  alias RegentChain.Address
  alias Regents.Autolaunch.Chain.{Client, DefiCodec, Rpc}
  alias Regents.Autolaunch.CoveredCalls.Signer
  alias Regents.Autolaunch.ReadCache
  alias Regents.Autolaunch.Trade.Catalog, as: TradeCatalog
  alias Regents.Autolaunch.WalletXray.{Advisor, ChainReader}
  alias Regents.Chain.NameResolver

  @ttl_ms :timer.seconds(15)
  @zero_address "0x0000000000000000000000000000000000000000"

  @refusals %{
    invalid_address:
      {:unprocessable_entity, "Enter a valid 0x wallet address, .eth name, or .base.eth name."},
    ens_unavailable:
      {:unprocessable_entity,
       "Could not resolve that .eth or .base.eth name right now. Paste the 0x address instead."},
    invalid_token:
      {:unprocessable_entity,
       "Send token as a Base ERC-20 symbol or 0x address, and spender as a valid non-zero Base 0x address."},
    wrong_signer: {:forbidden, "That wallet is not one of this account's own wallets."},
    wallet_required:
      {:conflict,
       "Pass a Base 0x signer address, .base.eth Basename, or .eth ENS name, or connect a wallet to prepare revoke steps."},
    authentication_required:
      {:unauthorized, "Pass signer or sign in to prepare unsigned revoke steps."},
    chain_unavailable:
      {:service_unavailable, "The Base RPC could not be reached just now. Try again shortly."},
    invalid_chain_response:
      {:service_unavailable, "The Base RPC returned an unexpected answer. Try again shortly."}
  }

  def refusal(reason), do: Map.get(@refusals, reason, @refusals.chain_unavailable)

  def scan(input, opts \\ []) when is_binary(input) do
    fresh? = Keyword.get(opts, :fresh, false)

    with {:ok, lab} <- TradeCatalog.lab(:base),
         rpc_opts = TradeCatalog.rpc_opts(:base, lab),
         {:ok, %{address: addr, name: resolved_name}} <-
           NameResolver.resolve(input, rpc_opts: rpc_opts, fresh: fresh?) do
      fetch_or_scan(addr, resolved_name, rpc_opts, fresh?)
    end
  end

  defp fetch_or_scan(addr, resolved_name, rpc_opts, fresh?) do
    case ReadCache.fetch({:wallet_xray, addr}, @ttl_ms, [fresh: fresh?], fn ->
           run_scan(addr, resolved_name, rpc_opts)
         end) do
      {:ok, snapshot} ->
        {:ok, Map.put(snapshot, :input_name, resolved_name || snapshot[:input_name])}

      error ->
        error
    end
  end

  defp run_scan(addr, name, rpc_opts) do
    with {:ok, blk} <- Rpc.latest_block(rpc_opts),
         {:ok, chain_data} <- ChainReader.read(addr, blk, rpc_opts) do
      evaluated = Advisor.evaluate(chain_data)

      snapshot =
        Map.merge(evaluated, %{
          network: %{id: "base", chain_id: 8453, name: "Base"},
          address: addr,
          input_name: name,
          block: DefiCodec.block_summary(blk)
        })

      if snapshot.summary.incomplete_reads == [] do
        {:ok, snapshot}
      else
        {:ok, snapshot, :no_cache}
      end
    end
  end

  def prepare_revoke_for_actor(params, actor) when is_map(params) do
    with {:ok, signer} <- Signer.public_or_step_wallet(actor, params[:signer]) do
      prepare_revoke(params[:token], params[:spender], signer)
    end
  end

  def prepare_revoke(token, spender, signer)
      when is_binary(token) and is_binary(spender) and is_binary(signer) do
    with {:ok, tok} <- resolve_revoke_token(token),
         {:ok, sp} <- valid_contract_address(spender),
         {:ok, sig} <- valid_contract_address(signer),
         {:ok, lab} <- TradeCatalog.lab(:base) do
      step = DefiCodec.approve_step("revoke", tok, sp, 0)

      {:ok,
       %{
         network: %{id: "base", chain_id: 8453, name: "Base"},
         signer: sig,
         token: tok,
         spender: sp,
         chain: Client.chain(lab),
         approved: false,
         blocked: nil,
         steps: [step]
       }}
    end
  end

  def prepare_revoke(_, _, _), do: {:error, :invalid_token}

  defp resolve_revoke_token(token) when is_binary(token) do
    trimmed = String.trim(token)

    case Address.normalize(trimmed) do
      {:ok, norm} when norm != @zero_address -> reject_native(norm)
      _ -> resolve_revoke_symbol(trimmed)
    end
  end

  defp reject_native(norm) do
    if norm == TradeCatalog.native_address(), do: {:error, :invalid_token}, else: {:ok, norm}
  end

  defp resolve_revoke_symbol(symbol) do
    case TradeCatalog.find_asset(:base, symbol) do
      {:ok, asset} -> reject_native(String.downcase(asset.address))
      _ -> {:error, :invalid_token}
    end
  end

  defp valid_contract_address(addr) when is_binary(addr) do
    case Address.normalize(String.trim(addr)) do
      {:ok, norm} when norm != @zero_address -> {:ok, norm}
      _ -> {:error, :invalid_token}
    end
  end
end
