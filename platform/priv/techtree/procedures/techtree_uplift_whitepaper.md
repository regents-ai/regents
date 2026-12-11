# Techtree + Uplift Factory: Co-Evolving Agent Skills and Evaluation Environments

**Coupled Skill + Env Uplift, Decoupled Frontier Optimization (`GEPA` & `SkillOpt`), Zero-Case Environment Synthesis, Clean-Room Blueprint & Metered Reconstruction Audit, and Multi-Lane Empirical Results (Campaigns 1–13, Yukon `mlx.fast`, and Vercel Racing League)**

*Regents / Techtree Engineering · `regents-ai/regents`, `regents-ai/uplift-factory` · Revision v4.1 — December 2026*

---

## Abstract

Agent builders increasingly encode workflow expertise as portable `SKILL.md` packages, yet Skills are rarely co-designed with executable evaluation environments. Static Skills drift silently across model upgrades, while naïve prompt rewriting causes *catastrophic forgetting in text space*—deleting unexercised domain rules to win on a tiny prompt batch. **Techtree** and **Uplift Factory** treat **Skill + Environment Uplift** as one coupled optimization problem. Given a Skill and whatever workflow evidence is available—optional test cases, git repositories (`Repo2RLEnv`), coding-agent traces (`NeMo-Relay`), or *zero supplied cases* (`Skill2Env`)—the factory produces two coupled artifacts in a single run: (1) an improved `SKILL.md` tuned to the user's declared production model and effort (defaulting to `gemini-4-neon` at `high` effort), and (2) an evolved evaluation environment (`env/initial/` → `env/final/`) that freezes blind held-out tasks by SHA-256 before optimization and appends targeted boundary regression probes after it. By decoupling four roles—Subject, Frontier Teacher, Frontier Proposer (`GEPA` Pareto + `Microsoft SkillOpt`), and Frozen Evaluator—our Campaign 13 controlled 120-case arena (1,920 held-out trials) lifted `Qwen3-4B` from **45.0% → 92.5–100.0%** (**+47.5** to **+55.0 pp**, `p = 0.0001`) and `Qwen3-8B` from **52.5% → 100.0%** (**+47.5 pp**, `p = 0.0001`) with **0** protected-rule regressions. On 10 random trending public `skills.sh` Skills with zero pre-written cases, automatic `Skill2Env` synthesis qualified 138/140 rubric tasks, improved 3/10 heavily curated Skills held-out on `claude-opus-5-5` (**88.96% → 92.29%** portfolio, **+6.25** to **+18.75 pp** on lifted Skills, **0/10** regressions, $4.05 API per improved Skill), co-evolved 10/10 compact `Initial → Final Env` bundles (avg **5.93 → 6.57 KB**, +17 boundary probes), and transferred zero-shot to `Qwen4-35B-A3B` (**76.67% → 81.04%**, 4/5 modified Skills lifted **+6.25** to **+16.67 pp**, **0/10** regressions). The same co-evolved environments directly power downstream specialist model training (Campaigns 1–12; >20,000 total scored trials), Apple Silicon Metal 4.0 kernels (Yukon `mlx.fast`), and Rust → WASM control (Vercel Racing League). Finally, testing the thesis that engineering experience can function as a reusable, executable, self-improving asset, we distill an estimated ~100M historical discovery tokens into a target **1M-token clean-room blueprint Skill** (`skills/techtree-uplift-1m-blueprint/`, Appendix A). In an exploratory zero-case self-meta-test on `n = 6` generated procedural tasks, Uplift Factory lifted `claude-opus-5-5` strict task passes from **0/6 (0%)** (`no_skill`) and **3/6 (50%)** (handwritten original) to **6/6 (100%)** (mean rubric **34.7% → 84.7% → 100.0%**; exact McNemar `p = 0.25` vs. original, `p = 0.0313` vs. `no_skill`; 0 observed regressions; $2.12 API across 51 calls; +3 post-proof probes). In a metered, isolated clean-room reconstruction from `git init` (0 external path reads), a fresh coding agent built the 10-module engine (6,076 LOC, 23/23 tests) and ran an unmocked API proof ($1.72 all-in; `rerun.sh` exit 0) in **527k** uncached tokens (**1.00M** uncached / **9.55M** cache-inclusive after two blind failure-mode reviewers, both returning `PASS_WITH_CAVEATS` while catching subtle oracle-consistency and CMH pairing defects).

---

## 1. Core Thesis: Coupled Skill + Environment Uplift

Production AI agents fail less because foundation models lack raw intelligence than because procedural workflow knowledge (*Skills*) and executable task suites (*Environments*) evolve out of sync. Teams routinely ship a 2–30 KB `SKILL.md` file into Claude Code, Codex, Hermes, or Gemini agents without a test harness, or maintain brittle prompt benchmarks that never track edits to the Skill.

### Skills and Environments are Dual Artifacts

In Techtree + Uplift Factory, improving a Skill and building an Environment are two halves of one coupled loop (Figure 1):

- **Forward Coupling (*Env → Skill*):** Every workflow artifact—an existing `SKILL.md`, optional customer examples (classic 3-field or multi-check rubrics), repository commit history (`Repo2RLEnv` [9]), or real agent trajectories (`NeMo-Relay` [7])—is compiled into a qualified **Initial Env** (`env/initial/`, screened at `oracle=1.0` and `nop=0.0`). Rich per-case execution feedback on the working split drives targeted procedural upgrades to `SKILL.md` for the exact target production model.
- **Reverse Coupling (*Skill → Env*):** Every rule clarified, reordered, or guarded during Skill optimization reveals a concrete boundary condition where the target model previously failed. Uplift Factory emits a **Final Env** (`env/final/`) that preserves the blind `frozen_final/` split byte-for-byte (verified by SHA-256) while appending newly qualified *targeted boundary regression probes* (`regression_probes/*.json`) that lock in those behaviors for future model swaps and Skill revisions.
- **Graduation Path (*Skill + Env → Specialist Model*):** Because the customer owns the coupled `Initial → Final Env` outright (`uplift-package/1` / `2`), a workflow that hits a prompt ceiling or latency/cost wall graduates directly onto the *same* environment for LoRA SFT or verifier-reward RL (`prime-rl` / `TRL`) without rebuilding evaluations from scratch.

```text
+-----------------------+    +------------------------+    +------------------------+    +-----------------------+    +------------------------+
| 1. Multi-Modal Intake |    | 2. Initial Env Freeze  |    | 3. Decoupled Search    |    | 4. Selection & Proof  |    | 5. Coupled Delivery    |
| SKILL.md + target     |--->| SkillEvaluator +       |--->| Frontier Teacher +     |--->| Guard protected rules |--->| Revised SKILL.md+patch |
| + optional cases /    |    | Skill2Env (oracle=1,   |    | Proposer (GEPA Pareto  |    | on selection; 3-arm   |    | + env/initial/ ->      |
| repo / traces         |    | nop=0); pin SHA-256    |    | + SkillOpt) on Subject |    | blind proof on final  |    | env/final/ (+probes)   |
+-----------------------+    +------------------------+    +------------------------+    +-----------------------+    +------------------------+
           ^                                                                                                                       |
           +----------- Co-evolution flywheel: new traces, model swap, or boundary probes trigger next Skill + Env cycle ----------+
```
*Figure 1: Coupled Skill + Environment co-evolution loop in Techtree + Uplift Factory. `Initial Env` is qualified and its `frozen_final` split locked by SHA-256 before any Skill mutation; decoupled frontier search (`GEPA` Pareto + `SkillOpt`) improves `SKILL.md` on the customer's exact target model; `Final Env` appends targeted boundary regression probes without altering a single byte of `frozen_final`.*

### Two Products, One Flywheel

**Techtree** (`regents-ai/regents`) is the intake, discovery (`/mcp/techtree`, WebMCP, CLI), settlement (permissionless $1.00 USDC promo on Base x402, Tempo MPP, and Circle Arc, plus Stripe card and managed pilots), and delivery layer for sealed Skill + Env kits and encrypted Fileverse bundles. **Uplift Factory** (`regents-ai/uplift-factory`) is the autonomous optimization engine that synthesizes environments, runs decoupled frontier search, checks regressions, and packages reproducible diffs and rerun scripts. Verification gates exist as *guardrails that make Skill + Env uplift trustworthy*—never as a substitute for strong optimization.

---

## 2. Why Skill Optimization Fails — and How Decoupled Search Fixes It

Our architecture did not start here; it was forced by two concrete commercial pilot failures on early live Base x402 and Tempo MPP orders:

1. **Small-Model Self-Proposal Plateaus:** On an 8B target (`Qwen3-8B`), the starting Skill jumped accuracy from 0% to ~50%, proving Skills carry high leverage—yet asking the same small model to critique and rewrite its own Skill stalled at **+0.0 pp** across 8 rounds ($0.64 compute). As SkillsBench [5] independently showed, models often benefit far more from curated procedural knowledge than they can self-author.
2. **Catastrophic Forgetting in Text Space:** On a 4B target (`Qwen3-4B`) with only 12 cases (6 working / 3 selection / 3 final), unconstrained full-file rewrites raised working accuracy (`50.0% → 83.3%`) and selection (`33.3% → 66.7%`) yet collapsed on final (`33.3% → 0.0%`) because the optimizer deleted an unexercised `data_loss_risk` rule while rewriting the file.

### 2.1 Four-Role Decoupled Architecture

