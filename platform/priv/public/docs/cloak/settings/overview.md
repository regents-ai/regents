> **Updated for Cloak {{cloak_docs_release}} (Mac Stable · Win/Linux Beta)**

Settings (`⌘,` on macOS, `Ctrl+,` on Windows/Linux) uses a clean **Rex-style unified settings window** with **Search Settings**, back/forward navigation (`⌘[` / `⌘]`), and **ten focused General panes** plus quick jump links to Local Models, Cloud AI, Private Funds, and Connected Apps. You can customize everything from your App Icon style, Liquid Glass translucency, custom color themes, Tor controls, and global keyboard shortcuts to cryptographic hardware proofs, Cover Traffic, KV cache shredding, 1-click stale runtime-pack updates, wallet backup boundary health, and redacted bug reports.

> **How Settings connects Cloak's five pillars:** **Settings** is the control deck for the whole app: **General** anchors your **Allowed connections Security Profile**, **Firewall** presets, **Connections** (Cloak Incognito), **Voice**, and live **Updates** (with the optional menu bar **Blue Update Dot**); **Remote Hosts** bridges **Local AI** across LAN/SSH workstations and mobile companions; **Status & Proofs** inspects **Private Cloud AI** TLS/TEE proofs, **Private Payments** expiry alerts, and formal verification models; and **Developer** surfaces live Cloak Incognito diagnostics (`127.0.0.1:8742`).

## All 10 Settings Panes (`GeneralSubTab` Reference)

Open **Settings** (`⌘,` / `Ctrl+,`) to inspect every pane:

