> **Updated for the latest release {{cloak_docs_release}}**

**Local Models** (**Local → Models**, `⌘⌥2` / `Ctrl+Alt+2`) is Cloak's on-device inference hub. You get hardware-matched open models that run completely offline at `$0`, automatic discovery of external local servers you already run (`Ollama`, `LM Studio`, `mlx-serve`, `Splash`, `TensorFold`), **Local Prompt Rewriter** setup (`Qwen 3.5 9B`), and **Local Model Studio**—Cloak's workspace for importing, benchmarking, comparing, and fine-tuning your own GGUF or Apple Silicon MLX models.

> **How Local Models powers the rest of Cloak:** A downloaded local model isn't just for offline **Chat**. Once installed, it powers **`Local ($0)`** inside **Connected Apps (Cloak Incognito)** for Claude Code, Codex, and Hermes background compaction (`Keep background tasks on Local AI`), summarizes **Voice Notes** offline, runs **Taskmarket** bounties at `$0` marginal API cost (100% margin), and—via `Qwen 3.5 9B`—anonymizes writing style locally before Tor-routed **Cloud AI** calls leave your machine.

## Best Local Models Onboarding & Hardware-Matched Catalog

New installations open directly with **Best Local Models** onboarding—measuring your computer's exact unified RAM or GPU VRAM and free disk space so you can install the right local weights in one click instead of guessing quantizations. Cloak's model matrix (`provider-catalog` / `model-matrix-recommended`) matches models by role (**Everyday**, **Fast / Small**, **Coding & Tools**, and **Specialist**):

### Flagship 0.10.6 Models by Platform

| Tier | Recommended Models | Format / Engine | Best For |
| --- | --- | --- | --- |
| **macOS 8 GB** | **Qwen 3.5 4B (Fast + Vision)** (`2.94 GB`) | Apple MLX (`vmlx-swift`) | Everyday chat + Photos/screenshot Q&A alongside macOS |
| **macOS 16–24 GB** | **Inkling 2 Mini** (`JANGH2`, `10.21 GB` DL, `~5.6 GB` working RAM) + **Qwen 3.5 4B** (`2.94 GB`) | Apple MLX (`vmlx-swift`) · `nanoattention` | Fast daily work (~74 tok/s on M4 Max), vision, and tool calling |
| **macOS 32–48 GB** | **Inkling 2 Mini** + **Qwen4-35B-A3B** (UD Q3 MoE, `NEW` badge) + **Qwen 3.8 27B** (`36 GB+ Max`) / **Inkling 2 Mini NVFP4** | Apple MLX & Metal `llama.cpp` | Everyday MoE efficiency + heavy coding & Cyber security IQ4/Q6 specialists |
| **macOS 64–192+ GB Studio** | **Qwen 3.8 Flash Next** (`JANG 2L` / `4M`, 181B MoE) + **Inkling 2 Small** (`594B`, 192 GB+) | Apple MLX (`vmlx-swift`) | Flagship local coding (94.4% top-1 tier) + Darkbloom headroom |
| **Windows / Linux CPU (8–15 GB)** | **Qwen3 4B GGUF** + **SmolLM2 360M** | `llama.cpp` CPU | Lightweight offline chat and local files |
| **Windows / Linux 8 GB GPU** | **Qwen 3.5 9B Unsloth Dynamic GGUF** | `llama.cpp` (CUDA / ROCm / Vulkan) | Stays resident in 8 GB VRAM with context headroom |
| **Windows / Linux 12–16 GB GPU** | **Inkling 2 Mini Ora 2.6bpw** (Vision GGUF + `mmproj`) + **UD-Q3_K_XL** | `llama.cpp` + `libmtmd` | Vision Q&A and stronger multi-step tool reasoning |
| **Windows / Linux 24–32+ GB GPU** | **Inkling 2 Mini Native NVFP4**, **Qwen4-35B-A3B**, **Cyber IQ4 / Q6_K** | `llama.cpp` (CUDA / ROCm / Vulkan) | Near-full-precision local coding & security analysis on RTX 3090/4090/5090 |
| **iOS (8–16 GB)** / **Android (6–12+ GB)** | iOS: **Inkling 2 Mini Metal** (`13 GB` free) · Android: **Gemma 4 E2B LiteRT-LM** / **Qwen 2.5 1.5B Q8** | iOS MLX / Android LiteRT-LM | True airplane-mode mobile chat without pairing |

