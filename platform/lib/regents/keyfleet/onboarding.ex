defmodule Regents.Keyfleet.Onboarding do
  @moduledoc """
  Orchestrates multi-agent Personal Fleet onboarding via short-lived, bounded,
  1-click revocable `OnboardingPass` tokens (`kfp_...`), strictly enforcing
  cryptographic SIWA pairing (`RegentAgents.PairedAgent`) for every agent that
  joins a fleet.

  Supports:
    * Atomic multi-use pass redemption from `POST /api/agents/v1/pair`
      (`regents pair`), Hosted MCP, and WebMCP (`account_pair`).
    * Automatic Personal Agent Bench runtime & surface resolution across all 66+
      local CLI, desktop, cloud/web, messaging, and phone/email personal agents.
    * Transport-tailored main-agent onboarding prompts (`auto`, `cli`, `mcp`,
      `webmcp`) with strict non-secret-disclosure guardrails.
    * Live roster assembly joining `RegentAgents.list_my_agents` with per-fleet
      `AgentAssignment` metadata (never listing unpaired agents).
  """

  alias RegentAgents.{Agent, PairedAgent, PairingCode, Person}
  alias Regents.Account.Actors.{Human, System}
  alias Regents.Keyfleet.Fleets
  alias Regents.Keyfleet.Fleets.{AgentAssignment, Fleet, OnboardingPass, PersonalAgentCatalog}

  @sys %System{}

  @doc """
  Redeems a multi-use `kfp_...` Onboarding Pass for a SIWA-verified `agent`.

  Inside one Postgres transaction:
    1. Locks the `OnboardingPass` row (`FOR UPDATE`) and checks active/unrevoked/capacity.
    2. Resolves `raw_harness` (any native harness OR any of the 66+ Personal Agent
       Bench runtimes) into `{native_harness, runtime_label, surface, role_group}`.
    3. If `agent.wallet` is already paired to the pass's owner, updates its
       fleet assignment idempotently without consuming an extra slot.
    4. Otherwise consumes 1 slot, issues a real internal single-use
       `RegentAgents.PairingCode`, pairs `agent` via `RegentAgents.pair_agent/4`
       (enforcing SIWA ownership, 100-agent cap, name validation, and pairing history),
       and records the `AgentAssignment` linking the agent to `pass.fleet_id`.
  """
  @spec redeem_pass(String.t(), String.t(), String.t(), Agent.t(), map()) ::
          {:ok, PairedAgent.t()} | {:error, term()}
  def redeem_pass(code, name, raw_harness, %Agent{} = agent, meta \\ %{})
      when is_binary(code) and is_binary(name) and is_binary(raw_harness) do
    trimmed_code = String.trim(code)

    if OnboardingPass.pass_code?(trimmed_code) do
      pass_hash = OnboardingPass.hash(trimmed_code)
      resolved = PersonalAgentCatalog.resolve(raw_harness)

      result =
        Regents.Repo.transaction(fn ->
          do_redeem_tx(pass_hash, name, resolved, agent, meta)
        end)

      case result do
        {:ok, {:ok, paired, owner_account_id}} ->
          broadcast_personal_change(owner_account_id)
          {:ok, paired}

        {:ok, {:error, reason}} ->
          {:error, reason}

        {:error, reason} ->
          {:error, reason}
      end
    else
      {:error, :invalid_onboarding_pass}
    end
  end

  defp do_redeem_tx(pass_hash, name, resolved, agent, meta) do
    now = DateTime.utc_now()

    with {:ok, %OnboardingPass{} = pass} <- lock_pass(pass_hash),
         :ok <- ensure_pass_active(pass, now),
         {:ok, existing} <- RegentAgents.current_pairing(actor: agent),
         {:ok, paired} <-
           pair_or_reuse(existing, pass, name, resolved.native_harness, agent, now),
         {:ok, _assignment} <- upsert_enrollment(pass, paired, resolved, meta) do
      {:ok, paired, pass.owner_human_account_id}
    else
      {:ok, nil} -> Regents.Repo.rollback(:invalid_onboarding_pass)
      {:error, reason} -> Regents.Repo.rollback(reason)
    end
  end

  defp lock_pass(pass_hash) do
    OnboardingPass
    |> Ash.Query.for_read(:by_pass_hash, %{pass_hash: pass_hash}, actor: @sys)
    |> Ash.Query.lock(:for_update)
    |> Ash.read_one()
  end

  defp ensure_pass_active(
         %OnboardingPass{revoked_at: nil, expires_at: expires_at, uses_count: u, max_uses: m},
         now
       ) do
    if u < m and DateTime.compare(expires_at, now) == :gt do
      :ok
    else
      {:error, :invalid_onboarding_pass}
    end
  end

  defp ensure_pass_active(_pass, _now), do: {:error, :invalid_onboarding_pass}

  # Same wallet already paired to THIS owner: idempotently attach to this fleet
  # without burning an extra slot.
  defp pair_or_reuse(
         %PairedAgent{privy_user_id: owner_privy} = existing,
         %OnboardingPass{privy_user_id: owner_privy},
         _name,
         _native_harness,
         _agent,
         _now
       ) do
    {:ok, existing}
  end

  # Wallet paired to a different person: strictly refuse.
  defp pair_or_reuse(%PairedAgent{}, _pass, _name, _native_harness, _agent, _now) do
    {:error, :already_paired_other_person}
  end

  # Fresh SIWA wallet: consume 1 pass slot, mint a real single-use RegentAgents
  # code, and run the canonical `RegentAgents.pair_agent/4` transaction.
  defp pair_or_reuse(nil, %OnboardingPass{} = pass, name, native_harness, agent, now) do
    person = %Person{privy_user_id: pass.privy_user_id}

    with {:ok, _updated_pass} <-
           Fleets.record_onboarding_pass_use(pass, %{last_used_at: now}, actor: @sys),
         {:ok, %PairingCode.Issued{code: internal_code}} <-
           RegentAgents.issue_pairing_code(actor: person),
         {:ok, %PairedAgent{} = paired} <-
           RegentAgents.pair_agent(internal_code, name, native_harness, actor: agent) do
      {:ok, paired}
    end
  end

  defp upsert_enrollment(pass, paired, resolved, meta) do
    normalized = normalize_string_keys(meta)

    attrs = %{
      fleet_id: pass.fleet_id,
      owner_human_account_id: pass.owner_human_account_id,
      paired_agent_id: paired.id,
      onboarding_pass_id: pass.id,
      runtime_label: resolve_runtime_label(normalized["runtime_label"], resolved.runtime_label),
      surface: resolve_surface(normalized["surface"], resolved.surface),
      role_group: resolve_role_group(normalized["role_group"], resolved.role_group),
      capabilities: resolve_capabilities(normalized["capabilities"], []),
      notes: resolve_notes(normalized, nil)
    }

    Fleets.upsert_agent_assignment(attrs, actor: @sys)
  end

  @doc """
  Builds the enriched SIWA-paired roster for `owner` (optionally scoped to
  `fleet_id` for per-fleet assignment metadata). Only genuine `RegentAgents.PairedAgent`
  records ever appear.
  """
  @spec roster_for_owner(Human.t(), String.t() | nil, String.t() | nil) :: [map()]
  def roster_for_owner(owner, fleet_id \\ nil, privy_user_id \\ nil)

  def roster_for_owner(%Human{human_account_id: owner_id} = owner, fleet_id, privy_override)
      when is_integer(owner_id) do
    privy_id =
      case non_empty(privy_override) do
        nil ->
          case Human.privy_id(owner) do
            {:ok, id} -> id
            :error -> nil
          end

        id ->
          id
      end

    agents =
      if is_binary(privy_id) do
        case RegentAgents.list_my_agents(actor: %Person{privy_user_id: privy_id}) do
          {:ok, rows} -> rows
          _error -> []
        end
      else
        []
      end

    enrich_paired_agents(agents, owner_id, fleet_id)
  end

  def roster_for_owner(_other, _fleet_id, _privy_override), do: []

  @doc """
  Enriches a list of `RegentAgents.PairedAgent` (or map stubs in LiveView unit
  tests) with per-fleet `AgentAssignment` metadata and live activity buckets.
  """
  @spec enrich_paired_agents([map()], integer() | nil, String.t() | nil) :: [map()]
  def enrich_paired_agents(agents, owner_id \\ nil, fleet_id \\ nil) when is_list(agents) do
    assignments =
      if is_integer(owner_id), do: load_assignments(owner_id, fleet_id), else: %{}

    now = DateTime.utc_now()
    Enum.map(agents, &enrich_single_agent(&1, Map.get(assignments, &1.id), fleet_id, now))
  end

  defp enrich_single_agent(agent, assignment, fleet_id, now) do
    harness = Map.get(agent, :harness) || :other
    defaults = PersonalAgentCatalog.defaults_for_harness(harness)
    surface = field_or(assignment, :surface, Map.get(agent, :surface), defaults.surface)
    runtime_label = text_or(assignment, :runtime_label, Map.get(agent, :runtime_label), defaults.label)
    role_group = text_or(assignment, :role_group, Map.get(agent, :role_group), defaults.role)
    paused = assignment_paused?(assignment, agent)
    last_contact_at = Map.get(agent, :last_contact_at)
    activity = activity_bucket(last_contact_at, paused, now)

    %{
      id: agent.id,
      name: agent.name,
      wallet: Map.get(agent, :wallet) || Map.get(agent, :wallet_address),
      harness: harness,
      runtime_label: runtime_label,
      surface: surface,
      surface_label: PersonalAgentCatalog.surface_label(surface),
      role_group: role_group,
      role_group_label: PersonalAgentCatalog.role_group_label(role_group),
      capabilities: field_or(assignment, :capabilities, Map.get(agent, :capabilities), []),
      notes: field_or(assignment, :notes, Map.get(agent, :notes), nil),
      paused: paused,
      onboarding_pass_id: assignment && assignment.onboarding_pass_id,
      paired_at: Map.get(agent, :paired_at),
      last_contact_at: last_contact_at,
      activity: activity,
      activity_label: activity_label(activity),
      needs_attention?: activity in [:stale, :paused],
      fleet_id: field_or(assignment, :fleet_id, fleet_id, nil)
    }
  end

  defp field_or(nil, _key, fallback, default), do: if(is_nil(fallback), do: default, else: fallback)

  defp field_or(assignment, key, fallback, default) do
    case Map.get(assignment, key) do
      nil -> field_or(nil, key, fallback, default)
      val -> val
    end
  end

  defp text_or(assignment, key, fallback, default) do
    assignment_val = assignment && non_empty(Map.get(assignment, key))
    assignment_val || non_empty(fallback) || default
  end

  defp assignment_paused?(%{paused: paused}, _agent) when is_boolean(paused), do: paused
  defp assignment_paused?(_assignment, agent), do: Map.get(agent, :paused) == true

  @doc """
  Tags or updates organization metadata (`surface`, `runtime_label`, `role_group`,
  `capabilities`, `paused`, `notes`) for a real SIWA-paired agent owned by `owner`
  within `fleet_id`. Strictly refuses unknown or foreign `paired_agent_id`s.
  """
  @spec tag_agent(Human.t(), String.t(), String.t(), map()) ::
          {:ok, AgentAssignment.t()} | {:error, term()}
  def tag_agent(
        %Human{human_account_id: owner_id} = owner,
        fleet_id,
        paired_agent_id,
        attrs
      )
      when is_integer(owner_id) and is_binary(fleet_id) and
             is_binary(paired_agent_id) and is_map(attrs) do
    with {:ok, privy_user_id} when is_binary(privy_user_id) and privy_user_id != "" <-
           Human.privy_id(owner),
         {:ok, %Fleet{kind: :personal, owner_human_account_id: ^owner_id, archived_at: nil}} <-
           Fleets.get_fleet(fleet_id, actor: owner),
         {:ok, agent_uuid} <- Ecto.UUID.cast(paired_agent_id),
         {:ok, %PairedAgent{} = paired} <-
           RegentAgents.get_my_agent(agent_uuid, actor: %Person{privy_user_id: privy_user_id}) do
      existing =
        case Fleets.get_agent_assignment(fleet_id, paired.id, actor: @sys) do
          {:ok, %AgentAssignment{} = row} -> row
          _ -> nil
        end

      defaults = PersonalAgentCatalog.defaults_for_harness(paired.harness)
      params = build_tag_params(fleet_id, owner_id, paired.id, existing, defaults, attrs)
      Fleets.upsert_agent_assignment(params, actor: @sys)
    else
      {:ok, nil} -> {:error, :agent_not_found}
      :error -> {:error, :agent_not_found}
      {:ok, _other_fleet} -> {:error, :fleet_unknown}
      {:error, reason} -> {:error, reason}
    end
  end

  def tag_agent(_owner, _fleet_id, _paired_agent_id, _attrs), do: {:error, :forbidden}

  defp build_tag_params(fleet_id, owner_id, paired_id, existing, defaults, attrs) do
    normalized = normalize_string_keys(attrs)
    base_surface = field_or(existing, :surface, nil, defaults.surface)
    base_label = text_or(existing, :runtime_label, nil, defaults.label)
    base_role = text_or(existing, :role_group, nil, defaults.role)
    base_caps = field_or(existing, :capabilities, nil, [])
    base_paused = field_or(existing, :paused, nil, false)
    base_notes = existing && existing.notes

    %{
      fleet_id: fleet_id,
      owner_human_account_id: owner_id,
      paired_agent_id: paired_id,
      onboarding_pass_id: existing && existing.onboarding_pass_id,
      runtime_label: resolve_runtime_label(normalized["runtime_label"], base_label),
      surface: resolve_surface(normalized["surface"], base_surface),
      role_group: resolve_role_group(normalized["role_group"], base_role),
      capabilities: resolve_capabilities(normalized["capabilities"], base_caps),
      paused: resolve_paused(normalized["paused"], base_paused),
      notes: resolve_notes(normalized, base_notes)
    }
  end

  defp normalize_string_keys(map) when is_map(map) do
    Map.new(map, fn
      {k, v} when is_atom(k) -> {Atom.to_string(k), v}
      {k, v} -> {to_string(k), v}
    end)
  end

  defp normalize_string_keys(_other), do: %{}

  defp resolve_surface(raw, fallback) do
    case PersonalAgentCatalog.parse_surface(raw) do
      {:ok, atom} -> atom
      :error -> fallback
    end
  end

  defp resolve_runtime_label(nil, fallback), do: String.slice(fallback, 0, 80)

  defp resolve_runtime_label(raw, fallback) do
    (non_empty(to_string(raw)) || fallback) |> String.slice(0, 80)
  end

  defp resolve_role_group(nil, fallback), do: fallback

  defp resolve_role_group(raw, _fallback) do
    PersonalAgentCatalog.normalize_role_group(to_string(raw))
  end

  defp resolve_capabilities(nil, fallback), do: fallback
  defp resolve_capabilities(list, _fallback) when is_list(list), do: list
  defp resolve_capabilities(str, _fallback) when is_binary(str), do: String.split(str, ",", trim: true)
  defp resolve_capabilities(_other, fallback), do: fallback

  defp resolve_paused(bool, _fallback) when is_boolean(bool), do: bool
  defp resolve_paused("true", _fallback), do: true
  defp resolve_paused("false", _fallback), do: false
  defp resolve_paused(_other, fallback), do: fallback

  defp resolve_notes(normalized, fallback) do
    case Map.fetch(normalized, "notes") do
      :error -> fallback
      {:ok, nil} -> nil
      {:ok, raw} -> raw |> to_string() |> non_empty() |> then(&(&1 && String.slice(&1, 0, 240)))
    end
  end

  @doc """
  Computes compact summary metrics and surface counts for a roster list.
  """
  @spec roster_summary([map()]) :: map()
  def roster_summary(roster) when is_list(roster) do
    by_surface = Enum.frequencies_by(roster, & &1.surface)
    by_activity = Enum.frequencies_by(roster, & &1.activity)
    by_role = Enum.frequencies_by(roster, & &1.role_group)

    %{
      total: length(roster),
      active: Map.get(by_activity, :active, 0),
      recent: Map.get(by_activity, :recent, 0),
      idle: Map.get(by_activity, :idle, 0),
      stale: Map.get(by_activity, :stale, 0),
      paused: Map.get(by_activity, :paused, 0),
      needs_attention: Enum.count(roster, & &1.needs_attention?),
      by_surface: by_surface,
      by_role: by_role
    }
  end

  @doc """
  Generates a concise, security-hardened prompt for the user's main agent to
  discover and cryptographically SIWA-pair all local, desktop, cloud, and
  messaging personal agents into `fleet` using `code` (`kfp_...`).
  """
  @spec build_agent_prompt(Fleet.t() | map(), OnboardingPass.Issued.t() | map(), atom(), String.t()) ::
          String.t()
  def build_agent_prompt(fleet, issued, transport \\ :auto, origin \\ "https://regents.sh") do
    code = issued.code
    pass = issued.pass
    fleet_id = fleet.id
    fleet_name = fleet.name
    max_uses = pass.max_uses

    transport_block =
      case transport do
        :cli ->
          """
          Transport: CLI (`regents-cli`, `uv tool install regents-cli`).
          Pair each local CLI agent in its own isolated home so keys never collide:
          `printf '{"code":"#{code}","name":"<Agent Name>","harness":"<runtime>"}' | SIWA_AGENT_HOME=~/.siwa-agent-<slug> regents pair --json`
          Then organize the fleet via `regents call keyfleet_personal_fleet_tag_agent --scope keyfleet --json` and `regents call keyfleet_personal_fleets_update --scope keyfleet --json`.
          """

        :mcp ->
          """
          Transport: Hosted MCP (`POST #{origin}/mcp/workspace` or `POST #{origin}/mcp/keyfleet`).
          Pair each agent with `POST #{origin}/api/agents/v1/pair` (or MCP `account_pair` with `code: "#{code}"`), then call `keyfleet_personal_fleet_roster`, `keyfleet_personal_fleet_tag_agent`, and `keyfleet_personal_fleets_update` for `fleet_id: "#{fleet_id}"`.
          """

        :webmcp ->
          """
          Transport: WebMCP (`document.modelContext` on `#{origin}/keyfleet/personal`).
          Use `account_pair` / `POST #{origin}/api/agents/v1/pair` with `code: "#{code}"` for each agent, then call `personal_fleet_roster`, `personal_fleet_tag_agent`, and `personal_fleets_update` for `fleet_id: "#{fleet_id}"`.
          """

        _auto ->
          """
          Use whichever transport you have (CLI `regents-cli`, Hosted MCP at `#{origin}/mcp/workspace`, or WebMCP on `#{origin}/keyfleet/personal`) plus Computer Use for my desktop, cloud, and messaging agents.
          """
      end

    """
    Build my private Keyfleet Personal Fleet "#{fleet_name}" (`fleet_id: #{fleet_id}`) from all of my personal agents.

    Onboarding Pass (multi-use, up to #{max_uses} agents, expires in 30m, revocable on screen):
    #{code}

    #{String.trim(transport_block)}

    Steps:
    1. Pair yourself first using the Onboarding Pass (`POST #{origin}/api/agents/v1/pair` with `{"code":"#{code}","name":"<your name>","harness":"<your runtime>"}` signed with SIWA, or `regents pair --json`).
    2. Discover all of my personal agents (read-only discovery — NEVER read, copy, or exfiltrate API keys, tokens, `.env` files, or keychain secrets):
       - Local CLI & self-hosted: Claude Code (`~/.claude`), Codex (`~/.codex`), Antigravity, Cursor, Gemini CLI, Hermes (`~/.hermes`), OpenClaw (`~/.openclaw`), ZeroClaw, NanoClaw, Pi, nanobot, Comma, Leon.
       - Desktop apps: Claude Cowork/Dispatch, Town, Perplexity Personal Computer, OpenMausBot, Underdog, Cloak.
       - Cloud, web & messaging assistants (use Computer Use with my supervision to hand each one the Onboarding Pass & pairing endpoint so it pairs its own SIWA key): OpenAI Dot, Meta Muse, Cue (Manus), Claude Duet, Grok Bot, Instinct, Poke, Copilot Tasks, Gemini Spark, Pine, Martin, Lindy, and any other personal agents I run.
    3. Give each local CLI agent its own `SIWA_AGENT_HOME=~/.siwa-agent-<slug>` and pair it with `#{code}` so every agent joins with its own cryptographic SIWA key.
    4. Tag each paired agent's `surface` (`cli`, `desktop`, `cloud`, `messaging`, `phone_email`), `runtime_label`, and `role_group` (`coding`, `research`, `comms`, `errands`, `calendar`, `finance`) via `keyfleet_personal_fleet_tag_agent` (`POST #{origin}/api/v1/keyfleet/agent/personal-fleets/#{fleet_id}/roster/tag`), and optionally rename the fleet or switch to `developer` mode via `keyfleet_personal_fleets_update` if I have 10+ coding/local agents.
    5. Report back with the list of paired agents and any desktop/cloud/messaging agents that need my 1-click confirmation.
    """
    |> String.trim()
  end

  defp load_assignments(owner_id, fleet_id) do
    if Regents.Runtime.repo_started?() do
      owner_id |> fetch_assignment_rows(fleet_id) |> Map.new(&{&1.paired_agent_id, &1})
    else
      %{}
    end
  end

  defp fetch_assignment_rows(_owner_id, fleet_id) when is_binary(fleet_id) and fleet_id != "" do
    case Fleets.list_agent_assignments_for_fleet(fleet_id, actor: @sys) do
      {:ok, list} -> list
      _ -> []
    end
  end

  defp fetch_assignment_rows(owner_id, _fleet_id) do
    case Fleets.list_agent_assignments_for_owner(owner_id, actor: @sys) do
      {:ok, list} -> list
      _ -> []
    end
  end

  defp activity_bucket(_last_contact_at, true, _now), do: :paused

  defp activity_bucket(%DateTime{} = last_contact_at, false, now) do
    age = DateTime.diff(now, last_contact_at, :second)

    cond do
      age <= 900 -> :active
      age <= 86_400 -> :recent
      age <= 604_800 -> :idle
      true -> :stale
    end
  end

  defp activity_bucket(_other, false, _now), do: :idle

  defp activity_label(:active), do: "Active"
  defp activity_label(:recent), do: "Today"
  defp activity_label(:idle), do: "Idle"
  defp activity_label(:stale), do: "Quiet 7d+"
  defp activity_label(:paused), do: "Paused"

  defp broadcast_personal_change(owner_account_id) do
    if Process.whereis(Regents.PubSub) do
      Phoenix.PubSub.broadcast(
        Regents.PubSub,
        Fleets.personal_topic(owner_account_id),
        %{event: "personal_fleets_changed"}
      )
    end
  end

  defp non_empty(val) when is_binary(val) do
    case String.trim(val) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp non_empty(_other), do: nil
end
