> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

Cloak `0.11.6` (**Bio & Molecule 3-OS 10x**) delivers a dedicated **Science & Bio** workspace (**Work → Bio & Molecule**, plus first-class **marimo Notebooks** and local **`BioEmu2-MLX`** protein sampling on Apple Silicon)—designed for offline-first computational biology with explicit legal and encryption honesty boundaries, cross-OS parity, zero-alloc 3D studio rendering, and virtualized lists.

> **Mandatory honesty disclosures (shown in-app and enforced in `cloak-core::science`):**
> - **Legal / IP boundary:** Cloak never equates token balances with legal patent ownership and always displays **`Rights interpretation: Not computed by Cloak`**.
> - **Molecule encryption boundary:** Never describe Molecule private files as zero-knowledge. Cloak labels them explicitly as **`Private · Encrypted locally · Key access: Contributors + Owner · Molecule key service involved`** (unknown items default to **Local confidential**).
> - **Offline & PolicyEpoch enforcement:** Under **`Local only`** or **`Strict Offline Session`**, zero Bio/Molecule outbound traffic is allowed (`Strict Offline Session is active — zero Bio/Molecule outbound traffic allowed.`), while local **`BioEmu2-MLX`**, PDB viewing, and local **marimo Notebooks** keep working completely offline.
> - **Scientific safety boundary:** Supports literature and evidence discovery, benign conformational exploration, bibliography/provenance, and safe data-room management only—never binder or sequence optimization, wet-lab protocol planning or execution, synthesis, or pathogen engineering.

## Top Stories (Human + Agent): Private Science on Your Own Mac

1. **Explore protein shapes locally with `BioEmu2-MLX` (`Work → Bio → Explore`):** Check your Mac's unified memory against the `~2 GB` `bios-labs/BioEmu2-MLX` footprint, scrub the interactive 3D protein backbone viewer and per-frame RMSD chart on built-in reference conformations or a local `.pdb` file with network off—zero cloud uploads. *(Upstream benchmarks reported by `@biosdiscovery` cite `9.9–14.5×` faster execution than PyTorch-MPS on Apple Silicon: 20 ubiquitin structures in 12.7 s and 50 µs adenylate kinase trajectory in 64 min; these are upstream reported figures, not measured on every device.)*
2. **Analyze in local `marimo` notebooks with one `Run` button (`Local → Notebooks`):** Click **Open BioEmu2 Notebook** to launch a built-in reactive Python notebook (`.py` with PEP 723 metadata) with network **Off** and **`Wallet Signing: Forbidden (Proposals Only)`**, then click **Run** to open an authenticated local `127.0.0.1` session—or export `wasmHtml`, `html`, `pdf`, `ipynb`, `script`, `markdown`, or `sessionSnapshot`. *Runtime honesty:* live preview on macOS runs local `marimo` with network proxy off (needed for Apple Silicon Metal/MLX); **WASM Policy** checks WASM package compatibility for `wasmHtml` export, while true **Sealed VM** live notebook execution is planned and not yet live on macOS.
3. **Collaborate with personal agents and cross the Molecule Lab Airlock safely (`Research` / `Labs`):** Connected coding agents (Claude Code, Codex, Hermes, Pi) access 24 typed local MCP tools (`12` Bio/Molecule/Science tools + `12` Notebook tools) to synthesize literature, inspect notebook cells, propose cell edits (`cloak_notebook_propose_cell_edit`), or stage a Molecule Lab file (`cloak_mol_stage_upload`)—never committing edits, running cells, or uploading without your review. Staging rejects symlinks, scans locally for secrets, PII, and private terms, strips file metadata, freezes the SHA-256 digest, and requires your approval. Observed Base Molecule Lab contracts remain read-only until verified against an official Molecule deployment registry.

## What Ships in `0.11.6` (Bio & Molecule 10x)

1. **Literature-Only Bio Protocol & Honest Molecule Labs Airlock (`BioMoleculeAirlockView`):**
   - Browse public Bio Protocol literature and inspect Molecule Labs openlabs/projects with an **IP X-Ray Airlock** that surfaces explicit non-ZK encryption provenance and **`Rights interpretation: Not computed by Cloak`** before any external action.
   - All network lookups honor `SecurityProfile`, Tor transport policy, and **Strict Offline Session**, and open external links only through `ExternalBrowserConfirmSheet`.
2. **Local `BioEmu2-MLX` & 3D Metal Structure Viewer:**
   - Run local protein conformational sampling via **`BioEmu2-MLX`** on Apple Silicon with an integrated **Hardware Gauge** (memory & thermal headroom) and a native **3D Metal PDB Viewer** featuring bounded, `O_NOFOLLOW` asynchronous PDB parsing and off-main-thread environment probing (`5d67d6d1` / `abfed6d3`).
3. **First-Class `marimo` Notebooks & Evidence Workbench:**
   - Open, inspect, and compare reactive Python **marimo Notebooks** directly inside Cloak with **inline notebook diffs** and an **Evidence Workbench** that links experiment artifacts cleanly to local analysis.
   - **Hard custody rule:** Notebooks are strictly partitioned from wallet signing (**`Wallet Signing: Forbidden (Proposals Only)`**); any proposed action routes through Cloak's human-approved **Unified Cross-App Agent Proposals** inbox.

## Platform Availability (`0.11.6` 3-OS 10x)

- **macOS (Apple Silicon):** Full **Bio & Molecule** workspace, zero-alloc 3D Metal PDB studio viewer, local `BioEmu2-MLX` runner, IP X-Ray airlock, Evidence Workbench, virtualized lists, live agent workflows, and first-class marimo Notebooks.
- **Windows 11 & Linux (`0.11.6`):** Full **Bio & Molecule 3-OS 10x** cross-OS workspace parity (virtualized lists, hardened `BioView` async invalidation, live agent workflows, and shared Rust `cloak-core::science` invariants); native Apple Silicon Metal `BioEmu2-MLX` remains macOS-specific.

## Try combining with…

- [Yukon Research Workbench](/docs/cloak/work/yukon) — benchmark local ML kernels and inspect repos offline with Privacy Shield pre-flight.
- [Models & Studio](/docs/cloak/local/models) — pair local research notebooks with offline MLX and GGUF models.
- [Security Profiles & Sandboxing](/docs/cloak/settings/security) — lock Bio/Molecule into `Strict Offline Session` for confidential local research.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Code paths (`origin/beta` `abfed6d3`):** `core/crates/cloak-core/src/science.rs` (`RIGHTS_INTERPRETATION_NOT_COMPUTED = "Rights interpretation: Not computed by Cloak"`), `app/Sources/RegentsCloak/LocalWork/BioMoleculeAirlockView.swift`, `app/Sources/RegentsCloak/Notebooks/NotebookLibraryView.swift`.
- **Mandatory invariants:** Always preserve `"Rights interpretation: Not computed by Cloak"` and non-ZK Molecule key-service disclosure; `Wallet Signing: Forbidden (Proposals Only)` in notebooks; 24 local MCP tools (`12` `cloak_bio_*`/`cloak_mol_*`/`cloak_science_*` + `12` `cloak_notebook_*`); bounded `O_NOFOLLOW` async PDB parsing; zero outbound traffic in `Local only` or `Strict Offline Session`; benign conformational/literature scope only.
- **Status (`0.11.6`):** Bio & Molecule 3-OS 10x parity (zero-alloc 3D studio, virtualized lists, live agent workflows, hardened `BioView` async invalidation) across macOS, Windows, and Linux; `BioEmu2-MLX` is Apple Silicon macOS-only, and true Sealed VM / in-app browser WASM live notebook execution remain planned.

</details>
