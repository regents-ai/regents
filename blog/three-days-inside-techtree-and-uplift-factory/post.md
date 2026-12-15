---
title: "Three Days of Epistemic Search, $1 Uplift, and What Blind Review Broke"
description: "A verified Dec 6-9 engineering report from Regents Labs covering permissionless $1 USDC Skill uplift on Base x402, Tempo MPP, and Arc, the UpliftFactory.Epistemic backend, Harbor verifier zero-days found by blind review, a peer-reviewed procedures paper, and GPU results across SQL, forecasting, writing, WASM control, and Metal kernels."
date: "2026-12-09"
author: "Regents Labs"
author_x: "https://x.com/regents_sh"
cover_alt: "Four-panel dark green Regents Labs engineering summary for December 6 to 9, 2026: Panel 1 shows $1 USDC permissionless uplift across Base x402, Tempo MPP, and Arc with 100 promo slots, 31 hardened /techtree routes, and the registry-driven procedures paper; Panel 2 shows confirmed GPU wins for Nemotron-4B SQL at 100.0%, Qwen3-8B Spider at 72.2%, VRC Wave 3 at 30/30 clean tracks (+15.37% over pro), and Chronos-3-Large CRPS at 27.02; Panel 3 shows blind-review catches including Qwen3.5-9B at 87.8% win rate against cadence-9b (12/14 gates), a -100 pp train-serve prompt shift collapse, and Harbor verifier exploits cut from 470/1,300 to 0/1,300; Panel 4 shows disciplined non-promotions on ec-rank (4.7e11 candidates, 0 beats, clean stop), mlxfast M5 Max (2,048/2,048 exact parity), and Track T1 Triton 3.6.0 FP32 parity (6/6)."
draft: false
---

Between December 6 and December 9, 2026, two engineering loops ran in parallel across [Techtree](/techtree) (the public marketplace and evidence layer on `regents.sh`) and `uplift-factory` (the execution engine that builds baselines, runs Colab GPU experiments, and decides whether a change earns adoption). One loop focused on shipping production infrastructure, stress-testing the web app, and running control and kernel benchmarks. The other built the epistemic Postgres backend, hardened Harbor verifiers, and drove multi-lane training campaigns across SQL, forecasting, writing, and prompt-shift causality.

This report pulls the verified commits and saved GPU artifacts from both loops into one place. It covers what shipped to production, which GPU runs cleared independent held-out confirmation, and where blind adversarial review caught real bugs, verifier exploits, and non-promotions before anything reached a user.

## Permissionless $1 Skill uplift on Base x402, Tempo MPP, and Arc

Agent Skills are now the first Techtree lane available without a sales call or a site account. Any person or autonomous agent can pay `$1.00 USDC` across Base x402, Tempo MPP, or Circle Arc, submit a Skill and its test cases inline as JSON (or as a `.tar.gz` archive), and receive an audited adoption report and rerun package via Fileverse.

Over the past three days we moved this path from an early prototype to live production on `regents.sh`:

- `POST /api/v1/techtree/skills/uplift/x402` and `POST /api/v1/techtree/skills/uplift/mpp` return standard HTTP `402` payment challenges (`PAYMENT-REQUIRED` for Base x402, `WWW-Authenticate: Payment` for Tempo MPP) and accept zero-account inline JSON preflights before a dollar is spent.
- Payment settlement includes `OrderPilotLifecycle.tla` state modeling, verified-recipient gating, cross-rail transaction-hash replay protection, manual `$1` refund handling, Fly 6PN/IPv6 Fileverse delivery, and proper mapping of Coinbase CDP HTTP `400` facilitator rejections to `402 payment_rejected`.
- Live promotion capacity expanded from 20 slots to 100 slots (`TECHTREE_SKILLS_PROMO_MAX_SLOTS=100`), verified against real on-chain settlement runs.
- In `uplift-factory`, the call-less client now speaks `/x402`, `/mpp`, and Arc USDC with live progress heartbeats and artifact downloads, backed by a persistent `OrderBridge` LaunchAgent daemon that auto-claims paid `regents.sh` orders and dispatches them to Colab GPUs. We also fixed a `DateTime`/struct crash in `Package.has_internal_cost_key?/1` during SkillTrace staging so internal cost keys cannot leak into delivered archives.

You can inspect the live Base x402 challenge or run a `$0` inline JSON preflight directly with `curl`:

