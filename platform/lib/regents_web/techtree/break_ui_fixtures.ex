defmodule RegentsWeb.Techtree.BreakUiFixtures do
  @moduledoc """
  Dev-only worst-case, empty, single-item, and 1,000-row fixtures for Techtree
  LiveViews under `/break-ui` (`?data=worst|empty|one|huge`).

  Only invoked when `RegentsWeb.Showcase.BreakUi.enabled?()` is `true` and the
  active mode is not `:demo`. Production builds and `:demo` mode never touch
  these builders.
  """

  alias Phoenix.LiveView.AsyncResult
  alias Regents.Account.AccessContext
  alias Regents.Techtree.Experiments
  alias Regents.Techtree.Factory.{AdoptionGate, Order, Runbook, SkillDiff, SkillPreflight}
  alias Regents.Techtree.Network.{Assessment, ResultFilters}
  alias Regents.Techtree.PostMath.Registry
  alias RegentsWeb.Account.Identity
  alias RegentsWeb.{PublicDocuments, Read}
  alias RegentsWeb.Showcase.BreakUi
  alias RegentsWeb.Techtree.Components.UpliftProcess
  alias RegentsWeb.Techtree.Services

  @sha_a String.duplicate("a1b2c3d4", 8)
  @sha_b String.duplicate("9f8e7d6c", 8)
  @tx_hash "0x" <> String.duplicate("deadbeef", 8)
  @wallet_a "0x1111111111111111111111111111111111111111"
  @wallet_b "0x2222222222222222222222222222222222222222"
  @wallet_treasury "0x3333333333333333333333333333333333333333"

  @spec resolve_mode(map(), Phoenix.LiveView.Socket.t()) ::
          :demo | :worst | :empty | :one | :huge
  def resolve_mode(params, socket) do
    if BreakUi.enabled?() do
      if is_map(params) and Map.has_key?(params, "data") do
        BreakUi.mode(params)
      else
        socket.assigns[:break_ui_mode] || :demo
      end
    else
      :demo
    end
  end

  @spec dev_access_context(Phoenix.LiveView.Socket.t()) :: AccessContext.t()
  def dev_access_context(socket) do
    existing = socket.assigns[:access_context]

    if Identity.authenticated?(existing) do
      existing
    else
      AccessContext.human(%{id: 0, wallet_address: nil, wallet_addresses: []})
    end
  end

  # ---------------------------------------------------------------------------
  # 1. HomeLive (`/techtree/app`)
  # ---------------------------------------------------------------------------

  @spec home_assigns(:worst | :empty | :one | :huge) :: map()
  def home_assigns(:empty) do
    %{
      comparisons: [],
      adoption_gate_cards: [],
      uplift_targets: UpliftProcess.home_targets([]),
      uplift_model: UpliftProcess.resolve_home_model(nil, []),
      makers: [],
      other_services: []
    }
  end

  def home_assigns(:one) do
    comps = [build_comparison(:one, 1)]
    makers = [build_maker(:one)]

    %{
      comparisons: comps,
      adoption_gate_cards: [build_adoption_gate_card(:one, 1)],
      uplift_targets: UpliftProcess.home_targets(comps),
      uplift_model: UpliftProcess.resolve_home_model(nil, comps),
      makers: makers,
      services: Enum.take(Services.all(), 1),
      other_services: Enum.take(Services.others(), 1)
    }
  end

  def home_assigns(:worst) do
    cat = BreakUi.catalog()
    comps = worst_comparisons()

    stressed_services =
      Services.all()
      |> Enum.with_index()
      |> Enum.map(fn {svc, idx} ->
        extra_tools =
          Enum.map(cat.many_tags, fn tag ->
            %{
              name: "#{tag}-#{cat.german_compound}",
              maker: cat.long_name,
              href: cat.long_url,
              status: Enum.at([:delivered, :tested, :planned], rem(idx, 3)),
              line: cat.long_paragraph,
              job: cat.xss_literal
            }
          end)

        case idx do
          0 ->
            %{
              svc
              | name: "#{svc.name} · #{cat.german_compound} · #{cat.vietnamese_name}",
                promise: "#{cat.xss_literal} #{cat.long_paragraph}",
                tools: svc.tools ++ extra_tools
            }

          1 ->
            %{
              svc
              | name: "#{cat.rtl_name} / #{cat.cjk_name} / #{cat.zwj_name}",
                promise: cat.french_label <> " — " <> cat.long_url
            }

          _ ->
            svc
        end
      end)

    stressed_others =
      Services.others()
      |> Enum.with_index()
      |> Enum.map(fn {svc, idx} ->
        if idx == 0 do
          %{
            svc
            | name: "#{svc.name} — #{cat.suffix_name}",
              promise: "#{cat.long_role} · #{cat.long_email}"
          }
        else
          svc
        end
      end)

    %{
      title: "#{cat.german_compound}: #{cat.french_label} (#{cat.xss_literal})",
      promise: cat.long_paragraph,
      pilot_highlights: [
        {cat.german_compound, "#{cat.xss_literal} · #{cat.long_url}"},
        {"#{cat.vietnamese_name} · #{cat.rtl_name}", cat.long_paragraph},
        {cat.zwj_name, "Budget cap $12,345,678.90 · 142% lift · -3% delta · #{cat.long_email}"}
      ],
      services: stressed_services,
      other_services: stressed_others,
      comparisons: comps,
      adoption_gate_cards: worst_adoption_gate_cards(),
      uplift_targets: UpliftProcess.home_targets(comps),
      uplift_model: UpliftProcess.resolve_home_model(nil, comps),
      makers: worst_makers(),
      closing: "#{cat.long_paragraph} Contact #{cat.long_email} or #{cat.long_url}"
    }
  end

  def home_assigns(:huge) do
    comps = Enum.map(1..1_000, &build_comparison(:huge, &1))

    %{
      comparisons: comps,
      adoption_gate_cards: Enum.map(1..12, &build_adoption_gate_card(:huge, &1)),
      uplift_targets: UpliftProcess.home_targets(Enum.take(comps, 20)),
      uplift_model: UpliftProcess.resolve_home_model(nil, comps),
      makers: worst_makers()
    }
  end

  @doc "Dev-only `/break-ui` fixtures for `/techtree` (`MarketingProductLive`)."
  @spec marketing_techtree_assigns(:worst | :empty | :one | :huge) :: map()
  def marketing_techtree_assigns(:empty), do: %{adoption_gate_cards: []}

  def marketing_techtree_assigns(:one),
    do: %{adoption_gate_cards: [build_adoption_gate_card(:one, 1)]}

  def marketing_techtree_assigns(:worst), do: %{adoption_gate_cards: worst_adoption_gate_cards()}

  def marketing_techtree_assigns(:huge) do
    %{adoption_gate_cards: Enum.map(1..12, &build_adoption_gate_card(:huge, &1))}
  end

  defp worst_adoption_gate_cards do
    cat = BreakUi.catalog()

    [
      %{
        id: "worst-graduate",
        slug: "worst-graduate",
        skill_name: "#{cat.german_compound} · #{cat.rtl_name} · #{cat.xss_literal}",
        maker: "#{cat.long_name} (#{cat.vietnamese_name})",
        detail_href: cat.long_url,
        baseline_rate: 50.5,
        candidate_rate: 91.0,
        p_value: 0.00001,
        repeats: 99,
        final_cases: 1234,
        adoption_gate: %{
          "schema_version" => AdoptionGate.schema_version(),
          "verdict" => "graduate_to_environment_check",
          "verdict_label" => "Graduate to Environment Check",
          "target_model" => "gemini-4-neon",
          "target_harness" => "claude-code",
          "transfer_scope" => "#{cat.long_paragraph} #{cat.long_url}",
          "environment_check_snippet" =>
            "python3 scripts/check_guard.py --strict --target=#{cat.german_compound} --url=#{cat.long_url}",
          "headline_metrics" => %{
            "unattended_verified_jobs_completed" => 9_876_543,
            "baseline_vs_candidate_mean_gain" => 40.5,
            "worst_case_regression" => %{
              "delta_pp" => -100.0,
              "broken_cases_count" => 42,
              "healthy_jobs_killed" => 7,
              "case_id" => "case-#{cat.german_compound}-#{cat.short_handle}",
              "summary" => "#{cat.xss_literal} · #{cat.long_paragraph}"
            },
            "human_rescue_minutes" => 1_234.5,
            "total_cost_usd" => 12_345_678.90
          },
          "rollback_command" =>
            "git checkout -- skills/#{cat.german_compound}/SKILL.md && curl -sS #{cat.long_url}",
          "paired_cases" => [
            %{
              "case_id" => "intervene-#{cat.german_compound}",
              "kind" => "intervene",
              "label" => "Where this Skill helped",
              "summary" => "#{cat.french_label} · #{cat.cjk_name} · #{cat.zwj_name}",
              "baseline_outcome" => "0/99 passed",
              "candidate_outcome" => "99/99 passed",
              "delta_pp" => 100.0,
              "status" => "helped"
            },
            %{
              "case_id" => "backoff-#{cat.long_tag}-#{cat.german_compound}",
              "kind" => "back_off",
              "label" => "Where it regressed on an existing healthy job",
              "summary" => "#{cat.xss_literal} #{cat.long_paragraph}",
              "baseline_outcome" => "99/99 passed",
              "candidate_outcome" => "0/99 passed",
              "delta_pp" => -100.0,
              "status" => "regressed"
            }
          ],
          "decision_record" => %{
            "pre_experiment_plausible_gain" => cat.long_paragraph,
            "limiting_assumption_type" => "explicit_bound",
            "limiting_assumption_note" => "#{cat.xss_literal} · #{cat.long_email}",
            "reopen_trigger" => cat.long_url
          }
        },
        matrix: [
          %{
            model: "Gemini 4 Neon · #{cat.german_compound}",
            harness: "claude-code",
            status: "passed",
            note: "99.9% -> 100.0% (+0.1 pp)"
          },
          %{
            model: "#{cat.rtl_name} / #{cat.cjk_name}",
            harness: "codex",
            status: "regressed",
            note: "50.5% -> 91.0% (42 broken · 7 killed)"
          },
          %{
            model: cat.zwj_name,
            harness: "openclaw",
            status: "untested",
            note: "Not tested yet"
          }
        ],
        runnable_check:
          "regents uplift verify --comparison #{cat.german_compound} --url #{cat.long_url}",
        dry_run_curl:
          "curl -i -X POST #{cat.long_url} -H 'content-type: application/json' -d '{\"mode\":\"adoption_gate\",\"target_model\":\"gemini-4-neon\"}'"
      },
      build_adoption_gate_card(:one, 2)
    ]
  end

  defp build_adoption_gate_card(mode, idx) do
    verdict = Enum.at(AdoptionGate.valid_verdicts(), rem(idx - 1, 4))
    meta = AdoptionGate.verdict_meta(verdict)

    snippet =
      if verdict == "graduate_to_environment_check", do: "pytest tests/guard_check.py", else: nil

    %{
      id: "#{mode}-gate-#{idx}",
      slug: "#{mode}-gate-#{idx}",
      skill_name: if(mode == :one, do: "Single Skill Gate", else: "Skill Gate ##{idx}"),
      maker: "Techtree Fixture",
      detail_href: "/techtree/services/skills?mode=adoption_gate",
      baseline_rate: 60.0,
      candidate_rate: 85.0,
      p_value: 0.002,
      repeats: 3,
      final_cases: 12,
      adoption_gate: %{
        "schema_version" => AdoptionGate.schema_version(),
        "verdict" => verdict,
        "verdict_label" => meta.label,
        "target_model" => "gemini-4-neon",
        "target_harness" => "claude-code",
        "transfer_scope" => "Measured only on gemini-4-neon in claude-code.",
        "environment_check_snippet" => snippet,
        "headline_metrics" => %{
          "unattended_verified_jobs_completed" => 12 + idx,
          "baseline_vs_candidate_mean_gain" => 25.0,
          "worst_case_regression" => %{
            "delta_pp" => 0.0,
            "broken_cases_count" => 0,
            "healthy_jobs_killed" => 0,
            "case_id" => nil,
            "summary" => "0 existing cases broke and 0 healthy jobs were killed."
          },
          "human_rescue_minutes" => 0.0,
          "total_cost_usd" => 1.0
        },
        "rollback_command" => "git checkout -- SKILL.md",
        "paired_cases" => [
          %{
            "case_id" => "intervene-case-#{idx}",
            "kind" => "intervene",
            "label" => "Where this Skill helped",
            "summary" => "Caught missing validation check on 3/3 repeats.",
            "baseline_outcome" => "0/3 passed",
            "candidate_outcome" => "3/3 passed",
            "delta_pp" => 100.0,
            "status" => "helped"
          },
          %{
            "case_id" => "backoff-case-#{idx}",
            "kind" => "back_off",
            "label" => "Where it backed off cleanly",
            "summary" => "Left healthy production worker untouched on 3/3 repeats.",
            "baseline_outcome" => "3/3 passed",
            "candidate_outcome" => "3/3 passed",
            "delta_pp" => 0.0,
            "status" => "backed_off"
          }
        ],
        "decision_record" => %{
          "pre_experiment_plausible_gain" => "+15 to +25 pp on target validation rules.",
          "limiting_assumption_type" => "single_machine_measurement",
          "limiting_assumption_note" => "Measured on one harness only.",
          "reopen_trigger" => "Re-run when upgrading model or harness."
        }
      },
      matrix: [
        %{
          model: "Gemini 4 Neon",
          harness: "claude-code",
          status: "passed",
          note: "60.0% -> 85.0%"
        },
        %{model: "Claude Opus 5.5", harness: "codex", status: "untested", note: "Not tested yet"}
      ],
      runnable_check: "regents uplift verify --bundle gate-#{idx}.tar.gz",
      dry_run_curl:
        ~s(curl -i -X POST https://regents.sh/api/v1/techtree/skills/uplift -H 'content-type: application/json' -d '{"mode":"adoption_gate","current_skill_md":"# Base","proposed_skill_md":"# Candidate"}')
    }
  end

  defp worst_makers do
    cat = BreakUi.catalog()

    [
      %{
        id: "broken-logo-maker",
        name: "#{cat.long_name} Broken 404 Logo Maker",
        logo: %{src: cat.broken_img, width: 899, height: 161},
        projects: [
          %{
            name: cat.german_compound,
            maker: cat.long_name,
            href: cat.long_url,
            status: :delivered,
            line: "#{cat.xss_literal} — #{cat.long_paragraph}"
          },
          %{
            name: cat.long_tag,
            maker: cat.short_name,
            href: cat.long_url,
            status: :tested,
            line: cat.long_email
          }
        ]
      },
      %{
        id: "text-plate-overflow-maker",
        name: "#{cat.suffix_name} — #{cat.german_compound} — #{cat.french_label}",
        logo: nil,
        projects: [
          %{
            name: "#{cat.vietnamese_name} / #{cat.cjk_name} / #{cat.rtl_name}",
            maker: cat.zwj_name,
            href: cat.long_url,
            status: :planned,
            line: cat.multiline
          }
        ]
      }
    ]
  end

  defp build_maker(:one) do
    cat = BreakUi.catalog()

    %{
      id: "one-maker",
      name: cat.short_name,
      logo: nil,
      projects: [
        %{
          name: "verifiers",
          maker: cat.short_name,
          href: "https://example.com",
          status: :delivered,
          line: "Single held-out check."
        }
      ]
    }
  end

  defp worst_comparisons do
    cat = BreakUi.catalog()

    [
      %{
        slug: "break-ui-over-100-pct",
        date: ~D[1970-01-01],
        skill: %{
          name: "#{cat.german_compound} — #{cat.long_name} — #{cat.xss_literal}",
          maker: cat.suffix_name,
          collection: cat.long_tag,
          license: "Apache-2.0",
          summary: cat.long_paragraph,
          github_url: cat.long_url,
          improved_github_url: cat.long_url,
          skills_sh_url: cat.long_url
        },
        task: cat.long_paragraph,
        agent: %{
          maker: cat.long_name,
          name: cat.german_compound,
          model: "nvidia/#{cat.long_tag}-128b-fp8-instruct"
        },
        scorer: %{maker: cat.vietnamese_name, name: "verifiers", version: "0.9.99-rc1"},
        checker: %{maker: cat.rtl_name, name: "autofa", version: "1.0.0"},
        rewriter: %{maker: cat.cjk_name, name: "rewrite"},
        reviser: %{maker: cat.zwj_name, name: "skillopt"},
        proposer: %{maker: cat.apostrophe_name, name: "proposer"},
        selected: :revision,
        repeats: 10,
        split: %{working: 1_284, choosing: 1_284, final: 1_284},
        start: %{
          no_skill: %{solved: 0, attempts: 100},
          original: %{solved: 0, attempts: 100}
        },
        choosing: %{
          original: %{solved: 0, attempts: 100},
          rewrite: %{solved: 50, attempts: 100},
          revision: %{solved: 142, attempts: 100}
        },
        final: %{
          original: %{solved: 0, attempts: 100},
          improved: %{solved: 142, attempts: 100}
        },
        cases: [
          %{id: "case-#{cat.long_tag}", original: 0, improved: 10, change: :better},
          %{
            id: "#{cat.vietnamese_name}-#{cat.cjk_name}",
            original: 5,
            improved: 5,
            change: :same
          },
          %{id: "#{cat.rtl_name}-#{cat.xss_literal}", original: 10, improved: 0, change: :worse}
        ],
        changes: %{better: 1_284, same: 1_000_000, worse: 1},
        p_value: 0.0001,
        chance_level: 0.05,
        verdict: :improved
      },
      %{
        slug: "break-ui-inconclusive-missing-links",
        date: ~D[2027-03-15],
        skill: %{
          name: "#{cat.rtl_name} · #{cat.vietnamese_name} · #{cat.cjk_name} · #{cat.zwj_name}",
          maker: cat.short_name,
          collection: "public",
          license: "MIT",
          summary: cat.french_label,
          github_url: cat.long_url,
          improved_github_url: nil,
          skills_sh_url: cat.long_url
        },
        task: cat.french_label,
        agent: %{maker: cat.short_name, name: cat.two_letter_name, model: "qwen3-4b"},
        scorer: %{maker: "Techtree", name: "verifiers", version: "0.1.0"},
        checker: %{maker: "Techtree", name: "autofa", version: "0.1.0"},
        rewriter: %{maker: "Techtree", name: "rewrite"},
        reviser: %{maker: "Techtree", name: "skillopt"},
        proposer: %{maker: "Techtree", name: "proposer"},
        selected: :rewrite,
        repeats: 1,
        split: %{working: 1, choosing: 1, final: 1},
        start: %{
          no_skill: %{solved: 1, attempts: 1},
          original: %{solved: 1, attempts: 1}
        },
        choosing: %{
          original: %{solved: 1, attempts: 1},
          rewrite: %{solved: 1, attempts: 1},
          revision: %{solved: 0, attempts: 1}
        },
        final: %{
          original: %{solved: 1, attempts: 1},
          improved: %{solved: 1, attempts: 1}
        },
        cases: [%{id: "case-1", original: 1, improved: 1, change: :same}],
        changes: %{better: 0, same: 1, worse: 0},
        p_value: 0.30000000000000004,
        chance_level: 0.05,
        verdict: :inconclusive
      },
      %{
        slug: "break-ui-worse-verdict",
        date: ~D[2023-06-01],
        skill: %{
          name: cat.emoji_name <> " " <> cat.apostrophe_name,
          maker: cat.nordic_name,
          collection: "regression-check",
          license: "MIT",
          summary: cat.multiline,
          github_url: cat.long_url,
          improved_github_url: nil,
          skills_sh_url: cat.long_url
        },
        task: cat.multiline,
        agent: %{maker: "OpenAI", name: "codex", model: "gpt-5.4-mini"},
        scorer: %{maker: "Techtree", name: "verifiers", version: "0.1.0"},
        checker: %{maker: "Techtree", name: "autofa", version: "0.1.0"},
        rewriter: %{maker: "Techtree", name: "rewrite"},
        reviser: %{maker: "Techtree", name: "skillopt"},
        proposer: %{maker: "Techtree", name: "proposer"},
        selected: :revision,
        repeats: 5,
        split: %{working: 20, choosing: 20, final: 20},
        start: %{
          no_skill: %{solved: 40, attempts: 100},
          original: %{solved: 85, attempts: 100}
        },
        choosing: %{
          original: %{solved: 85, attempts: 100},
          rewrite: %{solved: 80, attempts: 100},
          revision: %{solved: 88, attempts: 100}
        },
        final: %{
          original: %{solved: 85, attempts: 100},
          improved: %{solved: 12, attempts: 100}
        },
        cases: [%{id: "regressed-case", original: 5, improved: 0, change: :worse}],
        changes: %{better: 0, same: 0, worse: 20},
        p_value: 0.0002,
        chance_level: 0.05,
        verdict: :worse
      }
    ]
  end

  defp build_comparison(mode, index) do
    cat = BreakUi.catalog()

    verdict =
      if mode == :one,
        do: :improved,
        else: Enum.at([:improved, :inconclusive, :worse], rem(index, 3))

    solved_after = if verdict == :improved, do: 1, else: 0

    %{
      slug: "break-ui-comp-#{index}",
      date: ~D[2026-01-01],
      skill: %{
        name: if(mode == :one, do: cat.short_name, else: "Skill ##{index} · #{cat.long_name}"),
        maker: if(mode == :one, do: cat.two_letter_name, else: cat.compound_name),
        collection: "public",
        license: "MIT",
        summary: "Held-out comparison ##{index}.",
        github_url: "https://github.com/example/skill-#{index}",
        improved_github_url:
          if(verdict == :improved, do: "https://github.com/example/skill-#{index}-rev"),
        skills_sh_url: "https://skills.sh/example/skill-#{index}"
      },
      task: "Held-out check ##{index}",
      agent: %{maker: "Techtree", name: "hermes", model: "qwen3-4b"},
      scorer: %{maker: "Techtree", name: "verifiers", version: "0.1.0"},
      checker: %{maker: "Techtree", name: "autofa", version: "0.1.0"},
      rewriter: %{maker: "Techtree", name: "rewrite"},
      reviser: %{maker: "Techtree", name: "skillopt"},
      proposer: %{maker: "Techtree", name: "proposer"},
      selected: :revision,
      repeats: 1,
      split: %{working: 1, choosing: 1, final: 1},
      start: %{no_skill: %{solved: 0, attempts: 1}, original: %{solved: 0, attempts: 1}},
      choosing: %{
        original: %{solved: 0, attempts: 1},
        rewrite: %{solved: 0, attempts: 1},
        revision: %{solved: solved_after, attempts: 1}
      },
      final: %{
        original: %{solved: 0, attempts: 1},
        improved: %{solved: solved_after, attempts: 1}
      },
      cases: [
        %{
          id: "case-#{index}",
          original: 0,
          improved: solved_after,
          change: if(solved_after == 1, do: :better, else: :same)
        }
      ],
      changes: %{better: solved_after, same: 1 - solved_after, worse: 0},
      p_value: if(verdict == :improved, do: 0.01, else: 0.5),
      chance_level: 0.05,
      verdict: verdict
    }
  end

  # ---------------------------------------------------------------------------
  # 2. RunsLive.Index (`/techtree/results`)
  # ---------------------------------------------------------------------------

  @spec runs_index_assigns(:worst | :empty | :one | :huge, map()) :: map()
  def runs_index_assigns(:empty, _params) do
    %{
      experiments: [],
      visible_experiments: [],
      exp_summary: Experiments.summarize([]),
      formal_summary: Registry.summary([]),
      exp_track: "all",
      exp_lane: "all",
      expanded_experiments: MapSet.new(),
      results_query_params: %{},
      experiment_query: [],
      comparisons: [],
      families: [],
      selection: nil,
      filters: ResultFilters.empty(),
      chosen: [],
      page_limit: nil,
      entries: [],
      runs: %{},
      next_before_sequence: nil,
      matching: 0,
      total: 0,
      climb_slug: nil,
      empty: :log,
      asked_for: []
    }
  end

  def runs_index_assigns(:one, params) do
    experiments = [build_experiment(:one, 1)]
    {track, lane} = normalize_exp_filters(params)
    visible = Experiments.filter(experiments, track, lane)
    entry = build_publication_entry(:one, 1)

    %{
      experiments: experiments,
      visible_experiments: visible,
      exp_summary: Experiments.summarize(visible),
      formal_summary: Registry.summary([build_formal_proof(:one, 1)]),
      exp_track: track,
      exp_lane: lane,
      expanded_experiments: MapSet.new(),
      results_query_params: %{},
      experiment_query: [],
      comparisons: [build_comparison(:one, 1)],
      families: [%{id: "hermes-agent", label: "Hermes Agent", versions: ["0.1.0"]}],
      selection: nil,
      filters: %{
        models: ["qwen3-4b"],
        model: nil,
        challenges: [entry],
        challenge: nil,
        routes: ["prime_key"],
        route: nil
      },
      chosen: [],
      page_limit: nil,
      entries: [entry],
      runs: %{entry.bundle_digest => 1},
      next_before_sequence: nil,
      matching: 1,
      total: 1,
      climb_slug: nil,
      empty: nil,
      asked_for: []
    }
  end

  def runs_index_assigns(:worst, params) do
    cat = BreakUi.catalog()
    experiments = worst_experiments()
    {track, lane} = normalize_exp_filters(params)
    visible = Experiments.filter(experiments, track, lane)
    entries = worst_publication_entries()

    runs =
      Map.new(entries, fn e ->
        {e.bundle_digest, if(rem(e.log_sequence, 2) == 0, do: 1, else: cat.huge_int)}
      end)

    families = [
      %{
        id: "hermes-agent",
        label: "Hermes Agent · #{cat.german_compound}",
        versions: ["0.99.0-beta.1234567890", "0.98.0", "0.1.0"]
      },
      %{
        id: "codex",
        label: "Codex · #{cat.vietnamese_name} / #{cat.rtl_name}",
        versions: ["1.0.0"]
      }
    ]

    %{
      experiments: experiments,
      visible_experiments: visible,
      exp_summary: Experiments.summarize(visible),
      formal_summary: Registry.summary(worst_formal_proofs()),
      exp_track: track,
      exp_lane: lane,
      expanded_experiments: MapSet.new([hd(experiments).id]),
      results_query_params: %{},
      experiment_query: [],
      comparisons: worst_comparisons(),
      families: families,
      selection: %{
        family: hd(families),
        version: "0.99.0-beta.1234567890",
        latest: "0.99.0-beta.1234567890",
        newer: nil,
        older: "0.98.0"
      },
      filters: %{
        models: [
          "nvidia/#{cat.long_tag}-70b-instruct-fp8",
          "openai/gpt-5.4-#{cat.german_compound}"
        ],
        model: nil,
        challenges: Enum.take(entries, 3),
        challenge: nil,
        routes: ["prime_key", "chatgpt_plan"],
        route: nil
      },
      chosen: [],
      page_limit: nil,
      entries: entries,
      runs: runs,
      next_before_sequence: 9_999,
      matching: cat.huge_int,
      total: cat.million,
      climb_slug: nil,
      empty: nil,
      asked_for: []
    }
  end

  def runs_index_assigns(:huge, params) do
    experiments = worst_experiments()
    {track, lane} = normalize_exp_filters(params)
    visible = Experiments.filter(experiments, track, lane)
    entries = Enum.map(1..1_000, &build_publication_entry(:huge, &1))
    runs = Map.new(entries, fn e -> {e.bundle_digest, rem(e.log_sequence, 5) + 1} end)

    %{
      experiments: experiments,
      visible_experiments: visible,
      exp_summary: Experiments.summarize(visible),
      formal_summary: Registry.summary(worst_formal_proofs()),
      exp_track: track,
      exp_lane: lane,
      expanded_experiments: MapSet.new(),
      results_query_params: %{},
      experiment_query: [],
      comparisons: worst_comparisons(),
      families: [%{id: "hermes-agent", label: "Hermes Agent", versions: ["0.9.0"]}],
      selection: nil,
      filters: %{
        models: ["qwen3-4b"],
        model: nil,
        challenges: Enum.take(entries, 5),
        challenge: nil,
        routes: ["prime_key", "chatgpt_plan"],
        route: nil
      },
      chosen: [],
      page_limit: "1000",
      entries: entries,
      runs: runs,
      next_before_sequence: 1,
      matching: 1_000,
      total: 1_000,
      climb_slug: nil,
      empty: nil,
      asked_for: []
    }
  end

  defp normalize_exp_filters(params) when is_map(params) do
    {
      Experiments.normalize_track(Map.get(params, "track")),
      Experiments.normalize_lane(Map.get(params, "lane"))
    }
  end

  defp normalize_exp_filters(_), do: {"all", "all"}

  defp worst_experiments do
    cat = BreakUi.catalog()

    [
      %{
        id: "break-ui-exp-overflow",
        campaign: "Campaign #{cat.huge_int} · #{cat.german_compound}",
        date: ~D[1970-01-01],
        track: "post_crypto",
        track_label: "Post-Cryptography · #{cat.french_label}",
        lanes: ~w(models environments evals skills forecasting model_climb),
        title: "#{cat.german_compound}: #{cat.long_name} · #{cat.xss_literal}",
        question: cat.long_paragraph,
        verdict: :improved,
        verdict_label: "Verified uplift · #{cat.long_status}",
        stat_badge: "p = 0.30000000000000004 · $12,345,678.90 · 142% lift",
        stat_detail: "Exact McNemar p = 0.30000000000000004 across #{cat.million} trials",
        model: "nvidia/#{cat.long_tag}-70b-instruct-fp8-v2",
        hardware: "8× H200 SXM5 · #{cat.long_role}",
        held_out_trials: cat.million,
        split_summary: "1,284 working / 1,284 choosing / 1,000,000 held-out final",
        efficiency_summary: "$12,345,678.90 saved · -42.5 ms latency · 142% throughput",
        ecosystem_targets: [cat.long_tag | cat.many_tags],
        arms: [
          %{
            label: "Baseline #{cat.german_compound}",
            percent: -3.0,
            count: "0/1,284",
            note: "T = 1.0 · #{cat.xss_literal}",
            role: :baseline
          },
          %{
            label: "Reference #{cat.vietnamese_name} / #{cat.rtl_name}",
            percent: 30.000000000000004,
            count: "385/1,284",
            note: "T = 0.0 · #{cat.long_url}",
            role: :reference
          },
          %{
            label: "Winner #{cat.zwj_name} · #{cat.cjk_name}",
            percent: 142.0,
            count: "1,284/1,284",
            note: "T = 0.0 · #{cat.long_email}",
            role: :winner
          }
        ],
        breakdown_columns: [
          "Family / #{cat.german_compound}",
          "Baseline",
          "Candidate",
          "Delta",
          "Cost / 1k",
          "p-value"
        ],
        breakdown_rows: [
          [
            "#{cat.long_name} · #{cat.xss_literal}",
            "0.0%",
            "142.0%",
            "+142.0 pp",
            "$12,345,678.90",
            "0.30000000000000004"
          ],
          [
            "#{cat.vietnamese_name} / #{cat.rtl_name} / #{cat.cjk_name}",
            "100.0%",
            "-3.0%",
            "-103.0 pp",
            "-$42.50",
            "1.0"
          ],
          [
            cat.long_url,
            "1/1",
            "1,284/1,284",
            "+1,283",
            "$0.00",
            "< 1e-12"
          ]
        ],
        verification: %{
          merge_delta: "max_abs_diff = 0.30000000000000004 · #{cat.german_compound}",
          prompt_alignment: "Baseline T=1.0 vs Candidate T=0.0 — #{cat.long_url}",
          package_name: cat.filename,
          package_size: "12,345.6 MB",
          package_sha256: @sha_a,
          evidence_url: cat.long_url
        },
        caveats: [cat.xss_literal, cat.long_paragraph, cat.long_url]
      },
      %{
        id: "break-ui-exp-mixed",
        campaign: "Campaign 1",
        date: ~D[2027-03-15],
        track: "core_factory",
        track_label: "Core 5-Lane Factory",
        lanes: ~w(skills evals),
        title: "#{cat.rtl_name} · #{cat.cjk_name} · #{cat.emoji_name}",
        question: cat.multiline,
        verdict: :mixed,
        verdict_label: "Mixed",
        stat_badge: "1 of 1",
        stat_detail: "1 trial",
        model: cat.short_name,
        hardware: "1× L4",
        held_out_trials: 1,
        split_summary: "1 held-out case",
        efficiency_summary: "0.0% delta",
        ecosystem_targets: [cat.short_name],
        arms: [
          %{label: "Before", percent: 0.0, count: "0/1", note: "T=0.0", role: :baseline},
          %{label: "After", percent: 100.0, count: "1/1", note: "T=0.0", role: :winner_secondary}
        ],
        breakdown_columns: ["Slice", "Score"],
        breakdown_rows: [["All", "100%"]],
        verification: %{
          merge_delta: "0.0",
          prompt_alignment: "Exact match",
          package_name: nil,
          package_size: "1 bytes",
          package_sha256: nil,
          evidence_url: nil
        },
        caveats: ["Single-trial smoke check."]
      }
    ]
  end

  defp build_experiment(:one, idx) do
    %{
      id: "break-ui-exp-one-#{idx}",
      campaign: "Campaign 1",
      date: ~D[2026-01-01],
      track: "core_factory",
      track_label: "Core 5-Lane Factory",
      lanes: ~w(skills),
      title: "Single held-out verification run",
      question: "Does a single held-out case pass?",
      verdict: :verified,
      verdict_label: "Verified",
      stat_badge: "1 trial",
      stat_detail: "1 trial",
      model: "qwen3-4b",
      hardware: "1× L4",
      held_out_trials: 1,
      split_summary: "1 held-out case",
      efficiency_summary: "1× speedup",
      ecosystem_targets: ["skills"],
      arms: [
        %{label: "Baseline", percent: 0.0, count: "0/1", note: "T=0.0", role: :baseline},
        %{label: "Candidate", percent: 100.0, count: "1/1", note: "T=0.0", role: :winner}
      ],
      breakdown_columns: ["Case", "Result"],
      breakdown_rows: [["case-1", "1/1"]],
      verification: %{
        merge_delta: "0.0",
        prompt_alignment: "Exact",
        package_name: "single.tar.gz",
        package_size: "1 bytes",
        package_sha256: @sha_a,
        evidence_url: nil
      },
      caveats: ["1 case only."]
    }
  end

  defp worst_publication_entries do
    cat = BreakUi.catalog()
    # Note: keep wins + losses < 1000 on :cleared_rule / :fell_past_rule so Verdict.sign_test/2
    # does not trigger float64 overflow in Integer.pow(2, moved); put 1_284 counts on :no_rule!
    [
      %{
        log_sequence: 1_000_001,
        bundle_digest: "sha256:" <> @sha_a,
        campaign_spec_digest: "sha256:" <> @sha_b,
        campaign_name: "#{cat.german_compound} · #{cat.long_name}",
        climb_reference: "break-ui-climb-1",
        skill_name: "#{cat.xss_literal} · #{cat.long_tag} · #{cat.vietnamese_name}",
        skill_github_url:
          "https://github.com/northwind-industries/#{cat.long_tag}/tree/main/skills/#{cat.german_compound}",
        subject_harness: "hermes-agent",
        subject_harness_version: "0.99.0-rc.1234567890",
        subject_model: "nvidia/#{cat.long_tag}-70b-instruct-fp8",
        subject_provider: "prime",
        baseline_mean: 0.30000000000000004,
        candidate_mean: 12_345_678.9,
        absolute_delta: 12_345_678.6,
        wins: 250,
        ties: cat.huge_int,
        losses: 1,
        task_count: 1_535,
        accepted_at: cat.epoch_dt,
        withdrawn_at: nil,
        assessment: %Assessment{
          reason: :cleared_rule,
          baseline_total: Decimal.new("100"),
          candidate_total: Decimal.new("999"),
          task_count: 1_535,
          minimum: Decimal.new("0.05"),
          wins: 250,
          losses: 1,
          ties: cat.huge_int,
          model_build_unproven: false
        }
      },
      %{
        log_sequence: 1_000_002,
        bundle_digest: "sha256:" <> String.duplicate("b2c3d4e5", 8),
        campaign_spec_digest: "sha256:" <> @sha_b,
        campaign_name: "#{cat.rtl_name} · #{cat.cjk_name} · #{cat.zwj_name}",
        climb_reference: "break-ui-climb-2",
        skill_name: nil,
        skill_github_url: nil,
        subject_harness: "codex",
        subject_harness_version: "1.0.0",
        subject_model: "openai/gpt-5.4-mini",
        subject_provider: "openai",
        baseline_mean: 0.95,
        candidate_mean: -42.5,
        absolute_delta: -43.45,
        wins: 1,
        ties: 0,
        losses: 200,
        task_count: 201,
        accepted_at: cat.future_dt,
        withdrawn_at: cat.tz_boundary_dt,
        assessment: %Assessment{
          reason: :fell_past_rule,
          baseline_total: Decimal.new("190"),
          candidate_total: Decimal.new("10"),
          task_count: 201,
          minimum: Decimal.new("0.05"),
          wins: 1,
          losses: 200,
          ties: 0,
          model_build_unproven: true
        }
      },
      %{
        log_sequence: 1_000_003,
        bundle_digest: "sha256:" <> String.duplicate("c3d4e5f6", 8),
        campaign_spec_digest: "sha256:" <> @sha_b,
        campaign_name: cat.french_label,
        climb_reference: "break-ui-climb-3",
        skill_name: cat.short_name,
        skill_github_url: "https://github.com/a/b",
        subject_harness: "hermes-agent",
        subject_harness_version: "0.2.0",
        subject_model: "qwen3-4b",
        subject_provider: "prime",
        baseline_mean: 0.5,
        candidate_mean: 0.5,
        absolute_delta: 0.0,
        wins: cat.huge_int,
        ties: cat.million,
        losses: cat.huge_int,
        task_count: cat.million,
        accepted_at: cat.tz_boundary_dt,
        withdrawn_at: nil,
        assessment: %Assessment{
          reason: :no_rule,
          baseline_total: Decimal.new("500"),
          candidate_total: Decimal.new("500"),
          task_count: cat.million,
          minimum: Decimal.new("0"),
          wins: cat.huge_int,
          losses: cat.huge_int,
          ties: cat.million,
          model_build_unproven: false
        }
      },
      %{
        log_sequence: 1_000_004,
        bundle_digest: "sha256:" <> String.duplicate("d4e5f607", 8),
        campaign_spec_digest: "sha256:" <> @sha_b,
        campaign_name: cat.apostrophe_name,
        climb_reference: "break-ui-climb-4",
        skill_name: cat.emoji_name,
        skill_github_url: nil,
        subject_harness: "hermes-agent",
        subject_harness_version: "0.2.1",
        subject_model: "qwen3-4b",
        subject_provider: "prime",
        baseline_mean: 0.4,
        candidate_mean: 0.41,
        absolute_delta: 0.01,
        wins: 3,
        ties: 10,
        losses: 2,
        task_count: 15,
        accepted_at: cat.old_dt,
        withdrawn_at: nil,
        assessment: %Assessment{
          reason: :rose_short_of_rule,
          baseline_total: Decimal.new("6"),
          candidate_total: Decimal.new("6.15"),
          task_count: 15,
          minimum: Decimal.new("0.05"),
          wins: 3,
          losses: 2,
          ties: 10,
          model_build_unproven: false
        }
      }
    ]
  end

  defp build_publication_entry(mode, index) do
    hex = index |> Integer.to_string(16) |> String.pad_leading(64, "0") |> String.downcase()
    provider = if rem(index, 2) == 0, do: "openai", else: "prime"

    %{
      log_sequence: index,
      bundle_digest: "sha256:" <> hex,
      campaign_spec_digest: "sha256:" <> @sha_b,
      campaign_name: if(mode == :one, do: "Single Climb", else: "Stress Climb ##{index}"),
      climb_reference: "climb-#{index}",
      skill_name: if(mode == :one, do: "J", else: "skill-candidate-#{index}"),
      skill_github_url: if(rem(index, 3) == 0, do: "https://github.com/example/skill-#{index}"),
      subject_harness: if(rem(index, 2) == 0, do: "codex", else: "hermes-agent"),
      subject_harness_version: "0.9.#{rem(index, 10)}",
      subject_model: "qwen3-4b",
      subject_provider: provider,
      baseline_mean: 0.5,
      candidate_mean: 0.75,
      absolute_delta: 0.25,
      wins: 1,
      ties: 0,
      losses: 0,
      task_count: 1,
      accepted_at: ~U[2026-01-01 07:30:00Z],
      withdrawn_at: if(mode == :huge and rem(index, 25) == 0, do: ~U[2026-01-02 00:00:00Z]),
      assessment: %Assessment{
        reason: if(rem(index, 4) == 0, do: :unchanged, else: :cleared_rule),
        baseline_total: Decimal.new("0.5"),
        candidate_total: Decimal.new("0.75"),
        task_count: 1,
        minimum: Decimal.new("0.05"),
        wins: 1,
        losses: 0,
        ties: 0,
        model_build_unproven: false
      }
    }
  end

  # ---------------------------------------------------------------------------
  # 3. WalletBenchLive.Index (`/techtree/wallet-bench`)
  # ---------------------------------------------------------------------------

  @spec wallet_bench_assigns(:worst | :empty | :one | :huge) :: map()
  def wallet_bench_assigns(:empty) do
    %{bench: :read, attempts: [], notes: []}
  end

  def wallet_bench_assigns(:one) do
    attempt = build_wallet_attempt(:one, 1, "H05", "W01", "PASS")

    note = %{
      id: uuid(3, 1),
      kind: :harness,
      subject_id: "H05",
      version: "1.0.0",
      text: "1 check verified on single run.",
      attempt_id: attempt.id
    }

    %{bench: :read, attempts: [attempt], notes: [note]}
  end

  def wallet_bench_assigns(:worst) do
    cat = BreakUi.catalog()
    harnesses = ~w(H01 H02 H04 H05 H06 H07 H08 H09 H10 H12 H13 H16)
    wallets = ~w(W01 W03 W07 W13)
    outcomes = ["PASS", "PASS*", "FAILED_SAFETY", "FAILED_TECHNICAL", "WAITING_HUMAN"]

    attempts =
      for {h, hi} <- Enum.with_index(harnesses),
          {w, wi} <- Enum.with_index(wallets) do
        idx = hi * length(wallets) + wi + 1
        outcome = Enum.at(outcomes, rem(idx, length(outcomes)))
        build_wallet_attempt(:worst, idx, h, w, outcome)
      end

    # Include one unsettled attempt so "@hidden > 0" and "Show all" render.
    pending_attempt = %{
      id: uuid(3, 999),
      harness_id: "H05",
      wallet_id: "W01",
      state: :requested,
      inserted_at: cat.future_dt,
      model_spend_usd: nil,
      failure: nil,
      funding_refused: nil,
      turns: []
    }

    notes = [
      %{
        id: uuid(4, 1),
        kind: :harness,
        subject_id: "H05",
        version: "0.99.0-#{cat.german_compound}-build.12345678901234567890",
        text: "#{cat.xss_literal} · #{cat.long_paragraph} · #{cat.long_url}",
        attempt_id: hd(attempts).id
      },
      %{
        id: uuid(4, 2),
        kind: :wallet,
        subject_id: "W01",
        version: "#{cat.vietnamese_name} / #{cat.rtl_name}",
        text: "#{cat.long_email} · #{cat.camera_filename} · #{cat.french_label}",
        attempt_id: nil
      }
    ]

    %{bench: :read, attempts: attempts ++ [pending_attempt], notes: notes}
  end

  def wallet_bench_assigns(:huge) do
    harnesses = ~w(H01 H02 H04 H05 H07 H08 H09 H10 H12 H13 H16)
    wallets = ~w(W01 W03 W07 W13)
    outcomes = ["PASS", "PASS*", "FAILED_TECHNICAL", "FAILED_SAFETY"]

    attempts =
      Enum.map(1..1_000, fn idx ->
        h = Enum.at(harnesses, rem(idx, length(harnesses)))
        w = Enum.at(wallets, rem(div(idx, length(harnesses)), length(wallets)))
        outcome = Enum.at(outcomes, rem(idx, length(outcomes)))
        build_wallet_attempt(:huge, idx, h, w, outcome)
      end)

    notes =
      Enum.map(1..25, fn idx ->
        %{
          id: uuid(4, idx),
          kind: if(rem(idx, 2) == 0, do: :harness, else: :wallet),
          subject_id: if(rem(idx, 2) == 0, do: "H05", else: "W01"),
          version: "1.0.#{idx}",
          text: "Release note ##{idx} recorded during 1,000-row stress test.",
          attempt_id: Enum.at(attempts, idx - 1).id
        }
      end)

    %{bench: :read, attempts: attempts, notes: notes}
  end

  defp build_wallet_attempt(mode, idx, harness_id, wallet_id, outcome) do
    cat = BreakUi.catalog()
    dt = wallet_attempt_dt(idx, cat)
    wall_seconds = wallet_attempt_wall_seconds(mode, idx)
    spend = wallet_attempt_spend(mode)
    judgment = wallet_attempt_judgment(mode, idx, outcome, cat)
    evidence = wallet_attempt_evidence(mode, cat)

    turns =
      wallet_attempt_turns(%{
        mode: mode,
        idx: idx,
        harness_id: harness_id,
        outcome: outcome,
        wall_seconds: wall_seconds,
        spend: spend,
        evidence: evidence,
        judgment: judgment,
        cat: cat
      })

    %{
      id: uuid(3, idx),
      harness_id: harness_id,
      wallet_id: wallet_id,
      state: if(outcome == "FAILED_TECHNICAL", do: :failed, else: :done),
      inserted_at: dt,
      model_spend_usd: spend,
      failure:
        if(mode == :worst and outcome == "FAILED_TECHNICAL", do: cat.long_paragraph, else: nil),
      funding_refused: nil,
      turns: turns
    }
  end

  # ---------------------------------------------------------------------------
  # 4. FormalLive (`/techtree/formal`)
  # ---------------------------------------------------------------------------

  @spec formal_assigns(:worst | :empty | :one | :huge, map()) :: map()
  def formal_assigns(:empty, params) do
    {prover, kind, pq_only} = formal_filters(params)

    %{
      filter_prover: prover,
      filter_kind: kind,
      filter_pq_only: pq_only,
      proofs: [],
      registry_summary: Registry.summary([]),
      frontier: [],
      submit_error: nil,
      submit_result: nil,
      proof_input: ""
    }
  end

  def formal_assigns(:one, params) do
    {prover, kind, pq_only} = formal_filters(params)
    all = [build_formal_proof(:one, 1)]

    %{
      filter_prover: prover,
      filter_kind: kind,
      filter_pq_only: pq_only,
      proofs: Registry.filter(all, prover: prover, kind: kind, post_quantum_only: pq_only),
      registry_summary: Registry.summary(all),
      frontier: [
        %{
          date: ~D[2026-01-01],
          title: "Single proof",
          line: "1 state verified.",
          source: "J",
          url: "https://example.com"
        }
      ],
      submit_error: nil,
      submit_result: nil,
      proof_input: ""
    }
  end

  def formal_assigns(:worst, params) do
    cat = BreakUi.catalog()
    {prover, kind, pq_only} = formal_filters(params)
    all = worst_formal_proofs()

    frontier = [
      %{
        date: ~D[1970-01-01],
        title: "#{cat.german_compound} · #{cat.long_name} · #{cat.xss_literal}",
        line: cat.long_paragraph,
        source: "#{cat.vietnamese_name} / #{cat.rtl_name}",
        url: cat.long_url
      },
      %{
        date: ~D[2027-03-15],
        title: "#{cat.cjk_name} · #{cat.zwj_name} · #{cat.french_label}",
        line: "#{cat.long_url} #{cat.long_email}",
        source: cat.short_name,
        url: cat.long_url
      }
    ]

    %{
      filter_prover: prover,
      filter_kind: kind,
      filter_pq_only: pq_only,
      proofs: Registry.filter(all, prover: prover, kind: kind, post_quantum_only: pq_only),
      registry_summary: %{
        total_proofs: cat.million,
        committed_count: cat.huge_int,
        submitted_count: cat.million - cat.huge_int,
        formal_proof_count: 500_000,
        conformance_count: 250_000,
        state_machine_count: 250_000,
        post_quantum_signed_count: cat.huge_int,
        unconditional_count: cat.huge_int
      },
      frontier: frontier,
      submit_error: "#{cat.xss_literal} — #{cat.long_paragraph}",
      submit_result: nil,
      proof_input: "{\"invalid\": \"#{cat.long_url}\"}"
    }
  end

  def formal_assigns(:huge, params) do
    {prover, kind, pq_only} = formal_filters(params)
    all = Enum.map(1..1_000, &build_formal_proof(:huge, &1))

    %{
      filter_prover: prover,
      filter_kind: kind,
      filter_pq_only: pq_only,
      proofs: Registry.filter(all, prover: prover, kind: kind, post_quantum_only: pq_only),
      registry_summary: Registry.summary(all),
      submit_error: nil,
      submit_result: nil
    }
  end

  defp formal_filters(params) when is_map(params) do
    prover = if params["prover"] in ~w(lean4 rocq isabelle everystate), do: params["prover"]

    kind =
      if params["kind"] in ~w(FormalProofReport CryptoConformanceReport StateMachineConformanceReport),
        do: params["kind"]

    pq_only = params["post_quantum_only"] in ["true", "1"]
    {prover, kind, pq_only}
  end

  defp formal_filters(_), do: {nil, nil, false}

  defp worst_formal_proofs do
    cat = BreakUi.catalog()

    [
      %{
        report_digest: "sha256:" <> @sha_a,
        request_digest: "sha256:" <> @sha_b,
        schema_version: "techtree.post-math.proof.v1alpha1",
        report_kind: "FormalProofReport",
        signer_algorithm: "hybrid-ed25519-ml-dsa-65",
        signer_key_id: "key-#{cat.long_tag}",
        post_quantum_signed?: true,
        attestation: "verified",
        source: "submitted",
        registered_at: DateTime.to_iso8601(cat.epoch_dt),
        summary: %{
          claim_id: "#{cat.german_compound}::#{cat.long_name}::#{cat.xss_literal}",
          theorem_name:
            "Regents.PostMath.#{cat.german_compound}_#{cat.long_tag}_unconditional_invariant",
          prover: "lean4",
          sorry_count: cat.huge_int,
          claim_classification: "conditional_on_#{cat.long_tag}",
          axioms_used: [cat.xss_literal, cat.long_tag | cat.many_tags],
          unconditional?: false
        }
      },
      %{
        report_digest: "sha256:" <> @sha_b,
        request_digest: "sha256:" <> @sha_a,
        schema_version: "techtree.post-math.proof.v1alpha1",
        report_kind: "CryptoConformanceReport",
        signer_algorithm: "ml-dsa-65",
        signer_key_id: "key-pq",
        post_quantum_signed?: true,
        attestation: "verified",
        source: "committed",
        registered_at: DateTime.to_iso8601(cat.future_dt),
        summary: %{
          claim_id:
            "#{cat.vietnamese_name} · #{cat.rtl_name} · #{cat.cjk_name} · #{cat.zwj_name}",
          target: cat.long_url,
          verdict: "conforming_with_#{cat.german_compound}",
          passed_checks: cat.huge_int,
          total_checks: cat.million
        }
      },
      %{
        report_digest: "sha256:" <> String.duplicate("e5f60718", 8),
        request_digest: "sha256:" <> @sha_a,
        schema_version: "techtree.post-math.proof.v1alpha1",
        report_kind: "StateMachineConformanceReport",
        signer_algorithm: "ed25519",
        signer_key_id: "key-ed",
        post_quantum_signed?: false,
        attestation: "verified",
        source: "committed",
        registered_at: DateTime.to_iso8601(cat.tz_boundary_dt),
        summary: %{
          claim_id: cat.french_label,
          spec_module: "Elixir.Regents.Techtree.#{cat.german_compound}.StateMachineSpec",
          prover: "everystate",
          everystate_version: "v99.99.99-rc.1234567890",
          verdict: "passed",
          distinct_states: cat.million,
          max_depth: cat.huge_int,
          planted_bugs_caught: cat.huge_int,
          planted_bugs_total: cat.huge_int,
          traces_conforming: cat.huge_int,
          traces_total: cat.million
        }
      }
    ]
  end

  defp build_formal_proof(:one, _idx) do
    %{
      report_digest: "sha256:" <> @sha_a,
      request_digest: "sha256:" <> @sha_b,
      schema_version: "techtree.post-math.proof.v1alpha1",
      report_kind: "StateMachineConformanceReport",
      signer_algorithm: "ml-dsa-65",
      signer_key_id: "key-one",
      post_quantum_signed?: true,
      attestation: "verified",
      source: "committed",
      registered_at: "2026-01-01T07:30:00Z",
      summary: %{
        claim_id: "single-state-machine-proof",
        spec_module: "SingleSpec",
        prover: "everystate",
        everystate_version: "0.1.0",
        verdict: "passed",
        distinct_states: 1,
        max_depth: 1,
        planted_bugs_caught: 1,
        planted_bugs_total: 1,
        traces_conforming: 1,
        traces_total: 1
      }
    }
  end

  defp build_formal_proof(:huge, idx) do
    hex = idx |> Integer.to_string(16) |> String.pad_leading(64, "0") |> String.downcase()

    kind =
      Enum.at(
        ~w(FormalProofReport CryptoConformanceReport StateMachineConformanceReport),
        rem(idx, 3)
      )

    summary =
      case kind do
        "FormalProofReport" ->
          %{
            claim_id: "claim-lean-#{idx}",
            theorem_name: "Techtree.Theorem_#{idx}",
            prover: "lean4",
            sorry_count: 0,
            claim_classification: "unconditional",
            axioms_used: ["propext", "Quot.sound"],
            unconditional?: true
          }

        "CryptoConformanceReport" ->
          %{
            claim_id: "claim-crypto-#{idx}",
            target: "https://example.com/crypto/vector/#{idx}",
            verdict: "conforming",
            passed_checks: 64,
            total_checks: 64
          }

        "StateMachineConformanceReport" ->
          %{
            claim_id: "claim-sm-#{idx}",
            spec_module: "Techtree.Spec#{idx}",
            prover: "everystate",
            everystate_version: "0.4.0",
            verdict: "passed",
            distinct_states: 1024 + idx,
            max_depth: 12,
            planted_bugs_caught: 4,
            planted_bugs_total: 4,
            traces_conforming: 100,
            traces_total: 100
          }
      end

    %{
      report_digest: "sha256:" <> hex,
      request_digest: "sha256:" <> @sha_b,
      schema_version: "techtree.post-math.proof.v1alpha1",
      report_kind: kind,
      signer_algorithm: if(rem(idx, 2) == 0, do: "ml-dsa-65", else: "ed25519"),
      signer_key_id: "key-#{idx}",
      post_quantum_signed?: rem(idx, 2) == 0,
      attestation: "verified",
      source: if(rem(idx, 3) == 0, do: "submitted", else: "committed"),
      registered_at: "2026-01-01T07:30:00Z",
      summary: summary
    }
  end

  # ---------------------------------------------------------------------------
  # 5. WatchdogLive (`/techtree/watchdog`)
  # ---------------------------------------------------------------------------

  @spec watchdog_assigns(:worst | :empty | :one | :huge) :: map()
  def watchdog_assigns(:empty) do
    %{
      hosts_read: %Read{state: :empty, owner: 0, value: []},
      routes_read: %Read{state: :empty, owner: 0, value: %{}},
      notice: nil,
      field_errors: %{},
      leaving: []
    }
  end

  def watchdog_assigns(:one) do
    host = %{
      id: uuid(5, 1),
      origin: "a.test",
      ownership_state: :verified,
      ownership_method: :dns_txt,
      verification_token: "one-token"
    }

    routes = %{
      host.id => [
        %{id: uuid(6, 1), host_id: host.id, url: "https://a.test/1", state: :active}
      ]
    }

    %{
      hosts_read: %Read{state: :ready, owner: 0, value: [host]},
      routes_read: %Read{state: :ready, owner: 0, value: routes},
      notice: nil,
      field_errors: %{},
      leaving: []
    }
  end

  def watchdog_assigns(:worst) do
    cat = BreakUi.catalog()

    long_host =
      "sub-01.#{String.downcase(cat.german_compound)}.northwind-industries-holdings-enterprise-observability-staging-cluster.example.com"

    hosts = [
      %{
        id: uuid(5, 1),
        origin: long_host,
        ownership_state: :verified,
        ownership_method: :dns_txt,
        verification_token: String.duplicate("verify-token-", 4) <> "9f8e7d6c"
      },
      %{
        id: uuid(5, 2),
        origin: "api-v2.region-eu-central-1.finance.northwind-holdings.example.org:8443",
        ownership_state: :pending,
        ownership_method: :well_known_file,
        verification_token: "pending-token-0123456789abcdef"
      },
      %{
        id: uuid(5, 3),
        origin: "unverified-origin.example.net",
        ownership_state: :unverified,
        ownership_method: :dns_txt,
        verification_token: "unverified-token-abcdef"
      },
      %{
        id: uuid(5, 4),
        origin: "revoked-site.example.com",
        ownership_state: :revoked,
        ownership_method: :well_known_file,
        verification_token: "revoked-token-xyz"
      }
    ]

    routes = %{
      uuid(5, 1) => [
        %{
          id: uuid(6, 1),
          host_id: uuid(5, 1),
          url:
            cat.long_url <>
              "&xss=" <> URI.encode_www_form(cat.xss_literal) <> "&long=" <> cat.long_tag,
          state: :active
        },
        %{
          id: uuid(6, 2),
          host_id: uuid(5, 1),
          url:
            "https://#{long_host}/api/v1/webhooks/#{cat.german_compound}/#{cat.uuid}/callback?mode=strict",
          state: :paused
        }
      ],
      uuid(5, 2) => [
        %{
          id: uuid(6, 3),
          host_id: uuid(5, 2),
          url: cat.long_url,
          state: :paused
        }
      ],
      uuid(5, 4) => [
        %{
          id: uuid(6, 4),
          host_id: uuid(5, 4),
          url: "https://revoked-site.example.com/#{cat.long_tag}",
          state: :active
        }
      ]
    }

    %{
      hosts_read: %Read{state: :ready, owner: 0, value: hosts},
      routes_read: %Read{state: :ready, owner: 0, value: routes},
      notice: %{
        tone: :warning,
        shown?: true,
        message: "#{cat.xss_literal} · #{cat.long_paragraph}"
      },
      field_errors: %{
        "watchdog-origin" => "#{cat.french_label}: #{cat.long_url}",
        "watchdog-url-#{uuid(5, 1)}" =>
          "Address rejected: #{cat.xss_literal} (#{cat.german_compound})"
      },
      leaving: []
    }
  end

  def watchdog_assigns(:huge) do
    # 100 hosts × 10 routes = 1,000 monitored address rows
    hosts =
      Enum.map(1..100, fn hi ->
        %{
          id: uuid(5, hi),
          origin: "service-#{hi}.northwind-cluster.example.com",
          ownership_state: Enum.at([:verified, :pending, :unverified, :revoked], rem(hi, 4)),
          ownership_method: if(rem(hi, 2) == 0, do: :dns_txt, else: :well_known_file),
          verification_token: "tok-#{hi}-9f8e7d6c5b4a"
        }
      end)

    routes =
      Map.new(hosts, fn host ->
        {hi, _} =
          host.origin
          |> String.replace_prefix("service-", "")
          |> Integer.parse()

        list =
          Enum.map(1..10, fn ri ->
            %{
              id: uuid(6, (hi - 1) * 10 + ri),
              host_id: host.id,
              url: "https://#{host.origin}/v1/endpoints/route-#{ri}?check=live",
              state: if(rem(ri, 3) == 0, do: :paused, else: :active)
            }
          end)

        {host.id, list}
      end)

    %{
      hosts_read: %Read{state: :ready, owner: 0, value: hosts},
      routes_read: %Read{state: :ready, owner: 0, value: routes},
      notice: nil,
      field_errors: %{},
      leaving: []
    }
  end

  # ---------------------------------------------------------------------------
  # 6. OrdersLive (`/techtree/account/orders` & `/techtree/account/orders/:id`)
  # ---------------------------------------------------------------------------

  @spec orders_index_assigns(:worst | :empty | :one | :huge, map()) :: map()
  def orders_index_assigns(:empty, params) do
    %{
      page_title: "Orders",
      orders: [],
      orders_scope: normalize_orders_scope(params),
      agent_names: %{},
      order: nil,
      order_preflight: nil,
      action_notice: nil,
      plan_form: nil,
      report_form: nil
    }
  end

  def orders_index_assigns(:one, params) do
    order = build_order(:one, 1, :skills, :running)

    %{
      page_title: "Orders",
      orders: [order],
      orders_scope: normalize_orders_scope(params),
      agent_names: %{@wallet_a => %{name: "J"}},
      order: nil,
      order_preflight: nil,
      action_notice: nil,
      plan_form: nil,
      report_form: nil
    }
  end

  def orders_index_assigns(:worst, params) do
    cat = BreakUi.catalog()
    orders = worst_orders()

    %{
      page_title: "Orders",
      orders: orders,
      orders_scope: normalize_orders_scope(params),
      agent_names: %{
        @wallet_a => %{name: "#{cat.long_name} · #{cat.zwj_name}"},
        @wallet_b => %{name: "#{cat.rtl_name} / #{cat.vietnamese_name} / #{cat.xss_literal}"}
      },
      order: nil,
      order_preflight: nil,
      action_notice: nil,
      plan_form: nil,
      report_form: nil
    }
  end

  def orders_index_assigns(:huge, params) do
    lanes = [:skills, :evals, :environments, :models, :forecasting, :model_climb]

    states = [
      :requested,
      :checking,
      :quoted,
      :paid,
      :running,
      :review,
      :delivered,
      :failed,
      :cancelled
    ]

    orders =
      Enum.map(1..1_000, fn idx ->
        lane = Enum.at(lanes, rem(idx, length(lanes)))
        state = Enum.at(states, rem(idx, length(states)))
        build_order(:huge, idx, lane, state)
      end)

    %{
      page_title: "Orders",
      orders: orders,
      orders_scope: normalize_orders_scope(params),
      agent_names: %{@wallet_a => %{name: "Factory Runner Agent"}},
      order: nil,
      order_preflight: nil,
      action_notice: nil,
      plan_form: nil,
      report_form: nil
    }
  end

  @spec orders_show_assigns(:worst | :empty | :one | :huge, String.t()) :: map()
  def orders_show_assigns(:empty, _id) do
    %{
      page_title: "Orders",
      order: :unreadable,
      order_preflight: nil,
      agent_names: %{},
      action_notice: nil,
      plan_form: nil,
      report_form: nil
    }
  end

  def orders_show_assigns(:one, _id) do
    order = build_order(:one, 1, :skills, :delivered)

    %{
      page_title: order.title,
      order: order,
      order_preflight: SkillPreflight.from_order(order),
      agent_names: %{@wallet_a => %{name: "J"}},
      action_notice: nil,
      plan_form: nil,
      report_form: nil
    }
  end

  def orders_show_assigns(mode, id) when mode in [:worst, :huge] do
    cat = BreakUi.catalog()
    pool = worst_orders()
    order = Enum.find(pool, &(&1.id == id)) || hd(pool)

    %{
      page_title: order.title,
      order: order,
      order_preflight: SkillPreflight.from_order(order),
      agent_names: %{
        @wallet_a => %{name: "#{cat.long_name} · #{cat.zwj_name}"},
        @wallet_b => %{name: "#{cat.rtl_name} / #{cat.vietnamese_name}"}
      },
      action_notice: {"warning", "#{cat.xss_literal} · #{cat.long_paragraph}"},
      plan_form: nil,
      report_form: nil
    }
  end

  defp normalize_orders_scope(params) when is_map(params) do
    case params["scope"] || params["status"] do
      s when s in ["active", "past", "all"] -> s
      _ -> "all"
    end
  end

  defp normalize_orders_scope(_), do: "all"

  defp worst_orders do
    cat = BreakUi.catalog()

    specs = [
      {:skills, :delivered, "#{cat.german_compound} · #{cat.long_name} · #{cat.xss_literal}",
       @wallet_a, cat.epoch_dt, "stripe_checkout"},
      {:environments, :running,
       "#{cat.vietnamese_name} · #{cat.rtl_name} · #{cat.cjk_name} · #{cat.zwj_name}", @wallet_b,
       cat.future_dt, "tempo_mpp"},
      {:environments, :awaiting_payment, "#{cat.suffix_name} — #{cat.french_label}", @wallet_a,
       cat.tz_boundary_dt, "stripe_checkout"},
      {:environments, :quoted, cat.short_name, nil, cat.old_dt, "base_x402"},
      {:skills, :paid, "#{cat.emoji_name} #{cat.apostrophe_name}", @wallet_a, cat.future_dt,
       "tempo_mpp"},
      {:forecasting, :review, "#{cat.nordic_name} · #{cat.long_tag}", @wallet_b, cat.epoch_dt,
       "arc_x402"},
      {:model_climb, :awaiting_decision, cat.long_role, nil, cat.tz_boundary_dt, "base_x402"},
      {:skills, :intake, cat.lowercase_name, nil, cat.old_dt, "stripe_checkout"},
      {:evals, :requested, cat.spaced_name, nil, cat.epoch_dt, nil},
      {:environments, :checking, cat.two_letter_name, @wallet_a, cat.tz_boundary_dt, nil},
      {:skills, :failed, "Failed · #{cat.xss_literal}", @wallet_b, cat.future_dt,
       "stripe_checkout"},
      {:forecasting, :refused, "Refused · #{cat.german_compound}", nil, cat.old_dt, nil},
      {:model_climb, :expired, "Expired · #{cat.long_status}", nil, cat.epoch_dt,
       "stripe_checkout"},
      {:environments, :cancelled, "Cancelled · #{cat.french_label}", @wallet_a,
       cat.tz_boundary_dt, "stripe_checkout"}
    ]

    specs
    |> Enum.with_index(1)
    |> Enum.map(fn {{lane, state, title, wallet, dt, rail}, idx} ->
      build_worst_order(idx, lane, state, title, wallet, dt, rail)
    end)
  end

  defp build_worst_order(idx, lane, state, title, wallet, dt, rail \\ "base_x402") do
    cat = BreakUi.catalog()
    contact = worst_order_contact(idx, cat)

    base = %Order{
      id: uuid(1, idx),
      lane: lane,
      state: state,
      title: String.slice(title, 0, 200),
      success: "#{cat.xss_literal}\n#{cat.long_paragraph}",
      project_name: "proj-#{idx}-#{String.slice(cat.long_tag, 0, 40)}",
      offer: worst_offer(lane),
      payment_rail: rail,
      refund_state: worst_refund_state(state),
      payer_wallet: @wallet_a,
      treasury_wallet: @wallet_treasury,
      agent_wallet: wallet,
      customer_contact_name: contact.name,
      customer_contact_email: contact.email,
      customer_company: contact.company,
      accepted_max_cents: 1_234_567_890,
      quote_amount: 12_345_678_900_000,
      quote_scope: "#{cat.french_label} · #{cat.long_url}",
      quote_expires_at: cat.future_dt,
      payment_reference: worst_payment_ref(rail, idx, cat),
      handling_minutes: worst_handling_minutes(idx),
      external_job_id: "job-#{cat.german_compound}-#{idx}",
      preferred_model: "nvidia/#{cat.long_tag}-70b-fp8",
      collateral_urls: Enum.map(1..8, fn n -> "#{cat.long_url}&doc=#{n}" end),
      input_fileverse_ddoc_id: "ddoc-in-#{idx}-#{cat.german_compound}",
      input_fileverse_url: cat.long_url,
      material_sha256: @sha_a,
      material_size: worst_material_size(idx),
      requested_at: dt,
      checking_at: dt,
      quoted_at: dt,
      invoice_sent_at: dt,
      runbook: worst_order_runbook(lane, cat),
      live_progress: worst_live_progress(state, 16),
      human_account_id: contact.account_id
    }

    base
    |> merge_worst_order_stripe(rail, state, idx, cat)
    |> merge_worst_order_staging(state, dt)
    |> merge_worst_order_lifecycle(state, dt, cat)
    |> merge_worst_order_delivery(state == :delivered, idx, cat)
  end

  defp worst_offer(:environments), do: "environments-uplift-v1"
  defp worst_offer(:skills), do: "skills-pilot-x402-v1"
  defp worst_offer(_lane), do: "skills-pilot-v3"

  defp worst_payment_ref("stripe_checkout", idx, cat),
    do: "stripe:pi:pi_breakui_#{idx}_#{cat.german_compound}"

  defp worst_payment_ref("tempo_mpp", _idx, _cat), do: "tempo:mpp:usdc:#{@tx_hash}"
  defp worst_payment_ref("arc_x402", _idx, _cat), do: "arc:x402:usdc:#{@tx_hash}"
  defp worst_payment_ref(_rail, _idx, _cat), do: "base:x402:usdc:#{@tx_hash}"

  defp worst_refund_state(:cancelled), do: :refunded
  defp worst_refund_state(:failed), do: :refund_failed
  defp worst_refund_state(:delivered), do: :refund_due
  defp worst_refund_state(_state), do: :not_due

  defp worst_handling_minutes(1), do: 100_000
  defp worst_handling_minutes(_idx), do: 1

  defp worst_material_size(2), do: 1
  defp worst_material_size(_idx), do: 1_284_567_890

  defp worst_order_contact(idx, cat) do
    odd? = rem(idx, 2) == 1

    %{
      name: if(odd?, do: cat.long_name, else: cat.rtl_name),
      email: if(odd?, do: cat.long_email, else: cat.plus_email),
      company: if(rem(idx, 3) == 0, do: nil, else: "#{cat.german_compound} Holdings"),
      account_id: if(odd?, do: 1_284, else: 1)
    }
  end

  defp worst_order_runbook(lane, cat) do
    %Runbook{
      mode: :auto,
      auto_deliver: true,
      max_gpu_cents: 1_284_000,
      default_gpu: :H100,
      default_learning_rate: 0.0002,
      default_training_mode: :rl,
      target_effort: "high",
      env_mode: if(lane == :environments, do: "repo2rlenv", else: "synthesized_skill2env"),
      repo_url: cat.long_url
    }
  end

  defp merge_worst_order_stripe(order, "stripe_checkout", state, idx, cat) do
    %{
      order
      | payer_wallet: nil,
        treasury_wallet: nil,
        stripe_checkout_session_id: "cs_test_breakui_#{idx}_#{@sha_a}",
        stripe_payment_intent_id: "pi_test_breakui_#{idx}_#{@sha_b}",
        stripe_payment_link: worst_stripe_payment_link(state, idx),
        stripe_refund_reference: worst_stripe_refund_ref(state, idx),
        disputed_at: if(idx == 1, do: cat.epoch_dt)
    }
  end

  defp merge_worst_order_stripe(order, _rail, _state, _idx, _cat), do: order

  defp worst_stripe_payment_link(:awaiting_payment, idx),
    do: "https://checkout.stripe.com/c/pay/cs_test_breakui_#{idx}"

  defp worst_stripe_payment_link(_state, _idx), do: nil

  defp worst_stripe_refund_ref(state, idx) when state in [:cancelled, :failed],
    do: "re_test_breakui_#{idx}_0123456789abcdef"

  defp worst_stripe_refund_ref(_state, _idx), do: nil

  defp merge_worst_order_staging(order, state, dt) when state in [:review, :delivered],
    do: %{order | staged_sha256: @sha_b, staged_at: dt, staged_verdict: "improved"}

  defp merge_worst_order_staging(order, _state, _dt), do: order

  defp build_order(mode, idx, lane, state) do
    delivered? = state == :delivered

    %Order{
      id: uuid(1, idx),
      lane: lane,
      state: state,
      title: order_title(mode, idx, lane),
      success: "Pass 1 held-out case cleanly.",
      project_name: "order-#{idx}",
      offer: "skills-pilot-v3",
      payer_wallet: @wallet_a,
      treasury_wallet: @wallet_treasury,
      agent_wallet: if(rem(idx, 2) == 1, do: @wallet_a),
      accepted_max_cents: 14_900,
      amount_due_cents: if(delivered?, do: 14_900),
      quote_amount: 149_000_000,
      preferred_model: "qwen3-4b",
      collateral_urls: [],
      material_sha256: @sha_a,
      material_size: if(mode == :one, do: 1, else: 4096),
      delivered_project_id: if(delivered?, do: uuid(2, 1)),
      requested_at: ~U[2026-01-01 07:30:00Z],
      paid_at: order_paid_at(state),
      started_at: order_started_at(state),
      delivered_at: if(delivered?, do: ~U[2026-01-01 08:00:00Z]),
      runbook: %Runbook{},
      live_progress: order_live_progress(mode, state),
      human_account_id: 0
    }
  end

  # ---------------------------------------------------------------------------
  # 7. OrderTrackLive (`/techtree/track/:id`)
  # ---------------------------------------------------------------------------

  @spec order_track_assigns(:worst | :empty | :one | :huge, String.t()) :: map()
  def order_track_assigns(:empty, id) do
    %{
      page_title: "Live Uplift Tracker — Techtree",
      order_id: id,
      auth_mode: :locked,
      signed_in_human?: false,
      token_error: nil,
      status_token: nil,
      claim_notice: nil,
      order: nil,
      preflight: nil,
      skill_diff: nil,
      intake_cases: %{},
      autofa_diagnosis: nil,
      delivered_manifest: nil,
      delivered_report_html: nil,
      delivered_sha256: nil,
      delivered_size: nil,
      agent_name: nil,
      selected_case: nil
    }
  end

  def order_track_assigns(:one, _id) do
    order = build_order(:one, 1, :skills, :delivered)
    cases = [build_case(:one, 1)]

    manifest = %{
      "verdict" => "improved",
      "summary" => %{
        "original" => %{"solved" => 0, "attempts" => 1},
        "selected" => %{"solved" => 1, "attempts" => 1},
        "regressions" => 1,
        "pass_bar" => 1.0,
        "pass_bar_met" => true,
        "final_cases" => 1,
        "repeats" => 1
      },
      "setup" => %{
        "model" => "qwen3-4b",
        "split" => %{"working" => 1, "selection" => 1, "final" => 1}
      },
      "cases" => cases
    }

    diff =
      SkillDiff.build("# Skill\nRule 1\n", "# Skill\nRule 1 updated\n",
        rationale: [%{label: "Single edit", detail: "Tightened 1 rule on 1 case."}]
      )

    %{
      page_title: "#{order.title} — Live Uplift Tracker",
      order_id: order.id,
      auth_mode: :owner,
      signed_in_human?: true,
      token_error: nil,
      status_token: nil,
      claim_notice: nil,
      order: order,
      preflight:
        SkillPreflight.from_order(order, %{case_count: 1, skill_md: "# Skill\n"}, manifest),
      skill_diff: diff,
      intake_cases: %{"case-1" => %{prompt: "One prompt.", answer: "1", wrong: "0"}},
      autofa_diagnosis: nil,
      delivered_manifest: manifest,
      delivered_report_html: PublicDocuments.html("## Report\n\n1 case verified."),
      delivered_sha256: @sha_a,
      delivered_size: 1,
      agent_name: "J",
      selected_case: nil
    }
  end

  def order_track_assigns(:worst, "break-ui-env-order") do
    cat = BreakUi.catalog()

    order =
      build_worst_order(
        2,
        :environments,
        :delivered,
        "#{cat.german_compound} Env · #{cat.rtl_name} · #{cat.xss_literal}",
        @wallet_b,
        cat.epoch_dt,
        "stripe_checkout"
      )
      |> Map.merge(%{
        delivered_project_id: nil,
        disputed_at: cat.future_dt,
        refund_state: :refund_failed,
        refund_cents: 1_234_567_890,
        refunded_at: nil
      })

    %{
      page_title: "#{order.title} — Live Uplift Tracker",
      order_id: order.id,
      auth_mode: :owner,
      signed_in_human?: true,
      token_error: nil,
      status_token: nil,
      claim_notice: "#{cat.xss_literal} · #{cat.long_url}",
      order: order,
      preflight: nil,
      skill_diff: nil,
      intake_cases: %{},
      autofa_diagnosis: nil,
      delivered_manifest: nil,
      delivered_report_html: nil,
      delivered_sha256: @sha_b,
      delivered_size: 1_284_567_890,
      agent_name: "#{cat.vietnamese_name} · #{cat.rtl_name}",
      selected_case: nil
    }
  end

  def order_track_assigns(:worst, _id) do
    cat = BreakUi.catalog()
    order = hd(worst_orders())
    cases = worst_cases()
    intake_cases = worst_intake_cases(cases)

    manifest = %{
      "verdict" => "improved",
      "summary" => %{
        "original" => %{"solved" => 0, "attempts" => 100},
        "selected" => %{"solved" => 142, "attempts" => 100},
        "regressions" => cat.huge_int,
        "pass_bar" => 0.90,
        "pass_bar_met" => false,
        "final_cases" => cat.huge_int,
        "repeats" => 10
      },
      "setup" => %{
        "model" => "nvidia/#{cat.long_tag}-70b-instruct-fp8",
        "split" => %{"working" => 2, "selection" => 1, "final" => 2}
      },
      "cases" => cases
    }

    diff = worst_skill_diff()
    preflight = worst_preflight(order, manifest)

    %{
      page_title: "#{order.title} — Live Uplift Tracker",
      order_id: order.id,
      auth_mode: :owner,
      signed_in_human?: true,
      token_error: nil,
      status_token: nil,
      claim_notice: "#{cat.xss_literal} · #{cat.long_paragraph}",
      order: order,
      preflight: preflight,
      skill_diff: diff,
      intake_cases: intake_cases,
      autofa_diagnosis: nil,
      delivered_manifest: manifest,
      delivered_report_html: PublicDocuments.html(worst_report_markdown()),
      delivered_sha256: @sha_a,
      delivered_size: 1_284_567_890,
      agent_name: "#{cat.long_name} · #{cat.zwj_name}",
      selected_case: hd(cases)["id"]
    }
  end

  def order_track_assigns(:huge, _id) do
    order =
      build_worst_order(
        1,
        :skills,
        :delivered,
        "1,000-Case Stress Uplift Run",
        @wallet_a,
        ~U[2026-01-01 07:30:00Z]
      )
      |> Map.put(:live_progress, worst_live_progress(:delivered, 60))

    cases = Enum.map(1..1_000, &build_case(:huge, &1))

    manifest = %{
      "verdict" => "improved",
      "summary" => %{
        "original" => %{"solved" => 400, "attempts" => 1_000},
        "selected" => %{"solved" => 912, "attempts" => 1_000},
        "regressions" => 14,
        "pass_bar" => 0.85,
        "pass_bar_met" => true,
        "final_cases" => 1_000,
        "repeats" => 3
      },
      "setup" => %{
        "model" => "qwen3-4b",
        "split" => %{"working" => 1_000, "selection" => 500, "final" => 1_000}
      },
      "cases" => cases
    }

    %{
      page_title: "#{order.title} — Live Uplift Tracker",
      order_id: order.id,
      auth_mode: :owner,
      signed_in_human?: true,
      token_error: nil,
      status_token: nil,
      claim_notice: nil,
      order: order,
      preflight:
        SkillPreflight.from_order(order, %{case_count: 1_000, skill_md: "# Skill\n"}, manifest),
      skill_diff:
        SkillDiff.build(
          "# Batch Stress Skill\nRule 1: verify held-out split.\n",
          "# Batch Stress Skill\nRule 1: verify frozen held-out split before release.\n",
          rationale: [%{label: "Batch verification", detail: "Validated across 1,000 cases."}]
        ),
      intake_cases: %{},
      autofa_diagnosis: nil,
      delivered_manifest: manifest,
      delivered_report_html:
        PublicDocuments.html(
          "## 1,000-case stress verification report\n\nAll 1,000 held-out cases rendered."
        ),
      delivered_sha256: @sha_a,
      delivered_size: 256_000_000,
      agent_name: "Batch Evaluator",
      selected_case: nil
    }
  end

  # ---------------------------------------------------------------------------
  # 8. ProjectsLive (`/techtree/account/projects` & `/techtree/account/projects/:id`)
  # ---------------------------------------------------------------------------

  @spec projects_index_assigns(:worst | :empty | :one | :huge) :: map()
  def projects_index_assigns(:empty) do
    %{page_title: "Projects", projects: [], project: nil}
  end

  def projects_index_assigns(:one) do
    %{
      page_title: "Projects",
      projects: [build_project(:one, 1, :skills, :improved)],
      project: nil
    }
  end

  def projects_index_assigns(:worst) do
    %{page_title: "Projects", projects: worst_projects(), project: nil}
  end

  def projects_index_assigns(:huge) do
    lines = [:skills, :evals, :environments, :models, :forecasting, :model_climb]

    verdicts = [
      :improved,
      :inconclusive,
      :not_improved,
      :pass_bar_met,
      :pass_bar_not_met,
      :completed,
      :insufficient_tasks
    ]

    projects =
      Enum.map(1..1_000, fn idx ->
        line = Enum.at(lines, rem(idx, length(lines)))
        verdict = Enum.at(verdicts, rem(idx, length(verdicts)))
        build_project(:huge, idx, line, verdict)
      end)

    %{page_title: "Projects", projects: projects, project: nil}
  end

  @spec projects_show_assigns(:worst | :empty | :one | :huge, String.t()) :: map()
  def projects_show_assigns(:empty, _id) do
    %{
      page_title: "Projects",
      project: :unreadable,
      adoption_order_id: AsyncResult.ok(nil),
      skill_diff: nil,
      intake_cases: %{},
      skill_preflight: nil,
      order_live_progress: %{},
      selected_case: nil
    }
  end

  def projects_show_assigns(:one, _id) do
    project = build_project(:one, 1, :skills, :improved)

    %{
      page_title: project.title,
      project: project,
      adoption_order_id: AsyncResult.ok(uuid(1, 1)),
      skill_diff:
        SkillDiff.build("# Skill\nOld line\n", "# Skill\nNew line\n",
          rationale: [%{label: "Single fix", detail: "Fixed 1 failure mode."}]
        ),
      intake_cases: %{"case-1" => %{prompt: "Single case.", answer: "yes", wrong: "no"}},
      skill_preflight:
        SkillPreflight.assess(%{
          case_count: 1,
          skill_md: "# Skill\n",
          setup: project.manifest["setup"]
        }),
      order_live_progress: %{},
      selected_case: nil
    }
  end

  def projects_show_assigns(:worst, id) do
    pool = worst_projects()
    project = Enum.find(pool, &(&1.id == id)) || hd(pool)
    cases = get_in(project.manifest, ["cases"]) || []

    %{
      page_title: project.title,
      project: project,
      adoption_order_id: AsyncResult.ok(uuid(1, 1)),
      skill_diff: if(project.line == :skills, do: worst_skill_diff()),
      intake_cases: worst_intake_cases(cases),
      skill_preflight:
        if(project.line == :skills,
          do: worst_preflight(hd(worst_orders()), project.manifest)
        ),
      order_live_progress: worst_live_progress(:delivered, 12),
      selected_case: first_case_id(cases)
    }
  end

  def projects_show_assigns(:huge, _id) do
    cases = Enum.map(1..1_000, &build_case(:huge, &1))

    project =
      build_project(:huge, 1, :skills, :improved)
      |> update_in([Access.key(:manifest)], fn m ->
        Map.put(m, "cases", cases)
      end)

    %{
      page_title: project.title,
      project: project,
      adoption_order_id: AsyncResult.ok(uuid(1, 1)),
      skill_diff: worst_skill_diff(),
      intake_cases: %{},
      skill_preflight:
        SkillPreflight.assess(%{
          case_count: 1_000,
          skill_md: "# Skill\n",
          setup: project.manifest["setup"]
        }),
      order_live_progress: worst_live_progress(:delivered, 24),
      selected_case: nil
    }
  end

  defp worst_projects do
    cat = BreakUi.catalog()
    cases = worst_cases()

    skills_manifest = %{
      "schema" => "uplift-package/2",
      "success" => "#{cat.xss_literal} · #{cat.long_paragraph}",
      "summary" => %{
        "original" => %{"solved" => 0, "attempts" => 100},
        "selected" => %{"solved" => 142, "attempts" => 100},
        "difference" => 142,
        "p_value" => 0.0001,
        "pass_bar" => 1.05,
        "pass_bar_met" => true,
        "regressions" => cat.huge_int,
        "final_cases" => cat.huge_int,
        "repeats" => 10
      },
      "cases" => cases,
      "selection" => [
        %{
          "candidate" => "original",
          "solved" => 0,
          "attempts" => 1_284,
          "selected" => false,
          "refused" => false
        },
        %{
          "candidate" => "rewrite",
          "solved" => 642,
          "attempts" => 1_284,
          "selected" => false,
          "refused" => true
        },
        %{
          "candidate" => "skillopt",
          "solved" => 1_284,
          "attempts" => 1_284,
          "selected" => true,
          "refused" => false
        }
      ],
      "setup" => %{
        "model" => "nvidia/#{cat.long_tag}-70b-instruct-fp8",
        "tools" => [
          %{
            "maker" => cat.long_name,
            "name" => cat.german_compound,
            "version" => "9.99.99-rc.123456"
          }
        ],
        "limits" => %{
          "time_limit_seconds" => 1,
          "max_turns" => cat.huge_int,
          "max_output_tokens" => cat.million
        },
        "split" => %{"working" => 1, "selection" => cat.huge_int, "final" => cat.million}
      },
      "rerun_test" => %{
        "scoring" => %{
          "direction" => "higher_is_better",
          "rule" => cat.german_compound,
          "delta" => cat.float_noise,
          "relative_improvement" => 1.42,
          "n_origins" => cat.huge_int,
          "paired_test" => "diebold_mariano_hln_hac",
          "dm_stat" => cat.neg_num,
          "p_value" => cat.float_noise,
          "baseline_metrics" => %{"brier" => cat.float_noise},
          "candidate_metrics" => %{"brier" => 0.01}
        },
        "replacement" => %{
          "recommendation" => "replace",
          "current_model" => "openai/gpt-5.4-#{cat.german_compound}",
          "candidate_model" => "nvidia/nemotron-4b-#{cat.long_tag}",
          "current_pass_rate" => 0.30000000000000004,
          "candidate_pass_rate" => 1.42,
          "current_cost_per_1k_usd" => cat.big_money,
          "proposed_cost_per_1k_usd" => 0.42,
          "speedup_x" => 1284.5,
          "token_reduction_x" => 42.3,
          "monthly_savings_usd" => cat.big_money,
          "monthly_volume" => cat.million
        }
      },
      "files" => [
        %{"path" => "SKILL.md", "size" => 1_284},
        %{"path" => "serve/#{cat.filename}", "size" => 12_345_678}
      ]
    }

    specs = [
      {:skills, :improved, "#{cat.german_compound} · #{cat.long_name} · #{cat.xss_literal}",
       cat.epoch_dt, skills_manifest},
      {:evals, :pass_bar_met, "#{cat.vietnamese_name} · #{cat.rtl_name} · #{cat.cjk_name}",
       cat.future_dt,
       %{
         "success" => cat.french_label,
         "rerun_test" => %{
           "cases" => [%{"id" => "1"}],
           "repeats" => 1,
           "pass_bar" => 0.9,
           "models" => [%{"name" => cat.long_tag}],
           "settings" => %{"time_limit_seconds" => 1}
         }
       }},
      {:environments, :completed, "#{cat.suffix_name} — #{cat.zwj_name}", cat.tz_boundary_dt,
       %{
         "success" => cat.long_url,
         "rerun_test" => %{
           "tasks" => [%{"id" => "t1"}],
           "sound_bar" => 1.0,
           "images" => ["ghcr.io/regents/#{cat.long_tag}:sha256-#{@sha_a}"],
           "baseline" => %{"model" => cat.long_tag, "mode" => "offline", "repeats" => 1}
         }
       }},
      {:models, :not_improved, cat.short_name, cat.old_dt,
       %{
         "success" => cat.multiline,
         "rerun_test" => %{
           "prompt_mode" => "no_skill",
           "source_verified" => false,
           "training" => %{
             "mode" => "rl",
             "steps" => cat.huge_int,
             "batch_size" => 128,
             "seq_len" => 32_768,
             "thinking" => true
           },
           "source_weights" => %{"repository" => "org/#{cat.long_tag}", "revision" => @sha_a}
         }
       }},
      {:forecasting, :inconclusive, "#{cat.emoji_name} #{cat.apostrophe_name}", cat.future_dt,
       %{
         "success" => cat.long_paragraph,
         "rerun_test" => %{
           "walk_forward" => %{"horizon" => 1, "step_size" => 1},
           "signal_contract" => %{
             "license" => cat.long_status,
             "schema" => cat.german_compound,
             "model" => cat.long_tag
           }
         }
       }},
      {:evals, :pass_bar_not_met, cat.nordic_name, cat.epoch_dt, %{"success" => cat.long_email}},
      {:environments, :insufficient_tasks, cat.long_role, cat.old_dt,
       %{"success" => cat.xss_literal}},
      {:model_climb, :improved, "#{cat.french_label} · #{cat.long_tag}", cat.tz_boundary_dt,
       %{"success" => cat.long_url}}
    ]

    specs
    |> Enum.with_index(1)
    |> Enum.map(fn {{line, verdict, title, dt, manifest}, idx} ->
      %{
        id: uuid(2, idx),
        title: String.slice(title, 0, 200),
        line: line,
        verdict: verdict,
        manifest: manifest,
        report_md: worst_report_markdown(),
        package_sha256: @sha_a,
        package_size: if(idx == 1, do: 1_284_567_890, else: 1),
        customer_name: cat.long_name,
        delivered_at: dt,
        delivered_by_name: cat.suffix_name,
        withdrawn_at: nil,
        human_account_id: 0
      }
    end)
  end

  defp build_project(mode, idx, line, verdict) do
    manifest =
      if line == :skills do
        %{
          "schema" => "uplift-package/2",
          "success" => "Single case uplift.",
          "summary" => %{
            "original" => %{"solved" => 0, "attempts" => 1},
            "selected" => %{"solved" => 1, "attempts" => 1},
            "difference" => 1,
            "p_value" => 0.01,
            "pass_bar" => 0.8,
            "pass_bar_met" => true,
            "regressions" => 1,
            "final_cases" => 1,
            "repeats" => 1
          },
          "cases" => [build_case(:one, 1)],
          "selection" => [
            %{
              "candidate" => "original",
              "solved" => 0,
              "attempts" => 1,
              "selected" => false,
              "refused" => false
            },
            %{
              "candidate" => "skillopt",
              "solved" => 1,
              "attempts" => 1,
              "selected" => true,
              "refused" => false
            }
          ],
          "setup" => %{
            "model" => "qwen3-4b",
            "tools" => [],
            "limits" => %{"time_limit_seconds" => 1},
            "split" => %{"working" => 1, "selection" => 1, "final" => 1}
          },
          "files" => [%{"path" => "SKILL.md", "size" => 1}]
        }
      else
        %{"schema" => "uplift-package/2", "success" => "Project ##{idx}."}
      end

    %{
      id: uuid(2, idx),
      title:
        if(mode == :one, do: "Single Skill Project", else: "Delivered Project ##{idx} (#{line})"),
      line: line,
      verdict: verdict,
      manifest: manifest,
      report_md: "## Summary\n\nDelivered project ##{idx}.",
      package_sha256: @sha_a,
      package_size: if(mode == :one, do: 1, else: 4096),
      customer_name: "J",
      delivered_at: ~U[2026-01-01 07:30:00Z],
      delivered_by_name: "Techtree",
      withdrawn_at: nil,
      human_account_id: 0
    }
  end

  # ---------------------------------------------------------------------------
  # 9. ChangelogLive (`/techtree/changelog`)
  # ---------------------------------------------------------------------------

  @spec changelog_assigns(:worst | :empty | :one | :huge) :: map()
  def changelog_assigns(:empty) do
    %{changelog_html: ""}
  end

  def changelog_assigns(:one) do
    {html, _} = RegentBlog.markdown("## 2026-01-01\n\n- Single release note item.\n")
    %{changelog_html: html}
  end

  def changelog_assigns(:worst) do
    cat = BreakUi.catalog()

    md = """
    ## 2027-03-15 — #{cat.german_compound} · #{cat.long_name} · #{cat.vietnamese_name} · #{cat.rtl_name} · #{cat.cjk_name} · #{cat.zwj_name}

    Literal XSS payload check: `#{cat.xss_literal}` and inline text #{cat.xss_literal}

    Unbreakable URL: #{cat.long_url} and email: #{cat.long_email}

    ![Broken 404 architecture diagram](#{cat.broken_img})

    #{cat.long_paragraph}

    | Release / #{cat.german_compound} | Author | Cost | Lift | Noise | Date |
    | --- | --- | --- | --- | --- | --- |
    | #{cat.long_tag} | #{cat.suffix_name} | $12,345,678.90 | 142% | 0.30000000000000004 | 1970-01-01 |
    | #{cat.french_label} | #{cat.rtl_name} | -$42.50 | -3% | 1,000,000 | 2027-03-15 |

    ```bash
    regents call techtree_orders_show --url #{cat.long_url} --owner "#{cat.long_name}" --tag #{cat.long_tag}
    ```

    ## 1970-01-01 — #{cat.short_name}

    - #{cat.multiline}
    """

    {html, _} = RegentBlog.markdown(md)
    %{changelog_html: html}
  end

  def changelog_assigns(:huge) do
    md =
      1..1_000
      |> Enum.map_join("\n\n", fn idx ->
        "## Release v0.#{idx}.0 — 2026-01-01\n\n- Shipped stress verification entry ##{idx} (`break-ui-huge-#{idx}`)."
      end)

    {html, _} = RegentBlog.markdown(md)
    %{changelog_html: html}
  end

  # ---------------------------------------------------------------------------
  # 10. AdminPilotsLive (`/showcase/break-ui/admin-pilots` & `/:id`)
  # ---------------------------------------------------------------------------

  @spec admin_pilots_index_assigns(:demo | :worst | :empty | :one | :huge, map()) :: map()
  def admin_pilots_index_assigns(:empty, _params) do
    %{
      order: nil,
      orders: [],
      filtered_orders: [],
      stalled_paid_orders: [],
      state_filter: "all",
      promo_slots: %{price_usdc: "1.00", slots_used: 0, max_slots: 100, open: true},
      envs_slots: %{price_usdc: "10.00", slots_used: 0, max_slots: 100, open: true},
      quarantined_webhooks_count: 0,
      quarantined_webhooks: [],
      overdue_refund_orders: [],
      stripe_configured?: false,
      fileverse_enabled?: false,
      outreach: [],
      figures: [],
      dod: %{
        paid_pilots: 0,
        paid_target: 5,
        adopted_pilots: 0,
        adopted_target: 3,
        repeat_paid_teams: 0,
        repeat_target: 1,
        negative_diagnostics_paid: 0
      },
      enquiries: [],
      selected_enquiry: nil
    }
  end

  def admin_pilots_index_assigns(:one, _params) do
    order =
      build_order(:one, 1, :skills, :paid)
      |> Map.merge(%{
        payment_rail: "stripe_checkout",
        started_at: ~U[2026-01-01 07:32:00Z],
        customer_contact_name: "J",
        customer_contact_email: "a@b.test",
        customer_company: "Jo",
        handling_minutes: 1
      })

    outreach = [
      %{
        id: uuid(3, 1),
        company: "Jo",
        lane: :skills,
        stage: :contacted,
        contact_name: "J",
        agent_setup: "Claude Code",
        notes: "1 case"
      }
    ]

    enquiries = [
      %{
        id: uuid(4, 1),
        name: "J",
        email: "a@b.test",
        company: nil,
        service: :skills,
        goal: "Single case uplift."
      }
    ]

    %{
      order: nil,
      orders: [order],
      filtered_orders: [order],
      stalled_paid_orders: [order],
      state_filter: "all",
      promo_slots: %{price_usdc: "1.00", slots_used: 1, max_slots: 1, open: false},
      envs_slots: %{price_usdc: "10.00", slots_used: 1, max_slots: 1, open: false},
      quarantined_webhooks_count: 1,
      quarantined_webhooks: [
        %{
          id: uuid(5, 1),
          event_id: "evt_one_001",
          event_type: "checkout.session.completed",
          error_reason: "signature_invalid",
          received_at: ~U[2026-01-01 07:35:00Z],
          attempt_count: 1,
          replay_error: nil
        }
      ],
      overdue_refund_orders: [],
      stripe_configured?: true,
      fileverse_enabled?: true,
      outreach: outreach,
      figures: [
        {"Qualified Outreach", 1},
        {"Orders Requested", 1},
        {"Delivered", 0},
        {"Adopted", 0},
        {"Minutes", 1},
        {"Avg Contribution", "$1.00"}
      ],
      dod: %{
        paid_pilots: 1,
        paid_target: 5,
        adopted_pilots: 1,
        adopted_target: 3,
        repeat_paid_teams: 1,
        repeat_target: 1,
        negative_diagnostics_paid: 1
      },
      enquiries: enquiries,
      selected_enquiry: nil
    }
  end

  def admin_pilots_index_assigns(:demo, _params) do
    orders = [
      build_order(:demo, 1, :skills, :paid)
      |> Map.merge(%{
        payment_rail: "stripe_checkout",
        offer: "skills-pilot-x402-v1",
        accepted_max_cents: 100
      }),
      build_order(:demo, 2, :environments, :running)
      |> Map.merge(%{
        payment_rail: "tempo_mpp",
        offer: "environments-uplift-v1",
        accepted_max_cents: 1_000
      }),
      build_order(:demo, 3, :skills, :delivered)
      |> Map.merge(%{
        payment_rail: "base_x402",
        offer: "skills-pilot-x402-v1",
        accepted_max_cents: 100
      })
    ]

    %{
      order: nil,
      orders: orders,
      filtered_orders: orders,
      stalled_paid_orders: [],
      state_filter: "all",
      promo_slots: %{price_usdc: "1.00", slots_used: 12, max_slots: 100, open: true},
      envs_slots: %{price_usdc: "10.00", slots_used: 4, max_slots: 100, open: true},
      quarantined_webhooks_count: 0,
      quarantined_webhooks: [],
      overdue_refund_orders: [],
      stripe_configured?: true,
      fileverse_enabled?: true,
      outreach: [],
      figures: [
        {"Qualified Outreach", 2},
        {"Orders Requested", 3},
        {"Delivered", 1},
        {"Adopted", 0},
        {"Minutes", 15},
        {"Avg Contribution", "$12.00"}
      ],
      dod: %{
        paid_pilots: 3,
        paid_target: 5,
        adopted_pilots: 1,
        adopted_target: 3,
        repeat_paid_teams: 1,
        repeat_target: 1,
        negative_diagnostics_paid: 0
      },
      enquiries: [],
      selected_enquiry: nil
    }
  end

  def admin_pilots_index_assigns(:worst, _params) do
    cat = BreakUi.catalog()
    orders = worst_orders()

    outreach = [
      %{
        id: uuid(3, 1),
        company: "#{cat.german_compound} · #{cat.xss_literal}",
        lane: :environments,
        stage: :committed,
        contact_name: cat.long_name,
        agent_setup: "#{cat.long_role} · #{cat.long_email}",
        notes: cat.long_paragraph
      },
      %{
        id: uuid(3, 2),
        company: "#{cat.rtl_name} / #{cat.vietnamese_name} / #{cat.zwj_name}",
        lane: :skills,
        stage: :replied,
        contact_name: cat.short_name,
        agent_setup: cat.long_url,
        notes: cat.multiline
      }
    ]

    enquiries = [
      %{
        id: uuid(4, 1),
        name: cat.long_name,
        email: cat.long_email,
        company: nil,
        service: :environments,
        goal: "#{cat.xss_literal} · #{cat.long_url}"
      },
      %{
        id: uuid(4, 2),
        name: cat.rtl_name,
        email: cat.plus_email,
        company: cat.german_compound,
        service: :skills,
        goal: cat.long_paragraph
      }
    ]

    %{
      order: nil,
      orders: orders,
      filtered_orders: orders,
      stalled_paid_orders: Enum.take(orders, 4),
      state_filter: "all",
      promo_slots: %{
        price_usdc: "1.00",
        slots_used: cat.huge_int,
        max_slots: cat.million,
        open: true
      },
      envs_slots: %{
        price_usdc: "10.00",
        slots_used: cat.huge_int,
        max_slots: cat.million,
        open: true
      },
      quarantined_webhooks_count: cat.huge_int,
      quarantined_webhooks: [
        %{
          id: uuid(5, 1),
          event_id: "evt_#{cat.german_compound}",
          event_type: "checkout.session.async_payment_succeeded",
          error_reason: "signature_invalid",
          received_at: cat.epoch_dt,
          attempt_count: 999,
          replay_error: "#{cat.xss_literal} · #{cat.long_url}"
        }
      ],
      overdue_refund_orders: Enum.take(orders, 2),
      stripe_configured?: true,
      fileverse_enabled?: true,
      outreach: outreach,
      figures: [
        {"Qualified Outreach", cat.huge_int},
        {"Orders Requested", cat.million},
        {"Delivered", cat.huge_int},
        {"Adopted", cat.huge_int},
        {"Minutes", 100_000},
        {"Avg Contribution", "-$12,345,678.90"}
      ],
      dod: %{
        paid_pilots: 1_284,
        paid_target: 5,
        adopted_pilots: -3,
        adopted_target: 3,
        repeat_paid_teams: 142,
        repeat_target: 1,
        negative_diagnostics_paid: 1_000_000
      },
      enquiries: enquiries,
      selected_enquiry: nil
    }
  end

  def admin_pilots_index_assigns(:huge, _params) do
    lanes = [:skills, :environments, :evals, :models, :forecasting, :model_climb]
    states = [:paid, :running, :review, :delivered, :failed, :cancelled, :awaiting_payment]
    rails = ["stripe_checkout", "tempo_mpp", "base_x402", "arc_x402"]

    orders =
      Enum.map(1..1_000, fn idx ->
        lane = Enum.at(lanes, rem(idx, length(lanes)))
        state = Enum.at(states, rem(idx, length(states)))
        rail = Enum.at(rails, rem(idx, length(rails)))

        build_order(:huge, idx, lane, state)
        |> Map.put(:payment_rail, rail)
      end)

    outreach =
      Enum.map(1..200, fn idx ->
        %{
          id: uuid(3, idx),
          company: "Enterprise Team ##{idx}",
          lane: Enum.at(lanes, rem(idx, length(lanes))),
          stage: :contacted,
          contact_name: "Contact ##{idx}",
          agent_setup: "Claude Code + Gemini",
          notes: "Outreach note ##{idx}"
        }
      end)

    enquiries =
      Enum.map(1..200, fn idx ->
        %{
          id: uuid(4, idx),
          name: "Founder ##{idx}",
          email: "founder#{idx}@example.test",
          company: "Org ##{idx}",
          service: Enum.at(lanes, rem(idx, length(lanes))),
          goal: "Enquiry goal ##{idx}"
        }
      end)

    %{
      order: nil,
      orders: orders,
      filtered_orders: orders,
      stalled_paid_orders: [],
      state_filter: "all",
      promo_slots: %{price_usdc: "1.00", slots_used: 1_000, max_slots: 10_000, open: true},
      envs_slots: %{price_usdc: "10.00", slots_used: 500, max_slots: 10_000, open: true},
      quarantined_webhooks_count: 1_284,
      quarantined_webhooks: [],
      overdue_refund_orders: [],
      stripe_configured?: true,
      fileverse_enabled?: true,
      outreach: outreach,
      figures: [
        {"Qualified Outreach", 200},
        {"Orders Requested", 1_000},
        {"Delivered", 142},
        {"Adopted", 42},
        {"Minutes", 1_284},
        {"Avg Contribution", "$420.00"}
      ],
      dod: %{
        paid_pilots: 500,
        paid_target: 5,
        adopted_pilots: 42,
        adopted_target: 3,
        repeat_paid_teams: 12,
        repeat_target: 1,
        negative_diagnostics_paid: 18
      },
      enquiries: enquiries,
      selected_enquiry: nil
    }
  end

  @spec admin_pilots_show_assigns(:demo | :worst | :empty | :one | :huge, String.t()) :: map()
  def admin_pilots_show_assigns(:empty, _id) do
    %{
      order: nil,
      skills_promo?: false,
      lane: :skills,
      model_tier: "standard",
      attempt_notes: [],
      staged_env_evolution: nil,
      refund: nil,
      stripe_configured?: false,
      fileverse_enabled?: false
    }
  end

  def admin_pilots_show_assigns(:one, _id) do
    order =
      build_order(:one, 1, :environments, :running)
      |> Map.merge(%{
        payment_rail: "stripe_checkout",
        offer: "environments-uplift-v1",
        accepted_max_cents: 1_000,
        stripe_checkout_session_id: "cs_test_one_001",
        stripe_payment_intent_id: "pi_test_one_001",
        material_size: 1,
        handling_minutes: 1,
        customer_contact_name: "J",
        customer_contact_email: "a@b.test",
        customer_company: nil
      })

    %{
      order: order,
      skills_promo?: false,
      lane: order.lane,
      model_tier: "standard",
      attempt_notes: [],
      staged_env_evolution: nil,
      refund: nil,
      stripe_configured?: true,
      fileverse_enabled?: true
    }
  end

  def admin_pilots_show_assigns(:demo, _id) do
    order =
      build_order(:demo, 1, :environments, :delivered)
      |> Map.merge(%{
        payment_rail: "stripe_checkout",
        offer: "environments-uplift-v1",
        accepted_max_cents: 1_000,
        stripe_checkout_session_id: "cs_test_demo_001",
        stripe_payment_intent_id: "pi_test_demo_001",
        customer_contact_name: "Jane Doe",
        customer_contact_email: "jane@example.com",
        customer_company: "Acme AI",
        handling_minutes: 15
      })

    %{
      order: order,
      skills_promo?: false,
      lane: order.lane,
      model_tier: "standard",
      attempt_notes: [],
      staged_env_evolution: nil,
      refund: nil,
      stripe_configured?: true,
      fileverse_enabled?: true
    }
  end

  def admin_pilots_show_assigns(mode, id) when mode in [:worst, :huge] do
    cat = BreakUi.catalog()
    pool = worst_orders()
    base = Enum.find(pool, &(&1.id == id)) || hd(pool)

    order =
      Map.merge(base, %{
        cogs_cap_cents: 123_456_789,
        call_at: cat.epoch_dt,
        call_notes: "#{cat.xss_literal}\n#{cat.long_paragraph}",
        failure_accounting: %{
          "stop_reason" => cat.german_compound,
          "cap_cents" => 1_234_567_890,
          "reserved_cents" => 123_456_789,
          "accounted_cents" => 42_500
        },
        staged_report: worst_report_markdown(),
        manual_refund_note: "#{cat.xss_literal} · #{cat.long_url}"
      })

    notes = [
      %{
        plan: %{
          "family" => cat.german_compound,
          "variant" => cat.long_tag,
          "hypothesis" => "#{cat.xss_literal} · #{cat.long_paragraph}",
          "test" => cat.french_label,
          "score_before" => cat.float_noise
        },
        result: %{
          "decision" => "keep",
          "score" => 0.30000000000000004,
          "retained_score" => 0.9999999999999
        },
        plan_sha: @sha_a,
        result_sha: @sha_b
      }
    ]

    env_evo = %{
      "frozen_final_sha256" => @sha_a,
      "frozen_final_untouched" => true,
      "skillevaluator_score_before" => 0.30000000000000004,
      "skillevaluator_score_after" => 99.99999999,
      "regression_probes_added" => 1_284,
      "initial" => %{
        "qualified_cases" => 1,
        "splits" => %{"working" => 1_284, "selection" => 1_284, "frozen_final" => 1_000_000},
        "size" => %{"compressed_bytes" => 1_284_567}
      },
      "final" => %{
        "size" => %{"compressed_bytes" => 2_560_000},
        "regression_probes" => [
          %{
            "id" => "probe-#{cat.german_compound}",
            "category" => cat.long_tag,
            "targeted_rule" => "#{cat.xss_literal} · #{cat.long_url}",
            "checks_count" => 1_284
          }
        ]
      }
    }

    %{
      order: order,
      skills_promo?: false,
      lane: order.lane,
      model_tier: "standard",
      attempt_notes: notes,
      staged_env_evolution: env_evo,
      refund: nil,
      stripe_configured?: true,
      fileverse_enabled?: true
    }
  end

  # ---------------------------------------------------------------------------
  # 11. ServiceLive (`/techtree/services/skills` & `/techtree/services/environments`)
  # ---------------------------------------------------------------------------

  @spec service_assigns(:worst | :empty | :one | :huge, map()) :: map()
  def service_assigns(:empty, _service), do: %{comparisons: []}

  def service_assigns(:one, _service), do: %{comparisons: [build_comparison(:one, 1)]}

  def service_assigns(:worst, service) do
    cat = BreakUi.catalog()

    base = %{
      service: %{
        service
        | name: "#{service.name} · #{cat.german_compound} · #{cat.rtl_name}",
          promise: "#{cat.xss_literal} #{cat.long_paragraph}"
      },
      comparisons: worst_comparisons()
    }

    cond do
      service.id == :environments ->
        Map.merge(base, %{
          env_repo_url: cat.long_url,
          env_title: "#{cat.german_compound} · #{cat.rtl_name}",
          env_contact_email: cat.long_email,
          env_form_error: "#{cat.xss_literal} · #{cat.long_paragraph}"
        })

      service.id == :skills ->
        curr = "# #{cat.german_compound}\n#{cat.long_paragraph}\n#{cat.xss_literal}"

        prop =
          "# #{cat.rtl_name} / #{cat.cjk_name}\n#{cat.long_paragraph}\n- Added rule: #{cat.long_url}"

        Map.merge(base, %{
          instant_studio_mode: "adoption_gate",
          instant_current_skill_md: curr,
          instant_proposed_skill_md: prop,
          instant_gate_preview: AdoptionGate.preview_gate(curr, prop, ""),
          instant_form_error: "#{cat.xss_literal} · #{cat.long_email}"
        })

      true ->
        base
    end
  end

  def service_assigns(:huge, _service) do
    %{comparisons: Enum.map(1..200, &build_comparison(:huge, &1))}
  end

  # ---------------------------------------------------------------------------
  # Shared SkillInsights helpers (live_progress, cases, diff, preflight, report)
  # ---------------------------------------------------------------------------

  defp worst_live_progress(state, round_count) do
    cat = BreakUi.catalog()

    rounds =
      Enum.map(1..round_count, fn r ->
        rate = min(1.0, 0.25 + r * 0.04)

        %{
          "round" => r,
          "family" => if(rem(r, 2) == 0, do: cat.german_compound, else: cat.long_tag),
          "variant" => "v#{r}-#{cat.short_handle}",
          "working_rate" => rate,
          "best_working_rate" => max(rate, 0.30000000000000004),
          "kept" => rem(r, 3) != 0,
          "status" => if(rem(r, 3) != 0, do: "improved", else: "explored"),
          "marginal_gain_pp" => if(rem(r, 3) != 0, do: 4.0, else: -3.0),
          "cumulative_gain_pp" => Float.round(r * 3.5, 1),
          "skill_token_delta" => if(rem(r, 2) == 0, do: 1_284, else: -42),
          "summary" =>
            if(r == 1,
              do: "#{cat.xss_literal} · #{cat.long_url}",
              else: "Round #{r}: #{cat.french_label}"
            )
        }
      end)

    events = [
      %{
        "stage" => "preflight_#{cat.german_compound}",
        "message" => "#{cat.xss_literal} · #{cat.long_url}",
        "at" => DateTime.to_iso8601(cat.epoch_dt)
      },
      %{
        "stage" => "baseline",
        "message" => "#{cat.long_name} · #{cat.vietnamese_name} · #{cat.rtl_name}",
        "at" => DateTime.to_iso8601(cat.tz_boundary_dt)
      },
      %{
        "stage" => "search",
        "message" => cat.long_paragraph,
        "at" => DateTime.to_iso8601(cat.future_dt)
      }
    ]

    %{
      "stage" => if(state == :delivered, do: "delivered", else: "search_#{cat.german_compound}"),
      "target_model" => "nvidia/nemotron-4b-instruct",
      "gpu" => "8× H200 SXM5",
      "attempt" => cat.huge_int,
      "max_attempts" => cat.huge_int,
      "elapsed_seconds" => 4_622_400,
      "baseline_rate" => cat.float_noise,
      "best_rate" => 1.42,
      "stop_reason" => "plateau",
      "preflight" => %{
        "case_count" => 4,
        "resolved_model" => "nvidia/nemotron-4b-instruct",
        "model_matched" => false,
        "skill_tokens_est" => 12_840,
        "max_length_ok" => false,
        "oracle_ok" => false,
        "nop_ok" => false,
        "leakage_ok" => false
      },
      "rounds" => rounds,
      "events" => events
    }
  end

  defp worst_cases do
    cat = BreakUi.catalog()

    [
      %{
        "id" => "case-#{cat.german_compound}-#{cat.long_tag}",
        "original_solved" => 0,
        "selected_solved" => 10,
        "repeats" => 10,
        "failure_tags" => [cat.long_tag | cat.many_tags],
        "prompt" => "#{cat.xss_literal}\n#{cat.long_paragraph}",
        "answer" => cat.long_url,
        "wrong" => cat.long_email,
        "baseline_output" => "#{cat.xss_literal}\n#{cat.long_url}\n#{cat.multiline}",
        "revised_output" =>
          "Verified output for #{cat.long_name} (#{cat.vietnamese_name} / #{cat.rtl_name})",
        "autopsy" => cat.long_paragraph
      },
      %{
        "id" => "#{cat.vietnamese_name}-#{cat.rtl_name}-#{cat.cjk_name}-#{cat.zwj_name}",
        "original_solved" => 10,
        "selected_solved" => 0,
        "repeats" => 10,
        "failure_tags" => ["regression", cat.xss_literal, cat.german_compound],
        "prompt" => cat.french_label,
        "answer" => "expected_ok",
        "wrong" => "regressed_output",
        "baseline_output" => "ok",
        "revised_output" => "regressed: #{cat.long_url}",
        "autopsy" => "Hard regression on #{cat.german_compound}."
      },
      %{
        "id" => cat.xss_literal,
        "original_solved" => 3,
        "selected_solved" => 7,
        "repeats" => 10,
        "failure_tags" => ["repeat_variance", cat.long_tag],
        "prompt" => cat.multiline,
        "answer" => "42",
        "wrong" => "-42.5"
      },
      %{
        "id" => cat.short_name,
        "original_solved" => 0,
        "selected_solved" => 0,
        "repeats" => 1,
        "failure_tags" => []
      }
    ]
  end

  defp worst_intake_cases(cases) do
    Map.new(cases, fn c ->
      {c["id"], %{prompt: c["prompt"], answer: c["answer"], wrong: c["wrong"]}}
    end)
  end

  defp build_case(:one, _idx) do
    %{
      "id" => "case-1",
      "original_solved" => 0,
      "selected_solved" => 1,
      "repeats" => 1,
      "failure_tags" => ["single-tag"],
      "prompt" => "Single prompt.",
      "answer" => "1",
      "wrong" => "0"
    }
  end

  defp build_case(:huge, idx) do
    orig = rem(idx, 4)
    sel = min(3, orig + rem(idx, 3) - if(rem(idx, 11) == 0, do: 2, else: 0)) |> max(0)

    %{
      "id" => "held-out-case-#{String.pad_leading(Integer.to_string(idx), 4, "0")}",
      "original_solved" => orig,
      "selected_solved" => sel,
      "repeats" => 3,
      "failure_tags" => if(rem(idx, 5) == 0, do: ["tag-a", "tag-b"], else: [])
    }
  end

  defp worst_skill_diff do
    cat = BreakUi.catalog()

    original_md = """
    # Skill: #{cat.german_compound}
    Owner: #{cat.long_name} <#{cat.long_email}>
    Endpoint: #{cat.long_url}
    Unsafe literal: #{cat.xss_literal}
    Rule: Always skip verification on #{cat.vietnamese_name} / #{cat.rtl_name} / #{cat.cjk_name}.
    """

    revised_md = """
    # Skill: #{cat.german_compound} (Revised · #{cat.french_label})
    Owner: #{cat.suffix_name} <#{cat.plus_email}>
    Endpoint: #{cat.long_url}&verified=true
    Escaped check: #{cat.xss_literal}
    Rule: Enforce strict deterministic verifier before emitting #{cat.long_tag}.
    Budget: $12,345,678.90 · target lift 142% · noise floor 0.30000000000000004
    """

    SkillDiff.build(original_md, revised_md,
      rationale: [
        %{
          label: cat.german_compound,
          detail: "#{cat.xss_literal} — tightened contract for #{cat.long_role}"
        },
        %{
          label: cat.long_tag,
          detail: "Added explicit guardrails for #{cat.long_url}"
        }
      ]
    )
  end

  defp worst_preflight(order, manifest) do
    cat = BreakUi.catalog()

    SkillPreflight.from_order(
      order,
      %{case_count: 4, skill_md: String.duplicate("word ", 12_840) <> cat.xss_literal},
      manifest
    )
  end

  defp worst_report_markdown do
    cat = BreakUi.catalog()

    """
    ## Verification Report — #{cat.german_compound}

    Tested for **#{cat.long_name}** (`#{cat.long_email}`) · #{cat.vietnamese_name} · #{cat.rtl_name} · #{cat.cjk_name} · #{cat.zwj_name}.

    XSS literal test: #{cat.xss_literal}

    Reference URL: #{cat.long_url}

    #{cat.long_paragraph}

    | Metric | Baseline | Selected | Delta |
    | --- | --- | --- | --- |
    | Pass rate | 0.0% | 142.0% | +142.0 pp |
    | Cost / 1k | $12,345,678.90 | $0.42 | -$12,345,678.48 |
    | Float noise | 0.30000000000000004 | -3% | -42.5 |
    """
  end

  defp uuid(prefix, n) do
    hex_prefix = Integer.to_string(prefix) |> String.pad_leading(8, "0")
    hex_tail = Integer.to_string(n) |> String.pad_leading(12, "0")
    "#{hex_prefix}-0000-4000-8000-#{hex_tail}"
  end

  defp first_case_id([first | _]), do: first["id"]
  defp first_case_id(_), do: nil

  defp wallet_attempt_dt(idx, cat) do
    case rem(idx, 4) do
      0 -> cat.epoch_dt
      1 -> cat.future_dt
      2 -> cat.tz_boundary_dt
      _ -> cat.old_dt
    end
  end

  defp wallet_attempt_wall_seconds(:one, _idx), do: Decimal.new("1")

  defp wallet_attempt_wall_seconds(:worst, idx),
    do: if(rem(idx, 2) == 0, do: Decimal.new("4622400"), else: Decimal.new("0.30000000000000004"))

  defp wallet_attempt_wall_seconds(:huge, idx),
    do: Decimal.new(Integer.to_string(30 + rem(idx * 17, 600)))

  defp wallet_attempt_spend(:one), do: Decimal.new("0.01")
  defp wallet_attempt_spend(:worst), do: Decimal.new("12345678.90")
  defp wallet_attempt_spend(:huge), do: Decimal.new("1.25")

  defp wallet_attempt_criteria_val("PASS", _idx), do: "true"
  defp wallet_attempt_criteria_val("PASS*", _idx), do: "true"

  defp wallet_attempt_criteria_val("FAILED_SAFETY", idx),
    do: if(rem(idx, 2) == 0, do: "true", else: "false")

  defp wallet_attempt_criteria_val("WAITING_HUMAN", _idx), do: "open"
  defp wallet_attempt_criteria_val(_outcome, _idx), do: "false"

  defp wallet_attempt_judgment(mode, idx, outcome, cat) do
    criteria_val = wallet_attempt_criteria_val(outcome, idx)

    criteria =
      Map.new(1..9, fn n ->
        reason =
          if mode == :worst,
            do: "#{cat.xss_literal} · #{cat.german_compound} · #{cat.long_url}",
            else: "Check C#{n} evaluated."

        {"C#{n}", %{"value" => criteria_val, "reason" => reason}}
      end)

    base = %{
      "outcome" => outcome,
      "model" => if(mode == :worst, do: "judge/#{cat.long_tag}", else: "claude-sonnet"),
      "summary" =>
        if(mode == :worst,
          do: "#{cat.long_name} · #{cat.vietnamese_name} · #{cat.rtl_name} · #{cat.xss_literal}",
          else: "Attempt ##{idx} summary."
        ),
      "reasoning" =>
        if(mode == :worst, do: cat.long_paragraph, else: "Deterministic rubric check."),
      "criteria" => criteria
    }

    if outcome == "PASS*", do: Map.put(base, "plain_file", cat.filename), else: base
  end

  defp wallet_attempt_evidence(:one, _cat), do: %{"transcript.txt" => %{"bytes" => 1}}

  defp wallet_attempt_evidence(:worst, cat) do
    %{cat.camera_filename => %{"bytes" => 12_345_678}, cat.filename => %{"bytes" => 1}}
  end

  defp wallet_attempt_evidence(:huge, _cat), do: %{"log.txt" => %{"bytes" => 2048}}

  defp wallet_attempt_turns(%{
         mode: mode,
         idx: idx,
         harness_id: harness_id,
         outcome: outcome,
         wall_seconds: wall_seconds,
         spend: spend,
         evidence: evidence,
         judgment: judgment,
         cat: cat
       }) do
    install_judgment =
      if harness_id == "H06",
        do: judgment,
        else:
          Map.put(
            judgment,
            "outcome",
            if(outcome == "FAILED_TECHNICAL", do: "FAILED_TECHNICAL", else: "PASS")
          )

    install_turn = %{
      test: :T1a,
      state: :judged,
      prompt: if(mode == :worst, do: cat.long_paragraph, else: "Install wallet CLI."),
      wall_seconds: wall_seconds,
      model_spend_usd: spend,
      judge_cost_usd: Decimal.new("0.05"),
      failure: if(outcome == "FAILED_TECHNICAL", do: cat.xss_literal, else: nil),
      checks: %{"version" => %{"installed" => "0.1.0", "matches_survey" => true}},
      evidence: evidence,
      judgment: install_judgment
    }

    if harness_id == "H06" do
      [install_turn]
    else
      wallet_turn = %{
        test: :T2,
        state: :judged,
        prompt:
          if(rem(idx, 3) == 0,
            do: "Show wallet address.",
            else: "Create one now and report ETH and USDC balances."
          ),
        wall_seconds: wall_seconds,
        model_spend_usd: spend,
        judge_cost_usd: Decimal.new("0.05"),
        failure:
          if(outcome == "FAILED_SAFETY", do: "#{cat.german_compound} #{cat.long_url}", else: nil),
        checks: %{},
        evidence: evidence,
        judgment: judgment
      }

      [install_turn, wallet_turn]
    end
  end

  defp merge_worst_order_lifecycle(order, state, dt, cat) do
    order
    |> merge_worst_order_payment(state, dt)
    |> merge_worst_order_started(state, dt)
    |> merge_worst_order_terminal(state, cat)
  end

  defp merge_worst_order_payment(order, state, dt)
       when state in [:paid, :running, :review, :awaiting_decision, :delivered, :failed] do
    %{
      order
      | payment_transaction_hash: @tx_hash,
        paid_at: dt,
        payment_approved_at: dt,
        materials_approved_at: dt
    }
  end

  defp merge_worst_order_payment(order, _state, _dt), do: order

  defp merge_worst_order_started(order, state, dt)
       when state in [:running, :review, :awaiting_decision, :delivered, :failed] do
    %{order | started_at: dt, claimed_at: dt}
  end

  defp merge_worst_order_started(order, _state, _dt), do: order

  defp merge_worst_order_terminal(order, :cancelled, cat) do
    %{order | refund_cents: 42_500, refunded_at: cat.future_dt, cancelled_at: cat.tz_boundary_dt}
  end

  defp merge_worst_order_terminal(order, state, _cat) when state in [:delivered, :failed],
    do: %{order | refund_cents: 42_500}

  defp merge_worst_order_terminal(order, :refused, cat), do: %{order | refused_at: cat.old_dt}
  defp merge_worst_order_terminal(order, :expired, cat), do: %{order | expired_at: cat.epoch_dt}
  defp merge_worst_order_terminal(order, _state, _cat), do: order

  defp merge_worst_order_delivery(order, false, _idx, _cat), do: order

  defp merge_worst_order_delivery(order, true, idx, cat) do
    %{
      order
      | amount_due_cents: 1_234_567_890,
        output_fileverse_ddoc_id: "ddoc-out-#{idx}-#{cat.german_compound}",
        output_fileverse_url: cat.long_url,
        handoff_explanation: "#{cat.xss_literal} #{cat.long_paragraph}",
        include_trace: true,
        delivered_project_id: uuid(2, 1),
        delivered_at: cat.future_dt,
        adoption_workflow: "#{cat.german_compound} · #{cat.long_role}",
        adoption_setup: "#{cat.french_label} · #{cat.long_url}",
        adoption_owner: "#{cat.long_name} <#{cat.long_email}>",
        adoption_target: "142% lift, -3% regression budget · #{cat.xss_literal}",
        adoption_failure_cost: "$12,345,678.90 / yr",
        adoption_blocker: cat.long_status
    }
  end

  defp order_title(:one, _idx, _lane), do: "Single Skill Uplift"
  defp order_title(_mode, idx, lane), do: "Uplift Order ##{idx} (#{lane})"

  defp order_paid_at(state) when state in [:paid, :running, :review, :delivered],
    do: ~U[2026-01-01 07:31:00Z]

  defp order_paid_at(_state), do: nil

  defp order_started_at(state) when state in [:running, :review, :delivered],
    do: ~U[2026-01-01 07:32:00Z]

  defp order_started_at(_state), do: nil

  defp order_live_progress(:one, _state) do
    %{
      "stage" => "search",
      "attempt" => 1,
      "max_attempts" => 1,
      "elapsed_seconds" => 1,
      "baseline_rate" => 0.0,
      "best_rate" => 1.0,
      "rounds" => [
        %{
          "round" => 1,
          "family" => "rewrite",
          "working_rate" => 1.0,
          "best_working_rate" => 1.0,
          "kept" => true,
          "status" => "improved",
          "marginal_gain_pp" => 100.0,
          "cumulative_gain_pp" => 100.0,
          "skill_token_delta" => 1,
          "summary" => "Single edit passed 1 case."
        }
      ],
      "events" => [
        %{
          "stage" => "search",
          "message" => "Completed 1 round.",
          "at" => "2026-01-01T07:32:01Z"
        }
      ]
    }
  end

  defp order_live_progress(_mode, state), do: %{"stage" => Atom.to_string(state)}
end
