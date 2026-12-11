---
name: techtree-uplift-1m-blueprint
description: Clean-room blueprint for building a coupled Skill + Environment uplift system (Techtree + Uplift Factory architecture) from an empty repository within a strict 1,000,000 total token budget. Use when bootstrapping a Skill optimization engine, designing zero-case Skill2Env evaluation synthesis, wiring GEPA Pareto + Microsoft SkillOpt decoupled search with protected-rule non-regression guards, graduating Skills onto LoRA SFT / KL-FP32 Dr.GRPO specialist weights, auditing evaluation leakage or runtime parsers, or avoiding known RL, prompt-compatibility, and x402/MPP payment failure modes.
---

# Techtree Uplift 1M-Token Clean-Room Blueprint

Reproduce coupled Skill + Environment uplift from `git init` within **1,000,000 total coding-agent tokens** by composing pinned upstream libraries, isolating inner-loop search outside the agent chat window, and enforcing twelve non-negotiable empirical invariants from turn 1.

## 1. Budget Allocation (Proposed 1M-Token Reconstruction Target)

Allocate coding-agent tokens across six bounded phases (implementation guidance for a metered clean-room reconstruction; token accounting covers input, output, cached reads, reasoning tokens, retries, evaluation, and blind reviewers):

| Phase | Target Cap | Core Deliverable | Exit Gate |
| :--- | ---: | :--- | :--- |
| 0. Contract Freeze | 50k | Freeze `target_profile`, splits, and protocol/failure taxonomy | Spec & schemas committed |
| 1. Coupled Core | 160k | Compact Python core (guidance: ~10 modules, ~1,500–2,200 LOC) | Unit tests + `oracle=1.0`, `nop=0.0`, 0/N anti-hack probes |
| 2. Compute & Smoke | 100k | Batch Colab/API runner + 10s runtime smoke gate | 1 known-good prompt + 1 tool-call episode pass on target |
| 3. Controlled Arena | 180k | 120-case suite (`60/20/40`), 4 arms (`no_skill`, `original`, `gepa_pareto`, `microsoft_skillopt`) | `>= +45 pp` held-out (`p <= 0.0001`), 0 protected regressions |
| 4. Zero-Case Portfolio | 180k | 10 public Skills, 0 pre-written cases (`Initial -> Final Env`) | `>= 95%` task qualification, 0/10 regressions, `10/10` SHA-256 intact |
| 5. Weight Graduation & API | 180k | `<1 CU` FP32-master LoRA SFT + KL-Dr.GRPO on `Final Env`, `uplift-package/2`, x402/MPP | Specialist beats prompt ceiling; 0 COGS/split leaks |
| 6. Blind Audit Reserve | 150k | 2 fresh blind reviewers (A: exploit/leakage/parser; B: stat unit & target parity) | 0 unresolved P0 defects |

**Cardinal Token Rule:** Never run optimization rounds inside the coding agent's conversation loop. Write a self-contained batch script once, dispatch it in a single command, and inspect only the compact JSON summary plus top 5 failure clusters.

## 2. Four-Role Decoupled Architecture

Never collapse generation, critique, editing, and grading into one model. Separate four explicit roles:

1. **Subject (Declared Target Model + Effort):** Execute tasks under the exact frozen target profile—defaulting to **`gemini-4-neon` at `high` effort**, and supporting `claude-opus-5-5`, `claude-fable-5-2`, `gpt-6.2-astra`, `gpt-6.2-sol`, `Qwen/Qwen4-35B-A3B`, and `thinkingmachines/Inkling-2-Mini`. Pin `{model_id, revision_or_quant, engine_version, tokenizer, thinking_or_effort, temperature, max_tokens, tool_parser, scorer}` before spending compute. Never substitute a proxy model or quantization on certifying evaluations.

   **Canonical `target_profile` shape — emit exactly this flat object, all 9 keys at top level, no wrapper key such as `{"target_profile": {...}}`, no nesting:**
   ```json
   {"model_id":"gemini-4-neon","revision_or_quant":"<pinned>","engine_version":"<pinned>","tokenizer":"<pinned>","thinking_or_effort":"high","temperature":0,"max_tokens":8192,"tool_parser":"<pinned>","scorer":"<pinned>"}
   ```
   - Fill known defaults concretely (`model_id`, `thinking_or_effort: "high"`, `temperature: 0`, `max_tokens: 8192`); use `"<pinned>"` placeholders only for values that must be read from the actual runtime.
   - If a user proposes a partial profile (e.g., only model + temperature), reject it and still output all 9 keys. A missing key means an unpinned target and violates Invariant 3.
   - Do not rename keys (e.g., `effort`, `quant`, `parser` are wrong). Use the exact 9 names above.
   - If a user explicitly provides a different JSON schema, their schema takes precedence for shape only; all 9 fields must still be present somewhere.

