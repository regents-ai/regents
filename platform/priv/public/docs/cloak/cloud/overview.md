> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · 0.11.5 Win/Linux Beta)**

**Cloud AI** (`⌘⌥3` / `Ctrl+Alt+3`) lets you compare remote providers and choose how to connect. Each provider has its own billing, account and privacy terms.

## Decide what to send

Start a new cloud chat and share just the excerpt a second reader needs. Check the provider, model, outgoing text and price. A reply in an existing thread can draw on earlier messages or a summary. For material that must stay on your computer, use [Local AI](/docs/cloak/local/models).

| Question | What to check |
| --- | --- |
| Who can read the words? | Look for where encryption ends. Compare the encrypted request path in [NEAR AI](/docs/cloak/cloud/near-ai) with [Phala](/docs/cloak/cloud/phala), where the gateway handles readable text. |
| Can requests be linked to me? | Tor can hide your IP address from the provider. An account, payment or distinctive phrase can still identify you. |
| What does the provider keep? | Check the retention terms for the specific model and route. A promise to discard a request still allows processing it. |
| What does a receipt prove? | Read which service or computation it covers. A signed response can contain a wrong answer. [Understand receipts](/docs/cloak/trust-and-receipts). |
| What might I pay? | Count prior context, output, retries and any network fees. If a reply stops early, check billing before retrying. |

## Compare Cloud AI providers

In **Cloud AI → Overview**, filter by privacy mode to see which routes you can use. Choose **Configure…** to check the connection settings. See [Secrets & SSH Broker](/docs/cloak/local/secrets-broker) for remote host credentials.

**Provider Catalog (`20` definitions · `19` cloud routes across `18` Cloud Provider Groups).** In **All modes**, Cloak `0.11.5` registers **`20` provider definitions** (`1` `local` + **`19` cloud routes** across **`18` cloud provider groups**, with Orbio and OpenGradient each split into two modes). The 14 core cloud providers start with Anon Inference, NEAR AI, Venice, and Orbio, and include direct **[Phala](/docs/cloak/cloud/phala)** across Mac, Windows, and Linux. Cloud taxonomy gates honor Chutes E2EE and required Tor status, OpenAI-compatible connection tests report live catalog counts, Surplus defaults `:zdr` on, and Phala/compat usage receipts propagate cleanly into Spend Analytics. **[Pearl Inference](/docs/cloak/cloud/pearl)** adds Global, strict Enterprise EU, and custom HTTPS prepaid USD endpoints (persisted `pearl_residency` / custom URL / `pearl_tor`, `systemPromptDraft` Privacy Shield scan, `app_platform` MCP), **[Malibu](/docs/cloak/work/malibu)** adds an OpenAI-compatible Cloud/Chat route (with explicit disclosure: **Pre-beta credits only; USDC payouts are not live**), and **[Antseed (`DoorRoute::Antseed`)](/docs/cloak/work/antseed)** adds the P2P buyer loopback proxy on `127.0.0.1:8377` (clearnet P2P, no GPU TEE).

### Group A: Private Cloud & zkAPI (9 Core Providers)

