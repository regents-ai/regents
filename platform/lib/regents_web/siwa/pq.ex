defmodule RegentsWeb.Siwa.Pq do
  @moduledoc """
  Canonical `/siwa/pq` Post-Quantum Specification page (+ `/siwa/pq.md`).
  Documents SIWA v3 FIPS 204 ML-DSA-65 enrollment, hybrid RFC 9421 signing,
  monotonic policy lattice, zero-downtime key rotation, downgrade-safe
  revocation, PQ-compatible read leases, and deterministic test vectors.
  """

  use RegentsWeb, :html

  alias RegentsWeb.Components.Marketing

  @github_url "https://github.com/regents-ai/siwa-server"

  @primitives [
    %{
      prop: "Algorithm",
      v2: "secp256k1 (evm-eip191 / ERC-1271)",
      v3: "FIPS 204 ML-DSA-65 (pure mode, empty ctx)"
    },
    %{
      prop: "Seed / Private key",
      v2: "32-byte secp256k1 key",
      v3: "32-byte seed -> 4,032-byte expanded secret key"
    },
    %{
      prop: "Public key",
      v2: "20-byte EVM address (0x...)",
      v3: "1,952-byte raw ML-DSA-65 public key"
    },
    %{
      prop: "Signature size",
      v2: "65 bytes (r || s || v)",
      v3: "3,309 bytes raw ML-DSA-65 signature"
    },
    %{
      prop: "Key identifier",
      v2: "eip155:<chain_id>:<0xlower>",
      v3: "mldsa65:<sha256_hex(1952B_pubkey)>"
    },
    %{prop: "HTTP header / label", v2: "x-key-id / sig1", v3: "x-siwa-pq-key-id / sig2"}
  ]

  @lifecycle [
    %{
      op: "Inspect status",
      route: "GET /api/shared/siwa/pq/status",
      cli: "pq-status",
      invariant:
        "Returns server-side effectivePolicy, active pqKeyId records, and revokedCount so local clients never drift."
    },
    %{
      op: "Dual-PoP enrollment",
      route: "POST /pq/enroll-challenge -> /pq/enroll",
      cli: "pq-enroll",
      invariant:
        "Requires both classical wallet signature and ML-DSA-65 signature over \"siwa-v3-enroll\\n\" + message. Ratchets policy to hybrid_both."
    },
    %{
      op: "Zero-downtime rotation",
      route: "POST /pq/rotate-challenge -> /pq/rotate",
      cli: "pq-rotate [--keep-previous]",
      invariant:
        "Requires ML-DSA-65 signatures from BOTH current and new keys (+ ECC in hybrid_both). Inherits high-water policy & alg_version."
    },
    %{
      op: "Downgrade-safe revocation",
      route: "POST /pq/revoke-challenge -> /pq/revoke",
      cli: "pq-revoke --pq-key-id ID",
      invariant:
        "Authorized by a different surviving active PQ key. Refuses to revoke the last active PQ key (409 pq_last_credential_cannot_revoke)."
    },
    %{
      op: "Monotonic policy upgrade",
      route: "POST /pq/policy-challenge -> /pq/policy",
      cli: "pq-upgrade",
      invariant:
        "Ratchets hybrid_both -> pq_only across all active keys after dual PoP. Any downgrade attempt returns 409 algorithm_downgrade_refused."
    }
  ]

  @cli_snippet """
  # Enroll a local FIPS 204 ML-DSA-65 keypair (hybrid_both)
  uv run https://siwa.regents.sh/agent/siwa_agent.py pq-enroll

  # Inspect server-side policy & active keys
  uv run https://siwa.regents.sh/agent/siwa_agent.py pq-status

  # Rotate to a fresh ML-DSA-65 key (use --keep-previous for overlap)
  uv run https://siwa.regents.sh/agent/siwa_agent.py pq-rotate

  # Revoke an older key once the replacement is active
  uv run https://siwa.regents.sh/agent/siwa_agent.py pq-revoke --pq-key-id mldsa65:...

  # Monotonically lock account to ML-DSA-65 only (pq_only)
  uv run https://siwa.regents.sh/agent/siwa_agent.py pq-upgrade
  """

  @vectors_snippet """
  # 1. Deterministic ML-DSA-65 Seed -> Key ID (FIPS 204 KeyGen_internal)
  seed_hex         = 000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f
  pkcs8_seed_der   = 3034020100300b060960864801650304031204228020 || seed_32B
  public_key_bytes = 1952
  pq_key_id        = "mldsa65:" || lowercase_hex(SHA-256(public_key_1952B))

  # 2. Domain-Separated Lifecycle Signing Prefixes (exact UTF-8 concatenation)
  enroll:         "siwa-v3-enroll\\n"         || canonical_message
  rotate_new:     "siwa-v3-rotate-new\\n"     || canonical_message
  rotate_current: "siwa-v3-rotate-current\\n" || canonical_message
  revoke:         "siwa-v3-revoke\\n"         || canonical_message
  policy_upgrade: "siwa-v3-policy\\n"         || canonical_message

  # 3. Covered HTTP Components (RFC 9421 sig2, pure ML-DSA-65, empty ctx)
  ("@method" "@path" "@authority" "x-siwa-receipt" "x-key-id"
   "x-timestamp" "x-agent-wallet-address" "x-agent-chain-id"
   "x-siwa-pq-key-id" ["content-digest"])
  """

  attr :account_control, :map, required: true

  def page(assigns) do
    assigns =
      assign(assigns,
        github_url: @github_url,
        primitives: @primitives,
        lifecycle: @lifecycle,
        cli_snippet: String.trim(@cli_snippet),
        vectors_snippet: String.trim(@vectors_snippet)
      )

    ~H"""
    <div id="marketing-siwa-pq" data-marketing-page phx-hook="MarketingPage">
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
              <li><a href="/siwa/security">Security</a></li>
              <li><a href="/siwa/pq" aria-current="page">PQ Spec</a></li>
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
          <section class="phero section" aria-labelledby="siwa-pq-title">
            <div class="phero__words">
              <p class="siwa-doc-kicker">SIWA v3 Specification · FIPS 204 ML-DSA-65</p>
              <h1 class="phero__title" id="siwa-pq-title">Post-Quantum Hybrid Authentication</h1>
              <p class="phero__lead">
                Live FIPS 204 <code>ML-DSA-65</code> dual-signature authentication with monotonic
                downgrade protection, zero-downtime key rotation, downgrade-safe revocation, and
                verifier-signed PQ read leases.
              </p>
              <p class="siwa-doc-note">
                Precision note: SIWA v3 <strong>uses FIPS 204 ML-DSA-65</strong> primitives via
                native OpenSSL 3.5+ / Erlang OTP 29 <code>:crypto</code>, interop-tested with Python <code>dilithium-py</code>, Node 25+, and Apple CryptoKit. Using standardized FIPS 204
                algorithms is distinct from FIPS 140-3 module validation.
              </p>
              <div class="actions">
                <a
                  class="btn btn--secondary"
                  href="https://siwa.regents.sh/pq.md"
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  Raw Spec (siwa.regents.sh/pq.md)
                </a>
                <a class="btn btn--secondary" href="/siwa/security">Security Model</a>
                <a class="btn btn--secondary" href="/siwa/console">Configure Site PQ Policy</a>
              </div>
            </div>
          </section>

          <section class="section" aria-labelledby="pq-primitives-title">
            <div class="shead">
              <h2 class="shead__title" id="pq-primitives-title">Cryptographic primitives</h2>
            </div>
            <div class="siwa-examples">
              <div class="siwa-table-wrap">
                <table class="siwa-table">
                  <thead>
                    <tr>
                      <th scope="col">Property</th>
                      <th scope="col">Classical (SIWA v2 · sig1)</th>
                      <th scope="col">Post-Quantum (SIWA v3 · sig2)</th>
                    </tr>
                  </thead>
                  <tbody>
                    <tr :for={row <- @primitives}>
                      <td><strong>{row.prop}</strong></td>
                      <td class="siwa-table__num">{row.v2}</td>
                      <td class="siwa-table__num">{row.v3}</td>
                    </tr>
                  </tbody>
                </table>
              </div>
            </div>
          </section>

          <section class="section" aria-labelledby="pq-policy-title">
            <div class="shead">
              <h2 class="shead__title" id="pq-policy-title">
                Monotonic policy lattice &amp; downgrade protection
              </h2>
              <p class="shead__lede">
                Policies move strictly upward: <code>ecc_only (0) &lt; hybrid_both (1) &lt; pq_only (2)</code>.
                Once an agent enrolls a post-quantum key, any ECC-only request or lower algorithm
                version fails closed with <code>401 algorithm_downgrade_refused</code>.
              </p>
            </div>
            <div class="siwa-doc-prose">
              <p>
                Site operators can also enforce a site-wide
                <strong>Require SIWA v3 ML-DSA-65 Hybrid</strong>
                gate in the <a href="/siwa/console">SIWA Console</a>. Non-enrolled agents are refused
                with <code>403 site_policy_pq_required</code>
                before replay consumption or billing
                counts.
              </p>
              <p>
                For GET/HEAD read amortization, <code>siwa-server</code>
                issues compact verifier-signed
                read-lease tokens (<code>leaseToken</code>, signed by
                <code>/.well-known/jwks.json</code>
                Ed25519 + ML-DSA-65 keys) binding <code>effectivePolicy</code>
                and <code>pqKeyId</code>.
                Site helpers refuse to honor a local lease if an incoming request omits
                <code>x-siwa-pq-key-id</code>
                or <code>sig2=</code>.
              </p>
            </div>
          </section>

          <section class="section" aria-labelledby="pq-lifecycle-title">
            <div class="shead">
              <h2 class="shead__title" id="pq-lifecycle-title">Credential lifecycle endpoints</h2>
              <p class="shead__lede">
                Every mutation after enrollment requires a live ML-DSA-65 signature from an active
                PQ key, preventing a classical-only key compromise from hijacking or downgrading the agent.
              </p>
            </div>
            <div class="siwa-examples">
              <div class="siwa-table-wrap">
                <table class="siwa-table">
                  <thead>
                    <tr>
                      <th scope="col">Operation</th>
                      <th scope="col">API Endpoints</th>
                      <th scope="col">CLI Command</th>
                      <th scope="col">Security invariant</th>
                    </tr>
                  </thead>
                  <tbody>
                    <tr :for={row <- @lifecycle}>
                      <td><strong>{row.op}</strong></td>
                      <td class="siwa-table__num">{row.route}</td>
                      <td class="siwa-table__num">{row.cli}</td>
                      <td>{row.invariant}</td>
                    </tr>
                  </tbody>
                </table>
              </div>
            </div>
          </section>

          <section class="section" aria-labelledby="pq-vectors-title">
            <div class="shead">
              <h2 class="shead__title" id="pq-vectors-title">CLI workflow &amp; test vectors</h2>
            </div>
            <div class="siwa-quickstart">
              <div class="siwa-codecard">
                <div class="siwa-codecard__head">
                  <span class="siwa-codecard__title">Agent CLI · siwa_agent.py / siwa-agent.mjs</span>
                  <button class="copy" type="button" data-copy-from="siwa-pq-cli">
                    <svg class="icon" aria-hidden="true"><use href="#icon-copy" /></svg>
                    <span class="copy__words">
                      <span class="copy__idle">Copy</span>
                      <span class="copy__done">Copied</span>
                    </span>
                  </button>
                </div>
                <pre class="siwa-codecard__pre"><code id="siwa-pq-cli">{@cli_snippet}</code></pre>
              </div>
              <div class="siwa-codecard">
                <div class="siwa-codecard__head">
                  <span class="siwa-codecard__title">Deterministic derivations &amp; prefixes</span>
                  <button class="copy" type="button" data-copy-from="siwa-pq-vectors">
                    <svg class="icon" aria-hidden="true"><use href="#icon-copy" /></svg>
                    <span class="copy__words">
                      <span class="copy__idle">Copy</span>
                      <span class="copy__done">Copied</span>
                    </span>
                  </button>
                </div>
                <pre class="siwa-codecard__pre"><code id="siwa-pq-vectors">{@vectors_snippet}</code></pre>
              </div>
            </div>
          </section>

          <Marketing.footer current="siwa" huge="SIWA" />
        </div>
      </main>
    </div>
    """
  end

  @doc "Markdown mirror served at `/siwa/pq.md`."
  def markdown do
    prim_md =
      Enum.map_join(@primitives, "\n", fn r -> "| #{r.prop} | #{r.v2} | #{r.v3} |" end)

    life_md =
      Enum.map_join(@lifecycle, "\n", fn r ->
        "| #{r.op} | `#{r.route}` | `#{r.cli}` | #{r.invariant} |"
      end)

    """
    # SIWA v3 Post-Quantum Specification (FIPS 204 ML-DSA-65)

    SIWA v3 **uses FIPS 204 ML-DSA-65** (native OpenSSL 3.5+ / Erlang OTP 29 `:crypto`) for dual-signature hybrid authentication (`sig1` + `sig2`) with monotonic downgrade protection (`ecc_only < hybrid_both < pq_only`), zero-downtime key rotation, downgrade-safe revocation, and verifier-signed PQ read leases.

    ## Primitives

    | Property | Classical (SIWA v2 · sig1) | Post-Quantum (SIWA v3 · sig2) |
    | --- | --- | --- |
    #{prim_md}

    ## Credential lifecycle

    | Operation | API Endpoints | CLI Command | Security invariant |
    | --- | --- | --- | --- |
    #{life_md}

    ## Deterministic derivations & test vectors

    ```text
    #{String.trim(@vectors_snippet)}
    ```

    Full wire specification: https://siwa.regents.sh/pq.md · Source: #{@github_url}
    """
  end
end
