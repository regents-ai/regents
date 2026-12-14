defmodule Regents.Chain.Signer.Local do
  @moduledoc """
  Local secp256k1 operational signer backend (`mode: :local`).

  Wraps the existing local signing primitives (`RegentChain.Transaction`,
  `RegentChain.Typed`, `ExSecp256k1`) with zero behavioral change for
  deployments that have not yet cut over a role to Coinbase CDP Server Wallets.
  Private key material is never logged or included in error tuples.
  """

  @behaviour Regents.Chain.Signer

  alias RegentChain.{Transaction, Typed}

  @curve_order 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141

  @impl true
  def address(config) do
    with {:ok, raw_pk} <- decode_private_key(fetch_key(config)),
         {:ok, addr} <- Transaction.address(raw_pk) do
      {:ok, String.downcase(addr)}
    else
      {:error, reason} -> {:error, reason}
      :error -> {:error, :invalid_private_key}
    end
  end

  @impl true
  def sign_transaction(_role, tx, config) when is_map(tx) do
    with {:ok, raw_pk} <- decode_private_key(fetch_key(config)),
         {:ok, signed} <- Transaction.sign(tx, raw_pk) do
      {:ok, signed}
    else
      {:error, reason} -> {:error, reason}
      :error -> {:error, :transaction_sign_failed}
    end
  end

  @impl true
  def sign_typed_data(_role, typed_data, config) when is_map(typed_data) do
    with {:ok, raw_pk} <- decode_private_key(fetch_key(config)),
         {:ok, digest} <- Typed.digest(typed_data),
         {:ok, {r, s, recovery}} <- ExSecp256k1.sign(digest, raw_pk) do
      {:ok, "0x" <> Base.encode16(r <> s <> <<recovery + 27>>, case: :lower)}
    else
      {:error, reason} -> {:error, reason}
      :error -> {:error, :invalid_typed_data}
    end
  end

  @doc false
  @spec decode_private_key(term()) :: {:ok, <<_::256>>} | {:error, atom()}
  def decode_private_key(<<n::256>> = raw) when n > 0 and n < @curve_order, do: {:ok, raw}

  def decode_private_key(hex) when is_binary(hex) do
    trimmed =
      hex
      |> String.trim()
      |> String.trim_leading("0x")
      |> String.trim_leading("0X")

    if byte_size(trimmed) == 64 do
      case Base.decode16(trimmed, case: :mixed) do
        {:ok, <<n::256>> = raw} when n > 0 and n < @curve_order -> {:ok, raw}
        _invalid -> {:error, :invalid_private_key}
      end
    else
      {:error, :invalid_private_key}
    end
  end

  def decode_private_key(nil), do: {:error, :missing_private_key}
  def decode_private_key(_other), do: {:error, :invalid_private_key}

  defp fetch_key(kw) when is_list(kw), do: Keyword.get(kw, :private_key)
  defp fetch_key(map) when is_map(map), do: Map.get(map, :private_key)
  defp fetch_key(_), do: nil
end
