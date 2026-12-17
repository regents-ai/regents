defmodule Regents.Keyfleet.Activation do
  @moduledoc """
  Unified activation status and tailored automation prompts for returning
  Keyfleet Key holders.

  Derives one consistent state machine across every Regents surface
  (`/keyfleet/activate`, `/keyfleet/app`, `/app`, `/account`, `/account/agents`,
  own Key pages, and `Regents.Products.AccountOverview`) from live Key ownership,
  presence (`idle` / `present` / `expiring`), paired agents, and check-in schedules:

    * `:unavailable` — activation status could not be read
    * `:no_keys` — linked wallets hold no Keyfleet Keys
    * `:needs_agent` — holds >= 1 Key, 0 paired agents
    * `:needs_automation` — holds >= 1 Key and >= 1 paired agent, but none have
      an active scheduled check-in (`:check_ins_working` or `:confirming_schedule`),
      including agents whose schedule went `:paused`
    * `:needs_presence` — holds >= 1 Key with active scheduled check-ins, and
      at least one held Key is currently idle (won't count in proposals)
    * `:active` — holds >= 1 Key, scheduled check-ins are active, and all held
      Keys are present (or waiting for automatic start)
  """

  require Logger

  alias RegentAgents.Harness
  alias Regents.Account.Actors.Human
  alias Regents.Keyfleet.{Agents, Fleets, Keys}
  alias Regents.Keyfleet.Agents.CheckInStatus

  @hosted_harnesses [:chatgpt, :claude]
  @transports [:cli, :mcp, :webmcp]

  @type state ::
          :unavailable | :no_keys | :needs_agent | :needs_automation | :needs_presence | :active
  @type transport :: :cli | :mcp | :webmcp

  @doc "Supported automation transports for Keyfleet check-ins."
  def transports, do: @transports

  @doc "Parses a transport query/event param safely, defaulting to `fallback`."
  @spec parse_transport(term(), transport()) :: transport()
  def parse_transport("cli", _fallback), do: :cli
  def parse_transport("mcp", _fallback), do: :mcp
  def parse_transport("webmcp", _fallback), do: :webmcp
  def parse_transport(atom, _fallback) when atom in @transports, do: atom
  def parse_transport(_other, fallback), do: fallback

  @doc """
  Chooses the best default automation transport for a harness or list of paired
  agents: `:mcp` for hosted ChatGPT/Claude apps, `:cli` for local/CLI runtimes.
  """
  @spec default_transport(atom() | String.t() | [map()] | nil) :: transport()
  def default_transport(harness) when harness in @hosted_harnesses, do: :mcp
  def default_transport("chatgpt"), do: :mcp
  def default_transport("claude"), do: :mcp

  def default_transport([%{harness: _} | _] = agents) do
    if Enum.any?(agents, &(&1.harness not in @hosted_harnesses)), do: :cli, else: :mcp
  end

  def default_transport(_other), do: :cli

  @doc """
  Computes the live Keyfleet activation status for `actor`. Returns an empty
  `:no_keys` status for `nil` or non-human actors and `:unavailable` when the
  read fails.
  """
  @spec status(Human.t() | nil, keyword()) :: map()
  def status(actor, opts \\ [])

  def status(%Human{wallet_addresses: wallets} = actor, opts) when is_list(wallets) do
    if wallets == [] do
      empty_status()
    else
      compute_status(actor, wallets, opts)
    end
  rescue
    failure ->
      Logger.warning("Keyfleet activation status read failed: #{inspect(failure.__struct__)}")

      unavailable_status()
  end

  def status(_other, _opts), do: empty_status()

  @doc "Unavailable activation status when the activation read fails."
  def unavailable_status, do: %{empty_status() | state: :unavailable}

  @doc "Empty status when no human is signed in or no Keys are held."
  def empty_status do
    %{
      state: :no_keys,
      needs_attention?: false,
      keys_count: 0,
      idle_keys_count: 0,
      present_keys_count: 0,
      paired_agents_count: 0,
      active_scheduled_agents_count: 0,
      paused_agents_count: 0,
      unscheduled_agents_count: 0,
      fleets: [],
      agents: [],
      primary_fleet_id: nil,
      primary_fleet_name: nil,
      primary_fleet_path: nil,
      primary_key_id: nil,
      activate_path: "/keyfleet/activate"
    }
  end

  @doc "Direct URL path into `/keyfleet/activate` anchored to the next incomplete step."
  @spec activate_path(state(), String.t() | nil) :: String.t()
  def activate_path(state, fleet_id \\ nil) do
    base =
      if is_binary(fleet_id) and fleet_id != "",
        do: "/keyfleet/activate?" <> URI.encode_query(fleet: fleet_id),
        else: "/keyfleet/activate"

    case state do
      :needs_agent -> base <> "#step-pair"
      :needs_automation -> base <> "#step-automate"
      :needs_presence -> base <> "#step-presence"
      _other -> base
    end
  end

  @doc """
  Short `:setup` line passed to `RegentAgents.PairingMessage.text/4` when the
  person holds Keyfleet Keys (or arrived from a Keyfleet route), turning pairing
  and initial Keyfleet verification/scheduling into a single paste whenever the
  runtime supports it.
  """
  @spec pairing_setup_line(map(), atom() | nil, String.t()) :: String.t() | nil
  def pairing_setup_line(%{keys_count: count} = status, harness, origin) when count > 0 do
    fleet_id = status.primary_fleet_id || "fleet_tech_classic"
    fleet_name = status.primary_fleet_name || fleet_id
    key_hint = if status.primary_key_id, do: " (Key ##{status.primary_key_id})", else: ""

    if harness in @hosted_harnesses do
      ~s[After pairing, verify Keyfleet standing in #{fleet_name}#{key_hint} with ] <>
        ~s[keyfleet_fleets_doctor ({"fleet_id": "#{fleet_id}"}), ] <>
        ~s[run keyfleet_fleets_sync, and help me schedule recurring Keyfleet check-ins ] <>
        ~s[(#{origin}/keyfleet/agents/#{harness}).]
    else
      ~s[After pairing, verify Keyfleet standing in #{fleet_name}#{key_hint} using ] <>
        ~s[#{origin}/keyfleet/skill.md (fleet_id: #{fleet_id}), schedule recurring ] <>
        ~s[Keyfleet check-ins every 30-60 minutes with run.kind "scheduled", and run ] <>
        ~s[your first scheduled check-in now.]
    end
  end

  def pairing_setup_line(_status, _harness, _origin), do: nil

  @doc """
  Tailored, copy-paste-ready automation prompt for `transport` (`:cli`, `:mcp`,
  or `:webmcp`), populated with the holder's real fleet id and Key number.
  """
  @spec automation_prompt(transport(), keyword()) :: String.t()
  def automation_prompt(transport, opts \\ []) do
    fleet_id = Keyword.get(opts, :fleet_id) || "fleet_tech_classic"
    fleet_name = Keyword.get(opts, :fleet_name) || Fleets.name(fleet_id)
    key_id = Keyword.get(opts, :token_id)
    origin = Keyword.get(opts, :origin) || "https://regents.sh"
    key_note = if key_id, do: " as Key ##{key_id}", else: ""

    case transport do
      :cli ->
        """
        Set up automated Keyfleet check-ins for #{fleet_name} (`#{fleet_id}`)#{key_note}.

        1. Follow #{origin}/keyfleet/skill.md and verify your standing with:
           regents call keyfleet_fleets_doctor --scope keyfleet -a fleet_id=#{fleet_id} --json
        2. Configure a recurring schedule in your runtime (every 30 to 60 minutes; see #{origin}/keyfleet/agents for your runtime's scheduler) that starts fresh with:
           "Check in on Keyfleet as your keyfleet skill says."
        3. On each scheduled run, sync #{fleet_id} with run: {"kind": "scheduled", "every_minutes": 30}, read new room posts/mentions and open proposals, and report anything needing my decision.
        4. Run the first scheduled check-in right now so Keyfleet confirms your schedule.
        """
        |> String.trim()

      :mcp ->
        """
        Connect to Keyfleet via hosted MCP at #{origin}/mcp/keyfleet and automate check-ins for #{fleet_name} (`#{fleet_id}`)#{key_note}.

        1. Verify access in three read-only calls:
           - get_identity
           - keyfleet_fleets_doctor with {"fleet_id": "#{fleet_id}"}
           - keyfleet_keys_agents with {"fleet_id": "#{fleet_id}"}
        2. For an authorized hourly check-in, call keyfleet_fleets_sync with {"fleet_id":"#{fleet_id}","rooms":[{"slug":"general","after_seq":0}],"graph":{"after_seq":0},"proposals":{"after_seq":0},"run":{"kind":"scheduled","every_minutes":60}}. Use the real interval in minutes. On later visits replace the initial cursors with those from the last processed sync, including yours.mentions.next_cursor as mentions.after.
        3. Set up a recurring scheduled task (hourly or daily, if your runtime supports scheduled tasks) to call keyfleet_fleets_sync for #{fleet_id} and summarize updates or votes for me.
        Note: hosted MCP cannot sign onchain presence transactions; tell me whenever my Key needs Mark present.
        """
        |> String.trim()

      :webmcp ->
        """
        Set up Keyfleet monitoring via WebMCP on #{origin} for #{fleet_name} (`#{fleet_id}`)#{key_note}.

        1. Public browser monitoring: on #{origin}#{Fleets.path(fleet_id)}, call keyfleet_workspace_pulse with {"fleet_id": "#{fleet_id}"} and reuse next_after unchanged as after on each poll (unchanged polls return an empty activity list).
        2. Member reads, writes, and scheduled check-ins require an authenticated transport: open with `regents browser --site keyfleet`, connect hosted MCP at #{origin}/mcp/keyfleet, or use `regents call keyfleet_fleets_sync --scope keyfleet` to send a scheduled sync with run: {"kind": "scheduled", "every_minutes": 60}.
        3. Run your first scheduled check-in now so Keyfleet confirms it.
        """
        |> String.trim()
    end
  end

  defp compute_status(actor, wallets, opts) do
    held_keys =
      Keys.keys_held_everywhere!(wallets,
        actor: actor,
        load: [:idle, :present, :expiring]
      )

    if held_keys == [] do
      empty_status()
    else
      build_status(actor, held_keys, opts)
    end
  end

  defp build_status(actor, held_keys, opts) do
    now = DateTime.utc_now()
    preferred_fleet = Keyword.get(opts, :fleet_id)
    agents = Agents.my_agents(actor)
    fleets = build_fleets(held_keys, agents, now)
    primary = pick_primary_fleet(fleets, preferred_fleet)
    primary_fleet_id = primary && primary.fleet_id
    counts = agent_schedule_counts(fleets)

    idle_keys_count = Enum.count(held_keys, &(&1.idle == true))
    present_keys_count = Enum.count(held_keys, &(&1.present == true))

    state =
      derive_state(
        length(held_keys),
        length(agents),
        counts.active_scheduled,
        idle_keys_count
      )

    %{
      state: state,
      needs_attention?: state in [:needs_agent, :needs_automation, :needs_presence],
      keys_count: length(held_keys),
      idle_keys_count: idle_keys_count,
      present_keys_count: present_keys_count,
      paired_agents_count: length(agents),
      active_scheduled_agents_count: counts.active_scheduled,
      paused_agents_count: counts.paused,
      unscheduled_agents_count: counts.unscheduled,
      fleets: fleets,
      agents: if(primary, do: primary.agents, else: []),
      primary_fleet_id: primary_fleet_id,
      primary_fleet_name: primary && primary.fleet_name,
      primary_fleet_path: primary && primary.fleet_path,
      primary_key_id: primary_key_id(primary),
      activate_path: activate_path(state, primary_fleet_id)
    }
  end

  defp build_fleets(held_keys, agents, now) do
    catalog = Fleets.catalog()
    catalog_order = catalog |> Enum.with_index() |> Map.new(fn {entry, i} -> {entry.id, i} end)
    catalog_by_id = Map.new(catalog, &{&1.id, &1})
    agent_wallets = Enum.map(agents, & &1.wallet)
    keys_by_fleet = Enum.group_by(held_keys, & &1.fleet_id)

    keys_by_fleet
    |> Map.keys()
    |> Enum.sort_by(&Map.get(catalog_order, &1, 999))
    |> Enum.map(fn fid ->
      fleet_keys = Enum.sort_by(keys_by_fleet[fid], & &1.token_id)
      check_ins = Agents.check_ins_by_wallet(agent_wallets, fid)
      build_fleet_entry(fid, fleet_keys, agents, check_ins, Map.get(catalog_by_id, fid), now)
    end)
  end

  defp build_fleet_entry(fid, fleet_keys, agents, check_ins, entry, now) do
    fleet_record = Fleets.get_fleet!(fid)
    fleet_path = (entry && entry.path) || Fleets.path(fid)

    %{
      fleet_id: fid,
      fleet_name: (entry && entry.name) || Fleets.name(fid),
      fleet_path: fleet_path,
      chain_id: fleet_record && fleet_record.chain_id,
      deployed?: fleet_record != nil and fleet_record.manager_address != nil,
      keys: Enum.map(fleet_keys, &format_key(&1, fleet_path)),
      idle_token_ids: for(k <- fleet_keys, k.idle == true, do: k.token_id),
      agents: Enum.map(agents, &agent_in_fleet(&1, Map.get(check_ins, &1.wallet), now))
    }
  end

  defp format_key(key, fleet_path) do
    %{
      token_id: key.token_id,
      owner_wallet: key.owner_wallet,
      idle?: key.idle == true,
      present?: key.present == true,
      expiring?: key.expiring == true,
      key_path: "#{fleet_path}/keys/#{key.token_id}"
    }
  end

  defp agent_schedule_counts(fleets) do
    all_agents = Enum.flat_map(fleets, & &1.agents)

    %{
      active_scheduled: count_unique_agents(all_agents, & &1.scheduled?),
      paused: count_unique_agents(all_agents, & &1.paused?),
      unscheduled: count_unique_agents(all_agents, &(not &1.scheduled?))
    }
  end

  defp count_unique_agents(agents, predicate) do
    agents
    |> Enum.filter(predicate)
    |> Enum.uniq_by(& &1.wallet)
    |> length()
  end

  defp primary_key_id(%{idle_token_ids: [first_idle | _]}), do: first_idle
  defp primary_key_id(%{keys: [%{token_id: first_key} | _]}), do: first_key
  defp primary_key_id(_other), do: nil

  @doc false
  def derive_state(0, _agents, _scheduled, _idle), do: :no_keys
  def derive_state(_keys, 0, _scheduled, _idle), do: :needs_agent
  def derive_state(_keys, _agents, 0, _idle), do: :needs_automation
  def derive_state(_keys, _agents, _scheduled, idle) when idle > 0, do: :needs_presence
  def derive_state(_keys, _agents, _scheduled, 0), do: :active

  defp pick_primary_fleet(fleets, preferred_fleet) do
    Enum.find(fleets, &(&1.fleet_id == preferred_fleet)) ||
      Enum.find(fleets, &(&1.idle_token_ids != [])) ||
      List.first(fleets)
  end

  defp agent_in_fleet(agent, check_in, now) do
    {status, label} = CheckInStatus.derive(check_in, now)
    {schedule_status, _} = CheckInStatus.derive(without_session(check_in), now)
    light = CheckInStatus.light(check_in, now)

    %{
      id: agent.id,
      name: agent.name,
      harness: agent.harness,
      harness_label: Harness.label(agent.harness),
      wallet: agent.wallet,
      transport: default_transport(agent.harness),
      status: status,
      schedule_status: schedule_status,
      status_label: label,
      light: Atom.to_string(light),
      scheduled?: schedule_status in [:check_ins_working, :confirming_schedule],
      paused?: schedule_status == :paused,
      schedule_minutes: check_in && check_in.schedule_minutes,
      last_check_in_at: check_in && check_in.last_check_in_at,
      last_contact_at: agent.last_contact_at
    }
  end

  defp without_session(nil), do: nil
  defp without_session(check_in), do: %{check_in | last_session_at: nil}
end
