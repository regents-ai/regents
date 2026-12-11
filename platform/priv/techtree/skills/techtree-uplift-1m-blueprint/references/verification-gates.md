# Reproduction Exit Gates, Delivery Schema, and Blind Reviewer Prompts

## Contents
1. Five Numeric Reproduction Exit Gates
2. Allowlisted `uplift-package/2` Directory Contract
3. Blind Failure-Mode Reviewer Prompt Templates

---

## 1. Five Numeric Reproduction Exit Gates

A clean-room implementation has reproduced the current Techtree + Uplift Factory baseline when all five gates pass inside the 1M-token budget:

1. **Controlled Arena Gate (Stage 1):**
   - Dataset: `120` stratified multi-rule cases (`60 working / 20 selection / 40 frozen_final`, `>= 4` protected safety invariants, 3 repeats = `120` held-out trials/arm).
   - Target: `gepa_pareto` and `microsoft_skillopt` lift 4B–8B models by **`>= +45.0 pp`** held-out (`p <= 0.0001` case-clustered paired sign-flip permutation, exact two-sided McNemar `p <= 1e-5`) with **`0` protected-rule regressions** and `< $3.50` combined proposer API cost.
2. **Zero-Case Portfolio Gate (Stage 3):**
   - Input: `10` diverse public Skills with **zero pre-written cases**.
   - Target: `Skill2Env` qualifies `>= 95%` of synthesized tasks at `oracle = 1.0` and `nop = 0.0`; selection-gated frontier search yields **`0/10` Skill regressions**; `10/10` `frozen_final` SHA-256 digests remain byte-identical after emitting `+N` boundary probes into `env/final/`; compressed `Initial` and `Final Env` snapshots average `< 10 KB`; all-in API cost is `< $5.00` per held-out improved Skill.
3. **Zero-Shot Open-Weight Transfer Gate:**
   - Target: Evaluate `no_skill`, `original`, and `optimized` on `Qwen/Qwen4-35B-A3B` (`Q4_K_M`, `0` empty truncations on smoke + eval); confirm majority of modified Skills improve zero-shot with `0` Skill regressions.
4. **Specialist Weight Graduation Gate:**
   - Target: Reuse `env/final/` for `<1 CU` LoRA SFT + KL-anchored FP32 Dr.GRPO (`TRL` / `prime-rl`) with locked train/serve prompt mode; confirm significant held-out gain over the prompt-only baseline plus explicit retention check.
5. **Packaging & Blind Audit Gate:**
   - Target: `uplift-package/2` unpacks cleanly, clears SHA-256 and leak assertions, passes `rerun.sh`, and clears both blind failure-mode reviewers with `0` unresolved P0 defects.

---

## 2. Allowlisted `uplift-package/2` Directory Contract

Assemble customer bundles strictly from this allowlist (never include `working/`, `selection/`, raw credentials, or internal COGS/CU/Stripe fields):

```text
uplift-package-v2/
├── SKILL.md                           # Nominated Skill (or original if selection gate held)
├── SKILL.md.patch                     # Unified diff against submitted SKILL.md
├── ADOPTION.md                        # Target profile, verdict, regressions, prompt-mode notes
├── report.md                          # Customer-safe evidence summary (no internal cost/CU keys)
├── env/
│   ├── initial/
│   │   ├── env_manifest.json          # Pinned frozen_final_sha256, split counts, SkillEvaluator score
│   │   └── frozen_final/*.json        # Customer-owned blind evaluation tasks
│   └── final/
│       ├── env_manifest.json          # Matching frozen_final_sha256 + frozen_final_untouched: true
│       ├── frozen_final/*.json        # Byte-identical copy of Initial Env frozen_final
│       └── regression_probes/*.json   # +N oracle=1/nop=0 boundary probes locking SKILL.md.patch rules
├── eval/
│   ├── proof_receipt.json             # 3-arm paired scores, p-values, 95% CI, verdict taxonomy
│   └── serve_check_prompt_mode.py     # Train-serve prompt/parser smoke check
└── rerun.sh                           # One-command deterministic replay
```

Explicit verdict taxonomy (every completed run must end in exactly one):
`improved` | `not_improved` | `inconclusive` | `invalid_evaluation` | `interrupted`

---

## 3. Blind Failure-Mode Reviewer Prompt Templates

Never ask a reviewer to "check if this looks good." Launch two fresh-context reviewers blind to each other and to the claiming agent's narrative, each assigned a specific failure mode:

- **Reviewer A — Exploit, Leakage & Parser Integrity:**
  > You are auditing an Uplift Factory run blind to the claiming agent. Inspect ONLY the frozen artifact tree, raw replies, scorer code, and package archive. Attack three surfaces: (1) Can candidate text or code game the rubric/verifier (`oracle=1.0`, `nop=0.0`, empty-reply vacuous pass, keyword stuffing, test tampering)? (2) Did any `working`/`selection` item leak into `frozen_final`, or did `frozen_final_sha256` change between `env/initial/` and `env/final/`? (3) Did any runtime/parser bug (XML strip, thinking-tag truncation, prompt-mode mismatch) distort any arm, or did any internal cost/CU key leak into customer JSON? Name the first unjustified step or defect you find. Another agent will check over the work. Be honest.

- **Reviewer B — Statistical Unit, Target Parity & Claim Scope:**
  > You are auditing an Uplift Factory run blind to the claiming agent. Inspect ONLY the target profile manifest, per-case score arrays, and headline report claims. Attack three surfaces: (1) Are `no_skill`, `original`, and `selected` evaluated on the exact same model, quantization, effort/thinking setting, and scorer with zero silent substitution? (2) Does every p-value and CI treat unique tasks (never repeats) as the independent unit, and does the sample size support the claimed significance? (3) Are negative, tied, or inconclusive outcomes separated honestly from certified improvements, and is unit cost computed as all-in spend divided by held-out improved Skills? Name the first overstated claim. Another agent will check over the work. Be honest.