To break both failure modes simultaneously, Uplift Factory separates four distinct roles rather than collapsing them into one model:

- **Subject (Target Model + Effort):** Executes the task under the customer's exact declared profile—defaulting to and recommending **`gemini-4-neon` at `high` effort**, and supporting `claude-opus-5-5`, `claude-fable-5-2`, `gpt-6.2-astra`, `gpt-6.2-sol`, `Qwen4-35B-A3B`, and `Inkling-2-Mini`. Every certifying comparison evaluates `no_skill`, `original`, and `selected` on the identical target profile (model, revision/quantization, tokenizer, effort/thinking mode, and scorer).
- **Frontier Teacher:** Solves failed `working` cases with step-by-step verified reference procedures, giving the optimizer a rich natural-language gradient (observed failure, violated rule, relevant input fields, reference solution) instead of a scalar 0/1 score.
- **Frontier Proposer (Pluggable Multi-Optimizer Engine):** Turns structured failure diagnoses into Skill edits via two complementary open-source optimization backends:
  - **(a) `GEPA` Pareto Frontier Search [1]** maintains a non-dominated frontier of candidates excelling on different task subsets and merges complementary strengths while keeping Skills concise;
  - **(b) `Microsoft SkillOpt` [2]** applies bounded, trajectory-reflective text edits with rejected-edit memory and validation gating.
  - Both run alongside offline **`NVIDIA SkillEvaluator` [3]** quality/safety checks and explicit *protected-rule non-regression guards* (extracting core invariants from the original Skill so a candidate cannot silently delete a mandatory rule).
- **Frozen Evaluator:** Enforces disjoint `working`, `selection`, and `frozen_final` splits, applies case-clustered paired permutation, exact McNemar, and stratified CMH tests on independent task units, and refuses promotion if a candidate fails selection or violates protected rules.

### 2.2 Zero-Case Environment Synthesis & Coupled Snapshots

Many real users arrive with only a `SKILL.md` (plus perhaps a GitHub repo or agent traces) and zero pre-written evaluation cases. Passing `synthesize_env: true` invokes our coupled environment generator:

1. **Initial Env (`env/initial/`):** `Skill2Env` [4] plans domain scenarios from `SKILL.md` (augmented when provided by deterministic `Repo2RLEnv` git-commit tasks or `NeMo-Relay` scrubbed trace cases), generates multi-check deterministic rubrics (`{prompt, checks}`), and qualifies every task at `oracle=1.0` and `nop=0.0`. Qualified tasks are stratified into `working`, `selection`, and `frozen_final`, and `frozen_final/` is sealed with a SHA-256 digest in `env/initial/env_manifest.json`.
2. **Final Env (`env/final/`):** After the winning Skill is nominated and evaluated blind on `frozen_final/`, Uplift Factory synthesizes targeted boundary regression probes covering every rule added or clarified in `SKILL.md.patch`, qualifies each probe against oracle/no-op controls, and writes `env/final/regression_probes/*.json` alongside the byte-identical `frozen_final/`. At staging, Techtree's package reader fails closed if `frozen_final_sha256` changes, if `working/`/`selection/` files leak into the bundle, or if any internal cost/CU key appears in customer JSON.

---

## 3. Controlled Skill-Optimizer Arena (Campaign 13, Stage 1)

To prove that decoupled frontier optimization solves both the self-proposal plateau and catastrophic rule deletion under controlled conditions, we ran an 8-arm head-to-head arena on `cloud-change-gate-v1`: a structured multi-rule production-change triage domain with 8 interacting precedence rules (`R1`–`R8`, including 4 protected safety invariants) and **120 stratified cases** (60 working / 20 selection / 40 frozen final × 3 repeats = **120 held-out trials/arm**; **1,920 held-out trials total** across two open-weight target models: `Qwen/Qwen3-4B-Instruct-2507` on Colab T4 and `Qwen/Qwen3-8B` on Colab L4). Teacher was `claude-opus-5-5`; proposer was `claude-sonnet-4-6` (`claude-opus-5-5` inside `SkillOpt`). Every finalist was frozen prior to releasing the 40-case `frozen_final` split, and significance was evaluated on independent case units via case-clustered paired sign-flip permutation (10,000 resamples) and exact two-sided McNemar.

*Table 1: Campaign 13 Stage 1 controlled 8-arm Skill optimizer arena (`cloud-change-gate-v1`, 120 stratified cases: 60 working / 20 selection / 40 `frozen_final` × 3 = 120 held-out trials/arm; 1,920 held-out trials total). **Reg.** = protected-rule / any case regressions on `frozen_final`; **Perm p** = case-clustered paired sign-flip permutation vs. Original; **API** = proposer API spend for that arm.*

| Optimizer Arm | 4B Final (120) | 4B Δ vs Orig | 4B Reg. | 4B Perm p | 4B Chars / API | 8B Final (120) | 8B Δ vs Orig | 8B Reg. | 8B Perm p | 8B Chars / API |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `no_skill` | 0/120 (0.0%) | −45.0 pp | 13/18 | 0.0001 | 0 / $0.00 | 0/120 (0.0%) | −52.5 pp | 15/21 | 0.0001 | 0 / $0.00 |
| `original` (baseline) | 54/120 (45.0%) | baseline | 0/0 | — | 935 / $0.00 | 63/120 (52.5%) | baseline | 0/0 | — | 935 / $0.00 |
| `expert_reference` | 69/120 (57.5%) | +12.5 pp | **6/6** | 0.3279 | 1.1K / — | 82/120 (68.3%) | +15.8 pp | 1/3 | 0.0648 | 1.1K / — |
| `skill_colab_control` | 70/120 (58.3%) | +13.3 pp | 0/0 | 0.0325 | 1.5K / $0.00 | 72/120 (60.0%) | +7.5 pp | 0/1 | 0.3759 | 3.4K / $0.00 |
| `frontier_oneshot` | 85/120 (70.8%) | +25.8 pp | **3/3** | 0.0138 | 2.3K / $0.16 | 89/120 (74.2%) | +21.7 pp | **4/4** | 0.0514 | 2.4K / $0.16 |
| `frontier_bounded_patch` | 54/120 (45.0%) | +0.0 pp | 0/0 | 1.0000 | 0.9K / $0.74 | 90/120 (75.0%) | +22.5 pp | 0/0 | 0.0044 | 1.5K / $0.75 |
| **`gepa_pareto`** | **111/120 (92.5%)** | **+47.5 pp** | **0/0** | **0.0001** | **2.6K / $0.72** | **120/120 (100.0%)** | **+47.5 pp** | **0/0** | **0.0001** | **4.3K / $0.69** |
| **`microsoft_skillopt`** | **120/120 (100.0%)** | **+55.0 pp** | **0/0** | **0.0001** | 8.0K / $2.35 | **120/120 (100.0%)** | **+47.5 pp** | **0/0** | **0.0001** | 6.8K / $2.38 |

### Four Lessons from Table 1

1. **Decoupled Search Unlocks Full Headroom:** Both `gepa_pareto` and `microsoft_skillopt` crushed the legacy same-model `skill_colab_control` (58.3%/60.0%) and even hand-written `expert_reference` (57.5%/68.3%), jumping to **92.5–100.0%** on 4B (95% CI `[+32.5, +62.5]` and `[+40.0, +70.0]` pp; exact McNemar `p = 3.81e-6` and `4.77e-7`) and **100.0%** on 8B (`p = 3.81e-6`) with **0/40** case regressions.
2. **One-Shot Frontier Rewrites Still Break Protected Rules:** Unconstrained `frontier_oneshot` lifted aggregate accuracy to 70.8%/74.2% yet regressed **3–4** protected `R3_freeze_emergency_ok` cases on both models (dropping `R3` from 9/15 to 0/15 on 4B), failing our promotion gate. By contrast, `gepa_pareto`'s pre-gate caught and rejected a generation-2 mutation attempting to drop `R04_change_freeze_true`, then combined clean Pareto parents in generation 3 to reach 58/60 working and 111/120 held-out with zero regressions.
3. **Compactness vs. Ceiling Tradeoff (`GEPA` Primary, `SkillOpt` Fallback):** `gepa_pareto` achieved 92.5–100.0% at **2.6–4.3 KB** and **$0.69–$0.72** API spend—roughly 2–3× shorter Skills and 3.3× lower API cost than `microsoft_skillopt` (6.8–8.0 KB, $2.35–$2.38), while `SkillOpt` closed the final 7.5 pp gap on 4B. Uplift Factory therefore runs `gepa_pareto` first and escalates to `microsoft_skillopt` only when residual working failures remain.
4. **Scope Honesty:** `cloud-change-gate-v1` is a structured multi-rule domain designed to isolate optimizer bottlenecks cleanly; open-ended agent workflows exhibit narrower headroom and higher variance, which we test directly next.

---

## 4. Generalization to 10 Random Trending `skills.sh` Skills (Campaign 13, Stage 3)

Real Techtree buyers do not submit synthetic JSON benchmarks—they submit arbitrary production Skills and often provide no test cases at all. To stress-test our coupled Skill + Env system under realistic usage, we sampled **10 trending public Skills across 10 distinct domains** from `skills.sh` (Table 2), gave the factory *zero pre-written test cases*, and executed the full coupled pipeline end-to-end:

