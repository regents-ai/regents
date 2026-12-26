> **Cloak 0.11.x guide** · [Mac {{cloak_docs_release}}](/docs/cloak#mac-beta)

**Mac beta.** In **Local → Benchmarks**, open **HorizonKV** to compare memory use and speed. Use runs with the same model and settings. Selecting a report lets you review it before comparing results.

**Cloak Benchmarks** lets you measure real local AI speed, peak memory, time-to-first-token, and optional task evals on your own computer—then publish a cryptographically signed **`cloak-bench/1`** receipt to the public leaderboard at **[regents.sh/cloak/benchmarks](/cloak/benchmarks)** with zero prompt data uploaded.

> **Status (`0.11.0` Beta):** The public leaderboard, API (`GET|POST /api/v1/cloak/benchmarks`), machine cards, and PNG share cards live on `regents.sh/cloak/benchmarks`; the desktop runner (**Local → Models → Benchmarks** on macOS and `cloak bench` in the shared Rust CLI) is live on Cloak `0.11.0` Beta (`origin/beta`).

## Top Stories (Human + Agent): Real Numbers for Your Mac

Public local-AI charts often report total non-streaming latency as TTFT or quote batched throughput from a 256 GB workstation. Cloak measures what actually determines whether a local model feels fast and finishes real work on your hardware:

1. **Streaming phase timings (`smoke-v2`) instead of one blended number:** When you run **Quick Smoke Check** in **Local → Models**, Cloak streams over loopback and records five separate monotonic phases—**Model load**, **Prefill**, **First generated token** (including hidden reasoning), **First visible token**, and **Decode (excl. prefill)**—while keeping older `smoke-v1` checks separate rather than relabeling history.
2. **Exact format identity and honest working-memory budgets:** Cloak separates container format from tensor encoding (`GGUF` quants, `MLX` affine bit-width/group size, `oQh` trellis preview attachments, and `EXL3 V2 + MLX Q6` overlay tensor counts/SHA-256), invalidates stale comparisons whenever a pin or runtime changes, and calculates usable working memory as `min(Metal recommendedMaxWorkingSetSize, physical RAM - max(4 GiB, 15% of RAM))`—marking oversized models **Needs X GB** before you waste bandwidth.
3. **Side-by-side comparison, scrubbed datasets, and Mac MLX LoRA limits:** Select two pinned or connected targets for **Compare responses**, scrub and export JSONL traces locally under **Datasets…**, or inspect Apple Silicon MLX QLoRA memory fit under **Power Tools…** (driving your local `mlx_lm` Python environment with a live **Stop** control). *Honest limit today:* post-quantization evaluation remains manual—never assume a fine-tuned adapter behaves identically after quantization or across a different runtime.

## How `cloak-bench/1` Verification Works

Every submission carries a canonical JSON envelope (`schema: "cloak-bench/1"`) verified strictly on the server before acceptance (invalid receipts are rejected):

1. **Deterministic local suites with pinned digests:** Cloak runs pinned offline suites (`speed-mem-v1` and 12-case `tool-call-v1`, plus `coding-smoke-v1` and `whisper-local-v1` digest pins) against your chosen local runtime (`vmlx-swift` MLX, Metal/CUDA/Vulkan `llama.cpp`, `mlx-serve`, `Splash`, `TensorFold`, `Ollama`, or `LM Studio`), measuring decode speed (`tok/s`), prompt prefill (`tok/s`), TTFT (`ms`), peak memory (`GB`), and task accuracy. Built-in suite IDs require their exact pinned `suite.digest_sha256` server-side.
2. **Hardware & environment honesty:** Captures chip/GPU model, unified/VRAM memory, OS & arch, thermal state, optional model weight SHA-256 fingerprint, quantization, and context length—strictly rejecting local paths, secrets, IPs, device serials, unknown fields, and control characters.
3. **Four transparent evidence tiers:**
   - **`community_corroborated`:** Groups that reach `>= 3` distinct `signer_key_id` values matching hardware, model, runtime, suite, and pinned suite digest, with Tukey IQR outlier quarantine (`[Q1 - 1.5*IQR, Q3 + 1.5*IQR]`).
   - **`cloak_signed`:** Signed locally by a Cloak instance's Ed25519 key (`cloak-bench/1:<payload_sha256>` verified in `Regents.Cloak.Benchmarks.verify_envelope/1`) with a non-empty `runtime.cloak_version`.
   - **`curated_reference`:** Embedded reference baseline snapshots published by Regents for canonical hardware profiles.
   - **`self_reported`:** Unsigned external `cloak-bench/1` submissions excluded from default leaderboard medians unless explicitly toggled.
4. **Zero-account publishing, narrow-only `--profile`, & shareable cards:** Publishing requires no Regents account, enforces **no HTTP redirects**, and respects Cloak's **Security Profile** (`Local only` and **Strict Offline Session** keep benchmarks strictly on-device until you explicitly submit in `All modes`). Passing `--profile` on `cloak bench submit` can only **narrow** the active posture (never widen `Local only`, `Anon only`, or `Strict Offline Session`). Accepted runs generate a `1200×630` PNG share card at `/cloak/benchmarks/card/:id.png`, a `1200×1360` poster at `/cloak/benchmarks/card/:id.png?format=poster`, and per-machine showcases at `/cloak/benchmarks/machines/:id`.

## Run and Submit from Cloak or the CLI

### In Cloak Desktop (`0.11.0` Beta)
1. Open **Local → Models → Benchmarks** (`⌘⌥2`).
2. Pick an installed model or loopback server, choose a pinned suite (`speed-mem-v1` or `tool-call-v1`), and run locally (works completely offline).
3. Inspect the exact redacted `cloak-bench/1` JSON receipt preview (verify zero private fields are present).
4. In **All modes** with **Strict Offline Session** off, explicitly submit to `regents.sh/cloak/benchmarks` (or export JSON to keep offline).

### From the `cloak` CLI
```bash
# Run pinned offline suites locally (0 bytes leave your machine) and save a signed receipt
cloak bench run --suite speed-mem-v1 --model <model-id> --out bench.json
cloak bench run --suite tool-call-v1 --model <model-id> --out tool-bench.json

# List, inspect, and cryptographically verify local receipts offline
cloak bench list
cloak bench inspect bench.json
cloak bench verify bench.json

# Preview exact redacted JSON (dry run), then opt-in submit with --yes (requires All modes)
cloak bench submit bench.json
cloak bench submit bench.json --yes --api-url https://regents.sh/api/v1/cloak/benchmarks
```

## Try combining with…

- [Models & Studio](/docs/cloak/local/models) — pin exact GGUF/MLX variants and compare loopback servers (`mlx-serve`, `Splash`, `TensorFold`, `Ollama`, `LM Studio`).
- [OpenFace & Model Swarm](/docs/cloak/local/openface-swarm) — fetch SHA-256-verified open weights before benchmarking.
- [Architecture, CLI & Formal Proofs](/docs/cloak/reference) — review Cloak's local process isolation and CLI verification commands.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Public endpoints:** HTML leaderboard `/cloak/benchmarks`, detail `/cloak/benchmarks/:id`, machine rollup `/cloak/benchmarks/machines/:id`, Markdown index `/cloak/benchmarks.md`, PNG share card `/cloak/benchmarks/card/:id.png`, JSON API `GET|POST /api/v1/cloak/benchmarks`.
- **Receipt schema (`cloak-bench/1`):** Canonical Ed25519 signature over sorted JSON payload verified server-side (`Regents.Cloak.Benchmarks.verify_envelope/1`); cross-language parity verified between Rust `cloak-core` signer and Elixir verifier.
- **Privacy boundary:** Strictly excludes prompts, outputs, local paths, and user identifiers. Publishing is always explicit opt-in (`--yes`), enforces no-redirect HTTPS, and is blocked under `Local only`, `Anon only`, or `Strict Offline Session` (CLI `--profile` is strictly narrow-only and refuses widening active posture).
- **Honest status:** Web leaderboard, API, macOS SwiftUI tab, and `cloak bench` CLI (`run`, `list`, `inspect`, `verify`, `submit --yes`) are live on `0.11.0` Beta (`origin/beta`). Benchmarks measure local hardware throughput under the reported thermal posture and are not independent third-party audits.

</details>
