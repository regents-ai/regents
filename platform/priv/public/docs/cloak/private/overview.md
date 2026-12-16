> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · 0.11.3 Win/Linux Beta)**

The **Private** workspace (`⌘⌥5` on macOS, `Ctrl+Alt+5` on Windows/Linux) is Regents Cloak's multi-protocol private money hub. It unites **Privacy Pools v2** (compliant ZK privacy), **RAILGUN** (`0zk` shielded notes on Test Chain / Sepolia; mainnet compile-locked), offline **EVM & Zcash (`ZEC` testnet)** custody, **USB Hardware Wallets** (`hardware_derived_software`), **Anti-Footgun Guardrails**, and 1-click **Cloud AI & Work Bridges** inside one isolated desktop Rust engine (`wallet/engine`).

> **Do NOT Send Funds to `ERC-5564` Stealth (`st:`) Addresses:** Incoming `ERC-5564` Announcement scanning and stealth-address sweeping are **not implemented yet** in Cloak. Never receive or withdraw funds into an `st:` stealth address—use a fresh regular `0x` ephemeral wallet managed by Cloak instead so funds remain recoverable.

> **Beta, audit & BN254 honesty:** Regents Cloak (`{{cloak_docs_release}}`) is open-source beta software that has **not** completed an independent third-party cryptographic security audit. Both Privacy Pools v2 and RAILGUN use Groth16 proofs over BN254—following the [Ethereum Foundation BN254 security warning ↗](https://blog.ethereum.org/2026/12/06/bn254-security-warning) (December 6, 2026), keep shielded balances modest (`$5–$50`), accept the in-app **Beta Terms** modal before unlocking Private Funds, and back up your recovery vault immediately ([`.cloakvault`](/docs/cloak/wallets)).

> **How Private connects Cloak's five pillars:** **Private** acts as the privacy buffer between **Work** (where you earn `USDC` via [Darkbloom](/docs/cloak/work/darkbloom) or [Taskmarket](/docs/cloak/work/taskmarket)) and **Private Cloud AI** (where you fund [Venice](/docs/cloak/cloud/venice), [Surplus](/docs/cloak/cloud/surplus), [OpenGradient](/docs/cloak/cloud/opengradient), or [Anon Inference `zkAPI`](/docs/cloak/cloud/zkapi)). **Security Settings** determines whether wallet RPCs and Tor isolation may run (locked out under `Local only`), while **Privacy Audit** inspects every move before you sign and your wallet auto-locks on sleep or after 60 minutes idle.

## Top Stories (Human + Agent)

1. **Fund your AI without linking your personal wallet (`Privacy Pools v2`, Live in `0.11.0-1188` Mac Beta):** Move ETH or USDC on Base, Ethereum, or Sepolia into Privacy Pools v2 over isolated Tor circuits, then open **Fund AI** to top up Venice, Surplus, OpenGradient, Taskmarket Requester, or zkAPI through a fresh one-time address—with zero ETH gas needed on exit. Pay any `0x` address or `.eth` name (resolved over Tor), review fees before Touch ID, and keep an unconditional **Ragequit** exit back to your deposit address even if screening servers go offline.
2. **Verify every fee and keep keys locked on your device (`RAILGUN`, Test Chain & Sepolia live; mainnet compile-locked pending audit):** Inspect `0zk` transfers, read-only **Viewing keys** (auto-clearing from clipboard after 30 seconds), and strict on-chain **Chainlink** quorum fee checks (blocking stale or missing feeds) before any broadcaster relay or private swap preview. USB-only Ledger and Trezor setup blocks Bluetooth, NFC, and retired Nano S devices and uses **hardware-derived software custody** (`hardware_derived_software`: your USB device signs a deterministic challenge to derive your `0zk` wallet, and derived keys are sealed in your OS vault—spending proofs are generated locally and **not** signed on the hardware screen).
3. **Send shielded Zcash with memos your AI never sees (`Zcash Orchard`, Testnet Beta):** Create an isolated 24-word ZIP-32 SQLCipher wallet (`utest1…`) that issues shielded-only Orchard Unified Addresses and never generates a public `t-address`. Encrypted memos stay inert on your device and are never shared with Chat or MCP tools; mainnet stays locked until Phase 4 audit.

## Why Have a Private Money Hub Inside an AI App?

Traditional wallets and AI accounts leak metadata in opposite directions:
- Paying an AI API straight from your main hardware wallet, ENS address, or exchange account links every chat top-up and coding-agent spend directly back to your net worth and public identity.
- Conversely, earning `USDC` from [Darkbloom](/docs/cloak/work/darkbloom) or [Taskmarket](/docs/cloak/work/taskmarket) and immediately spending from that exact same public address tells everyone observing the chain which operator completed which jobs and what AI models they query next.

Cloak's **Private** sphere closes that loop cleanly—giving you shielded custody, strict identity separation, Tor-isolated RPC brokers, and guided anti-footgun guardrails in one place.

## What Lives in the Private Workspace (`0.11.3` Stable Status)

| Subsystem | What it does | Honest `0.11.3` availability |
| --- | --- | --- |
| **[Privacy Pools v2](/docs/cloak/private/privacy-pools-v2)** | Compliant ZK deposit/transfer/unshield across **Base**, **Ethereum**, and **Sepolia** (`ppUSDC`, `ppETH`, native `ETH`) via 0xbow's ASP sets, **ASP-independent `ragequit`** failsafe, **unconditional deposit + ragequit verifier codehash checks**, **Base/L2 ENS over Tor**, inline `anon_funds_ppv2` pack install, per-tx rotating Tor circuits, best-fit note selection, inbound note discovery, unified ETH recovery, and Lean 4 `CloakPPv2` verification (`13` theorems). | **Live-capable** behind Beta Terms acceptance + on-demand `91 MB` `anon_funds_ppv2` pack (`PROD_EXCLUSION_OK` keeps JS/Node/ZK out of main app). |
| **[RAILGUN](/docs/cloak/private/railgun)** | `0zk` shielded UTXO note privacy, Spending vs scoped Viewing Keys, Private Proofs of Innocence (`1h` standby + ZK exclusion proofs), and relayer/broadcaster design. | **Testnet & preview only:** Test Chain & Sepolia live; mainnet execution, swaps, and shielded AI execution remain **compile-locked / quote-preview gated** pending independent audit. |
| **Shielded Wallet Hardening (`6` Integrations + Hardware Policy)** | Offline EVM wallet creation/import, Chainlink oracle sanity heartbeats (`1h` ETH/USD, `24h` USDC/USD), `.cloakvault` backup/restore, and hardened state machines + `hardware_derived_software` custody policy across 6 private integrations (`4dfe3895`..`67c7cc7f`). | **Active** in `0.11.0` across desktop builds (`ERC-5564` stealth scanning/sweeping is **not implemented**—do not send funds to `st:` addresses; physical USB Ledger/Trezor Gate 2 pending). |
| **Cloud & Work Funding Hub** | Gasless **Tor `EIP-3009` Work → Private** bridge (from Taskmarket / Darkbloom Base `USDC` into Private Funds) and private withdrawal directly into fresh isolated **Venice**, **Surplus**, **OpenGradient (`$OPG`)**, **Taskmarket Requester**, or **zkAPI (`ETH`)** wallets. | **Active** on Base (`8453`), Ethereum (`1`), and Sepolia (`11155111`). |
| **Zcash (`ZEC`) Isolated Vault** | Dedicated 24-word ZIP-32 mnemonic & SQLCipher shielded sync worker (`anon_funds_zcash` Apple-notarized on-demand pack) with inline pack installation over Tor, strict `.stalePin`/missing-pack creation guards, 1-click **Get Testnet ZEC** faucet on empty Testnet wallets, and isolated `.cloakzcash` recovery (`ZcashWalletLifecycle.tla`). | **Testnet Beta:** active on testnet with strict **mainnet gated** until Phase 4 audit completes. |
| **[Aztec Private (`zk.money`)](/docs/cloak/private/aztec-tacit)** | Native `zk.money` preview, Secure Enclave AA, L1↔L2 bridge, AuthWit, Darwin `realpath` Seatbelt containment, single-use receive requests, and `AztecBrokerPolicy` posture gating via the on-demand `anon_funds_aztec` pack pipeline. | **Public testnet-only preview (`0.11.3` Stable & Beta):** Mainnet compile-locked off (`isMainnetEnabled == false`); optional Aztec runtime-pack binaries/SDKs remain excluded from base production `Cloak.app` (`verify_prod_exclusion.py`). |
| **[Zama Confidential Tokens](/docs/cloak/private/aztec-tacit)** | Confidential ERC-20 token drafts on Sepolia with plain-language **Who can see or spend?** permissions, registry validation, bounded agent proposals (balance disclosure is blocked with `403` by default), and restart-safe Activity journal. | **Public Sepolia preview (`0.11.3` Stable & Beta):** Allowed in **All modes** only (blocked in **Anon only**, **Local only**, and **Offline Session** because wallet addresses and activity stay visible on-chain). Local prepared-only preview; mainnet compile-locked off. |
| **[SEAL (Sepolia)](/docs/cloak/private/aztec-tacit)** | Post-quantum hash-based private cash & Aave Earn pool on Sepolia with 7-day **Reclaimable** default sends, zero ASPs, zero protocol viewing keys, macOS `sandbox-exec` + Tor, and real encrypted `0600` backup export. | **Public Sepolia preview (`0.11.3` Stable & Beta):** Mainnet compile-locked off; requires SHA-256-verified local `seal` binary before **Send Privately** or **Export Backup** unlocks. |
| **[Tacit & STARFISH V2](/docs/cloak/private/aztec-tacit)** | Dual-leg STARFISH archive continuity verifier, live on-chain Ethereum contract & 4-chain ERC-8810 PQ inspection over Tor, sandboxed Swarm pre-flight, hardened state machines & MCP registry, and local-only `cloak_tacit_review` MCP tool. | **Public preview (`0.11.3` Stable & Beta):** Offline archive continuity and Tor contract inspection live; live shielded STARFISH deposits/sends not active yet. |
| **[Kohaku & PQAI Devnets](/docs/cloak/private/kohaku-pq-ethereum)** | Ethereum Foundation **Kohaku** integration, live **`hegota-devnet-0`** manifest & offline **`EIP-8182`** verifier, stateless **`LeanSPHINCS`** Keccak signing, **`EIP-8141` Frame Tx (`0x06`)**, and non-ZK **`LeanPCS` WHIR** prototype benchmarks targeting Daisugi / Hegota PQAI devnets. | **Public PQAI devnet preview (`0.11.3` Stable & Beta):** Hard-blocked on Ethereum Mainnet (`1`), Base (`8453`), and Sepolia (`11155111`); disposable devnet keys only. |

## Anti-Footgun Guardrails & Formal State Machines (`SM-1`–`SM-7`)

Zero-knowledge pools do not protect privacy if users make basic behavioral mistakes—like depositing `0.13742 ETH` and withdrawing `0.13742 ETH` four minutes later, or reusing one public wallet across Work earnings and Private AI spending. Cloak builds active **Anti-Footgun Guardrails** (`privacy_guardrails.rs` + `ShieldedWalletAnonymity.swift`) directly into **Prepare → Review → Confirm**:

- **Privacy Audit & Uncommon-Amount Snap:** Warns when your planned amount is uniquely identifiable (`uncommon amount`) and offers 1-click snapping to clean round denominations (`0.1 ETH`, `100 USDC`, etc.).
- **Timing & Pool-Traffic Checks:** Alerts if a deposit is exited inside risky short windows (`< 6 hours` high risk, `< 24 hours` caution) or before **`15+` intervening pool deposits** have built up crowd cover.
- **24-Hour Subset-Sum & Split-Exit Detection:** Flags split withdrawals whose sum closely reconstructs an earlier deposit inside 24 hours, plus guides **Offline Multi-Leg Schedule Plans** with jittered cooldown targets.
- **Cross-Persona Collision Blocking:** Checks whether a chosen destination address matches your Taskmarket Worker, Darkbloom Earner, Cloud AI wallet, or known public identities—blocking accidental doxxing links.
- **Hardened `SM-1`–`SM-7` State Machines (`EphemeralAllocationAndAck.tla`):** Input-bound risk acknowledgment (no stale checkmarks after editing amount/chain/recipient), ephemeral wallet allocation saved **before** broadcast (`allocated_unfunded` so crashes never lose freshly derived keys), ceremony + async-generation cancellation fencing, and strict `Private` Tor circuit isolation.

## Step-by-Step: Moving Funds Safely Through Private Funds

1. Confirm your **Security Profile** is set to **`All modes`** (or **Start Tor** enabled inside Settings for **Use Tor for Cloak Private Funds**).
2. Open **Private** (`⌘⌥5`), review and accept the **Beta Terms** modal, and back up your `.cloakvault` file first via **Settings → Wallets**.
3. Wait for Cloak's on-demand `91 MB` `anon_funds_ppv2` pack to verify via SHA-256 and sync the pool root (bulk-only ASP queries over Tor).
4. Deposit a clean rounded denomination (or bridge idle **Taskmarket / Darkbloom** Base `USDC` via the 2-step **gasless Tor Work → Private** flow: **Step 1 of 2: Public transfer** to staging → **Step 2 of 2: Shield into pool**, required for privacy—never stop after Step 1 assuming funds are already shielded).
5. Respect Cloak's cooldown & crowd-size audit cues, then withdraw to a **fresh isolated ephemeral wallet** earmarked strictly for **Venice**, **Surplus**, **OpenGradient**, **Taskmarket Requester**, or **zkAPI**—never back to your original funding address.

> **Windows & Linux Note (`0.11.0-beta.1`):** Cloak compiles the exact same Rust `wallet/engine`, `privacy_guardrails.rs`, Privacy Pools v2 worker (now exposing Tor ENS `.eth` recipient resolution on Windows and Linux), and `SM-1`–`SM-7` state-machine protections into the Tauri desktop app on **Windows 11** (`DPAPI` key storage) and **Linux** (`oo7` / Secret Service key storage). Across macOS `0.11.0 Beta (985)` and Windows/Linux `0.11.0-beta.1`, 40-integration hardening fixes settlement, sweep, rounding, mainnet-preview, and quote-expiry guards across Privacy Pools v2, RAILGUN, Kohaku, Zcash (routing Zcash backup links directly to the Zcash rail), Chainlink, Ledger, Trezor, Circle Arc, Relay, CoW, and Across; Private Funds remains Beta/dev-gated where listed above.

## Use Cases

### Use Case 1: Cleanly Funding Cloud AI From Idle Desktop Earnings
Earn Base `USDC` completing local `$0` tasks on [Taskmarket](/docs/cloak/work/taskmarket) or serving [Darkbloom](/docs/cloak/work/darkbloom). Move earnings over **gasless Tor EIP-3009** into **Privacy Pools v2**, wait across real deposit activity, and withdraw into a fresh dedicated **Venice** or **Surplus** AI wallet.

### Use Case 2: Avoiding Common ZK Pool Timing & Amount Traps
New privacy users frequently lose anonymity by depositing odd decimal amounts or immediately splitting back to one address. Cloak's **Privacy Audit** catches uncommon decimals, low anonymity sets, and cross-persona collisions *before* a single ZK proof generates.

### Use Case 3: Hardware-Backed Self-Custody & `.cloakvault` Portability
Isolate shielded balances from browser extension wallets completely while keeping a password-encrypted `.cloakvault` recovery backup (`Argon2id` / `600k PBKDF2` + AEAD, `0o600`) offline in your password manager.

## Try combining with…

- [Privacy Pools v2 Explained](/docs/cloak/private/privacy-pools-v2) — deep walkthrough of ASPs, inclusion proofs, ASP-independent `ragequit`, Base/L2 Tor ENS, and Lean 4 formal proofs.
- [RAILGUN Explained](/docs/cloak/private/railgun) — deep walkthrough of `0zk` addresses, viewing keys, Private Proofs of Innocence, and broadcasters.
- [Aztec Private (`zk.money`), Zama, SEAL & Tacit / STARFISH V2](/docs/cloak/private/aztec-tacit) — public testnet/preview rails in `0.11.3` with mainnet compile-locked off and optional pack binaries excluded from base `Cloak.app`.
- [Kohaku, PQAI Devnets & Agent-Native Private Money](/docs/cloak/private/kohaku-pq-ethereum) — understand why agent-native private money + local AI inside one shell creates a distinct category.
- [Wallet Security, Encrypted Backups & Recovery](/docs/cloak/wallets) — master `.cloakvault` recovery, per-chain deposit rules, and the 30-day zkAPI rule.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Workspace & modules:** `CloakSphere.privateFunds` (`⌘⌥5` / `Ctrl+Alt+5`), Rust core `wallet/engine`, formal models `PrivacyPoolsV2Lifecycle.tla`, `PrivacyPoolsWorkerAndReconcile.tla`, `EphemeralAllocationAndAck.tla`, `ZcashWalletLifecycle.tla`, `PqFramesAccountLifecycle.tla`, `ShieldedWalletLeanPcs.tla`, Lean 4 `CloakPPv2` (`13` theorems, `0` `sorryAx`).
- **Oracles & packs:** Chainlink heartbeats (`1h` ETH/USD, `24h` USDC/USD); on-demand `91 MB` `anon_funds_ppv2` pack (`@0xbow/privacy-pools-v2-sdk@1.1.0`, `PROD_EXCLUSION_OK`).
- **Guardrails (`SM-1`–`SM-7`):** Input-bound risk acknowledgement, `allocated_unfunded` persistent key write before broadcast, cross-persona collision blocking, `24h` subset-sum alert, cooldown + `15+` deposit checks, per-tx Tor circuit rotation (`97643144`), bulk-only ASP query policy (`pp asp bulk-only`).
- **4-state matrix:**
  - *Live-capable in `0.11.0`:* Privacy Pools v2 (Base/Ethereum/Sepolia), Offline EVM wallet + `.cloakvault`, Work→Private gasless Tor bridge. (`ERC-5564` stealth scanning & sweeping are **not implemented**—never receive funds to `st:` addresses.)
  - *Gated / Preview:* RAILGUN mainnet execution compile-locked pending audit (Test Chain & Sepolia live; CoW/Across swaps quote-preview only; `hardware_derived_software` USB custody), Zcash (`testnet` active, `mainnet` locked until Phase 4 audit), and public testnet/preview rails in `0.11.3` — Aztec Private (`zk.money`, optional `anon_funds_aztec` pack binaries excluded from base `Cloak.app` via `verify_prod_exclusion.py`), PQAI Ethereum (live `hegota-devnet-0` + offline `EIP-8182`), SEAL (Sepolia), Tacit/STARFISH V2, and Zama (Sepolia) — all with mainnet compile-locked off.

</details>
