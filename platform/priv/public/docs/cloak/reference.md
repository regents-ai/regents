> **Updated for Cloak {{cloak_docs_release}} Beta (Mac Stable: 0.10.10)**

This technical reference covers the system architecture, isolated helper processes, formal verification coverage, `cloak` CLI, trust-boundary comparisons, and release verification instructions for **Regents Cloak (`{{cloak_version}}`, tag `{{cloak_tag}}`, docs updated for `{{cloak_docs_release}}`)**.

*Regents Cloak is Regents Labs' open-source desktop app for private AI and private payments (`regents.sh/cloak`, `github.com/regents-ai/cloak`), unrelated to Scroll's Cloak V1, WGAE's Cloak, Cloaked, or in-game items.*

> **Beta & audit status (`{{cloak_version}}`, tag `{{cloak_tag}}`):** Regents Cloak is open-source (MIT) beta software and its privacy protections have not yet undergone an independent third-party cryptographic security audit. Treat built-in wallets as modest working balances, export [`.cloakvault`](/docs/cloak/wallets) backups, and read [Wallet Security, Recovery & 30-Day zkAPI Limit](/docs/cloak/wallets) before moving funds.

> **How everything fits together:** Cloak unifies **Local AI** (offline MLX & `llama.cpp` inference), **Private Cloud AI** (13 distinct provider integrations), **Cloak Incognito** (`127.0.0.1:8742` coding-agent firewall), **Security Settings** (live `Local only` / `Anon only` / `All modes` locking, Tor, and sealed VMs/sandboxes), and **Private Payments** (Privacy Pools v2, RAILGUN, stealth, `x402`, `MPP`, `zkAPI`, Work) inside one auditable host process.

## Overview & Cost Model

Regents Cloak charges **zero subscription fees** and adds **zero inference markup** ([regents.sh/pricing](/pricing)):

| Pillar / Rail | Cost | Payment / Auth | Primary Privacy Boundary |
| --- | --- | --- | --- |
| **Regents Cloak & Local AI** | **$0** (MIT) | None (100% offline once weights download) | Zero network egress during inference (`Local Mode only` access) |
| **Private Cloud AI (13 Providers)** | Direct provider cost | Keyless crypto (`Base USDC x402`, `Tempo USDC.e MPP`, `Ethereum ETH zkAPI`, `Base $OPG`), OAuth PKCE (`Orbio`), or BYO API key | Per-provider verification badge (`Hardware TEE`, `OHTTP`, `ML-KEM-768 E2EE`, `Standard`) + optional Tor + **Private Data Mask** + optional `Local Rewriter` |
| **Cloak Incognito (`127.0.0.1:8742`)** | **$0** Local or direct Cloud cost | Scoped `cloak-<64 hex>` keys (SHA-256 stored) | **Private Data Mask** (`400 secret_blocked`, `0 bytes sent`) + `SpendLedger` + `ShieldedGrantLedger` |
| **Private Funds (Beta)** | On-chain gas + relayer fees | Self-custodial keys (`Keychain` / `DPAPI` / `oo7`) | `Privacy Pools v2` live-capable (`ppUSDC`/`ETH`), `RAILGUN` preview/stealth, `Zcash` testnet beta, `Kohaku`/`PQ-Frames` strictly dev-gated |
| **Work (`Darkbloom` / `Taskmarket`)** | Earn (`0%` Cloak cut on Darkbloom; `x402` USDC on Taskmarket) | Dedicated `wallet.seal` / `console.darkbloom.dev` | `--me-first` QoS, Margin Guard, 3-layer Disclosure Firewall, Submission Quarantine, gasless Tor `Work → Private` bridge |

## Architecture & Process Isolation

Regents Cloak isolates heavy inference, hardware attestation, Tor networking, ZK proving, and wallet custody across narrow OS process boundaries:

- **Sandboxed Local AI Workers (`RewriterKit` Framed Binary IPC):**
  - `cloak-worker-vmlx`: Apple Silicon MLX inference with RAM-only (or optional encrypted-persisted) paged KV prefix caching (`macOS`).
  - `cloak-worker-nano`: Zig + Metal `nanoattention` (`DFlash 2` / compact fast tiers).
  - `cloak-rewriter-llama`: `llama.cpp` (`Metal` / `CUDA` / `ROCm` / `Vulkan` / `CPU`) + `libmtmd` vision + grammar-constrained `Qwen 3.5 9B` (`5.69 GB`) Local Rewriter. None link an HTTP server.
