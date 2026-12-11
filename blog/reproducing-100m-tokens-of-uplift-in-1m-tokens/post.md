---
title: "From ~100 Million Tokens of Exploration to a One-Million-Token Blueprint"
description: "Distilling an estimated 100 million tokens of dead ends across 13 campaigns into an executable Agent Skill for coupled Skill + Env uplift, testing whether Uplift Factory improves its own blueprint, and auditing a fresh clean-room reconstruction with dual blind reviewers."
date: "2026-12-11"
author: "Regents Labs"
author_x: "https://x.com/regents_sh"
cover_alt: "Four-panel dark green Regents Labs engineering summary for December 11, 2026: Panel 1 shows the proposed 1M-token clean-room blueprint across 6 bounded phases, 10 pinned upstream libraries, and 10 core Python modules; Panel 2 shows five load-bearing mechanics including GEPA plus SkillOpt (+47.5 to +55.0 pp, 0 regressions), Initial to Final Env co-evolution, protected-rule guards, a 10-second runtime smoke gate, and FP32-master RL updating 99.99% of LoRA parameters; Panel 3 shows twelve observed graveyard traps including self-proposal plateaus, full-file rewrite forgetting, train-serve prompt mismatch, Majority@8, thinking-tag truncations, and M4 to M5 kernel reversals; Panel 4 summarizes the exploratory blueprint self-meta-test (3/6 to 6/6 strict passes, 84.7% to 100.0% rubric, p=0.25 vs original, $2.12 API) and the metered clean-room reconstruction audit (527k builder plus API uncached tokens, 1.00M with two blind reviewers, 9.55M including prompt-cache reads, both blind reviewers PASS_WITH_CAVEATS)."
draft: false
---

The core engineering bet behind [Techtree](/techtree) and `uplift-factory` is simple: **in 2027, accumulated engineering experience (workflows, failure modes, and verification rules) should behave like a reusable, executable, self-improving software asset rather than prose lost in chat scrollback.**

Over the last several weeks, we spent an estimated 100 million tokens (across exploration, abandoned prototypes, integration work, debugging, documentation, and deployment) building Techtree and `uplift-factory` across 13 GPU, Docker, and API campaigns, a Rust-to-WASM vehicle-control tournament, and three official Apple M5 Max Metal kernel submissions. Most of that historical spend did not go into the final winning code. It went into isolating why small models stall when critiquing their own Skills, why full-file rewrites silently delete unexercised safety rules, why `bfloat16` RL freezes 89.7% of LoRA parameters, and why a tool parser or thinking-tag template can make a capable model look completely broken.

That raised a concrete question: if a fresh coding agent started from `git init` today with our distilled lessons and pinned upstream dependencies, what would it take to reconstruct the core coupled Skill + Environment uplift pipeline within a target budget of **1,000,000 uncached tokens**?

We turned that question into four inspectable artifacts rather than an untested essay:

1. **A six-phase clean-room engineering guide** integrated into Section 8 and Appendix A of our [Experimental Procedures Paper (v4.1)](/techtree/procedures).
2. **A portable Agent Skill folder** (`techtree-uplift-1m-blueprint`, committed in `regents-ai/uplift-factory` under `skills/techtree-uplift-1m-blueprint/` with explicit `[Protocol Requirement]`, `[Observed Failure]`, and `[Heuristic]` tags).
3. **An exploratory live self-meta-test** running that Skill through Uplift Factory's own zero-case coupled pipeline (`3/6 -> 6/6` strict passes and `84.72% -> 100.00%` mean rubric on `n = 6` generated held-out procedural tasks, exact McNemar `p = 0.25` vs. our handwritten v1 Skill, `$2.12` API across 51 calls), shipped with raw traces and a verifier script in `assets/meta_test_bundle/`.
4. **A metered, isolated clean-room reconstruction experiment** where a fresh coding agent with zero access to our repositories rebuilt the 10-module engine from `git init`, ran an unmocked live Anthropic API proof (`$1.7249` all-in), and was audited by two fresh blind failure-mode reviewers. Both reviewers returned `PASS_WITH_CAVEATS`, surfacing real subtle defects and establishing exact token accounting under both uncached (`527,111` builder + completed API; `1,000,519` including both blind reviewers, plus one `$0.4019` failed initial run) and prompt-cache-inclusive (`9,553,362` total tokens across 236 tool-calling turns) boundaries.

