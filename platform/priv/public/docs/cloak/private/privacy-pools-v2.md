> **Cloak 0.11.x guide** · [Mac {{cloak_docs_release}}](/docs/cloak#mac-beta)

**Mac beta.** In **Money → Privacy Pools**, choose **Check Status** for an interrupted transfer. Check its result even if it has left the pending list. Wait for a confirmed outcome before starting another transfer.

[Privacy Pools v2](https://docs.privacypools.com/introduction/what-is-pp-v2) lets you prove a deposit belongs to an eligible set without naming that deposit in a normal withdrawal. Funding and withdrawal transactions still leave public records.

> **Beta Terms, BN254 Advisory & On-Demand Runtime:** Privacy Pools v2 activates only after accepting Cloak's offline **Beta Terms** modal and verifying the on-demand `91 MB` **`anon_funds_ppv2`** runtime pack (`@0xbow/privacy-pools-v2-sdk@1.1.0`, SHA-256 + Apple-notarized). Keeping the Groth16 node worker external preserves `Cloak.app`'s clean production posture (`PROD_EXCLUSION_OK`). Because Privacy Pools v2 uses Groth16 proofs over BN254, Cloak surfaces the December 6, 2026 [Ethereum Foundation BN254 security warning ↗](https://blog.ethereum.org/2026/12/06/bn254-security-warning) directly in the wallet and recommends keeping shielded balances modest.

## What a withdrawal reveals

A public observer can compare amounts, addresses and timing. A small pool or a distinctive transfer can make two transactions easier to connect. Using a private payment method also leaves any prompt you send subject to the [provider’s terms](/docs/cloak/cloud).

Check the selected network and asset, current eligibility, destination and fees. If a result is unclear, keep the transaction reference and check its status before retrying. [Review wallet recovery](/docs/cloak/wallets) before switching devices.

### 1. Association Set Providers (`ASP`) & Compliance Without Surveillance
- **What an ASP does:** An off-chain Association Set Provider (such as 0xbow's ASP service) screens incoming deposits against public illicit/exploit lists and periodically publishes a **Merkle root of approved deposits** on-chain (`ASPRegistry`).
- **What screening covers.** The provider determines which deposits appear in the eligible set. Public observations can still reveal information about the people involved.

### 2. Zero-Knowledge Inclusion Proofs (`transact_1x1` … `5x5`)
- When you spend or withdraw shielded funds inside Privacy Pools v2, Cloak runs a **Groth16 zero-knowledge proof** completely on your own computer (checking all 27 pinned circuit `.wasm` / `.zkey` / `vkey` SHA-256 hashes before proving!).
- That ZK proof guarantees two things simultaneously without revealing *which* deposit belongs to you:
  1. Your note derives validly from unspent commitments inside the pool.
  2. Your note's ancestor deposit appears inside the ASP-approved Association Set root.

### 3. The public Ragequit exit

An eligible original depositor can use **Ragequit** to exit without approval from the Association Set Provider. This path publicly identifies the deposit and sends funds back to its original depositor address. Check that you still control that address and can access the required recovery material.

## Base `ppUSDC` / `ppETH` Yield-Token Mechanics (Why `0x8335…` Direct Is Disabled)

On **Base Mainnet (`8453`)** and **Ethereum (`1`)**, direct plain `USDC` transfers into `Entrypoint.assets` are intentionally disabled (`enabled: false`):
- Deposits automatically wrap underlying Base `USDC` into **18-decimal `ppUSDC` Aave yield-bearing shares** via **`PPRouter`** and **`PPYieldTokenZap`**, meaning shielded funds enter and exit transparently as `ppUSDC` / `ppETH` shares (with **0 bps** Base vetting fee on standard enabled assets!).
- When funding **Private Cloud AI** (**Venice** or **Surplus** Base `USDC` x402, or **OpenGradient `$OPG`**) or **Taskmarket Requester** directly from **Private → Cloud / Work Funding**, Cloak automatically unwraps `ppUSDC → USDC` via `PPRouter.withdrawToUnderlying` straight into a fresh ephemeral target wallet **allocated before broadcast** (`allocated_unfunded`), so you never manage manual zap transactions or lose track of intermediate keys.

## Cloak `0.11.0` Privacy Pools Hardenings

Cloak adds heavy defense-in-depth protections around 0xbow's core contracts (`d6d3b8bd`..`156b2628`):

1. **ASP-Independent `Ragequit` & Unconditional Verifier Codehash Checks:** `Ragequit` stays available even if an ASP is unreachable, and Cloak verifies **both** the deposit verifier and ragequit verifier on-chain codehashes unconditionally before signing (`ea832280`).
2. **Base & L2 ENS Resolution Over Tor:** Resolve `.eth` recipient names (including Base/L2 ENS) exclusively through Cloak's isolated Tor transport across macOS, Windows, and Linux without leaking DNS or clearnet RPC lookups.
3. **Per-Transaction Rotating Tor Circuits (`97643144`):** When Tor is active (`Use Tor for Cloak Private Funds`), Cloak rotates Tor exit circuits per relayer/ASP submission and handles Cloudflare/edge HTML challenges cleanly instead of leaking your real IP when an exit node gets rate-limited.
4. **Bulk-Only ASP Query Firewall (`pp asp bulk-only`):** Cloak downloads full public ASP sets over Tor instead of asking an ASP *"is my specific commitment X approved?"*—preventing timing or membership-query oracle leaks.
5. **Best-Fit Note Selection, Inbound Note Discovery & Unified ETH Recovery:** Automatically picks clean change/merge note combinations (`1x1` through `5x5` circuits) to minimize leftover "dust" commitments, discovers incoming Privacy Pools v2 notes, surfaces unified ETH recovery, and checks **Chainlink oracle heartbeats** (`1h` ETH/USD, `24h` USDC/USD). *(Do **not** send funds to `ERC-5564` `st:` stealth addresses—incoming stealth Announcement scanning and sweeping are not implemented yet.)*
6. **Lean 4 Mathematical Verification (`CloakPPv2`):** Cloak formally verifies spent-nullifier monotonicity across verifier upgrades (`cannot_accept_spent_note`, `spend_then_upgrade_rejects_replay`) and integer BN254 value conservation across 3-output splits (`integer_value_conservation`, `output_label_inheritance`) in **13 Lean 4 theorems with zero `sorryAx`**.

## Step-by-Step Setup & Workflow in Cloak

1. Set **Security Profile** to **`All modes`** and enable **Tor** for private RPC isolation.
2. Open **Private (`⌘⌥5`) → Privacy Pools v2** and review + accept **Beta Terms** (and let Cloak verify + install the `91 MB` `anon_funds_ppv2` pack on first enable).
3. Select network (**Base Mainnet**, **Ethereum**, or **Sepolia** testnet to practice first) and pick a **clean round deposit amount** (`100 USDC`, `0.1 ETH`, etc.). When depositing from Work or Cloud wallets, always complete **both steps** (**Step 1 of 2: Public transfer** to staging → **Step 2 of 2: Shield into pool**, required for privacy) before treating funds as shielded.
4. **Wait for ASP inclusion & healthy crowd activity** (`15+` deposits, `24h+` suggested before exiting back out).
5. Use **Withdraw → Cloud AI / Work Funding** (or **Private Send**) to deliver unwrapped `USDC` or `ETH` straight into a brand-new isolated wallet for Venice, Surplus, OpenGradient, zkAPI, or Taskmarket Requester.

> **Windows & Linux Note (`0.11.0-beta.1`):** Privacy Pools v2 runs identically across **macOS, Windows, and Linux** using the shared Rust `PrivacyPoolsBroker` + Groth16 proving worker, Chainlink heartbeat validation, `PPRouter` Base `ppUSDC`/`ppETH` unwrapping, Tor ENS `.eth` recipient resolution, settlement/sweep/rounding/quote-expiry hardening, and anti-footgun `PrivacyAudit`. Only the runtime pack artifact matches your desktop OS & architecture cleanly (`arm64` macOS, `x64` Windows, `x64`/`arm64` Linux).

## Check your understanding first

Use test funds on a supported test network to compare the normal withdrawal review with the public Ragequit path. Check the destination on each screen. If the network, recipient or fee changes, review the new terms.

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
- **Formal guarantees:** TLA+ (`PrivacyPoolsV2Lifecycle.tla`, `PrivacyPoolsWorkerAndReconcile.tla`, `EphemeralAllocationAndAck.tla`) + **Lean 4 `CloakPPv2`** (`13` theorems across `SpentNullifierMonotonicity.lean` and `ValueConservation.lean`, `0` `sorryAx`).
- **4-state status:** Live in `0.11.0-1188` Mac Beta (and Windows/Linux `0.11.0-beta.1`) behind in-app Beta Terms + on-demand `anon_funds_ppv2` pack (Base `8453`, Ethereum `1`, Sepolia `11155111`); BN254 Groth16 proofs remain subject to the December 6, 2026 Ethereum Foundation BN254 advisory.

</details>
