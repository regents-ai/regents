> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

**[Prime Intellect](https://docs.primeintellect.ai)** (`api.pinference.ai/api/v1`) brings decentralized open-intelligence infrastructure—created by the team behind the **TOPLOC** verifiable-inference standard and Prime's open compute ecosystem—into Regents Cloak via **Prime Inference**, with transparent provenance distinction between **Prime Hosted** infrastructure and **Prime Gateway** upstream partners.

> **How Prime Intellect connects Cloak's five pillars:** Prime Inference plugs directly into Cloak's **Private Cloud AI** selector, [Chat](/docs/cloak/chat), and [Connected Apps (Cloak Incognito)](/docs/cloak/apps), protected pre-send by [Private Data Mask](/docs/cloak/firewall) and **Local Spend Guardrails**, and gated by **Security Settings** (`All modes` required; disabled when locked to `Local only`).

## Strengths & Key Features in Cloak

- **OpenAI-Compatible Streaming, Tools & Prompt Caching:** Supports `/api/v1/models` live discovery, streaming completions, structured JSON outputs, tool calling (`tools: true`), and **prompt caching** (`promptCaching: true`) for long codebase iterations.
- **Team Workspace Scoping (`x-prime-team-id`):** Supports optional `x-prime-team-id` headers inside **Cloud AI → Prime** so research teams can isolate team-billed runs cleanly.
- **Clear Provenance Labeling (`Prime Hosted` vs `Prime Gateway`):** Inside Cloak's Privacy Matrix, Cloak distinguishes Prime's first-party hosted infrastructure from third-party gateway-routed backends so you never lose track of where weights execute.
- **Native Coding Agent Fit:** Pairs cleanly with coding harnesses like `Prime Agent`, `Claude Code`, `Codex`, and `Hermes 1.0` through `http://127.0.0.1:8742`.

## Security & Privacy Profile (Honest Boundaries)

Cloak labels **Prime Inference** positively for open-intelligence compute while staying completely clear about its hardware and retention boundaries:

- **Strengths:** Clean OpenAI-compatible API surface, optional **Tor** transport (`settings.primeTor`), local credential hard-blocking and PII alias masking via **Private Data Mask**, and optional style paraphrasing via **Local Rewriter** (`Qwen 3.5 9B`) when routed through Cloak's privacy layers.
- **Honest Limits:** Prime Inference runs on **standard non-TEE infrastructure** (`executionLocation: "routedGatewayAndHost"`, `plaintextAccess: "gatewayAndServingHost"`, `verificationStatus: "none"`). Both the routing gateway and serving host see the shielded plaintext prompt under standard Prime Intellect retention terms (`providerStandard`), and requests link to your Prime Intellect API key (`accountApiKey`).
- **Spending Cap Scope:** Cloak's USD spend caps limit requests dispatched *through Cloak* on your local machine; they cannot limit separate scripts calling `api.pinference.ai` outside Cloak.

## Payment & Cost Model

- **Account-Billed (`bearerApiKey`):** Sign in to your Prime Intellect dashboard, generate a Prime Inference API key (plus optional Team ID), and paste it into **Cloud AI → Prime**. No wallet or on-chain gas is required.

## Step-by-Step Setup in Cloak

1. Set **Security Profile** to **`All modes`** (`privateCloud`).
2. Open **Cloud AI → Prime** and save your Prime Inference API key (plus `x-prime-team-id` if billing to a team).
3. Test connectivity with the inline check to populate live models from `/api/v1/models`.
4. Optionally enable **Tor routing** (after clicking **Start Tor**).
5. Select **Prime Inference** in the **Chat** Cloud picker or assign it per tool in **Apps (Cloak Incognito) → Rules…**.

> **Windows & Linux Note:** Prime Inference (`prime_inference`) runs identically on **macOS, Windows, and Linux**, storing API credentials inside Data Protection Keychain (macOS), DPAPI (Windows), or Freedesktop Secret Service (`oo7` on Linux).

## Use Cases

### Use Case 1: Long-Context Agent Iteration With Prompt Caching
Point `Claude Code` or `Prime Agent` at `http://127.0.0.1:8742` routed to **Prime Inference**, taking advantage of `promptCaching: true` for large-context loops while **Private Data Mask** blocks accidental `.env` or secret leaks.

### Use Case 2: Team-Scoped Evaluations Behind Cloak Spend Caps
Configure your Prime `x-prime-team-id` once in **Cloud AI → Prime** and enforce per-app daily USD caps in `SpendLedger` so runaway agent loops stop locally before draining team credits.

### Use Case 3: Hybrid Private Research Workflow
Analyze proprietary files on-device with [Local Models](/docs/cloak/local/models) in **`Local only`**, then switch cleanly to a fresh **All modes** thread on Prime Inference with anonymized architecture prompts.

## Try combining with…

- [Connected Apps & Cloak Incognito](/docs/cloak/apps) — attach Prime Inference to `Prime Agent` or `OpenCode` with automatic health checks.
- [Engy (SN53)](/docs/cloak/cloud/engy) — compare standard Prime Inference with TOPLOC cryptographic proof-tagged routing on Engy.
- [Private Data Mask, Disclosure Firewall & Spend Guardrails](/docs/cloak/firewall) — test placeholder masking and per-request spend caps before running autonomous agent turns.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Catalog entry:** `id: "prime_inference"`, `displayName: "Prime Inference"`, `doorRoute: "primeInference"`, `protocol: "openAiCompat"`, `baseUrl: "https://api.pinference.ai/api/v1"`.
- **Allowed path prefixes:** `/api/v1/models`, `/api/v1/chat/completions`; `optionalHeaders: ["x-prime-team-id"]`.
- **Capabilities:** `streaming: true`, `tools: true`, `structuredOutputs: true`, `vision: false`, `promptCaching: true`, `zdrParameter: false`, `regionFilter: false`, `proofParameter: false`, `upstreamCancellation: false` (`streamAbortBestEffort`).
- **Privacy matrix:** `executionLocation: "routedGatewayAndHost"`, `accountLinkage: "accountApiKey"`, `retentionPolicy: "providerStandard"` (Prime Hosted vs Prime Gateway; non-TEE), `plaintextAccess: "gatewayAndServingHost"`, `verificationStatus: "none"`.
- **Platform parity & 4-state status:** Active in `0.10.6` across macOS, Windows, and Linux.

</details>
