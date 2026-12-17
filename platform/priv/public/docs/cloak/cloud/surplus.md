> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

**[Surplus](https://surplusintelligence.ai)** (`@AskSurplus`, `api.surplusintelligence.ai/v1`) routes inference dynamically across wholesale compute liquidity to optimize price-per-token—while offering a dedicated **Zero Data Retention (`:zdr` / `/zdr/v1/chat/completions`)** lane and **Base `USDC` HTTP `x402` (bounded Permit2 `upto`)** micro-payments alongside standard Surplus API keys.

> **How Surplus connects Cloak's five pillars:** Surplus pairs cost-efficient multi-provider cloud routing with Cloak's local **Private Data Mask**, **`Qwen 3.5 9B`** prompt rewriting, per-thread **Tor** vs Direct routing, and strict **Spend Guardrails**. You can fund Surplus directly in Base `USDC` via `x402` or unshield cleanly out of [Privacy Pools v2](/docs/cloak/private/privacy-pools-v2) inside **Private Funds**.

## Key Features & `:zdr` / Permit2 Design

1. **Dedicated `:zdr` Zero Data Retention Routing (`zdrParameter: true`):** Surplus explicitly differentiates standard routed traffic from **`/zdr/v1/chat/completions`**, letting Cloak users require Zero Data Retention upstream contracts directly from the Surplus rail.
2. **Real-Time Multi-Provider Market Discovery (`/v1/prices` & `/api/providers`):** Cloak queries live Surplus pricing and upstream provider availability alongside `/v1/models` so you see exact market rates before running high-volume jobs or **Connected Apps** agent loops.
3. **Bounded `x402` Permit2 `upto` Allowance OR API Key (`keyOrWallet`):** Pay per request on Base `USDC` using an isolated Surplus Base wallet (`EIP-3009` / bounded Permit2 `upto` allowance capped at what you explicitly authorize in **Cloud AI → Surplus**) without needing centralized billing—or paste a Surplus API key from [surplusintelligence.ai](https://surplusintelligence.ai).
4. **Clean Cost-to-Privacy Leverage in Work & Coding Loops:** When running high-token sweeps or **Taskmarket** bounties where local 16 GB models aren't big enough and full Opus pricing eats into margin, Surplus's wholesale pricing helps preserve profitability under Cloak's **Margin Guard**.

## Security & Privacy Profile (Honest Boundaries)

- **Strengths:** Dedicated `:zdr` routing contract (`zeroRetentionContract`), zero credit-card link when funded in Base `USDC` over `x402` with bounded Permit2 limits (which you can revoke right in **Cloud AI → Surplus** before wiping your machine), isolated per-rail Base wallet recoverable via `.cloakvault`, plus Tor + local `Qwen 3.5 9B` rewriting + **Private Data Mask** in Cloak.
- **Honest Limits:** Surplus operates as a **routed gateway** dispatching to downstream compute providers (`executionLocation: "routedGatewayAndHost"`, `plaintextAccess: "gatewayAndServingHost"`), and does not publish hardware TEE attestation quotes verified by Cloak (`verificationStatus: "none"`). Requests from the same Base wallet share on-chain linkage (`singleWallet`), and Direct mode (Tor off) exposes your network IP to Surplus. Keep **Private Data Mask** active so secrets and client identifiers are masked locally before any gateway hop. Note the external coding-agent boundary too: Cloak controls inference traffic through `127.0.0.1:8742` and `/v1/context/mcp`, while an external coding agent's own host shell commands, filesystem reads, and direct non-proxy network calls remain outside Cloak's inference proxy.

## Step-by-Step Setup in Cloak

1. Set **Security Profile** to **All modes**, accept the **Beta Wallet Terms**, and open **Cloud AI → Surplus**.
2. **If paying with Base `USDC` (`x402`):** Copy your isolated **Surplus Base address**, fund Base `USDC` (via transfer, **Cross-Rail Bridge**, or **Privacy Pools v2**), and confirm a bounded **Permit2 allowance**—never an unlimited approval. Export a `.cloakvault` backup immediately.
3. **If using a Surplus API Key:** Paste your key from [surplusintelligence.ai](https://surplusintelligence.ai) into the API key field (stored strictly in local OS Keychain/DPAPI/Secret Service).
4. Choose whether to enable **`Tor`** (`testedSupported`) under **Connection · Tor / Direct**, and pick Surplus `:zdr` in **Chat** or **Connected Apps (Cloak Incognito)**.

> **Windows & Linux Note:** Full Surplus (`x402` Permit2 `upto`, API key auth, `:zdr` routing, Tor/Direct toggle, and `.cloakvault` key recovery) runs identically on macOS, Windows, and Linux. Always remember to revoke any active Permit2 allowance cleanly inside **Cloud AI → Surplus** before retiring a wallet.

## Use Cases

### Use Case 1: Cost-Optimized Batch Coding With Zero Data Retention
Route high-volume OpenCode or Aider refactoring sessions through **`Surplus :zdr`** via Cloak Incognito, keeping **Private Data Mask** enabled to strip proprietary symbols while taking advantage of wholesale open-weight token pricing.

### Use Case 2: Preserving Profit Margins on Paid Taskmarket Bounties
When a [Taskmarket](/docs/cloak/work/taskmarket) bounty pays $12 USDC and requires a larger cloud model than fits in your laptop's RAM, select **Surplus** under **Taskmarket → Work** so wholesale rates keep you comfortably under **Margin Guard** while isolated Disclosure Firewall protections stay active.

### Use Case 3: Strict Bounded Wallet Spending Without Credit Cards
Top up $15 Base `USDC` from Privacy Pools, authorize a strictly bounded Permit2 allowance in **Cloud AI → Surplus**, and cap daily Cloak Incognito spend at $3/day—meaning neither an upstream key leak nor a runaway coding loop can drain outside funds.

## Try combining with…

- [Taskmarket: Request & Complete Work](/docs/cloak/work/taskmarket) — pair wholesale Surplus token rates with Margin Guard when local models need cloud help.
- [Connected Apps & Cloak Incognito](/docs/cloak/apps) — set **Surplus** as a cost-efficient primary route or Smart Failover backup behind **NEAR TEE** or **Boundless**.
- [Wallet Security & Recovery](/docs/cloak/wallets) — back up your Surplus Base wallet and review Permit2 revocation rules.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Catalog ID & Cloak Incognito route:** `id: "surplus"`, `displayName: "Surplus"`, `doorRoute: "surplus"`, `protocol: "surplusX402"`, `baseUrl: "https://api.surplusintelligence.ai/v1"`.
- **Supported endpoints:** `/v1/models`, `/v1/prices`, `/v1/chat/completions`, `/zdr/v1/chat/completions`, `/api/providers`.
- **Capabilities:** `streaming: false`, `tools: true`, `structuredOutputs: true`, `zdrParameter: true`, `cancellationSemantics: "nonCancellableOnceAccepted"`, `torSupport: "testedSupported"`, `requiredProfile: "privateCloud"`.
- **Custody:** Isolated OS Keychain/DPAPI/Secret Service Base wallet (`surplus.base` + bounded Permit2 `upto`) or Surplus API key.
- **Privacy matrix:** `executionLocation: "routedGatewayAndHost"`, `accountLinkage: "singleWallet"`, `retentionPolicy: "zeroRetentionContract"`, `plaintextAccess: "gatewayAndServingHost"`, `verificationStatus: "none"`, `paymentVisibility: "onchainWallet"`.
- **4-state status (`0.11.6`):** Active across macOS, Windows, and Linux under **All modes** (with `:zdr` routing enabled by default, bounded Permit2 `upto` allowances, and zero-PII health probe).

</details>
