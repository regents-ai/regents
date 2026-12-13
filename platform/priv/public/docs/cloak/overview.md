> **Updated for Cloak {{cloak_docs_release}} Beta (Mac Stable: 0.10.10)**

Regents Cloak is a free, open-source desktop app inspired by Vitalik's ['paranoid mode'](https://x.com/VitalikButerin/status/2111046730959433793). Run AI locally, connect coding tools through Cloak Incognito and choose when to use a cloud provider.

Check the [download page](/cloak/download) for the version available on your platform. [Release notes](/changelog/cloak) list each desktop build separately.

## How Cloak's Five Pillars Work Together

Every screen in Cloak maps cleanly to the left navigation rail inside the main window (`⌘⌥1`–`⌘⌥6` on macOS, `Ctrl+Alt+1`–`6` on Windows and Linux):

| Pillar | Where it lives in Cloak | What it does | How it connects to the other pillars |
| --- | --- | --- | --- |
| **1. Local AI** | **Chat** (`Local`) & **Local** workspace (`Models`, `Files`, `Voice & Media`, `Inbox & Profile`, `Offline Packs`) | Runs hardware-matched MLX and `llama.cpp` GGUF models, Apple `SpeechAnalyzer` / Windows Speech / Supertonic 3 voice, Library RAG, Portable AI Profile, Memory (`USER.md`/`MEMORY.md`), Projects, and Offline Packs completely on-device. | Supplies `$0` local models to **Chat**, **`Local ($0)`** Connected Apps, Voice Notes summarization, and `$0` **Taskmarket** work—with **zero** cloud code path to your Local Access folders. |
| **2. Private Cloud AI** | **Chat** (Cloud picker) & **Cloud AI** workspace (`Overview` and provider tabs) | Connects per thread to **Anon Inference (`zkAPI`)**, **NEAR AI**, **Boundless**, **Venice**, **Surplus**, **Orbio**, **OpenGradient**, **Chutes**, **Prime Intellect**, **OpenRouter**, **Engy**, **DeepInfra**, and **AkashML** with honest verification & retention labels. | Reuses the same Cloak Incognito policy engine, **Private Data Mask**, **Local Rewriter** (`Qwen 3.5 9B` style paraphrasing), Tor circuits, and **Credits / Cross-Rail Bridge**. |
| **3. Cloak Incognito & Connected Apps** | **Apps** workspace (`http://127.0.0.1:8742`) | Exposes one localhost Anthropic + OpenAI + Context MCP gateway for 14+ coding tools (`Claude Code`, `Codex`, `Hermes 1.0`, `OpenCode`, `Goose`, `Prime Agent`, `Grok Build`, `Cursor`, `Aider`, `Cline`, `Continue`, `Zed`, and more). | Intercepts leaked credentials **pre-send (0 bytes sent)**, masks PII reversibly, enforces per-app USD spend caps, binds Project profiles, and runs **Hermes Remote MCP** and **Yukon** sweeps. |
| **4. Security Settings & Tor Engine** | Left-rail Security Pill + **Settings → General**, **Advanced**, **Status & Proofs** | Enforces three live master Security Profiles (`Local only`, `Anon only`, `All modes`), firewall presets, bundled `tor 0.4.9.16`, live Cover Traffic, and NIC-less Sealed Linux MicroVMs. | Governs every subsystem at once inside `Supervisor` and `cloak-door`: turning on `Local only` instantly blocks cloud chats, cloud tool calls, remote MCP, wallets, and idle network serving. |
| **5. Work** | **Work** | Browse [Taskmarket](/docs/cloak/work/taskmarket) jobs or review [Darkbloom](/docs/cloak/work/darkbloom) requirements. | Availability depends on the operating system and connection settings. |

## Mac 0.11.0 Beta (985) & Desktop 0.11.0-beta.1

