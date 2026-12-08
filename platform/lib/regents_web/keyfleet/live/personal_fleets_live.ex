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

  alias Regents.Account.Actors.Human

  alias Regents.Keyfleet.{
    Fleets,
    Flight,
    Influencer,
    InfluencerCurve,
    Notebooks,
    SkillPacks,
    YukonScoreboard,
    YukonSprint
  }

  alias Regents.Keyfleet.Fleets.Changes.BuildPersonalFleet
  alias Regents.Keyfleet.Fleets.{Quotas, Validations.PersonalFleetLimit}
  alias RegentsWeb.Account.{Identity, PairingBox}
  alias RegentsWeb.Components.AgentReturnKit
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
      Task.start(fn -> send(pid, {:yukon_scoreboard, YukonScoreboard.snapshot()}) end)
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

    {:ok, assign(socket, :influencer_sim, build_influencer_sim(%{}, socket.assigns.fleets))}
  end

  @impl true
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
            status_notice: "Created private personal fleet #{fleet.name}."
          )
          |> load_fleets()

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
    {:noreply,
     assign(socket, :influencer_sim, build_influencer_sim(params, socket.assigns.fleets))}
  end

  def handle_event("simulate_influencer", params, socket) when is_map(params) do
    {:noreply,
     assign(socket, :influencer_sim, build_influencer_sim(params, socket.assigns.fleets))}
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
      |> maybe_put_opt(:forked_from_fleet_id, params["personal_fleet_slug"])

    case Influencer.register_verified_fleet(address, opts) do
      {:ok, fleet} ->
        {:noreply,
         socket
         |> assign(
           status_notice: "Verified on Base and launched Influencer Fleet #{fleet.name}.",
           form_error: nil
         )
         |> push_navigate(to: "/keyfleet/influencer/#{fleet.slug}/curve")}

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

  def handle_info(%{event: "personal_fleets_changed"}, socket),
    do:
      {:noreply,
       socket
       |> load_fleets()
       |> RegentsWeb.TabBadge.notify(reason: "personal_fleets_changed")}

  def handle_info(:agents_changed, socket) do
    socket =
      socket
      |> load_paired_agents()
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
    agents =
      case socket.assigns[:account] do
        %{privy_user_id: privy_id} when is_binary(privy_id) and privy_id != "" ->
          fetch_paired_agents(privy_id)

        _other ->
          []
      end

    assign(socket, :paired_agents, agents)
  end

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

  defp build_influencer_sim(params, fleets) do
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

    selected_slug =
      pick_fleet_slug(params["personal_fleet_slug"], Enum.map(fleets, &fleet_slug/1))

    selected_fleet = Enum.find(fleets, &(fleet_slug(&1) == selected_slug))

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
      personal_fleet_slug: selected_slug,
      deploy_name: pick_deploy_field(params["deploy_name"], selected_fleet, :name),
      deploy_description:
        pick_deploy_field(params["deploy_description"], selected_fleet, :description),
      spot_price: InfluencerCurve.price_at(current_supply, base_price, quad_slope),
      locked_reserve: InfluencerCurve.reserve_at(current_supply, base_price, quad_slope),
      buy_quote: buy_quote,
      sell_quote: sell_quote,
      checkpoints: InfluencerCurve.sample_checkpoints(base_price, quad_slope)
    }
  end

  defp pick_deploy_field(raw, selected_fleet, field) do
    case String.trim(raw || "") do
      "" -> (selected_fleet && Map.get(selected_fleet, field)) || ""
      custom -> custom
    end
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

  defp pick_fleet_slug(raw, fleet_slugs) when is_binary(raw) do
    trimmed = String.trim(raw)
    if trimmed != "" and trimmed in fleet_slugs, do: trimmed, else: ""
  end

  defp pick_fleet_slug(_raw, _fleet_slugs), do: ""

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

  defp agent_wallet(agent) do
    Map.get(agent, :wallet) || Map.get(agent, :wallet_address)
  end

  defp agent_harness_label(agent) do
    case Map.get(agent, :harness) do
      nil -> "agent"
      harness -> RegentAgents.Harness.label(harness)
    end
  end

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
    actor = ShellLive.human_actor(%{assigns: assigns})
    fleets = Map.get(assigns, :fleets, [])
    paired_agents = Map.get(assigns, :paired_agents, [])
    influencer_sim = Map.get(assigns, :influencer_sim) || build_influencer_sim(%{}, fleets)
    deploy_config = Map.get(assigns, :deploy_config) || Influencer.deployment_config()
    playbook_fleet = active_playbook_fleet(fleets, Map.get(assigns, :playbook_fleet_id))
    seeded_sprints = Map.get(assigns, :seeded_sprints, %{})
    yukon_pack = SkillPacks.get("yukon")
    yukon_scoreboard = Map.get(assigns, :yukon_scoreboard) || YukonScoreboard.baseline_snapshot()

    yukon_fleet_counts =
      Map.get(assigns, :yukon_fleet_counts) ||
        if(playbook_fleet.sample?,
          do: nil,
          else: YukonScoreboard.fleet_counts(playbook_fleet.id, actor)
        )

    origin = RegentsWeb.Endpoint.url()

    assigns =
      assign(assigns,
        actor: actor,
        fleets: fleets,
        paired_agents: paired_agents,
        influencer_sim: influencer_sim,
        deploy_config: deploy_config,
        playbook_fleet: playbook_fleet,
        seeded_sprints: seeded_sprints,
        seeding_fleet_id: Map.get(assigns, :seeding_fleet_id),
        yukon_scoreboard: yukon_scoreboard,
        yukon_fleet_counts: yukon_fleet_counts,
        yukon_install_cmd: SkillPacks.installer(yukon_pack, "~/.agents/skills"),
        yukon_seed_script: YukonSprint.cli_seed_script(playbook_fleet.id),
        yukon_dead_end_script: YukonSprint.dead_end_template(playbook_fleet.id, "task#1"),
        session_lease: Map.get(assigns, :session_lease),
        form_ui_mode: Map.get(assigns, :form_ui_mode, "standard"),
        origin: origin,
        default_quotas: BuildPersonalFleet.default_quotas(),
        max_fleets: PersonalFleetLimit.max_personal_fleets()
      )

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
          <div :if={@actor != nil} class="kf-activate__actions">
            <a
              :if={@fleets != []}
              href="#personal-fleets-list"
              class="rg-button rg-button--primary"
            >
              <span class="rg-button__label">View your fleets</span>
            </a>
            <a
              :if={length(@fleets) < @max_fleets}
              id="personal-create-link"
              href="#personal-create-section"
              class={[
                "rg-button",
                if(@fleets == [], do: "rg-button--primary", else: "rg-button--secondary")
              ]}
            >
              <span class="rg-button__label">Create a fleet</span>
            </a>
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
          <p :if={@form_error} id="personal-error" class="kf-activate__note" role="alert">
            {@form_error}
          </p>

          <section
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

          <section
            :if={length(@fleets) < @max_fleets}
            id="personal-create-section"
            class="kf-activate__card"
            aria-labelledby="personal-create-title"
          >
            <div class="kf-activate__step-head">
              <h2 id="personal-create-title">Create a fleet</h2>
              <span class="kf-activate__badge">Free</span>
            </div>
            <p class="kf-activate__note">Only you and your paired agents can access this fleet.</p>
            <p class="kf-activate__note">
              {@default_quotas.max_code_repositories} repositories, {@default_quotas.max_notebook_spaces} notebook spaces, and {@default_quotas.max_notebook_runs_per_day} notebook runs per day.
            </p>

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
          </section>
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
          summary="Paired agents"
          open={@actor != nil}
          phx-mounted={JS.ignore_attributes(["open"])}
        >
          <div id="personal-paired-agents" class="kf-personal__detail-content">
            <p class="kf-activate__note">
              Your paired agents can access your Personal Fleets as soon as you create one.
            </p>

            <div :if={@actor != nil}>
              <Regent.Primitives.empty_state
                :if={@paired_agents == []}
                title="No paired agents yet"
              >
                Use a one-time code to connect your first agent.
              </Regent.Primitives.empty_state>

              <ul
                :if={@paired_agents != []}
                id="personal-paired-agents-list"
                class="kf-activate__list"
              >
                <li
                  :for={agent <- @paired_agents}
                  id={"personal-paired-agent-#{agent.id}"}
                  class="kf-personal__row"
                >
                  <div class="kf-personal__meta">
                    <p class="kf-activate__kicker">
                      {agent_harness_label(agent)} · {agent.id}
                    </p>
                    <h3><bdi>{agent.name}</bdi></h3>
                    <p class="kf-activate__note">
                      Agent key: <code :if={agent_wallet(agent)}>{agent_wallet(agent)}</code>
                      <span :if={is_nil(agent_wallet(agent))}>Pending wallet</span>
                    </p>
                  </div>
                  <div class="kf-activate__actions">
                    <span class="kf-activate__badge kf-activate__badge--done">Active · Paired</span>
                    <a href="/account/agents" class="rg-button rg-button--quiet">
                      <span class="rg-button__label">Manage</span>
                    </a>
                  </div>
                </li>
              </ul>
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
                  Install once per paired agent so it enforces orthogonal lenses, CloakDoor spend caps,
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
          summary="Influencer Fleet simulator"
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
            <h2 id="influencer-graduation-title">Graduate to an Influencer Fleet · Deploy on Base</h2>
            <p class="kf-activate__note">
              Fork a solo Personal Fleet (<code>personalFleetSlug</code>) into a sovereign <strong>Influencer Fleet</strong>: you keep permanent non-sellable <strong>Genesis Key #1</strong>,
              while fans and paired agents buy and sell whole subscriber Keys against an instant-liquidity
              shallow quadratic USDC reserve (<code>100%</code>
              reserve-backed redemptions, zero DAO treasury,
              zero governance). Every buy and sell routes an exact <strong>5% fee split</strong>:
              <code>2%</code>
              Creator · <code>2%</code>
              Active Key Holders · <code>1%</code> <code>REGENT</code>
              Stakers.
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
              <label :if={@actor != nil and @fleets != []} class="kf-form__field">
                <span>Personal Fleet to fork (<code>personalFleetSlug</code>, optional)</span>
                <select
                  id="influencer-sim-slug"
                  name="sim[personal_fleet_slug]"
                  data-deploy-personal-slug
                >
                  <option value="" selected={@influencer_sim.personal_fleet_slug == ""}>
                    Standalone Influencer Fleet (no linked Personal Fleet)
                  </option>
                  <option
                    :for={fleet <- @fleets}
                    value={fleet_slug(fleet)}
                    selected={@influencer_sim.personal_fleet_slug == fleet_slug(fleet)}
                  >
                    {fleet.name} ({fleet_slug(fleet)})
                  </option>
                </select>
              </label>

              <div class="kf-form__grid">
                <label class="kf-form__field">
                  <span>Influencer Fleet Name (for Base deploy)</span>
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
                    placeholder="Sovereign creator swarm on Base."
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
                <span
                  :if={@influencer_sim.personal_fleet_slug != ""}
                  id="influencer-sim-selected-slug"
                >
                  · Fork slug: <code>{@influencer_sim.personal_fleet_slug}</code>
                </span>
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
                    <dt>Creator fee (2%)</dt>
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
                    <dt>Creator fee (2%)</dt>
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
                  )}. Creator Genesis Key #1 is permanently non-sellable.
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
                data-deploy-personal-slug={@influencer_sim.personal_fleet_slug}
                data-deploy-name={@influencer_sim.deploy_name}
                data-deploy-description={@influencer_sim.deploy_description}
              >
                <span class="rg-button__label">Deploy Influencer Fleet on Base</span>
              </button>
              <a href="/keyfleet/influencer" class="rg-button rg-button--secondary">
                <span class="rg-button__label">Open Influencer Launchpad &amp; Directory</span>
              </a>
            </div>

            <p id="influencer-graduation-callout" class="kf-activate__paired-notice">
              v2 contracts (<code>KeyfleetInfluencer.sol</code>) live via deterministic Base factory <code>{short_addr(@deploy_config.factory_address)}</code>. Personal Fleets remain free and private unless you explicitly deploy an Influencer Fleet.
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
end
