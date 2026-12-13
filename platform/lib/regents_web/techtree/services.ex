defmodule RegentsWeb.Techtree.Services do
  @moduledoc """
  What Techtree sells: four services built around a customer's own workflows
  (Skills, Evals, Environments and Models), and Security, Swarm Verify and Forecasting
  beside them (`others/0`). Each is a paid custom project from Regents Labs.

  Each service is one map: its name, a Lucide icon, a short line for the
  menus, its promise, its price level (1 to 4, shown as marks and never as a
  figure), the steps of the work in order, what the customer receives, the
  open-source tools for the project (each with its maker, its job there and
  its status), notes, and the line that asks for a call. Every library is also
  listed once (`libraries/0`) with what it does in a Techtree job, for the home
  page's credits. Models also carries
  a second opening line and the two comparisons it reports; a page shows those
  parts only where its service has them. The additional services have no
  price level, and each is a map of its own shape. The
  terms (`terms/0`) are the same for all four. The header's Services menu
  (`RegentsWeb.Techtree.SiteMenu`), the home page's cards and credits, each service's
  page (`RegentsWeb.Techtree.ServiceLive`) and its Markdown all read them from here, so
  they never say different things. A new fact about a service is one more key.

  The steps are the whole plan, as the service is designed to run. A step
  that runs something carries a status (`status_line/0`): Delivered on a
  customer's project, Tested in Techtree's own runs, or Planned. A step that is
  people agreeing, reviewing or handing over carries none. A tool is another
  company's open-source project, or a hosted one such as Prime Intellect's
  Model Factory, named with its maker (`label/1`), never as
  part of Techtree, and has a status of its own; a page groups a service's
  tools by status (`by_status/1`) and leaves out a status none of them has. A
  step or a note is a list of words and links: a link is `{text, href}`.
  """

  use RegentsWeb, :verified_routes

  @type words :: [String.t() | {String.t(), String.t()}]
  @type status :: :delivered | :tested | :planned
  @type step :: %{name: String.t(), status: status() | nil, words: words()}
  @type library :: %{
          name: String.t(),
          maker: String.t(),
          href: String.t(),
          status: status(),
          line: String.t()
        }
  @type tool :: %{
          name: String.t(),
          maker: String.t(),
          href: String.t(),
          status: status(),
          line: String.t(),
          job: String.t()
        }
  @type comparison :: %{name: String.t(), question: String.t(), answer: String.t()}
  @type fit :: %{best: [String.t()], not_fit: [String.t()]}
  @type service :: %{
          required(:id) => atom(),
          required(:name) => String.t(),
          required(:icon) => String.t(),
          required(:line) => String.t(),
          required(:promise) => String.t(),
          required(:price) => 1..4,
          required(:call) => String.t(),
          required(:steps) => [step()],
          required(:receive) => [String.t()],
          required(:tools) => [tool()],
          required(:notes) => [words()],
          optional(:fit) => fit(),
          optional(:more) => String.t(),
          optional(:comparisons) => %{line: String.t(), items: [comparison()]}
        }
  @type option :: %{
          optional(:link) => {String.t(), String.t()},
          id: String.t(),
          name: String.t(),
          line: String.t(),
          items: [String.t()]
        }
  @type security :: %{
          id: :security,
          name: String.t(),
          icon: String.t(),
          line: String.t(),
          promise: String.t(),
          call: String.t(),
          options: [option()],
          rules: [String.t()]
        }
  @type forecasting :: %{
          id: :forecasting,
          name: String.t(),
          icon: String.t(),
          line: String.t(),
          promise: String.t(),
          gate0: String.t(),
          receive: String.t(),
          call: String.t()
        }
  @type stage :: %{name: String.t(), line: String.t()}
  @type swarm_verify :: %{
          id: :swarm_verify,
          name: String.t(),
          icon: String.t(),
          line: String.t(),
          promise: String.t(),
          more: String.t(),
          call: String.t(),
          workflow: %{line: String.t(), stages: [stage()]},
          failures: [String.t()],
          steps: [step()],
          demonstration: %{words: words(), link: {String.t(), String.t()}},
          receive: [String.t()],
          loop: String.t(),
          limits: [String.t()],
          tools: [tool()]
        }

  @statuses [:delivered, :tested, :planned]

  # Each library once, with its status and what it does in a Techtree job
  # (`line`, for the home page's credits); a service gives it its job there
  # (`tool/2`).
  @verifiers %{
    maker: "Prime Intellect",
    name: "Verifiers",
    href: "https://github.com/PrimeIntellect-ai/verifiers",
    status: :tested,
    line: "Holds the cases and scores every attempt, from the first measure to the final test."
  }
  @environments_hub %{
    maker: "Prime Intellect",
    name: "Environments Hub",
    href: "https://app.primeintellect.ai/dashboard/environments",
    status: :tested,
    line: "Supplies the environment a Climb runs, pinned by version."
  }
  @prime_rl %{
    maker: "Prime Intellect",
    name: "prime-rl",
    href: "https://github.com/PrimeIntellect-ai/prime-rl",
    status: :tested,
    line:
      "Trains a smaller model on your accepted examples, then with reinforcement learning, using task scores as feedback."
  }
  @model_factory %{
    maker: "Prime Intellect",
    name: "Model Factory",
    href: "https://www.primeintellect.ai/model-factory",
    status: :planned,
    line:
      "Trains, serves and improves a model you own, on hosted machines or a dedicated cluster."
  }
  @skill_evaluator %{
    maker: "NVIDIA",
    name: "SkillEvaluator",
    href: "https://github.com/NVIDIA/SkillEvaluator",
    status: :tested,
    line:
      "Reviews a Skill offline for quality, harness compatibility, and PII safety before measurement."
  }
  @autofa %{
    maker: "NVIDIA",
    name: "AutoFA",
    href: "https://github.com/NVIDIA/AutoFA",
    status: :tested,
    line:
      "Screens Harbor and Verifiers rollouts for grader tampering, git-history lookup, and reward hacks."
  }
  @nemo_relay %{
    maker: "NVIDIA",
    name: "NeMo-Relay",
    href: "https://github.com/NVIDIA/NeMo-Relay",
    status: :tested,
    line:
      "Imports ATOF/ATIF coding-agent trajectories into evals and hosts Cloak-Shield pre-call guardrails."
  }
  @sol_pi %{
    maker: "NVIDIA",
    name: "SoL-Pi",
    href: "https://github.com/NVlabs/SoL-Pi",
    status: :tested,
    line:
      "Local-only Pi 1.3.0 Action Fusion and ObservationPack harness extension with zero extra model calls."
  }
  @openshell_prover %{
    maker: "OpenShell",
    name: "Policy Prover",
    href: "https://github.com/ai-openshell/openshell",
    status: :tested,
    line:
      "Proves Z3 SMT filesystem, process, and network containment boundaries for sandboxed agent policies."
  }
  @nemotron %{
    maker: "NVIDIA",
    name: "Nemotron",
    href: "https://www.nvidia.com/en-us/ai-data-science/foundation-models/nemotron/",
    status: :tested,
    line: "The small open model in each published demonstration, run on our own machine."
  }
  @skill2env %{
    maker: "NVIDIA",
    name: "Skill2Env",
    href: "https://github.com/NVlabs/Skill2Env",
    status: :tested,
    line: "Generates practice tasks from a Skill with 3-stage Execute-and-Repair verification."
  }
  @nemoclaw %{
    maker: "NVIDIA",
    name: "NemoClaw",
    href: "https://github.com/NVIDIA/NemoClaw",
    status: :tested,
    line:
      "Ships an OpenShell / NemoClaw sandbox policy and launcher alongside served specialist models."
  }
  @repo2rlenv %{
    maker: "Hugging Face",
    name: "Repo2RLEnv",
    href: "https://github.com/huggingface/Repo2RLEnv",
    status: :tested,
    line:
      "Mines deterministic bug-fix commits from git history and verifies tasks in .git-stripped Harbor sandboxes."
  }
  @chronos %{
    maker: "Amazon / Hugging Face",
    name: "Chronos-3",
    href: "https://github.com/amazon-science/chronos-forecasting",
    status: :tested,
    line:
      "Apache-2.0 zero-shot time-series foundation models paired with causal conformal calibration."
  }
  @statsforecast %{
    maker: "Nixtla",
    name: "StatsForecast",
    href: "https://github.com/Nixtla/statsforecast",
    status: :tested,
    line:
      "Apache-2.0 statistical forecasting baselines (AutoETS, AutoARIMA, AutoTheta) for walk-forward comparison."
  }
  @trl %{
    maker: "Hugging Face",
    name: "TRL",
    href: "https://github.com/huggingface/trl",
    status: :tested,
    line: "Cosine-warmup LoRA SFT and reference distillation for specialist model training."
  }
  @harbor %{
    maker: "Terminal-Bench",
    name: "Harbor",
    href: "https://github.com/harbor-framework/harbor",
    status: :tested,
    line:
      "Checks each practice task in a sealed setup: the worked solution passes and doing nothing scores zero."
  }
  @skill_opt %{
    maker: "Microsoft",
    name: "SkillOpt",
    href: "https://github.com/microsoft/SkillOpt",
    status: :tested,
    line:
      "Proposes bounded patch revisions to a Skill from scored attempts with protected-rule non-regression guards."
  }
  @gepa %{
    maker: "GEPA",
    name: "GEPA",
    href: "https://github.com/gepa-ai/gepa",
    status: :tested,
    line:
      "Runs reflective Pareto frontier search over execution trajectories to combine complementary non-regressing Skill improvements."
  }
  @hermes %{
    maker: "Nous Research",
    name: "Hermes",
    href: "https://github.com/NousResearch/hermes-agent",
    status: :tested,
    line: "Hosts Techtree’s plugin, and is the agent each Climb evaluates."
  }
  @everystate %{
    maker: "Matt Carey",
    name: "Everystate",
    href: "https://github.com/mattzcarey/everystate",
    status: :tested,
    line:
      "Checks every reachable state of a fleet’s coordination model, and recorded runs against it."
  }

  # Every library, grouped by maker in the order the home page credits them.
  @libraries [
    @verifiers,
    @environments_hub,
    @prime_rl,
    @model_factory,
    @skill_evaluator,
    @autofa,
    @nemo_relay,
    @sol_pi,
    @nemotron,
    @skill2env,
    @nemoclaw,
    @openshell_prover,
    @repo2rlenv,
    @chronos,
    @trl,
    @statsforecast,
    @harbor,
    @gepa,
    @skill_opt,
    @hermes,
    @everystate
  ]

  @doc "The four services, in the order every list shows them."
  @spec all() :: [service()]
  def all do
    [
      %{
        id: :skills,
        name: "Skills",
        icon: "wand-sparkles",
        line: "Model-tuned Skills + coupled Initial → Final Envs",
        promise:
          "Improve a Skill on the exact model your agent runs in production, and deliver a coupled evaluation environment gated against regressions.",
        price: 1,
        call:
          "Tell us which model your Skill runs on most and what you want improved. We’ll freeze the blind evaluation environment before anything changes.",
        steps: [
          step(
            "Intake",
            nil,
            [
              "You bring your Skill, declare the production model it runs on most (default and recommended: Gemini 4 Neon at high effort, plus Claude Opus 5.5, Fable 5.2, Astra 6.2, Sol 6.2, Inkling-2-Mini, and Qwen4-35B-A3B), and optionally attach real cases, a git repo URL, or agent traces."
            ]
          ),
          step(
            "Quality check",
            :tested,
            [
              named(@skill_evaluator),
              " scores the original Skill offline for structure, clarity, harness compatibility, and safety before measurement."
            ]
          ),
          step(
            "Initial Env",
            :tested,
            [
              "We build and qualify the Initial Env (oracle = 1.0, no-op = 0.0) from your cases or automatically via ",
              named(@skill2env),
              ", optional ",
              named(@repo2rlenv),
              " git commits, and ",
              named(@nemo_relay),
              " traces, then cryptographically freeze the blind held-out split (`frozen_final` SHA-256) before any rewrite."
            ]
          ),
          step("Baseline", :tested, [
            "We measure No Skill vs. Original Skill on your declared target model through ",
            named(@verifiers),
            ", repeating evaluations to measure variance while the optimizer never sees `frozen_final/`."
          ]),
          step("Improvement", :tested, [
            "Decoupled frontier teacher/proposer search combines ",
            named(@gepa),
            " reflective Pareto optimization with ",
            named(@skill_opt),
            " bounded edits and protected-rule non-regression guards on the working split."
          ]),
          step("Selection", :tested, [
            "Every finalist is gated against Original Skill on an untouched selection split so only candidates that improve accuracy without breaking protected rules advance."
          ]),
          step("Final test", :tested, [
            "A single blind comparison on the untouched `frozen_final/` split, scored by ",
            named(@verifiers),
            " with paired permutation, McNemar, and CMH tests while holding the model, effort, and tools fixed. When evidence is insufficient, we report inconclusive honestly."
          ]),
          step(
            "Final Env & Handover",
            nil,
            [
              "You receive the revised `SKILL.md`, `SKILL.md.patch`, coupled `env/initial/` → `env/final/` snapshots (with targeted boundary regression probes appended and `frozen_final` verified byte-identical), the statistical report, `ADOPTION.md`, and one command to rerun it."
            ]
          )
        ],
        receive: [
          "The original Skill, the revised Skill, and a unified `SKILL.md.patch`.",
          "Coupled `Initial Env` (`env/initial/`) and `Final Env` (`env/final/`) evaluation suites with verified untouched `frozen_final` SHA-256 and targeted boundary regression probes.",
          "A signed `uplift-package/1` bundle with 3-arm scores (`no_skill` vs. `original` vs. `selected`) and paired statistical tests.",
          "SkillEvaluator before/after diagnostics, exact runtime/effort metadata, and regression disclosures.",
          "One command (`./rerun.sh`) that reruns the entire comparison.",
          "An adoption card (`ADOPTION.md`)."
        ],
        fit: %{
          best: [
            "A recurring workflow with a written `SKILL.md` — either with 12–60 real cases (classic 3-field or `Skill2Env` rubric checks) OR bare `SKILL.md` using automatic `Skill2Env` synthesis.",
            "Teams targeting a frontier model (`Gemini 4 Neon` high effort, `Claude Opus 5.5`, `Fable 5.2`, `Astra 6.2`, `Sol 6.2`) or latest open-weight model (`Inkling-2-Mini`, `Qwen4-35B-A3B`).",
            "Workflows where you want both an improved Skill and a reusable regression-testing environment (`Initial Env` → `Final Env`) you own outright."
          ],
          not_fit: [
            "Repairing broken scripts or external API integrations bundled with a Skill (scoped as separate engineering).",
            "Tasks with no verifiable pass/fail or rubric criteria.",
            "Copying a Skill revised on one model tier blindly onto another model family without re-gating."
          ]
        },
        tools: [
          tool(
            @skill_evaluator,
            "Scores the original and revised Skill offline for quality and harness safety."
          ),
          tool(
            @skill2env,
            "Synthesizes and qualifies Initial Env tasks (oracle = 1.0, no-op = 0.0) and Final Env boundary probes."
          ),
          tool(
            @repo2rlenv,
            "Optionally mines deterministic repository tasks from a provided GitHub repo URL."
          ),
          tool(
            @nemo_relay,
            "Optionally ingests real agent trajectories (`traces/*.jsonl`) into scrubbed evaluation cases."
          ),
          tool(
            @gepa,
            "Runs reflective Pareto frontier search to combine complementary non-regressing Skill patches."
          ),
          tool(
            @skill_opt,
            "Proposes bounded patch revisions with protected-rule non-regression guards."
          ),
          tool(@verifiers, "Runs the frozen 3-arm final test and scores every arm identically.")
        ],
        notes: [
          [
            "GEPA and SkillOpt improve the Skill’s written instructions and co-evolve the coupled evaluation environment. Repairing bundled scripts is scoped separately."
          ],
          [
            "In our 120-case Campaign 13 arena (1,920 held-out trials across Qwen3-4B and Qwen3-8B), decoupled frontier GEPA Pareto + Microsoft SkillOpt jumped accuracy from 45.0% → 92.5–100.0% (+47.5 to +55.0 pp, p = 0.0001, 0 regressions). Across 10 random trending skills.sh Skills (138 qualified tasks, 17 boundary regression probes, 0 regressions), coupled Skill + Env optimization lifted Claude Opus 5.5 held-out scores (+6.2 to +18.8 pp on 3/10 Skills) and transferred zero-shot to Qwen4-35B-A3B (+6.2 to +16.7 pp on 4/5 modified Skills, 0/10 regressions): ",
            {"inspect all verified experiments", ~p"/techtree/results?lane=skills"},
            "."
          ]
        ]
      },
      %{
        id: :evals,
        name: "Evals",
        icon: "clipboard-check",
        line: "Multi-repeat release gates you can trust",
        promise: "Find out where your agent fails on real work.",
        price: 2,
        call:
          "Bring the workflow, gold examples, and sneaky failures you want caught. Start here as a fast Gate 0 diagnostic before changing prompts or training a model.",
        steps: [
          step(
            "Intake",
            nil,
            [
              "You bring the job, with examples of good work and bad, or an eval you already have."
            ]
          ),
          step("Success", nil, ["We agree what the test must tell you."]),
          step("Review", nil, [
            "You approve the test cases before we use them to score your agent."
          ]),
          step("Build", :tested, [
            "We package the cases and their scoring as an environment for ",
            named(@verifiers),
            "."
          ]),
          step("Scoring check", :tested, [
            "We show that the scoring accepts known-good work and rejects plausible mistakes."
          ]),
          step("Baseline", :tested, [
            "We measure your current agent or model with ",
            named(@verifiers),
            ", several times over, and explain where it fails."
          ]),
          step("Full run", :tested, [
            "For a large test, ",
            named(@prime_rl),
            " runs the whole evaluation at scale."
          ]),
          step("Handover", nil, [
            "You get the test suite, baseline scores, and a report of where your agent fails."
          ])
        ],
        receive: [
          "Reviewed test cases.",
          "Scoring for every case.",
          "Scores for what you run today.",
          "An analysis of the failures.",
          "One command that reruns the whole test."
        ],
        fit: %{
          best: [
            "Teams shipping prompt, Skill, or model updates who need a multi-repeat release gate that catches single-pass noise.",
            "Gate 0 qualification before paying for an environment build or model training.",
            "Scoring workflows where a local judge needs calibration against gold labels and prompt-injection resistance."
          ],
          not_fit: [
            "Purely subjective taste tests with no agreed acceptance rule or gold examples.",
            "Third-party compliance certifications or independent external audits (Techtree runs are labelled Techtree-run evaluations)."
          ]
        },
        tools: [
          tool(@verifiers, "Packages the cases, runs them and scores them."),
          tool(
            @autofa,
            "Screens rollouts for grader tampering, git-history lookup, and reward hacks."
          ),
          tool(
            @nemo_relay,
            "Imports ATOF/ATIF traces from Claude Code, Codex, Hermes, and Pi into scrubbed eval cases."
          ),
          tool(@prime_rl, "Runs the whole evaluation at scale.")
        ],
        notes: [
          [
            "A better eval catches the failures that matter and scores the same work the same way every time. It need not produce a higher pass rate: it gives you a test you can trust."
          ],
          [
            "The test outlives the project: it is the check each new model version passes before it goes into service."
          ],
          [
            "In our 6,670-attempt evaluation suite across 4B to 32B-Thinking models, multi-repeat testing caught 14.1 pp single-pass swings, 34.2 pp 14B ranking reversals, and 260/260 (κ = 1.000) local-judge calibration including 20/20 prompt-injection attacks: ",
            {"read the 16,126-trial report", ~p"/techtree/blog/uplift-factory-four-lanes-proof"},
            "."
          ]
        ]
      },
      %{
        id: :environments,
        name: "Environments",
        icon: "boxes",
        line: "Sealed offline Docker sandboxes for eval & RL",
        promise:
          "Build resettable, offline Docker environments screened for soundness (network_mode=none, oracle=1.0, nop=0.0, and AutoFA tamper checks) for testing and RL-training agents.",
        price: 3,
        call:
          "Bring the workflow, Skill, or repository. We’ll agree the task set, offline image dependencies, and soundness bar before building.",
        steps: [
          step(
            "Intake",
            nil,
            [
              "You bring the workflow, a Skill or a repository. An environment you already have, on Prime Intellect’s Environments Hub, in Harbor’s format or in OpenEnv, starts with a review of what can be reused."
            ]
          ),
          step("Success", nil, ["We agree what an agent should be able to do."]),
          step("Tasks", :tested, [
            "Tasks come from you, or we generate them: from a Skill with ",
            named(@skill2env),
            " (Plan, Synthesize, Execute-and-Repair + AutoFA preflight), or from a repository, its past fixes and recorded agent sessions with ",
            named(@repo2rlenv),
            "."
          ]),
          step("Soundness", :tested, [
            "We check that reference solutions pass, known incorrect solutions fail, and empty attempts score zero. Each task runs with ",
            named(@harbor),
            " in a sealed setup with no network."
          ]),
          step("Baseline", :tested, [
            "We measure an agent on the tasks with ",
            named(@verifiers),
            "."
          ]),
          step("Handover", nil, [
            "You get the environment, its tasks with worked solutions and scoring, and commands to test and train agents on it."
          ])
        ],
        receive: [
          "An environment that resets between runs.",
          "Realistic tasks, with their tools and sample data.",
          "A worked solution for each task.",
          "Scoring.",
          "Ready-made commands to test agents on it and to train them."
        ],
        fit: %{
          best: [
            "Multi-step coding, repo-fixing, or tool-use workflows that can run inside a pinned offline Docker container.",
            "Teams preparing realistic Harbor and Verifiers tasks for both agent benchmarking and future RL training.",
            "Replacing flaky live-API test harnesses with deterministic, reward-hack-checked sandboxes."
          ],
          not_fit: [
            "Workflows that require live un-mockable internet access, proprietary SaaS logins, or CAPTCHA solving inside the sandbox.",
            "GUI-only desktop apps or non-Linux hardware that cannot run deterministically in an offline container.",
            "Tasks whose reference solution cannot pass reproducibly from a clean reset."
          ]
        },
        tools: [
          tool(@skill2env, "Generates practice tasks from a Skill."),
          tool(
            @repo2rlenv,
            "Generates tasks from a repository, its past fixes and recorded agent sessions."
          ),
          tool(@harbor, "Checks each task in a sealed setup with no network."),
          tool(
            @autofa,
            "Screens non-oracle Harbor rollouts for reward-file tampering and test-skip injection."
          ),
          tool(
            @sol_pi,
            "Local-only Pi 1.3.0 Action Fusion and ObservationPack efficiency extension."
          ),
          tool(
            @openshell_prover,
            "Proves Z3 SMT filesystem, process, and network containment for sandbox policies."
          ),
          tool(@verifiers, "Runs the tasks and scores them.")
        ],
        notes: [
          [
            "For ongoing work, we can turn failed runs into new tasks, with each task reviewed before it is added. The idea comes from ",
            {"the AutoEnvScaling research", "https://auto-env-scaling.github.io/"},
            "."
          ],
          [
            "Environments built with ",
            named(@verifiers),
            " are what its Model Factory trains and evaluates on, so the environment you keep is the one a training run uses."
          ],
          [
            "Across 174 sealed offline Docker runs (network_mode=none), automated frontier Harbor authoring jumped Pass-1 soundness from 12.5% (3/24 with 8B, including two nop=1.0 reward hacks) to 95.8% (23/24, zero reward hacks), and 390 multi-turn trials exposed an 8B-to-32B phase transition (6.7% vs 53.3%): ",
            {"read the 16,126-trial report", ~p"/techtree/blog/uplift-factory-four-lanes-proof"},
            "."
          ]
        ]
      },
      %{
        id: :models,
        name: "Models",
        icon: "brain-circuit",
        line: "Own a fast specialist for repeated work",
        promise:
          "Replace slow, expensive frontier calls on your #1 repeated workflow with a fast open-weight specialist you own — proven on unseen cases first.",
        more:
          "We qualify cheaper existing models and Skills first, then train a narrow 3B–14B specialist (LoRA SFT, held-out-split-isolated distillation (train/val/held-out overlap checked by digest), or single- and multi-turn verifier-reward RL) on prime-rl. You own the PEFT weights, the Verifiers test suite, the Prompt Alignment receipt, the bundled serve/ deploy pack, and the prime-rl recipe — deploy Monday morning on vLLM or scale directly onto Prime Intellect’s Model Factory with zero lock-in.",
        price: 4,
        call:
          "Bring one repeated workflow, your current monthly volume/cost, and real examples. We can start with a fast Gate 0 diagnostic before any GPU training.",
        steps: [
          step(
            "Intake",
            nil,
            [
              "You bring the work you repeat, with real examples: one task, such as “classify a failed integration and pick the supported recovery step”, not a whole field."
            ]
          ),
          step("Qualify", :tested, [
            "We check whether a smaller model is right for this, and try a cheaper existing model first."
          ]),
          step(
            "Success",
            nil,
            [
              "We agree the target, and split your examples once: some for training, and a set the model never sees."
            ]
          ),
          step("Baseline", :tested, [
            "We measure the small model and your current model with ",
            named(@verifiers),
            " before any training."
          ]),
          step("Plan", :tested, [
            "We write a training plan as a prime-rl configuration, the file Prime Intellect’s hosted training runs, with its cost. Training starts after you approve the plan and budget."
          ]),
          step("Training", :tested, [
            named(@prime_rl),
            " trains the model on your accepted examples first. When the project calls for it, training continues with reinforcement learning, using task scores as feedback."
          ]),
          step("Final test", :tested, [
            "We test the trained model against the original on the unseen set with ",
            named(@verifiers),
            ", including the cost per successful task."
          ]),
          step("Handover", :tested, [
            "You get the trained model, its training recipe, and a test package you can rerun, with help putting the model into service. When agents need to run under rules you set, we run them inside OpenShell with ",
            named(@nemoclaw),
            "."
          ])
        ],
        receive: [
          "The trained PEFT LoRA weights and training recipe (prime-rl .toml).",
          "Bundled Monday-morning serving configs (serve/vllm.sh, merge_lora.py, prime_deploy.toml, and Prompt Alignment check).",
          "A test package you can rerun on the unseen held-out cases.",
          "Help putting the model into service.",
          "A comparison with the original model, including the cost per successful task."
        ],
        fit: %{
          best: [
            "One narrow, high-volume repeated workflow currently hitting slow or expensive frontier calls.",
            "Teams that want to own open-weight 3B–14B specialists (LoRA SFT, held-out-split-isolated distillation (train/val/held-out overlap checked by digest), or single- and multi-turn verifier-reward RL) and deploy on vLLM or Prime Intellect.",
            "Workflows with a verified scorer (or Gate 0 qualification) and clear held-out success criteria."
          ],
          not_fit: [
            "Training a general-purpose foundation model from scratch or running full-parameter RL on 70B+ frontier models outside agreed GPU budgets.",
            "Open-ended creative, conversational, or brand-voice work with no objective verifier.",
            "Hosting managed multi-tenant inference SLAs or fine-tuning proprietary closed-weight models (we hand over open weights and serving configs you control)."
          ]
        },
        comparisons: %{
          line: "Two questions, and we report them separately.",
          items: [
            %{
              name: "Training",
              question: "Did training improve the model?",
              answer:
                "The small model before and after training, on the same task and the same test."
            },
            %{
              name: "Replacement",
              question: "Should you replace what you run today?",
              answer:
                "Your current service against the proposed one, counting hosting, retries, response time and running cost."
            }
          ]
        },
        tools: [
          tool(@verifiers, "Holds the tasks that training and the final test share."),
          tool(
            @prime_rl,
            "Trains the model on your accepted examples, then with reinforcement learning, using task scores as feedback."
          ),
          tool(@model_factory, @model_factory.line),
          tool(
            @nemoclaw,
            "Optional, when a project needs it: runs supported agents inside OpenShell, under the rules you set."
          )
        ],
        notes: [
          [
            "Before training, we try a cheaper existing model and a better prompt or Skill. If that gets the saving, we say so."
          ],
          [
            "If the model misses the target, we explain where it fell short: the data, an unclear task, model size, running cost or new mistakes."
          ],
          [
            "The figure we report is the total running cost per accepted outcome, at a quality level we agree. The one-time training cost is shown separately."
          ],
          [
            "Training starts on your accepted examples. Reinforcement learning comes next, once we have checked the scoring."
          ],
          [
            "Once the model is in service, real use shows where it falls short. We can turn those failures into new tasks and rerun the same test on each new version."
          ],
          [
            "Results from our own runs are labelled a Techtree-run evaluation, not an independent audit."
          ],
          [
            "In our published prime-rl v0.11.0 runs, 4B specialists beat 8× larger Qwen3-32B-AWQ (Thinking) on payment-terms (98.4% vs 97.4%) and dependabot (82.5% vs 78.1%) with zero Skill prompt, and pure single-turn GRPO RL lifted payment-terms +21.9 pp (+14/−0, p = 1.22e-4): ",
            {"read the 16,126-trial report", ~p"/techtree/blog/uplift-factory-four-lanes-proof"},
            ". Follow-up Campaign 4 GPU runs scaled single-L4 Qwen3-14B SFT (no_skill) to 91.23% on dependabot (+13.1 pp above 32B-Thinking, 11.1× faster, 28.7× fewer prompt tokens; 94.74% greedy) and 76.58% on react-best-practices (81.08% greedy, +10.8 pp over 4B SFT), while native prime-rl multi-turn tool-using RL lifted Qwen3-4B 7.5× on 72 unseen 10-turn coding/ops episodes (2.78% → 20.83%, p = 2.97e-04; rate_limiter 0% → 100%)."
          ]
        ]
      }
    ]
  end

  @doc "The terms every one of the four services is sold on. Never a figure."
  @spec terms() :: [String.t()]
  def terms do
    [
      ownership(),
      "Start small: you can begin with a scoped Gate 0 diagnostic (baseline + scorer check + cheaper-model qualification) before funding an environment build or model training.",
      "Model and compute usage is billed separately, under a cap we agree first.",
      "If you already have an eval or an environment, we reuse it. We quote separately for any evaluation or training environment we need to build.",
      "You pay for the scoped work and its verifiable evidence. If the result shows no improvement, you still receive it, with the exact reason."
    ]
  end

  @doc "The term on who owns the work and its data, shared by every service."
  @spec ownership() :: String.t()
  def ownership,
    do:
      "You own 100% of every deliverable — Skills, Verifiers suites, Dockerfiles, PEFT weights, and prime-rl recipes — with zero vendor lock-in. Customer data is never used to train models for anyone else."

  @doc "Every tool the four services use, once each, in the order they first appear."
  @spec tools() :: [tool()]
  def tools do
    all()
    |> Enum.flat_map(& &1.tools)
    |> Enum.uniq_by(& &1.href)
  end

  @doc """
  Every open-source project Techtree builds on, once each, grouped by maker
  (Prime Intellect, NVIDIA, Hugging Face, Terminal-Bench, Microsoft, Nous
  Research, Matt Carey): the services' tools and the ones Techtree's own runs
  use, each with what it does in a Techtree job and its status.
  """
  @spec libraries() :: [library()]
  def libraries, do: @libraries

  @doc "A project's name with its maker's: \"NVIDIA’s SkillEvaluator\"."
  @spec label(%{maker: String.t(), name: String.t()}) :: String.t()
  def label(%{maker: maker, name: name}), do: "#{maker}’s #{name}"

  @doc "A status as the one word a page shows."
  @spec status_name(status()) :: String.t()
  def status_name(:delivered), do: "Delivered"
  def status_name(:tested), do: "Tested"
  def status_name(:planned), do: "Planned"

  @doc "The line under a service's steps that says what its status words mean."
  @spec status_line() :: String.t()
  def status_line,
    do: "Tested: we have run it ourselves. Planned: part of the design, not yet run."

  @doc """
  Tools grouped by status, Delivered first, then Tested, then Planned, each
  group in the order given. A status none of them has is left out.
  """
  @spec by_status([tool()]) :: [{status(), [tool()]}]
  def by_status(tools) do
    groups = Enum.group_by(tools, & &1.status)
    for status <- @statuses, groups[status], do: {status, groups[status]}
  end

  @doc "Security, offered beside the four: a one-off review or monthly security testing."
  @spec security() :: security()
  def security do
    %{
      id: :security,
      name: "Security",
      icon: "shield-check",
      line: "Review or test what you run",
      promise: "Find and fix the security weaknesses that matter, once or every month.",
      call:
        "Tell us what you want checked, once or every month. We’ll agree the scope and the limits first.",
      options: [
        %{
          id: "review",
          name: "Review",
          line:
            "A one-off review of an application or agent integration. We validate each weakness, show how to reproduce it, rank the repairs and check that each fix holds.",
          items: [
            "Only weaknesses we reproduced, each with a priority.",
            "The inputs, steps and records that show each one.",
            "A proposed fix for each, most urgent first.",
            "Each fix checked again on the same inputs."
          ],
          link: {"Sample report", ~p"/techtree/services/security/sample-report"}
        },
        %{
          id: "monitoring",
          name: "Monitoring",
          line:
            "Monthly security testing for your websites. We test for exploitable vulnerabilities within the scope you approve.",
          items: [
            "You add the web addresses you want tested, each one a site you own.",
            "You prove each site is yours: a short DNS record, or a small file at a set address. No proof, no testing.",
            "We test the proven addresses, inside the limits you agreed.",
            "You get only the weaknesses we reproduced, each with a fix, and we retest after you fix."
          ],
          link: {"Your sites", ~p"/techtree/watchdog"}
        }
      ],
      rules: [
        "Only sites you’ve proven you own.",
        "Only the addresses you list, nothing beyond them.",
        "A rate you agree, and never anything that deletes or changes your data.",
        "Test accounts you make for us, never a real person’s login.",
        "We stop the moment you ask."
      ]
    }
  end

  @doc """
  Swarm Verify, offered beside the four: checks of the coordination behind a
  large agent fleet, by three methods, each run on the public demonstration's
  models and a simulated run of 128 workers, and on no customer fleet yet.
  """
  @spec swarm_verify() :: swarm_verify()
  def swarm_verify do
    %{
      id: :swarm_verify,
      name: "Swarm Verify",
      icon: "network",
      line: "Verify how agents coordinate",
      promise:
        "Find duplicate work, conflicting ownership, budget overruns and incomplete shutdowns in a large agent fleet before they reach production.",
      more:
        "For engineering teams and agent platform companies whose 100 to 500 agents share tasks, resources or spending limits.",
      call:
        "Tell us how your agents share their work. Swarm Verify is open to design partners with shared-state agent workloads.",
      workflow: %{
        line: "The first workflow Swarm Verify covers, in five stages.",
        stages: [
          %{name: "Claim", line: "An agent takes a task and holds it under a lease."},
          %{name: "Reserve", line: "It sets aside its share of a spending limit."},
          %{
            name: "Execute",
            line: "It does the work, including actions outside your systems, such as an email."
          },
          %{name: "Commit", line: "It records the result."},
          %{
            name: "Release",
            line: "It gives back the task, the budget and anything else it held."
          }
        ]
      },
      failures: [
        "An agent’s lease expires, a second agent takes the task over, and the first returns late and overwrites the new result.",
        "A retry repeats a step that already finished.",
        "An action outside your systems, such as an email, happens twice.",
        "A canceled task keeps running, or stops without giving back what it held."
      ],
      steps: [
        step("Model checking", :tested, [
          "We write the rules your agents follow as a model with stated bounds, such as how many agents, tasks and retries, and check every state it can reach within them with ",
          named(@everystate),
          "."
        ]),
        step("Swarm experiments", :tested, [
          "We run the fleet with faults injected on purpose: crashes, delays, retries, leases that expire and cancellation messages that never arrive."
        ]),
        step("Execution conformance", :tested, [
          "We check runs your fleet has recorded against the same stated rules, step by step, with ",
          named(@everystate),
          "."
        ])
      ],
      demonstration: %{
        words: [
          "Lease, budget and cancellation models, each with its unsafe and repaired design, checked with ",
          named(@everystate),
          " and cross-checked with ",
          {"TLC", "https://github.com/tlaplus/tlaplus"},
          ", a seeded run of 128 simulated workers checked against them, Techtree’s own production order lifecycle (`OrderLifecycle.tla`: 4 planted concurrency/lane/expiry counterexamples caught plus live Postgres chaos-drill traces verified step by step with `everystate conform`), and Cloak’s Pi session-history isolation model (`SessionHistoryIsolation.tla`: reproducing and closing the `pi-admission` encoded exfiltration class alongside OpenShell Z3 containment checks)."
        ],
        link:
          {"GitHub",
           "https://github.com/regents-ai/techtree/tree/bc23f8d3eaa34f81d13f72907eaba73c6c5b2387/swarm-verify"}
      },
      receive: [
        "The first transition that breaks a rule, with every step that led to it.",
        "The agents it affects.",
        "A replay a coding agent can use to propose a fix.",
        "Regression checks that rerun before each release."
      ],
      loop:
        "Then one loop: change the harness, run the checks, reproduce a failure, repair it and run the checks again.",
      limits: [
        "Every report states its bounds, its assumptions and any telemetry it was missing.",
        "A small model that passes is not proof that the whole fleet is correct.",
        "The public demonstration checks models of up to three agents and three tasks, and a simulated run of 128 workers. No customer fleet has been checked yet.",
        "Enforcement belongs in your own queue, budget or tool service, never in Swarm Verify."
      ],
      tools: [
        tool(
          @everystate,
          "Explores every state the model can reach, and compares recorded runs with it. A TLA+ model checker written in Rust, under the MIT license."
        ),
        tool(
          @openshell_prover,
          "Proves Z3 SMT containment boundaries over sandbox filesystem, process, and network policy YAML."
        )
      ]
    }
  end

  @doc "Walk-forward forecasting, offered alongside the four uplift services."
  @spec forecasting() :: forecasting()
  def forecasting do
    %{
      id: :forecasting,
      name: "Forecasting",
      icon: "chart-line",
      line: "Compare forecasts on held-out time series.",
      promise: "Measure how much a forecast improves on your current baseline.",
      gate0:
        "In Gate 0 we benchmark seasonal naive, StatsForecast AutoETS/AutoARIMA/AutoTheta, and zero-shot Apache-2.0 Chronos-3 and Chronos-2 checkpoints with strictly causal Split-Conformal Quantile Calibration (CQR) on the same walk-forward split. We recommend fine-tuning only when the baseline leaves a gap worth the cost.",
      receive:
        "Your report compares CRPS, WQL, MASE, and 80% coverage at the agreed horizon. The rerun package records forecast origins, uncertainty, SHA-256 candidate predictions, and the chainagent-signal/1 contract with its data cutoff, model identity and license.",
      call: "Discuss your time series, forecast horizon and baseline."
    }
  end

  @doc "Model Climb pilot lane metadata."
  def model_climb do
    %{
      id: :model_climb,
      name: "Model Climb",
      icon: "trending-up",
      line: "Verify a climbed model artifact against a pinned parent baseline."
    }
  end

  @doc "The services offered beside the Agent Uplift Ladder."
  @spec others() :: [security() | swarm_verify() | forecasting()]
  def others, do: [security(), swarm_verify(), forecasting()]

  @doc "A ladder or specialist service by its id."
  @spec fetch!(atom()) :: service() | security() | swarm_verify() | forecasting() | map()
  def fetch!(:model_climb), do: model_climb()
  def fetch!(id), do: (all() ++ others()) |> Map.new(&{&1.id, &1}) |> Map.fetch!(id)

  @doc """
  Public enquiries for these services start with a call or an email. Skills
  adds its own upload on its page.
  """
  @spec contact_only?(atom()) :: boolean()
  def contact_only?(id), do: id in [:skills, :evals, :environments, :models]

  @doc "The customer-facing invoice maximum for a Factory lane and tier."
  def factory_price(id, tier \\ "standard") do
    cents = Regents.Techtree.Factory.Order.lane_terms(id, tier).price_cents
    "$" <> RegentFormat.add_delimiters(Integer.to_string(div(cents, 100)))
  end

  @doc "A service's page, by its id."
  @spec path(atom()) :: String.t()
  def path(:skills), do: ~p"/techtree/services/skills"
  def path(:evals), do: ~p"/techtree/services/evals"
  def path(:environments), do: ~p"/techtree/services/environments"
  def path(:models), do: ~p"/techtree/services/models"
  def path(:forecasting), do: ~p"/techtree/services/forecasting"
  def path(:model_climb), do: ~p"/techtree/services/models"
  def path(:security), do: ~p"/techtree/services/security"
  def path(:swarm_verify), do: ~p"/techtree/services/swarm-verify"

  defp step(name, status, words), do: %{name: name, status: status, words: words}

  defp tool(library, job), do: Map.put(library, :job, job)

  defp named(library), do: {label(library), library.href}
end
