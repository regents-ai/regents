> **Cloak 0.11.x guide** · [Mac {{cloak_docs_release}}](/docs/cloak#mac-beta)

**Mac beta.** Choose **Base** or **Tempo** before browsing models. Both use the same Boundless address, with separate balances on each network. **Copy** copies the full address. **Export** reveals the private key after verification. If a payment is pending after a restart, check its receipt before sending another request. The Tempo spending limit applies across Chat, Nanocode and connected apps.

- In **Cloud → Wallets**, changing the Boundless address ends the spending session for Base and Tempo. Review any queued request again before paying.
- **Cloud Activity** shows the upfront amount until the final cost is known. If Base asks for a transaction hash, supply the hash for the existing payment. Check the outcome before retrying.
- Use the **ZDR** filter to find eligible models across Base, Tempo and API key connections.

**[Boundless](https://boundless.network)** gives you frontier cloud models—including **Anthropic Claude** and top reasoning models—inside Cloak across three rails: **Tempo `USDC.e` (MPP)**, **Base `USDC` (x402)**, and a **Boundless API Key**. Pay per prompt without a card or subscription, or save **20% on prepaid Boundless LLM plans** with promo code **`CLOAK`** ([claim 20% off](https://inference.boundless.network/plans?promo=CLOAK))—all behind Cloak's automatic secret blocking, local PII masking, and optional Tor routing.

**Zero data retention (ZDR)** depends on the model. Boundless discards prompts and replies, but some upstream providers can retain them. Check [Boundless’s model exceptions](https://inference.boundless.network/docs/zdr-privacy) or look for `"data_retention": "zdr"` in `/v1/models`. This applies to Base, Tempo and API keys. Billing records are separate.

*Base x402, Boundless API Key, custom 1-hour session caps, Cloak Agent (Nanocode) sessions, and the macOS menu bar toggle ship in **Cloak `0.11.9` Stable & Beta** on macOS and unify across **macOS, Windows, and Linux in `0.12.0`**.*

## Three ways to run Boundless

| Rail & OS | Settlement | What's Live in Cloak |
| --- | --- | --- |
| **Tempo MPP** · macOS, Windows, Linux | Tempo Mainnet (`4217`) · `USDC.e` via HTTP 402 MPP (fee-sponsored tx) | Accountless pay-per-prompt from a self-custodial Cloak wallet; live `/v1/models` discovery, tool calling, and structured outputs; Tor routing (optional opt-in `Cloak` attribution, off in Anonymous/Paranoid modes); inline balance refresh; per-app Tempo budgets (`$1` / `$5` / `$10` / `$25` or any custom USD amount); instant cooperative **Close** and 15-minute unilateral **Withdraw**. |
| **Base x402** · macOS (`0.11.9`); 3-OS (`0.12.0`) | Base Mainnet (`8453`) · `USDC` via EIP-3009 | Live `/x402/v1/models` + SSE streaming; 4-RPC Base failover; automatic post-reply refund settlement and startup receipt reconciliation; Touch ID / owner confirmation per quote, 1-hour Chat reuse, and **1-hour capped app & agent sessions** (`$0.25` / `$1` / `$5` / `$10` / `$25` or any custom USD cap within your Spend Guard limits); pre-send review; Base key export. |
| **Boundless API Key** · macOS (`0.11.9`); 3-OS (`0.12.0`) | Prepaid Boundless credits (Bearer key) | Save your key in **Cloud → Boundless** for live `/v1/models`, streaming, tool calling, and structured outputs across Chat, Cloak Agent, and Connected Apps; opt-in Tor routing; clear **Account** attribution in Chat Guarantees. [Get 20% off Boundless LLM plans (`CLOAK`)](https://inference.boundless.network/plans?promo=CLOAK). |

## Connect coding agents & toggle from the menu bar

- **One local gateway for your coding tools (`127.0.0.1:8742`):** Route **Claude Code CLI, Claude Desktop, ChatGPT / Codex, Cursor, Windsurf, Hermes, Pi, Oh My Pi (`omp`), T3 Desktop, Antigravity**, and other local tools to Boundless Tempo, Base x402, or API Key behind Cloak's automatic secret blocking and reversible local PII masking.
- **macOS menu bar Cloud Routing toggle:** Turn cloud routing on or off for **Boundless** (or any other Cloak cloud provider) directly from the macOS menu bar—switch between **Tor** and **Cloud Direct**, adjust per-app allowances, and reset depleted Tempo budgets without digging into Settings.
- **Custom 1-hour caps & zero unattended popups:** Grant one-time per-app Tempo budgets or **1-hour capped Base x402 sessions** using quick presets or **any custom dollar amount** bounded by your active Spend Guard daily and monthly limits. Sessions auto-revoke immediately on pause, rule edit, policy change, or relaunch.

## Built-in Cloak Agent (Nanocode) on Boundless

Run Cloak's confined folder-tool agent directly on **Boundless Tempo, Base x402, or API Key**—inspect what leaves your device, review staged file edits before disk writes, and stop mid-run from Chat.

- **Opt-in 1-hour run sessions:** Approve Turn 1 once with a 1-hour Tempo budget (Standard limits, presets, or custom USD), a 1-hour Base x402 cap (presets or custom USD), or an API-key run allowance so multi-file tool loops run without double-prompting every step.
- **Live policy checks on every turn:** Subsequent tool turns automatically recheck your security posture, Tor setting, Spend Guard limits, Privacy Shield rules, and 1-hour deadline, and revoke immediately when the task completes, stops, or settings change.

## Workflows & funding inside Cloak

- **Local AI + Boundless side-by-side in Chat:** Start with a free on-device model answer, preview an exact Boundless Base x402 quote for that same prompt, review what will be sent, and compare both answers side by side.
- **Boundless + Visa bounty drafting & net margin (macOS):** Browse Visa-screened Tempo bounties (payouts in `OUSD` on Tempo), compare live Boundless Base x402 cost estimates against each bounty's listed USD reward before spending, draft in a dedicated local Chat thread, and see real net margin in **Visa Activity** as settled Boundless receipts and x402 refunds reconcile against your payout. *(Visa purchases remain off.)*
- **1–5s Cross-Rail Bridge (Relay.link):** Move funds directly between **Base `USDC`** (gasless EIP-3009 permits from Base), **Boundless Tempo `USDC.e`**, **Arc `USDC`**, and **Ethereum `ETH`** from **Cloud AI → Overview → Bridge…** with zero arbitrary calldata.
- **Shielded Private Top-Up:** Fund a fresh one-time Boundless Tempo `USDC.e` address straight from Cloak's **Private Funds** shielded balance over an isolated Tor circuit without linking a public wallet.
- **Shared Tempo + Base x402 ecosystem:** The same wallets and rails connect across **Taskmarket** bounties (Base `USDC` x402 and Tempo `OUSD` MPP), **Visa TAP** cryptographic signing on Tempo, and **Regents Techtree** skill deliveries.

## Privacy, cost & onboarding

- **On-device protection before send:** Cloak blocks leaked secrets automatically and masks personal details locally before prompts leave your machine, displays per-turn and cumulative spend in Chat, and shows an honest **Direct HTTPS vs. Tor** indicator on every turn.
- **Interactive Boundless Spotlight Tour:** Open the read-only **Boundless Spotlight Tour** inside Cloak to walk through both the Base x402 and Tempo MPP flows without spending funds.
- **Posture-aware promo link in-app:** In **Cloud → Boundless**, the **20% Discount on Boundless LLM Plans** row checks your active posture first—if **Local Only** or **Tor Only** is on, Cloak shows the promo URL (`https://inference.boundless.network/plans?promo=CLOAK`) with a quick way to copy it or switch your Cloud/Tor setting before opening a browser.
- **Honest privacy boundaries:** Tempo and Base x402 payments come from self-custodial rail wallets (which can correlate turns funded by the same address unless rotated or topped up privately), Boundless API-key traffic carries Account attribution, and Cloak does not independently attest remote GPU hardware (`zeroRetentionContract`, `servingHostOnly`). Switching to **Local Only** or **Offline Session** pauses Boundless requests and wallet activity immediately.

## Quick setup

1. Set **Security Profile** to **All modes** and open **Cloud AI → Boundless** (or press `⌘3` in Chat and select Boundless).
2. Choose **Tempo MPP**, **Base x402**, or **Boundless API Key** (for prepaid plans, [claim 20% off with code `CLOAK`](https://inference.boundless.network/plans?promo=CLOAK) and paste your key).
3. For pay-per-prompt rails, fund **Tempo `USDC.e`** or **Base `USDC`** via **Cross-Rail Bridge**, **Shielded Private Top-Up**, or direct deposit to your isolated rail address.
4. Start prompting in **Chat** or **Cloak Agent**, or wire your local coding tools in **Connected Apps** and flip **Cloud Routing** on or off from the macOS menu bar.

> Review [Wallet Security & Recovery](/docs/cloak/wallets) and back up your keys via `.cloakvault` before funding. Remember to **Close** open Tempo channels (or use the 15-minute unilateral **Withdraw** escape hatch) before wiping a device.

## Try combining with…

- [Connected Apps & Cloak Incognito](/docs/cloak/apps) — wire Claude Code, Claude Desktop, Codex, Cursor, Pi, OMP, T3 Desktop, Antigravity, and more with per-app budgets.
- [Claude Code, Hermes & Yukon Quickstart](/docs/cloak/claude-code) — connect your terminal coding agents to Boundless in minutes.
- [Private Data Mask, Disclosure Firewall & Spend Guardrails](/docs/cloak/firewall) — set daily, monthly, and per-call spend limits that govern every Boundless session.
- [Cloud AI Overview, Credits & Bridges](/docs/cloak/cloud) — compare Boundless alongside NEAR AI, Venice, Surplus, and Anon Inference, or bridge USDC across rails.
- [Taskmarket](/docs/cloak/work/taskmarket) — use the same Tempo `OUSD` MPP and Base `USDC` x402 wallets for agent bounties.
- [Anon Inference (`zkAPI`)](/docs/cloak/cloud/zkapi) — compare Boundless's wallet-backed rails against unlinkable per-turn zero-knowledge tickets.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Catalog IDs & endpoints:**
  - `id: "tempo"` (`doorRoute: "tempo"`, `protocol: "tempoMpp"`, `baseUrl: "https://api.boundless.computer/v1"`, Tempo Mainnet `4217` `USDC.e`, `tools: true`, `structuredOutputs: true`, `torSupport: "testedSupported"`, macOS/Windows/Linux).
  - `id: "boundlessX402"` (`baseUrl: "https://api.inference.boundless.network/x402/v1"`, Base Mainnet `8453` `USDC` via EIP-3009 `payment-signature`, SSE streaming, 4-RPC Base failover, OP Stack safe/finalized checks, 15s post-`[DONE]` refund settlement + startup `SpendLedger` reconciliation, macOS in `0.11.9`, cross-OS in `0.12.0`).
  - `id: "boundlessKey"` (`baseUrl: "https://api.inference.boundless.network/v1"`, Bearer key, live `/v1/models`, streaming, tools, structured outputs, opt-in Tor, `accountLinkage: "accountApiKey"`, macOS in `0.11.9`, cross-OS in `0.12.0`).
- **Promo URL:** `https://inference.boundless.network/plans?promo=CLOAK` (`20% Discount on Boundless LLM Plans`, promo code `CLOAK`).
- **Custom 1-hour session caps & ceilings (`0.11.9` / `0.12.0`):** Base x402 1-hour sessions accept quick presets (`$0.25`, `$1`, `$5`, `$10`, `$25`) or checked decimal custom USD input bounded by active `SpendPolicy` daily/monthly limits; per-request limits follow `SpendPolicy.perCallLimitMicroUSD` and per-app rules under a `$1,000` protocol sanity guard (`PROTOCOL_MAX_MICRO_USD`), with settlement and SSE refund parsing validated against the request envelope cap. Tempo per-app budgets accept presets (`$1`, `$5`, `$10`, `$25`) or custom USD input.
- **Nanocode (`cloak-agent`) & Connected Apps:** `cloak-agent` supports Boundless Tempo, Base x402, and API Key with opt-in 1-hour sessions (`BoundlessScope` / `BoundlessAgentDecision`) that revalidate posture, Tor, `SpendPolicy`, and `PrivacyShieldPolicy` on every turn and auto-revoke on completion, pause, rule edit, or relaunch. Provider-extensible `CloudAgentRoutingController` exposes quick-connect for Claude Code CLI, Claude Desktop, Pi, Oh My Pi (`omp`), T3 Desktop, ChatGPT / Codex, and Antigravity plus a macOS menu bar toggle across all cloud routes.
- **Custody & channel guarantees (`CircleGatewayAndTempoPersistence.tla`):** Isolated OS Keychain / DPAPI / Secret Service wallets. Corrupt `tempo-deposit.json` blocks channel opens (`CorruptDepositNeverOpensSecondChannel`), cancellation locks prevent concurrent channel writes (`NoConcurrentDepositWriteAfterCancel`), cooperative instant **Close**, and 15-minute unilateral **Withdraw**.
- **Privacy matrix:** `executionLocation: "directCloudHost"`, `accountLinkage: "singleWallet"` (Tempo / Base x402) or `"accountApiKey"` (API Key), `retentionPolicy: "zeroRetentionContract"`, `plaintextAccess: "servingHostOnly"`, `verificationStatus: "none"`.

</details>
