> **Cloak 0.11.x guide** · [Mac {{cloak_docs_release}}](/docs/cloak#mac-beta)

## Mac beta · Tacit

1. Open **Money → Tacit**. Start with a disposable test identity. Create an independent Starfish wallet, restore a backup or verify an Ethereum account. Each profile holds one Starfish wallet.
2. Choose **Back up…** and save the encrypted `.cloakstar` file. Store its password separately. Keep the original wallet until you’ve checked recovery. Use only one copy at a time.
3. In **Receive**, confirm the address fingerprint. Connect Tor and choose **Scan notes**. If Tor disconnects, reconnect and scan again.
4. Choose **Deposit**, **Send** or **Withdraw**. Check the asset, amount, destination and fee. Only the owner can approve an export. A local agent with permission can prepare a draft.

For **Tacit Pay**, check the address and ETH amount offline. If an agent sent a draft to your Inbox, compare the codes before continuing.

**Keep exported proofs private.** Someone with a proof may be able to spend the notes. An export does not sign, broadcast or confirm a transfer. After cancelling or interrupting an export, check saved files and reserved notes before trying again. [Read the Starfish recovery guide](https://github.com/regents-ai/cloak/blob/0.12.0-beta.4-2670/docs/tacit.md).

## Previews in 0.11.x

Cloak's **Private** workspace includes four public testnet/preview rails in **Mac `0.11.5 (1517)` Stable & Beta**—**Aztec Private preview (`zk.money`)**, **Zama Confidential Tokens (Sepolia)**, **SEAL (Sepolia)**, and **Tacit & STARFISH V2**—while keeping **mainnet execution compile-locked off** across every preview rail and keeping optional Aztec/SEAL/PQ runtime-pack binaries strictly excluded from production `Cloak.app` bundles (`scripts/verify_prod_exclusion.py`).

> **Public testnet/preview promotion & honest boundaries (`0.11.5-1517` Mac Stable & Beta):**
> - **Aztec Private (`zk.money`)**, **Zama (Sepolia)**, **SEAL (Sepolia)**, and **Tacit & STARFISH V2** (alongside **PQAI Ethereum** `hegota-devnet-0`) are public **Mac `0.11.5 (1517)` Stable & Beta** previews for sandbox/testnet and offline archive/contract inspection. None has completed an independent third-party audit, and **mainnet execution remains compile-locked off** across all of them.
> - **Optional runtime-pack binaries excluded from production `Cloak.app`:** While Cloak `0.11.5` ships the public Aztec Sandbox/Testnet UI & engine (`zk.money`) with the on-demand `anon_funds_aztec` pack pipeline, optional Aztec helper/prover SDK artifacts (`cloak-aztec-helper`, `anon_funds_aztec`, `barretenberg`, `aztec-pxe`, `@aztec-labs`, `@aztec-foundation`) and `cloak_aztec_mainnet_audited` remain **strictly excluded from production `Cloak.app` bundles** (`scripts/verify_prod_exclusion.py`), alongside unshipped JS/Node/ZK worker runtimes.
> - **Post-quantum hardening active in Production `Cloak.app` today:** Inline December 6, 2026 [Ethereum Foundation BN254 advisory ↗](https://blog.ethereum.org/2026/12/06/bn254-security-warning), offline-first **Local Post-Quantum Audit** (`Local → Secrets & SSH`), dual **Ed25519 + ML-DSA-65** verification on Private Funds **Sync Cache v2** (with RPC quorum anchoring), 3-stage **EdDSA + ML-DSA-65** Sparkle auto-update verification, hybrid post-quantum TLS where supported by private cloud enclaves, and ZIP-32 quantum-safe key derivation in Zcash Testnet Beta.

## 1. Zama Confidential Tokens (`Private → Zama`, Public Sepolia Preview in `0.11.2`)

> **Availability:** Public **Sepolia testnet preview** in Mac `0.11.2 (1414)` Stable & Beta; mainnet stays compile-locked off (`CLOAK_ZAMA_MAINNET_AUDITED`). Registry checks, agent proposals, balance-disclosure grants, Touch ID posture-bound review, restart-safe Activity journaling, and the zero-network macOS Seatbelt worker are implemented; live Sepolia signing/broadcast and client-side TFHE encryption remain blocked until Cloak's EVM signer is linked and the pinned `@zama-fhe/sdk` runtime pack ships.

1. **Draft a confidential payment without sharing your balance:** Local connected agents inspect public token policies (`cloak_zama_status`), read non-secret activity (`cloak_zama_list_activity`), and draft payment proposals (`cloak_zama_propose_payment`) for your review in **Assets**—without seeing your decrypted balance, changing permissions, or signing. Reading a decrypted balance (`cloak_zama_read_balance_status`) is rejected (`403`) until you grant temporary per-token read access in **Access** (revocable in one click).
2. **See who can actually see or spend your tokens (and why Zama stays off under `Anon only`):** Zama encrypts token balances and transfer amounts, while wallet addresses, transaction activity, and public/confidential conversions remain visible on-chain—so Cloak allows live Zama in **All modes** only and blocks it under **Anon only**, **Local only**, and **Offline Session**. **Access** separates **People or services allowed to read**, **Apps allowed to spend**, and **Token-level observers** checked against Zama's official on-chain registry (`isValid`), refusing revoked wrappers and reporting **Unknown** whenever an on-chain check has not run.
3. **Restart-safe conversions and clean teardown:** Two-step **Make confidential** and **Convert to public** flows persist non-secret operation state in an owner-only **Activity** journal, marking interrupted conversions **Needs reconcile** and blocking duplicate submissions. Locking or switching privacy modes stops the zero-network Seatbelt worker and clears revealed balances from RAM immediately. Reference: [Zama Confidential Wrapper Docs ↗](https://docs.zama.org/protocol/protocol-apps/confidential-tokens/confidential-wrapper).

## 2. SEAL (`Private → SEAL`, Public Sepolia Preview in `0.11.2`)

> **Availability:** Public **Sepolia testnet preview** (`chainId 11155111`) in Mac `0.11.2 (1414)` Stable & Beta; Ethereum mainnet stays compile-locked off (`CLOAK_SEAL_MAINNET_AUDITED`). Requires verifying a local SHA-256-pinned `seal` executable before **Send Privately** or **Export Backup** enables.

1. **Send a private Sepolia payment with 7-day recovery:** Private sends default to **Reclaimable (7 days)** so if a recipient never claims funds privately, you can reclaim them after 7 days (switch to **Final (no reclaim)** under **Advanced & Worker Details** only when desired). Cloak validates `SEAL_…` addresses locally, translates atomic base units into plain token amounts, checks Tor and `>= 750 MiB` prover memory headroom, and requires Touch ID inside macOS `sandbox-exec` restricted to Cloak's loopback Tor bridge. Agents can run **Dry-Run Plan Check (No Send)** locally without touching Touch ID or keys.
2. **Track Private Cash and Private Aave Earn side by side:** Displays **Private Cash** (`ETH`, `USDC`, `USDT`, `DAI`, `WBTC`) alongside **Private Aave Earn** (`USDC`, `USDT`, `DAI`, `WBTC`) across 9 pinned Sepolia positions (21 pinned deployment contract code hashes), funding directly from Cloak's built-in EVM wallet with zero browser extensions. Deposits and withdrawals stay public on Sepolia, while shielded transfers use post-quantum hash-based proofs with zero ASPs and zero protocol viewing keys.
3. **Back up what 24 recovery words miss:** Your 24 recovery words alone do **not** recover off-chain private swap quotes, peer payment memos, or pending outgoing payments. **Export Backup** requires Touch ID, runs verified `seal account export` inside an offline network-denied sandbox, verifies the AES-256-GCM envelope, and writes atomically with `0600` permissions—never fabricating placeholder backups.

## 3. Aztec Private Preview (`zk.money`, Public Testnet-Only Preview in `0.11.5`)

Available in public **Mac `0.11.5 (1517)` Stable & Beta** as a **sandboxed, testnet-only** preview (with mainnet compile-locked off via `CLOAK_AZTEC_MAINNET_AUDITED` and optional runtime-pack binaries `cloak-aztec-helper` / `anon_funds_aztec` / `barretenberg` / `aztec-pxe` strictly excluded from production `Cloak.app` bundles via `scripts/verify_prod_exclusion.py`):

- **Native `zk.money` & On-Demand `anon_funds_aztec` Pack Pipeline:** Brings native `zk.money` + Oxide integration, Secure Enclave account abstraction, L1↔L2 bridge workflows, `AuthWit` approvals, cross-network safety checks, handle-ownership guards, post-sign submit reconciliation (`needsReconcile`), and isolated Tor teardown into Cloak's Private workspace.
- **Sandboxed adapter & isolated custody (`AztecWalletEngine.swift`):** Runs out-of-process behind Darwin `realpath` Seatbelt path containment (zero direct worker sockets), `0o700` canonical state directories, SHA-256 binary pinning (`anon_funds_aztec` optional pack), bounded `64 KiB` poll/read caps, octal/IPv4 `inet_ntop` SSRF checks, and explicit memory zeroization (`Places.zeroize`).
- **Single-use receive requests & explicit disclosure:** Avoids reusing bare addresses where possible, requires explicit opt-in before any public handshake or public Fee Juice step, keeps its own isolated Keychain namespace with passphrase-protected backup/restore, and enforces `effectiveSecurityProfile` + `Strict Offline Session` by blocking disallowed calls immediately (`AztecBrokerPolicy`). Reference: [Aztec Docs ↗](https://docs.aztec.network).

## 4. Tacit & STARFISH V2 (Public Preview · `0.11.5` Stable)

Available in public **Mac `0.11.5 (1517)` Stable & Beta** with Pass-2 state-machine hardening, MCP registry wiring, unified human/agent action graph, and `/break-ui` coverage (live shielded STARFISH deposits/sends are not active yet):

- **Offline archive continuity & live Tor inspection:** [Tacit STARFISH V2 ↗](https://tacit.finance/starfish/) pairs a hash-based STARK leg (**Ziren / WHIR** over KoalaBear and Poseidon2) with an **SP1 Groth16** leg and hybrid **ML-KEM-768 + secp256k1** memos. In Cloak `0.11.2`, verify STARFISH V2 archive JSON structure, SHA-256 commitments, and state-chain continuity offline *(checks archive integrity/continuity only—does not verify SP1 or Ziren ZK proofs)*, inspect Ethereum mainnet contracts (`TacitBlocksV2`, `TacitSeatsV2`, `ZirenBlockVerifier`, `SP1BlockVerifier`) and 4-chain **ERC-8810** ML-DSA-44 `PQRecoveryRegistry` coverage over Tor, run local Seatbelt-confined Swarm pre-flight (`>= 22 GB` disk, QoS, pinned binary SHA-256), and let local agents prepare read-only reviews via `cloak_tacit_review` with zero wallet access.
- **Honest quantum notice:** Per Tacit's published quantum status, Ziren block proofs are hash-based with no known quantum attack under stated assumptions, a complete quantum security proof does not exist yet, and standard ECDSA exit accounts remain outside post-quantum scope.

## Try combining with…

- [Private Funds Overview & Guardrails](/docs/cloak/private) — compare live-capable Privacy Pools v2, RAILGUN preview, Zcash Testnet, and dev-gated tracks side by side.
- [Privacy Pools v2 Explained](/docs/cloak/private/privacy-pools-v2) — ASP-independent ragequit, unconditional verifier checks, and Base/L2 ENS over Tor.
- [Kohaku, PQAI & Agent Money](/docs/cloak/private/kohaku-pq-ethereum) — explore Cloak's dev-gated LeanSPHINCS and EIP-8141 Frame experiments.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Public preview rails & production-exclusion boundaries (`0.11.5-1517` + `scripts/verify_prod_exclusion.py`):**
  - **Aztec Private preview (`zk.money`, Public testnet-only preview in `0.11.5`; `CLOAK_AZTEC_MAINNET_AUDITED` off; optional `anon_funds_aztec` / `cloak-aztec-helper` / `barretenberg` / `aztec-pxe` pack binaries strictly excluded from production `Cloak.app`):** `app/Sources/CloakChat/AztecWalletEngine.swift`, `app/Sources/RegentsCloak/AztecWalletView.swift`, Secure Enclave AA, L1↔L2 bridge, AuthWit, `poseidon2_aztec_v6_1_0` secret-hash prefix, and `needsReconcile` recovery.
  - **Zama (Public Sepolia preview; `CLOAK_ZAMA_MAINNET_AUDITED` off):** `core/crates/cloak-core/src/zama/{policy,mcp,registry,journal}.rs`, `app/Sources/CloakChat/ZamaWalletEngine.swift`, `app/Sources/RegentsCloak/Zama/ZamaWallet.swift`. Local-only MCP tools: `cloak_zama_status`, `cloak_zama_list_activity`, `cloak_zama_propose_payment`, `cloak_zama_read_balance_status` (`403` without per-token owner grant).
  - **SEAL (Public Sepolia preview; `CLOAK_SEAL_MAINNET_AUDITED` off):** `SealWorkspaceView.swift`, `SealSession.swift`, `seal_gate.rs` (21 pinned Sepolia contract hashes, 9 positions, offline `seal account export` AES-256-GCM verification; external `seal` binary remains unbundled).
  - **Tacit & STARFISH V2 (Public preview, hardened in `0.11.5`):** `PrivateFundsLifecycle.swift` (`.tacit`), `TacitSession.swift`, `SettingsChrome.swift` (`priv.tacit`), `cloak_tacit_review`, hardened state machines, MCP registry wiring, and `/break-ui` coverage.
- **Honest status:** Aztec Private (`zk.money`), Zama (Sepolia), SEAL (Sepolia), and Tacit/STARFISH V2 are public testnet/preview surfaces in `0.11.5 (1517)` with mainnet compile-locked off and optional prover/runtime-pack binaries excluded from production `Cloak.app`; none supports live production mainnet custody.

</details>
