defmodule Regents.Autolaunch.Chain.Multicall do
  @moduledoc false
  alias Regents.Autolaunch.Chain.Rpc

  @address "0xca11bde05977b3631167028862be2a173976ca11"
  @selector "0x82ad56cb"
  @batch 200
  @concurrency 8
  @timeout 20_000
  @type read :: {contract :: String.t(), calldata :: String.t()}

  def address, do: @address
  def batch, do: @batch

  def read(reads, block, opts) do
    reads
    |> Enum.chunk_every(@batch)
    |> Task.async_stream(&aggregate(&1, block, opts),
      max_concurrency: @concurrency,
      timeout: @timeout,
      on_timeout: :kill_task
    )
    |> Enum.reduce_while({:ok, []}, fn
      {:ok, {:ok, answers}}, {:ok, kept} -> {:cont, {:ok, [answers | kept]}}
      {:ok, {:error, _reason} = error}, _kept -> {:halt, error}
      {:exit, _reason}, _kept -> {:halt, {:error, :chain_unavailable}}
    end)
    |> case do
      {:ok, kept} -> {:ok, kept |> Enum.reverse() |> Enum.concat()}
      error -> error
    end
  end

  defp aggregate(reads, block, opts) do
    with {:ok, returned} <- Rpc.call_raw(@address, encode(reads), block, opts) do
      case decode(returned, length(reads)) do
        :error -> {:error, :invalid_chain_response}
        answers -> {:ok, answers}
      end
    end
  end

  defp encode(reads) do
    tuples = Enum.map(reads, &tuple/1)

    {offsets, _end} =
      Enum.map_reduce(tuples, length(tuples) * 32, &{<<&2::256>>, &2 + byte_size(&1)})

    @selector <>
      Base.encode16(IO.iodata_to_binary([<<32::256, length(tuples)::256>>, offsets, tuples]),
        case: :lower
      )
  end

  defp tuple({"0x" <> contract, "0x" <> calldata}) do
    data = Base.decode16!(calldata, case: :mixed)
    padding = rem(32 - rem(byte_size(data), 32), 32)

    <<String.to_integer(contract, 16)::256, 1::256, 96::256, byte_size(data)::256, data::binary,
      0::size(padding)-unit(8)>>
  end

  defp decode(<<32::256, count::256, body::binary>>, count) when byte_size(body) >= count * 32 do
    answers = for <<offset::256 <- binary_part(body, 0, count * 32)>>, do: answer(body, offset)
    if :error in answers, do: :error, else: answers
  end

  defp decode(_returned, _count), do: :error

  defp answer(body, offset) when offset <= byte_size(body) do
    case binary_part(body, offset, byte_size(body) - offset) do
      <<1::256, 64::256, size::256, data::binary-size(size), _rest::binary>> -> data
      <<0::256, 64::256, _reason::binary>> -> :reverted
      _malformed -> :error
    end
  end

  defp answer(_body, _offset), do: :error
end
