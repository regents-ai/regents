> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

**[OpenRouter](https://openrouter.ai/docs/features/zdr)** (`openrouter.ai/api/v1`) gives developers unified access to hundreds of models across global providers through one balance. Regents Cloak supports OpenRouter with **deliberate privacy-hardened defaults**: it disables third-party app attribution headers (`http-referer` and `x-title`), blocks prompt plugins, enforces **`allow_fallbacks: false`** so routes never silently drift onto weaker providers, and highlights `:zdr` routing alongside OpenRouter's **Safety Retention** account caveat.

> **How OpenRouter connects Cloak's five pillars:** OpenRouter plugs into Cloak's **Private Cloud AI** workspace, [Chat](/docs/cloak/chat), and [Connected Apps (Cloak Incognito)](/docs/cloak/apps). Before any prompt crosses the wire, [Private Data Mask](/docs/cloak/firewall) blocks credentials (`0 bytes sent`) and masks identifiers, **Local Rewriter** optionally paraphrases style, and **Security Settings** enforces `All modes` (`privateCloud`) plus optional **Tor** routing (`settings.openRouterTor`).

## How Cloak Hardens OpenRouter

Calling OpenRouter through Cloak differs meaningfully from pasting an OpenRouter key straight into a CLI or IDE plugin:

- **`allow_fallbacks: false` Enforced by Default:** Prevents OpenRouter from silently falling back to an unintended backup provider if your chosen ZDR or pinned endpoint experiences capacity pressure.
- **`http-referer` & `x-title` Attribution Stripped:** By default, Cloak withholds app-ranking headers and plugin extensions so your client application identity isn't broadcast upstream unless you opt in explicitly.
- **Explicit `:zdr` Filtering (`zdrParameter: true`):** Lets you browse OpenRouter's catalog and explicitly prefer Zero Data Retention endpoints right inside **Cloud AI → OpenRouter**.
- **Full Developer Tooling Parity:** Supports live catalog discovery (`/api/v1/models`, `/api/v1/providers`), streaming, function/tool calling, structured JSON outputs, and **prompt caching** (`promptCaching: true`).

## Security & Privacy Profile (Honest Boundaries)

- **Strengths:** Hard-pinned `allow_fallbacks: false`, stripped attribution headers, explicit `:zdr` endpoint targeting, optional **Tor** IP isolation, pre-send **Private Data Mask**, and unified `SpendLedger` caps.
- **Critical Account Disclosure — Safety Retention (`safetyRetentionPossible`):** In OpenRouter, selecting `:zdr` does **not** automatically eliminate all server-side inspection if **Safety Retention** or global data-logging toggles remain enabled in your OpenRouter account settings (`https://openrouter.ai/settings/privacy`). Verify inside your OpenRouter dashboard that safety/training/prompt logging overrides match your policy!
- **Billing & Interrupted Streams:** Requests link to your OpenRouter API key (`accountApiKey`), and both OpenRouter's gateway and upstream serving provider handle plaintext (`gatewayAndServingHost`, `verificationStatus: "none"`). If an SSE stream is interrupted mid-flight (`streamAbortBestEffort`), Cloak marks the receipt `CostPending` until settled rather than under-reporting spend.

## Payment & Cost Model

- **OpenRouter Balance (`bearerApiKey`):** Uses your own prepaid OpenRouter credits (`sk-or-v1-…`). Cloak charges `$0` markup and lets you enforce local per-request, daily, and monthly caps in **Apps (Cloak Incognito) → Spend Guardrails**.

## Step-by-Step Setup in Cloak

1. Sign in to [openrouter.ai](https://openrouter.ai) and verify your **Privacy / ZDR / Safety Retention** settings first.
2. Create an OpenRouter API key, open Cloak (**All modes**), go to **Cloud AI → OpenRouter**, and paste your key.
3. Review the **ZDR Filter** toggle to prefer `:zdr` routes cleanly without silent fallback.
4. Optionally turn on **Route through Tor** (click **Start Tor** first).
5. Pick **OpenRouter** in **Chat** or assign it to a coding tool inside **Connected Apps (Cloak Incognito)**.

> **Windows & Linux Note:** OpenRouter (`openrouter`) runs identically on **macOS, Windows, and Linux**, enforcing the exact same `allow_fallbacks: false`, header stripping, Private Data Mask, and `CostPending` stream-abort accounting everywhere.

## Use Cases

### Use Case 1: Broad Frontier Model Selection With Strict Non-Fallback Rules
Use OpenRouter inside Cloak when you need access to frontier or specialized models unavailable elsewhere—knowing `allow_fallbacks: false` stops the request instead of silently switching providers mid-task.

### Use Case 2: Protecting OpenRouter Keys From Raw `.env` Leaks in Multi-Repo Coding
Store one OpenRouter key safely inside Cloak's Keychain/DPAPI/`oo7` vault instead of scattering raw keys across ten repo `.env` files, letting every tool call `http://127.0.0.1:8742` with per-app budgets.

### Use Case 3: Backup Failover Behind Primary TEE or Private Providers
Keep **NEAR AI**, **Venice**, or **Boundless** as your primary rail in Cloak Incognito Smart Failover and optionally add OpenRouter `:zdr` as a curated fallback for urgent coding sessions.

## Try combining with…

- [Connected Apps & Cloak Incognito](/docs/cloak/apps) — isolate one OpenRouter key behind scoped per-app `cloak-<64 hex>` keys and daily caps.
- [Surplus](/docs/cloak/cloud/surplus) — compare OpenRouter `:zdr` routing with Surplus's curated ZDR-enforced gateway (`zeroRetentionContract`).
- [Private Data Mask, Disclosure Firewall & Spend Guardrails](/docs/cloak/firewall) — mask secrets, private words, and local file paths before prompts reach OpenRouter.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Catalog entry:** `id: "openrouter"`, `displayName: "OpenRouter"`, `doorRoute: "openRouter"`, `protocol: "openAiCompat"`, `baseUrl: "https://openrouter.ai/api/v1"`.
- **Allowed path prefixes:** `/api/v1/models`, `/api/v1/providers`, `/api/v1/chat/completions`, `/api/v1/key`, `/api/v1/auth/keys`, `/api/v1/generation` (`optionalHeaders: ["http-referer", "x-title"]`, disabled by default; `allow_fallbacks: false` pinned by Cloak).
- **Capabilities:** `streaming: true`, `tools: true`, `structuredOutputs: true`, `vision: false`, `promptCaching: true`, `zdrParameter: true`, `regionFilter: false`, `proofParameter: false`, `upstreamCancellation: false` (`streamAbortBestEffort`).
- **Privacy matrix:** `executionLocation: "routedGatewayAndHost"`, `accountLinkage: "accountApiKey"`, `retentionPolicy: "safetyRetentionPossible"`, `plaintextAccess: "gatewayAndServingHost"`, `verificationStatus: "none"`.
- **Platform parity & 4-state status:** Active in `0.10.6` across macOS, Windows, and Linux.

</details>
