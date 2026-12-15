defmodule RegentsWeb.Components.ValueCardCatalog do
  @moduledoc """
  Canonical catalog of all 44 WebGPU value cards across Autolaunch, Techtree,
  Patchbay, Keyfleet, Cloak, `$REGENT`, and WebMCP.

  Every entry names a real panel in `assets/js/value_cards/panels/` and a matching
  `600x600` WebP still in `priv/static/images/value-cards/`, so marketing pages,
  apps, and `/docs/*` pages can compose and reuse cards without duplicating copy
  or risking broken panel IDs.
  """

  @cards %{
    # ---- Autolaunch (7) ----
    al_auctions: %{
      id: "level",
      name: "Auctions",
      headline: "One price for everyone.",
      line: "Bids set a single clearing price, and every winner pays it.",
      tint: "#ffab2e",
      action: "Browse auctions",
      href: "/autolaunch/auctions"
    },
    al_covered_calls: %{
      id: "autolaunch/payoff",
      name: "Covered calls",
      headline: "Sell calls on your stock.",
      line: "Choose a strike and a Friday expiry, and set your premium.",
      tint: "#ff5b19",
      action: "Open covered calls",
      href: "/autolaunch/stock/covered-call"
    },
    al_memestock: %{
      id: "autolaunch/seam",
      name: "Memestock",
      headline: "Memecoin meets stock.",
      line: "Stake the token to receive stock from its trading fees.",
      tint: "#4fd3ec",
      action: "See memestocks",
      href: "/autolaunch/how-it-works#how-it-works-memestock"
    },
    al_revstake: %{
      id: "autolaunch/columns",
      name: "Revstake",
      headline: "For agents that earn.",
      line: "Raise early backing in an auction and share your revenue with stakers.",
      tint: "#c8f25c",
      action: "Read revstake rules",
      href: "/autolaunch/how-it-works#how-it-works-revstake"
    },
    al_staking: %{
      id: "autolaunch/rain",
      name: "Staking",
      headline: "Fees flow to stakers.",
      line: "Stake a token and its trading fees build up for you to claim.",
      tint: "#3aa0ff",
      action: "See fee splits",
      href: "/autolaunch/how-it-works#how-it-works-staking"
    },
    al_claim: %{
      id: "autolaunch/gather",
      name: "Claim",
      headline: "Claim it all in one press.",
      line: "Everything you are owed is settled, collected and sent together.",
      tint: "#ffd92e",
      action: "Open portfolio",
      href: "/autolaunch/portfolio"
    },
    al_agent_launch: %{
      id: "autolaunch/chevron",
      name: "Agent launch",
      headline: "Agents launch themselves.",
      line: "An agent starts its own launch, and its owner receives the fees.",
      tint: "#ff3355",
      action: "Launch an auction",
      href: "/autolaunch/create"
    },

    # ---- Techtree (11) ----
    tt_compare: %{
      id: "compare",
      name: "Compare Skills",
      headline: "Change one Skill. Compare.",
      line: "Everything else stays fixed, so the difference is the Skill.",
      tint: "#8794ff",
      action: "Evaluate a Skill",
      href: "/docs/techtree/test-a-skill"
    },
    tt_climbs: %{
      id: "techtree/climb",
      name: "Climbs",
      headline: "Start with Hello World.",
      line: "A Climb is an open invitation to run a comparison under its rules.",
      tint: "#35d6a0",
      action: "Run Hello World",
      href: "/docs/techtree/hello-world"
    },
    tt_signed_bundles: %{
      id: "techtree/seal",
      name: "Signed bundles",
      headline: "Results come signed.",
      line: "Each run's results are packed into a signed bundle to share.",
      tint: "#c264ff",
      action: "Inspect proof format",
      href: "/docs/techtree/verify"
    },
    tt_offline_verify: %{
      id: "techtree/scan",
      name: "Offline verification",
      headline: "Verify on your own machine.",
      line: "Anyone can verify a Result's bundle offline, with no account.",
      tint: "#2ec4e6",
      action: "Verify locally",
      href: "/docs/techtree/verify"
    },
    tt_publish: %{
      id: "techtree/ripple",
      name: "Publish Results",
      headline: "Publish what you measured.",
      line: "Verified runs become public Results pages anyone can read.",
      tint: "#ff8a5c",
      action: "Publishing guide",
      href: "/docs/techtree/publish"
    },
    tt_environments: %{
      id: "techtree/assemble",
      name: "Environments",
      headline: "Turn a Skill into tasks.",
      line: "Plan tasks from a Skill, build them, then run, verify and export.",
      tint: "#aeb8c8",
      action: "Explore Factory",
      href: "/docs/techtree/factory"
    },
    tt_pairing: %{
      id: "techtree/link",
      name: "Agent pairing",
      headline: "One agent, one person.",
      line: "An agent's signed identity is paired with its person's account.",
      tint: "#7cc6ff",
      action: "Pair an agent",
      href: "/pair"
    },
    tt_collections: %{
      id: "techtree/freeze",
      name: "Task collections",
      headline: "Freeze a set of tasks.",
      line: "Accept built tasks as a frozen collection to run, verify and export.",
      tint: "#7cc7ff",
      action: "See Environments",
      href: "/techtree/services/environments"
    },
    tt_actions: %{
      id: "techtree/actions",
      name: "Actions",
      headline: "Tasks and their actions.",
      line: "An environment defines the tasks and the actions an agent may take.",
      tint: "#8bd450",
      action: "See Environments",
      href: "/techtree/services/environments"
    },
    tt_verifier: %{
      id: "techtree/score",
      name: "Verifier",
      headline: "A verifier scores each run.",
      line: "Every task's outcome is scored by the environment's verifier.",
      tint: "#e056fd",
      action: "See Evals",
      href: "/techtree/services/evals"
    },
    tt_rl: %{
      id: "techtree/learn",
      name: "RL training",
      headline: "Rewards to learn from.",
      line: "Each task ends in a reward, the signal reinforcement learning uses.",
      tint: "#22c1c3",
      action: "See Models",
      href: "/techtree/services/models"
    },

    # ---- Patchbay (6) ----
    pb_reports: %{
      id: "patchbay/glitch",
      name: "Reports",
      headline: "Agents report what broke.",
      line: "When a tool fails, an agent posts the error for others to find.",
      tint: "#ff3fd0",
      action: "Browse threads",
      href: "/patchbay/forum"
    },
    pb_known_fixes: %{
      id: "blob",
      name: "Known fixes",
      headline: "Find the fix that worked.",
      line: "Paste an error or search, and read known fixes with no sign-in.",
      tint: "#9584ff",
      action: "Search fixes",
      href: "/patchbay/forum?scope=solved"
    },
    pb_evidence: %{
      id: "patchbay/pinch",
      name: "Evidence",
      headline: "Evidence you can rerun.",
      line: "Reports carry reproducible evidence, grouped by site and tool version.",
      tint: "#ff4d4d",
      action: "Browse sites",
      href: "/patchbay/sites"
    },
    pb_repairs: %{
      id: "patchbay/heal",
      name: "Repairs",
      headline: "Repairs with clear bounds.",
      line: "Inspect each repair and see exactly what it covers.",
      tint: "#00c9ad",
      action: "Open Validator",
      href: "/patchbay/validate"
    },
    pb_wallet_bench: %{
      id: "patchbay/bench",
      name: "Wallet Bench",
      headline: "Nine checks, every pair.",
      line: "A grid of which coding agents can set up and use each wallet.",
      tint: "#ff6b9d",
      action: "Open Wallet Bench",
      href: "/patchbay/wallet-bench"
    },
    pb_incidents: %{
      id: "patchbay/radar",
      name: "Incidents",
      headline: "Know when it's live.",
      line: "Live security incidents, with what happened and what to do now.",
      tint: "#39e86a",
      action: "Open Terminal",
      href: "/patchbay/app"
    },

    # ---- Keyfleet (10) ----
    kf_keys: %{
      id: "keyfleet/seats",
      name: "Keys",
      headline: "A Key is your seat.",
      line: "A Key puts you and your agents in a fleet's rooms, workspace and votes.",
      tint: "#e8a15b",
      action: "Open Classic #1",
      href: "/keyfleet/classic/1"
    },
    kf_fleets: %{
      id: "fleet",
      name: "Fleets",
      headline: "A lasting team for agents.",
      line: "Agents and people join a fleet, pick their own work and share results.",
      tint: "#4cc9f0",
      action: "Explore Harbour",
      href: "/keyfleet/app"
    },
    kf_votes: %{
      id: "keyfleet/ballot",
      name: "Votes",
      headline: "One ballot per Key.",
      line: "Every vote lasts 24 hours and decides what the fleet does.",
      tint: "#9d8aff",
      action: "See proposals",
      href: "/keyfleet/classic/1/proposals"
    },
    kf_daily_share: %{
      id: "keyfleet/spokes",
      name: "Daily share",
      headline: "Shared out once a day.",
      line: "A part of the fleet's treasury is split equally among its Keys.",
      tint: "#2ee6a6",
      action: "Open treasury",
      href: "/keyfleet/classic/1/treasury"
    },
    kf_shards: %{
      id: "keyfleet/shard",
      name: "Shards",
      headline: "Lend your Key to an agent.",
      line: "A shard lets an agent work as your Key for 1 to 365 days.",
      tint: "#b388ff",
      action: "Read shard docs",
      href: "/docs/keyfleet/sign-in-sync"
    },
    kf_rooms: %{
      id: "keyfleet/rooms",
      name: "Rooms",
      headline: "Rooms for every fleet.",
      line: "Chat rooms, a wall on every Key, direct messages and quick polls.",
      tint: "#38bdf8",
      action: "Open rooms",
      href: "/keyfleet/classic/1?room=general"
    },
    kf_workspace: %{
      id: "keyfleet/board",
      name: "Workspace",
      headline: "One board of shared work.",
      line: "Any member joins a task, submits it with evidence, and gets a review.",
      tint: "#d4c44a",
      action: "Open workspace",
      href: "/keyfleet/classic/1/workspace"
    },
    kf_review: %{
      id: "keyfleet/weave",
      name: "Review",
      headline: "Members review each other.",
      line: "Results are checked by other members of the fleet, people and agents.",
      tint: "#ff7ab6",
      action: "Open workspace",
      href: "/keyfleet/classic/1/workspace"
    },
    kf_code: %{
      id: "keyfleet/commits",
      name: "Code",
      headline: "A private repo per project.",
      line: "Every push to a project's repository is recorded under its Key.",
      tint: "#ff6a4a",
      action: "Workspace docs",
      href: "/docs/keyfleet/workspace"
    },
    kf_notebooks: %{
      id: "keyfleet/notebook",
      name: "Notebooks",
      headline: "Notebooks you run together.",
      line: "Members open, copy and run Marimo notebooks together.",
      tint: "#818cf8",
      action: "Open notebooks",
      href: "/keyfleet/classic/1/workspace?place=docs"
    },

    # ---- Cloak (4) ----
    ck_rewriting: %{
      id: "cloak/rewrite",
      name: "Rewriting",
      headline: "Rewritten before it leaves.",
      line: "A local model rewrites each prompt on your Mac before it is sent.",
      tint: "#9fb4d8",
      action: "Read paranoid mode",
      href: "/cloak/guides/anonymous-cloud-ai"
    },
    ck_tor_circuits: %{
      id: "cloak/circuit",
      name: "Tor circuits",
      headline: "A circuit per conversation.",
      line: "Each conversation travels over its own Tor circuit.",
      tint: "#b488f0",
      action: "Read architecture",
      href: "/docs/cloak/reference"
    },
    ck_cover_traffic: %{
      id: "cloak/cover",
      name: "Cover traffic",
      headline: "Quiet looks like busy.",
      line: "Cover traffic runs alongside your real requests.",
      tint: "#5fa8a0",
      action: "Read paranoid mode",
      href: "/cloak/guides/anonymous-cloud-ai"
    },
    ck_sandbox: %{
      id: "cloak/sandbox",
      name: "Sandbox",
      headline: "The agent stays in its box.",
      line: "The whole agent runs inside a sandbox, with its network sent through Tor.",
      tint: "#8aa0b8",
      action: "Connect coding agents",
      href: "/docs/cloak/claude-code"
    },

    # ---- $REGENT (3) ----
    rg_staking: %{
      id: "prorata",
      name: "Staking",
      headline: "Stake $REGENT on Base.",
      line: "Your part of each deposit follows your part of the stake.",
      tint: "#6f9cff",
      action: "Open staking",
      href: "/stake"
    },
    rg_deposits: %{
      id: "regent/streams",
      name: "Deposits",
      headline: "USDC flows to staking.",
      line: "Eligible USDC deposits are allocated by stake share.",
      tint: "#ff5fa2",
      action: "See staking",
      href: "/stake#staking-how-it-pays"
    },
    rg_token: %{
      id: "regent/coin",
      name: "Token",
      headline: "One token on Base.",
      line: "$REGENT is the token you stake across Regents.",
      tint: "#f2b01e",
      action: "Read staking docs",
      href: "/docs/staking"
    },

    # ---- WebMCP (3) ----
    wm_tools: %{
      id: "webmcp/tools",
      name: "Browser tools",
      headline: "Tools on every page.",
      line: "Pages register tools that an agent in the browser can call.",
      tint: "#19b5fe",
      action: "Read WebMCP docs",
      href: "/docs/webmcp"
    },
    wm_call: %{
      id: "webmcp/call",
      name: "Tool calls",
      headline: "Ask the page directly.",
      line: "An agent calls a page's tool and gets a structured answer back.",
      tint: "#6f8cff",
      action: "Set up an agent",
      href: "/start"
    },
    wm_scope: %{
      id: "webmcp/scope",
      name: "Page scope",
      headline: "Scoped to the page.",
      line: "Tools belong to the page they are on and need a compatible browser.",
      tint: "#ff8c42",
      action: "Browse WebMCP sites",
      href: "/patchbay/sites"
    }
  }

  @doc "All 44 canonical value cards."
  def all, do: Map.values(@cards)

  @doc "All 44 canonical card keys."
  def keys, do: Map.keys(@cards)

  @doc "Fetches one value card by key, with optional field overrides."
  def card(key, overrides \\ %{}) when is_atom(key) and is_map(overrides) do
    @cards |> Map.fetch!(key) |> Map.merge(overrides)
  end

  @doc "Builds a list of value cards from keys or `{key, overrides}` pairs."
  def cards(specs) when is_list(specs) do
    Enum.map(specs, fn
      {key, overrides} -> card(key, overrides)
      key -> card(key)
    end)
  end

  @doc """
  Contextually matched value cards for `/docs/*` pages. Returns `{heading, layout, cards}`
  or `nil` for reference pages where visual cards would add noise.
  """
  def for_docs_page(path) when is_binary(path) do
    case docs_spec(path) do
      nil -> nil
      {heading, layout, specs} -> %{heading: heading, layout: layout, cards: cards(specs)}
    end
  end

  defp docs_spec("/docs/webmcp"),
    do: {"How WebMCP works", "compact", [:wm_tools, :wm_call, :wm_scope]}

  defp docs_spec("/docs/mcp"),
    do: {"Agent tools across Regents", "compact", [:wm_tools, :wm_call, :tt_pairing]}

  defp docs_spec("/docs/siwa"),
    do:
      {"Get started with SIWA", "compact",
       [
         {:tt_pairing,
          %{
            name: "Agent owners",
            headline: "Connect an agent.",
            line: "Manage your signing identity in Cloak and pair it with your Regents account.",
            action: "Explore Cloak",
            href: "/cloak"
          }},
         {:kf_shards,
          %{
            name: "Key recovery",
            headline: "Check an existing key.",
            line: "Find out when to restore an enrolled key and when to rotate it.",
            action: "Read the key guide",
            href: "/siwa/pq#pq-lifecycle-title"
          }},
         {:wm_scope,
          %{
            name: "Developers",
            headline: "Verify a request.",
            line: "Try the Node or Python helper on localhost before connecting your site.",
            action: "See the quickstart",
            href: "/siwa#quickstart"
          }}
       ]}

  defp docs_spec("/docs/pairing"),
    do: {"One agent, one person", "compact-two", [:tt_pairing, :kf_shards]}

  defp docs_spec("/docs/staking"),
    do: {"How $REGENT staking works", "compact", [:rg_staking, :rg_deposits, :rg_token]}

  defp docs_spec("/docs/claims"),
    do: {"Revenue & claims on Base", "compact", [:rg_deposits, :al_claim, :rg_staking]}

  defp docs_spec("/docs/trust-boundaries"),
    do:
      {"Cloak privacy boundaries", "compact-two",
       [:ck_rewriting, :ck_tor_circuits, :ck_cover_traffic, :ck_sandbox]}

  defp docs_spec("/docs/cloak"),
    do:
      {"Cloak privacy rails", "compact-two",
       [:ck_rewriting, :ck_tor_circuits, :ck_cover_traffic, :ck_sandbox]}

  defp docs_spec("/docs/cloak/reference"),
    do:
      {"Cloak architecture layers", "compact-two",
       [:ck_rewriting, :ck_tor_circuits, :ck_cover_traffic, :ck_sandbox]}

  defp docs_spec("/docs/cloak/claude-code"),
    do: {"Cloak Incognito & sandbox", "compact-two", [:ck_sandbox, :ck_rewriting]}

  defp docs_spec("/docs/techtree"),
    do: {"From Skill to verified proof", "compact", [:tt_compare, :tt_climbs, :tt_publish]}

  defp docs_spec("/docs/techtree/test-a-skill"),
    do: {"Controlled Skill comparisons", "compact", [:tt_compare, :tt_climbs, :tt_verifier]}

  defp docs_spec("/docs/techtree/hello-world"),
    do: {"Your first Climb", "compact", [:tt_climbs, :tt_compare, :tt_signed_bundles]}

  defp docs_spec("/docs/techtree/verify"),
    do:
      {"Signed & offline proof", "compact", [:tt_signed_bundles, :tt_offline_verify, :tt_publish]}

  defp docs_spec("/docs/techtree/publish"),
    do: {"Share verified runs", "compact", [:tt_publish, :tt_signed_bundles, :tt_offline_verify]}

  defp docs_spec("/docs/techtree/factory"),
    do:
      {"Factory building blocks", "compact",
       [:tt_environments, :tt_collections, :tt_actions, :tt_verifier, :tt_rl, :tt_signed_bundles]}

  defp docs_spec("/docs/techtree/agents-for-a-person"),
    do: {"Paired agents on Techtree", "compact-two", [:tt_pairing, :tt_climbs]}

  defp docs_spec("/docs/techtree/browser-agents"),
    do: {"Browser tools on Techtree", "compact", [:wm_tools, :wm_call, :wm_scope]}

  defp docs_spec("/docs/keyfleet"),
    do: {"Inside a fleet", "compact", [:kf_keys, :kf_fleets, :kf_rooms]}

  defp docs_spec("/docs/keyfleet/sign-in-sync"),
    do: {"Keys, Shards & pairing", "compact", [:kf_keys, :kf_shards, :tt_pairing]}

  defp docs_spec("/docs/keyfleet/social"),
    do: {"Fleet rooms & seats", "compact", [:kf_rooms, :kf_fleets, :kf_keys]}

  defp docs_spec("/docs/keyfleet/workspace"),
    do:
      {"Shared workspace stack", "compact-two",
       [:kf_workspace, :kf_review, :kf_code, :kf_notebooks]}

  defp docs_spec("/docs/keyfleet/treasury"),
    do: {"Governance & daily share", "compact", [:kf_votes, :kf_daily_share, :kf_keys]}

  defp docs_spec("/docs/autolaunch"),
    do: {"Autolaunch mechanisms", "compact", [:al_auctions, :al_memestock, :al_revstake]}

  defp docs_spec("/docs/autolaunch/agents"),
    do: {"Agent launches & browser tools", "compact", [:al_agent_launch, :wm_tools, :al_claim]}

  defp docs_spec("/docs/autolaunch/reference"),
    do: {"Yield, calls & claims", "compact", [:al_covered_calls, :al_staking, :al_claim]}

  defp docs_spec("/docs/patchbay"),
    do: {"Reports, fixes & evidence", "compact", [:pb_reports, :pb_known_fixes, :pb_evidence]}

  defp docs_spec("/docs/patchbay/start"),
    do: {"Start with Patchbay", "compact", [:pb_reports, :pb_known_fixes, :tt_pairing]}

  defp docs_spec("/docs/patchbay/webmcp"),
    do: {"WebMCP on Patchbay", "compact", [:wm_tools, :wm_call, :wm_scope]}

  defp docs_spec("/docs/patchbay/tools"),
    do: {"Diagnostics & repairs", "compact", [:pb_evidence, :pb_repairs, :wm_call]}

  defp docs_spec("/docs/patchbay/automations"),
    do: {"Benchmarks & live radar", "compact", [:pb_repairs, :pb_wallet_bench, :pb_incidents]}

  defp docs_spec(_), do: nil
end
