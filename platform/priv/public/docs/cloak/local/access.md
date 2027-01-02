> **Cloak 0.11.x guide** · [Mac {{cloak_docs_release}}](/docs/cloak#mac-beta)

**Mac beta.** In **Local Access**, choose whether local answers can use Calendar, Reminders or Contacts. Your Mac may also ask permission for each source.

Start with the smallest folder that contains the material you need. In **Local → Offline Packs → Local Access**, approve the folder for a local chat. Check the active [project](/docs/cloak/local/projects) before searching.

**Mac beta 10** can index several files at once. Wait for indexing to finish before checking whether a file is missing from the results.

In Mac beta 4 build 2682 and later, search within a Chinese or Japanese sentence without adding spaces. For example, search for **更新日** to find **契約更新日** in a Japanese agreement. Cloak updates the search index on first use.

## Find the actual source

Suppose your supplier agreement has changed. Search for **renewal**, **notice** and **termination** in **Local → Files**. Open the relevant passage and check the filename, date and surrounding paragraph. A later amendment can change the answer.

- **No matches?** Wait for indexing to finish. Check the project’s folder list and whether you can select text in the PDF. A scanned page may need text recognition.
- **A file changed?** Search again and reopen the passage before relying on an earlier answer.
- **Want a consistent format?** Save a preference such as “Quote the source, then list unanswered questions” in **AI Profile**. Keep the contract itself in the approved folder.

Local Access supplies context to local chat. Copying a passage to a provider or granting a [connected app](/docs/cloak/apps) access through Context MCP is a separate sharing decision.

## What You Can Enable Under Local Access

Open **Local → Files** (for hybrid search & cited recipes), **Local → Inbox & Profile** (for triage, AI Profile & Memory), and **Local → Offline Packs → Local Access** to configure each opt-in layer independently:

### 1. Library Folders & Hybrid Local RAG Citations

**Mac preview.** Choose **Open Library…** in Local Access to search your approved folders. If you add or remove folders during indexing, wait for the progress indicator to finish. The final count reflects your latest selection.

Add local folders containing source code, Markdown notes, research PDFs, spreadsheets, or downloaded **Offline Packs** (`DevDocs`, `Kiwix`, `CourtListener`):
- **Hybrid BM25 + Local Search (`LocalFolderRAGIndex`):** Cloak indexes text, code, and PDFs strictly on-device inside an owner-only SQLite database excluded from Spotlight and Time Machine.
- **Safety Exclusions Built In:** Hidden files (`.git`, `.env`) and private key files are **always skipped** automatically during indexing.
- **Project Scoping:** When a [Saved Project Profile](/docs/cloak/local/projects) is active, **Files & Search** and **Local Chat** use only that project's approved folders rather than exposing unrelated client work.
- **Cited Answers & Recipes:** Ask questions inside **Files & Search** or **Recipes** to receive inline file/chunk citations (`RagCitationDto`) and run side-by-side local model comparisons without touching the cloud.

### 2. Portable AI Profile (`AI Profile`)
Instead of starting from scratch with every new local chat or locking your preferences inside ChatGPT or Claude's cloud memory:
- **Import ChatGPT / Claude Exports Offline:** Import exported ChatGPT or Claude conversation archives locally on your machine. Cloak (optionally using on-device Apple Foundation Models on macOS) extracts candidate preferences, writing habits, tech stacks, and facts into a **review queue**—nothing enters your active profile until you explicitly approve it.
- **Version History (`KnowledgeSnapshotCoordinator`):** Every profile edit, import, or project update takes a local snapshot so you can roll back cleanly at any time.
- **Zero Cloud Sync:** Approved items feed **Local AI** only (unless you explicitly inspect or approve a **Context MCP** scope grant).

### 3. Local Memory (`USER.md` & `MEMORY.md` + Optional Hermes Sync)
Cloak saves **About You** in `USER.md` and **Notes** in `MEMORY.md`. It limits file access to your Mac account and keeps its Memory folder out of Spotlight.

**Time Machine can back up these files.** The Mac 0.10.8 labels in Local Access and Memory & Projects incorrectly say the files are excluded. Your Mac’s backup settings determine what gets copied. If you use Hermes sync, check the backup settings for the Hermes copies too.

- Edit them directly inside **Local → Inbox & Profile → Memory & Projects** or **Local Access**.
- In the Mac preview, you can start typing while Memory loads. If you restore a checkpoint with unsaved changes, Cloak keeps the fields you edited. Review them before choosing **Save Memory**.
- Toggle **Hermes sync** (`localSyncHermesMemory`) to mirror `USER.md` and `MEMORY.md` with `~/.hermes/memories` so your local Hermes 1.0 agent and Cloak Local Chat share accurate local memory without repeating yourself.

### 4. Private Inbox

**Mac preview.** If the note reached Memory but the Inbox did not update, choose **Retry Inbox Update**. Cloak updates the Inbox without adding the note again. A separate warning tells you if a snapshot failed.

**Private Inbox** aggregates pending workspace items—imported digests, extracted tasks, voice follow-ups, and profile suggestions—so you can triage, edit, or turn an item into a fresh Local Chat thread with one click.

### 5. Hardware Info, Apple Foundation Models & macOS Personal Data
- **Mac / PC Info:** Opt-in date, time, timezone, chip, RAM, OS version, and free disk space—**never** serial numbers, usernames, or IP/MAC addresses.
- **Apple Foundation Models (macOS 26+):** Optional system-provided on-device model assist for **Files**, **AI Profile** extraction, and **Recipes**, with live availability status inside **Local → Offline Packs → Summary**.
- **Calendar, Reminders & Contacts (macOS only):** Opt-in macOS TCC-gated connectors (`EventKit` / `Contacts`). Calendar reads events for the next **7 days**; Reminders reads open items; Contacts resolves only a person explicitly named in a Local Chat message—**never** dumping your whole address book into context.

## Permission Center & Floating Glass Permission HUD

When an external coding agent (`Claude Code`, `Hermes`, `Codex`, `Prime Agent`, `Remote MCP`) requests read/write access via Cloak's **Context MCP** (`POST /v1/context/mcp`, 18 total tools across 5 Context tools + 13 `cloak_tm_*` Taskmarket tools) rather than using raw files directly:

1. Requests arrive inside **Connected Apps → Permissions** (**Personal Permission Center**) and pop Cloak's **Floating Glass Permission HUD** (`PermissionPromptHUD` / Windows & Linux HUD).
2. You see the exact requesting app/remote token, requested tool (`cloak_get_profile`, `cloak_search_library`, `cloak_get_memory`, `cloak_get_projects`, `cloak_write_draft`, or Taskmarket actions), and proposed scope/budget.
3. Approve **Once**, **Allow for Project**, or **Deny**, backed by **Shielded Grant Ledger** (`McpFirewallAndBudgetGrants.tla`: batch/split-frame inspection, secret scrub before injection scan, and exhausted budgets that never fail open).

> **Windows & Linux Note:** Windows and Linux include full **Library Folders & Hybrid RAG**, **Portable AI Profile**, **Memory (`USER.md`/`MEMORY.md`)**, **Hermes Memory Sync**, **Private Inbox**, **Permission Center**, and the **Floating Permission HUD** (`MultiWindowHudAndHibernation.tla`). **Apple Foundation Models** and **Calendar / Reminders / Contacts** personal data connectors are **macOS only**.

## Use Cases

### Use Case 1: Zero-Upload PDF Research Across 500 Internal Reports
Drop an internal architecture or medical research folder into **Local Access → Folders**. Cloak skips dotfiles and key material, indexes the PDFs locally, and lets you ask cross-document questions in **Files & Search** with clickable citations—while keeping **`Local only`** active so nothing leaves your computer.

### Use Case 2: Migrating Away From ChatGPT Memory Without Losing Context
Export your ChatGPT data zip, import it into **AI Profile** offline, approve only the coding and formatting preferences you want to keep, and enable **Portable AI Profile** in Local Access. Every future local model (`Inkling 2 Mini`, `Qwen4-35B-A3B`) inherits your working style immediately.

### Use Case 3: Permissioned Context Sharing With Claude Code or Remote Hermes
Keep your tax and health folders unshared while letting a paired **Hermes** or **Cloud Codex** agent query your clean engineering notes via **Context MCP**. When the agent calls `cloak_search_library`, the **Permission HUD** asks for approval and **Private Data Mask** scrubs any secrets before MCP responses cross the wire.

## Try combining with…

- [Projects](/docs/cloak/local/projects) — isolate folders and Private Words per client or repo.
- [Voice Notes](/docs/cloak/local/voice-notes) — turn offline meeting transcripts into searchable local knowledge.
- [Offline Data & Backups](/docs/cloak/local/offline-data) — link DevDocs or Kiwix directly into your Local Library folders.
- [Connected Apps & Cloak Incognito](/docs/cloak/apps) — manage which external coding tools can call Context MCP and inspect every permission grant.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Context MCP endpoint (`cloak-door/src/context_api.rs`):** Exposed over `http://127.0.0.1:8742/v1/context/mcp` (or `cloak-rmcp-…` remote lease tunnel).
  - Context tools (`5`): `cloak_get_profile`, `cloak_search_library`, `cloak_get_memory`, `cloak_get_projects`, `cloak_write_draft`.
  - Taskmarket MCP tools (`13`): `cloak_tm_*` tool family gated via Taskmarket supervision & Permission Center.
- **Formal & containment guarantees (`McpFirewallAndBudgetGrants.tla`, `McpFirewallAndBudgetGrants.cfg`):**
  - `NoBatchOrSplitFrameBypass`: JSON-RPC batching and split frames are inspected atomically before dispatch.
  - `SecretScrubNeverSkipsInjectionScan`: Secret scrubbing and prompt-injection checks always compose without short-circuiting.
  - `ExhaustedBudgetNeverFailsOpen`: Exhausted grants/budgets always reject.
- **Security boundary (`LocalContext.swift` / `LocalAccessPane.swift`):**
  - Local RAG skips hidden files (`.` prefix) and private key extensions/patterns automatically.
  - Approved folders, Portable AI Profile, `USER.md`/`MEMORY.md`, Mac info, and macOS Calendar (7-day window)/Reminders/Contacts inject exclusively into `DoorRoute.local` native Local Chat—zero injection into cloud Chat or `/v1/chat/completions` / `/v1/messages` proxy requests.
- **4-state status:** All Local RAG, AI Profile, `USER.md`/`MEMORY.md`, Private Inbox, Permission Center, and Context MCP features are active in `0.10.6` across macOS, Windows, and Linux; `Apple Foundation Models`, `Calendar`, `Reminders`, and `Contacts` are macOS only.

</details>
