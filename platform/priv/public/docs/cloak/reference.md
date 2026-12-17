> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

This technical reference covers the system architecture, isolated helper processes, formal verification coverage, `cloak` CLI, trust-boundary comparisons, and release verification instructions for **Regents Cloak (`{{cloak_version}}`, tag `{{cloak_tag}}`, docs updated for `{{cloak_docs_release}}`)**.

*Regents Cloak is Regents Labs' open-source desktop app for private AI and private payments (`regents.sh/cloak`, `github.com/regents-ai/cloak`), unrelated to Scroll's Cloak V1, WGAE's Cloak, Cloaked, or in-game items.*

> **Beta & audit status (`{{cloak_version}}`, tag `{{cloak_tag}}`):** Regents Cloak is open-source (MIT) beta software and its privacy protections have not yet undergone an independent third-party cryptographic security audit. Treat built-in wallets as modest working balances, export [`.cloakvault`](/docs/cloak/wallets) backups, and read [Wallet Security, Recovery & 30-Day zkAPI Limit](/docs/cloak/wallets) before moving funds.

> **How everything fits together:** Cloak unifies **Local AI** (offline MLX & `llama.cpp` inference, 4-category Local Models tabs + `Nemotron-3.5-Decision-8B-NVFP4`, [OpenFace 10x Hub](/docs/cloak/local/openface-swarm), offline-first Local PQC Audit, first-class **marimo Notebooks**, **`BioEmu2-MLX`**, and signed [Cloak Benchmarks](/docs/cloak/local/benchmarks)), **Private Cloud AI** (`22` route definitions: `1` local + `21` cloud routes across `20` groups—14 core cloud providers + [Pearl Inference](/docs/cloak/cloud/pearl), [Arcium Blackthorn](/docs/cloak/cloud/blackthorn), [MegaETH Gray.ai](/docs/cloak/cloud/gray), [Malibu](/docs/cloak/work/malibu), and [Antseed](/docs/cloak/work/antseed)), **Cloak Incognito & Personal Agent Home** (`127.0.0.1:8742` coding-agent firewall, **`165` MCP tools across `23` authz domains** incl. macOS-only `cloak_aztec_status`, Unified Cross-App Agent Proposals, descriptor-driven Sphere Galleries), **Security Settings** (1-Click Paranoid Mode Phase 2, `PolicyEpoch` + strict `Local only` / `Anon only` Tor-only / `All modes` / `Strict Offline Session`, Tor, and sealed VMs/sandboxes), and **Private Payments & Local Work** (Privacy Pools v2 with ASP-independent ragequit, ENSIP-10 over Tor & SIGKILL recovery harness, RAILGUN, [Zcash](/docs/cloak/private/zcash), [Gnosis VPN](/docs/cloak/private/gnosis-vpn), [Monerium](/docs/cloak/private/monerium), Shielded Wallet, `x402`, `MPP`, `zkAPI`, public Aztec `zk.money` / PQAI `hegota-devnet-0` / SEAL / Tacit / Zama testnet previews, Darkbloom, Taskmarket + Visa TAP, Antseed 10x Colony, Bio & Molecule 3-OS 10x, Yukon, [Arkhai SCM](/docs/cloak/work/arkhai), [IMD Phase 2C/2D](/docs/cloak/work/imd), [POIDH](/docs/cloak/work/poidh), and [Malibu](/docs/cloak/work/malibu) via `WorkHostPrimitives`) inside one auditable host process.

## Overview & Cost Model

Regents Cloak charges **zero subscription fees** and adds **zero inference markup** ([regents.sh/pricing](/pricing)):

