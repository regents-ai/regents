> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

**[Venice](https://venice.ai)** (`api.venice.ai/api/v1`) is built around permissionless, uncensored open-weight inference with flexible privacy-first billing: pay via **Base `USDC` HTTP `x402` (`EIP-3009`)**, a **Venice API key** / **$DIEM** balance, or a **self-custodial card / Stripe Link / Apple Pay** top-up straight into your Base wallet—all without locking yourself into centralized model filters or surveillance subscriptions.

> **Honest Baseline vs. Venice's Official Client:** Venice's own official web app and API already document strong built-in privacy features—including browser-local conversation storage, `Private`/`TEE` open-weight tiers, and E2EE capabilities. Cloak does **not** claim Venice lacks those features. Instead, Cloak's concrete incremental value is unifying Venice with your developer stack: **14-agent Cloak Incognito (`127.0.0.1:8742`)** proxy wiring (keeping raw Venice API keys out of dotfiles), on-device **Secret Tripwire + reversible Private Data Mask** pre-send screening, strict local **`SpendLedger`** USD caps, bundled **Tor exit rotation** (handling Cloudflare edge challenges without leaking your home IP), and direct **Privacy Pools v2 → Venice Base `USDC`** funding via isolated ephemeral wallets.

> **How Venice connects Cloak's five pillars:** Inside Cloak, **Venice** powers private open-weight turns in [Chat](/docs/cloak/chat), streaming tool calls inside [Connected Apps (Cloak Incognito)](/docs/cloak/apps), and **Privacy Pools v2 → Venice AI** funding inside [Private Funds](/docs/cloak/private/privacy-pools-v2) (`ppUSDC → USDC` unwrapped cleanly into an isolated Venice Base wallet over Tor). Every prompt passes **Private Data Mask** and (when Tor is on) **`Qwen 3.5 9B`** local style rephrasing before leaving your machine.

## Top Stories & `0.11.6` Venice 10x Hardening

1. **Pre-Touch-ID balance, minimum, and policy checks on Base `USDC` `x402`:** Before prompting for Touch ID on a Base `USDC` `x402` top-up, Cloak verifies your live Base `USDC` balance, confirms the amount meets Venice's live minimum top-up, and checks your local **Spend Guardrails** (Base enabled + case-insensitive recipient match)—telling you immediately if a top-up would fail instead of asking you to sign.
2. **Gasless Base outbound, safe interruption recovery, and clear DIEM separation:** Signed `EIP-3009` authorizations let you top up Venice or bridge out of Base `USDC` with `$0` Base `ETH` for gas. If a top-up is interrupted mid-flight or Cloak restarts while settlement is uncertain, **`VeniceTopUpGuard`** pauses new top-ups until balance state is confirmed so you are never double-charged. Cloak displays daily `DIEM` credits, USD account balances, and read-only Base staking watch balances separately from your Base `USDC` `x402` wallet.
3. **Honest E2EE & offline boundaries:** Cloak forces `enable_web_search: "off"` on Venice routes, keeps Cloak's own **Venice E2EE** path explicitly marked non-runnable until wired cleanly on our client (independent of Venice's official web E2EE), keeps **Venice TEE** attestation labeled provider-declared only (not locally verified by Cloak), and pauses all Venice balance checks, `x402` top-ups, and requests immediately in **Local only** or **Strict Offline Session**.

## Key Features & Privacy Safeguards Inside Cloak

