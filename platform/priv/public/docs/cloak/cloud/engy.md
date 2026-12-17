> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

**[Engy](https://engy.ai)** (`api.engy.ai/v1`, Bittensor **Subnet 53 / SN53**) focuses on **verified, zero-data-retention inference** across frontier open models—exposing per-request toggles for **certified Zero Data Retention (`x-engy-zdr`)**, **regional routing (`x-engy-region`)**, and **TOPLOC cryptographic verification (`x-engy-proof`)** using straightforward prepaid credits with no TAO wallet setup.

> **How Engy connects Cloak's five pillars:** Engy lives in Cloak's **Private Cloud AI** workspace and works natively with [Chat](/docs/cloak/chat), [Connected Apps (Cloak Incognito)](/docs/cloak/apps), and [Private Data Mask](/docs/cloak/firewall). **Security Settings** (`All modes`) controls access, Tor routing (`settings.engyTor`), and instant cutoff under `Local only`.

## Why Engy Stands Out in Cloak

Engy combines Bittensor Subnet 53's verifiable inference infrastructure with clean per-request header controls inside **Cloud AI → Engy**:

- **Independent ZDR, Region & Proof Controls:** Toggle `x-engy-zdr` (preferring certified no-log TEE workers and Engy-operated ZDR workers), `x-engy-region` (geo-pinning compatible workers), and `x-engy-proof` (requesting compact **TOPLOC** locality-sensitive activation proofs) directly in Cloak's settings.
- **Direct Execution (`executionLocation: "directCloudHost"`):** Communicates cleanly with Engy's OpenAI-compatible serving endpoint (`/v1/models`, `/v1/chat/completions`) supporting streaming, tools, and structured JSON outputs.
- **Strict Failure Behavior (`503` No Silent Fallback):** When strict ZDR or region constraints cannot be satisfied (`HTTP 503`), Cloak fails cleanly instead of silently weakening your constraints onto non-ZDR workers.
- **Prepaid USD Credits (No Bittensor Wallet Needed):** Run decentralized SN53 inference immediately with standard Engy API credits—no `bittensor` Python SDK or TAO hotkey management required.

## Security & Privacy Profile (Honest Boundaries)

- **Strengths:** Documented Zero Data Retention contract (`zeroRetentionContract`) backed by TEE and no-log operators, direct-host routing (`servingHostOnly`), strict failure semantics when pinned ZDR/region capacity is unavailable, optional **Tor** IP hiding, and **Private Data Mask** pre-send scrubbing.
- **Proof Verification Honesty (`proofReceivedUnverified`):** When `x-engy-proof` returns a TOPLOC proof receipt, Cloak preserves and inspects receipt metadata—while transparently labeling its current status **`proofReceivedUnverified`** until independent full local client-side TOPLOC weight recomputation ships. In addition, your Engy API key identifies your account (`accountApiKey`), and the selected serving worker sees decrypted prompt text in memory.

## Payment & Cost Model

- **Prepaid Engy Credits (`bearerApiKey`):** Top up prepaid credits on [engy.ai](https://engy.ai) and paste your API key into **Cloud AI → Engy**. Set per-app and global USD ceilings inside Cloak's `SpendLedger`.

## Step-by-Step Setup in Cloak

1. Confirm your **Security Profile** is **`All modes`**.
2. Open **Cloud AI → Engy** and enter your Engy API key.
3. Configure your defaults for **ZDR (`x-engy-zdr`)**, **Region (`x-engy-region`)**, and **TOPLOC Proofs (`x-engy-proof`)**.
4. Optionally enable **Tor routing** (click **Start Tor** first).
5. Select **Engy (SN53)** in **Chat** or configure it for a Connected App inside **Apps (Cloak Incognito)**.

> **Windows & Linux Note:** Engy (`engy`) ships natively across **macOS, Windows, and Linux** with full ZDR, region, proof header, Private Data Mask, and Tor support.

## Use Cases

### Use Case 1: Jurisdiction-Pinned & ZDR-Constrained Open-Weight Queries
Combine **`x-engy-region`** with **`x-engy-zdr`** so sensitive engineering or compliance analysis runs only on qualifying zero-retention workers in your chosen geography—stopping the request rather than spilling across arbitrary regions.

### Use Case 2: Coding Tool Routing With Decentralized SN53 Compute
Route `OpenCode`, `Goose`, or `Aider` via `http://127.0.0.1:8742` to **Engy**, capturing proof metadata receipts and keeping `.env` credentials blocked pre-send.

### Use Case 3: Zero-Wallet Comparison Against On-Chain AI Rails
Benchmark open-model latency and accuracy on Engy prepaid credits alongside [Boundless](/docs/cloak/cloud/boundless) (Tempo `USDC.e`) or [Venice](/docs/cloak/cloud/venice) (Base `USDC`) from the same Chat selector.

## Try combining with…

- [Surplus](/docs/cloak/cloud/surplus) — compare Engy's SN53 ZDR/region controls with Surplus's Base `USDC x402` keyless privacy gateway.
- [Prime Intellect](/docs/cloak/cloud/prime) — explore the open TOPLOC verification ecosystem from both co-creator Prime Intellect and SN53 operator Engy.
- [Private Data Mask, Disclosure Firewall & Spend Guardrails](/docs/cloak/firewall) — guard outbound payloads and enforce strict USD limits per coding tool.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Catalog entry:** `id: "engy"`, `displayName: "Engy (SN53)"`, `doorRoute: "engy"`, `protocol: "openAiCompat"`, `baseUrl: "https://api.engy.ai/v1"`.
- **Allowed path prefixes & optional headers:** `/v1/models`, `/v1/chat/completions`; headers `x-engy-region`, `x-engy-zdr`, `x-engy-proof`.
- **Capabilities:** `streaming: true`, `tools: true`, `structuredOutputs: true`, `vision: false`, `promptCaching: false`, `zdrParameter: true`, `regionFilter: true`, `proofParameter: true`, `upstreamCancellation: false` (`streamAbortBestEffort`).
- **Privacy matrix:** `executionLocation: "directCloudHost"`, `accountLinkage: "accountApiKey"`, `retentionPolicy: "zeroRetentionContract"`, `plaintextAccess: "servingHostOnly"`, `verificationStatus: "proofReceivedUnverified"`.
- **Platform parity & 4-state status:** Active in `0.10.6` across macOS, Windows, and Linux.

</details>