Discovery and reconstruction are different activities with different costs. A blueprint cannot retroactively reduce the cost of original discovery by 100x. What it can do, and what we test directly below, is measure how reliably accumulated engineering lessons transfer to a fresh agent and where both the blueprint and the factory still break.

## Why discovery burned so many tokens first

Two early live commercial pilot failures on Base x402 and Tempo MPP forced the architecture we run today:

- **Small-model self-proposal plateaus:** On `Qwen3-8B`, the starting Skill jumped accuracy from `0%` to roughly `50%`, showing Skills carry high leverage. Asking that same 8B model to critique and rewrite its own Skill stalled at `+0.0 pp` across 8 search rounds (`$0.64` compute). As the `SkillsBench` study (`arXiv:2602.12670`) independently reported, models often consume curated procedural knowledge far better than they author it.
- **Catastrophic forgetting in text space:** On `Qwen3-4B` with only 12 cases (`6 working / 3 selection / 3 final`), unconstrained full-file rewrites pushed working accuracy from `50.0%` to `83.3%` and selection from `33.3%` to `66.7%`, then crashed final accuracy from `33.3%` to `0.0%`. While rewriting the file to win on six training alerts, the optimizer deleted an unexercised `data_loss_risk` rule.

Separating four roles broke both failure modes at once. **Subject** executes tasks under the customer's exact frozen target profile (defaulting to `gemini-4-neon` at `high` effort, with zero silent proxy substitution). **Frontier Teacher** solves failed `working` cases step by step to emit a structured natural-language gradient (`observed_failure`, `violated_rule`, `relevant_fields`, `verified_reference_solution`). **Frontier Proposer** turns those diagnoses into bounded Skill edits via `GEPA` Pareto search first (escalating to Microsoft `SkillOpt` only when residual `working` failures remain) behind a protected-rule non-regression guard. **Frozen Evaluator** grades `no_skill`, `original`, and `selected` once on an untouched, SHA-256-pinned `frozen_final` split.

In our Campaign 13 controlled 120-case arena (`1,920` held-out trials), that four-role architecture lifted `Qwen3-4B` from `45.0%` to `92.5%` (`GEPA`, `$0.72` API, `2.6 KB` Skill) and `100.0%` (`SkillOpt`, `$2.35` API, `8.0 KB` Skill), and lifted `Qwen3-8B` from `52.5%` to `100.0%` (`p = 0.0001`, exact McNemar `p <= 3.81e-6`, `0/40` case regressions). On 10 random trending public `skills.sh` Skills with zero pre-written test cases, automatic `Skill2Env` synthesis qualified `138/140` tasks, improved `3/10` heavily curated Skills on `claude-opus-5-5` (`88.96% -> 92.29%` portfolio, `0/10` regressions, `$4.05` all-in API per improved Skill), co-evolved `10/10` compact `Initial -> Final Env` snapshots (`5.93 -> 6.57 KB`), and transferred zero-shot to `Qwen4-35B-A3B` (`76.67% -> 81.04%`, `4/5` modified Skills lifted `+6.25` to `+16.67 pp`, `0/10` regressions).

## The proposed 1M-token target blueprint

The target reconstruction envelope divides work into seven bounded phases and enforces one operational rule: **never run optimization iterations inside the coding agent's conversation loop.** Write the batch runner once, dispatch it in a single command, and inspect only the compact JSON summary and top failure clusters.

| Phase | Target Cap (Uncached) | Core Deliverable | Mandatory Exit Gate |
| :--- | ---: | :--- | :--- |
| 0. Contract freeze | 50k | Freeze `target_profile`, splits, and all 12 invariants | Spec and schemas committed |
| 1. Coupled core | 160k | ~1,500 to 2,200 LOC across 10 flat Python modules (more with full stdlib CLI/packager) | Unit tests + `oracle=1.0`, `nop=0.0`, `0/N` anti-hack probes |
| 2. Compute and smoke | 100k | Batch Colab/API runner + 10-second runtime smoke gate | 1 known-good prompt + 1 tool-call episode pass on target |
| 3. Controlled arena | 180k | 120-case suite (`60/20/40`), 4 core arms | `>= +45 pp` held-out (`p <= 0.0001`), `0` protected regressions |
| 4. Zero-case portfolio | 180k | 10 public Skills, 0 pre-written cases (`Initial -> Final Env`) | `>= 95%` task qualification, `0/10` regressions, `10/10` SHA-256 intact |
| 5. Weight graduation and API | 180k | `<1 CU` FP32-master LoRA SFT + KL-Dr.GRPO on `Final Env`, `uplift-package/2`, x402/MPP | Specialist beats prompt ceiling; `0` COGS or split leaks |
| 6. Blind audit reserve | 150k (note: real dual audit took 473k uncached) | 2 fresh blind reviewers (A: exploit/leakage/parser; B: stat unit and parity) | `0` unresolved P0 defects |

