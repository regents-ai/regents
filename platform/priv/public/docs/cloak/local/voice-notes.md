> **Cloak 0.11.x guide** · [Mac {{cloak_docs_release}}](/docs/cloak#mac-beta)

**Mac beta.** After upgrading from 0.11.12, open an earlier note to check its edited transcript and any actions you saved or dismissed.

## Try local voice on Mac

**Mac beta 9.** Quill can read the first sentence of a local reply while it writes the rest. For live conversation, use macOS 26 or later. Start a local model and choose a speech language installed on your Mac. Replies use the Mac’s voice. The Supertonic download is optional.

1. Open **Local → Voice**. To try the sample with the microphone off, choose **Play example**.
2. Click the microphone and allow access if asked. Ask “How many days are in six weeks?” Pause for a reply.
3. Ask “How many hours is that?” While Quill answers, say **“Wait”**, then ask your follow-up. The microphone stays on when you switch apps.
4. To end the call, say **“Stop listening”** or click the wave in the Mac menu bar. In Cloak, choose **Stop voice** or press **Escape**.
5. Choose **Show conversation** to read the full transcript.

**If you see only a dot**, stop listening and type in **Quill → Chat**. Beta 6 fixed one cause, a silent audio channel. We checked the fix with generated speech. A physical microphone check is still pending.

Small tiles follow your words as you speak. You can keep typing at the end of the dictation. Turn on **Reduce Motion** to hide the animation.

### Find or press a button

Ask “Which tools can you use?” to check what is available. In Cloak, choose a control by name or position to highlight it. You decide whether to click.

To let Quill press a button, use **Local only** or an **Offline Session** with Mac Accessibility access. Set up the microphone in **Local → Voice** and close Quick Bar. In **Quill → Agents → Agent controls**, choose **Start voice control** and switch to the window you want. Use English button names. Try “Click Next.”

Say **“Cancel”** to drop pending steps or **“Stop”** to end control. A completed press stays in effect. Control ends when you leave that window or after five minutes. Handle passwords, payments and approvals yourself.

### Download TinyASR for offline dictation

1. In **Normal Web**, open **Local → Voice → Speech to Text**. Choose **Download** next to **TinyASR** (36.3 MB). You can switch back to **Local only** when the download finishes.
2. On macOS 26 or later, open **Quick Bar**. Before starting the microphone, choose English, Spanish, Italian or Portuguese from the **Dictation language** menu. Cloak uses the installed pack for dictation in these languages. For a draft you can review before sending, hold **Control+Shift+Space** while you speak.
3. To transcribe a file instead, import a mono or stereo PCM WAV up to 32 MB in **Voice Notes**. TinyASR detects the language from the four it supports.

TinyASR turns speech into text. You still need a local chat model for answers. To use Apple Speech, choose another supported language or remove the TinyASR pack.

**Try a correction.** Ask “How many days are in five weeks, actually six weeks?” Pause after the correction. In **Show conversation**, one check means **Received by the model**. Two checks mean **Answered**.

To find a setting without changing it, say “Show me the language” in **Local → Voice**. When Quill asks “From or To?”, say “To.” Say “The other one” to highlight **From**. Move the pointer or leave the page to end the choice.

Check file counts against the source. With **Ask Each Time**, a local tool can stay off even if Quill gives a number.

For a draft you can review, hold **Control+Shift+Space** while speaking. Release to edit. Choose **Send** when ready.

### Save a note

Use the small microphone in **Voice Notes** to record a note. Select **Save**, check names and dates, then choose **Summarize**. Review **Tasks** against the transcript. If recording stops early, edit the words already captured.

For offline translation, choose two languages under **Translate**. Cloak supports English, French, German, Italian, Portuguese and Spanish.

## Voice Notes in 0.11.x

**Voice Notes** (**Local → Voice & Media → Voice Notes**, plus inline **Voice** dictation in **Chat** and **Quick Bar**) turns spoken thoughts, meetings, and imported audio or video files into searchable transcripts, structured summaries, and action items **100% offline**. Zero audio bytes and zero transcript bytes ever touch a cloud server unless you explicitly copy text into a cloud thread yourself.

> Transcribe locally, then check names, dates and commitments against the recording. Review the audience and remove private details before sharing a summary.

## How Offline Transcription & Read-Aloud Work Per Platform

Unlike apps that rely on cloud speech APIs or require downloading multi-gigabyte speech weights just to dictate a sentence, Cloak integrates natively with each operating system's offline speech pipeline and pairs it with optional **Supertonic 3** neural speech synthesis:

| Capability | macOS (`26+`, Apple silicon) | Windows (`10/11 x64`) | Linux (`x64` & `ARM64`) |
| --- | --- | --- | --- |
| **Live Mic Dictation & Voice Notes Recording** | Offline **Apple `SpeechAnalyzer` / `SpeechTranscriber`** | Offline **Windows Speech Recognition** (via `voice-transcribe.ps1` / WAV capture) | Typed / imported-text Voice Notes (mic STT not yet bundled on Linux) |
| **Imported Audio / Video File Transcription** | Local audio-track transcription via **`SpeechAnalyzer`** (`LocalContext`) | Offline **`media-transcript.ps1`** via Windows Speech (`<= 32 MB` PCM WAV / supported tracks) | Manual / external transcript paste into Chat or Library |
| **Summarization & Action Items** | Active **Local LLM** (`Inkling 2 Mini`, `Qwen4-35B-A3B`, `Qwen 3.5 4B`, or Ollama) | Active **Local LLM** (`llama.cpp` GGUF or Ollama) | Active **Local LLM** (`llama.cpp` GGUF or Ollama) |
| **Read-Aloud (TTS)** | System voices + optional **Supertonic 3 (`Supertone/supertonic-3` CoreML/ANE, `F1`, `44.1 kHz`)** | System voices + optional **Supertonic 3 (`Supertone/supertonic-3` ONNX Runtime, `F1`, `44.1 kHz`)** | System voices + optional **Supertonic 3 (`Supertone/supertonic-3` ONNX Runtime, `F1`, `44.1 kHz`)** |

> **Windows Note:** Windows offline speech recognition uses your PC's installed Windows Speech language pack. If Cloak warns `"Windows has no English speech recognition on this PC"`, add the offline English speech pack in **Windows Settings → Time & language → Speech**—no cloud telemetry or OpenAI key required.

> **Linux Note:** On Linux, **Supertonic 3** offline read-aloud (`Supertone/supertonic-3`, PIN-verified by SHA-256 and automatically idle-evicted by `MemoryGovernor`) works offline via ONNX Runtime (`ort`). Live microphone speech-to-text transcription (`transcribe_voice_wav`) is currently available on macOS and Windows only.

## Step-by-Step: Recording, Importing & Summarizing

1. **Open Voice Notes:** Click **Local** in the left rail (`⌘⌥2`), then select **Voice & Media → Voice Notes**.
2. **Record or Import:**
   - Click **Record** to capture live microphone audio offline (mic indicator pulses live; stop anytime to save immediately), **or**
   - Drag or pick an existing audio or video file to extract an offline transcript (`Audio transcript` / `Video audio-track transcript`).
3. **Generate Local Summary & Action Items:** Click **Summarize** on any saved note. Cloak sends the transcript strictly to your selected **Local** model (`VoiceNoteSummarizer`), extracts clean bulleted **Summary** + **Action Items** + source attribution (`modelUsed`), and saves them back into the encrypted store.
4. **Review Suggestions & Send to Chat:** Approve or dismiss extracted action items cleanly, or click **Open in Chat** to pre-fill a **Local Chat** draft with the transcript without leaking anything to Cloud AI.
5. **Manage Local Storage (`0o600`):** Voice Notes are saved locally with owner-only permissions (`0o600` files / sealed SQLite BLOBs on Windows & Linux) and excluded from macOS Spotlight and Time Machine. Click **Open Folder** on macOS to inspect or back up files, or delete any note permanently at any time.

## Enabling Supertonic 3 Offline Neural Voice

1. Open **Settings → General → Voice** (under `Local only` you'll pause Hugging Face downloads; switch temporarily to `All modes` for the one-time download, then lock back down if desired).
2. Click **Download** next to **Supertonic 3** (`Supertone/supertonic-3`, pinned by SHA-256 against Hugging Face commit `3cadd1ee`). Pause, resume, cancel, or remove anytime.
3. Toggle **Use downloaded voice** (macOS) / **Use downloaded neural voice (Supertonic 3)** (Windows/Linux) and optionally enable **Read aloud** so Cloak reads new answers aloud completely offline at `44.1 kHz`.

## Use Cases

### Use Case 1: Confidential Board / Legal Meeting Notes Completely Offline
Record a sensitive partner call in **Voice Notes** on your MacBook with Wi-Fi disabled. `SpeechAnalyzer` produces the full transcript locally, and `Inkling 2 Mini` summarizes decisions and follow-up items in seconds—zero third-party recording bot in the call, zero cloud upload.

### Use Case 2: Turning Long Video Walkthroughs Into Searchable Tasks
Drop an engineering demo recording onto **Voice Notes** or a **Local Chat** composer. Cloak extracts the spoken track locally on macOS/Windows and extracts crisp action items you can pull directly into a Project checklist.

### Use Case 3: Hands-Free Reading While Coding or Driving Safely (Desktop + Mobile)
Enable **Supertonic 3** read-aloud (`Read aloud: On`) in **Settings → General → Voice** and dictate prompts with `⌘⇧D`—getting fast spoken answers from your local model with zero external TTS API calls.

## Try combining with…

- [Models & Studio](/docs/cloak/local/models) — upgrade your local model (`Inkling 2 Mini` or `Qwen4-35B-A3B`) for sharper meeting summaries and action-item extraction.
- [Local Access, Library & Permissions](/docs/cloak/local/access) — search saved voice transcripts alongside approved project docs inside Local Chat.
- [Projects](/docs/cloak/local/projects) — keep client notes separate and ensure action-item keywords join Private Data Mask if you later work via Cloud Connected Apps.
- [Quick Controls](/docs/cloak/quick-controls) — launch a new Voice Note directly from the **ASK** quadrant of the Radial Command Wheel (`⌥⇧Space`).

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **STT architecture:**
  - macOS (`LocalVoice.swift`, `VoiceNotesView.swift`, `LocalContext.swift`): native Apple `SpeechAnalyzer` + `SpeechTranscriber` (live mic + imported audio/video tracks).
  - Windows (`workspace_voice.rs`, `attachments.rs`, `voice-transcribe.ps1`, `media-transcript.ps1`): offline Windows Speech Recognition via PowerShell subprocess wrapped in `ProcessJobObject` (max `32 MiB` RIFF/WAVE payload, `240s` timeout).
  - Linux (`workspace_voice.rs`): `transcribe_voice_wav` returns `"Offline voice transcription is currently available on Windows only."` (`#[cfg(not(windows))]` under Tauri).
- **TTS (`Supertonic 3`):** Repository `Supertone/supertonic-3` pinned at commit `3cadd1ee`, voice style `F1.json`, `44.1 kHz` sample rate (`Supertonic3Manager` on Apple CoreML `.cpuAndNeuralEngine` + `int4` ANE vector estimator; `SupertonicVoiceManager` on `ort` ONNX Runtime on Windows/Linux). Auto-unloaded after `DEFAULT_AUXILIARY_IDLE_TIMEOUT` by `MemoryGovernor`.
- **Storage & privacy boundary:**
  - macOS: Owner-only (`0o600`) files in `VoiceNotesStore.shared.folder`, excluded from Spotlight & Time Machine.
  - Windows/Linux: AEAD-sealed SQLite rows in `voice-inbox.sqlite3` (`seal_note` / DPAPI / keyring master key).
  - Zero code path from Voice Notes to Private Cloud Inference or Connected Apps (Cloak Incognito), unless user explicitly pastes text out.
- **4-state status:** Active in `0.10.6` on macOS and Windows; Linux supports encrypted storage, local LLM summarization, and Supertonic 3 ONNX TTS (mic STT unavailable on Linux). Note: Cloak uses OS speech + Supertonic 3, not Whisper.

</details>
