> **Updated for Cloak {{cloak_docs_release}} (Mac Beta · 0.11.1 Mac Stable & Win/Linux Beta)**

Alongside [Darkbloom](/docs/cloak/work/darkbloom), [Taskmarket](/docs/cloak/work/taskmarket), [Antseed Colony](/docs/cloak/work/antseed), [Bio & Molecule](/docs/cloak/work/bio-molecule), and [Yukon Research Workbench](/docs/cloak/work/yukon), Cloak `0.11.0-1188` Mac Beta unites four additional **Work** surfaces—**Arkhai SCM / Alkahest**, **IMD**, **POIDH**, and **Malibu**—inside one supervised 10-integration Work cockpit where agents do the legwork and you remain the sole authority for money, uploads, and external browser links (`↗`).

## One Inbox & One Policy Switch for Every Work Protocol

Running coding agents across compute rentals, bounties, science labs, and benchmarks should not multiply your risk across ten disconnected tabs. Cloak backs all 10 **Work** integrations (plus **Local → Notebooks** and **Apps → Agent Home**) with six shared primitives:

- **One approval inbox (`Connected Apps → Pending Agent Proposals`):** Proposals across Taskmarket, Bio & Molecule, Notebooks, Local AI LoRA plans, Arkhai SCM, Personal Agent Home, Yukon pending receipts, and Malibu land in one review queue. Selecting **Review** jumps straight to the exact item; nothing runs without your approval.
- **One Security Profile & `PolicyEpoch`:** Switching **Settings → General → Allowed connections** (**Local only**, **Anon only**, **All modes**) or toggling **Offline Session** immediately flips outdated or incompatible proposals to **Stale**.
- **One shared disclosure & prompt-injection guard:** Untrusted quotes, task briefs, science uploads, and agent handoffs run through local secret, PII, private-term, and prompt-injection checks before leaving your Mac.
- **One owner-only local journal pattern & 12-domain MCP registry:** Domain state persists at `0600` with symlink rejection and size caps, while Cloak's unified MCP registry (`taskmarket`, `science`, `notebooks`, `local_ai`, `imd`, `arkhai`, `pearl`, `regents`, `malibu`, `yukon`, `agent_home`, `poidh`) gates local agents via Permission Center and keeps remote cloud bridges scoped to short-lived `cloak-rmcp-…` read leases.
- **Calm human-first UI built for extreme data:** All Work surfaces paginate large lists cleanly, guard against overflow and `NaN` telemetry, confirm every external web link (`↗`) before opening your browser, and keep every address, error, and receipt selectable.

## 1. Arkhai SCM & Alkahest (`Work → Arkhai SCM`)

> **Availability & simulation honesty (`0.11.0-1188` Mac Beta):** Full 4-tab cockpit (`Market`, `My deals`, `Sell`, `Agents & activity`), Compute Intent Router, Smart Quote Extractor, local Alkahest Touch ID simulation, Hardware Truth Verifier, and 5 `cloak_arkhai_*` MCP tools are live on **macOS**. Windows and Linux (`0.11.0-beta.1`) include the local quote planner, seller estimate, and isolated Local Chat review brief, with full cockpit parity planned next. **Zero live on-chain spend:** Alkahest contracts are not yet pinned—all deal staging, Touch ID signing, settlement, and reclaim flows run in **local simulation** (`0o600` journal `arkhai_deals.json`) and fail closed (`unpinned_contract`) on any live broadcast request.

1. **Check whether your Mac can run it for `$0` first, then scrub messy quotes locally (`Market`):** Use **Run on This Mac vs. Burst to Arkhai** (`Compare 4 Rails`) to compare **Local Apple Silicon (`$0`)**, **Arkhai SCM**, **Private Cloud**, and **Antseed** against your real unified RAM and Security Profile. Paste unstructured quotes from Slack, Discord, or JSON (up to `16,384 B`)—or try **Sample Slack Quotes**—and click **Extract & Scrub Locally** so Cloak's Disclosure Firewall blocks leaked secrets and prompt injections before ranking up to 3 normalized fixed-term quotes.
2. **Let coding agents propose — approve in two Touch ID steps (`My deals` & `Agents & activity`):** Five local Permission Center MCP tools (`cloak_arkhai_route_intent`, `cloak_arkhai_compare_quotes`, `cloak_arkhai_propose_deal`, `cloak_arkhai_verify_hardware`, `cloak_arkhai_deal_status`) have zero wallet-balance access and queue proposals under **Pending Agent Proposals**. From **My deals**, click **Review & Sign (Touch ID)** to complete **Step A (Demand & Arbiter, Zero Funds)** and **Step B (Exact Escrow Cap & Reclaim Deadline)**—and check burst economics with Cloak's **60% Bounty-Compute Margin Guardrail**. `Ephemeral vLLM Spec`, `Shielded Funding Plan`, and `Sell` estimates are copy-only local previews.
3. **Verify delivered hardware truth before settling:** Paste a VM hardware probe (or try **Sample Spoofed GPU** / **Sample Matching Probe**) and click **Verify Hardware** to check delivered GPU model (`H200`, `H100`, `B200`, `A100`, `L40`, `RTX`, `T4`), card count, VRAM, and ECC. Mismatches display **Hardware Truth FAIL** with **Reclaim 100% Escrow**; verified matches display **Hardware Truth PASS** and mint a canonical JCS receipt (`Copy Receipt SHA-256`) plus a redacted summary (`Copy Redacted Keyfleet Proof`) omitting seller IDs, wallets, and SSH/IP addresses.

