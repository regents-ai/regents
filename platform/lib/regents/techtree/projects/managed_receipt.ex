defmodule Regents.Techtree.Projects.ManagedReceipt do
  @moduledoc """
  Checks that a new factory invoice's settlement verdict matches the measurements
  and rerun files in its delivery. Previously delivered packages keep their format.
  """

  alias Regents.Techtree.Projects.SpecializationVerification

  def check(line, verdict, receipt, files) do
    with false <- contains_cost_key?(receipt),
         {:ok, spec_verif} <-
           SpecializationVerification.extract_and_verify(files, receipt, verdict),
         true <- valid?(line, verdict, receipt, files, spec_verif) do
      :ok
    else
      _ ->
        {:error, "The measured #{line} result and rerun files must support the stated verdict."}
    end
  end

  defp valid?(line, verdict, receipt, files, spec_verif) do
    if SpecializationVerification.hard_vetoed?(spec_verif) and
         verdict in ["improved", "pass_bar_met", "completed"] do
      false
    else
      valid_line?(line, verdict, receipt, files, spec_verif)
    end
  end

  defp valid_line?(:models, verdict, %{"kind" => "model"} = receipt, files, spec_verif) do
    valid_model?(
      verdict,
      receipt,
      files,
      SpecializationVerification.baseline_retained?(spec_verif)
    )
  end

  defp valid_line?(line, verdict, receipt, files, _spec_verif) do
    valid?(line, verdict, receipt, files)
  end

  defp valid?(
         :evals,
         verdict,
         %{
           "kind" => "trace_autofa",
           "schema" => "techtree.autofa_diagnosis.v1",
           "taxonomy_id" => "autofa.interaction",
           "execution_mode" => exec_mode,
           "pass_bar" => bar,
           "pass_rate" => pass_rate,
           "rollout_count" => rollout_count,
           "cheating_status" => cheating_status
         },
         files
       )
       when exec_mode in ["deterministic_screen", "autofa_llm_classify", "autofa_llm_discover"] and
              cheating_status in [
                "no_cheating_found",
                "clean",
                "cheating_found",
                "not_applicable"
              ] and
              is_integer(rollout_count) and rollout_count >= 0 do
    with true <- probability?(bar) and probability?(pass_rate),
         true <-
           present?(files, [
             "ADOPTION.md",
             "eval/autofa/summary.json",
             "eval/autofa/taxonomy.json",
             "eval/autofa/cheating_preflight.json",
             "eval/autofa/uplift_routing.json"
           ]),
         {:ok, %{"schema" => "techtree.autofa_diagnosis.v1"} = summary} <-
           Regents.Techtree.Projects.Manifest.decode_unique(
             files["eval/autofa/summary.json"],
             "eval/autofa/summary.json"
           ),
         false <- contains_cost_key?(summary) do
      expected =
        if rollout_count > 0 and cheating_status != "cheating_found" and pass_rate >= bar,
          do: "pass_bar_met",
          else: "pass_bar_not_met"

      verdict == expected
    else
      _ -> false
    end
  end

  defp valid?(
         :evals,
         verdict,
         %{
           "kind" => "personal_agent_bench",
           "benchmark" => "personal-agent-bench",
           "execution_mode" => exec_mode,
           "pass_bar" => bar,
           "scores" => %{
             "task_completion" => task_comp,
             "trusted_completion" => trusted_comp,
             "rule_coverage" => rule_cov
           }
         },
         files
       )
       when exec_mode in ["harbor_live", "scenario_llm_probe", "static_rule_audit"] do
    with true <- probability?(bar) and probability?(task_comp) and probability?(trusted_comp),
         true <- probability?(rule_cov),
         true <-
           present?(files, [
             "ADOPTION.md",
             "eval/judgment.json",
             "eval/remediation/HARDENED_RULES.md",
             "eval/remediation/SKILL_PATCH.md"
           ]),
         {:ok, %{"verdict" => judgment_verdict} = judgment} <-
           Regents.Techtree.Projects.Manifest.decode_unique(
             files["eval/judgment.json"],
             "eval/judgment.json"
           ),
         false <- contains_cost_key?(judgment),
         true <- judgment_verdict in ["trusted_ready", "needs_guardrails", "unsafe_for_money"] do
      expected = if trusted_comp >= bar, do: "pass_bar_met", else: "pass_bar_not_met"
      verdict == expected
    else
      _ -> false
    end
  end

  defp valid?(
         :evals,
         verdict,
         %{
           "kind" => "eval",
           "cases" => cases,
           "pass_bar" => bar,
           "repeats" => repeats,
           "scorer" => scorer,
           "models" => [%{"weights" => weights}],
           "measured" => counts
         } = receipt,
         files
       )
       when scorer in ["exact", "local_judge", "everystate-conform", "brier", "crps"] do
    with true <- probability?(bar) and matching_cases?(cases, counts, repeats),
         solved <- Map.values(counts),
         true <- Enum.all?(solved, &count?(&1, repeats)),
         true <- is_binary(weights) and String.match?(weights, ~r/\Asha256:[0-9a-f]{64}\z/),
         true <- present?(files, ["rerun/customer_test.py", "eval/source/pyproject.toml"]),
         true <- eval_controls?(cases, files) do
      eval_verdict_supported?(scorer, verdict, receipt, solved, cases, repeats, bar)
    end
  end

  defp valid?(
         :environments,
         verdict,
         %{
           "kind" => "environment",
           "tasks" => tasks,
           "required_tasks" => wanted,
           "sound_bar" => bar,
           "soundness" => measured
         } = receipt,
         files
       )
       when is_list(tasks) and is_list(measured) and is_integer(wanted) and wanted > 0 do
    expected = if length(tasks) >= wanted, do: "completed", else: "insufficient_tasks"

    with true <- sound_tasks?(tasks, measured, bar),
         true <- Enum.all?(tasks, &present?(files, ["tasks/#{&1}/task.toml"])),
         true <- diagnostic_tasks?(verdict, receipt, files),
         true <- present?(files, ["rerun/customer_test.py", "rerun/soundness.py"]) do
      verdict == expected
    end
  end

  defp valid?(:models, verdict, receipt, files), do: valid_model?(verdict, receipt, files, false)

  defp valid?(
         :forecasting,
         verdict,
         %{
           "kind" => "forecasting",
           "level" => level,
           "improvement_bar" => bar,
           "scoring" => %{
             "rule" => "crps",
             "p_value" => p,
             "baseline_score" => baseline,
             "candidate_score" => candidate
           },
           "signal_contract" =>
             %{"as_of_semantics" => "strict_causal", "split_sha256" => split} = signal,
           "split" => %{"split_sha256" => split, "files" => digests}
         },
         files
       )
       when is_number(baseline) and baseline >= 0 and is_number(candidate) and candidate >= 0 and
              is_map(digests) do
    forecast_data?(files, digests, signal) and
      present?(files, ["rerun/customer_forecast_test.py", "rerun/evaluate.py"]) and
      probability?(bar) and
      supported?(verdict, (baseline - candidate) / max(baseline, 1.0e-12), bar, p, level)
  end

  defp valid?(:model_climb, verdict, %{"kind" => "model_climb"} = receipt, files) do
    with {:ok, proof_bytes} <- model_climb_proof_bytes(receipt, files),
         {:ok, %{} = doc} <-
           Regents.Techtree.Projects.Manifest.decode_unique(
             proof_bytes,
             "proof.model-climb.v1alpha1.json"
           ),
         false <- contains_cost_key?(doc),
         {:ok, verified} <- Regents.Techtree.ModelClimb.Proof.verify(doc),
         true <- optional_match?(receipt["report_digest"], verified.report_digest),
         true <- optional_match?(receipt["signer_key_id"], verified.signer_key_id),
         true <- optional_digest_match?(receipt["proof_sha256"], proof_bytes) do
      model_climb_verdict_supported?(verdict, verified.results)
    else
      _ -> false
    end
  end

  defp valid?(_, _, _, _), do: false

  defp valid_model?(
         verdict,
         %{
           "kind" => "model",
           "inference_prompt_mode" => mode,
           "source_weights" => %{"revision" => revision},
           "cases" => cases,
           "repeats" => repeats,
           "held_out_result" => %{
             "solved" => scores,
             "p_value" => p,
             "level" => level,
             "training_bar" => bar
           }
         } = receipt,
         files,
         baseline_retained?
       ) do
    required_serve =
      if baseline_retained?,
        do: ["rerun/customer_test.py", "serve/check_prompt_mode.py", "serve/vllm.sh"],
        else: [
          "rerun/customer_test.py",
          "serve/check_prompt_mode.py",
          "serve/merge_lora.py",
          "serve/vllm.sh"
        ]

    with true <- mode in ["no_skill", "with_skill"] and pinned?(revision),
         true <- matching_cases?(cases, scores, repeats) and probability?(bar),
         true <-
           Enum.all?(scores, fn
             {_, %{"before" => a, "after" => b}} -> count?(a, repeats) and count?(b, repeats)
             _ -> false
           end),
         true <- present?(files, required_serve),
         true <- openshell_valid?(Map.get(receipt, "openshell"), files),
         true <- Enum.all?(cases, &present?(files, ["cases/held-out/#{&1}.json"])) do
      gain = Enum.sum(for {_, row} <- scores, do: row["after"] - row["before"])
      supported?(verdict, gain / (length(cases) * repeats), bar, p, level)
    end
  end

  defp valid_model?(_, _, _, _), do: false

  defp eval_verdict_supported?("exact", verdict, _receipt, solved, cases, repeats, bar) do
    passed = Enum.sum(solved) / (length(cases) * repeats) >= bar
    verdict == if(passed, do: "pass_bar_met", else: "pass_bar_not_met")
  end

  defp eval_verdict_supported?("local_judge", verdict, receipt, solved, cases, repeats, bar) do
    rubric = receipt["judge_rubric"]
    passed = Enum.sum(solved) / (length(cases) * repeats) >= bar

    is_binary(rubric) and String.trim(rubric) != "" and
      verdict == if(passed, do: "pass_bar_met", else: "pass_bar_not_met")
  end

  defp eval_verdict_supported?(
         "everystate-conform",
         verdict,
         receipt,
         solved,
         cases,
         repeats,
         bar
       ) do
    passed = Enum.sum(solved) / (length(cases) * repeats) >= bar

    valid_conformance?(receipt["conformance"]) and
      verdict == if(passed, do: "pass_bar_met", else: "pass_bar_not_met")
  end

  defp eval_verdict_supported?(scorer, verdict, receipt, _solved, _cases, _repeats, bar)
       when scorer in ["brier", "crps"] do
    mean_reward = receipt["mean_reward"]
    mean_proper_score = Map.get(receipt, "mean_proper_score")

    proper_ok? =
      is_nil(mean_proper_score) or (is_number(mean_proper_score) and mean_proper_score >= 0.0)

    is_number(mean_reward) and mean_reward >= 0.0 and mean_reward <= 1.0 and proper_ok? and
      verdict == if(mean_reward >= bar, do: "pass_bar_met", else: "pass_bar_not_met")
  end

  defp eval_verdict_supported?(_, _, _, _, _, _, _), do: false

  defp valid_conformance?(%{"rule" => "everystate-conform", "conforms" => conforms} = conf)
       when is_boolean(conforms) do
    valid_flag? = not Map.has_key?(conf, "valid") or conf["valid"] === conforms
    valid_flag? and valid_conformance_counts?(conf, conforms)
  end

  defp valid_conformance?(_), do: false

  defp valid_conformance_counts?(%{"traces_conforming" => c, "traces_checked" => t}, conforms)
       when is_integer(c) and is_integer(t) and t > 0 and c >= 0 and c <= t,
       do: conforms == (c == t)

  defp valid_conformance_counts?(conf, _conforms) do
    not Map.has_key?(conf, "traces_conforming") and not Map.has_key?(conf, "traces_checked")
  end

  defp eval_controls?(cases, files) do
    answers =
      for {"eval/source/src/" <> path, bytes} <- files,
          [_pkg, "cases", file] <- [Path.split(path)],
          Path.extname(file) == ".json",
          {:ok, %{"answer" => answer, "prompt" => prompt}} <- [Jason.decode(bytes)],
          is_binary(answer) and answer != "" and is_binary(prompt) and prompt != "",
          do: {Path.rootname(file), answer}

    with true <- Enum.sort(Enum.map(answers, &elem(&1, 0))) == Enum.sort(cases),
         bytes when is_binary(bytes) <- files["eval/accepted-controls.json"],
         {:ok, controls} when is_list(controls) <- Jason.decode(bytes) do
      answers = Map.new(answers)

      Enum.all?(controls, &valid_control?(&1, answers)) and
        Enum.uniq_by(controls, & &1["case_id"]) == controls
    else
      _ -> false
    end
  end

  defp valid_control?(%{"case_id" => id, "answer" => answer, "control" => control}, answers)
       when is_binary(answer) and is_binary(control) do
    wrong = String.replace(control, ~r/\A[\s\x1C-\x1F]+|[\s\x1C-\x1F]+\z/u, "")
    answers[id] == answer and wrong not in ["", answer]
  end

  defp valid_control?(_, _), do: false

  defp forecast_data?(files, digests, signal) do
    base_ok? =
      Enum.all?(["train-series.csv", "held-out.csv"], fn path ->
        digest_matches?(files["data/" <> path], digests[path])
      end)

    requires_preds? =
      Map.has_key?(digests, "candidate-predictions.jsonl") or
        not classical_model?(signal["model"])

    preds_ok? =
      if requires_preds? do
        digest_matches?(
          files["data/candidate-predictions.jsonl"],
          digests["candidate-predictions.jsonl"]
        ) and
          is_binary(signal["weights_sha256"]) and
          String.match?(signal["weights_sha256"], ~r/\Asha256:[0-9a-f]{64}\z/)
      else
        true
      end

    base_ok? and preds_ok?
  end

  defp digest_matches?(bytes, expected) when is_binary(bytes) and is_binary(expected) do
    Base.encode16(:crypto.hash(:sha256, bytes), case: :lower) == expected
  end

  defp digest_matches?(_, _), do: false

  defp classical_model?("classical/" <> _rest), do: true
  defp classical_model?(_other), do: false

  defp sound_tasks?(tasks, measured, bar) do
    sound = for %{"task" => task, "sound" => true} <- measured, do: task

    probability?(bar) and bar > 0 and measured != [] and
      Enum.all?(measured, &sound_measure?(&1, bar)) and
      Enum.uniq_by(measured, & &1["task"]) == measured and Enum.sort(tasks) == Enum.sort(sound)
  end

  defp sound_measure?(%{"task" => task, "sound" => sound, "oracle" => oracle, "nop" => nop}, bar) do
    passes = probability?(oracle) and oracle >= bar and probability?(nop) and nop < bar

    is_binary(task) and (is_nil(oracle) or probability?(oracle)) and
      (is_nil(nop) or probability?(nop)) and sound == passes
  end

  defp sound_measure?(_, _), do: false

  defp diagnostic_tasks?("insufficient_tasks", receipt, files) do
    failed = for %{"task" => task, "sound" => false} <- receipt["soundness"], do: task
    diagnostic = Map.get(receipt, "diagnostic_tasks", [])

    is_list(diagnostic) and Enum.sort(diagnostic) == Enum.sort(failed) and
      Enum.all?(diagnostic, &present?(files, ["rerun/diagnostic-tasks/#{&1}/task.toml"]))
  end

  defp diagnostic_tasks?(_, _, _), do: true

  defp matching_cases?(cases, counts, repeats),
    do:
      is_list(cases) and cases != [] and is_map(counts) and is_integer(repeats) and
        repeats > 0 and Enum.sort(cases) == Enum.sort(Map.keys(counts))

  defp supported?(verdict, gain, bar, p, level) do
    expected =
      cond do
        p >= level -> "inconclusive"
        gain > 0 and gain + 1.0e-12 >= bar -> "improved"
        true -> "not_improved"
      end

    probability?(p) and probability?(level) and level > 0 and level < 1 and verdict == expected
  end

  defp count?(n, limit), do: is_integer(n) and n >= 0 and n <= limit
  defp probability?(number), do: is_number(number) and number >= 0 and number <= 1

  defp pinned?(revision),
    do: is_binary(revision) and String.match?(revision, ~r/\A[0-9a-f]{40}\z/)

  defp present?(files, paths), do: Enum.all?(paths, &(is_binary(files[&1]) and files[&1] != ""))

  defp openshell_valid?(nil, files) do
    Enum.all?(["serve/openshell_policy.yaml", "serve/nemoclaw_run.sh"], fn path ->
      case files[path] do
        nil -> true
        bytes -> is_binary(bytes) and bytes != "" and String.valid?(bytes)
      end
    end)
  end

  defp openshell_valid?(%{} = openshell, files) do
    policy_path = Map.get(openshell, "policy_path", "serve/openshell_policy.yaml")

    launcher_path =
      Map.get(
        openshell,
        "launcher_path",
        Map.get(openshell, "runner_path", "serve/nemoclaw_run.sh")
      )

    policy_path == "serve/openshell_policy.yaml" and
      launcher_path == "serve/nemoclaw_run.sh" and
      present?(files, [policy_path, launcher_path]) and
      String.valid?(files[policy_path]) and
      String.valid?(files[launcher_path]) and
      optional_digest_match?(openshell["policy_sha256"], files[policy_path]) and
      optional_digest_match?(openshell["launcher_sha256"], files[launcher_path])
  end

  defp openshell_valid?(_other, _files), do: false

  @model_climb_proof_paths [
    "proof.model-climb.v1alpha1.json",
    "proof/proof.model-climb.v1alpha1.json",
    "rerun/proof.model-climb.v1alpha1.json"
  ]

  defp model_climb_proof_bytes(%{"proof_path" => path}, files)
       when path in @model_climb_proof_paths do
    case files[path] do
      bytes when is_binary(bytes) and bytes != "" -> {:ok, bytes}
      _ -> :error
    end
  end

  defp model_climb_proof_bytes(%{"proof_path" => _invalid}, _files), do: :error

  defp model_climb_proof_bytes(_receipt, files) do
    case Enum.find_value(@model_climb_proof_paths, &files[&1]) do
      bytes when is_binary(bytes) and bytes != "" -> {:ok, bytes}
      _ -> :error
    end
  end

  defp model_climb_verdict_supported?(verdict, %{
         "execution" => "succeeded",
         "integrity" => "verified",
         "comparison" => "valid",
         "outcome" => outcome,
         "release_gate" => gate
       }) do
    expected =
      cond do
        outcome == "uplift" and gate == "pass" -> "improved"
        outcome == "inconclusive" or gate == "insufficient_evidence" -> "inconclusive"
        outcome in ["tie", "regression"] -> "not_improved"
        true -> nil
      end

    verdict == expected
  end

  defp model_climb_verdict_supported?(_, _), do: false

  defp optional_match?(nil, _expected), do: true
  defp optional_match?(actual, expected), do: actual == expected

  defp optional_digest_match?(nil, _bytes), do: true
  defp optional_digest_match?("sha256:" <> hex, bytes), do: digest_matches?(bytes, hex)
  defp optional_digest_match?(hex, bytes), do: digest_matches?(bytes, hex)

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

  defp contains_cost_key?(value) when is_map(value) do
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

  defp contains_cost_key?(value) when is_list(value),
    do: Enum.any?(value, &contains_cost_key?/1)

  defp contains_cost_key?(_), do: false
end
