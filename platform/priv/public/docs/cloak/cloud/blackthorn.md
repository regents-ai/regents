> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

**[Arcium Blackthorn ↗](https://docs.arcium.com/blackthorn)** (`bt-api.arcium.com`) provides **confidential GPU-only LLM inference** that removes the CPU TEE (Intel TDX / AMD SEV-SNP) and host operator from the trust chain. Instead, Blackthorn splits trust across two independent layers:

1. **NVIDIA Confidential Computing GPUs** (Hopper H100 / Blackwell B300), and
2. **Arcium's 3-party MPC network** (a pinned Ed25519 roster holding SPDM channel key shares, published in [`arcium-hq/blackthorn-transparency` ↗](https://github.com/arcium-hq/blackthorn-transparency)).

> **Architecture & Security Boundaries (`0.11.6`):**
> - **Local loopback sealing bridge:** Inference requests dispatch strictly to your local `blackthorn serve` process (`http://127.0.0.1:<port>/v1`, default port `8000`). That bridge performs **AES-256-GCM sealing** and **11-step hardware / OCSP / CoRIM / Rekor attestation** locally before relaying ciphertext to `https://bt-api.arcium.com`.
> - **Tor routing boundary:** Loopback traffic to `127.0.0.1` is never sent through Tor SOCKS. Remote policy fetches (`/v1/attestation/policy`) and Sigstore transparency verification route through Cloak's Tor- and offline-aware client (`via_tor_attestation`).
> - **Strict profile isolation & zero silent failover:** Hard-blocked under **Local only**, **Anon only**, and **Offline Session**. Cloak never silently fails over to or from other providers.
> - **Durable accounting:** `spend_ledger` is stored independently from clearable UI/audit receipt history (capped at `250` receipts), and all state reads are strictly side-effect free.

## Supported Models

Both built-in Blackthorn models carry pinned SHA-256 weight digests, support `262,144` context tokens (`4,096` max output tokens), tool calling, streaming, and prefix caching (text-only):

| Model ID | Display Name | Context / Output |
| --- | --- | --- |
| `qwen4-35b-a3b-bllm` *(default)* | Qwen4-35B-A3B Abliterated (FP8-Dense + MTP) | `262,144` / `4,096` |
| `qwen3.8-27b-bllm` | Qwen 3.8 27B Abliterated (FP8) | `262,144` / `4,096` |

## Setup in Cloak

1. Set **Security Profile** to **All modes** (`privateCloud`) and confirm **Offline Session** is off.
2. Create an API key in the [Arcium Blackthorn Portal ↗](https://www.arcium.com/blackthorn/portal) and save it in **Cloud AI → Blackthorn** (sealed in your OS keychain/keystore).
3. Install and run `blackthorn serve` locally on port `8000` (or pick a custom port `>= 1024`).
4. Run **Verify** to check the gateway attestation policy (`https://bt-api.arcium.com/v1/attestation/policy`) against the pinned 3-party Ed25519 MPC roster and transparency repository before sending prompts.

## Five Read-Only `cloak_blackthorn_*` MCP Tools

Local coding agents connected to Cloak Incognito (`127.0.0.1:8742/v1/context/mcp`) can inspect Blackthorn posture and receipts through five read-only tools in the `blackthorn` domain:

- `cloak_blackthorn_status` — readiness checks, active blockers, CLI/bridge detection, and spend summary.
- `cloak_blackthorn_list_models` — known models, context/output limits, and pinned weight SHA-256 hashes.
- `cloak_blackthorn_quote` — inspects attestation policy and quote summary.
- `cloak_blackthorn_verify` — verifies the gateway policy against transparency statements and the pinned 3-party MPC roster.
- `cloak_blackthorn_audit_receipts` — returns redacted local audit receipts (up to `250`).

## Try combining with…

- [Cloud AI Overview, Credits & Bridges](/docs/cloak/cloud) — compare Blackthorn's GPU-CC + MPC model with NEAR AI (TDX + NVIDIA GPU), Phala, and MegaETH Gray.ai.
- [NEAR AI](/docs/cloak/cloud/near-ai) — hardware-attested Intel TDX + NVIDIA GPU enclaves with `cloak-near`.
- [Trust, Receipts & Audit Roadmap](/docs/cloak/trust-and-receipts) — review how Cloak separates attestation scopes and bounded observation receipts.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Catalog ID & route:** `provider_id: "blackthorn"`, `BlackthornHooks` in `core/crates/cloak-door/src/providers/blackthorn.rs`, bridging `http://127.0.0.1:<port>/v1` (default `8000`, enforced `>= 1024`) to `https://bt-api.arcium.com`.
- **Policy & transparency anchors:** `https://bt-api.arcium.com/v1/attestation/policy`, `https://github.com/arcium-hq/blackthorn-transparency`, and 3 pinned Ed25519 MPC party keys (`BLACKTHORN_PINNED_MPC_PARTIES`). Max request size `2 MiB`; max context `262,144` tokens.
- **MCP domain (`blackthorn`, 5 read-only tools):** `cloak_blackthorn_status`, `cloak_blackthorn_list_models`, `cloak_blackthorn_quote`, `cloak_blackthorn_verify`, `cloak_blackthorn_audit_receipts`.
- **Profile & Tor rules:** Blocked under `LocalOnly`, `AnonCloud`, and `OfflineSession`; loopback traffic bypasses Tor SOCKS while remote policy and transparency checks use Cloak's Tor/offline-aware client (`via_tor_attestation`). Zero silent failover.
- **Platform status (`0.11.6`):** Shared Rust core (`cloak-core::blackthorn`), `cloak-door`, `cloak-ffi`, macOS SwiftUI (`BlackthornPane`), and Windows/Linux Tauri + React (`BlackthornCloudPanel`). Not yet independently audited.

</details>
