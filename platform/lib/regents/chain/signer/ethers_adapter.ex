defmodule Regents.Chain.Signer.EthersAdapter do
  @moduledoc """
  `Ethers.Signer` behaviour adapter backed by `Regents.Chain.Signer`.

  Allows `Ethers.sign_transaction/2` and `Ethers.send_transaction/2` callers
  (such as `Regents.Patchbay.Escrow` and `Regents.Patchbay.Assist.Forward`) to
  route through `Regents.Chain.Signer` — enforcing `Regents.Chain.SignerPolicy`
  and transparently supporting both `:local` and `:cdp` backends.

  Required `signer_opts`:
    * `:role` — `Regents.Chain.SignerPolicy.role()` atom (e.g. `:patchbay_escrow`)

  Optional `signer_opts`:
    * `:policy` — map of policy context fields (`:allowed_targets`, `:staking_contract`, etc.)
    * Any `Regents.Chain.Signer` overrides (`:mode`, `:private_key`, `:cdp_address`, `:req_options`, etc.)
  """

  @behaviour Ethers.Signer

  alias Ethers.Transaction.Eip1559
  alias Regents.Chain.{Address, Signer}

  @impl Ethers.Signer
  def accounts(opts) do
    with {:ok, role} <- fetch_role(opts),
         {:ok, address} <- Signer.address(role, signer_overrides(opts)) do
      {:ok, [address]}
    end
  end

  @impl Ethers.Signer
  def sign_transaction(%Eip1559{} = tx, opts) do
    with {:ok, role} <- fetch_role(opts),
         overrides = signer_overrides(opts),
         :ok <- verify_from_address(role, Keyword.get(opts, :from), overrides),
         tx_map = %{
           chain_id: tx.chain_id,
           nonce: tx.nonce,
           max_priority_fee_per_gas: tx.max_priority_fee_per_gas,
           max_fee_per_gas: tx.max_fee_per_gas,
           gas: tx.gas,
           to: tx.to,
           value: tx.value || 0,
           data: tx.input || <<>>
         },
         {:ok, %{raw: raw}} <- Signer.sign_transaction(role, tx_map, overrides) do
      {:ok, raw}
    end
  end

  def sign_transaction(_unsupported_tx, _opts), do: {:error, :unsupported_transaction_type}

  defp verify_from_address(_role, nil, _overrides), do: :ok

  defp verify_from_address(role, from, overrides) do
    with {:ok, signer_addr} <- Signer.address(role, overrides) do
      if Address.equal?(signer_addr, from), do: :ok, else: {:error, :wrong_signer_address}
    end
  end

  defp fetch_role(opts) when is_list(opts) do
    case Keyword.get(opts, :role) do
      role when is_atom(role) and not is_nil(role) -> {:ok, role}
      _missing -> {:error, :missing_signer_role}
    end
  end

  defp signer_overrides(opts) do
    opts
    |> Keyword.delete(:role)
    |> Keyword.delete(:from)
    |> Enum.reject(fn {_k, v} -> is_nil(v) end)
  end
end
