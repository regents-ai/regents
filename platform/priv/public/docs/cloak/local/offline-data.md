> **Cloak 0.11.x guide** · [Mac {{cloak_docs_release}}](/docs/cloak#mac-beta)

**Mac beta.** In **Local → Offline Packs → Backup & Restore**, select the parts of an encrypted backup to restore. Reopen the restored notes and projects before removing any original copy. Back up [wallets](/docs/cloak/wallets) separately.

Mac beta 7 reduces the work Cloak does when it lists saved knowledge, opens the Library or imports an AI profile. After an import, check your entries in **Local** before removing the original.

Open **Offline Packs** to check which downloads require Tor. If a download pauses, open **Connections** from that download to check your network. You can remove a partial download to free disk space.

**Offline Data & Backups** (**Local → Offline Packs**) turns Cloak into a self-contained offline research station—letting you progressively download public encyclopedias, developer documentation, and legal/medical archives straight onto your drive, back up your encrypted Local knowledge to portable `.cloaklibrary` archives, and verify that everything works before you go off-grid.

> Download the references you need while online. Add them to [Local Access](/docs/cloak/local/access), then open a cited passage offline. A library backup and a [wallet backup](/docs/cloak/wallets) cover different data.

## 1. Progressive Offline Knowledge Packs

Open **Local → Offline Packs** to browse curated open-access datasets (`reference/offline-datasets.json`). Each built-in pack uses a **Scale Slider** (`Minimum → Maximum`, or direct CLI sync) so an 8–16 GB laptop isn't forced to swallow 60+ GB on day one:

| Dataset | Scale Range (`Min → Max`) | What It Contains | 1-Click Local RAG Link? |
| --- | --- | --- | --- |
| **Tinfoil Kit** (`tudor-city-ventures/tinfoil-kit`) | Curated survival & practical reference bundle | Verified offline practical guides, medicine, agriculture, and engineering manuals | Yes (**Use in Local**) |
| **Kiwix Library** (`kiwix.org`) | **`174 MB → 61 GB`** | Compressed `.zim` snapshots of **Wikipedia**, **Stack Exchange**, and reference wikis (medical/science subsets at lower levels, full editions at Max) | Browse via Kiwix / reveal folder |
| **DevDocs** (`devdocs.io`) | **`15 MB → 240 MB`** | Structured API & framework documentation across major languages, web standards, Rust, Swift, Python, and systems tooling | Yes (**Use in Local** directly in Local RAG) |
| **CourtListener Bulk Data** (`courtlistener.com`) | **`540 KB → 58.3 GB`** | Free Law Project U.S. court opinions, dockets, and citations | Yes (**Use in Local**) |
| **PubMed Central Open Access** (`registry.opendata.aws/ncbi-pmc/`) | Copyable AWS S3 `--no-sign-request` command (`~8M` articles) | Peer-reviewed open-access biomedical & life-sciences full-text corpus | User-selected folder sync into Local RAG |

> **Honest Network Rule:** Offline Packs download **directly over HTTPS from each public host** (not through Tor, no account required) so multi-gigabyte ZIM/archive pulls complete cleanly at full speed and zero relay load. Downloads pause automatically under **`Local only`** or **`Strict Offline Session`**; once downloaded, files stay local on disk, excluded from macOS Time Machine and Spotlight, and work with Wi-Fi off.

## 2. Encrypted `.cloaklibrary` Backup & Restore (`LibraryArchiveView`)

Inside **Local → Offline Packs → Backup & Restore**, Cloak lets you export and restore your complete personal intelligence layer cleanly across machines:

- **What `.cloaklibrary` Includes:** Approved **Portable AI Profile** items, `USER.md` & `MEMORY.md` memory, **Saved Project Profiles** (and project notes), **Knowledge Version Snapshots**, and approved Local Access preferences.
- **What `.cloaklibrary` Never Mixes In:** Crypto private keys, wallet seeds, NEAR/OpenRouter API keys, and zkAPI payment disks stay strictly in [`.cloakvault` wallet backups](/docs/cloak/wallets) (`PBKDF2-HMAC-SHA512` 600k + `ChaChaPoly`)—keeping your knowledge backup clean and non-financial.
- **Password-Encrypted & Owner-Only:** Choose a strong passphrase on export; restoring on another Mac or PC verifies integrity before merging or replacing local state.

## 3. Privacy-Scrubbed LoRA & Training Trace Recipes (`Datasets…`)

Want to turn successful local workflows, coding repairs, or Taskmarket playbooks into training data without leaking API keys, internal domains, or emails? Open **Local → Models → Datasets…** (`LocalDataRecipeSheet`) or **Work → Taskmarket → Export LoRA JSONL**:

1. **Select Sources:** Choose Local Chats, Voice Notes / Local Files, Connected App Sessions (Cloak Incognito), or completed **Taskmarket Playbooks**.
2. **Choose Export Format:** Output clean **`ChatML`**, **`ShareGPT`**, **`DPO`** (chosen/rejected preference pairs), **`GRPO`** (reward/rubric prompts), or Taskmarket **LoRA JSONL**.
3. **Mandatory Private Data Mask Scrub:** Before writing a single JSONL line to disk, Cloak passes every turn through **Private Data Mask** (scrubbing credentials, emails, paths, ETH/Solana addresses, non-loopback IPs, active Project Terms, and opt-in `NewmeanPII` entities) and reports exact scrubbed counts in the export receipt.
4. **Honest Boundary Note:** Automated scrubbing drastically lowers accidental secret and PII exposure, **but you should always review exported `.jsonl` samples manually** before sharing datasets or uploading weights publicly—semantic business logic or rare unmasked context in code comments still requires human judgment.

> **Windows & Linux Note:** **Offline Packs** (`Tinfoil Kit`, `Kiwix`, `DevDocs`, `CourtListener`, `PubMed Central`), `.cloaklibrary` encrypted backup/restore, and **Privacy-Scrubbed Training Datasets (`ChatML`, `ShareGPT`, `DPO`, `GRPO`)** work across macOS, Windows, and Linux. Direct Apple Silicon **MLX LoRA Training (`mlx_lm.lora`)** runs on Apple silicon macOS (`LocalPowerToolsSheet`); on Linux/Windows GPU boxes, export the scrubbed JSONL from Cloak and train with `unsloth`, `axolotl`, or `llama.cpp` locally.

## Use Cases

### Use Case 1: Building a 15-Minute Travel & Field Kit Before Going Offline
Slide **DevDocs** to standard (`~240 MB`), **Kiwix** to medium (`medical + Wikipedia top`), and **Tinfoil Kit** to `Min`, click **Download**, and click **Use in Local** next to DevDocs. Run **Local → Models → Readiness** to verify your local model + folders are 100% green before disconnecting from the internet.

### Use Case 2: Migrating Your Personal Context From MacBook to Workstation
Export a password-protected `.cloaklibrary` archive from your laptop (`Backup & Restore`), transfer it via AirDrop, USB, or Tailscale to your Linux GPU workstation or new Mac, and import it alongside your separate `.cloakvault` wallet backup. Every Project, Memory file, and Portable AI Profile entry comes across intact without re-importing ChatGPT zips.

### Use Case 3: Curating Clean Domain Fine-Tuning Data From Taskmarket & Local Sessions
After completing 50 Rust/Elixir repair tasks on **$0 local models** in [Taskmarket](/docs/cloak/work/taskmarket), export scrubbed **DPO / LoRA JSONL** traces, inspect the scrubbed diffs locally, and run **Apple Silicon MLX QLoRA** (`Datasets…` → **QLoRA Fit Plan**) on your own machine.

## Try combining with…

- [Models & Studio](/docs/cloak/local/models) — test downloaded DevDocs packs against `Inkling 2 Mini` and run Apple Silicon QLoRA fit plans.
- [Local Access, Library & Permissions](/docs/cloak/local/access) — query **Use in Local** datasets inside **Files & Search** with citations.
- [Taskmarket: Request & Complete Work](/docs/cloak/work/taskmarket) — track profitable local playbooks (`$/hr`) and export scrubbed **LoRA JSONL** traces.
- [Wallet Security & Recovery](/docs/cloak/wallets) — pair `.cloaklibrary` backups with separate `.cloakvault` key backups for complete disaster recovery.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Catalog source:** `reference/offline-datasets.json` (read by `OfflineDataManager` / `OfflineDataPane.swift` and `windows/` parity).
  - Datasets: `tinfoil-kit` (`github.com/tudor-city-ventures/tinfoil-kit`), `kiwix-library` (`174 MB`–`61 GB`), `devdocs` (`15 MB`–`240 MB`, `searchableInLocalMode: true`), `courtlistener` (`540 KB`–`58.3 GB`, `searchableInLocalMode: true`), plus `PubMed Central Open Access` (`aws s3 ls s3://pmc-oa-opendata/ --no-sign-request`).
- **Transport:** Offline Pack downloads intentionally bypass Tor and connect direct HTTPS to public mirrors (disabled automatically under `localOnly` / `offlineSessionEnforced`). Files excluded from Time Machine and Spotlight on macOS.
- **Archives & training exports:**
  - `.cloaklibrary` (`LibraryArchiveView.swift`): Password-encrypted personal knowledge backup (AI Profile, `USER.md`/`MEMORY.md`, Projects, snapshots). Never stores wallet private keys or API secrets.
  - Scrubbed JSONL (`LocalDataRecipeSheet.swift` / `cloak_core` data recipe builder): Supports `ChatML`, `ShareGPT`, `DPO`, `GRPO`, and Taskmarket `LoRA JSONL`; runs `PrivateDataMask` pre-export to filter credentials and PII, rather than guaranteeing mathematical non-inference—human review before external publication is recommended.
- **4-state status:** All Offline Packs sliders, `.cloaklibrary` backup/restore, and scrubbed dataset exports are active in `0.10.6` across desktop platforms.

</details>
