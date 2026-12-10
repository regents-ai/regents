defmodule RegentsWeb.Docs.Pages do
  @moduledoc """
  The unified developer documentation catalog for every Regents Labs product
  under `/docs`: Regents (Platform, Protocol, SIWA, Agents, API), Cloak,
  Techtree, Keyfleet, Autolaunch, and Patchbay.

  `RegentsWeb.PublicDocuments`, `RegentsWeb.Router`, and `RegentsWeb.RouteCatalog`
  read the addresses and metadata while compiling, so this module stays a leaf
  with no runtime calls into the rest of `RegentsWeb`. Static Markdown files in
  `priv/public/docs` and `priv/techtree/public/docs` are embedded at compile time
  via `@external_resource`; dynamic product docs (Cloak, SIWA, Keyfleet,
  Autolaunch, Patchbay) are described by source descriptors resolved by
  `RegentsWeb.Docs`.
  """

  @regents_dir Application.app_dir(:regents, "priv/public/docs")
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
               "Sign-in with Agent: how a paired agent proves identity with its own key across every Regents site.",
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
               "Canonical evidence taxonomy, threat-model boundary matrix, and reproducible verification commands for CloakDoor, regents defend, SIWA, and Techtree.",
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
      tagline: "Choose what leaves your Mac: local AI on Apple silicon or private cloud AI.",
      home_path: "/docs/cloak",
      app_path: "/cloak",
      app_label: "Open Cloak",
      product_url: "/cloak",
      product_label: "Open Cloak",
      github_url: "https://github.com/regents-ai/cloak",
      groups: [
        {"Cloak",
         [
           %{
             key: "cloak",
             name: "Overview & modes",
             title: "Cloak · Docs",
             description:
               "Three modes — Local AI (Apple MLX / llama.cpp), Private Cloud Inference (NEAR AI TEE, Venice, Boundless, zkAPI over Tor), and Inference Serving (EigenLayer Darkbloom) — with explicit privacy boundaries.",
             source: {:doc, "/cloak"}
           },
           %{
             key: "cloak/reference",
             name: "Architecture & reference",
             title: "Regents Cloak Architecture & Reference · Docs",
             description:
               "Regents Cloak architecture, Security Profiles (Local Mac only, zkAPI only, Cloud allowed), Local AI, Private Cloud Inference, Darkbloom Earn, Local Agent Box (Pi), Connected Apps (CloakDoor), Tor & live cover traffic, pricing, and privacy limits.",
             source: {:regents_file, "cloak"}
           },
           %{
             key: "cloak/claude-code",
             name: "Claude Code & CloakDoor quickstart",
             title: "Claude Code & CloakDoor Quickstart · Regents Cloak · Docs",
             description:
               "Step-by-step quickstart to connect Claude Code, Codex, Grok Build, OpenCode, Goose, Hermes, and any OpenAI/Anthropic coding agent to Regents Cloak's localhost gateway (127.0.0.1:8742) with Private Data Mask (Rewrite + Rehydration & credential catching), per-app rail selection, Claude model alias mapping, limits, curl verification, and cloak CLI.",
             source: {:regents_file, "cloak-claude-code"}
           },
           %{
             key: "cloak/install",
             name: "Install & requirements",
             description:
               "Install Regents Cloak on Apple silicon macOS 26+, choose Local, NEAR AI Gateway, or Tor modes, and press Start from the menu bar when needed.",
             source: {:doc, "/cloak/install"}
           },
           %{
             key: "cloak/wallets",
             name: "Wallet security & recovery",
             title: "Cloak Wallet Security · Docs",
             description:
               "Beta wallet safety, device-only storage, failure modes without backups, and the 30-day protocol limit on untouched zkAPI deposits.",
             source: {:regents_file, "cloak-wallets"}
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
               "Coordinate Cloak and Keyfleet agents on Yukon benchmarks like mlx.fast using four orthogonal anti-basin lenses, a shared negative-result ledger, CloakDoor spend caps, and hybrid Colab + Apple Silicon workflows.",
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
