> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

Cloak separates **documented**, **source-observed**, **implemented**, **released**, **active**, and **enforced** claims across every security surface. Inspect the machine-readable manifest anytime at [`/cloak/capabilities.json`](/cloak/capabilities.json) or locally via `cloak capabilities --json`.

## 1. Four-Layer Formal Verification Scope (`formal/STATUS.md`)

| Evidence Layer | Status | What It Establishes | What It Does NOT Establish |
| :--- | :--- | :--- | :--- |
| **Bounded TLA+ & Z3 Containment** | Active & CI-checked (50 models / 233 configs in `0.11.6` across macOS, Windows & Linux + 6 Z3 checks) | Stated invariants & temporal liveness hold within finite model bounds; planted-bug configs fail as expected. | Does not prove unbounded states, cryptographic soundness, or bug-free Swift/Rust/TypeScript/Go code. |
| **Implementation Trace Conformance** | Active / targeted (`196` checks) | Recorded valid and adversarial traces conform to or violate modeled TLA+ actions. | Not a full refinement proof between source code and TLA+. |
| **Scoped Lean 4 Models (`CloakPPv2`)** | Active & CI-checked (`21` theorems, `3` models, `0` `sorryAx`) | Unbounded abstract integer value conservation, label inheritance, spent-nullifier replay prevention, and `GF(2)` carry-witness gadget properties in hand-written transition models. | Does not verify `.circom` circuits, deployed Solidity contracts, Poseidon collision resistance, or Groth16/WHIR soundness. |
| **Shipped Binaries** | Not formally proven | Mac `0.11.7-1636` has Apple Developer ID signatures, notarization and Sparkle Ed25519 updates. Both [checksum files](/docs/cloak/install) have verified `ML-DSA-65` signatures. | No CompCert/seL4-level compiler or binary-to-source proof. |

## 2. Bounded Observation Receipts (`CloudReceiptBundle`)

A signed observation receipt proves **who signed the record** and **whether it changed** — it does **not** prove upstream non-retention (`trace_capture=off` is a client setting) or guarantee zero secret disclosure. Every Cloak observation receipt separates six fields:

- **Requested model:** Exact model identifier sent by the client.
- **Provider-reported model:** Exact identifier returned upstream (explicitly omitted if the provider did not report it).
- **Verified execution evidence & scope:** Independently verified evidence with its exact scope (e.g., NEAR end-to-end TDX/GPU enclave verification vs. Phala gateway hardware attestation where downstream hosts are vouched for by the gateway).
- **Usage provenance:** Explicitly marked `measured`, `providerReported`, or `estimated`.
- **Scrubbing result & limitations:** Detector version, redactions/blocks, and explicit reminder that no detected secret does not establish absence of disclosure.
- **Recording coverage:** Observed interfaces (e.g. `cloak-door:127.0.0.1:8742`) and whether execution was confined; unconfined processes under the user's OS account remain outside Cloak's observation scope.

### Top Story (Human + Agent): Verify Where Cloud Replies Ran — and Keep Your Own Traces

