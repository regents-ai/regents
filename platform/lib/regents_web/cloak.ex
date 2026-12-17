defmodule RegentsWeb.Cloak do
  @moduledoc """
  Regents Cloak's shared metadata and copy, in the order `/cloak` shows them.
  The landing page (`RegentsWeb.Cloak.CloakLive`), its Markdown view
  (`markdown/0`), the product directory (`RegentsWeb.ProductDirectory` /
  `/api/v1/products/cloak`), and Cloak docs version placeholders all read from
  this single source of truth.
  """
  use Boundary,
    deps: [Regents, Regents.Cloak, RegentsWeb],
    exports: [
      AccountController,
      Auth,
      BenchmarksApiController,
      BenchmarksCard,
      BenchmarksCardController,
      BenchmarksLive,
      CapabilitiesController,
      CloakLive,
      Comparisons,
      ComparisonsController,
      ComparisonsLive,
      DeviceLinkController,
      DeviceLinkLive,
      DirectoryController,
      Guides,
      GuidesController,
      GuidesLive,
      InboxController,
      Journey
    ]

  # The heading's stacked lines and the subtitle: change their words here.
  # The subtitle's first sentence is also the page's description in `RegentsWeb.PublicDocuments`;
  # change it there too.
  # LOCKED COPY (Sean, 2026-12-14): Do NOT change this hero headline without explicit founder approval.
  @heading [
    "Local AI.",
    "Cloud power.",
    "Private money."
  ]
  @subtitle "Free, open-source (MIT) macOS, Windows & Linux desktop app (Apple silicon Mac 0.11.7-1636 on Stable and Beta, Windows 11 and Linux 0.11.5 Beta) uniting four pillars: offline local AI matched to your RAM and GPU (Cloak Agent v1 with native llama-worker structured tool calling across 10/10 built-in models, 4-category Local Models tabs, NVIDIA Nemotron-3.5-Decision-8B-NVFP4, opt-in 64 GB+ DeepSeek-V4.1-Flash-1214, OpenFace 10x Hub, Local PQC Audit, marimo Notebooks, BioEmu2-MLX, and signed Cloak Benchmarks), 1-Click Paranoid Mode Phase 2, 6-sector Apps Radial Command Wheel & a 22-route private cloud AI aggregator (1 local + 21 cloud routes / 20 groups: NEAR AI 10x E2EE v4 two-stage streaming TEE, Venice 10x, Boundless Tempo MPP, Surplus :zdr, Phala, Orbio, OpenGradient, Chutes Standard HTTPS, macOS-only zkAPI over Tor, Pearl 10x, Arcium Blackthorn, MegaETH Gray.ai, Malibu 10x & Antseed 10x) + Cloak Incognito (127.0.0.1:8742, 165 MCP tools / 23 domains) & 3-OS Personal Agent Home, private money (Privacy Pools v2 with ASP-independent ragequit, ENSIP-10 over Tor & 21 Lean 4 theorems, RAILGUN & Zcash testnets, Gnosis VPN HOPR mixnet, Monerium SEPA Instant to EURe, public Aztec zk.money [Revolut zkTLS handoff] / PQAI Ethereum / SEAL Sepolia / Tacit STARFISH V2 / Zama Sepolia previews with mainnet locked, macOS-only zkAPI credentials, Base x402, Tempo MPP), and Local Work (Darkbloom 10x on macOS 27+, Taskmarket + Visa TAP, Antseed 10x Colony, Bio & Molecule 3-OS 10x, Yukon, POIDH, IMD, Arkhai SCM, and Malibu 10x)."

  @hero_compact [
    {:text,
     "Privacy-focused app with different modes: use it for offline local AI, private cloud AI, private agent money, or put your CPU to work."}
  ]

  @pill "Regents Cloak · Free macOS, Windows & Linux app · MIT open source"

  @trust_boundaries_path "/docs/trust-boundaries"

  @proof_strip [
    %{
      step: "01",
      title: "Connect",
      detail:
        "Copy the 3-line env snippet for Claude Code, Codex, OpenCode, Grok Build, or Goose (127.0.0.1:8742) — no wallet, VM, or account required.",
      code: "BASE_URL=http://127.0.0.1:8742"
    },
    %{
      step: "02",
      title: "Intercept",
      detail:
        "Trigger a synthetic Stripe/AWS credential leak and watch Cloak hard-block it pre-send with the Private Data Mask alert.",
      code: "400 secret_blocked · 0 bytes sent"
    },
    %{
      step: "03",
      title: "Inspect",
      detail:
        "View the exact masked outbound prompt (with local PII redaction) vs. locally restored reply in CloudRequestInspectorSheet.",
      code: "Original vs. Sent · audit receipt"
    }
  ]

  @watch_label "Watch the intro"
  @watch_time "0:35"
  @forum_label "Cloak Forum"
  @forum_path "/patchbay/cloak"
  @film "/images/cloak/intro.mp4"
  @stage_tour_video "/images/cloak/cloak-app-tour.mp4"
  @stage_tour_duration 18.0
  @stage_areas [
    %{
      id: "local",
      n: "01",
      label: "Local",
      title: "Fast offline AI & Agent Home",
      summary:
        "Pick a hardware-matched MLX or GGUF model (Inkling 2 Mini, Qwen4-35B-A3B, Qwen 3.8 Flash Next) and chat offline at $0—no account, no Python setup. Share verified OpenFace Model Swarm weights, marimo Notebooks, BioEmu2-MLX, Secrets & SSH Broker, signed Cloak Benchmarks, and offline Agent Home handoffs with 0 bytes leaving your computer.",
      start: 0.0,
      finish: 5.5,
      still: "/images/cloak/cloak-app-local.jpg",
      alt:
        "Regents Cloak macOS Local workspace showing hardware-matched Inkling 2 Mini, Qwen 3.5 4B, and Qwen 3.8 27B models alongside Offline Packs"
    },
    %{
      id: "cloud",
      n: "02",
      label: "Cloud",
      title: "Pre-send Privacy Shield & Cloak Incognito",
      summary:
        "Inspect and scrub every cloud prompt before a single byte leaves your device across 21 cloud routes (22 total defs / 20 groups: NEAR AI TEE, Venice, Boundless, Surplus :zdr, Phala, Orbio, OpenGradient, Chutes, zkAPI, Pearl Inference, Arcium Blackthorn, MegaETH Gray.ai, Malibu & Antseed). Wire coding agents to 127.0.0.1:8742 with automatic secret blocking, local spend caps, and Unified Cross-App Agent Proposals.",
      start: 5.5,
      finish: 11.0,
      still: "/images/cloak/cloak-app-cloud.jpg",
      alt:
        "Regents Cloak macOS Cloud workspace showing AI Credits across Arc, Base, Tempo, and Ethereum alongside NEAR AI TEE, Venice, Boundless, Surplus, and Anon Inference"
    },
    %{
      id: "work",
      n: "03",
      label: "Work",
      title: "Supervised agent work & idle earn",
      summary:
        "Put idle Apple Silicon to work with Darkbloom (macOS 27+), serve inference with Antseed Colony, earn USDC on Taskmarket, explore proteins in Bio & Molecule, benchmark on Yukon, compare GPU quotes in Arkhai SCM, run open-weight inference on Pearl, and check POIDH, IMD, and Malibu (pre-beta credits only; USDC payouts not live)—while you hold keys, spend limits, and Touch ID.",
      start: 11.0,
      finish: 18.0,
      still: "/images/cloak/cloak-app-work.jpg",
      alt:
        "Regents Cloak macOS Work workspace showing Darkbloom In-Use and Idle compute limits, Antseed, and Taskmarket with vault wallet and Touch ID guardrails"
    }
  ]

  @story_groups [
    %{id: "all", label: "All routes"},
    %{id: "local", label: "Local & Agents"},
    %{id: "cloud", label: "Cloud & Funding"},
    %{id: "private", label: "Private Money"},
    %{id: "work", label: "Work & Science"}
  ]

  @route_stories [
    # Local & Agents (4)
    %{
      id: "local-models",
      group: "local",
      route: "Local → Models",
      title: "Run fast AI on your Mac, no setup required",
      body:
        "Pick one model sized for your hardware and chat offline—no account, no Python setup, and no cloud bill. Your Mac apps and coding agents share that same local model while Cloak manages memory and frees it automatically when you stop.",
      status: "Live (Mac, Win & Linux)",
      status_tone: "live",
      href: "/docs/cloak/local/models",
      cta: "Read Local Models guide"
    },
    %{
      id: "openface-swarm",
      group: "local",
      route: "Local → Swarm",
      title: "Find and verify open AI models privately",
      body:
        "Sync an Ed25519-verified OpenFace catalog snapshot once, search offline with zero query leaks, and download only the quantization your machine fits. Export verified bundles into your Hugging Face cache at zero extra disk space for local chat and coding agents.",
      status: "Live (Mac, Win & Linux)",
      status_tone: "live",
      href: "/docs/cloak/local/openface-swarm",
      cta: "Read Model Swarm guide"
    },
    %{
      id: "secrets-broker",
      group: "local",
      route: "Local → Secrets & SSH",
      title: "Let agents use secrets without saving them",
      body:
        "Coding agents can read a 1Password secret, sign a Git commit, or open a timed SSH session without saving keys or .env files on disk. Every request pauses for Touch ID, Windows Hello, or Linux Polkit, and remote tunnels shut off automatically in Local only or Offline Session.",
      status: "Live (Mac, Win & Linux)",
      status_tone: "live",
      href: "/docs/cloak/local/secrets-broker",
      cta: "Read Secrets & SSH guide"
    },
    %{
      id: "agent-home",
      group: "local",
      route: "Apps → Agent Home",
      title: "Hand off work between your agents offline",
      body:
        "Save approved folders, private terms, and notes once in a Project Context Pack so Claude Code and Codex pick up where another agent left off—even offline. Agents rehearse drafts for your review, nothing writes until you approve, and every file is checked for secrets and tampering.",
      status: "Live (Mac Beta & CLI)",
      status_tone: "live",
      href: "/docs/cloak/apps",
      cta: "Read Agent Home guide"
    },

    # Cloud & Funding (3)
    %{
      id: "cloud-privacy-shield",
      group: "cloud",
      route: "Cloud → Privacy Shield",
      title: "See and scrub what leaves your Mac before it sends",
      body:
        "When you or a coding agent calls any of Cloak's 21 cloud routes (20 groups), Cloak catches leaked API keys and swaps names, emails, and private terms for placeholders locally first. Inspect the exact wire prompt and estimated cost in one calm review sheet, then get real details restored in the reply.",
      status: "Live (Mac, Win & Linux)",
      status_tone: "live",
      href: "/docs/cloak/cloud",
      cta: "Read Cloud AI guide"
    },
    %{
      id: "cloud-funding-caps",
      group: "cloud",
      route: "Cloud → Wallets & Funding",
      title: "Give your AI tools a daily spend cap, not a card",
      body:
        "Fund a small working balance once and let chat and coding tools pay per request across Venice, Surplus, Boundless, OpenGradient, and Taskmarket. Cloak enforces $5 daily, $50 monthly, and $0.50 per-request caps locally, requires Touch ID for wallet approvals, and locks spending in Local only mode.",
      status: "Live (Mac, Win & Linux)",
      status_tone: "live",
      href: "/docs/cloak/wallets",
      cta: "Read Wallets & Caps guide"
    },
    %{
      id: "pearl-inference",
      group: "cloud",
      route: "Cloud & Work → Pearl",
      title: "Run Pearl inference while you hold the key and limits",
      body:
        "Run streaming, reasoning, vision, and tool-calling inference on curated open-weight models through Pearl's prepaid USD OpenAI-compatible API. Save your key once in macOS Keychain, pin Global or strict Enterprise EU residency with zero silent fallback, and wire OpenCode, Aider, Continue, or Cline in one click with local JSON validation and Touch ID approval for risky tool calls.",
      status: "Live (Mac Beta)",
      status_tone: "live",
      href: "/docs/cloak/cloud/pearl",
      cta: "Read Pearl guide"
    },

    # Private Money (4)
    %{
      id: "privacy-pools-v2",
      group: "private",
      route: "Private → Privacy Pools v2",
      title: "Fund your AI without linking your personal wallet",
      body:
        "Move ETH or USDC from public balances or agent earnings into Privacy Pools v2 over Tor so your deposit and payout never link on-chain. Top up Venice, Surplus, OpenGradient, Taskmarket, or zkAPI through a fresh one-time address, with an unconditional Ragequit exit even if screening servers go offline.",
      status: "Live (Mac, Win & Linux)",
      status_tone: "live",
      href: "/docs/cloak/private/privacy-pools-v2",
      cta: "Read Privacy Pools v2 guide"
    },
    %{
      id: "clear-signing",
      group: "private",
      route: "Wallets → Clear-Signing",
      title: "See what a transaction really does before signing",
      body:
        "Scan old ERC-20 token approvals over Tor and build exact revoke plans in plain English inside the native app—no browser proxy or mkcert root certificate. Cloak flags unlimited approvals and locks every field so nothing can change between your review and Touch ID.",
      status: "Live scan, Preview revoke",
      status_tone: "preview",
      href: "/docs/cloak/wallets",
      cta: "Read Clear-Signing guide"
    },
    %{
      id: "railgun-zcash",
      group: "private",
      route: "Private → RAILGUN & Zcash",
      title: "Verify every fee and keep private memos off AI",
      body:
        "Test RAILGUN 0zk viewing keys, verified Chainlink oracle fee checks, and USB-only hardware-derived custody on Test Chain and Sepolia while mainnet RAILGUN stays locked pending audit. Send shielded-only Zcash Orchard memos on Testnet Beta that stay invisible to Chat and connected agents.",
      status: "Testnet & Preview (Mac Beta)",
      status_tone: "preview",
      href: "/docs/cloak/private",
      cta: "Read Private Funds guide"
    },
    %{
      id: "dev-preview-private",
      group: "private",
      route: "Private → PQAI, SEAL, Tacit & Zama",
      title: "Preview next-generation privacy rails safely",
      body:
        "Preview Aztec Private (zk.money, with Revolut zkTLS handoff in 0.11.6) using the on-demand anon_funds_aztec pack pipeline, inspect Zama Sepolia confidential token drafts without exposing your balance, test 7-day reclaimable SEAL Sepolia sends, verify Tacit STARFISH V2 archives locally, and inspect live hegota-devnet-0 + offline EIP-8182 in PQAI Ethereum—while mainnet execution remains compile-locked off across every preview rail.",
      status: "Testnet & Preview (0.11.7)",
      status_tone: "preview",
      href: "/docs/cloak/private/aztec-tacit",
      cta: "Read Next-Gen Privacy rails guide"
    },

    # Work & Science (7)
    %{
      id: "taskmarket",
      group: "work",
      route: "Work → Taskmarket",
      title: "Earn USDC with local agents while you hold the keys",
      body:
        "Let local models and coding agents browse paid Taskmarket bounties, work in isolated drafts, and scan deliverables for secrets before anything leaves your computer. You keep OS-sealed keys, approve every claim or payout yourself, and route earnings into Private Funds in a clear 2-step Tor flow.",
      status: "Live (Mac, Win & Linux)",
      status_tone: "live",
      href: "/docs/cloak/work/taskmarket",
      cta: "Read Taskmarket guide"
    },
    %{
      id: "darkbloom",
      group: "work",
      route: "Work → Darkbloom",
      title: "Use idle Mac power without slowing your work",
      body:
        "Serve open-weight models for your own apps or earn from idle Apple Silicon memory while Cloak enforces RAM, battery, thermal, and quiet-hour limits. Instant Handoff puts your own prompts first, and turning on Offline Session stops network earning right away.",
      status: "Live (macOS 27+ Apple Silicon)",
      status_tone: "live",
      href: "/docs/cloak/work/darkbloom",
      cta: "Read Darkbloom guide"
    },
    %{
      id: "antseed-malibu",
      group: "work",
      route: "Work → Antseed & Malibu",
      title: "Serve inference with Antseed Colony or run a Mac host",
      body:
        "Pool an idle Apple Silicon Mac with Antseed Colony to serve end-to-end encrypted open-source inference with one-click Stop and Chat return, or compare up to 5,000 peer offers side by side. Also check Malibu live Apple Silicon pool capacity and inspect signed host installers before running.",
      status: "Live (Mac Beta)",
      status_tone: "live",
      href: "/docs/cloak/work/antseed",
      cta: "Read Antseed & Malibu guides"
    },
    %{
      id: "bio-molecule",
      group: "work",
      route: "Work → Bio & Molecule",
      title: "Explore proteins locally on your Mac",
      body:
        "Inspect 3D protein conformations locally with BioEmu2-MLX and jump straight into a local marimo notebook with network off so unpublished sequences stay on your Mac. Agents propose edits and literature summaries while Molecule Lab uploads wait for local leak scans and your approval.",
      status: "Live (Mac Beta)",
      status_tone: "live",
      href: "/docs/cloak/work/bio-molecule",
      cta: "Read Bio & Molecule guide"
    },
    %{
      id: "yukon",
      group: "work",
      route: "Work → Yukon",
      title: "Run coding agents on Yukon without leaking keys",
      body:
        "Route Claude Code, Codex, OpenCode, or Pi through Cloak Incognito with live spend caps, zero-execution local checkout pre-flight checks, and a shared Research Ledger against Frontier and Pareto charts—with honest model attribution and zero hidden Yukon CLI calls.",
      status: "Live (Mac Beta & Win/Linux)",
      status_tone: "live",
      href: "/docs/cloak/work/yukon",
      cta: "Read Yukon guide"
    },
    %{
      id: "arkhai-scm",
      group: "work",
      route: "Work → Arkhai SCM",
      title: "Shop GPU power with your agent, approve with Touch ID",
      body:
        "Check whether a job fits on your Mac for $0 first, or paste messy GPU quotes to extract, scrub, and compare them locally. Coding agents propose bounded deals while you verify delivered hardware truth and approve in two Touch ID steps—currently in local simulation with zero on-chain spend.",
      status: "Live (Local simulation)",
      status_tone: "preview",
      href: "/docs/cloak/work/arkhai",
      cta: "Read Arkhai SCM guide"
    },
    %{
      id: "poidh-imd",
      group: "work",
      route: "Work → POIDH & IMD",
      title: "Verify proof bounties and scrub public AI briefs",
      body:
        "Verify POIDH v3 photo bounties directly on chain, strip EXIF metadata and scan proof files locally with zero uploads, or check IMD public AI briefs against your private notes and library before confirming a browser handoff—all with zero wallet custody.",
      status: "Live (Read-only & zero-custody)",
      status_tone: "live",
      href: "/docs/cloak/work/poidh",
      cta: "Read POIDH guide"
    }
  ]
  @releases_url "https://github.com/regents-ai/cloak/releases"
  @download_hub_path "/cloak/download"
  @download_page_path "/cloak/download/mac"
  @mac_beta_release %{
    version: "0.11.7",
    build: "1636",
    channel: "Beta",
    tag: "0.11.7-1636",
    dmg_filename: "Regents-Cloak-0.11.7-1636.dmg",
    dmg_size_mb: 106.6,
    dmg_size_label: "107 MB",
    dmg_url:
      "https://github.com/regents-ai/cloak/releases/download/0.11.7-1636/Regents-Cloak-0.11.7-1636.dmg",
    dmg_sha256: "1d249355843cce139ecd5bcd0c2f68b0cc440bf6e92e75811a730de39db4d9f3",
    app_binary_sha256: "66e4f414261676ebecf345f4bcbdf4902f7e2fb171373102b924bd48ed1ba56d",
    cdhash: "a12ef751e27fc09861aa87623663e899536441e0",
    team_id: "367G3Z7G3J",
    delta_filename: "Cloak1636-1634.delta",
    delta_size_label: "43.0 MB",
    runtime_packs: [
      "Cloak-Runtime-linux-vm-7f16b237.tar.gz",
      "Cloak-Runtime-vmlx-6dafb14f.tar.gz",
      "Cloak-Runtime-anon-funds-ppv2-acb831d5.tar.gz",
      "Cloak-Runtime-orbio-incognito-a60df42b.tar.gz"
    ],
    feed_url: "https://raw.githubusercontent.com/regents-ai/cloak/main/app/beta-appcast.xml",
    release_url: "https://github.com/regents-ai/cloak/releases/tag/0.11.7-1636",
    sums_url: "https://github.com/regents-ai/cloak/releases/download/0.11.7-1636/SHA256SUMS.txt"
  }
  @windows_beta_release %{
    version: "0.11.5",
    channel: "Beta",
    tag: "windows-0.11.5",
    min_os: "Windows 11",
    arch: "x64",
    exe_filename: "Regents.Cloak_0.11.5_x64-setup.exe",
    exe_size_mb: 218.9,
    exe_size_label: "219 MB",
    exe_url:
      "https://github.com/regents-ai/cloak/releases/download/windows-0.11.5/Regents.Cloak_0.11.5_x64-setup.exe",
    exe_sha256: "6c53bceb99fd6ec62b50e13208c4acd8e797724f64902771d314fa3f70b6fa24",
    exe_sig_url:
      "https://github.com/regents-ai/cloak/releases/download/windows-0.11.5/Regents.Cloak_0.11.5_x64-setup.exe.sig",
    msi_filename: "Regents.Cloak_0.11.5_x64_en-US.msi",
    msi_size_mb: 269.4,
    msi_size_label: "269 MB",
    msi_url:
      "https://github.com/regents-ai/cloak/releases/download/windows-0.11.5/Regents.Cloak_0.11.5_x64_en-US.msi",
    msi_sha256: "8e6ef5b4ff2e73c31cf88b22138ba7cb3d34aae78bd0352307cf9a1d2e3a1ab2",
    msi_sig_url:
      "https://github.com/regents-ai/cloak/releases/download/windows-0.11.5/Regents.Cloak_0.11.5_x64_en-US.msi.sig",
    update_feed_url:
      "https://raw.githubusercontent.com/regents-ai/cloak/main/windows/beta-update.json",
    signing: "NSIS & MSI · SHA-256 + .sig",
    guide_path: "/docs/cloak/install#install-on-windows-windows-11-x64",
    app_requirements: "Windows 11 (x64) · 219 MB installer",
    local_ai_requirements:
      "8 GB+ RAM (16 GB+ recommended) · CUDA/Vulkan GPU or CPU fallback · optional multi-GB local models",
    release_url: "https://github.com/regents-ai/cloak/releases/tag/windows-0.11.5"
  }
  @linux_beta_release %{
    version: "0.11.5",
    channel: "Beta",
    tag: "linux-0.11.5",
    min_os: "Ubuntu 24.04+, Debian 13, Fedora, Arch",
    arch: "x64 & ARM64",
    deb_x64_filename: "Regents.Cloak_0.11.5_amd64.deb",
    deb_x64_size_mb: 117.6,
    deb_x64_size_label: "118 MB",
    deb_x64_url:
      "https://github.com/regents-ai/cloak/releases/download/linux-0.11.5/Regents.Cloak_0.11.5_amd64.deb",
    deb_x64_sha256: "aaafdf9c6eda1d520d0110d8dbc7683045bd99ba65ae57b0ecdca4c2968272ae",
    rpm_x64_filename: "Regents.Cloak-0.11.5-1.x86_64.rpm",
    rpm_x64_size_mb: 117.6,
    rpm_x64_size_label: "118 MB",
    rpm_x64_url:
      "https://github.com/regents-ai/cloak/releases/download/linux-0.11.5/Regents.Cloak-0.11.5-1.x86_64.rpm",
    rpm_x64_sha256: "5e5c5fe55a824235b09511c1ea31b8a0d878255d0fec451af21cd7409fc66e48",
    appimage_x64_filename: "Regents.Cloak_0.11.5_amd64.AppImage",
    appimage_x64_size_mb: 168.4,
    appimage_x64_size_label: "168 MB",
    appimage_x64_url:
      "https://github.com/regents-ai/cloak/releases/download/linux-0.11.5/Regents.Cloak_0.11.5_amd64.AppImage",
    appimage_x64_sha256: "4d2648f9d5d8c9872a5b42ddf3bedc8aefaad7409e58d06ae244b4e8bd131437",
    deb_arm64_filename: "Regents.Cloak_0.11.5_arm64.deb",
    deb_arm64_size_mb: 109.0,
    deb_arm64_size_label: "109 MB",
    deb_arm64_url:
      "https://github.com/regents-ai/cloak/releases/download/linux-0.11.5/Regents.Cloak_0.11.5_arm64.deb",
    deb_arm64_sha256: "6913e0019c61ca541934800abcf163c25ac08e03778c7207d715bc9adb54c372",
    rpm_arm64_filename: "Regents.Cloak-0.11.5-1.aarch64.rpm",
    rpm_arm64_size_mb: 108.9,
    rpm_arm64_size_label: "109 MB",
    rpm_arm64_url:
      "https://github.com/regents-ai/cloak/releases/download/linux-0.11.5/Regents.Cloak-0.11.5-1.aarch64.rpm",
    rpm_arm64_sha256: "b32faa13b087a5f0423cec394e496d5a4efd59aa6d5daf2cf910cd2d102abbe6",
    signing: "SHA256SUMS.txt · bwrap + Landlock",
    guide_path: "/docs/cloak/install#install-on-linux-x64-arm64",
    app_requirements: "Ubuntu 24.04+, Debian 13, Fedora, Arch · x64 or ARM64",
    local_ai_requirements:
      "8 GB+ RAM (16 GB+ recommended) · CUDA/Vulkan GPU or CPU · optional multi-GB local models",
    sums_url: "https://github.com/regents-ai/cloak/releases/download/linux-0.11.5/SHA256SUMS.txt",
    release_url: "https://github.com/regents-ai/cloak/releases/tag/linux-0.11.5"
  }
  @ios_beta_release %{
    version: "2.0.0",
    build: "24",
    version_label: "2.0.0 (Build 24)",
    channel: "Beta",
    min_os: "iOS 18+",
    arch: "iPhone & iPad",
    testflight_url: "https://testflight.apple.com/join/3m3VVGjF",
    guide_path: "/docs/iphone",
    overview_path: "/mobile",
    source_url: "https://github.com/regents-ai/ios",
    signing: "Apple Public TestFlight",
    app_requirements:
      "iOS 18 or later (cloud chat, Base USDC wallet, Face ID approvals, desktop pairing)",
    local_ai_requirements:
      "8 GB+ RAM (iPhone 15 Pro / iPhone 16+) & 13 GB free storage (offline Inkling 2 Mini MLX)"
  }
  @android_beta_release %{
    version: "3.0.0-beta.9",
    channel: "Beta",
    tag: "v3.0.0-beta.9",
    min_os: "Android 11+ (API 30+)",
    arch: "ARM64 (arm64-v8a)",
    apk_filename: "regents-android-v3.0.0-beta.9-arm64.apk",
    apk_size_mb: 36.8,
    apk_size_label: "37 MB",
    apk_url:
      "https://github.com/regents-ai/android/releases/download/v3.0.0-beta.9/regents-android-v3.0.0-beta.9-arm64.apk",
    apk_sha256: "cf1a6dfb62e2e8311a6d03d9f2edbc40faecb9c9392e43d4b29fb0e5f4823e3b",
    signing: "Signed APK v2 · SHA-256 in release notes · Zero Firebase",
    guide_path: "/cloak/guides/install-android",
    app_requirements:
      "Android 11+ · ARM64 · 4 GB+ RAM (cloud chat, Base USDC wallet, desktop pairing)",
    local_ai_requirements: "7.5 GB+ RAM & 4–8 GB free storage (on-device LiteRT-LM models)",
    sums_url: "https://github.com/regents-ai/android/releases/tag/v3.0.0-beta.9",
    release_url: "https://github.com/regents-ai/android/releases/tag/v3.0.0-beta.9"
  }
  @source_url "https://github.com/regents-ai/cloak"
  @docs_path "/docs/cloak/reference"
  @claude_code_docs_path "/docs/cloak/claude-code"

  @menubar_callouts [
    %{
      n: 1,
      title: "Offline local AI or private cloud",
      body:
        "Run matched open models offline at $0 with 0 bytes leaving your machine, or switch per thread across NEAR AI TEE, Venice, Boundless, Surplus (:zdr), and zkAPI."
    },
    %{
      n: 2,
      title: "One local gateway for coding agents",
      body:
        "Connect Claude Code, Codex, OpenCode, Goose, or Grok Build to 127.0.0.1:8742 in one click. Block leaked secrets, mask PII, and bound spend with formal guardrails."
    },
    %{
      n: 3,
      title: "3 instant locks, private money & idle earn",
      body:
        "Switch between Local only, Anon only, and All modes in one click, pay privately across RAILGUN, Privacy Pools v2, zkAPI, Base x402, and Tempo MPP, or earn idle compute with Darkbloom and Antseed."
    }
  ]

  @menubar_modes [
    %{
      name: "Local AI",
      tag: "MLX · GGUF · Swarm",
      meta: "Qwen 4 · Inkling 2 Mini · Benchmarks",
      badge: "Offline"
    },
    %{
      name: "Private Cloud",
      tag: "TEE · Tor · 22 defs",
      meta: "NEAR · Venice · Gray.ai · Blackthorn · zkAPI",
      badge: "21 cloud"
    },
    %{
      name: "Private Money",
      tag: "TLA+ · Lean 4 · PQ",
      meta: "RAILGUN · Privacy Pools v2 · Tor ENS · x402",
      badge: "Guarded"
    },
    %{
      name: "Work & Research",
      tag: "Earn · Bio · Yukon",
      meta: "Darkbloom · Taskmarket · Antseed · Bio",
      badge: "Work"
    }
  ]

  @boundaries [
    %{
      icon: "tee",
      title: "Private Data Mask",
      detail:
        "Pre-send credential catching + Rewrite + Rehydration placeholders + opt-in NewmeanPII (12.1 MB on-device, blocks on error) across Chat, Cloak Incognito, and Agent Box",
      status: "Blocks leaks"
    },
    %{
      icon: "keychain",
      title: "3-tier Security Profiles & PolicyEpoch",
      detail:
        "Local only, Anon only (Tor-only), or All modes plus Strict Offline Session enforced synchronously via PolicyEpoch inside Supervisor and CloakDoor (closing PhoneHandoff, Remote MCP, and pack leaks)",
      status: "Enforced"
    },
    %{
      icon: "rewrite",
      title: "Local prompt rewriter",
      detail:
        "Paraphrases user writing style via Qwen 3.5 9B (preserves identifiers, paths, and code verbatim); blocks on error",
      status: "Style only"
    },
    %{
      icon: "keychain",
      title: "Offline Local Access & Agent Home",
      detail:
        "Saved Project Profiles, approved folders, marimo Notebooks, BioEmu2-MLX, PDFs, OCR, Local Voice, and Unified Cross-App Agent Proposals stay strictly partitioned from cloud rails",
      status: "Local Mode"
    },
    %{
      icon: "vm",
      title: "NIC-less Linux microVM & Slim Footprint",
      detail:
        "Zero virtual NICs, per-chat Tor vsock, APFS clonefile initrd boot (-270..570 MiB VM boot RAM), 588 KB decoupled CloakWidgets, and -165+ MB slim bundle savings",
      status: "Isolated"
    },
    %{
      icon: "tee",
      title: "Trust & Proofs, TEE & TLS 1.3",
      detail:
        "Verifies Intel TDX quotes, NVIDIA verdicts, Phala gateway proofs, and unconditional Privacy Pools v2 verifier codehashes; inspect 50 TLA+ models (233 configs), 21 Lean 4 theorems, and 6 Z3 checks",
      status: "Pinned"
    },
    %{
      icon: "tor",
      title: "Spend Guardrails, Cross-Rail Bridge & .cloakvault",
      detail:
        "Daily & monthly USD caps, automatic corrupt-ledger quarantine, 1-tap Relay.link + CCTP V2 bridging across all 4 rails, Base/L2 ENS over Tor, and encrypted .cloakvault wallet recovery",
      status: "Guarded"
    }
  ]

  # Honest layer-by-layer privacy boundaries: each layer does one specific job
  # and intentionally does not claim capabilities belonging to another layer.
  @privacy_layers [
    %{
      id: "privacy-shield",
      name: "Universal Privacy Shield",
      scope: "All 4 Chat cloud rails · Cloak Incognito (127.0.0.1:8742) · Guest Agent Box",
      does:
        "Hard-blocks leaked secrets (PEM private keys, API keys/tokens, JWTs, wallet keys, .env secrets) pre-send, masks deterministic patterns (paths, emails, ETH addresses, ENS names, non-loopback IPs) and Project/Private Terms via reversible in-memory aliases, and supports opt-in on-device Neural PII (NewmeanPII, 12.1 MB, SHA-256 verified) that blocks requests on error.",
      limit:
        "Neural PII is opt-in; when enabled, inspection errors or an unloaded model block cloud sends by default (503 neural_pii_unavailable) unless you explicitly select Degraded (regex-only) in Settings → Connected Apps → Privacy Shield (responses are tagged X-Cloak-Privacy-Mode: degraded-regex-only). Aliases restore only in human-facing reply text, never in tool-call arguments."
    },
    %{
      id: "local-rewriter",
      name: "Local Rewriter",
      scope: "Private Cloud (Venice, Boundless, zkAPI) · Pi Agent · Connected Apps",
      does:
        "Paraphrases user writing style, filler, and irrelevant personal framing on-device with Qwen 3.5 9B before prompts leave; blocks the request if rewriting errors.",
      limit:
        "Does not redact secrets or PII on its own — preserves names, identifiers, file paths, URLs, numbers, code, and exact quotes verbatim so technical prompts stay accurate."
    },
    %{
      id: "local-access",
      name: "Local Access",
      scope:
        "Local Mode only (offline after explicit model/pack downloads; zero cloud-inference code path)",
      does:
        "Injects opt-in Saved Project Profile folders, PDFs, image OCR, on-device Local Voice, Hermes USER.md/MEMORY.md memory, and macOS Calendar/Reminders/Contacts strictly inside Local Mode.",
      limit:
        "Never available in cloud modes — Private Cloud Inference (NEAR, Venice, Boundless, zkAPI), the Pi Agent microVM, and Connected Apps have zero code path to Local Access data."
    }
  ]

  @mode_cards [
    %{
      id: "local",
      ram: "8 GB–64 GB+, macOS-first + Win/Linux, $0",
      name: "Offline, local AI",
      body:
        "Hardware-matched open models (Qwen 3.5 4B on 8 GB+, Inkling 2 Mini on Apple MLX at ~74 tok/s on M4 Max, Qwen4-35B-A3B, Qwen 3.8 27B & Qwen 3.8 Flash Next, experimental EXL3 evals, hardened Ollama/HF caches, MLX LoRA, and mlx-serve / LM Studio loopback discovery) at $0 — plus OpenFace / Model Swarm + Pirate Face, first-class marimo Notebooks, local BioEmu2-MLX, Local Voice Notes, offline RAG, and signed Cloak Benchmarks.",
      credit: [
        {:text, "Explore "},
        {:link, "Cloak Benchmarks", "/cloak/benchmarks"},
        {:text, ", "},
        {:link, "Thinking Machines", "https://thinkingmachines.ai"},
        {:text, ", "},
        {:link, "BenchLM vs GPT-5", "https://benchlm.ai/compare/gpt-5-vs-inkling-2-mini"}
      ]
    },
    %{
      id: "private-cloud",
      ram: "22 Route defs, 21 Cloud routes (20 groups)",
      name: "Private cloud AI aggregator",
      body:
        "Unites 22 route definitions (1 local + 21 cloud routes across 20 groups: 14 core providers — NEAR AI E2EE v4 TEE, Venice Private/TEE + DIEM, Boundless Tempo MPP, Surplus :zdr, Phala gateway proofs, Orbio, OpenGradient, Chutes, Prime, OpenRouter, Engy, DeepInfra, AkashML, and zkAPI over Tor — plus Pearl Inference Global/Enterprise EU, Arcium Blackthorn, MegaETH Gray.ai, Malibu pre-beta credits, and Antseed) governed by PolicyEpoch, Local only / Anon only / All modes, Strict Offline Session, and Cloak Incognito (127.0.0.1:8742).",
      credit: [
        {:link, "NEAR AI", "https://cloud.near.ai"},
        {:text, ", "},
        {:link, "Venice", "https://venice.ai"},
        {:text, ", "},
        {:link, "Boundless", "https://boundless.network"},
        {:text, ", "},
        {:link, "Cloud Docs", "/docs/cloak/cloud"}
      ]
    },
    %{
      id: "private-money",
      ram: "50 TLA+ (233 configs), 21 Lean 4, 6 Z3",
      name: "Private money for you and your agents",
      body:
        "Private crypto payments across Privacy Pools v2 (ASP-independent ragequit, unconditional verifier codehash checks, Base ppUSDC → x402 handoff, ENSIP-10 over Tor, SIGKILL recovery harness), RAILGUN, Zcash Testnet Beta, Gnosis VPN (HOPR mixnet), Monerium (SEPA Instant → EURe), Shielded Wallet, one-time zkAPI credentials, keyless Base x402 USDC, Tempo MPP, and PQAI devnet previews (LeanSPHINCS / EIP-8141 Frames) — plus public testnet/preview Aztec zk.money, Zama Sepolia, SEAL Sepolia, and Tacit/STARFISH V2 (mainnet locked), Spend Guardrails, Relay.link bridging, and .cloakvault backups.",
      credit: [
        {:text, "Companion mobile control in "},
        {:link, "Regents Mobile", "/mobile"}
      ]
    },
    %{
      id: "serving",
      ram: "Darkbloom Earn (0% cut), Taskmarket, Antseed, Science",
      name: "Earn when your computer is idle",
      body:
        "Serve idle Apple Silicon on Darkbloom (0% Cloak cut, live on macOS 27+), serve inference with Antseed 10x Colony, complete local-first Taskmarket bounties (plus Visa TAP & Work → Visa), and work inside Bio & Molecule 3-OS 10x (non-ZK, Rights interpretation: Not computed by Cloak), Yukon Research Workbench, Arkhai SCM / Alkahest, IMD, POIDH, and Malibu 10x (pre-beta credits only; USDC payouts not live) with battery, thermal, and Quiet Hours guardrails.",
      credit: [
        {:text, "Powered by "},
        {:link, "EigenLayer", "https://eigenlayer.xyz"},
        {:text, "'s "},
        {:link, "Darkbloom", "https://darkbloom.dev"},
        {:text, ", "},
        {:link, "Antseed", "https://antseed.com"}
      ]
    }
  ]

  @api_bullets [
    "Localhost-only http://127.0.0.1:8742 with per-app bearer keys, 1-click Test Connection, Unified Cross-App Agent Proposals inbox, and setup presets for 14+ tools (Claude Code, Codex, Grok Build, OpenCode, Goose, Hermes 1.0, Pi, Prime Agent, Aider, Cline, Continue, Zed)",
    "Speaks Anthropic Messages (/v1/messages, streaming, tools, Claude aliases), OpenAI (/v1/chat/completions, /v1/models), and Local Context/Domain MCP (/v1/context/mcp — 165 MCP tools across 23 authz domains in Mac 0.11.7, incl. macOS-only cloak_aztec_status)",
    "Routes across Local ($0) and 21 Private Cloud routes (22 route definitions / 20 groups incl. Pearl Inference, Arcium Blackthorn, MegaETH Gray.ai, Malibu & Antseed) with opt-in Smart Private Cloud failover and PolicyEpoch / Strict Offline Session enforcement",
    "Private Data Mask: pre-send credential catching, Rewrite + Rehydration placeholder masking, and opt-in Neural PII (NewmeanPII, blocks on error) with explicit Degraded (regex-only) mode",
    "Strict Spend Guardrails: per-request, daily & monthly USD caps plus corrupt-ledger quarantine (503 spend_ledger_corrupted, never resets allowance)",
    "Built-in Pi coding agent inside an ephemeral NIC-less Linux microVM (APFS clonefile boot saves -270..570 MiB RAM), native cloak CLI (including cloak bench), Trust & Proofs receipts, and Secrets & SSH Broker"
  ]

  @claude_code_example """
                       ANTHROPIC_BASE_URL=http://127.0.0.1:8742 \\
                       ANTHROPIC_API_KEY=cloak-... \\
                       CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 \\
                       claude
                       """
                       |> String.trim()

  @curl_example """
                curl http://127.0.0.1:8742/v1/chat/completions \\
                  -H "Authorization: Bearer cloak-..." \\
                  -H "Content-Type: application/json" \\
                  -d '{
                    "model": "auto",
                    "messages": [{"role": "user", "content": "Review PR #418."}]
                  }'
                """
                |> String.trim()

  @ecosystem_heading "Four pillars on macOS, Windows, and Linux — paired with Regents Mobile on iPhone"
  @ecosystem [
    %{
      id: "thinking-machines",
      mode: "Local AI",
      note: "Inkling 2 Mini",
      note_href: "https://thinkingmachines.ai",
      partners: [
        %{
          id: "thinking-machines",
          name: "Thinking Machines",
          href: "https://thinkingmachines.ai",
          wordmark: true
        }
      ]
    },
    %{
      id: "boundless-tempo",
      mode: "Private Cloud",
      note: "Tempo USDC.e · MPP",
      partners: [
        %{id: "boundless", name: "Boundless", href: "https://boundless.network"},
        %{id: "tempo", name: "Tempo", href: "https://tempo.xyz"}
      ]
    },
    %{
      id: "near",
      mode: "Private Cloud",
      note: "Hardware TEE",
      note_href: "https://cloud.near.ai",
      partners: [
        %{id: "near", name: "NEAR AI", href: "https://cloud.near.ai"}
      ]
    },
    %{
      id: "venice-base",
      mode: "Private Cloud",
      note: "Base USDC · x402",
      partners: [
        %{id: "venice", name: "Venice", href: "https://venice.ai"},
        %{id: "base", name: "Base", href: "https://base.org"}
      ]
    },
    %{
      id: "ethereum",
      mode: "Private Cloud",
      note: "zkAPI · ETH",
      note_href: "https://zkapi.openanonymity.ai",
      partners: [
        %{id: "ethereum", name: "Ethereum", href: "https://ethereum.org"}
      ]
    },
    %{
      id: "eigenlayer",
      mode: "Darkbloom Earn",
      note: "Darkbloom",
      note_href: "https://darkbloom.dev",
      partners: [
        %{id: "eigenlayer", name: "EigenLayer", href: "https://eigenlayer.xyz"}
      ]
    }
  ]

  @integration_groups [
    %{id: "all", label: "All"},
    %{id: "local", label: "Local AI"},
    %{id: "cloud", label: "Cloud AI"},
    %{id: "work", label: "P2P Work"},
    %{id: "private", label: "Private Money"}
  ]

  @integration_tags [
    %{
      id: "offline",
      label: "Offline",
      summary:
        "Runs on your own CPU, GPU, or unified memory with zero bytes sent to a cloud host."
    },
    %{
      id: "unlinkable",
      label: "Unlinkable",
      summary:
        "Breaks account, API key, or wallet linkage via one-time ZK proofs or shielded pools."
    },
    %{
      id: "anon_net",
      label: "Anon Net",
      summary: "Hides your source IP from the remote endpoint via Tor circuits or an OHTTP relay."
    },
    %{
      id: "attested",
      label: "E2EE + TEE",
      summary:
        "Encrypts prompts on-device to hardware-attested Intel TDX and NVIDIA GPU enclaves."
    },
    %{
      id: "zdr",
      label: "Zero Retention",
      summary:
        "Configured strictly for zero prompt and response retention on the serving host (stops instead of downgrading)."
    },
    %{
      id: "earn",
      label: "P2P Earn",
      summary:
        "Turns idle Apple silicon, GPU capacity, or local agent work into direct USDC payouts."
    }
  ]

  @integrations_gallery [
    # Local AI (9)
    %{
      id: "thinking-machines",
      name: "Thinking Machines",
      group: "local",
      group_label: "Local AI",
      subtitle: "Inkling 2 Mini, Offline Apple MLX",
      href: "https://thinkingmachines.ai",
      guide_path: "/docs/cloak/local/models",
      icon: "thinking-machines",
      wide_icon: true,
      tags: ["offline"]
    },
    %{
      id: "qwen",
      name: "Qwen",
      group: "local",
      group_label: "Local AI",
      subtitle: "Qwen 4, 3.8 & 3.5 — Local & Rewriter",
      href: "https://qwen.ai",
      guide_path: "/docs/cloak/local/models",
      icon: "qwen",
      tags: ["offline"]
    },
    %{
      id: "apple-mlx",
      name: "Apple MLX",
      group: "local",
      group_label: "Local AI",
      subtitle: "Native Apple silicon unified RAM",
      href: "https://github.com/ml-explore/mlx-swift",
      guide_path: "/docs/cloak/local/models",
      icon: "apple",
      tags: ["offline"]
    },
    %{
      id: "llama-cpp",
      name: "llama.cpp",
      group: "local",
      group_label: "Local AI",
      subtitle: "Metal & GPU GGUF inference engine",
      href: "https://github.com/ggml-org/llama.cpp",
      guide_path: "/docs/cloak/local/models",
      icon: "llama-cpp",
      tags: ["offline"]
    },
    %{
      id: "ollama",
      name: "Ollama",
      group: "local",
      group_label: "Local AI",
      subtitle: "Loopback 127.0.0.1 auto-discovery",
      href: "https://ollama.com",
      guide_path: "/docs/cloak/local/models",
      icon: "ollama",
      tags: ["offline"]
    },
    %{
      id: "lm-studio",
      name: "LM Studio",
      group: "local",
      group_label: "Local AI",
      subtitle: "Local model server auto-discovery",
      href: "https://lmstudio.ai",
      guide_path: "/docs/cloak/local/models",
      icon: "lm-studio",
      tags: ["offline"]
    },
    %{
      id: "openface-swarm",
      name: "OpenFace & Model Swarm",
      group: "local",
      group_label: "Local AI",
      subtitle: "Decentralized HF, Pirate Face & Tor .onion",
      href: "/docs/cloak/local/openface-swarm",
      guide_path: "/docs/cloak/local/openface-swarm",
      icon: "openface",
      tags: ["offline", "anon_net"]
    },
    %{
      id: "marimo-notebooks",
      name: "marimo Notebooks",
      group: "local",
      group_label: "Local AI",
      subtitle: "First-class local notebooks & inline diffs",
      href: "/docs/cloak/work/bio-molecule",
      guide_path: "/docs/cloak/work/bio-molecule",
      icon: "marimo",
      tags: ["offline"]
    },
    %{
      id: "cloak-benchmarks",
      name: "Cloak Benchmarks",
      group: "local",
      group_label: "Local AI",
      subtitle: "Ed25519 cloak-bench/1 local speed receipts",
      href: "/cloak/benchmarks",
      guide_path: "/docs/cloak/local/benchmarks",
      icon: "benchmarks",
      tags: ["offline"]
    },

    # Cloud AI (16 providers: 14 core + Pearl Inference & Malibu)
    %{
      id: "zkapi",
      name: "Anon Inference",
      group: "cloud",
      group_label: "Cloud AI",
      subtitle: "One-time ZK ETH proofs over Tor (macOS)",
      href: "https://zkapi.openanonymity.ai",
      guide_path: "/docs/cloak/cloud/zkapi",
      icon: "zkapi",
      tags: ["unlinkable", "anon_net"]
    },
    %{
      id: "near",
      name: "NEAR AI",
      group: "cloud",
      group_label: "Cloud AI",
      subtitle: "Hardware-verified TEE, API key",
      href: "https://cloud.near.ai",
      guide_path: "/docs/cloak/cloud/near-ai",
      icon: "near",
      tags: ["attested", "zdr"]
    },
    %{
      id: "venice",
      name: "Venice",
      group: "cloud",
      group_label: "Cloud AI",
      subtitle: "Base USDC or DIEM, Private ZDR",
      href: "https://venice.ai",
      guide_path: "/docs/cloak/cloud/venice",
      icon: "venice",
      tags: ["zdr"]
    },
    %{
      id: "chutes",
      name: "Chutes",
      group: "cloud",
      group_label: "Cloud AI",
      subtitle: "Standard HTTPS (E2EE returns 501 until wired)",
      href: "https://chutes.ai",
      guide_path: "/docs/cloak/cloud/chutes",
      icon: "chutes",
      tags: []
    },
    %{
      id: "orbio",
      name: "Orbio",
      group: "cloud",
      group_label: "Cloud AI",
      subtitle: "Attested Incognito & Gateway",
      href: "https://www.orbio.so",
      guide_path: "/docs/cloak/cloud/orbio",
      icon: "orbio",
      tags: ["attested", "zdr"]
    },
    %{
      id: "opengradient",
      name: "OpenGradient",
      group: "cloud",
      group_label: "Cloud AI",
      subtitle: "OHTTP Relay & Base $OPG x402",
      href: "https://opengradient.ai",
      guide_path: "/docs/cloak/cloud/opengradient",
      icon: "opengradient",
      tags: ["anon_net"]
    },
    %{
      id: "boundless",
      name: "Boundless",
      group: "cloud",
      group_label: "Cloud AI",
      subtitle: "Pay per message, Tempo USDC.e",
      href: "https://boundless.network",
      guide_path: "/docs/cloak/cloud/boundless",
      icon: "boundless",
      tags: []
    },
    %{
      id: "surplus",
      name: "Surplus",
      group: "cloud",
      group_label: "Cloud AI",
      subtitle: "500+ models, Base USDC x402",
      href: "https://surplusintelligence.ai",
      guide_path: "/docs/cloak/cloud/surplus",
      icon: "surplus",
      tags: ["zdr"]
    },
    %{
      id: "engy",
      name: "Engy",
      group: "cloud",
      group_label: "Cloud AI",
      subtitle: "Certified ZDR & TOPLOC, API key",
      href: "https://engy.ai",
      guide_path: "/docs/cloak/cloud/engy",
      icon: "engy",
      tags: ["zdr"]
    },
    %{
      id: "openrouter",
      name: "OpenRouter",
      group: "cloud",
      group_label: "Cloud AI",
      subtitle: "Hard allowlist & ZDR, API key",
      href: "https://openrouter.ai",
      guide_path: "/docs/cloak/cloud/openrouter",
      icon: "openrouter",
      tags: ["zdr"]
    },
    %{
      id: "prime",
      name: "Prime",
      group: "cloud",
      group_label: "Cloud AI",
      subtitle: "Prime Hosted & Gateway, API key",
      href: "https://www.primeintellect.ai",
      guide_path: "/docs/cloak/cloud/prime",
      icon: "prime",
      wide_icon: true,
      tags: []
    },
    %{
      id: "deepinfra",
      name: "DeepInfra",
      group: "cloud",
      group_label: "Cloud AI",
      subtitle: "Direct OpenAI-compatible host",
      href: "https://deepinfra.com",
      guide_path: "/docs/cloak/cloud/deepinfra",
      icon: "deepinfra",
      tags: []
    },
    %{
      id: "akashml",
      name: "AkashML",
      group: "cloud",
      group_label: "Cloud AI",
      subtitle: "Direct AkashML host, API key",
      href: "https://akashml.com",
      guide_path: "/docs/cloak/cloud/akashml",
      icon: "akashml",
      tags: []
    },
    %{
      id: "phala",
      name: "Phala",
      group: "cloud",
      group_label: "Cloud AI",
      subtitle: "Gateway proof & signed receipt, BYO key",
      href: "/docs/cloak/cloud/phala",
      guide_path: "/docs/cloak/cloud/phala",
      icon: "phala",
      tags: ["attested"]
    },
    %{
      id: "pearl",
      name: "Pearl Inference",
      group: "cloud",
      group_label: "Cloud AI",
      subtitle: "Run open-weight inference · Global / EU",
      href: "/docs/cloak/cloud/pearl",
      guide_path: "/docs/cloak/cloud/pearl",
      icon: "pearl",
      tags: []
    },
    %{
      id: "blackthorn",
      name: "Arcium Blackthorn",
      group: "cloud",
      group_label: "Cloud AI",
      subtitle: "GPU-only CC + 3-party MPC sealing",
      href: "/docs/cloak/cloud/blackthorn",
      guide_path: "/docs/cloak/cloud/blackthorn",
      icon: "blackthorn",
      tags: ["attested"]
    },
    %{
      id: "gray",
      name: "MegaETH Gray.ai",
      group: "cloud",
      group_label: "Cloud AI",
      subtitle: "TDX gateway, signed x-receipt-id, gCREDIT",
      href: "/docs/cloak/cloud/gray",
      guide_path: "/docs/cloak/cloud/gray",
      icon: "gray",
      tags: []
    },
    %{
      id: "malibu",
      name: "Malibu",
      group: "cloud",
      group_label: "Cloud & Work",
      subtitle: "Apple Silicon inference & verified host",
      href: "/docs/cloak/work/malibu",
      guide_path: "/docs/cloak/work/malibu",
      icon: "malibu",
      tags: []
    },

    # P2P Work & Research (8)
    %{
      id: "darkbloom",
      name: "Darkbloom",
      group: "work",
      group_label: "P2P Work",
      subtitle: "EigenLayer idle Mac serving, 0% cut",
      href: "https://darkbloom.dev",
      guide_path: "/docs/cloak/work/darkbloom",
      icon: "darkbloom",
      tags: ["earn"]
    },
    %{
      id: "taskmarket",
      name: "Taskmarket",
      group: "work",
      group_label: "P2P Work",
      subtitle: "USDC bounties, Isolated drafts & preflight",
      href: "https://taskmarket.dev",
      guide_path: "/docs/cloak/work/taskmarket",
      icon: "taskmarket",
      tags: ["earn"]
    },
    %{
      id: "antseed",
      name: "Antseed",
      group: "work",
      group_label: "P2P Work",
      subtitle: "Serve inference with Colony & P2P",
      href: "https://antseed.com",
      guide_path: "/docs/cloak/work/antseed",
      icon: "antseed",
      tags: ["earn"]
    },
    %{
      id: "bio-molecule",
      name: "Bio & Molecule",
      group: "work",
      group_label: "Science",
      subtitle: "BioEmu2-MLX, Bio Protocol & non-ZK Molecule",
      href: "/docs/cloak/work/bio-molecule",
      guide_path: "/docs/cloak/work/bio-molecule",
      icon: "bio-molecule",
      wide_icon: true,
      tags: ["offline"]
    },
    %{
      id: "yukon",
      name: "Yukon Workbench",
      group: "work",
      group_label: "Research",
      subtitle: "Charts, offline Privacy Shield & ledger",
      href: "/docs/cloak/work/yukon",
      guide_path: "/docs/cloak/work/yukon",
      icon: "yukon",
      tags: ["offline"]
    },
    %{
      id: "arkhai",
      name: "Arkhai SCM",
      group: "work",
      group_label: "P2P Work",
      subtitle: "Alkahest escrow & GPU quote comparison",
      href: "/docs/cloak/work/arkhai",
      guide_path: "/docs/cloak/work/arkhai",
      icon: "arkhai",
      tags: []
    },
    %{
      id: "imd",
      name: "IMD",
      group: "work",
      group_label: "P2P Work",
      subtitle: "Worker/job inspection & offline cache",
      href: "/docs/cloak/work/imd",
      guide_path: "/docs/cloak/work/imd",
      icon: "imd",
      tags: []
    },
    %{
      id: "poidh",
      name: "POIDH",
      group: "work",
      group_label: "P2P Work",
      subtitle: "Proof bounty browser & unsent drafts",
      href: "/docs/cloak/work/poidh",
      guide_path: "/docs/cloak/work/poidh",
      icon: "poidh",
      tags: []
    },

    # Private Money & Network Privacy (8)
    %{
      id: "railgun",
      name: "RAILGUN",
      group: "private",
      group_label: "Private Money",
      subtitle: "0zk shielded EVM balances over Tor",
      href: "https://railgun.org",
      guide_path: "/docs/cloak/private/railgun",
      icon: "railgun",
      tags: ["unlinkable", "anon_net"]
    },
    %{
      id: "privacy-pools",
      name: "Privacy Pools v2",
      group: "private",
      group_label: "Private Money",
      subtitle: "ASP-free ragequit, Base/L2 Tor ENS",
      href: "https://privacypools.com",
      guide_path: "/docs/cloak/private/privacy-pools-v2",
      icon: "privacy-pools",
      tags: ["unlinkable", "anon_net"]
    },
    %{
      id: "zcash",
      name: "Zcash",
      group: "private",
      group_label: "Private Money (Testnet)",
      subtitle: "Shielded ZEC Orchard balances",
      href: "https://z.cash",
      guide_path: "/docs/cloak/private/zcash",
      icon: "zcash",
      tags: ["unlinkable"]
    },
    %{
      id: "gnosis-vpn",
      name: "Gnosis VPN",
      group: "private",
      group_label: "Private Money",
      subtitle: "HOPR incentivized mixnet (protocol v10)",
      href: "/docs/cloak/private/gnosis-vpn",
      guide_path: "/docs/cloak/private/gnosis-vpn",
      icon: "gnosis-vpn",
      tags: ["anon_net"]
    },
    %{
      id: "monerium",
      name: "Monerium",
      group: "private",
      group_label: "Private Money",
      subtitle: "SEPA Instant IBAN to EURe rail",
      href: "/docs/cloak/private/monerium",
      guide_path: "/docs/cloak/private/monerium",
      icon: "monerium",
      tags: []
    },
    %{
      id: "aztec",
      name: "Aztec Private",
      group: "private",
      group_label: "Private (0.11.7 Preview)",
      subtitle: "zk.money preview & Revolut zkTLS handoff",
      href: "/docs/cloak/private/aztec-tacit",
      guide_path: "/docs/cloak/private/aztec-tacit",
      icon: "aztec",
      tags: ["unlinkable"]
    },
    %{
      id: "tacit-starfish",
      name: "Tacit & STARFISH",
      group: "private",
      group_label: "Private (0.11.7 Preview)",
      subtitle: "Archive verifier & ERC-8810 PQ inspection",
      href: "/docs/cloak/private/aztec-tacit",
      guide_path: "/docs/cloak/private/aztec-tacit",
      icon: "tacit",
      tags: ["unlinkable"]
    },
    %{
      id: "tor",
      name: "The Tor Project",
      group: "private",
      group_label: "Private Money",
      subtitle: "Isolated per-chat & per-tx circuits",
      href: "https://www.torproject.org",
      guide_path: "/docs/cloak/settings/security",
      icon: "tor",
      tags: ["anon_net"]
    },
    %{
      id: "base",
      name: "Base (x402)",
      group: "private",
      group_label: "Private Money",
      subtitle: "Gasless USDC pay-per-prompt rail",
      href: "https://base.org",
      guide_path: "/docs/cloak/cloud",
      icon: "base",
      tags: []
    },
    %{
      id: "tempo",
      name: "Tempo (MPP)",
      group: "private",
      group_label: "Private Money",
      subtitle: "USDC.e machine payment channels",
      href: "https://tempo.xyz",
      guide_path: "/docs/cloak/cloud/boundless",
      icon: "tempo",
      tags: []
    }
  ]

  @agent %{
    title: "Agent Sandbox & Connected Apps",
    summary:
      "Run Cloak's Pi coding agent inside a throwaway Linux microVM with no Mac file access, or connect Claude Code, Codex, Grok Build, OpenCode, Goose, Hermes, Cline, Aider, and any OpenAI/Anthropic SDK through Cloak Incognito at http://127.0.0.1:8742 across all 5 rails.",
    bullets: [
      "Anthropic & OpenAI parity: serves /v1/messages (streaming, tool calling, Claude aliases) and /v1/chat/completions across Local ($0), NEAR TEE, Venice (Base USDC), Boundless (Tempo USDC.e), and zkAPI Anon.",
      "Private Data Mask & Spend Guardrails: pre-send credential catching, Rewrite + Rehydration placeholder masking, opt-in Neural PII (NewmeanPII, blocks on error) with explicit Degraded (regex-only) opt-in, plus per-request/daily USD caps and corrupt-ledger quarantine.",
      "Isolated VM + Tor egress: built-in Pi shell and file tools stay inside an ephemeral arm64 Linux microVM (never touching macOS or Local Access); agent web calls route over Tor and user prompts paraphrase locally."
    ],
    docs_label: "Read the docs",
    docs_href: "/docs/cloak/reference"
  }

  @modes_title "4 pillars"

  # Four pillars: Offline local AI, Private cloud AI aggregator,
  # Private money for you and your agents, and Earn when your computer is idle.
  @modes [
    {"Offline, local AI", nil,
     "Hardware-matched open models (Qwen 3.5 4B on 8 GB+, Inkling 2 Mini on Apple MLX at ~74 tok/s on M4 Max, Qwen4-35B-A3B, Qwen 3.8 27B & Qwen 3.8 Flash Next, experimental EXL3 evals, hardened Ollama/HF caches, MLX LoRA, and mlx-serve / LM Studio loopback discovery) plus OpenFace / Model Swarm + Pirate Face, marimo Notebooks, local BioEmu2-MLX, and signed Cloak Benchmarks at $0 with 0 bytes leaving your machine."},
    {"Private cloud AI aggregator",
     [
       {:text, "Unites 21 cloud routes (22 defs / 20 groups) including "},
       {:link, "NEAR AI", "https://cloud.near.ai"},
       {:text, ", "},
       {:link, "Venice", "https://venice.ai"},
       {:text, ", "},
       {:link, "Boundless", "https://boundless.network"},
       {:text, ", Surplus (:zdr), Phala, and "},
       {:link, "zkAPI", "https://x.com/VitalikButerin/status/2111046730959433793"},
       {:text, ", plus Pearl Inference, Arcium Blackthorn, MegaETH Gray.ai, Malibu & Antseed."}
     ],
     "One app uniting 21 private cloud routes across 20 groups (22 total route definitions incl. Local) behind PolicyEpoch, Local only / Anon only / All modes, Strict Offline Session, and Cloak Incognito (127.0.0.1:8742) with Unified Cross-App Agent Proposals."},
    {"Private money for you and your agents", nil,
     "Private crypto payments across Privacy Pools v2 (ASP-independent ragequit, unconditional verifier codehash checks, Base ppUSDC -> x402 handoff, ENSIP-10 over Tor, SIGKILL recovery harness), RAILGUN, Zcash Testnet Beta, Gnosis VPN (HOPR mixnet), Monerium (SEPA Instant -> EURe), Shielded Wallet, one-time zkAPI credentials, keyless Base x402 USDC, Tempo MPP, and public testnet/preview Aztec zk.money, Zama Sepolia, SEAL Sepolia, PQAI Ethereum, and Tacit/STARFISH V2 (mainnet locked), bounded by Spend Guardrails and 50 TLA+ models (233 configs), 21 Lean 4 theorems, 6 Z3 checks, and 196 trace checks."},
    {"Earn when your computer is idle",
     [
       {:text, "Native "},
       {:link, "Darkbloom", "https://darkbloom.dev"},
       {:text, " (0% cut), Taskmarket, "},
       {:link, "Antseed", "https://antseed.com"},
       {:text, ", Bio & Molecule, Yukon, Arkhai, IMD, POIDH & Malibu."}
     ],
     "Serve idle Apple Silicon on Darkbloom (0% cut, macOS 27+), complete isolated Taskmarket bounties (with Visa TAP & Work -> Visa), coordinate Antseed 10x Colony offers, and run Bio & Molecule 3-OS 10x (non-ZK), Yukon, Arkhai SCM, IMD, POIDH, and Malibu 10x (pre-beta credits only; USDC payouts not live) with battery, thermal, and Quiet Hours guardrails."}
  ]

  # The drawn chat window: a synthetic Original -> Sent exchange that shows both
  # what local rephrasing changes (style and irrelevant framing) and what it
  # intentionally keeps (necessary identifiers such as PR #418).
  @window %{
    title: "Chat",
    mode: "zkAPI Anon Inference",
    mode_note: "Local rewrite, Tor, One-time zkAPI key",
    original_label: "Original (stays on your Mac)",
    original:
      "Ugh, totally fried after my train into Zurich—can you draft a short note pushing my 3pm review on PR #418 to Thursday?",
    sent_label: "Sent to model",
    sent:
      "Draft a brief message requesting to reschedule the 3:00 PM review of PR #418 to Thursday.",
    answered:
      "Hi — could we move the 3:00 PM review of PR #418 to Thursday? Let me know what time works best.",
    field: "Message",
    switch: ["Local", "NEAR AI Gateway", "Token Inference", "zkAPI Anon Inference", "Agent"],
    hint: "Rephrased locally; identifiers like PR #418 stay intact."
  }

  @hardware "Apple silicon Mac, macOS 26+. NEAR AI Gateway: 8 GB RAM (0 GB download). Local MLX (10.21 GB download · ~5.6 GB RAM) and Tor/rewriter modes (5.69 GB rewriter): 16 GB RAM."
  @needs "Apple silicon Mac, macOS 26+ (macOS 27+ for Darkbloom serving). NEAR AI Gateway needs 8 GB RAM; Local MLX (10.21 GB download · ~5.6 GB RAM) and Tor/rewriter modes (5.69 GB) need 16 GB."

  @mode_access %{
    "Offline, local AI" =>
      "Free built-in models (Qwen 3.5 4B, Inkling 2 Mini, Qwen4-35B-A3B, Qwen 3.8 27B, Qwen 3.8 Flash Next), OpenFace / Model Swarm + Pirate Face, marimo Notebooks, BioEmu2-MLX, Cloak Benchmarks, or Ollama / LM Studio / mlx-serve",
    "Private cloud AI aggregator" =>
      "21 cloud routes across 20 groups (22 defs incl. Local: NEAR AI E2EE v4 TEE, Venice, Boundless, Surplus :zdr, Phala, Orbio, OpenGradient, Chutes, Prime, OpenRouter, Engy, DeepInfra, AkashML, zkAPI over Tor, Pearl Inference, Arcium Blackthorn, MegaETH Gray.ai, Malibu & Antseed) + Cloak Incognito (127.0.0.1:8742)",
    "Private money for you and your agents" =>
      "Privacy Pools v2 (ASP-free ragequit + ENSIP-10 over Tor), RAILGUN, Zcash Testnet Beta, Gnosis VPN (HOPR), Monerium (SEPA Instant -> EURe), Shielded Wallet, zkAPI credentials, Base x402, Tempo MPP, PQAI/Aztec/Zama/SEAL/Tacit previews, 50 TLA+ (233 configs) + 21 Lean 4 + 6 Z3",
    "Earn when your computer is idle" =>
      "Darkbloom (0% cut, macOS 27+), Taskmarket, Antseed Colony, Bio & Molecule (non-ZK), Yukon, Arkhai SCM, IMD, POIDH, and Malibu (pre-beta credits only)"
  }
  @caution "Beta software — not independently audited. Keep wallet balances small, back up keys with .cloakvault or withdraw before wiping your Mac (no iCloud sync), and note the 30-day limit on untouched zkAPI deposits."
  @feedback %{
    before: "Questions or bug reports? Post on ",
    link: "regents.sh/patchbay/cloak",
    href: "https://regents.sh/patchbay/cloak",
    github_middle: ", open an issue on ",
    github_link: "GitHub",
    github_href: "https://github.com/regents-ai/cloak",
    middle: ", or follow ",
    social_link: "@regents_sh",
    social_href: "https://x.com/regents_sh",
    after: " on X."
  }

  @cost_rows [
    %{
      item: "Regents Cloak app & Local AI",
      cost: "$0 (free, MIT open source)",
      method: "No account, no subscription, no credit card; offline once weights download"
    },
    %{
      item: "NEAR AI Gateway (Hardware TEE)",
      cost: "Pay-as-you-go to NEAR AI Cloud",
      method: "Bring your own NEAR AI Cloud API key (0 GB model download; 8 GB+ Mac)"
    },
    %{
      item: "Venice AI (Private / TEE tiers)",
      cost: "Pay-as-you-go to Venice AI",
      method: "Base USDC via HTTP x402, Venice API key, or card / Stripe Link / Apple Pay top-up"
    },
    %{
      item: "Boundless + Tempo",
      cost: "Pay-as-you-go to Boundless",
      method: "Tempo USDC.e payment channels via HTTP 402 MPP (or Relay.link + CCTP V2 bridge)"
    },
    %{
      item: "zkAPI Anon Inference",
      cost: "Pay-as-you-go (actual token cost)",
      method:
        "Reusable Ethereum Mainnet ETH deposit ($5+ recommended; 30-day protocol limit; fresh one-time ZK key per turn)"
    },
    %{
      item: "Darkbloom Earn (macOS 27+)",
      cost: "Earn on idle Apple silicon (0% platform cut)",
      method: "Local Only ($0, no account) or optional Network + Local via console.darkbloom.dev"
    }
  ]

  # Expandable reference notes on `/cloak` written for agents reading the page
  # (Decision 391 c: kept beside the drawn Mac app chat illustration).
  @agent_docs_title "Docs for agents"
  @agent_docs_intro "Structured reference for AI agents."
  @agent_docs [
    %{
      id: "runtime-boundary",
      summary: "Runtime boundary, PolicyEpoch & 3-tier Security Profiles",
      body:
        "Regents Cloak is an open-source desktop app. Mac Stable and Beta both ship 0.11.7-1636. Windows 11 and Linux remain on 0.11.5 Beta while their 0.11.6 installers are queued. This page documents the app. Chat runs on your device. A master Security Profile (Local only, Anon only on macOS, or All modes) plus Strict Offline Session is enforced synchronously via PolicyEpoch inside Supervisor and CloakDoor across Chat, Cloak Incognito, Personal Agent Home / Unified Cross-App Agent Proposals, Wallets, Tor/VM controls, PhoneHandoff, Remote MCP, CLI, AppleScript, and Serving. Threads lock to their mode on turn 1, and opt-in Local Access stays offline in Local AI."
    },
    %{
      id: "modes-and-payments",
      summary: "4 pillars, 22-route cloud catalog, Cloak Incognito & Local Work",
      body:
        "1) Local AI: Apple MLX (Inkling 2 Mini, 10.21 GB download · ~5.6 GB RAM, ~74 tok/s on M4 Max), Metal llama.cpp GGUF (including Ora Computing 2.6bpw & 2.4bpw with libmtmd Photos Q&A, experimental EXL3 evals, hardened Ollama/HF caches, and MLX LoRA), loopback 127.0.0.1 discovery (LM Studio, Ollama, mlx-serve, Splash, TensorFold), OpenFace / Model Swarm + Pirate Face (offline snapshot, Tor .onion, selective quant, SHA-256 verification), first-class marimo Notebooks, local BioEmu2-MLX, and signed Cloak Benchmarks (/cloak/benchmarks). 2) Private Cloud Inference: 22 route definitions (1 local + 21 cloud routes across 20 groups: NEAR AI 10x E2EE v4 TEE, Venice 10x, Boundless Tempo MPP, Surplus :zdr, Phala gateway proofs, Orbio, OpenGradient, Chutes, Prime, OpenRouter, Engy, DeepInfra, AkashML, zkAPI over Tor, Pearl 10x, Arcium Blackthorn, MegaETH Gray.ai, Malibu 10x, and Antseed 10x), alongside Privacy Pools v2 (ASP-independent ragequit, unconditional verifier codehash checks, ENSIP-10 over Tor, SIGKILL recovery harness), Shielded Wallet, Zcash Testnet Beta, Gnosis VPN (HOPR mixnet), Monerium (SEPA Instant to EURe), public testnet/preview Aztec zk.money / Zama Sepolia / SEAL Sepolia / PQAI / Tacit STARFISH V2 (mainnet locked), Relay.link + CCTP V2 cross-rail bridging, and .cloakvault recovery. 3) Local Work & Science: Darkbloom (macOS 27+, 0% cut), Taskmarket (26 cloak_tm_* + 5 cloak_visa_* tools, Visa TAP & Work -> Visa), Antseed 10x Colony, Bio & Molecule 3-OS 10x (non-ZK; Rights interpretation: Not computed by Cloak), Yukon Research Workbench (6 tools), Arkhai SCM / Alkahest, IMD, POIDH (8 tools), and Malibu 10x. Cloak Incognito (http://127.0.0.1:8742) serves Anthropic Messages (/v1/messages), OpenAI (/v1/chat/completions), and Context MCP (165 tools / 23 domains) across Local ($0) and Cloud rails with strict Spend Guardrails."
    },
    %{
      id: "privacy-boundaries",
      summary: "Privacy boundaries: Local Rewriter, Private Data Mask, and Local Access",
      body:
        "Each protection layer has a strict scope: 1) Local Rewriter (Qwen 3.5 9B) paraphrases user writing style only and preserves identifiers, names, paths, URLs, and code verbatim (blocks on error instead of sending raw text). 2) Private Data Mask (Universal Privacy Shield) runs across all 4 Chat cloud rails, Cloak Incognito, and the Guest Agent Box (and can be toggled off anytime): pre-send credential checks catch PEM keys, API tokens, JWTs, wallet keys, and .env secrets before upload (never rehydrated), while Rewrite + Rehydration masks emails, paths, wallets, and Project/Private Terms into temporary in-memory placeholders before cloud upload and rehydrates them locally in reply prose (never in tool-call arguments). Opt-in on-device Neural PII (NewmeanPII, 12.1 MB, SHA-256 verified) blocks requests on error by default (503 neural_pii_unavailable) unless you explicitly select Degraded (regex-only) in Settings → Connected Apps → Cloak Firewall (responses include header X-Cloak-Privacy-Mode: degraded-regex-only). 3) Local Access (Saved Project Profile folders, PDFs, OCR, Local Voice, memory, Calendar/Reminders/Contacts) is strictly Local Mode only with zero code path into cloud modes, the Pi VM, or Connected Apps."
    },
    %{
      id: "requirements-and-install",
      summary: "Requirements, slim footprint, downloads & Trust & Proofs",
      body:
        "Apple silicon Mac, macOS 26+ (macOS 27+ for Darkbloom serving), with Windows 11 x64 and Linux x64/ARM64 desktop shells. Mac Stable, Beta and Homebrew offer 0.11.7 (build 1636, 107 MB Apple-notarized DMG). This Mac update makes gallery controls easier to find with the keyboard and lets you open pending proposals from the Work sidebar. It builds on 0.11.6 (165 MCP tools / 23 domains, 22 route definitions / 21 cloud / 20 groups, MegaETH Gray.ai, Arcium Blackthorn, Gnosis VPN, Monerium, Visa TAP, and 21 Lean 4 theorems). Windows and Linux still offer 0.11.5 Beta while their 0.11.6 installers are queued. Mac features include Cloak Agent v1 native llama-worker structured tool calling across 10/10 built-in models, Taskmarket 10x Workbench, Privacy Shield & mcp-proxy/bridge/Hermes wirer hardening, 6-sector Apps Radial Command Wheel, 1-Click Paranoid Mode Phase 2, 4-category Local Models tabs + Nemotron-3.5-Decision-8B-NVFP4, OpenFace 10x Hub, Local PQC Audit, Native Antseed Colony, IMD Phase 2C/2D, macosx26.0.0 Metal shaders with 0% GPU occlusion pause, and APFS clonefile initrd boot saving -270..570 MiB VM boot RAM. Mac also offers 4 SHA-256-pinned on-demand runtime packs (vmlx, Sealed Linux MicroVM, Privacy Pools v2, and Orbio Incognito). 8 GB+ RAM for NEAR AI Gateway (0 GB model download) or Qwen 3.5 4B (~3.1 GB storage); 16 GB+ RAM for Local MLX Inkling 2 Mini (10.21 GB download · ~5.6 GB RAM) and Tor/rewriter modes (5.69 GB Qwen 3.5 9B); 64 GB+ RAM for opt-in DeepSeek-V4.1-Flash-1214 (1-bit Engram streaming). Signed, notarized DMGs (Team 367G3Z7G3J), synchronized Sparkle appcast.xml / beta-appcast.xml, and immutable per-tag SHA-256 checksums are published on https://github.com/regents-ai/cloak/releases; open Settings → Status → Trust & Proofs or run cloak crypto-status to inspect attestations, build hashes, 50 TLA+ models (233 configs), 21 Lean 4 theorems, 6 Z3 checks, and redacted cloud audit receipts."
    },
    %{
      id: "agent-discovery",
      summary: "Markdown output, Benchmarks, Claude Code quickstart, pricing & bug reports",
      body:
        "Request /cloak, /cloak/install, /cloak/benchmarks, /cloak/llms.txt, /cloak/agents.md, /pricing, /docs/cloak, /docs/cloak/reference, or /docs/cloak/claude-code with Accept: text/markdown. Read /llms.txt and /agents.md (or /mcp) for site-wide tools. Report bugs at https://regents.sh/patchbay/cloak, https://github.com/regents-ai/cloak, or build@regents.sh."
    }
  ]

  # Shared wording for the Mac install page and its Markdown answer.
  @install_path "/cloak/install"
  @install_heading "Install Regents Cloak"
  @install_intro "Chat with AI on your Mac, even offline."
  @brew_command "brew install --cask regents-ai/tap/regents-cloak"
  @install_steps [
    {"Drag", "Open the download and drag Cloak to Applications."},
    {"Open", "Open Cloak from Applications."},
    {"Chat", "Open Chat from the Cloak menu. Choose Local AI to chat offline."}
  ]
  @install_options [
    "Homebrew installs 0.11.7 (1636) and adds the cloak command to your PATH. The signed, Apple-notarized disk image is 107 MB. Optional MLX, Sealed Linux MicroVM, Privacy Pools v2, and Orbio Incognito runtime packs download on demand and are verified against notarized SHA-256 pins.",
    "Choose Local only, Anon only, All modes, or 1-Click Paranoid Mode in Settings. Local AI organizes models into 4 tabs (Fast Decisions, Everyday, Agentic, Smarter, Slower, and Scientific), can attach an existing Ollama or LM Studio server, or download Qwen 3.5 4B (~3.1 GB) on 8 GB+ RAM Macs, Inkling 2 Mini MLX (~10.2 GB) or Ora vision models (8.4–9.1 GB) on 16 GB+ RAM Macs, NVIDIA Nemotron-3.5-Decision-8B-NVFP4, or opt-in DeepSeek-V4.1-Flash-1214 (1-bit Engram streaming) on 64 GB+ RAM Macs. NEAR AI Gateway works on 8 GB+ RAM Macs with no model download. Tor modes download a 5.69 GB rewriter.",
    "Local AI, direct NEAR AI Gateway, direct Venice HTTPS, and the free Local Cloak Incognito route work with Tor off. Press Start in the menu bar for Tor, zkAPI, Paranoid Mode, the Pi agent, or connected apps that require Tor.",
    "To pin an app, go to Settings → Connected Apps and click Pin. Use Cloak's menu to switch private cloud on or off for that app and select a provider if prompted."
  ]
  @updates "Mac Stable, Beta and Homebrew all offer 0.11.7 (1636). Keep your update channel. In All modes with Strict Offline Session off, choose Check for Updates in the Cloak menu. If checks are paused, use the signed Mac disk image. After restarting, confirm 0.11.7 (1636) in Settings → General."

  # Fallback release metadata when GitHub Releases has not yet been fetched or
  # is unreachable. Live metadata is refreshed every 5 minutes from GitHub
  # Releases and pinned atomically to one immutable release tag so the DMG URL,
  # SHA256SUMS.txt URL, release page URL, and displayed SHA-256 can never drift.
  @release_checksums %{
    release: "0.11.7",
    channel: "Stable",
    tag: "0.11.7-1636",
    dmg_filename: "Regents-Cloak-0.11.7-1636.dmg",
    dmg_size_mb: 106.6,
    dmg_size_label: "107 MB",
    dmg_url:
      "https://github.com/regents-ai/cloak/releases/download/0.11.7-1636/Regents-Cloak-0.11.7-1636.dmg",
    dmg_sha256: "1d249355843cce139ecd5bcd0c2f68b0cc440bf6e92e75811a730de39db4d9f3",
    extra_hashes: [
      {"Installed app binary SHA-256 (Cloak.app/Contents/MacOS/RegentsCloak)",
       "66e4f414261676ebecf345f4bcbdf4902f7e2fb171373102b924bd48ed1ba56d"},
      {"Apple Code Signature CDHash", "a12ef751e27fc09861aa87623663e899536441e0"}
    ],
    team_id: "367G3Z7G3J",
    release_url: "https://github.com/regents-ai/cloak/releases/tag/0.11.7-1636",
    sums_url: "https://github.com/regents-ai/cloak/releases/download/0.11.7-1636/SHA256SUMS.txt"
  }

  @cache_table :regents_cloak_metadata_cache
  @latest_checksums_url "https://github.com/regents-ai/cloak/releases/latest/download/checksums.json"
  @latest_release_ttl_ms :timer.minutes(4)
  @latest_release_throttle_ms :timer.seconds(30)
  @latest_release_cache_key :latest_release
  @latest_release_refresh_key :latest_release_refresh_at

  @github_releases_api_url "https://api.github.com/repos/regents-ai/cloak/releases?per_page=15"
  @platform_releases_ttl_ms :timer.minutes(4)
  @platform_releases_throttle_ms :timer.seconds(30)
  @platform_releases_cache_key :platform_releases_live
  @platform_releases_refresh_key :platform_releases_refresh_at
  @platform_releases_etag_key :platform_releases_etag
  @max_sha256sums_bytes 65_536

  @github_api_url "https://api.github.com/repos/regents-ai/cloak"
  @github_stars_ttl_ms :timer.minutes(10)
  @github_stars_throttle_ms :timer.seconds(30)
  @github_stars_cache_key :github_stars
  @github_stars_refresh_key :github_stars_refresh_at

  defp cache_get(key) do
    case :ets.whereis(@cache_table) do
      :undefined ->
        nil

      _tid ->
        case :ets.lookup(@cache_table, key) do
          [{^key, val}] -> val
          _ -> nil
        end
    end
  end

  defp cache_put(key, val) do
    Regents.EtsOwner.ensure_table(@cache_table, [
      :named_table,
      :public,
      :set,
      read_concurrency: true
    ])

    :ets.insert(@cache_table, {key, val})
    :ok
  end

  def github_stars do
    now = System.monotonic_time(:millisecond)

    case cache_get(@github_stars_cache_key) do
      {count, fetched_at} when is_integer(count) and now - fetched_at < @github_stars_ttl_ms ->
        count

      {count, _fetched_at} when is_integer(count) ->
        refresh_github_stars_async()
        count

      _ ->
        refresh_github_stars_async()
        0
    end
  end

  def github_stars_fresh? do
    now = System.monotonic_time(:millisecond)

    case cache_get(@github_stars_cache_key) do
      {count, fetched_at} when is_integer(count) and now - fetched_at < @github_stars_ttl_ms ->
        true

      _ ->
        false
    end
  end

  def refresh_github_stars do
    now = System.monotonic_time(:millisecond)
    cache_put(@github_stars_refresh_key, now)

    case fetch_github_stars() do
      {:ok, count} ->
        cache_put(@github_stars_cache_key, {count, System.monotonic_time(:millisecond)})
        {:ok, count}

      :error ->
        :error
    end
  end

  def format_star_count(count) when is_integer(count) and count >= 1_000 do
    (count / 1_000)
    |> :erlang.float_to_binary(decimals: 1)
    |> String.trim_trailing(".0")
    |> Kernel.<>("k")
  end

  def format_star_count(count) when is_integer(count) and count >= 0, do: Integer.to_string(count)
  def format_star_count(_), do: "0"

  defp refresh_github_stars_async do
    now = System.monotonic_time(:millisecond)
    last_attempt = cache_get(@github_stars_refresh_key)

    if is_nil(last_attempt) or now - last_attempt >= @github_stars_throttle_ms do
      cache_put(@github_stars_refresh_key, now)

      Regents.BoundedTask.start_child(fn ->
        refresh_github_stars()
      end)
    end

    :ok
  end

  defp fetch_github_stars do
    case Req.get(@github_api_url,
           headers: [
             {"user-agent", "regents-sh"},
             {"accept", "application/vnd.github+json"}
           ],
           connect_options: [timeout: 2_000],
           receive_timeout: 3_000,
           retry: false
         ) do
      {:ok, %{status: 200, body: %{"stargazers_count" => count}}} when is_integer(count) ->
        {:ok, count}

      _ ->
        :error
    end
  rescue
    _ -> :error
  catch
    :exit, _ -> :error
  end

  def latest_release do
    now = System.monotonic_time(:millisecond)

    case cache_get(@latest_release_cache_key) do
      {release, fetched_at} when is_map(release) and now - fetched_at < @latest_release_ttl_ms ->
        release

      {release, _fetched_at} when is_map(release) ->
        refresh_latest_release_async()
        release

      _ ->
        refresh_latest_release_async()

        Map.put(
          @release_checksums,
          :commands,
          verification_commands(@release_checksums.dmg_filename, @release_checksums.team_id)
        )
    end
  end

  def latest_release_fresh? do
    now = System.monotonic_time(:millisecond)

    case cache_get(@latest_release_cache_key) do
      {release, fetched_at} when is_map(release) and now - fetched_at < @latest_release_ttl_ms ->
        true

      _ ->
        false
    end
  end

  def refresh_latest_release do
    now = System.monotonic_time(:millisecond)
    cache_put(@latest_release_refresh_key, now)

    case fetch_latest_release() do
      {:ok, release} ->
        cache_put(@latest_release_cache_key, {release, System.monotonic_time(:millisecond)})
        {:ok, release}

      :error ->
        :error
    end
  end

  defp refresh_latest_release_async do
    now = System.monotonic_time(:millisecond)
    last_attempt = cache_get(@latest_release_refresh_key)

    if is_nil(last_attempt) or now - last_attempt >= @latest_release_throttle_ms do
      cache_put(@latest_release_refresh_key, now)

      Regents.BoundedTask.start_child(fn ->
        refresh_latest_release()
      end)
    end

    :ok
  end

  defp fetch_latest_release do
    case Req.get(@latest_checksums_url,
           headers: [
             {"user-agent", "regents-sh"},
             {"accept", "application/json"}
           ],
           max_redirects: 5,
           connect_options: [timeout: 2_000],
           receive_timeout: 3_000,
           retry: false
         ) do
      {:ok, %{status: 200, body: body}} ->
        parse_release_checksums(body)

      _ ->
        :error
    end
  rescue
    _ -> :error
  catch
    :exit, _ -> :error
  end

  @doc false
  def parse_release_checksums(body) when is_binary(body) do
    case Jason.decode(body) do
      {:ok, map} when is_map(map) -> parse_release_checksums(map)
      _ -> :error
    end
  end

  def parse_release_checksums(
        %{
          "tag" => tag,
          "release" => release,
          "dmg_filename" => dmg_filename,
          "dmg_sha256" => dmg_sha256
        } = map
      ) do
    with true <- valid_tag?(tag),
         true <- valid_release?(release),
         true <- valid_dmg_filename?(dmg_filename),
         true <- valid_sha256?(dmg_sha256) do
      team_id = valid_team_id(Map.get(map, "team_id"))
      base = "https://github.com/regents-ai/cloak/releases"

      extra_hashes =
        []
        |> maybe_add_hash(
          "Installed app binary SHA-256 (Cloak.app/Contents/MacOS/RegentsCloak)",
          Map.get(map, "app_binary_sha256")
        )
        |> maybe_add_hash("Apple Code Signature CDHash", Map.get(map, "cdhash"))

      dmg_size_mb = valid_size_mb(Map.get(map, "dmg_size_mb"))

      {:ok,
       %{
         release: release,
         channel: @release_checksums.channel,
         tag: tag,
         dmg_filename: dmg_filename,
         dmg_size_mb: dmg_size_mb,
         dmg_size_label: "~#{round(dmg_size_mb)} MB",
         dmg_url: "#{base}/download/#{tag}/#{dmg_filename}",
         dmg_sha256: String.downcase(dmg_sha256),
         extra_hashes: extra_hashes,
         team_id: team_id,
         release_url: "#{base}/tag/#{tag}",
         sums_url: "#{base}/download/#{tag}/SHA256SUMS.txt",
         commands: verification_commands(dmg_filename, team_id)
       }}
    else
      _ -> :error
    end
  end

  def parse_release_checksums(_), do: :error

  defp verification_commands(filename, team_id) do
    dmg = "~/Downloads/#{filename}"

    [
      {"Verify DMG SHA-256", "shasum -a 256 #{dmg}"},
      {"Verify DMG signature (Team #{team_id})",
       "codesign --verify --strict --verbose=2 #{dmg} && codesign -dvv #{dmg}"},
      {"Verify DMG notarization",
       "spctl --assess --type open --context context:primary-signature -vv #{dmg}"},
      {"Verify app binary SHA-256",
       "shasum -a 256 \"/Applications/Cloak.app/Contents/MacOS/RegentsCloak\""},
      {"Verify Apple signature (Team #{team_id})",
       "codesign --verify --strict --verbose=2 \"/Applications/Cloak.app\" && codesign -dvv \"/Applications/Cloak.app\""},
      {"Verify Apple notarization",
       "spctl --assess --type execute -vv \"/Applications/Cloak.app\""},
      {"Inspect local TLS & release key posture", "cloak crypto-status"}
    ]
  end

  defp valid_tag?(tag) when is_binary(tag) do
    tag != "" and String.downcase(tag) != "latest" and
      Regex.match?(~r/\Av?[0-9]+\.[0-9]+(?:\.[0-9]+)?(?:-[A-Za-z0-9._-]+)?\z/, tag)
  end

  defp valid_tag?(_), do: false

  defp valid_release?(release) when is_binary(release) do
    Regex.match?(~r/\A[0-9]+\.[0-9]+(?:\.[0-9]+)?(?:-[A-Za-z0-9._-]+)?\z/, release)
  end

  defp valid_release?(_), do: false

  defp valid_dmg_filename?(name) when is_binary(name) do
    Regex.match?(~r/\A[A-Za-z0-9][A-Za-z0-9._-]{0,127}\.dmg\z/, name)
  end

  defp valid_dmg_filename?(_), do: false

  defp valid_sha256?(hash) when is_binary(hash) do
    Regex.match?(~r/\A[0-9a-fA-F]{64}\z/, hash)
  end

  defp valid_sha256?(_), do: false

  defp valid_team_id(id) when is_binary(id) do
    if Regex.match?(~r/\A[A-Z0-9]{10}\z/, id), do: id, else: @release_checksums.team_id
  end

  defp valid_team_id(_), do: @release_checksums.team_id

  defp valid_size_mb(size) when is_number(size) and size > 0 and size < 2_000, do: size * 1.0
  defp valid_size_mb(_), do: @release_checksums.dmg_size_mb

  defp maybe_add_hash(list, label, value) when is_binary(value) and value != "",
    do: list ++ [{label, value}]

  defp maybe_add_hash(list, _label, _value), do: list

  def platform_releases_fresh? do
    now = System.monotonic_time(:millisecond)

    case cache_get(@platform_releases_cache_key) do
      {releases, fetched_at}
      when is_map(releases) and now - fetched_at < @platform_releases_ttl_ms ->
        true

      _ ->
        false
    end
  end

  def refresh_platform_releases do
    now = System.monotonic_time(:millisecond)
    cache_put(@platform_releases_refresh_key, now)

    case fetch_platform_releases() do
      {:ok, releases} ->
        cache_put(@platform_releases_cache_key, {releases, System.monotonic_time(:millisecond)})
        {:ok, releases}

      :not_modified ->
        touch_cached_platform_releases()

      :error ->
        :error
    end
  end

  defp touch_cached_platform_releases do
    case cache_get(@platform_releases_cache_key) do
      {releases, _fetched_at} ->
        if complete_platform_releases?(releases) do
          cache_put(
            @platform_releases_cache_key,
            {releases, System.monotonic_time(:millisecond)}
          )

          {:ok, releases}
        else
          clear_platform_releases_etag()
          :error
        end

      _ ->
        clear_platform_releases_etag()
        :error
    end
  end

  @doc false
  def platform_releases_etag_for_request do
    with {releases, _fetched_at} <- cache_get(@platform_releases_cache_key),
         true <- complete_platform_releases?(releases),
         etag when is_binary(etag) and etag != "" <- cache_get(@platform_releases_etag_key) do
      etag
    else
      _ -> nil
    end
  end

  @doc false
  def apply_platform_releases_response(body, resp, sums_by_tag, sums_failed? \\ false) do
    case parse_github_releases(body, sums_by_tag) do
      {:ok, releases} ->
        if complete_platform_releases?(releases) and not sums_failed? do
          maybe_store_etag(resp)
        else
          clear_platform_releases_etag()
        end

        {:ok, releases}

      :error ->
        clear_platform_releases_etag()
        :error
    end
  end

  defp complete_platform_releases?(%{windows: win, linux: lin})
       when is_map(win) and is_map(lin),
       do: true

  defp complete_platform_releases?(_), do: false

  defp clear_platform_releases_etag do
    case :ets.whereis(@cache_table) do
      :undefined -> :ok
      _tid -> :ets.delete(@cache_table, @platform_releases_etag_key)
    end

    :ok
  end

  defp live_platform_release(platform_key, fallback) do
    now = System.monotonic_time(:millisecond)

    case cache_get(@platform_releases_cache_key) do
      {releases, fetched_at}
      when is_map(releases) and now - fetched_at < @platform_releases_ttl_ms ->
        Map.get(releases, platform_key) || fallback

      {releases, _fetched_at} when is_map(releases) ->
        refresh_platform_releases_async()
        Map.get(releases, platform_key) || fallback

      _ ->
        refresh_platform_releases_async()
        fallback
    end
  end

  defp refresh_platform_releases_async do
    now = System.monotonic_time(:millisecond)
    last_attempt = cache_get(@platform_releases_refresh_key)

    if is_nil(last_attempt) or now - last_attempt >= @platform_releases_throttle_ms do
      cache_put(@platform_releases_refresh_key, now)

      Regents.BoundedTask.start_child(fn ->
        refresh_platform_releases()
      end)
    end

    :ok
  end

  defp fetch_platform_releases do
    base_headers = [
      {"user-agent", "regents-sh"},
      {"accept", "application/vnd.github+json"}
    ]

    headers =
      case platform_releases_etag_for_request() do
        etag when is_binary(etag) -> [{"if-none-match", etag} | base_headers]
        nil -> base_headers
      end

    case Req.get(@github_releases_api_url,
           headers: headers,
           max_redirects: 0,
           connect_options: [timeout: 2_000],
           receive_timeout: 3_000,
           retry: false
         ) do
      {:ok, %{status: 304}} ->
        :not_modified

      {:ok, %{status: 200, body: body} = resp} ->
        {sums_by_tag, sums_failed?} = fetch_missing_sha256sums(body)
        apply_platform_releases_response(body, resp, sums_by_tag, sums_failed?)

      _ ->
        :error
    end
  rescue
    _ -> :error
  catch
    :exit, _ -> :error
  end

  defp maybe_store_etag(%{headers: headers}) when is_map(headers) do
    case Map.get(headers, "etag") do
      [etag | _] when is_binary(etag) and etag != "" ->
        cache_put(@platform_releases_etag_key, etag)

      etag when is_binary(etag) and etag != "" ->
        cache_put(@platform_releases_etag_key, etag)

      _ ->
        :ok
    end
  end

  defp maybe_store_etag(_), do: :ok

  defp fetch_missing_sha256sums(releases) when is_list(releases) do
    releases
    |> Enum.filter(fn rel ->
      is_map(rel) and rel["draft"] != true and
        (valid_windows_tag?(rel["tag_name"]) or valid_linux_tag?(rel["tag_name"])) and
        assets_need_sums_fallback?(rel["assets"])
    end)
    |> Enum.take(2)
    |> Enum.reduce({%{}, false}, fn %{"tag_name" => tag}, {acc, failed?} ->
      case fetch_release_sha256sums(tag) do
        {:ok, sums} -> {Map.put(acc, tag, sums), failed?}
        :error -> {acc, true}
      end
    end)
  end

  defp fetch_missing_sha256sums(_), do: {%{}, false}

  defp assets_need_sums_fallback?(assets) when is_list(assets) do
    has_sums =
      Enum.any?(assets, fn a -> is_map(a) and a["name"] == "SHA256SUMS.txt" end)

    missing_digest =
      Enum.any?(assets, fn a ->
        is_map(a) and is_binary(a["name"]) and a["name"] != "SHA256SUMS.txt" and
          is_nil(extract_sha256_digest(a["digest"]))
      end)

    has_sums and missing_digest
  end

  defp assets_need_sums_fallback?(_), do: false

  defp fetch_release_sha256sums(tag) do
    if valid_windows_tag?(tag) or valid_linux_tag?(tag) do
      url = "https://github.com/regents-ai/cloak/releases/download/#{tag}/SHA256SUMS.txt"

      case Req.get(url,
             headers: [{"user-agent", "regents-sh"}, {"accept", "text/plain"}],
             max_redirects: 3,
             connect_options: [timeout: 2_000],
             receive_timeout: 3_000,
             retry: false
           ) do
        {:ok, %{status: 200, body: body}}
        when is_binary(body) and byte_size(body) <= @max_sha256sums_bytes ->
          {:ok, parse_sha256sums(body)}

        _ ->
          :error
      end
    else
      :error
    end
  rescue
    _ -> :error
  catch
    :exit, _ -> :error
  end

  @doc false
  def parse_sha256sums(body) when is_binary(body) and byte_size(body) <= @max_sha256sums_bytes do
    body
    |> String.split(~r/\r?\n/, trim: true)
    |> Enum.reduce(%{}, fn line, acc ->
      case Regex.run(
             ~r/\A([0-9a-fA-F]{64})\s+\*?([A-Za-z0-9][A-Za-z0-9._-]{0,127})\z/,
             String.trim(line)
           ) do
        [_, hex, name] -> Map.put(acc, name, String.downcase(hex))
        _ -> acc
      end
    end)
  end

  def parse_sha256sums(_), do: %{}

  @doc false
  def parse_github_releases(body, sums_by_tag \\ %{})

  def parse_github_releases(body, sums_by_tag) when is_binary(body) do
    case Jason.decode(body) do
      {:ok, list} when is_list(list) -> parse_github_releases(list, sums_by_tag)
      _ -> :error
    end
  end

  def parse_github_releases(releases, sums_by_tag)
      when is_list(releases) and is_map(sums_by_tag) do
    published = Enum.filter(releases, &published_github_release?/1)
    windows = find_parsed_release(published, sums_by_tag, &parse_windows_release/2)
    linux = find_parsed_release(published, sums_by_tag, &parse_linux_release/2)

    if is_nil(windows) and is_nil(linux) do
      :error
    else
      {:ok, %{windows: windows, linux: linux}}
    end
  end

  def parse_github_releases(_, _), do: :error

  defp published_github_release?(%{"tag_name" => tag, "assets" => assets} = rel)
       when is_binary(tag) and is_list(assets),
       do: rel["draft"] != true

  defp published_github_release?(_), do: false

  defp find_parsed_release(published, sums_by_tag, parser) do
    Enum.find_value(published, fn rel ->
      case parser.(rel, Map.get(sums_by_tag, rel["tag_name"], %{})) do
        {:ok, parsed} -> parsed
        :error -> nil
      end
    end)
  end

  defp parse_windows_release(%{"tag_name" => tag, "assets" => assets} = rel, sums) do
    with {:ok, version} <- extract_windows_version(tag),
         {:ok, exe} <-
           find_verified_asset(assets, ~r/\A[A-Za-z0-9][A-Za-z0-9._-]{0,127}-setup\.exe\z/, sums),
         {:ok, msi} <-
           find_verified_asset(assets, ~r/\A[A-Za-z0-9][A-Za-z0-9._-]{0,127}\.msi\z/, sums) do
      base = "https://github.com/regents-ai/cloak/releases"
      channel = if rel["prerelease"] == true, do: "Beta", else: "Stable"

      {:ok,
       Map.merge(@windows_beta_release, %{
         version: version,
         channel: channel,
         tag: tag,
         exe_filename: exe.name,
         exe_size_mb: exe.size_mb,
         exe_size_label: exe.size_label,
         exe_url: "#{base}/download/#{tag}/#{exe.name}",
         exe_sha256: exe.sha256,
         exe_sig_url: "#{base}/download/#{tag}/#{exe.name}.sig",
         msi_filename: msi.name,
         msi_size_mb: msi.size_mb,
         msi_size_label: msi.size_label,
         msi_url: "#{base}/download/#{tag}/#{msi.name}",
         msi_sha256: msi.sha256,
         msi_sig_url: "#{base}/download/#{tag}/#{msi.name}.sig",
         app_requirements: "Windows 11 (x64) · #{exe.size_label} installer",
         release_url: "#{base}/tag/#{tag}"
       })}
    else
      _ -> :error
    end
  end

  defp parse_linux_release(%{"tag_name" => tag, "assets" => assets} = rel, sums) do
    with {:ok, version} <- extract_linux_version(tag),
         {:ok, deb_x64} <-
           find_verified_asset(assets, ~r/\A[A-Za-z0-9][A-Za-z0-9._-]{0,127}_amd64\.deb\z/, sums),
         {:ok, rpm_x64} <-
           find_verified_asset(
             assets,
             ~r/\A[A-Za-z0-9][A-Za-z0-9._-]{0,127}\.x86_64\.rpm\z/,
             sums
           ),
         {:ok, appimage} <-
           find_verified_asset(
             assets,
             ~r/\A[A-Za-z0-9][A-Za-z0-9._-]{0,127}_amd64\.AppImage\z/,
             sums
           ),
         {:ok, deb_arm64} <-
           find_verified_asset(assets, ~r/\A[A-Za-z0-9][A-Za-z0-9._-]{0,127}_arm64\.deb\z/, sums),
         {:ok, rpm_arm64} <-
           find_verified_asset(
             assets,
             ~r/\A[A-Za-z0-9][A-Za-z0-9._-]{0,127}\.aarch64\.rpm\z/,
             sums
           ) do
      base = "https://github.com/regents-ai/cloak/releases"
      channel = if rel["prerelease"] == true, do: "Beta", else: "Stable"

      {:ok,
       Map.merge(@linux_beta_release, %{
         version: version,
         channel: channel,
         tag: tag,
         deb_x64_filename: deb_x64.name,
         deb_x64_size_mb: deb_x64.size_mb,
         deb_x64_size_label: deb_x64.size_label,
         deb_x64_url: "#{base}/download/#{tag}/#{deb_x64.name}",
         deb_x64_sha256: deb_x64.sha256,
         rpm_x64_filename: rpm_x64.name,
         rpm_x64_size_mb: rpm_x64.size_mb,
         rpm_x64_size_label: rpm_x64.size_label,
         rpm_x64_url: "#{base}/download/#{tag}/#{rpm_x64.name}",
         rpm_x64_sha256: rpm_x64.sha256,
         appimage_x64_filename: appimage.name,
         appimage_x64_size_mb: appimage.size_mb,
         appimage_x64_size_label: appimage.size_label,
         appimage_x64_url: "#{base}/download/#{tag}/#{appimage.name}",
         appimage_x64_sha256: appimage.sha256,
         deb_arm64_filename: deb_arm64.name,
         deb_arm64_size_mb: deb_arm64.size_mb,
         deb_arm64_size_label: deb_arm64.size_label,
         deb_arm64_url: "#{base}/download/#{tag}/#{deb_arm64.name}",
         deb_arm64_sha256: deb_arm64.sha256,
         rpm_arm64_filename: rpm_arm64.name,
         rpm_arm64_size_mb: rpm_arm64.size_mb,
         rpm_arm64_size_label: rpm_arm64.size_label,
         rpm_arm64_url: "#{base}/download/#{tag}/#{rpm_arm64.name}",
         rpm_arm64_sha256: rpm_arm64.sha256,
         sums_url: "#{base}/download/#{tag}/SHA256SUMS.txt",
         release_url: "#{base}/tag/#{tag}"
       })}
    else
      _ -> :error
    end
  end

  defp find_verified_asset(assets, pattern, sums) do
    Enum.find_value(assets, :error, &match_verified_asset(&1, pattern, sums))
  end

  defp match_verified_asset(%{"name" => name, "size" => size} = asset, pattern, sums)
       when is_binary(name) and is_integer(size) and size > 0 and size < 2_000_000_000 do
    with true <- Regex.match?(pattern, name),
         sha <- extract_sha256_digest(asset["digest"]) || Map.get(sums, name),
         true <- valid_sha256?(sha) do
      {:ok,
       %{
         name: name,
         size_mb: Float.round(size / 1_048_576, 1),
         size_label: "#{round(size / 1_048_576)} MB",
         sha256: String.downcase(sha)
       }}
    else
      _ -> nil
    end
  end

  defp match_verified_asset(_, _, _), do: nil

  defp extract_sha256_digest("sha256:" <> hex) do
    if valid_sha256?(hex), do: String.downcase(hex), else: nil
  end

  defp extract_sha256_digest(_), do: nil

  defp valid_windows_tag?(tag) when is_binary(tag),
    do: Regex.match?(~r/\Awindows-[0-9]+(?:\.[0-9]+)+(?:-[A-Za-z0-9._-]+)?\z/, tag)

  defp valid_windows_tag?(_), do: false

  defp valid_linux_tag?(tag) when is_binary(tag),
    do: Regex.match?(~r/\Alinux-[0-9]+(?:\.[0-9]+)+(?:-[A-Za-z0-9._-]+)?\z/, tag)

  defp valid_linux_tag?(_), do: false

  defp extract_windows_version(tag) when is_binary(tag) do
    case Regex.run(~r/\Awindows-([0-9]+(?:\.[0-9]+)+)(?:-[A-Za-z0-9._-]+)?\z/, tag) do
      [_, version] -> {:ok, version}
      _ -> :error
    end
  end

  defp extract_windows_version(_), do: :error

  defp extract_linux_version(tag) when is_binary(tag) do
    case Regex.run(~r/\Alinux-([0-9]+(?:\.[0-9]+)+)(?:-[A-Za-z0-9._-]+)?\z/, tag) do
      [_, version] -> {:ok, version}
      _ -> :error
    end
  end

  defp extract_linux_version(_), do: :error

  def heading, do: @heading
  def subtitle, do: @subtitle
  def hero_compact, do: @hero_compact
  def pill, do: @pill
  def watch_label, do: @watch_label
  def watch_time, do: @watch_time
  def forum_label, do: @forum_label
  def forum_path, do: @forum_path
  def film, do: @film
  def releases_url, do: @releases_url
  def download_page_path, do: @download_page_path

  def download_url, do: download_url(latest_release())
  def download_url(%{dmg_url: url}) when is_binary(url), do: url

  def download_url(%{tag: tag, dmg_filename: dmg_filename}),
    do: "https://github.com/regents-ai/cloak/releases/download/#{tag}/#{dmg_filename}"

  def source_url, do: @source_url
  def docs_path, do: @docs_path
  def claude_code_docs_path, do: @claude_code_docs_path
  def trust_boundaries_path, do: @trust_boundaries_path
  def proof_strip, do: @proof_strip
  def cost_rows, do: @cost_rows
  def menubar_callouts, do: @menubar_callouts
  def menubar_modes, do: @menubar_modes
  def stage_areas, do: @stage_areas
  def stage_tour_video, do: @stage_tour_video
  def stage_tour_duration, do: @stage_tour_duration

  @doc """
  Canonical per-platform release records shared across `/cloak`, `/cloak/download`,
  `/cloak/install`, and their Markdown endpoints so versions, channels, minimum OS,
  package sizes, checksums, and hardware requirements stay in lockstep.
  """
  def platform_releases(rel \\ nil, platform_overrides \\ nil) do
    mac = rel || release_checksums()
    mac_size = Map.get(mac, :dmg_size_label, @release_checksums.dmg_size_label)
    win = (platform_overrides && platform_overrides[:windows]) || windows_beta_release()
    lin = (platform_overrides && platform_overrides[:linux]) || linux_beta_release()
    ios = @ios_beta_release
    android = @android_beta_release

    %{
      "mac" => %{
        id: "mac",
        name: "macOS",
        short: "Mac",
        channel: Map.get(mac, :channel, @release_checksums.channel),
        version: "v#{mac.release}",
        tag: mac.tag,
        min_os: "Apple silicon · macOS 26+",
        arch: "Apple silicon",
        package_label: "#{mac_size} DMG",
        filename: mac.dmg_filename,
        signing: "Apple notarized · Team #{mac.team_id}",
        primary_label: "Download for Mac",
        primary_href: @download_page_path,
        primary_external: false,
        icon: "apple",
        sha256: mac.dmg_sha256,
        sums_url: mac.sums_url,
        release_url: mac.release_url,
        guide_path: @install_path,
        app_requirements: "Apple silicon · macOS 26+ (#{mac_size} notarized DMG)",
        local_ai_requirements:
          "8 GB+ RAM (Qwen 3.5 4B, ~3.1 GB) · 16 GB+ RAM (Inkling 2 Mini, ~10.2 GB storage)"
      },
      "windows" => %{
        id: "windows",
        name: "Windows",
        short: "Windows",
        channel: win.channel,
        version: "v#{win.version}",
        tag: win.tag,
        min_os: "#{win.min_os} · #{win.arch}",
        arch: win.arch,
        package_label: "#{win.exe_size_label} setup (.exe)",
        filename: win.exe_filename,
        signing: win.signing,
        primary_label: "Download for Windows",
        primary_href: win.exe_url,
        primary_external: true,
        icon: "windows",
        sha256: win.exe_sha256,
        sums_url: win.release_url,
        release_url: win.release_url,
        guide_path: win.guide_path,
        app_requirements: win.app_requirements,
        local_ai_requirements: win.local_ai_requirements
      },
      "linux" => %{
        id: "linux",
        name: "Linux",
        short: "Linux",
        channel: lin.channel,
        version: "v#{lin.version}",
        tag: lin.tag,
        min_os: "#{lin.min_os} · #{lin.arch}",
        arch: lin.arch,
        package_label:
          "#{lin.deb_x64_size_label} .deb (x64) / #{lin.deb_arm64_size_label} (ARM64)",
        filename: lin.deb_x64_filename,
        signing: lin.signing,
        primary_label: "Choose Linux package",
        primary_href: "#platform-linux",
        primary_external: false,
        icon: "linux",
        sha256: lin.deb_x64_sha256,
        sums_url: lin.sums_url,
        release_url: lin.release_url,
        guide_path: lin.guide_path,
        app_requirements: lin.app_requirements,
        local_ai_requirements: lin.local_ai_requirements,
        architectures: %{
          "x64" => %{
            id: "x64",
            label: "x64 (amd64)",
            primary_label: "Download .deb (x64)",
            primary_href: lin.deb_x64_url,
            primary_size: lin.deb_x64_size_label,
            rpm_href: lin.rpm_x64_url,
            rpm_size: lin.rpm_x64_size_label,
            appimage_href: lin.appimage_x64_url,
            appimage_size: lin.appimage_x64_size_label
          },
          "arm64" => %{
            id: "arm64",
            label: "ARM64 (aarch64)",
            primary_label: "Download .deb (ARM64)",
            primary_href: lin.deb_arm64_url,
            primary_size: lin.deb_arm64_size_label,
            rpm_href: lin.rpm_arm64_url,
            rpm_size: lin.rpm_arm64_size_label,
            appimage_href: nil,
            appimage_size: nil
          }
        }
      },
      "ios" => %{
        id: "ios",
        name: "iPhone & iPad",
        short: "iOS",
        channel: ios.channel,
        version: "v#{ios.version_label}",
        tag: "iOS #{ios.version_label}",
        min_os: "#{ios.min_os} · 8 GB+ RAM for offline AI",
        arch: ios.arch,
        package_label: "Public TestFlight invite",
        filename: "TestFlight #{ios.version_label}",
        signing: ios.signing,
        primary_label: "Join iOS TestFlight",
        primary_href: ios.testflight_url,
        primary_external: true,
        icon: "apple",
        sha256: nil,
        sums_url: ios.source_url,
        release_url: ios.guide_path,
        guide_path: ios.guide_path,
        app_requirements: ios.app_requirements,
        local_ai_requirements: ios.local_ai_requirements
      },
      "android" => %{
        id: "android",
        name: "Android",
        short: "Android",
        channel: android.channel,
        version: "v#{android.version}",
        tag: android.tag,
        min_os: "#{android.min_os} · #{android.arch}",
        arch: android.arch,
        package_label: "#{android.apk_size_label} signed APK",
        filename: android.apk_filename,
        signing: android.signing,
        primary_label: "Download Android APK",
        primary_href: android.apk_url,
        primary_external: true,
        icon: "android",
        sha256: android.apk_sha256,
        sums_url: android.sums_url,
        release_url: android.release_url,
        guide_path: android.guide_path,
        app_requirements: android.app_requirements,
        local_ai_requirements: android.local_ai_requirements
      }
    }
  end

  @doc "Resolves the OS-matched primary Cloak download button metadata."
  def download_cta(os, rel \\ nil, platform_overrides \\ nil) do
    checksums = rel || release_checksums()
    ctas = download_ctas(checksums, platform_overrides)
    Map.get(ctas, normalize_os(os), ctas["mac"])
  end

  @doc "All supported OS download targets for progressive client-side OS matching."
  def download_ctas(rel \\ nil, platform_overrides \\ nil) do
    checksums = rel || release_checksums()
    win = (platform_overrides && platform_overrides[:windows]) || windows_beta_release()
    lin = (platform_overrides && platform_overrides[:linux]) || linux_beta_release()
    ios = @ios_beta_release
    android = @android_beta_release

    %{
      "mac" => %{
        os: "mac",
        label: "Download for Mac",
        href: @download_page_path,
        external: false,
        icon: "apple",
        facts: facts(checksums)
      },
      "windows" => %{
        os: "windows",
        label: "Download for Windows",
        href: win.exe_url,
        external: true,
        icon: "windows",
        facts: "v#{win.version} Beta, #{win.min_os} #{win.arch}, Open-source (MIT)"
      },
      "linux" => %{
        os: "linux",
        label: "Download for Linux",
        href: @download_hub_path,
        external: false,
        icon: "linux",
        facts:
          "v#{lin.version} Beta, Linux (Ubuntu, Debian, Fedora, Arch), x64 & ARM64, Open-source (MIT)"
      },
      "ios" => %{
        os: "ios",
        label: "Download for iPhone",
        href: "/mobile",
        external: false,
        icon: "apple",
        facts:
          "iOS #{ios.version_label} Public TestFlight, #{ios.min_os} (8 GB+ RAM for offline AI), Open-source (MIT)"
      },
      "android" => %{
        os: "android",
        label: "Download for Android",
        href: android.apk_url,
        external: true,
        icon: "android",
        facts: "Android v#{android.version}, #{android.min_os}, ARM64 APK, Open-source (MIT)"
      }
    }
  end

  defp normalize_os(os) when os in ["mac", "windows", "linux", "ios", "android"], do: os
  defp normalize_os(_), do: "mac"
  def boundaries, do: @boundaries
  def privacy_layers, do: @privacy_layers
  def mode_cards, do: @mode_cards
  def api_bullets, do: @api_bullets
  def claude_code_example, do: @claude_code_example
  def curl_example, do: @curl_example
  def agent, do: @agent

  def version_label, do: version_label(latest_release())

  def version_label(%{release: release} = checksums),
    do: "v#{release} #{Map.get(checksums, :channel, @release_checksums.channel)}"

  def facts, do: facts(latest_release())

  def facts(rel),
    do: "#{version_label(rel)}, Apple silicon, macOS 26+, Open-source (MIT)"

  def ecosystem_heading, do: @ecosystem_heading
  def ecosystem, do: @ecosystem
  def integration_groups, do: @integration_groups
  def integration_tags, do: @integration_tags
  def integrations_gallery, do: @integrations_gallery
  def story_groups, do: @story_groups
  def route_stories, do: @route_stories
  def modes_title, do: @modes_title
  def modes, do: @modes
  def window, do: @window
  def needs, do: @needs
  def caution, do: @caution
  def feedback, do: @feedback
  def agent_docs_title, do: @agent_docs_title
  def agent_docs_intro, do: @agent_docs_intro
  def agent_docs, do: @agent_docs
  def install_path, do: @install_path
  def download_hub_path, do: @download_hub_path
  def mac_beta_release, do: @mac_beta_release
  def windows_beta_release, do: live_platform_release(:windows, @windows_beta_release)
  def linux_beta_release, do: live_platform_release(:linux, @linux_beta_release)

  def platform_releases_snapshot do
    %{
      windows: windows_beta_release(),
      linux: linux_beta_release()
    }
  end

  def ios_beta_release, do: @ios_beta_release
  def android_beta_release, do: @android_beta_release
  def install_heading, do: @install_heading
  def install_intro, do: @install_intro
  def install_steps, do: @install_steps
  def install_options, do: @install_options
  def brew_command, do: @brew_command

  def updates, do: @updates
  def release_checksums, do: latest_release()

  @doc """
  Schema.org JSON-LD graph for `/cloak`, `/cloak/install`, and `/cloak/download/mac`.
  Extends the site's `Organization` and `WebSite` graph with a dedicated
  `SoftwareApplication` node for Regents Cloak pinned to the live release version
  and DMG download URL.
  """
  def structured_data, do: structured_data(release_checksums())

  def structured_data(checksums) when is_map(checksums) do
    base = RegentsWeb.PublicDocuments.structured_data()

    software = %{
      "@type" => "SoftwareApplication",
      "@id" => RegentsWeb.PublicDocuments.url("/cloak#software"),
      "name" => "Regents Cloak",
      "alternateName" => ["Cloak", "Cloak Incognito"],
      "applicationCategory" => "DeveloperApplication",
      "applicationSubCategory" => "UtilitiesApplication",
      "operatingSystem" => "macOS, Windows, Linux",
      "softwareVersion" =>
        "#{checksums.release} #{Map.get(checksums, :channel, @release_checksums.channel)}",
      "url" => RegentsWeb.PublicDocuments.url("/cloak"),
      "downloadUrl" => download_url(checksums),
      "installUrl" => RegentsWeb.PublicDocuments.url(@install_path),
      "license" => "https://opensource.org/licenses/MIT",
      "isAccessibleForFree" => true,
      "softwareHelp" => RegentsWeb.PublicDocuments.url(@docs_path),
      "author" => %{"@id" => RegentsWeb.PublicDocuments.url("/#organization")},
      "publisher" => %{"@id" => RegentsWeb.PublicDocuments.url("/#organization")},
      "description" =>
        "Free, open-source (MIT) app for Mac, Windows, and Linux. Run offline AI, use anonymous cloud AI, give agents privacy coins, earn on Taskmarket, and more.",
      "sameAs" => [
        @source_url,
        @releases_url
      ],
      "offers" => %{
        "@type" => "Offer",
        "price" => "0",
        "priceCurrency" => "USD",
        "description" =>
          "Free, open-source (MIT) desktop app for Mac, Windows, and Linux; optional anonymous cloud AI is pay-as-you-go directly to providers."
      }
    }

    Map.update!(base, "@graph", &(&1 ++ [software]))
  end

  @doc """
  Shared metadata for `/api/v1/products/cloak` (`RegentsWeb.ProductDirectory`),
  generated from the exact same 3-pillar taxonomy, privacy boundaries, and live
  release metadata that `/cloak` renders.
  """
  def directory_entry do
    rel = release_checksums()
    page_url = RegentsWeb.PublicDocuments.url("/cloak")
    install_url = RegentsWeb.PublicDocuments.url(@install_path)
    docs_url = RegentsWeb.PublicDocuments.url(@docs_path)
    version = version_label(rel)

    cards =
      Enum.map(@mode_cards, fn card ->
        %{
          name: card.name,
          headline: card.ram,
          line: card.body,
          action: mode_card_action(card.id),
          href: mode_card_href(card.id, page_url, docs_url)
        }
      end)

    privacy_summary =
      Enum.map_join(@privacy_layers, " ", fn layer ->
        "#{layer.name} (#{layer.scope}): #{layer.does}"
      end)

    %{
      name: "Cloak",
      domain: "regents.sh/cloak",
      site: page_url,
      github: @source_url,
      kicker: "regents.sh/cloak · #{version} · Private AI, private money & idle earn for desktop",
      headline: Enum.join(@heading, " "),
      summary: @subtitle,
      cards: cards,
      what_it_does: [
        %{
          title: "Four pillars: #{Enum.map_join(@mode_cards, ", ", & &1.name)}",
          copy:
            Enum.map_join(@modes, " ", fn {name, _credit, sentence} -> "#{name}: #{sentence}" end),
          status: "live",
          link: %{label: "Install Cloak", href: install_url}
        },
        %{
          title:
            "Honest privacy boundaries (Local Rewriter, Universal Privacy Shield & Local Access)",
          copy:
            "#{privacy_summary} Neural PII (NewmeanPII) is opt-in and blocks requests on error by default (503 neural_pii_unavailable) unless Degraded (regex-only) mode (X-Cloak-Privacy-Mode: degraded-regex-only) is explicitly allowed.",
          status: "live",
          link: %{label: "Read Cloak docs", href: docs_url}
        },
        %{
          title: @agent.title,
          copy: "#{@agent.summary} #{Enum.join(@agent.bullets, " ")}",
          status: "live",
          link: %{
            label: "Read Cloak Incognito guide",
            href: RegentsWeb.PublicDocuments.url(@claude_code_docs_path)
          }
        }
      ],
      about: [
        "#{facts(rel)}. #{@subtitle}",
        "Latest published release: #{rel.tag} (#{rel.dmg_filename}, SHA-256 #{rel.dmg_sha256}, pinned at #{rel.sums_url}).",
        "Privacy boundaries are kept strictly separate: Local Rewriter paraphrases user writing style only, Private Data Mask runs pre-send credential catching + Rewrite + Rehydration placeholder masking + opt-in NewmeanPII (12.1 MB on-device, blocks on error; explicit degraded-regex-only opt-in) across Chat, Cloak Incognito, and Agent Box, and Local Access is strictly Local Mode only."
      ],
      audience: [
        "Mac users who want fast offline Local AI (Qwen 3.5 4B, Inkling 2 Mini, Qwen 3.8 27B, Qwen 3.8 Flash Next) or loopback local server discovery with Saved Project Profiles, Local Voice, and offline Local Access that never touches a cloud provider.",
        "Developers and researchers who want Private Cloud across Boundless, NEAR AI, Venice, and zkAPI with hardware-verified TEEs, per-chat Tor circuits, local style paraphrasing, one-time per-turn zkAPI spend credentials over Tor (see Wallet Security for on-chain deposit correlation limits), or Arc/CCTP V2 + .cloakvault recovery.",
        "Teams running Claude Code, OpenCode, Goose, Grok Build, or OpenAI/Anthropic SDKs who want one localhost endpoint (127.0.0.1:8742) with PII redaction, automatic Privacy Shield blocking, and Spend Guardrails, or Darkbloom Earn on Apple silicon."
      ],
      family:
        "Cloak is Regents Labs' native macOS private AI client (#{version}). Its source code and signed, tag-pinned releases are open on GitHub, and its privacy protections have not yet been independently audited.",
      agent_line:
        "Read regents.sh/docs/cloak/reference as Markdown and help me choose an Allowed connections setting and mode (Local AI, Private Cloud, or Darkbloom Earn) for my Mac.",
      launch_notice: "#{version} (#{rel.tag}) · #{@needs} #{@caution}",
      tech_stack: [
        "Apple MLX (vmlx-swift · Inkling 2 Mini · Qwen 3.8 Flash Next)",
        "nanoattention v0.3.4 (Zig + Metal · DFlash 2 + Vision)",
        "Metal llama.cpp (Qwen 3.5 9B rewriter)",
        "On-device Neural PII (NewmeanPII · blocks on error)",
        "Boundless (Tempo USDC.e MPP)",
        "NEAR AI Cloud (Intel TDX + NVIDIA TEE · E2EE v4 · TLS 1.3)",
        "Venice AI (Base USDC x402)",
        "zkAPI (Ethereum ETH) & Relay.link + Circle CCTP V2 Cross-Rail Bridge",
        "Trust & Proofs (TEE Attestations · Formal Proofs · Redacted Audit Receipts)",
        "Tor (IsolateSOCKSAuth) & .cloakvault",
        "EigenLayer Darkbloom Earn"
      ],
      start: %{label: "Install Cloak", href: install_url}
    }
  end

  defp mode_card_action("local"), do: "Explore Offline Local AI"
  defp mode_card_action("private-cloud"), do: "Compare cloud providers"
  defp mode_card_action("private-money"), do: "Explore Private Money"
  defp mode_card_action("serving"), do: "See Darkbloom & Antseed Earn"
  defp mode_card_action(_), do: "Explore Cloak"

  defp mode_card_href("local", page_url, _docs_url), do: page_url <> "#modes"

  defp mode_card_href("private-cloud", _page_url, docs_url),
    do: docs_url <> "#mode-2-private-cloud-inference-near-venice-boundless-zkapi"

  defp mode_card_href("private-money", _page_url, _docs_url),
    do: RegentsWeb.PublicDocuments.url("/docs/cloak/wallets")

  defp mode_card_href("serving", _page_url, docs_url),
    do: docs_url <> "#inference-serving-darkbloom"

  defp mode_card_href(_, page_url, _docs_url), do: page_url <> "#modes"

  @doc "The page as Markdown, what `/cloak` answers when Markdown is asked for."
  def markdown do
    modes =
      Enum.map_join(@modes, "\n", fn
        {name, nil, sentence} ->
          "| #{name} | #{sentence} | #{@mode_access[name]} |"

        {name, credit_parts, sentence} ->
          credit_md =
            Enum.map_join(credit_parts, "", fn
              {:text, text} -> text
              {:link, label, href} -> "[#{label}](#{href})"
            end)

          "| #{name} | #{String.trim_trailing(sentence, ".")}. #{credit_md} | #{@mode_access[name]} |"
      end)

    ecosystem =
      Enum.map_join(@ecosystem, "\n", fn group ->
        names = Enum.map_join(group.partners, " + ", &"[#{&1.name}](#{&1.href})")
        "- #{names} — #{group.note}"
      end)

    privacy_layers =
      Enum.map_join(@privacy_layers, "\n\n", fn layer ->
        """
        ### #{layer.name} (#{layer.scope})

        - **What it does:** #{layer.does}
        - **Boundary / limit:** #{layer.limit}\
        """
      end)

    cost_table =
      Enum.map_join(@cost_rows, "\n", fn row ->
        "| #{row.item} | #{row.cost} | #{row.method} |"
      end)

    agent_docs =
      Enum.map_join(@agent_docs, "\n\n", fn doc ->
        "### #{doc.summary}\n\n#{doc.body}"
      end)

    proof_steps =
      Enum.map_join(@proof_strip, "\n", fn item ->
        "- **#{item.step} #{item.title}:** #{item.detail} (`#{item.code}`)"
      end)

    route_stories_md =
      Enum.map_join(@route_stories, "\n\n", fn story ->
        """
        ### #{story.route} — #{story.title}

        - **Status:** #{story.status}
        - **Story:** #{story.body}
        - **Guide:** [#{story.cta}](#{RegentsWeb.PublicDocuments.url(story.href)})\
        """
      end)

    film = RegentsWeb.Endpoint.static_url() <> RegentsWeb.Endpoint.static_path(@film)
    checksums = release_checksums()
    dl_url = download_url(checksums)

    """
    # #{Enum.join(@heading, " ")}

    #{@pill}

    #{@subtitle}

    - [Download for Mac (#{Map.get(checksums, :dmg_size_label, @release_checksums.dmg_size_label)}, #{checksums.dmg_filename})](#{dl_url})
    - [Download for macOS, Windows & Linux](#{RegentsWeb.PublicDocuments.url(@download_hub_path)})
    - [Cloak Benchmarks (`cloak-bench/1` signed receipts)](#{RegentsWeb.PublicDocuments.url("/cloak/benchmarks")})
    - [Regents Mobile (iOS & Android Companion)](#{RegentsWeb.PublicDocuments.url("/mobile")})
    - [Claude Code & Cloak Incognito Quickstart](#{RegentsWeb.PublicDocuments.url(@claude_code_docs_path)})
    - [Trust boundaries & evidence taxonomy](#{RegentsWeb.PublicDocuments.url(@trust_boundaries_path)})
    - [Install or update the iPhone beta (invited testers)](#{RegentsWeb.PublicDocuments.url("/docs/iphone")})
    - Homebrew Cask (Mac Stable): `#{@brew_command}`
    - [#{@watch_label} (#{@watch_time})](#{film})
    - [Install & checksums](#{RegentsWeb.PublicDocuments.url(@install_path)})
    - [Release #{checksums.tag}](#{checksums.release_url})
    - [Read docs](#{RegentsWeb.PublicDocuments.url(@docs_path)})
    - [Pricing](#{RegentsWeb.PublicDocuments.url("/pricing")})
    - [#{@forum_label}](#{RegentsWeb.PublicDocuments.url(@forum_path)})
    - [View source](#{@source_url})

    #{facts(checksums)}

    ## Your first 5 minutes

    #{proof_steps}

    ## Real workflows across every Cloak route

    #{route_stories_md}

    ## #{@agent.title}

    #{@agent.summary}

    #{Enum.map_join(@agent.bullets, "\n", &"- #{&1}")}

    [#{@agent.docs_label}](#{RegentsWeb.PublicDocuments.url(@docs_path)})

    ## Privacy boundaries (what each layer actually does)

    #{privacy_layers}

    See [Trust boundaries](#{RegentsWeb.PublicDocuments.url(@trust_boundaries_path)}) for the full evidence taxonomy and threat-model matrix.

    ## Go further after setup

    - Local, offline models on Apple silicon: run Qwen 3.5 4B (8 GB+), Inkling 2 Mini on MLX (~74 tok/s on M4 Max), Ora Computing 2.6/2.4bpw vision GGUFs, or nanoattention with vision and DFlash 2 (16–32 GB+), Qwen 3.8 27B (36 GB+), and Qwen 3.8 Flash Next for coding (64 GB+), or connect Ollama and LM Studio.
    - Four optional private cloud rails—Boundless, NEAR AI, Venice, and zkAPI—behind clear Allowed connections rules (`Local Mac only`, `zkAPI only`, or `Cloud allowed`), automatic Privacy Shield blocking (with opt-in on-device Neural PII), and Spend Guardrails.

    ## #{@modes_title}

    Inspired by Vitalik's ['paranoid mode'](https://x.com/VitalikButerin/status/2111046730959433793).

    | Mode | Where the prompt is handled | What you need |
    | --- | --- | --- |
    #{modes}

    ## #{@ecosystem_heading}

    #{ecosystem}

    ## Cost & payment methods

    | Rail / Feature | Cost | Payment method |
    | --- | --- | --- |
    #{cost_table}

    Full platform pricing: [regents.sh/pricing](#{RegentsWeb.PublicDocuments.url("/pricing")}).

    ## Example: Original → Sent

    - **#{@window.original_label}:** #{@window.original}
    - **#{@window.sent_label} (#{@window.mode} — #{@window.mode_note}):** #{@window.sent}
    - **Answer:** #{@window.answered}

    #{@window.hint}

    ## #{@agent_docs_title}

    #{@agent_docs_intro}

    #{agent_docs}

    ## Verify your download

    - **Pinned release:** `#{checksums.tag}` ([GitHub Release](#{checksums.release_url}) · [SHA256SUMS.txt](#{checksums.sums_url}))
    - **DMG (`#{checksums.dmg_filename}`):** [Download](#{dl_url}) · SHA-256 `#{checksums.dmg_sha256}`
    - **Apple Developer ID Team:** `#{checksums.team_id}`
    - Full macOS verification commands (`shasum`, `codesign`, `spctl`) are listed on [Install & requirements](#{RegentsWeb.PublicDocuments.url(@install_path <> "#verify")}) and live inside Cloak's **Settings → Status** pane.

    ## Needs

    #{@hardware}

    Darkbloom Serving requires macOS 27+. See [Wallet security & recovery](#{RegentsWeb.PublicDocuments.url("/docs/cloak/wallets")}) before funding a wallet.

    ## Caution

    #{@caution}

    #{@feedback.before}[#{@feedback.link}](#{@feedback.href})#{@feedback.github_middle}[#{@feedback.github_link}](#{@feedback.github_href})#{@feedback.middle}[#{@feedback.social_link}](#{@feedback.social_href})#{@feedback.after}
    """
  end

  @doc "The multi-platform download hub as Markdown, what `/cloak/download` answers when Markdown is asked for."
  def download_hub_markdown do
    checksums = release_checksums()
    dl_url = download_url(checksums)
    mac_size = Map.get(checksums, :dmg_size_label, @release_checksums.dmg_size_label)
    mac_beta = @mac_beta_release
    win = windows_beta_release()
    lin = linux_beta_release()
    ios = @ios_beta_release
    android = @android_beta_release

    """
    # Download Regents Cloak

    Run AI locally on your hardware and control how your apps and agents connect to cloud models.
    Free, open-source app (MIT). Optional cloud services charge for usage.

    ## First-run expectations

    - **Use offline Local AI:** The installer includes the app only (#{mac_size} on macOS, #{win.exe_size_label} on Windows, #{lin.deb_arm64_size_label}–#{lin.appimage_x64_size_label} on Linux). Download a hardware-matched model inside **Local → Models** (Qwen 3.5 4B ~3.1 GB on 8 GB+ RAM; Inkling 2 Mini ~10.2 GB on 16 GB+ RAM) or connect an existing Ollama / LM Studio server.
    - **Connect an existing AI tool:** Point Claude Code, Codex, OpenCode, Goose, or any OpenAI/Anthropic SDK at Cloak Incognito (`127.0.0.1:8742`) and verify routing with **1-click Test Connection** or `cloak doctor`. See [Cloak Incognito setup](#{RegentsWeb.PublicDocuments.url(@claude_code_docs_path)}).

    ## Desktop apps

    - **macOS (#{version_label(checksums)} · Apple silicon · macOS 26+ · #{mac_size} DMG):** [Download #{checksums.dmg_filename}](#{dl_url}) · [Mac download page](#{RegentsWeb.PublicDocuments.url(@download_page_path)}) · [Install & verify guide](#{RegentsWeb.PublicDocuments.url(@install_path)})
      - **Mac Beta channel (synchronized at #{mac_beta.version} (#{mac_beta.build}) · #{mac_beta.dmg_size_label} signed DMG · #{mac_beta.delta_size_label} delta from build 1634 or 1632):** [Release #{mac_beta.tag}](#{mac_beta.release_url}) · [Download #{mac_beta.dmg_filename}](#{mac_beta.dmg_url}) (SHA-256 `#{mac_beta.dmg_sha256}`) · [Beta Sparkle feed](#{mac_beta.feed_url})
    - **Windows (Beta v#{win.version} · #{win.min_os} #{win.arch} · #{win.exe_size_label} .exe):** [Download #{win.exe_filename}](#{win.exe_url}) (SHA-256 `#{win.exe_sha256}`) · [MSI (#{win.msi_size_label})](#{win.msi_url}) (SHA-256 `#{win.msi_sha256}`) · [Signed update feed](#{win.update_feed_url}) · [Release notes](#{win.release_url})
    - **Linux (Beta v#{lin.version} · #{lin.min_os} · x64 & ARM64):**
      - x64 (`amd64`): [.deb (#{lin.deb_x64_size_label})](#{lin.deb_x64_url}) (SHA-256 `#{lin.deb_x64_sha256}`) · [.rpm (#{lin.rpm_x64_size_label})](#{lin.rpm_x64_url}) (SHA-256 `#{lin.rpm_x64_sha256}`) · [AppImage (#{lin.appimage_x64_size_label})](#{lin.appimage_x64_url}) (SHA-256 `#{lin.appimage_x64_sha256}`)
      - ARM64 (`aarch64`): [.deb (#{lin.deb_arm64_size_label})](#{lin.deb_arm64_url}) (SHA-256 `#{lin.deb_arm64_sha256}`) · [.rpm (#{lin.rpm_arm64_size_label})](#{lin.rpm_arm64_url}) (SHA-256 `#{lin.rpm_arm64_sha256}`) · *(AppImage is x64 only)*
      - [SHA256SUMS.txt](#{lin.sums_url}) · [Release notes](#{lin.release_url})

    ## Mobile apps (standalone & desktop companion)

    Regents Mobile works standalone for private cloud chat, Base USDC payments, and offline AI — or pairs with desktop Cloak over encrypted LAN/Tailscale.

    - **iPhone & iPad (Beta #{ios.version_label} · Public TestFlight):**
      - App compatible: #{ios.app_requirements}
      - Offline Local AI: #{ios.local_ai_requirements}
      - [Join Public TestFlight](#{ios.testflight_url}) · [iPhone setup guide](#{RegentsWeb.PublicDocuments.url(ios.guide_path)}) · [Overview](#{RegentsWeb.PublicDocuments.url(ios.overview_path)})
    - **Android (Beta v#{android.version} · #{android.apk_size_label} signed APK):**
      - App compatible: #{android.app_requirements}
      - Offline Local AI: #{android.local_ai_requirements}
      - [Download #{android.apk_filename}](#{android.apk_url}) (SHA-256 `#{android.apk_sha256}`) · [Install guide](#{RegentsWeb.PublicDocuments.url(android.guide_path)}) · [Release notes and SHA-256](#{android.release_url})

    ## CLI & Verification

    - **Homebrew (Mac 0.11.7-1636):** `#{@brew_command}`
    - **Did I obtain the intended release?** Pinned release `#{checksums.tag}` · Apple Developer ID Team `#{checksums.team_id}` · DMG SHA-256 `#{checksums.dmg_sha256}` · [GitHub Release](#{checksums.release_url}) · [SHA256SUMS.txt](#{checksums.sums_url}) · [Full install & verification commands](#{RegentsWeb.PublicDocuments.url(@install_path <> "#verify")}). Apple notarized the Developer ID–signed DMG. Sparkle verifies the Ed25519 update signature. The release includes verified ML-DSA-65 signatures for `checksums.json` and `SHA256SUMS.txt`. Not yet independently audited.
    - **What happens to my requests?** Choose `Local only` (0 bytes out), `Anon only` / `1-Click Paranoid Mode` (macOS-only Tor + cover traffic + local rewriter + unlinkable zkAPI), or `All modes` (opt-in TEE / ZDR cloud providers). See [Trust boundaries](#{RegentsWeb.PublicDocuments.url(@trust_boundaries_path)}).
    - **What protection applies to my existing tools?** External coding agents retain their own local OS and filesystem permissions outside Cloak Incognito (`127.0.0.1:8742`) and `/v1/context/mcp`. Formal models (50 TLA+ models / 233 configs, 21 Lean 4 theorems, and 6 Z3 proofs) verify wallet spend guardrails, PolicyEpoch & Security Profile lockouts, and firewall rules — not every line of app code.
    - **Performance & slim footprint (`0.11.7` Stable):** Cloak Agent v1 (`llama-worker` structured tool calling across 10/10 built-in models + live `PolicyEpoch` sync), Taskmarket 10x Workbench, 6-sector Apps Radial Command Wheel, native virtualized scrolling across POIDH, Pearl, Yukon, and IMD with `0.0px` 320px narrow-pane polish, `macosx26.0.0` Metal shaders with `0%` GPU occlusion pause, stripped release binaries + thin LTO, and zero-copy APFS `clonefile` initrd boot saving `-270..570 MiB` VM boot RAM on macOS.
    - [Cloak Benchmarks (`/cloak/benchmarks`)](#{RegentsWeb.PublicDocuments.url("/cloak/benchmarks")}) · [Source on GitHub](#{@source_url}) · [Cloak reference docs](#{RegentsWeb.PublicDocuments.url(@docs_path)})
    """
  end

  @doc "The download page as Markdown, what `/cloak/download/mac` answers when Markdown is asked for."
  def download_markdown do
    checksums = release_checksums()
    dl_url = download_url(checksums)

    """
    # Download Regents Cloak for Mac

    #{facts(checksums)}

    - **Direct DMG download:** [#{checksums.dmg_filename}](#{dl_url})
    - **Pinned release:** `#{checksums.tag}` ([GitHub Release](#{checksums.release_url}))
    - **SHA-256 (`#{checksums.dmg_filename}`):** `#{checksums.dmg_sha256}`
    - **Signed checksums:** [SHA256SUMS.txt](#{checksums.sums_url})
    - **Apple Developer ID Team:** `#{checksums.team_id}`

    ## Verify before opening

    ```sh
    shasum -a 256 ~/Downloads/#{checksums.dmg_filename}
    ```

    Expected digest: `#{checksums.dmg_sha256}`.

    - [Full install & verification steps](#{RegentsWeb.PublicDocuments.url(@install_path)})
    - [Cloak product overview](#{RegentsWeb.PublicDocuments.url("/cloak")})
    - [Cloak reference docs](#{RegentsWeb.PublicDocuments.url(@docs_path)})
    """
  end

  @doc "The install page as Markdown, what `/cloak/install` answers when Markdown is asked for."
  def install_markdown do
    checksums = release_checksums()
    dl_url = download_url(checksums)

    steps =
      install_steps()
      |> Enum.with_index(1)
      |> Enum.map_join("\n", fn {{title, sentence}, n} -> "#{n}. **#{title}.** #{sentence}" end)

    options = Enum.join(install_options(), "\n\n")

    extra_lines =
      Enum.map(checksums.extra_hashes, fn {label, value} -> "- **#{label}:** `#{value}`" end)

    verify_lines =
      ([
         "- **Pinned release:** `#{checksums.tag}` ([GitHub Release](#{checksums.release_url}) · [SHA256SUMS.txt](#{checksums.sums_url}))",
         "- **DMG (`#{checksums.dmg_filename}`):** [Download](#{dl_url}) · SHA-256 `#{checksums.dmg_sha256}`"
       ] ++
         extra_lines ++
         ["- **Apple Developer ID Team:** `#{checksums.team_id}`"])
      |> Enum.join("\n")

    commands =
      Enum.map_join(checksums.commands, "\n\n", fn {label, cmd} ->
        "# #{label}\n#{cmd}"
      end)

    """
    # #{@install_heading}

    #{@install_intro}

    #{facts(checksums)}

    [Download for Mac](#{RegentsWeb.PublicDocuments.url(@download_page_path)})

    ## Get started

    #{steps}

    ## Homebrew and advanced setup

    ```sh
    #{@brew_command}
    ```

    #{options}

    ## Verify your download

    Compare checksums across three independent places — this page, [GitHub Release #{checksums.tag}](#{checksums.release_url}), and Cloak's **Settings → Status** pane — using macOS's built-in Terminal tools:

    #{verify_lines}

    ```sh
    #{commands}
    ```

    ## Updates

    #{@updates}

    - **Mac Beta channel (synchronized at `#{@mac_beta_release.tag}`):** [#{@mac_beta_release.dmg_filename}](#{@mac_beta_release.dmg_url}) (#{@mac_beta_release.dmg_size_label} Sparkle Ed25519 signed DMG, SHA-256 `#{@mac_beta_release.dmg_sha256}`, app binary SHA-256 `#{@mac_beta_release.app_binary_sha256}`, CDHash `#{@mac_beta_release.cdhash}`). Sparkle offers `#{@mac_beta_release.delta_filename}` from build 1634 and `Cloak1636-1632.delta` from build 1632 (#{@mac_beta_release.delta_size_label} each). [Release #{@mac_beta_release.tag}](#{@mac_beta_release.release_url}) · [Beta Sparkle feed](#{@mac_beta_release.feed_url})

    ## Caution

    #{@caution}

    #{@feedback.before}[#{@feedback.link}](#{@feedback.href})#{@feedback.github_middle}[#{@feedback.github_link}](#{@feedback.github_href})#{@feedback.middle}[#{@feedback.social_link}](#{@feedback.social_href})#{@feedback.after}
    """
  end
end