1. **Strict `Private` & `TEE` Tier Lock (No Silent Downgrades):** Cloak defaults Venice to its provider-designated **`Private`** and **`TEE`** open-weight model catalog and blocks silent mid-conversation downgrades to third-party routes. (If you ever explicitly want Venice's third-party `Anonymous` catalog, you must opt into **Settings → Advanced → Venice Anonymous**.)
2. **Wallet-Native HTTP `x402` + `EIP-4361` Auth (`$0` Base ETH Gas Needed on `x402`):** Cloak maintains a dedicated Base `USDC` wallet (`sh.regents.cloak.venice-wallet`) separate from your Tempo, Surplus, and Private Funds wallets, authenticates cleanly via Sign-In With Ethereum (`EIP-4361`), and authorizes `$5+` credit top-ups via gasless **HTTP `x402` (`EIP-3009` `TransferWithAuthorization`)**—or accepts an existing Venice API key / DIEM account key.
3. **Choice of Tor (`vsock:8020`) or Fast Direct HTTPS:** Keep **Tor** enabled under **Cloud AI → Venice → Connection** to hide your home/office IP behind per-conversation circuits inside the NIC-less Linux microVM, or toggle **Direct HTTPS** when Tor is off for snappy streaming speed without VM boot overhead.
4. **First-Class Destination for Work Earnings & Privacy Pools v2:** Unshield clean Base `ppUSDC` out of **Privacy Pools v2** directly into a fresh Venice wallet over Tor—or bridge **Taskmarket** / **Darkbloom** Base `USDC` through Private Funds first—so earning and cloud consumption never share an on-chain address.

## Security & Privacy Profile (Honest Boundaries)

- **Strengths:** Venice documents local conversation storage, **Zero Data Retention (`zeroRetentionContract`)**, and `Private`/`TEE`/E2EE infrastructure (`venice.ai/privacy`). Routing Venice through Cloak adds 14-tool Cloak Incognito wiring, on-device Secret Tripwire + reversible Private Data Mask, local `SpendLedger` caps, Tor exit rotation, streaming (`streamAbortBestEffort`), credit-card-free Base `USDC` funding from Privacy Pools, and device-only OS key storage (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly` / DPAPI / Secret Service) recoverable via **`.cloakvault`**.
- **Honest Distinction (Mandatory Transparency):** Venice's zero-retention policy and `Private`/`TEE` tier designations are **provider-reported** by Venice (`verificationStatus: "none"` in Cloak's Privacy Matrix)—unlike NEAR AI or Orbio Incognito, **Cloak does not independently cryptographically verify an attestation quote from Venice hardware**. Furthermore, requests paid from the same Base wallet or Venice API key can be linked to one another (`accountLinkage: "singleWallet"`), and when Tor is switched off (`Direct`), Venice sees your network IP.

## Step-by-Step Setup in Cloak

1. Set **Security Profile** to **All modes**, accept the **Beta Wallet Terms**, and open **Cloud AI → Venice**.
2. **Option A — Wallet / `x402` (`$5+` Base `USDC`):** Copy your dedicated **Base `USDC` address** (or fund with **Apple Pay / Stripe Link**, **Cross-Rail Bridge**, or **Private Funds → Fund AI**). Once `>= $5` `USDC` lands on Base, click **Top Up Venice Credit via `x402`**—Cloak signs `EIP-3009` off-chain without needing Base `ETH` for gas. Back up your Base key immediately using **`.cloakvault`**.
3. **Option B — Venice API Key / `$DIEM`:** Paste your existing Venice API key directly into the key field (stored locally in OS keychain only).
4. Toggle **Tor** vs **Direct** inside **Connection**, select a **`Private`** or **`TEE`** model in **Chat** or **Connected Apps (Cloak Incognito)**, and start chatting.

> **Windows & Linux Note:** Venice Base `USDC` `x402` top-ups, SIWE login, API-key mode, `.cloakvault` backup/recovery, Tor/Direct toggle, streaming Cloak Incognito routes, and Privacy Pools `ppUSDC` AI-funding bridges work identically across macOS, Windows, and Linux.

## Use Cases

### Use Case 1: Streaming Coding Agents With Zero Subscriptions & Fast Direct Open Weights
Point `OpenCode`, `Goose`, or `Claude Code` (Cloak Incognito auto-maps Claude aliases cleanly onto Venice's active Private/TEE model) to **`Venice · Base`**, toggle Tor off for fast direct streaming, keep **Private Data Mask** ON to catch `.env` keys and mask client names, and top up $10 of Base `USDC` via `x402`.

### Use Case 2: Privacy-Preserving Research Funded From Private Pools
Earn Base `USDC` via [Taskmarket](/docs/cloak/work/taskmarket), shield through [Privacy Pools v2](/docs/cloak/private/privacy-pools-v2), wait across healthy pool cohorts, and unshield `ppUSDC → USDC` into a fresh Venice wallet over Tor—eliminating any direct wallet link between your worker address and your AI prompts.

### Use Case 3: Offline-Funded Open-Weight Drafting Without Censorship Guardrails Blocking Security Research
Run defensive vulnerability triage, fiction writing, or red-team brainstorming against Venice's open-weight `Private` / `TEE` models without central consumer content-filter lockouts—still bounded locally by Cloak's **Spend Guardrails** and **Firewall**.

## Try combining with…

- [Privacy Pools v2 Explained](/docs/cloak/private/privacy-pools-v2) — fund Venice cleanly via `ppUSDC → USDC` unshielding over per-tx rotating Tor circuits.
- [Cloud AI Overview, Credits & Bridges](/docs/cloak/cloud) — bridge Arc `USDC`, Tempo `USDC.e`, or ETH into Base `USDC` for Venice.
- [Connected Apps & Cloak Incognito](/docs/cloak/apps) — pin a coding tool to `Venice · Base` with daily USD Spend Guardrails.
- [Wallet Security & Recovery](/docs/cloak/wallets) — back up your Venice Base private key with `.cloakvault` immediately after creation.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Catalog ID & Cloak Incognito route:** `id: "venice"`, `displayName: "Venice"`, `doorRoute: "venice"`, `protocol: "veniceX402"`, `baseUrl: "https://api.venice.ai/api/v1"`.
- **Supported endpoints:** `/api/v1/models`, `/api/v1/chat/completions`, `/api/v1/api_keys/rate_limits`, `/api/v1/x402/`.
- **Capabilities:** `streaming: true`, `tools: true`, `structuredOutputs: true`, `cancellationSemantics: "streamAbortBestEffort"`, `torSupport: "testedSupported"`, `requiredProfile: "privateCloud"`.
- **Auth & custody:** Separate Base wallet (`sh.regents.cloak.venice-wallet`), `EIP-4361` SIWE auth, `EIP-3009` `x402` `$5+` minimum top-up, or Venice API key / `$DIEM`. Default hides third-party `Anonymous` tier unless `settings.veniceAllTiers == true` (**Settings → Advanced → Venice Anonymous**).
- **Privacy matrix:** `executionLocation: "directCloudHost"`, `accountLinkage: "singleWallet"`, `retentionPolicy: "zeroRetentionContract"`, `plaintextAccess: "servingHostOnly"`, `verificationStatus: "none"`, `paymentVisibility: "onchainWallet"`.
- **4-state status (`0.11.6`):** Venice 10x active across macOS, Windows, and Linux (`VeniceMode.swift` checks live balance, minimum, and `SpendPolicy` before `OwnerAuth`; `VeniceTopUpGuard` blocks duplicate top-ups across restarts until confirmed; `0.11.6` fixes the `topUp` wedge, pre-charge `SpendLedger` accounting, deallocation cleanup, and offline holdings handling; `SecRandomCopyBytes` nonces; `Venice E2EE` explicitly non-runnable).

</details>
