> **Updated for Cloak {{cloak_docs_release}} Beta (Mac Stable: 0.10.10)**

**[RAILGUN](https://docs.railgun.org)** is a smart-contract zero-knowledge privacy system on Ethereum and EVM chains that lets users hold and transact ERC-20 tokens inside private **`0zk` balances** without revealing sender addresses, recipients, token types, or amounts on public block explorers. Inside Cloak **0.10.6**, RAILGUN sits beside Privacy Pools v2 and `ERC-5564` Stealth inside the **Private** workspace—with honest clear labeling of what is active today vs quote-preview gated.

> **Honest `0.10.6` Availability:** Cloak implements RAILGUN `0zk` address/UTXO architecture, isolated balance scanning, viewing-key separation, Private Proofs of Innocence tracking, and Anti-Footgun Guardrails in its shared Rust/Swift wallet stack. Direct mainnet shielded swaps and autonomous AI-payment execution over RAILGUN remain **quote-preview gated** in `0.10.6` while atomic RelayAdapt/broadcaster execution rails are finalized—for live end-to-end shielded Cloud AI funding on Base & Ethereum today, use [Privacy Pools v2](/docs/cloak/private/privacy-pools-v2).

> **How RAILGUN connects Cloak's five pillars:** Within Cloak's **Private** sphere, RAILGUN leverages the exact same device-only key custody ([Wallets & Recovery](/docs/cloak/wallets)), **Tor `IsolateSOCKSAuth`** RPC isolation governed by **Security Settings**, and cross-persona **Privacy Audit** checks designed to prevent public Work earnings ([Darkbloom](/docs/cloak/work/darkbloom) / [Taskmarket](/docs/cloak/work/taskmarket)) or **Private Cloud AI** top-ups from correlating on-chain.

## How RAILGUN Works (Educational Guide)

Public blockchains broadcast every balance, counterparty, and invoice permanently. RAILGUN creates an encrypted UTXO ledger right inside EVM smart contracts:

### 1. `0zk` Addresses & Shielded UTXO Notes
- Unlike a public `0x…` EVM address that exposes your full history, a **`0zk…` address** encodes public encryption and identity keys derived for private receipts. Neither `0zk` addresses nor decrypted amounts appear in plaintext on-chain.
- Rather than storing one readable numeric balance per account, RAILGUN stores **encrypted UTXO notes** inside a cryptographic Merkle commitment tree—only your key material can decrypt which notes belong to you and compute your total shielded balance.

### 2. Dual Key Architecture: Spending Key vs. Viewing Key
RAILGUN separates control from observability cleanly:
- **Spending Key:** Authorizes zero-knowledge proofs (`zk-SNARKs`) to spend shielded UTXOs, unshield back to `0x…`, or execute private transfers. Keeping your Spending Key sealed strictly inside Cloak's OS keystore protects custody even when sharing read-only access.
- **Viewing Key (Scoped Auditability):** Lets you decrypt transaction history (optionally scoped by block range—for example, a single fiscal quarter or tax year) for an auditor, accountant, or compliance review **without granting permission to move a single token**.

### 3. Private Proofs of Innocence (`PPOI`) — Solving the "Poisoned Well" Problem
Privacy protocols historically suffered a major drawback: if an attacker shields stolen funds into a shared pool, honest users risk guilt by association when exiting back to exchanges or merchants.
- **How `PPOI` solves it:** When tokens enter RAILGUN, an independent list-checking standby period (typically ~1 hour on mainnet) checks against known illicit address lists from multiple independent security feeds (such as Chainalysis, Elliptic, ScamSniffer, PureFi, and SlowMist).
- Once cleared, your wallet generates a **zero-knowledge Private Proof of Innocence (`PPOI`)** proving mathematically that your shielded note does **not** descend from any blacklisted hack or exploit—**without revealing which deposit is yours, your balance, or your viewing key**.

### 4. Broadcasters (Trustless Gas Relayers)
If you had to sign an Ethereum gas transaction from your personal `0x…` wallet to trigger a private `0zk` send, paying gas would publicly link your identity back to the shielded transaction!
- **Broadcasters** (decentralized third-party relayers) submit your pre-proven ZK payload on-chain on your behalf.
- Inside the ZK proof, a small encrypted fee reward compensates the broadcaster for gas—while broadcasters **never learn who originated the transfer, who receives it, or what balance you hold**.

## How Cloak Protects Your RAILGUN Workflow

- **Tor-Isolated RPC & State Sync (`NO RPC snooping`):** Syncing Merkle trees or fetching broadcaster quotes through an everyday home IP tells your RPC node exactly which blocks and actions belong to you. Cloak routes `wallet/engine` traffic through its bundled Tor proxy with disabled session resumption and zero connection pooling.
- **Same Anti-Footgun Guardrails:** Round-denomination advice, timing cooldowns, and cross-persona checks in [Private Overview](/docs/cloak/private) apply uniformly across RAILGUN previews and Privacy Pools v2 executions.
- **Encrypted `.cloakvault` Backups:** Seed material and viewing keys never leave your device to iCloud or third-party cloud wallets; encrypted exports stay owner-only (`0o600`).

> **Windows & Linux Note:** Cloak's RAILGUN engine code lives in the shared cross-platform Rust `wallet/engine` crate used on **macOS, Windows, and Linux**, sharing identical `0zk` derivation, Viewing Key tooling, and quote-preview gating across all three operating systems.

## Use Cases

### Use Case 1: Tax & Audit Readiness Without Exposing Live Spending Custody
Generate a **Viewing Key** restricted strictly to a specific historical block range so a CPA or compliance partner can verify provenance and tax basis without touching your Spending Key or future balances.

### Use Case 2: Understanding Compliant Shielded Balances vs Pool Mixers
Compare RAILGUN's **`PPOI`** exclusion proofs (proving funds aren't linked to known exploits across shared UTXOs) directly alongside [Privacy Pools v2](/docs/cloak/private/privacy-pools-v2) inclusion proofs (proving inclusion inside an ASP-approved Merkle root).