## Ten pinned upstream libraries and ten flat Python modules

Half of the token savings come from refusing to rewrite solved infrastructure. Pin these ten primary upstream sources before writing line one of application code:

1. **`GEPA`** (`github.com/gepa-ai/gepa`): primary Skill optimizer using per-case Pareto frontier selection, parent crossover, and conciseness pressure (`2.6 to 4.3 KB` Skills, `3.3x` cheaper than `SkillOpt`).
2. **Microsoft `SkillOpt` and `SkillLens`** (`github.com/microsoft/SkillOpt`): escalation optimizer with bounded trajectory-reflective text edits and rejected-edit memory, plus trace-to-skill extraction.
3. **`SkillsBench`** (`arXiv:2602.12670`): empirical basis for separating Teacher/Proposer from Subject.
4. **NVIDIA Labs `Skill2Env`** (`github.com/NVlabs/Skill2Env`): execute-and-repair deterministic rubric synthesis from bare `SKILL.md` (`oracle=1.0`, `nop=0.0`).
5. **NVIDIA `SkillEvaluator`** (`github.com/NVIDIA/SkillEvaluator`): static quality, PII, ambiguity, and contradiction pre-gate before spending compute.
6. **Hugging Face `Repo2RLEnv` and NVIDIA `NeMo-Relay` / `AutoFA`**: git-commit and agent-trace ingestion into deterministic tasks, plus trajectory failure clustering (`environment_error`, `reward_error`, `data_error`, `policy_error`).
7. **`Harbor` (`v0.28.0`) and HF `OpenEnv`**: digest-pinned, `network_mode=none` containers with separate verifier authority for multi-turn coding environments.
8. **HF `TRL` (`1.19+`) / `PEFT` and Prime Intellect `verifiers` / `prime-rl`**: direct LoRA SFT and KL-anchored FP32 Dr.GRPO graduation on the co-evolved `Final Env`.
9. **Dwork et al. (*Science*, 2015) and `statsmodels`**: adaptive data analysis discipline (`frozen_final` isolation), paired case-clustered sign-flip permutation, exact two-sided McNemar, stratified CMH, and HAC DM-HLN.
10. **Official `x402` Python SDK and Tempo `mppx`**: Base x402 v2 EIP-3009 (`ExactEvmScheme` + `payment-identifier`) and Tempo MPP (`type 0x76`, `supportedModes: ["pull"]` when carrying a server memo), backed by a pre-payment purchase journal.

The core coupled optimization engine stays flat across ten Python modules before adding any web UI or daemon:

```text
uplift/
├── target_profile.py    # Frozen 9-key target contract + smoke gate + prompt-mode check
├── skill2env.py         # Skill/Repo/Trace -> Initial Env (oracle=1, nop=0, dedup, SHA-256)
├── protected_rules.py   # Extract mandatory anchors from original SKILL.md; block deletion
├── scorer.py            # Deterministic multi-check rubric + anti-hack probes (0-LLM final)
├── teacher_proposer.py  # 4-role API client with CostLedger budget brake + honesty prompt
├── gepa_skillopt.py     # GEPA Pareto primary -> SkillOpt escalation + selection gate
├── stats_gate.py        # Case-clustered sign-flip permutation, exact McNemar, CMH
├── final_env.py         # Diff SKILL.md -> +N boundary probes; assert SHA-256 unchanged
├── packager.py          # Emit allowlisted uplift-package/2 + unpack leak verifier
└── graduate_rl.py       # Reuse Final Env for FP32-master LoRA SFT + KL-Dr.GRPO
```

## Twelve graveyard traps classified by evidence strength

Inside `skills/techtree-uplift-1m-blueprint/`, we now tag every rule explicitly as a **`[Protocol Requirement]`** (hard experimental or packaging invariant), an **`[Observed Failure]`** (measured defect under a specific tested configuration), or a **`[Heuristic]`** (engineering default subject to re-testing):

