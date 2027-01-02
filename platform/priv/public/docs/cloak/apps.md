> **Cloak 0.11.x guide** · [Mac {{cloak_docs_release}}](/docs/cloak#mac-beta)

**Mac beta.** Start with one app. During setup, choose **Connect Agents**. Later, open **Apps → Coding Agents** and choose **Add MCP** for the tool you want. Review the connection before adding it. This adds Cloak tools without switching the coding agent’s model. Restart the coding tool if needed. For Antigravity, run `agy mcp list` to check that Cloak appears.

**Mac beta 9.** A connected agent can search for Cloak tools in English or Spanish and check which actions require approval. Finding a tool does not grant permission to use it.

**Agent Firewall in Mac beta 8 and later.** Open **Apps → Agent Firewall** and choose a connection.

- **Keep tool results local** starts on for new connections. Existing settings stay the same. If a conversation contains a tool result, even from an earlier turn, continue with a local model or start a new chat before using a cloud model. Text you paste yourself counts as a message.
- **Text replies only** blocks structured tool calls for that connection. Cloak also checks whether the app offered each requested tool. In **Live Activity**, **Reply blocked** means the model received the request but Cloak withheld its tool calls. The provider may charge for the request. Codex stops retrying requests blocked by these rules.

**Follow a request**

- In **Apps → Live Activity**, filter by permission or status to find a request. In **Routing**, a blocked request appears once. Open its receipt to compare the full request ID. Use **Back** to return to the list.
- In **Apps → Apps & Rules**, enter a sample term such as “Orchard” in **Private words**. Choose **Preview** to check the term alone or add a sample message first. Review the whole example, including the last words. The preview stays on your Mac.
- For a request from Quill, [open Team in Chat](/docs/cloak/chat#follow-a-request-in-team) to review it or reply to the agent.
- If another app uses the same port, free the port or choose a different one. Click **Retry** and look for **Listening**.
- Restoring a saved connection in **Local → Offline Packs → Backup & Restore** leaves it paused. Resume only the apps you want to use.
- Check the app’s permissions and spending limit. To keep work on the Mac, choose a local model for the task. Approve the provider and model before using Cloud.
- Follow each worker in Chat. In **Quill → Agents**, review requests or stop one worker. A second opinion gets a separate question without your tools or project files.
- In **Apps**, pause just that app or remove its tools-only connection to revoke its key. After a port change, use the address shown in Apps.
- In **MCP Hub**, preview the servers and protected fields before importing. If the Connected Apps port changes, check the updated Codex profile before running its setup command.
- For a Regents skill edit, use `cloak_regents_skill_check` to review changes and check for sensitive text before requesting a paid evaluation.
- To let an app see a Base address or draft a USDC payment for 24 hours, open **Cloud → Wallets → Agents → Grant access**. Choose the app, account and permission. Review drafts in **Proposals** or revoke access in **Permissions**. Only you can approve a payment.

**Cloak Incognito** lets a coding assistant use a local model or a cloud provider through `http://127.0.0.1:8742`. It accepts local clients only. An assistant can still contact other services outside Cloak's inference proxy.

In the Mac beta, review a local agent’s proposed edits in Chat. Open **Work → Visa CLI** to inspect budgets and purchase proposals.

## Connect one tool first

1. Choose a model for the client in **Apps**. Start with a local model and check its connection settings. See the [Claude Code walkthrough](/docs/cloak/claude-code) for a worked example.
2. Send a harmless prompt such as “Reply with the word ready.” Check the route in Cloak before opening a private project. If you don’t see the request, check the client’s endpoint.
3. Decide separately what the client can read. Check its own folder permissions and any grants to `/v1/context/mcp`. A request routed through Cloak can contain text the client already read.
4. Ask for a proposed change. Compare the changes with the current file before applying them. Connecting a model gives the client no wallet authority. Review publishing, signing or spending separately.

For cloud routes, check fallback providers and spending limits. An interrupted response may still cost money. [Review how provider access works](/docs/cloak/cloud).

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

## Manage shared project context in Agent Home

Most people already switch between coding tools—Claude Code to plan a change, Codex to write tests, and a local model or Hermes to review. Without a shared local workspace, handing work from one tool to another means copy-pasting markdown files, risking leaked `.env` secrets, or handing repo context to a cloud memory service.

**Personal Agent Home** (**Apps → Agent Home** on macOS `0.11.0-1188` Beta, plus `cloak home` CLI and backend live on macOS, Windows, and Linux `0.11.0-beta.1`; dedicated Windows/Linux GUI tab planned next) gives all of your local agents one owner-controlled home on your machine:

### 1. Hand off work between agents offline, with zero copy-paste
1. **Create a Project Context Pack once:** Select **New Pack…** in **Apps → Agent Home** to define approved local folders, an optional handoff output folder (confined inside approved folders), private terms to flag, and shared local notes.
2. **Agents read context and rehearse a handoff:** Over `http://127.0.0.1:8742/v1/context/mcp`, an agent reads the pack (`cloak_pack_get`, `cloak_pack_list_handoffs`) and proposes a handoff (`cloak_pack_rehearse_handoff`) without overwriting workspace files.
3. **You review exact bytes and approve:** Cloak scans the draft locally for credentials and private terms, saves an owner-only (`0600`) staged copy bound to its SHA-256 digest, and adds a plain-English card to **Proposals Inbox**. Select **Review…** → **Approve & Save (0600)** (or run `cloak home approve`) to write a non-overwriting file and record an Ed25519-signed receipt.
4. **The next agent receives verified truth:** When Codex or another harness reads the handoff, Cloak re-verifies its SHA-256 hash without following symlinks and scans again for secrets—even completely offline in **Local only** mode.

### 2. Review proposed changes
- **Unified Cross-App Agent Proposals Inbox & Sphere Galleries:** Pending actions across Personal Agent Home, Taskmarket, Notebooks (`Wallet Signing: Forbidden (Proposals Only)`), Bio & Molecule, Arkhai SCM, Yukon, and Malibu land in one review queue (`UnifiedAgentProposalsStore`). Agents can never approve their own proposals, and descriptor-driven **Sphere Galleries** span Cloud, Private, Work, and **Regents** (`⌘⌥7` / `Ctrl+Alt+7`).
- **Instant stale-proofing on posture change (`PolicyEpoch`) & Cloak Agent v1 (`0.11.5`):** Every rehearsed proposal and **Cloak Agent v1** (`cloak-agent`) workspace operation binds to the live `PolicyEpochStore::observe` posture and monotonic `(generation, revision)` snapshot order (`50` TLA+ models / `233` configs), paired with durable `OperationLedger` reconciliation and native `llama-worker` structured tool calling across all 10/10 built-in `.llama` models. Tighten **Allowed connections**, pause apps, or turn on **Offline Session**, and older pending proposals immediately turn **Stale** and refuse to run until rehearsed again. Remote MCP Bridge is blocked under **Anon only**, **Local only**, and **Strict Offline Session**, `cloak mcp-bridge` validates explicit `--config` paths before falling back to defaults, and `cloak_pack_rehearse_handoff` stays strictly local-only.
- **Durable jobs and verifiable receipts:** Long-running agent jobs survive restarts without silently resuming after a posture change, and completed actions leave local Ed25519-signed receipts inspectable in **Durable Jobs & Signed Receipts** or via `cloak home receipts`.
- **Local Context & Domain MCP (`POST /v1/context/mcp`, `79`+ live MCP tools):** Exposes the 5 opt-in workspace context tools (`cloak_get_profile`, `cloak_search_library`, `cloak_get_memory`, `cloak_get_projects`, `cloak_write_draft`) plus descriptor-driven domain tools across `app_platform::DOMAIN_REGISTRY` (`taskmarket`, `science`, `notebooks`, `local_ai`, `imd`, `arkhai`, `pearl`, `regents`, `malibu`, plus `yukon`, `agent_home`, and `poidh`), enforcing `PolicyEpoch` and `offlineSessionEnforced` automatically (blocking disallowed requests before execution).
- **Hermes 1.0 Integration, Continue YAML & Remote MCP Bridge:** Auto-syncs portable memory (`USER.md` / `MEMORY.md`), verifies active macOS Hermes model routing (`Model not routed` when disconnected), preserves YAML sequence indentation for Continue MCP configs, runs `$0` local context compaction, checks prompts with the **Cloud Migration Audit**, accepts `cloak`, `regents-cloak`, and `cloak-incognito` aliases, and mints expiring **`cloak-rmcp-…`** scoped leases with `domain_grants` (strictly disabled in `Local only`, `Anon only`, or `Strict Offline Session`).
- **Yukon Research Workbench & Compete on Yukon:** Inspect local `labinius.fast` repos offline with Privacy Shield pre-flight ([Yukon Research Workbench](/docs/cloak/work/yukon)) and route solver runs through `http://127.0.0.1:8742` with live `Door.requests` attribution.

## Shielded Grant Ledger (`SM-1`–`SM-7`)

When apps or autonomous agents execute paid actions or shielded grants, `ShieldedGrantLedger` enforces durable spend accounting that halts on any storage or limit violation:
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
- **Agent Home CLI & staged draft invariants (`cloak home`):** `cloak home status | packs | proposals [--all-domains] | draft <id> | approve <id> --proposal-hash <hash> --epoch <n> | deny <id> | jobs | receipts`. `cloak_pack_rehearse_handoff` stays local-only (`remote_propose_safe: false`); `approve_staged_handoff_proposal` enforces Owner-only approval, live `PolicyEpoch` + `postureHash` + `pack_sha256` match, non-overwriting `0600` file write, and Ed25519 receipt sealing.
- **4-state status:** Active across macOS, Windows, and Linux in `0.11.0` Beta (`origin/beta` adds full `79`+-tool `app_platform::DOMAIN_REGISTRY` + Unified Proposals inbox; macOS ships the native **Apps → Agent Home** GUI tab while Windows/Linux ship the Rust engine, `cloak home` CLI, and `agent_home_action` backend command).

</details>
