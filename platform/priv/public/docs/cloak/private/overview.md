> **Cloak 0.11.x guide** · [Mac {{cloak_docs_release}}](/docs/cloak#mac-beta)

**Mac beta.** Leaving **Money** clears sensitive details while the rest of Cloak stays open. **Lock** locks the whole app. Check the network and required downloads on the integration page. Zcash requires a verified helper and is unavailable without it. **Coinbase for Agents** opens the same account from Money and Work. Check device sign-in and review proposals. In [Tacit](/docs/cloak/private/aztec-tacit), start with a disposable Starfish identity.

Open **Private** to check which wallets and networks your build supports. Before funding a wallet, read the [backup guide](/docs/cloak/wallets). The encrypted `.cloakvault` archive excludes shielded recovery phrases.

> **Do NOT Send Funds to `ERC-5564` Stealth (`st:`) Addresses:** Incoming `ERC-5564` Announcement scanning and stealth-address sweeping are **not implemented yet** in Cloak. Never receive or withdraw funds into an `st:` stealth address—use a fresh regular `0x` ephemeral wallet managed by Cloak instead so funds remain recoverable.

> **Beta, audit & BN254 honesty:** Regents Cloak is open-source beta software that has **not** completed an independent third-party cryptographic security audit. Both Privacy Pools v2 and RAILGUN use Groth16 proofs over BN254—following the [Ethereum Foundation BN254 security warning ↗](https://blog.ethereum.org/2026/12/06/bn254-security-warning) (December 6, 2026), keep shielded balances modest (`$5–$50`), accept the in-app **Beta Terms** modal before unlocking Private Funds, and back up your recovery vault immediately ([`.cloakvault`](/docs/cloak/wallets)).

In Cloak 0.12.0, open **Private** and choose a tool for the task.

- **Monerium** connects SEPA transfers to EURe.
- **Gnosis VPN** shows exit destinations on the HOPR mixnet.
- **Signer & DeFi** lets you review transaction details and token approvals on your device.

## What can someone else see?

Public funding transfers, deposits and withdrawals can reveal amounts, addresses and timing. Even when a protocol hides activity inside a pool, those public records can still be linked. Paying a provider privately also leaves the contents of a [cloud request](/docs/cloak/cloud) subject to that provider’s terms.

- [Privacy Pools v2](/docs/cloak/private/privacy-pools-v2) has public deposits and withdrawals. Check the asset, network and withdrawal conditions.
- [RAILGUN](/docs/cloak/private/railgun) uses a separate shielded balance. Sharing a viewing key can reveal activity even though it gives no spending authority.
- **Zcash** uses its own recovery material. In the testnet beta, use test funds only.

## What Lives in the Private Workspace (`0.11.5` Stable Status)

| Subsystem | What it does | Honest `0.11.5` availability |
| --- | --- | --- |
| **[Privacy Pools v2](/docs/cloak/private/privacy-pools-v2)** | Compliant ZK deposit/transfer/unshield across **Base**, **Ethereum**, and **Sepolia** (`ppUSDC`, `ppETH`, native `ETH`) via 0xbow's ASP sets, **ASP-independent `ragequit`** failsafe, **unconditional deposit + ragequit verifier codehash checks**, **Base/L2 ENS over Tor**, inline `anon_funds_ppv2` pack install, per-tx rotating Tor circuits, best-fit note selection, inbound note discovery, unified ETH recovery, and Lean 4 `CloakPPv2` verification (`13` theorems). | **Live-capable** behind Beta Terms acceptance + on-demand `91 MB` `anon_funds_ppv2` pack (`PROD_EXCLUSION_OK` keeps JS/Node/ZK out of main app). |
| **[RAILGUN](/docs/cloak/private/railgun)** | `0zk` shielded UTXO note privacy, Spending vs scoped Viewing Keys, Private Proofs of Innocence (`1h` standby + ZK exclusion proofs), and relayer/broadcaster design. | **Testnet & preview only:** Test Chain & Sepolia live; mainnet execution, swaps, and shielded AI execution remain **compile-locked / quote-preview gated** pending independent audit. |
| **Shielded wallet recovery** | Keep the shielded wallet’s 12-word recovery phrase separately from the operating-wallet `.cloakvault` backup. | [Review the recovery checklist](/docs/cloak/wallets). |
| **Cloud & Work Funding Hub** | Gasless **Tor `EIP-3009` Work → Private** bridge (from Taskmarket / Darkbloom Base `USDC` into Private Funds) and private withdrawal directly into fresh isolated **Venice**, **Surplus**, **OpenGradient (`$OPG`)**, **Taskmarket Requester**, or **zkAPI (`ETH`)** wallets. | **Active** on Base (`8453`), Ethereum (`1`), and Sepolia (`11155111`). |
| **Zcash (`ZEC`) Isolated Vault** | Dedicated 24-word ZIP-32 mnemonic & SQLCipher shielded sync worker (`anon_funds_zcash` Apple-notarized on-demand pack) with inline pack installation over Tor, strict `.stalePin`/missing-pack creation guards, 1-click **Get Testnet ZEC** faucet on empty Testnet wallets, and isolated `.cloakzcash` recovery (`ZcashWalletLifecycle.tla`). | **Testnet Beta:** active on testnet with strict **mainnet gated** until Phase 4 audit completes. |
| **[Aztec Private (`zk.money`)](/docs/cloak/private/aztec-tacit)** | Native `zk.money` preview, Secure Enclave AA, L1↔L2 bridge, AuthWit, Darwin `realpath` Seatbelt containment, single-use receive requests, and `AztecBrokerPolicy` posture gating via the on-demand `anon_funds_aztec` pack pipeline. | **Public testnet-only preview (`0.11.5` Stable & Beta):** Mainnet compile-locked off (`isMainnetEnabled == false`); optional Aztec runtime-pack binaries/SDKs remain excluded from base production `Cloak.app` (`verify_prod_exclusion.py`). |
| **[Zama Confidential Tokens](/docs/cloak/private/aztec-tacit)** | Confidential ERC-20 token drafts on Sepolia with plain-language **Who can see or spend?** permissions, registry validation, bounded agent proposals (balance disclosure is blocked with `403` by default), and restart-safe Activity journal. | **Public Sepolia preview (`0.11.5` Stable & Beta):** Allowed in **All modes** only (blocked in **Anon only**, **Local only**, and **Offline Session** because wallet addresses and activity stay visible on-chain). Local prepared-only preview; mainnet compile-locked off. |
| **[SEAL (Sepolia)](/docs/cloak/private/aztec-tacit)** | Post-quantum hash-based private cash & Aave Earn pool on Sepolia with 7-day **Reclaimable** default sends, zero ASPs, zero protocol viewing keys, macOS `sandbox-exec` + Tor, and real encrypted `0600` backup export. | **Public Sepolia preview (`0.11.5` Stable & Beta):** Mainnet compile-locked off; requires SHA-256-verified local `seal` binary before **Send Privately** or **Export Backup** unlocks. |
| **[Tacit & STARFISH V2](/docs/cloak/private/aztec-tacit)** | Dual-leg STARFISH archive continuity verifier, live on-chain Ethereum contract & 4-chain ERC-8810 PQ inspection over Tor, sandboxed Swarm pre-flight, hardened state machines & MCP registry, and local-only `cloak_tacit_review` MCP tool. | **Public preview (`0.11.5` Stable & Beta):** Offline archive continuity and Tor contract inspection live; live shielded STARFISH deposits/sends not active yet. |
| **[Kohaku & PQAI Devnets](/docs/cloak/private/kohaku-pq-ethereum)** | Ethereum Foundation **Kohaku** integration, live **`hegota-devnet-0`** manifest & offline **`EIP-8182`** verifier, stateless **`LeanSPHINCS`** Keccak signing, **`EIP-8141` Frame Tx (`0x06`)**, and non-ZK **`LeanPCS` WHIR** prototype benchmarks targeting Daisugi / Hegota PQAI devnets. | **Public PQAI devnet preview (`0.11.5` Stable & Beta):** Hard-blocked on Ethereum Mainnet (`1`), Base (`8453`), and Sepolia (`11155111`); disposable devnet keys only. |

## Anti-Footgun Guardrails & Formal State Machines (`SM-1`–`SM-7`)

Zero-knowledge pools do not protect privacy if users make basic behavioral mistakes—like depositing `0.13742 ETH` and withdrawing `0.13742 ETH` four minutes later, or reusing one public wallet across Work earnings and Private AI spending. Cloak builds active **Anti-Footgun Guardrails** (`privacy_guardrails.rs` + `ShieldedWalletAnonymity.swift`) directly into **Prepare → Review → Confirm**:

- **Privacy Audit & Uncommon-Amount Snap:** Warns when your planned amount is uniquely identifiable (`uncommon amount`) and offers 1-click snapping to clean round denominations (`0.1 ETH`, `100 USDC`, etc.).
- **Timing & Pool-Traffic Checks:** Alerts if a deposit is exited inside risky short windows (`< 6 hours` high risk, `< 24 hours` caution) or before **`15+` intervening pool deposits** have built up crowd cover.
- **24-Hour Subset-Sum & Split-Exit Detection:** Flags split withdrawals whose sum closely reconstructs an earlier deposit inside 24 hours, plus guides **Offline Multi-Leg Schedule Plans** with jittered cooldown targets.
- **Cross-Persona Collision Blocking:** Checks whether a chosen destination address matches your Taskmarket Worker, Darkbloom Earner, Cloud AI wallet, or known public identities—blocking accidental doxxing links.
- **Hardened `SM-1`–`SM-7` State Machines (`EphemeralAllocationAndAck.tla`):** Input-bound risk acknowledgment (no stale checkmarks after editing amount/chain/recipient), ephemeral wallet allocation saved **before** broadcast (`allocated_unfunded` so crashes never lose freshly derived keys), ceremony + async-generation cancellation fencing, and strict `Private` Tor circuit isolation.

## Review a payment

1. Identify the source wallet and check its recovery method. Confirm the network is the one you intended and check whether this is a preview, testnet or live operation.
2. Read the asset, amount, recipient, fee and any allowance. If a quote or recipient changes, review the new terms.
3. After signing, keep the transaction ID. Check the result of each step before starting another. If you lose the connection, look up the original transaction first. Signing alone does not establish that funds arrived.

> **Windows & Linux Note (`0.11.0-beta.1`):** Cloak compiles the exact same Rust `wallet/engine`, `privacy_guardrails.rs`, Privacy Pools v2 worker (now exposing Tor ENS `.eth` recipient resolution on Windows and Linux), and `SM-1`–`SM-7` state-machine protections into the Tauri desktop app on **Windows 11** (`DPAPI` key storage) and **Linux** (`oo7` / Secret Service key storage). Across macOS `0.11.0 Beta (985)` and Windows/Linux `0.11.0-beta.1`, 40-integration hardening fixes settlement, sweep, rounding, mainnet-preview, and quote-expiry guards across Privacy Pools v2, RAILGUN, Kohaku, Zcash (routing Zcash backup links directly to the Zcash rail), Chainlink, Ledger, Trezor, Circle Arc, Relay, CoW, and Across; Private Funds remains Beta/dev-gated where listed above.

## Changing computers

Verify the backup for each wallet before retiring the original device. On Mac, check **Wallet Backup Boundaries** in Settings. The shielded EVM wallet has a separate 12-word phrase. Zcash uses 24 words and a birthday height. [Check recovery options](/docs/cloak/wallets).

## Try combining with…

- [Privacy Pools v2 Explained](/docs/cloak/private/privacy-pools-v2) — deep walkthrough of ASPs, inclusion proofs, ASP-independent `ragequit`, Base/L2 Tor ENS, and Lean 4 formal proofs.
- [RAILGUN Explained](/docs/cloak/private/railgun) — deep walkthrough of `0zk` addresses, viewing keys, Private Proofs of Innocence, and broadcasters.
- [Aztec Private (`zk.money`), Zama, SEAL & Tacit / STARFISH V2](/docs/cloak/private/aztec-tacit) — public testnet/preview rails in `0.11.5` with mainnet compile-locked off and optional pack binaries excluded from base `Cloak.app`.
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
  - *Gated / Preview:* RAILGUN mainnet execution compile-locked pending audit (Test Chain & Sepolia live; CoW/Across swaps quote-preview only; `hardware_derived_software` USB custody), Zcash (`testnet` active, `mainnet` locked until Phase 4 audit), and public testnet/preview rails in `0.11.5` — Aztec Private (`zk.money`, optional `anon_funds_aztec` pack binaries excluded from base `Cloak.app` via `verify_prod_exclusion.py`), PQAI Ethereum (live `hegota-devnet-0` + offline `EIP-8182`), SEAL (Sepolia), Tacit/STARFISH V2, and Zama (Sepolia) — all with mainnet compile-locked off.

</details>
