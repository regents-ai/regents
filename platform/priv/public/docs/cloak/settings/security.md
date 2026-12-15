> **Updated for Cloak {{cloak_docs_release}} (Mac Beta · 0.11.1 Mac Stable & Win/Linux Beta)**

Every privacy feature inside Cloak is only as trustworthy as the master switchboard enforcing what is allowed to touch the network—and the sandbox isolating what runs inside it. In Cloak `0.11.0` Beta, **`PolicyEpoch`** + fail-closed **Security Profiles** (`Local only`, `Anon only` Tor-only, `All modes`), **`Strict Offline Session`**, fail-closed **sidecar SHA-256/Authenticode integrity** (`sidecar_integrity.rs`), **per-session 256-bit authenticated & zeroized custody IPC** (`CLOAK_SENDER_AUTH_TOKEN` + peer UID checks + macOS `OwnerAuth` Touch ID signing), the bundled **Tor `0.4.9.16` engine + Cover Traffic**, and per-OS **Sealed Sandboxing** govern Chat, Connected Apps (Cloak Incognito), Personal Agent Home, Wallets, Private Funds, PhoneHandoff, and Work simultaneously (`849bbbff`, `ab561707`).

> **How Security Settings connects Cloak's five pillars:** The left-rail **Security Profile** pill (mirroring **Settings → General → Allowed connections**) and **Strict Offline Session** are enforced live via `effectiveSecurityProfile` and `PolicyEpoch` inside `Supervisor` and `cloak-door`. Flipping to **`Local only`** or **`Strict Offline Session`** immediately stops cloud Chat, shuts off cloud Cloak Incognito routes (`HTTP 403 security_profile_blocked`), blocks `PhoneHandoff` LAN binds and clearnet Remote Control, cancels Remote MCP leases, halts background update checks, blocks wallet RPCs, and confines Darkbloom strictly to `Local Only` loopback serving—without restarting the app. Under **`Anon only`**, Cloak also blocks clearnet Remote Control and Remote MCP Bridge, and bootstraps bundled Tor *before* downloading missing runtime packs (such as `linux_vm`) strictly over the Tor Unix socket.

## 1. The Three Master Security Profiles

Switch profiles anytime from the clickable labeled **left-rail Security Pill** (`● Local` / `● Anon` / `● All`), the **menu bar / tray popover**, or **Settings → General → Allowed connections**:

| Profile (`SecurityProfile`) | What is permitted | What is hard-blocked (`Supervisor` + `CloakDoor`) |
| --- | --- | --- |
| **`Local only`** *(Local Mac / Device only)* | **Local AI** (`Chat`, `Models`, `Files`, `Notebooks`, `BioEmu2-MLX`, `Voice`, `Projects`, `Memory`, `Offline Packs`), loopback `127.0.0.1` servers, **Cloak Incognito on `Local ($0)`**, LocalOnly two-agent handoff (`0600` `O_NOFOLLOW`), and Darkbloom **`Local Only`** (`macOS 27+`). | All 14+ cloud AI providers in Chat & Cloak Incognito (`403 security_profile_blocked`), Tor/Sealed VM startup, PhoneHandoff LAN binds, Remote Control, Remote MCP Bridge (`cloak-rmcp-…`), wallet RPCs & bridges, Private Funds remote relays, Darkbloom **`Network + Local`**, and background update probes. |
| **`Anon only`** *(Tor-only / zkAPI Anon lock)* | **Local AI** + **`zkAPI` Anon Inference** only, with **Tor**, **Live Cover Traffic**, and **Local Prompt Rewriter (`Qwen 3.5 9B`)** **locked ON**. Bootstraps bundled Tor first before fetching `linux_vm` over Tor Unix socket. | All account-linked or single-wallet cloud providers, direct non-Tor cloud routes, clearnet Remote Control, PhoneHandoff LAN binds, Remote MCP Bridge, and `Network + Local` serving. |
| **`All modes`** *(default)* | All Local AI features, all 14 core Private Cloud AI providers (+ Pearl & Malibu in `0.11.0` Beta, with Smart Failover), all Cloak Incognito rails + Remote MCP, **Private Funds**, **Work & Science**, and signed updates. | Respects per-provider Tor toggles, **Private Data Mask**, `SpendLedger` USD caps, `PolicyEpoch`, and **Strict Offline Session** toggles whenever enabled. |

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

