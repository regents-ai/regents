> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

Every privacy feature inside Cloak is only as trustworthy as the master switchboard enforcing what is allowed to touch the network—and the sandbox isolating what runs inside it. In Cloak `0.11.5` Stable, **1-Click Paranoid Mode Phase 2**, **`PolicyEpoch`** + strict **Security Profiles** (`Local only`, `Anon only` Tor-only, `All modes`), **`Strict Offline Session`**, mandatory **sidecar SHA-256/Authenticode verification** (`sidecar_integrity.rs`), **per-session 256-bit authenticated & zeroized custody IPC** (`CLOAK_SENDER_AUTH_TOKEN` + peer UID checks + macOS `OwnerAuth` Touch ID signing), the bundled **Tor `0.4.9.16` engine + bounded Cover Traffic**, and per-OS **Sealed Sandboxing** govern Chat, Connected Apps (Cloak Incognito), Personal Agent Home, Wallets, Private Funds, PhoneHandoff, and Work simultaneously.

> **How Security Settings connects Cloak's five pillars:** The left-rail **Security Profile** pill (mirroring **Settings → General → Allowed connections**) and **Strict Offline Session** are enforced live via `effectiveSecurityProfile` and `PolicyEpoch` inside `Supervisor` and `cloak-door`. Flipping to **`Local only`** or **`Strict Offline Session`** immediately stops cloud Chat, shuts off cloud Cloak Incognito routes (`HTTP 403 security_profile_blocked`), blocks `PhoneHandoff` LAN binds and clearnet Remote Control, cancels Remote MCP leases, halts background update checks, blocks wallet RPCs, and confines Darkbloom strictly to `Local Only` loopback serving—without restarting the app. Under **`Anon only`**, Cloak also blocks clearnet Remote Control and Remote MCP Bridge, and bootstraps bundled Tor *before* downloading missing runtime packs (such as `linux_vm`) strictly over the Tor Unix socket.

## 1. The Three Master Security Profiles

Switch profiles anytime from the clickable labeled **left-rail Security Pill** (`● Local` / `● Anon` / `● All`), the **menu bar / tray popover**, or **Settings → General → Allowed connections**:

| Profile (`SecurityProfile`) | What is permitted | What is hard-blocked (`Supervisor` + `CloakDoor`) |
| --- | --- | --- |
| **`Local only`** *(Local Mac / Device only)* | **Local AI** (`Chat`, `Models`, `Files`, `Notebooks`, `BioEmu2-MLX`, `Voice`, `Projects`, `Memory`, `Offline Packs`), loopback `127.0.0.1` servers, **Cloak Incognito on `Local ($0)`**, LocalOnly two-agent handoff (`0600` `O_NOFOLLOW`), and Darkbloom **`Local Only`** (`macOS 27+`). | All 14+ cloud AI providers in Chat & Cloak Incognito (`403 security_profile_blocked`), Tor/Sealed VM startup, PhoneHandoff LAN binds, Remote Control, Remote MCP Bridge (`cloak-rmcp-…`), wallet RPCs & bridges, Private Funds remote relays, Darkbloom **`Network + Local`**, and background update probes. |
| **`Anon only`** *(Tor-only / zkAPI Anon lock)* | **Local AI** + **`zkAPI` Anon Inference** only, with **Tor**, **Live Cover Traffic**, and **Local Prompt Rewriter (`Qwen 3.5 9B`)** **locked ON**. Bootstraps bundled Tor first before fetching `linux_vm` over Tor Unix socket. | All account-linked or single-wallet cloud providers, direct non-Tor cloud routes, clearnet Remote Control, PhoneHandoff LAN binds, Remote MCP Bridge, and `Network + Local` serving. |
| **`All modes`** *(default)* | All Local AI features, all 14 core Private Cloud AI providers (+ Pearl & Malibu in `0.11.0` Beta, with Smart Failover), all Cloak Incognito rails + Remote MCP, **Private Funds**, **Work & Science**, and signed updates. | Respects per-provider Tor toggles, **Private Data Mask**, `SpendLedger` USD caps, `PolicyEpoch`, and **Strict Offline Session** toggles whenever enabled. |

