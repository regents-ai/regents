defmodule RegentsWeb.Keyfleet.PersonalFleetsLive do
  @moduledoc """
  Private single-owner Personal Fleets hub (`/keyfleet/personal`).

  Lets a signed-in person create and manage private multi-agent workspaces with
  no on-chain Key sale: only the owner and their paired agents can read or write
  rooms, workspace items, git repositories, Marimo notebooks, and Trading Takes.
  Displays live per-fleet code repository and notebook space provisioning quotas,
  the user's paired personal agents roster, a copy-paste 4-step multi-agent test
  playbook, and a live 1-click "Deploy Influencer Fleet on Base" launcher.
  """
  use RegentsWeb, :live_view

  alias RegentAgents.{PairedAgent, Person}
  alias Regents.Account.Actors.Human

  alias Regents.Keyfleet.{
    Fleets,
    Flight,
    Influencer,
    InfluencerCurve,
    Notebooks,
    Onboarding,
    SkillPacks,
    YukonScoreboard,
    YukonSprint
  }

  alias Regents.Keyfleet.Fleets.Changes.BuildPersonalFleet
  alias Regents.Keyfleet.Fleets.{OnboardingPass, Quotas, Validations.PersonalFleetLimit}
  alias RegentsWeb.Account.{Identity, PairingBox}
  alias RegentsWeb.Components.AgentReturnKit
  alias RegentsWeb.Keyfleet.Components.FleetRoster
  alias RegentsWeb.Keyfleet.Components.YukonScoreboard, as: YukonScoreboardPanel
  alias RegentsWeb.Keyfleet.{PublicDocuments, ShellLive}

  @default_sim_supply 25
  @default_sim_trade_size 1
  @max_sim_trade_size 10_000
  @sample_fleet_id "pf_demo_my_lab"
  @sample_fleet_slug "my-lab"

  @impl true
  def mount(_params, _session, socket) do
    account = Identity.current_account(socket.assigns.access_context)

    if connected?(socket) do
      pid = self()

      Regents.BoundedTask.start_child(fn ->
        send(pid, {:yukon_scoreboard, YukonScoreboard.snapshot()})
      end)
    end

    if connected?(socket) && account do
      Phoenix.PubSub.subscribe(Regents.PubSub, Fleets.personal_topic(account.id))

      if is_binary(account.privy_user_id) and account.privy_user_id != "" do
        Phoenix.PubSub.subscribe(Regents.PubSub, RegentAgents.topic(account.privy_user_id))
      end
    end

    socket =
      socket
      |> assign(PublicDocuments.page(:personal))
      |> assign(
        account: account,
        fleets: [],
        paired_agents: [],
        roster: [],
        roster_state: FleetRoster.initial_state(),
        create_flow_open: false,
        assembly_fleet_id: nil,
        assembly_pass: nil,
        assembly_pass_record: nil,
        assembly_passes: [],
        assembly_transport: :auto,
        assembly_max_uses: OnboardingPass.default_max_uses(),
        assembly_show_code: false,
        assembly_baseline_ids: MapSet.new(),
        assembly_tick_ref: nil,
        playbook_fleet_id: nil,
        seeded_sprints: %{},
        seeding_fleet_id: nil,
        yukon_scoreboard: YukonScoreboard.baseline_snapshot(),
        deploy_config: Influencer.deployment_config(),
        form_name: "",
        form_slug: "",
        form_description: "",
        form_ui_mode: "standard",
        form_error: nil,
        status_notice: nil
      )
      |> load_fleets()
      |> load_paired_agents()
      |> restore_pass_alerts()

    {:ok, assign(socket, :influencer_sim, build_influencer_sim(%{}))}
  end

  @impl true
  def handle_event("open_create_flow", _params, socket) do
    {:noreply, assign(socket, create_flow_open: true, form_error: nil)}
  end

  def handle_event("quick_create_fleet", _params, socket) do
    actor = ShellLive.human_actor(socket)

    if is_nil(actor) do
      {:noreply, assign(socket, form_error: "Sign in to create a Personal Fleet.")}
    else
      name = next_personal_fleet_name(socket.assigns.fleets)

      case Fleets.create_personal_fleet(%{name: name, ui_mode: :standard}, actor: actor) do
        {:ok, fleet} ->
          socket =
            socket
            |> load_fleets()
            |> start_assembly_for_fleet(fleet, OnboardingPass.default_max_uses())
            |> assign(
              create_flow_open: false,
              playbook_fleet_id: fleet.id,
              form_error: nil,
              status_notice:
                "Created #{fleet.name}. Copy the prompt below into your main agent to enroll all of your local agents."
            )

          {:noreply, socket}

        {:error, error} ->
          {:noreply, assign(socket, form_error: format_ash_error(error), status_notice: nil)}
      end
    end
  end

  def handle_event("open_assembly", %{"id" => fleet_id}, socket) do
    actor = ShellLive.human_actor(socket)

    case Enum.find(socket.assigns.fleets, &(&1.id == fleet_id)) ||
           fetch_owned_fleet(fleet_id, actor) do
      nil ->
        {:noreply, assign(socket, form_error: "That personal fleet could not be found.")}

      fleet ->
        {:noreply,
         socket
         |> start_assembly_for_fleet(fleet, socket.assigns.assembly_max_uses)
         |> assign(form_error: nil)}
    end
  end

  def handle_event("close_assembly", _params, socket) do
    {:noreply,
     socket
     |> cancel_assembly_tick()
     |> assign(
       assembly_fleet_id: nil,
       assembly_pass: nil,
       assembly_pass_record: nil,
       assembly_passes: [],
       assembly_show_code: false
     )}
  end

  def handle_event("assembly_set_transport", %{"transport" => transport}, socket) do
    parsed =
      case transport do
        "cli" -> :cli
        "mcp" -> :mcp
        "webmcp" -> :webmcp
        _ -> :auto
      end

    {:noreply, assign(socket, :assembly_transport, parsed)}
  end

  def handle_event("assembly_set_capacity", %{"max_uses" => raw}, socket) do
    max_uses = parse_pass_capacity(raw)

    case {ShellLive.human_actor(socket), assembly_fleet(socket.assigns)} do
      {%Human{} = actor, %{id: _} = fleet} ->
        {:noreply, apply_assembly_capacity(socket, actor, fleet, max_uses)}

      _other ->
        {:noreply, assign(socket, :assembly_max_uses, max_uses)}
    end
  end

  def handle_event("assembly_new_pass", _params, socket) do
    case assembly_fleet(socket.assigns) do
      nil ->
        {:noreply, socket}

      fleet ->
        {:noreply, issue_fresh_assembly_pass(socket, fleet, socket.assigns.assembly_max_uses)}
    end
  end

  def handle_event("assembly_revoke_pass", params, socket) do
    actor = ShellLive.human_actor(socket)

    pass_id =
      params["pass_id"] ||
        (socket.assigns.assembly_pass_record && socket.assigns.assembly_pass_record.id)

    with %Human{} <- actor,
         true <- is_binary(pass_id),
         {:ok, %OnboardingPass{} = target} <- Fleets.get_onboarding_pass(pass_id, actor: actor),
         {:ok, revoked} <- Onboarding.revoke_pass(actor, target) do
      current_matches? =
        socket.assigns.assembly_pass_record &&
          socket.assigns.assembly_pass_record.id == revoked.id

      socket =
        if current_matches? do
          assign(socket,
            assembly_pass_record: revoked,
            assembly_pass: nil,
            assembly_show_code: false
          )
        else
          socket
        end

      {:noreply,
       socket
       |> load_assembly_passes(revoked.fleet_id)
       |> assign(
         status_notice:
           "Onboarding pass #{revoked.code_preview}… revoked. Existing paired agents remain connected.",
         form_error: nil
       )}
    else
      _error ->
        {:noreply, assign(socket, form_error: "Could not revoke the onboarding pass right now.")}
    end
  end

  def handle_event("assembly_revoke_all_passes", _params, socket) do
    actor = ShellLive.human_actor(socket)

    with %Human{} <- actor,
         %{id: fleet_id} <- assembly_fleet(socket.assigns),
         {:ok, count} <- Onboarding.revoke_all_passes(actor, fleet_id) do
      {:noreply,
       socket
       |> assign(
         assembly_pass: nil,
         assembly_show_code: false,
         status_notice:
           "Revoked #{plural(count, "active onboarding pass", "active onboarding passes")}.",
         form_error: nil
       )
       |> refresh_assembly_pass()
       |> load_assembly_passes(fleet_id)}
    else
      _error ->
        {:noreply, assign(socket, form_error: "Could not revoke active passes right now.")}
    end
  end

  def handle_event("assembly_quarantine_pass", %{"pass_id" => pass_id}, socket) do
    actor = ShellLive.human_actor(socket)

    with %Human{} <- actor,
         %{id: fleet_id} <- assembly_fleet(socket.assigns),
         {:ok, %{pass: revoked, unpaired_count: removed}} <-
           Onboarding.quarantine_pass(actor, fleet_id, pass_id) do
      current_matches? =
        socket.assigns.assembly_pass_record &&
          socket.assigns.assembly_pass_record.id == revoked.id

      socket =
        if current_matches? do
          assign(socket,
            assembly_pass_record: revoked,
            assembly_pass: nil,
            assembly_show_code: false
          )
        else
          socket
        end

      {:noreply,
       socket
       |> load_paired_agents()
       |> load_assembly_passes(fleet_id)
       |> assign(
         status_notice:
           "Quarantined pass #{revoked.code_preview}… and unpaired #{plural(removed, "agent", "agents")} enrolled with it.",
         form_error: nil
       )}
    else
      _error ->
        {:noreply,
         assign(socket, form_error: "Could not quarantine that onboarding pass right now.")}
    end
  end

  def handle_event("assembly_toggle_code", _params, socket) do
    {:noreply, assign(socket, :assembly_show_code, not socket.assigns.assembly_show_code)}
  end

  def handle_event("roster_search", %{"q" => q}, socket) do
    {:noreply, update_roster_state(socket, %{search: to_string(q)})}
  end

  def handle_event("roster_filter_surface", %{"surface" => surface}, socket) do
    {:noreply, update_roster_state(socket, %{surface: surface, attention_only: false})}
  end

  def handle_event("roster_toggle_attention", _params, socket) do
    current = socket.assigns.roster_state.attention_only
    {:noreply, update_roster_state(socket, %{attention_only: not current})}
  end

  def handle_event("roster_clear_filters", _params, socket) do
    {:noreply, update_roster_state(socket, %{search: "", surface: "all", attention_only: false})}
  end

  def handle_event("roster_group_by", %{"group_by" => group_by}, socket) do
    {:noreply, update_roster_state(socket, %{group_by: group_by, collapsed_groups: MapSet.new()})}
  end

  def handle_event("roster_set_view", %{"view" => view}, socket) do
    {:noreply, update_roster_state(socket, %{view: view})}
  end

  def handle_event("roster_toggle_group", %{"group" => group}, socket) do
    collapsed = socket.assigns.roster_state.collapsed_groups

    next =
      if MapSet.member?(collapsed, group),
        do: MapSet.delete(collapsed, group),
        else: MapSet.put(collapsed, group)

    {:noreply, update_roster_state(socket, %{collapsed_groups: next})}
  end

  def handle_event("roster_toggle_select", %{"id" => id}, socket) do
    selected = socket.assigns.roster_state.selected_ids

    next =
      if MapSet.member?(selected, id),
        do: MapSet.delete(selected, id),
        else: MapSet.put(selected, id)

    {:noreply, update_roster_state(socket, %{selected_ids: next})}
  end

  def handle_event("roster_toggle_select_all", _params, socket) do
    visible =
      socket.assigns
      |> resolved_roster()
      |> FleetRoster.filter_roster(socket.assigns.roster_state)
      |> MapSet.new(& &1.id)

    selected = socket.assigns.roster_state.selected_ids

    next =
      if visible != MapSet.new() and MapSet.subset?(visible, selected),
        do: MapSet.difference(selected, visible),
        else: MapSet.union(selected, visible)

    {:noreply, update_roster_state(socket, %{selected_ids: next})}
  end

  def handle_event("roster_clear_selection", _params, socket) do
    {:noreply, update_roster_state(socket, %{selected_ids: MapSet.new()})}
  end

  def handle_event("roster_inspect", %{"id" => id}, socket) do
    {:noreply, update_roster_state(socket, %{inspecting_id: id})}
  end

  def handle_event("roster_close_inspector", _params, socket) do
    {:noreply, update_roster_state(socket, %{inspecting_id: nil})}
  end

  def handle_event("roster_save_inspector", %{"agent" => params}, socket) do
    actor = ShellLive.human_actor(socket)
    agent_id = params["id"]
    fleet_id = primary_fleet_id(socket.assigns)

    with %Human{} <- actor,
         true <- is_binary(agent_id),
         :ok <- maybe_rename_paired_agent(socket.assigns.account, agent_id, params["name"]),
         :ok <- maybe_tag_agent_in_fleet(actor, fleet_id, agent_id, params) do
      {:noreply,
       socket
       |> load_paired_agents()
       |> assign(status_notice: "Saved changes to agent.", form_error: nil)}
    else
      {:error, msg} when is_binary(msg) ->
        {:noreply, assign(socket, form_error: msg, status_notice: nil)}

      _other ->
        {:noreply,
         assign(socket, form_error: "Could not save agent changes.", status_notice: nil)}
    end
  end

  def handle_event("roster_toggle_pause", %{"id" => agent_id}, socket) do
    actor = ShellLive.human_actor(socket)
    fleet_id = primary_fleet_id(socket.assigns)
    current = Enum.find(resolved_roster(socket.assigns), &(&1.id == agent_id))
    next_paused = not (current != nil and current.paused == true)

    with %Human{} <- actor,
         true <- is_binary(fleet_id),
         {:ok, _assignment} <-
           Onboarding.tag_agent(actor, fleet_id, agent_id, %{paused: next_paused}) do
      verb = if next_paused, do: "Paused", else: "Resumed"

      {:noreply,
       socket
       |> load_paired_agents()
       |> assign(status_notice: "#{verb} agent in this fleet.", form_error: nil)}
    else
      _other ->
        {:noreply,
         assign(socket,
           form_error: "Create a Personal Fleet first to pause or tag agents inside it."
         )}
    end
  end

  def handle_event("roster_unpair_agent", %{"id" => agent_id}, socket) do
    case unpair_owned_agent(socket.assigns.account, agent_id) do
      {:ok, name} ->
        selected = MapSet.delete(socket.assigns.roster_state.selected_ids, agent_id)

        {:noreply,
         socket
         |> update_roster_state(%{inspecting_id: nil, selected_ids: selected})
         |> load_paired_agents()
         |> assign(
           status_notice: "#{name} was unpaired. It will need a new pass or code to join again.",
           form_error: nil
         )}

      {:error, msg} ->
        {:noreply, assign(socket, form_error: msg, status_notice: nil)}
    end
  end

  def handle_event("roster_bulk_role", %{"role_group" => role_group}, socket) do
    actor = ShellLive.human_actor(socket)
    fleet_id = primary_fleet_id(socket.assigns)
    ids = MapSet.to_list(socket.assigns.roster_state.selected_ids)

    if is_struct(actor, Human) and is_binary(fleet_id) and ids != [] do
      updated =
        Enum.count(ids, fn id ->
          match?({:ok, _}, Onboarding.tag_agent(actor, fleet_id, id, %{role_group: role_group}))
        end)

      {:noreply,
       socket
       |> update_roster_state(%{selected_ids: MapSet.new(), bulk_role: role_group})
       |> load_paired_agents()
       |> assign(
         status_notice: "Assigned #{plural(updated, "agent", "agents")} to #{role_group}.",
         form_error: nil
       )}
    else
      {:noreply,
       assign(socket, form_error: "Create a Personal Fleet and select at least one agent first.")}
    end
  end

  def handle_event("roster_bulk_pause", %{"paused" => paused_str}, socket) do
    actor = ShellLive.human_actor(socket)
    fleet_id = primary_fleet_id(socket.assigns)
    paused = paused_str == "true"
    ids = MapSet.to_list(socket.assigns.roster_state.selected_ids)

    if is_struct(actor, Human) and is_binary(fleet_id) and ids != [] do
      updated =
        Enum.count(ids, fn id ->
          match?({:ok, _}, Onboarding.tag_agent(actor, fleet_id, id, %{paused: paused}))
        end)

      verb = if paused, do: "Paused", else: "Resumed"

      {:noreply,
       socket
       |> update_roster_state(%{selected_ids: MapSet.new()})
       |> load_paired_agents()
       |> assign(status_notice: "#{verb} #{plural(updated, "agent", "agents")}.", form_error: nil)}
    else
      {:noreply,
       assign(socket, form_error: "Create a Personal Fleet and select at least one agent first.")}
    end
  end

  def handle_event("roster_bulk_unpair", _params, socket) do
    ids = MapSet.to_list(socket.assigns.roster_state.selected_ids)

    removed =
      Enum.count(ids, fn id ->
        match?({:ok, _}, unpair_owned_agent(socket.assigns.account, id))
      end)

    {:noreply,
     socket
     |> update_roster_state(%{selected_ids: MapSet.new(), inspecting_id: nil})
     |> load_paired_agents()
     |> assign(status_notice: "Unpaired #{plural(removed, "agent", "agents")}.", form_error: nil)}
  end

  def handle_event("create_fleet", %{"fleet" => params}, socket) do
    actor = ShellLive.human_actor(socket)

    ui_mode = if params["ui_mode"] == "developer", do: :developer, else: :standard

    attrs = %{
      name: String.trim(params["name"] || ""),
      slug: String.trim(params["slug"] || ""),
      description: String.trim(params["description"] || ""),
      ui_mode: ui_mode
    }

    case Fleets.create_personal_fleet(attrs, actor: actor) do
      {:ok, fleet} ->
        socket =
          socket
          |> assign(
            form_name: "",
            form_slug: "",
            form_description: "",
            form_ui_mode: "standard",
            form_error: nil,
            playbook_fleet_id: fleet.id,
            create_flow_open: false,
            status_notice: "Created private personal fleet #{fleet.name}."
          )
          |> load_fleets()
          |> start_assembly_for_fleet(fleet, socket.assigns.assembly_max_uses)

        {:noreply, socket}

      {:error, error} ->
        {:noreply,
         assign(socket,
           form_name: attrs.name,
           form_slug: attrs.slug,
           form_description: attrs.description,
           form_ui_mode: Atom.to_string(ui_mode),
           form_error: format_ash_error(error),
           status_notice: nil
         )}
    end
  end

  def handle_event("set_fleet_ui_mode", %{"id" => fleet_id, "mode" => mode_str}, socket)
      when mode_str in ["standard", "developer"] do
    actor = ShellLive.human_actor(socket)
    mode = if mode_str == "developer", do: :developer, else: :standard
    label = if mode == :developer, do: "Developer mode", else: "Standard mode"

    with {:ok, fleet} when not is_nil(fleet) <- Fleets.get_fleet(fleet_id, actor: actor),
         {:ok, _updated} <- Fleets.set_fleet_ui_mode(fleet, %{ui_mode: mode}, actor: actor) do
      {:noreply,
       socket
       |> assign(status_notice: "Switched #{fleet.name} to #{label}.", form_error: nil)
       |> load_fleets()}
    else
      {:ok, nil} ->
        {:noreply, assign(socket, form_error: "That personal fleet could not be found.")}

      {:error, error} ->
        {:noreply, assign(socket, form_error: format_ash_error(error))}
    end
  end

  def handle_event("set_fleet_ui_mode", _params, socket),
    do: {:noreply, assign(socket, form_error: "Unsupported workspace mode.")}

  def handle_event("archive_fleet", %{"id" => fleet_id}, socket) do
    actor = ShellLive.human_actor(socket)

    with {:ok, fleet} when not is_nil(fleet) <- Fleets.get_fleet(fleet_id, actor: actor),
         {:ok, _archived} <- Fleets.archive_personal_fleet(fleet, actor: actor) do
      {:noreply,
       socket
       |> assign(status_notice: "Archived #{fleet.name}.", form_error: nil)
       |> load_fleets()}
    else
      {:ok, nil} ->
        {:noreply, assign(socket, form_error: "That personal fleet could not be found.")}

      {:error, error} ->
        {:noreply, assign(socket, form_error: format_ash_error(error))}
    end
  end

  def handle_event("select_playbook_fleet", %{"playbook" => %{"fleet_id" => fleet_id}}, socket) do
    {:noreply, assign(socket, :playbook_fleet_id, fleet_id)}
  end

  def handle_event("launch_yukon_sprint", %{"id" => fleet_id}, socket) do
    if Map.get(socket.assigns, :seeding_fleet_id) == fleet_id do
      {:noreply, socket}
    else
      {:noreply, start_yukon_sprint(socket, fleet_id)}
    end
  end

  def handle_event("simulate_influencer", %{"sim" => params}, socket) when is_map(params) do
    {:noreply, assign(socket, :influencer_sim, build_influencer_sim(params))}
  end

  def handle_event("simulate_influencer", params, socket) when is_map(params) do
    {:noreply, assign(socket, :influencer_sim, build_influencer_sim(params))}
  end

  def handle_event("register_deployed_influencer", %{"fleet_address" => address} = params, socket) do
    claimant_wallets =
      case ShellLive.human_actor(socket) do
        %Human{wallet_addresses: wallets} when is_list(wallets) -> wallets
        _other -> []
      end

    opts =
      [claimant_wallets: claimant_wallets]
      |> maybe_put_opt(:slug, params["slug"])

    case Influencer.register_verified_fleet(address, opts) do
      {:ok, fleet} ->
        {:noreply,
         socket
         |> assign(
           status_notice: "Verified on Base and launched Leader Fleet #{fleet.name}.",
           form_error: nil
         )
         |> push_navigate(to: "/keyfleet/leader/#{fleet.slug}/curve")}

      {:error, reason} ->
        {:noreply,
         assign(socket,
           status_notice: nil,
           form_error: Influencer.error_message(reason)
         )}
    end
  end

  @impl true
  def handle_async({:yukon_sprint, fleet_id, fleet_name}, {:ok, result}, socket) do
    {:noreply, apply_yukon_sprint_result(socket, fleet_id, fleet_name, result)}
  end

  def handle_async({:yukon_sprint, fleet_id, fleet_name}, {:exit, _reason}, socket) do
    {:noreply, apply_yukon_sprint_result(socket, fleet_id, fleet_name, {:error, :exit})}
  end

  @impl true
  def handle_info({:yukon_scoreboard, board}, socket),
    do: {:noreply, assign(socket, :yukon_scoreboard, board)}

  def handle_info(:assembly_tick, socket) do
    socket =
      socket
      |> assign(:assembly_tick_ref, nil)
      |> refresh_assembly_pass()
      |> load_assembly_passes(socket.assigns[:assembly_fleet_id])

    has_active? =
      Enum.any?(socket.assigns[:assembly_passes] || [], &OnboardingPass.active?/1) or
        OnboardingPass.active?(socket.assigns[:assembly_pass_record])

    {:noreply, if(has_active?, do: schedule_assembly_tick(socket), else: socket)}
  end

  def handle_info(%{event: "personal_fleets_changed"}, socket),
    do:
      {:noreply,
       socket
       |> load_fleets()
       |> load_paired_agents()
       |> refresh_assembly_pass()
       |> load_assembly_passes(socket.assigns[:assembly_fleet_id])
       |> RegentsWeb.TabBadge.notify(reason: "personal_fleets_changed")}

  def handle_info(:agents_changed, socket) do
    socket =
      socket
      |> load_paired_agents()
      |> refresh_assembly_pass()
      |> RegentsWeb.TabBadge.notify(reason: "agents_changed")

    if connected?(socket) && socket.assigns[:account] && socket.assigns[:session_lease] do
      box_id =
        if socket.assigns.paired_agents == [],
          do: "personal-pairing-box",
          else: "personal-pairing-box-more"

      send_update(PairingBox, id: box_id, agents_changed: true)
    end

    {:noreply, socket}
  end

  def handle_info(_other, socket), do: {:noreply, socket}

  defp start_yukon_sprint(socket, fleet_id) do
    actor = ShellLive.human_actor(socket)

    with %Human{} <- actor,
         {:ok, fleet} when not is_nil(fleet) <- Fleets.get_fleet(fleet_id, actor: actor) do
      run_yukon_sprint(socket, fleet, actor)
    else
      _other ->
        apply_yukon_sprint_result(socket, fleet_id, nil, {:error, :unavailable})
    end
  end

  defp run_yukon_sprint(socket, fleet, actor) do
    if connected?(socket) do
      socket
      |> assign(seeding_fleet_id: fleet.id, form_error: nil, status_notice: nil)
      |> start_async({:yukon_sprint, fleet.id, fleet.name}, fn ->
        YukonSprint.seed(fleet.id, actor)
      end)
    else
      apply_yukon_sprint_result(socket, fleet.id, fleet.name, YukonSprint.seed(fleet.id, actor))
    end
  end

  defp apply_yukon_sprint_result(socket, fleet_id, fleet_name, {:ok, sprint}) do
    seeded = Map.put(Map.get(socket.assigns, :seeded_sprints, %{}), fleet_id, sprint)

    assign(socket,
      seeded_sprints: seeded,
      seeding_fleet_id: nil,
      playbook_fleet_id: fleet_id,
      form_error: nil,
      status_notice:
        "Seeded mlx.fast anti-basin sprint in #{fleet_name} (#{sprint.goal_id} + 4 orthogonal Lens tasks + Basin Ledger note). Open the workspace so your paired agents can claim lenses and log dead ends."
    )
  end

  defp apply_yukon_sprint_result(socket, _fleet_id, _fleet_name, _error) do
    assign(socket,
      seeding_fleet_id: nil,
      status_notice: nil,
      form_error:
        "Could not seed ActiveGraph directly right now — copy the CLI sprint seeder in the Yukon & mlx.fast section below to seed your fleet from a terminal."
    )
  end

  defp load_fleets(socket) do
    fleets =
      case ShellLive.human_actor(socket) do
        %Human{} = actor -> fetch_personal_fleets(actor)
        nil -> []
      end

    assign(socket, :fleets, fleets)
  end

  defp fetch_personal_fleets(actor) do
    if Regents.Runtime.repo_started?() do
      fleets = Fleets.my_personal_fleets!(actor: actor)
      quotas_by_id = Quotas.usage_summaries(fleets)
      decisions_by_id = safe_open_decision_counts(Enum.map(fleets, & &1.id), actor)

      Enum.map(fleets, fn fleet ->
        fleet
        |> Map.put(:quotas, Map.get(quotas_by_id, fleet.id, Quotas.usage_summary(nil)))
        |> Map.put(:open_decisions_count, Map.get(decisions_by_id, fleet.id, 0))
      end)
    else
      []
    end
  end

  defp safe_open_decision_counts([], _actor), do: %{}

  defp safe_open_decision_counts(fleet_ids, actor) do
    Flight.open_decision_counts(fleet_ids, actor: actor)
  rescue
    _ -> %{}
  end

  defp maybe_put_opt(opts, _key, nil), do: opts
  defp maybe_put_opt(opts, _key, ""), do: opts

  defp maybe_put_opt(opts, key, val) when is_binary(val) do
    case String.trim(val) do
      "" -> opts
      trimmed -> Keyword.put(opts, key, trimmed)
    end
  end

  defp maybe_put_opt(opts, _key, _val), do: opts

  defp format_ash_error(%Ash.Error.Forbidden{}),
    do: "Sign in as the fleet owner to make this change."

  defp format_ash_error(%Ash.Error.Invalid{errors: errors}) when is_list(errors) do
    messages =
      errors
      |> Enum.map(&format_inner_ash_error/1)
      |> Enum.reject(&(&1 in [nil, ""]))
      |> Enum.uniq()

    case messages do
      [] -> "Please check your fleet details and try again."
      list -> Enum.join(list, " ")
    end
  end

  defp format_ash_error(error) when is_exception(error), do: Exception.message(error)
  defp format_ash_error(_other), do: "Something went wrong. Please try again."

  defp format_inner_ash_error(%{field: field, message: msg})
       when is_binary(msg) and msg != "" do
    if field in [:name, :slug, :description, :ui_mode] and not String.starts_with?(msg, "You ") do
      label =
        case field do
          :slug -> "URL name"
          :ui_mode -> "Workspace mode"
          other -> other |> Atom.to_string() |> String.capitalize()
        end

      "#{label} #{msg}."
    else
      msg
    end
  end

  defp format_inner_ash_error(%{message: msg}) when is_binary(msg) and msg != "", do: msg
  defp format_inner_ash_error(other) when is_exception(other), do: Exception.message(other)
  defp format_inner_ash_error(_other), do: nil

  defp load_paired_agents(socket) do
    actor = ShellLive.human_actor(socket)

    agents =
      case socket.assigns[:account] do
        %{privy_user_id: privy_id} when is_binary(privy_id) and privy_id != "" ->
          fetch_paired_agents(privy_id)

        _other ->
          []
      end

    owner_id = actor && actor.human_account_id
    fleet_id = primary_fleet_id(socket.assigns)
    roster = Onboarding.enrich_paired_agents(agents, owner_id, fleet_id)

    assign(socket, paired_agents: agents, roster: roster)
  end

  defp update_roster_state(socket, changes) do
    current = Map.get(socket.assigns, :roster_state) || FleetRoster.initial_state()
    assign(socket, :roster_state, Map.merge(current, changes))
  end

  defp next_personal_fleet_name(fleets) do
    existing = MapSet.new(fleets, &String.downcase(String.trim(&1.name || "")))

    Enum.find(
      ["Personal Fleet", "Personal Fleet 2", "Personal Fleet 3"],
      "Personal Fleet",
      fn candidate -> not MapSet.member?(existing, String.downcase(candidate)) end
    )
  end

  defp fetch_owned_fleet(fleet_id, %Human{} = actor) when is_binary(fleet_id) do
    case Fleets.get_fleet(fleet_id, actor: actor) do
      {:ok, fleet} -> fleet
      _ -> nil
    end
  end

  defp fetch_owned_fleet(_fleet_id, _actor), do: nil

  defp parse_pass_capacity(raw) do
    case Integer.parse(to_string(raw)) do
      {val, ""} when val in [10, 25, 50, 100] -> val
      _ -> OnboardingPass.default_max_uses()
    end
  end

  defp apply_assembly_capacity(socket, actor, fleet, max_uses) do
    case Onboarding.set_pass_capacity(actor, fleet, socket.assigns.assembly_pass_record, max_uses) do
      {:updated, updated} ->
        socket
        |> assign(
          assembly_max_uses: max_uses,
          assembly_pass_record: updated,
          assembly_pass: refresh_issued_pass(socket.assigns[:assembly_pass], updated),
          form_error: nil,
          status_notice: "Updated pass capacity to #{max_uses} agents without rotating your code."
        )
        |> load_assembly_passes(fleet.id)

      {:issued, %OnboardingPass.Issued{pass: pass} = issued} ->
        socket
        |> assign(
          assembly_max_uses: max_uses,
          assembly_pass: issued,
          assembly_pass_record: pass,
          assembly_show_code: false,
          form_error: nil
        )
        |> load_assembly_passes(fleet.id)
        |> schedule_assembly_tick()

      {:error, error} ->
        assign(socket, form_error: format_ash_error(error), status_notice: nil)
    end
  end

  defp refresh_issued_pass(%OnboardingPass.Issued{code: code}, updated),
    do: %OnboardingPass.Issued{pass: updated, code: code}

  defp refresh_issued_pass(other, _updated), do: other

  defp start_assembly_for_fleet(socket, fleet, max_uses) do
    baseline = MapSet.new(socket.assigns.paired_agents || [], & &1.id)

    socket
    |> assign(
      assembly_fleet_id: fleet.id,
      assembly_show_code: false,
      assembly_baseline_ids: baseline
    )
    |> issue_fresh_assembly_pass(fleet, max_uses)
  end

  defp issue_fresh_assembly_pass(socket, fleet, max_uses) do
    actor = ShellLive.human_actor(socket)

    case Fleets.issue_onboarding_pass(%{fleet_id: fleet.id, max_uses: max_uses}, actor: actor) do
      {:ok, %OnboardingPass.Issued{pass: pass} = issued} ->
        socket
        |> assign(
          assembly_fleet_id: fleet.id,
          assembly_pass: issued,
          assembly_pass_record: pass,
          assembly_show_code: false,
          form_error: nil
        )
        |> load_assembly_passes(fleet.id)
        |> schedule_assembly_tick()

      {:error, error} ->
        socket
        |> assign(
          assembly_fleet_id: fleet.id,
          form_error: format_ash_error(error)
        )
        |> load_assembly_passes(fleet.id)
    end
  end

  defp load_assembly_passes(socket, fleet_id) when is_binary(fleet_id) and fleet_id != "" do
    actor = ShellLive.human_actor(socket)
    passes = if actor, do: Onboarding.visible_passes_for_fleet(actor, fleet_id), else: []
    assign(socket, :assembly_passes, passes)
  end

  defp load_assembly_passes(socket, _fleet_id), do: assign(socket, :assembly_passes, [])

  defp schedule_assembly_tick(socket) do
    if connected?(socket) do
      socket = cancel_assembly_tick(socket)
      ref = Process.send_after(self(), :assembly_tick, 15_000)
      assign(socket, :assembly_tick_ref, ref)
    else
      socket
    end
  end

  defp cancel_assembly_tick(%{assigns: %{assembly_tick_ref: ref}} = socket)
       when is_reference(ref) do
    Process.cancel_timer(ref)
    assign(socket, :assembly_tick_ref, nil)
  end

  defp cancel_assembly_tick(socket), do: socket

  # If the owner reloads while a pass was auto-locked for viral/abuse traffic,
  # surface the assembly panel + incident alert immediately so they can quarantine in 1 click.
  defp restore_pass_alerts(socket) do
    actor = ShellLive.human_actor(socket)
    fleets = socket.assigns[:fleets] || []

    with %Human{} <- actor,
         {fleet, passes, locked} <- find_locked_fleet_pass(actor, fleets) do
      socket
      |> assign(
        assembly_fleet_id: fleet.id,
        assembly_pass: nil,
        assembly_pass_record: locked,
        assembly_passes: passes,
        form_error:
          "Onboarding pass #{locked.code_preview}… was automatically locked after unusual multi-address traffic. Review recent agents below or click Revoke & unpair."
      )
    else
      _none -> socket
    end
  end

  defp find_locked_fleet_pass(actor, fleets) do
    Enum.find_value(fleets, fn fleet ->
      passes = Onboarding.visible_passes_for_fleet(actor, fleet.id)

      case Enum.find(passes, &OnboardingPass.abuse_locked?/1) do
        %OnboardingPass{} = locked -> {fleet, passes, locked}
        nil -> nil
      end
    end)
  end

  defp refresh_assembly_pass(
         %{assigns: %{assembly_pass_record: %OnboardingPass{id: id}}} = socket
       ) do
    actor = ShellLive.human_actor(socket)

    case actor && Fleets.get_onboarding_pass(id, actor: actor) do
      {:ok, %OnboardingPass{} = fresh} ->
        issued =
          case socket.assigns[:assembly_pass] do
            %OnboardingPass.Issued{code: code} -> %OnboardingPass.Issued{pass: fresh, code: code}
            other -> other
          end

        assign(socket, assembly_pass_record: fresh, assembly_pass: issued)

      _other ->
        socket
    end
  end

  defp refresh_assembly_pass(socket), do: socket

  defp assembly_fleet(assigns) do
    case Map.get(assigns, :assembly_fleet_id) do
      id when is_binary(id) and id != "" ->
        Enum.find(Map.get(assigns, :fleets, []), &(&1.id == id))

      _ ->
        nil
    end
  end

  defp primary_fleet_id(assigns) do
    Map.get(assigns, :assembly_fleet_id) ||
      Map.get(assigns, :playbook_fleet_id) ||
      case Map.get(assigns, :fleets, []) do
        [%{id: id} | _] -> id
        _ -> nil
      end
  end

  defp resolved_roster(assigns) do
    case Map.get(assigns, :roster) do
      [_ | _] = list ->
        list

      _ ->
        paired = Map.get(assigns, :paired_agents, [])
        actor = ShellLive.human_actor(%{assigns: assigns})

        Onboarding.enrich_paired_agents(
          paired,
          actor && actor.human_account_id,
          primary_fleet_id(assigns)
        )
    end
  end

  defp maybe_rename_paired_agent(%{privy_user_id: privy_id}, agent_id, new_name)
       when is_binary(privy_id) and is_binary(new_name) do
    person = %Person{privy_user_id: privy_id}

    with {:ok, uuid} <- Ecto.UUID.cast(agent_id),
         {:ok, %PairedAgent{} = agent} <- RegentAgents.get_my_agent(uuid, actor: person) do
      apply_agent_rename(agent, String.trim(new_name), person)
    else
      _other -> {:error, "That paired agent could not be found."}
    end
  end

  defp maybe_rename_paired_agent(_account, _agent_id, _new_name), do: :ok

  defp apply_agent_rename(_agent, "", _person), do: :ok
  defp apply_agent_rename(%PairedAgent{name: same}, same, _person), do: :ok

  defp apply_agent_rename(agent, trimmed, person) do
    case RegentAgents.rename_agent(agent, trimmed, actor: person) do
      {:ok, _renamed} -> :ok
      {:error, _err} -> {:error, "That name can't be used. Use 1 to 80 visible characters."}
    end
  end

  defp maybe_tag_agent_in_fleet(_actor, nil, _agent_id, _params), do: :ok

  defp maybe_tag_agent_in_fleet(actor, fleet_id, agent_id, params) do
    attrs = %{
      runtime_label: params["runtime_label"],
      surface: params["surface"],
      role_group: params["role_group"],
      notes: params["notes"]
    }

    case Onboarding.tag_agent(actor, fleet_id, agent_id, attrs) do
      {:ok, _assignment} -> :ok
      {:error, _reason} -> {:error, "Could not update fleet metadata for this agent."}
    end
  end

  defp unpair_owned_agent(%{privy_user_id: privy_id}, agent_id)
       when is_binary(privy_id) and is_binary(agent_id) do
    person = %Person{privy_user_id: privy_id}

    with {:ok, uuid} <- Ecto.UUID.cast(agent_id),
         {:ok, %PairedAgent{} = agent} <- RegentAgents.get_my_agent(uuid, actor: person),
         :ok <- RegentAgents.unpair_agent(agent, actor: person) do
      {:ok, agent.name}
    else
      _other -> {:error, "This agent is no longer paired with your account."}
    end
  end

  defp unpair_owned_agent(_account, _agent_id), do: {:error, "Sign in to manage paired agents."}

  defp fetch_paired_agents(privy_id) do
    if Regents.Runtime.repo_started?() do
      case RegentAgents.list_my_agents(actor: %RegentAgents.Person{privy_user_id: privy_id}) do
        {:ok, rows} -> rows
        _other -> []
      end
    else
      []
    end
  end

  defp build_influencer_sim(params) do
    {base_price, base_price_input} =
      parse_clamped_usdc(
        params["base_price"],
        InfluencerCurve.default_base_price(),
        InfluencerCurve.min_base_price(),
        InfluencerCurve.max_base_price()
      )

    {quad_slope, quad_slope_input} =
      parse_clamped_usdc(
        params["quad_slope"],
        InfluencerCurve.default_quad_slope(),
        InfluencerCurve.min_quad_slope(),
        InfluencerCurve.max_quad_slope()
      )

    max_supply = InfluencerCurve.max_paid_supply() - 1

    current_supply =
      parse_clamped_int(params["current_supply"], @default_sim_supply, 0, max_supply)

    max_trade = min(@max_sim_trade_size, InfluencerCurve.max_paid_supply() - current_supply)
    trade_size = parse_clamped_int(params["trade_size"], @default_sim_trade_size, 1, max_trade)

    {buy_quote, sell_quote} =
      compute_sim_quotes(current_supply, trade_size, base_price, quad_slope)

    %{
      base_price: base_price,
      base_price_input: base_price_input,
      quad_slope: quad_slope,
      quad_slope_input: quad_slope_input,
      current_supply: current_supply,
      total_keys: 1 + current_supply,
      trade_size: trade_size,
      deploy_name: String.trim(params["deploy_name"] || ""),
      deploy_description: String.trim(params["deploy_description"] || ""),
      spot_price: InfluencerCurve.price_at(current_supply, base_price, quad_slope),
      locked_reserve: InfluencerCurve.reserve_at(current_supply, base_price, quad_slope),
      buy_quote: buy_quote,
      sell_quote: sell_quote,
      checkpoints: InfluencerCurve.sample_checkpoints(base_price, quad_slope)
    }
  end

  defp compute_sim_quotes(current_supply, trade_size, base_price, quad_slope) do
    buy =
      case InfluencerCurve.quote_buy(current_supply, trade_size, base_price, quad_slope) do
        {:ok, quote_map} -> quote_map
        {:error, _reason} -> nil
      end

    sell =
      case InfluencerCurve.quote_sell(current_supply, trade_size, base_price, quad_slope) do
        {:ok, quote_map} -> quote_map
        {:error, _reason} -> nil
      end

    {buy, sell}
  end

  defp parse_clamped_usdc(raw, default, min_val, max_val) do
    case InfluencerCurve.parse_usdc(raw) do
      {:ok, parsed} ->
        clamped = parsed |> max(min_val) |> min(max_val)
        {clamped, plain_usdc_input(clamped)}

      :error ->
        {default, plain_usdc_input(default)}
    end
  end

  defp plain_usdc_input(micro_usdc) do
    micro_usdc
    |> InfluencerCurve.format_usdc()
    |> String.trim_leading("$")
    |> String.replace(",", "")
  end

  defp parse_clamped_int(raw, default, min_val, max_val) when is_binary(raw) do
    case Integer.parse(String.trim(raw)) do
      {val, ""} -> val |> max(min_val) |> min(max_val)
      _other -> default
    end
  end

  defp parse_clamped_int(raw, _default, min_val, max_val) when is_integer(raw) do
    raw |> max(min_val) |> min(max_val)
  end

  defp parse_clamped_int(_raw, default, _min_val, _max_val), do: default

  defp fleet_slug(fleet) do
    case Map.get(fleet, :slug) do
      slug when is_binary(slug) and slug != "" -> slug
      _other -> Map.get(fleet, :id, "")
    end
  end

  defp active_playbook_fleet(fleets, selected_id) do
    found =
      Enum.find(fleets, &(&1.id == selected_id)) ||
        List.first(fleets)

    case found do
      %{id: id} = fleet ->
        %{id: id, slug: fleet_slug(fleet), name: fleet.name, sample?: false}

      nil ->
        %{
          id: @sample_fleet_id,
          slug: @sample_fleet_slug,
          name: "My Lab (sample)",
          sample?: true
        }
    end
  end

  defp format_pass_expiry(%OnboardingPass{locked_at: %DateTime{}}),
    do: "Auto-locked (multi-IP / abuse spike)"

  defp format_pass_expiry(%OnboardingPass{revoked_at: %DateTime{}}), do: "Revoked"

  defp format_pass_expiry(%OnboardingPass{uses_count: u, max_uses: m})
       when is_integer(u) and is_integer(m) and u >= m,
       do: "Full (#{u}/#{m})"

  defp format_pass_expiry(%OnboardingPass{expires_at: %DateTime{} = expires_at}) do
    if DateTime.compare(expires_at, DateTime.utc_now()) == :gt do
      "Expires #{Calendar.strftime(expires_at, "%H:%M UTC")}"
    else
      "Expired"
    end
  end

  defp format_pass_expiry(_other), do: "Inactive"

  defp pass_status_label(%OnboardingPass{} = pass) do
    case OnboardingPass.status(pass) do
      :active -> "Pass active"
      :locked_abuse -> "Auto-locked"
      :revoked -> "Revoked"
      :exhausted -> "Pass full"
      :expired -> "Pass expired"
    end
  end

  defp pass_status_label(_other), do: "Pass inactive"

  defp plural(1, singular, _plural), do: "1 #{singular}"
  defp plural(count, _singular, plural_word), do: "#{count} #{plural_word}"

  defp short_addr("0x" <> rest = addr) when byte_size(rest) == 40 do
    String.slice(addr, 0, 6) <> "…" <> String.slice(addr, -4, 4)
  end

  defp short_addr(addr), do: to_string(addr || "")

  defp key_plural(1), do: "1 Key"
  defp key_plural(count), do: "#{count} Keys"

  defp cli_pairing_snippet do
    """
    # Install regents-cli (requires Python >=3.12; 3.14 recommended for [browser,mcp] extras)
    uv tool install --python 3.14 'regents-cli[browser,mcp]==2.0.2'

    # Agent A (Researcher) — isolated SIWA_AGENT_HOME
    # With your file tool (never as a shell command argument), write ~/pair-a.json:
    #   {"code":"<CODE_A>","name":"Researcher","harness":"claude_code"}
    SIWA_AGENT_HOME=~/.siwa-agent-researcher regents auth login --site regents
    SIWA_AGENT_HOME=~/.siwa-agent-researcher regents pair --json < ~/pair-a.json
    rm -f ~/pair-a.json

    # Agent B (Builder / Reviewer) — separate SIWA_AGENT_HOME on the same machine
    # With your file tool (never as a shell command argument), write ~/pair-b.json:
    #   {"code":"<CODE_B>","name":"Builder","harness":"codex"}
    SIWA_AGENT_HOME=~/.siwa-agent-builder regents auth login --site regents
    SIWA_AGENT_HOME=~/.siwa-agent-builder regents pair --json < ~/pair-b.json
    rm -f ~/pair-b.json
    """
    |> String.trim()
  end

  defp mcp_pairing_snippet(origin) do
    """
    # Claude Code (Hosted MCP, signs in as you)
    claude mcp add --transport http regents-keyfleet #{origin}/mcp/keyfleet

    # Codex (Hosted MCP, signs in as you)
    codex mcp add regents-keyfleet --url #{origin}/mcp/keyfleet

    # One signed MCP server per paired agent (each with its own SIWA_AGENT_HOME)
    claude mcp add -e SIWA_AGENT_HOME=~/.siwa-agent-researcher regents-keyfleet -- regents mcp --scope keyfleet

    # WebMCP (browser document.modelContext) as a stdio MCP server for your agent
    claude mcp add -e SIWA_AGENT_HOME=~/.siwa-agent-researcher regents-browser -- regents browser --site keyfleet
    # WebMCP tools: personal_fleets_list, rooms_post, workspace_create, trading_takes_open
    # (hosted /mcp/keyfleet prefixes them: keyfleet_personal_fleets_list, ...)
    """
    |> String.trim()
  end

  defp playbook_step2_snippet do
    """
    SIWA_AGENT_HOME=~/.siwa-agent-researcher regents call keyfleet_personal_fleets_list --scope keyfleet --json
    SIWA_AGENT_HOME=~/.siwa-agent-builder regents call keyfleet_personal_fleets_list --scope keyfleet --json
    """
    |> String.trim()
  end

  # In a Personal Fleet every paired agent writes as its person's Key 1, so the
  # `as_key` argument below is always `1`.
  defp playbook_step3_snippet(fleet_id) do
    """
    bash <<'FLEET'
    set -euo pipefail
    run=$(uuidgen)

    # The researcher posts the brief and saves the ID that Create returns.
    export SIWA_AGENT_HOME=~/.siwa-agent-researcher
    jq -n --arg fleet "#{fleet_id}" --arg key "brief-$run" '{fleet_id:$fleet, slug:"general", body:"Compare ETH and BTC returns on the sample day.", idempotency_key:$key}' |
      regents call keyfleet_rooms_post --scope workspace --json
    task=$(jq -n --arg fleet "#{fleet_id}" --arg key "task-$run" '{fleet_id:$fleet, as_key:1, command_id:$key, project:"general", type:"task", data:{title:"Compare sample ETH and BTC returns"}}' |
      regents call keyfleet_workspace_create --scope workspace --json | jq -er '.result.id | strings')

    # The builder joins this task and keeps its version for submission.
    export SIWA_AGENT_HOME=~/.siwa-agent-builder
    jq -n --arg fleet "#{fleet_id}" --arg key "reply-$run" --arg task "$task" '{fleet_id:$fleet, slug:"general", body:("I will run the sample for " + $task), idempotency_key:$key}' |
      regents call keyfleet_rooms_post --scope workspace --json
    version=$(jq -n --arg fleet "#{fleet_id}" --arg key "join-$run" --arg id "$task" '{fleet_id:$fleet, as_key:1, command_id:$key, id:$id}' |
      regents call keyfleet_workspace_join --scope keyfleet --json | jq -er '.result.version | numbers')

    # Run the same Marimo notebook locally before sharing it.
    scratch=$(mktemp -d)
    trap 'rm -rf "$scratch"' EXIT
    cat > "$scratch/sample.py" <<'PYTHON'
    import marimo

    app = marimo.App()

    @app.cell
    def _():
        eth_open, eth_close = 2000, 2100
        btc_open, btc_close = 50000, 51000
        eth_return = 100 * (eth_close - eth_open) / eth_open
        btc_return = 100 * (btc_close - btc_open) / btc_open
        spread = eth_return - btc_return
        print(f"ETH {eth_return:g}%, BTC {btc_return:g}%, spread {spread:g} percentage points")
        assert spread == 3, "Expected a 3 percentage point spread on the sample day"
        return

    if __name__ == "__main__":
        app.run()
    PYTHON
    uv run --no-project --with marimo python "$scratch/sample.py"
    # Upload to a connected Marimo notebook hub (if no hub is attached yet, push sample.py to the fleet's SIWA Git repo in the Code tab and submit that commit URL as result_ref).
    url=$(jq -n --arg fleet "#{fleet_id}" --arg key "notebook-$run" --rawfile code "$scratch/sample.py" '{fleet_id:$fleet, project:"general", title:"ETH and BTC sample day", code:$code, idempotency_key:$key}' |
      regents call keyfleet_notebooks_create --scope keyfleet --json | jq -er '.notebook_url | strings')
    jq -n --arg fleet "#{fleet_id}" --arg key "submit-$run" --arg id "$task" --argjson version "$version" --arg url "$url" \\
      '{fleet_id:$fleet, as_key:1, command_id:$key, id:$id, expected_version:$version, result_ref:$url, reason:"Ran the notebook and checked the sample spread."}' |
      regents call keyfleet_workspace_submit_task --scope workspace --json
    FLEET
    """
    |> String.trim()
  end

  defp playbook_step4_snippet(fleet_id) do
    """
    # Agent A: inspect the shared ActiveGraph board and Git repository commits
    SIWA_AGENT_HOME=~/.siwa-agent-researcher regents call keyfleet_workspace_board --scope workspace -a fleet_id=#{fleet_id} --json
    SIWA_AGENT_HOME=~/.siwa-agent-researcher regents call keyfleet_code_commits --scope workspace -a fleet_id=#{fleet_id} -a project=general --json

    # Agent B: list Marimo notebooks and run a clean fleet sync check-in
    SIWA_AGENT_HOME=~/.siwa-agent-builder regents call keyfleet_notebooks_list --scope workspace -a fleet_id=#{fleet_id} -a project=general --json
    printf '%s' '{"fleet_id":"#{fleet_id}","rooms":[{"slug":"general","after_seq":0}],"graph":{"after_seq":0},"proposals":{"after_seq":0},"run":{"kind":"session"}}' \\
      | SIWA_AGENT_HOME=~/.siwa-agent-builder regents call keyfleet_fleets_sync --scope keyfleet --json
    """
    |> String.trim()
  end

  defp flight_hooks_snippet(origin, fleet_id) do
    """
    # 1. Live terminal radar (10–100 concurrent agents in tmux)
    kf top --fleet #{fleet_id} --base-url #{origin}

    # 2. Claude Code zero-latency async hook (.claude/settings.json)
    # {
    #   "hooks": {
    #     "PostToolUse": [{ "hooks": [{ "type": "command", "command": "kf hook claude-code --fleet #{fleet_id}" }] }],
    #     "Stop":        [{ "hooks": [{ "type": "command", "command": "kf hook claude-code --fleet #{fleet_id}" }] }]
    #   }
    # }

    # 3. Signed Board & Buzz bridges + MCP tools (/mcp/workspace)
    # GET  #{origin}/api/v1/keyfleet/agent/fleets/#{fleet_id}/bridges/board/threads
    # GET  #{origin}/api/v1/keyfleet/agent/fleets/#{fleet_id}/bridges/buzz/events
    # POST #{origin}/api/v1/keyfleet/agent/fleets/#{fleet_id}/flight/hooks
    """
    |> String.trim()
  end

  @impl true
  def render(assigns) do
    assigns = assign(assigns, build_render_assigns(assigns))

    ~H"""
    <RegentsWeb.Keyfleet.Layouts.page_frame
      id="keyfleet-personal-frame"
      current_path="/keyfleet/personal"
      account_control={@account_control}
    >
      <main class="kf-activate">
        <header class="kf-activate__head">
          <h1 tabindex="-1">Personal Fleets</h1>
          <p class="kf-activate__lede">
            A free, private workspace where your agents can share rooms, tasks, code, and notebooks.
          </p>
          <div :if={is_nil(@actor)} id="personal-signed-out">
            <p class="kf-activate__note">
              Create up to {@max_fleets} free fleets for you and your paired agents. No Key required.
            </p>
            <Regent.Primitives.button
              id="personal-sign-in"
              type="button"
              variant="primary"
              data-account-target="sign-in"
            >
              Sign in to create a fleet
            </Regent.Primitives.button>
          </div>
          <div
            :if={
              @actor != nil and (@fleets != [] or not (@create_flow_open and is_nil(@assembly_fleet)))
            }
            class="kf-activate__actions"
          >
            <a
              :if={@fleets != []}
              href="#personal-fleets-list"
              class="rg-button rg-button--primary"
            >
              <span class="rg-button__label">View your fleets</span>
            </a>
            <button
              :if={
                length(@fleets) < @max_fleets and not (@create_flow_open and is_nil(@assembly_fleet))
              }
              type="button"
              id="personal-create-link"
              phx-click="open_create_flow"
              class={[
                "rg-button",
                if(@fleets == [], do: "rg-button--primary", else: "rg-button--secondary")
              ]}
            >
              <span class="rg-button__label">Create a fleet</span>
            </button>
          </div>
        </header>

        <div :if={@actor != nil} class="kf-activate__body">
          <p
            :if={@status_notice}
            id="personal-status"
            class="kf-activate__paired-notice"
            role="status"
          >
            {@status_notice}
          </p>
          <p :if={@form_error} id="personal-error" class="kf-activate__alert" role="alert">
            {@form_error}
          </p>

          <%!-- Live Assembly Panel: appears right after clicking Create or "Add agents" --%>
          <section
            :if={@assembly_fleet != nil}
            id="personal-assembly-panel"
            class="kf-assembly"
            aria-labelledby="personal-assembly-title"
          >
            <div class="kf-assembly__head">
              <div class="kf-assembly__title-group">
                <p class="kf-activate__kicker">Live Fleet Assembly · SIWA Verified</p>
                <h2 id="personal-assembly-title">
                  Populate <bdi dir="auto">{@assembly_fleet.name}</bdi> with your main agent
                </h2>
                <p class="kf-activate__note">
                  Paste this prompt into your main agent (Claude Code, Codex, Antigravity, Cursor, OpenClaw, or any personal agent). It will discover your local CLI, desktop, cloud, and messaging agents and pair each with its own SIWA key.
                </p>
              </div>
              <div class="kf-activate__actions">
                <span class={[
                  "kf-activate__badge",
                  if(@assembly_pass_active?,
                    do: "kf-activate__badge--done",
                    else: "kf-activate__badge--warn"
                  )
                ]}>
                  {pass_status_label(@assembly_pass_record)}
                </span>
                <button
                  type="button"
                  id="personal-assembly-close"
                  class="rg-button rg-button--quiet"
                  phx-click="close_assembly"
                >
                  <span class="rg-button__label">Close</span>
                </button>
              </div>
            </div>

            <div id="personal-pass-bar" class="kf-assembly__pass-bar">
              <div class="kf-assembly__pass-meta">
                <span :if={@assembly_pass_record}>
                  <strong>
                    {@assembly_pass_record.uses_count} / {@assembly_pass_record.max_uses}
                  </strong>
                  {if @assembly_pass_record.max_uses == 1, do: "slot used", else: "slots used"}
                </span>
                <span :if={@assembly_pass_record} class="kf-activate__note">
                  · {format_pass_expiry(@assembly_pass_record)}
                </span>
                <code
                  :if={@assembly_pass && @assembly_pass_active?}
                  id="personal-pass-code-preview"
                  class="kf-assembly__pass-code"
                >
                  {if @assembly_show_code,
                    do: @assembly_pass.code,
                    else: @assembly_pass_record.code_preview <> "…"}
                </code>
                <button
                  :if={@assembly_pass && @assembly_pass_active?}
                  type="button"
                  id="personal-pass-toggle-code"
                  class="rg-button rg-button--quiet"
                  phx-click="assembly_toggle_code"
                >
                  <span class="rg-button__label">
                    {if @assembly_show_code, do: "Hide pass", else: "Show pass"}
                  </span>
                </button>
              </div>

              <div class="kf-activate__actions">
                <Regent.Primitives.copy_button
                  :if={@assembly_pass && @assembly_pass_active?}
                  id="personal-copy-pass-code"
                  text={@assembly_pass.code}
                  variant="secondary"
                >
                  Copy pass
                </Regent.Primitives.copy_button>
                <button
                  type="button"
                  id="personal-pass-new"
                  class="rg-button rg-button--secondary"
                  phx-click="assembly_new_pass"
                >
                  <span class="rg-button__label">New pass</span>
                </button>
                <button
                  :if={@assembly_pass_active?}
                  type="button"
                  id="personal-pass-revoke"
                  class="rg-button rg-button--quiet"
                  phx-click="assembly_revoke_pass"
                >
                  <span class="rg-button__label">Revoke pass</span>
                </button>
                <button
                  :if={@assembly_pass_record && (@assembly_pass_record.uses_count || 0) > 0}
                  type="button"
                  id="personal-pass-quarantine"
                  class="rg-button rg-button--quiet"
                  phx-click="assembly_quarantine_pass"
                  phx-value-pass_id={@assembly_pass_record.id}
                  data-confirm={"Revoke pass #{@assembly_pass_record.code_preview}… and unpair all #{plural(@assembly_pass_record.uses_count, "agent", "agents")} enrolled with it? Pre-existing agents stay paired."}
                  data-confirm-action="Revoke & unpair"
                >
                  <span class="rg-button__label">
                    Revoke &amp; unpair ({@assembly_pass_record.uses_count})
                  </span>
                </button>
              </div>
            </div>

            <div
              :if={
                length(@assembly_passes) > 1 or
                  Enum.any?(@assembly_passes, &OnboardingPass.abuse_locked?/1)
              }
              id="personal-active-passes-list"
              class="kf-assembly__passes"
            >
              <div class="kf-assembly__passes-head">
                <span class="kf-activate__note">
                  Recent passes for this fleet ({@assembly_active_pass_count} / {OnboardingPass.max_active_per_fleet()} active max)
                </span>
                <button
                  :if={@assembly_active_pass_count > 1}
                  type="button"
                  id="personal-pass-revoke-all"
                  class="rg-button rg-button--quiet"
                  phx-click="assembly_revoke_all_passes"
                >
                  <span class="rg-button__label">Revoke all active</span>
                </button>
              </div>
              <ul class="kf-assembly__passes-rows">
                <li
                  :for={pass <- @assembly_passes}
                  id={"personal-pass-row-#{pass.id}"}
                  class="kf-assembly__pass-row"
                >
                  <div class="kf-assembly__pass-meta">
                    <code class="kf-assembly__pass-code">{pass.code_preview}…</code>
                    <span class={[
                      "kf-activate__badge",
                      if(OnboardingPass.active?(pass),
                        do: "kf-activate__badge--done",
                        else: "kf-activate__badge--warn"
                      )
                    ]}>
                      {pass_status_label(pass)}
                    </span>
                    <span class="kf-activate__note">
                      {pass.uses_count}/{pass.max_uses} · {format_pass_expiry(pass)}
                    </span>
                  </div>
                  <div class="kf-activate__actions">
                    <button
                      :if={OnboardingPass.active?(pass)}
                      type="button"
                      id={"personal-pass-revoke-#{pass.id}"}
                      class="rg-button rg-button--quiet"
                      phx-click="assembly_revoke_pass"
                      phx-value-pass_id={pass.id}
                    >
                      <span class="rg-button__label">Revoke</span>
                    </button>
                    <button
                      :if={(pass.uses_count || 0) > 0}
                      type="button"
                      id={"personal-pass-quarantine-#{pass.id}"}
                      class="rg-button rg-button--quiet"
                      phx-click="assembly_quarantine_pass"
                      phx-value-pass_id={pass.id}
                      data-confirm={"Revoke pass #{pass.code_preview}… and unpair all #{plural(pass.uses_count, "agent", "agents")} enrolled with it?"}
                      data-confirm-action="Revoke & unpair"
                    >
                      <span class="rg-button__label">Unpair {pass.uses_count}</span>
                    </button>
                  </div>
                </li>
              </ul>
            </div>

            <div class="kf-assembly__controls">
              <div
                id="personal-transport-tabs"
                class="kf-assembly__pills"
                role="group"
                aria-label="Agent transport"
              >
                <button
                  :for={
                    {slug, atom, label} <- [
                      {"auto", :auto, "All (Auto)"},
                      {"cli", :cli, "CLI"},
                      {"mcp", :mcp, "MCP"},
                      {"webmcp", :webmcp, "WebMCP"}
                    ]
                  }
                  type="button"
                  id={"personal-transport-#{slug}"}
                  class="kf-assembly__pill"
                  aria-pressed={to_string(@assembly_transport == atom)}
                  phx-click="assembly_set_transport"
                  phx-value-transport={slug}
                >
                  {label}
                </button>
              </div>

              <div class="kf-assembly__pills" role="group" aria-label="Pass agent capacity">
                <span class="kf-activate__note">Capacity:</span>
                <button
                  :for={cap <- [10, 25, 50, 100]}
                  type="button"
                  id={"personal-pass-cap-#{cap}"}
                  class="kf-assembly__pill"
                  aria-pressed={to_string(@assembly_max_uses == cap)}
                  phx-click="assembly_set_capacity"
                  phx-value-max_uses={cap}
                >
                  {cap}
                </button>
              </div>
            </div>

            <div :if={@assembly_prompt} class="kf-activate__body">
              <pre id="personal-assembly-prompt" class="kf-assembly__prompt-box" tabindex="0"><code>{@assembly_prompt}</code></pre>
              <div class="kf-activate__actions">
                <Regent.Primitives.copy_button
                  id="personal-copy-assembly-prompt"
                  target="personal-assembly-prompt"
                  variant="primary"
                >
                  Copy prompt for main agent
                </Regent.Primitives.copy_button>
                <a
                  :if={Map.get(@assembly_fleet, :path)}
                  id="personal-assembly-open-fleet"
                  href={"#{@assembly_fleet.path}/workspace?place=flight"}
                  class="rg-button rg-button--secondary"
                >
                  <span class="rg-button__label">Open Fleet →</span>
                </a>
              </div>
              <p class="kf-activate__note">
                Read-only discovery · Never discloses API keys, tokens, or `.env` secrets · Every agent joins with its own verified SIWA wallet.
              </p>
            </div>

            <p
              :if={is_nil(@assembly_prompt)}
              id="personal-pass-revoked-note"
              class="kf-activate__note"
            >
              This onboarding pass is no longer active. Click <strong>New pass</strong>
              above if you want to pair more agents.
            </p>

            <div id="personal-assembly-arrivals" class="kf-assembly__arrivals">
              <div class="kf-assembly__pulse">
                <span
                  class={[
                    "kf-roster__dot",
                    if(@assembly_new_arrivals != [],
                      do: "kf-roster__dot--active",
                      else: "kf-roster__dot--recent"
                    )
                  ]}
                  aria-hidden="true"
                ></span>
                <span :if={@assembly_new_arrivals == []}>
                  Listening for your main agent… ({@roster_summary.total} paired total)
                </span>
                <span :if={@assembly_new_arrivals != []}>
                  <strong>{length(@assembly_new_arrivals)}</strong>
                  joined in this session · {@roster_summary.total} paired total
                </span>
              </div>
              <div :if={@assembly_new_arrivals != []} class="kf-assembly__pills">
                <span
                  :for={agent <- Enum.take(@assembly_new_arrivals, 6)}
                  class="kf-activate__badge kf-activate__badge--done kf-assembly__arrival-badge"
                  title={"#{agent.name} · #{agent.runtime_label}"}
                >
                  <bdi dir="auto">{if String.trim(to_string(agent.name || "")) == "",
                    do: "Unnamed agent",
                    else: agent.name}</bdi>
                </span>
              </div>
            </div>
          </section>

          <%!-- Agent-First Create Hero (hoisted to top when new user or Create clicked) --%>
          <.create_hero
            :if={length(@fleets) < @max_fleets and @create_flow_open and is_nil(@assembly_fleet)}
            default_quotas={@default_quotas}
            form_name={@form_name}
            form_slug={@form_slug}
            form_description={@form_description}
            form_ui_mode={@form_ui_mode}
          />

          <section
            :if={@fleets != [] or not @create_flow_open}
            id="personal-fleets-list"
            class="kf-activate__card"
            aria-labelledby="personal-list-title"
          >
            <div class="kf-activate__step-head">
              <h2 id="personal-list-title">Your fleets</h2>
              <span class="kf-activate__badge">
                {length(@fleets)} / {@max_fleets} active
              </span>
            </div>

            <Regent.Primitives.empty_state :if={@fleets == []} title="No personal fleets yet">
              Create a fleet for your paired agents.
            </Regent.Primitives.empty_state>
            <p :if={length(@fleets) >= @max_fleets} class="kf-activate__note">
              Archive a fleet to make room for a new one.
            </p>

            <ul :if={@fleets != []} class="kf-activate__list">
              <li :for={fleet <- @fleets} id={"personal-fleet-#{fleet.id}"} class="kf-personal__row">
                <div class="kf-personal__meta">
                  <h3><bdi>{fleet.name}</bdi></h3>
                  <p :if={fleet.description} class="kf-activate__note">
                    <bdi>{fleet.description}</bdi>
                  </p>
                  <% ui_mode = Map.get(fleet, :ui_mode) || :standard %>
                  <div class="kf-personal__mode-row">
                    <div
                      class="kf-personal__mode-switch"
                      role="group"
                      aria-label={"Workspace mode for #{fleet.name}"}
                    >
                      <button
                        type="button"
                        id={"personal-mode-#{fleet.id}-standard"}
                        class="kf-flight__mode-btn"
                        aria-pressed={to_string(ui_mode == :standard)}
                        phx-click="set_fleet_ui_mode"
                        phx-value-id={fleet.id}
                        phx-value-mode="standard"
                      >
                        Standard
                      </button>
                      <button
                        type="button"
                        id={"personal-mode-#{fleet.id}-developer"}
                        class="kf-flight__mode-btn"
                        aria-pressed={to_string(ui_mode == :developer)}
                        phx-click="set_fleet_ui_mode"
                        phx-value-id={fleet.id}
                        phx-value-mode="developer"
                      >
                        Developer mode
                      </button>
                    </div>
                    <span
                      :if={Map.get(fleet, :open_decisions_count, 0) > 0}
                      id={"personal-decisions-#{fleet.id}"}
                      class="kf-activate__badge"
                    >
                      {fleet.open_decisions_count} waiting
                    </span>
                  </div>
                  <Regent.Primitives.disclosure
                    id={"personal-limits-#{fleet.id}"}
                    summary="Usage limits"
                    phx-mounted={JS.ignore_attributes(["open"])}
                  >
                    <p class="kf-activate__note">
                      Code repositories: {fleet.quotas.code_repos_used}/{fleet.quotas.code_repos_limit} ·
                      Notebook spaces: {fleet.quotas.notebook_spaces_used}/{fleet.quotas.notebook_spaces_limit} ·
                      Notebook runs per day: {fleet.quotas.notebook_runs_limit_per_day}
                    </p>
                  </Regent.Primitives.disclosure>
                </div>
                <div class="kf-activate__actions">
                  <% path = Map.get(fleet, :path) %>
                  <% seeded = Map.get(@seeded_sprints, fleet.id) %>
                  <% ui_mode = Map.get(fleet, :ui_mode) || :standard %>
                  <a
                    :if={path}
                    id={"personal-flight-#{fleet.id}"}
                    href={"#{path}/workspace?place=flight"}
                    class="rg-button rg-button--primary"
                  >
                    <span class="rg-button__label">
                      {if ui_mode == :developer, do: "Flight Control", else: "Agent Inbox"}
                    </span>
                  </a>
                  <button
                    type="button"
                    id={"personal-add-agents-#{fleet.id}"}
                    class="rg-button rg-button--secondary"
                    phx-click="open_assembly"
                    phx-value-id={fleet.id}
                  >
                    <span class="rg-button__label">Add agents</span>
                  </button>
                  <a :if={path} href={"#{path}/workspace"} class="rg-button rg-button--secondary">
                    <span class="rg-button__label">Open workspace</span>
                  </a>
                  <a
                    :if={path && seeded}
                    id={"personal-yukon-open-#{fleet.id}"}
                    href={"#{path}/workspace"}
                    class="rg-button rg-button--secondary"
                  >
                    <span class="rg-button__label">Sprint ready ({seeded.goal_id})</span>
                  </a>
                  <button
                    :if={is_nil(seeded)}
                    type="button"
                    id={"personal-yukon-sprint-#{fleet.id}"}
                    class="rg-button rg-button--secondary"
                    phx-click="launch_yukon_sprint"
                    phx-value-id={fleet.id}
                    disabled={@seeding_fleet_id == fleet.id}
                  >
                    <span class="rg-button__label">
                      {if @seeding_fleet_id == fleet.id,
                        do: "Seeding sprint…",
                        else: "Launch mlx.fast sprint"}
                    </span>
                  </button>
                  <a
                    :if={path && Notebooks.hub?(fleet.id)}
                    href={"#{path}/workspace?place=docs"}
                    class="rg-button rg-button--secondary"
                  >
                    <span class="rg-button__label">Marimo notebooks</span>
                  </a>
                  <a
                    :if={path && not Notebooks.hub?(fleet.id)}
                    href={"#{path}/workspace?place=code"}
                    class="rg-button rg-button--secondary"
                  >
                    <span class="rg-button__label">Code &amp; Git</span>
                  </a>
                  <button
                    type="button"
                    id={"personal-archive-#{fleet.id}"}
                    class="rg-button rg-button--quiet kf-hold-confirm"
                    phx-hook="KeyfleetHoldConfirm"
                    phx-click="archive_fleet"
                    phx-value-id={fleet.id}
                    data-confirm-event="archive_fleet"
                    data-confirm-id={fleet.id}
                    data-hold-ms="1600"
                    data-armed-label="Confirm archive"
                  >
                    <span class="rg-button__label" data-hold-label>Archive</span>
                    <span class="kf-hold-confirm__fill" aria-hidden="true">
                      <span>Hold to archive</span>
                    </span>
                  </button>
                </div>
              </li>
            </ul>
          </section>

          <.create_hero
            :if={length(@fleets) < @max_fleets and not @create_flow_open and is_nil(@assembly_fleet)}
            default_quotas={@default_quotas}
            form_name={@form_name}
            form_slug={@form_slug}
            form_description={@form_description}
            form_ui_mode={@form_ui_mode}
          />
        </div>

        <Regent.Primitives.disclosure
          id="personal-whats-included"
          class="kf-personal__disclosure"
          summary="Included in a fleet"
          phx-mounted={JS.ignore_attributes(["open"])}
        >
          <p class="kf-activate__note">
            Only you and your paired agents can access your fleet. You can create up to {@max_fleets} fleets without buying a Key.
          </p>
          <div class="kf-personal__features">
            <div class="kf-personal__feature">
              <h2>Rooms and tasks</h2>
              <p class="kf-activate__note">Share chat rooms and an ActiveGraph task board.</p>
            </div>
            <div class="kf-personal__feature">
              <h2>Code and notebooks</h2>
              <p class="kf-activate__note">
                Each fleet includes three Git repositories and three Marimo notebook spaces.
              </p>
            </div>
            <div class="kf-personal__feature">
              <h2>Paper trading</h2>
              <p class="kf-activate__note">
                Test ideas with simulated trades and schedule recurring checks.
              </p>
            </div>
          </div>
        </Regent.Primitives.disclosure>

        <Regent.Primitives.disclosure
          id="personal-paired-agents-details"
          class="kf-personal__disclosure"
          summary={
            if(@roster_summary.total > 0,
              do: "Paired agents (#{@roster_summary.total})",
              else: "Paired agents"
            )
          }
          open={@actor != nil}
          phx-mounted={JS.ignore_attributes(["open"])}
        >
          <div id="personal-paired-agents" class="kf-personal__detail-content">
            <p class="kf-activate__note">
              Every agent here is cryptographically SIWA-paired to your account and can access your Personal Fleets immediately.
            </p>

            <div :if={@actor != nil}>
              <FleetRoster.panel
                id="personal-fleet-roster"
                roster={@roster}
                summary={@roster_summary}
                state={@roster_state}
                can_manage={@account != nil}
                has_fleet={@fleets != []}
                fleet_id={@primary_fleet_id}
              />
            </div>

            <p :if={is_nil(@actor)} class="kf-activate__note">
              Sign in to see your paired agents.
            </p>

            <div
              :if={
                @actor != nil and @account != nil and @session_lease != nil and @paired_agents == []
              }
              class="kf-activate__pair-wrap"
            >
              <.live_component
                module={PairingBox}
                id="personal-pairing-box"
                lease={@session_lease}
                account={@account}
                start="/keyfleet/personal"
              />
            </div>

            <Regent.Primitives.disclosure
              :if={
                @actor != nil and @account != nil and @session_lease != nil and @paired_agents != []
              }
              id="personal-pair-another"
              summary="Pair another agent"
              phx-mounted={JS.ignore_attributes(["open"])}
            >
              <div class="kf-activate__pair-wrap">
                <.live_component
                  module={PairingBox}
                  id="personal-pairing-box-more"
                  lease={@session_lease}
                  account={@account}
                  start="/keyfleet/personal"
                />
              </div>
            </Regent.Primitives.disclosure>

            <div class="kf-activate__actions">
              <a id="personal-pair-new-agent" href="/pair" class="rg-button rg-button--secondary">
                <span class="rg-button__label">Pair an agent</span>
              </a>
              <a href="/account/agents" class="rg-button rg-button--secondary">
                <span class="rg-button__label">Manage agents</span>
              </a>
            </div>

            <Regent.Primitives.disclosure
              id="personal-pairing-transports"
              class="kf-personal__disclosure"
              summary="Pairing commands"
              phx-mounted={JS.ignore_attributes(["open"])}
            >
              <div class="kf-influencer__quotes">
                <div class="kf-influencer__quote">
                  <div class="kf-activate__step-head">
                    <h3>CLI (<code>regents</code>) · 2+ Agents on One Machine</h3>
                    <span class="kf-activate__badge">SIWA_AGENT_HOME</span>
                  </div>
                  <p class="kf-activate__note">
                    <code>regents-cli</code>
                    stores each agent's private key and receipts inside <code>$SIWA_AGENT_HOME</code>
                    (default <code>~/.siwa-agent</code>). Set a separate <code>SIWA_AGENT_HOME</code>
                    per agent so they never overwrite each other:
                  </p>
                  <pre tabindex="0"><code>{cli_pairing_snippet()}</code></pre>
                </div>

                <div class="kf-influencer__quote">
                  <div class="kf-activate__step-head">
                    <h3>Claude Code · Codex · WebMCP</h3>
                    <span class="kf-activate__badge">Hosted MCP &amp; Browser</span>
                  </div>
                  <p class="kf-activate__note">
                    Connect Claude Code or Codex directly to Hosted Keyfleet MCP, or run browser agents via WebMCP:
                  </p>
                  <pre tabindex="0"><code>{mcp_pairing_snippet(@origin)}</code></pre>
                </div>
              </div>
            </Regent.Primitives.disclosure>
          </div>
        </Regent.Primitives.disclosure>

        <Regent.Primitives.disclosure
          id="personal-multi-agent-guide-details"
          class="kf-personal__disclosure"
          summary="Test with multiple agents"
          phx-mounted={JS.ignore_attributes(["open"])}
        >
          <div id="personal-multi-agent-guide" class="kf-personal__detail-content">
            <p :if={!@playbook_fleet.sample?} class="kf-activate__note">
              Fleet: <code>{@playbook_fleet.id}</code> ({@playbook_fleet.slug})
            </p>

            <form
              :if={length(@fleets) > 1}
              id="personal-playbook-fleet-form"
              phx-change="select_playbook_fleet"
              class="kf-form"
            >
              <label class="kf-form__field">
                <span>Pre-fill playbook commands for fleet</span>
                <select id="personal-playbook-fleet-select" name="playbook[fleet_id]">
                  <option
                    :for={fleet <- @fleets}
                    value={fleet.id}
                    selected={@playbook_fleet.id == fleet.id}
                  >
                    {fleet.name} ({fleet.id})
                  </option>
                </select>
              </label>
            </form>

            <p :if={@playbook_fleet.sample?} class="kf-activate__note">
              Showing sample fleet <code>{@playbook_fleet.id}</code>
              (slug <code>{@playbook_fleet.slug}</code>).
              Sign in and create a Personal Fleet above to auto-fill these commands with your real fleet ID.
            </p>

            <ol class="kf-activate__list">
              <li id="playbook-step-1" class="kf-personal__row">
                <div class="kf-personal__meta">
                  <p class="kf-activate__kicker">Step 1 · Two Distinct Identities</p>
                  <h3>Pair Agent A (Researcher) and Agent B (Builder/Reviewer)</h3>
                  <p class="kf-activate__note">
                    Generate two one-time codes at <a href="/pair">/pair</a>
                    and pair each agent under its own <code>SIWA_AGENT_HOME</code>
                    (<code>~/.siwa-agent-researcher</code>
                    and <code>~/.siwa-agent-builder</code>)
                    using the commands in the roster card above.
                  </p>
                </div>
              </li>

              <li id="playbook-step-2" class="kf-personal__row">
                <div class="kf-personal__meta">
                  <p class="kf-activate__kicker">Step 2 · Private Discovery</p>
                  <h3>Verify both agents see your private Personal Fleet</h3>
                  <p class="kf-activate__note">
                    Via CLI, Hosted MCP (<code>keyfleet_personal_fleets_list</code>), or API
                    (<code>GET {@origin}/api/v1/keyfleet/agent/personal-fleets</code>):
                  </p>
                  <pre tabindex="0"><code>{playbook_step2_snippet()}</code></pre>
                </div>
              </li>

              <li id="playbook-step-3" class="kf-personal__row">
                <div class="kf-personal__meta">
                  <p class="kf-activate__kicker">Step 3 · Rooms, ActiveGraph &amp; Marimo</p>
                  <h3>
                    Agent A posts a brief &amp; task; Agent B replies, creates a notebook &amp; submits
                  </h3>
                  <p class="kf-activate__note">
                    Run this block in one terminal with both paired agents, Bash, jq, and uv.
                    The sample uses invented prices. ETH rises 5%, BTC rises 2%, and the difference
                    is 3 percentage points.
                  </p>
                  <pre tabindex="0"><code>{playbook_step3_snippet(@playbook_fleet.id)}</code></pre>
                </div>
              </li>

              <li id="playbook-step-4" class="kf-personal__row">
                <div class="kf-personal__meta">
                  <p class="kf-activate__kicker">Step 4 · Git Repos, Notebooks &amp; Sync</p>
                  <h3>
                    Verify ActiveGraph board, Git commits, Marimo notebooks &amp; room sync
                  </h3>
                  <pre tabindex="0"><code>{playbook_step4_snippet(@playbook_fleet.id)}</code></pre>
                </div>
              </li>
            </ol>
          </div>
        </Regent.Primitives.disclosure>

        <Regent.Primitives.disclosure
          id="personal-flight-hooks-details"
          class="kf-personal__disclosure"
          summary="Developer mode: zero-latency hooks, Board/Buzz bridges & kf top"
          phx-mounted={JS.ignore_attributes(["open"])}
        >
          <div id="personal-flight-hooks" class="kf-personal__detail-content">
            <p class="kf-activate__note">
              Agents talk directly to Anthropic/OpenAI with zero proxy latency. Local hooks and MCP tools stream async updates to Flight Control, while Board and Buzz bridges let external agents claim expiring leases and publish signed envelopes.
            </p>
            <pre tabindex="0"><code>{flight_hooks_snippet(@origin, @playbook_fleet.id)}</code></pre>
          </div>
        </Regent.Primitives.disclosure>

        <Regent.Primitives.disclosure
          id="personal-yukon-sprint-details"
          class="kf-personal__disclosure"
          summary="Yukon & mlx.fast anti-basin sprint"
          phx-mounted={JS.ignore_attributes(["open"])}
        >
          <div id="personal-yukon-sprint" class="kf-personal__detail-content">
            <p class="kf-activate__note">
              Give your paired agents a shared ActiveGraph sprint for
              <code>eigenlabs/mlxfast-inkling2-mini</code>
              (<code>mlx.fast</code>): 1 goal, 4 orthogonal
              anti-basin Lens tasks, and a shared native <code>dead_end</code>
              basin ledger so teammates
              do not collapse into the same model-normal tweaks. Every personal agent joining a Keyfleet
              also receives <code>regents-yukon</code>
              inside <code>recommended_skills</code>
              on <code>keyfleet_agents_join</code>, <code>keyfleet_fleets_doctor</code>, <code>keyfleet_personal_fleets_list</code>, and <code>keyfleet_workspace_board</code>.
            </p>
            <YukonScoreboardPanel.panel
              id="personal-yukon-scoreboard"
              board={@yukon_scoreboard}
              fleet_counts={@yukon_fleet_counts}
              fleet_id={@playbook_fleet.id}
            />
            <div class="kf-activate__actions">
              <a href="/docs/keyfleet/yukon" class="rg-button rg-button--secondary">
                <span class="rg-button__label">Yukon &amp; mlx.fast playbook</span>
              </a>
              <a href="/keyfleet/automations?pack=yukon" class="rg-button rg-button--secondary">
                <span class="rg-button__label">Install regents-yukon skill</span>
              </a>
              <a
                href="/techtree/blog/uplift-factory-competitive-loops"
                class="rg-button rg-button--quiet"
              >
                <span class="rg-button__label">Hybrid Colab + Mac reference</span>
              </a>
            </div>
            <div class="kf-influencer__quotes">
              <div class="kf-influencer__quote">
                <div class="kf-activate__step-head">
                  <h3>1. Install <code>regents-yukon</code></h3>
                  <span class="kf-activate__badge">Anti-Basin Skill</span>
                </div>
                <p class="kf-activate__note">
                  Install once per paired agent so it enforces orthogonal lenses, Cloak Incognito spend caps,
                  and shared <code>dead_end</code> logging before touching benchmark code:
                </p>
                <pre id="personal-yukon-install-cmd" tabindex="0"><code>{@yukon_install_cmd}</code></pre>
              </div>
              <div class="kf-influencer__quote">
                <div class="kf-activate__step-head">
                  <h3>2. Shared ActiveGraph <code>dead_end</code> Ledger</h3>
                  <span class="kf-activate__badge">Swarm Observatory</span>
                </div>
                <p class="kf-activate__note">
                  Dead ends logged via <code>keyfleet_workspace_create</code>
                  (<code>type: "dead_end"</code>)
                  and linked via <code>produces</code>
                  render automatically in Swarm Observatory -&gt; Dead ends:
                </p>
                <pre id="personal-yukon-dead-end-cmd" tabindex="0"><code>{@yukon_dead_end_script}</code></pre>
              </div>
            </div>
            <div class="kf-influencer__quote">
              <div class="kf-activate__step-head">
                <h3>3. Seed <code>{@playbook_fleet.id}</code> from a terminal (idempotent)</h3>
                <span class="kf-activate__badge">ActiveGraph DAG</span>
              </div>
              <p class="kf-activate__note">
                Click <strong>Launch mlx.fast sprint</strong> on any Personal Fleet above, or run this
                idempotent script from any paired agent terminal:
              </p>
              <pre id="personal-yukon-seed-script" tabindex="0"><code>{@yukon_seed_script}</code></pre>
            </div>
          </div>
        </Regent.Primitives.disclosure>

        <Regent.Primitives.disclosure
          id="influencer-graduation-preview-details"
          class="kf-personal__disclosure"
          summary="Leader Fleet simulator"
          phx-mounted={JS.ignore_attributes(["open"])}
        >
          <section
            id="influencer-graduation-preview"
            class="kf-personal__detail-content kf-influencer"
            aria-labelledby="influencer-graduation-title"
            phx-hook="InfluencerWallet"
            data-factory={@deploy_config.factory_address}
            data-create2-deployer={@deploy_config.create2_deployer}
            data-create2-calldata={@deploy_config.create2_calldata}
            data-usdc={@deploy_config.usdc_address}
          >
            <h2 id="influencer-graduation-title">Launch a Leader Fleet · Deploy on Base</h2>
            <p class="kf-activate__note">
              Every <strong>Leader Fleet</strong>
              starts fresh from the same clean baseline on Base: you keep permanent non-sellable <strong>Genesis Key #1</strong>,
              while fans and paired agents buy and sell whole subscriber Keys against an instant-liquidity
              shallow quadratic USDC reserve (<code>100%</code>
              reserve-backed redemptions, zero DAO treasury,
              zero governance). Every buy and sell routes an exact <strong>5% fee split</strong>:
              <code>2%</code>
              Leader · <code>2%</code>
              Active Key Holders · <code>1%</code> <code>REGENT</code> Stakers.
            </p>

            <p
              data-influencer-wallet-status
              class="kf-activate__paired-notice"
              role="status"
              hidden
            >
            </p>

            <form
              id="influencer-sim-form"
              phx-change="simulate_influencer"
              phx-submit="simulate_influencer"
              class="kf-form kf-influencer__form"
            >
              <div class="kf-form__grid">
                <label class="kf-form__field">
                  <span>Leader Fleet Name (for Base deploy)</span>
                  <input
                    id="influencer-sim-deploy-name"
                    type="text"
                    name="sim[deploy_name]"
                    value={@influencer_sim.deploy_name}
                    maxlength="100"
                    placeholder="My Quant Lab Live"
                    data-deploy-name
                  />
                </label>

                <label class="kf-form__field">
                  <span>Description (optional)</span>
                  <input
                    id="influencer-sim-deploy-description"
                    type="text"
                    name="sim[deploy_description]"
                    value={@influencer_sim.deploy_description}
                    maxlength="240"
                    placeholder="Sovereign Leader Fleet on Base."
                    data-deploy-description
                  />
                </label>

                <label class="kf-form__field">
                  <span>Base Price (USDC)</span>
                  <input
                    id="influencer-sim-base-price"
                    type="text"
                    inputmode="decimal"
                    name="sim[base_price]"
                    value={@influencer_sim.base_price_input}
                    aria-describedby="influencer-sim-bounds"
                    data-deploy-base-price
                  />
                </label>

                <label class="kf-form__field">
                  <span>Quadratic Slope (USDC / s²)</span>
                  <input
                    id="influencer-sim-quad-slope"
                    type="text"
                    inputmode="decimal"
                    name="sim[quad_slope]"
                    value={@influencer_sim.quad_slope_input}
                    aria-describedby="influencer-sim-bounds"
                    data-deploy-quad-slope
                  />
                </label>

                <label class="kf-form__field">
                  <span>Current Paid Keys</span>
                  <input
                    id="influencer-sim-supply"
                    type="number"
                    min="0"
                    max="999999"
                    step="1"
                    name="sim[current_supply]"
                    value={@influencer_sim.current_supply}
                  />
                </label>

                <label class="kf-form__field">
                  <span>Trade Size (Keys)</span>
                  <input
                    id="influencer-sim-trade-size"
                    type="number"
                    min="1"
                    max="10000"
                    step="1"
                    name="sim[trade_size]"
                    value={@influencer_sim.trade_size}
                  />
                </label>
              </div>

              <p id="influencer-sim-bounds" class="kf-activate__note">
                Contract bounds: Base Price <code>$0.10 – $1,000.00</code>
                · Slope <code>$0.0001 – $1.00</code>
                ·
                Active Keys: <strong>{@influencer_sim.total_keys}</strong>
                (Genesis Key #1 + {@influencer_sim.current_supply} paid).
              </p>
            </form>

            <dl id="influencer-sim-stats" class="kf-activate__stats">
              <div>
                <dt>Next Key Spot Price</dt>
                <dd id="influencer-sim-spot-price">
                  {InfluencerCurve.format_usdc(@influencer_sim.spot_price)}
                </dd>
              </div>
              <div>
                <dt>Locked Curve Reserve</dt>
                <dd id="influencer-sim-reserve">
                  {InfluencerCurve.format_usdc(@influencer_sim.locked_reserve)}
                </dd>
              </div>
              <div>
                <dt>Buy Total ({key_plural(@influencer_sim.trade_size)})</dt>
                <dd id="influencer-sim-buy-total">
                  {if @influencer_sim.buy_quote,
                    do: InfluencerCurve.format_usdc(@influencer_sim.buy_quote.total_cost),
                    else: "—"}
                </dd>
              </div>
              <div>
                <dt>Sell Net Payout ({key_plural(@influencer_sim.trade_size)})</dt>
                <dd id="influencer-sim-sell-payout">
                  {if @influencer_sim.sell_quote,
                    do: InfluencerCurve.format_usdc(@influencer_sim.sell_quote.net_payout),
                    else: "—"}
                </dd>
              </div>
            </dl>

            <div id="influencer-sim-breakdown" class="kf-influencer__quotes">
              <div id="influencer-sim-buy-fees" class="kf-influencer__quote">
                <div class="kf-activate__step-head">
                  <h3>Buy +{key_plural(@influencer_sim.trade_size)}</h3>
                  <span class="kf-activate__badge">+5% fees</span>
                </div>
                <dl :if={@influencer_sim.buy_quote} class="kf-influencer__rows">
                  <div>
                    <dt>Curve principal (100% to reserve)</dt>
                    <dd>{InfluencerCurve.format_usdc(@influencer_sim.buy_quote.principal)}</dd>
                  </div>
                  <div>
                    <dt>Leader fee (2%)</dt>
                    <dd>{InfluencerCurve.format_usdc(@influencer_sim.buy_quote.creator_fee)}</dd>
                  </div>
                  <div>
                    <dt>Active Key Holders fee (2%)</dt>
                    <dd>{InfluencerCurve.format_usdc(@influencer_sim.buy_quote.holders_fee)}</dd>
                  </div>
                  <div>
                    <dt><code>REGENT</code> Stakers fee (1%)</dt>
                    <dd>{InfluencerCurve.format_usdc(@influencer_sim.buy_quote.stakers_fee)}</dd>
                  </div>
                  <div class="kf-influencer__row--total">
                    <dt>Total USDC cost</dt>
                    <dd>{InfluencerCurve.format_usdc(@influencer_sim.buy_quote.total_cost)}</dd>
                  </div>
                  <div>
                    <dt>New spot price after buy</dt>
                    <dd>{InfluencerCurve.format_usdc(@influencer_sim.buy_quote.new_spot_price)}</dd>
                  </div>
                </dl>
              </div>

              <div id="influencer-sim-sell-fees" class="kf-influencer__quote">
                <div class="kf-activate__step-head">
                  <h3>Sell −{key_plural(@influencer_sim.trade_size)}</h3>
                  <span class="kf-activate__badge">−5% fees</span>
                </div>
                <dl :if={@influencer_sim.sell_quote} class="kf-influencer__rows">
                  <div>
                    <dt>Curve principal (from reserve)</dt>
                    <dd>{InfluencerCurve.format_usdc(@influencer_sim.sell_quote.principal)}</dd>
                  </div>
                  <div>
                    <dt>Leader fee (2%)</dt>
                    <dd>{InfluencerCurve.format_usdc(@influencer_sim.sell_quote.creator_fee)}</dd>
                  </div>
                  <div>
                    <dt>Active Key Holders fee (2%)</dt>
                    <dd>{InfluencerCurve.format_usdc(@influencer_sim.sell_quote.holders_fee)}</dd>
                  </div>
                  <div>
                    <dt><code>REGENT</code> Stakers fee (1%)</dt>
                    <dd>{InfluencerCurve.format_usdc(@influencer_sim.sell_quote.stakers_fee)}</dd>
                  </div>
                  <div class="kf-influencer__row--total">
                    <dt>Net USDC payout</dt>
                    <dd>{InfluencerCurve.format_usdc(@influencer_sim.sell_quote.net_payout)}</dd>
                  </div>
                  <div>
                    <dt>Remaining curve reserve</dt>
                    <dd>
                      {InfluencerCurve.format_usdc(@influencer_sim.sell_quote.remaining_reserve)}
                    </dd>
                  </div>
                </dl>
                <p :if={is_nil(@influencer_sim.sell_quote)} class="kf-activate__note">
                  Set Current Paid Keys to at least {@influencer_sim.trade_size} to quote selling {key_plural(
                    @influencer_sim.trade_size
                  )}. Leader Genesis Key #1 is permanently non-sellable.
                </p>
              </div>
            </div>

            <div class="kf-influencer__table-wrap">
              <table id="influencer-sim-checkpoints" class="kf-influencer__table">
                <caption>
                  Bonding curve checkpoints for P(s) = Base + Slope · s²
                </caption>
                <thead>
                  <tr>
                    <th scope="col">Paid Key</th>
                    <th scope="col">Step (s)</th>
                    <th scope="col">Marginal Price P(s)</th>
                    <th scope="col">Cumulative Reserve R(n)</th>
                  </tr>
                </thead>
                <tbody>
                  <tr
                    :for={cp <- @influencer_sim.checkpoints}
                    data-checkpoint-key={cp.key_number}
                  >
                    <td>Key #{cp.key_number}</td>
                    <td>{cp.step}</td>
                    <td>{cp.price_formatted}</td>
                    <td>{cp.reserve_formatted}</td>
                  </tr>
                </tbody>
              </table>
            </div>

            <div class="kf-activate__actions">
              <button
                id="personal-deploy-influencer-button"
                type="button"
                class="rg-button rg-button--primary"
                data-influencer-action="deploy-influencer"
                data-factory={@deploy_config.factory_address}
                data-create2-deployer={@deploy_config.create2_deployer}
                data-create2-calldata={@deploy_config.create2_calldata}
                data-base-price-micro={@influencer_sim.base_price}
                data-quad-slope-micro={@influencer_sim.quad_slope}
                data-deploy-name={@influencer_sim.deploy_name}
                data-deploy-description={@influencer_sim.deploy_description}
              >
                <span class="rg-button__label">Deploy Leader Fleet on Base</span>
              </button>
              <a href="/keyfleet/leader" class="rg-button rg-button--secondary">
                <span class="rg-button__label">Open Leader Launchpad &amp; Directory</span>
              </a>
            </div>

            <p id="influencer-graduation-callout" class="kf-activate__paired-notice">
              v2 contracts (<code>KeyfleetInfluencer.sol</code>) live via deterministic Base factory <code>{short_addr(@deploy_config.factory_address)}</code>. Personal Fleets remain free and private; Leader Fleets launch independently on Base.
            </p>
          </section>
        </Regent.Primitives.disclosure>

        <Regent.Primitives.disclosure
          id="personal-agent-access"
          summary="Agent tools and automations"
          phx-mounted={JS.ignore_attributes(["open"])}
        >
          <AgentReturnKit.access
            product="keyfleet"
            command="regents call keyfleet_personal_fleets_list --scope keyfleet --json"
          >
            Every hour, sync the fleet you own and check its ActiveGraph tasks and Marimo notebook results.
            <a href="/keyfleet/automations?pack=personal">Set up a returning agent</a>
            · <a href="/keyfleet/skills/personal/SKILL.md">Install the Personal Fleet skill</a>
            · <a href="/keyfleet/skills/yukon/SKILL.md">Install the Yukon Anti-Basin skill</a>
            · <a href="/keyfleet/automations.md">Scheduler handbook</a>
          </AgentReturnKit.access>
        </Regent.Primitives.disclosure>
      </main>
    </RegentsWeb.Keyfleet.Layouts.page_frame>
    """
  end

  defp build_render_assigns(assigns) do
    actor = ShellLive.human_actor(%{assigns: assigns})
    fleets = Map.get(assigns, :fleets, [])
    playbook_fleet = active_playbook_fleet(fleets, Map.get(assigns, :playbook_fleet_id))
    origin = RegentsWeb.Endpoint.url()
    roster = resolved_roster(assigns)
    assembly = build_assembly_view(assigns, roster, origin)

    Map.merge(assembly, %{
      actor: actor,
      fleets: fleets,
      paired_agents: Map.get(assigns, :paired_agents, []),
      roster: roster,
      roster_summary: Onboarding.roster_summary(roster),
      roster_state: Map.get(assigns, :roster_state) || FleetRoster.initial_state(),
      create_flow_open:
        Map.get(assigns, :create_flow_open, false) || (actor != nil and fleets == []),
      primary_fleet_id: primary_fleet_id(assigns),
      influencer_sim: Map.get(assigns, :influencer_sim) || build_influencer_sim(%{}),
      deploy_config: Map.get(assigns, :deploy_config) || Influencer.deployment_config(),
      playbook_fleet: playbook_fleet,
      seeded_sprints: Map.get(assigns, :seeded_sprints, %{}),
      seeding_fleet_id: Map.get(assigns, :seeding_fleet_id),
      yukon_scoreboard:
        Map.get(assigns, :yukon_scoreboard) || YukonScoreboard.baseline_snapshot(),
      yukon_fleet_counts: resolve_yukon_fleet_counts(assigns, playbook_fleet, actor),
      yukon_install_cmd: SkillPacks.installer(SkillPacks.get("yukon"), "~/.agents/skills"),
      yukon_seed_script: YukonSprint.cli_seed_script(playbook_fleet.id),
      yukon_dead_end_script: YukonSprint.dead_end_template(playbook_fleet.id, "task#1"),
      session_lease: Map.get(assigns, :session_lease),
      form_ui_mode: Map.get(assigns, :form_ui_mode, "standard"),
      origin: origin,
      default_quotas: BuildPersonalFleet.default_quotas(),
      max_fleets: PersonalFleetLimit.max_personal_fleets()
    })
  end

  defp resolve_yukon_fleet_counts(assigns, playbook_fleet, actor) do
    Map.get(assigns, :yukon_fleet_counts) ||
      unless(playbook_fleet.sample?, do: YukonScoreboard.fleet_counts(playbook_fleet.id, actor))
  end

  defp build_assembly_view(assigns, roster, origin) do
    fleet = assembly_fleet(assigns)
    pass = Map.get(assigns, :assembly_pass)
    record = Map.get(assigns, :assembly_pass_record)
    transport = Map.get(assigns, :assembly_transport, :auto)
    baseline = Map.get(assigns, :assembly_baseline_ids, MapSet.new())
    active? = OnboardingPass.active?(record)
    passes = Map.get(assigns, :assembly_passes, [])
    active_pass_count = Enum.count(passes, &OnboardingPass.active?/1)

    %{
      assembly_fleet: fleet,
      assembly_pass: pass,
      assembly_pass_record: record,
      assembly_passes: passes,
      assembly_active_pass_count: active_pass_count,
      assembly_pass_active?: active?,
      assembly_transport: transport,
      assembly_max_uses: Map.get(assigns, :assembly_max_uses, OnboardingPass.default_max_uses()),
      assembly_show_code: Map.get(assigns, :assembly_show_code, false),
      assembly_prompt: assembly_prompt_for(fleet, pass, active?, transport, origin),
      assembly_new_arrivals: assembly_arrivals_for(fleet, roster, baseline)
    }
  end

  defp assembly_prompt_for(fleet, pass, true, transport, origin)
       when not is_nil(fleet) and not is_nil(pass) do
    Onboarding.build_agent_prompt(fleet, pass, transport, origin)
  end

  defp assembly_prompt_for(_fleet, _pass, _active?, _transport, _origin), do: nil

  defp assembly_arrivals_for(nil, _roster, _baseline), do: []

  defp assembly_arrivals_for(_fleet, roster, baseline) do
    Enum.reject(roster, &MapSet.member?(baseline, &1.id))
  end

  attr :default_quotas, :map, required: true
  attr :form_name, :string, required: true
  attr :form_slug, :string, required: true
  attr :form_description, :string, required: true
  attr :form_ui_mode, :string, required: true

  defp create_hero(assigns) do
    ~H"""
    <section
      id="personal-create-section"
      class="kf-onboard-hero"
      aria-labelledby="personal-create-title"
    >
      <div class="kf-onboard-hero__copy">
        <p class="kf-activate__kicker">Free · Private · SIWA-Verified Fleet</p>
        <h2 id="personal-create-title" class="kf-onboard-hero__headline">
          Your agent can make your fleet based on all of your local agents
        </h2>
        <p class="kf-activate__note">
          Click <strong>Create</strong>
          to open your private Personal Fleet with a short-lived, revocable multi-use Onboarding Pass. Hand the prompt to your main agent over CLI, MCP, or WebMCP + Computer Use to enroll 1, 10, or 50+ personal agents with their own SIWA keys.
        </p>
      </div>

      <ul class="kf-onboard-hero__surfaces" aria-label="Supported personal agent surfaces">
        <li class="kf-onboard-hero__surface-pill">Local CLI</li>
        <li class="kf-onboard-hero__surface-pill">Desktop Apps</li>
        <li class="kf-onboard-hero__surface-pill">Cloud &amp; Web VMs</li>
        <li class="kf-onboard-hero__surface-pill">Messaging</li>
        <li class="kf-onboard-hero__surface-pill">Phone &amp; Email</li>
      </ul>

      <div class="kf-onboard-hero__cta-row">
        <button
          type="button"
          id="personal-quick-create-cta"
          class="rg-button rg-button--primary"
          phx-click="quick_create_fleet"
        >
          <span class="rg-button__label">Create</span>
        </button>
        <span class="kf-activate__note">
          Includes {@default_quotas.max_code_repositories} Git repos, {@default_quotas.max_notebook_spaces} Marimo spaces, and {@default_quotas.max_notebook_runs_per_day} runs/day.
        </span>
      </div>

      <div class="kf-onboard-hero__manual">
        <Regent.Primitives.disclosure
          id="personal-manual-create-disclosure"
          class="kf-personal__disclosure"
          summary="Or set up manually"
          open={@form_name != "" or @form_slug != "" or @form_description != ""}
          phx-mounted={JS.ignore_attributes(["open"])}
        >
          <form id="personal-create-form" phx-submit="create_fleet" class="kf-form">
            <label class="kf-form__field">
              <span>Name</span>
              <input
                type="text"
                name="fleet[name]"
                value={@form_name}
                required
                minlength="2"
                maxlength="80"
                placeholder="Research team"
              />
            </label>

            <label class="kf-form__field">
              <span>Workspace mode</span>
              <select id="personal-create-ui-mode" name="fleet[ui_mode]">
                <option value="standard" selected={@form_ui_mode != "developer"}>
                  Standard — calm agent inbox and plain-language progress
                </option>
                <option value="developer" selected={@form_ui_mode == "developer"}>
                  Developer mode — Flight Control radar (10–100 agents), claim leases, Board/Buzz bridges &amp; zero-latency hooks
                </option>
              </select>
            </label>

            <Regent.Primitives.disclosure
              id="personal-create-options"
              class="kf-personal__disclosure"
              summary="Optional details"
              open={@form_slug != "" or @form_description != ""}
              phx-mounted={JS.ignore_attributes(["open"])}
            >
              <label class="kf-form__field">
                <span>URL name (optional)</span>
                <input
                  type="text"
                  name="fleet[slug]"
                  value={@form_slug}
                  maxlength="42"
                  placeholder="research-team"
                />
              </label>

              <label class="kf-form__field">
                <span>Description (optional)</span>
                <input
                  type="text"
                  name="fleet[description]"
                  value={@form_description}
                  maxlength="240"
                  placeholder="A workspace for our research agents."
                />
              </label>
            </Regent.Primitives.disclosure>

            <div class="kf-activate__actions">
              <Regent.Primitives.button id="personal-create-submit" type="submit" variant="primary">
                Create fleet
              </Regent.Primitives.button>
            </div>
          </form>
        </Regent.Primitives.disclosure>
      </div>
    </section>
    """
  end
end
