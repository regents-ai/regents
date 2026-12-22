defmodule RegentsWeb.Keyfleet.WorkspaceLive.WorkBrief do
  @moduledoc """
  Swarm Observatory UI for `RegentsWeb.Keyfleet.WorkspaceLive`.

  Gives humans an immediate, high-signal command view of live swarm work:
  1. Telemetry command bar: proportional verification pipeline + 14-day velocity sparkline
  2. Instant zero-roundtrip focus switcher (`All`, `Goals`, `Breakthroughs`, `Active`, `Review`, `Dead ends`)
  3. Interactive 4-column SVG causal lineage map (`Targets -> Execution -> Results -> Proofs`)
  4. Goal-centric challenge frontier cards with per-goal progress bars, pinned latest findings,
     active contributors, and inline expandable attack trails
  5. Active swarm roster (humans & agents pushing work right now)
  6. Breakthroughs, verified wins & verifiable evidence
  7. Operational split: happening now + artifact-enriched peer review radar
  8. Ruled-out dead ends
  """

  use RegentsWeb, :html

  alias Phoenix.LiveView.JS
  alias RegentsWeb.Keyfleet.WorkspaceLive.{Shared, SwarmObservatory}
  alias RegentsWeb.Keyfleet.WorkspacePage

  @focus_modes [
    {"all", "All work"},
    {"goals", "Goals & lineage"},
    {"outputs", "Breakthroughs"},
    {"active", "Happening now"},
    {"reviews", "Peer review"},
    {"dead_ends", "Dead ends"}
  ]

  attr :board, :map, required: true

  def brief(assigns) do
    brief = normalize_brief(assigns.board)
    has_outputs? = brief.findings != [] or brief.evidence != [] or brief.verified_tasks != []

    assigns =
      assign(assigns,
        brief: brief,
        focus_modes: @focus_modes,
        has_outputs?: has_outputs?,
        has_dead_ends?: brief.dead_ends != [],
        has_contributors?: brief.contributors != []
      )

    ~H"""
    <div id="workspace-work-brief" class="work-brief" data-focus="all">
      <section
        id="workspace-telemetry"
        class="workspace-panel obs-telemetry"
        aria-label="Swarm progress and momentum"
      >
        <div class="obs-telemetry__grid">
          <div class="obs-pipeline">
            <div class="obs-pipeline__head">
              <div>
                <p class="workspace-kicker">Verification pipeline</p>
                <p class="obs-pipeline__headline work-num">
                  <strong>{@brief.pipeline.verified_pct}%</strong>
                  verified
                  <span class="workspace-detail">
                    · {@brief.pipeline.total} {plural(@brief.pipeline.total, "task", "tasks")} across {@brief.pipeline.open_goals} {plural(
                      @brief.pipeline.open_goals,
                      "open target",
                      "open targets"
                    )}
                  </span>
                </p>
              </div>
            </div>

            <div
              class="obs-pipeline__track"
              role="img"
              aria-label={"#{@brief.pipeline.verified_pct}% of #{@brief.pipeline.total} tasks verified"}
            >
              <span
                :for={seg <- @brief.pipeline.segments}
                :if={seg.count > 0}
                class="obs-pipeline__seg"
                data-tone={seg.tone}
                style={"width: #{seg.pct}%"}
                title={"#{seg.label}: #{seg.count} (#{seg.pct}%)"}
              ></span>
            </div>

            <ul class="obs-pipeline__legend">
              <li
                :for={seg <- @brief.pipeline.segments}
                class="obs-pipeline__item work-num"
                data-tone={seg.tone}
                data-empty={seg.count == 0}
              >
                <span class="obs-dot" aria-hidden="true"></span>
                <span>{seg.label}</span>
                <strong>{seg.count}</strong>
              </li>
            </ul>
          </div>

          <div class="obs-spark">
            <div class="obs-spark__head">
              <p class="workspace-kicker">14-day momentum</p>
              <p class="obs-spark__stat work-num">
                <strong>{@brief.sparkline.total}</strong>
                <span class="workspace-detail">
                  {plural(@brief.sparkline.total, "change", "changes")} · {@brief.sparkline.active_days}d active
                </span>
              </p>
            </div>
            <svg
              id="workspace-sparkline"
              class="obs-spark__svg"
              viewBox="0 0 272 46"
              role="img"
              aria-label={"#{@brief.sparkline.total} notable changes over the last 14 days"}
            >
              <line x1="4" y1="43" x2="268" y2="43" class="obs-spark__axis" />
              <rect
                :for={bar <- @brief.sparkline.bars}
                x={bar.x}
                y={bar.y}
                width={bar.w}
                height={bar.h}
                rx="2"
                class={["obs-spark__bar", bar.count == 0 && "obs-spark__bar--idle"]}
              >
                <title>{bar.date}: {bar.count} {plural(bar.count, "change", "changes")}</title>
              </rect>
            </svg>
          </div>
        </div>

        <nav id="work-brief-focus" class="obs-focus" aria-label="Filter brief sections">
          <button
            :for={{mode, label} <- @focus_modes}
            :if={mode != "dead_ends" or @has_dead_ends?}
            id={"work-focus-#{mode}"}
            type="button"
            class="obs-focus__btn"
            data-focus-btn={mode}
            aria-pressed={to_string(mode == "all")}
            phx-click={focus_mode(mode)}
          >
            {label}
          </button>
        </nav>
      </section>

      <section
        :if={@brief.lineage.visible?}
        id="work-lineage-section"
        class="workspace-panel work-brief__section obs-section"
        data-section="goals"
        aria-labelledby="work-lineage-title"
      >
        <header class="work-brief__head">
          <div>
            <h2 id="work-lineage-title">Research lineage</h2>
            <p class="workspace-detail">
              How goals, active attempts, breakthroughs, dead ends, and proofs connect. Hover or focus any node to trace its full chain.
            </p>
          </div>
          <.link
            class="workspace-more"
            patch={WorkspacePage.board_path(@board.fleet_id, Shared.graph_filter(@board.filter))}
          >
            Open full graph
          </.link>
        </header>

        <div
          id="work-lineage"
          class="obs-lineage"
          phx-hook="WorkLineage"
          data-lineage-count={length(@brief.lineage.nodes)}
        >
          <svg
            class="obs-lineage__svg"
            viewBox={"0 0 #{@brief.lineage.width} #{@brief.lineage.height}"}
            role="img"
            aria-label="Causal lineage of fleet goals, tasks, findings, dead ends, and evidence"
          >
            <g class="obs-lineage__cols">
              <text
                :for={col <- @brief.lineage.columns}
                x={col.x}
                y="18"
                class="obs-lineage__col-label"
              >
                {col.label} ({col.count})
              </text>
            </g>

            <g class="obs-lineage__edges">
              <path
                :for={edge <- @brief.lineage.edges}
                d={edge.d}
                class="obs-edge"
                data-from={edge.from}
                data-to={edge.to}
                data-rel={edge.type}
                data-tone={edge.tone}
              />
            </g>

            <g class="obs-lineage__nodes">
              <a
                :for={node <- @brief.lineage.nodes}
                href={node.path}
                data-phx-link="patch"
                data-phx-link-state="push"
                class="obs-node"
                data-node-id={node.id}
                data-tone={node.tone}
                tabindex="0"
              >
                <title>{node.kind}: {node.title} ({node.sub})</title>
                <rect
                  x={node.x}
                  y={node.y}
                  width={node.w}
                  height={node.h}
                  rx="8"
                  class="obs-node__box"
                />
                <rect
                  x={node.x}
                  y={node.y + 8}
                  width="3"
                  height={node.h - 16}
                  rx="1.5"
                  class="obs-node__bar"
                />
                <text x={node.x + 12} y={node.y + 19} class="obs-node__kind">
                  {node.kind} · {node.sub}
                </text>
                <text x={node.x + 12} y={node.y + 39} class="obs-node__title">
                  {node.short_title}
                </text>
              </a>
            </g>
          </svg>
        </div>
      </section>

      <section
        id="workspace-goals"
        class="workspace-panel work-brief__section obs-section"
        data-section="goals"
        aria-labelledby="workspace-goals-title"
      >
        <header class="work-brief__head">
          <div>
            <h2 id="workspace-goals-title">Active goals &amp; frontiers</h2>
            <p class="workspace-detail">
              Each target shows its verified progress, latest breakthrough, contributors, and expandable work trail.
            </p>
          </div>
          <.link id="workspace-all-goals" class="workspace-more" patch={@board.all_goals}>
            All goals
          </.link>
        </header>

        <p :if={@brief.goal_frontiers == []} class="workspace-detail">
          No goals posted yet.
        </p>

        <ol :if={@brief.goal_frontiers != []} id="workspace-goal-rows" class="work-brief__goals">
          <li
            :for={goal <- @brief.goal_frontiers}
            class="work-goal-card obs-goal-card"
            data-goal={goal.id}
          >
            <div class="work-goal-card__top">
              <h3 class="work-goal-card__title">
                <.link patch={WorkspacePage.item_path(@board.fleet_id, goal.id)}>
                  {goal.title}
                </.link>
              </h3>
              <span :if={goal.status} class="work-chip">{goal.status}</span>
            </div>

            <p :if={Map.get(goal, :gist)} class="work-goal-card__gist">{goal.gist}</p>

            <div :if={goal.progress.total > 0} class="obs-goal-progress">
              <div class="obs-goal-progress__bar" aria-hidden="true">
                <span
                  :if={goal.progress.accepted > 0}
                  class="obs-pipeline__seg"
                  data-tone="done"
                  style={"width: #{seg_pct(goal.progress.accepted, goal.progress.total)}%"}
                ></span>
                <span
                  :if={goal.progress.waiting > 0}
                  class="obs-pipeline__seg"
                  data-tone="waiting"
                  style={"width: #{seg_pct(goal.progress.waiting, goal.progress.total)}%"}
                ></span>
                <span
                  :if={goal.progress.doing > 0}
                  class="obs-pipeline__seg"
                  data-tone="doing"
                  style={"width: #{seg_pct(goal.progress.doing, goal.progress.total)}%"}
                ></span>
                <span
                  :if={goal.progress.blocked > 0}
                  class="obs-pipeline__seg"
                  data-tone="held"
                  style={"width: #{seg_pct(goal.progress.blocked, goal.progress.total)}%"}
                ></span>
              </div>
              <p class="obs-goal-progress__stats work-num">
                <strong>{goal.progress.accepted}/{goal.progress.total}</strong>
                verified <span :if={goal.progress.doing > 0}>· {goal.progress.doing} active</span>
                <span :if={goal.progress.waiting > 0}>· {goal.progress.waiting} in review</span>
                <span :if={goal.progress.blocked > 0} class="obs-text-warn">
                  · {goal.progress.blocked} blocked
                </span>
              </p>
            </div>

            <div :if={goal.latest_finding} class="obs-goal-highlight">
              <span class="workspace-kicker">Latest breakthrough</span>
              <div class="work-brief__item-top">
                <.link
                  class="work-brief__item-title"
                  patch={WorkspacePage.item_path(@board.fleet_id, goal.latest_finding.id)}
                >
                  {goal.latest_finding.title}
                </.link>
                <span :if={goal.latest_finding.confidence} class="work-chip work-chip--done">
                  {goal.latest_finding.confidence} confidence
                </span>
              </div>
            </div>

            <div :if={goal.contributors != []} class="obs-goal-actors">
              <span class="obs-goal-actors__label">Pushing:</span>
              <span :for={actor <- goal.contributors} class="obs-actor-tag">
                <Shared.part part={actor} fleet_id={@board.fleet_id} />
              </span>
            </div>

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
              <.link class="work-goal-card__map" patch={goal_graph_path(@board, goal.id)}>
                Map
              </.link>
            </div>

            <details
              :if={goal.linked_count > 0}
              id={"obs-goal-trail-#{goal.id}"}
              class="obs-goal-trail"
              phx-mounted={Phoenix.LiveView.JS.ignore_attributes(["open"])}
            >
              <summary class="obs-goal-trail__summary work-num">
                <Regent.Icons.icon name="chevron-right" class="obs-goal-trail__mark" />
                <span>
                  Inspect trail ({goal.linked_count} linked {plural(
                    goal.linked_count,
                    "item",
                    "items"
                  )})
                </span>
              </summary>
              <div class="obs-goal-trail__body">
                <ul :if={goal.linked_tasks != []} class="obs-trail-list">
                  <li :for={task <- goal.linked_tasks} class="obs-trail-row">
                    <span class="obs-dot" data-tone={task_row_tone(task)} aria-hidden="true"></span>
                    <.link patch={WorkspacePage.item_path(@board.fleet_id, task.id)}>
                      {task.title}
                    </.link>
                    <span class="work-chip">{task.review || task.progress}</span>
                  </li>
                </ul>
                <ul :if={goal.linked_evidence != []} class="obs-trail-list">
                  <li :for={ev <- goal.linked_evidence} class="obs-trail-row">
                    <span class="obs-dot" data-tone="doing" aria-hidden="true"></span>
                    <.link patch={WorkspacePage.item_path(@board.fleet_id, ev.id)}>
                      {ev.title}
                    </.link>
                    <span :if={ev.source} class="obs-trail-link">
                      <Shared.value value={ev.source} fleet_id={@board.fleet_id} />
                    </span>
                  </li>
                </ul>
                <ul :if={goal.linked_dead_ends != []} class="obs-trail-list">
                  <li :for={de <- goal.linked_dead_ends} class="obs-trail-row">
                    <span class="obs-dot" data-tone="held" aria-hidden="true"></span>
                    <.link patch={WorkspacePage.item_path(@board.fleet_id, de.id)}>
                      {de.title}
                    </.link>
                    <span class="work-chip work-chip--warn">Dead end</span>
                  </li>
                </ul>
              </div>
            </details>
          </li>
        </ol>
      </section>

      <section
        :if={@has_contributors?}
        id="workspace-brief-roster"
        class="workspace-panel work-brief__section obs-section"
        data-section="active"
        aria-labelledby="workspace-brief-roster-title"
      >
        <header class="work-brief__head">
          <div>
            <h2 id="workspace-brief-roster-title">Swarm roster</h2>
            <p class="workspace-detail">
              Humans and agents actively contributing across tasks, findings, and evidence.
            </p>
          </div>
        </header>

        <ol class="obs-roster">
          <li :for={member <- @brief.contributors} class="obs-contributor">
            <div class="obs-contributor__top">
              <span class="obs-contributor__name">
                <Shared.part part={member.actor} fleet_id={@board.fleet_id} />
              </span>
              <div class="obs-contributor__badges work-num">
                <span :if={member.active > 0} class="work-chip work-chip--doing">
                  {member.active} active
                </span>
                <span :if={member.verified > 0} class="work-chip work-chip--done">
                  {member.verified} verified
                </span>
                <span :if={member.findings > 0} class="work-chip">
                  {member.findings} {plural(member.findings, "finding", "findings")}
                </span>
              </div>
            </div>
            <p :if={member.current_task} class="obs-contributor__task">
              Working on
              <.link patch={WorkspacePage.item_path(@board.fleet_id, member.current_task.id)}>
                {member.current_task.title}
              </.link>
            </p>
          </li>
        </ol>
      </section>

      <section
        id="workspace-brief-outputs"
        class="workspace-panel work-brief__section obs-section"
        data-section="outputs"
        aria-labelledby="workspace-brief-outputs-title"
      >
        <header class="work-brief__head">
          <div>
            <h2 id="workspace-brief-outputs-title">Findings, verified wins &amp; evidence</h2>
            <p class="workspace-detail">
              Reproduced results, accepted breakthroughs, benchmarks, and verifiable proof links.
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
          <div :if={@brief.findings != [] or @brief.verified_tasks != []} class="work-brief__col">
            <h3 class="work-brief__subhead">Findings &amp; verified tasks</h3>
            <ol id="workspace-brief-findings" class="work-brief__list">
              <li :for={finding <- @brief.findings} class="work-brief__item">
                <div class="work-brief__item-top">
                  <.link
                    class="work-brief__item-title"
                    patch={WorkspacePage.item_path(@board.fleet_id, finding.id)}
                  >
                    {finding.title}
                  </.link>
                  <span :if={finding.confidence} class="work-chip work-chip--done">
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
              <li :for={task <- @brief.verified_tasks} class="work-brief__item">
                <div class="work-brief__item-top">
                  <.link
                    class="work-brief__item-title"
                    patch={WorkspacePage.item_path(@board.fleet_id, task.id)}
                  >
                    {task.title}
                  </.link>
                  <span class="work-chip work-chip--done">
                    {task.review || "Verified"}
                  </span>
                </div>
                <p :if={task.gist} class="work-brief__gist">{task.gist}</p>
                <p :if={task.artifact} class="work-brief__artifact">
                  <Shared.value value={task.artifact} fleet_id={@board.fleet_id} />
                </p>
                <p class="work-brief__meta">
                  <span><Shared.part part={task.by} fleet_id={@board.fleet_id} /></span>
                  <span :if={task.project} class="workspace-project-tag">{task.project}</span>
                  <RegentsWeb.Keyfleet.Time.local
                    id={"brief-verified-#{task.id}-at"}
                    at={task.changed_at}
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
          class="workspace-panel work-brief__section obs-section"
          data-section="active"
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
                <span class={[
                  "work-chip",
                  task.blocked? && "work-chip--warn",
                  not task.blocked? && "work-chip--doing"
                ]}>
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
          class="workspace-panel work-brief__section obs-section"
          data-section="reviews"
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

          <p :if={@brief.reviews == []} class="workspace-detail">Nothing awaits review.</p>
          <ol :if={@brief.reviews != []} id="workspace-review-rows" class="work-brief__list">
            <li
              :for={task <- @brief.reviews}
              id={"workspace-review-rows-#{task.id}"}
              class="work-brief__item"
            >
              <div class="work-brief__item-top">
                <.link class="work-brief__item-title" patch={task.path}>{task.title}</.link>
                <span class="work-chip work-chip--waiting">Needs review</span>
              </div>
              <div :if={Map.get(task, :artifacts, []) != []} class="obs-review-artifacts">
                <span :for={badge <- task.artifacts} class="work-chip">{badge} attached</span>
              </div>
              <p class="work-brief__meta">
                <span :if={Map.get(task, :by)}>
                  <Shared.part part={task.by} fleet_id={@board.fleet_id} />
                </span>
                <RegentsWeb.Keyfleet.Time.local
                  id={"workspace-review-rows-#{task.id}-at"}
                  at={task.at}
                  as={:clock}
                  title_as={:moment}
                />
              </p>
            </li>
          </ol>
        </section>
      </div>

      <section
        :if={@has_dead_ends?}
        id="workspace-brief-dead-ends"
        class="workspace-panel work-brief__section obs-section obs-dead-ends"
        data-section="dead_ends"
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
              <span class="work-chip work-chip--warn">Ruled out</span>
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

  defp focus_mode(mode) do
    JS.set_attribute({"data-focus", mode}, to: "#workspace-work-brief")
    |> JS.set_attribute({"aria-pressed", "false"}, to: "#work-brief-focus [data-focus-btn]")
    |> JS.set_attribute({"aria-pressed", "true"}, to: "#work-focus-#{mode}")
  end

  defp normalize_brief(board) do
    raw = Map.get(board, :brief, %{})
    filter = board.filter

    default_frontiers =
      Enum.map(Map.get(board, :goals, []), fn goal ->
        Map.merge(
          %{
            progress: %{accepted: 0, waiting: 0, doing: 0, blocked: 0, open: 0, total: 0, pct: 0},
            latest_finding: nil,
            artifacts: [],
            contributors: [],
            linked_tasks: [],
            linked_findings: [],
            linked_evidence: [],
            linked_dead_ends: [],
            linked_count: 0
          },
          goal
        )
      end)

    %{
      pipeline:
        Map.get_lazy(raw, :pipeline, fn ->
          SwarmObservatory.build_pipeline(Map.get(board, :counts, %{}))
        end),
      sparkline:
        Map.get_lazy(raw, :sparkline, fn ->
          SwarmObservatory.build_sparkline(Map.get(board, :activity, []))
        end),
      goal_frontiers: Map.get(raw, :goal_frontiers, default_frontiers),
      lineage:
        Map.get(raw, :lineage, %{
          visible?: false,
          width: 960,
          height: 140,
          columns: [],
          nodes: [],
          edges: []
        }),
      contributors: Map.get(raw, :contributors, []),
      findings: Map.get(raw, :findings, []),
      evidence: Map.get(raw, :evidence, []),
      active_tasks: Map.get(raw, :active_tasks, []),
      verified_tasks: Map.get(raw, :verified_tasks, []),
      dead_ends: Map.get(raw, :dead_ends, []),
      reviews: Map.get(raw, :reviews, Map.get(board, :reviews, [])),
      all_findings_path:
        Map.get(
          raw,
          :all_findings_path,
          WorkspacePage.board_path(board.fleet_id, %{filter | type: "finding"})
        ),
      all_evidence_path:
        Map.get(
          raw,
          :all_evidence_path,
          WorkspacePage.board_path(board.fleet_id, %{filter | type: "evidence"})
        ),
      all_tasks_path:
        Map.get(
          raw,
          :all_tasks_path,
          WorkspacePage.board_path(board.fleet_id, %{filter | type: "task"})
        ),
      all_dead_ends_path:
        Map.get(
          raw,
          :all_dead_ends_path,
          WorkspacePage.board_path(board.fleet_id, %{filter | type: "dead_end"})
        )
    }
  end

  defp goal_graph_path(board, goal_id) do
    WorkspacePage.board_path(board.fleet_id, %{
      Shared.graph_filter(board.filter)
      | goal: goal_id
    })
  end

  defp task_row_tone(%{raw_review: r}) when r in ["reproduced", "accepted"], do: "done"
  defp task_row_tone(%{raw_review: "awaiting_review"}), do: "waiting"
  defp task_row_tone(%{blocked?: true}), do: "held"
  defp task_row_tone(%{raw_progress: "doing"}), do: "doing"
  defp task_row_tone(_task), do: "open"

  defp seg_pct(part, total) when total > 0, do: Float.round(part * 100.0 / total, 1)
  defp seg_pct(_part, _total), do: 0.0

  defp joined_label(0), do: "Unclaimed"
  defp joined_label(1), do: "1 joined"
  defp joined_label(n), do: "#{n} joined"

  defp plural(1, one, _many), do: one
  defp plural(_n, _one, many), do: many
end
