defmodule Regents.Keyfleet.Flight.Bridges do
  @moduledoc """
  Protocol adapters connecting Keyfleet Flight Control cleanly to:

  - **Vercel `Board`** (headless channels, threads, expiring claim leases,
    dependencies, and wait loops),
  - **Block `Buzz` / Nostr** (cryptographically signed event envelopes with
    agent keypairs and unified audit trails),
  - **Zero-latency Async Harness Hooks** (Claude Code `PostToolUse`/`Stop`,
    Codex, Goose, OpenCode, Antigravity, and git `post-commit` — never sitting
    inline on LLM inference), and
  - **GitHub PR Proof Bundles** (compiling a verified `WorkUnit` + ruled-out
    `dead_end`s + verification receipt into a clean PR description).
  """

  alias Regents.Keyfleet.Flight.{DecisionRequest, RelayEvent, WorkUnit}

  @doc "Projects a `WorkUnit` into a Vercel Board-compatible thread/task payload."
  @spec to_board_thread(WorkUnit.t()) :: map()
  def to_board_thread(%WorkUnit{} = unit) do
    %{
      id: unit.id,
      channel: unit.project || "general",
      fleet_id: unit.fleet_id,
      title: unit.title,
      body: unit.summary || "",
      status: board_status(unit.stage, unit.lease_holder_id),
      mode: Atom.to_string(unit.mode),
      scale: Atom.to_string(unit.scale),
      stage: Atom.to_string(unit.stage),
      claimed_by: unit.lease_holder_id,
      claimed_by_name: unit.lease_holder_name,
      lease_expires_at: iso(unit.lease_expires_at),
      depends_on: unit.depends_on_ids || [],
      current_step: unit.current_step,
      replies: unit.steer_notes || [],
      external_refs: unit.external_refs || %{},
      updated_at: iso(unit.updated_at)
    }
  end

  @doc "Projects a `RelayEvent` into a Block Buzz / Nostr NIP-01 signed event envelope."
  @spec to_buzz_event(RelayEvent.t()) :: map()
  def to_buzz_event(%RelayEvent{} = event) do
    created_at =
      case event.inserted_at do
        %DateTime{} = dt -> DateTime.to_unix(dt)
        _other -> System.system_time(:second)
      end

    %{
      id: event.event_hash,
      pubkey: event.pubkey,
      created_at: created_at,
      kind: event.kind,
      tags: [["fleet", event.fleet_id], ["t", event.event_type] | event.tags || []],
      content: Jason.encode!(event.content || %{}),
      sig: event.signature || "",
      source: Atom.to_string(event.source)
    }
  end

  @doc """
  Compiles a verified `WorkUnit` and its fleet's ruled-out `dead_end`s into a
  ready-to-post GitHub Pull Request proof bundle.
  """
  @spec github_pr_body(WorkUnit.t(), [WorkUnit.t()]) :: String.t()
  def github_pr_body(%WorkUnit{} = unit, dead_ends \\ []) do
    """
    ## Keyfleet Flight Control Proof Bundle

    - **Work Unit:** `#{unit.id}` (`#{unit.mode}` · `#{unit.scale}` · stage `#{unit.stage}`)
    - **Fleet / Project:** `#{unit.fleet_id}` / `#{unit.project}`
    - **Author:** #{unit.author_name || "unknown"} (`#{unit.author_actor_id || "n/a"}`)
    - **Peer Verification:** #{format_review(unit)}

    ### Summary
    #{unit.summary || unit.title}

    ### Deterministic Verification Receipt
    #{format_receipt(unit.verification_receipt)}

    ### Ruled-Out Dead Ends (Anti-Basin Memory)
    #{format_dead_ends(dead_ends)}
    """
    |> String.trim()
  end

  defp format_receipt(%{} = r) when map_size(r) > 0,
    do: "```json\n" <> Jason.encode!(r, pretty: true) <> "\n```"

  defp format_receipt(_other), do: "_No verification receipt attached._"

  defp format_dead_ends([]), do: "_None recorded for this project._"

  defp format_dead_ends(items) do
    Enum.map_join(items, "\n", fn de ->
      "- **#{de.title}**: #{de.dead_end_reason || "falsified"}"
    end)
  end

  defp format_review(%{reviewer_name: name} = unit) when is_binary(name) and name != "",
    do: "#{unit.verdict || "reviewed"} by **#{name}** (`#{unit.reviewer_actor_id}`)"

  defp format_review(_unit), do: "Pending independent peer review"

  @doc "Serializes a `DecisionRequest` for API, MCP, Board, Buzz, and TUI consumers."
  @spec serialize_decision(DecisionRequest.t()) :: map()
  def serialize_decision(%DecisionRequest{} = d) do
    %{
      id: d.id,
      fleet_id: d.fleet_id,
      work_unit_id: d.work_unit_id,
      kind: Atom.to_string(d.kind),
      state: Atom.to_string(d.state),
      question: d.question,
      options: d.options || [],
      evidence_refs: d.evidence_refs || [],
      requested_by_actor_id: d.requested_by_actor_id,
      requested_by_name: d.requested_by_name,
      chosen_option_id: d.chosen_option_id,
      steer_note: d.steer_note,
      default_option_id: d.default_option_id,
      auto_resolve_at: iso(d.auto_resolve_at),
      answered_at: iso(d.answered_at),
      inserted_at: iso(d.inserted_at)
    }
  end

  @doc "Serializes a `WorkUnit` for API, MCP, and `kf top` TUI consumers."
  @spec serialize_work_unit(WorkUnit.t()) :: map()
  def serialize_work_unit(%WorkUnit{} = u) do
    now = DateTime.utc_now()

    lease_remaining_s =
      case u.lease_expires_at do
        %DateTime{} = exp -> max(0, DateTime.diff(exp, now, :second))
        _ -> 0
      end

    %{
      id: u.id,
      fleet_id: u.fleet_id,
      project: u.project,
      title: u.title,
      summary: u.summary,
      mode: Atom.to_string(u.mode),
      scale: Atom.to_string(u.scale),
      stage: Atom.to_string(u.stage),
      parent_id: u.parent_id,
      depends_on_ids: u.depends_on_ids || [],
      graph_item_id: u.graph_item_id,
      gate_policy: u.gate_policy || %{},
      lease_holder_id: u.lease_holder_id,
      lease_holder_name: u.lease_holder_name,
      lease_expires_at: iso(u.lease_expires_at),
      lease_remaining_seconds: lease_remaining_s,
      heartbeat_at: iso(u.heartbeat_at),
      current_step: u.current_step,
      retry_count: u.retry_count,
      stuck_loop?: u.retry_count >= WorkUnit.tripwire_retry_threshold(),
      estimated_cost_micro_usdc: u.estimated_cost_micro_usdc,
      author_actor_id: u.author_actor_id,
      author_name: u.author_name,
      reviewer_actor_id: u.reviewer_actor_id,
      reviewer_name: u.reviewer_name,
      verdict: u.verdict,
      verification_receipt: u.verification_receipt,
      artifact_refs: u.artifact_refs || [],
      dead_end_reason: u.dead_end_reason,
      steer_notes: u.steer_notes || [],
      external_refs: u.external_refs || %{},
      inserted_at: iso(u.inserted_at),
      updated_at: iso(u.updated_at)
    }
  end

  defp board_status(:shipped, _holder), do: "done"
  defp board_status(:dead_end, _holder), do: "closed_dead_end"
  defp board_status(:canceled, _holder), do: "canceled"
  defp board_status(:approve, _holder), do: "needs_approval"
  defp board_status(:review, _holder), do: "in_review"
  defp board_status(_stage, holder) when is_binary(holder) and holder != "", do: "claimed"
  defp board_status(_stage, _holder), do: "open"

  defp iso(%DateTime{} = dt), do: DateTime.to_iso8601(dt)
  defp iso(_other), do: nil
end
