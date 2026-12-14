> **Updated for Cloak {{cloak_docs_release}} Beta (Mac Stable: 0.10.10)**

Alongside [Darkbloom](/docs/cloak/work/darkbloom), [Taskmarket](/docs/cloak/work/taskmarket), [Antseed Colony](/docs/cloak/work/antseed), [Bio & Molecule](/docs/cloak/work/bio-molecule), and [Yukon Research Workbench](/docs/cloak/work/yukon), Cloak `0.11.0` Beta adds four specialized **Work** surfaces—**Arkhai SCM / Alkahest**, **IMD**, **POIDH**, and **Malibu**—each shipping with explicit offline boundaries and honest execution disclosures.

## 1. Arkhai SCM & Alkahest (`Work → Arkhai SCM`)

- **Local GPU Quote Planner (`Mac 0.11.0 Beta`, `Windows/Linux 0.11.0-beta.1`):** Compare up to three manually supplied GPU rental quotes (`1–9,999` hours, `1–999` A100/H100/H200/B200 GPUs, `4,096`-byte bound) with UTC expiry checks, gross revenue estimation (**Sell**), and unsent Local Chat briefs (**Agents & activity**) that strip seller references. Drafts stay local by project and privacy mode.
- **Alkahest Escrow Cockpit & 5 MCP Tools (`0.11.0` Beta `origin/beta`):** Adds the Alkahest escrow cockpit, 5 scoped local MCP tools (`cloak_arkhai_*`), cross-Cloak fabric navigation, and pagination/validation hardening—while keeping signing and fund movement strictly behind explicit human review.

## 2. IMD (`Work → IMD`)

- **Public Worker, Job & Goal Inspector (`Mac 0.11.0 Beta`):** Reads `api.imd.fun` in **All modes** with **Strict Offline Session** off (direct HTTPS or waiting for Tor when required), comparing refreshed status snapshots against previous results, flagging stale snapshots (`Last known`), honoring `429` wait timers, and preparing unsent **Draft in Chat** status summaries that omit remote text and identifiers. Looking up a worker seat or public address discloses that identifier to `api.imd.fun`; there is no device pairing, account link, job execution, or payment.
- **MCP Tools, Offline Disk Cache & Deliverable Quarantine (`0.11.0` Beta `origin/beta`):** Adds shared `cloak-core::imd`, `cloak_imd_*` MCP tools, offline disk caching, and deliverable quarantine protections.

## 3. POIDH (`Work → POIDH`)

- **Proof Bounty Browser & Comparison (`Mac 0.11.0 Beta`):** Reads `poidh.xyz` on explicit request in **All modes** with **Strict Offline Session** off across Ethereum, Base, and Arbitrum, letting you pin one listing, compare requirements against another, and click **Open unsent brief in Chat** to prepare a local checklist.
- **Honest boundary:** Looking up a record discloses its ID to `poidh.xyz`. Listings and amounts come from the public index; Cloak performs **no** chain confirmation, media upload, or proof submission.

## 4. Malibu (`Work → Malibu` & `Cloud → Malibu`)

> **Mandatory pre-beta credits disclosure (`MalibuContract.swift`):**
> **Pre-beta credits only; USDC payouts are not live. Do not expect guaranteed yield or cashout. No ROI or projected-earnings claims.**

- **What it does (`0.11.0` Beta `origin/beta`):** Combines a **Malibu Work** host workbench (built on generic **`WorkHostPrimitives`** with owner-only directories, socket/secret/repair hardening, and `cloak_malibu_*` read-only MCP descriptors) with an **OpenAI-compatible Cloud/Chat** integration behind Cloak's Security Profiles, **Strict Offline Session**, MCP routing guards, and zero unapproved command execution.
- **Honest status:** Malibu host participation accrues **pre-beta credits only**; USDC payouts are not live, and Cloak never projects earnings or ROI.

## Try combining with…

- [Taskmarket: Request & Earn](/docs/cloak/work/taskmarket) — isolated Local Chat drafts, preflight checks, and vault-sealed USDC bounties.
- [Darkbloom: Earn When Idle](/docs/cloak/work/darkbloom) — `0%` Cloak cut idle Apple Silicon serving on macOS 27+.
- [Antseed Colony](/docs/cloak/work/antseed) — compare Antscan Network offers and coordinate Use, Colony, and Serve.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Code paths:** Arkhai (`ArkhaiDraft.swift`, `windows/src/lib/arkhai.ts`, `cloak_arkhai_*`), IMD (`IMDClient.swift`, `IMDStore.swift`, `core/crates/cloak-core/src/imd.rs`, `cloak_imd_*`), POIDH (`PoidhWorkspaceView.swift`), Malibu (`MalibuContract.swift`, `MalibuWorkspaceView.swift`, `WorkHostPrimitives`, `cloak_malibu_*` — all live on `origin/beta`).
- **Mandatory honesty notices:**
  - Malibu: `"Pre-beta credits only; USDC payouts are not live. Do not expect guaranteed yield or cashout."`
  - POIDH: Read-only index lookup + unsent local brief; no chain confirmation, media upload, or proof submission.
  - IMD: Read-only `api.imd.fun` inspection; no device pairing, account link, job execution, or payment.
  - Arkhai SCM: Local quote comparison on `0.11.0-beta.1` (Mac/Win/Linux); Alkahest escrow cockpit & 5 MCP tools on macOS-first `0.11.0` Beta track.
- **Profile gate:** All remote lookups require `All modes` with `Strict Offline Session` off; blocked fail-closed in `Local only`, `Anon only`, and offline sessions.

</details>
