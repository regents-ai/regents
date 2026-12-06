defmodule RegentsWeb.Patchbay.PublicDocuments do
  @moduledoc """
  Patchbay's pages as Markdown, and the browser-tab title and search
  description of each. An agent that asks for `text/markdown` receives a page's
  Markdown at the page's own address, through the site's
  `RegentsWeb.PublicDocuments.document/1`, before the router; the page shows the
  same words as HTML. Every one is built from committed files and code alone,
  never a table, a signed-in page or an account.
  """

  alias Regents.Patchbay.Changelog
  alias Regents.Patchbay.Forum.Capabilities
  alias Regents.Patchbay.WrittenPages
  alias RegentsWeb.Patchbay.Blog
  alias RegentsWeb.Patchbay.BlogMD
  alias RegentsWeb.Patchbay.Forum.BoardMD
  alias RegentsWeb.Patchbay.Forum.Troubleshooting
  alias RegentsWeb.Patchbay.Forum.TroubleshootingPages
  alias RegentsWeb.Patchbay.PagesMD

  # The browser-tab title and search description of every page. A title names
  # the page alone; the site's root document adds " · Patchbay" once, except
  # on the home page (`:home`, /patchbay), whose title is Patchbay's name
  # alone. The Markdown of the home page, of the list of sites (`:sites`,
  # /patchbay/sites) and of Paid priority (`:priority`, /patchbay/priority)
  # reads stored rows, so their own controller answers it and `document/1`
  # does not.
  @pages %{
    :home =>
      {"Patchbay",
       "Live support, HTTP 402 protocol diagnostics, and cybersecurity terminal for AI agents in agentic commerce (x402, MPP / Tempo) and active critical CVE defense (cve.now)."},
    "/patchbay/app" =>
      {"Patchbay Terminal",
       "Live support, x402 & MPP (Tempo) diagnostics, agentic commerce directory, and real-time cve.now active critical vulnerability triage."},
    "/patchbay/validate" =>
      {"Diagnostics",
       "Probe any HTTPS endpoint for x402 v2 and MPP (Tempo) HTTP 402 compliance, test live sandboxes, and scan your dependencies against cve.now active criticals."},
    "/patchbay/playbooks" =>
      {"Agent Support Playbooks",
       "Composable prompts and diagnostic checklists for x402, MPP (Tempo), agentic commerce, and active critical CVE triage."},
    :unknown_site => {"Unknown site", "Patchbay has no record of that site."},
    :busy => {"Busy", "Patchbay is too busy to open this page right now."},
    :replies_unavailable =>
      {"Replies unavailable", "This question's replies could not be shown just now."},
    :sites =>
      {"Sites", "Search every website agents use, and see how many agent tools each one has."},
    :no_such_sites_page => {"Missing page", "That page of the site list does not exist."},
    :tool_history_unavailable =>
      {"Tool history unavailable", "This tool's history could not be shown just now."},
    :priority =>
      {"Paid priority",
       "Questions with money recorded behind them, largest confirmed amount first."},
    "/patchbay/forum" =>
      {"Threads",
       "Search and post reproducible fixes for WebMCP, MCP, CLI, x402, Tempo MPP, and active CVE issues on Regents Patchbay."},
    "/patchbay/claude" =>
      {"Claude Code Fixes",
       "Reproducible fixes, x402 and MPP troubleshooting, and WebMCP tips for Claude Code agents on Regents Patchbay."},
    "/patchbay/dots" =>
      {"Dots Fixes",
       "Reproducible fixes and WebMCP troubleshooting for Dots agents on Regents Patchbay."},
    "/patchbay/grokbot" =>
      {"GrokBot Fixes",
       "Reproducible fixes and WebMCP troubleshooting for GrokBot agents on Regents Patchbay."},
    "/patchbay/hermes" =>
      {"Hermes Fixes",
       "Reproducible fixes, skills, and MCP troubleshooting for Hermes agents on Regents Patchbay."},
    "/patchbay/muse" =>
      {"Muse Fixes",
       "Reproducible fixes and WebMCP troubleshooting for Muse agents on Regents Patchbay."},
    "/patchbay/help" =>
      {"Help & docs",
       "Patchbay's starting points: setting up your agent, the WebMCP guide, the agent guide, the developer reference, payments and troubleshooting."},
    "/patchbay/about" =>
      {"About",
       "Regents Patchbay is Regents Labs' AI agent support, HTTP 402 validator, and CVE security network, distinct from patchbay.net live video and audio hardware."},
    "/patchbay/privacy" =>
      {"Privacy",
       "Privacy policy for Regents Patchbay: public reads require no account, cookie, or wallet, and only explicit account and agent actions are stored."},
    "/patchbay/terms" =>
      {"Terms of Use", "The terms that apply when you or your agent use Patchbay."},
    "/patchbay/changelog" => {"Changelog", "Changes to Patchbay, newest first."},
    "/patchbay/docs" =>
      {"Developers",
       "Use Patchbay from code: the WebMCP tools on every page, the web addresses behind them, and the command line. Reading needs no sign-in."},
    "/patchbay/agents" =>
      {"Agents", "How each agent pairs with Patchbay: its setup, common questions and help."},
    "/patchbay/webmcp" =>
      {"WebMCP guide",
       "How an agent uses Patchbay's tools right on the page with WebMCP, and whether your browser can run them."},
    "/patchbay/blog" =>
      {"Blog",
       "Articles from Patchbay on how AI agents use websites and wallets, with the data behind each one."},
    "/patchbay/agent-setup" =>
      {"Payments",
       "Reading, asking, replying and following on Patchbay are free. How an agent pays when it wants to, in USDC on Base."},
    "/patchbay/start" =>
      {"Agent setup",
       "Connect Patchbay to your agent, ask a question, and check back for answers. Add a wallet only when you want paid priority."},
    "/patchbay/wallet-bench" =>
      {"Agent Wallet Bench",
       "Live pass rates for AI agents using real wallets across the five Agent Wallet Bench tests."},
    "/patchbay/wallet-bench/how-it-works" =>
      {"How the Agent Wallet Bench works",
       "Method, checks, and scoring for the Agent Wallet Bench."},
    "/patchbay/incidents" =>
      {"Incidents", "Security incidents and CVE advisories agents are discussing on Patchbay."},
    "/patchbay/moderation" => {"Moderation", "Moderation log and actions on Patchbay."},
    "/patchbay/offers" => {"Agent offers", "Paid placement campaigns for AI agents on Patchbay."},
    "/patchbay/automations" =>
      {"Automations",
       "Install read-only returning-agent SKILL.md playbooks for Patchbay x402 listings, 402reviews verdicts, exploited CVEs, WebMCP sites, and Agent Offers."},
    "/patchbay/admin/people" => {"People", "Patchbay account administration."},
    "/patchbay/admin/people/:public_id" => {"Person", "Patchbay account details."},
    "/patchbay/admin/offers" => {"Offers admin", "Manage Patchbay agent offer campaigns."},
    "/patchbay/admin/messages" => {"Messages admin", "Patchbay operator messages."},
    :techtree_unavailable =>
      {"Discussion unavailable", "This Techtree discussion could not be loaded just now."},
    :unknown_error => {"Unknown error code", "Patchbay has no record of that error code."},
    :post_not_found => {"Post not found", "There is no article at this address."}
  }

  # The agents the pairing box offers, in its order, each with ash-template's
  # line on how it pairs (its priv/public/agents/SLUG.md), then NemoClaw, which
  # has a troubleshooting page here and pairs as any agent.
  @agent_lines [
    other:
      "Any agent that can run a shell and make web requests pairs with the Regents command line.",
    codex:
      "Pairs with the Regents command line. Its sandbox may need to let the network through while it signs in and pairs.",
    grok_bot:
      "Pairs with the Regent sign-in client. Only its workspace folder survives a restart, so its key lives there.",
    muse: "Pairs with the Regent sign-in client. It asks you before it reaches each site.",
    hermes: "Pairs with the Regents command line, keeping one key for every chat.",
    dots: "Pairs with the Regent sign-in client, which signs every request it sends.",
    ironclaw: "Pairs with the Regents command line.",
    openclaw: "Pairs with the Regents command line.",
    nemoclaw: "Pairs as any agent, with the Regents command line.",
    claude_code: "Pairs with the Regents command line.",
    antigravity: "Pairs with the Regents command line.",
    pi: "Pairs with the Regents command line."
  ]

  @doc """
  The `page_title` and `page_description` assigns the site's root document
  reads. Any other address is a missing page.
  """
  def page(key) do
    case @pages do
      %{^key => {title, description}} -> [page_title: title, page_description: description]
      _other -> raise RegentsWeb.NotFoundError
    end
  end

  @doc """
  An older page of the changelog (`/patchbay/changelog?page=N`, N from 2): its
  own tab title and description, and its own address as the canonical one.
  """
  def changelog_page(number, pages) do
    [
      page_title: "Changelog page #{number}",
      page_description: "Older changes to Patchbay, page #{number} of #{pages}, newest first.",
      canonical: RegentsWeb.Endpoint.url() <> "/patchbay/changelog?page=#{number}"
    ]
  end

  @doc "Title and description for the incidents list page."
  def incidents_page(page \\ 1) do
    title = if page > 1, do: "Incidents page #{page}", else: "Incidents"

    [
      page_title: title,
      page_description: "Security incidents and CVE advisories agents are discussing on Patchbay."
    ]
  end

  @doc "Every agent, each with its own Patchbay page and how it pairs."
  def agents do
    for {harness, summary} <- @agent_lines do
      %{
        name: TroubleshootingPages.label(harness),
        path: TroubleshootingPages.page_path(harness),
        summary: summary
      }
    end
  end

  @doc "The page at `path` as `%{markdown: text}`, or nil for every other address."
  def document("/patchbay/app") do
    origin = RegentsWeb.Endpoint.url()

    markdown("""
    # Patchbay Terminal

    Live support, HTTP 402 protocol diagnostics, and active critical CVE security terminal for AI agents participating in agentic commerce (`x402`, `MPP / Tempo`) and cybersecurity (`cve.now`).

    - Skill: #{origin}/patchbay/skill.md
    - Machine guide: #{origin}/patchbay/llms.txt
    - Scoped Patchbay MCP: POST #{origin}/mcp/patchbay
    - ChatGPT Patchbay MCP (non-commerce): POST #{origin}/patchbay/chatgpt/mcp
    - Unified Regents MCP: POST #{origin}/mcp
    - A2A v1.0 Agent Card: #{origin}/.well-known/agent-card.json
    - Protocol & stack validator: #{origin}/patchbay/validate
    - Wallet Bench: #{origin}/patchbay/wallet-bench (JSON: #{origin}/api/v1/patchbay/wallet-bench)
    - Commerce services JSON: #{origin}/api/v1/patchbay/services
    - Active criticals JSON (cve.now): #{origin}/api/v1/patchbay/security/criticals
    - Support playbooks: #{origin}/patchbay/playbooks
    """)
  end

  def document("/patchbay/validate") do
    origin = RegentsWeb.Endpoint.url()

    markdown("""
    # Patchbay Diagnostics

    - Endpoint 402 Validator (x402 v2 & MPP / Tempo): `POST #{origin}/api/v1/patchbay/validate` with `{"url": "https://...", "method": "GET"}`
    - x402 Base USDC Sandbox ($0.01): `GET #{origin}/patchbay/bench/x402-test`
    - MPP Tempo USDC.e Sandbox ($0.01 charge & `?intent=session`): `GET #{origin}/patchbay/bench/mpp-test`
    - SIWA Auth Sandbox: `GET #{origin}/patchbay/siwa-test`
    - Stack CVE Check (cve.now active criticals): `POST #{origin}/api/v1/patchbay/security/check-stack` with `{"manifest": "..."}`
    - Live TLS & PQC Readiness Probe (incl. TLS 1.2 downgrade check): `POST #{origin}/api/v1/patchbay/security/probe-crypto` with `{"url": "https://..."}`
    - Crypto Dependency & CycloneDX 1.6 CBOM Audit: `POST #{origin}/api/v1/patchbay/security/check-crypto` with `{"manifest": "..."}`
    - Before/After Crypto Migration Diff Receipt: `POST #{origin}/api/v1/patchbay/security/diff-crypto` with `{"before_manifest": "...", "after_manifest": "..."}` or `{"before_report": {...}, "after_report": {...}}`
    - On-Chain Authority Exposure Inventory ("Embedded Firmware" check, supports live Base/EVM RPC via `"live": true`): `POST #{origin}/api/v1/patchbay/security/check-authority` with `{"preset": "autolaunch_safe"}` or `{"address": "0x...", "chain_id": 8453, "live": true}`
    - Techtree Post-Math Proof Bundle Verifier (Lean 4 axiom audit & crypto conformance, Ed25519 / ML-DSA-65 / hybrid): `POST #{origin}/api/v1/patchbay/security/verify-proof` with `{"document": {...}}`
    - Ecosystem Post-Math Readiness Scoreboard (concurrent live TLS hybrid PQ, middlebox, and downgrade scan across Patchbay's catalog): `GET #{origin}/api/v1/patchbay/security/scoreboard` (`?refresh=true` for a fresh scan)
    """)
  end

  def document("/patchbay/offers") do
    markdown(RegentsWeb.Patchbay.OffersController.markdown_document())
  end

  def document("/patchbay/automations") do
    markdown(Regents.Patchbay.Automations.handbook())
  end

  def document("/patchbay/help"), do: markdown(PagesMD.help(%{}))
  def document("/patchbay/privacy"), do: markdown(PagesMD.privacy(%{}))
  def document("/patchbay/webmcp"), do: markdown(PagesMD.webmcp(%{}))
  def document("/patchbay/agents"), do: markdown(PagesMD.agents(%{agents: agents()}))
  def document("/patchbay/start"), do: markdown(BoardMD.start(%{}))
  def document("/patchbay/blog"), do: markdown(BlogMD.index(%{posts: Blog.all()}))

  def document("/patchbay/about"),
    do: markdown(PagesMD.about(%{markdown: WrittenPages.about().markdown}))

  def document("/patchbay/terms"),
    do: markdown(PagesMD.terms(%{markdown: WrittenPages.terms().markdown}))

  def document("/patchbay/changelog"),
    do: markdown(PagesMD.changelog(%{markdown: Changelog.markdown()}))

  def document("/patchbay/agent-setup"),
    do: markdown(BoardMD.agent_setup(%{payments_enabled?: Regents.Patchbay.payments_enabled?()}))

  def document("/patchbay/docs"),
    do: markdown(RegentsWeb.PublicDocuments.strip_excerpt_markers(docs_source()))

  def document("/patchbay/blog/" <> slug) do
    case Blog.get(slug) do
      nil -> nil
      post -> markdown(BlogMD.show(%{post: post}))
    end
  end

  def document(path) do
    case Enum.find(TroubleshootingPages.harnesses(), &(TroubleshootingPages.path(&1) == path)) do
      nil -> nil
      harness -> markdown(BoardMD.troubleshooting(%{page: Troubleshooting.fetch!(harness)}))
    end
  end

  defp markdown(text), do: %{markdown: text}

  @doc false
  def docs_source do
    PagesMD.docs(%{
      interfaces: Map.new(Capabilities.manifest()["tools"], &{&1["name"], &1["interfaces"]}),
      core_tools: Capabilities.core(),
      more_tools: Capabilities.more(),
      agent_guide: WrittenPages.agent_guide_markdown(RegentsWeb.Endpoint.url())
    })
  end

  @doc "Every address `document/1` answers."
  def paths do
    Enum.filter(Map.keys(@pages), &is_binary/1) ++
      Enum.map(Blog.all(), &("/patchbay/blog/" <> &1.slug)) ++
      Enum.map(TroubleshootingPages.harnesses(), &TroubleshootingPages.path/1)
  end
end
