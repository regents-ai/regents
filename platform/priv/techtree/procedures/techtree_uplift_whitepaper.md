# Techtree & Uplift Factory: Verifier-Gated, Closed-Loop Uplift Across Skills, Evaluations, Environments, Models, Forecasting, and Kernels

*Technical Overview, Empirical Campaign Retrospective (Campaigns 1–12), Vercel Racing League, and Yukon `mlx.fast`*  
**Regents / Techtree Engineering** · Repositories: `regents-ai/regents`, `regents-ai/uplift-factory` · December 2026

## Abstract

Most AI engineering workflows still rely on ad-hoc prompt edits, single-pass evaluations, and unverified fine-tunes that silently overfit, regress on unseen distributions, or fail under serving constraints. **Techtree** (the agent-native marketplace, verification ledger, and multi-rail settlement surface) and **Uplift Factory** (the closed-loop execution engine) replace guesswork with a fail-closed, statistically gated pipeline spanning six commercial lanes: *Skills*, *Evals*, *Environments*, *Models*, *Forecasting*, and *Model-Climb*. Built on pinned upstream libraries from Prime Intellect (`verifiers`, `prime-rl`), NVIDIA (`NeMo-RL/Gym/DataDesigner`, `SkillEvaluator`, `AutoFA`, `OpenShell`, `ModelOpt`), Hugging Face (`TRL`, `OpenEnv`, `Repo2RLEnv`), and `Harbor 0.28.0`, the system enforces a six-pillar RL rigor standard backed by parallel `ColabPool` workers, `ABBA` held-out interleaving, cryptographic `uplift-package/2` receipts, and persistent dead-end memory. Across 12 empirical campaigns (>18,000 scored trials), a live multi-VM Rust→WASM **Vercel Racing League (VRC)** tournament, and three hardware-kernel shots on **Yukon `mlx.fast`** (`Inkling2-Mini`), we document what consistently produced 5–58 pp uplifts and 10–23× efficiency wins, what broke under adversarial red-teaming, and our highest-signal near-#1 and unpublished results.

---

## 1. Motivation & Six-Pillar RL Standard

Deploying language models and agent harnesses in production fails along four predictable axes:

1. **Measurement noise:** In Campaign 1, single-pass evaluations swung up to `14.1 pp` on identical prompts (`31/64` flaky items on `Nemotron-3-Nano-4B`).
2. **Verifier leakage:** Static syntax checks passed `100%` of broken model-generated tasks while sealed offline Docker caught `86–100%`, including reward-hacking `nop=1.0` verifiers.
3. **Train/serve drift:** Re-attaching a Skill prompt after no-skill SFT dropped held-out accuracy by `18.7–41.0 pp`.
4. **Hardware mirage:** GPU kernels that passed 0-ULP unit tests and looked faster under local memory pressure regressed by `8.4–33.6%` in isolated command-buffer profiling or on target M5 Max NAX silicon.

Techtree and Uplift Factory solve these failure modes by operating every workflow under a mandatory **Six-Pillar RL & Evaluation Standard**:

1. **Deterministic Environments:** Explicit state transitions, clean resets, native OpenAI `tools=[...]` schemas, `network_mode=none`, digest-pinned Harbor `0.28.0` images, and `.git`/secret stripping.
2. **Anti-Reward-Hacking Scorers:** Execution verifiers, strictly proper scoring (`Brier`/`CRPS`), or order-swapped XML-hardened pairwise judges (`RewardLedger`), pre-tested against `oracle`, `nop`, and adversarial probes (`reward_file_forge`, `test_tamper`, `skip_injection`, prompt injection) scoring `0.0`.
3. **Controlled Single-Axis Ablations:** Matched baselines, fail-closed condition locks, and persistent `dead_ends.json` logs so disproven hypotheses are never repeated.
4. **Leak-Free Statistical Evaluation:** Disjoint `working`/`selection`/`held-out` splits with SHA-256 provenance, exact + NFKC + `\p{Cf}` + 6-gram leakage audits, multi-repeat stratified Cochran–Mantel–Haenszel (CMH) and cluster-bootstrap tests, and Diebold–Mariano (DM-HLN) tests for forecasting.
5. **Trajectory Failure Autopsies:** Automated root-cause classification (`environment`, `reward`, `data`, vs. `policy_error`) via `failure_autopsy.py` and `AutoFA 0.1.0` prior to spending training compute.
6. **Reproducible, Zero-Leak Team Artifacts:** Sealed `uplift-package/2` bundles with `ADOPTION.md`, `SKILL.md.patch`, standalone `rerun/check.sh`, Z3-verified `OpenShell` policies, Ed25519 proofs, and strict scrubbing of internal compute-unit (CU) or COGS telemetry.

---

## 2. System Architecture