## 2. IMD (`Work → IMD`)

> **Status (`0.11.0-1188` Mac Beta):** Public inspection (`api.imd.fun`), offline local disclosure checks, confirmed browser handoff (`explorer.imd.fun ↗`), and 6 read/draft `cloak_imd_*` MCP tools are live on macOS. Shared Rust core (`core/crates/cloak-core/src/imd/`) compiles cross-platform (including local deliverable quarantine prepared for future paid downloads); Windows/Linux UI and in-app paid checkout (PR 4–5) are planned next, and local IMD worker hosting remains blocked until upstream clears its `UNLICENSED` status.

1. **Draft a public AI brief without leaking private notes (`Work → IMD → Request`):** Choose an output type (`Sourced report`, `Website`, or `Bounded research goal (research-only)`), write your brief offline, and click **Run Disclosure Check**. Cloak scans locally against secrets, emails, file paths, private terms, and verbatim overlap with your `USER.md`, `MEMORY.md`, active project notes, and approved Library folders. Findings block the handoff fail-closed (`Nothing has been sent to api.imd.fun or signed.`); once clean, **Open on explorer.imd.fun ↗** opens only after external-link confirmation.
2. **Give your coding agent eyes on the swarm — zero keys, zero spend:** Six narrow MCP tools (`ReadProjects`: `cloak_imd_status`, `cloak_imd_list_workers`, `cloak_imd_get_worker`, `cloak_imd_list_activity`, `cloak_imd_get_work_detail`; `WriteDrafts`: `cloak_imd_draft_request`, returning `403 disclosure_blocked` on any private overlap) route over Tor with zero wallet, payment, or submission authority. Clicking **Draft in Chat** prepares an unsent status summary built strictly from status labels, counts, and timestamps so untrusted remote text cannot steer local models.
3. **Watch remote workers with zero wallet keys and `0` local RAM (`Workers` & `Wallet & Settings`):** Follow any public seat (`#17`) or `0x` address over Tor or direct HTTPS (`All modes`, Offline Session off; fixed `https://api.imd.fun`, redirects disabled, `4 MiB` cap), review saved offline snapshots under **Local only** or **Strict Offline Session**, and compare changes against **Previously**. *Honest boundary:* Looking up a seat, wallet, job, or goal discloses that public identifier to `api.imd.fun`; Cloak does not verify ownership, admission, runtime access, or payment on public reads.

## 3. POIDH (`Work → POIDH`)

> **Status (`0.11.0-1188` Mac Beta, POIDH M2):** Live on macOS—strictly **read-only and zero-custody** (no signing, no proof uploads, no automatic submissions, no withdrawals). Shared Rust core & 4 `cloak_poidh_*` MCP tools are cross-platform; Windows/Linux UI is planned next.

1. **Verify a proof bounty on chain and plan privately:** Click **Load bounties** (fetching up to 100 recent v3 listings across Ethereum, Base, and Arbitrum while skipping retired Degen and legacy v2 entries) or paste a canonical `poidh.xyz` link. Click **Pin** and **Compare** to inspect two bounties side by side, then click **Verify on chain**—Cloak reads the verified POIDH v3 contract directly via batched `eth_call` (over Tor when enabled) and updates the header from `No chain confirmation` to **Chain-verified** or **Chain mismatch**. Click **Open unsent brief in Chat** to open an isolated local Chat draft (`omitLocalContext`) with public requirements fenced as untrusted text.
2. **Clean a proof file 100% locally before sharing it:** Inside any bounty inspector, click **Check Proof File…** (zero uploads). Cloak strips embedded EXIF and document metadata from supported PNG, JPEG, WebP, and PDF files (`25 MiB` cap, `O_NOFOLLOW | O_NONBLOCK`, blocking `.env`, SSH keys, cloud credentials, and wallet vault paths) and scans text for secrets, PII, private terms, and local memory/library overlap. If clean, click **Save Scrubbed Copy…** to write an owner-only (`0600`) copy for you to upload yourself.
3. **Let agents help and track pull-payment ETH without touching your wallet:** Expand **Check withdrawable ETH (v3 pull-payment)** to check `pendingWithdrawals` straight from Ethereum, Base, or Arbitrum v3 contracts. Four strictly read-only MCP tools (`cloak_poidh_status`, `cloak_poidh_verify_bounty`, `cloak_poidh_pending_withdrawals`, `cloak_poidh_preflight_proof`; `canSign: false`, `canSubmit: false`, `remoteAllowedByDefault: false`, and remote host `filePath` reads refused `403 remote_host_path_forbidden`) let coding agents assist without ever holding a key. *Honest network boundary:* Loading `poidh.xyz` or running on-chain checks requires **All modes** with **Strict Offline Session** off and contacts `poidh.xyz` or the configured public RPC (over Tor when enabled).

