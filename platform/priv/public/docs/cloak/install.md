> **Updated for the latest release {{cloak_docs_release}}**

Regents Cloak ships native installers for **macOS** (Apple silicon), **Windows** (`x64`), and **Linux** (`x64` and `ARM64`), plus **iOS** and **Android** mobile companions. Every release artifact on [github.com/regents-ai/cloak/releases](https://github.com/regents-ai/cloak/releases) and [regents.sh/cloak/download](/cloak/download) is published under an immutable release tag with `SHA256SUMS.txt`—never a moving `/latest/` download link—so you can verify exact bytes before opening the app.

## Install on macOS (Apple silicon, macOS 26+)

### Option A: Homebrew Cask (Recommended for CLI + Updates)

Homebrew installs both `Cloak.app` and links the bundled `cloak` CLI binary cleanly onto your `PATH`:

```bash
brew install --cask regents-ai/tap/regents-cloak
```

### Option B: Signed & Notarized DMG

1. Download the Apple-notarized DMG from [regents.sh/cloak/download/mac](/cloak/download/mac) or [regents.sh/cloak/install](/cloak/install).
2. Verify its SHA-256 digest, Apple Developer ID signature (`Team 367G3Z7G3J`), and notarization ticket:

```bash
shasum -a 256 ~/Downloads/Regents-Cloak-*.dmg
open ~/Downloads/Regents-Cloak-*.dmg
# Drag Cloak.app to /Applications, then verify the installed bundle:
codesign -dvv --strict "/Applications/Cloak.app"
spctl --assess --type execute -vv "/Applications/Cloak.app"
sudo ln -sf /Applications/Cloak.app/Contents/MacOS/cloak /usr/local/bin/cloak
cloak crypto-status
```

3. Launch **Cloak.app** from `/Applications`. Cloak ships as a signed ~109 MB installer and downloads **five SHA-256-pinned on-demand runtime packs** (`vmlx` Apple MLX engine, `linux_vm` Sealed Linux MicroVM, `anon_funds_ppv2` for Privacy Pools v2, `anon_funds_zcash` for Zcash Testnet Beta, and `orbio_incognito` for sandboxed Orbio Incognito E2EE) only when you first enable a feature that needs them—showing full clickable GitHub source URLs inline, verifying every archive and sidecar against Cloak's embedded manifest (plus Windows Authenticode in `sidecar_integrity.rs`), and offering single-click **Update All** in **Settings → General** whenever a pack is `.stalePin`.
4. **Automatic Updates (Sparkle 2.8.1):** When **Security Profile** is set to **All modes**, Sparkle checks signed updates silently (displaying a blue dot next to **Updates** in the menu bar popover and inline badges in **Settings → General**). Under **Local only** or **Anon only**, update checks pause automatically so nothing phones out uninvited. When `pq_release_public_key` is enrolled in `app/release.json`, Sparkle enforces dual **EdDSA + ML-DSA-65 (FIPS 204)** pre-download and pre-install verification (`cloak verify-release` supports verifying both signatures).

### Developing Side-by-Side (`Cloak Dev A`–`Z`)

If you build Cloak from source alongside your daily `Cloak.app`, never install an unlabeled `Cloak Dev.app` build. Use single-letter parallel builds:

```bash
./app/build.sh dev A    # Produces Cloak Dev A.app (sh.regents.cloak.dev.a)
```

Copy the signed bundle to `/Applications/Cloak Dev A.app` and remove the build-tree copy (`rm -rf app/build/Cloak\ Dev*.app`) so Spotlight and Launch Services never show duplicate icons. Each letter (`A`–`Z`) keeps its own build isolation while never modifying `/Applications/Cloak.app`.

## Install on Windows (Windows 11 x64)

> **Windows Note:** Windows releases target **Windows 11 (`x64`)** and publish NSIS setup installers (`Regents.Cloak_*_x64-setup.exe`, ~235 MB) and enterprise `.msi` packages (`Regents.Cloak_*_x64_en-US.msi`, ~292 MB) on [regents.sh/cloak/download](/cloak/download), each with a SHA-256 checksum and a `.sig` file that Cloak checks before an in-app update. The Windows betas are not code-signed yet, so Windows asks before running the installer; check the SHA-256 first. Until the first code-signed build, Cloak checks its helper programs against the fingerprints built into the app rather than by Windows signature. Hardware GPU acceleration uses `llama.cpp` over **CUDA** or **Vulkan** (or CPU fallback), secrets seal under **Windows DPAPI** (`Local` user store, zero cloud sync), and Sealed Linux MicroVMs use **Hyper-V** on supported Windows editions.

1. Download the `.exe` or `.msi` installer from [regents.sh/cloak/download](/cloak/download).
2. Verify the download hash in PowerShell before running:

```powershell
Get-FileHash "$HOME\Downloads\Regents.Cloak_*_x64-setup.exe" -Algorithm SHA256
```

3. Compare the output against the matching `SHA256SUMS.txt` on the pinned release tag, run the installer, and verify the Tauri auto-updater (`tauri-plugin-updater`) signature status inside **Settings → General → Updates**.

## Install on Linux (`x64` & `ARM64`)

> **Linux Note:** Official packages support **Ubuntu 24.04+**, **Debian 13**, **Fedora**, and **Arch Linux** across `amd64` (`x86_64`) and `arm64` (`aarch64`). Choose `.deb`, `.rpm`, or portable `.AppImage` from [regents.sh/cloak/download](/cloak/download). Worker isolation combines **Landlock LSM** (`SYS_landlock_create_ruleset`) + **`bubblewrap` (`bwrap`)** network unsharing (`--unshare-net`) rather than macOS `sandbox-exec`, and secrets store in **Freedesktop Secret Service** (`oo7` / GNOME Keyring / KWallet).

```bash
# 1. Verify the downloaded package against SHA256SUMS.txt:
sha256sum -c SHA256SUMS.txt --ignore-missing

# 2. Debian / Ubuntu (.deb):
sudo apt install ./Regents.Cloak_*_amd64.deb

# 3. Fedora / RHEL (.rpm):
sudo dnf install ./Regents.Cloak-*.x86_64.rpm

# 4. Portable AppImage (make executable and run):
chmod +x Regents.Cloak_*_amd64.AppImage
./Regents.Cloak_*_amd64.AppImage
```

On Ubuntu 24.04+ where `kernel.apparmor_restrict_unprivileged_userns=1` is active, install `bubblewrap` from your distro repositories so AppArmor user-namespace profiles permit unprivileged sandboxed workers cleanly; Cloak probes both Landlock ABI and a live `bwrap` check at runtime and surfaces exact capabilities in **Settings → Status & Proofs**.

## Mobile Companions: iOS TestFlight & Android

### iPhone & iPad (`iOS 18+` — Public TestFlight Beta)

> **Mobile Note (iOS & Android):** Regents Mobile is in **Public TestFlight** on iOS (`2.0.0 Build 24`, also used for 50-tester cohort previews) and **Alpha direct download** on Android at [regents.sh/mobile](/mobile). Offline Inkling 2 Mini MLX chat on iPhone requires **8 GB RAM** (iPhone 15 Pro / iPhone 16 or newer) and **13 GB free storage** after downloading the model over Wi-Fi (`Wait for Wi-Fi` enabled by default). Any iOS 18+ iPhone can still run Venice/Boundless cloud chat, Base `USDC` Face ID approvals, and **Cloak Desktop Phone Handoff** over encrypted LAN/Tailscale.

1. Install Apple's [TestFlight app](https://apps.apple.com/app/testflight/id899247664).
2. Open the invite on your iPhone from [regents.sh/mobile](/mobile) and tap **Accept → Install**.
3. Pair with your desktop Cloak app via **Chat → Phone Companion** or **Settings → Remote Hosts → Use on iOS & Android**.

### Android (`Android 11+ ARM64` — Open APK Beta)

> **Mobile Note (Android):** Download the signed `arm64-v8a` APK (`regents-android-*-arm64.apk`) from [regents.sh/cloak/download](/cloak/download), verify its SHA-256 against `SHA256SUMS.txt` (or install via `adb install -r`), and use hardware-backed ECDSA P-256 keys, **LiteRT-LM** offline models (`Qwen 2.5 1.5B` on 6 GB+ or `Gemma 4 E2B` on 8 GB+ RAM), and desktop pairing. See the full [Android Install Guide](/cloak/guides/install-android).

## First-Time Tour & Initial Setup Checklist

When you launch Cloak for the first time, the **Welcome Tour** (`⌘/` to reopen anytime) walks you through four choices that set up every downstream pillar:

1. **Review the combined offline Beta Terms (Optional for Wallets):** Accepting the offline Beta Terms once unlocks optional Private Cloud wallet creation (`Venice`, `Boundless`, `Surplus`, `OpenGradient $OPG`, `zkAPI`) and **Private Funds** without requiring you to deposit money first.
2. **Choose your starting Security Profile (`Connections`):** Pick **`Local only`** (zero internet for models/wallets), **`Anon only`** (`Local` + `zkAPI` over Tor + cover traffic + prompt rewriter), or **`All modes`** (default — unlocks all 13 cloud providers, Private Funds, Taskmarket, and signed auto-updates).
3. **Pick a Local Everyday Model (Optional):** Let Cloak match a model to your exact RAM/VRAM in [Models & Studio](/docs/cloak/local/models) — for example **Qwen 3.5 4B** on 8 GB Macs, **Inkling 2 Mini Fast MLX** on 16–24 GB Macs, **Qwen4-35B-A3B** MoE on 32 GB+ Macs, or **Qwen 3.5 9B / Inkling Ora** on Windows/Linux GPUs — or attach an existing **Ollama** or **LM Studio** server at `$0`.
4. **Optionally connect your coding agents & phone:** Open [Connected Apps & Cloak Incognito](/docs/cloak/apps) for 1-click wiring to Claude Code, Codex, OpenCode, or Hermes 1.0, and check [Quick Controls](/docs/cloak/quick-controls) to bind your global **Quick Bar** and **Radial Command Wheel** shortcuts.

## How Install Ties All Five Pillars Together

Installation creates the single local root that every Cloak subsystem shares: device-only encrypted storage (`0o700` owner-only folders excluded from Spotlight & Time Machine on macOS, DPAPI on Windows, Secret Service / `0o700` dirs on Linux), the Cloak Incognito local listener (`127.0.0.1:8742`), the offline OS speech & neural PII runtimes, and the isolated keychains separating chat keys, NEAR keys, EVM cloud wallets, Zcash seeds, and Privacy Pools notes. Updating or deleting `Cloak.app` never touches your local models, chats, or wallets—only explicitly resetting `Application Support` or OS keychain items removes local custody.

## Use Cases

### Use Case 1: Five-Minute Zero-Account Local Laptop Setup
Install via `brew install --cask regents-ai/tap/regents-cloak`, switch **Connections** to **`Local only`**, and download `Inkling 2 Mini` in **Local → Models**. Disconnect from Wi-Fi on a flight: local chat, voice dictation, and folder RAG work completely offline with zero telemetry.

### Use Case 2: Reproducible Security-Verified Workstation Rollout
On an engineering workstation, download the pinned macOS DMG or Linux `.deb` alongside its `SHA256SUMS.txt`, verify both digests and Apple Developer ID `Team 367G3Z7G3J` (or Linux `bwrap` + Landlock probe in **Settings → Status & Proofs**), symlink `/usr/local/bin/cloak`, and run `cloak verify && cloak crypto-status --json` in an onboarding script.

### Use Case 3: Multi-Device Desktop + iPhone Approval Loop
Install Cloak on your Mac Studio (or Windows GPU desktop) for heavy local `Qwen4-35B-A3B` inference, install **Regents Mobile** via TestFlight on your iPhone, and pair them under **Settings → Remote Hosts → Use on iOS & Android**. You can stream answers from your home desktop over E2EE LAN/Tailscale and sign high-value Taskmarket or Private Funds approvals with Face ID on the go.

## Try combining with…

- [Menu Bar, Quick Bar & Radial Command Wheel](/docs/cloak/quick-controls) — set global hotkeys immediately after install.
- [Models & Studio](/docs/cloak/local/models) — download hardware-matched local LLMs or point Cloak at Ollama / LM Studio.
- [Complete Settings Reference](/docs/cloak/settings) — tour all 10 Rex-style Settings panes and customize themes, ports, and notifications.
- [Wallet Security, Encrypted Backups & Recovery](/docs/cloak/wallets) — back up newly generated keys to an encrypted `.cloakvault` file right after setup.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Docs release target:** `{{cloak_docs_release}}`.
- **Canonical download & verification endpoints:**
  - Web hub & checksums: `https://regents.sh/cloak/download`, `https://regents.sh/cloak/install`, `https://regents.sh/cloak/download/mac`.
  - Release feed: `https://github.com/regents-ai/cloak/releases/download/<tag>/SHA256SUMS.txt` + `checksums.json` (never floating "latest" mutable download URLs).
  - macOS Signing Team ID: `367G3Z7G3J` (Developer ID Application + Apple Notarization + Sparkle 2.8.1 EdDSA, plus `ML-DSA-65` FIPS 204 verification in `cloak verify-release` / `Updates.swift` once `pq_release_public_key` is enrolled).
- **Storage & runtime locations (macOS):**
  - App bundle: `/Applications/Cloak.app` (dev builds: `/Applications/Cloak Dev <Letter>.app`, bundle ID `sh.regents.cloak.dev.<letter>`).
  - CLI symlink target: `/Applications/Cloak.app/Contents/MacOS/cloak`.
  - App data dir: `~/Library/Application Support/Regents Cloak/` (`0o700`, excluded from Spotlight/Time Machine where supported; contains `models/`, `pay/disk.img`, `wallet/`, `taskmarket/`, `rag/`, `control/boot/`).
  - On-demand runtime packs: `vmlx` (Apple MLX), `linux_vm` (`2048 MiB` demand-paged boot / `512 MiB` idle virtio-balloon Sealed Linux MicroVM), `anon_funds_ppv2` (`~91 MB` Apple-notarized `@0xbow/privacy-pools-v2-sdk@1.1.0` worker, `PROD_EXCLUSION_OK`), `orbio_incognito` (Apple-notarized sandboxed zero-network Orbio Incognito E2EE worker), and optional `anon_funds_zcash` (Zcash Testnet Beta).
- **Windows / Linux differences:**
  - Windows (`Tauri v2`): `.exe` (NSIS) / `.msi`, DPAPI secret storage, Hyper-V `amd64` microVM, `tauri-plugin-updater`.
  - Linux (`Tauri v2`): `.deb`, `.rpm`, `.AppImage` (`x64` & `arm64`, `glibc <= 2.39`), `bubblewrap` (`--unshare-net`) + Landlock LSM worker sandbox, Freedesktop Secret Service (`oo7`), `systemd --user` expiry timers.
- **4-state status:** Binary installers are released & active on GitHub Releases; TestFlight is active in Public TestFlight (`2.0.0 Build 24`); Android open APK beta is released (`v3.0.0-beta.6`); external third-party security audit is pending; `ML-DSA-65` Sparkle enforcement awaits `pq_release_public_key` enrollment on release cut.

</details>