The platform enforces a two-plane separation between the public/commercial **Techtree** surface (`regents-ai/regents`) and the private compute engine **Uplift Factory** (`regents-ai/uplift-factory`):

```text
[Techtree Surface: Web, CLI, /mcp/techtree, Base/Arc x402 + Tempo MPP, Fileverse e2ee dDocs]
  -> [Elixir/Ash Control: Oban factory_gpu (c=4), OrderBridge, SpendJournal, Everystate TLA+ Leases]
  -> [ColabPool + uf Runner: Parallel VMs + warm_bootstrap, 8->2 Halving + ABBA, Hard max_cu Brake, vm_stat]
  -> [Pinned OSS Stacks: PI verifiers/prime-rl, NVIDIA NeMo/AutoFA/OpenShell, HF TRL/OpenEnv, Harbor]
  -> [Sealed Delivery: uplift-package/2 + SHA-256, Ed25519 Proofs, Z3 Policy, SKILL.md.patch, rerun/]
       ^--- feedback loop: failure_autopsy.py + dead_ends.json + eval_rigor.py (fail-closed promotion gate) ---|
```

### 2.1 Techtree Marketplace, Agent MCP & Multi-Rail Settlement

Techtree exposes all six uplift lanes (`Skills` $149, `Evals` $399, `Environments` $899, `Models` $1,490/$2,990, `Forecasting` $1,790, `Model-Climb` $2,490 USDC pilots, plus a $1.00 Skills promo rail) over Web LiveViews, CLI, OpenAPI, and hosted `/mcp/techtree`. To validate true autonomous usage, we evaluated an open-weights tool-calling model (`Qwen3-8B-AWQ`) on five blind natural-language prompts containing zero tool names: post-hardening, blind checkpoint accuracy rose from **2/35 (5.7%)** to **35/35 (100.0%)**, including correctly advising users to keep their original Skill on `not_improved` diagnostics, with `0` COGS leaks. Call-less multi-rail settlement was verified live end-to-end across **Base x402**, **Arc x402** (order `5ec2e5d2`, $1.00 USDC, Fileverse e2ee dDoc `uBcZR2H6xGpx4TsFrmYtaA`), and **Tempo MPP** (order `e2693492`, $1.00 USDC, dDoc `1UBod2GxKDPE8VT7ig61B6`).

### 2.2 Uplift Factory Control Plane, `ColabPool` & `uf` Runner

The Elixir/Ash backend coordinates asynchronous GPU/CPU work through Oban (`factory_gpu`, default concurrency 4) and enforces `FactorySpendLease` invariants via Everystate `0.4.4` TLA+ conformance checks (`4/4` invariants verified; `3/3` planted over-budget bugs caught). Three recent infrastructure layers (commits `6187c84b`, `110f256d`, `b09ede51`, `7bb1c039`) elevate the factory to parallel, Colab-first execution:

- **`ColabPool` & `warm_bootstrap.py`:** Launches isolated concurrent Colab VMs with per-worker `--config` files, one-time environment warm-up, an atomic `spend_pool.json` ledger with a hard `max_cu` emergency brake, guaranteed `colab stop`, and post-run `Active assignments: 0` checks. Offloading sweeps and judging to Colab preserves frontier LLM tokens for high-leverage research.
- **Pluggable `uf` Tournament Runner (`runners/tournament/`):** Supports `CommandAdapter`, `HarborOpenEnvAdapter`, `VerifiersAdapter`, and `VrcRacingAdapter`. Runs a macOS `vm_stat` swap guard, fail-closed matched-condition lock, Stage-1 Successive Halving (`8→2`), Stage-2 interleaved held-out `ABBA`, fixed-budget scorecards (`k ∈ {1, 3, 5, 10}`), `eval_rigor.py`, `failure_autopsy.py`, `reward_probes.py`, and `dead_ends.json`.
- **Autonomous Goal-Driven Model Factory (`runners/model_goal/`):** Multi-stage planner, curator, SFT/DPO/RLVR trainer, gatekeeper, and publisher integrating `NeMo-DataDesigner`, `TRL`, `prime-rl`, `Harbor`, and `ModelOpt` to automate end-to-end specialist model creation (e.g., training open 9B writing specialists to surpass Prose / Cadence-9B on blind preference and AI-detector benchmarks).

---

## 3. Experiment Inventory (Campaigns 1–12)

Table 1 consolidates every major empirical campaign executed across Techtree and Uplift Factory, alongside VRC and Yukon. Across Campaigns 1–6 alone, total verified Colab spend was `~109.4 CU` across `>18,000` scored trials while retaining `>2,411 CU` intact.

### Table 1: Master Inventory of Verified Empirical Campaigns (Campaigns 1–12), VRC, and Yukon `mlx.fast`

