> **Cloak 0.11.x guide** · [Mac {{cloak_docs_release}}](/docs/cloak#mac-beta)

**Mac beta.** Start an Agent task on a copy of a file. In **Quill → Agents → Agent controls**, choose **Pause** and wait for the task to pause. Use **Step Once** to let it continue one step, **Redirect** to change the instructions or **Stop** to end it. Review the proposed edit in the original chat before saving.

**Projects** (**Local → Inbox & Profile → Memory & Projects** and **Settings / Projects**) keeps each client engagement, codebase, or research topic cleanly isolated. Activating a Project switches three things across Cloak at once: which local **folders** are searchable, which **Private Words** Cloak's firewall masks before cloud sends, and which **preferred route & model override** Connected Apps (Cloak Incognito) uses.

> **How Projects links Local AI, Cloak Incognito, and Cloud AI:** Most privacy slip-ups happen when you switch from Repo A to Client B and forget to swap context or redaction lists. In Cloak, picking an active **Project** updates [Local Access](/docs/cloak/local/access) folder scoping inside **Local Chat**, merges that project's **Private Words** directly into **Private Data Mask** across **Chat** and **Cloak Incognito**, and can even pin a dedicated Connected Apps rail (such as forcing Client B strictly onto **`Local ($0)`** while Client A uses **NEAR AI TEE**)—all in one switch.

## What Each Project Controls

Click **`+` (New Project)** to open the **Project Editor** (`ProjectProfileEditorSheet`) and configure five clean fields:

1. **Project Name:** Clear identifier (for example, `Acme Client Audit` or `Lattice Kernel Research`).
2. **Preferred Route (`RoutePreference`):** Keep your global default or bind this project to a specific rail (`Local ($0)`, `NEAR AI TEE`, `Anon Inference / zkAPI`, or your selected Cloud provider).
3. **Connected Apps Model Override (`doorModelOverride`):** Optionally pin a specific model ID whenever **Connected Apps (`127.0.0.1:8742`)** serves this project—or leave blank for `Auto`.
4. **Private Words (`privateTerms`):** Comma- or line-separated confidential terms—codenames, internal hostnames, client names, domains, or repository slugs (for example, `Acme Corp, cedar-relay, alice.eth`). While the project is active, **Private Data Mask** replaces every match (case-insensitively) with in-memory placeholders before any cloud call leaves your machine, and restores them locally in readable replies.
5. **Approved Local Folders & Local Notes (`approvedFolders` & `localNotes`):** Folders readable **strictly by Local AI** while this project is active, plus bounded scratch notes (`<= ProjectProfile.localNotesLimit`) kept on your computer and out of cloud requests.

## How Switching & Deleting Projects Stays Safe

- **Explicit Active Radio Switch:** Select any saved project—or **No Project**—in **Projects** to swap active scope cleanly. When a project is active, **Local Access → Folders** clearly displays `Project: <name>` so you always know which folder set Local Chat and Library RAG are searching.
- **Per-App Project Binding in Cloak Incognito:** Inside **Apps → Rules…**, you can also bind a specific **Connected App** (like `Claude Code` or `OpenCode`) to a Saved Project Profile so its API calls always inherit that project's **Private Words** even when your Chat UI is on another project.
- **Automatic Version Snapshots (`KnowledgeSnapshotCoordinator`):** Creating, editing, or deleting a Project records a local knowledge snapshot before and after the change.
- **Non-Destructive Delete:** Deleting a saved Project removes only the profile entry from Cloak—none of your disk files, repos, or past chats are deleted.

> **Windows & Linux Note:** Saved Project Profiles (`ProjectProfileInputDto`), approved folder scoping, per-project Private Words in Private Data Mask, and Cloak Incognito model/route overrides work identically on macOS, Windows, and Linux via `cloak-core`.

## Step-by-Step: Isolating a Client Codebase in 2 Minutes

1. Open **Local → Inbox & Profile → Memory & Projects** (or **Local → Projects**) and click **`+`** to create a new project named `Acme Security Audit`.
2. Add your local repo folder under **Folders** (`Add Folder…`). Only Local Chat can index/read it.
3. Add client entities under **Private Words**: `Acme Corp, internal-acme.net, project-helios`.
4. Set **Preferred route** to `NEAR TEE` (or `Local ($0)` for air-gapped work) and click **Create Project**.
5. Optionally open **Apps → Rules…** next to `Claude Code` and link `Acme Security Audit` as its Project Profile so every IDE edit automatically masks `Acme Corp`, `internal-acme.net`, and `project-helios` before anything hits the wire.

## Use Cases

### Use Case 1: Consulting Across Competing Clients Without Cross-Bleed
Create one Project per client (`Client Alpha`, `Client Beta`), each with its own local repository folders and **Private Words**. Switching projects scopes Client Alpha's folders strictly to Client Alpha's Local RAG answers, and masks configured Client Beta Private Words before proxied cloud inference requests leave `http://127.0.0.1:8742` (note that an external coding agent's own host shell commands and non-proxy network calls remain outside Cloak's inference proxy).

### Use Case 2: Zero-Setup Redaction for Pre-Launch Codenames
Standard regexes catch emails and API keys, not proprietary product names like `Project Quicksilver`. Adding `Project Quicksilver` to **Private Words** masks it cleanly to `[TERM_1]` across both Cloud Chat and Connected Apps (Cloak Incognito), rehydrating locally only in human-facing reply prose (never in raw shell/tool arguments).

### Use Case 3: Locking High-Sensitivity Repositories to Local Inference
Set a defense or medical repository's Project preferred route to **`Local ($0)`**. Whenever you work under that project, coding agent turns stay on-device with zero remote token transmission.

## Try combining with…

- [Private Data Mask, Disclosure Firewall & Spend Guardrails](/docs/cloak/firewall) — inspect masked placeholders and test your Project's Private Words safely.
- [Connected Apps & Cloak Incognito](/docs/cloak/apps) — attach a Saved Project Profile directly to `Claude Code`, `Codex`, or `Hermes` in per-app **Rules…**.
- [Local Access, Library & Permissions](/docs/cloak/local/access) — search project-scoped PDFs and codebases with hybrid citations.
- [Offline Data & Backups](/docs/cloak/local/offline-data) — back up your Project profiles and local knowledge safely into encrypted `.cloaklibrary` archives.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Models & persistence (`ProjectProfile`, `ProjectsPane.swift`, `ProjectProfileInputDto`):**
  - Fields: `id` (UUID), `name`, `approvedFolders` (`[String]`), `privateTerms` (`String`, comma/newline parsed), `route` (`keepCurrent` / specific `DoorRoute`), `doorModelOverride` (`String`), `localNotes` (clamped by `ProjectProfile.localNotesLimit`), `createdAt`, `updatedAt`.
- **Firewall integration (`cloak-core/src/privacy_shield.rs`, `CloakDoor`):** Active project `privateTerms` + any app-linked `project_id` terms merge into outbound **Private Data Mask** deterministic term masking. Placeholders rehydrate in human reply prose only, never inside `tool_calls` arguments.
- **RAG scoping (`LocalFolderRAGIndex`):** While `activeProjectProfile != nil`, `LocalChat` and `LibraryAnswersView` read `activeProjectProfile.approvedFolders` instead of the global `localApprovedFolders` list. Local folders and `localNotes` are never injected into cloud modes or Cloak Incognito.
- **Snapshots:** `KnowledgeSnapshotCoordinator.capture` snapshots state before and after create/edit/delete mutations.
- **4-state status:** Active in `0.10.6` across macOS, Windows, and Linux.

</details>
