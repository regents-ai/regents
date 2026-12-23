> **Cloak 0.11.x guide** · [Mac {{cloak_docs_release}}](/docs/cloak#mac-beta)

**Mac beta.** Open **Cloud → Pearl** to check the connection, choose a model and try a prompt. Review limits and receipts there before connecting a coding app.

**Pearl Inference Platform** (**Cloud AI → Pearl** in Cloak `0.11.0` Beta) connects prepaid USD Pearl Inference endpoints—**Global**, strict **Enterprise EU**, or explicit HTTPS custom enterprise hosts—through Cloak's local Privacy Shield, dynamic `GET /models` catalog, local bounded JSON Schema validation, safe tool-call approval gate, and localhost OpenAI-compatible broker without ever exposing `sk-prl-infapi-…` keys to coding agents.

> **Honest scope & retention boundary (`0.11.5` 3-OS Parity):**
> - **Strictly inference only:** Cloak's Pearl integration strictly excludes Pearl Protocol L1 PoUW blockchain, node operation, `$PRL` wallets, SPV clients, mining, and dedicated compute provisioning.
> - **Retention & privacy posture:** Direct cloud host (`servingHostOnly` plaintext access), persistent API key (`sk-prl-infapi-…`), no hardware TEE attestation (`verificationStatus: none`). Cloak cannot verify your Pearl account's `Store prompts` setting via API and always surfaces **`Store prompts: Unknown / user declared`** (check your setting at [platform.pearlresearch.ai ↗](https://platform.pearlresearch.ai) via confirmed browser link).
> - **Platform rollout & `0.11.5` upgrades:** Ships across macOS `0.11.5` Stable and Windows/Linux `0.11.5` Beta with native virtualized scrolling, inline filters, Action-Graph UX (zero pagination footers), hardened pre-await concurrency, and stricter EU/Global residency checks over shared Rust `cloak-core::pearl`, `cloak-door`, `app_platform::DOMAIN_REGISTRY` (`cloak_pearl_*`), FFI, CLI (`cloak pearl`), and cross-OS Tauri layers.

## Top Stories (Human + Agent)

1. **Let coding agents use Pearl while you hold the key and limits (`Work → Pearl`):** Paste your `sk-prl-infapi-…` key once and click **Save Key** to seal it in macOS Keychain (`sh.regents.cloak.pearl`) with an explicit `PrivacyShield` leak rule. Under **1-Click Coding Agent Localhost Wiring**, click **Connect via Cloak** beside **OpenCode**, **Aider**, **Continue**, or **Cline** to mint an isolated `cloak-…` local pass on `http://127.0.0.1:8742/v1` (with config backup so **Disconnect** restores cleanly). In **Safe Tool-Call Gate & Approval Queue** (`cloak_pearl_check_tool_call`), read-only calls auto-allow, secret-bearing arguments are blocked immediately, and mutating or high-risk calls (`write_file`, `shell_exec`, `delete`, `deploy`, `push`) pause until you click **Approve (Touch ID)** or **Deny**. Set **Daily Cap ($)** (`$25.00` default), **Per-Req ($)** (`$2.00` default), and **Concurrency** (`1–16`), then click **Save Limits**.
2. **Keep EU traffic in the EU — with zero silent fallback (`Cloud → Pearl`):** Choose **Global** (`inference.pearlresearch.ai/v1`), **Enterprise EU** (`inference-eu.pearlresearch.ai/v1`), or **Enterprise Custom HTTPS** (blocking `http://`, embedded credentials, query/fragments, path traversal, `localhost`, and private IPs). Cloak refuses all HTTP `3xx` redirects immediately, never falls back from Enterprise EU to Global or across providers, never substitutes a missing `404` model from live `GET /models`, stops hard on prepaid `HTTP 402`, blocks Pearl under **Local Mac only**, **zkAPI only**, and **Strict Offline Session**, and supports optional Tor routing that blocks clearnet fallback when Tor is stopped (**Start Tor** banner).
3. **Get schema-verified JSON, inline-only Vision, and predictable agent costs:** Choose **Validated JSON (Cloak)** to send `json_object` upstream and validate locally in Cloak's bounded Rust JSON Schema validator (max depth `32`, badged **`Validated by Cloak`** — optionally running at most 1 bounded repair turn within your spend cap, or testing offline at `$0` via **Validate JSON Locally** / `cloak pearl validate-json`). Attach images via **Choose Image…**, paste, or drag-and-drop as resized inline base64 data URIs (`png`/`jpeg`/`webp`/`gif`; remote `http(s)` image URLs are blocked before sending). Reasoning traces stay collapsible and excluded from follow-up turns so Pearl's prompt prefix cache stays warm; transient retries happen only before the first token (`Partial stream` / `Client stream stopped` never double-replay mid-answer), and up to 1,000 redacted local receipts export via **Export Redacted JSON…** with corrupt-file quarantine.

## Key Safeguards in Cloak's Pearl Integration

1. **Strict Regional Residency (Zero Silent EU → Global Fallback):**
   - **Global:** `https://inference.pearlresearch.ai/v1`
   - **Enterprise EU:** `https://inference-eu.pearlresearch.ai/v1`
   - **Enterprise Custom:** Explicit `https://` hosts only—Cloak rejects plaintext HTTP, URL userinfo, private/loopback IP literals, path traversal, and HTTP redirects immediately, and **never** falls back automatically from Enterprise EU to Global.
2. **Dynamic Model Catalog (`GET /models`):** Zero hardcoded model IDs. If an upstream model returns `404`, Cloak refreshes the catalog and stops until you pick another model rather than silently switching models.
3. **Prepaid USD Credits & Hard `402` Stop:** Funded directly at [platform.pearlresearch.ai](https://platform.pearlresearch.ai) (opened through `ExternalBrowserConfirmSheet`). On HTTP `402` (insufficient prepaid credit), Cloak stops immediately with zero auto-retry and zero cross-provider failover.
4. **Local JSON Schema Validation & Tool-Call Approval Gate:** Validate structured outputs locally against bounded JSON Schemas and review agent tool calls before execution, while routing OpenCode, Aider, Continue, Cline, or Claude Code through `127.0.0.1:8742` with your `sk-prl-infapi-…` key sealed in macOS Keychain.
5. **PolicyEpoch, Privacy Shield, Persistence & Tor Compliance:** Blocked immediately under `Local only`, `Anon only`, and **Strict Offline Session** (including automatic `offlineSessionEnforced` blocking in Pearl MCP); scans `systemPromptDraft` through Privacy Shield before send; persists `pearl_residency`, custom URL, and `pearl_tor` cleanly across `CloakConfig` and `CloudRouteSettings`; and when configured for Tor, requires an active bundled Tor circuit before sending.

## Setup & CLI Usage (`0.11.0` Beta)

1. Set **Connections** to **All modes** and confirm **Strict Offline Session** is off.
2. Open **Cloud AI → Pearl**, choose your region (**Global**, **Enterprise EU**, or **Enterprise Custom**), store your `sk-prl-infapi-…` key in Keychain, and click **Refresh Models**.
3. Use Pearl directly in **Chat**, wire coding agents via [Cloak Incognito](/docs/cloak/apps), or inspect from the CLI with `cloak pearl`.

## Try combining with…

- [Cloud AI Overview, Credits & Bridges](/docs/cloak/cloud) — compare Pearl alongside Cloak's 14 core cloud providers.
- [Connected Apps & Cloak Incognito](/docs/cloak/apps) — keep your Pearl API key out of local `.env` and IDE config files.
- [Private Data Mask & Guardrails](/docs/cloak/firewall) — run automatic secret blocking and PII redaction before prompts leave to Pearl.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Code paths & 6 MCP tools (`cloak_pearl_*`):** `core/crates/cloak-core/src/pearl/{mod.rs, catalog.rs, schema_tools.rs, mcp.rs}`, `core/crates/cloak-core/src/app_platform.rs` (`DOMAIN_REGISTRY`), `core/crates/cloak-door/src/providers/pearl.rs`, `core/crates/cloak-ffi/src/dispatch.rs` (`pearl.*`), `cloak pearl` CLI (`status`, `models`, `validate-json`, `receipts` with `--json`), macOS SwiftUI (`PearlStore.swift`, `PearlWorkspaceView.swift`). Read tools (`cloak_pearl_status`, `cloak_pearl_list_models`, `cloak_pearl_validate_json`, `cloak_pearl_check_tool_call`, `cloak_pearl_audit_receipts`) are local + remote-safe; `cloak_pearl_propose_run` is strictly local-only and blocked under Offline Session.
- **Endpoints & persistence:** `https://inference.pearlresearch.ai/v1` (Global), `https://inference-eu.pearlresearch.ai/v1` (Enterprise EU), explicit HTTPS Enterprise Custom (no HTTP, no userinfo, no private/loopback IPs, no redirects, zero EU-to-Global fallback). `pearl_residency`, custom URL, and `pearl_tor` persist in `CloakConfig` and `CloudRouteSettings`; `systemPromptDraft` scans through Privacy Shield and MCP enforces `offlineSessionEnforced` by blocking all calls when offline.
- **Mandatory honesty disclosures:** Always report `Store prompts: Unknown / user declared`; hard stop on HTTP `402` with zero cross-provider failover; excludes Pearl L1 blockchain, mining, SPV, and `$PRL` wallets; local JSON validation is badged `Validated by Cloak` (not upstream grammar enforcement); clicking Stop (`Esc`) aborts locally while upstream may settle tokens already generated.
- **Status:** Live on Cloak `0.11.0-1188` Mac Beta (`origin/beta`, Pearl v2); shared Rust core/door/CLI compile cross-platform while Windows/Linux UI follows macOS stabilization.

</details>
