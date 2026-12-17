> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

**Cloud AI** (`⌘⌥3` / `Ctrl+Alt+3`) lets you compare remote providers and choose how to connect. Each provider has its own billing, account and privacy terms.

> **How Cloud AI connects all five Cloak pillars:** Use [Local AI](/docs/cloak/local/models) whenever an on-device model handles your question for `$0`. When you need frontier reasoning or specialized enclaves, step up per thread in [Chat](/docs/cloak/chat) or per tool in [Connected Apps (Cloak Incognito)](/docs/cloak/apps). [Security Settings](/docs/cloak/settings/security) determines globally which cloud providers can talk (**`Local only`**, **`Anon only`**, or **`All modes`**), while **Cloud AI → Overview** lets you fund wallets, bridge across **Arc**, **Base**, **Tempo**, and **Ethereum**, or pull freshly shielded funds out of [Privacy Pools v2](/docs/cloak/private/privacy-pools-v2).

## Top Stories (Human + Agent)

1. **See and scrub what leaves your Mac before it sends (`Pre-Send Privacy Shield`):** When you or a connected coding tool (`Claude Code`, `Codex`, `Cursor`, `OpenCode`, `Goose`, `Hermes`) sends a cloud turn, Cloak checks it locally first. Leaked API keys or `.env` secrets trigger the 8-second **Secret Detected** tripwire HUD (**Block**, **Scrub & Send**, or **Reroute Local**—sending `0 B` on Block or Reroute). Personal names, emails, and private terms swap to clean placeholders (`[PERSON_1]`, `[EMAIL_1]`) with the alias map kept in RAM only, and with **Review before sending** enabled, **Review request** shows the exact outgoing text, transport, excluded local folders, and estimated cost before anything leaves—attaching an immutable **Receipt** when the reply restores your placeholders locally. *Honest boundary:* Privacy Shield reports what Cloak detected and replaced, not proof that free-form prose cannot identify you; when local neural PII is unavailable, Cloak displays **Reduced protection** rather than quietly degrading.
2. **Filter 21 cloud routes across 20 groups by what Cloak actually enforces (zero silent downgrades):** Cloak's **Filter by type** checkboxes (`Unlinkable`, `Anon Net`, `E2EE`, `Attested`, `ZDR`, `Standard`) reflect your live configuration—stop Tor and `Anon Net` disappears immediately, and Tor-required routes refuse to fall back to clearnet. Hardware-attested and confidential routes (`NEAR AI`, `Arcium Blackthorn`, `Phala`, `Orbio Incognito`, `OpenGradient Private`, `OpenGradient Verified`) enforce strict privacy boundaries and stop instead of silently dropping to standard HTTPS. Upstream-disabled or platform-scoped modes stay honest: `Venice E2EE` is marked non-runnable in Cloak's client, **Chutes Standard HTTPS** runs on macOS, Windows, and Linux while toggling **Require Attested E2EE** intentionally blocks dispatch with **`HTTP 501 chutes_e2ee_not_configured`** until live session negotiation ships, **`zkAPI` (`Anon Cloud`) is macOS-only today**, and **Strict Offline Session** blocks every cloud route, wallet refresh, and key probe immediately.
3. **Bring an API key today, or pay per request under hard local spend caps:** Start immediately with any API key or PKCE OAuth (`Orbio`, zero stored client secret) without accepting Beta Wallet Terms—or unlock isolated self-custodial rails (`zkAPI` ETH over Tor, Base `USDC` `x402`, Tempo `USDC.e`, Base `$OPG` Permit2) protected by default Spend Guardrails (`$5/day`, `$50/month`, `$0.50/request`), Touch ID approvals, and `cloak-auto-economy` (`X-Cloak-Route: economy`) local-first routing for coding agents. Rebalance transparently across all 12 pairs of **Arc**, **Base**, **Tempo**, and **Ethereum** via **Bridge…** (Relay) or **Circle Gateway / CCTP V2**—or keep funds unlinked with **Fund Privately…** over Tor. Cloud analytics labels every turn honestly as **Reported**, **Estimated**, or **Unresolved** and exports metadata-only `0600` CSV/JSON summaries.

## Local AI + Private Cloud AI: Complementary Strengths

Cloak intentionally separates **Local AI** from **Private Cloud AI** rather than treating either as a silver bullet:

- **Why keep Local AI first:** Zero API cost, full offline reliability, access to [Local Access](/docs/cloak/local/access) folders/memory/Calendar, and zero remote bytes leaving your computer once model weights arrive.
- **Why step up to Private Cloud AI:** 100B–frontier coding and reasoning models (including Anthropic Claude, DeepSeek, Qwen flagship, and multi-provider catalogs) with **0 GB** local weight downloads and **8 GB RAM** compatibility—protected on your side by **Private Data Mask**, optional **Qwen 3.5 9B** style rewriting, **Tor**, and explicit per-provider attestation or ZDR checks.

## Compare Cloud AI providers