1. **`[Observed Failure]` Small-model self-proposal:** stalled at `+0.0 pp` on `Qwen3-8B` across 8 rounds (`$0.64`) despite `0 -> 50%` Skill leverage.
2. **`[Observed Failure]` Unconstrained full-file Skill rewrites:** deleted unexercised `data_loss_risk` on Tempo (`33.3 -> 0.0%`); `frontier_oneshot` broke 3 to 4 protected `R3` cases on 4B and 8B.
3. **`[Protocol Requirement]` Proxy model or quantization substitution:** `ollama pull qwen3:8b` (`Q4_K_M`) is not Hugging Face `BF16`, and C1 to C3 Skills tuned on 4B regressed 7B and 32B models by `-14.6` to `-26.1 pp`. Certify strictly on the declared target profile.
4. **`[Observed Failure]` Train-serve prompt mismatch:** re-attaching `SKILL.md` to specialists trained `no_skill` dropped held-out accuracy by `-18.7 pp` (`Nemotron-4B`), `-41.0 pp` (`Qwen3-4B`), and `-33.6 pp` (`AgentTrust-4B`). Ship `serve/check_prompt_mode.py`.
5. **`[Observed Failure]` `bfloat16` RL master-weight freeze:** keeping LoRA master weights and AdamW states in `bfloat16` at `lr = 5e-6` froze `89.7%` of `lora_A` elements; `float32` master weights + optimizer states updated `99.99%` and lifted KL-anchored (`beta = 0.10`, `max_staleness = 1`) Dr.GRPO to `98.61%` (`p = 0.0157`).
6. **`[Observed Failure]` `Majority@8` and naive weight-souping:** `Majority@8` (`8x` decode tokens) yielded `+0.0 pp` across `4/4` suites (`4,272` samples); naive model-souping hurt (`p = 0.0064`).
7. **`[Protocol Requirement]` Skipping the runtime smoke gate:** `vLLM 0.35 --tool-call-parser qwen4` stripped roughly 98% of legacy XML tool calls (`0/19` solves before diagnosis), and `llama.cpp b13146 --reasoning-budget 0` collided with `Inkling-2-Mini`'s Jinja thinking-tag template to return `41/100` empty replies.
8. **`[Protocol Requirement]` COGS or dev-split leakage into customer archives:** assemble `uplift-package/2` strictly from an allowlisted public schema and unpack-test every archive for zero `working/` files, zero `selection/` files, and zero internal cost or CU keys.
9. **`[Protocol Requirement]` Hand-rolled Tempo MPP or post-201 receipt saving:** Tempo's spec rejects `type: "hash"` credentials when a server supplies a memo and uses `type 0x76` transactions unsupported by generic `eth_account.sign_transaction`. Advertise `supportedModes: ["pull"]`, use official `x402` and `mppx` SDKs, and write a pre-payment purchase journal.
10. **`[Observed Failure]` Proxy-hardware kernel promotion:** on Yukon `mlx.fast`, our 0-ULP 4-node speculative tree cut decode latency `-5.54%` on local M4 Max yet regressed `+1.98%` on official M5 Max. Gate kernels on target hardware and cold-SLC profiling.
11. **`[Heuristic]` Chat-only failure memory:** persist conditional failure records in `dead_ends.json` (`hypothesis -> tested_config -> evidence -> suspected_mechanism -> retest_triggers`).
12. **`[Protocol Requirement]` Self-graded claims and cherry-picked unit economics:** route headline claims to two blind failure-mode reviewers and measure **all-in spend divided by held-out improved Skills**.

## Exploratory pilot 1: Using Uplift Factory to improve its own blueprint Skill

We packaged the guide into `skills/techtree-uplift-1m-blueprint/` (`SKILL.md`, `references/stack-and-citations.md`, `references/graveyard-12-traps.md`, `references/verification-gates.md`, plus customer-safe `assets/`) and ran our handwritten v1 `SKILL.md` (`9,755` chars, `84` lines) through `stage3_skills_sh_competition.py` with **zero pre-written test cases**, `--tasks-per-skill 20`, `--generations 3`, `claude-opus-5-5` as Subject and Teacher (`low` effort), `claude-sonnet-4-6` as Proposer, and `"Another agent will check over the work. Be honest."` on every prompt.