| Pillar / Rail | Cost | Payment / Auth | Primary Privacy Boundary |
| --- | --- | --- | --- |
| **Regents Cloak & Local AI** | **$0** (MIT) | None (100% offline once weights download) | Zero network egress during inference (`Local Mode only` access) |
| **Private Cloud AI (`22` Routes · `21` Cloud · `20` Groups)** | Direct provider cost | Keyless crypto (`Base USDC x402`, `Tempo USDC.e MPP`, `Ethereum ETH zkAPI` macOS-only, `Base $OPG`), OAuth PKCE (`Orbio`), prepaid USD (`Pearl`) / `gCREDIT` (`Gray.ai`), or BYO API key | Per-provider verification badge (`Hardware TEE` / `GPU-CC + MPC`, `OHTTP`, `Gateway Proof`, `Standard`; Chutes E2EE blocks with `501`) + optional Tor + **Private Data Mask** + optional `Local Rewriter` |
| **Cloak Incognito (`127.0.0.1:8742`)** | **$0** Local or direct Cloud cost | Scoped `cloak-<64 hex>` keys (SHA-256 stored) | **Private Data Mask** (`400 secret_blocked`, `0 bytes sent`) + `PolicyEpoch` + **`165` MCP tools (`23` domains)** + `SpendLedger` + `ShieldedGrantLedger` + Unified Cross-App Agent Proposals *(governs `:8742` inference & `/v1/context/mcp`; external agent shell/FS/direct network remain outside proxy)* |
| **Private Funds (Beta)** | On-chain gas + relayer fees | Self-custodial keys (`Keychain` / `DPAPI` / `oo7`) | `Privacy Pools v2` live-capable (ASP-independent ragequit, unconditional verifier checks, Base/L2 Tor ENS), `RAILGUN` preview (`Test Chain`/`Sepolia`; mainnet locked), `Zcash` testnet beta, public `Aztec (zk.money)` / `Zama (Sepolia)` / `SEAL (Sepolia)` / `Tacit & STARFISH V2` / `PQAI Ethereum (hegota-devnet-0)` testnet/preview rails (mainnet locked; optional Aztec/SEAL/PQ pack binaries excluded from base DMG); `ERC-5564` stealth receive/sweep not implemented |
| **Work & Science** | Earn (`0%` Cloak cut on Darkbloom; `x402` USDC on Taskmarket; Malibu pre-beta credits only) | Dedicated `wallet.seal` / `console.darkbloom.dev` | `--me-first` QoS, Margin Guard, Disclosure Firewall, Submission Quarantine, Bio/Molecule non-ZK + `Rights interpretation: Not computed by Cloak`, Yukon non-execution guard |

## Architecture & Process Isolation

Regents Cloak isolates heavy inference, hardware attestation, Tor networking, ZK proving, and wallet custody across narrow OS process boundaries:

- **Sandboxed Local AI Workers (`RewriterKit` Framed Binary IPC):**
  - `cloak-worker-vmlx`: Apple Silicon MLX inference with RAM-only (or optional encrypted-persisted) paged KV prefix caching (`macOS`).
  - `cloak-worker-nano`: Zig + Metal `nanoattention` (`DFlash 2` / compact fast tiers).
  - `cloak-rewriter-llama`: `llama.cpp` (`Metal` / `CUDA` / `ROCm` / `Vulkan` / `CPU`) + `libmtmd` vision + grammar-constrained `Qwen 3.5 9B` (`5.69 GB`) Local Rewriter. None link an HTTP server.
- **Native Rust Security, Firewall, Attestation & Wallet Core (`cloak-core` / `wallet/engine`):**
  - `cloak-near`: Verifies Intel TDX DCAP quotes (`dcap-qvl`, `app_compose` pinned measurements, rollback defense) and NVIDIA/Intel Trust Authority `PS384` verdicts over `rustls` TLS 1.3 (preferring hybrid `X25519MLKEM768`, with opt-in `require_pq` blocking non-PQ handshakes), sealing prompts with **E2EE v4**.
  - **Private Data Mask & `NewmeanPII`:** Deterministic credential catcher + Rewrite/Rehydration placeholders + opt-in `NewmeanPII` NER (`12.1 MB`, SHA-256 verified) + strict `SpendLedger` & `ShieldedGrantLedger` caps (halting on storage error).
