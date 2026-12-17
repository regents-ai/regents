> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

Open **Chat** with `⌘⌥1` on Mac or `Ctrl+Alt+1` on Windows and Linux. Check the selected model and where it runs before sending a message.

**Drafts, Local notes, and Ask Again (`0.11.0-beta.1`).** On Windows and Linux `0.11.0-beta.1`, unsent drafts stay with their conversations as you move around the app, leaving Chat no longer turns **Local notes** back on, and **Ask Again** lets you retry a text-only question on an installed built-in model after a local server fails (naming the model before retrying). *(On older Windows or Linux `0.10.7-beta.1`, save unsent text privately before leaving Chat and recheck **Local notes** before sending.)*

**Work-to-Chat isolated drafts (`0.11.0`).** Opening a task or review from **Work** (Taskmarket, POIDH, IMD, or Arkhai) creates a separate editable draft while keeping your earlier text and attachments in their own conversation. Taskmarket drafts leave out automatic project notes, memory, skills, and folder search.

## Photos in Local Chat

**A local server can forward requests.** Check the full server address and model in [Local Servers](/docs/cloak/local/models). Cloak can’t verify where an external server processes your message, even if its address starts with `127.0.0.1`. A model name alone can give the wrong impression about photo support. Confirm support in the server before attaching photos.

On **Windows and Linux `0.11.0-beta.1`**, changing the model or server address leaves earlier photos out of the next request (earlier text can still follow the conversation). On **Mac builds 878 and 919** (and older Windows/Linux `0.10.7-beta.1`), a new request after switching servers can still include earlier photos—start a new chat before switching if you want to leave earlier text and photos behind.

## Encrypted Local History & Thread Isolation

- **On-disk ChaCha20-Poly1305 Vault:** When **Settings → General → Save chat history** is on (default), conversations are authenticated with ChaCha20-Poly1305 inside owner-only (`0o700`) app support directories—never plain JSON, never synced to iCloud or cloud backups, and excluded from Spotlight and Time Machine on macOS.
- **Ephemeral RAM-Only Mode:** Switch **Save chat history** off in **Settings → General** (or open temporary chats) to hold new threads strictly in RAM; closing or quitting Cloak shreds them completely.
- **Mode Locked on Turn 1:** Once a thread sends its first turn under a mode (`Local`, `NEAR AI`, a Cloud provider, or `Anon Inference / zkAPI`), that mode cannot be silently swapped to a cloud model later. You can switch the **Venice ↔ Boundless / Cloud** rail on existing cloud threads, and Cloak explicitly asks whether to **Start New Thread** or **Send All Thread Context** (rotating Tor circuits if needed) before sending a byte.
- **Safe Delete & Draft Isolation (`ChatTurnAndDraftLifecycle.tla`):** Deleting a chat cancels in-flight async persistence cleanly so deleted threads never resurrect, and per-chat cloud review dialogs are scoped strictly to the active thread ID.

## Choosing a Model: 2-Part Cloud Picker & Hover Local Download

Right below or inside the composer, Cloak splits model selection cleanly so you never have to guess where a prompt will run:

### 1. Local Models With Hover Download & Disk Checks
Open the **Local** mode picker to choose any downloaded MLX or `llama.cpp` GGUF model, or any auto-discovered loopback server (**Ollama**, **LM Studio**, **mlx-serve**, **Splash**, **TensorFold**). If a recommended local model isn't installed yet, hovering its row previews the exact download size alongside your computer's live **available disk space** and starts verification right from the picker—no extra settings trip required.

### 2. Two-Part Cloud Provider + Model Selector
Switch to a **Cloud AI** mode to choose:
1. **Left pill — Provider:** Choose **Anon Inference (`zkAPI`)** (circle-framed Ethereum mark), **NEAR AI**, **Boundless**, **Venice**, **Surplus**, **Orbio** (`Incognito` vs `Gateway`), **OpenGradient** (`OHTTP` vs `$OPG x402`), **Chutes** (macOS/Linux), **Prime Intellect**, **OpenRouter**, **Engy**, **DeepInfra**, or **AkashML**—rendered with real company marks (`ProviderMarks` / `ProviderLogos`) and clear TEE / ZDR / Tor / retention posture.
2. **Right pill — Model:** Pick from the provider's live `/v1/models` catalog (or signed overlay) with context length, reasoning/tool tags, and per-million-token pricing shown upfront.