> **Catalog Refresh & Update Spinners:** Click **Refresh List** or **Check Updates** in **Local → Models** to fetch updated recommended-matrix digests with inline spinner feedback and **NEW** badges (such as **Qwen4-35B-A3B**) when new builds ship—while never altering your already-installed working model without your confirmation. Under **`Local only`** or **`Strict Offline Session`**, online Hugging Face lookups are paused cleanly.

## Built-In Sandboxed Inference Workers

Cloak separates every local runtime into isolated helper processes—**none** of Cloak's built-in workers expose an unguarded public HTTP server:

- **Apple MLX (`cloak-worker-vmlx` via `vmlx-swift`):** Downloaded automatically on demand as Pack 1 (`vmlx`, SHA-256 pinned, with inline progress banner & full clickable GitHub source URL) whenever you download a `.vmlx` model, pairs installed models with a 1-click **Chat** button, uses RAM-only paged KV prefix caching (encrypted when persisted, or shredded on quit/Emergency Lock), and supports selectable **Quick / Standard / Thorough** (`low` / `medium` / `high`) reasoning effort.
- **A model Cloak cannot open:** When a model's files are all in place and this version of Cloak still cannot open them, Chat says **"Cloak can't open this model. This version of Cloak may not support it. Choose another model, or update Cloak."** Asking again will not help, so the message has no retry or fix button.
- **Zig + Metal Attention (`cloak-worker-nano` / `nanoattention v0.3.4`):** Accelerated speculative/flash attention (`DFlash 2`) + vision support on Apple silicon.
- **Metal / GPU `llama.cpp` (`cloak-rewriter-llama`):** Runs GGUF models, `libmtmd` vision projectors (`mmproj`), optional LoRAs, and the sandboxed **`Qwen 3.5 9B`** Local Prompt Rewriter with GBNF grammar enforcement and automatic idle RAM unload (`MemoryGovernor`, configurable 15 min / custom under **Settings → Advanced → Free memory**).

## Auto-Discovery of External Local Servers (`127.0.0.1`)

Already running **Ollama**, **LM Studio**, **mlx-serve**, **Splash**, or **TensorFold** on your machine—or over an SSH/Tailscale tunnel configured in **Settings → Remote Hosts**? Cloak probes only loopback `127.0.0.1` ports (`:11434`, `:1234`, `:11234`, `:8000`, `:8080`, plus Darkbloom Local) with zero extra weight downloads and lets you select any discovered model straight into **Chat** or **Connected Apps (`Local ($0)`)**.

> **Honest Local Server Notice:** Cloak checks `127.0.0.1` at transport time, but it cannot audit whether a third-party external server (`Ollama`, `LM Studio`, remote SSH host) forwards requests elsewhere—treat third-party servers according to their own configuration.

## Local Model Studio & Power Tools

Open **Import & Pin Local Models (GGUF & MLX)** inside **Local → Models** for full lifecycle control over custom weights:

1. **Strict Offline Session Toggle:** Blocks Hugging Face API lookups and remote downloads while keeping installed models, cached metadata, and local file import 100% functional.
2. **Offline Local Import (`Import GGUF…` / `Import MLX…`) & Zero-Copy Adopt:** Select any local `.gguf` file or Apple Silicon MLX snapshot directory to verify and pin it without duplicating gigabytes of weights (`Power Tools → Adopt Local Weights`).
3. **Bounded Hugging Face Repo Inspect & Pareto Ranking:** With **All modes** or **`Local only` (outside Strict Offline)**—excluding `Anon only`—paste any Hugging Face repo (e.g., `Qwen/Qwen3-8B-GGUF` or `mlx-community/Qwen3-8B-4bit`). Cloak inspects GGUF/MLX headers using **bounded HTTP `Range` requests** rather than downloading whole files, computes memory fit against your host RAM/VRAM, and ranks GGUF variants with **Quant Pareto** badges (identifying the sweet spot between quality and fit).
4. **Side-by-Side Pinning & Loopback Smoke/Extended Evals:** Install and pin multiple revisions side by side without breaking your active model; set which pin is **Active for Connected Apps** (synced automatically to **Cloak Incognito**, **Taskmarket**, and paired **Regents Mobile**), run **Quick Smoke Check** / **Extended Bench** (measuring real median decode `tok/s`), or **Compare Baseline vs. Candidate** side-by-side at `$0`.
5. **Offline Readiness Check:** Click **Readiness** to confirm model files, local engine, Library folders, and offline datasets are all verified ready before boarding a flight.
6. **Power Tools (`QLoRA Plan`, `MLX LoRA Train`, `Datasets…`, `Draft Speed A/B`, `Scheduled Local Routines`):**
   - Estimate exact **Apple Silicon MLX QLoRA** memory headroom (`weights + LoRA r + AdamW optimizer + activations/KV`) and copy or run the training command.
   - Build **Privacy-Shield-scrubbed** `ChatML`, `ShareGPT`, `DPO`, or `GRPO` training JSONL datasets from local chats, files, agent sessions, and Taskmarket playbooks (**Datasets…**).
   - Export/import zero-weight, zero-secret **Portable Model Recipes** (`.json` or `models.user.toml` overrides) between your Mac and Windows/Linux desktops.