- **Bundled Tor Daemon (`tor 0.4.9.16`) & Instant Cover Traffic:** Listens strictly on an owner-only Unix SOCKS5 socket (`IsolateSOCKSAuth`, remote DNS). Live Cover Traffic fires ~3 fetches/min from a 58-URL pool on fresh circuits, logged to `0o600` `cover-log.jsonl` (instant ON/OFF with zero restarts).
- **Per-OS Sealed MicroVM / Sandbox Isolation:**
  - **macOS:** Ephemeral NIC-less `Virtualization.framework` `arm64` Linux microVM (`2048 MiB` boot demand-paged RAM reclaiming via `virtio-balloon` to `512 MiB` idle floor, zero virtual NICs, `vsock:9050` egress to host Tor, `1 GiB` LUKS2 `pay/disk.img`, embedded `Pi` sandbox over `vsock:8030`), hardened with **APFS `clonefile` initrd boot** saving **`-270..570 MiB` VM boot RAM** (`849bbbff`).
  - **Windows (`11 x64`, `windows-0.11.5` Beta):** Tauri v2 + Windows Job Objects + `cloak-win-sandbox` AppContainer (`spawn_in_appcontainer` worker confinement) + DPAPI + Hyper-V `amd64` Sealed VM isolation (where enabled) + Tauri minisign `.sig` & `windows/beta-update.json` feed (native `x86_64`; ARM64 Prism emulation unsupported; Windows P2P model sharing remains off).
  - **Linux (`x64` & `ARM64`, `linux-0.11.5` Beta, Vulkan `llama.cpp`):** `bubblewrap` (`bwrap`) + **Landlock LSM** worker sandboxing (including opt-in confined P2P model sharing on **Landlock ABI 4+ / Linux 6.7+**, with HTTPS default) + Freedesktop Secret Service (`oo7` with non-interactive locked-keyring protection) + `systemd --user` expiry timers + Firecracker/KVM sealed microVM architecture.
- **Slim App, Footprint Cuts & Verified On-Demand Runtime Packs:** Release binary stripping (`-dead_strip` + `strip -x`, Go `-s -w`, Rust `lto = "thin"`, **`-130+ MB`**) plus decoupled **`588 KB` `CloakWidgets`** via `CloakWidgetBridge` (down from `~32 MB`, **`-165+ MB`** combined bundle savings) keep `Cloak.app` lean (`{{cloak_dmg_filename}}`, SHA-256-pinned). Heavy runtimes download on demand over SHA-256 pins (with Tor-first bootstrap in `Anon only`): **`vmlx`**, **`linux_vm`**, **`91 MB` `anon_funds_ppv2`** (`@0xbow/privacy-pools-v2-sdk@1.1.0`, `PROD_EXCLUSION_OK`), **`orbio_incognito`**, and optional **`anon_funds_zcash`** for Zcash Testnet Beta.

## Security Profiles (Master Switchboard)

Configure live in the left-rail Security Pill or **Settings → General → Allowed connections**:

- **`Local Mac only` / `Local only`:** Permits Local AI, loopback `127.0.0.1` servers, Local Access, Voice Notes, Projects, Offline Packs, Cloak Incognito `Local ($0)`, and Darkbloom `Local Only`. Hard-blocks all cloud Chat modes, cloud Cloak Incognito routes (`HTTP 403 security_profile_blocked`), wallet RPCs, Tor/VM startup, Remote MCP leases (`cloak-rmcp-…`), Sparkle/Tauri update probes, and Darkbloom `Network + Local`.
- **`zkAPI only` / `Anon only`:** Permits Local AI + **Anon Inference (`zkAPI`)** with Tor, Cover Traffic, and Local Prompt Rewriter locked **ON**; restricts Cloak Incognito to `Local ($0)` and `zkAPI Anon`.
- **`Cloud allowed` / `All modes`** *(default)*: Unlocks all `22` route definitions (`1` local + `21` cloud routes across `20` groups including `Pearl`, `Blackthorn`, `Gray.ai`, `Malibu`, and `Antseed`), Smart Failover, Private Funds, Taskmarket, Darkbloom, and Remote MCP.

### Direct Cloud AI vs. With Cloak

Instead of sending your IP address, account key, and raw credentials directly from every chat app, coding agent, or script to cloud models, Cloak puts explicit local layers between your computer and external inference providers:

| Dimension | Direct cloud AI (`IP + account + style`) | With Cloak (`Shield · Rewritten · Tor`) |
| --- | --- | --- |
| **Callers** | Chat app, Coding agent, or Your app calling cloud APIs directly | Chat, Pi VM agent, and Cloak Incognito API (`127.0.0.1:8742`) |
| **Secret & PII protection** | Raw prompt sent directly to provider | **Private Data Mask** (blocks leaks before sending): pre-send credential check + Rewrite + Rehydration placeholders + opt-in `NewmeanPII` |
| **Writing-style fingerprint** | Raw phrasing sent directly | **Local Rewriter** (On-device): `Qwen 3.5 9B` style paraphrase while preserving paths, code, and identifiers verbatim |
| **Network, account & spend isolation** | Account key + IP attached to every request | **Isolated**: NIC-less Linux microVM / sandboxing · Per-chat Tor circuits · Per-app routing & failover · strict Spend Guardrails |

See [Trust Boundaries](/docs/trust-boundaries) for the complete evidence taxonomy and threat-model matrix.

## Mode 2: Private Cloud Inference (NEAR, Venice, Boundless & zkAPI)

Cloak unifies **`22` route definitions** (`local` + **`21` cloud routes across `20` cloud provider groups**, with a **6-tag mode-first privacy taxonomy**: `Unlinkable`, `Anon Net`, `E2EE`, `Attested`, `ZDR`, `Standard`)—the 14 core cloud providers (**Anon Inference `zkAPI`** [macOS-only today], **NEAR AI 10x TEE** [two-stage E2EE v4 streaming or complete-response verify with `require_signature`], **Boundless (Tempo `USDC.e`)**, **Venice 10x (Base `USDC`)**, **Surplus**, **Orbio Suite**, **OpenGradient**, **Chutes** [Standard HTTPS on macOS, Windows, and Linux; E2EE toggle returns `HTTP 501 chutes_e2ee_not_configured` until wired], **Prime Intellect**, **OpenRouter**, **Engy (SN53)**, **DeepInfra**, **AkashML**, and **[Phala](/docs/cloak/cloud/phala)**) plus **[Pearl Inference](/docs/cloak/cloud/pearl)** (Global / strict Enterprise EU / custom HTTPS), **[Arcium Blackthorn](/docs/cloak/cloud/blackthorn)** (confidential GPU-only CC + 3-party MPC via local loopback bridge), **[MegaETH Gray.ai](/docs/cloak/cloud/gray)** (zero-retention Intel TDX gateway, `x-receipt-id`, `gCREDIT`), **[Malibu](/docs/cloak/work/malibu)** (`WorkHostPrimitives`; pre-beta credits only; USDC payouts not live), and **[Antseed (`DoorRoute::Antseed`)](/docs/cloak/work/antseed)** (clearnet P2P buyer loopback proxy `127.0.0.1:8377`, no GPU TEE). See the dedicated [Cloud AI Overview](/docs/cloak/cloud) and individual provider pages for exact verification, retention, and payment guarantees.

## Inference Serving (Darkbloom)

On **Apple silicon Macs running macOS 27+**, **Work → Darkbloom** verifies `~/.darkbloom/bin/darkbloom` (`Team ID SLDQ2GJ6TL`), exposes **Off / Local Only / Network + Local**, enforces `--me-first` **Instant Handoff** + kernel-event **Mac QoS Guardrails** (`On Battery`, `Thermal`, `Quiet Hours`), takes `0%` Cloak cut, and routes earnings over Tor into Private Funds. Read the full [Darkbloom Guide](/docs/cloak/work/darkbloom) (plus [Taskmarket](/docs/cloak/work/taskmarket) and [Antseed](/docs/cloak/work/antseed)).

## Privacy Boundaries: What Each Layer Actually Does

