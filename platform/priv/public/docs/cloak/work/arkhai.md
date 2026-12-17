> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

**Arkhai SCM** (**Work → Arkhai SCM**) helps you compare GPU rental quotes, check whether a job already fits on your own machine for `$0`, and verify delivered hardware specs—while coding agents prepare deal drafts under your two-step Touch ID approval.

> **Availability & Simulation Boundary (`0.11.6`):**
> - **macOS:** Full 4-tab workspace (**Market**, **My deals**, **Sell**, **Agents & activity**), Compute Intent Router, Smart Quote Extractor, two-step Touch ID local Alkahest simulation with **ERC-7730 clear-sign**, **`ApprovalBindingV3`**, epoch guards, **batch reconcile**, virtualized lists, Hardware Truth Verifier, and 5 `cloak_arkhai_*` MCP tools.
> - **Windows & Linux (`0.11.6`):** Shared Rust `cloak-core::arkhai` core, local quote planner, seller revenue estimator, isolated Local Chat review brief, and ERC-7730 clear-sign / batch reconcile invariants.
> - **Zero Live On-Chain Spend Today:** Alkahest contracts are not yet pinned. Every deal, signature step, settlement, and reclaim runs in **local simulation** (`0o600` journal `arkhai_deals.json`), and any live broadcast request stops with `unpinned_contract`.

## How Arkhai SCM Works in Cloak

### 1. Check local `$0` capacity first, then scrub messy quotes (`Market`)

Before renting external GPUs, open **Run on This Mac vs. Burst to Arkhai** (`Compare 4 Rails`) to compare **Local Apple Silicon (`$0`)**, **Arkhai SCM**, **Private Cloud**, and **Antseed** against your real unified memory and active Security Profile.

When you have raw quotes from Slack, Discord, or JSON (up to `16,384 B`)—or want to test with **Sample Slack Quotes**—paste them into the Smart Quote Extractor and click **Extract & Scrub Locally**. Cloak strips secrets and blocks prompt-injection patterns on your computer before ranking up to 3 normalized fixed-term quotes side by side. Enter hourly pricing for the whole VM, total fees for the term, and UTC expiry times; if a quote expires or you change terms, review it again before proceeding.

### 2. Let coding agents propose deals — approve in two Touch ID steps (`My deals` & `Agents & activity`)

Local coding tools can connect through Cloak's Permission Center using five narrow MCP tools (`cloak_arkhai_route_intent`, `cloak_arkhai_compare_quotes`, `cloak_arkhai_propose_deal`, `cloak_arkhai_verify_hardware`, `cloak_arkhai_deal_status`) with zero access to wallet balances or private keys.

Agent proposals land in **Connected Apps → Pending Agent Proposals** alongside your other Work integrations:
- **Step A (Demand & Arbiter, Zero Funds):** Review the exact GPU specs, rental term, and arbiter terms.
- **Step B (Exact Escrow Cap & Reclaim Deadline):** Confirm the maximum escrow cap and reclaim window with Touch ID.
- **60% Bounty-Compute Margin Guardrail:** Cloak checks projected compute cost against task revenue so burst rentals do not quietly eat your margin.
- **Copy-Only Previews:** `Ephemeral vLLM Spec`, `Shielded Funding Plan`, and **Sell** gross revenue estimates stay strictly local; no capacity is reserved and no funds move on chain.

### 3. Verify delivered hardware before settling (`Verify Hardware`)

Paste a VM hardware probe—or try **Sample Spoofed GPU** and **Sample Matching Probe**—and click **Verify Hardware** to check delivered GPU model (`H200`, `H100`, `B200`, `A100`, `L40`, `RTX`, `T4`), card count, VRAM, and ECC memory:
- **Mismatch (`Hardware Truth FAIL`):** Flags the discrepancy immediately with **Reclaim 100% Escrow**.
- **Verified Match (`Hardware Truth PASS`):** Mints a canonical JCS receipt (**Copy Receipt SHA-256**) and a redacted proof summary (**Copy Redacted Keyfleet Proof**) that omits seller IDs, wallet addresses, and SSH/IP endpoints.

## Shared Security Controls

- **One Policy Switch (`PolicyEpoch`):** Switching **Settings → General → Allowed connections** to **Local only**, **Anon only**, or turning on **Strict Offline Session** blocks remote lookups and immediately marks outdated proposals **Stale**.
- **Owner-Only Storage:** Local deal journals write at `0600`, reject symlinks, and enforce strict size limits.

## Try combining with…

- [Taskmarket: Request & Earn](/docs/cloak/work/taskmarket) — check burst GPU economics against active USDC bounties using the 60% margin guardrail.
- [IMD](/docs/cloak/work/imd) — inspect public worker activity and run local disclosure checks on briefs.
- [POIDH](/docs/cloak/work/poidh) — verify proof bounties on chain and scrub local proof files before sharing.
- [Malibu](/docs/cloak/work/malibu) — run Apple Silicon inference or coordinate a verified local Malibu host.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Code paths:** `core/crates/cloak-core/src/arkhai/{mod,mcp}.rs`, `app/Sources/RegentsCloak/Arkhai/{ArkhaiView,ArkhaiCockpitSections,ArkhaiDealComponents}.swift`, `windows/src/{views/ArkhaiView.tsx,lib/arkhai.ts}`.
- **MCP tools (`arkhai` domain):** `cloak_arkhai_route_intent`, `cloak_arkhai_compare_quotes`, `cloak_arkhai_propose_deal`, `cloak_arkhai_verify_hardware`, `cloak_arkhai_deal_status` (zero wallet balance access; proposals queue in `Pending Agent Proposals`).
- **Simulation & security bounds (`0.11.6`):** Local Alkahest simulation only (`0o600` journal `arkhai_deals.json`); live on-chain broadcasts return `unpinned_contract` until contracts are pinned. Quote extractor enforces `16,384 B` cap with local Disclosure Firewall scrubbing. `0.11.6` adds ERC-7730 clear-sign binding, `ApprovalBindingV3` & `PolicyEpoch` guards, batch reconcile, and virtualized lists. Remote lookups require `All modes` with `Strict Offline Session` off.

</details>
