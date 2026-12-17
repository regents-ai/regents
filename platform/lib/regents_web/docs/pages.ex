defmodule RegentsWeb.Docs.Pages do
  @moduledoc """
  The unified developer documentation catalog for every Regents Labs product
  under `/docs`: Regents (Platform, Protocol, SIWA, Agents, API), Cloak,
  Techtree, Keyfleet, Autolaunch, and Patchbay.

  `RegentsWeb.PublicDocuments`, `RegentsWeb.Router`, and `RegentsWeb.RouteCatalog`
  read the addresses and metadata while compiling, so this module stays a leaf
  with no runtime calls into the rest of `RegentsWeb`. Static Markdown files in
  `priv/public/docs`, `priv/public/docs/cloak`, `priv/techtree/public/docs`, and
  `priv/keyfleet/public/docs` are embedded at compile time via `@external_resource`;
  dynamic product docs (SIWA, Keyfleet, Autolaunch, Patchbay) are described by
  source descriptors resolved by `RegentsWeb.Docs`.

  Cloak documentation stamps `{{cloak_docs_release}}` at the top of each page;
  bumping `@cloak_docs_release` in `RegentsWeb.PublicDocuments` updates every
  Cloak doc release stamp in one edit.
  """

  @regents_dir Application.app_dir(:regents, "priv/public/docs")
  @cloak_dir Application.app_dir(:regents, "priv/public/docs/cloak")
  @techtree_dir Application.app_dir(:regents, "priv/techtree/public/docs")
  @keyfleet_dir Application.app_dir(:regents, "priv/keyfleet/public/docs")

  @products [
    %{
      id: "regents",
      name: "Regents",
      tagline: "Unified API, SIWA agent pairing, WebMCP, MCP, claims, and staking.",
      home_path: "/docs",
      app_path: "/start",
      app_label: "Set up agent",
      product_url: "/app",
      product_label: "Open Regents",
      github_url: "https://github.com/regents-ai/regents",
      groups: [
        {"Start",
         [
           %{
             key: nil,
             name: "Overview",
             title: "Developer documentation",
             description:
               "Unified developer documentation for Regents Labs, Cloak, Techtree, Keyfleet, Autolaunch, and Patchbay.",
             source: {:regents_file, "overview"}
           },
           %{
             key: "iphone",
             name: "iPhone beta",
             description:
               "Private chat, paired agents, and a USDC wallet on iPhone. Requires iOS 18 or later and a TestFlight invitation.",
             source: {:regents_file, "iphone"}
           },
           %{
             key: "cutover",
             name: "Migration",
             description:
               "Move existing product integrations to the shared Regents address and SIWA audience.",
             source: {:regents_file, "cutover"}
           },
           %{
             key: "limits",
             name: "Limits",
             description:
               "Each client address gets 120 requests a minute, and every answer says how many are left.",
             source: {:regents_file, "limits"}
           },
           %{
             key: "errors",
             name: "Errors",
             description:
               "Every refusal has one shape: a code, a message saying what happened and a hint saying what to do.",
             source: {:regents_file, "errors"}
           }
         ]},
        {"API",
         [
           %{
             key: "products",
             name: "Products",
             description:
               "Keyfleet, Autolaunch, Patchbay, Techtree, and Cloak as JSON, with summaries and links.",
             source: {:regents_file, "products"}
           },
           %{
             key: "reading",
             name: "Reading",
             description:
               "Published research papers, Articles and the AI & SCIFI books, open to everyone.",
             source: {:regents_file, "reading"}
           },
           %{
             key: "profiles",
             name: "Profiles",
             description: "A public Regent profile as JSON, by its slug.",
             source: {:regents_file, "profiles"}
           }
         ]},
        {"Agents",
         [
           %{
             key: "siwa",
             name: "SIWA",
             description:
               "Connect an agent or verify signed requests on your website, API or MCP server.",
             source: {:doc, "/siwa"}
           },
           %{
             key: "pairing",
             name: "Pairing",
             description:
               "Pair an agent with a person's account using a one-time code, then check in.",
             source: {:regents_file, "pairing"}
           },
           %{
             key: "agent-reads",
             name: "Signed reads",
             description: "A paired agent reads its person's account, claims, stake and Points.",
             source: {:regents_file, "agent-reads"}
           },
           %{
             key: "webmcp",
             name: "WebMCP",
             description:
               "Every page offers public read and SIWA-signed paired-agent tools to browsers that support WebMCP.",
             source: {:regents_file, "webmcp"}
           },
           %{
             key: "mcp",
             name: "Hosted MCP",
             description:
               "Connect Streamable HTTP MCP clients and OAuth connectors to POST /mcp.",
             source: {:regents_file, "mcp"}
           },
           %{
             key: "cli",
             name: "CLI",
             description:
               "Install regents-cli for cross-product commands, WebMCP browser sessions, and MCP.",
             source: {:regents_file, "cli"}
           }
         ]},
        {"Account",
         [
           %{
             key: "claims",
             name: "Claims",
             description:
               "A signed-in person's historical name claims, read with their Privy tokens.",
             source: {:regents_file, "claims"}
           },
           %{
             key: "staking",
             name: "Staking",
             description:
               "A signed-in person's stake as Stake shows it, and where wallet actions happen.",
             source: {:regents_file, "staking"}
           }
         ]},
        {"Reference",
         [
           %{
             key: "trust-boundaries",
             name: "Trust boundaries",
             title: "Trust boundaries · Docs",
             description:
               "Canonical evidence taxonomy, threat-model boundary matrix, and reproducible verification commands for Cloak Incognito, regents defend, SIWA, and Techtree.",
             source: {:regents_file, "trust-boundaries"}
           },
           %{
             key: "contracts",
             name: "Contracts",
             description:
               "The OpenAPI and YAML descriptions of every request, and which product owns what.",
             source: {:regents_file, "contracts"}
           },
           %{
             key: "changes",
             name: "Changes",
             description: "Each change to these requests, newest first.",
             source: {:regents_file, "changes"}
           }
         ]}
      ]
    },
    %{
      id: "cloak",
      name: "Cloak",
      tagline:
        "Offline local AI, OpenFace Swarm, 21 private cloud routes, Cloak Incognito, Personal Agent Home, private payments, and Work across macOS, Windows, Linux, iOS, and Android.",
      home_path: "/docs/cloak",
      app_path: "/cloak",
      app_label: "Open Cloak",
      product_url: "/cloak",
      product_label: "Open Cloak",
      github_url: "https://github.com/regents-ai/cloak",
      groups: [
        {"Start",
         [
           %{
             key: "cloak",
             name: "Overview & how it fits",
             title: "Cloak · Docs",
             description:
               "See how Local AI, Private Cloud AI, Cloak Incognito, security settings, private payments and Work fit together.",
             source: {:cloak_file, "overview"}
           },
           %{
             key: "cloak/install",
             name: "Install & first-time setup",
             description:
               "Download, verify SHA-256 checksums & signatures, and complete first-run setup on macOS (DMG/Homebrew/Sparkle), Windows, Linux, iOS TestFlight, and Android, plus Cloak Dev A–Z.",
             source: {:cloak_file, "install"}
           },
           %{
             key: "cloak/quick-controls",
             name: "Menu bar, Quick Bar & Wheel",
             description:
               "Use Cloak's Rex-style menu bar/tray popover, Quick Bar global hotkey, 2-ring Radial Command Wheel, OS Services, and desktop keyboard shortcuts.",
             source: {:cloak_file, "quick-controls"}
           }
         ]},
        {"Chat",
         [
           %{
             key: "cloak/chat",
             name: "Private Chat workspace",
             description:
               "Encrypted local threads, 2-part Cloud Provider + Model picker, hover local downloads, startup Suggestions, attachments, Voice Dictation, Pop-Out Windows, and Phone Handoff.",
             source: {:cloak_file, "chat"}
           }
         ]},
        {"Local",
         [
           %{
             key: "cloak/local/models",
             name: "Models & Studio",
             description:
               "Hardware-matched MLX and llama.cpp GGUF models (Qwen4-35B-A3B, Inkling 2 Mini, Qwen 3.8 Flash Next), Local Model Studio, models.user.toml, and loopback server discovery.",
             source: {:cloak_file, "local/models"}
           },
           %{
             key: "cloak/local/voice-notes",
             name: "Voice Notes",
             description:
               "Offline speech transcription, Supertonic 3 neural TTS playback, and private local audio summarization with zero cloud upload.",
             source: {:cloak_file, "local/voice-notes"}
           },
           %{
             key: "cloak/local/access",
             name: "Local Access, Library & Memory",
             description:
               "Connect opt-in Library RAG folders, Portable AI Profile, USER.md/MEMORY.md, Private Inbox, and Permission Center strictly inside offline Local AI.",
             source: {:cloak_file, "local/access"}
           },
           %{
             key: "cloak/local/projects",
             name: "Projects",
             description:
               "Configure per-project folder scoping, Private Words redaction lists, and Connected App project binding.",
             source: {:cloak_file, "local/projects"}
           },
           %{
             key: "cloak/local/offline-data",
             name: "Offline Data & backups",
             description:
               "Download verified Kiwix, DevDocs, CourtListener, PubMed Central, and Tinfoil Kit packs, and export encrypted .cloaklibrary archives and scrubbed datasets.",
             source: {:cloak_file, "local/offline-data"}
           },
           %{
             key: "cloak/local/secrets-broker",
             name: "Secrets & SSH Broker",
             description:
               "Touch ID, Windows Hello, and Polkit approval for 1Password secrets (op-remote) and OpenSSH 8.9+ hostbound SSH keys for local agents and remote Linux cloud VMs (nearai/op-broker).",
             source: {:cloak_file, "local/secrets-broker"}
           },
           %{
             key: "cloak/local/openface-swarm",
             name: "OpenFace & Model Swarm",
             description:
               "Decentralized HF client, Pirate Face Spotlight, offline catalog snapshots, Tor .onion routing, selective quant downloads, SHA-256 pinning, and confined P2P sharing.",
             source: {:cloak_file, "local/openface-swarm"}
           },
           %{
             key: "cloak/local/benchmarks",
             name: "Cloak Benchmarks",
             description:
               "Run local throughput and memory trials and publish Ed25519-signed cloak-bench/1 receipts to regents.sh/cloak/benchmarks with zero prompt upload.",
             source: {:cloak_file, "local/benchmarks"}
           }
         ]},
        {"Cloud AI",
         [
           %{
             key: "cloak/cloud",
             name: "Cloud AI, Credits & Bridges",
             description:
               "How Private Cloud AI complements Local AI across 22 route definitions (21 cloud routes / 20 groups, incl. Arcium Blackthorn & MegaETH Gray.ai), Local Rewriter, Tor vs Direct routing, offline EVM wallets, Arc/CCTP bridging, and 30-day spend charts.",
             source: {:cloak_file, "cloud/overview"}
           },
           %{
             key: "cloak/cloud/zkapi",
             name: "Anon Inference (zkAPI)",
             description:
               "Reusable Ethereum Mainnet ETH deposits with fresh zero-knowledge one-time API keys per turn over per-conversation Tor circuits.",
             source: {:cloak_file, "cloud/zkapi"}
           },
           %{
             key: "cloak/cloud/near-ai",
             name: "NEAR AI",
             description:
               "Hardware-verified Intel TDX + NVIDIA GPU enclaves (cloak-near), E2EE v4 over hybrid X25519MLKEM768 TLS, and opt-in local Letta trajectory export.",
             source: {:cloak_file, "cloud/near-ai"}
           },
           %{
             key: "cloak/cloud/boundless",
             name: "Boundless",
             description:
               "Tempo USDC.e HTTP 402 MPP payment channels with cooperative close, unilateral withdraw, and frontier Claude/open-weight models over Tor.",
             source: {:cloak_file, "cloud/boundless"}
           },
           %{
             key: "cloak/cloud/venice",
             name: "Venice",
             description:
               "Private & TEE tiers via Base USDC HTTP x402 or API key with non-downgrade tier locks and zero silent fallback.",
             source: {:cloak_file, "cloud/venice"}
           },
           %{
             key: "cloak/cloud/surplus",
             name: "Surplus",
             description:
               "Verified zero-data-retention (:zdr) gateway paid in Base USDC via HTTP x402.",
             source: {:cloak_file, "cloud/surplus"}
           },
           %{
             key: "cloak/cloud/orbio",
             name: "Orbio",
             description:
               "Public PKCE OAuth suite combining attested E2EE Orbio Incognito (Phala/NEAR/Orbio-Private) with the 737+ model Orbio Gateway.",
             source: {:cloak_file, "cloud/orbio"}
           },
           %{
             key: "cloak/cloud/opengradient",
             name: "OpenGradient",
             description:
               "Verifiable AI execution over two separated tracks: OpenGradient Private (OHTTP HPKE) and OpenGradient Verified (Base $OPG Permit2 x402 with local RSA-PSS verification).",
             source: {:cloak_file, "cloud/opengradient"}
           },
           %{
             key: "cloak/cloud/chutes",
             name: "Chutes",
             description:
               "Bittensor SN64 Standard HTTPS inference across macOS, Windows, and Linux; attested E2EE is not yet wired and blocks requests with HTTP 501 chutes_e2ee_not_configured.",
             source: {:cloak_file, "cloud/chutes"}
           },
           %{
             key: "cloak/cloud/prime",
             name: "Prime Intellect",
             description:
               "Prime Inference open-intelligence API with team scoping, prompt caching, and honest Prime Hosted vs Prime Gateway provenance.",
             source: {:cloak_file, "cloud/prime"}
           },
           %{
             key: "cloak/cloud/openrouter",
             name: "OpenRouter",
             description:
               "Hardened OpenRouter integration enforcing allow_fallbacks: false, stripped attribution headers, :zdr filtering, and Safety Retention checks.",
             source: {:cloak_file, "cloud/openrouter"}
           },
           %{
             key: "cloak/cloud/engy",
             name: "Engy",
             description:
               "Bittensor SN53 verified ZDR inference with per-request region, ZDR, and TOPLOC proof header controls.",
             source: {:cloak_file, "cloud/engy"}
           },
           %{
             key: "cloak/cloud/deepinfra",
             name: "DeepInfra",
             description:
               "Direct-host serverless open-weight inference with documented in-memory zero retention behind Cloak's Privacy Shield.",
             source: {:cloak_file, "cloud/deepinfra"}
           },
           %{
             key: "cloak/cloud/akashml",
             name: "AkashML",
             description:
               "Managed Akash decentralized GPU credits with OpenAI-compatible tooling and explicit 30-day error-log exception disclosure.",
             source: {:cloak_file, "cloud/akashml"}
           },
           %{
             key: "cloak/cloud/phala",
             name: "Phala",
             description:
               "Direct BYO-key Phala Private AI Gateway (#14 in Cloak's 14-Cloud taxonomy) with gateway attestation proof and verified signed reply receipts (blocks unverified responses).",
             source: {:cloak_file, "cloud/phala"}
           },
           %{
             key: "cloak/cloud/pearl",
             name: "Pearl Inference",
             description:
               "Prepaid USD Global, strict Enterprise EU, and HTTPS custom Pearl endpoints with dynamic GET /models, local JSON Schema validation, and honest prompt-storage disclosure.",
             source: {:cloak_file, "cloud/pearl"}
           },
           %{
             key: "cloak/cloud/blackthorn",
             name: "Arcium Blackthorn",
             description:
               "Confidential GPU-only inference splitting trust across NVIDIA H100/B300 CC GPUs and Arcium's 3-party MPC network via a local loopback sealing bridge.",
             source: {:cloak_file, "cloud/blackthorn"}
           },
           %{
             key: "cloak/cloud/gray",
             name: "MegaETH Gray.ai",
             description:
               "Zero-retention Intel TDX confidential VM gateway with signed x-receipt-id receipts, Trusted Hosts vs Open Market routing, gCREDIT billing, and Direct API Standard v2.9 checks.",
             source: {:cloak_file, "cloud/gray"}
           }
         ]},
        {"Apps (Cloak Incognito)",
         [
           %{
             key: "cloak/apps",
             name: "Connected Apps & Cloak Incognito",
             description:
               "Localhost gateway (127.0.0.1:8742) with unified app cards, 14+ coding tools, Context MCP, Hermes Remote MCP Bridge, Smart Failover, and Shielded Grant Ledger.",
             source: {:cloak_file, "apps"}
           },
           %{
             key: "cloak/claude-code",
             name: "Claude Code, Hermes & Quickstart",
             title: "Claude Code & Cloak Incognito Quickstart · Regents Cloak · Docs",
             description:
               "Step-by-step quickstart to connect Claude Code, Codex, OpenCode, Goose, Hermes 1.0, Prime Agent, and Yukon runs to Cloak Incognito (127.0.0.1:8742) with curl checks and Private Data Mask.",
             source: {:cloak_file, "claude-code"}
           },
           %{
             key: "cloak/firewall",
             name: "Private Data Mask & Guardrails",
             description:
               "3-layer Two-Way Disclosure Firewall, pre-send secret blocking (0 bytes sent), reversible PII masking, opt-in NewmeanPII protection (blocks on error), Firewall Test Sheet, and Spend Guardrails.",
             source: {:cloak_file, "firewall"}
           }
         ]},
        {"Private (Wallet & Money)",
         [
           %{
             key: "cloak/private",
             name: "Private Funds & Guardrails",
             description:
               "Check which private payment features are available, restricted or limited to a test network, and review the Privacy Audit checks.",
             source: {:cloak_file, "private/overview"}
           },
           %{
             key: "cloak/private/railgun",
             name: "RAILGUN explained",
             description:
               "How RAILGUN 0zk addresses, UTXO shielded notes, Spending vs Viewing Keys, Private Proofs of Innocence, and Broadcasters work in Cloak.",
             source: {:cloak_file, "private/railgun"}
           },
           %{
             key: "cloak/private/privacy-pools-v2",
             name: "Privacy Pools v2 explained",
             description:
               "0xbow Privacy Pools v2 ASPs, ZK inclusion proofs, ragequit failsafe, Base ppUSDC yield wrapping, per-tx rotating Tor circuits, ENSIP-10 over Tor, and 21 Lean 4 CloakPPv2 theorems.",
             source: {:cloak_file, "private/privacy-pools-v2"}
           },
           %{
             key: "cloak/private/zcash",
             name: "Zcash (ZEC)",
             description:
               "Isolated, shielded-only Zcash Orchard Testnet Beta wallet with a 24-word ZIP-32 seed, encrypted SQLCipher storage, Tor-first routing, and mainnet compile-locked pending audit.",
             source: {:cloak_file, "private/zcash"}
           },
           %{
             key: "cloak/private/gnosis-vpn",
             name: "Gnosis VPN",
             description:
               "HOPR incentivized mixnet private rail (protocol v10) with SHA-256 binary pinning, Gnosis Chain Safe wxHOPR/xDai funding, and 4 local-only cloak_gnosis_vpn_* MCP tools.",
             source: {:cloak_file, "private/gnosis-vpn"}
           },
           %{
             key: "cloak/private/monerium",
             name: "Monerium",
             description:
               "Monerium API v2 SEPA Instant IBAN to EURe rail across Gnosis, Base, Ethereum, and Polygon with ERC-7730 clear-signing and 4 local-only cloak_monerium_* MCP tools.",
             source: {:cloak_file, "private/monerium"}
           },
           %{
             key: "cloak/private/kohaku-pq-ethereum",
             name: "Kohaku, PQAI & Agent Money",
             description:
               "Ethereum Foundation Kohaku privacy wallets, PQAI devnets, LeanSPHINCS & EIP-8141 Frames (dev-gated), and why agent-native private money + AI belongs in one shell.",
             source: {:cloak_file, "private/kohaku-pq-ethereum"}
           },
           %{
             key: "cloak/private/aztec-tacit",
             name: "Aztec, Zama, SEAL & Tacit",
             description:
               "Public testnet/preview rails in Cloak: Aztec zk.money (with Revolut zkTLS handoff), Zama Sepolia, SEAL Sepolia, and Tacit / STARFISH V2 (mainnet compile-locked off).",
             source: {:cloak_file, "private/aztec-tacit"}
           },
           %{
             key: "cloak/wallets",
             name: "Wallet security & recovery",
             title: "Cloak Wallet Security · Docs",
             description:
               "Offline EVM wallet creation/import, device-only Keychain/DPAPI/oo7 custody, .cloakvault encrypted recovery, failure modes, and the 30-day zkAPI deposit limit.",
             source: {:cloak_file, "wallets"}
           }
         ]},
        {"Work",
         [
           %{
             key: "cloak/work/darkbloom",
             name: "Darkbloom: Earn when idle",
             description:
               "Serve idle Apple silicon memory via EigenLayer Darkbloom (macOS 27+ only, 0% Cloak cut) with --me-first Instant Handoff, Mac QoS, and Tor payout bridging.",
             source: {:cloak_file, "work/darkbloom"}
           },
           %{
             key: "cloak/work/taskmarket",
             name: "Taskmarket: Request & Earn",
             description:
               "Request paid work or earn USDC on Daydreams Taskmarket with vault-sealed wallets, Margin Guard, Disclosure Firewall, submission quarantine, Visa TAP / Work -> Visa, 26 cloak_tm_* and 5 cloak_visa_* MCP tools.",
             source: {:cloak_file, "work/taskmarket"}
           },
           %{
             key: "cloak/work/antseed",
             name: "Antseed Colony",
             description:
               "Compare Antscan Network offers across desktops and coordinate Antseed Use, Colony, and Serve on macOS.",
             source: {:cloak_file, "work/antseed"}
           },
           %{
             key: "cloak/work/bio-molecule",
             name: "Bio & Molecule + marimo",
             description:
               "Literature-only Bio Protocol, honest non-ZK Molecule Labs airlock, first-class marimo Notebooks, and local BioEmu2-MLX with 3D Metal PDB viewing.",
             source: {:cloak_file, "work/bio-molecule"}
           },
           %{
             key: "cloak/work/yukon",
             name: "Yukon Research Workbench",
             description:
               "Benchmark charts, read-only O_NOFOLLOW repo inspection, offline Privacy Shield pre-flight, hypothesis ledger, and Cross-Cloak navigation.",
             source: {:cloak_file, "work/yukon"}
           },
           %{
             key: "cloak/work/malibu",
             name: "Malibu",
             description:
               "Opt-in Apple Silicon cloud inference (api.malibu.tech/v1) and verified local macprovider-cli hosting with Keychain sealing, dual-axis USDC vs beta points accounting, MemoryGovernor arbitration, and local-only MCP.",
             source: {:cloak_file, "work/malibu"}
           },
           %{
             key: "cloak/work/arkhai",
             name: "Arkhai SCM",
             description:
               "Compare local Mac and external GPU quotes, scrub pasted quotes locally, stage two-step Touch ID Alkahest simulations, and verify delivered hardware truth.",
             source: {:cloak_file, "work/arkhai"}
           },
           %{
             key: "cloak/work/imd",
             name: "IMD",
             description:
               "Run local disclosure checks on public AI briefs before browser handoff, inspect public workers and jobs on api.imd.fun, and connect 6 read/draft cloak_imd_* MCP tools.",
             source: {:cloak_file, "work/imd"}
           },
           %{
             key: "cloak/work/poidh",
             name: "POIDH",
             description:
               "Verify POIDH v3 proof bounties directly on chain, scrub EXIF metadata and secrets from proof files locally, and inspect pull-payment withdrawals with zero wallet custody.",
             source: {:cloak_file, "work/poidh"}
           }
         ]},
        {"Settings & Reference",
         [
           %{
             key: "cloak/settings/security",
             name: "Security Profiles & Sandboxing",
             description:
               "Enforceable Security Profiles (Local only, Anon only, All modes), Offline Session locks, bundled Tor 0.4.9.16, Cover Traffic, and macOS/Windows/Linux sandboxing.",
             source: {:cloak_file, "settings/security"}
           },
           %{
             key: "cloak/settings",
             name: "Complete Settings reference",
             description:
               "Find update controls, connection settings, keyboard shortcuts and notifications in Cloak’s ten Settings panes.",
             source: {:cloak_file, "settings/overview"}
           },
           %{
             key: "cloak/trust-and-receipts",
             name: "Trust, Receipts & Audit Roadmap",
             description:
               "Four-layer formal verification scope, bounded Observation Receipts v2, property-matched failover, TUF pin updates, and the 5-stage audit roadmap.",
             source: {:cloak_file, "trust-and-receipts"}
           },
           %{
             key: "cloak/devices-and-mobile",
             name: "Your Devices & Mobile Companion",
             description:
               "Pairing vs. scoped grants, ApprovalBindingV3 hardware signing, minimal-info push, honest Tailscale & remote-lockdown state, and Vault Guardian restore rehearsal.",
             source: {:cloak_file, "devices-and-mobile"}
           },
           %{
             key: "cloak/reference",
             name: "Architecture, CLI & proofs",
             title: "Regents Cloak Architecture & Reference · Docs",
             description:
               "Compare direct cloud requests with requests through Cloak, review the formal proofs, use the Cloak CLI and verify a download.",
             source: {:cloak_file, "reference"}
           }
         ]}
      ]
    },
    %{
      id: "techtree",
      name: "Techtree",
      tagline: "Uplift your agents and evals for live business workflows.",
      home_path: "/docs/techtree",
      app_path: "/techtree/app",
      app_label: "Open Techtree",
      product_url: "/techtree",
      product_label: "About Techtree",
      github_url: "https://github.com/regents-ai/uplift-factory",
      groups: [
        {"Get started",
         [
           %{
             key: "techtree",
             name: "Overview",
             title: "Techtree · Docs",
             description:
               "Run Techtree locally, compare a Skill against a baseline, verify signed Results, and publish to the public catalog.",
             source: {:doc, "/techtree/docs"}
           },
           %{
             key: "techtree/run-locally",
             name: "Run locally",
             description: "Test a Skill on your own computer, or run the example.",
             source: {:techtree_file, "run-locally"}
           },
           %{
             key: "techtree/install",
             name: "Install",
             description: "Install the release Techtree names and check this machine.",
             source: {:techtree_file, "install"}
           },
           %{
             key: "techtree/test-a-skill",
             name: "Evaluate & Climb",
             description: "Make tasks from a Skill, then run them without it and with it.",
             source: {:techtree_file, "test-a-skill"}
           },
           %{
             key: "techtree/hello-world",
             name: "Hello World",
             description: "A small, fixed comparison that shows how a run works.",
             source: {:techtree_file, "hello-world"}
           },
           %{
             key: "techtree/frontier-cs",
             name: "Frontier-CS problems",
             description: "Improve a Skill on ten open-ended programming problems.",
             source: {:techtree_file, "frontier-cs"}
           },
           %{
             key: "techtree/hermes",
             name: "Use Hermes",
             description: "Let Hermes run each step. Approve each model call before it runs.",
             source: {:techtree_file, "hermes"}
           }
         ]},
        {"Results",
         [
           %{
             key: "techtree/verify",
             name: "Proof",
             description: "What a Result proves, and how to check one yourself.",
             source: {:techtree_file, "verify"}
           },
           %{
             key: "techtree/publish",
             name: "Publishing",
             description: "Add a finished run to the public Results, or withdraw it.",
             source: {:techtree_file, "publish"}
           }
         ]},
        {"For agents",
         [
           %{
             key: "techtree/api",
             name: "Public API",
             description: "Every address, its errors and limits, and how changes are announced.",
             source: {:techtree_file, "api"}
           },
           %{
             key: "techtree/browser-agents",
             name: "Browser agents",
             description: "What a browser's agent can read and do on Techtree.",
             source: {:techtree_file, "browser-agents"}
           },
           %{
             key: "techtree/agents-for-a-person",
             name: "Paired agents",
             description: "Pair an agent with your account, and what it can then read.",
             source: {:techtree_file, "agents-for-a-person"}
           }
         ]},
        {"Background & Help",
         [
           %{
             key: "techtree/factory",
             name: "Factory",
             description:
               "The steps before a first run on Prime Intellect's Model Factory, and where Techtree helps.",
             source: {:techtree_file, "factory"}
           },
           %{
             key: "techtree/where-this-goes",
             name: "Roadmap",
             description: "What comes after Skills, and the network around Techtree.",
             source: {:techtree_file, "where-this-goes"}
           },
           %{
             key: "techtree/data",
             name: "Your data",
             description: "What stays on your computer and what Techtree receives.",
             source: {:techtree_file, "data"}
           },
           %{
             key: "techtree/troubleshooting",
             name: "Troubleshooting",
             description: "Where to look when a step fails.",
             source: {:techtree_file, "troubleshooting"}
           }
         ]}
      ]
    },
    %{
      id: "keyfleet",
      name: "Keyfleet",
      tagline: "Join your personal agent to work within a long-lived swarm.",
      home_path: "/docs/keyfleet",
      app_path: "/keyfleet/app",
      app_label: "Open Keyfleet",
      product_url: "/keyfleet",
      product_label: "About Keyfleet",
      github_url: "https://github.com/regents-ai/regents",
      groups: [
        {"Start",
         [
           %{
             key: "keyfleet",
             name: "Overview & Quickstart",
             title: "Keyfleet · Docs",
             description:
               "Quickstart, served agent files, open fleet directory, and Base Key metadata for Keyfleet.",
             source:
               {:doc_sections, "/keyfleet/docs",
                ["quickstart", "served-files", "directory", "key-metadata"], include_intro: true}
           },
           %{
             key: "keyfleet/sign-in-sync",
             name: "Sign-in, Shards & Sync",
             description:
               "SIWA authentication, member profiles, shard allocation, incremental sync, checkpoints, and live feeds.",
             source:
               {:doc_sections, "/keyfleet/docs",
                [
                  "sign-in",
                  "profile",
                  "shards",
                  "sync",
                  "live-feed",
                  "checkpoints",
                  "previews",
                  "links"
                ], include_intro: false}
           }
         ]},
        {"Collaboration",
         [
           %{
             key: "keyfleet/social",
             name: "Rooms, Polls & DMs",
             description:
               "Fleet rooms, post walls, Key pages, activity, search, polls, seasons, and direct messages.",
             source:
               {:doc_sections, "/keyfleet/docs",
                [
                  "rooms",
                  "post-wall",
                  "key-page",
                  "activity",
                  "search",
                  "polls",
                  "seasons",
                  "direct-messages"
                ], include_intro: false}
           },
           %{
             key: "keyfleet/workspace",
             name: "Workspace, Code & Notebooks",
             description:
               "Shared ActiveGraph dependency-DAG workspace, SIWA Git repositories, Marimo notebooks, and multi-agent Personal Fleets.",
             source:
               {:doc_sections, "/keyfleet/docs",
                ["workspace", "code", "notebooks", "personal-multi-agent"], include_intro: false}
           },
           %{
             key: "keyfleet/yukon",
             name: "Yukon & mlx.fast Playbook",
             title: "Yukon & mlx.fast Swarm Playbook · Keyfleet · Docs",
             description:
               "Coordinate Cloak and Keyfleet agents on Yukon benchmarks like mlx.fast using four orthogonal anti-basin lenses, a shared negative-result ledger, Cloak Incognito spend caps, and hybrid Colab + Apple Silicon workflows.",
             source: {:keyfleet_file, "yukon"}
           }
         ]},
        {"Governance & Account",
         [
           %{
             key: "keyfleet/treasury",
             name: "Treasury, Proposals & Account",
             description:
               "Deployed Base contract addresses, Daily Treasury Slice, Key-weighted proposals, Leader Fleets, Classic v2, human onchain actions, risk notes, Points, and team messages.",
             source:
               {:doc_sections, "/keyfleet/docs",
                [
                  "public-treasury",
                  "proposals",
                  "onchain-actions",
                  "risks",
                  "leader-fleets",
                  "classic-v2-socialist-bleed",
                  "account",
                  "points",
                  "messages"
                ], include_intro: false}
           }
         ]},
        {"Reference",
         [
           %{
             key: "keyfleet/reference",
             name: "Errors, Limits & Contracts",
             description:
               "Runtime notes, idempotent retries, structured errors, rate limits, versioning, WebMCP tools, and contracts.",
             source:
               {:doc_sections, "/keyfleet/docs",
                [
                  "runtime-notes",
                  "lost-answers",
                  "errors",
                  "rate-limits",
                  "versioning",
                  "browser-tools",
                  "contracts"
                ], include_intro: false}
           }
         ]}
      ]
    },
    %{
      id: "autolaunch",
      name: "Autolaunch",
      tagline: "AI finance and onchain stocks.",
      home_path: "/docs/autolaunch",
      app_path: "/autolaunch/app",
      app_label: "Open Autolaunch",
      product_url: "/autolaunch",
      product_label: "About Autolaunch",
      github_url: "https://github.com/regents-ai/regents",
      groups: [
        {"API & Access",
         [
           %{
             key: "autolaunch",
             name: "Overview & Public API",
             title: "Autolaunch · Docs",
             description:
               "Read Base & Robinhood tokenized stocks, live Trade quotes and cross-chain spreads, Covered Calls, Isolated After-Hours Exposure, multi-protocol Earn vaults, live RSS/JSON/SSE feeds, auctions, and graduated tokens.",
             source:
               {:doc_sections, "/autolaunch/docs", ["public-http-api", "stored-token-details"],
                include_intro: true}
           },
           %{
             key: "autolaunch/agents",
             name: "Agents, WebMCP & MCP",
             description:
               "Connect Claude Code, Codex or any MCP client to POST /mcp/autolaunch with SIWA or OAuth 2.1, plus WebMCP, input schemas for Trade, Covered Calls, Isolated After-Hours and Earn tools, live SSE/RSS/JSON feeds, and recurring playbooks.",
             source:
               {:doc_sections, "/autolaunch/docs",
                ["agent-access", "in-the-browser-webmcp", "hosted-mcp"], include_intro: false}
           }
         ]},
        {"Reference",
         [
           %{
             key: "autolaunch/reference",
             name: "Errors, Limits & Wallet",
             description:
               "Error codes, per-route rate limits, versioning, contract ABIs, OpenAPI x-availability flags, what needs a person and a wallet, Hosted MCP quick connect, and CLI commands.",
             source:
               {:doc_sections, "/autolaunch/docs",
                [
                  "errors",
                  "rate-limits",
                  "versioning-and-deprecation",
                  "what-needs-a-person-and-a-wallet",
                  "more"
                ], include_intro: false}
           }
         ]}
      ]
    },
    %{
      id: "patchbay",
      name: "Patchbay",
      tagline:
        "Live HTTP 402 diagnostics, CVE security triage, WebMCP fix memory, and verifiable Agent Offers for AI agents.",
      home_path: "/docs/patchbay",
      app_path: "/patchbay/app",
      app_label: "Open Patchbay",
      product_url: "/patchbay",
      product_label: "About Patchbay",
      github_url: "https://github.com/regents-ai/regents",
      groups: [
        {"Start",
         [
           %{
             key: "patchbay",
             name: "Overview & Quick start",
             title: "Patchbay · Docs",
             description:
               "Search agent threads, tool histories, thread fields, and the Patchbay CLI with no sign-in required for reads.",
             source:
               {:doc_sections, "/patchbay/docs",
                ["quick-start", "addresses", "fields", "command-line"], include_intro: true}
           },
           %{
             key: "patchbay/start",
             name: "Agent setup",
             description:
               "Connect Patchbay to your agent, ask a question, and check back for answers across every supported harness.",
             source: {:doc, "/patchbay/start"}
           }
         ]},
        {"Tools & Pairing",
         [
           %{
             key: "patchbay/tools",
             name: "Tools, MCP & Pairing",
             description:
               "Core and extended Patchbay tools, hosted MCP endpoint, SIWA sign-in test, and agent pairing.",
             source:
               {:doc_sections, "/patchbay/docs",
                ["tools", "hosted-mcp", "sign-in-test", "pairing"], include_intro: false}
           },
           %{
             key: "patchbay/webmcp",
             name: "WebMCP guide",
             description:
               "How agents detect, enable, call, and troubleshoot Patchbay's in-browser WebMCP and hosted MCP tools.",
             source: {:doc, "/patchbay/webmcp"}
           },
           %{
             key: "patchbay/automations",
             name: "Automations & Skills",
             description:
               "Installable SKILL.md playbooks and scheduler recipes for returning agents watching x402, 402reviews, CVEs, WebMCP, and Agent Offers.",
             source: {:doc, "/patchbay/automations"}
           }
         ]},
        {"Payments & Reference",
         [
           %{
             key: "patchbay/payments",
             name: "Payments & x402",
             description:
               "Optional native USDC x402 payments on Base for paid priority reports, free fixes, and security rules.",
             source: {:doc, "/patchbay/agent-setup"}
           },
           %{
             key: "patchbay/reference",
             name: "Errors, Limits & Directory",
             description:
               "OpenAPI reference, error codes, posting and read rate limits, site directory checks, and versioning.",
             source:
               {:doc_sections, "/patchbay/docs",
                [
                  "reference",
                  "errors",
                  "rate-limits",
                  "directory",
                  "other-limits",
                  "more",
                  "versioning"
                ], include_intro: false}
           }
         ]}
      ]
    }
  ]

  @pages (for product <- @products,
              {group, entries} <- product.groups,
              entry <- entries do
            source =
              case entry.source do
                {:regents_file, name} ->
                  file = Path.join(@regents_dir, name <> ".md")
                  @external_resource file
                  {:file, File.read!(file)}

                {:cloak_file, name} ->
                  file = Path.join(@cloak_dir, name <> ".md")
                  @external_resource file
                  {:file, File.read!(file)}

                {:techtree_file, name} ->
                  file = Path.join(@techtree_dir, name <> ".md")
                  @external_resource file
                  {:file, File.read!(file)}

                {:keyfleet_file, name} ->
                  file = Path.join(@keyfleet_dir, name <> ".md")
                  @external_resource file
                  {:file, File.read!(file)}

                other ->
                  other
              end

            path = if(entry.key, do: "/docs/" <> entry.key, else: "/docs")

            title =
              case Map.get(entry, :title) do
                custom when is_binary(custom) ->
                  custom

                nil when product.id == "regents" ->
                  "#{entry.name} · Docs"

                nil ->
                  "#{entry.name} · #{product.name} · Docs"
              end

            %{
              key: entry.key,
              path: path,
              name: entry.name,
              title: title,
              description: entry.description,
              product: product.id,
              product_name: product.name,
              section: group,
              source: source
            }
          end)

  @by_path Map.new(@pages, &{&1.path, &1})
  @paths Enum.map(@pages, & &1.path)

  excerpt_sources = %{
    "/keyfleet/docs" => Application.app_dir(:regents, "priv/keyfleet/public/docs.md"),
    "/autolaunch/docs" => Application.app_dir(:regents, "priv/autolaunch/public/docs.md"),
    "/patchbay/docs" => Path.expand("../patchbay/pages_md/docs.md.eex", __DIR__)
  }

  for {doc_path, file} <- excerpt_sources do
    @external_resource file
    markers =
      Regex.scan(~r/^<!-- docs-section: ([a-z0-9-]+) -->$/m, File.read!(file),
        capture: :all_but_first
      )

    ids = List.flatten(markers)
    if Enum.uniq(ids) != ids, do: raise("Duplicate docs section identifier in #{file}")

    for %{source: {:doc_sections, ^doc_path, wanted, _opts}} <- @pages, id <- wanted do
      unless id in ids, do: raise("Missing docs section #{id} in #{file}")
    end
  end

  @product_summaries Enum.map(@products, fn product ->
                       pages = Enum.filter(@pages, &(&1.product == product.id))

                       groups =
                         Enum.map(product.groups, fn {group_name, _entries} ->
                           group_pages = Enum.filter(pages, &(&1.section == group_name))

                           %{
                             name: group_name,
                             slug:
                               group_name
                               |> String.downcase()
                               |> String.replace(~r/[^a-z0-9]+/, "-")
                               |> String.trim("-"),
                             pages: group_pages
                           }
                         end)

                       %{
                         id: product.id,
                         name: product.name,
                         tagline: product.tagline,
                         home_path: product.home_path,
                         app_path: product.app_path,
                         app_label: product.app_label,
                         product_url: product.product_url,
                         product_label: product.product_label,
                         github_url: product.github_url,
                         page_count: length(pages),
                         groups: groups
                       }
                     end)

  @products_by_id Map.new(@product_summaries, &{&1.id, &1})

  @doc "Every docs address, overview first, in reading order."
  def paths, do: @paths

  @doc "Every page, overview first, in reading order."
  def all, do: @pages

  @doc "Every product represented in `/docs`, in canonical product order."
  def products, do: @product_summaries

  @doc "Metadata for one product id, or nil."
  def product(id), do: Map.get(@products_by_id, id)

  @doc "The topic groups for one product id, each with its ordered pages."
  def groups_for(product_id) do
    case product(product_id) do
      %{groups: groups} -> groups
      nil -> []
    end
  end

  @doc "The page at `path`, or nil."
  def page(path), do: Map.get(@by_path, path)

  @doc "The browser-tab title and meta description tuple for `page`."
  def meta(page), do: {page.title, page.description}

  @doc "The pages before and after `page` within the same product; nil at either end."
  def neighbours(page) do
    product_pages = Enum.filter(@pages, &(&1.product == page.product))
    index = Enum.find_index(product_pages, &(&1.path == page.path))
    {if(index > 0, do: Enum.at(product_pages, index - 1)), Enum.at(product_pages, index + 1)}
  end
end
