> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

Regents Cloak is a free, open-source desktop app inspired by Vitalik's ['paranoid mode'](https://x.com/VitalikButerin/status/2111046730959433793). Run AI locally, connect coding tools through Cloak Incognito and choose when to use a cloud provider.

Check the [download page](/cloak/download) for the version available on your platform, read [honest comparisons vs. Llama.app, Unsloth, Official Websites, and RailOxide Wallet](/cloak/vs), or inspect [release notes](/changelog/cloak) for each desktop build.

Agents can use the [Cloak manifest](/cloak/capabilities.json) to check routes and capability status. Its `sourceTargets` describe source versions, and its `releases` snapshot can lag behind published builds. Use the [download page](/cloak/download) for current installer tags and checksums. A feature marked `source` still needs evidence that it shipped and worked on that platform.

## Top Stories (Human + Agent)

Cloak brings local models, coding-agent protection, supervised work, and private funds into one desktop app where your agents do the heavy lifting and you keep one clear switch over privacy and money.

1. **Hand off work between your agents completely offline (`Apps → Agent Home`):** Save approved folders, private terms, and notes once in a **Project Context Pack** (macOS `0.11.0-1188` Beta; `cloak home` CLI and backend live on Windows and Linux). Claude Code can rehearse a handoff without overwriting workspace files; Cloak scans it locally for secrets, lets you approve the exact bytes, writes a signed owner-only (`0600`) file, and verifies it before Codex reads a word—even in **Local only** mode.
2. **Let agents propose, while one privacy switch rules every tool (`Apps → Cloak Incognito`):** Wire up to 14 coding tools through `127.0.0.1:8742` without scattering API keys across dotfiles. Every connected tool obeys one live **Allowed connections** switch (**Local only**, **Anon only** on macOS, **All modes**, **Pause apps**, or **Offline Session**). Proposals from every connected tool land in one **Proposals Inbox**, and tightening your privacy posture immediately turns older proposals **Stale** so nothing executes out of date. *Honest external-agent boundary:* Cloak controls inference traffic through `127.0.0.1:8742` and context calls through `/v1/context/mcp`, while an external coding agent's own host shell commands, filesystem reads, and direct non-proxy network activity remain outside Cloak's inference proxy.
3. **Run local AI, private work, and private funds from one calm shell:** Pick a hardware-matched local model (`vmlx-worker` / `llama-worker` / `nano-worker`, zero Python) or sync an Ed25519-verified [OpenFace Model Swarm](/docs/cloak/local/openface-swarm) snapshot offline. Step up to **Private Cloud** or supervised **Work** ([Taskmarket](/docs/cloak/work/taskmarket), [Darkbloom](/docs/cloak/work/darkbloom), [Bio & Molecule](/docs/cloak/work/bio-molecule), [Yukon](/docs/cloak/work/yukon), [Malibu](/docs/cloak/work/malibu), [Arkhai SCM](/docs/cloak/work/arkhai), [IMD](/docs/cloak/work/imd), [POIDH](/docs/cloak/work/poidh)) only when you choose, move earnings through [Privacy Pools v2](/docs/cloak/private/privacy-pools-v2) over Tor, and pair [Regents Mobile](/docs/cloak/devices-and-mobile) (iOS and Android) to monitor jobs or approve high-trust actions with biometrics. Open the **Regents** sphere (`⌘⌥7` / `Ctrl+Alt+7`) to check Today, agent identities (SIWA), and mobile pairing under the same security switch.

## How Cloak's Five Pillars Work Together

Every screen in Cloak maps cleanly to the left navigation rail inside the main window (`⌘⌥1`–`⌘⌥6` on macOS, `Ctrl+Alt+1`–`6` on Windows and Linux):