If your active **Security Profile** is **`Local only`**, cloud providers show as locked with a clear explanation; under **`Anon only`**, only **`Local`** and **`Anon Inference (zkAPI)`** are unlocked.

On Mac, the **Anon Inference** privacy dots stay visible when Tor is paused. Check Tor’s status before sending. The dots alone don’t mean Tor is running.

## Diverse Startup Suggestions, Attachments, Voice & Pop-Outs

- **Diverse Empty-State Suggestions:** New blank chats surface curated, non-repetitive starter prompts spanning code review, document synthesis, local privacy checks, and math/reasoning—adapted to whether you are in Local or Cloud mode.
- **Vision Images & File Attachments:** Attach PNG/JPEG screenshots, PDFs, code files, or audio/video recordings via the composer paperclip button or drag-and-drop.
  - With the **built-in engine**, supported images go to vision projectors (e.g., `Qwen 3.5 4B MLX` or `Inkling 2 Mini Ora` + `mmproj` on `llama.cpp` `libmtmd`), and audio/video files transcribe locally via Apple `SpeechAnalyzer` (macOS) or Windows Speech.
  - On **Cloud**, **Pending attachments stay strictly per-thread** and clear automatically if you switch back to another thread or out of Local mode. Private Data Mask scans text attachments before any upload.
- **Voice Dictation & Read-Aloud (`⌘⇧D`):** Press `⌘⇧D` (or click **Voice**) to dictate offline straight into the prompt box. Toggle **Read aloud** in **Settings → General** (or per-reply) to hear answers read back offline via Apple system voices or the neural **Supertonic 3** voice (`44.1 kHz` CoreML/ONNX).
- **Pop-Out Chat Windows (`⌘⇧P`):** Keep one chat floating beside your IDE or browser while working in **Local**, **Apps**, or **Private** spheres inside the main window.
- **Built-in MicroVM Agent Box (Hammer Toggle):** Inside **Token Inference** or **zkAPI Anon Inference** threads on macOS/Hyper-V hosts, toggling the **Agent** hammer icon runs the built-in coding agent inside an ephemeral **NIC-less Sealed Linux MicroVM** (`vsock:8030` → `vsock:8742`), isolated from your host filesystem and Local Access folders, with tool web traffic forced through `torsocks` over Tor.

## Pre-Send Cloud Review & Sent Receipts

Before Cloak dispatches a turn to any Cloud rail (or when **Private Data Mask** catches an API key, `.env` credential, PEM key, or masked PII entity):

1. You see the **Pre-Send Review** (or interactive **Private Data Mask** alert) showing what was blocked, masked (`[EMAIL_1]`, `[PATH_1]`, `[PROJECT_TERM_1]`), or locally paraphrased by **`Qwen 3.5 9B`**.
2. Choose **Block**, **Scrub & Send**, **Reroute Local (`$0`)**, or confirm the clean masked payload.
3. After the turn settles, click the turn's receipt pill (or open **Settings → Status & Proofs**) to inspect the **Sent Cloud Receipt** (`Original` vs. exact **Sent** body, destination host, TEE/RSA-PSS signature verification verdict, TLS cipher/PQ status, and token/cost telemetry—held in RAM only for the current session).

## Phone Handoff & Companion (`Regents Mobile`)

Inside **Chat → Phone Companion** (and **Settings → General → Remote Control** + **Remote Hosts**), you can pair your **iPhone (TestFlight)** or **Android** device over E2EE LAN or Tailscale. Paired phones can:
- Stream chats backed by your desktop's big local models (`Qwen4-35B-A3B`, `Qwen 3.8 Flash Next`, `Ollama`),
- Review **Live Activity** & **Private Inbox** items, and
- Co-sign high-risk **Taskmarket** payouts or **Private Funds** actions with Face ID / biometrics—all instantly disabled if you switch the desktop to **`Local only`** or tap **Emergency Lock** (`PhoneCompanionBrokerAndLock.tla`).

