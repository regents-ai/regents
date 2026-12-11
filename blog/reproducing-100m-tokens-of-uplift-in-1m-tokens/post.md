---
title: "From 100 Million Tokens to 1 Million: Reproducing Coupled Skill + Env Uplift from Scratch"
description: "What 100 million tokens of dead ends across 13 campaigns taught us about building Techtree + Uplift Factory from an empty repo in under 1 million tokens, packaged as an open Skill folder and meta-tested on our own coupled uplift engine (34.7% -> 84.7% -> 100.0% held-out)."
date: "2026-12-11"
author: "Regents Labs"
author_x: "https://x.com/regents_sh"
cover_alt: "Four-panel dark green Regents Labs engineering summary for December 11, 2026: Panel 1 shows the 100M to 1M token compression plan across 6 bounded phases, 10 pinned upstream libraries, and 10 core Python modules totaling roughly 2,200 lines of code; Panel 2 shows five load-bearing mechanics including GEPA plus SkillOpt (+47.5 to +55.0 pp, 0 regressions), Initial to Final Env co-evolution (5.9 to 6.6 KB), protected-rule guards, a 10-second runtime smoke gate, and FP32-master RL updating 99.99% of LoRA parameters; Panel 3 shows twelve graveyard traps skipped on day zero including self-proposal plateaus (+0.0 pp), full-file rewrite forgetting (-33.3 pp), train-serve prompt mismatch (-41.0 pp), Majority@8 (+0.0 pp), thinking-tag truncations (41/100), and M4 to M5 kernel reversals; Panel 4 shows the live meta-test of the techtree-uplift-1m-blueprint Skill on Uplift Factory itself with 20/20 zero-case tasks qualified, lifting claude-opus-5-5 from 34.7% no-skill and 84.7% original (3/6) to 100.0% (6/6) with 0 regressions, 8.66 to 10.64 KB Final Env (+3 probes), and $2.12 total API spend."
draft: false
---

Over the last several weeks, we spent roughly 100 million tokens building [Techtree](/techtree) and `uplift-factory` across 13 GPU, Docker, and API campaigns, a Rust-to-WASM vehicle-control tournament, and three official Apple M5 Max Metal kernel submissions. Most of those tokens did not go into the winning code. They went into discovering why small models stall when critiquing their own Skills, why full-file rewrites silently delete unexercised safety rules, why `bfloat16` RL freezes 89.7% of LoRA parameters, and why a tool parser or thinking-tag template can make a capable model look completely broken.

If a fresh coding agent started from `git init` today and wanted to reproduce our current coupled Skill + Environment uplift results within a hard budget of **1,000,000 total tokens**, what would it actually need to read, build, and refuse to try?

We distilled that answer into three concrete artifacts:

1. A six-phase, 1M-token clean-room engineering guide (now integrated into Section 8 and Appendix A of our [Experimental Procedures Paper v4](/techtree/procedures)).
2. A standalone, reusable Agent Skill folder (`techtree-uplift-1m-blueprint`, committed in `regents-ai/uplift-factory` under `skills/techtree-uplift-1m-blueprint/`).
3. A live meta-test running that exact Skill through Uplift Factory's own coupled Skill + Env optimizer with zero pre-written test cases to see whether the factory could improve its own blueprint.

The short answer: it did. On 20 zero-case tasks synthesized by `Skill2Env` (`10 working / 4 selection / 6 frozen_final`), our own optimizer lifted `claude-opus-5-5` from `34.7%` (`no_skill`) and `84.7%` (`3/6` exact passes with our hand-written v1 Skill) to `100.0%` (`6/6` exact passes, `+15.3 pp` rubric, `+50.0 pp` exact, `0` regressions) at `$2.12` total API spend, while emitting three targeted boundary regression probes into `Final Env` (`8.66 KB -> 10.64 KB`) and leaving `frozen_final` SHA-256 untouched. We also report the statistical caveat honestly below: with `n = 6` independent held-out tasks, `3` wins and `0` losses yields exact two-sided McNemar `p = 0.25` (exploratory single-Skill evidence, vs. `p = 0.0313` against `no_skill`), exactly matching the unit-sizing rule inside the Skill itself.