- **[Mac 0.11.0 Beta (985)](https://github.com/regents-ai/cloak/releases/tag/0.11.0-985)** ships on the separate Beta feed (`app/beta-appcast.xml`, `107 MB` signed & Apple-notarized DMG, `15 MB` binary delta from `919`, and 5 notarized runtime packs). It adds isolated [Taskmarket](/docs/cloak/work/taskmarket) Local Chat drafts (leaving out automatic project notes, memory, skills, and folder search), workspace ID/network/instruction preflight checks, clipboard/launch truthfulness, rollback result preservation, and 40-integration hardening across Cloud AI, Work, Private Funds, and download cards.
- **[Windows (`windows-0.11.0-beta.1`)](https://github.com/regents-ai/cloak/releases/tag/windows-0.11.0-beta.1) and [Linux (`linux-0.11.0-beta.1`)](https://github.com/regents-ai/cloak/releases/tag/linux-0.11.0-beta.1)** bring Windows and Linux up to `0.11.0` parity: Taskmarket Earn (`All`, bounties, Highlighted Tasks, full link search, isolated drafts, Prepare Claim), Arkhai SCM quote comparisons, read-only Antscan Network offer browsing, Phala BYO key gateway proof & signed receipt verification, **confined Linux P2P model sharing** via Landlock ABI 4+ (Linux 6.7+; **Windows P2P stays off**), advisory `cloak models check <file.gguf>`, Cloak Incognito naming & Hermes aliases, signed Windows updates (`windows/beta-update.json`), and 40-integration hardening.

## Mac 0.10.10 Stable (919)

Mac Stable and GitHub Latest remain **0.10.10 (919)** (and Homebrew stays at **0.10.8 (774)**). On 0.10.8, choose **Check for Updates** in the Cloak menu. For a new installation, [download Cloak for Mac](/cloak/download/mac). The [installation guide](/docs/cloak/install) explains how to verify build 919 and opt into **Beta** (`0.11.0-985`) under **Settings → General → Update Channel**. See how [local model settings](/docs/cloak/local/models) carry over on a verified reimport and how [Taskmarket](/docs/cloak/work/taskmarket) handles an incomplete task ID.

## Mac 0.10.9 Beta (878)

In **Work**, find [Highlighted Tasks](/docs/cloak/work/taskmarket), compare [Antseed offers](/docs/cloak/work/antseed) and review GPU quotes in Arkhai SCM. The Mac beta uses its own update feed. See [how to choose an update channel](/docs/cloak/settings).

## Mac 0.10.8

On Mac, Inkling 2 Mini (Fast) loads again. When a model cannot open, Cloak shows the error. The menu bar panel shows the local model and **Cloak Incognito**, the local gateway for connected apps. See the [Mac installation guide](/docs/cloak/install) to check the download.

## Platform Support & Feature Availability

Cloak shares one Rust core (`cloak-core`, `cloak-door`, `wallet/engine`) across desktop operating systems while adapting UI, sandboxing, and accelerators to each OS:

> **Windows Note:** **Windows 11 (x64)** ships as a Tauri v2 desktop app (`Regents Cloak`) supporting Local GGUF (`CUDA`, `Vulkan`, CPU `llama.cpp`), Cloak Incognito (`127.0.0.1:8742`), Tor + NIC-less **Hyper-V** guest isolation (on editions with Hyper-V enabled), DPAPI wallet sealing, Windows Speech Recognition offline dictation + **Supertonic 3** ONNX TTS, Privacy Pools v2, Taskmarket, and 12 of 13 cloud providers (**Chutes** `E2EE` is macOS and Linux only; **Darkbloom** serving is macOS 27+ only).

> **Linux Note:** Cloak offers `.deb` and `.rpm` packages for x64 and ARM64 and a portable AppImage for x64 only. Linux features include `CUDA`, `ROCm`, `Vulkan`, and CPU `llama.cpp`, `bubblewrap` + **Landlock LSM** worker sandboxing (and Firecracker/KVM sealed microVM architecture), Freedesktop Secret Service (`oo7` / GNOME Keyring / KWallet) key storage, `systemd --user` deposit-expiry timers, **Supertonic 3** ONNX TTS (microphone STT transcription is currently macOS and Windows only), and all 13 cloud providers including Chutes. **Darkbloom** serving is macOS 27+ only.

> **Mobile** — Follow the [iPhone guide](/docs/iphone) for the current TestFlight build. For Android, use the Android link on the [download page](/cloak/download). Phone models, desktop pairing and desktop Work providers have separate requirements.

| Capability | macOS (Apple silicon, 26+) | Windows 11 (x64) | Linux (x64 / ARM64) | iOS / Android Companion |
| --- | --- | --- | --- | --- |
| **Local LLM runtime** | `vmlx-swift` MLX, `llama.cpp` Metal, `nanoattention` | `llama.cpp` (CUDA/Vulkan/CPU) | `llama.cpp` (CUDA/ROCm/Vulkan/CPU) | MLX (iOS 8 GB+) / LiteRT-LM (Android) |
| **Local AI (`Chat`, `Files`, `Projects`, `Memory`)** | Full | Full | Full | Paired chat & mobile RAG/models |
| **Voice Notes & Dictation** | Apple `SpeechAnalyzer` + Supertonic 3 CoreML | Windows Speech + Supertonic 3 ONNX | Supertonic 3 ONNX TTS (STT on macOS/Win) | System voice / paired |
| **Private Cloud AI (Providers)** | 13 providers, plus [direct Phala](/docs/cloak/cloud) | 12 providers (`Chutes` disabled) + direct Phala | All 13 providers + direct Phala | Venice & Boundless + Desktop relay |
| **Cloak Incognito (`127.0.0.1:8742`)** | Full (`14+` tools, Hermes, Yukon, MCP) | Full (Tauri + `cloak-door`) | Full (`bwrap` + Landlock) | Connects to desktop over E2EE tunnel |
| **Sealed Sandbox VM / Isolation** | `Virtualization.framework` NIC-less VM | Hyper-V `amd64` VM | `bwrap` + Landlock + KVM/Firecracker track | OS app sandbox |
| **Private Funds (PPv2 / RAILGUN / ZEC)** | Experimental features, ZEC testnet only | Same shared `wallet/engine` Rust core | Same shared `wallet/engine` Rust core | Face ID / biometric co-signing |
| **Work (`Darkbloom` / `Taskmarket`)** | Darkbloom (`macOS 27+`) + Taskmarket (`Earn`/`Request`) | Taskmarket (`Earn`/`Request`) | Taskmarket (`Earn`/`Request`) | Push approvals & monitoring |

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
- **Release status** — Check [platform downloads](/cloak/download) before relying on a feature. Mac Stable is `0.10.10 (919)`, Mac Beta is `0.11.0 (985)` on the separate Beta feed, Homebrew is `0.10.8 (774)`, and Windows/Linux are `0.11.0-beta.1`. Windows P2P model sharing remains off; Linux P2P requires Landlock ABI 4+ (Linux 6.7+). Mac 0.10.8 includes a placeholder for Antseed; the [Antseed walkthrough](/docs/cloak/work/antseed) covers Mac builds 878, 919, and 985 plus read-only Antscan Network browsing on Windows/Linux `0.11.0-beta.1`.
- **Limits** — Private Funds remains experimental and has no independent external audit. Zcash is testnet only. Installing a runtime pack does not establish approval to use live funds.

</details>
