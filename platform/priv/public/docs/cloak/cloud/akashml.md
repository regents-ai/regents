> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

**[AkashML](https://akashml.com/docs)** (`api.akashml.com/v1`) brings managed decentralized GPU inference from the Akash compute network into Regents Cloak with clean OpenAI compatibility and simple prepaid credits—no AKT wallet, node leases, or deployment SDL manifests required.

> **How AkashML connects Cloak's five pillars:** AkashML sits alongside the other providers in **Private Cloud AI**, selectable per thread in [Chat](/docs/cloak/chat) and per coding tool in [Connected Apps (Cloak Incognito)](/docs/cloak/apps). Before requests reach `api.akashml.com`, [Private Data Mask](/docs/cloak/firewall) inspects them for credentials and PII, **Local Rewriter** optionally paraphrases style, and **Security Settings** enforces `All modes` (`privateCloud`) plus optional **Tor** transport (`settings.akashMlTor`).

## Key Features Inside Cloak

- **Managed Decentralized GPU Compute:** Uses AkashML's hosted OpenAI-compatible control plane (`/v1/models`, `/v1/chat/completions`) backed by decentralized GPU capacity, supporting streaming, tool calling, and structured JSON outputs.
- **No Token Wallet Overhead:** Pays through managed AkashML API credits rather than requiring manual AKT leases or chain transactions.
- **Honest Retention Transparency:** Cloak surfaces AkashML's exact retention nuance directly inside the Privacy Matrix rather than hiding edge-case exceptions behind generic "private" claims.

## Security & Privacy Profile (Honest Boundaries)

Cloak presents AkashML's privacy posture accurately so users can choose the right rail for each task:

- **Strengths:** Direct API host (`directCloudHost`), OpenAI tooling compatibility, pre-send credential blocking & placeholder masking via **Private Data Mask**, and optional **Tor** routing (`settings.akashMlTor`) so your home/office IP isn't exposed directly to the API host.
- **Explicit Retention Disclosure (`30-Day Error-Log Exception`):** Normal successful AkashML inference inputs are handled transiently—**however**, per AkashML documentation (`akashml.com/docs`), inputs associated with **server error logs may be retained for up to 30 days** for debugging (`transientWithErrorLogException(days: 30)`).
- **No TEE Attestation & Account-Linked Billing:** Requests are processed in plaintext by serving GPUs without client-verified enclave attestation (`verificationStatus: "none"`, `plaintextAccess: "servingHostOnly"`), and your API key identifies your AkashML billing account (`accountApiKey`).

## Payment & Cost Model

- **Managed Account Credits (`bearerApiKey`):** Fund prepaid credits in your AkashML console and save your API key in **Cloud AI → AkashML**. Combine with Cloak's local `SpendLedger` per-app and global caps to prevent runaway coding agent charges.

## Step-by-Step Setup in Cloak

1. Set **Security Profile** to **`All modes`** (`privateCloud`).
2. Open **Cloud AI → AkashML** and paste your AkashML API key.
3. Click **Test** to pull live models from `https://api.akashml.com/v1/models`.
4. Toggle **Route through Tor** if you want network IP separation (remember to start Tor first).
5. Select **AkashML** in **Chat** or configure it for a Connected App inside **Apps (Cloak Incognito)**.

> **Windows & Linux Note:** AkashML (`akashml`) has full feature parity across **macOS, Windows, and Linux**, sharing identical Private Data Mask enforcement, Tor transport, and Spend Guardrails.

## Use Cases

### Use Case 1: Cost-Effective Decentralized GPU Runs on Non-Confidential Code
Use AkashML for open-source benchmarks, documentation generation, or boilerplate refactors where low-cost decentralized GPU capacity matters most—while **Private Data Mask** guarantees `.env` tokens never slip out by mistake.

### Use Case 2: Multi-Provider Redundancy Across Decentralized Infrastructure
Pair AkashML alongside **Boundless**, **DeepInfra**, or **Engy** inside **Cloak Incognito** backup routes so an interrupted coding marathon switches cleanly without opening a browser tab.

### Use Case 3: Keeping Highly Sensitive Inputs Strictly Off Error-Loggable Rails
Because Cloak displays AkashML's 30-day error-log exception upfront, use **`Local ($0)`**, [NEAR AI](/docs/cloak/cloud/near-ai), or [Anon Inference (`zkAPI`)](/docs/cloak/cloud/zkapi) for confidential legal, health, or proprietary material, reserving AkashML for general engineering work.

## Try combining with…

- [Connected Apps & Cloak Incognito](/docs/cloak/apps) — manage AkashML routes and daily spend caps per developer tool.
- [DeepInfra](/docs/cloak/cloud/deepinfra) — compare decentralized AkashML GPUs with centralized in-memory ZDR hosting.
- [Local Models & Studio](/docs/cloak/local/models) — keep error-sensitive or private files completely offline at `$0`.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Catalog entry:** `id: "akashml"`, `displayName: "AkashML"`, `doorRoute: "akashMl"`, `protocol: "openAiCompat"`, `baseUrl: "https://api.akashml.com/v1"`.
- **Allowed path prefixes:** `/v1/models`, `/v1/chat/completions`; `optionalHeaders: []`.
- **Capabilities:** `streaming: true`, `tools: true`, `structuredOutputs: true`, `vision: false`, `promptCaching: false`, `zdrParameter: false`, `regionFilter: false`, `proofParameter: false`, `upstreamCancellation: false` (`streamAbortBestEffort`).
- **Privacy matrix:** `executionLocation: "directCloudHost"`, `accountLinkage: "accountApiKey"`, `retentionPolicy: "transientWithErrorLogException(days: 30)"`, `plaintextAccess: "servingHostOnly"`, `verificationStatus: "none"`.
- **Platform parity & 4-state status:** Active in `0.10.6` across macOS, Windows, and Linux.

</details>