| Layer | Where it runs | What it actually does | Honest limit |
| --- | --- | --- | --- |
| **Local Rewriter (`Qwen 3.5 9B`)** | On-device (`llama.cpp`, `5.69 GB`), before Tor cloud rails, Pi Agent, and Tor Connected Apps | Paraphrases `role == "user"` style, filler, and phrasing with GBNF grammar; **blocks on error** instead of sending raw text | Does **not** redact secrets or PII by itself—keeps paths, names, code, URLs, and numbers verbatim. Skipped on `Local ($0)` and `NEAR TEE` |
| **Universal Privacy Shield (`Private Data Mask`)** | On-device pre-send across Cloud Chat, Cloak Incognito, Pi Agent VM, and Taskmarket | Layer 1: blocks credentials **pre-send (`0 bytes sent`, `HTTP 400 secret_blocked`)**. Layer 2: reversible placeholder Rewrite + Rehydration (restoring prose only, **never** inside `tool_calls`). Layer 3: opt-in `NewmeanPII` (`12.1 MB`, SHA-256 verified) blocks on error by default | Governs traffic sent through `127.0.0.1:8742` and `/v1/context/mcp`; an external coding agent's own host shell commands, filesystem reads, and direct non-proxy network activity remain outside Cloak's inference proxy. Unloaded/errored `NewmeanPII` halts cloud sends (`503 neural_pii_unavailable`) unless you explicitly choose **Degraded (regex-only)** (response header `X-Cloak-Privacy-Mode: degraded-regex-only`). Skipped on `Local ($0)` |
| **Local Access** | Strictly **`Local Mode only`** (`Local AI` offline chat) | Supplies opt-in Library folders, PDFs/OCR, Local Voice, Portable Profile, Memory (`USER.md`/`MEMORY.md`), Projects, and OS Calendar/Reminders/Contacts | **Zero** code path exists from Local Access to Cloud Chat, Pi Agent VM, or Cloak Incognito (even on `Local ($0)`). Pending attachments clear automatically when switching away |
| **Spend Guardrails (`SpendLedger`)** | On-device host gate for all paid routes & Cloak Incognito apps | Enforces per-request, daily, and calendar-month USD ceilings across restarts; quarantines corrupted receipts to `.corrupt-*.json` and drops budget to `$0` (`503 spend_ledger_corrupted`) | Local caps track requests through Cloak only—external scripts hitting your API key directly are outside Cloak's meter |

## Check a Sealed VM job record

The Mac preview can save a signed record of a Sealed VM job. If recording fails, the job result stands. To check a saved record offline, run `cloak record verify <file>` with the path to the JSON file.

## Formal Verification Suite (`0.11.6`) & CLI Reference

Open **Settings → Status & Proofs** (`⌘,`) or run `cloak verify` / `cloak crypto-status --json` to inspect live posture:

- **Formal Verification Scope (CI-checked in `regents-ai/cloak/formal`):**
  - **`50` TLA+ Models (`233` TLC configs) in `0.11.6` (up from `47` / `219` in `0.11.1` and `44` / `205` in `0.10.10`):** Covering `SecurityProfile`, `PolicyEpoch` & Personal Agent Home (`CLOAK-AH-01` / `CLOAK-AH-02`), `CloakDoor` & `ShieldedGrantLedger`, `OpenGradientOhttpAndX402`, `OrbioOAuthAndPrivateText`, `PrivacyPoolsV2Lifecycle`, `PrivacyPoolsWorkerAndReconcile`, `EphemeralAllocationAndAck`, `ZcashWalletLifecycle`, `PqFramesAccountLifecycle`, `ShieldedWalletLeanPcs`, `DarkbloomAndSglQoS`, `TaskmarketSupervisionGate`, `TaskmarketExecutionAndGuardrails`, `TaskmarketArtifactUpload`, `TaskmarketOpPaymentIntent`, `RegentsAccountLink`, `YukonPublishFSM`, `PoidhTxIntentAndSupervision`, `PoidhVoteAndAcceptance`, and more—pairing positive safety invariants with deliberate negative mutation checks and `196` trace conformance checks.
  - **Lean 4 Proofs (`CloakPPv2`):** **`21` machine-checked theorems (`3` models, `0` `sorryAx`)** verifying replay-resistance across verifier upgrades, integer BN254 value conservation, and the `GF(2)` carry-witness gadget (up from `13` theorems in `0.11.5`).
  - **`6` Z3 SMT Checks:** Verifying guest microVM firewall, containment, and policy non-bypass properties.