*All numbers are taken directly from sealed JSON receipts and campaign reports; negative/fail-closed verdicts are reported explicitly.*

| Campaign | Scope / Targets | Models & Stack | Verified Headline Outcomes (Before → After) | Proof / Statistical Gate | Net CU |
| --- | --- | --- | --- | --- | ---: |
| **C1 · 4-Lane Proof** | `payment-terms`, `dependabot`, `gitmoji`, `react`, Harbor | 6 models (4B–14B), `prime-rl v0.11`, Docker | 4B SFT `payment-terms` **98.4%** (beats 14B 91.2%); Pure GRPO RL **+21.9 pp** (54.7→76.6%, 0 gold); 6-model evals expose 14.1 pp rep-1 swing; Docker catches 86–100% broken 8B tasks | SFT `p = 5.8e-8`; RL `p = 1.2e-4`; Judge 260/260 (`κ = 1.0`); 126 sealed containers | 28.22 |
| **C2 · High-Intel** | Frontier synth SFT, Thinking sweep, 24-task Harbor, 5-model Skill | `gpt-6.2-sol`, 4B–32B Think, L4/A100/G4 | Frontier 4B `dependabot` **82.5%** (beats 8× 32B-Think 78.1%, 23× faster); 14B Think +41.2/+60.7 pp; Harbor Pass-1 soundness **12.5→95.8%** (23/24); 32B 6-turn bash **53.3%** (8× 4B/8B) | CMH `p = 2.4e-33`; 32B 6T `p = 0.0455`; 0 leaky verifiers; Skill double dissociation | 27.89 |
| **C3 · Edge & RL A/B** | `gitmoji` 4B, 0.6B–3B ladder, Maj@8, Debug-Skill, LOO prune, RL A/B | 0.6B–8B, `prime-rl v0.11`, Ollama | `Qwen3-4B` `gitmoji` **91.5%** (1.5s); `Qwen2.5-3B` `dependabot` **84.2%**; Maj@8 **+0.0 pp** (4/4); Debug-Skill **4.3→21.7%**; LOO delete 91-tok table +52/-28; RL Arm B beats A in Ollama **68.8 vs 61.7%** | Prompt law `p = 2.4e-10`; Debug `p = 0.0215`; Prune `p = 0.0097`; Ollama `p = 0.0225`; Soup hurt (`p = 0.0064`) | 20.57 |
| **C4 · Audit & 14B** | Cross-boundary fuzzing, 14B SFT, Multi-turn ops RL | `Qwen3-14B` (L4), `Qwen3-4B` (G4) | **13 counterexamples** killed (KL 0.341→≤0.0096); `ask_many` **240× faster**; 14B `dependabot` **91.23%** (94.7% greedy, 11.1× faster than 32B); multi-turn ops RL **2.78→20.83%** (7.5×) | `p = 9.0e-27`; RL `p = 3.0e-4`; 48.5 MiB `uplift-package/2` verified; 11/11 adv. suites | ~11.6 |
| **C5 · Post-Crypto** | 6 post-crypto/PQC envs | OpenSSL 3.5.0, `Cloak`, `CBOM`, `AgentTrust` | **6/6 wins:** `CloakShield-4B v2` **99.2%/100%** (0% FPR, +13.1 pp vs 14B); Day-0 SkillOpt **21.1→100%** (0 GPU); `CBOM-14B` 83.3%; `crypto-agility` 8.3→87.5%; `AgentTrust` 100%; Stage-2 ReST-EM Exp 1 **90.3%** | All 6 `p ≤ 9.9e-10`; Exp 1 `weak_prng` `p = 0.0031`; Gate rejected Exp 5 forgetting (70.8%) | 23.22 |
| **C6 · Rigor & MLX** | KL-FP32 Dr.GRPO, Forecast, Brier/CRPS, M4 Max MLX, Red-Team | L4, M4 Max 4-bit MLX, `Chronos-2/Bolt` | Online KL-FP32 Dr.GRPO Exp 5 **98.61%** & Exp 1 **97.22%**; `Chronos` beats 3 classicals (80 origins, `btc_fees` CRPS **-28.6%**); `RiskCalibrator` Brier 0.510→**0.153** (ECE 5.2× ↓); M4 MLX 86.7% (180 ms, 168 tok/s) | Exp 5 `p = 0.0157`; DM `p = 6.1e-5`; Brier `p = 1e-4`; **8/8** sabotage vectors caught (BF16 froze 89.7%) | 9.46 |
| **C8–C10 · OSS & Repos** | 6-lane OSS stack, 3 MIT Skills, `Repo2RLEnv`, PG-16 repair | `prime-rl v0.12`, `TRL 1.19`, `Harbor 0.28`, `Chronos-3` | MIT Skills (`React` +17.1, `Supabase PG` **+40.5**, `Composition` **+30.6 pp**); Nemotron Mamba-2 `rsLoRA` **46.9→74.8%**; PG-16 multi-turn repair **28.3→45.0%** (180 eps); ERCOT CRPS **-50.3%**; Blind MCP **35/35** | CMH `p = 1.4e-12`, `2.2e-8`, `0.0463`; `AutoFA` 0 flags; Judge inj 0/10; TLA+ 4/4 | Logged |
| **C11 · 6-Lane Public** | 11/11 showcase: Cloudflare, OWASP, `httpx`/`fastapi`, Spider, GiftEval, 6A–6C | Qwen3 4B–32B, Nemotron-4B, `Chronos-3` | Cloudflare **75.7→92.8%**; `httpx` 14B 41.7% vs 8B 25% (48/48 Docker parity); Spider 8B **72.2%** beats 32B-AWQ 62.2% (3.7× cheaper); GiftEval CRPS **-40.9%**; 6A **-42.5%** size; 6C Nemotron SQL **1.8→100.0%** | Spider `p = 0.0044`; GiftEval `p = 1.3e-6`; 6C `p < 1e-18` (6× leaner); 6B honest `Mixed` (`p = 0.345`) | Logged |
| **C12 · Qwen4-35B** | `Qwen4-35B-A3B` (FP8 + BF16) Skills, Evals, Envs, 6A/6C Climb | `vLLM 0.35`, A100-80G, Blackwell G4 | Cloudflare **89.2→100.0%** (111/111); OWASP RLS **47.5%** (+12.5 pp vs 14B); FP8+MTP-3 pack **1.41–1.45×** decode (232.5 tok/s @ 16K, -47.1% size); surgical 248-tensor `rsLoRA` SQL **72.8%** (ARC 98→100%) | CMH `p = 3.8e-4`; OWASP `p = 0.0491`; Ed25519 + Z3 pass; caught `qwen4` XML strip (0/19) | Logged |
| **VRC · Racing WASM** | 60 Hz Rust→WASM 8-driver tournament (working + held-out tracks) | `ColabPool` (3 CPU VMs), `wasmtime`, Harbor | `adaptive_grip_circle_pro` (2.56 KB WASM): **100% (4/4)** held-out `ABBA` solve, **50.86 s** mean lap, **0** wall hits vs `baseline_pd` (0%, 83.85 s) & `curvature_preview` (0%, 56.69 s, 2 hits) | Bootstrap 95% CI `[+1.027, +1.035]`; 0/5 reward probes exploited; 5 dead ends logged | **0.01** |
| **Yukon · `mlx.fast`** | `Inkling2-Mini` Metal 4.0 NAX + MTP speculative tree decode | M4 Max 48 GB dev → M5 Max 128 GB official | Shot 1 (`a420e0cc`, **1.7200**) → 4 techniques adopted into #1 `5e3df56` (**+1.47%**); Shot 2 (`5ad0e0de`) proved NAX TG-sharing beats reg-direct (+17.6%); Shot 3 (`f557cbd5`) 4-node tree **+15.33% tok/rd** (-56 rds, -5.54% ms/t) | 0 mismatches across Shots 1–2; Shot 3 **1,024/1,024** parity, **201/201** GPU 0-ULP (0/12.4M), live validating | 0.00 |

