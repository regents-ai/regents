> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

Ethereum is shifting toward **wallet-native privacy** ([Kohaku](https://ethereum.org)) and **post-quantum transaction readiness** (**PQAI devnets**, **LeanSPHINCS**, and **`EIP-8141` Frame Transactions**). At the same time, Regents Cloak is evolving into a new product category: **an agent-native private wallet + local/cloud AI manager in one inspectable application**.

> **Honest Devnet Preview Posture (`0.11.5-1517` Stable & Beta):** Cloak's **PQAI Ethereum** workspace (**`LeanSPHINCS`**, **`EIP-8141` Frame Transactions (`0x06`)**, live **`hegota-devnet-0`** manifest + offline **`EIP-8182`** verifier, and **`LeanPCS` WHIR** targeting Daisugi / Hegota PQAI devnets) is live in public **Mac `0.11.5 (1517)` Stable & Beta** builds for devnet inspection and remains **hard-blocked on Ethereum Mainnet (`1`), Base (`8453`), and Sepolia (`11155111`)** (disposable software devnet keys only; unshipped `cloak-pq-frames` / `cloak-lean-bench` helper binaries remain excluded from production bundles). Production Cloak ships live-capable EVM custody, Privacy Pools v2, and macOS-only `zkAPI` today while preparing cleanly alongside Kohaku and Ethereum PQAI upgrades. *(Do not send funds to `ERC-5564` `st:` stealth addresses—incoming announcement scanning and sweeping are not implemented yet.)*

> **How this connects Cloak's five pillars:** Kohaku and PQAI security protect the bottom layers (**Private Payments** and **Security Settings**), while putting them inside the exact same desktop shell as **Local AI**, **Private Cloud AI**, and **Cloak Incognito** enables something browser-extension wallets cannot do alone: **private intelligence deciding *when*, *where*, and *under what firewall/budget policy* your money moves.**

## Top Stories (Human + Agent): Isolated Proving Hygiene & Zcash Testnet Beta

1. **Sandboxed local proving (`SandboxedWalletProcess`, Live in `0.11.0-1188` Mac Beta):** Both Cloak's Rust `cloak-wallet` engine (powered by Kohaku's RAILGUN prover) and the on-demand Zcash worker (`anon_funds_zcash`) launch under macOS `sandbox-exec` with direct network access denied except through Cloak's loopback allowlisted Tor tunnel. Every proving artifact is SHA-256 verified before private witness material touches it.
2. **Send shielded Zcash with memos your AI never sees (`Zcash Testnet Beta`):** Switch to **Zcash (ZEC)** inside **Private Funds** to create or restore a dedicated 24-word ZIP-32 wallet stored in its own encrypted SQLCipher database (completely separate from your 12-word EVM wallet and `.cloakvault` v1 backups, supporting ZIP-32 quantum-safe key derivation). Cloak issues shielded-only Orchard Unified Addresses (`utest1…`, never a transparent `t-address`), computes balances and fees in exact integer zatoshis, reconciles uncertain broadcasts after crashes, and keeps encrypted memos strictly inert on your device—never shared with Chat, Local Context, or MCP tools. Both EVM and Zcash wallets lock automatically on sleep or after 60 minutes idle. *(Mainnet remains locked until Phase 4 audit.)*
3. **Inspect live `hegota-devnet-0` & offline `EIP-8182` without risking real funds (`0.11.5` Stable & Beta Devnet Preview):** Open **Private → PQAI Ethereum** to inspect the live **`hegota-devnet-0`** manifest, run the offline **`EIP-8182`** verifier, and inspect Daisugi Devnet-0 (`chainId 701563864`) `EIP-8141`/`8250` Frames & `LeanSPHINCS` plans (hard-blocked on Mainnet, Base, and Sepolia; disposable software devnet keys only) alongside non-ZK synthetic `leanPCS` WHIR (`EvidenceLevel::PcsOpeningVerified`) concepts where real wallet notes are blocked.

## Part 1: Why Ethereum Built Kohaku & PQAI Devnets

### 1. The Kohaku Privacy Wallet Framework
Introduced by the **Ethereum Foundation**, **[Kohaku](https://ethereum.org)** (`@kohaku-eth/pq-account` and open modular wallet SDKs) addresses a fundamental weakness in mainstream Ethereum UX: standard wallets leak balances, RPC IP queries, and social graphs by default, while privacy tools (RAILGUN, Privacy Pools, stealth addresses) forced users into fragmented standalone UIs.

Kohaku establishes a shared **"privacy OS" architecture** for wallets:
- **Bundled Light-Client & Transport Hygiene (Helios / Tor-like isolation):** Prevents public RPC nodes from trivially tying your IP address to every `eth_getBalance` or `eth_call`.
- **Unified Privacy Protocol Adapters:** Routes value cleanly across compliant Privacy Pools, RAILGUN `0zk` notes, and stealth payments behind one wallet interface.
- **Post-Quantum Account Adapters (`ethereum/kohaku` PR `#258`):** Experiments natively with modular post-quantum signing schemes and ZK recovery.

### 2. Post-Quantum & AI (`PQAI`) Security & "Harvest Now, Decrypt Later"
The Ethereum Foundation elevated **Post-Quantum & AI (`PQAI`) security** alongside target upgrades such as **Hegotá**, spinning up public **PQAI / Daisugi devnets** (`daisugi-devnet-0` / `pq-devnet-1`) to test quantum-safe execution and consensus under real network rules.

For privacy wallets specifically, quantum risk isn't distant: adversaries recording today's encrypted on-chain memos or ECDSA signatures could later break discrete-log schemes once large fault-tolerant quantum machines arrive (**"Harvest Now, Decrypt Later"**). Moving transaction authorization off bare `ECDSA` (`secp256k1`) is Layer 1 of defense.

### 3. `LeanSPHINCS` & Versioned `EIP-8141` Frames (`0x06`) Inside Cloak
Inside Cloak's experimental `wallet/engine/src/pq_frames.rs` (dev-gated):
- **Stateless Hash-Based Signing (`lean_sphincs` from `leanEthereum/leanVM`):** Selected specifically over stateful `lean_xmss` because stateful schemes carry a catastrophic leaf-index reuse footgun if a user ever restores a wallet snapshot. `LeanSPHINCS` hashes deterministically with Keccak-256 (`N=16`, `7,740`-byte signatures verified in `515` Keccak permutations, `32`-byte `SK.seed`, `2^30` lifetime), cutting signature overhead significantly compared to early draft baselines while keeping mathematical assumptions purely hash-based (no lattice assumptions for signatures) and computer-verified in Lean 4 specs.
- **`EIP-8141` Frame Transactions (`FRAME_TX_TYPE = 0x06`):** Replaces monolithic EOA signatures with explicit `DEFAULT`, `VERIFY`, `SENDER`, and **`PROOF`** frames (`[chain_id, nonce, sender, frames, fees, blob_versioned_hashes]`), strict 2D gas (`EIP-8037`), and per-frame receipts (`0x0` revert / `0x1` success / `0x2` skipped atomic batch).
- **Honest Cryptographic Limits:** Upgrading **Layer 1 (`LeanSPHINCS` account authorization)** does **not** magically make **Layer 2** BN254 Groth16 SNARKs (Privacy Pools v2 / RAILGUN), `X25519` note encryption, or underlying L1/L2 consensus post-quantum yet—and Ledger/Trezor USB dongles do not sign `LeanSPHINCS` frames today. Cloak labels those boundaries explicitly (`PqFramesAccountLifecycle.tla`, `ShieldedWalletLeanPcs.tla`).

## Part 2: Why an Agent-Native Private Wallet + AI Manager Is a New Category

Why build a **private payments wallet** directly inside an **AI desktop app** instead of shipping two separate apps?

1. **Money & Intelligence Meet at `HTTP 402` (`x402`, `MPP`, `zkAPI`, `$OPG`, `Taskmarket`):** Agents today don't just chat—they **pay per API turn**, **post USDC bounties**, **claim paid work**, **rebalance credits across chains**, and **subscribe to verified inference**. Doing this safely via a browser MetaMask popup every 30 seconds breaks autonomous work; handing an autonomous AI agent an unguarded seed phrase inside `.env` is reckless!
2. **A Shared Pre-Send Privacy & Spend Control Plane:** Because Cloak manages **both** the inference firewall (`Private Data Mask`, Cloak Incognito) **and** the wallet (`SpendLedger`, `ShieldedGrantLedger`, `PrivacyAudit`), the *wallet* knows *why* an agent wants funds (`Taskmarket Margin Guard`: is the API bill lower than the bounty payout? `ShieldedGrantLedger`: did this grant come from an untrusted prompt injection?) and the *AI manager* knows *not* to leak private wallet/identity context into cloud requests.
3. **Persona Separation Without Operational Exhaustion:** In separate tools, users copy `USDC` earned from work straight into AI API wallets using the same `0x…` EOA—erasing privacy instantly. Cloak automates **gasless Tor Work → Private Pools → fresh isolated Cloud AI wallet** in one native desktop loop.
4. **Local Intelligence Protecting Your Wallet UX:** Instead of trusting a remote SaaS copilot with your balances, **Local AI** (`$0`) helps verify contracts, summarize diffs, and plan multi-step workflows completely offline—while `wallet/engine` asks your **Touch ID / Face ID / Windows Hello** before releasing real signatures.

> **Windows & Linux Note:** Cloak's dev-gated `pq_frames.rs` and `LeanPCS` engines live inside shared cross-platform Rust `wallet/engine` (`macOS`, `Windows`, `Linux`). In all release builds (`0.10.6`) across all three desktop OSes, these experimental PQ-Frames / Daisugi paths are excluded or dev-gated until Kohaku & upstream Hegotá specs freeze cleanly.

## Use Cases

### Use Case 1: Tracking Ethereum's PQ & Kohaku Roadmap Without Unsafe Mainnet Hacks
Learn how `LeanSPHINCS`, `EIP-8141` `0x06` Frame transactions, and Kohaku's Helios + Pool adapter vision fit together cleanly—and why Cloak isolates `DaisugiDemo` devnets strictly away from Mainnet (`chainId 1`) and Base (`8453`).

### Use Case 2: Understanding "Agent-Native Private Money" in Action Today
Even before `LeanSPHINCS` reaches Ethereum Mainnet, experience the integrated model today: [Taskmarket](/docs/cloak/work/taskmarket) **Margin Guard** + `ShieldedGrantLedger` + **Private Data Mask** + [Privacy Pools v2](/docs/cloak/private/privacy-pools-v2) + keyless `x402`/`MPP`/`zkAPI` AI payments working under one set of guardrails.

### Use Case 3: Preparing Post-Quantum Operational Habits Early
Adopt Cloak's Layer 3 network hygiene (`tor 0.4.9.16`, minimal RPC metadata, offline `.cloakvault` rotation, modest working balances) now so future Layer 1 PQ account migrations require switching signing schemes rather than rethinking your whole workflow.

## Try combining with…

- [Privacy Pools v2 Explained](/docs/cloak/private/privacy-pools-v2) — live compliant ZK pools powering Cloak's Work → Private → Cloud loop today.
- [RAILGUN Explained](/docs/cloak/private/railgun) — the other major Kohaku-aligned privacy protocol inside Cloak's Private hub.
- [Private Funds Overview & Anti-Footgun Guardrails](/docs/cloak/private) — full `0.10.6` honesty matrix across live vs preview vs dev-gated subsystems.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Ethereum references:** Kohaku privacy wallet framework (`@kohaku-eth/pq-account`, `ethereum/kohaku` PR `#258`), `leanEthereum/leanVM` (`crates/lean_sphincs`, pinned `PROTOCOL_VERSION = 5`, `KeccakN16W2V64T128H8810F24A10`: `32B` `SK.seed`, `32B` `PK`, `7,740B` sig, `515` Keccak permutations, `2^30` lifetime), `EIP-8141` Frame Tx (`FRAME_TX_TYPE = 0x06`, `DEFAULT/VERIFY/SENDER/PROOF`, 2D gas `EIP-8037`), `DaisugiDemo` (`chainId: 701563864`).
- **Cloak devnet guard & security invariants:** Promoted to public devnet preview in `0.11.2`, expanded in `0.11.3` with the live `hegota-devnet-0` manifest and offline `EIP-8182` verifier, and carried forward in `0.11.5 (1517)` while `cloak-pq-frames` / `cloak-lean-bench` helper binaries remain excluded from production bundles (`scripts/verify_prod_exclusion.py`). Blocks requests (`frames profile_not_activated`) on Mainnet (`1`), Base (`8453`), and Sepolia (`11155111`). `CSW2` AEAD+AAD `0o600` keystore + `PqTxJournal` intent-hash immutability. Formal models: `PqFramesAccountLifecycle.tla`, `ShieldedWalletLeanPcs.tla`.
- **4-state status (`0.11.5-1517` Mac Stable & Beta):** `SandboxedWalletProcess` isolation, Zcash Shielded Orchard **Testnet Beta** (inert local memos, 60-min idle + sleep lock, mainnet locked until Phase 4 audit), and **PQAI Ethereum** live `hegota-devnet-0` + offline `EIP-8182` + Daisugi devnet preview (`EIP-8141` / `LeanSPHINCS`, hard-blocked on Mainnet/Base/Sepolia) are public in Mac `0.11.5 (1517)` Stable & Beta.

</details>
