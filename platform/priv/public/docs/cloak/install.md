> **Updated for Mac {{cloak_docs_release}} Stable**

Regents Cloak ships native installers for **macOS** (Apple silicon), **Windows** (`x64`), and **Linux** (`x64` and `ARM64`), plus **iOS** and **Android** mobile companions. Choose your platform on the [download page](/cloak/download). Before opening a file, check its exact name and SHA-256 against the matching [release on GitHub](https://github.com/regents-ai/cloak/releases).

## Install on macOS (Apple silicon, macOS 26+)

**Mac 0.10.10 Stable (build 919)** is the same signed and notarized app as Beta build 919.

- **On 0.10.8 (774)**, open the Cloak menu and choose **Check for Updates** or **Update Available**. Either channel can receive 919. Choose **Install Update** and relaunch Cloak.
- **On 0.10.9 Beta (878)**, open **Settings → General** and choose **Check Now**. Both channels offer build 919.
- **Already on 919?** Keep your installation. No download is needed.

**No update showing?** Cloak checks for updates in **All modes**. If you use **Local only** or **Anon only**, or previously chose **Skip This Version** for 919, install the signed disk image below.

After restarting, open **Settings → General** and confirm **0.10.10 (919)**. In **All modes**, choose **Stable** for public releases or **Beta** for future previews under **Update Channel**. Switching channels keeps your installed version.

### Homebrew

Homebrew still installs **0.10.8 (774)** and adds `cloak` to your `PATH`. Choose **Check for Updates** in Cloak after installation.

```bash
brew install --cask regents-ai/tap/regents-cloak
```

### Signed disk image

1. Download [the Mac installer](/cloak/download/mac) or open the [signed release on GitHub](https://github.com/regents-ai/cloak/releases/tag/0.10.10-919).
2. Before opening it, compare the SHA-256 with [the build 919 checksums](https://github.com/regents-ai/cloak/releases/download/0.10.10-919/SHA256SUMS.txt). The signing team must be `367G3Z7G3J` and Gatekeeper should report `Notarized Developer ID`.

```bash
dmg="$HOME/Downloads/Regents-Cloak-0.10.10-919.dmg"
shasum -a 256 "$dmg"
codesign --verify --strict --verbose=2 "$dmg"
codesign -dvv "$dmg"
spctl --assess --type open --context context:primary-signature -vv "$dmg"
```

Once the checks pass, open the disk image and drag **Cloak.app** to **Applications**. You can verify the installed app separately.

```bash
codesign --verify --strict --verbose=2 "/Applications/Cloak.app"
codesign -dvv "/Applications/Cloak.app"
spctl --assess --type execute -vv "/Applications/Cloak.app"
```

3. Launch **Cloak.app** from `/Applications`. Cloak ships as a signed ~112 MB installer and downloads **five SHA-256-pinned on-demand runtime packs** (`vmlx` Apple MLX engine, `linux_vm` Sealed Linux MicroVM, `anon_funds_ppv2` for Privacy Pools v2, `anon_funds_zcash` for Zcash Testnet Beta, and `orbio_incognito` for sandboxed Orbio Incognito E2EE) only when you first enable a feature that needs them—showing full clickable GitHub source URLs inline, verifying every archive and sidecar against Cloak's embedded manifest (plus Windows Authenticode in `sidecar_integrity.rs`), and offering single-click **Update All** in **Settings → General** whenever a pack is `.stalePin`.
4. **Check for updates** in **Settings → General**. On Mac, **All modes** permits update checks. **Local only** and **Anon only** pause them. Both the Stable and Beta disk images and the apps inside them are signed with Apple Developer ID and notarized. Sparkle checks the update signature. See [Settings](/docs/cloak/settings) for beta enrollment and [the verification instructions](/cloak/install) for checksums.

**If Cloak cannot open the control channel.** Mac 0.10.9 Beta fixes a startup issue with long home folder names. Very long paths can still exceed the macOS limit. If the problem persists, include your build number when reporting it. Keep your home folder path private.

**Choosing when to restart.** **Remind Me Later** defers the offer. If you see **Install on Quit**, the update is already queued. Closing the prompt leaves it queued. Keep Cloak open to delay the restart. **Skip This Version**, when available, cancels that installation.

**Mac runtime pack updates.** When a pack needs updating, open **Settings → General → Runtime Pack Updates**. Choose **Cancel** during download or verification to keep the previous installation. If a replacement fails, Cloak tries to restore the previous files. Keep any backup folder named in the error. Check your connection and available storage, then choose **Retry**. You can also open **Settings → Status & Proofs → Runtimes** to see the pack size and retry a failed download. Pack downloads are unavailable in **Local only**.

### Developing Side-by-Side (`Cloak Dev A`–`Z`)

If you build Cloak from source alongside your daily `Cloak.app`, never install an unlabeled `Cloak Dev.app` build. Use single-letter parallel builds:

```bash
./app/build.sh dev A    # Produces Cloak Dev A.app (sh.regents.cloak.dev.a)
```

Copy the signed bundle to `/Applications/Cloak Dev A.app` and remove the build-tree copy (`rm -rf app/build/Cloak\ Dev*.app`) so Spotlight and Launch Services never show duplicate icons. Each letter (`A`–`Z`) keeps its own build isolation while never modifying `/Applications/Cloak.app`.

## Install on Windows (Windows 11 x64)

For [Windows 0.10.7 Beta 1](https://github.com/regents-ai/cloak/releases/tag/windows-0.10.7-beta.1), download **Setup** or **MSI** for Windows 11 x64. These installers lack a Windows code signature, so SmartScreen may prompt you. The matching `.sig` files are for the in-app updater.

In PowerShell, run the line for your installer if you saved it in Downloads.

```powershell
Get-FileHash "$HOME\Downloads\Regents.Cloak_0.10.7_x64-setup.exe" -Algorithm SHA256
Get-FileHash "$HOME\Downloads\Regents.Cloak_0.10.7_x64_en-US.msi" -Algorithm SHA256
```

Compare the result with the SHA-256 next to that installer in the linked release’s checksum table. Stop if it differs. Run the matching installer, then open Cloak.

## Install on Linux (`x64` & `ARM64`)

Linux updates are manual. For [Linux 0.10.7 Beta 1](https://github.com/regents-ai/cloak/releases/tag/linux-0.10.7-beta.1), run `uname -m` to identify your processor. Choose **x64** for `x86_64` or **ARM64** for `aarch64`. Download one [Linux package](/cloak/download#platform-linux) and the matching [SHA256SUMS.txt](https://github.com/regents-ai/cloak/releases/download/linux-0.10.7-beta.1/SHA256SUMS.txt) into an empty folder.

From that folder, verify the download. Continue only if the exact file you downloaded reports `OK`.

```bash
sha256sum -c SHA256SUMS.txt --ignore-missing
```

Quit Cloak before upgrading. Use the command for your distribution and processor, then reopen Cloak.

- **Debian 13 or Ubuntu 24.04+ on x64** — `sudo apt install ./Regents.Cloak_0.10.7_amd64.deb`
- **Debian 13 or Ubuntu 24.04+ on ARM64** — `sudo apt install ./Regents.Cloak_0.10.7_arm64.deb`
- **Fedora on x64** — `sudo dnf install ./Regents.Cloak-0.10.7-1.x86_64.rpm`
- **Fedora on ARM64** — `sudo dnf install ./Regents.Cloak-0.10.7-1.aarch64.rpm`

The **portable AppImage** runs on x64 only, including Arch Linux. If you're upgrading, replace the previous AppImage with the verified file. Run these commands in the folder where you keep it.

```bash
chmod +x Regents.Cloak_0.10.7_amd64.AppImage
./Regents.Cloak_0.10.7_amd64.AppImage
```

Linux workers use Landlock and bubblewrap for isolation. Cloak uses Freedesktop Secret Service with GNOME Keyring or KWallet for secrets.

On Ubuntu 24.04+ where `kernel.apparmor_restrict_unprivileged_userns=1` is active, install `bubblewrap` from your distro repositories so AppArmor user-namespace profiles permit unprivileged sandboxed workers cleanly; Cloak probes both Landlock ABI and a live `bwrap` check at runtime and surfaces exact capabilities in **Settings → Status & Proofs**.

## Mobile Companions: iOS TestFlight & Android

### iPhone & iPad (`iOS 18+` — Public TestFlight Beta)

TestFlight shows which build you can install. Check the [iPhone guide](/docs/iphone) before downloading a model. Offline Inkling 2 Mini chat requires at least **8 GB RAM** and **13 GB of free storage**. Cloud chat and desktop pairing are available on compatible iPhones without downloading a model.

1. Install Apple's [TestFlight app](https://apps.apple.com/app/testflight/id899247664).
2. Open the invite on your iPhone from [regents.sh/mobile](/mobile) and tap **Accept → Install**.
3. Pair with your desktop Cloak app via **Chat → Phone Companion** or **Settings → Remote Hosts → Use on iOS & Android**.

### Android (`Android 11+ ARM64` — Open APK Beta)

1. Download the `arm64-v8a` APK and its matching `SHA256SUMS.txt` from [Regents Mobile](/mobile). Both files are also available for [beta 6 on GitHub](https://github.com/regents-ai/android/releases/tag/v3.0.0-beta.6).
2. Compare the APK’s SHA-256 with the entry for that exact filename. If they differ, discard that download. See the [Android install guide](/cloak/guides/install-android) for installation and updates.
3. For a phone with 4–6 GB of RAM, start with Qwen 2.5 1.5B. On phones with 8 GB or more, try Gemma 4 E2B. Check available memory in the app before loading a model.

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
  - Linux (`Tauri v2`): `.deb` and `.rpm` (`x64` and `ARM64`), AppImage (`x64` only), `bubblewrap` (`--unshare-net`) + Landlock LSM worker sandbox, Freedesktop Secret Service (`oo7`), `systemd --user` expiry timers.
- See the [download page](/cloak/download) for current platform versions. The public Mac release uses Apple Developer ID, notarization and Sparkle. The optional ML-DSA-65 checksum signature is inactive.

</details>
