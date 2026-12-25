defmodule RegentsWeb.Cloak.Comparisons do
  @moduledoc """
  Single source of truth for Regents Cloak's comparison pages at `/cloak/vs`
  and `/cloak/vs/:slug` (plus `.md` twins and `Accept: text/markdown`
  responses).

  Written in plain, direct product prose: credit where each alternative is the
  simpler or stronger choice, explain how Cloak's combined local AI, private
  cloud, firewall, and wallet layers work together, and document how coding
  agents operate Cloak via CLI and MCP.
  """

  alias RegentsWeb.{Cloak, PublicDocuments}

  @published_on ~D[2026-12-14]

  @categories [
    %{id: "all", label: "All comparisons"},
    %{id: "local", label: "Local AI & agent apps"},
    %{id: "cloud", label: "Cloud & web platforms"},
    %{id: "wallet", label: "Privacy wallets"}
  ]

  @landscape_columns [
    %{key: :local_ai, label: "Local AI"},
    %{key: :private_cloud, label: "Private cloud"},
    %{key: :agent_firewall, label: "Agent firewall"},
    %{key: :private_wallet, label: "Private wallet"},
    %{key: :local_work, label: "Idle earn & work"},
    %{key: :agent_drivable, label: "Agent CLI / MCP"}
  ]

  @comparisons [
    %{
      slug: "llama-app",
      competitor: "Llama.app",
      short_title: "vs Llama.app",
      title: "Cloak vs. Llama.app",
      page_title: "Cloak · vs Llama.app",
      category: "local",
      category_label: "Local AI & agent apps",
      published_on: @published_on,
      reading_minutes: 5,
      tagline:
        "Llama.app is a 1 MB menu-bar launcher for local GGUF models. Cloak adds Apple MLX, private cloud models, a coding-agent firewall, and built-in wallets in one app.",
      description:
        "Plain-English comparison of Regents Cloak and Llama.app: where Llama.app's 1 MB simplicity is the better fit, what Cloak adds when you also need private cloud AI, secret protection, and wallets, and how both run side by side.",
      verdict_competitor:
        "You want the lightest possible 1 MB utility to download GGUF models from Hugging Face and serve them locally, with nothing else in the app.",
      verdict_cloak:
        "You want Apple MLX alongside llama.cpp, plus private cloud models when local RAM runs out, secret blocking for coding agents, and pay-per-prompt wallets.",
      works_together:
        "Yes. Cloak automatically detects local OpenAI servers—including Llama.app on `localhost:9931`—so you can keep your shared Hugging Face model cache while routing coding agents through Cloak (`127.0.0.1:8742`).",
      landscape: %{
        local_ai: {:yes, "llama.cpp GGUF"},
        private_cloud: {:no, "Local only"},
        agent_firewall: {:no, "Direct localhost"},
        private_wallet: {:no, "None"},
        local_work: {:no, "None"},
        agent_drivable: {:partial, "OpenAI API & CLI"}
      },
      competitor_strengths: [
        %{
          title: "Tiny ~1 MB install",
          detail:
            "Built by the `llama.cpp` team and Hugging Face as a minimal menu-bar and system-tray utility. It installs in seconds and stays out of your way."
        },
        %{
          title: "Shared Hugging Face GGUF cache",
          detail:
            "One-click downloads write straight to the standard Hugging Face cache, so `llama.cpp` CLI and other local tools share the same weights without copying files."
        },
        %{
          title: "Automatic memory management on localhost:9931",
          detail:
            "Models recommend themselves for your hardware, load on demand, unload when idle, and expose a clean browser chat and `localhost:9931/v1` API."
        }
      ],
      matrix: [
        %{
          dimension: "Local model engines",
          competitor: "`llama.cpp` (GGUF) with automatic load and unload",
          cloak:
            "Native Apple MLX (`vmlx` and `mlx-serve`) plus `llama.cpp`, plus auto-discovery for Llama.app, Ollama, and LM Studio",
          cloak_edge: :strong
        },
        %{
          dimension: "Private cloud models",
          competitor: "None—local models only",
          cloak:
            "18 private cloud routes behind one switcher, including encrypted enclaves (NEAR AI, Phala), Tor routing, and pay-per-prompt APIs (Venice, Boundless, zkAPI)",
          cloak_edge: :strong
        },
        %{
          dimension: "Coding-agent firewall & spend limits",
          competitor: "Direct local API with no secret scanning or cloud spend caps",
          cloak:
            "Cloak Incognito (`127.0.0.1:8742`) blocks leaked keys before upload (`400 secret_blocked`, `0 bytes sent`) and enforces daily USD spending caps",
          cloak_edge: :strong
        },
        %{
          dimension: "Wallets & keyless payments",
          competitor: "None",
          cloak:
            "Built-in self-custodial wallets, Privacy Pools v2, RAILGUN preview, and pay-per-prompt billing in Base USDC (`x402`), Tempo `USDC.e` (`MPP`), or ETH (`zkAPI`)",
          cloak_edge: :strong
        },
        %{
          dimension: "Private local files & voice",
          competitor: "Browser chat over local models",
          cloak:
            "Offline-only folders, PDFs, OCR, Voice Notes, and reference packs (Kiwix, DevDocs) with no cloud upload path",
          cloak_edge: :strong
        },
        %{
          dimension: "Download size & footprint",
          competitor: "~1 MB single-purpose utility",
          cloak:
            "84 MB signed Mac Beta DMG (~112 MB Stable), with optional on-demand runtime packs verified by SHA-256",
          cloak_edge: :competitor
        },
        %{
          dimension: "Agent CLI & verification",
          competitor: "`llama cli` and `llama serve` (MIT open source)",
          cloak:
            "JSON CLI (`cloak status`, `doctor`, `bench`, `capabilities`), 85 local MCP tools, and 47 TLA+ models / 13 Lean 4 theorems (MIT)",
          cloak_edge: :strong
        }
      ],
      journeys: [
        %{
          id: "local-to-cloud-coding-burst",
          eyebrow: "Journey 01 · Coding agents",
          title:
            "Code locally for free, then burst to cloud models without changing agent config",
          setup:
            "With a local-only launcher, hitting a complex refactor that outgrows your laptop's RAM means stopping to swap environment variables to a raw cloud API key—and giving up your local privacy controls.",
          steps: [
            %{
              pillar: "Cloak Incognito",
              action: "Point Claude Code, Codex, or OpenCode once at `http://127.0.0.1:8742`",
              detail:
                "Your coding agent gets a scoped localhost token instead of a raw provider API key."
            },
            %{
              pillar: "Local AI",
              action: "Run routine edits at $0 on Apple MLX or `llama.cpp`",
              detail: "Tests, docs, and day-to-day refactors stay completely on your machine."
            },
            %{
              pillar: "Firewall + Private Cloud",
              action: "Switch the app card to NEAR AI or Venice when you need a frontier model",
              detail:
                "Private Data Mask blocks accidental `.env` secrets before upload (`0 bytes sent`), and `SpendLedger` caps daily USD spend."
            },
            %{
              pillar: "Built-in Wallet",
              action: "Pay per prompt with Base USDC—no monthly subscription",
              detail:
                "No credit card, no vendor account, and a local receipt saved for every cloud call."
            }
          ],
          outcome:
            "One local endpoint handles routine work offline for $0 and escalates hard tasks to private cloud models without exposing raw keys."
        },
        %{
          id: "offline-vault-plus-anon-research",
          eyebrow: "Journey 02 · Daily research",
          title: "Keep private files offline while researching over Tor in the same app",
          setup:
            "Splitting work between a local model utility for private PDFs and an incognito browser for web questions makes it easy to paste sensitive text into the wrong window.",
          steps: [
            %{
              pillar: "Local Access",
              action: "Attach private PDFs, folders, and Voice Notes in Local Mode",
              detail:
                "Local Access has no code path to cloud providers, and attachments clear automatically if you switch to a cloud thread."
            },
            %{
              pillar: "Anon Mode",
              action: "Open a separate anonymous cloud thread over Tor",
              detail:
                "An on-device model can rewrite your phrasing locally while Tor hides your IP and `zkAPI` mints a fresh unlinked key per turn."
            },
            %{
              pillar: "Auto-Discovery",
              action: "Keep Llama.app running on `localhost:9931` if you like its GGUF catalog",
              detail:
                "Cloak picks up local servers automatically, so you do not have to choose one over the other."
            }
          ],
          outcome:
            "Private files stay strictly offline, public research stays unlinked from your identity, and both live under one clear privacy indicator."
        }
      ],
      agent_angle: %{
        summary:
          "Llama.app gives agents a clean local OpenAI port (`localhost:9931/v1`). Cloak gives agents a controlled runtime they can inspect, benchmark, and work through without ever seeing raw credentials.",
        commands: """
        # Point Claude Code or any OpenAI/Anthropic agent at Cloak Incognito
        export ANTHROPIC_BASE_URL="http://127.0.0.1:8742"
        export ANTHROPIC_AUTH_TOKEN="cloak-<scoped-app-token>"

        # Let agents check privacy posture, capabilities, and hardware speed in JSON
        cloak status --json
        cloak capabilities --json
        cloak bench run --suite speed-mem-v1 --model qwen4-35b-a3b --out bench.json
        """,
        highlights: [
          "One `127.0.0.1:8742` gateway speaks Anthropic `/v1/messages`, OpenAI `/v1/chat/completions`, and `/v1/context/mcp` (85 live MCP tools on `0.11.0-1188` Beta).",
          "Deterministic error codes replace silent failures: `400 secret_blocked` on leaked keys, `403 security_profile_blocked` when offline, and `503 spend_ledger_corrupted` if spend logs fail integrity checks.",
          "Signed `cloak-bench/1` receipts let agents measure MLX vs. `llama.cpp` speed on your actual hardware."
        ]
      },
      honest_notes: [
        "If you only want a ~1 MB menu-bar launcher for local GGUF models and have no need for private cloud, wallets, or coding-agent protection, Llama.app is smaller and simpler.",
        "Cloak's privacy layers have not yet completed an independent third-party security audit. Check live `implemented` vs. `enforced` status anytime at `/cloak/capabilities.json`."
      ],
      related_links: [
        {"Cloak Benchmarks (MLX vs llama.cpp)", "/cloak/benchmarks"},
        {"Local AI & Private Library guide", "/cloak/guides/local-ai-and-library"},
        {"Claude Code & Cloak Incognito quickstart", "/docs/cloak/claude-code"}
      ]
    },
    %{
      slug: "unsloth",
      competitor: "Unsloth",
      short_title: "vs Unsloth",
      title: "Cloak vs. Unsloth (Desktop & Studio)",
      page_title: "Cloak · vs Unsloth",
      category: "local",
      category_label: "Local AI & agent apps",
      published_on: @published_on,
      reading_minutes: 6,
      tagline:
        "Unsloth is built to train and fine-tune models locally. Cloak is built to run models safely alongside private cloud AI, coding agents, and self-custodial wallets.",
      description:
        "Plain-English comparison of Regents Cloak and Unsloth Desktop & Studio: where Unsloth leads on local fine-tuning and image/video generation, where Cloak leads on daily privacy, private cloud, and wallets, and how they work together.",
      verdict_competitor:
        "Your main goal is training or fine-tuning models locally (LoRA, QLoRA, DPO, GRPO), turning documents into training datasets, or generating local FLUX/Wan/LTX images and video.",
      verdict_cloak:
        "Your main goal is a daily private AI app that combines offline local models, private cloud failover, secret blocking for coding agents, and self-custodial wallets.",
      works_together:
        "Yes—they are a natural pair. Train and export a custom GGUF or MLX model in Unsloth Studio, then benchmark it (`cloak bench run`) and serve it behind Cloak's firewall (`127.0.0.1:8742`) for daily work.",
      landscape: %{
        local_ai: {:yes, "Train + LLM + diffusion"},
        private_cloud: {:no, "Local + web search"},
        agent_firewall: {:partial, "unsloth start bridge"},
        private_wallet: {:no, "None"},
        local_work: {:no, "None"},
        agent_drivable: {:partial, "OpenAI API & CLI"}
      },
      competitor_strengths: [
        %{
          title: "Fast, low-VRAM local fine-tuning",
          detail:
            "Custom Triton and math kernels train 500+ models up to 2× faster with up to 70% less VRAM across LoRA, QLoRA, DPO, GRPO, and continued pretraining."
        },
        %{
          title: "Built-in dataset prep & local media generation",
          detail:
            "Turns PDFs, DOCX, and CSV files straight into training sets, and runs local FLUX, Wan, and LTX image and video workflows alongside sandboxed code execution."
        },
        %{
          title: "One-command agent wiring & tool repair",
          detail:
            "`unsloth start [agent]` connects local models to Claude Code, Codex, OpenCode, and Hermes with automatic tool-call repair and optional Cloudflare Tunnel access."
        }
      ],
      matrix: [
        %{
          dimension: "Fine-tuning & RL training",
          competitor:
            "Core focus—2× faster training with 70% less VRAM across 500+ models, no-code dataset prep, and GGUF/FP8/NVFP4 export",
          cloak:
            "Built for serving local models and MLX LoRA adapters, not full RL training—pair with Unsloth or Techtree when training new weights",
          cloak_edge: :competitor
        },
        %{
          dimension: "Local image & video generation",
          competitor: "Built-in FLUX, Z-Image, Wan, and LTX image and video pipelines",
          cloak:
            "Focused on text, vision Q&A, offline Voice Notes, marimo notebooks, and BioEmu2-MLX science workflows",
          cloak_edge: :competitor
        },
        %{
          dimension: "Private cloud failover",
          competitor:
            "Local inference plus private web search; no multi-provider private cloud router",
          cloak:
            "18 private cloud routes behind one switcher, including hardware-attested enclaves (NEAR AI, Phala) and Tor-routed pay-per-prompt APIs",
          cloak_edge: :strong
        },
        %{
          dimension: "Secret firewall & spend caps",
          competitor: "Direct local agent bridge (`unsloth start`)",
          cloak:
            "Private Data Mask blocks leaked credentials before upload (`400 secret_blocked`), masks personal info reversibly, and enforces hard daily USD caps",
          cloak_edge: :strong
        },
        %{
          dimension: "Private wallets & keyless payments",
          competitor: "None",
          cloak:
            "Built-in Privacy Pools v2, RAILGUN preview, Zcash testnet, pay-per-prompt Base USDC (`x402`), Tempo `USDC.e` (`MPP`), ETH (`zkAPI`), and `.cloakvault` recovery",
          cloak_edge: :strong
        },
        %{
          dimension: "Idle earn & paid agent work",
          competitor: "None",
          cloak:
            "Darkbloom idle serving (macOS 27+, 0% cut), Taskmarket USDC tasks, Antseed Colony, Yukon Workbench, and POIDH agent bounties",
          cloak_edge: :strong
        },
        %{
          dimension: "Offline controls & verification",
          competitor: "Offline-first local mode with optional Cloudflare Tunnel (`--secure`)",
          cloak:
            "One machine-wide offline switch (`PolicyEpoch`), isolated Linux microVM / sandboxing, plus 47 TLA+ models and 13 Lean 4 theorems",
          cloak_edge: :strong
        }
      ],
      journeys: [
        %{
          id: "train-in-unsloth-run-in-cloak",
          eyebrow: "Journey 01 · Better together",
          title: "Train a custom model in Unsloth, then benchmark and run it daily in Cloak",
          setup:
            "Training a domain model is only the first step. Using it every day with coding agents still calls for real speed numbers, secret blocking, and cloud backup when a task is too big for local RAM.",
          steps: [
            %{
              pillar: "Unsloth Studio",
              action: "Fine-tune your model with QLoRA or GRPO and export GGUF or MLX",
              detail:
                "Use Unsloth where it shines: turning local docs and traces into compact custom weights."
            },
            %{
              pillar: "Cloak Benchmarks",
              action: "Import the weights and run `cloak bench run --suite speed-mem-v1`",
              detail:
                "Measure real tokens/sec, time to first token, and peak memory with an optional signed receipt."
            },
            %{
              pillar: "Cloak Incognito",
              action: "Serve your model at $0 locally, with private cloud ready as backup",
              detail:
                "Coding agents talk to `127.0.0.1:8742` so everyday turns stay free and offline while Private Data Mask guards any cloud escalation."
            }
          ],
          outcome:
            "Unsloth creates your custom weights; Cloak runs and protects them alongside your agents, files, cloud models, and wallets."
        },
        %{
          id: "agent-home-proposals-and-budget",
          eyebrow: "Journey 02 · Safe automation",
          title: "Give agents bounded budgets and human-approved proposals",
          setup:
            "When an agent needs local models for private drafts, a cloud model for hard reasoning, and USDC to pay an API or task, gluing scripts together leaves secrets and spending unguarded.",
          steps: [
            %{
              pillar: "Local MCP",
              action: "Connect the agent to `127.0.0.1:8742/v1/context/mcp` (85 live tools)",
              detail:
                "The agent reads local status, benchmarks, notebooks, or Taskmarket briefs inside your active security profile."
            },
            %{
              pillar: "Spend Guardrails",
              action: "Cap cloud spend per request and per day from your local wallet",
              detail:
                "If spend logs are ever tampered with or unreadable, Cloak halts cloud billing automatically (`503 spend_ledger_corrupted`)."
            },
            %{
              pillar: "Owner Approval",
              action: "Require Touch ID or system confirmation before money or posts go out",
              detail: "Agents prepare drafts and proposals without ever touching raw wallet keys."
            }
          ],
          outcome:
            "Agents get real operational reach across local AI, cloud AI, and paid work—while you stay in control of credentials and funds."
        }
      ],
      agent_angle: %{
        summary:
          "Unsloth connects coding agents to local models with `unsloth start`. Cloak adds a JSON CLI (`cloak home`, `cloak capabilities`, `cloak bench`, `cloak doctor`) and 85 local MCP tools so agents can inspect privacy rules, benchmark weights, and draft proposals safely.",
        commands: """
        # Verify an Unsloth-exported GGUF and benchmark it inside Cloak
        cloak models check ~/models/my-unsloth-adapter.gguf --json
        cloak bench run --suite speed-mem-v1 --model my-unsloth-adapter --out bench.json
        cloak bench verify bench.json

        # Inspect Personal Agent Home and live capability status
        cloak home status --json
        cloak capabilities --json
        """,
        highlights: [
          "Clean workflow from training to daily use: export in Unsloth, check GGUF (`cloak models check`), benchmark (`cloak bench run`), and serve behind `127.0.0.1:8742`.",
          "85 live MCP tools cover local context, `local_ai`, `notebooks`, `science`, `taskmarket`, `arkhai`, `imd`, `pearl`, `malibu`, `yukon`, and `poidh`.",
          "Spending and external actions stay proposal-only—agents never hold raw wallet keys or provider credentials."
        ]
      },
      honest_notes: [
        "Unsloth is the better choice for local LoRA/QLoRA/GRPO training, dataset creation, and local image or video generation. Cloak does not try to replace Unsloth's training studio.",
        "Every Cloak capability lists its live `implemented` vs. `enforced` status transparently at `/cloak/capabilities.json`."
      ],
      related_links: [
        {"Cloak Benchmarks (publish signed runs)", "/cloak/benchmarks"},
        {"Personal Agent Home & Cloak Incognito docs", "/docs/cloak/apps"},
        {"Techtree (verified Skill & Model uplift)", "/techtree"}
      ]
    },
    %{
      slug: "hermes-desktop",
      competitor: "Hermes Desktop (+ Plugins)",
      short_title: "vs Hermes Desktop",
      title: "Cloak vs. Hermes Desktop (+ Plugins)",
      page_title: "Cloak · vs Hermes Desktop",
      category: "local",
      category_label: "Local AI & agent apps",
      published_on: @published_on,
      reading_minutes: 6,
      tagline:
        "Hermes Desktop is an extensible agent workspace built around skills, Generative UI, and plugins. Cloak is the privacy runtime, firewall, and wallet layer that runs underneath it.",
      description:
        "Plain-English comparison of Regents Cloak and Hermes Desktop (+ plugins) from Nous Research: where Hermes Desktop's autonomous harness and plugin ecosystem shine, what Cloak adds underneath it, and how Cloak's 1-click Hermes integration connects both.",
      verdict_competitor:
        "You want an extensible agent workspace that shares memory and skills across desktop, CLI, and Telegram/Discord/Slack—with Generative UI widgets, whiteboards, and community plugins.",
      verdict_cloak:
        "You want the locked-down layer underneath: native Apple MLX, 18 private cloud routes, a pre-send secret firewall, biometric secret brokering, and self-custodial wallets for Hermes and 13 other agents.",
      works_together:
        "Yes—Hermes is a first-class Cloak integration. Cloak ships 1-click Hermes 1.0 wiring (`cloak`, `regents-cloak`, and `cloak-incognito` aliases), `$0` local context compaction, optional `~/.hermes/memories` sync, leak checks for `USER.md`/`MEMORY.md`/`SKILL.md`, and time-limited `cloak-rmcp-...` Remote MCP leases.",
      landscape: %{
        local_ai: {:partial, "External llama.cpp / Ollama"},
        private_cloud: {:partial, "BYO keys / Nous Portal"},
        agent_firewall: {:no, "No pre-send firewall"},
        private_wallet: {:no, "External wallet skills"},
        local_work: {:no, "None"},
        agent_drivable: {:yes, "Skills, MCP & Plugins"}
      },
      competitor_strengths: [
        %{
          title: "One agent across desktop, terminal, and chat apps",
          detail:
            "Built by Nous Research as an MIT open-source desktop app for Hermes Agent. It shares persistent `MEMORY.md`, `USER.md`, and `SKILL.md` files across the desktop app, CLI, and Telegram, Discord, or Slack."
        },
        %{
          title: "Modular plugins, Generative UI, and whiteboards",
          detail:
            "Desktop plugins add live charts, KPI cards, interactive calculators, agentic whiteboards, Memory Wiki dashboards, themes, and saved `hermes-loadout` tool profiles."
        },
        %{
          title: "Deep skill, memory, and computer-use ecosystem",
          detail:
            "Connects to memory backends like Honcho and Hindsight, scaffolds MCP servers with `fastmcp`, and runs browser or desktop automation skills out of the box."
        }
      ],
      matrix: [
        %{
          dimension: "Primary role",
          competitor:
            "Autonomous agent workspace built around skills, MCP servers, and desktop UI plugins",
          cloak:
            "Local privacy runtime, model host, secret firewall, and self-custodial wallet layer for humans and 14+ coding or agent apps",
          cloak_edge: :neutral
        },
        %{
          dimension: "Security boundary & plugins",
          competitor:
            "Desktop plugins run inside the app with broad access so they can add panes, commands, and custom UI",
          cloak:
            "Signed binaries with no arbitrary UI plugin execution inside the vault process, backed by `cloak mcp-proxy`, 47 TLA+ models, and biometric approvals",
          cloak_edge: :strong
        },
        %{
          dimension: "Local model runtime",
          competitor: "Connects to external local engines (`llama.cpp` or Ollama)",
          cloak:
            "Bundles native Apple MLX (`vmlx` and `mlx-serve`) and `llama.cpp`, plus hardware benchmarks and automatic idle unload",
          cloak_edge: :strong
        },
        %{
          dimension: "Private & keyless cloud AI",
          competitor:
            "Uses standard provider API keys (Anthropic, OpenRouter, OpenAI) or Nous Portal",
          cloak:
            "18 private cloud routes including encrypted enclaves (NEAR AI, Phala) and zero-account pay-per-prompt rails (Venice, Boundless, Tor `zkAPI`)",
          cloak_edge: :strong
        },
        %{
          dimension: "Secret protection & spend limits",
          competitor:
            "Loadout previews and MCP sync, without a pre-send secret tripwire, Tor routing, or machine-wide USD spend caps",
          cloak:
            "Cloak Incognito (`127.0.0.1:8742`) blocks secrets before upload (`0 bytes sent`), scans Hermes memory files before cloud use, and caps daily USD spend",
          cloak_edge: :strong
        },
        %{
          dimension: "Wallets & key custody",
          competitor:
            "Uses external wallet skills or CLIs, where autonomous agents can accidentally save keys or passwords to plain files",
          cloak:
            "Built-in self-custodial wallets and biometric Secrets & SSH Broker—agents create proposals, and Touch ID, Windows Hello, or Polkit approves them",
          cloak_edge: :strong
        },
        %{
          dimension: "Custom UI, GenUI & messaging bots",
          competitor:
            "Built-in GenUI widgets, agentic whiteboards, Memory Wiki plugin, custom themes, and Telegram/Discord/Slack gateways",
          cloak:
            "Focused native privacy app with Regents Mobile pairing and quick controls, rather than an open third-party UI plugin host",
          cloak_edge: :competitor
        }
      ],
      journeys: [
        %{
          id: "hermes-desktop-on-top-of-cloak-runtime",
          eyebrow: "Journey 01 · Better together",
          title: "Run Hermes Desktop on top of Cloak's local MLX engine, firewall, and wallet",
          setup:
            "You like Hermes Desktop's whiteboards, GenUI widgets, and messaging bots—but you do not want raw API keys in config files, runaway agent loops draining a card, or secrets slipping out of `MEMORY.md`.",
          steps: [
            %{
              pillar: "1-Click Hermes Wiring",
              action: "Connect Hermes to Cloak (`127.0.0.1:8742`) from Connected Apps",
              detail:
                "Cloak backs up `~/.hermes/config.yaml`, registers the `cloak` / `regents-cloak` / `cloak-incognito` provider, and keeps `X-Cloak-Session-Id` cache affinity intact."
            },
            %{
              pillar: "Local AI + $0 Compaction",
              action:
                "Run routine memory compaction locally at $0 and send hard turns to private cloud",
              detail:
                "Background summarization stays on your chip (`cloak-local-only`), while frontier turns go through Private Data Mask (`0 bytes sent` on secret hits) and a daily USD limit."
            },
            %{
              pillar: "Memory Audit & Sync",
              action:
                "Check `USER.md`, `MEMORY.md`, and `SKILL.md` for leaked secrets before cloud use",
              detail:
                "Cloak flags credentials before upload and keeps local memory synced with version-history rollback."
            }
          ],
          outcome:
            "Hermes Desktop stays your extensible agent workspace while Cloak handles local speed, keyless cloud billing, and hard privacy limits underneath."
        },
        %{
          id: "permissioned-remote-hermes-without-raw-keys",
          eyebrow: "Journey 02 · Scoped access",
          title:
            "Let a plugin-heavy Hermes setup use local notes and tools without raw credentials",
          setup:
            "An autonomous agent with dozens of skills and plugins often needs project docs, SSH access, or wallet quotes—but putting `.env` keys or a hot wallet in the same environment creates unnecessary risk.",
          steps: [
            %{
              pillar: "Scoped Remote MCP",
              action:
                "Issue a time-limited `cloak-rmcp-...` lease with narrow folder permissions",
              detail:
                "Allow reads on project notes (`cloak_search_library`, `cloak_get_projects`) while personal folders stay hidden and every response is scrubbed."
            },
            %{
              pillar: "Secrets & SSH Broker",
              action:
                "Release 1Password secrets and timed SSH sessions only after biometric approval",
              detail:
                "Hermes calls `op-remote` or `git-ssh-sign` without ever holding static 1Password tokens or private SSH keys on disk."
            },
            %{
              pillar: "Offline Switch + Proposals",
              action: "Keep payments proposal-only under one machine-wide offline toggle",
              detail:
                "Wallet actions wait in Cloak's Proposals inbox for your approval; flipping `Local only` immediately revokes Remote MCP leases and stops all cloud traffic."
            }
          ],
          outcome:
            "You keep the speed of Hermes skills and plugins without letting any plugin leak credentials or sign transactions on its own."
        }
      ],
      agent_angle: %{
        summary:
          "Hermes Desktop and Cloak solve different layers of the stack. Hermes runs autonomous multi-step workflows, skills, and GenUI; Cloak provides the localhost inference gateway, stdio MCP firewall, secret broker, and self-custodial wallet rails underneath.",
        commands: """
        # Check Cloak Incognito before wiring Hermes (~/.hermes/config.yaml)
        cloak status --json
        cloak doctor --json

        # Scan Hermes memory and skill files for leaked secrets without printing values
        cloak scrub --check ~/.hermes/memories ~/.hermes/skills --json

        # Wrap a third-party stdio MCP server used by Hermes behind Cloak's MCP firewall
        cloak mcp-proxy --read-only --mask-entities --server-name docs --print-config \\
          -- npx -y @modelcontextprotocol/server-filesystem ./docs
        """,
        highlights: [
          "1-click Hermes 1.0 setup configures `X-Cloak-Session-Id` cache affinity, `$0` local `auxiliary` compaction, and reversible config backups.",
          "`cloak mcp-proxy` guards third-party stdio MCP servers against outbound secrets (`-32001`), blocked mutations (`-32002`), inbound secret leaks (`-32003`), and prompt injection (`-32004`).",
          "Want measured proof that a new Hermes `SKILL.md` actually improves results? Pair Cloak with Techtree's `hermes-techtree` plugin."
        ]
      },
      honest_notes: [
        "Choose Hermes Desktop (+ plugins) if you want an autonomous agent UI with Generative UI components, whiteboards, Telegram/Discord/Slack bots, and a community plugin marketplace.",
        "Cloak deliberately avoids running arbitrary third-party UI plugins inside the same process that holds your wallets, biometric secret broker, and firewall.",
        "Remote MCP leases (`cloak-rmcp-...`) turn off automatically in `Local only`, `Anon only`, and `Strict Offline Session`. Inspect live `implemented` vs. `enforced` status at `/cloak/capabilities.json`."
      ],
      related_links: [
        {"Claude Code, Hermes 1.0 & Coding Agent Quickstart", "/docs/cloak/claude-code"},
        {"Personal Agent Home, Hermes Sync & Remote MCP", "/docs/cloak/apps"},
        {"Secrets & SSH Broker (op-remote)", "/docs/cloak/local/secrets-broker"}
      ]
    },
    %{
      slug: "official-websites",
      competitor: "Official AI Websites",
      short_title: "vs Official AI Websites",
      title: "Cloak vs. Official AI Websites & Lab Harnesses (ChatGPT, Claude.ai, Gemini)",
      page_title: "Cloak · vs Official AI Websites",
      category: "cloud",
      category_label: "Cloud & web platforms",
      published_on: @published_on,
      reading_minutes: 6,
      tagline:
        "ChatGPT, Claude.ai, and Gemini give you instant browser tabs tied to one vendor account and card. Cloak gives you offline local AI, pre-send secret blocking, Tor, and pay-per-prompt cloud across providers.",
      description:
        "Plain-English comparison of Regents Cloak and official AI lab websites like ChatGPT, Claude.ai, and Gemini: when first-party web apps are simplest, how Cloak adds local models, secret protection, and accountless cloud AI, and how this differs from company web platforms.",
      verdict_competitor:
        "You want zero installation, synced chat history on any device, native web Canvas or Artifacts, or a single AI lab's cloud agent harness under one company SSO contract.",
      verdict_cloak:
        "You want offline local AI plus multiple cloud providers without accounts or subscriptions—where private files never upload, secrets are blocked before send, and coding agents follow the same rules.",
      works_together:
        "Yes. Many people keep an official AI subscription for casual browser chat while moving confidential files, coding agents, and sensitive research into Cloak. Comparing non-AI company web platforms (MCP, WebMCP, and protocol CLIs) instead? See [Cloak vs. Official Company Web Platforms](/cloak/vs/company-web-platforms).",
      landscape: %{
        local_ai: {:no, "Cloud only"},
        private_cloud: {:partial, "Single vendor account"},
        agent_firewall: {:no, "No localhost firewall"},
        private_wallet: {:no, "Card / seat billing"},
        local_work: {:no, "None"},
        agent_drivable: {:no, "Browser UI / separate API"}
      },
      competitor_strengths: [
        %{
          title: "Zero install and instant sync everywhere",
          detail:
            "Open a browser tab on any laptop or phone with zero disk space used, immediate access to new lab tools, and chat history synced across devices."
        },
        %{
          title: "First-party interactive web tools",
          detail:
            "Native Canvas, Artifacts, Deep Research, voice modes, and workspace connectors work cleanly together under one login."
        },
        %{
          title: "Straightforward enterprise procurement",
          detail:
            "Teams that already have a signed DPA/BAA and SSO contract with one lab can onboard non-technical staff in minutes."
        }
      ],
      matrix: [
        %{
          dimension: "Account, card & IP identity",
          competitor:
            "Every prompt is tied to your login, email or phone, credit card, and IP address",
          cloak:
            "No Regents account needed—run local AI for $0, or pay per prompt over Tor with Base USDC (`x402`), Tempo `USDC.e` (`MPP`), or ETH (`zkAPI`)",
          cloak_edge: :strong
        },
        %{
          dimension: "Secret & PII protection before send",
          competitor:
            "Whatever you paste into the chat box goes straight to the vendor's servers",
          cloak:
            "Private Data Mask blocks API, PEM, and wallet keys before upload (`0 bytes sent`, `400 secret_blocked`) and replaces personal info with temporary placeholders",
          cloak_edge: :strong
        },
        %{
          dimension: "Network & writing-style privacy",
          competitor: "Raw phrasing, browser fingerprint, and real IP are visible to the vendor",
          cloak:
            "Optional local prompt rewriting (Qwen 3.5 9B), per-chat Tor circuits, Cover Traffic, and hardware-attested encrypted enclaves on NEAR AI",
          cloak_edge: :strong
        },
        %{
          dimension: "Confidential files & voice notes",
          competitor:
            "Files have to be uploaded to vendor cloud storage before the model can read them",
          cloak:
            "Local folders, PDFs, OCR, and Voice Notes stay strictly offline with no cloud upload path",
          cloak_edge: :strong
        },
        %{
          dimension: "Pricing & provider choice",
          competitor:
            "$20–$200/month per vendor; switching models means juggling tabs and subscriptions",
          cloak:
            "$0 MIT desktop app; switch per thread between local models and 18 cloud routes (Claude, GPT, Qwen, DeepSeek, Gemini, GLM) at direct provider cost",
          cloak_edge: :strong
        },
        %{
          dimension: "Zero-install cloud sync & web Canvas",
          competitor: "Cloud history synced in any browser plus native Canvas and Artifacts",
          cloak:
            "Desktop-first app (paired over LAN or Tailscale with Regents Mobile) using encrypted local storage instead of hosted cloud sync",
          cloak_edge: :competitor
        },
        %{
          dimension: "Coding-agent support & receipts",
          competitor:
            "Browser tabs cannot govern terminal agents; API keys live in a separate dashboard",
          cloak:
            "One `127.0.0.1:8742` gateway for 14+ coding agents, JSON CLI, 85 MCP tools, and saved local receipts (`CloudReceiptBundle`)",
          cloak_edge: :strong
        }
      ],
      journeys: [
        %{
          id: "replace-tab-pasting-with-local-and-shield",
          eyebrow: "Journey 01 · Sensitive work",
          title: "Stop pasting contracts, tax PDFs, or `.env` errors into logged-in browser tabs",
          setup:
            "Most leaks happen out of habit: you paste a stack trace or contract paragraph into a logged-in chat tab without noticing a live API key, customer email, or account number inside.",
          steps: [
            %{
              pillar: "Local AI",
              action: "Query confidential PDFs and recorded Voice Notes completely offline",
              detail:
                "Local Access folders and Voice Notes never leave your computer—there is no cloud upload path."
            },
            %{
              pillar: "Private Data Mask",
              action: "Scrub prompts automatically whenever you escalate to a cloud model",
              detail:
                "Credentials stop before upload (`0 bytes sent`); emails, paths, and project names become placeholders and restore locally in the reply."
            },
            %{
              pillar: "Keyless Private Cloud",
              action: "Route over per-chat Tor and pay direct token cost per prompt",
              detail:
                "No stacked monthly subscriptions, no credit-card trail tied to the prompt, and hardware-attested enclaves on NEAR AI."
            }
          ],
          outcome:
            "You keep frontier model quality without handing one vendor your raw files, writing style, IP address, and card history."
        },
        %{
          id: "one-kill-switch-for-all-coding-agents",
          eyebrow: "Journey 02 · Engineering teams",
          title: "Use one privacy switch for desktop chat and every coding agent",
          setup:
            "Web chats do not protect terminal coding agents, and separate API dashboards make it easy for a stuck agent loop to burn hundreds of dollars or leak a key.",
          steps: [
            %{
              pillar: "Cloak Incognito",
              action:
                "Connect Claude Code, Codex, OpenCode, Goose, and Hermes to `127.0.0.1:8742`",
              detail:
                "Each agent gets its own model route, privacy preset, and daily USD spend cap."
            },
            %{
              pillar: "Offline Switch",
              action:
                "Switch to `Local only` or `Strict Offline Session` before touching sensitive code",
              detail:
                "`PolicyEpoch` immediately blocks every cloud chat, cloud tool call, and update check (`403 security_profile_blocked`)."
            },
            %{
              pillar: "Local Receipts",
              action: "Review the model used, verified enclave scope, and redaction count",
              detail:
                "Export bounded `CloudReceiptBundle` records instead of trusting an opaque browser tab."
            }
          ],
          outcome:
            "Chat and coding agents share one clear local boundary instead of five disconnected cloud dashboards."
        }
      ],
      agent_angle: %{
        summary:
          "Browser chats lock work inside manual clicks. Cloak gives both people and coding agents the same local runtime, privacy switches, and JSON/MCP interfaces.",
        commands: """
        # Check Cloak Incognito health from any terminal or script
        cloak status --json
        cloak doctor --json

        # Send a coding-agent request through Cloak Incognito with Private Data Mask active
        curl -s http://127.0.0.1:8742/v1/messages \\
          -H "x-api-key: cloak-<app-token>" \\
          -H "anthropic-version: 2023-06-01" \\
          -H "content-type: application/json" \\
          -d '{"model":"claude-sonnet-4-5","max_tokens":256,"messages":[{"role":"user","content":"Summarize this diff"}]}'
        """,
        highlights: [
          "Coding agents receive clear HTTP status codes (`400 secret_blocked`, `403 security_profile_blocked`, `503 spend_ledger_corrupted`) instead of silent leaks.",
          "85 local MCP tools let agents inspect models, notebooks, benchmarks, and proposals without a browser.",
          "Saved receipts clearly separate what your machine verified (TLS, enclave attestation, redactions) from provider-reported usage—never claiming upstream server guarantees a client cannot prove."
        ]
      },
      honest_notes: [
        "Official AI websites are still the simplest choice when you want zero local disk space, hosted cross-device chat history, or first-party web tools like Canvas and Artifacts under an existing enterprise contract.",
        "Cloak's signed receipts verify local integrity and enclave/TLS scope, not upstream server retention policies. Read `/docs/cloak/trust-and-receipts` for exact bounds."
      ],
      related_links: [
        {"Cloak vs. Official Company Web Platforms (MCP, WebMCP & CLIs)",
         "/cloak/vs/company-web-platforms"},
        {"Anonymous Cloud AI guide (Vitalik's paranoid mode)",
         "/cloak/guides/anonymous-cloud-ai"},
        {"Trust, Receipts & Audit Roadmap", "/docs/cloak/trust-and-receipts"},
        {"Cloak pricing & zero-markup breakdown", "/pricing"}
      ]
    },
    %{
      slug: "company-web-platforms",
      competitor: "Official Company Web Platforms",
      short_title: "vs Company Web Platforms",
      title: "Cloak vs. Official Company Web Platforms (MCP, WebMCP & Protocol CLIs)",
      page_title: "Cloak · vs Company Web Platforms",
      category: "cloud",
      category_label: "Cloud & web platforms",
      published_on: @published_on,
      reading_minutes: 6,
      tagline:
        "Company web platforms run in the browser and connect to agents mostly through protocol CLIs, hosted MCP, or WebMCP. Cloak is the local desktop layer underneath—running offline AI, guarding CLI and MCP secrets, and unifying private payments.",
      description:
        "Plain-English comparison of Regents Cloak and official company website platforms (browser dashboards plus protocol CLIs, hosted MCP servers, and WebMCP): where web platforms and CLIs shine, what a browser-only stack cannot do locally, and how Cloak protects your machine underneath them.",
      verdict_competitor:
        "Your work already lives in first-party web dashboards (GitHub, Linear, Stripe, cloud consoles, DeFi or protocol sites) driven by official protocol CLIs, hosted MCP, or WebMCP—and you do not need local AI, a secret firewall, or private wallets.",
      verdict_cloak:
        "You want a native local safety layer underneath those platforms: offline MLX and llama.cpp models, biometric secret brokering for protocol CLIs, cloak mcp-proxy firewalling, pre-send secret blocking, and one offline switch.",
      works_together:
        "Yes—Cloak is built to sit underneath official company web platforms and their protocol CLIs, not replace them. Keep your source of truth on the company platform, and let Cloak protect your local AI, secrets, MCP traffic, and payments before anything leaves your computer.",
      landscape: %{
        local_ai: {:no, "Browser / remote only"},
        private_cloud: {:no, "Per-vendor SaaS"},
        agent_firewall: {:no, "Origin-scoped auth"},
        private_wallet: {:no, "Cards / hot extensions"},
        local_work: {:no, "None"},
        agent_drivable: {:partial, "Protocol CLIs, MCP & WebMCP"}
      },
      competitor_strengths: [
        %{
          title: "Zero desktop install and canonical team state",
          detail:
            "Company web platforms always show the live UI, permissions, audit logs, passkey or SSO login, and billing state in a browser tab with no local app to update."
        },
        %{
          title: "Protocol CLIs do most real agent work today",
          detail:
            "In practice, serious agent automation relies mostly on official protocol CLIs (`gh`, `stripe`, `fly`, `kubectl`, `cast`, `kf`) because CLIs give predictable flags, pipes, exit codes, and clean JSON."
        },
        %{
          title: "Hosted MCP and WebMCP remove brittle scraping",
          detail:
            "More company platforms now expose remote MCP endpoints and browser-side WebMCP tools so agents can discover schemas and run typed actions directly."
        }
      ],
      matrix: [
        %{
          dimension: "Where the software runs",
          competitor:
            "Hosted in the browser—not a desktop app—paired with official protocol CLIs, remote MCP servers, or WebMCP pages",
          cloak:
            "Signed native desktop app (macOS, Windows, Linux) that owns local models, local files, localhost firewalling, and local vaults",
          cloak_edge: :neutral
        },
        %{
          dimension: "Offline AI & private local files",
          competitor:
            "Needs a connection to vendor servers; WebMCP and hosted MCP still send context to remote origins",
          cloak:
            "Offline Apple MLX, `llama.cpp`, local folder search, PDFs, OCR, and Voice Notes with no cloud path and a one-click `Strict Offline Session`",
          cloak_edge: :strong
        },
        %{
          dimension: "How CLI & MCP credentials are stored",
          competitor:
            "Each protocol CLI or remote MCP keeps its own `~/.config`, OAuth token, or plaintext `.env` and wallet key files on disk",
          cloak:
            "Secrets & SSH Broker (`op-remote`, `git-ssh-sign`) releases scoped 1Password secrets and timed SSH behind Touch ID, Windows Hello, or Polkit—no static `.env` secrets on disk",
          cloak_edge: :strong
        },
        %{
          dimension: "Cross-agent secret & prompt firewall",
          competitor:
            "Each website only checks its own login; nothing stops a coding agent from pasting one vendor's token into another tool or LLM",
          cloak:
            "Cloak Incognito (`127.0.0.1:8742`) blocks leaked secrets before upload (`0 bytes sent`), while `cloak mcp-proxy` blocks secrets (`-32001`), disallowed writes (`-32002`), and prompt injection (`-32004`) on stdio MCP servers",
          cloak_edge: :strong
        },
        %{
          dimension: "Payments, wallets & agent spend caps",
          competitor:
            "Separate credit cards, seats, API balances, or hot browser-extension and CLI wallets for every vendor",
          cloak:
            "One self-custodial wallet layer (Privacy Pools v2, RAILGUN preview, Base `x402`, Tempo `MPP`, `zkAPI`) plus daily USD caps and human-approved proposals",
          cloak_edge: :strong
        },
        %{
          dimension: "Shared team workflows & zero-install access",
          competitor:
            "The right home for team repos, tickets, exchanges, billing, and browser-only work on locked-down computers",
          cloak:
            "Local companion and safety plane—works alongside company web platforms instead of replacing their hosted apps",
          cloak_edge: :competitor
        },
        %{
          dimension: "One machine-wide privacy switch",
          competitor:
            "Separate browser sessions, cookies, and CLI configs with no shared offline switch or unified receipt log",
          cloak:
            "One `PolicyEpoch` switch governs every wired agent, MCP proxy, reverse tunnel, and cloud route together, with local receipts",
          cloak_edge: :strong
        }
      ],
      journeys: [
        %{
          id: "harden-protocol-clis-and-mcp-with-cloak",
          eyebrow: "Journey 01 · Protocol CLIs & MCP",
          title: "Run official protocol CLIs and MCP tools without plaintext keys on disk",
          setup:
            "Your coding agent calls protocol CLIs (`gh`, `fly`, `stripe`, `cast`) and stdio MCP servers all day. Usually that means `.env` tokens and password files scattered on disk—and one stray stdout line sends a secret to a cloud model.",
          steps: [
            %{
              pillar: "Secrets & SSH Broker",
              action:
                "Pass scoped secrets to protocol CLIs with `op-remote` and sign commits with `git-ssh-sign`",
              detail:
                "Every secret read or timed SSH session asks for Touch ID, Windows Hello, or Polkit approval and shows the requesting process and reason."
            },
            %{
              pillar: "MCP Firewall (cloak mcp-proxy)",
              action: "Wrap stdio MCP servers with read-only rules and entity masking",
              detail:
                "`cloak mcp-proxy` checks JSON-RPC traffic in both directions, blocking outbound secrets (`-32001`), blocked writes (`-32002`), and prompt injection (`-32004`)."
            },
            %{
              pillar: "Cloak Incognito (127.0.0.1:8742)",
              action:
                "Route the agent's model traffic through Private Data Mask and daily spend caps",
              detail:
                "Even if a CLI prints a token in stdout and the agent tries to summarize it, Cloak blocks the request before upload (`400 secret_blocked`, `0 bytes sent`)."
            }
          ],
          outcome:
            "You keep the speed of official protocol CLIs and MCP tools while removing plaintext key files and accidental LLM leaks."
        },
        %{
          id: "offline-prep-before-webmcp-and-company-portals",
          eyebrow: "Journey 02 · WebMCP & company portals",
          title:
            "Analyze private data offline in Cloak before sending clean actions to a web platform",
          setup:
            "Company web platforms and WebMCP tools are great for taking final actions—filing an issue, updating a board, or submitting a transaction—without needing your raw spreadsheets, customer PII, or internal notes in their logs.",
          steps: [
            %{
              pillar: "Local AI",
              action:
                "Work through raw PDFs, spreadsheets, and Voice Notes completely offline at $0",
              detail:
                "Local Access folders never touch the cloud; draft the clean summary or action payload on your own computer first."
            },
            %{
              pillar: "Anon Cloud (Optional)",
              action:
                "Refine the scrubbed draft over Tor or encrypted enclaves with no account linked",
              detail:
                "Private Data Mask swaps names and identifiers for reversible placeholders before anything leaves your computer."
            },
            %{
              pillar: "Web Platform / WebMCP / CLI",
              action: "Send only the finished action to the official company platform",
              detail:
                "The web app, hosted MCP, or protocol CLI receives only what it needs—never your raw files, keys, or research history."
            }
          ],
          outcome:
            "Company web platforms stay clean systems of action while Cloak keeps your raw files, keys, and private reasoning on your machine."
        }
      ],
      agent_angle: %{
        summary:
          "Most agent workflows already run on official protocol CLIs, with hosted MCP and WebMCP growing alongside them. Cloak adds the local privacy, secret-brokering, and payment layer underneath those tools.",
        commands: """
        # Check staged files or CLI output for secrets before anything hits an API or LLM
        cloak scrub --staged --json

        # Wrap a stdio MCP server in read-only mode with entity masking
        cloak mcp-proxy --read-only --mask-entities --server-name postgres --print-config \\
          -- npx -y @modelcontextprotocol/server-postgres

        # Check biometric Secrets & SSH Broker status for protocol CLIs
        op-remote status

        # Inspect Cloak's local gateway and live capability status
        cloak status --json
        cloak capabilities --json
        """,
        highlights: [
          "Pairs with protocol CLIs across macOS, Windows, and Linux through `cloak scrub`, `cloak mcp-proxy`, `op-remote`, and `127.0.0.1:8742`.",
          "Clear boundary: Cloak does not replace first-party web SaaS databases or browser WebMCP runtimes—it secures your local machine, keys, models, and funds around them.",
          "Inside Regents' own stack, web platforms like Patchbay and Techtree publish WebMCP, hosted MCP, and protocol CLIs (`kf`, `regents`) that connect straight to Cloak Desktop."
        ]
      },
      honest_notes: [
        "Official company web platforms and protocol CLIs remain the right primary interface whenever you need shared team state, browser passkeys/SSO, or zero-install access.",
        "`cloak mcp-proxy` wraps local stdio JSON-RPC 2.0 MCP servers (note macOS Swift's `8 MiB` single-line frame limit vs. Rust `cloak-cli`'s bounded drain); it does not inspect arbitrary HTTPS tabs inside an external browser.",
        "Reverse SSH tunnels in Secrets & SSH Broker turn off automatically in `Local only`, `Anon only`, and `Strict Offline Session`."
      ],
      related_links: [
        {"Cloak vs. Official AI Websites & Lab Harnesses", "/cloak/vs/official-websites"},
        {"Secrets & SSH Broker (op-remote & git-ssh-sign)", "/docs/cloak/local/secrets-broker"},
        {"Connected Apps & Cloak Incognito (127.0.0.1:8742)", "/docs/cloak/apps"}
      ]
    },
    %{
      slug: "railoxide-wallet",
      competitor: "RailOxide Wallet",
      short_title: "vs RailOxide Wallet",
      title: "Cloak vs. RailOxide Wallet",
      page_title: "Cloak · vs RailOxide Wallet",
      category: "wallet",
      category_label: "Privacy wallets",
      published_on: @published_on,
      reading_minutes: 6,
      tagline:
        "RailOxide is a pure-Rust desktop wallet built strictly for RAILGUN and hardware signers. Cloak connects multiple privacy rails directly to private AI, coding-agent budgets, and paid local work.",
      description:
        "Plain-English comparison of Regents Cloak and RailOxide Wallet: where RailOxide's minimal Rust RAILGUN and Ledger/Trezor setup is stronger today, and how Cloak unites private funds with keyless AI billing and proposal-only agent workflows.",
      verdict_competitor:
        "You want a lean, wallet-only Rust app strictly for RAILGUN 0zk balances, private DeFi swaps, and native Ledger or Trezor hardware signing—with no AI features in the binary.",
      verdict_cloak:
        "You want multiple privacy rails (Privacy Pools v2, RAILGUN preview, Zcash testnet) wired straight into private AI, coding-agent spend limits, and ways to replenish funds through local work.",
      works_together:
        "Yes. Keep long-term hardware-backed RAILGUN holdings in RailOxide with Ledger or Trezor, and keep a modest working balance in Cloak for private cloud AI (`x402`, `MPP`, `zkAPI`), Taskmarket work, and Privacy Pools v2.",
      landscape: %{
        local_ai: {:no, "Wallet only"},
        private_cloud: {:no, "None"},
        agent_firewall: {:no, "None"},
        private_wallet: {:yes, "RAILGUN + Tor + HW"},
        local_work: {:no, "None"},
        agent_drivable: {:no, "Human GUI wallet"}
      },
      competitor_strengths: [
        %{
          title: "Minimal pure-Rust RAILGUN wallet",
          detail:
            "Smaller attack surface with no AI code in the binary—built specifically for RAILGUN `0zk` shield, private send, unshield, and private DeFi swaps."
        },
        %{
          title: "Native Ledger & Trezor signing today",
          detail:
            "Private keys and transaction approval stay on dedicated hardware wallets while your desktop generates zero-knowledge proofs locally."
        },
        %{
          title: "Built-in Tor and local-first verification",
          detail:
            "Routes RPC calls over Tor by default with zero telemetry and prioritizes local Private Proofs of Innocence verification."
        }
      ],
      matrix: [
        %{
          dimension: "Supported privacy rails",
          competitor: "RAILGUN (`0zk` shielded EVM transfers and private DeFi swaps)",
          cloak:
            "Privacy Pools v2 (live-capable with guaranteed onchain exit and Tor ENS), RAILGUN preview, and Zcash Testnet Beta",
          cloak_edge: :strong
        },
        %{
          dimension: "Hardware wallets & attack surface",
          competitor: "Mature Ledger and Trezor signing inside a wallet-only Rust app",
          cloak:
            "OS Keychain / DPAPI / `oo7` custody, `.cloakvault` encrypted backups, and biometric confirmation (USB hardware-wallet Gate 2 is still pending—keep balances modest)",
          cloak_edge: :competitor
        },
        %{
          dimension: "Spending directly on AI",
          competitor: "Not connected to AI inference providers",
          cloak:
            "Pay per prompt straight from your wallet via Base USDC (`x402`), Tempo `USDC.e` (`MPP`), or Ethereum ETH (`zkAPI`)",
          cloak_edge: :strong
        },
        %{
          dimension: "Replenishing balances in-app",
          competitor: "Receive and transfer only",
          cloak:
            "Earn into your wallet from Darkbloom idle serving (macOS 27+, 0% cut) or vetted Taskmarket USDC jobs",
          cloak_edge: :strong
        },
        %{
          dimension: "Tor & network isolation",
          competitor: "Built-in Tor client with zero telemetry",
          cloak:
            "Bundled `tor 0.4.9.16` over owner-only Unix SOCKS5, per-transaction rotating Tor circuits, isolated sandboxing, and Cover Traffic",
          cloak_edge: :tie
        },
        %{
          dimension: "Agent budgets & proposals",
          competitor: "Manual human wallet UI only",
          cloak:
            "Hard spend ledgers (`SpendLedger`, `ShieldedGrantLedger`), 85 local MCP tools, and proposal-only custody—agents prepare drafts, you approve",
          cloak_edge: :strong
        },
        %{
          dimension: "Verification & disclosure",
          competitor: "Open-source Rust codebase",
          cloak:
            "MIT open source, 47 TLA+ models (219 configs), 13 Lean 4 `CloakPPv2` theorems, and 6 Z3 checks—not yet externally audited",
          cloak_edge: :strong
        }
      ],
      journeys: [
        %{
          id: "closed-loop-private-earn-and-spend",
          eyebrow: "Journey 01 · Private money meets AI",
          title: "Hold, earn, and spend on frontier AI without attaching a bank card",
          setup:
            "In a standalone privacy wallet, shielded funds sit apart from your daily tools. Paying for cloud AI usually means crossing back through a credit card or linked exchange account.",
          steps: [
            %{
              pillar: "Privacy Pools v2",
              action: "Keep a modest working balance in Privacy Pools v2 over per-tx Tor",
              detail:
                "You can always exit onchain yourself even if a relayer goes offline, and Base/L2 ENS lookups route over Tor."
            },
            %{
              pillar: "Built-in Bridge",
              action: "Move operating funds into Base USDC, Tempo `USDC.e`, or `zkAPI` ETH",
              detail:
                "Built-in Relay.link and CCTP V2 bridging keeps balances ready for keyless AI rails."
            },
            %{
              pillar: "Private Cloud + Firewall",
              action: "Pay Venice (`x402`), Boundless (`MPP`), or `zkAPI` per prompt",
              detail:
                "Your coding agents use frontier models behind Private Data Mask and daily spend caps with no vendor account."
            },
            %{
              pillar: "Local Work",
              action: "Top up through Darkbloom idle serving or Taskmarket tasks",
              detail:
                "Earnings from idle Apple Silicon serving (macOS 27+) or vetted Taskmarket work flow back into your own wallet."
            }
          ],
          outcome:
            "Your private working balance funds AI and coding agents directly—and replenishes inside the same app."
        },
        %{
          id: "agent-proposes-human-signs",
          eyebrow: "Journey 02 · Proposal-only custody",
          title: "Let agents prepare quotes and work drafts without touching private keys",
          setup:
            "Most teams either lock agents out of every paid workflow or paste a hot private key into an `.env` file.",
          steps: [
            %{
              pillar: "Local MCP",
              action:
                "Let agents check Taskmarket briefs, Arkhai GPU quotes, or paid jobs on POIDH",
              detail:
                "Discovery and unsent drafts run cleanly through `127.0.0.1:8742/v1/context/mcp`."
            },
            %{
              pillar: "Key Isolation",
              action: "Keep private keys sealed in OS Keychain, DPAPI, or `oo7`",
              detail:
                "No CLI command or MCP tool ever returns raw keys or recovery phrases to an agent."
            },
            %{
              pillar: "Human Approval",
              action: "Review exact cost, destination, and privacy posture before signing",
              detail:
                "Biometric prompts and `PolicyEpoch` checks verify nothing changed before execution."
            }
          ],
          outcome:
            "Agents handle discovery, quoting, and drafting while you keep full custody and final approval."
        }
      ],
      agent_angle: %{
        summary:
          "Standalone wallets are built strictly for manual clicks. Cloak separates **agent discovery and proposals** from **human signing**, so agents can work inside funded workflows safely.",
        commands: """
        # Agents inspect privacy posture, Tor status, and capabilities (zero key access)
        cloak status --json
        cloak crypto-status --json
        cloak capabilities --json

        # Agents list Taskmarket work or inspect pending proposals
        cloak taskmarket list --json
        cloak home proposals --json
        """,
        highlights: [
          "Strict proposal-only boundary: agents draft tasks and inspect quotes, while spending requires owner approval inside `SpendLedger` and `ShieldedGrantLedger` caps.",
          "13 Lean 4 theorems (`CloakPPv2`, `0 sorryAx`) verify abstract integer value conservation and nullifier replay resistance.",
          "Practical split: keep long-term savings on hardware wallets (or RailOxide with Ledger/Trezor), and treat Cloak wallets as modest working balances until external Stage 4 audit completes."
        ]
      },
      honest_notes: [
        "RailOxide is the cleaner choice today for dedicated RAILGUN cold or hardware-wallet storage with Ledger or Trezor. Cloak's USB hardware-wallet Gate 2 is still pending, and Cloak's built-in wallets are beta software awaiting external Stage 4 audit.",
        "In Cloak, Privacy Pools v2 is live-capable (with Beta Terms and modest-balance guidance), RAILGUN swaps remain quote-preview gated, and Zcash remains testnet beta."
      ],
      related_links: [
        {"Privacy Pools v2 over Per-Tx Tor guide", "/cloak/guides/privacy-pools-v2-per-tx-tor"},
        {"Wallet Security, .cloakvault & Recovery docs", "/docs/cloak/wallets"},
        {"RAILGUN explained in Cloak docs", "/docs/cloak/private/railgun"}
      ]
    },
    %{
      slug: "ollama-open-webui",
      competitor: "Ollama & Open WebUI",
      short_title: "vs Ollama & Open WebUI",
      title: "Cloak vs. Ollama & Open WebUI",
      page_title: "Cloak · vs Ollama & Open WebUI",
      category: "local",
      category_label: "Local AI & agent apps",
      published_on: @published_on,
      reading_minutes: 5,
      tagline:
        "Ollama and Open WebUI shine as a self-hosted web stack for teams. Cloak is a single native desktop app for your own computer—with Apple MLX, private cloud models, a secret firewall, and built-in wallets.",
      description:
        "Plain-English comparison of Regents Cloak and Ollama + Open WebUI: where self-hosted Docker teams win with Open WebUI, how Cloak simplifies desktop AI and coding-agent protection, and how Cloak auto-discovers Ollama.",
      verdict_competitor:
        "You want a self-hosted multi-user web server in Docker for a team—with user roles, shared web chats, custom Python pipelines, and Linux server GPU hosting.",
      verdict_cloak:
        "You want a single native desktop app on Mac, Windows, or Linux with Apple MLX, private cloud failover, secret blocking for coding agents, and built-in wallets—without running Docker.",
      works_together:
        "Yes. Cloak automatically detects a running Ollama daemon (`127.0.0.1:11434`), so you can keep pulling models with `ollama pull` while chatting and firewalling coding agents inside Cloak.",
      landscape: %{
        local_ai: {:yes, "Ollama daemon + WebUI"},
        private_cloud: {:partial, "Manual API key plugins"},
        agent_firewall: {:no, "No secret firewall"},
        private_wallet: {:no, "None"},
        local_work: {:no, "None"},
        agent_drivable: {:partial, "HTTP API & ollama CLI"}
      },
      competitor_strengths: [
        %{
          title: "Mature multi-user web server for teams",
          detail:
            "Open WebUI works well as a Docker-hosted team portal with user roles, shared document collections, custom Python pipelines, and wide community support."
        },
        %{
          title: "Widely supported `ollama pull` CLI and API",
          detail:
            "Almost every open-source tool supports Ollama's `127.0.0.1:11434` endpoint out of the box across macOS, Linux, and Windows."
        },
        %{
          title: "Built for headless Linux servers and home labs",
          detail:
            "Designed to run unattended on a GPU server or home-lab machine serving multiple browsers over a LAN or VPN."
        }
      ],
      matrix: [
        %{
          dimension: "Setup & desktop experience",
          competitor: "Ollama daemon plus a Docker or Python Open WebUI server in a browser tab",
          cloak:
            "One signed native desktop app (84 MB Mac Beta; Windows and Linux Tauri v2) with Menu Bar controls, Quick Bar, and Radial Command Wheel",
          cloak_edge: :strong
        },
        %{
          dimension: "Multi-user team hosting",
          competitor: "Full multi-user roles, shared web workspaces, and Python pipelines",
          cloak:
            "Built for your own computer and paired phone—not a multi-tenant team web server",
          cloak_edge: :competitor
        },
        %{
          dimension: "Apple Silicon MLX & model downloads",
          competitor: "Primarily GGUF / `llama.cpp` via the Ollama registry",
          cloak:
            "Native Apple MLX (`vmlx` and `mlx-serve`), `llama.cpp`, decentralized Swarm/Tor downloads verified by SHA-256, plus Ollama auto-discovery",
          cloak_edge: :strong
        },
        %{
          dimension: "Private cloud & Tor routing",
          competitor: "Manual BYO API keys in web settings over direct HTTPS",
          cloak:
            "18 private cloud routes with clear privacy badges (enclaves, Tor, zero-account pay-per-prompt) plus optional local rewriting and Cover Traffic",
          cloak_edge: :strong
        },
        %{
          dimension: "Coding-agent firewall & spend limits",
          competitor: "Direct API forwarding with no pre-send secret scan or local USD budget",
          cloak:
            "Cloak Incognito (`127.0.0.1:8742`) blocks leaked keys before upload (`0 bytes sent`), masks personal info, and enforces hard daily USD caps",
          cloak_edge: :strong
        },
        %{
          dimension: "Wallets & local earning",
          competitor: "None",
          cloak:
            "Privacy Pools v2, RAILGUN preview, keyless `x402`/`MPP`/`zkAPI` billing, Darkbloom idle earn, Taskmarket, Yukon, and marimo notebooks",
          cloak_edge: :strong
        }
      ],
      journeys: [
        %{
          id: "keep-ollama-upgrade-guardrails",
          eyebrow: "Journey 01 · Keep your existing models",
          title:
            "Keep your Ollama weights while adding Apple MLX, secret blocking, and cloud backup",
          setup:
            "If you already have 60 GB of models pulled in Ollama, you do not want to download them twice—you just want a native desktop app, MLX speed on Mac, and protection when coding agents call the cloud.",
          steps: [
            %{
              pillar: "Auto-Discovery",
              action: "Open Cloak—it detects Ollama at `127.0.0.1:11434` automatically",
              detail:
                "Your existing Ollama models show up right alongside Cloak's native Apple MLX models."
            },
            %{
              pillar: "Cloak Incognito",
              action:
                "Point Claude Code or Goose at `127.0.0.1:8742` instead of raw provider URLs",
              detail:
                "Add pre-send secret blocking (`400 secret_blocked`) and daily USD limits in under a minute."
            },
            %{
              pillar: "Cloak Benchmarks",
              action: "Measure Ollama GGUF vs. native MLX speed on your own machine",
              detail:
                "Run `cloak bench run` to compare real tokens/sec and peak memory side by side."
            }
          ],
          outcome:
            "No duplicate weights, no Docker upkeep, and immediate secret and spend protection across local and cloud coding turns."
        },
        %{
          id: "offline-research-without-plugins",
          eyebrow: "Journey 02 · All-in-one offline",
          title:
            "Get offline voice, file search, docs packs, and notebooks without stitching containers",
          setup:
            "Adding local speech-to-text, text-to-speech, offline docs search, and encrypted backups on top of Ollama and Open WebUI usually means maintaining several containers and plugins.",
          steps: [
            %{
              pillar: "Local AI",
              action:
                "Turn on Local Access folders, offline Voice Notes, and DevDocs or Kiwix packs",
              detail:
                "Everything runs locally inside one verified app with encrypted `.cloaklibrary` backups."
            },
            %{
              pillar: "Offline Switch",
              action: "Set the privacy switch to `Local only`",
              detail:
                "One toggle blocks cloud traffic across chat, tools, and background workers."
            }
          ],
          outcome:
            "A complete offline AI workstation that installs like a normal desktop app instead of a home-lab ops stack."
        }
      ],
      agent_angle: %{
        summary:
          "Ollama gives agents model pull and run commands. Cloak adds the desktop control layer: 85 live MCP tools, one machine-wide offline switch, pre-send secret blocking, and signed hardware benchmarks.",
        commands: """
        # Check discovered local servers (including Ollama) and active Cloak posture
        cloak status --json
        cloak verify --json
        cloak bench run --suite speed-mem-v1 --model inkling-2-mini --out bench.json
        """,
        highlights: [
          "Automatically detects Ollama (`127.0.0.1:11434`) alongside native MLX and `llama.cpp` models.",
          "Serves Anthropic `/v1/messages`, OpenAI `/v1/chat/completions`, and `/v1/context/mcp` on `127.0.0.1:8742`.",
          "Automatic `PolicyEpoch` checks block accidental cloud calls even if an agent sends a cloud model name."
        ]
      },
      honest_notes: [
        "Choose Ollama and Open WebUI if you want a multi-user team web portal in Docker or a headless Linux GPU server.",
        "Cloak is built for personal computers (macOS, Windows 11, Linux desktop) and paired mobile devices—and works right alongside a local Ollama daemon."
      ],
      related_links: [
        {"Local Models & Loopback Discovery docs", "/docs/cloak/local/models"},
        {"Offline Data Packs & .cloaklibrary backups", "/docs/cloak/local/offline-data"},
        {"Cloak Benchmarks leaderboard", "/cloak/benchmarks"}
      ]
    },
    %{
      slug: "lm-studio",
      competitor: "LM Studio",
      short_title: "vs LM Studio",
      title: "Cloak vs. LM Studio",
      page_title: "Cloak · vs LM Studio",
      category: "local",
      category_label: "Local AI & agent apps",
      published_on: @published_on,
      reading_minutes: 5,
      tagline:
        "LM Studio is a polished closed-source desktop app for tuning and running local models. Cloak is an MIT open-source privacy app that adds private cloud failover, a secret firewall, and built-in wallets.",
      description:
        "Plain-English comparison of Regents Cloak and LM Studio: where LM Studio's mature local parameter controls shine, why Cloak adds MIT open-source verification, private cloud, and agent firewalls, and how both run together.",
      verdict_competitor:
        "You want a mature local-model desktop app with granular GGUF and MLX sampling sliders, and you do not need open-source source code, private cloud failover, or built-in wallets.",
      verdict_cloak:
        "You want inspectable MIT open-source code with formal verification, private cloud backup when local RAM fills up, secret blocking for coding agents, and built-in private wallets.",
      works_together:
        "Yes. Cloak automatically detects LM Studio's local server (`127.0.0.1:1234`), so you can serve specialized local quantizations from LM Studio while using Cloak for private cloud, firewalling, and mobile pairing.",
      landscape: %{
        local_ai: {:yes, "GGUF & MLX GUI"},
        private_cloud: {:no, "Local models only"},
        agent_firewall: {:no, "Local server only"},
        private_wallet: {:no, "None"},
        local_work: {:no, "None"},
        agent_drivable: {:partial, "lms CLI & MCP host"}
      },
      competitor_strengths: [
        %{
          title: "Mature local model controls and polish",
          detail:
            "Years of refinement on Hugging Face search, GPU offload sliders, context-length settings, presets, and cross-platform UI polish."
        },
        %{
          title: "Clean `lms` CLI and local MCP support",
          detail:
            "Straightforward scripting for loading or unloading local weights and connecting MCP servers to local chats."
        },
        %{
          title: "Broad consumer GPU familiarity",
          detail:
            "Widely tested across NVIDIA, AMD, and Apple Silicon hardware for quick local experimentation."
        }
      ],
      matrix: [
        %{
          dimension: "Source code & auditability",
          competitor: "Closed-source desktop binary",
          cloak:
            "100% MIT open source (Swift, Rust, Tauri v2) with 47 TLA+ models (219 configs), 13 Lean 4 theorems, 6 Z3 checks, and live `/cloak/capabilities.json`",
          cloak_edge: :strong
        },
        %{
          dimension: "Fine-grained local parameter sliders",
          competitor: "Very mature per-model offload, KV-cache, and sampler controls",
          cloak:
            "Hardware-matched defaults, Local Model Studio, `models.user.toml`, MLX + `llama.cpp`, and auto-discovery for LM Studio (`127.0.0.1:1234`)",
          cloak_edge: :competitor
        },
        %{
          dimension: "Private cloud when local RAM runs out",
          competitor: "Local inference only",
          cloak:
            "18 private cloud routes behind one switcher—including encrypted enclaves (NEAR AI, Phala) and Tor-routed pay-per-prompt APIs",
          cloak_edge: :strong
        },
        %{
          dimension: "Coding-agent secret firewall & spend caps",
          competitor: "Local server without cloud secret scanning or USD spending limits",
          cloak:
            "Cloak Incognito (`127.0.0.1:8742`) blocks leaked secrets before upload (`400 secret_blocked`), masks personal info, and caps daily USD spend",
          cloak_edge: :strong
        },
        %{
          dimension: "Wallets, keyless billing & idle earn",
          competitor: "None",
          cloak:
            "Privacy Pools v2, RAILGUN preview, pay-per-prompt `x402`/`MPP`/`zkAPI`, Darkbloom idle earn (macOS 27+), Taskmarket, and Yukon",
          cloak_edge: :strong
        },
        %{
          dimension: "Public benchmarks & decentralized downloads",
          competitor: "In-app speed readout and direct Hugging Face downloads",
          cloak:
            "Signed `cloak-bench/1` receipts published to `/cloak/benchmarks`, plus decentralized Swarm and Tor `.onion` downloads verified by SHA-256",
          cloak_edge: :strong
        }
      ],
      journeys: [
        %{
          id: "auditable-local-plus-cloud-workstation",
          eyebrow: "Journey 01 · Verifiable privacy",
          title: "Move from a closed binary to an inspectable MIT stack",
          setup:
            "Security-minded developers want to verify what their AI app sends over the network—not take a closed binary's word for it.",
          steps: [
            %{
              pillar: "MIT Open Source + Checksums",
              action: "Verify the signed DMG, app SHA-256, and Apple CDHash",
              detail:
                "Compare `SHA256SUMS.txt` against GitHub Releases and **Settings → Status & Proofs**."
            },
            %{
              pillar: "Capabilities & Formal Scope",
              action: "Run `cloak crypto-status --json` and `cloak capabilities --json`",
              detail:
                "Check live `implemented` vs. `enforced` status, TLS posture, and formal model coverage directly from the terminal."
            },
            %{
              pillar: "Private Cloud + Tor",
              action: "Escalate past local RAM without leaving the same verified app",
              detail:
                "NEAR AI encrypted enclaves and Tor-routed `zkAPI` keep frontier models inside the same policy boundary."
            }
          ],
          outcome:
            "You get open-source inspectability, measurable trust boundaries, and private cloud reach in one app."
        },
        %{
          id: "hardware-benchmarks-and-mobile-handoff",
          eyebrow: "Journey 02 · Across devices",
          title: "Benchmark models on your desktop, then chat with them from your phone",
          setup:
            "Local models tied to one desk lose usefulness when you step away—or when you want real proof of which quant runs fastest on your chip.",
          steps: [
            %{
              pillar: "Cloak Benchmarks",
              action: "Run `cloak bench run --suite speed-mem-v1` on Mac, Windows, or Linux",
              detail:
                "Check real tokens/sec and memory offline, then optionally publish a signed receipt without uploading prompts."
            },
            %{
              pillar: "Mobile Pairing",
              action: "Pair Regents Mobile (iOS or Android) over Wi-Fi or Tailscale",
              detail:
                "Chat with your desktop models from your phone (labeled clearly as Network Egress) and trigger Emergency Lock remotely if needed."
            }
          ],
          outcome:
            "Your local models become measurable, reproducible, and reachable from your pocket."
        }
      ],
      agent_angle: %{
        summary:
          "Instead of pointing agents at a local-only port with no cloud fallback or policy enforcement, Cloak gives agents one inspectable localhost endpoint (`127.0.0.1:8742`) and a JSON CLI.",
        commands: """
        # Verify signed binaries, privacy posture, and run hardware benchmarks
        cloak verify --json
        cloak crypto-status --json
        cloak bench run --suite speed-mem-v1 --model qwen4-35b-a3b --out bench.json
        cloak bench submit bench.json --yes   # explicit opt-in; never uploads prompts
        """,
        highlights: [
          "Automatically detects LM Studio (`127.0.0.1:1234`) if you already have models loaded there.",
          "Publishes `/cloak/capabilities.json` and `cloak capabilities --json` so agents check live status programmatically.",
          "85 live MCP tools let coding agents work with notebooks, benchmarks, Taskmarket, and Yukon inside explicit policy limits."
        ]
      },
      honest_notes: [
        "LM Studio has years of polish on granular local GGUF and MLX parameter sliders. If you only tune local weights offline and do not mind closed source, it is a very capable app.",
        "Cloak is open-source beta software whose privacy layers have not yet completed an external third-party audit. See `/docs/cloak/trust-and-receipts` for the 5-stage audit roadmap."
      ],
      related_links: [
        {"Install & Verify Checksums", "/cloak/install"},
        {"Your Devices & Mobile Companion docs", "/docs/cloak/devices-and-mobile"},
        {"Cloak Benchmarks", "/cloak/benchmarks"}
      ]
    },
    %{
      slug: "openrouter",
      competitor: "OpenRouter & Direct API Keys",
      short_title: "vs OpenRouter",
      title: "Cloak vs. OpenRouter & Direct API Keys",
      page_title: "Cloak · vs OpenRouter",
      category: "cloud",
      category_label: "Cloud & web platforms",
      published_on: @published_on,
      reading_minutes: 5,
      tagline:
        "OpenRouter is a cloud API router for 300+ hosted models behind one key. Cloak is the local desktop firewall that seals that key in OS Keychain, blocks secrets before upload, and adds offline models plus keyless crypto rails.",
      description:
        "Plain-English comparison of Regents Cloak and OpenRouter or direct API keys: where OpenRouter is the right fit for server backends, and how Cloak hardens OpenRouter on your desktop while adding local AI and private payments.",
      verdict_competitor:
        "You are running a cloud backend, serverless API, or CI job that needs 300+ hosted models behind one API key—with no personal desktop involved.",
      verdict_cloak:
        "You are running chat or coding agents on your own computer and want API keys sealed in OS Keychain, secret blocking before upload, hard local USD caps, Tor or enclave routes, and $0 offline fallback.",
      works_together:
        "Yes—Cloak includes a **hardened OpenRouter client built right in** (`allow_fallbacks: false`, stripped attribution headers, `:zdr` filtering, and Safety Retention checks) behind Keychain storage and Private Data Mask.",
      landscape: %{
        local_ai: {:no, "Cloud API only"},
        private_cloud: {:yes, "300+ models (:zdr opt)"},
        agent_firewall: {:no, "Raw API key in env"},
        private_wallet: {:no, "Account balance / card"},
        local_work: {:no, "None"},
        agent_drivable: {:partial, "Cloud HTTP API"}
      },
      competitor_strengths: [
        %{
          title: "300+ hosted models under one balance",
          detail:
            "Try almost any frontier or open-weight cloud model through a single OpenAI-compatible endpoint with zero local RAM or disk required."
        },
        %{
          title: "Built for production backends and CI",
          detail:
            "Runs anywhere an HTTPS client runs—web backends, cloud workers, and automated pipelines where a desktop app does not live."
        },
        %{
          title: "Zero-Data-Retention (`:zdr`) routing options",
          detail:
            "Lets you restrict traffic to providers with zero-data-retention terms when routing flags are configured carefully."
        }
      ],
      matrix: [
        %{
          dimension: "Where API keys live on your machine",
          competitor: "Raw `sk-or-…` or `sk-ant-…` keys stored in `.env` files and agent shells",
          cloak:
            "Provider keys stay sealed in OS Keychain, Windows DPAPI, or Linux `oo7`; coding agents only see scoped localhost tokens for `127.0.0.1:8742`",
          cloak_edge: :strong
        },
        %{
          dimension: "Secret & PII blocking before send",
          competitor:
            "None on your computer—anything an agent puts in a prompt leaves immediately",
          cloak:
            "Private Data Mask blocks leaked keys before upload (`0 bytes sent`, `400 secret_blocked`) and masks personal info reversibly",
          cloak_edge: :strong
        },
        %{
          dimension: "OpenRouter privacy settings",
          competitor:
            "Easy to misconfigure headers or fallbacks across different scripts and editors",
          cloak:
            "Built-in hardened OpenRouter client enforces `allow_fallbacks: false`, strips attribution headers, filters `:zdr`, and flags retention policies",
          cloak_edge: :strong
        },
        %{
          dimension: "Keyless anonymity & enclaves",
          competitor: "Account-linked balance over direct HTTPS",
          cloak:
            "Adds hardware-attested enclaves (NEAR AI, Phala), Orbio Incognito, and zero-account pay-per-prompt rails (Venice `x402`, Boundless `MPP`, Tor `zkAPI`)",
          cloak_edge: :strong
        },
        %{
          dimension: "Offline $0 fallback",
          competitor: "Stops working without internet",
          cloak:
            "Apple MLX, `llama.cpp`, offline Voice Notes, local folder search, and docs packs keep working on flights or offline",
          cloak_edge: :strong
        },
        %{
          dimension: "Cloud backends & serverless apps",
          competitor: "Purpose-built for production servers, APIs, and serverless backends",
          cloak:
            "Built for personal computers and local coding agents—not a hosted multi-tenant API proxy",
          cloak_edge: :competitor
        },
        %{
          dimension: "Local spending caps",
          competitor:
            "Dashboard credit limits checked upstream after traffic leaves your machine",
          cloak:
            "On-device `SpendLedger` enforces per-request, daily, and monthly USD caps before upload and halts if logs are corrupted (`503 spend_ledger_corrupted`)",
          cloak_edge: :strong
        }
      ],
      journeys: [
        %{
          id: "harden-openrouter-behind-cloak-incognito",
          eyebrow: "Journey 01 · Better together",
          title: "Keep OpenRouter's catalog while pulling raw API keys out of every coding agent",
          setup:
            "Using OpenRouter directly with Claude Code, Codex, and custom scripts usually means copying your raw `OPENROUTER_API_KEY` into multiple `.env` files—where a runaway loop can leak it or drain your balance.",
          steps: [
            %{
              pillar: "Keychain Sealing",
              action: "Save your OpenRouter key once inside Cloak's OS Keychain store",
              detail:
                "Cloak enforces `allow_fallbacks: false`, strips `HTTP-Referer` and `X-Title` headers, and filters `:zdr` endpoints automatically."
            },
            %{
              pillar: "Cloak Incognito",
              action: "Give each coding tool its own scoped `cloak-…` token at `127.0.0.1:8742`",
              detail:
                "Private Data Mask stops leaked secrets before upload (`0 bytes sent`), and `SpendLedger` caps each tool's daily USD spend locally."
            },
            %{
              pillar: "Multi-Rail Choice",
              action:
                "Switch sensitive work to Local MLX ($0), NEAR AI enclaves, or Venice `x402`",
              detail:
                "Use OpenRouter for breadth, and switch to offline or zero-account rails in one click whenever privacy matters most."
            }
          ],
          outcome:
            "OpenRouter gets safer on your desktop, raw API keys disappear from your shell, and offline or anonymous rails are always one switch away."
        },
        %{
          id: "zero-card-fallback-with-local-wallet",
          eyebrow: "Journey 02 · Pay per prompt",
          title: "Pay per prompt with Base USDC or Tempo MPP without opening another account",
          setup:
            "Every time a new model provider launches, BYOK users end up registering another account, verifying another email, and adding another credit card.",
          steps: [
            %{
              pillar: "Built-in Wallet",
              action: "Hold Base USDC or Tempo `USDC.e` in Cloak's self-custodial wallet",
              detail: "No vendor account registration or monthly billing required."
            },
            %{
              pillar: "Private Cloud",
              action: "Route directly to Venice (`x402`), Boundless (`MPP`), or `zkAPI` over Tor",
              detail:
                "Every turn settles at direct provider cost (0% Cloak markup) with a saved local receipt."
            }
          ],
          outcome:
            "Pay only for the tokens you use across multiple providers without creating new accounts or billing trails."
        }
      ],
      agent_angle: %{
        summary:
          "Raw cloud API keys give agents unrestricted upstream access and no local safety net. Cloak replaces raw keys with scoped localhost tokens, clear firewall errors, and 85 local MCP tools.",
        commands: """
        # Replace raw OPENROUTER_API_KEY / ANTHROPIC_API_KEY with scoped localhost routing
        export OPENAI_BASE_URL="http://127.0.0.1:8742/v1"
        export OPENAI_API_KEY="cloak-<scoped-app-token>"

        # Check firewall health, privacy profile, and capabilities in JSON
        cloak doctor --json
        cloak status --json
        cloak capabilities --json
        """,
        highlights: [
          "Raw upstream provider keys never enter agent environment variables or child processes.",
          "Pre-send secret checks return `HTTP 400 secret_blocked` with `0 bytes sent` upstream.",
          "OpenRouter hardening (`allow_fallbacks: false`, stripped attribution headers, `:zdr` filtering) applies uniformly to desktop chat and every connected coding agent."
        ]
      },
      honest_notes: [
        "Use OpenRouter or direct provider APIs directly inside production web backends, CI runners, and cloud workers where a personal desktop app does not run.",
        "Cloak protects traffic routed through Cloak; any script that still holds a raw API key directly bypasses Cloak's firewall and spend limits."
      ],
      related_links: [
        {"Hardened OpenRouter docs in Cloak", "/docs/cloak/cloud/openrouter"},
        {"Private Data Mask & Spend Guardrails docs", "/docs/cloak/firewall"},
        {"Cloud AI Overview (all 19 routes)", "/docs/cloak/cloud"}
      ]
    }
  ]

  @by_slug Map.new(@comparisons, &{&1.slug, &1})

  @doc "Canonical index path for Cloak comparisons."
  def index_path, do: "/cloak/vs"

  @doc "Canonical path for one comparison."
  def comparison_path(slug), do: "/cloak/vs/#{slug}"

  @doc "Canonical standalone Markdown path for one comparison."
  def markdown_path(slug), do: "/cloak/vs/#{slug}.md"

  @doc "All supported filter categories for `/cloak/vs`."
  def categories, do: @categories

  @doc "Landscape capability matrix columns for `/cloak/vs`."
  def landscape_columns, do: @landscape_columns

  @doc "Returns all ordered Cloak comparisons."
  def all, do: @comparisons

  @doc "Returns all comparison slugs."
  def slugs, do: Enum.map(@comparisons, & &1.slug)

  @doc "Filters comparisons by category id (`all`, `local`, `cloud`, `wallet`)."
  def filter("all"), do: @comparisons
  def filter(nil), do: @comparisons
  def filter(""), do: @comparisons

  def filter(category) do
    case Enum.filter(@comparisons, &(&1.category == category)) do
      [] -> @comparisons
      matched -> matched
    end
  end

  @doc "Normalizes a category query param against supported categories."
  def normalize_category(category) when is_binary(category) do
    if Enum.any?(@categories, &(&1.id == category)), do: category, else: "all"
  end

  def normalize_category(_), do: "all"

  @doc "Fetches a comparison by slug."
  def fetch(slug) when is_binary(slug), do: Map.fetch(@by_slug, slug)
  def fetch(_), do: :error

  @doc "Returns `{prev, next}` sibling comparisons for bottom-of-page navigation."
  def neighbors(slug) do
    idx = Enum.find_index(@comparisons, &(&1.slug == slug)) || 0
    prev = if idx > 0, do: Enum.at(@comparisons, idx - 1), else: nil
    next = Enum.at(@comparisons, idx + 1)
    {prev, next}
  end

  @doc "Table-of-contents entries for a comparison detail page."
  def toc(comp) do
    [
      %{id: "quick-verdict", title: "Quick verdict"},
      %{id: "where-alternative-shines", title: "Where #{comp.competitor} shines"},
      %{id: "architecture-comparison", title: "Side-by-side comparison"},
      %{id: "combination-journeys", title: "How the pieces work together"},
      %{id: "agent-drivable", title: "Built for agents"},
      %{id: "honest-limits", title: "Tradeoffs and limits"}
    ]
  end

  @doc "Builds Ask AI (`Claude` / `ChatGPT`) links matching `/cloak/guides` and `/docs`."
  def ask_ai_links(comp) do
    md_url = PublicDocuments.url(markdown_path(comp.slug))

    prompt =
      "Read #{md_url} and give me an honest assessment of whether #{comp.competitor}, " <>
        "Regents Cloak, or using both together fits my workflow best."

    encoded = URI.encode_www_form(prompt)

    %{
      claude: "https://claude.ai/new?q=" <> encoded,
      chatgpt: "https://chatgpt.com/?q=" <> encoded
    }
  end

  @doc "Returns Cloak's own capability cells for the hub landscape table."
  def cloak_landscape do
    %{
      local_ai: {:yes, "MLX + llama.cpp"},
      private_cloud: {:yes, "18 private cloud routes"},
      agent_firewall: {:yes, "Secret firewall + caps"},
      private_wallet: {:yes, "Private pools + x402"},
      local_work: {:yes, "Idle earn + paid tasks"},
      agent_drivable: {:yes, "CLI + 85 MCP tools"}
    }
  end

  @doc "Markdown index for `/cloak/vs` (`Accept: text/markdown` or `/cloak/vs.md`)."
  def index_markdown do
    origin = RegentsWeb.Endpoint.url()
    rel = Cloak.release_checksums()
    beta = Cloak.mac_beta_release()

    rows =
      Enum.map_join(@comparisons, "\n", fn c ->
        "- **[#{c.title}](#{origin}#{comparison_path(c.slug)})** (`#{c.category_label}`) — #{c.tagline} ([Markdown](#{origin}#{markdown_path(c.slug)}))\n" <>
          "  - Choose #{c.competitor}: #{c.verdict_competitor}\n" <>
          "  - Choose Cloak: #{c.verdict_cloak}"
      end)

    """
    ---
    title: "Compare Regents Cloak vs. Alternatives"
    canonical: "#{origin}/cloak/vs"
    markdown: "#{origin}/cloak/vs.md"
    cloak_stable: "#{rel.tag}"
    cloak_mac_beta: "#{beta.tag}"
    capabilities_manifest: "#{origin}/cloak/capabilities.json"
    ---

    # How Regents Cloak Compares

    > Plain-English comparisons between **Regents Cloak** (`#{rel.tag}` Stable · `#{beta.tag}` Mac Beta · MIT open source) and focused tools across local AI, agent desktops, web platforms, and privacy wallets.

    Focused tools are often lighter or deeper at one job. Cloak brings **offline local AI**, **private cloud models**, a **coding-agent secret firewall (`127.0.0.1:8742`)**, **self-custodial wallets**, **local earning**, and **CLI + 85 MCP tools** into one desktop app—while working alongside local servers (`Llama.app`, `Ollama`, `LM Studio`), `Unsloth` exports, `Hermes Desktop` (+ plugins), official company platforms (protocol CLIs, MCP, WebMCP), and hardened `OpenRouter`.

    ## Comparisons

    #{rows}

    ## Verify Live Capability Status

    - Machine-readable capability manifest (`implemented` vs. `enforced`): #{origin}/cloak/capabilities.json
    - Trust, Receipts & 5-stage external audit roadmap: #{origin}/docs/cloak/trust-and-receipts
    - Hardware benchmarks (`cloak-bench/1`): #{origin}/cloak/benchmarks
    - Download hub (macOS, Windows, Linux): #{origin}/cloak/download
    """
  end

  @doc "Standalone Markdown with YAML frontmatter for `/cloak/vs/:slug.md` and Copy for Agent."
  def markdown(comp) do
    origin = RegentsWeb.Endpoint.url()
    rel = Cloak.release_checksums()
    beta = Cloak.mac_beta_release()

    strengths =
      Enum.map_join(comp.competitor_strengths, "\n", fn s ->
        "- **#{s.title}:** #{s.detail}"
      end)

    matrix_rows =
      Enum.map_join(comp.matrix, "\n", fn row ->
        "| #{row.dimension} | #{row.competitor} | #{row.cloak} |"
      end)

    journeys =
      Enum.map_join(comp.journeys, "\n\n", fn j ->
        steps =
          j.steps
          |> Enum.with_index(1)
          |> Enum.map_join("\n", fn {st, idx} ->
            "#{idx}. **#{st.pillar} — #{st.action}:** #{st.detail}"
          end)

        """
        ### #{j.title}

        #{j.setup}

        #{steps}

        **Result:** #{j.outcome}
        """
        |> String.trim()
      end)

    highlights = Enum.map_join(comp.agent_angle.highlights, "\n", &"- #{&1}")
    notes = Enum.map_join(comp.honest_notes, "\n", &"- #{&1}")

    related =
      Enum.map_join(comp.related_links, "\n", fn {label, href} ->
        "- [#{label}](#{origin}#{href})"
      end)

    """
    ---
    title: "#{comp.title}"
    slug: "#{comp.slug}"
    category: "#{comp.category_label}"
    canonical: "#{origin}#{comparison_path(comp.slug)}"
    markdown: "#{origin}#{markdown_path(comp.slug)}"
    cloak_stable: "#{rel.tag}"
    cloak_mac_beta: "#{beta.tag}"
    capabilities_manifest: "#{origin}/cloak/capabilities.json"
    ---

    # #{comp.title}

    > #{comp.tagline}

    ## Quick Verdict

    - **Choose #{comp.competitor} if:** #{comp.verdict_competitor}
    - **Choose Regents Cloak if:** #{comp.verdict_cloak}
    - **Can you use them together?** #{comp.works_together}

    ## Where #{comp.competitor} Shines

    #{strengths}

    ## Side-by-Side Comparison

    | Surface | #{comp.competitor} | Regents Cloak (`#{rel.release}` Stable · `#{beta.tag}` Beta) |
    | :--- | :--- | :--- |
    #{matrix_rows}

    ## How the Pieces Work Together

    #{journeys}

    ## Built for Agents

    #{comp.agent_angle.summary}

    ```bash
    #{String.trim(comp.agent_angle.commands)}
    ```

    #{highlights}

    ## Tradeoffs and Limits

    #{notes}

    - Inspect live `implemented` vs. `enforced` status tiers: #{origin}/cloak/capabilities.json
    - Formal scope (47 TLA+ models / 219 configs, 13 Lean 4 theorems, 6 Z3 checks) & audit roadmap: #{origin}/docs/cloak/trust-and-receipts

    ## Next Steps

    #{related}
    - [All Cloak comparisons](#{origin}/cloak/vs)
    - [Download Regents Cloak](#{origin}/cloak/download)
    """
  end
end
