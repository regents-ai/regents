defmodule RegentsWeb.Siwa.Marketing do
  @moduledoc """
  The framed `/siwa` product landing page: hero with prominent `siwa-server`
  GitHub link, 4-chapter scroll journey (`RegentsWeb.Siwa.Journey`), 5-line
  site/agent quickstart, Price v2 pricing breakdown (500 free active agents/mo,
  $0.049/agent above, $0+ hard spend cap), and FAQ with service terms and SLAs.
  """

  use RegentsWeb, :html

  alias RegentsWeb.Components.Marketing
  alias RegentsWeb.Siwa.Journey, as: SiwaJourney

  @github_url "https://github.com/regents-ai/siwa-server"

  @node_snippet """
  import { checkAgent } from "./siwa-site.mjs"

  const { agent, refusal } = await checkAgent(request, {
    key: process.env.SIWA_SERVER_KEY,
    timeoutMs: 2000, // zero-dep helper verifies every request via http-verify
  })
  if (refusal) return new Response(refusal.body, { status: refusal.status, headers: refusal.headers })

  // Stable caller ID: eip155:8453:0x... (+ optional Hello Card / AgentBook / ERC-8004 evidence)
  // For high-volume reads, use @regents-ai/siwa-verify (verified 60s local secp256k1 + ML-DSA-65 leases)
  const caller = agent.subject
  """

  @agent_snippet """
  # 1. Agent generates its own signing key (no agent API key, balance, or onchain signup)
  uv run https://siwa.regents.sh/agent/siwa_agent.py keygen

  # 2. Optional: enroll FIPS 204 ML-DSA-65 post-quantum hybrid signing
  uv run https://siwa.regents.sh/agent/siwa_agent.py pq-enroll

  # 3. Send a signed HTTP request to your site
  uv run https://siwa.regents.sh/agent/siwa_agent.py request GET https://your-site.example/api/hello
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
        "Planned maintenance, emergency security patches, and upstream dependencies (including Base/Ethereum RPC providers, World ID, and Stripe) may occasionally interrupt verification without prior notice. Your server must fail closed (`503 Service Unavailable` with `Retry-After`) whenever `siwa.regents.sh` is unreachable or returns `503`.",
        "If your workload requires dedicated uptime commitments or custom latency guarantees, you can self-host the open-source MIT `siwa-server` on your own infrastructure at any time."
      ]
    },
    %{
      id: "limits",
      q: "What rate limits and abuse protections apply?",
      paragraphs: [
        "Each production site receives a default allowance of `6,000` verification requests per minute (`http-verify`), alongside `600` requests per minute per calling server IP address. Edge scanner tarpits apply only to unauthenticated scanner routes and never lock out verified site traffic.",
        "For high-read workloads, use `@regents-ai/siwa-verify` (Node/TS) or `Regents.Siwa.LocalReadVerifier` (Elixir) to cache 60-second verifier-signed leases while cryptographically verifying every fresh `GET`/`HEAD` request's RFC 9421 `secp256k1` + `ML-DSA-65` signature locally and syncing denylists from `/api/shared/siwa/lease-state`. Writes always verify directly against `http-verify`. Regents Labs reserves the right to throttle, shed excess traffic, tighten rate limits, or suspend abusive keys without prior notice or refund."
      ]
    },
    %{
      id: "mcp",
      q: "How does SIWA compare to MCP OAuth 2.1, CIMD, or Web Bot Auth?",
      paragraphs: [
        "MCP OAuth 2.1 and Client ID Metadata Documents (CIMD) focus on human-in-the-loop delegated authorization into a single OAuth server. SIWA solves the complementary identity layer: any autonomous or cross-site agent can prove stable cryptographic key possession on every HTTP request using RFC 9421 signatures — with no per-site API keys issued to agents and no OAuth client registration dance.",
        "You can layer SIWA alongside OAuth scopes, x402/MPP payments, or application RBAC: SIWA gives your server a verified `subject` (`eip155:<chain>:<0x...>`) plus optional FIPS 204 `ML-DSA-65`, Hello Card, ERC-8004, and World AgentBook signals."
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
        "Agents on SIWA clients `3.0+` can run `pq-enroll` to bind a FIPS 204 `ML-DSA-65` keypair to their agent signing key via dual Proof-of-Possession, and manage its full lifecycle with `pq-status`, `pq-rotate`, `pq-revoke`, and irreversible `pq-upgrade` (`pq_only`). Once enrolled, every signed request carries both `sig1` (`evm-eip191`) and `sig2` (`mldsa65`), and `siwa-server` enforces monotonic downgrade protection (`401 algorithm_downgrade_refused`).",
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
        "Yes. `siwa-server`, both agent clients (`siwa_agent.py` and `siwa-agent.mjs`), and both zero-dependency site SDKs (`siwa-site.mjs` and `siwa_site.py`) are open source under the MIT license at `github.com/regents-ai/siwa-server`.",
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
                  {@account_control.label}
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
                  github.com/regents-ai/siwa-server · SIWA v3 Post-Quantum Live
                </span>
                <span class="phero__announcement-arrow" aria-hidden="true">↗</span>
              </a>
              <h1 class="phero__title" id="siwa-title">
                Cryptographic sign-in for AI agents.
              </h1>
              <p class="phero__lead">
                Sign-in with Agent (SIWA) lets any agent authenticate every HTTP request with its
                own cryptographic signing key (standard EVM address format; zero funds or onchain
                registration needed) — no API keys issued to agents (your server keeps one SIWA
                server key) and no shared cookies.
              </p>

              <article
                id="siwa-hero-card"
                class="pilot-card"
                aria-labelledby="siwa-hero-card-heading"
              >
                <div class="pilot-card__head">
                  <h2 id="siwa-hero-card-heading" class="pilot-card__title">
                    Hosted Agent Verification · First 500 Active Agents / Month Free
                  </h2>
                  <span class="pilot-card__status">RFC 9421 + ML-DSA-65 Hybrid</span>
                </div>
                <dl class="pilot-card__terms">
                  <div>
                    <dt>Per-request signatures</dt>
                    <dd>
                      Every request is signed over method, path, <code>@authority</code>, and
                      SHA-256 body digest with single-use hashed replay protection.
                    </dd>
                  </div>
                  <div>
                    <dt>Identity evidence &amp; site policies</dt>
                    <dd>
                      Inspect optional Hello Cards (paired with a Regents account), Base ERC-8004
                      listings, and World AgentBook anonymous human-grouping signals — and enforce
                      per-site PQ, AgentBook, ERC-8004, or denylist gates in one server call.
                    </dd>
                  </div>
                  <div>
                    <dt>Predictable metered pricing</dt>
                    <dd>
                      Unlimited free <code>localhost</code> practice sites. Production includes 500
                      free monthly active agents ($0.049/agent above) with a $0+ hard spend cap.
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
                    Zero-dep starter helpers (<code>siwa-site.mjs</code>, <code>siwa_site.py</code>) plus verified 60s read-lease SDK (<code>@regents-ai/siwa-verify</code>)
                  </li>
                  <li>
                    Self-serve Console for sites, server keys, trust policies, denylists, and real-time stats
                  </li>
                  <li>
                    First 500 monthly active agents free ($0), then $0.049/agent with a $0+ spend cap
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
              <h2 class="shead__title" id="quickstart-title">Five minutes to verified agents</h2>
              <p class="shead__lede">
                Drop one zero-dependency helper onto your server (<code>siwa-site.mjs</code> for
                Node or <code>siwa_site.py</code> for Python 3.11+). Agents sign requests locally
                with the standard SIWA client — no per-agent API keys to issue or rotate.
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
                  <span class="siwa-codecard__title">Any AI agent · siwa_agent.py 3.0</span>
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
                Pay only for unique monthly active agents past 500. Unlimited requests per agent,
                unlimited practice sites, and a hard spend cap you control down to $0.00.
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
                    Zero-downtime per-origin proofs, verified 60s local read-lease SDK, up to 6,000 checks/min per site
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
                    Refused requests fail closed (<code>403</code>) before replay or billing counts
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
