defmodule RegentsWeb.Techtree.AdoptionCard do
  @moduledoc """
  A delivered Techtree project's adoption card across all six Uplift Factory
  lanes (`:skills`, `:evals`, `:environments`, `:models`, `:forecasting`, and
  `:model_climb`): short rows that tell the customer which artifact or version
  to use, what it was tested against, how to install it, what changed, its
  tradeoffs, how to roll it back, and how to re-check it.

  The project's page (`RegentsWeb.Techtree.ProjectsLive`) and the paired agent's
  answer (`RegentsWeb.Techtree.AgentAccountController.whole/1`) give the exact
  same rows, derived strictly from the project's verified verdict and manifest.
  """

  alias RegentsWeb.Techtree.Format

  # A difference this unlikely to come from chance alone is beyond chance.
  @beyond_chance 0.05

  @check "Run the command in rerun/README.md to repeat the test."

  @typedoc "One row of the card: its one-word term and its sentence."
  @type row :: %{term: String.t(), text: String.t()}

  @doc """
  The adoption card's rows, in order, for a delivered project in any of the six
  Uplift Factory lanes, and `nil` for unknown shapes.
  """
  @spec rows(map()) :: [row()] | nil
  def rows(%{line: :skills, manifest: manifest} = project) when is_map(manifest) do
    to_rows(skills_card(skills_choice(project), manifest["setup"], manifest))
  end

  def rows(%{line: :evals, verdict: verdict, manifest: manifest}) when is_map(manifest) do
    to_rows(evals_card(verdict, manifest))
  end

  def rows(%{line: :environments, verdict: verdict, manifest: manifest}) when is_map(manifest) do
    to_rows(environments_card(verdict, manifest))
  end

  def rows(%{line: :models, verdict: verdict, manifest: manifest}) when is_map(manifest) do
    to_rows(models_card(verdict, manifest))
  end

  def rows(%{line: :forecasting, verdict: verdict, manifest: manifest}) when is_map(manifest) do
    to_rows(forecasting_card(verdict, manifest))
  end

  def rows(%{line: :model_climb, verdict: verdict, manifest: manifest}) when is_map(manifest) do
    to_rows(model_climb_card(verdict, manifest))
  end

  def rows(_project), do: nil

  @doc """
  Whether a final test's p-value puts its difference beyond chance. A test
  that measured none does not.
  """
  @spec beyond_chance?(number() | nil) :: boolean()
  def beyond_chance?(p_value) when is_number(p_value), do: p_value < @beyond_chance
  def beyond_chance?(nil), do: false

  defp to_rows(entries) do
    for {term, text} <- entries,
        is_binary(text) and text != "",
        do: %{term: term, text: text}
  end

  defp skills_choice(%{
         verdict: :improved,
         manifest: %{"summary" => %{"selected" => %{"candidate" => candidate}} = summary}
       })
       when candidate != "original",
       do: {:revised, summary}

  defp skills_choice(%{
         verdict: :improved,
         manifest: %{"schema" => "uplift-package/2"} = manifest
       }) do
    if has_file_prefix?(manifest, "selected/"), do: :revised_continuous, else: :original
  end

  defp skills_choice(_project), do: :original

  defp skills_card(
         {:revised, %{"regressions" => regressions, "p_value" => p_value}},
         setup,
         manifest
       ) do
    [
      {"Version", "Use the revised Skill. It is in selected/ in the download."},
      {"Compatibility", compatibility(setup)},
      {"Install", "Replace your SKILL.md with the copy in selected/."},
      {"Changes", "Compare original/ and selected/ in the download to see each edit."},
      {"Environment", coupled_env_summary(manifest)},
      {"Tradeoffs", worse(regressions) <> chance(p_value)},
      {"Rollback", "Put back the copy in original/."},
      {"Check", @check}
    ]
  end

  defp skills_card(:revised_continuous, setup, manifest) do
    p_value = get_in(manifest, ["rerun_test", "scoring", "p_value"])

    install =
      if has_file?(manifest, "SKILL.md.patch"),
        do: "Apply SKILL.md.patch or replace your SKILL.md with the copy in selected/.",
        else: "Replace your SKILL.md with the copy in selected/."

    [
      {"Version", "Use the revised Skill. It is in selected/ in the download."},
      {"Compatibility", compatibility(setup)},
      {"Install", install},
      {"Changes", "Compare original/ and selected/ in the download to see each edit."},
      {"Environment", coupled_env_summary(manifest)},
      {"Tradeoffs", "Scored on held-out continuous tasks." <> chance(p_value)},
      {"Rollback", "Put back the copy in original/."},
      {"Check", @check}
    ]
  end

  defp skills_card(:original, setup, manifest) do
    [
      {"Version", "Keep your original Skill."},
      {"Compatibility", compatibility(setup)},
      {"Install", "Nothing to install."},
      {"Changes", "None."},
      {"Environment", coupled_env_summary(manifest)},
      {"Tradeoffs", "None. Nothing changes."},
      {"Rollback", "Nothing to undo."},
      {"Check", @check}
    ]
  end

  defp coupled_env_summary(%{"env_evolution" => %{} = env}) do
    cases = get_in(env, ["initial", "qualified_cases"])
    probes = env["regression_probes_added"] || get_in(env, ["final", "regression_probes_added"])
    sha = env["frozen_final_sha256"]

    summary =
      [
        if(is_integer(cases), do: "Initial Env (#{cases} qualified tasks)"),
        final_env_summary(probes),
        if(env["frozen_final_untouched"] == true and is_binary(sha),
          do: "frozen_final SHA-256 #{String.slice(sha, 0, 12)}… verified untouched"
        )
      ]
      |> Enum.reject(&is_nil/1)
      |> Enum.join(" · ")

    "Coupled env/initial/ → env/final/ bundled: #{summary}."
  end

  defp coupled_env_summary(_manifest), do: ""

  defp final_env_summary(probes) do
    if is_integer(probes) and probes > 0 do
      noun = if probes == 1, do: "probe", else: "probes"
      "Final Env (+#{probes} boundary regression #{noun})"
    else
      "Final Env snapshot"
    end
  end

  defp evals_card(verdict, manifest) do
    rerun = manifest["rerun_test"] || %{}
    scorer = rerun["scorer"]
    case_count = if is_list(rerun["cases"]), do: length(rerun["cases"])

    compat =
      cond do
        is_binary(scorer) and is_integer(case_count) ->
          "Scored with #{scorer} across #{Format.plural(case_count, "held-out case", "held-out cases")}."

        is_binary(scorer) ->
          "Scored with #{scorer}."

        true ->
          compatibility(manifest["setup"])
      end

    tradeoff =
      if verdict == :pass_bar_met,
        do: "Baseline met the agreed pass bar on the verified controls.",
        else: "Suite is verified and ready to gate changes; the baseline missed the pass bar."

    [
      {"Version", "Use the delivered evaluation suite in eval/."},
      {"Compatibility", compat},
      {"Install", "Install the wheel in eval/ and wire rerun/customer_test.py into your check."},
      {"Changes", "Adds verified evaluation cases and negative controls in eval/."},
      {"Tradeoffs", tradeoff},
      {"Rollback", "Keep your prior gate alongside eval/ until thresholds settle."},
      {"Check", @check}
    ]
  end

  defp environments_card(:completed, manifest) do
    rerun = manifest["rerun_test"] || %{}
    tasks = rerun["tasks"]
    bar = rerun["sound_bar"]

    compat =
      if is_number(bar),
        do: "Oracle passes and no-op fails at sound bar #{round(Format.clamp_pct(bar * 100))}%.",
        else: compatibility(manifest["setup"])

    changes =
      if is_list(tasks),
        do:
          "Adds #{Format.plural(length(tasks), "soundness-verified Harbor task", "soundness-verified Harbor tasks")} under tasks/.",
        else: "Adds soundness-verified Harbor tasks under tasks/."

    [
      {"Version", "Use the delivered environment and verified tasks in tasks/."},
      {"Compatibility", compat},
      {"Install", "Load the task directories under tasks/ into your Harbor or RL runner."},
      {"Changes", changes},
      {"Tradeoffs", "Verified against oracle and no-op; monitor reward hacking during training."},
      {"Rollback", "Disable individual task folders under tasks/ if a task drifts."},
      {"Check", "Run rerun/soundness.py or the command in rerun/README.md to repeat the test."}
    ]
  end

  defp environments_card(_diagnostic, manifest) do
    [
      {"Version", "Do not train on this environment yet; review the diagnostic report."},
      {"Compatibility", compatibility(manifest["setup"])},
      {"Install", "Nothing to deploy; inspect rerun/diagnostic-tasks/ and report.md."},
      {"Changes", "None ready for training."},
      {"Tradeoffs", "Too few tasks separated the known solution from a no-op."},
      {"Rollback", "Nothing to undo."},
      {"Check", @check}
    ]
  end

  defp models_card(:improved, manifest) do
    rerun = manifest["rerun_test"] || %{}
    compat = models_compatibility(rerun, manifest["setup"])
    p_value = get_in(rerun, ["held_out_result", "p_value"])

    install =
      if has_file?(manifest, "serve/nemoclaw_run.sh"),
        do:
          "Serve adapter/ via serve/nemoclaw_run.sh (with serve/openshell_policy.yaml) or merge via serve/merge_lora.py.",
        else: "Merge adapter/ with serve/merge_lora.py or serve directly via serve/vllm.sh."

    [
      {"Version", "Use the trained specialist adapter in adapter/."},
      {"Compatibility", compat},
      {"Install", install},
      {"Changes", "Trained LoRA adapter in adapter/ with recipe in plan/ and held-out cases."},
      {"Tradeoffs", "Keep inference prompt mode aligned." <> chance(p_value)},
      {"Rollback", "Route traffic back to the unadapted base checkpoint."},
      {"Check", "Run serve/check_prompt_mode.py and rerun/customer_test.py to repeat the test."}
    ]
  end

  defp models_card(_not_improved, manifest) do
    rerun = manifest["rerun_test"] || %{}

    [
      {"Version", "Keep your unadapted base model."},
      {"Compatibility", models_compatibility(rerun, manifest["setup"])},
      {"Install", "Nothing to deploy."},
      {"Changes", "None."},
      {"Tradeoffs", "Held-out benchmark did not establish an improvement over the base model."},
      {"Rollback", "Nothing to undo."},
      {"Check", @check}
    ]
  end

  defp forecasting_card(:improved, manifest) do
    rerun = manifest["rerun_test"] || %{}
    p_value = get_in(rerun, ["scoring", "p_value"])

    [
      {"Version", "Use the delivered forecaster in model/ and serve/."},
      {"Compatibility", "Strict-causal walk-forward split scored with CRPS."},
      {"Install", "Deploy the forecaster artifact and pipeline from model/ and serve/."},
      {"Changes", "Beats the baseline on held-out walk-forward CRPS (see data/ and report.md)."},
      {"Tradeoffs", "Re-evaluate if feed cadence or schema shifts." <> chance(p_value)},
      {"Rollback", "Switch your pipeline back to the baseline forecaster."},
      {"Check", "Run rerun/evaluate.py or the command in rerun/README.md to repeat the test."}
    ]
  end

  defp forecasting_card(_not_improved, _manifest) do
    [
      {"Version", "Keep your existing baseline forecaster."},
      {"Compatibility", "Strict-causal walk-forward split scored with CRPS."},
      {"Install", "Nothing to deploy."},
      {"Changes", "None."},
      {"Tradeoffs",
       "Walk-forward evaluation did not beat the baseline past the improvement bar."},
      {"Rollback", "Nothing to undo."},
      {"Check", @check}
    ]
  end

  defp model_climb_card(:improved, _manifest) do
    [
      {"Version", "Use the climbed model artifact verified by proof.model-climb.v1alpha1.json."},
      {"Compatibility",
       "Verified against the pinned parent baseline under signed Ed25519 proof."},
      {"Install",
       "Promote the climbed artifact in artifact/ or adapter/ after checking serve/ and proof.model-climb.v1alpha1.json."},
      {"Changes",
       "Climbed checkpoint and signed ModelUpliftReport outperforming the parent baseline."},
      {"Tradeoffs", "Review report.md limitations and paired regressions before full cutover."},
      {"Rollback", "Revert serving traffic to the pinned parent model artifact."},
      {"Check",
       "Run regents techtree proof verify on proof.model-climb.v1alpha1.json and rerun/README.md."}
    ]
  end

  defp model_climb_card(_not_improved, _manifest) do
    [
      {"Version", "Keep the pinned parent model artifact."},
      {"Compatibility", "Checked against the pinned parent baseline under signed Ed25519 proof."},
      {"Install", "Nothing to promote."},
      {"Changes", "None."},
      {"Tradeoffs", "The climb attempt did not pass the release gate over the parent baseline."},
      {"Rollback", "Nothing to undo."},
      {"Check",
       "Run regents techtree proof verify on proof.model-climb.v1alpha1.json and rerun/README.md."}
    ]
  end

  defp models_compatibility(rerun, setup) do
    revision = get_in(rerun, ["source_weights", "revision"])
    mode = rerun["inference_prompt_mode"]

    cond do
      is_binary(revision) and is_binary(mode) ->
        "Pinned to base revision #{String.slice(revision, 0, 12)} (prompt mode: #{mode})."

      is_binary(revision) ->
        "Pinned to base revision #{String.slice(revision, 0, 12)}."

      true ->
        compatibility(setup)
    end
  end

  defp has_file?(manifest, target) do
    Enum.any?(manifest["files"] || [], &(is_map(&1) and &1["path"] == target))
  end

  defp has_file_prefix?(manifest, prefix) do
    Enum.any?(
      manifest["files"] || [],
      &(is_map(&1) and is_binary(&1["path"]) and String.starts_with?(&1["path"], prefix))
    )
  end

  # A baseline diagnostic records no setup.
  defp compatibility(nil), do: nil

  defp compatibility(%{"model" => model}),
    do: "Tested with #{model}. Test again before using another model."

  defp compatibility(_), do: nil

  defp worse(0), do: "No test case got worse."
  defp worse(1), do: "1 test case got worse. See Cases."
  defp worse(cases), do: "#{Format.int(cases)} test cases got worse. See Cases."

  defp chance(p_value),
    do: if(beyond_chance?(p_value), do: "", else: " The gain could be chance.")
end
