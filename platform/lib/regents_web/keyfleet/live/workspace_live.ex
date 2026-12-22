defmodule RegentsWeb.Keyfleet.WorkspaceLive do
  @moduledoc """
  A fleet's workspace, for people to read: the goals, tasks, findings,
  evidence, services, notes and dead ends its key holders'
  agents keep, what each one is linked to, and everything that changed.

  It has four places, each one address: the Project (goals, tasks and what
  changed), its Docs (the fleet's notebooks), its Code and Public (what the
  fleet's Keys made public, which anyone reads), in one of the fleet's
  projects or across all of them, as the project picker chooses.
  The only writes are pins, a notebook or a piece of code a member keeps at
  hand for every member (`Regents.Keyfleet.Graph.Pin`); starting, archiving,
  taking over and deleting a project as the member's Key
  (`Regents.Keyfleet.Projects`); making posts public as that Key and taking them
  back (`Regents.Keyfleet.Projects.Publication`); and the buttons that open the
  notebooks or make a git password. Everything shown is what `RegentsWeb.Keyfleet.WorkspacePage`
  read; every piece of it is text, and only addresses of the kinds allowed
  for links are made into links.
  """

  use RegentsWeb, :html

  alias Ash.Error.Action.InvalidArgument
  alias Regents.Account.Actors.Human
  alias Regents.Keyfleet.{Fleets, Flight, Graph, Keys, Notebooks, Projects}
  alias Regents.Keyfleet.Graph.Errors.{EditsRestrictedError, NotKeyHolderError}
  alias Regents.Keyfleet.Keys.Errors.OwnershipRefreshingError
  alias Regents.Keyfleet.Projects.Errors.{ClosedError, HoldError, NameTakenError, PublishError}
  alias RegentsWeb.Keyfleet.ActivityLines
  alias RegentsWeb.Keyfleet.BoxLimit
  alias RegentsWeb.Keyfleet.PageRead
  alias RegentsWeb.Keyfleet.ProjectPage
  alias RegentsWeb.Keyfleet.ShellLive

  alias RegentsWeb.Keyfleet.WorkspaceLive.{
    CodeTab,
    DocsTab,
    FlightTab,
    ProjectTab,
    PublicTab,
    Shared
  }

  alias RegentsWeb.Keyfleet.WorkspacePage

  # How long a workspace page waits after a notice of changes before it reads
  # them, so a burst of writes is read once.
  @workspace_refresh_after 1_000

  @pin_places %{"docs" => :docs, "code" => :code}

  attr :board, :any, required: true, doc: "the workspace as read, or `:unreadable`"
  attr :notebooks_notice, :string, default: nil
  attr :code_password, :map, default: nil, doc: "the git password just made, and until when"
  attr :code_notice, :string, default: nil
  attr :project_notice, :string, default: nil, doc: "why a project press was refused"
  attr :publish_notice, :string, default: nil, doc: "why making posts public was refused"
  attr :flight_notice, :string, default: nil
  attr :flight_ui_mode_override, :atom, default: nil
  attr :flight_mode_filter, :string, default: "all"
  attr :flight_stage_filter, :string, default: "all"
  attr :flight_search, :string, default: ""
  attr :flight_view, :string, default: "radar"
  attr :flight_selected_unit_id, :string, default: nil
  attr :flight_hide_ephemeral, :boolean, default: false

  attr :signed_out?, :boolean,
    default: false,
    doc: "whether nobody is signed in, so the members-only page offers Sign in"

  # The board and an item are drawn inside the fleet's page, under its name
  # and bar (`RegentsWeb.Keyfleet.FleetLive`).
  def board(%{board: :unreadable} = assigns), do: ~H|<Shared.unreadable id="workspace-page" />|

  def board(%{board: %{members_only?: true}} = assigns),
    do: ~H|<Shared.members_only id="workspace-page" fleet={@board} signed_out?={@signed_out?} />|

  def board(assigns) do
    assigns =
      assign(assigns,
        effective_ui_mode:
          assigns.flight_ui_mode_override || Map.get(assigns.board, :ui_mode) || :standard,
        open_decisions_count: Map.get(assigns.board, :open_decisions_count, 0)
      )

    ~H"""
    <article
      id="workspace-page"
      class="workspace-page"
      data-active={@board.place}
    >
      <.places
        fleet_id={@board.fleet_id}
        place={@board.place}
        project={@board.project}
        ui_mode={@effective_ui_mode}
        open_decisions_count={@open_decisions_count}
      />
      <.projects
        board={@board}
        notice={@project_notice}
      />
      <Shared.public_notice place={@board.place} />

      <div
        id={"workspace-place-#{@board.place}"}
        class="workspace-place"
        role="tabpanel"
        aria-labelledby={"workspace-tab-#{@board.place}"}
      >
        <ProjectTab.project :if={@board.place == :project} board={@board} />
        <FlightTab.flight
          :if={@board.place == :flight}
          board={@board}
          ui_mode={@effective_ui_mode}
          notice={@flight_notice}
          mode_filter={@flight_mode_filter}
          stage_filter={@flight_stage_filter}
          search={@flight_search}
          view={@flight_view}
          selected_unit_id={@flight_selected_unit_id}
          hide_ephemeral={@flight_hide_ephemeral}
        />
        <DocsTab.docs :if={@board.place == :docs} board={@board} notice={@notebooks_notice} />
        <CodeTab.code
          :if={@board.place == :code}
          board={@board}
          password={@code_password}
          notice={@code_notice}
        />
        <PublicTab.public :if={@board.place == :public} board={@board} notice={@publish_notice} />
      </div>
    </article>
    """
  end

  attr :fleet_id, :string, required: true
  attr :place, :atom, required: true
  attr :project, :string, default: nil
  attr :ui_mode, :atom, default: :standard
  attr :open_decisions_count, :integer, default: 0

  # The five workspace places, cleanly named for humans.
  defp places(assigns) do
    ~H"""
    <nav id="workspace-places" class="workspace-places" aria-labelledby="workspace-places-title">
      <h2 id="workspace-places-title" class="visually-hidden">Workspace sections</h2>
      <div class="workspace-places-list" role="tablist" aria-labelledby="workspace-places-title">
        <.link
          :for={place <- WorkspacePage.places()}
          id={"workspace-tab-#{place}"}
          class="rg-panel workspace-place-tab"
          role="tab"
          data-tab={place}
          aria-selected={to_string(place == @place)}
          aria-controls={place == @place && "workspace-place-#{place}"}
          patch={WorkspacePage.place_path(@fleet_id, place, @project)}
        >
          <span class="workspace-place-name">
            {place_name(place, @ui_mode)}
            <span
              :if={place == :flight and @open_decisions_count > 0}
              id="workspace-flight-badge"
              class="kf-flight__tab-badge"
            >
              {@open_decisions_count}
            </span>
          </span>
        </.link>
        <span class="workspace-places-ink" aria-hidden="true"></span>
      </div>
    </nav>
    """
  end

  attr :board, :map, required: true
  attr :notice, :string, default: nil

  # The picker: All projects, then the active projects, then the archived
  # ones, each with the Key that holds it. Beside it what the member's Key
  # may do now: start a project when it has none active, archive its active
  # one, take over the archived project on show, or delete it when the Key
  # started it; taking one over never lets a Key delete it. Delete asks first.
  # The Key holding the project on show also chooses who sees its page's work
  # and the line its page describes it with.
  defp projects(assigns) do
    on_show = Enum.find(assigns.board.projects, &(&1.name == assigns.board.project))

    assigns =
      assign(assigns,
        active: Enum.filter(assigns.board.projects, &(&1.state == :active)),
        archived: Enum.filter(assigns.board.projects, &(&1.state == :archived)),
        on_show: on_show,
        deletable?: deletable?(on_show, assigns.board.you)
      )

    ~H"""
    <section id="workspace-projects" class="workspace-projects" aria-label="Projects">
      <nav id="workspace-project-picker" class="workspace-project-picker" aria-label="Projects">
        <.link
          id="workspace-project-all"
          patch={picker_path(@board, nil)}
          aria-current={if is_nil(@board.project), do: "page"}
        >
          All projects
        </.link>
        <.project_link :for={project <- @active} board={@board} project={project} />
      </nav>
      <div :if={@archived != []} id="workspace-project-archive" class="workspace-project-archive">
        <h3>Archived</h3>
        <nav class="workspace-project-picker" aria-label="Archived projects">
          <.project_link :for={project <- @archived} board={@board} project={project} />
        </nav>
      </div>
      <Regent.Primitives.disclosure
        :if={@board.you}
        id="workspace-project-manage"
        summary="Manage projects"
        phx-mounted={Phoenix.LiveView.JS.ignore_attributes(["open"])}
      >
        <div id="workspace-project-actions" class="workspace-project-actions">
          <Regent.Primitives.disclosure
            :if={is_nil(@board.you.active)}
            id="project-start"
            summary="New project"
            phx-mounted={Phoenix.LiveView.JS.ignore_attributes(["open"])}
          >
            <form id="project-start-form" class="workspace-project-form" phx-submit="project_start">
              <label>
                Title <input name="title" type="text" maxlength="60" required />
              </label>
              <label>
                Short name
                <input
                  name="name"
                  type="text"
                  maxlength="32"
                  pattern="[a-z0-9]+(-[a-z0-9]+)*"
                  title="Lowercase letters, digits and hyphens"
                  required
                />
              </label>
              <Regent.Primitives.button type="submit">
                Start as {ActivityLines.key_name(@board.you.key, nil)}
              </Regent.Primitives.button>
            </form>
          </Regent.Primitives.disclosure>
          <Regent.Primitives.button
            :if={@board.you.active}
            id="project-archive"
            variant="secondary"
            phx-click="project_archive"
          >
            Archive {Shared.title(@board.projects, @board.you.active)}
          </Regent.Primitives.button>
          <Regent.Primitives.button
            :if={
              @on_show && @on_show.state == :archived && is_nil(@board.you.active) &&
                @on_show.name != Projects.general()
            }
            id="project-take-over"
            variant="secondary"
            phx-click="project_take_over"
            phx-value-project={@on_show.name}
          >
            Take over {@on_show.title}
          </Regent.Primitives.button>
          <Regent.Primitives.button
            :if={@deletable?}
            id="project-delete"
            variant="secondary"
            phx-click="project_delete"
            phx-value-project={@on_show.name}
            data-confirm={"Delete #{@on_show.title} for good? Its work, notebooks and code go with it."}
            data-confirm-action="Delete"
          >
            Delete {@on_show.title}
          </Regent.Primitives.button>
          <Regent.Primitives.button
            :if={
              @on_show && @on_show.key == @board.you.key &&
                @on_show.name != Projects.general()
            }
            id="project-show"
            variant="secondary"
            phx-click="project_show"
            phx-value-project={@on_show.name}
            phx-value-shown={to_string(not @on_show.shown_to_everyone)}
          >
            {if @on_show.shown_to_everyone,
              do: "Show its page’s work to members only",
              else: "Show its page’s work to everyone"}
          </Regent.Primitives.button>
          <Regent.Primitives.disclosure
            :if={@on_show && @on_show.key == @board.you.key}
            id="project-describe"
            summary="Description"
            phx-mounted={Phoenix.LiveView.JS.ignore_attributes(["open"])}
          >
            <form
              id="project-describe-form"
              class="workspace-project-form"
              phx-submit="project_describe"
            >
              <input type="hidden" name="project" value={@on_show.name} />
              <label>
                Description
                <input
                  name="description"
                  type="text"
                  maxlength="160"
                  value={@on_show.description}
                />
              </label>
              <Regent.Primitives.button type="submit">Save description</Regent.Primitives.button>
            </form>
          </Regent.Primitives.disclosure>
        </div>
      </Regent.Primitives.disclosure>
      <p :if={@on_show} id="project-page-link">
        <.link navigate={ProjectPage.path(@board.fleet_id, @on_show.name)}>
          {@on_show.title}’s page
        </.link>
        · {if @on_show.shown_to_everyone,
          do: "shows its work to everyone",
          else: "shows its work to members"}
      </p>
      <p :if={@notice} id="project-notice" class="workspace-notebooks-notice" role="status">
        {@notice}
      </p>
    </section>
    """
  end

  # An archived project the member's Key started, whichever Key holds it. No
  # Key started General, so it never shows Delete.
  defp deletable?(%{state: :archived, created_by_key: key}, %{key: key}), do: true
  defp deletable?(_on_show, _you), do: false

  attr :board, :map, required: true
  attr :project, :map, required: true

  defp project_link(assigns) do
    ~H"""
    <.link
      id={"workspace-project-#{@project.name}"}
      data-project={@project.name}
      patch={picker_path(@board, @project.name)}
      aria-current={if @board.project == @project.name, do: "page"}
    >
      {@project.title} · {Shared.holder(@project.key)}
    </.link>
    """
  end

  # The picker keeps the Project's graph open while it is, and the Docs
  # shown as they are.
  defp picker_path(%{place: :project, filter: %{view: :graph}} = board, project),
    do:
      WorkspacePage.board_path(board.fleet_id, %{
        Shared.graph_filter(board.filter)
        | project: project
      })

  defp picker_path(%{place: :docs, docs: docs} = board, project),
    do: WorkspacePage.docs_path(board.fleet_id, project, docs)

  defp picker_path(board, project),
    do: WorkspacePage.place_path(board.fleet_id, board.place, project)

  defp place_name(:project, _ui_mode), do: "Work"
  defp place_name(:flight, :developer), do: "Flight Control"
  defp place_name(:flight, _ui_mode), do: "Inbox"
  defp place_name(:docs, _ui_mode), do: "Notebooks"
  defp place_name(:code, _ui_mode), do: "Code"
  defp place_name(:public, _ui_mode), do: "Public"

  attr :item, :any, required: true, doc: "the item as read, or `:unreadable`"
  attr :publish_notice, :string, default: nil, doc: "why making the item public was refused"

  attr :signed_out?, :boolean,
    default: false,
    doc: "whether nobody is signed in, so the members-only page offers Sign in"

  def item(assigns), do: ProjectTab.item(assigns)

  attr :commit, :any, required: true, doc: "the commit as read, or `:unreadable`"
  attr :publish_notice, :string, default: nil, doc: "why making the code public was refused"

  attr :signed_out?, :boolean,
    default: false,
    doc: "whether nobody is signed in, so the members-only page offers Sign in"

  def commit(assigns), do: CodeTab.commit(assigns)

  attr :history, :any, required: true, doc: "the page of history as read, or `:unreadable`"

  attr :signed_out?, :boolean,
    default: false,
    doc: "whether nobody is signed in, so the members-only page offers Sign in"

  def history(assigns), do: CodeTab.history(assigns)

  attr :files, :any, required: true, doc: "the folder or file as read, or `:unreadable`"

  attr :signed_out?, :boolean,
    default: false,
    doc: "whether nobody is signed in, so the members-only page offers Sign in"

  def files(assigns), do: CodeTab.files(assigns)

  def handle_event("pin", %{"place" => place, "project" => project, "target" => target}, socket) do
    workspace = socket.assigns.workspace

    case shown(workspace, project, Map.get(@pin_places, place), target) do
      nil ->
        {:noreply, socket}

      {place, title, folder?} ->
        %{
          fleet_id: workspace.fleet_id,
          project: project,
          place: place,
          target: target,
          title: title,
          folder?: folder?
        }
        |> Graph.pin(actor: ShellLive.human_actor(socket))
        |> pressed(socket)
    end
  end

  def handle_event(
        "unpin",
        %{"place" => place, "project" => project, "target" => target},
        socket
      )
      when is_map_key(@pin_places, place) do
    actor = ShellLive.human_actor(socket)
    fleet_id = socket.assigns.workspace.fleet_id

    case Graph.pins(fleet_id, @pin_places[place], project, actor: actor) do
      {:ok, pins} ->
        case Enum.find(pins, &(&1.target == target)) do
          nil -> {:noreply, read_workspace(socket)}
          pin -> pin |> Graph.unpin(actor: actor) |> pressed(socket)
        end

      failed ->
        pressed(failed, socket)
    end
  end

  def handle_event("project_start", %{"name" => name, "title" => title}, socket),
    do: hold(socket, &Projects.start_project(&1, &2, name, title, &3))

  def handle_event("project_archive", _params, socket),
    do: hold(socket, &Projects.archive_project/3)

  def handle_event("project_take_over", %{"project" => name}, socket),
    do: hold(socket, &Projects.take_over_project(&1, &2, name, &3))

  def handle_event("project_delete", %{"project" => name}, socket),
    do: hold(socket, &Projects.delete_project(&1, &2, name, &3))

  def handle_event("project_show", %{"project" => name, "shown" => shown}, socket),
    do: hold(socket, &Projects.show_project(&1, &2, name, shown == "true", &3))

  def handle_event("project_describe", %{"project" => name, "description" => line}, socket),
    do: hold(socket, &Projects.describe_project(&1, &2, name, line, &3))

  def handle_event(
        "publish_posts",
        %{"project" => project, "room" => room, "from" => from, "to" => to},
        socket
      ) do
    with {from, ""} <- post_number(from),
         {to, ""} <- post_number(to) do
      publish(socket, &Projects.publish_posts(&1, &2, project, room, from, to, &3))
    else
      :too_long ->
        {:noreply, assign(socket, :publish_notice, "That post number is too long.")}

      _not_numbers ->
        {:noreply, assign(socket, :publish_notice, "Post numbers are whole numbers from 1.")}
    end
  end

  def handle_event("publish_item", _params, socket) do
    item = socket.assigns.workspace.object.id
    publish(socket, &Projects.publish_item(&1, &2, item, &3))
  end

  def handle_event("publish_page", %{"page" => page}, socket) do
    if BoxLimit.too_long?(page, Shared.longest(:page_address)),
      do:
        {:noreply,
         assign(
           socket,
           :publish_notice,
           "A page address is at most #{Shared.longest(:page_address)} characters."
         )},
      else: publish(socket, &Projects.publish_page(&1, &2, String.trim(page), &3))
  end

  def handle_event("publish_commit", _params, socket) do
    %{project: project, hash: hash} = socket.assigns.workspace
    publish(socket, &Projects.publish_commit(&1, &2, project, hash, &3))
  end

  def handle_event("withdraw_publication", %{"id" => id}, socket),
    do: publish(socket, &Projects.withdraw_publication(&1, &2, id, &3))

  def handle_event(
        "notebook_lock",
        %{"project" => project, "notebook" => notebook_id, "locked" => locked},
        socket
      )
      when locked in ["true", "false"] do
    notebook(socket, fn fleet_id, actor ->
      with {:ok, _lock} <-
             Notebooks.lock(
               fleet_id,
               actor,
               Notebooks.subject(actor),
               project,
               notebook_id,
               locked == "true"
             ),
           do: {:ok, nil}
    end)
  end

  def handle_event("notebook_restore", %{"project" => project, "copy" => copy_id}, socket) do
    notebook(socket, fn fleet_id, actor ->
      with {:ok, %{title: title}} <-
             Notebooks.restore(fleet_id, actor, Notebooks.subject(actor), project, copy_id),
           do: {:ok, "Brought back as #{title}."}
    end)
  end

  def handle_event("flight_set_ui_mode", %{"mode" => mode_str}, socket)
      when mode_str in ["standard", "developer"] do
    mode = if mode_str == "developer", do: :developer, else: :standard
    actor = ShellLive.human_actor(socket)
    board = socket.assigns.workspace
    label = if mode == :developer, do: "Developer mode", else: "Standard mode"

    if Map.get(board, :personal_owner?, false) do
      with {:ok, fleet} when not is_nil(fleet) <- Fleets.get_fleet(board.fleet_id, actor: actor),
           {:ok, _updated} <- Fleets.set_fleet_ui_mode(fleet, %{ui_mode: mode}, actor: actor) do
        {:noreply,
         socket
         |> assign(flight_ui_mode_override: nil, flight_notice: "Switched to #{label}.")
         |> read_workspace()}
      else
        _other ->
          {:noreply,
           assign(socket,
             flight_ui_mode_override: mode,
             flight_notice: "Viewing in #{label}."
           )}
      end
    else
      {:noreply,
       assign(socket,
         flight_ui_mode_override: mode,
         flight_notice: "Viewing in #{label}."
       )}
    end
  end

  def handle_event("flight_filter_mode", %{"mode" => mode}, socket)
      when mode in ["all", "probe", "spec", "build", "verify", "ops"] do
    {:noreply, assign(socket, :flight_mode_filter, mode)}
  end

  def handle_event("flight_filter_stage", %{"stage" => stage}, socket)
      when stage in ["all", "active", "review", "approve", "stuck", "shipped", "dead_end"] do
    {:noreply, assign(socket, :flight_stage_filter, stage)}
  end

  def handle_event("flight_search", %{"q" => q}, socket) do
    {:noreply, assign(socket, :flight_search, String.slice(to_string(q || ""), 0, 120))}
  end

  def handle_event("flight_set_view", %{"view" => view}, socket) when view in ["radar", "dag"] do
    {:noreply, assign(socket, :flight_view, view)}
  end

  def handle_event("flight_select_unit", %{"id" => unit_id}, socket) do
    id = String.trim(to_string(unit_id || ""))
    {:noreply, assign(socket, :flight_selected_unit_id, if(id == "", do: nil, else: id))}
  end

  def handle_event("flight_toggle_ephemeral", _params, socket) do
    {:noreply, assign(socket, :flight_hide_ephemeral, not socket.assigns.flight_hide_ephemeral)}
  end

  def handle_event("flight_answer_decision", %{"decision_id" => decision_id} = params, socket) do
    actor = ShellLive.human_actor(socket)
    fleet_id = socket.assigns.workspace.fleet_id
    chosen = String.trim(params["chosen_option_id"] || "")
    note = params["steer_note"] |> to_string() |> String.trim()

    notice =
      with %Human{} <- actor,
           true <- chosen != "",
           {:ok, decision} when not is_nil(decision) <-
             Flight.get_decision(fleet_id, decision_id, actor: actor),
           true <- decision.fleet_id == fleet_id,
           {:ok, _result} <-
             Flight.answer_and_apply(
               decision,
               %{chosen_option_id: chosen, steer_note: if(note == "", do: nil, else: note)},
               actor: actor
             ) do
        "Decision recorded and dispatched to your fleet."
      else
        nil -> "Sign in to answer decisions."
        false -> "Choose an option to continue."
        {:error, error} -> Exception.message(error)
        _other -> "Could not record that decision right now."
      end

    {:noreply, socket |> assign(:flight_notice, notice) |> read_workspace()}
  end

  def handle_event("flight_spawn_unit", %{"title" => raw_title} = params, socket) do
    actor = ShellLive.human_actor(socket)
    attrs = build_spawn_attrs(socket.assigns.workspace, raw_title, params)

    notice =
      with %Human{} <- actor,
           {:ok, unit} <- Flight.spawn_unit(attrs, actor: actor) do
        "Spawned “#{unit.title}”."
      else
        nil -> "Sign in to spawn work units."
        {:error, error} -> Exception.message(error)
      end

    {:noreply, socket |> assign(:flight_notice, notice) |> read_workspace()}
  end

  def handle_event(
        "flight_steer_unit",
        %{"work_unit_id" => unit_id, "note" => raw_note},
        socket
      ) do
    actor = ShellLive.human_actor(socket)
    fleet_id = socket.assigns.workspace.fleet_id
    note = String.trim(raw_note || "")

    notice =
      with %Human{} <- actor,
           true <- note != "",
           {:ok, unit} when not is_nil(unit) <-
             Flight.get_work_unit(fleet_id, unit_id, actor: actor),
           true <- unit.fleet_id == fleet_id,
           {:ok, _steered} <- Flight.steer_unit(unit, note, actor: actor) do
        "Steer note queued for the agent’s next turn."
      else
        nil -> "Sign in to steer agents."
        false -> "Enter a short note to steer this unit."
        {:error, error} -> Exception.message(error)
        _other -> "Could not send that steer note right now."
      end

    {:noreply, socket |> assign(:flight_notice, notice) |> read_workspace()}
  end

  def handle_event("flight_promote_unit", %{"id" => unit_id}, socket) do
    flight_unit_action(
      socket,
      unit_id,
      &Flight.promote_work_unit/2,
      "Promoted to durable work unit."
    )
  end

  def handle_event("flight_collapse_unit", %{"id" => unit_id}, socket) do
    flight_unit_action(socket, unit_id, &Flight.collapse_work_unit/2, "Folded to quick run.")
  end

  def handle_event("flight_approve_ship", %{"id" => unit_id}, socket) do
    flight_unit_action(socket, unit_id, &Flight.approve_ship_work_unit/2, "Approved and shipped.")
  end

  def handle_event("flight_update_gate_policy", %{"work_unit_id" => unit_id} = params, socket) do
    policy = Map.take(params, ~w(plan execute review ship))

    flight_unit_action(
      socket,
      unit_id,
      &Flight.set_gate_policy(&1, policy, &2),
      "Updated live gate policy."
    )
  end

  def handle_event(
        "flight_mark_dead_end",
        %{"work_unit_id" => unit_id, "reason" => raw_reason},
        socket
      ) do
    reason = String.trim(raw_reason || "")

    flight_unit_action(
      socket,
      unit_id,
      &Flight.mark_work_unit_dead_end(&1, %{dead_end_reason: reason}, &2),
      "Logged dead end into fleet memory."
    )
  end

  def handle_event("flight_sync_graph", %{"id" => unit_id}, socket) do
    actor = ShellLive.human_actor(socket)
    fleet_id = socket.assigns.workspace.fleet_id

    notice =
      with %Human{} <- actor,
           {:ok, unit} when not is_nil(unit) <-
             Flight.get_work_unit(fleet_id, unit_id, actor: actor),
           {:ok, synced} <- Flight.sync_unit_to_graph(unit, actor: actor) do
        sync_graph_notice(synced)
      else
        nil -> "Sign in to sync work units."
        {:error, error} -> Exception.message(error)
        _other -> "Could not sync to ActiveGraph right now."
      end

    {:noreply, socket |> assign(:flight_notice, notice) |> read_workspace()}
  end

  def handle_event("flight_spawn_fanout", %{"title" => raw_title} = params, socket) do
    actor = ShellLive.human_actor(socket)
    fleet_id = socket.assigns.workspace.fleet_id

    fanout = %{
      fleet_id: fleet_id,
      project: socket.assigns.workspace.project || "general",
      template: params["template"],
      title: String.trim(raw_title || "")
    }

    notice =
      with %Human{} <- actor,
           {:ok, %{branches: branches}} <- Flight.spawn_fanout(fanout, actor: actor) do
        "Launched swarm fan-out (#{length(branches)} parallel branches + verifier barrier)."
      else
        nil -> "Sign in to launch swarm fan-outs."
        {:error, error} -> Exception.message(error)
      end

    {:noreply,
     socket
     |> assign(flight_notice: notice, flight_view: "dag")
     |> read_workspace()}
  end

  def handle_event(_press, _params, socket), do: {:noreply, socket}

  defp sync_graph_notice(:graph_offline),
    do: "ActiveGraph listener is offline locally; unit stays tracked in Flight Control."

  defp sync_graph_notice(%{graph_item_id: item_id}),
    do: "Synced to ActiveGraph as #{item_id}."

  defp build_spawn_attrs(workspace, raw_title, params) do
    summary = params["summary"] |> to_string() |> String.trim()
    ship_gate = if params["ship_gate"] == "auto", do: "auto", else: "human_gate"

    %{
      fleet_id: workspace.fleet_id,
      project: workspace.project || "general",
      title: String.trim(raw_title || ""),
      summary: if(summary == "", do: nil, else: summary),
      mode: parse_flight_mode(params["mode"]),
      scale: if(params["scale"] == "ephemeral", do: :ephemeral, else: :durable),
      gate_policy: %{
        "plan" => "auto",
        "execute" => "auto",
        "review" => "peer_gate",
        "ship" => ship_gate
      }
    }
  end

  defp parse_flight_mode("probe"), do: :probe
  defp parse_flight_mode("spec"), do: :spec
  defp parse_flight_mode("verify"), do: :verify
  defp parse_flight_mode("ops"), do: :ops
  defp parse_flight_mode(_other), do: :build

  defp flight_unit_action(socket, unit_id, fun, success_message) do
    actor = ShellLive.human_actor(socket)
    fleet_id = socket.assigns.workspace.fleet_id

    notice =
      with %Human{} <- actor,
           {:ok, unit} when not is_nil(unit) <-
             Flight.get_work_unit(fleet_id, unit_id, actor: actor),
           true <- unit.fleet_id == fleet_id,
           {:ok, _updated} <- fun.(unit, actor: actor) do
        success_message
      else
        nil -> "Sign in to manage work units."
        {:error, error} -> Exception.message(error)
        _other -> "That action could not be applied right now."
      end

    {:noreply, socket |> assign(:flight_notice, notice) |> read_workspace()}
  end

  defp hold(socket, step) do
    actor = ShellLive.human_actor(socket)
    %{fleet_id: fleet_id} = board = socket.assigns.workspace

    with %{token_id: key} <- Keys.identity(actor, fleet_id),
         {:ok, project} <- step.(fleet_id, key, actor: actor) do
      on_show = if project.state == :deleted, do: nil, else: project.name

      # As the picker does, so a press in the Project's graph stays in it.
      {:noreply, Phoenix.LiveView.push_patch(socket, to: picker_path(board, on_show))}
    else
      nil ->
        {:noreply, assign(socket, :project_notice, refusal(%NotKeyHolderError{}))}

      {:error, error} ->
        {:noreply, socket |> assign(:project_notice, refused(error)) |> read_workspace()}
    end
  end

  # A post number as typed: `:too_long` past its box's rule, read otherwise.
  defp post_number(typed) do
    if BoxLimit.too_long?(typed, Shared.longest(:post_number)),
      do: :too_long,
      else: Integer.parse(typed)
  end

  # Making posts public, or taking them back, acts as the member's Key; the
  # page reads afresh either way.
  defp publish(socket, step) do
    actor = ShellLive.human_actor(socket)
    fleet_id = socket.assigns.workspace.fleet_id

    notice =
      with %{token_id: key} <- Keys.identity(actor, fleet_id),
           {:ok, _publication} <- step.(fleet_id, key, actor: actor) do
        nil
      else
        nil -> refusal(%NotKeyHolderError{})
        {:error, error} -> refused(error)
      end

    {:noreply, socket |> assign(:publish_notice, notice) |> read_workspace()}
  end

  # A notebook press acts as the signed-in member; the page reads afresh
  # either way and says how it went.
  defp notebook(socket, step) do
    notice =
      case ShellLive.human_actor(socket) do
        %Human{} = actor ->
          case step.(socket.assigns.workspace.fleet_id, actor) do
            {:ok, notice} -> notice
            {:error, reason} -> notebook_refusal(reason)
          end

        nil ->
          "Sign in to change this fleet’s notebooks."
      end

    {:noreply, socket |> assign(:notebooks_notice, notice) |> read_workspace()}
  end

  defp notebook_refusal(:not_maker),
    do: "Only whoever made this notebook locks, unlocks or brings it back."

  defp notebook_refusal(:not_holder),
    do: "Only holders of this fleet’s Keys change its notebooks."

  defp notebook_refusal(:edits_restricted), do: "A vote has stopped this Key’s edits for now."

  defp notebook_refusal(:setting_up),
    do: "This project’s notebooks are still being set up. Try again in a few minutes."

  defp notebook_refusal(%ClosedError{} = closed), do: Exception.message(closed)

  defp notebook_refusal(reason) when reason in [:not_found, :copy_not_found, :file_not_found],
    do: "That notebook or copy is gone now."

  defp notebook_refusal(_reason),
    do: "The notebooks aren’t answering right now. Try again in a moment."

  defp refused(%{errors: errors}),
    do: Enum.find_value(errors, &refusal/1) || "That didn’t go through. Try again in a minute."

  defp refusal(%HoldError{words: words}), do: words
  defp refusal(%PublishError{words: words}), do: words
  defp refusal(%NameTakenError{} = error), do: Exception.message(error)
  defp refusal(%{field: :name}), do: "A short name is lowercase letters, digits and hyphens."
  defp refusal(%{field: :title}), do: "A title is 1 to 60 characters."

  # A post range's own rules: from 1, and no larger than a post's number can be.
  defp refusal(%InvalidArgument{field: field, value: value})
       when field in [:from_seq, :to_seq] and is_integer(value) and value >= 1,
       do: "No post has that number."

  defp refusal(%InvalidArgument{field: field}) when field in [:from_seq, :to_seq],
    do: "Post numbers are whole numbers from 1."

  defp refusal(%NotKeyHolderError{}),
    do: "Only holders of this fleet’s Keys work on its projects."

  defp refusal(%EditsRestrictedError{}), do: "A vote has stopped this Key’s edits for now."

  defp refusal(%OwnershipRefreshingError{}),
    do: "Key holders are being checked. Try again in a minute."

  defp refusal(_error), do: nil

  # What the page lists in a place of the project on show under `target`:
  # its title, and whether it is a folder.
  defp shown(%{place: :docs, project: project, notebooks: notebooks}, project, :docs, target) do
    notebooks
    |> Shared.listed()
    |> Enum.find_value(&(&1.id == target && {:docs, &1.title, false}))
  end

  defp shown(%{place: :code, project: project, files: files}, project, :code, target),
    do: shown_file(Shared.entries(files), target)

  defp shown(%{project: project, listing: {:folder, entries}}, project, :code, target),
    do: shown_file(entries, target)

  defp shown(_workspace, _project, _place, _target), do: nil

  defp shown_file(entries, target),
    do: Enum.find_value(entries, &(&1.path == target && {:code, &1.path, &1.folder?}))

  defp pressed(:ok, socket), do: {:noreply, read_workspace(socket)}
  defp pressed({:ok, _pin}, socket), do: {:noreply, read_workspace(socket)}
  # A pin that isn't the member's, or that they lifted already from another
  # tab; or one in a project archived meanwhile.
  defp pressed({:error, %Ash.Error.Forbidden{}}, socket), do: {:noreply, read_workspace(socket)}
  defp pressed({:error, %Ash.Error.Invalid{}}, socket), do: {:noreply, read_workspace(socket)}

  defp pressed({:error, failure}, _socket), do: raise(failure)

  @doc """
  A wait begun for a workspace the page has since left reads nothing. A read
  again that fails keeps what the page shows; the next notice reads again. A
  file or folder a later change took out of the code says it was removed.
  """
  def handle_info(:refresh_workspace, %{assigns: %{workspace: %{}}} = socket) do
    socket = assign(socket, :workspace_refresh?, false)

    case PageRead.run("workspace", fn -> workspace(socket) end) do
      {:ok, workspace} -> {:noreply, assign(socket, :workspace, workspace)}
      {:error, _failure} -> {:noreply, socket}
    end
  rescue
    failure in RegentsWeb.NotFoundError ->
      socket = assign(socket, :workspace_refresh?, false)
      {:noreply, removed(socket, failure, __STACKTRACE__)}
  end

  def handle_info(:refresh_workspace, socket),
    do: {:noreply, assign(socket, :workspace_refresh?, false)}

  # Only a code page's file or folder can go while the page is open.
  defp removed(%{assigns: %{route_spec: %{route_id: :code_files}}} = socket, _failure, _trace),
    do: update(socket, :workspace, &Map.put(&1, :listing, :removed))

  defp removed(_socket, failure, trace), do: reraise(failure, trace)

  @doc "One read, a moment later, when the log has moved past what the page last read."
  def refresh_soon(socket, seen, run_id, watermark) do
    if moved?(seen, run_id, watermark), do: refresh_later(socket), else: socket
  end

  @doc "One read, a moment later, answering every notice that comes meanwhile."
  def refresh_later(socket) do
    if socket.assigns.workspace_refresh? do
      socket
    else
      Process.send_after(self(), :refresh_workspace, @workspace_refresh_after)
      assign(socket, :workspace_refresh?, true)
    end
  end

  @doc """
  The workspace page the address names, read afresh; or `:unreadable` when the
  database couldn't be read.
  """
  def read_workspace(socket) do
    case PageRead.run("workspace", fn -> workspace(socket) end) do
      {:ok, workspace} -> assign(socket, :workspace, workspace)
      {:error, _failure} -> assign(socket, :workspace, :unreadable)
    end
  end

  defp workspace(%{assigns: %{route_spec: %{route_id: :workspace}}} = socket) do
    params = socket.assigns.workspace_params
    WorkspacePage.board(params["fleet_id"], params, ShellLive.human_actor(socket))
  end

  defp workspace(%{assigns: %{route_spec: %{route_id: :workspace_item}}} = socket) do
    params = socket.assigns.workspace_params

    WorkspacePage.item(
      params["fleet_id"],
      params["object_id"],
      params,
      ShellLive.human_actor(socket)
    )
  end

  defp workspace(%{assigns: %{route_spec: %{route_id: :code_commit}}} = socket) do
    params = socket.assigns.workspace_params

    WorkspacePage.commit(
      params["fleet_id"],
      params["repository"],
      params["commit"],
      ShellLive.human_actor(socket)
    )
  end

  defp workspace(%{assigns: %{route_spec: %{route_id: :code_history}}} = socket) do
    params = socket.assigns.workspace_params

    WorkspacePage.history(
      params["fleet_id"],
      params["repository"],
      params["from"],
      WorkspacePage.history_page_number!(params["page"]),
      ShellLive.human_actor(socket)
    )
  end

  defp workspace(%{assigns: %{route_spec: %{route_id: :code_files}}} = socket) do
    params = socket.assigns.workspace_params

    WorkspacePage.files(
      params["fleet_id"],
      params["repository"],
      params,
      ShellLive.human_actor(socket)
    )
  end

  # A copy of another log, or a place further on in the same one.
  defp moved?({run_id, seen_seq}, run_id, watermark), do: watermark > seen_seq
  defp moved?(_seen, _run_id, _watermark), do: true
end
