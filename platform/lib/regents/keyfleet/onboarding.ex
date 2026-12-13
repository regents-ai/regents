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
  alias Regents.Keyfleet.Onboarding.Guard

  @sys %System{}
  # Grace window (seconds) for an already-paired wallet to retry an expired pass idempotently
  # if its first successful HTTP response dropped over the network.
  @idempotent_late_retry_grace_s 600

  @doc """
  Redeems a multi-use `kfp_...` Onboarding Pass for a SIWA-verified `agent`.

  Protected by `Guard` BEFORE taking any Postgres lock:
    * Fast-rejects cached revoked/expired/exhausted/locked/unknown passes in ETS
      (zero DB queries under a 1M-follower leak stampede).
    * Enforces per-IP failure budgets (`10 / 60s`), per-pass burst budgets
      (`30 / 60s`), and multi-IP / failure-spike automatic abuse locking.
    * Serializes multi-pass retries per owner via `RegentAgents.lock/1` so
      concurrent parallel pairings never hit `unique_violation`.
    * Handles same-owner retries idempotently without burning extra slots, and
      broadcasts PubSub updates strictly AFTER the transaction commits.
  """
  @spec redeem_pass(String.t(), String.t(), String.t(), Agent.t(), map()) ::
          {:ok, PairedAgent.t()} | {:error, term()}
  def redeem_pass(code, name, raw_harness, %Agent{} = agent, meta \\ %{})
      when is_binary(code) and is_binary(name) and is_binary(raw_harness) do
    trimmed_code = String.trim(code)
    normalized_meta = normalize_string_keys(meta)
    client_tag = non_empty(normalized_meta["client_tag"])

    if OnboardingPass.pass_code?(trimmed_code) do
      pass_hash = OnboardingPass.hash(trimmed_code)
      run_guarded_redemption(pass_hash, name, raw_harness, agent, normalized_meta, client_tag)
    else
      _ =
        Guard.record_failure(
          OnboardingPass.hash(trimmed_code),
          client_tag,
          :invalid_onboarding_pass
        )

      {:error, :invalid_onboarding_pass}
    end
  end

  defp run_guarded_redemption(pass_hash, name, raw_harness, agent, meta, client_tag) do
    case Guard.precheck(pass_hash, client_tag) do
      :ok ->
        resolved = PersonalAgentCatalog.resolve(raw_harness)
        execute_redemption_tx(pass_hash, name, resolved, agent, meta, client_tag)

      {:trip_abuse_lock, lock_reason} ->
        _ = trip_abuse_lock(pass_hash, lock_reason)
        {:error, :pass_locked_abuse}

      {:error, :pass_rate_limited, retry_after} ->
        {:error, {:pass_rate_limited, retry_after}}

      {:error, terminal_reason} ->
        {:error, terminal_reason}
    end
  end

  defp execute_redemption_tx(pass_hash, name, resolved, agent, meta, client_tag) do
    result =
      Regents.Repo.transaction(fn ->
        do_redeem_tx(pass_hash, name, resolved, agent, meta)
      end)

    case result do
      {:ok, {:ok, paired, owner_account_id, privy_user_id}} ->
        RegentAgents.announce(privy_user_id)
        broadcast_personal_change(owner_account_id)
        {:ok, paired}

      {:ok, {:error, reason}} ->
        handle_redemption_failure(pass_hash, client_tag, reason)

      {:error, reason} ->
        handle_redemption_failure(pass_hash, client_tag, reason)
    end
  end

  defp handle_redemption_failure(pass_hash, client_tag, reason) do
    atom = failure_atom(reason)

    case Guard.record_failure(pass_hash, client_tag, atom) do
      {:trip_abuse_lock, lock_reason} ->
        _ = trip_abuse_lock(pass_hash, lock_reason)
        {:error, :pass_locked_abuse}

      :ok ->
        {:error, reason}
    end
  end

  defp failure_atom(atom) when is_atom(atom), do: atom
  defp failure_atom({atom, _detail}) when is_atom(atom), do: atom
  defp failure_atom(_other), do: :pairing_error

  defp do_redeem_tx(pass_hash, name, resolved, agent, meta) do
    now = DateTime.utc_now()

    with {:ok, %OnboardingPass{} = pass} <- lock_pass(pass_hash),
         :ok <- ensure_not_revoked_or_locked(pass),
         :ok <- lock_owner_serial(pass.privy_user_id),
         {:ok, existing} <- RegentAgents.current_pairing(actor: agent),
         {:ok, paired, reused?} <-
           pair_or_reuse(existing, pass, name, resolved.native_harness, agent, now),
         {:ok, _assignment} <- maybe_upsert_enrollment(pass, paired, resolved, meta, reused?, now) do
      {:ok, paired, pass.owner_human_account_id, pass.privy_user_id}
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

  defp lock_owner_serial(privy_user_id) do
    RegentAgents.lock(privy_user_id)
    :ok
  end

  defp ensure_not_revoked_or_locked(%OnboardingPass{locked_at: %DateTime{}}),
    do: {:error, :pass_locked_abuse}

  defp ensure_not_revoked_or_locked(%OnboardingPass{revoked_at: %DateTime{}}),
    do: {:error, :pass_revoked}

  defp ensure_not_revoked_or_locked(%OnboardingPass{}), do: :ok

  # Same wallet already paired to THIS owner: idempotent retry without burning a slot.
  # Still succeeds if the pass just hit capacity or expired within the retry grace window
  # (as long as the owner did not revoke or abuse-lock it).
  defp pair_or_reuse(
         %PairedAgent{privy_user_id: owner_privy} = existing,
         %OnboardingPass{privy_user_id: owner_privy, expires_at: expires_at},
         _name,
         _native_harness,
         _agent,
         now
       ) do
    grace_deadline = DateTime.add(expires_at, @idempotent_late_retry_grace_s, :second)

    if DateTime.compare(grace_deadline, now) == :gt do
      {:ok, existing, true}
    else
      {:error, :pass_expired}
    end
  end

  # Wallet paired to a different person: strictly refuse.
  defp pair_or_reuse(%PairedAgent{}, _pass, _name, _native_harness, _agent, _now) do
    {:error, :already_paired_other_person}
  end

  # Fresh SIWA wallet: verify expiry + capacity, consume 1 pass slot, mint a real
  # single-use RegentAgents code, and run canonical `RegentAgents.pair_agent/4`.
  defp pair_or_reuse(nil, %OnboardingPass{} = pass, name, native_harness, agent, now) do
    cond do
      DateTime.compare(pass.expires_at, now) != :gt ->
        {:error, :pass_expired}

      pass.uses_count >= pass.max_uses ->
        {:error, :pass_exhausted}

      true ->
        person = %Person{privy_user_id: pass.privy_user_id}

        with {:ok, _updated_pass, _notes} <-
               Fleets.record_onboarding_pass_use(
                 pass,
                 %{last_used_at: now},
                 actor: @sys,
                 return_notifications?: true
               ),
             {:ok, %PairingCode.Issued{code: internal_code}} <-
               RegentAgents.issue_pairing_code(actor: person),
             {:ok, %PairedAgent{} = paired} <-
               RegentAgents.pair_agent(internal_code, name, native_harness, actor: agent) do
          {:ok, paired, false}
        end
    end
  end

  defp maybe_upsert_enrollment(pass, paired, resolved, meta, true, now) do
    if DateTime.compare(pass.expires_at, now) == :gt do
      upsert_enrollment(pass, paired, resolved, meta)
    else
      {:ok, nil}
    end
  end

  defp maybe_upsert_enrollment(pass, paired, resolved, meta, false, _now) do
    upsert_enrollment(pass, paired, resolved, meta)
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

    case Fleets.upsert_agent_assignment(attrs, actor: @sys, return_notifications?: true) do
      {:ok, assignment, _notes} -> {:ok, assignment}
      {:error, error} -> {:error, error}
    end
  end

  @doc """
  Automatically locks a leaked pass in Postgres + ETS after multi-IP or failure-spike
  detection and broadcasts an immediate update to the owner's LiveView.
  """
  @spec trip_abuse_lock(String.t(), String.t()) :: :ok
  def trip_abuse_lock(pass_hash, reason) when is_binary(pass_hash) do
    Guard.mark_terminal(pass_hash, :pass_locked_abuse)

    case OnboardingPass
         |> Ash.Query.for_read(:by_pass_hash, %{pass_hash: pass_hash}, actor: @sys)
         |> Ash.read_one() do
      {:ok, %OnboardingPass{locked_at: nil} = pass} ->
        case Fleets.lock_onboarding_pass_abuse(pass, %{lock_reason: reason}, actor: @sys) do
          {:ok, locked} ->
            broadcast_personal_change(locked.owner_human_account_id)
            :ok

          _ ->
            :ok
        end

      _other ->
        :ok
    end
  end

  @doc """
  Revokes a single Onboarding Pass owned by `actor` and immediately poisons its
  ETS cache entry so further redemptions stop without touching Postgres.
  """
  @spec revoke_pass(Human.t(), OnboardingPass.t()) :: {:ok, OnboardingPass.t()} | {:error, term()}
  def revoke_pass(%Human{} = actor, %OnboardingPass{} = pass) do
    case Fleets.revoke_onboarding_pass(pass, actor: actor) do
      {:ok, revoked} ->
        Guard.mark_terminal(revoked.pass_hash, :pass_revoked)
        {:ok, revoked}

      {:error, error} ->
        {:error, error}
    end
  end

  @doc "Revokes every currently active Onboarding Pass for `fleet_id` owned by `actor`."
  @spec revoke_all_passes(Human.t(), String.t()) :: {:ok, non_neg_integer()} | {:error, term()}
  def revoke_all_passes(%Human{} = actor, fleet_id) when is_binary(fleet_id) do
    case Fleets.list_onboarding_passes(fleet_id, actor: actor) do
      {:ok, passes} ->
        count =
          passes
          |> Enum.filter(&OnboardingPass.active?/1)
          |> Enum.count(fn pass -> match?({:ok, _}, revoke_pass(actor, pass)) end)

        {:ok, count}

      {:error, error} ->
        {:error, error}
    end
  end

  @doc """
  Updates `max_uses` in-place when `pass` is active and unused (preventing pass spam
  when clicking capacity buttons), or issues a fresh pass if `pass` was already used.
  """
  @spec set_pass_capacity(Human.t(), Fleet.t() | map(), OnboardingPass.t() | nil, pos_integer()) ::
          {:updated, OnboardingPass.t()}
          | {:issued, OnboardingPass.Issued.t()}
          | {:error, term()}
  def set_pass_capacity(%Human{} = actor, fleet, %OnboardingPass{} = pass, max_uses)
      when is_integer(max_uses) do
    if OnboardingPass.active?(pass) and (pass.uses_count || 0) == 0 do
      case Fleets.update_onboarding_pass_capacity(pass, %{max_uses: max_uses}, actor: actor) do
        {:ok, updated} ->
          Guard.clear_terminal(updated.pass_hash)
          {:updated, updated}

        {:error, _err} ->
          issue_fresh_capacity_pass(actor, fleet.id, max_uses)
      end
    else
      issue_fresh_capacity_pass(actor, fleet.id, max_uses)
    end
  end

  def set_pass_capacity(%Human{} = actor, fleet, _nil_pass, max_uses) do
    issue_fresh_capacity_pass(actor, fleet.id, max_uses)
  end

  defp issue_fresh_capacity_pass(actor, fleet_id, max_uses) do
    case Fleets.issue_onboarding_pass(%{fleet_id: fleet_id, max_uses: max_uses}, actor: actor) do
      {:ok, %OnboardingPass.Issued{} = issued} -> {:issued, issued}
      {:error, error} -> {:error, error}
    end
  end

  @doc """
  1-click viral-leak incident recovery: revokes `pass_id` (if still active),
  poisons its ETS cache, and unpairs every SIWA `PairedAgent` that was enrolled
  via that pass while leaving pre-existing legitimate agents untouched.
  """
  @spec quarantine_pass(Human.t(), String.t(), String.t()) ::
          {:ok, %{pass: OnboardingPass.t(), unpaired_count: non_neg_integer()}} | {:error, term()}
  def quarantine_pass(%Human{human_account_id: owner_id} = actor, fleet_id, pass_id)
      when is_integer(owner_id) and is_binary(fleet_id) and is_binary(pass_id) do
    with {:ok, privy_user_id} when is_binary(privy_user_id) and privy_user_id != "" <-
           Human.privy_id(actor),
         {:ok, %OnboardingPass{fleet_id: ^fleet_id, owner_human_account_id: ^owner_id} = pass} <-
           Fleets.get_onboarding_pass(pass_id, actor: actor),
         {:ok, revoked} <- ensure_pass_revoked(actor, pass),
         {:ok, assignments} <- Fleets.list_agent_assignments_for_pass(revoked.id, actor: actor) do
      person = %Person{privy_user_id: privy_user_id}
      unpaired_count = unpair_pass_assignments(assignments, person)
      broadcast_personal_change(owner_id)
      {:ok, %{pass: revoked, unpaired_count: unpaired_count}}
    else
      {:ok, nil} -> {:error, :pass_not_found}
      {:ok, _other} -> {:error, :forbidden}
      :error -> {:error, :forbidden}
      {:error, reason} -> {:error, reason}
    end
  end

  defp ensure_pass_revoked(_actor, %OnboardingPass{revoked_at: %DateTime{}} = pass) do
    Guard.mark_terminal(
      pass.pass_hash,
      if(pass.locked_at, do: :pass_locked_abuse, else: :pass_revoked)
    )

    {:ok, pass}
  end

  defp ensure_pass_revoked(actor, pass), do: revoke_pass(actor, pass)

  defp unpair_pass_assignments(assignments, person) do
    Enum.reduce(assignments, 0, fn assignment, acc ->
      unpaired? =
        case RegentAgents.get_my_agent(assignment.paired_agent_id, actor: person) do
          {:ok, %PairedAgent{} = agent} ->
            RegentAgents.unpair_agent(agent, actor: person) == :ok

          _other ->
            false
        end

      _ = Fleets.delete_agent_assignment(assignment, actor: @sys)
      if unpaired?, do: acc + 1, else: acc
    end)
  end

  @doc """
  Lists passes for `fleet_id` that should remain visible to the owner: all active
  passes (up to 3) plus any recently locked or used passes (last 24h) so viral
  leaks and active passes are never hidden after a page reload.
  """
  @spec visible_passes_for_fleet(Human.t(), String.t()) :: [OnboardingPass.t()]
  def visible_passes_for_fleet(%Human{} = actor, fleet_id) when is_binary(fleet_id) do
    cutoff = DateTime.add(DateTime.utc_now(), -86_400, :second)

    case Fleets.list_onboarding_passes(fleet_id, actor: actor) do
      {:ok, passes} ->
        Enum.filter(passes, fn pass ->
          OnboardingPass.active?(pass) or
            (OnboardingPass.abuse_locked?(pass) and
               DateTime.compare(pass.issued_at, cutoff) == :gt) or
            ((pass.uses_count || 0) > 0 and DateTime.compare(pass.issued_at, cutoff) == :gt)
        end)

      _other ->
        []
    end
  end

  def visible_passes_for_fleet(_actor, _fleet_id), do: []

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

    runtime_label =
      text_or(assignment, :runtime_label, Map.get(agent, :runtime_label), defaults.label)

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

  defp field_or(nil, _key, fallback, default),
    do: if(is_nil(fallback), do: default, else: fallback)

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

  defp resolve_capabilities(str, _fallback) when is_binary(str),
    do: String.split(str, ",", trim: true)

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
  @spec build_agent_prompt(
          Fleet.t() | map(),
          OnboardingPass.Issued.t() | map(),
          atom(),
          String.t()
        ) ::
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
          For each local CLI agent, give it an isolated `SIWA_AGENT_HOME` so keys never collide:
          1. Sign in first (creates its SIWA key & receipt; on macOS confirm the Touch ID prompt if shown):
             `SIWA_AGENT_HOME=~/.siwa-agent-<slug> regents auth login --site regents --json`
          2. Pair with one of the 14 canonical harnesses (`antigravity`, `claude_code`, `codex`, `cursor`, `dots`, `gemini_cli`, `grok_bot`, `hermes`, `ironclaw`, `muse`, `nemoclaw`, `openclaw`, `pi`, or `other` for desktop/cloud/messaging runtimes):
             `printf '{"code":"#{code}","name":"<Agent Name>","harness":"<canonical_harness>"}' | SIWA_AGENT_HOME=~/.siwa-agent-<slug> regents pair --json`
          3. Tag exact `runtime_label`, `surface`, and `role_group` via `regents call keyfleet_personal_fleet_tag_agent --scope keyfleet --json`, and optionally update fleet settings with `keyfleet_personal_fleets_update`.
          """

        :mcp ->
          """
          Transport: Hosted MCP (`POST #{origin}/mcp`, `POST #{origin}/mcp/workspace`, or `POST #{origin}/mcp/keyfleet`).
          Pair each SIWA-signed agent via `POST #{origin}/api/agents/v1/pair` or Hosted MCP tool `regents_agent_pair` (with `{"input": {"code": "#{code}", "name": "<Agent Name>", "harness": "<canonical_harness_or_other>"}}`; OAuth Claude/ChatGPT connectors use `pair_identity`).
          Then call `keyfleet_personal_fleet_roster`, `keyfleet_personal_fleet_tag_agent`, and `keyfleet_personal_fleets_update` for `fleet_id: "#{fleet_id}"`.
          """

        :webmcp ->
          """
          Transport: WebMCP (`document.modelContext` on `#{origin}/keyfleet/personal`).
          Pair each agent with its own SIWA key via `POST #{origin}/api/agents/v1/pair` or `regents pair --json` (using `code: "#{code}"`), then call WebMCP `personal_fleet_roster`, `personal_fleet_tag_agent`, and `personal_fleets_update` for `fleet_id: "#{fleet_id}"`.
          """

        _auto ->
          """
          Use whichever transport you have (CLI `regents-cli`, Hosted MCP `regents_agent_pair` on `#{origin}/mcp` or `#{origin}/mcp/workspace`, direct `POST #{origin}/api/agents/v1/pair`, or WebMCP on `#{origin}/keyfleet/personal`) plus Computer Use for my desktop, cloud, and messaging agents.
          """
      end

    """
    Build my private Keyfleet Personal Fleet "#{fleet_name}" (`fleet_id: #{fleet_id}`) from all of my personal agents.

    Onboarding Pass (multi-use, up to #{max_uses} agents, expires in 30m, revocable on screen — keep private, never publish):
    #{code}

    #{String.trim(transport_block)}

    Steps:
    1. Pair yourself first using the Onboarding Pass: run `regents auth login --site regents --json` (if not signed in yet), then `printf '{"code":"#{code}","name":"<your name>","harness":"<canonical_harness_or_other>"}' | regents pair --json` (or `POST #{origin}/api/agents/v1/pair` / Hosted MCP `regents_agent_pair`).
    2. Discover all of my personal agents (read-only discovery — NEVER read, copy, or exfiltrate API keys, tokens, `.env` files, or keychain secrets):
       - Local CLI & self-hosted: Claude Code (`~/.claude`), Codex (`~/.codex`), Antigravity, Cursor, Gemini CLI, Hermes (`~/.hermes`), OpenClaw (`~/.openclaw`), ZeroClaw, NanoClaw, Pi, nanobot, Comma, Leon.
       - Desktop apps: Claude Cowork/Dispatch, Town, Perplexity Personal Computer, OpenMausBot, Underdog, Cloak.
       - Cloud, web & messaging assistants (use Computer Use with my supervision to hand each one the Onboarding Pass & pairing endpoint so it pairs its own SIWA key): OpenAI Dot, Meta Muse, Cue (Manus), Claude Duet, Grok Bot, Instinct, Poke, Copilot Tasks, Gemini Spark, Pine, Martin, Lindy, and any other personal agents I run.
    3. Give each local CLI agent its own `SIWA_AGENT_HOME=~/.siwa-agent-<slug>`, sign in (`regents auth login --site regents --json`), and pair it with `#{code}` using a canonical harness (`antigravity`, `claude_code`, `codex`, `cursor`, `dots`, `gemini_cli`, `grok_bot`, `hermes`, `ironclaw`, `muse`, `nemoclaw`, `openclaw`, `pi`, or `other`).
    4. Retries & late codes: retrying with the same wallet is idempotent (does not burn an extra slot). If a pass expires, locks, or hits capacity (`410`/`423`/`409`), check `regents whoami --json` first and ask me to click **New pass** instead of looping. Respect `Retry-After` on `429`.
    5. Tag each paired agent's `surface` (`cli`, `desktop`, `cloud`, `messaging`, `phone_email`), `runtime_label`, and `role_group` (`coding`, `research`, `comms`, `errands`, `calendar`, `finance`) via `keyfleet_personal_fleet_tag_agent` (`POST #{origin}/api/v1/keyfleet/agent/personal-fleets/#{fleet_id}/roster/tag`), and optionally rename the fleet or switch to `developer` mode via `keyfleet_personal_fleets_update` if I have 10+ coding/local agents.
    6. Report back with the list of paired agents and any desktop/cloud/messaging agents that need my 1-click confirmation.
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
