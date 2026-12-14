> **Updated for Cloak {{cloak_docs_release}} Beta (Mac Stable: 0.10.10)**

**Connected Apps (Cloak Incognito)** is Regents Cloak's localhost-only AI gateway at **`http://127.0.0.1:8742`** (`acceptLocalOnly = true`, cross-origin browser `Origin` requests rejected). Instead of scattering raw cloud API keys across fourteen IDE configs, shell profiles, and `.env` files, you wire every coding agent and SDK once to Cloak Incognito—and keep your keys, privacy firewall, Tor transport, and spend limits under one inspectable switchboard.

> **How Cloak Incognito connects Cloak's five pillars:** Cloak Incognito sits right at the junction of all five pillars. Each connected tool can run completely offline at **`$0`** on [Local Models](/docs/cloak/local/models) (**Local AI**), route through any of Cloak's **14 core Private Cloud AI providers** (plus **[Pearl Inference](/docs/cloak/cloud/pearl)** and **[Malibu](/docs/cloak/work/ecosystem)** in `0.11.0` Beta, with per-app rail overrides and Smart Failover), scrub every turn through [Private Data Mask & Spend Guardrails](/docs/cloak/firewall), answer synchronously to **`PolicyEpoch`** & **Security Settings** (`Local only`, `Anon only`, and `Strict Offline Session` shut down blocked routes and Remote MCP immediately with `HTTP 403 security_profile_blocked`), and enforce per-grant budgets with [Shielded Ledger](/docs/cloak/private) protections.

## Unified App Containers & 14+ Auto-Detected Coding Tools

Open the **Apps** workspace (`⌘⌥4` on macOS, `Ctrl+Alt+4` on Windows/Linux) to see every tool detected on your computer and every custom key in one unified layout:

- **14 Auto-Detected Tools (`LocalToolDetector`):** Automatically discovers installed configs and launches 1-click reversible setup for **Claude Code**, **Antigravity**, **OpenCode**, **Goose**, **Grok Build** (Cursor-compatible), **ChatGPT (`codex`)**, **Pi**, **Prime Agent**, **fx** (Vercel Labs), **Hermes**, **Aider**, **Cline**, **Continue**, and **Zed**.
- **Unified App Cards, Auto Health Checks & Live-Only Grant Badge:** Connected tools appear inside expandable unified cards with live status pills, active route labels, `Copy` / `Test` buttons, **Pin to Menu Bar** toggles, a **live-only grant badge** (counting only active unrevoked Context/MCP grants, never stale expired entries), and automatic non-polluting health probes that verify loopback auth (`200 OK`, latency in milliseconds, model list) without spending cloud inference tokens.
- **Reversible 1-Click Wiring:** Clicking **Connect** backs up your original config (such as `~/.claude/settings.json`), scopes a fresh `cloak-<64 hex>` bearer key (storing only its SHA-256 fingerprint on disk), and patches only the required base URL and auth entries—so **Disconnect** restores your exact prior config cleanly.

## Per-App Routing, Failover & Pinning

Every connected app has independent **Rules…** controls so you never need to degrade your global profile just to test one tool:

- **Per-App Primary Route & Model Override:** Run `Claude Code` on **Boundless (`Claude`)** or **NEAR TEE**, keep `Codex` on **`Local ($0)`** (`Inkling 2 Mini` or `Qwen4-35B-A3B`), and pin custom model aliases or fallback defaults independently.
- **Allowed Fallback Routes (`Smart Failover` Guarantee):** Opt-in backup failover only activates when an app's primary rail is already a cloud rail (`primary.isCloud == true`). An app set to **`Local ($0)`** never silently spills onto a cloud provider unless you explicitly add a fallback cloud route in that app's **Rules…**.
- **Menu Bar Pinning & Global Panic Pause:** Click **Pin** next to any app to promote an instant **`Local ($0)` ↔ `Private Cloud`** toggle right inside Cloak's menu bar / system tray popover, or hit **Pause apps** to block every connected app immediately without deleting keys.
- **Project Binding:** Bind an app to a saved [Project Profile](/docs/cloak/local/projects) so its custom redaction terms automatically protect every request that tool makes.

