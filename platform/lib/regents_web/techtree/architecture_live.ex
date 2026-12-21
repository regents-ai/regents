defmodule RegentsWeb.Techtree.ArchitectureLive do
  @moduledoc """
  Interactive Techtree + Uplift Factory Architecture Map at `/techtree/architecture`.

  Reads its verified graph snapshot, guided lane tours, and Markdown export
  exclusively through the `Regents.Techtree.Architecture` Ash domain. Supports
  three synchronized views (`map`, `matrix`, `checks`), five interactive guided
  tours (featuring the start-to-finish live Yukon #1 submission walkthrough),
  module dependency isolation, and one-click Copy as Markdown.
  """

  use RegentsWeb, :live_view

  alias Regents.Techtree.Architecture
  alias RegentsWeb.Techtree.{Format, Layouts}

  @views ~w(map matrix checks)

  @tabs [
    %{id: "map", label: "Map"},
    %{id: "matrix", label: "Matrix"},
    %{id: "checks", label: "Checks"}
  ]

  @impl true
  def mount(_params, _session, socket) do
    snapshot = Architecture.current!()
    snapshot_json = Architecture.json!()
    tours = Architecture.tours!()

    modules = snapshot["modules"]
    edges = snapshot["edges"]
    groups = snapshot["groups"]
    common = snapshot["common"]

    mod_by_id = Map.new(modules, &{&1["id"], &1})
    group_by_id = Map.new(groups, &{&1["id"], &1})
    max_group_lines = groups |> Enum.map(& &1["lines"]) |> Enum.max(fn -> 1 end)
    implied_edges = Enum.filter(edges, & &1["implied"])

    {:ok,
     assign(socket,
       page_title: "Architecture Map & Guided Tours · Techtree",
       snapshot: snapshot,
       snapshot_json: snapshot_json,
       tours: tours,
       modules: modules,
       edges: edges,
       groups: groups,
       common: common,
       mod_by_id: mod_by_id,
       group_by_id: group_by_id,
       max_group_lines: max_group_lines,
       implied_edges: implied_edges,
       tabs: @tabs,
       view: "map",
       active_tour_id: nil,
       active_step: nil,
       pinned_module: nil,
       pinned_group: nil,
       show_implied: false,
       show_chain: false,
       playing: false,
       query: "",
       matrix_group: "all",
       matrix_show_implied: true
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    view = resolve_view(params["view"])
    focus = resolve_focus(params, socket.assigns)
    playing = if is_binary(focus.tour_id), do: socket.assigns.playing, else: false

    {:noreply,
     assign(socket,
       view: view,
       active_tour_id: focus.tour_id,
       active_step: focus.step,
       pinned_module: focus.module,
       pinned_group: focus.group,
       show_chain: focus.chain,
       playing: playing
     )}
  end

  defp resolve_view(v) when v in @views, do: v
  defp resolve_view(_other), do: "map"

  defp resolve_focus(params, assigns) do
    {tour_id, step} = resolve_tour_params(params["tour"], params["step"], assigns.tours)

    pinned_module =
      resolve_module_param(params["module"], assigns.mod_by_id, assigns.common["id"])

    pinned_group = resolve_group_param(params["group"], assigns.group_by_id)
    show_chain = params["chain"] == "longest"

    select_primary_focus(tour_id, step, pinned_module, pinned_group, show_chain)
  end

  defp resolve_module_param(id, mod_by_id, common_id) when is_binary(id) do
    if id == common_id or Map.has_key?(mod_by_id, id), do: id, else: nil
  end

  defp resolve_module_param(_id, _mod_by_id, _common_id), do: nil

  defp resolve_group_param(gid, group_by_id) when is_binary(gid) do
    if Map.has_key?(group_by_id, gid), do: gid, else: nil
  end

  defp resolve_group_param(_gid, _group_by_id), do: nil

  defp select_primary_focus(tour_id, step, _mod, _grp, _chain) when is_binary(tour_id),
    do: %{tour_id: tour_id, step: step, module: nil, group: nil, chain: false}

  defp select_primary_focus(_tour, _step, mod, _grp, _chain) when is_binary(mod),
    do: %{tour_id: nil, step: nil, module: mod, group: nil, chain: false}

  defp select_primary_focus(_tour, _step, _mod, grp, _chain) when is_binary(grp),
    do: %{tour_id: nil, step: nil, module: nil, group: grp, chain: false}

  defp select_primary_focus(_tour, _step, _mod, _grp, true),
    do: %{tour_id: nil, step: nil, module: nil, group: nil, chain: true}

  defp select_primary_focus(_tour, _step, _mod, _grp, _chain),
    do: %{tour_id: nil, step: nil, module: nil, group: nil, chain: false}

  @impl true
  def handle_event("select_view", %{"view" => view}, socket) when view in @views do
    {:noreply, push_patch(socket, to: build_path(socket.assigns, view: view))}
  end

  def handle_event("start_tour", %{"tour" => tour_id} = params, socket) do
    case find_tour(socket.assigns.tours, tour_id) do
      nil ->
        {:noreply, socket}

      tour ->
        step = parse_step(params["step"], length(tour["steps"])) || 1

        {:noreply,
         socket
         |> assign(playing: false)
         |> push_patch(
           to:
             build_path(socket.assigns,
               view: "map",
               tour: tour["id"],
               step: step,
               module: nil,
               group: nil,
               chain: false
             )
         )}
    end
  end

  def handle_event("select_step", %{"step" => raw_step}, socket) do
    tour = active_tour(socket.assigns) || List.first(socket.assigns.tours)

    if tour do
      step = parse_step(raw_step, length(tour["steps"])) || 1

      {:noreply,
       socket
       |> assign(playing: false)
       |> push_patch(
         to:
           build_path(socket.assigns,
             view: "map",
             tour: tour["id"],
             step: step,
             module: nil,
             group: nil,
             chain: false
           )
       )}
    else
      {:noreply, socket}
    end
  end

  def handle_event("tour_prev", _params, socket) do
    case active_tour(socket.assigns) do
      nil ->
        {:noreply, socket}

      tour ->
        max_step = length(tour["steps"])
        cur = socket.assigns.active_step || 1
        prev_step = if cur <= 1, do: max_step, else: cur - 1

        {:noreply,
         socket
         |> assign(playing: false)
         |> push_patch(
           to: build_path(socket.assigns, view: "map", tour: tour["id"], step: prev_step)
         )}
    end
  end

  def handle_event("tour_next", _params, socket) do
    case active_tour(socket.assigns) do
      nil ->
        {:noreply, socket}

      tour ->
        max_step = length(tour["steps"])
        cur = socket.assigns.active_step || 1
        next_step = if cur >= max_step, do: 1, else: cur + 1

        {:noreply,
         push_patch(socket,
           to: build_path(socket.assigns, view: "map", tour: tour["id"], step: next_step)
         )}
    end
  end

  def handle_event("toggle_play", _params, socket) do
    case active_tour(socket.assigns) do
      nil ->
        first = List.first(socket.assigns.tours)

        if first do
          {:noreply,
           socket
           |> assign(playing: true)
           |> push_patch(
             to:
               build_path(socket.assigns,
                 view: "map",
                 tour: first["id"],
                 step: 1,
                 module: nil,
                 group: nil,
                 chain: false
               )
           )}
        else
          {:noreply, socket}
        end

      _tour ->
        {:noreply, assign(socket, :playing, not socket.assigns.playing)}
    end
  end

  def handle_event("stop_tour", _params, socket) do
    {:noreply,
     socket
     |> assign(playing: false)
     |> push_patch(to: build_path(socket.assigns, tour: nil, step: nil))}
  end

  def handle_event("pin_module", %{"module" => id}, socket) do
    next = if socket.assigns.pinned_module == id, do: nil, else: id

    {:noreply,
     socket
     |> assign(playing: false, query: "")
     |> push_patch(
       to:
         build_path(socket.assigns,
           view: "map",
           module: next,
           tour: nil,
           step: nil,
           group: nil,
           chain: false
         )
     )}
  end

  def handle_event("inspect_module", %{"module" => id}, socket) do
    {:noreply,
     socket
     |> assign(playing: false, query: "")
     |> push_patch(
       to:
         build_path(socket.assigns,
           view: "map",
           module: id,
           tour: nil,
           step: nil,
           group: nil,
           chain: false
         )
     )}
  end

  def handle_event("pin_group", %{"group" => gid}, socket) do
    next = if socket.assigns.pinned_group == gid, do: nil, else: gid

    {:noreply,
     socket
     |> assign(playing: false)
     |> push_patch(
       to:
         build_path(socket.assigns,
           view: "map",
           group: next,
           tour: nil,
           step: nil,
           module: nil,
           chain: false
         )
     )}
  end

  def handle_event("show_longest_chain", _params, socket) do
    {:noreply,
     socket
     |> assign(playing: false)
     |> push_patch(
       to:
         build_path(socket.assigns,
           view: "map",
           chain: true,
           tour: nil,
           step: nil,
           module: nil,
           group: nil
         )
     )}
  end

  def handle_event("clear_focus", _params, socket) do
    {:noreply,
     socket
     |> assign(playing: false)
     |> push_patch(
       to:
         build_path(socket.assigns,
           tour: nil,
           step: nil,
           module: nil,
           group: nil,
           chain: false
         )
     )}
  end

  def handle_event("toggle_implied", _params, socket) do
    {:noreply, assign(socket, :show_implied, not socket.assigns.show_implied)}
  end

  def handle_event("search_modules", %{"q" => q}, socket) do
    {:noreply, assign(socket, :query, String.trim(q))}
  end

  def handle_event("set_matrix_group", %{"group" => gid}, socket) do
    valid = gid == "all" or Map.has_key?(socket.assigns.group_by_id, gid)
    if valid, do: {:noreply, assign(socket, :matrix_group, gid)}, else: {:noreply, socket}
  end

  def handle_event("toggle_matrix_implied", _params, socket) do
    {:noreply, assign(socket, :matrix_show_implied, not socket.assigns.matrix_show_implied)}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @doc "Full Markdown representation served when `/techtree/architecture` is fetched with `Accept: text/markdown`."
  @spec markdown() :: String.t()
  def markdown, do: Architecture.markdown!()

  @impl true
  def render(assigns) do
    summary = assigns.snapshot["summary"]
    repos = assigns.snapshot["repos"]
    active_tour = active_tour(assigns)
    display_tour = active_tour || List.first(assigns.tours)
    current_step = active_step_data(active_tour, assigns.active_step)
    prev_step = previous_step_data(active_tour, assigns.active_step)
    inspector = build_inspector(assigns)
    search_matches = filter_modules(assigns.modules, assigns.common, assigns.query)

    has_focus =
      not is_nil(assigns.active_tour_id) or not is_nil(assigns.pinned_module) or
        not is_nil(assigns.pinned_group) or assigns.show_chain

    active_step_modules = if current_step, do: Enum.join(current_step["modules"], ","), else: ""
    prev_step_modules = if prev_step, do: Enum.join(prev_step["modules"], ","), else: ""

    assigns =
      assign(assigns,
        summary: summary,
        repos: repos,
        active_tour: active_tour,
        display_tour: display_tour,
        current_step: current_step,
        inspector: inspector,
        search_matches: search_matches,
        has_focus: has_focus,
        active_step_modules: active_step_modules,
        prev_step_modules: prev_step_modules
      )

    ~H"""
    <Layouts.page wide flush>
      <div
        id="techtree-architecture-app"
        class="arch-page"
        phx-hook="TechtreeArchitectureMap"
        data-view={@view}
        data-tour={@active_tour_id || ""}
        data-step={@active_step || ""}
        data-step-modules={@active_step_modules}
        data-prev-modules={@prev_step_modules}
        data-pinned-module={@pinned_module || ""}
        data-pinned-group={@pinned_group || ""}
        data-show-implied={to_string(@show_implied)}
        data-show-chain={to_string(@show_chain)}
        data-playing={to_string(@playing)}
        data-matrix-group={@matrix_group}
        data-matrix-implied={to_string(@matrix_show_implied)}
      >
        <div
          id="techtree-arch-snapshot"
          data-snapshot={@snapshot_json}
          phx-update="ignore"
          hidden
        >
        </div>

        <header class="arch-header">
          <div class="arch-header__copy">
            <p class="eyebrow">
              Techtree + Uplift Factory · Ash Live Architecture &amp; Guided Tours
            </p>
            <h1 class="arch-header__title">Techtree + Uplift architecture map</h1>
            <p class="arch-header__meta">
              Commits <code>regents@{@repos["regents"]["sha"]}</code>
              · <code>uplift-factory@{@repos["uplift"]["sha"]}</code>, scanned {@snapshot[
                "generatedAt"
              ]}.
              Checks: 42/42 engine tests · 0 dependency cycles · live Yukon #1 (<code>be8cef39</code>).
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
                patch={build_path(assigns, view: tab.id)}
                role="tab"
                class={["arch-tab", @view == tab.id && "arch-tab--active"]}
                aria-selected={to_string(@view == tab.id)}
              >
                {tab.label}
              </.link>
            </nav>
          </div>
        </header>

        <section class="arch-kpi-strip" aria-label="Architecture summary metrics">
          <div class="arch-kpi-items">
            <div class="arch-kpi">
              <span class="arch-kpi__value">{@summary["sourceProjects"]}</span>
              <span class="arch-kpi__label">Source modules</span>
            </div>
            <div class="arch-kpi">
              <span class="arch-kpi__value">{@summary["references"]}</span>
              <span class="arch-kpi__label">References</span>
            </div>
            <div class="arch-kpi">
              <span class="arch-kpi__value">{@summary["notImplied"]}</span>
              <span class="arch-kpi__label">Not implied by another</span>
            </div>
            <button
              id="arch-kpi-longest-chain"
              type="button"
              class={["arch-kpi arch-kpi--button", @show_chain && "arch-kpi--active"]}
              phx-click="show_longest_chain"
              title="Highlight the 7-module longest dependency chain on the map"
            >
              <span class="arch-kpi__value">{@summary["longestChainLen"]}</span>
              <span class="arch-kpi__label">Longest chain ↗</span>
            </button>
            <div class="arch-kpi">
              <span class="arch-kpi__value">{@summary["cycles"]}</span>
              <span class="arch-kpi__label">Cycles</span>
            </div>
            <div class="arch-kpi">
              <span class="arch-kpi__value">{fmt_loc(@summary["totalLines"])}</span>
              <span class="arch-kpi__label">Lines of Elixir &amp; Python</span>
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

        <section class="arch-tours" aria-labelledby="arch-tours-heading">
          <div class="arch-tours__head">
            <div>
              <h2 id="arch-tours-heading" class="arch-section-label">
                GUIDED UPLIFT LANE TOURS &amp; START-TO-FINISH YUKON WALKTHROUGH
              </h2>
              <p class="arch-tours__sub">
                Pick any lane to step through how requests, GPU runs, verifiers, and artifacts move across the graph.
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
                <span class="arch-badge" data-group={@active_tour["lane"]}>{@active_tour["badge"]}</span>
                <strong class="arch-spotlight__tour-title">{@active_tour["title"]}</strong>
                <span class="arch-spotlight__progress">
                  Step {@current_step["step"]} of {length(@active_tour["steps"])}
                </span>
              </div>
              <div class="arch-spotlight__actions">
                <button
                  id="arch-tour-prev"
                  type="button"
                  class="arch-btn"
                  phx-click="tour_prev"
                >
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
                <button
                  id="arch-tour-play"
                  type="button"
                  class="arch-btn"
                  phx-click="toggle_play"
                >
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
                    Highlighting longest dependency chain ({@summary["longestChainLen"]} modules):
                    <code>{Enum.join(@summary["longestChain"], " → ")}</code>
                  <% @pinned_module -> %>
                    Pinned <strong>{@pinned_module}</strong>. Hover or click another module to switch, or click empty canvas to clear.
                  <% @pinned_group -> %>
                    Focused subsystem <strong>{@group_by_id[@pinned_group]["name"]}</strong>.
                  <% true -> %>
                    Hover a module to isolate · click to pin · hover any arrow for call-site details · pick a tour above to watch execution flow.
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

            <aside :if={@inspector} id="arch-inspector" class="arch-inspector" aria-live="polite">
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
                <button
                  type="button"
                  class="arch-btn arch-btn--quiet"
                  phx-click="clear_focus"
                >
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
                      <span :if={e["implied"]} class="arch-chip__tag">implied</span>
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
                      <span :if={e["implied"]} class="arch-chip__tag">implied</span>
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

        <section
          id="arch-view-checks"
          class="arch-view"
          hidden={@view != "checks"}
          aria-label="Architecture checks and implied edges audit"
        >
          <div class="arch-checks-grid">
            <article :for={chk <- @snapshot["checks"]} class="arch-check-card">
              <div class="arch-check-card__head">
                <span class="arch-pass-badge">{String.upcase(chk["status"])}</span>
                <span class="arch-check-card__metric">{chk["metric"]}</span>
              </div>
              <h3>{chk["title"]}</h3>
              <p>{chk["detail"]}</p>
            </article>
          </div>

          <section class="arch-panel arch-checks-section" aria-labelledby="arch-chain-heading">
            <div class="arch-panel__head">
              <div>
                <h2 id="arch-chain-heading" class="arch-section-label">
                  LONGEST DEPENDENCY CHAIN ({@summary["longestChainLen"]} MODULES)
                </h2>
                <p class="arch-panel__sub">
                  Verified acyclic longest path from public x402 checkout down to curated Skill packages.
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
                  Every direct reference that is also reachable through a longer path in the DAG. Hidden by default on the map to keep corridors uncluttered.
                </p>
              </div>
            </div>
            <div class="arch-table-wrap">
              <table class="arch-table">
                <thead>
                  <tr>
                    <th>Reference</th>
                    <th>Also implied by</th>
                    <th>Contract / Call-site</th>
                    <th></th>
                  </tr>
                </thead>
                <tbody>
                  <tr :for={edge <- @implied_edges}>
                    <td><code>{edge["from"]} → {edge["to"]}</code></td>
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

        <nav class="arch-footer-links" aria-label="Related Techtree pages">
          <a href="/techtree/procedures">Experimental Procedures Paper →</a>
          <a href="/techtree/results">Published Results →</a>
          <a href="/techtree/environments">Frontier Environment Exchange →</a>
          <a href="/techtree/formal">Formal Registry →</a>
          <a href="/techtree/app">Techtree App →</a>
        </nav>

        <div
          id="arch-edge-tooltip"
          class="arch-tooltip"
          role="tooltip"
          phx-update="ignore"
          hidden
        >
          <div class="arch-tooltip__head">
            <span id="arch-tt-title" class="arch-tooltip__title"></span>
            <span id="arch-tt-badge" class="arch-tooltip__badge" hidden>IMPLIED</span>
          </div>
          <p id="arch-tt-note" class="arch-tooltip__note"></p>
          <p id="arch-tt-path" class="arch-tooltip__path" hidden></p>
          <p id="arch-tt-foot" class="arch-tooltip__foot"></p>
        </div>
      </div>
    </Layouts.page>
    """
  end

  defp resolve_tour_params(tour_id, raw_step, tours) when is_binary(tour_id) do
    case find_tour(tours, tour_id) do
      nil -> {nil, nil}
      tour -> {tour["id"], parse_step(raw_step, length(tour["steps"])) || 1}
    end
  end

  defp resolve_tour_params(_tour_id, _raw_step, _tours), do: {nil, nil}

  defp find_tour(tours, id), do: Enum.find(tours, &(&1["id"] == id))

  defp active_tour(%{active_tour_id: nil}), do: nil
  defp active_tour(%{active_tour_id: id, tours: tours}), do: find_tour(tours, id)

  defp active_step_data(nil, _step), do: nil

  defp active_step_data(tour, step) when is_integer(step) do
    Enum.find(tour["steps"], &(&1["step"] == step)) || List.first(tour["steps"])
  end

  defp active_step_data(tour, _step), do: List.first(tour["steps"])

  defp previous_step_data(nil, _step), do: nil

  defp previous_step_data(tour, step) when is_integer(step) and step > 1 do
    Enum.find(tour["steps"], &(&1["step"] == step - 1))
  end

  defp previous_step_data(_tour, _step), do: nil

  defp parse_step(nil, _max), do: nil
  defp parse_step(n, max) when is_integer(n), do: min(max(n, 1), max)

  defp parse_step(raw, max) when is_binary(raw) do
    case Integer.parse(raw) do
      {n, ""} -> min(max(n, 1), max)
      _ -> nil
    end
  end

  defp parse_step(_other, _max), do: nil

  defp build_path(assigns, overrides) do
    view = Keyword.get(overrides, :view, assigns.view)
    tour = Keyword.get(overrides, :tour, assigns.active_tour_id)
    step = Keyword.get(overrides, :step, assigns.active_step)
    module = Keyword.get(overrides, :module, assigns.pinned_module)
    group = Keyword.get(overrides, :group, assigns.pinned_group)
    chain = Keyword.get(overrides, :chain, assigns.show_chain)

    params =
      []
      |> maybe_param("view", view, view != "map")
      |> maybe_param("tour", tour, is_binary(tour))
      |> maybe_param("step", step, is_binary(tour) and is_integer(step))
      |> maybe_param("module", module, is_binary(module))
      |> maybe_param("group", group, is_binary(group))
      |> maybe_param("chain", "longest", chain)

    case params do
      [] -> "/techtree/architecture"
      list -> "/techtree/architecture?" <> URI.encode_query(Enum.reverse(list))
    end
  end

  defp maybe_param(acc, _key, _val, false), do: acc
  defp maybe_param(acc, key, val, true), do: [{key, to_string(val)} | acc]

  defp build_inspector(%{pinned_module: nil}), do: nil

  defp build_inspector(%{
         pinned_module: id,
         common: %{"id" => id} = common,
         group_by_id: group_by_id
       }) do
    incoming =
      Enum.map(common["referencedBy"], fn uid ->
        %{
          "from" => uid,
          "to" => id,
          "implied" => false,
          "note" => "Directly uses shared contracts & schemas"
        }
      end)

    %{
      id: id,
      title: common["label"],
      group: "foundations",
      group_name: group_by_id["foundations"]["name"],
      repo: "regents + uplift-factory",
      files: common["files"],
      lines: common["lines"],
      summary: common["summary"],
      sample_files: common["sampleFiles"],
      outgoing: [],
      incoming: incoming
    }
  end

  defp build_inspector(%{
         pinned_module: id,
         common: common,
         edges: edges,
         mod_by_id: mod_by_id,
         group_by_id: group_by_id
       }) do
    case Map.get(mod_by_id, id) do
      nil -> nil
      mod -> module_inspector(mod, common, edges, group_by_id)
    end
  end

  defp module_inspector(mod, common, edges, group_by_id) do
    id = mod["id"]
    base_out = Enum.filter(edges, &(&1["from"] == id))
    outgoing = append_common_edge(base_out, mod, common)

    %{
      id: id,
      title: mod["label"],
      group: mod["group"],
      group_name: group_by_id[mod["group"]]["name"],
      repo: mod["repo"],
      files: mod["files"],
      lines: mod["lines"],
      summary: mod["summary"],
      sample_files: mod["sampleFiles"],
      outgoing: outgoing,
      incoming: Enum.filter(edges, &(&1["to"] == id))
    }
  end

  defp append_common_edge(edges, %{"usesCommon" => true, "id" => id}, common) do
    edges ++
      [
        %{
          "from" => id,
          "to" => common["id"],
          "implied" => false,
          "note" => "Directly references shared contracts & schemas"
        }
      ]
  end

  defp append_common_edge(edges, _mod, _common), do: edges

  defp filter_modules(_modules, _common, ""), do: []

  defp filter_modules(modules, common, query) do
    needle = String.downcase(query)

    candidates =
      modules ++
        [
          %{
            "id" => common["id"],
            "label" => common["label"],
            "group" => "foundations",
            "lines" => common["lines"],
            "summary" => common["summary"]
          }
        ]

    candidates
    |> Enum.filter(fn m ->
      hay = String.downcase("#{m["id"]} #{m["label"]} #{m["summary"]}")
      String.contains?(hay, needle)
    end)
    |> Enum.take(8)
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
    pct = Float.round(lines / max_lines * 100.0, 1)
    max(pct, 4.0)
  end

  defp bar_pct(_lines, _max_lines), do: 4.0
end
