# Techtree + Uplift Factory: Measuring and Shipping AI Improvements

**Experimental Procedures, Fail-Closed Adoption Gates, and Empirical Results Across Eleven Campaigns, Vercel Racing League, and Yukon `mlx.fast`**

*Regents / Techtree Engineering · Repositories: `regents-ai/regents`, `regents-ai/uplift-factory` · Revision v2 — December 2026*

---

## Abstract

**Techtree** is a marketplace and delivery layer for requesting AI improvements and receiving the resulting artifacts alongside their evaluation records. **Uplift Factory** is the execution engine: it establishes baselines, tests candidate changes, diagnoses failures, and applies explicit acceptance criteria before recommending adoption. This paper documents our decision workflow across six lanes — *Skills*, *Evals*, *Environments*, *Models*, *Forecasting*, and *Model-Climb / Inference Optimization* — and reconciles empirical results from eleven numbered campaigns (Campaigns 1–6 and 8–12; >18,000 scored trials), a live Rust-to-WASM **Vercel Racing League (VRC)** tournament, and three official Apple M5 Max submissions on **Yukon `mlx.fast`**. Rather than reporting only headline gains (such as **+43.7 pp** LoRA SFT and **+21.9 pp** pure GRPO RL on `payment-terms`, **+17.1** to **+40.5 pp** on public Skill revisions, and **−28.6%** to **−50.3%** CRPS on causal forecasting), we give equal reporting weight to rejected candidates, `Mixed` outcomes, and target-hardware regressions. Across these runs, four recurring operational failure modes — measurement variance, broken verifiers, train–serve prompt or parser mismatch, and dev-vs.-target hardware asymmetry — consistently outweighed raw model choice. All results are specific to the documented tasks, models, and serving setups; broader generalization requires larger independent evaluations.

---

## 1. Problem, Products & Decision Procedure

Shipping an AI change reliably requires evaluating the *entire deployed system*, not weights or prompts in isolation. Across our empirical runs we repeatedly encountered four concrete failure modes:

1. **Single-Pass Measurement Noise:** In Campaign 1, identical `payment-terms` prompts on `Nemotron-3-Nano-4B` swung **14.1 pp** between repeat 1 and repeat 3 (`31/64` flaky items), while `Qwen2.5-7B` swung **11.0 pp** (`26/64` flaky).
2. **Evaluator & Verifier Failure:** Static schema checks passed 42/43 model-generated Harbor tasks, yet sealed offline Docker caught **39/42** broken at runtime — including two reward-hacking verifiers (`nop=1.0`) awarding full credit for doing nothing.
3. **Train–Serve Configuration Drift:** Re-attaching `SKILL.md` to specialists trained without it dropped held-out accuracy by **18.7–41.0 pp**. Separately, a serving tool-call parser mismatch (`vLLM 0.35 --tool-call-parser qwen4` with legacy XML prompts) stripped ~98% of calls and caused `0/19` environment solves before diagnosis.
4. **Hardware & Runtime Mirage:** Metal GPU kernels that passed 0-ULP unit tests regressed **+8.4–38%** in isolated cold-SLC profiling, and a speculative tree cutting local M4 Max decode latency by **−5.54%** regressed **+1.98%** on official M5 Max pairs.

To turn these failure modes into inspectable engineering gates, we separate two responsibilities: **Techtree** (`regents-ai/regents`) handles intake, agent discovery (`/mcp/techtree`), settlement, and delivery of sealed adoption packages with evaluation records; **Uplift Factory** (`regents-ai/uplift-factory`) executes controlled baselines, candidate search, failure autopsies, and fail-closed promotion checks.

### Decision & Adoption Flow (Figure 1)

```text
[1. Experiment Contract]  ->  [2. Validate Evaluator]  ->  [3. Dev / Selection]  ->  [4. Freeze Artifact]  ->  [5. Final Held-Out]
 Goal, baseline, serving       Oracle / nop / probes        Search, ablations &       Pin weights, prompt,       Logged access;
 setup, gates, budget          Tool-call smoke test         failure autopsies         parser, quant, runtime     paired stat. gate
          ^                                                                                                        /          \
          | Revise on fresh final split (dashed)                                               Weak/null/negative /            \ All gates pass
          |                                                                                                      v              v
          +-------------- [Hold: Not Improved / Inconclusive] <-------------------------------------------------+    [Adopt: Improved]
                           Deliver evidence record; log conditional failure                                           Seal uplift-package/2,
                           memory; retire split if inspected                                                          ADOPTION.md, rerun/check.sh
```

### 1.1 The Experiment Contract & Split Hygiene

The pipeline centers on an explicit **Experiment Contract** frozen before candidate search begins. Each contract specifies:

- **Target & Baseline:** User objective, task distribution, and matched baseline configuration.
- **Complete Deployment Configuration:** Model weights/checkpoint, system or skill prompt, tool schema, parser, quantization, inference runtime, and target hardware. Training checkpoints and exported/quantized bundles carry separate identities and validation records.
- **Split Boundaries:** Disjoint `working`, `selection`, and `final` sets with SHA-256 provenance plus exact, NFKC, zero-width (`\p{Cf}`), and 6-gram overlap checks.
- **Decision Rules:** Primary metric, minimum useful uplift, *absolute quality floor* (preventing adoption of large relative gains that still fail most tasks), regression tolerances, independent experimental unit, statistical test, candidate budget, and stopping rule.
- **Explicit Terminal Statuses:** Every run finishes in one of five explicit states — `Improved`, `Not Improved`, `Inconclusive`, `Invalid Evaluation`, or `Interrupted`. A `Not Improved` or `Inconclusive` outcome is a completed deliverable with full evidence, not an error.