## 1A. 1-Click Paranoid Mode Phase 2 (`0.11.5` Stable · macOS, Windows 11 & Linux)

Turn **Paranoid Mode** on or off in one click right beneath the **Connections** picker in **Settings → General** or from the **Chat** composer status pill. Paranoid Mode implements five local-first privacy pillars so your local model keeps private files, history, and tool schemas on your computer and asks at most one self-contained abstract question when outside help is needed:

- **Persisted Hard-Locked Posture:** Enabling Paranoid Mode saves your prior settings, locks **Connections** to **`Anon only` / Anonymous Cloud (Tor)**, locks **Tor**, **Cover Traffic**, and mandatory **Prompt Rewriting (`Review before sending`)** on across UI and backend (`cloak-core`, `cloak-door`, `AppSettings`, and Tauri `set_paranoid_mode`), advances `PolicyEpoch`, and enforces the SHA-256 preview-matches-wire gate in Cloak Incognito. Turning Paranoid Mode off cleanly restores your previous posture.
- **Live Local-First Consultation (`Consult Remote (Abstract)`):** In Chat, **Consult Remote (Abstract)** opens a side-by-side preview before a single byte leaves: **What stays on this device**, **Exact scrubbed prompt leaving over Tor**, **Token reduction vs full local context**, and **Remaining identifying risk** (direct identifiers plus cross-turn quasi-identifier clues) with interactive **Remove** controls. Remote replies are treated strictly as untrusted advice and cannot call tools or read local files.
- **Bounded, Observable Cover Traffic:** Runs a single cover worker per protected session (public HTTPS URLs only—no query strings, credentials, localhost/LAN, `.onion`, or paid AI provider domains) with a default cap of **`16 MiB` and `60` requests** per session. If Tor disconnects, required cover stops, or the cap is reached, remote consultation pauses while keeping your draft intact.
- **Exact-Effect Approvals & Non-Certifying Receipts:** Paid `zkAPI` consultations show a plain-language maximum charge and remaining budget, bind approval via **`ApprovalBindingV3`** (`Preparing` → `Submitted` → `Settling` → `Complete` / `Outcome unknown` reconciliation), and record non-certifying **`ObservationReceiptV2`** local receipts without storing raw prompt text. **Strict Offline Session** remains strictly stronger than Paranoid Mode, and connected agents read the same state via `GET /v1/cloak/paranoid/status` without widening permissions. On **Windows 11 and Linux**, local review, status, cover limits, and receipts work identically while `zkAPI` stays honestly marked macOS-only rather than substituting an account-linked API.

## 2. Offline Session & Network Traffic Sigil

- **Offline Session Lock:** Toggle an explicit **Offline Session** in **Chat** or the quick controls to guarantee zero outbound cloud or update traffic during sensitive local work without changing your saved cloud keys.
- **Network Traffic Sigil:** Displays live active transport posture right in the top bar (offline vs Direct HTTPS vs **Tor** active + active Cover Traffic pulse) so you never guess whether Tor circuits are actually carrying traffic.

## 3. Bundled Tor Engine (`0.4.9.16`) & Live Cover Traffic