- **Native Rust Security, Firewall, Attestation & Wallet Core (`cloak-core` / `wallet/engine`):**
  - `cloak-near`: Verifies Intel TDX DCAP quotes (`dcap-qvl`, `app_compose` pinned measurements, rollback defense) and NVIDIA/Intel Trust Authority `PS384` verdicts over `rustls` TLS 1.3 (preferring hybrid `X25519MLKEM768`, opt-in fail-closed `require_pq`), sealing prompts with **E2EE v4**.
  - **Private Data Mask & `NewmeanPII`:** Deterministic credential catcher + Rewrite/Rehydration placeholders + opt-in `NewmeanPII` NER (`12.1 MB`, SHA-256 verified) + fail-closed `SpendLedger` + `ShieldedGrantLedger`.
- **Bundled Tor Daemon (`tor 0.4.9.16`) & Instant Cover Traffic:** Listens strictly on an owner-only Unix SOCKS5 socket (`IsolateSOCKSAuth`, remote DNS). Live Cover Traffic fires ~3 fetches/min from a 58-URL pool on fresh circuits, logged to `0o600` `cover-log.jsonl` (instant ON/OFF with zero restarts).
- **Per-OS Sealed MicroVM / Sandbox Isolation:**
  - **macOS:** Ephemeral NIC-less `Virtualization.framework` `arm64` Linux microVM (`2048 MiB` boot demand-paged RAM reclaiming via `virtio-balloon` to `512 MiB` idle floor, zero virtual NICs, `vsock:9050` egress to host Tor, `1 GiB` LUKS2 `pay/disk.img`, embedded `Pi` sandbox over `vsock:8030`).
  - **Windows (`11 x64`, `windows-0.11.0-beta.1`):** Tauri v2 + Windows Job Objects + DPAPI + Hyper-V `amd64` Sealed VM isolation (where enabled) + signed `windows/beta-update.json` feed (Windows P2P model sharing remains off).
  - **Linux (`x64` & `ARM64`, `linux-0.11.0-beta.1`):** `bubblewrap` (`bwrap`) + **Landlock LSM** worker sandboxing (including opt-in confined P2P model sharing on **Landlock ABI 4+ / Linux 6.7+**, with HTTPS default) + Freedesktop Secret Service (`oo7`) + `systemd --user` expiry timers + Firecracker/KVM sealed microVM architecture.
- **Slim App + Verified On-Demand Runtime Packs:** Heavy runtimes stay outside the slim Apple-notarized installer (`{{cloak_dmg_filename}}`, SHA-256-pinned): **`vmlx`**, **`linux_vm`**, **`91 MB` `anon_funds_ppv2`** (`@0xbow/privacy-pools-v2-sdk@1.1.0`, `PROD_EXCLUSION_OK` keeps JS, Node, and ZK binaries cleanly out of `Cloak.app`), and **`orbio_incognito`** (Apple-notarized sandboxed zero-network Orbio Incognito E2EE worker), plus optional **`anon_funds_zcash`** for Zcash Testnet Beta.

## Security Profiles (Master Switchboard)

Configure live in the left-rail Security Pill or **Settings → General → Allowed connections**:

- **`Local Mac only` / `Local only`:** Permits Local AI, loopback `127.0.0.1` servers, Local Access, Voice Notes, Projects, Offline Packs, Cloak Incognito `Local ($0)`, and Darkbloom `Local Only`. Hard-blocks all cloud Chat modes, cloud Cloak Incognito routes (`HTTP 403 security_profile_blocked`), wallet RPCs, Tor/VM startup, Remote MCP leases (`cloak-rmcp-…`), Sparkle/Tauri update probes, and Darkbloom `Network + Local`.
- **`zkAPI only` / `Anon only`:** Permits Local AI + **Anon Inference (`zkAPI`)** with Tor, Cover Traffic, and Local Prompt Rewriter locked **ON**; restricts Cloak Incognito to `Local ($0)` and `zkAPI Anon`.
- **`Cloud allowed` / `All modes`** *(default)*: Unlocks all 13 Private Cloud AI providers, Smart Failover, Private Funds, Taskmarket, Darkbloom, and Remote MCP.

### Direct Cloud AI vs. With Cloak