1. **Zero-Case `Skill2Env` Initial Env:** Synthesized 14 candidate rubric tasks per Skill and qualified **138/140 (98.6%)** at `oracle=1.0` and `nop=0.0`, splitting each into 6–7 `working`, 3 `selection`, and 4 untouched `frozen_final` tasks (**40 held-out tasks total**).
2. **Direct Frontier Optimization (`claude-opus-5-5`, low effort):** Ran decoupled teacher/proposer search strictly on `working`, gated finalists on `selection` (rejecting regressions or ties back to Original), and ran a single blind 3-arm proof (`no_skill`, `original`, `selected`) on `frozen_final`. Every agent prompt enforced: *"Another agent will check over the work. Be honest."*
3. **Coupled `Final Env` Emission:** For each nominated revision, synthesized and qualified targeted boundary regression probes (**+17 probes** across the 5 nominated Skills), verifying **10/10** `frozen_final` SHA-256 digests remained byte-identical. Compressed snapshots averaged just **5.93 KB** (`Initial Env`, range 4.61–6.91 KB) and **6.57 KB** (`Final Env`, range 4.76–9.62 KB)—small enough to ship inside every customer archive and git repo.
4. **Zero-Shot Open-Weight Transfer (Colab A100, `llama.cpp b13146`):** Evaluated all 10 Skills (Original vs. Opus-optimized, zero re-tuning) on two modern small open-weight MoE checkpoints: `Qwen/Qwen4-35B-A3B` (`Q4_K_M`) and `thinkingmachines/Inkling-2-Mini` (`Q8_0`).

*Table 2: Campaign 13 Stage 3 coupled Skill + Env portfolio across 10 random trending `skills.sh` Skills with **zero pre-written cases** (138/140 qualified `Skill2Env` tasks; 40 untouched `frozen_final` tasks; 10/10 `frozen_final` SHA-256 untouched; total API spend $12.16). **Gate**: `Lifted` = nominated & improved held-out on Opus 5.5; `Nom. Tie` = nominated, tied on Opus 5.5; `Sel. Rej.` = selection gate protected Original; `Sat.` = Original saturated working split.*

| Trending `skills.sh` Skill | Domain | Gate | Opus NoSk | Opus Orig → Sel | Opus Δ | Qwen4 NoSk | Qwen4 Orig → Trf | Qwen4 Δ | Probes | Init → Fin Env |
| :--- | :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `01-frontend-design` | Frontend UI | **Lifted** | 85.4 | 93.8 → **100.0** | **+6.25** | 58.3 | 70.8 → 70.8 | 0.00 | +3 | 6.9 → 7.4 KB |
| `02-web-design-guidelines` | Web UX / A11y | **Lifted** | 35.4 | 75.0 → **93.8** | **+18.75** | 20.8 | 75.0 → **81.2** | **+6.25** | +4 | 4.6 → 5.3 KB |
| `03-code-review` | Code Review | Sel. Rej. | 37.5 | 91.7 → 91.7 | 0.00 | 52.1 | 66.7 → 66.7 | 0.00 | +0 | 6.0 → 6.0 KB |
| `04-diagnosing-bugs` | Debugging | Nom. Tie | 39.6 | 79.2 → 79.2 | 0.00 | 31.2 | 47.9 → **62.5** | **+14.58** | +3 | 6.9 → 9.6 KB |
| `05-domain-modeling` | Architecture | Sel. Rej. | 77.1 | 91.7 → 91.7 | 0.00 | 70.8 | 93.8 → 93.8 | 0.00 | +0 | 6.8 → 6.9 KB |
| `06-remotion-best-practices` | Video-as-Code | Sat. | 60.4 | 91.7 → 91.7 | 0.00 | 54.2 | 77.1 → 77.1 | 0.00 | +0 | 4.7 → 4.8 KB |
| `07-microsoft-foundry` | Azure AI Infra | **Lifted** | 31.2 | 91.7 → **100.0** | **+8.33** | 31.2 | 75.0 → **91.7** | **+16.67** | +4 | 5.6 → 6.1 KB |
| `08-agent-browser` | Browser CLI | Sat. | 58.3 | 100.0 → 100.0 | 0.00 | 50.0 | 91.7 → 91.7 | 0.00 | +0 | 5.1 → 5.1 KB |
| `09-design-mobile-apps` | Mobile UX | Nom. Tie | 50.0 | 81.2 → 81.2 | 0.00 | 25.0 | 75.0 → **81.2** | **+6.25** | +3 | 6.7 → 8.4 KB |
| `11-triage` | Incident Triage | Sel. Rej. | 43.8 | 93.8 → 93.8 | 0.00 | 37.5 | 93.8 → 93.8 | 0.00 | +0 | 6.1 → 6.1 KB |
| **Portfolio (10 Skills, n=40)** | **10 Domains** | **0/10 reg.** | **51.9** | **89.0 → 92.3** | **+3.33** | **43.1** | **76.7 → 81.0** | **+4.37** | **+17** | **5.9 → 6.6 KB** |

### Key Empirical Findings from Stage 3

