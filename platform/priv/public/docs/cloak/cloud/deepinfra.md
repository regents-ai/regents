> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

**[DeepInfra](https://deepinfra.com/privacy)** (`api.deepinfra.com/v1/openai`) gives developers fast, low-latency serverless inference for frontier open-weight models directly from DeepInfra's own compute stack—eliminating intermediate multi-hop API gateways while offering a straightforward **zero-retention privacy policy** on serverless open model calls.

> **How DeepInfra connects Cloak's five pillars:** DeepInfra integrates into Cloak's **Private Cloud AI** workspace, [Chat](/docs/cloak/chat), and [Connected Apps (Cloak Incognito)](/docs/cloak/apps), wrapped pre-send in [Private Data Mask](/docs/cloak/firewall), optional **Local Rewriter** paraphrasing, and **Security Settings** (`All modes` required; hard-blocked under `Local only` or `Anon only`).

## Why Choose DeepInfra in Cloak

- **Zero Intermediate Gateway (`directCloudHost`):** Cloak talks straight to `https://api.deepinfra.com/v1/openai`, meaning no middleman router sits between your encrypted client connection (or Tor exit) and DeepInfra's inference stack.
- **Documented In-Memory ZDR Policy (`zeroRetentionContract`):** Under DeepInfra's privacy documentation, prompts and outputs for open serverless inference are processed transiently in memory without long-term storage or model training.
- **Fast OpenAI-Compatible Tooling:** Full support for `/v1/openai/models`, streaming completions, function/tool calling, and structured JSON outputs (`streaming: true`, `tools: true`, `structuredOutputs: true`).
- **Cloak Local Protections Layered On Top:** Even when calling a fast standard cloud endpoint, Cloak catches `.env` tokens and private keys pre-send (`0 bytes sent`), masks email/path/IP/project identifiers reversibly, and tracks spend inside `SpendLedger`.

## Security & Privacy Profile (Honest Boundaries)

- **Strengths:** Direct host architecture (`zero gateway hop`), contractual zero data retention (`zeroRetentionContract`), optional **Tor** network isolation (`settings.deepInfraTor`), and Cloak's on-device **Private Data Mask**.
- **Honest Limits:** DeepInfra operates standard non-TEE GPU servers (`verificationStatus: "none"`, `plaintextAccess: "servingHostOnly"`), meaning DeepInfra's serving infrastructure processes decrypted prompts in memory without remote cryptographic enclave attestation. Calls authenticate with your DeepInfra API key (`accountApiKey`), so account identity and billing usage remain linked to your DeepInfra account.

## Payment & Cost Model

- **Direct Account Billing (`bearerApiKey`):** Fund credits directly in your DeepInfra account (`deepinfra.com`) and paste your API key into **Cloud AI → DeepInfra**. No blockchain wallet or gas fees needed.

## Step-by-Step Setup in Cloak

1. Set **Security Profile** to **`All modes`** (`privateCloud`).
2. Open **Cloud AI → DeepInfra** and store your DeepInfra API key cleanly in Cloak's device-only vault.
3. Click **Test** to verify live model discovery from `/v1/openai/models`.
4. Choose **Direct HTTPS** (lowest latency) or enable **Route through Tor** (click **Start Tor** first).
5. Select **DeepInfra** inside **Chat** or configure it for a Connected App via **Apps (Cloak Incognito)**.

> **Windows & Linux Note:** DeepInfra (`deepinfra`) works identically on **macOS, Windows, and Linux** across Chat, Cloak Incognito, Private Data Mask, and Tor.

## Use Cases

### Use Case 1: High-Speed Batch Coding Refactors Behind Private Data Mask
Route `Codex`, `Goose`, or `OpenCode` tool calls through Cloak Incognito to **DeepInfra** when you want fast open-weight throughput plus guaranteed pre-send credential blocking and identifier masking.

### Use Case 2: Low-Latency Direct Cloud Option Inside One Auditable Shell
Keep existing DeepInfra credits working right inside Cloak instead of installing separate third-party chat GUIs—preserving **Encrypted Chat History**, **Voice Dictation**, and unified **Spend Guardrails**.

### Use Case 3: Private Local Triage + Fast Cloud Drafting
Extract insights from private documents locally on [Local Models](/docs/cloak/local/models), then open an **All modes** thread on DeepInfra to iterate rapidly on sanitized summaries.

## Try combining with…

- [Connected Apps & Cloak Incognito](/docs/cloak/apps) — pin DeepInfra for one coding tool while keeping sensitive work on `Local ($0)` or `NEAR TEE`.
- [Private Data Mask, Disclosure Firewall & Spend Guardrails](/docs/cloak/firewall) — protect paths, emails, keys, and custom Project terms before reaching DeepInfra.
- [AkashML](/docs/cloak/cloud/akashml) — compare centralized direct ZDR inference on DeepInfra with managed decentralized GPU hosting on AkashML.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Catalog entry:** `id: "deepinfra"`, `displayName: "DeepInfra"`, `doorRoute: "deepInfra"`, `protocol: "openAiCompat"`, `baseUrl: "https://api.deepinfra.com/v1/openai"`.
- **Allowed path prefixes:** `/v1/openai/models`, `/v1/openai/chat/completions`; `optionalHeaders: []`.
- **Capabilities:** `streaming: true`, `tools: true`, `structuredOutputs: true`, `vision: false`, `promptCaching: false`, `zdrParameter: false`, `regionFilter: false`, `proofParameter: false`, `upstreamCancellation: false` (`streamAbortBestEffort`).
- **Privacy matrix:** `executionLocation: "directCloudHost"`, `accountLinkage: "accountApiKey"`, `retentionPolicy: "zeroRetentionContract"`, `plaintextAccess: "servingHostOnly"`, `verificationStatus: "none"`.
- **Platform parity & 4-state status:** Active in `0.10.6` across macOS, Windows, and Linux.

</details>
