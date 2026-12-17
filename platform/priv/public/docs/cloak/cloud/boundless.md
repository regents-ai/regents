> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

**[Boundless](https://boundless.network)** (`api.boundless.computer/v1`) gives Cloak users access to frontier inference models—including **Anthropic Claude (`claude-sonnet`, `claude-opus`)** and top reasoning models—settled over **[Tempo](https://tempo.xyz)** `USDC.e` streaming payment channels using the open **HTTP 402 Machine Payments Protocol (`MPP`)**. No credit card, SaaS subscription, or persistent email login is required.

> **How Boundless connects Cloak's five pillars:** Boundless is one of Cloak's flagship frontier coding rails inside [Connected Apps (Cloak Incognito)](/docs/cloak/apps) and [Chat](/docs/cloak/chat). Prompts pass pre-send through [Private Data Mask](/docs/cloak/firewall), rephrase style locally via `Qwen 3.5 9B`, route over per-conversation **Tor** circuits (`vsock:8020` in the Sealed Linux MicroVM, or Direct HTTPS when Tor is turned off), and settle smoothly from an isolated **Tempo `USDC.e`** wallet that you can fund in 1 tap from Base `USDC` or Arc `USDC` via the [Cross-Rail Bridge](/docs/cloak/cloud).

## Top Stories & `0.11.0-1188` Mac Beta Hardening

1. **Pay per token for frontier Claude coding sessions inside local spend caps:** Your **Boundless** wallet (`Tempo USDC.e`, `chainID: 4217`) stays isolated from your Base and Arc wallets, and **Connected Apps** settles each agent turn to the exact voucher delta inside your local **Spend Guardrails** (`$5/day`, `$50/month`, `$0.50/request` defaults).
2. **Explicit local rewriter guard and reliable `Close` / `Withdraw` tracking:** When sending over Direct HTTPS without Tor, Cloak requires the local prompt rewriter to be ready (or **Never reword** explicitly enabled) and notifies you if a rewrite is skipped instead of silently sending unmodified text. After triggering a unilateral 15-minute **Withdraw**, Cloak polls settlement status on a bounded `5s–15s` schedule so your returned `USDC.e` updates cleanly without hammering RPCs.
3. **Gas-protected 1-tap funding and instant offline lockout:** Fund Tempo `USDC.e` from Base `USDC` or Arc `USDC` via **Cloud AI → Overview → Inspect, Bridge & Backup → Bridge…** (Relay preserves a `$0.01` native Tempo gas reserve so future channel closes never strand). Switching to **Local only** or **Strict Offline Session** pauses Tempo wallet reads, deposits, and Boundless requests immediately, and key exports zeroize temporary buffers after use.

## Key Strengths & Tempo `MPP` Channel Architecture

1. **Frontier Catalog Including Native Anthropic Claude Models:** Unlike open-weight-only relays, Boundless serves live frontier models (`/v1/models`) so `Claude Code`, `Hermes`, and `OpenCode` routed through Cloak Incognito can invoke real Claude Sonnet/Opus IDs directly—while protected on your side by Private Data Mask, Spend Guardrails, and Tor.
2. **Instant Pay-Per-Use Over Tempo `USDC.e` (`MPP`):** Rather than pre-paying $20+/month or maintaining an Anthropic organization account, Cloak opens a scoped Tempo `USDC.e` session payment channel (`HTTP 402 MPP`) backed by a dedicated, isolated wallet (`sh.regents.cloak.wallet`, kept separate from your Venice Base wallet and Arc bridge wallet).
3. **Unilateral Escape Hatch (`Close` vs. `Withdraw`):**
   - **Cooperative `Close`:** Settles spent balance cleanly with Boundless and refunds unspent channel `USDC.e` instantly to your Tempo wallet.
   - **Unilateral `Withdraw` Escape Hatch:** If the remote server is ever unreachable, Tempo's channel contract enforces a **15-minute grace window** after which your unilateral withdrawal settles your unspent `USDC.e` on-chain without server cooperation.
4. **Crash-Safe Channel Persistence (`CircleGatewayAndTempoPersistence.tla`):** Corrupt `tempo-deposit.json` state blocks new channel opens rather than silently opening duplicate channels or double-spending (`NoConcurrentDepositWriteAfterCancel`).

## Security & Privacy Profile (Honest Boundaries)

- **Strengths:** Zero consumer email/OAuth login, no credit-card billing trail, isolated per-rail Tempo key (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly` on macOS, DPAPI on Windows, Secret Service on Linux), Tor routing + `Qwen 3.5 9B` style rephrasing enabled by default, and Boundless contractually states **Zero Data Retention (`zeroRetentionContract`)**.
- **Honest Limits:** Because payments flow from your single Tempo session wallet (`singleWallet`) over HTTP 402 `MPP`, Boundless and on-chain observers can correlate transactions funded by the same wallet address, and **Cloak does not independently attest remote GPU hardware** (`verificationStatus: "none"`, `plaintextAccess: "servingHostOnly"`). Always scrub secrets with Private Data Mask and rotate or refund Tempo balances between unrelated personas.

## Step-by-Step Setup in Cloak

1. Set **Security Profile** to **All modes** (`privateCloud`), accept the **Beta Wallet Terms**, and open **Cloud AI → Boundless** (or press `⌘3` in Chat and select Boundless).
2. Copy your isolated **Tempo address**—or open **Cross-Rail Bridge** in **Cloud AI → Overview** to bridge **Base `USDC`** or **Arc `USDC`** into **Tempo `USDC.e`** in 1 tap (bridge fees paid cleanly in `USDC.e`, zero extra gas token juggling).
3. Back up your Tempo private key immediately via **`.cloakvault` backup** or **Export Private Key…** in [Wallet Security](/docs/cloak/wallets).
4. Start Tor (`cloak start`) if using Tor routing (recommended; toggleable cleanly under **Connection · Tor / Direct**).
5. In **Connected Apps**, pick **`Boundless (Tempo)`** as default or override specifically for **`Claude Code`** / **`OpenCode`**.

> **Closing Active Channels Before Resetting:** Never wipe a machine or delete app storage while an `MPP` payment channel is still open. Always click **Close** (or trigger the 15-minute **Withdraw**) inside **Cloud AI → Boundless** so all unspent `USDC.e` returns safely to your exportable Tempo wallet.

> **Windows & Linux Note:** Tempo `USDC.e` `MPP` channels, crash-safe persistence, 1-tap `Relay.link + CCTP V2` bridging, Tor/Direct routing, and Cloak Incognito Claude model support run identically on macOS, Windows, and Linux.

## Use Cases

### Use Case 1: Running Claude Code Without a Consumer Anthropic Account
Keep Claude Code pointed at `http://127.0.0.1:8742` mapped to **Boundless**. Pay strictly per token out of a $10 Tempo `USDC.e` wallet funded cleanly from Base `USDC`, with pre-send `.env` / PEM blocking and Spend Guardrails capping daily usage.

### Use Case 2: Comparing Boundless Models Mid-Project Against Local AI
Write initial architecture locally at `$0` using `Inkling 2 Mini` or `Qwen4-35B-A3B`, then switch a fresh Cloud thread—or `Claude Code` on a tough bug—to Boundless for one flagship refactor pass without opening a separate account or subscription.

### Use Case 3: Sovereign Exit Guarantee on Micro-Funded Work Sessions
Fund only $5–$15 into your Tempo channel for a sprint; when done, click **Close** for instant refund—knowing Tempo's unilateral 15-minute `Withdraw` protects your remainder even if an endpoint ever went offline.

## Try combining with…

- [Claude Code, Hermes & Yukon Quickstart](/docs/cloak/claude-code) — connect `Claude Code` to Cloak Incognito's `Boundless · Tempo` rail in 5 minutes.
- [Cloud AI Overview, Credits & Bridges](/docs/cloak/cloud) — bridge Base `USDC` or Arc `USDC` straight to Tempo `USDC.e` in one transaction.
- [Wallet Security & Recovery](/docs/cloak/wallets) — back up your Tempo wallet via `.cloakvault` and remember to close channels before wiping devices.
- [Anon Inference (`zkAPI`)](/docs/cloak/cloud/zkapi) — compare Boundless's streaming `MPP` channel vs `zkAPI`'s per-turn zero-knowledge key when you need unlinked turns across ETH deposits.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Catalog ID & Cloak Incognito route:** `id: "tempo"`, `displayName: "Boundless"`, `doorRoute: "tempo"`, `protocol: "tempoMpp"`, `baseUrl: "https://api.boundless.computer/v1"`.
- **Capabilities:** `streaming: false`, `tools: true`, `structuredOutputs: true`, `cancellationSemantics: "nonCancellableOnceAccepted"`, `torSupport: "testedSupported"`, `requiredProfile: "privateCloud"`.
- **Custody & channel guarantees (`CircleGatewayAndTempoPersistence.tla`):** Isolated OS keychain/DPAPI/Secret Service wallet (`sh.regents.cloak.wallet`). Corrupt `tempo-deposit.json` blocks channel creation (`CorruptDepositNeverOpensSecondChannel`), cancellation locks prevent concurrent channel writes (`NoConcurrentDepositWriteAfterCancel`). Supports cooperative instant **Close** and unilateral **Withdraw** (15-min grace period).
- **Privacy matrix:** `executionLocation: "directCloudHost"`, `accountLinkage: "singleWallet"`, `retentionPolicy: "zeroRetentionContract"`, `plaintextAccess: "servingHostOnly"`, `verificationStatus: "none"`, `paymentVisibility: "onchainWallet"`.
- **4-state status:** Active in `0.10.6` and hardened in `0.11.0-1188` Mac Beta across macOS, Windows, and Linux (`WalletView.swift` enforces `effectiveSecurityProfile` across offline sessions, zeroizes exported keys in `ExportPrivateKeyButton`, bounds post-withdraw refreshes to `[5s, 15s]`, and `Chat+Submit.swift` surfaces explicit notices whenever local rewording is skipped).

</details>
