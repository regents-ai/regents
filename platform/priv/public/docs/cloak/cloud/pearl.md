> **Updated for Cloak {{cloak_docs_release}} Beta (Mac Stable: 0.10.10)**

**Pearl Inference Platform** (**Cloud AI → Pearl** in Cloak `0.11.0` Beta) connects prepaid USD Pearl Inference endpoints—**Global**, strict **Enterprise EU**, or explicit HTTPS custom enterprise hosts—through Cloak's local Privacy Shield, dynamic `GET /models` catalog, local bounded JSON Schema validation, safe tool-call approval gate, and localhost OpenAI-compatible broker without ever exposing `sk-prl-infapi-…` keys to coding agents.

> **Honest scope & retention boundary (`0.11.0` Beta):**
> - **Strictly inference only:** Cloak's Pearl integration strictly excludes Pearl Protocol L1 PoUW blockchain, node operation, `$PRL` wallets, SPV clients, mining, and dedicated compute provisioning.
> - **Retention disclosure:** Cloak cannot verify your Pearl account's `Store prompts` setting via API and always surfaces **`Store prompts: Unknown / user declared`**.
> - **Platform rollout:** Live on Cloak `0.11.0` Beta (`origin/beta`, macOS-first) over shared Rust `cloak-core::pearl`, `cloak-door`, `app_platform::DOMAIN_REGISTRY` (`cloak_pearl_*`), FFI, CLI (`cloak pearl`), and Tauri compatibility layers.

## Key Safeguards in Cloak's Pearl Integration

1. **Strict Regional Residency (Zero Silent EU → Global Fallback):**
   - **Global:** `https://inference.pearlresearch.ai/v1`
   - **Enterprise EU:** `https://inference-eu.pearlresearch.ai/v1`
   - **Enterprise Custom:** Explicit `https://` hosts only—Cloak rejects plaintext HTTP, URL userinfo, private/loopback IP literals, path traversal, and HTTP redirects fail-closed, and **never** falls back automatically from Enterprise EU to Global.
2. **Dynamic Model Catalog (`GET /models`):** Zero hardcoded model IDs. If an upstream model returns `404`, Cloak refreshes the catalog and fails closed requiring explicit reselection rather than silently switching models.
3. **Prepaid USD Credits & Hard `402` Stop:** Funded directly at [platform.pearlresearch.ai](https://platform.pearlresearch.ai) (opened through `ExternalBrowserConfirmSheet`). On HTTP `402` (insufficient prepaid credit), Cloak stops immediately with zero auto-retry and zero cross-provider failover.
4. **Local JSON Schema Validation & Tool-Call Approval Gate:** Validate structured outputs locally against bounded JSON Schemas and review agent tool calls before execution, while routing OpenCode, Aider, Continue, Cline, or Claude Code through `127.0.0.1:8742` with your `sk-prl-infapi-…` key sealed in macOS Keychain.
5. **PolicyEpoch, Privacy Shield, Persistence & Tor Compliance:** Blocked immediately under `Local only`, `Anon only`, and **Strict Offline Session** (including fail-closed `offlineSessionEnforced` enforcement in Pearl MCP); scans `systemPromptDraft` through Privacy Shield before send; persists `pearl_residency`, custom URL, and `pearl_tor` cleanly across `CloakConfig` and `CloudRouteSettings`; and when configured for Tor, requires an active bundled Tor circuit before sending.

## Setup & CLI Usage (`0.11.0` Beta)

1. Set **Connections** to **All modes** and confirm **Strict Offline Session** is off.
2. Open **Cloud AI → Pearl**, choose your region (**Global**, **Enterprise EU**, or **Enterprise Custom**), store your `sk-prl-infapi-…` key in Keychain, and click **Refresh Models**.
3. Use Pearl directly in **Chat**, wire coding agents via [Cloak Incognito](/docs/cloak/apps), or inspect from the CLI with `cloak pearl`.

## Try combining with…

- [Cloud AI Overview, Credits & Bridges](/docs/cloak/cloud) — compare Pearl alongside Cloak's 14 core cloud providers.
- [Connected Apps & Cloak Incognito](/docs/cloak/apps) — keep your Pearl API key out of local `.env` and IDE config files.
- [Private Data Mask & Guardrails](/docs/cloak/firewall) — run fail-closed secret blocking and PII redaction before prompts leave to Pearl.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Code paths:** `core/crates/cloak-core/src/pearl/{mod.rs, catalog.rs, schema_tools.rs, mcp.rs}`, `core/crates/cloak-core/src/app_platform.rs` (`DOMAIN_REGISTRY` `cloak_pearl_*`), `core/crates/cloak-door/src/providers/pearl.rs`, `core/crates/cloak-ffi/src/dispatch.rs` (`pearl.*`), `cloak pearl` CLI, macOS SwiftUI (`PearlStore.swift`, `PearlWorkspaceView.swift`).
- **Endpoints:** `https://inference.pearlresearch.ai/v1` (Global), `https://inference-eu.pearlresearch.ai/v1` (Enterprise EU), explicit HTTPS Enterprise Custom (no HTTP, no userinfo, no private/loopback IPs, no redirects, zero EU-to-Global fallback). `pearl_residency`, custom URL, and `pearl_tor` persist in `CloakConfig` and `CloudRouteSettings`; `systemPromptDraft` scans through Privacy Shield and MCP enforces `offlineSessionEnforced` fail-closed.
- **Mandatory honesty disclosures:** Always report `Store prompts: Unknown / user declared`; hard stop on HTTP `402` with zero cross-provider failover; excludes Pearl L1 blockchain, mining, SPV, and `$PRL` wallets.
- **Status:** Live on Cloak `0.11.0` Beta (`origin/beta`); not yet in Mac Stable `0.10.10`.

</details>
