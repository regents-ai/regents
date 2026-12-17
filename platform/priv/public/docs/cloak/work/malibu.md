> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

**Malibu** connects Apple Silicon inference and local host coordination into one place inside Cloak—giving you both **Cloud AI → Malibu** (`api.malibu.tech/v1`) for OpenAI-compatible inference and **Work → Malibu** (`macprovider-cli`) for running a verified local Apple Silicon provider host under Cloak's security and memory controls.

> **Mandatory Disclosure & Platform Scope:**
> - **Pre-beta credits only; USDC payouts are not live.** Do not expect guaranteed yield or cashout. Cloak makes no ROI or projected-earnings claims and separates settled **USDC (Base)** payouts from **MALIBU beta points** so points never appear as cash balance.
> - **No TEE / Plaintext Cloud Serving:** Serving hosts on Malibu read plaintext prompts (`plaintextAccess: gatewayAndServingHost`, `verificationStatus: none`). Cloak never silently fails over confidential or hardware-attested threads onto Malibu—even after Privacy Shield redaction.
> - **macOS-First:** Both **Cloud AI → Malibu** and **Work → Malibu** are live on Apple Silicon macOS. Windows, Linux, and mobile do not ship the Malibu workspace yet.

## Part 1: Malibu Cloud Inference (`Cloud AI → Malibu`)

Connect Malibu's OpenAI-compatible Apple Silicon inference network (`https://api.malibu.tech/v1`) behind Cloak's Privacy Shield, Spend Guardrails, and localhost gateway (`127.0.0.1:8742`) without exposing your raw API key to coding tools.

### 1. Share one Keychain-sealed `mp_…` key across Chat and coding agents

