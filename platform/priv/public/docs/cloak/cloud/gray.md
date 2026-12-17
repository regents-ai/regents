> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

**[MegaETH Gray.ai ↗](https://gray.ai)** (`api.gray.ai/v1`) routes inference through a zero-retention **Intel TDX confidential VM gateway** with signed per-turn receipts (`x-receipt-id`), hiding your account and IP address from upstream serving hosts while letting you pay from a prepaid **`gCREDIT`** balance (`1 gCREDIT = $1.00 USD` on MegaETH chain `4326`, topped up via USDm, Base USDC, or card; failed turns are never charged).

> **Honest Privacy & Verification Boundary (`0.11.6`):**
> - **Gateway vs. serving host:** Gray.ai's zero-retention Intel TDX gateway hides your account and IP, **but upstream serving hosts receive prompt plaintext under their own terms** (confidential GPU enclaves are not live yet). Keep Cloak's [Private Data Mask](/docs/cloak/firewall) enabled.
> - **Receipt verification (`proofReceivedUnverified`):** Cloak captures each turn's `x-receipt-id` and tags it `proofReceivedUnverified` until you verify it locally with `gray-lane-verify`.
> - **Responses continuation:** Gray.ai's Responses API seals continuation state for up to 2 hours unless you send `store: false`.
> - **Security Profile gating:** Requires **All modes** (`privateCloud`). Blocked under **Local only**, **Anon only**, and **Offline Session**. Opt-in experimental Tor routing is available (`grayTor`).

## Two Routing Modes & `x-gray-routing`

Configure **Cloud AI → MegaETH Gray.ai** (or pass the `x-gray-routing` header) to control which upstream hosts can serve a request:

1. **Trusted Hosts Only (TDX Exit)** *(default)*: Sends `trusted_hosts: true` so Gray.ai routes strictly to TLS-verified official vendors and **AWS Bedrock** (`bedrock-runtime.{region}.amazonaws.com`).
2. **Open Market (Multi-Provider)** *(opt-in)*: Routes across anonymous `Provider <8-hex>` hosts. Because serving hosts see prompt plaintext, keep **Private Data Mask** active and review sensitive prompts before sending.

Gray.ai also supports routing modes (`standard`, `interactive`, `autonomous`, `flex`), `relay_changes`, and 64-hex `provider_ref` / `supplier_ref` route pinning.

## Catalog Models & Pricing

Cloak's provider catalog includes four default Gray.ai models alongside live `GET /v1/models` and catalog discovery (plus a free `GET /v1/key` balance check):

| Model ID | Context Window | Capabilities |
| --- | --- | --- |
| `deepseek/deepseek-v4.1-flash` | `131,072` | Text, tools, reasoning |
| `anthropic/claude-sonnet-5.5` | `1,000,000` | Text, image, tools, reasoning |
| `anthropic/claude-opus-5.5` | Live catalog | Text, image, tools, reasoning |
| `openai/gpt-6.3-astra` | `400,000` | Text, image, tools, reasoning |

## Supplier Workbench (`Work → MegaETH Gray.ai`) & MCP Tools

- **Direct API & BYOC validation:** Validate supplier endpoints against **Direct API Standard v2.9** offline (public HTTPS on port 443 or AWS Bedrock application inference profile ARN) with a live TLS and `/models` probe.
- **Market opportunity & pricing math:** Inspect virtualized market demand and compute max supplier price after the 5% fee (`buyer / 1.05`), plus test 64-hex `@ref` self-routes.
- **4 local-only `cloak_gray_*` MCP tools (`gray` domain):**
  - `cloak_gray_describe` — inspects Gray.ai integration posture and privacy boundaries (with secret and untrusted-text guard on optional notes).
  - `cloak_gray_catalog_status` — queries models/catalog filtered by model ID, protocol, or 64-hex `provider_ref`/`supplier_ref`.
  - `cloak_gray_validate_provider_endpoint` — checks a public HTTPS base URL (port 443) or AWS Bedrock inference profile ARN against Direct API Standard v2.9.
  - `cloak_gray_agent_route_plan` — builds secret-free route plans for `cloak-incognito`, `claude-code`, `codex`, or `verify-receipt` (pinning `trusted_hosts: true` by default).

## Try combining with…

- [Cloud AI Overview, Credits & Bridges](/docs/cloak/cloud) — compare Gray.ai alongside all `22` Cloak route definitions (`21` cloud routes across `20` groups).
- [Arcium Blackthorn](/docs/cloak/cloud/blackthorn) — confidential GPU-only inference with a 3-party MPC trust model.
- [Private Data Mask & Guardrails](/docs/cloak/firewall) — catch leaked credentials and mask PII locally before sending prompts to any routed host.
- [Connected Apps & Cloak Incognito](/docs/cloak/apps) — wire Claude Code or Codex to `http://127.0.0.1:8742` under daily spend caps.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Catalog ID & Cloak Incognito route:** `id: "gray"`, `displayName: "MegaETH Gray.ai"`, `doorRoute: "gray"`, `protocol: "openAiCompat"`, `baseUrl: "https://api.gray.ai/v1"`. Allowed origins: `https://api.gray.ai`, `https://gray.ai`.
- **Allowed path prefixes:** `/v1/models`, `/v1/chat/completions`, `/v1/responses`, `/v1/messages`, `/v1/key`, `/api/v1/catalog`, `/api/v1/incidents`, `/api/v1/config`. Optional headers: `x-gray-routing`, `x-gray-client`.
- **Capabilities & auth:** Bearer API key (`gCREDIT`, `1 gCREDIT = $1.00 USD` on MegaETH chain `4326`); `streaming: true`, `tools: true`, `structuredOutputs: true`, `vision: true`, `promptCaching: true`, `proofParameter: true`, `zdrParameter: false`, `regionFilter: false`, `cancellationSemantics: "streamAbortBestEffort"`, `requiredProfile: "privateCloud"`, `torSupport: "optInExperimental"`.
- **Privacy matrix:** `executionLocation: "routedGatewayAndHost"`, `accountLinkage: "accountApiKey"`, `retentionPolicy: "zeroRetentionContract"` (gateway only; Responses continuation sealed up to 2h unless `store: false`), `plaintextAccess: "servingHostOnly"`, `verificationStatus: "proofReceivedUnverified"` (`x-receipt-id` verified locally via `gray-lane-verify`).
- **MCP domain (`gray`, 4 local-only tools):** `cloak_gray_describe`, `cloak_gray_catalog_status`, `cloak_gray_validate_provider_endpoint`, `cloak_gray_agent_route_plan`.
- **Platform status (`0.11.6`):** Added to shared Rust `cloak-core::gray`, `cloak-door` (`GrayHooks`), `app_platform` MCP, and `reference/provider-catalog.v1.json`. Desktop binaries are tracked on the [download page](/cloak/download).

</details>
