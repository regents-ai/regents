> **Updated for the latest release {{cloak_docs_release}}**

Regents Cloak is a free, MIT open-source privacy application—inspired by Vitalik's ['paranoid mode'](https://x.com/VitalikButerin/status/2111046730959433793)—that puts **offline local AI**, **private cloud AI**, **Cloak Incognito for coding agents**, **Security Settings**, and **private payments & idle earn** into one desktop shell across macOS, Windows, and Linux—paired with Regents Mobile on iOS (TestFlight) and Android. Instead of scattering your prompts, API keys, and on-chain balances across five disconnected browsers and terminals, Cloak runs them behind one inspectable set of guardrails.

> **Why keep everything in one app?** Real workflows rarely live inside a single mode. You might search sensitive local contracts with an offline model, scrub secrets before sending a coding refactor to Claude Code through Cloak Incognito, pay for an isolated research turn with Base `USDC` or an anonymous `ETH` note funded from Privacy Pools v2, and let your desktop earn `USDC` overnight when idle. Uniting all five pillars in one host process means your Security Profile, Private Data Mask, Tor routing, and Spend Guardrails follow every turn without leaky copy-pasting.

## How Cloak's Five Pillars Work Together

Every screen in Cloak maps cleanly to the left navigation rail inside the main window (`⌘⌥1`–`⌘⌥6` on macOS, `Ctrl+Alt+1`–`6` on Windows and Linux):

| Pillar | Where it lives in Cloak | What it does | How it connects to the other pillars |
| --- | --- | --- | --- |
| **1. Local AI** | **Chat** (`Local`) & **Local** workspace (`Models`, `Files`, `Voice & Media`, `Inbox & Profile`, `Offline Packs`) | Runs hardware-matched MLX and `llama.cpp` GGUF models, Apple `SpeechAnalyzer` / Windows Speech / Supertonic 3 voice, Library RAG, Portable AI Profile, Memory (`USER.md`/`MEMORY.md`), Projects, and Offline Packs completely on-device. | Supplies `$0` local models to **Chat**, **`Local ($0)`** Connected Apps, Voice Notes summarization, and `$0` **Taskmarket** work—with **zero** cloud code path to your Local Access folders. |
| **2. Private Cloud AI** | **Chat** (Cloud picker) & **Cloud AI** workspace (`Overview` + 13 providers) | Connects per thread to **Anon Inference (`zkAPI`)**, **NEAR AI**, **Boundless**, **Venice**, **Surplus**, **Orbio**, **OpenGradient**, **Chutes**, **Prime Intellect**, **OpenRouter**, **Engy**, **DeepInfra**, and **AkashML** with honest verification & retention labels. | Reuses the same Cloak Incognito policy engine, **Private Data Mask**, **Local Rewriter** (`Qwen 3.5 9B` style paraphrasing), Tor circuits, and **Credits / Cross-Rail Bridge**. |
| **3. Cloak Incognito & Connected Apps** | **Apps** workspace (`http://127.0.0.1:8742`) | Exposes one localhost Anthropic + OpenAI + Context MCP gateway for 14+ coding tools (`Claude Code`, `Codex`, `Hermes 1.0`, `OpenCode`, `Goose`, `Prime Agent`, `Grok Build`, `Cursor`, `Aider`, `Cline`, `Continue`, `Zed`, and more). | Intercepts leaked credentials **pre-send (0 bytes sent)**, masks PII reversibly, enforces per-app USD spend caps, binds Project profiles, and runs **Hermes Remote MCP** and **Yukon** sweeps. |
| **4. Security Settings & Tor Engine** | Left-rail Security Pill + **Settings → General**, **Advanced**, **Status & Proofs** | Enforces three live master Security Profiles (`Local only`, `Anon only`, `All modes`), firewall presets, bundled `tor 0.4.9.16`, live Cover Traffic, and NIC-less Sealed Linux MicroVMs. | Governs every subsystem at once inside `Supervisor` and `cloak-door`: turning on `Local only` instantly blocks cloud chats, cloud tool calls, remote MCP, wallets, and idle network serving. |
| **5. Private Payments & Earn** | **Cloud AI** Wallets, **Private** (`Private Funds`), and **Work** (`Darkbloom`, `Taskmarket`, `Antseed`) | Combines keyless crypto AI rails (`x402`, `MPP`, `zkAPI`, `$OPG`), **Privacy Pools v2**, **RAILGUN**, **ERC-5564** stealth, offline EVM wallets, `.cloakvault` recovery, idle **Darkbloom**, and **Taskmarket** bounties. | Lets **Work** earnings (`Darkbloom` / `Taskmarket` Base `USDC`) bridge over **gasless Tor EIP-3009** straight into **Private Funds** and on to **Private Cloud** AI wallets without linking personas. |