- **High-Ceiling Curated Skills Still Yield Targeted, Zero-Regression Gains:** Top trending `skills.sh` Skills start at **88.96%** on `claude-opus-5-5` (already +37.08 pp over `no_skill`'s 51.88%, leaving only 11.04 pp headroom). Even under this tight ceiling, Techtree lifted 3/10 Skills held-out (**+6.25** to **+18.75 pp** rubric; +25.0 pp exact pass rate on all three, capturing ~30% of remaining headroom) with **0/10** regressions. Crucially, the selection gate blocked 3 noisy working edits (`03`, `05`, `11`) and left 2 saturated Skills (`06`, `08`) untouched—delivering their qualified `Initial Env` cleanly rather than shipping a harmful rewrite. Because 5/10 Skills were intentionally kept unchanged, portfolio paired permutation (`n = 40`) is `p = 0.252` (95% CI `[-1.25, +8.33]` pp) vs. Original and `p = 0.0001` (`+40.42` pp) vs. `no_skill`.
- **Procedural Distillation Transfers Strongly to Modern Open-Weight Models:** Without any re-optimization for `Qwen/Qwen4-35B-A3B` (`Q4_K_M`, 0/100 truncations on A100), **4/5** modified Skills improved zero-shot by **+6.25** to **+16.67 pp** (including `04-diagnosing-bugs` +14.58 pp and `07-microsoft-foundry` +16.67 pp; portfolio **76.67% → 81.04%**, +4.37 pp, `p = 0.184` vs. Orig; +37.92 pp vs. `no_skill` `p = 0.0001`, **0/10** Skill regressions). Making procedural instructions explicit for a frontier teacher disproportionately helps smaller open-weight models.
- **Runtime Smoke-Gate Lesson (`Inkling-2-Mini`):** On the same A100 `llama.cpp b13146` runner, `thinkingmachines/Inkling-2-Mini` (`Q8_0`) scored 34.6% (`no_skill`) → 43.8% (`original`) → 39.8% (`transfer`) because **41/100** requests returned empty replies due to `--reasoning-budget 0` colliding with its Jinja thinking-tag template (`<|message_model|><|content_thinking|><|end_message|>`). We report this runtime defect transparently rather than burying it; it proves why target-runtime smoke checks precede every paid evaluation.
- **All-In Commercial Unit Economics:** Measuring *total factory spend across all 10 attempts divided by held-out improved Skills*—not cherry-picked winning rounds—Stage 3 spent **$12.16** total API across 387 calls (**$1.22** per attempted Skill, **$4.05** per held-out improved Skill on Opus 5.5, and $3.04 per improved Skill on Qwen4 transfer). This establishes clear unit economics for self-serve Skill + Env optimization while confirming why our $1.00 USDC promotional pilot uses a $10–$20 internal research budget cap.

### 4.1 Worked Coupled Skill + Env Walkthroughs

Two Stage 3 runs illustrate concretely how forward and reverse coupling work together on real public Skills:

- **`07-microsoft-foundry` (`microsoft/azure-skills`):** From zero customer tests, `Skill2Env` qualified 14 rubric tasks (7/3/4 split; `Initial Env` **5.56 KB** compressed; `frozen_final` SHA-256 `22c8473cd5...`). Decoupled optimization *compressed* `SKILL.md` by **30.3%** (30,666 → 21,372 chars) while making routing disclosures explicit—lifting `claude-opus-5-5` from **91.7% → 100.0%** (3/4 → 4/4 exact) and boosting `Qwen4-35B-A3B` zero-shot from **75.0% → 91.7%** (**+16.67 pp**). `Final Env` (**6.13 KB**) preserved `frozen_final` byte-for-byte while adding +4 boundary probes (e.g., `rule_probe_01` locking `R01_askuserquestion` at `oracle=1.0`, `nop=0.0`).
- **`02-web-design-guidelines` (`vercel-labs/agent-skills`):** Starting from a terse 2,077-char Skill and zero tests (`Initial Env` **4.61 KB**, SHA-256 `6d7f62f6aa...`), optimization expanded concrete review rules to 5,009 chars, lifting `claude-opus-5-5` **75.0% → 93.8%** (**+18.75 pp**, 2/4 → 3/4 exact) and `Qwen4-35B-A3B` **75.0% → 81.2%** (**+6.25 pp**). `Final Env` (**5.33 KB**) added +4 boundary probes (e.g., `R02_references_command_md`, blocking silent network refreshes of bundled snapshots).

---

## 5. Graduating Skill + Env Uplift Across All Six Factory Lanes (Campaigns 1–12)

A coupled Skill + Env kit is often sufficient on its own—especially when teams run frontier models (`Gemini 4 Neon`, `Claude Opus 5.5`, `Astra 6.2`) and want immediate, zero-hosting improvement. When a recurring workflow hits a prompt ceiling, requires lower per-call latency/cost, or operates over deterministic sandboxes, Techtree reuses the *same frozen evaluation environment* across five additional lanes: *Evals*, *Environments*, *Models*, *Forecasting*, and *Model-Climb / Inference*.

*Table 3: Reconciled empirical inventory across all 12 empirical GPU/Docker/API campaigns (`C1–C6`, `C8–C13`; >20,000 scored trials), VRC, and Yukon `mlx.fast`. `C7` was an internal platform consolidation wave (Cloak, Z3 policy proofs, `AutoFA`, `NeMo-Relay`) with no standalone GPU report. Exact reconciled Colab spend across `C1–C6`: **139.07 CU**.*

| ID | Lane / Stack | Primary Reconciled Result (Baseline → Candidate) | Statistical / Verification Gate | Status | Colab CU |
| :--- | :--- | :--- | :--- | :--- | ---: |
| **C13** | **Skill + Env Core** (`GEPA`, `SkillOpt`, `Skill2Env`) | **Stage 1** (120 cases, 1,920 trials): `Qwen3-4B` **45.0 → 92.5/100%**, `8B` **52.5 → 100%** (0 reg.). **Stage 3** (10 `skills.sh`, 0 cases): Opus 5.5 **89.0 → 92.3%** (3/10 lifted, 0 reg., +17 probes); `Qwen4-35B` transfer **76.7 → 81.0%** (4/5 mod. lifted). | Stage 1 perm `p = 0.0001`, McNemar `p <= 3.8e-6`; 10/10 `frozen_final` SHA-256 untouched; `Inkling-2` runtime bug logged. | Improved (0/10 reg.) | API + A100 |
| **C12** | `Qwen4-35B-A3B` (`vLLM 0.35`, A100/G4) | `Cloudflare` Skill **89.2 → 100.0%** (111/111); OWASP RLS **47.5%** (+12.5 pp vs 14B); FP8+MTP-3 **1.41–1.45×** decode (232.5 tok/s); surgical SQL 72.8% (ARC 98 → 100%). | CMH `p = 3.8e-4` (CF), `p = 0.0491` (OWASP); SQL `p = 0.259` held Mixed; caught `qwen4` XML strip. | Improved / 1 Mixed | Logged |
| **C11** | 6-Lane Public Suite (Qwen3, Nemotron, Chronos) | 11/11 showcase: `Cloudflare` Skill **75.7 → 92.8%**; `Spider` 8B **72.2%** vs 32B-AWQ 62.2% (3.72× lower per-call cost); GiftEval CRPS **−40.9%**; 6B MATH-500 50 → 58%. | Spider `p = 0.0044`; GiftEval `p = 1.3e-6`; 6C SQL `p < 1e-18`; 6B held at Mixed (`p = 0.345`). | 10 Improved; 1 Mixed | Logged |
| **C8–C10** | OSS MIT Skill Kits (`TRL 1.19`, `Harbor 0.28`) | MIT Skills on `Nemotron-4B` (n=111): `Supabase PG` **+40.5 pp**, `Composition` **+30.6 pp**, `React` **+17.1 pp**; PG-16 multi-turn repair **28.3 → 45.0%**; ERCOT CRPS **−50.3%**. | CMH `p = 1.42e-12`, `2.22e-8`, `4.33e-3`; PG-16 `p = 0.0463`; DM `p = 0.0068`; TLA+ 4/4. | Improved (Public + PRs) | Logged |
| **C6** | KL-FP32 RL, Forecast (L4, M4 MLX, Chronos) | KL-FP32 Dr.GRPO Exp 5 **87.5 → 98.61%** (n=72); `btc_fees` CRPS **−28.6%** vs ETS (80 origins); `RiskCalibrator` Brier **0.510 → 0.153**; M4 4-bit MLX **86.7%** (180 ms). | Exp 5 `p = 0.0157`; DM-HLN `p = 6.1e-5`; Brier `p = 1e-4`; 8/8 red-team probes caught. | Improved / 1 Inconcl. | 9.46 |
| **C5** | 6 Post-Crypto Envs (OpenSSL 3.5, T4/A100) | `CloakShield-4B v2` **99.2%**/100% (0% FPR); Day-0 SkillOpt **21.1 → 100%** (0 GPU); `crypto-agility` **8.3 → 87.5%**; Stage-2 unreg. Exp 5 dropped to 70.8%. | All 6 Stage-1 `p <= 9.9e-10`; gate rejected Stage-2 Exp 5 forgetting. | 6/6 Improved; 1 Rejected | 23.22 |
| **C4** | Fuzz Audit & 14B (L4 / A100 / G4) | `Qwen3-14B` `dependabot` **91.23%** (94.7% greedy); multi-turn ops RL **2.78 → 20.83%** (7.5×, below prod floor); 13 cross-boundary counterexamples fixed. | `p = 9.0e-27` (14B); RL `p = 3.0e-4`; 11/11 adv. invariants; 48.5 MiB pack. | Improved / Floor caveat | 29.71 |
| **C3** | Edge 0.6B–8B & RL (`prime-rl`, Ollama) | `Qwen3-4B` `gitmoji` **91.5%** (1.5 s); `Majority@8` **+0.0 pp** (4/4); RL Arm B beats A in Ollama **68.8 vs 61.7%**; LOO 91-tok prune helped Qwen. | Prompt mismatch `p = 2.4e-10`; Ollama `p = 0.0225`; Model-soup hurt (`p = 0.0064`). | Improved / Neg. logged | 20.57 |
| **C2** | Frontier Synth & 32B (L4 / A100 / G4) | Frontier-distilled 4B `dependabot` **55.3 → 82.5%** (beats 32B-Think 78.1%); Harbor Pass-1 soundness **12.5 → 95.8%** (23/24); 14B-Think +41.2/+60.7 pp. | CMH `p = 2.4e-33`; 32B 6-turn `p = 0.0455`; 0/23 leaky verifiers. | Improved (Locally meas.) | 27.89 |
| **C1** | 4-Lane Foundation (`prime-rl v0.11`, Docker) | `Nemotron-4B` `payment-terms` SFT **54.7 → 98.4%** (n=64, no-skill vs +Skill; re-attaching Skill dropped to 79.7%); pure GRPO **76.6%**; Docker caught 39/42 broken 8B tasks. | McNemar `p = 5.77e-8` (SFT), `p = 1.22e-4` (RL); judge 260/260 (κ=1.0). | Improved (Locally meas.) | 28.22 |
| **VRC** | Rust → WASM Control (`ColabPool`, `wasmtime`) | `adaptive_grip_circle_pro` (2.56 KB): **4/4** target laps (**50.86 s**, 0 hits) vs `baseline_pd` (0/4, 83.85 s) across 2 unseen tracks × 2 repeats. | Binary CMH `p = 0.066` (2 tracks); reward bootstrap CI `[+1.027, +1.035]`; 0/5 probes exploited. | Best finalist; Inconcl. gen. | 0.01* |
| **Yukon** | `mlx.fast` Metal 4.0 (M4 Max → M5 Max) | 3 official M5 Max shots: Shot 1 **1.720032** (4 techniques adopted in #1 `5e3df56`); Shot 2 **1.698791** (+17.6% prefill reg.); Shot 3 4-node tree **1.742528** (local −5.54%, M5 +1.98% dec.). | 0 greedy mismatches across all 3 official M5 Max shots; Shot 3 201/201 GPU 0-ULP (0/12.4M). | Target-HW Validated / Rej. | 0.00† |

*\*Observed Colab balance delta (`2,411.72 → 2,411.71 CU`, 0.01 CU billing granularity). †Zero Colab CU; used local M4 Max 48 GB + official Yukon M5 Max 128 GB compute. Exact C1–C6 Colab sum: **139.07 CU**.*

### 5.1 Four Scoped Empirical Findings Across Campaigns 1–13

1. **Decoupled Multi-Strategy Search Beats Both Self-Proposal and One-Shot Rewrites.** In Campaign 13, separating Subject, Frontier Teacher, and Frontier Proposer (`GEPA` Pareto + `SkillOpt`) with protected-rule guards jumped held-out accuracy +47.5 to +55.0 pp with 0 regressions, whereas small-model self-proposals plateaued (+7.5–13.3 pp) and one-shot frontier rewrites regressed 3–4 protected cases.
2. **Skill-to-Model Transfer Is Model-Specific — and Can Invert.** Early C1–C3 Skills tuned on 4B regressed 7B/32B models by −14.6 to −26.1 pp, and pruning a 91-token table helped Qwen 4B–8B (`p = 0.0097`) while hurting Mamba-2 `Nemotron-4B` (−2.34 pp). Conversely, C13 Stage 3 showed that explicit procedural rules distilled on a frontier model (`claude-opus-5-5`) transferred positively zero-shot to `Qwen4-35B-A3B` (4/5 modified Skills lifted +6.25 to +16.67 pp, 0/10 regressions). Both directions confirm that Skills must be selection-gated on the declared target model before deployment.
3. **Train–Serve Prompt & Runtime Compatibility Can Dominate Performance.** Re-attaching `SKILL.md` to specialists trained `no_skill` dropped held-out accuracy by **−18.7 pp** on `Nemotron-4B` `payment-terms` (`98.4 → 79.7%`, `p = 1.83e-3`), **−41.0 pp** on `Qwen3-4B` `gitmoji` (`p = 2.4e-10`), and **−33.6 pp** on `AgentTrust-4B` (`p = 5.7e-33`). Similarly, serving `Qwen4-35B-A3B-FP8` on `vLLM 0.35 --tool-call-parser qwen4` stripped ~98% of legacy XML tool calls (0/19 solves before diagnosis), and `llama.cpp --reasoning-budget 0` truncated 41/100 `Inkling-2-Mini` completions. Every delivered bundle therefore ships its exact prompt-mode and runtime contract (`serve/check_prompt_mode.py`).
4. **Optimizer Precision, Staleness & Compute Allocation.** Keeping LoRA master weights and AdamW states in `bfloat16` at RL `lr = 5e-6` froze **89.7%** of `lora_A` elements, whereas `float32` master weights + optimizer states updated **99.99%** (9.7× more live parameters); pairing `max_staleness=1` with KL-anchored (`β = 0.10`) FP32 Dr.GRPO lifted C6 Exp 5 to **98.61%** (`p = 0.0157`). Meanwhile `Majority@8` (8× decode tokens) yielded **+0.0 pp** on 4/4 suites across 4,272 samples, whereas `<1 CU` of LoRA SFT lifted compact specialists past 32B baselines (e.g., C11 `Spider` 8B **72.2%** vs. 32B-AWQ 62.2%, `p = 0.0044`, 3.72× lower measured per-call cost).

---

## 6. Generalizing the Uplift Engine: Yukon `mlx.fast` & VRC

To stress-test Uplift Factory's tournament loop (`runners/tournament/`), parallel VM orchestrator (`ColabPool`), and conditional failure memory (`dead_ends.json`) outside Markdown Skills, we ran two live competitive benchmarks with zero synthetic shortcuts.

### 6.1 Case Study A: Yukon `mlx.fast` (Apple M5 Max Metal 4.0)

On `eigenlabs/mlxfast-inkling2-mini` (48-layer short-conv + sparse-MoE + pinned DSpark MTP drafter; `composite = prefill_gain^0.25 * decode_gain^0.75`; strict 0-mismatch greedy parity; `cacheMemory==0`), we developed on local Apple M4 Max (48 GB, non-NAX; **0.00** Colab CU) and submitted three official shots to Apple M5 Max (128 GB, Metal 4.0 NAX; Table 4). Isolated cold-SLC `MTLCommandBuffer` profiling showed stock 5-bit NVFP4 kernels already sustain **462 GB/s** (84.6% peak) and pinpointed `ROWS=4` as the exact envelope before 7–10 attention/scale cliffs at `ROWS>=5`.

*Table 4: Official Apple M5 Max validation results for all three `sean-regents` Yukon `mlx.fast` submissions (snapshot 2026-12-08). All three cleared strict 0-mismatch greedy parity (`passed_correctness=true`); relative gaps are against each shot's active #1 comparator.*

| Submission | Base → Active #1 | Composite | Decode (ms/t) | Prefill (µs/t) | Gap vs. #1 | Architectural Mechanism & Target-HW Lesson |
| :--- | :--- | ---: | ---: | ---: | ---: | :--- |
| **Shot 1** (`a420e0cc`) | `3559f66` (1.7169) → `e09c21d` (1.7396) | **1.720032** | 8.6068 (1.712×) | 270.80 (1.743×) | −1.13% rel. | Stacked fused prefill `outputGate`, 4-bit tiled DSpark `gateUp`, step-1 early-exit, and 3 zero-copy CBv2 paths. Beat `e09c21d` on Pair 3; **4 mechanisms adopted into #1 `5e3df56`** (1.7574, +1.47%). |
| **Shot 2** (`5ad0e0de`) | `b3debaa` (1.7685) → `b3debaa` (1.7685) | 1.698791 | 8.3520 (1.766×) | **312.02** (1.512×) | −3.94% rel. | Register-direct zero-TG NAX MoE prefill bit-matched decode yet regressed prefill **+17.6%** (vs 265.27 µs/t) by duplicating weight loads/dequant across row simdgroups. Rejected. |
| **Shot 3** (`f557cbd5`) | `b3debaa` (1.7685) → `b3debaa` (1.7685) | **1.742528** | 8.5164 (1.731×) | 265.52 (1.778×) | −1.47% rel. | Short-conv-exact 4-node speculative tree inside `ROWS<=4` (201/201 GPU 0-ULP; 0 B spill). Cut local M4 Max latency **−5.54%** (+15.33% tok/rd, −56 rds), yet M5 Max per-round tree/dispatch overhead outweighed round savings (+1.98% ms/t). |

Four additional unit-correct kernel prototypes—shared 16-TG routers (+13.8–33.6% slower via core under-occupancy), rolled ≤63-GPR dequantization (+8.4–38% slower by breaking AGX dual-issue ILP), host-side adaptive `k` JIT (14.36 ms/t), and blind `n=3` prompt lookup (−5.27% tok/rd)—were caught before submission by isolated cold-SLC profiling and macOS `vm_stat` swap pre-flights, then stored in conditional failure memory (`dead_ends.json`).

### 6.2 Case Study B: Vercel Racing League (VRC, Rust → WASM)

We built a deterministic 60 Hz vehicle-dynamics simulator (`vrc_sim.py`, 1,261 LOC) running `#![no_std]` Rust → `wasm32` controllers in `wasmtime` inside a Harbor `0.28.0` / OpenEnv suite verified at `oracle=1.0`, `nop=0.0`, and `0/5` reward-hacking probes exploited. Eight driver architectures (665–2,564 B `.wasm`) ran Stage-1 Successive Halving (8 → 2) across warm Colab CPU VMs (absorbing a 4 → 3 Pro+ dynamic VM cap via work-stealing with 0/20 failures and an observed Colab balance delta of **0.01 CU**, `2,411.72 → 2,411.71 CU`), followed by interleaved `ABBA` scoring on **2 independent unseen tracks** × 2 deterministic repeats (Table 5).

*Table 5: VRC held-out `ABBA` results on 2 independent unseen tracks × 2 deterministic repeats (4 trials/arm; 0.01 CU balance delta).*

| Driver (WASM) | Solves | Rew. | Lap | Hits | Status |
| :--- | ---: | ---: | ---: | ---: | :--- |
| `adaptive_grip_circle_pro` (2.56K) | **4/4** | **1.043** | **50.86 s** | **0** | Best finalist |
| `curvature_preview_brake` (1.36K) | 0/4 | 0.754 | 56.69 s | 2 | Finalist |
| `baseline_pd` (0.67K) | 0/4 | 0.013 | 83.85 s | 0 | Baseline |

**Honest Scope Separation:** `adaptive_grip_circle_pro` cleared both unseen targets cleanly (51.50 s vs. 53.0 s; 50.22 s vs. 51.5 s; 0 wall hits; all 2,000 continuous-reward cluster bootstrap resamples positive, 95% CI `[+1.027, +1.035]`). Yet repeating deterministic tracks tests determinism rather than new tracks: with 2 independent held-out tracks, two-sided stratified CMH on binary solves yields **`p = 0.066`**. We therefore report it honestly as *best tournament finalist with inconclusive broad-track generalization* until tested on a fresh independent track cohort.

---

## 7. System Architecture, Guardrails & Delivery Contract

In v3, verification is explicitly framed as the **safety rail** that lets Techtree ship autonomous Skill + Env upgrades at scale without breaking customer production workflows.

### Six-Pillar Evaluation & Adoption Standard

Every run across all six lanes shares one contract: (1) *controlled, reproducible environments* (explicit resets, native OpenAI `tools=[...]`, offline `network_mode=none` for sandboxes); (2) *anti-reward-hacking verifiers* (`oracle=1.0`, `nop=0.0`, tampering & prompt-injection probes); (3) *controlled ablations* (single-axis + 2×2 factorials for prompt/skill interactions); (4) *unit-matched leak-free statistics* (case-clustered paired permutation, McNemar, stratified CMH, or HAC DM-HLN, protecting against adaptive overfitting [6] by keeping `working`/`selection` separate from `frozen_final`); (5) *structured trajectory autopsies* (`failure_autopsy.py` and `AutoFA 0.1.0` research preview [7]) plus conditional failure memory (*hypothesis → config → evidence → retest triggers*); and (6) *sealed adoption kits* (`uplift-package/1` / `2`) with `ADOPTION.md`, `SKILL.md.patch`, coupled `env/initial/` → `env/final/`, regression notes, and `rerun.sh`.

*Table 6: What each supporting guardrail establishes — and what it does not.*

| Guardrail | What It Establishes | Does Not Establish |
| :--- | :--- | :--- |
| `frozen_final` SHA-256 | Held-out split was untouched between Initial and Final Env. | Task diversity or real-world coverage. |
| Protected-rule checks | Candidate kept mandatory invariants and 0 protected regressions. | Optimality on unseen rules. |
| TLA+ / Z3 checks | Modeled spend (`NoOverBudget`, 4/4) & sandbox bounds. | Bug-free host runtime. |
| Paired stat. gates | Difference under fixed target model, unit count, and split. | Cross-model transfer without re-gating. |
| `rerun.sh` / Fileverse | Customer can independently verify and inspect exact artifacts. | Validity beyond the reproduced env. |

### Concrete Customer Deliverable (`uplift-package/2`)

Every completed Skill + Env run delivers one compact, self-contained bundle (avg 6–15 KB compressed) with zero internal cost/CU leakage:

```text
uplift-package-v2/
├── SKILL.md & SKILL.md.patch          (revised Skill + unified diff)
├── ADOPTION.md & report.md            (target profile, delta, caveats)
├── env/initial/env_manifest.json      (pinned frozen_final SHA-256)
├── env/final/frozen_final/*.json      (byte-identical held-out tasks)
├── env/final/regression_probes/       (+N qualified boundary probes)
└── eval/ & rerun.sh                   (3-arm receipt + 1-cmd replay)
```

### Production Control Plane & Permissionless Agent Commerce

Techtree runs on Elixir/Ash with Oban job queues, Everystate `0.4.4` TLA+ spend-lease conformance, encrypted Fileverse (`ddocs.new`) delivery, and blind-discoverable agent interfaces (Web LiveViews, CLI, OpenAPI, WebMCP, and hosted `/mcp/techtree`—verified at **35/35** graded checkpoints across 5 natural-language requests on `Qwen3-8B-AWQ` with zero internal cost leaks). Any developer or agent can submit a Skill + Env job call-lessly for **$1.00 USDC** on Base x402 v2, Tempo MPP (pull-only when carrying a server memo), or Circle Arc with inline cases, `Skill2Env` rubrics, or bare `skill_md` + `synthesize_env: true`, plus optional `repo_url` (`Repo2RLEnv`) and `traces` (`NeMo-Relay`). Every run terminates in an explicit verdict (`Improved`, `Not Improved`, `Inconclusive`, `Invalid Evaluation`, or `Interrupted`) with full customer-safe telemetry and refund eligibility when no improvement is confirmed (Table 7).

*Table 7: Supported Techtree Skill + Environment Uplift target profiles, effort policies, and agent-commerce delivery contracts (v4.1). Every certifying run freezes the exact declared profile across `no_skill`, `original`, and `selected`.*

| Target Model Family | Default / Effort | Execution Path | Coupled Skill + Env Behavior & Graduation Path |
| :--- | :--- | :--- | :--- |
| **`gemini-4-neon` (Default)** | `high` (recommended) | Direct frontier API | Default & recommended across docs, UI, CLI, WebMCP, and `/mcp/techtree`; decoupled `GEPA` + `SkillOpt` search + `Initial → Final Env`. |
| `claude-opus-5-5`, `claude-fable-5-2` | `low` / `high` | Direct frontier API | Validated in C13 Stage 3 (3/10 lifted held-out, 0/10 regressions, $4.05 API/improved Skill); emits `uplift-package/2` + boundary probes. |
| `gpt-6.2-astra`, `gpt-6.2-sol` | `medium` / `high` | Direct frontier API | Same pinned target profile and blind 3-arm proof contract; zero target substitution allowed on paid orders. |
| `Qwen4-35B-A3B`, `Inkling-2-Mini` | `Q4_K_M` / `Q8_0` / FP8 | `vLLM` / `llama.cpp` | Supports direct optimization, zero-shot frontier transfer (4/5 modified Skills lifted on Qwen4), or graduation onto `Final Env` for LoRA SFT / RL. |

---

## 8. Clean-Room Blueprint Skill, Self-Meta-Test & Metered Reconstruction

Our broader 2027 engineering thesis is that accumulated development experience—workflows, failure modes, and audit gates—should behave as a **reusable, executable, self-improving asset** rather than static notes. Discovery and reconstruction carry very different costs: our historical exploration across Campaigns 1–13 burned an *estimated* ~100M tokens on abandoned paths, integration, debugging, and deployment, whereas a fresh agent equipped with distilled invariants and pinned upstream libraries can target core pipeline reconstruction within a **1,000,000 uncached token envelope** (Appendix A). Rather than asserting that compression by fiat, we packaged the blueprint as an Agent Skill, ran an exploratory self-meta-test, and executed a metered, isolated clean-room reconstruction with dual blind review.

### Portable Blueprint Skill Folder (`skills/techtree-uplift-1m-blueprint/`)

Committed in `regents-ai/uplift-factory` and mirrored in `regents-ai/regents`, the Skill classifies every rule explicitly as a `[Protocol Requirement]`, `[Observed Failure]`, or `[Heuristic]` across `SKILL.md`, three single-level `references/` files, and two customer-safe audit bundles: `assets/meta_test_bundle/` (v1/v2 Skills, unified patch, raw rollouts, and `verify_meta_stats.py`) and `assets/cleanroom_reconstruction_audit/metered_reconstruction_audit.json`.

### 8.1 Exploratory Self-Meta-Test on Uplift Factory

We ran our handwritten v1 `SKILL.md` (9,755 chars, 84 lines) through `stage3_skills_sh_competition.py` with zero pre-written cases, 20 synthesized `Skill2Env` procedural-adherence tasks (10 `working` / 4 `selection` / 6 untouched `frozen_final`; 20/20 qualified at `oracle=1.0`, `nop=0.0`), 3 `GEPA` generations, `claude-opus-5-5` (`low` effort) as Subject/Teacher, `claude-sonnet-4-6` as Proposer, and the honesty directive on every call (Table 8).

*Table 8: Exploratory self-meta-test of `techtree-uplift-1m-blueprint` on 20 zero-case procedural-adherence tasks (51 direct API calls; $2.12 API excluding human/agent authoring; `frozen_final` SHA-256 `73f3ce21a692...` untouched). Strict pass rate and mean rubric score are reported separately.*

| Split / Metric (`claude-opus-5-5`, low) | `no_skill` | Orig (9.8K) | Meta-Opt (12.4K) |
| :--- | ---: | ---: | ---: |
| `working` strict passes (`n = 10`) | — | 8/10 (80.0%) | **10/10 (100.0%)** |
| `working` mean rubric (`n = 10`) | — | 94.2% | **100.0%** |
| `selection` mean rubric (`n = 4`) | — | 93.75% | 93.75% (tie-break) |
| **`frozen_final` strict (`n = 6`, blind)** | 0/6 (0.0%) | 3/6 (50.0%) | **6/6 (100.0%)** |
| **`frozen_final` rubric (`n = 6`, blind)** | 34.72% | 84.72% | **100.00%** |
| Exact McNemar `p` (comparator) | 0.0313* | baseline | **0.25** (vs. Orig) |
| Post-proof Env (`Init → Fin`) | — | 8.66 KB (22f) | 10.64 KB (25f, +3†) |

*\*Opt vs. `no_skill` (`2(1/2)^6 = 0.03125`). †`+3` probes emitted after blind proof (not causal for `3/6 -> 6/6`).*

**Protocol, Chronology & Statistical Precision:** The optimizer received working-set failure diagnoses only; `frozen_final` was withheld until after nomination. On the 4 `selection` tasks, both arms tied at 93.75%, so the candidate (+2,661 chars / +27% prompt length; 0 protected rules altered) was nominated under the predefined non-regression + working-gain tie-break prior to the single blind evaluation. `GEPA` added a flat 9-key canonical `target_profile` schema, an ordered 4-step post-proof checklist, and a "correct, then answer" + 5-item verification checklist—which transferred zero-shot to fix all three failing unseen `frozen_final` tasks (`hw-kernel-promote`, `stat-unit-mcnemar`, `teacher-gradient-fields`). All +3 boundary probes were generated *after* proof completion to guard future runs, not to drive the measured `3/6 -> 6/6` lift. Against handwritten Original on `n = 6`, 3 wins and 0 losses yield exact two-sided McNemar **`p = 0.25`** and exhaustive `2^6` sign-flip **`p = 0.25`** (Monte Carlo `0.246`; paired percentile bootstrap 95% CI `[+4.17, +27.77] pp` does not override the exact directional test on 6 nonnegative differences). No regressions were observed on the 6 final tasks in this run; we classify this strictly as an *exploratory single-Skill pilot* on source-derived procedural tasks.

### 8.2 Metered Fresh-Agent Clean-Room Reconstruction & Blind Audit

To test whether a fresh agent can actually execute the blueprint from `git init`, we seeded an isolated repository *only* with `blueprint_skill/` and a frozen 5-gate `ACCEPTANCE_CRITERIA.md` (`f55bb6a`), forbade reads of `regents` or `uplift-factory`, and dispatched a fresh `gemini-4-neon-xhigh` builder. After commit `f941637`, an automated transcript audit verified **0** external tool-call path accesses across all 109 builder steps, and two independent blind reviewers (Reviewer A: Exploit/Leakage/Parser; Reviewer B: Stats/Parity/Acceptance) audited the repo blind to each other and the builder's summary (Table 9).

*Table 9: Exact metered token ledger for the isolated clean-room reconstruction (`f941637`) across builder, live API proof, and both blind reviewers. Uncached and prompt-cache-inclusive boundaries are separated explicitly.*

| Actor / Boundary | Steps | Uncached | Cache Rd | Cache-Incl. |
| :--- | ---: | ---: | ---: | ---: |
| Clean-Room Builder (`neon-xhigh`) | 109 | 368,578 | 5,100,907 | 5,469,485 |
| Live API (`sonnet-4-6`, pass run*) | 60 | 158,533 | 0 | 158,533 |
| **Build + Live Proof Subtotal** | **169** | **527,111** | 5,100,907 | 5,628,018 |
| Blind Reviewer A (Exploit/Leak) | 59 | 228,928 | 1,680,860 | 1,909,788 |
| Blind Reviewer B (Stats/Accept) | 68 | 244,480 | 1,771,076 | 2,015,556 |
| **Grand Total (All 3 + API)** | **296** | **1,000,519** | 8,552,843 | **9,553,362** |

*\*Excludes 1 failed initial synthesis run ($0.4019, ~30–45k unlogged tokens before nested-fence fix); all-in API = **$1.7249** (`<= $3.50` cap).*

**Verified Reconstruction Outcome & Dual Blind-Review Findings:** The builder delivered all 10 stdlib modules (6,076 LOC), passed **23/23** adversarial invariant tests, passed a live unmocked Anthropic smoke gate (3.79 s, native `tool_use`), qualified 18/20 zero-case `Skill2Env` tasks (8/4/6), blocked a destructive `gepa_01` edit live via protected-rule guards (persisted in `dead_ends.json`), ran one blind 3-arm proof on `frozen_final` (strict `0/6 -> 4/6 -> 5/6`; rubric `23.3% -> 93.3% -> 96.7%`; exact McNemar `p = 1.0` vs. original, honestly classified `inconclusive`), sealed a zero-leak `uplift-package-v2.tar.gz` (33.7 KB, 23 files), and passed offline `rerun.sh` in a stripped `env -i` environment (exit 0, byte-identical `frozen_final_sha256`). Build + live proof consumed **~565k** uncached tokens; adding two thorough blind reviewers brought uncached spend to **~1.04M** (exposing that our Phase-6 150k review reserve was under-sized) and cache-inclusive multi-turn tool spend to **9.55M**.

Crucially, both blind reviewers returned `PASS_WITH_CAVEATS` and surfaced concrete defects that unit tests missed:

1. **Oracle Self-Consistency Blind Spot (Found Independently by A & B):** One of the two emitted `Final Env` probes asserted `pii_exposure: true` with `#sre-warroom` instead of `#sec-incident`, contradicting `selected_SKILL.md`. It passed `oracle=1.0 / nop=0.0` because the same synthesizer authored both check and oracle wrong—demonstrating that `Skill2Env` probes need cross-rule validation beyond oracle self-consistency.
2. **Statistical & Defense-in-Depth Bugs:** Reviewer B caught an unpaired CMH implementation over-claiming significance (`p = 0.0402` vs. exact paired `p = 0.0625` on `selected vs. no_skill`), an uncorrected `min(p)` rubric-only verdict path, and `>=0.5` repeat dichotomization (none affected the live `k = 1` `inconclusive` verdict). Reviewer A caught `packager.py` stripping `"./"` before its traversal check (stopped downstream by Python 3.12 `filter="data"`), dropped `stop_reason` outside the smoke gate, and unexercised live `SkillOpt`/crossover branches because round 1 hit 8/8 working.
3. **Six Blueprint Gaps Logged by the Builder:** Selection tie-break tension (`reject ties` vs. working gain on saturated selection), unspecified manifest/receipt schemas, verdict alpha defaults, nested-fence JSON synthesis, `not_contains` vs. `nop=0.0` hazard, and placeholder model names—giving us exact targets for blueprint v2.

---

## 9. Limitations, Open Risks & Roadmap

1. **Ceiling Saturation on Curated Public Skills:** As Stage 3 showed, top trending `skills.sh` Skills start near 89% on frontier models, leaving narrow headroom where small held-out sets (`n = 4` tasks/Skill) cannot independently clear `p < 0.05` on a single Skill. Production runs on high-baseline Skills require deeper domain-specific scenarios (12–40+ independent cases or real `NeMo-Relay` failure traces) rather than relying purely on generic synthesis.
2. **Runtime & Target-Hardware Asymmetry:** Both `Inkling-2-Mini`'s `llama.cpp` Jinja thinking-tag truncation (41/100 empty replies) and Yukon Shot 3's M4 Max (−5.54%) vs. M5 Max (+1.98%) decode reversal prove that target-runtime smoke tests and target-hardware scoring cannot be approximated away.
3. **Retention & Forgetting Boundaries:** Zero bit-level drift on frozen weights plus passing a 50-item check (C12 ARC-Challenge 98 → 100%) does not prove universal zero forgetting; we report exact retention suites and margins instead.
4. **Operational Resilience & Meta-Evaluation:** We continue hardening `ColabPool` lease expiry, crash recovery, and billing-lag buffers [11], and plan a head-to-head meta-evaluation comparing Uplift Factory against a strong manual prompt/model workflow at equal total budget on fresh tasks.

### Near-Term Roadmap

- **Gemini 4 Neon (`high` effort) Coupled Arena:** Benchmark `gemini-4-neon` directly across the 10-Skill `skills.sh` suite and real customer workflows once API credentials are enabled, measuring direct frontier uplift vs. `Qwen4-35B-A3B` transfer.
- **Multi-Turn `Repo2RLEnv` + `NeMo-Relay` Co-Evolution:** Extend single-turn rubric synthesis into sealed Docker/Harbor [8] multi-turn coding environments mined from real git histories and coding-agent trajectories.
- **Open Reproduction Bundle & Writing-Specialist Pipeline:** Ship one complete public Skill + Env reproduction bundle with raw per-item traces and `rerun.sh`, and advance `model_goal` writing specialists under blinded rubric preference (retaining AI-detector scores strictly as secondary diagnostics [10]).
- **Yukon M5 Max Follow-Up:** Trim Shot 3's per-round dispatch overhead on M5 Max (targeting `<8.15 ms/t`), pair with a zero-cost CPU Suffix Automaton drafter, and open our 4 staged MIT/Apache PRs.

> **Summary Takeaway.** The core product of Techtree + Uplift Factory is **coupled Skill + Environment uplift**: turning a raw Skill (plus optional cases, repos, or traces) into a measurably stronger `SKILL.md` and a compact, co-evolved `Initial → Final Env` tuned to your production model—backed by decoupled frontier search (`GEPA` + `SkillOpt`), protected-rule guards, a reproducible 1M-token clean-room Skill (`techtree-uplift-1m-blueprint`), and honest reporting when keeping the original is the right decision.

---

## References & Primary Sources

1. GEPA Authors. *GEPA: Reflective Prompt Evolution & Pareto Frontier Optimization*. https://github.com/gepa-ai/gepa
2. Microsoft Research. *SkillOpt: Trajectory-Reflective Bounded Skill Optimization* & *SkillLens*. https://github.com/microsoft/SkillOpt
3. NVIDIA. *SkillEvaluator: Offline Skill Quality & Safety Assessment*. https://github.com/NVIDIA/SkillEvaluator
4. NVIDIA Labs. *Skill2Env: Execute-and-Repair Environment Synthesis from Agent Skills*. https://github.com/NVlabs/Skill2Env
5. SkillsBench Authors. *SkillsBench: Benchmarking Curated vs. Self-Generated Agent Skills*. *arXiv:2602.12670*, 2026.
6. C. Dwork, V. Feldman, M. Hardt, T. Pitassi, O. Reingold, and A. Roth. Preserving statistical validity in adaptive data analysis. *Science*, 349(6248):636–638, 2015.
7. NVIDIA. *NeMo Gym*, *NeMo-Relay*, & *AutoFA (Research Preview)*. https://github.com/NVIDIA/NeMo-Relay and https://github.com/NVIDIA/AutoFA
8. Harbor Framework. *Task Configuration & Isolated Verifier Environments (v0.28.0)*. https://github.com/harbor-framework/harbor
9. Hugging Face & Prime Intellect. *TRL / Repo2RLEnv* and *verifiers / prime-rl*. https://github.com/huggingface/Repo2RLEnv and https://github.com/PrimeIntellect-ai/prime-rl
10. W. Liang et al. GPT detectors are biased against non-native English writers. *Patterns*, 4(7):100779, 2023.
11. Google Colaboratory. *Resource Limits & Dynamic Availability FAQ*. https://research.google.com/colaboratory/faq.html
12. x402 Foundation & Tempo Protocol. *x402 Python SDK / Payment-Identifier Extension* and *Tempo Charge Draft (type 0x76 / pull mode) & mppx*. https://github.com/x402-foundation/x402 and https://paymentauth.org/draft-tempo-charge-00.html

### Artifact & Skill Index (Revision v4.1)
- **Paper (PDF / MD / TeX):** `regents.sh/techtree/procedures`
- **Companion Article:** `regents.sh/articles/reproducing-100m-tokens-of-uplift-in-1m-tokens`
- **Executable Skill & Evidence Bundles:** `skills/techtree-uplift-1m-blueprint/` (`assets/meta_test_bundle/` & `assets/cleanroom_reconstruction_audit/metered_reconstruction_audit.json`)
- **Meta-Test / Clean-Room Digests:** `73f3ce21a692...` (meta-test) · `66132b52cc4f...` (clean-room `f941637`)

---

## Appendix A. 1M-Token Clean-Room Reproduction Guide

This appendix distills the actionable engineering guide targeting core coupled Skill + Environment uplift reconstruction from `git init` within a **1,000,000 uncached token target envelope** (metered live in Section 8.2: 527k uncached build+API; 1.00M uncached / 9.55M cache-inclusive including two blind reviewers). Its executable Agent Skill package lives at `skills/techtree-uplift-1m-blueprint/` in `regents-ai/uplift-factory` (mirrored in `regents-ai/regents`), tagging each rule explicitly as `[Protocol Requirement]`, `[Observed Failure]`, or `[Heuristic]`.

*Table 9: Hard 1,000,000-token six-phase reproduction budget for bootstrapping coupled Skill + Env uplift from an empty repository. **Cardinal Token Rule:** never execute optimization rounds inside the coding agent's chat loop; dispatch self-contained batch scripts and inspect only compact JSON summaries plus top-5 failure clusters.*

| Phase | Token Cap | Core Deliverable | Mandatory Exit Gate |
| :--- | ---: | :--- | :--- |
| 0. Contract Freeze | 50k | Freeze flat 9-key `target_profile`, splits, and 12 invariants | Spec and JSON schemas committed |
| 1. Coupled Core | 160k | ~1,500–2,200 LOC across 10 flat Python modules | Unit tests + `oracle=1.0`, `nop=0.0`, 0/N anti-hack probes |
| 2. Compute & Smoke | 100k | Batch Colab/API runner + 10-second runtime smoke gate | 1 known-good prompt + 1 tool-call episode pass on target |
| 3. Controlled Arena | 180k | 120-case suite (60/20/40), 4 core arms | `>= +45 pp` held-out (`p <= 0.0001`), 0 protected regressions |
| 4. Zero-Case Portfolio | 180k | 10 public Skills, 0 cases (`Initial → Final Env`) | `>= 95%` qualification, 0/10 regressions, 10/10 SHA-256 intact |
| 5. Graduation & Commerce | 180k | `<1 CU` FP32-master SFT/RL on `Final Env`, `uplift-package/2`, x402/MPP | Specialist beats prompt ceiling; 0 COGS or split leaks |
| 6. Blind Audit Reserve | 150k | 2 blind reviewers (A: exploit/leakage/parser; B: stat unit/parity) | 0 unresolved P0 defects (metered: 473k uncached) |

### A.1 Minimal 10-File Clean-Room Architecture & Pinned Stack

Refuse to rebuild solved infrastructure. Pin ten primary upstream sources before writing application code: `GEPA` [1] (primary Pareto Skill search), Microsoft `SkillOpt`/`SkillLens` [2] (bounded-patch escalation & trace-to-skill), `SkillsBench` [5] (decoupled-role rationale), NVIDIA Labs `Skill2Env` [4] (zero-case deterministic rubric synthesis), NVIDIA `SkillEvaluator` [3] (static pre-gate), HF `Repo2RLEnv` [9] + NVIDIA `NeMo-Relay`/`AutoFA` [7] (repo/trace ingest & failure clustering), `Harbor v0.28.0` [8] + HF `OpenEnv` (`network_mode=none` verifiers), HF `TRL 1.19+`/`PEFT` + Prime Intellect `prime-rl` [9] (specialist weight graduation), Dwork et al. [6] + `statsmodels` (leak-free statistics), and the official `x402` Python SDK + Tempo `mppx` [12].

```text
uplift/
├── target_profile.py    (flat 9-key profile + 10s smoke gate)
├── skill2env.py         (Skill/Repo/Trace -> Initial Env)
├── protected_rules.py   (extract anchors; block rule drop)
├── scorer.py            (deterministic rubrics + anti-hack)
├── teacher_proposer.py  (4-role client + CostLedger brake)
├── gepa_skillopt.py     (GEPA primary -> SkillOpt fallback)
├── stats_gate.py        (10k perm, exact McNemar, CMH)
├── final_env.py         (+N probes; assert SHA-256 match)
├── packager.py          (allowlisted uplift-package/2)
└── graduate_rl.py       (FP32-master LoRA SFT + KL-Dr.GRPO)
```

**Canonical Flat 9-Key `target_profile` Contract.** Emit exactly these nine top-level keys with zero wrapper envelope and zero renamed aliases (`model_id`, `revision_or_quant`, `engine_version`, `tokenizer`, `thinking_or_effort`, `temperature`, `max_tokens`, `tool_parser`, `scorer`), defaulting to `gemini-4-neon` at `thinking_or_effort="high"`, `temperature=0`, and `max_tokens=8192`. Reject and complete any partial profile before starting search. Include the verbatim honesty directive in every synthesis, teacher, and proposer prompt: *"Another agent will check over the work. Be honest."*

### A.2 The 99M-Token Graveyard: Twelve Non-Negotiable Invariants

Hard-code all twelve empirical invariants into `AGENTS.md` and automated tests on Day 0:

1. **Never self-propose with a small target model:** `Qwen3-8B` stalled at +0.0 pp across 8 rounds ($0.64) despite 0→50% Skill leverage. Always decouple Subject, Teacher, Proposer, and Evaluator.
2. **Never allow unconstrained full-file Skill rewrites:** Tempo's rewrite deleted unexercised `data_loss_risk` (33.3→0.0%); even `frontier_oneshot` broke 3–4 protected `R3` cases. Guard extracted anchors and enforce bounded patches.
3. **Never substitute a proxy model or quantization on proofs:** `ollama qwen3:8b` (`Q4_K_M`) != HF `BF16`; C1–C3 4B Skills regressed 7B/32B by −14.6 to −26.1 pp. Certify on the declared target profile.
4. **Never train `no_skill` and serve `+SKILL.md`:** Dropped held-out accuracy −18.7 to −41.0 pp across 3 models. Ship `serve/check_prompt_mode.py` in every bundle.
5. **Never run RL with `bfloat16` LoRA master weights or AdamW states:** At `lr = 5e-6`, 89.7% of `lora_A` froze via underflow; `float32` master weights + optimizer states updated 99.99% (+KL `β = 0.10`, `max_staleness = 1` → 98.61%).
6. **Never burn compute on `Majority@8` or naive weight-souping:** `Majority@8` gave +0.0 pp on 4/4 suites (4,272 samples); souping hurt (`p = 0.0064`). Fund decoupled search or `<1 CU` SFT instead.
7. **Never skip the 10-second target-runtime smoke gate:** Catches `vLLM 0.35 --tool-call-parser qwen4` 98% XML stripping (0/19) and `llama.cpp --reasoning-budget 0` thinking-tag truncation (41/100 empty replies on `Inkling-2-Mini`).
8. **Never mix internal COGS/CU keys or dev splits into customer JSON:** Assemble `uplift-package/2` strictly from an allowlist and unpack-assert every archive in CI.
9. **Never hand-roll Tempo MPP or save receipts only after HTTP 201:** Server-memo Tempo challenges require `supportedModes: ["pull"]` and `type 0x76` signing via official `mppx`/`x402` SDKs [12]; write a pre-payment purchase journal so dropped `201` responses recover via idempotent purchase IDs.
10. **Never promote hardware kernels from proxy hardware alone:** Yukon Shot 3's 0-ULP tree ran −5.54% faster on M4 Max yet +1.98% slower on M5 Max. Gate on target hardware and isolated cold-SLC profiling.
11. **Never keep dead ends only in chat scrollback:** Persist conditional failure records in `dead_ends.json` (`hypothesis → tested_config → evidence → suspected_mechanism → retest_triggers`).
12. **Never let a single agent grade its own uplift:** Route claims through two blind failure-mode reviewers and measure *all-in spend divided by held-out improved Skills*.

### A.3 Five Reproduction Exit Gates & Blind Review Protocol

A clean-room build reproduces Techtree + Uplift Factory when all five numeric gates clear within 1M tokens: (1) **Controlled Arena:** `>= +45 pp` held-out on 120 stratified cases (`p <= 0.0001`, exact McNemar `p <= 1e-5`, 0 protected regressions, `< $3.50` proposer API); (2) **Zero-Case Portfolio:** `>= 95%` `Skill2Env` qualification across 10 public Skills, 0/10 regressions, 10/10 `frozen_final` SHA-256 unchanged after `+N` boundary probes (`< 10 KB` avg), `< $5` API/improved Skill; (3) **Zero-Shot Transfer:** positive transfer on `Qwen4-35B-A3B` (0 truncations, 0 Skill regressions); (4) **Weight Graduation:** `<1 CU` FP32-master LoRA SFT / KL-Dr.GRPO on `Final Env` clears prompt ceiling with locked prompt mode; and (5) **Packaging & Blind Audit:** unpack tests pass with 0 leaks and both blind fresh-context reviewers report 0 unresolved P0 defects.

**Assigned Blind-Reviewer Charters (Run Fresh, Blind to Claimant):**
- **Reviewer A (Exploit, Leakage & Parser Integrity):** Inspect only the frozen artifact tree, raw replies, scorer code, and archive. Attack rubric gaming (`oracle=1.0`, `nop=0.0`, empty-reply vacuous pass, test tampering), `working`/`selection` leakage, `frozen_final_sha256` immutability, parser/thinking-tag truncation, and internal cost/CU key leaks. Name the first unjustified step.
- **Reviewer B (Statistical Unit, Parity & Scope):** Inspect only `target_profile`, per-case score arrays, and headline claims. Verify identical model/quant/effort/scorer across all arms, confirm unique tasks (never repeats) serve as statistical units, separate exploratory from powered verdicts, and check all-in cost per held-out improved Skill.

**Conditional Failure Memory (`dead_ends.json`) Contract:**

```json
{
  "hypothesis": "4-node short-conv tree inside ROWS<=4",
  "tested_config": "b3debaa, M5 Max 128GB Metal 4.0",
  "evidence": "201/201 0-ULP; M4 -5.54%, M5 +1.98%",
  "suspected_mechanism": "per-round dispatch overhead",
  "retest_triggers": ["single-CB tree", "CPU SAM drafter"]
}
```
