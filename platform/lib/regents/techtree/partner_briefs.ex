defmodule Regents.Techtree.PartnerBriefs do
  @moduledoc """
  Code interface for Techtree's ecosystem engineering briefs
  (`/techtree/building-on-primeintellect` and `/techtree/building-on-nvidia`).

  Each brief is validated into a `Regents.Techtree.PartnerBrief` Ash embedded
  resource and cross-joined against live receipts from
  `Regents.Techtree.Experiments` and `Regents.Techtree.PostMath.Registry`.
  """

  alias Regents.Techtree.Experiments
  alias Regents.Techtree.PartnerBrief
  alias Regents.Techtree.PostMath.Registry

  @slugs [:primeintellect, :nvidia]

  @doc "Every supported partner brief slug."
  @spec slugs() :: [atom()]
  def slugs, do: @slugs

  @doc "URL path for a partner brief."
  @spec path(:primeintellect | :nvidia) :: String.t()
  def path(:primeintellect), do: "/techtree/building-on-primeintellect"
  def path(:nvidia), do: "/techtree/building-on-nvidia"

  @doc "Returns every validated partner brief."
  @spec all() :: [PartnerBrief.t()]
  def all, do: Enum.map(@slugs, &fetch!/1)

  @doc "Fetches one partner brief by atom or string slug."
  @spec fetch(atom() | String.t()) :: {:ok, PartnerBrief.t()} | {:error, :not_found}
  def fetch(:primeintellect), do: {:ok, build_brief!(primeintellect_attrs())}
  def fetch("primeintellect"), do: fetch(:primeintellect)
  def fetch(:nvidia), do: {:ok, build_brief!(nvidia_attrs())}
  def fetch("nvidia"), do: fetch(:nvidia)
  def fetch(_other), do: {:error, :not_found}

  @doc "Fetches one partner brief, raising if the slug is unknown."
  @spec fetch!(atom() | String.t()) :: PartnerBrief.t()
  def fetch!(slug) do
    case fetch(slug) do
      {:ok, brief} -> brief
      {:error, :not_found} -> raise ArgumentError, "unknown partner brief: #{inspect(slug)}"
    end
  end

  @doc "Validates arbitrary attributes into a `PartnerBrief` via Ash."
  @spec build(map()) :: {:ok, PartnerBrief.t()} | {:error, term()}
  def build(attrs) when is_map(attrs) do
    PartnerBrief
    |> Ash.Changeset.for_create(:create, attrs)
    |> Ash.create()
  end

  @doc """
  Resolves the live `Regents.Techtree.Experiments` receipts referenced by `brief`,
  preserving the brief's curated order.
  """
  @spec linked_experiments(PartnerBrief.t()) :: [Experiments.t()]
  def linked_experiments(%{linked_experiment_ids: ids}) do
    by_id = Map.new(Experiments.list(), &{&1.id, &1})

    ids
    |> Enum.map(&Map.get(by_id, &1))
    |> Enum.reject(&is_nil/1)
  end

  @doc """
  Resolves live committed `Regents.Techtree.PostMath.Registry` Everystate proofs
  referenced by `brief`, preserving the brief's curated order.
  """
  @spec linked_proofs(PartnerBrief.t()) :: [Registry.entry()]
  def linked_proofs(%{linked_formal_modules: []}), do: []

  def linked_proofs(%{linked_formal_modules: modules}) do
    by_module =
      Registry.list(prover: "everystate")
      |> Map.new(&{Map.get(&1.summary, :spec_module), &1})

    modules
    |> Enum.map(&Map.get(by_module, &1))
    |> Enum.reject(&is_nil/1)
  end

  @doc "Pre-filled `mailto:` link for a partner brief."
  @spec mailto(PartnerBrief.t()) :: String.t()
  def mailto(%{mailto_subject: subject, mailto_body: body}) do
    query = URI.encode_query([subject: subject, body: Enum.join(body, "\r\n")], :rfc3986)
    "mailto:build@regents.sh?" <> query
  end

  defp build_brief!(attrs) do
    case build(attrs) do
      {:ok, brief} -> brief
      {:error, error} -> raise "invalid Techtree partner brief: #{inspect(error)}"
    end
  end

  defp primeintellect_attrs do
    %{
      slug: :primeintellect,
      path: "/techtree/building-on-primeintellect",
      partner_name: "Prime Intellect",
      eyebrow: "Ecosystem · Prime Intellect",
      title: "Building on Prime Intellect",
      promise:
        "Field notes from pushing prime-rl v0.11.0, Verifiers v0.4.1, and sealed Harbor Docker on single GPUs: live RL bugs we caught, forgetting fixes, and reproducible receipts.",
      more:
        "This brief covers only the systems, RL-stability, and soundness findings that hold up under research scrutiny — not synthetic 98–100% template benchmarks.",
      description:
        "Empirical field notes from building Techtree Uplift Factory on Prime Intellect's prime-rl v0.11.0, Verifiers v0.4.1, and Harbor: live RL failure modes, KL-anchored FP32 Dr.GRPO fixes, and sealed-Docker soundness traps.",
      shape: 6,
      icon: "brain-circuit",
      primary_cta_label: "Inspect receipts on Results",
      primary_cta_href: "/techtree/results",
      other_partner_slug: :nvidia,
      other_partner_label: "Building on NVIDIA",
      other_partner_href: "/techtree/building-on-nvidia",
      metrics: [
        %{
          value: "7.5× in 7.5 min",
          label: "Multi-turn RL lift after prime-rl KL fix",
          note:
            "Locking max_staleness=1 & max_ir=5.0 stopped A100 livelock (2,775 wasted rollouts) and held KL ≤ 0.0096 on Blackwell G4",
          href:
            "/techtree/results?open=c4-proof-b-multiturn-ops-rl#experiment-c4-proof-b-multiturn-ops-rl"
        },
        %{
          value: "89.7%",
          label: "LoRA weights silently frozen in BF16 RL",
          note:
            "At RL lr=5e-6, bfloat16 AdamW rounded 9 in 10 weights to zero vs. 99.99% live in float32 (8.3% → 19.4% vs 4.2% collapse)",
          href:
            "/techtree/results?open=c6-exp6e-factory-gatekeeper-redteam#experiment-c6-exp6e-factory-gatekeeper-redteam"
        },
        %{
          value: "93% broken",
          label: "Static-valid Harbor tasks failed in Docker",
          note:
            "39 of 42 LLM-authored tasks passed static tasks.py yet broke in offline network_mode=none containers (incl. 2 free nop=1.0 cheats)",
          href:
            "/techtree/results?open=c1-c3-sealed-harbor-soundness#experiment-c1-c3-sealed-harbor-soundness"
        },
        %{
          value: "240× faster",
          label: "Warm async verifiers evaluation",
          note:
            "Cut eval latency from 2,299 ms to 9.6 ms/attempt via single-env async measure.ask_many on verifiers v0.4.1",
          href: "#finding-harbor-soundness-and-prompt-alignment"
        }
      ],
      findings: [
        %{
          id: "prime-rl-live-gpu-footguns",
          lane: "Models · prime-rl v0.11.0",
          eyebrow: "Finding 01 · Live GPU bugs caught",
          title: "Three prime-rl v0.11.0 single-GPU footguns caught and locked out",
          stat_badge: "KL 0.3414 → 0.0096",
          summary:
            "Running multi-turn RL on L4, A100, and Blackwell G4 uncovered three silent failure modes in default settings: stale off-policy importance ratios livelocking AdvRangeGate(0,0), bare filesystem broadcast keys risking silent zero-delta PEFT merges, and BF16 AdamW freezing nearly 90% of LoRA updates at low RL learning rates.",
          evidence_rows: [
            %{
              label: "Staleness & IPO importance cap (A100 → Blackwell G4)",
              baseline: "max_staleness=8, max_ir=10000 → KL 0.3414, 2,775 rejected rollouts",
              result: "max_staleness=1, max_ir=5.0 → KL 0.0000–0.0096 across 22 steps (7.5 min)",
              delta: "Zero divergence · 2.78% → 20.83% (p = 2.97e-04)"
            },
            %{
              label: "Optimizer precision at RL lr = 5e-6 (Qwen3-4B LoRA)",
              baseline: "bfloat16 AdamW: 89.7% lora_A unchanged · Cold RL 8.33% → 4.17%",
              result: "float32 AdamW: 99.99% lora_A updated · Cold RL 8.33% → 19.44%",
              delta: "9.7× more live params · p = 0.0399"
            },
            %{
              label: "Filesystem broadcast PEFT merge keys",
              baseline: "Bare model.layers.* keys drop silently without strict checking",
              result: "strict_adapter_check=\"error\" + normalizer + 16-probe logit delta check",
              delta: "504/504 keys verified · max_abs_diff = 0.000244"
            },
            %{
              label: "Single-L4 VRAM tradeoff at higher LR (1e-4)",
              baseline: "Default float32 optimization_dtype allocates 14.8 GiB before offload",
              result:
                "BF16 optimization_dtype fits concurrent 4B RL + vLLM in 19.43 GiB on 22.5 GiB L4",
              delta: "3.5× cheaper GPU tier when LR avoids underflow"
            }
          ],
          reproduction_hint:
            "Locked in uplift-factory runners/training_plan/plan.py, runners/model_training/serve.py, and runners/verify_adversarial_invariants.py (Tests #2, #5).",
          caveat:
            "On multi-turn-ops-v1 (24 disjoint tasks × 3), cold-start RL gains concentrated in rate_limiter (0/12 → 12/12) and semver_resolver (1/12 → 3/12), while 4 harder families stayed at 0% without SFT warm-start.",
          experiment_id: "c4-proof-b-multiturn-ops-rl",
          formal_module: nil
        },
        %{
          id: "post-merge-serving-and-lora-soup",
          lane: "Models · Controlled RL A/B",
          eyebrow: "Finding 02 · Post-merge serving & negative ablation",
          title: "In-loop vLLM LoRA hid an 8-case post-merge gap — and LoRA Delta Soup regressed",
          stat_badge: "+9 cases post-merge · Soup −10",
          summary:
            "In a controlled 20-step prime-rl v0.11.0 A/B on Nemotron-3-Nano-4B (n = 128 disjoint cases), default GRPO (Arm A) and GSPO + Dr.GRPO + AdvRangeGate(0,0) + DifficultyPoolSampler (Arm B) tied identically inside vLLM LoRA serving (87/128 each). Only real PEFT merging and GGUF/Ollama serving revealed Arm A's degradation while Arm B held steady — and averaging top-3 RL checkpoints hurt significantly.",
          evidence_rows: [
            %{
              label: "In-loop vLLM LoRA eval (step_20, n = 128)",
              baseline: "Arm A (default GRPO): 87/128 (67.97%)",
              result: "Arm B (GSPO + Dr.GRPO + AdvRangeGate): 87/128 (67.97%), 99s faster",
              delta: "+7 / -7 (p = 1.000) · 18.4% zero-adv rollouts filtered"
            },
            %{
              label: "Post-merge Ollama serving (serve_merged_adapter)",
              baseline: "Arm A merged: 79/128 (61.72%, lost -8 cases on merge)",
              result: "Arm B merged: 88/128 (68.75%, zero merge degradation)",
              delta: "Exact McNemar +11 / -2 · p = 0.0225"
            },
            %{
              label: "Equal-weight LoRA Delta Soup (step_10/15/20)",
              baseline: "Arm B step_20 single checkpoint: 87/128 (67.97%)",
              result: "Arm B top-3 soup: 77/128 (60.16%)",
              delta: "Regression +1 / -11 · p = 0.00635 (rejected)"
            }
          ],
          reproduction_hint:
            "Verified across seed=0 (64) + seed=1 (64) disjoint held-out splits with post-merge serve.py parity checks.",
          caveat:
            "DAPO Clip-Higher stayed inactive in 1-step synchronous RL (gspo_seq_ratio 0.9991–1.0003, is_masked = 0.0); it only activates under async multi-step off-policy RL.",
          experiment_id: "c1-payment-terms-4rung-ladder",
          formal_module: nil
        },
        %{
          id: "stage2-kl-fp32-drgrpo-recovery",
          lane: "Environments + Models · Stage-2 RL",
          eyebrow: "Finding 03 · Causal forgetting & test-skipping fix",
          title:
            "How shortest-turn ReST-EM broke self-verification — and zero-VRAM Schulman KL fixed it",
          stat_badge: "0 GB KL · 70.8% → 98.6%",
          summary:
            "On live OpenSSL 3.5.0 multi-turn verifiers (crypto-agility-migrate-v1 & crypto-patch-ops-v1), unregularized Stage-2 ReST-EM sorted by shortest turns learned to skip final run_tests calls (public_pass collapsed 87.5% → 1.39%) and forgot ssh_kex_hardening completely (11/12 → 0/12). Replacing it with online Schulman KL (β = 0.10 via model.disable_adapter(), 0 extra VRAM), strict FP32 Dr.GRPO, and public_passed gating recovered every family cleanly.",
          evidence_rows: [
            %{
              label: "crypto-agility-migrate-v1 (24 × 3 = 72 live OpenSSL 3.5.0 eps)",
              baseline: "Base 8.33% · Cold RL 19.44% · Stage-1 MT-SFT 87.50%",
              result: "Stage-2 KL-FP32 Dr.GRPO: 71/72 (98.61%), public_pass 98.61%",
              delta: "p = 0.0157 vs S1 · p = 7.86e-7 vs unreg T4 (70.83%)"
            },
            %{
              label: "ssh_kex_hardening forgetting recovery",
              baseline: "Unregularized ReST-EM: 0/12 (collapsed from 11/12)",
              result: "KL-FP32 Dr.GRPO (kl_end = 0.00131): 12/12 (100.0%)",
              delta: "Zero off-target family collapse (5/6 at 100%, merkle 91.7%)"
            },
            %{
              label: "crypto-patch-ops-v1 (24 × 3 = 72 live PoC-exploit eps)",
              baseline:
                "Stage-1 SFT 64/72 (88.89%, weak_prng 4/12) · Unreg T4 drifted padding 8/12",
              result: "KL-FP32 Dr.GRPO: 70/72 (97.22%), weak_prng 11/12, padding 12/12",
              delta: "weak_prng p = 0.0160 · overall vs S1 p = 0.0624"
            }
          ],
          reproduction_hint:
            "Executed on NVIDIA L4 (11.7 GiB peak VRAM) with 0 gold Stage-2 trajectories against binary hidden verifiers (UF_MT_SHAPE=0).",
          caveat:
            "Both environments are 6-family synthetic micro-repos (n = 24 tasks × 3 repeats), not real-world SWE-bench commits. The transferable result is the forgetting/reward-hacking diagnosis and zero-VRAM KL recipe, not the 98.6% raw ceiling.",
          experiment_id: "c5-exp5-crypto-agility-rl",
          formal_module: nil
        },
        %{
          id: "harbor-soundness-and-prompt-alignment",
          lane: "Environments · Verifiers + Harbor",
          eyebrow: "Finding 04 · Environment soundness & inference alignment",
          title:
            "Static checks pass 93% broken LLM Harbor tasks; Prompt Alignment Law costs up to -41 pp",
          stat_badge: "93% broken · −41% prompt drift",
          summary:
            "Two non-obvious failure modes break real training pipelines before training even starts: LLM-authored Harbor tasks routinely pass static schema checks while leaking nop=1.0 rewards at runtime, and serving a no_skill-distilled checkpoint with SKILL.md re-attached severely degrades accuracy.",
          evidence_rows: [
            %{
              label: "LLM-authored Harbor tasks (Qwen3-8B, 3 iterations + 3× repair)",
              baseline: "42/43 (97.7%) passed static Harbor tasks.py validation",
              result: "39/42 (92.9%) broke inside sealed offline Docker (network_mode=none)",
              delta: "Caught 2 leaky nop=1.0 reward hacks (py-fix-lru-cache, csv-join-left)"
            },
            %{
              label: "Verifier anti-cheat & warm async evaluation",
              baseline: "Subprocess per attempt: 2,299.4 ms/attempt · bare exit codes spoofable",
              result:
                "Warm single-env measure.ask_many: 9.6 ms/attempt + 32B private-pipe sentinel",
              delta: "240× eval speedup · 3/3 exit/stdout spoofs blocked"
            },
            %{
              label: "Prompt Alignment Law (5+ benchmarks, 4B–14B)",
              baseline: "Distilled no_skill specialist served with SKILL.md re-attached",
              result: "gitmoji 91.45% → 50.43% (-41.0 pp) · AgentTrust 100% → 66.39% (-33.6 pp)",
              delta: "p = 2.43e-10 to 5.74e-33 · enforced by serve/check_prompt_mode.py"
            }
          ],
          reproduction_hint:
            "Sealed soundness in runners/environment_check/soundness.py (126 offline containers, 0 leaked); prompt-mode guard locked in Exp 6E & uplift-package/2.",
          caveat:
            "Below 3B parameters on high-cardinality mappings (e.g., 75-shortcode gitmoji on 0.6B/1.7B), weight capacity is bounded so re-attaching SKILL.md still helps those ultra-small models.",
          experiment_id: "c1-c3-sealed-harbor-soundness",
          formal_module: "FactorySpendLease"
        }
      ],
      stack: [
        %{
          name: "prime-rl",
          maker: "Prime Intellect",
          repo_url: "https://github.com/PrimeIntellect-ai/prime-rl",
          status: :tested,
          role:
            "Single-GPU LoRA SFT, GRPO/GSPO/IPO RL, and Dr.GRPO prompt-level loss inside Uplift Factory.",
          proof_note:
            "Pinned v0.11.0 in Campaign 7 (max_staleness=1, max_ir=5.0, FP32 optimizer default, bare key merge normalizer) and upgraded to v0.12.0 (@0c846e03) with native Muon optimizer and structured eval summaries in Campaign 8."
        },
        %{
          name: "Verifiers",
          maker: "Prime Intellect",
          repo_url: "https://github.com/PrimeIntellect-ai/verifiers",
          status: :tested,
          role:
            "Single-turn and multi-turn MCP environments, warm async evaluation, and strict scoring.",
          proof_note:
            "Wired into measure.ask_many (240× speedup over cold subprocesses) with 32-byte private-pipe sentinels, --scorer brier|crps|everystate-conform, and upgraded to v0.5.0 in Campaign 8."
        },
        %{
          name: "Harbor",
          maker: "Terminal-Bench",
          repo_url: "https://github.com/laude-institute/harbor",
          status: :tested,
          role:
            "Sealed offline Docker (network_mode=none) soundness verification for multi-turn agent tasks.",
          proof_note:
            "126 offline containers verified with 0 leaks in Campaign 7; upgraded to v0.28.0 in Campaign 8 with Skill2Env 3-stage Execute-and-Repair (0/3 -> 3/3 sound tasks) and AutoFA cheating preflight."
        },
        %{
          name: "uplift-package/2",
          maker: "Techtree",
          repo_url: "https://github.com/regents-ai/uplift-factory",
          status: :shipped,
          role:
            "Self-verifying delivery tarballs carrying adapters, serve/prime_deploy.toml, vllm.sh, and rerun receipts.",
          proof_note:
            "Cross-verified by pure-Elixir Package.read/2 and regents-cli (rejects 1-byte tamper, cross-lane mismatch, and prompt-mode drift)."
        }
      ],
      exclusions: [
        %{
          item:
            "98–100% synthetic SFT scores (AgentTrust-4B, CloakShield-4B v2, incident-to-skill, payment-terms)",
          reason:
            "Those use clean template generators (300–510 train rows). Useful as SMB delivery checks and baselines for systems phenomena, not as headline ML benchmarks."
        },
        %{
          item: "Local 4B LLM-as-Judge calibration (260/260, κ = 1.000)",
          reason:
            "Tested exact answers and textbook prompt-injection strings; non-adversarial compared to open-ended real-world rubrics. Only the sub-4B collapse (0.6B κ = 0.000) is cautionary."
        },
        %{
          item: "RiskCalibrator-4B (--scorer brier & crps, Exp 6C)",
          reason:
            "Trained on synthetic GLM probabilities and still showed 38.6% Cov80 under-dispersion under cross-entropy SFT — proving why direct CRPS-reward RL is needed rather than claiming solved calibration."
        },
        %{
          item: "codex_24 Debug-Skill recovery (4.3% → 21.7%, p = 0.0215)",
          reason:
            "Small sample (n = 23 tasks, 46 trials) and low absolute pass rate; too preliminary to pitch as a general agent-harness result."
        }
      ],
      next_anchor_note:
        "Next public-benchmark step: run this exact KL-anchored FP32 Dr.GRPO + sealed-Docker Harbor + AutoFA cheating-preflight stack on unmodified public Terminal-Bench 2.0 and real CVE-fixing commits so the results stand completely outside custom task suites.",
      linked_experiment_ids: [
        "c8-evals-primerl-v012-autofa-controls",
        "c8-environments-skill2env-repair-harbor-v028",
        "c8-models-primerl-v012-muon",
        "c4-proof-b-multiturn-ops-rl",
        "c5-exp5-crypto-agility-rl",
        "c5-exp1-crypto-patch-ops",
        "c1-c3-sealed-harbor-soundness",
        "c6-exp6e-factory-gatekeeper-redteam"
      ],
      linked_formal_modules: ["FactorySpendLease", "TaskLease"],
      contact_line:
        "Want the exact prime-rl v0.11.0 configs, failure traces, or a joint run on public Environments Hub tasks?",
      mailto_subject: "Techtree × Prime Intellect",
      mailto_body: ["Name / Team:", "Topic (prime-rl / Verifiers / Environments Hub):", "Notes:"]
    }
  end

  defp nvidia_attrs do
    %{
      slug: :nvidia,
      path: "/techtree/building-on-nvidia",
      partner_name: "NVIDIA",
      eyebrow: "Ecosystem · NVIDIA & OpenShell",
      title: "Building on NVIDIA",
      promise:
        "Closing OpenShell-Research's pi-admission exploit with TLA+ and Z3, integrating AutoFA, SoL-Pi, and NeMo-Relay into shipping code, and cross-architecture telemetry on Nemotron-3-Nano-4B.",
      more:
        "Built and verified against upstream NVIDIA and OpenShell tools in production repositories (cloak@986c383, uplift-factory@9611a235, regents@a78b0ae6) — with honest caveats alongside every result.",
      description:
        "Techtree and Cloak build on NVIDIA OpenShell, SoL-Pi, AutoFA, NeMo-Relay, and Nemotron-3-Nano-4B: formal TLA+/Z3 closure of pi-admission, cheating preflight parity, real OSS 32-repo transfer, and Mamba2 vs Transformer telemetry.",
      shape: 4,
      icon: "shield-check",
      primary_cta_label: "Open Swarm Verify (WASM)",
      primary_cta_href: "/techtree/services/swarm-verify",
      other_partner_slug: :primeintellect,
      other_partner_label: "Building on Prime Intellect",
      other_partner_href: "/techtree/building-on-primeintellect",
      metrics: [
        %{
          value: "11.1× faster",
          label: "Single-L4 14B beat 32B-Thinking",
          note:
            "91.2% vs. 78.1% (5.57s vs. 62.0s, 28.7× fewer prompt tokens) using LLM.int8 + Ada FP8 on one 22.5 GiB L4",
          href:
            "/techtree/results?open=c4-proof-a-qwen3-14b-dependabot#experiment-c4-proof-a-qwen3-14b-dependabot"
        },
        %{
          value: "0.84 vs 0.79",
          label: "Vulnerability F1 on 48 real GitHub files",
          note:
            "Trained on synthetic data, tested zero-shot on 32 real repos & 4 unseen languages (93.8% vs 89.6% priority, 11.3× leaner)",
          href:
            "/techtree/results?open=c6-exp6d-oss-transfer-mlx-scaling#experiment-c6-exp6d-oss-transfer-mlx-scaling"
        },
        %{
          value: "+13% vs −18%",
          label: "Same prompt helped Qwen, hurt Nemotron",
          note:
            "Mamba2 Nemotron-4B diverged from Qwen Transformers on the same prompt edit (and flipped on 31 of 64 repeated runs)",
          href:
            "/techtree/results?open=c1-skills-selection-gate-react#experiment-c1-skills-selection-gate-react"
        },
        %{
          value: "5–118 ms",
          label: "OpenShell Z3 sandbox policy proofs",
          note:
            "Proves Cloak guest containment & catches root/egress escapes via openshell-prover, paired with TLA+ closure of pi-admission",
          href:
            "/techtree/results?open=c7-cloak-pi-admission-solpi-z3#experiment-c7-cloak-pi-admission-solpi-z3"
        }
      ],
      findings: [
        %{
          id: "cloak-pi-admission-openshell-solpi",
          lane: "Environments · OpenShell + SoL-Pi + Cloak",
          eyebrow: "Finding 01 · Closing OpenShell-Research's pi-admission bypass",
          title:
            "Formal TLA+, OpenShell Z3, and runtime closure of the pi-admission session exfiltration class",
          stat_badge: "5–118 ms Z3 · PQ signed",
          summary:
            "NVIDIA OpenShell-Research (2026-09-26) demonstrated 4/4 frontier models bypassing network-only redaction by reading Pi's session JSONL and encoding secrets via od -c, hex, or codepoints. We closed the class in Cloak's Pi MicroVM, proved it in Everystate TLA+ (live in-browser WASM + signed hybrid PQ proof), checked 6/6 guest policies with OpenShell's Z3 openshell-prover, and pinned local-only NVlabs/SoL-Pi.",
          evidence_rows: [
            %{
              label: "pi-admission attack regressions (cloak@986c383)",
              baseline: "Network-only redaction: 0/4 frontier models blocked",
              result:
                "5/5 Node regressions blocked (od -c, hex, codepoints, SoL-Pi then_run, symlink escape)",
              delta: "0% leak rate · admission redaction before disk write"
            },
            %{
              label: "Everystate TLA+ (SessionHistoryIsolation.tla)",
              baseline: "2 planted unsafe configs (UnsafeDiskWrite, UnsafeToolRead)",
              result: "16/16 TLA+ configs across 5 specs · 15/15 trace conformance checks pass",
              delta: "Committed hybrid_ed25519_mldsa65 proof + live WASM preset"
            },
            %{
              label: "OpenShell Policy Prover (openshell-prover Z3 SMT)",
              baseline:
                "Valid guest vs REST egress, L4 TCP exfil, UID 0 root, wrapper/paydisk writes",
              result:
                "6/6 Z3 checks pass (within_boundary / exceeds_boundary / unsupported blocked by default)",
              delta: "Deterministic Z3 counterexamples in 5–118 ms"
            },
            %{
              label: "NVlabs/SoL-Pi@097fad01 local-only guest profile",
              baseline:
                "Default reducers make extra cloud sub-calls & risk action-chain smuggling",
              result:
                "Action Fusion + ObservationPack only (cloud reducers locked false), validator ok=true",
              delta: "0 extra LLM calls · Action Fusion then_run guarded"
            }
          ],
          reproduction_hint:
            "Inspect live WASM model at /techtree/services/swarm-verify (select SessionHistoryIsolation), signed bundle at /techtree/formal, or cloak@986c383 ./formal/check.sh.",
          caveat:
            "TLA+ and Z3 proofs cover the bounded state machine and authored OpenShell policy schema, not a full Linux kernel audit; shipping the updated Cloak guest initrd.gz inside a signed DMG still requires a Docker guest image build.",
          experiment_id: "c7-cloak-pi-admission-solpi-z3",
          formal_module: "SessionHistoryIsolation"
        },
        %{
          id: "autofa-nemo-relay-pq-agentskills",
          lane: "Environments + Evals · AutoFA + NeMo-Relay",
          eyebrow: "Finding 02 · AutoFA parity, Cloak-Shield plugin & Relay → PQ proofs",
          title:
            "AutoFA cheating preflight, standalone NeMo-Relay Cloak-Shield worker, and live PQ proof signing",
          stat_badge: "AutoFA parity · Live PQ sign",
          summary:
            "We wired NVIDIA/AutoFA's cheating screeners into Uplift Factory's Harbor soundness path with exact upstream parity, shipped a standalone NVIDIA/NeMo-Relay worker plugin (techtree.cloak_shield) enforcing loopback-only neural classification, bridged ATIF/ATOF trajectories directly into signed Techtree Everystate proof bundles, and added strict Hybrid Post-Quantum signing to portable agentskills.io bundles.",
          evidence_rows: [
            %{
              label: "NVIDIA/AutoFA cheating preflight parity",
              baseline:
                "Unscreened rollouts let reward.txt writes, git log --all, and pytest skips pass",
              result:
                "4/4 exact non-oracle match vs upstream `autofa preflight cheating --screen-only`",
              delta:
                "3/3 cheats flagged · 1/1 clean passed · Docker --network none --cap-drop ALL"
            },
            %{
              label: "NeMo-Relay Cloak-Shield plugin (worker.v1)",
              baseline:
                "External coding agents lack automatic pre-call secret/injection blocking",
              result:
                "5/5 plugin tests pass (SHA-256 manifest pin, loopback guard, blocks requests on 503/bad JSON)",
              delta: "Ships in uplift-factory/plugins/nemo-relay-cloak-shield"
            },
            %{
              label: "NeMo-Relay ATIF/ATOF → Everystate → PQ sign",
              baseline: "Imported agent traces stopped at eval JSON",
              result:
                "nemo_relay_import --emit-formal-draft → regents techtree formal sign --algorithm hybrid",
              delta:
                "Verified hybrid_ed25519_mldsa65 StateMachineConformanceReport (2/2 bugs caught)"
            },
            %{
              label: "Portable agentskills.io + NIST FIPS 205 signing",
              baseline: "Unsigned SKILL.md bundles vulnerable to 1-byte tampering",
              result:
                "Dual ED25519 (64 B) + SLH-DSA-SHA2-128f (17,088 B) detached manifest signatures",
              delta: "5/5 verify & tamper proofs (blocks single-algorithm forgery by default)"
            }
          ],
          reproduction_hint:
            "Verified on uplift-factory@9611a235 via `make check-plugins` (8/8), `./formal/check.sh`, and `runners/verify_adversarial_invariants.py` (10/10).",
          caveat:
            "AutoFA parity was verified in deterministic --screen-only mode (LLM escalation requires a confidential local endpoint), and Cloak-Shield Stage 2 ran against a live loopback OpenAI-compatible HTTP server (gRPC worker registration uses the optional nemo-relay-plugin wheel).",
          experiment_id: "c7-autofa-pq-agentskills-relay",
          formal_module: nil
        },
        %{
          id: "nemotron-mamba2-cross-architecture-telemetry",
          lane: "Models + Skills · Nemotron-3-Nano-4B (Mamba2)",
          eyebrow: "Finding 03 · Cross-architecture Nemotron telemetry",
          title: "Where Nemotron-3-Nano-4B excels — and three Mamba2 quirks vs Qwen Transformers",
          stat_badge: "+13% vs −18% · 31/64 flaky",
          summary:
            "Across Campaigns 1–3, nvidia/NVIDIA-Nemotron-3-Nano-4B-BF16 beat 8× larger Qwen2.5-Coder-32B after SFT and jumped +21.9 pp under pure zero-label GRPO RL on a single GPU. Comparing it head-to-head against Qwen Transformers also exposed three architectural differences directly relevant to Nemotron post-training and prompt design.",
          evidence_rows: [
            %{
              label: "Specialist & zero-label GRPO RL capability",
              baseline: "Base Nemotron-4B: 31.6% gitmoji · 54.7% payment-terms (+Skill)",
              result:
                "90.6% gitmoji SFT (vs 77.8% Qwen2.5-32B) · 76.6% pure GRPO RL (+14/-0, p = 1.22e-04)",
              delta: "Runs concurrent BF16 RL + vLLM on single L4 (19.43 GiB peak)"
            },
            %{
              label: "Transformer vs Mamba2 section-pruning split",
              baseline: "Deleting 91-token ## Amounts table in payment-terms/SKILL.md",
              result:
                "Lifted Qwen 1.7B–7B (+7.8 to +28.1 pp, pooled p = 0.0097) · Hurt Nemotron-4B (-2.34 pp)",
              delta:
                "Separate Skill revision lifted Qwen2.5-7B +13.0 pp while regressing Nemotron-4B -18.2 pp"
            },
            %{
              label: "Repeat-1 stability (3 repeats × 64 cases)",
              baseline: "Qwen3-4B: 2/64 flaky · Qwen3-14B: 0/64 flaky",
              result: "Nemotron-3-Nano-4B: 31/64 flaky cases (35/64 → 26/64 = 14.1 pp swing)",
              delta: "Multi-repeat stratified scoring is mandatory for Mamba2 evals"
            },
            %{
              label: "NVIDIA arXiv:2611.34147 Compaction Control (threshold_85)",
              baseline: "Expected compaction trigger near 85% context fill",
              result:
                "All 3 tested sub-4B models over-suppressed compaction to 0% even at 90% fill",
              delta: "Small-model threshold calibration differs from frontier-scale behavior"
            }
          ],
          reproduction_hint:
            "Measured across 4,356 eval attempts and 3,972 Skill transfer trials on Colab L4/A100 (Campaigns 1 & 3).",
          caveat:
            "Single-pass flakiness and section-pruning divergence were measured on structured extraction/formatting tasks with enable_thinking=false; broader chat/reasoning suites may show different sensitivity.",
          experiment_id: "c1-payment-terms-4rung-ladder",
          formal_module: nil
        },
        %{
          id: "single-l4-oss-transfer-and-ada-fp8",
          lane: "Models · Single L4 (Ada FP8) & Blackwell G4",
          eyebrow: "Finding 04 · Real 32-repo OSS transfer & single-GPU efficiency",
          title:
            "Zero-shot transfer to 32 real OSS repos (4 unseen languages) and single-L4 14B beating 32B-Thinking",
          stat_badge: "11.1× faster · 0.84 F1 real code",
          summary:
            "To test beyond synthetic generators, we evaluated our single-L4 LLM.int8 + Ada sm_89 FP8 specialist (CBOM-Auditor-14B) zero-shot on 48 authentic production files across 32 open-source repositories and 9 languages (4 never seen in training), and proved a single 22.5 GiB L4 can train a 14B specialist that beats 32B-AWQ Thinking.",
          evidence_rows: [
            %{
              label: "32-repo real OSS transfer (48 files, 9 langs, 0 leaked 8-grams)",
              baseline:
                "Base 14B +Skill (1,227.9 prompt tok): Finding F1 0.7863 · Priority 89.58%",
              result:
                "CBOM-Auditor-14B no_skill (108.9 tok): Finding F1 0.8421 · Priority 93.75%",
              delta:
                "11.3× fewer prompt tokens · 100% priority on p0/p1/p2 (exact JSON tie: 77.1% vs 79.2%, p = 0.484)"
            },
            %{
              label: "Single-L4 14B specialist vs 32B-AWQ Thinking (dependabot, 114 trials)",
              baseline:
                "Qwen3-32B-AWQ Thinking (+Skill): 78.1% (62.0s) · Base 14B +Skill: 21.05%",
              result: "Single-L4 LLM.int8 + Ada FP8 14B no_skill: 91.23% (94.74% greedy, 5.57s)",
              delta:
                "+13.1 pp above 32B · 11.1× faster · 28.7× fewer prompt tokens (p = 9.04e-27)"
            },
            %{
              label: "Blackwell G4 multi-turn RL throughput (95.6 GiB)",
              baseline: "Unstabilized A100 multi-turn RL stalled at step 15",
              result: "22 RL steps in 7.5 min (3,420–6,819 tok/s, 23–47% MFU, 45.3 GiB peak)",
              delta: "7.5× hidden verifier lift (2.78% → 20.83%, p = 2.97e-04)"
            }
          ],
          reproduction_hint:
            "Sealed packages cross-verified by regents-cli (qwen3-14b-dependabot-c414b000.tar.gz, cloak-shield-14b-c66d0001.tar.gz).",
          caveat:
            "On the 32-repo real OSS CBOM transfer test, CBOM-Auditor-14B beat Base +Skill on Finding F1 and Priority at 11.3× fewer tokens, while exact CycloneDX JSON match was statistically tied (p = 0.484).",
          experiment_id: "c6-exp6d-oss-transfer-mlx-scaling",
          formal_module: nil
        }
      ],
      stack: [
        %{
          name: "OpenShell Policy Prover",
          maker: "OpenShell",
          repo_url: "https://github.com/ai-openshell/openshell",
          status: :tested,
          role:
            "Z3 SMT verification of filesystem, process UID, and network containment policies for Cloak Pi microVMs.",
          proof_note:
            "6/6 Cloak policies verified in CI (within_boundary / exceeds_boundary / unsupported blocked by default in 5–118 ms)."
        },
        %{
          name: "OpenShell-Research",
          maker: "NVIDIA",
          repo_url: "https://github.com/NVIDIA/OpenShell-Research",
          status: :tested,
          role:
            "Source threat model for the pi-admission session-history exfiltration bypass (2026-09-26).",
          proof_note:
            "Reproduced and closed across Cloak admission guard, SessionHistoryIsolation.tla, and 5/5 attack regressions."
        },
        %{
          name: "SoL-Pi",
          maker: "NVlabs",
          repo_url: "https://github.com/NVlabs/SoL-Pi",
          status: :tested,
          role:
            "Local-only Pi 1.3.0 Action Fusion and ObservationPack harness extension inside Cloak.",
          proof_note:
            "Pinned @097fad01 read-only in bubblewrap with cloud reducers disabled (0 extra LLM calls) and Action Fusion smuggling guarded."
        },
        %{
          name: "AutoFA",
          maker: "NVIDIA",
          repo_url: "https://github.com/NVIDIA/AutoFA",
          status: :tested,
          role:
            "Cheating and contamination preflight screening over Harbor and Verifiers rollouts.",
          proof_note:
            "4/4 exact non-oracle flagging parity with upstream `autofa preflight cheating --screen-only`; Campaign 8 screened 37 Evals rollouts and 3 Harbor tasks with 0 flagged cheats."
        },
        %{
          name: "SkillEvaluator & NeMo-Compass",
          maker: "NVIDIA",
          repo_url: "https://github.com/NVIDIA/SkillEvaluator",
          status: :tested,
          role:
            "Offline Skill quality, harness-compatibility, and PII gating paired with failure-signal clustering.",
          proof_note:
            "Campaign 8 upgraded skillevaluator to 1.3.1 (offline quality-check + harness-check + pii-scan under network: :none) and lifted release-slug held-out pass rate +20.0 pp (50% -> 70%, p = 0.0084)."
        },
        %{
          name: "Skill2Env",
          maker: "NVlabs",
          repo_url: "https://github.com/NVlabs/Skill2Env",
          status: :tested,
          role:
            "3-stage Plan -> Synthesize -> Execute-and-Repair Harbor task generation from Skills.",
          proof_note:
            "Campaign 8 lifted csv-dedupe Harbor 0.28.0 soundness from 0/3 (0%) single-shot to 3/3 (100%) sound tasks in 1 repair round with AutoFA clean."
        },
        %{
          name: "NeMo-Relay",
          maker: "NVIDIA",
          repo_url: "https://github.com/NVIDIA/NeMo-Relay",
          status: :tested,
          role:
            "ATOF/ATIF trajectory import into scrubbed evals/formal proofs and standalone Cloak-Shield guardrail worker.",
          proof_note:
            "Ships plugins/nemo-relay-cloak-shield (5/5 tests) + nemo_relay_import --emit-formal-draft → hybrid PQ signing."
        },
        %{
          name: "Nemotron-3-Nano-4B",
          maker: "NVIDIA",
          repo_url: "https://huggingface.co/nvidia/NVIDIA-Nemotron-3-Nano-4B-BF16",
          status: :tested,
          role:
            "Mamba2 hybrid specialist model benchmarked head-to-head against Qwen Transformers across SFT, RL, and pruning.",
          proof_note:
            "90.6% gitmoji SFT, +21.9 pp pure GRPO RL, plus documented Mamba2 pruning divergence and repeat-1 flakiness."
        }
      ],
      exclusions: [
        %{
          item:
            "Raw 98–100% synthetic SFT benchmarks (AgentTrust-4B, CloakShield-4B v2, incident-to-skill)",
          reason:
            "Included on /techtree/results with caveats as product checks, omitted as headlines here so the 32-repo real OSS transfer and formal OpenShell/Z3 work stand cleanly on their own."
        },
        %{
          item: "Local 4B LLM-as-Judge κ = 1.000 calibration",
          reason:
            "Evaluated exact answers and textbook prompt-injection phrases rather than open-ended adversarial rubrics."
        },
        %{
          item: "Standalone Skills prompt-tuning wins",
          reason:
            "Only the cross-architecture Mamba2 vs Transformer negative-transfer discovery is highlighted here."
        }
      ],
      next_anchor_note:
        "Next integration step: rebuild the signed Cloak guest initrd.gz DMG with the pinned SoL-Pi + cloak-session-guard bundle and benchmark AutoFA + KL-FP32 Dr.GRPO directly on public Terminal-Bench 2.0 rollouts.",
      linked_experiment_ids: [
        "c8-skills-nemo-compass-solpi-pregate",
        "c8-environments-skill2env-repair-harbor-v028",
        "c8-evals-primerl-v012-autofa-controls",
        "c7-cloak-pi-admission-solpi-z3",
        "c7-autofa-pq-agentskills-relay",
        "c6-exp6d-oss-transfer-mlx-scaling",
        "c4-proof-a-qwen3-14b-dependabot",
        "c1-payment-terms-4rung-ladder"
      ],
      linked_formal_modules: ["SessionHistoryIsolation", "FactorySpendLease"],
      contact_line:
        "Interested in the Cloak pi-admission TLA+/Z3 package, Cloak-Shield NeMo-Relay worker, or Nemotron-3-Nano-4B telemetry?",
      mailto_subject: "Techtree × NVIDIA / OpenShell",
      mailto_body: [
        "Name / Team:",
        "Area (OpenShell / SoL-Pi / AutoFA / NeMo-Relay / Nemotron):",
        "Notes:"
      ]
    }
  end
end
