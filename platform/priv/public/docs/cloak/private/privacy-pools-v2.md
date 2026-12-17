> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

**[Privacy Pools v2](https://docs.privacypools.com)** (pioneered by **[0xbow](https://0xbow.io)** from Ethereum privacy research) resolves an age-old dilemma in on-chain privacy: how do regular users separate their public wallet history from their ongoing payments **without losing self-custody OR sharing pools with illicit actors?** In Cloak **0.10.6**, Privacy Pools v2 is **live-capable** on **Base (`8453`)**, **Ethereum Mainnet (`1`)**, and **Sepolia (`11155111`)**—hardened with inline `anon_funds_ppv2` pack installation inside Deposit/Withdraw/Transfer, per-transaction rotating Tor circuits, best-fit note selection, inbound note discovery, unified ETH recovery, and Lean 4 formal proofs.

> **Beta Terms, BN254 Advisory & On-Demand Runtime:** Privacy Pools v2 activates only after accepting Cloak's offline **Beta Terms** modal and verifying the on-demand `91 MB` **`anon_funds_ppv2`** runtime pack (`@0xbow/privacy-pools-v2-sdk@1.1.0`, SHA-256 + Apple-notarized). Keeping the Groth16 node worker external preserves `Cloak.app`'s clean production posture (`PROD_EXCLUSION_OK`). Because Privacy Pools v2 uses Groth16 proofs over BN254, Cloak surfaces the December 6, 2026 [Ethereum Foundation BN254 security warning ↗](https://blog.ethereum.org/2026/12/06/bn254-security-warning) directly in the wallet and recommends keeping shielded balances modest.

## Top Stories (Human + Agent): Pay Privately Without Linking Your Wallet

1. **Shield earnings and fund AI through a one-time address (`Private → Privacy Pools → Fund AI`, Live in `0.11.0-1188` Mac Beta):** Move ETH or USDC on Base, Ethereum, or Sepolia into Privacy Pools v2 over Tor (or bridge Work/Cloud balances via the explicit 2-step flow: Step 1 public staging transfer → Step 2 shield into pool). Wait for bulk **ASP Screening** to clear, then open **Fund AI**, choose **Venice**, **Surplus**, **OpenGradient**, **Taskmarket Requester** (Base), or **zkAPI** (Ethereum), pick a standard bucket preset (or use the zero-network **Offline Split & Delay Planner**), and confirm with Touch ID. Cloak allocates a fresh zero-ETH ephemeral address, checks anti-footgun guardrails, generates the proof inside a network-denied sandbox, and broadcasts over a fresh Tor circuit. Inspect or re-shield leftover funds anytime under **Ephemeral vaults → Manage…**.
2. **Pay any `0x` address or `.eth` name privately over Tor:** On **Withdraw**, enter a `0x` address or type an `.eth` name resolved through Ethereum Mainnet ENS over an isolated Tor circuit with explicit on-screen confirmation before signing. Cloak downloads the entire Association Set in bulk—never querying a server with your individual deposit commitment.
3. **Keep an unconditional self-custodial exit with `Ragequit`:** Even if an Association Set Provider goes offline or declines to include your deposit, **Ragequit** returns your deposit straight back to your original depositor address without ASP approval. Because Ragequit is a public exit that links the withdrawal to your original deposit address on-chain, Cloak labels it clearly and requires an explicit acknowledgment checkbox before signing.

> **How Privacy Pools v2 connects Cloak's five pillars:** This is the central **Private Payments** bridge in Cloak. You can earn Base `USDC` in **Work** ([Darkbloom](/docs/cloak/work/darkbloom) or [Taskmarket](/docs/cloak/work/taskmarket)), move funds through Cloak's **gasless Tor Work → Private** bridge into `ppUSDC`, unshield cleanly into a brand-new isolated **Private Cloud AI** wallet ([Venice](/docs/cloak/cloud/venice), [Surplus](/docs/cloak/cloud/surplus), [OpenGradient](/docs/cloak/cloud/opengradient), or [zkAPI](/docs/cloak/cloud/zkapi)), and govern RPC + Tor isolation under **Security Settings**.

## How Privacy Pools v2 Works (Educational Guide)

Traditional mixers forced users into an all-or-nothing choice: trust a centralized custodian, or share an unfiltered anonymity set with hackers and exploiters. Privacy Pools v2 replaces blind mixing with three cooperative primitives:

### 1. Association Set Providers (`ASP`) & Compliance Without Surveillance
- **What an ASP does:** An off-chain Association Set Provider (such as 0xbow's ASP service) screens incoming deposits against public illicit/exploit lists and periodically publishes a **Merkle root of approved deposits** on-chain (`ASPRegistry`).
- **Privacy guarantee:** The ASP decides *which deposit labels belong to the clean set*, **never who owns a withdrawn note or where it moves later**. Even 0xbow's ASP cannot deanonymize valid transfers or withdrawals inside an approved set.

### 2. Zero-Knowledge Inclusion Proofs (`transact_1x1` … `5x5`)
- When you spend or withdraw shielded funds inside Privacy Pools v2, Cloak runs a **Groth16 zero-knowledge proof** completely on your own computer (checking all 27 pinned circuit `.wasm` / `.zkey` / `vkey` SHA-256 hashes before proving!).
- That ZK proof guarantees two things simultaneously without revealing *which* deposit belongs to you:
  1. Your note derives validly from unspent commitments inside the pool.
  2. Your note's ancestor deposit appears inside the ASP-approved Association Set root.

### 3. `Ragequit` — The Censorship-Resistant Failsafe
What if an ASP goes offline, delays vetting indefinitely, or removes a root while your funds sit inside the pool?
- **Your funds can never be frozen or seized by an ASP:** The protocol guarantees every original depositor a permissionless emergency exit circuit called **`Ragequit` (`RagequitProof`)** right on the smart contract.
- **Critical Privacy Trade-Off (Honest Disclosure):** Using `Ragequit` bypasses ASP permission completely and returns funds safely to your depositor wallet—**but exposes the exact deposit label publicly on-chain**, sacrificing privacy for that note in exchange for 100% self-custodial safety. Never hit `Ragequit` casually when ordinary ASP approval or timing cooldowns resolve cleanly!

## Base `ppUSDC` / `ppETH` Yield-Token Mechanics (Why `0x8335…` Direct Is Disabled)

On **Base Mainnet (`8453`)** and **Ethereum (`1`)**, direct plain `USDC` transfers into `Entrypoint.assets` are intentionally disabled (`enabled: false`):
- Deposits automatically wrap underlying Base `USDC` into **18-decimal `ppUSDC` Aave yield-bearing shares** via **`PPRouter`** and **`PPYieldTokenZap`**, meaning shielded funds enter and exit transparently as `ppUSDC` / `ppETH` shares (with **0 bps** Base vetting fee on standard enabled assets!).
- When funding **Private Cloud AI** (**Venice** or **Surplus** Base `USDC` x402, or **OpenGradient `$OPG`**) or **Taskmarket Requester** directly from **Private → Cloud / Work Funding**, Cloak automatically unwraps `ppUSDC → USDC` via `PPRouter.withdrawToUnderlying` straight into a fresh ephemeral target wallet **allocated before broadcast** (`allocated_unfunded`), so you never manage manual zap transactions or lose track of intermediate keys.

## Cloak `0.11.6` Privacy Pools Hardenings

Cloak adds heavy defense-in-depth protections around 0xbow's core contracts (`d6d3b8bd`..`156b2628`):

1. **ASP-Independent `Ragequit` & Unconditional Verifier Codehash Checks:** `Ragequit` stays available even if an ASP is unreachable, and Cloak verifies **both** the deposit verifier and ragequit verifier on-chain codehashes unconditionally before signing (`ea832280`).
2. **ENSIP-10 & Base / L2 ENS Resolution Over Tor (`0.11.6`):** Resolve `.eth` recipient names (including ENSIP-10 wildcard resolution and Base/L2 ENS) exclusively through Cloak's isolated Tor transport across macOS, Windows, and Linux without leaking DNS or clearnet RPC lookups.
3. **Per-Transaction Rotating Tor Circuits (`97643144`):** When Tor is active (`Use Tor for Cloak Private Funds`), Cloak rotates Tor exit circuits per relayer/ASP submission and handles Cloudflare/edge HTML challenges cleanly instead of leaking your real IP when an exit node gets rate-limited.
4. **Bulk-Only ASP Query Firewall (`pp asp bulk-only`):** Cloak downloads full public ASP sets over Tor instead of asking an ASP *"is my specific commitment X approved?"*—preventing timing or membership-query oracle leaks.
5. **Best-Fit Note Selection, Inbound Note Discovery & Unified ETH Recovery:** Automatically picks clean change/merge note combinations (`1x1` through `5x5` circuits) to minimize leftover "dust" commitments, discovers incoming Privacy Pools v2 notes, surfaces unified ETH recovery, and checks **Chainlink oracle heartbeats** (`1h` ETH/USD, `24h` USDC/USD). *(Do **not** send funds to `ERC-5564` `st:` stealth addresses—incoming stealth Announcement scanning and sweeping are not implemented yet.)*
6. **Lean 4 Mathematical Verification (`CloakPPv2`) & SIGKILL Recovery (`0.11.6`):** Cloak formally verifies spent-nullifier monotonicity across verifier upgrades (`cannot_accept_spent_note`, `spend_then_upgrade_rejects_replay`), integer BN254 value conservation across 3-output splits (`integer_value_conservation`, `output_label_inheritance`), and the **`GF(2)` carry-witness gadget** in **`21` Lean 4 theorems (`3` models, zero `sorryAx`)**. Cloak `0.11.6` also adds a **SIGKILL crash-recovery harness**, deduplicates Privacy Pools parsers with strict nonzero tx-hash enforcement, and hardens RAILGUN/PPv2 state machines and action-graph UX.

## Step-by-Step Setup & Workflow in Cloak

1. Set **Security Profile** to **`All modes`** and enable **Tor** for private RPC isolation.
2. Open **Private (`⌘⌥5`) → Privacy Pools v2** and review + accept **Beta Terms** (and let Cloak verify + install the `91 MB` `anon_funds_ppv2` pack on first enable).
3. Select network (**Base Mainnet**, **Ethereum**, or **Sepolia** testnet to practice first) and pick a **clean round deposit amount** (`100 USDC`, `0.1 ETH`, etc.). When depositing from Work or Cloud wallets, always complete **both steps** (**Step 1 of 2: Public transfer** to staging → **Step 2 of 2: Shield into pool**, required for privacy) before treating funds as shielded.
4. **Wait for ASP inclusion & healthy crowd activity** (`15+` deposits, `24h+` suggested before exiting back out).
5. Use **Withdraw → Cloud AI / Work Funding** (or **Private Send**) to deliver unwrapped `USDC` or `ETH` straight into a brand-new isolated wallet for Venice, Surplus, OpenGradient, zkAPI, or Taskmarket Requester.

> **Windows & Linux Note (`0.11.0-beta.1`):** Privacy Pools v2 runs identically across **macOS, Windows, and Linux** using the shared Rust `PrivacyPoolsBroker` + Groth16 proving worker, Chainlink heartbeat validation, `PPRouter` Base `ppUSDC`/`ppETH` unwrapping, Tor ENS `.eth` recipient resolution, settlement/sweep/rounding/quote-expiry hardening, and anti-footgun `PrivacyAudit`. Only the runtime pack artifact matches your desktop OS & architecture cleanly (`arm64` macOS, `x64` Windows, `x64`/`arm64` Linux).

## Use Cases

### Use Case 1: Separating Taskmarket / Darkbloom Work Earnings From Cloud AI Spending
Collect Base `USDC` rewards in **Work**, send via **gasless Tor Work → Private** into `ppUSDC`, allow normal pool deposits to accumulate, and exit to a completely new isolated **Venice** or **Surplus** wallet so public bounty history never links to your AI queries.

### Use Case 2: Safe Practice on Sepolia Testnet Before Touching Mainnet Capital
Switch the network dropdown inside **Private → Privacy Pools v2** to **Sepolia** (`chainId: 11155111`) first to experience ASP roots, local Groth16 proving times, best-fit note selection, and fresh destination allocation with `$0` real value at risk.

### Use Case 3: Retaining 100% Exit Sovereignty Under Worst-Case Relayer/ASP Failure
Verify upfront inside **Privacy Audit** that your deposit commitment and key material allow permissionless **`Ragequit`** recovery directly on-chain even if every third-party ASP or relayer vanishes—while using clean ASP inclusion proofs for private day-to-day transfers.

## Try combining with…

- [Taskmarket: Request & Complete Paid Work](/docs/cloak/work/taskmarket) — route earned USDC directly into `ppUSDC` over gasless Tor.
- [Darkbloom: Earn When Idle](/docs/cloak/work/darkbloom) — offset AI spend directly from idle Apple Silicon payouts.
- [Private Funds Overview & Anti-Footgun Guardrails](/docs/cloak/private) — understand denomination rounding, subset-sum warnings, and cross-persona checks.
- [Cloud AI Overview, Credits & Bridges](/docs/cloak/cloud) — fund Venice, Surplus, OpenGradient, or zkAPI cleanly from unwrapped exits.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Supported chains & verified `Entrypoint.assets`:**
  - **Base Mainnet (`8453`):** Plain `USDC` (`0x8335…`) direct `enabled: false`; enters strictly as 18-decimal `ppUSDC` (`0x4a5B…D094`) via `PPRouter` (`0xaaE5…Fa0e`) & `PPYieldTokenZap` (`0x34F9…3251`); `ppETH` (`0x319a…dd49`) & native `ETH` enabled (`vettingFeeBPS: 0`). ASP: `https://api-v2.0xbow.io`, Relayer: `relayer-v2-prod-…` + `RelaySwaps`.
  - **Ethereum Mainnet (`1`):** `ETH` direct + `ppUSDC` / `ppETH` yield shares.
  - **Sepolia Testnet (`11155111`):** Phase 1 testing (`ETH`, `USDC`, `USDT` direct; distinct Sepolia `depositVerifier` `0x6b780f56…`).
- **Package & runtime:** `@0xbow/privacy-pools-v2-sdk@1.1.0` (`snarkjs@0.7.5`, `circomlibjs@0.1.7`), isolated out-of-process worker (`91 MB` `anon_funds_ppv2`, `PROD_EXCLUSION_OK`), 27 SHA-256-pinned circuits (`deposit`, `ragequit`, `transact_1x1`..`5x5`).
- **Formal guarantees:** TLA+ (`PrivacyPoolsV2Lifecycle.tla`, `PrivacyPoolsWorkerAndReconcile.tla`, `EphemeralAllocationAndAck.tla`) + **Lean 4 `CloakPPv2`** (`21` theorems across `3` models, `0` `sorryAx`, incl. `GF(2)` carry-witness gadget, `SpentNullifierMonotonicity.lean`, and `ValueConservation.lean`), plus `SIGKILL` crash-recovery harness and `ENSIP-10` over Tor (`0.11.6`).
- **4-state status (`0.11.6`):** Live across macOS, Windows, and Linux behind in-app Beta Terms + on-demand `anon_funds_ppv2` pack (Base `8453`, Ethereum `1`, Sepolia `11155111`); BN254 Groth16 proofs remain subject to the December 6, 2026 Ethereum Foundation BN254 advisory.

</details>