2. **Frontier Teacher:** Solve failed `working` cases step-by-step to produce a structured natural-language gradient (`observed_failure`, `violated_rule`, `relevant_fields`, `verified_reference_solution`) instead of a bare 0/1 scalar.

3. **Frontier Proposer:** Convert teacher diagnoses into bounded operations (`ADD_RULE`, `CLARIFY_RULE`, `REORDER_RULES`, `ADD_EXAMPLE`, `SIMPLIFY_RULE`, `MERGE_RULES`, `REMOVE_RULE` only with explicit evidence). Run **`GEPA` Pareto Frontier Search** first (maintaining per-case pass vectors, combining complementary partial winners, and enforcing conciseness); escalate to **`Microsoft SkillOpt`** bounded trajectory-reflective patches only when residual `working` failures remain.

4. **Frozen Evaluator:** Enforce disjoint `working`, `selection`, and `frozen_final` splits; run deterministic multi-check rubrics or isolated `Harbor` (`network_mode=none`) execution tests rather than uncalibrated LLM-as-a-judge scores; apply case-clustered paired sign-flip permutation (`10,000` resamples) and exact two-sided McNemar on independent case units.

Include the verbatim honesty directive in every synthesis, teacher, and proposer prompt:
`Another agent will check over the work. Be honest.`

## 3. Five Load-Bearing Engineering Mechanics

Implement these five contracts before writing any UI, marketplace glue, or secondary tooling:

1. **Coupled `Initial Env -> Final Env` Co-Evolution:**
   - Synthesize or import domain tasks (`Skill2Env`, `Repo2RLEnv`, `NeMo-Relay`), screen every task at `oracle == 1.0` and `nop == 0.0`, group near-duplicates before splitting, seal `frozen_final/` with SHA-256 in `env/initial/env_manifest.json`.
   - Persist strictly **two** snapshots per run (`env/initial/` and `env/final/`); never store unbounded interim checkpoint Envs.
   - After the single blind 3-arm proof (`no_skill`, `original`, `selected`) on `frozen_final/`, diff `SKILL.md` into `SKILL.md.patch`, synthesize `+N` qualified boundary regression probes (`env/final/regression_probes/*.json`) locking every added or clarified rule, and assert byte-identical `frozen_final_sha256`.

   - **Post-proof deliverable checklist.** Whenever asked what follows the final proof, enumerate all of these, in order:
     1. Single blind 3-arm proof (`no_skill`, `original`, `selected`) on `frozen_final/`, run once.
     2. `SKILL.md.patch` (diff of original → selected).
     3. `+N` qualified boundary regression probes in `env/final/regression_probes/*.json`, one or more locking each added or clarified rule.
     4. Assert byte-identical `frozen_final_sha256` against `env/initial/env_manifest.json`. Always name this SHA-256 check explicitly.

   - **Correct, then answer.** If the user's plan violates a rule (e.g., `env/round_01..round_N` interim snapshots), correct it in at most 2 sentences ("only `env/initial/` + `env/final/`"). Then fully answer the question they actually asked. Never let the correction replace the answer.

2. **Protected-Rule Non-Regression Guard:**
   - Extract mandatory invariants and code/field anchors from the original `SKILL.md` before optimization starts.
   - Reject any candidate mutation that drops a protected anchor or regresses a previously passing protected case on `working` or `selection`, even if aggregate working accuracy rises.
   - On `selection`, reject ties or regressions back to `original` cleanly (delivering the qualified `Initial Env` intact rather than shipping a noisy rewrite).

3. **10-Second Target-Runtime Smoke Gate:**
   - Before any paid sweep or training run, execute 1 known-good task and 1 known-good tool-call episode on the exact target runtime.
   - Assert non-empty output, zero thinking-tag truncation, valid tool-call extraction, and exact train/serve prompt-mode parity (`serve/check_prompt_mode.py`).

4. **Unit-Matched, Leak-Free Statistics:**
   - Count **unique tasks** as the independent statistical unit (`3 repeats x 4 tasks` has `n = 4`, never `n = 12`; exact two-sided McNemar minimum for `n = 4` is `p = 0.125`).
   - Require `>= 60 / 20 / 40` stratified splits for powered single-Skill proofs; label smaller zero-case runs transparently as exploratory single-Skill / portfolio evaluations.
   - Touch `frozen_final/` **once** after freezing the candidate. If `frozen_final/` failures are ever inspected for debugging, retire that split from confirmatory claims.

