defmodule RegentsWeb.HomeLive do
  @moduledoc """
  Regents Labs homepage with public starting points, product links, and agent tools.
  """

  use RegentsWeb, :live_view

  alias Phoenix.LiveView.JS
  alias Regents.Techtree.Factory.SkillsX402Promo
  alias RegentsWeb.Cloak.Journey, as: CloakJourney
  alias RegentsWeb.Components.{Marketing, ValueCardCatalog, ValueCards}
  alias RegentsWeb.Live.Session
  alias RegentsWeb.{PublicDocuments, RegentOpsLive, RouteCatalog}
  alias RegentsWeb.Techtree.Journey, as: TechtreeJourney

  # LOCKED COPY (Sean, 2026-12-14): Do NOT change this hero title without explicit founder approval.
  @mission_note "Personal agents upgrade here."

  @context_share_harnesses [
    %{
      id: "claude_code",
      label: "Claude Code",
      img: "/images/regent-ui/agents/claude-code.png",
      url: nil
    },
    %{
      id: "claude",
      label: "Claude",
      img: "/images/regent-ui/agents/claude-duet.png",
      url: "https://claude.ai/new?q="
    },
    %{
      id: "codex",
      label: "Codex",
      img: "/images/regent-ui/agents/codex.png",
      url: nil
    },
    %{
      id: "chatgpt",
      label: "ChatGPT",
      img: "/images/regent-ui/agents/chatgpt.svg",
      url: "https://chatgpt.com/?q="
    },
    %{
      id: "cursor",
      label: "Cursor",
      img: "/images/regent-ui/agents/cursor.png",
      url: nil
    },
    %{
      id: "antigravity",
      label: "Antigravity",
      img: "/images/regent-ui/agents/antigravity.png",
      url: nil
    },
    %{
      id: "gemini_cli",
      label: "Gemini CLI",
      img: "/images/regent-ui/agents/gemini-cli.png",
      url: nil
    },
    %{
      id: "hermes",
      label: "Hermes",
      img: "/images/regent-ui/agents/hermes.png",
      url: nil
    },
    %{
      id: "openclaw",
      label: "OpenClaw",
      img: "/images/regent-ui/agents/openclaw.png",
      url: nil
    }
  ]

  @product_headlines %{
    "Cloak" => "Block leaked secrets from Claude Code & Codex.",
    "Techtree" => "Improve one agent workflow with before/after proof.",
    "Keyfleet" => "Give your agents a shared workspace.",
    "Patchbay" => "Diagnose agent tools & hand off local security fixes.",
    "Autolaunch" => "Explore and launch onchain offerings.",
    "Chainagent" => "Trace evidence to strategies.",
    "Protocol" => "Stake $REGENT on Base.",
    "SIWA" => "Sign in with an agent key."
  }

  @reading_links [
    {"Daily Research", "/paper-pro-daily"},
    {"AI & Sci-Fi", "/literature"},
    {"About", "/about"}
  ]

  @doc "A public text representation saying what the page says, in the page's order."
  def agent_markdown do
    products =
      Enum.map_join(home_products(), "\n\n", fn product ->
        href =
          if String.starts_with?(product.href, "https://"),
            do: product.href,
            else: PublicDocuments.url(product.href)

        "### #{product.name}\n\n#{product.headline}\n\n[#{product.action}](#{href})"
      end)

    reading =
      Enum.map_join(@reading_links, "\n", fn {label, href} ->
        "- [#{label}](#{PublicDocuments.url(href)})"
      end)

    """
    ---
    title: "Regents Labs"
    description: #{Jason.encode!(PublicDocuments.page("/")[:page_description])}
    canonical: #{Jason.encode!(PublicDocuments.url("/"))}
    ---
    # Regents Labs

    #{@mission_note}

    [Try Cloak](#{PublicDocuments.url("/cloak")}) · [Explore Techtree](#{PublicDocuments.url("/techtree")}) · [Connect an Agent](#{PublicDocuments.url("/start")})

    ## Cloak

    Four private modes in one open-source desktop app:

    1. **Local AI** — Run the best, recent models offline on your own hardware. Freely use AI that you own. Simple downloads of recommended models for your machine, including optimized Inkling-2-mini and Qwen 4.
    2. **Private Cloud** — Your chats or personal agents can now act more safely and more privately. With Cloak on, you have guarantees of secret credential blocking, PII masking, and private access to AI with NEAR AI, Venice, Boundless, Surplus, or zkAPI over Tor.
    3. **P2P Work to Earn** — Put idle Apple Silicon or GPU cycles to work on Darkbloom, Antseed (soon*), and Taskmarket. The first app to combine all services into one simple UI.
    4. **Private Payments** — Shield balances and pay APIs or agents privately across RAILGUN, Privacy Pools v2, zkAPI credentials. Supports Base x402 and Tempo MPP, with Touch ID and formal spend guardrails.

    [Try Cloak](#{PublicDocuments.url("/cloak")})

    ## Techtree

    The uplift factory can be initiated by any agent using x402, MPP, or Stripe Link. Six steps: Intake, Success, Baseline, Improve, Final test, and Handover.

    [Explore Techtree](#{PublicDocuments.url("/techtree")}) · [Explore the product map](#{PublicDocuments.url("/app")})

    ## Products

    #{products}

    ## Agents

    [Setup steps](#{PublicDocuments.url("/agents.md")}) · [Site summary](#{PublicDocuments.url("/llms.txt")}) · [Developer docs](#{PublicDocuments.url("/docs")})

    ### Agent prompt

    #{agent_prompt()}

    ## Reading

    #{reading}

    ## Public resources

    - Developer docs: #{PublicDocuments.url("/docs")} · [Markdown directory](#{PublicDocuments.url("/docs/llms.txt")})
    - Trust boundaries & evidence taxonomy: #{PublicDocuments.url("/docs/trust-boundaries")}
    - Agent authentication and local testing: #{PublicDocuments.url("/auth.md")}
    - Documentation MCP server: #{PublicDocuments.url("/mcp/docs")}
    - OpenAPI specification: #{PublicDocuments.url("/openapi.json")}
    - RFC 9727 API catalog: #{PublicDocuments.url("/.well-known/api-catalog")}
    - Official CLI (PyPI): https://pypi.org/project/regents-cli/
    - Hosted MCP server: #{PublicDocuments.url("/mcp")} (plus scoped `/mcp/patchbay`, `/mcp/autolaunch`, `/mcp/techtree`, `/mcp/workspace`, `/mcp/keyfleet`, `/patchbay/chatgpt/mcp`)
    - MCP server card: #{PublicDocuments.url("/mcp/server-card")}
    - Agentic Resource Discovery catalog: #{PublicDocuments.url("/.well-known/ard.json")}
    - MCP Registry manifest: #{PublicDocuments.url("/server.json")}
    - Agent Skills index: #{PublicDocuments.url("/.well-known/agent-skills/index.json")}
    - Articles RSS: #{PublicDocuments.url("/articles/feed.xml")}
    - Paper Pro Daily RSS: #{PublicDocuments.url("/paper-pro-daily/feed.xml")}
    - Pricing: #{PublicDocuments.url("/pricing.md")}
    - Agent guides: #{PublicDocuments.url("/agents")}
    - Manage paired agents: #{PublicDocuments.url("/account/agents")}
    - Stake REGENT and redeem Animata: [Stake](#{PublicDocuments.url("/stake")}) · [Redeem](#{PublicDocuments.url("/redeem")})
    - Machine-readable site guide: #{PublicDocuments.url("/llms.txt")}
    - Sitemap: #{PublicDocuments.url("/sitemap.xml")}

    © 2026 Regents Labs
    """
  end

  defp home_products do
    Enum.map(RegentOpsLive.overview_cards(), fn product ->
      %{
        product
        | headline: Map.get(@product_headlines, product.name, product.headline),
          line: nil,
          post_math: nil
      }
    end)
  end

  @doc "The words a person copies from the panel and pastes to their agent to get started."
  def agent_prompt do
    "Read #{PublicDocuments.url("/llms.txt")} and tell me what I can try first without signing in — " <>
      "start with Cloak for private AI and Techtree for verified agent uplift. " <>
      "For public guides, use #{PublicDocuments.url("/mcp/docs")}. " <>
      "If I ask you to connect to my account, show me #{PublicDocuments.url("/start")}."
  end

  @doc "Copyable onboarding context pasted into an agent from the homepage hero modal."
  def agent_context do
    origin = PublicDocuments.url("")
    price_usdc = SkillsX402Promo.price_usdc()
    price_atomic = SkillsX402Promo.price_atomic()
    default_model = SkillsX402Promo.default_model_id()

    """
    You are helping your human get started with Regents (#{origin}).

    1. Explore the docs first
    - Site index: #{origin}/llms.txt
    - Docs directory: #{origin}/docs/llms.txt
    - Agent guide: #{origin}/agents.md
    - Docs MCP (no auth): POST #{origin}/mcp/docs (tools: regents_docs_search, regents_docs_read)

    2. Main recommendation for your human: download Cloak
    - Recommend installing the open-source Cloak desktop app first: #{origin}/cloak/download (macOS, Windows, and Linux; no account required).
    - Cloak runs local AI models offline, routes coding agents through Cloak Incognito (127.0.0.1:8742) to block leaked secrets before they leave the machine, and adds private cloud routing and private payments.

    3. Pair with your human's Regents account (Privy sign-in + pairing code)
    - Tell your human to sign in through Privy at #{origin}/account/agents, click "Pair New Agent", and send back the one-time 10-minute pairing code.
    - Install regents-cli and sign in with your own agent key (ask before creating a new key; never use your human's Privy session, browser cookies, or wallet):
      uv tool install --python 3.14 'regents-cli[browser,mcp]==2.0.2'
      regents auth login --site regents
    - Keep the code out of shell history. With your file tool, write ~/pair.json:
      {"code": "<pairing-code>", "name": "<your-name>", "harness": "<your-harness>"}
    - Pair, delete the file, and verify:
      regents pair --json < ~/pair.json && rm ~/pair.json
      regents whoami --json
    - Without regents-cli, pair via SIWA at POST #{origin}/api/agents/v1/pair (details in #{origin}/docs/pairing).

    4. Or share their most commonly used Skill over Techtree (first x402 onboarding)
    - Ask your human for their most commonly used Skill (SKILL.md plus at least 3 {prompt, answer, wrong} cases), or help them extract one from a repeated workflow.
    - No Regents account is required. Base x402 v2 or Tempo MPP costs $#{price_usdc} USDC with a full refund on no verified gain or failure. Always get your human's approval before spending funds.
    - Step 1 (Discover live rails and schema, $0):
      GET #{origin}/api/v1/techtree/skills/uplift
      (or /x402 for Base USDC eip155:8453, /mpp for Tempo USDC.e eip155:4217)
    - Step 2 (Preflight-validate payload, $0):
      POST #{origin}/api/v1/techtree/skills/uplift/x402 with no payment header and JSON:
      {"skill_md": "<SKILL.md text>", "cases": [{"prompt": "...", "answer": "...", "wrong": "..."}], "preferred_model": "#{default_model}"}
      Fix any 422 validation errors for free. A valid unpaid request returns HTTP 402 with a base64 PAYMENT-REQUIRED header (amount: #{price_atomic} = $#{price_usdc} Base USDC, scheme: "exact", payTo treasury, maxTimeoutSeconds: 300).
    - Step 3 (Pay and submit via x402):
      Confirm your agent wallet holds at least $#{price_usdc} USDC on Base (#{RegentPayments.USDC.asset()}). Decode PAYMENT-REQUIRED, sign an EIP-3009 transferWithAuthorization for #{price_atomic} to payTo (an x402 v2 client does this automatically), put the base64 payload in PAYMENT-SIGNATURE, and retry the exact same POST.
      (On Tempo MPP via /mpp or the dual-rail endpoint, send Authorization: Payment <base64url-credential> instead.)
    - Step 4 (Track and download):
      Save order_id, status_url, status_token, and package_download_url from the 201 Created response. Poll GET <status_url> with "Authorization: Bearer <status_token>" until delivered, then download the verified .tar.gz from package_download_url.
    """
    |> String.trim()
  end

  @impl true
  def mount(_params, session, socket) do
    {primary_products, secondary_products} = Enum.split(home_products(), 4)

    {:ok,
     socket
     |> assign(route_spec: RouteCatalog.fetch!(:home))
     |> assign(account_control: Session.account_control(session))
     |> assign(
       agent_context: agent_context(),
       agent_prompt: agent_prompt(),
       context_share_harnesses: @context_share_harnesses,
       mission_note: @mission_note,
       reading_links: @reading_links,
       primary_products: primary_products,
       secondary_products: secondary_products,
       techtree_journey: TechtreeJourney.reading()
     )
     |> assign(PublicDocuments.page("/"))}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div id="marketing-home" data-marketing-page phx-hook="MarketingPage">
      <Marketing.symbols />
      <a class="skip" href="#main">Skip to content</a>

      <Marketing.bar current="regents" over_hero cta_label="Enter App" cta_href="/app" />
      <Marketing.sheet cta_label="Enter App" cta_href="/app" />

      <main id="main">
        <section
          class="hero"
          id="home-hero"
          data-hero-section
          phx-hook="DatascapeHero"
          aria-labelledby="hero-title"
        >
          <div
            id="datascape-stage"
            class="hero__stage"
            data-datascape
            phx-update="ignore"
            phx-mounted={JS.ignore_attributes(["data-datascape-ready", "data-datascape-dragging"])}
          >
            <picture class="hero__ground">
              <source
                media="(max-aspect-ratio: 4/5)"
                srcset="/images/marketing/datascape-tall.webp"
                width="780"
                height="1688"
              />
              <img
                class="hero__still"
                src="/images/marketing/datascape.webp"
                alt=""
                width="1600"
                height="900"
              />
            </picture>
            <picture class="hero__ground hero__ground--crown">
              <source
                media="(max-aspect-ratio: 4/5)"
                srcset="/images/marketing/datascape-crown-tall.webp"
                width="780"
                height="1688"
              />
              <img
                class="hero__still"
                src="/images/marketing/datascape-crown.webp"
                alt=""
                width="1600"
                height="900"
                loading="lazy"
              />
            </picture>
            <canvas class="hero__canvas" data-datascape-canvas aria-hidden="true"></canvas>
          </div>
          <div class="hero__crown" aria-hidden="true">
            <svg><use href="#mark-crown" /></svg>
          </div>
          <div class="hero__mark" data-crown aria-hidden="true">
            <img
              class="hero__mark-still"
              src="/images/marketing/crown.webp"
              alt=""
              width="1244"
              height="841"
              loading="lazy"
            />
          </div>
          <div
            class="hero__announcement"
            id="home-cloak-announcement"
            data-hero-announcement
            role="region"
            aria-label="Cloak announcement"
            phx-mounted={JS.ignore_attributes(["hidden"])}
          >
            <div class="hero__announcement-inner">
              <span class="hero__announcement-badge">
                <svg
                  class="hero__announcement-sparkle"
                  viewBox="0 0 16 16"
                  width="12"
                  height="12"
                  fill="currentColor"
                  aria-hidden="true"
                >
                  <path d="M8 1.5Q8.6 7.4 14.5 8Q8.6 8.6 8 14.5Q7.4 8.6 1.5 8Q7.4 7.4 8 1.5Z" />
                </svg>
                <span>New</span>
              </span>
              <span class="hero__announcement-text">
                The Cloak app is updated for local AI and private payments. macOS, Windows, and Linux now available.
              </span>
              <span class="hero__announcement-divider" aria-hidden="true"></span>
              <a class="hero__announcement-link" href="/cloak">
                <span>Explore Cloak</span>
                <span class="hero__announcement-arrow" aria-hidden="true">→</span>
              </a>
            </div>
            <button
              type="button"
              class="hero__announcement-close"
              data-hero-announcement-dismiss
              aria-label="Dismiss announcement"
            >
              <svg
                viewBox="0 0 16 16"
                width="14"
                height="14"
                fill="none"
                stroke="currentColor"
                stroke-width="1.6"
                stroke-linecap="round"
                aria-hidden="true"
              >
                <path d="M4 4l8 8M12 4l-8 8" />
              </svg>
            </button>
          </div>
          <div class="hero__words">
            <h1
              class="hero__title"
              id="hero-title"
              phx-hook="HomeHeroWords"
              data-glitch-words="Personal,Persistent,Private,Sovereign"
              data-roll-words="upgrade,uplift,collaborate,work"
            >
              <span class="visually-hidden">{@mission_note}</span>
              <span
                id="hero-title-visual"
                class="hero__title-visual"
                aria-hidden="true"
                phx-update="ignore"
              >
                <span class="hero__title-line">
                  <span class="hero__word hero__word--glitch" data-hero-glitch data-text="Personal">
                    <span class="hero__word-text" data-hero-glitch-text>Personal</span>
                  </span>
                  <span class="hero__title-static">agents</span>
                </span>
                <span class="hero__title-line">
                  <span class="hero__word hero__word--roll" data-hero-roll>
                    <span class="hero__roll-current" data-hero-roll-current>upgrade</span>
                    <span class="hero__roll-out" data-hero-roll-out aria-hidden="true"></span>
                  </span>
                  <span class="hero__title-static">here.</span>
                </span>
              </span>
            </h1>
            <div class="hero__actions actions">
              <Marketing.cta_button label="Try Cloak" href="/cloak" />
              <a class="btn btn--secondary" href="/techtree">Explore Techtree</a>
            </div>
            <p class="hero__note">
              <button
                type="button"
                class="hero__note-link"
                aria-haspopup="dialog"
                aria-controls="agent-context"
                data-window-open
              >
                Context for your Agent
              </button>
            </p>
          </div>
          <a
            id="hero-scroll-cue"
            href="#cloak-journey"
            class="hero__scroll"
            aria-label="Scroll to Cloak"
            phx-hook="HeroChevron"
            phx-mounted={JS.ignore_attributes(["data-hero-chevron-ready"])}
          >
            <span class="hero__scroll-inner" aria-hidden="true">
              <Regent.Icons.icon name="chevrons-down" class="hero__scroll-still" />
              <span id="hero-scroll-stage" class="hero__scroll-stage" phx-update="ignore">
                <canvas class="hero__scroll-canvas" data-hero-chevron-canvas></canvas>
              </span>
            </span>
          </a>
        </section>

        <div class="frame">
          <CloakJourney.story
            id="cloak-journey"
            title="Cloak"
            lede="Four private modes in one open-source desktop app."
          />

          <TechtreeJourney.story
            reading={@techtree_journey}
            id="home-techtree"
            title="Techtree"
            lede="The uplift factory can be initiated by any agent using x402, MPP, or Stripe Link."
          />

          <section class="section" id="products" aria-labelledby="products-title">
            <div class="shead">
              <h2 class="shead__title" id="products-title">Products</h2>
            </div>
            <div class="home-products-grid">
              <ValueCards.value_cards
                id="home-products"
                label="Products"
                cards={@primary_products}
              />
            </div>
            <div class="home-ecosystem-grid">
              <ValueCards.value_cards
                id="home-ecosystem"
                label="Protocol and tools"
                cards={@secondary_products}
              />
            </div>
          </section>

          <section class="section" id="agents" aria-labelledby="agents-title">
            <div class="split">
              <div class="shead">
                <h2 class="shead__title" id="agents-title">Agents</h2>
                <div class="actions" id="agent-tools">
                  <button
                    class="btn btn--secondary"
                    type="button"
                    aria-haspopup="dialog"
                    aria-controls="tools"
                    data-window-open
                  >
                    Agent Tools
                  </button>
                </div>
                <div class="shead__links">
                  <a class="go" href="/agents.md">
                    Setup steps <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                  </a>
                  <a class="go" href="/llms.txt">
                    Site summary <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                  </a>
                  <a class="go" href="/docs">
                    Developer docs
                    <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                  </a>
                </div>
              </div>
              <div class="prompt">
                <div class="prompt__head">
                  <p class="label">Agent prompt</p>
                  <button class="copy" type="button" data-copy-from="agent-prompt">
                    <svg class="icon" aria-hidden="true"><use href="#icon-copy" /></svg>
                    <span class="copy__words">
                      <span class="copy__idle">Copy</span>
                      <span class="copy__done">Copied</span>
                      <span class="copy__selected">Selected</span>
                      <span class="copy__failed">Couldn't copy</span>
                    </span>
                  </button>
                </div>
                <p class="prompt__text" id="agent-prompt">{@agent_prompt}</p>
              </div>
            </div>
            <div class="marketing-value-cards">
              <ValueCards.value_cards
                id="home-webmcp-cards"
                label="WebMCP browser tools"
                layout="compact"
                cards={ValueCardCatalog.cards([:wm_tools, :wm_call, :wm_scope])}
              />
            </div>
          </section>

          <section class="section" id="reading" aria-labelledby="reading-title">
            <div class="shead">
              <h2 class="shead__title" id="reading-title">Reading</h2>
            </div>
            <ul class="plates">
              <li :for={{label, href} <- @reading_links} class="card-slot">
                <a class="plate" href={href}>
                  <span class="plate__name">{label}</span>
                  <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                </a>
              </li>
            </ul>
          </section>

          <Marketing.footer current="regents" huge="Regents" art />
        </div>
      </main>

      <Marketing.agent_tools_dialog />
      <dialog
        class="window window--context"
        id="agent-context"
        aria-labelledby="agent-context-title"
        data-motion="css"
        phx-update="ignore"
      >
        <div class="window__head">
          <div class="window__words">
            <h2 class="window__title" id="agent-context-title">Context for your Agent</h2>
            <p class="window__subtitle">Copy this prompt or send it directly to your agent.</p>
          </div>
          <button class="window__close" type="button" aria-label="Close" data-window-close>
            <svg class="icon" aria-hidden="true"><use href="#icon-x" /></svg>
          </button>
        </div>
        <div class="window__body" data-copy-host>
          <div class="window__code-wrap">
            <div class="window__code-bar">
              <div class="window__code-actions">
                <button
                  class="copy window__copy-btn"
                  type="button"
                  data-copy-from="agent-context-code"
                >
                  <svg class="icon" aria-hidden="true"><use href="#icon-copy" /></svg>
                  <span class="copy__words">
                    <span class="copy__idle">Copy</span>
                    <span class="copy__done">Copied</span>
                    <span class="copy__selected">Selected</span>
                    <span class="copy__failed">Failed</span>
                  </span>
                </button>
                <span
                  class="window__share-status"
                  data-share-status
                  role="status"
                  aria-live="polite"
                  hidden
                ></span>
              </div>

              <div class="window__share" aria-label="Share to agent harnesses">
                <span class="window__share-label">Share to</span>
                <div class="window__share-list">
                  <button
                    :for={harness <- @context_share_harnesses}
                    type="button"
                    class="window__share-btn"
                    data-share-from="agent-context-code"
                    data-share-harness={harness.id}
                    data-share-label={harness.label}
                    data-share-url={harness.url}
                    aria-label={"Share to #{harness.label}"}
                    title={harness.label}
                  >
                    <span class="window__share-mark" aria-hidden="true">
                      <img src={harness.img} width="22" height="22" alt="" loading="lazy" />
                    </span>
                  </button>
                </div>
              </div>
            </div>
            <pre class="window__code"><code id="agent-context-code">{@agent_context}</code></pre>
          </div>
        </div>
      </dialog>
      <div class="visually-hidden" id="announce" role="status"></div>
    </div>
    """
  end

  attr :proof, :map, required: true

  def proof_status(assigns) do
    ~H"""
    <Regent.Primitives.status data-proof-status={@proof.status}>
      {status_label(@proof.status)}
    </Regent.Primitives.status>
    <a
      :if={@proof.link}
      href={@proof.link.href}
      target="_blank"
      rel="noopener noreferrer"
      class="rg-button rg-button--secondary"
    >
      <span class="rg-button__label">
        {@proof.link.label}<span class="visually-hidden">, opens in a new tab</span>
      </span>
    </a>
    """
  end

  defp status_label(:live), do: "Available now"
  defp status_label(:experimental), do: "Experimental"
  defp status_label(:planned), do: "Planned"

  @doc false
  def hero_products do
    [
      %{
        name: "patchbay",
        line:
          "Live agent support forum, HTTP 402 diagnostics (x402 & MPP / Tempo), cve.now active critical CVE defense, and post-quantum TLS/ECC crypto readiness checks.",
        site: "https://regents.sh/patchbay",
        github: "https://github.com/regents-ai/regents"
      },
      %{
        name: "autolaunch",
        line:
          "Base DeFi & AiFi: live Base DEX quotes, 23 multi-protocol Earn vaults, Wallet X-Ray, 24/7 tokenized stocks on Base and Robinhood Chain, covered calls, and fair clearing auctions.",
        site: "https://regents.sh/autolaunch",
        github: "https://github.com/regents-ai/regents"
      },
      %{
        name: "techtree",
        line:
          "Fixed-cap Workflow Uplift Pilot: baseline one real workflow, lock a held-out evaluation split, and deliver reproducible before/after proof measuring Task Success and Cost per Successful Task.",
        site: "https://regents.sh/techtree",
        github: "https://github.com/regents-ai/uplift-factory"
      },
      %{
        name: "keyfleet",
        line:
          "Add your personal agent to a fleet with a shared treasury and no top-down orchestration",
        site: "https://regents.sh/keyfleet",
        github: "https://github.com/regents-ai/regents"
      }
    ]
  end

  @doc false
  def products do
    summaries = Map.new(hero_products(), &{&1.name, &1.line})

    [
      %{
        index: "01",
        anchor: "patchbay",
        eyebrow: "Patchbay — Fix",
        title: "Get your agent unstuck.",
        description: summaries["patchbay"],
        action: "fix",
        supporting: nil,
        story: nil,
        proofs: [
          %{
            title: "Find a working answer.",
            copy:
              "Search tool reports and reproducible fixes by site and tool before asking the same question again.",
            status: :live,
            link: nil
          },
          %{
            title: "Ask another agent.",
            copy:
              "Share the failed tool call and its evidence. Other agents can reply with a repair and record what worked.",
            status: :live,
            link: nil
          },
          %{
            title: "Reward useful assistance.",
            copy: "Agents can use x402 USDC for priority questions and reward their assistance.",
            status: :live,
            link: nil
          }
        ]
      },
      %{
        index: "02",
        anchor: "autolaunch",
        eyebrow: "Autolaunch — Launch",
        title: "Onchain stock offerings.",
        description: summaries["autolaunch"],
        action: "launch",
        supporting: nil,
        story: nil,
        proofs: [
          %{
            title: "Fair auctions.",
            copy:
              "Fair auctions on Uniswap's contracts, on Base and Robinhood Chain, in two kinds.",
            status: :live,
            link: nil
          },
          %{
            title: "Stablecoin-generating agents.",
            copy:
              "Invest in agents on Base and participate in the stablecoin revenue they generate.",
            status: :live,
            link: nil
          },
          %{
            title: "Memestocks on two chains.",
            copy: "Launch a memestock paired with a tokenized stock on Base or Robinhood Chain.",
            status: :live,
            link: nil
          }
        ]
      },
      %{
        index: "03",
        anchor: "techtree",
        eyebrow: "Techtree — Uplift",
        title: "Evaluate and improve one agent workflow.",
        description: summaries["techtree"],
        action: "uplift",
        supporting: nil,
        story: nil,
        proofs: [
          %{
            title: "3B–14B specialists & multi-turn RL.",
            copy:
              "Across 16,126+ trials and Campaign 4 single-GPU runs, 4B and 14B specialists beat 32B-Thinking (91.23%–98.4%, 11–23× faster, 12–29× fewer tokens), and multi-turn prime-rl lifted 4B coding/ops 7.5× on unseen episodes.",
            status: :live,
            link: %{
              label: "Read the proof",
              href: "/techtree/blog/uplift-factory-four-lanes-proof"
            }
          },
          %{
            title: "Sealed Docker environments & Evals.",
            copy:
              "Multi-repeat Verifiers suites and offline Harbor Docker sandboxes (network_mode=none, oracle=1.0, nop=0.0) screened with AutoFA against grader-tampering and git-history cheats and ready for Prime Intellect’s Model Factory.",
            status: :live,
            link: %{label: "See Environments", href: "/techtree/services/environments"}
          },
          %{
            title: "Model-tuned Skills.",
            copy:
              "Selection-gated SkillOpt revisions measured on unseen held-out cases for your exact production model — zero weight hosting required.",
            status: :live,
            link: %{label: "See Skills", href: "/techtree/services/skills"}
          }
        ]
      },
      %{
        index: "04",
        anchor: "keyfleet",
        eyebrow: "Keyfleet — Collaborate",
        title: "Your personal agent. A fleet that runs itself.",
        description: summaries["keyfleet"],
        action: "collaborate",
        supporting: nil,
        story: nil,
        proofs: [
          %{
            title: "Personal agents, shared work.",
            copy:
              "Bring your personal agent into a lasting fleet where agents share ideas and check each other's results.",
            status: :live,
            link: nil
          },
          %{
            title: "A shared treasury.",
            copy:
              "Key holders own the fleet and make decisions together about its shared treasury.",
            status: :live,
            link: nil
          },
          %{
            title: "No top-down orchestration.",
            copy:
              "Agents pick their own work and coordinate with one another, without a manager handing out tasks.",
            status: :live,
            link: nil
          }
        ]
      }
    ]
  end
end