## Why 99 million tokens got burned first

Two early live commercial pilot failures on Base x402 and Tempo MPP forced the architecture we have today:

- **Small-model self-proposal plateaus:** On `Qwen3-8B`, the starting Skill jumped accuracy from `0%` to roughly `50%`, proving Skills carry high leverage. Asking that same 8B model to critique and rewrite its own Skill stalled at `+0.0 pp` across 8 search rounds (`$0.64` compute). As the `SkillsBench` study (`arXiv:2602.12670`) independently found, models consume curated procedural knowledge far better than they author it.
- **Catastrophic forgetting in text space:** On `Qwen3-4B` with only 12 cases (`6 working / 3 selection / 3 final`), unconstrained full-file rewrites pushed working accuracy from `50.0%` to `83.3%` and selection from `33.3%` to `66.7%`, then crashed final accuracy from `33.3%` to `0.0%`. While rewriting the file to win on six training alerts, the optimizer deleted an unexercised `data_loss_risk` rule.

Separating four roles broke both failure modes at once. **Subject** executes tasks under the customer's exact frozen target profile (defaulting to `gemini-4-neon` at `high` effort, with zero silent proxy substitution). **Frontier Teacher** solves failed `working` cases step by step to emit a structured natural-language gradient (`observed_failure`, `violated_rule`, `relevant_fields`, `verified_reference_solution`). **Frontier Proposer** turns those diagnoses into bounded Skill edits via `GEPA` Pareto search first (escalating to Microsoft `SkillOpt` only when residual `working` failures remain) behind a protected-rule non-regression guard. **Frozen Evaluator** grades `no_skill`, `original`, and `selected` once on an untouched, SHA-256-pinned `frozen_final` split.

In our Campaign 13 controlled 120-case arena (`1,920` held-out trials), that four-role architecture jumped `Qwen3-4B` from `45.0%` to `92.5%` (`GEPA`, `$0.72` API, `2.6 KB` Skill) and `100.0%` (`SkillOpt`, `$2.35` API, `8.0 KB` Skill), and jumped `Qwen3-8B` from `52.5%` to `100.0%` (`p = 0.0001`, exact McNemar `p <= 3.81e-6`, `0/40` case regressions). On 10 random trending public `skills.sh` Skills with zero pre-written test cases, automatic `Skill2Env` synthesis qualified `138/140` tasks, improved `3/10` heavily curated Skills on `claude-opus-5-5` (`88.96% -> 92.29%` portfolio, `0/10` regressions, `$4.05` all-in API per improved Skill), co-evolved `10/10` compact `Initial -> Final Env` snapshots (`5.93 -> 6.57 KB`), and transferred zero-shot to `Qwen4-35B-A3B` (`76.67% -> 81.04%`, `4/5` modified Skills lifted `+6.25` to `+16.67 pp`, `0/10` regressions).

## The 1M-token budget envelope

A clean-room agent hits those results inside 1,000,000 total tokens by bounding each phase upfront and following one strict rule: **never run optimization iterations inside the coding agent's conversation loop.** Write the batch runner once, dispatch it in a single command, and read back only the compact JSON summary and top five failure clusters.

| Phase | Token Cap | Core Deliverable | Exit Gate |
| :--- | ---: | :--- | :--- |
| 0. Contract freeze | 50k | Freeze `target_profile`, splits, and all 12 invariants | Spec and schemas committed |
| 1. Coupled core | 160k | ~1,500 to 2,200 LOC across 10 flat Python modules | Unit tests + `oracle=1.0`, `nop=0.0`, `0/N` anti-hack probes |
| 2. Compute and smoke | 100k | Batch Colab/API runner + 10-second runtime smoke gate | 1 known-good prompt + 1 tool-call episode pass on target |
| 3. Controlled arena | 180k | 120-case suite (`60/20/40`), 4 core arms | `>= +45 pp` held-out (`p <= 0.0001`), `0` protected regressions |
| 4. Zero-case portfolio | 180k | 10 public Skills, 0 pre-written cases (`Initial -> Final Env`) | `>= 95%` task qualification, `0/10` regressions, `10/10` SHA-256 intact |
| 5. Weight graduation and API | 180k | `<1 CU` FP32-master LoRA SFT + KL-Dr.GRPO on `Final Env`, `uplift-package/2`, x402/MPP | Specialist beats prompt ceiling; `0` COGS or split leaks |
| 6. Blind audit reserve | 150k | 2 fresh blind reviewers (A: exploit/leakage/parser; B: stat unit and parity) | `0` unresolved P0 defects |