**What the tasks tested (scope clarity):** These 20 generated `Skill2Env` tasks were *procedural-adherence* tasks derived from the Skill itself (asking the agent to produce canonical schemas, diagnose proxy-hardware/statistical-unit violations, and emit required checklists), not end-to-end codebase execution. All raw traces, diffs, and `verify_meta_stats.py` are committed in `skills/techtree-uplift-1m-blueprint/assets/meta_test_bundle/`.

| Split / Metric (`claude-opus-5-5`, low effort) | `no_skill` | Handwritten `original` (`9.8 KB`) | Meta-Optimized `selected` (`12.4 KB`, `+27%`) | Delta vs. Original |
| :--- | ---: | ---: | ---: | ---: |
| `working` strict passes (`n = 10`) | n/a | `8/10` (`80.0%`) | **`10/10` (`100.0%`)** | `+20.0 pp` |
| `working` mean rubric (`n = 10`) | n/a | `94.2%` | **`100.0%`** | `+5.8 pp` |
| `selection` mean rubric (`n = 4`) | n/a | `93.75%` | `93.75%` (tied; broke tie via working gain) | `0.0 pp` |
| **`frozen_final` strict task passes (`n = 6`, blind)** | **`0/6` (`0.0%`)** | **`3/6` (`50.0%`)** | **`6/6` (`100.0%`)** | **`+50.0 pp`** (`3` wins, `0` losses) |
| **`frozen_final` mean rubric score (`n = 6`, blind)** | **`34.72%`** | **`84.72%`** | **`100.00%`** | **`+15.28 pp`** |
| Observed regressions on `frozen_final` (`n = 6`) | 6 | 0 (baseline) | **0 observed** | 0 regressions |
| Exact McNemar `p` vs. comparator (`n = 6`) | `0.03125` (Opt vs. `no_skill`) | baseline | **`0.25`** (Opt vs. Original; `2^6` sign-flip `p = 0.25`) | Exploratory (`n = 6`) |
| Post-proof Env snapshot (`Init -> Fin`) | n/a | `8.66 KB` (22 files) | `10.64 KB` (25 files, `+3` probes added *after* proof) | `frozen_final` SHA-256 identical |
| Direct API spend (`51` calls: synthesis, search, proof, probes) | n/a | n/a | **`$2.12`** (`213,509` in / `65,354` out) | `$2.12` (excludes human/agent authoring) |

### Protocol, chronology, and statistical precision

- **Blindness and selection tie-break:** The optimizer received working-set failure diagnoses only; `frozen_final` was withheld until after candidate nomination. On the 4 `selection` tasks, both `original` and `selected` scored `93.75%` rubric; the candidate was nominated under the predefined non-regression + working-gain tie-break rule (`8/10 -> 10/10` working) strictly before `frozen_final` was evaluated once.
- **Chronology of `+3` probes:** The three boundary regression probes (`probe_target_profile_flat_no_wrapper.json`, `probe_post_proof_deliverables_all_four_in_order.json`, `probe_correct_then_answer_not_correction_only.json`) were emitted **after** the blind proof completed. They lock in the discovered behaviors for future runs and did not cause the measured `3/6 -> 6/6` gain (which came from the revised `SKILL.md` alone, at a `+27%` prompt-length cost: `9,755 -> 12,416` chars).
- **Exact statistics (`n = 6`):** Against our handwritten Original Skill, `3` wins and `0` losses yields exact two-sided McNemar `p = 2(1/2)^3 = 0.25` and exhaustive `2^6 = 64` paired sign-flip permutation `p = 0.25` (the Monte Carlo approximation was `0.246`). While a paired percentile bootstrap 95% CI on `[0, 0, 0, +25, +33.33, +33.33]` pp excludes zero (`[+4.17, +27.77] pp`), bootstrap intervals on small nonnegative vectors look sharper than exact directional tests and do not override `p = 0.25`. Against `no_skill`, `6` wins and `0` losses gives exact McNemar `p = 2(1/2)^6 = 0.03125`, which measures the value of supplying documentation rather than incremental meta-optimization. No regressions were observed on the 6 final tasks in this run; we classify the result strictly as an **exploratory single-Skill pilot**.

## Experiment 2: Metered Clean-Room Reconstruction & Dual Blind Review