| Provider | What It Offers in Cloak | Transport & Rewriting | Auth / Payment Rail | Privacy & Verification Reality |
| --- | --- | --- | --- | --- |
| **[Anon Inference (`zkAPI`)](/docs/cloak/cloud/zkapi)** | One-time ZK spend credentials per turn (**macOS-only today**) | **Mandatory Tor** + **Live Cover** + `Qwen 3.5 9B` rewrite (`vsock`, macOS only) | ETH Mainnet deposit in LUKS2 disk (30-day limit) | No reusable API key or wallet seen per turn; prompt text & timing still correlate; excluded from Win/Linux today |
| **[NEAR AI](/docs/cloak/cloud/near-ai)** | Confidential Intel TDX + NVIDIA GPU enclaves | HTTPS or optional **Tor** + `X25519MLKEM768` TLS 1.3 + E2EE v4 | NEAR AI Cloud API key | **Locally verified** DCAP TDX quote + NVIDIA ITA verdict + response signature (buffers complete response before verify; no "verified streaming") |
| **[Boundless](/docs/cloak/cloud/boundless)** | Frontier models (incl. Anthropic Claude) | **Tor** (`vsock:8020`) or Direct + `Qwen 3.5 9B` rewrite | Isolated Tempo `USDC.e` wallet (`HTTP 402 MPP`) | Unverified host ZDR; session wallet can link requests until changed |
| **[Venice](/docs/cloak/cloud/venice)** | Private & TEE open-weight tiers (downgrade blocked) | **Tor** or Direct HTTPS + `Qwen 3.5 9B` rewrite | Base `USDC` (`x402`), Venice API key, DIEM, or Card/Apple Pay | Provider-reported ZDR/TEE (Venice also documents official local storage/TEE/E2EE); Cloak adds 14-agent proxy, Secret Tripwire, `SpendLedger` caps & Tor rotation |
| **[Surplus](/docs/cloak/cloud/surplus)** | Dynamic pricing + `:zdr` Zero Data Retention path | **Tor** or Direct HTTPS + `Qwen 3.5 9B` rewrite | Base `USDC` (`x402` bounded Permit2 `upto`) or API key | Routed gateway + serving host; explicit `:zdr` endpoint option |
| **[Orbio](/docs/cloak/cloud/orbio)** | `Incognito` E2EE + `Gateway` (737+ models) + Tools/Infra | HTTPS or optional **Tor** | PKCE OAuth 2.1 (`0` stored client secrets) | **Incognito** verifies Phala v2 / NEAR v3 / Orbio-Private enclave quotes; **Gateway** is standard cloud |
| **[OpenGradient](/docs/cloak/cloud/opengradient)** | Confidential **OHTTP** + Base **`$OPG` x402** on Nitro TEE | HTTPS or **Tor** + pinned X.509 DER (Track 2) | Dev API key (Track 1) or Base `$OPG` Permit2 (Track 2) | Proxy TEE **RSA-PSS** verified locally; upstream commercial LLM receives plaintext from proxy enclave |
| **[Chutes](/docs/cloak/cloud/chutes)** | Decentralized open-weight inference (**Standard HTTPS** across macOS, Windows, Linux) | HTTPS or opt-in **Tor** | Chutes API key | **Standard HTTPS only today (`verificationStatus: none`);** enabling E2EE blocks requests with **`HTTP 501 chutes_e2ee_not_configured`** (not wired yet) |
| **[Phala](/docs/cloak/cloud/phala)** | Direct BYO-key Private AI Gateway (separate from Orbio) | HTTPS or opt-in **Tor** | Phala API key | Verifies **gateway attestation proof** & **signed reply receipt** (cannot verify model weights); hides reply on failed receipt check |

### Group B: Other Cloud Providers & `0.11.0` Beta Additions (5 Core + 2 Beta)

| Provider | What It Offers in Cloak | Transport & Verification | Auth / Payment Rail | Key Cloak Safeguards |
| --- | --- | --- | --- | --- |
| **[Prime Intellect](/docs/cloak/cloud/prime)** | High-speed open models (Prime Hosted vs Gateway split) | HTTPS or opt-in **Tor**; non-TEE | Prime API key (+ optional team ID) | Separates first-party `Prime Hosted` from `Prime Gateway`; Private Data Mask runs pre-send |
| **[OpenRouter](/docs/cloak/cloud/openrouter)** | Broad multi-provider catalog with hard routing pins | HTTPS or opt-in **Tor**; non-TEE | OpenRouter API key | Sets `allow_fallbacks: false`, disables attribution/plugins by default, discloses Safety Retention |
| **[Engy](/docs/cloak/cloud/engy)** | Bittensor SN53 inference with ZDR/region/TOPLOC headers | HTTPS or opt-in **Tor** (blocks with `503` if Tor is stopped) | Prepaid Engy credits (no TAO wallet needed) | Honors `x-engy-zdr`, `x-engy-region`, `x-engy-proof`; TOPLOC proofs tagged unverified |
| **[DeepInfra](/docs/cloak/cloud/deepinfra)** | Direct low-latency open-weight host | HTTPS or opt-in **Tor**; direct host | DeepInfra API key | No gateway middleman; in-memory ZDR claimed on open models |
| **[AkashML](/docs/cloak/cloud/akashml)** | Managed Akash decentralized GPU inference | HTTPS or opt-in **Tor**; direct host | AkashML credits (no AKT wallet needed) | Transparent disclosure of documented 30-day error-log retention exception |
| **[Pearl Inference](/docs/cloak/cloud/pearl)** *(0.11.0 Beta)* | Global, strict Enterprise EU, or HTTPS custom inference + local JSON Schema | HTTPS or opt-in **Tor**; zero EU→Global fallback | Prepaid USD (`sk-prl-infapi-…`; hard `402` stop) | Excludes Pearl L1/mining/`$PRL`; always reports `Store prompts: Unknown / user declared` |
| **[Malibu](/docs/cloak/work/malibu)** | OpenAI-compatible Cloud/Chat + Work host workbench | HTTPS or opt-in **Tor**; PolicyEpoch gated | Pre-beta credits only (**USDC payouts not live**) | Mandatory disclosure: pre-beta credits only; no guaranteed yield, cashout, or ROI |
| **[Antseed (`DoorRoute::Antseed`)](/docs/cloak/work/antseed)** *(0.11.5 Stable)* | Peer-to-peer buyer loopback proxy (`127.0.0.1:8377`) + Native Colony | Clearnet P2P (no Tor, no GPU TEE); blocked in `Local only` / `Anon only` | Peer offer quotes & bounded allowances | Explicit clearnet P2P disclosure; `ApprovalBindingV3` + 4 local-only `cloak_antseed_*` MCP tools |