**Protecting Against Adaptive Overfitting.** Text-overlap hashes alone cannot stop adaptive data reuse if held-out failures guide the next prompt, dataset, or hyperparameter edit [1]. Our boundary rule is therefore procedural: (i) optimization and trajectory autopsies run on `working` and `selection` splits; (ii) the final candidate and serving setup are frozen before final evaluation; (iii) every access to `final` is logged; and (iv) if detailed `final` failure diagnostics inform a subsequent revision, that split is retired from confirmatory claims and replaced by fresh independent evidence. Similarly, when tournament finalists are compared on a held-out set, selection and confirmation must be separated or adjusted for multiple comparisons.

### 1.2 What Each Verification Check Establishes

Because cryptographic signatures, formal proofs, parity checks, and held-out statistics support fundamentally different claims, Table 1 separates what each check establishes and what it does *not*.

| Check | What It Establishes | Does Not Establish |
| :--- | :--- | :--- |
| SHA-256 / Ed25519 signing | Artifact identity and binding of records to a signing key. | Evaluator validity or task quality. |
| TLA+ / Z3 checks | Specified invariants (`NoOverBudget`, sandbox containment) under modeled assumptions. | Bug-free host runtime or benchmark soundness. |
| 0-ULP / greedy parity tests | Numerical or token agreement on the tested inputs and shapes. | Target-HW speed or unseen-prompt parity. |
| Held-out stat. gates | Estimated difference under a fixed protocol, unit count, and split. | Universal transfer to new tasks or models. |
| Independent `rerun/check.sh` | Another party reproduces the recorded result on pinned dependencies. | Validity beyond the reproduced benchmark. |

---

## 2. Evaluation Standard, Architecture & Related Work

Every workflow shares a common evidence schema under our **Six-Pillar Evaluation & Adoption Standard**: (1) *controlled, reproducible environments* (explicit state transitions, clean resets, native OpenAI `tools=[...]` schemas, offline `network_mode=none` execution where applicable, and seeded stochasticity when testing robustness); (2) *anti-reward-hacking scorers* (pre-tested against `oracle`, `nop`, tampering, reward-file forgery, and prompt-injection probes, reporting exact probe counts and pass/fail rates); (3) *controlled ablations* (single-axis for attribution, small factorials when component interactions are suspected); (4) *leak-free statistical inference* matched to the independent unit (stratified Cochran–Mantel–Haenszel [CMH], McNemar, paired permutation, cluster bootstrap, or Diebold–Mariano [DM-HLN]); (5) *trajectory failure autopsies* separating `environment`, `reward`, `data`, `policy_error`, and `unknown` causes via `failure_autopsy.py` and `AutoFA 0.1.0` (treated as hypotheses to verify, as NVIDIA documents `AutoFA` as a research preview); and (6) *sealed `uplift-package/2` adoption bundles* with `ADOPTION.md`, regression disclosures, prompt-compatibility checks, and standalone `rerun/check.sh` scripts.