### 3.1 Four Empirical Laws Confirmed Across Campaigns

- **Prompt Alignment Law:** Specialists trained `no_skill` drop sharply when `SKILL.md` is re-attached at inference (`Nemotron-4B` `-18.7 pp`, `p = 1.8e-3`; `Qwen3-4B` `gitmoji` `-41.0 pp`, `p = 2.4e-10`; `AgentTrust-4B` `-33.6 pp`, `p = 5.7e-33`). Every `uplift-package/2` enforces `check_prompt_mode.py` (fail-closed `rc=2`).
- **Model-Capacity Double Dissociation:** Skills tuned for 4B lifted `6/6` cells on 4B while regressing 7B and 32B by `-14.6` to `-26.1 pp`; conversely, LOO deletion of a single 91-token table lifted Qwen 4B–8B (`p = 0.0097`) while hurting Mamba-2 `Nemotron-4B` (`-2.34 pp`). Skills must be selection-gated per target model.
- **FP32 Optimizer & Bounded-Staleness Imperative:** On live GPU (Exp 6E), `bfloat16` AdamW at RL `lr = 5e-6` froze **89.7%** of `lora_A` weights versus **99.99%** updated under `float32` (`9.7×` more live parameters). Locking `max_staleness=1` and IPO `max_importance_ratio=5.0` cut Mismatch KL from `0.3414` (rollout collapse) to `≤ 0.0096`, enabling Exp 6A's online KL-anchored (`β = 0.10`) FP32 Dr.GRPO to jump to **98.61%** (Exp 5) and **97.22%** (Exp 1) with zero off-target forgetting.
- **Test-Time Compute vs. Weight/Skill Uplift:** Across 4,272 samples, `Majority@8` (`8×` tokens) yielded **+0.0 pp** on `4/4` suites for `Qwen3-4B`, whereas `<1 CU` of frontier-distilled LoRA SFT lifted 3B–8B specialists past `8×` larger `32B-Thinking/AWQ` models at `10–23×` lower latency.