In **Cloud AI → Overview**, filter by privacy mode to see which routes you can use. Choose **Configure…** to check the connection settings. See [Secrets & SSH Broker](/docs/cloak/local/secrets-broker) for remote host credentials.

**Provider Catalog (`22` definitions · `21` cloud routes across `20` Cloud Provider Groups).** In **All modes**, Cloak `0.11.6` registers **`22` route definitions** (`1` `local` + **`21` cloud routes** across **`20` cloud provider groups**, with Orbio and OpenGradient each split into two modes). Alongside the 14 core cloud providers (including direct **[Phala](/docs/cloak/cloud/phala)** across Mac, Windows, and Linux), Cloak adds **[Pearl Inference](/docs/cloak/cloud/pearl)** (Global, strict Enterprise EU, and custom HTTPS prepaid USD endpoints), **[Arcium Blackthorn](/docs/cloak/cloud/blackthorn)** (confidential GPU-only inference + 3-party MPC via local loopback `blackthorn serve`), **[MegaETH Gray.ai](/docs/cloak/cloud/gray)** (zero-retention Intel TDX gateway, signed `x-receipt-id`, `gCREDIT`), **[Malibu](/docs/cloak/work/malibu)** (OpenAI-compatible Cloud/Chat route; **Pre-beta credits only; USDC payouts are not live**), and **[Antseed (`DoorRoute::Antseed`)](/docs/cloak/work/antseed)** (P2P buyer loopback proxy on `127.0.0.1:8377`, clearnet P2P, no GPU TEE).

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
| **[Arcium Blackthorn](/docs/cloak/cloud/blackthorn)** *(0.11.6)* | Confidential GPU-only LLM inference (NVIDIA H100/B300 CC + 3-party MPC) | Local loopback `blackthorn serve` (`127.0.0.1:8000`) + Tor/offline-aware policy verify | Blackthorn API key | Splits trust across CC GPU & pinned 3-party Ed25519 MPC roster; removes CPU TEE; 11-step local attestation; zero silent failover |
| **[MegaETH Gray.ai](/docs/cloak/cloud/gray)** *(0.11.6)* | Zero-retention Intel TDX gateway (Trusted Hosts vs Open Market) | HTTPS or opt-in experimental **Tor** + `x-gray-routing` | Prepaid `gCREDIT` (`1 = $1.00 USD`, MegaETH chain `4326`) | Gateway hides account/IP; upstream hosts receive plaintext; `x-receipt-id` tagged `proofReceivedUnverified` for `gray-lane-verify` |

### Group B: Other Cloud Providers & Additions

| Provider | What It Offers in Cloak | Transport & Verification | Auth / Payment Rail | Key Cloak Safeguards |
| --- | --- | --- | --- | --- |
| **[Prime Intellect](/docs/cloak/cloud/prime)** | High-speed open models (Prime Hosted vs Gateway split) | HTTPS or opt-in **Tor**; non-TEE | Prime API key (+ optional team ID) | Separates first-party `Prime Hosted` from `Prime Gateway`; Private Data Mask runs pre-send |
| **[OpenRouter](/docs/cloak/cloud/openrouter)** | Broad multi-provider catalog with hard routing pins | HTTPS or opt-in **Tor**; non-TEE | OpenRouter API key | Sets `allow_fallbacks: false`, disables attribution/plugins by default, discloses Safety Retention |
| **[Engy](/docs/cloak/cloud/engy)** | Bittensor SN53 inference with ZDR/region/TOPLOC headers | HTTPS or opt-in **Tor** (blocks with `503` if Tor is stopped) | Prepaid Engy credits (no TAO wallet needed) | Honors `x-engy-zdr`, `x-engy-region`, `x-engy-proof`; TOPLOC proofs tagged unverified |
| **[DeepInfra](/docs/cloak/cloud/deepinfra)** | Direct low-latency open-weight host | HTTPS or opt-in **Tor**; direct host | DeepInfra API key | No gateway middleman; in-memory ZDR claimed on open models |
| **[AkashML](/docs/cloak/cloud/akashml)** | Managed Akash decentralized GPU inference | HTTPS or opt-in **Tor**; direct host | AkashML credits (no AKT wallet needed) | Transparent disclosure of documented 30-day error-log retention exception |
| **[Pearl Inference](/docs/cloak/cloud/pearl)** | Global, strict Enterprise EU, or HTTPS custom inference + local JSON Schema | HTTPS or opt-in **Tor**; zero EU→Global fallback | Prepaid USD (`sk-prl-infapi-…`; hard `402` stop) | Excludes Pearl L1/mining/`$PRL`; always reports `Store prompts: Unknown / user declared` |
| **[Malibu](/docs/cloak/work/malibu)** | OpenAI-compatible Cloud/Chat + Work host workbench | HTTPS or opt-in **Tor**; PolicyEpoch gated | Pre-beta credits only (**USDC payouts not live**) | Mandatory disclosure: pre-beta credits only; no guaranteed yield, cashout, or ROI |
| **[Antseed (`DoorRoute::Antseed`)](/docs/cloak/work/antseed)** | Peer-to-peer buyer loopback proxy (`127.0.0.1:8377`) + Native Colony | Clearnet P2P (no Tor, no GPU TEE); blocked in `Local only` / `Anon only` | Peer offer quotes & bounded allowances | Explicit clearnet P2P disclosure; `ApprovalBindingV3` + 4 local-only `cloak_antseed_*` MCP tools |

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

