> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

In Cloak **0.10.6**, Secret Tripwire has been unified and renamed **Private Data Mask**—paired with a **3-Layer Two-Way Disclosure Firewall** and automatic **Spend Guardrails (`SpendLedger`)** across Cloud Chat, Connected Apps (Cloak Incognito), Guest Agent microVMs, and Taskmarket deliverables.

> **How Privacy Firewall connects Cloak's five pillars:** Every layer runs **strictly on your local computer** before a prompt or file routed through Cloak ever reaches **Private Cloud AI** or **Work (Taskmarket)**, automatically follows your **Security Settings** (`Local only` skips remote dispatch completely), governs every **Cloak Incognito** request on `127.0.0.1:8742`, protects on-device secrets from touching **Local Access**, and pairs with **Spend Guardrails** + **Shielded Grant Ledger** so proxied data and spend stay bounded.
>
> **Honest External-Agent Trust Boundary:** Cloak's Privacy Firewall governs inference traffic routed through **`http://127.0.0.1:8742`** and context calls through **`/v1/context/mcp`**. An external coding agent's own host shell commands, filesystem reads, and direct non-proxy network calls remain **outside Cloak's inference proxy** unless separately sandboxed. Privacy Shield reports what Cloak detected and replaced—not a mathematical proof that freeform prose cannot identify you.

## 3-Layer Two-Way Disclosure Firewall

When data crosses outbound to cloud inference or external Taskmarket endpoints—or returns as inbound artifacts/replies—Cloak runs three deterministic and neural inspection stages:

1. **Layer 1 — Deterministic Secret Hard-Block (`0 Bytes Sent`) & Binary Safety:**
   - Scans every outbound payload (and staged upload bytes) for PEM private keys, cloud/AI API keys (`sk-…`, `ghp_…`, AWS, Stripe), JWTs, raw EVM/SOL hex private keys, BIP-39 mnemonic phrases, PGP blocks, `Authorization: Bearer` headers, `.env` credential assignments, and raw binary/invalid UTF-8 uploads where plain text is expected.
   - **Pre-send action:** Pops Cloak's interactive **Private Data Mask** alert with three choices: **Block** (`HTTP 400 secret_blocked`, `0 bytes sent`), **Scrub & Send**, or **Reroute Local ($0)**. Caught raw credentials are **never** rehydrated in returned replies.
2. **Layer 2 — Reversible Rewrite + Rehydration Masking & Private Words:**
   - Replaces deterministic PII and environment artifacts—absolute local file paths (such as `/Users/name/…`, without swallowing trailing sentence periods), email addresses (requiring alphabetic RFC 1123 TLDs so semver specs like `pkg@1.2.3` are never mis-redacted), Ethereum/EVM wallet addresses, ENS names, non-loopback IP addresses, and custom **Global + Project Private Words**—with consistent temporary in-memory placeholders (`[PATH_1]`, `[EMAIL_1]`, `[TERM_1]`).
   - **Strict Asymmetric Rehydration:** When the model responds, Cloak restores `[PATH_1]` and `[EMAIL_1]` **only inside human-facing prose replies**, **never** inside structured `tool_calls` arguments or for blocked secrets—preventing prompt-injected tool calls from exfiltrating hidden originals.
   - Normalization passes catch obfuscated host paths, home directories, and wallet substrings even across encodings (`taskmarket_disclosure.rs`).
3. **Layer 3 — On-Device Neural PII (`NewmeanPII`, Blocks on Error) & Submission Quarantine:**
   - Opt-in **NewmeanPII** (`12.1 MB`, SHA-256 verified) runs pure-native CPU/NEON named-entity recognition locally (~10–15 ms) to catch names, organizations, and freeform personal details missed by regex rules.
   - **Blocks by Default on Error:** If `NewmeanPII` fails to initialize or isn't loaded while enabled, cloud requests halt (`HTTP 503 neural_pii_unavailable`) rather than leaking uninspected text. Only if you explicitly switch **When unavailable** to **Degraded (regex-only)** does Cloak fall back to Layers 1–2 and attach response header `X-Cloak-Privacy-Mode: degraded-regex-only`. Automatically skipped on `Local ($0)` so local offline chats never stall.
   - **Inbound Submission Quarantine (Work / Taskmarket):** External worker submissions are downloaded into isolated quarantine (`cloak_tm_inspect_submission`), checked against executable/hostile prompt-injection signatures (`IndirectPromptInjection`), and displayed framed as untrusted data.

## Firewall Presets & Built-In Firewall Test Sheet