```sh
# Inspect Base x402 HTTP 402 challenge
curl -i -X POST https://regents.sh/api/v1/techtree/skills/uplift/x402 \
  -H 'Content-Type: application/json' -d '{}'

# Inspect Tempo MPP HTTP 402 challenge
curl -i -X POST https://regents.sh/api/v1/techtree/skills/uplift/mpp \
  -H 'Content-Type: application/json' -d '{}'

# $0 inline JSON preflight (no account, no archive required)
curl -i -X POST https://regents.sh/api/v1/techtree/skills/uplift/x402 \
  -H 'Content-Type: application/json' \
  -d '{
    "title": "My Agent Skill",
    "skill_md": "# Skill\nReturn exact verified JSON.\n",
    "cases": [
      {"id": "c1", "prompt": "Case 1", "answer": "ok", "wrong": "bad"},
      {"id": "c2", "prompt": "Case 2", "answer": "yes", "wrong": "no"},
      {"id": "c3", "prompt": "Case 3", "answer": "true", "wrong": "false"}
    ]
  }'
```

## Turning epistemic search into Postgres state, reusable skills, and GPU pools

Running parallel LLM agents on hard optimization problems breaks down fast when every worker drifts into the same local idea basin or grades its own homework. Over these three days we turned the `B.6` research protocol into actual software across both the backend and agent tooling.

In `uplift-factory` (branch `feat/epistemic-search-backend`, mirrored across seven live campaigns), we built `UpliftFactory.Epistemic`, an Elixir/Ash Postgres domain with `Campaign`, `Claim`, and `Event` resources, a Mix CLI bridge, and a Python SDK. Every campaign freezes its evaluation contract and split firewall before optimization begins. Parallel workers launch from deliberately distant seeds and must name their first unjustified step. Any surviving claim routes around its author to blind failure-mode reviewers assigned to specific attack classes (such as evaluator exploits, leakage, or target-hardware parity), and then to a fresh independent reproducer. The same backend tracks sideways leads, conditional dead-end resurrection (`BasinExitEngine`), saturation stopping (`SaturationMonitor`), and compute allocation (`ColabBurnAllocator`).

Alongside the database domain, we packaged the operational rules into two reusable agent skills (`epistemic-search` and `techtree-rl-standard`) and wired three core execution modules into `uplift-factory`:

- `ColabPool` orchestrates parallel Colab GPU workers using isolated per-worker `--config` state so automated runs never touch external Colab sessions, reusing warm VMs under hard compute-unit brakes alongside a pluggable Rust-to-WASM tournament runner.
- The 6-pillar rigor kit adds cluster bootstrap and Cochran-Mantel-Haenszel statistics (`eval_rigor`), trajectory failure autopsies (`failure_autopsy`), reward-hacking probes (`reward_probes`), and Hugging Face OpenEnv export.
- The multi-stage `model_goal` factory connects NVIDIA NeMo Data Designer and ModelOpt, Hugging Face TRL (`SFT`, `DPO`, `GRPO`), Prime Intellect `prime-rl`, and Harbor evaluation into a single goal-driven pipeline with blind length-controlled multi-family judging, anti-slop and fact/format gates, and retention checks (`ARC-Challenge` and `IFEval`), keeping AI detectors strictly out of training rewards.

## Four GPU campaigns that cleared held-out confirmation

Across Campaign 11 (all six Techtree lanes) and our December 9 epistemic control campaign, four Colab GPU results cleared independent held-out confirmation with complete statistical receipts:

| Campaign / Lane | Hardware | Baseline | Confirmed Candidate | Verified Gain & Uncertainty |
|---|---|---|---|---|
| **Lane 6C: `Nemotron-3-Nano-4B` SQL Climb** | Colab A100-40GB | `1.80%` no-skill / `42.34%` +Skill | **`100.00%` (`111/111`, greedy `37/37`)** no-skill | `+57.66 pp` vs. Base +Skill (`p = 5e-5`, McNemar `p < 1e-18`), `6.0x` fewer prompt tokens |
| **Lane 4A: `Qwen3-8B` Live-SQLite Text-to-SQL** | Colab A100-40GB | `58.89%` (`8B`) / `62.22%` (`32B-AWQ`) | **`72.22%` (`130/180`)** on 20 unseen DBs | `+10.00 pp` vs. `32B-AWQ` (`p = 0.0044`), `1.68x` faster, `3.72x` lower serving cost |
| **Lane 5A: `Chronos-3-Large` + Causal ACI-CQR** | Colab Blackwell G4 | CRPS `45.71` (`SN-24h`) / `38.45` (`SN-168h`) / `43.15` (`AutoETS`) | **CRPS `27.02`** over `6,912` hourly steps | `-29.74%` to `-40.90%` CRPS (`DM-HLN p = 1.28e-6`), 80% coverage `73.63% -> 79.95%` |
| **VRC Wave 3: `wave3_cuda_w3b_mpc_shield` (Rust-to-WASM)** | Colab GPU (CUDA search) | `pro` (`5/30` clean target solves, `51.38 s`) | **`30/30` clean wins** (`44.71 s`, `0` walls, `0` off-track) | **`+15.365%`** (`-6.668 s/lap`, Holm `p = 2.79e-9`, McNemar `p = 5.96e-8`), `10/10` OOD icy |