**Evaluator Trust Boundary.** Beyond `oracle`/`nop` probes, the candidate must not be able to alter the grading authority. In sealed Docker/Harbor runs, candidate code executes inside `network_mode=none` containers with `.git` and secrets stripped, while test harnesses and reward files are injected or owned outside candidate write paths (with Harbor's separate verifier-environment architecture [4] tracked for further isolation). For generated tasks, authoring is separated from sealed execution auditing and checked against deliberately wrong solutions. Before launching full multi-turn evals or training, a lightweight *known-good tool-call smoke gate* confirms end-to-end emission, parsing, execution, and observation return.

**Conditional Failure Memory.** Negative results are logged in `dead_ends.json` as structured conditional records: *hypothesis → tested configuration → evidence → suspected mechanism → confidence → retest triggers* (such as a new model family, changed hardware, repaired parser, or materially larger tuning budget). This preserves institutional memory without permanently excluding ideas tested under narrow conditions.

### Table 2: Shared Evidence Schema Adapted per Commercial Lane

*Models* builds domain specialists via weight adaptation; *Model-Climb / Inference* covers architecture-targeted surgical updates, quantization/packing, and target-hardware runtime/kernel optimization (including Yukon `mlx.fast`).

| Workflow / Lane | Primary Deliverable | Protocol-Specific Requirements | Core Upstream Stack |
| :--- | :--- | :--- | :--- |
| **Skills** | Revised `SKILL.md` diff + compatibility | Evaluate on exact target model; check prompt-mode compatibility; disclose per-family regressions. | `SkillEvaluator 1.3.1`, `Verifiers`, `nemo-compass` |
| **Evals** | Calibrated scorer + multi-repeat bench | Independent reference judgments, false-pass/false-fail rates, prompt-injection & adversarial probes. | `Verifiers`, `RewardLedger`, `AutoFA 0.1.0` |
| **Environments** | Offline Docker / Harbor task suite | Clean resets, `oracle=1` / `nop=0`, protected grading state, mutation/wrong-solution audits. | `Harbor 0.28.0`, `OpenEnv`, `Repo2RLEnv`, `Skill2Env` |
| **Models** | Domain specialist adapter / merged weights | Train/serve parity, retention checks on off-target suites, validation of exported/quantized bundle. | `prime-rl v0.11–0.12`, `TRL 1.19`, `PEFT`, `NeMo-DataDesigner` |
| **Forecasting** | Causal probabilistic forecaster | Strict chronological cutoffs, features available at origin $t$, strong classical baselines, HAC DM-HLN across horizons. | `Chronos-2/3`, `statsforecast`, Split-Conformal CQR |
| **Model-Climb / Inference** | Surgical weights, FP8/MTP pack, or GPU kernels | Clear target-hardware correctness (0-ULP / greedy parity), end-to-end latency/throughput, and retention/quality floors. | `ModelOpt`, `vLLM 0.35`, `MLX` / Metal 4.0 NAX |

### 2.1 Implementation, `ColabPool` & Positioning vs. Upstream

The Techtree control plane runs on Elixir/Ash with Oban worker queues (`factory_gpu`, default concurrency 4) and enforces `FactorySpendLease` spend invariants via Everystate `0.4.4` TLA+ conformance checks (4/4 modeled invariants verified; 3/3 planted over-budget violations rejected). Compute executes through three factory subsystems:

- **`ColabPool` & `warm_bootstrap.py`:** Launches parallel Colab VMs using isolated `--config` session files, one-time environment warm-up, serialized reservations in `spend_pool.json` with a configurable `max_cu` brake, automated `colab stop` teardown, and post-run `Active assignments: 0` verification (controller crash recovery and Colab billing-delay margins are tracked explicitly in Section 8).
- **Pluggable `uf` Tournament Runner (`runners/tournament/`):** Runs `Command`, `HarborOpenEnv`, `Verifiers`, and `VrcRacing` adapters with macOS `vm_stat` swap pre-flight checks, matched-condition locks, Stage-1 Successive Halving (8→2), interleaved `ABBA` evaluation (*baseline, candidate, candidate, baseline*, mitigating temporal or thermal drift), `eval_rigor.py`, `failure_autopsy.py`, `reward_probes.py`, and `dead_ends.json`.
- **Autonomous Specialist Pipeline (`runners/model_goal/`):** Multi-stage planner, data curator, SFT/DPO/RLVR trainer, gatekeeper, and packager connecting `NeMo-DataDesigner`, `TRL`, `prime-rl`, `Harbor`, and `ModelOpt`.

**Relationship to Upstream Ecosystems.** Upstream libraries already cover substantial ground: NVIDIA `NeMo Gym` documents repeated evaluation with confidence intervals and shared train/eval components [3], Hugging Face `TRL` integrates `OpenEnv` and `Harbor` [4, 5], and Prime Intellect's `verifiers` and `prime-rl` supply verifier suites and RL/SFT trainers [5]. Uplift Factory does not replace these tools; our added layer is the *cross-lane Experiment Contract, fail-closed deployment-compatibility and regression gates, conditional failure memory, budget-leased multi-VM orchestration, and the sealed `uplift-package/2` handoff format*.

**Product Interfaces & Blind Agent Discovery.** Techtree exposes all six lanes over Web LiveViews, CLI, OpenAPI, hosted `/mcp/techtree`, and multi-rail USDC settlement (Base x402, Arc x402, and Tempo MPP verified live end-to-end with encrypted Fileverse delivery). To test whether an open-weights tool-calling agent (`Qwen3-8B-AWQ`) can discover and operate the platform without tool names in the prompt, we ran 5 natural-language requests spanning 35 graded workflow checkpoints (including a `Not Improved` diagnostic where the right action is advising the user to keep their original Skill). Post-hardening, checkpoint completion rose from **2/35 (5.7%)** to **35/35 (100.0% across 5 prompts)** with zero internal compute-cost leaks.

---

## 3. Worked Example: `payment-terms` Prompt Compatibility

To make the full decision workflow concrete, we trace a single end-to-end case from Campaign 1: optimizing `nvidia/NVIDIA-Nemotron-3-Nano-4B-BF16` on `regents/payment-terms` (12-field exact x402 v2 JSON extraction).

**1. Contract & Baseline.** *Task:* 1,024-row training split disjoint from `n = 64` held-out final items (exact-match deterministic Python verifier `payment_terms.scoring`; `temp=0.0`, `enable_thinking=false`). *Baseline:* Rung 0 (Base 4B, no Skill) scored **0/64 (0.0%)**; Rung 1 (Base 4B + ~600-token `SKILL.md`) scored **35/64 (54.7%)**, establishing the deployment baseline. *Acceptance gate:* statistically significant held-out improvement over Rung 1 (two-sided exact McNemar $p < 0.05$) with zero schema regressions and verified runtime prompt contract.

**2. Candidate Interventions & Failure Discovery.** We evaluated two weight-adaptation interventions using `prime-rl v0.11.0` on Colab A100-40GB (Table 3):

- **Rung 2 (Pure GRPO RL, zero gold labels, 3.18 CU):** 20 steps × 32 live rollouts (`group_size=8`, `lr=1e-4`), trained *with* `SKILL.md`. Held-out exact match rose to **49/64 (76.6%, +21.9 pp)**, gaining 14 items with 0 regressions ($p = 1.22 \times 10^{-4}$).
- **Rung 3A (LoRA SFT, 1 epoch, 3.34 CU):** 64 steps × 16 (`r=16, α=32, lr=2e-4`), trained *without* `SKILL.md`. Evaluated cleanly without the prompt, exact match jumped to **63/64 (98.4%, +43.7 pp vs. Rung 1, $p = 5.77 \times 10^{-8}$)** while cutting completion tokens 23% and eliminating the 600-token Skill prefix — outperforming 3.5× larger `Qwen2.5-14B-Instruct (+Skill)` (**91.2%**, 175/192 across 3 repeats).
- **Rung 3B (The Deployment Failure):** Deploying those exact same Rung 3A weights inside a standard harness that kept `SKILL.md` attached dropped exact match from **98.4%** to **79.7% (51/64, −18.7 pp, $p = 1.83 \times 10^{-3}$)**. Conversely, removing `SKILL.md` from Rung 2 (trained *with* the Skill) collapsed accuracy from **76.6%** to **0.0%**.

### Table 3: Worked Example (`payment-terms`, `Nemotron-3-Nano-4B`, `n=64` held-out, `temp=0.0`, exact two-sided McNemar vs. Rung 1)

| Arm | Serve Prompt | Exact | Tok. | CU | vs. Rung 1 / Gate |
| :--- | :--- | ---: | ---: | ---: | :--- |
| Rung 0 Base | None | 0/64 (0.0%) | 7.6k | 0.00 | −54.7 pp (floor) |
| Rung 1 Base | +Skill | 35/64 (54.7%) | 15.1k | 0.00 | Baseline |
| Rung 2 GRPO | +Skill | **49/64 (76.6%)** | 15.0k | 3.18 | +21.9 pp (`p=1.2e-4`) |
| **Rung 3A SFT** | **None** | **63/64 (98.4%)** | **11.6k** | 3.34 | **+43.7 pp (`p=5.8e-8`)** |
| Rung 3B SFT | +Skill | 51/64 (79.7%) | 14.7k | 0.00 | **−18.7 pp vs 3A** (`p=1.8e-3`) |
| *Ref: 14B* | +Skill | 175/192 (91.2%) | 14.7k | — | 3.5× larger ref. |

**3. Diagnosis, Factory Control & Delivered Package.** Trajectory inspection isolated the failure to train–serve prompt mismatch: the `no_skill` LoRA adapter learned output structure conditioned on the short prompt, and re-introducing 600 tokens of legacy instructions disrupted formatting on 12/64 cases. Rather than fixing only one model, Uplift Factory codified this lesson as a permanent deployment gate: every `uplift-package/2` model archive now embeds its exact required prompt mode (`no_skill` or `with_skill`) plus `serve/check_prompt_mode.py`, which exits fail-closed (`rc=2`) if an operator attaches an incompatible system prompt (verified live in Campaign 6 Exp 6E). To separate distribution shift from conflicting instructions in future specialists, the factory now supports a 2×2 factorial check (*train w/ vs. w/o Skill × serve w/ vs. w/o Skill*).

---

## 4. Reconciled Empirical Campaign Inventory

Between November and December 2026, we ran **eleven numbered empirical campaigns** (Campaigns 1–6 and 8–12; Campaign 7 was an internal platform integration wave covering Cloak, Z3 policy verification, `AutoFA`, Hybrid PQ skills, and `NeMo-Relay` with no standalone GPU experiment report), plus the VRC control tournament and three Yukon `mlx.fast` kernel submissions. Across Campaigns 1–6, reconciled end-to-end Colab usage (including bringup, sweeps, retries, judging, and final tests) totaled **139.07 CU** (`28.22 + 27.89 + 20.57 + 29.71 + 23.22 + 9.46 CU`). Compute ledgers for Campaigns 8–12 are tracked privately under customer-safe telemetry separation; Yukon used **0.00 CU** on Colab alongside local Apple M4 Max and official Yukon M5 Max hardware.

### Table 4: Master Reconciled Empirical Inventory (Campaigns 1–6, 8–12, VRC, and Yukon `mlx.fast`)

| ID | Focus / Stack | Primary Reconciled Result (Baseline → Candidate) | Statistical / Verification Gate | Decision / Evidence | Colab CU |
| :--- | :--- | :--- | :--- | :--- | ---: |
| **C1** | 4-Lane Proof (`prime-rl v0.11`, Docker) | `Nemotron-4B` SFT `payment-terms` **54.7→98.4%** (n=64, no-skill vs +Skill); pure GRPO **76.6%**; sealed Docker caught 39/42 broken 8B tasks. | McNemar `p=5.77e-8` (SFT), `p=1.22e-4` (RL); judge 260/260 (`κ=1.0`). | `Improved` (Locally meas.) | 28.22 |
| **C2** | Frontier Synth & 32B (L4 / A100 / G4) | Frontier-distilled 4B `dependabot` **55.3→82.5%** (beats 32B-Think 78.1%); Harbor Pass-1 soundness **12.5→95.8%** (23/24); 14B-Think +41.2/+60.7 pp. | CMH `p=2.4e-33`; 32B 6-turn `p=0.0455`; 0/23 leaky verifiers. | `Improved` (Locally meas.) | 27.89 |
| **C3** | Edge 0.6B–8B & RL (`prime-rl`, Ollama) | `Qwen3-4B` `gitmoji` **91.5%** (1.5 s); `Majority@8` **+0.0 pp** (4/4); RL Arm B beats A in Ollama **68.8 vs 61.7%**; LOO 91-tok prune helped Qwen. | Prompt mismatch `p=2.4e-10`; Ollama `p=0.0225`; Model-soup hurt (`p=0.0064`). | `Improved` / Neg. logged | 20.57 |
| **C4** | Fuzz Audit & 14B (L4 / A100 / G4) | `Qwen3-14B` `dependabot` **91.23%** (94.7% greedy); multi-turn ops RL **2.78→20.83%** (7.5×, below prod floor); 13 cross-boundary counterexamples fixed. | `p=9.0e-27` (14B); RL `p=3.0e-4`; 11/11 adv. invariants; 48.5 MiB pack. | `Improved` / Floor caveat | 29.71 |
| **C5** | 6 Post-Crypto Envs (OpenSSL 3.5, T4/A100) | `CloakShield-4B v2` **99.2%**/100% (0% FPR); Day-0 SkillOpt **21.1→100%** (0 GPU); `crypto-agility` **8.3→87.5%**; Stage-2 unreg. Exp 5 dropped to 70.8%. | All 6 Stage-1 `p<=9.9e-10`; gate rejected Stage-2 Exp 5 forgetting. | 6/6 `Improved`; 1 `Rejected` | 23.22 |
| **C6** | KL-FP32 RL, Forecast (L4, M4 MLX, Chronos) | KL-FP32 Dr.GRPO Exp 5 **87.5→98.61%** (n=72); `btc_fees` CRPS **−28.6%** vs ETS (80 origins); `RiskCalibrator` Brier **0.510→0.153**; M4 4-bit MLX **86.7%** (180 ms). | Exp 5 `p=0.0157`; DM-HLN `p=6.1e-5`; Brier `p=1e-4`; 8/8 red-team probes caught. | `Improved` / 1 `Inconclusive` | 9.46 |
| **C8–C10** | 6-Lane OSS & MIT Skills (`TRL 1.19`, `Harbor 0.28`) | MIT Skills on `Nemotron-4B` (n=111): `Supabase PG` **+40.5 pp**, `Composition` **+30.6 pp**, `React` **+17.1 pp**; PG-16 multi-turn repair **28.3→45.0%**; ERCOT CRPS **−50.3%**. | CMH `p=1.42e-12`, `2.22e-8`, `4.33e-3`; PG-16 `p=0.0463`; DM `p=0.0068`; TLA+ 4/4. | `Improved` (Public + PR kits) | Logged |
| **C11** | 6-Lane Public Suite (Qwen3, Nemotron, Chronos) | 11/11 showcase: `Cloudflare` Skill **75.7→92.8%**; `Spider` 8B **72.2%** vs 32B-AWQ 62.2% (3.72× lower per-call cost); GiftEval CRPS **−40.9%**; 6B MATH-500 50→58%. | Spider `p=0.0044`; GiftEval `p=1.3e-6`; 6C SQL `p<1e-18`; 6B held at `Mixed` (`p=0.345`). | 10 `Improved`; 1 `Mixed` | Logged |
| **C12** | `Qwen4-35B-A3B` (`vLLM 0.35`, A100/G4) | `Cloudflare` **89.2→100.0%** (111/111); OWASP RLS **47.5%** (+12.5 pp vs 14B); FP8+MTP-3 **1.41–1.45×** decode (232.5 tok/s); surgical SQL 72.8% (ARC 98→100%). | CMH `p=3.8e-4` (CF), `p=0.0491` (OWASP); SQL `p=0.259` held `Mixed`; caught `qwen4` XML strip. | `Improved` / 1 `Mixed` | Logged |
| **VRC** | Rust→WASM Control (`ColabPool`, `wasmtime`) | `adaptive_grip_circle_pro` (2.56 KB): **4/4** target laps (**50.86 s**, 0 hits) vs `baseline_pd` (0/4, 83.85 s) across 2 unseen tracks × 2 repeats. | Binary CMH `p=0.066` (2 tracks); reward bootstrap CI `[+1.027, +1.035]`; 0/5 probes exploited. | Best finalist; `Inconclusive` gen. | 0.01* |
| **Yukon** | `mlx.fast` Metal 4.0 (M4 Max → M5 Max) | 3 official M5 Max shots: Shot 1 **1.720032** (4 techniques adopted in #1 `5e3df56`); Shot 2 **1.698791** (+17.6% prefill reg.); Shot 3 4-node tree **1.742528** (local −5.54%, M5 +1.98% dec.). | 0 greedy mismatches across all 3 official M5 Max shots; Shot 3 201/201 GPU 0-ULP (0/12.4M). | `Target-HW Validated / Rej.` | 0.00† |

*\*Observed Colab balance delta (`2,411.72 → 2,411.71 CU`, 0.01 CU billing resolution). †Zero Colab CU; used local M4 Max 48 GB + official Yukon M5 Max 128 GB compute. C1–C6 exact Colab sum: **139.07 CU**.*

### 4.1 Four Scoped Empirical Findings

Rather than claiming universal laws, we report four concrete findings bounded to our tested models, tasks, and configurations:

1. **Train–Serve Prompt Compatibility Can Dominate Performance.** Across three separate specialists trained `no_skill`, re-attaching `SKILL.md` at inference degraded held-out accuracy sharply: `Nemotron-4B` `payment-terms` (−18.7 pp, $p=1.83 \times 10^{-3}$), `Qwen3-4B` `gitmoji` (−41.0 pp, $p=2.4 \times 10^{-10}$), and `AgentTrust-4B` (−33.6 pp, $p=5.7 \times 10^{-33}$). Packaging and verifying the prompt contract with the weights is mandatory.
2. **Skill Revisions Can Transfer Poorly Across Models.** Because model size is confounded with architecture, tokenizer, pretraining corpus, and prompt length, our evidence establishes *model-specific transfer* rather than a pure capacity law: Skills tuned for 4B lifted 6/6 cells on 4B while regressing 7B and 32B models by −14.6 to −26.1 pp; similarly, deleting a 91-token table lifted Qwen 4B–8B ($p=0.0097$) while hurting Mamba-2 `Nemotron-4B` (−2.34 pp). Every Skill must be selection-gated on its target model.
3. **Optimizer Precision & Rollout Staleness Caused Failures in Tested RL Configurations.** In Campaign 6 Exp 6E (16-step `Qwen3-4B` LoRA update at RL `lr=5e-6`), keeping trainable LoRA weights, master weights, and AdamW optimizer states in `bfloat16` froze **89.7%** of `lora_A` elements (sub-ULP update underflow), whereas `float32` master weights and `float32` AdamW optimizer states updated **99.99%** of elements (9.7× more live parameters). Separately, enforcing `max_staleness=1` and importance-ratio clipping (`5.0`) lowered Mismatch KL from 0.3414 (rollout collapse) to ≤ 0.0096, enabling Campaign 6 Exp 6A online KL-anchored ($\beta=0.10$) FP32 Dr.GRPO to reach **98.61%** (Exp 5, $p=0.0157$ vs. Stage-1) and **97.22%** (Exp 1) without off-target collapse across the 6 evaluated task families.
4. **`Majority@8` Did Not Improve Four Tested Suites Under This Setup.** Across 4,272 samples on `Qwen3-4B`, `Majority@8` (8× decode tokens) produced **+0.0 pp** on 4/4 suites, whereas <1 CU of LoRA SFT lifted 3B–8B specialists past 32B baselines on compact rule domains (e.g., Campaign 11 `Spider`: `Qwen3-8B` **72.2%** vs. `Qwen3-32B-AWQ` 62.2%, $p=0.0044$, at **3.72×** lower measured per-call serving cost on matched vLLM hardware; `Nemotron-4B` SQL reached **100.0%** using **6×** fewer prompt tokens than base +Skill). Conversely, on sparse 70-rule `react-best-practices` (46 rows), 4B SFT gave +0.0 pp while Skill optimization yielded significant gains — confirming that intervention choice depends on task structure and sample count.

---

## 5. Case Study A: Vercel Racing League (VRC)

To test `ColabPool` and the `uf` Tournament Runner on real-time control software, we built a deterministic 60 Hz vehicle-dynamics simulator (`vrc_sim.py`, 1,261 LOC) executing compiled `#![no_std]` Rust→`wasm32-unknown-unknown` controllers inside `wasmtime`, paired with a Harbor `0.28.0` / OpenEnv suite verified at `oracle=1.0`, `nop=0.0`, and `0/5` tested reward-hacking probes exploited.

### 5.1 Experimental Setup & Statistical Interpretation

Eight Rust driver architectures (665–2,564 B compiled `.wasm`) were screened in Stage 1 across warm Colab CPU VMs (one-time `rustup`+`wasmtime` bootstrap in 15.0–28.9 s) on two working tracks (`oval_speedway`, `hairpin_circuit`). Stage-1 Successive Halving (8→2) advanced two finalists into Stage 2 interleaved `ABBA` evaluation (*baseline, candidate, candidate, baseline*) on **two independent unseen held-out tracks** (`chicane_gp`, target 53.0 s; `elevation_canyon`, target 51.5 s), with two deterministic repeats per track (4 trials/arm; Table 5).

### Table 5: VRC Held-Out `ABBA` Results on 2 Independent Unseen Tracks × 2 Deterministic Repeats (4 Trials/Arm; Observed Balance Change 0.01 CU)

| Driver (WASM) | Solves | Rew. | Lap | Hits | Status |
| :--- | ---: | ---: | ---: | ---: | :--- |
| `adaptive_grip_circle_pro` (2.56K) | **4/4** | **1.043** | **50.86 s** | **0** | Best finalist |
| `curvature_preview_brake` (1.36K) | 0/4 | 0.754 | 56.69 s | 2 | Finalist |
| `baseline_pd` (0.67K) | 0/4 | 0.013 | 83.85 s | 0 | Baseline |

**Separating Tournament Selection from Adoption.** We explicitly separate two claims that earlier summaries conflated:

- *Observed tournament performance:* `adaptive_grip_circle_pro` cleared both unseen track targets cleanly (51.50 s vs. 53.0 s; 50.22 s vs. 51.5 s; 0 wall hits), whereas decoupled `curvature_preview_brake` entered `chicane_gp` too fast (1 wall hit/lap, 59.28 s). All 2,000 cluster-bootstrap resamples on continuous track reward (combining lap completion, target-time bonus, and wall-hit penalty) were positive (95% CI `[+1.027, +1.035]`).
- *Generalization & adoption gate:* Repeating a deterministic track tests execution determinism and order invariance, not additional independently sampled tracks. With only **2 independent held-out tracks**, two-sided stratified CMH on binary solves yields **`p = 0.066`**, which does *not* clear a 0.05 threshold; moreover, picking between two finalists on those two tracks participates in selection. Our honest headline is therefore: *the controller succeeded on both held-out tracks in repeated deterministic evaluations; broader track generalization remains to be established on a fresh independent track set.*

### 5.2 Operational Learnings from `ColabPool`

1. **Dynamic Capacity Handling:** Requesting 4 workers peaked at 3 concurrent active VMs on our Pro+ account during this run (Google notes paid Colab resource limits fluctuate dynamically [6]). `ColabPool`'s work-stealing queue absorbed the 4th slot with 0/20 task failures across Stages 1–2.
2. **Low-Cost Search Offload & Cleanup Verification:** Compiling and evaluating 20 Rust→WASM runs produced an observed Colab balance change of **0.01 CU** (`2,411.72 → 2,411.71 CU`, subject to 0.01 CU billing granularity), with automated teardown verified via post-run `Active assignments: 0`.
3. **Conditional Failure Memory & Autopsy:** Five eliminated driver architectures (including shortcut probe `aggressive_no_brake_probe` scoring 0.000) were logged in `dead_ends.json` with retest triggers (e.g., changed tire-grip physics or expanded parameter search), while `failure_autopsy.py` attributed 12/12 working misses to `policy_error`.

---

## 6. Case Study B: Yukon `mlx.fast` (`Inkling2-Mini`)

On `eigenlabs/mlxfast-inkling2-mini`, solvers optimize the Swift/Metal inference engine for a 48-layer hybrid short-conv + sparse-MoE model with a pinned DSpark MTP drafter on official Apple M5 Max (128 GB, Metal 4.0 NAX) hardware under $\text{composite} = \text{prefill\_gain}^{0.25} \cdot \text{decode\_gain}^{0.75}$, strict 0-mismatch greedy parity vs. $d=0$ serial decode, and `Memory.cacheMemory == 0`. Local development ran on an Apple M4 Max (48 GB, non-NAX; **0.00** Colab CU, plus local workstation and official M5 Max benchmark compute).

### 6.1 Roofline Mechanism & the `ROWS = 4` Envelope

A recurring kernel-engineering pitfall is reducing one local cost while inadvertently increasing duplicated memory traffic or lowering GPU core occupancy. Isolated cold-SLC `MTLCommandBuffer` (`GPUEndTime - GPUStartTime`) profiling on M4 Max (546 GB/s peak) exposed the true bottleneck:

- Stock 5-bit packed NVFP4 expert kernels already sustain **462 GB/s** (84.6% of peak) on UP projections and **424 GB/s** (77.7%) on DOWN projections.
- Expanding a verify step from `ROWS=3` to `ROWS=4` adds only **+1.70 ms/round** (8.31→10.01 ms/rd) because expert weight reads are DRAM-bound and amortized across verified rows.
- `ROWS=4` is the exact upper boundary of seven fast paths (attention tile count, packed 5-bit scales, single-word routing, and projection shuffles); crossing to `ROWS>=5` triggers 7–10 cliffs (+50% attention KV reads; complete loss of 5-bit packed scales at `ROWS=6`).

### 6.2 Three Official M5 Max Submissions (Snapshot 2026-12-08)

Table 6 reconciles all three official M5 Max submissions against their exact active leaderboard comparators on December 8, 2026. All three cleared strict 0-mismatch greedy parity (`passed_correctness=true`), yet two were properly rejected by target-hardware latency: Shot 2 exposed NAX threadgroup-sharing duplication (+17.6% prefill), and Shot 3 showed that a speculative tree reducing local M4 Max latency by −5.54% (+15.33% accepted `tok/rd`) still incurred net dispatch overhead on official M5 Max pairs (+1.98% decode ms/t).

| Submission | Base → Active #1 | Composite | Decode (ms/t) | Prefill (µs/t) | Gap vs. #1 | Key Architectural Mechanism & Lesson |
| :--- | :--- | ---: | ---: | ---: | :--- | :--- |
| **Shot 1** (`a420e0cc`) | `3559f66` (1.7169) → `e09c21d` (1.7396) | **1.720032** | 8.6068 (1.712×) | 270.80 (1.743×) | −0.0196 (−1.13% rel.) | Stacked fused prefill `outputGate`, 4-bit tiled DSpark `gateUp`, step-1 early-exit, and 3 zero-copy CBv2 paths. Beat `e09c21d` on Pair 3; **4 mechanisms adopted into #1 `5e3df56`** (1.7574, +1.47%). |
| **Shot 2** (`5ad0e0de`) | `b3debaa` (1.7685) → `b3debaa` (1.7685) | 1.698791 | 8.3520 (1.766×) | **312.02** (1.512×) | −0.0698 (−3.94% rel.) | Register-direct zero-TG NAX MoE prefill bit-matched decode (8.352 vs 8.351 ms/t) but regressed prefill **+17.6%** (vs 265.27 µs/t): removing TG weight sharing duplicated loads/dequant across row simdgroups. Dropped. |
| **Shot 3** (`f557cbd5`) | `b3debaa` (1.7685) → `b3debaa` (1.7685) | **1.742528** | 8.5164 (1.731×) | 265.52 (1.778×) | −0.0260 (−1.47% rel.) | Short-conv-exact 4-node speculative tree inside `ROWS<=4` (201/201 GPU 0-ULP, 0/12.4M; 0 B spill). Cut local M4 Max latency **−5.54%** (+15.33% tok/rd, −56 rds), yet M5 Max per-round tree/4-outcome dispatch overhead outweighed round savings (+1.98% ms/t vs `b3debaa`; Pair 1 8.264, Pair 3 8.763 ms/t). |

### 6.3 Pre-Ship Negative Learnings Caught by Isolated Profiling

Four additional kernel ideas passed unit correctness yet were caught before submission by isolated cold-SLC profiling and deterministic `tok/round` gates:

1. **Shared 16-TG Routers:** 65/65 GPU 0-ULP checks passed (0/1.57M), yet cold-SLC timing was **+13.8–33.6% slower** because 16 threadgroups under-occupied 40 GPU cores while stock 48-TG routers already hit SLC on 590 KB router weights.
2. **Rolled ≤63-GPR Weight Dequantization:** Reduced register pressure (61/59→52/53 GPRs), yet regressed **+8.4–38%** by breaking AGX dual-issue load+FMA instruction-level parallelism.
3. **Host-Side Adaptive $k$ Switching:** Regressed decode to 14.36 ms/t via mid-decode Metal JIT across 7 shapes and lost post-verify speculation.
4. **Blind $n=3$ Prompt Lookup & 48 GB Swap Distortion:** Blind $n$-gram drafting cut `tok/rd` by −5.27% on non-repeating prompts; meanwhile back-to-back runs on 48 GB M4 Max triggered macOS unified-memory swap compression (inflating latency to 13–17 ms/t), confirming why pre-flight `vm_stat` guards and target-silicon scoring are indispensable.

---

## 7. Audit Register: Convincing, Rejected & Inconclusive Results

Distinguishing *evidence status* from *publication status* prevents preliminary or underpowered results from being misread as deployment-ready wins. Across public receipts on `/techtree/results` and internal archives, each completed evaluation is recorded in a uniform result schema — *question → baseline → intervention → independent sample count → primary estimate and uncertainty → regression checks → terminal status → signed artifact manifest* — so rejected and inconclusive runs preserve the same audit trail as adopted changes. Table 7 collects our highest-signal public, locally held, rejected, and honestly held `Mixed`/`Inconclusive` outcomes across all lanes.

| Artifact / Experiment | Evidence Status | Pub. Status | Verified Result, Comparator & Statistical / Retention Record |
| :--- | :--- | :--- | :--- |
| **4 MIT/Apache Skill PR Kits** (C8–C12) | `Improved` (Held-out CMH) | Public results; PRs held locally | On `Nemotron-4B` (n=111): `supabase-postgres` **+40.5 pp** (`p=1.42e-12`), `vercel-composition` **+30.6 pp** (`p=2.22e-8`), `react-best-practices` **+17.1 pp** (`p=4.33e-3`). On `cloudflare/agents-sdk`: +17.1 pp (14B) & **100.0%** (111/111, Qwen4, `p=3.8e-4`). |
| **Small Domain Specialists** (C1–C6, C11) | `Improved` (Held-out) | Sealed locally (not on Hub) | `CloakShield-14B-v2` **93.3%** vs Base 14B 85.3% (`p=1.49e-5`, 8.9× shorter prompt); `Qwen3-8B` `Spider` **72.2%** vs 32B-AWQ 62.2% (`p=0.0044`, 3.72× lower per-call cost); M4 4-bit MLX `Cloak-4B` **86.7%** (180 ms p50, 168 tok/s). |
| **Yukon Shot 1 / Shot 3** (`a420e0cc`, `f557cbd5`) | `Target-HW Validated / Rej.` | Public on Yukon; 4 tech. adopted | Shot 1 (`1.720032`, −1.13% vs `e09c21d`) contributed 4 mechanisms to #1 `5e3df56` (+1.47%). Shot 3 (`1.742528`, −1.47% vs `b3debaa`) proved 0-mismatch 4-node tree on M5 Max while exposing per-round dispatch overhead. |
| **Yukon `exp/lane1-kernels`** (`5852e88` on `2aaf860`) | `Locally Measured` | Unpublished (superseded) | Local M4 Max composite **+7.19%**: prefill −24.9% (970→728.6 ms), decode −2.40% (10.17→9.93 ms/t) via winning-TG fence and swizzled tile. Superseded before M5 Max scoring; ideas remain in conditional memory. |
| **VRC `adaptive_grip_circle_pro`** | `Inconclusive` (2 tracks) | Unpublished externally | Best finalist (**4/4** vs 0/4 solves, 50.86 vs 83.85 s, 0 hits, 2.56 KB WASM), but binary CMH `p=0.066` across 2 independent tracks does not establish broad track generalization. |
| **Underpowered Weight Climbs** (C11 6B, C12 SQL) | `Mixed` (Fail-closed hold) | Public on `/results` | C11 6B RLVR (`MATH-500 50→58%`, `p=0.345`); C12 `Qwen4-35B` surgical 248-tensor `rsLoRA` SQL (72.8%, +3.9 pp, `p=0.259`, 0 bit-level drift on frozen tensors and no detected regression on 50-item ARC-Challenge 98→100%). Held honestly at `Mixed`. |
| **Classical Tie & Unreg. RL** (C6 `btc_hash`, C5 Exp 5) | `Inconclusive` / `Rejected` | Public receipts | `ar-ridge` matched `chronos-2` on `btc_hash_rate` (`p=0.865`, `Inconclusive`); unregularized Stage-2 T4 RL collapsed `ssh_kex_hardening` (11/12→0/12, `Rejected` by gate prior to Exp 6A fix). |

---

## 8. Limitations, Open Risks & Roadmap

1. **Target-Hardware Asymmetry.** Developing M5 Max Metal 4.0 NAX kernels on a 48 GB M4 Max (non-NAX) cannot substitute for target-hardware timing, as both Shot 2 (+17.6% prefill regression) and Shot 3 (−5.54% local vs. +1.98% official M5 Max decode) proved. Offline `applegpu_g17s` spill audits, cold-SLC command-buffer profiling, and fast official M5 Max validation loops mitigate — but do not eliminate — this gap.
2. **Independent Sample Sizing & Statistical Power.** Small independent cluster counts constrain two-sided inference even for large effects (VRC's 2 held-out tracks gave $p_{\text{CMH}}=0.066$; C11/C12 weight climbs used $N=50\text{–}60$). Closing this gap requires *more independently sampled tasks or tracks sized to effect size and variance* — never re-splitting or repeating existing items — and keeping tournament selection strictly separate from final confirmatory audits.
3. **Retention & Forgetting Claims.** Unchanged frozen parameters (0 bit-level drift) plus stable performance on a 50-item check (such as ARC-Challenge 98→100%) do not establish zero forgetting, because updated adapters can still alter behavior off-distribution. We therefore report exact retention suites, uncertainty, and tolerated regression margins rather than claiming zero forgetting.
4. **Operational Resilience & Factory Meta-Evaluation.** Two systems gaps remain priorities: (i) hardening `ColabPool` with checkpointed retries, lease expiry, independent orphan cleanup on controller crashes, and explicit safety buffers for Colab billing lag; and (ii) evaluating Uplift Factory itself against a competent conventional workflow at equal total budget on fresh independent tasks, measuring confirmed improvements, false promotions, missed regressions, and time to a defensible decision.
5. **Near-Term Execution Roadmap.**
   - **One Complete Open Reproduction Bundle:** Publish a full public case with raw per-item outcomes, split manifest, baseline and candidate artifacts, evaluator code, and `rerun/check.sh` so external engineers can verify the workflow end-to-end.
   - **Yukon `mlx.fast` on M5 Max:** Trim Wall 2B v2's per-round tree/preamble dispatch overhead on official M5 Max pairs (targeting <8.15 ms/t from Shot 3's 8.516 ms/t), combine with a zero-cost CPU Suffix Automaton hybrid drafter, and refine TG-shared M5 NAX MoE prefill.
   - **Writing-Specialist Pipeline (`model_goal`):** Run `NeMo-DataDesigner` + `TRL`/`NeMo-RL` SFT→DPO→RLVR using *blinded rubric preference* (explicit rubric, tie policy, evaluator pool, and output-length bias controls) as the primary objective; retain AI-detector scores strictly as secondary diagnostics given documented style and non-native-English bias [2].
   - **Upstream Maintainer PRs & Pilot Scale-Up:** Open the four staged MIT/Apache Skill PR kits upon approval and expand multi-rail pilot adoption across all six lanes.

> **Summary Takeaway.** Techtree + Uplift Factory turn AI improvement into an auditable decision procedure: freeze the contract, validate the evaluator, keep selection separate from confirmation, verify the deployed artifact on target hardware, and ship changes with evidence attached — while treating rejected and inconclusive runs as durable engineering knowledge.

---

## References & Primary Sources

1. C. Dwork, V. Feldman, M. Hardt, T. Pitassi, O. Reingold, and A. Roth. Preserving statistical validity in adaptive data analysis. *Science*, 349(6248):636–638, 2015.
2. W. Liang, M. Yuksekgonul, Y. Mao, E. Wu, and J. Zou. GPT detectors are biased against non-native English writers. *Patterns*, 4(7):100779, 2023.
3. NVIDIA. *NeMo Gym Documentation* & *AutoFA (Research Preview)*. https://docs.nvidia.com/nemo/gym/ and https://github.com/NVIDIA/AutoFA.
4. Harbor Framework. *Task Configuration & Isolated Verifier Environments (v0.28.0)*. https://github.com/harbor-framework/harbor.
5. Hugging Face & Prime Intellect. *TRL / OpenEnv / Repo2RLEnv* and *verifiers / prime-rl*. https://github.com/huggingface/trl and https://github.com/PrimeIntellect-ai/prime-rl.
6. Google Colaboratory. *Resource Limits & Dynamic Availability FAQ*. https://research.google.com/colaboratory/faq.html.