## Credits, Offline EVM Wallets & Cross-Rail Bridge

Click **Cloud AI → Overview** (or **Credits** in the toolbar) to manage keys, local wallets, balances, and cross-chain transfers without touching a browser extension:

1. **Unified Overview Gallery & Status:** See ready vs. unconfigured providers, balances (`USD`, `USDC`, `USDC.e`, `$OPG`, `ETH`), and click directly into any provider pane (press `⌘[` on macOS to return).
2. **Offline EVM Wallet Creation & Import:** Generate isolated self-custodial keys completely offline—or import an existing key or [`.cloakvault` backup](/docs/cloak/wallets)—independently for **Venice** (Base), **Boundless** (Tempo), **Surplus** (Base), **OpenGradient** (Base), and **Arc Bridge** (Arc Mainnet) so one activity never clusters wallets across rails.
3. **Relay.link + Circle CCTP V2 Cross-Rail Bridge (All 12 Pairs):** Move value cleanly across **Arc Mainnet `USDC`** (`chainID: 5042`), **Base `USDC`** (gasless EIP-3009 — `$0` Base ETH needed), **Tempo `USDC.e`**, and **Ethereum `ETH`** (for `zkAPI`). Cloak enforces zero arbitrary calldata signing, hard fee/chain caps, crash-safe journals (`CircleGatewayAndTempoPersistence.tla`), and 1-tap **Receive from Privacy Pools v2** (unshielding `ppUSDC → USDC` via Tor).
4. **Card / Stripe Link / Apple Pay Onramp & 30-Day Spend Analytics:** Top up Base `USDC` or Ethereum `ETH` self-custodially when needed, and monitor **30-day Spend Analytics** across all providers alongside automatic **Spend Guardrails** in [Cloak Incognito](/docs/cloak/apps).

## Local Prompt Rewriter & Tor vs. Direct Routing

- **Local Prompt Rewriter (`Qwen 3.5 9B`):** On Tor-routed cloud rails (`zkAPI`, `Venice`, `Boundless`, `Surplus`, and Tor-routed Connected Apps), Cloak runs a sandboxed `llama.cpp` GBNF-constrained rewriter that strips stylistic tics, filler, and personal framing while preserving code, filenames, paths, URLs, and numbers verbatim. It **blocks the request on error** instead of sending unrewritten text, and automatically unloads from RAM after 15 minutes idle.
- **Tor vs. Direct HTTPS:** `Anon Inference (zkAPI)` locks Tor **ON** (compulsory). Other providers allow choosing **Tor** (per-session/per-conversation circuits hiding your IP, slower TLS/proof latency) or **Direct HTTPS** (faster, especially for streaming coding agents, while the provider sees your network IP).