| Pillar | Where it lives in Cloak | What it does | How it connects to the other pillars |
| --- | --- | --- | --- |
| **1. Local AI** | **Chat** (`Local`) & **Local** workspace (`Models`, `Swarm`, `Benchmarks`, `Files`, `Notebooks`, `Voice & Media`, `Inbox & Profile`, `Offline Packs`) | Runs hardware-matched MLX and `llama.cpp` GGUF models, [OpenFace / Model Swarm + Pirate Face](/docs/cloak/local/openface-swarm), [Cloak Benchmarks](/docs/cloak/local/benchmarks), first-class **marimo Notebooks**, local **`BioEmu2-MLX`**, voice, Library RAG, Memory (`USER.md`/`MEMORY.md`), Projects, and Offline Packs completely on-device. | Supplies `$0` local models to **Chat**, **`Local ($0)`** Connected Apps, Voice Notes summarization, and `$0` **Taskmarket** work—with **zero** cloud code path to your Local Access folders. |
| **2. Private Cloud AI** | **Chat** (Cloud picker) & **Cloud AI** workspace (`Overview` and provider tabs) | Connects per thread across **`22` route definitions (`1` local + `21` cloud routes across `20` groups in `0.11.6`)**: core cloud providers (**Anon Inference `zkAPI`**, **NEAR AI E2EE v4 two-stage streaming**, **Boundless**, **Venice**, **Surplus**, **Orbio**, **OpenGradient**, **Chutes**, **Prime Intellect**, **OpenRouter**, **Engy**, **DeepInfra**, **AkashML**, and **[Phala](/docs/cloak/cloud/phala)**) plus **[Pearl 10x](/docs/cloak/cloud/pearl)**, **[Arcium Blackthorn](/docs/cloak/cloud/blackthorn)**, **[MegaETH Gray.ai](/docs/cloak/cloud/gray)**, **[Malibu 10x](/docs/cloak/work/malibu)** (pre-beta credits only), and **[Antseed 10x](/docs/cloak/work/antseed)** (`DoorRoute::Antseed` P2P buyer). | Reuses the same Cloak Incognito policy engine, **1-Click Paranoid Mode**, **Private Data Mask**, **Local Rewriter** (`Qwen 3.5 9B`), Tor circuits, and **Credits / Cross-Rail Bridge**. |
| **3. Cloak Incognito & Personal Agent Home** | **Apps** workspace (`http://127.0.0.1:8742`) + **Regents** (`⌘⌥7` / `Ctrl+Alt+7`) | Exposes one localhost Anthropic + OpenAI + Context/Domain MCP gateway (**`165` MCP tools across `23` authz domains**, incl. macOS-only `cloak_aztec_status`, `26` `cloak_tm_*`, `5` `cloak_visa_*`, `8` `cloak_poidh_*`, `6` `cloak_yukon_*`, `5` `cloak_blackthorn_*`, `4` `cloak_gray_*`, `4` `cloak_gnosis_vpn_*`, `4` `cloak_monerium_*`, `+4` `cloak_siwa_*`, `cloak_swarm_*`, `cloak_antseed_*`, `cloak_imd_*`, `cloak_darkbloom_*`, `cloak_bio_*`, plus `GET /v1/cloak/paranoid/status`) for 14+ coding tools alongside **Unified Cross-App Agent Proposals**, colored 13-block Regents Crowns & **All Apps** gallery, native virtualized scrolling, and `macosx26.0.0` Metal shaders with `0%` GPU occlusion pause. | Intercepts leaked credentials **pre-send (`0 bytes sent`)**, masks PII reversibly, enforces per-app USD caps, and enforces **`PolicyEpoch`** across every proposal and agent handoff. |
| **4. Security Settings, Tor & Paranoid Mode** | Left-rail Security Pill + **Settings → General**, **Advanced**, **Status & Proofs** | Enforces **1-Click Paranoid Mode Phase 2** (5 Vitalik pillars, local-first prompt rewriting, Tor & bounded cover traffic lock, zkAPI privacy receipts), three master Security Profiles (`Local only`, `Anon only` Tor-only, `All modes`) + **`Strict Offline Session`** via **`PolicyEpoch`**, offline-first **Local PQC Audit** (`Local → Secrets & SSH`), NIC-less Sealed Linux MicroVMs (APFS `clonefile` saves `-270..570 MiB` VM boot RAM), `50` TLA+ models (`233` configs), and `4` SHA-256-pinned on-demand runtime packs. | Governs every subsystem at once inside `Supervisor` and `cloak-door`: turning on `Local only` or `Strict Offline Session` immediately blocks cloud chats, cloud tool calls, PhoneHandoff LAN binds, Remote MCP, wallets, and idle network serving. |
| **5. Work & Science** | **Work** (`⌘⌥6` / `Ctrl+Alt+6`) | Run [Darkbloom 10x](/docs/cloak/work/darkbloom) (macOS 27+), [Taskmarket](/docs/cloak/work/taskmarket), [Native Antseed Colony](/docs/cloak/work/antseed), [Bio & Molecule + marimo + BioEmu2-MLX](/docs/cloak/work/bio-molecule), [Yukon Research Workbench](/docs/cloak/work/yukon), [Malibu](/docs/cloak/work/malibu), [Arkhai SCM](/docs/cloak/work/arkhai), [IMD Phase 2C/2D](/docs/cloak/work/imd), and [POIDH 10x](/docs/cloak/work/poidh). | Availability depends on OS and connection settings; every integration carries explicit honesty disclosures and unified human/agent action graphs. |

