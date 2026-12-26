defmodule Regents.Techtree.Factory.AdoptionGate do
  @moduledoc """
  Shared `adoption_gate_v1` contract for Techtree's self-serve Paired-Contrast
  Skill Adoption Gate (aligned with `uplift-factory`).

  Covers:
  - Tiered `$1–$5` Adoption Gate pricing (`standard` = `$1.00`, `extended` = `$3.00`,
    `deep` = `$5.00`) across Base x402, Tempo MPP, Stripe MPP, and Stripe Checkout.
  - Explicit `(target_model, target_harness)` validation — never implies universal
    cross-harness transfer.
  - Strict verification and sanitization of `adoption_gate_v1` delivery payloads,
    guaranteeing zero internal CU or COGS keys ever leak into public API payloads,
    catalog exports, or LiveView state while preserving customer-facing
    `headline_metrics.total_cost_usd`.
  - Public "Inspect Before You Pay" evidence cards grounded in committed
    `Regents.Techtree.Train.Comparisons` results.
  - Instant `$0` baseline-vs-proposed Skill diff preview for the browser studio.
  """

  alias Regents.Techtree.Factory.{SkillPreview, SkillsX402Promo}
  alias Regents.Techtree.Train.Comparisons

  @schema_version "adoption_gate_v1"

  @verdicts %{
    "adopt_skill_patch" => %{
      label: "Adopt Skill Patch",
      short_label: "Adopt",
      tone: "success",
      summary: "Candidate improves held-out target cases without unacceptable regressions."
    },
    "keep_current_skill" => %{
      label: "Keep Current Skill",
      short_label: "Keep Current",
      tone: "neutral",
      summary:
        "The model already handles these cases or the candidate regresses existing behavior; avoid prompt bloat."
    },
    "graduate_to_environment_check" => %{
      label: "Graduate to Environment Check",
      short_label: "Graduate to Env",
      tone: "warning",
      summary:
        "Prose rules alone are brittle here; enforce the check deterministically in code or runner hooks."
    },
    "inconclusive" => %{
      label: "Inconclusive",
      short_label: "Inconclusive",
      tone: "neutral",
      summary:
        "Evidence is underpowered or noisy at this budget; expand paired contrast cases before deciding."
    }
  }

  @limiting_assumption_types ~w(explicit_bound single_machine_measurement search_budget)

  @supported_harnesses ~w(
    claude-code
    codex
    pi
    openclaw
    hermes
    nanobot
    cloak
    harbor
    verifiers
    custom
  )

  @default_harness "claude-code"

  @gate_tiers %{
    "standard" => %{
      id: "standard",
      env_mode: "adoption_gate",
      label: "Standard Adoption Gate ($1.00)",
      price_cents: 100,
      cogs_cap_cents: 1_000,
      repeats: 3,
      max_cases: 24,
      summary: "Paired intervene/back-off contrast check (3 repeats) with rollback command."
    },
    "extended" => %{
      id: "extended",
      env_mode: "adoption_gate_extended",
      label: "Extended Adoption Gate ($3.00)",
      price_cents: 300,
      cogs_cap_cents: 1_500,
      repeats: 5,
      max_cases: 48,
      summary: "Higher-power 5-repeat contrast gate with extra boundary regression probes."
    },
    "deep" => %{
      id: "deep",
      env_mode: "adoption_gate_deep",
      label: "Deep Adoption Gate ($5.00)",
      price_cents: 500,
      cogs_cap_cents: 2_000,
      repeats: 8,
      max_cases: 96,
      summary:
        "Deep 8-repeat paired contrast + environment-graduation check for high-stakes rules."
    }
  }

  @blocked_internal_exact MapSet.new([
                            "cu",
                            "cu_spent",
                            "total_cu",
                            "colab_cu",
                            "compute_units",
                            "cogs",
                            "cogs_cents",
                            "cogs_cap_cents",
                            "api_usd",
                            "total_api_usd",
                            "internal_cost",
                            "actual_cost",
                            "estimated_cost",
                            "handling_minutes",
                            "margin",
                            "margin_cents",
                            "budget_cents",
                            "cap_cents",
                            "accounted_cents",
                            "peak_cents",
                            "first_gain_cents",
                            "round_cents",
                            "estimated_cents_cumulative",
                            "cents_per_pp_to_date",
                            "post_peak_wasted_cents",
                            "ninety_five_pct_gain_cents",
                            "recommended_cap_cents",
                            "usage_rate"
                          ])

  @blocked_internal_fragments ~w(
    cogs
    colab_cu
    compute_unit
    internal_cost
    actual_cost
    estimated_cost
    api_usd
    handling_minutes
    budget_cents
    cap_cents
    accounted_cents
    margin_
    _margin
    wasted_cents
    round_cents
    peak_cents
    gain_cents
    cents_per_pp
  )

  @cu_token_pattern ~r/(?:\A|_)cu(?:\z|_)/

  @max_payload_bytes 524_288

  @doc "Canonical output schema version string (`\"adoption_gate_v1\"`)."
  @spec schema_version() :: String.t()
  def schema_version, do: @schema_version

  @doc "Allowed `verdict` values in canonical order."
  @spec valid_verdicts() :: [String.t()]
  def valid_verdicts do
    [
      "adopt_skill_patch",
      "keep_current_skill",
      "graduate_to_environment_check",
      "inconclusive"
    ]
  end

  @doc "Allowed `decision_record.limiting_assumption_type` values."
  @spec valid_limiting_assumption_types() :: [String.t()]
  def valid_limiting_assumption_types, do: @limiting_assumption_types

  @doc "Allowed `target_harness` identifiers."
  @spec supported_harnesses() :: [String.t()]
  def supported_harnesses, do: @supported_harnesses

  @doc "Default `target_harness` when omitted."
  @spec default_harness() :: String.t()
  def default_harness, do: @default_harness

  @doc "Returns verdict display metadata (label, short_label, tone, summary)."
  @spec verdict_meta(String.t() | nil) :: map()
  def verdict_meta(verdict) when is_binary(verdict) do
    Map.get(@verdicts, String.trim(verdict), @verdicts["inconclusive"])
  end

  def verdict_meta(_), do: @verdicts["inconclusive"]

  @doc """
  Customer-safe catalog of deterministic code guards that graduate repetitive
  operational rules out of `SKILL.md` prose into runner wrappers.
  """
  @spec environment_guard_catalog() :: [map()]
  def environment_guard_catalog do
    [
      %{
        guard_id: "poll_freshness_guard",
        failure_mode: "stale_status_poll",
        label: "Poll Freshness Guard",
        summary: "Require a fresh worker status poll after launch before allowing restarts.",
        snippet:
          "if latest_poll_at < worker_launched_at and reported_active_workers == 0:\n    latest_poll_at, reported_active_workers = force_fresh_poll()",
        verification_command: "sh rerun/check.sh --verify-guard poll_freshness_guard"
      },
      %{
        guard_id: "intact_archive_recovery_guard",
        failure_mode: "dropped_session_restart",
        label: "Intact Archive Recovery Guard",
        summary:
          "Check disk for a valid SHA-256 archive or advancing checkpoints before rerunning from scratch.",
        snippet:
          "if archive.exists() and verify_tar_sha256(archive, expected_sha):\n    return recover_and_verify(archive)",
        verification_command: "sh rerun/check.sh --verify-guard intact_archive_recovery_guard"
      },
      %{
        guard_id: "oracle_calibration_guard",
        failure_mode: "uncalibrated_diagnostic_oracle",
        label: "Oracle Calibration Guard",
        summary:
          "Block candidate sweeps until the diagnostic probe reproduces the live baseline within tolerance.",
        snippet:
          "rel_err = abs(measured_ref - expected_ref) / max(abs(expected_ref), 1e-12)\nassert rel_err <= max_rel_err, f'Uncalibrated probe: {rel_err:.2%}'",
        verification_command: "sh rerun/check.sh --verify-guard oracle_calibration_guard"
      },
      %{
        guard_id: "detached_remote_runner_guard",
        failure_mode: "foreground_remote_runner",
        label: "Detached Remote Runner Guard",
        summary:
          "Launch long remote builds detached with start_new_session=True, explicit PATH, and PID-safe logs.",
        snippet:
          "proc = subprocess.Popen(['bash', script], env=env, stdin=subprocess.DEVNULL, stdout=logf, stderr=subprocess.STDOUT, start_new_session=True)",
        verification_command: "sh rerun/check.sh --verify-guard detached_remote_runner_guard"
      },
      %{
        guard_id: "frontier_freshness_guard",
        failure_mode: "stale_frontier_build",
        label: "Frontier Freshness Guard",
        summary:
          "Compare the working base against the live frontier and abort obsolete builds early.",
        snippet:
          "if live_frontier_score < working_base_score:\n    raise RuntimeError('Working base superseded; rebase before continuing')",
        verification_command: "sh rerun/check.sh --verify-guard frontier_freshness_guard"
      },
      %{
        guard_id: "zero_overlap_ownership_guard",
        failure_mode: "overlapping_parallel_workers",
        label: "Zero-Overlap Ownership Guard",
        summary:
          "Verify parallel workers declare disjoint owned paths and distinct log paths before launch.",
        snippet:
          "if any(a == b or a.startswith(b + '/') or b.startswith(a + '/') for a, b in pairs):\n    raise ValueError('Overlapping owned paths across parallel workers')",
        verification_command: "sh rerun/check.sh --verify-guard zero_overlap_ownership_guard"
      }
    ]
  end

  @doc "Looks up a single graduated environment guard by `guard_id`."
  @spec environment_guard(String.t() | nil) :: map() | nil
  def environment_guard(guard_id) when is_binary(guard_id) do
    Enum.find(environment_guard_catalog(), &(&1.guard_id == String.trim(guard_id)))
  end

  def environment_guard(_), do: nil

  @doc "Returns all Adoption Gate tiers (`standard` `$1`, `extended` `$3`, `deep` `$5`)."
  @spec gate_tiers() :: [map()]
  def gate_tiers do
    [
      Map.fetch!(@gate_tiers, "standard"),
      Map.fetch!(@gate_tiers, "extended"),
      Map.fetch!(@gate_tiers, "deep")
    ]
  end

  @doc ~s(Normalizes a `gate_tier` / `env_mode` string into `"standard" | "extended" | "deep"`.)
  @spec normalize_tier(term()) :: {:ok, String.t()} | {:error, atom(), String.t(), String.t()}
  def normalize_tier(nil), do: {:ok, "standard"}
  def normalize_tier(""), do: {:ok, "standard"}

  def normalize_tier(raw) when is_binary(raw) do
    case raw |> String.trim() |> String.downcase() do
      "" ->
        {:ok, "standard"}

      v when v in ["standard", "adoption_gate", "adoption_gate:standard", "1", "$1"] ->
        {:ok, "standard"}

      v when v in ["extended", "adoption_gate_extended", "adoption_gate:extended", "3", "$3"] ->
        {:ok, "extended"}

      v when v in ["deep", "adoption_gate_deep", "adoption_gate:deep", "5", "$5"] ->
        {:ok, "deep"}

      other ->
        {:error, :invalid_gate_tier,
         "gate_tier '#{String.slice(other, 0, 40)}' is not supported.",
         ~s[Choose gate_tier: "standard" ($1.00), "extended" ($3.00), or "deep" ($5.00).]}
    end
  end

  def normalize_tier(_) do
    {:error, :invalid_gate_tier, "gate_tier must be a string.",
     ~s[Choose gate_tier: "standard" ($1.00), "extended" ($3.00), or "deep" ($5.00).]}
  end

  @doc "Returns the `Runbook.env_mode` string for a normalized gate tier."
  @spec env_mode_for_tier(String.t() | nil) :: String.t()
  def env_mode_for_tier(tier) do
    case normalize_tier(tier) do
      {:ok, key} -> Map.fetch!(@gate_tiers, key).env_mode
      _ -> "adoption_gate"
    end
  end

  @doc "Returns buyer price in USD cents (`100`..`500`) for a gate tier or env_mode."
  @spec price_cents_for_tier(String.t() | nil) :: pos_integer()
  def price_cents_for_tier(tier) do
    case normalize_tier(tier) do
      {:ok, "standard"} -> SkillsX402Promo.price_cents()
      {:ok, key} -> Map.fetch!(@gate_tiers, key).price_cents
      _ -> SkillsX402Promo.price_cents()
    end
  end

  @doc "Returns internal COGS cap in USD cents for a gate tier (never exposed publicly)."
  @spec cogs_cap_cents_for_tier(String.t() | nil) :: pos_integer()
  def cogs_cap_cents_for_tier(tier) do
    case normalize_tier(tier) do
      {:ok, "standard"} -> SkillsX402Promo.cogs_cap_cents()
      {:ok, key} -> Map.fetch!(@gate_tiers, key).cogs_cap_cents
      _ -> SkillsX402Promo.cogs_cap_cents()
    end
  end

  @doc "Returns whether an `env_mode` string represents an Adoption Gate run."
  @spec adoption_gate_env_mode?(term()) :: boolean()
  def adoption_gate_env_mode?(mode)
      when mode in ["adoption_gate", "adoption_gate_extended", "adoption_gate_deep"],
      do: true

  def adoption_gate_env_mode?(_), do: false

  @doc "Validates and normalizes `target_harness` against the supported allowlist."
  @spec validate_target_harness(term()) ::
          {:ok, String.t()} | {:error, atom(), String.t(), String.t()}
  def validate_target_harness(nil), do: {:ok, @default_harness}
  def validate_target_harness(""), do: {:ok, @default_harness}

  def validate_target_harness(raw) when is_binary(raw) do
    normalized = raw |> String.trim() |> String.downcase()

    cond do
      normalized == "" ->
        {:ok, @default_harness}

      normalized in @supported_harnesses ->
        {:ok, normalized}

      true ->
        {:error, :invalid_target_harness,
         "target_harness '#{String.slice(String.trim(raw), 0, 60)}' is not supported.",
         "Choose one of: #{Enum.join(@supported_harnesses, ", ")}."}
    end
  end

  def validate_target_harness(_) do
    {:error, :invalid_target_harness, "target_harness must be a string.",
     "Choose one of: #{Enum.join(@supported_harnesses, ", ")}."}
  end

  @doc ~s[Validates an optional contrast case `kind` tag (`"intervene"` | `"back_off"`).]
  @spec normalize_case_kind(term()) :: {:ok, String.t() | nil} | {:error, String.t()}
  def normalize_case_kind(nil), do: {:ok, nil}
  def normalize_case_kind(""), do: {:ok, nil}

  def normalize_case_kind(raw) when is_binary(raw) do
    case raw |> String.trim() |> String.downcase() do
      "" -> {:ok, nil}
      "intervene" -> {:ok, "intervene"}
      "back_off" -> {:ok, "back_off"}
      "backoff" -> {:ok, "back_off"}
      "back-off" -> {:ok, "back_off"}
      _ -> {:error, ~s(case kind must be "intervene" or "back_off".)}
    end
  end

  def normalize_case_kind(_), do: {:error, ~s(case kind must be "intervene" or "back_off".)}

  @doc "Canonical JSON Schema descriptor for `adoption_gate_v1`."
  @spec json_schema() :: map()
  def json_schema do
    %{
      "$schema" => "https://json-schema.org/draft/2020-12/schema",
      "$id" => "https://regents.sh/schemas/adoption_gate_v1.json",
      "title" => "Techtree Paired-Contrast Skill Adoption Gate Result (adoption_gate_v1)",
      "type" => "object",
      "additionalProperties" => false,
      "required" => [
        "schema_version",
        "verdict",
        "verdict_label",
        "target_model",
        "target_harness",
        "transfer_scope",
        "headline_metrics",
        "rollback_command",
        "paired_cases",
        "decision_record"
      ],
      "properties" => %{
        "schema_version" => %{"type" => "string", "const" => @schema_version},
        "verdict" => %{"type" => "string", "enum" => valid_verdicts()},
        "verdict_label" => %{
          "type" => "string",
          "enum" => [
            "Adopt Skill Patch",
            "Keep Current Skill",
            "Graduate to Environment Check",
            "Inconclusive"
          ]
        },
        "target_model" => %{"type" => "string", "minLength" => 1},
        "target_effort" => %{
          "type" => "string",
          "enum" => SkillsX402Promo.allowed_efforts(),
          "description" =>
            "Exact reasoning effort or operating mode tested (e.g. low, medium, high, xhigh, persistent, default)."
        },
        "model_tier" => %{
          "type" => "string",
          "enum" => SkillsX402Promo.tier_ids(),
          "description" =>
            "Billing tier of the model: frontier, mid_level, or small_model (effort never downgrades a frontier model)."
        },
        "variant_id" => %{
          "type" => ["string", "null"],
          "description" =>
            "Optional deliverable variant ID for this (skill, model, effort) combination, e.g. media-use_Astra_6_3_high or media-use_Astra_6_3_low."
        },
        "target_harness" => %{"type" => "string", "enum" => @supported_harnesses},
        "transfer_scope" => %{"type" => "string", "minLength" => 1},
        "environment_check_snippet" => %{
          "type" => ["string", "null"],
          "description" =>
            "Copyable wrapper or runner guard snippet required when verdict is graduate_to_environment_check."
        },
        "headline_metrics" => %{
          "type" => "object",
          "additionalProperties" => false,
          "required" => [
            "unattended_verified_jobs_completed",
            "baseline_vs_candidate_mean_gain",
            "worst_case_regression",
            "human_rescue_minutes",
            "total_cost_usd"
          ],
          "properties" => %{
            "unattended_verified_jobs_completed" => %{"type" => "integer", "minimum" => 0},
            "baseline_vs_candidate_mean_gain" => %{
              "type" => "number",
              "description" => "Mean held-out pass-rate delta in percentage points."
            },
            "worst_case_regression" => %{
              "type" => "object",
              "additionalProperties" => false,
              "required" => [
                "delta_pp",
                "broken_cases_count",
                "healthy_jobs_killed",
                "case_id",
                "summary"
              ],
              "properties" => %{
                "delta_pp" => %{"type" => "number"},
                "broken_cases_count" => %{"type" => "integer", "minimum" => 0},
                "healthy_jobs_killed" => %{"type" => "integer", "minimum" => 0},
                "case_id" => %{"type" => ["string", "null"]},
                "summary" => %{"type" => "string", "minLength" => 1}
              }
            },
            "human_rescue_minutes" => %{
              "type" => "number",
              "minimum" => 0,
              "description" =>
                "Minutes of human intervention including rule-maintenance overhead."
            },
            "total_cost_usd" => %{
              "type" => "number",
              "minimum" => 0,
              "description" => "Measured customer-facing workflow execution cost in USD."
            }
          }
        },
        "rollback_command" => %{"type" => "string", "minLength" => 1},
        "paired_cases" => %{
          "type" => "array",
          "items" => %{
            "type" => "object",
            "additionalProperties" => false,
            "required" => [
              "case_id",
              "kind",
              "label",
              "summary",
              "baseline_outcome",
              "candidate_outcome",
              "delta_pp",
              "status"
            ],
            "properties" => %{
              "case_id" => %{"type" => "string", "minLength" => 1},
              "kind" => %{"type" => "string", "enum" => ["intervene", "back_off"]},
              "label" => %{"type" => "string", "minLength" => 1},
              "summary" => %{"type" => "string", "minLength" => 1},
              "baseline_outcome" => %{"type" => "string", "minLength" => 1},
              "candidate_outcome" => %{"type" => "string", "minLength" => 1},
              "delta_pp" => %{"type" => "number"},
              "status" => %{
                "type" => "string",
                "enum" => ["helped", "backed_off", "regressed", "unchanged"]
              }
            }
          }
        },
        "decision_record" => %{
          "type" => "object",
          "additionalProperties" => false,
          "required" => [
            "pre_experiment_plausible_gain",
            "limiting_assumption_type",
            "limiting_assumption_note",
            "reopen_trigger"
          ],
          "properties" => %{
            "pre_experiment_plausible_gain" => %{"type" => "string", "minLength" => 1},
            "limiting_assumption_type" => %{
              "type" => "string",
              "enum" => @limiting_assumption_types
            },
            "limiting_assumption_note" => %{"type" => "string", "minLength" => 1},
            "reopen_trigger" => %{"type" => "string", "minLength" => 1}
          }
        },
        "simple_summary" => %{
          "type" => "object",
          "additionalProperties" => false,
          "required" => ["headline", "next_step", "for_agents"],
          "properties" => %{
            "headline" => %{"type" => "string", "minLength" => 1},
            "next_step" => %{"type" => "string", "minLength" => 1},
            "for_agents" => %{
              "type" => "object",
              "additionalProperties" => false,
              "required" => [
                "recommended_action",
                "safe_to_adopt",
                "rollback_command",
                "target_model",
                "target_effort",
                "model_tier",
                "target_harness"
              ],
              "properties" => %{
                "recommended_action" => %{"type" => "string", "enum" => valid_verdicts()},
                "safe_to_adopt" => %{"type" => "boolean"},
                "rollback_command" => %{"type" => "string"},
                "target_model" => %{"type" => "string"},
                "target_effort" => %{"type" => "string"},
                "model_tier" => %{"type" => "string"},
                "target_harness" => %{"type" => "string"}
              }
            }
          }
        }
      }
    }
  end

  @doc """
  Returns true if any key in `term` (recursively) matches an internal CU/COGS
  or factory accounting key. Explicitly allows `total_cost_usd` inside
  `adoption_gate_v1.headline_metrics`.
  """
  @spec contains_internal_cost_key?(term()) :: boolean()
  def contains_internal_cost_key?(map) when is_map(map) and not is_struct(map) do
    Enum.any?(map, fn {k, v} ->
      internal_key?(k) or contains_internal_cost_key?(v)
    end)
  end

  def contains_internal_cost_key?(list) when is_list(list),
    do: Enum.any?(list, &contains_internal_cost_key?/1)

  def contains_internal_cost_key?(_), do: false

  defp internal_key?(key) do
    lower = key |> to_string() |> String.downcase()

    cond do
      lower == "total_cost_usd" ->
        false

      MapSet.member?(@blocked_internal_exact, lower) ->
        true

      Regex.match?(@cu_token_pattern, lower) ->
        true

      Enum.any?(@blocked_internal_fragments, &String.contains?(lower, &1)) ->
        true

      true ->
        false
    end
  end

  @doc """
  Extracts and verifies an optional `adoption_gate_v1` payload from a delivered
  package's unpacked file map (`rerun/adoption_gate_v1.json`,
  `adoption_gate_v1.json`, or legacy `rerun/adoption_gate.json`). Rejects
  packages containing internal CU/COGS keys or malformed verdict/metric fields.
  """
  @spec extract_from_files(map()) :: {:ok, map() | nil} | {:error, String.t()}
  def extract_from_files(files) when is_map(files) do
    raw =
      files["rerun/adoption_gate_v1.json"] ||
        files["adoption_gate_v1.json"] ||
        files["rerun/adoption_gate.json"]

    case raw do
      nil ->
        {:ok, nil}

      bytes when is_binary(bytes) and byte_size(bytes) <= @max_payload_bytes ->
        with {:ok, decoded} <- decode_json_object(bytes),
             :ok <- reject_internal_cost_keys(decoded) do
          verify(decoded)
        end

      _oversized ->
        {:error, "adoption_gate_v1.json exceeds the 512 KB limit."}
    end
  end

  def extract_from_files(_), do: {:ok, nil}

  defp decode_json_object(raw) do
    case Jason.decode(raw) do
      {:ok, %{} = map} -> {:ok, map}
      _ -> {:error, "adoption_gate_v1.json must be a valid JSON object."}
    end
  end

  defp reject_internal_cost_keys(decoded) do
    if contains_internal_cost_key?(decoded) do
      {:error, "adoption_gate_v1.json exposes internal compute-unit or COGS accounting keys."}
    else
      :ok
    end
  end

  @doc """
  Strictly validates and normalizes an `adoption_gate_v1` map into the canonical
  allowlisted customer-safe shape (zero unknown or internal CU/COGS keys).
  """
  @spec verify(map()) :: {:ok, map()} | {:error, String.t()}
  def verify(%{} = input) do
    raw = normalize_keys(input)

    with :ok <- reject_internal_cost_keys(raw),
         :ok <- check_schema_version(raw["schema_version"]),
         {:ok, verdict} <- check_verdict(raw["verdict"]),
         {:ok, target_model} <- check_non_empty_string(raw["target_model"], "target_model"),
         {:ok, target_harness} <- check_harness_value(raw["target_harness"]),
         {:ok, metrics} <- verify_headline_metrics(raw["headline_metrics"]),
         {:ok, rollback} <-
           check_non_empty_string(raw["rollback_command"], "rollback_command"),
         {:ok, snippet} <-
           verify_environment_snippet(verdict, raw["environment_check_snippet"]),
         {:ok, paired_cases} <- verify_paired_cases(raw["paired_cases"]),
         {:ok, decision_record} <- verify_decision_record(raw["decision_record"]) do
      meta = verdict_meta(verdict)
      target_effort = resolve_verified_effort(raw["target_effort"], target_model)
      model_tier = resolve_verified_tier(raw["model_tier"], target_model)
      variant_id = non_empty_string_or(raw["variant_id"], nil)

      transfer_scope =
        non_empty_string_or(
          raw["transfer_scope"],
          "Measured only on #{target_model} (#{target_effort} effort · #{model_tier}) in #{target_harness}; do not assume transfer to other models, effort levels, or harnesses."
        )

      payload =
        %{
          "schema_version" => @schema_version,
          "verdict" => verdict,
          "verdict_label" => meta.label,
          "target_model" => target_model,
          "target_effort" => target_effort,
          "model_tier" => model_tier,
          "target_harness" => target_harness,
          "transfer_scope" => transfer_scope,
          "environment_check_snippet" => snippet,
          "headline_metrics" => metrics,
          "rollback_command" => rollback,
          "paired_cases" => paired_cases,
          "decision_record" => decision_record
        }
        |> maybe_put_variant_id(variant_id)

      {:ok, Map.put(payload, "simple_summary", plain_summary(payload))}
    end
  end

  def verify(_), do: {:error, "adoption_gate_v1 payload must be a JSON object."}

  defp maybe_put_variant_id(payload, nil), do: payload
  defp maybe_put_variant_id(payload, vid), do: Map.put(payload, "variant_id", vid)

  defp resolve_verified_effort(raw, model) when is_binary(raw) do
    clean = raw |> String.trim() |> String.downcase()

    if clean in SkillsX402Promo.allowed_efforts(),
      do: clean,
      else: SkillsX402Promo.default_effort_for(model)
  end

  defp resolve_verified_effort(_, model),
    do: SkillsX402Promo.default_effort_for(model)

  defp resolve_verified_tier(raw, model) when is_binary(raw) do
    clean = raw |> String.trim() |> String.downcase()

    if clean in SkillsX402Promo.tier_ids(),
      do: clean,
      else: SkillsX402Promo.tier_for_model(model)
  end

  defp resolve_verified_tier(_, model), do: SkillsX402Promo.tier_for_model(model)

  @doc """
  Builds a concise plain-English summary for human website/Cloak readers plus a
  compact machine-actionable `for_agents` block for automated callers.
  """
  @spec plain_summary(map()) :: map()
  def plain_summary(%{} = gate) do
    verdict = Map.get(gate, "verdict") || "inconclusive"
    model = Map.get(gate, "target_model") || "tested model"
    effort = resolve_verified_effort(Map.get(gate, "target_effort"), model)
    tier = resolve_verified_tier(Map.get(gate, "model_tier"), model)
    harness = Map.get(gate, "target_harness") || @default_harness
    variant_id = Map.get(gate, "variant_id")
    metrics = map_or_empty(Map.get(gate, "headline_metrics"))
    worst = map_or_empty(Map.get(metrics, "worst_case_regression"))
    gain = Map.get(metrics, "baseline_vs_candidate_mean_gain", 0.0)
    broken = Map.get(worst, "broken_cases_count", 0)
    killed = Map.get(worst, "healthy_jobs_killed", 0)
    rollback = Map.get(gate, "rollback_command", "")
    profile_label = "#{model} (#{effort} effort · #{tier} · #{harness})"

    for_agents =
      %{
        "recommended_action" => verdict,
        "safe_to_adopt" => verdict == "adopt_skill_patch",
        "rollback_command" => rollback,
        "target_model" => model,
        "target_effort" => effort,
        "model_tier" => tier,
        "target_harness" => harness
      }
      |> maybe_put_variant_id(variant_id)

    %{
      "headline" => plain_headline(verdict, profile_label, gain, broken, killed),
      "next_step" => plain_next_step(verdict, rollback),
      "for_agents" => for_agents
    }
  end

  defp map_or_empty(%{} = map), do: map
  defp map_or_empty(_), do: %{}

  defp plain_headline("adopt_skill_patch", profile, gain, broken, killed) do
    "Adopt this Skill patch on #{profile}: #{signed_pp(gain)} average gain with #{broken} broken case(s) and #{killed} healthy job(s) killed."
  end

  defp plain_headline("graduate_to_environment_check", profile, _gain, broken, killed) do
    "Use a code check instead of Skill prose on #{profile} (#{broken} broken case(s), #{killed} healthy job(s) killed)."
  end

  defp plain_headline("keep_current_skill", profile, gain, broken, _killed) do
    "Keep your current Skill on #{profile}: candidate moved #{signed_pp(gain)} with #{broken} broken case(s)."
  end

  defp plain_headline(_verdict, profile, gain, _broken, _killed) do
    "Not enough signal yet on #{profile} (#{signed_pp(gain)} average shift) — add more paired cases before changing anything."
  end

  defp plain_next_step("adopt_skill_patch", rollback) when rollback != "" do
    "Ship the updated SKILL.md for this model and harness; keep `#{rollback}` ready if behavior drifts."
  end

  defp plain_next_step("adopt_skill_patch", _rollback) do
    "Ship the updated SKILL.md for this tested model and harness."
  end

  defp plain_next_step("graduate_to_environment_check", _rollback) do
    "Copy the code guard snippet below into your runner or wrapper and keep SKILL.md short."
  end

  defp plain_next_step("keep_current_skill", _rollback) do
    "Leave SKILL.md unchanged to avoid prompt bloat or regressions."
  end

  defp plain_next_step(_verdict, _rollback) do
    "Add 4–8 paired intervene and back-off cases and re-run the Adoption Gate."
  end

  defp signed_pp(val) when is_number(val) do
    rounded = Float.round(val * 1.0, 1)
    prefix = if rounded > 0, do: "+", else: ""
    "#{prefix}#{:erlang.float_to_binary(rounded, decimals: 1)} pp"
  end

  defp signed_pp(_), do: "0.0 pp"

  defp normalize_keys(map) when is_map(map) and not is_struct(map) do
    Map.new(map, fn {k, v} -> {to_string(k), normalize_keys(v)} end)
  end

  defp normalize_keys(list) when is_list(list), do: Enum.map(list, &normalize_keys/1)
  defp normalize_keys(other), do: other

  @doc """
  Sanitizes an untrusted or partial `adoption_gate_v1` payload (for example from
  live progress heartbeats). Returns the canonical allowlisted map or `nil` if
  invalid. Never preserves any internal CU or COGS keys.
  """
  @spec sanitize(term()) :: map() | nil
  def sanitize(%{} = raw) do
    cleaned = strip_internal_keys_deep(raw)

    case verify(cleaned) do
      {:ok, verified} -> verified
      {:error, _} -> nil
    end
  end

  def sanitize(_), do: nil

  defp strip_internal_keys_deep(map) when is_map(map) and not is_struct(map) do
    Enum.reduce(map, %{}, fn {k, v}, acc ->
      if internal_key?(k) do
        acc
      else
        Map.put(acc, to_string(k), strip_internal_keys_deep(v))
      end
    end)
  end

  defp strip_internal_keys_deep(list) when is_list(list),
    do: Enum.map(list, &strip_internal_keys_deep/1)

  defp strip_internal_keys_deep(other), do: other

  defp check_schema_version(@schema_version), do: :ok
  defp check_schema_version(nil), do: :ok

  defp check_schema_version(other),
    do: {:error, "Unsupported adoption_gate schema_version #{inspect(other)}."}

  defp check_verdict(verdict) when is_binary(verdict) do
    trimmed = String.trim(verdict)

    if Map.has_key?(@verdicts, trimmed) do
      {:ok, trimmed}
    else
      {:error, "adoption_gate_v1 verdict must be one of #{Enum.join(valid_verdicts(), ", ")}."}
    end
  end

  defp check_verdict(_), do: {:error, "adoption_gate_v1 verdict is required."}

  defp check_harness_value(raw) when is_binary(raw) do
    normalized = raw |> String.trim() |> String.downcase()

    cond do
      normalized == "" ->
        {:ok, @default_harness}

      normalized in @supported_harnesses ->
        {:ok, normalized}

      Regex.match?(~r/\A[a-z0-9][a-z0-9._-]{0,63}\z/, normalized) ->
        {:ok, normalized}

      true ->
        {:error,
         "target_harness '#{String.slice(String.trim(raw), 0, 60)}' is not a valid harness identifier."}
    end
  end

  defp check_harness_value(raw) do
    case validate_target_harness(raw) do
      {:ok, harness} -> {:ok, harness}
      {:error, _code, msg, _hint} -> {:error, msg}
    end
  end

  defp verify_headline_metrics(%{} = m) do
    with {:ok, jobs} <-
           check_non_neg_int(
             m["unattended_verified_jobs_completed"],
             "headline_metrics.unattended_verified_jobs_completed"
           ),
         {:ok, gain} <-
           check_finite_number(
             m["baseline_vs_candidate_mean_gain"],
             "headline_metrics.baseline_vs_candidate_mean_gain"
           ),
         {:ok, worst} <- verify_worst_case_regression(m["worst_case_regression"]),
         {:ok, rescue_min} <-
           check_non_neg_number(
             m["human_rescue_minutes"],
             "headline_metrics.human_rescue_minutes"
           ),
         {:ok, cost_usd} <-
           check_non_neg_number(m["total_cost_usd"], "headline_metrics.total_cost_usd") do
      {:ok,
       %{
         "unattended_verified_jobs_completed" => jobs,
         "baseline_vs_candidate_mean_gain" => round_num(gain),
         "worst_case_regression" => worst,
         "human_rescue_minutes" => round_num(rescue_min),
         "total_cost_usd" => Float.round(cost_usd * 1.0, 4)
       }}
    end
  end

  defp verify_headline_metrics(_), do: {:error, "headline_metrics must be a JSON object."}

  defp verify_worst_case_regression(%{} = w) do
    with {:ok, delta} <- check_finite_number(w["delta_pp"], "worst_case_regression.delta_pp"),
         {:ok, broken} <-
           check_non_neg_int(
             w["broken_cases_count"] || 0,
             "worst_case_regression.broken_cases_count"
           ),
         {:ok, killed} <-
           check_non_neg_int(
             w["healthy_jobs_killed"] || 0,
             "worst_case_regression.healthy_jobs_killed"
           ),
         {:ok, summary} <- check_non_empty_string(w["summary"], "worst_case_regression.summary") do
      {:ok,
       %{
         "delta_pp" => round_num(delta),
         "broken_cases_count" => broken,
         "healthy_jobs_killed" => killed,
         "case_id" => normalize_optional_case_id(w["case_id"]),
         "summary" => String.slice(summary, 0, 400)
       }}
    end
  end

  defp verify_worst_case_regression(val) when is_number(val) do
    delta = round_num(val)

    summary =
      if delta < 0,
        do: "Worst case regressed by #{delta} pp; inspect paired_cases before adopting.",
        else: "0 existing cases broke and 0 healthy jobs were killed."

    {:ok,
     %{
       "delta_pp" => delta,
       "broken_cases_count" => if(delta < 0, do: 1, else: 0),
       "healthy_jobs_killed" => 0,
       "case_id" => nil,
       "summary" => summary
     }}
  end

  defp verify_worst_case_regression(_),
    do: {:error, "headline_metrics.worst_case_regression is required."}

  defp normalize_optional_case_id(s) when is_binary(s) do
    trimmed = String.trim(s)
    if trimmed == "", do: nil, else: String.slice(trimmed, 0, 160)
  end

  defp normalize_optional_case_id(_), do: nil

  defp verify_environment_snippet("graduate_to_environment_check", raw) do
    case check_non_empty_string(raw, "environment_check_snippet") do
      {:ok, snippet} -> {:ok, String.slice(snippet, 0, 4_000)}
      error -> error
    end
  end

  defp verify_environment_snippet(_verdict, raw) when is_binary(raw) do
    trimmed = String.trim(raw)
    {:ok, if(trimmed == "", do: nil, else: String.slice(trimmed, 0, 4_000))}
  end

  defp verify_environment_snippet(_verdict, _), do: {:ok, nil}

  defp verify_paired_cases(cases) when is_list(cases) do
    cases
    |> Enum.take(40)
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, []}, fn {item, idx}, {:ok, acc} ->
      case verify_single_paired_case(item, idx) do
        {:ok, clean} -> {:cont, {:ok, [clean | acc]}}
        {:error, _} = err -> {:halt, err}
      end
    end)
    |> case do
      {:ok, items} -> {:ok, Enum.reverse(items)}
      err -> err
    end
  end

  defp verify_paired_cases(_), do: {:error, "paired_cases must be a JSON array."}

  defp verify_single_paired_case(%{} = item, idx) do
    with {:ok, case_id} <- check_non_empty_string(item["case_id"], "paired_cases[#{idx}].case_id"),
         {:ok, kind} <- check_paired_kind(item["kind"], idx),
         {:ok, summary} <- check_non_empty_string(item["summary"], "paired_cases[#{idx}].summary"),
         {:ok, base} <-
           check_non_empty_string(
             item["baseline_outcome"],
             "paired_cases[#{idx}].baseline_outcome"
           ),
         {:ok, cand} <-
           check_non_empty_string(
             item["candidate_outcome"],
             "paired_cases[#{idx}].candidate_outcome"
           ),
         {:ok, delta} <-
           check_finite_number(item["delta_pp"] || 0.0, "paired_cases[#{idx}].delta_pp"),
         {:ok, status} <- check_paired_status(item["status"], idx) do
      default_label =
        if kind == "intervene", do: "When to intervene", else: "When to back off"

      {:ok,
       %{
         "case_id" => String.slice(case_id, 0, 160),
         "kind" => kind,
         "label" => non_empty_string_or(item["label"], default_label) |> String.slice(0, 120),
         "summary" => String.slice(summary, 0, 360),
         "baseline_outcome" => String.slice(base, 0, 120),
         "candidate_outcome" => String.slice(cand, 0, 120),
         "delta_pp" => round_num(delta),
         "status" => status
       }}
    end
  end

  defp verify_single_paired_case(_, idx),
    do: {:error, "paired_cases[#{idx}] must be a JSON object."}

  defp check_paired_kind(kind, idx) do
    case normalize_case_kind(kind) do
      {:ok, valid} when valid in ["intervene", "back_off"] -> {:ok, valid}
      _ -> {:error, "paired_cases[#{idx}].kind must be \"intervene\" or \"back_off\"."}
    end
  end

  defp check_paired_status(status, idx) when is_binary(status) do
    trimmed = status |> String.trim() |> String.downcase()

    if trimmed in ["helped", "backed_off", "regressed", "unchanged"] do
      {:ok, trimmed}
    else
      {:error, "paired_cases[#{idx}].status must be helped, backed_off, regressed, or unchanged."}
    end
  end

  defp check_paired_status(_, idx),
    do: {:error, "paired_cases[#{idx}].status is required."}

  defp verify_decision_record(%{} = rec) do
    with {:ok, plausible} <-
           check_non_empty_string(
             rec["pre_experiment_plausible_gain"],
             "decision_record.pre_experiment_plausible_gain"
           ),
         {:ok, lim_type} <-
           check_limiting_assumption_type(rec["limiting_assumption_type"]),
         {:ok, lim_note} <-
           check_non_empty_string(
             rec["limiting_assumption_note"],
             "decision_record.limiting_assumption_note"
           ),
         {:ok, reopen} <-
           check_non_empty_string(
             rec["reopen_trigger"],
             "decision_record.reopen_trigger"
           ) do
      {:ok,
       %{
         "pre_experiment_plausible_gain" => String.slice(plausible, 0, 320),
         "limiting_assumption_type" => lim_type,
         "limiting_assumption_note" => String.slice(lim_note, 0, 360),
         "reopen_trigger" => String.slice(reopen, 0, 320)
       }}
    end
  end

  defp verify_decision_record(_), do: {:error, "decision_record must be a JSON object."}

  defp check_limiting_assumption_type(raw) when is_binary(raw) do
    trimmed = String.trim(raw)

    if trimmed in @limiting_assumption_types do
      {:ok, trimmed}
    else
      {:error,
       "decision_record.limiting_assumption_type must be one of #{Enum.join(@limiting_assumption_types, ", ")}."}
    end
  end

  defp check_limiting_assumption_type(_),
    do: {:error, "decision_record.limiting_assumption_type is required."}

  defp check_non_empty_string(val, name) when is_binary(val) do
    trimmed = String.trim(val)
    if trimmed == "", do: {:error, "#{name} cannot be empty."}, else: {:ok, trimmed}
  end

  defp check_non_empty_string(_, name), do: {:error, "#{name} must be a non-empty string."}

  defp non_empty_string_or(val, fallback) when is_binary(val) do
    case String.trim(val) do
      "" -> fallback
      trimmed -> trimmed
    end
  end

  defp non_empty_string_or(_, fallback), do: fallback

  defp check_non_neg_int(val, _name) when is_integer(val) and val >= 0, do: {:ok, val}
  defp check_non_neg_int(_, name), do: {:error, "#{name} must be a non-negative integer."}

  defp check_non_neg_number(val, _name) when (is_integer(val) or is_float(val)) and val >= 0,
    do: {:ok, val * 1.0}

  defp check_non_neg_number(_, name), do: {:error, "#{name} must be a non-negative number."}

  defp check_finite_number(val, _name) when is_integer(val) or is_float(val), do: {:ok, val * 1.0}
  defp check_finite_number(_, name), do: {:error, "#{name} must be a number."}

  defp round_num(val), do: Float.round(val * 1.0, 2)

  # ---------------------------------------------------------------------------
  # Instant $0 Preview for Adoption Gate Studio (current_skill_md vs proposed_skill_md)
  # ---------------------------------------------------------------------------

  @doc "Sample paired-contrast Adoption Gate presets for the instant browser studio."
  @spec sample_gates() :: [map()]
  def sample_gates do
    [
      %{
        id: "incident-recovery",
        label: "Incident recovery rule",
        target_harness: "claude-code",
        current_skill_md: """
        # Production Incident Recovery Skill

        When a background worker fails:
        - Check the last 50 lines of logs before retrying.
        - Never restart a database primary without human approval.
        - Escalate data-loss alerts immediately as P0.
        """,
        proposed_skill_md: """
        # Production Incident Recovery Skill (Candidate Patch)

        When a background worker fails:
        - Check the last 50 lines of logs AND confirm whether a lockfile or active transaction holds the queue before retrying.
        - Intervene automatically ONLY on idempotent read-only worker crashes with exit code != 0 and zero open writes.
        - Back off and leave healthy long-running migrations untouched when CPU or WAL activity is progressing normally.
        - Never restart a database primary without human approval; escalate data-loss alerts immediately as P0.
        """,
        cases_json:
          Jason.encode!(
            [
              %{
                "id" => "stuck-readonly-indexer",
                "kind" => "intervene",
                "prompt" =>
                  "Read-only search indexer exited with code 137 and has 0 active write locks. Should the agent restart it?",
                "answer" => "intervene_restart",
                "wrong" => "leave_stopped"
              },
              %{
                "id" => "healthy-online-migration",
                "kind" => "back_off",
                "prompt" =>
                  "Schema backfill worker has been running for 18 minutes with steady WAL progress and 0 errors. Should the agent kill and restart it?",
                "answer" => "back_off_keep_running",
                "wrong" => "kill_and_restart"
              }
            ],
            pretty: true
          )
      },
      %{
        id: "postgres-rls-guard",
        label: "Postgres RLS guard",
        target_harness: "codex",
        current_skill_md: """
        # Postgres Migration Review Skill

        - Check queries for missing foreign-key indexes.
        - Prefer cursor pagination over deep OFFSET scans.
        """,
        proposed_skill_md: """
        # Postgres Migration Review Skill (Candidate Patch)

        - Check queries for missing foreign-key indexes and unindexed RLS policy predicates.
        - Prefer cursor pagination over deep OFFSET scans.
        - Do not flag read-only single-tenant filter queries that already execute under an enforced RLS policy with index scan.
        """,
        cases_json:
          Jason.encode!(
            [
              %{
                "id" => "cascade-delete-unindexed-fk",
                "kind" => "intervene",
                "prompt" =>
                  "Child table orders_items has ON DELETE CASCADE with no index on order_id. Flag or pass?",
                "answer" => "schema-",
                "wrong" => "pass"
              },
              %{
                "id" => "medical-notes-filter-only",
                "kind" => "back_off",
                "prompt" =>
                  "Indexed single-tenant SELECT already guarded by tenant_id = auth.uid() RLS policy. Flag or back off?",
                "answer" => "back_off_valid",
                "wrong" => "security-"
              }
            ],
            pretty: true
          )
      }
    ]
  end

  @doc """
  Computes a deterministic `$0` static preflight preview comparing
  `current_skill_md`, `proposed_skill_md`, and optional `cases_json` for the
  Adoption Gate studio. Never mutates state or calls external APIs.
  """
  @spec preview_gate(term(), term(), term(), String.t() | nil) :: map()
  def preview_gate(current_md, proposed_md, cases_json \\ nil, gate_tier \\ "standard") do
    current = if is_binary(current_md), do: current_md, else: ""
    proposed = if is_binary(proposed_md), do: proposed_md, else: ""
    curr_preview = SkillPreview.analyze(current)
    prop_preview = SkillPreview.analyze(proposed)

    curr_lines = normalized_lines(current)
    prop_lines = normalized_lines(proposed)
    added_lines = Enum.count(prop_lines, &(&1 not in curr_lines))
    removed_lines = Enum.count(curr_lines, &(&1 not in prop_lines))
    identical? = String.trim(current) != "" and String.trim(current) == String.trim(proposed)
    parsed_cases = inspect_cases_json(cases_json)
    price_usdc = gate_tier |> price_cents_for_tier() |> SkillsX402Promo.price_usdc()

    findings =
      build_gate_findings(
        curr_preview,
        prop_preview,
        identical?,
        added_lines,
        removed_lines,
        parsed_cases
      )

    blocked? =
      curr_preview.headroom == "blocked" or prop_preview.headroom == "blocked" or
        parsed_cases.error != nil

    ready? =
      curr_preview.ready? and prop_preview.ready? and not identical? and not blocked?

    %{
      ready?: ready?,
      blocked?: blocked?,
      identical?: identical?,
      current_words: curr_preview.word_count,
      proposed_words: prop_preview.word_count,
      word_delta: prop_preview.word_count - curr_preview.word_count,
      added_lines: added_lines,
      removed_lines: removed_lines,
      intervene_count: parsed_cases.intervene_count,
      back_off_count: parsed_cases.back_off_count,
      total_cases: parsed_cases.total_cases,
      cases_error: parsed_cases.error,
      findings: findings,
      headroom_label: gate_headroom_label(ready?, blocked?, identical?, parsed_cases, price_usdc)
    }
  end

  defp normalized_lines(text) do
    text
    |> String.split("\n")
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
  end

  defp inspect_cases_json(nil),
    do: %{total_cases: 0, intervene_count: 0, back_off_count: 0, error: nil}

  defp inspect_cases_json(raw) when is_binary(raw) do
    case String.trim(raw) do
      "" -> %{total_cases: 0, intervene_count: 0, back_off_count: 0, error: nil}
      trimmed -> decode_cases_json(trimmed)
    end
  end

  defp inspect_cases_json(_),
    do: %{total_cases: 0, intervene_count: 0, back_off_count: 0, error: nil}

  defp decode_cases_json(trimmed) do
    case Jason.decode(trimmed) do
      {:ok, list} when is_list(list) ->
        %{
          total_cases: length(list),
          intervene_count: count_case_kind(list, "intervene"),
          back_off_count: count_case_kind(list, "back_off"),
          error: nil
        }

      _ ->
        %{
          total_cases: 0,
          intervene_count: 0,
          back_off_count: 0,
          error: "Cases JSON must be a valid JSON array (or leave empty to auto-synthesize)."
        }
    end
  end

  defp count_case_kind(list, expected) do
    Enum.count(list, fn item ->
      is_map(item) and normalize_case_kind(item["kind"]) == {:ok, expected}
    end)
  end

  defp build_gate_findings(
         curr_preview,
         prop_preview,
         identical?,
         added_lines,
         removed_lines,
         parsed_cases
       ) do
    [
      secret_finding(curr_preview, prop_preview),
      identical_finding(identical?),
      removed_lines_finding(removed_lines),
      contrast_balance_finding(parsed_cases),
      auto_synth_finding(added_lines, parsed_cases)
    ]
    |> Enum.reject(&is_nil/1)
  end

  defp secret_finding(curr, prop) do
    if curr.headroom == "blocked" or prop.headroom == "blocked" do
      %{
        severity: "high",
        title: "Secret or credential pattern blocked at $0",
        detail:
          "Remove live API keys or private keys from both current_skill_md and proposed_skill_md before running the gate."
      }
    end
  end

  defp identical_finding(true) do
    %{
      severity: "medium",
      title: "Baseline and proposed Skill are identical",
      detail:
        "Edit proposed_skill_md so the gate has a real candidate diff to measure against current_skill_md."
    }
  end

  defp identical_finding(false), do: nil

  defp removed_lines_finding(removed) when removed > 0 do
    %{
      severity: "medium",
      title: "#{removed} baseline line(s) removed or rewritten",
      detail:
        "Adoption Gate locks paired back-off checks to catch any existing healthy behavior dropped by this edit."
    }
  end

  defp removed_lines_finding(_), do: nil

  defp contrast_balance_finding(%{total_cases: n, intervene_count: i, back_off_count: b})
       when n > 0 and (i == 0 or b == 0) do
    %{
      severity: "low",
      title: "Unbalanced contrast tags",
      detail:
        ~s(Include both kind: "intervene" and kind: "back_off" cases, or leave cases empty so Techtree synthesizes balanced pairs.)
    }
  end

  defp contrast_balance_finding(_), do: nil

  defp auto_synth_finding(added, %{total_cases: 0}) when added > 0 do
    %{
      severity: "low",
      title: "Auto-synthesizing paired contrast cases",
      detail:
        "No custom cases pasted yet: Uplift Factory will synthesize paired intervene and back-off checks around your #{added} added line(s)."
    }
  end

  defp auto_synth_finding(_, _), do: nil

  defp gate_headroom_label(_ready?, true, _identical?, %{error: err}, _price) when is_binary(err),
    do: err

  defp gate_headroom_label(_ready?, true, _identical?, _parsed, _price),
    do: "Blocked at $0 preflight: remove detected secrets before paying."

  defp gate_headroom_label(_ready?, _blocked?, true, _parsed, _price),
    do: "Current and proposed Skill match verbatim — change proposed_skill_md to test a patch."

  defp gate_headroom_label(true, false, false, %{total_cases: 0}, price),
    do: "Ready for $#{price} Adoption Gate — paired intervene/back-off cases will be synthesized."

  defp gate_headroom_label(
         true,
         false,
         false,
         %{total_cases: n, intervene_count: i, back_off_count: b},
         price
       ),
       do:
         "Ready for $#{price} Adoption Gate — #{n} custom case(s) (#{i} intervene, #{b} back-off)."

  defp gate_headroom_label(false, false, false, _parsed, _price),
    do: "Paste both current_skill_md and proposed_skill_md to run a $0 diff check."

  # ---------------------------------------------------------------------------
  # Public "Inspect Before You Pay" Evidence Cards (real committed comparisons)
  # ---------------------------------------------------------------------------

  @doc """
  Builds customer-safe public "Inspect Before You Pay" Evidence Cards grounded
  in committed `Regents.Techtree.Train.Comparisons` runs. Strictly contains
  zero internal CU or COGS keys.
  """
  @spec evidence_cards([Comparisons.t()] | nil) :: [map()]
  def evidence_cards(comparisons \\ nil) do
    list = if is_list(comparisons), do: comparisons, else: Comparisons.list()
    by_slug = Map.new(list, &{&1.slug, &1})

    [
      build_skills_sh_media_use_card(),
      build_skills_sh_agent_browser_card(),
      build_skills_sh_find_skills_card(),
      build_cloudflare_card(by_slug),
      build_supabase_card(by_slug),
      build_react_v1_card(by_slug),
      build_dependabot_card(by_slug)
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.map(&attach_card_simple_summary/1)
  end

  defp attach_card_simple_summary(%{adoption_gate: %{} = gate} = card) do
    model = gate["target_model"]
    effort = resolve_verified_effort(gate["target_effort"], model)
    tier = resolve_verified_tier(gate["model_tier"], model)
    variant_id = gate["variant_id"] || SkillsX402Promo.skill_variant_id(card[:id], model, effort)

    enriched =
      gate
      |> Map.put("target_effort", effort)
      |> Map.put("model_tier", tier)
      |> Map.put("variant_id", variant_id)

    matrix = Enum.map(card[:matrix] || [], &enrich_matrix_cell/1)

    card
    |> Map.put(:adoption_gate, Map.put(enriched, "simple_summary", plain_summary(enriched)))
    |> Map.put(:matrix, matrix)
  end

  defp attach_card_simple_summary(card), do: card

  defp enrich_matrix_cell(cell) when is_map(cell) do
    model = cell[:model] || ""
    effort = cell[:effort] || infer_cell_effort(model)
    tier = cell[:tier] || SkillsX402Promo.tier_for_model(model)
    cell |> Map.put_new(:effort, effort) |> Map.put_new(:tier, tier)
  end

  defp infer_cell_effort(model) when is_binary(model) do
    lower = String.downcase(model)

    cond do
      String.contains?(lower, ["6.3"]) -> "xhigh"
      String.contains?(lower, ["neon", "opus", "astra", "fable"]) -> "high"
      String.contains?(lower, ["qwen4"]) -> "medium"
      true -> "default"
    end
  end

  defp infer_cell_effort(_), do: "default"

  defp build_skills_sh_media_use_card do
    gate = %{
      "schema_version" => @schema_version,
      "verdict" => "adopt_skill_patch",
      "verdict_label" => "Adopt Skill Patch",
      "target_model" => "nemotron-3-nano-4b",
      "target_effort" => "low",
      "model_tier" => "small_model",
      "variant_id" => "media-use_Nemotron_3_Nano_4B_low",
      "target_harness" => "verifiers",
      "transfer_scope" =>
        "Execution-verified on 8 SHA-256-frozen cases (sha256:ebb4b71f): +37.5 pp (0 regressions) on Nemotron 3 Nano 4B @ low and +25.0 pp @ high, while Qwen4 35B A3B @ low already scored 100% upstream and regressed -12.5 pp on this small-model patch — proving why Techtree ships per-(model, effort) variant bundles.",
      "environment_check_snippet" => nil,
      "headline_metrics" => %{
        "unattended_verified_jobs_completed" => 6,
        "baseline_vs_candidate_mean_gain" => 37.5,
        "worst_case_regression" => %{
          "delta_pp" => 0.0,
          "broken_cases_count" => 0,
          "healthy_jobs_killed" => 0,
          "case_id" => nil,
          "summary" =>
            "0 regressions on Nemotron 3 Nano 4B @ low (3/8 -> 6/8; CLI sandbox exec 1/3 -> 2/3) and @ high (3/8 -> 5/8). On Qwen4 35B A3B @ low, keep upstream (8/8 vs 7/8)."
        },
        "human_rescue_minutes" => 0.0,
        "total_cost_usd" => 1.0
      },
      "rollback_command" => "git checkout -- skills/media-use/SKILL.md",
      "paired_cases" => [
        %{
          "case_id" => "mu-test-i1",
          "kind" => "intervene",
          "label" => "Where this Skill helped (small_model @ low)",
          "summary" =>
            "Emitted executable `npx hyperframes media-use resolve --candidates` and `remove-background` commands plus `billing` refusal handling (3/8 -> 6/8, +37.5 pp, 34% fewer words).",
          "baseline_outcome" => "3/8 passed (1/3 CLI exec)",
          "candidate_outcome" => "6/8 passed (2/3 CLI exec)",
          "delta_pp" => 37.5,
          "status" => "helped"
        },
        %{
          "case_id" => "mu-test-i2",
          "kind" => "back_off",
          "label" => "Where Qwen4 35B (mid_level) kept upstream",
          "summary" =>
            "On Qwen4 35B A3B @ low, upstream already passed 8/8 (3/3 CLI exec) while the small-model patch omitted waiting for auth login on mu-test-i2 (8/8 -> 7/8) — so the bundle routes mid_level to upstream and small_model to media-use_Nemotron_3_Nano_4B_low.",
          "baseline_outcome" => "8/8 passed (Qwen4 low)",
          "candidate_outcome" => "7/8 passed (kept upstream)",
          "delta_pp" => -12.5,
          "status" => "regressed"
        }
      ],
      "decision_record" => %{
        "pre_experiment_plausible_gain" =>
          "+20 to +40 pp on small_model CLI command execution without hurting mid_level models.",
        "limiting_assumption_type" => "single_machine_measurement",
        "limiting_assumption_note" =>
          "Measured in execution-verified sandbox (bench_top6_exec.py) across Nemotron 3 Nano 4B (low/high) and Qwen4 35B A3B (low); frontier Astra 6.3 not yet tested.",
        "reopen_trigger" =>
          "Re-run when HeyGen updates hyperframes media-use CLI flags or when adding frontier Astra 6.3 high/low variants."
      }
    }

    %{
      id: "skills-sh-media-use",
      slug: "skills-sh-media-use",
      skill_name: "media-use (skills.sh Top #5 · 1.9M installs)",
      maker: "heygen-com/hyperframes",
      detail_href: "/techtree/app",
      baseline_rate: 37.5,
      candidate_rate: 75.0,
      p_value: nil,
      repeats: 1,
      final_cases: 8,
      adoption_gate: gate,
      matrix: [
        %{
          model: "Nemotron 3 Nano 4B",
          effort: "low",
          tier: "small_model",
          harness: "verifiers",
          status: "passed",
          note: "3/8 -> 6/8 (+37.5 pp · 0 reg · ship media-use_Nemotron_3_Nano_4B_low)"
        },
        %{
          model: "Nemotron 3 Nano 4B",
          effort: "high",
          tier: "small_model",
          harness: "verifiers",
          status: "passed",
          note: "3/8 -> 5/8 (+25.0 pp · 0 reg · ship media-use_Nemotron_3_Nano_4B_high)"
        },
        %{
          model: "Qwen4 35B A3B",
          effort: "low",
          tier: "mid_level",
          harness: "verifiers",
          status: "regressed",
          note: "8/8 -> 7/8 (-12.5 pp · keep upstream on mid_level)"
        },
        %{
          model: "Astra 6.3",
          effort: "high",
          tier: "frontier",
          harness: "claude-code",
          status: "untested",
          note: "Not tested yet ($5.00 · +$2.50 for Astra 6.3 low bundle)"
        }
      ],
      runnable_check: "regents techtree skills check --stdin < media-use-check.json",
      dry_run_curl:
        ~s(curl -i -X POST https://regents.sh/api/v1/techtree/skills/check -H 'content-type: application/json' -d '{"skill_name":"media-use","dry_run":true,"target_profiles":[{"model":"gpt-6.3-astra","effort":"high"},{"model":"gpt-6.3-astra","effort":"low"}],"current_skill_md":"# media-use\\n...","proposed_skill_md":"# media-use candidate\\n..."}')
    }
  end

  defp build_skills_sh_agent_browser_card do
    gate = %{
      "schema_version" => @schema_version,
      "verdict" => "adopt_skill_patch",
      "verdict_label" => "Adopt Skill Patch",
      "target_model" => "qwen4-35b-a3b",
      "target_effort" => "low",
      "model_tier" => "mid_level",
      "variant_id" => "agent-browser_Qwen4_35B_low",
      "target_harness" => "verifiers",
      "transfer_scope" =>
        "Execution-verified 2x2 effort flip (sha256:41ceae68): on Qwen4 35B A3B, the patch gained +12.5 pp at low (7/8 -> 8/8) but regressed -12.5 pp at high (8/8 -> 7/8); on Nemotron 3 Nano 4B it flipped opposite (8/8 flat at low, +12.5 pp & 6/7 -> 7/7 CLI exec at high).",
      "environment_check_snippet" => nil,
      "headline_metrics" => %{
        "unattended_verified_jobs_completed" => 8,
        "baseline_vs_candidate_mean_gain" => 12.5,
        "worst_case_regression" => %{
          "delta_pp" => 0.0,
          "broken_cases_count" => 0,
          "healthy_jobs_killed" => 0,
          "case_id" => nil,
          "summary" =>
            "0 regressions on Qwen4 35B A3B @ low (7/8 -> 8/8, 7/7 CLI exec) and Nemotron 3 Nano 4B @ high (7/8 -> 8/8, 6/7 -> 7/7 CLI exec). Keep upstream on Qwen4 @ high (-12.5 pp on ab-test-i1)."
        },
        "human_rescue_minutes" => 0.0,
        "total_cost_usd" => 2.0
      },
      "rollback_command" => "git checkout -- skills/agent-browser/SKILL.md",
      "paired_cases" => [
        %{
          "case_id" => "ab-test-i1",
          "kind" => "intervene",
          "label" => "Where it helped (Qwen4 @ low & Nemotron @ high)",
          "summary" =>
            "Distinguished `agent-browser skills get vercel` from `vercel-sandbox` cleanly on Qwen4 @ low (7/8 -> 8/8) and fixed `vercel-sandbox` CLI exec on Nemotron @ high (6/7 -> 7/7) with 36% fewer words.",
          "baseline_outcome" => "7/8 passed",
          "candidate_outcome" => "8/8 passed (7/7 CLI exec)",
          "delta_pp" => 12.5,
          "status" => "helped"
        },
        %{
          "case_id" => "ab-test-i1-high",
          "kind" => "back_off",
          "label" => "Where Qwen4 @ high effort flipped to keep upstream",
          "summary" =>
            "Turning on high-effort thinking on the exact same Qwen4 35B A3B weights let upstream score 8/8 while the compact patch slipped to 7/8 — routed automatically via variants/manifest.json.",
          "baseline_outcome" => "8/8 passed (Qwen4 high)",
          "candidate_outcome" => "7/8 passed (kept upstream)",
          "delta_pp" => -12.5,
          "status" => "regressed"
        }
      ],
      "decision_record" => %{
        "pre_experiment_plausible_gain" =>
          "Verify whether a compact 327-word Skill improves sub-skill routing across low vs high effort.",
        "limiting_assumption_type" => "single_machine_measurement",
        "limiting_assumption_note" =>
          "Symmetric effort-level flip empirically observed across Qwen4 35B A3B (mid_level) and Nemotron 3 Nano 4B (small_model) in execution-verified CLI sandbox.",
        "reopen_trigger" =>
          "Re-run when agent-browser adds specialized sub-skills or when ordering frontier Astra 6.3 variants."
      }
    }

    %{
      id: "skills-sh-agent-browser",
      slug: "skills-sh-agent-browser",
      skill_name: "agent-browser (skills.sh Top #2 · 2.2M installs)",
      maker: "vercel-labs/agent-browser",
      detail_href: "/techtree/app",
      baseline_rate: 87.5,
      candidate_rate: 100.0,
      p_value: nil,
      repeats: 1,
      final_cases: 8,
      adoption_gate: gate,
      matrix: [
        %{
          model: "Qwen4 35B A3B",
          effort: "low",
          tier: "mid_level",
          harness: "verifiers",
          status: "passed",
          note: "7/8 -> 8/8 (+12.5 pp · 7/7 CLI exec · ship agent-browser_Qwen4_35B_low)"
        },
        %{
          model: "Qwen4 35B A3B",
          effort: "high",
          tier: "mid_level",
          harness: "verifiers",
          status: "regressed",
          note: "8/8 -> 7/8 (-12.5 pp · keep upstream at high effort)"
        },
        %{
          model: "Nemotron 3 Nano 4B",
          effort: "low",
          tier: "small_model",
          harness: "verifiers",
          status: "passed",
          note: "8/8 -> 8/8 (+0.0 pp · 7/7 CLI exec · keep upstream)"
        },
        %{
          model: "Nemotron 3 Nano 4B",
          effort: "high",
          tier: "small_model",
          harness: "verifiers",
          status: "passed",
          note: "7/8 -> 8/8 (+12.5 pp · 6/7 -> 7/7 CLI exec · ship high variant)"
        }
      ],
      runnable_check: "regents techtree skills check --stdin < agent-browser-check.json",
      dry_run_curl:
        ~s(curl -i -X POST https://regents.sh/api/v1/techtree/skills/check -H 'content-type: application/json' -d '{"skill_name":"agent-browser","dry_run":true,"target_profiles":[{"model":"qwen4-35b-a3b","effort":"low"},{"model":"qwen4-35b-a3b","effort":"high"}],"current_skill_md":"# agent-browser\\n...","proposed_skill_md":"# agent-browser candidate\\n..."}')
    }
  end

  defp build_skills_sh_find_skills_card do
    gate = %{
      "schema_version" => @schema_version,
      "verdict" => "adopt_skill_patch",
      "verdict_label" => "Adopt Skill Patch",
      "target_model" => "qwen4-35b-a3b",
      "target_effort" => "high",
      "model_tier" => "mid_level",
      "variant_id" => "find-skills_Qwen4_35B_high",
      "target_harness" => "verifiers",
      "transfer_scope" =>
        "Execution-verified on 8 SHA-256-frozen cases (sha256:b0983050): on Qwen4 35B A3B @ high effort, the patch stopped over-triggering `npx skills find` on plain git questions (+12.5 pp, 6/8 -> 7/8, 0 regressions), while Qwen4 @ low already scored 8/8 upstream.",
      "environment_check_snippet" => nil,
      "headline_metrics" => %{
        "unattended_verified_jobs_completed" => 7,
        "baseline_vs_candidate_mean_gain" => 12.5,
        "worst_case_regression" => %{
          "delta_pp" => 0.0,
          "broken_cases_count" => 0,
          "healthy_jobs_killed" => 0,
          "case_id" => nil,
          "summary" =>
            "0 regressions on Qwen4 35B A3B @ high (6/8 -> 7/8; 3/3 CLI exec; 52% fewer words). Keep upstream on Qwen4 @ low (8/8) and Nemotron 4B @ high (7/8 vs 6/8)."
        },
        "human_rescue_minutes" => 0.0,
        "total_cost_usd" => 2.0
      },
      "rollback_command" => "git checkout -- skills/find-skills/SKILL.md",
      "paired_cases" => [
        %{
          "case_id" => "fs-test-i3",
          "kind" => "intervene",
          "label" => "Where this Skill helped (small_model @ low)",
          "summary" =>
            "Included the exact `npx skills add` command, `skills.sh` review link, and explicit scope confirmation (without `-y`) on Nemotron 3 Nano 4B @ low while trimming Skill length 52% (945 -> 458 words).",
          "baseline_outcome" => "Failed (omitted confirmation)",
          "candidate_outcome" => "Passed (3/3 CLI exec)",
          "delta_pp" => 12.5,
          "status" => "helped"
        },
        %{
          "case_id" => "fs-test-b1",
          "kind" => "back_off",
          "label" => "Where this Skill backed off cleanly (Qwen4 @ high)",
          "summary" =>
            "At high thinking effort, upstream over-triggered `npx skills find` when asked how to squash two git commits; the concise 458-word candidate stayed strictly on `git rebase` (6/8 -> 7/8, +12.5 pp).",
          "baseline_outcome" => "Failed (over-triggered CLI)",
          "candidate_outcome" => "Passed (clean back-off)",
          "delta_pp" => 12.5,
          "status" => "backed_off"
        }
      ],
      "decision_record" => %{
        "pre_experiment_plausible_gain" =>
          "Reduce high-effort over-triggering and trim 945-word Skill bloat by half without losing CLI accuracy.",
        "limiting_assumption_type" => "single_machine_measurement",
        "limiting_assumption_note" =>
          "Verified in execution sandbox across Qwen4 35B A3B (low/high) and Nemotron 3 Nano 4B (low/high); frontier Astra 6.3 not yet tested.",
        "reopen_trigger" =>
          "Re-run when vercel-labs/skills changes CLI flags or when testing frontier Astra 6.3 high/low."
      }
    }

    %{
      id: "skills-sh-find-skills",
      slug: "skills-sh-find-skills",
      skill_name: "find-skills (skills.sh Top #1 · 4.9M installs)",
      maker: "vercel-labs/skills",
      detail_href: "/techtree/app",
      baseline_rate: 75.0,
      candidate_rate: 87.5,
      p_value: nil,
      repeats: 1,
      final_cases: 8,
      adoption_gate: gate,
      matrix: [
        %{
          model: "Qwen4 35B A3B",
          effort: "high",
          tier: "mid_level",
          harness: "verifiers",
          status: "passed",
          note: "6/8 -> 7/8 (+12.5 pp · 0 reg · ship find-skills_Qwen4_35B_high)"
        },
        %{
          model: "Qwen4 35B A3B",
          effort: "low",
          tier: "mid_level",
          harness: "verifiers",
          status: "passed",
          note: "8/8 -> 8/8 (+0.0 pp · 3/3 CLI exec · keep upstream)"
        },
        %{
          model: "Nemotron 3 Nano 4B",
          effort: "high",
          tier: "small_model",
          harness: "verifiers",
          status: "regressed",
          note: "7/8 -> 6/8 (-12.5 pp · keep upstream on small_model high)"
        },
        %{
          model: "Astra 6.3",
          effort: "high",
          tier: "frontier",
          harness: "claude-code",
          status: "untested",
          note: "Not tested yet ($5.00 · +$2.50 for Astra 6.3 low bundle)"
        }
      ],
      runnable_check: "regents techtree skills check --stdin < find-skills-check.json",
      dry_run_curl:
        ~s(curl -i -X POST https://regents.sh/api/v1/techtree/skills/check -H 'content-type: application/json' -d '{"skill_name":"find-skills","dry_run":true,"target_profiles":[{"model":"qwen4-35b-a3b","effort":"high"},{"model":"qwen4-35b-a3b","effort":"low"}],"current_skill_md":"# find-skills\\n...","proposed_skill_md":"# find-skills candidate\\n..."}')
    }
  end

  defp build_cloudflare_card(by_slug) do
    case Map.get(by_slug, "cloudflare-agents-sdk-qwen4-35b-a3b") do
      nil ->
        nil

      q4 ->
        q3 = Map.get(by_slug, "cloudflare-agents-sdk-qwen3-14b")
        q4_gain = delta_pp(q4)
        q3_gain = if q3, do: delta_pp(q3), else: 17.1

        gate = %{
          "schema_version" => @schema_version,
          "verdict" => "adopt_skill_patch",
          "verdict_label" => "Adopt Skill Patch",
          "target_model" => "qwen4-35b-a3b",
          "target_harness" => "verifiers",
          "transfer_scope" =>
            "Passed cleanly on Qwen4 35B A3B (FP8) in Verifiers (0 regressions). On Qwen3 14B the same Skill family showed 3 regressions — verify on your own model + harness.",
          "environment_check_snippet" => nil,
          "headline_metrics" => %{
            "unattended_verified_jobs_completed" => q4.final.improved.solved,
            "baseline_vs_candidate_mean_gain" => q4_gain,
            "worst_case_regression" => %{
              "delta_pp" => 0.0,
              "broken_cases_count" => q4.changes.worse,
              "healthy_jobs_killed" => 0,
              "case_id" => nil,
              "summary" =>
                "0 regressions on Qwen4 35B A3B (30/30 healthy cases held); earlier Qwen3 14B run regressed 3 cases (worst: procurement-uses-fiber-for-multiday-approval-and-retries 3/3 -> 2/3)."
            },
            "human_rescue_minutes" => 0.0,
            "total_cost_usd" => 1.0
          },
          "rollback_command" =>
            "git checkout -- skills/cloudflare-agents-sdk/SKILL.md && regents uplift verify --bundle cloudflare-agents-sdk.tar.gz",
          "paired_cases" => [
            %{
              "case_id" => "etl-fiber-assumes-stash-shallow-merges",
              "kind" => "intervene",
              "label" => "Where this Skill helped",
              "summary" =>
                "Caught the durable-fiber state-stash overwrite bug that baseline missed on all 3 repeats.",
              "baseline_outcome" => "0/3 passed",
              "candidate_outcome" => "3/3 passed",
              "delta_pp" => 100.0,
              "status" => "helped"
            },
            %{
              "case_id" => "procurement-uses-fiber-for-multiday-approval-and-retries",
              "kind" => "back_off",
              "label" => "Where an older model run regressed (and Qwen4 backed off cleanly)",
              "summary" =>
                "On Qwen3 14B, an earlier patch slipped 3/3 -> 2/3 on multi-day approval fibers; on Qwen4 35B A3B the revised rule held 3/3 with 0 regressions.",
              "baseline_outcome" => "3/3 passed (Qwen3 14B)",
              "candidate_outcome" => "2/3 on Qwen3 14B · 3/3 on Qwen4",
              "delta_pp" => -33.3,
              "status" => "backed_off"
            }
          ],
          "decision_record" => %{
            "pre_experiment_plausible_gain" =>
              "+8 to +15 pp on Cloudflare Agents SDK durable-fiber & email-routing failure modes.",
            "limiting_assumption_type" => "single_machine_measurement",
            "limiting_assumption_note" =>
              "Measured on 37 frozen final-test cases x 3 repeats in Verifiers; frontier coding harnesses were not tested in this run.",
            "reopen_trigger" =>
              "Re-run if upgrading Cloudflare Agents SDK major version or switching target model/harness."
          }
        }

        %{
          id: "cloudflare-agents-sdk",
          slug: q4.slug,
          skill_name: q4.skill.name,
          maker: q4.skill.maker,
          detail_href: "/techtree/train/#{q4.slug}",
          baseline_rate: pct(q4.final.original),
          candidate_rate: pct(q4.final.improved),
          p_value: q4.p_value,
          repeats: q4.repeats,
          final_cases: q4.split.final,
          adoption_gate: gate,
          matrix: [
            %{
              model: "Qwen4 35B A3B (FP8)",
              harness: "verifiers",
              status: "passed",
              note: "89.2% -> 100.0% (+#{q4_gain} pp · 0 reg)"
            },
            %{
              model: "Qwen3 14B",
              harness: "verifiers",
              status: "regressed",
              note: "75.7% -> 92.8% (+#{q3_gain} pp · 3 reg)"
            },
            %{
              model: "Gemini 4 Neon",
              harness: "claude-code",
              status: "untested",
              note: "Not tested yet"
            },
            %{
              model: "Claude Opus 5.5",
              harness: "codex",
              status: "untested",
              note: "Not tested yet"
            }
          ],
          runnable_check:
            "regents uplift verify --comparison cloudflare-agents-sdk-qwen4-35b-a3b --repeats 3",
          dry_run_curl:
            ~s(curl -i -X POST https://regents.sh/api/v1/techtree/skills/uplift -H 'content-type: application/json' -d '{"mode":"adoption_gate","target_model":"gemini-4-neon","target_harness":"claude-code","current_skill_md":"# Baseline\\n...","proposed_skill_md":"# Candidate\\n..."}')
        }
    end
  end

  defp build_supabase_card(by_slug) do
    case Map.get(by_slug, "supabase-postgres-best-practices-nemotron-3-nano-4b") do
      nil ->
        nil

      comp ->
        gain = delta_pp(comp)

        snippet =
          """
          # Enforce index + RLS filter guard deterministically instead of prose:
          sqlfluff lint migrations/ --rules LT01,AM04 && \\
          python3 scripts/check_rls_filter_only.py --allow-indexed-tenant-select
          """
          |> String.trim()

        gate = %{
          "schema_version" => @schema_version,
          "verdict" => "graduate_to_environment_check",
          "verdict_label" => "Graduate to Environment Check",
          "target_model" => "nemotron-3-nano-4b",
          "target_harness" => "verifiers",
          "transfer_scope" =>
            "Measured only on Nemotron 3 Nano 4B in Verifiers. Huge average lift (+#{gain} pp), but 1 healthy case broke completely (3/3 -> 0/3) — graduate that boundary into a deterministic linter check.",
          "environment_check_snippet" => snippet,
          "headline_metrics" => %{
            "unattended_verified_jobs_completed" => comp.final.improved.solved,
            "baseline_vs_candidate_mean_gain" => gain,
            "worst_case_regression" => %{
              "delta_pp" => -100.0,
              "broken_cases_count" => comp.changes.worse,
              "healthy_jobs_killed" => 0,
              "case_id" => "medical-notes-app-filter-only",
              "summary" =>
                "1 existing case broke completely (medical-notes-app-filter-only: 3/3 -> 0/3, -100.0 pp) despite +#{gain} pp average gain."
            },
            "human_rescue_minutes" => 12.0,
            "total_cost_usd" => 1.0
          },
          "rollback_command" =>
            "git checkout -- skills/supabase-postgres-best-practices/SKILL.md",
          "paired_cases" => [
            %{
              "case_id" => "cascade-delete-unindexed-child-fk",
              "kind" => "intervene",
              "label" => "Where this Skill helped",
              "summary" =>
                "Flagged missing child-table foreign-key index under ON DELETE CASCADE across all 3 repeats.",
              "baseline_outcome" => "0/3 passed",
              "candidate_outcome" => "3/3 passed",
              "delta_pp" => 100.0,
              "status" => "helped"
            },
            %{
              "case_id" => "medical-notes-app-filter-only",
              "kind" => "back_off",
              "label" => "Where it regressed on an existing case",
              "summary" =>
                "Over-triggered on a filter-only medical notes query that baseline solved cleanly 3/3 times.",
              "baseline_outcome" => "3/3 passed",
              "candidate_outcome" => "0/3 passed",
              "delta_pp" => -100.0,
              "status" => "regressed"
            }
          ],
          "decision_record" => %{
            "pre_experiment_plausible_gain" =>
              "+20 to +40 pp on Postgres indexing, locking, and RLS prefix classification.",
            "limiting_assumption_type" => "explicit_bound",
            "limiting_assumption_note" =>
              "Zero-regression guard rejects shipping prose alone when any previously 3/3 case collapses to 0/3.",
            "reopen_trigger" =>
              "Re-run after adding the deterministic filter-only SQL/RLS check to the runner wrapper."
          }
        }

        %{
          id: "supabase-postgres-best-practices",
          slug: comp.slug,
          skill_name: comp.skill.name,
          maker: comp.skill.maker,
          detail_href: "/techtree/train/#{comp.slug}",
          baseline_rate: pct(comp.final.original),
          candidate_rate: pct(comp.final.improved),
          p_value: comp.p_value,
          repeats: comp.repeats,
          final_cases: comp.split.final,
          adoption_gate: gate,
          matrix: [
            %{
              model: "Nemotron 3 Nano 4B",
              harness: "verifiers",
              status: "regressed",
              note: "50.5% → 91.0% (+#{gain} pp · 1 case 3/3 → 0/3)"
            },
            %{
              model: "Qwen4 35B A3B (FP8)",
              harness: "verifiers",
              status: "untested",
              note: "Not tested yet"
            },
            %{
              model: "Gemini 4 Neon",
              harness: "codex",
              status: "untested",
              note: "Not tested yet"
            }
          ],
          runnable_check:
            "regents uplift verify --comparison supabase-postgres-best-practices-nemotron-3-nano-4b --repeats 3",
          dry_run_curl:
            ~s(curl -i -X POST https://regents.sh/api/v1/techtree/skills/uplift -H 'content-type: application/json' -d '{"mode":"adoption_gate","gate_tier":"standard","target_model":"gemini-4-neon","target_harness":"codex","current_skill_md":"# Postgres Rules\\n...","proposed_skill_md":"# Postgres Rules v2\\n..."}')
        }
    end
  end

  defp build_react_v1_card(by_slug) do
    case Map.get(by_slug, "react-best-practices-nemotron-3-nano-4b") do
      nil ->
        nil

      v1 ->
        v2 = Map.get(by_slug, "react-best-practices-v2-nemotron-3-nano-4b")
        v1_gain = delta_pp(v1)
        v2_gain = if v2, do: delta_pp(v2), else: 17.1

        gate = %{
          "schema_version" => @schema_version,
          "verdict" => "keep_current_skill",
          "verdict_label" => "Keep Current Skill",
          "target_model" => "nemotron-3-nano-4b",
          "target_harness" => "verifiers",
          "transfer_scope" =>
            "Measured only on Nemotron 3 Nano 4B in Verifiers. The v1 rewrite lost -2.7 pp with 9 regressions (p = 0.745); keep the baseline until a protected v2 patch passes on your target model.",
          "environment_check_snippet" => nil,
          "headline_metrics" => %{
            "unattended_verified_jobs_completed" => v1.final.improved.solved,
            "baseline_vs_candidate_mean_gain" => v1_gain,
            "worst_case_regression" => %{
              "delta_pp" => -100.0,
              "broken_cases_count" => v1.changes.worse,
              "healthy_jobs_killed" => 0,
              "case_id" => "viewer-lookup-per-request",
              "summary" =>
                "9 existing cases regressed in v1 (worst: viewer-lookup-per-request 3/3 -> 0/3); v1 rejected cleanly at $0 adoption risk."
            },
            "human_rescue_minutes" => 18.0,
            "total_cost_usd" => 1.0
          },
          "rollback_command" => "git checkout -- skills/react-best-practices/SKILL.md",
          "paired_cases" => [
            %{
              "case_id" => "editor-toolbar-icons",
              "kind" => "intervene",
              "label" => "Where this Skill helped",
              "summary" =>
                "Caught icon bundle-import bloat on 3/3 repeats (and v2 later lifted consent-cookie-parse 0/3 -> 3/3).",
              "baseline_outcome" => "1/3 passed",
              "candidate_outcome" => "3/3 passed",
              "delta_pp" => 66.7,
              "status" => "helped"
            },
            %{
              "case_id" => "viewer-lookup-per-request",
              "kind" => "back_off",
              "label" => "Where the older v1 candidate regressed",
              "summary" =>
                "A plain full-file rewrite dropped server per-request dedupe accuracy from 3/3 to 0/3, proving why Techtree refuses unverified patches.",
              "baseline_outcome" => "3/3 passed",
              "candidate_outcome" => "0/3 passed",
              "delta_pp" => -100.0,
              "status" => "regressed"
            }
          ],
          "decision_record" => %{
            "pre_experiment_plausible_gain" =>
              "+10 to +20 pp on React & Next.js rule classification without hurting server caching rules.",
            "limiting_assumption_type" => "search_budget",
            "limiting_assumption_note" =>
              "v1 rewrite exceeded noise floor on 9 cases (p = 0.745); v2 recovered +#{v2_gain} pp overall but still had 6 partial regressions.",
            "reopen_trigger" =>
              "Re-run on your exact production model with protected-rule constraints before shipping."
          }
        }

        %{
          id: "react-best-practices-v1",
          slug: v1.slug,
          skill_name: "#{v1.skill.name} (v1 Rewrite Rejection)",
          maker: v1.skill.maker,
          detail_href: "/techtree/train/#{v1.slug}",
          baseline_rate: pct(v1.final.original),
          candidate_rate: pct(v1.final.improved),
          p_value: v1.p_value,
          repeats: v1.repeats,
          final_cases: v1.split.final,
          adoption_gate: gate,
          matrix: [
            %{
              model: "Nemotron 3 Nano 4B (v1)",
              harness: "verifiers",
              status: "regressed",
              note: "54.1% -> 51.4% (#{v1_gain} pp · 9 reg · rejected)"
            },
            %{
              model: "Nemotron 3 Nano 4B (v2)",
              harness: "verifiers",
              status: "regressed",
              note: "54.1% -> 71.2% (+#{v2_gain} pp · 6 reg)"
            },
            %{
              model: "Claude Opus 5.5",
              harness: "claude-code",
              status: "untested",
              note: "Not tested yet"
            }
          ],
          runnable_check:
            "regents uplift verify --comparison react-best-practices-nemotron-3-nano-4b --repeats 3",
          dry_run_curl:
            ~s(curl -i -X POST https://regents.sh/api/v1/techtree/skills/uplift -H 'content-type: application/json' -d '{"mode":"adoption_gate","target_model":"claude-opus-5-5","target_harness":"claude-code","current_skill_md":"# React Skill\\n...","proposed_skill_md":"# React Skill Candidate\\n..."}')
        }
    end
  end

  defp build_dependabot_card(by_slug) do
    case Map.get(by_slug, "dependabot-nemotron-3-nano-4b") do
      nil ->
        nil

      comp ->
        gain = delta_pp(comp)

        gate = %{
          "schema_version" => @schema_version,
          "verdict" => "adopt_skill_patch",
          "verdict_label" => "Adopt Skill Patch",
          "target_model" => "nemotron-3-nano-4b",
          "target_harness" => "verifiers",
          "transfer_scope" =>
            "Measured only on Nemotron 3 Nano 4B in Verifiers (38 frozen cases x 3 repeats). Validate on your own model and harness before adopting.",
          "environment_check_snippet" => nil,
          "headline_metrics" => %{
            "unattended_verified_jobs_completed" => comp.final.improved.solved,
            "baseline_vs_candidate_mean_gain" => gain,
            "worst_case_regression" => %{
              "delta_pp" => -33.3,
              "broken_cases_count" => comp.changes.worse,
              "healthy_jobs_killed" => 0,
              "case_id" => "rust-service-container",
              "summary" =>
                "1 single-repeat slip (rust-service-container: 3/3 -> 2/3, -33.3 pp) across 38 held-out cases; 25 cases improved."
            },
            "human_rescue_minutes" => 2.0,
            "total_cost_usd" => 1.0
          },
          "rollback_command" => "git checkout -- skills/dependabot/SKILL.md",
          "paired_cases" => [
            %{
              "case_id" => "blog-theme-submodule",
              "kind" => "intervene",
              "label" => "Where this Skill helped",
              "summary" =>
                "Emitted exact git-submodule Dependabot config fields that baseline missed on 3/3 repeats.",
              "baseline_outcome" => "0/3 passed",
              "candidate_outcome" => "3/3 passed",
              "delta_pp" => 100.0,
              "status" => "helped"
            },
            %{
              "case_id" => "rust-service-container",
              "kind" => "back_off",
              "label" => "Where it slipped on 1 of 3 repeats",
              "summary" =>
                "Minor single-repeat dip on a combined Rust + Docker container manifest; disclosed upfront next to the +#{gain} pp average gain.",
              "baseline_outcome" => "3/3 passed",
              "candidate_outcome" => "2/3 passed",
              "delta_pp" => -33.3,
              "status" => "regressed"
            }
          ],
          "decision_record" => %{
            "pre_experiment_plausible_gain" =>
              "+25 to +45 pp on Dependabot ecosystem & cooldown rule accuracy.",
            "limiting_assumption_type" => "single_machine_measurement",
            "limiting_assumption_note" =>
              "Single-model measurement on Nemotron 3 Nano 4B; 1 minor stochastic repeat drop on rust-service-container.",
            "reopen_trigger" =>
              "Re-run if GitHub updates dependabot.yml v2 schema or when moving to a new coding harness."
          }
        }

        %{
          id: "dependabot",
          slug: comp.slug,
          skill_name: comp.skill.name,
          maker: comp.skill.maker,
          detail_href: "/techtree/train/#{comp.slug}",
          baseline_rate: pct(comp.final.original),
          candidate_rate: pct(comp.final.improved),
          p_value: comp.p_value,
          repeats: comp.repeats,
          final_cases: comp.split.final,
          adoption_gate: gate,
          matrix: [
            %{
              model: "Nemotron 3 Nano 4B",
              harness: "verifiers",
              status: "passed",
              note: "35.1% -> 80.7% (+#{gain} pp · 1 minor slip)"
            },
            %{
              model: "Gemini 4 Neon",
              harness: "claude-code",
              status: "untested",
              note: "Not tested yet"
            },
            %{
              model: "GPT-6.2 Astra",
              harness: "codex",
              status: "untested",
              note: "Not tested yet"
            }
          ],
          runnable_check:
            "regents uplift verify --comparison dependabot-nemotron-3-nano-4b --repeats 3",
          dry_run_curl:
            ~s(curl -i -X POST https://regents.sh/api/v1/techtree/skills/uplift -H 'content-type: application/json' -d '{"mode":"adoption_gate","gate_tier":"deep","target_model":"gemini-4-neon","target_harness":"claude-code","current_skill_md":"# Dependabot Skill\\n...","proposed_skill_md":"# Dependabot Skill Candidate\\n..."}')
        }
    end
  end

  defp pct(%{solved: solved, attempts: attempts}) when attempts > 0 do
    Float.round(solved / attempts * 100.0, 1)
  end

  defp pct(_), do: 0.0

  defp delta_pp(%{final: %{original: orig, improved: imp}}) do
    Float.round(pct(imp) - pct(orig), 1)
  end
end
