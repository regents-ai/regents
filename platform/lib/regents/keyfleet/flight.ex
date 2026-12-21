defmodule Regents.Keyfleet.Flight do
  @moduledoc """
  Ash domain for Keyfleet Flight Control: causal work units with Vercel
  Board-style expiring leases, per-stage autonomy gates and tripwires,
  structured human Decision Queues, anti-basin `dead_end` memory, and
  Block Buzz-compatible signed event relays.

  One engine serves both Personal Keyfleet lenses (`ui_mode: :standard` for
  everyday personal agents, and `ui_mode: :developer` for 10–100 concurrent
  coding agents).
  """
  use Ash.Domain

  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Keyfleet.Flight.{DecisionRequest, GraphSync, RelayEvent, WaitBroker, WorkUnit}
  alias Regents.Keyfleet.Flight.Errors.DependenciesUnmetError

  import Regents.AshDomain

  @sys %SystemActor{}

  resources do
    register_resource(WorkUnit)
    register_resource(DecisionRequest)
    register_resource(RelayEvent)
  end

  @doc "PubSub topic for all Flight Control changes on `fleet_id`."
  def topic(fleet_id), do: "keyfleet:flight:#{fleet_id}"

  @doc """
  Batched count of open `DecisionRequest` records across `fleet_ids` visible to
  `actor`, returned as `%{fleet_id => non_neg_integer()}` in a single query.
  """
  @spec open_decision_counts([String.t()], keyword()) :: %{String.t() => non_neg_integer()}
  def open_decision_counts(fleet_ids, opts \\ [])
  def open_decision_counts([], _opts), do: %{}

  def open_decision_counts(fleet_ids, opts) when is_list(fleet_ids) do
    actor = Keyword.get(opts, :actor)

    visible_ids =
      fleet_ids
      |> Enum.uniq()
      |> Enum.filter(&Regents.Keyfleet.Access.allowed?(actor, :read, :workspace, &1))

    if visible_ids == [] do
      %{}
    else
      case list_open_decisions_in_fleets(visible_ids, actor: @sys) do
        {:ok, rows} -> Enum.frequencies_by(rows, & &1.fleet_id)
        _other -> %{}
      end
    end
  end

  @doc """
  Reads the complete Flight Control snapshot for `fleet_id` (work units, open
  decisions, ruled-out dead ends, recent relay events, and rollup counts).
  """
  def radar(fleet_id, opts \\ []) do
    actor = Keyword.get(opts, :actor)
    include_ephemeral = Keyword.get(opts, :include_ephemeral, true)
    mode = Keyword.get(opts, :mode)
    stage = Keyword.get(opts, :stage)

    filters =
      %{include_ephemeral: include_ephemeral}
      |> maybe_put(:mode, mode)
      |> maybe_put(:stage, stage)

    with {:ok, units} <- list_work_units(fleet_id, filters, actor: actor),
         {:ok, decisions} <- list_decisions(fleet_id, %{state: :open}, actor: actor),
         {:ok, dead_ends} <- list_dead_ends(fleet_id, %{}, actor: actor),
         {:ok, events} <- list_relay_events(fleet_id, %{limit: 25}, actor: actor) do
      now = DateTime.utc_now()

      counts = %{
        total: length(units),
        active_leases:
          Enum.count(units, fn u ->
            is_binary(u.lease_holder_id) and not is_nil(u.lease_expires_at) and
              DateTime.compare(u.lease_expires_at, now) == :gt
          end),
        open_decisions: length(decisions),
        in_review: Enum.count(units, &(&1.stage == :review)),
        needs_approval: Enum.count(units, &(&1.stage == :approve)),
        stuck_loops:
          Enum.count(units, fn u ->
            u.stage in [:plan, :execute] and u.retry_count >= WorkUnit.tripwire_retry_threshold()
          end),
        shipped: Enum.count(units, &(&1.stage == :shipped)),
        dead_ends: length(dead_ends),
        ephemeral: Enum.count(units, &(&1.scale == :ephemeral)),
        total_cost_micro_usdc: Enum.sum(Enum.map(units, &(&1.estimated_cost_micro_usdc || 0))),
        oldest_decision_seconds: oldest_decision_age(decisions, now)
      }

      {:ok,
       %{
         fleet_id: fleet_id,
         counts: counts,
         work_units: units,
         decisions: decisions,
         dead_ends: dead_ends,
         relay_events: events
       }}
    end
  end

  @doc """
  Spawns a new `WorkUnit` and appends a Buzz-compatible signed `RelayEvent`.
  """
  def spawn_unit(attrs, opts \\ []) do
    with {:ok, unit} <- spawn_unit_persisted(attrs, opts) do
      WaitBroker.notify(unit.fleet_id, unit.id, %{event: "work.spawned", work_unit_id: unit.id})
      {:ok, unit}
    end
  end

  defp spawn_unit_persisted(attrs, opts) do
    actor = Keyword.get(opts, :actor)
    source = Keyword.get(opts, :source, :keyfleet)

    with {:ok, unit} <- spawn_work_unit(attrs, actor: actor) do
      record_event(unit.fleet_id, "work.spawned", actor,
        source: source,
        work_unit_id: unit.id,
        content: %{
          work_unit_id: unit.id,
          title: unit.title,
          mode: unit.mode,
          scale: unit.scale,
          stage: unit.stage
        }
      )

      {:ok, unit}
    end
  end

  @doc """
  Returns work units in `fleet_id` that are currently claimable: in a
  recoverable stage (`:plan` or `:execute`), unleased or with an expired lease,
  and with every `depends_on_ids` dependency already `:shipped`.
  """
  def list_claimable_work_units(fleet_id, opts \\ []) when is_binary(fleet_id) do
    actor = Keyword.get(opts, :actor)
    include_ephemeral = Keyword.get(opts, :include_ephemeral, true)
    mode = Keyword.get(opts, :mode)

    with {:ok, all_units} <- list_work_units(fleet_id, %{include_ephemeral: true}, actor: actor) do
      now = DateTime.utc_now()
      shipped_ids = shipped_unit_ids(all_units)

      claimable =
        Enum.filter(all_units, fn unit ->
          WorkUnit.recoverable_stage?(unit) and
            WorkUnit.lease_available?(unit, now) and
            (include_ephemeral or unit.scale == :durable) and
            (is_nil(mode) or unit.mode == mode) and
            dependencies_satisfied?(unit, shipped_ids)
        end)

      {:ok, claimable}
    end
  end

  @doc """
  Claims the first runnable work unit in `fleet_id`, skipping blocked or
  concurrently claimed candidates rather than stalling on a blocked head unit.
  """
  def claim_next_work_unit(fleet_id, params \\ %{}, opts \\ []) when is_binary(fleet_id) do
    with {:ok, candidates} <- list_claimable_work_units(fleet_id, opts) do
      claim_first_available(candidates, params, opts)
    end
  end

  @doc """
  Board-style atomic claim with dependency check and automatic context-packet
  injection (parent unit + fleet/project `dead_end`s + pending `steer_notes`).
  """
  def claim_with_context(%WorkUnit{} = unit, params \\ %{}, opts \\ []) do
    actor = Keyword.get(opts, :actor)
    source = Keyword.get(opts, :source, :keyfleet)

    with :ok <- check_dependencies(unit, actor),
         {:ok, claimed} <- claim_work_unit(unit, params, actor: actor),
         {:ok, dead_ends} <- list_dead_ends(unit.fleet_id, %{project: unit.project}, actor: actor) do
      parent = fetch_optional_parent(claimed.fleet_id, claimed.parent_id, actor)

      record_event(claimed.fleet_id, "work.claimed", actor,
        source: source,
        work_unit_id: claimed.id,
        content: %{
          work_unit_id: claimed.id,
          lease_holder_id: claimed.lease_holder_id,
          lease_expires_at: claimed.lease_expires_at
        }
      )

      WaitBroker.notify(claimed.fleet_id, claimed.id, %{
        event: "work.claimed",
        work_unit_id: claimed.id,
        lease_holder_id: claimed.lease_holder_id
      })

      {:ok,
       %{
         work_unit: claimed,
         parent: parent,
         dead_ends: dead_ends,
         steer_notes: claimed.steer_notes || []
       }}
    end
  end

  @doc """
  Renews a lease / records an async heartbeat (zero-latency post-turn update).
  Automatically fires a `:tripwire` `DecisionRequest` when `retry_count` hits
  the stuck-loop threshold (`>= 3`).
  """
  def heartbeat(%WorkUnit{} = unit, params \\ %{}, opts \\ []) do
    actor = Keyword.get(opts, :actor)
    source = Keyword.get(opts, :source, :keyfleet)

    with {:ok, updated} <- renew_work_unit(unit, params, actor: actor) do
      tripwire_decision = maybe_open_retry_tripwire(updated, actor)

      record_event(updated.fleet_id, "work.heartbeat", actor,
        source: source,
        work_unit_id: updated.id,
        decision_id: tripwire_decision && tripwire_decision.id,
        content: %{
          work_unit_id: updated.id,
          current_step: updated.current_step,
          retry_count: updated.retry_count,
          estimated_cost_micro_usdc: updated.estimated_cost_micro_usdc
        }
      )

      {:ok, %{work_unit: updated, tripwire_decision: tripwire_decision}}
    end
  end

  @doc """
  Submits a `WorkUnit`, advancing it according to its `gate_policy` (`:review`,
  `:approve`, or `:shipped`). Automatically opens a `:ship_approval`
  `DecisionRequest` whenever the unit enters `:approve`.
  """
  def submit_work(%WorkUnit{} = unit, params \\ %{}, opts \\ []) do
    actor = Keyword.get(opts, :actor)
    source = Keyword.get(opts, :source, :keyfleet)

    with {:ok, submitted} <- submit_work_unit(unit, params, actor: actor) do
      approval_decision =
        if submitted.stage == :approve,
          do: maybe_open_ship_decision(submitted, actor),
          else: nil

      record_event(submitted.fleet_id, "work.submitted", actor,
        source: source,
        work_unit_id: submitted.id,
        decision_id: approval_decision && approval_decision.id,
        content: %{
          work_unit_id: submitted.id,
          stage: submitted.stage,
          has_receipt: not is_nil(submitted.verification_receipt)
        }
      )

      WaitBroker.notify(submitted.fleet_id, submitted.id, %{
        event: "work.submitted",
        work_unit_id: submitted.id,
        stage: submitted.stage
      })

      {:ok, %{work_unit: submitted, decision: approval_decision}}
    end
  end

  @doc """
  Records an independent peer review (`author_actor_id != reviewer_actor_id`).
  If approved and the unit's ship gate is `human_gate`, automatically opens a
  `:ship_approval` `DecisionRequest`.
  """
  def review_work(%WorkUnit{} = unit, verdict, params \\ %{}, opts \\ []) do
    actor = Keyword.get(opts, :actor)
    source = Keyword.get(opts, :source, :keyfleet)

    with {:ok, reviewed} <- review_work_unit(unit, verdict, params, actor: actor) do
      approval_decision =
        if reviewed.stage == :approve,
          do: maybe_open_ship_decision(reviewed, actor),
          else: nil

      record_event(reviewed.fleet_id, "work.reviewed", actor,
        source: source,
        work_unit_id: reviewed.id,
        decision_id: approval_decision && approval_decision.id,
        content: %{
          work_unit_id: reviewed.id,
          verdict: verdict,
          stage: reviewed.stage,
          reviewer: reviewed.reviewer_actor_id
        }
      )

      WaitBroker.notify(reviewed.fleet_id, reviewed.id, %{
        event: "work.reviewed",
        work_unit_id: reviewed.id,
        verdict: verdict,
        stage: reviewed.stage
      })

      {:ok, %{work_unit: reviewed, decision: approval_decision}}
    end
  end

  @doc """
  Appends a live human steer instruction to a running `WorkUnit` and wakes any
  agent blocked in `WaitBroker`.
  """
  def steer_unit(%WorkUnit{} = unit, note, opts \\ []) do
    actor = Keyword.get(opts, :actor)

    with {:ok, steered} <- steer_work_unit(unit, note, actor: actor) do
      record_event(steered.fleet_id, "work.steered", actor,
        work_unit_id: steered.id,
        content: %{work_unit_id: steered.id, note: note}
      )

      WaitBroker.notify(steered.fleet_id, steered.id, %{
        event: "work.steered",
        work_unit_id: steered.id,
        note: note
      })

      {:ok, steered}
    end
  end

  @doc """
  Updates the per-stage autonomy gate contract (`plan/execute/review/ship`) on a
  live `WorkUnit`, logging a `RelayEvent` and notifying `WaitBroker`.
  """
  def set_gate_policy(%WorkUnit{} = unit, policy, opts \\ []) when is_map(policy) do
    actor = Keyword.get(opts, :actor)

    with {:ok, updated} <-
           update_work_unit_gate_policy(unit, %{gate_policy: policy}, actor: actor) do
      record_event(updated.fleet_id, "work.gate_policy_updated", actor,
        work_unit_id: updated.id,
        content: %{work_unit_id: updated.id, gate_policy: updated.gate_policy}
      )

      WaitBroker.notify(updated.fleet_id, updated.id, %{
        event: "work.gate_policy_updated",
        work_unit_id: updated.id,
        gate_policy: updated.gate_policy
      })

      {:ok, updated}
    end
  end

  @doc "Mirrors a durable or dead-end `WorkUnit` into the fleet's ActiveGraph ledger."
  def sync_unit_to_graph(%WorkUnit{} = unit, opts \\ []) do
    GraphSync.sync(unit, Keyword.get(opts, :actor))
  end

  @doc "Built-in multi-agent swarm fan-out templates for Developer Mode & MCP."
  def fanout_templates do
    %{
      "probe_spec_build" => %{
        label: "Parallel Probe → Spec",
        description: "3 orthogonal research probes feeding a single synthesis spec unit.",
        branches: [
          %{title: "Probe A: Measure baseline & reproduce", mode: :probe},
          %{title: "Probe B: Survey architecture & prior art", mode: :probe},
          %{title: "Probe C: Identify edge cases & failure modes", mode: :probe}
        ],
        verifier_title: "Synthesize findings into concrete spec",
        verifier_mode: :spec
      },
      "anti_basin_4lens" => %{
        label: "Anti-Basin 4-Lens Sprint",
        description: "4 orthogonal performance lenses + independent verification barrier.",
        branches: [
          %{title: "Lens A: Hardware-counter profiler (measure before editing)", mode: :probe},
          %{title: "Lens B: Algorithmic / paper transfer (no micro-tweaks)", mode: :build},
          %{title: "Lens C: Hot-path systems & runtime overhead audit", mode: :build},
          %{title: "Lens D: Adversarial falsifier (invert incumbent assumption)", mode: :probe}
        ],
        verifier_title: "Independent paired benchmark verification & ship gate",
        verifier_mode: :verify
      },
      "pr_hardening" => %{
        label: "PR Hardening Triad",
        description: "Implementation build + independent security/test review barrier.",
        branches: [
          %{title: "Implement core change & unit tests", mode: :build},
          %{title: "Audit edge cases, authz, and failure paths", mode: :probe}
        ],
        verifier_title: "Independent peer verification & PR proof bundle",
        verifier_mode: :verify
      }
    }
  end

  @doc """
  Spawns a coordinated parent `WorkUnit`, `N` parallel child branch units, and an
  optional dependent verifier/synthesis barrier unit whose `depends_on_ids`
  wait on all spawned branches.
  """
  def spawn_fanout(params, opts \\ []) when is_map(params) do
    actor = Keyword.get(opts, :actor)
    source = Keyword.get(opts, :source, :keyfleet)
    fleet_id = Map.fetch!(params, :fleet_id)
    project = Map.get(params, :project, "general")
    template = Map.get(fanout_templates(), Map.get(params, :template))

    parent_title = Map.get(params, :title) || (template && template.label) || "Swarm fan-out"
    branches_spec = resolve_fanout_branches(params, template)

    tx_result =
      Regents.Repo.transaction(fn ->
        with {:ok, parent} <-
               spawn_unit_persisted(
                 %{
                   fleet_id: fleet_id,
                   project: project,
                   title: parent_title,
                   summary: Map.get(params, :summary) || (template && template.description),
                   mode: :spec,
                   scale: :durable
                 },
                 actor: actor,
                 source: source
               ),
             {:ok, branches} <-
               spawn_fanout_branches(fleet_id, project, parent.id, branches_spec, actor, source),
             {:ok, verifier} <-
               maybe_spawn_barrier(
                 fleet_id,
                 project,
                 parent.id,
                 branches,
                 params,
                 template,
                 actor,
                 source
               ) do
          record_event(fleet_id, "work.fanout", actor,
            source: source,
            work_unit_id: parent.id,
            content: %{
              parent_id: parent.id,
              branch_ids: Enum.map(branches, & &1.id),
              verifier_id: verifier && verifier.id
            }
          )

          %{parent: parent, branches: branches, verifier: verifier}
        else
          {:error, error} -> Regents.Repo.rollback(error)
        end
      end)

    case tx_result do
      {:ok, %{parent: parent, branches: branches, verifier: verifier} = spawned} ->
        [parent | branches ++ List.wrap(verifier)]
        |> Enum.each(fn unit ->
          WaitBroker.notify(unit.fleet_id, unit.id, %{
            event: "work.spawned",
            work_unit_id: unit.id
          })
        end)

        {:ok, spawned}

      {:error, error} ->
        {:error, error}
    end
  end

  defp resolve_fanout_branches(params, template) do
    case Map.get(params, :branches) do
      [_ | _] = custom -> Enum.take(custom, 12)
      _other when is_map(template) -> template.branches
      _other -> [%{title: "Branch 1", mode: :build}, %{title: "Branch 2", mode: :probe}]
    end
  end

  defp spawn_fanout_branches(fleet_id, project, parent_id, specs, actor, source) do
    Enum.reduce_while(specs, {:ok, []}, fn spec, {:ok, acc} ->
      norm = Map.new(spec, fn {key, value} -> {to_string(key), value} end)

      attrs = %{
        fleet_id: fleet_id,
        project: project,
        parent_id: parent_id,
        title: to_string(norm["title"] || "Branch"),
        summary: norm["summary"],
        mode: parse_mode(norm["mode"]),
        scale: :durable
      }

      case spawn_unit_persisted(attrs, actor: actor, source: source) do
        {:ok, child} -> {:cont, {:ok, acc ++ [child]}}
        {:error, error} -> {:halt, {:error, error}}
      end
    end)
  end

  defp maybe_spawn_barrier(
         fleet_id,
         project,
         parent_id,
         branches,
         params,
         template,
         actor,
         source
       ) do
    title = Map.get(params, :verifier_title) || (template && template.verifier_title)

    if is_binary(title) and String.trim(title) != "" and branches != [] do
      mode =
        parse_mode(
          Map.get(params, :verifier_mode) || (template && template.verifier_mode) || :verify
        )

      spawn_unit_persisted(
        %{
          fleet_id: fleet_id,
          project: project,
          parent_id: parent_id,
          depends_on_ids: Enum.map(branches, & &1.id),
          title: String.trim(title),
          mode: mode,
          scale: :durable
        },
        actor: actor,
        source: source
      )
    else
      {:ok, nil}
    end
  end

  defp oldest_decision_age([], _now), do: 0

  defp oldest_decision_age(decisions, now) do
    decisions
    |> Enum.map(& &1.inserted_at)
    |> Enum.filter(&match?(%DateTime{}, &1))
    |> case do
      [] ->
        0

      times ->
        times |> Enum.min(DateTime) |> then(&Kernel.max(0, DateTime.diff(now, &1, :second)))
    end
  end

  @doc """
  Opens a structured `DecisionRequest` and logs a `RelayEvent`.
  """
  def request_decision(attrs, opts \\ []) do
    actor = Keyword.get(opts, :actor)
    source = Keyword.get(opts, :source, :keyfleet)

    with {:ok, decision} <- open_decision(attrs, actor: actor) do
      record_event(decision.fleet_id, "decision.opened", actor,
        source: source,
        work_unit_id: decision.work_unit_id,
        decision_id: decision.id,
        content: %{
          decision_id: decision.id,
          kind: decision.kind,
          question: decision.question
        }
      )

      WaitBroker.notify(decision.fleet_id, decision.id, %{
        event: "decision.opened",
        decision_id: decision.id
      })

      {:ok, decision}
    end
  end

  @doc """
  Answers an open `DecisionRequest`, applies its effect to any linked `WorkUnit`
  (shipping on `"approve"` for `:ship_approval`, marking dead end on `"kill"`,
  or appending a live steer note), logs a `RelayEvent`, and wakes waiting agents.
  """
  def answer_and_apply(%DecisionRequest{} = decision, params, opts \\ []) do
    actor = Keyword.get(opts, :actor)

    with {:ok, answered} <- answer_decision(decision, params, actor: actor) do
      updated_unit = apply_decision_to_unit(answered, actor)

      record_event(answered.fleet_id, "decision.answered", actor,
        work_unit_id: answered.work_unit_id,
        decision_id: answered.id,
        content: %{
          decision_id: answered.id,
          chosen_option_id: answered.chosen_option_id,
          steer_note: answered.steer_note
        }
      )

      payload = %{
        event: "decision.answered",
        decision_id: answered.id,
        chosen_option_id: answered.chosen_option_id,
        steer_note: answered.steer_note
      }

      WaitBroker.notify(answered.fleet_id, answered.id, payload)

      if answered.work_unit_id,
        do: WaitBroker.notify(answered.fleet_id, answered.work_unit_id, payload)

      {:ok, %{decision: answered, work_unit: updated_unit}}
    end
  end

  @doc """
  Zero-latency async hook ingestion for Claude Code (`PostToolUse`/`Stop`),
  Codex, Goose, OpenCode, Antigravity, or git `post-commit`. Auto-spawns an
  `ephemeral` work unit if `work_unit_id` is omitted, updates step/cost/heartbeat,
  and immediately returns any pending `steer_notes`.
  """
  def ingest_hook(fleet_id, params, opts \\ []) when is_binary(fleet_id) and is_map(params) do
    actor = Keyword.get(opts, :actor)
    harness = to_string(params["harness"] || "agent")
    step = hook_step(params)

    result =
      case find_hook_unit(fleet_id, params["work_unit_id"], params["external_ref"], actor) do
        {:ok, existing} ->
          heartbeat(
            existing,
            %{
              current_step: step,
              cost_delta_micro_usdc: parse_non_neg_int(params["cost_delta_micro_usdc"]),
              retry_delta: parse_non_neg_int(params["retry_delta"]),
              external_refs: merge_ext(existing.external_refs, harness, params["external_ref"])
            },
            actor: actor,
            source: :hook
          )

        :none ->
          spawn_ephemeral_from_hook(fleet_id, harness, step, params, actor)
      end

    with {:ok, %{work_unit: unit} = out} <- result do
      {:ok, Map.put(out, :steer_notes, unit.steer_notes || [])}
    end
  end

  defp fetch_optional_parent(_fleet_id, nil, _actor), do: nil

  defp fetch_optional_parent(fleet_id, parent_id, actor) do
    case get_work_unit(fleet_id, parent_id, actor: actor) do
      {:ok, found} -> found
      _ -> nil
    end
  end

  defp hook_step(params) do
    (params["step"] || params["tool_name"] || params["event"] || "running")
    |> to_string()
    |> String.slice(0, 240)
  end

  defp find_hook_unit(fleet_id, id, external_ref, actor) do
    case find_hook_unit_by_id(fleet_id, id, actor) do
      {:ok, existing} -> {:ok, existing}
      :none -> find_hook_unit_by_external_ref(fleet_id, external_ref, actor)
    end
  end

  defp find_hook_unit_by_id(fleet_id, id, actor) when is_binary(id) do
    trimmed = String.trim(id)

    if trimmed != "" do
      case get_work_unit(fleet_id, trimmed, actor: actor) do
        {:ok, %WorkUnit{fleet_id: ^fleet_id} = existing} -> {:ok, existing}
        _other -> :none
      end
    else
      :none
    end
  end

  defp find_hook_unit_by_id(_fleet_id, _id, _actor), do: :none

  defp find_hook_unit_by_external_ref(fleet_id, external_ref, actor)
       when is_binary(external_ref) do
    trimmed = String.trim(external_ref)

    if trimmed != "" do
      case find_open_work_units_by_external_ref(fleet_id, trimmed, actor: actor) do
        {:ok, [%WorkUnit{fleet_id: ^fleet_id} = existing | _]} -> {:ok, existing}
        _other -> :none
      end
    else
      :none
    end
  end

  defp find_hook_unit_by_external_ref(_fleet_id, _external_ref, _actor), do: :none

  defp shipped_unit_ids(units) do
    units
    |> Enum.filter(&(&1.stage == :shipped))
    |> MapSet.new(& &1.id)
  end

  defp dependencies_satisfied?(%WorkUnit{depends_on_ids: deps}, shipped_ids)
       when is_list(deps) and deps != [] do
    Enum.all?(deps, &MapSet.member?(shipped_ids, &1))
  end

  defp dependencies_satisfied?(_unit, _shipped_ids), do: true

  defp claim_first_available([], _params, _opts), do: {:error, :no_claimable_work_units}

  defp claim_first_available([unit | rest], params, opts) do
    case claim_with_context(unit, params, opts) do
      {:ok, ctx} -> {:ok, ctx}
      {:error, %DependenciesUnmetError{}} -> claim_first_available(rest, params, opts)
      {:error, %Ash.Error.Invalid{}} -> claim_first_available(rest, params, opts)
      {:error, other} -> {:error, other}
    end
  end

  defp spawn_ephemeral_from_hook(fleet_id, harness, step, params, actor) do
    title =
      case params["title"] do
        t when is_binary(t) and t != "" -> String.slice(t, 0, 180)
        _ -> "#{harness}: #{step}" |> String.slice(0, 180)
      end

    attrs = %{
      fleet_id: fleet_id,
      project: params["project"] || "general",
      title: title,
      summary: params["summary"],
      mode: parse_mode(params["mode"]),
      scale: :ephemeral,
      stage: :execute,
      current_step: step,
      gate_policy: %{
        "plan" => "auto",
        "execute" => "auto",
        "review" => "auto",
        "ship" => "auto"
      },
      external_refs: merge_ext(%{}, harness, params["external_ref"])
    }

    with {:ok, unit} <- spawn_unit(attrs, actor: actor, source: :hook),
         {:ok, %{work_unit: renewed, tripwire_decision: tripwire}} <-
           heartbeat(
             unit,
             %{
               current_step: step,
               cost_delta_micro_usdc: parse_non_neg_int(params["cost_delta_micro_usdc"]),
               retry_delta: parse_non_neg_int(params["retry_delta"])
             },
             actor: actor,
             source: :hook
           ) do
      {:ok, %{work_unit: renewed, tripwire_decision: tripwire}}
    end
  end

  defp check_dependencies(%WorkUnit{depends_on_ids: []}, _actor), do: :ok
  defp check_dependencies(%WorkUnit{depends_on_ids: nil}, _actor), do: :ok

  defp check_dependencies(%WorkUnit{id: id, fleet_id: fleet_id, depends_on_ids: dep_ids}, actor) do
    shipped_ids =
      case list_work_units_by_ids(fleet_id, Enum.uniq(dep_ids), actor: actor) do
        {:ok, units} ->
          units
          |> Enum.filter(&(&1.stage == :shipped))
          |> MapSet.new(& &1.id)

        _other ->
          MapSet.new()
      end

    pending = Enum.reject(dep_ids, &MapSet.member?(shipped_ids, &1))

    if pending == [],
      do: :ok,
      else: {:error, DependenciesUnmetError.exception(work_unit_id: id, pending_ids: pending)}
  end

  defp has_open_decision?(fleet_id, work_unit_id, kind) do
    case list_open_decisions_for_unit_kind(fleet_id, work_unit_id, kind, actor: @sys) do
      {:ok, [_ | _]} -> true
      _other -> false
    end
  end

  defp maybe_open_retry_tripwire(%WorkUnit{retry_count: retries} = unit, actor)
       when retries >= 3 do
    if has_open_decision?(unit.fleet_id, unit.id, :tripwire) do
      nil
    else
      case open_decision(
             %{
               fleet_id: unit.fleet_id,
               work_unit_id: unit.id,
               kind: :tripwire,
               question:
                 "Tripwire: \"#{String.slice(unit.title, 0, 90)}\" hit #{retries} retries. How should it proceed?",
               options: [
                 %{
                   "id" => "continue",
                   "label" => "Steer & continue",
                   "summary" => "Send a course-correction note and let the agent keep trying.",
                   "recommended" => true
                 },
                 %{
                   "id" => "fork",
                   "label" => "Switch lens / model",
                   "summary" => "Release lease so another agent can try a different approach."
                 },
                 %{
                   "id" => "dead_end",
                   "label" => "Mark dead end",
                   "summary" => "Stop spending tokens and log this path in the dead-end ledger."
                 }
               ],
               evidence_refs: [
                 %{
                   "label" => "Latest step",
                   "detail" => unit.current_step || "Repeated error"
                 }
               ]
             },
             actor: actor
           ) do
        {:ok, decision} -> decision
        _ -> nil
      end
    end
  end

  defp maybe_open_retry_tripwire(_unit, _actor), do: nil

  defp maybe_open_ship_decision(%WorkUnit{} = unit, actor) do
    if has_open_decision?(unit.fleet_id, unit.id, :ship_approval) do
      nil
    else
      case open_decision(
             %{
               fleet_id: unit.fleet_id,
               work_unit_id: unit.id,
               kind: :ship_approval,
               question: "Ready to ship: \"#{String.slice(unit.title, 0, 110)}\"?",
               options: [
                 %{
                   "id" => "approve",
                   "label" => "Approve & ship",
                   "summary" => "Mark shipped and unlock any downstream dependent work units.",
                   "recommended" => true
                 },
                 %{
                   "id" => "revise",
                   "label" => "Request changes",
                   "summary" => "Return to execution with your steer note."
                 },
                 %{
                   "id" => "dead_end",
                   "label" => "Close as dead end",
                   "summary" =>
                     "Record why this approach was rejected so teammates don't repeat it."
                 }
               ],
               evidence_refs: unit.artifact_refs || []
             },
             actor: actor
           ) do
        {:ok, decision} -> decision
        _ -> nil
      end
    end
  end

  defp apply_decision_to_unit(%DecisionRequest{work_unit_id: nil}, _actor), do: nil

  defp apply_decision_to_unit(%DecisionRequest{} = decision, actor) do
    case get_work_unit(decision.fleet_id, decision.work_unit_id, actor: actor) do
      {:ok, %WorkUnit{} = unit} -> apply_choice(unit, decision, actor)
      _other -> nil
    end
  end

  defp apply_choice(unit, %{kind: :ship_approval, chosen_option_id: "approve"}, actor) do
    case approve_ship_work_unit(unit, %{}, actor: actor) do
      {:ok, shipped} -> shipped
      _ -> unit
    end
  end

  defp apply_choice(unit, %{chosen_option_id: "dead_end", steer_note: note}, actor) do
    reason =
      if is_binary(note) and String.trim(note) != "",
        do: String.trim(note),
        else: "Closed as dead end from Decision Queue."

    case mark_work_unit_dead_end(unit, %{dead_end_reason: reason}, actor: actor) do
      {:ok, marked} -> marked
      _ -> unit
    end
  end

  defp apply_choice(unit, %{chosen_option_id: "fork"}, actor) do
    case release_work_unit(unit, %{}, actor: actor) do
      {:ok, released} -> released
      _ -> unit
    end
  end

  defp apply_choice(unit, %{chosen_option_id: opt, steer_note: note}, actor) do
    text =
      if is_binary(note) and String.trim(note) != "",
        do: "[decision: #{opt}] " <> String.trim(note),
        else: "[decision: #{opt}]"

    case steer_work_unit(unit, text, actor: actor) do
      {:ok, steered} -> steered
      _ -> unit
    end
  end

  defp record_event(fleet_id, event_type, actor, opts) do
    attrs = %{
      fleet_id: fleet_id,
      work_unit_id: Keyword.get(opts, :work_unit_id),
      decision_id: Keyword.get(opts, :decision_id),
      source: Keyword.get(opts, :source, :keyfleet),
      kind: Keyword.get(opts, :kind, 30_400),
      event_type: event_type,
      tags: Keyword.get(opts, :tags, []),
      content: Keyword.get(opts, :content, %{})
    }

    append_relay_event(attrs, actor: actor)
  end

  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, key, val), do: Map.put(map, key, val)

  defp parse_non_neg_int(n) when is_integer(n) and n >= 0, do: n

  defp parse_non_neg_int(s) when is_binary(s) do
    case Integer.parse(s) do
      {n, ""} when n >= 0 -> n
      _ -> 0
    end
  end

  defp parse_non_neg_int(_), do: 0

  defp parse_mode("probe"), do: :probe
  defp parse_mode("spec"), do: :spec
  defp parse_mode("verify"), do: :verify
  defp parse_mode("ops"), do: :ops
  defp parse_mode(_), do: :build

  defp merge_ext(existing, harness, ref) do
    base = Map.put(existing || %{}, "harness", harness)

    case ref do
      value when is_binary(value) ->
        trimmed = String.trim(value)
        if trimmed != "", do: Map.put(base, "ref", trimmed), else: base

      _other ->
        base
    end
  end

  delegate_interface(WorkUnit, [
    {:list_work_units, 1},
    {:list_work_units, 2},
    {:list_work_units, 3},
    {:list_work_units!, 1},
    {:list_work_units!, 2},
    {:list_work_units!, 3},
    {:list_dead_ends, 1},
    {:list_dead_ends, 2},
    {:list_dead_ends, 3},
    {:list_dead_ends!, 1},
    {:list_dead_ends!, 2},
    {:list_dead_ends!, 3},
    {:get_work_unit, 2},
    {:get_work_unit, 3},
    {:get_work_unit, 4},
    {:get_work_unit!, 2},
    {:get_work_unit!, 3},
    {:get_work_unit!, 4},
    {:list_work_units_by_ids, 2},
    {:list_work_units_by_ids, 3},
    {:list_work_units_by_ids, 4},
    {:find_open_work_units_by_external_ref, 2},
    {:find_open_work_units_by_external_ref, 3},
    {:find_open_work_units_by_external_ref, 4},
    {:spawn_work_unit, 1},
    {:spawn_work_unit, 2},
    {:spawn_work_unit!, 1},
    {:spawn_work_unit!, 2},
    {:claim_work_unit, 2},
    {:claim_work_unit, 3},
    {:claim_work_unit!, 2},
    {:claim_work_unit!, 3},
    {:renew_work_unit, 2},
    {:renew_work_unit, 3},
    {:renew_work_unit!, 2},
    {:renew_work_unit!, 3},
    {:release_work_unit, 2},
    {:release_work_unit, 3},
    {:reap_expired_lease, 2},
    {:reap_expired_lease, 3},
    {:list_expired_leases, 0},
    {:list_expired_leases, 1},
    {:promote_work_unit, 2},
    {:promote_work_unit, 3},
    {:collapse_work_unit, 2},
    {:collapse_work_unit, 3},
    {:steer_work_unit, 2},
    {:steer_work_unit, 3},
    {:submit_work_unit, 2},
    {:submit_work_unit, 3},
    {:review_work_unit, 2},
    {:review_work_unit, 3},
    {:review_work_unit, 4},
    {:approve_ship_work_unit, 2},
    {:approve_ship_work_unit, 3},
    {:mark_work_unit_dead_end, 2},
    {:mark_work_unit_dead_end, 3},
    {:cancel_work_unit, 2},
    {:cancel_work_unit, 3},
    {:update_work_unit_gate_policy, 2},
    {:update_work_unit_gate_policy, 3},
    {:link_work_unit_graph_item, 2},
    {:link_work_unit_graph_item, 3}
  ])

  delegate_interface(DecisionRequest, [
    {:list_decisions, 1},
    {:list_decisions, 2},
    {:list_decisions, 3},
    {:list_decisions!, 1},
    {:list_decisions!, 2},
    {:list_decisions!, 3},
    {:list_open_decisions_in_fleets, 1},
    {:list_open_decisions_in_fleets, 2},
    {:list_open_decisions_in_fleets, 3},
    {:list_open_decisions_in_fleets!, 1},
    {:list_open_decisions_in_fleets!, 2},
    {:list_open_decisions_in_fleets!, 3},
    {:list_open_decisions_for_unit_kind, 3},
    {:list_open_decisions_for_unit_kind, 4},
    {:get_decision, 2},
    {:get_decision, 3},
    {:get_decision, 4},
    {:open_decision, 1},
    {:open_decision, 2},
    {:open_decision!, 1},
    {:open_decision!, 2},
    {:answer_decision, 2},
    {:answer_decision, 3},
    {:cancel_decision, 2},
    {:cancel_decision, 3},
    {:list_due_decisions, 0},
    {:list_due_decisions, 1},
    {:auto_resolve_decision, 2},
    {:auto_resolve_decision, 3}
  ])

  delegate_interface(RelayEvent, [
    {:list_relay_events, 1},
    {:list_relay_events, 2},
    {:list_relay_events, 3},
    {:append_relay_event, 1},
    {:append_relay_event, 2}
  ])
end