> **Windows & Linux Note:** Windows and Linux run GGUF inference through `llama.cpp` (`CUDA`, `ROCm`, `Vulkan`, CPU) rather than Apple MLX (`vmlx-swift` and Apple Silicon QLoRA training are **macOS only**). Local Model Studio's GGUF inspection, Pareto ranking, loopback evals, portable recipes, `models.user.toml`, and dataset export run cross-platform inside `cloak-core`.

## Use Cases

### Use Case 1: Picking the Sweet-Spot Quantization for Your Exact Laptop
Instead of trial-and-error 20 GB downloads, enter a GGUF repo in **Local Model Studio → Inspect**. Cloak fetches a handful of Range bytes, evaluates your exact host RAM/VRAM, highlights the recommended **Pareto** quant (e.g. `Q4_K_M` or `UD-Q3_K_XL`), and tells you honestly whether context fits before downloading.

### Use Case 2: Safe Model Upgrades With Zero Regression
Pin `Inkling 2 Mini` as your active Connected Apps baseline, install `Qwen4-35B-A3B` side-by-side, run **Compare Baseline vs. Candidate** on your own coding prompts at `$0`, and only click **Set Active** for Connected Apps once both latency (`tok/s`) and JSON tool-call checks pass.

### Use Case 3: Training a Personal LoRA Without Leaking Secrets
Use **Datasets…** in Local Model Studio to export your local chats and Taskmarket playbooks into a **Private-Data-Mask-scrubbed** JSONL file (stripping keys, paths, and PII), then preview the **Apple Silicon MLX QLoRA** fit plan right inside Cloak before running `mlx_lm.lora`.

## Try combining with…

- [Voice Notes](/docs/cloak/local/voice-notes) — summarize local audio transcripts offline using any model installed here.
- [Connected Apps & Cloak Incognito](/docs/cloak/apps) — route Claude Code, OpenCode, or Hermes background compaction to your active pinned model at `$0`.
- [Taskmarket: Request & Complete Work](/docs/cloak/work/taskmarket) — complete local bounties at `$0` API cost using your verified Local model.
- [Offline Data & Backups](/docs/cloak/local/offline-data) — pair your local model with downloaded Kiwix, DevDocs, and CourtListener knowledge packs.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Core files & manifests:** `reference/model-matrix-recommended.v1.json`, `LlamaPane.swift`, `LocalModelStudioSection.swift`, `LocalDataRecipeSheet.swift`, `LocalPowerToolsSheet.swift`, `AppSettings.modelsUserToml` (`models.user.toml` override path).
- **Loopback discovery ports (`LocalServerDiscovery`):** `127.0.0.1` only — Ollama (`11434`), LM Studio (`1234`), `mlx-serve` (`11234`), Splash (`8000`), TensorFold (`8080`), plus Darkbloom Local (`macOS 27+`).
- **Studio FFI operations (`CloakFFI` / `cloak-ffi`):** `inspectLocalGGUF`, `inspectLocalMLX`, `inspectHFRepo` (bounded HTTP `Range`), `inspectHFMLXRepo`, `searchHFGGUF`, `searchHFMLX`, `rankGGUFPareto`, `pinArtifact`, `setActivePinnedArtifact`, `smokeCheckLoopback`, `runExtendedEval`, `compareProfiles`, `checkOfflineReadiness`, `exportModelRecipeJSON`, `importModelRecipeJSON`, `estimateAppleSiliconLoraPlan`.
- **Memory governance:** `MemoryGovernor` (`FormalVerificationCatalog` / `scripts/bench_memory.py`), automatic idle eviction (15 min default rewriter / configurable in **Settings → Advanced**), mutually exclusive resident large-model safety across local chat + rewriter + auxiliary workers.
- **4-state status:** Quant downloads, auto-vMLX runtime pack install + 1-click Chat, local GGUF/MLX inspection, `vmlx` (`macOS`), `llama.cpp` (`macOS/Win/Linux`), Qwen4-35B-A3B, and loopback discovery are active in `0.10.6`; Hugging Face inspection/downloads pause automatically when `offlineSessionEnforced == true` or `securityProfile == .anonCloud`.

</details>
