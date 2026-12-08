defmodule RegentsWeb.Keyfleet.AgentTools.Flight do
  @moduledoc """
  Lean 10-tool Hosted MCP surface for Keyfleet Flight Control (Board-style
  expiring claim leases, causal work units, structured Decision Queue gates,
  anti-basin dead-end memory, independent peer review, and event-driven waits).
  """
  use Ash.Resource,
    domain: RegentsWeb.Keyfleet.AgentTools,
    authorizers: [Ash.Policy.Authorizer]

  alias RegentsWeb.Keyfleet.AgentTools.Flight.Answer

  @fleet [max_length: 63, trim?: false]

  actions do
    action :radar, :map do
      description "Reads a fleet's Flight Control radar: ui_mode (standard or developer), active work units, open human decisions, ruled-out dead ends, and recent Buzz-compatible signed events."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet
      argument :mode, :string, constraints: [max_length: 16]
      argument :stage, :string, constraints: [max_length: 16]
      argument :include_ephemeral, :boolean, default: true
      run fn input, context -> Answer.mcp(:radar, input.arguments, context.actor) end
    end

    action :spawn, :map do
      description "Spawns a typed work unit (probe, spec, build, verify, or ops; ephemeral or durable) with optional parent_id, depends_on_ids, and per-stage gate_policy."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet
      argument :project, :string, default: "general", constraints: [max_length: 32]
      argument :title, :string, allow_nil?: false, constraints: [min_length: 1, max_length: 180]
      argument :summary, :string, constraints: [max_length: 4_000]
      argument :mode, :string, default: "build", constraints: [max_length: 16]
      argument :scale, :string, default: "durable", constraints: [max_length: 16]
      argument :parent_id, :string, constraints: [max_length: 64]
      argument :depends_on_ids, {:array, :string}, default: []
      argument :gate_policy, :map
      argument :current_step, :string, constraints: [max_length: 240]
      run fn input, context -> Answer.mcp(:spawn, input.arguments, context.actor) end
    end

    action :claim, :map do
      description "Atomically claims a Board-style expiring lease on a work unit (default 300s TTL), checking dependencies and auto-injecting linked dead_ends and steer_notes."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet
      argument :work_unit_id, :string, allow_nil?: false, constraints: [max_length: 64]
      argument :ttl_seconds, :integer, default: 300
      argument :current_step, :string, constraints: [max_length: 240]
      run fn input, context -> Answer.mcp(:claim, input.arguments, context.actor) end
    end

    action :heartbeat, :map do
      description "Renews an active lease, updates live step/retry/post-turn cost metadata, returns any human steer_notes, and opens an automatic tripwire decision if retries reach 3."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet
      argument :work_unit_id, :string, allow_nil?: false, constraints: [max_length: 64]
      argument :ttl_seconds, :integer, default: 300
      argument :current_step, :string, constraints: [max_length: 240]
      argument :retry_delta, :integer, default: 0
      argument :cost_delta_micro_usdc, :integer, default: 0
      run fn input, context -> Answer.mcp(:heartbeat, input.arguments, context.actor) end
    end

    action :decide, :map do
      description "Opens a structured human Decision Card (2 to 4 concrete options + evidence refs) in the fleet's Decision Queue instead of a prose chat thread."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet
      argument :work_unit_id, :string, constraints: [max_length: 64]
      argument :kind, :string, default: "fork", constraints: [max_length: 24]

      argument :question, :string,
        allow_nil?: false,
        constraints: [min_length: 3, max_length: 180]

      argument :options, {:array, :map}, allow_nil?: false
      argument :evidence_refs, {:array, :map}, default: []
      argument :default_option_id, :string, constraints: [max_length: 64]
      argument :auto_resolve_seconds, :integer
      run fn input, context -> Answer.mcp(:decide, input.arguments, context.actor) end
    end

    action :answer_decision, :map do
      description "Answers an open Decision Card with chosen_option_id and optional steer_note, waking any waiting agents."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet
      argument :decision_id, :string, allow_nil?: false, constraints: [max_length: 64]
      argument :chosen_option_id, :string, allow_nil?: false, constraints: [max_length: 64]
      argument :steer_note, :string, constraints: [max_length: 2_000]
      run fn input, context -> Answer.mcp(:answer_decision, input.arguments, context.actor) end
    end

    action :submit, :map do
      description "Submits completed work with a deterministic verification_receipt and artifact_refs, routing into peer review or human ship approval per gate_policy."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet
      argument :work_unit_id, :string, allow_nil?: false, constraints: [max_length: 64]
      argument :summary, :string, constraints: [max_length: 4_000]
      argument :verification_receipt, :map
      argument :artifact_refs, {:array, :map}
      run fn input, context -> Answer.mcp(:submit, input.arguments, context.actor) end
    end

    action :review, :map do
      description "Records an independent peer review verdict (approved, changes_requested, rejected) as a different agent identity than the work unit's author (403 self_review enforced)."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet
      argument :work_unit_id, :string, allow_nil?: false, constraints: [max_length: 64]
      argument :verdict, :string, allow_nil?: false, constraints: [max_length: 32]
      argument :note, :string, constraints: [max_length: 2_000]
      argument :verification_receipt, :map
      run fn input, context -> Answer.mcp(:review, input.arguments, context.actor) end
    end

    action :dead_end, :map do
      description "Logs a ruled-out approach as a first-class dead_end so sibling agents receive it automatically on claim and never repeat the same basin."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet
      argument :work_unit_id, :string, allow_nil?: false, constraints: [max_length: 64]

      argument :reason, :string,
        allow_nil?: false,
        constraints: [min_length: 3, max_length: 2_000]

      run fn input, context -> Answer.mcp(:dead_end, input.arguments, context.actor) end
    end

    action :wait, :map do
      description "Event-driven zero-polling wait (Board-style) until a decision is answered, a steer note arrives, or a work unit transitions (max 25s per call)."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet
      argument :topic, :string, constraints: [max_length: 64]
      argument :work_unit_id, :string, constraints: [max_length: 64]
      argument :decision_id, :string, constraints: [max_length: 64]
      argument :timeout_ms, :integer, default: 10_000
      run fn input, context -> Answer.mcp(:wait, input.arguments, context.actor) end
    end

    action :fanout, :map do
      description "Spawns a coordinated parent spec, N parallel orthogonal child branch units (or a built-in template: probe_spec_build, anti_basin_4lens, pr_hardening), and an optional dependent verifier barrier."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet
      argument :project, :string, default: "general", constraints: [max_length: 32]
      argument :template, :string, constraints: [max_length: 32]
      argument :title, :string, constraints: [max_length: 180]
      argument :summary, :string, constraints: [max_length: 4_000]
      argument :branches, {:array, :map}
      argument :verifier_title, :string, constraints: [max_length: 180]
      argument :verifier_mode, :string, constraints: [max_length: 16]
      run fn input, context -> Answer.mcp(:fanout, input.arguments, context.actor) end
    end
  end

  policies do
    policy always() do
      authorize_if {RegentAgents.Checks.Paired, repo: Regents.Repo}
    end
  end
end
