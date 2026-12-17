defmodule RegentsWeb.Keyfleet.Components.FleetRoster do
  @moduledoc """
  Adaptive Personal Fleet Agent Roster component.

  Scales cleanly across every personal-agent fleet size without cluttering small
  fleets or drowning large ones:

    * `0` agents — calm empty state pointing to main-agent Live Assembly + single-agent fallback
    * `1–3` agents — spacious cards (no noisy search/bulk chrome)
    * `4–19` agents (~10 sweet spot) — summary metrics strip, `/` search, surface filter chips,
      group-by control, Cards/Table toggle, and scannable Linear-style table rows
    * `20–100` agents (50+ scale) — auto-grouped collapsible sections, 1-click Needs Attention
      triage filter, multi-select sticky Bulk Action Bar, and slide-over Agent Inspector drawer

  Strictly renders genuine cryptographically SIWA-paired agents (`RegentAgents.PairedAgent`).
  """

  use RegentsWeb, :html

  alias Regents.Keyfleet.Fleets.PersonalAgentCatalog

  @default_state %{
    search: "",
    surface: "all",
    attention_only: false,
    group_by: nil,
    view: nil,
    collapsed_groups: MapSet.new(),
    selected_ids: MapSet.new(),
    inspecting_id: nil,
    bulk_role: "coding"
  }

  @doc "Initial roster UI state map stored on the parent LiveView socket."
  def initial_state, do: @default_state

  @doc "Applies search, surface, and needs-attention filters to `roster`."
  def filter_roster(roster, state) when is_list(roster) and is_map(state) do
    query = state |> Map.get(:search, "") |> to_string() |> String.trim() |> String.downcase()
    surface = Map.get(state, :surface, "all")
    attention_only = Map.get(state, :attention_only, false) == true

    roster
    |> Enum.filter(fn agent ->
      surface_match?(agent, surface) and
        (not attention_only or agent.needs_attention?) and
        query_match?(agent, query)
    end)
  end

  @doc "Resolves adaptive density tier (`:empty`, `:compact`, `:medium`, `:scale`)."
  def density_tier(0), do: :empty
  def density_tier(n) when n <= 3, do: :compact
  def density_tier(n) when n <= 19, do: :medium
  def density_tier(_n), do: :scale

  @doc "Effective view mode (`:cards` or `:table`) given total count and user override."
  def effective_view(total, override) do
    case override do
      "cards" -> :cards
      :cards -> :cards
      "table" -> :table
      :table -> :table
      _auto -> if(total <= 3, do: :cards, else: :table)
    end
  end

  @doc ~s[Effective grouping key ("none", "role", "surface", "status").]
  def effective_group_by(total, override) do
    case override do
      g when g in ["none", "role", "surface", "status"] -> g
      _auto -> if(total >= 20, do: "role", else: "none")
    end
  end

  attr :id, :string, default: "personal-fleet-roster"
  attr :roster, :list, required: true
  attr :summary, :map, required: true
  attr :state, :map, default: %{}
  attr :can_manage, :boolean, default: false
  attr :has_fleet, :boolean, default: false
  attr :fleet_id, :string, default: nil

  def panel(assigns) do
    state = Map.merge(@default_state, assigns.state || %{})
    total = assigns.summary.total
    tier = density_tier(total)
    view = effective_view(total, state.view)
    group_by = effective_group_by(total, state.group_by)
    filtered = filter_roster(assigns.roster, state)
    groups = group_agents(filtered, group_by)
    selected_ids = state.selected_ids || MapSet.new()
    selected_count = MapSet.size(selected_ids)
    visible_ids = MapSet.new(filtered, & &1.id)
    all_visible_selected = filtered != [] and MapSet.subset?(visible_ids, selected_ids)

    inspecting =
      case state.inspecting_id do
        id when is_binary(id) and id != "" -> Enum.find(assigns.roster, &(&1.id == id))
        _ -> nil
      end

    active_surfaces =
      PersonalAgentCatalog.surfaces()
      |> Enum.map(fn {atom, label} ->
        {Atom.to_string(atom), label, Map.get(assigns.summary.by_surface, atom, 0)}
      end)
      |> Enum.filter(fn {_slug, _label, count} -> count > 0 end)

    assigns =
      assign(assigns,
        state: state,
        total: total,
        tier: tier,
        view: view,
        group_by: group_by,
        filtered: filtered,
        groups: groups,
        selected_ids: selected_ids,
        selected_count: selected_count,
        all_visible_selected: all_visible_selected,
        inspecting: inspecting,
        active_surfaces: active_surfaces,
        surfaces: PersonalAgentCatalog.surfaces(),
        role_groups: PersonalAgentCatalog.role_groups()
      )

    ~H"""
    <div
      id={@id}
      class="kf-roster"
      phx-hook="KeyfleetRosterKeys"
      data-roster-tier={Atom.to_string(@tier)}
      data-roster-view={Atom.to_string(@view)}
      data-roster-total={@total}
    >
      <div :if={@total == 0} id="personal-paired-agents-empty">
        <Regent.Primitives.empty_state title="No paired agents yet">
          Use your main agent's Onboarding Pass to enroll all of your local, desktop, cloud, and messaging agents, or connect one agent with a one-time code below.
        </Regent.Primitives.empty_state>
        <div :if={@has_fleet and @can_manage} class="kf-activate__actions">
          <button
            type="button"
            id="roster-empty-open-assembly"
            class="rg-button rg-button--primary"
            phx-click="open_assembly"
            phx-value-id={@fleet_id}
          >
            <span class="rg-button__label">Add agents with your main agent</span>
          </button>
        </div>
      </div>

      <div :if={@total >= 4} id="fleet-roster-summary" class="kf-roster__summary">
        <div class="kf-roster__metrics">
          <span><strong>{@summary.total}</strong> paired</span>
          <span><strong>{@summary.active}</strong> active now</span>
          <span><strong>{@summary.recent}</strong> today</span>
          <span :if={@summary.needs_attention > 0}>
            <strong>{@summary.needs_attention}</strong> needing attention
          </span>
          <span>
            <strong>{length(@active_surfaces)}</strong>
            {if length(@active_surfaces) == 1, do: "surface", else: "surfaces"}
          </span>
        </div>
        <div :if={@has_fleet and @can_manage} class="kf-activate__actions">
          <button
            type="button"
            id="roster-summary-add-agents"
            class="rg-button rg-button--secondary"
            phx-click="open_assembly"
            phx-value-id={@fleet_id}
          >
            <span class="rg-button__label">Add agents</span>
          </button>
        </div>
      </div>

      <div :if={@total >= 4} id="fleet-roster-toolbar" class="kf-roster__toolbar">
        <form
          id="fleet-roster-search-form"
          phx-change="roster_search"
          phx-submit="roster_search"
          class="kf-roster__search-wrap"
        >
          <input
            id="fleet-roster-search"
            type="search"
            name="q"
            value={@state.search}
            placeholder="Search agents, runtimes, or roles (/)"
            aria-label="Search paired agents"
            phx-debounce="150"
          />
        </form>

        <div class="kf-roster__toolbar-controls">
          <form phx-change="roster_group_by">
            <select
              id="fleet-roster-group-select"
              name="group_by"
              class="kf-roster__select"
              aria-label="Group agents by"
            >
              <option value="none" selected={@group_by == "none"}>Flat list</option>
              <option value="role" selected={@group_by == "role"}>Group by role</option>
              <option value="surface" selected={@group_by == "surface"}>Group by surface</option>
              <option value="status" selected={@group_by == "status"}>Group by status</option>
            </select>
          </form>

          <div class="kf-assembly__pills" role="group" aria-label="Roster layout">
            <button
              type="button"
              id="fleet-roster-view-table"
              class="kf-assembly__pill"
              aria-pressed={to_string(@view == :table)}
              phx-click="roster_set_view"
              phx-value-view="table"
            >
              Table
            </button>
            <button
              type="button"
              id="fleet-roster-view-cards"
              class="kf-assembly__pill"
              aria-pressed={to_string(@view == :cards)}
              phx-click="roster_set_view"
              phx-value-view="cards"
            >
              Cards
            </button>
          </div>
        </div>
      </div>

      <div
        :if={@total >= 4}
        id="fleet-roster-chips"
        class="kf-roster__chips"
        role="group"
        aria-label="Filter by surface"
      >
        <button
          type="button"
          id="fleet-roster-surface-all"
          class="kf-roster__chip"
          aria-pressed={to_string(@state.surface == "all" and not @state.attention_only)}
          phx-click="roster_filter_surface"
          phx-value-surface="all"
        >
          <span>All</span>
          <span class="kf-roster__chip-count">{@summary.total}</span>
        </button>

        <button
          :for={{slug, label, count} <- @active_surfaces}
          type="button"
          id={"fleet-roster-surface-#{slug}"}
          class="kf-roster__chip"
          aria-pressed={to_string(@state.surface == slug)}
          phx-click="roster_filter_surface"
          phx-value-surface={slug}
        >
          <span>{label}</span>
          <span class="kf-roster__chip-count">{count}</span>
        </button>

        <button
          :if={@summary.needs_attention > 0}
          type="button"
          id="fleet-roster-filter-attention"
          class="kf-roster__chip kf-roster__chip--warn"
          aria-pressed={to_string(@state.attention_only)}
          phx-click="roster_toggle_attention"
        >
          <span>Needs attention</span>
          <span class="kf-roster__chip-count">{@summary.needs_attention}</span>
        </button>
      </div>

      <div :if={@total > 0 and @filtered == []} id="fleet-roster-no-matches">
        <Regent.Primitives.empty_state title="No agents match these filters">
          Clear search or surface filters to see all {@total} paired agents.
        </Regent.Primitives.empty_state>
        <div class="kf-activate__actions">
          <button
            type="button"
            id="fleet-roster-clear-filters"
            class="rg-button rg-button--secondary"
            phx-click="roster_clear_filters"
          >
            <span class="rg-button__label">Reset filters</span>
          </button>
        </div>
      </div>

      <%!-- Cards view (auto for 1-3 agents, optional for 4+) --%>
      <ul
        :if={@filtered != [] and @view == :cards}
        id="personal-paired-agents-list"
        class="kf-roster__cards"
      >
        <li
          :for={agent <- @filtered}
          id={"personal-paired-agent-#{agent.id}"}
          class={[
            "kf-roster__card",
            MapSet.member?(@selected_ids, agent.id) && "kf-roster__card--selected"
          ]}
        >
          <div class="kf-roster__card-head">
            <div class="kf-roster__identity">
              <span class="kf-roster__monogram" aria-hidden="true">{monogram(agent)}</span>
              <div class="kf-roster__name-block">
                <h3 class="kf-roster__name" title={display_name(agent)}>
                  <bdi dir="auto">{display_name(agent)}</bdi>
                </h3>
                <p
                  class="kf-roster__runtime"
                  title={"#{display_runtime(agent)} · #{agent.surface_label}"}
                >
                  <bdi dir="auto">{display_runtime(agent)}</bdi> · {agent.surface_label}
                </p>
              </div>
            </div>
            <span class="kf-roster__status">
              <span class={"kf-roster__dot kf-roster__dot--#{agent.activity}"} aria-hidden="true"></span>
              <span>{agent.activity_label}</span>
            </span>
          </div>

          <p class="kf-roster__wallet">
            <code :if={agent.wallet}>{agent.wallet}</code>
            <span :if={is_nil(agent.wallet)}>Pending wallet</span>
          </p>

          <p
            :if={present_text?(agent.notes)}
            class="kf-activate__note kf-roster__notes-clamp"
            title={agent.notes}
          >
            <bdi dir="auto">{agent.notes}</bdi>
          </p>

          <div class="kf-roster__card-foot">
            <span class="kf-activate__badge">{agent.role_group_label}</span>
            <div class="kf-activate__actions">
              <button
                :if={@can_manage}
                type="button"
                id={"roster-inspect-#{agent.id}"}
                class="rg-button rg-button--quiet"
                phx-click="roster_inspect"
                phx-value-id={agent.id}
              >
                <span class="rg-button__label">Inspect</span>
              </button>
              <a :if={not @can_manage} href="/account/agents" class="rg-button rg-button--quiet">
                <span class="rg-button__label">Manage</span>
              </a>
            </div>
          </div>
        </li>
      </ul>

      <%!-- Table view (auto for 4-19 and 20-100 grouped scale) --%>
      <div
        :if={@filtered != [] and @view == :table}
        id="personal-paired-agents-list"
        class="kf-roster__groups"
      >
        <section
          :for={{group_key, group_label, agents} <- @groups}
          id={"fleet-roster-group-#{group_key}"}
          class="kf-roster__group"
        >
          <% collapsed? = MapSet.member?(@state.collapsed_groups || MapSet.new(), group_key) %>
          <button
            :if={@group_by != "none"}
            type="button"
            id={"fleet-roster-group-toggle-#{group_key}"}
            class="kf-roster__group-head"
            aria-expanded={to_string(not collapsed?)}
            phx-click="roster_toggle_group"
            phx-value-group={group_key}
          >
            <span>{group_label}</span>
            <span class="kf-activate__badge">
              {length(agents)} {if length(agents) == 1, do: "agent", else: "agents"}
            </span>
          </button>

          <div :if={not collapsed?} class="kf-roster__table-wrap">
            <table class="kf-roster__table">
              <thead>
                <tr>
                  <th :if={@can_manage} scope="col">
                    <input
                      type="checkbox"
                      aria-label="Select all visible agents"
                      checked={@all_visible_selected}
                      phx-click="roster_toggle_select_all"
                    />
                  </th>
                  <th scope="col">Agent</th>
                  <th scope="col" class="kf-roster__col-hide-md">Surface</th>
                  <th scope="col" class="kf-roster__col-hide-md">Role</th>
                  <th scope="col">Status</th>
                  <th scope="col" class="kf-roster__col-hide-sm">SIWA Key</th>
                  <th scope="col" class="kf-roster__col-hide-sm">Last seen</th>
                  <th scope="col" class="kf-roster__col-hide-sm"></th>
                </tr>
              </thead>
              <tbody>
                <tr
                  :for={agent <- agents}
                  id={"personal-paired-agent-#{agent.id}"}
                  class={[MapSet.member?(@selected_ids, agent.id) && "kf-roster__row--selected"]}
                >
                  <td :if={@can_manage}>
                    <input
                      type="checkbox"
                      id={"roster-select-#{agent.id}"}
                      aria-label={"Select #{agent.name}"}
                      checked={MapSet.member?(@selected_ids, agent.id)}
                      phx-click="roster_toggle_select"
                      phx-value-id={agent.id}
                    />
                  </td>
                  <td>
                    <button
                      :if={@can_manage}
                      type="button"
                      class="kf-roster__row-btn"
                      phx-click="roster_inspect"
                      phx-value-id={agent.id}
                    >
                      <span class="kf-roster__monogram" aria-hidden="true">{monogram(agent)}</span>
                      <span class="kf-roster__name-block">
                        <span class="kf-roster__name" title={display_name(agent)}>
                          <bdi dir="auto">{display_name(agent)}</bdi>
                        </span>
                        <span
                          class="kf-roster__runtime"
                          title={"#{display_runtime(agent)} · #{agent.surface_label} · #{agent.role_group_label}"}
                        >
                          <bdi dir="auto">{display_runtime(agent)}</bdi><span class="kf-roster__mobile-meta"> · {agent.surface_label} · {agent.role_group_label}</span>
                        </span>
                      </span>
                    </button>
                    <div :if={not @can_manage} class="kf-roster__identity">
                      <span class="kf-roster__monogram" aria-hidden="true">{monogram(agent)}</span>
                      <div class="kf-roster__name-block">
                        <span class="kf-roster__name" title={display_name(agent)}>
                          <bdi dir="auto">{display_name(agent)}</bdi>
                        </span>
                        <span
                          class="kf-roster__runtime"
                          title={"#{display_runtime(agent)} · #{agent.surface_label} · #{agent.role_group_label}"}
                        >
                          <bdi dir="auto">{display_runtime(agent)}</bdi><span class="kf-roster__mobile-meta"> · {agent.surface_label} · {agent.role_group_label}</span>
                        </span>
                      </div>
                    </div>
                  </td>
                  <td class="kf-roster__col-hide-md kf-roster__nowrap-cell">{agent.surface_label}</td>
                  <td class="kf-roster__col-hide-md kf-roster__nowrap-cell">
                    <span class="kf-activate__badge">{agent.role_group_label}</span>
                  </td>
                  <td>
                    <span class="kf-roster__status">
                      <span
                        class={"kf-roster__dot kf-roster__dot--#{agent.activity}"}
                        aria-hidden="true"
                      ></span>
                      <span>{agent.activity_label}</span>
                    </span>
                  </td>
                  <td class="kf-roster__mono-cell kf-roster__col-hide-sm" title={agent.wallet}>
                    {short_wallet(agent.wallet)}
                  </td>
                  <td class="kf-roster__mono-cell kf-roster__col-hide-sm">
                    {format_last_seen(agent.last_contact_at)}
                  </td>
                  <td class="kf-roster__col-hide-sm">
                    <button
                      :if={@can_manage}
                      type="button"
                      id={"roster-inspect-#{agent.id}"}
                      class="rg-button rg-button--quiet"
                      phx-click="roster_inspect"
                      phx-value-id={agent.id}
                    >
                      <span class="rg-button__label">Inspect</span>
                    </button>
                  </td>
                </tr>
              </tbody>
            </table>
          </div>
        </section>
      </div>

      <%!-- Sticky Bulk Action Bar (when 1+ agents selected) --%>
      <div
        :if={@can_manage and @selected_count > 0}
        id="fleet-roster-bulk-bar"
        class="kf-roster__bulk-bar"
        role="region"
        aria-label="Bulk agent actions"
      >
        <span class="kf-roster__bulk-count">
          {@selected_count} {if @selected_count == 1, do: "agent", else: "agents"} selected
        </span>
        <div class="kf-roster__bulk-actions">
          <form phx-submit="roster_bulk_role" class="kf-activate__actions">
            <select
              id="fleet-roster-bulk-role-select"
              name="role_group"
              class="kf-roster__select"
              aria-label="Role group for selected agents"
            >
              <option
                :for={{slug, label} <- @role_groups}
                value={slug}
                selected={@state.bulk_role == slug}
              >
                {label}
              </option>
            </select>
            <button
              type="submit"
              id="fleet-roster-bulk-role-apply"
              class="rg-button rg-button--secondary"
            >
              <span class="rg-button__label">Assign role</span>
            </button>
          </form>

          <button
            type="button"
            id="fleet-roster-bulk-pause"
            class="rg-button rg-button--secondary"
            phx-click="roster_bulk_pause"
            phx-value-paused="true"
          >
            <span class="rg-button__label">Pause</span>
          </button>

          <button
            type="button"
            id="fleet-roster-bulk-resume"
            class="rg-button rg-button--secondary"
            phx-click="roster_bulk_pause"
            phx-value-paused="false"
          >
            <span class="rg-button__label">Resume</span>
          </button>

          <button
            type="button"
            id="fleet-roster-bulk-unpair"
            class="rg-button rg-button--quiet"
            phx-click="roster_bulk_unpair"
            data-confirm={"Unpair #{@selected_count} selected #{if @selected_count == 1, do: "agent", else: "agents"}? They will need a new pass or code to join again."}
            data-confirm-action="Unpair selected"
          >
            <span class="rg-button__label">Unpair</span>
          </button>

          <button
            type="button"
            id="fleet-roster-bulk-clear"
            class="rg-button rg-button--quiet"
            phx-click="roster_clear_selection"
          >
            <span class="rg-button__label">Clear</span>
          </button>
        </div>
      </div>

      <%!-- Slide-Over Agent Inspector Drawer --%>
      <div
        :if={@inspecting && @can_manage}
        id="fleet-roster-inspector-wrap"
        role="dialog"
        aria-modal="true"
        aria-labelledby="fleet-roster-inspector-title"
      >
        <div
          class="kf-roster__inspector-backdrop"
          phx-click="roster_close_inspector"
          aria-hidden="true"
        >
        </div>
        <aside id="fleet-roster-inspector" class="kf-roster__inspector">
          <div class="kf-roster__inspector-head">
            <div class="kf-roster__inspector-title-col">
              <p class="kf-activate__kicker">
                <bdi dir="auto">{display_runtime(@inspecting)}</bdi> · {@inspecting.surface_label}
              </p>
              <h3 id="fleet-roster-inspector-title">
                <bdi dir="auto">{display_name(@inspecting)}</bdi>
              </h3>
            </div>
            <button
              type="button"
              id="fleet-roster-inspector-close"
              class="rg-button rg-button--quiet"
              phx-click="roster_close_inspector"
              data-roster-close
            >
              <span class="rg-button__label">Close</span>
            </button>
          </div>

          <div class="kf-roster__inspector-body">
            <dl class="kf-roster__inspector-facts">
              <div>
                <dt>Status</dt>
                <dd>
                  <span class="kf-roster__status">
                    <span
                      class={"kf-roster__dot kf-roster__dot--#{@inspecting.activity}"}
                      aria-hidden="true"
                    ></span>
                    <span>{@inspecting.activity_label}</span>
                  </span>
                </dd>
              </div>
              <div>
                <dt>SIWA wallet</dt>
                <dd>{@inspecting.wallet || "—"}</dd>
              </div>
              <div>
                <dt>Last check-in</dt>
                <dd>{format_last_seen(@inspecting.last_contact_at)}</dd>
              </div>
              <div>
                <dt>Paired</dt>
                <dd>{format_last_seen(@inspecting.paired_at)}</dd>
              </div>
            </dl>

            <form
              id={"fleet-roster-inspector-form-#{@inspecting.id}"}
              phx-submit="roster_save_inspector"
              class="kf-form"
            >
              <input type="hidden" name="agent[id]" value={@inspecting.id} />

              <label class="kf-form__field">
                <span>Display name</span>
                <input
                  id="inspector-agent-name"
                  type="text"
                  name="agent[name]"
                  value={@inspecting.name}
                  required
                  minlength="1"
                  maxlength="80"
                />
              </label>

              <label class="kf-form__field">
                <span>Runtime label</span>
                <input
                  id="inspector-agent-runtime"
                  type="text"
                  name="agent[runtime_label]"
                  value={@inspecting.runtime_label}
                  maxlength="80"
                  placeholder="Claude Cowork, Town, Poke, Codex…"
                />
              </label>

              <label class="kf-form__field">
                <span>Connection surface</span>
                <select id="inspector-agent-surface" name="agent[surface]">
                  <option
                    :for={{atom, label} <- @surfaces}
                    value={Atom.to_string(atom)}
                    selected={@inspecting.surface == atom}
                  >
                    {label}
                  </option>
                </select>
              </label>

              <label class="kf-form__field">
                <span>Role group</span>
                <select id="inspector-agent-role" name="agent[role_group]">
                  <option
                    :for={{slug, label} <- @role_groups}
                    value={slug}
                    selected={@inspecting.role_group == slug}
                  >
                    {label}
                  </option>
                </select>
              </label>

              <label class="kf-form__field">
                <span>Notes</span>
                <textarea
                  id="inspector-agent-notes"
                  name="agent[notes]"
                  rows="3"
                  maxlength="240"
                  placeholder="What this agent handles in your fleet…"
                >{@inspecting.notes || ""}</textarea>
              </label>

              <div class="kf-activate__actions">
                <button
                  type="submit"
                  id="inspector-agent-save"
                  class="rg-button rg-button--primary"
                >
                  <span class="rg-button__label">Save changes</span>
                </button>
                <button
                  type="button"
                  id="inspector-agent-toggle-pause"
                  class="rg-button rg-button--secondary"
                  phx-click="roster_toggle_pause"
                  phx-value-id={@inspecting.id}
                >
                  <span class="rg-button__label">
                    {if @inspecting.paused, do: "Resume in fleet", else: "Pause in fleet"}
                  </span>
                </button>
              </div>
            </form>

            <div class="kf-roster__danger-zone">
              <p class="kf-activate__note">
                Unpairing immediately revokes this agent's SIWA access across Regents.
              </p>
              <button
                type="button"
                id="inspector-agent-unpair"
                class="rg-button rg-button--quiet"
                phx-click="roster_unpair_agent"
                phx-value-id={@inspecting.id}
                data-confirm={"Unpair #{display_name(@inspecting)}? It will need a new pass or code to pair again."}
                data-confirm-action="Unpair"
              >
                <span class="rg-button__label">Unpair agent</span>
              </button>
            </div>
          </div>
        </aside>
      </div>
    </div>
    """
  end

  defp surface_match?(_agent, "all"), do: true
  defp surface_match?(agent, slug), do: Atom.to_string(agent.surface) == slug

  defp query_match?(_agent, ""), do: true

  defp query_match?(agent, q) do
    haystack =
      [
        agent.name,
        agent.runtime_label,
        agent.surface_label,
        agent.role_group,
        agent.role_group_label,
        agent.wallet,
        agent.notes
      ]
      |> Enum.reject(&is_nil/1)
      |> Enum.join(" ")
      |> String.downcase()

    String.contains?(haystack, q)
  end

  defp group_agents(agents, "none"), do: [{"all", "All agents", agents}]

  defp group_agents(agents, "role") do
    agents
    |> Enum.group_by(& &1.role_group)
    |> Enum.map(fn {slug, list} -> {slug, PersonalAgentCatalog.role_group_label(slug), list} end)
    |> Enum.sort_by(fn {_slug, label, list} -> {-length(list), label} end)
  end

  defp group_agents(agents, "surface") do
    agents
    |> Enum.group_by(&Atom.to_string(&1.surface))
    |> Enum.map(fn {slug, list} -> {slug, PersonalAgentCatalog.surface_label(slug), list} end)
    |> Enum.sort_by(fn {_slug, label, list} -> {-length(list), label} end)
  end

  defp group_agents(agents, "status") do
    order = %{active: 0, recent: 1, idle: 2, stale: 3, paused: 4}

    agents
    |> Enum.group_by(& &1.activity)
    |> Enum.sort_by(fn {activity, _list} -> Map.get(order, activity, 99) end)
    |> Enum.map(fn {activity, list} ->
      {Atom.to_string(activity), hd(list).activity_label, list}
    end)
  end

  defp group_agents(agents, _other), do: [{"all", "All agents", agents}]

  defp display_name(agent) do
    case String.trim(to_string(agent.name || "")) do
      "" -> "Unnamed agent"
      trimmed -> trimmed
    end
  end

  defp display_runtime(agent) do
    case String.trim(to_string(agent.runtime_label || "")) do
      "" -> "Personal Agent"
      trimmed -> trimmed
    end
  end

  defp present_text?(val) when is_binary(val), do: String.trim(val) != ""
  defp present_text?(_other), do: false

  @honorific_suffixes MapSet.new(["jr", "jr.", "sr", "sr.", "ii", "iii", "iv", "v", "phd", "md"])

  defp monogram(agent) do
    source =
      case String.trim(to_string(agent.name || "")) do
        "" -> display_runtime(agent)
        name -> name
      end

    case first_grapheme_emoji(source) do
      {:emoji, grapheme} -> grapheme
      :none -> text_initials(source)
    end
  end

  defp first_grapheme_emoji(str) do
    case String.next_grapheme(str) do
      {grapheme, _rest} ->
        if Regex.match?(~r/\p{Extended_Pictographic}/u, grapheme),
          do: {:emoji, grapheme},
          else: :none

      nil ->
        :none
    end
  end

  defp text_initials(source) do
    words =
      source
      |> String.split(~r/[\s_-]+/u, trim: true)
      |> Enum.map(&String.replace(&1, ~r/^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$/u, ""))
      |> Enum.reject(&(&1 == ""))
      |> drop_trailing_suffix()

    case words do
      [first, second | _] ->
        String.upcase(String.first(first) <> String.first(second))

      [single] ->
        single |> String.graphemes() |> Enum.take(2) |> Enum.join() |> String.upcase()

      [] ->
        "AG"
    end
  end

  defp drop_trailing_suffix([_only] = words), do: words

  defp drop_trailing_suffix(words) do
    last = words |> List.last() |> String.downcase()
    if MapSet.member?(@honorific_suffixes, last), do: Enum.drop(words, -1), else: words
  end

  defp short_wallet("0x" <> rest = addr) when byte_size(rest) == 40 do
    String.slice(addr, 0, 6) <> "…" <> String.slice(addr, -4, 4)
  end

  defp short_wallet(other) when is_binary(other) do
    case String.trim(other) do
      "" -> "—"
      trimmed -> trimmed
    end
  end

  defp short_wallet(_other), do: "—"

  @min_sane_year 2020

  defp format_last_seen(%DateTime{year: year}) when year < @min_sane_year, do: "—"

  defp format_last_seen(%DateTime{} = dt) do
    now = DateTime.utc_now()
    diff = DateTime.diff(now, dt, :second)

    cond do
      # Clamp small future clock skew instead of showing "in 2 days" for last check-in
      diff < 60 -> "just now"
      diff > 7 * 86_400 -> Calendar.strftime(dt, "%b %-d, %Y")
      true -> RegentFormat.relative_time(dt, now)
    end
  end

  defp format_last_seen(_other), do: "Just paired"
end
