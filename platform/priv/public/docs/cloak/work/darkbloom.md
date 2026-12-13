> **Updated for Cloak {{cloak_docs_release}} Beta (Mac Stable: 0.10.10)**

> **macOS only:** **Darkbloom Inference Serving** (`Darkbloom Earn`) runs exclusively on **Apple silicon Macs running macOS 27 or later**. On Windows, Linux, and macOS 26 or earlier, the Work tab highlights Taskmarket and keeps Darkbloom disabled cleanly.

**[Darkbloom](https://darkbloom.dev)** ([console.darkbloom.dev](https://console.darkbloom.dev), built by Eigen Labs / `Layr-Labs/d-inference` in the EigenLayer ecosystem) turns idle Apple silicon memory into distributed open-weight AI inference capacity. Regents Cloak integrates Darkbloom natively inside the **Work** workspace (`⌘⌥6` → **Darkbloom**), taking **`0%` Cloak platform cut** while giving you Instant Handoff, hardware QoS protection, and direct 1-click **Tor → Private Funds** payout routing.

> **How Darkbloom connects Cloak's five pillars:** Darkbloom sits in the **Work** sphere right alongside **Taskmarket**, displays an **Earn-to-Spend** comparison against your **Private Cloud AI** usage, yields completely to **Local AI** (`--me-first` **Instant Handoff** pauses serving the millisecond you send a local prompt or fire up **Cloak Incognito `Local ($0)`**), obeys **Security Settings** (`Network + Local` unlocks only in **`All modes`**, while `Local only` / `Anon only` lock you to `Local Only` loopback serving), and feeds payouts cleanly into **Private Funds** ([Privacy Pools v2](/docs/cloak/private/privacy-pools-v2)).

## How EigenLayer Darkbloom Actually Works (Architecture & Honest Trust Model)

Understanding Darkbloom's official architecture (`darkbloom.dev`) ensures both inference providers and API buyers know exactly what happens under the hood:

- **Three Serving Modes Inside Cloak:**
  1. **`Off`:** Daemon idle/stopped; zero compute shared.
  2. **`Local Only`:** Runs Darkbloom locally over loopback for your own Mac apps (`$0`, no `console.darkbloom.dev` account needed, allowed even in **`Local only`** Security Profile).
  3. **`Network + Local`:** Connects your Mac via outbound WebSocket to Darkbloom's coordinator inside **GCP Confidential Computing (`AMD SEV`)** so approved network buyers can route open-weight requests (such as Gemma and GPT-OSS models) through your idle MLX GPU/unified memory. Requires **`All modes` (`privateCloud`)**.
- **Hardware Attestation (`Apple Silicon Secure Enclave`):** Before Darkbloom's coordinator assigns live network traffic, your Mac uses Apple Silicon **Secure Enclave** device attestation to verify software/device identity, while Cloak verifies `~/.darkbloom/bin/darkbloom` against Darkbloom's pinned Apple Developer ID **Team ID (`SLDQ2GJ6TL`)** and leaf certificate SHA-256 hash before talking to its loopback control API.
- **Cryptographic Hop Model (Important Transparency Note):** As documented openly by Darkbloom (`darkbloom.dev`), the Darkbloom network is **not true requester-to-provider E2EE**:
  - Client → Coordinator: optional `X25519` payload sealing to the coordinator's confidential VM key (or standard TLS).
  - Confidential Coordinator (`AMD SEV`): decrypts transiently in hardware-encrypted RAM solely to validate request contracts, reserve balances, and count tokens—writing **zero prompt/completion logs** to disk—then re-encrypts with the chosen Mac provider's `X25519` key.
  - Coordinator → Provider Mac: mandatory `X25519` sealed WebSocket, decrypted **in memory inside the serving Mac's Swift/MLX process** so weights can actually compute tokens.

## Cloak Protection: `--me-first` Instant Handoff & Mac Guardrails (QoS)

Sharing your Mac's memory should never freeze your active coding session or cook a laptop inside a backpack. Cloak wraps `darkbloom` in zero-polling, event-driven OS guardrails (`DarkbloomQoSMonitor.swift`, `DarkbloomAndSglQoS.tla`):

- **Instant Handoff (`--me-first`):** The instant you trigger local MLX chat, Voice Notes, or a `Local ($0)` Connected App request, Cloak sends a pause signal so your interactive turn owns unified memory right away—resuming Darkbloom cleanly after your local idle cooldown expires.
- **Event-Driven Mac QoS Watchers (Active Even When Settings Is Closed):** Uses kernel/system callbacks (`IOPSNotificationCreateRunLoopSource`, `ProcessInfo.thermalState`, Low Power Mode, sleep/wake hooks, and exact Quiet Hours timers):
  - **`Pause on Battery`:** Stops serving automatically when unplugged.
  - **`Pause When Running Hot`:** Steps down cleanly if macOS enters `.serious` or `.critical` thermal state.
  - **`Low Power Mode` & `Sleep/Quiet Hours`:** Respects macOS power saver states and scheduled sleep hours cleanly without polling loops.
- **Idle RAM Cap (`servingIdleMaxRAMGB`) & Live SSE Telemetry:** Cloak calculates safe idle headroom alongside Cloak's own models, ranks fitting Darkbloom models by live payout rate, monitors uptime, served requests, output tokens, and memory live over SSE, and keeps bidirectional sync if you also touch the `darkbloom` CLI manually.

## Setup, Economics & Payout Privacy

1. Verify you are on **Apple silicon + macOS 27+**.
2. Set Cloak's **Security Profile** to **`All modes`** (or **`Local only`** if you only want `Local Only` loopback serving).
3. Open **Work (`⌘⌥6`) → Darkbloom**, inspect `~/.darkbloom/bin/darkbloom` verification status (`Team ID SLDQ2GJ6TL`, manual Apple-signed installation only — remote `curl | bash` was removed in `0.10.6`), and follow **Link Console** if joining `Network + Local`.
4. Set your **Max Idle RAM** ceiling and **Mac QoS** toggles (`On Battery`, `Thermal`, `Quiet Hours`).
5. Pick a high-payout fitting model (ranked automatically by your unified RAM) and switch Serving Mode to **`Network + Local`**. Stop serving instantly from anywhere in **Work** using the 1-click **Stop Darkbloom** button in the tab bar.
6. View your **Earn-to-Spend** balance offset and click **Deposit into Private Funds** (labeled **Send to Private Funds (`Tor`)** in initial `0.10.4` builds) whenever you want payouts routed into [Privacy Pools v2](/docs/cloak/private/privacy-pools-v2). Remember this is a **2-step flow** (**Step 1 of 2: Public transfer** to an isolated staging address → **Step 2 of 2: Shield into pool**, required for privacy)—always complete Step 2 inside **Private Funds** rather than leaving funds at the public staging step.

## Use Cases

### Use Case 1: Overnight Workstation Compute Paying Your Cloud AI Bill
Leave an M3/M4 Max or Ultra Mac Studio plugged in on gigabit fiber overnight serving **`Network + Local`** under strict RAM caps and Quiet Hours, turning idle hours into **Earn-to-Spend** offset for daytime **Boundless** or **Venice** cloud prompts.

### Use Case 2: Zero-Friction Coexistence With Daytime Xcode & Local AI
Keep Darkbloom enabled with **`--me-first`** + **`Pause on Battery`**: whenever you open your laptop in a cafe or trigger a local MLX prompt at your desk, Darkbloom steps aside effortlessly with zero manual toggling.

### Use Case 3: Unlinking Earner Identity From Agent Spending
Use Cloak's 1-click **Tor → Private Funds** payout flow to bridge accrued earnings through [Privacy Pools v2](/docs/cloak/private/privacy-pools-v2) before hydrating isolated [Taskmarket Requester](/docs/cloak/work/taskmarket) or Cloud AI wallets.

## Try combining with…

- [Privacy Pools v2 Explained](/docs/cloak/private/privacy-pools-v2) — separate public operator/earner payouts cleanly from daytime AI budgets.
- [Taskmarket: Request & Complete Paid Work](/docs/cloak/work/taskmarket) — combine passive GPU token serving with active USDC bounty completion when idle.
- [Security Profiles, Tor & Sandboxing](/docs/cloak/settings/security) — see how **`Local only`** locks Darkbloom cleanly down to `Local Only` loopback mode.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **OS & entitlement gate:** `#if DARKBLOOM`, **macOS 27+ on Apple silicon only** (`DarkbloomMode.State.unsupported` on macOS 26 and non-macOS builds; `0%` Cloak fee).
- **Binary trust & IPC:** Verifies `~/.darkbloom/bin/darkbloom` Team ID `SLDQ2GJ6TL` + leaf certificate hash before loopback control API (`Off`, `Local Only`, `Network + Local`).
- **Darkbloom network architecture (`darkbloom.dev`):** GCP `AMD SEV` confidential coordinator (optional client→coordinator X25519 sealing; mandatory coordinator→provider X25519 WebSocket; provider Apple Silicon MLX + Secure Enclave attestation; provider sees plaintext in-memory to execute inference).
- **Guardrails & formal verification (`DarkbloomAndSglQoS.tla`):** Event-driven OS QoS watchers (`IOPSNotificationCreateRunLoopSource`, `thermalState`, `LowPowerMode`, sleep/wake, Quiet Hours), `--me-first` local handoff, `SecurityProfile` `allowsNetworkServing` enforcement, and 2-step Tor payout deposit flow (`Step 1` public staging → `Step 2` shield into Privacy Pools v2 / RAILGUN).
- **4-state status:** Active in `0.10.6` on macOS 27+ (Apple silicon) with fail-closed manual binary verification and 1-click Work-bar stop; excluded on Windows and Linux.

</details>
