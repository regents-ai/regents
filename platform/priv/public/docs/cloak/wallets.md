> **Updated for the latest release {{cloak_docs_release}}**

> **Beta software (`{{cloak_version}}`, tag `{{cloak_tag}}`):** Regents Cloak (`{{cloak_docs_release}}`) is public beta software and has **not** completed an independent third-party security audit. Treat Cloak's built-in wallets as **small working balances only** (for example, `$5–$50`), not cold storage.

Regents Cloak creates **zero Regents wallet custody** and **zero iCloud or cloud keychain sync**. Every crypto payment and private-wallet rail generates its key material strictly inside your computer's native sealed hardware/OS store (**macOS Data Protection Keychain**, **Windows DPAPI**, or **Linux Freedesktop Secret Service** via `oo7`)—and Cloak `0.10.6` pairs offline EVM wallet creation/import, hardened `.cloakvault` & `.cloakzcash` encrypted backups, Tempo `T14` retired-root-key cleanup, and strictly isolated Zcash vaulting with macOS `LAContext` Touch ID signing (`OwnerAuth`), `memset_s` recovery zeroization, OS-keyring `SecretStore` keys, and a zero-Keychain-prompt 3-boundary **Wallet Backup Boundaries** card in **Settings → General**.

> **How Wallet Security connects Cloak's five pillars:** Every balance across **Private Cloud AI** (Venice, Boundless, Surplus, OpenGradient `$OPG`, zkAPI), **Private Funds** (Privacy Pools v2, RAILGUN, `ERC-5564`, ZEC), and **Work** (Taskmarket sealed vault wallet) shares one rule: keys never cross into prompts, telemetry, or external agent tool arguments, and every remote RPC/bridge path respects **Security Settings** (`Local only` blocks wallet network calls immediately).

## 1. Per-Rail Key Isolation & Custody Model

Cloak intentionally separates wallets by role so an AI provider, public task bounty, or bridge never accidentally shares the same `0x…` persona:

| Wallet / Rail | Network & Asset | Local Storage & Isolation | Backup & Recovery |
| --- | --- | --- | --- |
| **Venice AI** | Base `USDC` (`x402`) / Venice key | Dedicated device-only Keychain / DPAPI / `oo7` item (`sh.regents.cloak.venice-wallet`) | **`.cloakvault`** encrypted backup or **Export Private Key…** |
| **Boundless + Tempo** | Tempo `USDC.e` (`MPP`) | Dedicated device-only store item (`sh.regents.cloak.wallet`; Tempo `T14` retires unused legacy root keys cleanly) | **`.cloakvault`** or **Export Private Key…** (**Close** / **Withdraw** open channels first!) |
| **Arc Bridge & Cross-Rail** | **Arc Mainnet (`chainID: 5042`) `USDC`**, **Base**, **Tempo**, **ETH** | Isolated device-only store + crash-safe **`ArcBridgeJournal`** (`0o600`) | **`.cloakvault`** backup (`Argon2id` + `AES-GCM` / `PBKDF2-SHA512` + `ChaChaPoly`, `0o600`) |
| **OpenGradient Verified (`$OPG`)** | Base `$OPG` (`Permit2 x402`) | Device-only Base wallet store isolated from Venice & Work | **`.cloakvault`** or **Export Private Key…** |
| **zkAPI Anon Inference** | **Ethereum Mainnet `ETH`** | Local `1 GiB` sparse **LUKS2** payment disk (`pay/disk.img`), sealed by device-only store inside the NIC-less VM | **No standalone seed export** — click **Withdraw** + **Transfer…** before wiping! |
| **Taskmarket Worker/Requester** | **Base** / **Tempo** `USDC` | Dedicated **`wallet.seal` Vault** (`dedicatedTaskmarketWallet: true`, non-destructive creation, biometric/owner approval gated) | Back up via `.cloakvault` / Vault Export; agents (`cloak_tm_*`) have **zero** access to keys |
| **Private Funds (PPv2 / RAILGUN / Stealth)** | **Base**, **Ethereum**, **Sepolia** (`ETH`, `ppUSDC`, `ppETH`, `0zk`) | Device-only keystore + `91 MB` notarized `anon_funds_ppv2` pack + Chainlink heartbeats (`1h` ETH, `24h` USDC) + `allocated_unfunded` crash-safe persistence | **`.cloakvault`** recovery + separated destructive **Forget wallet** confirmation |
| **Zcash (`ZEC`) Shielded Beta** | Zcash **Testnet Beta** (Mainnet gated) | **Strictly isolated 24-word ZIP-32 / SQLCipher** worker (`ZcashWalletLifecycle.tla`) | Export 24-word Zcash mnemonic cleanly offline inside **Private → Zcash** |
| **USB Hardware (`Ledger` / `Trezor`)** | EVM hardware derivation | Keys remain strictly inside physical hardware secure element (`ShieldedWalletHardwareHID.swift`, physical USB Gate 2 in progress) | Manufacturer 24-word hardware recovery seed |

