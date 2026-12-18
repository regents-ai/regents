> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · 0.11.5 Win/Linux Beta)**

[RAILGUN](https://docs.railgun.org) uses a shielded `0zk` address. In the builds covered by this guide, mainnet transactions are disabled. Check the selected test network and use test funds. Cloak cannot scan or sweep `st:` stealth addresses.

## Before using a shielded wallet

- **Recovery.** The software wallet has a separate 12-word recovery phrase. Your operating-wallet `.cloakvault` archive excludes it. [Check what to back up](/docs/cloak/wallets).
- **Viewing access.** A viewing key can reveal balances and transaction history. Only share it with someone you trust to see that information. It grants no spending rights.
- **Hardware setup.** When a USB device derives a software wallet (`hardware_derived_software`), the computer holds derived keys. Check the recovery instructions for that setup before replacing either device.
- **Quotes.** Review the broadcaster’s fee, asset and network. A quote preview leaves the transaction unsigned.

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

## What the network can reveal

Tor can limit the IP information a network service receives. Public funding transactions, timing and amounts can still link activity. Review the [privacy checks](/docs/cloak/private) and the destination before you sign.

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
- **Recovery.** The software shielded wallet uses a separate 12-word recovery phrase. The operating-wallet `.cloakvault` file excludes it. Keep viewing keys private too, since they can reveal activity. [Check each wallet backup](/docs/cloak/wallets).
- **4-state status (`0.11.0-1188` Mac Beta):** Full `0zk` flows open on Test Chain & Sepolia; Chainlink quorum oracle checks (blocking on `chainlink usdc missing`), `exportViewingKey` (30s clipboard auto-clear), and USB-only `hardware_derived_software` custody active; RAILGUN mainnet execution (Ethereum, Arbitrum, Polygon) and CoW/Across swaps remain compile-time locked / quote-preview pending independent audit. Use `privacy-pools-v2` for live shielded Base/Ethereum flows today.

</details>
