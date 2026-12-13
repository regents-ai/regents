defmodule RegentsWeb.Ios do
  @moduledoc """
  Regents Mobile's shared metadata for iOS (TestFlight) and Android (Alpha
  direct APK download), live changelog metadata, Schema.org JSON-LD graph, and
  Markdown mirror for `/mobile`.

  The landing page (`RegentsWeb.Ios.IosLive`), its Markdown representation
  (`markdown/0`), and its structured data (`structured_data/0`) all read from
  this single source of truth.
  """
  use Boundary, deps: [RegentsWeb, RegentsWeb.Cloak], exports: [IosLive]

  alias RegentsWeb.Changelog
  alias RegentsWeb.Cloak

  @fallback_testflight_url "https://apps.apple.com/app/testflight/id899247664"
  @source_url "https://github.com/regents-ai/ios"
  @android_source_url "https://github.com/regents-ai/android"
  @changelog_path "/changelog/ios"
  @docs_path "/docs/iphone"
  @cloak_path "/cloak"

  @heading_lead "Meet Regents Mobile."
  @heading_muted "Private AI, Base USDC, and Cloak Desktop in your pocket."
  @subtitle "Native iOS 18+ (TestFlight) and Android 11+ (Alpha direct download) companion to Regents Cloak on macOS, Windows, and Linux: offline on-device AI chat, gasless Base Smart Account USDC, Coinbase App2App and Apple Pay express funding, biometric Slide-to-Sign approvals, and zero-config Cloak Desktop companion control."

  @capabilities [
    "iOS 18+",
    "Android 11+",
    "Inkling 2 Mini",
    "Cloak Desktop",
    "Base USDC",
    "Face ID"
  ]

  @companion_wallets [
    %{
      id: "boundless",
      name: "Boundless Tempo",
      rail: "Tempo USDC.e · MPP channels",
      balance: "$84.20",
      status: "Synced",
      accent: "lilac"
    },
    %{
      id: "surplus",
      name: "Surplus Base",
      rail: "Base x402 USDC · :zdr",
      balance: "$312.00",
      status: "1-tap refill",
      accent: "lime"
    },
    %{
      id: "venice",
      name: "Venice DIEM",
      rail: "Private TEE inference",
      balance: "42.8 DIEM",
      status: "Active",
      accent: "lilac"
    },
    %{
      id: "shielded",
      name: "Private Money",
      rail: "RAILGUN · Privacy Pools v2 · zkAPI",
      balance: "0.14 ETH",
      status: "Isolated",
      accent: "coral"
    }
  ]

  @phone_tabs [
    %{
      id: "wallet",
      label: "Wallet",
      chapter: "lime",
      title: "Base Smart Account",
      balance: "1,248.50",
      unit: "USDC",
      subtitle: "Gasless on Base · Connected vaults"
    },
    %{
      id: "chat",
      label: "Chat",
      chapter: "lilac",
      title: "Inkling 2 Mini",
      badge: "Offline · MLX",
      prompt: "Summarize Q4 treasury spend across our paired Base agents.",
      reply:
        "Across 3 paired agents, Base USDC spend totaled $142.80 this week — 68% under your daily guardrails with zero rejected signatures."
    },
    %{
      id: "agents",
      label: "Agents",
      chapter: "coral",
      title: "Spend Guardrails",
      daily_used: "$14.20",
      daily_cap: "$50.00",
      agents: [
        %{name: "Hermes Coder", rail: "Venice x402", spent: "$9.40", state: "Active"},
        %{name: "Cloak Desktop", rail: "Bonjour LAN", spent: "$4.80", state: "Active"}
      ]
    },
    %{
      id: "requests",
      label: "Requests",
      chapter: "lilac",
      title: "Approval Queue",
      merchant: "Venice x402 Top-Up",
      amount: "12.00 USDC",
      network: "Base · Gasless · Face ID"
    }
  ]

  @onboarding_steps [
    %{
      step: "01",
      kicker: "Identity · 10 sec",
      title: "Passkey or Sign in with Apple",
      body:
        "No 24-word seed phrases to lose. Create a hardware-bound Privy passkey inside Apple's Secure Enclave or continue with Sign in with Apple."
    },
    %{
      step: "02",
      kicker: "Express funding · 35 sec",
      title: "Coinbase App2App or Guest Apple Pay",
      body:
        "Jump straight into Coinbase via Apple App Attest verified App2App handoff, or fund in one sheet with Guest Apple Pay — no exchange tabs or copy-pasted addresses."
    },
    %{
      step: "03",
      kicker: "Ready · 60 sec",
      title: "Gasless Base USDC Smart Account",
      body:
        "Your first dollar settles directly into your non-custodial Base Smart Account, ready to send, top up Venice x402, pay agent requests, or refill Cloak Desktop."
    }
  ]

  @accordion_items [
    %{
      index: 0,
      id: "slide-to-sign",
      eyebrow: "Biometric authorization",
      title: "Slide-to-Sign with Face ID",
      summary:
        "Deliberate drag-to-confirm physics backed by Face ID and Secure Enclave hardware keys. Every Base USDC send, agent payment, and remote Cloak Desktop co-sign requires explicit human intent.",
      stage_badge: "Face ID · Hardware Key",
      stage_title: "Venice x402 Top-Up",
      stage_amount: "12.00 USDC",
      stage_meta: "Base Smart Account · Gasless · $0.00 fee",
      stage_detail: "Remote co-sign verified by Secure Enclave"
    },
    %{
      index: 1,
      id: "universal-qr",
      eyebrow: "4 protocols · 1 viewfinder",
      title: "Universal 4-in-1 QR Scanner",
      summary:
        "Point your camera once. Regents automatically detects regents.sh web passkey sign-in challenges, Cloak Desktop (macOS, Windows, Linux) LAN/Tailscale pairing invites, Agent SIWA pairing codes, and Base EIP-681 USDC payment URIs.",
      stage_badge: "Auto-Detect Viewfinder",
      stage_title: "Four instant camera routes",
      stage_routes: [
        %{label: "regents.sh Web Sign-In", tag: "Passkey Challenge"},
        %{label: "Cloak Desktop Companion", tag: "LAN + Tailscale v2"},
        %{label: "Agent Pairing", tag: "SIWA Key"},
        %{label: "Base Payment", tag: "EVM / EIP-681 USDC"}
      ]
    },
    %{
      index: 2,
      id: "cloak-pocket",
      eyebrow: "macOS · Windows · Linux Companion",
      title: "Cloak Desktop in Your Pocket",
      summary:
        "Pairs with Cloak on macOS, Windows, or Linux over local Bonjour (_cloak-handoff._tcp) with automatic Tailscale failover. Inspect Connected Vaults, route chats to your computer's offline models, refill Base x402 or Tempo rails, and keep tabs on Darkbloom and Antseed idle earning.",
      stage_badge: "_cloak-handoff._tcp · 4ms",
      stage_title: "Connected Desktop Vaults",
      stage_detail: "Encrypted .cloakvault recovery guardian synced to Secure Enclave"
    },
    %{
      index: 3,
      id: "jit-waterfall",
      eyebrow: "Zero failed checkouts",
      title: "Just-in-Time Funding Waterfall",
      summary:
        "Short a few USDC when approving an agent request or sending to a friend? Regents opens an inline funding waterfall right inside Send, Venice x402 Top-Up, and Agent Requests without losing your screen.",
      stage_badge: "Inline Waterfall",
      stage_title: "Auto-bridges shortfall in place",
      stage_steps: [
        %{name: "Base Smart Account", value: "$8.50 available", state: "Used"},
        %{name: "Coinbase App2App", value: "+$10.00 express", state: "Top-up"},
        %{name: "Agent Request #418", value: "12.00 USDC settled", state: "Complete"}
      ]
    },
    %{
      index: 4,
      id: "spend-guardrails",
      eyebrow: "Per-agent policy limits",
      title: "Spend Guardrails & Kill Switch",
      summary:
        "Set per-transaction and daily USD ceilings for every paired agent and Cloak Desktop instance. Watch live spend meters fill in real time and pause Cloak Incognito connected coding agents immediately with a single tap.",
      stage_badge: "Fail-Closed Policy",
      stage_title: "Live Daily Budget Meters",
      stage_meters: [
        %{name: "Hermes Coder", used: "$9.40", cap: "$30.00", pct: "31%"},
        %{name: "Cloak Incognito Gateway", used: "$4.80", cap: "$20.00", pct: "24%"}
      ]
    },
    %{
      index: 5,
      id: "apple-surfaces",
      eyebrow: "System-native iOS 18+",
      title: "Widgets, Dynamic Island & Action Button",
      summary:
        "Track 9.45 GB Inkling weight verification and Coinbase settlements in Dynamic Island, check masked USDC balances on your Lock Screen, launch private Inkling chats from Control Center or Action Button, and hand off Safari links via Share Extension.",
      stage_badge: "WidgetKit · ActivityKit",
      stage_title: "Always one glance away",
      stage_chips: [
        "Dynamic Island Live Activity",
        "Home & Lock Screen Widgets",
        "Control Center + Action Button",
        "Private Share Extension"
      ]
    }
  ]

  @surfaces [
    %{
      id: "iphone",
      label: "iPhone",
      eyebrow: "iOS 18+ Native App",
      headline: "Built for one-handed speed and ⌘K keyboard reach.",
      body:
        "Navigate Wallet, Private Chat, Paired Agents, and Approval Requests at 120Hz. Pull up the Spotlight-style ⌘K Quick Actions palette, use Home Screen 3D-Touch shortcuts, or lock behind Face ID with an instant App Switcher privacy curtain.",
      metrics: [
        %{label: "Shortcuts", value: "⌘1–4 · ⌘K · ⌘N"},
        %{label: "Offline MLX", value: "8 GB+ RAM · 13 GB free"},
        %{label: "Ledger", value: "BaseScan + CSV/JSON"}
      ]
    },
    %{
      id: "island",
      label: "Dynamic Island",
      eyebrow: "ActivityKit Live Activities",
      headline: "Live progress while you stay in other apps.",
      body:
        "Follow 9.45 GB Inkling 2 Mini model downloads, SHA-256 weight verification, and active Coinbase onramp or offramp settlements right in the Dynamic Island and Lock Screen without babysitting a spinner.",
      metrics: [
        %{label: "Inkling 2 Mini", value: "9.45 GB · SHA-256"},
        %{label: "Coinbase Flow", value: "Live settlement state"},
        %{label: "Cellular Guard", value: "Low Data Mode aware"}
      ]
    },
    %{
      id: "widgets",
      label: "Widgets",
      eyebrow: "Home Screen · Lock Screen · Control Center",
      headline: "Glanceable balances that respect Privacy Mode.",
      body:
        "Backed by App Group storage, Regents widgets show Base Smart Account USDC, Total with Agents, pending payment requests, and Inkling offline readiness — automatically masking every figure when Universal Privacy Mode is enabled.",
      metrics: [
        %{label: "App Group", value: "PrivacyInfo.xcprivacy"},
        %{label: "Privacy Mode", value: "Instant mask sync"},
        %{label: "Control Center", value: "New Chat & Requests"}
      ]
    },
    %{
      id: "mac",
      label: "Cloak Desktop",
      eyebrow: "macOS · Windows · Linux Companion",
      headline: "Your computer's four Cloak pillars, controlled from anywhere.",
      body:
        "Pairs via one QR scan over _cloak-handoff._tcp with seamless Tailscale failover. Continue offline local AI chats (Qwen 3.5/3.8, Inkling 2 Mini) on the couch, co-sign Cloak Incognito and private-money actions with Face ID, protect .cloakvault backups in Secure Enclave, and monitor Darkbloom & Antseed idle earning.",
      metrics: [
        %{label: "Platforms", value: "macOS · Win · Linux"},
        %{label: "Transport", value: "LAN + Tailscale"},
        %{label: "Recovery", value: ".cloakvault Guardian"}
      ]
    }
  ]

  @security_layers [
    %{
      index: 0,
      badge: "Layer 01",
      title: "Secure Enclave",
      detail: "Hardware passkeys & Face ID co-signing keys never leave Apple silicon."
    },
    %{
      index: 1,
      badge: "Layer 02",
      title: "Apple App Attest",
      detail:
        "Cryptographic device & binary attestation on Coinbase App2App and session handoffs."
    },
    %{
      index: 2,
      badge: "Layer 03",
      title: ".cloakvault Guardian",
      detail:
        "Encrypted wallet recovery guardian protecting Cloak Desktop's local and private-money vaults."
    },
    %{
      index: 3,
      badge: "Layer 04",
      title: "Inkling 2 Mini MLX",
      detail: "9.45 GB SHA-256 verified weights running 100% offline on 8 GB+ iPhones."
    }
  ]

  @capsules [
    %{label: "Base x402", accent: "base"},
    %{label: "Coinbase App2App", accent: "base"},
    %{label: "Privy Passkeys", accent: "lilac"},
    %{label: "Inkling 2 Mini MLX", accent: "lilac"},
    %{label: "Cloak Desktop", accent: "lime"},
    %{label: "RAILGUN & Privacy Pools", accent: "coral"},
    %{label: "Venice & NEAR TEE", accent: "coral"},
    %{label: "Darkbloom & Antseed", accent: "lime"}
  ]

  @privacy_pillars [
    %{
      eyebrow: "Zero-leak boundaries",
      title: "Hardware-Grade Privacy",
      body:
        "An App Switcher Privacy Curtain shields balances before iOS captures a snapshot, optional Face ID App Lock adds a 30-second background grace window, and validated PrivacyInfo.xcprivacy manifests cover the main app, WidgetKit extension, and private Share Extension."
    },
    %{
      eyebrow: "Synchronized across surfaces",
      title: "One Universal Privacy Mode",
      body:
        "Flip one switch to mask sensitive figures everywhere at once — Wallet hero balance, Connected Vaults, Unified Activity ledger, Home & Lock Screen Widgets, and Dynamic Island — and switch any cloud thread to Offline Inkling in one tap."
    }
  ]

  @craft_grid [
    %{
      icon: "swiftui",
      title: "100% Native SwiftUI",
      body:
        "Pure Swift and SwiftUI across iPhone, WidgetKit, ActivityKit, and Share Extension — zero webview chrome and full AX3 Dynamic Type support."
    },
    %{
      icon: "metal",
      title: "120Hz Metal & Canvas",
      body:
        "ProMotion-tuned springs, Reduce-Motion-safe settlement shimmers, and hardware Metal acceleration for smooth scrolling and local MLX inference."
    },
    %{
      icon: "inkling",
      title: "On-Device Inkling",
      body:
        "Run Inkling 2 Mini completely offline on 8 GB+ iPhones (13 GB free storage) with live NWPathMonitor offline posture and cellular download guards."
    },
    %{
      icon: "coinbase",
      title: "Coinbase App2App",
      body:
        "Express first-dollar funding via Apple App Attest verified Coinbase handoff or Guest Apple Pay straight into your gasless Base Smart Account."
    },
    %{
      icon: "faceid",
      title: "Face ID Slide-to-Sign",
      body:
        "Deliberate tactile drag confirmation paired with Face ID for every Base USDC send, agent request, and remote Cloak Desktop co-sign."
    },
    %{
      icon: "island",
      title: "Dynamic Island & Widgets",
      body:
        "Live Activities for Inkling weight verification and Coinbase transfers, plus Lock Screen widgets, Control Center controls, and Share Extension."
    },
    %{
      icon: "cloak",
      title: "Cloak Desktop Companion",
      body:
        "Zero-config Bonjour LAN discovery with Tailscale failover across macOS, Windows, and Linux to monitor vaults, continue local chats, and co-sign desktop spend."
    },
    %{
      icon: "account",
      title: "Unified Regents Account",
      body:
        "One Regents identity card, QR web sign-in approval, Unified Activity ledger with BaseScan receipts, and formula-safe CSV/JSON export."
    }
  ]

  @fallback_release %{
    id: "testflight-24",
    date: ~D[2026-12-08],
    version: "Public TestFlight 24 (Approved)",
    title:
      "Public TestFlight 24 Approved — Fixed SIWA pairing, guaranteed Back/Close navigation, contextual ? Help & feedback, and Phone + Desktop + Web guide",
    summary:
      "Approved by Apple Beta App Review for Public TestFlight (2.0.0 build 24). Fixes SIWA agent pairing code and server contract decoding, switches sheets to native navigation with guaranteed Back/Close exits, adds a top-left ? Help & direct feedback button on every screen, marks Tweet Writer as Coming Soon, and adds an optional Phone + Cloak Desktop + Web setup guide.",
    improvements: [],
    fixes: []
  }

  def heading_lead, do: @heading_lead
  def heading_muted, do: @heading_muted
  def subtitle, do: @subtitle
  def capabilities, do: @capabilities
  def companion_wallets, do: @companion_wallets
  def phone_tabs, do: @phone_tabs
  def onboarding_steps, do: @onboarding_steps
  def accordion_items, do: @accordion_items
  def surfaces, do: @surfaces
  def security_layers, do: @security_layers
  def capsules, do: @capsules
  def privacy_pillars, do: @privacy_pillars
  def craft_grid, do: @craft_grid
  def source_url, do: @source_url
  def changelog_path, do: @changelog_path
  def docs_path, do: @docs_path
  def cloak_path, do: @cloak_path
  def fallback_testflight_url, do: @fallback_testflight_url

  @doc """
  Resolves the TestFlight URL from `IOS_TESTFLIGHT_URL` or `:ios_testflight_url`
  config, falling back cleanly to Apple's official TestFlight App Store listing.
  """
  @spec testflight_url() :: String.t()
  def testflight_url do
    configured_testflight_url() || @fallback_testflight_url
  end

  @doc """
  Returns true when an explicit direct TestFlight join URL is configured via
  `IOS_TESTFLIGHT_URL` or application config.
  """
  @spec direct_testflight_invite?() :: boolean()
  def direct_testflight_invite? do
    not is_nil(configured_testflight_url())
  end

  defp configured_testflight_url do
    raw =
      System.get_env("IOS_TESTFLIGHT_URL") ||
        Application.get_env(:regents, :ios_testflight_url)

    case raw do
      url when is_binary(url) ->
        trimmed = String.trim(url)

        if trimmed != "" and String.starts_with?(trimmed, "https://") do
          trimmed
        else
          nil
        end

      _ ->
        nil
    end
  end

  @doc "Latest published Android direct-download release metadata from `RegentsWeb.Cloak`."
  @spec android_release() :: map()
  def android_release, do: Cloak.android_beta_release()

  @doc "Canonical GitHub source repository URL for Regents Mobile on Android."
  @spec android_source_url() :: String.t()
  def android_source_url, do: @android_source_url

  @doc "Latest published iOS TestFlight release metadata from `RegentsWeb.Changelog`."
  @spec latest_release() :: map()
  def latest_release do
    case Changelog.releases("ios") do
      [latest | _] -> latest
      [] -> @fallback_release
    end
  end

  @doc "Concise build pill label derived from the latest iOS and Android releases."
  @spec build_label() :: String.t()
  def build_label do
    rel = latest_release()
    "iOS #{rel.version} · Android Alpha"
  end

  @doc """
  Schema.org JSON-LD graph for `/mobile`. Extends the site's `Organization` and
  `WebSite` graph with a dedicated `SoftwareApplication` node for Regents Mobile
  (iOS 18+ TestFlight and Android 11+ Alpha direct APK).
  """
  @spec structured_data() :: map()
  def structured_data do
    base = RegentsWeb.PublicDocuments.structured_data()
    rel = latest_release()

    software = %{
      "@type" => "SoftwareApplication",
      "@id" => RegentsWeb.PublicDocuments.url("/mobile#software"),
      "name" => "Regents Mobile",
      "alternateName" => ["Regents for iPhone", "Regents iOS", "Regents Android"],
      "applicationCategory" => "FinanceApplication",
      "applicationSubCategory" => "UtilitiesApplication",
      "operatingSystem" => "iOS 18.0 or later, Android 11 or later",
      "softwareVersion" => rel.version,
      "datePublished" => Date.to_iso8601(rel.date),
      "url" => RegentsWeb.PublicDocuments.url("/mobile"),
      "downloadUrl" => testflight_url(),
      "installUrl" => RegentsWeb.PublicDocuments.url(@docs_path),
      "softwareHelp" => RegentsWeb.PublicDocuments.url(@docs_path),
      "isAccessibleForFree" => true,
      "author" => %{"@id" => RegentsWeb.PublicDocuments.url("/#organization")},
      "publisher" => %{"@id" => RegentsWeb.PublicDocuments.url("/#organization")},
      "description" => @subtitle,
      "sameAs" => [@source_url, @android_source_url],
      "offers" => %{
        "@type" => "Offer",
        "price" => "0",
        "priceCurrency" => "USD",
        "description" =>
          "Free native iOS 18+ (TestFlight) and Android 11+ (Alpha direct APK) app with gasless Base USDC Smart Account and offline on-device AI chat."
      }
    }

    Map.update!(base, "@graph", &(&1 ++ [software]))
  end

  @doc "The `/mobile` page as canonical Markdown when `Accept: text/markdown` is requested."
  @spec markdown() :: String.t()
  def markdown do
    rel = latest_release()
    android = android_release()
    tf_url = testflight_url()

    steps_md =
      Enum.map_join(@onboarding_steps, "\n", fn step ->
        "- **#{step.step} · #{step.title} (#{step.kicker}):** #{step.body}"
      end)

    accordion_md =
      Enum.map_join(@accordion_items, "\n", fn item ->
        "- **#{item.title}:** #{item.summary}"
      end)

    surfaces_md =
      Enum.map_join(@surfaces, "\n", fn s ->
        "- **#{s.label} (#{s.eyebrow}):** #{s.headline} #{s.body}"
      end)

    layers_md =
      Enum.map_join(@security_layers, "\n", fn layer ->
        "- **#{layer.badge} · #{layer.title}:** #{layer.detail}"
      end)

    craft_md =
      Enum.map_join(@craft_grid, "\n", fn card ->
        "- **#{card.title}:** #{card.body}"
      end)

    privacy_md =
      Enum.map_join(@privacy_pillars, "\n\n", fn pillar ->
        "### #{pillar.title}\n\n#{pillar.body}"
      end)

    """
    # #{@heading_lead} #{@heading_muted}

    #{build_label()} · #{Date.to_iso8601(rel.date)}

    #{@subtitle}

    - [iOS — Get TestFlight](#{tf_url})
    - [Android — Alpha testing: direct download (#{android.apk_filename}, #{android.apk_size_label})](#{android.apk_url}) (SHA-256 `#{android.apk_sha256}`)
    - [Android Install Guide](#{RegentsWeb.PublicDocuments.url(android.guide_path)})
    - [iOS Changelog (#{rel.version})](#{RegentsWeb.PublicDocuments.url(@changelog_path)})
    - [iPhone Installation & Compatibility Docs](#{RegentsWeb.PublicDocuments.url(@docs_path)})
    - [Regents Cloak Desktop (macOS, Windows, Linux)](#{RegentsWeb.PublicDocuments.url(@cloak_path)})
    - [iOS Source on GitHub](#{@source_url}) · [Android Source on GitHub](#{@android_source_url})

    ## Complementary to Regents Cloak Desktop (4 Pillars)

    Regents Mobile pairs with Regents Cloak on macOS, Windows, and Linux:

    - **Offline, local AI:** Inkling 2 Mini on iPhone (Apple MLX, $0, 0 bytes out) complements Cloak Desktop's matched local models (Qwen 3.5 4B, Inkling 2 Mini at ~74 tok/s on M4 Max, vision GGUFs & DFlash 2, Qwen 3.8 27B, Qwen 3.8 Flash Next, Ollama & LM Studio).
    - **Private cloud AI aggregator & Cloak Incognito:** Venice and Boundless on iPhone complement Cloak Desktop's NEAR AI (E2EE v4 TEE), Venice AI (Private/TEE + DIEM), Boundless (Tempo MPP), Surplus Intelligence (:zdr), and zkAPI Anon Inference (Tor + cover traffic + local prompt rewrite) behind 3 instant locks and Cloak Incognito (127.0.0.1:8742).
    - **Private money for you and your agents:** Gasless Base Smart Account, Coinbase App2App / Apple Pay funding, Face ID Slide-to-Sign co-signing, and `.cloakvault` Secure Enclave recovery complement Cloak Desktop's RAILGUN, Privacy Pools v2 (Base ppUSDC -> x402), one-time zkAPI anonymous credentials, Base x402 USDC, Tempo MPP channels, and post-quantum LeanSPHINCS / EIP-8141 Frames bounded by Spend Guardrails and 15-19 TLA+ verified formal models.
    - **Earn when your computer is idle:** Companion visibility for native Darkbloom (0% Regents cut, live) and Antseed (peer-to-peer USDC inference marketplace, holding for Antseed Colony open-source release) compute serving on your desktop.

    ## Compatibility

    | Capability | Requirement | What works |
    | --- | --- | --- |
    | **iOS App compatible** | iPhone running **iOS 18 or newer** | Cloud chat (Venice or Boundless), paired agent status & Face ID Slide-to-Sign payment review, gasless Base USDC Smart Account, Cloak Desktop Companion (macOS, Windows, Linux) |
    | **iOS Offline Inkling** | **iOS 18+**, at least **8 GB RAM** (iPhone 15 Pro / iPhone 16 series or newer), and **13 GB free storage** | Local on-device Inkling 2 Mini MLX chat (9.45 GB SHA-256 verified weights) without network access after downloading in Control Deck |
    | **Android Alpha (Direct APK)** | **#{android.min_os}** · #{android.arch} · 4 GB+ RAM (7.5 GB+ RAM for offline LiteRT-LM models) | Signed APK direct download (`#{android.tag}` · #{android.apk_size_label}, Zero Firebase) with cloud chat, offline models, Base USDC wallet, and Cloak Desktop pairing |

    ## 60-Second First Dollar

    #{steps_md}

    ## Built to Drive Your Agents and Cloak Desktop

    #{accordion_md}

    ## Made for Every Surface You Carry

    #{surfaces_md}

    ## Four Layers of Hardware-Bound Security

    #{layers_md}

    ## Ecosystem & Privacy

    Integrates with #{Enum.map_join(@capsules, ", ", & &1.label)}.

    #{privacy_md}

    ## Apple-Native Engineering

    #{craft_md}

    ## Latest Release: #{rel.version} (#{Date.to_iso8601(rel.date)})

    **#{rel.title}**

    #{rel.summary}
    """
  end
end
