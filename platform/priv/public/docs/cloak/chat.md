> **Cloak 0.11.x guide** · [Mac {{cloak_docs_release}}](/docs/cloak#mac-beta)

**Mac beta.** Select the feather in the sidebar to open Quill. With the default dark theme, blue buttons have white labels. Open the model picker, search by name and choose **Compare** on two models. Remove one to try a different model. If saving fails, choose **Retry save** to keep the conversation without resending the question.

In **Quill → Chat**, choose **… → Rename** beside a chat. Press Return to save or Esc to cancel. Your draft stays put. Choose **+ New** to start a chat outside the search results.

### Follow a request in Team

In **Quill → Chat**, open a trusted project, choose a local model and select **Agent**. Ask for a second opinion from a connected agent. Expand **Team** below the reply to follow the work. For a solo reply, the strip stays hidden.

- **Review** opens the matching request in **Agents**. Check the recipient and the text before you decide. Declining one request keeps the other results.
- **Sent** means the request is in the project inbox. The agent may read it later.
- **Open result** shows the answer for that request. If you asked the same agent twice, use the number next to its name to match each reply.
- **Reply** adds a request to your draft asking Quill to follow up with that agent. If Quill hasn’t used the result yet, **Continue** drafts a follow-up for Quill. Edit or undo the draft before you choose **Send**.

Stopping Voice ends the call. A request already sent to the project inbox stays there.

### Guide a local task

Start a local project task in **Local Only**. Open **Quill → Agents → Agent controls**, choose **Guide by voice** and give a correction. Your project permissions still apply.

Move the pointer in Cloak, type or switch apps to pause. Let the current step finish. Expand the steps in Chat to check any uncertain result before retrying. Ending voice leaves the task open. Choose **Stop** on the task to end it.

### Talk to Quill

Quill keeps your typed edits and punctuation when dictation finishes. With a local Qwen model, the reasoning limit you choose applies to the next reply.

**On Mac beta 9**, use **Local only** or an **Offline Session**. In an Agent chat with a local model and an approved project, leave the draft empty and start voice. Try “Ask Nanocode to read README.md and summarize it.” Ask “Team status” or request a local second opinion. Review changes yourself. To hand work to an external agent, choose it separately in **Team**.

With [Mac beta 4 build 2682 or later](/docs/cloak/install#mac-beta) on macOS 26 or later, start a local model. Open **Local → Voice** and click the microphone. Pause for a spoken reply. Ask a follow-up, interrupt the answer or press **Escape** to finish.

The microphone stays on when you switch apps. If you see only a dot while speaking, [stop listening](/docs/cloak/local/voice-notes) and type your question.

### Ask about a scan

Drop a receipt, PDF or document into Quill. Check the text Cloak read on your Mac, especially totals, dates and any unreadable pages. If two files have the same name, preview them before removing one. If Cloak flags an attachment, fix it or remove it and keep typing. Switching providers keeps your draft. When comparing a local reply with a cloud reply, review the cloud draft before sending it. It leaves out local attachments and earlier messages.

### Try Quill offline

1. Open **Predict** in a saved chat with a local model. Choose **Conviction** for your own messages or **External Research** for completed model replies. Only new turns from the selected sources count.
2. Select **Try sample markets**. With Conviction on, send “I think Atlas 4 will be public by January 31, 2030.” When the model finishes, return to Predict and check the quote. All sample markets are fictional.
3. Check the forecast before saving it. Open **Memory** to correct or forget a saved forecast. Forgetting it leaves the chat in place.

**Paper sizing** never places an order. **Load Coinbase markets** requests a public event list using the Coinbase CLI. It sends no chat text. **Open Coinbase** uses the same Coinbase for Agents account as Money and Work. See the [Quill walkthrough](https://github.com/regents-ai/cloak/blob/0.12.0-beta.10-2787/docs/quill.md) for what stays saved after a restart.

### Compare a forecast

**Mac beta 9.** In **Regents → Predictions**, switch between **Coinbase Markets** and **Cloak {Predict}** to keep your search. Browse public Kalshi markets without a Coinbase account. Choose the chats to match, set separate limits for your messages and replies, then try the H100 example. Compare current offers with evidence from Chainagent. Estimates place no orders.

Open **Regents → All Apps → Predictions**. Pick one topic to compare Coinbase and Chainagent. Ask a model to refine your forecast, then review the draft. Positions stay on paper.

### Chat in 0.11.x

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

## Diverse Startup Suggestions, Attachments, Voice & Pop-Outs

- **Diverse Empty-State Suggestions:** New blank chats surface curated, non-repetitive starter prompts spanning code review, document synthesis, local privacy checks, and math/reasoning—adapted to whether you are in Local or Cloud mode.
- **Vision Images & File Attachments:** Attach PNG/JPEG screenshots, PDFs, code files, or audio/video recordings via the composer paperclip button or drag-and-drop.
  - With the **built-in engine**, supported images go to vision projectors (e.g., `Qwen 3.5 4B MLX` or `Inkling 2 Mini Ora` + `mmproj` on `llama.cpp` `libmtmd`), and audio/video files transcribe locally via Apple `SpeechAnalyzer` (macOS) or Windows Speech.
  - On **Cloud**, **Pending attachments stay strictly per-thread** and clear automatically if you switch back to another thread or out of Local mode. Private Data Mask scans text attachments before any upload.
- **Voice Dictation & Read-Aloud (`⌘⇧D`):** Press `⌘⇧D` (or click **Voice**) to dictate offline straight into the prompt box. Toggle **Read aloud** in **Settings → General** (or per-reply) to hear answers read back offline via Apple system voices or the neural **Supertonic 3** voice (`44.1 kHz` CoreML/ONNX).
- **Pop-Out Chat Windows (`⌘⇧P`):** Keep one chat floating beside your IDE or browser while working in **Local**, **Apps**, or **Private** spheres inside the main window.
- **Built-in MicroVM Agent Box (Hammer Toggle):** Inside **Token Inference** or **zkAPI Anon Inference** threads on macOS/Hyper-V hosts, toggling the **Agent** hammer icon runs the built-in coding agent inside an ephemeral **NIC-less Sealed Linux MicroVM** (`vsock:8030` → `vsock:8742`), isolated from your host filesystem and Local Access folders, with tool web traffic forced through `torsocks` over Tor.

## Review a cloud request

A cloud request can include earlier messages, a summary or material from a connected tool. To ask about one passage, start a fresh chat and paste only that passage. Check the model, provider and attachments.

1. If **Pre-Send Review** or **Private Data Mask** appears, read the outgoing text. A rewritten message can still contain a name, ticket number or distinctive detail.
2. Remove anything you do not want to share. If the task needs the original material, keep it in a [local chat](/docs/cloak/local/access).
3. Where available, open **Sent Cloud Receipt** or **Settings → Status & Proofs** to compare the original and sent text. Check the destination and the provider’s billing record if the reply was interrupted.

[Compare what different providers can see](/docs/cloak/cloud).

## Phone Handoff & Companion (`Regents Mobile`)

Inside **Chat → Phone Companion** (and **Settings → General → Remote Control** + **Remote Hosts**), you can pair your **iPhone (TestFlight)** or **Android** device over E2EE LAN or Tailscale. Paired phones can:
- Stream chats backed by your desktop's big local models (`Qwen4-35B-A3B`, `Qwen 3.8 Flash Next`, `Ollama`),
- Review **Live Activity** & **Private Inbox** items, and
- Co-sign high-risk **Taskmarket** payouts or **Private Funds** actions with Face ID / biometrics—all instantly disabled if you switch the desktop to **`Local only`** or tap **Emergency Lock** (`PhoneCompanionBrokerAndLock.tla`).

> **Windows & Linux Note:** Tauri desktop shares the encrypted ChaCha20-Poly1305 chat store, 2-part Provider + Model picker, inline hover download checks, diverse Suggestions, Pre-Send Review, Sent Receipts, and Phone Companion pairing. Pop-out chat windows (`⌘⇧P`) are macOS-native today while Windows/Linux support the collapsible chat drawer (`Ctrl+Alt+S`) and separate **Quick Bar** (`Windows`/`Linux`) windows.

## Use Cases

### Use Case 1: Compare two answers

Ask a local model to quote the source of a claim. In a fresh cloud chat, share an excerpt you are comfortable disclosing and ask what it leaves unanswered. Check both replies against the original.

### Use Case 2: Explain an error log

Start locally. Remove keys, customer names and internal addresses from a copy before sharing any lines with a provider. Check screenshots separately. Text masking can miss information visible in an image.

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
