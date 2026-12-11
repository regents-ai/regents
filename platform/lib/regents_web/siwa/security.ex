defmodule RegentsWeb.Siwa.Security do
  @moduledoc """
  Dedicated `/siwa/security` trust-boundary and security model page (+ `/siwa/security.md`).
  Consolidates what SIWA proves, what it does not prove, request binding, replay and
  backup-restore invariants, key custody, central verifier dependency, data retention,
  and the production-tested client matrix.
  """

  use RegentsWeb, :html

  alias RegentsWeb.Components.Marketing

  @github_url "https://github.com/regents-ai/siwa-server"

  @proves [
    "Key possession: the caller controlled the agent signing key (secp256k1, and FIPS 204 ML-DSA-65 if enrolled) when signing this request.",
    "Exact request binding: the signature covers @method, @path, @authority (your public host), receipt/key metadata, timestamp, and the SHA-256 body digest computed locally by your server.",
    "Single-use replay protection: a verified signature is recorded atomically in PostgreSQL before http-verify answers and cannot pass a second time.",
    "Observed identity evidence: optional signed Hello Cards (paired with a Regents account), Base ERC-8004 registry links, and World AgentBook anonymous human-grouping signals as recorded at check time — never proof of human consent to a specific request."
  ]

  @does_not_prove [
    "Honesty, capability, alignment, or that the caller is an AI rather than a script holding the same signing key.",
    "Application authorization, entitlements, payment ability, or human approval of a specific action — your server decides permissions after checkAgent() succeeds.",
    "Action idempotency: single-use replay stops re-submitting the exact same signed HTTP envelope, but an agent can sign a fresh duplicate write request; use an application-level idempotency key for mutations.",
    "Zero-latency offline verification for writes: mutations and non-leased reads depend on siwa.regents.sh (or your own self-hosted siwa-server)."
  ]

  @client_matrix [
    %{
      mode: "EOA signing key (SIWA v2, secp256k1)",
      support: "Verifier + Node/Python clients",
      status: "Live production-tested",
      notes: "No balance, gas, or onchain registration needed."
    },
    %{
      mode: "Post-quantum hybrid (SIWA v3, EIP-191 + FIPS 204 ML-DSA-65)",
      support: "Verifier + Node/Python/CryptoKit",
      status: "Live production-tested",
      notes: "Monotonic downgrade protection; rotate, revoke, and pq_only upgrade supported."
    },
    %{
      mode: "PQ-only mode (SIWA v3, ML-DSA-65)",
      support: "Verifier + CLI v3",
      status: "Live supported",
      notes: "Irreversible monotonic upgrade from hybrid_both."
    },
    %{
      mode: "Smart wallet (ERC-1271 / ERC-6492)",
      support: "Verifier via Base/Ethereum RPC",
      status: "Verifier-implemented",
      notes: "Supported in http-verify; not yet live-client tested end-to-end."
    }
  ]

  @sections [
    %{
      id: "binding",
      title: "Request binding & body integrity",
      paragraphs: [
        "Every protected request carries RFC 9421 signature headers bound to @method, @path, @authority, receipt, key ID, timestamp, chain ID, optional x-siwa-pq-key-id, and content-digest when a body is present.",
        "Your server never sends request bodies to siwa.regents.sh. Instead, your server computes body_digest (sha-256=:<base64>:) from the exact raw bytes it received and sends only the digest — never copy the agent's Content-Digest header blindly. Both starter helpers (siwa-site.mjs and siwa_site.py) do this automatically."
      ]
    },
    %{
      id: "replay",
      title: "Replay protection & restore quarantine invariant",
      paragraphs: [
        "For keyed production sites, single-use replay consumption (siwa_request_replays, stored strictly as h1: + SHA-256 hash) and monthly active-agent billing counting execute inside one atomic PostgreSQL transaction. A refusal from billing, spend cap, site policy, or agent denylist rolls back replay consumption so the request is never burned.",
        "Operational restore invariant: a database crash never forgets an accepted replay key because Postgres commits to disk before http-verify answers. However, restoring from a point-in-time backup loses replay keys recorded after the snapshot. Before serving traffic from a restored database, operators must wait past SIWA_HTTP_SIGNATURE_TOLERANCE_SECONDS (default 120s) so every previously signed envelope fails timestamp validation instead of replaying."
      ]
    },
    %{
      id: "custody",
      title: "Key custody: protocol vs. reference clients",
      paragraphs: [
        "SIWA as a protocol is custody-agnostic: any signing key (local hardware enclave, KMS, Turnkey, Privy, MPC, or software key) that can sign EIP-191 and optional ML-DSA-65 messages works identically.",
        "Reference client disclosure: on macOS, siwa_agent.py and siwa-agent.mjs support locking the agent signing key behind Touch ID / WebAuthn PRF with a scoped local helper daemon. On Linux and Windows today, the reference client stores locally generated keys in plaintext key.json (mode 0600) unless you plug in an external signer via use-wallet --signer. For production agent fleets, pair SIWA with OS keyring storage or an HSM/KMS signer."
      ]
    },
    %{
      id: "verifier-dependency",
      title: "Central verifier dependency, timeouts & read-only leases",
      paragraphs: [
        "Hosted verification at siwa.regents.sh keeps nonce, receipt, PQ policy, denylist, and replay state in one place. Both starter helpers default to a 10-second safety ceiling; for latency-sensitive production APIs we recommend setting timeoutMs: 2000 (Node) or timeout=2.0 (Python) and failing closed (503 + Retry-After) on timeout.",
        "Cryptographically verified 60s read-only leases: zero-dependency starter helpers (siwa-site.mjs and siwa_site.py) always verify every request through POST /api/shared/siwa/http-verify so a copied receipt without a valid fresh signature can never pass. For high-volume GET/HEAD traffic, use the official @regents-ai/siwa-verify SDK (Node/TS) or Regents.Siwa.LocalReadVerifier (Elixir), which caches a 60-second verifier-signed siwa-read-lease+jws assertion (binding walletAddress, effectivePolicy, pqKeyId, pqPublicKey, and policyVersion), cryptographically verifies every cached read's RFC 9421 secp256k1 + FIPS 204 ML-DSA-65 signature locally with local single-use replay rejection, and syncs denylists and policy changes via GET /api/shared/siwa/lease-state. Writes and smart-wallet signatures always go directly to http-verify.",
        "Zero vendor lock-in: siwa-server is MIT open source. Regulated or latency-critical teams can self-host the entire verifier on their own infrastructure with zero change to agent caller IDs."
      ]
    },
    %{
      id: "policies-origins",
      title: "Per-origin proofs, trust policy gates & denylist",
      paragraphs: [
        "Production sites prove origin ownership by publishing a public token at https://<origin>/.well-known/siwa-site.txt. Origin proofs are tracked per origin: adding a new domain keeps every already-verified origin serving uninterrupted live traffic while the new origin completes verification.",
        "Site owners can enforce per-site Trust Policy gates (require SIWA v3 ML-DSA-65 hybrid, require World AgentBook anonymous human-grouping signal, require active Base ERC-8004 listing) and block individual agent subjects or World AgentBook humanIds directly in the SIWA Console. Blocked or non-compliant requests are refused with 403 before replay consumption or billing counts."
      ]
    },
    %{
      id: "retention",
      title: "Data retained & privacy boundaries",
      paragraphs: [
        "siwa-server stores: customer and site records, SHA-256 hashes of server keys (never plaintext), active monthly agent subjects (chain_id + address) for billing periods, enrolled ML-DSA-65 public keys, hashed single-use replay keys (purged automatically after expiry), stripped verification inspector metadata (method, query-free path, status, latency — purged after 7 days), and rolling 30-day activity plus permanent anonymized daily counts.",
        "siwa-server never stores request bodies, query string parameters, plaintext server keys, or raw unhashed replay paths. Optional World AgentBook humanIds are anonymous World ID nullifier hashes used solely for grouping multiple agent keys behind one human."
      ]
    }
  ]

  attr :account_control, :map, required: true

  def page(assigns) do
    assigns =
      assign(assigns,
        github_url: @github_url,
        proves: @proves,
        does_not_prove: @does_not_prove,
        client_matrix: @client_matrix,
        sections: @sections
      )

    ~H"""
    <div id="marketing-siwa-security" data-marketing-page phx-hook="MarketingPage">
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
            <a class="subbar__name" href="/siwa">
              <span class="tile" data-id="siwa" aria-hidden="true">
                <svg><use href="#mark-crown" /></svg>
              </span>
              SIWA
            </a>
            <ul class="subbar__links">
              <li><a href="/siwa#quickstart">Quickstart</a></li>
              <li><a href="/siwa#pricing">Pricing</a></li>
              <li><a href="/siwa/security" aria-current="page">Security</a></li>
              <li><a href="/siwa/pq">PQ Spec</a></li>
              <li><a href="/siwa/console">Console</a></li>
              <li>
                <a
                  class="siwa-subbar__gh"
                  href={@github_url}
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  <svg class="icon" aria-hidden="true"><use href="#icon-github" /></svg>
                  <span>regents-ai/siwa-server</span>
                </a>
              </li>
            </ul>
          </div>
        </nav>

        <div class="frame">
          <section class="phero section" aria-labelledby="siwa-sec-title">
            <div class="phero__words">
              <p class="siwa-doc-kicker">Trust Boundaries &amp; Threat Model</p>
              <h1 class="phero__title" id="siwa-sec-title">SIWA Security Model</h1>
              <p class="phero__lead">
                Exact boundaries on what SIWA proves, what stays your application's responsibility,
                how replay and key custody work, and what leaves your servers.
              </p>
              <div class="actions">
                <a class="btn btn--secondary" href="/siwa/pq">Read SIWA v3 PQ Spec</a>
                <a class="btn btn--secondary" href="/siwa/console">Open SIWA Console</a>
                <a
                  class="btn btn--secondary"
                  href="/siwa/security.md"
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  View Markdown
                </a>
              </div>
            </div>
          </section>

          <section class="section" aria-labelledby="siwa-boundaries-title">
            <div class="shead">
              <h2 class="shead__title" id="siwa-boundaries-title">
                What SIWA proves — and what it does not
              </h2>
            </div>
            <div class="siwa-pricing__grid">
              <article class="siwa-tier">
                <div class="siwa-tier__head">
                  <h3 class="siwa-tier__name">What a 200 verification proves</h3>
                  <span class="chip chip--on">Cryptographic evidence</span>
                </div>
                <ul class="siwa-tier__list">
                  <li :for={item <- @proves}>{item}</li>
                </ul>
              </article>
              <article class="siwa-tier">
                <div class="siwa-tier__head">
                  <h3 class="siwa-tier__name">What SIWA does not prove</h3>
                  <span class="chip">Your app decides</span>
                </div>
                <ul class="siwa-tier__list">
                  <li :for={item <- @does_not_prove}>{item}</li>
                </ul>
              </article>
            </div>
          </section>

          <section
            :for={sec <- @sections}
            id={sec.id}
            class="section siwa-doc-section"
            aria-labelledby={"sec-#{sec.id}"}
          >
            <div class="shead">
              <h2 class="shead__title" id={"sec-#{sec.id}"}>{sec.title}</h2>
            </div>
            <div class="siwa-doc-prose">
              <p :for={p <- sec.paragraphs}>{p}</p>
            </div>
          </section>

          <section class="section" id="client-matrix" aria-labelledby="client-matrix-title">
            <div class="shead">
              <h2 class="shead__title" id="client-matrix-title">Production-tested client matrix</h2>
              <p class="shead__lede">
                Exact status of each cryptographic mode supported by <code>siwa.regents.sh</code>.
              </p>
            </div>
            <div class="siwa-examples">
              <div class="siwa-table-wrap">
                <table class="siwa-table">
                  <thead>
                    <tr>
                      <th scope="col">Authentication mode</th>
                      <th scope="col">Coverage</th>
                      <th scope="col">Status</th>
                      <th scope="col">Notes</th>
                    </tr>
                  </thead>
                  <tbody>
                    <tr :for={row <- @client_matrix}>
                      <td><strong>{row.mode}</strong></td>
                      <td>{row.support}</td>
                      <td class="siwa-table__num">{row.status}</td>
                      <td>{row.notes}</td>
                    </tr>
                  </tbody>
                </table>
              </div>
            </div>
          </section>

          <Marketing.footer current="siwa" huge="SIWA" />
        </div>
      </main>
    </div>
    """
  end

  @doc "Markdown mirror served at `/siwa/security.md`."
  def markdown do
    proves_md = Enum.map_join(@proves, "\n", &"- #{&1}")
    not_md = Enum.map_join(@does_not_prove, "\n", &"- #{&1}")

    sections_md =
      Enum.map_join(@sections, "\n\n", fn sec ->
        "## #{sec.title}\n\n" <> Enum.join(sec.paragraphs, "\n\n")
      end)

    matrix_md =
      Enum.map_join(@client_matrix, "\n", fn row ->
        "| #{row.mode} | #{row.support} | #{row.status} | #{row.notes} |"
      end)

    """
    # SIWA Security Model & Trust Boundaries

    Canonical trust boundaries for Sign-in with Agent (SIWA) hosted at `https://siwa.regents.sh` and open-sourced at `#{@github_url}`.

    ## What a 200 verification proves

    #{proves_md}

    ## What SIWA does not prove

    #{not_md}

    #{sections_md}

    ## Production-tested client matrix

    | Authentication mode | Coverage | Status | Notes |
    | --- | --- | --- | --- |
    #{matrix_md}
    """
  end
end
