> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

**[RAILGUN](https://docs.railgun.org)** is a smart-contract zero-knowledge privacy system on Ethereum and EVM chains that lets users hold and transact ERC-20 tokens inside private **`0zk` balances** without revealing sender addresses, recipients, token types, or amounts on public block explorers. Inside Cloak, RAILGUN sits beside Privacy Pools v2 inside the **Private** workspace—with honest clear labeling of what is active on Test Chain / Sepolia vs compile-locked on mainnet. *(Note: `ERC-5564` stealth address scanning and sweeping are not implemented yet—do not send funds to `st:` stealth addresses.)*

> **Honest `0.11.6` Availability & Mainnet Lock:** RAILGUN mainnet execution (Ethereum, Arbitrum, Polygon) is **compile-time locked** across macOS, Windows, and Linux builds until independent cryptographic and protocol audit completes (mainnet CoW/Across swaps and RAILGUN-path AI funding stay quote-preview only). You can test full RAILGUN `0zk` flows today on **Test Chain** and **Sepolia**, or use [Privacy Pools v2](/docs/cloak/private/privacy-pools-v2) for live relayed withdrawals on Base and Ethereum.

## Top Stories (Human + Agent): Verify Every Fee & Keep Custody Honest

1. **Strict on-chain Chainlink quorum fee checks:** Gasless relayers and private swaps can hide inflated fees if a wallet trusts one server or a synthetic `$1.00` peg. Before accepting a broadcaster fee or private swap preview, Cloak verifies live on-chain Chainlink ETH/USD and USDC/USD feeds across your configured RPC quorum—blocking the transaction on stale rounds, future-skewed timestamps, unsupported decimals, or chains missing a USDC/USD feed.
2. **USB-only Ledger and Trezor setup with explicit custody disclosure:** Cloak accepts supported Ledger and Trezor models over direct USB cables only—Bluetooth, NFC, network bridges, retired Nano S devices, and outdated firmware/app versions are rejected automatically. **Custody model (`hardware_derived_software`):** Your USB device signs a deterministic challenge to derive your RAILGUN `0zk` wallet, and Cloak seals the derived keys inside your Mac Keychain (or Windows DPAPI / Linux Secret Service). Zero-knowledge spending proofs are generated locally on your computer and are **not** signed on the hardware device screen.
3. **Share bookkeeping access without sharing spending power:** Click **Viewing key** (after Touch ID or system password) to copy a read-only viewing key that auto-clears from your clipboard after 30 seconds. Anyone holding a viewing key can inspect balances and history without gaining permission to spend.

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
- **4-state status (`0.11.6`):** Full `0zk` flows open on Test Chain & Sepolia with hardened state machines, action-graph UX, and `effective_security_profile` guards (`0.11.6`); Chainlink quorum oracle checks (blocking on `chainlink usdc missing`), `exportViewingKey` (30s clipboard auto-clear), and USB-only `hardware_derived_software` custody active; RAILGUN mainnet execution (Ethereum, Arbitrum, Polygon) and CoW/Across swaps remain compile-time locked / quote-preview pending independent audit. Use `privacy-pools-v2` for live shielded Base/Ethereum flows today.

</details>
