> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

**OpenFace 10x Hub, Model Swarm & Pirate Face** (**Local → Swarm** and **Local → Models → Model Sharing** in Cloak `0.11.5` Stable) provide a decentralized, SHA-256-verified Hugging Face mirror and peer-to-peer weight distribution hub (`ModelSwarmHub`) built directly into Regents Cloak—supporting SQLite FTS5 instant offline catalog search, FastFetch, serverless mirrors, Tor `.onion` transport, selective quantization downloads, Copy-on-Write storage deduplication & Hugging Face cache export, 6 local-only `cloak_swarm_*` MCP tools, and confined P2P swarms.

> **Platform & P2P honesty (`0.11.5` 3-OS Parity):**
> - **HTTPS is always the default** across macOS, Windows, and Linux (blocked immediately under **Local only**, which enforces strict zero external egress across all model/voice/Swarm downloads).
> - **macOS (`0.11.5` Stable):** Supports verified HTTPS, **Tor `.onion`** mirror routing, offline snapshot browsing, selective quant pins, **Pirate Face** Spotlight lookup, `0.0px` narrow-pane responsive layout (`320px`), and the confined sharing helper.
> - **Linux (`linux-0.11.5` Beta):** Supports verified HTTPS plus opt-in confined P2P transfers when the packaged helper and **Landlock ABI 4+** (Linux 6.7+) are available.
> - **Windows (`windows-0.11.5` Beta):** Verified HTTPS downloads, offline snapshots, HF cache export, cross-seed scanning, and local inspection are active; **Windows P2P transfers remain off** pending AppContainer worker isolation.

## Top Stories (Human + Agent)