- **Owner-Only Unix SOCKS5 (`IsolateSOCKSAuth`):** Cloak runs its bundled `tor 0.4.9.16` binary listening strictly on an owner-only local socket (`IsolateSOCKSAuth` + remote DNS resolution). Different conversations, Private Funds tx relays, and attestation verifiers (such as NEAR + Intel Trust Authority) get isolated circuits so traffic doesn't trivially share exit streams.
- **Instant Live Cover Traffic (Zero Restarts):** Toggling **Cover Traffic** (`Settings → Advanced`) takes effect immediately without rebooting Tor or the Linux VM. When active, it sends ~3 innocuous random public HTTPS fetches per minute from a curated **58-URL pool**, each on its own rotated Tor circuit, appending timestamped records to an owner-only (`0o600`), Time-Machine/Spotlight-excluded log (**`cover-log.jsonl`**) with **Clear Last Hour** and **Clear All** controls.
- **Manual `Start Tor` / `Stop Tor` Controls (`Settings → General` + Menu-Bar Onion Toggle):** Start and stop Tor cleanly right inside **Settings → General**, the round onion quick-toggle in the menu bar popover, or provider settings—with real-time bootstrap feedback (`Local ($0)`, direct `NEAR TEE`, and direct non-Tor cloud providers keep working cleanly even when Tor is stopped!).

## 4. Per-OS Sealed Sandboxing & Process Isolation

Every desktop platform enforces strict containment tailored cleanly to its kernel and virtualization primitives:

### macOS (`Virtualization.framework` NIC-Less Linux MicroVM + Process Workers)
- **Local LLM Workers (`RewriterKit` Framed Binary IPC):** `cloak-worker-vmlx` (Apple MLX + paged KV cache), `cloak-worker-nano` (`nanoattention`), and `cloak-rewriter-llama` (`llama.cpp` + `libmtmd` vision) link **zero** HTTP servers and share no global address space with wallet keys.
- **Ephemeral NIC-Less `arm64` Linux MicroVM & APFS `clonefile` Footprint Cuts (`849bbbff`):** Built on Apple's `Virtualization.framework` with **zero virtual network interfaces (`VZVirtioNetworkDevice`)**. Boots cleanly with **`2048 MiB`** demand-paged RAM, reclaims idle memory via `virtio-balloon` down to **`512 MiB`**, uses zero-copy **APFS `clonefile`** initrd boot saving **`-270..570 MiB` VM boot RAM**, decouples **`CloakWidgets`** down to **`588 KB`** (from `~32 MB`), and applies binary stripping + thin LTO for **`-165+ MB`** total bundle savings.
- **`vsock`-Only Egress (`cloak-sender`, `cloak-pay`, Guest `Pi`):** All outbound network bytes travel strictly over `vsock:9050` into Cloak's host Tor socket. Guest workspace memory wipes on exit/restart, and shell/file tools inside the guest `Pi` box never touch macOS files or **Local Access**.
- **`1 GiB` Guest LUKS2 Payment Disk (`pay/disk.img`):** Holds Ethereum Mainnet `ETH` wallet + `zkAPI` deposits under an unprivileged guest `cloak-pay` user.

> **Windows Note:** **Windows 10/11 (x64)** uses Windows **Job Objects** + native `cloak_win_sandbox::spawn_in_appcontainer` worker confinement for local `llama.cpp` inference, isolated passage-selection workers (`cloak-agent-client`), and `cloak-door`, seals keys inside **Windows DPAPI**, and provides the dedicated **Windows Sealed VM panel** for **Hyper-V `amd64` Sealed VM** isolation on Windows editions with Hyper-V enabled—routing guest egress strictly into the host's bundled `tor` proxy.

> **Linux Note:** **Linux (`x64` & `ARM64`)** wraps spawned local workers and tools cleanly with **`bubblewrap` (`bwrap`) + Landlock LSM** filesystem sandboxing (preventing Ubuntu 24.04 unprivileged userns footguns cleanly via packaged AppArmor helpers and non-HTTP IPC), protects secrets inside **Freedesktop Secret Service (`oo7` / GNOME Keyring / KWallet)**, and ships a hardened **Firecracker/KVM sealed microVM** execution path where `/dev/kvm` is available.

## Use Cases

