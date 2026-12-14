> **Updated for Cloak {{cloak_docs_release}} Beta (Mac Stable: 0.10.10)**

Cloak `0.11.0` Beta introduces a dedicated **Science & Bio** workspace (**Work → Bio & Molecule**, plus first-class **marimo Notebooks** and local **`BioEmu2-MLX`** protein sampling on Apple Silicon)—designed for offline-first computational biology with explicit legal and encryption honesty boundaries.

> **Mandatory honesty disclosures (shown in-app and enforced in `cloak-core::science`):**
> - **Legal / IP boundary:** Cloak never equates token balances with legal patent ownership and always displays **`Rights interpretation: Not computed by Cloak`**.
> - **Molecule encryption boundary:** Never describe Molecule private files as zero-knowledge. Cloak labels them explicitly as **`Private · Encrypted locally · Key access: Contributors + Owner · Molecule key service involved`** (unknown items default to **Local confidential**).
> - **Offline & PolicyEpoch enforcement:** Under **`Local only`** or **`Strict Offline Session`**, zero Bio/Molecule outbound traffic is allowed (`Strict Offline Session is active — zero Bio/Molecule outbound traffic allowed.`), while local **`BioEmu2-MLX`**, PDB viewing, and local **marimo Notebooks** keep working completely offline.

## What Ships in `0.11.0` Beta (`origin/beta`)

1. **Literature-Only Bio Protocol & Honest Molecule Labs Airlock (`BioMoleculeAirlockView`):**
   - Browse public Bio Protocol literature and inspect Molecule Labs openlabs/projects with an **IP X-Ray Airlock** that surfaces explicit non-ZK encryption provenance and **`Rights interpretation: Not computed by Cloak`** before any external action.
   - All network lookups honor `SecurityProfile`, Tor transport policy, and **Strict Offline Session**, and open external links only through `ExternalBrowserConfirmSheet`.
2. **Local `BioEmu2-MLX` & 3D Metal Structure Viewer:**
   - Run local protein conformational sampling via **`BioEmu2-MLX`** on Apple Silicon with an integrated **Hardware Gauge** (memory & thermal headroom) and a native **3D Metal PDB Viewer** featuring bounded, `O_NOFOLLOW` asynchronous PDB parsing and off-main-thread environment probing (`5d67d6d1` / `abfed6d3`).
3. **First-Class `marimo` Notebooks & Evidence Workbench:**
   - Open, inspect, and compare reactive Python **marimo Notebooks** directly inside Cloak with **inline notebook diffs** and an **Evidence Workbench** that links experiment artifacts cleanly to local analysis.
   - **Hard custody rule:** Notebooks are strictly partitioned from wallet signing (**`Wallet Signing: Forbidden (Proposals Only)`**); any proposed action routes through Cloak's human-approved **Unified Cross-App Agent Proposals** inbox.

## Platform Availability

- **macOS (`0.11.0` Beta, Apple Silicon):** Full **Bio & Molecule** workspace, 3D Metal PDB viewer, local `BioEmu2-MLX` runner, IP X-Ray airlock, Evidence Workbench, and first-class marimo Notebooks.
- **Windows 11 & Linux (`0.11.0-beta.1`):** Shared Rust `cloak-core::science` invariants live in the monorepo; native 3D Metal viewer and `BioEmu2-MLX` are Apple Silicon macOS-first features.

## Try combining with…

- [Yukon Research Workbench](/docs/cloak/work/yukon) — benchmark local ML kernels and inspect repos offline with Privacy Shield pre-flight.
- [Models & Studio](/docs/cloak/local/models) — pair local research notebooks with offline MLX and GGUF models.
- [Security Profiles & Sandboxing](/docs/cloak/settings/security) — lock Bio/Molecule into `Strict Offline Session` for confidential local research.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Code paths (`origin/beta` `abfed6d3`):** `core/crates/cloak-core/src/science.rs` (`RIGHTS_INTERPRETATION_NOT_COMPUTED = "Rights interpretation: Not computed by Cloak"`), `app/Sources/RegentsCloak/LocalWork/BioMoleculeAirlockView.swift`, `app/Sources/RegentsCloak/Notebooks/NotebookLibraryView.swift`.
- **Mandatory invariants:** Always preserve `"Rights interpretation: Not computed by Cloak"` and non-ZK Molecule key-service disclosure; `Wallet Signing: Forbidden (Proposals Only)` in notebooks; bounded `O_NOFOLLOW` async PDB parsing; zero outbound traffic in `Local only` or `Strict Offline Session`.
- **Status:** Landed on Cloak `origin/beta` (`0.11.0` Beta, macOS Apple Silicon first); not in Mac Stable `0.10.10`.

</details>