1. **Find and verify open AI models privately (`Local → Swarm`):** Click **Sync Snapshot** once (directly from `openface.co`, regional `us`/`nl`/`se` mirrors with automatic `403`/`451` failover, or over Cloak Tor via OpenFace's EU `.onion` mirror), verify every entry's Ed25519 v2 witness signature locally, and switch to **Local Snapshot** so every search runs 100% offline with zero query leaks. Every card displays curated **Official Org** badges (75-org allowlist), **typosquat warnings** (`Caution: Looks like <Org>` catching homoglyphs and `-official` lookalikes), and **Hide pickle & Python code** enabled by default. Pick a single hardware-matched quantization (`Fits Mac` / `Exceeds RAM`), download over verified **HTTPS** (works Day 1 even at `0 P2P`) or opt-in confined **P2P**, then click **Export to HF Cache** to copy-on-write clone verified weights into `~/.cache/huggingface/hub` (`clonefile` on macOS APFS, `FICLONE` on Linux) at zero extra physical disk space for `vllm`, `transformers`, `mlx`, or local coding agents.
2. **Rescue endangered models from weights already on disk:** Expand **Cross-Seed Local Weights** to scan opt-in AI folders (Hugging Face Hub, Ollama blobs, LM Studio, llama.cpp, ComfyUI, ModelScope, or an external drive—never auto-scanning `~/Documents` or `~/Downloads`, zero network traffic). Cloak matches files offline by exact size and SHA-256 with a 1 MiB shared-tokenizer anchor guard so identical `tokenizer.json` files never false-match, then clicks **Stage CoW Copy** to create isolated copy-on-write clones (automatically refusing non-permissive licenses). Seeding stays **off by default** until you explicitly confirm **Seed (1 MiB/s)** to help an **Endangered (<3)** model or live **Pirate Face Spotlight** drive—capped at 1 MiB/s, 24 hours, or 10 GiB per session.
3. **Verify any weight file offline before you or an agent loads it:** Paste any local `.torrent` path, `magnet:` link, or 64-character SHA-256 hash into **Offline Inspect** and click **Inspect** with zero network traffic. Cloak parses v1 and BEP-52 hybrid v1+v2 torrents locally, flags pickle files, checks hashes against your local verified snapshot, and offers an explicit **Search Pirate Face Online** button only when you choose (honoring Tor and security profiles: **Offline Session** and **Local only** enforce zero external egress and block all network transfers/downloads; **Anon only** routes catalog lookups strictly via `socks5h://` Tor and blocks clearnet/P2P; **All modes** permits verified HTTPS and opt-in confined P2P, never routed over Tor).

> **Current transport scope:** Cloak verifies and packs canonical BEP-52 hybrid v1+v2 metainfo (`infohash_v1`, `infohash_v2`) while running BitTorrent v1 wire transfers via `librqbit 9.1.0`. Serverless BEP-44 DHT catalog pointers are not yet implemented.

## Key Features in `OpenFace 10x Hub` (`0.11.5` Stable)

1. **Dedicated `ModelSwarmHub` with SQLite FTS5 Search, FastFetch & Serverless Mirrors:** Instant full-text catalog search over verified local snapshots (`SQLite FTS5`), accelerated **FastFetch** HTTPS transfers, and resilient serverless mirror failover with automatic `403`/`451` and Tor `.onion` routing.
2. **Copy-on-Write Deduplication & Hugging Face Cache Export:** Reuse verified local weight files across Hugging Face Hub, Ollama, LM Studio, llama.cpp, ComfyUI, and ModelScope via isolated CoW clones (`clonefile` on APFS, `FICLONE` on Linux) without duplicating disk space or letting external caches mutate Cloak's verified bundles.
3. **Six Local-Only `cloak_swarm_*` MCP Tools:** Connected coding agents can query and stage models through Personal Agent Home without widening permissions: `cloak_swarm_search`, `cloak_swarm_status`, `cloak_swarm_inspect_sha256`, `cloak_swarm_dedupe_scan`, `cloak_swarm_propose_download`, and `cloak_swarm_export_hf_cache`.
4. **Offline Snapshot, Selective Quant Downloads, Witness Verification & Confined Seeding:** Browse verified snapshots completely offline, download only the exact quant files you need (`pirateface_catalog_changed` halts on drift), verify Ed25519 witness signatures (`DefaultTrustedWitnessKeys`) and per-shard SHA-256 hashes, and keep seeding **off** by default (enforcing recorded redistribution rights, `1 MiB/s` cap, and `24h` / `10 GiB` auto-stop).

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

- **Core modules & MCP tools (`0.11.5` Stable):** `core/crates/cloak-model-share/src/{openface.rs, pirateface.rs, orgs.rs, snapshot.rs, storage_interop.rs, runtime.rs}`, `ModelSwarmHub` (`SQLite FTS5`, FastFetch, serverless mirrors, CoW deduplication), `app/Sources/CloakControl/SwarmClientLogic.swift`, `app/Sources/RegentsCloak/Settings/LlamaPane.swift`, `windows/src/views/LocalModelsView.tsx`. Six local-only MCP tools in `model_swarm` domain (`remoteAllowedByDefault: false`): `cloak_swarm_search`, `cloak_swarm_status`, `cloak_swarm_inspect_sha256`, `cloak_swarm_dedupe_scan`, `cloak_swarm_propose_download`, `cloak_swarm_export_hf_cache`.
- **Invariants:** Offline SHA-256 inspect never fires remote Pirate Face POST (`offlineSha256InspectIncludesPirateFace() == false`); catalog drift returns `pirateface_catalog_changed`; isolated CoW exports (`CLONE_NOFOLLOW` on APFS, `FICLONE` on Linux, atomic copy fallback) use independent inodes so mutating external caches cannot corrupt Cloak bundles; selective quant patterns persist across retries; OS file lock prevents concurrent writers; seed sessions require recorded redistribution rights and stop at `24h` / `10 GiB` with `1 MiB/s` cap.
- **Honest status:** OpenFace 10x Hub (`ModelSwarmHub`, FTS5, FastFetch, serverless mirrors, Tor `.onion` failover, Pirate Face Spotlight, selective quant HTTPS WebSeed, HF Cache CoW export, Cross-Seed Local Weights, and 6 `cloak_swarm_*` MCP tools) is active in Mac `0.11.5 (1517)` Stable & Beta and Windows/Linux `0.11.5` Beta; confined P2P active on macOS (Seatbelt SBPL) and Linux (Landlock ABI 4+ / Linux 6.7+); Windows P2P stays disabled pending AppContainer IPC; BEP-44 DHT catalog pointers not yet implemented.

</details>
