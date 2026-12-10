defmodule RegentsWeb.Patchbay.ValidateCryptoTab do
  @moduledoc """
  Stateless HEEx component for the Crypto Checks tab on `/patchbay/validate`:
  - Live ecosystem Post-Math TLS/PQC readiness scoreboard
  - Urgency rubric & hosting-stack options
  - Live TLS, Hybrid PQ (`X25519MLKEM768`) & downgrade probe
  - Cryptographic dependency & CycloneDX 1.6 CBOM audit + migration diff receipt
  - On-chain authority exposure inventory
  - Compact handoff card to Techtree Formal (`/techtree/formal`) for Lean 4 & Post-Math proof verification
  """

  use RegentsWeb, :html

  alias RegentsWeb.Components.PostMath
  alias RegentsWeb.Patchbay.Format

  @page_size 25

  @doc "Format and clamp hybrid PQ readiness percentage to 0.0..100.0 with 1 decimal."
  def format_pq_pct(val), do: Format.format_pct(val, 1)

  attr :scoreboard_running?, :boolean, required: true
  attr :scoreboard_error, :string, default: nil
  attr :scoreboard_result, :map, default: nil
  attr :crypto_urgency_rubric, :list, required: true
  attr :crypto_stack_solutions, :list, required: true
  attr :crypto_url, :string, required: true
  attr :crypto_probe_running?, :boolean, required: true
  attr :crypto_probe_error, :string, default: nil
  attr :crypto_probe_result, :map, default: nil
  attr :crypto_input, :string, required: true
  attr :crypto_audit_error, :string, default: nil
  attr :crypto_audit_result, :map, default: nil
  attr :diff_before, :string, required: true
  attr :diff_after, :string, required: true
  attr :diff_error, :string, default: nil
  attr :diff_result, :map, default: nil
  attr :authority_label, :string, required: true
  attr :authority_address, :string, required: true
  attr :authority_chain_id, :string, required: true
  attr :authority_classification, :string, required: true
  attr :authority_threshold, :string, required: true
  attr :authority_owners, :string, required: true
  attr :authority_exposed_owners, :string, required: true
  attr :authority_modules, :string, required: true
  attr :authority_guard, :string, required: true
  attr :authority_upgrade_admin, :string, required: true
  attr :authority_recovery_mode, :string, required: true
  attr :authority_app_auth_coupled?, :boolean, required: true
  attr :authority_live_address, :string, required: true
  attr :authority_live_chain_id, :string, required: true
  attr :authority_probe_running?, :boolean, required: true
  attr :authority_error, :string, default: nil
  attr :authority_result, :map, default: nil
  attr :hosts_page, :integer, default: 1
  attr :findings_page, :integer, default: 1
  attr :owner_exposure_page, :integer, default: 1
  attr :crypto_checks_page, :integer, default: 1

  def crypto_tab(assigns) do
    hosts_paging =
      Format.paginate_list(
        (assigns.scoreboard_result && assigns.scoreboard_result[:hosts]) || [],
        assigns.hosts_page,
        @page_size
      )

    crypto_checks_paging =
      Format.paginate_list(
        (assigns.crypto_probe_result && assigns.crypto_probe_result[:checks]) || [],
        assigns.crypto_checks_page,
        @page_size
      )

    findings_paging =
      Format.paginate_list(
        (assigns.crypto_audit_result && assigns.crypto_audit_result[:findings]) || [],
        assigns.findings_page,
        @page_size
      )

    owner_exposure_list =
      case assigns.authority_result do
        %{onchain_observation: %{owner_exposure: list}} when is_list(list) -> list
        _ -> []
      end

    owner_exposure_paging =
      Format.paginate_list(owner_exposure_list, assigns.owner_exposure_page, @page_size)

    assigns =
      assigns
      |> assign(:hosts_paging, hosts_paging)
      |> assign(:crypto_checks_paging, crypto_checks_paging)
      |> assign(:findings_paging, findings_paging)
      |> assign(:owner_exposure_paging, owner_exposure_paging)
    ~H"""
    <section id="post-math-scoreboard" class="pbt-panel pbt-diag-body pbt-post-math-panel">
      <div class="pbt-stack-head">
        <div>
          <div class="pbt-post-math-title-row">
            <h2>
              <PostMath.mark size={14} /> Post-Math Readiness Scoreboard (Live Ecosystem Scan)
            </h2>
            <PostMath.badge state={:live} label="Concurrent · 12-Way Live TLS Scan" />
          </div>
          <p class="pbt-muted">
            Concurrently probes every unique public HTTPS origin in Patchbay's agentic commerce catalog plus Regents, SIWA, NEAR AI Cloud, and Cloudflare for hybrid <code>X25519MLKEM768</code>, PQ ClientHello middlebox tolerance, and forced TLS 1.2 downgrade posture.
          </p>
        </div>
        <div class="pbt-preset-row">
          <button
            type="button"
            class="pbt-btn pbt-btn--contrast"
            phx-click="run_scoreboard_scan"
            phx-value-refresh="false"
            disabled={@scoreboard_running?}
          >
            {if @scoreboard_running?, do: "Scanning Ecosystem…", else: "Load Live Scoreboard"}
          </button>
          <button
            :if={@scoreboard_result}
            type="button"
            class="pbt-mini-pill pbt-mini-pill--btn"
            phx-click="run_scoreboard_scan"
            phx-value-refresh="true"
            disabled={@scoreboard_running?}
          >
            Force Fresh Scan
          </button>
        </div>
      </div>

      <p :if={@scoreboard_error} class="pbt-alert pbt-alert--critical" role="alert">
        {@scoreboard_error}
      </p>

      <div :if={@scoreboard_result} class="pbt-stack-result">
        <div class="pbt-probe-summary">
          <span class="pbt-badge pbt-badge--post-math">
            {format_int(@scoreboard_result.summary.hybrid_pq_ready_count)}/{format_int(
              @scoreboard_result.summary.reachable_hosts
            )} HYBRID PQ ({format_pq_pct(@scoreboard_result.summary.hybrid_pq_ready_pct)})
          </span>
          <span class="pbt-mono">
            {pluralize(@scoreboard_result.summary.total_hosts, "host", "hosts")} scanned concurrently in {format_int(
              @scoreboard_result.elapsed_ms
            )}ms · {format_int(@scoreboard_result.summary.middlebox_clean_count)} middlebox-clean · {format_int(
              @scoreboard_result.summary.tls_1_3_enforced_count
            )} TLS 1.3-only · {format_int(@scoreboard_result.summary.tls_1_2_accepted_count)} {if @scoreboard_result.summary.tls_1_2_accepted_count ==
                                                                                                    1,
                                                                                                  do:
                                                                                                    "accepts",
                                                                                                  else:
                                                                                                    "accept"} TLS 1.2
          </span>
        </div>

        <div class="pbt-table-wrap pbt-table-scroll">
          <table class="pbt-table">
            <thead>
              <tr>
                <th>Service</th>
                <th>Host</th>
                <th>Key Exchange</th>
                <th>Middlebox</th>
                <th>TLS 1.2 Downgrade</th>
                <th>Leaf Cert</th>
                <th>Latency</th>
              </tr>
            </thead>
            <tbody>
              <tr :for={row <- @hosts_paging.items}>
                <td><strong title={row.name}>{row.name}</strong></td>
                <td class="pbt-mono" title={row.host}>{row.host}</td>
                <td>
                  <span class={[
                    "pbt-badge",
                    if(row.hybrid_pq_negotiated?,
                      do: "pbt-badge--post-math",
                      else:
                        if(row.verdict == "unreachable",
                          do: "pbt-badge--critical",
                          else: "pbt-badge--amber"
                        )
                    )
                  ]}>
                    {row.negotiated_group || "unreachable"}
                  </span>
                </td>
                <td class="pbt-mono">{humanize_slug(row.middlebox_status)}</td>
                <td>
                  <span class={[
                    "pbt-badge",
                    case row.downgrade_status do
                      "tls_1_3_enforced" -> "pbt-badge--good"
                      "tls_1_2_downgrade_accepted" -> "pbt-badge--amber"
                      _ -> "pbt-badge--critical"
                    end
                  ]}>
                    {humanize_slug(row.downgrade_status)}
                  </span>
                </td>
                <td class="pbt-mono">{row.cert_key_type}</td>
                <td class="pbt-mono">
                  {if row.latency_ms, do: "#{format_int(row.latency_ms)}ms", else: "—"}
                </td>
              </tr>
            </tbody>
          </table>
        </div>
        <.validate_pager
          paging={@hosts_paging}
          section="hosts"
          label="Scoreboard hosts pagination"
        />

        <p class="pbt-muted pbt-mono">
          Scoreboard digest: {@scoreboard_result.scoreboard_digest} · API: GET /api/v1/patchbay/security/scoreboard · MCP: patchbay_crypto_scoreboard
        </p>
      </div>
    </section>

    <section id="pqc-decision-guide" class="pbt-panel pbt-diag-body">
      <div class="pbt-stack-head">
        <div>
          <h2>Do I need this today? Urgency rubric &amp; hosting-stack options</h2>
          <p class="pbt-muted">
            Classical 256-bit ECC (<code>X25519</code>, <code>P-256</code>, <code>secp256k1</code>) is not broken today. A
            <code>WARN</code>
            on hybrid PQ key exchange or TLS 1.2 acceptance does not mean an endpoint is compromised; use this guide to decide whether to act now, prepare for Harvest Now, Decrypt Later (HNDL), or track calmly while your stack matures.
          </p>
        </div>
        <a class="pbt-btn pbt-btn--ghost" href={~p"/patchbay/playbooks/ecc-pqc-migration-audit"}>
          Full Migration Playbook →
        </a>
      </div>

      <div class="pbt-urgency-grid">
        <article
          :for={tier <- @crypto_urgency_rubric}
          class={"pbt-urgency-card pbt-urgency-card--" <> String.replace(tier.tier, "_", "-")}
        >
          <div class="pbt-urgency-card__head">
            <span class={["pbt-badge", urgency_badge(tier.tier)]}>{tier.label}</span>
            <span class="pbt-mono pbt-muted">{tier.timeframe}</span>
          </div>
          <p class="pbt-urgency-card__body">{tier.applies_to}</p>
          <p class="pbt-muted pbt-urgency-card__why">{tier.why}</p>
          <div class="pbt-urgency-card__cmds">
            <code :for={cmd <- tier.defend_commands} class="pbt-defend-cmd">{cmd}</code>
          </div>
        </article>
      </div>

      <div class="pbt-stack-solutions">
        <div class="pbt-stack-solutions__head">
          <h3>Solutions by hosting stack (with honest tradeoffs)</h3>
          <span class="pbt-muted pbt-mono">
            No single vendor required · pick the option matching your threat model
          </span>
        </div>
        <div class="pbt-stack-solutions-grid">
          <article :for={opt <- @crypto_stack_solutions} class="pbt-solution-card">
            <h4>{opt.title}</h4>
            <p><strong>Best for:</strong> {opt.best_for}</p>
            <p><strong>Action:</strong> {opt.action}</p>
            <p class="pbt-muted"><strong>Tradeoff:</strong> {opt.tradeoff}</p>
            <div :if={opt.defend_recipe_ids != []} class="pbt-pill-group">
              <span :for={rid <- opt.defend_recipe_ids} class="pbt-mini-pill">
                regents defend: {rid}
              </span>
            </div>
          </article>
        </div>
      </div>
    </section>

    <section class="pbt-panel pbt-diag-body">
      <div class="pbt-stack-head">
        <div>
          <div class="pbt-post-math-head">
            <PostMath.badge
              state={:live}
              label="Post-Math · Live Verification"
              detail="Hybrid PQ TLS, downgrade checks, CycloneDX 1.6 CBOM diffs, and on-chain authority inventories."
            />
          </div>
          <h2>Live TLS, Hybrid PQ &amp; Downgrade Probe</h2>
          <p>
            Verify whether a public <code>https://</code>
            endpoint negotiates hybrid post-quantum key exchange (<code>X25519MLKEM768</code>), tolerates PQ ClientHellos without proxy drops, refuses forced TLS 1.2 classical downgrades, and check its certificate signature posture separately from transport confidentiality.
          </p>
        </div>
      </div>

      <form phx-submit="run_crypto_probe" class="pbt-probe-form">
        <input
          type="url"
          name="url"
          value={@crypto_url}
          maxlength="512"
          placeholder="https://regents.sh"
          required
        />
        <button type="submit" class="pbt-btn pbt-btn--contrast" disabled={@crypto_probe_running?}>
          {if @crypto_probe_running?, do: "Probing TLS…", else: "Probe TLS & Certs"}
        </button>
      </form>

      <div class="pbt-preset-row">
        <span class="pbt-muted">Quick presets:</span>
        <button
          type="button"
          class="pbt-mini-pill pbt-mini-pill--btn"
          phx-click="prefill_crypto_probe"
          phx-value-url="https://regents.sh"
        >
          regents.sh
        </button>
        <button
          type="button"
          class="pbt-mini-pill pbt-mini-pill--btn"
          phx-click="prefill_crypto_probe"
          phx-value-url="https://siwa.regents.sh"
        >
          siwa.regents.sh
        </button>
        <button
          type="button"
          class="pbt-mini-pill pbt-mini-pill--btn"
          phx-click="prefill_crypto_probe"
          phx-value-url="https://cloudflare.com"
        >
          cloudflare.com
        </button>
      </div>

      <p :if={@crypto_probe_error} class="pbt-alert pbt-alert--critical" role="alert">
        {@crypto_probe_error}
      </p>

      <div :if={@crypto_probe_result} class="pbt-probe-result">
        <div class="pbt-probe-summary">
          <span class={["pbt-badge", verdict_badge(@crypto_probe_result.verdict)]}>
            {String.upcase(to_string(@crypto_probe_result.verdict))}
          </span>
          <span class="pbt-mono">
            {@crypto_probe_result.host}:{@crypto_probe_result.port} · {@crypto_probe_result.confidentiality.tls_protocol ||
              "TLS error"} · {format_int(@crypto_probe_result.latency_ms)}ms
          </span>
          <div class="pbt-pill-group">
            <span class={[
              "pbt-badge",
              if(@crypto_probe_result.confidentiality.hybrid_pqc_negotiated?,
                do: "pbt-badge--post-math",
                else: "pbt-badge--amber"
              )
            ]}>
              KEX: {@crypto_probe_result.confidentiality.negotiated_pq_group || "Classical ECC"}
            </span>
            <span
              :if={@crypto_probe_result.downgrade.tested?}
              class={[
                "pbt-badge",
                if(@crypto_probe_result.downgrade.tls_1_2_accepted?,
                  do: "pbt-badge--amber",
                  else: "pbt-badge--good"
                )
              ]}
            >
              {if @crypto_probe_result.downgrade.tls_1_2_accepted?,
                do: "TLS 1.2 DOWNGRADE OPEN",
                else: "TLS 1.3 ENFORCED"}
            </span>
            <span class={[
              "pbt-badge",
              if(@crypto_probe_result.authentication.pqc_certificate?,
                do: "pbt-badge--good",
                else: "pbt-badge--amber"
              )
            ]}>
              CERT: {(@crypto_probe_result.authentication.leaf_certificate &&
                        @crypto_probe_result.authentication.leaf_certificate.public_key_algorithm) ||
                "Unknown"}
            </span>
          </div>
        </div>

        <div
          :if={@crypto_probe_result[:guidance]}
          class={
            "pbt-guidance-callout pbt-guidance-callout--" <>
              String.replace(@crypto_probe_result.guidance.urgency_tier, "_", "-")
          }
        >
          <div class="pbt-guidance-callout__top">
            <span class={[
              "pbt-badge",
              urgency_badge(@crypto_probe_result.guidance.urgency_tier)
            ]}>
              {urgency_label(@crypto_probe_result.guidance.urgency_tier)}
            </span>
            <strong>{@crypto_probe_result.guidance.headline}</strong>
          </div>
          <p class="pbt-muted">{@crypto_probe_result.guidance.when_to_act}</p>
        </div>

        <ul class="pbt-check-list">
          <li
            :for={chk <- @crypto_checks_paging.items}
            class={"pbt-check-item pbt-check-item--" <> to_string(chk.level)}
          >
            <div class="pbt-check-item__main">
              <span class="pbt-badge">{String.upcase(to_string(chk.level))}</span>
              <span
                :if={chk[:urgency_tier] && chk.urgency_tier != "verified"}
                class={["pbt-badge", urgency_badge(chk.urgency_tier)]}
              >
                {urgency_label(chk.urgency_tier)}
              </span>
              <span class="pbt-mono pbt-muted">{chk.code}</span>
              <span>{chk.message}</span>
            </div>
            <div :if={chk[:defend_recipe]} class="pbt-check-item__defend">
              <span class="pbt-muted">Local fix when ready:</span>
              <code class="pbt-defend-cmd">{chk.defend_recipe.command}</code>
            </div>
          </li>
        </ul>
        <.validate_pager
          paging={@crypto_checks_paging}
          section="crypto_checks"
          label="TLS probe checks pagination"
        />

        <p class="pbt-muted pbt-mono">
          Verification digest: {@crypto_probe_result.verification_digest}
        </p>

        <div class="pbt-probe-actions">
          <a class="pbt-btn pbt-btn--primary" href={@crypto_probe_result.report_prefill.forum_url}>
            Report Finding on Patchbay →
          </a>
          <a class="pbt-btn pbt-btn--ghost" href={~p"/patchbay/playbooks/ecc-pqc-migration-audit"}>
            Migration Playbook
          </a>
        </div>
      </div>

      <hr />

      <div class="pbt-stack-head">
        <div>
          <h2>Cryptographic Dependency &amp; CycloneDX 1.6 CBOM Audit</h2>
          <p>
            Paste <code>mix.lock</code>, <code>Cargo.toml</code>, <code>Cargo.lock</code>, <code>package-lock.json</code>, <code>uv.lock</code>, <code>go.mod</code>, or
            <code>name@version</code>
            lines to inventory ECC/RSA dependencies, distinguish app-owned upgrades from external chain or hardware rails, and generate a CycloneDX 1.6 CBOM.
          </p>
        </div>
        <div class="pbt-preset-row">
          <span class="pbt-muted">Samples:</span>
          <button
            type="button"
            class="pbt-mini-pill pbt-mini-pill--btn"
            phx-click="load_sample_crypto_stack"
            phx-value-sample="elixir"
          >
            Elixir / SIWA
          </button>
          <button
            type="button"
            class="pbt-mini-pill pbt-mini-pill--btn"
            phx-click="load_sample_crypto_stack"
            phx-value-sample="rust_cloak"
          >
            Rust / Cloak
          </button>
          <button
            type="button"
            class="pbt-mini-pill pbt-mini-pill--btn"
            phx-click="load_sample_crypto_stack"
            phx-value-sample="python_cli"
          >
            Python / CLI
          </button>
        </div>
      </div>

      <form phx-submit="run_crypto_audit" class="pbt-stack-form">
        <textarea
          name="manifest"
          rows="6"
          maxlength="2097152"
          placeholder="Paste Cargo.toml, mix.lock, package-lock.json, uv.lock, or runtime pins (e.g. openssl@3.0.15, rustls@0.23.46, ring@0.17.14)…"
        >{@crypto_input}</textarea>
        <div class="pbt-stack-form__foot">
          <span class="pbt-muted pbt-mono">
            API: POST /api/v1/patchbay/security/check-crypto · MCP: patchbay_check_crypto
          </span>
          <button type="submit" class="pbt-btn pbt-btn--contrast">Audit Crypto &amp; CBOM</button>
        </div>
      </form>

      <p :if={@crypto_audit_error} class="pbt-alert pbt-alert--critical" role="alert">
        {@crypto_audit_error}
      </p>

      <div :if={@crypto_audit_result} class="pbt-stack-result">
        <div class="pbt-probe-summary">
          <span class={[
            "pbt-badge",
            if(@crypto_audit_result.ecc_exposed_count == 0,
              do: "pbt-badge--good",
              else: "pbt-badge--amber"
            )
          ]}>
            {format_int(@crypto_audit_result.ecc_exposed_count)} ECC/UPGRADE {if @crypto_audit_result.ecc_exposed_count ==
                                                                                   1,
                                                                                 do: "FINDING",
                                                                                 else:
                                                                                   "FINDINGS"}
          </span>
          <span class="pbt-mono">
            Scanned {pluralize(@crypto_audit_result.package_count, "package", "packages")} · {pluralize(
              @crypto_audit_result.crypto_dependency_count,
              "crypto dep",
              "crypto deps"
            )} · {format_int(@crypto_audit_result.pqc_ready_count)} PQC-ready · {pluralize(
              @crypto_audit_result.external_rail_count,
              "external rail",
              "external rails"
            )}
          </span>
        </div>

        <div :if={@crypto_audit_result.ready_packages != []} class="pbt-related-fixes">
          <h3>PQC-Capable Dependencies ({format_int(@crypto_audit_result.pqc_ready_count)})</h3>
          <% {shown_ready, extra_ready} = Format.split_tags(@crypto_audit_result.ready_packages, 4) %>
          <div class="pbt-pill-group">
            <span
              :for={r <- shown_ready}
              class="pbt-badge pbt-badge--good"
              title={"#{r.package}#{if r.installed_version, do: "@#{r.installed_version}", else: ""} · #{Enum.join(r.algorithms || [], ", ")}"}
            >
              {r.package}{if r.installed_version, do: "@#{r.installed_version}", else: ""} · {Enum.join(
                r.algorithms || [],
                ", "
              )}
            </span>
            <details :if={extra_ready != []} class="pbt-more-tags">
              <summary class="pbt-mini-pill">+{format_int(length(extra_ready))}</summary>
              <div class="pbt-more-tags__list">
                <span :for={r <- extra_ready} class="pbt-badge pbt-badge--good">
                  {r.package}{if r.installed_version, do: "@#{r.installed_version}", else: ""} · {Enum.join(
                    r.algorithms || [],
                    ", "
                  )}
                </span>
              </div>
            </details>
          </div>
        </div>

        <div :if={@findings_paging.total > 0} class="pbt-table-wrap pbt-table-scroll">
          <table class="pbt-table">
            <thead>
              <tr>
                <th>Dependency</th>
                <th>Algorithms</th>
                <th>Exposure &amp; Boundary</th>
                <th>Recommended Action</th>
              </tr>
            </thead>
            <tbody>
              <tr :for={f <- @findings_paging.items}>
                <td>
                  <strong class="pbt-mono" title={f.package}>
                    {f.package}{if f.installed_version, do: "@#{f.installed_version}", else: ""}
                  </strong>
                  <div class="pbt-muted">{f.ecosystem} · {humanize_slug(f.role)}</div>
                </td>
                <td>
                  <% {shown_algs, extra_algs} = Format.split_tags(f.algorithms, 4) %>
                  <div class="pbt-pill-group">
                    <span :for={alg <- shown_algs} class="pbt-mini-pill" title={alg}>{alg}</span>
                    <details :if={extra_algs != []} class="pbt-more-tags">
                      <summary class="pbt-mini-pill" title={Enum.join(extra_algs, ", ")}>
                        +{format_int(length(extra_algs))}
                      </summary>
                      <div class="pbt-more-tags__list">
                        <span :for={alg <- extra_algs} class="pbt-mini-pill" title={alg}>{alg}</span>
                      </div>
                    </details>
                  </div>
                </td>
                <td>
                  <div class="pbt-pill-group">
                    <span class={[
                      "pbt-badge",
                      if(f.severity == "high", do: "pbt-badge--critical", else: "pbt-badge--amber")
                    ]}>
                      {humanize_slug(f.exposure)}
                    </span>
                    <span class="pbt-badge pbt-badge--cobalt">{humanize_slug(f.boundary)}</span>
                  </div>
                </td>
                <td>
                  <div>{f.remediation}</div>
                  <div :if={f[:defend_recipe]} class="pbt-finding-defend">
                    <code class="pbt-defend-cmd">{f.defend_recipe.command}</code>
                  </div>
                </td>
              </tr>
            </tbody>
          </table>
        </div>
        <.validate_pager
          paging={@findings_paging}
          section="findings"
          label="Crypto audit findings pagination"
        />

        <p class="pbt-muted pbt-mono">
          Verification digest: {@crypto_audit_result.verification_digest}
        </p>

        <div :if={@crypto_audit_result[:cbom]} class="pbt-code-card">
          <h3>CycloneDX 1.6 CBOM (JSON)</h3>
          <pre><code>{Jason.encode!(@crypto_audit_result.cbom, pretty: true)}</code></pre>
        </div>
      </div>

      <hr />

      <div id="migration-diff" class="pbt-stack-head">
        <div>
          <h2>Before vs. After Migration Diff Receipt</h2>
          <p>
            Paste a pre-migration manifest beside a post-migration manifest to generate a reproducible
            <code>receipt_digest</code>
            proving ECC findings were resolved without introducing regressions.
          </p>
        </div>
        <div class="pbt-preset-row">
          <span class="pbt-muted">Diff presets:</span>
          <button
            type="button"
            class="pbt-mini-pill pbt-mini-pill--btn"
            phx-click="load_sample_diff"
            phx-value-sample="rust_cloak"
          >
            Cloak: ring → aws-lc-rs
          </button>
          <button
            type="button"
            class="pbt-mini-pill pbt-mini-pill--btn"
            phx-click="load_sample_diff"
            phx-value-sample="openssl_trixie"
          >
            OpenSSL 3.0 → 3.5 + Py 50
          </button>
        </div>
      </div>

      <form phx-submit="run_crypto_diff" class="pbt-stack-form">
        <div class="pbt-diff-grid">
          <label>
            <span class="pbt-muted pbt-mono">Before manifest</span>
            <textarea
              name="before"
              rows="5"
              maxlength="2097152"
              placeholder="Before migration (e.g. rustls@0.23.46, ring@0.17.14)…"
            >{@diff_before}</textarea>
          </label>
          <label>
            <span class="pbt-muted pbt-mono">After manifest</span>
            <textarea
              name="after"
              rows="5"
              maxlength="2097152"
              placeholder="After migration (e.g. rustls@0.23.46, aws-lc-rs@1.19.0)…"
            >{@diff_after}</textarea>
          </label>
        </div>
        <div class="pbt-stack-form__foot">
          <span class="pbt-muted pbt-mono">
            API: POST /api/v1/patchbay/security/diff-crypto · MCP: patchbay_diff_crypto
          </span>
          <button type="submit" class="pbt-btn pbt-btn--contrast">
            Generate Migration Receipt
          </button>
        </div>
      </form>

      <p :if={@diff_error} class="pbt-alert pbt-alert--critical" role="alert">{@diff_error}</p>

      <div :if={@diff_result} class="pbt-stack-result">
        <div class="pbt-probe-summary">
          <span class={[
            "pbt-badge",
            if(@diff_result.migration_verified?,
              do: "pbt-badge--post-math",
              else: "pbt-badge--amber"
            )
          ]}>
            {if @diff_result.migration_verified?,
              do: "MIGRATION VERIFIED",
              else: String.upcase(humanize_slug(@diff_result.status))}
          </span>
          <span class="pbt-mono">
            ECC findings: {format_int(@diff_result.ecc_exposed_before)} → {format_int(
              @diff_result.ecc_exposed_after
            )} · PQC-ready: {format_int(@diff_result.pqc_ready_before)} → {format_int(
              @diff_result.pqc_ready_after
            )}
          </span>
        </div>

        <div :if={@diff_result.resolved_findings != []} class="pbt-related-fixes">
          <h3>Resolved Findings ({format_int(length(@diff_result.resolved_findings))})</h3>
          <% {shown_resolved, extra_resolved} = Format.split_tags(@diff_result.resolved_findings, 4) %>
          <div class="pbt-pill-group">
            <span :for={item <- shown_resolved} class="pbt-badge pbt-badge--good">
              {item.package}{if item.version, do: "@#{item.version}", else: ""} resolved
            </span>
            <details :if={extra_resolved != []} class="pbt-more-tags">
              <summary class="pbt-mini-pill">+{format_int(length(extra_resolved))}</summary>
              <div class="pbt-more-tags__list">
                <span :for={item <- extra_resolved} class="pbt-badge pbt-badge--good">
                  {item.package}{if item.version, do: "@#{item.version}", else: ""} resolved
                </span>
              </div>
            </details>
          </div>
        </div>

        <div :if={@diff_result.newly_pqc_ready != []} class="pbt-related-fixes">
          <h3>Newly PQC-Capable ({format_int(length(@diff_result.newly_pqc_ready))})</h3>
          <% {shown_new_pqc, extra_new_pqc} = Format.split_tags(@diff_result.newly_pqc_ready, 4) %>
          <div class="pbt-pill-group">
            <span
              :for={item <- shown_new_pqc}
              class="pbt-badge pbt-badge--post-math"
            >
              {item.package}{if item.version, do: "@#{item.version}", else: ""} · {Enum.join(
                item.algorithms || [],
                ", "
              )}
            </span>
            <details :if={extra_new_pqc != []} class="pbt-more-tags">
              <summary class="pbt-mini-pill">+{format_int(length(extra_new_pqc))}</summary>
              <div class="pbt-more-tags__list">
                <span
                  :for={item <- extra_new_pqc}
                  class="pbt-badge pbt-badge--post-math"
                >
                  {item.package}{if item.version, do: "@#{item.version}", else: ""} · {Enum.join(
                    item.algorithms || [],
                    ", "
                  )}
                </span>
              </div>
            </details>
          </div>
        </div>

        <div :if={@diff_result.new_findings != []} class="pbt-related-fixes">
          <h3>New Regressions ({format_int(length(@diff_result.new_findings))})</h3>
          <% {shown_reg, extra_reg} = Format.split_tags(@diff_result.new_findings, 4) %>
          <div class="pbt-pill-group">
            <span :for={item <- shown_reg} class="pbt-badge pbt-badge--critical">
              {item.package} ({humanize_slug(item.status)})
            </span>
            <details :if={extra_reg != []} class="pbt-more-tags">
              <summary class="pbt-mini-pill">+{format_int(length(extra_reg))}</summary>
              <div class="pbt-more-tags__list">
                <span :for={item <- extra_reg} class="pbt-badge pbt-badge--critical">
                  {item.package} ({humanize_slug(item.status)})
                </span>
              </div>
            </details>
          </div>
        </div>

        <p class="pbt-muted pbt-mono">
          Receipt digest: {@diff_result.receipt_digest} · Before: {@diff_result.before_digest} · After: {@diff_result.after_digest}
        </p>
      </div>

      <hr />

      <div id="authority-inventory" class="pbt-stack-head">
        <div>
          <h2>On-Chain Authority Exposure Inventory (&ldquo;Embedded Firmware&rdquo; Check)</h2>
          <p>
            Audit a Safe multisig, Autolaunch treasury, Keyfleet fleet contract, or EOA admin to separate mutable contract controls from immutable Base/EVM L1
            <code>secp256k1</code>
            boundaries and check whether exposed owner keys can reach execution quorum.
          </p>
        </div>
        <div class="pbt-preset-row">
          <span class="pbt-muted">Presets:</span>
          <button
            type="button"
            class="pbt-mini-pill pbt-mini-pill--btn"
            phx-click="load_authority_preset"
            phx-value-preset="autolaunch_safe"
          >
            Autolaunch Safe (3-of-5)
          </button>
          <button
            type="button"
            class="pbt-mini-pill pbt-mini-pill--btn"
            phx-click="load_authority_preset"
            phx-value-preset="keyfleet_treasury"
          >
            Keyfleet Treasury
          </button>
          <button
            type="button"
            class="pbt-mini-pill pbt-mini-pill--btn"
            phx-click="load_authority_preset"
            phx-value-preset="single_eoa_admin"
          >
            Single Hot EOA
          </button>
        </div>
      </div>

      <form phx-submit="run_authority_probe" class="pbt-probe-form">
        <span class="rg-select pbt-select">
          <select name="chain_id" aria-label="EVM chain for live RPC probe">
            <option value="8453" selected={@authority_live_chain_id == "8453"}>
              Base (8453)
            </option>
            <option value="1" selected={@authority_live_chain_id == "1"}>
              Ethereum (1)
            </option>
            <option value="10" selected={@authority_live_chain_id == "10"}>
              Optimism (10)
            </option>
            <option value="42161" selected={@authority_live_chain_id == "42161"}>
              Arbitrum (42161)
            </option>
          </select>
        </span>
        <input
          type="text"
          name="address"
          value={@authority_live_address}
          maxlength="42"
          placeholder="Inspect live Safe or EOA address via block-pinned RPC (0x…)"
          autocapitalize="none"
          autocorrect="off"
          spellcheck="false"
          required
        />
        <button
          type="submit"
          class="pbt-btn pbt-btn--contrast"
          disabled={@authority_probe_running?}
        >
          {if @authority_probe_running?, do: "Probing RPC…", else: "Inspect Live Address"}
        </button>
      </form>

      <form phx-submit="run_authority_check" class="pbt-stack-form">
        <div class="pbt-diff-grid">
          <label>
            <span class="pbt-muted pbt-mono">Label</span>
            <input type="text" name="label" value={@authority_label} maxlength="120" />
          </label>
          <label>
            <span class="pbt-muted pbt-mono">Contract / Treasury Address (optional)</span>
            <input
              type="text"
              name="address"
              value={@authority_address}
              maxlength="42"
              placeholder="0x…"
              autocapitalize="none"
              autocorrect="off"
              spellcheck="false"
            />
          </label>
          <label>
            <span class="pbt-muted pbt-mono">Classification</span>
            <span class="rg-select pbt-select">
              <select name="classification">
                <option
                  value="supported_safe"
                  selected={@authority_classification == "supported_safe"}
                >
                  supported_safe (Multisig Safe)
                </option>
                <option value="safe_1_of_1" selected={@authority_classification == "safe_1_of_1"}>
                  safe_1_of_1 (1-of-1 Safe)
                </option>
                <option value="eoa" selected={@authority_classification == "eoa"}>
                  eoa (Single EOA)
                </option>
                <option
                  value="delegated_eoa"
                  selected={@authority_classification == "delegated_eoa"}
                >
                  delegated_eoa (EIP-7702 EOA)
                </option>
                <option
                  value="unknown_contract"
                  selected={@authority_classification == "unknown_contract"}
                >
                  unknown_contract
                </option>
                <option value="split" selected={@authority_classification == "split"}>
                  split
                </option>
              </select>
            </span>
          </label>
          <label>
            <span class="pbt-muted pbt-mono">Threshold &amp; Chain ID</span>
            <div class="pbt-diff-grid">
              <input
                type="number"
                min="0"
                name="threshold"
                value={@authority_threshold}
                aria-label="Signing threshold"
              />
              <input
                type="number"
                min="1"
                name="chain_id"
                value={@authority_chain_id}
                aria-label="Chain ID"
              />
            </div>
          </label>
          <label>
            <span class="pbt-muted pbt-mono">Owner Addresses (one per line)</span>
            <textarea name="owner_addresses" rows="4" maxlength="16384">{@authority_owners}</textarea>
          </label>
          <label>
            <span class="pbt-muted pbt-mono">
              Exposed Owners (signed on-chain / hot keys)
            </span>
            <textarea name="exposed_owners" rows="4" maxlength="16384">{@authority_exposed_owners}</textarea>
          </label>
          <label>
            <span class="pbt-muted pbt-mono">Safe Modules (optional, one per line)</span>
            <textarea name="modules" rows="2" maxlength="16384">{@authority_modules}</textarea>
          </label>
          <label>
            <span class="pbt-muted pbt-mono">Out-of-Band Recovery Mode</span>
            <span class="rg-select pbt-select">
              <select name="recovery_mode">
                <option
                  value="human_multisig"
                  selected={@authority_recovery_mode == "human_multisig"}
                >
                  human_multisig
                </option>
                <option
                  value="timelock_guardian"
                  selected={@authority_recovery_mode == "timelock_guardian"}
                >
                  timelock_guardian
                </option>
                <option value="none" selected={@authority_recovery_mode == "none"}>
                  none
                </option>
              </select>
            </span>
          </label>
          <label>
            <span class="pbt-muted pbt-mono">Safe Guard Address (optional)</span>
            <input
              type="text"
              name="guard"
              value={@authority_guard}
              maxlength="42"
              placeholder="0x…"
              autocapitalize="none"
              autocorrect="off"
              spellcheck="false"
            />
          </label>
          <label>
            <span class="pbt-muted pbt-mono">Upgrade Admin Address (optional)</span>
            <input
              type="text"
              name="upgrade_admin"
              value={@authority_upgrade_admin}
              maxlength="42"
              placeholder="0x…"
              autocapitalize="none"
              autocorrect="off"
              spellcheck="false"
            />
          </label>
        </div>
        <label class="pbt-muted">
          <input
            type="checkbox"
            name="app_auth_coupled"
            value="true"
            checked={@authority_app_auth_coupled?}
          /> Off-chain agent auth (SIWA / API) shares keys with this treasury
        </label>
        <div class="pbt-stack-form__foot">
          <span class="pbt-muted pbt-mono">
            API: POST /api/v1/patchbay/security/check-authority · MCP: patchbay_check_authority
          </span>
          <button type="submit" class="pbt-btn pbt-btn--contrast">
            Analyze Authority Exposure
          </button>
        </div>
      </form>

      <p :if={@authority_error} class="pbt-alert pbt-alert--critical" role="alert">
        {@authority_error}
      </p>

      <div :if={@authority_result} class="pbt-stack-result">
        <div class="pbt-probe-summary">
          <span class={["pbt-badge", verdict_badge(@authority_result.verdict)]}>
            {String.upcase(to_string(@authority_result.verdict))}
          </span>
          <span class="pbt-mono">
            {@authority_result.label} · chain {@authority_result.chain_id} · {format_int(
              @authority_result.quorum_posture.threshold
            )}-of-{format_int(@authority_result.quorum_posture.owner_count)} · {format_int(
              @authority_result.quorum_posture.exposed_owner_count
            )} exposed · {format_int(@authority_result.quorum_posture.unexposed_owner_count)} unexposed
          </span>
        </div>

        <ul class="pbt-check-list">
          <li
            :for={chk <- @authority_result.checks}
            class={"pbt-check-item pbt-check-item--" <> to_string(chk.level)}
          >
            <span class="pbt-badge">{String.upcase(to_string(chk.level))}</span>
            <span class="pbt-mono pbt-muted">{chk.code}</span>
            <span>{chk.message}</span>
          </li>
        </ul>

        <div class="pbt-table-wrap pbt-table-scroll">
          <table class="pbt-table">
            <thead>
              <tr>
                <th>Authority Surface</th>
                <th>Boundary</th>
                <th>Algorithm</th>
                <th>Migration Note</th>
              </tr>
            </thead>
            <tbody>
              <tr :for={s <- @authority_result.surfaces}>
                <td><strong>{s.surface}</strong></td>
                <td>
                  <span class={[
                    "pbt-badge",
                    if(s.boundary == "mutable_in_contract",
                      do: "pbt-badge--post-math",
                      else: "pbt-badge--cobalt"
                    )
                  ]}>
                    {humanize_slug(s.boundary)}
                  </span>
                </td>
                <td class="pbt-mono">{s.algorithm}</td>
                <td>{s.note}</td>
              </tr>
            </tbody>
          </table>
        </div>

        <div class="pbt-related-fixes">
          <h3>Rotation &amp; Containment Rehearsal Steps</h3>
          <ul class="pbt-check-list">
            <li :for={step <- @authority_result.rehearsal_steps} class="pbt-check-item">
              <span>{step}</span>
            </li>
          </ul>
        </div>

        <div
          :if={Map.has_key?(@authority_result, :onchain_observation)}
          class="pbt-related-fixes"
        >
          <h3>
            Live Block-Pinned Observation ({@authority_result.onchain_observation.chain_name} · Block #{format_int(
              @authority_result.onchain_observation.block_number
            )})
          </h3>
          <p class="pbt-muted pbt-mono">
            Block hash: {@authority_result.onchain_observation.block_hash} · Runtime bytecode: {pluralize(
              @authority_result.onchain_observation.bytecode_bytes,
              "byte",
              "bytes"
            )}
            <span :if={@authority_result.onchain_observation.safe_version}>
              · Safe v{@authority_result.onchain_observation.safe_version}
            </span>
            <span :if={@authority_result.onchain_observation.eip7702_delegate}>
              · EIP-7702 delegate {@authority_result.onchain_observation.eip7702_delegate}
            </span>
          </p>
          <div
            :if={@owner_exposure_paging.total > 0}
            class="pbt-table-wrap pbt-table-scroll"
          >
            <table class="pbt-table">
              <thead>
                <tr>
                  <th>Signer Address</th>
                  <th>Kind</th>
                  <th>Nonce</th>
                  <th>On-Chain Key Exposure</th>
                  <th>Detail</th>
                </tr>
              </thead>
              <tbody>
                <tr :for={ow <- @owner_exposure_paging.items}>
                  <td class="pbt-mono" title={ow.address}>{ow.address}</td>
                  <td class="pbt-mono">{humanize_slug(ow.signer_kind)}</td>
                  <td class="pbt-mono">
                    {if is_nil(ow.nonce), do: "—", else: format_int(ow.nonce)}
                  </td>
                  <td>
                    <span class={[
                      "pbt-badge",
                      if(ow.public_key_exposed_onchain?,
                        do: "pbt-badge--critical",
                        else: "pbt-badge--good"
                      )
                    ]}>
                      {if ow.public_key_exposed_onchain?, do: "EXPOSED", else: "UNEXPOSED ON CHAIN"}
                    </span>
                  </td>
                  <td>{ow.note}</td>
                </tr>
              </tbody>
            </table>
          </div>
          <.validate_pager
            paging={@owner_exposure_paging}
            section="owner_exposure"
            label="Owner exposure pagination"
          />
          <p
            :for={caveat <- @authority_result.onchain_observation.caveats}
            class="pbt-muted"
          >
            {caveat}
          </p>
        </div>

        <p class="pbt-muted pbt-mono">
          Verification digest: {@authority_result.verification_digest}
        </p>
      </div>
    </section>

    <section id="post-math-proof-verifier" class="pbt-panel pbt-diag-body pbt-post-math-panel">
      <div class="pbt-stack-head">
        <div>
          <div class="pbt-post-math-title-row">
            <h2><PostMath.mark size={14} /> Lean 4 &amp; Post-Math Proof Verification</h2>
            <PostMath.badge state={:live} label="Techtree Formal · ML-DSA-65 + Ed25519" />
          </div>
          <p class="pbt-muted">
            Interactive Lean 4 axiom auditing and signed <code>techtree.post-math.proof.v1alpha1</code>
            bundle verification live on Techtree Formal. Programmatic verification stays available at
            <code>POST /api/v1/patchbay/security/verify-proof</code>
            and MCP <code>patchbay_verify_proof</code>.
          </p>
        </div>
        <a class="pbt-btn pbt-btn--contrast" href={~p"/techtree/formal"}>
          Verify Lean 4 &amp; Post-Math proof bundles on Techtree Formal →
        </a>
      </div>
    </section>
    """
  end

  defp validate_pager(assigns) do
    ~H"""
    <nav :if={@paging.pages > 1} class="pbt-catalog-foot" aria-label={@label}>
      <span class="pbt-mono pbt-muted">
        {Format.showing_summary(@paging)} · Page {format_int(@paging.page)} of {format_int(
          @paging.pages
        )}
      </span>
      <div class="pbt-pill-group">
        <button
          type="button"
          class="pbt-btn pbt-btn--ghost"
          phx-click="paginate_validate"
          phx-value-section={@section}
          phx-value-page={@paging.page - 1}
          disabled={@paging.page <= 1}
        >
          ← Prev
        </button>
        <button
          type="button"
          class="pbt-btn pbt-btn--ghost"
          phx-click="paginate_validate"
          phx-value-section={@section}
          phx-value-page={@paging.page + 1}
          disabled={@paging.page >= @paging.pages}
        >
          Next →
        </button>
      </div>
    </nav>
    """
  end

  defp verdict_badge(:pass), do: "pbt-badge--good"
  defp verdict_badge(:warn), do: "pbt-badge--amber"
  defp verdict_badge(_fail), do: "pbt-badge--critical"

  defp urgency_badge("fix_now"), do: "pbt-badge--critical"
  defp urgency_badge("prepare_soon"), do: "pbt-badge--amber"
  defp urgency_badge("track_and_plan"), do: "pbt-badge--cobalt"
  defp urgency_badge(_), do: "pbt-badge--good"

  defp urgency_label("fix_now"), do: "FIX NOW"
  defp urgency_label("prepare_soon"), do: "PREPARE SOON (HNDL)"
  defp urgency_label("track_and_plan"), do: "TRACK & PLAN"
  defp urgency_label(_), do: "VERIFIED"

  defp format_int(n) when is_integer(n),
    do: n |> Integer.to_string() |> RegentFormat.add_delimiters()

  defp format_int(other), do: to_string(other)

  defp pluralize(1, singular, _plural), do: "1 #{singular}"
  defp pluralize(n, _singular, plural), do: "#{format_int(n)} #{plural}"

  defp humanize_slug(nil), do: "—"
  defp humanize_slug("tls_1_3_enforced"), do: "TLS 1.3 enforced"
  defp humanize_slug("tls_1_2_downgrade_accepted"), do: "TLS 1.2 downgrade accepted"
  defp humanize_slug("mutable_in_contract"), do: "Mutable in contract"

  defp humanize_slug(slug) when is_binary(slug) or is_atom(slug) do
    slug
    |> to_string()
    |> String.replace("_", " ")
    |> String.replace(~r/\btls 1 (\d)\b/i, "TLS 1.\\1")
    |> String.replace(~r/\bl1\b/i, "L1")
    |> String.replace(~r/\beoa\b/i, "EOA")
    |> String.replace(~r/\bpqc\b/i, "PQC")
    |> String.replace(~r/\becc\b/i, "ECC")
    |> String.replace(~r/\btls\b/i, "TLS")
    |> capitalize_first()
  end

  defp humanize_slug(other), do: to_string(other)

  defp capitalize_first(""), do: ""

  defp capitalize_first(str) do
    {first, rest} = String.split_at(str, 1)
    String.upcase(first) <> rest
  end
end