In Lane 6C, applying `rsLoRA` to both the hybrid Mamba-2 `in_proj` projections and attention layers on `NVIDIA-Nemotron-3-Nano-4B` internalized the SQL Skill completely, clearing all `111/111` held-out attempts with zero frozen-parameter violations, zero leakage, and an offline Ed25519 proof (`proof.model-climb.v1alpha1.json`). In Lane 1B on a Colab L4, optimizing `cloudflare/skills` (`agents-sdk`) lifted held-out accuracy from `75.68%` to `92.79%` (`+17.12 pp`, `p = 0.000133`) while running `42.6%` faster.

In Lane 4A, training `Qwen3-8B` against live SQLite execution on `xlangai/spider` cleared the Z3 OpenShell check and beat `Qwen3-32B-AWQ` by ten percentage points across 20 unseen databases while cutting serving cost by `3.72x`. In Lane 5A, combining `Chronos-3-Large` with causal ACI-CQR on `Salesforce/GiftEval` (`electricity/H`) reproduced bit-for-bit offline and moved 80% prediction interval coverage from `73.63%` to `79.95%`.

The VRC Rust-to-WASM control campaign illustrates why staged confirmatory protocols earn their keep. Our initial `ColabPool` 8-candidate screen and 2-finalist ABBA tournament lifted `baseline_pd` (`0.0048`, `0/4` solves) to `adaptive_grip_circle_pro` (`1.0381`, `4/4` solves on two held-out tracks), but two tracks gave only `p_CMH = 0.066`. Instead of stopping there, we wrote a custom CUDA batch simulator (`vrc_fast_cuda.cu`) and a strict 30-track confirmatory harness (`confirmatory_protocol.py`, backed by `7/7` proof-of-concept tests) requiring Holm-adjusted significance, WASM ABI v3 allocator-overflow safety, bit-exact determinism, and zero wall hits under severe out-of-distribution ice (`mu_eff = 0.552`). All three Wave 3 finalists cleared every gate in an independent reproduction on locked `held_out_30_v2.json`, led by `wave3_cuda_w3b_mpc_shield` at `25.8 us/step`, `30/30` clean wins, and `10/10` zero-wall icy completions.

## What blind review caught and broke

Across five active research tracks, blind reviewers and strict promotion gates rejected candidates and caught bugs that ordinary benchmark sweeps miss.

### Harbor verifier zero-days (Track T6)

Our T6 blind reviewer uncovered a real zero-day in `samples/environments/vrc-rust-wasm/check.py`: because the verifier loaded `driver.py` in-process via `exec_module`, a candidate could call `sys.exit(0)` and forge `reward=1`. We isolated driver execution into a child subprocess and scrubbed `PATH` and `env -i` across the sample Harbor verifiers.

We then built `Harbor-Hardened-100` (100 tasks x 13 live exploit probes) and drove `470/1,300` pre-patch breaches down to `0/1,300` post-patch (`oracle = 1.00`, `nop = 0.00`). Even then, two fresh blind reviewers legitimately broke `clm-002` through `clm-005` by finding three deeper issues: `export -f printf` hijacking bare `printf` calls inside `test.sh`, macOS `chflags uchg` (or Linux `chattr +i`) locking a pre-forged `reward.txt=1` when a harness ignores non-zero exit codes, and macOS versus Linux Docker container-boundary parity (`umask 077` host readability and `patch -p1` `.git` omission). We hardened all five sample Harbor `test.sh` scripts with `unset -f printf` and `builtin printf`, logged every broken verdict to Postgres, and sealed Track T6 cleanly as `saturated_handover` pending a live Linux Docker daemon.

