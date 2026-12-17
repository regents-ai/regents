> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

**IMD** (**Work → IMD**) lets you draft public AI briefs safely offline, check them against your private files before anything leaves your computer, run **Phase 2C/2D paid checkout** through a dedicated isolated **`WalletKind::Imd`** wallet with bounded Permit2 approvals and `clear_sign` previews, and browse workers and activity smoothly with **native virtualized scrolling** (zero pagination footers).

> **Availability & Honest Scope (`0.11.5` Stable):**
> - **macOS (`0.11.5-1517` Stable & Beta):** Public `api.imd.fun` inspection, offline disclosure checks, confirmed browser handoff (`explorer.imd.fun ↗`), cached offline snapshots, **Phase 2C/2D paid checkout** (`WalletKind::Imd` included in encrypted `.cloakvault v1` backups, `clear_sign`, bounded Permit2 approve/revoke with post-auth policy re-checks, quote expiry guards, and order reconciliation), native virtualized `LazyVStack` scrolling, unified human/agent action graph, and **8 local-only `cloak_imd_*` MCP tools**.
> - **Windows & Linux:** Shared Rust core (`core/crates/cloak-core/src/imd/`, including local deliverable quarantine and MCP handlers) compiles cross-platform; desktop UI catches up in the next Windows/Linux build cut.
> - **No Local Worker Hosting:** Local IMD worker hosting remains disabled until upstream clears its `UNLICENSED` license status.
> - **Public Identifier Boundary:** Clicking **Inspect** or **View** sends that public seat number, address, or job ID to `api.imd.fun`. Cloak does not verify ownership, admission, runtime access, or payment on public reads.

## How IMD Works in Cloak

### 1. Draft a public AI brief without leaking private notes (`Work → IMD → Request`)

Choose an output type (**Sourced report**, **Website**, or **Bounded research goal (research-only)**), write your brief offline, and click **Run Disclosure Check**.

Cloak scans your draft locally against:
- API keys, tokens, emails, and local file paths
- Private terms and verbatim overlap with `USER.md`, `MEMORY.md`, active project notes, and approved Library folders

If anything sensitive matches, Cloak stops the handoff before a single byte leaves your computer (`Nothing has been sent to api.imd.fun or signed.`). Once your draft is clean, **Open on explorer.imd.fun ↗** asks for explicit link confirmation before opening your browser.

### 2. Give coding agents read, draft & proposal tools with zero key custody (`cloak_imd_*` MCP)

Eight narrow local-only MCP tools let coding agents follow swarm progress and stage paid requests without holding keys or spending unilaterally:
- **Read tools (`ReadProjects`):** `cloak_imd_status`, `cloak_imd_list_workers`, `cloak_imd_get_worker`, `cloak_imd_list_activity`, `cloak_imd_get_work_detail`
- **Draft & proposal tools (`WriteDrafts` / Personal Agent Home):** `cloak_imd_draft_request` (returns `403 disclosure_blocked` if a draft overlaps private local notes), `cloak_imd_propose_request` (stages a paid order proposal for owner Touch ID review & `clear_sign` checkout), and `cloak_imd_reconcile_order` (reconciles pending or interrupted paid orders safely without duplicate spend)

Tools route over Tor when enabled and never sign transactions or widen permissions on their own. Clicking **Draft in Chat** builds an unsent status summary strictly from structured status labels, counts, and timestamps so untrusted remote descriptions cannot steer your local models.

### 3. Paid checkout, dedicated `WalletKind::Imd`, and native virtualized browsing (`Workers`, `Activity` & `Wallet & Settings`)

- **Dedicated `WalletKind::Imd` Custody:** Isolated IMD wallet (one of 9 operating EVM wallets backed up cleanly inside encrypted `.cloakvault v1` files) with `clear_sign` previews, bounded Permit2 approve/revoke, quote-expiry checks, and post-auth Security Profile / Offline Session re-verification before broadcast.
- **Workers & Activity (Virtualized `LazyVStack`):** Browse large worker and activity feeds smoothly with native virtualized scrolling and zero pagination footers, or inspect any seat number (`#17`), public `0x` address, or `explorer.imd.fun` job/goal link directly.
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

- **Code paths (`0.11.5` Stable):** `core/crates/cloak-core/src/imd/{mod,models,client,mcp}.rs`, `WalletKind::Imd` (9 operating EVM wallets in `.cloakvault v1`), `clear_sign` + bounded Permit2 approve/revoke, `app/Sources/RegentsCloak/LocalWork/{IMDModels,IMDStore,IMDWorkspaceView}.swift` (native virtualized `LazyVStack` scrolling, unified human/agent action graph).
- **MCP tools (`imd` domain, `remoteAllowedByDefault: false`):** `cloak_imd_status`, `cloak_imd_list_workers`, `cloak_imd_get_worker`, `cloak_imd_list_activity`, `cloak_imd_get_work_detail`, `cloak_imd_draft_request` (`403 disclosure_blocked` on private-note overlap), `cloak_imd_propose_request`, and `cloak_imd_reconcile_order`.
- **Network & storage bounds:** Fixed endpoint `https://api.imd.fun`, redirects disabled, `4 MiB` response limit, local cache at `<data_dir>/imd/cache.json`, deliverable quarantine (`quarantine_deliverable_bytes`), post-auth policy re-checks, and quote-expiry enforcement. No local worker hosting (`UNLICENSED` upstream). Requires `All modes` with `Strict Offline Session` off for live fetches.

</details>
