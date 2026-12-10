defmodule RegentsWeb.Cloak do
  @moduledoc """
  Regents Cloak's shared metadata and copy, in the order `/cloak` shows them.
  The landing page (`RegentsWeb.Cloak.CloakLive`), its Markdown view
  (`markdown/0`), the product directory (`RegentsWeb.ProductDirectory` /
  `/api/v1/products/cloak`), and Cloak docs version placeholders all read from
  this single source of truth.
  """
  use Boundary,
    deps: [Regents.Cloak, RegentsWeb],
    exports: [CloakLive, Guides, GuidesLive, GuidesController, Journey]

  # The heading's two lines (the second is set smaller) and the subtitle: change their words here.
  # The subtitle's first sentence is also the page's description in `RegentsWeb.PublicDocuments`;
  # change it there too.
  # LOCKED COPY (Sean, 2026-12-09): Do NOT change this hero headline without explicit founder approval.
  @heading [
    "Your computer can be your AI."
  ]
  @subtitle "Free, open-source (MIT) macOS, Windows, and Linux app uniting four pillars: offline local AI matched to your RAM and GPU, a private cloud AI aggregator (NEAR AI E2EE v4 TEE, Venice AI, Boundless Tempo MPP, Surplus :zdr, zkAPI over Tor) + CloakDoor (127.0.0.1:8742), private money for you and your agents (RAILGUN, Privacy Pools v2, zkAPI credentials, Base x402, Tempo MPP, LeanSPHINCS Frames), and idle compute earning (Darkbloom & Antseed)."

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
      title: "Offline models & archives",
      summary:
        "Hardware-matched MLX and GGUF models (Inkling 2 Mini, Qwen 3.5 / 3.8) plus offline Kiwix, DevDocs, legal and medical packs with 0 bytes leaving your computer.",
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
      title: "Private cloud & CloakDoor",
      summary:
        "Switch per thread across NEAR AI hardware TEE, Venice, Boundless, Surplus (:zdr), and zkAPI — or route coding agents through 127.0.0.1:8742 with fail-closed secret blocking.",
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
      title: "Earn on idle compute",
      summary:
        "Set exact In-Use and Idle compute and RAM limits for Darkbloom, Antseed (soon*), and local-only Taskmarket jobs behind a vault wallet and Touch ID.",
      start: 11.0,
      finish: 18.0,
      still: "/images/cloak/cloak-app-work.jpg",
      alt:
        "Regents Cloak macOS Work workspace showing Darkbloom In-Use and Idle compute limits, Antseed, and Taskmarket with vault wallet and Touch ID guardrails"
    }
  ]
  @releases_url "https://github.com/regents-ai/cloak/releases"
  @download_hub_path "/cloak/download"
  @download_page_path "/cloak/download/mac"
  @windows_beta_release %{
    version: "0.10.4",
    tag: "windows-0.10.4-beta.1",
    exe_filename: "Regents.Cloak_0.10.4_x64-setup.exe",
    exe_url:
      "https://github.com/regents-ai/cloak/releases/download/windows-0.10.4-beta.1/Regents.Cloak_0.10.4_x64-setup.exe",
    exe_sha256: "e54d8eb7007fd8df9ac9be3eed4b16a0973789facae1a095d50098e23e090cb5",
    exe_sig_url:
      "https://github.com/regents-ai/cloak/releases/download/windows-0.10.4-beta.1/Regents.Cloak_0.10.4_x64-setup.exe.sig",
    msi_filename: "Regents.Cloak_0.10.4_x64_en-US.msi",
    msi_url:
      "https://github.com/regents-ai/cloak/releases/download/windows-0.10.4-beta.1/Regents.Cloak_0.10.4_x64_en-US.msi",
    msi_sha256: "364770f3917273e4e37b403c9b7547ab96ecd832ac0497b06ac5f3c76006f53a",
    msi_sig_url:
      "https://github.com/regents-ai/cloak/releases/download/windows-0.10.4-beta.1/Regents.Cloak_0.10.4_x64_en-US.msi.sig",
    release_url: "https://github.com/regents-ai/cloak/releases/tag/windows-0.10.4-beta.1"
  }
  @linux_beta_release %{
    version: "0.10.4",
    tag: "linux-0.10.4-beta.1",
    deb_x64_filename: "Regents.Cloak_0.10.4_amd64.deb",
    deb_x64_url:
      "https://github.com/regents-ai/cloak/releases/download/linux-0.10.4-beta.1/Regents.Cloak_0.10.4_amd64.deb",
    deb_x64_sha256: "250d2934210aa6fab49799c4947095a27d4ad468610ca7296a99e8abb05121d5",
    rpm_x64_filename: "Regents.Cloak-0.10.4-1.x86_64.rpm",
    rpm_x64_url:
      "https://github.com/regents-ai/cloak/releases/download/linux-0.10.4-beta.1/Regents.Cloak-0.10.4-1.x86_64.rpm",
    rpm_x64_sha256: "cc8e3be7d522d8d31fbeaa0ccc960921737a90fea0db1b9fe8c4bbb269338535",
    appimage_x64_filename: "Regents.Cloak_0.10.4_amd64.AppImage",
    appimage_x64_url:
      "https://github.com/regents-ai/cloak/releases/download/linux-0.10.4-beta.1/Regents.Cloak_0.10.4_amd64.AppImage",
    appimage_x64_sha256: "bf01640f85aae3e704225b45c2f9240eb305f33cdb6658c1aaab4ff406c7b218",
    deb_arm64_filename: "Regents.Cloak_0.10.4_arm64.deb",
    deb_arm64_url:
      "https://github.com/regents-ai/cloak/releases/download/linux-0.10.4-beta.1/Regents.Cloak_0.10.4_arm64.deb",
    deb_arm64_sha256: "1fdc901dbc3f17c2aa02b9d9645bb9c0a956e522e65a4450e2077f9fcee30f59",
    rpm_arm64_filename: "Regents.Cloak-0.10.4-1.aarch64.rpm",
    rpm_arm64_url:
      "https://github.com/regents-ai/cloak/releases/download/linux-0.10.4-beta.1/Regents.Cloak-0.10.4-1.aarch64.rpm",
    rpm_arm64_sha256: "0202087810f1866f52d126c27b5e09b04f22772b98e498dc014ec41e90666398",
    sums_url:
      "https://github.com/regents-ai/cloak/releases/download/linux-0.10.4-beta.1/SHA256SUMS.txt",
    release_url: "https://github.com/regents-ai/cloak/releases/tag/linux-0.10.4-beta.1"
  }
  @android_beta_release %{
    version: "3.0.0-beta.2",
    tag: "v3.0.0-beta.2",
    apk_filename: "regents-mobile-3.0.0-beta.2-arm64-release.apk",
    apk_url:
      "https://github.com/regents-ai/android/releases/download/v3.0.0-beta.2/regents-mobile-3.0.0-beta.2-arm64-release.apk",
    apk_sha256: "019c542b4b2bbcb0ff116493ebc75026a60697446ef46423d9769fdae62400cb",
    sums_url:
      "https://github.com/regents-ai/android/releases/download/v3.0.0-beta.2/SHA256SUMS.txt",
    release_url: "https://github.com/regents-ai/android/releases/tag/v3.0.0-beta.2"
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
      tag: "MLX · GGUF",
      meta: "Qwen 3.5/3.8 · Inkling 2 Mini",
      badge: "Offline"
    },
    %{
      name: "Private Cloud",
      tag: "TEE · Tor",
      meta: "NEAR · Venice · Boundless · Surplus · zkAPI",
      badge: "5 providers"
    },
    %{
      name: "Private Money",
      tag: "TLA+ · PQ",
      meta: "RAILGUN · Privacy Pools v2 · x402 · MPP",
      badge: "Guarded"
    },
    %{
      name: "Darkbloom & Antseed",
      tag: "Idle Earn",
      meta: "0% Regents cut · P2P USDC",
      badge: "Earn"
    }
  ]

  @boundaries [
    %{
      icon: "tee",
      title: "Private Data Mask",
      detail:
        "Pre-send credential catching + Rewrite + Rehydration placeholders + opt-in fail-closed NewmeanPII (12.1 MB on-device) across Chat, CloakDoor, and Agent Box",
      status: "Fail-closed"
    },
    %{
      icon: "keychain",
      title: "3-tier Security Profiles",
      detail:
        "Local Mac only, zkAPI only, or Cloud allowed enforced inside Supervisor (blocks CLI, AppleScript & UI bypasses)",
      status: "Enforced"
    },
    %{
      icon: "rewrite",
      title: "Local prompt rewriter",
      detail:
        "Paraphrases user writing style via Qwen 3.5 9B (preserves identifiers, paths, and code verbatim); fails closed on error",
      status: "Style only"
    },
    %{
      icon: "keychain",
      title: "Offline Local Access",
      detail:
        "Saved Project Profiles, approved folders, PDFs, OCR, Local Voice, and Apple PIM stay in Local Mode only — zero cloud or VM path",
      status: "Local Mode"
    },
    %{
      icon: "vm",
      title: "NIC-less Linux microVM",
      detail:
        "Zero virtual network interfaces; exits only via per-chat Tor vsock with optional live cover traffic",
      status: "Isolated"
    },
    %{
      icon: "tee",
      title: "Trust & Proofs, TEE & TLS 1.3",
      detail:
        "Verifies Intel TDX quotes & NVIDIA verdicts before E2EE v3 + response signatures; inspect attestations, build hashes, formal proofs, and export redacted cloud audit receipts",
      status: "Pinned"
    },
    %{
      icon: "tor",
      title: "Spend Guardrails, Cross-Rail Bridge & .cloakvault",
      detail:
        "Daily & monthly USD caps, fail-closed corrupt-ledger quarantine, 1-tap Relay.link + CCTP V2 bridging across all 4 rails, and encrypted .cloakvault wallet recovery",
      status: "Guarded"
    }
  ]

  # Honest layer-by-layer privacy boundaries: each layer does one specific job
  # and intentionally does not claim capabilities belonging to another layer.
  @privacy_layers [
    %{
      id: "privacy-shield",
      name: "Universal Privacy Shield",
      scope: "All 4 Chat cloud rails · CloakDoor (127.0.0.1:8742) · Guest Agent Box",
      does:
        "Hard-blocks leaked secrets (PEM private keys, API keys/tokens, JWTs, wallet keys, .env secrets) pre-send, masks deterministic patterns (paths, emails, ETH addresses, ENS names, non-loopback IPs) and Project/Private Terms via reversible in-memory aliases, and supports opt-in on-device Neural PII (NewmeanPII, 12.1 MB, SHA-256 verified) with fail-closed blocking on error.",
      limit:
        "Neural PII is opt-in; when enabled, inspection errors or an unloaded model block cloud sends by default (503 neural_pii_unavailable) unless you explicitly select Degraded (regex-only) in Settings → Connected Apps → Privacy Shield (responses are tagged X-Cloak-Privacy-Mode: degraded-regex-only). Aliases restore only in human-facing reply text, never in tool-call arguments."
    },
    %{
      id: "local-rewriter",
      name: "Local Rewriter",
      scope: "Private Cloud (Venice, Boundless, zkAPI) · Pi Agent · Connected Apps",
      does:
        "Paraphrases user writing style, filler, and irrelevant personal framing on-device with Qwen 3.5 9B before prompts leave; fails closed if rewriting errors.",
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
      ram: "8 GB–64 GB+ · macOS, Windows & Linux · $0",
      name: "Offline, local AI",
      body:
        "The newest open models matched to your computer's RAM and GPU (Qwen 3.5 4B on 8 GB+, Inkling 2 Mini on Apple MLX at ~74 tok/s on M4 Max, vision GGUFs & DFlash 2 on 16–32 GB+, Qwen 3.8 27B on 36 GB+, Qwen 3.8 Flash Next on 64 GB+, plus Ollama & LM Studio) at $0 with 0 bytes leaving your machine — alongside Local Voice Notes and offline workspace RAG.",
      credit: [
        {:text, "Powered by "},
        {:link, "Thinking Machines", "https://thinkingmachines.ai"},
        {:text, " · "},
        {:link, "BenchLM vs GPT-5", "https://benchlm.ai/compare/gpt-5-vs-inkling-2-mini"}
      ]
    },
    %{
      id: "private-cloud",
      ram: "3 instant locks · TEE, Tor & CloakDoor",
      name: "Private cloud AI aggregator",
      body:
        "One app uniting NEAR AI (E2EE v4 TEE), Venice AI (Private/TEE + DIEM), Boundless (Tempo MPP), Surplus Intelligence (:zdr), and zkAPI Anon Inference (Tor + cover traffic + local prompt rewrite) behind 3 instant locks (Local only, Anon only, All modes) plus CloakDoor (127.0.0.1:8742) for coding agents.",
      credit: [
        {:link, "NEAR AI", "https://cloud.near.ai"},
        {:text, " · "},
        {:link, "Venice", "https://venice.ai"},
        {:text, " · "},
        {:link, "Boundless", "https://boundless.network"},
        {:text, " · "},
        {:link, "zkAPI", "https://x.com/VitalikButerin/status/2111046730959433793"}
      ]
    },
    %{
      id: "private-money",
      ram: "Spend Guardrails · 15–19 TLA+ formal models",
      name: "Private money for you and your agents",
      body:
        "One of the first apps enabling private crypto payments across RAILGUN, Privacy Pools v2 (Base ppUSDC → x402 handoff), one-time zkAPI anonymous credentials, keyless Base x402 USDC, and Tempo MPP payment channels (plus post-quantum LeanSPHINCS / EIP-8141 Frames), bounded by Spend Guardrails, Relay.link cross-rail bridging, Trust & Proofs receipts, and encrypted .cloakvault backups.",
      credit: [
        {:text, "Companion mobile control in "},
        {:link, "Regents for iPhone", "/ios"}
      ]
    },
    %{
      id: "serving",
      ram: "Darkbloom Earn (0% cut) · Antseed P2P USDC (holding for Colony OSS)",
      name: "Earn when your computer is idle",
      body:
        "Serve inference on idle compute with native Darkbloom (0% Regents platform cut, live today) and Antseed (peer-to-peer AI inference marketplace paying USDC on your terms — wired in the companion slot and holding for Antseed Colony's open-source release), backed by automatic battery, thermal, and Quiet Hours guardrails.",
      credit: [
        {:text, "Powered by "},
        {:link, "EigenLayer", "https://eigenlayer.xyz"},
        {:text, "'s "},
        {:link, "Darkbloom", "https://darkbloom.dev"},
        {:text, " · "},
        {:link, "Antseed", "https://antseed.com"}
      ]
    }
  ]

  @api_bullets [
    "Localhost-only http://127.0.0.1:8742 with per-app bearer keys, 1-click Test Connection, and setup presets for Claude Code, Codex, Grok Build, OpenCode, and Goose",
    "Speaks both Anthropic Messages (/v1/messages, streaming, tools, Claude aliases) and OpenAI (/v1/chat/completions, /v1/models)",
    "Routes across all 5 rails—Local ($0), NEAR TEE, Venice (Base USDC), Boundless (Tempo USDC.e), and zkAPI Anon—with opt-in Smart Private Cloud failover",
    "Private Data Mask: pre-send credential catching, Rewrite + Rehydration placeholder masking, and opt-in fail-closed Neural PII (NewmeanPII) with explicit Degraded (regex-only) mode",
    "Fail-closed Spend Guardrails: per-request, daily & monthly USD caps plus corrupt-ledger quarantine (503 spend_ledger_corrupted, never resets allowance)",
    "Built-in Pi coding agent inside an ephemeral, NIC-less Linux microVM (no Local Access or macOS files), native cloak CLI, Trust & Proofs receipts, and progressive Offline Data packs"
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

  @agent %{
    title: "Agent Sandbox & Connected Apps",
    summary:
      "Run Cloak's Pi coding agent inside a throwaway Linux microVM with no Mac file access, or connect Claude Code, Codex, Grok Build, OpenCode, Goose, Hermes, Cline, Aider, and any OpenAI/Anthropic SDK through CloakDoor at http://127.0.0.1:8742 across all 5 rails.",
    bullets: [
      "Anthropic & OpenAI parity: serves /v1/messages (streaming, tool calling, Claude aliases) and /v1/chat/completions across Local ($0), NEAR TEE, Venice (Base USDC), Boundless (Tempo USDC.e), and zkAPI Anon.",
      "Private Data Mask & Spend Guardrails: pre-send credential catching, Rewrite + Rehydration placeholder masking, opt-in fail-closed Neural PII (NewmeanPII) with explicit Degraded (regex-only) opt-in, plus per-request/daily USD caps and corrupt-ledger quarantine.",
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
     "The newest open models matched to your computer's RAM and GPU (Qwen 3.5 4B on 8 GB+, Inkling 2 Mini on Apple MLX at ~74 tok/s on M4 Max, vision GGUFs & DFlash 2 on 16–32 GB+, Qwen 3.8 27B on 36 GB+, Qwen 3.8 Flash Next on 64 GB+, plus Ollama & LM Studio) at $0 with 0 bytes leaving your machine."},
    {"Private cloud AI aggregator",
     [
       {:text, "Unites "},
       {:link, "NEAR AI", "https://cloud.near.ai"},
       {:text, ", "},
       {:link, "Venice", "https://venice.ai"},
       {:text, ", "},
       {:link, "Boundless", "https://boundless.network"},
       {:text, ", Surplus (:zdr), and "},
       {:link, "zkAPI", "https://x.com/VitalikButerin/status/2111046730959433793"},
       {:text, "."}
     ],
     "One app uniting NEAR AI (E2EE v4 TEE), Venice AI (Private/TEE + DIEM), Boundless (Tempo MPP), Surplus Intelligence (:zdr), and zkAPI Anon Inference (Tor + cover traffic + local prompt rewrite) behind 3 instant locks (Local only, Anon only, All modes) plus CloakDoor (127.0.0.1:8742) for coding agents."},
    {"Private money for you and your agents", nil,
     "Private crypto payments across RAILGUN, Privacy Pools v2 (Base ppUSDC -> x402 handoff), one-time zkAPI anonymous credentials, keyless Base x402 USDC, and Tempo MPP payment channels (plus post-quantum LeanSPHINCS / EIP-8141 Frames), bounded by Spend Guardrails and 15 to 19 TLA+ verified formal models."},
    {"Earn when your computer is idle",
     [
       {:text, "Native "},
       {:link, "Darkbloom", "https://darkbloom.dev"},
       {:text, " (0% cut) & "},
       {:link, "Antseed", "https://antseed.com"},
       {:text, "."}
     ],
     "Serve inference on idle compute with native Darkbloom (0% Regents platform cut) and Antseed (peer-to-peer AI inference marketplace paying USDC on your terms) integrations, backed by battery, thermal, and Quiet Hours guardrails."}
  ]

  # The drawn chat window: a synthetic Original -> Sent exchange that shows both
  # what local rephrasing changes (style and irrelevant framing) and what it
  # intentionally keeps (necessary identifiers such as PR #418).
  @window %{
    title: "Chat",
    mode: "zkAPI Anon Inference",
    mode_note: "Local rewrite · Tor · One-time zkAPI key",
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
      "Free built-in models (Qwen 3.5 4B, Inkling 2 Mini, vision GGUFs & DFlash 2, Qwen 3.8 27B, Qwen 3.8 Flash Next) or Ollama / LM Studio",
    "Private cloud AI aggregator" =>
      "NEAR AI (E2EE v4 TEE), Venice AI (Private/TEE + DIEM), Boundless (Tempo MPP), Surplus (:zdr), zkAPI over Tor, and CloakDoor (127.0.0.1:8742)",
    "Private money for you and your agents" =>
      "RAILGUN, Privacy Pools v2 (Base ppUSDC -> x402), zkAPI credentials, Base x402 USDC, Tempo MPP, LeanSPHINCS / EIP-8141 Frames, Spend Guardrails, 15–19 TLA+ models",
    "Earn when your computer is idle" =>
      "Darkbloom (0% Regents cut) & Antseed P2P USDC marketplace (battery, thermal & Quiet Hours guardrails)"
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
      summary: "Runtime boundary & 3-tier Security Profiles",
      body:
        "Regents Cloak is a native macOS app for Apple silicon; this page is product documentation, not a live chat endpoint. A master Security Profile (Local Mac only, zkAPI only, or Cloud allowed in Settings → General → Allowed connections) is enforced inside Supervisor itself across Chat, CloakDoor, Wallets, Tor/VM controls, CLI, AppleScript, and Serving. Threads lock to their mode on turn 1, and opt-in Local Access stays offline in Local AI."
    },
    %{
      id: "modes-and-payments",
      summary: "3 modes, 5 CloakDoor rails & cross-rail payments",
      body:
        "1) Local AI: Apple MLX (Inkling 2 Mini, 10.21 GB download · ~5.6 GB RAM, ~74 tok/s on M4 Max), Metal llama.cpp GGUF (including Ora Computing 2.6bpw & 2.4bpw with libmtmd Photos Q&A), or loopback 127.0.0.1 discovery (LM Studio, Ollama, mlx-serve, Splash, TensorFold) with Saved Project Profiles, Local Voice Notes, and macOS Services & Shortcuts. 2) Private Cloud Inference: opt-in Smart Private Cloud failover across NEAR AI Gateway (Intel TDX + NVIDIA GPU TEE, E2EE v3, TLS 1.3 pinned with opt-in strict hybrid PQ guard), Venice AI (Base USDC x402 or API key), Boundless (Tempo USDC.e MPP), and zkAPI (local Qwen 3.5 9B rewrite + Tor + fresh one-time key per turn from an ETH deposit), plus 1-tap Relay.link + Circle CCTP V2 cross-rail bridging across all 12 pairs (Arc USDC, gasless Base USDC, Tempo USDC.e, zkAPI ETH), card/Apple Pay funding, and encrypted .cloakvault wallet recovery. 3) Inference Serving: EigenLayer's Darkbloom (macOS 27+, signed binary check + Mac Guardrails). CloakDoor (http://127.0.0.1:8742) serves both Anthropic Messages (/v1/messages) and OpenAI (/v1/chat/completions) across all 5 rails with daily & monthly fail-closed Spend Guardrails."
    },
    %{
      id: "privacy-boundaries",
      summary: "Privacy boundaries: Local Rewriter, Private Data Mask, and Local Access",
      body:
        "Each protection layer has a strict scope: 1) Local Rewriter (Qwen 3.5 9B) paraphrases user writing style only and preserves identifiers, names, paths, URLs, and code verbatim (fails closed on error). 2) Private Data Mask (Universal Privacy Shield) runs across all 4 Chat cloud rails, CloakDoor, and the Guest Agent Box (and can be toggled off anytime): pre-send credential checks catch PEM keys, API tokens, JWTs, wallet keys, and .env secrets before upload (never rehydrated), while Rewrite + Rehydration masks emails, paths, wallets, and Project/Private Terms into temporary in-memory placeholders before cloud upload and rehydrates them locally in reply prose (never in tool-call arguments). Opt-in on-device Neural PII (NewmeanPII, 12.1 MB, SHA-256 verified) fails closed by default (503 neural_pii_unavailable) unless you explicitly select Degraded (regex-only) in Settings → Connected Apps → Cloak Firewall (responses include header X-Cloak-Privacy-Mode: degraded-regex-only). 3) Local Access (Saved Project Profile folders, PDFs, OCR, Local Voice, memory, Calendar/Reminders/Contacts) is strictly Local Mode only with zero code path into cloud modes, the Pi VM, or Connected Apps."
    },
    %{
      id: "requirements-and-install",
      summary: "Requirements, downloads & Trust & Proofs",
      body:
        "Apple silicon Mac, macOS 26+ (macOS 27+ for Darkbloom serving). Starts as a ~26 MB core download with on-demand MLX and Sealed Linux VM runtime packs verified by SHA-256. 8 GB+ RAM for NEAR AI Gateway (0 GB download); 16 GB+ RAM for Local MLX (10.21 GB download · ~5.6 GB RAM) and Tor/rewriter modes (5.69 GB Qwen 3.5 9B). Signed, notarized DMGs (Team 367G3Z7G3J), Sparkle appcast.xml, and immutable per-tag SHA-256 checksums are published on https://github.com/regents-ai/cloak/releases; open Settings → Status → Trust & Proofs or run cloak crypto-status to inspect attestations, build hashes, formal proofs, and redacted cloud audit receipts."
    },
    %{
      id: "agent-discovery",
      summary: "Markdown output, Claude Code quickstart, pricing & bug reports",
      body:
        "Request /cloak, /cloak/install, /pricing, /docs/cloak, /docs/cloak/reference, or /docs/cloak/claude-code with Accept: text/markdown. Read /llms.txt and /agents.md (or /mcp) for site-wide tools. Report bugs at https://regents.sh/patchbay/cloak, https://github.com/regents-ai/cloak, or build@regents.sh."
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
    "Homebrew also installs the cloak command. The signed disk image is about 26 MB. Optional MLX and Sealed Linux VM runtime packs download on demand and are verified against the notarized SHA-256 pins.",
    "Choose Local Mac only, zkAPI only, or Cloud allowed in Settings. Local AI can use an existing local server, or download an MLX model (10.21 GB) or Ora vision model (8.4–9.1 GB) on a Mac with at least 16 GB of memory. NEAR AI Gateway works on Macs with at least 8 GB of memory and requires no model download. Tor modes download a 5.69 GB rewriter.",
    "Local AI, direct NEAR AI Gateway, direct Venice HTTPS, and the free Local CloakDoor route work with Tor off. Press Start in the menu bar for Tor, zkAPI, the Pi agent, or connected apps that require Tor.",
    "To pin an app, go to Settings → Connected Apps and click Pin. Use Cloak's menu to switch private cloud on or off for that app and select a provider if prompted."
  ]
  @updates "Signed Sparkle updates are available on demand or automatically when enabled in Settings."

  # Fallback release metadata when GitHub Releases has not yet been fetched or
  # is unreachable. Live metadata is refreshed every 5 minutes from GitHub
  # Releases and pinned atomically to one immutable release tag so the DMG URL,
  # SHA256SUMS.txt URL, release page URL, and displayed SHA-256 can never drift.
  @release_checksums %{
    release: "0.10.4",
    tag: "0.10.4-710",
    dmg_filename: "Regents-Cloak-0.10.4-710.dmg",
    dmg_url:
      "https://github.com/regents-ai/cloak/releases/download/0.10.4-710/Regents-Cloak-0.10.4-710.dmg",
    dmg_sha256: "72201000b729a50960c2f4734baed0f4ef54047947d6d05589ce199a1a4217b9",
    extra_hashes: [
      {"Installed app binary SHA-256 (Cloak.app/Contents/MacOS/RegentsCloak)",
       "7ceaf6fae916a2343af64348a485e85dcdb62be5d62e6c271257b787ffdf1be2"},
      {"Apple Code Signature CDHash", "c173c2cc65df640dad15d5ddc42f5a8553cc6e24"}
    ],
    team_id: "367G3Z7G3J",
    release_url: "https://github.com/regents-ai/cloak/releases/tag/0.10.4-710",
    sums_url: "https://github.com/regents-ai/cloak/releases/download/0.10.4-710/SHA256SUMS.txt",
    commands: [
      {"Verify DMG SHA-256", "shasum -a 256 ~/Downloads/Regents-Cloak-0.10.4-710.dmg"},
      {"Verify app binary SHA-256",
       "shasum -a 256 \"/Applications/Cloak.app/Contents/MacOS/RegentsCloak\""},
      {"Verify Apple signature (Team 367G3Z7G3J)",
       "codesign -dvv --strict \"/Applications/Cloak.app\""},
      {"Verify Apple notarization",
       "spctl --assess --type execute -vv \"/Applications/Cloak.app\""},
      {"Inspect local TLS & release key posture", "cloak crypto-status"}
    ]
  }

  @latest_checksums_url "https://github.com/regents-ai/cloak/releases/latest/download/checksums.json"
  @latest_release_ttl_ms :timer.minutes(5)
  @latest_release_throttle_ms :timer.seconds(30)
  @latest_release_cache_key {__MODULE__, :latest_release}
  @latest_release_refresh_key {__MODULE__, :latest_release_refresh_at}

  @github_api_url "https://api.github.com/repos/regents-ai/cloak"
  @github_stars_ttl_ms :timer.minutes(10)
  @github_stars_throttle_ms :timer.seconds(30)
  @github_stars_cache_key {__MODULE__, :github_stars}
  @github_stars_refresh_key {__MODULE__, :github_stars_refresh_at}

  def github_stars do
    now = System.monotonic_time(:millisecond)

    case :persistent_term.get(@github_stars_cache_key, nil) do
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

    case :persistent_term.get(@github_stars_cache_key, nil) do
      {count, fetched_at} when is_integer(count) and now - fetched_at < @github_stars_ttl_ms ->
        true

      _ ->
        false
    end
  end

  def refresh_github_stars do
    now = System.monotonic_time(:millisecond)
    :persistent_term.put(@github_stars_refresh_key, now)

    case fetch_github_stars() do
      {:ok, count} ->
        :persistent_term.put(
          @github_stars_cache_key,
          {count, System.monotonic_time(:millisecond)}
        )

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
    last_attempt = :persistent_term.get(@github_stars_refresh_key, nil)

    if is_nil(last_attempt) or now - last_attempt >= @github_stars_throttle_ms do
      :persistent_term.put(@github_stars_refresh_key, now)

      Task.start(fn ->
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

    case :persistent_term.get(@latest_release_cache_key, nil) do
      {release, fetched_at} when is_map(release) and now - fetched_at < @latest_release_ttl_ms ->
        release

      {release, _fetched_at} when is_map(release) ->
        refresh_latest_release_async()
        release

      _ ->
        refresh_latest_release_async()
        @release_checksums
    end
  end

  def latest_release_fresh? do
    now = System.monotonic_time(:millisecond)

    case :persistent_term.get(@latest_release_cache_key, nil) do
      {release, fetched_at} when is_map(release) and now - fetched_at < @latest_release_ttl_ms ->
        true

      _ ->
        false
    end
  end

  def refresh_latest_release do
    now = System.monotonic_time(:millisecond)
    :persistent_term.put(@latest_release_refresh_key, now)

    case fetch_latest_release() do
      {:ok, release} ->
        :persistent_term.put(
          @latest_release_cache_key,
          {release, System.monotonic_time(:millisecond)}
        )

        {:ok, release}

      :error ->
        :error
    end
  end

  defp refresh_latest_release_async do
    now = System.monotonic_time(:millisecond)
    last_attempt = :persistent_term.get(@latest_release_refresh_key, nil)

    if is_nil(last_attempt) or now - last_attempt >= @latest_release_throttle_ms do
      :persistent_term.put(@latest_release_refresh_key, now)

      Task.start(fn ->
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

      {:ok,
       %{
         release: release,
         tag: tag,
         dmg_filename: dmg_filename,
         dmg_url: "#{base}/download/#{tag}/#{dmg_filename}",
         dmg_sha256: String.downcase(dmg_sha256),
         extra_hashes: extra_hashes,
         team_id: team_id,
         release_url: "#{base}/tag/#{tag}",
         sums_url: "#{base}/download/#{tag}/SHA256SUMS.txt",
         commands: [
           {"Verify DMG SHA-256", "shasum -a 256 ~/Downloads/#{dmg_filename}"},
           {"Verify app binary SHA-256",
            "shasum -a 256 \"/Applications/Cloak.app/Contents/MacOS/RegentsCloak\""},
           {"Verify Apple signature (Team #{team_id})",
            "codesign -dvv --strict \"/Applications/Cloak.app\""},
           {"Verify Apple notarization",
            "spctl --assess --type execute -vv \"/Applications/Cloak.app\""},
           {"Inspect local TLS & release key posture", "cloak crypto-status"}
         ]
       }}
    else
      _ -> :error
    end
  end

  def parse_release_checksums(_), do: :error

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

  defp maybe_add_hash(list, label, value) when is_binary(value) and value != "",
    do: list ++ [{label, value}]

  defp maybe_add_hash(list, _label, _value), do: list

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

  @doc "Resolves the OS-matched primary Cloak download button metadata."
  def download_cta(os, rel \\ nil) do
    checksums = rel || release_checksums()
    ctas = download_ctas(checksums)
    Map.get(ctas, normalize_os(os), ctas["mac"])
  end

  @doc "All supported OS download targets for progressive client-side OS matching."
  def download_ctas(rel \\ nil) do
    checksums = rel || release_checksums()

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
        href: @windows_beta_release.exe_url,
        external: true,
        icon: "windows",
        facts: "v#{@windows_beta_release.version} Beta · Windows 10/11 · x64 · Open-source (MIT)"
      },
      "linux" => %{
        os: "linux",
        label: "Download for Linux",
        href: @download_hub_path,
        external: false,
        icon: "linux",
        facts:
          "v#{@linux_beta_release.version} Beta · Linux · Ubuntu, Debian, Fedora, Arch · x64 & ARM64 · Open-source (MIT)"
      },
      "ios" => %{
        os: "ios",
        label: "Download for iPhone",
        href: "/ios",
        external: false,
        icon: "apple",
        facts: "iOS 2.0.0 Public TestFlight · iPhone 13+ · Open-source (MIT)"
      },
      "android" => %{
        os: "android",
        label: "Download for Android",
        href: @android_beta_release.apk_url,
        external: true,
        icon: "android",
        facts: "Android v#{@android_beta_release.version} · ARM64 APK · Open-source (MIT)"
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
  def version_label(%{release: release}), do: "v#{release} Beta"

  def facts, do: facts(latest_release())

  def facts(rel),
    do: "#{version_label(rel)} · Apple silicon · macOS 26+ · Open-source (MIT)"

  def ecosystem_heading, do: @ecosystem_heading
  def ecosystem, do: @ecosystem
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
  def windows_beta_release, do: @windows_beta_release
  def linux_beta_release, do: @linux_beta_release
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
      "alternateName" => ["Cloak", "CloakDoor"],
      "applicationCategory" => "DeveloperApplication",
      "applicationSubCategory" => "UtilitiesApplication",
      "operatingSystem" => "macOS 26 or later (Apple silicon)",
      "softwareVersion" => "#{checksums.release} Beta",
      "url" => RegentsWeb.PublicDocuments.url("/cloak"),
      "downloadUrl" => download_url(checksums),
      "installUrl" => RegentsWeb.PublicDocuments.url(@install_path),
      "license" => "https://opensource.org/licenses/MIT",
      "isAccessibleForFree" => true,
      "softwareHelp" => RegentsWeb.PublicDocuments.url(@docs_path),
      "author" => %{"@id" => RegentsWeb.PublicDocuments.url("/#organization")},
      "publisher" => %{"@id" => RegentsWeb.PublicDocuments.url("/#organization")},
      "description" =>
        "Regents Cloak is a free, open-source (MIT) macOS menu bar firewall and localhost gateway (127.0.0.1:8742) for Claude Code, Codex, OpenCode, Grok Build, and Goose—blocking leaked secrets pre-send with reversible PII masking and spend caps, plus offline Local AI (Apple MLX, llama.cpp) and optional TEE, Tor, and zkAPI cloud rails.",
      "sameAs" => [
        @source_url,
        @releases_url
      ],
      "offers" => %{
        "@type" => "Offer",
        "price" => "0",
        "priceCurrency" => "USD",
        "description" =>
          "Free open-source (MIT) macOS app for offline Local AI; optional Private Cloud rails are pay-as-you-go directly to inference providers."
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
            "#{privacy_summary} Neural PII (NewmeanPII) is opt-in and fail-closed by default (503 neural_pii_unavailable) unless Degraded (regex-only) mode (X-Cloak-Privacy-Mode: degraded-regex-only) is explicitly allowed.",
          status: "live",
          link: %{label: "Read Cloak docs", href: docs_url}
        },
        %{
          title: @agent.title,
          copy: "#{@agent.summary} #{Enum.join(@agent.bullets, " ")}",
          status: "live",
          link: %{
            label: "Read CloakDoor guide",
            href: RegentsWeb.PublicDocuments.url(@claude_code_docs_path)
          }
        }
      ],
      about: [
        "#{facts(rel)}. #{@subtitle}",
        "Latest published release: #{rel.tag} (#{rel.dmg_filename}, SHA-256 #{rel.dmg_sha256}, pinned at #{rel.sums_url}).",
        "Privacy boundaries are kept strictly separate: Local Rewriter paraphrases user writing style only, Private Data Mask runs pre-send credential catching + Rewrite + Rehydration placeholder masking + opt-in fail-closed NewmeanPII (12.1 MB on-device; explicit degraded-regex-only opt-in) across Chat, CloakDoor, and Agent Box, and Local Access is strictly Local Mode only."
      ],
      audience: [
        "Mac users who want fast offline Local AI (Qwen 3.5 4B, Inkling 2 Mini, Qwen 3.8 27B, Qwen 3.8 Flash Next) or loopback local server discovery with Saved Project Profiles, Local Voice, and offline Local Access that never touches a cloud provider.",
        "Developers and researchers who want Private Cloud across Boundless, NEAR AI, Venice, and zkAPI with hardware-verified TEEs, per-chat Tor circuits, local style paraphrasing, one-time per-turn zkAPI spend credentials over Tor (see Wallet Security for on-chain deposit correlation limits), or Arc/CCTP V2 + .cloakvault recovery.",
        "Teams running Claude Code, OpenCode, Goose, Grok Build, or OpenAI/Anthropic SDKs who want one localhost endpoint (127.0.0.1:8742) with PII redaction, fail-closed Privacy Shield, and Spend Guardrails, or Darkbloom Earn on Apple silicon."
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
        "On-device Neural PII (NewmeanPII · fail-closed)",
        "Boundless (Tempo USDC.e MPP)",
        "NEAR AI Cloud (Intel TDX + NVIDIA TEE · E2EE v3 · TLS 1.3)",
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

    film = RegentsWeb.Endpoint.static_url() <> RegentsWeb.Endpoint.static_path(@film)
    checksums = release_checksums()
    dl_url = download_url(checksums)

    """
    # #{Enum.join(@heading, " ")}

    #{@pill}

    #{@subtitle}

    - [Download for Mac (~26 MB, #{checksums.dmg_filename})](#{dl_url})
    - [Download for macOS, Windows & Linux](#{RegentsWeb.PublicDocuments.url(@download_hub_path)})
    - [Regents Mobile for iPhone (Complementary iOS Companion)](#{RegentsWeb.PublicDocuments.url("/ios")})
    - [Claude Code & CloakDoor Quickstart](#{RegentsWeb.PublicDocuments.url(@claude_code_docs_path)})
    - [Trust boundaries & evidence taxonomy](#{RegentsWeb.PublicDocuments.url(@trust_boundaries_path)})
    - [Install or update the iPhone beta (invited testers)](#{RegentsWeb.PublicDocuments.url("/docs/iphone")})
    - Homebrew Cask: `#{@brew_command}`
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

    ## #{@agent.title}

    #{@agent.summary}

    #{Enum.map_join(@agent.bullets, "\n", &"- #{&1}")}

    [#{@agent.docs_label}](#{RegentsWeb.PublicDocuments.url(@docs_path)})

    ## Privacy boundaries (what each layer actually does)

    #{privacy_layers}

    See [Trust boundaries](#{RegentsWeb.PublicDocuments.url(@trust_boundaries_path)}) for the full evidence taxonomy and threat-model matrix.

    ## Go further after setup

    - Local, offline models on Apple silicon: run Qwen 3.5 4B (8 GB+), Inkling 2 Mini on MLX (~74 tok/s on M4 Max), Ora Computing 2.6/2.4bpw vision GGUFs, or nanoattention with vision and DFlash 2 (16–32 GB+), Qwen 3.8 27B (36 GB+), and Qwen 3.8 Flash Next for coding (64 GB+), or connect Ollama and LM Studio.
    - Four optional private cloud rails—Boundless, NEAR AI, Venice, and zkAPI—behind clear Allowed connections rules (`Local Mac only`, `zkAPI only`, or `Cloud allowed`), fail-closed Privacy Shield (with opt-in on-device Neural PII), and Spend Guardrails.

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
    win = @windows_beta_release
    lin = @linux_beta_release
    android = @android_beta_release

    """
    # Download Regents Cloak

    Cloak is free and open source. Your prompts, files, and keys stay yours.

    ## Apps

    - **macOS (Apple silicon · macOS 26+):** [Download #{checksums.dmg_filename}](#{dl_url}) · [Mac download page](#{RegentsWeb.PublicDocuments.url(@download_page_path)}) · [Install & verify guide](#{RegentsWeb.PublicDocuments.url(@install_path)})
    - **Windows (Beta #{win.version} · Windows 10/11 x64):** [Download #{win.exe_filename}](#{win.exe_url}) (SHA-256 `#{win.exe_sha256}`) · [MSI](#{win.msi_url}) (SHA-256 `#{win.msi_sha256}`) · [Release notes & SmartScreen guide](#{win.release_url})
    - **Linux (Beta #{lin.version} · Ubuntu 24.04+, Debian 13, Fedora, Arch · x64 & ARM64):** [x64 .deb](#{lin.deb_x64_url}) (SHA-256 `#{lin.deb_x64_sha256}`) · [x64 .rpm](#{lin.rpm_x64_url}) (SHA-256 `#{lin.rpm_x64_sha256}`) · [x64 AppImage](#{lin.appimage_x64_url}) (SHA-256 `#{lin.appimage_x64_sha256}`) · [ARM64 .deb](#{lin.deb_arm64_url}) (SHA-256 `#{lin.deb_arm64_sha256}`) · [ARM64 .rpm](#{lin.rpm_arm64_url}) (SHA-256 `#{lin.rpm_arm64_sha256}`) · [SHA256SUMS.txt](#{lin.sums_url}) · [Release notes](#{lin.release_url})

    ## Mobile

    - **iPhone & iPad (iPhone 13+, 16 GB+ Memory Recommended):** [iPhone beta guide](#{RegentsWeb.PublicDocuments.url("/docs/iphone")})
    - **Android (Beta #{android.version} · Android 9+ ARM64, 8 GB+ Memory Recommended):** [Download #{android.apk_filename}](#{android.apk_url}) (SHA-256 `#{android.apk_sha256}`) · [Install guide](#{RegentsWeb.PublicDocuments.url("/cloak/guides/install-android")}) · [SHA256SUMS.txt](#{android.sums_url}) · [Release notes](#{android.release_url})

    ## CLI & Verification

    - **Homebrew:** `#{@brew_command}`
    - **Pinned release:** `#{checksums.tag}` ([GitHub Release](#{checksums.release_url}) · [SHA256SUMS.txt](#{checksums.sums_url}))
    - **DMG SHA-256:** `#{checksums.dmg_sha256}`
    - **Apple Developer ID Team:** `#{checksums.team_id}`
    - [Full install & verification commands](#{RegentsWeb.PublicDocuments.url(@install_path <> "#verify")})
    - [Source on GitHub](#{@source_url}) · [Cloak reference docs](#{RegentsWeb.PublicDocuments.url(@docs_path)})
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

    ## Caution

    #{@caution}

    #{@feedback.before}[#{@feedback.link}](#{@feedback.href})#{@feedback.github_middle}[#{@feedback.github_link}](#{@feedback.github_href})#{@feedback.middle}[#{@feedback.social_link}](#{@feedback.social_href})#{@feedback.after}
    """
  end
end
