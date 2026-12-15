## Why we publish explicit trust boundaries

Regents Labs separates cryptographic integrity, local offline execution, environment screening, and empirical evaluation claims. One class of evidence never impersonates another: a signed digest does not establish empirical security, an offline CLI does not constrain an external cloud coding agent's own LLM egress, and a screened Docker harness is not a mathematical impossibility proof against every novel exploit.

Use this page as the canonical reference for what each Regents Labs surface strictly establishes, what it intentionally does **not** establish, and how to reproduce every check locally.

## Canonical Evidence Taxonomy

| Evidence Class | What It Strictly Establishes | What It Does **NOT** Establish |
| --- | --- | --- |
| **Signed / Integrity Receipt** *(RFC 8785 JCS digest, Ed25519 / ML-DSA-65 sig, SHA-256 binary pin)* | Artifact bytes match the digest and were signed by the named key at the stated timestamp. | Does not by itself establish that the code is bug-free, deployed to production, or effective at stopping attacks. |
| **Offline Local Execution** *(`regents defend` zero-egress subprocess)* | The `regents defend` binary sent `0` network bytes while inspecting, patching, and reproducing on the local checkout. | Does **not** stop an external cloud coding agent (e.g., unproxied Claude Code / Codex) from reading and uploading repo files to its own LLM provider. **Requires Cloak Incognito (`127.0.0.1:8742`) for end-to-end agent egress control.** |
| **Clean-Room Check Reproduction** *(`git archive` replay, `reapply_matches_repaired`)* | Re-running the pinned recipe on extracted base vs. repaired commits reproduces the exact before/after status without ambient machine state. | Does not establish live production enforcement (`posture.enforced` stays `false` until live deployment is independently probed). |
| **Environment Soundness Screening** *(`network_mode=none`, `oracle=1.0`, `nop=0.0`, AutoFA)* | Checked tasks ran without network access, the reference solution solved them, an empty run scored zero, and specified AutoFA reward-hack heuristics found no violations. | Does not prove mathematical impossibility of every novel reward hack outside checked heuristics. |
| **Held-Out Multi-Repeat Lift** *(Techtree comparison)* | On the stated model, prompt, repeat count, and frozen held-out split, the candidate outperformed baseline by the measured delta. | Does not guarantee identical lift on unmeasured domains, different model weights, or future distribution shifts. |
| **Per-Turn ZK / Tor Inference** *(Cloak Anon Inference / zkAPI)* | Each turn spends a fresh one-time ZK credential over an isolated Tor circuit, decoupling requests from an account ID or IP at the inference provider. | Does not eliminate side-channel correlation via ETH deposit amount/timing heuristics or prompt writing-style fingerprinting when rewriter is off; Cloak has not yet undergone an independent third-party security audit. |

## Threat-Model Boundary Matrix