## Personal Agent Home, Unified Proposals, Context MCP, Hermes 1.0 & Yukon

In **`0.11.0` Beta (`origin/beta`)**, Cloak Incognito expands into **Personal Agent Home + App Platform Primitives**:

- **Unified Cross-App Agent Proposals Inbox & Sphere Galleries:** Review pending agent actions across Taskmarket, Notebooks (`Wallet Signing: Forbidden (Proposals Only)`), Bio/Molecule, Arkhai, IMD, Yukon, Malibu, and Connected Apps in one unified proposals inbox (`UnifiedAgentProposalsStore`, badged in the left rail), alongside descriptor-driven **Sphere Galleries** across Cloud, Private, Work, and Regents (`⌘⌥7` / `Ctrl+Alt+7`) featuring the authentic 13-block Regents crown mark.
- **PolicyEpoch Authority Kernel & LocalOnly Two-Agent Handoff (`46` TLA+ models / `214` configs):** Enforces monotonic `PolicyEpoch` snapshots across all 8 canonical DTOs and owner-only (`O_CREAT|O_EXCL|O_NOFOLLOW`, `0600`) LocalOnly handoffs, while blocking Remote MCP Bridge under **`Anon only`** as well as **`Local only`** and **`Strict Offline Session`** (`849bbbff`).
- **Local Context & Domain MCP (`POST /v1/context/mcp`, `79` live MCP tools):** Exposes the 5 opt-in workspace context tools (`cloak_get_profile`, `cloak_search_library`, `cloak_get_memory`, `cloak_get_projects`, `cloak_write_draft`) plus descriptor-driven domain tools across all 9 `app_platform::DOMAIN_REGISTRY` domains (`taskmarket`, `science` Bio & Molecule, `notebooks`, `local_ai`, `imd`, `arkhai`, `pearl`, `regents`, and `malibu`)—enforcing `PolicyEpoch` and `offlineSessionEnforced` fail-closed.
- **Hermes 1.0 Integration & Remote MCP Bridge:** Auto-syncs portable memory (`USER.md` / `MEMORY.md`), runs `$0` local context compaction, checks prompts with the **Cloud Migration Audit**, accepts `cloak`, `regents-cloak`, and `cloak-incognito` aliases, and mints expiring **`cloak-rmcp-…`** scoped leases with `domain_grants` (strictly disabled in `Local only`, `Anon only`, or `Strict Offline Session`).
- **Yukon Research Workbench & Compete on Yukon:** Inspect local `labinius.fast` repos offline with Privacy Shield pre-flight ([Yukon Research Workbench](/docs/cloak/work/yukon)) and route solver runs through `http://127.0.0.1:8742` with live `Door.requests` attribution.

## Shielded Grant Ledger (`SM-1`–`SM-7`)

When apps or autonomous agents execute paid actions or shielded grants, `ShieldedGrantLedger` enforces durable fail-closed accounting:
- Host-derived `GuardrailInput` ceilings never trust caller-supplied limit overrides.
- File-locked reservation transitions prevent overlapping double-spends, never evict `Reserved` or `OutcomeUnknown` grants, recover crashes into explicit `OutcomeUnknown` reconciliation states, and emit zero-secret audit receipts (`ShieldedGrantLedger.tla`).

> **Windows & Linux Note (`0.11.0-beta.1`):** Cloak Incognito (`cloak-door`) runs identically on **127.0.0.1:8742** across **macOS, Windows, and Linux**, auto-detecting per-OS config locations (`%USERPROFILE%` on Windows, XDG/`$HOME` on Linux), enforcing identical `8 MiB` request limits, and sandboxing spawned helper processes with Windows Job Objects or Linux `bubblewrap` + Landlock LSM. Windows separates WSL2 tools and explains manual setup (resetting the filter cleanly when the last WSL2 entry disappears), connection checks clear when Cloak Incognito stops or pauses, the remote bridge explains why it requires at least one capability, and the Hermes provider accepts `cloak`, `regents-cloak`, and `cloak-incognito`.