Store your Malibu `mp_…` API key once in macOS Keychain (`sh.regents.cloak.malibu`). Cloak Chat, Claude Code, Codex, OpenCode, Pi, and Hermes then call Malibu through Cloak Incognito (`127.0.0.1:8742`) with local secret blocking and spend caps—never reading your raw key. You can use Malibu models explicitly (including new accounts' 1M free tokens/day tier on `GLM 5.3 Flash Uncensored`) and move between **Work → Malibu** and **Cloud AI → Malibu** with **Set Up Cloud API** / **Cloud API Ready**.

### 2. Explicit opt-in, clear receipts, and default-off attribution

- **No Silent Free-Tier Fallback:** Cloak requires explicit opt-in and never auto-routes confidential threads onto Malibu. Exported [Observation Receipts](/docs/cloak/trust-and-receipts) record `verificationStatus: none` and non-TEE provenance transparently.
- **Security Profile Enforcement:** Switching to **Local only**, **Anon only**, or turning on **Strict Offline Session** blocks Malibu immediately (`403 security_profile_blocked`). Optional Tor routing is available in **All modes**.
- **Opt-In Cohort Attribution:** Referral attribution stays **OFF by default**, stays blocked under private or strict-ZDR policies, uses an app-level cohort value rather than a user or device ID, and never affects route ranking.

## Part 2: Malibu Work Host (`Work → Malibu`)

**Work → Malibu** manages the external Malibu provider CLI (`macprovider-cli`) through Cloak's shared **`WorkHostPrimitives`** verification, posture enforcement, resource arbitration, and owner-approval controls—without bundling proprietary third-party binaries inside Cloak.

### 1. Verify binaries and inspect installers before running anything

Instead of piping an unverified script into `bash`, Cloak checks `~/macprovider/macprovider-cli` first with `O_NOFOLLOW`, owner-only directory checks, Apple Developer ID verification (`Team YF7XNRJUG4`, `live.malibu.provider.cli`), and Hardened Runtime before running any command.

- Click **Fetch & Inspect install.sh** to save the installer to a private file, inspect its SHA-256 hash and `bash -n` syntax check without executing it, and confirm **Run --dry-run** or **Run Verified Script** yourself.
- Store your `MAL1-…` invite token with **Save to Keychain**. Cloak passes it only via zeroized `0600` ephemeral files (`MACPROVIDER_REFERRAL_CODE_FILE`), never logs or echoes it, and rejects raw invite tokens in MCP tool inputs.

### 2. Live pool telemetry and honest dual-axis accounting

Click **Refresh** on **Live Network Pool** to inspect ready hosts, free slots, median time to first token, decode speed, and 24-hour uptime directly from Malibu. Cloak keeps **settled Base USDC payouts**, **MALIBU beta points**, and **advertised/estimated yields** strictly separated.

### 3. Universal memory arbitration (`MemoryGovernor`) & local-only MCP

Cloak's `MemoryGovernor` enforces budget admission across heavy models and implements the 5-tier `LeasePriority` / `WorkLeaseKind` coordination contract (live Work-host caller wiring is queued; check [`/cloak/capabilities.json`](/cloak/capabilities.json)):
- **Single-Lease Default:** At most **1 active background GPU-serving lease** (`Darkbloom`, `Antseed`, or `Malibu`) runs at once under `WorkLeaseKind`.
- **Foreground Priority:** Interactive Chat (`ForegroundUser`) and active coding agents (`InteractiveAgent`) preempt checkpointable background leases while keeping non-preemptible provers and approval headroom protected.
- **Local-Only MCP (`cloak_malibu_describe`, `cloak_malibu_host_status`):** Connected local coding agents can inspect host status read-only locally, while Remote MCP Bridge requests are blocked with `-32003` and raw invite keys are rejected in tool inputs.

## Try combining with…

- [Cloud AI Overview](/docs/cloak/cloud) — compare Malibu against NEAR AI E2EE TEE, Orbio Incognito, Phala, Pearl Inference, and zkAPI.
- [Darkbloom: Earn When Idle](/docs/cloak/work/darkbloom) & [Antseed Colony](/docs/cloak/work/antseed) — compare Cloak's other Apple Silicon serving and P2P work integrations.
- [Arkhai SCM](/docs/cloak/work/arkhai), [IMD](/docs/cloak/work/imd) & [POIDH](/docs/cloak/work/poidh) — explore Cloak's other Work integrations.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Code paths:** `MalibuContract.swift`, `MalibuWorkspaceView.swift`, `WorkHostPrimitives`, `core/crates/cloak-core/src/memory_governor.rs`, `core/crates/cloak-core/src/route_eligibility.rs`.
- **Cloud contract:** `https://api.malibu.tech/v1` (OpenAI-compatible) via Cloak Incognito (`http://127.0.0.1:8742`), `mp_…` sealed in macOS Keychain (`sh.regents.cloak.malibu`), `plaintextAccess: gatewayAndServingHost`, `verificationStatus: none`, blocked (`403 security_profile_blocked`) under `Local only`, `Anon only`, and `Strict Offline Session`. Cohort attribution is OFF by default and decoupled from route ranking.
- **Work host contract:** Verifies `~/macprovider/macprovider-cli` via `O_NOFOLLOW`, owner-only directory check, and Apple Developer ID (`Team YF7XNRJUG4`, `live.malibu.provider.cli`). Invite keys (`MAL1-…`) stay in Keychain and transfer only via zeroized `0600` `MACPROVIDER_REFERRAL_CODE_FILE`. Parse-only `bash -n` + SHA-256 staging is live for `Fetch & Inspect install.sh`.
- **MCP tools (`malibu` domain):** `cloak_malibu_describe`, `cloak_malibu_host_status` (strictly read-only locally; blocked `-32003` over Remote MCP Bridge leases; raw invite keys rejected in inputs).
- **Mandatory honesty notice:** `"Pre-beta credits only; USDC payouts are not live. Do not expect guaranteed yield or cashout. No ROI or projected-earnings claims."` `MemoryGovernor::try_acquire_work_lease` and two-stage property-matched failover (`route_eligibility.rs`) are implemented and unit-tested, queued for live router/caller wiring (`implemented`, not yet `enforced` in `/cloak/capabilities.json`).

</details>