> **Windows Note:** **Windows 10/11 (x64)** uses Windows **Job Objects** + restricted worker separation for local `llama.cpp` inference and `cloak-door`, seals keys inside **Windows DPAPI**, and provides the dedicated **Windows Sealed VM panel** for **Hyper-V `amd64` Sealed VM** isolation on Windows editions with Hyper-V enabled—routing guest egress strictly into the host's bundled `tor` proxy.

> **Linux Note:** **Linux (`x64` & `ARM64`)** wraps spawned local workers and tools cleanly with **`bubblewrap` (`bwrap`) + Landlock LSM** filesystem sandboxing (preventing Ubuntu 24.04 unprivileged userns footguns cleanly via packaged AppArmor helpers and non-HTTP IPC), protects secrets inside **Freedesktop Secret Service (`oo7` / GNOME Keyring / KWallet)**, and ships a hardened **Firecracker/KVM sealed microVM** execution path where `/dev/kvm` is available.

## Use Cases

### Use Case 1: Instant One-Click Lockdown Before Opening Confidential Docs
Before loading client contracts, tax returns, or unreleased audit reports into [Local Access](/docs/cloak/local/access), click the left-rail Security Pill and choose **`Local only`**. You know with certainty that Cloak Incognito, remote MCP, wallet RPCs, and cloud Chat modes fail closed at the process boundary.

### Use Case 2: Inspecting Real Cryptographic & Process Posture Before Trusting a Run
Run `cloak crypto-status --json` or open **Settings → Status & Proofs** (`⌘,`) to verify live hybrid post-quantum TLS (`X25519MLKEM768`), binary SHA-256/`CDHash`, active `tor 0.4.9.16` bootstrap state, and hardware TDX/NVIDIA enclave pins in real time.

### Use Case 3: Separating Coding-Agent Sandbox Shell From Host Files
Enable the built-in `Pi` coding box inside **Chat** when evaluating untrusted snippets or network scrapes: all bash/file commands run strictly inside the throwaway NIC-less microVM (`vsock:9050` → Tor) with zero read access to your host home folder.

## Try combining with…

- [Private Data Mask, Disclosure Firewall & Spend Guardrails](/docs/cloak/firewall) — inspect the 3-layer pre-send firewall protecting prompts inside `All modes` and `Anon only`.
- [Complete Settings Reference (All 10 Panes)](/docs/cloak/settings) — configure Cover Traffic clearing, KV cache shredding, `Status & Proofs`, and Developer diagnostics.
- [Architecture, CLI & Formal Proofs](/docs/cloak/reference) — inspect the full trust-boundary table and all `44` TLA+ (`46` in `0.11.0` Beta) / `13` Lean 4 / `6` Z3 formal guarantees.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **SecurityProfile enum & enforcement:** `localOnly` (`Local only`), `anonCloud` (`Anon only`), `privateCloud` (`All modes`). Enforced synchronously across `Supervisor`, `CloakDoor` (`403 security_profile_blocked`), `RemoteMCP` (`cloak-rmcp-…`), `DarkbloomMode`, and `wallet/engine`.
- **Tor & cover traffic:** Bundled `tor 0.4.9.16` listening strictly on owner-only Unix SOCKS5 (`IsolateSOCKSAuth`, remote DNS). Live Cover Traffic = `~3 req/min` from 58-URL pool, logged (`0o600`, no Time Machine/Spotlight) to `cover-log.jsonl`; instant ON/OFF without VM/Tor restart.
- **macOS VM & workers:** `Virtualization.framework` NIC-less `arm64` Linux microVM (`2048 MiB` boot -> `512 MiB` balloon idle floor, `vsock:9050` egress, `1 GiB` LUKS2 `pay/disk.img`, `Pi v1.3.0` on `vsock:8030`); `RewriterKit` IPC (`cloak-worker-vmlx`, `cloak-worker-nano`, `cloak-rewriter-llama`).
- **Windows / Linux isolation:** Windows Hyper-V `amd64` VM + Job Objects + DPAPI; Linux `bubblewrap` + Landlock LSM + Firecracker/KVM microVM track + Secret Service `oo7`.
- **4-state status:** Active in `0.10.6` across macOS, Windows, and Linux.

</details>