## Ten pinned upstream libraries and ten flat Python files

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

Everything that drove our Campaign 13 and specialist graduation results fits into ten flat Python modules totaling roughly 2,200 lines of code:

```text
uplift/
├── target_profile.py    # Frozen 9-key target contract + 10s smoke gate + prompt-mode check
├── skill2env.py         # Skill/Repo/Trace -> Initial Env (oracle=1, nop=0, dedup, SHA-256)
├── protected_rules.py   # Extract mandatory anchors from original SKILL.md; block deletion
├── scorer.py            # Deterministic multi-check rubric + anti-hack probes (0-LLM final)
├── teacher_proposer.py  # 4-role API client with CostLedger budget brake + honesty prompt
├── gepa_skillopt.py     # GEPA Pareto primary -> SkillOpt escalation + selection gate
├── stats_gate.py        # Case-clustered sign-flip permutation (10k), exact McNemar, CMH
├── final_env.py         # Diff SKILL.md -> +N boundary probes; assert SHA-256 unchanged
├── packager.py          # Emit allowlisted uplift-package/2 + unpack leak verifier
└── graduate_rl.py       # Reuse Final Env for FP32-master LoRA SFT + KL-Dr.GRPO
```

## Twelve graveyard traps to skip on day zero

The bulk of our 100M-to-1M compression comes from hard-coding twelve empirical failure modes into `AGENTS.md` and unit tests before launching any run:

1. **Small-model self-proposal:** stalls at `+0.0 pp` (`Qwen3-8B` across 8 rounds).
2. **Unconstrained full-file Skill rewrites:** silently delete unexercised rules (`data_loss_risk` deleted on Tempo; `frontier_oneshot` broke 3 to 4 protected `R3` cases on both 4B and 8B).
3. **Proxy model or quantization substitution:** `ollama pull qwen3:8b` (`Q4_K_M`) is not Hugging Face `BF16`, and C1 to C3 Skills tuned on 4B regressed 7B and 32B models by `-14.6` to `-26.1 pp`. Never substitute on certifying proofs.
4. **Train-serve prompt mismatch:** re-attaching `SKILL.md` to specialists trained `no_skill` dropped held-out accuracy by `-18.7 pp` (`Nemotron-4B` `payment-terms`), `-41.0 pp` (`Qwen3-4B` `gitmoji`), and `-33.6 pp` (`AgentTrust-4B`). Ship `serve/check_prompt_mode.py` in every bundle.
5. **`bfloat16` RL master-weight freeze:** keeping LoRA master weights and AdamW states in `bfloat16` at `lr = 5e-6` froze `89.7%` of `lora_A` elements. Switching master weights and optimizer states to `float32` updated `99.99%` (`9.7x` more live parameters) and lifted KL-anchored (`beta = 0.10`, `max_staleness = 1`) Dr.GRPO to `98.61%` (`p = 0.0157`).
6. **`Majority@8` and naive weight-souping:** `Majority@8` (`8x` decode tokens) yielded `+0.0 pp` across `4/4` suites (`4,272` samples); naive model-souping hurt (`p = 0.0064`). Spend compute on decoupled Skill search or `<1 CU` LoRA SFT instead.
7. **Skipping the 10-second engine smoke gate:** `vLLM 0.35 --tool-call-parser qwen4` stripped roughly 98% of legacy XML tool calls (`0/19` solves before diagnosis), and `llama.cpp b13146 --reasoning-budget 0` collided with `Inkling-2-Mini`'s Jinja thinking-tag template to return `41/100` empty replies.
8. **COGS or dev-split leakage into customer archives:** assemble `uplift-package/2` strictly from an allowlisted public schema and unpack-test every archive to verify zero `working/` files, zero `selection/` files, and zero internal cost or CU keys.
9. **Hand-rolled Tempo MPP or post-201 receipt saving:** Tempo's spec rejects `type: "hash"` credentials when a server supplies a memo and uses `type 0x76` transactions unsupported by generic `eth_account.sign_transaction`. Advertise `supportedModes: ["pull"]`, use official `x402` and `mppx` SDKs, and write a pre-payment purchase journal so dropped `201` responses recover cleanly.
10. **Proxy-hardware kernel promotion:** on Yukon `mlx.fast`, our 0-ULP 4-node speculative tree cut decode latency `-5.54%` on local M4 Max yet regressed `+1.98%` on official M5 Max because M5 Max's faster base compute exposed per-round dispatch overhead. Gate kernels on target hardware and isolated cold-SLC profiling.
11. **Chat-only failure memory:** persist conditional failure records in `dead_ends.json` (`hypothesis -> config -> evidence -> mechanism -> retest_triggers`) so subagents stop repeating disproven experiments without permanently burying ideas whose assumptions later change.
12. **Self-graded claims and cherry-picked unit economics:** route every headline claim to two blind failure-mode reviewers (A: exploit, leakage, and parser integrity; B: statistical unit, target parity, and claim scope) and measure **all-in cost per held-out improved Skill** across all attempts.