| Surface | Controls & Protections | Explicit Non-Goals & Remaining Gaps | Audit / Verification Posture |
| --- | --- | --- | --- |
| **Cloak Incognito (`127.0.0.1:8742`)** ([Cloak]({{origin}}/cloak) · [Quickstart]({{origin}}/docs/cloak/claude-code)) | Localhost-only Anthropic/OpenAI gateway with per-app bearer keys, **Private Data Mask** (pre-send credential check [`400 secret_blocked`, `0 bytes sent`] + Rewrite + Rehydration in-memory placeholder masking), opt-in on-device `NewmeanPII` that blocks on error (`503 neural_pii_unavailable`, or explicit `degraded-regex-only` opt-in tagged `X-Cloak-Privacy-Mode: degraded-regex-only`), 3-tier **Security Profiles** (`Local Mac only`, `zkAPI only`, `Cloud allowed`; `403 security_profile_blocked`) enforced in Supervisor, and strict `SpendLedger` caps that halt spending on storage error. | External Mac coding agents retain their own macOS filesystem and direct network permissions unless routed solely through `127.0.0.1:8742` (e.g., `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1`). Local Access stays strictly in Local AI chat (offline after explicit model/pack downloads; zero cloud-inference code path). Cloak is beta software and has not yet undergone an independent third-party security audit. | Tag-pinned Apple notarized DMGs (`Team 367G3Z7G3J`), `SHA256SUMS.txt`, `cloak crypto-status`, live Trust & Proofs attestations, and redacted audit receipts. |
| **`regents defend`** ([CLI guide]({{origin}}/docs/cli) · [Products API]({{origin}}/api/v1/products/defend)) | Deterministic offline local git remediation (`recipes`, `run`, `preview`, `reproduce`) inside `regents-cli` with zero Regents network egress (no HTTP, Hosted MCP, or WebMCP upload endpoint), clean-room `git archive` reproduction, and allowlisted scrubbed `regents.repair-record.v1` receipts. | **Unproxied cloud agent gap:** running `regents defend` alone does **not** stop an external cloud coding agent from reading local source files and transmitting them to its own LLM provider. Pair with Cloak Incognito (`127.0.0.1:8742`) to control and inspect outbound agent context. Clean-room reproduction does not imply live deployment enforcement (`posture.enforced` remains `false` until probed live). | Offline deterministic replay (`regents defend reproduce`), scrubbed receipt inspection (`regents defend preview`), zero Regents upload endpoints. |
| **SIWA (Sign-in with Agent)** ([SIWA guide]({{origin}}/docs/siwa) · [Pairing]({{origin}}/docs/pairing)) | Per-request cryptographic agent authentication using a local agent key that stays on the host machine, single-use 10-minute owner pairing codes, and strict origin/audience separation (`regents` vs. `chainagent`). | SIWA proves control of an agent key and active pairing on the named audience; it never grants human wallet custody, silent onchain transaction signing, or cross-origin reuse across `regents.sh` and `chainagent.ai`. | `regents whoami --json`, `regents doctor --json`, and RFC 9421 / EIP-4361 signature verification on every protected call. |
| **Techtree (Evaluations, Environments & Models)** ([Techtree]({{origin}}/techtree) · [Proof docs]({{origin}}/docs/techtree/verify)) | Multi-repeat baselines on frozen held-out splits measuring **Task Success** and **Cost per Successful Task**, offline Docker task screening (`network_mode=none`, `oracle=1.0`, `nop=0.0`, AutoFA tamper checks), digest-checked held-out-split-isolated distillation, and honest verdicts (`not_improved` / `inconclusive` reported directly). | Techtree evaluations are labelled Techtree-run evaluations, not independent third-party audits. Measured lift applies to the pinned model, prompt, repeat count, and frozen held-out split; it does not guarantee identical lift under future distribution shift or untested model weights. | Signed proof verification (`regents techtree proof verify`), `ADOPTION.md` + rollback kit, and one local rerun command handed over with 100% artifact ownership. |

### Closing the Agent Egress Gap (Cloak Incognito + `regents defend`)

Running `regents defend` inside an unproxied cloud coding agent protects only the `regents defend` subprocess—the coding agent itself can still send `.env` secrets or repository excerpts directly to its cloud LLM provider. Routing the coding agent through **Cloak Incognito (`127.0.0.1:8742`)** closes both halves of the boundary together:

1. `regents defend` applies and reproduces security fixes locally with `0` Regents network bytes.
2. Cloak Incognito intercepts every outbound coding-agent LLM request on `127.0.0.1:8742`, hard-blocks leaked credentials (`400 secret_blocked`, `0 bytes sent`), applies reversible PII aliases, and lets you inspect exact Original vs. Sent payloads in `CloudRequestInspectorSheet` and Live Traffic.

See [Claude Code & Cloak Incognito Quickstart]({{origin}}/docs/cloak/claude-code) for the 5-minute setup and [Wallet security & recovery]({{origin}}/docs/cloak/wallets) for zkAPI on-chain deposit correlation limits.

## Reproducible Verification Commands

Run these read-only checks directly on your machine to verify binaries, egress blocking, clean-room repairs, agent identity, and Techtree proof artifacts without trusting marketing copy:

### 1. Verify Regents Cloak binary, signature, and TLS posture

```sh
shasum -a 256 "/Applications/Cloak.app/Contents/MacOS/RegentsCloak"
codesign -dvv --strict "/Applications/Cloak.app"
spctl --assess --type execute -vv "/Applications/Cloak.app"
cloak crypto-status --json
```

### 2. Verify Cloak Incognito pre-send secret blocking (`0 bytes sent`)

```sh
# Replace cloak-... with a Connected App key created in Settings -> Connected Apps.
# Expect HTTP 400 secret_blocked (or interactive Private Data Mask alert block) with 0 upstream bytes sent.
SYNTHETIC_KEY="sk_live_""51synthetic0000000000000000"
curl -i http://127.0.0.1:8742/v1/messages \
  -H "x-api-key: cloak-..." \
  -H "anthropic-version: 2023-06-01" \
  -H "content-type: application/json" \
  -d "{\"model\":\"auto\",\"max_tokens\":16,\"messages\":[{\"role\":\"user\",\"content\":\"Test key ${SYNTHETIC_KEY}\"}]}"
```

### 3. Verify `regents defend` offline recipes and clean-room reproduction

```sh
regents defend recipes --json
regents defend preview record.json --json
regents defend reproduce record.json --repo /path/to/local/repo --json
```

### 4. Verify local SIWA posture and Techtree proofs

```sh
regents doctor --json
regents whoami --json
regents techtree proof verify proof.json
```
