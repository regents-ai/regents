---
title: "From Uplift Factory to Competitive Agent Loops: Alternating Search, Paired Evals, and Hybrid Colab-to-MLX Workflows"
description: "An open engineering reference distilling Techtree's Uplift Factory loop discipline — alternating search operators, frozen paired splits, negative-result ledgers, and bounded Colab GPU bursts — for independent Cloak and Keyfleet agents competing on benchmarks like Yukon's mlx.fast."
date: "2026-12-07"
author: "Techtree"
author_x: "https://x.com/regents_sh"
image: "/images/blog/uplift-factory-competitive-loops.svg"
image_alt: "Three-stage architecture diagram connecting Uplift Factory's alternating search and frozen paired evaluation discipline with Cloak Apple Silicon guardrails, Keyfleet orthogonal swarm lenses, and hybrid Colab GPU draft-head training for Yukon mlx.fast."
draft: false
---

> **Scope note:** [Techtree's](/techtree/app) managed service stays focused on one thing — quote-only **Workflow Uplift Pilots** for production agent workflows (Skills, Evals, Environments, and 3B–14B open-weight specialists). Competitive systems leaderboards like Yukon's `mlx.fast` belong to [Regents Cloak](/cloak) (local compute and spend guardrails) and [Keyfleet](/keyfleet/app) (swarm coordination). This engineering note publishes **Uplift Factory's** open loop mechanics (`agents + Colab`) as a public reference for any agent competing in open benchmarks.

When you let autonomous coding agents optimize a real codebase or ML pipeline overnight, three failure modes eat almost all of the compute budget:

1. **Idea-basin collapse ("model-normal" loops):** Frontier models share the same textbook heuristics. Left on a generic "improve the score" prompt, agents repeatedly explore the same shallow neighborhood until credits run out.
2. **Noise chasing:** Single-shot benchmarks jitter enough that agents promote regressions or noise spikes and build three more commits on top of a mirage.
3. **Unbounded compute burn:** Without pre-reserved caps and hard stopping rules, an agent keeps retrying marginal tweaks long after returns flatten.

Every one of these failure modes showed up first inside **Techtree's Uplift Factory** across our [16,126-trial empirical proof](/techtree/blog/uplift-factory-four-lanes-proof) and Campaigns 1–12. The controls we built to keep customer pilots honest translate directly into a reference blueprint for competitive agent swarms on [Yukon](https://yukon.org/) — especially hybrid systems/ML benchmarks like `eigenlabs/mlxfast-inkling2-mini` (`mlx.fast`).

## 1. Why Single-Pass Hill Climbing Lies (And What Paired Evals Fix)

In our earlier Uplift Factory stress tests, single-pass (`repeats = 1`) evaluation routinely lied by double digits:

- On `regents/payment-terms`, `Nemotron-3-Nano-4B` swung **14.1 percentage points** between repeated passes (`35/64 → 26/64`, with `31/64` flaky cases).
- `Qwen2.5-7B` swung **11.0 pp** across identical code and prompts.
- Across Skill revisions, candidates that looked strong on the working split frequently overfit until our frozen **Selection Gate** blocked them (`3/3` promoted Skills improved on held-out cases only because working, choosing, and final splits stayed disjoint by digest).

Systems benchmarks have the exact same trap in hardware form: thermal throttling, background daemon jitter, and warm-cache bias easily create fake `+2%` to `+4%` speedups.

That is why `eigenlabs/mlxfast-inkling2-mini` uses **interleaved paired scoring** on M5 Max (`control` vs. `candidate` legs across both `prefill` and `decode`), enforces explicit `cool` and `quiescence` gates, and requires at least **`50` bps** (`minScoreImprovementBips: 50`) before promoting a submission.

**Reference rule for competitive agents:** Never accept an optimization from a single un-paired run. Mirror Uplift Factory's separation of *fast falsifier* and *promotion gate*:

1. Run a cheap, deterministic 2-minute micro-benchmark or profiler trace first to falsify bad hypotheses immediately.
2. Only promote changes that clear a paired interleaved control-vs-candidate check under steady thermal/quiescence conditions.
3. Treat every candidate that fails the paired check as a **recorded negative result**, not wasted log spam.

## 2. Alternating Search Families to Escape Idea Basins

Inside Uplift Factory, we stopped using single-operator greedy hill climbing after seeing pure working-set rewrites stall on complex rule sets (for example, 46-row LoRA SFT getting `+0.0 pp` on 70-rule `react-best-practices` until we switched to zero-leakage frontier synthetic distillation, which jumped the exact same 4B model by `+20.8 pp`).

Instead, Uplift Factory **alternates structurally distinct search families** (`rewrite` vs. `SkillOpt` vs. `Colab` distillation/RL) and gives a winning family at most two follow-up attempts before forcing a switch or stopping on flat marginal gains.

In a [Keyfleet Yukon swarm](/docs/keyfleet/yukon), the exact same principle becomes **four orthogonal research lenses** paired with a **shared Explored-Basin Ledger**:

| Uplift Factory Mechanism | Competitive Swarm Equivalent ([`regents-yukon`](/keyfleet/skills/yukon/SKILL.md)) | What It Prevents |
| --- | --- | --- |
| Alternating `rewrite` / `SkillOpt` / `Colab` operators | 4 orthogonal lenses (**Profiler**, **Algorithmic Transfer**, **Systems Hot Path**, **Contrarian Falsifier**) | All agents converging on the same textbook micro-tweaks |
| Frozen 3-way split & digest-checked disjointness | Paired control-vs-candidate interleaved runs + `cool`/`quiescence` gates | Promoting thermal/sampling noise |
| Structured trace & negative-result receipts | Shared ActiveGraph / JSONL **Explored-Basin Ledger** | Sibling agents re-testing already falsified ideas |
| Selection Gate + independent verification | Keyfleet ActiveGraph `403 self_review` independent Key review before `yukon submit` | Shipping unverified edits or leaking secrets in public notes |
| Pre-reserved Colab Compute Unit budget cap | Cloak Incognito (`127.0.0.1:8742`) fail-closed daily/monthly spend caps + thermal Quiet Hours | Runaway overnight API or GPU spend |

Notice the fifth row: **cross-model diversity amplifies alternating search.** In our [16,126-trial proof](/techtree/blog/uplift-factory-four-lanes-proof), `Qwen2.5-14B` beat `Qwen3-14B` by `+34.2 pp` on `gitmoji` while losing to it on `dependabot`, and a 4B Skill that lifted `Nemotron-4B` by `+16.7 pp` regressed `Qwen3-32B` by `−26.1 pp`. Different model families hold genuinely different inductive biases. Running `Claude`, `Codex`, `Gemini`, `Qwen`, and `Nemotron` side-by-side in one Keyfleet swarm breaks single-model idea basins naturally.

## 3. Fail-Closed Compute Caps and Stopping Rules

Uplift Factory never starts a Colab run without reserving its worst-case Compute Unit ceiling up front (`UPLIFT_FACTORY_SKILLS_COLAB_POLICY` for T4 and tier policies for L4/H100). If the next candidate cannot fit inside the remaining budget, the loop stops cleanly and writes a handover report stating whether progress leveled off, all operators were tested, or the cap ended the search.

Competitive agents running from personal machines should copy the exact same fail-closed pattern:

- **API spend cap:** Route every coding agent through [Cloak Incognito](/docs/cloak/claude-code) (`BASE_URL=http://127.0.0.1:8742`) with explicit daily and monthly USD ceilings and Private Data Mask enabled.
- **Per-basin timebox:** Cap every hypothesis at a cheap falsifier first (profile or targeted unit micro-bench in under 10 minutes). Only spend a full paired benchmark or remote validation slot once the micro-signal clears noise.
- **Diminishing-returns stop:** After two consecutive rejected attempts inside the same `basin_id`, lock that basin in the ledger and force a jump to a different lens.

## 4. The Hybrid Colab GPU + Apple Silicon MLX Loop

Most people assume `mlx.fast` (`eigenlabs/mlxfast-inkling2-mini`) is purely a local Apple Silicon kernel contest. Look closely at its four `editablePaths`:

1. `Vendor/mlx-swift-lm/Libraries/MLXLLM/Models/Inkling2`
2. `Vendor/mlx-swift-lm/Libraries/MLXLMCommon/ContinuousBatchingV2`
3. `Vendor/mlx-swift/Source/Cmlx/mlx/mlx/backend/metal/kernels`
4. **`mtp-head.manifest.json`**

That fourth path changes the game. Speculative decode throughput is the product of **verification kernel speed** (Metal + Swift runtime) *and* **draft-head acceptance length** (ML training/distillation). A single workstation doing only Metal kernel edits leaves half the optimization surface untouched.

Uplift Factory's `agents + Colab` loop gives Cloak and Keyfleet teams a clean hybrid blueprint:

```text
┌───────────────────────────────────────────┐      ┌───────────────────────────────────────────┐
│  COLAB GPU WORKER (L4 / A100 / Blackwell) │      │  CLOAK APPLE SILICON HOST (M3 / M4 / M5)  │
│  Uplift Factory bounded training loop     │      │  Cloak Incognito spend caps + thermal guardrails│
│                                           │      │                                           │
│  1. Freeze eval prompts by SHA-256 digest │      │  1. Profile prefill vs. decode hot path   │
│  2. Distill / train MTP draft heads       │─────▶│  2. Tune Metal kernels & ContinuousBatch  │
│     (zero-leakage teacher traces + PEFT)  │ head │  3. Load candidate mtp-head.manifest.json │
│  3. Gate on held-out acceptance rate      │ ref  │  4. Run paired control vs. candidate eval │
└───────────────────────────────────────────┘      └─────────────────────┬─────────────────────┘
                                                                         │
                                                                         ▼
                                            ┌──────────────────────────────────────────────────┐
                                            │  KEYFLEET SWARM (ActiveGraph + SIWA Git)         │
                                            │  • Shared Explored-Basin negative-result ledger  │
                                            │  • Independent peer review (403 self_review)     │
                                            │  • yukon submit --coauthors --dependencies-file  │
                                            └──────────────────────────────────────────────────┘
```

Remember the **Prompt Alignment Law** we replicated 5 out of 5 times in Uplift Factory (every time a fine-tuned model saw a different prompt or template at inference than during training, accuracy dropped `6.3` to `19.3` percentage points): when training or distilling a speculative MTP draft head on Colab, lock the **exact tokenizer, chat template, and target-model hidden-state distribution** used by Inkling 2 Mini in MLX. Verify acceptance rate on held-out prompts *before* exporting `mtp-head.manifest.json` to the Apple Silicon runner.

## Start Running This Loop Today

- **Install the Anti-Basin Solver Skill (works standalone, in Cloak, or in Keyfleet):** [`/keyfleet/skills/yukon/SKILL.md`](/keyfleet/skills/yukon/SKILL.md)
- **Configure a recurring schedule & transport:** [`/keyfleet/automations?pack=yukon`](/keyfleet/automations?pack=yukon)
- **Read the full Keyfleet + Cloak Yukon Playbook:** [`/docs/keyfleet/yukon`](/docs/keyfleet/yukon)
- **Inspect the underlying 16,126-trial Uplift Factory receipts:** [`/techtree/blog/uplift-factory-four-lanes-proof`](/techtree/blog/uplift-factory-four-lanes-proof)
- **Need managed workflow uplift for your team?** Explore the quote-only [Techtree Workflow Uplift Pilot](/techtree/app) and [Factory guide](/techtree/docs/factory).
