> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

**[Chutes](https://chutes.ai)** (`llm.chutes.ai`, Bittensor **Subnet 64 / SN64**) provides serverless decentralized GPU inference over an OpenAI-compatible API. Inside Cloak (`origin/main @ 7233aef9`), **Chutes runs over Standard HTTPS across macOS, Windows, and Linux** (with optional Tor routing). **Attested `ML-KEM-768` E2EE is not wired yet**—if you enable the **Require Attested E2EE** toggle, Cloak intentionally **blocks the request with `HTTP 501 chutes_e2ee_not_configured`** rather than silently downgrading to plaintext HTTPS.

> **Current Availability & E2EE Boundary:** **Chutes Standard HTTPS (`chutes`) works on macOS, Windows, and Linux (`supportedPlatforms: macOS, Windows, Linux`)**. Toggling E2EE ON blocks requests on all three operating systems (`501 chutes_e2ee_not_configured`) until live Chutes E2EE session negotiation ships. If you need locally verified confidential cloud inference today, choose [NEAR AI](/docs/cloak/cloud/near-ai) or [Orbio Incognito](/docs/cloak/cloud/orbio).

> **How Chutes connects Cloak's five pillars:** Chutes operates inside **Private Cloud AI** alongside **Cloak Incognito (`127.0.0.1:8742`)** and [Chat](/docs/cloak/chat), scrubbing prompts pre-send via [Private Data Mask](/docs/cloak/firewall) and applying optional **Tor** routing (`settings.chutesTor`) governed by **Security Settings** (`All modes` required; blocked immediately in `Local only` or `Strict Offline Session`).

## Why Choose Chutes in Cloak

Chutes brings large-scale open-weight inference from Bittensor Subnet 64 without requiring you to manage Bittensor TAO wallets or bespoke miner RPCs:

- **Direct Open-Weight Throughput Across All 3 Desktop OSes:** Streams tokens, structured JSON outputs, and function/tool calls (`tools: true`, `streaming: true`, `structuredOutputs: true`) over Standard HTTPS on macOS, Windows, and Linux with prepaid Chutes API billing.
- **No Silent E2EE Downgrade:** If you enable Chutes' E2EE requirement toggle, Cloak **never** silently strips E2EE to retry over standard HTTPS—it returns `HTTP 501 chutes_e2ee_not_configured` (0 bytes sent upstream) until attested E2EE session negotiation is implemented.
- **Local Secret & Spend Protection:** Prompts routed through Cloak still run through local **Private Data Mask** (`400 secret_blocked` pre-send) and strict **`SpendLedger`** ceilings before reaching `llm.chutes.ai`.

## Security & Privacy Profile (Honest Boundaries)

Cloak labels Chutes' actual shipped transport posture plainly in the interface:

- **Standard HTTPS Only Today (`plaintextAccess: "servingHostOnly"`, `verificationStatus: "none"`):** Chutes inference over standard HTTPS is **not client-side E2EE** and **not locally hardware-attested by Cloak**. The Chutes serving stack receives plaintext prompts (after local Private Data Mask redaction).
- **E2EE Blocks Instead of Downgrading (`501 chutes_e2ee_not_configured`):** Cloak does **not** perform live `ML-KEM-768` payload encapsulation or local enclave attestation verification against Chutes yet. Enabling E2EE blocks dispatch immediately instead of pretending encryption is active.
- **Metadata & Account Visibility:** Requests authenticate via your Chutes API key (`accountApiKey`), so Chutes' gateway observes **account billing identity, model selection, timestamps, and payload sizes/timing** (and your network IP when Tor is off).

## Payment & Cost Model

- **Chutes API Credits (`bearerApiKey`):** Fund a prepaid balance in your Chutes dashboard and paste your API key into Cloak (`Settings → Cloud AI → Chutes`). No TAO wallet setup is required inside Cloak.
- **Local Spend Guardrails:** Set per-request, daily, and monthly spend ceilings in Cloak for apps calling `chutes` via Cloak Incognito. Local caps track Cloak-originated calls only and do not freeze external API usage outside Cloak.

## Step-by-Step Setup in Cloak (macOS, Windows & Linux)

1. Confirm your **Security Profile** is set to **`All modes`** (`privateCloud`).
2. Open **Cloud AI → Chutes** and paste your Chutes API key (sealed in Apple Keychain on macOS, Windows DPAPI on Windows, or Freedesktop Secret Service `oo7` on Linux).
3. Keep the **Attested E2EE** toggle OFF to use **Standard HTTPS** (leaving it ON intentionally blocks sends with `HTTP 501 chutes_e2ee_not_configured`).
4. Optionally enable **Route Chutes through Tor** (click **Start Tor** first) to separate your client IP address from requests.
5. Start chatting in **Chat** or route coding agents through **Connected Apps (Cloak Incognito)**.

> **Windows & Linux Note:** Chutes **Standard HTTPS** runs with identical support across **macOS, Windows 11 (`x64`), and Linux (`x64` / `ARM64`)** behind the shared Rust `cloak-door` gateway, Private Data Mask, and optional Tor proxy. Attested E2EE blocks requests (`501 chutes_e2ee_not_configured`) on all three OSes until live session negotiation ships.

## Use Cases

### Use Case 1: Open-Weight Coding Agent Fallback Across Decentralized GPU Supply
Bind **Chutes (Standard HTTPS)** as a secondary cloud route in **Cloak Incognito (`127.0.0.1:8742`)** for fast open-weight tool calls behind **Private Data Mask** and local `SpendLedger` caps when your primary cloud quota is busy.

### Use Case 2: Streaming Open-Weight Chat With Optional Tor IP Separation
Use Chutes' streaming OpenAI-compatible catalog inside **Chat** with Tor enabled when you want fast open-weight models without exposing your home IP directly to the API host—keeping confidential prompts on [Local AI](/docs/cloak/local/models) or [NEAR AI TEE](/docs/cloak/cloud/near-ai).

### Use Case 3: Comparing Standard Cloud vs. Locally Verified Enclaves Side by Side
Keep threads for **Chutes (Standard HTTPS)**, [NEAR AI TEE](/docs/cloak/cloud/near-ai), and [Orbio Incognito](/docs/cloak/cloud/orbio) side by side in Cloak's Chat history—each clearly badged with its real verification posture and isolated in its own encrypted local thread.

## Try combining with…

- [Connected Apps & Cloak Incognito](/docs/cloak/apps) — pin Chutes for coding tools while blocking leaked secrets pre-send.
- [NEAR AI](/docs/cloak/cloud/near-ai) — use locally verified Intel TDX + NVIDIA GPU TEE attestation + E2EE v4 when hardware-verified confidential compute is required today.
- [Security Profiles, Tor & Sandboxing](/docs/cloak/settings/security) — pair Chutes API traffic with bundled `tor 0.4.9.16` and Cover Traffic.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Catalog entry:** `id: "chutes"`, `displayName: "Chutes (SN64)"`, `doorRoute: "chutes"`, `protocol: "chutesAttestedE2ee"`, `baseUrl: "https://llm.chutes.ai/v1"`.
- **Shipped behavior (`cloak @ 7233aef9`):** Standard HTTPS (`/v1/models`, `/v1/chat/completions`) is active across macOS, Windows, and Linux. Enabling E2EE mode stops dispatch with `HTTP 501 chutes_e2ee_not_configured` (zero silent HTTPS downgrade; live E2EE session negotiation is not yet wired).
- **Capabilities:** `streaming: true`, `tools: true`, `structuredOutputs: true`, `vision: false`, `promptCaching: false`, `proofParameter: true`, `upstreamCancellation: false` (`streamAbortBestEffort`).
- **Privacy matrix:** `executionLocation: "directCloudHost"`, `accountLinkage: "accountApiKey"`, `retentionPolicy: "providerStandard"`, `plaintextAccess: "servingHostOnly"`, `verificationStatus: "none"`. Explicit disclosure: standard HTTPS is not client-side E2EE; gateway observes billing/routing metadata and request timing/size.
- **Platform parity & 4-state status:** Standard HTTPS active across **macOS, Windows, and Linux** (`supportedPlatforms: macos/linux/windows = true`); Attested E2EE toggle intentionally blocks requests (`501 chutes_e2ee_not_configured`) on all platforms until implemented.

</details>