### 1. General
Your primary workspace preferences and master guardrails:
- **Updates** shows the installed build and lets you check for updates. Mac checks pause in **Local only** and **Anon only**. Windows (`0.11.0-beta.1`) reflects the saved automatic check preference via `windows/beta-update.json` and explains installation failures. Linux updates remain manual—Settings and tray menus point to instructions for your package on [Cloak releases](https://github.com/regents-ai/cloak/releases).
- **Mac update channel** — Mac Stable is **0.10.10 (919)** (Homebrew installs `0.10.8 (774)`; choose **Check for Updates** in the Cloak menu to reach `919`). Once on `919` (or Beta `1115`), keep **Update Channel → Stable** for public releases or switch to **Beta** in **All modes** to receive **Mac 0.11.0 Beta (1188)** via the separate Beta feed (`app/beta-appcast.xml`, `9.6 MB` binary delta from `1115`). Switching channels keeps your installed version until the next check finishes. Keep Cloak open until the new check finishes, especially if an update is queued for quit. See [Mac installation and verification](/docs/cloak/install).
- **Wallet Backup Boundaries (Zero Keychain Prompts):** Inspects the readiness of all 3 isolated backup domains at a glance — **Operating EVM Wallets** (`.cloakvault`), **Private Funds · EVM** (12-word phrase), and **Private Funds · Zcash** (24-word `.cloakzcash`) — using in-memory state with zero Keychain prompts.
- **Tor Controls & Menu-Bar Onion Toggle:** Configure bundled Tor directly in **Settings → General** or toggle Tor instantly from the round onion button in the menu bar popover.
- **App Icon (`macOS`):** Switch dynamically between **Dynamic**, **Classic**, **Stealth**, and **Obsidian** app icons right inside General.
- **Visibility & Startup:** Toggle **Show in Dock**, **Show in Menu Bar**, and **Launch at login** independently.
- **Device Label & Remote Control:** Name this machine cleanly (displayed in **Phone Handoff**, paired devices, and Remote Hosts) and toggle remote companion control permissions.
- **Connections & Allowed Connections:** Quick selector for your Security Profile (**`Local only`**, **`Anon only`**, **`All modes`**) and Cloak Incognito status.
- **Firewall Presets:** 1-click access to **Private Data Mask** toggles (**Standard**, **Strict**, **Custom**) and the **Firewall Test Sheet**.
- **Regents Account (Optional QR Pairing):** Optional QR / pairing link to connect your Regents Labs identity (`SIWA`)—never required for Local AI, Wallets, or Cloud AI.
- **Save Chat History & Voice:** Toggle encrypted on-disk chat persistence vs RAM-only ephemeral chats, and configure **Local Voice** (**Apple `SpeechAnalyzer` / Windows Speech + Supertonic 3** neural TTS voices).

### 2. Remote Hosts
Turn multiple machines into one personal private fleet:
- **Remote Hosts.** Add a Cloak, Ollama, LM Studio, Splash, mlx-serve or TensorFold server. In the Mac preview, choose **Test** for HTTP or HTTPS to check `/v1/models`. For SSH, choose **Copy SSH Command**. **Local only** permits loopback addresses. Switch to **All modes** for non-loopback hosts.
- **Install Cloak on Other Devices:** Built-in split launcher to open **Pair / Install…** QR handoff for **iPhone & Android** or open the cross-OS **Installation Guide** (`macOS`, `Windows`, `Linux`).
- **SSH Agent Configuration:** Choose where `ssh://` hosts resolve local SSH keys cleanly without pasting keys into chat.

### 3. Interface
Tailor window chrome, density, and navigation to how you work:
- **Color Scheme:** `System`, `Light`, or `Dark`.
- **Interface Style:** Choose between **Classic** and native **Liquid Glass** (macOS 26+ translucent chrome) or desktop glass styling.
- **Tint With Theme:** Harmonize window surfaces subtly with your chosen accent palette.
- **Sidebar Behavior & Customize Sidebar:** Auto-collapse below narrow window widths (`< 940pt`) and toggle visibility of individual left-rail spheres (`Local`, `Cloud AI`, `Apps`, `Private`, `Work`) to keep only the workflows you use on screen.
- **Pane Style:** Adjust panel contrast and separation cleanly across narrow or full-screen layouts.

### 4. Themes
Pick distinct curated **Light** and **Dark** theme palettes—or import existing **Ghostty** and **iTerm2** color schemes—allowing independent day/night aesthetics across Chat bubbles, code blocks, and sidebar accents while maintaining readable contrast.

### 5. Shortcuts
Bind Cloak smoothly into muscle memory using native `ShortcutRecorder` controls (no intrusive Accessibility permissions needed for the default Carbon hotkey!):
- **Global Hotkeys:** Record custom triggers for **Quick Bar** (`⌘⌥Space` / configurable) and the **2-Ring Radial Command Wheel** (`⌥⇧Space` on macOS, `Ctrl+Alt` wheel on desktop).
- **Navigation & Mode Shortcuts:** View/customize mode switches (`⌘1`–`⌘4`), workspace spheres (`⌘⌥1`–`⌘⌥6`), Security toggle (`⌘⌥S`), Pop-Out Window (`⌘⇧P`), Voice Dictation (`⌘⇧D`), and Settings back/forward (`⌘[` / `⌘]`).
- **OS Services:** Shortcut status for **macOS Services** (`Ask Cloak Privately`, `Scrub Secrets with Cloak`, `Rewrite Privately`).

### 6. Notifications
Granular local notification routing paired with a 1-click **Send Test Notification** button:
- Master **Allow Notifications** + sound controls.
- Independent categories for **Security & Firewall** (blocked secret alerts, corrupt ledger alerts, zkAPI Days 20/25/28/29 expiry alerts), **Model Downloads** (weight verification finished), **Background Chat Replies**, and **Work & Taskmarket** (queued `propose_action` approvals and settlement confirmations).

### 7. Status & Proofs (`TrustProofsSheet`)
Cloak's live cryptographic verification dashboard—never black-box marketing claims:
- **Secure Hardware & Runtime Posture:** Live Apple Silicon / GPU / CPU enclave status, OS keystore health, and active Tor daemon checks.
- **Release verification** shows the app binary SHA-256 and Apple code signature hash (`CDHash`). Check both against the [release for your build](https://github.com/regents-ai/cloak/releases). The Mac app and DMG carry Apple Developer ID signatures from team `367G3Z7G3J`. The optional ML-DSA-65 signature on checksum files is inactive.
- **Formal Verification Specs:** Live catalog inspecting Cloak's formal verification suite (**`44` TLA+ models across `205` configs**, **Lean 4 `CloakPPv2` (`13` theorems, `0` `sorryAx`)**, and **`6` Z3 containment checks**—displaying live compiled model counts cleanly alongside model descriptions).
- **Expiry Alerts & Redacted Audit Receipts:** 1-click **Enable Alerts** / **Test Alert** for `ExpiryGuard`, plus export of `0o600` SHA-256-fingerprinted **Redacted Cloud Audit Receipts** containing **zero** raw PII, secrets, or prompt text.

### 8. Advanced
Low-level privacy, memory hygiene, and reset controls:
- **Cover Traffic:** Instant zero-restart ON/OFF toggle + inspect/copy `cover-log.jsonl` + **Clear Last Hour** / **Clear All**.
- **Free Memory:** Idle worker unload timer (default `2 minutes` for local models, `15 minutes` for prompt rewriter, aggressive eviction for inactive heavy runtimes).
- **NEAR Hardware Check & Venice Anonymous Preferences:** Inspect/refresh `cloak-near` attestation posture and default privacy tiers.
- **Persist Encrypted KV Cache + Shred Now:** Optionally store Apple MLX KV prefix caches encrypted on disk for instant cold-boot resume—with a 1-click **Shred Now** button to wipe caches irreversibly whenever desired.
- **Restore Defaults…:** Safe reset of UI preferences without silently wiping keys or encrypted chats unless confirmed explicitly.

### 9. Developer
Engineered for power users, contributors, and coding-agent debugging:
- **Port Configuration (`PortRow`):** Change Cloak Incognito's loopback listen port cleanly (default **`8742`** on release builds, `8743` on parallel Dev builds; range `1024...65535`).
- **Spawned Commands & Session Log:** Inspect live spawned sub-processes (`tor`, `vmlx`, `llama.cpp`, `cloak-near`, `anon_funds_ppv2`), exit codes, memory gauges, and rolling session logs.
- **Diagnostics:** Copy environment and gateway diagnostics directly for local debugging.

### 10. Feedback
Submit clean, safe bug reports without leaking secrets:
- **Feedback.** Review the redacted diagnostic report and any screenshots before sending. Draft attachments can total 25 MB (on Windows & Linux `0.11.0-beta.1`, the attachment limit includes the screen image). **Send** allows four images including the screen image, up to 4 MB each and 10 MB total, and sends up to 8,000 characters while keeping the full draft and any edits you make during Send.
- **Patchbay Agent Prompt (`agentPrompt`) Copy:** 1-click copy of structured issue prompts formatted for [Patchbay](https://regents.sh/patchbay/cloak) or coding-agent triage, plus direct links to `build@regents.sh`, `@regents_sh`, and `github.com/regents-ai/cloak`.

> **Windows and Linux (`0.11.0-beta.1`)** use the shared desktop Settings layout. Windows reflects your saved automatic check preference via `windows/beta-update.json` and explains installation failures. On Linux, updates remain manual and Settings + tray menus point to instructions for your installed package.

## Use Cases

### Use Case 1: Connecting Your Mac Studio to Your Travel Laptop via `Remote Hosts`
Configure your home workstation over `ssh://studio.local` in **Remote Hosts** (`ssh -N -L 11434:127.0.0.1:11434`), keeping your heavy 70B/MoE weights spinning silently at home while driving them inside Cloak's thin laptop shell.

### Use Case 2: Auditing Live Security Posture Before Using Shielded Funds
Open **Settings → Status & Proofs** to compare the installed Mac app with the published binary hash and code signature.

### Use Case 3: Safe Ephemeral Research With Instant KV Shredding
Turn **`Save chat history` Off** in **General**, turn **`Persist encrypted KV cache` Off** (or tap **Shred Now** under **Advanced** right after finishing), and switch themes/profiles without leaving forensic conversation residue behind.

## Try combining with…

- [Security Profiles, Tor & Sandboxing](/docs/cloak/settings/security) — learn what `Allowed connections` enforces beneath the Settings toggles.
- [Menu Bar, Quick Bar & Radial Command Wheel](/docs/cloak/quick-controls) — trigger global shortcuts (`⌘⌥Space`, `⌥⇧Space`) configured inside **Settings → Shortcuts**.
- [Architecture, CLI & Formal Proofs](/docs/cloak/reference) — dive deeper into the CLI commands (`cloak doctor`, `cloak crypto-status`) and formal specs powering **Status & Proofs**.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Exact 10 `GeneralSubTab` panes (`SettingsView.swift`):** `General` (`.preferences`), `Remote Hosts` (`.remoteHosts`), `Interface` (`.interface`), `Themes` (`.themes`), `Shortcuts` (`.shortcuts`), `Notifications` (`.notifications`), `Status & Proofs` (`.status`), `Advanced` (`.advanced`), `Developer` (`.developer`), `Feedback` (`.feedback`). Plus sibling workspace panes: `Local Models` (`.llama`), `Cloud AI` (`.privateCloud`), `Private Funds` (`.anonFunds`), `Connected Apps` (`.connectedApps`).
- **Key settings knobs:** `defaultDoorPort = 8742` (`8743` in `Cloak Dev`, `1024...65535`), `defaultFreeMemory = 2 min`, Rewriter idle unload `15 min`, Cover Traffic 58-URL pool + `cover-log.jsonl` (`0o600`), `AppIconStyle` (`dynamic`/`classic`/`stealth`/`obsidian`, macOS), `persistEncryptedKVCache` + `Shred Now`, `Updates` inline row + menu bar blue dot (suppressed under `Local only`), max feedback attachments `25 MB`.
- App Icon and Liquid Glass are Mac settings.

</details>