## Use Cases

### Use Case 1: One Gateway for Every Coding Tool in Your Terminal & IDE
Connect **Claude Code**, **OpenCode**, **Goose**, and **Zed** through `127.0.0.1:8742` so all four share the same Private Data Mask rules, Spend Guardrails, and live Original-vs-Sent inspection—without putting raw provider keys inside dotfiles.

### Use Case 2: `$0` Private Repo Prototyping With 1-Click Menu Bar Switch
Keep `Claude Code` pinned in your menu bar set to **`Local ($0)`** (`Qwen4-35B-A3B`) while sketching early refactors, then flip the menu bar pill to **Boundless (`Claude`)** or **NEAR TEE** only when tackling a hard final architecture pass.

### Use Case 3: Giving Remote Cloud Agents Read-Only Context Without Giving Away Secrets
Issue a time-limited **`cloak-rmcp-…`** Remote MCP lease scoped strictly to `cloak_search_library` and `cloak_get_projects` so a cloud Hermes or Taskmarket collaborator reads project conventions without raw file system credentials.

## Try combining with…

- [Claude Code, Hermes 1.0 & Coding Agent Quickstart](/docs/cloak/claude-code) — copy working CLI snippets, run `curl` smoke tests, and wire Hermes or Yukon in 5 minutes.
- [Private Data Mask, Disclosure Firewall & Spend Guardrails](/docs/cloak/firewall) — inspect all 3 layers protecting every Cloak Incognito turn.
- [Secrets & SSH Broker (`nearai/op-broker`)](/docs/cloak/local/secrets-broker) — broker 1Password secrets and hostbound SSH sessions with biometric approval instead of storing `.env` keys on disk.
- [Projects](/docs/cloak/local/projects) — bind client-specific Private Words directly to specific Connected Apps.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Listen address & transport:** `http://127.0.0.1:8742` (configurable in **Settings → Developer**; `acceptLocalOnly = true`, CORS browser `Origin` headers rejected). Guest Pi microVM connects via `vsock:8742` to the identical host handler.
- **API surface:** Anthropic Messages (`POST /v1/messages`, `?beta=true`, local `POST /v1/messages/count_tokens`), OpenAI Chat Completions (`GET /v1/models`, `POST /v1/chat/completions`), and Context/Domain MCP (`POST /v1/context/mcp`, `79` live MCP tools on `0.11.0` Beta across 5 context tools + 9 `app_platform::DOMAIN_REGISTRY` domains: `taskmarket`, `science`, `notebooks`, `local_ai`, `imd`, `arkhai`, `pearl`, `regents`, `malibu`; `stdio` bridge via `cloak mcp-bridge`). `POST /v1/responses` returns `HTTP 404`.
- **Auth & hashing:** Per-app bearer keys `cloak-<64 hex>` (`x-api-key` or `Authorization: Bearer`); stored SHA-256 hashed on disk.
- **Tool detector (`14` tools):** `claudeCode`, `antigravity`, `opencode`, `goose`, `grokBuild` (Cursor compat), `codex`, `pi`, `primeAgent`, `fx`, `hermes`, `aider`, `cline`, `continue`, `zed`.
- **Limits:** `8 MiB` body (`413 request_too_large`), `4,096` messages max, `8 MiB` rewritten transcript max, `256`-byte model ID cap, buffered SSE (`stream: true` waits for full atomic placeholder restore & `SpendLedger` accounting before streaming chunks).
- **4-state status:** Active across macOS, Windows, and Linux in `0.11.0` Beta (`origin/beta` adds full `79`-tool `app_platform::DOMAIN_REGISTRY` + Unified Proposals inbox).

</details>
