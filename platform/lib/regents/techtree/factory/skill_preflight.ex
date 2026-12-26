defmodule Regents.Techtree.Factory.SkillPreflight do
  @moduledoc """
  Zero-compute preflight assessment for Skill Uplift orders:
  - Deterministic 3-way split preview (`working / choosing / final`)
  - Statistical power tier (`smoke_test`, `directional`, `confirmatory`)
  - `SKILL.md` context-length check (guards against prompt truncation)
  - Requested `preferred_model` -> canonical HF target model + parity status
  - Verifier sanity flags (`oracle`, `no-op`, `split-leakage`) when reported
  """

  alias Regents.Techtree.Factory.{AdoptionGate, Order, SkillsX402Promo}

  @recommended_min_cases 12
  @smoke_max_cases 5
  @max_safe_skill_tokens 3_000

  @doc "Builds a customer-safe preflight contract from raw inputs."
  @spec assess(keyword() | map()) :: map()
  def assess(opts) when is_list(opts), do: opts |> Map.new() |> assess()

  def assess(opts) when is_map(opts) do
    progress = field(opts, :live_progress) || %{}
    saved = map_or_empty(progress["preflight"])
    setup = field(opts, :setup) || %{}
    trace_count = field(opts, :trace_count)
    skill_tokens = estimate_tokens(field(opts, :skill_md)) || saved["skill_tokens_est"]

    max_len_ok = max_length_ok(saved["max_length_ok"], skill_tokens)
    model = model_summary(opts, progress, saved, setup)

    verifier_checks = %{
      oracle_ok: saved["oracle_ok"],
      nop_ok: saved["nop_ok"],
      leakage_ok: saved["leakage_ok"],
      calibration_ok: saved["calibration_ok"],
      harness_audit_ok: saved["harness_audit_ok"]
    }

    %{
      repo_url: field(opts, :repo_url) || saved["repo_url"],
      trace_count: if(is_integer(trace_count), do: trace_count, else: 0),
      coupled_env_snapshots: ["env/initial", "env/final"],
      skill_tokens_est: skill_tokens,
      max_safe_skill_tokens: @max_safe_skill_tokens,
      max_length_ok: max_len_ok,
      skillevaluator_score:
        saved["skillevaluator_score"] ||
          get_in(progress, ["env_evolution", "skillevaluator_score_before"]),
      verifier_checks: verifier_checks,
      preflight_warnings:
        build_preflight_warnings(verifier_checks, max_len_ok, model.model_parity)
    }
    |> Map.merge(case_summary(opts, progress, saved, setup))
    |> Map.merge(model)
  end

  defp case_summary(opts, progress, saved, setup) do
    env_mode = field(opts, :env_mode) || reported(progress, saved, "env_mode", "supplied_cases")
    count = resolve_case_count(opts, saved, setup)
    split = resolve_case_split(count, saved, setup)
    power = power_assessment(count, split, env_mode)

    %{
      skill_mode: skill_mode_for(env_mode),
      target_harness:
        field(opts, :target_harness) || reported(progress, saved, "target_harness", nil),
      intervene_count: field(opts, :intervene_count) || 0,
      back_off_count: field(opts, :back_off_count) || 0,
      case_count: count,
      recommended_min_cases: @recommended_min_cases,
      split: split,
      env_mode: env_mode,
      case_format: resolve_case_format(opts, saved, env_mode),
      power_tier: power.tier,
      power_label: power.label,
      power_note: power.note,
      underpowered: power.tier == "smoke_test"
    }
  end

  defp resolve_case_count(opts, saved, setup),
    do: field(opts, :case_count) || saved["case_count"] || split_total(setup["split"])

  defp resolve_case_split(count, saved, setup),
    do: saved["split"] || setup["split"] || default_split(count)

  defp resolve_case_format(opts, saved, env_mode),
    do: field(opts, :case_format) || saved["case_format"] || default_case_format(env_mode)

  defp skill_mode_for(env_mode) do
    if AdoptionGate.adoption_gate_env_mode?(env_mode), do: "adoption_gate", else: "uplift"
  end

  defp default_case_format("synthesized_skill2env"), do: "synthesized"

  defp default_case_format(env_mode) do
    if AdoptionGate.adoption_gate_env_mode?(env_mode), do: "paired_contrast", else: "binary_exact"
  end

  defp model_summary(opts, progress, saved, setup) do
    model = resolve_model_spec(field(opts, :preferred_model))
    active = progress["target_model"] || saved["resolved_model"] || setup["model"]

    %{
      requested_model: model.requested_id,
      resolved_model: model.eval_target,
      resolved_model_label: model.label,
      target_effort:
        field(opts, :target_effort) ||
          reported(progress, saved, "target_effort", model.default_effort),
      evaluation_mode: reported(progress, saved, "evaluation_mode", model.evaluation_mode),
      recommended_gpu: reported(progress, saved, "gpu", model.recommended_gpu),
      active_model: active,
      model_parity: compute_model_parity(model, active, saved["model_matched"])
    }
  end

  defp reported(progress, saved, key, default), do: progress[key] || saved[key] || default

  defp max_length_ok(reported, _) when is_boolean(reported), do: reported
  defp max_length_ok(_, tokens) when is_integer(tokens), do: tokens <= @max_safe_skill_tokens
  defp max_length_ok(_, _), do: nil

  defp default_split(n) when is_integer(n) and n > 0, do: split_preview(n)
  defp default_split(_), do: nil

  @doc "Builds a preflight summary directly from a Factory `Order` and optional intake inspection."
  @spec from_order(Order.t(), map() | nil, map() | nil) :: map()
  def from_order(%Order{} = order, intake \\ nil, manifest \\ nil) do
    runbook = order.runbook || %{}
    intake = map_or_empty(intake)

    assess(%{
      case_count: field(intake, :case_count),
      intervene_count: field(intake, :intervene_count),
      back_off_count: field(intake, :back_off_count),
      target_harness: field(intake, :target_harness),
      skill_md: field(intake, :skill_md),
      preferred_model: order.preferred_model,
      target_effort: field(runbook, :target_effort),
      env_mode: field(runbook, :env_mode) || field(intake, :env_mode),
      case_format: field(runbook, :case_format) || field(intake, :case_format),
      repo_url: field(runbook, :repo_url),
      trace_count: field(intake, :trace_count),
      live_progress: order.live_progress,
      setup: map_or_empty(manifest)["setup"]
    })
  end

  # Works uniformly on plain maps and structs without requiring Access.
  defp field(map, key), do: Map.get(map, key) || Map.get(map, Atom.to_string(key))

  defp map_or_empty(value) when is_map(value), do: value
  defp map_or_empty(_), do: %{}

  @doc "Deterministic 3-way working / choosing / final split preview matching Uplift Factory."
  @spec split_preview(pos_integer()) :: %{
          required(String.t()) => non_neg_integer()
        }
  def split_preview(n) when is_integer(n) and n >= 3 do
    final = max(1, div(n, 3))
    choosing = max(1, div(n - final, 2))
    working = max(1, n - final - choosing)
    %{"working" => working, "choosing" => choosing, "final" => final}
  end

  def split_preview(n) when is_integer(n) and n > 0,
    do: %{"working" => n, "choosing" => 0, "final" => 0}

  defp power_assessment(n, _split, env_mode)
       when env_mode in ["adoption_gate", "adoption_gate_extended", "adoption_gate_deep"] do
    if is_nil(n) or n == 0 do
      %{
        tier: "adoption_gate_synthesized",
        label: "Paired-contrast synthesis",
        note:
          "Uplift Factory will synthesize paired intervene and back-off contrast cases around your baseline vs proposed Skill diff and return an adoption_gate_v1 verdict with worst-case regression disclosure."
      }
    else
      %{
        tier: "adoption_gate_paired",
        label: "Paired-contrast gate",
        note:
          "#{cases_label(n)} supplied for baseline-vs-proposed contrast evaluation; emits adopt_skill_patch, keep_current_skill, graduate_to_environment_check, or inconclusive."
      }
    end
  end

  defp power_assessment(n, _split, "synthesized_skill2env") when is_nil(n) or n == 0 do
    %{
      tier: "synthesized_pending",
      label: "Skill2Env auto-synthesis",
      note:
        "No pre-written cases required: Skill2Env will synthesize and qualify 12–16 rubric tasks (oracle = 1.0, no-op = 0.0), freeze frozen_final by SHA-256, and emit both env/initial/ and env/final/."
    }
  end

  defp power_assessment(nil, _split, _env_mode) do
    %{
      tier: "pending",
      label: "Pending archive check",
      note:
        "Attach SKILL.md with >= 3 cases (>= 12 recommended; >= 28 for powered binary McNemar) or enable Skill2Env auto-synthesis."
    }
  end

  defp power_assessment(n, split, _env_mode) when is_integer(n) and n <= @smoke_max_cases do
    split_txt = format_split(split)

    %{
      tier: "smoke_test",
      label: "Smoke-test power",
      note:
        "#{cases_label(n)}#{split_txt}: validates pipeline mechanics, but cannot confirm statistical significance. Submit >= #{@recommended_min_cases} cases (or enable Skill2Env synthesis) for a full held-out verdict."
    }
  end

  defp power_assessment(n, split, _env_mode) when is_integer(n) and n < @recommended_min_cases do
    split_txt = format_split(split)

    %{
      tier: "directional",
      label: "Directional power",
      note:
        "#{cases_label(n)}#{split_txt}: large accuracy lifts can register, while moderate lifts may read inconclusive. >= #{@recommended_min_cases} cases recommended."
    }
  end

  defp power_assessment(n, split, _env_mode) when is_integer(n) do
    split_txt = format_split(split)

    %{
      tier: "confirmatory",
      label: "Confirmatory power",
      note: "#{cases_label(n)}#{split_txt}: sized for held-out significance testing."
    }
  end

  defp cases_label(1), do: "1 case"
  defp cases_label(n), do: "#{RegentFormat.add_delimiters(Integer.to_string(n))} cases"

  defp format_split(%{"working" => w, "choosing" => c, "final" => f})
       when is_integer(w) and is_integer(c) and is_integer(f),
       do:
         " (#{RegentFormat.add_delimiters(Integer.to_string(w))} working / #{RegentFormat.add_delimiters(Integer.to_string(c))} choosing / #{RegentFormat.add_delimiters(Integer.to_string(f))} held-out)"

  defp format_split(_), do: ""

  defp split_total(%{"working" => w, "choosing" => c, "final" => f})
       when is_integer(w) and is_integer(c) and is_integer(f),
       do: w + c + f

  defp split_total(_), do: nil

  defp resolve_model_spec(preferred_model) do
    id =
      case preferred_model do
        m when is_binary(m) and m != "" -> String.trim(m)
        _ -> SkillsX402Promo.default_model_id()
      end

    checkpoint = String.downcase(id)

    case Enum.find(SkillsX402Promo.supported_models(), fn model ->
           model.id == id or String.downcase(hf_model(model)) == checkpoint
         end) do
      nil ->
        %{
          requested_id: id,
          hf_model: id,
          eval_target: id,
          label: id,
          default_effort: nil,
          evaluation_mode: "direct_open_weight",
          recommended_gpu: "L4"
        }

      entry ->
        hf_model = hf_model(entry)

        {eval_target, evaluation_mode} =
          if entry[:kind] == "frontier_target",
            do: {entry[:api_model] || entry.id, "direct_frontier_api"},
            else: {hf_model, "direct_open_weight"}

        %{
          requested_id: entry.id,
          hf_model: hf_model,
          eval_target: eval_target,
          label: entry.label,
          default_effort: entry[:default_effort],
          evaluation_mode: evaluation_mode,
          recommended_gpu: entry.recommended_gpu
        }
    end
  end

  defp hf_model(entry), do: entry[:eval_hf_model] || entry[:hf_model] || entry.id

  defp compute_model_parity(_resolved, _active, true), do: "verified"

  defp compute_model_parity(resolved, active_model, false) when is_binary(active_model) do
    if String.trim(active_model) != "" and model_strings_match?(resolved, active_model) do
      "verified"
    else
      "mismatch"
    end
  end

  defp compute_model_parity(_resolved, _active, false), do: "mismatch"

  defp compute_model_parity(_resolved, nil, _), do: "pending"
  defp compute_model_parity(_resolved, "", _), do: "pending"

  defp compute_model_parity(resolved, active_model, _) when is_binary(active_model) do
    if model_strings_match?(resolved, active_model) do
      "verified"
    else
      "mismatch"
    end
  end

  defp model_strings_match?(resolved, active_model) do
    a = String.downcase(String.trim(active_model))
    target = String.downcase(resolved.eval_target)
    hf = String.downcase(resolved.hf_model)
    req = String.downcase(resolved.requested_id)

    a in [target, hf, req] or String.contains?(a, req) or String.contains?(target, a) or
      String.contains?(hf, a)
  end

  defp estimate_tokens(text) when is_binary(text) and text != "",
    do: max(1, div(byte_size(text) + 3, 4))

  defp estimate_tokens(_), do: nil

  defp build_preflight_warnings(verifier_checks, max_len_ok, model_parity) do
    []
    |> maybe_warn(
      verifier_checks.calibration_ok == false,
      "Reference oracle calibration failed; repair the diagnostic probe before running sweeps."
    )
    |> maybe_warn(
      verifier_checks.harness_audit_ok == false,
      "Scoring harness source or prior-art audit is incomplete; verify scorer behavior before coding."
    )
    |> maybe_warn(
      max_len_ok == false,
      "SKILL.md exceeds the #{@max_safe_skill_tokens}-token prompt budget; move deterministic checks into code guards."
    )
    |> maybe_warn(
      model_parity == "mismatch",
      "Active evaluation model differs from the requested target model; confirm exact model parity before trusting gains."
    )
    |> Enum.reverse()
  end

  defp maybe_warn(list, true, msg), do: [msg | list]
  defp maybe_warn(list, false, _msg), do: list
end