Instead of sending your IP address, account key, and raw credentials directly from every chat app, coding agent, or script to cloud models, Cloak puts explicit local layers between your computer and external inference providers:

| Dimension | Direct cloud AI (`IP + account + style`) | With Cloak (`Shield · Rewritten · Tor`) |
| --- | --- | --- |
| **Callers** | Chat app, Coding agent, or Your app calling cloud APIs directly | Chat, Pi VM agent, and Cloak Incognito API (`127.0.0.1:8742`) |
| **Secret & PII protection** | Raw prompt sent directly to provider | **Private Data Mask** (Fail-closed): pre-send credential check + Rewrite + Rehydration placeholders + opt-in `NewmeanPII` |
| **Writing-style fingerprint** | Raw phrasing sent directly | **Local Rewriter** (On-device): `Qwen 3.5 9B` style paraphrase while preserving paths, code, and identifiers verbatim |
| **Network, account & spend isolation** | Account key + IP attached to every request | **Isolated**: NIC-less Linux microVM / sandboxing · Per-chat Tor circuits · Per-app routing & failover · fail-closed Spend Guardrails |

See [Trust Boundaries](/docs/trust-boundaries) for the complete evidence taxonomy and threat-model matrix.

## Mode 2: Private Cloud Inference (NEAR, Venice, Boundless & zkAPI)

Cloak `0.10.6` unifies **13 Private Cloud AI providers** with a **6-tag mode-first privacy taxonomy** (`Unlinkable`, `Anon Net`, `E2EE`, `Attested`, `ZDR`, `Standard`)—with **Anon Inference (`zkAPI`)**, **NEAR AI TEE**, **Boundless (Tempo `USDC.e`)**, and **Venice (Base `USDC`)** joined by **Surplus**, **Orbio Suite**, **OpenGradient**, **Chutes** (macOS & Linux only), **Prime Intellect**, **OpenRouter**, **Engy (SN53)**, **DeepInfra**, and **AkashML**. See the dedicated [Cloud AI Overview](/docs/cloak/cloud) and individual provider pages for each provider's exact encryption, verification, retention, and payment guarantees.

## Inference Serving (Darkbloom)

On **Apple silicon Macs running macOS 27+**, **Work → Darkbloom** verifies `~/.darkbloom/bin/darkbloom` (`Team ID SLDQ2GJ6TL`), exposes **Off / Local Only / Network + Local**, enforces `--me-first` **Instant Handoff** + kernel-event **Mac QoS Guardrails** (`On Battery`, `Thermal`, `Quiet Hours`), takes `0%` Cloak cut, and routes earnings over Tor into Private Funds. Read the full [Darkbloom Guide](/docs/cloak/work/darkbloom) (plus [Taskmarket](/docs/cloak/work/taskmarket) and [Antseed](/docs/cloak/work/antseed)).

## Privacy Boundaries: What Each Layer Actually Does

| Layer | Where it runs | What it actually does | Honest limit |
| --- | --- | --- | --- |
| **Local Rewriter (`Qwen 3.5 9B`)** | On-device (`llama.cpp`, `5.69 GB`), before Tor cloud rails, Pi Agent, and Tor Connected Apps | Paraphrases `role == "user"` style, filler, and phrasing with GBNF grammar; **fails closed** on error | Does **not** redact secrets or PII by itself—keeps paths, names, code, URLs, and numbers verbatim. Skipped on `Local ($0)` and `NEAR TEE` |
| **Universal Privacy Shield (`Private Data Mask`)** | On-device pre-send across Cloud Chat, Cloak Incognito, Pi Agent VM, and Taskmarket | Layer 1: blocks credentials **pre-send (`0 bytes sent`, `HTTP 400 secret_blocked`)**. Layer 2: reversible placeholder Rewrite + Rehydration (restoring prose only, **never** inside `tool_calls`). Layer 3: opt-in `NewmeanPII` (`12.1 MB`, SHA-256 verified) fail-closed by default | Unloaded/errored `NewmeanPII` halts cloud sends (`503 neural_pii_unavailable`) unless you explicitly choose **Degraded (regex-only)** (response header `X-Cloak-Privacy-Mode: degraded-regex-only`). Skipped on `Local ($0)` |
| **Local Access** | Strictly **`Local Mode only`** (`Local AI` offline chat) | Supplies opt-in Library folders, PDFs/OCR, Local Voice, Portable Profile, Memory (`USER.md`/`MEMORY.md`), Projects, and OS Calendar/Reminders/Contacts | **Zero** code path exists from Local Access to Cloud Chat, Pi Agent VM, or Cloak Incognito (even on `Local ($0)`). Pending attachments clear automatically when switching away |
| **Spend Guardrails (`SpendLedger`)** | On-device host gate for all paid routes & Cloak Incognito apps | Enforces per-request, daily, and calendar-month USD ceilings across restarts; quarantines corrupted receipts to `.corrupt-*.json` and drops budget to `$0` (`503 spend_ledger_corrupted`) | Local caps track requests through Cloak only—external scripts hitting your API key directly are outside Cloak's meter |

