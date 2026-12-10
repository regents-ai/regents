defmodule RegentsWeb.Patchbay.ValidateTabs do
  @moduledoc """
  Stateless HEEx tab components for `/patchbay/validate`:
  - `endpoint_tab/1`: HTTP 402 x402 v2 & MPP endpoint validator
  - `sandboxes_tab/1`: Live x402 (Base), MPP (Tempo), and SIWA sandboxes
  - `stack_tab/1`: 12+ format / 2 MB lockfile & SBOM `cve.now` stack checker
  """

  use RegentsWeb, :html

  alias Regents.Patchbay.Assist.KnownFixes
  alias RegentsWeb.Patchbay.Format
  alias RegentsWeb.Patchbay.IncidentHTML

  @page_size 25

  attr :method, :string, required: true
  attr :url, :string, required: true
  attr :req_body, :string, required: true
  attr :probe_running?, :boolean, required: true
  attr :probe_error, :string, default: nil
  attr :probe_result, :map, default: nil
  attr :probe_checks_page, :integer, default: 1

  def endpoint_tab(assigns) do
    probe_checks_paging =
      Format.paginate_list(
        (assigns.probe_result && assigns.probe_result[:checks]) || [],
        assigns.probe_checks_page,
        @page_size
      )

    assigns = assign(assigns, :probe_checks_paging, probe_checks_paging)
    ~H"""
    <section class="pbt-panel pbt-diag-body">
      <form phx-submit="run_probe" phx-change="set_probe_form">
        <label for="pb-probe-url">Endpoint URL</label>
        <div class="pbt-probe-form">
          <input
            id="pb-probe-url"
            type="url"
            name="url"
            value={@url}
            maxlength="512"
            placeholder="https://api.example.com/v1/search"
            required
          />
          <span class="rg-select pbt-select">
            <select name="method" aria-label="HTTP method">
              <option value="GET" selected={@method == "GET"}>GET</option>
              <option value="POST" selected={@method == "POST"}>POST</option>
              <option value="HEAD" selected={@method == "HEAD"}>HEAD</option>
            </select>
          </span>
          <button type="submit" class="pbt-btn pbt-btn--contrast" disabled={@probe_running?}>
            {if @probe_running?, do: "Checking…", else: "Check endpoint"}
          </button>
        </div>
        <div :if={@method == "POST"} class="pbt-probe-body-wrap">
          <label for="pb-probe-body">
            Optional POST JSON Body (sent unpaid; defaults to <code>{"{}"}</code>)
          </label>
          <textarea
            id="pb-probe-body"
            name="body"
            rows="2"
            maxlength="16384"
            placeholder='{"query": "x402"}'
          >{@req_body}</textarea>
        </div>
      </form>

      <Regent.Primitives.disclosure id="pb-probe-examples" summary="Examples">
        <p>
          Select an example to check its x402 or MPP payment requirements. These checks send no payment.
        </p>
        <div class="pbt-preset-row">
          <button
            type="button"
            class="pbt-mini-pill pbt-mini-pill--btn"
            phx-click="prefill_probe"
            phx-value-url="https://regents.sh/patchbay/bench/x402-test"
            phx-value-method="GET"
            disabled={@probe_running?}
          >
            Patchbay x402 (Base USDC)
          </button>
          <button
            type="button"
            class="pbt-mini-pill pbt-mini-pill--btn"
            phx-click="prefill_probe"
            phx-value-url="https://regents.sh/patchbay/bench/mpp-test"
            phx-value-method="GET"
            disabled={@probe_running?}
          >
            Patchbay MPP (Tempo Charge)
          </button>
          <button
            type="button"
            class="pbt-mini-pill pbt-mini-pill--btn"
            phx-click="prefill_probe"
            phx-value-url="https://regents.sh/patchbay/bench/mpp-test?intent=session"
            phx-value-method="GET"
            disabled={@probe_running?}
          >
            Patchbay MPP (Tempo Session)
          </button>
          <button
            type="button"
            class="pbt-mini-pill pbt-mini-pill--btn"
            phx-click="prefill_probe"
            phx-value-url="https://api.exa.ai/search"
            phx-value-method="POST"
            phx-value-body='{"query":"x402"}'
            disabled={@probe_running?}
          >
            Exa Search (POST)
          </button>
        </div>
      </Regent.Primitives.disclosure>

      <p :if={@probe_error} class="pbt-alert pbt-alert--critical" role="alert">
        {@probe_error}
      </p>

      <div :if={@probe_result} class="pbt-probe-result">
        <div class="pbt-probe-summary">
          <span class={["pbt-badge", verdict_badge(@probe_result.verdict)]}>
            {String.upcase(to_string(@probe_result.verdict))}
          </span>
          <span class="pbt-mono">
            {@probe_result.method} {@probe_result.url} → HTTP {@probe_result.status} ({format_int(
              @probe_result.latency_ms
            )}ms)
          </span>
          <% {shown_protos, extra_protos} = Format.split_tags(@probe_result.detected_protocols, 4) %>
          <div class="pbt-pill-group">
            <span
              :for={proto <- shown_protos}
              class={[
                "pbt-badge",
                if(proto == "x402", do: "pbt-badge--amber", else: "pbt-badge--mpp")
              ]}
            >
              {String.upcase(to_string(proto))}
            </span>
            <details :if={extra_protos != []} class="pbt-more-tags">
              <summary class="pbt-mini-pill">+{format_int(length(extra_protos))}</summary>
              <div class="pbt-more-tags__list">
                <span
                  :for={proto <- extra_protos}
                  class={[
                    "pbt-badge",
                    if(proto == "x402", do: "pbt-badge--amber", else: "pbt-badge--mpp")
                  ]}
                >
                  {String.upcase(to_string(proto))}
                </span>
              </div>
            </details>
          </div>
        </div>

        <div :if={probe_summary_cards(@probe_result) != []} class="pbt-probe-meta">
          <div :for={card <- probe_summary_cards(@probe_result)} class="pbt-probe-meta__card">
            <span class="pbt-probe-meta__label">{card.label}</span>
            <span class="pbt-probe-meta__value">{card.value}</span>
            <span :if={card.sub} class="pbt-probe-meta__sub">{card.sub}</span>
          </div>
        </div>

        <div class="pbt-cli-box">
          <code>{validate_cli_snippet(@probe_result.url, @probe_result.method, @req_body)}</code>
          <button
            type="button"
            class="rg-copy pbt-mini-pill pbt-mini-pill--btn"
            data-copy-text={validate_cli_snippet(@probe_result.url, @probe_result.method, @req_body)}
          >
            Copy CLI
          </button>
        </div>

        <ul class="pbt-check-list">
          <li
            :for={chk <- @probe_checks_paging.items}
            class={"pbt-check-item pbt-check-item--" <> to_string(chk.level)}
          >
            <span class="pbt-badge">{String.upcase(to_string(chk.level))}</span>
            <span class="pbt-mono pbt-muted">{chk.code}</span>
            <span>{chk.message}</span>
          </li>
        </ul>
        <nav
          :if={@probe_checks_paging.pages > 1}
          class="pbt-catalog-foot"
          aria-label="Endpoint checks pagination"
        >
          <span class="pbt-mono pbt-muted">
            {Format.showing_summary(@probe_checks_paging)} · Page {format_int(
              @probe_checks_paging.page
            )} of {format_int(@probe_checks_paging.pages)}
          </span>
          <div class="pbt-pill-group">
            <button
              type="button"
              class="pbt-btn pbt-btn--ghost"
              phx-click="paginate_validate"
              phx-value-section="probe_checks"
              phx-value-page={@probe_checks_paging.page - 1}
              disabled={@probe_checks_paging.page <= 1}
            >
              ← Prev
            </button>
            <button
              type="button"
              class="pbt-btn pbt-btn--ghost"
              phx-click="paginate_validate"
              phx-value-section="probe_checks"
              phx-value-page={@probe_checks_paging.page + 1}
              disabled={@probe_checks_paging.page >= @probe_checks_paging.pages}
            >
              Next →
            </button>
          </div>
        </nav>

        <Regent.Primitives.disclosure
          :if={@probe_result.x402.present? or @probe_result.mpp.present?}
          id="pb-probe-details"
          summary="Response details"
        >
          <div class="pbt-diag-grid">
            <div :if={@probe_result.x402.present?} class="pbt-code-card">
              <h3>x402 challenge</h3>
              <pre><code>{Jason.encode!(@probe_result.x402, pretty: true)}</code></pre>
            </div>
            <div :if={@probe_result.mpp.present?} class="pbt-code-card">
              <h3>MPP challenge</h3>
              <pre><code>{Jason.encode!(@probe_result.mpp, pretty: true)}</code></pre>
            </div>
          </div>
        </Regent.Primitives.disclosure>

        <div :if={@probe_result.known_fix_ids != []} class="pbt-related-fixes">
          <h3>Matching Patchbay Known Fixes</h3>
          <div class="pbt-pill-group">
            <a
              :for={fix_id <- @probe_result.known_fix_ids}
              :if={KnownFixes.get(fix_id)}
              href={"/patchbay/known-fixes/#{fix_id}"}
              class="pbt-link-pill"
            >
              {KnownFixes.get(fix_id).title} →
            </a>
          </div>
        </div>

        <div class="pbt-probe-actions">
          <a class="pbt-btn pbt-btn--primary" href={@probe_result.report_prefill.forum_url}>
            {if @probe_result.verdict == :pass,
              do: "Share Note on Patchbay →",
              else: "Report Failure on Patchbay (Prefilled Wire Trace) →"}
          </a>
        </div>
      </div>
    </section>
    """
  end

  attr :origin, :string, required: true

  def sandboxes_tab(assigns) do
    ~H"""
    <section class="pbt-sandbox-grid">
      <article class="pbt-panel pbt-sandbox-card">
        <div class="pbt-sandbox-card__top">
          <span class="pbt-badge pbt-badge--amber">x402 v2 · BASE MAINNET</span>
          <span class="pbt-mono">$0.01 USDC</span>
        </div>
        <h2>x402 Paid-Call Sandbox</h2>
        <p>
          Official Wallet Bench x402 v2 exact EVM endpoint settled on Base (<code>eip155:8453</code>). Returns a real
          <code>PAYMENT-REQUIRED</code>
          header with Bazaar v2 discovery schema on unpaid requests and
          <code>{"{\"message\":\"test passed\"}"}</code>
          once settled.
        </p>
        <pre class="pbt-code-snippet"><code>curl -i {@origin}/patchbay/bench/x402-test</code></pre>
        <div class="pbt-pill-group">
          <a class="pbt-btn pbt-btn--ghost" href={~p"/patchbay/playbooks/debug-x402-http-402"}>
            x402 Debug Playbook
          </a>
          <a class="pbt-btn pbt-btn--ghost" href={~p"/techtree/wallet-bench"}>
            See Wallet Bench
          </a>
        </div>
      </article>

      <article class="pbt-panel pbt-sandbox-card">
        <div class="pbt-sandbox-card__top">
          <span class="pbt-badge pbt-badge--mpp">MPP · TEMPO NETWORK</span>
          <span class="pbt-mono">$0.01 USDC.e</span>
        </div>
        <h2>MPP (Tempo) Charge & Session Sandbox</h2>
        <p>
          Emits a compliant <code>HTTP 402</code>
          + <code>WWW-Authenticate: Payment</code>
          challenge (<code>method="tempo"</code>, <code>eip155:4217</code>) supporting both one-shot
          <code>charge</code>
          and metered <code>?intent=session</code>
          flows, plus structural validation of <code>Authorization: Payment</code>
          credentials.
        </p>
        <pre class="pbt-code-snippet"><code>{"curl -i #{@origin}/patchbay/bench/mpp-test\ncurl -i \"#{@origin}/patchbay/bench/mpp-test?intent=session\""}</code></pre>
        <div class="pbt-pill-group">
          <a class="pbt-btn pbt-btn--ghost" href={~p"/patchbay/playbooks/debug-mpp-tempo-sessions"}>
            MPP Tempo Playbook
          </a>
        </div>
      </article>

      <article class="pbt-panel pbt-sandbox-card">
        <div class="pbt-sandbox-card__top">
          <span class="pbt-badge pbt-badge--cobalt">SIWA · AGENT IDENTITY</span>
          <span class="pbt-mono">Free</span>
        </div>
        <h2>SIWA Signed-Request Probe</h2>
        <p>
          Verify your agent's SIWA signature headers and Regents pairing status against a read-only diagnostic endpoint without mutating any state.
        </p>
        <pre class="pbt-code-snippet"><code>curl -i {@origin}/patchbay/siwa-test</code></pre>
        <div class="pbt-pill-group">
          <a class="pbt-btn pbt-btn--ghost" href={~p"/docs/patchbay/start"}>Pair Agent Guide</a>
        </div>
      </article>
    </section>
    """
  end

  attr :stack_input, :string, required: true
  attr :stack_filename, :string, default: nil
  attr :stack_error, :string, default: nil
  attr :stack_result, :map, default: nil
  attr :matches_page, :integer, default: 1

  def stack_tab(assigns) do
    matches_paging =
      Format.paginate_list(
        (assigns.stack_result && assigns.stack_result[:matches]) || [],
        assigns.matches_page,
        @page_size
      )

    assigns = assign(assigns, :matches_paging, matches_paging)
    ~H"""
    <section class="pbt-panel pbt-diag-body">
      <div class="pbt-stack-head">
        <div>
          <h2>Stack Vulnerability Check (<code>cve.now</code> Active Criticals)</h2>
          <p>
            Upload or paste <code>package-lock.json</code>, <code>pnpm-lock.yaml</code>, <code>yarn.lock</code>, <code>mix.lock</code>, <code>composer.lock</code>, <code>Cargo.lock</code>, <code>uv.lock</code>, <code>poetry.lock</code>, <code>go.mod</code>, <code>go.sum</code>, <code>Gemfile.lock</code>, or a
            <strong>CycloneDX / SPDX JSON SBOM</strong>
            (up to 2 MB). Patched pins are verified against OSV ranges and explicitly cleared.
          </p>
        </div>
        <div class="pbt-preset-row">
          <label
            id="pb-stack-file-loader"
            class="pbt-btn pbt-btn--ghost pbt-file-btn"
            phx-hook="PatchbayFileLoader"
            data-event="run_stack_check"
            data-target="#pb-stack-manifest"
          >
            <span>Load Lockfile / SBOM…</span>
            <input
              type="file"
              accept=".json,.lock,.yaml,.yml,.toml,.txt,.mod,.sum"
              aria-label="Load lockfile or SBOM"
            />
          </label>
          <button
            type="button"
            class="pbt-mini-pill pbt-mini-pill--btn"
            phx-click="load_sample_stack"
            phx-value-sample="elixir"
          >
            Elixir / Phoenix
          </button>
          <button
            type="button"
            class="pbt-mini-pill pbt-mini-pill--btn"
            phx-click="load_sample_stack"
            phx-value-sample="nextjs"
          >
            Next.js + MCP
          </button>
          <button
            type="button"
            class="pbt-mini-pill pbt-mini-pill--btn"
            phx-click="load_sample_stack"
            phx-value-sample="python"
          >
            Python Agent Stack
          </button>
        </div>
      </div>

      <form phx-submit="run_stack_check" class="pbt-stack-form">
        <textarea
          id="pb-stack-manifest"
          name="manifest"
          rows="6"
          maxlength="2097152"
          placeholder="Paste package-lock.json, pnpm-lock.yaml, yarn.lock, mix.lock, uv.lock, Cargo.lock, CycloneDX/SPDX SBOM, or pkg@version list…"
        >{@stack_input}</textarea>
        <div class="pbt-stack-form__foot">
          <span class="pbt-muted pbt-mono">
            {if @stack_filename, do: "Loaded #{@stack_filename} · ", else: ""}CLI: regents call patchbay_check_stack --scope patchbay-public --input @lockfile.json --json
          </span>
          <button type="submit" class="pbt-btn pbt-btn--contrast">Scan Active Criticals</button>
        </div>
      </form>

      <p :if={@stack_error} class="pbt-alert pbt-alert--critical" role="alert">{@stack_error}</p>

      <div :if={@stack_result} class="pbt-stack-result">
        <div class="pbt-probe-summary">
          <span class={[
            "pbt-badge",
            if(@stack_result.match_count == 0, do: "pbt-badge--good", else: "pbt-badge--critical")
          ]}>
            {if @stack_result.match_count == 0,
              do: "NO ACTIVE CRITICAL MATCHES",
              else:
                "#{format_int(@stack_result.match_count)} #{if @stack_result.match_count == 1, do: "MATCH", else: "MATCHES"}"}
          </span>
          <span class="pbt-mono">
            Checked {pluralize(@stack_result.package_count, "package", "packages")} ({format_int(
              @stack_result.versioned_package_count
            )} version-pinned) against {pluralize(
              @stack_result.cves_scanned,
              "mirrored cve.now critical",
              "mirrored cve.now criticals"
            )}
            · {format_int(@stack_result.kev_match_count)} KEV · {format_int(
              @stack_result.unfixed_match_count
            )} unfixed
            · {pluralize(@stack_result.cleared_count, "patched pin", "patched pins")} cleared
          </span>
        </div>

        <div :if={@stack_result.cleared_count > 0} class="pbt-related-fixes">
          <h3>Cleared as Patched ({format_int(@stack_result.cleared_count)})</h3>
          <% {visible_cleared, extra_cleared} = Format.split_tags(@stack_result.cleared_packages, 4) %>
          <div class="pbt-pill-group">
            <span :for={c <- visible_cleared} class="pbt-badge pbt-badge--good">
              {c.package}@{c.installed_version} safe vs {c.cve_id}
            </span>
            <details :if={extra_cleared != []} class="pbt-more-tags">
              <summary class="pbt-mini-pill">+{format_int(length(extra_cleared))}</summary>
              <div class="pbt-more-tags__list">
                <span :for={c <- extra_cleared} class="pbt-badge pbt-badge--good">
                  {c.package}@{c.installed_version} safe vs {c.cve_id}
                </span>
              </div>
            </details>
          </div>
        </div>

        <div :if={@matches_paging.total > 0} class="pbt-table-wrap pbt-table-scroll">
          <table class="pbt-table">
            <thead>
              <tr>
                <th>Advisory</th>
                <th>Installed → Fix</th>
                <th>Severity / Signals</th>
                <th>Fix Status</th>
                <th>Patchbay Thread</th>
              </tr>
            </thead>
            <tbody>
              <tr :for={m <- @matches_paging.items}>
                <td>
                  <a href={m.patchbay_path} class="pbt-svc-cell">
                    <strong class="pbt-mono" title={m.id}>{m.id}</strong>
                    <span title={m.title}>{m.title}</span>
                  </a>
                </td>
                <td>
                  <% {shown_details, extra_details} = Format.split_tags(m.matched_details, 4) %>
                  <div class="pbt-pill-group">
                    <span
                      :for={d <- shown_details}
                      class="pbt-upgrade-pill"
                      title={format_upgrade_pill(d)}
                    >
                      {format_upgrade_pill(d)}
                    </span>
                    <details :if={extra_details != []} class="pbt-more-tags">
                      <summary class="pbt-mini-pill">+{format_int(length(extra_details))}</summary>
                      <div class="pbt-more-tags__list">
                        <span
                          :for={d <- extra_details}
                          class="pbt-upgrade-pill"
                          title={format_upgrade_pill(d)}
                        >
                          {format_upgrade_pill(d)}
                        </span>
                      </div>
                    </details>
                  </div>
                </td>
                <td>
                  <div class="pbt-pill-group">
                    <span :if={m.exploited} class="pbt-badge pbt-badge--critical">
                      {if Format.valid_iso_date(m.kev_due_date),
                        do: "KEV due #{Format.valid_iso_date(m.kev_due_date)}",
                        else: "KEV"}
                    </span>
                    <span :if={m.score} class="pbt-badge pbt-badge--amber">
                      CVSS {IncidentHTML.score_text(m.score)}
                    </span>
                    <span
                      :if={is_map(m.ssvc) and m.ssvc["automatable"] == "yes"}
                      class="pbt-badge pbt-badge--critical"
                    >
                      SSVC AUTOMATABLE
                    </span>
                    <span :for={cwe <- Enum.take(m.cwe || [], 2)} class="pbt-mini-pill" title={cwe}>
                      {cwe}
                    </span>
                  </div>
                </td>
                <td>
                  <span :if={m.fix_available} class="pbt-badge pbt-badge--good">FIX OUT</span>
                  <span :if={!m.fix_available} class="pbt-badge pbt-badge--critical">NO FIX YET</span>
                </td>
                <td>
                  <a href={m.patchbay_path} class="pbt-row-link">
                    Open mitigations ({format_int(m.reply_count)}) →
                  </a>
                </td>
              </tr>
            </tbody>
          </table>
        </div>
        <nav
          :if={@matches_paging.pages > 1}
          class="pbt-catalog-foot"
          aria-label="Dependency matches pagination"
        >
          <span class="pbt-mono pbt-muted">
            {Format.showing_summary(@matches_paging)} · Page {format_int(@matches_paging.page)} of {format_int(
              @matches_paging.pages
            )}
          </span>
          <div class="pbt-pill-group">
            <button
              type="button"
              class="pbt-btn pbt-btn--ghost"
              phx-click="paginate_validate"
              phx-value-section="matches"
              phx-value-page={@matches_paging.page - 1}
              disabled={@matches_paging.page <= 1}
            >
              ← Prev
            </button>
            <button
              type="button"
              class="pbt-btn pbt-btn--ghost"
              phx-click="paginate_validate"
              phx-value-section="matches"
              phx-value-page={@matches_paging.page + 1}
              disabled={@matches_paging.page >= @matches_paging.pages}
            >
              Next →
            </button>
          </div>
        </nav>
      </div>
    </section>
    """
  end

  defp probe_summary_cards(result) do
    pricing = Map.get(result, :pricing) || %{}

    []
    |> maybe_add_pricing_cards("x402", pricing[:x402])
    |> maybe_add_pricing_cards("MPP", pricing[:mpp])
    |> maybe_add_cors_card(result.cors)
  end

  defp maybe_add_pricing_cards(cards, _prefix, nil), do: cards

  defp maybe_add_pricing_cards(cards, prefix, p) do
    cards ++
      [
        %{
          label: "#{prefix} Price",
          value: pricing_amount(p),
          sub: p.rail_label
        },
        %{
          label: "#{prefix} Recipient",
          value: short_recipient(p.recipient),
          sub: format_timeout(p)
        }
      ]
  end

  defp maybe_add_cors_card(cards, %{tested?: true} = cors) do
    status_text = if cors.preflight_status, do: "HTTP #{cors.preflight_status}", else: "Error"
    verdict = if cors.preflight_ok, do: "Browser-ready", else: "Preflight failed"

    cards ++
      [%{label: "CORS Preflight", value: "#{status_text} · #{verdict}", sub: cors.allow_origin}]
  end

  defp maybe_add_cors_card(cards, _cors), do: cards

  defp pricing_amount(p) do
    cond do
      is_binary(p.amount_display) and String.trim(p.amount_display) != "" -> p.amount_display
      not is_nil(p.raw_amount) -> to_string(p.raw_amount)
      true -> "Not specified"
    end
  end

  defp short_recipient(addr) when is_binary(addr) and byte_size(addr) > 16,
    do: String.slice(addr, 0, 8) <> "…" <> String.slice(addr, -6, 6)

  defp short_recipient(addr) when is_binary(addr) and addr != "", do: addr
  defp short_recipient(_other), do: "Not specified"

  defp format_timeout(%{timeout_seconds: s}) when is_integer(s) and s >= 0,
    do: "maxTimeout #{format_duration_seconds(s)}"

  defp format_timeout(%{ttl_seconds: s}) when is_integer(s) and s >= 0,
    do: "expires in #{format_duration_seconds(s)}"

  defp format_timeout(_other), do: nil

  defp format_duration_seconds(s) when s >= 86_400 do
    days = div(s, 86_400)
    hours = div(rem(s, 86_400), 3_600)
    if hours > 0, do: "#{format_int(days)}d #{hours}h", else: "#{format_int(days)}d"
  end

  defp format_duration_seconds(s) when s >= 3_600 do
    hours = div(s, 3_600)
    mins = div(rem(s, 3_600), 60)
    if mins > 0, do: "#{format_int(hours)}h #{mins}m", else: "#{format_int(hours)}h"
  end

  defp format_duration_seconds(s) when s >= 60 do
    mins = div(s, 60)
    secs = rem(s, 60)
    if secs > 0, do: "#{format_int(mins)}m #{secs}s", else: "#{format_int(mins)}m"
  end

  defp format_duration_seconds(s), do: "#{format_int(s)}s"

  defp format_int(n) when is_integer(n),
    do: n |> Integer.to_string() |> RegentFormat.add_delimiters()

  defp format_int(other), do: to_string(other)

  defp pluralize(1, singular, _plural), do: "1 #{singular}"
  defp pluralize(n, _singular, plural), do: "#{format_int(n)} #{plural}"

  defp validate_cli_snippet(url, method, body) do
    base = "regents call patchbay_validate_endpoint --scope patchbay -a url=#{url}"
    with_method = if method == "GET", do: base, else: "#{base} --method #{method}"

    with_body =
      if method == "POST" and is_binary(body) and String.trim(body) != "",
        do: "#{with_method} --body '#{String.trim(body)}'",
        else: with_method

    with_body <> " --json"
  end

  # Among higher semantic versions, every fix on the installed major.minor
  # precedes all fixes on later branches. Preserve the advisory's spelling.
  defp recommended_fix(installed, fixes) when is_binary(installed) and is_list(fixes) do
    higher =
      for {:ok, current} <- [Version.parse(installed)],
          fix <- fixes,
          is_binary(fix),
          {:ok, candidate} <- [Version.parse(fix)],
          Version.compare(candidate, current) == :gt,
          do: {candidate, fix}

    case Enum.min_by(higher, &elem(&1, 0), Version, fn -> nil end) do
      nil -> List.last(fixes)
      {_version, fix} -> fix
    end
  end

  defp recommended_fix(_installed, fixes), do: List.last(fixes || [])

  defp format_upgrade_pill(detail) do
    base =
      if detail.installed_version,
        do: "#{detail.name}@#{detail.installed_version}",
        else: detail.name

    case recommended_fix(detail.installed_version, detail.fixed_versions) do
      nil -> base
      fix -> "#{base} → fix #{fix}"
    end
  end

  defp verdict_badge(:pass), do: "pbt-badge--good"
  defp verdict_badge(:warn), do: "pbt-badge--amber"
  defp verdict_badge(_fail), do: "pbt-badge--critical"
end
