> **Cloak 0.11.x guide** · [Mac {{cloak_docs_release}}](/docs/cloak#mac-beta)

**Mac beta.** Click the crown in the menu bar to pause app requests, switch providers, check spending limits or turn on Incognito.

**Search in Mac beta.** Type a model name or a page such as Live Activity. Click a result or press Return to open the first match. If no local model is ready, choose **Set up model**. Return to Quick Bar to continue the draft or choose **Open in Chat**.

**Voice in build 2682 and later.** With a local model running on macOS 26 or later, open **Local → Voice** and click the microphone to talk. The microphone stays on when you switch apps. Click the menu bar wave to stop or right-click it for the usual menu. In Cloak, choose **Stop voice** or press **Escape**. If only a dot appears while you speak, stop and type your question. On beta 8 or later, [download TinyASR](/docs/cloak/local/voice-notes) for offline dictation in four languages.

To dictate a draft instead, hold **Control+Shift+Space** while you speak. Release the keys, check the text and choose **Send**.

Press **Command + Option + 1** to return to Chat. In the model picker, Escape clears the search first. Press it again to close the picker and keep typing. On supported Macs, you can also choose Apple Intelligence in Quick Bar. Check that the model is ready in macOS before asking about a file.

Cloak is built so you do not have to switch windows or copy sensitive text into a browser every time you have a quick question or want to check your clipboard before pasting. Three lightweight surfaces keep Local AI, Private Cloud AI, Cloak Incognito status, and your active Security Profile one click or keystroke away: the **Menu Bar Popover**, the **Floating Quick Bar**, and the **6-Sector Apps Radial Command Wheel** (upgraded in `0.11.4` across macOS, Windows, and Linux).

> **Unified safety across every surface:** Triggering a command from the Menu Bar, Quick Bar, or Radial Command Wheel hits the exact same `Supervisor`, **Private Data Mask**, and **Security Profile** rules as the main workspace. Changing to **`Local only`** or clicking **Scrub Clipboard** updates Connected Apps (`127.0.0.1:8742`) and Chat immediately.

## 1. Menu Bar Popover (Rex-Style Status & Tray Control)

Clicking the Cloak crown icon in your macOS menu bar (or system tray on Windows and Linux) opens a compact, Rex-style status popover designed for 1-click daily control:

- **Crown Status Badge:** Shows whether helpers are **Running** (`play`), **Paused/Ready** (`pause`), **Starting** (`circle.dotted`), **Stopped**, or **Needs Attention** (`!`), switches to an **animated Darkbloom bloom glyph** when Darkbloom Earn is serving idle compute, and draws a **blue unread ring** when a background reply finishes.
- **Version, Model & Cloak Incognito Rows:** Under the title the popover always shows three rows: the Cloak version with a copy button, the local model in memory with a **Ready**, **Loading** or **Off** pill, and **Cloak Incognito** with its address (`127.0.0.1:8742`), `Tor` or `Local`, and an **On**, **Paused** or **Off** pill.
- **Blue Update Indicator:** When **Connections** is set to **All modes** and a newer signed Cloak release is available, a subtle **blue dot** appears on the **Updates** row inside the popover so you can install without opening Settings first. (Paused automatically under `Local only` and `Anon only`.)
- **Inline Tor Start / Stop & Live Status:** Start or pause Tor + the Sealed Linux MicroVM directly from the header, monitor active model unload state or download progress, and see exact remediation buttons if a helper needs attention.
- **Pinned Apps Quick Switches:** Any app you **Pin** inside **Apps (Cloak Incognito)** appears directly under **Private cloud through Cloak** in the menu bar popover. Flip that single tool between `Local ($0)` and its saved cloud rail without disturbing your other apps, or hit **Pause apps** globally in one click.
- **Show / Hide Dock & Taskbar Icon:** Control under **Settings → General → Show app icon** whether Cloak appears in both the Dock and Menu Bar (`Menu bar & Dock`), **Menu bar only**, or **Dock only**.

> **Windows & Linux Note:** The Tauri v2 system tray icon opens a matching **Rex Tray Panel** supporting Security Profile switching (`Local only` / `Anon only` / `All modes`), Start/Pause Tor & Hyper-V/Linux helpers, pinned Cloak Incognito app switches, Quick Bar toggle, and update notifications.

## 2. Floating Quick Bar (`⌥Space` / Global Hotkey)

Summon the **Floating Quick Bar** from anywhere—over your editor, terminal, browser, or email client—to ask a question without switching apps:

- **Configurable Hotkey:** Bind your preferred global trigger (`⌥Space`, `⌘⇧K`, or custom) under **Settings → Shortcuts → Quick Bar**. Uses Carbon global hotkeys on macOS so **zero macOS Accessibility permission** is required.
- **Instant Local vs. Cloud Pre-Send Check:** Answers default to your active Local model or chosen cloud mode. If you have **Private Data Mask** enabled and route via cloud, the Quick Bar runs a pre-send review before transmitting a byte, shows a single-submit lock while checking, and displays a grounded badge when **Local Folders (RAG)** are attached.
- **Built-in Offline Voice Dictation:** Click **Voice** inside the Quick Bar to dictate straight into the composer offline via Apple `SpeechAnalyzer` (macOS) or Windows Speech Recognition.
- **1-Click Open in Main Chat:** Hand off a Quick Bar answer into a full thread inside the main Cloak window with one click when a quick lookup turns into a deeper session.

> **Windows Note:** Windows registers global shortcuts via `tauri-plugin-global-shortcut` (`Alt+Shift+Space` for the Command Wheel and your configured Quick Bar binding), with a **Ctrl+Alt** vs **AltGr** guard so European keyboard layouts (`@`, `#`, `{`, `}`, `\`, `~`, `€`) are never hijacked inside text inputs.

> **Linux Note:** On X11, global hotkeys register natively via Tauri; on Wayland compositors that restrict global key-grabbing by apps, bind your compositor's custom shortcut command or click the system tray icon / **Settings → Shortcuts → Open** buttons directly.

## 3. Six-Sector Apps Radial Command Wheel (`⌥⇧Space` / `Alt+Shift+Space`, Upgraded in `0.11.4`)

Hold or tap **`Option + Shift + Space`** on macOS—or **`Alt + Shift + Space`** on Windows/Linux—anywhere on your desktop to open Cloak's **6-sector Apps Radial Command Wheel** across macOS, Windows, and Linux. Select any sector directly (or release inside the center cancel ring to dismiss cleanly) with double-enforced **Strict Offline Session** guards:

- **`Ask`:** Jump straight into Quick Bar, a new **Local Chat**, a new **Cloud Chat**, or a new offline **Voice Note**.
- **`Local`:** Open **Local Models**, **Library / Local Access**, **OpenFace 10x Hub**, **Secrets & SSH / Local PQC Audit**, or **Cloak Benchmarks**.
- **`Cloud`:** Jump directly into **Cloud AI Overview**, **Connected Apps (Cloak Incognito)**, **Paranoid Mode**, or your active cloud providers.
- **`Private`:** Open **Private Funds** (Privacy Pools v2, RAILGUN, Zcash, Aztec `zk.money`, PQAI, SEAL, Tacit, Zama) or **Trust & Proofs**.
- **`Work`:** Jump into **Taskmarket**, **Darkbloom**, **Antseed**, **Yukon**, **POIDH**, **IMD**, **Arkhai SCM**, **Bio/Molecule**, or **Malibu**.
- **`Regents`:** Deep-navigate directly into Regents products (**Techtree**, **Keyfleet**, **Patchbay**, **Autolaunch**, **SIWA**) and **All Apps** (automatically guarded whenever **Strict Offline Session** or **Local only** is active).

## Keyboard Shortcuts Across macOS, Windows & Linux

Every major sphere, chat mode, and action has a first-class keyboard shortcut (`Ctrl` replaces `⌘` and `Alt` replaces `⌥` on Windows & Linux):

| Action | macOS | Windows & Linux |
| --- | --- | --- |
| **Radial Command Wheel** | `⌥⇧Space` | `Alt+Shift+Space` |
| **Floating Quick Bar** | Custom in **Settings → Shortcuts** (e.g. `⌥Space`, `⌘⇧K`) | Custom in **Settings → Shortcuts** |
| **Switch Workspaces (Left Rail)** | `⌘⌥1` Chat · `⌘⌥2` Local · `⌘⌥3` Cloud AI · `⌘⌥4` Apps · `⌘⌥5` Private · `⌘⌥6` Work | `Ctrl+Alt+1`–`6` |
| **New Private Chat** | `⌘N` (mode auto) · `⌘1` Local · `⌘2` NEAR · `⌘3` Cloud · `⌘4` Anon | `Ctrl+N` · `Ctrl+1`–`4` |
| **Toggle Chat Sidebar** | `⌘⌥S` | `Ctrl+Alt+S` |
| **Pop Out / Dock Chat Window** | `⌘⇧P` | Workspace multi-window button |
| **Voice Dictation** | `⌘⇧D` | Composer Voice button / HUD |
| **Start / Pause Tor & VM Helpers** | `⌘S` | `Ctrl+S` |
| **Open Welcome Tour / Find / Back** | `⌘/` Tour · `⌘F` Find · `⌘[` / `⌘]` Back/Forward | `Ctrl+/` · `Ctrl+F` · `Alt+Left` / `Ctrl+[` |
| **Open Settings / Close / Stop** | `⌘,` Settings · `⌘W` Close · `⌘.` Cancel Turn | `Ctrl+,` · `Ctrl+W` · `Esc` |

> **macOS Services & Apple Shortcuts:** Right-click any selected text in Safari, Notes, Xcode, or Mail and choose **Services → Ask Cloak Privately**, **Scrub Secrets with Cloak**, or **Rewrite Privately** (`Systems Settings → Keyboard Shortcuts → Services`), or call Cloak actions inside **Apple Shortcuts** and Desktop **Widgets / Control Center**.

## Use Cases

### Use Case 1: Scrubbing a Copied `.env` or Key Before Sharing Screen
You copy a config snippet containing a live Stripe or SSH private key while preparing a bug report. Hit `⌥⇧Space` (`Alt+Shift+Space`), click **PROTECT → Scrub Clipboard**, and Cloak redacts credentials directly in your system clipboard before you ever paste into Slack, GitHub, or a terminal.

### Use Case 2: Instant Lockdown Before Opening Sensitive Local Work
Before opening tax documents or client contracts, press `⌥⇧Space`, click **POSTURE → Local only**, and click **ASK → Local Chat**. All cloud Connected Apps, remote MCP tokens, and wallet RPCs are immediately gated off without closing your active terminal tools.

### Use Case 3: Hands-Free Voice Memo From Any Window
In the middle of reading code or email, press `⌥Space` to open the Quick Bar, tap **Voice**, speak an architectural question using offline `SpeechAnalyzer`, and click **Open in Chat** to expand it alongside your saved Local Library folders.

## Try combining with…

- [Private Chat Workspace](/docs/cloak/chat) — pop out Quick Bar conversations into dedicated windows (`⌘⇧P`).
- [Connected Apps & Cloak Incognito](/docs/cloak/apps) — pin Claude Code or Hermes into the Menu Bar popover for 1-click Local/Cloud switching.
- [Security Profiles, Tor & Sandboxing](/docs/cloak/settings/security) — see what **`Local only`**, **`Anon only`**, and **`All modes`** enforce under the hood.
- [Complete Settings Reference](/docs/cloak/settings) — customize Quick Bar shortcuts, dock/tray visibility, and notification chimes.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Radial Command Wheel (`CommandWheel.swift` / `windows/src-tauri/src/lib.rs`):** Default global hotkey `⌥⇧Space` (macOS) / `Alt+Shift+Space` (`COMMAND_WHEEL_SHORTCUT` on Windows/Linux). Event focus guard `220ms` (`COMMAND_WHEEL_FOCUS_GUARD`). Selection is explicit point-and-click across 4 quadrants (`ASK`, `POSTURE`, `PROTECT`, `OPEN`); do not automate or document clickless "flick outward / release to run" behavior.
- **Menu Bar Popover (`Menu.swift`, `MenuBarIcon`, `MenuPanel.swift`):**
  - `MenuBarIcon.image(_:unread:darkbloomServing:bloomFrame:)`: renders 12-frame bloom animation when `darkbloomServing == true`, blue `NSColor.systemBlue` ring when `unread == true`, and live status dot (`green` running, `yellow` paused/ready, `red` needsAttention, `gray` changing).
  - Blue update dot (`18f17f9a`) appears in the popover Updates row when an update is available in **`All modes`**.
- **Shortcuts (`RegentsCloakApp.swift`, `MainWorkspaceView.swift`, `windows/src/lib/shortcuts.ts`):**
  - macOS Navigation `CommandMenu`: `⌘⌥1`–`6` switches `CloakSphere` (`.chat`, `.local`, `.cloudAndCredits`, `.connectedApps`, `.privateFunds`, `.localWork`).
  - Windows/Linux `shortcutFor(e)` (`shortcuts.ts`) filters `e.getModifierState("AltGraph")`, `isEditableEventTarget(e.target)`, and non-`[1-6s]` printables on `Ctrl+Alt` so European AltGr characters remain unaffected.
- **4-state status:** All shortcuts, Menu Bar popover, Quick Bar, and 2-ring Radial Command Wheel are live and active on macOS (`0.10.6`) and Windows/Linux Tauri desktop (with Wayland global-hotkey caveat documented above).

</details>
