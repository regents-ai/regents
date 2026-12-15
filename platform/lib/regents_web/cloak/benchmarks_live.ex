defmodule RegentsWeb.Cloak.BenchmarksLive do
  @moduledoc """
  Public Cloak Benchmarks explorer (`/cloak/benchmarks`) and Pratik-style
  Machine Showcase view (`/cloak/benchmarks/:id`).

  Lets visitors filter hardware-matched local AI benchmarks by chip, RAM, OS,
  task category, model, and trust tier, inspect Ed25519-signed receipts, and
  download crisp 1200×630 X cards or full showcase PNG posters.
  """

  use RegentsWeb, :live_view

  alias Regents.Cloak.Benchmarks
  alias RegentsWeb.{Cloak, PublicDocuments}
  alias RegentsWeb.Cloak.{BenchmarksCard, CloakLive}
  alias RegentsWeb.Components.Marketing

  @category_labels %{
    "generation_speed" => "Generation speed",
    "tool_calling" => "Tool calling",
    "coding_agent" => "Coding agent",
    "transcription" => "Transcription",
    "embeddings" => "Embeddings",
    "vision" => "Vision",
    "reasoning" => "Reasoning",
    "custom" => "Custom"
  }

  @tier_options [
    {"", "Verified & reference (default)"},
    {"community_corroborated", "Community corroborated (3+ signers)"},
    {"cloak_signed", "Cloak signed"},
    {"curated_reference", "Curated reference"},
    {"self_reported", "Self reported (opt-in)"},
    {"all", "All tiers"}
  ]

  @cli_quickstart """
                  # Run pinned offline suites locally (0 bytes leave your machine)
                  cloak bench run --suite speed-mem-v1 --model <model-id> --out bench.json
                  cloak bench run --suite tool-call-v1 --model <model-id> --out tool-bench.json

                  # List, inspect, and verify local receipts before sharing
                  cloak bench list
                  cloak bench inspect bench.json
                  cloak bench verify bench.json

                  # Opt-in signed submission to regents.sh/cloak/benchmarks (requires --yes)
                  cloak bench submit bench.json --yes
                  """
                  |> String.trim()

  @impl true
  def mount(_params, _session, socket) do
    socket =
      socket
      |> assign(
        cloak_github_stars: Cloak.github_stars(),
        checksums: Cloak.release_checksums(),
        board: nil,
        filters: %{},
        featured_machines: [],
        active_machine: nil,
        profile: nil,
        markdown: "",
        export_json: "",
        receipt_open: false,
        json_open: false,
        tier_options: @tier_options,
        cli_quickstart: @cli_quickstart,
        suites: Benchmarks.suites()
      )
      |> maybe_refresh_cloak_stars()

    {:ok, socket}
  end

  @impl true
  def handle_params(params, _uri, %{assigns: %{live_action: :index}} = socket) do
    pool = Benchmarks.list_all_submissions()
    board = Benchmarks.aggregate_leaderboard(pool, params)
    featured = Benchmarks.featured_machines(pool)
    selected_slug = params["machine"]

    active_machine =
      Enum.find(featured, List.first(featured), &(&1.machine_slug == selected_slug))

    markdown =
      if has_active_filters?(board.filters) do
        BenchmarksCard.index_markdown(pool)
      else
        BenchmarksCard.index_markdown(board, featured)
      end

    socket =
      socket
      |> assign(PublicDocuments.page("/cloak/benchmarks"))
      |> assign(
        board: board,
        filters: board.filters,
        featured_machines: featured,
        active_machine: active_machine,
        profile: nil,
        markdown: markdown,
        export_json: if(active_machine, do: BenchmarksCard.export_json(active_machine), else: ""),
        json_open: false
      )

    {:noreply, socket}
  end

  def handle_params(%{"id" => id}, _uri, %{assigns: %{live_action: :show}} = socket) do
    case Benchmarks.machine_profile(id) do
      {:ok, raw_profile} ->
        profile = Benchmarks.hydrate_profile_receipt(raw_profile)
        card_url = PublicDocuments.url(profile.card_png_url)

        socket =
          socket
          |> assign(
            page_title: "Cloak · Benchmarks · #{profile.machine_title}",
            page_description: "#{profile.headline_banner} #{profile.subtitle}.",
            share_image: %{
              url: card_url,
              size: {1200, 630},
              alt: "#{profile.headline_banner} — #{profile.subtitle}"
            },
            profile: profile,
            active_machine: profile,
            markdown: BenchmarksCard.machine_markdown(profile),
            export_json: BenchmarksCard.export_json(profile),
            receipt_open: false,
            json_open: false
          )

        {:noreply, socket}

      {:error, :not_found} ->
        raise RegentsWeb.NotFoundError
    end
  end

  @impl true
  def handle_event("filter", params, socket) do
    query =
      params
      |> Map.take(["chip", "ram_gib", "os", "category", "model", "tier", "machine"])
      |> Enum.reject(fn {_k, v} -> v in [nil, "", "all"] end)
      |> Map.new()

    target =
      if map_size(query) == 0 do
        ~p"/cloak/benchmarks"
      else
        "/cloak/benchmarks?" <> URI.encode_query(query)
      end

    {:noreply, push_patch(socket, to: target, replace: true)}
  end

  def handle_event("reset_filters", _params, socket) do
    {:noreply, push_patch(socket, to: ~p"/cloak/benchmarks", replace: true)}
  end

  def handle_event("select_machine", %{"slug" => slug}, socket) do
    case Enum.find(socket.assigns.featured_machines, &(&1.machine_slug == slug)) do
      nil ->
        {:noreply, socket}

      machine ->
        {:noreply,
         assign(socket,
           active_machine: machine,
           export_json: BenchmarksCard.export_json(machine),
           json_open: false
         )}
    end
  end

  def handle_event("toggle_receipt", _params, socket) do
    {:noreply, assign(socket, :receipt_open, not socket.assigns.receipt_open)}
  end

  def handle_event("toggle_json", _params, socket) do
    {:noreply, assign(socket, :json_open, not socket.assigns.json_open)}
  end

  @impl true
  def handle_async(:cloak_github_stars, {:ok, {:ok, count}}, socket) do
    {:noreply, assign(socket, :cloak_github_stars, count)}
  end

  def handle_async(:cloak_github_stars, _result, socket), do: {:noreply, socket}

  defp maybe_refresh_cloak_stars(socket) do
    if connected?(socket) and not Cloak.github_stars_fresh?() do
      start_async(socket, :cloak_github_stars, fn -> Cloak.refresh_github_stars() end)
    else
      socket
    end
  end

  defp category_label(cat), do: Map.get(@category_labels, cat, String.capitalize(to_string(cat)))

  defp has_active_filters?(filters) do
    Enum.any?(
      [filters.chip, filters.ram_gib, filters.os, filters.category, filters.model, filters.tier],
      &(not is_nil(&1))
    )
  end

  defp x_share_url(profile) do
    text = "#{profile.headline_banner} — #{profile.subtitle} (Cloak Benchmarks)"
    page_url = PublicDocuments.url(profile.permalink)

    "https://x.com/intent/tweet?" <> URI.encode_query(%{"text" => text, "url" => page_url})
  end

  defp share_permalink(profile), do: PublicDocuments.url(profile.permalink)

  defp tier_modifier("community_corroborated"), do: "corroborated"
  defp tier_modifier("cloak_signed"), do: "signed"
  defp tier_modifier("curated_reference"), do: "reference"
  defp tier_modifier(_), do: "self"

  defp plural(1, singular), do: "1 #{singular}"
  defp plural(count, singular), do: "#{count} #{singular}s"

  # --- Render: Index (`/cloak/benchmarks`) ---

  @impl true
  def render(%{live_action: :index} = assigns) do
    ~H"""
    <div id="cloak-benchmarks-index" data-marketing-page phx-hook="MarketingPage">
      <Marketing.symbols />
      <a class="skip" href="#main">Skip to content</a>

      <Marketing.bar
        current="cloak"
        cta_label="Download for Mac"
        cta_href={Cloak.download_page_path()}
        cta_brand
      >
        <:actions>
          <CloakLive.github_stars_link stars={@cloak_github_stars} />
        </:actions>
      </Marketing.bar>
      <Marketing.sheet
        cta_label="Download for Mac"
        cta_href={Cloak.download_page_path()}
        cta_brand
      />

      <main id="main" class="product-main cloak-marketing-main">
        <section class="cloak cb-shell" aria-labelledby="cloak-benchmarks-heading">
          <nav class="cg-crumbs" aria-label="Breadcrumb">
            <ol>
              <li><.link navigate={~p"/cloak"}>Cloak</.link></li>
              <li><span aria-current="page">Benchmarks</span></li>
            </ol>
          </nav>

          <header class="cb-hero">
            <p class="cloak-pill">Regents Cloak · Hardware Benchmarks · cloak-bench/1</p>
            <h1 id="cloak-benchmarks-heading" class="cb-title">
              What runs best on your machine?
            </h1>
            <p class="cb-lede">
              Real local AI speed, tool-calling accuracy, and peak memory across Apple Silicon, Windows, and Linux — verified with optional Ed25519 Cloak receipts and IQR outlier quarantine.
            </p>

            <div class="cb-top-actions">
              <Regent.Primitives.copy_button
                id="cloak-benchmarks-copy-md"
                text={@markdown}
                variant="quiet"
              >
                Copy for Agent
              </Regent.Primitives.copy_button>
              <a
                href="/cloak/benchmarks.md"
                target="_blank"
                rel="noopener noreferrer"
                class="rg-button rg-button--quiet"
              >
                <span class="rg-button__label">View as Markdown</span>
              </a>
              <a
                href="/api/v1/cloak/benchmarks"
                target="_blank"
                rel="noopener noreferrer"
                class="rg-button rg-button--quiet"
              >
                <span class="rg-button__label">JSON API</span>
              </a>
              <.link navigate={~p"/cloak/download"} class="rg-button rg-button--primary">
                <span class="rg-button__label">Run in Cloak</span>
              </.link>
            </div>

            <dl class="cb-stats" aria-label="Benchmark corpus summary">
              <div class="cb-stat cb-stat--primary">
                <dt>Matching groups</dt>
                <dd>{@board.stats.matching_groups}</dd>
              </div>
              <div class="cb-stat">
                <dt>Total runs</dt>
                <dd>{@board.stats.total_submissions}</dd>
              </div>
              <div class="cb-stat">
                <dt>Cloak signed</dt>
                <dd>{@board.stats.signed_submissions}</dd>
              </div>
              <div class="cb-stat">
                <dt>Corroborated (3+ keys)</dt>
                <dd>{@board.stats.corroborated_groups}</dd>
              </div>
            </dl>
          </header>

          <%!-- Featured Pratik-style Machine Showcase Card --%>
          <section
            :if={@active_machine}
            id="featured-showcase"
            class="cb-section"
            aria-labelledby="featured-showcase-heading"
          >
            <div class="cb-section__head">
              <div>
                <p class="cb-kicker">Machine Showcase Cards</p>
                <h2 id="featured-showcase-heading">One computer, every local workload</h2>
              </div>
              <div class="cb-machine-tabs" role="tablist" aria-label="Featured hardware machines">
                <button
                  :for={machine <- @featured_machines}
                  type="button"
                  role="tab"
                  aria-selected={to_string(machine.machine_slug == @active_machine.machine_slug)}
                  class={[
                    "cb-machine-tab",
                    machine.machine_slug == @active_machine.machine_slug && "cb-machine-tab--active"
                  ]}
                  phx-click="select_machine"
                  phx-value-slug={machine.machine_slug}
                >
                  <span>{machine.machine_title}</span>
                  <span class="cb-machine-tab__count">{machine.benchmark_count}</span>
                </button>
              </div>
            </div>

            <.machine_card
              profile={@active_machine}
              export_json={@export_json}
              json_open={@json_open}
              compact={true}
            />
          </section>

          <%!-- Filterable Hardware Leaderboard --%>
          <section id="leaderboard" class="cb-section" aria-labelledby="leaderboard-heading">
            <div class="cb-section__head">
              <div>
                <p class="cb-kicker">Interactive Leaderboard</p>
                <h2 id="leaderboard-heading">Filter by chip, RAM, OS, task &amp; trust tier</h2>
              </div>
              <p class="cb-section__note">
                Self-reported unsigned imports stay hidden from default medians until toggled.
              </p>
            </div>

            <form
              id="benchmark-filters"
              class="cb-filter-bar"
              phx-change="filter"
              phx-submit="filter"
            >
              <label class="cb-filter">
                <span>Chip</span>
                <select name="chip" aria-label="Filter by chip">
                  <option value="">All chips</option>
                  <option
                    :for={chip <- @board.facets.chips}
                    value={chip}
                    selected={@filters.chip == chip}
                  >
                    {chip}
                  </option>
                </select>
              </label>

              <label class="cb-filter">
                <span>RAM</span>
                <select name="ram_gib" aria-label="Filter by RAM">
                  <option value="">All RAM tiers</option>
                  <option
                    :for={ram <- @board.facets.ram_tiers}
                    value={ram}
                    selected={@filters.ram_gib == ram}
                  >
                    {ram} GB
                  </option>
                </select>
              </label>

              <label class="cb-filter">
                <span>OS</span>
                <select name="os" aria-label="Filter by operating system">
                  <option value="">All OSes</option>
                  <option
                    :for={os <- @board.facets.oses}
                    value={os}
                    selected={@filters.os == os}
                  >
                    {os}
                  </option>
                </select>
              </label>

              <label class="cb-filter">
                <span>Task</span>
                <select name="category" aria-label="Filter by task category">
                  <option value="">All tasks</option>
                  <option
                    :for={cat <- @board.facets.categories}
                    value={cat}
                    selected={@filters.category == cat}
                  >
                    {category_label(cat)}
                  </option>
                </select>
              </label>

              <label class="cb-filter">
                <span>Model</span>
                <select name="model" aria-label="Filter by model">
                  <option value="">All models</option>
                  <option
                    :for={model <- @board.facets.models}
                    value={model}
                    selected={@filters.model == model}
                  >
                    {model}
                  </option>
                </select>
              </label>

              <label class="cb-filter">
                <span>Trust tier</span>
                <select name="tier" aria-label="Filter by trust tier">
                  <option
                    :for={{val, label} <- @tier_options}
                    value={val}
                    selected={(@filters.tier || "") == val}
                  >
                    {label}
                  </option>
                </select>
              </label>

              <div :if={has_active_filters?(@filters)} class="cb-filter-reset">
                <button
                  type="button"
                  class="rg-button rg-button--quiet"
                  phx-click="reset_filters"
                >
                  <span class="rg-button__label">Reset</span>
                </button>
              </div>
            </form>

            <div :if={@board.rows == []} class="cb-empty">
              <p>No benchmark groups match the selected hardware and trust filters.</p>
              <button type="button" class="rg-button rg-button--primary" phx-click="reset_filters">
                <span class="rg-button__label">Show all verified benchmarks</span>
              </button>
            </div>

            <div :if={@board.rows != []} class="cb-table-wrap">
              <table class="cb-table">
                <thead>
                  <tr>
                    <th scope="col">Hardware</th>
                    <th scope="col">Model &amp; runtime setup</th>
                    <th scope="col">Task</th>
                    <th scope="col" class="cb-num">Median (p25–p75)</th>
                    <th scope="col" class="cb-num">Peak RAM</th>
                    <th scope="col">Evidence tier</th>
                    <th scope="col" class="cb-num">Actions</th>
                  </tr>
                </thead>
                <tbody>
                  <tr :for={row <- @board.rows}>
                    <td>
                      <div class="cb-cell-primary">{row.chip}</div>
                      <div class="cb-cell-sub">
                        {row.ram_gib} GB · {row.os}
                        <span :if={row.gpu_vram_gib}>· {row.gpu_vram_gib} GB VRAM</span>
                      </div>
                    </td>
                    <td>
                      <div class="cb-cell-primary">{row.model_display_name}</div>
                      <div class="cb-cell-sub">{row.setup_label}</div>
                    </td>
                    <td>
                      <div class="cb-cell-primary">{row.suite_used_for}</div>
                      <div class="cb-cell-sub cb-mono">{row.suite_id}</div>
                    </td>
                    <td class="cb-num">
                      <div class="cb-metric-val">{row.median_display}</div>
                      <div class="cb-cell-sub cb-mono">
                        IQR {row.iqr_display}
                        <span :if={row.quarantined_count > 0}>
                          · {plural(row.quarantined_count, "outlier")} quarantined
                        </span>
                      </div>
                    </td>
                    <td class="cb-num cb-mono">
                      <div class="cb-cell-primary">{row.median_peak_ram_gb} GB</div>
                      <div :if={row.median_ttft_ms} class="cb-cell-sub">
                        TTFT {row.median_ttft_ms} ms
                      </div>
                    </td>
                    <td>
                      <span class={"cb-tier cb-tier--#{tier_modifier(row.evidence_tier)}"}>
                        <span class="cb-tier__dot" aria-hidden="true"></span>
                        {BenchmarksCard.tier_label(row.evidence_tier)}
                      </span>
                      <div class="cb-cell-sub">
                        {plural(row.inlier_count, "run")}
                        <span :if={row.distinct_signers > 0}>
                          · {plural(row.distinct_signers, "key")}
                        </span>
                      </div>
                    </td>
                    <td class="cb-num">
                      <div class="cb-row-actions">
                        <.link
                          navigate={~p"/cloak/benchmarks/#{row.representative_id}"}
                          class="cb-row-link"
                        >
                          Card
                        </.link>
                        <a href={row.cloak_deep_link} class="cb-row-link cb-row-link--accent">
                          Run in Cloak
                        </a>
                      </div>
                    </td>
                  </tr>
                </tbody>
              </table>
            </div>
          </section>

          <%!-- How to Run & Honest Trust Boundaries --%>
          <section class="cb-section cb-bottom-grid" aria-label="How to run and trust boundaries">
            <article class="cb-panel">
              <p class="cb-kicker">100% Offline By Default</p>
              <h2>Run &amp; submit from Cloak</h2>
              <p class="cb-panel__body">
                Open <strong>Cloak → Local → Models → Benchmarks</strong>
                on macOS, Windows, or Linux, or run pinned suites directly from your terminal. Review every redacted field before sending a single byte.
              </p>
              <div class="cb-code-wrap">
                <div class="cb-code-head">
                  <span>cloak bench · bash</span>
                  <Regent.Primitives.copy_button
                    id="cloak-bench-cli-copy"
                    text={@cli_quickstart}
                    variant="quiet"
                  >
                    Copy
                  </Regent.Primitives.copy_button>
                </div>
                <pre class="cb-code"><code>{@cli_quickstart}</code></pre>
              </div>
              <ul class="cb-suite-list">
                <li :for={suite <- @suites}>
                  <span class="cb-mono cb-suite-id">{suite.id}</span>
                  <span>{suite.summary}</span>
                </li>
              </ul>
            </article>

            <article class="cb-panel">
              <p class="cb-kicker">Honest Trust Model</p>
              <h2>What a signed receipt proves — and does not</h2>
              <p class="cb-panel__body">
                Every <strong>Cloak Signed</strong>
                receipt verifies an Ed25519 signature over <code>cloak-bench/1:&lt;payload_sha256&gt;</code>, pins the suite digest, and strips local paths, secrets, IPs, and device serials automatically (blocking on any leak).
              </p>
              <ul class="cb-trust-points">
                <li>
                  <strong>Proves:</strong>
                  exact payload integrity from a distinct local signing key running a pinned suite version and non-zero wall duration.
                </li>
                <li>
                  <strong>Does not prove:</strong>
                  uncompromised client hardware or clocks — a user can always modify their own local machine.
                </li>
                <li>
                  <strong>Corroboration:</strong>
                  groups promote to <strong>Community Corroborated</strong>
                  only after 3+ distinct signing keys match hardware, model, runtime, and suite, with Tukey IQR fences quarantining outliers.
                </li>
              </ul>
              <div class="cb-panel__actions">
                <a href={Cloak.trust_boundaries_path()} class="rg-button rg-button--quiet">
                  <span class="rg-button__label">Read /docs/trust-boundaries</span>
                </a>
                <.link navigate={~p"/cloak/guides"} class="rg-button rg-button--quiet">
                  <span class="rg-button__label">Cloak Guides</span>
                </.link>
              </div>
            </article>
          </section>

          <nav class="cloak-hero__links cg-footer-links" aria-label="Cloak resources">
            <.link navigate={~p"/cloak"}>Cloak overview</.link>
            <span aria-hidden="true">·</span>
            <.link navigate={~p"/cloak/download"}>Download</.link>
            <span aria-hidden="true">·</span>
            <.link navigate={~p"/cloak/guides"}>Guides</.link>
            <span aria-hidden="true">·</span>
            <.link navigate={~p"/cloak/vs"}>Compare</.link>
            <span aria-hidden="true">·</span>
            <a href={Cloak.trust_boundaries_path()}>Trust boundaries</a>
          </nav>
        </section>

        <div class="frame cloak-marketing-footer">
          <Marketing.footer current="cloak" huge="Cloak" />
        </div>
      </main>
      <div class="visually-hidden" id="announce" role="status"></div>
    </div>
    """
  end

  # --- Render: Machine / Submission Showcase (`/cloak/benchmarks/:id`) ---

  @impl true
  def render(%{live_action: :show} = assigns) do
    ~H"""
    <div id="cloak-benchmarks-show" data-marketing-page phx-hook="MarketingPage">
      <Marketing.symbols />
      <a class="skip" href="#main">Skip to content</a>

      <Marketing.bar
        current="cloak"
        cta_label="Download for Mac"
        cta_href={Cloak.download_page_path()}
        cta_brand
      >
        <:actions>
          <CloakLive.github_stars_link stars={@cloak_github_stars} />
        </:actions>
      </Marketing.bar>
      <Marketing.sheet
        cta_label="Download for Mac"
        cta_href={Cloak.download_page_path()}
        cta_brand
      />

      <main id="main" class="product-main cloak-marketing-main">
        <section class="cloak cb-shell" aria-labelledby="machine-card-heading">
          <nav class="cg-crumbs" aria-label="Breadcrumb">
            <ol>
              <li><.link navigate={~p"/cloak"}>Cloak</.link></li>
              <li><.link navigate={~p"/cloak/benchmarks"}>Benchmarks</.link></li>
              <li><span aria-current="page">{@profile.machine_title}</span></li>
            </ol>
          </nav>

          <.machine_card
            profile={@profile}
            export_json={@export_json}
            json_open={@json_open}
            compact={false}
          />

          <%!-- Inspectable Signed Receipt Panel --%>
          <section class="cb-section" aria-labelledby="receipt-heading">
            <div class="cb-receipt-box">
              <div class="cb-receipt-box__head">
                <div>
                  <p class="cb-kicker">Cryptographic &amp; Privacy Inspection</p>
                  <h2 id="receipt-heading">Inspectable cloak-bench/1 receipt</h2>
                </div>
                <button
                  type="button"
                  class="rg-button rg-button--quiet"
                  phx-click="toggle_receipt"
                  aria-expanded={to_string(@receipt_open)}
                >
                  <span class="rg-button__label">
                    {if @receipt_open, do: "Hide receipt details", else: "Inspect receipt"}
                  </span>
                </button>
              </div>

              <dl class="cb-receipt-grid">
                <div>
                  <dt>Evidence tier</dt>
                  <dd>
                    <span class={"cb-tier cb-tier--#{tier_modifier(@profile.selected_submission.evidence_tier)}"}>
                      <span class="cb-tier__dot" aria-hidden="true"></span>
                      {BenchmarksCard.tier_label(@profile.selected_submission.evidence_tier)}
                    </span>
                  </dd>
                </div>
                <div>
                  <dt>Payload SHA-256</dt>
                  <dd class="cb-mono cb-break">{@profile.selected_submission.payload_sha256}</dd>
                </div>
                <div>
                  <dt>Signer key ID</dt>
                  <dd class="cb-mono cb-break">
                    {@profile.selected_submission.signer_key_id || "Unsigned / reference baseline"}
                  </dd>
                </div>
                <div>
                  <dt>Pinned suite digest</dt>
                  <dd class="cb-mono cb-break">{@profile.selected_submission.suite_digest_sha256}</dd>
                </div>
              </dl>

              <div :if={@receipt_open} class="cb-receipt-raw">
                <div class="cb-code-head">
                  <span>payload_canonical_json · cloak-bench/1</span>
                  <Regent.Primitives.copy_button
                    id="copy-canonical-receipt"
                    text={@profile.selected_submission.payload_canonical_json}
                    variant="quiet"
                  >
                    Copy Canonical JSON
                  </Regent.Primitives.copy_button>
                </div>
                <pre class="cb-code"><code>{@profile.selected_submission.payload_canonical_json}</code></pre>
              </div>

              <p class="cb-receipt-note">
                Signed receipts prove payload integrity from a local Ed25519 key with pinned suite metadata, not uncompromised client hardware.
                <a href={Cloak.trust_boundaries_path()}>Read full trust boundaries →</a>
              </p>
            </div>
          </section>

          <nav class="cloak-hero__links cg-footer-links" aria-label="Cloak resources">
            <.link navigate={~p"/cloak/benchmarks"}>All benchmarks</.link>
            <span aria-hidden="true">·</span>
            <.link navigate={~p"/cloak"}>Cloak overview</.link>
            <span aria-hidden="true">·</span>
            <.link navigate={~p"/cloak/download"}>Download Cloak</.link>
            <span aria-hidden="true">·</span>
            <a href={Cloak.trust_boundaries_path()}>Trust boundaries</a>
          </nav>
        </section>

        <div class="frame cloak-marketing-footer">
          <Marketing.footer current="cloak" huge="Cloak" />
        </div>
      </main>
      <div class="visually-hidden" id="announce" role="status"></div>
    </div>
    """
  end

  # --- Shared Pratik-Style Machine Showcase Card Component ---

  attr :profile, :map, required: true
  attr :export_json, :string, required: true
  attr :json_open, :boolean, required: true
  attr :compact, :boolean, default: false

  defp machine_card(assigns) do
    ~H"""
    <article class="cb-machine-card" id={"machine-card-#{@profile.machine_slug}"}>
      <header class="cb-machine-card__head">
        <div class="cb-machine-card__title-block">
          <div class="cb-machine-card__meta">
            <span class="cb-card-pill">CLOAK BENCHMARKS</span>
            <span class={"cb-tier cb-tier--#{tier_modifier(@profile.evidence_tier)}"}>
              <span class="cb-tier__dot" aria-hidden="true"></span>
              {BenchmarksCard.tier_label(@profile.evidence_tier)}
            </span>
          </div>
          <h1 :if={not @compact} id="machine-card-heading" class="cb-machine-card__banner">
            {@profile.headline_banner}
          </h1>
          <h3 :if={@compact} class="cb-machine-card__banner">
            {@profile.headline_banner}
          </h3>
          <p class="cb-machine-card__sub">{@profile.subtitle}</p>
        </div>

        <div class="cb-machine-card__actions">
          <.link
            :if={@compact}
            navigate={~p"/cloak/benchmarks/#{@profile.machine_slug}"}
            class="rg-button rg-button--primary"
          >
            <span class="rg-button__label">Open Showcase</span>
          </.link>
          <a
            href={@profile.poster_png_url}
            download={"cloak-benchmarks-#{@profile.machine_slug}-poster.png"}
            class={[
              "rg-button",
              if(@compact, do: "rg-button--quiet", else: "rg-button--primary")
            ]}
          >
            <span class="rg-button__label">Download PNG Card</span>
          </a>
          <a
            href={@profile.card_png_url}
            download={"cloak-benchmarks-#{@profile.machine_slug}-x-card.png"}
            class="rg-button rg-button--quiet"
          >
            <span class="rg-button__label">Download X Card (1200×630)</span>
          </a>
          <Regent.Primitives.copy_button
            id={"copy-x-link-#{@profile.machine_slug}"}
            text={share_permalink(@profile)}
            variant="quiet"
          >
            Copy X Share Link
          </Regent.Primitives.copy_button>
          <button
            type="button"
            class="rg-button rg-button--quiet"
            phx-click="toggle_json"
            aria-expanded={to_string(@json_open)}
          >
            <span class="rg-button__label">Export JSON</span>
          </button>
          <a
            :if={not @compact}
            href={x_share_url(@profile)}
            target="_blank"
            rel="noopener noreferrer"
            class="rg-button rg-button--quiet"
          >
            <span class="rg-button__label">Post to X</span>
          </a>
        </div>
      </header>

      <div :if={@json_open} class="cb-export-drawer">
        <div class="cb-code-head">
          <span>cloak-bench/1 · receipt export JSON</span>
          <Regent.Primitives.copy_button
            id={"copy-export-json-#{@profile.machine_slug}"}
            text={@export_json}
            variant="quiet"
          >
            Copy JSON
          </Regent.Primitives.copy_button>
        </div>
        <pre class="cb-code"><code>{@export_json}</code></pre>
      </div>

      <div class="cb-card-groups">
        <section :if={@profile.task_benchmarks != []} class="cb-card-group">
          <h4 class="cb-card-group__label">Task benchmarks</h4>
          <div class="cb-card-list">
            <div :for={row <- @profile.task_benchmarks} class="cb-card-row">
              <div class="cb-card-row__main">
                <span class="cb-card-row__model">{row.model_display_name}</span>
                <span class="cb-card-row__setup">{row.setup_label || row.engine}</span>
              </div>
              <div class="cb-card-row__used">{row.suite_used_for}</div>
              <div class="cb-card-row__ram cb-mono">{row.peak_ram_gb} GB</div>
              <div class="cb-card-row__score cb-mono">{row.headline_value}</div>
            </div>
          </div>
        </section>

        <section :if={@profile.generation_speed != []} class="cb-card-group">
          <h4 class="cb-card-group__label">Generation speed</h4>
          <div class="cb-card-list">
            <div :for={row <- @profile.generation_speed} class="cb-card-row">
              <div class="cb-card-row__main">
                <span class="cb-card-row__model">{row.model_display_name}</span>
                <span class="cb-card-row__setup">{row.setup_label || row.engine}</span>
              </div>
              <div class="cb-card-row__used cb-mono">
                {if row.ttft_ms, do: "TTFT #{row.ttft_ms} ms", else: row.suite_used_for}
              </div>
              <div class="cb-card-row__ram cb-mono">{row.peak_ram_gb} GB</div>
              <div class="cb-card-row__score cb-card-row__score--accent cb-mono">
                {row.headline_value}
              </div>
            </div>
          </div>
        </section>

        <section :if={@profile.head_to_head != []} class="cb-card-group">
          <h4 class="cb-card-group__label">Head-to-head runs</h4>
          <div class="cb-h2h-grid">
            <div :for={item <- @profile.head_to_head} class="cb-h2h-row">
              <div class="cb-h2h-row__info">
                <span class="cb-card-row__model">
                  {item.model_display_name} · {item.suite_used_for}
                </span>
                <span class="cb-card-row__setup">
                  {item.winner_setup} ({item.winner_value}) vs. {item.baseline_setup} ({item.baseline_value})
                </span>
              </div>
              <span class="cb-h2h-row__delta cb-mono">{item.delta_label}</span>
            </div>
          </div>
        </section>
      </div>

      <footer class="cb-machine-card__foot">
        <span class="cb-mono">regents.sh/cloak/benchmarks/{@profile.machine_slug}</span>
        <span>
          {@profile.trust_summary.signed_count} signed · {@profile.trust_summary.curated_count} curated reference · {plural(
            @profile.trust_summary.distinct_signers,
            "distinct signing key"
          )}
        </span>
      </footer>
    </article>
    """
  end
end
