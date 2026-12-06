defmodule Regents.Autolaunch.TreasurySecurity do
  @moduledoc false
  alias RegentChain.{Abi, Address, Call}
  alias Regents.Account.Actors.{Human, System}
  alias Regents.Autolaunch.Chain.Rpc
  alias Regents.Autolaunch.TreasurySecurityReport
  alias Regents.Repo

  @chain_id 8453
  @rpc_opts [log_scope: "autolaunch treasury"]
  @zero "0x0000000000000000000000000000000000000000"
  @sentinel "0x0000000000000000000000000000000000000001"
  @page_size 100
  @max_module_pages 32
  @evidence_keys [:usdc, :regent, :outbound]
  @version_sel Call.selector("VERSION()")
  @owners_sel Call.selector("getOwners()")
  @threshold_sel Call.selector("getThreshold()")
  @exec_sel Call.selector(
              "execTransaction(address,uint256,bytes,uint8,uint256,uint256,uint256,address,address,bytes)"
            )
  @execution_success "0x442e715f626346e8c54381002da614f62bee8d27386535b2521ec8540898556e"
  @transfer "0xddf252ad1be2c89b69c2b068fc378daa952ba7f163c4a11628f55a4df523b3ef"

  @manifest_path Application.app_dir(
                   :regents,
                   "priv/autolaunch/contracts/treasury-security-evidence.yaml"
                 )
  @external_resource @manifest_path
  @manifest YamlElixir.read_from_file!(@manifest_path)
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
  @reason_by_class %{
    eoa: "single_key_eoa",
    delegated_eoa: "delegated_eoa",
    safe_1_of_1: "safe_1_of_1",
    unknown_contract: "unknown_contract",
    split: "unverified_split",
    unsupported: "unsupported"
  }

  def observe(addr, evidence, actor) do
    with :ok <- authorized_actor(actor),
         {:ok, addr} <- Address.normalize(addr),
         {:ok, ev} <- evidence_input(evidence),
         {:ok, obs} <- chain_observe(addr, ev),
         {:ok, attrs} <- report_attrs(addr, obs),
         do: persist_observation(attrs)
  end

  def associate_report_address(cs),
    do: Ash.Changeset.before_action(cs, &associate_attribute_report/1)

  def revalidate_bound(report, req \\ :verified)

  def revalidate_bound(%TreasurySecurityReport{} = bound, req) do
    with :ok <- bound_allowed(bound, req),
         true <- canonical?(bound.source_block_number, bound.source_block_hash),
         {:ok, fresh} <- observe(bound.address, evidence_hashes(bound), %System{}),
         :ok <- same_security_state(bound, fresh, req) do
      {:ok, fresh}
    else
      false -> {:error, :treasury_source_reorged}
      err -> err
    end
  end

  def revalidate_bound(_, _), do: {:error, :treasury_report_missing}

  def fingerprint(addr, obs) do
    data = [
      @chain_id,
      addr,
      obs.runtime_identity,
      obs.safe_singleton,
      obs.safe_version,
      Enum.sort(obs.owners),
      obs.threshold,
      Enum.sort(obs.modules),
      obs.guard,
      obs.fallback_handler
    ]

    "0x" <> (:crypto.hash(:sha256, Jason.encode!(data)) |> Base.encode16(case: :lower))
  end

  def public_view(nil), do: nil

  def public_view(r) do
    %{
      id: r.id,
      address: r.address,
      chain_id: r.chain_id,
      classification: to_string(r.classification),
      verification_state: to_string(r.verification_state),
      verification_reason: r.verification_reason,
      configuration_fingerprint: r.configuration_fingerprint,
      source_block_number: r.source_block_number,
      source_block_hash: r.source_block_hash,
      observed_at: DateTime.to_iso8601(r.observed_at),
      safe: safe_view(r),
      evidence: %{usdc: r.usdc_evidence, regent: r.regent_evidence, outbound: r.outbound_evidence}
    }
  end

  def safe_check(addr) do
    case chain_observe_latest(addr) do
      {:ok, obs} ->
        {:ok, safe_check_answer(classification(obs), obs)}

      {:error, r}
      when r in [:treasury_safe_evidence_mismatch, :treasury_observation_incomplete] ->
        {:ok, :no_safe}

      err ->
        err
    end
  end

  defp safe_check_answer(c, _) when c in [:eoa, :delegated_eoa], do: :wallet
  defp safe_check_answer(:safe_1_of_1, _), do: :other_safe

  defp safe_check_answer(:supported_safe, %{owners: o, threshold: 2}),
    do: if(owners_reason(o) == :ok, do: :two_of_three_safe, else: :other_safe)

  defp safe_check_answer(:supported_safe, _), do: :other_safe
  defp safe_check_answer(_, _), do: :no_safe

  defp report_attrs(addr, obs) do
    {class, fp, ev} = {classification(obs), fingerprint(addr, obs), obs.evidence || %{}}
    verified? = verified_safe?(class, obs, ev, fp)

    {:ok,
     %{
       address: addr,
       chain_id: @chain_id,
       classification: class,
       safe_version: obs.safe_version,
       safe_singleton: obs.safe_singleton,
       owner_addresses: Enum.sort(obs.owners),
       owner_count: length(obs.owners),
       threshold: obs.threshold,
       modules: Enum.sort(obs.modules),
       guard: obs.guard,
       fallback_handler: obs.fallback_handler,
       configuration_fingerprint: fp,
       source_block_number: obs.block.number,
       source_block_hash: obs.block.hash,
       observed_at: DateTime.utc_now(),
       verification_state: if(verified?, do: :verified, else: :unverified),
       verification_reason: verification_reason(class, obs, ev, fp, verified?),
       usdc_evidence: ev[:usdc],
       regent_evidence: ev[:regent],
       outbound_evidence: ev[:outbound]
     }}
  rescue
    _ -> {:error, :treasury_observation_incomplete}
  end

  defp classification(%{runtime_code: "0x"}), do: :eoa

  defp classification(%{runtime_code: "0xef0100" <> d}) when byte_size(d) == 40,
    do: :delegated_eoa

  defp classification(%{admitted_safe?: true, owners: [_], threshold: 1}), do: :safe_1_of_1
  defp classification(%{admitted_safe?: true}), do: :supported_safe
  defp classification(%{admitted_split?: true}), do: :split
  defp classification(%{runtime_code: "0x" <> _}), do: :unknown_contract
  defp classification(_), do: :unsupported

  defp verified_safe?(:supported_safe, obs, ev, fp) do
    match?([_, _, _], obs.owners) and obs.owners == Enum.uniq(obs.owners) and obs.threshold == 2 and
      obs.modules == [] and obs.guard == @zero and obs.fallback_admitted? and
      Enum.all?(@evidence_keys, &evidence_verified?(ev[&1] || ev[to_string(&1)], fp))
  end

  defp verified_safe?(_, _, _, _), do: false
  defp evidence_verified?(%{verified: true, historical_fingerprint: fp}, fp), do: true
  defp evidence_verified?(%{"verified" => true, "historical_fingerprint" => fp}, fp), do: true
  defp evidence_verified?(_, _), do: false
  defp verification_reason(_, _, _, _, true), do: "verified"

  defp verification_reason(:supported_safe, obs, ev, fp, false) do
    with :ok <- owners_reason(obs.owners),
         :ok <- safe_configuration_reason(obs),
         :ok <- evidence_reason(ev, fp) do
      "outbound_evidence_missing"
    else
      {:reason, reason} -> reason
    end
  end

  defp verification_reason(class, _, _, _, false), do: Map.fetch!(@reason_by_class, class)

  defp owners_reason(owners) do
    cond do
      not match?([_, _, _], owners) -> {:reason, "safe_owner_count"}
      owners != Enum.uniq(owners) -> {:reason, "safe_duplicate_owners"}
      true -> :ok
    end
  end

  defp safe_configuration_reason(obs) do
    cond do
      obs.threshold != 2 -> {:reason, "safe_threshold"}
      obs.modules != [] -> {:reason, "safe_modules_enabled"}
      obs.guard != @zero -> {:reason, "safe_guard_enabled"}
      not obs.fallback_admitted? -> {:reason, "safe_fallback_unadmitted"}
      true -> :ok
    end
  end

  defp evidence_reason(ev, fp) do
    ev = Map.new(ev, fn {k, v} -> {to_string(k), v} end)

    cond do
      not evidence_verified?(ev["usdc"], fp) -> {:reason, "usdc_evidence_missing"}
      not evidence_verified?(ev["regent"], fp) -> {:reason, "regent_evidence_missing"}
      true -> :ok
    end
  end

  defp persist_observation(attrs) do
    Ash.transaction(TreasurySecurityReport, fn ->
      with :ok <- lock_address(attrs.address),
           {:ok, reports} <-
             Regents.Autolaunch.list_treasury_security_reports(attrs.address, actor: nil),
           do: persist_or_return(reports, attrs)
    end)
    |> case do
      {:ok, res} -> res
      err -> err
    end
  end

  defp lock_address(addr) do
    <<key::signed-64, _::binary>> = :crypto.hash(:sha256, addr)
    # Advisory transaction lock serializing concurrent report writes per treasury address.
    case Repo.query("SELECT pg_advisory_xact_lock($1::bigint)", [key]) do
      {:ok, _} -> :ok
      err -> err
    end
  end

  defp persist_or_return(reports, attrs) do
    case Enum.find(reports, &same_observation?(&1, attrs)) do
      nil ->
        TreasurySecurityReport
        |> Ash.Changeset.for_create(:record_observation, attrs,
          domain: Regents.Autolaunch,
          actor: %System{}
        )
        |> Ash.create()

      report ->
        {:ok, report}
    end
  end

  defp same_observation?(r, a) do
    r.source_block_hash == a.source_block_hash and
      r.configuration_fingerprint == a.configuration_fingerprint and
      r.verification_state == a.verification_state and
      r.verification_reason == a.verification_reason and
      evidence_hash(r.usdc_evidence) == evidence_hash(a.usdc_evidence) and
      evidence_hash(r.regent_evidence) == evidence_hash(a.regent_evidence) and
      evidence_hash(r.outbound_evidence) == evidence_hash(a.outbound_evidence)
  end

  defp evidence_input(ev) when is_map(ev) do
    ev = Map.new(@evidence_keys, &{&1, normalize_hash(ev[&1] || ev[to_string(&1)])})
    hs = ev |> Map.values() |> Enum.reject(&is_nil/1) |> Enum.map(&String.downcase/1)

    if Enum.all?(@evidence_keys, &(is_nil(ev[&1]) or Rpc.valid_hash?(ev[&1]))) and
         length(hs) == length(Enum.uniq(hs)),
       do: {:ok, ev},
       else: {:error, :treasury_evidence_hash_invalid}
  end

  defp evidence_input(_), do: {:error, :treasury_evidence_hash_invalid}

  defp associate_attribute_report(cs) do
    {rid, addr} =
      {Ash.Changeset.get_attribute(cs, :treasury_security_report_id),
       Ash.Changeset.get_attribute(cs, :treasury_address)}

    case rid && Regents.Autolaunch.get_treasury_security_report(rid, actor: nil) do
      nil -> cs
      {:ok, %{address: r_addr}} -> associate_report_address(cs, addr, r_addr)
      _ -> provenance_error(cs, "does not identify a treasury security report")
    end
  end

  defp provenance_error(cs, msg),
    do: Ash.Changeset.add_error(cs, field: :treasury_security_report_id, message: msg)

  defp associate_report_address(cs, nil, r_addr),
    do: Ash.Changeset.force_change_attribute(cs, :treasury_address, r_addr)

  defp associate_report_address(cs, addr, r_addr) do
    case Address.normalize(addr) do
      {:ok, ^r_addr} -> Ash.Changeset.force_change_attribute(cs, :treasury_address, r_addr)
      _ -> provenance_error(cs, "must describe the immutable treasury address")
    end
  end

  defp normalize_hash(""), do: nil
  defp normalize_hash(h), do: h
  defp authorized_actor(%Human{}), do: :ok
  defp authorized_actor(%System{}), do: :ok
  defp authorized_actor(_), do: {:error, :authentication_required}
  defp bound_allowed(%{verification_state: :verified}, :verified), do: :ok
  defp bound_allowed(_, :verified), do: {:error, :treasury_not_verified}
  defp bound_allowed(_, :observed), do: :ok
  defp bound_allowed(_, _), do: {:error, :treasury_requirement_invalid}

  defp same_security_state(bound, fresh, req) do
    if (req == :observed or fresh.verification_state == :verified) and
         fresh.classification == bound.classification and
         fresh.configuration_fingerprint == bound.configuration_fingerprint,
       do: :ok,
       else: {:error, :treasury_security_changed}
  end

  defp evidence_hashes(r),
    do: %{
      usdc: evidence_hash(r.usdc_evidence),
      regent: evidence_hash(r.regent_evidence),
      outbound: evidence_hash(r.outbound_evidence)
    }

  defp evidence_hash(%{"transaction_hash" => h}), do: h
  defp evidence_hash(%{transaction_hash: h}), do: h
  defp evidence_hash(_), do: nil
  defp safe_view(%{safe_singleton: nil}), do: nil

  defp safe_view(r),
    do: %{
      version: r.safe_version,
      singleton: r.safe_singleton,
      owners: r.owner_addresses,
      owner_count: r.owner_count,
      threshold: r.threshold,
      modules: r.modules,
      guard: r.guard,
      fallback_handler: r.fallback_handler
    }

  # --- Onchain Safe & Evidence Verification ---

  defp chain_observe(addr, evidence) do
    with {:ok, blk} <- Rpc.safe_block(@rpc_opts),
         {:ok, rt} <- code(addr, blk),
         {:ok, obs} <- classify(addr, rt, blk),
         do: attach_evidence(addr, obs, evidence)
  end

  defp chain_observe_latest(addr) do
    with {:ok, blk} <- Rpc.latest_block(@rpc_opts),
         {:ok, rt} <- code(addr, blk),
         do: classify(addr, rt, blk)
  end

  defp canonical?(num, hash) when is_integer(num) and num >= 0 do
    Rpc.valid_hash?(hash) and
      match?({:ok, true}, Rpc.canonical?(%{number: num, hash: downcase(hash)}, @rpc_opts))
  end

  defp classify(_, "0x" = rt, blk), do: {:ok, base_obs(rt, blk)}

  defp classify(_, "0xef0100" <> d = rt, blk) when byte_size(d) == 40,
    do: {:ok, base_obs(rt, blk)}

  defp classify(addr, rt, blk) do
    if keccak(rt) == @proxy_runtime_hash,
      do:
        with({:ok, cfg} <- safe_config(addr, blk), do: {:ok, Map.merge(base_obs(rt, blk), cfg)}),
      else: {:ok, base_obs(rt, blk)}
  end

  defp base_obs(rt, blk) do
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
    fp = fingerprint(addr, obs)

    with {:ok, u} <- token_evidence(addr, hs.usdc, @usdc, obs.block, fp),
         {:ok, r} <- token_evidence(addr, hs.regent, @regent, obs.block, fp),
         {:ok, o} <- outbound_evidence(addr, hs.outbound, obs.block, fp),
         do: {:ok, %{obs | evidence: %{usdc: u, regent: r, outbound: o}}}
  end

  defp token_evidence(_, nil, _, _, _), do: {:ok, nil}

  defp token_evidence(safe, hash, tok, safe_blk, fp) do
    with {:ok, _, rcpt, rblk} <- canonical_receipt(hash, safe_blk),
         {:ok, hist} <- safe_config(safe, rblk),
         ^fp <- fingerprint(safe, Map.put(hist, :block, rblk)),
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
         ^fp <- fingerprint(safe, Map.put(hist, :block, rblk)),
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

  defp ev_base(hash, rblk, idx, safe, fp),
    do: %{
      verified: true,
      transaction_hash: String.downcase(hash),
      receipt_block_number: rblk.number,
      receipt_block_hash: rblk.hash,
      log_index: idx,
      safe_address: safe,
      historical_fingerprint: fp
    }

  defp canonical_receipt(hash, safe_blk) do
    with true <- Rpc.valid_hash?(hash),
         {:ok, rcpt} <- Rpc.request("eth_getTransactionReceipt", [hash], @rpc_opts),
         {:ok, tx} <- Rpc.request("eth_getTransactionByHash", [hash], @rpc_opts),
         true <-
           is_map(rcpt) and is_map(tx) and downcase(rcpt["transactionHash"]) == downcase(hash) and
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
    with :ok <-
           if(MapSet.member?(seen, start),
             do: {:error, :treasury_module_pagination_cycle},
             else: :ok
           ),
         data = Call.encode("getModulesPaginated(address,uint256)", [start, @page_size]),
         {:ok, raw} <- call(addr, data, blk),
         {:ok, page, next} <- decode_modules_page(raw),
         true <- Enum.all?(page, &(&1 != @zero)),
         combined = acc ++ page,
         true <- length(combined) == length(Enum.uniq(combined)) do
      if next == @sentinel,
        do: {:ok, combined},
        else: modules(addr, blk, next, MapSet.put(seen, start), combined, pages + 1)
    else
      {:error, r} -> {:error, r}
      _ -> {:error, :treasury_module_pagination_incomplete}
    end
  end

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

  defp fallback_admitted?(@compat_fallback, blk),
    do:
      with(
        {:ok, rt} <- code(@compat_fallback, blk),
        do: {:ok, keccak(rt) == @compat_fallback_hash}
      )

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