## 2. Offline EVM Creation/Import, `.cloakvault` Backups & Cross-Rail Bridges

Open **Cloud AI → Wallets** or **Private → Backups**:
- **Offline EVM Wallet Creation & Import (`0.10.6`):** Generate a brand-new EVM keypair or import an existing hex key / mnemonic completely offline—even before opening a single network connection—so you can audit your address and save a backup before sending `$1`.
- **Portable Encrypted `.cloakvault` Backups:** Export your non-zkAPI EVM custody keys into a password-protected `.cloakvault` archive (`0o600` owner-only permissions, strong passphrase KDF — `Argon2id` / `600k PBKDF2-HMAC-SHA512` + authenticated encryption + secure memory zeroing). Store the `.cloakvault` file and passphrase offline in a trusted password manager—never paste keys into any chat or terminal prompt!
- **Cross-Rail Bridge (`Relay.link` + Circle `CCTP V2`):** Bridge smoothly across all **12 directed pairs** of **Arc Mainnet `USDC`** (`chainID: 5042`, native `USDC` gas), **Base `USDC`** (gasless EIP-3009 — `$0` Base ETH needed), **Tempo `USDC.e`**, and **Ethereum `ETH`** (for zkAPI over Tor) with zero arbitrary calldata signing and crash-safe recovery journals (`ArcBridgeJournal`).

## 3. Common Failure Modes Without a Backup

Because Regents never holds a copy of your keys or syncs them to cloud storage, **losing local key material without an exported backup permanently loses unbacked-up funds**:

1. **Erasing your Mac/PC, losing hardware, or manually wiping Application Support / Keychain:**
   - **Updating or replacing `Cloak.app`** (or Tauri app binaries) keeps Keychain/DPAPI/`oo7` keys and encrypted wallet stores intact.
   - **Deleting OS keychains or `Application Support/Regents Cloak` without a `.cloakvault` backup** permanently destroys access to local EVM wallets, Taskmarket `wallet.seal`, Zcash databases, and `pay/disk.img` (where zkAPI deposits have **no standalone seed export**—always **Withdraw + Transfer…** out before wiping!).
2. **Sending the wrong asset or wrong network:**
   - Check the exact asset and chain badge before funding: Venice (`Base USDC`), Boundless (`Tempo USDC.e`), Arc (`Arc Mainnet 5042 USDC`), zkAPI (`Ethereum Mainnet ETH`), Privacy Pools Base (`ETH` or wrapped via `ppUSDC` / `ppETH`).
3. **Leaving Boundless `MPP` channels open or pending bridges interrupted:**
   - Always click **Close** (cooperative instant refund) or **Withdraw** (unilateral 15-minute exit) on Boundless Tempo channels before retiring a machine.
4. **Confusing `wallet.seal` with external browser extensions:**
   - `Taskmarket` creates a **dedicated Taskmarket wallet** (`non-destructive creation`) that will never silently overwrite an existing Personal/Cloud wallet, and external agent tools cannot inspect raw keys.

## 4. The 30-Day Protocol Limit on Untouched zkAPI Deposits

Funding **Anon Inference (`zkAPI`)** is a **two-step** flow:
1. **Local ETH Wallet (`pay/disk.img`):** ETH stays solely under your local key until you deposit.
2. **Active zkAPI Protocol Deposit:** Moving ETH into an active zkAPI deposit locks that deposit for **up to 30 days**. Only one zkAPI deposit is active at a time (to add more ETH, **Withdraw** first, then deposit again), and each chat turn spends only actual token cost via one-time ZK-proven API keys.