> **Windows & Linux Note (`0.11.0-beta.1`):** Cross-OS cloud routes (**NEAR AI**, **Phala**, **Venice**, **Surplus**, **OpenGradient**, **Boundless**, **Orbio**, **Chutes Standard HTTPS**, **Prime**, **OpenRouter**, **Engy**, **DeepInfra**, **AkashML**) run across macOS, Windows, and Linux with honest platform gating: **`zkAPI` (`Anon Cloud`) is macOS-only today** (`zkapi_supported_on_platform == false` on Windows and Linux), and **Chutes Attested E2EE** blocks requests with `HTTP 501 chutes_e2ee_not_configured` on all three OSes while Standard HTTPS Chutes stays runnable. Windows and Linux store Cloud API keys and EVM wallet secrets in **DPAPI** and **Freedesktop Secret Service** respectively. **Pearl Inference** and **Malibu** remain outside the 3-OS common support promise today.

## Try a second opinion

Remove names and case numbers from a copy of a clause. Ask **“Which conclusions does this passage support? Quote the sentence for each. List anything the text leaves open.”** Check the result against the full document locally.

If a [connected app](/docs/cloak/apps) can retry through another provider, check the fallback’s terms and price too. Pin a provider when the request should only go to that destination.

## Try combining with…

- [Connected Apps & Cloak Incognito](/docs/cloak/apps) — assign different cloud providers per coding tool (`Claude Code`, `Hermes`, `OpenCode`) with Smart Failover.
- [Private Data Mask, Disclosure Firewall & Spend Guardrails](/docs/cloak/firewall) — catch secrets and mask PII before prompts reach any cloud provider.
- [Privacy Pools v2 Explained](/docs/cloak/private/privacy-pools-v2) — fund Venice, Surplus, or Work/Cloud wallets cleanly over per-tx rotating Tor circuits.
- [Wallet Security & Recovery](/docs/cloak/wallets) — back up your offline EVM wallets to `.cloakvault` before funding.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Catalog source of truth:** `reference/provider-catalog.v1.json` (`20` provider definitions on `0.11.5` Stable: `1` `local` + `19` cloud routes across `18` cloud provider groups—`14` core plus `pearl`, `malibu`, and `antseed` (`antseed_buyer` loopback proxy `127.0.0.1:8377`)—where `Orbio` exposes `orbio_incognito` + `orbio_gateway` and `OpenGradient` exposes `opengradient_private` + `opengradient_verified`). Settings Search IDs: `cloud.circle_arc`, `cloud.relay_bridge`, `cloud.venice`, `cloud.surplus`, `cloud.boundless`, `cloud.openGradient`.
- **No-downgrade & economy routing invariants:** `requiresStrictPrivacyBoundary` blocks silent enclave failover; `Chutes` opt-in E2EE returns `HTTP 501` until live negotiation ships; `Venice E2EE` is marked non-runnable; `Surplus` defaults `:zdr` on (`X-SI-Require: data.zdr`) with zero-PII `$0.05` `Run Check` probe; Connected Apps supports `cloak-auto-economy` (`X-Cloak-Route: economy`).
- **Privacy Fact Matrix fields per provider:** `executionLocation` (`thisDevice`, `directCloudHost`, `routedGatewayAndHost`), `accountLinkage` (`none`, `accountApiKey`, `singleWallet`, `unlinkableZkTicket`), `retentionPolicy` (`localOnly`, `zeroRetentionContract`, `providerStandard`, `safetyRetentionPossible`, `transientWithErrorLogException`), `plaintextAccess`, `verificationStatus` (`localRuntime`, `hardwareAttestedVerified`, `signatureVerified`, `proofReceivedUnverified`, `none`).
- **Cross-Rail Bridge pairs:** 12 directed pairs across **Arc Mainnet `USDC`** (`5042`), **Base `USDC`** (`8453`, gasless `EIP-3009`), **Tempo `USDC.e`**, and **Ethereum `ETH`** (`1`) via Relay.link + Circle CCTP V2 (`ArcBridgeJournal` + `CircleGatewayAndTempoPersistence.tla`).
- **4-state status:** Cross-OS cloud providers (including Phala and Chutes Standard HTTPS), 6-tag mode-first privacy filters, live API key probes, offline EVM key gen/import, `.cloakvault`, 12-pair Cross-Rail Bridge, and 30-day Spend Analytics run across macOS, Windows, and Linux in `0.11.0`; **`zkAPI` is macOS-only today**, **Chutes E2EE blocks with `501 chutes_e2ee_not_configured`** on all OSes until wired, and Pearl Inference / Malibu remain excluded from the 3-OS common support promise.

</details>
