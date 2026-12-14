> **Updated for Cloak {{cloak_docs_release}} Beta (Mac Stable: 0.10.10)**

Cloak's **Private** workspace tracks two emerging shielded-execution and post-quantum verification tracks behind strict sandbox and production-exclusion gates: **Aztec Stage 1** (sandboxed, testnet-only) and **Tacit & STARFISH V2** (dev preview).

> **Strict production exclusion & testnet honesty (`0.11.0` Beta):**
> - **Aztec Stage 1** is **sandboxed and testnet-only** (`AztecNetwork.isMainnetEnabled == false` unless built with an audited mainnet flag) and **strictly excluded from production `Cloak.app` bundles** (`scripts/verify_prod_exclusion.py`). Never send mainnet funds to a sandbox or testnet Aztec adapter.
> - **Tacit & STARFISH V2** is a **developer preview** using Aztec-compatible production bundle exclusion (`origin/feat/tacit-starfish-v2-macos`). Neither track has completed an independent third-party cryptographic audit.

## 1. Aztec Stage 1 (Sandboxed, Testnet-Only)

Landed on Cloak `origin/main` (`2dc590a7`..`bea32a9b`) for macOS Apple Silicon:

- **Sandboxed adapter & runtime pack (`AztecWalletEngine.swift`):** Runs out-of-process behind Darwin `realpath` Seatbelt path containment, `0o700` canonical state directories, bounded `64 KiB` poll/read caps, octal/IPv4 `inet_ntop` SSRF checks, and explicit memory zeroization on random key material (`Places.zeroize`).
- **Posture policy (`AztecBrokerPolicy`):** Enforces `effectiveSecurityProfile` and `Strict Offline Session` fail-closed (`Local only` and **Strict Offline Session** block all Aztec network access; `sandbox` allows loopback HTTP only, while `testnet` requires verified HTTPS / Tor transport policy with zero credentials in URLs).
- **Production exclusion (`verify_prod_exclusion.py`):** Mainnet is disabled at compile time (`#if CLOAK_AZTEC_MAINNET_AUDITED` off by default), and CI checks confirm zero unapproved Aztec artifacts ship inside production `Cloak.app` bundles.

## 2. Tacit & STARFISH V2 (Dev Preview)

Implemented on Cloak's `0.11.0` Beta dev-preview track (`origin/feat/tacit-starfish-v2-macos`):

- **Capabilities:** Surfaces a dedicated **Private → Tacit & STARFISH V2** workspace featuring a dual-leg **STARFISH** archive verifier (`StarfishArchiveReportDTO`), Swarm prover status, contract registry inspection (`TacitRegistrySnapshotDTO`), and **ERC-8810** post-quantum readiness checks.
- **Security & posture alignment:** Follows `effectiveSecurityProfile`, routes external links through `ExternalBrowserConfirmSheet`, integrates with Settings search (`priv.tacit`) and the descriptor-driven Private sphere gallery, and enforces **Aztec-compatible production bundle exclusion** so preview tooling never ships into production Stable builds.

## Try combining with…

- [Private Funds Overview & Guardrails](/docs/cloak/private) — compare live-capable Privacy Pools v2, RAILGUN preview, Zcash Testnet, and dev-gated tracks side by side.
- [Privacy Pools v2 Explained](/docs/cloak/private/privacy-pools-v2) — ASP-independent ragequit, unconditional verifier checks, and Base/L2 ENS over Tor.
- [Kohaku, PQAI & Agent Money](/docs/cloak/private/kohaku-pq-ethereum) — explore Cloak's dev-gated LeanSPHINCS and EIP-8141 Frame experiments.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Aztec Stage 1A code paths (`origin/main`):** `app/Sources/CloakChat/AztecWalletEngine.swift`, `app/Sources/CloakSupervisor/{Manifest,RuntimePackManager}.swift`, `scripts/verify_prod_exclusion.py`. Compile flag: `CLOAK_AZTEC_MAINNET_AUDITED` (off in all builds).
- **Tacit & STARFISH V2 code paths (`feat/tacit-starfish-v2-macos`):** `PrivateFundsLifecycle.swift` (`.tacit`), `TacitSession.swift`, `ShieldedWalletView.swift`, `SettingsChrome.swift` (`priv.tacit`).
- **Honest status:** Aztec Stage 1 is sandboxed, testnet-only, and excluded from production `Cloak.app` bundles. Tacit & STARFISH V2 is a dev preview with Aztec-compatible production exclusion. Neither track supports live production mainnet custody.

</details>
