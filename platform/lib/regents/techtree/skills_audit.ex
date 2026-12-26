defmodule Regents.Techtree.SkillsAudit do
  @moduledoc """
  Public `skills.sh` 3-Tier Adoption Gate Audit (`techtree.skills_sh_audit.v1`).

  Reads the committed, customer-safe blind evaluation dataset generated from
  `benchmarks/skills_sh_16_3tier/unified_16x3_report.json` across Frontier
  (Claude Opus 5.5 · high), Mid-Level / Cloak (Qwen4-35B-A3B · medium), and
  Small / Mobile (Inkling-2-Mini · low), pairing every mean gain directly
  beside worst-case regression and Skill Diet code-graduation diagnostics.
  """

  @valid_sources ~w(all skills_sh regents_dogfood)
  @valid_tiers ~w(all frontier mid_level small_model)
  @valid_verdicts ~w(all adopt_skill_patch keep_current_skill graduate_to_environment_check inconclusive)

  @skills_sh_audit_path Application.app_dir(:regents, "priv/techtree/skills_sh_audit.v1.json")
  @regents_dogfood_audit_path Application.app_dir(
                                :regents,
                                "priv/techtree/regents_dogfood_audit.v1.json"
                              )
  @external_resource @skills_sh_audit_path
  @external_resource @regents_dogfood_audit_path
  @skills_sh_audit_json File.read!(@skills_sh_audit_path)
  @regents_dogfood_audit_json File.read!(@regents_dogfood_audit_path)

  @doc "Returns the raw committed skills.sh audit JSON bytes."
  @spec json!() :: binary()
  def json!, do: @skills_sh_audit_json

  @doc "Returns the raw committed Regents Dogfood audit JSON bytes."
  @spec dogfood_json!() :: binary()
  def dogfood_json!, do: @regents_dogfood_audit_json

  @doc "Returns the decoded skills.sh audit snapshot map."
  @spec snapshot() :: map()
  def snapshot, do: json!() |> Jason.decode!()

  @doc "Returns the decoded Regents Dogfood audit snapshot map."
  @spec dogfood_snapshot() :: map()
  def dogfood_snapshot, do: dogfood_json!() |> Jason.decode!()

  @doc "Returns combined skills.sh + Regents Dogfood skills tagged with `source`."
  @spec all_skills() :: [map()]
  def all_skills do
    sh =
      snapshot()
      |> Map.get("skills", [])
      |> Enum.map(&Map.put_new(&1, "source", "skills_sh"))

    dogfood =
      dogfood_snapshot()
      |> Map.get("skills", [])
      |> Enum.map(&Map.put_new(&1, "source", "regents_dogfood"))

    dogfood ++ sh
  end

  @doc "Normalizes a source filter string."
  @spec normalize_source(term()) :: String.t()
  def normalize_source(s) when s in @valid_sources, do: s
  def normalize_source(_), do: "all"

  @doc "Normalizes a tier filter string."
  @spec normalize_tier(term()) :: String.t()
  def normalize_tier(t) when t in @valid_tiers, do: t
  def normalize_tier(_), do: "all"

  @doc "Normalizes a verdict filter string."
  @spec normalize_verdict(term()) :: String.t()
  def normalize_verdict(v) when v in @valid_verdicts, do: v
  def normalize_verdict(_), do: "all"

  @doc "Filters audited Skills by source, tier, verdict, and free-text query."
  @spec filter_skills([map()], map()) :: [map()]
  def filter_skills(skills, params \\ %{}) when is_list(skills) do
    source = normalize_source(Map.get(params, "source"))
    tier = normalize_tier(Map.get(params, "tier"))
    verdict = normalize_verdict(Map.get(params, "verdict"))
    q = params |> Map.get("q", "") |> to_string() |> String.trim() |> String.downcase()

    Enum.filter(skills, fn skill ->
      matches_source?(skill, source) and
        matches_query?(skill, q) and
        matches_verdict?(skill, tier, verdict)
    end)
  end

  @doc "Renders the full public audit dataset as clean Markdown for humans and agents."
  @spec markdown!() :: String.t()
  def markdown! do
    snap = snapshot()
    dogfood = dogfood_snapshot()
    counts = snap["verdict_counts"] || %{}
    rows = Enum.map_join(snap["skills"] || [], "\n", &format_skill_row/1)
    dogfood_rows = Enum.map_join(dogfood["skills"] || [], "\n", &format_dogfood_row/1)
    findings = Enum.map_join(snap["key_findings"] || [], "\n", &"- #{&1}")

    render_markdown_document(snap, dogfood, counts, findings, rows, dogfood_rows)
  end

  defp format_dogfood_row(s) do
    cells =
      (s["tiers"] || %{})
      |> Enum.map_join("; ", fn {tkey, cell} -> "#{tkey}: #{short_cell(cell)}" end)

    "| `#{s["skills_sh_id"]}` | #{s["domain"]} | #{s["frozen_tasks"] || 0} frozen | #{cells} |"
  end

  defp format_skill_row(s) do
    f = get_in(s, ["tiers", "frontier"]) || %{}
    m = get_in(s, ["tiers", "mid_level"]) || %{}
    sm = get_in(s, ["tiers", "small_model"]) || %{}
    diet = s["skill_diet"] || %{}
    guards = Map.get(diet, "rules_graduated_to_code", 0)
    reduction = Map.get(diet, "token_reduction_pct", 0)

    "| `#{s["skills_sh_id"]}` | #{format_int(s["installs"])} | " <>
      "#{short_cell(f)} | #{short_cell(m)} | #{short_cell(sm)} | " <>
      "#{guards} guards / -#{reduction}% tok |"
  end

  defp render_markdown_document(snap, dogfood, counts, findings, rows, dogfood_rows) do
    adopt = Map.get(counts, "adopt_skill_patch", 0)
    keep = Map.get(counts, "keep_current_skill", 0)
    grad = Map.get(counts, "graduate_to_environment_check", 0)
    inc = Map.get(counts, "inconclusive", 0)

    """
    # Techtree Public `skills.sh` & Regents Dogfood Adoption Gate Audit (`#{snap["schema_version"]}`)

    - **Skills audited (`skills.sh`):** #{snap["skills_audited"]} real high-install `skills.sh` Skills (#{format_int(snap["cumulative_skills_sh_installs"])} cumulative installs)
    - **Regents Dogfood skills & evals:** #{dogfood["skills_audited"] || 0} internal Regents Skills/evals (#{dogfood["total_tier_verdict_cells"] || 0} empirically measured `(model, effort)` cells)
    - **Measured `skills.sh` cells:** #{snap["total_tier_verdict_cells"]} `(skill, model_tier, effort)` verdicts across `#{snap["total_blind_tier_task_evals"]}` blind held-out task runs (`#{snap["frozen_final_tasks_per_tier"]}` frozen final tasks per tier)
    - **Verdict mix (`skills.sh`):** #{adopt} Adopt Skill Patch · #{keep} Keep Current Skill · #{grad} Graduate to Environment Check · #{inc} Inconclusive
    - **Transfer policy:** `#{snap["extrapolation_policy"]}` — every cell reports its exact tested `(target_model, target_effort, harness)` and pairs mean gain with worst-case regression.

    ## Key Findings

    #{findings}

    ## Regents Dogfood Matrix (Our Own Skills & Evals)

    | Skill / Eval | Domain | Frozen Suite | Measured Tier Results |
    | --- | --- | ---: | --- |
    #{dogfood_rows}

    ## 3-Tier `skills.sh` Audit Matrix

    | Skill (`skills.sh`) | Installs | Frontier (Opus 5.5 · high) | Mid-Level / Cloak (Qwen4-35B · med) | Small / Mobile (Inkling-2-Mini · low) | Skill Diet Preview |
    | --- | ---: | --- | --- | --- | --- |
    #{rows}

    ## Run This Gate On Your Own Skill

    - **Paired-Contrast Adoption Gate (`$1–$5`):** `POST https://regents.sh/api/v1/techtree/skills/check` or visit `https://regents.sh/techtree/services/skills?mode=adoption_gate`
    - **Skill Diet & Code-Graduation (`skill-diet-v1`):** splits bloated `SKILL.md` / `AGENTS.md` files into runnable wrapper guards, pruned dead prose, and compact judgment rules.
    - **Unified Cloak/Mobile Speed + Domain Model Pack (`cloak-model-pack-v1`):** pairs top-K KL / MOPD domain uplift with an architecture-aware lossless speculative drafter.
    """
  end

  defp matches_source?(_skill, "all"), do: true
  defp matches_source?(skill, source), do: Map.get(skill, "source", "skills_sh") == source

  defp matches_query?(_skill, ""), do: true

  defp matches_query?(skill, q) do
    haystack =
      [skill["slug"], skill["skills_sh_id"], skill["domain"], skill["category"]]
      |> Enum.map_join(" ", &to_string/1)
      |> String.downcase()

    String.contains?(haystack, q)
  end

  defp matches_verdict?(_skill, _tier, "all"), do: true

  defp matches_verdict?(skill, "all", verdict) do
    tiers = skill["tiers"] || %{}
    Enum.any?(Map.values(tiers), &(Map.get(&1, "verdict") == verdict))
  end

  defp matches_verdict?(skill, tier, verdict) do
    get_in(skill, ["tiers", tier, "verdict"]) == verdict
  end

  defp short_cell(cell) do
    v = short_verdict(cell["verdict"])
    gain = format_signed(cell["mean_gain_pp"])
    worst = format_signed(cell["worst_case_regression_pp"])
    "#{v} (#{gain} pp / worst #{worst} pp)"
  end

  defp short_verdict("adopt_skill_patch"), do: "Adopt"
  defp short_verdict("keep_current_skill"), do: "Keep"
  defp short_verdict("graduate_to_environment_check"), do: "Graduate"
  defp short_verdict(_), do: "Inconclusive"

  defp format_signed(val) when is_number(val) and val > 0, do: "+#{Float.round(val * 1.0, 1)}"
  defp format_signed(val) when is_number(val), do: "#{Float.round(val * 1.0, 1)}"
  defp format_signed(_), do: "0.0"

  defp format_int(n) when is_integer(n) do
    n
    |> Integer.to_string()
    |> String.reverse()
    |> String.replace(~r/(\d{3})(?=\d)/, "\\1,")
    |> String.reverse()
  end

  defp format_int(_), do: "0"
end
