> **Cloak 0.11.x guide** · [Mac {{cloak_docs_release}}](/docs/cloak#mac-beta)

## Mac beta

**In beta 10**, open **Money → Coinbase for Agents** and choose a profile. Pending requests appear above past decisions. The agent inbox shows the same profile’s requests. If two agents ask at once, you can review both. Switch profiles to find an earlier approval or its receipt.

**In beta 9**, open **Money** and choose **Coinbase**. Check the selected profile before following the next step. You can check balances and spending limits when you open Cloak from Finder. If you use Monerium, hover over a gallery action for help.

**In beta 6**, open **Money** to reach Monerium or review **Connection Settings**. In a small window, use **Show Money sidebar** to see the available services.

Open **Cloud → Wallets**. Existing connections keep their addresses until you change them. Select an app and confirm the account it should use. Sharing a public address can link activity across apps. Changing connections leaves your funds and any on-chain permissions in place.

### Back up each wallet

- **Shared Ethereum accounts** · Keep one encrypted `.cloakseed` per seed. Update the backup when you add addresses. After restoring, check the addresses and reconnect each app.
- **Existing provider keys** · Keep the original `.cloakvault` for keys included in that export.
- **Tacit** · Save a separate `.cloakstar` for your Starfish wallet. See [Tacit recovery](/docs/cloak/private/aztec-tacit).

Store passwords separately from backup files. Importing chats does not restore a wallet. Review [wallet recovery options](https://github.com/regents-ai/cloak/blob/0.12.0-beta.6-2705/docs/shared-wallet.md) before changing devices.

## On 0.11.x

Cloak stores wallet keys on your device. Regents cannot restore them for you. Before you move computers or clear app data, check every wallet you use.

> **Security notice** — Cloak has not completed an independent security audit. The current Mac release is {{cloak_version}} ({{cloak_tag}}). Confirm the backup options in your installed build.

## What to back up

On Mac, open **Settings → General → Wallet Backup Boundaries**. Check each active entry. If you use a hardware wallet, follow its own recovery instructions too.

| Wallet | What to keep offline |
| --- | --- |
| Operating EVM wallets | Export a password-protected `.cloakvault` file. Check the included accounts in the restore preview. Keep the password separately. |
| Private Funds · EVM | Save the separate 12-word recovery phrase. The `.cloakvault` archive excludes it. |
| Private Funds · Zcash | Save the separate 24 words and the birthday height, the block where the wallet starts scanning. The encrypted Mac export uses `.cloakzcash`. |
| Pending transactions | Keep the original transaction ID or attempt record and a way to check the result. Restoring keys alone cannot tell you if a payment went through. |
| zkAPI | This payment disk has no standalone seed export. Review the withdrawal and transfer instructions below before retiring the device. |

Never paste a recovery phrase, private key or backup password into a chat, issue or support ticket. Keep the original device available until you have verified each recovery method and checked for unsettled transactions.

## Which wallet am I using?

| Service | Network or asset | Key storage | Recovery |
| --- | --- | --- | --- |
| **Venice AI** | Base `USDC` (`x402`) / Venice key | Dedicated device-only Keychain / DPAPI / `oo7` item (`sh.regents.cloak.venice-wallet`) | **`.cloakvault`** encrypted backup or **Export Private Key…** |
| **Boundless + Tempo** | Tempo `USDC.e` (`MPP`) | Dedicated device-only store item (`sh.regents.cloak.wallet`; Tempo `T14` retires unused legacy root keys cleanly) | **`.cloakvault`** or **Export Private Key…** (**Close** / **Withdraw** open channels first!) |
| **Arc Bridge & Cross-Rail** | **Arc Mainnet (`chainID: 5042`) `USDC`**, **Base**, **Tempo**, **ETH** | Isolated device-only store + crash-safe **`ArcBridgeJournal`** (`0o600`) | **`.cloakvault`** backup (`Argon2id` + `AES-GCM` / `PBKDF2-SHA512` + `ChaChaPoly`, `0o600`) |
| **OpenGradient Verified (`$OPG`)** | Base `$OPG` (`Permit2 x402`) | Device-only Base wallet store isolated from Venice & Work | **`.cloakvault`** or **Export Private Key…** |
| **zkAPI Anon Inference** | **Ethereum Mainnet `ETH`** | Local `1 GiB` sparse **LUKS2** payment disk (`pay/disk.img`), sealed by device-only store inside the NIC-less VM | **No standalone seed export** — click **Withdraw** + **Transfer…** before wiping! |
| **Taskmarket Worker/Requester** | **Base** / **Tempo** `USDC` | Dedicated **`wallet.seal` Vault** (`dedicatedTaskmarketWallet: true`, non-destructive creation, biometric/owner approval gated) | Back up via `.cloakvault` / Vault Export; agents (`cloak_tm_*`) have **zero** access to keys |
| **Private Funds (PPv2 / RAILGUN testnet)** | Base, Ethereum or Sepolia depending on the protocol | Separate shielded wallet | Keep the 12-word phrase offline. [Check supported operations](/docs/cloak/private). |
| **Zcash (`ZEC`) Shielded Beta** | Zcash testnet | Separate wallet | Save the 24 words and birthday height for this wallet. |
| **USB Hardware (`Ledger` / `Trezor`)** | EVM hardware derivation & USB HID clear-signing | **Honest custody & testing boundary:** RAILGUN uses **hardware-derived software custody** (`hardware_derived_software` — your USB device signs a deterministic challenge to derive `0zk` keys sealed in OS keystore; spending proofs are **not** signed on the hardware screen). Native Clear-Signing USB HID framing (`0x04`/`0x0C` Ledger, `452`/`464` Trezor; Bluetooth/NFC/Nano S blocked) is protocol-tested via mock HID vectors and **has not yet been independently verified on real physical hardware devices**. | Manufacturer 24-word hardware recovery seed |

## Before you sign

Review the wallet, network, recipient, amount, fees and spending permission. For example, if a quote changes from $5 to $15, your earlier decision only covered $5. Review the new request before signing. After signing, keep the transaction ID. If the result is uncertain, check the original transaction on the correct network before trying again.

### See what a transaction really does before signing (`Wallets → Clear-Signing & Allowances`)
*Status (`0.11.0-1188` Mac Beta): **Live scan · preview revoke** — Tor-routed ERC-20 allowance scanning and clear-signed revoke plans are live; live on-chain revoke broadcast ships in Phase 2.*

Instead of approving raw hex bytes or running a local browser proxy with `mkcert` root certificates or `/etc/hosts` edits, Cloak decodes ERC-20 transfers, approvals, EIP-2612 permits, WETH wraps, Uniswap and CoW swaps, Morpho and Aave deposits, Safe batches, and ENS updates natively in Rust and SwiftUI:
- **Plain-English risk pauses:** Unlimited approvals (`uint256.max`), approvals above `10×` your balance, proxy upgrades, ownership transfers, failed pre-sign simulations, and unknown selectors pause for explicit acknowledgment.
- **Cryptographic review lock:** Every preview hashes all transaction fields (`to`, `value`, `data`, `chainId`, `nonce`, gas limit, and fee caps) together with the plain-English summary you read. If a single byte changes after review, Cloak refuses to sign.
- **Safe Vault & Zodiac Roles guardrails (Preview):** Native Gnosis Safe v1.4.1 (`SafeL2` + `MultiSendCallOnly`) validation blocks arbitrary `delegatecall`, forbids `uint256.max` in atomic `approve + deposit` batches, escalates above daily Zodiac Roles caps to full Safe owner quorum, and requires a 7-day social recovery cancel window. Live on-chain Safe execution ships in Phase 2.
- **USB-only hardware checks:** Wireless transports (Bluetooth/NFC) and retired Nano S devices are rejected automatically. Because USB HID transaction framing (`0x04`/`0x0C` Ledger, `452`/`464` Trezor) is verified against protocol unit tests and mock HID vectors—and **not yet independently verified on real physical Ledger or Trezor hardware**—Cloak shows that disclosure right inside the signing sheet.

### Set a spending limit for connected apps (`Cloud AI → Overview`)
*Status (`0.11.0-1188` Mac Beta): **Live** locally for guardrails and Touch ID; on-chain rails active in **All modes** with small working balances.*

- **Default Spend Guardrails:** `$5.00 / day` daily cap, `$50.00` monthly cap, `$0.50` max per request, plus configurable **Allowed networks** (`Ethereum`, `Base`, `Tempo`, `Arc`) and recipient allowlists in **Connected Apps**.
- **Pre-Touch-ID checks & zeroized exports:** Funding top-ups, Permit2 approvals and one-click `0 OPG` revocations, bridges, private-key exports, and OpenGradient verified test prompts all require Touch ID (`OwnerAuth`). Cloak checks balances and Gateway overdrafts *before* showing Touch ID and wipes temporary key buffers immediately after export.
- **Instant offline lockout:** Switching to **Local only** or starting a **Strict Offline Session** pauses wallet balance reads, top-ups, Permit2 approvals, and bridge controls immediately across **Cloud AI → Overview**, **Funds**, **Arc**, **Cross-Rail Bridge**, and **OpenGradient**.

### Move USDC across Arc, Base, Tempo & Ethereum — and inspect preview private quotes
- **Public rebalancing (`Bridge…` & `Arc`, Live):** Relay moves funds across all 12 directed pairs between **Arc `USDC`** (`chainID: 5042`), **Base `USDC`** (gasless outbound via `EIP-3009`), **Tempo `USDC.e`**, and **Ethereum `ETH`**, itemizing relayer and gas fees, preserving a `$0.01` native gas reserve on Arc and Tempo, and offering inline quote **Refresh**. **Circle Gateway** and **CCTP V2** handle Arc's native 18-decimal `USDC` alongside 6-decimal ERC-20 `USDC` without double-counting and persist burn → IRIS v2 attestation → Base mint progress in a `0o600` bridge journal. Relay and Arc are public ledgers/bridges—use **Fund Privately…** inside [Private Funds](/docs/cloak/private) to break on-chain links.
- **Private swap & cross-chain quotes (`CoW` & `Across`, Preview Only — mainnet execution disabled):** Inside **Private Funds**, Cloak pulls live CoW Protocol same-chain and Across Protocol v3 cross-chain quotes over isolated Tor circuits, checks Chainlink reference price impact, shows the **25 bps** RAILGUN unshield fee openly, and clamps expiry to upstream `validTo` / `fillDeadline` with inline **Refresh quote**—keeping live mainnet execution locked off.

## Create or import an operating wallet

Open **Cloud AI → Wallets** or **Private → Backups**:
- **Offline EVM Wallet Creation & Import (`0.10.6`):** Generate a brand-new EVM keypair or import an existing hex key / mnemonic completely offline—even before opening a single network connection—so you can audit your address and save a backup before sending `$1`.
- **Operating wallets.** Export the supported accounts to a password-protected `.cloakvault` archive. Use **Preview Restore** to check the password and compare the accounts with those on your current device.
- **Cross-Rail Bridge (`Relay.link` + Circle `CCTP V2`):** Bridge smoothly across all **12 directed pairs** of **Arc Mainnet `USDC`** (`chainID: 5042`, native `USDC` gas), **Base `USDC`** (gasless EIP-3009 — `$0` Base ETH needed), **Tempo `USDC.e`**, and **Ethereum `ETH`** (for zkAPI over Tor) with zero arbitrary calldata signing and crash-safe recovery journals (`ArcBridgeJournal`).

## Before retiring a device

Because Regents never holds a copy of your keys or syncs them to cloud storage, **losing local key material without an exported backup permanently loses unbacked-up funds**:

1. **Erasing your Mac/PC, losing hardware, or manually wiping Application Support / Keychain:**
   - **Updating or replacing `Cloak.app`** (or Tauri app binaries) keeps Keychain/DPAPI/`oo7` keys and encrypted wallet stores intact.
   - **Deleting app data or system keychains** can destroy keys, payment disks and local wallet records. Check each backup above and resolve pending transactions first.
2. **Sending the wrong asset or wrong network:**
   - Check the exact asset and chain badge before funding: Venice (`Base USDC`), Boundless (`Tempo USDC.e`), Arc (`Arc Mainnet 5042 USDC`), zkAPI (`Ethereum Mainnet ETH`), Privacy Pools Base (`ETH` or wrapped via `ppUSDC` / `ppETH`).
3. **Leaving Boundless `MPP` channels open or pending bridges interrupted:**
   - Always click **Close** (cooperative instant refund) or **Withdraw** (unilateral 15-minute exit) on Boundless Tempo channels before retiring a machine.
4. **Confusing `wallet.seal` with external browser extensions:**
   - `Taskmarket` creates a **dedicated Taskmarket wallet** (`non-destructive creation`) that will never silently overwrite an existing Personal/Cloud wallet, and external agent tools cannot inspect raw keys.

## The 30-day limit on untouched zkAPI deposits

Funding **Anon Inference (`zkAPI`)** is a **two-step** flow:
1. **Local ETH Wallet (`pay/disk.img`):** ETH stays solely under your local key until you deposit.
2. **Active zkAPI Protocol Deposit:** Moving ETH into an active zkAPI deposit locks that deposit for **up to 30 days**. Only one zkAPI deposit is active at a time (to add more ETH, **Withdraw** first, then deposit again), and each chat turn spends only actual token cost via one-time ZK-proven API keys.

- **Before Day 30:** Click **Withdraw** anytime to return unspent ETH back to your local ETH wallet (keep a tiny local ETH buffer outside the deposit to pay Ethereum Mainnet withdrawal gas!).
- **At Day 30 (`ExpiryGuard`):** Untouched deposits **expire at the Open Anonymity protocol layer**, allowing the operator to claim remaining untouched ETH.
- **Cloak's Safeguards & Honest Limit (macOS-Only Today):** `zkAPI` (`Anon Cloud`) is currently supported on **macOS (Apple Silicon) only** (`zkapi_supported_on_platform == false` on Windows and Linux). On macOS, `ExpiryGuard` fires OS notifications at **Days 20, 25, 28, and 29 (24h warning)** with 1-click **Enable Alerts** / **Test Alert** controls inside **Status & Proofs**, plus optional **Auto-withdraw 3 days before expiry**. However, alerts and auto-withdraw **only execute while your Mac is awake and Cloak is running**—if a laptop sits shut down in a drawer past Day 30, auto-withdraw cannot trigger!

> **Windows & Linux Note:** Cloak **0.11.0-beta.1** stores isolated keys in **Windows DPAPI** (Windows) and **Freedesktop Secret Service (`oo7` / GNOME Keyring / KWallet)** on Linux, sharing identical `.cloakvault` format compatibility, Arc (`5042`) / CCTP bridging, and `wallet.seal` isolation across platforms. **`zkAPI` (`Anon Cloud`) is macOS-only today** and excluded from Windows and Linux until Sealed VM execution ships on those platforms.

## A restore checklist

- Compare the wallet addresses in the restore preview with the accounts you expect.
- Confirm you have the recovery material for each shielded wallet separately.
- Check payment channels, pending transfers and the zkAPI balance on the original device.
- On the new device, check the restored addresses and let balances finish syncing. If anything is missing, keep the original device intact.

## Try combining with…

- [Private Funds Overview & Anti-Footgun Guardrails](/docs/cloak/private) — keep public Work, Private Pools, and Cloud AI addresses cleanly unlinked.
- [Privacy Pools v2 Explained](/docs/cloak/private/privacy-pools-v2) — break public address trails between Work earnings and Cloud wallets.
- [Anon Inference (`zkAPI`)](/docs/cloak/cloud/zkapi) — manage your 30-day deposit window, escrow tiers, and `ExpiryGuard` alerts.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Version & build refs:** `{{cloak_version}}`, tag `{{cloak_tag}}`, desktop preview `{{cloak_docs_release}}`.
- **Custody stores by OS:** macOS Data Protection Keychain (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`, `367G3Z7G3J.sh.regents.cloak`, no iCloud sync); Windows DPAPI; Linux Freedesktop Secret Service (`oo7`) + `systemd --user` expiry timer.
- **File formats & invariants:** `.cloakvault` encrypted archive (`0o600`), `wallet.seal` non-destructive Taskmarket sealing, Tempo `T14` unused root key retirement, `ArcBridgeJournal` (`5042` Arc Mainnet), `allocated_unfunded` persistence (`EphemeralAllocationAndAck.tla`), isolated Zcash ZIP-32 / SQLCipher (`ZcashWalletLifecycle.tla`).
- **Critical constraints:** Zero seed export for `pay/disk.img` (zkAPI must withdraw + transfer out); 30-day zkAPI expiry requires running/awake machine; RAILGUN uses `hardware_derived_software` USB custody (spending proofs generated locally, not on hardware screen); native Clear-Signing is `Live scan · preview revoke` on `0.11.0-1188` with zero `mkcert`/`/etc/hosts`/webview and USB HID framing verified on mock vectors only (not yet on real physical Ledger/Trezor hardware); CoW/Across swaps remain preview-only (`isMainnetPreviewOnly`); Zcash mainnet gated.
- **SpendPolicy defaults:** `defaultDailyLimitMicroUSD = 5_000_000` (`$5.00`), `defaultMonthlyLimitMicroUSD = 50_000_000` (`$50.00`), `defaultPerCallLimitMicroUSD = 500_000` (`$0.50`), `allowedNetworks = [.ethereum, .base, .tempo, .arc]`.

</details>
