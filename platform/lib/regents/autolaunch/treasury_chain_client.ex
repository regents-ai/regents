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
  @version_sel Call.selector("VERSION()")
  @owners_sel Call.selector("getOwners()")
  @threshold_sel Call.selector("getThreshold()")
  @exec_sel Call.selector(
              "execTransaction(address,uint256,bytes,uint8,uint256,uint256,uint256,address,address,bytes)"
            )
  @execution_success "0x442e715f626346e8c54381002da614f62bee8d27386535b2521ec8540898556e"
  @transfer "0xddf252ad1be2c89b69c2b068fc378daa952ba7f163c4a11628f55a4df523b3ef"

  @singletons Map.new(
                get_in(@manifest, ["safe", "singletons"]),
                &{&1["address"], %{version: &1["version"], code_keccak256: &1["code_keccak256"]}}
              )
  @proxy_runtime_hash get_in(@manifest, ["safe", "proxy_runtime", "runtime_keccak256"])
  @compat_fallback get_in(@manifest, ["safe", "compatibility_fallback_handler", "address"])
  @compat_fallback_hash get_in(@manifest, [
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

  def observe(addr, evidence) do
    with {:ok, blk} <- Rpc.safe_block(@rpc_opts),
         {:ok, rt} <- code(addr, blk),
         {:ok, obs} <- classify(addr, rt, blk),
         do: attach_evidence(addr, obs, evidence)
  end

  def observe_latest(addr) do
    with {:ok, blk} <- Rpc.latest_block(@rpc_opts),
         {:ok, rt} <- code(addr, blk),
         do: classify(addr, rt, blk)
  end

  def canonical?(num, hash) when is_integer(num) and num >= 0 do
    if Rpc.valid_hash?(hash),
      do: match?({:ok, true}, Rpc.canonical?(%{number: num, hash: downcase(hash)}, @rpc_opts)),
      else: false
  end

  defp classify(_, "0x" = rt, blk), do: {:ok, base(rt, blk)}
  defp classify(_, "0xef0100" <> d = rt, blk) when byte_size(d) == 40, do: {:ok, base(rt, blk)}

  defp classify(addr, rt, blk) do
    if keccak(rt) == @proxy_runtime_hash do
      with {:ok, cfg} <- safe_config(addr, blk), do: {:ok, Map.merge(base(rt, blk), cfg)}
    else
      {:ok, base(rt, blk)}
    end
  end

  defp base(rt, blk) do
    %{
      block: blk,
      runtime_code: rt,
      runtime_identity: keccak(rt),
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

  defp safe_config(addr, blk) do
    with {:ok, rt} <- code(addr, blk),
         true <- keccak(rt) == @proxy_runtime_hash,
         {:ok, sing} <- storage_address(addr, "0x0", blk, false),
         %{version: ver, code_keccak256: chash} <- Map.get(@singletons, sing, false),
         {:ok, scode} <- code(sing, blk),
         true <- keccak(scode) == chash,
         {:ok, vraw} <- call(addr, @version_sel, blk),
         {:ok, ^ver} <- decode_string(vraw),
         {:ok, oraw} <- call(addr, @owners_sel, blk),
         {:ok, owners} <- decode_address_array(oraw),
         true <- owners != [] and Enum.all?(owners, &(&1 != @zero)),
         {:ok, traw} <- call(addr, @threshold_sel, blk),
         {:ok, thresh} <- decode_uint(traw),
         true <- thresh > 0 and thresh <= length(owners),
         {:ok, mods} <- modules(addr, blk),
         {:ok, guard} <- storage_address(addr, @guard_slot, blk, true),
         {:ok, fb} <- storage_address(addr, @fallback_slot, blk, true),
         {:ok, fb_ok?} <- fallback_admitted?(fb, blk) do
      {:ok,
       %{
         admitted_safe?: true,
         safe_singleton: sing,
         safe_version: ver,
         owners: owners,
         threshold: thresh,
         modules: mods,
         guard: guard,
         fallback_handler: fb,
         fallback_admitted?: fb_ok?,
         runtime_identity: keccak(rt),
         runtime_code: rt
       }}
    else
      {:error, r} -> {:error, r}
      false -> {:error, :treasury_safe_evidence_mismatch}
      _ -> {:error, :treasury_observation_incomplete}
    end
  end

  defp attach_evidence(_, %{admitted_safe?: false} = obs, _), do: {:ok, obs}

  defp attach_evidence(addr, obs, hs) do
    fp = TreasurySecurity.fingerprint(addr, obs)

    with {:ok, u} <- token_evidence(addr, hs.usdc, @usdc, obs.block, fp),
         {:ok, r} <- token_evidence(addr, hs.regent, @regent, obs.block, fp),
         {:ok, o} <- outbound_evidence(addr, hs.outbound, obs.block, fp),
         do: {:ok, %{obs | evidence: %{usdc: u, regent: r, outbound: o}}}
  end

  defp token_evidence(_, nil, _, _, _), do: {:ok, nil}

  defp token_evidence(safe, hash, tok, safe_blk, fp) do
    with {:ok, _, rcpt, rblk} <- canonical_receipt(hash, safe_blk),
         {:ok, hist} <- safe_config(safe, rblk),
         ^fp <- TreasurySecurity.fingerprint(safe, Map.put(hist, :block, rblk)),
         {:ok, log, amt} <- transfer_log(rcpt["logs"], tok, safe),
         {:ok, idx} <- quantity(log["logIndex"]),
         :ok <- log_identity(log, hash, rblk) do
      {:ok,
       Map.merge(ev_base(hash, rblk, idx, safe, fp), %{
         token: tok,
         amount: "#{amt}",
         decoded: "erc20_transfer_into_safe"
       })}
    else
      {:error, r} -> {:error, r}
      _ -> {:error, :treasury_configuration_drift}
    end
  end

  defp outbound_evidence(_, nil, _, _), do: {:ok, nil}

  defp outbound_evidence(safe, hash, safe_blk, fp) do
    with {:ok, tx, rcpt, rblk} <- canonical_receipt(hash, safe_blk),
         {:ok, tgt} <- Address.normalize(tx["to"]),
         true <- tgt == safe,
         {:ok, c} <- decode_exec(tx["input"]),
         true <- c.operation == 0 and c.target != safe and (c.value > 0 or c.data != "0x"),
         {:ok, hist} <- safe_config(safe, rblk),
         ^fp <- TreasurySecurity.fingerprint(safe, Map.put(hist, :block, rblk)),
         {:ok, log} <- execution_success(rcpt["logs"], safe),
         {:ok, idx} <- quantity(log["logIndex"]),
         :ok <- log_identity(log, hash, rblk) do
      {:ok,
       Map.merge(ev_base(hash, rblk, idx, safe, fp), %{
         target: c.target,
         value: "#{c.value}",
         operation: "CALL",
         decoded: "safe_exec_transaction_success"
       })}
    else
      false -> {:error, :treasury_evidence_invalid}
      {:error, r} -> {:error, r}
      _ -> {:error, :treasury_configuration_drift}
    end
  end

  defp ev_base(hash, rblk, idx, safe, fp) do
    %{
      verified: true,
      transaction_hash: String.downcase(hash),
      receipt_block_number: rblk.number,
      receipt_block_hash: rblk.hash,
      log_index: idx,
      safe_address: safe,
      historical_fingerprint: fp
    }
  end

  defp canonical_receipt(hash, safe_blk) do
    with true <- Rpc.valid_hash?(hash),
         {:ok, rcpt} <- Rpc.request("eth_getTransactionReceipt", [hash], @rpc_opts),
         {:ok, tx} <- Rpc.request("eth_getTransactionByHash", [hash], @rpc_opts),
         true <- is_map(rcpt) and is_map(tx),
         true <-
           downcase(rcpt["transactionHash"]) == downcase(hash) and
             downcase(tx["hash"]) == downcase(hash),
         true <- rcpt["status"] == "0x1" and is_list(rcpt["logs"]),
         {:ok, num} <- quantity(rcpt["blockNumber"]),
         true <- num <= safe_blk.number,
         bh when is_binary(bh) <- rcpt["blockHash"],
         true <- Rpc.valid_hash?(bh) and downcase(tx["blockHash"]) == downcase(bh),
         {:ok, ^num} <- quantity(tx["blockNumber"]),
         {:ok, true} <- Rpc.canonical?(%{number: num, hash: downcase(bh)}, @rpc_opts) do
      {:ok, tx, rcpt, %{number: num, hash: downcase(bh)}}
    else
      {:error, r} -> {:error, r}
      _ -> {:error, :treasury_evidence_invalid}
    end
  end

  defp modules(addr, blk), do: modules(addr, blk, @sentinel, MapSet.new(), [], 0)

  defp modules(_, _, _, _, _, @max_module_pages),
    do: {:error, :treasury_module_pagination_incomplete}

  defp modules(addr, blk, start, seen, acc, pages) do
    if MapSet.member?(seen, start) do
      {:error, :treasury_module_pagination_cycle}
    else
      data = Call.encode("getModulesPaginated(address,uint256)", [start, @page_size])

      with {:ok, raw} <- call(addr, data, blk),
           {:ok, page, next} <- decode_modules_page(raw),
           true <- Enum.all?(page, &(&1 != @zero)),
           combined = acc ++ page,
           true <- length(combined) == length(Enum.uniq(combined)) do
        continue_modules(addr, blk, next, MapSet.put(seen, start), combined, pages)
      else
        {:error, r} -> {:error, r}
        _ -> {:error, :treasury_module_pagination_incomplete}
      end
    end
  end

  defp continue_modules(_, _, @sentinel, _, combined, _), do: {:ok, combined}
  defp continue_modules(a, b, n, s, c, p), do: modules(a, b, n, s, c, p + 1)

  defp transfer_log(logs, tok, safe) do
    matches =
      Enum.filter(logs, fn
        %{"address" => em, "topics" => [t, _, to], "data" => d} ->
          Address.equal?(em, tok) and downcase(t) == @transfer and
            decode_word_address(to, false) == {:ok, safe} and
            match?({:ok, n} when n > 0, decode_uint(d))

        _ ->
          false
      end)

    case matches do
      [%{"data" => d} = log] ->
        {:ok, amt} = decode_uint(d)
        {:ok, log, amt}

      _ ->
        {:error, :treasury_transfer_evidence_invalid}
    end
  end

  defp execution_success(logs, safe) do
    matches =
      Enum.filter(logs, fn
        %{"address" => em, "topics" => [t, h], "data" => d} ->
          Address.equal?(em, safe) and downcase(t) == @execution_success and Rpc.valid_hash?(h) and
            Rpc.valid_hash?(d)

        _ ->
          false
      end)

    case matches do
      [log] -> {:ok, log}
      _ -> {:error, :treasury_execution_evidence_invalid}
    end
  end

  defp decode_exec(@exec_sel <> hex) when rem(byte_size(hex), 64) == 0 do
    with {:ok, <<0::96, tgt::binary-size(20), val::256, off::256, op::256, _::binary>> = body} <-
           Base.decode16(hex, case: :mixed),
         {:ok, tgt} <- Address.normalize(Address.encode(tgt)),
         true <- rem(off, 32) == 0 and off + 32 <= byte_size(body),
         <<sz::256>> <- binary_part(body, off, 32),
         true <- sz <= 131_072 and off + 32 + sz <= byte_size(body) do
      data = binary_part(body, off + 32, sz)

      {:ok,
       %{target: tgt, value: val, data: "0x" <> Base.encode16(data, case: :lower), operation: op}}
    else
      _ -> {:error, :treasury_execution_input_invalid}
    end
  end

  defp decode_exec(_), do: {:error, :treasury_execution_input_invalid}

  defp decode_string(raw) do
    with {:ok, b} <- Abi.bytes(raw),
         {:ok, [s]} <- Abi.decode(b, [:bytes]),
         true <- byte_size(s) <= 128 and String.valid?(s),
         do: {:ok, s},
         else: (_ -> {:error, :invalid_chain_response})
  end

  defp decode_address_array(raw) do
    with {:ok, b} <- Abi.bytes(raw),
         {:ok, [as]} <- Abi.decode(b, [{:array, :address}]),
         true <- Enum.count_until(as, 257) <= 256 and Enum.all?(as, &(&1 != @zero)),
         do: {:ok, as},
         else: (_ -> {:error, :invalid_chain_response})
  end

  defp decode_modules_page(raw) do
    with {:ok, b} <- Abi.bytes(raw),
         {:ok, [page, next]} <- Abi.decode(b, [{:array, :address}, :address]),
         true <- length(page) <= @page_size and next != @zero,
         do: {:ok, page, next},
         else: (_ -> {:error, :invalid_chain_response})
  end

  defp decode_uint(raw) do
    with {:ok, b} <- Abi.bytes(raw),
         {:ok, v} <- Abi.word(b, {:uint, 256}),
         do: {:ok, v},
         else: (_ -> {:error, :invalid_chain_response})
  end

  defp decode_word_address(raw, allow_zero?) do
    with {:ok, b} <- Abi.bytes(raw),
         {:ok, a} <- Abi.word(b, :address),
         true <- allow_zero? or a != @zero,
         do: {:ok, a},
         else: (_ -> {:error, :invalid_chain_response})
  end

  defp storage_address(addr, slot, blk, allow_zero?) do
    with {:ok, raw} <- Rpc.request("eth_getStorageAt", [addr, slot, block_ref(blk)], @rpc_opts),
         do: decode_word_address(raw, allow_zero?)
  end

  defp fallback_admitted?(@zero, _), do: {:ok, true}

  defp fallback_admitted?(@compat_fallback, blk) do
    with {:ok, rt} <- code(@compat_fallback, blk), do: {:ok, keccak(rt) == @compat_fallback_hash}
  end

  defp fallback_admitted?(_, _), do: {:ok, false}

  defp code(addr, blk) do
    with {:ok, raw} <- Rpc.request("eth_getCode", [addr, block_ref(blk)], @rpc_opts),
         {:ok, _} <- Abi.bytes(raw) do
      {:ok, downcase(raw)}
    else
      {:error, r} -> {:error, r}
      _ -> {:error, :invalid_chain_response}
    end
  end

  defp call(addr, data, blk),
    do: Rpc.request("eth_call", [%{to: addr, data: data}, block_ref(blk)], @rpc_opts)

  defp block_ref(%{hash: h}), do: %{blockHash: h, requireCanonical: true}

  defp log_identity(log, tx_hash, blk) do
    with true <-
           downcase(log["transactionHash"]) == downcase(tx_hash) and
             downcase(log["blockHash"]) == downcase(blk.hash),
         {:ok, n} <- quantity(log["blockNumber"]),
         true <- n == blk.number,
         do: :ok,
         else: (_ -> {:error, :treasury_evidence_invalid})
  end

  defp quantity("0x0"), do: {:ok, 0}

  defp quantity("0x" <> <<c, _::binary>> = enc) when c in ?1..?9 or c in ?a..?f do
    with {:ok, v} <- Abi.quantity(enc),
         true <- enc == "0x" <> String.downcase(Integer.to_string(v, 16)),
         do: {:ok, v},
         else: (_ -> {:error, :invalid_chain_response})
  end

  defp quantity(_), do: {:error, :invalid_chain_response}

  defp keccak(raw) do
    case Abi.bytes(raw) do
      {:ok, b} -> "0x" <> Base.encode16(ExKeccak.hash_256(b), case: :lower)
      :error -> "invalid"
    end
  end

  defp downcase(v) when is_binary(v), do: String.downcase(v)
  defp downcase(_), do: nil
end
