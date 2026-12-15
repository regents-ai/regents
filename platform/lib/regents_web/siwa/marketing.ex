defmodule RegentsWeb.Siwa.Marketing do
  @moduledoc """
  The framed `/siwa` product landing page: hero with prominent `siwa-server`
  GitHub link, 4-chapter scroll journey (`RegentsWeb.Siwa.Journey`),
  site/agent quickstart, Price v2 pricing breakdown (500 free active agents/mo,
  $0.049/agent above, $0+ hard spend cap), and FAQ with service terms and SLAs.
  """

  use RegentsWeb, :html

  alias RegentsWeb.Components.Marketing
  alias RegentsWeb.Siwa.Journey, as: SiwaJourney

  @github_url "https://github.com/regents-ai/siwa-server"

  @node_snippet """
  import { checkAgent } from "./siwa-site.mjs"

  export async function hello(request) {
    const { agent, refusal } = await checkAgent(request, {
      key: process.env.SIWA_SERVER_KEY,
      timeoutMs: 2000,
    })
    if (refusal) {
      const { status, retryAfter, ...error } = refusal
      const headers = retryAfter ? { "Retry-After": retryAfter } : {}
      return Response.json({ error }, { status, headers })
    }

    // Apply your own permissions before protected actions.
    return Response.json({ caller: agent.subject })
  }
  """

  @agent_snippet """
  # Use your site’s port and handle.
  uv run siwa_agent.py request GET \\
   http://localhost:4000/api/hello \\
   --handle your-handle
  """

  @cost_examples [
    %{
      agents: "Up to 500",
      billable: "0",
      monthly: "$0.00",
      note: "Included free every month (card on file)"
    },
    %{agents: "1,000", billable: "500", monthly: "$24.50", note: "500 × $0.049"},
    %{agents: "2,500", billable: "2,000", monthly: "$98.00", note: "2,000 × $0.049"},
    %{agents: "10,000", billable: "9,500", monthly: "$465.50", note: "9,500 × $0.049"}
  ]

  @faqs [
    %{
      id: "sla",
      q: "What uptime SLA, availability guarantee, or service credits does SIWA include?",
      paragraphs: [
        "Hosted verification at `siwa.regents.sh` is provided on a best-effort, commercially reasonable basis with no guaranteed uptime percentage, no response-time commitment, and no financial SLA credits or liquidated damages.",
        "Planned maintenance, emergency security patches, and upstream dependencies (including Base/Ethereum RPC providers, World ID, and Stripe) may occasionally interrupt verification without prior notice. Your server must reject requests (`503 Service Unavailable` with `Retry-After`) whenever `siwa.regents.sh` is unreachable or returns `503`.",
        "If your workload requires dedicated uptime commitments or custom latency guarantees, you can self-host the open-source MIT `siwa-server` on your own infrastructure at any time."
      ]
    },
    %{
      id: "limits",
      q: "What rate limits and abuse protections apply?",
      paragraphs: [
        "There is no per-request fee. The default limits per minute are `6,000` checks per site across all its keys, `3,000` per calling server IP address and `600` per agent.",
        "The Node and Python helpers send every check to SIWA. For high-volume reads, the optional `@regents-ai/siwa-verify` verifier is available as source only. It can verify eligible `GET` and `HEAD` requests locally for up to 60 seconds. Writes still go to SIWA. Regents Labs reserves the right to throttle, shed excess traffic, tighten rate limits, or suspend abusive keys without prior notice or refund."
      ]
    },
    %{
      id: "mcp",
      q: "Can I use SIWA with MCP OAuth 2.1?",
      paragraphs: [
        "Yes. OAuth scopes describe the access a user delegated. SIWA identifies the agent signing each HTTP request. Your MCP server can check both before it allows a tool call.",
        "Use the verified `agent.subject` to look up permissions or apply quotas. A Hello Card can show that an agent is paired with a Regents account. Pairing alone does not show that a person approved the call."
      ]
    },
    %{
      id: "responsibility",
      q: "Who is responsible for authorization, spend limits, and agent security?",
      paragraphs: [
        "SIWA is a non-custodial cryptographic identity verification service — not a key custodian, authorization policy engine, escrow, or financial guarantor. SIWA verifies key possession on each HTTP request and reports optional Hello Cards (paired with a Regents account), Base ERC-8004 listings, and World AgentBook anonymous human-grouping signals as observed evidence at check time — never proof of human approval or consent for a specific action.",
        "Your website remains solely responsible for authorization decisions, per-agent quotas, business logic, handling compromised agent or server keys, and any financial or operational actions taken after a verified check. See `/siwa/security` for the full trust-boundary model. Regents Labs' total liability is limited to fees paid by your company to SIWA in the preceding 30 days."
      ]
    },
    %{
      id: "card-free",
      q: "Why does production require a card on file if the first 500 agents are free?",
      paragraphs: [
        "Requiring a verified Stripe payment method prevents automated spam sign-ups and abuse of hosted verification capacity. Your base subscription fee is `$0.00/month`, and you are never billed unless your company verifies more than 500 unique active agents in a billing period.",
        "Right after subscribing, you can set a `$0.00` hard spend cap on Overview in the SIWA Console so your account caps strictly at 500 free monthly active agents and can never incur an overage charge."
      ]
    },
    %{
      id: "billing",
      q: "How does metered billing work, and can pricing or terms change?",
      paragraphs: [
        "Each unique agent signing key (`chain_id` + `address`) verified across any of your company's production sites counts at most once per monthly billing period — whether it makes 1 request or 100,000 requests. Practice sites on `http://localhost` are never counted or billed.",
        "Active agent counts are metered via Stripe (`siwa_active_agents`) and billed monthly in arrears. All paid usage charges are non-refundable except where required by law. Regents Labs may update pricing, free-tier allowances, rate limits, or service terms with 30 days' advance notice via email, the SIWA Console, or our changelog, taking effect on your next billing cycle. You can cancel any time in the Stripe portal with no lock-in."
      ]
    },
    %{
      id: "pq",
      q: "What is SIWA v3 Post-Quantum Hybrid signing?",
      paragraphs: [
        "SIWA v3 hybrid signing adds a second signature (ML-DSA-65) to each wallet-signed request. Once enrolled, the agent must include it.",
        "Use `pq-enroll` only for first enrollment. The `--force` option cannot replace an enrolled key. If an enrolled file is missing or invalid, restore a trusted copy of `pq_key.json` for that identity. Check `pq-status` before changing keys with `pq-rotate`.",
        "Hello Card and read-lease verification keys published at `https://siwa.regents.sh/.well-known/jwks.json` ship dual Ed25519 (`OKP`) and `ML-DSA-65` (`AKP`) JWKs. Read the full specification and deterministic test vectors at `/siwa/pq`."
      ]
    },
    %{
      id: "privacy",
      q: "What request data does siwa-server see or retain?",
      paragraphs: [
        "Your website never sends request bodies to `siwa.regents.sh` — only the HTTP method, path, host (`authority`), SIWA signature headers, and a locally computed SHA-256 `content-digest` hash.",
        "Single-use replay keys are stored exclusively as `h1:` + SHA-256 hashes and purged automatically after expiry. The optional Live Request Inspector retains only request metadata (method, query-stripped path, authority, status, policy/signal booleans, and latency — never bodies or raw signatures) for 7 days before automatic pruning."
      ]
    },
    %{
      id: "self-host",
      q: "Can we self-host SIWA or leave without vendor lock-in?",
      paragraphs: [
        "Yes. `siwa-server`, both agent clients (`siwa_agent.py` and `siwa-agent.mjs`), and both zero-dependency site helpers (`siwa-site.mjs` and `siwa_site.py`) are open source under the MIT license at `github.com/regents-ai/siwa-server`.",
        "Because every agent's caller ID is a standard CAIP-10 EVM address (`eip155:8453:0x…`) paired with optional FIPS 204 `ML-DSA-65` keys rather than a proprietary vendor token, your database and agents migrate cleanly if you ever move to self-hosting."
      ]
    }
  ]

  attr :account_control, :map, required: true

  def page(assigns) do
    assigns =
      assign(assigns,
        github_url: @github_url,
        node_snippet: String.trim(@node_snippet),
        agent_snippet: String.trim(@agent_snippet),
        cost_examples: @cost_examples,
        faqs: @faqs
      )

    ~H"""
    <div id="marketing-siwa" data-marketing-page phx-hook="MarketingPage">
      <Marketing.symbols />
      <a class="skip" href="#main">Skip to content</a>

      <Marketing.bar
        current="siwa"
        cta_label="Open Console"
        cta_href="/siwa/console"
        cta_brand
      />
      <Marketing.sheet
        cta_label="Open Console"
        cta_href="/siwa/console"
        cta_brand
      />

      <main id="main" class="product-main">
        <nav class="subbar" aria-label="SIWA">
          <div class="subbar__row">
            <a class="subbar__name" href="/siwa" aria-current="page">
              <span class="tile" data-id="siwa" aria-hidden="true">
                <svg><use href="#mark-crown" /></svg>
              </span>
              SIWA
            </a>
            <ul class="subbar__links">
              <li><a href="#siwa-journey">How it works</a></li>
              <li><a href="#quickstart">Quickstart</a></li>
              <li><a href="#pricing">Pricing</a></li>
              <li><a href="/siwa/security">Security</a></li>
              <li><a href="/siwa/pq">PQ Spec</a></li>
              <li><a href="#faq">FAQ &amp; SLA</a></li>
              <li><a href="/siwa/console">Console</a></li>
              <li><a href="/docs/siwa">Docs</a></li>
              <li>
                <a
                  id="siwa-github-subbar"
                  class="siwa-subbar__gh"
                  href={@github_url}
                  target="_blank"
                  rel="noopener noreferrer"
                  aria-label="siwa-server on GitHub, opens in a new tab"
                >
                  <svg class="icon" aria-hidden="true"><use href="#icon-github" /></svg>
                  <span>regents-ai/siwa-server</span>
                </a>
              </li>
              <li
                id="account-control"
                class="subbar__account-item"
                data-account-wallet={@account_control.wallet}
              >
                <button
                  :if={@account_control.kind == :sign_in}
                  id="siwa-account-login"
                  type="button"
                  class="subbar__account"
                  data-account-target="sign-in"
                >
                  Account Login
                </button>
                <a
                  :if={@account_control.kind == :signed_in}
                  id="siwa-account-console"
                  href="/siwa/console"
                  class="subbar__account subbar__account--signed-in"
                  data-account-target="profile"
                >
                  <bdi>{@account_control.label}</bdi>
                </a>
                <p
                  id="account-auth-status"
                  class="account-auth-status"
                  role="status"
                  aria-live="polite"
                  aria-atomic="true"
                  phx-update="ignore"
                  hidden
                >
                </p>
              </li>
            </ul>
          </div>
        </nav>

        <div class="frame">
          <section class="phero section" aria-labelledby="siwa-title">
            <Marketing.motif product="siwa" id_prefix="hero-motif" />
            <div class="phero__words">
              <a
                id="siwa-github-link"
                class="phero__announcement"
                href={@github_url}
                target="_blank"
                rel="noopener noreferrer"
              >
                <span class="phero__announcement-badge">
                  Open Source · MIT<span class="visually-hidden">:</span>
                </span>
                <span class="phero__announcement-text">
                  github.com/regents-ai/siwa-server
                </span>
                <span class="phero__announcement-arrow" aria-hidden="true">↗</span>
              </a>
              <h1 class="phero__title" id="siwa-title">
                Verify AI agent requests.
              </h1>
              <p class="phero__lead">
                With Sign-in with Agent (SIWA), your website, API or MCP server can recognize
                returning agents without issuing each one an API key. Keep one verifier key
                on your server and decide what each agent can do.
              </p>

              <article
                id="siwa-hero-card"
                class="pilot-card"
                aria-labelledby="siwa-hero-card-heading"
              >
                <div class="pilot-card__head">
                  <h2 id="siwa-hero-card-heading" class="pilot-card__title">
                    How hosted verification works
                  </h2>
                  <span class="pilot-card__status">Optional hybrid signing</span>
                </div>
                <dl class="pilot-card__terms">
                  <div>
                    <dt>Per-request signatures</dt>
                    <dd>
                      SIWA checks the destination, method, path, query and body digest, then
                      rejects attempts to reuse the same signed request.
                    </dd>
                  </div>
                  <div>
                    <dt>Identity evidence &amp; site policies</dt>
                    <dd>
                      A Hello Card shows an agent is paired with a Regents account. Optional
                      registry and World AgentBook signals can inform your access rules.
                      Your app still needs permission for the action.
                    </dd>
                  </div>
                  <div>
                    <dt>Predictable metered pricing</dt>
                    <dd>
                      Practice on <code>localhost</code> for free. With a card on file, production
                      includes 500 unique active agents per company each month. Each additional
                      agent costs $0.049.
                    </dd>
                  </div>
                </dl>
                <div class="actions">
                  <Marketing.cta_button label="Open SIWA Console" href="/siwa/console" brand />
                  <a
                    class="btn btn--secondary"
                    href="https://demo.regents.sh"
                    target="_blank"
                    rel="noopener noreferrer"
                  >
                    Try Live Demo<span class="visually-hidden">, opens in a new tab</span>
                    <svg class="btn__out" viewBox="0 0 16 16" aria-hidden="true">
                      <path d="M5 11 11 5" />
                      <path d="M6.5 5H11v4.5" />
                    </svg>
                  </a>
                  <a
                    class="btn btn--secondary"
                    href="https://siwa.regents.sh/websites.md"
                    target="_blank"
                    rel="noopener noreferrer"
                  >
                    Website Guide<span class="visually-hidden">, opens in a new tab</span>
                    <svg class="btn__out" viewBox="0 0 16 16" aria-hidden="true">
                      <path d="M5 11 11 5" />
                      <path d="M6.5 5H11v4.5" />
                    </svg>
                  </a>
                </div>
                <p class="pilot-card__note">
                  <a class="go" href="#pricing">
                    See pricing &amp; spend cap
                    <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                  </a>
                  &nbsp;·&nbsp;
                  <a class="go" href="/siwa/security">
                    Security &amp; trust model
                    <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                  </a>
                  &nbsp;·&nbsp;
                  <a class="go" href="/siwa/pq">
                    SIWA v3 PQ spec
                    <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                  </a>
                </p>
              </article>
            </div>
          </section>

          <section class="section" id="siwa-paths" aria-labelledby="siwa-paths-title">
            <div class="shead">
              <h2 class="shead__title" id="siwa-paths-title">Two sides of the same identity</h2>
              <p class="shead__lede">
                Cloak helps people give their agents identities they control. SIWA helps websites
                and APIs verify the requests those agents sign.
              </p>
            </div>
            <div class="siwa-pricing__grid">
              <article class="siwa-tier" aria-labelledby="path-cloak-title">
                <div class="siwa-tier__head">
                  <h3 class="siwa-tier__name" id="path-cloak-title">
                    Manage your agents with Cloak
                  </h3>
                  <span class="chip">For agent owners</span>
                </div>
                <p class="siwa-tier__desc">
                  Give your agents access you control. Create dedicated SIWA signing identities on
                  your Mac, pair them with your Regents account, approve scoped service actions,
                  and pause or revoke signing from your desktop.
                </p>
                <ul class="siwa-tier__list">
                  <li>
                    Dedicated local SIWA keys sealed in Cloak — never shared as raw private keys
                  </li>
                  <li>Scoped, typed service grants with explicit approval and visible refusals</li>
                  <li>
                    Clear custody labels separating local keys, external signers, and hosted keys
                  </li>
                </ul>
                <div class="siwa-tier__actions">
                  <a class="btn btn--secondary" href="/cloak">
                    Manage your agents with Cloak
                    <svg class="btn__arrow" viewBox="0 0 16 16" aria-hidden="true">
                      <path class="btn__shaft" d="M3 8h10" />
                      <path class="btn__head" d="m7 4 4 4-4 4" />
                    </svg>
                  </a>
                </div>
              </article>

              <article
                class="siwa-tier siwa-tier--featured"
                aria-labelledby="path-developer-title"
              >
                <div class="siwa-tier__head">
                  <h3 class="siwa-tier__name" id="path-developer-title">
                    Add SIWA to your website or API
                  </h3>
                  <span class="chip chip--on">For developers</span>
                </div>
                <p class="siwa-tier__desc">
                  Verify agent-signed HTTP requests on your service. Authenticate callers with
                  their own cryptographic signing keys, then apply your own application
                  permissions and quotas.
                </p>
                <ul class="siwa-tier__list">
                  <li>
                    Node and Python helpers verify each request through SIWA.
                  </li>
                  <li>
                    Manage site keys, usage and spending in the Console.
                  </li>
                  <li>
                    Set a $0 spend cap to stay within the free allowance.
                  </li>
                </ul>
                <div class="siwa-tier__actions">
                  <Marketing.cta_button label="Open SIWA Console" href="/siwa/console" brand />
                  <a class="btn btn--secondary" href="#quickstart">See Quickstart</a>
                </div>
              </article>
            </div>
          </section>

          <SiwaJourney.story />

          <section class="section" id="quickstart" aria-labelledby="quickstart-title">
            <div class="shead">
              <h2 class="shead__title" id="quickstart-title">Verify a signed request</h2>
              <p class="shead__lede">
                Create a practice site in the <a href="/siwa/console">Console</a>. Follow the
                <a href="https://siwa.regents.sh/websites.md">practice guide</a>
                to start the Node or Python server. Keep the site key on your server.
                New agent owners can start with the <a href="https://siwa.regents.sh/skill.md">agent guide</a>.
              </p>
            </div>
            <div class="siwa-quickstart">
              <div class="siwa-codecard">
                <div class="siwa-codecard__head">
                  <span class="siwa-codecard__title">Your server · siwa-site.mjs</span>
                  <button class="copy" type="button" data-copy-from="siwa-node-snippet">
                    <svg class="icon" aria-hidden="true"><use href="#icon-copy" /></svg>
                    <span class="copy__words">
                      <span class="copy__idle">Copy</span>
                      <span class="copy__done">Copied</span>
                      <span class="copy__selected">Selected</span>
                      <span class="copy__failed">Couldn't copy</span>
                    </span>
                  </button>
                </div>
                <pre class="siwa-codecard__pre"><code id="siwa-node-snippet">{@node_snippet}</code></pre>
              </div>
              <div class="siwa-codecard">
                <div class="siwa-codecard__head">
                  <span class="siwa-codecard__title">Python agent</span>
                  <button class="copy" type="button" data-copy-from="siwa-agent-snippet">
                    <svg class="icon" aria-hidden="true"><use href="#icon-copy" /></svg>
                    <span class="copy__words">
                      <span class="copy__idle">Copy</span>
                      <span class="copy__done">Copied</span>
                      <span class="copy__selected">Selected</span>
                      <span class="copy__failed">Couldn't copy</span>
                    </span>
                  </button>
                </div>
                <pre class="siwa-codecard__pre"><code id="siwa-agent-snippet">{@agent_snippet}</code></pre>
              </div>
            </div>
            <div class="after">
              <div class="shead__links">
                <a
                  class="go"
                  href="https://siwa.regents.sh/websites.md"
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  Full website integration guide<span class="visually-hidden">, opens in a new tab</span>
                  <svg class="icon" aria-hidden="true"><use href="#icon-arrow" /></svg>
                </a>
                <a
                  class="go"
                  href="https://siwa.regents.sh/skill.md"
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  Agent skill.md<span class="visually-hidden">, opens in a new tab</span>
                  <svg class="icon" aria-hidden="true"><use href="#icon-arrow" /></svg>
                </a>
                <a class="go" href={@github_url <> "/tree/main/sdk/siwa-verify"}>
                  Optional Node verifier (source only)
                  <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                </a>
                <a class="go" href="/siwa/security">
                  Security &amp; trust boundaries
                  <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                </a>
                <a class="go" href="/siwa/pq">
                  SIWA v3 post-quantum spec
                  <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                </a>
                <a class="go" href="/docs/pairing">
                  Regents account pairing guide
                  <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                </a>
              </div>
            </div>
          </section>

          <section class="section siwa-pricing" id="pricing" aria-labelledby="pricing-title">
            <div class="shead">
              <h2 class="shead__title" id="pricing-title">Pricing</h2>
              <p class="shead__lede">
                Pay for unique active agents above 500 per company each month. There is no
                per-request fee. Default checks per minute are limited to 6,000 per site,
                3,000 per server IP address and 600 per agent.
              </p>
            </div>

            <div class="siwa-pricing__grid">
              <article class="siwa-tier" aria-labelledby="tier-practice-title">
                <div class="siwa-tier__head">
                  <h3 class="siwa-tier__name" id="tier-practice-title">Practice</h3>
                  <span class="chip">localhost</span>
                </div>
                <p class="siwa-tier__figure">
                  <span class="siwa-tier__price">$0</span>
                  <span class="siwa-tier__unit">always free · no card needed</span>
                </p>
                <p class="siwa-tier__desc">
                  Build and test SIWA locally against the live verification broker before going to
                  production.
                </p>
                <ul class="siwa-tier__list">
                  <li>Unlimited sandbox sites on <code>http://localhost:&lt;port&gt;</code></li>
                  <li>Instant test server keys (<code>siwa_sk_test_…</code>)</li>
                  <li>No domain proof file and no payment method required</li>
                  <li>Full RFC 9421, SIWA v3 ML-DSA-65, Hello Cards, and AgentBook signals</li>
                </ul>
                <div class="siwa-tier__actions">
                  <a class="btn btn--secondary" href="/siwa/sites">
                    Create a practice site
                    <svg class="btn__arrow" viewBox="0 0 16 16" aria-hidden="true">
                      <path class="btn__shaft" d="M3 8h10" />
                      <path class="btn__head" d="m7 4 4 4-4 4" />
                    </svg>
                  </a>
                </div>
              </article>

              <article
                class="siwa-tier siwa-tier--featured"
                aria-labelledby="tier-production-title"
              >
                <div class="siwa-tier__head">
                  <h3 class="siwa-tier__name" id="tier-production-title">Core Production</h3>
                  <span class="chip chip--on">500 free / mo</span>
                </div>
                <p class="siwa-tier__figure">
                  <span class="siwa-tier__price">$0</span>
                  <span class="siwa-tier__unit">up to 500 active agents · then $0.049 / agent</span>
                </p>
                <p class="siwa-tier__desc">
                  Verified <code>https://</code> sites with a card on file via Stripe. Set a $0.00
                  hard spend cap to stay strictly within the 500-agent free tier.
                </p>
                <ul class="siwa-tier__list">
                  <li>First 500 unique active agents per company per month included free ($0)</li>
                  <li>$0.049 per unique active agent per month past 500 (billed in arrears)</li>
                  <li>Every agent counts at most once per month across all your production sites</li>
                  <li>
                    Optional hard spend cap starting at $0.00 — already-counted agents keep signing in
                  </li>
                  <li>
                    Add a new domain while verified domains keep serving requests.
                  </li>
                </ul>
                <div class="siwa-tier__actions">
                  <Marketing.cta_button label="Start in SIWA Console" href="/siwa/console" brand />
                  <a class="btn btn--secondary" href="/siwa/billing">Manage Billing</a>
                </div>
              </article>
            </div>

            <div class="siwa-pricing__grid" aria-label="Trust Signals and Enterprise tiers">
              <article class="siwa-tier" aria-labelledby="tier-trust-title">
                <div class="siwa-tier__head">
                  <h3 class="siwa-tier__name" id="tier-trust-title">Trust Signals &amp; Policy</h3>
                  <span class="chip">Add-on · Early Access</span>
                </div>
                <p class="siwa-tier__figure">
                  <span class="siwa-tier__price">Separate SKU</span>
                  <span class="siwa-tier__unit">included during early access</span>
                </p>
                <p class="siwa-tier__desc">
                  Server-enforced trust gates and abuse controls layered above Core Identity — priced
                  separately from base active-agent verification as you scale.
                </p>
                <ul class="siwa-tier__list">
                  <li>
                    Per-site policy gates: require SIWA v3 <code>ML-DSA-65</code>, World AgentBook
                    anonymous human-grouping signal, or Base ERC-8004 listing
                  </li>
                  <li>Per-site agent subject and World AgentBook <code>humanId</code> denylists</li>
                  <li>7-day Live Request Inspector with 1-click blocking from Console</li>
                  <li>
                    Refused requests are blocked immediately (<code>403</code>) before replay or billing counts
                  </li>
                </ul>
                <div class="siwa-tier__actions">
                  <a class="btn btn--secondary" href="/siwa/sites">Configure site policies</a>
                  <a class="go" href="/siwa/security">
                    Trust model <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                  </a>
                </div>
              </article>

              <article class="siwa-tier" aria-labelledby="tier-enterprise-title">
                <div class="siwa-tier__head">
                  <h3 class="siwa-tier__name" id="tier-enterprise-title">Enterprise Control Plane</h3>
                  <span class="chip">Custom · SLA</span>
                </div>
                <p class="siwa-tier__figure">
                  <span class="siwa-tier__price">Custom</span>
                  <span class="siwa-tier__unit">annual · dedicated or self-hosted</span>
                </p>
                <p class="siwa-tier__desc">
                  For teams requiring contractual uptime commitments, multi-region verifier capacity,
                  or supported self-hosting of MIT <code>siwa-server</code>.
                </p>
                <ul class="siwa-tier__list">
                  <li>Dedicated or multi-region verifiers with custom throughput ceilings</li>
                  <li>Contractual uptime SLA, incident response, and security review support</li>
                  <li>Team RBAC, SIEM / audit-log export, and custom data-retention windows</li>
                  <li>Architecture and upgrade support for VPC / on-prem MIT self-hosting</li>
                </ul>
                <div class="siwa-tier__actions">
                  <a
                    class="btn btn--secondary"
                    href="mailto:build@regents.sh?subject=SIWA%20Enterprise"
                  >
                    Contact build@regents.sh
                  </a>
                </div>
              </article>
            </div>

            <div class="siwa-examples">
              <div class="siwa-examples__head">
                <h3 class="siwa-examples__title">Core Identity monthly bill examples</h3>
                <p class="siwa-examples__note">
                  Before tax · counted once per unique active agent signing key per company per period.
                </p>
              </div>
              <div class="siwa-table-wrap">
                <table class="siwa-table">
                  <thead>
                    <tr>
                      <th scope="col">Monthly active agents</th>
                      <th scope="col">Billable agents</th>
                      <th scope="col">Monthly total</th>
                      <th scope="col">Calculation</th>
                    </tr>
                  </thead>
                  <tbody>
                    <tr :for={row <- @cost_examples}>
                      <td class="siwa-table__num">{row.agents}</td>
                      <td class="siwa-table__num">{row.billable}</td>
                      <td class="siwa-table__num"><strong>{row.monthly}</strong></td>
                      <td>{row.note}</td>
                    </tr>
                  </tbody>
                </table>
              </div>
            </div>
          </section>

          <section class="section" id="faq" aria-labelledby="faq-title">
            <div class="shead">
              <h2 class="shead__title" id="faq-title">FAQ &amp; Service Terms</h2>
              <p class="shead__lede">
                Clear boundaries on availability, rate limits, billing, post-quantum security, and
                self-hosting.
              </p>
            </div>

            <div class="siwa-faq">
              <details :for={faq <- @faqs} id={"siwa-faq-#{faq.id}"} class="siwa-faq__item">
                <summary class="siwa-faq__q">
                  <span>{faq.q}</span>
                  <svg class="siwa-faq__icon" aria-hidden="true"><use href="#icon-plus" /></svg>
                </summary>
                <div class="siwa-faq__a">
                  <p :for={paragraph <- faq.paragraphs}>
                    <%= for segment <- inline_code_segments(paragraph) do %>
                      <%= case segment do %>
                        <% {:code, text} -> %>
                          <code>{text}</code>
                        <% {:text, text} -> %>
                          {text}
                      <% end %>
                    <% end %>
                  </p>
                </div>
              </details>

              <div class="siwa-faq__sla-bar">
                <p>
                  Hosted SIWA verification is governed by the Regents Labs
                  <a href="/terms">Terms of Use</a>
                  and <a href="/privacy">Privacy Policy</a>.
                  Questions or custom volume inquiries: <a href="mailto:build@regents.sh">build@regents.sh</a>.
                </p>
                <a class="go" href="/status">
                  Live system status
                  <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                </a>
              </div>
            </div>
          </section>

          <section class="section" id="family" aria-labelledby="family-title">
            <h2 class="shead__title" id="family-title">From Regents Labs</h2>
            <.family_plates />
            <div class="shead__links family-links">
              <a
                class="go"
                href={@github_url}
                target="_blank"
                rel="noopener noreferrer"
              >
                siwa-server on GitHub<span class="visually-hidden">, opens in a new tab</span>
                <svg class="icon" aria-hidden="true"><use href="#icon-arrow" /></svg>
              </a>
              <a class="go" href="/siwa/console">
                Open SIWA Console <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
              </a>
            </div>
          </section>

          <Marketing.footer current="siwa" huge="SIWA" />
        </div>
      </main>
      <div class="visually-hidden" id="announce" role="status"></div>
    </div>
    """
  end

  defp family_plates(assigns) do
    items = [
      %{id: "cloak", name: "Cloak", href: "/cloak", mark: "#mark-crown"},
      %{id: "techtree", name: "Techtree", href: "/techtree", mark: "#mark-crown"},
      %{id: "keyfleet", name: "Keyfleet", href: "/keyfleet", mark: "#mark-crown"},
      %{id: "patchbay", name: "Patchbay", href: "/patchbay", mark: "#mark-crown"}
    ]

    assigns = assign(assigns, items: items)

    ~H"""
    <ul class="plates plates--four family-plates">
      <li :for={item <- @items} class="card-slot">
        <a class="plate" href={item.href}>
          <span class="tile" data-id={item.id} aria-hidden="true">
            <svg><use href={item.mark} /></svg>
          </span>
          <span class="plate__name">{item.name}</span>
          <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
        </a>
      </li>
    </ul>
    """
  end

  defp inline_code_segments(paragraph) when is_binary(paragraph) do
    Regex.split(~r/`([^`]+)`/, paragraph, include_captures: true, trim: true)
    |> Enum.map(fn
      <<"`", rest::binary>> ->
        if String.ends_with?(rest, "`") and byte_size(rest) > 1 do
          {:code, binary_part(rest, 0, byte_size(rest) - 1)}
        else
          {:text, "`" <> rest}
        end

      text ->
        {:text, text}
    end)
  end
end
