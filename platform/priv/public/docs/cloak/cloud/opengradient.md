> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

**[OpenGradient](https://docs.opengradient.ai)** brings cryptographically verifiable AI execution and decentralized agent infrastructure—powering ecosystems like BitQuant and MemSync—into Regents Cloak through **two distinct, explicitly separated tracks**: **OpenGradient Private (`OHTTP`)** for oblivious HTTP relay routing with your account API key, and **OpenGradient Verified (`$OPG x402`)** for hardware-attested Base `$OPG` Permit2 settlements with local receipt signature verification.

> **How OpenGradient connects Cloak's five pillars:** OpenGradient pairs Cloak's **Private Cloud AI** catalog with local **`RSA-PSS-SHA256` signature verification**, [Private Data Mask](/docs/cloak/firewall) pre-send scrubbing, and **Private Payments** (via Cloak's Base `$OPG` wallet rail or [Privacy Pools v2](/docs/cloak/private/privacy-pools-v2) Base funding). **Security Settings** enforces `All modes` (`privateCloud`) access, optional **Tor** routing (`settings.openGradientTor`), X.509 certificate pinning, and immediate shutdown when you switch to **`Local only`**. Both OpenGradient tracks are directly selectable inside [Chat](/docs/cloak/chat) and [Connected Apps (Cloak Incognito)](/docs/cloak/apps).

## Top Stories & `0.11.0-1188` Track 2 (`$OPG x402`) Hardening

1. **Touch ID on every Permit2 change, one-click `0 OPG` revoke, and revert detection:** Approving a bounded `$OPG` Permit2 cap (**Approve Permit2 Cap**), revoking it back to `0 OPG` with one click (**Revoke**), exporting keys, or running **Test Verified `$OPG x402` Prompt** requires Touch ID (`OwnerAuth`) and blocks duplicate clicks while in flight. After broadcasting on Base, Cloak polls `eth_getTransactionReceipt` for up to 12 seconds (`8 × 1.5s`) and stops with an error if the mined transaction reverts—never marking a reverted broadcast approved.
2. **Spend Guardrails and pending reconciliation protection:** Every HTTP `402` `$OPG` challenge is checked against your local **Spend Guardrails** (Base enabled, recipient allowlist, per-call cap). If an `$OPG` settlement outcome is uncertain, Cloak holds new paid prompts until you inspect your balance and click **I Checked My Balance — Clear Guard**.
3. **Pinned proxy-free transport and instant offline lockout:** Cloak's pinned TEE client disables ambient system proxies (`.no_proxy()`), isolates per-request Tor SOCKS5 circuits when **Route through Tor** is enabled, and locks both OpenGradient tracks immediately when you switch to **Local only** or **Strict Offline Session**.

## Two Explicit Tracks in Cloak

OpenGradient ships inside Cloak as two separate provider modes so you always know how a turn is encrypted, routed, verified, and billed:

### 1. OpenGradient Private (`OHTTP` — Oblivious HTTP Relay)
Implements RFC 9458 **Oblivious HTTP (OHTTP)** over HPKE (`DHKEM-X25519 + ChaCha20-Poly1305`) via `chat-api.memchat.io/api/v1/developer/ohttp`:
- **Split-trust transport:** The outer untrusted HTTP relay sees your network connection and OpenGradient billing key (`df_sk_…` / interactive `/cli-auth`), while only the attested inner enclave decrypts your HPKE-sealed request—hiding your IP address from the enclave and hiding prompt contents from the relay.
- **No wallet required:** Funded via your OpenGradient developer account key (`bearerApiKey`).

### 2. OpenGradient Verified (`$OPG x402` — Base Permit2 Micro-Payments)
Connects to OpenGradient's attested execution endpoint (`ogevmdevnet.opengradient.ai` / `llm.opengradient.ai`) with per-request Base **`$OPG`** HTTP `402 x402` payments using **Permit2**:
- **`PRIVATE` settlement default:** Cloak selects `PRIVATE` settlement by default rather than posting full prompt/response transaction hashes on-chain.
- **Registry-pinned TLS & Enclave Inspector:** Cloak verifies X.509 DER certificate pins against `Receipts & Enclaves` (with TEE PCR inspection and 1-click **Doctor** checks) and checks **`RSA-PSS-SHA256`** response signatures locally on your machine before releasing output.

## Key Features Inside Cloak

- **Signed Catalog Overlay & Frontier Access:** Choose verified frontier and open-weight models directly from OpenGradient's signed model catalog with streaming, tool calling, and structured outputs.
- **Zero Plaintext Leak on Verification Failure:** If RSA-PSS signature checks, TLS pinning, or OHTTP HPKE unsealing fails, Cloak discards the response cleanly rather than falling back to unverified cloud output (`OpenGradientOhttpAndX402.tla`).
- **Pre-Send Secret & PII Shield:** Cloak's **Private Data Mask** scans every prompt for credentials and masks identifiers locally before either OHTTP HPKE sealing or `$OPG x402` signing begins.

## Security & Privacy Profile (Honest Boundaries)

- **Strengths:** Separates transport IP from prompt bytes on **OHTTP**, enforces registry-pinned TLS and local **`RSA-PSS-SHA256`** receipt verification, avoids public on-chain prompt hashes under `PRIVATE` settlement, and enables wallet-based keyless access via Base `$OPG`.
- **Honest Limits:** Both OpenGradient tracks are labeled cleanly in Cloak's Privacy Matrix as `routedGatewayAndHost` (`signatureVerified`): OpenGradient's proxy TEE must see decrypted plaintext in memory to call upstream commercial LLM providers (OpenAI, Anthropic, Google, or xAI), which receive plaintext under their standard upstream provider terms. In addition, `$OPG x402` single-wallet usage links requests sharing one wallet address (`singleWallet`), and OHTTP / x402 requests are `nonCancellableOnceAccepted`.

## Payment & Cost Model

- **OpenGradient Private (`OHTTP`):** Billed to your OpenGradient developer account (`df_sk_…` API key or `/cli-auth` session); no EVM wallet or `$OPG` balance needed.
- **OpenGradient Verified (`$OPG x402`):** Pay-per-request in **`$OPG` on Base** through Cloak's built-in Base wallet (Permit2 signed authorization on HTTP `402`), plus Base ETH for any initial Permit2 approval step. Keep working balances modest (`$5–$20`) and back them up via [`.cloakvault`](/docs/cloak/wallets).

## Step-by-Step Setup in Cloak

1. Set **Security Profile** to **`All modes`** (`privateCloud`).
2. Open **Cloud AI → OpenGradient** in Cloak.
3. To use **OpenGradient Private (`OHTTP`)**: run **Sign in with OpenGradient** (`/cli-auth`) or paste an existing `df_sk_…` developer key into the sealed OS store.
4. To use **OpenGradient Verified (`$OPG x402`)**: create or import a Base wallet in **Cloud AI → Wallets**, fund `$OPG` + a tiny Base ETH buffer, and run the built-in **Doctor** check in **Receipts & Enclaves** to confirm X.509 pinning and Permit2 allowance.
5. Toggle **Route through Tor** if desired (start Tor first), choose an OpenGradient track in **Chat** or **Connected Apps (Cloak Incognito)**, and verify your receipts in **Settings → General → Status & Proofs**.

> **Windows & Linux Note:** Both `opengradient_private` (`OHTTP`) and `opengradient_verified` (`$OPG x402`) ship across **macOS, Windows, and Linux** using the shared Rust HPKE, Permit2 x402, RSA-PSS verification, and Tor transport stack, stored in Data Protection Keychain (macOS), DPAPI (Windows), or Secret Service (`oo7` on Linux).

## Use Cases

### Use Case 1: Cryptographically Receipted Agent Calls on Base
Run tool-calling research or DeFi analysis agents via Cloak Incognito on **OpenGradient Verified (`$OPG x402`)**, keeping local `RSA-PSS-SHA256` verification receipts in memory without exposing public on-chain tx hashes under `PRIVATE` settlement.

### Use Case 2: IP-Separated Developer Access via Oblivious HTTP
Use **OpenGradient Private (`OHTTP`)** from trusted developer sessions when you want HPKE transport sealing between client IP and the inference enclave without managing `$OPG` tokens.

### Use Case 3: Safe Multi-Provider Coding Loops With Automatic Secret Blocking
Route Claude Code or OpenCode tool calls through `http://127.0.0.1:8742` with OpenGradient as your selected rail while **Private Data Mask** guarantees local `.env` secrets never reach OHTTP envelopes or upstream model APIs.

## Try combining with…

- [Privacy Pools v2 Explained](/docs/cloak/private/privacy-pools-v2) — fund Base assets privately before swapping into Base `$OPG` for OpenGradient Verified inference.
- [Private Data Mask, Disclosure Firewall & Spend Guardrails](/docs/cloak/firewall) — catch secrets pre-send and enforce strict daily USD limits on agent loops.
- [Orbio](/docs/cloak/cloud/orbio) — compare OpenGradient's OHTTP + `$OPG` verification receipts against Orbio's PKCE OAuth Incognito enclaves.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Catalog entries (`provider-catalog.v1.json`):**
  - `opengradient_private`: `doorRoute: "openGradientPrivate"`, `protocol: "openGradientOhttp"`, `baseUrl: "https://chat-api.memchat.io/api/v1/developer/ohttp"`, `authType: "bearerApiKey"` (`df_sk_…` / `/cli-auth`), `optionalHeaders: ["x-tee-id", "x-ohttp-stream"]`, `modelDiscovery: "signedCatalogOverlay"`.
  - `opengradient_verified`: `doorRoute: "openGradientVerified"`, `protocol: "openGradientX402"`, `baseUrl: "https://ogevmdevnet.opengradient.ai"`, `authType: "wallet"` (Base `$OPG` Permit2 x402), `optionalHeaders: ["x-settlement-type", "payment-signature"]`, `modelDiscovery: "signedCatalogOverlay"`.
- **Capabilities & limits:** `streaming: true`, `tools: true`, `structuredOutputs: true`, `vision: false`, `promptCaching: false`, `upstreamCancellation: false`, `cancellationSemantics: "nonCancellableOnceAccepted"`, `requiredProfile: "privateCloud"`, `torSupport: "optInExperimental"`.
- **Privacy matrix & formal model:** `executionLocation: "routedGatewayAndHost"`, `plaintextAccess: "gatewayAndServingHost"`, `verificationStatus: "signatureVerified"` (local `RSA-PSS-SHA256` verification + X.509 DER pin check + PCR inspector). Formal model: `OpenGradientOhttpAndX402.tla` (`7` configs).
- **Platform parity & 4-state status:** Active in `0.10.6` and hardened in `0.11.0-1188` Mac Beta / `origin/main` across macOS, Windows, and Linux (`OpenGradientMode.swift`, `OpenGradientPane.swift`, `core/crates/cloak-core/src/opengradient/{x402,service}.rs`: `OwnerAuth` on Permit2 approve/`0 OPG` revoke & verified test prompt, `.no_proxy()` pinned rustls client, bounded 12s Base receipt polling + strict revert classification, `effectiveSecurityProfile` offline lockout).

</details>
