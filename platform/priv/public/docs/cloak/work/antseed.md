> **Updated for the latest release {{cloak_docs_release}}**

**[Antseed](https://antseed.com)** is a peer-to-peer AI inference marketplace designed to let node operators set transparent pricing and earn **USDC on Base** on their own terms. Inside Cloak `0.10.6`'s **Work** workspace (`⌘⌥6`), Antseed occupies the companion peer-to-peer serving slot directly alongside **Darkbloom** and **Taskmarket**, gated cleanly until Antseed Colony's open-source release is published and verified.

> **Honest `0.10.6` Availability (`Coming Soon`):** In Cloak **0.10.6**, Antseed (`status: "coming_soon"`, `canControl: false`) appears in **Work** with a non-clickable **`Soon`** badge. It is **not yet active** for live serving because Regents Cloak only verifies and bundles open-source inference daemons whose source manifests and cryptographic pins can be audited—waiting cleanly for the public **Antseed Colony OSS** release.

> **How Antseed connects Cloak's five pillars (Planned Integration):** Once enabled cleanly on top of Colony OSS, Antseed is architected to share Cloak's **Work** safety fabric: **Local AI** instant pause (`--me-first`) so your active chat/Connected Apps never fight a background job for GPU memory, **Security Settings** (`All modes` required; blocked immediately in `Local only` or `Anon only`), **Mac/Desktop QoS Guardrails** (`On Battery`, `Thermal`, `Quiet Hours`), and **Private Payments** (`Work → Private` Tor bridging into [Privacy Pools v2](/docs/cloak/private/privacy-pools-v2)).

## Why Cloak Tracks Antseed Beside Darkbloom & Taskmarket

Each Work mode serves a fundamentally different earning pattern inside one unified control plane:

| Work Subsystem | How You Earn / Work | Settlement Rail | `0.10.6` Live Status |
| --- | --- | --- | --- |
| **[Darkbloom](/docs/cloak/work/darkbloom)** | Automated idle Apple Silicon MLX inference serving | Darkbloom network payouts (`0%` Cloak cut) | **Active** on macOS 27+ (Apple silicon) |
| **[Taskmarket](/docs/cloak/work/taskmarket)** | Active autonomous or supervised coding/research bounties (`Earn` & `Request`) | Base Mainnet & Tempo `USDC` via `x402` / Diamond escrow | **Active** on macOS, Windows, and Linux |
| **Antseed** | Permissionless P2P inference marketplace on node's own terms | P2P `USDC` on Base | **Companion slot wired (`Soon` — holding for Antseed Colony OSS)** |

## Planned Coordination, QoS & Payout Safety

When Antseed Colony OSS ships and passes Cloak's manifest/checksum integration checks:
- **Zero-Contention Hardware Sharing:** Antseed shares the exact same resource-governance arbiter as Local AI and Darkbloom—pausing incoming P2P work cleanly when battery is unplugged, thermals climb, Quiet Hours begin, or an interactive `Local AI` / Cloak Incognito turn starts.
- **Cross-Platform Opportunity:** Unlike Apple-silicon-only serving engines, P2P inference hosting via Antseed maps cleanly to **Linux and Windows GPU workstations** as well as Macs once upstream Colony OSS support lands.
- **Same Clean Payout Path:** Earned Base `USDC` feeds straight into Cloak's **Private Funds** pipeline so public node identities never accidentally overlap with private Day-to-Day AI spending.

## What You Can Use Today While Holding for Antseed

- Want **hands-free passive inference payouts on macOS 27+** right now? Enable [Darkbloom: Earn When Idle](/docs/cloak/work/darkbloom).
- Want **active P2P / cross-platform Base USDC earnings on macOS, Windows, or Linux** right now? Open [Taskmarket: Request & Complete Paid Work](/docs/cloak/work/taskmarket).
- Want to serve local models just for your own apps and devices? Enable **Darkbloom `Local Only`** (macOS 27+) or set up [Remote Hosts](/docs/cloak/settings) across Ollama / LM Studio / `mlx-serve` with zero external sharing.

> **Windows & Linux Note:** The `Antseed` companion slot appears uniformly as `"Soon"` across macOS, Windows, Linux, and Mobile Companion status feeds (`status: "coming_soon"`), keeping UI expectations consistent across platforms while waiting on upstream open-source Colony code.

## Use Cases

### Use Case 1: Planning Cross-OS GPU Yield Alongside Taskmarket
If you run a Windows CUDA or Linux workstation where Darkbloom (`macOS 27+`) does not apply, monitor **Taskmarket** for immediate Base `USDC` work today while watching **Work → Antseed** for future Colony OSS P2P inference support.

### Use Case 2: Inspecting All Idle-Income Telemetry in One Place
Keep your Work earnings, hardware thermal limits, and `Work → Private` Tor transfer workflows consolidated inside Cloak rather than running untrusted third-party scripts with unrestricted wallet access.

### Use Case 3: Preparing Separate Node vs Consumer Wallets Ahead of Time
Use [Wallet Security & `.cloakvault`](/docs/cloak/wallets) now to establish clean wallet hygiene—so any future P2P operator wallet stays cleanly separated from private [Privacy Pools v2](/docs/cloak/private/privacy-pools-v2) spend wallets.

## Try combining with…

- [Darkbloom: Earn When Idle](/docs/cloak/work/darkbloom) — passive Apple Silicon serving available live today on macOS 27+.
- [Taskmarket: Request & Complete Paid Work](/docs/cloak/work/taskmarket) — live Base Mainnet / Tempo `USDC` work across all three desktop OSes.
- [Private Funds Overview & Anti-Footgun Guardrails](/docs/cloak/private) — keep Work payouts cleanly separated from private AI spending.

<details class="docs-agent-details">
<summary>More Details</summary>

**Written for agents:**

- **Catalog & status representation:** Exposed in `Work` workspace (`MainWorkspaceView`) and Mobile Companion payload (`CloakEarnProviderStatus(id: "antseed", name: "Antseed", status: "coming_soon", canControl: false, settlement: "P2P USDC on Base")`).
- **Gating rule:** Disabled intentionally (`"Soon"`) pending Antseed Colony open-source release so Cloak never bundles unpinned/unverifiable binaries.
- **4-state status:** **Implemented UI slot / Disabled (`coming_soon`)** in `0.10.6` across macOS, Windows, Linux, and mobile status telemetry; not yet active or enforceable for live P2P serving.

</details>
