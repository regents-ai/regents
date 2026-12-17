> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

**Zcash (`ZEC`)** (**Private → Zcash (ZEC)**) gives Regents Cloak an isolated, **shielded-only Zcash** wallet across macOS, Windows 11, and Linux. It runs a standalone, SHA-256-pinned Rust worker (`cloak-zcash-wallet`) inside an OS-confined process backed by an encrypted **SQLCipher** database, an independent **24-word ZIP-32** seed, and **Tor-first** `lightwalletd` / `Zaino` routing.

> **Testnet Beta & Mainnet Lock (`0.11.6`):**
> - **Mainnet is compile-time locked:** Zcash runs strictly in **Testnet Beta** (`utest1…` shielded-only Orchard Unified Addresses). Mainnet is locked off (`CLOAK_ZCASH_MAINNET_AUDITED`) until a Phase 4 independent cryptographic security audit completes.
> - **Shielded-only addresses:** Cloak issues Orchard shielded-only Unified Addresses (`utest1…`) and **never** exposes a transparent `t`-address.
> - **Separate backup domain:** Existing 12-word EVM phrases and `.cloakvault` v1 backups do **not** cover Zcash. Back up your 24-word Zcash seed plus **birthday height** (and on macOS, optional owner-only `0600` encrypted `.cloakzcash` exports).
> - **Memos stay off AI:** Encrypted memos (up to 512 UTF-8 bytes) remain inert on your device and are never exposed to Chat or MCP tools.

## Quickstart (Testnet Beta)

1. Open **Private → Zcash (ZEC)** and accept the local Beta Terms if prompted.
2. **Install / verify the runtime:** On macOS, install the SHA-256-pinned `anon_funds_zcash` on-demand pack (over Tor); Cloak blocks creation and restore until both archive and binary hashes verify as `.ready` (rejecting missing or `.stalePin` binaries). Windows and Linux verify the pinned `cloak-zcash-wallet` sidecar at launch (`verify_zcash_sidecar_pin`).
3. **Create or restore a 24-word wallet:** Generates a fresh 256-bit **24-word BIP-39 / ZIP-32** seed (`use_qsk = true`), records your **birthday height**, and verifies 3 words before sealing into your device keystore.
4. **Receive Testnet ZEC:** Copy your `utest1…` shielded Unified Address (or use **Get Testnet ZEC** on an empty wallet via a confirmed browser link) and click **Sync** over Tor.
5. **Send privately with 2-step review:** Paste a `utest1…` address or ZIP-321 URI (`zcash:…`), enter an exact ZEC amount (up to 8 decimal places), add an optional encrypted memo (`<= 512` UTF-8 bytes), inspect recipient, fee, exact zatoshi total, expiry height, and transport in **Review Send**, and confirm with **Touch ID**, **Windows Hello**, or **Polkit**.

## Custody, Isolation & Security Profile Matrix

| Platform | Sealed Seed & DB Key Storage | Process Confinement | Blocking Rule |
| --- | --- | --- | --- |
| **macOS** | Keychain (`WhenUnlockedThisDeviceOnly`, no iCloud sync) | `/usr/bin/sandbox-exec` `(deny network*)` via loopback CONNECT tunnel | Never falls back to plaintext files; 30s concealed clipboard auto-clear |
| **Windows 11** | Windows DPAPI (`CryptProtectData`) | `ProcessJobObject` + `CREATE_NO_WINDOW` + `env_clear()` | Constant-time SHA-256 sidecar pin; 30s clipboard auto-clear |
| **Linux** | Freedesktop Secret Service (or explicit `>= 12`-char passphrase) | `PR_SET_PDEATHSIG` + `env_clear()` | Refuses silent plaintext local key file fallback (`LocalKeyFileForbidden`) |

- **Single-endpoint TLS allowlist:** Outbound tunnel `CONNECT` is restricted strictly to the single active `(host, port)` (`testnet.zec.rocks:443` default, `lightwalletd.testnet.electriccoin.co:9067` fallback, or an explicit user TLS endpoint on port `443`, `9067`, or `>= 1024`).
- **Security Profiles:** **Local only** hard-blocks Zcash network access (saved balances remain readable offline); **Anon only** locks Tor ON with remote DNS and `IsolateSOCKSAuth`; **All modes** defaults Tor ON and blocks traffic if Tor cannot start (requiring an explicit opt-in for `Direct · no Tor` troubleshooting).
- **Exact arithmetic & anti-double-spend:** Uses exact unsigned 64-bit integer zatoshis (`1 ZEC = 100,000,000 zatoshis`), session-bound reviews (`sessionGeneration` + `routeEpoch` + `network` + totals), pre-broadcast **`SignAndPersist` → `Broadcast`** SQLCipher journaling, and **`outcomeUnknown`** reconciliation if a broadcast times out or drops.

## Try combining with…

- [Private Funds & Guardrails](/docs/cloak/private) — compare Zcash Testnet Beta alongside Privacy Pools v2, RAILGUN, and next-gen preview rails.
- [Privacy Pools v2 Explained](/docs/cloak/private/privacy-pools-v2) — live-capable shielded Base/Ethereum pools for funding Cloud AI wallets.
- [Wallet Security & Recovery](/docs/cloak/wallets) — review Cloak's three separate wallet backup domains (`.cloakvault`, Private Funds EVM, and `.cloakzcash`).

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Worker & protocol:** Standalone SHA-256-pinned `cloak-zcash-wallet` speaking line-delimited JSON-RPC (`schemaVersion: 1`) over `stdin`/`stdout`; macOS delivers Runtime Pack `anon_funds_zcash` (verified via `SandboxedZcashTransport.verifyBinaryPin`), Windows/Linux verify via `verify_zcash_sidecar_pin`.
- **Custody & recovery:** Independent 24-word BIP-39 / ZIP-32 seed (`use_qsk = true`) + encrypted SQLCipher DB; macOS exports owner-only (`0600`) `.cloakzcash` (`regents-cloak-zcash-recovery` v1, PBKDF2 + ChaCha20-Poly1305, `>= 12`-char passphrase, bundling `birthdayHeight` and `use_qsk`). Never shares `.cloakvault` v1 EVM backups.
- **State & formal model:** `ZcashWalletLifecycle.tla`; single-worker DB ownership; automatic lock and review invalidation (`sessionGeneration` bump) on profile/network/endpoint/Tor change, sleep, or idle; exact `u64` zatoshis; `SignAndPersist` before `Broadcast` with `outcomeUnknown` reconciliation guard.
- **Endpoints & Tor:** Default `testnet.zec.rocks:443`, fallback `lightwalletd.testnet.electriccoin.co:9067`; single-endpoint loopback CONNECT allowlist (`403` for other hosts/ports).
- **Status (`0.11.6`):** Testnet Beta (`utest1…` Orchard shielded-only) across macOS, Windows, and Linux; mainnet compile-time locked (`CLOAK_ZCASH_MAINNET_AUDITED`) pending Phase 4 independent audit.

</details>