## What's New in Release {{cloak_docs_release}}

Release **0.10.6** deepens Cloak's security boundaries, adds native SIWA identity & typed signing, ships 5 high-impact desktop workflow wins, and brings **0.10.5**'s 6-tag privacy taxonomy, Zcash Testnet Beta pack, and Taskmarket Waves 2–3 into one cohesive release:

- **Security Hardening (`P0-3`, `P0-4`, `P1-6`, `P1-9`) & Native SIWA Identity:** Replaced remote `curl | bash` Darkbloom installation with fail-closed manual Apple-signed install checks, enforced release sidecar SHA-256 `manifest.json` + Windows Authenticode verification (`sidecar_integrity.rs`), zeroized `guest/sender` EVM keys & IPC buffers behind per-session 256-bit `CLOAK_SENDER_AUTH_TOKEN` + peer UID checks, added macOS `LAContext` Touch ID signing (`OwnerAuth`) + `memset_s` recovery zeroization, moved Unix `SecretStore` keys to macOS Keychain / Linux Secret Service (`oo7`), SHA-pinned every third-party GitHub Action, and added native **SIWA** identity creation, pairing, and grant-controlled typed signing (`cloak-core` / `cloak-cli`).
- **6-Tag Mode-First Cloud Privacy Taxonomy, Live API Probe & Filter Unlocks:** **Cloud AI → Overview** filters all 13 providers by **6 existential mode-first privacy tags** (`Unlinkable`, `Anon Net`, `E2EE`, `Attested`, `ZDR`, `Standard`) backed by shared Rust `providers.privacy_taxonomy` evaluation, adds a 1-click live **Test** probe (`GET /models` latency + model count) on compatible API key rows, and surfaces 1-click **Enable ZDR** and **Switch to All modes** unlocks whenever filters hide modes.
- **Auto-vMLX Local Downloads + 1-Click Chat & Everyday MoE Models:** Downloading any `.vmlx` model in **Local → Models** automatically installs/updates the notarized `vmlx` runtime pack inline with progress and clickable GitHub source URLs, adds a 1-click **Chat** button directly on installed models, and pairs **Best Local Models** onboarding with **Qwen4-35B-A3B**, **Inkling 2 Mini**, and **Local Model Studio**.
- **Private Funds Inline Packs, Strict Zcash Pack Guard, Testnet ZEC Faucet & 2-Step Clarity:** Deposit/Withdraw/Transfer in **Privacy Pools v2** installs/updates the `anon_funds_ppv2` pack inline with progress and auto-activation; **Zcash Testnet Beta** enforces a fail-closed `.stalePin`/missing-pack guard on wallet create/restore, installs `anon_funds_zcash` inline over Tor with clickable GitHub source URLs, and offers a 1-click **Get Testnet ZEC** faucet button on empty wallets; and all Work/Cloud bridges highlight the explicit **Step 1 of 2 (Public transfer) → Step 2 of 2 (Shield into pool)** boundary alongside `SM-1`–`SM-7` guardrails and **43 TLA+ models (199 configs) + 13 Lean 4 theorems + 6 Z3 checks**.
- **Taskmarket Waves 2–3, Work P&L Shield CTA & Darkbloom Quick Stop:** Adds the Wave 2–3 **Clean-Room Compiler**, **Private Holdout Verifier**, **LoRA Flywheel**, **4-Tier Compute Arbiter**, `cloak-auto-economy` router, **Anti-Basin Dead-End Bus**, and **Cloud Scout**, plus a live **Net P&L** pill and 1-click **Deposit into Private Funds** button in Taskmarket's header and a 1-click **Stop Darkbloom** kill-switch in the Work tab bar.
- **Settings Tor Migration, Update All Banner & 3-Boundary Wallet Backup Health:** Moves Tor into **Settings → General** with a round menu-bar onion toggle and clean `Update Available vX.Y.Z` badge, adds a single-click **Update All** banner whenever installed runtime packs are `.stalePin`, and adds a zero-Keychain-prompt **Wallet Backup Boundaries** card separating Operating EVM (`.cloakvault`), Private Funds EVM (12-word), and Private Funds Zcash (24-word `.cloakzcash`).
- **Native Secrets & SSH Broker (`nearai/op-broker`, MIT) & Cloak Incognito + Hermes 1.0:** Continues brokering 1Password secrets (`op-remote`), Git commit signing (`git-ssh-sign`), and hostbound timed SSH approvals across local coding agents and cloud VMs alongside **Private Data Mask**, **Hermes 1.0**, and **10 Rex-style Settings panes**.

