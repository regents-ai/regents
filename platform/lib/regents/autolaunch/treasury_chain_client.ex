defmodule Regents.Autolaunch.TreasuryChainClient do
  @moduledoc false

  alias RegentChain.{Abi, Address, Call}
  alias Regents.Autolaunch.Chain.Rpc
  alias Regents.Autolaunch.TreasurySecurity

  @manifest_path Application.app_dir(
                   :regents,
                   "priv/autolaunch/contracts/treasury-security-evidence.yaml"
                 )
  @external_resource @manifest_path
  @manifest YamlElixir.read_from_file!(@manifest_path)

  @rpc_opts [log_scope: "autolaunch treasury"]
  @zero "0x0000000000000000000000000000000000000000"
  @sentinel "0x0000000000000000000000000000000000000001"
  @page_size 100
  @max_module_pages 32

  @version_selector Call.selector("VERSION()")
  @owners_selector Call.selector("getOwners()")
  @threshold_selector Call.selector("getThreshold()")
  @exec_selector Call.selector(
                   "execTransaction(address,uint256,bytes,uint8,uint256,uint256,uint256,address,address,bytes)"
                 )
  @execution_success "0x442e715f626346e8c54381002da614f62bee8d27386535b2521ec8540898556e"
  @transfer "0xddf252ad1be2c89b69c2b068fc378daa952ba7f163c4a11628f55a4df523b3ef"

  @singletons Map.new(
                get_in(@manifest, ["safe", "singletons"]),
                &{&1["address"], %{version: &1["version"], code_keccak256: &1["code_keccak256"]}}
              )
  @proxy_runtime_hash get_in(@manifest, ["safe", "proxy_runtime", "runtime_keccak256"])
  @compatibility_fallback get_in(@manifest, ["safe", "compatibility_fallback_handler", "address"])
  @compatibility_fallback_hash get_in(@manifest, [
                                 "safe",
                                 "compatibility_fallback_handler",
                                 "code_keccak256"
                               ])
  @guard_slot get_in(@manifest, ["safe", "storage_slots", "guard"])
  @fallback_slot get_in(@manifest, ["safe", "storage_slots", "fallback_handler"])
  @usdc get_in(@manifest, ["tokens", "usdc"])
  @regent get_in(@manifest, ["tokens", "regent"])

  @type evidence_hashes :: %{
          usdc: String.t() | nil,
          regent: String.t() | nil,
          outbound: String.t() | nil
        }

  @spec observe(String.t(), evidence_hashes()) :: {:ok, map()} | {:error, atom()}
  def observe(address, evidence) do
    with {:ok, block} <- Rpc.safe_block(@rpc_opts),
         {:ok, runtime} <- code(address, block),
         {:ok, observation} <- classify(address, runtime, block) do
      attach_evidence(address, observation, evidence)
    end
  end

  @spec observe_latest(String.t()) :: {:ok, map()} | {:error, atom()}
  def observe_latest(address) do
    with {:ok, block} <- Rpc.latest_block(@rpc_opts),
         {:ok, runtime} <- code(address, block),
         do: classify(address, runtime, block)
  end

  @spec canonical?(non_neg_integer(), String.t()) :: boolean()
  def canonical?(number, hash) when is_integer(number) and number >= 0 do
    if Rpc.valid_hash?(hash),
      do: match?({:ok, true}, Rpc.canonical?(%{number: number, hash: downcase(hash)}, @rpc_opts)),
      else: false
  end

  defp classify(_address, "0x" = runtime, block), do: {:ok, base(runtime, block)}

  defp classify(_address, "0xef0100" <> delegate = runtime, block)
       when byte_size(delegate) == 40,
       do: {:ok, base(runtime, block)}

  defp classify(address, runtime, block) do
    if keccak(runtime) == @proxy_runtime_hash do
      with {:ok, config} <- safe_config(address, block),
           do: {:ok, Map.merge(base(runtime, block), config)}
    else
      {:ok, base(runtime, block)}
    end
  end

  defp base(runtime, block) do
    %{
      block: block,
      runtime_code: runtime,
      runtime_identity: keccak(runtime),
      admitted_safe?: false,
      admitted_split?: false,
      safe_singleton: nil,
      safe_version: nil,
      owners: [],
      threshold: nil,
      modules: [],
      guard: @zero,
      fallback_handler: @zero,
      fallback_admitted?: false,
      evidence: %{}
    }
  end

  defp safe_config(address, block) do
    with {:ok, runtime} <- code(address, block),
         true <- keccak(runtime) == @proxy_runtime_hash,
         {:ok, singleton} <- storage_address(address, "0x0", block, false),
         %{version: version, code_keccak256: code_hash} <- Map.get(@singletons, singleton, false),
         {:ok, singleton_code} <- code(singleton, block),
         true <- keccak(singleton_code) == code_hash,
         {:ok, version_raw} <- call(address, @version_selector, block),
         {:ok, ^version} <- decode_string(version_raw),
         {:ok, owners_raw} <- call(address, @owners_selector, block),
         {:ok, owners} <- decode_address_array(owners_raw),
         true <- owners != [] and Enum.all?(owners, &(&1 != @zero)),
         {:ok, threshold_raw} <- call(address, @threshold_selector, block),
         {:ok, threshold} <- decode_uint(threshold_raw),
         true <- threshold > 0 and threshold <= length(owners),
         {:ok, modules} <- modules(address, block),
         {:ok, guard} <- storage_address(address, @guard_slot, block, true),
         {:ok, fallback} <- storage_address(address, @fallback_slot, block, true),
         {:ok, fallback_admitted?} <- fallback_admitted?(fallback, block) do
      {:ok,
       %{
         admitted_safe?: true,
         safe_singleton: singleton,
         safe_version: version,
         owners: owners,
         threshold: threshold,
         modules: modules,
         guard: guard,
         fallback_handler: fallback,
         fallback_admitted?: fallback_admitted?,
         runtime_identity: keccak(runtime),
         runtime_code: runtime
       }}
    else
      {:error, reason} -> {:error, reason}
      false -> {:error, :treasury_safe_evidence_mismatch}
      _malformed -> {:error, :treasury_observation_incomplete}
    end
  end

  defp attach_evidence(_address, %{admitted_safe?: false} = observation, _hashes),
    do: {:ok, observation}

  defp attach_evidence(address, observation, hashes) do
    fingerprint = TreasurySecurity.fingerprint(address, observation)

    with {:ok, usdc} <-
           token_evidence(address, hashes.usdc, @usdc, observation.block, fingerprint),
         {:ok, regent} <-
           token_evidence(address, hashes.regent, @regent, observation.block, fingerprint),
         {:ok, outbound} <-
           outbound_evidence(address, hashes.outbound, observation.block, fingerprint) do
      {:ok, %{observation | evidence: %{usdc: usdc, regent: regent, outbound: outbound}}}
    end
  end

  defp token_evidence(_safe, nil, _token, _block, _fingerprint), do: {:ok, nil}

  defp token_evidence(safe, hash, token, safe_block, fingerprint) do
    with {:ok, _tx, receipt, receipt_block} <- canonical_receipt(hash, safe_block),
         {:ok, historical} <- safe_config(safe, receipt_block),
         ^fingerprint <-
           TreasurySecurity.fingerprint(safe, Map.merge(historical, %{block: receipt_block})),
         {:ok, log, amount} <- transfer_log(receipt["logs"], token, safe),
         {:ok, log_index} <- quantity(log["logIndex"]),
         :ok <- log_identity(log, hash, receipt_block) do
      {:ok,
       %{
         verified: true,
         transaction_hash: String.downcase(hash),
         receipt_block_number: receipt_block.number,
         receipt_block_hash: receipt_block.hash,
         log_index: log_index,
         token: token,
         amount: Integer.to_string(amount),
         safe_address: safe,
         historical_fingerprint: fingerprint,
         decoded: "erc20_transfer_into_safe"
       }}
    else
      {:error, reason} -> {:error, reason}
      _mismatch -> {:error, :treasury_configuration_drift}
    end
  end

  defp outbound_evidence(_safe, nil, _block, _fingerprint), do: {:ok, nil}

  defp outbound_evidence(safe, hash, safe_block, fingerprint) do
    with {:ok, transaction, receipt, receipt_block} <- canonical_receipt(hash, safe_block),
         {:ok, target} <- Address.normalize(transaction["to"]),
         true <- target == safe,
         {:ok, call} <- decode_exec(transaction["input"]),
         true <- call.operation == 0 and call.target != safe,
         true <- call.value > 0 or call.data != "0x",
         {:ok, historical} <- safe_config(safe, receipt_block),
         ^fingerprint <-
           TreasurySecurity.fingerprint(safe, Map.merge(historical, %{block: receipt_block})),
         {:ok, log} <- execution_success(receipt["logs"], safe),
         {:ok, log_index} <- quantity(log["logIndex"]),
         :ok <- log_identity(log, hash, receipt_block) do
      {:ok,
       %{
         verified: true,
         transaction_hash: String.downcase(hash),
         receipt_block_number: receipt_block.number,
         receipt_block_hash: receipt_block.hash,
         log_index: log_index,
         safe_address: safe,
         target: call.target,
         value: Integer.to_string(call.value),
         operation: "CALL",
         historical_fingerprint: fingerprint,
         decoded: "safe_exec_transaction_success"
       }}
    else
      false -> {:error, :treasury_evidence_invalid}
      {:error, reason} -> {:error, reason}
      _mismatch -> {:error, :treasury_configuration_drift}
    end
  end

  defp canonical_receipt(hash, safe_block) do
    with true <- Rpc.valid_hash?(hash),
         {:ok, receipt} <- Rpc.request("eth_getTransactionReceipt", [hash], @rpc_opts),
         {:ok, tx} <- Rpc.request("eth_getTransactionByHash", [hash], @rpc_opts),
         true <- is_map(receipt) and is_map(tx),
         true <- downcase(receipt["transactionHash"]) == downcase(hash),
         true <- downcase(tx["hash"]) == downcase(hash),
         true <- receipt["status"] == "0x1" and is_list(receipt["logs"]),
         {:ok, number} <- quantity(receipt["blockNumber"]),
         true <- number <= safe_block.number,
         block_hash when is_binary(block_hash) <- receipt["blockHash"],
         true <- Rpc.valid_hash?(block_hash),
         true <- downcase(tx["blockHash"]) == downcase(block_hash),
         {:ok, ^number} <- quantity(tx["blockNumber"]),
         {:ok, true} <- Rpc.canonical?(%{number: number, hash: downcase(block_hash)}, @rpc_opts) do
      {:ok, tx, receipt, %{number: number, hash: downcase(block_hash)}}
    else
      {:error, reason} -> {:error, reason}
      _invalid -> {:error, :treasury_evidence_invalid}
    end
  end

  defp modules(address, block), do: modules(address, block, @sentinel, MapSet.new(), [], 0)

  defp modules(_address, _block, _start, _seen, _modules, @max_module_pages),
    do: {:error, :treasury_module_pagination_incomplete}

  defp modules(address, block, start, seen, acc, pages) do
    if MapSet.member?(seen, start) do
      {:error, :treasury_module_pagination_cycle}
    else
      data = Call.encode("getModulesPaginated(address,uint256)", [start, @page_size])

      with {:ok, raw} <- call(address, data, block),
           {:ok, page, next} <- decode_modules_page(raw),
           true <- Enum.all?(page, &(&1 != @zero)),
           combined <- acc ++ page,
           true <- length(combined) == length(Enum.uniq(combined)) do
        continue_modules(address, block, next, MapSet.put(seen, start), combined, pages)
      else
        {:error, reason} -> {:error, reason}
        _invalid -> {:error, :treasury_module_pagination_incomplete}
      end
    end
  end

  defp continue_modules(_address, _block, @sentinel, _seen, combined, _pages), do: {:ok, combined}

  defp continue_modules(address, block, next, seen, combined, pages),
    do: modules(address, block, next, seen, combined, pages + 1)

  defp transfer_log(logs, token, safe) do
    matches =
      Enum.filter(logs, fn
        %{"address" => emitter, "topics" => [topic, _from, to], "data" => data} ->
          Address.equal?(emitter, token) and downcase(topic) == @transfer and
            decode_word_address(to, false) == {:ok, safe} and
            match?({:ok, n} when n > 0, decode_uint(data))

        _ ->
          false
      end)

    case matches do
      [%{"data" => data} = log] ->
        {:ok, amount} = decode_uint(data)
        {:ok, log, amount}

      _ ->
        {:error, :treasury_transfer_evidence_invalid}
    end
  end

  defp execution_success(logs, safe) do
    matches =
      Enum.filter(logs, fn
        %{"address" => emitter, "topics" => [topic, tx_hash], "data" => data} ->
          Address.equal?(emitter, safe) and downcase(topic) == @execution_success and
            Rpc.valid_hash?(tx_hash) and Rpc.valid_hash?(data)

        _ ->
          false
      end)

    case matches do
      [log] -> {:ok, log}
      _ -> {:error, :treasury_execution_evidence_invalid}
    end
  end

  defp decode_exec(@exec_selector <> body_hex) when rem(byte_size(body_hex), 64) == 0 do
    with {:ok,
          <<0::96, target::binary-size(20), value::256, offset::256, operation::256,
            _rest::binary>> = body} <- Base.decode16(body_hex, case: :mixed),
         {:ok, target} <- Address.normalize(Address.encode(target)),
         true <- rem(offset, 32) == 0 and offset + 32 <= byte_size(body),
         <<size::256>> <- binary_part(body, offset, 32),
         true <- size <= 131_072 and offset + 32 + size <= byte_size(body),
         data <- binary_part(body, offset + 32, size) do
      {:ok,
       %{
         target: target,
         value: value,
         data: "0x" <> Base.encode16(data, case: :lower),
         operation: operation
       }}
    else
      _ -> {:error, :treasury_execution_input_invalid}
    end
  end

  defp decode_exec(_input), do: {:error, :treasury_execution_input_invalid}

  defp decode_string(raw) do
    with {:ok, bytes} <- Abi.bytes(raw),
         {:ok, [decoded]} <- Abi.decode(bytes, [:bytes]),
         true <- byte_size(decoded) <= 128 and String.valid?(decoded) do
      {:ok, decoded}
    else
      _ -> {:error, :invalid_chain_response}
    end
  end

  defp decode_address_array(raw) do
    with {:ok, bytes} <- Abi.bytes(raw),
         {:ok, [addresses]} <- Abi.decode(bytes, [{:array, :address}]),
         true <- Enum.count_until(addresses, 257) <= 256 and Enum.all?(addresses, &(&1 != @zero)) do
      {:ok, addresses}
    else
      _ -> {:error, :invalid_chain_response}
    end
  end

  defp decode_modules_page(raw) do
    with {:ok, bytes} <- Abi.bytes(raw),
         {:ok, [page, next]} <- Abi.decode(bytes, [{:array, :address}, :address]),
         true <- length(page) <= @page_size and next != @zero do
      {:ok, page, next}
    else
      _ -> {:error, :invalid_chain_response}
    end
  end

  defp decode_uint(raw) do
    with {:ok, bytes} <- Abi.bytes(raw),
         {:ok, value} <- Abi.word(bytes, {:uint, 256}) do
      {:ok, value}
    else
      _ -> {:error, :invalid_chain_response}
    end
  end

  defp decode_word_address(raw, allow_zero?) do
    with {:ok, bytes} <- Abi.bytes(raw),
         {:ok, address} <- Abi.word(bytes, :address),
         true <- allow_zero? or address != @zero do
      {:ok, address}
    else
      _ -> {:error, :invalid_chain_response}
    end
  end

  defp storage_address(address, slot, block, allow_zero?) do
    with {:ok, raw} <-
           Rpc.request("eth_getStorageAt", [address, slot, block_ref(block)], @rpc_opts),
         do: decode_word_address(raw, allow_zero?)
  end

  defp fallback_admitted?(@zero, _block), do: {:ok, true}

  defp fallback_admitted?(@compatibility_fallback, block) do
    with {:ok, runtime} <- code(@compatibility_fallback, block),
         do: {:ok, keccak(runtime) == @compatibility_fallback_hash}
  end

  defp fallback_admitted?(_fallback, _block), do: {:ok, false}

  defp code(address, block) do
    with {:ok, raw} <- Rpc.request("eth_getCode", [address, block_ref(block)], @rpc_opts),
         {:ok, _bytes} <- Abi.bytes(raw) do
      {:ok, downcase(raw)}
    else
      {:error, reason} -> {:error, reason}
      _ -> {:error, :invalid_chain_response}
    end
  end

  defp call(address, data, block),
    do: Rpc.request("eth_call", [%{to: address, data: data}, block_ref(block)], @rpc_opts)

  defp block_ref(%{hash: hash}), do: %{blockHash: hash, requireCanonical: true}

  defp log_identity(log, tx_hash, block) do
    with true <- downcase(log["transactionHash"]) == downcase(tx_hash),
         true <- downcase(log["blockHash"]) == downcase(block.hash),
         {:ok, number} <- quantity(log["blockNumber"]),
         true <- number == block.number do
      :ok
    else
      _ -> {:error, :treasury_evidence_invalid}
    end
  end

  defp quantity("0x0"), do: {:ok, 0}

  defp quantity("0x" <> <<first, _::binary>> = encoded)
       when first in ?1..?9 or first in ?a..?f do
    with {:ok, value} <- Abi.quantity(encoded),
         true <- encoded == "0x" <> String.downcase(Integer.to_string(value, 16)) do
      {:ok, value}
    else
      _ -> {:error, :invalid_chain_response}
    end
  end

  defp quantity(_value), do: {:error, :invalid_chain_response}

  defp keccak(raw) do
    case Abi.bytes(raw) do
      {:ok, bytes} -> "0x" <> Base.encode16(ExKeccak.hash_256(bytes), case: :lower)
      :error -> "invalid"
    end
  end

  defp downcase(value) when is_binary(value), do: String.downcase(value)
  defp downcase(_value), do: nil
end
