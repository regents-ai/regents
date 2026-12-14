> **Updated for Cloak {{cloak_docs_release}} Beta (Mac Stable: 0.10.10)**

**Yukon Research Workbench** (**Work → Yukon** in Cloak `0.11.0` Beta) brings reproducible benchmark analysis, read-only local repository inspection, offline **Privacy Shield** secret scanning, and Cross-Cloak navigation directly into Regents Cloak—without ever auto-executing coding agents or spawning the `yukon` CLI in the background.

> **Strict non-execution & attribution honesty (`0.11.0` Beta):**
> - Cloak **never** spawns `yukon` CLI subprocesses automatically (even passive CLI status checks can trigger background transcript syncs), **never** auto-executes coding agents, and **never** submits code or spends funds automatically.
> - Whenever zero matching Cloak Incognito (`127.0.0.1:8742`) traffic has been observed for a session, Cloak explicitly reports **`Trace capture: Unknown`**, **`CLI telemetry: Unknown`**, and **`Actual solver model: Unknown`** rather than guessing.

## What Ships in Yukon Research Workbench (`origin/beta`)

1. **Receipt Provenance Timelines & Offline Pinned Receipts:** Inspect 3-step Yukon receipt provenance (`Submitted → Evaluated → Promoted / Rejected`), render progress charts (`YukonChartsView`), and keep an offline pinned receipt per track with `Last seen` and `Missing from results dated…` provenance.
2. **Read-Only Local Repo Inspection & Offline Privacy Shield Pre-Flight:** Inspect local `labinius.fast` checkouts (`solution-arm/` or `solution/`, capped at `<= 16 MiB` and `<= 4,096` entries using `O_NOFOLLOW` single-link `fstat`, rejecting symlinks, hard links, `.env*`, and `.git`) **without executing any code**. Displays upload byte-budget gauges, diff summaries, and offline **Privacy Shield** secret scan findings (never persisting raw secrets).
3. **Hypothesis Ledger & Unverified Local 5-Trial Timings:** Track hypotheses alongside local 5-trial `p50` timing runs tagged with macOS thermal and power honesty pills (explicitly marked as unverified local measurements distinct from official Yukon evaluation).
4. **Live `Door.requests` Attribution & Scrubbed Exports:** Observe live Cloak Incognito session traffic attribution when routing a solver through `http://127.0.0.1:8742`, export fail-closed Privacy Shield–scrubbed Discussion/Submission notes, copy a guarded Cloak Incognito launch command (never auto-run), and optionally install `regents-yukon/SKILL.md` only after exact byte-length (`6,946`) and SHA-256 verification.
5. **Cross-Cloak Stack Links:** Jump directly from Yukon to Local AI, Private Cloud, Private Funds (readiness-only), and Regents workspace—with all external Yukon/GitHub URLs gated by `ExternalBrowserConfirmSheet`.

## Try combining with…

- [Connected Apps & Cloak Incognito](/docs/cloak/apps) — route your coding agent through `127.0.0.1:8742` so Yukon Workbench can observe real model attribution and scrub secrets pre-send.
- [Cloak Benchmarks](/docs/cloak/local/benchmarks) — publish signed local `cloak-bench/1` inference throughput receipts to `/cloak/benchmarks`.
- [Bio & Molecule](/docs/cloak/work/bio-molecule) — pair local research notebooks with Yukon hypothesis tracking.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Code paths (`origin/beta` `d3806043`):** `core/crates/cloak-core/src/{work_http,yukon}.rs`, `core/crates/cloak-ffi/src/dispatch.rs`, `app/Sources/CloakChat/{YukonModels,YukonStore,YukonCandidate,YukonRunner}.swift`, `app/Sources/RegentsCloak/LocalWork/{YukonView,YukonChartsView,YukonWorkbenchSections}.swift`.
- **Hard invariants:** Zero `yukon` subprocess spawning; zero auto-execution/auto-submission; `O_NOFOLLOW` single-link `fstat` with `<= 16 MiB` / `<= 4,096` entry bounds rejecting symlinks, hard links, `.env*`, `.git`; `YukonRunner.launchCommand` enforces `privateCloud` and blocks `Strict Offline Session`; exact `6,946`-byte SHA-256 verification for optional `regents-yukon/SKILL.md`; mandatory `Unknown` reporting when zero matching `Door.requests` traffic is observed.
- **Status:** Landed on Cloak `origin/beta` (`0.11.0` Beta, macOS-first over shared Rust `cloak-core::yukon`); not in Mac Stable `0.10.10`.

</details>