## Check a Sealed VM job record

The Mac preview can save a signed record of a Sealed VM job. If recording fails, the job result stands. To check a saved record offline, run `cloak record verify <file>` with the path to the JSON file.

## Formal Verification Suite (`0.10.6`) & CLI Reference

Open **Settings → Status & Proofs** (`⌘,`) or run `cloak verify` / `cloak crypto-status --json` to inspect live posture:

- **Formal Verification Scope (CI-checked in `regents-ai/cloak/formal`):**
  - **`43` TLA+ Models (`199` TLC configs):** Covering `SecurityProfile`, `CloakDoor` & `ShieldedGrantLedger`, `OpenGradientOhttpAndX402`, `OrbioOAuthAndPrivateText`, `PrivacyPoolsV2Lifecycle`, `PrivacyPoolsWorkerAndReconcile`, `EphemeralAllocationAndAck`, `ZcashWalletLifecycle`, `PqFramesAccountLifecycle`, `ShieldedWalletLeanPcs`, `DarkbloomAndSglQoS`, `TaskmarketSupervisionGate`, `TaskmarketExecutionAndGuardrails`, `TaskmarketArtifactUpload`, `TaskmarketOpPaymentIntent`, `RegentsAccountLink`, and more—pairing positive safety invariants with deliberate negative mutation checks.
  - **Lean 4 Proofs (`CloakPPv2`):** **`13` machine-checked theorems (`0` `sorryAx`)** across `SpentNullifierMonotonicity.lean` and `ValueConservation.lean` proving replay-resistance across verifier upgrades and integer BN254 value conservation.
  - **`6` Z3 SMT Checks:** Verifying guest microVM firewall, containment, and policy non-bypass properties.
- **Bundled `cloak` CLI (`--json` on every subcommand):**
  - macOS path: `/Applications/Cloak.app/Contents/MacOS/cloak` (`sudo ln -sf /Applications/Cloak.app/Contents/MacOS/cloak /usr/local/bin/cloak`). Linux packages install `/usr/bin/cloak`; Windows ships `cloak.exe`.
  - Commands: `cloak status`, `cloak start`, `cloak pause`, `cloak resume`, `cloak stop`, `cloak verify`, `cloak doctor`, `cloak crypto-status`, `cloak verify-release --checksums <file> --signature <sig>`, `cloak models check <file.gguf>` (advisory GGUF verification on Windows & Linux `0.11.0-beta.1`), `cloak siwa …` (native SIWA identity, pairing & grant-controlled typed signing), `cloak taskmarket …`, and `cloak mcp-bridge`.
