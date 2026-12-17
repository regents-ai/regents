> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

Regents Cloak ships native installers for **macOS** (Apple silicon), **Windows** (`x64`), and **Linux** (`x64` and `ARM64`), plus **iOS** and **Android** mobile companions. Choose your platform on the [download page](/cloak/download). Before opening a file, check its exact name and SHA-256 against the matching [release on GitHub](https://github.com/regents-ai/cloak/releases).

## Published Desktop Support Matrix & Scope Boundaries

Cloak separates **portable 3-OS desktop capabilities** from OS-specific or experimental modules so you know exactly what qualifies on your machine before installing:

- **Mac.** Cloak needs Apple silicon and **macOS 26 or later**. Hosting Darkbloom requires **macOS 27 or later**.
- **Windows:** **Windows 11 (`x86_64`)** — Tauri v2 + WebView2 + DPAPI + Windows Hello + `cloak-win-sandbox` AppContainer.
- **Linux:** **Ubuntu 24.04 LTS / Fedora 41+ (`x86_64`, kernel `>= 6.7` for Landlock ABI v4)** + `bubblewrap` + Freedesktop Secret Service (`oo7`) + Polkit; `.deb`, `.rpm`, and `.AppImage` packages (ARM64 `.deb`/`.rpm` also published).
- **Portable across macOS, Windows, and Linux:** Local GGUF/MLX models, Cloak Incognito (`127.0.0.1:8742`), 3-OS cloud providers (NEAR AI TEE, Phala, Venice, Surplus, OpenGradient, Boundless, Orbio, Chutes Standard HTTPS, Prime, OpenRouter, Engy, DeepInfra, AkashML), Privacy Pools v2 core, and Taskmarket core.
- **Excluded from the 3-OS common support promise today:**
  - *macOS-only:* **`zkAPI` (`Anon only` / Anon Cloud)**, **Darkbloom** host serving (`macOS 27+`), **Malibu Host**, **POIDH**, **IMD**, and full **Antseed** Serve/Colony.
  - *Specialized science & simulated/unvalidated markets:* **Bio / Molecule / BioEmu2-MLX / marimo Notebooks**, simulated **Arkhai SCM**, **Yukon**, and **Pearl** (pending live-key QA).
  - *Testnet / preview rails in Mac `0.11.7 (1636)` Stable & Beta (mainnet compile-locked off):* **PQAI Ethereum** (live `hegota-devnet-0` manifest & offline `EIP-8182` verifier — Mainnet/Base/Sepolia blocked), **SEAL (Sepolia)**, **Tacit & STARFISH V2** (hardened archive verification & live Tor contract/ERC-8810 inspection), and **Zama (Sepolia)** confidential tokens.
  - *Public testnet previews (mainnet compile-locked off) & incomplete financial rails:* **Aztec Private preview (`zk.money`)** (public testnet preview in `0.11.6`; optional `anon_funds_aztec` pack binaries remain excluded from base `Cloak.app` DMG and mainnet is compile-locked off), **PQAI Ethereum** (live `hegota-devnet-0` + offline `EIP-8182`; Mainnet/Base/Sepolia blocked), **SEAL (Sepolia)**, **Tacit & STARFISH V2**, **Zama (Sepolia)**, **CoW / Across** mainnet swaps, **Zcash** mainnet, **RAILGUN** mainnet, **Hardware HID** live I/O, and **`ERC-5564` stealth address receive/sweep** (do **not** send funds to `st:` stealth addresses — scanning and sweeping are not implemented yet).

## Install on macOS (Apple silicon, macOS 26+)

> **Current downloads.** Mac Stable, Beta and Homebrew offer **`0.11.7-1636`**. The [Windows and Linux installers](/cloak/download) remain on **`0.11.5` Beta** (`windows-0.11.5` and `linux-0.11.5`) while their `0.11.6` builds are queued.

**Mac 0.11.7 Stable (build 1636)** updates gallery cards, the Work sidebar and Chat. See the [release notes](/changelog/cloak) for details.

- **Stable or Beta?** Both **Stable** (`appcast.xml`) and **Beta** (`app/beta-appcast.xml`) deliver the same [0.11.7 (1636) disk image](https://github.com/regents-ai/cloak/releases/tag/0.11.7-1636). Keep your current channel. Choose Beta if you want future previews.
- **Update Cloak.** In **All modes** with **Strict Offline Session** off, choose **Cloak → Check for Updates…**. Choose **Install Update** and relaunch.
- **Checks paused or no offer?** Use the [signed Mac disk image](/cloak/download/mac). Copy Cloak to Applications and open it there. You can keep **Local only**, **Anon only**, **Paranoid Mode**, or **Strict Offline Session** enabled.

After restarting, open **Settings → General** and confirm **0.11.7 (1636)**.

### Homebrew

Homebrew installs **0.11.7 (1636)** from `regents-ai/homebrew-tap` (cask version `0.11.7,1636`) and adds `cloak` to your `PATH`.

```bash
brew install --cask regents-ai/tap/regents-cloak
```

### Signed disk image

1. Download [the signed Mac installer](https://github.com/regents-ai/cloak/releases/download/0.11.7-1636/Regents-Cloak-0.11.7-1636.dmg) from the [0.11.7-1636 release](https://github.com/regents-ai/cloak/releases/tag/0.11.7-1636).
2. Before opening the disk image, compare its SHA-256 with [the build 1636 checksums](https://github.com/regents-ai/cloak/releases/download/0.11.7-1636/SHA256SUMS.txt). Gatekeeper should report `Notarized Developer ID`. Stop if the hash or signing team differs.
   - **DMG (`Regents-Cloak-0.11.7-1636.dmg`, `111,793,651` bytes / `107 MB`)** · SHA-256 `1d249355843cce139ecd5bcd0c2f68b0cc440bf6e92e75811a730de39db4d9f3`
   - **Installed app binary (`Cloak.app/Contents/MacOS/RegentsCloak`)** · SHA-256 `66e4f414261676ebecf345f4bcbdf4902f7e2fb171373102b924bd48ed1ba56d`
   - **Apple Code Signature `CDHash`** · `a12ef751e27fc09861aa87623663e899536441e0` (Team ID `367G3Z7G3J`)
   - **Full SHA-256 code directory hash** · `a12ef751e27fc09861aa87623663e899536441e0bc254200134d01e815adb167`
   - **Verified ML-DSA-65 signatures** · [`checksums.json.mldsa65.sig`](https://github.com/regents-ai/cloak/releases/download/0.11.7-1636/checksums.json.mldsa65.sig) and [`SHA256SUMS.txt.mldsa65.sig`](https://github.com/regents-ai/cloak/releases/download/0.11.7-1636/SHA256SUMS.txt.mldsa65.sig). The signing key’s SHA-256 fingerprint is `25dc086765d834f466633fb1e8d4c7560fb441c0cc1d5c32767b4e8d60478858`.

```bash
dmg="$HOME/Downloads/Regents-Cloak-0.11.7-1636.dmg"
shasum -a 256 "$dmg"
codesign --verify --strict --verbose=2 "$dmg"
codesign -dvv "$dmg"
spctl --assess --type open --context context:primary-signature -vv "$dmg"
```

Once the checks pass, open the disk image and drag **Cloak.app** to **Applications**. Check the installed binary’s SHA-256, `CDHash` and team ID against the values above.

```bash
shasum -a 256 "/Applications/Cloak.app/Contents/MacOS/RegentsCloak"
codesign --verify --strict --verbose=2 "/Applications/Cloak.app"
codesign -dvv "/Applications/Cloak.app"
spctl --assess --type execute -vv "/Applications/Cloak.app"
```

3. Launch **Cloak.app** from `/Applications`. The `107 MB` disk image contains the app. Cloak downloads each runtime pack when you first use a feature that needs it and checks the archive against the SHA-256 hash stored in the app. To update installed packs, choose **Settings → General → Runtime Pack Updates → Update All**.
4. **Check for updates** in **Settings → General**. On Mac, **All modes** permits update checks; **Local only**, **Anon only**, and **Strict Offline Session** pause them. Both the Stable and Beta disk images and the apps inside them are signed with Apple Developer ID and notarized, and Sparkle checks the Ed25519 update signature. See [Settings](/docs/cloak/settings) for channel switching and [the verification instructions](/cloak/install) for checksums.

**If Cloak cannot open the control channel.** Mac 0.10.9+ fixes a startup issue with long home folder names. Very long paths can still exceed the macOS limit. If the problem persists, include your build number when reporting it. Keep your home folder path private.

**Choosing when to restart.** **Remind Me Later** defers the offer. If you see **Install on Quit**, the update is already queued. Closing the prompt leaves it queued. Keep Cloak open to delay the restart. **Skip This Version**, when available, cancels that installation; clicking **Check for Updates…** / **Check Now** later clears the skip flag cleanly.

### Mac runtime packs

The four on-demand packs for build 1636 are notarized and signed with ML-DSA-65. Check their hashes in [SHA256SUMS.txt](https://github.com/regents-ai/cloak/releases/download/0.11.7-1636/SHA256SUMS.txt).

- `Cloak-Runtime-linux-vm-7f16b237.tar.gz` (`140,498,718` bytes / `134 MB`) · SHA-256 `7f16b237c24def97d53d4049092bf0bdd442906875836a5e05bc60a9563cc0c0`
- `Cloak-Runtime-vmlx-6dafb14f.tar.gz` (`23,495,079` bytes / `22 MB`) · SHA-256 `6dafb14f8e7598ce24d7e88d0b734ddd2d1c4da0c483bb1dd6815692462c072b`
- `Cloak-Runtime-anon-funds-ppv2-acb831d5.tar.gz` (`95,950,596` bytes / `92 MB`) · SHA-256 `acb831d58d488b15885d5990a9bfd7579ad1e9f9ad2a98f9dd733649263baf15`
- `Cloak-Runtime-orbio-incognito-a60df42b.tar.gz` (`45,804,802` bytes / `44 MB`) · SHA-256 `a60df42ba816c0e7936ac2c094f905ff1b58673abfbcb5f278c451b231ee5054`

**Mac runtime pack updates.** When a pack needs updating, open **Settings → General → Runtime Pack Updates**. Choose **Cancel** during download or verification to keep the previous installation. If a replacement fails, Cloak tries to restore the previous files. Keep any backup folder named in the error. Check your connection and available storage, then choose **Retry**. You can also open **Settings → Status & Proofs → Runtimes** to see the pack size and retry a failed download. Pack downloads are unavailable in **Local only**.

### Choosing a Mac update channel

To try early previews ahead of Stable when the next cycle opens, choose **Beta** under **Settings → General → Update Channel** in **All modes**. Right now both **Stable** and the [Beta feed](https://raw.githubusercontent.com/regents-ai/cloak/main/app/beta-appcast.xml) are synchronized on **[0.11.7 (1636)](https://github.com/regents-ai/cloak/releases/tag/0.11.7-1636)** (`107 MB` Ed25519-signed DMG).

The Sparkle feed lists this full disk image with publication date `Thu, 17 Dec 2026 13:23:51 -0500` and Ed25519 signature `k+AOSyPDhZzKpCsO3BcHX2OzGBVmODjCeMjiRYGu48ufMXWtF4k6CnGmdTsZ5YTnaofO97ArxRjSUUU5S23WDQ==`. Sparkle delivers the full `107 MB` DMG for `0.11.7` (delta patches remain attached on the GitHub release and in `SHA256SUMS.txt` only):

- From build `1634` · `Cloak1636-1634.delta` (`45,115,891` bytes) · SHA-256 `3cc7688f23eefb2323c8fad6d8c6a6474adc5f6570812be67573f53d123fa706`
- From build `1632` · `Cloak1636-1632.delta` (`45,126,764` bytes) · SHA-256 `69eadcc19afda2e84e5fcae91260f35f7bb623ee1346b593d355aab7fd695b0d`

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
  - macOS signing team `367G3Z7G3J` uses Apple Developer ID and notarization. Sparkle verifies the Ed25519 update signature. Both Mac checksum files have verified `ML-DSA-65` signatures.
- **Storage & runtime locations (macOS):**
  - App bundle: `/Applications/Cloak.app` (dev builds: `/Applications/Cloak Dev <Letter>.app`, bundle ID `sh.regents.cloak.dev.<letter>`).
  - CLI symlink target: `/Applications/Cloak.app/Contents/MacOS/cloak`.
  - App data dir: `~/Library/Application Support/Regents Cloak/` (`0o700`, excluded from Spotlight/Time Machine where supported; contains `models/`, `pay/disk.img`, `wallet/`, `taskmarket/`, `rag/`, `control/boot/`).
  - On-demand runtime packs: `vmlx` (Apple MLX), `linux_vm` (`2048 MiB` demand-paged boot / `512 MiB` idle virtio-balloon Sealed Linux MicroVM), `anon_funds_ppv2` (`92 MB` Apple-notarized `@0xbow/privacy-pools-v2-sdk@1.1.0` worker, `PROD_EXCLUSION_OK`), `orbio_incognito` (Apple-notarized sandboxed zero-network Orbio Incognito E2EE worker), and optional `anon_funds_zcash` (Zcash Testnet Beta).
- **Windows / Linux differences:**
  - Windows (`Tauri v2`, Windows 11 `x86_64`): `.exe` (NSIS) / `.msi`, WebView2, DPAPI secret storage, Windows Hello, `cloak-win-sandbox` AppContainer, `tauri-plugin-updater`. (`zkAPI`, `Darkbloom`, and `Malibu Host` are macOS-only.)
  - Linux (`Tauri v2`, Ubuntu 24.04 LTS / Fedora 41+ `x86_64` kernel `>= 6.7` + `ARM64` `.deb`/`.rpm`): `.deb`, `.rpm`, and `x64` `.AppImage`, `bubblewrap` (`--unshare-net`) + Landlock ABI v4 worker sandbox, Freedesktop Secret Service (`oo7`), Polkit. (`zkAPI`, `Darkbloom`, and `Malibu Host` are macOS-only.)
- See the [download page](/cloak/download) for current platform versions and the [Mac release](https://github.com/regents-ai/cloak/releases/tag/0.11.7-1636) for the signed checksum files.

</details>
