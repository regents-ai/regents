> **Cloak 0.11.x guide** · [Mac {{cloak_docs_release}}](/docs/cloak#mac-beta)

**Mac beta.** Check the deposit expiry, fees and automatic withdrawal setting. Review the destination before you confirm a withdrawal.

**Anon Inference (`zkAPI`)** lets you pay for frontier cloud AI (including Anthropic Claude Sonnet and Opus tiers) from a single Ethereum Mainnet `ETH` deposit—**without giving the inference provider an email, account, reusable wallet address, or static API key**. Inspired by Vitalik Buterin's ['paranoid mode'](https://x.com/VitalikButerin/status/2111046730959433793) private AI stack and built on [Open Anonymity's zkAPI](https://zkapi.openanonymity.ai) ([github.com/ethereum/zkapi](https://github.com/ethereum/zkapi)), every single turn proves deposit ownership in zero knowledge inside a NIC-less Sealed Linux MicroVM and leases a brand-new one-time API key over an isolated Tor circuit.

> **Platform Scope (macOS-Only Today):** **Anon Inference (`zkAPI` / `Anon only`) is currently supported on macOS (Apple Silicon) only (`zkapi_supported_on_platform == true` on macOS; `false` on Windows and Linux).** It is excluded from Cloak's 3-OS common desktop release promise until a verified Windows/Linux Sealed VM ships. Windows and Linux users should use [Local AI](/docs/cloak/local/models) or cross-OS cloud routes ([NEAR AI](/docs/cloak/cloud/near-ai), [Phala](/docs/cloak/cloud/phala), [Venice](/docs/cloak/cloud/venice), [Surplus](/docs/cloak/cloud/surplus), or [OpenGradient](/docs/cloak/cloud/opengradient)).

> **How `zkAPI` fits into Cloak's unified system:** On macOS, it is the only cloud provider permitted under the strict **`Anon only`** [Security Profile](/docs/cloak/settings/security), which locks **Tor**, **Live Cover Traffic**, and the **`Qwen 3.5 9B` Local Prompt Rewriter** **ON** across both [Chat](/docs/cloak/chat) (`⌘4`) and [Connected Apps (Cloak Incognito)](/docs/cloak/apps). Combine it with [Private Data Mask](/docs/cloak/firewall) pre-send secret blocking, fund `ETH` cleanly from [Cross-Rail Bridge](/docs/cloak/cloud), or shield-withdraw ETH via [Private Funds](/docs/cloak/private) before depositing.

## Why It Exists & What It Protects Against

Even when an API claims "no logs," traditional cloud billing ties every prompt to a persistent `Authorization: Bearer` key or crypto wallet address. If that key leaks—or if billing metadata is ever subpoenaed or joined—hundreds of unrelated prompts collapse into one user profile.

`zkAPI` breaks **credential linkage across turns**:

1. **Guest-Only LUKS2 Payment Disk (`disk.img`):** Your Ethereum Mainnet wallet key and zkAPI note secret reside inside a `1 GiB` sparse LUKS2-encrypted image (`~/Library/Application Support/Regents Cloak/pay/disk.img`), mounted **strictly inside the Sealed Linux MicroVM** under a dedicated `cloak-pay` user—isolated even from Cloak's guest agent sandbox.
2. **One Reusable Deposit, Fresh One-Time Key Per Turn:** Deposit Ethereum Mainnet `ETH` into the zkAPI contract once. On each turn (`~35–78 s` total settle cycle between sequential turns), `zkapi-walletd` proves ownership in zero knowledge (`zkapi-v2-note-bound-v1`) over Tor and mints an ephemeral single-use API key, then settles actual token spend back to your note automatically.
3. **Coarse Escrow Tiers (You Only Pay Actual Token Cost):** Open Anonymity places a temporary per-turn escrow hold by tier (`$1.00` Tier 1, `$2.00` Tier 3, `$3.00` Tier 5, `$4.50` Tier 25, `$6.00` Tier 100); unused hold returns to your deposit right after the turn finishes. A **`$5+` ETH deposit** unlocks flagship Tier 25 Anthropic Claude models, while **`$10+`** avoids running short during multi-turn chats. Keep a small ETH gas buffer outside the deposit to pay mainnet withdrawal gas.

> **Honest Threat-Model Boundary:** Zero-knowledge spend credentials hide *which* deposit funded *which* API key, and per-conversation Tor + `Qwen 3.5 9B` rewriting mask your network IP and writing style. However, **this is not unbreakable magic anonymity**: identifying facts you type in prompts, multi-turn conversation history inside one thread, and exact request timing (mitigated—not eliminated—by Live Cover Traffic) can still correlate requests. Furthermore, the **zkAPI serving host still sees plaintext** (after Private Data Mask & local rephrasing).

## Step-by-Step Setup & Critical 30-Day Rule

### 1. Start Helpers & Fund Your zkAPI Wallet
1. Ensure **Connections** is set to **`Anon only`** or **`All modes`**, accept the **Beta Wallet Terms**, and open **Cloud AI → Anon Inference (`zkAPI`)** (identified across Chat pickers and Cloud surfaces by its circle-framed Ethereum mark, or press `⌘4` in Chat).
2. Click **Start Tor** (or run `cloak start`). Notice `zkAPI` requires Tor (`0.4.9.16`), the Sealed Linux MicroVM (`vsock`), and the **`Qwen 3.5 9B`** local prompt rewriter (`5.69 GB`) on 16 GB+ machines.
3. Fund your local zkAPI Ethereum Mainnet wallet via **ETH Mainnet transfer**, **Card / Apple Pay**, or **Cross-Rail Bridge** (e.g., Base `USDC` → `zkAPI ETH`).
4. Review the 30-second quote (including Mainnet gas fees), then click **Confirm Deposit**. Only **one deposit** can be active at a time (to add more ETH later, withdraw first and make a new deposit).

### 2. Understand the 30-Day Protocol Deposit Window (`ExpiryGuard`)
> **Protocol Expiry Warning:** Untouched zkAPI deposits expire at the **Open Anonymity smart-contract protocol layer after 30 days**, at which point the operator can claim remaining funds.

Cloak builds overlapping safeguards so you never lose deposits by surprise:
- Live expiry countdown and escalating warning badges in **Cloud AI → Anon Inference** and **Settings → Status & Proofs → Expiry Alerts**.
- Scheduled macOS notifications at **Days 20, 25, 28, and 29 (24-hour urgent notice)**—with **Enable Alerts / Test Alert** controls inside **Settings → Status & Proofs → Expiry Alerts**.
- Optional **Auto-withdraw 3 days before expiry** toggle (keep enough ETH outside the deposit for withdrawal gas).
- **Mac must be awake:** Expiry notifications and auto-withdraw can only fire if your Mac is powered on, awake, and running Cloak before day 30.

> **Windows & Linux Note:** **`zkAPI` (`Anon Cloud`) is macOS-only today** (`zkapi_supported_on_platform == false` on Windows and Linux in `cloak @ 7233aef9`). Windows and Linux builds block `zkAPI` calls and exclude `zkAPI` from the common 3-OS release promise until Sealed VM execution ships across those OSes. On macOS, always withdraw active `zkAPI` deposits and **Transfer…** ETH out before wiping a disk, because `zkAPI` intentionally avoids portable seed exports (`disk.img` custody model).

## Use Cases

### Use Case 1: Asking Sensitive High-Consequence Strategy or Health Questions
Switch to **`Anon only`** and chat over **`zkAPI`** (`⌘4`). Every prompt passes pre-send **Private Data Mask**, rewrites writing style locally with `Qwen 3.5 9B`, travels inside an isolated per-conversation Tor circuit alongside cover fetches, and pays with an ephemeral one-time ZK credential.

### Use Case 2: Periodically Consulting Flagship Claude Models Without a Persistent Account
Fund a `$10` ETH deposit for a week of deep architecture reviews or coding agent turns via **`zkAPI Anon`** in **Cloak Incognito**, get native Anthropic `/v1/messages` Claude models without maintaining an Anthropic OAuth token or API key, and withdraw your unused ETH back to cold storage when finished.

### Use Case 3: Maximum Unattended Safety With Expiry Guardrails
Leave `$10–$20` in your deposit with **Auto-withdraw 3 days before expiry** turned on and test local OS alerts inside **Settings → Status & Proofs → Expiry Alerts**, ensuring unused ETH flows back safely into your local wallet at Day 27 while you keep the machine awake.

## Try combining with…

- [Security Profiles, Tor & Sandboxing](/docs/cloak/settings/security) — see why **`Anon only`** locks Tor, Cover Traffic, and `Qwen 3.5 9B` rewriting ON across the entire app.
- [Private Data Mask, Disclosure Firewall & Spend Guardrails](/docs/cloak/firewall) — strip API keys, paths, and project codenames *before* rewriting and ZK checkout.
- [Claude Code, Hermes & Yukon Quickstart](/docs/cloak/claude-code) — connect coding agents to Cloak Incognito's `zkAPI Anon` route.
- [Wallet Security & Recovery](/docs/cloak/wallets) — understand LUKS2 `disk.img` custody vs `.cloakvault` backups and gas requirements.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Catalog ID & Cloak Incognito route:** `id: "zkapi"`, `doorRoute: "zkapi"`, `protocol: "zkapiUnlinkable"`, `baseUrl: "https://zkapi.regents.sh/v1"` (`github.com/ethereum/zkapi`).
- **Required posture:** `requiredProfile: "anonCloud"` (also permitted in `"privateCloud"` / **All modes**). `torSupport: "required"`. Automatically enables Live Cover Traffic and `Qwen 3.5 9B` Local Prompt Rewriter (`llama.cpp` GBNF).
- **Escrow tiers:** `$1.00` (Tier 1), `$2.00` (Tier 3), `$3.00` (Tier 5), `$4.50` (Tier 25 — unlocks Anthropic Claude Sonnet/Opus), `$6.00` (Tier 100); settles to actual token cost per sequential turn (`~35–78s` turnaround).
- **Custody & expiry:** LUKS2 1 GiB sparse disk image (`~/Library/Application Support/Regents Cloak/pay/disk.img` on macOS) unlocked inside microVM for `cloak-pay` only. Single active deposit cap; 30-day protocol `claimExpired` window; `ExpiryGuard` warns Days 20/25/28/29 with opt-in Day 27 auto-withdraw.
- **Privacy matrix:** `executionLocation: "directCloudHost"`, `accountLinkage: "unlinkableZkTicket"`, `retentionPolicy: "zeroRetentionContract"`, `plaintextAccess: "servingHostOnly"`, `verificationStatus: "none"`, `paymentVisibility: "unlinkableEthDeposit"`. Does **not** hide text/history/timing correlation.
- **4-state status:** Active on **macOS (Apple Silicon) only** (`supportedPlatforms: macos = true, windows = false, linux = false`; `zkapi_supported_on_platform == false` on Windows/Linux; `16 GB+` RAM recommended for rewriter + microVM). Excluded from the 3-OS common desktop release promise until Win/Linux Sealed VMs ship.

</details>