## Cloak `0.11.7` for Mac and current desktop installers

- **Mac Stable and Beta** both ship [Mac 0.11.7 Stable (1636)](https://github.com/regents-ai/cloak/releases/tag/0.11.7-1636) for Apple silicon. Homebrew installs the same build (`0.11.7,1636`). The release includes a `107 MB` Apple-notarized DMG, four on-demand runtime packs and verified ML-DSA-65 signatures for both checksum files.
- **Windows 11 & Linux `0.11.5` Beta (`windows-0.11.5` & `linux-0.11.5`, current live downloads):** [Windows (`windows-0.11.5`)](https://github.com/regents-ai/cloak/releases/tag/windows-0.11.5) (native `x64` Setup `219 MB` `.exe` & `269 MB` `.msi`, Tauri minisign `.sig`, signed `windows/beta-update.json`, plus native `spawn_in_appcontainer` worker confinement) and [Linux (`linux-0.11.5`)](https://github.com/regents-ai/cloak/releases/tag/linux-0.11.5) (Vulkan `llama.cpp`; DEB and RPM for x64 and ARM64, AppImage for x64 only) remain available while their `0.11.6` installers are queued.
- **Cloak `0.11.6`** reached its three-platform source freeze on **2026-12-17** with **`165` MCP tools** across **`23` authz domains** (including macOS-only `cloak_aztec_status`), **`22` route definitions** (`1` local + `21` cloud routes / `20` groups), **`50` TLA+ models (`233` configs)**, **`21` Lean 4 `CloakPPv2` theorems** (`3` models, `0` `sorryAx`), **`6` Z3 checks**, and **`196` trace checks**. It added **[MegaETH Gray.ai](/docs/cloak/cloud/gray)**, **[Arcium Blackthorn](/docs/cloak/cloud/blackthorn)**, **[Gnosis VPN](/docs/cloak/private/gnosis-vpn)**, **[Monerium](/docs/cloak/private/monerium)**, and **Visa TAP / Work → Visa** (`5` `cloak_visa_*`), plus 10x upgrades across Antseed, Pearl, NEAR AI, Venice, Taskmarket (`26` `cloak_tm_*`), RAILGUN/PPv2, Bio/Molecule, Arkhai, Aztec, Tacit, and Malibu. See the [release notes](/changelog/cloak) and [downloads](/cloak/download) for each platform.

### Using gallery cards and the Work sidebar on Mac

In **Cloud**, **Work**, **Private** and **Regents**, hover over a card or focus it with the keyboard to reveal the pin toggle, external link arrow and **Open** button. A blue notch stays visible in the upper-right corner of every pinned card.

In **Work**, **Pinned** replaces **Pinned & Active**. Only integrations you pin appear there. A blue dot beside an integration means you have something to review. Click the dot to open the first pending notification or proposal.

## Updating from an earlier Mac release

Choose **Cloak → Check for Updates**. Both Stable and Beta offer **0.11.7 (1636)**. If checks are paused, [download Cloak for Mac](/cloak/download/mac). Follow the [installation guide](/docs/cloak/install) to verify the new build.

## Platform Support & Feature Availability

Cloak shares one Rust core (`cloak-core`, `cloak-door`, `wallet/engine`) across desktop operating systems while adapting UI, sandboxing, and accelerators to each OS:

> **Scope & Platform Honesty (Common Desktop Release Contract):** A shared Rust backend does **not** establish 3-OS parity where desktop UI or installers are missing. Cloak separates **portable 3-OS capabilities** (Local AI, Cloak Incognito `:8742`, cross-OS Cloud routes including NEAR AI, Phala, Venice, Surplus, OpenGradient, and Chutes Standard HTTPS, Privacy Pools v2 core, and Taskmarket core) from items **excluded from the 3-OS common support promise today**:
> - **macOS-only:** `zkAPI` (`Anon only` / Anon Cloud), **Darkbloom** host serving (`macOS 27+`), **Malibu Host**, **POIDH**, **IMD**, and full **Antseed** Serve/Colony.
> - **Specialized science & simulated/unvalidated markets:** **Bio / Molecule / BioEmu2-MLX / marimo Notebooks**, simulated **Arkhai SCM**, **Yukon**, and **Pearl** (pending live-key QA).
> - **Public testnet/preview rails in Mac `0.11.7 (1636)` (mainnet compile-locked off):** **PQAI Ethereum** (live `hegota-devnet-0` manifest & offline `EIP-8182` verifier), **SEAL (Sepolia)**, **Tacit & STARFISH V2**, and **Zama (Sepolia)**.
> - **Public preview / mainnet-locked / incomplete financial rails:** **Aztec Private preview (`zk.money`)** (public testnet preview in `0.11.6`; optional `anon_funds_aztec` pack binaries remain excluded from base `Cloak.app` DMG and mainnet is compile-locked off), **PQAI Ethereum / SEAL (Sepolia) / Tacit & STARFISH V2 / Zama (Sepolia)** (mainnet locked), **CoW / Across** mainnet, **Zcash** mainnet, **RAILGUN** mainnet, **Hardware HID** live I/O, and **`ERC-5564` stealth address receive/sweep** (do **not** send funds to `st:` stealth addresses — scanning and sweeping are not implemented yet).

> **Windows Note:** **Windows 11 (`x86_64`)** ships as a Tauri v2 desktop app (`Regents Cloak`) supporting Local GGUF (`CUDA`, `Vulkan`, CPU `llama.cpp`), Cloak Incognito (`127.0.0.1:8742`), Tor, DPAPI wallet sealing, Windows Hello, Windows Speech Recognition offline dictation + **Supertonic 3** ONNX TTS, Privacy Pools v2 core, Taskmarket core, and 13 cross-OS cloud providers including **Chutes Standard HTTPS** (**Chutes E2EE** blocks requests with `HTTP 501 chutes_e2ee_not_configured` on all OSes until wired; **`zkAPI`**, **Darkbloom**, and **Malibu Host** are macOS-only).

> **Linux Note:** Cloak offers `.deb` and `.rpm` packages (`x64` and `ARM64`, targeting Ubuntu 24.04 LTS / Fedora 41+ with kernel `>= 6.7`) and a portable AppImage (`x64` only). Linux features include `CUDA`, `ROCm`, `Vulkan`, and CPU `llama.cpp`, `bubblewrap` + **Landlock ABI v4** worker sandboxing, Freedesktop Secret Service (`oo7` / GNOME Keyring / KWallet) key storage, Polkit, **Supertonic 3** ONNX TTS (microphone STT transcription is currently macOS and Windows only), Privacy Pools v2 core, Taskmarket core, and 13 cross-OS cloud providers including **Chutes Standard HTTPS** and **Phala** (**Chutes E2EE** blocks with `501` on all OSes; **`zkAPI`**, **Darkbloom**, and **Malibu Host** are macOS-only).

> **Mobile** — Follow the [iPhone guide](/docs/iphone) for the current TestFlight build. For Android, use the Android link on the [download page](/cloak/download). Phone models, desktop pairing and desktop Work providers have separate requirements.

| Capability | macOS (Apple silicon, 15+; Speech 26+) | Windows 11 (`x86_64`) | Linux (`x64` / `ARM64`, kernel `>= 6.7`) | iOS / Android Companion |
| --- | --- | --- | --- | --- |
| **Local LLM runtime** | `vmlx-swift` MLX, `llama.cpp` Metal, `nanoattention` | `llama.cpp` (CUDA/Vulkan/CPU) | `llama.cpp` (CUDA/ROCm/Vulkan/CPU) | MLX (iOS 8 GB+) / LiteRT-LM (Android) |
| **Local AI (`Chat`, `Files`, `Projects`, `Memory`)** | Full | Full | Full | Paired chat & mobile RAG/models |
| **Voice Notes & Dictation** | Apple `SpeechAnalyzer` (`macOS 26+`) + Supertonic 3 CoreML | Windows Speech + Supertonic 3 ONNX | Supertonic 3 ONNX TTS (STT on macOS/Win) | System voice / paired |
| **Private Cloud AI (Providers)** | 13 cross-OS providers (incl. [Phala](/docs/cloak/cloud/phala) & Chutes Standard HTTPS; E2EE returns `501` until wired) + **macOS-only `zkAPI`**; [Pearl](/docs/cloak/cloud/pearl) & [Malibu](/docs/cloak/work/malibu) | 13 cross-OS providers (incl. Chutes Standard HTTPS; E2EE returns `501` until wired; **`zkAPI` macOS-only**) | 13 cross-OS providers (incl. Chutes Standard HTTPS & Phala; E2EE returns `501` until wired; **`zkAPI` macOS-only**) | Venice & Boundless + Desktop relay |
| **Cloak Incognito (`127.0.0.1:8742`)** | Full (`14+` tools, Agent Home GUI, Unified Proposals, `PolicyEpoch`, Hermes, MCP) | Full (`cloak-door` + `cloak home` CLI; Agent Home GUI in progress) | Full (`bwrap` + Landlock + `cloak home` CLI; Agent Home GUI in progress) | Connects to desktop over E2EE tunnel |
| **Sealed Sandbox VM / Isolation** | `Virtualization.framework` NIC-less VM (APFS `clonefile` `-270..570 MiB` RAM) | `cloak-win-sandbox` AppContainer + Job Objects | `bwrap` + Landlock ABI 4+ | OS app sandbox |
| **Private Funds (Experimental / Beta)** | PPv2 core (Base/Eth/Sepolia), RAILGUN preview (`Test Chain`/`Sepolia`; mainnet locked), ZEC testnet, public Aztec (`zk.money`) / PQAI / SEAL / Tacit / Zama previews (mainnet locked; optional Aztec pack binaries excluded from base DMG); `ERC-5564` receive/sweep not implemented | Shared `wallet/engine` Rust core + PPv2 Tor ENS; mainnet/dev rails gated | Shared `wallet/engine` Rust core + PPv2 Tor ENS; mainnet/dev rails gated | Face ID / biometric co-signing |
| **Work & Science** | [Taskmarket](/docs/cloak/work/taskmarket) (3-OS core); Mac-only/specialized: [Darkbloom](/docs/cloak/work/darkbloom) (`macOS 27+`), [Malibu](/docs/cloak/work/malibu), [Bio/Molecule/marimo](/docs/cloak/work/bio-molecule), [Antseed](/docs/cloak/work/antseed), [Yukon](/docs/cloak/work/yukon), simulated [Arkhai SCM](/docs/cloak/work/arkhai), [IMD](/docs/cloak/work/imd), [POIDH](/docs/cloak/work/poidh) | [Taskmarket](/docs/cloak/work/taskmarket) core; simulated [Arkhai SCM](/docs/cloak/work/arkhai) quotes, read-only Antscan | [Taskmarket](/docs/cloak/work/taskmarket) core; simulated [Arkhai SCM](/docs/cloak/work/arkhai) quotes, read-only Antscan | Push approvals & monitoring |

## Where to Start (Pick Your Path)

1. **Want completely offline, zero-account AI first?** Follow [Install & First-Time Setup](/docs/cloak/install), stay on **`Local only`** or **`All modes`**, download your matched local model in [Models & Studio](/docs/cloak/local/models), and start in [Private Chat Workspace](/docs/cloak/chat).
2. **Want Claude Code, Codex, OpenCode, or Hermes behind a secret firewall?** Jump straight to [Connected Apps & Cloak Incognito](/docs/cloak/apps) and the 5-minute [Claude Code, Hermes & Yukon Quickstart](/docs/cloak/claude-code).
3. **Want anonymous or hardware-verified cloud AI?** Compare how [NEAR AI](/docs/cloak/cloud/near-ai), [Anon Inference (`zkAPI`)](/docs/cloak/cloud/zkapi), [Venice](/docs/cloak/cloud/venice), [Boundless](/docs/cloak/cloud/boundless), and the rest of the [Cloud AI Overview](/docs/cloak/cloud) protect IP, payment, and prompt text differently.
4. **Looking for work?** Compare the [Taskmarket guide](/docs/cloak/work/taskmarket) with [Darkbloom](/docs/cloak/work/darkbloom) for Mac.

## Choose where to work

For an offline review, download a model first. Choose **Local only**, open a local chat and use [Local Access](/docs/cloak/local/access) to select the folders you want to include.

For coding tools, follow the [Cloak Incognito setup guide](/docs/cloak/apps). Check the selected provider and review [Private Data Mask](/docs/cloak/firewall) before sending a prompt. Keep sensitive information out of cloud requests.

## Preview the next Work tools

These instructions cover Mac builds 878, 919, and 985 (`0.11.0 Beta`), plus Windows and Linux `0.11.0-beta.1` for Arkhai SCM and read-only Antscan Network offer browsing (POIDH, IMD, and full Antseed Use/Colony/Serve remain Mac-only). Check your [desktop build](/changelog/cloak) first. On Mac, public lookups require **All modes** with **Strict Offline Session** off. Review any draft in Chat before sending it.

### Compare GPU quotes in Arkhai SCM

In the Mac preview, open **Work → Arkhai SCM → Market**. Enter the rental term and up to three public quotes. Use the hourly price for the whole virtual machine and the total fees for the term. Enter expiry times in UTC. If a quote expires or you edit the terms, review it again.

**My deals** keeps a local review. **Sell** estimates gross revenue. **Agents & activity** prepares an unsent comparison in Local Chat. No capacity is reserved.

### Compare proof bounties on Mac

In **Work → POIDH**, choose **Load bounties**. Pin one listing and choose **Compare** on another. Match the network and bounty number before reading the requirements. If details are unavailable, refresh them before drafting.

For an open bounty with requirements, choose **Open unsent brief in Chat**. If Chat is closed, open it first and return to POIDH to choose the brief. Cloak uses indexed listings and does not submit proof.

### Check worker activity on Mac

In **Work → IMD → Workers**, enter a seat number or a public address and choose **Inspect**. IMD receives the identifier. In **Activity**, enter a job ID or a public job or goal link from `explorer.imd.fun` and choose **View**.

**Refresh** compares the new status with the previous one. If it fails, check the time on the last result and choose **Retry** when available. **Draft in Chat** prepares a status summary without starting a job.

To compare inference prices, follow the [Antseed walkthrough](/docs/cloak/work/antseed).

## Try combining with…

- [Install & First-Time Setup](/docs/cloak/install) — verify binary checksums and run the 5-minute welcome checklist before loading models.
- [Security Profiles, Tor & Sandboxing](/docs/cloak/settings/security) — understand how **`Local only`**, **`Anon only`**, and **`All modes`** enforce rules across Chat, CLI, and Cloak Incognito simultaneously.
- [Cloud AI Overview, Credits & Bridges](/docs/cloak/cloud) — fund or bridge across Base, Arc, Tempo, and Ethereum without touching browser wallet extensions.
- [Architecture, CLI & Formal Proofs](/docs/cloak/reference) — inspect the 4-layer trust boundary evidence, `cloak` CLI, and formal TLA+/Lean/Z3 scope.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Product identity:** Regents Cloak (`github.com/regents-ai/cloak`, MIT license), release docs target `{{cloak_docs_release}}`. Separate from unrelated third-party projects using the word "Cloak".
- **Canonical local gateway (Cloak Incognito):** `http://127.0.0.1:8742` (`acceptLocalOnly = true`, cross-origin browser `Origin` headers rejected). Serves Anthropic `/v1/messages`, `/v1/messages/count_tokens`, OpenAI `/v1/chat/completions`, `/v1/models`, and Context MCP `/v1/context/mcp`.
- **Left-rail workspace spheres (`CloakSphere`):** `.chat` (`⌘⌥1`), `.local` (`⌘⌥2`), `.cloudAndCredits` (`⌘⌥3`), `.connectedApps` (`⌘⌥4`), `.privateFunds` (`⌘⌥5`), `.localWork` (`⌘⌥6`), plus `.settings` (`⌘,`).
- **Master Security Profiles (`SecurityProfile`):**
  1. `localOnly` (UI: `Local only`): Allows local models, loopback servers (`127.0.0.1`), Local Access, Voice Notes, Offline Packs, Cloak Incognito `Local ($0)`. Hard-blocks all cloud chat, cloud Cloak Incognito (`403 security_profile_blocked`), Tor/VM launch, wallets, remote MCP, and Darkbloom `Network + Local`.
  2. `anonCloud` (UI: `Anon only`): Allows Local AI + `zkAPI` Anon Inference (and Privacy-gated Wallets view) with **Tor**, **Live Cover Traffic**, and **Local Prompt Rewriter** locked **ON**; blocks account-linked providers (`NEAR`, `Venice`, `Boundless`, `Surplus`, `Orbio`, `OpenGradient`, `Chutes`, `Prime`, `OpenRouter`, `Engy`, `DeepInfra`, `AkashML`) and network serving.
  3. `privateCloud` (UI: `All modes`): Enables available cloud providers, Smart Failover, wallets/bridges, Private Funds, Taskmarket, Darkbloom, and explicit Update checks.
- **Release status** — Check [platform downloads](/cloak/download) before relying on a feature. Mac Stable and Beta are synchronized on `0.11.7-1636` (Homebrew `0.11.7,1636`). Windows and Linux remain on `0.11.5` Beta while their `0.11.6` installers are queued. Windows P2P model sharing remains off pending AppContainer worker staging; Linux P2P requires Landlock ABI 4+ (Linux 6.7+); `zkAPI`, `Darkbloom`, and `Malibu Host` are macOS-only; Chutes Standard HTTPS works across all 3 OSes while Chutes E2EE returns `501 chutes_e2ee_not_configured` until wired. See the [Antseed walkthrough](/docs/cloak/work/antseed) for Mac and read-only Antscan Network browsing on Windows/Linux Beta.
- **Limits** — Private Funds remains experimental and has no independent external audit. Zcash is testnet only; `ERC-5564` stealth address scanning/sweeping is not implemented yet (do not send funds to `st:` addresses). Installing a runtime pack does not establish approval to use live funds. External coding agents' own host shell commands, filesystem reads, and direct non-proxy network calls remain outside Cloak's `127.0.0.1:8742` inference proxy.

</details>