## 4. Malibu (`Work → Malibu` & `Cloud → Malibu`)

> **Mandatory pre-beta credits disclosure (`MalibuContract.swift`):**
> **Pre-beta credits only; USDC payouts are not live. Do not expect guaranteed yield or cashout. No ROI or projected-earnings claims.**

- **What it does (`0.11.0-1188` Mac Beta):** Combines the [Malibu Work Host Workbench](/docs/cloak/work/malibu) (built on **`WorkHostPrimitives`** with `O_NOFOLLOW`, Apple Developer ID Team `YF7XNRJUG4` verification, Keychain-only `MAL1-…` invite handling, `Fetch & Inspect install.sh`, and local-only `cloak_malibu_*` MCP descriptors blocked `-32003` over Remote MCP) with [Cloud AI → Malibu](/docs/cloak/cloud/malibu) behind Cloak's Security Profiles, **Strict Offline Session**, Privacy Shield, and Spend Guardrails.
- **Honest status:** Malibu separates settled **USDC (Base)** payouts from **MALIBU Points** so beta points never display as cash balance, serving hosts read plaintext (no TEE, zero silent failover from confidential threads), and Cloak never projects earnings or ROI.

## Try combining with…

- [Taskmarket: Request & Earn](/docs/cloak/work/taskmarket) — isolated Local Chat drafts, preflight checks, and vault-sealed USDC bounties.
- [Darkbloom: Earn When Idle](/docs/cloak/work/darkbloom) — `0%` Cloak cut idle Apple Silicon serving on macOS 27+.
- [Antseed Colony](/docs/cloak/work/antseed) — compare Antscan Network offers and coordinate Use, Colony, and Serve.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Code paths (`origin/main` / `0.11.0-1188` Mac Beta):**
  - Arkhai SCM: `core/crates/cloak-core/src/arkhai/{mod,mcp}.rs`, `app/Sources/RegentsCloak/Arkhai/{ArkhaiView,ArkhaiCockpitSections,ArkhaiDealComponents}.swift`, `windows/src/{views/ArkhaiView.tsx,lib/arkhai.ts}` (`5` `cloak_arkhai_*` tools; local simulation only, live broadcasts fail closed `unpinned_contract`).
  - IMD: `core/crates/cloak-core/src/imd/{mod,models,client,mcp}.rs`, `app/Sources/RegentsCloak/LocalWork/{IMDModels,IMDStore,IMDWorkspaceView}.swift` (`6` `cloak_imd_*` tools, `https://api.imd.fun` redirect-disabled `4 MiB` cap, `<data_dir>/imd/cache.json`, Rust core `quarantine_deliverable_bytes` prepared for future paid downloads).
  - POIDH M2: `core/crates/cloak-core/src/poidh/{mod,rpc,mcp}.rs`, `app/Sources/CloakChat/Poidh{Bounty,Store}.swift`, `app/Sources/RegentsCloak/LocalWork/PoidhWorkspaceView.swift` (verified v3 contracts on Ethereum `0xE731…232`, Base & Arbitrum `0x5555…1719`; batched `eth_call` `Verify on chain` & `pendingWithdrawals`; `25 MiB` `O_NOFOLLOW` EXIF/secret scrub; `4` strictly read-only `cloak_poidh_*` tools, `canSign: false`, `canSubmit: false`).
  - Malibu: `MalibuContract.swift`, `MalibuWorkspaceView.swift`, `WorkHostPrimitives`, `cloak_malibu_*` (read-only locally, `-32003` over Remote MCP).
- **Mandatory honesty notices:**
  - Malibu: `"Pre-beta credits only; USDC payouts are not live. Do not expect guaranteed yield or cashout."`
  - POIDH: Live on-chain v3 verification (`Verify on chain` & `pendingWithdrawals`) and local metadata/secret scrubbing (`Check Proof File…`); strictly read-only and zero-custody (no signing, claim submission, upload, or withdrawal).
  - IMD: Live public `api.imd.fun` inspection, offline disclosure checks, and confirmed `explorer.imd.fun ↗` handoff; no paid in-app checkout, no owner-control app link, and no local worker hosting (`UNLICENSED` upstream).
  - Arkhai SCM: Local Alkahest simulation only (zero live on-chain funds moved until contracts are pinned); full cockpit macOS-first, quote planner on Windows/Linux `0.11.0-beta.1`.
- **Profile gate:** All remote lookups require `All modes` with `Strict Offline Session` off; blocked fail-closed in `Local only`, `Anon only`, and offline sessions.

</details>