### Use Case 1: Instant One-Click Lockdown Before Opening Confidential Docs
Before loading client contracts, tax returns, or unreleased audit reports into [Local Access](/docs/cloak/local/access), click the left-rail Security Pill and choose **`Local only`**. You know with certainty that Cloak Incognito, remote MCP, wallet RPCs, and cloud Chat modes are blocked at the process boundary.

### Use Case 2: Inspecting Real Cryptographic & Process Posture Before Trusting a Run
Run `cloak crypto-status --json` or open **Settings → Status & Proofs** (`⌘,`) to verify live hybrid post-quantum TLS (`X25519MLKEM768`), binary SHA-256/`CDHash`, active `tor 0.4.9.16` bootstrap state, and hardware TDX/NVIDIA enclave pins in real time.

### Use Case 3: Separating Coding-Agent Sandbox Shell From Host Files
Enable the built-in `Pi` coding box inside **Chat** when evaluating untrusted snippets or network scrapes: all bash/file commands run strictly inside the throwaway NIC-less microVM (`vsock:9050` → Tor) with zero read access to your host home folder.

## Try combining with…

- [Private Data Mask, Disclosure Firewall & Spend Guardrails](/docs/cloak/firewall) — inspect the 3-layer pre-send firewall protecting prompts inside `All modes` and `Anon only`.
- [Complete Settings Reference (All 10 Panes)](/docs/cloak/settings) — configure Cover Traffic clearing, KV cache shredding, `Status & Proofs`, and Developer diagnostics.
- [Architecture, CLI & Formal Proofs](/docs/cloak/reference) — inspect the full trust-boundary table and all `50` TLA+ (`233` configs) / `13` Lean 4 / `6` Z3 formal guarantees.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **SecurityProfile enum & enforcement:** `localOnly` (`Local only`), `anonCloud` (`Anon only`), `privateCloud` (`All modes`). Enforced synchronously across `Supervisor`, `CloakDoor` (`403 security_profile_blocked`), `RemoteMCP` (`cloak-rmcp-…`), `DarkbloomMode`, and `wallet/engine`.
- **Tor & cover traffic:** Bundled `tor 0.4.9.16` listening strictly on owner-only Unix SOCKS5 (`IsolateSOCKSAuth`, remote DNS). Live Cover Traffic = `~3 req/min` from 58-URL pool, logged (`0o600`, no Time Machine/Spotlight) to `cover-log.jsonl`; instant ON/OFF without VM/Tor restart.
- **macOS VM & workers:** `Virtualization.framework` NIC-less `arm64` Linux microVM (`2048 MiB` boot -> `512 MiB` balloon idle floor, `vsock:9050` egress, `1 GiB` LUKS2 `pay/disk.img`, `Pi v1.3.0` on `vsock:8030`); `RewriterKit` IPC (`cloak-worker-vmlx`, `cloak-worker-nano`, `cloak-rewriter-llama`).
- **Windows / Linux isolation:** Windows Hyper-V `amd64` VM + Job Objects + DPAPI; Linux `bubblewrap` + Landlock LSM + Firecracker/KVM microVM track + Secret Service `oo7`.
- **Paranoid Mode (`0.11.5` Stable):** 1-click toggle across macOS (`GeneralPane.swift`), Windows 11 & Linux (`GeneralView.tsx` / `set_paranoid_mode`), and Chat composer; hard-locks `AnonCloud` + Tor + bounded Cover Traffic (`16 MiB` / `60` req cap, single worker) + mandatory Prompt Rewriting + SHA-256 preview-matches-wire enforcement in `cloak-door`; `Consult Remote (Abstract)` interactive Remove review; `GET /v1/cloak/paranoid/status`; `ApprovalBindingV3` 5-state reconciliation; non-certifying `ObservationReceiptV2` local receipts; `Strict Offline Session` supersedes Paranoid Mode; `zkAPI` remains macOS-only.
- **4-state status:** Active in `0.11.5` across macOS, Windows, and Linux.

</details>