- **Bundled `cloak` CLI (`--json` on every subcommand):**
  - macOS path: `/Applications/Cloak.app/Contents/MacOS/cloak` (`sudo ln -sf /Applications/Cloak.app/Contents/MacOS/cloak /usr/local/bin/cloak`). Linux packages install `/usr/bin/cloak`; Windows ships `cloak.exe`.
  - Commands: `cloak status`, `cloak start`, `cloak pause`, `cloak resume`, `cloak stop`, `cloak verify`, `cloak doctor`, `cloak crypto-status`, `cloak capabilities --json` (mirrored at [`/cloak/capabilities.json`](/cloak/capabilities.json)), `cloak verify-release --checksums <file> --signature <sig>`, `cloak bench run|list|inspect|verify|submit --yes` (signed `cloak-bench/1` receipts, no-redirect, narrow-only `--profile`), `cloak pearl`, `cloak models check <file.gguf>` (advisory GGUF verification on Windows & Linux), `cloak siwa …`, `cloak taskmarket …`, `cloak record verify <file>`, and `cloak mcp-bridge` (validating explicit `--config` paths before falling back to defaults).
- **Verify [Release {{cloak_tag}}]({{cloak_release_url}}).** Compare the Mac Stable `0.11.5-1517` disk image (`102 MB`) and installed binary with [SHA256SUMS.txt]({{cloak_sums_url}}) (or verify Windows/Linux Beta releases on GitHub). The Mac app and disk image are signed with Apple Developer ID (team `367G3Z7G3J`) and notarized; Sparkle verifies the Ed25519 update signature. Optional ML-DSA-65 checksum sidecars await interactive key enrollment.

## Hardware & Memory Tiers

| Mode / Workload | Recommended RAM | Approximate Disk / Download | Prompt Rewriter (`5.69 GB`) Needed? |
| --- | --- | --- | --- |
| **NEAR AI TEE / API Cloud Providers** | `8 GB+` | `0 GB` model weights | No (`NEAR` skips rewriter) |
| **Local AI (`Qwen 3.5 4B` MLX + Vision)** | `8 GB+` | `~2.9 GB` | No |
| **Local AI (`Inkling 2 Mini` JANGH2 MLX / Ora GGUF)** | `16 GB+` | `~8.4–10.2 GB` (`~5.6 GB` working RAM) | No |
| **Everyday MoE (`Qwen4-35B-A3B`) / `Qwen 3.8 Flash Next`** | `36–64 GB+` | Model-dependent | No |
| **Opt-in 1-bit Engram GGUF (`DeepSeek-V4.1-Flash-1214`, `0.11.2` Stable)** | `64 GB+` (`~46–48 GB` working) | `232.98–250.40 GB` SSD (5 shards, lazy `mmap`) | No |
| **Tor Cloud / `zkAPI` / Cloud Cloak Incognito / `Pi` VM** | `16 GB+` | `5.69 GB` (`Qwen 3.5 9B`) + VM pack | Yes |

## Use Cases

### Use Case 1: Auditing Release Checksums & Formal Claims Before Deployment
Verify the downloaded DMG or installer against `[SHA256SUMS.txt]({{cloak_sums_url}})`, run `cloak crypto-status --json` to confirm `ML-DSA-65` and hybrid `X25519MLKEM768` posture, and review `TrustProofsSheet` in **Settings → Status & Proofs**.

### Use Case 2: Enforcing Organizational Guardrails Across Developer Machines
Deploy Cloak across macOS, Windows, and Linux engineering laptops with standard **Private Data Mask** + `NewmeanPII` protection (blocking on error), per-app USD caps in Cloak Incognito, and reproducible verification commands from [Trust Boundaries](/docs/trust-boundaries).

### Use Case 3: Tracing Exact Isolation Between Guest MicroVM, Local AI & Wallets
Separate proprietary local documents (**Local Access**, offline only), untrusted external tasks (**Taskmarket Quarantine** / **Guest `Pi` VM**), and shielded funds (**Privacy Pools v2** / `.cloakvault`) into non-overlapping OS trust zones.

## Try combining with…

