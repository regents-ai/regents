> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

> **macOS only:** **Darkbloom Inference Serving** (`Darkbloom Earn`) runs exclusively on **Apple silicon Macs running macOS 27 or later**. Older macOS versions display **Needs macOS 27**, and Windows and Linux builds keep Darkbloom excluded cleanly.

**[Darkbloom ↗](https://darkbloom.dev)** ([console.darkbloom.dev ↗](https://console.darkbloom.dev), built by Eigen Labs / `Layr-Labs/d-inference`) turns idle Apple Silicon memory into open-weight AI inference—either strictly for your own Mac apps or to earn from idle compute—while Cloak enforces your RAM, battery, thermal, quiet-hour, and offline limits with **`0%` Cloak platform fee**.

## Top Stories (Human + Agent): Use Idle Mac Power Without Slowing Your Work

1. **Three plain serving modes (`Off` / `My apps` / `Earn`):**
   - **`Off`:** Stops serving; zero compute shared.
   - **`My apps`:** Serves Darkbloom locally on this Mac only (`127.0.0.1`). Requires no Darkbloom account and works locally without exposing your Mac to the network.
   - **`Earn`:** Connects outbound to Darkbloom's confidential coordinator (`AMD SEV`) so approved network jobs use your idle memory. Strictly gated to **All modes** in **Settings → General** with **Offline Session** turned off—turning on **Offline Session** or switching to **Local only** or **Anon only** stops **Earn** right away.
2. **Your own prompts always go first (`Instant Handoff` & live OS guardrails):** Enable **Instant Handoff** (`--me-first`) so requests from [Connected Apps (Cloak Incognito)](/docs/cloak/apps) reuse Darkbloom's loaded model without loading a second copy into RAM, and yield whenever your interactive local work needs memory. Event-driven macOS watchers (`IOPSNotificationCreateRunLoopSource`, `thermalState`, Low Power Mode, sleep/wake, Quiet Hours) pause automatically on battery, heat, or sleep and show plain-English pause reasons directly in the Monitor section. Adjusting your **Idle RAM limit** (`servingIdleMaxRAMGB`) updates live, and over-RAM models can be removed cleanly.
3. **Honest verification, trust model, and payout boundaries:** Before connecting to Darkbloom's local control API, Cloak verifies `~/.darkbloom/bin/darkbloom` against Darkbloom's pinned Apple Developer ID **Team ID (`SLDQ2GJ6TL`)**. Darkbloom is **not requester-to-provider E2EE** (requests pass through Darkbloom's `AMD SEV` coordinator to meter and route jobs before being sealed over `X25519` to the serving Mac's in-memory MLX process). Earnings accrue to your linked `console.darkbloom.dev` account and are managed via **Dashboard & Payouts ↗** (confirmed browser link); experimental in-app `Deposit into Private Funds` flows are compiled out of signed Release and public Beta builds.

## How EigenLayer Darkbloom Actually Works (Architecture & Honest Trust Model)

Understanding Darkbloom's official architecture (`darkbloom.dev`) ensures both inference providers and API buyers know exactly what happens under the hood:

- **Three Serving Modes Inside Cloak:**
  1. **`Off`:** Daemon idle/stopped; zero compute shared.
  2. **`My apps`:** Runs Darkbloom locally over loopback (`127.0.0.1`) for your own Mac apps (`$0`, no `console.darkbloom.dev` account needed).
  3. **`Earn`:** Connects your Mac via outbound WebSocket to Darkbloom's coordinator inside **GCP Confidential Computing (`AMD SEV`)** so approved network buyers can route open-weight requests through your idle MLX GPU/unified memory. Requires **`All modes`** with **Offline Session** turned off.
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
5. Pick a high-payout fitting model (ranked automatically by your unified RAM) and switch Serving Mode to **`My apps`** or **`Earn`**. Stop serving instantly from anywhere in **Work** using the 1-click **Stop Darkbloom** button in the tab bar.
6. Manage accrued earnings on your linked `console.darkbloom.dev` account via **Dashboard & Payouts ↗** (opens your browser only after confirmation). Experimental in-app Private Funds deposit flows are compiled out of signed Release and public Beta builds; to shield withdrawn payouts afterward, deposit them inside [Private Funds](/docs/cloak/private/privacy-pools-v2).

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
- **Release compilation gate (`0.11.6`):** `SendToPrivateWalletSheet` / `Deposit into Private Funds` is strictly wrapped in `#if DEBUG || CLOAK_SHIELDED_WALLET_DEV` and absent from signed Release and public Beta object files; payouts are managed via `Dashboard & Payouts ↗` on `console.darkbloom.dev`.
- **Guardrails & formal verification (`DarkbloomAndSglQoS.tla`):** Serving modes `Off` / `My apps` / `Earn`, event-driven OS QoS watchers (`IOPSNotificationCreateRunLoopSource`, `thermalState`, `LowPowerMode`, sleep/wake, Quiet Hours), `--me-first` Instant Handoff, live `servingIdleMaxRAMGB` updates, over-RAM model removal, `6` local-only `cloak_darkbloom_*` MCP tools, and automatic `Earn` blocking while `offlineSessionEnforced == true`.
- **4-state status (`0.11.6`):** Active and enforced on macOS 27+ Apple Silicon; unsupported / excluded on macOS <= 26 (`Needs macOS 27`), Windows, and Linux.

</details>