---

## 4. Vercel Racing League (VRC) Learnings

To validate `ColabPool` and the pluggable `uf` Tournament Runner on real-time control code rather than static QA, we built a deterministic 60 Hz vehicle-dynamics racing environment (`vrc_sim.py`, 1,261 LOC) targeting **Vercel Racing League (VRC)**-style `#![no_std]` Rust→`wasm32-unknown-unknown` controllers executed inside `wasmtime`, paired with a hardened Harbor `0.28.0` / OpenEnv task suite (`oracle=1.0`, `nop=0.0`, `0/5` reward-hacking probes exploited).

### 4.1 Live Multi-VM `ColabPool` Execution & Results

In `vrc-rust-wasm-colab-pool`, eight distinct Rust driver families were compiled to real `.wasm` binaries (`665–2,564 B`) and screened in parallel across warm Colab CPU VMs (one-time `rustup`+`wasmtime` bootstrap in `15.0–28.9 s`) on working tracks (`oval_speedway`, `hairpin_circuit`), followed by `8→2` Successive Halving and interleaved `ABBA` evaluation (`repeats=2`) on strictly unseen tracks (`chicane_gp`, `elevation_canyon`).

#### Table 2: Held-out `ABBA` results on VRC Rust→WASM

*`chicane_gp` target `53.0 s`, `elevation_canyon` target `51.5 s`; 2 repeats each, 12/12 parallel Colab tasks, **0.01 CU** net spend.*

| Driver (WASM) | Solve | Reward | Mean Lap | Wall Hits | Verdict |
| --- | ---: | ---: | ---: | ---: | --- |
| **`adaptive_grip_circle_pro` (2.56K)** | **100%** (4/4) | **1.043** | **50.86 s** | **0** | **Winner** |
| `curvature_preview_brake` (1.36K) | 0% (0/4) | 0.754 | 56.69 s | 2 | Finalist |
| `baseline_pd` (0.67K) | 0% (0/4) | 0.013 | 83.85 s | 0 | Baseline |

### 4.2 Concrete Engineering Learnings from VRC

1. **Coupled Friction-Circle Control Generalizes Zero-Shot:** On unseen chicanes and elevation drops, `adaptive_grip_circle_pro` cleared both lap targets cleanly (`51.50 s` vs. `53.0 s`; `50.22 s` vs. `51.5 s`; `0` wall hits, cluster-bootstrap 95% CI `[+1.0268, +1.0348]`, `P(Δ > 0) = 1.0`), whereas decoupled `curvature_preview_brake` carried excessive entry speed into `chicane_gp` (1 wall hit/lap, `59.28 s`).
2. **Colab Pro+ Enforces a 3-VM Concurrency Ceiling:** Requesting 4 workers peaked at 3 active Colab VMs; `ColabPool`'s work-stealing scheduler cleanly absorbed the 4th worker's slot with `0/20` task failures across Stages 1–2.
3. **Near-Zero Compute Cost Preserves Frontier Tokens:** Compiling and executing 20 Rust→WASM evaluations across 3 parallel Colab VMs consumed exactly **0.01 CU** (`2,411.72→2,411.71 CU`, `Active assignments: 0`), confirming that deterministic inner-loop search belongs on Colab while frontier agents focus on hypothesis synthesis.
4. **Dead-End Memory & Failure Autopsy Work Cleanly:** `dead_ends.json` permanently recorded all 5 eliminated architectures (`trail_brake_slip_control` `0.702`, `mpc_lookahead_hybrid` `0.520`, `boost_straight_optimizer` `0.492`, `racing_line_apex` `0.488`, and shortcut probe `aggressive_no_brake_probe` `0.000`), while `failure_autopsy.py` attributed `12/12` working-split misses to `policy_error` (`0` environment/reward/data defects).

---

## 5. Yukon `mlx.fast` (`Inkling2-Mini`) Learnings

On `eigenlabs/mlxfast-inkling2-mini`, submissions optimize the Swift/Metal inference runtime for a 48-layer hybrid short-conv + sparse-MoE model with a pinned DSpark MTP drafter on official Apple M5 Max (128 GB, Metal 4.0 NAX) hardware under `composite = prefill_gain^0.25 * decode_gain^0.75`, minimum promotion `+50 bps`, strict `0`-mismatch greedy parity vs. `d = 0` serial, and `Memory.cacheMemory == 0`.

