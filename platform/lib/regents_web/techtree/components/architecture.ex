defmodule RegentsWeb.Techtree.Components.Architecture do
  @moduledoc """
  Pure function components rendering the Techtree + Uplift Factory interactive
  Architecture Map, Guided Lane Tours, Adjacency Matrix, and Live/Static
  Verification Checks for `RegentsWeb.Techtree.ArchitectureLive`.
  """

  use RegentsWeb, :html

  alias RegentsWeb.Techtree.Format

  attr :repos, :map, required: true
  attr :snapshot, :map, required: true
  attr :tabs, :list, required: true
  attr :view, :string, required: true
  attr :tab_paths, :map, required: true

  def header(assigns) do
    ~H"""
    <header class="arch-header">
      <div class="arch-header__copy">
        <p class="eyebrow">
          Techtree + Uplift Factory · AST &amp; mix xref Architecture Map
        </p>
        <h1 class="arch-header__title">Techtree + Uplift architecture map</h1>
        <p class="arch-header__meta">
          Extracted from <code>regents@{@repos["regents"]["sha"]}</code>
          · <code>uplift-factory@{@repos["uplift"]["sha"]}</code>
          ({@snapshot["generatedAt"]}) via <code>mix xref</code>, Elixir/Python AST &amp; contract scanners.
          Geometry: {@snapshot["geometry"]["boxOverlaps"]} overlaps, {@snapshot["geometry"][
            "edgeCardCrossings"
          ]} card crossings.
        </p>
      </div>

      <div class="arch-header__controls">
        <div class="arch-header__exports">
          <Regent.Primitives.copy_button
            id="arch-copy-markdown"
            variant="secondary"
            url="/techtree/architecture.md"
          >
            Copy as Markdown
          </Regent.Primitives.copy_button>
          <a
            id="arch-download-md"
            class="rg-button rg-button--quiet arch-export-link"
            href="/techtree/architecture.md?download=1"
            download="techtree-uplift-architecture-map.md"
          >
            Download .md
          </a>
          <a
            id="arch-download-json"
            class="rg-button rg-button--quiet arch-export-link"
            href="/techtree/architecture.json"
            target="_blank"
            rel="noopener"
          >
            JSON
          </a>
        </div>

        <nav class="arch-tabs" role="tablist" aria-label="Architecture view">
          <.link
            :for={tab <- @tabs}
            id={"arch-tab-#{tab.id}"}
            patch={Map.fetch!(@tab_paths, tab.id)}
            role="tab"
            class={["arch-tab", @view == tab.id && "arch-tab--active"]}
            aria-selected={to_string(@view == tab.id)}
          >
            {tab.label}
          </.link>
        </nav>
      </div>
    </header>
    """
  end

  attr :summary, :map, required: true
  attr :show_chain, :boolean, required: true
  attr :query, :string, required: true
  attr :search_matches, :list, required: true
  attr :checks_path, :string, required: true

  def kpi_strip(assigns) do
    ~H"""
    <section class="arch-kpi-strip" aria-label="Architecture summary metrics">
      <div class="arch-kpi-items">
        <div class="arch-kpi">
          <span class="arch-kpi__value">{@summary["sourceProjects"]}</span>
          <span class="arch-kpi__label">Modules</span>
        </div>
        <div class="arch-kpi">
          <span class="arch-kpi__value">{@summary["references"]}</span>
          <span class="arch-kpi__label">Extracted refs</span>
        </div>
        <div class="arch-kpi">
          <span class="arch-kpi__value">{@summary["notImplied"]}</span>
          <span class="arch-kpi__label">Direct</span>
        </div>
        <button
          id="arch-kpi-longest-chain"
          type="button"
          class={["arch-kpi arch-kpi--button", @show_chain && "arch-kpi--active"]}
          phx-click="show_longest_chain"
          title="Highlight the longest acyclic chain on the map"
        >
          <span class="arch-kpi__value">{@summary["longestChainLen"]}</span>
          <span class="arch-kpi__label">Longest chain ↗</span>
        </button>
        <div class="arch-kpi" title="Verified via mix xref graph --label compile-connected">
          <span class="arch-kpi__value">{@summary["cycles"]}</span>
          <span class="arch-kpi__label">Compile cycles</span>
        </div>
        <.link
          id="arch-kpi-runtime-sccs"
          patch={@checks_path}
          class="arch-kpi arch-kpi--button arch-kpi--link"
          title="Inspect machine-extracted runtime call-graph SCCs in Checks"
        >
          <span class="arch-kpi__value">{@summary["runtimeSccCount"]}</span>
          <span class="arch-kpi__label">Runtime SCCs ↗</span>
        </.link>
        <div class="arch-kpi">
          <span class="arch-kpi__value">{fmt_loc(@summary["totalLines"])}</span>
          <span class="arch-kpi__label">Lines</span>
        </div>
      </div>

      <div class="arch-search-wrap">
        <form phx-change="search_modules" phx-submit="search_modules" class="arch-search-form">
          <label for="arch-module-search" class="visually-hidden">Find a module</label>
          <input
            id="arch-module-search"
            type="search"
            name="q"
            value={@query}
            class="arch-search"
            placeholder="Find a module… (/)"
            autocomplete="off"
            phx-debounce="120"
          />
        </form>
        <div
          :if={@query != ""}
          id="arch-search-results"
          class="arch-search-results"
          role="listbox"
        >
          <p :if={@search_matches == []} class="arch-search-empty">
            No module matching “{@query}”.
          </p>
          <button
            :for={match <- @search_matches}
            type="button"
            class="arch-search-item"
            phx-click="inspect_module"
            phx-value-module={match["id"]}
          >
            <span class="arch-dot" data-group={match["group"]}></span>
            <span class="arch-search-item__name">{match["label"]}</span>
            <span class="arch-search-item__loc">{fmt_loc(match["lines"])} lines</span>
          </button>
        </div>
      </div>
    </section>
    """
  end

  attr :tours, :list, required: true
  attr :active_tour_id, :string, default: nil
  attr :active_tour, :map, default: nil
  attr :current_step, :map, default: nil
  attr :playing, :boolean, required: true
  attr :mod_by_id, :map, required: true

  def tours_panel(assigns) do
    ~H"""
    <section class="arch-tours" aria-labelledby="arch-tours-heading">
      <div class="arch-tours__head">
        <div>
          <h2 id="arch-tours-heading" class="arch-section-label">
            GUIDED UPLIFT LANE TOURS &amp; START-TO-FINISH YUKON WALKTHROUGH
          </h2>
          <p class="arch-tours__sub">
            Pick any lane to step through real code paths, GPU runs, verifiers, and deep links into live Techtree routes.
          </p>
        </div>
        <div class="arch-tours__pills" role="group" aria-label="Guided lane tours">
          <button
            :for={tour <- @tours}
            id={"arch-tour-pill-#{tour["id"]}"}
            type="button"
            class={[
              "arch-tour-pill",
              @active_tour_id == tour["id"] && "arch-tour-pill--active",
              tour["id"] == "yukon-live" && "arch-tour-pill--featured"
            ]}
            data-group={tour["lane"]}
            phx-click="start_tour"
            phx-value-tour={tour["id"]}
          >
            <span class="arch-dot" data-group={tour["lane"]}></span>
            <span>{tour["shortTitle"]}</span>
            <span class="arch-tour-pill__steps">{length(tour["steps"])} steps</span>
          </button>
        </div>
      </div>

      <div
        :if={@active_tour && @current_step}
        id="arch-tour-spotlight"
        class="arch-spotlight"
        data-group={@active_tour["lane"]}
      >
        <div class="arch-spotlight__top">
          <div class="arch-spotlight__meta">
            <span class="arch-badge" data-group={@active_tour["lane"]}>
              {@active_tour["badge"]}
            </span>
            <strong class="arch-spotlight__tour-title">{@active_tour["title"]}</strong>
            <span class="arch-spotlight__progress">
              Step {@current_step["step"]} of {length(@active_tour["steps"])}
            </span>
          </div>
          <div class="arch-spotlight__actions">
            <button id="arch-tour-prev" type="button" class="arch-btn" phx-click="tour_prev">
              ← Prev
            </button>
            <button
              id="arch-tour-next"
              type="button"
              class="arch-btn arch-btn--primary"
              phx-click="tour_next"
            >
              Next →
            </button>
            <button id="arch-tour-play" type="button" class="arch-btn" phx-click="toggle_play">
              {if @playing, do: "Pause", else: "Auto-play"}
            </button>
            <button
              id="arch-tour-exit"
              type="button"
              class="arch-btn arch-btn--quiet"
              phx-click="stop_tour"
            >
              Exit tour
            </button>
          </div>
        </div>

        <div class="arch-spotlight__steps" role="tablist" aria-label="Tour steps">
          <button
            :for={st <- @active_tour["steps"]}
            id={"arch-tour-step-btn-#{st["step"]}"}
            type="button"
            role="tab"
            aria-selected={to_string(st["step"] == @current_step["step"])}
            class={[
              "arch-step-pill",
              st["step"] == @current_step["step"] && "arch-step-pill--active",
              st["step"] < @current_step["step"] && "arch-step-pill--done"
            ]}
            phx-click="select_step"
            phx-value-step={st["step"]}
          >
            <span class="arch-step-pill__num">{st["step"]}</span>
            <span class="arch-step-pill__label">{st["title"]}</span>
          </button>
        </div>

        <div class="arch-spotlight__body">
          <div class="arch-spotlight__copy">
            <h3 class="arch-spotlight__step-title">
              {@current_step["step"]}. {@current_step["title"]}
            </h3>
            <p class="arch-spotlight__detail">{@current_step["detail"]}</p>
            <div class="arch-spotlight__trace">
              <span class="arch-spotlight__trace-label">Trace</span>
              <code>{@current_step["trace"]}</code>
            </div>
            <div :if={(@current_step["links"] || []) != []} class="arch-step-links">
              <span class="arch-spotlight__trace-label">Deep links</span>
              <div class="arch-step-links__row">
                <a
                  :for={lnk <- @current_step["links"]}
                  href={lnk["href"]}
                  target={lnk["external"] && "_blank"}
                  rel={lnk["external"] && "noopener noreferrer"}
                  class="arch-deep-link"
                >
                  {lnk["label"]}
                  <span aria-hidden="true">{if lnk["external"], do: "↗", else: "→"}</span>
                </a>
              </div>
            </div>
          </div>

          <div class="arch-spotlight__side">
            <div class="arch-spotlight__artifact">
              <span class="arch-spotlight__trace-label">Verified artifact</span>
              <p>{@current_step["artifact"]}</p>
            </div>
            <div class="arch-spotlight__modules">
              <span class="arch-spotlight__trace-label">Active modules</span>
              <div class="arch-chip-list">
                <button
                  :for={mid <- @current_step["modules"]}
                  type="button"
                  class="arch-chip"
                  phx-click="inspect_module"
                  phx-value-module={mid}
                >
                  <span class="arch-dot" data-group={module_group(@mod_by_id, mid)}></span>
                  {mid}
                </button>
              </div>
            </div>
          </div>
        </div>
        <p class="arch-spotlight__outcome">
          <strong>Verified lane outcome:</strong> {@active_tour["outcome"]}
        </p>
      </div>
    </section>
    """
  end

  attr :view, :string, required: true
  attr :summary, :map, required: true
  attr :active_tour, :map, default: nil
  attr :active_tour_id, :string, default: nil
  attr :active_step, :integer, default: nil
  attr :current_step, :map, default: nil
  attr :display_tour, :map, required: true
  attr :show_chain, :boolean, required: true
  attr :show_implied, :boolean, required: true
  attr :has_focus, :boolean, required: true
  attr :pinned_module, :string, default: nil
  attr :pinned_group, :string, default: nil
  attr :groups, :list, required: true
  attr :group_by_id, :map, required: true
  attr :max_group_lines, :integer, required: true
  attr :mod_by_id, :map, required: true
  attr :inspector, :map, default: nil

  def map_view(assigns) do
    ~H"""
    <section
      id="arch-view-map"
      class="arch-view"
      hidden={@view != "map"}
      aria-label="Interactive architecture graph"
    >
      <div class="arch-map-card">
        <div class="arch-map-toolbar">
          <div class="arch-map-hint" id="arch-map-hint">
            <%= cond do %>
              <% @active_tour && @current_step -> %>
                Tour active: <strong>{@active_tour["shortTitle"]}</strong>
                · Step {@current_step["step"]}/{length(@active_tour["steps"])}. Use ← / → keys or click any module to inspect.
              <% @show_chain -> %>
                Highlighting longest acyclic chain ({@summary["longestChainLen"]} modules):
                <code>{Enum.join(@summary["longestChain"], " → ")}</code>
              <% @pinned_module -> %>
                Pinned <strong>{@pinned_module}</strong>. Hover or click another module to switch, or click empty canvas to clear.
              <% @pinned_group -> %>
                Focused subsystem <strong>{@group_by_id[@pinned_group]["name"]}</strong>.
              <% true -> %>
                Hover a module to isolate · click to pin · hover any arrow for AST/xref call sites · pick a tour above to watch execution flow.
            <% end %>
          </div>
          <div class="arch-map-actions">
            <button
              id="arch-toggle-implied"
              type="button"
              role="switch"
              aria-checked={to_string(@show_implied)}
              class={["arch-toggle", @show_implied && "arch-toggle--on"]}
              phx-click="toggle_implied"
            >
              <span class="arch-toggle__track" aria-hidden="true">
                <span class="arch-toggle__thumb"></span>
              </span>
              <span>Show implied ({@summary["impliedCount"]})</span>
            </button>
            <button
              :if={@has_focus}
              id="arch-clear-focus"
              type="button"
              class="arch-btn"
              phx-click="clear_focus"
            >
              Clear focus
            </button>
          </div>
        </div>

        <div class="arch-map-scroll" id="arch-map-scroll">
          <div id="arch-svg-host" phx-update="ignore">
            <svg
              id="arch-svg"
              viewBox="0 0 1400 792"
              role="img"
              aria-label="Techtree and Uplift Factory architecture dependency map"
            ></svg>
          </div>
        </div>

        <.inspector_panel :if={@inspector} inspector={@inspector} mod_by_id={@mod_by_id} />
      </div>

      <div class="arch-lower-grid">
        <section class="arch-panel" aria-labelledby="arch-groups-heading">
          <div class="arch-panel__head">
            <h2 id="arch-groups-heading" class="arch-section-label">GROUPS</h2>
            <span class="arch-panel__sub">Click any subsystem to isolate</span>
          </div>
          <div class="arch-group-list">
            <button
              :for={g <- @groups}
              type="button"
              class={["arch-group-row", @pinned_group == g["id"] && "arch-group-row--active"]}
              data-arch-group-hover={g["id"]}
              phx-click="pin_group"
              phx-value-group={g["id"]}
            >
              <span class="arch-dot" data-group={g["id"]}></span>
              <span class="arch-group-row__name">{g["name"]}</span>
              <span class="arch-group-row__bar" aria-hidden="true">
                <span
                  class="arch-group-row__fill"
                  data-group={g["id"]}
                  style={"width: #{bar_pct(g["lines"], @max_group_lines)}%"}
                ></span>
              </span>
              <span class="arch-group-row__stats">
                {Format.plural(g["count"], "module", "modules")} · {fmt_loc(g["lines"])} lines
              </span>
            </button>
          </div>
        </section>

        <section class="arch-panel" aria-labelledby="arch-sequence-heading">
          <div class="arch-panel__head">
            <h2 id="arch-sequence-heading" class="arch-section-label">
              {String.upcase(@display_tour["shortTitle"])}, IN ORDER
            </h2>
            <button
              type="button"
              class="arch-btn arch-btn--sm"
              phx-click="start_tour"
              phx-value-tour={@display_tour["id"]}
            >
              {if @active_tour_id == @display_tour["id"],
                do: "Restart tour",
                else: "Launch guided tour"}
            </button>
          </div>
          <ol class="arch-step-list">
            <li :for={st <- @display_tour["steps"]}>
              <button
                type="button"
                class={[
                  "arch-seq-item",
                  @active_tour_id == @display_tour["id"] && @active_step == st["step"] &&
                    "arch-seq-item--active"
                ]}
                phx-click="start_tour"
                phx-value-tour={@display_tour["id"]}
                phx-value-step={st["step"]}
              >
                <span class="arch-seq-item__num">{st["step"]}</span>
                <div class="arch-seq-item__body">
                  <span class="arch-seq-item__title">{st["title"]}</span>
                  <code class="arch-seq-item__trace">{st["trace"]}</code>
                  <span class="arch-seq-item__artifact">{st["artifact"]}</span>
                </div>
              </button>
            </li>
          </ol>
        </section>
      </div>
    </section>
    """
  end

  attr :inspector, :map, required: true
  attr :mod_by_id, :map, required: true

  def inspector_panel(assigns) do
    ~H"""
    <aside id="arch-inspector" class="arch-inspector" aria-live="polite">
      <div class="arch-inspector__head">
        <div class="arch-inspector__title-row">
          <span class="arch-dot arch-dot--lg" data-group={@inspector.group}></span>
          <h3>{@inspector.title}</h3>
          <span class="arch-meta-pill">{@inspector.group_name}</span>
          <span class="arch-meta-pill arch-meta-pill--mono">{@inspector.repo}</span>
          <span class="arch-meta-pill arch-meta-pill--mono">
            {Format.plural(@inspector.files, "file", "files")} · {Format.int(@inspector.lines)} lines
          </span>
        </div>
        <button type="button" class="arch-btn arch-btn--quiet" phx-click="clear_focus">
          Close
        </button>
      </div>
      <p class="arch-inspector__summary">{@inspector.summary}</p>
      <div class="arch-inspector__grid">
        <div>
          <p class="arch-section-label">USES ({length(@inspector.outgoing)})</p>
          <div class="arch-chip-list">
            <span :if={@inspector.outgoing == []} class="arch-muted-note">
              None (foundational layer)
            </span>
            <button
              :for={e <- @inspector.outgoing}
              type="button"
              class={["arch-chip", e["implied"] && "arch-chip--implied"]}
              phx-click="inspect_module"
              phx-value-module={e["to"]}
              title={e["note"]}
            >
              <span class="arch-dot" data-group={module_group(@mod_by_id, e["to"])}></span>
              {e["to"]}
              <span :if={(e["sources"] || []) != []} class="arch-chip__tag">
                {List.first(e["sources"])}
              </span>
            </button>
          </div>
        </div>
        <div>
          <p class="arch-section-label">USED BY ({length(@inspector.incoming)})</p>
          <div class="arch-chip-list">
            <span :if={@inspector.incoming == []} class="arch-muted-note">
              Entrypoint surface
            </span>
            <button
              :for={e <- @inspector.incoming}
              type="button"
              class={["arch-chip", e["implied"] && "arch-chip--implied"]}
              phx-click="inspect_module"
              phx-value-module={e["from"]}
              title={e["note"]}
            >
              <span class="arch-dot" data-group={module_group(@mod_by_id, e["from"])}></span>
              {e["from"]}
              <span :if={(e["sources"] || []) != []} class="arch-chip__tag">
                {List.first(e["sources"])}
              </span>
            </button>
          </div>
        </div>
        <div>
          <p class="arch-section-label">KEY SOURCE PATHS</p>
          <ul class="arch-file-list">
            <li :for={path <- @inspector.sample_files}><code>{path}</code></li>
          </ul>
        </div>
      </div>
    </aside>
    """
  end

  attr :view, :string, required: true
  attr :modules, :list, required: true
  attr :groups, :list, required: true
  attr :matrix_group, :string, required: true
  attr :matrix_show_implied, :boolean, required: true

  def matrix_view(assigns) do
    ~H"""
    <section
      id="arch-view-matrix"
      class="arch-view"
      hidden={@view != "matrix"}
      aria-label="Module dependency adjacency matrix"
    >
      <div class="arch-map-card">
        <div class="arch-map-toolbar">
          <div class="arch-matrix-filters" role="group" aria-label="Filter matrix by subsystem">
            <button
              type="button"
              class={["arch-filter-pill", @matrix_group == "all" && "arch-filter-pill--active"]}
              phx-click="set_matrix_group"
              phx-value-group="all"
            >
              All ({length(@modules)})
            </button>
            <button
              :for={g <- @groups}
              type="button"
              class={["arch-filter-pill", @matrix_group == g["id"] && "arch-filter-pill--active"]}
              phx-click="set_matrix_group"
              phx-value-group={g["id"]}
            >
              <span class="arch-dot" data-group={g["id"]}></span>
              {g["name"]}
            </button>
          </div>
          <div class="arch-map-actions">
            <button
              id="arch-matrix-toggle-implied"
              type="button"
              role="switch"
              aria-checked={to_string(@matrix_show_implied)}
              class={["arch-toggle", @matrix_show_implied && "arch-toggle--on"]}
              phx-click="toggle_matrix_implied"
            >
              <span class="arch-toggle__track" aria-hidden="true">
                <span class="arch-toggle__thumb"></span>
              </span>
              <span>Show implied</span>
            </button>
          </div>
        </div>
        <div class="arch-matrix-scroll">
          <div id="arch-matrix-host" phx-update="ignore"></div>
        </div>
      </div>
    </section>
    """
  end

  attr :view, :string, required: true
  attr :snapshot, :map, required: true
  attr :summary, :map, required: true
  attr :live_telemetry, :map, required: true
  attr :implied_edges, :list, required: true
  attr :mod_by_id, :map, required: true

  def checks_view(assigns) do
    ~H"""
    <section
      id="arch-view-checks"
      class="arch-view"
      hidden={@view != "checks"}
      aria-label="Live telemetry, extraction checks, and implied edges audit"
    >
      <section class="arch-panel arch-live-band" aria-labelledby="arch-live-telemetry-heading">
        <div class="arch-panel__head">
          <div>
            <h2 id="arch-live-telemetry-heading" class="arch-section-label">
              LIVE ASH PLATFORM TELEMETRY (READ AT REQUEST TIME)
            </h2>
            <p class="arch-panel__sub">
              Queried directly through Techtree's live Ash domains at
              <code>{@live_telemetry.checked_at}</code>
              — separate from the static AST/xref snapshot below.
            </p>
          </div>
        </div>
        <div class="arch-live-grid">
          <a href="/techtree/results" class="arch-live-stat">
            <span class="arch-live-stat__label">Verified Experiments</span>
            <strong class="arch-live-stat__value">
              {@live_telemetry.experiments_count}
              <small>({@live_telemetry.experiments_proven} improved/verified)</small>
            </strong>
            <span class="arch-live-stat__meta">
              {Format.int(@live_telemetry.held_out_trials)} held-out trials →
            </span>
          </a>
          <a href="/techtree/results" class="arch-live-stat">
            <span class="arch-live-stat__label">Skill Comparisons</span>
            <strong class="arch-live-stat__value">{@live_telemetry.comparisons_count}</strong>
            <span class="arch-live-stat__meta">Held-out before/after demos →</span>
          </a>
          <a href="/techtree/formal" class="arch-live-stat">
            <span class="arch-live-stat__label">Formal Proof Bundles</span>
            <strong class="arch-live-stat__value">
              {if is_integer(@live_telemetry.formal_bundles_count),
                do: Format.int(@live_telemetry.formal_bundles_count),
                else: "DB offline"}
            </strong>
            <span class="arch-live-stat__meta">Regents.Techtree.PostMath →</span>
          </a>
          <a href="/techtree/results" class="arch-live-stat">
            <span class="arch-live-stat__label">Published Climb Results</span>
            <strong class="arch-live-stat__value">
              {if is_integer(@live_telemetry.published_results_count),
                do: Format.int(@live_telemetry.published_results_count),
                else: "DB offline"}
            </strong>
            <span class="arch-live-stat__meta">Regents.Techtree.Network →</span>
          </a>
        </div>
      </section>

      <div class="arch-checks-grid">
        <article :for={chk <- @snapshot["checks"]} class="arch-check-card">
          <div class="arch-check-card__head">
            <span class={["arch-pass-badge", "arch-pass-badge--#{chk["status"]}"]}>
              {String.upcase(chk["status"])}
            </span>
            <span class="arch-check-card__metric">{chk["metric"]}</span>
          </div>
          <h3>{chk["title"]}</h3>
          <p>{chk["detail"]}</p>
        </article>
      </div>

      <section
        :if={(@summary["runtimeSccs"] || []) != []}
        class="arch-panel arch-checks-section"
        aria-labelledby="arch-sccs-heading"
      >
        <div class="arch-panel__head">
          <div>
            <h2 id="arch-sccs-heading" class="arch-section-label">
              RUNTIME CALL-GRAPH SCCs ({@summary["runtimeSccCount"]} SURFACED BY AST &amp; XREF)
            </h2>
            <p class="arch-panel__sub">
              Compile-time cycles are strictly 0 (`mix xref --label compile-connected`). These runtime call-graph SCCs are tracked transparently as decoupling targets.
            </p>
          </div>
        </div>
        <div class="arch-scc-list">
          <div :for={{comp, idx} <- Enum.with_index(@summary["runtimeSccs"], 1)} class="arch-scc-row">
            <span class="arch-scc-row__title">SCC #{idx} ({length(comp)} modules)</span>
            <div class="arch-chip-list">
              <button
                :for={mid <- comp}
                type="button"
                class="arch-chip"
                phx-click="inspect_module"
                phx-value-module={mid}
              >
                <span class="arch-dot" data-group={module_group(@mod_by_id, mid)}></span>
                {mid}
              </button>
            </div>
          </div>
        </div>
      </section>

      <section class="arch-panel arch-checks-section" aria-labelledby="arch-chain-heading">
        <div class="arch-panel__head">
          <div>
            <h2 id="arch-chain-heading" class="arch-section-label">
              LONGEST ACYCLIC CHAIN ({@summary["longestChainLen"]} MODULES)
            </h2>
            <p class="arch-panel__sub">
              Computed over the SCC condensation DAG of all {@summary["references"]} machine-extracted edges.
            </p>
          </div>
          <button
            id="arch-checks-show-chain"
            type="button"
            class="arch-btn arch-btn--primary"
            phx-click="show_longest_chain"
          >
            Show on map →
          </button>
        </div>
        <div class="arch-chain-strip">
          <div
            :for={{mid, idx} <- Enum.with_index(@summary["longestChain"])}
            class="arch-chain-node"
          >
            <span :if={idx > 0} class="arch-chain-arrow" aria-hidden="true">→</span>
            <button
              type="button"
              class="arch-chip"
              phx-click="inspect_module"
              phx-value-module={mid}
            >
              <span class="arch-dot" data-group={module_group(@mod_by_id, mid)}></span>
              {mid}
            </button>
          </div>
        </div>
      </section>

      <section class="arch-panel arch-checks-section" aria-labelledby="arch-implied-heading">
        <div class="arch-panel__head">
          <div>
            <h2 id="arch-implied-heading" class="arch-section-label">
              IMPLIED (TRANSITIVE) REFERENCES ({length(@implied_edges)})
            </h2>
            <p class="arch-panel__sub">
              Every machine-extracted edge reachable via a longer path in the call graph. Hidden by default on the map to keep corridors uncluttered.
            </p>
          </div>
        </div>
        <div class="arch-table-wrap">
          <table class="arch-table">
            <thead>
              <tr>
                <th>Reference</th>
                <th>Extractor</th>
                <th>Also implied by</th>
                <th>Call-site / Contract</th>
                <th></th>
              </tr>
            </thead>
            <tbody>
              <tr :for={edge <- @implied_edges}>
                <td><code>{edge["from"]} → {edge["to"]}</code></td>
                <td><code>{Enum.join(edge["sources"] || [], ", ")}</code></td>
                <td><code>{Enum.join(edge["impliedBy"] || [], " → ")}</code></td>
                <td>{edge["note"]}</td>
                <td>
                  <button
                    type="button"
                    class="arch-btn arch-btn--sm"
                    phx-click="inspect_module"
                    phx-value-module={edge["from"]}
                  >
                    Show
                  </button>
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      </section>
    </section>
    """
  end

  def footer_links(assigns) do
    ~H"""
    <nav class="arch-footer-links" aria-label="Related Techtree pages">
      <a href="/techtree/procedures">Experimental Procedures Paper →</a>
      <a href="/techtree/results">Published Results →</a>
      <a href="/techtree/environments">Frontier Environment Exchange →</a>
      <a href="/techtree/failures">Failure Library (AutoFA) →</a>
      <a href="/techtree/formal">Formal Registry →</a>
      <a href="/techtree/app">Techtree App →</a>
    </nav>
    """
  end

  def edge_tooltip(assigns) do
    ~H"""
    <div id="arch-edge-tooltip" class="arch-tooltip" role="tooltip" phx-update="ignore" hidden>
      <div class="arch-tooltip__head">
        <span id="arch-tt-title" class="arch-tooltip__title"></span>
        <span id="arch-tt-badge" class="arch-tooltip__badge" hidden>IMPLIED</span>
      </div>
      <p id="arch-tt-note" class="arch-tooltip__note"></p>
      <p id="arch-tt-path" class="arch-tooltip__path" hidden></p>
      <p id="arch-tt-foot" class="arch-tooltip__foot"></p>
    </div>
    """
  end

  defp module_group(mod_by_id, id) do
    case Map.get(mod_by_id, id) do
      %{"group" => group} -> group
      _ -> "foundations"
    end
  end

  defp fmt_loc(n) when is_integer(n) and n >= 1000 do
    k = n / 1000.0

    if k >= 10.0 do
      "#{round(k)}k"
    else
      :erlang.float_to_binary(k, decimals: 1)
      |> String.trim_trailing(".0")
      |> Kernel.<>("k")
    end
  end

  defp fmt_loc(n), do: to_string(n)

  defp bar_pct(lines, max_lines) when max_lines > 0 do
    max(Float.round(lines / max_lines * 100.0, 1), 4.0)
  end

  defp bar_pct(_lines, _max_lines), do: 4.0
end
