> **Updated for Cloak {{cloak_docs_release}} (Mac Beta · 0.11.1 Mac Stable & Win/Linux Beta)**

**OpenFace, Model Swarm & Pirate Face** (**Local → Models → Model Sharing** and **Local → Swarm** in `0.11.0` Beta) provide a decentralized, SHA-256-verified Hugging Face mirror and peer-to-peer weight distribution client built directly into Regents Cloak—supporting offline catalog snapshots, Tor `.onion` transport, selective quantization downloads, and confined P2P swarms.

> **Platform & P2P honesty (`0.11.1`):**
> - **HTTPS is always the default** across macOS, Windows, and Linux (blocked immediately under **Local only**, which enforces strict zero external egress across all model/voice/Swarm downloads).
> - **macOS (`0.11.1` Stable):** Supports verified HTTPS, **Tor `.onion`** mirror routing, offline snapshot browsing, selective quant pins, **Pirate Face** Spotlight lookup, and the confined sharing helper.
> - **Linux (`linux-0.11.1` Beta):** Supports verified HTTPS plus opt-in confined P2P transfers when the packaged helper and **Landlock ABI 4+** (Linux 6.7+) are available.
> - **Windows (`windows-0.11.1` Beta):** Verified HTTPS downloads, offline snapshots, HF cache export, cross-seed scanning, and local inspection are active; **Windows P2P transfers remain off** pending AppContainer worker isolation.

## Top Stories (Human + Agent)

1. **Find and verify open AI models privately (`Local → Swarm`):** Click **Sync Snapshot** once (directly from `openface.co`, regional `us`/`nl`/`se` mirrors with automatic `403`/`451` failover, or over Cloak Tor via OpenFace's EU `.onion` mirror), verify every entry's Ed25519 v2 witness signature locally, and switch to **Local Snapshot** so every search runs 100% offline with zero query leaks. Every card displays curated **Official Org** badges (75-org allowlist), **typosquat warnings** (`Caution: Looks like <Org>` catching homoglyphs and `-official` lookalikes), and **Hide pickle & Python code** enabled by default. Pick a single hardware-matched quantization (`Fits Mac` / `Exceeds RAM`), download over verified **HTTPS** (works Day 1 even at `0 P2P`) or opt-in confined **P2P**, then click **Export to HF Cache** to copy-on-write clone verified weights into `~/.cache/huggingface/hub` (`clonefile` on macOS APFS, `FICLONE` on Linux) at zero extra physical disk space for `vllm`, `transformers`, `mlx`, or local coding agents.
2. **Rescue endangered models from weights already on disk:** Expand **Cross-Seed Local Weights** to scan opt-in AI folders (Hugging Face Hub, Ollama blobs, LM Studio, llama.cpp, ComfyUI, ModelScope, or an external drive—never auto-scanning `~/Documents` or `~/Downloads`, zero network traffic). Cloak matches files offline by exact size and SHA-256 with a 1 MiB shared-tokenizer anchor guard so identical `tokenizer.json` files never false-match, then clicks **Stage CoW Copy** to create isolated copy-on-write clones (automatically refusing non-permissive licenses). Seeding stays **off by default** until you explicitly confirm **Seed (1 MiB/s)** to help an **Endangered (<3)** model or live **Pirate Face Spotlight** drive—capped at 1 MiB/s, 24 hours, or 10 GiB per session.
3. **Verify any weight file offline before you or an agent loads it:** Paste any local `.torrent` path, `magnet:` link, or 64-character SHA-256 hash into **Offline Inspect** and click **Inspect** with zero network traffic. Cloak parses v1 and BEP-52 hybrid v1+v2 torrents locally, flags pickle files, checks hashes against your local verified snapshot, and offers an explicit **Search Pirate Face Online** button only when you choose (honoring Tor and security profiles: **Offline Session** and **Local only** enforce zero external egress and block all network transfers/downloads; **Anon only** routes catalog lookups strictly via `socks5h://` Tor and blocks clearnet/P2P; **All modes** permits verified HTTPS and opt-in confined P2P, never routed over Tor).

> **Current transport scope:** Cloak verifies and packs canonical BEP-52 hybrid v1+v2 metainfo (`infohash_v1`, `infohash_v2`) while running BitTorrent v1 wire transfers via `librqbit 9.1.0`. Serverless BEP-44 DHT catalog pointers are not yet implemented.

## What's New in `0.11.0` Beta (Wave B1 & Model Swarm)

1. **Offline Snapshot & Selective Quant Downloads:** Browse a local snapshot of OpenFace and Pirate Face listings completely offline, filter by quantization pattern (downloading only the exact quant files you want rather than full multi-hundred-GB repositories), and carry the exact repository, revision, subset, part, and manifest fingerprints through review and retry. If a listing drifts between inspection and download (`pirateface_catalog_changed`), Cloak halts and requires a fresh review.
2. **Tor `.onion` Transport & Strict Local-Only Policy:** Route OpenFace and Pirate Face metadata lookups over Cloak's bundled Tor SOCKS5 socket (`.onion` mirror support included) with SSRF control-plane guards. Offline SHA-256 inspection **never** triggers an automatic remote Pirate Face POST, and **Strict Offline Session** / **Local only** policies block remote control-plane requests before they leave your device.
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

- **Core modules:** `core/crates/cloak-model-share/src/{openface.rs, pirateface.rs, orgs.rs, snapshot.rs, storage_interop.rs, runtime.rs}`, `app/Sources/CloakControl/SwarmClientLogic.swift`, `app/Sources/RegentsCloak/Settings/LlamaPane.swift`, `windows/src/views/LocalModelsView.tsx`.
- **Invariants:** Offline SHA-256 inspect never fires remote Pirate Face POST (`offlineSha256InspectIncludesPirateFace() == false`); catalog drift returns `pirateface_catalog_changed`; isolated CoW exports (`CLONE_NOFOLLOW` on APFS, `FICLONE` on Linux, atomic copy fallback) use independent inodes so mutating external caches cannot corrupt Cloak bundles; selective quant patterns persist across retries; OS file lock prevents concurrent writers; seed sessions require recorded redistribution rights and stop at `24h` / `10 GiB` with `1 MiB/s` cap.
- **Honest status:** Active offline Ed25519 snapshots, Tor `.onion` failover, Pirate Face Spotlight, selective quant HTTPS WebSeed, HF Cache CoW export, and Cross-Seed Local Weights across macOS (`0.11.0-1188` Beta), Linux, and Windows (`origin/main`); confined P2P active on macOS (Seatbelt SBPL) and Linux (Landlock ABI 4+ / Linux 6.7+); Windows P2P stays disabled pending AppContainer IPC; BEP-44 DHT catalog pointers not yet implemented.

</details>
