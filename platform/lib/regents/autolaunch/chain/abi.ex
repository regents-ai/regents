defmodule Regents.Autolaunch.Chain.Abi do
  @moduledoc false

  alias RegentChain.{Address, Call, Event}

  @manifest_path Application.app_dir(:regents, "priv/autolaunch/contracts/chain-contracts.yaml")
  @external_resource @manifest_path

  @evidence @manifest_path
            |> YamlElixir.read_from_file!()
            |> get_in(["contracts", Access.at(0), "reviewed_action_evidence"])
            |> Map.new(&{&1["contract_id"], &1})

  @erc20 %{
    "approve" => "approve(address,uint256)",
    "balance_of" => "balanceOf(address)",
    "allowance" => "allowance(address,address)"
  }

  def declared!(abi, kind, signature) do
    [name] = Regex.run(~r/^(\w+)\(/, signature, capture: :all_but_first)

    Enum.any?(abi, fn
      %{"type" => ^kind, "name" => ^name, "inputs" => inputs} ->
        "#{name}(#{Enum.map_join(inputs, ",", & &1["type"])})" == signature

      _entry ->
        false
    end) || raise "pinned ABI is missing #{signature}"
  end

  def usdc_address,
    do: get_in(@evidence, ["regent_revenue_staking", "onchain_constants", "usdc"])

  def regent_address, do: @evidence["regent_erc20"]["address"]

  def encode_erc20(id, arguments) when is_map_key(@erc20, id),
    do: Call.encode(@erc20[id], arguments)

  defdelegate topic0(signature), to: Event
  defdelegate word_address(value), to: Event, as: :address

  def one_event(logs, topic, emitter, indexed_count, data_words) when is_list(logs) do
    case Enum.filter(logs, &emitted?(&1, topic, emitter)) do
      [log] -> decode_event(log, indexed_count, data_words)
      _absent_or_duplicated -> :error
    end
  end

  def one_event(_logs, _topic, _emitter, _indexed_count, _data_words), do: :error

  def address_word(address) do
    case Address.normalize(address) do
      {:ok, "0x" <> hex} -> String.pad_leading(hex, 64, "0")
      :error -> raise ArgumentError, "wallet address is invalid"
    end
  end

  defp emitted?(%{"address" => address, "topics" => [topic | _]}, expected, emitter)
       when is_binary(topic),
       do: String.downcase(topic) == expected and Address.equal?(address, emitter)

  defp emitted?(_log, _expected, _emitter), do: false

  defp decode_event(%{"topics" => [_ | indexed], "data" => "0x" <> data}, count, width)
       when length(indexed) == count and byte_size(data) == width * 64 do
    topics = for "0x" <> hex <- indexed, byte_size(hex) == 64, into: "", do: hex

    with true <- byte_size(topics) == count * 64,
         {:ok, indexed_words} <- decode_words(topics),
         {:ok, data_words} <- decode_words(data) do
      {:ok, {indexed_words, data_words}}
    else
      _malformed -> :error
    end
  end

  defp decode_event(_log, _count, _width), do: :error

  defp decode_words(hex) do
    case Base.decode16(hex, case: :mixed) do
      {:ok, bytes} -> {:ok, for(<<word::256 <- bytes>>, do: word)}
      :error -> :error
    end
  end
end
