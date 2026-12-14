defmodule RegentsWeb.Cloak.ShareCatalog do
  @moduledoc """
  Single source of truth for Cloak's public, UTM-free sharing surfaces:

  - Hardware fit profiles (`/cloak/fit` & `/cloak/fit/:profile`) grounded in
    Cloak's local open-weight model catalog, clearly framing recommended fit and
    typical hardware ranges rather than fabricated live telemetry.
  - Surgical use-case routes (`/cloak/for/:slug`) for focused X replies and
    social cards.
  - Strictly allowlisted stateless `"My Cloak Stack"` builder (`/cloak/stack`),
    rejecting any arbitrary text injection, XSS, or SSRF.

  Privacy boundary: this catalog never exposes Private Funds, shielded wallet,
  or private user prompt surfaces.
  """

  alias RegentsWeb.PublicDocuments

  @default_fit_profile "m4-max-64gb"
  @max_stack_per_category 3

  @hardware_groups [
    %{id: :mac, label: "Apple Silicon Mac"},
    %{id: :gpu, label: "Desktop GPU (Windows & Linux)"},
    %{id: :mobile, label: "Phone (iOS & Android)"}
  ]

  @hardware_profiles [
    %{
      slug: "m4-max-64gb",
      group: :mac,
      name: "Apple M4 Max · 64 GB",
      short_name: "M4 Max 64 GB",
      chip: "Apple M4 Max",
      memory_gb: 64,
      memory_label: "64 GB unified RAM",
      platform: :mac,
      platform_label: "macOS · Apple MLX",
      runtime_label: "Apple MLX 4-bit & Metal llama.cpp",
      summary:
        "Plenty of unified memory bandwidth for fast MoE coding models and deep reasoning fully offline.",
      download_href: "/cloak/download/mac",
      download_label: "Download Cloak for Mac",
      benchmark_slug: "apple-m4-max-128gb",
      models: [
        %{
          name: "Qwen4-35B-A3B",
          fit_tier: "Recommended fit",
          runtime: "Apple MLX · 4-bit",
          ram_estimate: "~21 GB RAM",
          typical_range: "Typical ~85–115 tok/s",
          best_for: "Daily coding & tool calling"
        },
        %{
          name: "Inkling 2 Mini",
          fit_tier: "Best speed",
          runtime: "Apple MLX · 4-bit",
          ram_estimate: "~5.6 GB RAM",
          typical_range: "Typical ~65–80 tok/s",
          best_for: "Fast everyday reasoning & writing"
        },
        %{
          name: "Gemma 4 26B A4B",
          fit_tier: "Multimodal fit",
          runtime: "Apple MLX · 4-bit",
          ram_estimate: "~16 GB RAM",
          typical_range: "Typical ~70–95 tok/s",
          best_for: "Vision, docs & general chat"
        },
        %{
          name: "Qwen 3.8 Flash Next",
          fit_tier: "Deep coding",
          runtime: "Apple MLX · 4-bit",
          ram_estimate: "~38 GB RAM",
          typical_range: "Typical ~30–45 tok/s",
          best_for: "Long-context refactors offline"
        }
      ]
    },
    %{
      slug: "m4-pro-24gb",
      group: :mac,
      name: "Apple M4 Pro · 24 GB",
      short_name: "M4 Pro 24 GB",
      chip: "Apple M4 Pro",
      memory_gb: 24,
      memory_label: "24 GB unified RAM",
      platform: :mac,
      platform_label: "macOS · Apple MLX",
      runtime_label: "Apple MLX 4-bit",
      summary:
        "Ideal mid-range Mac for compact MoE models alongside your browser, editor, and local notes.",
      download_href: "/cloak/download/mac",
      download_label: "Download Cloak for Mac",
      benchmark_slug: "apple-m5-pro-64gb",
      models: [
        %{
          name: "Gemma 4 26B A4B",
          fit_tier: "Recommended fit",
          runtime: "Apple MLX · 4-bit",
          ram_estimate: "~16 GB RAM",
          typical_range: "Typical ~45–65 tok/s",
          best_for: "Balanced reasoning & vision"
        },
        %{
          name: "Inkling 2 Mini",
          fit_tier: "Best speed",
          runtime: "Apple MLX · 4-bit",
          ram_estimate: "~5.6 GB RAM",
          typical_range: "Typical ~45–60 tok/s",
          best_for: "Instant offline chat & drafts"
        },
        %{
          name: "MiniCPM5-15B-A2.5B",
          fit_tier: "Compact MoE",
          runtime: "Apple MLX · 4-bit",
          ram_estimate: "~9.5 GB RAM",
          typical_range: "Typical ~65–85 tok/s",
          best_for: "Fast tool calling with headroom"
        },
        %{
          name: "Qwen 3.5 9B",
          fit_tier: "Rewriter + chat",
          runtime: "Apple MLX · 4-bit",
          ram_estimate: "~5.7 GB RAM",
          typical_range: "Typical ~40–55 tok/s",
          best_for: "Local prompt rewriting & light code"
        }
      ]
    },
    %{
      slug: "m4-16gb",
      group: :mac,
      name: "Apple M4 · 16 GB",
      short_name: "M4 16 GB",
      chip: "Apple M4",
      memory_gb: 16,
      memory_label: "16 GB unified RAM",
      platform: :mac,
      platform_label: "macOS · Apple MLX",
      runtime_label: "Apple MLX 4-bit",
      summary:
        "Runs crisp 4B–15B MoE models offline while keeping memory free for everyday macOS apps.",
      download_href: "/cloak/download/mac",
      download_label: "Download Cloak for Mac",
      benchmark_slug: "apple-m3-pro-36gb",
      models: [
        %{
          name: "Inkling 2 Mini",
          fit_tier: "Recommended fit",
          runtime: "Apple MLX · 4-bit",
          ram_estimate: "~5.6 GB RAM",
          typical_range: "Typical ~32–45 tok/s",
          best_for: "Everyday reasoning & writing"
        },
        %{
          name: "MiniCPM5-15B-A2.5B",
          fit_tier: "Compact MoE",
          runtime: "Apple MLX · 4-bit",
          ram_estimate: "~9.5 GB RAM",
          typical_range: "Typical ~40–55 tok/s",
          best_for: "Tool calling & structured tasks"
        },
        %{
          name: "Qwen 3.5 9B",
          fit_tier: "Rewriter + chat",
          runtime: "Apple MLX · 4-bit",
          ram_estimate: "~5.7 GB RAM",
          typical_range: "Typical ~24–35 tok/s",
          best_for: "Local prompt rewriting & Q&A"
        },
        %{
          name: "Qwen 3.5 4B",
          fit_tier: "Lightest fit",
          runtime: "Apple MLX · 4-bit",
          ram_estimate: "~3.1 GB RAM",
          typical_range: "Typical ~50–70 tok/s",
          best_for: "Battery-friendly offline notes"
        }
      ]
    },
    %{
      slug: "m3-max-128gb",
      group: :mac,
      name: "Apple M3 Max · 128 GB",
      short_name: "M3 Max 128 GB",
      chip: "Apple M3 Max",
      memory_gb: 128,
      memory_label: "128 GB unified RAM",
      platform: :mac,
      platform_label: "macOS · Apple MLX",
      runtime_label: "Apple MLX 4-bit & 8-bit",
      summary:
        "Workstation-class unified RAM for flagship 72B models and concurrent local marimo or agent workflows.",
      download_href: "/cloak/download/mac",
      download_label: "Download Cloak for Mac",
      benchmark_slug: "apple-m4-max-128gb",
      models: [
        %{
          name: "Qwen 3.8 72B",
          fit_tier: "Recommended fit",
          runtime: "Apple MLX · 4-bit",
          ram_estimate: "~44 GB RAM",
          typical_range: "Typical ~14–22 tok/s",
          best_for: "Flagship local coding & synthesis"
        },
        %{
          name: "Qwen4-35B-A3B",
          fit_tier: "Best speed",
          runtime: "Apple MLX · 4-bit",
          ram_estimate: "~21 GB RAM",
          typical_range: "Typical ~75–100 tok/s",
          best_for: "Snappy daily coding & agent loops"
        },
        %{
          name: "Gemma 4 26B A4B",
          fit_tier: "Multimodal fit",
          runtime: "Apple MLX · 4-bit",
          ram_estimate: "~16 GB RAM",
          typical_range: "Typical ~60–82 tok/s",
          best_for: "Documents, diagrams & chat"
        },
        %{
          name: "Inkling 2 Mini",
          fit_tier: "Instant utility",
          runtime: "Apple MLX · 4-bit",
          ram_estimate: "~5.6 GB RAM",
          typical_range: "Typical ~58–74 tok/s",
          best_for: "Fast parallel drafts & reviews"
        }
      ]
    },
    %{
      slug: "m3-pro-18gb",
      group: :mac,
      name: "Apple M3 Pro · 18 GB",
      short_name: "M3 Pro 18 GB",
      chip: "Apple M3 Pro",
      memory_gb: 18,
      memory_label: "18 GB unified RAM",
      platform: :mac,
      platform_label: "macOS · Apple MLX",
      runtime_label: "Apple MLX 4-bit",
      summary:
        "Sweet spot for fast compact MoE models, local prompt rewriting, and offline voice notes.",
      download_href: "/cloak/download/mac",
      download_label: "Download Cloak for Mac",
      benchmark_slug: "apple-m3-pro-36gb",
      models: [
        %{
          name: "Inkling 2 Mini",
          fit_tier: "Recommended fit",
          runtime: "Apple MLX · 4-bit",
          ram_estimate: "~5.6 GB RAM",
          typical_range: "Typical ~34–48 tok/s",
          best_for: "Everyday offline reasoning"
        },
        %{
          name: "MiniCPM5-15B-A2.5B",
          fit_tier: "Compact MoE",
          runtime: "Apple MLX · 4-bit",
          ram_estimate: "~9.5 GB RAM",
          typical_range: "Typical ~42–58 tok/s",
          best_for: "Tool calling & structured JSON"
        },
        %{
          name: "Qwen 3.5 9B",
          fit_tier: "Rewriter + chat",
          runtime: "Apple MLX · 4-bit",
          ram_estimate: "~5.7 GB RAM",
          typical_range: "Typical ~26–36 tok/s",
          best_for: "Local prompt rewriting & code"
        },
        %{
          name: "Whisper Large v3 Turbo",
          fit_tier: "Voice & audio",
          runtime: "Apple MLX · Local Voice",
          ram_estimate: "~2.1 GB RAM",
          typical_range: "Typical ~10–15× realtime",
          best_for: "Offline voice transcription"
        }
      ]
    },
    %{
      slug: "m2-air-8gb",
      group: :mac,
      name: "MacBook Air M2 · 8 GB",
      short_name: "M2 Air 8 GB",
      chip: "Apple M2",
      memory_gb: 8,
      memory_label: "8 GB unified RAM",
      platform: :mac,
      platform_label: "macOS · Apple MLX",
      runtime_label: "Apple MLX 4-bit + zero-download Private Cloud",
      summary:
        "Compact 4B models run locally without swapping, and Private Cloud works with 0 GB local downloads.",
      download_href: "/cloak/download/mac",
      download_label: "Download Cloak for Mac",
      benchmark_slug: "apple-m3-pro-36gb",
      models: [
        %{
          name: "Qwen 3.5 4B",
          fit_tier: "Recommended fit",
          runtime: "Apple MLX · 4-bit",
          ram_estimate: "~3.1 GB RAM",
          typical_range: "Typical ~30–45 tok/s",
          best_for: "Everyday offline chat & summaries"
        },
        %{
          name: "Whisper Large v3 Turbo",
          fit_tier: "Voice & audio",
          runtime: "Apple MLX · Local Voice",
          ram_estimate: "~2.1 GB RAM",
          typical_range: "Typical ~6–10× realtime",
          best_for: "Offline voice notes & transcripts"
        },
        %{
          name: "NEAR AI / Venice (Private Cloud)",
          fit_tier: "Zero-RAM fallback",
          runtime: "Cloak Cloud · TEE / ZDR",
          ram_estimate: "0 GB local RAM",
          typical_range: "Frontier models on demand",
          best_for: "Heavy coding when 8 GB is tight"
        }
      ]
    },
    %{
      slug: "mac-studio-192gb",
      group: :mac,
      name: "Mac Studio · 192 GB",
      short_name: "Mac Studio 192 GB",
      chip: "Apple M2/M3 Ultra",
      memory_gb: 192,
      memory_label: "192 GB unified RAM",
      platform: :mac,
      platform_label: "macOS · Apple MLX",
      runtime_label: "Apple MLX 4-bit & 8-bit · Model Swarm",
      summary:
        "Headroom for full-precision local reasoning, parallel coding agents, BioEmu2-MLX, and idle Darkbloom serving.",
      download_href: "/cloak/download/mac",
      download_label: "Download Cloak for Mac",
      benchmark_slug: "apple-m4-max-128gb",
      models: [
        %{
          name: "Qwen 3.8 72B",
          fit_tier: "Recommended fit",
          runtime: "Apple MLX · 4-bit / 8-bit",
          ram_estimate: "~44–78 GB RAM",
          typical_range: "Typical ~22–34 tok/s",
          best_for: "Flagship local reasoning & coding"
        },
        %{
          name: "Qwen4-35B-A3B",
          fit_tier: "Best speed",
          runtime: "Apple MLX · 4-bit",
          ram_estimate: "~21 GB RAM",
          typical_range: "Typical ~100–135 tok/s",
          best_for: "Ultra-fast agentic tool loops"
        },
        %{
          name: "Qwen 3.8 Flash Next",
          fit_tier: "Long-context code",
          runtime: "Apple MLX · 4-bit",
          ram_estimate: "~38 GB RAM",
          typical_range: "Typical ~45–65 tok/s",
          best_for: "Multi-file local repo work"
        },
        %{
          name: "Gemma 4 26B A4B",
          fit_tier: "Multimodal fit",
          runtime: "Apple MLX · 4-bit",
          ram_estimate: "~16 GB RAM",
          typical_range: "Typical ~85–115 tok/s",
          best_for: "Parallel research & notebooks"
        }
      ]
    },
    %{
      slug: "rtx-4090-24gb",
      group: :gpu,
      name: "NVIDIA RTX 4090 · 24 GB",
      short_name: "RTX 4090 24 GB",
      chip: "NVIDIA GeForce RTX 4090",
      memory_gb: 24,
      memory_label: "24 GB GDDR6X VRAM",
      platform: :windows_linux,
      platform_label: "Windows & Linux · CUDA",
      runtime_label: "llama.cpp CUDA · Q4_K_M",
      summary:
        "Blazing CUDA prefill and decode for 15B–35B MoE GGUF models fully resident in 24 GB VRAM.",
      download_href: "/cloak/download",
      download_label: "Download Cloak for Windows & Linux",
      benchmark_slug: "linux-rtx-5090-32gb",
      models: [
        %{
          name: "Qwen4-35B-A3B",
          fit_tier: "Recommended fit",
          runtime: "llama.cpp CUDA · Q4_K_M",
          ram_estimate: "~20.5 GB VRAM",
          typical_range: "Typical ~115–155 tok/s",
          best_for: "High-speed local coding & agents"
        },
        %{
          name: "Gemma 4 26B A4B",
          fit_tier: "Multimodal fit",
          runtime: "llama.cpp CUDA · Q4_K_M",
          ram_estimate: "~15.8 GB VRAM",
          typical_range: "Typical ~95–130 tok/s",
          best_for: "Fast everyday chat & vision"
        },
        %{
          name: "MiniCPM5-15B-A2.5B",
          fit_tier: "Best speed",
          runtime: "llama.cpp CUDA · Q4_K_M",
          ram_estimate: "~9.2 GB VRAM",
          typical_range: "Typical ~135–180 tok/s",
          best_for: "Sub-second tool calls & scripts"
        },
        %{
          name: "Qwen 3.8 27B",
          fit_tier: "Deep reasoning",
          runtime: "llama.cpp CUDA · Q4_K_M",
          ram_estimate: "~17.5 GB VRAM",
          typical_range: "Typical ~48–64 tok/s",
          best_for: "Dense local reasoning in VRAM"
        }
      ]
    },
    %{
      slug: "rtx-4070-12gb",
      group: :gpu,
      name: "NVIDIA RTX 4070 · 12 GB",
      short_name: "RTX 4070 12 GB",
      chip: "NVIDIA GeForce RTX 4070",
      memory_gb: 12,
      memory_label: "12 GB GDDR6X VRAM",
      platform: :windows_linux,
      platform_label: "Windows & Linux · CUDA",
      runtime_label: "llama.cpp CUDA · Q4_K_M",
      summary:
        "Fast full-VRAM inference for 4B–15B compact models on desktop Windows 11 and Linux workstations.",
      download_href: "/cloak/download",
      download_label: "Download Cloak for Windows & Linux",
      benchmark_slug: "linux-rtx-5090-32gb",
      models: [
        %{
          name: "MiniCPM5-15B-A2.5B",
          fit_tier: "Recommended fit",
          runtime: "llama.cpp CUDA · Q4_K_M",
          ram_estimate: "~9.2 GB VRAM",
          typical_range: "Typical ~75–105 tok/s",
          best_for: "Fast tool calling in 12 GB VRAM"
        },
        %{
          name: "Qwen 3.5 9B",
          fit_tier: "Balanced dense",
          runtime: "llama.cpp CUDA · Q4_K_M",
          ram_estimate: "~6.1 GB VRAM",
          typical_range: "Typical ~65–88 tok/s",
          best_for: "Coding help & local rewriting"
        },
        %{
          name: "Qwen 3.5 4B",
          fit_tier: "Best speed",
          runtime: "llama.cpp CUDA · Q4_K_M",
          ram_estimate: "~3.2 GB VRAM",
          typical_range: "Typical ~110–145 tok/s",
          best_for: "Instant offline replies & notes"
        }
      ]
    },
    %{
      slug: "iphone-17-pro",
      group: :mobile,
      name: "iPhone 17 Pro · 12 GB",
      short_name: "iPhone 17 Pro",
      chip: "Apple A19 Pro",
      memory_gb: 12,
      memory_label: "12 GB RAM · iOS",
      platform: :ios,
      platform_label: "iOS · Regents Mobile MLX",
      runtime_label: "On-device Apple MLX + Desktop pairing",
      summary:
        "Pocket offline AI on Apple MLX — plus encrypted pairing with Cloak Desktop on your Mac.",
      download_href: "/mobile",
      download_label: "Get Regents Mobile for iOS",
      benchmark_slug: nil,
      models: [
        %{
          name: "Inkling 2 Mini",
          fit_tier: "Recommended fit",
          runtime: "iOS MLX · 4-bit",
          ram_estimate: "~5.6 GB RAM",
          typical_range: "Typical ~16–24 tok/s",
          best_for: "Private offline chat on flights"
        },
        %{
          name: "Qwen 3.5 4B",
          fit_tier: "Best speed",
          runtime: "iOS MLX · 4-bit",
          ram_estimate: "~3.1 GB RAM",
          typical_range: "Typical ~24–36 tok/s",
          best_for: "Fast everyday notes & drafting"
        },
        %{
          name: "Whisper Large v3 Turbo",
          fit_tier: "Voice & audio",
          runtime: "On-device audio",
          ram_estimate: "~2.1 GB RAM",
          typical_range: "Typical ~4–7× realtime",
          best_for: "Private offline voice memos"
        }
      ]
    },
    %{
      slug: "android-12gb",
      group: :mobile,
      name: "Android Flagship · 12 GB",
      short_name: "Android 12 GB",
      chip: "ARM64 Flagship SoC",
      memory_gb: 12,
      memory_label: "12 GB RAM · Android",
      platform: :android,
      platform_label: "Android · LiteRT-LM",
      runtime_label: "On-device LiteRT-LM · Zero Firebase",
      summary:
        "Signed direct APK with offline on-device models and Wi-Fi or Tailscale pairing to Cloak Desktop.",
      download_href: "/cloak/guides/install-android",
      download_label: "Install Regents Mobile on Android",
      benchmark_slug: nil,
      models: [
        %{
          name: "Qwen 3.5 4B",
          fit_tier: "Recommended fit",
          runtime: "LiteRT-LM · INT4",
          ram_estimate: "~3.2 GB RAM",
          typical_range: "Typical ~18–30 tok/s",
          best_for: "Everyday offline pocket chat"
        },
        %{
          name: "Gemma 4 Compact",
          fit_tier: "Multimodal fit",
          runtime: "LiteRT-LM · INT4",
          ram_estimate: "~3.8 GB RAM",
          typical_range: "Typical ~16–26 tok/s",
          best_for: "Fast summaries & image Q&A"
        },
        %{
          name: "Cloak Desktop Pairing",
          fit_tier: "Heavy models",
          runtime: "Encrypted LAN / Tailscale",
          ram_estimate: "Offloaded to your computer",
          typical_range: "Runs your desktop's full catalog",
          best_for: "35B–72B models from your phone"
        }
      ]
    }
  ]

  @use_cases [
    %{
      slug: "claude-code",
      label: "Claude Code & Hermes",
      eyebrow: "Cloak Incognito · 127.0.0.1:8742",
      title: "Cloak for Claude Code & coding agents",
      headline: "Private Data Mask + daily spend caps for Claude Code & Hermes",
      description:
        "Point Claude Code, Hermes, Codex, OpenCode, or Goose at 127.0.0.1:8742 to catch leaked secrets pre-send, mask PII locally, and enforce hard daily spend caps.",
      card_subtitle: "Loopback AI gateway · fail-closed secret catching & spend guardrails",
      highlights: [
        %{
          title: "Hard-block secrets before upload",
          detail:
            "Catches PEM keys, API tokens, JWTs, wallet keys, and .env secrets pre-send with 400 secret_blocked (0 bytes leave your machine)."
        },
        %{
          title: "Mask PII & rehydrate locally",
          detail:
            "Replaces emails, paths, internal names, and opt-in Neural PII (NewmeanPII) with temporary aliases before cloud calls, then restores them in your reply."
        },
        %{
          title: "Fail-closed daily & monthly spend caps",
          detail:
            "Enforces per-request, daily, and monthly USD budgets across 14+ coding tools without handing agents your raw provider keys."
        }
      ],
      snippet_label: "3-line loopback setup",
      snippet:
        """
        ANTHROPIC_BASE_URL=http://127.0.0.1:8742 \\
        ANTHROPIC_API_KEY=cloak-local-key \\
        CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 \\
        claude
        """
        |> String.trim(),
      primary_cta: %{label: "Download Cloak", href: "/cloak/download"},
      secondary_cta: %{label: "Coding agents guide", href: "/docs/cloak/claude-code"},
      share_text:
        "Private Data Mask + daily spend caps for Claude Code & Hermes via @regents_sh Cloak (127.0.0.1:8742). https://regents.sh/cloak/for/claude-code",
      film_kind: nil
    },
    %{
      slug: "anon-ai",
      label: "Anonymous Cloud AI",
      eyebrow: "Anon only · Tor + zkAPI",
      title: "Cloak for anonymous cloud AI",
      headline: "Tor + zero-knowledge cloud AI — no account, no IP",
      description:
        "Use frontier cloud models with bundled Tor circuits, one-time unlinkable zkAPI credentials, local prompt style rewriting, and hardware-attested TEEs.",
      card_subtitle:
        "Per-chat Tor circuits · unlinkable zkAPI credentials · local style rewriter",
      highlights: [
        %{
          title: "Global Anon-only network lock",
          detail:
            "Switch to Anon only in one click so every cloud request routes over bundled Tor circuits with cover traffic — hiding your source IP."
        },
        %{
          title: "Unlinkable access, no persistent account",
          detail:
            "Pay per request with one-time zero-knowledge zkAPI credentials or choose attested TEE and zero-retention providers like NEAR AI and Venice."
        },
        %{
          title: "Local writing-style rewriter",
          detail:
            "On-device Qwen 3.5 9B paraphrases phrasing while preserving code, file paths, and identifiers verbatim — failing closed on error."
        }
      ],
      snippet_label: nil,
      snippet: nil,
      primary_cta: %{label: "Download Cloak", href: "/cloak/download"},
      secondary_cta: %{
        label: "Anonymous Cloud AI guide",
        href: "/cloak/guides/anonymous-cloud-ai"
      },
      share_text:
        "Tor + zero-knowledge cloud AI — no account, no IP, local prompt rewriting in @regents_sh Cloak. https://regents.sh/cloak/for/anon-ai",
      film_kind: nil
    },
    %{
      slug: "idle-mac",
      label: "Idle Mac Compute",
      eyebrow: "Local Work · 0% Cloak cut",
      title: "Cloak for idle Mac compute",
      headline: "Earn while your Mac sleeps (Darkbloom · Antseed · Malibu)",
      description:
        "Put idle Apple Silicon to work with Darkbloom (0% Cloak cut), Antseed Colony, and Malibu behind thermal, battery, and Quiet Hours guardrails.",
      card_subtitle: "Paused while in use · Instant Handoff · thermal & battery limits",
      highlights: [
        %{
          title: "Paused while you work, instant handoff",
          detail:
            "Set separate In-Use and Idle limits. The moment you return to your Mac, Cloak yields compute back to your own apps automatically."
        },
        %{
          title: "Battery, thermal & Quiet Hours guardrails",
          detail:
            "Only serves when plugged in and within your chosen thermal envelope, keeping your laptop cool and quiet."
        },
        %{
          title: "Darkbloom, Antseed & Malibu in one tab",
          detail:
            "Run Darkbloom with 0% Cloak cut (macOS 27+), coordinate Antseed Colony offers, or try Malibu pre-beta credits from the same Work workspace."
        }
      ],
      snippet_label: nil,
      snippet: nil,
      primary_cta: %{label: "Download Cloak", href: "/cloak/download"},
      secondary_cta: %{label: "Idle earn guide", href: "/cloak/guides/earn-idle-darkbloom"},
      share_text:
        "Earn while your Mac sleeps with Darkbloom, Antseed & Malibu in @regents_sh Cloak — 0% cut, paused while in use. https://regents.sh/cloak/for/idle-mac",
      film_kind: nil
    },
    %{
      slug: "bio",
      label: "Bio & marimo Notebooks",
      eyebrow: "Bio & Molecule · Apple Silicon",
      title: "Cloak for offline bio & notebooks",
      headline: "Explore proteins & marimo notebooks offline on Apple Silicon",
      description:
        "Run local BioEmu2-MLX protein structure sampling and first-class offline marimo notebooks directly on your Mac without uploading research data.",
      card_subtitle: "Local BioEmu2-MLX · first-class marimo notebooks · zero cloud upload",
      highlights: [
        %{
          title: "Offline BioEmu2-MLX on Apple Silicon",
          detail:
            "Sample protein conformations locally using Apple Silicon unified memory — keeping sequences and notes strictly on your machine."
        },
        %{
          title: "First-class reactive marimo notebooks",
          detail:
            "Open, edit, and review inline diffs for Python marimo notebooks directly inside Cloak's local workspace."
        },
        %{
          title: "Strict Local Mode data boundary",
          detail:
            "Saved Project Profiles and research folders stay isolated in Local Mode with zero cloud-inference code path."
        }
      ],
      snippet_label: nil,
      snippet: nil,
      primary_cta: %{label: "Download Cloak", href: "/cloak/download"},
      secondary_cta: %{label: "Bio & Molecule docs", href: "/docs/cloak/work/bio-molecule"},
      share_text:
        "Explore proteins with BioEmu2-MLX & offline marimo notebooks on Apple Silicon in @regents_sh Cloak. https://regents.sh/cloak/for/bio",
      film_kind: nil
    },
    %{
      slug: "benchmarks",
      label: "Signed Local Benchmarks",
      eyebrow: "cloak-bench/1 · Ed25519 receipts",
      title: "Cloak for local AI benchmarks",
      headline: "Signed local AI benchmarks for Apple Silicon & GPUs",
      description:
        "Run deterministic offline speed and tool-calling suites on your Mac, Windows, or Linux GPU with optional Ed25519 receipts and IQR outlier quarantine.",
      card_subtitle: "Offline speed-mem-v1 & tool-call-v1 · Ed25519 receipts · IQR medians",
      highlights: [
        %{
          title: "100% offline deterministic suites",
          detail:
            "Measure real decode tok/s, prefill speed, TTFT, peak RAM, and strict JSON tool calling locally before sharing a single byte."
        },
        %{
          title: "Inspectable Ed25519-signed receipts",
          detail:
            "Opt-in submissions pin the suite SHA-256 digest and fail-closed reject local file paths, secret tokens, IPs, or device serials."
        },
        %{
          title: "Community corroboration & shareable media",
          detail:
            "Tukey IQR fences quarantine extreme outliers while clean machine cards and 1080×1350 speed films let you share verified hardware runs."
        }
      ],
      snippet_label: "Run offline from Terminal",
      snippet:
        """
        cloak bench run --suite speed-mem-v1 --model mlx-community/Qwen4-35B-A3B-4bit --out bench.json
        cloak bench verify bench.json
        cloak bench submit bench.json --yes
        """
        |> String.trim(),
      primary_cta: %{label: "Explore Cloak Benchmarks", href: "/cloak/benchmarks"},
      secondary_cta: %{label: "Check your hardware fit", href: "/cloak/fit"},
      share_text:
        "Signed local AI benchmarks for Apple Silicon & GPUs — offline suites, Ed25519 receipts & share cards in @regents_sh Cloak. https://regents.sh/cloak/for/benchmarks",
      film_kind: "benchmark"
    }
  ]

  @stack_categories [
    %{
      key: :local,
      param: "local",
      label: "Local AI",
      hint: "Offline models on your RAM / GPU",
      items: [
        %{slug: "qwen4-35b", name: "Qwen4-35B-A3B", detail: "MLX / GGUF · MoE coding"},
        %{slug: "inkling-2-mini", name: "Inkling 2 Mini", detail: "Apple MLX · Fast reasoning"},
        %{slug: "gemma4-26b", name: "Gemma 4 26B A4B", detail: "MoE · Multimodal chat"},
        %{slug: "minicpm5-15b", name: "MiniCPM5-15B-A2.5B", detail: "Compact · Tool calling"},
        %{slug: "qwen35-9b", name: "Qwen 3.5 9B", detail: "Local prompt rewriter"},
        %{slug: "qwen35-4b", name: "Qwen 3.5 4B", detail: "8 GB Mac & phone fit"},
        %{slug: "qwen38-27b", name: "Qwen 3.8 27B", detail: "Dense local reasoning"},
        %{slug: "qwen38-72b", name: "Qwen 3.8 72B", detail: "64–192 GB flagship"},
        %{slug: "whisper-turbo", name: "Whisper v3 Turbo", detail: "Offline Local Voice"}
      ]
    },
    %{
      key: :cloud,
      param: "cloud",
      label: "Private Cloud",
      hint: "TEE, Tor & zero-retention rails",
      items: [
        %{slug: "venice", name: "Venice", detail: "Private ZDR · Base USDC"},
        %{slug: "near", name: "NEAR AI", detail: "Hardware-verified TEE"},
        %{slug: "zkapi", name: "zkAPI", detail: "Unlinkable ETH over Tor"},
        %{slug: "boundless", name: "Boundless", detail: "Tempo USDC.e · MPP"},
        %{slug: "surplus", name: "Surplus :zdr", detail: "Zero retention · x402"},
        %{slug: "phala", name: "Phala", detail: "TEE gateway proofs"},
        %{slug: "pearl", name: "Pearl Inference", detail: "Global & EU · Beta"},
        %{slug: "orbio", name: "Orbio", detail: "Attested Incognito"}
      ]
    },
    %{
      key: :agents,
      param: "agents",
      label: "Coding Agents",
      hint: "Routed via 127.0.0.1:8742",
      items: [
        %{slug: "claude-code", name: "Claude Code", detail: "Private Data Mask + caps"},
        %{slug: "hermes", name: "Hermes", detail: "Personal Agent Home"},
        %{slug: "codex", name: "Codex", detail: "OpenAI API + guardrails"},
        %{slug: "opencode", name: "OpenCode", detail: "Local + Cloud routing"},
        %{slug: "pi", name: "Pi Agent", detail: "NIC-less Linux microVM"},
        %{slug: "goose", name: "Goose", detail: "MCP + spend limits"},
        %{slug: "grok-build", name: "Grok Build", detail: "Loopback gateway preset"},
        %{slug: "aider", name: "Aider", detail: "Masked repo diffs"}
      ]
    },
    %{
      key: :work,
      param: "work",
      label: "Local Work & Science",
      hint: "Idle compute, notebooks & evals",
      items: [
        %{slug: "darkbloom", name: "Darkbloom", detail: "Idle Apple Silicon · 0% cut"},
        %{slug: "antseed", name: "Antseed", detail: "Colony P2P offers"},
        %{slug: "taskmarket", name: "Taskmarket", detail: "Local-first paid tasks"},
        %{slug: "bio", name: "Bio & Molecule", detail: "BioEmu2-MLX + marimo"},
        %{slug: "yukon", name: "Yukon Workbench", detail: "Offline research runs"},
        %{slug: "malibu", name: "Malibu", detail: "Pre-beta credits · Beta"},
        %{slug: "benchmarks", name: "Cloak Benchmarks", detail: "Signed cloak-bench/1"}
      ]
    }
  ]

  @default_stack %{
    local: ["qwen4-35b", "inkling-2-mini"],
    cloud: ["venice", "near"],
    agents: ["claude-code", "hermes"],
    work: ["darkbloom", "bio"]
  }

  @hardware_by_slug Map.new(@hardware_profiles, &{&1.slug, &1})
  @use_cases_by_slug Map.new(@use_cases, &{&1.slug, &1})
  @stack_items_by_category Map.new(@stack_categories, fn cat ->
                             {cat.key, Map.new(cat.items, &{&1.slug, &1})}
                           end)
  @stack_slug_order Map.new(@stack_categories, fn cat ->
                      {cat.key, Enum.map(cat.items, & &1.slug)}
                    end)

  # --- Hardware Fit API ---

  @doc "Default hardware profile slug for `/cloak/fit`."
  @spec default_fit_profile_slug() :: String.t()
  def default_fit_profile_slug, do: @default_fit_profile

  @doc "Hardware picker groups in display order."
  @spec hardware_groups() :: [map()]
  def hardware_groups, do: @hardware_groups

  @doc "All supported hardware fit profiles."
  @spec hardware_profiles() :: [map()]
  def hardware_profiles, do: @hardware_profiles

  @doc "Hardware profiles grouped by `:mac`, `:gpu`, `:mobile`."
  @spec hardware_profiles_by_group() :: [{map(), [map()]}]
  def hardware_profiles_by_group do
    Enum.map(@hardware_groups, fn group ->
      {group, Enum.filter(@hardware_profiles, &(&1.group == group.id))}
    end)
  end

  @doc "Looks up a hardware profile by strict allowlisted slug."
  @spec fetch_hardware_profile(term()) :: {:ok, map()} | :error
  def fetch_hardware_profile(slug) when is_binary(slug) do
    case Map.fetch(@hardware_by_slug, slug) do
      {:ok, profile} -> {:ok, profile}
      :error -> :error
    end
  end

  def fetch_hardware_profile(_), do: :error

  @doc "Clean, UTM-free canonical path for a hardware fit profile."
  @spec fit_path(map() | String.t()) :: String.t()
  def fit_path(%{slug: slug}), do: "/cloak/fit/#{slug}"
  def fit_path(slug) when is_binary(slug), do: "/cloak/fit/#{slug}"

  @doc "Dynamic 1200×630 OG PNG path for a hardware fit profile."
  @spec fit_card_path(map() | String.t()) :: String.t()
  def fit_card_path(%{slug: slug}), do: "/cloak/share-card/fit/#{slug}.png"
  def fit_card_path(slug) when is_binary(slug), do: "/cloak/share-card/fit/#{slug}.png"

  @doc "Editable, UTM-free default X post text for a hardware fit profile."
  @spec fit_share_text(map()) :: String.t()
  def fit_share_text(profile) do
    top_models =
      profile.models
      |> Enum.take(2)
      |> Enum.map_join(" + ", & &1.name)

    "What runs offline on #{profile.short_name} with @regents_sh Cloak: #{top_models} — 100% local, $0. #{PublicDocuments.url(fit_path(profile))}"
  end

  # --- Surgical Use-Case (`/cloak/for/:slug`) API ---

  @doc "All 5 surgical use-case routes in display order."
  @spec use_cases() :: [map()]
  def use_cases, do: @use_cases

  @doc "Looks up a use-case by strict allowlisted slug."
  @spec fetch_use_case(term()) :: {:ok, map()} | :error
  def fetch_use_case(slug) when is_binary(slug) do
    case Map.fetch(@use_cases_by_slug, slug) do
      {:ok, uc} -> {:ok, uc}
      :error -> :error
    end
  end

  def fetch_use_case(_), do: :error

  @doc "Clean, UTM-free canonical path for a use-case."
  @spec for_path(map() | String.t()) :: String.t()
  def for_path(%{slug: slug}), do: "/cloak/for/#{slug}"
  def for_path(slug) when is_binary(slug), do: "/cloak/for/#{slug}"

  @doc "Dynamic 1200×630 OG PNG path for a use-case."
  @spec for_card_path(map() | String.t()) :: String.t()
  def for_card_path(%{slug: slug}), do: "/cloak/share-card/for/#{slug}.png"
  def for_card_path(slug) when is_binary(slug), do: "/cloak/share-card/for/#{slug}.png"

  # --- Stateless Stack Builder (`/cloak/stack`) API ---

  @doc "All 4 stack categories and their strictly allowlisted slug options."
  @spec stack_categories() :: [map()]
  def stack_categories, do: @stack_categories

  @doc "Max selections per category on `/cloak/stack`."
  @spec max_stack_per_category() :: pos_integer()
  def max_stack_per_category, do: @max_stack_per_category

  @doc "Sensible starter stack shown when `/cloak/stack` is opened with no valid query params."
  @spec default_stack() :: %{
          local: [String.t()],
          cloud: [String.t()],
          agents: [String.t()],
          work: [String.t()]
        }
  def default_stack, do: @default_stack

  @doc "Empty stack selection."
  @spec empty_stack() :: %{local: [], cloud: [], agents: [], work: []}
  def empty_stack, do: %{local: [], cloud: [], agents: [], work: []}

  @doc """
  Strictly parses query parameters (`local`, `cloud`, `agents`, `work`) against
  the static slug allowlist.

  Any unknown slug, HTML/script payload, URL, control character, or oversized
  string is silently discarded and never echoed back.

  When `fallback_to_default: true` (default) and no recognized stack params were
  supplied, returns `default_stack/0` so initial visits render a complete card.
  """
  @spec parse_stack(map(), keyword()) :: %{
          local: [String.t()],
          cloud: [String.t()],
          agents: [String.t()],
          work: [String.t()]
        }
  def parse_stack(params, opts \\ []) when is_map(params) do
    parsed =
      Map.new(@stack_categories, fn %{key: key, param: param} ->
        {key, sanitize_stack_list(Map.get(params, param), key)}
      end)

    has_any_param? =
      Enum.any?(@stack_categories, fn %{param: p} -> Map.has_key?(params, p) end)

    empty? = Enum.all?(parsed, fn {_k, list} -> list == [] end)

    if Keyword.get(opts, :fallback_to_default, true) and empty? and not has_any_param? do
      @default_stack
    else
      parsed
    end
  end

  @doc "Toggles an allowlisted slug inside a stack category, enforcing max #{@max_stack_per_category} items."
  @spec toggle_stack_item(map(), atom(), String.t()) :: map()
  def toggle_stack_item(selection, category, slug) when is_atom(category) and is_binary(slug) do
    allowed = Map.get(@stack_items_by_category, category, %{})

    if Map.has_key?(allowed, slug) do
      current = Map.get(selection, category, [])

      updated =
        if slug in current do
          List.delete(current, slug)
        else
          (current ++ [slug])
          |> Enum.uniq()
          |> Enum.take(@max_stack_per_category)
        end

      Map.put(selection, category, sort_by_catalog_order(updated, category))
    else
      selection
    end
  end

  @doc "Hydrates allowlisted slug lists into rich item maps for UI and PNG card rendering."
  @spec resolve_stack(map()) :: [
          %{
            key: atom(),
            param: String.t(),
            label: String.t(),
            hint: String.t(),
            selected: [map()]
          }
        ]
  def resolve_stack(selection) do
    Enum.map(@stack_categories, fn cat ->
      lookup = Map.fetch!(@stack_items_by_category, cat.key)

      selected =
        selection
        |> Map.get(cat.key, [])
        |> Enum.map(&Map.get(lookup, &1))
        |> Enum.reject(&is_nil/1)

      %{
        key: cat.key,
        param: cat.param,
        label: cat.label,
        hint: cat.hint,
        selected: selected
      }
    end)
  end

  @doc "Total selected items across all 4 stack categories."
  @spec stack_count(map()) :: non_neg_integer()
  def stack_count(selection) do
    Enum.reduce(@stack_categories, 0, fn %{key: k}, acc ->
      acc + length(Map.get(selection, k, []))
    end)
  end

  @doc "Deterministic, strictly sanitized query string (never contains UTMs or unvalidated input)."
  @spec stack_query(map()) :: String.t()
  def stack_query(selection) do
    @stack_categories
    |> Enum.flat_map(fn %{key: key, param: param} ->
      case sanitize_stack_list(Map.get(selection, key, []), key) do
        [] -> []
        slugs -> ["#{param}=#{Enum.join(slugs, ",")}"]
      end
    end)
    |> Enum.join("&")
  end

  @doc "Clean, UTM-free relative path for a stack selection."
  @spec stack_path(map()) :: String.t()
  def stack_path(selection) do
    case stack_query(selection) do
      "" -> "/cloak/stack"
      qs -> "/cloak/stack?" <> qs
    end
  end

  @doc "Dynamic 1200×630 OG PNG path for a stack selection."
  @spec stack_card_path(map()) :: String.t()
  def stack_card_path(selection) do
    case stack_query(selection) do
      "" -> "/cloak/share-card/stack.png"
      qs -> "/cloak/share-card/stack.png?" <> qs
    end
  end

  @doc "Concise plain-English stack summary for meta descriptions and alt text."
  @spec stack_summary(map()) :: String.t()
  def stack_summary(selection) do
    parts =
      selection
      |> resolve_stack()
      |> Enum.flat_map(fn
        %{selected: []} -> []
        %{label: label, selected: items} -> ["#{label}: #{Enum.map_join(items, ", ", & &1.name)}"]
      end)

    case parts do
      [] ->
        "Build a shareable local AI, private cloud, coding agent, and local work stack in Cloak."

      list ->
        Enum.join(list, " · ")
    end
  end

  @doc "Editable, UTM-free default X post text for a stack selection."
  @spec stack_share_text(map()) :: String.t()
  def stack_share_text(selection) do
    url = PublicDocuments.url(stack_path(selection))

    names =
      selection
      |> resolve_stack()
      |> Enum.flat_map(fn %{selected: items} -> Enum.map(items, & &1.name) end)
      |> Enum.take(4)

    case names do
      [] ->
        "Building my local & private AI stack with @regents_sh Cloak. #{url}"

      list ->
        "My @regents_sh Cloak stack: #{Enum.join(list, " · ")} — local AI, private cloud & coding agent guardrails. #{url}"
    end
  end

  # --- Private sanitization helpers ---

  defp sanitize_stack_list(value, category) when is_binary(value) do
    if byte_size(value) > 256 do
      value |> binary_part(0, 256) |> parse_csv_slugs(category)
    else
      parse_csv_slugs(value, category)
    end
  end

  defp sanitize_stack_list(list, category) when is_list(list) do
    allowed = Map.get(@stack_items_by_category, category, %{})

    list
    |> Enum.filter(&(is_binary(&1) and Map.has_key?(allowed, &1)))
    |> Enum.uniq()
    |> sort_by_catalog_order(category)
    |> Enum.take(@max_stack_per_category)
  end

  defp sanitize_stack_list(_, _category), do: []

  defp parse_csv_slugs(csv, category) do
    allowed = Map.get(@stack_items_by_category, category, %{})

    csv
    |> String.split(",", trim: true)
    |> Enum.map(fn raw -> raw |> String.trim() |> String.downcase() end)
    |> Enum.filter(&Map.has_key?(allowed, &1))
    |> Enum.uniq()
    |> sort_by_catalog_order(category)
    |> Enum.take(@max_stack_per_category)
  end

  defp sort_by_catalog_order(slugs, category) do
    order = Map.get(@stack_slug_order, category, [])
    rank = order |> Enum.with_index() |> Map.new()
    Enum.sort_by(slugs, &Map.get(rank, &1, 999))
  end
end
