> **Updated for Cloak {{cloak_docs_release}} Beta (Mac Stable: 0.10.10)**

Cloak's **Your Devices** architecture connects Cloak Desktop (macOS, Windows, Linux) with **Regents Mobile** (iOS & Android) over direct LAN or Tailscale using strict separation between **device identity pairing**, **short-lived scoped grants**, and **exact-effect approvals (`ApprovalBindingV3`)**.

## 1. Pairing Is Identity — Not Blanket Spending Authority

- **Device Pairing:** Establishes cryptographic device identity (hardware-backed P-256 / Ed25519 key + SPKI pin on LAN or Tailscale HTTPS identity) and a revocation handle.
- **Scoped Device Grants:** Operational permissions (`approvals:sign`, `control:lockdown`, `work:monitor`, `chat:mesh`, `guardian:backup`) are scoped separately from pairing and revocable individually. Syncing projects or transcripts never silently syncs spending authority, active grants, or desktop security settings.
- **Monotonic Remote Posture:** Mobile can request **narrowing** desktop connections (`Local only` emergency lock, pause apps, pause Work serving) and can **never** remotely widen `Local only` to `All modes`.

## 2. Exact-Effect Mobile Approvals (`ApprovalBindingV3`) & Minimal-Info Push

Every consequential mobile approval signs a canonical RFC 8785 JCS **`ApprovalBindingV3`** payload inside iOS Secure Enclave (Face ID / Touch ID) or Android StrongBox / Keystore (`BiometricPrompt`) binding:
- Operation kind and explicit stage (`claimOrFund` is strictly separate from `finalPublish`),
- Exact destination, canonical artifact/arguments SHA-256 digest, maximum micro-USD cost and currency,
- Expiry timestamp, desktop `policyEpoch`, Rust JCS `postureHash`, challenge nonce, and approving device ID.

Cloak Desktop revalidates `policyEpoch`, `postureHash`, artifact digest, and TTL immediately before execution (rejecting drifted proposals with `409 policy_epoch_drift`). When opt-in push wakeups are enabled under **All modes**, push payloads carry only an opaque `{deviceFingerprint, proposalId}` wakeup — **never** amounts, destinations, titles, or prompts — and Regents Mobile pulls the signed proposal directly from your paired desktop.

## 3. Honest Network, Tailscale & Lockdown Boundaries

- **Remote Desktop Inference Is Network Egress:** Sending a chat prompt from Regents Mobile to your own paired Mac/PC still traverses the network and is explicitly labeled **Your Desktop (Network Egress)** — it does **not** inherit on-device `Local only` semantics.
- **Honest Tailscale Disclosure:** Ordinary Tailscale connections encrypt payloads end-to-end (WireGuard), but rely on Tailscale's hosted coordination plane and possible DERP relays; third-party infrastructure and coordination metadata still exist.
- **Explicit Delivery & Unreachable Lockdown State:** Mobile tracks `queued_locally → sent → delivered → acknowledged → executed | unreachable_pending_connectivity | rejected_epoch_drift`. If your desktop is asleep or offline when you trigger **Emergency Lock**, mobile explicitly reports that lockdown is queued and cannot guarantee immediate execution until connectivity returns.
- **Vault Guardian Restore Rehearsal:** Test biometric decryption and `.cloakvault` shard checksum integrity directly inside Regents Mobile before relying on recovery.

## Try combining with…

- [Trust, Receipts & Audit Roadmap](/docs/cloak/trust-and-receipts) — review Cloak's formal scope and 5-stage audit order.
- [Wallet Security & Recovery](/docs/cloak/wallets) — inspect `.cloakvault` format and clean-device recovery requirements.