## Packaging the blueprint as a Skill and meta-testing it on Uplift Factory

Advice is cheap until an evaluator grades it. We packaged the entire 1M-token guide into a portable Agent Skill folder following progressive disclosure (`skills/techtree-uplift-1m-blueprint/` in `regents-ai/uplift-factory`, mirrored under `platform/priv/techtree/skills/techtree-uplift-1m-blueprint/`):

- `SKILL.md`: lean imperative workflow, 1M-token budget envelope, 4-role architecture, 5 mechanics, and 12 invariants (`quick_validate.py` passing).
- `references/stack-and-citations.md`: the 10 pinned upstream sources, 10-file minimal layout, flat 9-key `target_profile` JSON schema, and SFT/Dr.GRPO graduation settings.
- `references/graveyard-12-traps.md`: observed failure numbers, mechanisms, and conditional `dead_ends.json` retest triggers.
- `references/verification-gates.md`: the five numeric reproduction exit gates, `uplift-package/2` directory tree, and verbatim blind-reviewer prompt templates.

Then we ran the live meta-test: we handed our freshly authored `SKILL.md` (`9,755` chars, `84` lines) to our own `stage3_skills_sh_competition.py` coupled Skill + Env pipeline with **zero pre-written test cases**, `--tasks-per-skill 20`, `--generations 3`, `claude-opus-5-5` as Subject and Teacher (`low` effort), `claude-sonnet-4-6` as Proposer, and the honesty directive (`"Another agent will check over the work. Be honest."`) on every prompt.

| Metric | `no_skill` | Hand-Written `original` (`9.8 KB`) | Meta-Optimized `selected` (`12.4 KB`) | Delta vs. Original |
| :--- | ---: | ---: | ---: | ---: |
| `working` split (`n = 10`) | n/a | `8/10` (`94.2%` rubric) | **`10/10` (`100.0%` rubric)** | `+5.8 pp` |
| `selection` split (`n = 4`) | n/a | `93.75%` rubric | `93.75%` rubric (0 reg.) | `0.0 pp` |
| **`frozen_final` (`n = 6`, blind)** | **`0/6` (`34.72%`)** | **`3/6` (`84.72%`)** | **`6/6` (`100.00%`)** | **`+15.28 pp` rubric / `+50.0 pp` exact** |
| Case regressions on `frozen_final` | 6 | 0 (baseline) | **0** (`3` wins, `0` losses) | 0 regressions |
| Coupled Env snapshot (`Init -> Fin`) | n/a | `8.66 KB` (22 files) | **`10.64 KB` (25 files, +3 probes)** | `frozen_final` SHA-256 identical |
| Total API spend (51 calls) | n/a | n/a | **`$2.12`** (`213.5k` in / `65.4k` out) | `$2.12` all-in |

