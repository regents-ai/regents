# The Graveyard: Twelve Failure Modes, Protocol Rules & Conditional Retest Triggers

Each entry is tagged by category so durable safety boundaries are never confused with model- or hardware-specific empirical observations:
- **`[Protocol Requirement]`** — protects evaluation validity, privacy, or payment safety; enforced by automated checks.
- **`[Observed Failure]`** — empirical failure tied to tested model, runtime, or hardware conditions; revisit when a listed retest trigger occurs.
- **`[Heuristic]`** — recommended default that can be overridden with controlled evidence.

## Contents
1. Skill Optimization & Transfer Traps (1–3)
2. Training, RL & Serving Traps (4–7)
3. Commerce, Hardware & Process Traps (8–12)
4. Conditional Failure Memory Schema (`dead_ends.json`)

---

## 1. Skill Optimization & Transfer Traps

1. **`[Observed Failure]` Small-Model Self-Proposal Plateau:** Asking `Qwen3-8B` to critique and rewrite its own Skill yielded `+0.0 pp` across 8 rounds (`$0.64`), even though the initial Skill had already lifted `0% -> ~50%`. *Mechanism:* Skill consumption is far easier than procedural synthesis. *Retest trigger:* A new small model demonstrates self-critique parity on a controlled 120-case arena.
2. **`[Protocol Requirement]` Catastrophic Forgetting in Text Space:** Unconstrained full-file rewrites on `Qwen3-4B` (12 cases: `6/3/3`) raised working (`50.0% -> 83.3%`) and selection (`33.3% -> 66.7%`) yet collapsed final (`33.3% -> 0.0%`) by deleting an unexercised `data_loss_risk` rule. Even `frontier_oneshot` broke 3–4 protected `R3_freeze_emergency_ok` cases on 4B and 8B. *Enforced check:* Protected-rule anchor extraction + bounded operations + selection-gate fallback to `original`.
3. **`[Protocol Requirement]` Unverified Cross-Model / Proxy Substitution:** `ollama pull qwen3:8b` (`Q4_K_M`) differs materially from HF `BF16`, and C1–C3 Skills tuned on 4B regressed 7B/32B by `-14.6` to `-26.1 pp` (pruning a 91-token table helped Qwen 4B–8B at `p = 0.0097` while hurting Mamba-2 `Nemotron-4B` by `-2.34 pp`). Conversely, frontier-distilled C13 Stage 3 Skills transferred positively zero-shot to `Qwen4-35B-A3B` (`4/5` modified Skills lifted `+6.25` to `+16.67 pp`). *Enforced check:* Certify on the declared target profile; never extrapolate transfer without gating.

## 2. Training, RL & Serving Traps

4. **`[Observed Failure]` Train–Serve Prompt Mismatch:** Re-attaching `SKILL.md` to specialists trained `no_skill` dropped held-out accuracy by `-18.7 pp` (`Nemotron-4B` `payment-terms`, `98.4% -> 79.7%`, `p = 1.83e-3`), `-41.0 pp` (`Qwen3-4B` `gitmoji`, `p = 2.4e-10`), and `-33.6 pp` (`AgentTrust-4B`, `p = 5.7e-33`). *Enforced check:* Ship `serve/check_prompt_mode.py` in every bundle. *Retest trigger:* Only override via an explicit `2x2` factorial (`train with/without x serve with/without`) on the target model.
5. **`[Observed Failure]` `bfloat16` RL Master-Weight Freeze:** Keeping LoRA master weights and AdamW states in `bfloat16` at RL `lr = 5e-6` froze `89.7%` of `lora_A` elements via underflow. Switching master weights and optimizer states to `float32` updated `99.99%` (`9.7x` more live parameters), lifting KL-anchored (`beta = 0.10`, `max_staleness = 1`) Dr.GRPO to `98.61%` (`p = 0.0157`). *Retest trigger:* Stochastic-rounding BF16 optimizers or substantially larger effective update steps verified by non-zero parameter-delta telemetry.
6. **`[Observed Failure / Heuristic]` Low-ROI Inference Hacks (`Majority@8` & Naive Souping):** `Majority@8` (`8x` decode tokens) yielded `+0.0 pp` on `4/4` suites across `4,272` samples; naive weight-souping regressed (`p = 0.0064`). *Retest trigger:* Tasks with high stochastic variance and verifiable intermediate check functions where self-consistency outperforms single-shot decode at matched cost.
7. **`[Protocol Requirement]` Silent Parser & Thinking-Tag Breakage:** `vLLM 0.35 --tool-call-parser qwen4` stripped ~98% of legacy XML tool calls (`0/19` solves before diagnosis); `llama.cpp b13146 --reasoning-budget 0` collided with `Inkling-2-Mini`'s Jinja thinking-tag template (`<|message_model|><|content_thinking|><|end_message|>`), returning `41/100` empty replies. *Enforced check:* Mandatory 10-second smoke gate before every paid evaluation.

## 3. Commerce, Hardware & Process Traps

8. **`[Protocol Requirement]` Internal COGS / Split Leakage:** Writing internal CU/API cost keys into `improvement.json` or bundling `working/`/`selection/` tasks breaks both privacy and anti-leakage guarantees. *Enforced check:* Allowlisted public customer schema + unpack-and-assert test on the delivered `.tar.gz`.
9. **`[Protocol Requirement]` Protocol & Lost-Response Gaps (x402 / Tempo MPP):** Tempo's draft spec forbids `type: "hash"` credentials when a server supplies `methodDetails.memo` and uses `type 0x76` transactions unsupported by generic `eth_account.sign_transaction`. Saving receipts only after HTTP `201` loses order IDs on network drops. *Enforced check:* Advertise `supportedModes: ["pull"]`, use official `x402` / `mppx` SDKs, persist a pre-payment client purchase journal, and recover via idempotent purchase identifiers.
10. **`[Observed Failure / Protocol]` Proxy-Hardware Kernel Mirage:** On Yukon `mlx.fast`, our 0-ULP 4-node speculative tree cut decode latency `-5.54%` on local M4 Max yet regressed `+1.98%` on official M5 Max because M5 Max's faster base compute exposed per-round dispatch overhead. *Enforced check:* Isolated cold-SLC profiling + mandatory target-hardware validation. *Retest trigger:* Fused single-command-buffer tree dispatch or hardware architecture match.
11. **`[Protocol Requirement]` Chat-Only Failure Memory:** Repeating disproven ideas across subagents burns millions of tokens. Persist conditional failure records in `dead_ends.json`.
12. **`[Protocol Requirement]` Self-Graded Claims & Misleading Unit Economics:** Single agents rationalize flaws, and "cost per winning round" ignores failed orders. Route claims to 2 blind failure-mode reviewers and track `all_in_cost / held_out_improved_skills`.

---

## 4. Conditional Failure Memory Schema (`dead_ends.json`)

Never mark an idea permanently dead without recording the exact conditions under which it should be retested:

```json
{
  "hypothesis": "4-node short-conv speculative tree inside ROWS<=4 improves M5 Max decode",
  "tested_config": "eigenlabs/mlxfast-inkling2-mini commit b3debaa, M5 Max 128GB Metal 4.0",
  "evidence": "201/201 GPU 0-ULP exact; M4 Max -5.54% ms/t; M5 Max +1.98% ms/t (1.742528 vs 1.7685)",
  "suspected_mechanism": "Per-round tree dispatch overhead exceeded round-count reduction on faster M5 NAX compute",
  "confidence": "high",
  "retest_triggers": ["fused single-command-buffer tree dispatch", "zero-cost CPU SAM drafter raising accepted tokens/round > +25%"]
}
```
