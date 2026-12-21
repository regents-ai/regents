defmodule RegentsWeb.Techtree.ArchitectureLive do
  @moduledoc """
  Interactive Techtree + Uplift Factory Architecture Map at `/techtree/architecture`.

  Reads its machine-extracted graph snapshot, live platform telemetry, guided
  lane tours, and Markdown export exclusively through `Regents.Techtree.Architecture`,
  and delegates rendering to `RegentsWeb.Techtree.Components.Architecture`.
  """

  use RegentsWeb, :live_view

  alias Regents.Techtree.Architecture
  alias RegentsWeb.Techtree.Components.Architecture, as: ArchUI
  alias RegentsWeb.Techtree.Layouts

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
    live_telemetry = Architecture.live_telemetry!()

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
       live_telemetry: live_telemetry,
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

    tab_paths = Map.new(assigns.tabs, fn tab -> {tab.id, build_path(assigns, view: tab.id)} end)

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
        tab_paths: tab_paths,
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
        <div id="techtree-arch-snapshot" data-snapshot={@snapshot_json} phx-update="ignore" hidden>
        </div>

        <ArchUI.header
          repos={@repos}
          snapshot={@snapshot}
          tabs={@tabs}
          view={@view}
          tab_paths={@tab_paths}
        />

        <ArchUI.kpi_strip
          summary={@summary}
          show_chain={@show_chain}
          query={@query}
          search_matches={@search_matches}
          checks_path={@tab_paths["checks"]}
        />

        <ArchUI.tours_panel
          tours={@tours}
          active_tour_id={@active_tour_id}
          active_tour={@active_tour}
          current_step={@current_step}
          playing={@playing}
          mod_by_id={@mod_by_id}
        />

        <ArchUI.map_view
          view={@view}
          summary={@summary}
          active_tour={@active_tour}
          active_tour_id={@active_tour_id}
          active_step={@active_step}
          current_step={@current_step}
          display_tour={@display_tour}
          show_chain={@show_chain}
          show_implied={@show_implied}
          has_focus={@has_focus}
          pinned_module={@pinned_module}
          pinned_group={@pinned_group}
          groups={@groups}
          group_by_id={@group_by_id}
          max_group_lines={@max_group_lines}
          mod_by_id={@mod_by_id}
          inspector={@inspector}
        />

        <ArchUI.matrix_view
          view={@view}
          modules={@modules}
          groups={@groups}
          matrix_group={@matrix_group}
          matrix_show_implied={@matrix_show_implied}
        />

        <ArchUI.checks_view
          view={@view}
          snapshot={@snapshot}
          summary={@summary}
          live_telemetry={@live_telemetry}
          implied_edges={@implied_edges}
          mod_by_id={@mod_by_id}
        />

        <ArchUI.footer_links />
        <ArchUI.edge_tooltip />
      </div>
    </Layouts.page>
    """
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
          "sources" => ["contracts"],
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
          "sources" => ["contracts"],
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
end
