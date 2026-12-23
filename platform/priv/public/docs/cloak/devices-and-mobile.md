> **Cloak 0.11.x guide** · [Mac {{cloak_docs_release}}](/docs/cloak#mac-beta)

**Mac beta.** Check phone pairing before starting a handoff. Approving a Guardian backup stages an encrypted copy. Confirm delivery on the phone before clearing the staged copy.

Cloak's **Your Devices** architecture connects Cloak Desktop (macOS, Windows, Linux) with **Regents Mobile** (iOS & Android) over direct LAN or Tailscale using strict separation between **device identity pairing**, **short-lived scoped grants**, and **exact-effect approvals (`ApprovalBindingV3`)**.

## 1. Pairing Is Identity — Not Blanket Spending Authority

- **Device Pairing:** Establishes cryptographic device identity (hardware-backed P-256 / Ed25519 key + SPKI pin on LAN or Tailscale HTTPS identity) and a revocation handle.
- **Scoped Device Grants:** Operational permissions (`approvals:sign`, `control:lockdown`, `work:monitor`, `chat:mesh`, `guardian:backup`) are scoped separately from pairing and revocable individually. Syncing projects or transcripts never silently syncs spending authority, active grants, or desktop security settings.
- **Monotonic Remote Posture:** Mobile can request **narrowing** desktop connections (`Local only` emergency lock, pause apps, pause Work serving) and can **never** remotely widen `Local only` to `All modes`.

## 2. Exact-Effect Mobile Approvals (`ApprovalBindingV3`) & Minimal-Info Push *(Contract Implemented)*

> **Honesty note:** Check [`/cloak/capabilities.json`](/cloak/capabilities.json) for current rollout tier. `ApprovalBindingV3` RFC 8785 JCS verification (decision-bound `"v3|<decision>|<jcs>"`), direct `GET /v1/approvals/:id` pull, and `409 policy_epoch_drift` checks are implemented across Rust, Go `handoff`, iOS, and Android; existing `0.10.x` mobile clients continue using v1/v2 until the coordinated `0.11.0` desktop + mobile cutover ships.

When signing an **`ApprovalBindingV3`** proposal inside iOS Secure Enclave (Face ID / Touch ID) or Android StrongBox / Keystore (`BiometricPrompt`), the signature binds:
- Operation kind and explicit stage (`claimOrFund` is strictly separate from `finalPublish`),
- Exact destination, canonical artifact/arguments SHA-256 digest, maximum micro-USD cost and currency,
- Expiry timestamp, desktop `policyEpoch`, Rust JCS `postureHash`, challenge nonce, and approving device ID.

Cloak Desktop revalidates `policyEpoch`, `postureHash`, artifact digest, and TTL immediately before execution (rejecting drifted proposals with `409 policy_epoch_drift`). When opt-in push wakeups are enabled under **All modes**, push payloads carry only an opaque `{deviceFingerprint, proposalId}` wakeup — **never** amounts, destinations, titles, or prompts — and Regents Mobile pulls the signed proposal directly from your paired desktop.

## Top Stories (Human + Agent): Stay in Control of Agent Work From Your Phone

Pairing **Regents Mobile** (iOS and Android) over your local network or Tailscale lets you step away from your desk without handing autonomous authority to your agents:

1. **Approve high-trust actions with biometrics:** When an agent proposes a Taskmarket claim, submission, escrow release, or spend over your desktop cap, the proposal routes to your paired phone with the exact amount, destination, and artifact digest. You review it plainly and confirm with Face ID, Touch ID, or Android biometrics—never blind auto-sign.
2. **Monitor Work status without leaking local secrets:** Your phone receives a signed summary of active Work runtimes (including Darkbloom and Taskmarket status, active tasks, and formatted earnings) with all local file paths, API keys, and raw secrets stripped before leaving your desktop.
3. **Tighten posture, never weaken it:** From your phone you can pause connected apps, pause Work, or lock desktop connections down to **Local only**—and if your desktop is asleep or unreachable, Regents Mobile reports plainly that lockdown is queued instead of claiming it already ran. Your phone can never widen a **Local only** desktop back to **All modes**.

> **Rollout note:** The signed Taskmarket remote-control contract (`/v1/control/status`, `/v1/control/taskmarket`, `/v1/control/taskmarket/tasks/{taskId}/action`) and `ApprovalBindingV3` (`409 policy_epoch_drift`) are implemented across desktop and mobile codebases; `0.10.x` mobile installs continue using v1/v2 approvals until the coordinated `0.11.0` mobile release ships.

## 3. Honest Network, Tailscale & Lockdown Boundaries

- **Remote Desktop Inference Is Network Egress:** Sending a chat prompt from Regents Mobile to your own paired Mac/PC still traverses the network and is explicitly labeled **Your Desktop (Network Egress)** — it does **not** inherit on-device `Local only` semantics.
- **Honest Tailscale Disclosure:** Ordinary Tailscale connections encrypt payloads end-to-end (WireGuard), but rely on Tailscale's hosted coordination plane and possible DERP relays; third-party infrastructure and coordination metadata still exist.
- **Explicit Delivery & Unreachable Lockdown State:** Mobile tracks `queued_locally → sent → delivered → acknowledged → executed | unreachable_pending_connectivity | rejected_epoch_drift`. If your desktop is asleep or offline when you trigger **Emergency Lock**, mobile explicitly reports that lockdown is queued and cannot guarantee immediate execution until connectivity returns.
- **Vault Guardian Restore Rehearsal:** Test biometric decryption and `.cloakvault` shard checksum integrity directly inside Regents Mobile before relying on recovery.

## Try combining with…

- [Trust, Receipts & Audit Roadmap](/docs/cloak/trust-and-receipts) — review Cloak's formal scope and 5-stage audit order.
- [Wallet Security & Recovery](/docs/cloak/wallets) — inspect `.cloakvault` format and clean-device recovery requirements.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Pairing vs. scoped grants:** Hardware-backed P-256 / Ed25519 pairing + SPKI pin establishes identity only; operational permissions (`approvals:sign`, `control:lockdown`, `work:monitor`, `chat:mesh`, `guardian:backup`) are granted and revoked separately. Remote posture changes are strictly monotonic (may narrow toward `Local only`, never widen to `All modes`).
- **`ApprovalBindingV3` rollout boundary:** RFC 8785 JCS decision-bound payloads (`"v3|<decision>|<jcs>"`), hardware signing (iOS Secure Enclave / Android StrongBox), stage separation (`claimOrFund` vs. `finalPublish`), direct `GET /v1/approvals/:id` pull, and `409 policy_epoch_drift` checks are implemented contracts tracked at `/cloak/capabilities.json`; `0.10.x` mobile clients stay on v1/v2 until the coordinated `0.11.0` cutover ships.
- **Honest push, egress & lockdown states:** Optional push wakeups under `All modes` carry only `{deviceFingerprint, proposalId}`; mobile-to-desktop chat is explicitly labeled `Your Desktop (Network Egress)`; Tailscale retains third-party coordination and possible DERP relay metadata; remote lockdown reports `queued_locally → sent → delivered → acknowledged → executed | unreachable_pending_connectivity | rejected_epoch_drift`.

</details>
