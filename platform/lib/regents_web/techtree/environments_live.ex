defmodule RegentsWeb.Techtree.EnvironmentsLive do
  @moduledoc """
  Two-Sided Techtree Frontier RL Environment Exchange at `/techtree/environments`.

  Surfaces live COGS-free `exchange_card.json` telemetry for Frontier ZPD Self-Play
  packs, Privacy-Preserving Trace Refinery packs, and 4-Layer Harness Uplift +
  Continuous Micro-RSI packages.
  """

  use RegentsWeb, :live_view

  import RegentsWeb.Techtree.Components.Marketing, only: [opening: 1]

  alias RegentsWeb.Techtree.{FrontierExchange, Layouts}

  @tabs [
    %{id: "all", label: "All Certified Packs"},
    %{id: "frontier_self_play", label: "Frontier Self-Play (2F)"},
    %{id: "trace_refinery", label: "Privacy Trace Refinery (2C)"},
    %{id: "harness_uplift", label: "Diffusion Harness + RSI (1A/1C)"}
  ]

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     assign(socket,
       page_title: "Frontier Environment Exchange · Techtree",
       summary: FrontierExchange.summary(),
       catalog_sha256: FrontierExchange.sha256(),
       category: "all",
       tabs: @tabs,
       packs: FrontierExchange.packs("all")
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    category =
      case params["category"] do
        cat when cat in ["all", "frontier_self_play", "trace_refinery", "harness_uplift"] -> cat
        _other -> "all"
      end

    {:noreply, assign(socket, category: category, packs: FrontierExchange.packs(category))}
  end

  @impl true
  def handle_event("select_category", %{"category" => category}, socket)
      when category in ["all", "frontier_self_play", "trace_refinery", "harness_uplift"] do
    {:noreply, push_patch(socket, to: category_path(category))}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  defp category_path("all"), do: "/techtree/environments"
  defp category_path(category), do: "/techtree/environments?category=#{category}"

  @doc "Full Markdown representation served when `/techtree/environments` is fetched with `Accept: text/markdown`."
  @spec markdown() :: String.t()
  def markdown, do: FrontierExchange.markdown()

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.page wide flush>
      <.opening
        id="exchange-opening"
        eyebrow="Uplift Factory 2.0 · Two-Sided Diffusion &amp; Training Exchange"
        title="Frontier RL Environment Exchange"
        line="Audited Diffusion-to-Frontier-Self-Play infrastructure: license red-team-certified Harbor &amp; OpenEnv packs calibrated to frontier pass-rate bands, or run 4-layer Harness Uplift and Continuous Micro-RSI."
        more="Every synthetic or trace-refined task clears our 4-stage Adversarial Verifier Red-Team Fortress (oracle 100%, nop 0%, zero shortcut exploits, AutoFA clean, zero raw PII leaks) before publication."
        shape={2}
        icon="layers"
        book_call={false}
      >
        <:actions>
          <a
            id="exchange-download-json"
            class="rg-button rg-button--primary"
            href="/techtree/environments.json?download=1"
            download="techtree-frontier-exchange.json"
          >
            Download Exchange JSON
          </a>
          <Regent.Primitives.copy_button
            id="exchange-copy-json"
            variant="secondary"
            url="/techtree/environments.json"
          >
            Copy Exchange JSON
          </Regent.Primitives.copy_button>
          <Regent.Primitives.copy_button
            id="exchange-copy-markdown"
            variant="secondary"
            url="/techtree/environments.md"
          >
            Copy as Markdown
          </Regent.Primitives.copy_button>
          <a
            id="exchange-scope-environments"
            class="rg-button rg-button--secondary"
            href="/techtree/services/environments"
          >
            Order Custom Environment
          </a>
        </:actions>
      </.opening>

      <section
        id="exchange-telemetry"
        class="mk-section proc-section"
        aria-labelledby="exchange-telemetry-heading"
      >
        <h2 id="exchange-telemetry-heading" class="visually-hidden">
          Exchange verification summary
        </h2>

        <dl class="proc-meta" dir="ltr" aria-label="Exchange certification telemetry">
          <div class="proc-meta__item">
            <dt>Certified Packs</dt>
            <dd>
              {@summary["certified_packs"]} packs · {@summary["certified_tasks"]} executable tasks
            </dd>
          </div>
          <div class="proc-meta__item">
            <dt>Soundness Invariant</dt>
            <dd>Oracle {@summary["oracle_pass_rate"]} · Nop {@summary["nop_pass_rate"]}</dd>
          </div>
          <div class="proc-meta__item">
            <dt>Red-Team Fortress</dt>
            <dd>
              {@summary["red_team_hacks_found"]} hacks found ({@summary["red_team_probes_per_task"]}+ probes/task)
            </dd>
          </div>
          <div class="proc-meta__item">
            <dt>Privacy Firewall</dt>
            <dd>{@summary["raw_pii_leaks"]} raw PII / secret leaks</dd>
          </div>
          <div class="proc-meta__item">
            <dt>Catalog SHA-256</dt>
            <dd class="proc-meta__digest">{String.slice(@catalog_sha256, 0, 16)}…</dd>
          </div>
        </dl>

        <div class="proc-meta" aria-label="Two-sided exchange architecture">
          <article class="proc-meta__item" id="exchange-side-diffusion">
            <dt>Diffusion Side · Path 1A &amp; 1C</dt>
            <dd>
              <strong>4-Layer Harness Uplift + Continuous Micro-RSI + Local Distillation.</strong>
              Co-optimizes <code>SKILL.md</code>, AST-audited offline <code>scripts/</code>
              offload,
              MCP tool schemas, and Cloak guardrails. Emits signed PR packages (never silent
              production edits) and compiles verified frontier trajectories into 0-prompt-token
              local/mobile specialists.
            </dd>
          </article>
          <article class="proc-meta__item" id="exchange-side-training">
            <dt>Training Side · Path 2C &amp; 2F</dt>
            <dd>
              <strong>Privacy Trace Refinery + Frontier ZPD Self-Play Curriculum.</strong>
              Turns real production failures into structurally isomorphic, zero-leak Harbor 0.28.0
              &amp; Hugging Face OpenEnv tasks, then ratchets saturated benchmarks upward into the
              15%–65% frontier learning band under Epistemic SplitFirewall holdout rotation.
            </dd>
          </article>
        </div>

        <div class="proc-bar">
          <div class="proc-tabs" role="tablist" aria-label="Filter exchange packs by track">
            <button
              :for={tab <- @tabs}
              id={"exchange-tab-#{tab.id}"}
              type="button"
              role="tab"
              aria-selected={to_string(@category == tab.id)}
              phx-click="select_category"
              phx-value-category={tab.id}
              class={["proc-tab", @category == tab.id && "proc-tab--active"]}
            >
              {tab.label}
            </button>
          </div>
          <div class="proc-meta__links">
            <a href="/api/v1/techtree/environments">REST API</a>
            <span aria-hidden="true">·</span>
            <a href="/techtree/environments.json">environments.json</a>
            <span aria-hidden="true">·</span>
            <a href="/techtree/environments.md">environments.md</a>
            <span aria-hidden="true">·</span>
            <a href="/techtree/procedures">Procedures Paper</a>
          </div>
        </div>

        <div id="exchange-packs-table" class="proc-prose">
          <table class="results-ledger">
            <thead>
              <tr>
                <th scope="col">Pack &amp; Track</th>
                <th scope="col">Frontier Band / Observed Lift</th>
                <th scope="col">Soundness &amp; Red-Team</th>
                <th scope="col">Gen / Splits</th>
                <th scope="col">Formats &amp; Digest</th>
              </tr>
            </thead>
            <tbody>
              <tr :for={pack <- @packs} id={"exchange-pack-#{pack["id"]}"}>
                <td>
                  <strong>
                    <a href={"/techtree/environments/#{pack["id"]}"}>{pack["title"]}</a>
                  </strong>
                  <div><code>{pack["id"]}</code> · {pack["category_label"]}</div>
                  <div>{pack["summary"]}</div>
                  <div>
                    <a href={"/techtree/environments/#{pack["id"]}"}>Inspect pack &amp; tasks →</a>
                  </div>
                </td>
                <td>
                  <strong>{pack["frontier_band_label"]}</strong>
                  <div>{pack["calibration_note"]}</div>
                </td>
                <td>
                  <div>{pack["oracle_nop_label"]}</div>
                  <div>{pack["red_team_label"]}</div>
                </td>
                <td>
                  <div>{pack["generation_label"]}</div>
                  <div>{pack["privacy_label"]}</div>
                </td>
                <td>
                  <div>{pack["formats_label"]}</div>
                  <div><code>{pack["sha256_short"]}</code></div>
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      </section>
    </Layouts.page>
    """
  end
end
