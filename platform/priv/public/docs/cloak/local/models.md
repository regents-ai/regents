> **Cloak 0.11.x guide** · [Mac {{cloak_docs_release}}](/docs/cloak#mac-beta)

**Mac beta.** Check both figures before downloading. Disk space is where the model stays after you quit Cloak. Memory is what your Mac uses while the model runs. If memory is tight, choose a smaller model.

**In beta 6**, if a download stops advancing, the last byte count stays visible while Cloak waits for the server. Cancelling clears the waiting message. **Resume** means there is saved progress. If no data was saved, choose **Download**. If a new file fails verification, retry the download. You can keep the rest of the model. If your network mode blocks downloads, open **Connection Settings** from setup to review it.

**Share a local model with Terminal on Mac beta 9.** On Apple silicon, install [Nanocode](https://github.com/nanocodexyz/nanocode) and its [offline engine](https://github.com/nanocodexyz/nc-offline-engine#build--install-macos-apple-silicon). The first model download is about 33 GB. The engine can save prompt prefixes on disk.

1. Run `nanocode --model offline` in Terminal. Keep the default local address.
2. In **Local → Models → Engines**, click **Refresh Servers**. Under **Nanocode Offline**, choose **Approve Endpoint** and **Use in Chat**.
3. In **Quill → Chat**, choose **Nanocode Offline**. If the address changes, approve the new one. Cloak pauses external servers during **Offline Session**.

Open **Local → Engines** to see which runtimes your Mac supports, including TensorFold and mlx-serve. Use **Model Studio** to inspect a local GGUF file. In Chat, installed models appear first. You can switch models without unloading the previous one yourself. Switching to another model during a download keeps the first model’s saved progress visible.

**Before downloading**, check disk space and memory. For example, the Qwen4 35B BaseQuant V1 download takes about 26.5 GB of disk space. Cloak recommends at least 48 GB of memory to run it. If a download stops, check whether the disk is full, the folder needs permission or the server is busy.

Open **Local → Models** to choose a model for **Local Chat**. If you already run a model in Ollama or LM Studio, look under **Local Servers** first. You may be able to use it without downloading another copy.

In Cloak 0.12.0, search for **Muse Glimmer 1.5** in **Local → Models**. Choose a 30B variant that fits the available memory on your device.

**Switching local servers with photos.** Cloak can infer image support from a model’s name—confirm support in the server before attaching photos. On **Windows and Linux `0.11.0-beta.1`**, changing the model or server address leaves earlier photos out of the next request while earlier text can still follow. On **Mac builds 878 and 919** (and older Windows/Linux `0.10.7-beta.1`), a new request after switching servers can still include earlier photos—start a new chat before switching if you want to leave earlier text and photos behind.

See [Photos in Local Chat](/docs/cloak/chat) for server changes and retries.

## Top Stories (Human + Agent)

1. **Run fast AI on your Mac, no setup required (`Local → Models`):** Pick a hardware-matched model under **Recommended for This Mac** and start chatting offline—no account, no Python environment, and no cloud bill. Cloak coordinates three zero-Python Apple Silicon workers automatically (`vmlx-worker` with RAM-only paged KV cache and Quick/Standard/Thorough effort, `llama-worker` for Metal GGUF + `libmtmd` Photos Q&A + Unfiltered LoRA, and `nano-worker` for DFlash 2) and checks every model file by SHA-256 before loading. One shared **MemoryGovernor** keeps Chat, Quick Bar, Library, and Connected Apps from fighting over unified RAM—holding the heavy slot cleanly across 4 cancellation states (`requested` → `transportClosed` → `engineAcknowledged` → `computeQuiescent`) when you click **Stop** and unloading idle models automatically.
2. **One honest local gateway for desktop chat and coding agents:** Already running **mlx-serve** (`127.0.0.1:11234`, `v26.12.4+`), **Splash**, **TensorFold**, **LM Studio**, **Ollama**, **Darkbloom Local**, or custom numeric loopback endpoints like **oMLX** or **mlx-exl3** (up to 8 custom `127.0.0.1` servers)? Attach the server once in **Local → Models → Local Servers** so Cloak Chat, Quick Bar, and [Connected Apps](/docs/cloak/apps) (`127.0.0.1:8742`) share it without duplicate downloads. External servers stay clearly labeled **External · Unverified** with HTTP redirects disabled, model-ID echo verification (`--strict-model-ids`), `< v26.12.4` KV-corruption warnings, and text-only guards on `mlx-exl3`. Click **Use Built-in** anytime to return to Cloak's sandboxed workers.
3. **Opt-in Seatbelt-confined Managed `mlx-serve` & honest roadmap:** On Apple Silicon Macs running macOS 26.2+, Stage 1B opt-in **Managed `mlx-serve`** (Seatbelt network-denied except loopback, RAM-only, `--strict-model-ids`) is implemented on `origin/main` while **default remains `vmlx-worker`** and your engine choice stays strictly binding (Cloak never switches silently). Distribution of the signed downloadable `mlx-serve` runtime-pack archive is staged separately—keep **MLX engine** on `vmlx-worker` or attach external `mlx-serve` on `127.0.0.1:11234` until the signed pack is published. Native zero-Python Swift/Metal `oQh v2` and `EXL3 V2` workers (M2–M3) and dedicated Windows CUDA / Linux ROCm engine qualification (M4) are planned next—not yet shipped.

## Download a model and open Local Chat

These steps cover **Mac 0.10.8 (774)** and **Windows and Linux** (`0.11.0-beta.1` and earlier). Mac builds 878, 919 (`0.10.10 Stable`), and 985 (`0.11.0 Beta`) add explicit **Verify**, **Resume**, and **Repair** controls below. Check the version on each device.

1. Open **Local** with `⌘⌥2` on Mac or `Ctrl+Alt+2` on Windows and Linux. Select **Models**.
2. Under **Available to Install**, compare the download size, free disk space and memory requirements. Select **Download**. On Mac you can also choose **Install** under **Recommended for This Mac**.
3. To keep your progress, choose **Pause**, then **Continue**. If no bytes were saved, the button may still say **Download**.
4. When installation finishes, choose **Chat** on that model. Check the selected name in Local Chat and try a short prompt. The first reply may take longer while the model loads.

**On Mac**, let the **Apple Silicon MLX Engine** finish installing if the model needs it. The trash button opens **Remove** and deletes the model files after confirmation. In build 774, **Update** can remove the installed files and fetch the same catalog version again. Keep a copy of a working model before replacing it.

**On Windows and Linux**, **Cancel Download** discards download progress. Use **Pause** if you plan to continue. Cloak checks the downloaded files automatically. **Installed** means the files are present. **Start model** starts the local engine and **Serving** means it is running. **Chat** selects the model and opens Local Chat. Both actions require a GGUF model and the llama.cpp engine. If startup reports a repairable file problem, choose **Repair Model**. Keep a copy of any model you need before replacing it.

### Choose which connections to allow

Check **Allowed connections** before starting. A fresh desktop setup allows cloud connections. **Strict Offline Session** is off by default. Cloak seeds only when you explicitly start sharing.

| Mac | Windows and Linux | What you can do with Strict Offline Session off |
| --- | --- | --- |
| **Local only** | **Local PC only** | Start a model download, inspect a Hugging Face repository or browse OpenFace and download over HTTPS. |
| **Anon only** | **zkAPI only** | Use installed models, import local files and inspect local torrent metadata. Direct model downloads and online catalog checks are unavailable. |
| **All modes** | **Cloud allowed** | Use HTTPS, refresh the online catalog and check publisher changes. Peer sharing has additional requirements. |

Turn on **Strict Offline Session** to block online model lookups, weight downloads and peer transfers. Local import and offline inspection remain available. Install the engine and model before going offline. Direct downloads expose your IP address to the source.

## Download and check a model in Mac 0.10.10 Stable / 0.11.0 Beta and Desktop 0.11.0-beta.1

Mac `0.11.0` Beta (`origin/main` + `origin/beta`) hardens local model storage and workflows—fixing Ollama blob imports, Hugging Face symlinks, sibling GGUF pins, unique profile IDs, Codex import, recipe splits, tool-call schema validation, single-owner MLX LoRA training drain, experimental `EXL3` evaluation catalog entries, loopback `mlx-serve` (`:11234`, `v26.11.4+` / `v26.12.4+`) + `Splash` + `TensorFold` + `LM Studio` + `Ollama` + `Darkbloom Local` discovery, **[OpenFace / Model Swarm + Pirate Face](/docs/cloak/local/openface-swarm)** (offline snapshot, Tor `.onion`, selective quant, SHA-256 verification), and **[Cloak Benchmarks](/docs/cloak/local/benchmarks)** (`Local → Models → Benchmarks` + `cloak bench` publishing signed `cloak-bench/1` receipts to `/cloak/benchmarks`). Windows and Linux `0.11.0-beta.1` add catalog fallback on failed refresh, grouped publisher change checks, OpenFace signer updates, non-blocking transfer status, confined Linux P2P sharing (Landlock ABI 4+), and advisory CLI checking (`cloak models check <file.gguf>`). If you see **Continue** on Mac or cannot find **Verify**, check your installed version.

### Check or repair a built-in model

On **Mac**, open the downloads from the menu bar or return to **Local → Models**. Choose **Resume** after pausing or **Retry** after a failed transfer. **Cancel Download** discards partial files and keeps completed files. **Remove** deletes the installed copy.

Under **Installed Models**, choose **Verify** when offered. This checks every file against the SHA-256 hashes in your version of Cloak. You can open **Chat** without repeating an optional check.

- **Model files verified** means the files match. **Installed**, **Loading** and **Ready** tell you whether the model is on disk, loading or ready to answer with the selected adapter.
- If Cloak cannot read a file, choose **Retry**. For a **File mismatch**, choose **Repair**. Allow space for a second copy. Cloak checks the replacement before switching folders. A failed repair or **Cancel Replacement** leaves the previous files in place.
- If **Chat** is unavailable, finish installing the engine. If **Unfiltered** is on, install the model’s adapter or turn it off under **Behavior**. Changing the model or adapter while a question is waiting returns the question to your draft.

On **Windows and Linux**, choose **Continue** to resume a paused download. Cloak checks files automatically. Choose **Repair Model** when offered. The separate **Verify** button and replacement procedure above are Mac features.

### Review an OpenFace archive before downloading

Use the built-in catalog for a model you want to run immediately. Use **Model Sharing** to review an archive, including its exact revision and files. Downloading an archive alone does not make it available in Chat.

1. On Mac, open **Local → Models → Model Sharing (OpenFace + ModelTorrent)** and choose **Browse**. On Windows and Linux, open **Local → Models → Import & Pin GGUF Models → Model Sharing** and choose **Browse OpenFace**.
2. The panel starts collapsed. The default mirror is `https://openface.co` and **Hide pickle files** starts on. Search by repository name. Expand the file count to check the URLs, sizes and SHA-256 hashes. Review the revision, license and total size. The download covers the listed bundle or part.
3. Choose **HTTPS** for a direct download from the listed Hugging Face revision. This is the default on every desktop and the available download method on Windows. If the listing changes, browse again and review the new revision before starting.
4. Follow **Transfers** through **Verifying SHA-256…** to **Verified**. Allow the final check to finish. For a failed transfer choose **Retry HTTPS** or **Retry P2P** when offered. If you stopped the transfer or the result disappeared, browse again. **Dismiss** hides the finished entry.
5. Under **Verified local bundles**, choose the folder icon to reveal the files in Finder, File Explorer or your Linux file manager.

**Verified** means the files match the archive listing. To check their origin, compare the hashes with those the publisher provides for the same revision.

On **Mac**, a matching listing can offer **Use for Chat**. It verifies and selects an installed built-in copy with matching files. Then open Local Chat. If the built-in is missing, install it in **Local → Models** so Cloak can reuse matching files. **Archive only** means there is no matching built-in chat model. On **Windows and Linux**, select an installed GGUF in **Models** to chat.

If a result is missing, check the search and filters. If the mirror omits required file details, use a complete listing. To examine a local `.torrent` path or magnet link offline, select **Inspect**. Inspection does not install files or join a swarm.

### Decide whether to share with peers

**HTTPS works without peer sharing.** HTTPS remains the default on every desktop. **Linux `0.11.0-beta.1`** enables opt-in confined peer-to-peer transfers when the sharing helper and **Landlock ABI 4 or later** (available from Linux 6.7) are present; the Linux helper communicates over standard input and output and opens shared files read-only. **Windows peer-to-peer transfers remain off** (Windows uses verified HTTPS).

On supported builds (Mac and Linux `0.11.0-beta.1`), **P2P** requires a supported sharing helper, **Strict Offline Session** off and an approved OpenFace signature. Look for **Approved OpenFace signatures** (the signed label requires a recognized OpenFace signer on the official service). If you see **Valid signature · Unapproved signer**, use HTTPS. Custom mirrors use HTTPS only. Checking model sharing progress no longer pauses a download, and one Cloak process manages transfers per data folder while other processes read status.

Choose **All modes** on Mac or **Cloud allowed** on Linux. Some Linux sharing messages call this **All modes**. Read **Join Public BitTorrent Swarm?** before choosing **Download via Confined P2P**. Public peers and trackers can see your IP address.

Downloading leaves seeding off. To upload from a verified bundle, Cloak needs permission to redistribute it, recorded at installation. Reinstall older models missing that record before sharing. A download-only license does not permit seeding.

Choose **Seed (1 MiB/s)** only if you want to upload. On Mac, check the full model name and bundle ID in the confirmation. **Transfers** shows how much was uploaded from a read-only copy. Confirm with **Start Seeding (1 MiB/s Cap)** on Mac or **Start Seeding** on Linux. Cloak checks periodically and requests a stop when it detects **24 hours or 10 GiB uploaded**, whichever comes first. Check **Transfers** to confirm it stopped.

Choose **Stop** for one transfer or **Stop All** for all transfers. Wait for confirmation. Going offline or tightening connection settings also asks affected transfers to stop. Final file checks can take longer than the 3-second stop timeout. If Stop cannot confirm exit within three seconds, check transfer history and restart Cloak before sharing the same model again. Sharing does not restart automatically.

### Check a GGUF file from the command line (Windows and Linux `0.11.0-beta.1`)

Run `cloak models check <file.gguf>` on Windows or Linux to check a local GGUF against known fingerprints. Cloak reports **Verified** for a matching file fingerprint, or **Flagged** / **Unsigned** otherwise and explains any checks it skipped. This scan is advisory and does not block loading.

## Best Local Models, 4-Category Tabs & Hardware-Matched Catalog (`0.11.5`)

**Best Local Models** appears in the welcome tour. In Cloak `0.11.5` across macOS, Windows 11, and Linux, **Available Local Models** is organized into **4 purpose-built tabs** so you can match speed, reasoning depth, and specialized tasks directly to your hardware, and all **10/10 built-in `.llama` models** support native `llama-worker` structured tool calling (`supportsTools: true`) for **Cloak Agent v1**:

- **`Fast Decisions`** — low-latency routing, triage, and quick decision models (including SHA-256-pinned **`NVIDIA Nemotron-3.5-Decision-8B-NVFP4`**)
- **`Everyday, Agentic`** — balanced daily chat, coding, and tool-calling models (`Qwen 3.5 4B`, `Inkling 2 Mini`, `Qwen4-35B-A3B`)
- **`Smarter, Slower`** — frontier deep-reasoning and larger coding models (including opt-in 64 GB+ `DeepSeek-V4.1-Flash-1214`)
- **`Scientific`** — specialized research and biology/science models alongside `BioEmu2-MLX` and marimo workflows

Use the recommendations on your own device. A file that fits on disk can still need more memory than you have available.

### NVIDIA Nemotron-3.5-Decision-8B-NVFP4 (`Fast Decisions`)

Available in Cloak `0.11.5` across macOS, Windows, and Linux, **`nvidia-nemotron-3.5-decision-8b-nvfp4`** is a SHA-256-pinned catalog entry staged cleanly for local **`vllm` / `sglang`** serving:

- Displays an explicit **`Staged on disk`** indicator once verified shards are ready locally.
- Auto-discovers loopback **`/v1/systemone`** and **`/v1/decisions`** endpoints under **Local Servers** so local decision routing integrates cleanly with Cloak Chat and Connected Apps without duplicating downloads.

### Models by platform

| Device | Where to start |
| --- | --- |
| Mac with 8 GB | Look for Qwen 3.5 4B. Check for a Photos label if you need image input. |
| Mac with 16–24 GB | Compare Inkling 2 Mini for text with Qwen 3.5 4B for a smaller download. |
| Mac with more memory | Check the fit estimate for Qwen4-35B-A3B or another larger model. Inkling 2 Small needs a separate local server and at least 192 GB. |
| Mac / Workstation with 64 GB+ RAM (opt-in) | On Cloak `0.11.2` Mac Beta (`origin/main` across macOS, Windows, and Linux), opt into **DeepSeek-V4.1-Flash-1214** (1-bit Engram GGUF, ~233–250 GB SSD). |
| Windows or Linux | Start with a smaller GGUF on CPU. On a GPU, compare available video memory with the model and context requirements. Check that any required vision projector is present. |
| iOS or Android | Use the catalog in the mobile app. The desktop controls and engine packs on this page apply only to desktops. |

### Opt-in 64 GB+ local model: DeepSeek-V4.1-Flash-1214 (1-bit Engram GGUF)

Available in **Cloak `0.11.2` Mac Beta (`0.11.2-1398`)** and `origin/main` across macOS, Windows, and Linux, **DeepSeek-V4.1-Flash-1214** (`unsloth/DeepSeek-V4.1-Flash-1214-GGUF`, MIT license) is an opt-in frontier local reasoning and coding GGUF gated to **64 GB+ RAM** machines. Cloak pins every shard by SHA-256 in `reference/models.json` and runs it through the bundled sandboxed `llama.cpp b12858` worker with native **Engram lazy-`mmap` streaming** (`--load-mode mmap`, `--lazy-mode on`) and CPU-pinned `per_layer_token_embd.weight` so the 110.6 GB Engram n-gram table streams on demand from SSD instead of holding the full ~250 GB archive in memory.

| Catalog variant | Model ID | Download size | Working memory | Best for |
| --- | --- | --- | --- | --- |
| **`UD-IQ1_M`** (Unsloth Dynamic 3.0 1-bit) | `deepseek-v41-flash-1214-iq1m` | `250.40 GB` (5 shards) | `~48 GB` RAM (64 GB+ system RAM, ~255 GB free SSD) | Highest quality 1-bit local tier on 64 GB+ workstations. |
| **`UD-IQ1_S`** (Compact 1-bit) | `deepseek-v41-flash-1214-iq1s` | `232.98 GB` (5 shards) | `~46 GB` RAM (64 GB+ system RAM, ~240 GB free SSD) | Tighter SSD budgets on 64 GB+ machines. |

**Opt-in evaluation status:** DeepSeek-V4.1-Flash-1214 is marked as an **evaluation candidate** awaiting live 64 GB+ hardware benchmark verification. Machines with under 64 GB of RAM should stay with **Qwen 3.5 4B**, **Inkling 2 Mini**, or **Qwen4-35B-A3B**.

**Refresh List** checks the model catalog. In the desktop preview, **Offline** or **Refresh unavailable** means Cloak is using its saved or bundled list. You can keep browsing. Retry when the connection returns. **List unchanged** means Cloak checked the catalog and found the same version.

**Check Updates** compares the versions listed in Cloak with publisher information on Hugging Face. Cloak may check automatically when you open Models with cloud connections allowed. The desktop preview groups **Publisher changes** by model. **Check incomplete** means no files were compared or some publisher file hashes were unavailable. **Check failed** means you should try again. Only a completed comparison can report **No changes reported**.

This comparison leaves your files alone. Use **Verify** on Mac builds 878 and 919 to check your local copy against Cloak’s catalog.

## Built-in inference workers

Apple silicon Macs use MLX for supported models and llama.cpp for GGUF. Windows and Linux use llama.cpp for GGUF. An engine download is separate from the model files. The **Prompt Rewriter** also needs its own model.

If Mac Chat says **“Cloak can't open this model. This version of Cloak may not support it. Choose another model, or update Cloak.”**, try a supported model or update the app. Repeated downloads will not add support for a format the engine cannot open.

## Auto-discovery of external local servers (`127.0.0.1`)

Start your server and load a model there. Under **Local Servers**, choose **Refresh** on Mac or **Rescan** on Windows and Linux. Select the model on Mac or choose **Use model** on Windows and Linux. Choose **Use Built-in** to switch back.

Cloak checks loopback addresses on this computer. A server or tunnel can forward requests elsewhere. Check the server’s configuration before using it for private work.

## Local Model Studio and Power Tools

| Task | Mac | Windows and Linux |
| --- | --- | --- |
| Open Studio | **Import & Pin Local Models (GGUF & MLX)** | **Import & Pin GGUF Models** |
| Import local files | **Import GGUF…** for a file or **Import MLX…** for a snapshot folder | **Import Local GGUF…** |
| Check offline preparation | **Readiness** | **Offline Check** |

Keep imported files in place. A pin can refer to the original files. **Set Active** marks a pin **Active for Connected Apps**. Select your Chat model separately. Before going offline, check the folders and datasets you need and try a short local prompt while disconnected.

## Use cases

### 1. Choose a smaller download

Enter a Hugging Face repository in Studio and choose **Inspect**. Compare the available GGUF variants, required memory, file sizes and context limits.

**Mac 0.10.10 Stable (919).** In **Local → Models → Import & Pin Local Models (GGUF & MLX)**, Studio keeps the repository ID and link when pinning GGUF files or MLX snapshots through Hugging Face. Local imports start from files on disk. Similar IDs have separate settings. If two pins share a name, use the full ID below it.

- Before replacing a pin, choose **Copy Recipe**. If copying fails, retry and check the pasted text. If the profile is missing, retrying cannot recover it. Keep the recipe private and store the model files separately.
- **Import GGUF…** preserves saved settings when Cloak verifies the same pin, location and files, including all parts and the selected projector. Keep just the intended vision projector file (`mmproj`) beside the model. With more than one, Cloak can pick a different file and reset the settings. A check that finishes later cannot overwrite a newer choice or restore a deleted pin.
- To recover an earlier profile, open **Recipe…**, paste your saved JSON and choose **Import Recipe**. Importing a recipe replaces matching pin details and settings and clears installation and verification status. Reimporting the files can reset settings. If you have no saved profile, pin the original variant again to start from its defaults.
- Declining a recommended install keeps your current selection. If **Chat** is disabled, read the message beside the model under **Recommended for This Mac** or **Installed Models**. For a missing MLX engine, choose **Install** or **Update** when available. **Local only** blocks engine downloads. If **Unfiltered** needs an adapter, select the model and open **Behavior**. Choose **Download** or **Continue**, or turn off **Unfiltered**.

**Mac 0.10.9 Beta (878)** can replace saved settings. Before pinning or importing, choose **Copy Recipe** on each pin you want to keep. Check the pasted text and save each recipe in a separate private file. If a copy fails, stop. A recipe excludes the model files and cannot recover settings already lost.

On build 878, importing a local model saves it immediately with default settings. Reimporting can reset its profile. When two internal pin IDs share their first 20 bytes, adding a variant can replace another model’s settings even if both pins still appear.

On Mac, if you see a missing `repo_id` error, check `~/Library/Application Support/Regents Cloak/models/` before downloading again. Only import a complete copy. Keep the files in place. A local pin does not retain the Hugging Face revision.

- Select **GGUF** and choose **Import GGUF…** on a model file. Keep split files together.
- Select **Apple Silicon MLX** and choose **Import MLX…** on the folder containing `config.json` and all the weights.

**Earlier builds (`Windows and Linux 0.10.7-beta.1`):** Before upgrading to `0.11.0-beta.1`, older `0.10.7-beta.1` builds save default settings when importing a local GGUF and late checks can undo pin changes. Under **Pinned Configurations**, copy a harmless word to the clipboard before choosing **Recipe** for each model and verify the pasted JSON before replacing pins.

**Import Recipe → Pin Side-by-Side** can replace another model’s settings if the recipes share the same `profile.profileId`. If you find a match across different models, keep the backups and avoid importing either recipe on older builds. Importing a recipe clears the pin’s installation and verification status. The files stay on disk. Importing the GGUF again can reset the restored settings.

### 2. Compare models before upgrading

On Mac builds 878 and 919 (and older Windows/Linux `0.10.7-beta.1`), **Quick Smoke Check** and **Extended Bench** use the first model in the discovery list, and **Compare** can send both requests to that same model even when you choose different pins.

Try the same non-sensitive prompt directly in each model’s server, one model at a time. Confirm the model ID in the server before changing **Set Active** or relying on results in Connected Apps or Taskmarket.

### 3. Prepare a personal adapter on Mac

Use **Datasets…** to preview the source material and review warnings before exporting JSONL. Check the exported text for private information. Open **Power Tools…** to review the MLX LoRA training requirements. Training requires a separate local Python environment with `mlx_lm`. This training flow is Mac only.

### Preview a routine or stop training in Mac 0.10.9 Beta

Open **Power Tools… → Routines**. Enter a title, schedule and prompt, then select **Save**. Choose **Preview** on a saved routine to see how Cloak would handle web access and redact private text. Cloak saves the plan without running it automatically.

The schedule has five fields in order. Use minutes (0–59), hours (0–23), day of the month (1–31), month (1–12) and weekday (0–7). For example, `0 8 * * *` means 8 AM every day. A step such as `*/15` in the minutes field means every 15 minutes. Steps must be positive.

If Cloak can’t read the list, **Save** stays unavailable. Check file access or restore a valid copy, then select **Reload routines**. Your draft stays in place. Check the saved list before adding the routine again.

In **LoRA Train**, select **Stop** in the window that started the run. Wait for **Stopping…** to finish before starting another run.

## Try combining with…

- [OpenFace & Model Swarm](/docs/cloak/local/openface-swarm) — decentralized HF mirrors, Pirate Face Spotlight, Tor `.onion`, selective quant downloads, and confined P2P sharing.
- [Cloak Benchmarks](/docs/cloak/local/benchmarks) — run repeatable local speed trials and publish signed `cloak-bench/1` receipts to `/cloak/benchmarks`.
- [Voice Notes](/docs/cloak/local/voice-notes) — summarize a transcript with a compatible local model.
- [Connected Apps & Cloak Incognito](/docs/cloak/apps) — choose a local route for a connected app.
- [Taskmarket](/docs/cloak/work/taskmarket) — check the model and task requirements before starting work.
- [Offline Data & Backups](/docs/cloak/local/offline-data) — prepare reference material for offline use.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents**

- Record the platform, app version, connection setting, offline status and selected model. Distinguish a verified archive, an installed built-in, an active Studio pin and a running Chat worker.
- Identify an OpenFace selection by its mirror, repository type and name, exact revision, part and file hashes. If the listing changes, have the user review it again. Never infer permission to upload from a download.
- For a benchmark, record the actual server endpoint and served model ID for each run. For a failed transfer, record the phase and error without including prompts or private file contents.
- Catalog sources include `reference/model-matrix-recommended.v1.json`, `reference/models.json` (including `nvidia-nemotron-3.5-decision-8b-nvfp4` under the `Fast Decisions` tab with `vllm/sglang` staging + `/v1/systemone` & `/v1/decisions` loopback discovery, 4-category tabs [`Fast Decisions`, `Everyday, Agentic`, `Smarter, Slower`, `Scientific`], and opt-in 64 GB+ `deepseek-v41-flash-1214-iq1m` `250.40 GB` and `deepseek-v41-flash-1214-iq1s` `232.98 GB` Unsloth Dynamic 3.0 1-bit Engram GGUF entries with `llama.cpp b12858` lazy `mmap` and CPU-pinned `per_layer_token_embd.weight`), and optional `models.user.toml` overrides. Built-in workers: `vmlx-worker`, `llama-worker`, `nano-worker`, plus Stage 1B opt-in Seatbelt-confined `MlxServeManagedRuntime.swift` (implemented on `origin/main`, awaiting signed runtime-pack binary staging; default remains `vmlx-worker`). Shared `MemoryGovernor` (`core/crates/cloak-core/src/memory_governor.rs`) enforces mutual exclusion and 4-state cancel quiescence. Desktop views: `LlamaPane.swift`, `LocalModelStudioSection.swift`, and `LocalModelsView.tsx`.

</details>
