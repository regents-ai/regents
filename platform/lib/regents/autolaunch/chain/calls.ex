defmodule Regents.Autolaunch.Chain.Calls do
  @moduledoc false
  alias RegentChain.{Address, BuilderCode}
  alias Regents.Autolaunch.Chain.{Abi, Client}

  @user_operation "UserOperationEvent(bytes32,address,address,uint256,bool,uint256,uint256)"
  @entry_points [
    "0x5ff137d4b0fdcd49dca30c7cf57e578a026d2789",
    "0x0000000071727de22e5e9d8baf0edac6f37da032",
    "0x4337084d9e255ff0702461cf8895ce9e3b5ff108"
  ]

  @type outcome :: :pending | :confirmed | :nothing | :reverted
  @type proof :: %{emitter: String.t(), event: String.t()}

  def outcome(%{chain: chain, signer: signer, steps: steps}, hash, proof, client \\ Client) do
    with {:ok, tx} when is_map(tx) <- client.transaction(chain, hash),
         true <- carries?(tx, chain, signer, steps) || {:error, :not_this_step},
         {:ok, receipt} when is_map(receipt) <- client.receipt(chain, hash) do
      status(receipt, tx, signer, proof)
    else
      {:ok, nil} -> {:ok, :pending}
      error -> error
    end
  end

  defp carries?(tx, %{chain_id: chain_id}, signer, steps) do
    input = String.downcase(tx["input"] || "")

    quantity(tx["chainId"]) == chain_id and
      (Address.equal?(tx["from"], signer) or String.contains?(input, bare(signer))) and
      Enum.all?(steps, &(&1.value == "0x0" and String.contains?(input, bare(&1.to)))) and
      in_order?(input, Enum.map(steps, &bare(BuilderCode.call(&1.data))))
  end

  defp in_order?(input, datas) do
    Enum.reduce_while(datas, 0, fn data, from ->
      case :binary.match(input, data, scope: {from, byte_size(input) - from}) do
        {at, length} -> {:cont, at + length}
        :nomatch -> {:halt, :missing}
      end
    end) != :missing
  end

  defp status(%{"status" => "0x0"}, _tx, _signer, _proof), do: {:ok, :reverted}

  defp status(%{"status" => "0x1"} = receipt, tx, signer, proof) do
    logs = if is_list(receipt["logs"]), do: receipt["logs"], else: []

    ran =
      if Address.equal?(tx["from"], signer),
        do: {:ok, :confirmed},
        else: operation(logs, signer)

    case ran do
      {:ok, :confirmed} -> proved(logs, signer, proof)
      other -> other
    end
  end

  defp status(_receipt, _tx, _signer, _proof), do: {:ok, :pending}

  # The entry point's record of the signer's operation in this transaction:
  defp operation(logs, signer) do
    topic = Abi.topic0(@user_operation)
    sender = word(signer)

    Enum.find_value(logs, {:error, :not_this_step}, fn
      %{"address" => emitter, "topics" => [first, _hash, account | _rest], "data" => "0x" <> data} ->
        if String.downcase(emitter) in @entry_points and String.downcase(first) == topic and
             String.downcase(account) == sender,
           do: success(data)

      _other ->
        nil
    end)
  end

  defp proved(logs, signer, %{emitter: emitter, event: event}) do
    topic = Abi.topic0(event)
    account = word(signer)

    written? =
      Enum.any?(logs, fn
        %{"address" => from, "topics" => [first, named | _rest]} ->
          Address.equal?(from, emitter) and String.downcase(first) == topic and
            String.downcase(named) == account

        _other ->
          false
      end)

    if written?, do: {:ok, :confirmed}, else: {:ok, :nothing}
  end

  defp word(address), do: "0x" <> String.pad_leading(bare(address), 64, "0")

  defp success(<<_nonce::binary-size(64), word::binary-size(64), _rest::binary>>),
    do: if(String.to_integer(word, 16) == 1, do: {:ok, :confirmed}, else: {:ok, :reverted})

  defp success(_data), do: {:error, :not_this_step}
  defp bare("0x" <> hex), do: String.downcase(hex)
  defp quantity("0x" <> hex) when hex != "", do: String.to_integer(hex, 16)
  defp quantity(_value), do: :unreadable
end
