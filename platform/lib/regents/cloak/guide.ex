defmodule Regents.Cloak.Guide do
  @moduledoc """
  Embedded Ash resource representing an interactive Regents Cloak guide exposed
  under `/cloak/guides` and `/cloak/guides/:slug`.
  """

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Cloak,
    authorizers: [Ash.Policy.Authorizer]

  policies do
    policy always() do
      authorize_if always()
    end
  end

  @guides [
    %{
      slug: "anonymous-cloud-ai",
      title: "Use Cloud AI Anonymously (Vitalik's Paranoid Mode in Cloak)",
      short_title: "Anonymous Cloud AI",
      subtitle:
        "Run frontier cloud models without linking your IP address, account, writing style, or payment trail — using Tor, cover traffic, local prompt rewriting, and unlinkable zkAPI credentials.",
      category: "Private Cloud · Tor · zkAPI",
      reading_minutes: 6,
      badge: "Guide · Privacy",
      published_on: ~D[2026-12-08],
      summary:
        "A practical walkthrough of Vitalik Buterin's 'paranoid mode' stack for anonymous cloud AI and how Cloak ships it out of the box: Anon only posture, bundled Tor with cover traffic, on-device prompt rewriting, unlinkable zkAPI ETH payments, and routing coding agents through 127.0.0.1:8742.",
      interactive_choices: [
        "Anon Only Posture",
        "Vitalik's Paranoid Mode",
        "Tor + Cover Traffic",
        "Local Prompt Rewriter",
        "zkAPI Unlinkable ETH",
        "Coding Agents (127.0.0.1:8742)"
      ],
      interactive_options?: false,
      supports_math?: false
    },
    %{
      slug: "install-android",
      title: "Install Regents Mobile on Android & Pair with Cloak",
      short_title: "Android Install Guide",
      subtitle:
        "Download and SHA-256 verify the signed arm64 Android APK (no tester cap), launch straight into private chat, and pair with Cloak Desktop over Wi-Fi or Tailscale.",
      category: "Mobile · Android Beta",
      reading_minutes: 5,
      badge: "Beta · Direct APK",
      published_on: ~D[2026-12-08],
      summary:
        "Complete Android install and desktop pairing walkthrough covering direct signed APK sideloading and ADB install, SHA-256 verification, on-device LiteRT-LM setup, LAN/Tailscale QR pairing with Cloak Desktop, hardware ECDSA P-256 approvals, and Android-only Quick Settings and text-selection shortcuts.",
      interactive_choices: [
        "Direct Signed APK",
        "SHA-256 Verification",
        "Phone Sideload or ADB",
        "LAN / Tailscale Pairing",
        "On-Device LiteRT-LM",
        "Biometric Approvals"
      ],
      interactive_options?: false,
      supports_math?: false
    },
    %{
      slug: "earn-idle-darkbloom",
      title: "How to Earn Whenever Your Laptop Is Idle with Darkbloom",
      short_title: "Earn with Darkbloom",
      subtitle:
        "Let your Apple Silicon Mac serve inference jobs while you step away — with 0% platform cut, automatic pause while you work, battery and thermal guardrails, and instant handoff back to your own apps.",
      category: "Idle Compute · macOS",
      reading_minutes: 5,
      badge: "Guide · Idle Earn",
      published_on: ~D[2026-12-08],
      summary:
        "Set up Darkbloom Earn directly inside Cloak on Apple Silicon: verified runtime install, payout-ranked model picks, one-time browser account linking, In-Use vs. Idle RAM and compute limits, On Battery / Running Hot / Quiet Hours auto-pause, Instant Handoff, and local OpenAI-compatible API access.",
      interactive_choices: [
        "0% Platform Cut",
        "Idle-Only Default",
        "Battery & Thermal Auto-Pause",
        "Instant Handoff (--me-first)",
        "Payout-Ranked Models",
        "Local API & Cluster"
      ],
      interactive_options?: false,
      supports_math?: false
    },
    %{
      slug: "taskmarket",
      title: "Use Taskmarket in Cloak: Request Tasks & Complete Work for USDC",
      short_title: "Taskmarket Guide",
      subtitle:
        "Post paid tasks or earn USDC completing work from Cloak's Work tab — with a 1-click vault-sealed wallet, local $0 models, isolated workspaces, in-app submission review, leak scans, biometric approvals, and auto-recovery.",
      category: "Local Work · Taskmarket",
      reading_minutes: 7,
      badge: "Guide · Local Work",
      published_on: ~D[2026-12-08],
      summary:
        "Complete walkthrough of Taskmarket inside Cloak's Local Work sphere for both workers and requesters across macOS, Windows, and Linux: All modes setup with local-only compute, 1-click vault-sealed dedicated wallet, browsing and screening tasks, working in isolated chat, staging with narrow checks and PrivacyShield leak scans, posting tasks, reviewing submission manifests, accepting or requesting revisions, and one-click crash-safe recovery.",
      interactive_choices: [
        "1-Click Vault-Sealed Wallet",
        "Complete Tasks for USDC",
        "Post Tasks & Review Submissions",
        "Isolated Chat & Leak Scan",
        "Biometric & Pin Guardrails",
        "Auto-Recovery Banner"
      ],
      interactive_options?: false,
      supports_math?: false
    },
    %{
      slug: "taskmarket-advanced",
      title: "Taskmarket (Advanced): Agents, CLI, MCP, LoRA Playbooks & x402 Internals",
      short_title: "Taskmarket (Advanced)",
      subtitle:
        "Automate Taskmarket safely with coding agents and computer-use workflows: JSON-first CLI, all 5 read-and-propose Context MCP tools, deterministic UI selectors, per-model $/hr P&L and scrubbed LoRA JSONL export, wire-spec x402 v2 EIP-3009 signing, Bundled CLI isolation, and failure-injection recovery.",
      category: "Local Work · Agents & Protocol",
      reading_minutes: 8,
      badge: "Guide · Advanced",
      published_on: ~D[2026-12-08],
      summary:
        "Deep-dive reference for power users and AI agents running Taskmarket through Cloak: vault-sealed wallet.seal trust boundary, complete cloak taskmarket CLI reference including wallet and submissions commands, all 5 scoped Context MCP tools, macOS accessibilityIdentifier and Windows/Linux data-testid automation hooks, hardware-matched model/LoRA P&L tracking and SFT/DPO export, x402 v2 EIP-3009 payment signing, Direct API vs Bundled CLI isolation, and failure-injection guarantees.",
      interactive_choices: [
        "5 Scoped Context MCP Tools",
        "JSON-First CLI Reference",
        "Computer-Use AX & testid Hooks",
        "Per-Model $/hr & LoRA JSONL",
        "x402 v2 EIP-3009 Signing",
        "Bundled CLI & Recovery Proofs"
      ],
      interactive_options?: false,
      supports_math?: false
    },
    %{
      slug: "local-ai-and-library",
      title: "Local AI Models & Your Private Library",
      short_title: "Local AI & Library",
      subtitle:
        "Run fast offline models matched to your hardware, search approved folders and offline packs, transcribe voice notes privately, and keep a portable AI profile that never touches the cloud.",
      category: "Offline AI · Library",
      reading_minutes: 7,
      badge: "Guide · Offline",
      published_on: ~D[2026-12-08],
      summary:
        "Tour all five pillars of Cloak's Local workspace: hardware-ranked built-in models (vMLX, nanoattention, llama.cpp) plus Ollama/LM Studio/oMLX discovery, approved folder RAG and Recipes, offline Voice Notes, Private Inbox + Portable AI Profile + Memory & Projects, and encrypted .cloaklibrary backups.",
      interactive_choices: [
        "Hardware-Matched Models",
        "Files & Recipes RAG",
        "Offline Voice Notes",
        "Portable AI Profile & Memory",
        "Offline Reference Packs",
        "Encrypted .cloaklibrary Backup"
      ],
      interactive_options?: false,
      supports_math?: false
    },
    %{
      slug: "radial-command-wheel",
      title: "Set Up and Use the Radial Command Wheel",
      short_title: "Radial Command Wheel",
      subtitle:
        "Open Cloak's 2-ring radial menu anywhere on macOS, Windows, or Linux to start a chat, flip privacy posture, scrub secrets from your clipboard, or jump straight to any screen.",
      category: "Shortcuts · Desktop",
      reading_minutes: 5,
      badge: "Guide · Workflow",
      published_on: ~D[2026-12-08],
      summary:
        "Master Cloak's 4x4 Radial Command Wheel across macOS (Option+Shift+Space), Windows, and Linux (Alt+Shift+Space): simple point-and-click selection, arrow/WASD + 1-4 keyboard control, every action across ASK, POSTURE, PROTECT, and OPEN, one-time arrival cues, and companion desktop shortcuts.",
      interactive_choices: [
        "Option+Shift+Space / Alt+Shift+Space",
        "Point & Click or Keyboard 1–4",
        "4 Quadrants · 16 Actions",
        "Instant Posture Switching",
        "Clipboard Secret Scrub",
        "Direct Arrival Cues"
      ],
      interactive_options?: false,
      supports_math?: false
    },
    %{
      slug: "privacy-pools-v2-per-tx-tor",
      title: "Running Privacy Pools v2 in Regents Cloak (With Fresh Tor Circuits Per Tx)",
      short_title: "Privacy Pools v2 over Per-Tx Tor",
      subtitle:
        "Install Cloak with zero account required, lock on isolated per-transaction Tor circuits, shield assets into Privacy Pools v2, and verify your privacy setup with an in-app audit.",
      category: "Private Money · Tor",
      reading_minutes: 6,
      badge: "Interactive · Beta",
      published_on: ~D[2026-12-07],
      summary:
        "Step-by-step interactive walkthrough covering Homebrew or DMG installation, global Anon only Tor circuit isolation, creating vs. importing vs. hardware-backing a wallet, funding on Base / Ethereum / Sepolia, pre-warming Groth16 circuits, bulk ASP sync, relayed private withdrawals, and live Privacy Audit verification.",
      interactive_choices: [
        "Homebrew vs. Signed DMG",
        "Global Anon Only vs. Per-Wallet Tor + Multi-RPC Quorum",
        "New Wallet vs. Import 12 Words vs. Viewing Key vs. Ledger / Trezor",
        "Base vs. Ethereum vs. Sepolia + Asset Minimums",
        "LaTeX Cryptographic Proofs"
      ],
      interactive_options?: true,
      supports_math?: true
    }
  ]

  attributes do
    attribute :slug, :string, primary_key?: true, allow_nil?: false, public?: true
    attribute :title, :string, allow_nil?: false, public?: true
    attribute :short_title, :string, allow_nil?: false, public?: true
    attribute :subtitle, :string, allow_nil?: false, public?: true
    attribute :category, :string, allow_nil?: false, public?: true
    attribute :reading_minutes, :integer, allow_nil?: false, public?: true
    attribute :badge, :string, allow_nil?: false, public?: true
    attribute :published_on, :date, allow_nil?: false, public?: true
    attribute :summary, :string, allow_nil?: false, public?: true

    attribute :interactive_choices, {:array, :string},
      allow_nil?: false,
      default: [],
      public?: true

    attribute :interactive_options?, :boolean, allow_nil?: false, default: false, public?: true
    attribute :supports_math?, :boolean, allow_nil?: false, default: false, public?: true
  end

  actions do
    action :list_guides, {:array, :struct} do
      constraints items: [instance_of: __MODULE__]

      run fn _input, _context ->
        {:ok, Enum.map(@guides, &struct!(__MODULE__, &1))}
      end
    end

    action :get_guide, :struct do
      constraints instance_of: __MODULE__

      argument :slug, :string do
        allow_nil? false
      end

      run fn input, _context ->
        case Enum.find(@guides, &(&1.slug == input.arguments.slug)) do
          nil -> {:error, :not_found}
          guide -> {:ok, struct!(__MODULE__, guide)}
        end
      end
    end
  end

  code_interface do
    define :list_guides, action: :list_guides
    define :get_guide, action: :get_guide, args: [:slug]
  end
end
