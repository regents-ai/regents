defmodule RegentsWeb.Keyfleet.WorkspaceLive.ProjectTab do
  @moduledoc """
  Project tab and Workspace item detail views for `RegentsWeb.Keyfleet.WorkspaceLive`.
  """

  use RegentsWeb, :html

  alias Regents.Keyfleet.Fleets.Rules
  alias RegentsWeb.Keyfleet.ActivityLines
  alias RegentsWeb.Keyfleet.WorkspaceLive.Shared
  alias RegentsWeb.Keyfleet.WorkspacePage

  attr :board, :map, required: true

  # The Project as a board, or as a graph of its items and their links, under
  # how many of its goals and tasks stand where.
  def project(assigns) do
    ~H"""
    <.counts :if={@board.ready?} counts={@board.counts} />

    <nav id="workspace-views" class="workspace-views" aria-label="Project views">
      <.link
        :for={{view, label} <- [board: "Board", graph: "Graph"]}
        id={"workspace-view-#{view}"}
        class="rg-panel"
        patch={view_path(@board, view)}
        aria-current={if @board.filter.view == view, do: "page"}
      >
        {label}
      </.link>
    </nav>

    <Shared.unavailable :if={not @board.ready?} />
    <.board_view :if={@board.ready? and @board.filter.view == :board} board={@board} />
    <.graph_view :if={@board.ready? and @board.filter.view == :graph} board={@board} />
    """
  end

  attr :counts, :map, required: true

  # One line of numbers, each in the colour of where it stands as the graph
  # draws it; a number rolls to its new value when the work moves.
  defp counts(assigns) do
    ~H"""
    <dl id="workspace-counts" class="workspace-counts">
      <div :for={{standing, label, tone} <- counted()} data-standing={standing} data-tone={tone}>
        <dt>{label}</dt>
        <dd>
          <span
            id={"workspace-count-#{standing}"}
            phx-hook="MotionCount"
            data-variant={RegentsWeb.Motion.standard("count")}
          ><span data-count>{Rules.grouped(@counts[standing])}</span></span>
        </dd>
      </div>
    </dl>
    """
  end

  defp counted do
    [
      {:open_goals, "Open goals", "open"},
      {:open_tasks, "Open tasks", "open"},
      {:working, "In progress", "doing"},
      {:waiting_review, "Awaiting review", "waiting"},
      {:blocked, "Blocked", "held"},
      {:accepted, "Accepted", "done"}
    ]
  end

  # Switching keeps the kind of item shown, and the archived ones.
  defp view_path(board, :board),
    do:
      WorkspacePage.board_path(board.fleet_id, %{
        board.filter
        | view: :board,
          owner: nil,
          goal: nil
      })

  defp view_path(board, :graph),
    do: WorkspacePage.board_path(board.fleet_id, %{board.filter | view: :graph})

  attr :board, :map, required: true

  # The fleet's goals, its workstream and its items, with how work moves
  # between Keys beside them.
  defp board_view(assigns) do
    ~H"""
    <div class="workspace-grid">
      <div class="workspace-main">
        <section
          id="workspace-goals"
          class="workspace-panel workspace-items"
          aria-labelledby="workspace-goals-title"
        >
          <h2 id="workspace-goals-title">Goals</h2>
          <p class="workspace-detail">Ask your agent to join one, or to add its own.</p>
          <.goal_rows id="workspace-goal-rows" rows={@board.goals} fleet_id={@board.fleet_id} />
          <.link id="workspace-all-goals" class="workspace-more" patch={@board.all_goals}>
            See every goal
          </.link>
        </section>

        <section
          id="workspace-reviews"
          class="workspace-panel workspace-activity"
          aria-labelledby="workspace-reviews-title"
        >
          <h2 id="workspace-reviews-title">Reviews</h2>
          <p :if={@board.reviews == []} class="workspace-detail">Nothing awaits review.</p>
          <p :if={@board.reviews != []} class="workspace-detail">
            Submitted work awaiting review, the longest wait first.
          </p>
          <Shared.feed :let={task} id="workspace-review-rows" rows={@board.reviews} key={:id}>
            <p><.link patch={task.path}>{task.title}</.link></p>
          </Shared.feed>
        </section>

        <section
          class="workspace-panel workspace-activity"
          aria-labelledby="workspace-activity-title"
        >
          <h2 id="workspace-activity-title">Workstream</h2>
          <Shared.feed :let={line} id="workspace-activity" rows={@board.activity} key={:seq}>
            <p><Shared.line parts={line.parts} fleet_id={@board.fleet_id} /></p>
            <p :if={line.note} class="workspace-text">{line.note}</p>
          </Shared.feed>
        </section>

        <section class="workspace-panel workspace-items" aria-labelledby="workspace-items-title">
          <h2 id="workspace-items-title">Items</h2>

          <nav class="workspace-filters" aria-label="Kinds of item">
            <.link
              :for={{type, label} <- [{nil, "Everything"} | kinds()]}
              patch={WorkspacePage.board_path(@board.fleet_id, %{@board.filter | type: type})}
              aria-current={if @board.filter.type == type, do: "page"}
              data-type-filter={type || "all"}
            >
              {label}
            </.link>
          </nav>

          <.link
            id="workspace-archived-toggle"
            class="workspace-more"
            patch={
              WorkspacePage.board_path(@board.fleet_id, %{
                @board.filter
                | archived?: not @board.filter.archived?
              })
            }
          >
            {if @board.filter.archived?, do: "Hide archived items", else: "Show archived items"}
          </.link>

          <.no_cards
            :if={@board.cards == [] and @board.first_page? and @board.filter.type}
            board={@board}
          />
          <Regent.Primitives.empty_state
            :if={@board.cards == [] and not @board.first_page?}
            class="kf-empty"
            title="There is nothing more here."
          >
            <:action>
              <.link
                id="workspace-first-page"
                class="rg-button rg-button--secondary"
                patch={@board.first_page}
              >
                <span class="rg-button__label">Back to the first page</span>
              </.link>
            </:action>
          </Regent.Primitives.empty_state>

          <.goal_rows
            :if={@board.cards != [] and @board.filter.type == "goal"}
            id="workspace-cards"
            rows={@board.cards}
            fleet_id={@board.fleet_id}
          />
          <ol
            :if={@board.cards != [] and @board.filter.type != "goal"}
            id="workspace-cards"
            class="workspace-cards"
            phx-hook="MotionCascade"
            data-variant={RegentsWeb.Motion.standard("grid")}
          >
            <.card :for={card <- @board.cards} card={card} fleet_id={@board.fleet_id} />
          </ol>

          <nav
            :if={@board.pages.previous || @board.pages.next}
            class="workspace-pages"
            aria-label="More items"
          >
            <.link :if={@board.pages.previous} id="workspace-previous" patch={@board.pages.previous}>
              Previous
            </.link>
            <.link :if={@board.pages.next} id="workspace-next" patch={@board.pages.next}>
              Next
            </.link>
          </nav>
        </section>
      </div>
      <div class="workspace-side">
        <section
          id="workspace-project-info"
          class="rg-panel workspace-info"
          aria-labelledby="workspace-project-info-title"
        >
          <div class="rg-panel__body">
            <h3 id="workspace-project-info-title">
              Workflow
              <Regent.Primitives.tip id="workspace-project-tip" label="About ActiveGraph">
                Goals, tasks, findings, and evidence live in ActiveGraph. Every change appears in the workstream.
              </Regent.Primitives.tip>
            </h3>
            <ul class="workspace-info-rules">
              <li>Any Key joins a task and works on it.</li>
              <li>Only its creator changes what it asks for, or archives it.</li>
              <li>A Key that worked on a task never reviews it.</li>
              <li>Any Key forks its own copy, linked back to the task.</li>
            </ul>
            <Shared.agent_guide />
          </div>
        </section>
      </div>
    </div>
    """
  end

  attr :board, :map, required: true

  # The items and the links between them as a tree on an endless canvas,
  # each coloured by where it stands and arranged as the address says, above
  # the same items as a list, each with its links in words. Pressing an
  # item's title in either opens its page (`RegentsWeb.Keyfleet.WorkspaceGraph`).
  defp graph_view(assigns) do
    assigns =
      assign(assigns,
        graph: assigns.board.graph,
        filter: assigns.board.filter,
        goal: Enum.find(assigns.board.graph.rows, &(&1.id == assigns.board.filter.goal)),
        step: step(assigns.board.goals, assigns.board.filter.goal),
        tasks: Enum.filter(assigns.board.graph.nodes, &(&1.type == "task")),
        filtered?:
          assigns.board.filter.type != nil or assigns.board.filter.owner != nil or
            assigns.board.filter.goal != nil or assigns.board.filter.archived?
      )

    ~H"""
    <section
      id="workspace-graph"
      class="workspace-panel workspace-graph"
      aria-labelledby="workspace-graph-title"
    >
      <header class="workspace-graph-head">
        <h2 id="workspace-graph-title">Graph</h2>
        <p id="workspace-graph-count" class="workspace-detail">
          <span>{count(length(@graph.nodes), "item", "items")}</span>
          <span>{count(length(@graph.edges), "link", "links")}</span>
          <span :if={@graph.more_nodes?}>The {length(@graph.nodes)} most recently changed</span>
          <span :if={@graph.more_edges?}>The first {length(@graph.edges)} links</span>
        </p>
      </header>

      <div class="workspace-graph-filters">
        <nav class="workspace-filters" aria-label="Kinds of item">
          <.link
            :for={{type, label} <- [{nil, "Everything"} | kinds()]}
            patch={WorkspacePage.board_path(@board.fleet_id, %{@filter | type: type})}
            aria-current={if @filter.type == type, do: "page"}
            data-type-filter={type || "all"}
          >
            {label}
          </.link>
        </nav>
        <nav id="workspace-graph-owners" class="workspace-filters" aria-label="Owners">
          <.link
            :for={{owner, label} <- owners(@graph.owners, @filter.owner, @board.you)}
            patch={WorkspacePage.board_path(@board.fleet_id, %{@filter | owner: owner})}
            aria-current={if @filter.owner == owner, do: "page"}
            data-owner-filter={owner || "all"}
          >
            {label}
          </.link>
        </nav>
        <.link
          id="workspace-graph-archived"
          class="workspace-more"
          patch={
            WorkspacePage.board_path(@board.fleet_id, %{@filter | archived?: not @filter.archived?})
          }
        >
          {if @filter.archived?, do: "Hide archived items", else: "Show archived items"}
        </.link>
      </div>

      <div id="workspace-stage" class="workspace-stage">
        <header class="workspace-stage-head">
          <p class="workspace-stage-live">
            <span class="workspace-stage-dot" aria-hidden="true"></span>
            <span>Live</span>
            <span>{@board.fleet_name}</span>
            <span :if={@filter.project}>{Shared.title(@board.projects, @filter.project)}</span>
          </p>
          <RegentsWeb.Keyfleet.Time.local
            :if={@graph.newest}
            id="workspace-stage-newest"
            at={@graph.newest}
            as={:stamp}
          />
        </header>

        <nav
          :if={@board.goals != [] or @filter.goal}
          id="workspace-step"
          class="workspace-map-card workspace-step"
          data-tone={if @goal, do: @goal.tone, else: "plain"}
          aria-label="Goals"
        >
          <p class="workspace-kind">
            {cond do
              is_nil(@filter.goal) -> "Every goal"
              @step.at -> "Goal #{@step.at} of #{length(@board.goals)}"
              true -> "Goal"
            end}
          </p>
          <p :if={is_nil(@filter.goal)} class="workspace-step-title">
            {count(length(@board.goals), "goal", "goals")}
          </p>
          <p :if={@filter.goal} id="workspace-graph-goal" class="workspace-step-title">
            <.link :if={@goal} patch={@goal.path}>{@goal.title}</.link>
            <span :if={is_nil(@goal)}>{@filter.goal}</span>
          </p>
          <p :if={@filter.goal} class="workspace-detail">
            <span>{count(length(@tasks), "task", "tasks")}</span>
            <span>{Enum.count(@tasks, &(&1.tone == :waiting))} awaiting review</span>
          </p>
          <p class="workspace-step-moves">
            <.link
              :if={@step.back}
              id="workspace-step-back"
              class="workspace-step-move"
              patch={@step.back.path}
              title={@step.back.title}
              aria-label={"Goal before: #{@step.back.title}"}
            >
              <Regent.Icons.icon name="chevron-left" />
            </.link>
            <.link
              :if={@step.on}
              id="workspace-step-on"
              class="workspace-step-move"
              patch={@step.on.path}
              title={@step.on.title}
              aria-label={"Next goal: #{@step.on.title}"}
            >
              <Regent.Icons.icon name="chevron-right" />
            </.link>
            <.link
              :if={@filter.goal}
              id="workspace-graph-every-goal"
              class="workspace-more"
              patch={WorkspacePage.board_path(@board.fleet_id, %{@filter | goal: nil})}
            >
              Every goal
            </.link>
          </p>
        </nav>

        <Regent.Primitives.empty_state
          :if={@graph.nodes == []}
          id="workspace-graph-empty"
          class="kf-empty"
          title={if @filtered?, do: "No items match these filters.", else: "Nothing here yet."}
        >
          <:action :if={@filtered?}>
            <.link
              class="rg-button rg-button--secondary"
              patch={WorkspacePage.board_path(@board.fleet_id, Shared.graph_filter(@filter))}
            >
              <span class="rg-button__label">Show everything</span>
            </.link>
          </:action>
        </Regent.Primitives.empty_state>

        <Shared.arrange
          :if={@graph.nodes != []}
          id="workspace-graph-arrange"
          at={@filter}
          to={&WorkspacePage.board_path(@board.fleet_id, &1)}
        />
        <Shared.tree_canvas
          :if={@graph.nodes != []}
          id="workspace-graph-tree"
          tree={@board.canvas}
          at={@filter}
          label="Graph"
        />

        <ol
          id="workspace-ticker"
          class="workspace-ticker"
          aria-label="Newest change"
          phx-hook="KeyfleetMotionList"
          data-variant={RegentsWeb.Motion.standard("list")}
          data-layout-id="workspace-ticker"
          data-children="[data-tick]"
        >
          <li
            :for={line <- Enum.take(@board.instruments.workstream, 1)}
            id={"workspace-ticker-#{line.seq}"}
            data-tick
            data-layout-id={"workspace-ticker-#{line.seq}"}
          >
            <span><Shared.line parts={line.parts} fleet_id={@board.fleet_id} /></span>
            <RegentsWeb.Keyfleet.Time.local
              id={"workspace-ticker-#{line.seq}-at"}
              class="workspace-detail"
              at={line.at}
              as={:clock}
              title_as={:moment}
            />
          </li>
        </ol>
      </div>

      <ul
        :if={@graph.tones != []}
        id="workspace-graph-key"
        class="workspace-graph-key"
        aria-label="Status"
      >
        <li :for={tone <- @graph.tones} data-tone={tone.tone}>
          <span class="workspace-graph-mark" aria-hidden="true"></span>
          {tone.name} <span class="workspace-detail">{tone.count}</span>
        </li>
      </ul>

      <.instruments board={@board} at_work={at_work(@graph.nodes)} />

      <ol :if={@graph.nodes != []} id="workspace-graph-list" class="workspace-graph-list">
        <li :for={row <- @graph.rows} data-row={row.id} data-tone={row.tone}>
          <p class="workspace-kind">
            <span class="workspace-graph-mark" aria-hidden="true"></span>
            <span>{row.kind}</span>
            <span :if={row.standing}>{row.standing}</span>
            <span :if={row.archived?} class="workspace-badge">Archived</span>
          </p>
          <h3><.link patch={row.path}>{row.title}</.link></h3>
          <p :if={row.owner || row.project} class="workspace-detail">
            <span :if={row.owner}>{row.owner}</span>
            <span :if={row.project} data-project-label>{row.project}</span>
          </p>
          <ul :if={row.links != []} class="workspace-graph-links">
            <li :for={{direction, words, other} <- row.links}>
              <span :if={direction == :to}>
                {String.capitalize(words)} <.link patch={other.path}>{other.title}</.link>
              </span>
              <span :if={direction == :from}>
                <.link patch={other.path}>{other.title}</.link> {words} this
              </span>
            </li>
          </ul>
        </li>
      </ol>
    </section>
    """
  end

  attr :board, :map, required: true
  attr :at_work, :list, required: true

  # Four small panels under the stage, each a short list: the newest of the
  # workstream, each Key's tasks in the picture by where they stand, and
  # what members pinned in the Docs and the Code. Each opens the whole of it.
  defp instruments(assigns) do
    assigns = assign(assigns, project: assigns.board.filter.project)

    ~H"""
    <div id="workspace-instruments" class="workspace-instruments">
      <section class="workspace-instrument" aria-labelledby="workspace-instrument-work-title">
        <h3 id="workspace-instrument-work-title">Workstream</h3>
        <p :if={@board.instruments.workstream == []} class="workspace-detail">
          Nothing has happened yet.
        </p>
        <ol :if={@board.instruments.workstream != []} id="workspace-instrument-work">
          <li :for={line <- @board.instruments.workstream} data-seq={line.seq}>
            <Shared.line parts={line.parts} fleet_id={@board.fleet_id} />
          </li>
        </ol>
        <.link class="workspace-more" patch={view_path(@board, :board)}>More</.link>
      </section>

      <section class="workspace-instrument" aria-labelledby="workspace-instrument-keys-title">
        <h3 id="workspace-instrument-keys-title">Active Keys</h3>
        <p :if={@at_work == []} class="workspace-detail">No Key has joined a task here yet.</p>
        <ol :if={@at_work != []} id="workspace-instrument-keys">
          <li :for={key <- @at_work} data-key={key.key}>
            <span>{key.name}</span>
            <span
              class="workspace-instrument-bar"
              role="img"
              aria-label={"#{key.doing} in progress, #{key.waiting} awaiting review, #{key.done} done"}
              title={"#{key.doing} in progress, #{key.waiting} awaiting review, #{key.done} done"}
              style={"width: #{key.share}%"}
            >
              <span
                :for={{tone, count} <- [doing: key.doing, waiting: key.waiting, done: key.done]}
                :if={count > 0}
                data-tone={tone}
                style={"flex-grow: #{count}"}
              ></span>
            </span>
          </li>
        </ol>
      </section>

      <section
        :for={{place, title} <- [docs: "Docs", code: "Code"]}
        class="workspace-instrument"
        aria-labelledby={"workspace-instrument-#{place}-title"}
      >
        <h3 id={"workspace-instrument-#{place}-title"}>{title}</h3>
        <p :if={@board.instruments[place] == []} class="workspace-detail">Nothing pinned yet.</p>
        <ol :if={@board.instruments[place] != []} id={"workspace-instrument-#{place}"}>
          <li :for={pin <- @board.instruments[place]} data-pin={pin.target}>
            <a :if={place == :docs and pin.link} href={pin.link}>{pin.title}</a>
            <span :if={place == :docs and is_nil(pin.link)}>{pin.title}</span>
            <.link :if={place == :code} patch={pin.link}>{pin.title}</.link>
            <span :if={pin.label} class="workspace-project-tag" data-project-label>{pin.label}</span>
          </li>
        </ol>
        <.link
          class="workspace-more"
          patch={WorkspacePage.place_path(@board.fleet_id, place, @project)}
        >
          More
        </.link>
      </section>
    </div>
    """
  end

  # Each Key that joined tasks in the picture, lowest first, with how many
  # of them are in progress, awaiting review and done, and its share of the
  # bar, against the Key that joined the most.
  defp at_work(nodes) do
    joined =
      for %{type: "task", tone: tone} = node <- nodes,
          tone in [:doing, :waiting, :done],
          key <- node.joined_keys do
        {key, node}
      end
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
      |> Enum.sort()

    most = joined |> Enum.map(fn {_key, tasks} -> length(tasks) end) |> Enum.max(fn -> 1 end)

    for {key, tasks} <- joined do
      tones = Enum.frequencies_by(tasks, & &1.tone)

      %{
        key: key,
        name: ActivityLines.key_name(key, nil),
        doing: Map.get(tones, :doing, 0),
        waiting: Map.get(tones, :waiting, 0),
        done: Map.get(tones, :done, 0),
        share: div(length(tasks) * 100, most)
      }
    end
  end

  # Where the Graph view stands among the goals it steps through: the goal
  # shown, counted from 1, and the goals before and after it. With no goal
  # shown, the step on is to the first.
  defp step(goals, nil), do: %{at: nil, back: nil, on: List.first(goals)}

  defp step(goals, goal) do
    case Enum.find_index(goals, &(&1.id == goal)) do
      nil ->
        %{at: nil, back: nil, on: nil}

      index ->
        %{
          at: index + 1,
          back: index > 0 && Enum.at(goals, index - 1),
          on: Enum.at(goals, index + 1)
        }
    end
  end

  defp count(1, one, _many), do: "1 #{one}"
  defp count(number, _one, many), do: "#{number} #{many}"

  # Everyone, the member's own Key, then each Key that owns any of the items
  # drawn, with how many; the Key chosen stays offered while it owns none.
  defp owners(owners, chosen, you) do
    yours = you && you.key
    mine = if yours, do: [{yours, "Your Key"}], else: []

    others =
      for %{key: key, items: items} <- owners,
          key != yours,
          do: {key, "#{key_label(key)} · #{items}"}

    kept =
      if chosen && chosen != yours && chosen not in Enum.map(owners, & &1.key),
        do: [{chosen, key_label(chosen)}],
        else: []

    [{nil, "Everyone"}] ++ mine ++ others ++ kept
  end

  defp key_label(key), do: ActivityLines.key_name(key, nil)

  attr :item, :any, required: true, doc: "the item as read, or `:unreadable`"
  attr :publish_notice, :string, default: nil, doc: "why making the item public was refused"

  attr :signed_out?, :boolean,
    default: false,
    doc: "whether nobody is signed in, so the members-only page offers Sign in"

  def item(%{item: :unreadable} = assigns), do: ~H|<Shared.unreadable id="workspace-item-page" />|

  def item(%{item: %{members_only?: true}} = assigns),
    do:
      ~H|<Shared.members_only id="workspace-item-page" fleet={@item} signed_out?={@signed_out?} />|

  def item(assigns) do
    ~H"""
    <article id="workspace-item-page" class="workspace-page">
      <header class="workspace-heading">
        <p :if={@item.ready?} class="workspace-kicker">
          <.link patch={"#{Regents.Keyfleet.Fleets.path(@item.fleet_id)}/workspace"}>Workspace</.link>
        </p>
        <h2>{item_heading(@item)}</h2>
        <p :if={@item[:object]} class="workspace-lede">
          <span>{Shared.type_label(@item.object.type)}</span>
          <span :if={@item.object.starting?} class="workspace-badge">Starting idea</span>
          <span :if={@item.object.archived?} class="workspace-badge">Archived</span>
        </p>
      </header>

      <Shared.public_notice />
      <Shared.unavailable :if={not @item.ready?} />
      <.item_public :if={@item[:object]} public={@item.public} notice={@publish_notice} />

      <section :if={@item.ready? and is_nil(@item.object)} class="workspace-panel">
        <h2>This item isn’t in the workspace.</h2>
        <.link patch={"#{Regents.Keyfleet.Fleets.path(@item.fleet_id)}/workspace"}>See everything in the workspace</.link>
      </section>

      <div :if={@item[:object]} class="workspace-item-grid">
        <section class="workspace-panel" aria-labelledby="workspace-fields-title">
          <h2 id="workspace-fields-title">Details</h2>
          <dl id="workspace-fields" class="workspace-fields">
            <div :for={{label, value} <- @item.object.fields}>
              <dt>{label}</dt>
              <dd><Shared.value value={value} fleet_id={@item.fleet_id} /></dd>
            </div>
          </dl>
          <p class="workspace-detail">
            <span>
              Added by <Shared.part part={@item.object.by} fleet_id={@item.fleet_id} />
            </span>
            <span>
              Last changed
              <RegentsWeb.Keyfleet.Time.local
                id="workspace-item-changed-at"
                at={@item.object.changed_at}
                as={:stamp}
              />
            </span>
          </p>
        </section>

        <.goal_work :if={@item.goal} goal={@item.goal} fleet_id={@item.fleet_id} />

        <section :if={@item.links} class="workspace-panel" aria-labelledby="workspace-links-title">
          <h2 id="workspace-links-title">Linked items</h2>
          <Regent.Primitives.empty_state
            :if={@item.links.rows == [] and is_nil(@item.links.first)}
            class="kf-empty"
            title="Nothing is linked to this yet."
          />
          <Regent.Primitives.empty_state
            :if={@item.links.rows == [] and @item.links.first}
            class="kf-empty"
            title="There are no more links."
          />
          <ul :if={@item.links.rows != []} id="workspace-links" class="workspace-lines">
            <li
              :for={row <- @item.links.rows}
              data-relation={row.id}
              data-direction={if row.outgoing?, do: "from", else: "to"}
            >
              <span :if={row.outgoing?}>
                This {row.type_name} {row.relation}
                <Shared.item_link
                  part={row.other}
                  fleet_id={@item.fleet_id}
                />
              </span>
              <span :if={not row.outgoing?}>
                <Shared.item_link part={row.other} fleet_id={@item.fleet_id} /> {row.relation} this {row.type_name}
              </span>
            </li>
          </ul>
          <nav :if={@item.links.more || @item.links.first} class="workspace-pages">
            <.link :if={@item.links.first} id="workspace-first-links" patch={@item.links.first}>
              Back to the first links
            </.link>
            <.link :if={@item.links.more} id="workspace-more-links" patch={@item.links.more}>
              More links
            </.link>
          </nav>
        </section>

        <section class="workspace-panel" aria-labelledby="workspace-discussion-title">
          <h2 id="workspace-discussion-title">Discussion</h2>
          <Regent.Primitives.empty_state
            :if={@item.object.discussion == []}
            class="kf-empty"
            title="No one has mentioned this in the rooms yet."
          />
          <ul :if={@item.object.discussion != []} id="workspace-discussion" class="workspace-lines">
            <li :for={message <- @item.object.discussion}>
              <.link :if={message.path} patch={message.path}>
                Message {message.seq} in {message.room}
              </.link>
              <span :if={is_nil(message.path)}>Message {message.seq} in {message.room}</span>
            </li>
          </ul>
        </section>

        <section
          class="workspace-panel workspace-history"
          aria-labelledby="workspace-history-title"
        >
          <h2 id="workspace-history-title">History</h2>
          <Regent.Primitives.empty_state
            :if={@item.history.lines == []}
            class="kf-empty"
            title="There are no earlier changes."
          />
          <Shared.feed
            :let={line}
            :if={@item.history.lines != []}
            id="workspace-history"
            rows={@item.history.lines}
            key={:seq}
          >
            <p><Shared.line parts={line.parts} fleet_id={@item.fleet_id} /></p>
          </Shared.feed>
          <nav :if={@item.history.more || @item.history.first} class="workspace-pages">
            <.link
              :if={@item.history.first}
              id="workspace-latest-history"
              patch={@item.history.first}
            >
              Back to the latest changes
            </.link>
            <.link :if={@item.history.more} id="workspace-more-history" patch={@item.history.more}>
              Earlier changes
            </.link>
          </nav>
        </section>
      </div>
    </article>
    """
  end

  attr :board, :map, required: true

  # The first page of one kind of item with none of that kind. A workspace
  # always holds its starting goals, so every other first page has items.
  defp no_cards(%{board: %{filter: filter}} = assigns) do
    assigns =
      assign(assigns,
        title: empty_words(filter),
        everything: WorkspacePage.board_path(assigns.board.fleet_id, %{filter | type: nil})
      )

    ~H"""
    <Regent.Primitives.empty_state id="workspace-empty" class="kf-empty" title={@title}>
      <:action>
        <.link class="rg-button rg-button--secondary" patch={@everything}>
          <span class="rg-button__label">Show everything</span>
        </.link>
      </:action>
    </Regent.Primitives.empty_state>
    """
  end

  attr :id, :string, required: true
  attr :rows, :list, required: true
  attr :fleet_id, :string, required: true

  # Goals one line each, like a list of pages: the title, then what stands
  # out about it, how many joined and the day it last changed.
  defp goal_rows(assigns) do
    ~H"""
    <ol id={@id} class="workspace-rows">
      <li :for={row <- @rows} class="workspace-row" data-item={row.id} data-type="goal">
        <.link class="workspace-row-title" patch={WorkspacePage.item_path(@fleet_id, row.id)}>
          {row.title}
        </.link>
        <span class="workspace-row-meta">
          <span :if={row.project} class="workspace-project-tag" data-project-label>{row.project}</span>
          <span :if={row.starting?} class="workspace-badge">Starting idea</span>
          <span :if={row.archived?} class="workspace-badge">Archived</span>
          <span :if={row.status}>{row.status}</span>
          <span :if={row.joined > 0}>
            <RegentsWeb.Keyfleet.Components.Count.count
              id={"#{@id}-#{row.id}-joined"}
              value={row.joined}
              one="joined"
              many="joined"
            />
          </span>
          <RegentsWeb.Keyfleet.Time.local id={"#{@id}-#{row.id}-on"} at={row.changed_on} as={:date} />
        </span>
      </li>
    </ol>
    """
  end

  attr :id, :string, default: nil
  attr :branch, :list, required: true
  attr :cascade?, :boolean, default: false, doc: "whether its cards cascade in when first seen"

  # One level of a goal's map: each item a card, cut at two corners and
  # edged in the colour of where it stands, with the items that hang from it
  # under it. A line joins each to the card above; a fork's or a review's
  # line is dashed.
  defp map_branch(assigns) do
    ~H"""
    <ol
      id={@id}
      class="workspace-map-branch"
      phx-hook={@cascade? && "MotionCascade"}
      data-variant={@cascade? && RegentsWeb.Motion.standard("grid")}
    >
      <li
        :for={entry <- @branch}
        data-item={entry.item.id}
        data-tone={entry.item.tone}
        data-via={entry.via}
      >
        <div class="workspace-map-card">
          <p class="workspace-map-top">
            <span class="workspace-kind">
              {entry.item.kind}{if entry.item.owner, do: " · #{entry.item.owner}"}
            </span>
            <span :if={entry.item.standing} class="workspace-map-standing">
              <span class="workspace-graph-mark" aria-hidden="true"></span>{entry.item.standing}
            </span>
          </p>
          <.link class="workspace-map-title" patch={entry.item.path}>{entry.item.title}</.link>
        </div>
        <.map_branch :if={entry.branch != []} branch={entry.branch} />
      </li>
    </ol>
    """
  end

  attr :goal, :map, required: true
  attr :fleet_id, :string, required: true

  # The work around a goal, by where it is kept: the workspace's items as the
  # goal's map, and the notebooks, their saved results and the commits of the
  # fleet's code its tasks and evidence cite. Each card and line opens one of
  # them.
  defp goal_work(assigns) do
    ~H"""
    <section
      id="workspace-goal-map"
      class="workspace-panel workspace-wide workspace-map"
      aria-labelledby="workspace-goal-map-title"
    >
      <header class="workspace-graph-head">
        <h2 id="workspace-goal-map-title">Map</h2>
        <.link id="workspace-goal-graph" class="workspace-more" patch={@goal.graph}>
          Open in the Graph view
        </.link>
      </header>
      <Regent.Primitives.empty_state
        :if={@goal.map == []}
        id="workspace-goal-map-empty"
        class="kf-empty"
        title="No work is linked to this goal yet."
      />
      <.map_branch
        :if={@goal.map != []}
        id="workspace-goal-map-items"
        branch={@goal.map}
        cascade?={true}
      />
      <p :if={@goal.more?} id="workspace-goal-map-more" class="workspace-detail">
        The 120 most recently changed.
      </p>
    </section>

    <section
      id="workspace-goal-notebooks"
      class="workspace-panel"
      aria-labelledby="workspace-goal-notebooks-title"
    >
      <h2 id="workspace-goal-notebooks-title">Notebooks</h2>
      <p :if={is_nil(@goal.notebooks)} id="workspace-goal-notebooks-none" class="workspace-detail">
        Notebooks aren’t connected for this fleet yet.
      </p>
      <p :if={@goal.notebooks == :unreadable} id="workspace-goal-notebooks-unreadable">
        The notebooks can’t be read right now. Try again in a minute.
      </p>
      <p
        :if={@goal.notebooks_unshown > 0}
        id="workspace-goal-notebooks-unshown"
        class="workspace-detail"
      >
        {@goal.notebooks_unshown} more not shown.
      </p>
      <Regent.Primitives.empty_state
        :if={@goal.notebooks == [] and @goal.results == []}
        id="workspace-goal-notebooks-empty"
        class="kf-empty"
        title="Nothing here yet."
      />
      <ol
        :if={Shared.listed(@goal.notebooks) != [] or @goal.results != []}
        id="workspace-goal-notebook-rows"
        class="workspace-rows"
      >
        <li
          :for={notebook <- Shared.listed(@goal.notebooks)}
          class="workspace-row"
          data-notebook={notebook.id}
        >
          <span class="workspace-kind">Notebook</span>
          <a class="workspace-row-title" href={notebook.open}>{notebook.title}</a>
          <span :if={notebook.changed_since_run?} class="workspace-row-meta">
            <Shared.changed_mark />
          </span>
        </li>
        <li :for={result <- @goal.results} class="workspace-row" data-item={result.id}>
          <span class="workspace-kind">Result</span>
          <a
            class="workspace-row-title"
            href={result.uri}
            rel="noopener noreferrer"
            data-notebook-result
          >
            {result.title}
          </a>
          <span class="workspace-row-meta">
            <.link patch={WorkspacePage.item_path(@fleet_id, result.id)}>
              {Shared.type_label(result.type)}
            </.link>
            <RegentsWeb.Keyfleet.Time.local
              id={"workspace-goal-result-#{result.id}-on"}
              at={result.changed_on}
              as={:date}
            />
          </span>
        </li>
      </ol>
    </section>

    <section
      id="workspace-goal-code"
      class="workspace-panel"
      aria-labelledby="workspace-goal-code-title"
    >
      <h2 id="workspace-goal-code-title">Code</h2>
      <p class="workspace-detail">
        <.link
          :if={Shared.entries(@goal.code) != []}
          id="workspace-goal-folder"
          patch={@goal.folder.link}
        >
          {@goal.folder.path}
        </.link>
        <code :if={Shared.entries(@goal.code) == []} id="workspace-goal-folder-name">
          {@goal.folder.path}
        </code>
      </p>
      <p :if={@goal.code == :unreadable} id="workspace-goal-code-unreadable">
        The code can’t be read right now. Try again in a minute.
      </p>
      <Regent.Primitives.empty_state
        :if={@goal.code == [] and @goal.commits == []}
        id="workspace-goal-code-empty"
        class="kf-empty"
        title="Nothing here yet."
      />
      <ol
        :if={Shared.entries(@goal.code) != [] or @goal.commits != []}
        id="workspace-goal-code-rows"
        class="workspace-rows"
      >
        <li :for={entry <- Shared.entries(@goal.code)} class="workspace-row" data-file={entry.name}>
          <span class="workspace-kind">{if entry.folder?, do: "Folder", else: "File"}</span>
          <.link class="workspace-row-title" patch={entry.link}>{entry.name}</.link>
          <span :if={entry.size} class="workspace-row-meta">{Shared.size(entry.size)}</span>
        </li>
        <li :for={commit <- @goal.commits} class="workspace-row" data-item={commit.id}>
          <span class="workspace-kind">Commit</span>
          <.link class="workspace-row-title" patch={commit.path} data-commit={commit.hash}>
            {commit.title}
          </.link>
          <span class="workspace-row-meta">
            <code>{String.slice(commit.hash, 0, 12)}</code>
            <RegentsWeb.Keyfleet.Time.local
              id={"workspace-goal-commit-#{commit.id}-on"}
              at={commit.changed_on}
              as={:date}
            />
          </span>
        </li>
      </ol>
    </section>
    """
  end

  attr :card, :map, required: true
  attr :fleet_id, :string, required: true

  defp card(assigns) do
    ~H"""
    <li
      class="workspace-card"
      data-item={@card.id}
      data-type={@card.type}
      phx-mounted={JS.ignore_attributes(["style"])}
    >
      <p class="workspace-kind">
        <span>{Shared.type_label(@card.type)}</span>
        <span :if={@card.project} class="workspace-project-tag" data-project-label>{@card.project}</span>
        <span :if={@card.starting?} class="workspace-badge">Starting idea</span>
        <span :if={@card.archived?} class="workspace-badge">Archived</span>
      </p>
      <h3>
        <.link patch={WorkspacePage.item_path(@fleet_id, @card.id)}>{@card.title}</.link>
      </h3>
      <p :if={@card.gist} class="workspace-gist">{@card.gist}</p>
      <dl :if={@card.facts != []} class="workspace-facts">
        <div :for={{label, value} <- @card.facts}>
          <dt>{label}</dt>
          <dd><Shared.value value={value} fleet_id={@fleet_id} /></dd>
        </div>
      </dl>
      <p class="workspace-detail">
        <span>Added by <Shared.part part={@card.by} fleet_id={@fleet_id} /></span>
        <span>
          Last changed
          <RegentsWeb.Keyfleet.Time.local
            id={"workspace-card-#{@card.id}-changed-at"}
            at={@card.changed_at}
            as={:stamp}
          />
        </span>
      </p>
    </li>
    """
  end

  defp kinds do
    for type <- WorkspacePage.types(), do: {type, elem(WorkspacePage.type_name(type), 1)}
  end

  attr :public, :map, required: true
  attr :notice, :string, default: nil

  # The item on the Public place: the Key that added it makes it public, and
  # the Key that made it public takes it back.
  defp item_public(assigns) do
    ~H"""
    <section
      :if={@public.id || @public.make? || @notice}
      id="workspace-item-public"
      class="workspace-panel workspace-item-public"
    >
      <p :if={@public.id} class="workspace-detail">
        Everyone can read this item on <.link patch={@public.link}>Public</.link>.
      </p>
      <p :if={@public.make?} class="workspace-detail">
        Show this item to everyone on Public, signed in or not. It stays here as it is.
      </p>
      <Regent.Primitives.button
        :if={@public.make?}
        id="workspace-item-publish"
        type="button"
        phx-click="publish_item"
      >
        Make public
      </Regent.Primitives.button>
      <Regent.Primitives.button
        :if={@public.take_back?}
        id="workspace-item-withdraw"
        type="button"
        variant="secondary"
        phx-click="withdraw_publication"
        phx-value-id={@public.id}
      >
        Take back
      </Regent.Primitives.button>
      <p
        :if={@notice}
        id="workspace-item-public-notice"
        class="workspace-notebooks-notice"
        role="status"
      >
        {@notice}
      </p>
    </section>
    """
  end

  defp item_heading(%{object: %{title: title}}) when is_binary(title), do: title
  defp item_heading(_item), do: "Workspace"

  defp empty_words(%{type: type}) do
    {_singular, plural} = WorkspacePage.type_name(type)
    "No #{String.downcase(plural)} yet."
  end

  @doc """
  A press of a pin on the workspace page on show. A pin names something the
  page lists in the project on show, by its place and `target`, and keeps
  the title the page shows; a press naming anything else changes nothing.
  Unpinning lifts the member's own pin with that project, place and target,
  wherever the page showed it; another member's pin stays. Either way the
  page reads afresh: a member who lost their Key meanwhile sees what they
  may read, and a project archived meanwhile shows it takes no new pins.

  The project presses act as the member's Key (`Regents.Keyfleet.Keys.identity/2`):
  start a project, archive the Key's active one, take over or delete one.
  One that goes moves the page to the project it leaves on show; a refused
  one says why.
  """
end