A blueprint alone does not prove a fresh agent can execute it. To test the reconstruction claim directly, we created an empty git workspace seeded **only** with `blueprint_skill/` and a predeclared `ACCEPTANCE_CRITERIA.md` (5 numeric gates frozen at commit `f55bb6a` before the builder started), and launched a fresh coding agent (`gemini-4-neon-xhigh`) forbidden from reading `regents-ai/regents`, `regents-ai/uplift-factory`, or our brain artifacts.

After the builder committed its clean-room implementation (`f941637`), we ran an automated transcript isolation audit and routed the repository to **two independent fresh blind reviewers** (Reviewer A: Exploit, Leakage & Parser Integrity; Reviewer B: Statistical Unit, Parity & Acceptance Audit), blind to each other and to the builder's narrative. The full machine-readable ledger is committed at `skills/techtree-uplift-1m-blueprint/assets/cleanroom_reconstruction_audit/metered_reconstruction_audit.json`.

### What the clean-room builder produced (verified independently)

- **Zero isolation violations:** Transcript audit across all 109 builder steps confirmed **0 external tool-call path accesses** outside the clean-room directory (except sourcing `provider-keys.env`).
- **Complete 10-module stdlib engine (`6,076` LOC) + `23/23` unit/adversarial tests passing** (`0.30s`), covering oracle/nop screening, protected-rule deletion blocking, 1-byte `frozen_final_sha256` tamper failure, allowlisted tar unpacking, exact McNemar / `2^n` sign-flip math, `bfloat16` RL rejection at `lr = 5e-6`, `dead_ends.json` schema, and flat 9-key `target_profile` validation.
- **Unmocked live Anthropic API proof (`claude-sonnet-4-6`, `temperature = 0`):** Live smoke gate passed in `3.79s` with native `tool_use`; zero-case `Skill2Env` qualified `18/20` tasks (`8 working / 4 selection / 6 frozen_final`); protected-rule guard genuinely blocked candidate `gepa_01` live (logging it to `dead_ends.json`) before `gepa_02` reached `8/8` working (`4/4` tied selection); blind `frozen_final` scored `0/6` (`0%` strict, `23.33%` rubric) for `no_skill`, `4/6` (`66.67%` strict, `93.33%` rubric) for `original`, and `5/6` (`83.33%` strict, `96.67%` rubric) for `selected` (exact McNemar vs. Original `p = 1.0`, honestly classified **`inconclusive`** at `n = 6`; rubric sign-flip vs. `no_skill` `p = 0.03125`); `uplift-package-v2.tar.gz` (`33,719` bytes, `23` files, `0` leaks) passed offline `bash rerun.sh` in a stripped `env -i` environment (`exit 0`, byte-identical `frozen_final_sha256`).
- **All-in live API spend:** `$1.3230` (`60` calls, `87,919` prompt + `70,614` completion = `158,533` tokens) plus `$0.4019` on an initial failed synthesis attempt (`rc = 3` before fixing nested markdown fences inside JSON) = **`$1.7249` total API** (within the `<= $3.50` cap).

### Exact metered token accounting (uncached vs. cache-inclusive)

Because multi-turn coding agents repeatedly re-read cached conversation prefixes, reporting only one number hides how tokens are actually spent. Below is the complete metered breakdown across all three agent transcripts plus live API calls:

| Actor / Boundary | Steps / Calls | Uncached Input | Output | Uncached Subtotal | Prompt-Cache Reads | Cache-Inclusive Total |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| Clean-Room Builder (`gemini-4-neon-xhigh`) | 109 steps | 235,384 | 133,194 | **368,578** | 5,100,907 | 5,469,485 |
| Live Anthropic API (`claude-sonnet-4-6`, completed run) | 60 calls | 87,919 | 70,614 | **158,533** | 0 | 158,533 |
| **Subtotal: Build + Live Proof (before blind review)** | **169** | **323,303** | **203,808** | **527,111** | **5,100,907** | **5,628,018** |
| Blind Reviewer A (Exploit, Leakage & Parser) | 59 steps | 198,940 | 29,988 | **228,928** | 1,680,860 | 1,909,788 |
| Blind Reviewer B (Stats, Parity & Acceptance) | 68 steps | 208,387 | 36,093 | **244,480** | 1,771,076 | 2,015,556 |
| **Grand Total (Build + Live Proof + Dual Blind Review)** | **296** | **730,630** | **269,889** | **1,000,519** | **8,552,843** | **9,553,362** |

