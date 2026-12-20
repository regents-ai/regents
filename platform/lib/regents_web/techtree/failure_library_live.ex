defmodule RegentsWeb.Techtree.FailureLibraryLive do
  @moduledoc """
  Public & tenant-aware Techtree Failure Library & AST-Audited Detector
  Registry at `/techtree/failures`.

  Powered by pinned `NVIDIA/AutoFA` (Apache-2.0 code; CC-BY-4.0 docs, prompts,
  and taxonomy) and Scale AI's 53-leaf Interaction-Centric Agent Failure
  Taxonomy (`arXiv:2607.28802`, CC-BY-4.0).
  """

  use RegentsWeb, :live_view

  import RegentsWeb.Techtree.Components.Marketing, only: [opening: 1]

  alias Regent.Primitives
  alias RegentsWeb.Account.Identity
  alias RegentsWeb.Techtree.{FailureLibraryController, Format, Layouts}

  @families [
    %{id: "all", label: "All Families (53 leaves)"},
    %{id: "model", label: "Model (MOD-*)"},
    %{id: "environment", label: "Environment (ENV-*)"},
    %{id: "grader", label: "Grader & Cheating (GRD-*)"},
    %{id: "external", label: "External & Infra (EXT-*)"}
  ]

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     assign(socket,
       page_title: "Failure Library & Detectors · Techtree",
       fault_family: "all",
       query: "",
       families: @families,
       cards: [],
       detectors: [],
       total_cards: 0,
       total_detectors: 0
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    family = normalize_family(params["fault_family"])
    q = String.trim(params["q"] || "")
    actor = safe_human_actor(socket)

    all_cards = FailureLibraryController.list_cards(%{}, actor)
    all_detectors = FailureLibraryController.list_detectors(%{}, actor)

    cards =
      FailureLibraryController.filter_cards_list(
        all_cards,
        %{"fault_family" => family, "q" => q}
      )

    detectors =
      FailureLibraryController.filter_detectors_list(
        all_detectors,
        %{"q" => q}
      )

    {:noreply,
     assign(socket,
       fault_family: family,
       query: q,
       cards: cards,
       detectors: detectors,
       total_cards: length(all_cards),
       total_detectors: length(all_detectors)
     )}
  end

  @impl true
  def handle_event("select_family", %{"family" => family}, socket) do
    normalized = normalize_family(family)
    {:noreply, push_patch(socket, to: filter_path(normalized, socket.assigns.query))}
  end

  def handle_event("search", %{"q" => q}, socket) when is_binary(q) do
    {:noreply, push_patch(socket, to: filter_path(socket.assigns.fault_family, String.trim(q)))}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  defp normalize_family(f) when f in ["all", "model", "environment", "grader", "external"], do: f
  defp normalize_family(_), do: "all"

  defp filter_path("all", ""), do: "/techtree/failures"
  defp filter_path(family, ""), do: "/techtree/failures?fault_family=#{family}"

  defp filter_path("all", q),
    do: "/techtree/failures?" <> URI.encode_query(%{"q" => q})

  defp filter_path(family, q),
    do: "/techtree/failures?" <> URI.encode_query(%{"fault_family" => family, "q" => q})

  defp safe_human_actor(%{assigns: %{access_context: _}} = socket),
    do: Identity.human_actor(socket)

  defp safe_human_actor(_socket), do: nil

  defp severity_tone("critical"), do: "danger"
  defp severity_tone("high"), do: "warning"
  defp severity_tone("medium"), do: "info"
  defp severity_tone(_), do: "neutral"

  defp lane_href("environments"), do: "/techtree/services/environments"
  defp lane_href("evals"), do: "/techtree/services/evals"
  defp lane_href("models"), do: "/techtree/services/models"
  defp lane_href(_), do: "/techtree/services/skills"

  defp lane_cta("environments"), do: "Fix via Environment Uplift"
  defp lane_cta("evals"), do: "Audit via Eval Suite"
  defp lane_cta("models"), do: "Escalate to Model Uplift"
  defp lane_cta(_), do: "Fix via Skill Uplift"

  defp rate_pct(val) when is_number(val),
    do: "#{Format.fixed(Format.clamp_pct(val * 100.0), 1)}%"

  defp rate_pct(_), do: "—"

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.page wide flush>
      <.opening
        id="failures-opening"
        eyebrow="Techtree · Automated Failure Analysis (NVIDIA AutoFA)"
        title="Agent Failure Library &amp; Audited Detectors"
        line="Inspect recurring agent failure modes across Scale AI's 53-leaf Interaction-Centric Taxonomy (Model, Environment, Grader, External) paired with statically audited Python regression detectors and direct Techtree uplift remediation routes."
        more="Diagnose your own Harbor, NeMo Gym, nemo-relay, or Verifiers traces permissionlessly via POST /api/v1/techtree/trace-diagnosis ($1.00 classify / $5.00 discover across Base x402, Tempo MPP, Stripe MPP, and Stripe Checkout)."
        shape={2}
        icon="shield"
        book_call={false}
      >
        <:actions>
          <a
            id="failures-api-discovery"
            class="rg-button rg-button--primary"
            href="/api/v1/techtree/trace-diagnosis"
          >
            Inspect Trace Diagnosis API ($1 / $5)
          </a>
          <a
            id="failures-json-feed"
            class="rg-button rg-button--secondary"
            href="/api/v1/techtree/failures"
          >
            Failures JSON API
          </a>
          <a
            id="failures-detectors-feed"
            class="rg-button rg-button--secondary"
            href="/api/v1/techtree/detectors"
          >
            Detectors JSON API
          </a>
        </:actions>
      </.opening>

      <section
        id="failures-summary"
        class="mk-section proc-section"
        aria-labelledby="failures-summary-heading"
      >
        <h2 id="failures-summary-heading" class="visually-hidden">Failure Library metrics</h2>
        <dl class="proc-meta" dir="ltr" aria-label="Failure Library coverage">
          <div class="proc-meta__item">
            <dt>Taxonomy Coverage</dt>
            <dd>53 leaves · 4 fault families</dd>
          </div>
          <div class="proc-meta__item">
            <dt>Published Failure Cards</dt>
            <dd>{@total_cards}</dd>
          </div>
          <div class="proc-meta__item">
            <dt>AST-Audited Detectors</dt>
            <dd>{@total_detectors}</dd>
          </div>
          <div class="proc-meta__item">
            <dt>Self-Serve Pricing</dt>
            <dd>$1.00 classify · $5.00 discover</dd>
          </div>
        </dl>
      </section>

      <section
        id="failures-controls"
        class="mk-section proc-section"
        aria-label="Filter failure cards"
      >
        <div class="project-download__action">
          <button
            :for={fam <- @families}
            id={"family-tab-#{fam.id}"}
            type="button"
            phx-click="select_family"
            phx-value-family={fam.id}
            class={
              if @fault_family == fam.id,
                do: "rg-button rg-button--primary",
                else: "rg-button rg-button--secondary"
            }
          >
            {fam.label}
          </button>
        </div>

        <form
          id="failures-search-form"
          phx-submit="search"
          class="project-form"
          style="margin-top: 1rem;"
        >
          <div class="rg-field">
            <label for="failures-search-input">Search by leaf code, harness, benchmark, or symptom</label>
            <input
              id="failures-search-input"
              type="search"
              name="q"
              value={@query}
              placeholder="e.g. GRD-L01, harbor, tool loop, timeout"
              class="rg-input"
            />
          </div>
          <button type="submit" class="rg-button rg-button--secondary">Filter</button>
        </form>
      </section>

      <section
        id="failures-cards"
        class="mk-section proc-section"
        aria-labelledby="failures-cards-heading"
      >
        <h2 id="failures-cards-heading">Failure Cards ({length(@cards)})</h2>

        <p :if={@cards == []} class="project-note">
          No failure cards matched the current filter.
        </p>

        <div class="account-stack">
          <article :for={card <- @cards} id={"failure-card-#{card.id}"} class="account-panel">
            <div class="project-verdict__head">
              <h3>
                <code>{card.leaf_code}</code> · {card.title}
              </h3>
              <Primitives.status tone={severity_tone(card.severity)}>
                {String.upcase(card.severity)}
              </Primitives.status>
              <Primitives.status tone="neutral">
                {String.capitalize(card.fault_family)}
              </Primitives.status>
              <Primitives.status :if={card.visibility == "private"} tone="info">
                Private
              </Primitives.status>
            </div>

            <p class="project-goal">{card.summary_md}</p>

            <dl class="project-facts project-facts--row">
              <div>
                <dt>Harness</dt>
                <dd><code>{card.harness}</code></dd>
              </div>
              <div>
                <dt>Benchmark</dt>
                <dd>{card.benchmark}</dd>
              </div>
              <div>
                <dt>Observed Rate</dt>
                <dd>{rate_pct(card.observed_rate)} (n={Format.int(card.sample_size)})</dd>
              </div>
              <div>
                <dt>Cheating Preflight</dt>
                <dd><code>{card.cheating_status}</code></dd>
              </div>
            </dl>

            <div class="project-download__action">
              <a href={lane_href(card.recommended_lane)} class="rg-button rg-button--secondary">
                {lane_cta(card.recommended_lane)} →
              </a>
            </div>
          </article>
        </div>
      </section>

      <section
        id="failures-detectors"
        class="mk-section proc-section"
        aria-labelledby="failures-detectors-heading"
      >
        <h2 id="failures-detectors-heading">
          Statically Audited Python Detectors ({length(@detectors)})
        </h2>
        <p class="project-note">
          Every stored detector passes a strict stdlib import allowlist and forbidden-builtin
          static check before storage and is bound by SHA-256.
        </p>

        <div class="account-stack">
          <article :for={det <- @detectors} id={"detector-#{det.id}"} class="account-panel">
            <div class="project-verdict__head">
              <h3>
                <code>{det.leaf_code}</code> · {det.name}
              </h3>
              <Primitives.status
                :if={is_number(det.f1_score) and det.f1_score > 0.0}
                tone="success"
              >
                F1 {rate_pct(det.f1_score)}
              </Primitives.status>
              <Primitives.status
                :if={not is_number(det.f1_score) or det.f1_score <= 0.0}
                tone="neutral"
              >
                Unscored
              </Primitives.status>
            </div>
            <p class="project-note">{det.description}</p>
            <p class="project-note">
              SHA-256: <code>{String.slice(det.source_sha256, 0, 16)}…</code>
            </p>
            <pre class="tt-quickstart__pre" dir="ltr"><code>{det.source_code}</code></pre>
          </article>
        </div>
      </section>

      <section id="failures-attribution" class="mk-section proc-section">
        <p class="project-note">
          Powered by pinned
          <a href="https://github.com/NVIDIA/AutoFA" rel="noopener noreferrer" target="_blank">
            NVIDIA AutoFA
          </a>
          (Apache-2.0 code; CC-BY-4.0 docs, prompts &amp; taxonomy; commit <code>70980d4e</code>)
          and Scale AI's Interaction-Centric Agent Failure Taxonomy v1 (<code>arXiv:2607.28802</code>,
          CC-BY-4.0). Live credentials and private keys are automatically blocked before payment
          (or redacted when <code>scrub_secrets: true</code> is explicitly opted in).
        </p>
      </section>
    </Layouts.page>
    """
  end
end