- [Overview & How Everything Fits Together](/docs/cloak) — high-level map of all 5 Cloak pillars and what's new in `0.10.6`.
- [Trust, Receipts & Audit Roadmap](/docs/cloak/trust-and-receipts) — four-layer formal scope, bounded Observation Receipts, property-matched failover, and live [`/cloak/capabilities.json`](/cloak/capabilities.json).
- [Your Devices & Mobile Companion](/docs/cloak/devices-and-mobile) — device pairing vs. scoped grants, `ApprovalBindingV3` hardware signing, and honest Tailscale/lockdown state.
- [Security Profiles, Tor & Sandboxing](/docs/cloak/settings/security) — deep dive into `Local only`, `Anon only`, `tor 0.4.9.16`, Hyper-V, and Linux `bwrap`/Landlock/KVM.
- [Wallet Security, Encrypted Backups & Recovery](/docs/cloak/wallets) — protect `.cloakvault` keys, Arc (`5042`) bridges, and 30-day `zkAPI` deposits.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Release & artifact anchors:** `{{cloak_version}}`, `{{cloak_tag}}`, `{{cloak_dmg_filename}}`, `{{cloak_sums_url}}`, docs target `{{cloak_docs_release}}`. Zero floating "latest" release URLs.
- **Formal totals (`formal/models` + `formal/lean`):** **`50` TLA+ models (`233` TLC configs)** in `0.11.6` (up from **`47` / `219`** in `0.11.1` and **`44` / `205`** in `0.10.10`), **Lean 4 `CloakPPv2` (`21` theorems, `3` models, `0` `sorryAx`)**, **`6` Z3 SMT checks**, and **`196` trace conformance checks**.
- **Required error/status codes:** `400 secret_blocked` (`0 bytes sent`), `403 security_profile_blocked`, `413 request_too_large` (`8 MiB`), `503 neural_pii_unavailable`, `503 spend_ledger_corrupted`, response header `X-Cloak-Privacy-Mode: degraded-regex-only`.
- **4-state honesty posture (`0.11.6`):** Cloak `0.11.6` is the final frozen legacy release before the GPUI rewrite (**`165` MCP tools** across **`23` authz domains** incl. macOS-only `cloak_aztec_status`, **`22` route definitions** / **`21` cloud routes** / **`20` groups**), adding **MegaETH Gray.ai**, **Arcium Blackthorn**, **Gnosis VPN**, **Monerium**, and **Visa TAP / Work → Visa** (`5` `cloak_visa_*`, alongside `26` `cloak_tm_*`, `8` `cloak_poidh_*`, `6` `cloak_yukon_*`, `+4` `cloak_siwa_*`), plus 10x upgrades across Antseed, Pearl, NEAR AI (E2EE v4 two-stage streaming & `sanitize_near_door_body`), Venice, RAILGUN/PPv2 (`21` Lean 4 theorems, ENSIP-10 over Tor, SIGKILL recovery harness), Bio/Molecule (3-OS 10x), Arkhai (ERC-7730 clear-sign / batch reconcile), Aztec (Revolut zkTLS handoff), Tacit (`cloak_tacit_journal_status`), and Malibu. Until `0.11.6` 3-OS binaries are cut, live downloadable installers remain Mac Stable `0.11.5 (1517)` (`102 MB` DMG, synchronized Beta feed, Homebrew `0.11.5,1517`), Windows 11 `windows-0.11.5` Beta (`219 MB` `.exe` / `269 MB` `.msi` + Tauri minisign `.sig`), and Linux `linux-0.11.5` Beta (Vulkan `llama.cpp`, `x64`/`ARM64` `.deb`/`.rpm`/`.AppImage`). Optional ML-DSA-65 sidecars await interactive key enrollment; third-party external audit not yet completed; `Chutes` Standard HTTPS runs across macOS, Windows, and Linux while `Chutes` E2EE returns `501 chutes_e2ee_not_configured` until wired; `zkAPI` (`Anon Cloud`) is macOS-only; `Darkbloom` macOS 27+ only; `Malibu Host` macOS-only; `Bio & Molecule` non-ZK with `"Rights interpretation: Not computed by Cloak"`; `Malibu` pre-beta credits only (`USDC` payouts not live); `Pearl` excludes L1/mining and reports `Store prompts: Unknown / user declared`; `Aztec Private (zk.money)` (optional `anon_funds_aztec` pack binaries excluded from base DMG), `PQAI Ethereum` (live `hegota-devnet-0` + offline `EIP-8182`), `SEAL (Sepolia)`, `Tacit & STARFISH V2`, and `Zama (Sepolia)` are public testnet/preview rails with mainnet compile-locked off; `RAILGUN` mainnet execution & CoW/Across swaps gated; `Zcash` testnet beta (`mainnet` gated); `ERC-5564` stealth receive/sweep not implemented (do not send funds to `st:` addresses); `USB HID` Gate 2 pending.

</details>
