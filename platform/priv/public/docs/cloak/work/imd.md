> **Updated for Cloak {{cloak_docs_release}} (Mac Beta · 0.11.1 Mac Stable & Win/Linux Beta)**

**IMD** (**Work → IMD**) lets you draft public AI briefs safely offline, check them against your private files before anything leaves your computer, and monitor public worker seats and jobs on `api.imd.fun` with zero wallet keys or local RAM overhead.

> **Availability & Honest Scope:**
> - **macOS:** Public `api.imd.fun` inspection, offline disclosure checks, confirmed browser handoff (`explorer.imd.fun ↗`), cached offline snapshots, and 6 read/draft `cloak_imd_*` MCP tools.
> - **Windows & Linux:** Shared Rust core (`core/crates/cloak-core/src/imd/`, including local deliverable quarantine for future downloads) compiles cross-platform; desktop UI and in-app paid checkout are planned next.
> - **No Local Worker Hosting:** Local IMD worker hosting remains disabled until upstream clears its `UNLICENSED` license status.
> - **Public Identifier Boundary:** Clicking **Inspect** or **View** sends that public seat number, address, or job ID to `api.imd.fun`. Cloak does not verify ownership, admission, runtime access, or payment on public reads.

## How IMD Works in Cloak

### 1. Draft a public AI brief without leaking private notes (`Work → IMD → Request`)

Choose an output type (**Sourced report**, **Website**, or **Bounded research goal (research-only)**), write your brief offline, and click **Run Disclosure Check**.

Cloak scans your draft locally against:
- API keys, tokens, emails, and local file paths
- Private terms and verbatim overlap with `USER.md`, `MEMORY.md`, active project notes, and approved Library folders

If anything sensitive matches, Cloak stops the handoff before a single byte leaves your computer (`Nothing has been sent to api.imd.fun or signed.`). Once your draft is clean, **Open on explorer.imd.fun ↗** asks for explicit link confirmation before opening your browser.

### 2. Give coding agents read & draft tools with zero keys (`cloak_imd_*` MCP)

Six narrow MCP tools let local coding agents follow swarm progress without holding credentials or spending money:
- **Read tools (`ReadProjects`):** `cloak_imd_status`, `cloak_imd_list_workers`, `cloak_imd_get_worker`, `cloak_imd_list_activity`, `cloak_imd_get_work_detail`
- **Draft tool (`WriteDrafts`):** `cloak_imd_draft_request`, which returns `403 disclosure_blocked` if a draft overlaps private local notes

Tools route over Tor when enabled and hold zero wallet, payment, or submission authority. Clicking **Draft in Chat** builds an unsent status summary strictly from structured status labels, counts, and timestamps so untrusted remote descriptions cannot steer your local models.

### 3. Monitor remote workers and saved snapshots (`Workers`, `Activity` & `Wallet & Settings`)

- **Workers:** Enter a seat number (such as `#17`) or public `0x` address and click **Inspect**.
- **Activity:** Enter a job ID or a public `explorer.imd.fun` job/goal link and click **View**.
- **Diff & Offline Replay:** Click **Refresh** to compare the latest status against **Previously** (with **Retry** if a fetch drops). Saved snapshots in `<data_dir>/imd/cache.json` remain readable even under **Local only** or **Strict Offline Session**.

## Network & Transport Rules

- Public lookups require **All modes** with **Strict Offline Session** off and connect strictly to `https://api.imd.fun` (over Tor or direct HTTPS, redirects disabled, `4 MiB` response cap).
- Switching to **Local only**, **Anon only**, or turning on **Strict Offline Session** immediately stops live lookups while preserving read access to cached offline snapshots.

## Try combining with…

- [Arkhai SCM](/docs/cloak/work/arkhai) — compare GPU rental quotes and verify delivered hardware in local simulation.
- [POIDH](/docs/cloak/work/poidh) — verify proof bounties on chain and strip metadata from proof files locally.
- [Malibu](/docs/cloak/work/malibu) — use Apple Silicon cloud inference or manage a verified local Malibu host.
- [Private Data Mask & Guardrails](/docs/cloak/firewall) — configure private terms and Library protections shared across IMD and Cloud AI.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Code paths:** `core/crates/cloak-core/src/imd/{mod,models,client,mcp}.rs`, `app/Sources/RegentsCloak/LocalWork/{IMDModels,IMDStore,IMDWorkspaceView}.swift`.
- **MCP tools (`imd` domain):** `cloak_imd_status`, `cloak_imd_list_workers`, `cloak_imd_get_worker`, `cloak_imd_list_activity`, `cloak_imd_get_work_detail`, `cloak_imd_draft_request` (returns `403 disclosure_blocked` on private-note overlap).
- **Network & storage bounds:** Fixed endpoint `https://api.imd.fun`, redirects disabled, `4 MiB` response limit, local cache at `<data_dir>/imd/cache.json`. Rust core `quarantine_deliverable_bytes` is prepared for future paid downloads. No paid in-app checkout, no owner-control app link, and no local worker hosting (`UNLICENSED` upstream). Requires `All modes` with `Strict Offline Session` off for live fetches.

</details>
