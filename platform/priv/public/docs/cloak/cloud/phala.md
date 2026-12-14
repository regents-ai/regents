> **Updated for Cloak {{cloak_docs_release}} Beta (Mac Stable: 0.10.10)**

**Phala Private AI Gateway** (**Cloud AI → Phala**, #14 in Cloak's 14-Cloud taxonomy) lets you connect your own Phala API key directly through Cloak—verifying the **gateway attestation proof** before sending and checking the **signed reply receipt** before displaying output, completely separate from [Orbio](/docs/cloak/cloud/orbio).

> **Honest verification boundary:** Cloak checks **Phala's dstack KMS gateway attestation proof** (app ID, compose digest, keyset digest, and public source commit) and the **signed response receipt**—it **cannot** independently verify the remote model weights behind the gateway. If receipt verification fails, Cloak hides the reply even though Phala may already have billed your account for the turn.

## Top Stories (Human + Agent): Verify Gateway Proofs & Export Portable Receipts

1. **Pre-send gateway check + fail-closed signed replies:** Click **Check** in **Cloud AI → Phala** (or let Cloak check before sending) to verify Phala's gateway attestation and public code commit. Phala runs non-streaming in Cloak so Cloak validates the signed response receipt before releasing output into Chat or Connected Apps.
2. **Portable `Phala ACI · <commit>` receipts across macOS, Windows, and Linux:** Every completed Phala turn records a redacted entry in **Trust & Proofs** tagged with a green **`Phala ACI · <commit>`** pill (showing gateway app ID and signed receipt ID on hover). Export a `CloudReceiptBundle` on macOS and verify its canonical SHA-256 integrity on Windows, Linux, or `cloak trust verify <file>`—without exposing prompt text.
3. **Strict privacy posture & automatic cleanup:** Available only in **All modes** with **Offline Session** off, following your Tor setting (failing closed if Tor is enabled and stopped) and clearing cached Phala proof state whenever you remove your key or change security posture.

## How Phala Works in Cloak (`0.10.10` / `0.11.0-1188` Beta)

- **Availability:** Available across **macOS** (`0.10.10` Stable & `0.11.0` Beta), **Windows 11** (`windows-0.11.0-beta.1`), and **Linux** (`linux-0.11.0-beta.1`) in **All modes** with **Strict Offline Session** off.
- **Auth & billing:** Bring your own Phala API key (stored in macOS Keychain / Windows DPAPI / Linux Freedesktop Secret Service). Cloak adds zero markup.
- **Pre-send & transport posture:**
  - Runs Cloak's **Private Data Mask** (`400 secret_blocked`, reversible placeholder masking, optional fail-closed `NewmeanPII`) before sending.
  - Follows your Tor preference for paid cloud providers (failing closed when Tor is required and stopped).
  - Runs **Check** in **Cloud AI → Phala** to verify the gateway and its public code before chatting, and propagates TEE proof/receipt telemetry through `cloak-door` into Chat receipts and Cloud Spend Analytics (`feat/cloud-14-quickwins`).
- **Fail-closed receipt check:** Non-streaming responses verify the signed receipt before releasing reply text to the UI; mismatched or missing signatures hide the output rather than silently showing unverified text.

## Setup Steps

1. Set **Connections** to **All modes** and confirm **Strict Offline Session** is off.
2. Open **Cloud AI → Phala** (`⌘⌥3` / `Ctrl+Alt+3`), paste your Phala API key, and click **Check** to inspect gateway attestation and Privacy Fact Matrix details.
3. Select Phala in the Chat Cloud picker or assign it to a tool in [Connected Apps (Cloak Incognito)](/docs/cloak/apps).

## Try combining with…

- [Cloud AI Overview, Credits & Bridges](/docs/cloak/cloud) — compare all 14 cloud providers side by side.
- [Orbio](/docs/cloak/cloud/orbio) — compare direct BYO-key Phala with Orbio Incognito E2EE.
- [Private Data Mask & Guardrails](/docs/cloak/firewall) — inspect secret blocking and spend caps across all 14 providers.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Provider ID:** `phala` in `reference/provider-catalog.v1.json` (`DoorRoute::Phala`, `streaming: false` so receipt verification completes before release).
- **Security profile:** Requires `All modes` (`privateCloud`); blocked in `Local only`, `Anon only`, and `Strict Offline Session`.
- **Cross-platform receipt schema (`0.11.0-1188` Mac Beta / `origin/main`):** `CloudReceiptBundle.PhalaSummary` (Swift) and `cloak_core::TrustPhalaSummary` (Rust) serialize the exact same 14 camelCase fields in strict ASCII `.sortedKeys` order inside `ReceiptEntry.phala`, surfaced in `TrustProofsView.swift` and `TrustProofsDialog.tsx` as `Phala ACI · <7-char commit>`. `PhalaMode.swift` clears cached proof state (`clearSensitiveState()`) on key removal or profile change.
- **Honest status:** Implemented, released, active, and enforced across macOS (`0.10.10` Stable & `0.11.0-1188` Mac Beta) and Windows/Linux (`0.11.0-beta.1` / `origin/main`). Gateway attestation and reply signature are verified; downstream model weights are not independently verified by Cloak.

</details>
