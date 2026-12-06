defmodule Regents.Autolaunch.TreasurySecurity do
  @moduledoc false

  alias RegentChain.Address
  alias Regents.Account.Actors.{Human, System}
  alias Regents.Autolaunch.{TreasuryChainClient, TreasurySecurityReport}
  alias Regents.Repo

  @chain_id 8453
  @zero "0x0000000000000000000000000000000000000000"
  @evidence_keys [:usdc, :regent, :outbound]
  @reason_by_class %{
    eoa: "single_key_eoa",
    delegated_eoa: "delegated_eoa",
    safe_1_of_1: "safe_1_of_1",
    unknown_contract: "unknown_contract",
    split: "unverified_split",
    unsupported: "unsupported"
  }

  def observe(address, evidence, actor) do
    with :ok <- authorized_actor(actor),
         {:ok, address} <- Address.normalize(address),
         {:ok, evidence} <- evidence_input(evidence),
         {:ok, observation} <- TreasuryChainClient.observe(address, evidence),
         {:ok, attrs} <- report_attrs(address, observation),
         do: persist_observation(attrs)
  end

  def associate_report_address(changeset),
    do: Ash.Changeset.before_action(changeset, &associate_attribute_report/1)

  def associate_token_report(changeset) do
    Ash.Changeset.before_action(changeset, fn cs ->
      with {:ok, auction} <- auction(Ash.Changeset.get_attribute(cs, :auction_id)),
           {:ok, binding} <- auction_binding(auction),
           :ok <- subject_agrees(Ash.Changeset.get_attribute(cs, :subject_id), binding) do
        bind_auction_report(cs, binding)
      else
        {:error, msg} -> provenance_error(cs, msg)
      end
    end)
  end

  def associate_launch_job_report(changeset) do
    Ash.Changeset.before_action(changeset, fn cs ->
      case Ash.Changeset.get_attribute(cs, :auction_id) do
        nil -> associate_attribute_report(cs)
        id -> bind_launch_job_auction_report(cs, id)
      end
    end)
  end

  def revalidate_bound(report, requirement \\ :verified)

  def revalidate_bound(%TreasurySecurityReport{} = bound, requirement) do
    with :ok <- bound_allowed(bound, requirement),
         true <-
           TreasuryChainClient.canonical?(bound.source_block_number, bound.source_block_hash),
         {:ok, fresh} <- observe(bound.address, evidence_hashes(bound), %System{}),
         :ok <- same_security_state(bound, fresh, requirement) do
      {:ok, fresh}
    else
      false -> {:error, :treasury_source_reorged}
      {:error, reason} -> {:error, reason}
    end
  end

  def revalidate_bound(_, _), do: {:error, :treasury_report_missing}

  def fingerprint(address, obs) do
    canonical = [
      @chain_id,
      address,
      obs.runtime_identity,
      obs.safe_singleton,
      obs.safe_version,
      Enum.sort(obs.owners),
      obs.threshold,
      Enum.sort(obs.modules),
      obs.guard,
      obs.fallback_handler
    ]

    "0x" <> (:crypto.hash(:sha256, Jason.encode!(canonical)) |> Base.encode16(case: :lower))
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

  def safe_check(address) do
    case TreasuryChainClient.observe_latest(address) do
      {:ok, obs} ->
        {:ok, safe_check_answer(classification(obs), obs)}

      {:error, r}
      when r in [:treasury_safe_evidence_mismatch, :treasury_observation_incomplete] ->
        {:ok, :no_safe}

      {:error, r} ->
        {:error, r}
    end
  end

  defp safe_check_answer(c, _) when c in [:eoa, :delegated_eoa], do: :wallet
  defp safe_check_answer(:safe_1_of_1, _), do: :other_safe

  defp safe_check_answer(:supported_safe, %{owners: owners, threshold: 2}),
    do: if(owners_reason(owners) == :ok, do: :two_of_three_safe, else: :other_safe)

  defp safe_check_answer(:supported_safe, _), do: :other_safe
  defp safe_check_answer(_, _), do: :no_safe

  defp report_attrs(address, obs) do
    class = classification(obs)
    fp = fingerprint(address, obs)
    ev = obs.evidence || %{}
    verified? = verified_safe?(class, obs, ev, fp)

    {:ok,
     %{
       address: address,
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
             Regents.Autolaunch.list_treasury_security_reports(attrs.address, actor: nil) do
        persist_or_return(reports, attrs)
      end
    end)
    |> case do
      {:ok, result} -> result
      {:error, reason} -> {:error, reason}
    end
  end

  defp lock_address(address) do
    <<key::signed-64, _::binary>> = :crypto.hash(:sha256, address)
    # Advisory transaction lock serializing concurrent report writes per treasury address.
    case Repo.query("SELECT pg_advisory_xact_lock($1::bigint)", [key]) do
      {:ok, _} -> :ok
      {:error, reason} -> {:error, reason}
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
    hashes = ev |> Map.values() |> Enum.reject(&is_nil/1) |> Enum.map(&String.downcase/1)

    if Enum.all?(
         @evidence_keys,
         &(is_nil(ev[&1]) or Regents.Autolaunch.Chain.Rpc.valid_hash?(ev[&1]))
       ) and
         length(hashes) == length(Enum.uniq(hashes)),
       do: {:ok, ev},
       else: {:error, :treasury_evidence_hash_invalid}
  end

  defp evidence_input(_), do: {:error, :treasury_evidence_hash_invalid}

  defp associate_attribute_report(cs) do
    report_id = Ash.Changeset.get_attribute(cs, :treasury_security_report_id)
    addr = Ash.Changeset.get_attribute(cs, :treasury_address)

    case report_id && Regents.Autolaunch.get_treasury_security_report(report_id, actor: nil) do
      nil -> cs
      {:ok, %{address: r_addr}} -> associate_report_address(cs, addr, r_addr)
      _ -> provenance_error(cs, "does not identify a treasury security report")
    end
  end

  defp auction(id) do
    case Regents.Autolaunch.get_public_auction(id, actor: nil) do
      {:ok, %{} = a} -> {:ok, a}
      _ -> {:error, "requires an existing auction"}
    end
  end

  defp auction_binding(%{
         treasury_security_report_id: nil,
         treasury_address: nil,
         treasury_security_report: nil
       }),
       do: {:ok, %{report_id: nil, address: nil}}

  defp auction_binding(%{
         treasury_security_report_id: id,
         treasury_address: a,
         treasury_security_report: %{id: id, address: a}
       }),
       do: {:ok, %{report_id: id, address: a}}

  defp auction_binding(_), do: {:error, "auction custody provenance is inconsistent"}

  defp bind_launch_job_auction_report(cs, id) do
    with {:ok, a} <- auction(id),
         {:ok, b} <- auction_binding(a) do
      bind_auction_report(cs, b)
    else
      {:error, msg} -> provenance_error(cs, msg)
    end
  end

  defp subject_agrees(nil, _), do: :ok

  defp subject_agrees(subject_id, binding) do
    case Regents.Autolaunch.get_public_subject(subject_id, actor: nil) do
      {:ok, %{treasury_security_report_id: nil, treasury_address: s_addr}} ->
        if match?(
             {{:ok, a}, {:ok, a}},
             {Address.normalize(s_addr), Address.normalize(binding.address)}
           ),
           do: :ok,
           else: {:error, "subject custody provenance must match its auction"}

      {:ok,
       %{
         treasury_security_report_id: id,
         treasury_address: a,
         treasury_security_report: %{id: id, address: a}
       }} ->
        if binding == %{report_id: id, address: a},
          do: :ok,
          else: {:error, "subject custody provenance must match its auction"}

      {:ok, _} ->
        {:error, "subject custody provenance must match its auction"}

      _ ->
        {:error, "requires an existing subject"}
    end
  end

  defp bind_auction_report(cs, binding) do
    supplied = Ash.Changeset.get_attribute(cs, :treasury_security_report_id)

    if is_nil(supplied) or supplied == binding.report_id do
      cs
      |> Ash.Changeset.force_change_attribute(:treasury_security_report_id, binding.report_id)
      |> Ash.Changeset.force_change_attribute(:treasury_address, binding.address)
    else
      provenance_error(cs, "must match the referenced auction")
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

  defp safe_view(r) do
    %{
      version: r.safe_version,
      singleton: r.safe_singleton,
      owners: r.owner_addresses,
      owner_count: r.owner_count,
      threshold: r.threshold,
      modules: r.modules,
      guard: r.guard,
      fallback_handler: r.fallback_handler
    }
  end
end
