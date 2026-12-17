> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

**[Orbio](https://www.orbio.so)** (`api.orbio.so/api/v1`) gives Cloak users an OAuth 2.1 unified AI workspace combining **attested End-to-End Encrypted inference (`Orbio Incognito`)** alongside a broad **737+ model cloud router (`Orbio Gateway`)**, **Hosted Tools** (including web search), and **Managed Infra**. Inside Cloak, Orbio runs behind an isolated OAuth PKCE client (`OrbioOAuthAndPrivateText.tla`) that **strictly forbids silent fallback** from attested Incognito E2EE onto standard Gateway servers.

> **How Orbio connects Cloak's five pillars:** Orbio connects to Cloak using **public PKCE OAuth** (storing zero client secrets in the app) and integrates with [Chat](/docs/cloak/chat), [Connected Apps (Cloak Incognito)](/docs/cloak/apps), and [Private Data Mask](/docs/cloak/firewall). **Security Settings** (`All modes`) enforces strict isolation: disconnected when switched to `Local only`, optional **Tor** routing (`settings.orbioTor`) in **Cloud AI → Orbio**, and local hardware quote verification inside Cloak before Private Text payloads leave your machine.

## Four Surfaces Inside Orbio Suite

Open **Cloud AI → Orbio** to connect your Orbio account and switch cleanly between its four capabilities:

### 1. Orbio Incognito (`Private Text` — Hardware-Attested E2EE)
The privacy core of Orbio Suite inside Cloak, supporting three verified enclave backends (`servingProviders`):
- **Phala (`Attested Gateway · E2EE v2`):** Verifies Phala enclave gateway attestation + signed receipts locally on your machine (default model e.g. `deepseek/deepseek-v3.2`).
- **NEAR (`Model Enclave · E2EE v3`):** Verifies Intel TDX + NVIDIA GPU model-enclave attestation locally (`deepseek-ai/DeepSeek-V4.1-Flash-1017`).
- **Orbio-Private (`Pinned Enclave`):** Connects directly to Orbio-operated enclaves with pinned compose measurements verified locally (`orbio/deepseek-v4.1-flash-uncensored`).

**Critical Non-Downgrade Guarantee (`OrbioOAuthAndPrivateText.tla`):**
- Prompts encrypt locally **only after** receipt/attestation verification completes; **zero plaintext fallback** or silent downgrade to **Orbio Gateway** is possible.
- **No post-dispatch auto-retry** on ambiguous responses (protecting against duplicate spend or degraded retries).
- Account, billing, and token usage remain tied to your Orbio balance (`keyCustodyAppraised: false`, communicated transparently inside Cloak).

### 2. Orbio Gateway (`Standard Cloud` — 737+ Models, Streaming, Tools & Vision)
When a task doesn't require E2EE enclave pinning and needs **Anthropic**, **OpenAI**, **Google**, **vision image inputs**, **prompt caching**, or **tool calling** across Orbio's unified catalog (`737+` models via `/api/v1/models`, `/v1/chat/completions`, and `/v1/messages`), select **`Orbio Gateway`** explicitly. Cloak labels this transparently as **Standard Cloud (`gatewayAndServingHost`, non-attested)** so you never mistake standard API routing for hardware E2EE.

### 3. Hosted Tools & 4. Managed Infra (`+ Tools`, `+ Social`, `+ Infra` Scopes)
Add incremental OAuth scopes right from **Cloud AI → Orbio → Scopes** when needed (`+ Tools`, `+ Social`, `+ Infra`) to invoke Orbio hosted tools (`web.search`) or managed compute status (`infra.status`) directly inside the Orbio pane, with explicit expiry and non-abortable confirmations shown before any managed infra commit.

## Sealed Rotating PKCE OAuth (`OrbioOAuthAndPrivateText.tla`)

Cloak authenticates to Orbio cleanly without burying fragile API secrets inside config files:
- **Public Sealed PKCE Client (`orbio_app_5lT7ZcfV-CrUUIpb8hw2-w`):** Zero embedded app secret; browser auth completes cleanly with sealed PKCE verification over either Direct HTTPS or Tor OAuth transport (matching your chosen Orbio transport setting) and hands back rotating OAuth tokens into Cloak's sealed OS store (never written to plaintext logs).
- **Bearer Partition Guarantee:** OAuth Bearer tokens go **strictly** to Orbio's broker (`api.orbio.so`)—**zero** OAuth credentials ever leak to external Intel DCAP, NVIDIA, or collateral verification hosts.
- **`RefreshUncertain` & Revocation Safety:** If a rotating refresh token exchange is interrupted mid-flight, Cloak pauses cleanly and surfaces **Reconnect…** rather than replaying invalidated refresh tokens (`Disconnect Locally` and **Revoke Upstream…** remain 1 click away).

## Security & Privacy Profile (Honest Boundaries)

- **Strengths (Incognito):** Independently verified enclave attestation across Phala v2, NEAR v3, and pinned Orbio-Private enclaves (`hardwareAttestedVerified`, `zeroRetentionContract` for prompt text inside attested enclaves), strict non-downgrade lock, PKCE token isolation, and opt-in **Tor** transport + **Private Data Mask**.
- **Honest Limits:** Orbio requires an account balance (`accountApiKey`), so Orbio sees account identity, timestamps, and usage billing (`appFeeBps` displayed live alongside USD balance). Incognito currently targets text completions without streaming/tool loops (`streaming: false`, `tools: false`), whereas **Orbio Gateway** enables full streaming, vision, and tool calling **without** enclave attestation or gateway zero-retention. Note also browser OAuth sign-in opens in your default browser rather than inside Tor.

## Step-by-Step Setup in Cloak

1. Set **Security Profile** to **All modes** (`privateCloud`), then open **Cloud AI → Orbio**.
2. Click **Connect Orbio…** to complete PKCE OAuth 2.1 in your browser (granting additional `+ Tools` / `+ Social` / `+ Infra` scopes only if you plan to use those tabs).
3. Select **Route Orbio through Tor** if you want API traffic isolated over Tor (remember to click **Start Tor** first; leave **Direct HTTPS** for lowest latency when Tor isn't needed).
4. Pick **Orbio Incognito** (Phala / NEAR / Orbio-Private) in **Chat** or **OrbioPane** for attested E2EE text, or **Orbio Gateway** when you need streaming tools and vision.

> **Windows & Linux Note:** Orbio Suite (PKCE OAuth 2.1 sealed token storage, Incognito enclave attestation verification across Phala/NEAR/Orbio-Private, Standard Gateway, Tools, Infra, and Tor routing) ships natively on macOS, Windows, and Linux (`orbio_incognito` & `orbio_gateway`).

## Use Cases

### Use Case 1: Switching Cleanly Between Enclave Models Without Multiple Accounts
Use a single Orbio balance inside **Orbio Incognito** to query **Phala**, **NEAR**, or **Orbio-Private** attested enclaves with local quote verification—inspecting returned cryptographic verification receipts right inside the Orbio pane.

### Use Case 2: Coding Agents on Orbio Gateway + Sensitive Pre-Checks on Incognito
Draft architecture questions inside **Orbio Incognito** (Phala/NEAR E2EE), then connect **Orbio Gateway** in **Cloak Incognito** for fast streaming tool calls across Anthropic/OpenAI models—all protected pre-send by **Private Data Mask** and monitored by Cloak's Spend Guardrails.

### Use Case 3: Least-Privilege OAuth With Instant Revocation
Connect initially with basic chat scopes only (`tools` and `infra` excluded), audit your granted scopes inside the Orbio pane, and use **Disconnect Locally** or **Revoke Upstream…** whenever an audit engagement ends.

## Try combining with…

- [Private Data Mask, Disclosure Firewall & Spend Guardrails](/docs/cloak/firewall) — keep secrets and Project Private Words out of both Orbio Incognito and Orbio Gateway.
- [NEAR AI](/docs/cloak/cloud/near-ai) — compare Orbio's Phala/NEAR/Orbio-Private multi-enclave router with direct NEAR AI Cloud + Letta trace export.
- [Connected Apps & Cloak Incognito](/docs/cloak/apps) — pin Orbio Gateway as a backup route in Smart Failover while keeping primary work local or TEE-locked.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Catalog IDs & Cloak Incognito routes:**
  - `orbio_incognito` (`doorRoute: "orbioIncognito"`, `protocol: "orbioIncognitoV1"`, endpoints `/api/v1/incognito/`, `/api/v1/key`, OAuth endpoints). `streaming: false`, `tools: false`, `proofParameter: true`.
  - `orbio_gateway` (`doorRoute: "orbioGateway"`, `protocol: "openAiCompat"`, endpoints `/api/v1/models`, `/api/v1/chat/completions`, `/api/v1/messages`, `/api/v1/tools`, `/api/v1/infra/tools`). `streaming: true`, `tools: true`, `vision: true`, `promptCaching: true`.
- **Auth & formal invariants (`OrbioOAuthAndPrivateText.tla`, `7` configs):** Public PKCE OAuth (`orbio_app_5lT7ZcfV-CrUUIpb8hw2-w`), serialized rotating refresh tokens (`RefreshUncertain` blocks blind replay), OAuth Bearer partitioned strictly from DCAP/GPU/enclave verification hosts, non-downgrade from `Incognito` → `Gateway`, verified receipt before plaintext release, zero post-dispatch retry, `PrivateCloud`-only profile lock.
- **Privacy matrix:** `Incognito` = `executionLocation: "routedGatewayAndHost"`, `retentionPolicy: "zeroRetentionContract"`, `plaintextAccess: "enclaveAfterAttestedE2ee"`, `verificationStatus: "hardwareAttestedVerified"` (`keyCustodyAppraised: false`). `Gateway` = `retentionPolicy: "providerStandard"`, `plaintextAccess: "gatewayAndServingHost"`, `verificationStatus: "none"`.
- **4-state status:** Active in `0.10.6` across macOS, Windows, and Linux.

</details>
