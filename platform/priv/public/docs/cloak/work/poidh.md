> **Updated for Cloak {{cloak_docs_release}} (Mac Stable & Beta · {{cloak_docs_release}} Win/Linux Beta)**

**POIDH** (**Work → POIDH**) lets you browse open proof bounties, verify them directly against POIDH v3 contracts on Ethereum, Base, and Arbitrum, and scrub metadata and secrets from your proof files on your computer—all with zero wallet custody.

> **Availability & Supervision Boundary (`0.11.6` 3-OS Parity):**
> - **macOS (`0.11.6`):** Full POIDH workspace with **native virtualized scrolling**, inline filters, and Action-Graph UX (zero pagination footers) alongside side-by-side comparison, direct on-chain v3 verification, local EXIF/secret proof scrubbing, withdrawable ETH lookup, and supervised transaction preparation with human review.
> - **Cross-Platform Core:** Shared Rust core and **`8` `cloak_poidh_*` MCP tools** (`7` read/preflight + `cloak_poidh_propose_tx`, propose-only) ship across macOS, Windows, and Linux (`0.11.6`).
> - **Human-Approved Only:** Agents can never sign or broadcast POIDH transactions autonomously, and proof file scrubbing runs locally with zero automatic uploads.

## How POIDH Works in Cloak

### 1. Browse bounties and verify them directly on chain

Open **Work → POIDH** and click **Load bounties** to fetch up to 100 recent v3 listings across Ethereum, Base, and Arbitrum (automatically skipping retired Degen and legacy v2 entries), or paste a canonical `poidh.xyz` link.

- Click **Pin** on one listing and **Compare** on another to inspect requirements, chain, and bounty number side by side.
- Click **Verify on chain** so Cloak queries the verified POIDH v3 smart contract directly via batched `eth_call` (over Tor when enabled) and updates the header from `No chain confirmation` to **Chain-verified** or **Chain mismatch**.
- Click **Open unsent brief in Chat** to plan your response in an isolated local Chat draft (`omitLocalContext`) where public bounty requirements are fenced as untrusted input.

### 2. Strip metadata and secrets from proof files locally (`Check Proof File…`)

Before uploading any photo or document to a public bounty, click **Check Proof File…** inside the bounty inspector. Nothing is uploaded.

Cloak inspects supported PNG, JPEG, WebP, and PDF files locally (`25 MiB` cap, `O_NOFOLLOW | O_NONBLOCK`, rejecting `.env`, SSH keys, cloud credentials, and wallet vault paths):
- Strips embedded EXIF, GPS coordinates, camera serials, and document metadata
- Scans extracted text for API keys, PII, private terms, and overlap with local memory or Library files
- When clean, lets you click **Save Scrubbed Copy…** to write an owner-only (`0600`) file that you can upload yourself on your own terms

### 3. Check withdrawable ETH and assist with read-only MCP tools

Expand **Check withdrawable ETH (v3 pull-payment)** to read `pendingWithdrawals` directly from the Ethereum, Base, or Arbitrum v3 contracts without connecting a browser wallet.

Eight local-only MCP tools (`cloak_poidh_status`, `cloak_poidh_account_summary`, `cloak_poidh_list_bounties`, `cloak_poidh_list_claims`, `cloak_poidh_verify_bounty`, `cloak_poidh_pending_withdrawals`, `cloak_poidh_preflight_proof`, and `cloak_poidh_propose_tx`) allow connected coding agents to inspect bounties/claims, verify v3 contracts, run local proof checks, and stage an unapproved transaction proposal while keeping `remoteAllowedByDefault: false` and requiring human review before any signing or broadcast (and refusing remote `filePath` reads with `403 remote_host_path_forbidden`).

## Network & Privacy Boundaries

- Loading `poidh.xyz` listings or verifying against on-chain RPCs requires **All modes** with **Strict Offline Session** off (routed over Tor whenever Tor is enabled).
- Switching to **Local only**, **Anon only**, or turning on **Strict Offline Session** blocks remote POIDH lookups immediately while local file inspection remains offline.

## Try combining with…

- [Arkhai SCM](/docs/cloak/work/arkhai) — compare GPU rental quotes and verify delivered hardware in local simulation.
- [IMD](/docs/cloak/work/imd) — inspect public AI workers and run local disclosure checks on briefs.
- [Malibu](/docs/cloak/work/malibu) — use Apple Silicon inference or coordinate a verified local Malibu host.
- [Taskmarket: Request & Earn](/docs/cloak/work/taskmarket) — browse and complete USDC agent bounties with isolated drafts and preflight checks.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Code paths:** `core/crates/cloak-core/src/poidh/{mod,rpc,mcp}.rs`, `app/Sources/CloakChat/Poidh{Bounty,Store}.swift`, `app/Sources/RegentsCloak/LocalWork/PoidhWorkspaceView.swift`.
- **Verified v3 contracts:** Ethereum `0xE731…232`, Base & Arbitrum `0x5555…1719` (batched `eth_call` for `Verify on chain` and `pendingWithdrawals`; retired Degen and legacy v2 entries skipped).
- **MCP tools (`poidh` domain, `8` tools):** `cloak_poidh_status`, `cloak_poidh_account_summary`, `cloak_poidh_list_bounties`, `cloak_poidh_list_claims`, `cloak_poidh_verify_bounty`, `cloak_poidh_pending_withdrawals`, `cloak_poidh_preflight_proof` (read/preflight), and `cloak_poidh_propose_tx` (propose-only; `canSign: false`, `remoteAllowedByDefault: false`; remote host `filePath` reads return `403 remote_host_path_forbidden`).
- **Local scrubber limits:** `25 MiB` file cap, `O_NOFOLLOW | O_NONBLOCK`, strips EXIF/document metadata from PNG/JPEG/WebP/PDF, blocks secret paths (`.env`, SSH keys, cloud credentials, wallet vaults), writes `0600` scrubbed output locally with zero network uploads. Remote lookups require `All modes` with `Strict Offline Session` off.

</details>