Under **Settings → General → Firewall** or **Apps → Cloak Firewall**:
- Toggle **Private Data Mask** ON/OFF with 1 click and select a balanced preset (**Standard**, **Strict**, or **Custom**).
- Use the interactive **Firewall Test Sheet** right inside Settings to paste synthetic test secrets, Private Words, or paths and watch exactly what gets **Blocked**, **Masked & Rehydrated**, or **Flagged by Neural PII**—without hitting any remote server.
- Review live **Original vs. Sent** diffs in **Live Traffic (`CloudRequestInspectorSheet`)** across the latest in-memory inspected turns (`0` prompt logs written to disk).

## Spend Guardrails (`SpendLedger`) & Shielded Grant Ledger

Privacy without budget protection lets a stuck agent loop burn your balance in minutes:
- **Global & Per-App USD Caps:** Configure **per-request**, **daily**, and **calendar-month** USD ceilings globally and inside every Connected App's **Rules…**.
- **Corrupt-Ledger Quarantine (`503 spend_ledger_corrupted`):** If `spend-receipts.json` is unreadable or tampered with, Cloak refuses to invent a fresh allowance—it quarantines the corrupted file to an owner-only `.corrupt-*.json` backup, drops remaining budget to `$0`, blocks paid routes (`HTTP 503 spend_ledger_corrupted`), and requires explicit **Reveal Backup** / **Reset Ledger & Resume** confirmation.
- **Taskmarket Margin Guard & Shielded Grant Ledger:** Automatically tracks real API token cost vs bounty payout in Work and enforces host-derived grant locks (`ShieldedGrantLedger.tla`) so agent requests cannot silently exceed approved grants.

> **Windows & Linux Note:** Cloak `0.11.5` shares the exact same hardened Rust 3-layer firewall (`cloak-core`), `NewmeanPII` detector, **Firewall Test Sheet**, remote MCP response scrubbing, and strict `SpendLedger` guardrails across **macOS, Windows, and Linux**. Note that `Neural PII` CPU SIMD paths run cleanly on x64 and ARM64 across all three desktop OSes.

## Use Cases

### Use Case 1: Accidentally Pasting an `.env` Secret Into a Coding Agent
While debugging in Claude Code or OpenCode, you paste an environment snippet containing a live database URI or AWS secret. Layer 1 catches it locally, halts dispatch (`400 secret_blocked`, `0 bytes sent`), and lets you click **Reroute Local ($0)** so your local model inspects it safely offline.

### Use Case 2: Keeping Client Names & Local Folder Structures Out of Cloud Logs
Add a client's codename and domain to a [Project Profile](/docs/cloak/local/projects)'s Private Terms. Layer 2 replaces your `/Users/alex/Clients/AcmeCorp` path and client name with `[PATH_1]` and `[TERM_1]` outbound, letting frontier cloud models reason over code architecture cleanly while Cloak restores prose readability on return.

### Use Case 3: Safe Requester Review of External Taskmarket Deliverables
Before reviewing an untrusted file submitted on Taskmarket, Cloak's inbound firewall quarantines binaries, validates SHA-256 digests, and flags prompt-injection payloads trying to trick your local agent into invoking `cloak_tm_propose_action`.

## Try combining with…

- [Projects](/docs/cloak/local/projects) — organize per-repo Private Words lists linked to individual Connected Apps.
- [Connected Apps & Cloak Incognito](/docs/cloak/apps) — enforce per-tool USD budgets alongside firewall rules.
- [Taskmarket: Request & Complete Work](/docs/cloak/work/taskmarket) — see two-way disclosure screening and Margin Guard working in paid agent bounties.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Three firewall layers:**
  1. Deterministic secret/credential hard-block (`HTTP 400 secret_blocked`, `0 bytes sent`) + binary/UTF-8 safety (`taskmarket_disclosure.rs`).
  2. Reversible Rewrite + Rehydration alias placeholders (`paths`, `emails`, `EVM addresses`, `ENS`, non-loopback `IPs`, `Private Words`), restored strictly in assistant prose—never `tool_calls` arguments or blocked secrets.
  3. On-device `NewmeanPII` NER (`12.1 MB`, SHA-256 verified, blocks with `503 neural_pii_unavailable` on error; opt-in **Degraded (regex-only)** sets response header `X-Cloak-Privacy-Mode: degraded-regex-only`; bypassed on `Local ($0)`).
- **Ledger & Grant invariants (`SpendLedger`, `ShieldedGrantLedger.tla`):** Corrupt ledger quarantine → `$0` allowance (`503 spend_ledger_corrupted`); host-derived `GuardrailInput`; non-eviction of `Reserved`/`OutcomeUnknown`.
- **4-state status:** Active in `0.11.5` across macOS, Windows, and Linux (hardened in `0.11.5` with trailing-period home path regex fixes, RFC 1123 alphabetic email TLD checks, and remote MCP response scrubbing).

</details>
