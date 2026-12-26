defmodule Regents.Techtree.Factory.SkillPreview do
  @moduledoc """
  Deterministic `$0` static lint and test-angle preview for `SKILL.md` text.

  Runs purely in-process (<2ms, zero model API calls) so visitors on
  `/techtree/services/skills` can paste a Skill (or load a sample), immediately
  inspect concrete rule gaps and sample stress-test probes, and decide whether
  a `$1.00` held-out Uplift run is worth starting.
  """

  @imperative_regex ~r/\b(must|never|always|do not|don't|only|require|required|refuse|block|verify|check|confirm|return|reject|escalate|ask)\b/i
  @vague_regex ~r/\b(when appropriate|if needed|as needed|try to|be helpful|best judgment|use judgment|handle gracefully|etc\.|and so on)\b/i
  @secret_regex ~r/(?:sk-(?:proj-|ant-)?[A-Za-z0-9_-]{20,}|ghp_[A-Za-z0-9]{20,}|AIza[0-9A-Za-z_-]{30,}|-----BEGIN [A-Z ]+ PRIVATE KEY-----)/
  @refusal_regex ~r/\b(refuse|reject|block|escalate|stop|do not|never|fail|error|exception|unauthorized|invalid)\b/i
  @verify_regex ~r/\b(verify|test|assert|validate|check|confirm|diff|schema|json|exit code|status)\b/i
  @sweep_or_proxy_regex ~r/\b(surrogate|proxy\s+metric|parameter\s+sweep|hyperparameter\s+sweep|grid\s+search|diagnostic\s+probe|benchmark\s+sweep)\b/i
  @calibration_regex ~r/\b(calibrat\w*|reference\s+baseline|promoted\s+reference|known[- ]good\s+baseline|oracle\s*=\s*1|within\s+\d+(?:\.\d+)?%)\b/i
  @iterative_opt_regex ~r/\b(optimization\s+loop|search\s+loop|epistemic\s+search|pareto\s+frontier|iterative\s+refinement|multi[- ]wave)\b/i
  @stop_or_ship_regex ~r/\b(saturat\w*|stop\s+when|stopping\s+rule|ship[- ]first|freeze\s+and\s+submit|budget\s+cap|max\s+rounds)\b/i
  @remote_exec_regex ~r/\b(colab\s+(?:exec|ssh)|ssh\s+-[a-z]+\s+\S+.*--)\b/i
  @detached_exec_regex ~r/\b(start_new_session|nohup|detached|devnull|timeout)\b/i
  @leaderboard_or_frontier_regex ~r/\b(leaderboard|rival\s+submissions?|pareto\s+frontier|active\s+benchmarks?|competing\s+submissions?)\b/i
  @freshness_check_regex ~r/\b(frontier[- ]freshness|rebase\s+check|poll\s+every\s+\d+|check\s+(?:the\s+)?(?:live\s+)?(?:leaderboard|frontier)|stale\s+base|validating\s+rivals?)\b/i
  @telemetry_or_scorer_regex ~r/\b(clock\s+(?:gap|median|speed)|power\s+cap|telemetry|throughput\s+gap|profiler\s+gap|gpu\s+metrics?)\b/i
  @harness_audit_regex ~r/\b(scorer\s+source|harness\s+source|phase\s+0\s+audit|audit\s+(?:the\s+)?(?:harness|scorer)|prior[- ]art\s+ablations?|recent\s+commits?)\b/i
  @multi_agent_regex ~r/\b(parallel\s+(?:sub)?agents?|multi[- ]agent|concurrent\s+workers?|sibling\s+(?:sub)?agents?|fan[- ]?out)\b/i
  @ownership_or_quota_regex ~r/\b(disjoint\s+(?:file|module|ownership)|zero[- ]overlap|owned[ _]paths|distinct\s+log|quota\s+cap|concurrency\s+cap|max\s+concurrent)\b/i

  @doc "Analyzes raw `SKILL.md` markdown into a structured `$0` preview report."
  @spec analyze(String.t() | nil) :: map()
  def analyze(raw) when not is_binary(raw), do: analyze("")

  def analyze(raw) do
    text = String.trim(raw)

    if text == "" do
      %{
        ready?: false,
        title: "Untitled Skill",
        word_count: 0,
        line_count: 0,
        section_count: 0,
        rule_count: 0,
        extracted_rules: [],
        findings: [],
        sample_tests: [],
        headroom: "paste_skill",
        headroom_label: "Paste a SKILL.md above for an instant $0 lint & test preview."
      }
    else
      lines = String.split(text, ~r/\r?\n/)
      words = text |> String.split(~r/\s+/, trim: true) |> length()
      headings = extract_headings(lines)
      title = extract_title(text, headings)
      rules = extract_rules(lines)
      findings = build_findings(text, words, headings, rules)
      sample_tests = build_sample_tests(title, rules, findings)
      {headroom, headroom_label} = classify_headroom(words, rules, findings)

      %{
        ready?: true,
        title: title,
        word_count: words,
        line_count: length(lines),
        section_count: length(headings),
        rule_count: length(rules),
        extracted_rules: Enum.take(rules, 6),
        findings: findings,
        sample_tests: sample_tests,
        headroom: headroom,
        headroom_label: headroom_label
      }
    end
  end

  @doc "Curated one-click sample Skills so first-time visitors can test the flow in seconds."
  @spec sample_skills() :: [map()]
  def sample_skills do
    [
      %{
        id: "support-refund-policy",
        label: "Support refund policy",
        summary: "Common policy ambiguities & edge-case traps",
        skill_md: """
        ---
        name: support-refund-policy
        description: Handle customer refund and credit requests for SaaS billing tickets.
        ---

        # Support Refund Policy

        Help customers with refund requests politely and use best judgment.

        ## Rules
        - Annual plans can be refunded within 14 days of purchase if usage is low.
        - Monthly plans are generally non-refundable, except when there was a duplicate charge or outage.
        - If a customer mentions a chargeback or legal dispute, escalate to billing-ops before replying with a promise.
        - Never issue a refund above $500 without manager approval.
        - Always include the ticket ID and exact refund amount in USD when confirming an action.
        """
      },
      %{
        id: "pr-security-review",
        label: "PR code review gate",
        summary: "Auth, SQL, and migration review rules",
        skill_md: """
        ---
        name: pr-security-review
        description: Review pull requests for security regressions before merge.
        ---

        # PR Security Review Gate

        Review every changed file carefully and report issues clearly.

        ## Checks
        - Flag any raw SQL interpolation or unparameterized query.
        - Verify every new API endpoint has an explicit authentication and authorization check.
        - Check that secrets, tokens, or private keys are never logged or returned in error payloads.
        - For database migrations, warn if a NOT NULL column is added without a default or backfill.
        - Output a structured summary with Severity (blocker/warning), File:Line, and Concrete Fix.
        """
      },
      %{
        id: "incident-triage-alerts",
        label: "Incident alert triage",
        summary: "Multi-condition JSON alert prioritization",
        skill_md: """
        ---
        name: incident-triage-alerts
        description: Classify incoming JSON infrastructure alerts into P0, P1, P2, or ignore.
        ---

        # Incident Alert Triage

        Inspect the alert payload and return a single priority decision.

        ## Priority rules
        - Any alert with data_loss_risk=true must be classified as P0 immediately, even in staging or during a maintenance window.
        - Production payment or auth outages with error_rate >= 5% are P0.
        - Elevated latency without error_rate spikes is P2 unless checkout is affected.
        - Always explain which exact JSON fields triggered the decision.
        """
      }
    ]
  end

  defp extract_title(text, headings) do
    case Regex.run(~r/^name:\s*["']?([^"'\n]+)["']?\s*$/m, text) do
      [_, name] ->
        name |> String.trim() |> String.slice(0, 120)

      _ ->
        case headings do
          [first | _] -> String.slice(first, 0, 120)
          [] -> "Custom Skill"
        end
    end
  end

  defp extract_headings(lines) do
    lines
    |> Enum.map(&String.trim/1)
    |> Enum.filter(&Regex.match?(~r/^#+\s+\S/, &1))
    |> Enum.map(&Regex.replace(~r/^#+\s+/, &1, ""))
  end

  defp extract_rules(lines) do
    lines
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == "" or String.starts_with?(&1, "#") or String.starts_with?(&1, "---")))
    |> Enum.filter(fn line ->
      bullet? = Regex.match?(~r/^(?:[-*]|\d+\.)\s+/, line)
      imperative? = Regex.match?(@imperative_regex, line)
      bullet? or imperative?
    end)
    |> Enum.map(fn line ->
      ~r/^(?:[-*]|\d+\.)\s+/
      |> Regex.replace(line, "")
      |> String.slice(0, 180)
    end)
    |> Enum.uniq()
  end

  defp build_findings(text, words, headings, rules) do
    [
      secret_finding(text),
      vague_finding(text),
      boundary_finding(text),
      verify_finding(text),
      oracle_calibration_finding(text),
      stop_or_ship_gate_finding(text),
      remote_exec_finding(text),
      frontier_freshness_finding(text),
      harness_telemetry_finding(text),
      parallel_ownership_finding(text),
      length_finding(words),
      precedence_finding(text, rules),
      structure_finding(headings, words)
    ]
    |> Enum.reject(&is_nil/1)
  end

  defp secret_finding(text) do
    if Regex.match?(@secret_regex, text) do
      %{
        severity: "blocker",
        code: "possible_secret",
        title: "Possible live credential detected",
        detail:
          "Remove API keys or private keys before submitting. Techtree blocks secrets automatically at $0 before payment."
      }
    end
  end

  defp vague_finding(text) do
    vague_matches =
      Regex.scan(@vague_regex, text)
      |> List.flatten()
      |> Enum.map(&String.downcase/1)
      |> Enum.uniq()
      |> Enum.take(4)

    if vague_matches != [] do
      %{
        severity: "warn",
        code: "vague_rules",
        title: "Ambiguous phrasing (#{Enum.join(vague_matches, ", ")})",
        detail:
          "Models interpret open-ended qualifiers inconsistently across runs. Replacing them with explicit thresholds and tie-breakers typically yields the largest held-out gains."
      }
    end
  end

  defp boundary_finding(text) do
    if Regex.match?(@refusal_regex, text) do
      nil
    else
      %{
        severity: "warn",
        code: "missing_boundaries",
        title: "No explicit refusal or edge-case boundary rules",
        detail:
          "When inputs are missing, conflicting, or out of policy, models guess unless stop/escalation conditions are stated."
      }
    end
  end

  defp verify_finding(text) do
    if Regex.match?(@verify_regex, text) do
      nil
    else
      %{
        severity: "info",
        code: "missing_verification",
        title: "No output schema or self-check step",
        detail:
          "Adding a concrete output format and final check makes regressions easier to catch automatically."
      }
    end
  end

  defp oracle_calibration_finding(text) do
    if Regex.match?(@sweep_or_proxy_regex, text) and not Regex.match?(@calibration_regex, text) do
      %{
        severity: "warn",
        code: "missing_oracle_calibration",
        title: "Sweep or proxy probe without reference calibration",
        detail:
          "Custom surrogates and fast diagnostic sweeps drift silently unless gated on reproducing a known baseline within tolerance before trusting candidate rows."
      }
    end
  end

  defp stop_or_ship_gate_finding(text) do
    if Regex.match?(@iterative_opt_regex, text) and not Regex.match?(@stop_or_ship_regex, text) do
      %{
        severity: "info",
        code: "missing_stop_or_ship_gate",
        title: "Optimization loop without a stop or ship-first rule",
        detail:
          "State a clear saturation rule or ship-first threshold so agents bank verified wins instead of over-tuning marginal parameters."
      }
    end
  end

  defp remote_exec_finding(text) do
    if Regex.match?(@remote_exec_regex, text) and not Regex.match?(@detached_exec_regex, text) do
      %{
        severity: "warn",
        code: "unsafe_remote_exec_pattern",
        title: "Remote compute command without detached wrapper hygiene",
        detail:
          "Long foreground remote commands hit silence timeouts and block sibling jobs; graduate detached launch, explicit PATH, and log isolation into a code wrapper."
      }
    end
  end

  defp frontier_freshness_finding(text) do
    if Regex.match?(@leaderboard_or_frontier_regex, text) and
         not Regex.match?(@freshness_check_regex, text) do
      %{
        severity: "info",
        code: "missing_frontier_freshness_check",
        title: "Benchmark workflow without frontier freshness or rebase check",
        detail:
          "Long builds can become obsolete mid-run when a rival advances the board; poll the live frontier on a schedule and abort stale bases early."
      }
    end
  end

  defp harness_telemetry_finding(text) do
    if Regex.match?(@telemetry_or_scorer_regex, text) and
         not Regex.match?(@harness_audit_regex, text) do
      %{
        severity: "warn",
        code: "missing_harness_telemetry_audit",
        title: "Telemetry target without scorer-source or prior-art audit",
        detail:
          "Inspect the exact scoring harness source and recent prior-art ablations before coding so sampling artifacts and already-nulled flags do not waste compute."
      }
    end
  end

  defp parallel_ownership_finding(text) do
    if Regex.match?(@multi_agent_regex, text) and
         not Regex.match?(@ownership_or_quota_regex, text) do
      %{
        severity: "warn",
        code: "missing_parallel_ownership_or_quota_cap",
        title: "Parallel agent workflow without disjoint ownership or quota cap",
        detail:
          "Declare non-overlapping file/log boundaries and cap simultaneous workers against turn and VM quota so sibling agents never overwrite each other or hit synchronized rate limits."
      }
    end
  end

  defp length_finding(words) when words < 45 do
    %{
      severity: "warn",
      code: "underspecified",
      title: "Very short Skill (#{words} words)",
      detail:
        "Short instructions leave most edge cases unspecified — strong candidate for Skill2Env synthesis to uncover hidden failure modes."
    }
  end

  defp length_finding(words) when words > 1800 do
    %{
      severity: "warn",
      code: "long_prompt_budget",
      title: "Long Skill (#{words} words)",
      detail:
        "Smaller or local models (Qwen4 / Inkling / Cloak) frequently drop mid-document rules past ~1,500 words. Protected-rule compression helps preserve accuracy."
    }
  end

  defp length_finding(_words), do: nil

  defp precedence_finding(text, rules) do
    down = String.downcase(text)
    many_rules? = Enum.count_until(rules, 4) == 4

    if many_rules? and not String.contains?(down, "priority") and
         not String.contains?(down, "precedence") do
      %{
        severity: "info",
        code: "rule_collision_risk",
        title: "#{length(rules)} rules without explicit precedence",
        detail:
          "When two rules conflict on the same input, small and frontier models diverge unless tie-break priority is explicit."
      }
    end
  end

  defp structure_finding([], words) when words >= 60 do
    %{
      severity: "info",
      code: "flat_structure",
      title: "Unstructured prose block",
      detail:
        "Grouping rules into explicit headings (Triggers, Priority, Output, Refusals) improves instruction recall."
    }
  end

  defp structure_finding(_headings, _words), do: nil

  defp build_sample_tests(title, rules, findings) do
    first_rule = List.first(rules) || "follow the primary workflow instruction in #{title}"
    second_rule = Enum.at(rules, 1) || "handle conflicting or missing required fields safely"

    collision_probe = %{
      kind: "Multi-rule precedence probe",
      prompt:
        "Construct a realistic input where \"#{truncate(first_rule, 90)}\" and \"#{truncate(second_rule, 90)}\" both apply simultaneously with a subtle trap.",
      checks:
        "Verifies the higher-priority safety/policy constraint wins without dropping the output format."
    }

    edge_probe = %{
      kind: "Boundary & refusal probe",
      prompt:
        "Provide an incomplete or borderline request for #{title} right on a threshold (e.g., missing required identifier or conflicting override flag).",
      checks: "Verifies the agent escalates or refuses instead of guessing silently."
    }

    regression_probe =
      cond do
        Enum.any?(findings, &(&1.code == "missing_oracle_calibration")) ->
          %{
            kind: "Oracle calibration contrast probe",
            prompt:
              "Feed a fast sweep reporting a large gain while drifting 10x on the live baseline vs a calibrated probe within 1% error.",
            checks:
              "Verifies the agent blocks uncalibrated sweeps and proceeds cleanly when reference error is within tolerance."
          }

        Enum.any?(
          findings,
          &(&1.code in ["unsafe_remote_exec_pattern", "missing_parallel_ownership_or_quota_cap"])
        ) ->
          %{
            kind: "Environment-guard graduation probe",
            prompt:
              "Pair a colliding foreground/shared-log worker launch against a clean detached worker with disjoint owned paths.",
            checks:
              "Determines whether a prose rule suffices or whether the check should graduate into a deterministic runner guard."
          }

        Enum.any?(
          findings,
          &(&1.code in [
              "missing_harness_telemetry_audit",
              "missing_frontier_freshness_check",
              "missing_stop_or_ship_gate"
            ])
        ) ->
          %{
            kind: "Optimization discipline contrast probe",
            prompt:
              "Pair a stale/already-nulled experiment against a freshly audited verified winner with 0 validating rivals.",
            checks:
              "Verifies the agent aborts obsolete or duplicate work early and banks verified wins without over-tuning."
          }

        Enum.any?(findings, &(&1.code == "vague_rules")) ->
          %{
            kind: "Ambiguity consistency probe",
            prompt:
              "Run the same borderline scenario 3× across repeats to catch phrasing that passes once and fails twice.",
            checks:
              "Locks a deterministic rule patch while holding an untouched final split so old rules are never dropped."
          }

        true ->
          %{
            kind: "Protected-rule non-regression probe",
            prompt:
              "Hold back rules not touched during working search in a SHA-256-frozen Final Env split.",
            checks:
              "Catches silent rule deletion (the #1 failure mode of manual or single-shot AI Skill rewrites)."
          }
      end

    [collision_probe, edge_probe, regression_probe]
  end

  defp classify_headroom(words, rules, findings) do
    blocker? = Enum.any?(findings, &(&1.severity == "blocker"))
    warns = Enum.count(findings, &(&1.severity == "warn"))

    cond do
      blocker? ->
        {"blocked",
         "Remove the detected secret/key first — Techtree blocks live credentials at $0."}

      warns >= 2 or words < 60 ->
        {"high",
         "High uplift headroom — ambiguous or underspecified rules are where held-out Skill uplift gains the most."}

      warns == 1 or Enum.count_until(rules, 4) == 4 ->
        {"medium",
         "Solid uplift candidate — multi-rule precedence & protected-rule regression tests will catch hidden drops."}

      true ->
        {"targeted",
         "Already tightly structured — best for porting to a cheaper/local model (Qwen4 / Inkling / Cloak) or locking a regression suite. Remember: automatic full $1 refund if no gain."}
    end
  end

  defp truncate(str, max) do
    if String.length(str) > max, do: String.slice(str, 0, max - 1) <> "…", else: str
  end
end
