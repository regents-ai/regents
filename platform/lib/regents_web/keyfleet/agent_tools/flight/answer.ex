defmodule RegentsWeb.Keyfleet.AgentTools.Flight.Answer do
  @moduledoc """
  Shared handler for Keyfleet Flight Control across Hosted MCP
  (`RegentsWeb.Keyfleet.AgentTools.Flight`), native REST API, Vercel `Board`
  bridge, Block `Buzz` Nostr-envelope relay, and zero-latency async harness hooks.

  Preserves strict private-fleet anti-oracle isolation (`404 fleet_unknown` for
  outsiders) and enforces independent peer review (`403 self_review`), atomic
  Board-style claim leases (`409 task_claimed`), and dependency gating
  (`409 dependencies_unmet`).
  """

  alias Regents.Keyfleet.{Access, Fleets, Flight}
  alias Regents.Keyfleet.Flight.{Bridges, DecisionRequest, WaitBroker, WorkUnit}

  alias Regents.Keyfleet.Flight.Errors.{
    DependenciesUnmetError,
    LeaseMismatchError,
    SelfReviewError,
    TaskClaimedError
  }

  alias Regents.Keyfleet.Graph.Errors.UnknownFleetError
  alias RegentsWeb.Keyfleet.Refusal

  @modes %{
    "probe" => :probe,
    "spec" => :spec,
    "build" => :build,
    "verify" => :verify,
    "ops" => :ops
  }
  @scales %{"ephemeral" => :ephemeral, "durable" => :durable}
  @stages %{
    "plan" => :plan,
    "execute" => :execute,
    "review" => :review,
    "approve" => :approve,
    "shipped" => :shipped,
    "dead_end" => :dead_end,
    "canceled" => :canceled
  }
  @decision_kinds %{
    "fork" => :fork,
    "human_gate" => :human_gate,
    "tripwire" => :tripwire,
    "ship_approval" => :ship_approval
  }

  @doc "Adapter returning `{:ok, map}` for Ash AI MCP generic actions."
  def mcp(op, args, actor) do
    params = Map.new(args, fn {k, v} -> {to_string(k), v} end)
    {status, body} = answer(op, params, actor)
    {:ok, Map.put(body, :status, status)}
  end

  @doc "Executes a Flight Control operation under `actor` policies."
  @spec answer(atom(), map(), term()) :: {pos_integer(), map()}
  def answer(:radar, %{"fleet_id" => fleet_id} = params, actor) do
    with {:ok, fleet} <- ensure_member_fleet(fleet_id, actor),
         {:ok, snap} <-
           Flight.radar(fleet_id,
             actor: actor,
             include_ephemeral:
               params["include_ephemeral"] != false and params["include_ephemeral"] != "false",
             mode: Map.get(@modes, to_string(params["mode"] || "")),
             stage: Map.get(@stages, to_string(params["stage"] || ""))
           ) do
      {200,
       %{
         fleet_id: fleet_id,
         fleet_name: fleet.name,
         ui_mode: Atom.to_string(Map.get(fleet, :ui_mode) || :standard),
         counts: snap.counts,
         decisions: Enum.map(snap.decisions, &Bridges.serialize_decision/1),
         work_units: Enum.map(snap.work_units, &Bridges.serialize_work_unit/1),
         dead_ends: Enum.map(snap.dead_ends, &Bridges.serialize_work_unit/1),
         relay_events: Enum.map(snap.relay_events, &Bridges.to_buzz_event/1)
       }}
    else
      {:error, error} -> error_response(error)
    end
  end

  def answer(:spawn, %{"fleet_id" => fleet_id} = params, actor) do
    attrs =
      %{
        fleet_id: fleet_id,
        project: non_empty(params["project"]) || "general",
        title: params["title"],
        summary: non_empty(params["summary"]),
        mode: Map.get(@modes, to_string(params["mode"] || "build"), :build),
        scale: Map.get(@scales, to_string(params["scale"] || "durable"), :durable),
        stage: Map.get(@stages, to_string(params["stage"] || "plan"), :plan),
        parent_id: non_empty(params["parent_id"]),
        depends_on_ids: List.wrap(params["depends_on_ids"] || []),
        graph_item_id: non_empty(params["graph_item_id"]),
        current_step: non_empty(params["current_step"]),
        artifact_refs: List.wrap(params["artifact_refs"] || []),
        external_refs: if(is_map(params["external_refs"]), do: params["external_refs"], else: %{})
      }
      |> maybe_put(:gate_policy, if(is_map(params["gate_policy"]), do: params["gate_policy"]))

    with {:ok, _fleet} <- ensure_member_fleet(fleet_id, actor),
         {:ok, unit} <-
           Flight.spawn_unit(attrs, actor: actor, source: source_atom(params["source"])) do
      {201, %{fleet_id: fleet_id, work_unit: Bridges.serialize_work_unit(unit)}}
    else
      {:error, error} -> error_response(error)
    end
  end

  def answer(:claim, %{"fleet_id" => fleet_id, "work_unit_id" => unit_id} = params, actor) do
    claim_params =
      %{}
      |> maybe_put(:ttl_seconds, parse_int(params["ttl_seconds"]))
      |> maybe_put(:current_step, non_empty(params["current_step"]))

    with {:ok, _fleet} <- ensure_member_fleet(fleet_id, actor),
         {:ok, unit} <- fetch_unit(fleet_id, unit_id, actor),
         {:ok, ctx} <-
           Flight.claim_with_context(unit, claim_params,
             actor: actor,
             source: source_atom(params["source"])
           ) do
      {200,
       %{
         fleet_id: fleet_id,
         work_unit: Bridges.serialize_work_unit(ctx.work_unit),
         parent: ctx.parent && Bridges.serialize_work_unit(ctx.parent),
         dead_ends: Enum.map(ctx.dead_ends, &Bridges.serialize_work_unit/1),
         steer_notes: ctx.steer_notes
       }}
    else
      {:error, error} -> error_response(error)
    end
  end

  def answer(:heartbeat, %{"fleet_id" => fleet_id, "work_unit_id" => unit_id} = params, actor) do
    hb_params =
      %{}
      |> maybe_put(:ttl_seconds, parse_int(params["ttl_seconds"]))
      |> maybe_put(:current_step, non_empty(params["current_step"]))
      |> maybe_put(:retry_delta, parse_int(params["retry_delta"]))
      |> maybe_put(:cost_delta_micro_usdc, parse_int(params["cost_delta_micro_usdc"]))
      |> maybe_put(
        :artifact_refs,
        if(is_list(params["artifact_refs"]), do: params["artifact_refs"])
      )

    with {:ok, _fleet} <- ensure_member_fleet(fleet_id, actor),
         {:ok, unit} <- fetch_unit(fleet_id, unit_id, actor),
         {:ok, %{work_unit: updated, tripwire_decision: tripwire}} <-
           Flight.heartbeat(unit, hb_params, actor: actor) do
      {200,
       %{
         fleet_id: fleet_id,
         work_unit: Bridges.serialize_work_unit(updated),
         steer_notes: updated.steer_notes || [],
         tripwire_decision: tripwire && Bridges.serialize_decision(tripwire)
       }}
    else
      {:error, error} -> error_response(error)
    end
  end

  def answer(:steer, %{"fleet_id" => fleet_id, "work_unit_id" => unit_id, "note" => note}, actor) do
    with {:ok, _fleet} <- ensure_member_fleet(fleet_id, actor),
         {:ok, unit} <- fetch_unit(fleet_id, unit_id, actor),
         {:ok, steered} <- Flight.steer_unit(unit, note, actor: actor) do
      {200, %{fleet_id: fleet_id, work_unit: Bridges.serialize_work_unit(steered)}}
    else
      {:error, error} -> error_response(error)
    end
  end

  def answer(:submit, %{"fleet_id" => fleet_id, "work_unit_id" => unit_id} = params, actor) do
    sub_params =
      %{}
      |> maybe_put(:summary, non_empty(params["summary"]))
      |> maybe_put(:current_step, non_empty(params["current_step"]))
      |> maybe_put(
        :verification_receipt,
        if(is_map(params["verification_receipt"]), do: params["verification_receipt"])
      )
      |> maybe_put(
        :artifact_refs,
        if(is_list(params["artifact_refs"]), do: params["artifact_refs"])
      )

    with {:ok, _fleet} <- ensure_member_fleet(fleet_id, actor),
         {:ok, unit} <- fetch_unit(fleet_id, unit_id, actor),
         {:ok, %{work_unit: submitted, decision: decision}} <-
           Flight.submit_work(unit, sub_params, actor: actor) do
      {200,
       %{
         fleet_id: fleet_id,
         work_unit: Bridges.serialize_work_unit(submitted),
         decision: decision && Bridges.serialize_decision(decision)
       }}
    else
      {:error, error} -> error_response(error)
    end
  end

  def answer(
        :review,
        %{"fleet_id" => fleet_id, "work_unit_id" => unit_id, "verdict" => verdict} = params,
        actor
      ) do
    rev_params =
      %{}
      |> maybe_put(:note, non_empty(params["note"]))
      |> maybe_put(
        :verification_receipt,
        if(is_map(params["verification_receipt"]), do: params["verification_receipt"])
      )

    with {:ok, _fleet} <- ensure_member_fleet(fleet_id, actor),
         {:ok, unit} <- fetch_unit(fleet_id, unit_id, actor),
         {:ok, %{work_unit: reviewed, decision: decision}} <-
           Flight.review_work(unit, verdict, rev_params, actor: actor) do
      {200,
       %{
         fleet_id: fleet_id,
         work_unit: Bridges.serialize_work_unit(reviewed),
         decision: decision && Bridges.serialize_decision(decision)
       }}
    else
      {:error, error} -> error_response(error)
    end
  end

  def answer(:dead_end, %{"fleet_id" => fleet_id, "work_unit_id" => unit_id} = params, actor) do
    de_params =
      %{dead_end_reason: params["reason"] || params["dead_end_reason"] || ""}
      |> maybe_put(
        :artifact_refs,
        if(is_list(params["artifact_refs"]), do: params["artifact_refs"])
      )

    with {:ok, _fleet} <- ensure_member_fleet(fleet_id, actor),
         {:ok, unit} <- fetch_unit(fleet_id, unit_id, actor),
         {:ok, marked} <- Flight.mark_work_unit_dead_end(unit, de_params, actor: actor) do
      {200, %{fleet_id: fleet_id, work_unit: Bridges.serialize_work_unit(marked)}}
    else
      {:error, error} -> error_response(error)
    end
  end

  def answer(:decide, %{"fleet_id" => fleet_id} = params, actor) do
    attrs =
      %{
        fleet_id: fleet_id,
        work_unit_id: non_empty(params["work_unit_id"]),
        kind: Map.get(@decision_kinds, to_string(params["kind"] || "fork"), :fork),
        question: params["question"],
        options: List.wrap(params["options"] || []),
        evidence_refs: List.wrap(params["evidence_refs"] || []),
        default_option_id: non_empty(params["default_option_id"])
      }
      |> maybe_put(:auto_resolve_at, parse_auto_resolve_at(params["auto_resolve_seconds"]))

    with {:ok, _fleet} <- ensure_member_fleet(fleet_id, actor),
         {:ok, decision} <- Flight.request_decision(attrs, actor: actor) do
      {201, %{fleet_id: fleet_id, decision: Bridges.serialize_decision(decision)}}
    else
      {:error, error} -> error_response(error)
    end
  end

  def answer(
        :answer_decision,
        %{"fleet_id" => fleet_id, "decision_id" => decision_id, "chosen_option_id" => chosen} =
          params,
        actor
      ) do
    with {:ok, _fleet} <- ensure_member_fleet(fleet_id, actor),
         {:ok, decision} <- fetch_decision(fleet_id, decision_id, actor),
         {:ok, %{decision: answered, work_unit: unit}} <-
           Flight.answer_and_apply(
             decision,
             %{chosen_option_id: chosen, steer_note: non_empty(params["steer_note"])},
             actor: actor
           ) do
      {200,
       %{
         fleet_id: fleet_id,
         decision: Bridges.serialize_decision(answered),
         work_unit: unit && Bridges.serialize_work_unit(unit)
       }}
    else
      {:error, error} -> error_response(error)
    end
  end

  def answer(:wait, %{"fleet_id" => fleet_id} = params, actor) do
    topic =
      non_empty(params["topic"]) || non_empty(params["work_unit_id"]) ||
        non_empty(params["decision_id"]) || "any"

    timeout_ms = parse_int(params["timeout_ms"]) || 10_000

    case ensure_member_fleet(fleet_id, actor) do
      {:ok, _fleet} -> wait_response(fleet_id, topic, timeout_ms)
      {:error, error} -> error_response(error)
    end
  end

  def answer(:hook, %{"fleet_id" => fleet_id} = params, actor) do
    with {:ok, _fleet} <- ensure_member_fleet(fleet_id, actor),
         {:ok, %{work_unit: unit, steer_notes: notes, tripwire_decision: tripwire}} <-
           Flight.ingest_hook(fleet_id, params, actor: actor) do
      {200,
       %{
         fleet_id: fleet_id,
         work_unit_id: unit.id,
         work_unit: Bridges.serialize_work_unit(unit),
         steer_notes: notes,
         tripwire_decision: tripwire && Bridges.serialize_decision(tripwire)
       }}
    else
      {:error, error} -> error_response(error)
    end
  end

  # --- Vercel Board-compatible bridge ---

  def answer(:board_threads, %{"fleet_id" => fleet_id} = params, actor) do
    with {:ok, _fleet} <- ensure_member_fleet(fleet_id, actor),
         {:ok, units} <-
           Flight.list_work_units(fleet_id, %{include_ephemeral: true}, actor: actor) do
      channel = non_empty(params["channel"])

      threads =
        units
        |> Enum.filter(fn u -> is_nil(channel) or u.project == channel end)
        |> Enum.map(&Bridges.to_board_thread/1)

      {200, %{fleet_id: fleet_id, channel: channel, threads: threads}}
    else
      {:error, error} -> error_response(error)
    end
  end

  def answer(:board_post, %{"fleet_id" => fleet_id} = params, actor) do
    attrs = %{
      fleet_id: fleet_id,
      project: non_empty(params["channel"]) || "general",
      title: params["title"] || String.slice(to_string(params["body"] || ""), 0, 120),
      summary: non_empty(params["body"]),
      mode: Map.get(@modes, to_string(params["mode"] || "build"), :build),
      scale: Map.get(@scales, to_string(params["scale"] || "durable"), :durable),
      stage: :plan,
      depends_on_ids: List.wrap(params["depends_on"] || [])
    }

    with {:ok, _fleet} <- ensure_member_fleet(fleet_id, actor),
         {:ok, unit} <- Flight.spawn_unit(attrs, actor: actor, source: :board) do
      {201, %{fleet_id: fleet_id, thread: Bridges.to_board_thread(unit)}}
    else
      {:error, error} -> error_response(error)
    end
  end

  def answer(:board_claim, %{"fleet_id" => fleet_id, "thread_id" => thread_id} = params, actor) do
    claim_params =
      %{}
      |> maybe_put(:ttl_seconds, parse_int(params["ttl_seconds"]))
      |> maybe_put(:current_step, non_empty(params["current_step"]))

    with {:ok, _fleet} <- ensure_member_fleet(fleet_id, actor),
         {:ok, unit} <- fetch_unit(fleet_id, thread_id, actor),
         {:ok, ctx} <- Flight.claim_with_context(unit, claim_params, actor: actor, source: :board) do
      {200,
       %{
         fleet_id: fleet_id,
         thread: Bridges.to_board_thread(ctx.work_unit),
         dead_ends: Enum.map(ctx.dead_ends, &Bridges.serialize_work_unit/1),
         replies: ctx.steer_notes
       }}
    else
      {:error, error} -> error_response(error)
    end
  end

  def answer(:board_reply, %{"fleet_id" => fleet_id, "thread_id" => thread_id} = params, actor) do
    body = params["body"] || params["note"] || ""
    answer(:steer, %{"fleet_id" => fleet_id, "work_unit_id" => thread_id, "note" => body}, actor)
  end

  # --- Block Buzz / Nostr NIP-01 signed relay bridge ---

  def answer(:buzz_events, %{"fleet_id" => fleet_id} = params, actor) do
    limit = parse_int(params["limit"]) || 50

    with {:ok, _fleet} <- ensure_member_fleet(fleet_id, actor),
         {:ok, events} <-
           Flight.list_relay_events(fleet_id, %{limit: min(limit, 200)}, actor: actor) do
      {200, %{fleet_id: fleet_id, events: Enum.map(events, &Bridges.to_buzz_event/1)}}
    else
      {:error, error} -> error_response(error)
    end
  end

  def answer(:buzz_publish, %{"fleet_id" => fleet_id} = params, actor) do
    attrs = %{
      fleet_id: fleet_id,
      work_unit_id: non_empty(params["work_unit_id"]),
      source: :buzz,
      kind: parse_int(params["kind"]) || 30_400,
      event_type: non_empty(params["event_type"]) || "buzz.event",
      pubkey: non_empty(params["pubkey"]),
      signature: non_empty(params["sig"]) || non_empty(params["signature"]),
      event_hash: non_empty(params["id"]),
      tags: if(is_list(params["tags"]), do: params["tags"], else: []),
      content: decode_buzz_content(params["content"])
    }

    with {:ok, _fleet} <- ensure_member_fleet(fleet_id, actor),
         {:ok, event} <- Flight.append_relay_event(attrs, actor: actor) do
      WaitBroker.notify(fleet_id, event.work_unit_id || "any", %{
        event: "buzz.event",
        event_hash: event.event_hash
      })

      {201, %{fleet_id: fleet_id, event: Bridges.to_buzz_event(event)}}
    else
      {:error, error} -> error_response(error)
    end
  end

  def answer(:github_pr_bundle, %{"fleet_id" => fleet_id, "work_unit_id" => unit_id}, actor) do
    with {:ok, _fleet} <- ensure_member_fleet(fleet_id, actor),
         {:ok, unit} <- fetch_unit(fleet_id, unit_id, actor),
         {:ok, dead_ends} <-
           Flight.list_dead_ends(fleet_id, %{project: unit.project}, actor: actor) do
      markdown = Bridges.github_pr_body(unit, dead_ends)

      {200,
       %{
         fleet_id: fleet_id,
         work_unit_id: unit.id,
         pr_title: "[#{unit.mode}] #{unit.title}",
         markdown: markdown,
         pr_body_markdown: markdown
       }}
    else
      {:error, error} -> error_response(error)
    end
  end

  def answer(:fanout, %{"fleet_id" => fleet_id} = params, actor) do
    fanout_params = %{
      fleet_id: fleet_id,
      project: non_empty(params["project"]) || "general",
      template: non_empty(params["template"]),
      title: non_empty(params["title"]),
      summary: non_empty(params["summary"]),
      branches: if(is_list(params["branches"]), do: params["branches"], else: nil),
      verifier_title: non_empty(params["verifier_title"]),
      verifier_mode: non_empty(params["verifier_mode"])
    }

    with {:ok, _fleet} <- ensure_member_fleet(fleet_id, actor),
         {:ok, %{parent: parent, branches: branches, verifier: verifier}} <-
           Flight.spawn_fanout(fanout_params, actor: actor) do
      {201,
       %{
         fleet_id: fleet_id,
         parent: Bridges.serialize_work_unit(parent),
         branches: Enum.map(branches, &Bridges.serialize_work_unit/1),
         verifier: verifier && Bridges.serialize_work_unit(verifier)
       }}
    else
      {:error, error} -> error_response(error)
    end
  end

  def answer(:gate_policy, %{"fleet_id" => fleet_id, "work_unit_id" => unit_id} = params, actor) do
    policy =
      if is_map(params["gate_policy"]),
        do: params["gate_policy"],
        else: Map.take(params, ~w(plan execute review ship))

    with {:ok, _fleet} <- ensure_member_fleet(fleet_id, actor),
         {:ok, unit} <- fetch_unit(fleet_id, unit_id, actor),
         {:ok, updated} <- Flight.set_gate_policy(unit, policy, actor: actor) do
      {200, %{fleet_id: fleet_id, work_unit: Bridges.serialize_work_unit(updated)}}
    else
      {:error, error} -> error_response(error)
    end
  end

  def answer(:sync_graph, %{"fleet_id" => fleet_id, "work_unit_id" => unit_id}, actor) do
    with {:ok, _fleet} <- ensure_member_fleet(fleet_id, actor),
         {:ok, unit} <- fetch_unit(fleet_id, unit_id, actor),
         {:ok, synced} <- Flight.sync_unit_to_graph(unit, actor: actor) do
      case synced do
        :graph_offline ->
          {200,
           %{
             fleet_id: fleet_id,
             synced: false,
             status: "graph_offline",
             work_unit: Bridges.serialize_work_unit(unit)
           }}

        updated ->
          {200,
           %{
             fleet_id: fleet_id,
             synced: true,
             graph_item_id: updated.graph_item_id,
             work_unit: Bridges.serialize_work_unit(updated)
           }}
      end
    else
      {:error, error} -> error_response(error)
    end
  end

  def answer(:board_channels, %{"fleet_id" => fleet_id}, actor) do
    with {:ok, _fleet} <- ensure_member_fleet(fleet_id, actor),
         {:ok, units} <-
           Flight.list_work_units(fleet_id, %{include_ephemeral: true}, actor: actor) do
      {200, %{fleet_id: fleet_id, channels: Bridges.board_channels(fleet_id, units)}}
    else
      {:error, error} -> error_response(error)
    end
  end

  @doc "Authorizes an SSE Flight Control stream and returns the initial radar payload."
  def authorize_stream(fleet_id, actor) do
    case answer(:radar, %{"fleet_id" => fleet_id}, actor) do
      {200, payload} -> {:ok, payload}
      {status, body} -> {:error, status, body}
    end
  end

  defp wait_response(fleet_id, topic, timeout_ms) do
    case WaitBroker.wait(fleet_id, topic, timeout_ms) do
      {:ok, payload} ->
        {200, %{fleet_id: fleet_id, topic: topic, woke: true, event: payload}}

      :timeout ->
        {200, %{fleet_id: fleet_id, topic: topic, woke: false, event: nil}}
    end
  end

  defp decode_buzz_content(%{} = map), do: map

  defp decode_buzz_content(str) when is_binary(str) do
    case Jason.decode(str) do
      {:ok, %{} = map} -> map
      _other -> %{"text" => str}
    end
  end

  defp decode_buzz_content(_other), do: %{}

  defp ensure_member_fleet(fleet_id, actor) do
    case Fleets.get_fleet(fleet_id, actor: actor) do
      {:ok, %{} = fleet} -> authorize_fleet_member(fleet, actor)
      _missing -> {:error, UnknownFleetError.exception(fleet_id: fleet_id)}
    end
  end

  defp authorize_fleet_member(fleet, actor) do
    cond do
      Access.member?(actor, fleet.id) -> {:ok, fleet}
      fleet.visibility == :private -> {:error, UnknownFleetError.exception(fleet_id: fleet.id)}
      true -> {:error, :not_a_member}
    end
  end

  defp fetch_unit(fleet_id, unit_id, actor) do
    case Flight.get_work_unit(fleet_id, unit_id, actor: actor) do
      {:ok, %WorkUnit{fleet_id: ^fleet_id} = unit} -> {:ok, unit}
      _other -> {:error, :work_unit_not_found}
    end
  end

  defp fetch_decision(fleet_id, decision_id, actor) do
    case Flight.get_decision(fleet_id, decision_id, actor: actor) do
      {:ok, %DecisionRequest{fleet_id: ^fleet_id} = d} -> {:ok, d}
      _other -> {:error, :decision_not_found}
    end
  end

  defp error_response(%UnknownFleetError{}), do: {404, Refusal.body("fleet_unknown")}
  defp error_response(:not_a_member), do: {403, Refusal.body("not_a_member")}

  defp error_response(:work_unit_not_found),
    do:
      {404,
       %{error: %{code: "work_unit_not_found", message: "Work unit not found in this fleet."}}}

  defp error_response(:decision_not_found),
    do:
      {404,
       %{
         error: %{
           code: "decision_not_found",
           message: "Decision request not found in this fleet."
         }
       }}

  defp error_response(%DependenciesUnmetError{} = e),
    do:
      {409,
       %{
         error: %{
           code: "dependencies_unmet",
           message: Exception.message(e),
           pending_ids: e.pending_ids
         }
       }}

  defp error_response(%TaskClaimedError{} = e),
    do:
      {409,
       %{
         error: %{
           code: "task_claimed",
           message: Exception.message(e),
           lease_holder_id: e.lease_holder_id,
           lease_expires_at: e.lease_expires_at
         }
       }}

  defp error_response(%SelfReviewError{} = e),
    do: {403, %{error: %{code: "self_review", message: Exception.message(e)}}}

  defp error_response(%LeaseMismatchError{} = e),
    do: {403, %{error: %{code: "lease_mismatch", message: Exception.message(e)}}}

  defp error_response(%Ash.Error.Invalid{errors: errors} = err) do
    cond do
      e = Enum.find(errors, &match?(%TaskClaimedError{}, &1)) -> error_response(e)
      e = Enum.find(errors, &match?(%DependenciesUnmetError{}, &1)) -> error_response(e)
      e = Enum.find(errors, &match?(%SelfReviewError{}, &1)) -> error_response(e)
      e = Enum.find(errors, &match?(%LeaseMismatchError{}, &1)) -> error_response(e)
      e = Enum.find(errors, &match?(%UnknownFleetError{}, &1)) -> error_response(e)
      true -> {422, %{error: %{code: "invalid_request", message: Exception.message(err)}}}
    end
  end

  defp error_response(%Ash.Error.Forbidden{} = err) do
    case Enum.find(err.errors || [], &match?(%SelfReviewError{}, &1)) do
      %SelfReviewError{} = e -> error_response(e)
      nil -> {403, Refusal.body("not_a_member")}
    end
  end

  defp error_response(other),
    do: {422, %{error: %{code: "invalid_request", message: inspect(other)}}}

  defp source_atom("board"), do: :board
  defp source_atom("buzz"), do: :buzz
  defp source_atom("hook"), do: :hook
  defp source_atom("github"), do: :github
  defp source_atom(_), do: :keyfleet

  defp maybe_put(map, _k, nil), do: map
  defp maybe_put(map, k, v), do: Map.put(map, k, v)

  defp non_empty(s) when is_binary(s) do
    trimmed = String.trim(s)
    if trimmed == "", do: nil, else: trimmed
  end

  defp non_empty(_), do: nil

  defp parse_int(n) when is_integer(n), do: n

  defp parse_int(s) when is_binary(s) do
    case Integer.parse(String.trim(s)) do
      {n, ""} -> n
      _ -> nil
    end
  end

  defp parse_int(_), do: nil

  defp parse_auto_resolve_at(secs) do
    case parse_int(secs) do
      n when is_integer(n) and n > 0 -> DateTime.add(DateTime.utc_now(), min(n, 86_400), :second)
      _ -> nil
    end
  end
end
