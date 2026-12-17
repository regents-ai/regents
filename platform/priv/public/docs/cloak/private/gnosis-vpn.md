> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

**Gnosis VPN** (**Private → Gnosis VPN**) integrates the **HOPR incentivized mixnet** (`gnosis_vpn-client` protocol v10) into Regents Cloak across macOS, Windows, and Linux—letting you verify client binaries, inspect node and Safe funding on Gnosis Chain, browse exit destinations, and switch routes under your live Cloak privacy posture.

> **Tor vs. HOPR Mixnet Boundary (`0.11.6`):**
> - **Separate transport layers:** Gnosis VPN routes traffic over the **HOPR incentivized mixnet**, distinct from Cloak's bundled Tor daemon (`tor 0.4.9.16`). Turning on Gnosis VPN does **not** substitute for Private Funds' mandatory Tor policy or `Anon only` Tor-only enforcement.
> - **Pinned external client:** Cloak discovers and verifies `gnosis_vpn-ctl`, `gnosis_vpn-root`, and `gnosis_vpn-worker` binaries against constant-time SHA-256 pins before execution and refuses mismatched or unverified binaries.
> - **Unconditional teardown:** Switching Cloak to **Local only**, enabling **Offline Session**, or triggering emergency lockdown unconditionally tears down active Gnosis VPN connections.

## Key Capabilities & Safeguards

1. **SHA-256 Binary Discovery & Protocol v10 Parsing:** Verifies `gnosis_vpn-ctl`, `gnosis_vpn-root`, and `gnosis_vpn-worker` locally and parses protocol v10 JSON and `sysexit` status codes—including `InUseByOtherUser` (`EX_NOPERM`) when another OS account holds the daemon.
2. **Gnosis Chain (`100`) Safe & Node Funding:** Displays Gnosis Chain Safe **`wxHOPR`** and node **`xDai`** balances using exact unsigned 128-bit integer wei formatting (never floating-point rounding), with direct links to your Safe Vault.
3. **Approval Binding & Monotonic State:** All reads are strictly side-effect free with monotonic revision tracking. State-changing route switches require **`ApprovalBindingV3`** and live **`PolicyEpochStore`** revalidation so stale proposals from an earlier privacy posture are rejected.
4. **Cross-Platform Desktop UI:** Ships native macOS SwiftUI (`GnosisVpnWorkspaceView`, with `isVisible` lifecycle handling and `PrivateFundsLifecycle` teardown) alongside Windows and Linux Tauri + React (`GnosisVpnView`) with virtualized destination lists and inline filtering.

## Four Local-Only `cloak_gnosis_vpn_*` MCP Tools

Local coding agents on `http://127.0.0.1:8742/v1/context/mcp` receive strictly read and draft-only access in the `gnosis_vpn` domain:

- `cloak_gnosis_vpn_status` — reports pinned binary status, active connection state, and current policy posture.
- `cloak_gnosis_vpn_destinations` — lists available HOPR exit destinations.
- `cloak_gnosis_vpn_funding` — reads Gnosis Chain (`100`) Safe `wxHOPR` and node `xDai` balances (exact integer formatting).
- `cloak_gnosis_vpn_propose_switch` — stages an unapproved destination switch proposal for human confirmation (`ApprovalBindingV3`); never switches tunnels autonomously.

## Try combining with…

- [Private Funds & Guardrails](/docs/cloak/private) — inspect all Cloak Private rails alongside Gnosis VPN and Monerium.
- [Monerium (SEPA Instant ↔ EURe)](/docs/cloak/private/monerium) — bridge EURe on Gnosis, Base, Ethereum, or Polygon with SEPA Instant IBANs.
- [Security Profiles & Sandboxing](/docs/cloak/settings/security) — see how `Local only` and `Offline Session` enforce unconditional teardown across every transport.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Code paths:** `core/crates/cloak-core/src/gnosis_vpn/`, `core/crates/cloak-ffi/src/dispatch/gnosis_vpn.rs`, macOS `GnosisVpnCore` / `GnosisVpnSession` / `GnosisVpnWorkspaceView`, Windows/Linux `windows/src-tauri/src/gnosis_vpn.rs` & `GnosisVpnView.tsx`.
- **Protocol & chain:** `gnosis_vpn-client` protocol v10 (pinned `gnosis_vpn-ctl`, `gnosis_vpn-root`, `gnosis_vpn-worker` via SHA-256); Gnosis Chain (`chainId: 100`) Safe `wxHOPR` and node `xDai` formatted with exact `u128` wei arithmetic.
- **Security invariants:** Side-effect-free reads, monotonic revisions, `ApprovalBindingV3` (`V3_REQUIRED_OPERATION_IDS`) + live `PolicyEpochStore` revalidation, unconditional teardown on `Local only`, `Offline Session`, and emergency lockdown, and explicit Tor-vs-HOPR boundary separation.
- **MCP domain (`gnosis_vpn`, 4 local-only tools):** `cloak_gnosis_vpn_status`, `cloak_gnosis_vpn_destinations`, `cloak_gnosis_vpn_funding` (read), `cloak_gnosis_vpn_propose_switch` (propose-only).
- **Platform status (`0.11.6`):** Added across macOS, Windows, and Linux; not yet independently audited.

</details>
