# Stack, Minimal Code Layout, and Primary Citations

## Contents
1. Canonical Upstream Stack (10 Sources)
2. Minimal 10-File Clean-Room Layout (~2,200 LOC)
3. Immutable Target Profile Schema
4. Specialist Graduation Settings (SFT & KL-FP32 Dr.GRPO)

---

## 1. Canonical Upstream Stack (10 Sources)

Prefer pinned upstream libraries over custom glue:

| Role | Project / Citation | Exact Use |
| :--- | :--- | :--- |
| Primary Skill optimizer | `GEPA` — https://github.com/gepa-ai/gepa | Per-case Pareto frontier search, parent crossover, conciseness pressure (~2.6–4.3 KB Skills, ~3.3x cheaper than SkillOpt) |
| Escalation Skill optimizer | Microsoft `SkillOpt` & `SkillLens` — https://github.com/microsoft/SkillOpt | Bounded trajectory-reflective text patches with rejected-edit memory; trace-to-skill extraction |
| Decoupling justification | `SkillsBench` (`arXiv:2602.12670`, 2026) | Empirical evidence that models consume curated Skills far better than they self-author them |
| Zero-case Env synthesis | NVIDIA Labs `Skill2Env` — https://github.com/NVlabs/Skill2Env | Execute-and-repair deterministic rubric synthesis from bare `SKILL.md` (`oracle=1.0`, `nop=0.0`) |
| Offline Skill pre-gate | NVIDIA `SkillEvaluator` — https://github.com/NVIDIA/SkillEvaluator | Static frontmatter, PII, ambiguity, and semantic contradiction checks before spending compute |
| Repo/Trace ingest & autopsy | HF `Repo2RLEnv` (https://github.com/huggingface/Repo2RLEnv) & NVIDIA `NeMo-Relay` / `AutoFA` (https://github.com/NVIDIA/NeMo-Relay, https://github.com/NVIDIA/AutoFA) | Mining git histories and scrubbed coding-agent traces into tasks; clustering failure trajectories |
| Isolated multi-turn verifier | `Harbor` (`v0.28.0`, https://github.com/harbor-framework/harbor) & HF `OpenEnv` | Digest-pinned, `network_mode=none` containers with separate verifier authority |
| Specialist model graduation | HF `TRL` (`1.19+`) / `PEFT` & Prime Intellect `verifiers` / `prime-rl` (https://github.com/PrimeIntellect-ai/prime-rl) | LoRA SFT + KL-anchored FP32 Dr.GRPO directly on the co-evolved `Final Env` |
| Adaptive-analysis statistics | C. Dwork et al., *Science* 349(6248):636–638 (2015) & `statsmodels` | Isolating `frozen_final`; paired case-clustered sign-flip permutation, exact McNemar, stratified CMH, HAC DM-HLN |
| Permissionless commerce | Official `x402` Python SDK (https://github.com/x402-foundation/x402) & Tempo `mppx` (https://paymentauth.org/draft-tempo-charge-00.html, https://github.com/wevm/mppx) | Base x402 v2 EIP-3009 (`ExactEvmScheme` + `payment-identifier`) and Tempo MPP (`type 0x76`, `supportedModes: ["pull"]` for server memos) |

---

## 2. Suggested 10-File Clean-Room Layout (Implementation Guidance)

This flat ~2,200 LOC layout is recommended implementation guidance (not a rigid acceptance requirement) to keep the core engine auditable before adding any web dashboard or daemon:

```text
uplift/
├── target_profile.py    # Frozen target contract + 10s smoke gate + prompt-mode check
├── skill2env.py         # Skill/Repo/Trace -> Initial Env (oracle=1.0, nop=0.0, dedup, SHA-256)
├── protected_rules.py   # Extract mandatory anchors from original SKILL.md; block rule deletion
├── scorer.py            # Deterministic multi-check rubric + anti-hack probes (oracle/nop/tamper)
├── teacher_proposer.py  # 4-role API client with CostLedger budget brake & honesty prompt
├── gepa_skillopt.py     # GEPA Pareto primary -> SkillOpt bounded-patch escalation + selection gate
├── stats_gate.py        # Case-clustered sign-flip permutation (10k), exact McNemar, CMH, bootstrap CI
├── final_env.py         # Diff SKILL.md -> +N boundary probes; assert frozen_final SHA-256 unchanged
├── packager.py          # Emit allowlisted uplift-package/2 + unpack leak/integrity verifier
└── graduate_rl.py       # Reuse Final Env for FP32-master LoRA SFT + KL-Dr.GRPO (TRL / prime-rl)
```

Pinned open-weight serving engines:
- `vLLM 0.35+` (FP8 + MTP-3 on A100/G4, native OpenAI `tools=[...]`)
- `llama.cpp b13146+` CUDA 12.8 (GGUF `Q4_K_M` / `Q8_0` on A100/L4/T4)

---

## 3. Immutable Target Profile Schema

Freeze this flat 9-key JSON object (no wrapper key, exact canonical field names) in `env/initial/target_profile.json` prior to optimization and assert exact equality across `no_skill`, `original`, and `selected`:

```json
{
  "model_id": "gemini-4-neon",
  "revision_or_quant": "<pinned>",
  "engine_version": "<pinned>",
  "tokenizer": "<pinned>",
  "thinking_or_effort": "high",
  "temperature": 0,
  "max_tokens": 8192,
  "tool_parser": "<pinned>",
  "scorer": "<pinned>"
}
```

---

## 4. Specialist Graduation Settings (SFT & KL-FP32 Dr.GRPO)

When a workflow hits a prompt ceiling or per-call latency/cost wall, graduate directly onto `env/final/`:
- **LoRA SFT (`<1 CU` on L4/A100):** Apply LoRA/rsLoRA across attention and state-space projections (e.g., Mamba-2 `in_proj` on hybrid Nemotron models), train under the exact target serving prompt mode (`no_skill` for internalized zero-prompt specialists; record `serve/check_prompt_mode.py`).
- **KL-Anchored FP32 Dr.GRPO:** Keep LoRA master weights and AdamW optimizer states in `float32` (never `bfloat16` at `lr = 5e-6`), enforce `max_staleness = 1`, set KL penalty `beta = 0.10`, and gate promotion on held-out task accuracy plus explicit retention suites (reporting suite name, sample size, and margin rather than claiming universal zero forgetting).
