> **Cloak 0.11.x guide** · [Mac {{cloak_docs_release}}](/docs/cloak#mac-beta)

Regents Cloak ships native installers for **macOS** (Apple silicon), **Windows** (`x64`), and **Linux** (`x64` and `ARM64`), plus **iOS** and **Android** mobile companions. Choose your platform on the [download page](/cloak/download). Before opening a file, check its exact name and SHA-256 against the matching [release on GitHub](https://github.com/regents-ai/cloak/releases).

## Mac beta

**{{cloak_docs_release}} (2787)** runs on Apple silicon with macOS 15 or later. Finish active tasks and back up your data. [Back up each wallet](/docs/cloak/wallets) separately. A chat backup cannot restore wallet keys.

**Voice help** · If live transcription shows only a dot, click the wave in the menu bar to stop listening. Then type in **Quill → Chat**. [Troubleshoot Voice](/docs/cloak/local/voice-notes)

**From beta 9 (2779), beta 8 (2729), or betas 3 through 7 with the default profile**

1. Choose **Cloak → Check for Updates**. Keep **Beta** selected.
2. Choose **Download**. Open **Checksum Verified** to compare the installer with GitHub.
3. Choose **Install and Restart**. After Cloak reopens, look for **0.12.0-beta.10 (2787)** in Updates.

Cloak replaces the app in place. If verification fails, keep your current copy. Retry the download or use the manual steps below.

**Using a separate profile?** If you start the update on beta 8 or 9, use **Install and Restart** to reopen the same profile. On beta 7 and earlier, the updater can reopen the default profile. Quit Cloak, install the verified disk image below and reopen your separate profile with the same profile option you used before.

**From beta 2 (2623) or beta 1 (2581)**

1. Open **Settings → Updates**. Choose **Beta** and click **Check Now**.
2. Select **Download & Verify**. Wait for **Update verified**, then open the verified installer.
3. Quit Cloak. Drag the new copy to **Applications**, choose **Replace**, then open Cloak from **Applications**.
4. Check for **0.12.0-beta.10 (2787)** in Updates. Your existing beta profile stays in place.

**Manual download** · [Get the Mac beta](https://github.com/regents-ai/cloak/releases/tag/0.12.0-beta.10-2787). To check a copy in Downloads, run this command in Terminal and compare all 64 characters with the matching filename in [SHA256SUMS.txt](https://github.com/regents-ai/cloak/releases/download/0.12.0-beta.10-2787/SHA256SUMS.txt).

```sh
shasum -a 256 ~/Downloads/Regents-Cloak-0.12.0-beta.10-2787.dmg
```

**From 0.11.x** · In **Settings → General → Update Channel**, choose **Beta**, then **Check for Updates**. The **Current Stable** line still shows the stable release.

After upgrading, open **Local → Offline Packs → Backup & Restore → Chats from Cloak 0.11.x**. Leave **Source folder** blank for the default location and choose **Import chats**. Reopen a conversation to check the copy. Keep your originals. Use **Backup & Restore** for encrypted history and saved connections. Restored connections start paused. Review each app’s permissions and spending limit before resuming it.

The rest of this guide describes 0.11.x.

## Published Desktop Support Matrix & Scope Boundaries

Cloak separates **portable 3-OS desktop capabilities** from OS-specific or experimental modules so you know exactly what qualifies on your machine before installing:

- **Mac.** Cloak needs Apple silicon and **macOS 26 or later**. Hosting Darkbloom requires **macOS 27 or later**.
- **Windows:** **Windows 11 (`x86_64`)** — Tauri v2 + WebView2 + DPAPI + Windows Hello + `cloak-win-sandbox` AppContainer.
- **Linux:** **Ubuntu 24.04 LTS / Fedora 41+ (`x86_64`, kernel `>= 6.7` for Landlock ABI v4)** + `bubblewrap` + Freedesktop Secret Service (`oo7`) + Polkit; `.deb`, `.rpm`, and `.AppImage` packages (ARM64 `.deb`/`.rpm` also published).
- **Portable across macOS, Windows, and Linux:** Local GGUF/MLX models, Cloak Incognito (`127.0.0.1:8742`), 3-OS cloud providers (NEAR AI TEE, Phala, Venice, Surplus, OpenGradient, Boundless, Orbio, Chutes Standard HTTPS, Prime, OpenRouter, Engy, DeepInfra, AkashML), Privacy Pools v2 core, and Taskmarket core.
- **Excluded from the 3-OS common support promise today:**
  - *macOS-only:* **`zkAPI` (`Anon only` / Anon Cloud)**, **Darkbloom** host serving (`macOS 27+`), **Malibu Host**, **POIDH**, **IMD**, and full **Antseed** Serve/Colony.
  - *Specialized science & simulated/unvalidated markets:* **Bio / Molecule / BioEmu2-MLX / marimo Notebooks**, simulated **Arkhai SCM**, **Yukon**, and **Pearl** (pending live-key QA).
  - *Testnet / preview rails in Mac `0.11.5 (1517)` Stable & Beta (mainnet compile-locked off):* **PQAI Ethereum** (live `hegota-devnet-0` manifest & offline `EIP-8182` verifier — Mainnet/Base/Sepolia blocked), **SEAL (Sepolia)**, **Tacit & STARFISH V2** (hardened archive verification & live Tor contract/ERC-8810 inspection), and **Zama (Sepolia)** confidential tokens.
  - *Public testnet previews (mainnet compile-locked off) & incomplete financial rails:* **Aztec Private preview (`zk.money`)** (public testnet preview in `0.11.5`; optional `anon_funds_aztec` pack binaries remain excluded from base `Cloak.app` DMG and mainnet is compile-locked off), **PQAI Ethereum** (live `hegota-devnet-0` + offline `EIP-8182`; Mainnet/Base/Sepolia blocked), **SEAL (Sepolia)**, **Tacit & STARFISH V2**, **Zama (Sepolia)**, **CoW / Across** mainnet swaps, **Zcash** mainnet, **RAILGUN** mainnet, **Hardware HID** live I/O, and **`ERC-5564` stealth address receive/sweep** (do **not** send funds to `st:` stealth addresses — scanning and sweeping are not implemented yet).

## Install on macOS (Apple silicon, macOS 26+)

For a new installation, [choose a Mac download](/cloak/download/mac). A local model and its runtime are separate downloads. Install them before going offline.

For an existing installation, choose **Cloak → Check for Updates** in **All modes** with **Strict Offline Session** off. If checks are paused, use a signed disk image and verify it below. After restarting, compare the version in **Settings → General** with the release you chose.

### Homebrew

Homebrew installs the app and adds `cloak` to your command path.

```bash
brew install --cask regents-ai/tap/regents-cloak
```

### Signed disk image

Download the image and `SHA256SUMS.txt` from the **same [GitHub release](https://github.com/regents-ai/cloak/releases)**. Compare the hash for your exact filename before opening the disk image. If it differs, stop.

**Example for build 1710 only.** These values match [0.11.10-1710](https://github.com/regents-ai/cloak/releases/tag/0.11.10-1710) and its [checksums](https://github.com/regents-ai/cloak/releases/download/0.11.10-1710/SHA256SUMS.txt). For any other build, use its own filename and published values.

   - **DMG (`Regents-Cloak-0.11.10-1710.dmg`, `121,201,139` bytes / `116 MB`):** SHA-256 `2e619cce045bb2f015ebca64e49c60d53950bdb63c69ff78d53d6a5d385d254f`
   - **Installed app binary (`Cloak.app/Contents/MacOS/RegentsCloak`):** SHA-256 `513e0555db777664c98fa5ed6729ae7d178096f9de920f1e280f60f42e5a75e2`
   - **Apple Code Signature `CDHash`:** `347c5229d9e7bebd2fefa0c09f2e12dd6ba5a5f6` (`Team ID 367G3Z7G3J`; ML-DSA-65 signed checksum sidecars `checksums.json.mldsa65.sig` and `SHA256SUMS.txt.mldsa65.sig` included)
   - **Four notarized runtime packs:** `Cloak-Runtime-linux-vm-855ff5c7.tar.gz`, `Cloak-Runtime-vmlx-b0acd87c.tar.gz`, `Cloak-Runtime-anon-funds-ppv2-83452498.tar.gz`, `Cloak-Runtime-orbio-incognito-9299ff77.tar.gz`

```bash
dmg="$HOME/Downloads/Regents-Cloak-0.11.10-1710.dmg"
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

Launch **Cloak.app** from `/Applications`. For a first check, [try a local document review](/docs/cloak).

**If Cloak cannot open the control channel.** Mac 0.10.9+ fixes a startup issue with long home folder names. Very long paths can still exceed the macOS limit. If the problem persists, include your build number when reporting it. Keep your home folder path private.

**Choosing when to restart.** **Remind Me Later** defers the offer. If you see **Install on Quit**, the update is already queued. Closing the prompt leaves it queued. Keep Cloak open to delay the restart. **Skip This Version**, when available, cancels that installation; clicking **Check for Updates…** / **Check Now** later clears the skip flag cleanly.

**Mac runtime pack updates.** When a pack needs updating, open **Settings → General → Runtime Pack Updates**. Choose **Cancel** during download or verification to keep the previous installation. If a replacement fails, Cloak tries to restore the previous files. Keep any backup folder named in the error. Check your connection and available storage, then choose **Retry**. You can also open **Settings → Status & Proofs → Runtimes** to see the pack size and retry a failed download. Pack downloads are unavailable in **Local only**.

### Choosing a Mac update channel

In **Settings → General → Update Channel**, pick **Stable** for public releases or **Beta** for previews. Check the version and release notes for that channel before installing.

### Developing Side-by-Side (`Cloak Dev A`–`Z`)

If you build Cloak from source alongside your daily `Cloak.app`, never install an unlabeled `Cloak Dev.app` build. Use single-letter parallel builds:

```bash
./app/build.sh dev A    # Produces Cloak Dev A.app (sh.regents.cloak.dev.a)
```

Copy the signed bundle to `/Applications/Cloak Dev A.app` and remove the build-tree copy (`rm -rf app/build/Cloak\ Dev*.app`) so Spotlight and Launch Services never show duplicate icons. Each letter (`A`–`Z`) keeps its own build isolation while never modifying `/Applications/Cloak.app`.

## Install on Windows (Windows 11 x64)

For [Windows 0.11.5 Beta (`windows-0.11.5`)](https://github.com/regents-ai/cloak/releases/tag/windows-0.11.5), download **Setup** (`219 MB`) or **MSI** (`269 MB`) for native **Windows 11 / 10 x64** (`x86_64`; running the x64 build under Prism emulation on Windows ARM64 is not yet supported). These installers lack a Windows Authenticode code signature, so SmartScreen may prompt you. The matching Tauri minisign `.sig` files sign in-app updates via [windows/beta-update.json](https://raw.githubusercontent.com/regents-ai/cloak/main/windows/beta-update.json), and [SHA256SUMS.txt](https://github.com/regents-ai/cloak/releases/download/windows-0.11.5/SHA256SUMS.txt) publishes both checksums.

In PowerShell, run the line for your installer if you saved it in Downloads:

```powershell
Get-FileHash "$HOME\Downloads\Regents.Cloak_0.11.5_x64-setup.exe" -Algorithm SHA256
Get-FileHash "$HOME\Downloads\Regents.Cloak_0.11.5_x64_en-US.msi" -Algorithm SHA256
```

Expected SHA-256 digests:

- `Regents.Cloak_0.11.5_x64-setup.exe` (`229,517,933` bytes / `219 MB`): `6c53bceb99fd6ec62b50e13208c4acd8e797724f64902771d314fa3f70b6fa24`
- `Regents.Cloak_0.11.5_x64_en-US.msi` (`282,537,984` bytes / `269 MB`): `8e6ef5b4ff2e73c31cf88b22138ba7cb3d34aae78bd0352307cf9a1d2e3a1ab2`

Compare the result with the SHA-256 above and in the linked release’s checksum table. Stop if it differs. Run the matching installer, then open Cloak.

## Install on Linux (`x64` & `ARM64`)

Linux updates are manual. For [Linux 0.11.5 Beta (`linux-0.11.5`, Vulkan `llama.cpp`)](https://github.com/regents-ai/cloak/releases/tag/linux-0.11.5), run `uname -m` to identify your processor. Choose **x64** for `x86_64` or **ARM64** for `aarch64`. Download one [Linux package](/cloak/download#platform-linux) and the matching [SHA256SUMS.txt](https://github.com/regents-ai/cloak/releases/download/linux-0.11.5/SHA256SUMS.txt) into an empty folder.

From that folder, verify the download. Continue only if the exact file you downloaded reports `OK`.

```bash
sha256sum -c SHA256SUMS.txt --ignore-missing
```

Quit Cloak before upgrading. Use the command for your distribution and processor, then reopen Cloak:

- **Debian 13 or Ubuntu 24.04+ on x64 (`118 MB`, `123,345,640` B)** — `sudo apt install ./Regents.Cloak_0.11.5_amd64.deb` (SHA-256 `aaafdf9c6eda1d520d0110d8dbc7683045bd99ba65ae57b0ecdca4c2968272ae`)
- **Debian 13 or Ubuntu 24.04+ on ARM64 (`109 MB`, `114,246,770` B)** — `sudo apt install ./Regents.Cloak_0.11.5_arm64.deb` (SHA-256 `6913e0019c61ca541934800abcf163c25ac08e03778c7207d715bc9adb54c372`)
- **Fedora on x64 (`118 MB`, `123,321,787` B)** — `sudo dnf install ./Regents.Cloak-0.11.5-1.x86_64.rpm` (SHA-256 `5e5c5fe55a824235b09511c1ea31b8a0d878255d0fec451af21cd7409fc66e48`)
- **Fedora on ARM64 (`109 MB`, `114,241,096` B)** — `sudo dnf install ./Regents.Cloak-0.11.5-1.aarch64.rpm` (SHA-256 `b32faa13b087a5f0423cec394e496d5a4efd59aa6d5daf2cf910cd2d102abbe6`)

The **portable AppImage (`168 MB`, `176,568,824` B, SHA-256 `4d2648f9d5d8c9872a5b42ddf3bedc8aefaad7409e58d06ae244b4e8bd131437`)** runs on x64 only, including Arch Linux. Keep the previous AppImage until the new one opens. Quit Cloak and run these commands from the folder containing the verified download. If your browser renamed the file, use its exact name in both commands.

```bash
chmod +x Regents.Cloak_0.11.5_amd64.AppImage
./Regents.Cloak_0.11.5_amd64.AppImage
```

If the new file fails to open, reopen the previous copy.

Linux workers use Landlock and bubblewrap for isolation; opt-in confined P2P model sharing requires the sharing helper and **Landlock ABI 4+** (Linux 6.7+). Cloak uses Freedesktop Secret Service with GNOME Keyring or KWallet for secrets.

On Ubuntu 24.04+ where `kernel.apparmor_restrict_unprivileged_userns=1` is active, install `bubblewrap` from your distro repositories so AppArmor user-namespace profiles permit unprivileged sandboxed workers cleanly; Cloak probes both Landlock ABI and a live `bwrap` check at runtime and surfaces exact capabilities in **Settings → Status & Proofs**.

## Mobile Companions: iOS TestFlight & Android

On [Regents Mobile](/mobile#ios-testflight-invite), you can keep larger text turned on. Below the download buttons, choose **APK SHA-256** to find the checksum. For the next TestFlight wave, enter your Apple ID email and choose **Request Invite**.

### iPhone & iPad (`iOS 18+` — Public TestFlight Beta)

TestFlight shows which build you can install. Check the [iPhone guide](/docs/iphone) before downloading a model. Offline Inkling 2 Mini chat requires at least **8 GB RAM** and **13 GB of free storage**. Cloud chat and desktop pairing are available on compatible iPhones without downloading a model.

1. Install Apple's [TestFlight app](https://apps.apple.com/app/testflight/id899247664).
2. Open the invite on your iPhone from [regents.sh/mobile](/mobile) and tap **Accept → Install**.
3. Pair with your desktop Cloak app via **Chat → Phone Companion** or **Settings → Remote Hosts → Use on iOS & Android**.

### Android (`Android 11+ ARM64` — Open APK Beta)

1. Download `regents-android-v3.0.0-beta.9-arm64.apk` from [Regents Mobile](/mobile). This beta is a direct download. Public Google Play availability is unconfirmed.
2. Check the APK’s SHA-256 against `cf1a6dfb62e2e8311a6d03d9f2edbc40faecb9c9392e43d4b29fb0e5f4823e3b` in the [beta 9 release notes](https://github.com/regents-ai/android/releases/tag/v3.0.0-beta.9). If it differs, discard the file and download it again. See the [Android install guide](/cloak/guides/install-android) for verification commands and updates.
3. For a phone with 4–6 GB of RAM, start with Qwen 2.5 1.5B. On phones with 8 GB or more, try Gemma 4 E2B. Check available memory in the app before loading a model.

## First-Time Tour & Initial Setup Checklist

When you launch Cloak for the first time, the **Welcome Tour** (`⌘/` to reopen anytime) walks you through four choices that set up every downstream pillar:

1. **Review the combined offline Beta Terms (Optional for Wallets):** Accepting the offline Beta Terms once unlocks optional Private Cloud wallet creation (`Venice`, `Boundless`, `Surplus`, `OpenGradient $OPG`, `zkAPI`) and **Private Funds** without requiring you to deposit money first.
2. **Choose your starting Security Profile (`Connections`):** Pick **`Local only`** (zero internet for models/wallets), **`Anon only`** (*macOS-only today:* `Local` + `zkAPI` over Tor + cover traffic + prompt rewriter), or **`All modes`** (default — unlocks cross-OS cloud providers, Private Funds, Taskmarket, and signed auto-updates).
3. **Pick a Local Everyday Model (Optional):** Let Cloak match a model to your exact RAM/VRAM in [Models & Studio](/docs/cloak/local/models) — for example **Qwen 3.5 4B** on 8 GB Macs, **Inkling 2 Mini Fast MLX** on 16–24 GB Macs, **Qwen4-35B-A3B** MoE on 32 GB+ Macs, or **Qwen 3.5 9B / Inkling Ora** on Windows/Linux GPUs — or attach an existing **Ollama** or **LM Studio** server at `$0`.
4. **Optionally connect your coding agents & phone:** Open [Connected Apps & Cloak Incognito](/docs/cloak/apps) for 1-click wiring to Claude Code, Codex, OpenCode, or Hermes 1.0, and check [Quick Controls](/docs/cloak/quick-controls) to bind your global **Quick Bar** and **Radial Command Wheel** shortcuts.

## Use Cases

### Use Case 1: Prepare for offline work

Install the app, then choose a model in [Local → Models](/docs/cloak/local/models). Finish downloading the model and any runtime it requires. Select **Local only** and try the [example agreement](/docs/cloak). Confirm you can get an answer without a connection before you travel.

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

- **Desktop preview:** `{{cloak_docs_release}}`.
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
  - Windows (`Tauri v2`, Windows 11 `x86_64`): `.exe` (NSIS) / `.msi`, WebView2, DPAPI secret storage, Windows Hello, `cloak-win-sandbox` AppContainer, `tauri-plugin-updater`. (`zkAPI`, `Darkbloom`, and `Malibu Host` are macOS-only.)
  - Linux (`Tauri v2`, Ubuntu 24.04 LTS / Fedora 41+ `x86_64` kernel `>= 6.7` + `ARM64` `.deb`/`.rpm`): `.deb`, `.rpm`, and `x64` `.AppImage`, `bubblewrap` (`--unshare-net`) + Landlock ABI v4 worker sandbox, Freedesktop Secret Service (`oo7`), Polkit. (`zkAPI`, `Darkbloom`, and `Malibu Host` are macOS-only.)
- See the [download page](/cloak/download) for current platform versions. The public Mac release uses Apple Developer ID, notarization and Sparkle. The optional ML-DSA-65 checksum signature is inactive.

</details>