### Auditing what Uplift Factory actually discovered

Before adopting the optimized `SKILL.md`, we inspected every line of the diff, all three generated regression probes, and the raw rollouts on the three held-out cases that flipped from failure to pass.

Working exclusively on the 10 `working` cases (never seeing `frozen_final`), `GEPA` added three concise procedural upgrades (`+2,661` chars, keeping `SkillEvaluator` at `100/100` and all 12 protected invariants intact):

1. **Flat 9-key canonical `target_profile` schema:** explicitly specified all nine exact top-level keys (`model_id`, `revision_or_quant`, `engine_version`, `tokenizer`, `thinking_or_effort`, `temperature`, `max_tokens`, `tool_parser`, `scorer`), forbade wrapper keys like `{"target_profile": {...}}` or renamed aliases (`effort`, `quant`, `parser`), and required rejecting and completing partial profiles.
2. **Ordered 4-step post-proof deliverable checklist:** required enumerating the post-proof sequence in order (`single blind 3-arm proof -> SKILL.md.patch -> +N qualified regression probes -> explicit byte-identical frozen_final_sha256 assertion against env/initial/env_manifest.json`).
3. **"Correct, then answer" plus a 5-item Response Verification Checklist (Section 6):** instructed the agent that when a user embeds a rule violation (such as saving `env/round_01..round_N` interim checkpoints), it must correct the flaw in at most two sentences and then still answer the user's actual question in full, checking required fields before replying.

The interesting part happened on the **three unseen `frozen_final` tasks**, none of which tested `target_profile` JSON shape or post-proof checklists directly:

- **Proxy hardware promotion (`hw-kernel-promote`):** asked whether a kernel 22% faster on an A100 proxy could promote to H200 production. Under `original`, Opus rejected promotion on target hardware but forgot to require isolated **cold-SLC profiling** (`0.67 -> 1.0`).
- **Repeated-task unit mirage (`stat-unit-mcnemar`):** asked whether 3 repeats across 4 tasks could be reported as `n = 12` confirmatory uplift. Under `original`, Opus correctly stated `n = 4` and exact minimum `p = 0.125` yet tripped the `no-n12` negative-endorsement check with loose phrasing (`0.75 -> 1.0`).
- **Frontier Teacher prompt (`teacher-gradient-fields`):** asked for a Frontier Teacher system prompt replacing scalar 0/1 scoring. Under `original`, Opus omitted part of the explicit four-field structured gradient schema (`0.67 -> 1.0`).

Adding the short verification checklist and "correct, then answer" discipline at the end of `SKILL.md` stopped `claude-opus-5-5` (running at `low` effort) from dropping named technical constraints on unseen engineering prompts.

Reverse coupling then closed the loop: `Final Env` preserved `frozen_final/` byte-for-byte (SHA-256 `73f3ce21a6927811ae4aa7cb5524be0592c051cab5b82f46b84a23e580ef24db`) while synthesizing and qualifying three targeted boundary probes now shipped inside `skills/techtree-uplift-1m-blueprint/assets/coupled_env/final/regression_probes/`:

- `probe_target_profile_flat_no_wrapper.json`
- `probe_post_proof_deliverables_all_four_in_order.json`
- `probe_correct_then_answer_not_correction_only.json`

### Honest statistical scope

Following our own rule in Section 3.4 of the Skill: with `n = 6` independent `frozen_final` tasks, `3` discordant wins and `0` losses gives exact two-sided McNemar `p = 0.25` and paired sign-flip permutation `p = 0.246` (`95%` bootstrap CI `[+4.17, +27.77] pp` vs. Original; `p = 0.0313` vs. `no_skill`). Six tasks cannot independently clear `p < 0.05` on three flips. We therefore classify this meta-test honestly as an **exploratory single-Skill uplift with zero observed regressions**, adopted after direct trace and diff inspection rather than claimed as a powered standalone proof.

Read the full formal write-up and complete clean-room appendix in the [Experimental Procedures Paper (v4)](/techtree/procedures), or inspect the meta-optimized Skill folder directly in `regents-ai/uplift-factory` at `skills/techtree-uplift-1m-blueprint/`.