> **Windows & Linux Note:** Tauri desktop shares the encrypted ChaCha20-Poly1305 chat store, 2-part Provider + Model picker, inline hover download checks, diverse Suggestions, Pre-Send Review, Sent Receipts, and Phone Companion pairing. Pop-out chat windows (`⌘⇧P`) are macOS-native today while Windows/Linux support the collapsible chat drawer (`Ctrl+Alt+S`) and separate **Quick Bar** (`Windows`/`Linux`) windows.

## Use Cases

### Use Case 1: Comparing Two Reasoning Answers Without Data Exposure
Open a **Local** thread (`⌘1`) using **Inkling 2 Mini** or **Qwen4-35B-A3B** to explore confidential product strategy with your **Portable AI Profile** active. Then open a fresh **Cloud** thread (`⌘N`) under **NEAR AI (`E2EE v4 TEE`)**—Cloak guarantees zero bleed from your local thread or Local Access into the cloud request.

### Use Case 2: Analyzing Screenshots & Error Logs Safely
Drag a stacktrace screenshot and paste terminal output into a **Cloud** chat. **Private Data Mask** catches a stray Bearer token or AWS key in the pasted log and masks internal file paths (`/Users/alice/…`) before calling a vision-capable route, then restores masked identifiers cleanly inside the readable answer.

### Use Case 3: Remote Desktop Chat From Your Couch
Leave Cloak running on a 64 GB+ Mac Studio at home with `Qwen 3.8 Flash Next` loaded, pair your iPhone in **Phone Companion**, and prompt your desktop's full local model privately from your phone over encrypted Tailscale with `$0` token cost.

## Try combining with…

- [Models & Studio](/docs/cloak/local/models) — inspect GGUF/MLX fits or import a custom local model for Chat.
- [Private Data Mask, Disclosure Firewall & Spend Guardrails](/docs/cloak/firewall) — tune exactly what Chat and Cloak Incognito scrub vs mask.
- [Cloud AI Overview, Credits & Bridges](/docs/cloak/cloud) — see all 13 providers side-by-side by TEE attestation, ZDR, Tor, and payment rail.
- [Menu Bar, Quick Bar & Radial Command Wheel](/docs/cloak/quick-controls) — launch Chat modes directly with `⌘1`–`⌘4` (`Ctrl+1`–`4`) or `⌥Space`.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Shortcuts:** Switch to Chat sphere `⌘⌥1` (`Ctrl+Alt+1`), Toggle sidebar `⌘⌥S` (`Ctrl+Alt+S`), Pop-out window `⌘⇧P` (macOS), Dictation `⌘⇧D`, New chat `⌘N`, Mode-specific new chat `⌘1` (`llama`), `⌘2` (`near`), `⌘3` (`token` / cloud), `⌘4` (`zkapi`).
- **Chat storage & encryption:** Owner-only (`0o700` dir / `0o600` files) ChaCha20-Poly1305 AEAD store keyed in OS keychain/DPAPI/Secret Service when `savedChats == true`; memory-only when `savedChats == false`. Verified against `ChatTurnAndDraftLifecycle.tla` (`DeletedChatNeverResurrects`, `SwitchNeverCrossesChatReview`, `NoDoubleSubmitWhileCheckingCloud`).
- **Ephemeral KV cache security:** When `persistEncryptedKVCache == false` (default), prompt prefix cache keys stay ephemeral in RAM and shred on quit or Emergency Lock (`ShredKvCacheOutcomeDto`).
- **Sent Receipts:** Kept in-memory per session; exportable as SHA-256-fingerprinted redacted `0o600` JSON via **Settings → Status & Proofs** (never contains raw prompts, secrets, or plaintext PII originals).
- **Platform notes:** Pop-out single-conversation window (`popOutConversation`) is macOS-specific; multi-window HUD/Quick Bar + drawer chat parity runs on Windows and Linux via Tauri v2 (`MultiWindowHudAndHibernation.tla`).

</details>