### Use Case 3: Staging Cross-Chain Shielded Architecture Before Mainnet Liquidity
Test `0zk` address formats, quote previews, and anti-footgun denomination checks cleanly inside **Private → RAILGUN** while keeping live USDC/ETH execution active on **Privacy Pools v2** today.

## Try combining with…

- [Privacy Pools v2 Explained](/docs/cloak/private/privacy-pools-v2) — live-capable ZK pools on Base & Ethereum (`0.10.6`) for funding AI wallets cleanly right now.
- [Private Funds Overview & Anti-Footgun Guardrails](/docs/cloak/private) — inspect why denomination rounding and cross-persona separation matter across every ZK system.
- [Kohaku, PQAI Devnets & Agent-Native Private Money](/docs/cloak/private/kohaku-pq-ethereum) — see how Ethereum's Kohaku wallet architecture unites RAILGUN and Privacy Pools behind one privacy layer.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Core primitives covered:** `0zk` stealth/UTXO address format, Groth16 zk-SNARK note commitments, Spending Key vs block-scoped Viewing Key, Private Proofs of Innocence (`PPOI`) zero-knowledge exclusion proofs after standby vetting, decentralized Broadcasters encrypting gas compensation inside the ZK proof.
- **Cloak isolation:** `wallet/engine` routes RPC/relayer traffic via Tor (`IsolateSOCKSAuth`, `pool_max_idle_per_host(0)`), stores secrets inside Data Protection Keychain / DPAPI / Secret Service, exports via password-encrypted `.cloakvault`.
- **4-state status (`0.10.6`):** Architecture, `0zk`/viewing primitives, `ERC-5564` stealth, and quote previews implemented; mainnet shielded swaps and automated AI-payment RelayAdapt execution remain **quote-preview gated**. Use `privacy-pools-v2` for live shielded Base/Ethereum flows in `0.10.6`.

</details>
