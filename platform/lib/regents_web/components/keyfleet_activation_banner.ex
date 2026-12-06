defmodule RegentsWeb.Components.KeyfleetActivationBanner do
  @moduledoc """
  Shared inline activation strip and Agents-page schedule card for signed-in
  Keyfleet Key holders whose Keys have no paired agent, no active scheduled
  check-ins (or a paused schedule), or idle voting presence.

  Lives under `RegentsWeb.Components` so both `RegentsWeb.Account` (`/account`,
  `/account/agents`), `RegentsWeb` (`/app`), and `RegentsWeb.Keyfleet`
  (`/keyfleet/app`, own Key pages) can render it with clean Boundary direction.
  """
  use RegentsWeb, :html

  alias Regents.Keyfleet.{Activation, Fleets}
  alias Regents.Keyfleet.Fleets.Rules

  attr :id, :string, default: "keyfleet-activation-banner"
  attr :activation, :map, default: nil
  attr :class, :any, default: nil
  attr :presence_label, :string, default: "Mark present"

  def banner(%{activation: %{needs_attention?: true} = act} = assigns) do
    assigns =
      assign(assigns,
        act: act,
        fleet_count:
          Map.get_lazy(act, :fleets_count, fn -> length(Map.get(act, :fleets, [])) end),
        headline: headline(act),
        detail: detail(act),
        cta_label:
          if(act.state == :needs_presence, do: assigns.presence_label, else: cta_label(act))
      )

    ~H"""
    <aside
      id={@id}
      class={["kf-activate-banner", @class]}
      data-activation-state={@act.state}
      aria-labelledby={"#{@id}-title"}
    >
      <div class="kf-activate-banner__copy">
        <p class="kf-activate-banner__kicker">
          Keyfleet · {key_count(@act.keys_count)}
          <span :if={@fleet_count > 1}>across {@fleet_count} fleets</span>
          <span :if={@fleet_count == 1 && @act.primary_fleet_name}>in {@act.primary_fleet_name}</span>
        </p>
        <p id={"#{@id}-title"} class="kf-activate-banner__headline">{@headline}</p>
        <p class="kf-activate-banner__detail">{@detail}</p>
      </div>
      <div class="kf-activate-banner__actions">
        <a id={"#{@id}-cta"} href={@act.activate_path} class="rg-button rg-button--primary">
          <span class="rg-button__label">{@cta_label}</span>
        </a>
        <a
          :if={@act.primary_fleet_path}
          href={@act.primary_fleet_path}
          class="rg-button rg-button--quiet"
        >
          <span class="rg-button__label">Open fleet</span>
        </a>
      </div>
    </aside>
    """
  end

  def banner(assigns), do: ~H""

  attr :id, :string, required: true
  attr :agents, :list, required: true

  @doc "Schedule card rendered below the paired agents gallery on `/account/agents` for unscheduled or paused Keyfleet agents."
  def agents_schedule_card(%{agents: [_ | _]} = assigns) do
    fleet_id = primary_fleet_id(assigns.agents)
    transport = Activation.default_transport(assigns.agents)

    prompt =
      Activation.automation_prompt(transport,
        fleet_id: fleet_id,
        origin: RegentsWeb.Endpoint.url()
      )

    name_counts = Enum.frequencies_by(assigns.agents, & &1.name)

    fleets_by_id =
      assigns.agents
      |> Enum.map(& &1.fleet_id)
      |> Enum.uniq()
      |> Map.new(fn fid -> {fid, {Fleets.path(fid), Fleets.name(fid)}} end)

    assigns =
      assign(assigns,
        transport: transport,
        prompt: prompt,
        heading: schedule_heading(assigns.agents),
        words: schedule_words(assigns.agents),
        summary: schedule_summary(assigns.agents),
        name_counts: name_counts,
        fleets_by_id: fleets_by_id,
        activate_path: Activation.activate_path(:needs_automation, fleet_id)
      )

    ~H"""
    <section
      id={@id}
      class="rg-panel schedule-card schedule-card--agents"
      aria-labelledby={"#{@id}-title"}
    >
      <div class="rg-panel__body">
        <header class="schedule-card__head">
          <div class="schedule-card__head-copy">
            <div class="schedule-card__title-row">
              <h2 id={"#{@id}-title"}>{@heading}</h2>
              <span class="schedule-card__summary">{@summary}</span>
            </div>
            <p class="schedule-card__words">{@words}</p>
          </div>
          <div class="schedule-card__cta-row">
            <Regent.Primitives.copy_button id={"#{@id}-copy"} text={@prompt}>
              Copy {if @transport == :mcp, do: "MCP", else: "CLI"} prompt
            </Regent.Primitives.copy_button>
            <a href={@activate_path} class="schedule-card__guide">
              MCP / WebMCP / CLI setup →
            </a>
          </div>
        </header>
        <div class="schedule-card__foot">
          <ul class="schedule-card__agents">
            <li :for={agent <- @agents} data-wallet={agent.wallet} data-fleet={agent.fleet_id}>
              <span class="schedule-card__agent-id">
                <strong class="schedule-card__name"><bdi>{agent.name}</bdi></strong>
                <span
                  :if={Map.get(@name_counts, agent.name, 0) > 1 and is_binary(agent.wallet)}
                  class="schedule-card__wallet"
                >
                  {RegentFormat.short_address(agent.wallet)}
                </span>
              </span>
              <.link class="schedule-card__fleet" href={elem(@fleets_by_id[agent.fleet_id], 0)}>
                {elem(@fleets_by_id[agent.fleet_id], 1)}
              </.link>
              <span class="check-in-status" data-light={agent.light}>{agent.status}</span>
            </li>
          </ul>
        </div>
      </div>
    </section>
    """
  end

  def agents_schedule_card(assigns), do: ~H""

  attr :id, :string, required: true
  attr :activation, :map, required: true
  attr :has_agents, :boolean, default: false

  @doc "Visible schedule section rendered below the paired agents gallery when no agents are paused or unscheduled."
  def agents_schedule_overview(assigns) do
    fleet_rows =
      for fleet <- Map.get(assigns.activation, :fleets, []),
          agent <- Map.get(fleet, :agents, []) do
        %{
          fleet_id: fleet.fleet_id,
          fleet_name: fleet.fleet_name,
          fleet_path: fleet.fleet_path,
          wallet: agent.wallet,
          name: agent.name,
          status: format_overview_status(agent),
          light: agent.light
        }
      end

    assigns = assign(assigns, :fleet_rows, fleet_rows)

    ~H"""
    <section
      id={@id}
      class="rg-panel schedule-card schedule-card--agents schedule-card--calm"
      aria-labelledby={"#{@id}-title"}
    >
      <div class="rg-panel__body">
        <header class="schedule-card__head">
          <div class="schedule-card__head-copy">
            <h2 id={"#{@id}-title"}>Schedule</h2>
            <p :if={@fleet_rows != []} class="schedule-card__words">
              Automated check-ins are active for your Keyfleet fleets.
            </p>
            <p :if={@fleet_rows == [] and @has_agents} class="schedule-card__words">
              No recurring Keyfleet check-ins configured yet. Scheduled check-ins appear here once your agents check in on a Keyfleet fleet.
            </p>
            <p :if={@fleet_rows == [] and not @has_agents} class="schedule-card__words">
              Pair an agent above to schedule recurring check-ins across Keyfleet and Regents.
            </p>
          </div>
          <div class="schedule-card__cta-row">
            <a
              :if={@fleet_rows != []}
              href={@activation.activate_path || "/keyfleet/activate"}
              class="schedule-card__guide"
            >
              Manage check-in setup →
            </a>
            <a :if={@fleet_rows == []} href="/keyfleet/agents" class="schedule-card__guide">
              Scheduling guide →
            </a>
            <a
              :if={@fleet_rows == [] and @has_agents}
              href="/keyfleet/app"
              class="schedule-card__guide"
            >
              Explore Keyfleet →
            </a>
          </div>
        </header>

        <div :if={@fleet_rows != []} class="schedule-card__foot">
          <ul class="schedule-card__agents">
            <li :for={row <- @fleet_rows} data-wallet={row.wallet} data-fleet={row.fleet_id}>
              <span class="schedule-card__agent-id">
                <strong class="schedule-card__name"><bdi>{row.name}</bdi></strong>
              </span>
              <.link class="schedule-card__fleet" href={row.fleet_path}>{row.fleet_name}</.link>
              <span class="check-in-status" data-light={row.light}>{row.status}</span>
            </li>
          </ul>
        </div>
      </div>
    </section>
    """
  end

  defp schedule_summary(agents) do
    paused = Enum.count(agents, &(Map.get(&1, :paused?) == true))
    unscheduled = length(agents) - paused

    [
      if(paused > 0, do: "#{paused} paused"),
      if(unscheduled > 0, do: "#{unscheduled} unscheduled")
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.join(" · ")
  end

  defp primary_fleet_id([%{fleet_id: fleet_id} | _]), do: fleet_id
  defp primary_fleet_id(_other), do: "fleet_tech_classic"

  @doc "Names the exact population of paused and unscheduled agents so heading and preview always agree."
  def schedule_heading(agents) do
    unique = Enum.uniq_by(agents, & &1.wallet)
    {paused, unscheduled} = Enum.split_with(unique, &(Map.get(&1, :paused?) == true))
    p = length(paused)
    u = length(unscheduled)

    cond do
      p > 0 and u > 0 ->
        "#{paused_label(p)} · #{u} unscheduled"

      p > 0 ->
        paused_label(p)

      u == 1 ->
        "Schedule needed for 1 agent"

      u > 1 ->
        "Schedule needed for #{u} agents"

      true ->
        "Schedule"
    end
  end

  defp paused_label(1), do: "Schedule paused for 1 agent"
  defp paused_label(count), do: "Schedules paused for #{count} agents"

  @doc "Describes the agents needing a schedule on account and fleet pages."
  def schedule_words(agents) do
    if Enum.any?(agents, &(Map.get(&1, :paused?) == true)),
      do: "Use the prompt below to restart paused check-ins or set up a schedule.",
      else: "Use the prompt below to schedule recurring check-ins."
  end

  defp headline(%{state: :needs_agent, idle_keys_count: idle}) when idle > 0,
    do: "#{key_count(idle)} idle with no agent paired."

  defp headline(%{state: :needs_agent}), do: "No agent paired for your Keys yet."

  defp headline(%{state: :needs_automation, paused_agents_count: paused}) when paused > 0,
    do: "Automated Keyfleet check-ins paused."

  defp headline(%{state: :needs_automation}),
    do: "Automated Keyfleet check-ins not scheduled yet."

  defp headline(%{state: :needs_presence, idle_keys_count: idle}),
    do: "#{key_count(idle)} idle — not counting in proposals."

  defp detail(%{state: :needs_agent}),
    do: "Pair an agent and schedule recurring check-ins via MCP, CLI, or WebMCP."

  defp detail(%{state: :needs_automation, paused_agents_count: paused}) when paused > 0,
    do: "Restart your agent's recurring MCP, CLI, or WebMCP check-ins and wake idle Keys."

  defp detail(%{state: :needs_automation}),
    do:
      "Copy a ready-to-paste schedule prompt for MCP, CLI, or WebMCP so your agent checks in automatically."

  defp detail(%{state: :needs_presence, paused_agents_count: paused}) when paused > 0,
    do: "Some check-ins are running and others are paused. Mark idle Keys present in their fleet."

  defp detail(%{state: :needs_presence}),
    do: "At least one check-in schedule is active. Mark idle Keys present in their fleet."

  defp cta_label(%{state: :needs_agent}), do: "Pair & automate"

  defp cta_label(%{state: :needs_automation, paused_agents_count: paused}) when paused > 0,
    do: "Resume check-ins"

  defp cta_label(%{state: :needs_automation}), do: "Schedule check-ins"

  defp key_count(1), do: "1 Key"
  defp key_count(n), do: "#{Rules.grouped(n)} Keys"

  defp format_overview_status(%{scheduled?: true, schedule_minutes: minutes})
       when is_integer(minutes) and minutes > 0 do
    cond do
      minutes == 1440 -> "Daily"
      rem(minutes, 1440) == 0 -> "Every #{div(minutes, 1440)}d"
      rem(minutes, 60) == 0 -> "Every #{div(minutes, 60)}h"
      true -> "Every #{minutes}m"
    end
  end

  defp format_overview_status(agent), do: agent.status_label
end
