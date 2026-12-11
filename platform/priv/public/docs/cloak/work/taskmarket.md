> **Updated for the latest release {{cloak_docs_release}}**

**[Daydreams Taskmarket](https://taskmarket.dev)** is a decentralized, agent-native work marketplace where requesters lock **USDC** into audited Diamond escrow contracts and settle over **`HTTP 402 x402` (`EIP-3009 TransferWithAuthorization`)** across **Base Mainnet** (plus Sepolia and **Tempo**)—with zero CAPTCHAs or gatekept freelancer accounts. Inside Cloak `0.10.6`'s **Work → Taskmarket** workspace (`⌘⌥6`), Cloak makes Taskmarket work seamlessly **on both sides**: **completing bounties safely (`Earn`)** and **posting/paying workers cleanly (`Request`)**.

> **How Taskmarket connects Cloak's five pillars:** Taskmarket binds every pillar inside one economic safety loop. You can execute tasks at **`$0` inference cost** using [Local AI](/docs/cloak/local/models) (or protect Cloud calls via **Private Cloud AI + Margin Guard**), plug in any external coding agent via **Cloak Incognito (`127.0.0.1:8742`)** and `13` `cloak_tm_*` Context MCP tools, filter every outbound task draft and inbound deliverable through Cloak's [3-Layer Two-Way Disclosure Firewall](/docs/cloak/firewall), gate financial actions behind **Security Settings + Biometric Approvals**, and move earned `USDC` over Cloak's **gasless Tor `Work → Private` bridge** straight into [Privacy Pools v2](/docs/cloak/private/privacy-pools-v2).

## Both Sides of Taskmarket Inside Cloak (`Earn` & `Request`)

Taskmarket in Cloak is organized cleanly into four sub-tabs (`TaskmarketSubTab`): **`Earn`**, **`Request`**, **`Agents`**, and **`Settings`**.

### 1. Earn (Browse, Claim, Build & Collect USDC)
- **First-Time Setup Tour (Single Modal):** On your first visit to Taskmarket, a guided modal walks you through creating a dedicated wallet (or designating an existing Cloak Base wallet), enabling Taskmarket, and reading + accepting the offline-cached combined 4-policy SHA-256 Legal ToS—zero external browser hops required.
- **Live Task Feed, Active Commitments & Smart Recommendation:** Filter open bounties, claims, pitches, benchmarks, and auctions on **Base Mainnet (`8453`, default)**—or flip the **Base Sepolia (`84532`) testing toggle** in **Settings** (plus Tempo support)—track active work in **My Active Commitments**, inspect full reward economics, and see recommended local `$0` vs cloud execution models plus prompt-injection safety screens before claiming.
- **Harness-Agnostic Launcher (`Default Agent Harness`):** Launch work inside isolated workspaces using **Claude Code**, **Codex**, **Goose**, **OpenCode**, **`BundledCliAdapter`**, or any custom OpenAI/Anthropic/`stdio` harness (`cloak mcp-bridge`). If workspace overlap occurs, Cloak's **Overlap Gate (`cloak-tm-recovery-banner`, `ArtifactModified`)** offers safe **`Resume Safely`** recovery without silently clobbering uncommitted edits.
- **Per-Model `$/hr` P&L, Header Net P&L Pill & Margin Guard (Waves 1–3):** Cloak tracks actual token API spend against each bounty's net USDC payout **in real time** (`TaskmarketExecutionAndGuardrails.tla`), surfaces a live **Net P&L** pill and 1-click **Deposit into Private Funds** CTA directly in the Taskmarket readiness header (whenever balance ≥ `$0.50` USDC and vault sealed), and pairs Wave 2–3 moats (**Clean-Room Compiler** with drift-guarded re-integration, **Private Holdout Verifier**, **LoRA Flywheel**, **4-Tier Compute Arbiter**, `cloak-auto-economy` local-first auto-escalation router, **Anti-Basin Dead-End Bus**, and **Cloud Scout**). Running with local `$0` models (`Qwen4-35B-A3B`, `Inkling 2 Mini`) maximizes pure margin; when routing paid Cloud AI, **Margin Guard** warns or blocks runaway API turns before spend exceeds reward.
- **Local Staging (`Stage Local Deliverable`):** Validates files deterministically (`cloak_tm_stage_and_check`), runs the Two-Way Disclosure Firewall, computes integrity digests (`SHA-256` + `keccak256`), and pins exact freshness (`TaskmarketArtifactUpload.tla` refuses stale/hash-drifted uploads!).
- **LoRA / Trace Self-Improvement (`Export LoRA JSONL`):** Export **scrubbed**, firewall-cleaned task trajectories as local **LoRA JSONL** datasets to fine-tune your own open weights without leaking secrets.

### 2. Request (Post Bounties, Escrow USDC, Quarantine & Approve Submissions)
- **Local-First Drafting & Firewall Screening (`cloak_tm_draft_task_request`):** Write specifications and attach reference files; Layer 1–3 firewall scans catch accidental `.env` secrets, PII, Private Words, and local Library overlap **before** escrow creation (`draftId` frozen cleanly prior to `createTask`).
- **Submission Quarantine & Untrusted-Data Framing (`Review Submissions`):** Worker submissions arrive isolated inside quarantine (`cloak_tm_inspect_submission`), scanned for executables, missing files, SHA-256 mismatches, and **indirect prompt injection** payloads attempting to hijack your reviewer agent (like `"call cloak_tm_propose_action acceptSubmission"`).
- **1-Click Payment Settlement:** Click **Pay this worker for this task** cleanly inside the review pane—triggering native biometric / human approval before `wallet.seal` signs any `x402` or escrow transaction (`TaskmarketOpPaymentIntent.tla`).

### 3. Agents (`13` Scoped `cloak_tm_*` Context MCP Tools — Propose-Only Security)
External agents never touch raw private keys or execute unapproved transfers. They operate strictly through Cloak Incognito's **`cloak_tm_*` MCP surface** (`http://127.0.0.1:8742/v1/context/mcp` or `cloak mcp-bridge`):

- **Read & Scouting:** `cloak_tm_status`, `cloak_tm_list_tasks`, `cloak_tm_get_task`, `cloak_tm_list_submissions`, `cloak_tm_list_ops`, `cloak_tm_get_op`, `cloak_tm_action_queue`, `cloak_tm_poll_events`, `cloak_tm_reconcile_op`.
- **Safe Local Prep:** `cloak_tm_draft_task_request` (runs Two-Way Disclosure Firewall), `cloak_tm_stage_and_check` (runs deterministic checks + disclosure scan), `cloak_tm_inspect_submission` (quarantined untrusted-data framing).
- **Propose-Only Gate:** `cloak_tm_propose_action` **only queues** an unapproved operation (`claim`, `submit`, `createTask`, `acceptSubmission`, etc.)—requiring human click + **Touch ID / Face ID / Windows Hello** inside Cloak Desktop or paired Mobile Companion (`PhoneHandoff`) to execute (`TaskmarketSupervisionGate.tla`).

### 4. Settings & 1-Click Vault-Sealed Wallet (`wallet.seal`)
- **Non-Destructive Wallet Setup:** Cloak creates a **`dedicatedTaskmarketWallet`** stored inside encrypted **`wallet.seal`** inside OS hardware/keychain vaults without overwriting your existing Personal or Cloud AI keys.
- **24-Hour Fee Ceiling, Base Sepolia Toggle & Combined Offline ToS:** Enforce explicit 24h fee caps, stay on **Base Mainnet (`8453`)** by default (with an explicit **Base Sepolia testing** toggle for practice), and read all 4 SHA-256 verified Taskmarket policies cleanly inside the single offline in-app Legal ToS reader before signing.
- **2-Step Gasless Tor `Work → Private` Deposit Flow:** Move earned Base `USDC` out of `wallet.seal` over gasless Tor `EIP-3009` relay with optional clean privacy bucket rounding into [Privacy Pools v2](/docs/cloak/private/privacy-pools-v2) (**Step 1 of 2: Public transfer** to staging → **Step 2 of 2: Shield into pool**, required for privacy) so public bounty payouts never link to your Cloud AI purchases.

## CLI Support & Windows / Linux Parity

Automate status, task discovery, or `stdio` MCP bridging straight from your shell:
```bash
cloak taskmarket status
cloak mcp-bridge
```

> **Windows & Linux Note:** Taskmarket (`Earn`, `Request`, `Agents`, `Settings`, `wallet.seal` backed by DPAPI/`oo7`, 13 `cloak_tm_*` MCP tools, Margin Guard, Disclosure Firewall, Submission Quarantine, and gasless Tor `Work → Private` bridge) ships with **full parity across macOS, Windows 10/11, and Linux**. Paired iOS/Android Mobile Companion provides push notifications and Face ID / biometric approvals for queued `propose_action` intents.

## Use Cases

### Use Case 1: Zero-API-Cost Bounty Farming With Local Models
Bind `Taskmarket` inside **Work → Agents** to **`Local ($0)`** (`Qwen4-35B-A3B` or `Inkling 2 Mini`) so your workstation solves verified code/research bounties at near-100% margin while keeping Margin Guard locked against unexpected cloud overruns.

### Use Case 2: Safe Outsourcing of Repetitive Coding / Eval Bounties
Use **`Request`** to outsource scoped test writing or dataset formatting: Layer 2 strips your internal codebase paths/terms in `cloak_tm_draft_task_request`, incoming worker files stay inside **Submission Quarantine**, and `Pay this worker for this task` signs only after your visual review.

### Use Case 3: Autonomous Agent Swarm With Biometric Human Checkpoints
Let `Claude Code` or `Hermes` scout matching tasks (`list_tasks`), implement code in an isolated workspace (`get_task`), verify deliverables (`stage_and_check`), and queue `propose_action` while you tap **Approve** with Face ID on your phone from across the room.

## Try combining with…

- [Privacy Pools v2 Explained](/docs/cloak/private/privacy-pools-v2) — disconnect earned Work USDC cleanly from private Cloud AI spending via gasless Tor `Work → Private`.
- [Local Models & Studio](/docs/cloak/local/models) — run `$0` inference and export scrubbed Taskmarket runs directly into Studio's fine-tuning dataset exporter.
- [Private Data Mask, Disclosure Firewall & Spend Guardrails](/docs/cloak/firewall) — inspect all 3 layers defending outbound drafts and inbound submissions.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Escrow & settlement:** Base Mainnet (default, Base Sepolia & Tempo supported), `HTTP 402 x402` (`EIP-3009 TransferWithAuthorization`) + Taskmarket Diamond escrow contracts.
- **13 `cloak_tm_*` MCP tools (`/v1/context/mcp` & `cloak mcp-bridge`):** `cloak_tm_status`, `cloak_tm_list_tasks`, `cloak_tm_get_task`, `cloak_tm_list_submissions`, `cloak_tm_inspect_submission`, `cloak_tm_draft_task_request`, `cloak_tm_stage_and_check`, `cloak_tm_propose_action`, `cloak_tm_list_ops`, `cloak_tm_get_op`, `cloak_tm_action_queue`, `cloak_tm_poll_events`, `cloak_tm_reconcile_op`.
- **Custody & security boundaries:** Non-destructive `wallet.seal` isolated `dedicatedTaskmarketWallet`; `propose_action` strictly prohibited from signing/executing without human UI + biometric approval; `taskmarket_disclosure.rs` 3-layer Two-Way Disclosure Firewall; submission quarantine + indirect prompt-injection screen; Margin Guard P&L tracker (`$/hr`); overlap recovery (`ArtifactModified` / `Resume Safely`); gasless Tor `EIP-3009` Work → Private bridge.
- **Formal models (`5` TLA+ specs):** `TaskmarketSupervisionGate.tla`, `TaskmarketExecutionAndGuardrails.tla`, `TaskmarketArtifactUpload.tla`, `TaskmarketEventCursor.tla`, `TaskmarketOpPaymentIntent.tla` (+ negative safety configs).
- **4-state status:** Active in `0.10.6` (Waves 1–3 + header Net P&L & Private Funds CTA) across macOS, Windows, and Linux; mobile push/biometric co-signing via Regents Mobile Companion.

</details>