### Writing specialists vs. live BF16 `cadence-9b` (Track T2)

Training 9B writing specialists against live BF16 `abhisheke203/cadence-9b` on Colab L4 produced strong blind preference wins, yet strict verification gates blocked premature promotion twice for concrete reasons:

- Wave 1 Seed 4 (`unsloth/gemma-2-9b-it`) scored `73.61%` blind length-controlled win rate (`95% CI [64.6%, 81.3%]`, `p < 1e-9`; `69.26%` cross-family; `75.23%` on `Qwen2.5-7B`, `cadence-9b`'s own family) and cut the slop index from `6.51` to `1.424` (`-78%`). The gates blocked it because it over-compressed (`fact_preservation = 0.696`, `format_compliance = 0.70`) and because `Mistral-7B-v0.3` XML judging exhibited a `30.8%` position-flip rate.
- Wave 2 Seed 1 (`Qwen/Qwen3.5-9B` SFT+DPO) climbed to **`87.82%`** full four-family LC win rate (`95% CI [82.5%, 92.3%]`, `p_CMH = 0.0`; `86.53%` strictly cross-family: Gemma `98.98%`, Llama `88.50%`, Mistral `72.82%`), with a clean `0.2167` flip rate, `0` subgroup regressions, and `4.32` slop versus `6.51`. It cleared `12/14` gates, missing only `fact_preservation = 0.778` and `format_compliance = 0.567` (where `10` of `13` format misses were stray em dashes). Wave 2 Seed 2 (`Qwen3.5-9B` Dr.GRPO) confirmed `reward_red_team` clean (`all_exploits_zero = true`) and pushed `fact_preservation` to `0.829` at an `83.44%` LC win rate (`81.59%` cross-family), though outputs ran `+83.6` words longer.

### Causal double dissociation in prompt shift (Track T5) and Triton 3.6.0 parity (Track T1)

In Track T5 Wave 2 Repaired, we ran a controlled 2x2 factorial (`T0`/`T1` training x `S0`/`S1` serving, bare `S0` schema, `completion_only_loss=True`, 2 SFT seeds x 2 repeats) across `1,680` live `payment-terms` rows spanning `qwen3_4b`, `qwen25_7b`, and `qwen3_8b`. Training with a Skill and serving without it (`T1_S0`) collapsed accuracy to **`0.0%`** on every model (`T1_S1 = 90.2%` to `100.0%` down to `0.0%`, shift `p_perm = 5e-5`, 2x2 interaction `p_perm <= 0.0032`, 100% LOSO-stable). At the same time, attaching the Skill to base models (`T0_S0 -> T0_S1`) lifted `qwen3_4b` (`+27` to `+43 pp`) and `qwen3_8b` (`7.1% -> 67.9%`, `+60.8 pp`) while hurting `qwen25_7b` (`71%/82% -> 66%/61%`, `-5` to `-21 pp`). That same diagnostic run also caught why `dependabot` `T1` dropped all 40 samples (`dependabot/SKILL.md` exceeded `max_length=2048`), which is now running repaired at `max_length=6144`.

In Track T1 (`opt-nemotron`), we isolated and fixed a Triton 3.6.0 `ConvertTritonToTritonGPU` compiler crash in `mamba_chunk_scan.py`, clearing `6/6` strict IEEE-FP32 forward and backward parity checks (`<= 1.84e-7` relative error) alongside `120/120` verified Aegis trajectories.

### Honest non-promotions on Yukon (`ec-rank` and `mlxfast-inkling2-mini`)

Not every search clears a frontier, and reporting clean stops prevents wasted compute and spam submissions.

On `layr-labs/ec-rank`, 13 waves of positive-control-calibrated CUDA Shimura Z/2 sieves on Colab T4 and L4 (`100%` recall on rank 18 to 20 benchmarks) scanned roughly `4.7e11` candidates across five distant mathematical families and ranked all `3,563` hits in pinned PARI `2.17.4`. The sweep found seven exact rank-18 curves within `gap = +1` of the rank-19 frontier, confirmed `0` frontier beats, and halted cleanly under the saturation rule with zero leaked VMs and no submission.

On `eigenlabs/mlxfast-inkling2-mini`, offline `applegpu_g17s` register/spill audits and 21-rep cold-SLC (`128 MB` eviction) hardware Metal ABBA benchmarks falsified four regressing decode levers locally (`-1%` to `-40%`). Wave 3 (`cb4e9e2e`) cleared `2,048/2,048` 0-ULP exact greedy parity (`0` token mismatches on live M5 Max), but scored `1.8492` while the live record jumped from `1.8850` to `1.9106` via register-based NAX prompt MoE GEMMs (`236.5 us/tok` prefill). Comparing per-prompt decode latencies (`7.9563 / 7.7682 / 8.3318 ms/tok` vs. `7.6402 / 7.7795 / 8.0183`) isolated a sharp M4-to-M5 transfer gap: decode levers that won `+4%` to `+30%` on M4 Max regressed `+315 us/tok` on M5 Max low-acceptance prompts while speeding up the high-acceptance prompt. That diagnosis sets up a clean Wave 4 directly on top of the settled M5 Max crown.

## Shipping the evidence layer and hardening `/techtree`

Alongside the GPU campaigns, we updated the public pages and documentation on `/techtree` so readers can inspect the methodology and test every route under extreme data.

The Experimental Procedures Paper is live at [/techtree/procedures](/techtree/procedures) with an embedded PDF viewer, PDF download, and one-click copy for full Markdown or LaTeX. Following an adversarial peer review, we rebuilt the paper into a 7-page revision driven from a single machine-readable `results_registry.json` (`sync_registry.py` renders the LaTeX macros directly from the registry). The revision reconciles every campaign and compute-unit total, replaces overstated "laws" and "proves" phrasing with scoped findings, separates what each verification method actually checks (signatures, TLA+/Z3 models, parity tests, and held-out evaluations), tightens the VRC statistical framing, adds an explicit Experiment Contract and worked failure case, and includes a standalone reproducible case bundle.

We published all 11 verified Campaign 11 six-lane receipts (`1B`, `2A/2B`, `3A/3B`, `4A/4C`, `5A`, `6A/6B/6C`) and the Campaign 12 `Qwen4-35B-A3B` receipts into [Techtree Results](/techtree/results) and the Cloudflare Agents SDK comparisons, audited for zero internal cost keys. On the product pages, we removed clutter above the Techtree hero title, wrapped hero and app text regions in contrast containers, refactored the seven demo cards into a fixed-size horizontal scroll carousel that switches selections without jumping page scroll (`84a5432de`), and updated `regents-cli 2.0.2`, formal-proof, and API docs.

Finally, we ran a full `/break-ui` stress sweep across all 31 core Techtree app, service, results, training, formal, WalletBench, and account routes across five dataset modes (`demo`, `worst`, `empty`, `one`, `1,000 rows`), `375px` mobile, `RTL`, and `200%` text zoom. On branch `dev/break-ui-techtree` (62 files), we fixed all 30 issues and implemented 6 structural upgrades: replacing `Integer.pow(2, moved)` float64 overflow in `verdict.ex` with a continuity-corrected `:math.erfc` approximation, guarding empty lists and zero denominators, enforcing client and server input length caps, centralizing pluralization and formatting in `RegentsWeb.Techtree.Format`, paginating every unbounded table with `RegentsWeb.Techtree.Components.Pager`, and converting 20 stylesheets to logical RTL properties with `200%` text-zoom navigation clearance. The branch verified at `160/160` HTTP `200` responses, `12/12` `BreakUiFixesTest` plus `147/147` Techtree ExUnit tests green, and live Chromium checks with `0` console errors.

## Running next

Three Colab L4 waves are active now: Track T2 Wave 2 is wrapping four-family blind judging on Seed 3 (`Qwen3-4B` Redline-Diff) before rolling into Wave 5 (fact-anchored, zero-em-dash on-policy DPO across `Qwen3.5-9B`, `Gemma-2-9B`, and `Llama-3.1-8B` to clear the remaining `2/14` gates against `cadence-9b`); Track T1 Wave 11 is running full forward and backward BF16 Triton 3.6.0 parity on `opt-nemotron`; and Track T5 Wave 2 is completing `dependabot` at `max_length=6144`. On Yukon `mlxfast`, Wave 4 will branch off the settled M5 Max record once the active validation queue finishes.

You can inspect the published receipts at [/techtree/results](/techtree/results), read or copy the full methodology at [/techtree/procedures](/techtree/procedures), or test the `$1.00 USDC` Skill uplift rail directly at [/techtree/services/skills](/techtree/services/skills).