- **Before Day 30:** Click **Withdraw** anytime to return unspent ETH back to your local ETH wallet (keep a tiny local ETH buffer outside the deposit to pay Ethereum Mainnet withdrawal gas!).
- **At Day 30 (`ExpiryGuard`):** Untouched deposits **expire at the Open Anonymity protocol layer**, allowing the operator to claim remaining untouched ETH.
- **Cloak's Safeguards & Honest Limit:** `ExpiryGuard` fires OS notifications at **Days 20, 25, 28, and 29 (24h warning)** with 1-click **Enable Alerts** / **Test Alert** controls inside **Status & Proofs** (and Linux `systemd --user` expiry timers!), plus optional **Auto-withdraw 3 days before expiry**. However, alerts and auto-withdraw **only execute while your computer is awake and Cloak is running**—if a laptop sits shut down in a drawer past Day 30, auto-withdraw cannot trigger!

> **Windows & Linux Note:** Cloak **0.10.6** stores isolated keys in **Windows DPAPI** (Windows) and **Freedesktop Secret Service (`oo7` / GNOME Keyring / KWallet)** + **`systemd --user` zkAPI expiry timers** on Linux, sharing identical `.cloakvault` format compatibility, Arc (`5042`) / CCTP bridging, and `wallet.seal` isolation across platforms.

## Use Cases

### Use Case 1: Recovering Safely After a Laptop Upgrade
Before migrating to a new Mac, Windows workstation, or Linux box: withdraw active `zkAPI` deposits and close open `Boundless` payment channels, export a fresh password-protected **`.cloakvault`** file, import `.cloakvault` on the new machine, and delete temporary backups safely once verified.

### Use Case 2: Rebalancing Funds Across Base, Arc (`5042`), Tempo & ETH Without Browser Extensions
Send `USDC` once to **Arc (`5042`)** or earn Base `USDC` in **Work**, then use **Bridge Across Rails…** inside Cloak to fund **Boundless (`Tempo USDC.e`)**, **Venice (`Base USDC`)**, and **zkAPI (`ETH`)** over deterministic Relay.link + CCTP V2 paths.

### Use Case 3: Safe Beginner Checklist Before Funding Live Crypto
Start with `$5–$10` (`$5` unlocks up to Tier 25 Claude models on zkAPI; `$5` covers starter Venice top-ups), verify your `.cloakvault` passphrase can actually decrypt cleanly in **Preview Restore**, and confirm notification alerts work in **Settings → Notifications**.

## Try combining with…

- [Private Funds Overview & Anti-Footgun Guardrails](/docs/cloak/private) — keep public Work, Private Pools, and Cloud AI addresses cleanly unlinked.
- [Privacy Pools v2 Explained](/docs/cloak/private/privacy-pools-v2) — break public address trails between Work earnings and Cloud wallets.
- [Anon Inference (`zkAPI`)](/docs/cloak/cloud/zkapi) — manage your 30-day deposit window, escrow tiers, and `ExpiryGuard` alerts.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Version & build refs:** `{{cloak_version}}`, tag `{{cloak_tag}}`, release docs `{{cloak_docs_release}}`.
- **Custody stores by OS:** macOS Data Protection Keychain (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`, `367G3Z7G3J.sh.regents.cloak`, no iCloud sync); Windows DPAPI; Linux Freedesktop Secret Service (`oo7`) + `systemd --user` expiry timer.
- **File formats & invariants:** `.cloakvault` encrypted archive (`0o600`), `wallet.seal` non-destructive Taskmarket sealing, Tempo `T14` unused root key retirement, `ArcBridgeJournal` (`5042` Arc Mainnet), `allocated_unfunded` persistence (`EphemeralAllocationAndAck.tla`), isolated Zcash ZIP-32 / SQLCipher (`ZcashWalletLifecycle.tla`).
- **Critical constraints:** Zero seed export for `pay/disk.img` (zkAPI must withdraw + transfer out); 30-day zkAPI expiry requires running/awake machine; USB HID Ledger/Trezor Gate 2 testing open; Zcash mainnet gated.

</details>
