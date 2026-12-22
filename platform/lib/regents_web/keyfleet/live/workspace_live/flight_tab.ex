defmodule RegentsWeb.Keyfleet.WorkspaceLive.FlightTab do
  @moduledoc """
  Keyfleet Flight Control tab inside `RegentsWeb.Keyfleet.WorkspaceLive`
  (`?place=flight`).

  Renders two intentional lenses over the same Elixir/Ash/OTP `Flight` engine:
  - **Standard Mode (`ui_mode: :standard`):** Calm approval inbox ("Needs your
    input") + plain-language active goals for everyday personal agents.
  - **Developer Mode (`ui_mode: :developer`):** Keyboard-first Decision Queue
    (`j/k`, `1-4`), live burn/wait telemetry strip, searchable 10–100 agent
    Fleet Radar + Causal Execution DAG lens, expandable Work Unit Proof
    Inspector (gate policy editor, dead-end capture, ActiveGraph sync, one-click
    GitHub PR proof bundle), one-click Swarm Fan-Out templates, anti-basin
    dead-end ledger, and Board / Buzz / async-hook bridge panel.
  """

  use RegentsWeb, :html

  alias Regents.Keyfleet.Flight
  alias Regents.Keyfleet.Flight.{Bridges, WorkUnit}

  attr :board, :map, required: true
  attr :ui_mode, :atom, default: nil
  attr :notice, :string, default: nil
  attr :mode_filter, :string, default: "all"
  attr :stage_filter, :string, default: "all"
  attr :search, :string, default: ""
  attr :view, :string, default: "radar"
  attr :selected_unit_id, :string, default: nil
  attr :hide_ephemeral, :boolean, default: false

  def flight(assigns) do
    flight = Map.get(assigns.board, :flight) || empty_flight()
    ui_mode = assigns.ui_mode || Map.get(assigns.board, :ui_mode) || :standard

    filtered_units =
      filter_units(
        flight.work_units,
        assigns.mode_filter,
        assigns.stage_filter,
        assigns.search,
        assigns.hide_ephemeral
      )

    selected_unit = find_selected_unit(flight.work_units, assigns.selected_unit_id)
    dag = Bridges.causal_dag(filtered_units)

    assigns =
      assign(assigns,
        flight: flight,
        ui_mode: ui_mode,
        filtered_units: filtered_units,
        selected_unit: selected_unit,
        dag: dag,
        fanout_templates: Flight.fanout_templates(),
        can_switch_mode?: Map.get(assigns.board, :personal_owner?, false)
      )

    ~H"""
    <section
      id="workspace-flight"
      class="kf-flight"
      data-ui-mode={@ui_mode}
      phx-hook="KeyfleetFlightKeys"
      aria-labelledby="kf-flight-title"
    >
      <header class="kf-flight__head">
        <div class="kf-flight__title-group">
          <h2 id="kf-flight-title">
            {if @ui_mode == :developer, do: "Flight Control", else: "Agent Inbox"}
          </h2>
          <p class="kf-flight__summary" data-tabular>
            <%= if @ui_mode == :developer do %>
              {@flight.counts.open_decisions} waiting · {@flight.counts.active_leases} live leases · {@flight.counts.total} units · {@flight.counts.stuck_loops} stuck · {@flight.counts.dead_ends} dead ends
            <% else %>
              {@flight.counts.open_decisions} needing input · {@flight.counts.active_leases} working now · {@flight.counts.shipped} finished
            <% end %>
          </p>
        </div>

        <div class="kf-flight__mode-switch" role="group" aria-label="Workspace mode">
          <button
            id="flight-mode-standard"
            type="button"
            class="kf-flight__mode-btn"
            aria-pressed={to_string(@ui_mode == :standard)}
            phx-click="flight_set_ui_mode"
            phx-value-mode="standard"
          >
            Standard
          </button>
          <button
            id="flight-mode-developer"
            type="button"
            class="kf-flight__mode-btn"
            aria-pressed={to_string(@ui_mode == :developer)}
            phx-click="flight_set_ui_mode"
            phx-value-mode="developer"
          >
            Developer mode
          </button>
        </div>
      </header>

      <p :if={@notice} id="flight-notice" class="kf-flight__notice" role="status">
        {@notice}
      </p>

      <%!-- 0. LIVE TELEMETRY & KEYBOARD STRIP (Developer Mode only) --%>
      <div :if={@ui_mode == :developer} id="kf-flight-telemetry" class="kf-flight__telemetry">
        <div class="kf-flight__kpi">
          <span class="kf-flight__kpi-label">Fleet burn</span>
          <strong class="kf-flight__kpi-val" data-tabular>
            {format_cost(Map.get(@flight.counts, :total_cost_micro_usdc, 0))}
          </strong>
        </div>
        <div class="kf-flight__kpi">
          <span class="kf-flight__kpi-label">Active leases</span>
          <strong class="kf-flight__kpi-val" data-tabular>{@flight.counts.active_leases}</strong>
        </div>
        <div class="kf-flight__kpi">
          <span class="kf-flight__kpi-label">Stuck loops</span>
          <strong
            class={["kf-flight__kpi-val", if(@flight.counts.stuck_loops > 0, do: "kf-flight__stuck")]}
            data-tabular
          >
            {@flight.counts.stuck_loops}
          </strong>
        </div>
        <div class="kf-flight__kpi">
          <span class="kf-flight__kpi-label">Oldest wait</span>
          <strong class="kf-flight__kpi-val" data-tabular>
            {format_age(Map.get(@flight.counts, :oldest_decision_seconds, 0))}
          </strong>
        </div>
      </div>

      <p :if={@ui_mode == :developer} class="kf-flight__shortcuts">
        Keyboard: <span class="kf-flight__kbd">j</span>/<span class="kf-flight__kbd">k</span>
        select card · <span class="kf-flight__kbd">1</span>–<span class="kf-flight__kbd">4</span>
        decide · <span class="kf-flight__kbd">g</span>
        Radar/DAG · <span class="kf-flight__kbd">/</span>
        search · <span class="kf-flight__kbd">e</span>
        quick runs · <span class="kf-flight__kbd">n</span> spawn
      </p>

      <%!-- 1. DECISION QUEUE (Shared core, adapted copy per lens) --%>
      <section class="kf-flight__panel" aria-labelledby="kf-decisions-title">
        <div class="kf-flight__panel-head">
          <h3 id="kf-decisions-title">
            {if @ui_mode == :developer, do: "Decision Queue", else: "Needs your input"}
          </h3>
          <span class="kf-flight__count" data-tabular>
            {length(@flight.decisions)} open
          </span>
        </div>

        <p :if={@flight.decisions == []} class="kf-flight__empty">
          <%= if @ui_mode == :developer do %>
            No paused gates or tripwires. Autonomous branches are running cleanly.
          <% else %>
            All caught up — your agents are working in the background and will only ask here when they need a decision.
          <% end %>
        </p>

        <ul :if={@flight.decisions != []} id="kf-decision-list" class="kf-flight__decisions">
          <li
            :for={{decision, card_idx} <- Enum.with_index(@flight.decisions)}
            id={"flight-decision-#{decision.id}"}
            class="kf-flight__decision-card"
            data-kind={decision.kind}
            data-decision-card="true"
            data-focused={if card_idx == 0 and @ui_mode == :developer, do: "true"}
          >
            <div class="kf-flight__decision-meta">
              <span class="kf-flight__tag" data-tone={decision_tone(decision.kind)}>
                {decision_label(decision.kind, @ui_mode)}
              </span>
              <span class="kf-flight__muted">
                Asked by {decision.requested_by_name || "agent"}
              </span>
            </div>

            <p class="kf-flight__question">{decision.question}</p>

            <ul :if={decision.evidence_refs != []} class="kf-flight__evidence">
              <li :for={ref <- decision.evidence_refs}>
                <strong>{ref["label"] || ref["kind"] || "Evidence"}:</strong>
                <span>{ref["detail"] || ref["url"] || inspect(ref)}</span>
              </li>
            </ul>

            <form
              id={"flight-decision-form-#{decision.id}"}
              class="kf-flight__decision-form"
              phx-submit="flight_answer_decision"
            >
              <input type="hidden" name="decision_id" value={decision.id} />
              <div class="kf-flight__options">
                <button
                  :for={{opt, idx} <- Enum.with_index(decision.options || [], 1)}
                  type="submit"
                  name="chosen_option_id"
                  value={opt["id"]}
                  data-option-index={idx}
                  class={[
                    "kf-flight__option-btn",
                    if(opt["recommended"], do: "kf-flight__option-btn--recommended")
                  ]}
                >
                  <span :if={@ui_mode == :developer} class="kf-flight__kbd">{idx}</span>
                  <span class="kf-flight__option-copy">
                    <span class="kf-flight__option-label">{opt["label"]}</span>
                    <span :if={present?(opt["summary"])} class="kf-flight__option-summary">
                      {opt["summary"]}
                    </span>
                  </span>
                </button>
              </div>
              <label class="kf-flight__steer-field">
                <span class="visually-hidden">Optional note</span>
                <input
                  type="text"
                  name="steer_note"
                  maxlength="400"
                  placeholder={
                    if @ui_mode == :developer,
                      do: "Optional steer note injected into the agent’s next turn…",
                      else: "Optional instruction for your agent…"
                  }
                />
              </label>
            </form>
          </li>
        </ul>
      </section>

      <%!-- 2. ACTIVE WORK: Standard View vs Developer Fleet Radar + Causal DAG --%>
      <section class="kf-flight__panel" aria-labelledby="kf-radar-title">
        <div class="kf-flight__panel-head">
          <h3 id="kf-radar-title">
            {if @ui_mode == :developer, do: "Fleet Radar", else: "What your agents are working on"}
          </h3>

          <div class="kf-flight__controls">
            <div
              :if={@ui_mode == :developer}
              class="kf-flight__filters"
              role="group"
              aria-label="View lens"
            >
              <button
                id="flight-view-radar"
                type="button"
                class="kf-flight__filter-btn"
                aria-pressed={to_string(@view != "dag")}
                phx-click="flight_set_view"
                phx-value-view="radar"
              >
                Radar
              </button>
              <button
                id="flight-view-dag"
                type="button"
                class="kf-flight__filter-btn"
                aria-pressed={to_string(@view == "dag")}
                phx-click="flight_set_view"
                phx-value-view="dag"
              >
                Causal DAG
              </button>
            </div>

            <div
              :if={@ui_mode == :developer}
              class="kf-flight__filters"
              role="group"
              aria-label="Filter by mode"
            >
              <button
                :for={{val, label} <- mode_filters()}
                type="button"
                class="kf-flight__filter-btn"
                aria-pressed={to_string(@mode_filter == val)}
                phx-click="flight_filter_mode"
                phx-value-mode={val}
              >
                {label}
              </button>
            </div>

            <button
              id="flight-toggle-ephemeral"
              type="button"
              class="kf-flight__filter-btn"
              aria-pressed={to_string(@hide_ephemeral)}
              phx-click="flight_toggle_ephemeral"
            >
              {if @hide_ephemeral, do: "Show quick runs", else: "Hide quick runs"}
            </button>
          </div>
        </div>

        <div :if={@ui_mode == :developer} class="kf-flight__search-row">
          <form phx-change="flight_search" class="kf-flight__search-form">
            <label class="visually-hidden" for="flight-search-input">Filter work units</label>
            <input
              id="flight-search-input"
              type="search"
              name="q"
              value={@search}
              placeholder="Filter 10–100 units by title, agent, or step (/)…"
              phx-debounce="150"
            />
          </form>
          <div class="kf-flight__filters" role="group" aria-label="Filter by stage">
            <button
              :for={{val, label} <- stage_filters()}
              type="button"
              class="kf-flight__filter-btn"
              aria-pressed={to_string(@stage_filter == val)}
              phx-click="flight_filter_stage"
              phx-value-stage={val}
            >
              {label}
            </button>
          </div>
        </div>

        <p :if={@filtered_units == []} class="kf-flight__empty">
          <%= if @ui_mode == :developer do %>
            No work units match this filter yet. Spawn a task or swarm fan-out below, run a Claude Code / Codex async hook, or post via the Board bridge.
          <% else %>
            Nothing running yet. Give your agents a task below to get started.
          <% end %>
        </p>

        <%= if @ui_mode == :standard do %>
          <.standard_list units={@filtered_units} />
        <% else %>
          <%= if @view == "dag" do %>
            <.causal_dag_view
              :if={@filtered_units != []}
              dag={@dag}
              selected_id={@selected_unit_id}
            />
          <% else %>
            <.radar_table
              :if={@filtered_units != []}
              units={@filtered_units}
              selected_id={@selected_unit_id}
            />
          <% end %>
        <% end %>
      </section>

      <%!-- 2B. WORK UNIT PROOF INSPECTOR (Developer Mode, on row/node click) --%>
      <.unit_inspector
        :if={@ui_mode == :developer and not is_nil(@selected_unit)}
        unit={@selected_unit}
        all_units={@flight.work_units}
        dead_ends={@flight.dead_ends}
      />

      <%!-- 3. QUICK SPAWN + SWARM FAN-OUT (Tailored per lens) --%>
      <div class={if @ui_mode == :developer, do: "kf-flight__dev-grid"}>
        <section class="kf-flight__panel" aria-labelledby="kf-spawn-title">
          <div class="kf-flight__panel-head">
            <h3 id="kf-spawn-title">
              {if @ui_mode == :developer,
                do: "Spawn work unit",
                else: "Ask your agents to do something"}
            </h3>
          </div>
          <form id="kf-flight-spawn-form" class="kf-flight__spawn-form" phx-submit="flight_spawn_unit">
            <input
              id="kf-flight-spawn-title"
              type="text"
              name="title"
              maxlength="180"
              required
              placeholder={
                if @ui_mode == :developer,
                  do: "e.g. Profile Metal decode latency or fix webhook retry race",
                  else: "e.g. Draft weekly summary or compare Kyoto hotel options"
              }
            />
            <div :if={@ui_mode == :developer} class="kf-flight__spawn-opts">
              <select name="mode" aria-label="Work unit mode">
                <option value="probe">probe (research)</option>
                <option value="spec">spec (plan)</option>
                <option value="build" selected>build (code)</option>
                <option value="verify">verify (review)</option>
                <option value="ops">ops</option>
              </select>
              <select name="scale" aria-label="Scale">
                <option value="durable" selected>durable</option>
                <option value="ephemeral">ephemeral (quick)</option>
              </select>
              <select name="ship_gate" aria-label="Ship approval gate">
                <option value="human_gate" selected>human ship gate</option>
                <option value="auto">auto ship</option>
              </select>
            </div>
            <input
              type="text"
              name="summary"
              maxlength="500"
              placeholder="Optional context or acceptance criteria…"
            />
            <button type="submit" class="rg-button rg-button--primary">
              <span class="rg-button__label">
                {if @ui_mode == :developer, do: "Spawn unit", else: "Start task"}
              </span>
            </button>
          </form>
        </section>

        <section
          :if={@ui_mode == :developer}
          id="kf-fanout-panel"
          class="kf-flight__panel"
          aria-labelledby="kf-fanout-title"
        >
          <div class="kf-flight__panel-head">
            <h3 id="kf-fanout-title">Swarm fan-out launcher</h3>
            <span class="kf-flight__count">Parent + N branches + verifier barrier</span>
          </div>
          <p class="kf-flight__muted">
            Dispatch orthogonal parallel workstreams that automatically feed a dependent verification barrier unit.
          </p>
          <form
            id="kf-flight-fanout-form"
            class="kf-flight__spawn-form"
            phx-submit="flight_spawn_fanout"
          >
            <select name="template" aria-label="Swarm fan-out template">
              <option :for={{slug, tpl} <- @fanout_templates} value={slug}>
                {tpl.label} — {tpl.description}
              </option>
            </select>
            <input
              type="text"
              name="title"
              maxlength="180"
              required
              placeholder="Goal title, e.g. Cut Inkling2 Metal decode latency by 15%"
            />
            <button type="submit" class="rg-button rg-button--secondary">
              <span class="rg-button__label">Launch fan-out</span>
            </button>
          </form>
        </section>
      </div>

      <%!-- 4. DEVELOPER-ONLY: Dead-End Ledger + Board/Buzz/Hook Bridges + kf top --%>
      <div :if={@ui_mode == :developer} class="kf-flight__dev-grid">
        <section class="kf-flight__panel" aria-labelledby="kf-dead-ends-title">
          <div class="kf-flight__panel-head">
            <h3 id="kf-dead-ends-title">Dead-end memory (auto-injected on claim)</h3>
            <span class="kf-flight__count" data-tabular>{length(@flight.dead_ends)}</span>
          </div>
          <p :if={@flight.dead_ends == []} class="kf-flight__empty">
            No dead ends recorded yet. Failed probes logged via <code>keyfleet_flight_dead_end</code>
            appear here automatically.
          </p>
          <ul :if={@flight.dead_ends != []} class="kf-flight__dead-ends">
            <li :for={de <- @flight.dead_ends}>
              <strong>{de.title}</strong>
              <p class="kf-flight__muted">{de.dead_end_reason}</p>
            </li>
          </ul>
        </section>

        <section class="kf-flight__panel" aria-labelledby="kf-bridges-title">
          <div class="kf-flight__panel-head">
            <h3 id="kf-bridges-title">Board · Buzz · SSE · Zero-latency hooks</h3>
            <span class="kf-flight__count" data-tabular>{length(@flight.relay_events)} events</span>
          </div>
          <p class="kf-flight__muted">
            Zero LLM proxy overhead — agents call providers directly and stream async updates via hooks, SSE, MCP, or Board/Buzz bridges.
          </p>
          <pre tabindex="0" class="kf-flight__code"><code>{dev_quickstart_snippet(@board.fleet_id)}</code></pre>
        </section>
      </div>
    </section>
    """
  end

  attr :units, :list, required: true

  defp standard_list(assigns) do
    ~H"""
    <ul :if={@units != []} id="kf-standard-list" class="kf-flight__standard-list">
      <li :for={unit <- @units} id={"flight-unit-#{unit.id}"} class="kf-flight__standard-card">
        <div class="kf-flight__standard-main">
          <div class="kf-flight__standard-head">
            <h4>{unit.title}</h4>
            <span class="kf-flight__tag" data-tone={stage_tone(unit.stage)}>
              {friendly_stage(unit.stage)}
            </span>
          </div>
          <p :if={present?(unit.current_step)} class="kf-flight__muted">
            Latest update: {unit.current_step}
          </p>
          <p :if={present?(unit.summary)} class="kf-flight__body">
            {unit.summary}
          </p>
        </div>
        <form
          :if={unit.stage in [:plan, :execute, :review, :approve]}
          class="kf-flight__inline-steer"
          phx-submit="flight_steer_unit"
        >
          <input type="hidden" name="work_unit_id" value={unit.id} />
          <input
            type="text"
            name="note"
            maxlength="400"
            placeholder="Send a note to adjust direction…"
            required
          />
          <button type="submit" class="rg-button rg-button--secondary">
            <span class="rg-button__label">Send</span>
          </button>
        </form>
      </li>
    </ul>
    """
  end

  attr :units, :list, required: true
  attr :selected_id, :string, default: nil

  defp radar_table(assigns) do
    ~H"""
    <div class="kf-flight__radar-wrap">
      <table id="kf-radar-table" class="kf-flight__radar">
        <thead>
          <tr>
            <th>Work unit</th>
            <th>Mode</th>
            <th>Stage</th>
            <th>Lease &amp; step</th>
            <th class="kf-flight__num">Retries / Cost</th>
            <th>Actions</th>
          </tr>
        </thead>
        <tbody>
          <tr
            :for={unit <- @units}
            id={"flight-unit-#{unit.id}"}
            data-stage={unit.stage}
            data-stuck={to_string(stuck?(unit))}
            data-selected={to_string(@selected_id == unit.id)}
          >
            <td>
              <button
                type="button"
                class="kf-flight__unit-select"
                phx-click="flight_select_unit"
                phx-value-id={unit.id}
              >
                <span class="kf-flight__unit-title">{unit.title}</span>
              </button>
              <div class="kf-flight__unit-sub">
                <span>{unit.scale}</span>
                <span :if={unit.depends_on_ids != []}>
                  · {length(unit.depends_on_ids)} deps
                </span>
                <span :if={present?(unit.graph_item_id)}>
                  · {unit.graph_item_id}
                </span>
                <span :if={unit.reviewer_name}>
                  · reviewed by {unit.reviewer_name} ({unit.verdict})
                </span>
              </div>
            </td>
            <td><span class="kf-flight__tag">{unit.mode}</span></td>
            <td>
              <span class="kf-flight__tag" data-tone={stage_tone(unit.stage)}>
                {unit.stage}
              </span>
            </td>
            <td>
              <div class="kf-flight__lease">
                {lease_summary(unit)}
              </div>
              <div :if={present?(unit.current_step)} class="kf-flight__unit-sub">
                {unit.current_step}
              </div>
            </td>
            <td class="kf-flight__num" data-tabular>
              <span class={if stuck?(unit), do: "kf-flight__stuck"}>
                {unit.retry_count}x
              </span>
              · {format_cost(unit.estimated_cost_micro_usdc)}
            </td>
            <td>
              <div class="kf-flight__row-actions">
                <button
                  type="button"
                  class="kf-flight__mini-btn"
                  phx-click="flight_select_unit"
                  phx-value-id={unit.id}
                >
                  Inspect
                </button>
                <button
                  :if={unit.scale == :ephemeral}
                  type="button"
                  class="kf-flight__mini-btn"
                  phx-click="flight_promote_unit"
                  phx-value-id={unit.id}
                >
                  Promote
                </button>
                <button
                  :if={unit.scale == :durable and unit.stage in [:plan, :execute]}
                  type="button"
                  class="kf-flight__mini-btn"
                  phx-click="flight_collapse_unit"
                  phx-value-id={unit.id}
                >
                  Fold
                </button>
                <button
                  :if={unit.stage in [:review, :approve]}
                  type="button"
                  class="kf-flight__mini-btn"
                  phx-click="flight_approve_ship"
                  phx-value-id={unit.id}
                >
                  Ship
                </button>
                <details
                  id={"flight-row-steer-#{unit.id}"}
                  class="kf-flight__row-steer"
                  phx-mounted={Phoenix.LiveView.JS.ignore_attributes(["open"])}
                >
                  <summary class="kf-flight__mini-btn">Steer</summary>
                  <form class="kf-flight__steer-popover" phx-submit="flight_steer_unit">
                    <input type="hidden" name="work_unit_id" value={unit.id} />
                    <input
                      type="text"
                      name="note"
                      maxlength="400"
                      placeholder="Inject live steer note…"
                      required
                    />
                    <button type="submit" class="kf-flight__mini-btn">Send</button>
                  </form>
                </details>
              </div>
            </td>
          </tr>
        </tbody>
      </table>
    </div>
    """
  end

  attr :dag, :map, required: true
  attr :selected_id, :string, default: nil

  defp causal_dag_view(assigns) do
    ~H"""
    <div id="kf-causal-dag" class="kf-flight__dag">
      <div :for={root <- @dag.roots} class="kf-flight__dag-group">
        <.dag_node
          unit={root}
          dag={@dag}
          selected_id={@selected_id}
          depth={0}
        />
        <div
          :if={Map.get(@dag.children_by_parent, root.id, []) != []}
          class="kf-flight__dag-children"
        >
          <.dag_node
            :for={child <- Map.get(@dag.children_by_parent, root.id, [])}
            unit={child}
            dag={@dag}
            selected_id={@selected_id}
            depth={1}
          />
        </div>
      </div>
    </div>
    """
  end

  attr :unit, :map, required: true
  attr :dag, :map, required: true
  attr :selected_id, :string, default: nil
  attr :depth, :integer, default: 0

  defp dag_node(assigns) do
    deps =
      Enum.map(assigns.unit.depends_on_ids || [], fn dep_id ->
        case Map.get(assigns.dag.units_by_id, dep_id) do
          nil -> %{id: dep_id, title: String.slice(dep_id, 0, 8), stage: :plan}
          found -> found
        end
      end)

    dependents_count = length(Map.get(assigns.dag.dependents_by_id, assigns.unit.id, []))
    assigns = assign(assigns, deps: deps, dependents_count: dependents_count)

    ~H"""
    <button
      type="button"
      id={"flight-dag-node-#{@unit.id}"}
      class="kf-flight__dag-node"
      data-selected={to_string(@selected_id == @unit.id)}
      data-depth={@depth}
      data-stage={@unit.stage}
      phx-click="flight_select_unit"
      phx-value-id={@unit.id}
    >
      <div class="kf-flight__dag-node-head">
        <span class="kf-flight__unit-title">{@unit.title}</span>
        <span class="kf-flight__dag-tags">
          <span class="kf-flight__tag">{@unit.mode}</span>
          <span class="kf-flight__tag" data-tone={stage_tone(@unit.stage)}>{@unit.stage}</span>
        </span>
      </div>
      <div class="kf-flight__unit-sub" data-tabular>
        <span>{lease_summary(@unit)}</span>
        <span :if={@unit.retry_count > 0} class={if stuck?(@unit), do: "kf-flight__stuck"}>
          · {@unit.retry_count}x retries
        </span>
        <span :if={@dependents_count > 0}>
          · unblocks {@dependents_count}
        </span>
      </div>
      <div :if={@deps != []} class="kf-flight__dag-deps">
        <span class="kf-flight__muted">Waits on:</span>
        <span :for={dep <- @deps} class="kf-flight__tag" data-tone={stage_tone(dep.stage)}>
          {dep.title} ({dep.stage})
        </span>
      </div>
    </button>
    """
  end

  attr :unit, :map, required: true
  attr :all_units, :list, required: true
  attr :dead_ends, :list, required: true

  defp unit_inspector(assigns) do
    policy = Map.merge(WorkUnit.default_gate_policy(), assigns.unit.gate_policy || %{})
    pr_markdown = Bridges.github_pr_body(assigns.unit, assigns.dead_ends)
    by_id = Map.new(assigns.all_units, &{&1.id, &1})

    upstream =
      Enum.map(assigns.unit.depends_on_ids || [], fn id ->
        Map.get(by_id, id) || %{id: id, title: id, stage: :plan}
      end)

    assigns =
      assign(assigns,
        policy: policy,
        pr_markdown: pr_markdown,
        upstream: upstream
      )

    ~H"""
    <section
      id="kf-unit-inspector"
      class="kf-flight__panel kf-flight__inspector"
      aria-labelledby="kf-inspector-title"
    >
      <div class="kf-flight__panel-head">
        <div>
          <h3 id="kf-inspector-title">Unit Inspector · {@unit.title}</h3>
          <p class="kf-flight__muted">
            <code>{@unit.id}</code>
            · {@unit.mode} · {@unit.scale} · stage <strong>{@unit.stage}</strong>
            <span :if={present?(@unit.graph_item_id)}>
              · ActiveGraph <code>{@unit.graph_item_id}</code>
            </span>
          </p>
        </div>
        <div class="kf-flight__row-actions">
          <button
            id="kf-copy-pr-bundle"
            type="button"
            class="kf-flight__mini-btn"
            data-copy-text={@pr_markdown}
          >
            <span data-copy-label>Copy GitHub PR proof bundle</span>
          </button>
          <button
            id="kf-sync-graph-btn"
            type="button"
            class="kf-flight__mini-btn"
            phx-click="flight_sync_graph"
            phx-value-id={@unit.id}
          >
            {if present?(@unit.graph_item_id),
              do: "Synced to ActiveGraph",
              else: "Sync to ActiveGraph"}
          </button>
          <button
            id="kf-close-inspector"
            type="button"
            class="kf-flight__mini-btn"
            phx-click="flight_select_unit"
            phx-value-id=""
          >
            Close (Esc)
          </button>
        </div>
      </div>

      <div class="kf-flight__dev-grid">
        <div class="kf-flight__inspector-col">
          <h4>Gate contract (live autonomy dials)</h4>
          <form
            id="kf-gate-policy-form"
            class="kf-flight__gate-form"
            phx-submit="flight_update_gate_policy"
          >
            <input type="hidden" name="work_unit_id" value={@unit.id} />
            <label :for={stage <- ~w(plan execute review ship)} class="kf-flight__gate-field">
              <span>{stage}</span>
              <select name={stage}>
                <option
                  :for={opt <- ~w(auto verifier_gate peer_gate human_gate)}
                  value={opt}
                  selected={@policy[stage] == opt}
                >
                  {opt}
                </option>
              </select>
            </label>
            <button type="submit" class="kf-flight__mini-btn">Save gate policy</button>
          </form>

          <div :if={@upstream != []} class="kf-flight__inspector-block">
            <h4>Upstream dependencies</h4>
            <ul class="kf-flight__evidence">
              <li :for={dep <- @upstream}>
                <strong>{dep.title}</strong>
                · <span class="kf-flight__tag" data-tone={stage_tone(dep.stage)}>{dep.stage}</span>
              </li>
            </ul>
          </div>

          <form
            :if={@unit.stage not in [:shipped, :dead_end, :canceled]}
            id="kf-mark-dead-end-form"
            class="kf-flight__spawn-form"
            phx-submit="flight_mark_dead_end"
          >
            <h4>Close branch as dead end (inject into sibling claims)</h4>
            <input type="hidden" name="work_unit_id" value={@unit.id} />
            <input
              type="text"
              name="reason"
              maxlength="400"
              required
              placeholder="Why did this approach fail? Siblings will see this automatically…"
            />
            <button type="submit" class="kf-flight__mini-btn">Log dead end</button>
          </form>
        </div>

        <div class="kf-flight__inspector-col">
          <h4>Steer notes ({length(@unit.steer_notes || [])})</h4>
          <p :if={(@unit.steer_notes || []) == []} class="kf-flight__muted">
            No steer notes sent yet.
          </p>
          <ul :if={(@unit.steer_notes || []) != []} class="kf-flight__evidence">
            <li :for={entry <- @unit.steer_notes}>
              <strong>{entry["by"] || "owner"}:</strong> {entry["note"]}
            </li>
          </ul>

          <div :if={is_map(@unit.verification_receipt) and map_size(@unit.verification_receipt) > 0}>
            <h4>Verification receipt</h4>
            <pre tabindex="0" class="kf-flight__code"><code>{Jason.encode!(@unit.verification_receipt, pretty: true)}</code></pre>
          </div>
        </div>
      </div>
    </section>
    """
  end

  defp filter_units(units, mode_filter, stage_filter, search, hide_ephemeral) do
    mode = mode_filter || "all"
    stage = stage_filter || "all"
    needle = search |> to_string() |> String.trim() |> String.downcase()

    Enum.filter(units, fn unit ->
      mode_matches?(unit, mode) and
        stage_matches?(unit, stage) and
        (not hide_ephemeral or unit.scale == :durable) and
        search_matches?(unit, needle)
    end)
  end

  defp mode_matches?(_unit, "all"), do: true
  defp mode_matches?(unit, mode), do: Atom.to_string(unit.mode) == mode

  defp stage_matches?(_unit, "all"), do: true
  defp stage_matches?(unit, "active"), do: unit.stage in [:plan, :execute]
  defp stage_matches?(unit, "stuck"), do: stuck?(unit)
  defp stage_matches?(unit, stage), do: Atom.to_string(unit.stage) == stage

  defp search_matches?(_unit, ""), do: true

  defp search_matches?(unit, needle) do
    haystack =
      [unit.title, unit.current_step, unit.lease_holder_name, unit.summary]
      |> Enum.reject(&is_nil/1)
      |> Enum.join(" ")
      |> String.downcase()

    String.contains?(haystack, needle)
  end

  defp find_selected_unit(_units, nil), do: nil
  defp find_selected_unit(_units, ""), do: nil
  defp find_selected_unit(units, id), do: Enum.find(units, &(&1.id == id))

  defp empty_flight do
    %{
      counts: %{
        total: 0,
        active_leases: 0,
        open_decisions: 0,
        in_review: 0,
        needs_approval: 0,
        stuck_loops: 0,
        shipped: 0,
        dead_ends: 0,
        ephemeral: 0,
        total_cost_micro_usdc: 0,
        oldest_decision_seconds: 0
      },
      work_units: [],
      decisions: [],
      dead_ends: [],
      relay_events: []
    }
  end

  defp mode_filters do
    [
      {"all", "All"},
      {"probe", "Probes"},
      {"spec", "Specs"},
      {"build", "Builds"},
      {"verify", "Verify"},
      {"ops", "Ops"}
    ]
  end

  defp stage_filters do
    [
      {"all", "All stages"},
      {"active", "Active"},
      {"review", "Review"},
      {"approve", "Approve"},
      {"stuck", "Stuck"},
      {"shipped", "Shipped"},
      {"dead_end", "Dead ends"}
    ]
  end

  defp decision_label(:tripwire, :developer), do: "Tripwire"
  defp decision_label(:tripwire, :standard), do: "Needs attention"
  defp decision_label(:ship_approval, :developer), do: "Ship gate"
  defp decision_label(:ship_approval, :standard), do: "Ready to approve"
  defp decision_label(:human_gate, _mode), do: "Approval"
  defp decision_label(:fork, :developer), do: "Decision fork"
  defp decision_label(:fork, :standard), do: "Choice needed"
  defp decision_label(other, _mode), do: to_string(other)

  defp decision_tone(:tripwire), do: "held"
  defp decision_tone(:ship_approval), do: "waiting"
  defp decision_tone(_), do: "open"

  defp stage_tone(:shipped), do: "done"
  defp stage_tone(:approve), do: "waiting"
  defp stage_tone(:review), do: "waiting"
  defp stage_tone(:execute), do: "doing"
  defp stage_tone(:dead_end), do: "held"
  defp stage_tone(_), do: "open"

  defp friendly_stage(:plan), do: "Queued"
  defp friendly_stage(:execute), do: "In progress"
  defp friendly_stage(:review), do: "Being checked"
  defp friendly_stage(:approve), do: "Ready for approval"
  defp friendly_stage(:shipped), do: "Completed"
  defp friendly_stage(:dead_end), do: "Stopped"
  defp friendly_stage(:canceled), do: "Canceled"
  defp friendly_stage(other), do: to_string(other)

  defp stuck?(unit),
    do:
      unit.stage in [:plan, :execute] and unit.retry_count >= WorkUnit.tripwire_retry_threshold()

  defp lease_summary(%{lease_holder_name: holder, lease_expires_at: %DateTime{} = exp})
       when is_binary(holder) do
    secs = DateTime.diff(exp, DateTime.utc_now(), :second)

    if secs > 0 do
      "#{holder} · #{div(secs, 60)}m #{rem(secs, 60)}s left"
    else
      "Lease expired (ready to claim)"
    end
  end

  defp lease_summary(_unit), do: "Unclaimed"

  defp format_cost(micro) when is_integer(micro) and micro > 0 do
    dollars = micro / 1_000_000
    "$" <> :erlang.float_to_binary(dollars, decimals: 2)
  end

  defp format_cost(_), do: "$0.00"

  defp format_age(secs) when is_integer(secs) and secs >= 3600,
    do: "#{div(secs, 3600)}h #{div(rem(secs, 3600), 60)}m"

  defp format_age(secs) when is_integer(secs) and secs >= 60,
    do: "#{div(secs, 60)}m #{rem(secs, 60)}s"

  defp format_age(secs) when is_integer(secs) and secs > 0, do: "#{secs}s"
  defp format_age(_), do: "0s"

  defp present?(s) when is_binary(s), do: String.trim(s) != ""
  defp present?(_), do: false

  defp dev_quickstart_snippet(fleet_id) do
    """
    # 1. Install zero-latency hooks & launch live SSE terminal radar
    kf init --fleet #{fleet_id} --claude-code --git-hook
    kf top --fleet #{fleet_id}
    kf stream --fleet #{fleet_id}

    # 2. Fan-out 4 orthogonal anti-basin agents + worker watch loop
    kf fanout --fleet #{fleet_id} --template anti_basin_4lens --title "Cut decode latency"
    kf watch --fleet #{fleet_id} --mode build --exec "mix test"

    # 3. Signed SSE, Board & Buzz NIP-01 bridges
    GET  /api/v1/keyfleet/agent/fleets/#{fleet_id}/flight/stream
    GET  /api/v1/keyfleet/agent/fleets/#{fleet_id}/bridges/board/channels
    GET  /api/v1/keyfleet/agent/fleets/#{fleet_id}/bridges/buzz/events
    """
    |> String.trim()
  end
end
