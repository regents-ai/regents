> **Updated for Cloak {{cloak_docs_release}} Beta (Mac Stable: 0.10.10)**

**OpenFace, Model Swarm & Pirate Face** (**Local → Models → Model Sharing** and **Local → Swarm** in `0.11.0` Beta) provide a decentralized, SHA-256-verified Hugging Face mirror and peer-to-peer weight distribution client built directly into Regents Cloak—supporting offline catalog snapshots, Tor `.onion` transport, selective quantization downloads, and confined P2P swarms.

> **Platform & P2P honesty (`0.11.0` Beta):**
> - **HTTPS is always the default** across macOS, Windows, and Linux.
> - **macOS (`0.11.0` Beta):** Supports verified HTTPS, **Tor `.onion`** mirror routing, offline snapshot browsing, selective quant pins, **Pirate Face** Spotlight lookup, and the confined sharing helper.
> - **Linux (`linux-0.11.0-beta.1`):** Supports verified HTTPS plus opt-in confined P2P transfers when the packaged helper and **Landlock ABI 4+** (Linux 6.7+) are available.
> - **Windows (`windows-0.11.0-beta.1`):** Verified HTTPS downloads and local inspection are active; **Windows P2P transfers remain off** pending worker qualification.

## What's New in `0.11.0` Beta (Wave B1 & Model Swarm)

1. **Offline Snapshot & Selective Quant Downloads:** Browse a local snapshot of OpenFace and Pirate Face listings completely offline, filter by quantization pattern (downloading only the exact quant files you want rather than full multi-hundred-GB repositories), and carry the exact repository, revision, subset, part, and manifest fingerprints through review and retry. If a listing drifts between inspection and download (`pirateface_catalog_changed`), Cloak halts and requires a fresh review.
2. **Tor `.onion` Transport & Fail-Closed LocalOnly Policy:** Route OpenFace and Pirate Face metadata lookups over Cloak's bundled Tor SOCKS5 socket (`.onion` mirror support included) with SSRF control-plane guards. Offline SHA-256 inspection **never** triggers an automatic remote Pirate Face POST, and **Strict Offline Session** / **Local only** policies block remote control-plane requests fail-closed.
3. **Witness Verification & SHA-256 Pinning:** OpenFace witness signatures are checked against pinned witness keys (`DefaultTrustedWitnessKeys` for `openface.co` and its subdomains only). Custom mirrors use HTTPS only. Every downloaded shard is verified against its expected SHA-256 digest before entering **Verified local bundles**.
4. **Confined Seeding & Ownership Locks:** One Cloak process owns a data folder's transfers via an OS file lock (other processes read the journal only). Downloading leaves seeding **off** by default. Seeding requires an explicit redistribution-rights record captured at install (`model-share/rights/<sha256>.json`), enforces a `1 MiB/s` upload cap, and stops automatically at **24 hours or 10 GiB uploaded**, whichever comes first.

## Step-by-Step: Inspect and Download Safely

1. Open **Local → Models → Model Sharing** (or **Local → Swarm** on `0.11.0` Beta).
2. Keep **Hide pickle files** enabled. Search OpenFace or inspect a **Pirate Face** quant card (or drop a local `.torrent` / magnet link into **Inspect** to review offline without joining any swarm).
3. Review the repository ID, exact revision, file list, license, and SHA-256 digests.
4. Choose **HTTPS** (default on all OSes) or—on supported macOS / Linux Landlock ABI 4+ setups in **All modes**—read **Join Public BitTorrent Swarm?** before choosing **Download via Confined P2P** (public peers and trackers can see your IP address unless routed safely).
5. Wait until **Transfers** reaches **Verified**. On macOS, matching built-in bundles offer **Use for Chat**; otherwise open **Local → Models** to select your verified copy.

## Try combining with…

- [Models & Studio](/docs/cloak/local/models) — pin imported MLX/GGUF files, verify built-in hashes, and run Local Model Studio.
- [Cloak Benchmarks](/docs/cloak/local/benchmarks) — benchmark verified local downloads and publish signed `cloak-bench/1` receipts.
- [Security Profiles & Sandboxing](/docs/cloak/settings/security) — see how `Local only`, `Anon only`, `Strict Offline Session`, and Landlock ABI 4+ govern transfers.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Core modules:** `core/crates/cloak-model-share/src/{openface.rs, pirateface.rs}`, `app/Sources/CloakControl/SwarmClientLogic.swift`, `app/Sources/RegentsCloak/Settings/LlamaPane.swift`.
- **Invariants:** Offline SHA-256 inspect never fires remote Pirate Face POST (`offlineSha256InspectIncludesPirateFace() == false`); catalog drift returns `pirateface_catalog_changed`; selective quant patterns persist across retries; OS file lock prevents concurrent writers; seed sessions require recorded redistribution rights and stop at `24h` / `10 GiB` with `1 MiB/s` cap.
- **Honest status:** Active HTTPS & offline inspection across macOS, Windows, and Linux; confined P2P active on macOS and Linux `0.11.0-beta.1` (Landlock ABI 4+ / Linux 6.7+); Windows P2P remains off; Wave B1 Tor `.onion`, offline snapshot, selective quant, and Pirate Face Spotlight land on `0.11.0` Beta (`origin/beta` `1472bb77`).

</details>
