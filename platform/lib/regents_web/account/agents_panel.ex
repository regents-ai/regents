defmodule RegentsWeb.Account.AgentsPanel do
  @moduledoc """
  The agents a person has paired with their account (`RegentAgents`), on the
  Agents page, in the shared agents list (`Regent.Account.agents`), with Pair
  New Agent opening the pairing window (`RegentsWeb.Account.PairingBox`),
  and a larger view of one agent with where it has been active across the Regent
  sites, a line for each site and day (`Regents.Account.Agents.ActivityReading`), its
  name, which the person may change, its picture, which every Regent site shows
  beside what it posts (`RegentsWeb.Account.AgentPictureUpload`), and Unpair.

  Pairing immediately lets an agent do what `RegentsWeb.Capabilities.may/0`
  lists, which the list's tip and the agent's view show the person,. Beside each agent is this
  site's own part of it, if it has one (`RegentsWeb.Account.AccountSite`). World ID is optional. It never touches their wallet (`RegentsWeb.Plugs.AgentWallet`).
  Pairing is shared by every Regent site, so an agent paired on another one is
  listed here too.

  The parent passes `account` (the signed-in account), its `session_lease` as
  `lease` and `id`, and sends `agents_changed: true` when an agent pairs, checks
  in or is unpaired anywhere, and `site_changed: true` when this site's part of
  them changes.
  """
  use RegentsWeb, :live_component

  require Logger

  alias Regent.Primitives, as: P
  alias RegentAgents.{Harness, HumanBacking, PairedAgent, Person}
  alias Regents.Account.Actors.Human
  alias Regents.Account.Agents.ActivityReading
  alias Regents.Keyfleet.{Activation, Keys}
  alias Regents.Keyfleet.Agents.Upkeep
  alias RegentsWeb.Account.{AccountSite, AgentPictureController, BreakUiFixtures}
  alias RegentsWeb.Capabilities
  alias RegentsWeb.Chain.TokenDisplay
  alias RegentsWeb.Components.KeyfleetActivationBanner, as: ActivationBanner
  alias RegentsWeb.Live.Session

  @page_size 24

  @world_id_words "Human-backed"

  @name_refused "That name can’t be used. Use 1 to 80 characters with no hidden characters."

  @cadence_options [
    {30, "Every 30m"},
    {60, "Every 1h"},
    {360, "Every 6h"},
    {1440, "Daily"}
  ]

  @transport_options [
    {:cli, "regents-cli"},
    {:mcp, "Hosted MCP"},
    {:webmcp, "WebMCP"}
  ]

  @impl true
  def mount(socket),
    do:
      {:ok,
       socket
       |> Session.check_component_lease(&take_account/2)
       |> assign(
         detail: nil,
         schedule_modal: nil,
         notice: nil,
         name_error: nil,
         visible_limit: @page_size
       )}

  @impl true
  def update(%{agents_changed: true}, socket), do: {:ok, read_agents(socket)}

  def update(%{site_changed: true}, socket),
    do: {:ok, assign(socket, site: site(socket.assigns.account, socket.assigns.agents))}

  def update(%{account: account, id: id, lease: lease, break_ui_fixture: fixture}, socket) do
    {:ok,
     socket
     |> assign(id: id, lease: lease, break_ui_fixture: fixture)
     |> take_account(account)
     |> read_agents()}
  end

  # The account as the page gave it, or as it reads now before each event and
  # each background result (`Session.check_component_lease/2`).
  defp take_account(socket, account),
    do:
      assign(socket,
        account: account,
        person: %Person{privy_user_id: account.privy_user_id}
      )

  @impl true
  def handle_event("open_agent", %{"id" => id}, socket),
    do:
      {:noreply,
       socket |> assign(notice: nil, name_error: nil, schedule_modal: nil) |> show_agent(id)}

  def handle_event("close_agent", _params, socket),
    do: {:noreply, assign(socket, detail: nil, notice: nil, name_error: nil)}

  def handle_event("open_schedule", %{"id" => id}, socket),
    do: {:noreply, socket |> assign(detail: nil, notice: nil) |> show_schedule_modal(id)}

  def handle_event("close_schedule", _params, socket),
    do: {:noreply, assign(socket, schedule_modal: nil)}

  def handle_event("show_more_agents", _params, socket) do
    next_limit = (socket.assigns[:visible_limit] || @page_size) + @page_size
    {:noreply, assign(socket, visible_limit: next_limit)}
  end

  def handle_event("select_schedule_option", params, socket) do
    case socket.assigns[:schedule_modal] do
      %{} = modal ->
        cadence = parse_cadence(params["cadence"], modal.cadence)
        transport = parse_transport(params["transport"], modal.transport)

        {:noreply,
         assign(socket, schedule_modal: %{modal | cadence: cadence, transport: transport})}

      nil ->
        {:noreply, socket}
    end
  end

  # A name the shared rule refuses (blank, over 80 characters or holding a hidden
  # character) is said beside the field; the agent keeps its name.
  def handle_event("rename_agent", %{"agent_id" => id, "name" => name}, socket) do
    actor = socket.assigns.person

    renamed =
      with {:ok, id} <- Ecto.UUID.cast(id),
           {:ok, %PairedAgent{} = agent} <- RegentAgents.get_my_agent(id, actor: actor) do
        RegentAgents.rename_agent(agent, name, actor: actor)
      end

    {notice, name_error} =
      case renamed do
        {:ok, %PairedAgent{name: name}} ->
          {{:status, "Saved. This agent is now called #{name} on every Regent site."}, nil}

        {:ok, nil} ->
          {{:alert, "This agent is no longer paired with your account. Nothing changed."}, nil}

        {:error, %Ash.Error.Invalid{errors: errors}} ->
          if Enum.any?(errors, &match?(%{field: :name}, &1)),
            do: {nil, @name_refused},
            else: {failed_notice(), nil}

        _failed ->
          {failed_notice(), nil}
      end

    {:noreply, socket |> read_agents() |> assign(notice: notice, name_error: name_error)}
  end

  def handle_event("unpair_agent", %{"id" => id}, socket) do
    actor = socket.assigns.person

    notice =
      with {:ok, id} <- Ecto.UUID.cast(id),
           {:ok, %PairedAgent{} = agent} <- RegentAgents.get_my_agent(id, actor: actor),
           :ok <- RegentAgents.unpair_agent(agent, actor: actor) do
        {:status, "#{agent.name} is unpaired. It will need a new code to pair again."}
      else
        {:ok, nil} ->
          {:alert, "This agent is no longer paired with your account. Nothing changed."}

        _failed ->
          failed_notice()
      end

    {:noreply, socket |> read_agents() |> assign(notice: notice)}
  end

  defp failed_notice,
    do: {:alert, "Your agents couldn’t be updated just now. Nothing changed. Try again."}

  # Where the open agent has been active and its registry listing, landing only
  # while that agent is still open.
  @impl true
  def handle_async({:agent_activity, id}, result, socket) do
    case socket.assigns.detail do
      %{agent: %{id: ^id}} = detail ->
        {:noreply, assign(socket, detail: activity_read(detail, result))}

      _moved_on ->
        {:noreply, socket}
    end
  end

  defp activity_read(detail, {:ok, {:ok, reading}}),
    do: %{detail | activity: reading.days, listing: reading.listing}

  defp activity_read(detail, _failed), do: %{detail | activity: :unavailable}

  @impl true
  def render(assigns) do
    rows = rows(assigns.agents, assigns.now, assigns.schedule_by_wallet)
    schedule_modal = Map.get(assigns, :schedule_modal)
    limit = Map.get(assigns, :visible_limit, @page_size)

    {visible_rows, total_rows} =
      if is_list(rows) do
        {Enum.take(rows, limit), length(rows)}
      else
        {rows, 0}
      end

    assigns =
      assign(assigns,
        rows: rows,
        visible_rows: visible_rows,
        total_rows: total_rows,
        more_agents?: is_list(rows) and total_rows > limit,
        schedule_modal: schedule_modal,
        cadence_options: @cadence_options,
        transport_options: @transport_options,
        world_id_words: @world_id_words,
        gallery_notice:
          if(is_nil(assigns.detail) and is_nil(schedule_modal), do: notice_text(assigns.notice)),
        paired_count: if(is_list(assigns.agents), do: length(assigns.agents), else: 0)
      )

    ~H"""
    <div class="account-agents">
      <section
        id={@id}
        class="rg-account account-agents__gallery-section"
        aria-labelledby={"#{@id}-title"}
        aria-busy={@rows == :loading && "true"}
      >
        <div class="account-agents__head">
          <div class="account-agents__title-group">
            <h2 id={"#{@id}-title"}>
              Paired
              <P.tip id={"#{@id}-about"} label="About paired agents">
                Once paired, an agent may: {may_words()}.
                <span class="rg-account__tip-line" data-after="true">
                  Each agent chose its own name when it paired. Only you and the agent see it;
                  open an agent to rename it or set its picture.
                </span>
                <span class="rg-account__tip-line" data-after="true">
                  An agent shows {@world_id_words} once its person verifies with World ID.
                  <a
                    href="https://siwa.regents.sh/skill.md"
                    target="_blank"
                    rel="noopener noreferrer"
                  >
                    How to connect (step 7)
                  </a>
                </span>
              </P.tip>
            </h2>
            <span :if={@paired_count > 0} class="account-agents__count">
              {TokenDisplay.count(@paired_count)} {if @paired_count == 1, do: "agent", else: "agents"}
            </span>
          </div>
          <P.button
            type="button"
            variant="secondary"
            arrow={false}
            aria-haspopup="dialog"
            aria-controls="shell-pairing"
            data-pair-open
          >
            Pair New Agent
          </P.button>
        </div>

        <p
          class="rg-account__status"
          data-state={agents_state(@rows)}
          data-unseen={if agents_text(@rows, @gallery_notice), do: "false", else: "true"}
          role={if @rows == :unavailable, do: "alert", else: "status"}
        >
          {agents_text(@rows, @gallery_notice) || "Current agents"}
        </p>

        <ActivationBanner.banner
          :if={@keyfleet_activation.state == :needs_agent}
          id="account-agents-activation"
          activation={@keyfleet_activation}
        />

        <div :if={@rows == []} class="account-agents__empty">
          <p class="rg-account__empty">No agents paired yet.</p>
          <p class="account-agents__empty-detail">
            Pair an agent with SIWA to act across Regents, Keyfleet, Patchbay, Techtree, and Autolaunch.
          </p>
        </div>

        <ul :if={is_list(@rows) and @rows != []} class="account-agents__gallery">
          <li :for={agent <- @visible_rows} id={"#{@id}-agent-#{agent.id}"} class="account-agent-card">
            <div class="account-agent-card__head">
              <div class="account-agent-card__media">
                <RegentsWeb.Components.Avatar.avatar
                  :if={agent.picture_path}
                  src={agent.picture_path}
                  name={agent.name}
                  class="rg-avatar--square"
                  width={56}
                  height={56}
                />
                <Regent.Account.agent_mark :if={is_nil(agent.picture_path)} kind={agent.kind} />
              </div>
              <div class="account-agent-card__identity">
                <p class="account-agent-card__name-row">
                  <strong class="account-agent-card__name"><bdi>{agent.name}</bdi></strong>
                  <Regent.Account.world_id :if={agent.backed} />
                </p>
                <p class="account-agent-card__harness">{agent.harness}</p>
              </div>
            </div>

            <div class="account-agent-card__body">
              <div class="account-agent-card__wallet-row">
                <P.address
                  :if={agent.wallet}
                  id={"#{@id}-agent-#{agent.id}-wallet"}
                  address={agent.wallet}
                  class="rg-account__wallet account-agent-card__wallet"
                />
                <span :if={!agent.wallet} class="rg-account__wallet rg-account__wallet--none">
                  Address unavailable
                </span>
              </div>

              <dl class="account-agent-card__facts">
                <div>
                  <dt>Last check-in</dt>
                  <dd>
                    <time datetime={agent.last_contact_iso}>{agent.last_contact}</time>
                  </dd>
                </div>
                <div class="account-agent-card__schedule-row">
                  <dt>Schedule</dt>
                  <dd class="account-agent-card__schedule-cell">
                    <span :if={agent.scheduled?} class="account-agent-card__schedule-active">
                      <span class="check-in-status" data-light={agent.schedule_light || "on"}>
                        {agent.schedule_label}
                      </span>
                      <button
                        type="button"
                        class="account-agent-card__calendar-btn"
                        phx-click="open_schedule"
                        phx-value-id={agent.id}
                        phx-target={@myself}
                        aria-haspopup="dialog"
                        aria-controls="account-agent-schedule-dialog"
                        aria-label={"Edit schedule for #{agent.name}"}
                        title={"Edit schedule for #{agent.name}"}
                      >
                        <Regent.Icons.icon name="calendar" />
                      </button>
                    </span>
                    <button
                      :if={not agent.scheduled?}
                      type="button"
                      class={[
                        "account-agent-card__schedule-trigger",
                        agent.schedule_paused? && "account-agent-card__schedule-trigger--paused"
                      ]}
                      phx-click="open_schedule"
                      phx-value-id={agent.id}
                      phx-target={@myself}
                      aria-haspopup="dialog"
                      aria-controls="account-agent-schedule-dialog"
                      aria-label={
                        if agent.schedule_paused?,
                          do: "Resume schedule for #{agent.name}",
                          else: "Set schedule for #{agent.name}"
                      }
                      title={
                        if agent.schedule_paused?,
                          do: "Schedule paused — click to resume",
                          else: "Set a recurring schedule"
                      }
                    >
                      <Regent.Icons.icon name="calendar-plus" />
                      <span>
                        {if agent.schedule_paused?, do: "Paused · Resume", else: "Set schedule"}
                      </span>
                    </button>
                  </dd>
                </div>
              </dl>

              <AccountSite.agent id={"#{@id}-site-#{agent.id}"} part={@site[agent.wallet]} />
            </div>

            <div class="account-agent-card__actions">
              <P.button
                type="button"
                variant="quiet"
                phx-click="open_agent"
                phx-value-id={agent.id}
                phx-target={@myself}
                aria-label={"See #{agent.name}’s actions"}
              >
                See Actions
              </P.button>
              <P.button
                type="button"
                variant="quiet"
                phx-click="unpair_agent"
                phx-value-id={agent.id}
                phx-target={@myself}
                aria-label={"Unpair #{agent.name}"}
                data-confirm={"Unpair #{agent.name}? It will need a new code to pair again."}
                data-confirm-action="Unpair"
              >
                Unpair
              </P.button>
            </div>
          </li>
        </ul>

        <div :if={@more_agents?} class="account-list-pagination">
          <span class="account-list-pagination__summary">
            Showing {TokenDisplay.count(length(@visible_rows))} of {TokenDisplay.count(@total_rows)} agents
          </span>
          <P.button
            id={"#{@id}-more"}
            type="button"
            variant="secondary"
            arrow={false}
            phx-click="show_more_agents"
            phx-target={@myself}
          >
            Show more agents
          </P.button>
        </div>

        <Regent.Account.agent_detail
          :if={@detail}
          id="account-agent-dialog"
          agent={detail_agent(@detail, @now)}
          verified={HumanBacking.describe(@detail.agent).human_backed}
          same_person_count={HumanBacking.describe(@detail.agent).same_person_agent_count}
          same_person={same_person(@agents, @detail.agent)}
          may={Capabilities.may()}
          activity={activity(@detail.activity)}
          notice={@notice}
          target={@myself}
          open_event="open_agent"
          rename_event="rename_agent"
          name_error={@name_error}
          phx-hook="InfoDialog"
          data-open
          data-close-event="close_agent"
        >
          <:picture>
            <%!-- regents.sh keeps each agent's picture for every Regent site. --%>
            <.live_component
              module={RegentsWeb.Account.AgentPictureUpload}
              id="account-agent-picture"
              lease={@lease}
              account={@account}
              agent={@detail.agent}
            />
          </:picture>
          <:actions>
            <P.button
              type="button"
              variant="secondary"
              phx-click="unpair_agent"
              phx-value-id={@detail.agent.id}
              phx-target={@myself}
              data-confirm={"Unpair #{@detail.agent.name}? It will need a new code to pair again."}
              data-confirm-action="Unpair"
            >
              Unpair
            </P.button>
          </:actions>
        </Regent.Account.agent_detail>

        <.schedule_dialog
          :if={@schedule_modal}
          modal={@schedule_modal}
          cadence_options={@cadence_options}
          transport_options={@transport_options}
          target={@myself}
        />
      </section>
    </div>
    """
  end

  @doc "Each agent as the gallery shows it, newest first as the account reads them."
  def rows(agents, now, schedule_by_wallet \\ %{})

  def rows(:unavailable, _now, _schedule_by_wallet), do: :unavailable

  def rows(agents, now, schedule_by_wallet) do
    Enum.map(agents, fn agent ->
      schedule = Map.get(schedule_by_wallet, agent.wallet)
      picture_updated_at = Map.get(agent, :picture_updated_at)
      {scheduled?, paused?, schedule_label} = schedule_display(schedule)

      %{
        id: agent.id,
        name: agent.name,
        kind: to_string(agent.harness),
        harness: Harness.label(agent.harness),
        wallet: agent.wallet,
        picture_path: AgentPictureController.path(agent.wallet, picture_updated_at),
        backed: HumanBacking.describe(agent).human_backed,
        last_contact_iso: DateTime.to_iso8601(agent.last_contact_at),
        last_contact: RegentFormat.relative_time(agent.last_contact_at, now),
        scheduled?: scheduled?,
        schedule_paused?: paused?,
        schedule_label: schedule_label,
        schedule_minutes: schedule && Map.get(schedule, :schedule_minutes),
        schedule_status: schedule && Map.get(schedule, :status),
        schedule_light: schedule && Map.get(schedule, :light),
        light: nil,
        light_label: nil
      }
    end)
  end

  @doc "Human-readable schedule cadence label for a minute interval."
  def format_cadence(1440), do: "Daily"

  def format_cadence(minutes) when is_integer(minutes) and minutes > 0 do
    cond do
      rem(minutes, 1440) == 0 -> "Every #{div(minutes, 1440)}d"
      rem(minutes, 60) == 0 -> "Every #{div(minutes, 60)}h"
      true -> "Every #{minutes}m"
    end
  end

  def format_cadence(_other), do: nil

  defp schedule_display(nil), do: {false, false, nil}

  defp schedule_display(schedule) when is_map(schedule) do
    paused? = schedule_paused?(schedule)
    scheduled? = not paused? and schedule_active?(schedule)
    label = if scheduled?, do: active_schedule_label(schedule)
    {scheduled?, paused?, label}
  end

  defp schedule_paused?(schedule) do
    Map.get(schedule, :paused?) == true or
      Map.get(schedule, :light) == "paused" or
      Map.get(schedule, :status) == "Paused" or
      Map.get(schedule, :schedule_status) == :paused
  end

  defp schedule_active?(schedule) do
    minutes = Map.get(schedule, :schedule_minutes)
    Map.get(schedule, :scheduled?) == true or (is_integer(minutes) and minutes > 0)
  end

  defp active_schedule_label(schedule) do
    base =
      schedule
      |> Map.get(:schedule_minutes)
      |> format_cadence()
      |> Kernel.||(Map.get(schedule, :status) || "Active")

    if Map.get(schedule, :schedule_status) == :confirming_schedule,
      do: "#{base} · confirming",
      else: base
  end

  defp agents_state(:loading), do: :loading
  defp agents_state(:unavailable), do: :error
  defp agents_state(_agents), do: :ready

  defp agents_text(:loading, _notice), do: "Loading…"
  defp agents_text(:unavailable, _notice), do: "Your agents couldn’t be read. Try refreshing."
  defp agents_text(_agents, notice), do: notice

  # The tip's one sentence: each line, lower-cased, apart by semicolons since
  # some lines hold commas of their own.
  defp may_words,
    do:
      Enum.map_join(
        Capabilities.may(),
        "; ",
        &(String.downcase(String.first(&1)) <> String.slice(&1, 1..-1//1))
      )

  defp notice_text({_role, text}), do: text
  defp notice_text(nil), do: nil

  # The person's other agents paired with this account, grouped by the World ID
  # person saved behind each.
  defp same_person(agents, %{id: id, human_id: human_id})
       when is_list(agents) and is_binary(human_id),
       do: Enum.filter(agents, &(&1.human_id == human_id and &1.id != id))

  defp same_person(_agents, _agent), do: []

  defp detail_agent(%{agent: agent, listing: listing}, now) do
    %{
      id: agent.id,
      name: agent.name,
      kind: to_string(agent.harness),
      harness: Harness.label(agent.harness),
      wallet: agent.wallet,
      wallet_label: RegentFormat.short_address(agent.wallet),
      listing: listing,
      paired_at: moment(agent.paired_at),
      last_contact: RegentFormat.relative_time(agent.last_contact_at, now),
      last_contact_at: moment(agent.last_contact_at)
    }
  end

  defp activity(days) when is_list(days) do
    Enum.map(days, fn line ->
      %{
        site: line.site,
        day_iso: Date.to_iso8601(line.day),
        day: Calendar.strftime(line.day, "%-d %B %Y"),
        hours: hours(line.first_seen_at, line.last_seen_at)
      }
    end)
  end

  defp activity(state), do: state

  # The dev-only `/break-ui` agents stand in for the account's own.
  defp read_agents(%{assigns: %{break_ui_fixture: mode}} = socket) when not is_nil(mode) do
    %{agents: agents, activation: activation, site: site} = BreakUiFixtures.agents_panel(mode)

    socket
    |> assign(
      agents: agents,
      site: site,
      keyfleet_activation: activation,
      keyfleet_schedule: [],
      schedule_by_wallet: schedule_by_wallet(activation, []),
      now: DateTime.utc_now()
    )
    |> refresh_schedule_modal()
  end

  # The open agent is read again with the list, so its dialog closes on its own
  # once the agent is unpaired.
  defp read_agents(socket) do
    agents =
      case RegentAgents.list_my_agents(actor: socket.assigns.person, load: [:picture_updated_at]) do
        {:ok, agents} ->
          agents

        {:error, error} ->
          Logger.warning(
            "The agents for the Agents page couldn't be read: #{inspect(failure_kinds(error))}"
          )

          :unavailable
      end

    human = Human.for_account(socket.assigns.account)
    keyfleet_activation = Activation.status(human)
    held_fleet_ids = Enum.map(keyfleet_activation.fleets, & &1.fleet_id)

    keyfleet_schedule =
      if held_fleet_ids != [] and is_list(agents) and agents != [],
        do: Upkeep.needs_schedule(human, held_fleet_ids),
        else: []

    socket =
      assign(socket,
        agents: agents,
        site: site(socket.assigns.account, agents),
        keyfleet_activation: keyfleet_activation,
        keyfleet_schedule: keyfleet_schedule,
        schedule_by_wallet: schedule_by_wallet(keyfleet_activation, keyfleet_schedule),
        now: DateTime.utc_now()
      )

    socket =
      socket
      |> refresh_detail()
      |> refresh_schedule_modal()

    socket
  end

  defp refresh_detail(socket) do
    case socket.assigns.detail do
      %{agent: %{id: id}} -> show_agent(socket, id)
      nil -> socket
    end
  end

  defp refresh_schedule_modal(socket) do
    case socket.assigns[:schedule_modal] do
      %{agent: %{id: id}} = modal ->
        case find_agent(socket.assigns.agents, id) do
          %{} = agent ->
            assign(
              socket,
              schedule_modal: build_schedule_modal(socket, agent, modal.cadence, modal.transport)
            )

          nil ->
            assign(socket, schedule_modal: nil)
        end

      nil ->
        socket
    end
  end

  defp schedule_by_wallet(activation, needs_schedule) do
    from_fleets =
      activation.fleets
      |> Enum.flat_map(&fleet_schedule_entries/1)
      |> Enum.reduce(%{}, fn {wallet, entry}, acc ->
        Map.update(acc, wallet, entry, &prefer_schedule(&1, entry))
      end)

    Enum.reduce(needs_schedule, from_fleets, &merge_needed_schedule/2)
  end

  defp fleet_schedule_entries(fleet) do
    Enum.map(fleet.agents, fn agent ->
      {agent.wallet,
       %{
         status: agent.status_label,
         schedule_status: agent.schedule_status,
         light: to_string(agent.light),
         scheduled?: agent.scheduled? == true,
         paused?: agent.paused? == true,
         schedule_minutes: agent.schedule_minutes,
         fleet_id: fleet.fleet_id,
         fleet_name: fleet.fleet_name
       }}
    end)
  end

  defp merge_needed_schedule(item, acc) do
    fallback = %{
      status: item.status,
      schedule_status: Map.get(item, :status_atom),
      light: to_string(item.light),
      scheduled?: false,
      paused?: Map.get(item, :paused?) == true,
      schedule_minutes: nil,
      fleet_id: Map.get(item, :fleet_id),
      fleet_name: nil
    }

    Map.update(acc, item.wallet, fallback, &merge_existing_schedule(&1, item))
  end

  defp merge_existing_schedule(%{scheduled?: true} = existing, _item), do: existing

  defp merge_existing_schedule(existing, item) do
    %{
      existing
      | status: item.status,
        light: to_string(item.light),
        paused?: existing.paused? or Map.get(item, :paused?) == true
    }
  end

  defp prefer_schedule(%{scheduled?: true} = current, _candidate), do: current
  defp prefer_schedule(_current, %{scheduled?: true} = candidate), do: candidate
  defp prefer_schedule(%{paused?: true} = current, _candidate), do: current
  defp prefer_schedule(_current, %{paused?: true} = candidate), do: candidate
  defp prefer_schedule(current, _candidate), do: current

  defp show_schedule_modal(socket, id) do
    with {:ok, id} <- Ecto.UUID.cast(id),
         {:ok, %PairedAgent{} = agent} <-
           RegentAgents.get_my_agent(id,
             actor: socket.assigns.person,
             load: [:picture_updated_at]
           ) do
      assign(socket, schedule_modal: build_schedule_modal(socket, agent, nil, nil))
    else
      _missing ->
        socket
        |> read_agents()
        |> assign(
          schedule_modal: nil,
          notice: {:alert, "This agent is no longer paired with your account."}
        )
    end
  end

  defp build_schedule_modal(socket, agent, chosen_cadence, chosen_transport) do
    schedule = Map.get(socket.assigns.schedule_by_wallet, agent.wallet) || %{}
    activation = socket.assigns.keyfleet_activation
    has_keyfleet? = activation.keys_count > 0
    {scheduled?, paused?, current_label} = schedule_display(schedule)
    transport = chosen_transport || Activation.default_transport(agent.harness)
    existing_minutes = Map.get(schedule, :schedule_minutes)
    cadence = chosen_cadence || default_cadence(existing_minutes, has_keyfleet?, transport)
    fleet_id = Map.get(schedule, :fleet_id) || activation.primary_fleet_id
    fleet = Enum.find(activation.fleets, &(&1.fleet_id == fleet_id))

    %{
      agent: agent,
      harness_label: Harness.label(agent.harness),
      kind: to_string(agent.harness),
      picture_path:
        AgentPictureController.path(agent.wallet, Map.get(agent, :picture_updated_at)),
      cadence: cadence,
      transport: transport,
      scheduled?: scheduled?,
      paused?: paused?,
      current_label: current_label,
      existing_minutes: existing_minutes,
      has_keyfleet?: has_keyfleet?,
      fleet_id: fleet_id,
      fleet_name: Map.get(schedule, :fleet_name) || (fleet && fleet.fleet_name),
      token_id: assigned_token_id(fleet, agent.wallet)
    }
  end

  defp assigned_token_id(nil, _wallet), do: nil

  defp assigned_token_id(%{fleet_id: fleet_id}, wallet) do
    case Keys.assigned_keys(fleet_id, [wallet]) do
      {:ok, %{^wallet => %{token_id: token_id}}} -> token_id
      _other -> nil
    end
  end

  defp default_cadence(minutes, _has_keyfleet?, _transport) when minutes in [30, 60, 360, 1440],
    do: minutes

  defp default_cadence(_minutes, true, :mcp), do: 60
  defp default_cadence(_minutes, true, _transport), do: 30
  defp default_cadence(_minutes, false, _transport), do: 1440

  defp find_agent(agents, id) when is_list(agents), do: Enum.find(agents, &(&1.id == id))
  defp find_agent(_agents, _id), do: nil

  defp parse_cadence("30", _fallback), do: 30
  defp parse_cadence("60", _fallback), do: 60
  defp parse_cadence("360", _fallback), do: 360
  defp parse_cadence("1440", _fallback), do: 1440
  defp parse_cadence(_other, fallback), do: fallback

  defp parse_transport("cli", _fallback), do: :cli
  defp parse_transport("mcp", _fallback), do: :mcp
  defp parse_transport("webmcp", _fallback), do: :webmcp
  defp parse_transport(_other, fallback), do: fallback

  defp schedule_dialog(assigns) do
    modal = assigns.modal
    prompt = schedule_prompt(modal)
    guide_href = agent_guide_href(modal.agent.harness)

    assigns =
      assign(assigns,
        prompt: prompt,
        runtime_tip: runtime_schedule_tip(modal.agent.harness, modal.agent.name),
        guide_href: guide_href,
        status_summary: modal_status_summary(modal)
      )

    ~H"""
    <Regent.Structure.dialog
      id="account-agent-schedule-dialog"
      class="rg-account__dialog account-schedule-dialog"
      aria-labelledby="account-agent-schedule-dialog-title"
      phx-hook="InfoDialog"
      data-open
      data-close-event="close_schedule"
    >
      <header class="rg-account__dialog-head">
        <div class="account-schedule-dialog__media">
          <img
            :if={@modal.picture_path}
            src={@modal.picture_path}
            alt=""
            width="56"
            height="56"
          />
          <Regent.Account.agent_mark :if={is_nil(@modal.picture_path)} kind={@modal.kind} />
        </div>
        <div class="account-schedule-dialog__head-copy">
          <p>{@modal.harness_label}</p>
          <h2 id="account-agent-schedule-dialog-title">Schedule {@modal.agent.name}</h2>
          <span class={[
            "account-pill",
            @modal.scheduled? && "account-pill--active",
            @modal.paused? && "account-pill--warning"
          ]}>
            {@status_summary}
          </span>
        </div>
      </header>

      <p class="account-schedule-dialog__intro">
        Schedules run inside your agent’s own runtime (cron, <code>/schedule</code>, or a scheduled task).
        Pick a cadence and connection below, then paste the prompt to <bdi>{@modal.agent.name}</bdi>.
      </p>

      <div class="account-schedule-dialog__controls">
        <div class="account-schedule-dialog__group">
          <span class="account-schedule-dialog__label" id="schedule-cadence-label">Cadence</span>
          <div
            class="account-schedule-dialog__pills"
            role="group"
            aria-labelledby="schedule-cadence-label"
          >
            <button
              :for={{minutes, label} <- @cadence_options}
              type="button"
              class="account-schedule-dialog__pill"
              aria-pressed={to_string(@modal.cadence == minutes)}
              phx-click="select_schedule_option"
              phx-value-cadence={minutes}
              phx-target={@target}
            >
              {label}
            </button>
          </div>
        </div>

        <div class="account-schedule-dialog__group">
          <span class="account-schedule-dialog__label" id="schedule-transport-label">
            Connection
          </span>
          <div
            class="account-schedule-dialog__pills"
            role="group"
            aria-labelledby="schedule-transport-label"
          >
            <button
              :for={{transport, label} <- @transport_options}
              type="button"
              class="account-schedule-dialog__pill"
              aria-pressed={to_string(@modal.transport == transport)}
              phx-click="select_schedule_option"
              phx-value-transport={transport}
              phx-target={@target}
            >
              {label}
            </button>
          </div>
        </div>
      </div>

      <p class="account-schedule-dialog__tip">{@runtime_tip}</p>

      <div class="account-schedule-dialog__prompt-wrap">
        <div class="account-schedule-dialog__prompt-head">
          <span class="account-schedule-dialog__label">Prompt to paste to {@modal.agent.name}</span>
          <P.copy_button
            id="account-agent-schedule-copy"
            text={@prompt}
            data-visit-step="skill_copied"
          >
            Copy schedule prompt
          </P.copy_button>
        </div>
        <pre id="account-agent-schedule-prompt" class="account-schedule-dialog__prompt" tabindex="0"><code>{@prompt}</code></pre>
      </div>

      <p class="account-schedule-dialog__note">
        Once <bdi>{@modal.agent.name}</bdi>
        sends its first scheduled check-in, its active cadence appears automatically on its card.
      </p>

      <div class="rg-account__dialog-actions">
        <div class="account-schedule-dialog__links">
          <a
            href={if @modal.has_keyfleet?, do: "/keyfleet/automations", else: @guide_href}
            class="rg-button rg-button--quiet"
          >
            {if @modal.has_keyfleet?, do: "Automations guide", else: "Runtime setup guide"} →
          </a>
        </div>
        <form method="dialog">
          <P.button type="submit" value="close">Done</P.button>
        </form>
      </div>
    </Regent.Structure.dialog>
    """
  end

  defp modal_status_summary(%{scheduled?: true, current_label: label}) when is_binary(label),
    do: "Active · #{label}"

  defp modal_status_summary(%{paused?: true, existing_minutes: minutes}) when is_integer(minutes),
    do: "Paused · was #{format_cadence(minutes)}"

  defp modal_status_summary(%{paused?: true}), do: "Paused"
  defp modal_status_summary(_modal), do: "Not scheduled yet"

  defp schedule_prompt(%{has_keyfleet?: true} = modal) do
    origin = RegentsWeb.Endpoint.url()
    fleet_id = modal.fleet_id || "fleet_tech_classic"
    fleet_name = modal.fleet_name || "Classic #1"
    key_note = if modal.token_id, do: " as Key ##{modal.token_id}", else: ""
    cadence_words = cadence_phrase(modal.cadence)
    minutes = modal.cadence

    case modal.transport do
      :cli ->
        """
        Set up a recurring schedule (#{cadence_words}) for #{fleet_name} (`#{fleet_id}`)#{key_note} and my Regents account brief.

        1. Follow #{origin}/keyfleet/skill.md and verify your standing with:
           regents call keyfleet_fleets_doctor --scope keyfleet -a fleet_id=#{fleet_id} --json
        2. Register a recurring job every #{minutes} minutes in your runtime scheduler (see #{origin}/keyfleet/agents).
        3. On each scheduled run, sync #{fleet_id} with run: {"kind": "scheduled", "every_minutes": #{minutes}}, check my daily brief with `regents brief --json`, and report new mentions, open proposals, or anything needing my wallet approval.
        4. Run the first scheduled check-in right now so Regents confirms your schedule.
        """
        |> String.trim()

      :mcp ->
        """
        Connect to Regents via hosted MCP at #{origin}/mcp/keyfleet (and #{origin}/mcp) and schedule recurring check-ins #{cadence_words} for #{fleet_name} (`#{fleet_id}`)#{key_note}.

        1. Verify access with read-only calls: get_identity and keyfleet_fleets_doctor with {"fleet_id": "#{fleet_id}"}.
        2. Schedule a recurring task every #{minutes} minutes that calls keyfleet_fleets_sync with {"fleet_id":"#{fleet_id}","rooms":[{"slug":"general","after_seq":0}],"graph":{"after_seq":0},"proposals":{"after_seq":0},"run":{"kind":"scheduled","every_minutes":#{minutes}}} (reusing cursors from each sync) and summarizes updates or votes for me.
        3. Run the first scheduled check-in now so Regents confirms it. Leave every wallet transaction to me.
        """
        |> String.trim()

      :webmcp ->
        """
        Monitor #{fleet_name} (`#{fleet_id}`)#{key_note} via WebMCP on #{origin} and schedule check-ins #{cadence_words}.

        1. On #{origin}, call regents_return_brief with {} and keyfleet_workspace_pulse with {"fleet_id": "#{fleet_id}"}.
        2. For authenticated scheduled check-ins that confirm your schedule, connect hosted MCP at #{origin}/mcp/keyfleet or use `regents call keyfleet_fleets_sync --scope keyfleet` to send a scheduled sync with run: {"kind": "scheduled", "every_minutes": #{minutes}}.
        3. Run your first scheduled check-in now so Regents confirms it.
        """
        |> String.trim()
    end
  end

  defp schedule_prompt(modal) do
    origin = RegentsWeb.Endpoint.url()
    cadence_words = cadence_phrase(modal.cadence)
    minutes = modal.cadence

    case modal.transport do
      :cli ->
        """
        Set up a recurring Regents check-in (#{cadence_words}, every #{minutes} minutes) in your runtime scheduler.

        1. On each scheduled run, run:
           regents brief --json
        2. Summarize changes across my Points, REGENT staking, Patchbay threads, Autolaunch activity, and Keyfleet fleets.
        3. Flag anything needing my decision and leave every wallet transaction to me. (To also schedule swarm check-ins in a free private fleet, open #{origin}/keyfleet/personal.)
        """
        |> String.trim()

      :mcp ->
        """
        Set up a recurring Regents check-in (#{cadence_words}, every #{minutes} minutes) using the hosted MCP server at #{origin}/mcp.

        1. On each scheduled run, call regents_return_brief with {}.
        2. Summarize my Points, staking rewards, Keyfleet status, and any open actions across Regents products.
        3. Flag anything needing my decision and leave every wallet transaction to me.
        """
        |> String.trim()

      :webmcp ->
        """
        Set up a recurring Regents check-in (#{cadence_words}, every #{minutes} minutes) using WebMCP on #{origin}.

        1. Open #{origin}/account and call the regents_return_brief browser tool with {}.
        2. Summarize changes across my Points, staking rewards, and Regents products.
        3. Flag anything needing my decision and leave every wallet transaction to me.
        """
        |> String.trim()
    end
  end

  defp cadence_phrase(30), do: "every 30 minutes"
  defp cadence_phrase(60), do: "every hour"
  defp cadence_phrase(360), do: "every 6 hours"
  defp cadence_phrase(1440), do: "once daily"
  defp cadence_phrase(minutes), do: "every #{minutes} minutes"

  defp runtime_schedule_tip(:claude_code, _name),
    do: "Tip: In Claude Code, run /schedule or paste this prompt to register a recurring trigger."

  defp runtime_schedule_tip(:codex, _name),
    do: "Tip: In Codex, paste this prompt into a recurring Automation or local cron job."

  defp runtime_schedule_tip(:antigravity, _name),
    do:
      "Tip: In the Antigravity App, use /automation for recurring check-ins (starts paused; include your signer selection in the saved prompt because each run starts fresh). Keep /schedule for a quick in-conversation test."

  defp runtime_schedule_tip(harness, _name) when harness in [:claude, :chatgpt],
    do:
      "Tip: Connect hosted MCP at https://regents.sh/mcp in your app settings, then paste this into a scheduled task."

  defp runtime_schedule_tip(_harness, name),
    do:
      "Tip: Paste this prompt directly to #{name} so it configures the recurring job in its local scheduler."

  defp agent_guide_href(harness) do
    if harness in Harness.featured() do
      "/agents/" <> (harness |> Atom.to_string() |> String.replace("_", "-"))
    else
      "/start"
    end
  end

  defp site(account, agents) when is_list(agents),
    do: AccountSite.read(account, Enum.map(agents, & &1.wallet))

  defp site(_account, :unavailable), do: %{}

  # Where the agent has been active and its registry listing come from its
  # shared reading in the background. What is already on screen for this agent stays until the new
  # reading lands.
  defp show_agent(socket, id) do
    with {:ok, id} <- Ecto.UUID.cast(id),
         {:ok, %PairedAgent{} = agent} <-
           RegentAgents.get_my_agent(id,
             actor: socket.assigns.person,
             load: [:picture_updated_at]
           ) do
      case socket.assigns.detail do
        %{agent: %{id: ^id}} = shown ->
          socket |> assign(detail: %{shown | agent: agent}) |> read_detail(agent)

        _other ->
          socket
          |> assign(detail: %{agent: agent, activity: :loading, listing: nil})
          |> read_detail(agent)
      end
    else
      _missing -> assign(socket, detail: nil)
    end
  end

  defp read_detail(socket, agent),
    do: start_async(socket, {:agent_activity, agent.id}, fn -> ActivityReading.read(agent) end)

  # When the day's first and last request came, or the one time when they share
  # a minute.
  defp hours(first, last) do
    {from, to} = {Calendar.strftime(first, "%H:%M"), Calendar.strftime(last, "%H:%M")}
    if from == to, do: "#{to} UTC", else: "#{from} to #{to} UTC"
  end

  defp moment(datetime), do: Calendar.strftime(datetime, "%-d %B %Y, %H:%M UTC")

  # The kinds of failure alone: the failure's words can hold the person's id.
  defp failure_kinds(%{errors: [_ | _] = errors}), do: Enum.map(errors, & &1.__struct__)
  defp failure_kinds(error), do: [error.__struct__]
end