## Platform Support & Feature Availability

Cloak shares one Rust core (`cloak-core`, `cloak-door`, `wallet/engine`) across desktop operating systems while adapting UI, sandboxing, and accelerators to each OS:

> **Windows Note:** **Windows 10/11 (x64)** ships as a Tauri v2 desktop app (`Regents Cloak`) supporting Local GGUF (`CUDA`, `Vulkan`, CPU `llama.cpp`), Cloak Incognito (`127.0.0.1:8742`), Tor + NIC-less **Hyper-V** guest isolation (on editions with Hyper-V enabled), DPAPI wallet sealing, Windows Speech Recognition offline dictation + **Supertonic 3** ONNX TTS, Privacy Pools v2, Taskmarket, and 12 of 13 cloud providers (**Chutes** `E2EE` is macOS and Linux only; **Darkbloom** serving is macOS 27+ only).

> **Linux Note:** **Ubuntu 24.04+, Debian 13, Fedora, and Arch (`x64` & `ARM64`)** ship `.deb`, `.rpm`, and `.AppImage` packages with `CUDA`, `ROCm`, `Vulkan`, and CPU `llama.cpp`, `bubblewrap` + **Landlock LSM** worker sandboxing (and Firecracker/KVM sealed microVM architecture), Freedesktop Secret Service (`oo7` / GNOME Keyring / KWallet) key storage, `systemd --user` deposit-expiry timers, **Supertonic 3** ONNX TTS (microphone STT transcription is currently macOS and Windows only), and all 13 cloud providers including Chutes. **Darkbloom** serving is macOS 27+ only.

> **Mobile Note (iOS & Android):** **Regents Mobile** is a companion app—not an identical port of the desktop gateway. **iPhone & iPad** (`iOS 18+`) is in Public TestFlight (`Build 24` / beta cohort) with on-device Inkling 2 Mini MLX chat on 8 GB+ devices (`13 GB` free storage), Venice & Boundless cloud chat, gasless Base `USDC` smart accounts, Face ID co-signing for desktop Taskmarket/Private approvals, and Cloak Desktop pairing over LAN/Tailscale. **Android** (`Android 11+ ARM64`) offers LiteRT-LM local chat (`Qwen 2.5 1.5B` / `Gemma 4 E2B`), desktop pairing, and mobile approvals via signed APK releases.

| Capability | macOS (Apple silicon, 26+) | Windows (10/11 x64) | Linux (x64 / ARM64) | iOS / Android Companion |
| --- | --- | --- | --- | --- |
| **Local LLM runtime** | `vmlx-swift` MLX, `llama.cpp` Metal, `nanoattention` | `llama.cpp` (CUDA/Vulkan/CPU) | `llama.cpp` (CUDA/ROCm/Vulkan/CPU) | MLX (iOS 8 GB+) / LiteRT-LM (Android) |
| **Local AI (`Chat`, `Files`, `Projects`, `Memory`)** | Full | Full | Full | Paired chat & mobile RAG/models |
| **Voice Notes & Dictation** | Apple `SpeechAnalyzer` + Supertonic 3 CoreML | Windows Speech + Supertonic 3 ONNX | Supertonic 3 ONNX TTS (STT on macOS/Win) | System voice / paired |
| **Private Cloud AI (Providers)** | All 13 providers | 12 providers (`Chutes` disabled) | All 13 providers | Venice & Boundless + Desktop relay |
| **Cloak Incognito (`127.0.0.1:8742`)** | Full (`14+` tools, Hermes, Yukon, MCP) | Full (Tauri + `cloak-door`) | Full (`bwrap` + Landlock) | Connects to desktop over E2EE tunnel |
| **Sealed Sandbox VM / Isolation** | `Virtualization.framework` NIC-less VM | Hyper-V `amd64` VM | `bwrap` + Landlock + KVM/Firecracker track | OS app sandbox |
| **Private Funds (PPv2 / RAILGUN / ZEC)** | PPv2 live-capable, RAILGUN preview/stealth, ZEC testnet beta | Same shared `wallet/engine` Rust core | Same shared `wallet/engine` Rust core | Face ID / biometric co-signing |
| **Work (`Darkbloom` / `Taskmarket`)** | Darkbloom (`macOS 27+`) + Taskmarket (`Earn`/`Request`) | Taskmarket (`Earn`/`Request`) | Taskmarket (`Earn`/`Request`) | Push approvals & monitoring |

## Where to Start (Pick Your Path)

