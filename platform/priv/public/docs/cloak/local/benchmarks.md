> **Updated for Cloak {{cloak_docs_release}} Beta (Mac Stable: 0.10.10)**

**Cloak Benchmarks** lets you measure real local AI speed, peak memory, time-to-first-token, and optional task evals on your own computer—then publish a cryptographically signed **`cloak-bench/1`** receipt to the public leaderboard at **[regents.sh/cloak/benchmarks](/cloak/benchmarks)** with zero prompt data uploaded.

> **Status (`0.11.0` Beta):** The public leaderboard, API (`GET|POST /api/v1/cloak/benchmarks`), machine cards, and PNG share cards live on `regents.sh/cloak/benchmarks`; the desktop runner (**Local → Models → Benchmarks** on macOS and `cloak bench` in the shared Rust CLI) lands on the Cloak `0.11.0` Beta track (`feat/cloak-benchmarks-v1`).

## How `cloak-bench/1` Verification Works

Every submission carries a canonical JSON envelope (`schema: "cloak-bench/1"`) checked server-side before acceptance:

1. **Deterministic local runs:** Cloak runs warm-up + measured trials (default `5` trials) against your chosen local runtime (`vmlx-swift` MLX, Metal/CUDA/Vulkan `llama.cpp`, `mlx-serve`, `Splash`, `TensorFold`, `Ollama`, or `LM Studio`) and reports median (`p50`) and interquartile range (`IQR`) decode speed (`tok/s`), prompt prefill (`tok/s`), TTFT (`ms`), and peak RSS (`GB`).
2. **Hardware & environment honesty:** Captures chip/GPU model, unified/VRAM memory, OS build, thermal state, power mode (`AC` vs `Battery`), model weight SHA-256 fingerprint, quantization, and context length—never personal files, prompts, or chat history.
3. **Two transparent verification tiers:**
   - **`cloak_signed`:** Signed locally by your Cloak instance's Ed25519 key (`signer_key_id` + signature verified byte-for-byte over canonical sorted JSON in `Regents.Cloak.Benchmarks.verify_envelope/1`).
   - **`community`:** Unsigned or external manual benchmark JSON submissions clearly tagged separately from Cloak-signed hardware receipts.
4. **Zero-account publishing & shareable cards:** Publishing requires no Regents account, respects Cloak's **Security Profile** (`Local only` and **Strict Offline Session** keep benchmarks strictly on-device until you explicitly publish in `All modes`), and generates a `1200×630` PNG share card at `/cloak/benchmarks/card/:id.png` plus per-machine rollups at `/cloak/benchmarks/machines/:id`.

## Run and Publish from Cloak or the CLI

### In Cloak Desktop (`0.11.0` Beta)
1. Open **Local → Models → Benchmarks** (`⌘⌥2`).
2. Pick an installed model or loopback server, choose a workload preset (`Generation speed`, `Long context`, or `Task eval`), and run locally (works completely offline).
3. Inspect the exact JSON receipt preview (verify zero private fields are present).
4. In **All modes** with **Strict Offline Session** off, click **Publish to regents.sh/cloak/benchmarks** (or **Export JSON** to keep offline).

### From the `cloak` CLI
```bash
# Run a local benchmark and print the signed cloak-bench/1 receipt
cloak bench run --model <model-id> --trials 5 --out bench.json

# Verify a receipt offline before sharing
cloak bench verify bench.json

# Publish explicitly when ready (requires All modes)
cloak bench publish bench.json --endpoint https://regents.sh/api/v1/cloak/benchmarks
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
- **Privacy boundary:** Strictly excludes prompts, outputs, local paths, and user identifiers. Publishing is always explicit opt-in and blocked under `Local only` or `Strict Offline Session`.
- **Honest status:** Web leaderboard & API are live on the beta track; desktop SwiftUI tab and `cloak bench` CLI land in `0.11.0` Beta (`feat/cloak-benchmarks-v1`). Benchmarks measure local hardware throughput under the reported thermal/power posture and are not independent third-party audits.

</details>
