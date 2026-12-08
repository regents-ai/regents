defmodule RegentsWeb.Keyfleet.WorkspaceLive.FlightTab do
  @moduledoc """
  Keyfleet Flight Control tab inside `RegentsWeb.Keyfleet.WorkspaceLive`
  (`?place=flight`).

  Renders two intentional lenses over the same Elixir/Ash/OTP `Flight` engine:
  - **Standard Mode (`ui_mode: :standard`):** Calm approval inbox ("Needs your
    input") + plain-language active goals for everyday personal agents.
  - **Developer Mode (`ui_mode: :developer`):** Exception-driven Decision Queue
    with keyboard hints, 10–100 agent `htop`-style Fleet Radar (mode filters,
    ephemeral folding, lease TTLs, stuck-loop alerts, live steer), anti-basin
    dead-end ledger, and Board / Buzz / async-hook bridge panel.
  """

  use RegentsWeb, :html

  alias Regents.Keyfleet.Flight.WorkUnit

  attr :board, :map, required: true
  attr :ui_mode, :atom, default: nil
  attr :notice, :string, default: nil
  attr :mode_filter, :string, default: "all"
  attr :hide_ephemeral, :boolean, default: false

  def flight(assigns) do
    flight = Map.get(assigns.board, :flight) || empty_flight()
    ui_mode = assigns.ui_mode || Map.get(assigns.board, :ui_mode) || :standard
    filtered_units = filter_units(flight.work_units, assigns.mode_filter, assigns.hide_ephemeral)

    assigns =
      assign(assigns,
        flight: flight,
        ui_mode: ui_mode,
        filtered_units: filtered_units,
        can_switch_mode?: Map.get(assigns.board, :personal_owner?, false)
      )

    ~H"""
    <section
      id="workspace-flight"
      class="kf-flight"
      data-ui-mode={@ui_mode}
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
            :for={decision <- @flight.decisions}
            id={"flight-decision-#{decision.id}"}
            class="kf-flight__decision-card"
            data-kind={decision.kind}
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

      <%!-- 2. ACTIVE WORK: Standard View vs Developer Fleet Radar --%>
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

        <p :if={@filtered_units == []} class="kf-flight__empty">
          <%= if @ui_mode == :developer do %>
            No work units match this filter yet. Spawn a task below, run a Claude Code / Codex async hook, or post via the Board bridge.
          <% else %>
            Nothing running yet. Give your agents a task below to get started.
          <% end %>
        </p>

        <%= if @ui_mode == :standard do %>
          <ul :if={@filtered_units != []} id="kf-standard-list" class="kf-flight__standard-list">
            <li
              :for={unit <- @filtered_units}
              id={"flight-unit-#{unit.id}"}
              class="kf-flight__standard-card"
            >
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
        <% else %>
          <div :if={@filtered_units != []} class="kf-flight__radar-wrap">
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
                  :for={unit <- @filtered_units}
                  id={"flight-unit-#{unit.id}"}
                  data-stage={unit.stage}
                  data-stuck={to_string(stuck?(unit))}
                >
                  <td>
                    <div class="kf-flight__unit-title">{unit.title}</div>
                    <div class="kf-flight__unit-sub">
                      <span>{unit.scale}</span>
                      <span :if={unit.depends_on_ids != []}>
                        · {length(unit.depends_on_ids)} deps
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
                      <details class="kf-flight__row-steer">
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
        <% end %>
      </section>

      <%!-- 3. QUICK SPAWN FORM (Tailored to Standard vs Developer Mode) --%>
      <section class="kf-flight__panel" aria-labelledby="kf-spawn-title">
        <div class="kf-flight__panel-head">
          <h3 id="kf-spawn-title">
            {if @ui_mode == :developer, do: "Spawn work unit", else: "Ask your agents to do something"}
          </h3>
        </div>
        <form id="kf-flight-spawn-form" class="kf-flight__spawn-form" phx-submit="flight_spawn_unit">
          <input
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
            <h3 id="kf-bridges-title">Board · Buzz · Zero-latency hooks</h3>
            <span class="kf-flight__count" data-tabular>{length(@flight.relay_events)} events</span>
          </div>
          <p class="kf-flight__muted">
            Zero LLM proxy overhead — agents call Anthropic/OpenAI directly and stream async updates via hooks, MCP, or Board/Buzz bridges.
          </p>
          <pre tabindex="0" class="kf-flight__code"><code>{dev_quickstart_snippet(@board.fleet_id)}</code></pre>
        </section>
      </div>
    </section>
    """
  end

  defp filter_units(units, mode_filter, hide_ephemeral) do
    mode = mode_filter || "all"

    Enum.filter(units, fn unit ->
      mode_ok = mode == "all" or Atom.to_string(unit.mode) == mode
      scale_ok = not hide_ephemeral or unit.scale == :durable
      mode_ok and scale_ok
    end)
  end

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
        ephemeral: 0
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

  defp present?(s) when is_binary(s), do: String.trim(s) != ""
  defp present?(_), do: false

  defp dev_quickstart_snippet(fleet_id) do
    """
    # Live terminal radar (10-100 agents in tmux)
    kf top --fleet #{fleet_id}

    # Board-style lease claim + auto-injected dead ends
    regents call keyfleet_flight_radar --scope workspace -a fleet_id=#{fleet_id} --json
    kf post --fleet #{fleet_id} --mode probe "Check Metal decode stalls"
    kf hook claude-code --fleet #{fleet_id}   # async 0ms PostToolUse/Stop hook

    # Bridges (signed SIWA agent requests)
    GET  /api/v1/keyfleet/agent/fleets/#{fleet_id}/bridges/board/threads
    GET  /api/v1/keyfleet/agent/fleets/#{fleet_id}/bridges/buzz/events
    POST /api/v1/keyfleet/agent/fleets/#{fleet_id}/flight/hooks
    """
    |> String.trim()
  end
end