- **Verify [Release {{cloak_tag}}]({{cloak_release_url}}).** Compare the Mac Stable disk image and installed binary with [SHA256SUMS.txt]({{cloak_sums_url}}) (or verify [Mac 0.11.0 Beta (985)](https://github.com/regents-ai/cloak/releases/tag/0.11.0-985) on the separate Beta feed `app/beta-appcast.xml`, [Windows 0.11.0-beta.1](https://github.com/regents-ai/cloak/releases/tag/windows-0.11.0-beta.1), or [Linux 0.11.0-beta.1](https://github.com/regents-ai/cloak/releases/tag/linux-0.11.0-beta.1)). The Mac app and disk image are signed with Apple Developer ID (team `367G3Z7G3J`) and notarized. Sparkle verifies the update signature. The optional ML-DSA-65 signature on the checksum files is inactive.

## Hardware & Memory Tiers

| Mode / Workload | Recommended RAM | Approximate Disk / Download | Prompt Rewriter (`5.69 GB`) Needed? |
| --- | --- | --- | --- |
| **NEAR AI TEE / API Cloud Providers** | `8 GB+` | `0 GB` model weights | No (`NEAR` skips rewriter) |
| **Local AI (`Qwen 3.5 4B` MLX + Vision)** | `8 GB+` | `~2.9 GB` | No |
| **Local AI (`Inkling 2 Mini` JANGH2 MLX / Ora GGUF)** | `16 GB+` | `~8.4–10.2 GB` (`~5.6 GB` working RAM) | No |
| **Everyday MoE (`Qwen4-35B-A3B`) / `Qwen 3.8 Flash Next`** | `36–64 GB+` | Model-dependent | No |
| **Tor Cloud / `zkAPI` / Cloud Cloak Incognito / `Pi` VM** | `16 GB+` | `5.69 GB` (`Qwen 3.5 9B`) + VM pack | Yes |

## Use Cases

### Use Case 1: Auditing Release Checksums & Formal Claims Before Deployment
Verify the downloaded DMG or installer against `[SHA256SUMS.txt]({{cloak_sums_url}})`, run `cloak crypto-status --json` to confirm `ML-DSA-65` and hybrid `X25519MLKEM768` posture, and review `TrustProofsSheet` in **Settings → Status & Proofs**.

### Use Case 2: Enforcing Organizational Guardrails Across Developer Machines
Deploy Cloak across macOS, Windows, and Linux engineering laptops with standard **Private Data Mask** + `NewmeanPII` fail-closed policies, per-app USD caps in Cloak Incognito, and reproducible verification commands from [Trust Boundaries](/docs/trust-boundaries).

### Use Case 3: Tracing Exact Isolation Between Guest MicroVM, Local AI & Wallets
Separate proprietary local documents (**Local Access**, offline only), untrusted external tasks (**Taskmarket Quarantine** / **Guest `Pi` VM**), and shielded funds (**Privacy Pools v2** / `.cloakvault`) into non-overlapping OS trust zones.

## Try combining with…

- [Overview & How Everything Fits Together](/docs/cloak) — high-level map of all 5 Cloak pillars and what's new in `0.10.6`.
- [Security Profiles, Tor & Sandboxing](/docs/cloak/settings/security) — deep dive into `Local only`, `Anon only`, `tor 0.4.9.16`, Hyper-V, and Linux `bwrap`/Landlock/KVM.
- [Wallet Security, Encrypted Backups & Recovery](/docs/cloak/wallets) — protect `.cloakvault` keys, Arc (`5042`) bridges, and 30-day `zkAPI` deposits.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Release & artifact anchors:** `{{cloak_version}}`, `{{cloak_tag}}`, `{{cloak_dmg_filename}}`, `{{cloak_sums_url}}`, docs target `{{cloak_docs_release}}`. Zero floating "latest" release URLs.
- **Formal totals (`formal/models` + `formal/lean`):** **`43` TLA+ models (`199` TLC configs)**, **Lean 4 `CloakPPv2` (`13` theorems, `0` `sorryAx`)**, **`6` Z3 SMT checks**.
- **Required error/status codes:** `400 secret_blocked` (`0 bytes sent`), `403 security_profile_blocked`, `413 request_too_large` (`8 MiB`), `503 neural_pii_unavailable`, `503 spend_ledger_corrupted`, response header `X-Cloak-Privacy-Mode: degraded-regex-only`.
- **4-state honesty posture:** Mac Stable `0.10.10 (919)` (Homebrew `0.10.8 (774)`), Mac Beta `0.11.0 (985)` on separate Beta feed, and Windows/Linux `0.11.0-beta.1`; third-party external audit not yet completed; Linux confined P2P model sharing requires Landlock ABI 4+ (Linux 6.7+) while Windows P2P remains off; `Chutes` macOS/Linux only; `Darkbloom` macOS 27+ only; `Antseed` Use/Colony/Serve Mac-only (read-only Antscan Network browsing on Windows/Linux `0.11.0-beta.1`); `RAILGUN` swaps/AI-execution quote-preview gated; `Zcash` testnet beta (`mainnet` gated); `USB HID` Gate 2 pending; `Kohaku`/`PQ-Frames`/`LeanPCS` dev-gated (`-DCLOAK_SHIELDED_WALLET_DEV`, `0` prod symbols).

</details>
