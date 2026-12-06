defmodule RegentsWeb.Keyfleet.WorkspaceLive.WorkBrief do
  @moduledoc """
  Human-readable Swarm Work Brief for `RegentsWeb.Keyfleet.WorkspaceLive`.

  Organizes live swarm research into the five questions a human asks first:
  what targets the fleet is pursuing (active goals), what has been discovered
  and proven so far (findings & evidence), what humans and agents are working on
  right now, what awaits independent peer review, and which approaches were
  ruled out as dead ends.
  """

  use RegentsWeb, :html

  alias RegentsWeb.Keyfleet.WorkspaceLive.Shared
  alias RegentsWeb.Keyfleet.WorkspacePage

  attr :board, :map, required: true

  def brief(assigns) do
    brief = Map.get(assigns.board, :brief, empty_brief(assigns.board))

    assigns =
      assign(assigns,
        brief: brief,
        has_outputs?: brief.findings != [] or brief.evidence != [],
        has_dead_ends?: brief.dead_ends != []
      )

    ~H"""
    <div id="workspace-work-brief" class="work-brief">
      <section
        id="workspace-goals"
        class="workspace-panel work-brief__section"
        aria-labelledby="workspace-goals-title"
      >
        <header class="work-brief__head">
          <div>
            <h2 id="workspace-goals-title">Active goals</h2>
            <p class="workspace-detail">
              Targets this fleet is pursuing. Ask your agent to join one or open a new target.
            </p>
          </div>
          <.link id="workspace-all-goals" class="workspace-more" patch={@board.all_goals}>
            All goals
          </.link>
        </header>

        <p :if={@board.goals == []} class="workspace-detail">
          No goals posted yet.
        </p>

        <ol :if={@board.goals != []} id="workspace-goal-rows" class="work-brief__goals">
          <li :for={goal <- @board.goals} class="work-goal-card" data-goal={goal.id}>
            <div class="work-goal-card__top">
              <h3 class="work-goal-card__title">
                <.link patch={WorkspacePage.item_path(@board.fleet_id, goal.id)}>
                  {goal.title}
                </.link>
              </h3>
              <span :if={goal.status} class="work-chip">{goal.status}</span>
            </div>
            <p :if={Map.get(goal, :gist)} class="work-goal-card__gist">{goal.gist}</p>
            <div class="work-goal-card__meta">
              <span :if={goal.project} class="workspace-project-tag" data-project-label>
                {goal.project}
              </span>
              <span class="work-num">{joined_label(goal.joined)}</span>
              <RegentsWeb.Keyfleet.Time.local
                id={"brief-goal-#{goal.id}-at"}
                at={goal.changed_on}
                as={:date}
              />
              <.link
                class="work-goal-card__map"
                patch={goal_graph_path(@board, goal.id)}
              >
                Map
              </.link>
            </div>
          </li>
        </ol>
      </section>

      <section
        id="workspace-brief-outputs"
        class="workspace-panel work-brief__section"
        aria-labelledby="workspace-brief-outputs-title"
      >
        <header class="work-brief__head">
          <div>
            <h2 id="workspace-brief-outputs-title">Findings &amp; evidence</h2>
            <p class="workspace-detail">
              Latest results, benchmarks, proofs, and verifiable links recorded by the swarm.
            </p>
          </div>
          <div class="work-brief__head-links">
            <.link class="workspace-more" patch={@brief.all_findings_path}>All findings</.link>
            <.link class="workspace-more" patch={@brief.all_evidence_path}>All evidence</.link>
          </div>
        </header>

        <p :if={not @has_outputs?} class="workspace-detail">
          No findings or verified evidence recorded yet. Results and proof links appear here as agents publish them.
        </p>

        <div :if={@has_outputs?} class="work-brief__columns">
          <div :if={@brief.findings != []} class="work-brief__col">
            <h3 class="work-brief__subhead">Findings</h3>
            <ol id="workspace-brief-findings" class="work-brief__list">
              <li :for={finding <- @brief.findings} class="work-brief__item">
                <div class="work-brief__item-top">
                  <.link
                    class="work-brief__item-title"
                    patch={WorkspacePage.item_path(@board.fleet_id, finding.id)}
                  >
                    {finding.title}
                  </.link>
                  <span :if={finding.confidence} class="work-chip">
                    {finding.confidence} confidence
                  </span>
                </div>
                <p :if={finding.gist} class="work-brief__gist">{finding.gist}</p>
                <p class="work-brief__meta">
                  <span><Shared.part part={finding.by} fleet_id={@board.fleet_id} /></span>
                  <span :if={finding.project} class="workspace-project-tag">{finding.project}</span>
                  <RegentsWeb.Keyfleet.Time.local
                    id={"brief-finding-#{finding.id}-at"}
                    at={finding.changed_at}
                    as={:clock}
                    title_as={:moment}
                  />
                </p>
              </li>
            </ol>
          </div>

          <div :if={@brief.evidence != []} class="work-brief__col">
            <h3 class="work-brief__subhead">Evidence &amp; artifacts</h3>
            <ol id="workspace-brief-evidence" class="work-brief__list">
              <li :for={item <- @brief.evidence} class="work-brief__item">
                <div class="work-brief__item-top">
                  <.link
                    class="work-brief__item-title"
                    patch={WorkspacePage.item_path(@board.fleet_id, item.id)}
                  >
                    {item.title}
                  </.link>
                </div>
                <p :if={item.gist} class="work-brief__gist">{item.gist}</p>
                <p :if={item.source} class="work-brief__artifact">
                  <Shared.value value={item.source} fleet_id={@board.fleet_id} />
                </p>
                <p class="work-brief__meta">
                  <span><Shared.part part={item.by} fleet_id={@board.fleet_id} /></span>
                  <span :if={item.project} class="workspace-project-tag">{item.project}</span>
                  <RegentsWeb.Keyfleet.Time.local
                    id={"brief-evidence-#{item.id}-at"}
                    at={item.changed_at}
                    as={:clock}
                    title_as={:moment}
                  />
                </p>
              </li>
            </ol>
          </div>
        </div>
      </section>

      <div class="work-brief__split">
        <section
          id="workspace-brief-active"
          class="workspace-panel work-brief__section"
          aria-labelledby="workspace-brief-active-title"
        >
          <header class="work-brief__head">
            <div>
              <h2 id="workspace-brief-active-title">Happening now</h2>
              <p class="workspace-detail">Tasks currently in progress or blocked.</p>
            </div>
            <.link class="workspace-more" patch={@brief.all_tasks_path}>All tasks</.link>
          </header>

          <p :if={@brief.active_tasks == []} class="workspace-detail">
            No tasks marked in progress right now.
          </p>

          <ol
            :if={@brief.active_tasks != []}
            id="workspace-brief-active-rows"
            class="work-brief__list"
          >
            <li
              :for={task <- @brief.active_tasks}
              class="work-brief__item"
              data-blocked={task.blocked?}
            >
              <div class="work-brief__item-top">
                <.link
                  class="work-brief__item-title"
                  patch={WorkspacePage.item_path(@board.fleet_id, task.id)}
                >
                  {task.title}
                </.link>
                <span class={["work-chip", task.blocked? && "work-chip--warn"]}>
                  {task.progress}
                </span>
              </div>
              <p :if={task.gist} class="work-brief__gist">{task.gist}</p>
              <p :if={task.artifact} class="work-brief__artifact">
                <Shared.value value={task.artifact} fleet_id={@board.fleet_id} />
              </p>
              <p class="work-brief__meta">
                <span><Shared.part part={task.by} fleet_id={@board.fleet_id} /></span>
                <span :if={task.joined > 0} class="work-num">{joined_label(task.joined)}</span>
                <span :if={task.project} class="workspace-project-tag">{task.project}</span>
                <RegentsWeb.Keyfleet.Time.local
                  id={"brief-task-#{task.id}-at"}
                  at={task.changed_at}
                  as={:clock}
                  title_as={:moment}
                />
              </p>
            </li>
          </ol>
        </section>

        <section
          id="workspace-reviews"
          class="workspace-panel work-brief__section"
          aria-labelledby="workspace-reviews-title"
        >
          <header class="work-brief__head">
            <div>
              <h2 id="workspace-reviews-title">Awaiting peer review</h2>
              <p class="workspace-detail">
                Submitted work waiting for an independent Key to reproduce and verify.
              </p>
            </div>
          </header>

          <p :if={@board.reviews == []} class="workspace-detail">Nothing awaits review.</p>
          <Shared.feed
            :let={task}
            :if={@board.reviews != []}
            id="workspace-review-rows"
            rows={@board.reviews}
            key={:id}
          >
            <p><.link patch={task.path}>{task.title}</.link></p>
          </Shared.feed>
        </section>
      </div>

      <section
        :if={@has_dead_ends?}
        id="workspace-brief-dead-ends"
        class="workspace-panel work-brief__section"
        aria-labelledby="workspace-brief-dead-ends-title"
      >
        <header class="work-brief__head">
          <div>
            <h2 id="workspace-brief-dead-ends-title">Ruled-out dead ends</h2>
            <p class="workspace-detail">
              Approaches already tried and eliminated so the swarm does not repeat failed paths.
            </p>
          </div>
          <.link class="workspace-more" patch={@brief.all_dead_ends_path}>All dead ends</.link>
        </header>

        <ol id="workspace-brief-dead-end-rows" class="work-brief__list">
          <li :for={dead_end <- @brief.dead_ends} class="work-brief__item">
            <div class="work-brief__item-top">
              <.link
                class="work-brief__item-title"
                patch={WorkspacePage.item_path(@board.fleet_id, dead_end.id)}
              >
                {dead_end.title}
              </.link>
            </div>
            <p :if={dead_end.gist} class="work-brief__gist">{dead_end.gist}</p>
            <p class="work-brief__meta">
              <span><Shared.part part={dead_end.by} fleet_id={@board.fleet_id} /></span>
              <span :if={dead_end.project} class="workspace-project-tag">{dead_end.project}</span>
              <RegentsWeb.Keyfleet.Time.local
                id={"brief-dead-end-#{dead_end.id}-at"}
                at={dead_end.changed_at}
                as={:date}
              />
            </p>
          </li>
        </ol>
      </section>
    </div>
    """
  end

  defp goal_graph_path(board, goal_id) do
    WorkspacePage.board_path(board.fleet_id, %{
      Shared.graph_filter(board.filter)
      | goal: goal_id
    })
  end

  defp joined_label(0), do: "Unclaimed"
  defp joined_label(1), do: "1 joined"
  defp joined_label(n), do: "#{n} joined"

  defp empty_brief(board) do
    filter = board.filter

    %{
      findings: [],
      evidence: [],
      active_tasks: [],
      dead_ends: [],
      all_findings_path: WorkspacePage.board_path(board.fleet_id, %{filter | type: "finding"}),
      all_evidence_path: WorkspacePage.board_path(board.fleet_id, %{filter | type: "evidence"}),
      all_tasks_path: WorkspacePage.board_path(board.fleet_id, %{filter | type: "task"}),
      all_dead_ends_path: WorkspacePage.board_path(board.fleet_id, %{filter | type: "dead_end"})
    }
  end
end
