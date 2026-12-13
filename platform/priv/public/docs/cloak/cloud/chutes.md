> **Updated for Cloak {{cloak_docs_release}} Beta (Mac Stable: 0.10.10)**

**[Chutes](https://chutes.ai)** (`llm.chutes.ai`, Bittensor **Subnet 64 / SN64**) provides serverless decentralized GPU inference over an OpenAI-compatible API, paired with **attested `ML-KEM-768` post-quantum End-to-End Encryption (E2EE)** on supported confidential instances. Inside Cloak, Chutes connects straight to confidential miner enclaves with **zero silent downgrade to plaintext HTTPS**.

> **Windows Availability Note:** **Chutes (`chutes`) is supported on macOS and Linux only (`supportedPlatforms.windows = false`)**. In Cloak `0.11.0`, cloud provider taxonomy gates explicitly honor Chutes E2EE and required Tor status before exposing routes. Windows users should choose [NEAR AI](/docs/cloak/cloud/near-ai), [Orbio Incognito](/docs/cloak/cloud/orbio), or [Venice](/docs/cloak/cloud/venice) for confidential cloud inference.

> **How Chutes connects Cloak's five pillars:** Chutes operates inside **Private Cloud AI** alongside **Cloak Incognito (`127.0.0.1:8742`)** and [Chat](/docs/cloak/chat), sealing prompts pre-send via [Private Data Mask](/docs/cloak/firewall) and applying optional **Tor** routing (`settings.chutesTor`) governed by **Security Settings** (`All modes` required; disconnected instantly in `Local only`).

## Why Choose Chutes in Cloak

Chutes brings large-scale open-weight inference from Bittensor Subnet 64 without requiring users to manage Bittensor TAO wallets or bespoke miner RPCs:

- **Attested `ML-KEM-768` End-to-End Encryption (E2EE):** On supported Chutes confidential instances, Cloak fetches live instance listings (`/v1/e2ee/instances`), cryptographic nonces (`/v1/e2ee/nonce`), and hardware attestations (`/v1/e2ee/attestation`), verifies them locally on your machine, and encapsulates prompt payloads with **`ML-KEM-768`** before posting to `/v1/e2ee/chat/completions`.
- **Fail-Closed Against Silent HTTPS Fallback:** Selecting an E2EE instance in Cloak guarantees encrypted execution or failure. Cloak **never** silently strips `ML-KEM-768` encapsulation to retry over standard HTTPS if an attested instance is busy or fails verification.
- **Direct Open-Weight Throughput:** Streams tokens, structured JSON outputs, and function/tool calls (`tools: true`, `streaming: true`, `structuredOutputs: true`) with prepaid Chutes API billing.

## Security & Privacy Profile (Honest Boundaries)

Cloak makes the distinction between **Chutes Attested E2EE** and **standard Chutes HTTPS models** explicit right in the interface:

- **Strengths:** Supported E2EE instances combine hardware enclave attestation (`hardwareAttestedVerified`) with `ML-KEM-768` payload encryption (`enclaveAfterAttestedE2ee`, `zeroRetentionContract`), protecting prompt text in transit across the Chutes API router. Local **Private Data Mask** catches credentials on your computer before encryption ever happens.
- **Important Non-E2EE Disclosure:** Choosing a non-E2EE Chutes model over standard HTTPS is **not client-side encrypted**—it sends HTTPS payloads readable by the Chutes serving stack and is disclosed honestly as such inside Cloak's privacy matrix.
- **Metadata & Account Visibility:** Even with E2EE enabled, requests authenticate via your Chutes API key (`accountApiKey`), so Chutes' gateway observes **account billing identity, routing instance selection, timestamps, and approximate payload sizes/timing**.

## Payment & Cost Model

- **Chutes API Credits (`bearerApiKey`):** Fund a prepaid balance in your Chutes dashboard and paste your API key into Cloak (`Settings → Cloud AI → Chutes`). No TAO wallet setup is required inside Cloak.
- **Local Spend Guardrails:** Set per-request, daily, and monthly spend ceilings in Cloak for apps calling `chutes` via Cloak Incognito. Remember local caps track Cloak-originated calls only and do not freeze external API usage outside Cloak.

## Step-by-Step Setup in Cloak (macOS & Linux)

1. Confirm your **Security Profile** is set to **`All modes`** (`privateCloud`).
2. Open **Cloud AI → Chutes** and paste your Chutes API key (sealed in Apple Keychain on macOS or Freedesktop Secret Service `oo7` on Linux).
3. Inspect available live models and choose an **Attested E2EE** model/instance when confidential memory is required.
4. Optionally enable **Route Chutes through Tor** (click **Start Tor** first) to separate your client IP address from requests.
5. Start chatting in **Chat** or route coding agents through **Connected Apps (Cloak Incognito)**.

> **Linux Note:** Chutes runs with full parity on Linux (`x64` and `ARM64` `.deb`, `.rpm`, and `.AppImage`) using the exact same Rust `ML-KEM-768` E2EE handshake, attestation verifier, and Tor proxy client as macOS.

## Use Cases

### Use Case 1: Post-Quantum Transport Security for Sensitive Open-Weight Queries
Query large open models via **Chutes E2EE** with local hardware attestation verification and `ML-KEM-768` key encapsulation so prompt payloads stay sealed through the serverless routing tier.

### Use Case 2: Coding Agent Fallback Across Decentralized GPU Supply
Bind **Chutes** as a secondary cloud route in **Cloak Incognito (`127.0.0.1:8742`)** for fast open-weight tool calls behind **Private Data Mask** when your primary cloud quota is busy.

### Use Case 3: Comparing Hardware E2EE Providers Without Leaving One App
Keep threads for **Chutes E2EE**, [NEAR AI TEE](/docs/cloak/cloud/near-ai), and [Orbio Incognito](/docs/cloak/cloud/orbio) side by side in Cloak's Chat history—each isolated in its own encrypted local thread.

## Try combining with…

- [Connected Apps & Cloak Incognito](/docs/cloak/apps) — pin Chutes for coding tools while blocking leaked secrets pre-send.
- [NEAR AI](/docs/cloak/cloud/near-ai) — compare Chutes' `ML-KEM-768` E2EE flow with NEAR's hybrid `X25519MLKEM768` TLS + E2EE v4 TEE model.
- [Security Profiles, Tor & Sandboxing](/docs/cloak/settings/security) — pair Chutes API traffic with bundled `tor 0.4.9.16` and Cover Traffic.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Catalog entry:** `id: "chutes"`, `displayName: "Chutes (SN64)"`, `doorRoute: "chutes"`, `protocol: "chutesAttestedE2ee"`, `baseUrl: "https://llm.chutes.ai/v1"`.
- **Allowed path prefixes:** `/v1/models`, `/v1/chat/completions`, `/v1/e2ee/instances`, `/v1/e2ee/nonce`, `/v1/e2ee/attestation`, `/v1/e2ee/chat/completions` (`x-chutes-instance-id`, `x-chutes-nonce`).
- **Capabilities:** `streaming: true`, `tools: true`, `structuredOutputs: true`, `vision: false`, `promptCaching: false`, `proofParameter: true`, `upstreamCancellation: false` (`streamAbortBestEffort`).
- **Privacy matrix:** `executionLocation: "directCloudHost"`, `accountLinkage: "accountApiKey"`, `retentionPolicy: "zeroRetentionContract"`, `plaintextAccess: "enclaveAfterAttestedE2ee"`, `verificationStatus: "hardwareAttestedVerified"`. Explicit disclosure: standard non-E2EE HTTPS endpoints are not client-encrypted; gateway observes billing/routing metadata and request timing/size.
- **Platform parity & 4-state status:** Active in `0.10.6` on **macOS and Linux only** (`supportedPlatforms.windows: false`).

</details>
