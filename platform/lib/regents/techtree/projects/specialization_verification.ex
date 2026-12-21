defmodule Regents.Techtree.Projects.SpecializationVerification do
  @moduledoc """
  Deterministic verifier and DAG provenance contract for
  `techtree.specialization-verification.v1` receipts carried by Techtree Uplift
  packages (`rerun/specialization_verification.json` or `rerun/test.json`) and
  Model Climb proofs (`SpecializationVerification` object kind).

  Enforces the four safeguards adapted from Google Research's Model Specializer:

  1. **Independent Receipt-Grounded Auditor with Hard Veto:** Every claimed gain
     binds to isolated sandbox execution receipt digests verified against package
     bytes when carried; ungrounded claims or unaddressed data hazards require
     `verdict: "hard_veto"` with explicit flaw codes and block promotion and
     autonomous release.
  2. **Automated Data-Hygiene & Split-Integrity Attestations:** Verifies
     entity/group-level split overlap counts, deduplication bounds, class-imbalance
     metric overrides (blocking raw `accuracy` on imbalanced tasks), and
     context-length outlier handling.
  3. **Strategy Provenance & Untuned-Baseline Retention:** Records canonical DAG
     strategy class (`baseline`, `apo_skill`, `sft_weights`, `rl_weights`), parent
     and baseline node digests, candidate comparisons on the same split, and
     explicit `baseline_retained` semantics when tuning does not beat the
     untuned baseline.
  4. **Zero-Tolerance Single-Flaw Evaluation Gate:** Deterministic code checks,
     optional calibrated autorater checks, and optional multi-persona adversarial
     stress tests where any single methodological flaw (`flaw_count > 0`)
     invalidates the run and triggers an Auditor hard veto.
  """

  alias Regents.Techtree.Canonical
  alias Regents.Techtree.Catalog.Digest
  alias Regents.Techtree.Projects.Manifest

  @schema_version "techtree.specialization-verification.v1"
  @auditor_schema_version "techtree.auditor-receipt.v1"
  @hygiene_schema_version "techtree.data-hygiene.v1"
  @strategy_schema_version "techtree.strategy-provenance.v1"
  @flaw_gate_schema_version "techtree.flaw-gate.v1"
  @file_path "rerun/specialization_verification.json"
  @max_bytes 262_144
  @max_rerun_test_bytes 524_288

  @strategy_classes ~w(baseline apo_skill sft_weights rl_weights)
  @strategy_methods ~w(
    untuned_baseline
    apo_skill_opt
    skill_rewrite
    gepa_pareto
    skillopt
    sft_lora
    dpo_lora
    rl_dr_grpo
    ipo_grpo
    codebase_rl
    custom
  )
  @receipt_kinds ~w(baseline_eval candidate_eval eda_hygiene adversarial_stress oracle_nop)
  @hygiene_statuses ~w(pass flagged fail)
  @selected_metrics ~w(accuracy macro_f1 balanced_accuracy pr_auc pass_rate brier crps mcc custom)
  @outlier_actions ~w(none flagged truncated_blocked excluded_audited)
  @promotion_verdicts ~w(improved pass_bar_met completed)
  @flaw_code_pattern ~r/\A[a-z][a-z0-9_]{1,63}\z/
  @sha256_hex ~r/\A[0-9a-f]{64}\z/

  @canonical_flaw_codes ~w(
    ungrounded_metric_claim
    missing_sandbox_receipt
    sandbox_digest_mismatch
    self_eval_bias
    group_split_leakage
    exact_split_leakage
    near_duplicate_leakage
    ignored_class_imbalance
    unhandled_context_outlier
    invalid_metric_shortcut
    oracle_failed
    nop_passed
    autorater_uncalibrated
    adversarial_stress_flaw
    tuning_below_baseline_not_retained
    internal_cost_key_leak
  )

  @forbidden_cost_keys ~w(
    cost_cents
    cap_cents
    reserved_cents
    accounted_cents
    max_cents_per_hour
    compute_units
    compute_units_used
    cu_spent
    handling_minutes
    balance_before_cu
    balance_after_cu
    usage_rate
    usage_rate_per_hr
    max_cu
    colab
  )

  @top_keys ~w(schema_version node_provenance auditor data_hygiene strategy_provenance flaw_gate)
  @node_keys ~w(node_id task_fingerprint parent_node_digest baseline_node_digest evaluated_split_sha256)
  @auditor_keys ~w(
    schema_version independent auditor_id auditor_model distinct_from_proposer
    verdict checked_at sandbox_receipt_digests claimed_metrics_grounded
    data_hazards_addressed flaw_codes veto_reason
  )
  @hygiene_keys ~w(
    schema_version status split_sha256 group_split_integrity deduplication
    class_imbalance context_length_outliers hazards_detected
  )
  @group_split_keys ~w(checked group_key group_overlap_count exact_overlap_count near_duplicate_overlap_count)
  @dedup_keys ~w(checked raw_rows deduped_rows exact_duplicates_removed near_duplicates_removed)
  @imbalance_keys ~w(checked imbalanced minority_class_share selected_metric metric_overridden metric_justification)
  @outlier_keys ~w(checked max_tokens_observed outlier_threshold_tokens outlier_count action_taken)
  @strategy_keys ~w(
    schema_version strategy_class selected_strategy strategy_method
    baseline_retained retention_reason routing_rationale candidates_evaluated
  )
  @candidate_keys ~w(strategy_class strategy_method primary_metric_value selected receipt_sha256)
  @flaw_gate_keys ~w(
    schema_version policy status flaw_count flaw_codes
    deterministic_checks calibrated_autorater adversarial_stress_test
  )
  @autorater_keys ~w(enabled status judge_family calibration_agreement flip_rate)
  @stress_keys ~w(enabled status personas_tested trial_count flaw_count)

  @doc "Schema version for specialization verification receipts."
  @spec schema_version() :: String.t()
  def schema_version, do: @schema_version

  @doc "Canonical package path inside uplift-package/1 and uplift-package/2 archives."
  @spec file_path() :: String.t()
  def file_path, do: @file_path

  @doc "Canonical DAG strategy classes."
  @spec strategy_classes() :: [String.t()]
  def strategy_classes, do: @strategy_classes

  @doc "Canonical strategy method identifiers."
  @spec strategy_methods() :: [String.t()]
  def strategy_methods, do: @strategy_methods

  @doc "Registered canonical flaw codes for Auditor vetoes and flaw gates."
  @spec canonical_flaw_codes() :: [String.t()]
  def canonical_flaw_codes, do: @canonical_flaw_codes

  @doc """
  Extracts and verifies optional specialization verification metadata from
  package files (`rerun/specialization_verification.json`) and/or `rerun/test.json`.

  Returns `{:ok, nil}` when neither source carries specialization verification,
  preserving full compatibility with previously delivered packages.
  """
  @spec extract_and_verify(map(), map() | nil, String.t() | nil) ::
          {:ok, map() | nil} | {:error, String.t()}
  def extract_and_verify(files, rerun_test, verdict) when is_map(files) do
    with {:ok, resolved_rerun} <- resolve_rerun_test(rerun_test, files),
         {:ok, embedded} <- embedded_verification(resolved_rerun),
         expected_sha = embedded_sha(resolved_rerun),
         {:ok, from_file, file_bytes} <- decode_file(files[@file_path]),
         :ok <- check_sha_binding(expected_sha, file_bytes),
         {:ok, chosen} <- reconcile_sources(from_file, embedded) do
      verify_optional(chosen, verdict, files)
    end
  end

  defp verify_optional(nil, _verdict, _files), do: {:ok, nil}

  defp verify_optional(doc, verdict, files) do
    with :ok <- verify(doc, verdict, files: files), do: {:ok, doc}
  end

  @doc """
  Strictly verifies a decoded `techtree.specialization-verification.v1` map
  against an optional package verdict and file map.
  """
  @spec verify(term(), String.t() | nil, keyword()) :: :ok | {:error, String.t()}
  def verify(doc, verdict \\ nil, opts \\ [])

  def verify(%{} = doc, verdict, opts) do
    files = Keyword.get(opts, :files, %{})

    with :ok <- check_no_cost_keys(doc),
         :ok <- check_top_shape(doc),
         :ok <- check_node_provenance(doc["node_provenance"]),
         :ok <- check_data_hygiene(doc["data_hygiene"], doc["node_provenance"]),
         :ok <- check_flaw_gate(doc["flaw_gate"]),
         :ok <- check_auditor(doc["auditor"], doc["data_hygiene"], doc["flaw_gate"], files),
         :ok <-
           check_strategy_provenance(
             doc["strategy_provenance"],
             verdict,
             get_in(doc, ["data_hygiene", "class_imbalance", "selected_metric"])
           ) do
      check_verdict_coupling(doc, verdict)
    end
  end

  def verify(_other, _verdict, _opts),
    do: {:error, "Specialization verification must be a JSON object."}

  @doc "Returns true when the verified receipt carries an Auditor hard veto or rejected flaw gate."
  @spec hard_vetoed?(map() | nil) :: boolean()
  def hard_vetoed?(%{"auditor" => %{"verdict" => "hard_veto"}}), do: true
  def hard_vetoed?(%{"flaw_gate" => %{"status" => "rejected"}}), do: true
  def hard_vetoed?(_other), do: false

  @doc "Returns true when the verified receipt explicitly retained the untuned baseline."
  @spec baseline_retained?(map() | nil) :: boolean()
  def baseline_retained?(%{
        "strategy_provenance" => %{
          "baseline_retained" => true,
          "selected_strategy" => "baseline"
        }
      }),
      do: true

  def baseline_retained?(_other), do: false

  @doc """
  Compact customer-safe summary stored in `order.live_progress` and API payloads.
  Strips any internal cost keys before returning.
  """
  @spec public_summary(map() | nil) :: map() | nil
  def public_summary(nil), do: nil

  def public_summary(%{
        "schema_version" => @schema_version,
        "node_provenance" => node,
        "auditor" => auditor,
        "data_hygiene" => hygiene,
        "strategy_provenance" => strategy,
        "flaw_gate" => gate
      }) do
    %{
      "schema_version" => @schema_version,
      "node_id" => node["node_id"],
      "task_fingerprint" => node["task_fingerprint"],
      "evaluated_split_sha256" => node["evaluated_split_sha256"],
      "auditor_verdict" => auditor["verdict"],
      "auditor_independent" => auditor["independent"],
      "sandbox_receipt_count" => length(auditor["sandbox_receipt_digests"] || []),
      "veto_reason" => auditor["veto_reason"],
      "flaw_gate_status" => gate["status"],
      "flaw_count" => gate["flaw_count"],
      "flaw_codes" => Enum.uniq((auditor["flaw_codes"] || []) ++ (gate["flaw_codes"] || [])),
      "data_hygiene_status" => hygiene["status"],
      "selected_metric" => get_in(hygiene, ["class_imbalance", "selected_metric"]),
      "metric_overridden" => get_in(hygiene, ["class_imbalance", "metric_overridden"]) == true,
      "group_overlap_count" => get_in(hygiene, ["group_split_integrity", "group_overlap_count"]),
      "strategy_class" => strategy["strategy_class"],
      "selected_strategy" => strategy["selected_strategy"],
      "strategy_method" => strategy["strategy_method"],
      "baseline_retained" => strategy["baseline_retained"] == true,
      "retention_reason" => strategy["retention_reason"],
      "routing_rationale" => strategy["routing_rationale"]
    }
  end

  def public_summary(_other), do: nil

  @doc "Checks whether any nested key leaks internal compute-unit or cost accounting fields."
  @spec contains_cost_key?(term()) :: boolean()
  def contains_cost_key?(value) when is_map(value) do
    Enum.any?(value, fn {key, nested} ->
      k = key |> to_string() |> String.downcase()

      k in @forbidden_cost_keys or
        String.ends_with?(k, "_cents") or
        String.starts_with?(k, "cogs_") or
        String.contains?(k, "cost") or
        String.starts_with?(k, "compute_unit") or
        String.ends_with?(k, "_cu") or
        contains_cost_key?(nested)
    end)
  end

  def contains_cost_key?(value) when is_list(value),
    do: Enum.any?(value, &contains_cost_key?/1)

  def contains_cost_key?(_other), do: false

  # ---------------------------------------------------------------------------
  # Source extraction & digest binding
  # ---------------------------------------------------------------------------

  defp resolve_rerun_test(%{} = rerun_test, _files), do: {:ok, rerun_test}

  defp resolve_rerun_test(nil, files) do
    case Map.get(files, "rerun/test.json") do
      nil ->
        {:ok, nil}

      bytes when is_binary(bytes) and byte_size(bytes) > @max_rerun_test_bytes ->
        {:error, "rerun/test.json is over 512 KB."}

      bytes when is_binary(bytes) ->
        case Manifest.decode_unique(bytes, "rerun/test.json") do
          {:ok, %{} = map} -> {:ok, map}
          {:ok, _other} -> {:error, "rerun/test.json must be a JSON object."}
          {:error, reason} -> {:error, reason}
        end

      _other ->
        {:ok, nil}
    end
  end

  defp resolve_rerun_test(_other, _files), do: {:ok, nil}

  defp embedded_verification(%{"specialization_verification" => nil}), do: {:ok, nil}
  defp embedded_verification(%{"specialization_verification" => %{} = map}), do: {:ok, map}

  defp embedded_verification(%{"specialization_verification" => _other}),
    do: {:error, "rerun/test.json specialization_verification must be a JSON object."}

  defp embedded_verification(_other), do: {:ok, nil}

  defp embedded_sha(%{"specialization_verification_sha256" => sha}) when is_binary(sha), do: sha
  defp embedded_sha(_other), do: nil

  defp decode_file(nil), do: {:ok, nil, nil}

  defp decode_file(bytes) when is_binary(bytes) and byte_size(bytes) > @max_bytes,
    do: {:error, "#{@file_path} is over 256 KB."}

  defp decode_file(bytes) when is_binary(bytes) do
    case Manifest.decode_unique(bytes, @file_path) do
      {:ok, %{} = map} -> {:ok, map, bytes}
      {:ok, _other} -> {:error, "#{@file_path} must be a JSON object."}
      {:error, reason} -> {:error, reason}
    end
  end

  defp check_sha_binding(nil, _bytes), do: :ok

  defp check_sha_binding(_sha, nil),
    do:
      {:error, "rerun/test.json names specialization_verification_sha256 without #{@file_path}."}

  defp check_sha_binding(expected, bytes) do
    if digest_matches?(bytes, expected),
      do: :ok,
      else: {:error, "#{@file_path} does not match specialization_verification_sha256."}
  end

  defp reconcile_sources(nil, nil), do: {:ok, nil}
  defp reconcile_sources(file_doc, nil), do: {:ok, file_doc}
  defp reconcile_sources(nil, embedded), do: {:ok, embedded}

  defp reconcile_sources(file_doc, embedded) do
    with {:ok, a} <- Canonical.encode(file_doc),
         {:ok, b} <- Canonical.encode(embedded) do
      if a == b do
        {:ok, file_doc}
      else
        {:error, "#{@file_path} disagrees with rerun/test.json specialization_verification."}
      end
    else
      _ -> {:error, "Specialization verification contains non-canonical JSON values."}
    end
  end

  # ---------------------------------------------------------------------------
  # Section verifiers
  # ---------------------------------------------------------------------------

  defp check_no_cost_keys(doc) do
    if contains_cost_key?(doc),
      do: {:error, "Specialization verification must not contain internal cost or CU fields."},
      else: :ok
  end

  defp check_top_shape(doc) do
    cond do
      not exact_keys?(doc, @top_keys) ->
        {:error,
         "Specialization verification must contain exactly schema_version, node_provenance, auditor, data_hygiene, strategy_provenance, and flaw_gate."}

      doc["schema_version"] != @schema_version ->
        {:error, "Specialization verification schema_version must be #{@schema_version}."}

      true ->
        :ok
    end
  end

  defp check_node_provenance(%{} = node) do
    cond do
      not exact_keys?(node, @node_keys) ->
        {:error, "node_provenance has missing or unexpected keys."}

      not non_empty_string?(node["node_id"], 160) ->
        {:error, "node_provenance.node_id must be a non-empty string."}

      not Digest.valid?(node["task_fingerprint"]) ->
        {:error, "node_provenance.task_fingerprint must be a sha256:<64-hex> digest."}

      not optional_digest?(node["parent_node_digest"]) ->
        {:error, "node_provenance.parent_node_digest must be null or a sha256 digest."}

      not optional_digest?(node["baseline_node_digest"]) ->
        {:error, "node_provenance.baseline_node_digest must be null or a sha256 digest."}

      not Digest.valid?(node["evaluated_split_sha256"]) ->
        {:error, "node_provenance.evaluated_split_sha256 must be a sha256:<64-hex> digest."}

      true ->
        :ok
    end
  end

  defp check_node_provenance(_), do: {:error, "node_provenance must be an object."}

  defp check_data_hygiene(%{} = hygiene, %{"evaluated_split_sha256" => expected_split}) do
    with :ok <- check_hygiene_header(hygiene, expected_split),
         :ok <- check_group_split_integrity(hygiene["group_split_integrity"]),
         :ok <- check_deduplication(hygiene["deduplication"]),
         :ok <- check_class_imbalance(hygiene["class_imbalance"]),
         :ok <- check_context_outliers(hygiene["context_length_outliers"]),
         :ok <- check_hazards_list(hygiene["hazards_detected"]) do
      check_hygiene_consistency(hygiene)
    end
  end

  defp check_data_hygiene(_, _), do: {:error, "data_hygiene must be an object."}

  defp check_hygiene_header(hygiene, expected_split) do
    cond do
      not exact_keys?(hygiene, @hygiene_keys) ->
        {:error, "data_hygiene has missing or unexpected keys."}

      hygiene["schema_version"] != @hygiene_schema_version ->
        {:error, "data_hygiene.schema_version must be #{@hygiene_schema_version}."}

      hygiene["status"] not in @hygiene_statuses ->
        {:error, "data_hygiene.status must be pass, flagged, or fail."}

      not Digest.valid?(hygiene["split_sha256"]) ->
        {:error, "data_hygiene.split_sha256 must be a sha256 digest."}

      hygiene["split_sha256"] != expected_split ->
        {:error, "data_hygiene.split_sha256 must match node_provenance.evaluated_split_sha256."}

      true ->
        :ok
    end
  end

  defp check_group_split_integrity(%{} = group) do
    cond do
      not exact_keys?(group, @group_split_keys) ->
        {:error, "data_hygiene.group_split_integrity has missing or unexpected keys."}

      not is_boolean(group["checked"]) ->
        {:error, "group_split_integrity.checked must be boolean."}

      not optional_non_empty_string?(group["group_key"], 120) ->
        {:error, "group_split_integrity.group_key must be null or a non-empty string."}

      not non_neg_ints?([
        group["group_overlap_count"],
        group["exact_overlap_count"],
        group["near_duplicate_overlap_count"]
      ]) ->
        {:error, "group_split_integrity overlap counts must be non-negative integers."}

      true ->
        :ok
    end
  end

  defp check_group_split_integrity(_),
    do: {:error, "data_hygiene.group_split_integrity must be an object."}

  defp check_deduplication(%{} = dedup) do
    cond do
      not exact_keys?(dedup, @dedup_keys) ->
        {:error, "data_hygiene.deduplication has missing or unexpected keys."}

      not is_boolean(dedup["checked"]) ->
        {:error, "deduplication.checked must be boolean."}

      not non_neg_ints?([
        dedup["raw_rows"],
        dedup["deduped_rows"],
        dedup["exact_duplicates_removed"],
        dedup["near_duplicates_removed"]
      ]) ->
        {:error, "deduplication counts must be non-negative integers."}

      dedup["deduped_rows"] > dedup["raw_rows"] ->
        {:error, "deduplication.deduped_rows cannot exceed raw_rows."}

      true ->
        :ok
    end
  end

  defp check_deduplication(_), do: {:error, "data_hygiene.deduplication must be an object."}

  defp check_class_imbalance(%{} = imb) do
    cond do
      not exact_keys?(imb, @imbalance_keys) ->
        {:error, "data_hygiene.class_imbalance has missing or unexpected keys."}

      not all_booleans?([imb["checked"], imb["imbalanced"], imb["metric_overridden"]]) ->
        {:error, "class_imbalance boolean flags are invalid."}

      not optional_unit_float?(imb["minority_class_share"]) ->
        {:error, "class_imbalance.minority_class_share must be null or in [0, 1]."}

      imb["selected_metric"] not in @selected_metrics ->
        {:error, "class_imbalance.selected_metric is not a recognized metric."}

      not non_empty_string?(imb["metric_justification"], 1000) ->
        {:error, "class_imbalance.metric_justification must be a non-empty string."}

      true ->
        :ok
    end
  end

  defp check_class_imbalance(_), do: {:error, "data_hygiene.class_imbalance must be an object."}

  defp check_context_outliers(%{} = ctx) do
    cond do
      not exact_keys?(ctx, @outlier_keys) ->
        {:error, "data_hygiene.context_length_outliers has missing or unexpected keys."}

      not is_boolean(ctx["checked"]) ->
        {:error, "context_length_outliers.checked must be boolean."}

      not (non_neg_int?(ctx["max_tokens_observed"]) and
             pos_int?(ctx["outlier_threshold_tokens"]) and
               non_neg_int?(ctx["outlier_count"])) ->
        {:error, "context_length_outliers counts must be valid integers."}

      ctx["action_taken"] not in @outlier_actions ->
        {:error, "context_length_outliers.action_taken is invalid."}

      true ->
        :ok
    end
  end

  defp check_context_outliers(_),
    do: {:error, "data_hygiene.context_length_outliers must be an object."}

  defp check_hazards_list(list) when is_list(list) do
    if within_limit?(list, 128) and Enum.all?(list, &non_empty_string?(&1, 240)),
      do: :ok,
      else: {:error, "data_hygiene.hazards_detected must be at most 128 non-empty strings."}
  end

  defp check_hazards_list(_),
    do: {:error, "data_hygiene.hazards_detected must be a list of at most 128 strings."}

  defp check_hygiene_consistency(hygiene) do
    cond do
      hygiene_blocking_hazard?(hygiene) and hygiene["status"] == "pass" ->
        {:error,
         "data_hygiene.status cannot be pass when split leakage, unaddressed class imbalance, or unhandled context outliers exist."}

      not hygiene_all_checked?(hygiene) and hygiene["status"] == "pass" ->
        {:error,
         "data_hygiene.status cannot be pass unless group_split_integrity, deduplication, class_imbalance, and context_length_outliers were all checked."}

      true ->
        :ok
    end
  end

  defp hygiene_all_checked?(%{
         "group_split_integrity" => %{"checked" => true},
         "deduplication" => %{"checked" => true},
         "class_imbalance" => %{"checked" => true},
         "context_length_outliers" => %{"checked" => true}
       }),
       do: true

  defp hygiene_all_checked?(_), do: false

  defp hygiene_blocking_hazard?(%{
         "group_split_integrity" => group,
         "class_imbalance" => imb,
         "context_length_outliers" => ctx
       }) do
    group["group_overlap_count"] > 0 or
      group["exact_overlap_count"] > 0 or
      group["near_duplicate_overlap_count"] > 0 or
      (imb["imbalanced"] == true and imb["selected_metric"] == "accuracy") or
      (ctx["outlier_count"] > 0 and ctx["action_taken"] == "none")
  end

  defp check_flaw_gate(%{} = gate) do
    with :ok <- check_flaw_gate_header(gate),
         :ok <- check_deterministic_checks(gate["deterministic_checks"]),
         :ok <- check_autorater(gate["calibrated_autorater"]),
         :ok <- check_stress_test(gate["adversarial_stress_test"]) do
      check_flaw_gate_consistency(gate)
    end
  end

  defp check_flaw_gate(_), do: {:error, "flaw_gate must be an object."}

  defp check_flaw_gate_header(gate) do
    cond do
      not exact_keys?(gate, @flaw_gate_keys) ->
        {:error, "flaw_gate has missing or unexpected keys."}

      gate["schema_version"] != @flaw_gate_schema_version ->
        {:error, "flaw_gate.schema_version must be #{@flaw_gate_schema_version}."}

      gate["policy"] != "zero_tolerance_single_flaw" ->
        {:error, "flaw_gate.policy must be zero_tolerance_single_flaw."}

      gate["status"] not in ["pass", "rejected"] ->
        {:error, "flaw_gate.status must be pass or rejected."}

      not non_neg_int?(gate["flaw_count"]) ->
        {:error, "flaw_gate.flaw_count must be a non-negative integer."}

      not valid_flaw_codes?(gate["flaw_codes"]) ->
        {:error, "flaw_gate.flaw_codes must be a unique list of lowercase snake_case codes."}

      gate["flaw_count"] != length(gate["flaw_codes"]) ->
        {:error, "flaw_gate.flaw_count must equal length(flaw_gate.flaw_codes)."}

      true ->
        :ok
    end
  end

  defp check_deterministic_checks([_ | _] = checks) do
    if within_limit?(checks, 128) and Enum.all?(checks, &valid_deterministic_check?/1),
      do: :ok,
      else: {:error, "flaw_gate.deterministic_checks entries must carry {id, status, detail}."}
  end

  defp check_deterministic_checks(_),
    do: {:error, "flaw_gate.deterministic_checks must be a non-empty list."}

  defp valid_deterministic_check?(%{"id" => id, "status" => status, "detail" => detail} = item) do
    map_size(item) == 3 and
      non_empty_string?(id, 120) and
      status in ["pass", "fail"] and
      non_empty_string?(detail, 1000)
  end

  defp valid_deterministic_check?(_), do: false

  defp check_autorater(%{} = auto) do
    with :ok <- check_enabled_status(auto, @autorater_keys, "calibrated_autorater") do
      check_autorater_metrics(auto)
    end
  end

  defp check_autorater(_), do: {:error, "flaw_gate.calibrated_autorater must be an object."}

  defp check_autorater_metrics(auto) do
    cond do
      not optional_non_empty_string?(auto["judge_family"], 160) ->
        {:error, "calibrated_autorater.judge_family must be null or a non-empty string."}

      not optional_unit_float?(auto["calibration_agreement"]) or
          not optional_unit_float?(auto["flip_rate"]) ->
        {:error, "calibrated_autorater rates must be null or in [0, 1]."}

      true ->
        :ok
    end
  end

  defp check_stress_test(%{} = stress) do
    with :ok <- check_enabled_status(stress, @stress_keys, "adversarial_stress_test") do
      check_stress_fields(stress)
    end
  end

  defp check_stress_test(_), do: {:error, "flaw_gate.adversarial_stress_test must be an object."}

  defp check_stress_fields(stress) do
    cond do
      not valid_personas?(stress["personas_tested"]) ->
        {:error, "adversarial_stress_test.personas_tested must be a list of strings."}

      not non_neg_ints?([stress["trial_count"], stress["flaw_count"]]) ->
        {:error, "adversarial_stress_test counts must be non-negative integers."}

      stress["enabled"] and stress["flaw_count"] > 0 and stress["status"] == "pass" ->
        {:error, "adversarial_stress_test cannot pass when flaw_count > 0."}

      true ->
        :ok
    end
  end

  defp check_enabled_status(map, keys, label) do
    cond do
      not exact_keys?(map, keys) ->
        {:error, "flaw_gate.#{label} has missing or unexpected keys."}

      not is_boolean(map["enabled"]) ->
        {:error, "#{label}.enabled must be boolean."}

      map["status"] not in ["not_applicable", "pass", "fail"] ->
        {:error, "#{label}.status must be not_applicable, pass, or fail."}

      not enabled_status_consistent?(map["enabled"], map["status"]) ->
        {:error, "#{label}.status does not match enabled flag."}

      true ->
        :ok
    end
  end

  defp enabled_status_consistent?(false, "not_applicable"), do: true
  defp enabled_status_consistent?(true, status) when status in ["pass", "fail"], do: true
  defp enabled_status_consistent?(_, _), do: false

  defp valid_personas?(list) when is_list(list),
    do: within_limit?(list, 64) and Enum.all?(list, &non_empty_string?(&1, 120))

  defp valid_personas?(_), do: false

  defp check_flaw_gate_consistency(gate) do
    failed? = any_gate_check_failed?(gate)
    count = gate["flaw_count"]
    status = gate["status"]

    cond do
      failed? and (status != "rejected" or count == 0) ->
        {:error,
         "Zero-tolerance flaw gate must be rejected with flaw_count >= 1 when any check fails."}

      count > 0 and status != "rejected" ->
        {:error, "Zero-tolerance flaw gate must be rejected whenever flaw_count > 0."}

      count == 0 and status != "pass" ->
        {:error, "flaw_gate.status rejected requires at least one recorded flaw_code."}

      true ->
        :ok
    end
  end

  defp any_gate_check_failed?(gate) do
    Enum.any?(gate["deterministic_checks"], &(&1["status"] == "fail")) or
      autorater_failed?(gate["calibrated_autorater"]) or
      stress_failed?(gate["adversarial_stress_test"])
  end

  defp autorater_failed?(%{"enabled" => true, "status" => "fail"}), do: true
  defp autorater_failed?(_), do: false

  defp stress_failed?(%{"enabled" => true, "status" => "fail"}), do: true
  defp stress_failed?(%{"enabled" => true, "flaw_count" => n}) when n > 0, do: true
  defp stress_failed?(_), do: false

  defp check_auditor(%{} = auditor, hygiene, gate, files) do
    with :ok <- check_auditor_shape(auditor),
         :ok <- check_auditor_metadata(auditor),
         :ok <- check_sandbox_receipts(auditor["sandbox_receipt_digests"], files) do
      check_auditor_veto_invariants(auditor, hygiene, gate)
    end
  end

  defp check_auditor(_, _, _, _), do: {:error, "auditor must be an object."}

  defp check_auditor_shape(auditor) do
    cond do
      not exact_keys?(auditor, @auditor_keys) ->
        {:error, "auditor has missing or unexpected keys."}

      auditor["schema_version"] != @auditor_schema_version ->
        {:error, "auditor.schema_version must be #{@auditor_schema_version}."}

      not all_booleans?([
        auditor["independent"],
        auditor["distinct_from_proposer"],
        auditor["claimed_metrics_grounded"],
        auditor["data_hazards_addressed"]
      ]) ->
        {:error, "auditor boolean attestations are invalid."}

      auditor["verdict"] not in ["pass", "hard_veto"] ->
        {:error, "auditor.verdict must be pass or hard_veto."}

      true ->
        :ok
    end
  end

  defp check_auditor_metadata(auditor) do
    cond do
      not non_empty_string?(auditor["auditor_id"], 160) or
          not non_empty_string?(auditor["auditor_model"], 200) ->
        {:error, "auditor_id and auditor_model must be non-empty strings."}

      not valid_utc_timestamp?(auditor["checked_at"]) ->
        {:error, "auditor.checked_at must be a valid RFC 3339 timestamp."}

      not valid_flaw_codes?(auditor["flaw_codes"]) ->
        {:error, "auditor.flaw_codes must be a unique list of lowercase snake_case codes."}

      not optional_non_empty_string?(auditor["veto_reason"], 2000) ->
        {:error, "auditor.veto_reason must be null or a non-empty string."}

      true ->
        :ok
    end
  end

  defp check_sandbox_receipts(receipts, files) when is_list(receipts) do
    if within_limit?(receipts, 256) do
      reduce_sandbox_receipts(receipts, files)
    else
      {:error, "auditor.sandbox_receipt_digests must hold at most 256 receipts."}
    end
  end

  defp check_sandbox_receipts(_, _),
    do: {:error, "auditor.sandbox_receipt_digests must be a list of at most 256 receipts."}

  defp reduce_sandbox_receipts(receipts, files) do
    Enum.reduce_while(receipts, :ok, fn item, :ok ->
      case check_one_sandbox_receipt(item, files) do
        :ok -> {:cont, :ok}
        {:error, _} = err -> {:halt, err}
      end
    end)
  end

  defp check_one_sandbox_receipt(
         %{"path" => path, "sha256" => sha, "kind" => kind} = item,
         files
       )
       when map_size(item) == 3 do
    cond do
      not safe_relative_path?(path) ->
        {:error, "auditor sandbox receipt path #{inspect(path)} is invalid."}

      not Digest.valid?(sha) ->
        {:error, "auditor sandbox receipt #{path} must carry a sha256:<64-hex> digest."}

      kind not in @receipt_kinds ->
        {:error, "auditor sandbox receipt #{path} has unsupported kind #{inspect(kind)}."}

      is_binary(files[path]) and not digest_matches?(files[path], sha) ->
        {:error, "auditor sandbox receipt #{path} does not match the bytes inside the package."}

      true ->
        :ok
    end
  end

  defp check_one_sandbox_receipt(_, _),
    do: {:error, "Each sandbox receipt must carry exactly path, sha256, and kind."}

  defp check_auditor_veto_invariants(auditor, hygiene, gate) do
    verdict = auditor["verdict"]
    veto_required? = auditor_must_veto?(auditor, hygiene, gate)

    cond do
      veto_required? and verdict != "hard_veto" ->
        {:error,
         "Independent Auditor must issue hard_veto when flaws, data hazards, or ungrounded metrics are present."}

      verdict == "hard_veto" and not valid_veto_details?(auditor) ->
        {:error, "Auditor hard_veto requires non-empty flaw_codes and veto_reason."}

      verdict == "pass" and auditor["flaw_codes"] != [] ->
        {:error, "Auditor verdict pass cannot carry flaw_codes."}

      true ->
        :ok
    end
  end

  defp auditor_must_veto?(auditor, hygiene, gate) do
    gate["status"] == "rejected" or
      hygiene["status"] == "fail" or
      hygiene_blocking_hazard?(hygiene) or
      not hygiene_all_checked?(hygiene) or
      not auditor_attestations_grounded?(auditor)
  end

  defp auditor_attestations_grounded?(auditor) do
    auditor["independent"] == true and
      auditor["distinct_from_proposer"] == true and
      auditor["claimed_metrics_grounded"] == true and
      auditor["data_hazards_addressed"] == true and
      auditor["sandbox_receipt_digests"] != []
  end

  defp valid_veto_details?(auditor) do
    auditor["flaw_codes"] != [] and non_empty_string?(auditor["veto_reason"], 2000)
  end

  defp check_strategy_provenance(%{} = strat, verdict, selected_metric) do
    with :ok <- check_strategy_keys_and_classes(strat),
         :ok <- check_strategy_reasons(strat),
         :ok <- check_candidates_evaluated(strat["candidates_evaluated"]) do
      check_strategy_invariants(strat, verdict, selected_metric)
    end
  end

  defp check_strategy_provenance(_, _, _), do: {:error, "strategy_provenance must be an object."}

  defp check_strategy_keys_and_classes(strat) do
    cond do
      not exact_keys?(strat, @strategy_keys) ->
        {:error, "strategy_provenance has missing or unexpected keys."}

      strat["schema_version"] != @strategy_schema_version ->
        {:error, "strategy_provenance.schema_version must be #{@strategy_schema_version}."}

      strat["strategy_class"] not in @strategy_classes or
          strat["selected_strategy"] not in @strategy_classes ->
        {:error,
         "strategy_class and selected_strategy must be baseline, apo_skill, sft_weights, or rl_weights."}

      strat["strategy_class"] != strat["selected_strategy"] ->
        {:error, "strategy_provenance.strategy_class must match selected_strategy."}

      strat["strategy_method"] not in @strategy_methods ->
        {:error, "strategy_provenance.strategy_method is not recognized."}

      true ->
        :ok
    end
  end

  defp check_strategy_reasons(strat) do
    cond do
      not is_boolean(strat["baseline_retained"]) ->
        {:error, "strategy_provenance.baseline_retained must be boolean."}

      not optional_non_empty_string?(strat["retention_reason"], 1000) ->
        {:error, "strategy_provenance.retention_reason must be null or a non-empty string."}

      not non_empty_string?(strat["routing_rationale"], 2000) ->
        {:error, "strategy_provenance.routing_rationale must be a non-empty string."}

      true ->
        :ok
    end
  end

  defp check_candidates_evaluated([_ | _] = list) do
    if within_limit?(list, 64) and Enum.all?(list, &valid_candidate?/1),
      do: :ok,
      else: {:error, "strategy_provenance.candidates_evaluated contains an invalid candidate."}
  end

  defp check_candidates_evaluated(_),
    do: {:error, "strategy_provenance.candidates_evaluated must be a non-empty list."}

  defp valid_candidate?(%{} = cand) do
    exact_keys?(cand, @candidate_keys) and
      cand["strategy_class"] in @strategy_classes and
      cand["strategy_method"] in @strategy_methods and
      is_number(cand["primary_metric_value"]) and
      is_boolean(cand["selected"]) and
      Digest.valid?(cand["receipt_sha256"])
  end

  defp valid_candidate?(_), do: false

  defp check_strategy_invariants(strat, verdict, selected_metric) do
    with :ok <- check_baseline_retention_rules(strat, verdict) do
      check_selected_candidate_alignment(
        strat["candidates_evaluated"],
        strat["selected_strategy"],
        selected_metric
      )
    end
  end

  defp check_baseline_retention_rules(strat, verdict) do
    cond do
      strat["baseline_retained"] != (strat["selected_strategy"] == "baseline") ->
        {:error,
         "strategy_provenance.baseline_retained must be true if and only if selected_strategy is baseline."}

      strat["baseline_retained"] and not non_empty_string?(strat["retention_reason"], 1000) ->
        {:error,
         "strategy_provenance.retention_reason is required when baseline_retained is true."}

      strat["baseline_retained"] and verdict == "improved" ->
        {:error, "A package that retained the untuned baseline cannot declare verdict improved."}

      true ->
        :ok
    end
  end

  defp check_selected_candidate_alignment(candidates, selected_strategy, selected_metric) do
    baseline = Enum.find(candidates, &(&1["strategy_class"] == "baseline"))
    selected = Enum.filter(candidates, &(&1["selected"] == true))

    case {baseline, selected} do
      {nil, _} ->
        {:error, "strategy_provenance.candidates_evaluated must include an evaluated baseline."}

      {%{} = base_entry, [%{"strategy_class" => ^selected_strategy} = sel_entry]} ->
        check_selected_beats_baseline(selected_strategy, selected_metric, sel_entry, base_entry)

      {%{}, [_other]} ->
        {:error, "The selected candidate's strategy_class must match selected_strategy."}

      {%{}, _} ->
        {:error, "strategy_provenance.candidates_evaluated must mark exactly one selected entry."}
    end
  end

  defp check_selected_beats_baseline("baseline", _metric, _sel, _base), do: :ok
  defp check_selected_beats_baseline(_strategy, "custom", _sel, _base), do: :ok

  defp check_selected_beats_baseline(
         _strategy,
         metric,
         %{"primary_metric_value" => sel_val},
         %{"primary_metric_value" => base_val}
       ) do
    if metric_beats_baseline?(metric, sel_val, base_val) do
      :ok
    else
      {:error,
       "Selected non-baseline strategy (#{sel_val}) must outperform the evaluated baseline (#{base_val}) on #{metric}."}
    end
  end

  defp metric_beats_baseline?(metric, sel_val, base_val) when metric in ["brier", "crps"],
    do: sel_val < base_val

  defp metric_beats_baseline?(_metric, sel_val, base_val), do: sel_val > base_val

  defp check_verdict_coupling(doc, verdict) when is_binary(verdict) do
    if hard_vetoed?(doc) and verdict in @promotion_verdicts do
      {:error,
       "Auditor hard_veto or rejected flaw gate blocks promotional verdict #{inspect(verdict)}."}
    else
      :ok
    end
  end

  defp check_verdict_coupling(_doc, _verdict), do: :ok

  # ---------------------------------------------------------------------------
  # Primitives
  # ---------------------------------------------------------------------------

  defp exact_keys?(map, keys) when is_map(map),
    do: map_size(map) == length(keys) and Enum.all?(keys, &is_map_key(map, &1))

  defp all_booleans?(values), do: Enum.all?(values, &is_boolean/1)
  defp non_neg_ints?(values), do: Enum.all?(values, &non_neg_int?/1)
  defp within_limit?(list, max), do: Enum.count_until(list, max + 1) <= max

  defp non_empty_string?(val, max) when is_binary(val),
    do: String.valid?(val) and String.trim(val) != "" and String.length(val) <= max

  defp non_empty_string?(_, _), do: false

  defp optional_non_empty_string?(nil, _max), do: true
  defp optional_non_empty_string?(val, max), do: non_empty_string?(val, max)

  defp optional_digest?(nil), do: true
  defp optional_digest?(val), do: Digest.valid?(val)

  defp non_neg_int?(val), do: is_integer(val) and val >= 0
  defp pos_int?(val), do: is_integer(val) and val >= 1

  defp optional_unit_float?(nil), do: true
  defp optional_unit_float?(val), do: is_number(val) and val >= 0.0 and val <= 1.0

  defp valid_flaw_codes?(list) when is_list(list) do
    within_limit?(list, 128) and
      Enum.all?(list, &(is_binary(&1) and Regex.match?(@flaw_code_pattern, &1))) and
      length(list) == MapSet.size(MapSet.new(list))
  end

  defp valid_flaw_codes?(_), do: false

  defp valid_utc_timestamp?(val) when is_binary(val) do
    match?({:ok, %DateTime{}, _offset}, DateTime.from_iso8601(val))
  end

  defp valid_utc_timestamp?(_), do: false

  defp safe_relative_path?(path)
       when is_binary(path) and byte_size(path) > 0 and byte_size(path) <= 255 do
    parts = String.split(path, "/")

    String.valid?(path) and
      not String.starts_with?(path, "/") and
      not String.contains?(path, "\\") and
      not String.contains?(path, <<0>>) and
      not Enum.any?(parts, &(&1 in ["", ".", ".."]))
  end

  defp safe_relative_path?(_), do: false

  defp digest_matches?(bytes, "sha256:" <> hex), do: digest_matches?(bytes, hex)

  defp digest_matches?(bytes, hex) when is_binary(bytes) and is_binary(hex) do
    Regex.match?(@sha256_hex, hex) and
      Base.encode16(:crypto.hash(:sha256, bytes), case: :lower) == hex
  end

  defp digest_matches?(_, _), do: false
end