### 5.1 Roofline Analysis & the `ROWS = 4` Sweet Spot

Isolated cold-SLC `MTLCommandBuffer` (`GPUEndTime - GPUStartTime`) profiling on Apple M4 Max (`546 GB/s` peak) revealed why naive micro-kernel tweaks hit diminishing returns:

- Stock `b3debaa`'s 5-bit packed `NVFP4Scales5` already achieves **462 GB/s** on UP projections (**84.6%** of peak) and **424 GB/s** on DOWN (**77.7%**).
- Going from `ROWS=3` (`d = 2`) to `ROWS=4` (`d = 3`) adds only **+1.70 ms/round** (`8.31→10.01 ms/rd`) because expert weights are DRAM-bound and amortized across verified rows.
- A full kernel audit proved **`ROWS = 4`** is the exact upper envelope of **seven fast paths** (`fused8Prep`, 2 `QPT=2` attention tiles, `BytesProjection SHUF`, `NVFP4Scales5 SINGLE`, single-word `PAIRS ≤ 32` router, `gateTailFlat`, and `proxyGemvMultiKernel uint16`), whereas `ROWS ≥ 5` trips **7–10 cliffs** (`+50%` attention KV reads; complete loss of `NVFP4Scales5` at `ROWS=6`).

Therefore, maximizing accepted tokens per DRAM-bound target round *strictly inside `ROWS ≤ 4`* is the highest-leverage decode path.

### 5.2 Three-Shot Progression & Short-Conv-Exact Speculative Tree