1. **Want completely offline, zero-account AI first?** Follow [Install & First-Time Setup](/docs/cloak/install), stay on **`Local only`** or **`All modes`**, download your matched local model in [Models & Studio](/docs/cloak/local/models), and start in [Private Chat Workspace](/docs/cloak/chat).
2. **Want Claude Code, Codex, OpenCode, or Hermes behind a secret firewall?** Jump straight to [Connected Apps & Cloak Incognito](/docs/cloak/apps) and the 5-minute [Claude Code, Hermes & Yukon Quickstart](/docs/cloak/claude-code).
3. **Want anonymous or hardware-verified cloud AI?** Compare how [NEAR AI](/docs/cloak/cloud/near-ai), [Anon Inference (`zkAPI`)](/docs/cloak/cloud/zkapi), [Venice](/docs/cloak/cloud/venice), [Boundless](/docs/cloak/cloud/boundless), and the rest of the [Cloud AI Overview](/docs/cloak/cloud) protect IP, payment, and prompt text differently.
4. **Want to earn USDC or move private funds safely?** Read [Darkbloom: Earn When Idle](/docs/cloak/work/darkbloom), [Taskmarket: Request & Complete Work](/docs/cloak/work/taskmarket), and [Private Funds Overview & Anti-Footgun Guardrails](/docs/cloak/private) together before moving real value.

## Use Cases

### Use Case 1: Air-Gapped Code & Document Review Without Leakage
Keep confidential M&A memos, tax folders, or proprietary source trees in [Local Access](/docs/cloak/local/access) and switch your left-rail Security Profile to **`Local only`**. Because Cloak enforces `Local only` inside `Supervisor` and `CloakDoor`, background update checks, wallet RPCs, Tor, remote MCP leases, and cloud routes cannot fire—everything runs inside local MLX or `llama.cpp` workers with `$0` API fees.

### Use Case 2: Running Frontier Coding Agents With Zero Credential Leaks
Point `Claude Code` or `Hermes 1.0` at `http://127.0.0.1:8742` in **All modes**. Before a prompt ever reaches [Boundless](/docs/cloak/cloud/boundless) or [Venice](/docs/cloak/cloud/venice), [Private Data Mask](/docs/cloak/firewall) blocks accidental `.env` or PEM keys **pre-send (0 bytes sent)**, replaces project identifiers and paths with temporary placeholders, and optionally runs `Qwen 3.5 9B` style paraphrasing over isolated Tor circuits.

### Use Case 3: Self-Sustaining AI Research Loop (Idle Compute → Private Funds → Cloud AI)
On Apple silicon, let [Darkbloom](/docs/cloak/work/darkbloom) or `$0` local [Taskmarket](/docs/cloak/work/taskmarket) jobs accrue Base `USDC` while you step away from your desk. Route earned `USDC` through Cloak's **gasless Tor Work → Private bridge** into [Privacy Pools v2](/docs/cloak/private/privacy-pools-v2), wait across healthy denomination windows, and withdraw to a fresh [Cloud AI wallet](/docs/cloak/cloud) to pay for frontier inference—keeping your earner identity cleanly separated from your consumer prompts.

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
  3. `privateCloud` (UI: `All modes`): Unlocks all 13 cloud providers, Smart Failover, wallets/bridges, Private Funds, Taskmarket, Darkbloom, and explicit Update checks.
- **Honest 4-state posture:**
  - *Implemented & active in `0.10.6` builds:* Core local MLX/`llama.cpp`, 13 cloud provider adapters with 6-tag mode-first privacy taxonomy, Cloak Incognito, Private Data Mask, native SIWA identity/pairing/typed signing, Darkbloom (`macOS 27+`), Taskmarket Waves 1–3 (`Earn`/`Request`), Privacy Pools v2 Base/Ethereum/Sepolia relayer + `anon_funds_ppv2` & `anon_funds_zcash` runtime packs, `OwnerAuth` Touch ID signing + sidecar SHA-256 verification, formal CI (`43` TLA+ models / `199` configs, `6` Z3 checks, Lean 4 `CloakPPv2` `13` theorems).
  - *Gated / preview / pending external audit:* Cloak has **not** completed an independent third-party security audit; Zcash (`ZEC`) is testnet beta with mainnet gated; RAILGUN mainnet swap/AI-execution remains quote-preview gated; `Chutes` E2EE excludes Windows (`windows: false`); `Antseed` sits disabled (`"Soon"`) holding for Colony OSS; experimental `PQ-Frames` / `LeanPCS` remain dev-gated (`0` symbols in production `Cloak.app`, checked by `scripts/verify_prod_exclusion.py`).

</details>