1. **Tamper-evident cross-platform receipts (`CloudReceiptBundle`):** Every cloud turn records a redacted in-memory receipt in **Trust & Proofs** (cleared when Cloak quits)—recording destination, transport, masked count, and verified enclave/signature evidence with zero raw prompt text or masked originals. Clicking **Export…** writes a canonical JSON bundle with an **unkeyed SHA-256 `bundleSHA256` integrity digest** (not a cryptographic signature) that verifies byte-for-byte across macOS, Windows, Linux, and `cloak trust verify <file>`, including **NEAR AI** enclave evidence and **Phala ACI** gateway + signed-receipt metadata (`Phala ACI · <commit>` pill). Editing a single character in `appId`, `repoCommit`, `receiptId`, or `upstreamHosts` fails verification with `Altered`.
2. **Local-only Trace Commons exports for NEAR AI:** Under **Cloud AI → NEAR AI → Traces** (or **Traces & Usage…** on Windows/Linux), opt-in **Share traces** writes answered NEAR AI turns strictly into your local `Traces` folder (excluded from Time Machine and Spotlight on macOS) in **Letta Trajectory v1 JSON** format—never uploaded automatically by Cloak. Export one chat or run/cancel bulk exports with exact eligible counts, or turn **Share traces** off and delete local exports in one confirmation. To redact and submit traces to [Trace Commons ↗](https://github.com/TraceCommons/trace-commons), point the separate NEAR AI Gateway app at your local `Traces` folder and review every file there first.

## 3. Property-Matched Failover & TUF-Grade Attestation Pin Updates *(Implemented Contracts)*

> **Honesty note (`implemented` != `enforced`):** Check [`/cloak/capabilities.json`](/cloak/capabilities.json) for each capability's live `statusTier`. The Rust property-matched failover (`route_eligibility.rs`) and TUF pin metadata validator (`pin_updates.rs`) contracts are implemented and unit-tested in `cloak-core`; live `SmartPrivateRouter` wiring and TUF cryptographic root key provisioning are queued ahead of `0.11.0` GA.

- **No coarse "Attested" failover:** The `route_eligibility.rs` contract filters eligible routes by explicit properties (`plaintextAccess`, `attestationScope`, `retentionBasis`, `accountLinkage`, `torSupport`, `capabilities`, and evidence freshness) before optimizing cost or latency. An E2EE enclave requirement (`NEAR`) never silently downgrades to a gateway-vouched route (`Phala`) or a free plaintext host (`Malibu`), and successful local redaction never widens route eligibility.
- **Retry safety:** Pre-accept transport errors are separated from post-accept / streamed / tool-effectful requests so paid or side-effectful calls are never blindly replayed.
- **Pin updates & privacy watcher:** `pin_updates.rs` validates monotonic rollback protection, expiry/freshness, trusted-root epoch rotation, minimum verifier version, and an append-only log of newly accepted measurements (awaiting TUF root key threshold wiring). `privacy_watcher.rs` alerts on detected upstream terms/config diffs and never silently strengthens a provider's trust tier on unchanged pages.

## 4. Release-Specific Behavior & 5-Stage External Audit Roadmap

- **Strict Offline Session vs. App Updates:** Release-specific — `0.10.x` Stable kept Strict Offline Session separate from Sparkle update checks in **All modes**, whereas `0.11.0` Beta (`Updates.swift`) pauses clearnet update checks while Strict Offline Session is enforced.
- **External Audit Sequence:**
  1. **Gate A (Stage 1):** Policy engine, grants, `ApprovalBindingV3`, IPC/FFI boundaries, and owner authentication.
  2. **Gate A (Stage 2):** Release signing, update gates, runtime packs, and TUF pin updates.
  3. **Gate B (Stage 3):** Cloak Incognito gateway, MCP Firewall, Secrets & SSH Brokers, and worker/VM/Linux sandbox isolation.
  4. **Gate B (Stage 4):** Supported wallet integrations, clean-device backup/restore, reorg handling, and interrupted-tx reconciliation (mandatory before expanding custody).
  5. **Gate B (Stage 5):** Mobile pairing, scoped grants, `ApprovalBindingV3` hardware signing, minimal-info push, and remote lockdown honesty.

## Try combining with…

- [Architecture, CLI & Proofs](/docs/cloak/reference) — inspect the full trust-boundary comparison and CLI verification commands.
- [Your Devices & Mobile Companion](/docs/cloak/devices-and-mobile) — see how `ApprovalBindingV3` extends exact-effect approvals to paired iOS and Android devices.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Canonical status separation:** Distinguish `documented`, `source-observed`, `implemented`, `released`, `active`, and `enforced` across every claim; read the machine-readable manifest at `GET /cloak/capabilities.json` or `cloak capabilities --json`.
- **Formal verification limits (`formal/STATUS.md`):** 50 bounded TLA+ models (233 TLC configs) in `0.11.6` across macOS, Windows, and Linux + 6 Z3 checks + 21 Lean 4 `CloakPPv2` theorems (`3` models, `0` `sorryAx`) + 196 trace conformance checks verify finite-state and abstract integer models, not `.circom` circuits, deployed Solidity contracts, Groth16/WHIR soundness, full implementation refinement, or shipped binaries.
- **Observation receipts (`CloudReceiptBundle`):** Every receipt separates requested model, provider-reported model, verified execution evidence & scope, usage provenance (`measured` | `providerReported` | `estimated`), scrubbing limitations, and recording coverage. `CloudReceiptBundle.swift` and `core/crates/cloak-core/src/trust_bundle.rs` share strict ASCII `.sortedKeys` JSON ordering (`PhalaSummary` fields `appId`..`upstreamHosts`, `ReceiptEntry.phala` between `outgoingTextSHA256` and `priorTurnCount`); `bundleSHA256` is an unkeyed SHA-256 tamper-detection digest, not a cryptographic signature, and proves recorded local metadata rather than upstream non-retention.
- **Trace Commons export safety (`NearTraceExporter.swift`):** Scans exported files with `O_NOFOLLOW`, `fstat(S_IFREG)`, `EINTR` retry, and a `64 MiB` cap; supports live cancellation (`cancelExportAll()`) and uploads nothing automatically.
- **Implemented-contract vs. enforced rollout:** `route_eligibility.rs` (property-matched failover without coarse "Attested" downgrade), `pin_updates.rs` (TUF metadata validator awaiting threshold root provisioning), and `privacy_watcher.rs` are implemented contracts tracked in `/cloak/capabilities.json`; external audit order runs Gate A (Stages 1–2) before Gate B (Stages 3–5).

</details>
