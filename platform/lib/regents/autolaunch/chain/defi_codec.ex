defmodule Regents.Autolaunch.Chain.DefiCodec do
  @moduledoc false
  alias RegentChain.{Call, Review}
  alias Regents.Autolaunch.Chain.{Abi, Multicall}

  def words(bin, count, reverted \\ :chain_unavailable)

  def words(bin, count, _rev) when is_binary(bin) and byte_size(bin) == count * 32,
    do: {:ok, for(<<word::256 <- bin>>, do: word)}

  def words(:reverted, _count, rev), do: {:error, rev}
  def words(_other, _count, _rev), do: {:error, :invalid_chain_response}

  def uint(raw, rev \\ :chain_unavailable)
  def uint(<<value::256>>, _rev), do: {:ok, value}
  def uint(:reverted, rev), do: {:error, rev}
  def uint(_other, _rev), do: {:error, :invalid_chain_response}

  def address(raw, rev \\ :chain_unavailable)

  def address(<<0::96, bytes::binary-size(20)>>, _rev),
    do: {:ok, "0x" <> Base.encode16(bytes, case: :lower)}

  def address(:reverted, rev), do: {:error, rev}
  def address(_other, _rev), do: {:error, :invalid_chain_response}
  def optional_address(<<0::256>>, _rev), do: {:ok, nil}
  def optional_address(raw, rev), do: address(raw, rev)

  def word_hex(raw, rev \\ :chain_unavailable)

  def word_hex(<<bytes::binary-size(32)>>, _rev),
    do: {:ok, "0x" <> Base.encode16(bytes, case: :lower)}

  def word_hex(:reverted, rev), do: {:error, rev}
  def word_hex(_other, _rev), do: {:error, :invalid_chain_response}

  def hex_pad(word, len \\ 64),
    do: word |> Integer.to_string(16) |> String.downcase() |> String.pad_leading(len, "0")

  def word_address(word), do: "0x" <> hex_pad(word, 40)

  def string(raw, rev \\ :chain_unavailable)

  def string(<<offset::256, _rest::binary>> = bin, _rev) when offset <= byte_size(bin) - 32 do
    case binary_part(bin, offset, byte_size(bin) - offset) do
      <<len::256, bytes::binary-size(len), _tail::binary>> ->
        if String.valid?(bytes), do: {:ok, bytes}, else: {:error, :invalid_chain_response}

      _malformed ->
        {:error, :invalid_chain_response}
    end
  end

  def string(:reverted, rev), do: {:error, rev}
  def string(_other, _rev), do: {:error, :invalid_chain_response}

  def enum(table, code) do
    case Map.fetch(table, code) do
      {:ok, value} -> {:ok, value}
      :error -> {:error, :invalid_chain_response}
    end
  end

  def each(items, fun) do
    items
    |> Enum.reduce_while({:ok, []}, fn item, {:ok, acc} ->
      case fun.(item) do
        {:ok, value} -> {:cont, {:ok, [value | acc]}}
        error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, values} -> {:ok, Enum.reverse(values)}
      error -> error
    end
  end

  def decode_map(raws, specs, rev \\ :chain_unavailable) do
    raws
    |> Enum.zip(specs)
    |> each(fn {raw, {key, type}} ->
      with {:ok, value} <- decode_type(type, raw, rev), do: {:ok, {key, value}}
    end)
    |> case do
      {:ok, pairs} -> {:ok, Map.new(pairs)}
      error -> error
    end
  end

  defp decode_type(:uint, raw, rev), do: uint(raw, rev)
  defp decode_type(:address, raw, rev), do: address(raw, rev)
  defp decode_type(:optional_address, raw, rev), do: optional_address(raw, rev)
  defp decode_type(:word_hex, raw, rev), do: word_hex(raw, rev)
  defp decode_type(:string, raw, rev), do: string(raw, rev)

  defp decode_type({:enum, table}, raw, rev) do
    with {:ok, code} <- uint(raw, rev), do: enum(table, code)
  end

  def amounts(reads, block, opts, rev \\ :chain_unavailable) do
    with {:ok, answers} <- Multicall.read(reads, block, opts),
         do: each(answers, &uint(&1, rev))
  end

  def approve_step(name, token, spender, amount),
    do: Review.step(name, token, Abi.encode_erc20("approve", [spender, amount]))

  def call_step(name, to, sig, args, wei \\ 0),
    do: Review.step(name, to, Call.encode(sig, args), wei)

  def eth_balance_call(wallet),
    do: {Multicall.address(), Call.encode("getEthBalance(address)", [wallet])}

  def block_summary(block) do
    %{
      number: block.number,
      hash: block.hash,
      timestamp: block.timestamp,
      read_at: block.timestamp |> DateTime.from_unix!() |> DateTime.to_iso8601()
    }
  end
end
