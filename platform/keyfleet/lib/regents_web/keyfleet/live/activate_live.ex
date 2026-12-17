defmodule RegentsWeb.Keyfleet.ActivateLive do
  @moduledoc """
  Dedicated return and activation hub for existing Keyfleet Key holders
  (`/keyfleet/activate`).

  Serves two roles with one live state machine (`Regents.Keyfleet.Activation`):

    1. Outreach landing destination (`https://regents.sh/keyfleet/activate?fleet=...`)
       for inactive Key owners returning from X, Farcaster, GitHub, or DMs.
    2. Destination of every site-wide inactive-Key catch banner across
       `/keyfleet/app`, `/app`, `/account`, `/account/agents`, and own Key pages.

  Walks a signed-in Key holder live through:

    * Step 1 — Pair an agent (`PairingBox` inline, auto-updates via `RegentAgents` PubSub)
    * Step 2 — Schedule automated Keyfleet check-ins across CLI, Hosted MCP, or WebMCP
    * Step 3 — Mark idle Keys present in one wallet press (`WalletPanel` `:present_idle`)
  """

  use RegentsWeb, :live_view

  alias Regents.Account.Actors.Human
  alias Regents.Keyfleet.{Activation, Fleets, Keys}
  alias RegentsWeb.Account.{Identity, PairingBox}
  alias RegentsWeb.Keyfleet.{PublicDocuments, ShellLive, WalletPanel}
  alias RegentsWeb.{Read, VisitLog}

  @impl true
  def mount(_params, %{"client_tag" => client_tag}, socket) do
    account = Identity.current_account(socket.assigns.access_context)

    if connected?(socket) && account && is_binary(account.privy_user_id) do
      Phoenix.PubSub.subscribe(Regents.PubSub, RegentAgents.topic(account.privy_user_id))
    end

    {:ok,
     socket
     |> assign(PublicDocuments.page(:activate))
     |> assign(
       client_tag: client_tag,
       account: account,
       selected_fleet_id: nil,
       fleet_param: nil,
       transport_param: nil,
       transport: :cli,
       transport_chosen?: false,
       activation: Activation.empty_status(),
       activation_read: %Read{},
       subscribed_fleets: MapSet.new(),
       just_paired?: false,
       copied_notice: nil,
       refreshed_at: nil
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    actor = ShellLive.human_actor(socket)
    fleet_param = valid_fleet_id(params["fleet"])
    transport_param = if params["transport"] in ~w(cli mcp webmcp), do: params["transport"]
    initial? = is_nil(socket.assigns.selected_fleet_id)
    fleet_changed? = socket.assigns.fleet_param != fleet_param

    socket =
      socket
      |> assign(fleet_param: fleet_param, transport_param: transport_param)
      |> assign(:copied_notice, if(fleet_changed?, do: nil, else: socket.assigns.copied_notice))
      |> reload_activation()

    if initial? && connected?(socket), do: record_arrival_step(actor, socket.assigns.activation)

    {:noreply, socket}
  end

  @impl true
  def handle_event("select_transport", %{"transport" => raw}, socket) do
    transport = Activation.parse_transport(raw, socket.assigns.transport)

    {:noreply,
     assign(socket,
       transport: transport,
       transport_chosen?: true,
       copied_notice: nil
     )}
  end

  def handle_event("prompt_copied", %{"transport" => raw}, socket) do
    transport = Activation.parse_transport(raw, socket.assigns.transport)
    VisitLog.step("automation_prompt_copied", Atom.to_string(transport))

    {:noreply,
     assign(socket,
       copied_notice: "Refresh status after your agent checks in."
     )}
  end

  def handle_event("refresh_status", _params, socket) do
    VisitLog.step("activation_refreshed", Atom.to_string(socket.assigns.transport))

    socket = reload_activation(socket)
    read = socket.assigns.activation_read
    {:noreply, assign(socket, :refreshed_at, if(read.state == :ready, do: read.read_at))}
  end

  @impl true
  def handle_info(:agents_changed, socket) do
    before_count = socket.assigns.activation.paired_agents_count
    box_id = if before_count == 0, do: "activate-pairing-box", else: "activate-pairing-box-more"
    send_update(PairingBox, id: box_id, agents_changed: true)
    updated = reload_activation(socket)
    just_paired? = updated.assigns.activation.paired_agents_count > before_count
    {:noreply, assign(updated, :just_paired?, updated.assigns.just_paired? or just_paired?)}
  end

  def handle_info({:keys_changed, _fleet_id, _token_ids}, socket),
    do: {:noreply, reload_activation(socket)}

  def handle_info({:keys_present, _fleet_id, _token_ids}, socket) do
    VisitLog.step("keys_marked_present", socket.assigns.selected_fleet_id)
    {:noreply, reload_activation(socket)}
  end

  def handle_info({:onchain_landed, _fleet_id}, socket) do
    VisitLog.step("keys_marked_present", socket.assigns.selected_fleet_id)
    {:noreply, reload_activation(socket)}
  end

  def handle_info({:ens_lookup_finished, _account_id}, socket), do: {:noreply, socket}

  def handle_info(_other, socket), do: {:noreply, socket}

  defp reload_activation(socket) do
    actor = ShellLive.human_actor(socket)
    fleet_param = socket.assigns.fleet_param
    socket = read_activation(socket, actor, fleet_param)
    read = socket.assigns.activation_read

    activation =
      read.value ||
        if(read.state == :error,
          do: Activation.unavailable_status(),
          else: Activation.empty_status()
        )

    fleet =
      if Enum.any?(activation.fleets, &(&1.fleet_id == fleet_param)),
        do: fleet_param,
        else: activation.primary_fleet_id || fleet_param || "fleet_tech_classic"

    transport =
      if socket.assigns.transport_chosen?,
        do: socket.assigns.transport,
        else:
          Activation.parse_transport(
            socket.assigns.transport_param,
            Activation.default_transport(activation.agents)
          )

    socket
    |> assign(
      account: Identity.current_account(socket.assigns.access_context),
      activation: activation,
      selected_fleet_id: fleet,
      transport: transport
    )
    |> subscribe_held_fleets(activation)
  end

  defp read_activation(socket, %Human{human_account_id: account_id} = actor, fleet_param) do
    Read.now(socket, :activation_read, {account_id, fleet_param}, fn ->
      case Activation.status(actor, fleet_id: fleet_param) do
        %{state: :unavailable} -> {:error, :unavailable}
        status -> {:ok, status}
      end
    end)
  end

  defp read_activation(socket, nil, _fleet_param), do: Read.clear(socket, :activation_read)

  defp subscribe_held_fleets(socket, activation) do
    if connected?(socket) do
      added =
        Enum.reduce(activation.fleets, socket.assigns.subscribed_fleets, &maybe_subscribe_fleet/2)

      assign(socket, :subscribed_fleets, added)
    else
      socket
    end
  end

  defp maybe_subscribe_fleet(%{fleet_id: fid}, subscribed) do
    if MapSet.member?(subscribed, fid) do
      subscribed
    else
      Phoenix.PubSub.subscribe(Regents.PubSub, Keys.topic(fid))
      MapSet.put(subscribed, fid)
    end
  end

  defp record_arrival_step(%Human{}, %{state: :no_keys}),
    do: VisitLog.step("activation_wrong_wallet")

  defp record_arrival_step(%Human{}, %{state: state}),
    do: VisitLog.step("activation_viewed", Atom.to_string(state))

  defp record_arrival_step(_nil, _activation),
    do: VisitLog.step("activation_viewed", "signed_out")

  defp valid_fleet_id(id) when is_binary(id) do
    if id in Fleets.catalog_ids(), do: id, else: nil
  end

  defp valid_fleet_id(_other), do: nil

  @impl true
  def render(assigns) do
    actor = ShellLive.human_actor(%{assigns: assigns})
    active_fleet = selected_fleet(assigns.activation, assigns.selected_fleet_id)

    prompt_fleet_id =
      (active_fleet && active_fleet.fleet_id) || assigns.selected_fleet_id || "fleet_tech_classic"

    prompt_fleet_name = (active_fleet && active_fleet.fleet_name) || Fleets.name(prompt_fleet_id)
    prompt_key_id = first_key_id(active_fleet)
    schedule = schedule_status(active_fleet)

    assigns =
      assign(assigns,
        actor: actor,
        connected: connected?(assigns.socket),
        active_fleet: active_fleet,
        schedule: schedule,
        selected_idle_count: length((active_fleet && active_fleet.idle_token_ids) || []),
        steps: activation_steps(assigns.activation.paired_agents_count, schedule, active_fleet),
        prompt_fleet_id: prompt_fleet_id,
        prompt_fleet_name: prompt_fleet_name,
        prompt_text:
          Activation.automation_prompt(assigns.transport,
            fleet_id: prompt_fleet_id,
            fleet_name: prompt_fleet_name,
            token_id: prompt_key_id,
            origin: RegentsWeb.Endpoint.url()
          )
      )

    ~H"""
    <RegentsWeb.Keyfleet.Layouts.page_frame
      id="keyfleet-activate-frame"
      current_path="/keyfleet/activate"
      account_control={@account_control}
    >
      <main class="kf-activate">
        <header class="kf-activate__head">
          <h1 tabindex="-1">Activate Keys</h1>
        </header>

        <section
          :if={is_nil(@actor)}
          id="activate-signed-out"
          class="kf-activate__card kf-activate__card--attention"
          aria-labelledby="activate-signed-out-title"
        >
          <div class="kf-activate__step-head">
            <h2 id="activate-signed-out-title">Sign in</h2>
            <span class="kf-activate__badge kf-activate__badge--warn">Wallet required</span>
          </div>
          <p class="kf-activate__note">
            Use the wallet that holds your Key.
          </p>
          <div class="kf-activate__actions">
            <Regent.Primitives.button
              id="activate-sign-in"
              type="button"
              variant="primary"
              data-account-target="sign-in"
            >
              Sign in with wallet
            </Regent.Primitives.button>
            <a href="/keyfleet/classic/1" class="rg-button rg-button--quiet">
              <span class="rg-button__label">Browse Classic #1</span>
            </a>
          </div>
        </section>

        <section
          :if={@actor != nil and @activation.state == :no_keys and @activation_read.state == :ready}
          id="activate-no-keys"
          class="kf-activate__card"
          aria-labelledby="activate-no-keys-title"
        >
          <div class="kf-activate__step-head">
            <h2 id="activate-no-keys-title">No Keys</h2>
            <span class="kf-activate__badge">Check wallet</span>
          </div>
          <p class="kf-activate__note">
            No Keys on your linked wallets. Link the wallet that holds your Key, or sign in with it.
          </p>
          <div class="kf-activate__actions">
            <a href="/account/wallets" class="rg-button rg-button--primary">
              <span class="rg-button__label">Check linked wallets</span>
            </a>
            <a href="/keyfleet/classic/1" class="rg-button rg-button--secondary">
              <span class="rg-button__label">Open Classic #1</span>
            </a>
          </div>
        </section>

        <section
          :if={@activation_read.state in [:error, :stale]}
          class="kf-activate__card"
          id="activate-unavailable"
          aria-labelledby="activate-unavailable-title"
        >
          <h2 id="activate-unavailable-title">Status unavailable</h2>
          <p class="kf-activate__note" role="status">
            {if @activation_read.state == :stale,
              do: "Your Key status could not be updated. The last successful read is shown.",
              else: "Your Key status could not be read. Try again to check your Keys."}
          </p>
          <button type="button" class="rg-button rg-button--secondary" phx-click="refresh_status">
            Refresh status
          </button>
        </section>

        <div :if={@actor != nil and @activation.keys_count > 0} class="kf-activate__body">
          <section
            :if={
              @schedule == :active and match?(%{deployed?: true, idle_token_ids: []}, @active_fleet)
            }
            id="activate-all-done"
            class="kf-activate__card kf-activate__card--done"
            aria-labelledby="activate-all-done-title"
          >
            <div class="kf-activate__step-head">
              <h2 id="activate-all-done-title">Active</h2>
              <span class="kf-activate__badge kf-activate__badge--done">Ready</span>
            </div>
            <p class="kf-activate__note">
              Check-ins are running for {@prompt_fleet_name}.
            </p>
            <div class="kf-activate__actions">
              <a
                href={@active_fleet.fleet_path}
                class="rg-button rg-button--primary"
              >
                <span class="rg-button__label">Enter {@prompt_fleet_name}</span>
              </a>
              <a
                href={"#{@active_fleet.fleet_path}/workspace"}
                class="rg-button rg-button--secondary"
              >
                <span class="rg-button__label">Open Workspace</span>
              </a>
            </div>
          </section>

          <nav
            :if={length(@activation.fleets) > 1}
            id="activate-fleets"
            class="kf-activate__fleets"
            aria-label="Your fleets"
          >
            <.link
              :for={fleet <- @activation.fleets}
              {RegentsWeb.patch_link(
                @connected,
                fleet_path(fleet.fleet_id, @transport_param)
              )}
              class="kf-activate__fleet-tab"
              aria-current={if fleet.fleet_id == @prompt_fleet_id, do: "true", else: "false"}
            >
              {fleet.fleet_name} ({length(fleet.keys)})
            </.link>
          </nav>

          <%= for step <- @steps do %>
            <section
              :if={step == :pair}
              id="step-pair"
              class={[
                "kf-activate__card",
                if(@activation.paired_agents_count > 0,
                  do: "kf-activate__card--done",
                  else: "kf-activate__card--attention"
                )
              ]}
              aria-labelledby="step-pair-title"
            >
              <div class="kf-activate__step-head">
                <h2 id="step-pair-title">Pair agent</h2>
                <span class={[
                  "kf-activate__badge",
                  if(@activation.paired_agents_count > 0,
                    do: "kf-activate__badge--done",
                    else: "kf-activate__badge--warn"
                  )
                ]}>
                  {if @activation.paired_agents_count > 0,
                    do: "#{@activation.paired_agents_count} paired",
                    else: "Action needed"}
                </span>
              </div>

              <p :if={@activation.paired_agents_count == 0} class="kf-activate__note">
                Choose your agent for a one-time pairing code. Paired agents can't spend from your wallet.
              </p>

              <p
                :if={@just_paired?}
                id="activate-just-paired"
                class="kf-activate__paired-notice"
                role="status"
              >
                Agent paired.
              </p>

              <ul
                :if={@active_fleet != nil and @active_fleet.agents != []}
                id="activate-agents-list"
                class="kf-activate__list"
              >
                <li :for={agent <- @active_fleet.agents} id={"activate-agent-#{agent.id}"}>
                  <span>
                    <strong><bdi>{agent.name}</bdi></strong> · {agent.harness_label}
                  </span>
                  <span class="check-in-status" data-light={agent.light}>
                    {agent.status_label}
                  </span>
                </li>
              </ul>

              <div
                :if={@activation.paired_agents_count == 0 and @account}
                class="kf-activate__pair-wrap"
              >
                <.live_component
                  module={PairingBox}
                  id="activate-pairing-box"
                  lease={@session_lease}
                  account={@account}
                  start={(@active_fleet && @active_fleet.fleet_path) || "/keyfleet/classic/1"}
                />
              </div>

              <Regent.Primitives.disclosure
                :if={@activation.paired_agents_count > 0 and @account}
                id="activate-pair-another"
                summary="Pair another agent"
                phx-mounted={JS.ignore_attributes(["open"])}
              >
                <p class="kf-activate__note">Paired agents can't spend from your wallet.</p>
                <div class="kf-activate__pair-wrap">
                  <.live_component
                    module={PairingBox}
                    id="activate-pairing-box-more"
                    lease={@session_lease}
                    account={@account}
                    start={(@active_fleet && @active_fleet.fleet_path) || "/keyfleet/classic/1"}
                  />
                </div>
              </Regent.Primitives.disclosure>
            </section>

            <section
              :if={step == :check_ins}
              id="step-automate"
              class={[
                "kf-activate__card",
                if(@schedule == :active,
                  do: "kf-activate__card--done",
                  else: "kf-activate__card--attention"
                )
              ]}
              aria-labelledby="step-automate-title"
            >
              <div class="kf-activate__step-head">
                <h2 id="step-automate-title">Check-ins</h2>
                <span class={[
                  "kf-activate__badge",
                  if(@schedule == :active,
                    do: "kf-activate__badge--done",
                    else: "kf-activate__badge--warn"
                  )
                ]}>
                  {schedule_badge(@schedule)}
                </span>
              </div>

              <p class="kf-activate__note">Paste it into your agent.</p>

              <div class="kf-activate__actions">
                <Regent.Primitives.copy_button
                  id="activate-copy-prompt"
                  text={@prompt_text}
                  title={"Copy check-in prompt for #{transport_label(@transport)}"}
                  variant={if @schedule == :active, do: "secondary", else: "primary"}
                  phx-click="prompt_copied"
                  phx-value-transport={@transport}
                >
                  Copy check-in prompt
                </Regent.Primitives.copy_button>
                <Regent.Primitives.button
                  id="activate-refresh"
                  type="button"
                  variant="secondary"
                  phx-click="refresh_status"
                >
                  Refresh status
                </Regent.Primitives.button>
              </div>

              <p
                :if={@copied_notice}
                id="activate-copied-notice"
                class="kf-activate__note"
                role="status"
              >
                {@copied_notice}
              </p>
              <p :if={@refreshed_at} id="activate-refreshed" class="kf-activate__note" role="status">
                Status checked at {Calendar.strftime(@refreshed_at, "%H:%M:%S UTC")}.
              </p>
              <Regent.Primitives.disclosure
                id="activate-connection-options"
                summary="Connection options"
              >
                <div class="kf-activate__body">
                  <div class="kf-activate__tabs" role="tablist" aria-label="Agent connection method">
                    <button
                      :for={tab <- [:cli, :mcp, :webmcp]}
                      id={"activate-tab-#{tab}"}
                      type="button"
                      role="tab"
                      class="kf-activate__fleet-tab"
                      aria-selected={if @transport == tab, do: "true", else: "false"}
                      phx-click="select_transport"
                      phx-value-transport={tab}
                    >
                      {transport_label(tab)}
                    </button>
                  </div>
                  <p class="kf-activate__note">{transport_summary(@transport)}</p>
                  <textarea
                    id="activate-automation-prompt"
                    class="kf-activate__prompt"
                    readonly
                    aria-label="Keyfleet automation prompt"
                  >{@prompt_text}</textarea>
                  <div class="kf-activate__actions">
                    <a href="/keyfleet/agents">Runtime guides</a>
                    <a href="/keyfleet/automations.md">Schedule guide</a>
                  </div>
                </div>
              </Regent.Primitives.disclosure>
            </section>

            <section
              :if={step == :presence}
              id="step-presence"
              class={[
                "kf-activate__card",
                if(@selected_idle_count == 0,
                  do: "kf-activate__card--done",
                  else: "kf-activate__card--attention"
                )
              ]}
              aria-labelledby="step-presence-title"
            >
              <div class="kf-activate__step-head">
                <h2 id="step-presence-title">Voting presence</h2>
                <span class={[
                  "kf-activate__badge",
                  if(@selected_idle_count == 0,
                    do: "kf-activate__badge--done",
                    else: "kf-activate__badge--warn"
                  )
                ]}>
                  {if @selected_idle_count == 0, do: "None idle", else: "#{@selected_idle_count} idle"}
                </span>
              </div>

              <div
                :if={
                  @active_fleet != nil and @active_fleet.deployed? and
                    @active_fleet.idle_token_ids != []
                }
                class="kf-activate__actions"
              >
                <p class="kf-activate__note" id="activate-presence-effect">
                  Your Keys count in proposals and toward quorum for 48 hours.
                </p>
                <.live_component
                  module={WalletPanel}
                  id={"activate-present-#{@active_fleet.fleet_id}"}
                  flow={:present_idle}
                  fleet={%{fleet_id: @active_fleet.fleet_id, chain_id: @active_fleet.chain_id}}
                  actor={@actor}
                  lease={@session_lease}
                  client_tag={@client_tag}
                  names_sender={false}
                  refresh={@active_fleet.idle_token_ids}
                >
                  <:buttons :let={panel}>
                    <WalletPanel.step_button
                      panel={panel}
                      step="present"
                      id="activate-mark-present"
                      variant="primary"
                    >
                      Mark {length(@active_fleet.idle_token_ids)} idle {if length(
                                                                             @active_fleet.idle_token_ids
                                                                           ) == 1,
                                                                           do: "Key",
                                                                           else: "Keys"} present
                    </WalletPanel.step_button>
                  </:buttons>
                </.live_component>
              </div>

              <ul :if={@active_fleet != nil} id="activate-keys-list" class="kf-activate__list">
                <li :for={key <- @active_fleet.keys} id={"activate-key-#{key.token_id}"}>
                  <a href={key.key_path}>
                    {@active_fleet.fleet_name} · Key #{key.token_id}
                  </a>
                  <span class={[
                    "kf-activate__badge",
                    if(key.idle?, do: "kf-activate__badge--warn", else: "kf-activate__badge--done")
                  ]}>
                    {key_presence_label(key)}
                  </span>
                </li>
              </ul>

              <Regent.Primitives.disclosure
                id="activate-shard-tip"
                summary="Optional: let a CLI agent renew presence automatically"
                phx-mounted={JS.ignore_attributes(["open"])}
              >
                <p class="kf-activate__note">
                  Open any Key above and press Issue shard for your CLI agent's wallet (with a small amount of Base ETH for gas). Your agent can then keep presence renewed on its daily schedule while all rewards still pay to your wallet.
                </p>
              </Regent.Primitives.disclosure>
            </section>
          <% end %>

          <dl id="activate-summary" class="kf-activate__stats" aria-label="Activation summary">
            <div>
              <dt>Keys held</dt>
              <dd>{@activation.keys_count}</dd>
            </div>
            <div>
              <dt>Idle Keys</dt>
              <dd>{@activation.idle_keys_count}</dd>
            </div>
            <div>
              <dt>Paired agents</dt>
              <dd>{@activation.paired_agents_count}</dd>
            </div>
            <div>
              <dt>Scheduled</dt>
              <dd>{@activation.active_scheduled_agents_count}</dd>
            </div>
          </dl>
        </div>
      </main>
    </RegentsWeb.Keyfleet.Layouts.page_frame>
    """
  end

  defp selected_fleet(%{fleets: fleets}, fleet_id) do
    Enum.find(fleets, &(&1.fleet_id == fleet_id)) || List.first(fleets)
  end

  defp fleet_path(fleet_id, nil), do: Activation.activate_path(:active, fleet_id)

  defp fleet_path(fleet_id, transport),
    do: ~p"/keyfleet/activate?#{%{fleet: fleet_id, transport: transport}}"

  defp first_key_id(%{idle_token_ids: [first | _]}), do: first
  defp first_key_id(%{keys: [%{token_id: first} | _]}), do: first
  defp first_key_id(_other), do: nil

  defp activation_steps(0, _schedule, _fleet), do: [:pair, :check_ins, :presence]

  defp activation_steps(_paired, schedule, _fleet) when schedule != :active,
    do: [:check_ins, :presence, :pair]

  defp activation_steps(_paired, :active, %{deployed?: true, idle_token_ids: [_ | _]}),
    do: [:presence, :check_ins, :pair]

  defp activation_steps(_paired, :active, _fleet), do: [:check_ins, :presence, :pair]

  defp schedule_status(%{agents: agents}) do
    scheduled? = Enum.any?(agents, & &1.scheduled?)
    paused? = Enum.any?(agents, & &1.paused?)

    cond do
      scheduled? and paused? -> :mixed
      scheduled? -> :active
      paused? -> :paused
      true -> :unscheduled
    end
  end

  defp schedule_status(nil), do: :unscheduled

  defp schedule_badge(:active), do: "Schedule active"
  defp schedule_badge(:mixed), do: "Some paused"
  defp schedule_badge(:paused), do: "Paused"
  defp schedule_badge(:unscheduled), do: "Not scheduled"

  defp key_presence_label(%{idle?: true}), do: "Idle"
  defp key_presence_label(%{expiring?: true}), do: "Expiring soon"
  defp key_presence_label(%{present?: true}), do: "Present"
  defp key_presence_label(_other), do: "Pending start"

  defp transport_label(:cli), do: "CLI (regents-cli)"
  defp transport_label(:mcp), do: "Hosted MCP"
  defp transport_label(:webmcp), do: "WebMCP"

  defp transport_summary(:cli),
    do:
      "For unattended schedules (OpenClaw, Claude Code, Codex, Hermes, Pi, IronClaw, cron/launchd) and optional shard-based presence."

  defp transport_summary(:mcp),
    do:
      "Zero-install OAuth setup for ChatGPT and Claude at #{RegentsWeb.Endpoint.url()}/mcp/keyfleet using keyfleet_* tools."

  defp transport_summary(:webmcp),
    do:
      "Browser-based polling via keyfleet_workspace_pulse (with cursor reuse) or signed sessions through regents browser --site keyfleet."
end