- **Shot 1 (`a420e0cc` on `3559f66`, Adopted Into #1):** Stacked 0-ULP fused prefill `outputGate`, 2-step least-squares `aff-Q4` tiled DSpark `gateUp` (`gu4`), exact `p_1 < T_2` GPU Markov step-1 early-exit, direct `sdpaPart` loads, and CBv2 fast paths (`skipDoubleSubmit`, zero-copy `asStrided`, `donationPlaceholder`). Scored **1.720032** (`0` mismatches; beat `e09c21d` on Pair 3: `8.7727` vs. `8.8156 ms/t`), missing promotion only because `e09c21d` moved head mid-run. Upstream #1 `5e3df56` (`f92c0ad3`, **1.757410**) adopted four of our Shot 1 mechanisms (`gu4`, `skipDoubleSubmit`, `asStrided`, `donationPlaceholder`) for **+1.47%** on M5 Max.
- **Shot 2 (`5ad0e0de` on `b3debaa`, NAX Prefill Lesson):** Implemented register-direct zero-TG NAX MoE prefill (`gemmDirectKernel`, 88–89 GPRs, `0 B` spill) + coalesced `BK=32` dense GEMM + `BT=32` combine/conv. Official M5 Max validated **0 mismatches** and bit-matched decode (`8.3520` vs. `8.3508 ms/t`), but prefill regressed **+17.6%** (`312.02` vs. `265.27 µs/t`). *Root cause:* on M5 Max NAX, TG-shared BF16 weight tiles (`c1k64P8Tile`) let `W_M = 2` row-simdgroups reuse dequantized weights instead of duplicating loads, dequantization, and inner-loop shuffles per SG. Track B prefill was immediately dropped.
- **Shot 3 / Wall 2B v1 & v2 (`f557cbd5`, 4-Node Short-Conv-Exact Speculative Tree):** Wall 2B v1 (`5acc180`, topology `[root, A1, A2, B1]`) achieved **1,024/1,024** exact greedy parity (`8/8` prompts, `cm=0`) on its first run and lifted mean `tok/round` by **+15.2%** (`2.152→2.478`). Wall 2B v2 (`41bb0d1`, reordered `[0=root, 1=A1, 2=B1, 3=A2]`) preserves `q_1 = q_0 + 1` on Tile `g = 1`, enables `liveRows=3` dead-`A2` skipping when `cumP_2 < T_2` (`0.35`), uses Bayes-optimal Step-1 branching (`p_B1 ≥ 0.60 · cumP_2 ∧ p_B1 ≥ 0.15`), adds 4-outcome zero-bubble GPU post-verify speculation (`specPreambleMixAll4Kernel`), and batches 48-layer KV compaction into 2 launches (`< 10 µs`). Verified **201/201** live Metal GPU 0-ULP tests (**0 / 12,425,047** bit mismatches), **68/68** `applegpu_g17s` compilations (**0 B** spill), **1,024/1,024** exact greedy parity (`8/8` prompts, `cm=0`), **+15.33% tok/round** (`2.205→2.543`, **-56** rounds: `474→418`), and **-5.54%** ALL-8 decode latency (`10.250→9.682 ms/t`; NR5 `-5.89%`, LB3 `-4.70%`); submitted live as `f557cbd5`.

### 5.3 Five High-Value Negative Learnings Caught Before/At Ship

1. **`16-TG` Shared-RW Routers (`f9b0e76`):** Passed `65/65` live GPU 0-ULP tests (`0/1.57M` mismatches), yet cold-SLC `MTLCommandBuffer` proved **+13.8–33.6% slower** (`+0.090 ms/rd` at `ROWS=3`, `+0.192 ms/rd` at `ROWS=4`) because 16 TGs under-occupy 40 GPU cores while stock 48-TG routers already hit SLC on the 590 KB router weights.
2. **Rolled `≤63-GPR` `NVFP4Scales5`:** Cut GPRs `61/59→52/53` (`80→63` at `ROWS=8`), yet regressed **+8.4–38%** (`+0.703 ms/rd` at `ROWS=3`, `+5.572 ms/rd` at `ROWS=8`) by breaking AGX dual-issue load+FMA ILP.
3. **Host-Side Adaptive `k` Bouncing:** Regressed decode to `14.36 ms/t` due to mid-decode Metal JIT across 7 shapes and lost post-verify speculation.
4. **Blind `n = 3` Prompt Lookup:** Cost `-5.27%` `tok/rd` on non-repeating prompts and `+243 µs/t` on Pair 3 vs. Shot 1.
5. **48 GB Local Swap Distortion:** Back-to-back runs on a 48 GB M4 Max trigger macOS unified-memory swap compression (inflating decode `13–17 ms/t`), proving why isolated `MTLCommandBuffer` timings and deterministic `tok/rd` must gate every change.

---

## 6. Noteworthy, Near-#1 & Unpublished Results

A major strength of a fail-closed research factory is tracking high-value results that were *not* externally published—either because a leaderboard moved mid-rebase, an upstream maintainer PR awaits approval, or a strict statistical gate honestly held a promising directional result at `Mixed`. Table 3 catalogs our most noteworthy published, near-#1, and unpublished artifacts.

### Table 3: Most Noteworthy, Near-#1, and Unpublished Results Across Yukon, VRC, and Techtree Campaigns

| Artifact / Run | Status | Measured Result (Verified Receipt) | Why Unpublished / Strategic Value |
| --- | --- | --- | --- |
| **Yukon `exp/lane1-kernels`** (`5852e88` on `2aaf860`) | Unpublished (superseded) | **+7.19% local composite:** prefill **-24.9%** (`970→728.6 ms`), decode **-2.40%** (`10.172→9.928 ms/t`) via winning-TG-only `seq_cst` fence (`-0.102 ms`), `MIXDOWN_OUTS=32`, `128×128` L2-swizzled NAX tile | Leaderboard moved past `2aaf860` during rebase; fence & prefill findings directly inform current frontier work. |
| **Yukon Shot 1** (`a420e0cc` on `3559f66`) | Near-#1 (`-1.96%`); **Adopted in #1** | Official M5 Max **1.720032** (0 mismatches; Pair 3 **8.7727 vs. 8.8156 ms/t** vs `e09c21d`); 4 techniques (`gu4`, `skipDoubleSubmit`, `asStrided`, `donationPlaceholder`) adopted into #1 `5e3df56` | Contributed **+1.47%** to promoted #1 `5e3df56` (`1.757410`); validated DSpark Q4 & CBv2 zero-copy design on M5 Max. |
| **Yukon Wall 2B v1/v2** (`5acc180` / `41bb0d1`) | Submitted live (`f557cbd5`) | Short-Conv-Exact 4-node speculative tree: **1,024/1,024** exact parity, **+15.33% tok/rd** (`2.205→2.543`, -56 rds), **-5.54%** ALL-8 ms/t (`10.25→9.68`), **201/201** GPU 0-ULP (0/12.4M), **0 B** spill | First zero-bubble 4-outcome speculative tree inside `ROWS≤4` fast-path envelope; currently validating on M5 Max. |
| **VRC `adaptive_grip_circle_pro`** | Unpublished externally | **100% (4/4)** vs 0% held-out `ABBA` solve rate; **50.86 s** vs `83.85 s` mean lap; **0** wall hits; `2,564 B` `#![no_std]` WASM; **0.01 CU** on 3 parallel Colab VMs | Proves `ColabPool` + Harbor/OpenEnv + `uf` Tournament Runner generalizes to deterministic control engineering. |
| **4 Upstream Maintainer Skill PR Kits** | Held locally pending approval | `supabase-postgres` **+40.5 pp** (`p = 1.4e-12`), `vercel-composition` **+30.6 pp** (`p = 2.2e-8`), `react-best-practices` **+17.1 pp** (`p = 4.3e-3`), `cloudflare/agents-sdk` **+17.1 pp** (14B) & **100.0%** (111/111, Qwen4) | Complete unified diffs, regression disclosures, and offline `final_test.py` reproductions ready for upstream GitHub PRs. |
| **Small Specialists Beating 32B** (C2–C6, C11) | Sealed locally (not on HF Hub) | `Nemotron-4B` SQL **100.0%** (+57.7 pp vs +Skill, 6× leaner); `CloakShield-4B v2` **99.2%/100%** (0% FPR); `Qwen3-14B` `dependabot` **91.2%** (11.1× faster than 32B); `Qwen3-8B` Spider **72.2%** (+10 pp vs 32B-AWQ); M4 MLX 4-bit `Cloak-4B` **86.7%** (180 ms, 168 tok/s) | Demonstrates 3B–14B verified specialists decisively beating 8× larger frontier/thinking models at 1–3% of serving cost. |
| **Fail-Closed Directional Wins** (6B, C12 SQL, Halo) | Honestly held at `Mixed` / Draft | C11 `6B` Null-Space RLVR (`MATH-500 50→58%`, 0 frozen drift, `p = 0.345`); C12 `Qwen4-35B` surgical 248-tensor `rsLoRA` SQL (**72.8%**, +3.9 pp, ARC 98→100%, 0/16,353 frozen drift, `p = 0.259`); White Circle Halo 3-branch blueprint (`ft-*` + `opt-*`) | Upholds strict statistical honesty (never shipping underpowered wins as `Improved`) while proving zero-forgetting surgical climb mechanics. |

---

## 7. Limitations, Autopsies & Roadmap

1. **Dev-vs.-Scoring Hardware Asymmetry.** Local development on an Apple M4 Max (48 GB, non-NAX) cannot execute Metal 4.0 NAX kernels live and suffers unified-memory swap compression under concurrent builds or back-to-back benchmarks. Our mitigation—offline `applegpu_g17s` register/spill auditing, isolated `MTLCommandBuffer` cold-SLC microbenchmarks, macOS `vm_stat` pre-flight guards, and rapid official M5 Max validation loops—already prevented two severe regressions (`16-TG` routers, rolled `Sc5`) and immediately caught Shot 2's NAX TG-sharing gap.
2. **Tool-Parser & Prompt-Contract Fragility.** In Campaign 12, serving `Qwen4-35B-A3B-FP8` on `vLLM 0.35` with `--tool-call-parser qwen4` while prompting legacy XML `<tool_call>` tags stripped `~98%` of tool calls into empty strings (`0/19` `Repo2RLEnv` solves). Trajectory autopsy isolated this as an `environment_error` within minutes rather than misdiagnosing model quality, and commit `fdd1ec33` migrated the harness to native OpenAI `tools=[...]` schemas.
3. **Statistical Power on Small Held-Out Suites.** Both VRC's initial 2-track held-out `ABBA` (`p_CMH = 0.066`, despite `4/4` vs. `0/4` and 100% bootstrap positivity) and C11/C12 weight climbs (`N = 50–60`) show that small cluster counts limit two-sided CMH power even for large effect sizes. Expanding VRC to `≥ 12` held-out tracks and standardizing `N ≥ 100` cluster splits closes this gap cleanly.
4. **Near-Term Execution Roadmap.**
   - **Yukon `mlx.fast` (+20% Target):** Track official M5 Max per-pair telemetry from Shot 3 (`f557cbd5`, Wall 2B v2 `41bb0d1`), then layer a zero-cost CPU Suffix Automaton hybrid drafter and M5-native TG-shared MoE prefill refinements on top of the verified 4-node tree.
   - **Autonomous Goal-Driven Specialist Models (`model_goal`):** Execute the new `NeMo-DataDesigner` + `TRL`/`NeMo-RL` SFT→DPO→RLVR pipeline on `ColabPool` to autonomously curate data and train an open 9B writing specialist that beats Prose / Cadence-9B on blind human-preference and AI-detector benchmarks with reproducible leakage and regression audits.
   - **Upstream OSS & Commercial Pilot Scale-Up:** Open the four locally staged MIT/Apache Skill PR kits upon approval, deploy live 3-rail Base/Arc/Tempo promo intake, and scale toward the 5-paid / 3-adopted / 1-repeat commercial pilot milestone across all six Techtree lanes.

> **Summary Takeaway.** Across 12 campaigns, VRC, and Yukon `mlx.fast`, the single largest multiplier is not ad-hoc cleverness—it is *fail-closed verification discipline*: sealed offline verifiers, multi-repeat paired testing, isolated GPU profiling, persistent dead-end memory, and parallel Colab compute offload that turns every failure autopsy into permanent compounding infrastructure.
