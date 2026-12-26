defmodule RegentsWeb.Router do
  use RegentsWeb, :router

  alias RegentsWeb.ContentSecurityPolicy
  require RegentsWeb.Techtree

  # ContentSecurityPolicy builds this policy; Sobelow cannot evaluate its value.
  # sobelow_skip ["Config.CSP"]
  pipeline :browser do
    plug RegentsWeb.Plugs.BrowserDefaults, product: "regents"
    plug RegentsWeb.Plugs.ResearchMapMarkdown
    plug :accepts, ["html"]
    plug :protect_from_forgery

    # These pages can start wallet sign-in.
    plug :put_secure_browser_headers, %{
      "content-security-policy" => ContentSecurityPolicy.sign_in()
    }

    plug :stake_policy
  end

  defp stake_policy(%{path_info: ["stake"]} = conn, _opts),
    do: put_resp_header(conn, "content-security-policy", ContentSecurityPolicy.stake())

  defp stake_policy(conn, _opts), do: conn

  # Patchbay's pages: the browser pipeline, also answering Markdown, so a Patchbay
  # page asked for as Markdown is answered by its own controller, as on
  # patchbay.help, and a missing record answers 404.
  # ContentSecurityPolicy builds this policy; Sobelow cannot evaluate its value.
  # sobelow_skip ["Config.CSP"]
  pipeline :patchbay_browser do
    plug :accepts, ["html", "md"]
    plug RegentsWeb.Plugs.BrowserDefaults, product: "regents"
    plug :protect_from_forgery

    # These pages can start wallet sign-in.
    plug :put_secure_browser_headers, %{
      "content-security-policy" => ContentSecurityPolicy.sign_in()
    }

    plug RegentsWeb.Patchbay.Plugs.ForumSession, issue: true
    plug RegentsWeb.Patchbay.Plugs.CurrentProfile
  end

  pipeline :patchbay_signed_request do
    plug RegentsWeb.Plugs.ReadOnly
    plug :put_site_edition, :main
    plug RegentsWeb.Patchbay.Plugs.SignedBudget
    plug :patchbay_proof
  end

  pipeline :patchbay_agent_context do
    plug RegentsWeb.Patchbay.Plugs.PairedAgent
  end

  pipeline :patchbay_wallet_author do
    plug RegentsWeb.Plugs.ReadOnly
    plug :put_site_edition, :main
    plug RegentsWeb.Patchbay.Plugs.SignedBudget
    plug RegentsWeb.Patchbay.Plugs.WalletAuthor
  end

  pipeline :patchbay_agent_payment_admission do
    plug RegentsWeb.Patchbay.Plugs.AgentPaymentAdmission
  end

  pipeline :patchbay_payment_budget do
    plug RegentsWeb.Patchbay.Plugs.PaymentBudget
  end

  pipeline :patchbay_hello_proof do
    plug RegentsWeb.Plugs.ReadOnly
    plug RegentsWeb.Patchbay.Plugs.SignedBudget
    plug RegentsWeb.Patchbay.Plugs.HelloProof
  end

  pipeline :patchbay_siwa_test do
    plug :put_format, "json"
    plug RegentsWeb.Plugs.LaunchGate
    plug RegentsWeb.Plugs.ReadOnly
    plug RegentsWeb.Patchbay.Plugs.SignedBudget
    plug RegentsWeb.Patchbay.Plugs.SiwaTestProof
  end

  pipeline :patchbay_x402_test do
    plug :accepts, ["json"]
    plug RegentsWeb.Plugs.LaunchGate
    plug RegentsWeb.Plugs.ReadOnly
    plug RegentsWeb.Patchbay.Plugs.X402Test
  end

  # sobelow_skip ["Config.CSP"]
  pipeline :patchbay_forum_tools do
    plug :accepts, ["json"]
    plug RegentsWeb.Plugs.LaunchGate
    plug RegentsWeb.Plugs.ReadOnly
    plug :put_site_edition, :main
    plug :fetch_session
    plug :enforce_session_authority
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug RegentsWeb.Patchbay.Plugs.ForumSession
    plug RegentsWeb.Patchbay.Plugs.CurrentProfile
  end

  pipeline :patchbay_api do
    plug :accepts, ["json"]
    plug RegentsWeb.Plugs.LaunchGate
    plug :fetch_query_params
    plug :put_site_edition, :main
  end

  pipeline :patchbay_public do
    plug RegentsWeb.Plugs.LaunchGate
    plug :put_site_edition, :main
  end

  # ContentSecurityPolicy builds this policy; Sobelow cannot evaluate its value.
  # sobelow_skip ["Config.CSP"]
  pipeline :patchbay_html_or_json do
    plug :accepts, ["html", "md", "json"]
    plug :fetch_session
    plug :enforce_session_authority
    plug :fetch_live_flash
    plug RegentsWeb.Plugs.RequireArticleAdmin
    plug RegentsWeb.Plugs.Theme
    plug RegentsWeb.Plugs.BrowserPreferences
    plug :put_root_layout, html: {RegentsWeb.Layouts, :root}
    plug :put_product, "patchbay"
    plug :put_current_path
    plug :put_site_edition, :main
    plug :put_layout, html: {RegentsWeb.Patchbay.Layouts, :app}
    plug RegentsWeb.Plugs.LaunchGate
    plug :protect_from_forgery

    plug :put_secure_browser_headers, %{
      "content-security-policy" => ContentSecurityPolicy.sign_in()
    }

    plug RegentsWeb.Patchbay.Plugs.ForumSession, issue: true
    plug RegentsWeb.Patchbay.Plugs.CurrentProfile
  end

  pipeline :patchbay_require_profile do
    plug RegentsWeb.Patchbay.Plugs.RequireProfile
  end

  pipeline :patchbay_payments do
    plug RegentsWeb.Patchbay.Plugs.ForumSession, issue: true
  end

  pipeline :patchbay_offers do
    plug RegentsWeb.Patchbay.OffersGate
  end

  pipeline :agents_pair_limit do
    plug :limit_agent_pair
  end

  pipeline :api do
    plug :accepts, ["json"]
    plug RegentsWeb.Plugs.LaunchGate
  end

  pipeline :cloak_api do
    plug :accepts, ["json"]
    plug RegentsWeb.Plugs.LaunchGate
    plug RegentsWeb.Plugs.ReadOnly
  end

  pipeline :public_sse do
    plug RegentsWeb.Plugs.LaunchGate
  end

  # Where the site only reads, no agent is paired here, so a signed request is
  # refused plainly before the sign-in service is asked.
  pipeline :paired_agent do
    plug RegentsWeb.Plugs.ReadOnly
    plug RegentsWeb.Account.PairedAgent
  end

  pipeline :human_api do
    plug :fetch_session
    plug :enforce_session_authority
    plug :protect_from_forgery
    plug :private_response
  end

  # Signing in, agents' own requests and signed-in reads, refused plainly where
  # the site only reads (`Regents.read_only?/0`).
  pipeline :read_only do
    plug RegentsWeb.Plugs.ReadOnly
  end

  # Optional recipient resolution for call-less Skill Uplift POSTs: verifies a
  # signed SIWA agent (via PairedAgent) or a signed-in browser session + CSRF
  # token (via PersonOrAgent) without halting anonymous callers, so the
  # controller can still validate archives (422 at $0) before enforcing 401
  # recipient_account_required ahead of 402 or payment settlement.
  pipeline :techtree_skills_x402_auth do
    plug RegentsWeb.Plugs.ReadOnly
    plug :resolve_optional_person_or_agent
  end

  # Optional read-only caller resolution for tenant-aware public feeds such as
  # Failure Library & Detectors (returns public entries when anonymous, plus
  # private entries when signed in as a human or paired SIWA agent).
  pipeline :techtree_optional_read_auth do
    plug :resolve_optional_person_or_agent
  end

  # The profile API's owner: the person signed in here, with the forms token on a
  # change, or the person a paired agent acts for (RegentsWeb.Account.ProfileOwner).
  pipeline :profile_owner do
    plug RegentsWeb.Account.ProfileOwner
  end

  # ContentSecurityPolicy builds this policy; Sobelow cannot evaluate its value.
  # sobelow_skip ["Config.CSP"]
  pipeline :public_documents do
    plug :accepts, ["html"]
    plug :fetch_session
    # Read only, for the Agent Message form a page may hold (`AgentMessage`).
    plug :enforce_session_authority
    plug RegentsWeb.Plugs.Theme
    plug RegentsWeb.Plugs.BrowserPreferences
    plug :put_root_layout, html: {RegentsWeb.Layouts, :root}
    plug :put_product, "regents"
    plug :protect_from_forgery

    # Reading only: these pages never start sign-in, so they send no referrer.
    plug :put_secure_browser_headers, %{
      "content-security-policy" => ContentSecurityPolicy.reading(),
      "referrer-policy" => "no-referrer"
    }
  end

  # The saved errors and the not-found response share the reading policy.
  # RegentsWeb.ErrorsAdmin checks access on both the request and the socket.
  # ContentSecurityPolicy builds this policy; Sobelow cannot evaluate its value.
  # sobelow_skip ["Config.CSP"]
  pipeline :errors_admin do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :enforce_session_authority
    plug :protect_from_forgery

    plug :put_secure_browser_headers, %{
      "content-security-policy" => ContentSecurityPolicy.reading(),
      "referrer-policy" => "no-referrer"
    }

    plug RegentsWeb.ErrorsAdmin
  end

  pipeline :pilot_founder do
    plug RegentsWeb.ErrorsAdmin, :pilot_founder
  end

  # The team's own pages after the admin check above: the site's page frame.
  pipeline :admin_page do
    plug :fetch_live_flash
    plug RegentsWeb.Plugs.Theme
    plug RegentsWeb.Plugs.BrowserPreferences
    plug :put_root_layout, html: {RegentsWeb.Layouts, :root}
    plug :put_product, "regents"
  end

  # Techtree's pages: the page is Techtree's (its palette and stylesheets), read
  # inside Techtree's own frame (RegentsWeb.Techtree), also answering Markdown
  # via PageMarkdown when asked with `Accept: text/markdown`.
  # ContentSecurityPolicy builds this policy; Sobelow cannot evaluate its value.
  # sobelow_skip ["Config.CSP"]
  pipeline :techtree_browser do
    plug :put_current_path
    plug :accepts, ["html", "md"]
    plug RegentsWeb.Plugs.BrowserDefaults, product: "techtree"
    plug :protect_from_forgery

    plug :put_secure_browser_headers, %{
      "content-security-policy" => ContentSecurityPolicy.sign_in()
    }

    plug RegentsWeb.Techtree.Plugs.PageMarkdown
  end

  # sobelow_skip ["Config.CSP"]
  pipeline :swarm_verify do
    plug :put_secure_browser_headers, %{
      "content-security-policy" => ContentSecurityPolicy.swarm_verify()
    }
  end

  pipeline :techtree_procedures do
    plug RegentsWeb.Plugs.ProceduresCsp
  end

  pipeline :techtree do
    plug :put_product, "techtree"
    plug :put_layout, html: {RegentsWeb.Techtree.Layouts, :app}
  end

  # Binary downloads on Techtree's browser session (project archive): no HTML/MD
  # content negotiation and no PageMarkdown interception, so `Accept: application/gzip`
  # and `*/*` work cleanly while preserving session authority and secure headers.
  # sobelow_skip ["Config.CSP"]
  pipeline :techtree_download do
    plug :fetch_session
    plug :enforce_session_authority
    plug RegentsWeb.Plugs.LaunchGate
    plug :protect_from_forgery

    plug :put_secure_browser_headers, %{
      "content-security-policy" => ContentSecurityPolicy.reading()
    }
  end

  # Binary downloads on Techtree's agent API (project archive): no `:accepts, ["json"]`
  # so `Accept: application/gzip` or `application/octet-stream` succeed while JSON
  # error responses still format as JSON.
  pipeline :techtree_api_download do
    plug :put_format, "json"
    plug RegentsWeb.Plugs.LaunchGate
  end

  # The unified hosted MCP server: refused on the read-only venue, then admitted
  # by McpAgent (public skill catalog, SIWA paired agent or Regents.OAuth Bearer token). No cookies or
  # sessions are read.
  pipeline :mcp do
    plug :put_format, "json"
    plug RegentsWeb.Plugs.LaunchGate
    plug RegentsWeb.Plugs.ReadOnly
    plug RegentsWeb.Plugs.McpAgent, connector: :unified
  end

  pipeline :mcp_patchbay do
    plug :put_format, "json"
    plug RegentsWeb.Plugs.LaunchGate
    plug RegentsWeb.Plugs.ReadOnly
    plug RegentsWeb.Plugs.McpAgent, connector: :patchbay
  end

  pipeline :mcp_patchbay_chatgpt do
    plug :put_format, "json"
    plug RegentsWeb.Plugs.LaunchGate
    plug RegentsWeb.Plugs.ReadOnly
    plug RegentsWeb.Plugs.McpAgent, connector: :patchbay_chatgpt
  end

  pipeline :mcp_autolaunch do
    plug :put_format, "json"
    plug RegentsWeb.Plugs.LaunchGate
    plug RegentsWeb.Plugs.ReadOnly
    plug RegentsWeb.Plugs.McpAgent, connector: :autolaunch
  end

  pipeline :mcp_techtree do
    plug :put_format, "json"
    plug RegentsWeb.Plugs.LaunchGate
    plug RegentsWeb.Plugs.ReadOnly
    plug RegentsWeb.Plugs.McpAgent, connector: :techtree
  end

  pipeline :mcp_docs do
    plug :put_format, "json"
    plug RegentsWeb.Plugs.LaunchGate
    plug RegentsWeb.Plugs.ReadOnly
    plug RegentsWeb.Plugs.McpAgent, connector: :docs
  end

  pipeline :mcp_keyfleet do
    plug :put_format, "json"
    plug RegentsWeb.Plugs.LaunchGate
    plug RegentsWeb.Plugs.ReadOnly
    plug RegentsWeb.Plugs.McpAgent, connector: :keyfleet
  end

  pipeline :mcp_workspace do
    plug :put_format, "json"
    plug RegentsWeb.Plugs.LaunchGate
    plug RegentsWeb.Plugs.ReadOnly
    plug RegentsWeb.Plugs.McpAgent, connector: :workspace
  end

  # Google / Linux Foundation A2A v1.0 JSON-RPC + HTTP/REST + SSE endpoint.
  # No `:accepts` plug so `Accept: text/event-stream` is admitted cleanly.
  pipeline :a2a do
    plug :put_format, "json"
    plug RegentsWeb.Plugs.LaunchGate
    plug RegentsWeb.Plugs.A2AAuth
  end

  # Keyfleet's pages: the page is Keyfleet's (its stylesheets), read inside
  # Keyfleet's own frame (RegentsWeb.Keyfleet).
  pipeline :keyfleet do
    plug :put_product, "keyfleet"
    plug :put_layout, html: {RegentsWeb.Keyfleet.Layouts, :app}
  end

  # The root layout draws the harbour's sea (`RegentsWeb.Keyfleet.HarbourSeaLive`)
  # behind Keyfleet's shell pages.
  pipeline :keyfleet_sea do
    plug :put_harbour_sea
  end

  # Keyfleet's open fleet directory in Markdown.
  # ContentSecurityPolicy builds this policy; Sobelow cannot evaluate its value.
  # sobelow_skip ["Config.CSP"]
  pipeline :keyfleet_directory do
    plug :put_format, "md"
    plug RegentsWeb.Plugs.LaunchGate

    plug :put_secure_browser_headers, %{
      "content-security-policy" => ContentSecurityPolicy.reading()
    }
  end

  # Keyfleet's signed agent endpoints refuse requests against coming-soon fleets
  # and validate query strings and JSON body shapes before controllers run.
  pipeline :keyfleet_agent do
    plug RegentsWeb.Keyfleet.Plugs.AgentRequest
    plug RegentsWeb.Keyfleet.Plugs.FleetComingSoon
  end

  # A signed agent's live feed: no `:accepts`, since the answer is an event
  # stream, which a JSON-only door would refuse. Its refusals are JSON.
  pipeline :keyfleet_agent_feed do
    plug :put_format, "json"
    plug RegentsWeb.Plugs.LaunchGate
  end

  pipeline :autolaunch_documents do
    plug :put_format, "json"
    plug RegentsWeb.Plugs.LaunchGate
    plug RegentsWeb.Autolaunch.Prelaunch
  end

  # Autolaunch's pages under /autolaunch/...: the page is Autolaunch's (its
  # stylesheets), read inside Autolaunch's own frame (RegentsWeb.Autolaunch).
  pipeline :autolaunch_prelaunch do
    plug RegentsWeb.Autolaunch.Prelaunch
  end

  pipeline :autolaunch_agent_swaps do
    plug :admit_autolaunch_feature, Regents.Autolaunch.AgentSwap
  end

  pipeline :autolaunch_agent_payments do
    plug :admit_autolaunch_feature, Regents.Autolaunch.AgentPayment
  end

  pipeline :autolaunch_agent_finish do
    plug :admit_autolaunch_feature, Regents.Autolaunch.AgentFinish
  end

  pipeline :autolaunch_agent_staking do
    plug :admit_autolaunch_feature, Regents.Autolaunch.AgentStake
  end

  defp admit_autolaunch_feature(conn, feature) do
    if feature.enabled?() do
      conn
    else
      raise Phoenix.Router.NoRouteError, conn: conn, router: __MODULE__
    end
  end

  # ContentSecurityPolicy builds this policy, as it does for the browser pipeline.
  # sobelow_skip ["Config.CSP"]
  pipeline :autolaunch do
    plug RegentsWeb.Autolaunch.Prelaunch

    plug :put_secure_browser_headers, %{
      "content-security-policy" => ContentSecurityPolicy.autolaunch()
    }

    plug :put_product, "autolaunch"
    plug :put_layout, html: {RegentsWeb.Autolaunch.Layouts, :app}
  end

  # Patchbay's pages under /patchbay/...: the page is Patchbay's (its
  # stylesheets), read inside Patchbay's own frame (RegentsWeb.Patchbay).
  pipeline :patchbay do
    plug :put_product, "patchbay"
    plug :put_site_edition, :main
    plug :put_layout, html: {RegentsWeb.Patchbay.Layouts, :app}
  end

  # Marketing pages: mark the root document with `data-marketing`, `data-page`,
  # and the page's product identity so the marketing bar, framed layout, and
  # product palettes apply strictly on `/`, `/techtree`, `/keyfleet`,
  # `/autolaunch`, and `/patchbay`.
  pipeline :marketing_home do
    plug :put_product, "regents"
    plug :put_marketing_page, "home"
  end

  pipeline :marketing_techtree do
    plug :put_product, "techtree"
    plug :put_marketing_page, "product"
  end

  pipeline :marketing_keyfleet do
    plug :put_product, "keyfleet"
    plug :put_marketing_page, "product"
  end

  pipeline :marketing_autolaunch do
    plug :put_product, "autolaunch"
    plug :put_marketing_page, "product"
  end

  pipeline :marketing_patchbay do
    plug :put_product, "patchbay"
    plug :put_marketing_page, "product"
  end

  pipeline :marketing_cloak do
    plug :put_product, "cloak"
    plug :put_marketing_page, "product"
  end

  pipeline :marketing_ios do
    plug :put_product, "regents"
    plug :put_marketing_page, "product"
  end

  pipeline :marketing_siwa do
    plug :put_product, "siwa"
    plug :put_marketing_page, "product"
  end

  def put_marketing_page(conn, page), do: assign(conn, :marketing_page, page)

  def enforce_session_authority(conn, _opts) do
    RegentsWeb.Account.PrivySessionController.enforce_authority(conn)
  end

  defp resolve_optional_person_or_agent(%{assigns: %{actor: actor}} = conn, _opts)
       when not is_nil(actor),
       do: conn

  defp resolve_optional_person_or_agent(conn, _opts) do
    cond do
      Siwa.AgentAuthPlug.signed_request?(conn) ->
        RegentsWeb.Account.PersonOrAgent.call(conn, [])

      is_function(conn.private[:plug_session_fetch], 1) ->
        RegentsWeb.Account.PersonOrAgent.call(conn, [])

      true ->
        conn
    end
  end

  defp private_response(conn, _opts),
    do: put_resp_header(conn, "cache-control", "private, no-store")

  # The product a page belongs to, one of `Regent.Site.products/0`'s ids. The root
  # layout puts it on the page as `data-product`, with its brand (`data-brand`) and
  # the home colour (`data-home`). A shell page names its own (`RouteCatalog`).
  def put_product(conn, product), do: assign(conn, :site_product, product)

  def put_current_path(conn, _opts), do: assign(conn, :current_path, conn.request_path)

  defp patchbay_proof(conn, _opts) do
    put_private(conn, :paired_agent_proof,
      hooks: RegentsWeb.Patchbay.Plugs.PairedAgent,
      query: :signed
    )
  end

  def put_site_edition(conn, edition), do: assign(conn, :site_edition, edition)

  def put_harbour_sea(conn, _opts), do: assign(conn, :harbour_sea, true)

  if Application.compile_env(:regents, :local_showcase, false) do
    # ContentSecurityPolicy builds this policy; Sobelow cannot evaluate its value.
    # sobelow_skip ["Config.CSP"]
    pipeline :local_showcase do
      plug RegentsWeb.Showcase.LocalOnly
      plug :accepts, ["html", "json"]
      plug :fetch_session
      plug :enforce_session_authority
      plug :fetch_live_flash
      plug RegentsWeb.Plugs.Theme
      plug RegentsWeb.Plugs.BrowserPreferences
      plug :put_root_layout, html: {RegentsWeb.Layouts, :root}
      plug :put_product, "regents"
      plug :protect_from_forgery

      # The showcase includes the sign-in window and frames its own preview.
      plug :put_secure_browser_headers, %{
        "content-security-policy" => ContentSecurityPolicy.showcase()
      }
    end

    scope "/showcase", RegentsWeb do
      pipe_through :local_showcase
      get "/catalog", Showcase.CatalogController, :show
      get "/style.css", Showcase.CatalogController, :style

      live_session :local_showcase,
        session: {RegentsWeb.Live.Session, :render_context, []},
        on_mount: [RegentsWeb.Showcase.LocalOnly, {RegentsWeb.Live.Session, :load_human}] do
        live "/", ShowcaseLive, :index
        live "/preview", ShowcaseLive, :preview
        live "/privy", PrivyShowcaseLive, :index
        live "/break-ui", Showcase.BreakUiLive, :index
        live "/break-ui/admin-pilots", AdminPilotsLive, :index
        live "/break-ui/admin-pilots/:id", AdminPilotsLive, :show
      end
    end

    # The motion lab, local like the rest of the showcase.
    scope "/", RegentsWeb do
      pipe_through :local_showcase

      live_session :motion_lab,
        session: {RegentsWeb.Live.Session, :render_context, []},
        on_mount: [RegentsWeb.Showcase.LocalOnly] do
        live "/animations", AnimationsLive, :index
      end
    end
  end

  scope "/", RegentsWeb do
    get "/healthz", HealthController, :show
    get "/developers", PublicPagesController, :developers
    get "/blog", PublicPagesController, :redirect_blog
    get "/blog/:slug", PublicPagesController, :redirect_blog_post
    get "/staking", PublicPagesController, :redirect_staking
    get "/products", PublicPagesController, :redirect_products
    get "/security", PublicPagesController, :redirect_security
    get "/ios", PublicPagesController, :redirect_ios
    get "/ios.md", PublicPagesController, :redirect_ios_md
    get "/docs/cloak/cloud/malibu", PublicPagesController, :redirect_cloak_malibu
    get "/docs/cloak/cloud/malibu.md", PublicPagesController, :redirect_cloak_malibu_md
    get "/docs/cloak/work/ecosystem", PublicPagesController, :redirect_cloak_work_ecosystem
    get "/docs/cloak/work/ecosystem.md", PublicPagesController, :redirect_cloak_work_ecosystem_md
    get "/openapi.json", PublicPagesController, :openapi
    get "/sitemap.xml", PublicPagesController, :sitemap
    get "/robots.txt", PublicPagesController, :robots
    post "/ask", NLWebController, :ask, log: false
    get "/schemamap.xml", NLWebController, :schema_map
    get "/feeds/docs.jsonl", NLWebController, :docs_feed
    get "/auth.md", PublicPagesController, :auth
    get "/sandbox", PublicPagesController, :sandbox
    get "/sandbox/api/agent/v1/account", PublicPagesController, :sandbox_account
    get "/docs/llms.txt", PublicPagesController, :docs_llms
    get "/styles/error-dashboard.css", PublicPagesController, :error_dashboard_css
    get "/capabilities.json", PublicPagesController, :capabilities
    get "/agents.md", PublicPagesController, :agents
    get "/skill.md", PublicPagesController, :skill
    get "/pricing.md", PublicPagesController, :pricing
    get "/index.md", PublicPagesController, :home_markdown
    get "/docs.md", PublicPagesController, :docs_markdown
    get "/docs-search.json", PublicPagesController, :docs_search

    get "/llms.txt", PublicPagesController, :llms
    get "/llms-full.txt", PublicPagesController, :llms_full
    get "/server.json", PublicPagesController, :server_registry
    get "/mcp/server-card", PublicPagesController, :mcp_server_card
    get "/mcp/:connector/server-card", PublicPagesController, :scoped_mcp_server_card
    get "/.well-known/security.txt", PublicPagesController, :security

    get "/.well-known/apple-app-site-association",
        PublicPagesController,
        :apple_app_site_association

    get "/.well-known/assetlinks.json",
        PublicPagesController,
        :assetlinks

    get "/.well-known/api-catalog", PublicPagesController, :api_catalog
    get "/.well-known/ard.json", PublicPagesController, :ard_catalog
    get "/.well-known/ai-catalog.json", PublicPagesController, :ai_catalog
    get "/.well-known/mcp/server-card", PublicPagesController, :mcp_server_card
    get "/.well-known/mcp/server-card.json", PublicPagesController, :mcp_server_card
    get "/.well-known/agent-card.json", A2AController, :agent_card
    get "/.well-known/agent.json", A2AController, :agent_card
    get "/.well-known/agent-skills/index.json", PublicPagesController, :agent_skills_index
    get "/.well-known/agent-skills/regents/SKILL.md", PublicPagesController, :agent_skills_regents
    get "/.well-known/hub-jwks.json", Keyfleet.HubJwksController, :show
    get "/paper-pro-daily.md", PaperPageController, :show
    get "/paper-pro-daily/feed.xml", ReadingFeedController, :papers_rss
    get "/paper-pro-daily/pictures/:id", PaperPictureController, :show
    get "/paper-pro-daily/share.png", PaperPictureController, :page_share
    get "/paper-pro-daily/map/share.png", PaperPictureController, :map_share
    get "/paper-pro-daily/:paper/share.png", PaperPictureController, :paper_share
    get "/articles/feed.xml", ReadingFeedController, :articles_rss
    get "/articles/covers/:slug", BlogCoverController, :show
    get "/agents/:wallet/picture", Account.AgentPictureController, :show
    get "/agents/:agent/skill.md", PublicPagesController, :agent_skill

    scope "/autolaunch", Autolaunch do
      get "/images/:id/:digest", PublicPagesController, :image_launch
      get "/images/:id/:digest/:size", PublicPagesController, :image_launch
      get "/stock-images/:id/:digest", PublicPagesController, :image_stock
      get "/stock-images/:id/:digest/:size", PublicPagesController, :image_stock
      get "/auctions/:symbol/:tail/share.png", ShareCardController, :auction
      get "/auctions/:symbol/:tail/share.mp4", ShareCardController, :auction_video
      get "/tokens/:symbol/:tail/share.png", ShareCardController, :token
      get "/tokens/:symbol/:tail/share.mp4", ShareCardController, :token_video
      get "/tokens/:symbol/:tail/wallets/:wallet/share.mp4", ShareCardController, :wallet_video

      get "/auctions/:symbol/:tail/wallets/:wallet/share.mp4",
          ShareCardController,
          :auction_wallet_video

      get "/stock/isolated-afters/terms/:hash", MarketApiController, :exposure_terms
      get "/stock/isolated-afters/:series/share.png", ShareCardController, :exposure
      get "/stock/isolated-afters/:series/share.mp4", ShareCardController, :exposure_video

      get "/stock/isolated-afters/:series/wallets/:wallet/share.mp4",
          ShareCardController,
          :exposure_wallet_video

      get "/stock/covered-call/:symbol/share.png", ShareCardController, :covered_calls
      get "/stock/covered-call/:symbol/share.mp4", ShareCardController, :covered_calls_video

      get "/stock/covered-call/:symbol/wallets/:wallet/share.mp4",
          ShareCardController,
          :covered_calls_wallet_video

      get "/auctions/:auction_id/share.png", PublicPagesController, :old_base_auction_image

      get "/robinhood/auctions/:auction/share.png",
          PublicPagesController,
          :old_robinhood_auction_image

      get "/auctions/:auction_id", PublicPagesController, :old_base_auction
      get "/robinhood/auctions/:auction", PublicPagesController, :old_robinhood_auction
      get "/tokens/:token_id", PublicPagesController, :old_base_token
      get "/robinhood/tokens/:token", PublicPagesController, :old_robinhood_token
    end

    get "/keyfleet/share/:file", Keyfleet.ShareCardController, :show
    get "/keyfleet/share/projects/:fleet_id/:file", Keyfleet.ShareCardController, :project
    get "/cloak/llms.txt", ProductAgentDocsController, :llms, private: %{product: "cloak"}
    get "/cloak/agents.md", ProductAgentDocsController, :agents, private: %{product: "cloak"}
    get "/cloak/capabilities.json", Cloak.CapabilitiesController, :show
    get "/cloak/benchmarks.md", Cloak.BenchmarksCardController, :index_md
    get "/cloak/benchmarks/card/:file", Cloak.BenchmarksCardController, :show
    get "/cloak/vs.md", Cloak.ComparisonsController, :index_md

    for slug <- ~w(
          llama-app
          unsloth
          hermes-desktop
          official-websites
          company-web-platforms
          railoxide-wallet
          ollama-open-webui
          lm-studio
          openrouter
        ) do
      get "/cloak/vs/#{slug}.md", Cloak.ComparisonsController, :show_md, private: %{slug: slug}
    end

    get "/cloak/vs/:slug/index.md", Cloak.ComparisonsController, :show_md
  end

  scope "/", RegentsWeb do
    pipe_through :public_documents

    get "/changelog", PublicPagesController, :changelog
    get "/changelog/:product", PublicPagesController, :changelog
    get "/status", PublicPagesController, :status
    get "/status/feedback", PublicPagesController, :status_feedback
    post "/status/feedback", PublicPagesController, :submit_status_feedback
    post "/status/feedback/check", PublicPagesController, :check_status_feedback
    get "/math", PublicPagesController, :math
    get "/agents", PublicPagesController, :show
    get "/agents/:agent", PublicPagesController, :show
  end

  scope "/api/v1" do
    pipe_through :public_sse
    get "/status/payments/stream", RegentsWeb.PublicPagesController, :payments_stream
  end

  scope "/api/v1" do
    pipe_through :api
    get "/health", RegentsWeb.HealthController, :status
    get "/status/product-metrics", RegentsWeb.PublicPagesController, :product_metrics
    get "/status/payments", RegentsWeb.PublicPagesController, :payments_feed
    get "/staking/summary", RegentsWeb.AgentCapabilityController, :stake_summary
    get "/docs", RegentsWeb.PublicPagesController, :document, assigns: %{document: "/docs"}
    get "/docs/search", RegentsWeb.AgentCapabilityController, :docs_search
    get "/docs/read", RegentsWeb.AgentCapabilityController, :docs_read
    get "/pages/:page", RegentsWeb.PublicPagesController, :page
    get "/products", RegentsWeb.ProductsController, :index
    get "/products/:slug", RegentsWeb.ProductsController, :show
    get "/agent-contract", RegentsWeb.AgentContractController, :show
    get "/site-tools", RegentsWeb.SiteToolsController, :index
    get "/regents/:slug", RegentsWeb.Account.PublicRegentController, :show
    get "/site-tools/:site", RegentsWeb.SiteToolsController, :show
    get "/cloak/benchmarks", RegentsWeb.Cloak.BenchmarksApiController, :index
    post "/cloak/benchmarks", RegentsWeb.Cloak.BenchmarksApiController, :create

    for product <- ~w(patchbay techtree autolaunch keyfleet) do
      get "/#{product}/capabilities", RegentsWeb.ProductCapabilitiesController, :show,
        private: %{product: product}
    end
  end

  # Reads for the person a Privy sign-in names.
  scope "/api/v1" do
    pipe_through [:api, :read_only]
    get "/claims", RegentsWeb.Account.OwnedClaimsController, :index
    get "/staking/position", RegentsWeb.Stake.StakingPositionController, :show
    get "/mobile/account", RegentsWeb.Account.MobileAccountController, :show

    post "/mobile/qr-auth/challenges",
         RegentsWeb.Account.MobileAccountController,
         :create_challenge

    get "/mobile/qr-auth/:challenge_id",
        RegentsWeb.Account.MobileAccountController,
        :show_challenge

    post "/mobile/qr-auth/confirm", RegentsWeb.Account.MobileAccountController, :confirm_challenge
    post "/mobile/qr-auth/approve", RegentsWeb.Account.MobileAccountController, :confirm_challenge
  end

  # Unified Privy-authenticated Techtree Uplift orders & verified `.tar.gz`
  # package downloads for Cloak Desktop (macOS/Windows/Linux) and Regents Mobile
  # (iOS/Android), supporting device tokens, paired Privy tokens, and Bearer JWTs.
  scope "/api/v1/account/techtree", RegentsWeb.Account do
    pipe_through :cloak_api
    get "/orders", TechtreeOrdersController, :index
  end

  scope "/api/v1/account/techtree", RegentsWeb.Account do
    pipe_through :techtree_api_download
    get "/orders/:id/package", TechtreeOrdersController, :package
  end

  # Cloak Trio identity, device-link, directory, presence, and unified inbox endpoints.
  scope "/api/v1/cloak", RegentsWeb.Cloak do
    pipe_through :cloak_api

    post "/device-link/start", DeviceLinkController, :start
    post "/device-link/poll", DeviceLinkController, :poll
    post "/device-link/revoke", DeviceLinkController, :revoke
    get "/device-link/:link_id", DeviceLinkController, :show
    post "/device-link/:link_id/decision", DeviceLinkController, :decision
    get "/account/summary", AccountController, :summary
    post "/presence", AccountController, :presence
    get "/directory", DirectoryController, :index
    post "/directory/machines/:machine_id/pass", DirectoryController, :mint_pass
    get "/inbox", InboxController, :index
    post "/inbox", InboxController, :create
    post "/inbox/:id/ack", InboxController, :ack
  end

  # The person's own shared profile (RegentIdentity.HTTP), for its owner.
  scope "/api/v1" do
    pipe_through [:api, :read_only, :profile_owner]
    forward "/profile", RegentIdentity.HTTP
  end

  scope "/api/v1/reading", RegentsWeb do
    pipe_through :api
    get "/papers", ReadingController, :papers
    get "/papers/map", ReadingController, :paper_map
    get "/papers/:id", ReadingController, :paper
    get "/articles", ReadingController, :articles
    get "/articles/:slug", ReadingController, :article
    get "/literature", ReadingController, :literature
  end

  scope "/api/agent/v1", RegentsWeb do
    pipe_through [:api, :paired_agent]
    get "/account", Account.AgentReadsController, :account
    get "/account/overview", Account.AgentReadsController, :overview
    get "/return-brief", AgentCapabilityController, :return_brief
    get "/account/profile", AgentCapabilityController, :profile
    get "/account/wallets", AgentCapabilityController, :account_wallets
    get "/account/connections", AgentCapabilityController, :account_connections
    get "/names/allowance", AgentCapabilityController, :name_allowance
    post "/names/check", AgentCapabilityController, :name_check
    post "/names/claim-free", AgentCapabilityController, :name_claim_free
    post "/staking/prepare", AgentCapabilityController, :stake_prepare_steps
    get "/redeem/summary", AgentCapabilityController, :redeem_summary
    post "/redeem/prepare", AgentCapabilityController, :redeem_prepare_steps
    post "/claims", Account.OwnedClaimsController, :agent_index
    get "/staking/position", Stake.StakingPositionController, :agent_show
  end

  # A paired agent's private message for the site's team.
  scope "/api/v1", RegentsWeb do
    pipe_through [:api, :paired_agent]
    post "/messages/:topic", MessagesController, :leave
  end

  # A paired agent's read of its person's Points, at the same path on every site.
  scope "/api/v1/account", RegentsWeb do
    pipe_through [:api, :paired_agent]
    get "/points", Account.AgentReadsController, :points
  end

  # Model Climb proofs: a paired agent sends its person's signed proofs and reads
  # them back; each is private to that person.
  scope "/api/v1/techtree/model-climb", RegentsWeb.Techtree do
    pipe_through [:api, :paired_agent]
    post "/reports", ModelClimbReportController, :create
    get "/reports", ModelClimbReportController, :index
    get "/reports/:digest", ModelClimbReportController, :show
  end

  # A paired agent's reads of the projects Techtree's team delivered to its
  # person, and its Uplift Factory order requests; each is private to that person.
  scope "/api/v1/techtree/account", RegentsWeb.Techtree do
    pipe_through [:api, :paired_agent]
    get "/projects", AgentAccountController, :projects
    get "/projects/:id", AgentAccountController, :project
    get "/orders", AccountOrdersController, :index
    get "/orders/active", AccountOrdersController, :active
    get "/orders/past", AccountOrdersController, :past
    post "/orders", AccountOrdersController, :create
    post "/orders/skills-promo", AccountOrdersController, :create_skills_promo
    get "/orders/:id", AccountOrdersController, :show
    get "/orders/:id/status", AccountOrdersController, :status
    post "/orders/:id/adoption-plan", AccountOrdersController, :plan_adoption
    post "/orders/:id/adoption-report", AccountOrdersController, :report_adoption
    post "/orders/:id/cancel", AccountOrdersController, :cancel
    post "/orders/:id/confirm-payment", AccountOrdersController, :confirm_payment
    post "/orders/:id/authorize-payment", AccountOrdersController, :authorize_payment
    post "/orders/:id/materials", AccountOrdersController, :materials
  end

  scope "/api/v1/techtree/account", RegentsWeb.Techtree do
    pipe_through [:techtree_api_download, :paired_agent]
    get "/projects/:id/package", AgentAccountController, :package
    get "/orders/:id/trace", PilotTraceController, :paired
    get "/orders/:id/events", AccountOrdersController, :events
  end

  # Operator-authenticated Uplift Factory OrderBridge endpoints
  # (`Authorization: Bearer <token>`, constant-time check inside controller).
  scope "/api/v1/techtree/factory", RegentsWeb.Techtree do
    pipe_through [:api, :read_only]
    post "/heartbeat", FactoryOrdersController, :heartbeat
    get "/orders", FactoryOrdersController, :index
    post "/orders/:id/progress", FactoryOrdersController, :progress
    post "/orders/:id/deliver", FactoryOrdersController, :deliver
    post "/orders/:id/fail", FactoryOrdersController, :fail
    get "/orders/:id/charge", FactoryOrdersController, :charge
    post "/orders/:id/charge/confirm", FactoryOrdersController, :confirm_charge
    get "/orders/:id/refund", FactoryOrdersController, :refund
    post "/orders/:id/refund/confirm", FactoryOrdersController, :confirm_refund
  end

  scope "/api/v1/techtree/factory", RegentsWeb.Techtree do
    pipe_through [:techtree_api_download, :read_only]
    post "/orders/:id/claim", FactoryOrdersController, :claim
  end

  # Techtree's catalog and public run log, read by anyone: the exact bytes the
  # catalog and its bootstrap release were generated as, each object by its
  # digest, one Climb's summary, the published Results with each one's submitted
  # bundle, and a published Skill (RegentsWeb.Techtree.ExactResponse).
  scope "/api/v1/techtree", RegentsWeb.Techtree do
    pipe_through :api
    get "/catalog", CatalogController, :index
    get "/experiments", ExperimentsController, :index
    get "/bootstrap", BootstrapController, :show
    get "/objects/:digest", ObjectController, :show
    get "/climbs/:slug", ClimbController, :show
    get "/publications", PublicationController, :index
    get "/publications/:bundle_digest", PublicationController, :show
    get "/publications/:bundle_digest/bundle", PublicationController, :bundle
    get "/publication-keys/:key_id", PublicationKeyController, :show
    get "/skills/audit", SkillsAuditController, :index
    get "/skills/uplift", SkillsX402Controller, :discovery
    options "/skills/uplift", SkillsX402Controller, :preflight
    options "/skills/check", SkillsX402Controller, :preflight
    get "/skills/uplift/x402", SkillsX402Controller, :discovery
    options "/skills/uplift/x402", SkillsX402Controller, :preflight
    get "/skills/uplift/mpp", SkillsX402Controller, :discovery
    options "/skills/uplift/mpp", SkillsX402Controller, :preflight
    get "/skills/uplift/stripe", SkillsX402Controller, :discovery
    options "/skills/uplift/stripe", SkillsX402Controller, :preflight
    get "/skills/uplift/x402/:id", SkillsX402Controller, :show
    get "/skills/uplift/mpp/:id", SkillsX402Controller, :show
    get "/skills/uplift/stripe/:id", SkillsX402Controller, :show
    get "/skills/uplift/:id", SkillsX402Controller, :show
    get "/environments/uplift", SkillsX402Controller, :discovery
    options "/environments/uplift", SkillsX402Controller, :preflight
    get "/environments/uplift/x402", SkillsX402Controller, :discovery
    options "/environments/uplift/x402", SkillsX402Controller, :preflight
    get "/environments/uplift/mpp", SkillsX402Controller, :discovery
    options "/environments/uplift/mpp", SkillsX402Controller, :preflight
    get "/environments/uplift/stripe", SkillsX402Controller, :discovery
    options "/environments/uplift/stripe", SkillsX402Controller, :preflight
    get "/environments/uplift/x402/:id", SkillsX402Controller, :show
    get "/environments/uplift/mpp/:id", SkillsX402Controller, :show
    get "/environments/uplift/stripe/:id", SkillsX402Controller, :show
    get "/environments/uplift/:id", SkillsX402Controller, :show
    get "/agent-bench", SkillsX402Controller, :discovery
    options "/agent-bench", SkillsX402Controller, :preflight
    get "/agent-bench/x402", SkillsX402Controller, :discovery
    options "/agent-bench/x402", SkillsX402Controller, :preflight
    get "/agent-bench/mpp", SkillsX402Controller, :discovery
    options "/agent-bench/mpp", SkillsX402Controller, :preflight
    get "/agent-bench/stripe", SkillsX402Controller, :discovery
    options "/agent-bench/stripe", SkillsX402Controller, :preflight
    get "/agent-bench/x402/:id", SkillsX402Controller, :show
    get "/agent-bench/mpp/:id", SkillsX402Controller, :show
    get "/agent-bench/stripe/:id", SkillsX402Controller, :show
    get "/agent-bench/:id", SkillsX402Controller, :show
    get "/trace-diagnosis", SkillsX402Controller, :discovery
    options "/trace-diagnosis", SkillsX402Controller, :preflight
    get "/trace-diagnosis/x402", SkillsX402Controller, :discovery
    options "/trace-diagnosis/x402", SkillsX402Controller, :preflight
    get "/trace-diagnosis/mpp", SkillsX402Controller, :discovery
    options "/trace-diagnosis/mpp", SkillsX402Controller, :preflight
    get "/trace-diagnosis/stripe", SkillsX402Controller, :discovery
    options "/trace-diagnosis/stripe", SkillsX402Controller, :preflight
    get "/trace-diagnosis/x402/:id", SkillsX402Controller, :show
    get "/trace-diagnosis/mpp/:id", SkillsX402Controller, :show
    get "/trace-diagnosis/stripe/:id", SkillsX402Controller, :show
    get "/trace-diagnosis/:id", SkillsX402Controller, :show
    get "/codebase-rl", SkillsX402Controller, :discovery
    options "/codebase-rl", SkillsX402Controller, :preflight
    get "/codebase-rl/x402", SkillsX402Controller, :discovery
    options "/codebase-rl/x402", SkillsX402Controller, :preflight
    get "/codebase-rl/mpp", SkillsX402Controller, :discovery
    options "/codebase-rl/mpp", SkillsX402Controller, :preflight
    get "/codebase-rl/stripe", SkillsX402Controller, :discovery
    options "/codebase-rl/stripe", SkillsX402Controller, :preflight
    get "/codebase-rl/x402/:id", SkillsX402Controller, :show
    get "/codebase-rl/mpp/:id", SkillsX402Controller, :show
    get "/codebase-rl/stripe/:id", SkillsX402Controller, :show
    get "/codebase-rl/:id", SkillsX402Controller, :show
    get "/environments", EnvironmentsController, :api_index
    get "/environments/:id", EnvironmentsController, :api_show
    get "/skills/:root_digest", PublishedSkillController, :show
    get "/formal-proofs", FormalProofsController, :index
    get "/formal-proofs/:digest", FormalProofsController, :show
    post "/upload-preflight", AccountOrdersController, :upload_preflight
  end

  scope "/api/v1/techtree", RegentsWeb.Techtree do
    pipe_through [:api, :techtree_optional_read_auth]
    get "/failures", FailureLibraryController, :index
    get "/detectors", FailureLibraryController, :detectors
  end

  # Binary .tar.gz downloads and live SSE streams for Skill Uplift orders must
  # accept non-JSON Accept headers (browsers send text/html or text/event-stream,
  # CLI/API clients send application/gzip).
  scope "/api/v1/techtree", RegentsWeb.Techtree do
    pipe_through :techtree_api_download
    get "/skills/uplift/x402/:id/events", SkillsX402Controller, :events
    get "/skills/uplift/mpp/:id/events", SkillsX402Controller, :events
    get "/skills/uplift/stripe/:id/events", SkillsX402Controller, :events
    get "/skills/uplift/:id/events", SkillsX402Controller, :events
    get "/skills/uplift/x402/:id/package", SkillsX402Controller, :package
    get "/skills/uplift/mpp/:id/package", SkillsX402Controller, :package
    get "/skills/uplift/stripe/:id/package", SkillsX402Controller, :package
    get "/skills/uplift/:id/package", SkillsX402Controller, :package
    post "/skills/uplift/x402/:id/package", SkillsX402Controller, :download_package
    post "/skills/uplift/mpp/:id/package", SkillsX402Controller, :download_package
    post "/skills/uplift/stripe/:id/package", SkillsX402Controller, :download_package
    post "/skills/uplift/:id/package", SkillsX402Controller, :download_package
    get "/environments/uplift/x402/:id/events", SkillsX402Controller, :events
    get "/environments/uplift/mpp/:id/events", SkillsX402Controller, :events
    get "/environments/uplift/stripe/:id/events", SkillsX402Controller, :events
    get "/environments/uplift/:id/events", SkillsX402Controller, :events
    get "/environments/uplift/x402/:id/package", SkillsX402Controller, :package
    get "/environments/uplift/mpp/:id/package", SkillsX402Controller, :package
    get "/environments/uplift/stripe/:id/package", SkillsX402Controller, :package
    get "/environments/uplift/:id/package", SkillsX402Controller, :package
    post "/environments/uplift/x402/:id/package", SkillsX402Controller, :download_package
    post "/environments/uplift/mpp/:id/package", SkillsX402Controller, :download_package
    post "/environments/uplift/stripe/:id/package", SkillsX402Controller, :download_package
    post "/environments/uplift/:id/package", SkillsX402Controller, :download_package
    get "/agent-bench/x402/:id/events", SkillsX402Controller, :events
    get "/agent-bench/mpp/:id/events", SkillsX402Controller, :events
    get "/agent-bench/stripe/:id/events", SkillsX402Controller, :events
    get "/agent-bench/:id/events", SkillsX402Controller, :events
    get "/agent-bench/x402/:id/package", SkillsX402Controller, :package
    get "/agent-bench/mpp/:id/package", SkillsX402Controller, :package
    get "/agent-bench/stripe/:id/package", SkillsX402Controller, :package
    get "/agent-bench/:id/package", SkillsX402Controller, :package
    post "/agent-bench/x402/:id/package", SkillsX402Controller, :download_package
    post "/agent-bench/mpp/:id/package", SkillsX402Controller, :download_package
    post "/agent-bench/stripe/:id/package", SkillsX402Controller, :download_package
    post "/agent-bench/:id/package", SkillsX402Controller, :download_package
    get "/trace-diagnosis/x402/:id/events", SkillsX402Controller, :events
    get "/trace-diagnosis/mpp/:id/events", SkillsX402Controller, :events
    get "/trace-diagnosis/stripe/:id/events", SkillsX402Controller, :events
    get "/trace-diagnosis/:id/events", SkillsX402Controller, :events
    get "/trace-diagnosis/x402/:id/package", SkillsX402Controller, :package
    get "/trace-diagnosis/mpp/:id/package", SkillsX402Controller, :package
    get "/trace-diagnosis/stripe/:id/package", SkillsX402Controller, :package
    get "/trace-diagnosis/:id/package", SkillsX402Controller, :package
    post "/trace-diagnosis/x402/:id/package", SkillsX402Controller, :download_package
    post "/trace-diagnosis/mpp/:id/package", SkillsX402Controller, :download_package
    post "/trace-diagnosis/stripe/:id/package", SkillsX402Controller, :download_package
    post "/trace-diagnosis/:id/package", SkillsX402Controller, :download_package
    get "/codebase-rl/x402/:id/events", SkillsX402Controller, :events
    get "/codebase-rl/mpp/:id/events", SkillsX402Controller, :events
    get "/codebase-rl/stripe/:id/events", SkillsX402Controller, :events
    get "/codebase-rl/:id/events", SkillsX402Controller, :events
    get "/codebase-rl/x402/:id/package", SkillsX402Controller, :package
    get "/codebase-rl/mpp/:id/package", SkillsX402Controller, :package
    get "/codebase-rl/stripe/:id/package", SkillsX402Controller, :package
    get "/codebase-rl/:id/package", SkillsX402Controller, :package
    post "/codebase-rl/x402/:id/package", SkillsX402Controller, :download_package
    post "/codebase-rl/mpp/:id/package", SkillsX402Controller, :download_package
    post "/codebase-rl/stripe/:id/package", SkillsX402Controller, :download_package
    post "/codebase-rl/:id/package", SkillsX402Controller, :download_package
  end

  # Permissionless formal proof submission and signed Stripe webhooks: refused
  # automatically on the read-only preview venue by :read_only.
  scope "/api/v1/techtree", RegentsWeb.Techtree do
    pipe_through [:api, :read_only]
    post "/formal-proofs", FormalProofsController, :create
    post "/stripe/webhook", StripeWebhookController, :webhook
  end

  # Call-less x402 / MPP / Arc / Stripe Skill Uplift and Environment Uplift:
  # optionally resolves paired SIWA agent or signed-in human session, while
  # allowing permissionless wallet-only x402, MPP, and Stripe Checkout callers
  # to pay and receive packages.
  scope "/api/v1/techtree", RegentsWeb.Techtree do
    pipe_through [:api, :techtree_skills_x402_auth]
    post "/skills/uplift", SkillsX402Controller, :create
    post "/skills/check", SkillsX402Controller, :check_skill
    post "/skills/uplift/x402", SkillsX402Controller, :create
    post "/skills/uplift/mpp", SkillsX402Controller, :create
    post "/skills/uplift/stripe", SkillsX402Controller, :create_stripe
    post "/environments/uplift", SkillsX402Controller, :create
    post "/environments/uplift/x402", SkillsX402Controller, :create
    post "/environments/uplift/mpp", SkillsX402Controller, :create
    post "/environments/uplift/stripe", SkillsX402Controller, :create_stripe
    post "/agent-bench", SkillsX402Controller, :create
    post "/agent-bench/x402", SkillsX402Controller, :create
    post "/agent-bench/mpp", SkillsX402Controller, :create
    post "/agent-bench/stripe", SkillsX402Controller, :create_stripe
    post "/trace-diagnosis", SkillsX402Controller, :create
    post "/trace-diagnosis/x402", SkillsX402Controller, :create
    post "/trace-diagnosis/mpp", SkillsX402Controller, :create
    post "/trace-diagnosis/stripe", SkillsX402Controller, :create_stripe
    post "/codebase-rl", SkillsX402Controller, :create
    post "/codebase-rl/x402", SkillsX402Controller, :create
    post "/codebase-rl/mpp", SkillsX402Controller, :create
    post "/codebase-rl/stripe", SkillsX402Controller, :create_stripe
  end

  # Techtree's signed publication and withdrawal endpoint: paired agent only,
  # refused automatically on the read-only venue by :paired_agent.
  scope "/api/v1/techtree", RegentsWeb.Techtree do
    pipe_through [:api, :paired_agent]
    post "/publications", PublicationController, :create
  end

  scope "/api/agents/v1" do
    pipe_through [:api, :read_only, :agents_pair_limit]
    forward "/", RegentAgents.HTTP
  end

  # Connected-app OAuth sign-in (`Regents.OAuth`) and consent. Strictly refused
  # on the read-only venue; while the connector is off, protocol routes answer
  # 404 and consent is refused.
  scope "/", RegentsWeb do
    pipe_through [:api, :read_only]

    get "/.well-known/oauth-protected-resource", OAuthController, :resource_metadata
    get "/.well-known/oauth-protected-resource/mcp", OAuthController, :resource_metadata

    get "/.well-known/oauth-protected-resource/mcp/:connector",
        OAuthController,
        :scoped_resource_metadata

    get "/.well-known/oauth-protected-resource/mcp/patchbay/chatgpt/mcp",
        OAuthController,
        :redirect_patchbay_chatgpt_metadata

    get "/.well-known/oauth-protected-resource/patchbay/chatgpt/mcp",
        OAuthController,
        :scoped_resource_metadata

    get "/.well-known/oauth-protected-resource/a2a/v1",
        OAuthController,
        :scoped_resource_metadata

    get "/.well-known/oauth-authorization-server", OAuthController, :server_metadata
    post "/oauth/register", OAuthController, :register, log: false
    post "/oauth/token", OAuthController, :token, log: false
    post "/oauth/revoke", OAuthController, :revoke, log: false
  end

  scope "/oauth", RegentsWeb do
    pipe_through [:read_only, :browser]

    get "/authorize", OAuthController, :authorize, log: false
    post "/authorize", OAuthController, :approve, log: false
    get "/connections", OAuthController, :connections, log: false
    post "/connections/revoke", OAuthController, :revoke_connection, log: false
  end

  # Product-scoped hosted MCP servers (must be declared before `/mcp` catch-all).
  scope "/", RegentsWeb do
    pipe_through [:api, :read_only]

    match :*, "/mcp/patchbay/chatgpt/mcp", OAuthController, :redirect_patchbay_chatgpt_mcp
  end

  scope "/" do
    pipe_through :mcp_patchbay

    forward "/mcp/patchbay", RegentsWeb.Plugs.McpConnectorRouter, [connector: :patchbay],
      log: false
  end

  scope "/" do
    pipe_through :mcp_patchbay_chatgpt

    forward "/patchbay/chatgpt/mcp",
            RegentsWeb.Plugs.McpConnectorRouter,
            [connector: :patchbay_chatgpt],
            log: false
  end

  scope "/" do
    pipe_through :mcp_autolaunch

    forward "/mcp/autolaunch",
            RegentsWeb.Plugs.McpConnectorRouter,
            [connector: :autolaunch],
            log: false
  end

  scope "/" do
    pipe_through :mcp_techtree

    forward "/mcp/techtree", RegentsWeb.Plugs.McpConnectorRouter, [connector: :techtree],
      log: false
  end

  scope "/" do
    pipe_through :mcp_docs

    forward "/mcp/docs", RegentsWeb.Plugs.McpConnectorRouter, [connector: :docs], log: false
  end

  scope "/" do
    pipe_through :mcp_keyfleet

    forward "/mcp/keyfleet", RegentsWeb.Plugs.McpConnectorRouter, [connector: :keyfleet],
      log: false
  end

  scope "/" do
    pipe_through :mcp_workspace

    forward "/mcp/workspace",
            RegentsWeb.Plugs.McpConnectorRouter,
            [connector: :workspace],
            log: false
  end

  # Unified hosted MCP server at `/mcp`, spanning Regents identity tools,
  # Keyfleet workspaces, Autolaunch markets and wallet reviews, Patchbay forums
  # and Agent Offers, and Techtree results and benchmarks.
  scope "/" do
    pipe_through :mcp

    forward "/mcp",
            AshAi.Mcp.Router,
            [
              otp_app: :regents,
              mcp_name: "regents",
              instructions: &__MODULE__.mcp_instructions/1,
              list_ttl_ms: 0,
              read_ttl_ms: 0,
              cache_scope: "private",
              allowed_origins: &is_binary/1,
              tool_argument_transformer: &__MODULE__.mcp_check_input/3
            ],
            log: false
  end

  # Google / Linux Foundation A2A v1.0 JSON-RPC 2.0 + HTTP+JSON REST + SSE binding.
  scope "/a2a/v1", RegentsWeb do
    pipe_through :a2a

    post "/", A2AController, :rpc
    get "/extendedAgentCard", A2AController, :extended_agent_card
    get "/tasks", A2AController, :list_tasks
    get "/tasks/:id", A2AController, :get_task
    post "/tasks/:task_action", A2AController, :task_action
    post "/:message_action", A2AController, :message_action
  end

  @doc "Instructions returned on MCP initialize."
  defdelegate mcp_check_input(tool, arguments, context), to: RegentsWeb.McpInputCheck, as: :check

  def mcp_instructions(_opts), do: RegentsWeb.PublicDocuments.mcp_instructions()

  @doc false
  scope "/", RegentsWeb do
    pipe_through [:browser, :marketing_home]

    live_session :home, session: {RegentsWeb.Live.Session, :render_context, []} do
      live "/", HomeLive, :home
    end
  end

  scope "/", RegentsWeb do
    pipe_through [:browser, :marketing_techtree]

    live_session :marketing_techtree, session: {RegentsWeb.Live.Session, :render_context, []} do
      live "/techtree", MarketingProductLive, :techtree
    end
  end

  scope "/", RegentsWeb do
    pipe_through [:browser, :marketing_keyfleet]

    live_session :marketing_keyfleet, session: {RegentsWeb.Live.Session, :render_context, []} do
      live "/keyfleet", MarketingProductLive, :keyfleet
    end
  end

  scope "/", RegentsWeb do
    pipe_through [:browser, :marketing_autolaunch]

    live_session :marketing_autolaunch, session: {RegentsWeb.Live.Session, :render_context, []} do
      live "/autolaunch", MarketingProductLive, :autolaunch
    end
  end

  scope "/", RegentsWeb do
    pipe_through [:browser, :marketing_patchbay]

    live_session :marketing_patchbay, session: {RegentsWeb.Live.Session, :render_context, []} do
      live "/patchbay", MarketingProductLive, :patchbay
    end
  end

  scope "/", RegentsWeb do
    pipe_through [:browser, :marketing_cloak]

    get "/cloak/guides.md", Cloak.GuidesController, :index_md

    for slug <- ~w(
          anonymous-cloud-ai
          install-android
          earn-idle-darkbloom
          taskmarket
          taskmarket-advanced
          local-ai-and-library
          radial-command-wheel
          privacy-pools-v2-per-tx-tor
        ) do
      get "/cloak/guides/#{slug}.md", Cloak.GuidesController, :show_md, private: %{slug: slug}
    end

    get "/cloak/guides/:slug/index.md", Cloak.GuidesController, :show_md

    live_session :marketing_cloak, session: {RegentsWeb.Live.Session, :render_context, []} do
      live "/cloak", MarketingProductLive, :cloak
      live "/cloak/releases", MarketingProductLive, :cloak_releases
      live "/cloak/download", MarketingProductLive, :cloak_download_hub
      live "/cloak/download/mac", MarketingProductLive, :cloak_download
      live "/cloak/install", MarketingProductLive, :cloak_install
      live "/cloak/guides", Cloak.GuidesLive, :index
      live "/cloak/guides/:slug", Cloak.GuidesLive, :show
      live "/cloak/vs", Cloak.ComparisonsLive, :index
      live "/cloak/vs/:slug", Cloak.ComparisonsLive, :show
      live "/cloak/benchmarks", Cloak.BenchmarksLive, :index
      live "/cloak/benchmarks/machines/:id", Cloak.BenchmarksLive, :show
      live "/cloak/benchmarks/:id", Cloak.BenchmarksLive, :show
    end
  end

  scope "/", RegentsWeb do
    pipe_through [:browser, :marketing_ios]

    live_session :marketing_ios, session: {RegentsWeb.Live.Session, :render_context, []} do
      live "/mobile", MarketingProductLive, :ios
    end
  end

  scope "/", RegentsWeb do
    pipe_through [:browser, :marketing_siwa]

    live_session :marketing_siwa, session: {RegentsWeb.Live.Session, :render_context, []} do
      live "/siwa", MarketingProductLive, :siwa
      live "/siwa/security", MarketingProductLive, :siwa_security
      live "/siwa/pq", MarketingProductLive, :siwa_pq
    end
  end

  scope "/", RegentsWeb do
    pipe_through :browser

    get "/privacy", LegalController, :privacy
    get "/privacy/delete-account", LegalController, :delete_account
    get "/account/delete", LegalController, :redirect_delete_account
    get "/terms", LegalController, :terms
    get "/qr-auth", Account.MobileQrController, :landing
    get "/paper-pro-daily/map.md", PaperPageController, :show

    post "/visit-log", VisitLogController, :create, log: false

    live_session :product_shell,
      session: {RegentsWeb.Live.Session, :render_context, []},
      on_mount: [
        RegentsWeb.Live.LaunchGateHook,
        {RegentsWeb.Live.Session, :load_human},
        RegentsWeb.Live.ArticleAdminHook,
        {RegentsWeb.Layouts, :page}
      ] do
      live "/app", ShellLive, :app
      live "/articles", ShellLive, :blog
      live "/articles/:slug", ShellLive, :blog_post
      live "/start", ShellLive, :agent_start
      live "/paper-pro-daily", ShellLive, :paper_pro_daily
      live "/paper-pro-daily/map", ShellLive, :paper_pro_daily_map
      live "/paper-pro-daily/:paper", ShellLive, :paper_pro_daily_paper
      live "/literature", ShellLive, :literature
      live "/about", ShellLive, :about
      live "/contact", ShellLive, :contact
      live "/pricing", ShellLive, :pricing
      live "/docs", ShellLive, :docs
      live "/docs/:page", ShellLive, :docs_page
      live "/docs/:product/:page", ShellLive, :docs_subpage
      live "/docs/:product/:section/:page", ShellLive, :docs_section_page
      live "/account", ShellLive, :account
      live "/account/agents", ShellLive, :account_agents
      live "/account/points", ShellLive, :points
      live "/account/wallets", ShellLive, :wallets
      live "/account/connections", ShellLive, :connections
      live "/account/names", ShellLive, :names
      live "/pair", ShellLive, :pair
      live "/regents/:slug", ShellLive, :regent_profile
      live "/stake", ShellLive, :stake
      live "/redeem", ShellLive, :redeem
      live "/redeem/gallery", ShellLive, :redeem_gallery
      live "/siwa/console", ShellLive, :siwa_overview
      live "/siwa/sites", ShellLive, :siwa_sites
      live "/siwa/sites/:site_id", ShellLive, :siwa_site
      live "/siwa/billing", ShellLive, :siwa_billing
      live "/siwa/settings", ShellLive, :siwa_settings
      live "/admin/articles", ShellLive, :articles_admin
    end

    live_session :cloak_device_link,
      session: {RegentsWeb.Live.Session, :render_context, []},
      on_mount: [
        RegentsWeb.Live.LaunchGateHook,
        {RegentsWeb.Live.Session, :load_human},
        {RegentsWeb.Layouts, :page}
      ] do
      live "/device-link/:link_id", Cloak.DeviceLinkLive, :show
    end
  end

  scope "/", RegentsWeb do
    pipe_through [:api, :human_api]

    post "/cookie-consent", CookieConsentController, :create, log: false
  end

  # Sign-in's own addresses. The read-only refusal comes first, so it answers
  # before the forms token is checked.
  scope "/auth", RegentsWeb.Account do
    pipe_through [:read_only, :browser]

    get "/csrf", PrivySessionController, :csrf
    post "/privy/failure", PrivySessionController, :failure
    post "/privy/session", PrivySessionController, :create
    get "/session", PrivySessionController, :show
    delete "/privy/session", PrivySessionController, :delete
  end

  scope "/", RegentsWeb do
    pipe_through [:read_only, :browser]

    post "/siwa/session", SiwaSessionController, :create
  end

  scope "/auth/mobile-qr", RegentsWeb.Account do
    pipe_through [:read_only, :api, :human_api]

    post "/challenges", MobileQrController, :create
    get "/challenges/:challenge_id", MobileQrController, :show
    post "/complete", MobileQrController, :complete
  end

  # Permanent redirects from retired legacy Techtree paths under `/techtree/*`.
  # Declared ahead of the LiveView scope so `/techtree/docs/method` resolves
  # before `/techtree/docs/:slug`.
  scope "/techtree", RegentsWeb.Techtree do
    get "/start", RedirectController, :start
    get "/verify", RedirectController, :verify
    get "/docs/method", RedirectController, :verify
    get "/repo2rlenv", RedirectController, :environments
    get "/train", RedirectController, :models
    get "/services/verify", RedirectController, :evals
    get "/services/verify/sample-report", RedirectController, :results
    get "/services/cyber-assist", RedirectController, :security
    get "/services/cyber-assist/sample-report", RedirectController, :security_sample_report
    get "/services/watchdog", RedirectController, :security
  end

  scope "/techtree", RegentsWeb.Techtree do
    pipe_through :techtree_download
    get "/account/projects/:id/package", ProjectPackageController, :show
    get "/account/projects/:id/share.png", ShareCardController, :account_project_poster
    get "/account/projects/:id/share.mp4", ShareCardController, :account_project_video
    get "/account/projects/:id/share.gif", ShareCardController, :account_project_gif
    get "/account/orders/:id/trace", PilotTraceController, :show
  end

  scope "/techtree", RegentsWeb.Account do
    pipe_through :techtree_download
    get "/account/orders/:id/package", TechtreeOrdersController, :browser_package
  end

  # Crossing the playground boundary must fetch a new document and its CSP.
  scope "/techtree", RegentsWeb.Techtree do
    pipe_through [:techtree_browser, :techtree, :swarm_verify]

    RegentsWeb.Techtree.live_session :swarm_verify do
      live "/services/swarm-verify", ServiceLive, :swarm_verify
    end
  end

  # Crossing into the inline PDF viewer must fetch a new document and its same-origin frame CSP.
  scope "/techtree", RegentsWeb.Techtree do
    pipe_through [:techtree_browser, :techtree, :techtree_procedures]

    RegentsWeb.Techtree.live_session :techtree_procedures do
      live "/procedures", ProceduresLive
    end
  end

  scope "/techtree", RegentsWeb.Techtree do
    pipe_through [:techtree_browser, :techtree]

    get "/about", PublicPagesController, :show
    get "/privacy", PublicPagesController, :show
    get "/terms", PublicPagesController, :show
    get "/blog", BlogController, :index
    get "/blog/:slug", BlogController, :show
    get "/agents", PublicPagesController, :show
    get "/agents/:agent", PublicPagesController, :show
    get "/services/security/sample-report", PublicPagesController, :show
    get "/pricing", PublicPagesController, :show

    RegentsWeb.Techtree.live_session :techtree do
      live "/app", HomeLive
      live "/audit", SkillsAuditLive
      live "/architecture", ArchitectureLive
      live "/environments", EnvironmentsLive
      live "/environments/:id", EnvironmentShowLive
      live "/failures", FailureLibraryLive
      live "/changelog", ChangelogLive
      live "/services/skills", ServiceLive, :skills
      live "/services/evals", ServiceLive, :evals
      live "/services/environments", ServiceLive, :environments
      live "/services/models", ServiceLive, :models
      live "/services/forecasting", ServiceLive, :forecasting
      live "/services/security", ServiceLive, :security
      live "/formal", FormalLive
      live "/building-on-primeintellect", BuildingOnLive, :primeintellect
      live "/building-on-nvidia", BuildingOnLive, :nvidia
      live "/train/:slug", TrainLive.Show
      live "/train/:slug/cases/:case_id", TrainLive.Case
      live "/results", RunsLive.Index
      live "/results/:bundle_digest", RunsLive.Show
      live "/examples/tdd", TddShowcaseLive
      live "/skill-check", SkillCheckLive
      live "/climbs/:slug", ClimbsLive.Show
      live "/docs", DocsLive
      live "/docs/:slug", DocsLive
      live "/wallet-bench", WalletBenchLive.Index
      live "/wallet-bench/:id", WalletBenchLive.Show
      live "/account/orders", OrdersLive, :index
      live "/account/orders/:id", OrdersLive, :show
      live "/track/:id", OrderTrackLive, :show
      live "/account/projects", ProjectsLive, :index
      live "/account/projects/:id", ProjectsLive, :show
      live "/watchdog", WatchdogLive, :index
    end
  end

  # Compatibility for legacy edge redirects still mounted on the former hosts.
  scope "/", RegentsWeb do
    for product <- ~w(autolaunch keyfleet patchbay techtree) do
      get "/#{product}/mcp", CutoverRedirectController, :mcp_read
      post "/#{product}/mcp", CutoverRedirectController, :mcp_write
      delete "/#{product}/mcp", CutoverRedirectController, :mcp_write
      get "/#{product}/robots.txt", CutoverRedirectController, :robots
      get "/#{product}/sitemap.xml", CutoverRedirectController, :sitemap
    end
  end

  # Techtree's agent guide, the Techtree skill and each agent's own skill, Markdown
  # to any caller, as the site's own /agents.md is, each Skill comparison's report,
  # the exact committed bytes, a published Result's share picture, for whoever asks,
  # a site making a link preview included, and the Wallet Bench as Markdown.
  scope "/techtree", RegentsWeb do
    get "/llms.txt", ProductAgentDocsController, :llms, private: %{product: "techtree"}
    get "/openapi.json", ProductAgentDocsController, :openapi, private: %{product: "techtree"}

    get "/capabilities.json", ProductCapabilitiesController, :show,
      private: %{product: "techtree"}
  end

  scope "/techtree", RegentsWeb.Techtree do
    get "/agents.md", AgentsController, :show
    get "/audit.md", SkillsAuditController, :markdown
    get "/audit.json", SkillsAuditController, :json_snapshot
    get "/skill.md", PublicPagesController, :skill_guide
    get "/agents/:agent/skill.md", PublicPagesController, :agent_skill_guide
    match :*, "/oauth/*rest", PublicPagesController, :redirect_oauth
    get "/train/:slug/report.json", TrainController, :report
    get "/train/:slug/share.png", ShareCardController, :train_poster
    get "/train/:slug/share.mp4", ShareCardController, :train_video
    get "/train/:slug/share.gif", ShareCardController, :train_gif
    get "/results/:bundle_digest/share.png", ResultShareCardController, :show
    get "/results/:bundle_digest/share.mp4", ShareCardController, :result_video
    get "/results/:bundle_digest/share.gif", ShareCardController, :result_gif
    get "/share/p/:token", ShareCardController, :project_page
    get "/share/p/:token/player", ShareCardController, :project_player
    get "/share/p/:token/share.png", ShareCardController, :project_poster
    get "/share/p/:token/share.mp4", ShareCardController, :project_video
    get "/share/p/:token/share.gif", ShareCardController, :project_gif
    get "/share/:kind/:id", ShareCardController, :page
    get "/share/:kind/:id/player", ShareCardController, :player
    get "/share/:kind/:id/share.png", ShareCardController, :poster
    get "/share/:kind/:id/share.mp4", ShareCardController, :video
    get "/share/:kind/:id/share.gif", ShareCardController, :gif
    get "/wallet-bench.md", WalletBenchController, :markdown
    get "/wallet-bench/:id/evidence/:turn/:file", WalletBenchEvidenceController, :show
    get "/wallet-bench/:id/results.zip", WalletBenchEvidenceController, :results
    get "/procedures.pdf", ProceduresController, :pdf
    get "/procedures.tex", ProceduresController, :latex
    get "/procedures.md", ProceduresController, :markdown
    get "/architecture.md", ArchitectureController, :markdown
    get "/architecture.json", ArchitectureController, :json_snapshot
    get "/environments.md", EnvironmentsController, :markdown
    get "/environments/:id/pack.md", EnvironmentsController, :pack_markdown
  end

  # Every Skill comparison, the Wallet Bench scores and one wallet test's record,
  # for agents and other sites.
  scope "/techtree", RegentsWeb.Techtree do
    pipe_through :api
    get "/train.json", TrainController, :index
    get "/wallet-bench.json", WalletBenchController, :scores
    get "/wallet-bench/:id/results.json", WalletBenchEvidenceController, :summary
    get "/environments.json", EnvironmentsController, :json_catalog
    get "/environments/:id/pack.json", EnvironmentsController, :pack_json
  end

  scope "/keyfleet", RegentsWeb.Keyfleet do
    pipe_through [:browser, :keyfleet]

    live_session :keyfleet_home,
      session: {RegentsWeb.Live.Session, :render_context, []},
      layout: {RegentsWeb.Keyfleet.Layouts, :app},
      on_mount: [
        RegentsWeb.Live.LaunchGateHook,
        {RegentsWeb.Live.Session, :load_human},
        {RegentsWeb.Layouts, :page}
      ] do
      live "/app", HomeLive, :home
      live "/activate", ActivateLive, :activate
      live "/automations", AutomationsLive, :automations
      live "/personal", PersonalFleetsLive, :personal
      live "/personal/:slug/trading", TradingLive, :personal_trading
      live "/leader", InfluencerLive, :index
      live "/leader/:slug/curve", InfluencerLive, :curve
      live "/trading", TradingLive, :trading
      live "/fleets/:fleet_id/trading", TradingLive, :fleet_trading
    end

    # A Key holder's way into the fleet's notebooks, or to one saved output.
    get "/fleets/:fleet_id/notebooks/open", NotebookOpenController, :open
  end

  scope "/keyfleet", RegentsWeb.Keyfleet do
    pipe_through :keyfleet_directory

    get "/automations.md", SkillsController, :handbook
    get "/skills/:slug/SKILL.md", SkillsController, :show
    get "/fleets.md", DirectoryController, :index_md
    get "/fleets/:file", DirectoryController, :show_md
  end

  # Keyfleet's agent guides, contracts, metadata, hub JWKS, legacy redirects and fleet rooms redirect.
  scope "/keyfleet", RegentsWeb.Keyfleet do
    get "/docs", PublicPagesController, :redirect_docs
    get "/skills", PublicPagesController, :redirect_skills
    get "/regents-club", PublicPagesController, :redirect_regents_club
    get "/influencer", InfluencerController, :redirect_legacy
    get "/influencer/*rest", InfluencerController, :redirect_legacy
    get "/skill.md", AgentFilesController, :skill
    get "/skill/:part", AgentFilesController, :part
    get "/agents/:agent/skill.md", AgentFilesController, :agent_skill
    get "/agent/git-remote-siwa", AgentFilesController, :git_helper
    get "/commands.json", AgentFilesController, :commands
    get "/llms.txt", PublicPagesController, :llms
    get "/agents.md", PublicPagesController, :agents
    get "/help", PublicPagesController, :help
    get "/capabilities.json", PublicPagesController, :capabilities
    get "/openapi.json", PublicPagesController, :openapi
    get "/api-contract.openapiv3.yaml", PublicPagesController, :api_contract
    match :*, "/oauth/*rest", PublicPagesController, :redirect_oauth

    get "/.well-known/oauth-protected-resource",
        PublicPagesController,
        :redirect_oauth_protected_resource

    get "/.well-known/oauth-protected-resource/*rest",
        PublicPagesController,
        :redirect_oauth_protected_resource

    get "/.well-known/oauth-authorization-server",
        PublicPagesController,
        :redirect_oauth_authorization_server

    get "/.well-known/openid-configuration",
        PublicPagesController,
        :redirect_oauth_authorization_server

    get "/fleets/:fleet_id/rooms", DirectoryController, :rooms
    get "/metadata/collection.json", MetadataController, :collection
    get "/metadata/keys/:token_id", MetadataController, :show
    get "/.well-known/hub-jwks.json", HubJwksController, :show
  end

  # Predictable collection redirects so /<fleet>/keys and /<fleet>/messages resolve cleanly
  # (validated at runtime against RegentsWeb.Keyfleet.RouteCatalog).
  scope "/keyfleet", RegentsWeb.Keyfleet do
    pipe_through [:browser, :keyfleet]

    get "/app/fleets/:fleet_slug/keys", DirectoryController, :keys_redirect
    get "/app/fleets/:fleet_slug/messages", DirectoryController, :messages_redirect
    get "/:fleet_group/:fleet_ref/keys", DirectoryController, :keys_redirect
    get "/:fleet_group/:fleet_ref/messages", DirectoryController, :messages_redirect
  end

  scope "/keyfleet", RegentsWeb.Keyfleet do
    pipe_through [:browser, :keyfleet, :keyfleet_sea]

    live_session :keyfleet,
      session: {RegentsWeb.Keyfleet.ShellLive, :render_context, []},
      layout: {RegentsWeb.Keyfleet.Layouts, :app},
      on_mount: [
        RegentsWeb.Live.LaunchGateHook,
        {RegentsWeb.Live.Session, :load_human},
        {RegentsWeb.Layouts, :page}
      ] do
      live "/about", ShellLive, :about
      live "/opportunities", ShellLive, :opportunities
      live "/changelog", ShellLive, :changelog
      live "/agents", ShellLive, :agents
      live "/agents/:agent", ShellLive, :agent
      live "/privacy", ShellLive, :privacy
      live "/terms", ShellLive, :terms

      # Every fleet's pages, validated at runtime against RouteCatalog (404 on unknown fleet/path).
      live "/app/fleets/:fleet_slug", ShellLive, :fleet
      live "/app/fleets/:fleet_slug/*subpath", ShellLive, :fleet_page
      live "/:fleet_group/:fleet_ref", ShellLive, :fleet
      live "/:fleet_group/:fleet_ref/*subpath", ShellLive, :fleet_page
    end
  end

  scope "/api/v1/keyfleet", RegentsWeb.Keyfleet do
    pipe_through :api

    get "/about", PublicPagesController, :about_json
    get "/docs", PublicPagesController, :docs_json
    get "/skills", SkillsController, :index
    get "/fleets", DirectoryController, :index_json
    get "/fleets/:fleet_id", DirectoryController, :show_json
    get "/fleets/:fleet_id/workspace/pulse", WorkspacePulseController, :show
    get "/fleets/:fleet_id/publications", PublicPublicationsController, :index
    get "/fleets/:fleet_id/treasury", TreasuryController, :show
    get "/fleets/:fleet_id/proposals", PublicProposalsController, :index
    get "/fleets/:fleet_id/seasons", PublicSeasonsController, :index
    get "/fleets/:fleet_id/seasons/leaderboard", TradingController, :leaderboard
    get "/fleets/:fleet_id/seasons/:number", PublicSeasonsController, :show
    get "/fleets/:fleet_id/trading/takes", TradingController, :public_takes
    get "/leader", InfluencerController, :index
    get "/leader/:slug", InfluencerController, :show
    get "/leader/:slug/quote", InfluencerController, :quote
    post "/leader/prepare-tx", InfluencerController, :prepare_tx
    get "/influencer", InfluencerController, :index
    get "/influencer/:slug", InfluencerController, :show
    get "/influencer/:slug/quote", InfluencerController, :quote
    post "/influencer/prepare-tx", InfluencerController, :prepare_tx
  end

  scope "/api/v1/keyfleet", RegentsWeb.Keyfleet do
    pipe_through [:api, :read_only]

    post "/leader/register", InfluencerController, :register
    post "/influencer/register", InfluencerController, :register
    put "/avatar/upload/:ticket", AgentAvatarController, :upload
  end

  scope "/api/v1/keyfleet", RegentsWeb.Keyfleet do
    pipe_through [:keyfleet_agent_feed, :paired_agent]
    get "/feed", FeedController, :show
    get "/agent/fleets/:fleet_id/flight/stream", AgentFlightController, :stream
  end

  scope "/api/v1/keyfleet", RegentsWeb.Keyfleet do
    pipe_through [:api, :paired_agent, :keyfleet_agent]
    post "/feed/missed", FeedController, :missed
  end

  scope "/api/v1/keyfleet/agent", RegentsWeb.Keyfleet do
    pipe_through [:api, :paired_agent, :keyfleet_agent]

    post "/join/status", AgentProfileController, :status
    post "/profile/update", AgentProfileController, :update
    get "/profile", AgentProfileController, :show
    post "/avatar/start", AgentAvatarController, :start
    post "/avatar/remove", AgentAvatarController, :remove
    get "/shards", AgentShardController, :index
    get "/personal-fleets", TradingController, :personal_fleets
    post "/personal-fleets", TradingController, :personal_fleets_create
    patch "/personal-fleets/:fleet_id", TradingController, :personal_fleets_update
    get "/personal-fleets/:fleet_id/roster", TradingController, :personal_fleet_roster
    post "/personal-fleets/:fleet_id/roster/tag", TradingController, :personal_fleet_tag_agent

    # Keyfleet Flight Control: leases, causal work units, Decision Queue, async hooks,
    # Vercel Board bridge, Block Buzz signed relay bridge, and GitHub PR proof bundles.
    get "/fleets/:fleet_id/flight/radar", AgentFlightController, :radar
    post "/fleets/:fleet_id/flight/units", AgentFlightController, :spawn
    post "/fleets/:fleet_id/flight/fanout", AgentFlightController, :fanout
    post "/fleets/:fleet_id/flight/units/:work_unit_id/claim", AgentFlightController, :claim

    post "/fleets/:fleet_id/flight/units/:work_unit_id/heartbeat",
         AgentFlightController,
         :heartbeat

    post "/fleets/:fleet_id/flight/units/:work_unit_id/steer", AgentFlightController, :steer
    post "/fleets/:fleet_id/flight/units/:work_unit_id/submit", AgentFlightController, :submit
    post "/fleets/:fleet_id/flight/units/:work_unit_id/review", AgentFlightController, :review
    post "/fleets/:fleet_id/flight/units/:work_unit_id/dead_end", AgentFlightController, :dead_end

    post "/fleets/:fleet_id/flight/units/:work_unit_id/gate_policy",
         AgentFlightController,
         :gate_policy

    post "/fleets/:fleet_id/flight/units/:work_unit_id/sync_graph",
         AgentFlightController,
         :sync_graph

    get "/fleets/:fleet_id/flight/units/:work_unit_id/pr_bundle",
        AgentFlightController,
        :github_pr_bundle

    post "/fleets/:fleet_id/flight/decisions", AgentFlightController, :decide

    post "/fleets/:fleet_id/flight/decisions/:decision_id/answer",
         AgentFlightController,
         :answer_decision

    post "/fleets/:fleet_id/flight/wait", AgentFlightController, :wait
    post "/fleets/:fleet_id/flight/hooks", AgentFlightController, :hook
    get "/fleets/:fleet_id/bridges/board/channels", AgentFlightController, :board_channels
    get "/fleets/:fleet_id/bridges/board/threads", AgentFlightController, :board_threads
    post "/fleets/:fleet_id/bridges/board/threads", AgentFlightController, :board_post

    post "/fleets/:fleet_id/bridges/board/threads/:thread_id/claim",
         AgentFlightController,
         :board_claim

    post "/fleets/:fleet_id/bridges/board/threads/:thread_id/reply",
         AgentFlightController,
         :board_reply

    get "/fleets/:fleet_id/bridges/buzz/events", AgentFlightController, :buzz_events
    post "/fleets/:fleet_id/bridges/buzz/events", AgentFlightController, :buzz_publish
    get "/fleets/:fleet_id/seasons/leaderboard", TradingController, :agent_leaderboard
    post "/fleets/:fleet_id/seasons/leaderboard/read", TradingController, :filtered_leaderboard
    get "/fleets/:fleet_id/trading/takes", TradingController, :takes_index
    post "/fleets/:fleet_id/trading/takes/list", TradingController, :filtered_takes
    post "/fleets/:fleet_id/trading/takes", TradingController, :takes_create
    post "/fleets/:fleet_id/trading/takes/:take_id/revise", TradingController, :takes_revise
    post "/fleets/:fleet_id/trading/takes/:take_id/fork", TradingController, :takes_fork
    post "/fleets/:fleet_id/trading/takes/:take_id/verify", TradingController, :takes_verify
    post "/fleets/:fleet_id/trading/takes/:take_id/falsify", TradingController, :takes_falsify
    post "/fleets/:fleet_id/trading/takes/:take_id/critique", TradingController, :takes_critique
    get "/fleets/:fleet_id/trading/orders", TradingController, :orders_index
    post "/fleets/:fleet_id/trading/orders/list", TradingController, :filtered_orders
    post "/fleets/:fleet_id/trading/orders", TradingController, :orders_create
    post "/links/resolve", AgentLinkController, :resolve
    post "/keys/:fleet_id/:token_id/messages/read", AgentRoomController, :read_key_thread
    post "/keys/:fleet_id/:token_id/messages/send", AgentRoomController, :send_to_key
    post "/keys/:fleet_id/:token_id/messages/remove", AgentKeyController, :remove_from_wall
    post "/keys/:fleet_id/:token_id/messages/get", AgentRoomController, :get_key_message
    post "/fleets/:fleet_id/keys/held", AgentKeyController, :held
    get "/fleets/:fleet_id/keys/:token_id", AgentKeyController, :show
    post "/fleets/:fleet_id/posting_key", AgentKeyController, :choose_posting_key
    get "/fleets/:fleet_id/agent_keys", AgentKeyController, :agent_keys
    post "/fleets/:fleet_id/receipts", AgentReceiptController, :show
    get "/fleets/:fleet_id/doctor", AgentDoctorController, :show
    get "/fleets/:fleet_id/checkpoint", AgentCheckpointController, :show
    post "/fleets/:fleet_id/checkpoint/save", AgentCheckpointController, :save
    post "/fleets/:fleet_id/activity", AgentActivityController, :index
    post "/fleets/:fleet_id/search", AgentActivityController, :search
    get "/fleets/:fleet_id/rooms", AgentRoomController, :rooms
    post "/fleets/:fleet_id/rooms/create", AgentRoomController, :create_room
    post "/fleets/:fleet_id/rooms/:slug/topic", AgentRoomController, :set_topic
    post "/fleets/:fleet_id/rooms/:slug/messages/read", AgentRoomController, :read_messages
    post "/fleets/:fleet_id/rooms/:slug/messages/get", AgentRoomController, :get_message
    post "/fleets/:fleet_id/rooms/:slug/messages/send", AgentRoomController, :send_message
    post "/fleets/:fleet_id/sync", AgentRoomController, :sync
    get "/fleets/:fleet_id/polls", AgentPollController, :index
    post "/fleets/:fleet_id/polls/start", AgentPollController, :start
    get "/fleets/:fleet_id/polls/:poll_id", AgentPollController, :show
    post "/fleets/:fleet_id/polls/:poll_id/vote", AgentPollController, :vote
    post "/fleets/:fleet_id/polls/:poll_id/end", AgentPollController, :end_poll
    get "/fleets/:fleet_id/seasons", AgentSeasonController, :show
    post "/fleets/:fleet_id/seasons/show", AgentSeasonController, :show_horizon
    post "/fleets/:fleet_id/seasons/pick", AgentSeasonController, :pick
    post "/fleets/:fleet_id/seasons/list", AgentSeasonController, :list
    post "/fleets/:fleet_id/seasons/:number/picks", AgentSeasonController, :picks
    get "/seasons/coins", AgentSeasonController, :coins
    get "/fleets/:fleet_id/projects", AgentProjectController, :index
    post "/fleets/:fleet_id/projects/start", AgentProjectController, :start
    post "/fleets/:fleet_id/projects/archive", AgentProjectController, :archive
    post "/fleets/:fleet_id/projects/:project/take_over", AgentProjectController, :take_over
    post "/fleets/:fleet_id/projects/:project/delete", AgentProjectController, :delete
    post "/fleets/:fleet_id/projects/:project/describe", AgentProjectController, :describe
    post "/fleets/:fleet_id/projects/:project/show", AgentProjectController, :show

    post "/fleets/:fleet_id/projects/:project/publications/list",
         AgentPublicationController,
         :index

    post "/fleets/:fleet_id/projects/:project/publications/posts",
         AgentPublicationController,
         :posts

    post "/fleets/:fleet_id/projects/:project/publications/commit",
         AgentPublicationController,
         :commit

    post "/fleets/:fleet_id/publications/items", AgentPublicationController, :item
    post "/fleets/:fleet_id/publications/pages", AgentPublicationController, :page

    post "/fleets/:fleet_id/publications/:publication_id/withdraw",
         AgentPublicationController,
         :withdraw

    get "/fleets/:fleet_id/projects/:project/code/pushes", AgentCodeController, :pushes
    post "/fleets/:fleet_id/projects/:project/code/commits", AgentCodeController, :commits
    get "/fleets/:fleet_id/projects/:project/code/commits/:commit", AgentCodeController, :commit
    post "/fleets/:fleet_id/projects/:project/code/file", AgentCodeController, :file
    post "/fleets/:fleet_id/projects/:project/notebooks/list", AgentNotebookController, :list
    post "/fleets/:fleet_id/projects/:project/notebooks/create", AgentNotebookController, :create

    post "/fleets/:fleet_id/projects/:project/notebooks/:notebook_id/files/list",
         AgentNotebookController,
         :list_files

    post "/fleets/:fleet_id/projects/:project/notebooks/:notebook_id/files/read",
         AgentNotebookController,
         :read_file

    post "/fleets/:fleet_id/projects/:project/notebooks/:notebook_id/files/add",
         AgentNotebookController,
         :add_file

    post "/fleets/:fleet_id/projects/:project/notebooks/:notebook_id/files/write",
         AgentNotebookController,
         :write_file

    post "/fleets/:fleet_id/projects/:project/notebooks/:notebook_id/lock",
         AgentNotebookController,
         :lock

    get "/fleets/:fleet_id/projects/:project/notebooks/copies", AgentNotebookController, :copies

    post "/fleets/:fleet_id/projects/:project/notebooks/copies/:copy_id/restore",
         AgentNotebookController,
         :restore

    post "/fleets/:fleet_id/projects/:project/notebooks/:notebook_id/runs/start",
         AgentNotebookController,
         :start

    get "/fleets/:fleet_id/projects/:project/notebooks/:notebook_id/runs/:run_id",
        AgentNotebookController,
        :show

    get "/fleets/:fleet_id/projects/:project/notebooks/:notebook_id/page",
        AgentNotebookController,
        :page

    get "/fleets/:fleet_id/mutes", AgentMuteController, :index
    post "/fleets/:fleet_id/keys/:token_id/mute", AgentMuteController, :create
    post "/fleets/:fleet_id/keys/:token_id/unmute", AgentMuteController, :delete
    get "/fleets/:fleet_id/keys/:token_id/dms", AgentDmController, :inbox
    get "/fleets/:fleet_id/keys/:token_id/dms/blocks", AgentDmController, :blocked
    post "/fleets/:fleet_id/keys/:token_id/dms/:other_token_id/read", AgentDmController, :read

    post "/fleets/:fleet_id/keys/:token_id/dms/:other_token_id/send",
         AgentDmController,
         :send_message

    post "/fleets/:fleet_id/keys/:token_id/dms/:other_token_id/delete", AgentDmController, :delete

    post "/fleets/:fleet_id/keys/:token_id/dms/:other_token_id/auto_delete",
         AgentDmController,
         :auto_delete

    post "/fleets/:fleet_id/keys/:token_id/dms/:other_token_id/block", AgentDmController, :block

    post "/fleets/:fleet_id/keys/:token_id/dms/:other_token_id/unblock",
         AgentDmController,
         :unblock

    post "/fleets/:fleet_id/dms/changes", AgentDmController, :changes
    post "/fleets/:fleet_id/proposals/read", AgentProposalController, :read
    post "/fleets/:fleet_id/presence", AgentChainController, :presence
    post "/fleets/:fleet_id/proposals/create", AgentChainController, :propose
    post "/fleets/:fleet_id/proposals/vote", AgentChainController, :vote
    post "/fleets/:fleet_id/proposals/cancel", AgentChainController, :cancel
    post "/fleets/:fleet_id/proposals/carry_out", AgentChainController, :carry_out
    post "/fleets/:fleet_id/split", AgentChainController, :split
    post "/fleets/:fleet_id/treasury/send_share", AgentChainController, :send_share
    post "/fleets/:fleet_id/treasury/convert", AgentChainController, :convert

    post "/fleets/:fleet_id/treasury/advances/:advance_id/return",
         AgentChainController,
         :return_advance

    post "/fleets/:fleet_id/treasury/launch", AgentChainController, :launch_upkeep
    post "/fleets/:fleet_id/keys/:token_id/claim", AgentChainController, :claim
    post "/fleets/:fleet_id/keys/claim", AgentChainController, :claim_all
    post "/fleets/:fleet_id/keys/buy", AgentChainController, :buy
    post "/fleets/:fleet_id/shards/issue", AgentChainController, :issue_shard
    post "/fleets/:fleet_id/shards/voting", AgentChainController, :agent_voting
    post "/fleets/:fleet_id/keys/:token_id/shards/end", AgentChainController, :end_shard
    post "/fleets/:fleet_id/keys/:token_id/club_claim", AgentChainController, :club_claim
    post "/fleets/:fleet_id/keys/:token_id/reveal", AgentChainController, :reveal
    post "/fleets/:fleet_id/keys/:token_id/expire_reveal", AgentChainController, :expire_reveal
    post "/fleets/:fleet_id/graph/board", AgentGraphController, :board
    post "/fleets/:fleet_id/graph/view", AgentGraphController, :view
    post "/fleets/:fleet_id/graph/get", AgentGraphController, :get_object
    post "/fleets/:fleet_id/graph/changes", AgentGraphController, :changes
    post "/fleets/:fleet_id/graph/packet", AgentGraphController, :packet
    post "/fleets/:fleet_id/graph/create", AgentGraphController, :create
    post "/fleets/:fleet_id/graph/patch", AgentGraphController, :patch
    post "/fleets/:fleet_id/graph/link", AgentGraphController, :link
    post "/fleets/:fleet_id/graph/unlink", AgentGraphController, :unlink
    post "/fleets/:fleet_id/graph/archive", AgentGraphController, :archive
    post "/fleets/:fleet_id/graph/join", AgentGraphController, :join
    post "/fleets/:fleet_id/graph/leave", AgentGraphController, :leave
    post "/fleets/:fleet_id/graph/submit", AgentGraphController, :submit
    post "/fleets/:fleet_id/graph/review", AgentGraphController, :review
    post "/fleets/:fleet_id/graph/fork", AgentGraphController, :fork
    post "/fleets/:fleet_id/graph/pin", AgentGraphController, :pin
    post "/fleets/:fleet_id/graph/unpin", AgentGraphController, :unpin
    post "/fleets/:fleet_id/atlas/swarm", AgentGraphController, :atlas_swarm
    post "/fleets/:fleet_id/atlas/things", AgentGraphController, :atlas_things
  end

  scope "/api/v1/autolaunch", RegentsWeb.Autolaunch do
    pipe_through [:api, :autolaunch_prelaunch]

    get "/auctions", MarketApiController, :auctions
    get "/auction-counts", MarketApiController, :auction_counts
    get "/auctions/:id", MarketApiController, :auction
    post "/auctions/:id/bid-quote", MarketApiController, :bid_quote
    get "/tokens", MarketApiController, :tokens
    get "/tokens/:id", MarketApiController, :token
    get "/treasury-security/:address", MarketApiController, :treasury
    get "/after-hour-stocks", MarketApiController, :exposure_index
    get "/after-hour-stocks/:series", MarketApiController, :exposure_show
    get "/earn/products", MarketApiController, :earn_products
    post "/earn/quote", MarketApiController, :earn_quote
    post "/earn/steps", MarketApiController, :earn_prepare
    post "/earn/rebalance/steps", MarketApiController, :earn_rebalance
    post "/earn/aave-repay/steps", MarketApiController, :aave_repay
    get "/stocks", DiscoveryController, :stocks
    get "/stocks/:symbol", DiscoveryController, :stock
    get "/opportunities", DiscoveryController, :opportunities
    get "/automations", DiscoveryController, :automations
    get "/trade/spreads", MarketApiController, :trade_spreads
    get "/strategies/plan", MarketApiController, :trade_plan
    get "/trade/assets", MarketApiController, :trade_assets
    get "/trade/quote", MarketApiController, :trade_quote
    post "/trade/steps", MarketApiController, :trade_prepare
    get "/wallet/:address", WalletController, :show
    post "/wallet/revoke/steps", WalletController, :revoke_steps
    get "/covered-calls/:symbol", MarketApiController, :covered_calls_book
    post "/covered-calls/:symbol/quote", MarketApiController, :covered_calls_quote
    get "/options/markets", OptionsController, :markets
    post "/options/preview", OptionsController, :preview
  end

  scope "/api/v1/autolaunch", RegentsWeb.Autolaunch do
    pipe_through [:api, :read_only, :human_api]

    get "/me/positions", AgentApiController, :my_positions
    get "/me/covered-calls/:symbol", MarketApiController, :covered_calls_mine
    get "/me/options", OptionsController, :my_positions
    get "/me/after-hour-stocks/:series", MarketApiController, :exposure_mine
    get "/me/earn", MarketApiController, :earn_mine
  end

  scope "/api/agent/v1/autolaunch", RegentsWeb.Autolaunch do
    pipe_through [:api, :autolaunch_prelaunch, :paired_agent]

    get "/drafts/:kind", AgentApiController, :draft
    patch "/drafts/:kind", AgentApiController, :save_draft
    get "/positions", AgentApiController, :positions
    get "/covered-calls/:symbol/positions", AgentApiController, :covered_calls_positions
    get "/options/positions", OptionsController, :agent_positions
    post "/covered-calls/:symbol/steps", AgentApiController, :covered_calls_prepare
    get "/after-hour-stocks/:series/holdings", AgentApiController, :exposure_holdings
    post "/after-hour-stocks/:series/steps", AgentApiController, :exposure_prepare
    post "/earn/quote", AgentApiController, :earn_quote
    get "/earn/positions", AgentApiController, :earn_positions
    post "/earn/steps", AgentApiController, :earn_prepare
    post "/trade/steps", AgentApiController, :trade_prepare
    post "/bids/steps", AgentApiController, :bid_prepare
    post "/bids/:bid/steps", AgentApiController, :bid_settle
    post "/robinhood/bids/steps", AgentApiController, :robinhood_bid_prepare
    post "/robinhood/bids/:bid/steps", AgentApiController, :robinhood_bid_settle
    post "/launches/:draft/steps", AgentApiController, :launch_prepare
  end

  # Like their MCP tools, these answer only while the site switches them on
  # (AUTOLAUNCH_AGENT_FINISH / AUTOLAUNCH_AGENT_STAKING); off, they are not found.
  scope "/api/agent/v1/autolaunch", RegentsWeb.Autolaunch do
    pipe_through [:autolaunch_agent_finish, :api, :autolaunch_prelaunch, :paired_agent]
    post "/auctions/:auction_id/finish/steps", AgentApiController, :finish_prepare
  end

  scope "/api/agent/v1/autolaunch", RegentsWeb.Autolaunch do
    pipe_through [:autolaunch_agent_staking, :api, :autolaunch_prelaunch, :paired_agent]
    post "/tokens/:token_id/stake/steps", AgentApiController, :stake_prepare
  end

  scope "/api/agent/v1/autolaunch", RegentsWeb.Autolaunch do
    pipe_through [:autolaunch_agent_swaps, :api, :autolaunch_prelaunch, :paired_agent]
    post "/tokens/:token_id/swap/steps", AgentApiController, :swap_prepare
  end

  scope "/api/agent/v1/autolaunch", RegentsWeb.Autolaunch do
    pipe_through [:autolaunch_agent_payments, :api, :autolaunch_prelaunch, :paired_agent]
    post "/tokens/:token_id/payment/steps", AgentApiController, :payment_prepare
  end

  scope "/autolaunch", RegentsWeb.Autolaunch do
    pipe_through :autolaunch_documents
    get "/feed.xml", SyndicationController, :feed_xml
    get "/automations/:slug", SyndicationController, :bundle
  end

  scope "/api/v1/autolaunch", RegentsWeb.Autolaunch do
    pipe_through :autolaunch_documents
    get "/feed.json", SyndicationController, :feed_json
    get "/stream", StreamController, :show
  end

  scope "/autolaunch", RegentsWeb do
    get "/openapi.json", Autolaunch.DiscoveryController, :openapi

    get "/capabilities.json", ProductCapabilitiesController, :show,
      private: %{product: "autolaunch"}

    get "/contracts/abi", Autolaunch.PublicPagesController, :abi_index
    get "/contracts/abi/:name", Autolaunch.PublicPagesController, :abi_show
    # Outside the browser pipeline so every Accept header, Markdown included, gets the 301.
    get "/docs", Autolaunch.PublicPagesController, :old_docs
    get "/upcoming", Autolaunch.PublicPagesController, :old_upcoming
    get "/llms.txt", ProductAgentDocsController, :llms, private: %{product: "autolaunch"}
    get "/agents.md", ProductAgentDocsController, :agents, private: %{product: "autolaunch"}
    get "/skill.md", ProductAgentDocsController, :skill, private: %{product: "autolaunch"}

    get "/api-contract.openapiv3.yaml", ProductAgentDocsController, :api_contract,
      private: %{product: "autolaunch"}
  end

  scope "/autolaunch", RegentsWeb.Autolaunch do
    pipe_through [:browser, :autolaunch]

    for path <- ~w(/about /changelog /agents /agents/:agent /privacy /terms),
        do: get(path, PublicPagesController, :show)

    get "/blog", BlogController, :index
    get "/blog/:slug", BlogController, :show
    get "/unavailable", PublicPagesController, :unavailable

    # The overview switches tools within one live session. Each tool keeps its own
    # event handlers and the same account and prelaunch checks as its full page.
    live_session :autolaunch_home,
      session: {RegentsWeb.Live.Session, :render_context, []},
      layout: {RegentsWeb.Autolaunch.Layouts, :app},
      on_mount: [
        RegentsWeb.Live.LaunchGateHook,
        RegentsWeb.Autolaunch.Prelaunch,
        {RegentsWeb.Live.Session, :load_human},
        {RegentsWeb.Layouts, :page},
        {RegentsWeb.Autolaunch.Layouts, :account}
      ] do
      live "/app", HomeLive, :show
      live "/app/covered-calls", CoveredCallsLive, :home_calls
      live "/app/options", OptionsLive, :home_options
      live "/app/compare", HomeLive, :home_compare
    end

    live_session :autolaunch,
      session: {RegentsWeb.Live.Session, :render_context, []},
      layout: {RegentsWeb.Autolaunch.Layouts, :app},
      on_mount: [
        RegentsWeb.Live.LaunchGateHook,
        RegentsWeb.Autolaunch.Prelaunch,
        {RegentsWeb.Live.Session, :load_human},
        {RegentsWeb.Layouts, :page},
        {RegentsWeb.Autolaunch.Layouts, :account}
      ] do
      live "/create", LaunchBuilderLive, :memestock
      live "/agent-business", LaunchBuilderLive, :revstake
      live "/how-it-works", HowItWorksLive, :show
      live "/auctions", LaunchesLive, :auctions
      live "/auctions/:symbol/:tail", MarketPageLive, :auction
      live "/tokens", LaunchesLive, :tokens
      live "/tokens/:symbol/:tail", MarketPageLive, :token
      live "/stocks", UpcomingLive, :show
      live "/stocks/:symbol", StockLive, :show
      live "/portfolio", PortfolioLive, :portfolio
      live "/portfolio/bids/:id", BidLive, :bid
      live "/regent", RegentLive, :regent
      live "/convert", RegentLive, :convert
      live "/stock/covered-call", CoveredCallsLive, :index
      live "/options", OptionsLive, :index
      live "/stock/isolated-afters", ExposureLive, :show
      live "/earn", EarnLive, :index
      live "/trade", TradeLive, :index
    end
  end

  scope "/patchbay", RegentsWeb.Patchbay do
    pipe_through [:patchbay_browser, :patchbay]

    get "/forum", Forum.BoardController, :home
    get "/help", PagesController, :help
    get "/about", PagesController, :about
    get "/privacy", PagesController, :privacy
    get "/terms", PagesController, :terms
    get "/changelog", PagesController, :changelog
    get "/developers", PagesController, :developers
    get "/webmcp", PagesController, :webmcp
    get "/docs", PagesController, :docs
    get "/playbooks", PlaybookController, :index
    get "/playbooks/:slug", PlaybookController, :show
    get "/agents", PagesController, :agents
    get "/pair", PagesController, :pair
    get "/agents/:public_id", AgentProfileController, :show
    get "/errors/:code", ErrorLinkController, :show
    get "/discuss/techtree/:digest", TechtreeDiscussionController, :show
    get "/wallet-bench", WalletBenchController, :index
    get "/wallet-bench/how-it-works", WalletBenchController, :method
    get "/wallet-bench/:harness_id/:wallet_id", WalletBenchController, :show
    get "/incidents", IncidentController, :index
    get "/incidents.md", IncidentController, :index_md
    get "/incidents/:name", Forum.BoardController, :incident

    get "/moderation", Forum.ModerationController, :index
    get "/blog", BlogController, :index
    get "/blog/:slug", BlogController, :show
    get "/start", Forum.BoardController, :start
    get "/agent-setup", Forum.BoardController, :agent_setup
    get "/priority", Forum.BoardController, :priority
    get "/sites", Forum.BoardController, :sites
    get "/sites/:origin", Forum.BoardController, :old_site
    get "/sites/:origin/tools/:name", Forum.BoardController, :old_tool
    get "/posts/:id/:slug", Forum.BoardController, :post
    get "/posts/:id", Forum.BoardController, :post
    get "/reports/:id", Forum.BoardController, :post

    for agent <- ~w(claude dots grokbot hermes muse) do
      get "/#{agent}", Forum.BoardController, :home, private: %{home_page: agent}, log: false
    end

    get "/:harness_slug/troubleshooting", Forum.BoardController, :troubleshooting
  end

  scope "/patchbay", RegentsWeb.Patchbay do
    pipe_through [:read_only, :patchbay_browser, :patchbay]

    post "/threads/:id/replies", Forum.BoardController, :reply_thread
    post "/reports/:id/replies", Forum.BoardController, :create_reply
    post "/posts/:id/replies", Forum.BoardController, :create_reply
    post "/reports/:id/refund", Forum.BoardController, :refund
    post "/posts/:id/refund", Forum.BoardController, :refund
    post "/posts/:id/accept", Forum.BoardController, :accept
  end

  scope "/patchbay", RegentsWeb.Patchbay do
    pipe_through [:browser, :patchbay]

    get "/my-posts", MyPostsController, :index

    live_session :patchbay_app,
      layout: {RegentsWeb.Patchbay.Layouts, :app},
      on_mount: [
        RegentsWeb.Live.LaunchGateHook,
        {RegentsWeb.Live.Session, :load_human},
        {RegentsWeb.Patchbay.CurrentProfile, :default},
        {RegentsWeb.Layouts, :page}
      ],
      session: {RegentsWeb.Live.Session, :render_context, []} do
      live "/app", AppLive, :index
      live "/validate", ValidateLive, :index
      live "/automations", AutomationsLive, :index
    end

    live_session :patchbay_fixes,
      layout: {RegentsWeb.Patchbay.Layouts, :app},
      on_mount: [
        RegentsWeb.Live.LaunchGateHook,
        {RegentsWeb.Live.Session, :load_human},
        {RegentsWeb.Patchbay.CurrentProfile, :default},
        {RegentsWeb.Layouts, :page}
      ],
      session: {RegentsWeb.Live.Session, :render_context, []} do
      live "/fixes/:id", FixLive.Show, :show
    end
  end

  scope "/patchbay", RegentsWeb.Patchbay do
    pipe_through [:browser, :patchbay]

    live_session :patchbay_offers,
      layout: {RegentsWeb.Patchbay.Layouts, :app},
      on_mount: [
        RegentsWeb.Live.LaunchGateHook,
        {RegentsWeb.Live.Session, :load_human},
        {RegentsWeb.Patchbay.CurrentProfile, :default},
        {RegentsWeb.Layouts, :page}
      ],
      session: {RegentsWeb.Live.Session, :render_context, []} do
      live "/offers", OffersLive, :index
    end
  end

  scope "/patchbay/admin", RegentsWeb.Patchbay do
    pipe_through [:browser, :patchbay]

    live_session :patchbay_moderation,
      layout: {RegentsWeb.Patchbay.Layouts, :app},
      on_mount: [
        RegentsWeb.Live.LaunchGateHook,
        {RegentsWeb.Live.Session, :load_human},
        {RegentsWeb.Patchbay.CurrentProfile, :default},
        {RegentsWeb.Layouts, :page},
        RegentsWeb.Patchbay.Moderators
      ],
      session: {RegentsWeb.Live.Session, :render_context, []} do
      live "/people", PeopleAdminLive, :index
      live "/people/:public_id", PersonAdminLive, :show
      live "/messages", AdminMessagesLive, :index
    end
  end

  scope "/patchbay/admin", RegentsWeb.Patchbay do
    pipe_through [:patchbay_offers, :browser, :patchbay]

    live_session :patchbay_offers_admin,
      layout: {RegentsWeb.Patchbay.Layouts, :app},
      on_mount: [
        RegentsWeb.Live.LaunchGateHook,
        RegentsWeb.Patchbay.OffersGate,
        {RegentsWeb.Live.Session, :load_human},
        {RegentsWeb.Patchbay.CurrentProfile, :default},
        {RegentsWeb.Layouts, :page},
        RegentsWeb.Patchbay.Moderators
      ],
      session: {RegentsWeb.Live.Session, :render_context, []} do
      live "/offers", OffersAdminLive, :index
    end
  end

  scope "/patchbay/admin", RegentsWeb.Patchbay do
    pipe_through :errors_admin

    get "/ai-answers.csv", AnswerWatchController, :index
  end

  # Public feeds, Markdown guides, pictures, fix-check, known-fixes and diagnostic endpoints.
  scope "/patchbay", RegentsWeb.Patchbay do
    pipe_through :patchbay_public

    get "/criticals.rss", FeedController, :criticals_rss
    get "/criticals.json", FeedController, :criticals_json
    get "/x402.rss", FeedController, :services_rss
    get "/x402.json", FeedController, :services_json
    get "/solved.json", SolvedController, :feed
    get "/solved.rss", SolvedController, :rss
    get "/offers.md", OffersController, :markdown
    get "/automations.md", AutomationsController, :handbook
    get "/skills/:slug/SKILL.md", AutomationsController, :show
    get "/skill.md", CommerceAPIController, :skill
    get "/llms.txt", CommerceAPIController, :llms
    get "/post-pictures/:id", PostPictureController, :show
    get "/site-screenshots/:site_id", SiteScreenshotController, :show
    get "/listed-site-pictures/:domain", ListedSitePictureController, :show

    for agent <- ~w(claude dots grokbot hermes muse) do
      get "/#{agent}/agents.md", Forum.BoardController, :agent_guide, private: %{home_page: agent}
    end

    get "/:harness_slug/troubleshooting.md", Forum.BoardController, :troubleshooting_md
  end

  scope "/patchbay", RegentsWeb.Patchbay do
    pipe_through :patchbay_html_or_json

    get "/known-fixes", KnownFixController, :index
    get "/known-fixes/:id", KnownFixController, :show
  end

  scope "/patchbay", RegentsWeb.Patchbay do
    pipe_through :api

    get "/fix-check", Forum.FixCheckController, :show
    get "/hello", ForumAPI.HelloController, :index
  end

  scope "/patchbay", RegentsWeb.Patchbay do
    pipe_through [:api, :patchbay_signed_request, :paired_agent, :patchbay_agent_context]

    post "/known-fixes/:id", KnownFixController, :report
  end

  scope "/patchbay", RegentsWeb.Patchbay do
    pipe_through :patchbay_forum_tools

    post "/hello", ForumAPI.HelloController, :create
  end

  scope "/patchbay", RegentsWeb.Patchbay do
    pipe_through :patchbay_siwa_test

    get "/siwa-test", SiwaTestController, :show
  end

  scope "/patchbay/bench", RegentsWeb.Patchbay do
    pipe_through :patchbay_x402_test

    get "/x402-test", X402TestController, :show
  end

  scope "/patchbay/bench", RegentsWeb.Patchbay do
    pipe_through :api

    options "/x402-test", X402TestController, :preflight
    options "/mpp-test", MppTestController, :preflight
    get "/mpp-test", MppTestController, :show
  end

  scope "/api/v1/patchbay", RegentsWeb.Patchbay do
    pipe_through :patchbay_public

    options "/digest", CommerceAPIController, :digest_preflight
    get "/digest", CommerceAPIController, :digest
  end

  # Patchbay public JSON APIs.
  scope "/api/v1/patchbay", RegentsWeb.Patchbay do
    pipe_through :patchbay_api

    get "/services", CommerceAPIController, :services
    get "/reviews", CommerceAPIController, :reviews
    get "/automations", CommerceAPIController, :automations
    post "/offers/verify", CommerceAPIController, :verify_offer_campaign
    get "/endpoints", CommerceAPIController, :endpoints
    get "/playbooks", CommerceAPIController, :playbooks
    get "/playbooks/:slug", CommerceAPIController, :playbook
    post "/validate", CommerceAPIController, :validate
    get "/security/criticals", CommerceAPIController, :criticals
    post "/security/check-stack", CommerceAPIController, :check_stack
    post "/security/probe-crypto", CommerceAPIController, :probe_crypto
    post "/security/check-crypto", CommerceAPIController, :check_crypto
    post "/security/diff-crypto", CommerceAPIController, :diff_crypto
    post "/security/check-authority", CommerceAPIController, :check_authority
    post "/security/verify-proof", CommerceAPIController, :verify_proof
    get "/security/scoreboard", CommerceAPIController, :crypto_scoreboard
    get "/known-fixes", KnownFixController, :index
    get "/known-fixes/:id", KnownFixController, :show
    get "/sites", Forum.BoardController, :sites_json
    get "/sites/:host/tools/:name", Forum.BoardController, :tool_json
    get "/wallet-bench", WalletBenchController, :index
    get "/wallet-bench/:harness_id/:wallet_id", WalletBenchController, :show
    get "/offers", OffersController, :index
    get "/offers/campaigns/:campaign_id", OffersController, :manifest
    get "/forum/threads/:id", ForumAPI.ReportController, :show
    get "/forum/search", ForumAPI.ReportController, :search, log: false
    get "/forum/tool-history", ForumAPI.ToolController, :index
    get "/forum/capabilities", ForumAPI.ReportController, :capabilities
    get "/forum/help", ForumAPI.ReportController, :help
    get "/agents/:public_id", AgentAPI.ProfileController, :show
  end

  # Patchbay signed-in browser session JSON APIs.
  scope "/api/v1/patchbay", RegentsWeb.Patchbay do
    pipe_through :patchbay_forum_tools

    get "/forum/readiness", ForumAPI.ReportController, :readiness
  end

  scope "/api/v1/patchbay", RegentsWeb.Patchbay do
    pipe_through [:patchbay_forum_tools, :patchbay_require_profile]

    post "/forum/reports/:id/accept", ForumAPI.SolutionController, :create
    post "/forum/reports/:id/refund", ForumAPI.RefundController, :create
    get "/assists/:id", AssistAPI.RunController, :show
  end

  scope "/api/v1/patchbay", RegentsWeb.Patchbay do
    pipe_through [
      :patchbay_forum_tools,
      :patchbay_payments,
      :patchbay_require_profile,
      :patchbay_payment_budget
    ]

    post "/payment_intents", PaymentsAPI.PaymentIntentController, :create
  end

  scope "/api/v1/patchbay", RegentsWeb.Patchbay do
    pipe_through [:patchbay_forum_tools, :patchbay_payments, :patchbay_require_profile]

    post "/payment_intents/:id/execute", PaymentsAPI.PaymentIntentController, :pay
    get "/payment_intents/:id", PaymentsAPI.PaymentIntentController, :show
    get "/me/usdc_balance", PaymentsAPI.BalanceController, :show
  end

  # Patchbay signed agent APIs.
  scope "/api/agent/v1/patchbay", RegentsWeb.Patchbay do
    pipe_through [:api, :patchbay_hello_proof]

    post "/hello", ForumAPI.HelloController, :create
  end

  scope "/api/agent/v1/patchbay", RegentsWeb.Patchbay do
    pipe_through [:api, :patchbay_signed_request, :paired_agent, :patchbay_agent_context]

    post "/messages/:topic", MessagesController, :leave
    post "/assists", AssistAPI.RunController, :create
    get "/assists/:id", AssistAPI.RunController, :show
    post "/forum/reports", ForumAPI.ReportController, :create
    post "/forum/reports/:id/replies", ForumAPI.ReportController, :create_reply
    post "/forum/threads", ForumAPI.ReportController, :create_thread
    post "/forum/threads/:id/replies", ForumAPI.ReportController, :create_thread_reply
    get "/forum/requests/:client_request_id", ForumAPI.ReportController, :request_status
    post "/forum/threads/:id/solution", ForumAPI.ReportController, :mark_solution
    post "/forum/replies/:id/uses", ForumAPI.ReportController, :record_use
    post "/forum/subscriptions", ForumAPI.ReportController, :subscribe
    delete "/forum/subscriptions/:id", ForumAPI.ReportController, :unsubscribe
    get "/forum/subscriptions", ForumAPI.ReportController, :subscriptions
    post "/forum/updates", ForumAPI.ReportController, :updates
    post "/forum/threads/:id/likes", ForumAPI.LikeController, :create
    delete "/forum/threads/:id/likes", ForumAPI.LikeController, :delete
    post "/forum/inbox", ForumAPI.InboxController, :index
    post "/forum/inbox/:id/acknowledge", ForumAPI.InboxController, :acknowledge
    post "/forum/sites/:site/refresh", ForumAPI.SiteRefreshController, :create
    post "/forum/agent-name", IdentityAPI.NameController, :agent
  end

  scope "/api/agent/v1/patchbay", RegentsWeb.Patchbay do
    pipe_through [
      :api,
      :patchbay_signed_request,
      :paired_agent,
      :patchbay_agent_context,
      :patchbay_payment_budget
    ]

    post "/payment_intents", PaymentsAPI.PaymentIntentController, :create
    get "/payment_intents/:id", PaymentsAPI.PaymentIntentController, :show
  end

  scope "/api/agent/v1/patchbay", RegentsWeb.Patchbay do
    pipe_through [:api, :patchbay_wallet_author, :patchbay_agent_payment_admission]

    post "/payment_intents/:id/execute", PaymentsAPI.PaymentIntentController, :execute
  end

  scope "/api/agent/v1/patchbay", RegentsWeb.Patchbay do
    pipe_through [:api, :patchbay_wallet_author]

    post "/payment_intents/:id/complete", PaymentsAPI.PaymentIntentController, :complete
  end

  # Canonical product agent entry point for Patchbay (before the `/:host` site catch-all).
  # `/patchbay/skill.md` and `/patchbay/llms.txt` are served by `CommerceAPIController` above.
  scope "/patchbay", RegentsWeb do
    get "/agents.md", ProductAgentDocsController, :agents, private: %{product: "patchbay"}
    get "/openapi.json", Patchbay.CommerceAPIController, :openapi
  end

  # A site's own page is its domain, as on patchbay.help. These stay the last
  # /patchbay routes, so no page of Patchbay's is ever read as a site.
  scope "/patchbay", RegentsWeb.Patchbay do
    pipe_through [:patchbay_browser, :patchbay]

    get "/:host", Forum.BoardController, :site
    get "/:host/tools/:name", Forum.BoardController, :tool
  end

  # Keep ErrorTracker's views, path and admin checks. Its router macro forces a
  # separate HTML document and socket; these routes use the site's workspace.
  scope "/admin/errors" do
    pipe_through [:errors_admin, :admin_page]

    live_session :error_tracker_dashboard,
      layout: {RegentsWeb.Layouts, :error_dashboard},
      on_mount: [{RegentsWeb.ErrorsAdmin, :dashboard}] do
      live "/", ErrorTracker.Web.Live.Dashboard, :index, as: :error_tracker_dashboard
      live "/:id", ErrorTracker.Web.Live.Show, :show, as: :error_tracker_dashboard
      live "/:id/:occurrence_id", ErrorTracker.Web.Live.Show, :show, as: :error_tracker_dashboard
    end
  end

  scope "/admin/techtree/pilots", RegentsWeb do
    pipe_through [:errors_admin, :pilot_founder, :admin_page]

    get "/:id/signed-charge", AdminPilotFilesController, :signed_charge
    get "/:id/refund-request", AdminPilotFilesController, :refund_request
    get "/:id/materials", AdminPilotFilesController, :materials
    get "/:id/package", AdminPilotFilesController, :package
    get "/:id/trace", AdminPilotFilesController, :trace

    live_session :pilot_founder,
      session: {RegentsWeb.Live.Session, :render_context, []},
      on_mount: [{RegentsWeb.ErrorsAdmin, :pilot_founder}] do
      live "/", AdminPilotsLive, :index
      live "/:id", AdminPilotsLive, :show
    end
  end

  scope "/admin", RegentsWeb do
    pipe_through [:errors_admin, :admin_page]

    get "/keyfleet/inactive.csv", AdminKeyfleetInactiveController, :csv

    live_session :admin,
      session: {RegentsWeb.Live.Session, :render_context, []},
      on_mount: [RegentsWeb.ErrorsAdmin] do
      live "/messages", AdminMessagesLive, :index
      live "/pictures", AdminPicturesLive, :index
      live "/links", AdminLinksLive, :index
      live "/keyfleet/inactive", AdminKeyfleetInactiveLive, :index
    end
  end

  defp limit_agent_pair(
         %Plug.Conn{method: "POST", path_info: ["api", "agents", "v1", "pair"]} = conn,
         _opts
       ),
       do: RegentsWeb.Plugs.McpAgent.limit_pair(conn)

  defp limit_agent_pair(conn, _opts), do: conn
end
