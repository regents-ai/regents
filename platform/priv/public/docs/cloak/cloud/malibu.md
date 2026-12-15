> **Updated for Cloak {{cloak_docs_release}} (Mac Beta · 0.11.1 Mac Stable & Win/Linux Beta)**

**Malibu (`api.malibu.tech/v1`)** (**Cloud AI → Malibu** in Cloak `0.11.0` Beta) connects Malibu's OpenAI-compatible Apple Silicon inference network through Cloak's local Privacy Shield, Spend Guardrails, and localhost gateway (`127.0.0.1:8742`) without exposing your `mp_…` API key to local coding agents.

> **Honest Privacy & Eligibility Disclosure:**
> - **No TEE / Plaintext Serving Hosts:** Serving hosts on Malibu read plaintext requests; relay-blind encryption and compute-integrity proofs are currently unavailable (`plaintextAccess: gatewayAndServingHost`, `verificationStatus: none`).
> - **Explicit Opt-In Only (Never Silent Free-Tier Fallback):** New Malibu accounts include 1M free tokens/day on `GLM 5.3 Flash Uncensored`, but Cloak **never** auto-routes or fails over confidential threads onto Malibu — even after successful Privacy Shield redaction.
> - **Opt-In Cohort Attribution:** Affiliate/referral attribution is **OFF by default**, strictly blocked under `Local only`, `Anon only`, and strict-ZDR policies, uses an application-cohort value rather than a persistent user/device ID, and is decoupled from route eligibility and ranking.

## Top Stories (Human + Agent)

1. **Share one Keychain-sealed Malibu key across Chat and coding agents:** Store your Malibu `mp_…` API key once in macOS Keychain (`sh.regents.cloak.malibu`) so Cloak Chat, Claude Code, Codex, OpenCode, Pi, and Hermes route through Cloak Incognito (`127.0.0.1:8742`) behind local Privacy Shield scrubbing and spend limits without ever reading your raw key. Use Malibu's models explicitly—including the 1M free tokens/day tier on `GLM 5.3 Flash Uncensored`—and jump straight between **Work → Malibu** and **Cloud AI → Malibu** via **Set Up Cloud API** / **Cloud API Ready**.
2. **Plain-English privacy disclosures and zero silent failover:** Cloak states upfront that Malibu serving hosts read plaintext prompts (no hardware enclave) and records `verificationStatus: none` in exported [Observation Receipts](/docs/cloak/trust-and-receipts). **Local only**, **Anon only**, and **Offline Session** block Malibu automatically, and Cloak never silently fails over confidential or hardware-attested threads onto Malibu—even after local Privacy Shield redaction.
3. **Opt-in cohort attribution kept strictly off route ranking:** Optional referral attribution stays off by default, stays blocked under private or strict-ZDR modes, sends only an app-level cohort value (never a user or device ID), and never influences route ranking.

## Key Safeguards

1. **Keychain-Sealed Credentials:** Store your `mp_…` API key in macOS Keychain (`sh.regents.cloak.malibu`) so agents connect via `127.0.0.1:8742` without touching raw credentials.
2. **Posture Enforcement:** Blocked fail-closed under `Local only`, `Anon only`, and **Strict Offline Session**.
3. **Bounded Receipts:** Malibu turns record `verificationStatus: none` and explicit non-TEE provenance in exported [Observation Receipts](/docs/cloak/trust-and-receipts).

## Try combining with…

- [Malibu Work Host Workbench](/docs/cloak/work/malibu) — coordinate Malibu local provider serving under Cloak's `MemoryGovernor`.
- [Cloud AI Overview](/docs/cloak/cloud) — compare Malibu against NEAR AI E2EE TEE, Orbio Incognito, Phala, Pearl, and zkAPI.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Upstream & local proxy contract:** `https://api.malibu.tech/v1` (OpenAI-compatible) accessed by local tools through Cloak Incognito at `http://127.0.0.1:8742` while keeping `mp_…` credentials sealed in Keychain (`sh.regents.cloak.malibu`).
- **Observed privacy properties:** `plaintextAccess: gatewayAndServingHost`, `verificationStatus: none` (no TEE attestation or relay-blind encryption); strictly explicit opt-in and never auto-selected or failed over onto even after local Privacy Shield redaction.
- **Posture & attribution gates:** Blocked fail-closed (`403 security_profile_blocked`) under `Local only`, `Anon only`, and `Strict Offline Session`. Cohort attribution is OFF by default, uses an application-cohort value (no persistent user or device ID), and is decoupled from route ranking and eligibility.
- **Platform & failover status (`0.11.0-1188` Mac Beta):** `Cloud AI → Malibu` is live on macOS; Windows, Linux, and mobile do not ship the Malibu workspace yet. Two-stage property-matched failover (`core/crates/cloak-core/src/route_eligibility.rs`) is implemented and unit-tested, queued for live router wiring; check live capability `statusTier` at `/cloak/capabilities.json` or locally via `cloak capabilities --json`.

</details>