## Use Cases

### Use Case 1: Comparing Threat Models Per Task Instead of Trusting One Cloud
Use **NEAR AI** (`E2EE v4` + local DCAP Intel TDX/NVIDIA verification) when querying sensitive company logic under your NEAR key, **Anon Inference (`zkAPI`)** when you want zero reusable credential linkage across independent questions, and **Boundless** or **OpenRouter (strict allowlist + ZDR)** when coding agents need flagship proprietary models.

### Use Case 2: Privacy-Preserving Wallet Funding Without Cross-Chain Correlation
Fund Base `USDC` privately from a [Privacy Pools v2](/docs/cloak/private/privacy-pools-v2) exit (unwrapping `ppUSDC → USDC` over Tor into an isolated Venice wallet), or bridge Base `USDC ↔ Tempo USDC.e ↔ Ethereum ETH` via the built-in **Cross-Rail Bridge** without reusing the same address across chains or copying hex private keys into web dApps.

### Use Case 3: Keeping Coding Agent Costs Predictable Across Cloud Providers
Bind **OpenRouter** (`allow_fallbacks: false`) or **DeepInfra** as primary in [Connected Apps](/docs/cloak/apps) with a **$5 daily cap** and automatic Smart Failover onto **Boundless** or **`Local ($0)`**—watching exact per-provider spend on the 30-day analytics chart.

## Try combining with…

- [Connected Apps & Cloak Incognito](/docs/cloak/apps) — assign different cloud providers per coding tool (`Claude Code`, `Hermes`, `OpenCode`) with Smart Failover.
- [Private Data Mask, Disclosure Firewall & Spend Guardrails](/docs/cloak/firewall) — catch secrets and mask PII before prompts reach any cloud provider.
- [Privacy Pools v2 Explained](/docs/cloak/private/privacy-pools-v2) — fund Venice, Surplus, or Work/Cloud wallets cleanly over per-tx rotating Tor circuits.
- [Wallet Security & Recovery](/docs/cloak/wallets) — back up your offline EVM wallets to `.cloakvault` before funding.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Catalog source of truth:** `reference/provider-catalog.v1.json` (`22` route definitions in `0.11.6`: `1` `local` + `21` cloud routes across `20` cloud provider groups—`14` core plus `pearl`, `blackthorn`, `gray`, `malibu`, and `antseed` (`antseed_buyer` loopback proxy `127.0.0.1:8377`)—where `Orbio` exposes `orbio_incognito` + `orbio_gateway` and `OpenGradient` exposes `opengradient_private` + `opengradient_verified`). Settings Search IDs: `cloud.circle_arc`, `cloud.relay_bridge`, `cloud.venice`, `cloud.surplus`, `cloud.boundless`, `cloud.openGradient`.
- **No-downgrade & economy routing invariants:** `requiresStrictPrivacyBoundary` blocks silent enclave failover; `Chutes` opt-in E2EE returns `HTTP 501` until live negotiation ships; `Venice E2EE` is marked non-runnable; `Surplus` defaults `:zdr` on (`X-SI-Require: data.zdr`) with zero-PII `$0.05` `Run Check` probe; Connected Apps supports `cloak-auto-economy` (`X-Cloak-Route: economy`).
- **Privacy Fact Matrix fields per provider:** `executionLocation` (`thisDevice`, `directCloudHost`, `routedGatewayAndHost`), `accountLinkage` (`none`, `accountApiKey`, `singleWallet`, `unlinkableZkTicket`), `retentionPolicy` (`localOnly`, `zeroRetentionContract`, `providerStandard`, `safetyRetentionPossible`, `transientWithErrorLogException`), `plaintextAccess`, `verificationStatus` (`localRuntime`, `hardwareAttestedVerified`, `signatureVerified`, `proofReceivedUnverified`, `none`).
- **Cross-Rail Bridge pairs:** 12 directed pairs across **Arc Mainnet `USDC`** (`5042`), **Base `USDC`** (`8453`, gasless `EIP-3009`), **Tempo `USDC.e`**, and **Ethereum `ETH`** (`1`) via Relay.link + Circle CCTP V2 (`ArcBridgeJournal` + `CircleGatewayAndTempoPersistence.tla`).
- **4-state status:** Cross-OS cloud providers (including Phala and Chutes Standard HTTPS), 6-tag mode-first privacy filters, live API key probes, offline EVM key gen/import, `.cloakvault`, 12-pair Cross-Rail Bridge, and 30-day Spend Analytics run across macOS, Windows, and Linux in `0.11.0`; **`zkAPI` is macOS-only today**, **Chutes E2EE blocks with `501 chutes_e2ee_not_configured`** on all OSes until wired, and Pearl Inference / Malibu remain excluded from the 3-OS common support promise.

</details>