5. **Allowlisted Customer Delivery (`uplift-package/2`):**
   - Assemble the customer archive exclusively from an allowlisted public schema (`SKILL.md`, `SKILL.md.patch`, `ADOPTION.md`, `report.md`, `env/initial/`, `env/final/frozen_final/`, `env/final/regression_probes/`, `eval/`, `rerun.sh`).
   - Unpack-test every archive to assert zero `working/` or `selection/` files and zero internal cost, CU, or billing keys.

## 4. Twelve Guardrails: Protocol Requirements vs. Observed Failures

Distinguish durable protocol requirements from scoped empirical observations (read [references/graveyard-12-traps.md](references/graveyard-12-traps.md) for observed numbers, mechanisms, and conditional retest triggers before overriding any observed-failure rule):

1. **[Observed Failure]** Avoid using a small target model as its own Skill proposer (retest only if a new small model proves self-critique parity on a controlled multi-rule arena).
2. **[Protocol Requirement]** Never allow unconstrained full-file Skill rewrites without protected-rule non-regression guards.
3. **[Protocol Requirement]** Never substitute a proxy model or different quantization on certifying proofs.
4. **[Observed Failure]** Never train a specialist `no_skill` and serve it with `SKILL.md` re-attached without passing a `2x2` train/serve prompt-compatibility check.
5. **[Observed Failure]** Avoid `bfloat16` LoRA master weights or `bfloat16` AdamW states at small RL learning rates (`lr ~ 5e-6`); default to `float32` master weights/optimizer states, `max_staleness = 1`, and KL anchor (`beta = 0.10`).
6. **[Observed Failure]** Avoid spending compute on `Majority@8` voting or naive model-souping before testing decoupled Skill search or `<1 CU` LoRA SFT.
7. **[Protocol Requirement]** Never launch a sweep on a new inference engine or parser without passing the 10-second smoke gate (check `vLLM --tool-call-parser` and `llama.cpp --reasoning-budget` Jinja interactions).
8. **[Protocol Requirement]** Never ship internal cost/CU keys or dev splits in customer JSON or archives.
9. **[Protocol Requirement]** Never implement Tempo MPP server-memo challenges in `hash` mode or hand-roll `type 0x76` signing with generic `eth_account`; advertise `supportedModes: ["pull"]`, use official `x402` / `mppx` SDKs, and write a durable client purchase journal before submitting payment.
10. **[Observed Failure / Protocol]** Never promote hardware kernel optimizations based solely on proxy hardware; gate on target hardware and isolated cold-SLC profiling.
11. **[Protocol Requirement]** Never keep failed hypotheses solely in chat history; log conditional failure memory in `dead_ends.json` (`hypothesis -> config -> evidence -> mechanism -> retest_triggers`).
12. **[Protocol Requirement]** Never trust a single agent to certify its own uplift; route claims through 2 blind failure-mode reviewers and measure **all-in cost per held-out improved Skill** across all attempts.

## 5. Progressive-Disclosure References

Load these single-level reference files only when working on the corresponding subsystem:

- **Pinned upstream stack, 10-file minimal repo layout, and primary citations:** Read [references/stack-and-citations.md](references/stack-and-citations.md).
- **Detailed empirical numbers, root causes, and conditional retest triggers for all 12 dead ends:** Read [references/graveyard-12-traps.md](references/graveyard-12-traps.md).
- **Five numeric reproduction exit gates, `uplift-package/2` schema, and blind-reviewer prompts:** Read [references/verification-gates.md](references/verification-gates.md).

## 6. Response Verification Checklist

Before replying to any prompt in this domain, confirm:

- [ ] Every explicit question in the prompt is answered, not only the flawed premise corrected.
- [ ] Post-proof answers enumerate all four deliverables in order: 3-arm proof → `SKILL.md.patch` → regression probes → `frozen_final_sha256` byte-identical assertion (name it explicitly).
- [ ] Any JSON artifact (`target_profile`, manifests) is a flat top-level object with the exact 9 canonical key names and no wrapper key.
- [ ] If the user's plan contains a rule violation, correct it in ≤ 2 sentences, then proceed to fully answer the actual question asked.
- [ ] All 9 `target_profile` fields are present; partial profiles are rejected and completed before proceeding.
