> **Cloak 0.11.x guide** · [Mac {{cloak_docs_release}}](/docs/cloak#mac-beta)

**Mac beta.** In a narrow window, open **More** to choose a Work page. Scroll inside the list to reach older reports or Visa drafts.

In **Work → Yukon**, pin a result before refreshing. Compare it with the new result, search reports saved on this Mac or open **Runs** to follow several agents.

**Yukon Research Workbench** (**Work → Yukon** in Cloak `0.11.0` Beta) brings reproducible benchmark analysis, read-only local repository inspection, offline **Privacy Shield** secret scanning, and Cross-Cloak navigation directly into Regents Cloak—without ever auto-executing coding agents or spawning the `yukon` CLI in the background.

> **Strict non-execution & attribution honesty (`0.11.0` Beta):**
> - Cloak **never** spawns `yukon` CLI subprocesses automatically (even passive CLI status checks can trigger background transcript syncs), **never** auto-executes coding agents, and **never** submits code or spends funds automatically.
> - Whenever zero matching Cloak Incognito (`127.0.0.1:8742`) traffic has been observed for a session, Cloak explicitly reports **`Trace capture: Unknown`**, **`CLI telemetry: Unknown`**, and **`Actual solver model: Unknown`** rather than guessing.
> - **Cross-platform availability (`0.11.5` 3-OS Parity):** Full **Work → Yukon** (`Challenges`, `Runs`, `Submissions`, `Settings`) ships across **macOS `0.11.5` Stable** and **Windows/Linux `0.11.5` Beta** with native virtualized scrolling, inline filters, Action-Graph UX (zero pagination footers), fixed React 19 ledger sync and macOS `mirrorLedger` concurrency, and a collapsible readiness disclosure (live `Door.requests` attribution and thermal/power pills remain macOS-only today, so Windows and Linux always report `Actual solver model: Unknown`).

## Top Stories (Human + Agent)

1. **Run coding agents on Yukon without leaking keys or guessing attribution (`Challenges` & `Runs`):** Pick a public track (such as `labinius.fast` or `MLX.fast`), choose your coding agent (**Claude Code**, **Codex**, **OpenCode**, or **Pi**) and research lens (**Profiler**, **Paper Transfer**, **Systems Hot Path**, or **Contrarian**), and click **Copy guarded agent command** to route traffic through Cloak Incognito (`127.0.0.1`) under your Privacy Shield and spend caps (Cloak never runs the command for you). Grant connected agents up to four local-only Permission Center MCP tools (`cloak_yukon_describe`, `cloak_yukon_preflight_scan`, `cloak_yukon_inspect_checkout`, `cloak_yukon_ledger`—all disabled over Remote MCP Bridge, with checkout paths confined strictly inside your home directory and blocking `~/.ssh`, keychains, system directories, and Cloak's app data folder).
2. **Stop rediscovering dead ends: connect local trials to the official frontier (`Submissions` & `Runs`):** Browse interactive keyboard-accessible (**Previous**, **Next**, **Inspect receipt**) **Frontier progression** and **2D Pareto** charts linked to 3-step receipt provenance timelines (`Submitted → Evaluated → Promoted / Rejected`). Log falsifiable hypotheses, dead ends, and local 5-trial medians (`p50`) in the shared **Research ledger & local trials**—visibly badged **`Local Dev Estimate · Unverified`** alongside macOS thermal and Low Power Mode indicators—and export Privacy Shield–scrubbed notes (blocked on error) with **Copy Track Brief**, **Copy Discussion**, or **Draft in Chat**.
3. **Check every byte before submitting and keep offline tamper-evident receipts:** Click **Inspect checkout…** to scan your local folder without executing code (`O_NOFOLLOW` single-link reads, `16 MiB` / `4,096`-entry cap, rejecting symlinks, hard links, `.env*`, and `.git`), verify upload byte budgets, file SHA-256 diffs, and offline Privacy Shield findings. Supported `labinius.fast` ARM/x86 tracks verify pinned `benchmark.json` digests (**Pinned manifest verified**), while `editablePaths` tracks like `MLX.fast` label results honestly as **Unpinned local pre-flight · revision unverified**. Click **Save receipt** in **Submissions** to pin one offline copy per track that flags upstream edits or removals (**Missing from results dated…**) without overwriting your saved copy.

## What Ships in Yukon Research Workbench (`origin/beta`)

1. **Receipt Provenance Timelines & Offline Pinned Receipts:** Inspect 3-step Yukon receipt provenance (`Submitted → Evaluated → Promoted / Rejected`), render progress charts (`YukonChartsView`), and keep an offline pinned receipt per track with `Last seen` and `Missing from results dated…` provenance.
2. **Read-Only Local Repo Inspection & Offline Privacy Shield Pre-Flight:** Inspect local `labinius.fast` checkouts (`solution-arm/` or `solution/`, capped at `<= 16 MiB` and `<= 4,096` entries using `O_NOFOLLOW` single-link `fstat`, rejecting symlinks, hard links, `.env*`, and `.git`) **without executing any code**. Displays upload byte-budget gauges, diff summaries, and offline **Privacy Shield** secret scan findings (never persisting raw secrets).
3. **Hypothesis Ledger & Unverified Local 5-Trial Timings:** Track hypotheses alongside local 5-trial `p50` timing runs tagged with macOS thermal and power honesty pills (explicitly marked as unverified local measurements distinct from official Yukon evaluation).
4. **Live `Door.requests` Attribution & Scrubbed Exports:** Observe live Cloak Incognito session traffic attribution when routing a solver through `http://127.0.0.1:8742`, export Privacy Shield–scrubbed Discussion/Submission notes (blocked on error), copy a guarded Cloak Incognito launch command (never auto-run), and optionally install `regents-yukon/SKILL.md` only after exact byte-length (`6,946`) and SHA-256 verification.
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
- **4 local-only MCP tools (`remote_safe: false`):** `cloak_yukon_describe`, `cloak_yukon_preflight_scan`, `cloak_yukon_inspect_checkout` (home-directory workspace confinement; blocks `~/.ssh`, keychains, system paths, Cloak data dir), and `cloak_yukon_ledger` (disclosure + prompt-injection guarded).
- **Status:** Live in `0.11.0-1188` Mac Beta; Windows & Linux Tauri commands and `Local Work → Yukon` React UI merged on `origin/main` (macOS-only live `Door.requests` attribution & thermal/Low Power Mode pills; Windows/Linux report `Actual solver model: Unknown`). Local 5-trial medians always carry `Local Dev Estimate · Unverified`.

</details>
