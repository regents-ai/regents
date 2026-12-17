> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

**[NEAR AI Cloud](https://cloud.near.ai)** (`cloud-api.near.ai/v1`) provides hardware-attested Confidential AI running models inside genuine **Intel TDX** CPU and **NVIDIA H100/B200 GPU Trusted Execution Environments (TEEs)** built on open-source **[Dstack TEE](https://github.com/Dstack-TEE/dstack)** infrastructure. Cloak pairs with NEAR AI by running an independent **native Rust attestation verifier (`cloak-near`)** right on your machine—so prompts only encrypt and leave once hardware quotes, server measurements, NVIDIA GPU verdicts, and response signatures pass local cryptographic verification.

> **How NEAR AI fits into Cloak's unified system:** With **`0 GB` of local model downloads** and just **8 GB RAM**, NEAR AI is the fastest private cloud step-up in [Chat](/docs/cloak/chat) (`⌘2`) and [Connected Apps (Cloak Incognito)](/docs/cloak/apps). Prompts pass through **Private Data Mask** locally, skip the `Qwen 3.5 9B` style rewriter, encrypt end-to-end (**E2EE v4**) to the attested enclave key, and optionally route over isolated **Tor** circuits. You can also export opt-in, local-only **Letta Trajectory v1** `.json` traces compatible with [NEAR AI Gateway](https://gateway.near.ai) and [Trace Commons](https://github.com/TraceCommons/trace-commons).

## What Makes NEAR AI Strong (and How Cloak Verifies It)

Most "confidential" cloud APIs simply ask you to trust a marketing checkbox on a web dashboard. NEAR AI exposes live hardware quotes and signed responses—and Cloak verifies every layer on your device before releasing a single prompt byte (stopping on any error):

1. **Live Intel TDX Quote + Compose Measurement Pinning:** `cloak-near` fetches live attestation from `cloud-api.near.ai`, verifies the **Intel TDX quote** locally using `dcap-qvl`, and validates `app_compose` against pinned measurements compiled into Cloak (with clock-rollback protection and strict allowlists that block unknown measurements).
2. **NVIDIA GPU Attestation Verdict (`PS384` JWT):** Independently verifies GPU enclave integrity via **Intel Trust Authority** (`PS384` JWT + strict nonce binding) so neither CPU memory nor GPU VRAM goes unchecked.
3. **End-to-End Encryption (**`E2EE v4`**) + Hybrid Post-Quantum TLS 1.3:** Seals the entire request (`X25519 + HKDF-SHA256 + XChaCha20-Poly1305`) specifically to the enclave's attested Ed25519/X25519 public key over TLS 1.3 (preferring hybrid **`X25519MLKEM768`**, with opt-in `require_pq` blocking non-PQ handshakes).
4. **Verified Enclave Response Signatures & Two-Stage E2EE v4 Streaming (`0.11.6` NEAR AI 10x):** When **Mandatory Signatures** (`require_signature`) is enabled, Cloak **buffers the complete response before verifying the enclave's cryptographic signature and displaying it (`streaming: false`)** (enforced across both `complete` and `complete_stream` ask fallback). When streaming is allowed, Cloak `0.11.6` renders an honest **two-stage streaming banner** (`Streaming · E2EE v4 · Unverified until complete`, then Ed25519 signature verification on completion) — never claiming token-by-token "verified streaming". Cloak also persists per-turn `model_key` and `gateway_tls_key_sha256` inside `NearProof` / `CloudReceiptBundle` (with copyable hardware+signature proofs and `PrivacyFactMatrix` + `Verify Now` across all 3 OSes), strips unsupported coding-agent fields (`store`, `user`, `metadata`, `reasoning_effort`, nulls) via `sanitize_near_door_body` while preserving `tools`, `tool_calls`, and vision, and lets you set **Proof Freshness** (`Every message`, `10 minutes`, or `1 hour` in **Settings → Advanced**).
5. **Dual-Circuit Tor Option:** Keep Tor off for instant latency, or switch **Route through Tor** on inside **Cloud AI → NEAR AI**—in which case Cloak spins up **two separate Tor circuits** per launch (one to `cloud-api.near.ai` and one to Intel Trust Authority, adding ~30s during initial attestation checks).

## Security & Privacy Profile (Honest Boundaries)

- **Strength:** Hardware attestation proves the remote server software stack and its enclave key match pinned public measurements; **zero gateway plaintext access** (`enclaveAfterAttestedE2ee`), and NEAR AI Cloud commits to **Zero Data Retention (`zeroRetentionContract`)** on private models (`Qwen 3.8 27B`, `GLM 5.3 Flash`, `DeepSeek V4.1 Flash`, `Qwen 3.6 35B A3B`, NEAR AI Red). Note third-party unattested incognito listings are filtered out of Cloak's verified catalog.
- **Honest Latency & Distinction Tradeoffs (Mandatory in Cloak UI):** *"Hardware attestation proves the enclave server and its key, not model weights."* Because NEAR AI signs complete responses, Cloak waits for the full reply and verifies its signature before rendering (`streaming: false`; no token-by-token "verified streaming"). And because authentication uses **your own NEAR AI Cloud API key** (`cloud.near.ai`, stored strictly in device-only OS Keychain/DPAPI/Secret Service with zero iCloud sync), NEAR AI Cloud still knows which NEAR API account billed the tokens. When Tor is off, NEAR and Intel Trust Authority also observe your network IP.
- **Strict Pin Rotation Protection:** If NEAR AI rotates its Dstack server software before Cloak ships updated pinned measurements, Cloak stops the request rather than silently accepting unknown enclaves.

## Opt-In Traces Export (100% Local Unless You Submit Elsewhere)

Toggle **Share traces** in **Cloud AI → NEAR AI** to write clean **Letta Trajectory v1** `.json` snapshots from selected NEAR AI chats into an owner-only, Time-Machine- and Spotlight-excluded `Traces` folder inside Cloak. **Cloak never uploads traces automatically.** When you want to review, redact, or contribute trajectories to [gateway.near.ai](https://gateway.near.ai) / [Trace Commons](https://github.com/TraceCommons/trace-commons), open **Show in Finder** / **Copy Path** and curate them deliberately there.

## Step-by-Step Setup in Cloak

1. Get your personal API key from [cloud.near.ai](https://cloud.near.ai).
2. Ensure **Security Profile** is **All modes** (`privateCloud`). Open **Cloud AI → NEAR AI**.
3. Paste your API key into **Key** (saved locally in OS keychain with `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` on macOS, DPAPI on Windows, Secret Service on Linux).
4. Choose your verified TEE model (such as `Qwen 3.8 27B`) and optionally toggle **Route through Tor**.
5. Open **Settings → Status & Proofs → Secure Hardware** anytime (or run `cloak crypto-status`) to view live GPU count, server count, attestation timestamp, negotiated TLS key exchange (`X25519MLKEM768`), and signature verification state.

> **Windows & Linux Note:** Full `cloak-near` native verification (`dcap-qvl` + `rustls`/`aws-lc-rs` + `X25519MLKEM768` + `E2EE v4` + local Traces export) ships natively inside Windows and Linux builds (`supportedPlatforms: macOS, Windows, Linux`).

## Use Cases

### Use Case 1: Hardware-Attested Sensitive Code & Document Drafting on an 8 GB Laptop
Need frontier-class coding help (`Qwen 3.8 27B`, `DeepSeek V4.1 Flash`) on an 8 GB MacBook Air or slim ultrabook that cannot fit 30+ GB local weights? **NEAR AI (`⌘2`)** uses **0 GB** of model storage, verifies the Intel TDX + NVIDIA GPU enclave before uploading a byte, and seals your code inside E2EE v4 + Private Data Mask.

### Use Case 2: Coding Agents Requiring Strict Verified Hardware Evidence
Bind a sensitive repository's `Connected Apps` rule or `TaskGrant` (`EvidenceRequirement::HardwareAttestedVerified`) to **NEAR TEE**. Any attestation mismatch or invalid enclave response signature blocks the request before exposing your repo context.

### Use Case 3: Contributing Curated Open Trajectories on Your Own Schedule
Turn on **Share traces** for clean exploratory threads, strip any sensitive fragments locally, and selectively upload sanitized trajectories via NEAR AI Gateway to help open-weight model post-training—with zero silent background uploads.

## Try combining with…

- [Private Data Mask, Disclosure Firewall & Spend Guardrails](/docs/cloak/firewall) — strip secrets locally *before* `E2EE v4` wraps your prompt.
- [Connected Apps & Cloak Incognito](/docs/cloak/apps) — route `Claude Code` or `OpenCode` to `NEAR TEE` while keeping `Hermes` compaction on `Local ($0)`.
- [Settings → Status & Proofs](/docs/cloak/settings) — verify negotiated post-quantum TLS, hardware attestation timestamps, and redacted audit receipts live.
- [Cloud AI Overview, Credits & Bridges](/docs/cloak/cloud) — compare NEAR TEE against `zkAPI` (no account API key, unattested host) and **Orbio Incognito**.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Catalog ID & Cloak Incognito route:** `id: "near"`, `doorRoute: "near"`, `protocol: "nearTeeE2ee"`, `baseUrl: "https://cloud-api.near.ai/v1"`.
- **Verifier implementation (`cloak-near`):** `dcap-qvl` (Intel TDX quote + pinned `app_compose` measurements in `reference/near-pins.json`), Intel Trust Authority (`PS384` JWT NVIDIA GPU attestation), `rustls` + `aws-lc-rs` TLS 1.3 (`X25519MLKEM768` preferred, opt-in `require_pq`), prompt/reply **E2EE v4** (`X25519` + `HKDF-SHA256` + `XChaCha20-Poly1305`), signed response checks (`nearRequireSignature`).
- **Capabilities:** Two-stage E2EE v4 streaming in `0.11.6` (`Streaming · E2EE v4 · Unverified until complete`, verified once complete) or full-response buffering (`streaming: false`) whenever `require_signature` is enabled (never claims token-by-token "verified streaming"), `sanitize_near_door_body` coding-agent schema sanitizer (preserving `tools`, `tool_calls`, and vision), `tools: true`, `structuredOutputs: true`, `proofParameter: true` (persisting `model_key` and `gateway_tls_key_sha256` on `NearProof` / `CloudReceiptBundle`). (`privacy-filter`, `whisper`, `embedding`, `reranker`, `flux`, `tts`, `audio` utility models are excluded from Chat selection).
- **Privacy matrix:** `executionLocation: "directCloudHost"`, `accountLinkage: "accountApiKey"`, `retentionPolicy: "zeroRetentionContract"`, `plaintextAccess: "enclaveAfterAttestedE2ee"`, `verificationStatus: "hardwareAttestedVerified"`.
- **4-state status (`0.11.6`):** NEAR AI 10x active across macOS, Windows, and Linux under **All modes** (`requiredProfile: "privateCloud"`).

</details>