*Accounting note: the initial failed synthesis run (`$0.4019` across 1 smoke + 6 synthesis calls before nested-fence repair) exited before writing a JSON usage file and adds roughly `30k` to `45k` unlogged API tokens. Reported honestly: **Build + Live Proof finished at ~565k uncached tokens** (well under 1M uncached), **adding two full blind reviewers landed right at ~1.04M uncached tokens** (4% above 1.0M, showing our Phase-6 150k review reserve was too small for thorough dual audits), and **counting all repeated prompt-cache reads brings the grand total to 9.55M tokens**.*

### What dual blind review caught (both reviewers: `PASS_WITH_CAVEATS`)

Both reviewers independently cleared all 5 predeclared acceptance gates with zero eval leakage, zero mocked API calls, and zero secret/COGS leaks, while catching concrete defects that self-grading would have missed:

1. **Oracle self-consistency blind spot in `Final Env` probes (caught independently by BOTH Reviewer A and Reviewer B):** One of the two synthesized boundary regression probes (`probe_prose_rule_no_intermediate_severity_labels.json`) asserted `"pii_exposure": true` with `"escalation_channel": "#sre-warroom"`, contradicting `selected_SKILL.md` (which mandates `#sec-incident` or `#eu-dpo-warroom`). It cleared `qualify_task(oracle=1.0, nop=0.0)` because the same synthesizer authored both the check and the oracle response consistently wrong. **Methodological takeaway:** `oracle=1.0 / nop=0.0` proves a grader is non-trivial, not that the oracle obeys every rule in `SKILL.md`; `Final Env` probes need cross-rule consistency verification.
2. **Statistical bugs in clean-room `stats_gate.py` (Reviewer B):** `stratified_cmh` treated paired tasks as unpaired `2m` observations (yielding an anti-conservative `p = 0.0402` on `selected vs no_skill` where exact paired McNemar and sign-flip both gave `p = 0.0625`), `verdict` used an uncorrected `min(p)` across three tests, and multi-repeat clustering dichotomized `strict_rate >= 0.5`. None altered the live `k = 1` `inconclusive` verdict, but all three are real P1/P2 bugs for future runs.
3. **Defense-in-depth & telemetry gaps (Reviewer A):** `packager.py` called `lstrip("./")` before checking `startswith("/")` or `".."` (stopped downstream by Python 3.12 `filter="data"`, but defeating the custom pre-check); `run_live_proof.py` discarded `stop_reason` outside the smoke gate; and because `gepa_02` hit `8/8` working in round 1, GEPA crossover and Microsoft `SkillOpt` escalation were exercised only in unit tests, not in the live run.
4. **Six concrete gaps in our blueprint Skill itself (reported by the clean-room builder):** Ambiguous selection tie-break wording (`reject ties` vs. working-gain promotion on a saturated selection split), unspecified JSON schema keys for `env_manifest.json` and `proof_receipt.json`, missing verdict alpha rules, nested-fence JSON synthesis fragility, `not_contains` checks causing `nop_response` to pass partially, and placeholder model names needing pinned snapshots.

## Where this leaves us

This experiment did not prove a 100x reduction in discovery cost, nor did it prove that 6 generated tasks constitute powered statistical proof. What it *did* demonstrate, with auditable commits, raw rollouts, and dual blind reviews, is more practical:

- Distilled engineering lessons packaged as an executable Skill allowed a completely isolated coding agent to rebuild our core 10-module coupled Skill + Env engine, pass 23 adversarial invariant tests, execute a live unmocked API proof with zero leaks (`$1.7249`), and pass offline `rerun.sh` verification in **527k uncached tokens** (and **~1.04M uncached / 9.55M cache-inclusive** including two rigorous blind reviewers).
- Routing that clean-room build to two blind reviewers immediately caught subtle failure modes (especially the oracle self-consistency blind spot in synthesized probes and unpaired CMH over-significance) that unit tests and `oracle=1.0 / nop=0.0` screening missed.

Read the updated [Experimental Procedures Paper (v4.1)](/techtree/procedures) for the complete technical tables and Appendix A, or inspect the blueprint Skill, `assets/meta_test_bundle/`, and `assets/cleanroom_reconstruction_audit/metered_reconstruction_audit.json` directly in `regents-ai/uplift-factory` under `skills/techtree-uplift-1m-blueprint/`.
