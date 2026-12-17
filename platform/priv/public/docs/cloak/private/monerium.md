> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

**Monerium** (**Private → Monerium**) connects **Monerium API v2** inside Regents Cloak to bridge **SEPA Instant IBAN ↔ EURe** across **Gnosis**, **Base**, **Ethereum**, and **Polygon**—linking directly with **Safe v1.4.1** and Cloak Private Funds using local **ERC-7730 clear-signing**, zero-key-exposure OAuth 2.0 PKCE, and durable anti-double-send journaling.

> **Identity & Custody Honesty (`0.11.6`):**
> - **Identity-linked fiat rail:** SEPA Instant IBAN transfers require a verified Monerium account and are **not anonymous**. Both Monerium and participating banks see your identity and counterparty IBAN details.
> - **Zero-key-exposure linking:** Cloak links accounts via **OAuth 2.0 PKCE** and **`EIP-4361` Sign-In With Ethereum (SIWE)** ownership messages without storing client secrets or exposing wallet private keys to agents.
> - **Sandbox & Production separation:** Supports both Monerium **Sandbox** and **Production** API environments with separate default daily spend limits.
> - **Security Profile gating:** Blocked under **Local only** and **Offline Session**; not yet independently audited.

## Key Safeguards

1. **Local ERC-7730 Clear-Signing:** Before you approve an outgoing `EURe → SEPA Instant` redemption, Cloak parses and renders every field locally (counterparty name, normalized IBAN, exact EUR cent amount, chain, and risk flags) and binds the signature to `ApprovalBindingV3` and live `PolicyEpochStore` posture.
2. **Pre-Broadcast Anti-Double-Send Journal:** `MoneriumJournal` durably records prepared intents *before* submitting an order. If an HTTP response is ambiguous or Cloak restarts mid-flight, startup reconciliation flags interrupted intents so you inspect them before retrying—never blindly broadcasting a duplicate wire.
3. **Separate Durable Accounting Ledger:** `MoneriumAccountingLedger` tracks daily spend caps independently from clearable UI display history (`clear_monerium_display_history` never resets your daily limit), and all reads are strictly side-effect free.
4. **Strict Validation:** Validates and normalizes IBANs and EVM addresses locally before drafting orders, formats exact integer EUR cents (never floats), and rejects unauthorized API origins or oversized responses.

## Four Local-Only `cloak_monerium_*` MCP Tools

Local coding agents on `http://127.0.0.1:8742/v1/context/mcp` get read and draft-only access in the `monerium` domain:

- `cloak_monerium_status` — reports session status, environment (`sandbox` / `production`), linked chains, and daily spend limit summary.
- `cloak_monerium_list_ibans` — lists linked Monerium IBANs (read-only).
- `cloak_monerium_list_orders` — lists recorded EURe / SEPA Instant orders (read-only).
- `cloak_monerium_draft_sepa_order` — stages an unapproved outgoing `EURe → SEPA Instant` wire intent for human clear-sign review; agents can never sign or submit wires autonomously.

## Try combining with…

- [Private Funds & Guardrails](/docs/cloak/private) — overview of all Cloak Private rails, audit status, and guardrails.
- [Gnosis VPN (HOPR Mixnet)](/docs/cloak/private/gnosis-vpn) — Gnosis Chain (`100`) mixnet rail in the Private workspace.
- [Wallet Security & Recovery](/docs/cloak/wallets) — understand `.cloakvault` backup boundaries and Safe v1.4.1 / ERC-7730 clear-signing.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Code paths:** `core/crates/cloak-core/src/monerium/{mod,client,journal,mcp,policy,types}.rs`, `core/crates/cloak-ffi/src/dispatch/monerium.rs`, `app/Sources/CloakChat/MoneriumCore.swift`, `app/Sources/RegentsCloak/Monerium/{MoneriumStore,MoneriumWorkspaceView}.swift`.
- **Supported chains & protocol:** Monerium API v2 (`SEPA Instant IBAN <-> EURe`) across **Gnosis**, **Base**, **Ethereum**, and **Polygon**; `Sandbox` and `Production` environments; OAuth 2.0 PKCE + `EIP-4361` SIWE ownership linking.
- **Security invariants:** Local ERC-7730 clear-signing previews, `ApprovalBindingV3` + live `PolicyEpochStore` revalidation, durable pre-broadcast `MoneriumJournal` with startup reconciliation for ambiguous HTTP statuses, independent `MoneriumAccountingLedger` (integer EUR cents), and side-effect-free reads.
- **MCP domain (`monerium`, 4 local-only tools):** `cloak_monerium_status`, `cloak_monerium_list_ibans`, `cloak_monerium_list_orders` (read), `cloak_monerium_draft_sepa_order` (propose-only).
- **Platform status (`0.11.6`):** Added to Cloak `0.11.6`; not yet independently audited. SEPA Instant / IBAN flows are identity-linked fiat transfers, not anonymous.

</details>
