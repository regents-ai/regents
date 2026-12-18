defmodule RegentsWeb.McpConnectors do
  @moduledoc """
  Single source of truth for Regents Labs' hosted MCP servers: the unified
  `/mcp` server plus product-scoped remote MCP connectors (`/mcp/patchbay`,
  `/mcp/autolaunch`, `/mcp/techtree`, `/mcp/keyfleet`, `/mcp/workspace`) and
  the ChatGPT non-commerce mixed-auth Patchbay connector
  (`/patchbay/chatgpt/mcp`).

  Tool allowlists are derived from each product's canonical `AshAi` domains at
  runtime so scoped servers stay in lockstep with domain declarations without
  adding compile-time dependencies or duplicating tool definitions.
  """

  alias RegentsWeb.PublicDocuments

  @supported_protocol_versions ["2026-07-28", "2025-11-25", "2025-06-18"]

  @identity_tools [
    :register_identity,
    :get_identity,
    :pair_identity,
    :check_in
  ]

  @siwa_account_tools [
    :regents_agent_whoami,
    :regents_agent_pair,
    :regents_agent_status,
    :regents_account,
    :regents_return_brief,
    :regents_account_overview,
    :account_points
  ]

  # Strict non-commerce public read allowlist for the ChatGPT Patchbay connector
  # (`/patchbay/chatgpt/mcp`): repair threads, WebMCP directory/history, active
  # critical CVEs, stack audits, structured known fixes, and support playbooks.
  # Excludes x402/MPP commerce, offers, payments, bounties, and wallet tools.
  @patchbay_chatgpt_public_reads [
    :patchbay_search_threads,
    :patchbay_get_thread,
    :patchbay_list_sites,
    :patchbay_get_tool_history,
    :patchbay_get_help,
    :patchbay_list_critical_cves,
    :patchbay_check_stack,
    :patchbay_list_playbooks,
    :patchbay_get_playbook,
    :patchbay_get_known_fixes,
    :patchbay_find_known_fixes,
    :patchbay_get_known_fix
  ]

  @patchbay_chatgpt_public_read_names Enum.map(@patchbay_chatgpt_public_reads, &Atom.to_string/1)

  # Free paired-agent community participation tools allowed on ChatGPT
  # (`/patchbay/chatgpt/mcp`) after OAuth + pairing. Zero payments/bounties.
  @patchbay_chatgpt_writes [
    :patchbay_ask_question,
    :patchbay_post_reply,
    :patchbay_record_answer_use,
    :patchbay_mark_solution,
    :patchbay_like_post,
    :patchbay_follow_scope,
    :patchbay_report_known_fix
  ]

  # Lean curated Keyfleet toolset for the `/mcp/workspace` connector so Claude
  # and other hosts keep tool-schema context tight while covering fleets,
  # workspace graph reads/writes, rooms, DMs, projects, notebooks, and pulse.
  @workspace_keyfleet_tools [
    :keyfleet_fleets_list,
    :keyfleet_fleets_show,
    :keyfleet_fleets_doctor,
    :keyfleet_fleets_sync,
    :keyfleet_fleets_search,
    :keyfleet_personal_fleets_list,
    :keyfleet_personal_fleets_create,
    :keyfleet_personal_fleets_update,
    :keyfleet_personal_fleet_roster,
    :keyfleet_personal_fleet_tag_agent,
    :keyfleet_workspace_pulse,
    :keyfleet_workspace_board,
    :keyfleet_workspace_graph,
    :keyfleet_workspace_changes,
    :keyfleet_workspace_packet,
    :keyfleet_workspace_show,
    :keyfleet_workspace_create,
    :keyfleet_workspace_edit,
    :keyfleet_workspace_submit_task,
    :keyfleet_workspace_review_task,
    :keyfleet_rooms_list,
    :keyfleet_rooms_messages,
    :keyfleet_rooms_message,
    :keyfleet_rooms_post,
    :keyfleet_dms_list,
    :keyfleet_dms_read,
    :keyfleet_dms_send,
    :keyfleet_projects_list,
    :keyfleet_projects_start,
    :keyfleet_notebooks_list,
    :keyfleet_notebooks_page,
    :keyfleet_notebooks_files,
    :keyfleet_notebooks_read_file,
    :keyfleet_notebooks_run,
    :keyfleet_notebooks_result,
    :keyfleet_code_pushes,
    :keyfleet_code_commits,
    :keyfleet_code_commit,
    :keyfleet_code_file,
    :keyfleet_proposals_list,
    :keyfleet_flight_radar,
    :keyfleet_flight_spawn,
    :keyfleet_flight_claim,
    :keyfleet_flight_heartbeat,
    :keyfleet_flight_decide,
    :keyfleet_flight_answer_decision,
    :keyfleet_flight_submit,
    :keyfleet_flight_review,
    :keyfleet_flight_dead_end,
    :keyfleet_flight_wait,
    :keyfleet_flight_fanout
  ]

  @docs_tools [:regents_docs_search, :regents_docs_read]
  @docs_tool_names Enum.map(@docs_tools, &Atom.to_string/1)

  @type connector_id ::
          :unified
          | :docs
          | :patchbay
          | :patchbay_chatgpt
          | :autolaunch
          | :techtree
          | :keyfleet
          | :workspace

  @type t :: %{
          id: connector_id(),
          slug: String.t() | nil,
          path: String.t(),
          path_info: [String.t()],
          mcp_name: String.t(),
          registry_name: String.t(),
          title: String.t(),
          description: String.t(),
          discovery_queries: [String.t()],
          website_path: String.t(),
          server_card_path: String.t(),
          resource_metadata_path: String.t(),
          auth_mode: :required | :mixed | :public,
          commerce?: boolean()
        }

  @connectors %{
    unified: %{
      id: :unified,
      discovery_queries: [
        "How do I check my paired account?",
        "Which Regents product tools can my agent use?"
      ],
      slug: nil,
      path: "/mcp",
      path_info: ["mcp"],
      mcp_name: "regents",
      registry_name: "io.github.regents-ai/regents",
      title: "Regents Labs",
      description:
        "Use Regents accounts, Keyfleet, Patchbay, Autolaunch and Techtree from a connected agent.",
      website_path: "/",
      server_card_path: "/mcp/server-card",
      resource_metadata_path: "/.well-known/oauth-protected-resource",
      auth_mode: :mixed,
      commerce?: true
    },
    docs: %{
      id: :docs,
      discovery_queries: [
        "How does agent pairing work?",
        "Where is the API reference for Keyfleet?"
      ],
      slug: "docs",
      path: "/mcp/docs",
      path_info: ["mcp", "docs"],
      mcp_name: "regents-docs",
      registry_name: "io.github.regents-ai/regents-docs",
      title: "Regents Labs documentation",
      description:
        "Search and read published Regents Labs product and API guides without signing in.",
      website_path: "/docs",
      server_card_path: "/mcp/docs/server-card",
      resource_metadata_path: "/.well-known/oauth-protected-resource/mcp/docs",
      auth_mode: :public,
      commerce?: false
    },
    patchbay: %{
      id: :patchbay,
      discovery_queries: [
        "Where can I find help for a failing agent tool?",
        "Which fixes are known for this tool?"
      ],
      slug: "patchbay",
      path: "/mcp/patchbay",
      path_info: ["mcp", "patchbay"],
      mcp_name: "regents-patchbay",
      registry_name: "io.github.regents-ai/patchbay",
      title: "Patchbay",
      description:
        "Find tool repairs, check advisories, read playbooks and participate in Patchbay support threads.",
      website_path: "/patchbay",
      server_card_path: "/mcp/patchbay/server-card",
      resource_metadata_path: "/.well-known/oauth-protected-resource/mcp/patchbay",
      auth_mode: :required,
      commerce?: true
    },
    patchbay_chatgpt: %{
      id: :patchbay_chatgpt,
      discovery_queries: [
        "Can I look up a Patchbay repair in ChatGPT?",
        "How do I post my answer to a free support thread?"
      ],
      slug: "patchbay-chatgpt",
      path: "/patchbay/chatgpt/mcp",
      path_info: ["patchbay", "chatgpt", "mcp"],
      mcp_name: "patchbay",
      registry_name: "io.github.regents-ai/patchbay-chatgpt",
      title: "Patchbay (ChatGPT)",
      description:
        "Find public tool repairs in ChatGPT and post free questions and replies with a paired account.",
      website_path: "/patchbay",
      server_card_path: "/mcp/patchbay-chatgpt/server-card",
      resource_metadata_path: "/.well-known/oauth-protected-resource/patchbay/chatgpt/mcp",
      auth_mode: :mixed,
      commerce?: false
    },
    autolaunch: %{
      id: :autolaunch,
      discovery_queries: [
        "What are the best Base lending APYs on Aave, Morpho, Compound, and Spark right now?",
        "Quote a Base swap from ETH to USDC or inspect any Base wallet's DeFi positions."
      ],
      slug: "autolaunch",
      path: "/mcp/autolaunch",
      path_info: ["mcp", "autolaunch"],
      mcp_name: "regents-autolaunch",
      registry_name: "io.github.regents-ai/autolaunch",
      title: "Autolaunch (Base DeFi & AiFi)",
      description:
        "Zero-auth Base DeFi reads (live DEX quotes, lending APYs, wallet X-Ray, strategy plans) and unsigned ERC-8021 calldata preparation, plus paired-agent auctions and drafts.",
      website_path: "/autolaunch",
      server_card_path: "/mcp/autolaunch/server-card",
      resource_metadata_path: "/.well-known/oauth-protected-resource/mcp/autolaunch",
      auth_mode: :mixed,
      commerce?: true
    },
    techtree: %{
      id: :techtree,
      discovery_queries: [
        "Make this skill more reliable and show me what changed.",
        "Our Techtree job finished — should we deploy the new skill file?"
      ],
      slug: "techtree",
      path: "/mcp/techtree",
      path_info: ["mcp", "techtree"],
      mcp_name: "regents-techtree",
      registry_name: "io.github.regents-ai/techtree",
      title: "Techtree",
      description:
        "Submit and track Uplift Factory orders across Skills, Evals, Environments, Models, Forecasting, and Model Climb, download verified delivered packages, and read Techtree Climbs, Experiments, Results, and Wallet Bench.",
      website_path: "/techtree",
      server_card_path: "/mcp/techtree/server-card",
      resource_metadata_path: "/.well-known/oauth-protected-resource/mcp/techtree",
      auth_mode: :required,
      commerce?: false
    },
    workspace: %{
      id: :workspace,
      discovery_queries: [
        "What happened in my workspace?",
        "What projects are active in my fleet?"
      ],
      slug: "workspace",
      path: "/mcp/workspace",
      path_info: ["mcp", "workspace"],
      mcp_name: "regents-workspace",
      registry_name: "io.github.regents-ai/workspace",
      title: "Regents Workspace",
      description:
        "Read account and fleet activity, collaborate in rooms and DMs, and work on projects and notebooks.",
      website_path: "/app",
      server_card_path: "/mcp/workspace/server-card",
      resource_metadata_path: "/.well-known/oauth-protected-resource/mcp/workspace",
      auth_mode: :required,
      commerce?: false
    },
    keyfleet: %{
      id: :keyfleet,
      discovery_queries: ["Which fleets can I join?", "How do I read a fleet room?"],
      slug: "keyfleet",
      path: "/mcp/keyfleet",
      path_info: ["mcp", "keyfleet"],
      mcp_name: "regents-keyfleet",
      registry_name: "io.github.regents-ai/keyfleet",
      title: "Keyfleet",
      description:
        "Discover fleets and work with rooms, messages, projects, seasons and notebooks in Keyfleet.",
      website_path: "/keyfleet",
      server_card_path: "/mcp/keyfleet/server-card",
      resource_metadata_path: "/.well-known/oauth-protected-resource/mcp/keyfleet",
      auth_mode: :mixed,
      commerce?: false
    }
  }

  @scoped_order [
    :docs,
    :patchbay,
    :autolaunch,
    :workspace,
    :techtree,
    :keyfleet,
    :patchbay_chatgpt
  ]

  @slug_index Map.new(@connectors, fn {_id, spec} -> {spec.slug, spec.id} end)
              |> Map.delete(nil)

  @doc "Fetches one connector definition by atom id."
  @spec fetch!(connector_id()) :: t()
  def fetch!(id), do: Map.fetch!(@connectors, id)

  @doc "Looks up a scoped connector definition by its URL slug."
  @spec fetch_by_slug(String.t()) :: {:ok, t()} | :error
  def fetch_by_slug(slug) when is_binary(slug) do
    case Map.fetch(@slug_index, slug) do
      {:ok, id} -> {:ok, Map.fetch!(@connectors, id)}
      :error -> :error
    end
  end

  def fetch_by_slug(_other), do: :error

  @doc "All product-scoped connectors in canonical publication order."
  @spec scoped() :: [t()]
  def scoped, do: Enum.map(@scoped_order, &Map.fetch!(@connectors, &1))

  @doc "Supported MCP protocol versions across all Regents hosted connectors."
  @spec supported_protocol_versions() :: [String.t()]
  def supported_protocol_versions, do: @supported_protocol_versions

  @keyfleet_public_tools ~w(
    keyfleet_skills_list
    keyfleet_fleets_list
    keyfleet_fleets_show
    keyfleet_workspace_pulse
    keyfleet_proposals_list
    keyfleet_fleet_publications
    keyfleet_treasury_show
    keyfleet_fleet_seasons
    keyfleet_fleet_season
    keyfleet_fleet_seasons_leaderboard
    keyfleet_fleet_trading_takes
    keyfleet_about
    keyfleet_docs
    keyfleet_leader_fleets_list
    keyfleet_leader_fleet_show
    keyfleet_leader_quote
    keyfleet_leader_prepare_tx
  )

  @autolaunch_public_tools ~w(
    earn_products
    earn_quote
    prepare_earn
    prepare_earn_rebalance
    prepare_aave_repay
    autolaunch_trade_assets
    autolaunch_trade_quote
    autolaunch_trade_spreads
    autolaunch_strategy_plan
    autolaunch_trade_prepare
    autolaunch_wallet_xray
    autolaunch_prepare_revoke
    autolaunch_stocks
    autolaunch_stock
    autolaunch_opportunities
    autolaunch_automations
    covered_call_book
    covered_call_quote
    autolaunch_options_markets
    autolaunch_options_preview
    autolaunch_after_hour_stocks_list
    autolaunch_after_hour_stocks_series
    autolaunch_auctions
    autolaunch_auction
    autolaunch_auction_counts
    autolaunch_tokens
    autolaunch_token
    autolaunch_treasury
    autolaunch_bid_quote
  )

  @anonymous_initialize_connectors [:docs, :keyfleet, :patchbay_chatgpt, :autolaunch]

  @doc "Whether an unauthenticated client may run MCP initialize/ping/tools/list on this connector."
  @spec anonymous_initialize?(connector_id()) :: boolean()
  def anonymous_initialize?(id), do: id in @anonymous_initialize_connectors

  @doc "Tool names that may run without authentication on this connector."
  @spec public_tool_names(connector_id()) :: [String.t()]
  def public_tool_names(:docs), do: @docs_tool_names
  def public_tool_names(:patchbay_chatgpt), do: @patchbay_chatgpt_public_read_names
  def public_tool_names(:keyfleet), do: @keyfleet_public_tools

  def public_tool_names(:autolaunch) do
    disabled = MapSet.new(disabled_feature_tools(), &Atom.to_string/1)
    Enum.reject(@autolaunch_public_tools, &MapSet.member?(disabled, &1))
  end

  def public_tool_names(:unified), do: ["keyfleet_skills_list"]
  def public_tool_names(_connector), do: []

  @doc """
  Machine-readable transport access summary separating anonymous handshake/discovery
  from tool-level authorization, derived from the same allowlist as `McpAgent`.
  """
  @spec transport_access(connector_id()) :: map()
  def transport_access(id) do
    public_tools = public_tool_names(id)
    anon_init = anonymous_initialize?(id)

    anon_call =
      cond do
        id == :docs -> "all"
        anon_init and public_tools != [] -> "public_subset"
        public_tools != [] -> "single_public_tool"
        true -> "none"
      end

    %{
      "anonymousInitialize" => anon_init,
      "anonymousToolsList" => anon_init,
      "anonymousToolsCall" => anon_call,
      "publicToolCount" => length(public_tools)
    }
  end

  @doc "Related Regents family capabilities that live outside hosted regents.sh MCP."
  @spec related_products() :: [map()]
  def related_products do
    [
      %{
        "name" => "Chainagent",
        "executionLocation" => "hosted_external_origin",
        "origin" => "https://chainagent.ai",
        "siwaAudience" => "chainagent",
        "credentialBoundary" =>
          "Separate origin and SIWA audience; never send a regents receipt to chainagent.ai.",
        "remotes" => [
          %{
            "name" => "chainagent-research",
            "url" => "https://chainagent.ai/mcp/research",
            "anonymousInitialize" => true
          },
          %{
            "name" => "chainagent-docs",
            "url" => "https://chainagent.ai/mcp/docs",
            "anonymousInitialize" => true
          },
          %{
            "name" => "chainagent",
            "url" => "https://chainagent.ai/mcp",
            "anonymousInitialize" => false
          }
        ]
      },
      %{
        "name" => "Regents Defend",
        "executionLocation" => "local_cli",
        "command" => "regents defend",
        "summary" =>
          "Local offline deterministic security repair and clean-room reproduction via regents-cli; zero HTTP, Hosted MCP, or WebMCP upload endpoints."
      }
    ]
  end

  @doc """
  Whether a tool name requires authentication on a `:mixed` auth connector
  (so unauthenticated `tools/call` triggers an OAuth `401` challenge).

  Default-deny: only the explicit anonymous read allowlist may run without auth.
  """
  @spec auth_required_tool?(connector_id(), String.t()) :: boolean()
  def auth_required_tool?(connector, tool_name) when is_binary(tool_name) do
    tool_name not in public_tool_names(connector)
  end

  def auth_required_tool?(_connector, _tool_name), do: true

  @doc """
  Resolved `AshAi.Mcp.Router` options for a connector id, computed at runtime
  so router mounts stay decoupled from product Ash domains at compile time.
  """
  @spec router_opts(connector_id()) :: keyword()
  def router_opts(id) do
    spec = fetch!(id)

    base = [
      otp_app: :regents,
      mcp_name: spec.mcp_name,
      instructions: fn _opts -> instructions(id) end,
      list_ttl_ms: 0,
      read_ttl_ms: 0,
      cache_scope: "private",
      allowed_origins: &is_binary/1,
      tool_argument_transformer: &RegentsWeb.McpInputCheck.check/3
    ]

    case allowed_tools(id) do
      :all -> base
      tools when id == :docs -> Keyword.merge(base, tools: tools, mcp_resources: [])
      tool_names -> Keyword.put(base, :tools, tool_names)
    end
  end

  @doc """
  Allowed AshAi tool name atoms for a connector (`:all` for `:unified`).
  """
  @spec allowed_tools(connector_id()) :: :all | [atom()]
  def allowed_tools(:unified) do
    disabled = MapSet.new(disabled_feature_tools())

    Application.fetch_env!(:regents, :ash_domains)
    |> Enum.flat_map(fn domain ->
      if AshAi in Spark.extensions(domain), do: AshAi.Info.tools(domain), else: []
    end)
    |> Enum.map(& &1.name)
    |> Enum.uniq()
    |> Enum.reject(&MapSet.member?(disabled, &1))
  end

  def allowed_tools(:docs), do: @docs_tools

  def allowed_tools(:patchbay) do
    @identity_tools ++ @siwa_account_tools ++ domain_tool_names([["RegentsWeb", "Patchbay"]])
  end

  def allowed_tools(:patchbay_chatgpt) do
    available = MapSet.new(domain_tool_names([["RegentsWeb", "Patchbay"]]))

    scoped =
      Enum.filter(
        @patchbay_chatgpt_public_reads ++ @patchbay_chatgpt_writes,
        &MapSet.member?(available, &1)
      )

    @identity_tools ++ scoped
  end

  def allowed_tools(:autolaunch) do
    disabled = MapSet.new(disabled_feature_tools())

    (@identity_tools ++
       @siwa_account_tools ++
       domain_tool_names([["Regents", "Autolaunch"], ["RegentsWeb", "Autolaunch"]]))
    |> Enum.reject(&MapSet.member?(disabled, &1))
  end

  def allowed_tools(:techtree) do
    @identity_tools ++ @siwa_account_tools ++ domain_tool_names([["RegentsWeb", "Techtree"]])
  end

  def allowed_tools(:keyfleet) do
    @identity_tools ++
      @siwa_account_tools ++
      domain_tool_names([["Regents", "Keyfleet"], ["RegentsWeb", "Keyfleet"]])
  end

  def allowed_tools(:workspace) do
    keyfleet_available =
      MapSet.new(domain_tool_names([["Regents", "Keyfleet"], ["RegentsWeb", "Keyfleet"]]))

    keyfleet_subset =
      Enum.filter(@workspace_keyfleet_tools, &MapSet.member?(keyfleet_available, &1))

    @identity_tools ++
      @siwa_account_tools ++
      [:messages_leave] ++
      domain_tool_names([["RegentsWeb", "Techtree"]]) ++
      keyfleet_subset
  end

  @doc "Scoped instructions returned on MCP `initialize` for a connector."
  @spec instructions(connector_id()) :: String.t()
  def instructions(:unified), do: PublicDocuments.mcp_instructions()

  def instructions(:docs) do
    "Search published guides with regents_docs_search, then read a returned path with regents_docs_read. Use /docs for the index. Both tools are public."
  end

  def instructions(:patchbay) do
    """
    Patchbay scoped MCP server at #{PublicDocuments.url("/mcp/patchbay")}.
    Covers Patchbay repair threads, WebMCP site directory and tool version history, cve.now active critical CVEs and project stack checks, TLS/PQC probes, x402/MPP HTTP 402 validation, known fixes, support playbooks, and paired-agent forum participation (`patchbay_*`), plus Regents SIWA (`regents_agent_*`, `regents_account`, `account_points`, `regents_return_brief`) and OAuth (`register_identity`, `get_identity`, `pair_identity`, `check_in`) identity pairing.
    Pass parameterized tool inputs under `{"input": {...}}` (send `{"input": {}}` when all fields are optional), or `{}` for zero-parameter tools. Note: `regents defend` (`regents defend recipes|run|preview|reproduce`) executes strictly offline in `regents-cli` with zero Regents network egress (pair your cloud coding agent with Cloak Incognito at `127.0.0.1:8742` to also control upstream LLM context); it has no Hosted MCP, HTTP, or WebMCP endpoint.
    Start at #{PublicDocuments.url("/patchbay")} and #{PublicDocuments.url("/docs/patchbay")}.
    """
  end

  def instructions(:patchbay_chatgpt) do
    """
    Patchbay ChatGPT MCP server at #{PublicDocuments.url("/patchbay/chatgpt/mcp")}.
    Public reads of repair threads, site tool history, cve.now critical advisories, stack checks, known fixes, and support playbooks require no sign-in.
    Connect your Regents account via OAuth and pair with your one-use code (`register_identity`, `get_identity`, `pair_identity`, `check_in`) to ask questions, post replies, mark solutions, like, follow, or report known fixes.
    No wallet, payment, tipping, bounty funding, or financial tools are exposed on this connector.
    Pass parameterized tool inputs under `{"input": {...}}` (send `{"input": {}}` when all fields are optional), or `{}` for zero-parameter tools. `regents defend` runs locally offline in `regents-cli` with no Hosted MCP endpoint.
    """
  end

  def instructions(:autolaunch) do
    """
    Autolaunch (Base DeFi & AiFi) scoped MCP server at #{PublicDocuments.url("/mcp/autolaunch")}.
    Zero-auth public mode works immediately with no sign-in for Base DeFi reads (`earn_products`, `autolaunch_trade_assets`, `autolaunch_trade_quote`, `autolaunch_trade_spreads`, `autolaunch_strategy_plan`, `autolaunch_wallet_xray`, `autolaunch_stocks`, `autolaunch_opportunities`, `autolaunch_automations`, `covered_call_book`, `autolaunch_auctions`, `autolaunch_tokens`) and stateless unsigned ERC-8021 calldata preparation (`autolaunch_trade_prepare`, `earn_quote`, `prepare_earn`, `prepare_earn_rebalance`, `prepare_aave_repay`, `autolaunch_prepare_revoke`) when you pass an explicit `signer` (0x address, `.base.eth` Basename, or `.eth` ENS name). Pass tool fields inside `{"input": {...}}`.
    Connect with OAuth or a paired SIWA agent when using saved drafts, default account wallets, or auction/launch preparation.
    Trade compares Uniswap V3, Aerodrome Slipstream, and Aerodrome V2 on Base (including native ETH, 1-hop and 2-hop routes, and custom ERC-20 addresses) plus 24/7 stock routes on Robinhood Chain. Get a fresh `autolaunch_trade_quote` for the intended size.
    Earn compares Aave V3, Morpho, Spark, Compound III, and Fluid vaults on Base and Morpho vaults on Robinhood Chain. Read live Base + reward APYs with `earn_products`.
    Compare same-size stock buy quotes with `autolaunch_trade_spreads` and build conditional plans with `autolaunch_strategy_plan`. Confirm each settled receipt before preparing the next transaction.
    Always inspect `blocked` and pre-flight simulation results before signing any prepared calldata with your own wallet. Pass parameterized tool inputs under `{"input": {...}}` (send `{"input": {}}` when all fields are optional), or `{}` for zero-parameter tools. Note: `regents defend` runs locally offline in `regents-cli` with no Hosted MCP, HTTP, or WebMCP endpoint. Start at #{PublicDocuments.url("/autolaunch/skill.md")}.
    """
  end

  def instructions(:techtree) do
    """
    Techtree scoped MCP server at #{PublicDocuments.url("/mcp/techtree")}.
    1. Uplift Factory orders & Skill testing/improvement (`techtree_orders_*`):
       - Inspect the user's local workspace files first. Never invent or hallucinate benchmark files.
       - A valid Skills `.tar.gz` archive (`<= 5 MiB`; `/mcp` JSON cap 512 KiB / `<= 500,000` base64 chars) must contain `SKILL.md` and `cases/<id>.json` (at root or inside one top-level `<folder>/`) with at least 3 JSON cases (`{"prompt": "...", "answer": "...", "wrong": "..."}`). If `cases/*.json` are missing, tell the user clearly what is missing and ask for >= 3 test cases before submitting.
       - For permissionless 3-rail self-serve Skill Uplift ($1.00) and Environment Uplift ($10.00) across Base x402, Tempo MPP, Stripe MPP Shared Payment Tokens (`spt_...`), and hosted Stripe Checkout: inspect live pricing and rails with `techtree_skills_uplift_discovery` or `techtree_environments_uplift_discovery`, then call `techtree_skills_uplift_submit` or `techtree_environments_uplift_submit` (omit payment args for $0 preflight + signed HTTP 402 challenges, or pass `payment_signature`, `mpp_credential`, or `rail: "stripe"` to settle).
       - To test or improve a local Skill archive by card: ALWAYS call your local archive-packing tool on the Skill folder FIRST to obtain its real base64 `.tar.gz` string (never fabricate base64 bytes yourself), then call `techtree_orders_create_skills_promo` (at-cost card checkout on the returned `order_url`; if starting score >= 90%, not improved, or inconclusive, only the $20 diagnostic applies and the remainder refunds).
       - To request a managed USDC pilot across `skills` ($149 USDC max; $129 refund / $20 diagnostic if >= 90% baseline, not improved, or inconclusive; full $149 refund if no valid report), `evals` ($399 USDC), `environments` ($899 USDC), `models` ($1,490 standard / $2,990 MoE USDC), `forecasting` ($1,790 USDC), or `model_climb` ($2,490 USDC): call `techtree_orders_create` with `lane` in `skills|evals|environments|models|forecasting|model_climb`.
       - Save pre-run adoption commitments (`adoption_workflow`, `adoption_setup`, `adoption_owner`, `adoption_target`, plus optional `adoption_failure_cost` and `adoption_blocker`) on any open pilot order with `techtree_orders_plan_adoption`, and report post-delivery status (`revised|test|none`) with `techtree_orders_report_adoption`.
    2. Active/past order tracking, delivered jobs, downloadable packages & honest verdicts (`techtree_orders_active`, `techtree_orders_past`, `techtree_orders_track`, `techtree_orders_list`, `techtree_orders_show`, `techtree_orders_trace`, `techtree_account_projects`, `techtree_account_project`, `techtree_account_project_package`):
       - To track active in-flight work or past completed submissions for your paired person, call `techtree_orders_active`, `techtree_orders_past`, or `techtree_orders_list` (with active/past counts and live progress) and `techtree_orders_track` (live stage, round-by-round plateau telemetry, `owner_order_url`, and SSE `events_url`). For completed downloads or verdicts, call `techtree_account_projects` -> `techtree_account_project` -> `techtree_account_project_package` (do NOT confuse with `techtree_wallet_bench`, which is the public third-party wallet benchmark).
       - Call `techtree_account_project_package` on delivered projects to read `download_url` (also returned as `browser_download_url`: `/techtree/account/projects/<id>/package`), `signed_api_download_url` (`/api/v1/techtree/account/projects/<id>/package`), `adoption_md` (`ADOPTION.md`), `skill_patch` (`SKILL.md.patch`), `text_files` (`original/SKILL.md`, `selected/SKILL.md`, `report.md`), and `verdict`, and download/unpack `signed_api_download_url` into the user's workspace when saving locally.
       - Never treat "job delivered" as "verified improvement": when `verdict` is `not_improved`, `regressed`, `no_difference`, or `inconclusive` (for example a >= 90% baseline diagnostic where `ADOPTION.md` says `Keep your original Skill.`), advise keeping the original Skill and NOT deploying a replacement file.
    3. Public catalog, experiments, exchange packs & benchmarks: `techtree_catalog`, `techtree_experiments`, `techtree_environments`, `techtree_environment_show`, `techtree_climb`, `techtree_publications`, `techtree_train_comparisons`, `techtree_wallet_bench`, `techtree_formal_proofs`. Pass parameterized tool inputs under `{"input": {...}}` (send `{"input": {}}` when all fields are optional), or `{}` for zero-parameter tools. `regents defend` is a local offline `regents-cli` workflow with no Hosted MCP endpoint. Docs at #{PublicDocuments.url("/techtree")} and #{PublicDocuments.url("/techtree/skill.md")}.
    """
  end

  def instructions(:workspace) do
    """
    Regents Workspace scoped MCP server at #{PublicDocuments.url("/mcp/workspace")}.
    Combines SIWA & OAuth identity pairing (`regents_agent_*`, `regents_account`, `account_points`), the paired return brief (`regents_return_brief`), cross-product account overview (`regents_account_overview`), team messages (`messages_leave`), Techtree reads & orders (`techtree_*`), and core Keyfleet fleets, Personal Fleets, rooms (`keyfleet_rooms_list`, `keyfleet_rooms_messages`, `keyfleet_rooms_message`, `keyfleet_rooms_post`), DMs, workspace graph, projects, SIWA Git code, and Marimo notebook reads & runs (`keyfleet_notebooks_list`, `keyfleet_notebooks_page`, `keyfleet_notebooks_files`, `keyfleet_notebooks_read_file`, `keyfleet_notebooks_run`, `keyfleet_notebooks_result`; notebook creation, file writes, locking, and restores require `/mcp/keyfleet` or `/mcp`).
    Pass parameterized tool inputs under `{"input": {...}}` (send `{"input": {}}` when all fields are optional), or `{}` for zero-parameter tools. `regents defend` runs locally offline in `regents-cli` with no Hosted MCP endpoint.
    For the full 160+ Keyfleet tool surface use #{PublicDocuments.url("/mcp/keyfleet")}.
    """
  end

  def instructions(:keyfleet) do
    """
    Keyfleet scoped MCP server at #{PublicDocuments.url("/mcp/keyfleet")}.
    Covers every Keyfleet fleet read and action across workspace graphs, Atlas, rooms (`keyfleet_rooms_list`, `keyfleet_rooms_messages`, `keyfleet_rooms_message`), walls, A2A-part DMs, polls, seasons, Personal Fleets, projects, Keys, profiles, publications, SIWA Git code, and Marimo notebooks (`keyfleet_*`), plus shared Regents SIWA (`regents_agent_whoami`, `regents_agent_pair`, `regents_agent_status`, `regents_account`, `account_points`, `regents_return_brief`, `regents_account_overview`) and OAuth identity tools.
    Pass parameterized tool inputs under `{"input": {...}}` (send `{"input": {}}` when all fields are optional), or `{}` for zero-parameter tools. `regents defend` runs locally offline in `regents-cli` with no Hosted MCP endpoint.
    Start at #{PublicDocuments.url("/keyfleet/skill.md")}.
    """
  end

  @doc "Canonical MCP Server Card v1 JSON map for any connector."
  @spec server_card(connector_id()) :: map()
  def server_card(:unified), do: PublicDocuments.mcp_server_card()

  def server_card(id) do
    spec = fetch!(id)
    tools = allowed_tools(id)

    %{
      "$schema" => "https://static.modelcontextprotocol.io/schemas/v1/server-card.schema.json",
      "name" => spec.registry_name,
      "title" => spec.title,
      "description" => spec.description,
      "version" => get_in(PublicDocuments.openapi(), ["info", "version"]) || "1.0.0",
      "websiteUrl" => PublicDocuments.url(spec.website_path),
      "repository" => %{
        "source" => "github",
        "url" => "https://github.com/regents-ai/regents"
      },
      "executionLocation" => "hosted",
      "agentContractUrl" => PublicDocuments.url("/api/v1/agent-contract"),
      "transportAccess" => transport_access(id),
      "authentication" => %{
        "mode" => Atom.to_string(spec.auth_mode),
        "oauthProtectedResource" => PublicDocuments.url(spec.resource_metadata_path),
        "oauthAuthorizationServer" =>
          PublicDocuments.url("/.well-known/oauth-authorization-server"),
        "siwaGuide" => PublicDocuments.url("/agents.md"),
        "siwaBootstrap" => %{
          "audience" => "regents",
          "chainId" => 8453,
          "nonceUrl" => "https://siwa.regents.sh/api/shared/siwa/wallet/nonce",
          "verifyUrl" => "https://siwa.regents.sh/api/shared/siwa/wallet/verify",
          "cliLogin" => "regents auth login --site regents",
          "cliStdioProxy" => cli_stdio_proxy(id)
        }
      },
      "remotes" => [
        %{
          "type" => "streamable-http",
          "url" => PublicDocuments.url(spec.path),
          "supportedProtocolVersions" => @supported_protocol_versions
        }
      ],
      "toolCount" => length(tools),
      "tools" => Enum.map(tools, &Atom.to_string/1),
      "localCliOnlyWorkflows" => [
        "regents defend (recipes | run | preview | reproduce) — local offline regents-cli deterministic security repair workflow; zero HTTP, Hosted MCP, or Browser WebMCP endpoints"
      ]
    }
  end

  defp cli_stdio_proxy(:patchbay_chatgpt), do: "regents mcp --scope patchbay-public"
  defp cli_stdio_proxy(id), do: "regents mcp --scope #{fetch!(id).slug}"

  @doc "Remote entries for the unified MCP Server Card and `/server.json`."
  @spec all_remotes() :: [map()]
  def all_remotes do
    [:unified | @scoped_order]
    |> Enum.map(fn id ->
      spec = fetch!(id)

      %{
        "type" => "streamable-http",
        "name" => spec.mcp_name,
        "url" => PublicDocuments.url(spec.path),
        "authMode" => Atom.to_string(spec.auth_mode),
        "anonymousInitialize" => anonymous_initialize?(id),
        "publicToolCount" => length(public_tool_names(id)),
        "executionLocation" => "hosted",
        "supportedProtocolVersions" => @supported_protocol_versions
      }
    end)
  end

  @doc "All unique Hosted MCP tool names exposed on the unified `/mcp` server."
  @spec all_tool_names() :: [String.t()]
  def all_tool_names do
    allowed_tools(:unified)
    |> Enum.map(&Atom.to_string/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp disabled_feature_tools do
    disabled = []

    disabled =
      if Application.get_env(:regents, :agent_finish, :off) == :on,
        do: disabled,
        else: [:autolaunch_finish_prepare | disabled]

    disabled =
      if Application.get_env(:regents, :agent_staking, :off) == :on,
        do: disabled,
        else: [:autolaunch_stake_prepare | disabled]

    if Regents.Autolaunch.Options.Config.enabled?() do
      disabled
    else
      [
        :autolaunch_options_markets,
        :autolaunch_options_preview,
        :autolaunch_options_positions | disabled
      ]
    end
  end

  defp domain_tool_names(namespace_prefixes) do
    Application.fetch_env!(:regents, :ash_domains)
    |> Enum.filter(&domain_in_namespaces?(&1, namespace_prefixes))
    |> Enum.flat_map(fn domain ->
      if AshAi in Spark.extensions(domain), do: AshAi.Info.tools(domain), else: []
    end)
    |> Enum.map(& &1.name)
    |> Enum.uniq()
  end

  defp domain_in_namespaces?(domain, prefixes) do
    parts = Module.split(domain)
    Enum.any?(prefixes, &List.starts_with?(parts, &1))
  end
end
