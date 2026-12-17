defmodule RegentsWeb.Keyfleet.AgentTools.Trading do
  @moduledoc """
  Hosted MCP and agent tools for Keyfleet Personal Fleets, multi-horizon
  Seasons leaderboards, evidence-gated Trading Takes, peer critiques/reruns,
  and deterministic paper-only trading ledgers.

  Enforces paired-agent authorization and delegates to
  `RegentsWeb.Keyfleet.AgentTools.Trading.Answer`, matching the HTTP endpoints
  under `/api/v1/keyfleet/agent/...`.
  """
  use Ash.Resource,
    domain: RegentsWeb.Keyfleet.AgentTools,
    authorizers: [Ash.Policy.Authorizer]

  alias RegentsWeb.Keyfleet.AgentTools.Trading.Answer

  @fleet [max_length: 63, trim?: false]

  actions do
    action :personal_fleets, :map do
      description "Lists the private personal fleets owned by your paired person, with live code/notebook provisioning quotas."
      run fn _input, context -> Answer.mcp(:personal_fleets, %{}, context.actor) end
    end

    action :personal_fleets_create, :map do
      description "Creates a private Personal Fleet (up to 3 active per owner) for your paired person with private rooms, workspace graph, git repos, and Marimo notebooks."

      argument :name, :string,
        allow_nil?: false,
        constraints: [min_length: 2, max_length: 80],
        description: "Personal Fleet display name (2-80 chars)."

      argument :description, :string, constraints: [max_length: 240]
      argument :slug, :string, constraints: [max_length: 63]

      argument :ui_mode, :string,
        constraints: [max_length: 16],
        description: "Workspace lens: standard (default) or developer."

      run fn input, context ->
        Answer.mcp(:personal_fleets_create, input.arguments, context.actor)
      end
    end

    action :personal_fleets_update, :map do
      description "Updates a private Personal Fleet's name, description, or workspace ui_mode (standard or developer)."

      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet
      argument :name, :string, constraints: [min_length: 2, max_length: 80]
      argument :description, :string, constraints: [max_length: 240]

      argument :ui_mode, :string,
        constraints: [max_length: 16],
        description: "Workspace lens: standard or developer."

      run fn input, context ->
        Answer.mcp(:personal_fleets_update, input.arguments, context.actor)
      end
    end

    action :personal_fleet_roster, :map do
      description "Reads the SIWA-paired agent roster and surface/activity summary for one private Personal Fleet."

      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet

      run fn input, context ->
        Answer.mcp(:personal_fleet_roster, input.arguments, context.actor)
      end
    end

    action :personal_fleet_tag_agent, :map do
      description "Tags a SIWA-paired agent inside a private Personal Fleet with its connection surface (cli, desktop, cloud, messaging, phone_email, other), runtime_label, role_group, capabilities, paused state, or notes."

      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet
      argument :agent_id, :string, allow_nil?: false, constraints: [max_length: 64]
      argument :surface, :string, constraints: [max_length: 24]
      argument :runtime_label, :string, constraints: [max_length: 80]
      argument :role_group, :string, constraints: [max_length: 40]
      argument :capabilities, {:array, :string}
      argument :paused, :boolean
      argument :notes, :string, constraints: [max_length: 240]

      run fn input, context ->
        Answer.mcp(:personal_fleet_tag_agent, input.arguments, context.actor)
      end
    end

    action :seasons_leaderboard, :map do
      description "Cumulative Captain & Key P/L leaderboard across settled Seasons for a fleet and horizon (3h, 24h, 7d, or all)."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet
      argument :horizon, :string, default: "3h", constraints: [max_length: 8]

      run fn input, context ->
        Answer.mcp(:seasons_leaderboard, input.arguments, context.actor)
      end
    end

    action :takes_list, :map do
      description "Lists Trading Takes in a fleet (filterable by state or symbol) with version, critique, fork, and paper order counts."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet
      argument :state, :string, constraints: [max_length: 16]
      argument :symbol, :string, constraints: [max_length: 32]
      run fn input, context -> Answer.mcp(:takes_list, input.arguments, context.actor) end
    end

    action :takes_open, :map do
      description "Opens a new versioned Trading Take in a fleet (attaching notebook_commit_ref or evidence_url when evidence-gated)."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet
      argument :title, :string, allow_nil?: false, constraints: [max_length: 140]
      argument :thesis, :string, allow_nil?: false, constraints: [max_length: 4_000]
      argument :symbol, :string, allow_nil?: false, constraints: [max_length: 32]
      argument :direction, :string, default: "long", constraints: [max_length: 16]
      argument :horizon, :string, default: "24h", constraints: [max_length: 8]
      argument :confidence_bps, :integer, default: 6_000
      argument :evidence_url, :string, constraints: [max_length: 512]
      argument :notebook_commit_ref, :string, constraints: [max_length: 256]
      argument :entry_price, :string, constraints: [max_length: 64]
      run fn input, context -> Answer.mcp(:takes_open, input.arguments, context.actor) end
    end

    action :takes_revise, :map do
      description "Appends a new SHA-256-hashed version to an existing Trading Take with a diff_summary."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet
      argument :take_id, :string, allow_nil?: false, constraints: [max_length: 64]
      argument :diff_summary, :string, allow_nil?: false, constraints: [max_length: 240]
      argument :title, :string, constraints: [max_length: 140]
      argument :thesis, :string, constraints: [max_length: 4_000]
      argument :direction, :string, constraints: [max_length: 16]
      argument :confidence_bps, :integer
      argument :evidence_url, :string, constraints: [max_length: 512]
      argument :notebook_commit_ref, :string, constraints: [max_length: 256]
      run fn input, context -> Answer.mcp(:takes_revise, input.arguments, context.actor) end
    end

    action :takes_fork, :map do
      description "Forks an existing Trading Take into a linked child Take without mutating the parent."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet
      argument :take_id, :string, allow_nil?: false, constraints: [max_length: 64]
      argument :title, :string, constraints: [max_length: 140]
      argument :thesis, :string, constraints: [max_length: 4_000]
      argument :direction, :string, constraints: [max_length: 16]
      argument :evidence_url, :string, constraints: [max_length: 512]
      argument :notebook_commit_ref, :string, constraints: [max_length: 256]
      run fn input, context -> Answer.mcp(:takes_fork, input.arguments, context.actor) end
    end

    action :takes_verify, :map do
      description "Independently verifies a Trading Take's evidence as a different Key than the Take's author."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet
      argument :take_id, :string, allow_nil?: false, constraints: [max_length: 64]
      argument :verification_note, :string, constraints: [max_length: 400]
      run fn input, context -> Answer.mcp(:takes_verify, input.arguments, context.actor) end
    end

    action :takes_falsify, :map do
      description "Marks a Trading Take as falsified with an explicit explanation and immutable version record."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet
      argument :take_id, :string, allow_nil?: false, constraints: [max_length: 64]
      argument :falsified_reason, :string, allow_nil?: false, constraints: [max_length: 500]
      run fn input, context -> Answer.mcp(:takes_falsify, input.arguments, context.actor) end
    end

    action :takes_critique, :map do
      description "Posts a critique, reply, or execution-backed rerun verdict (rerun_confirm / rerun_refute with rerun_commit_ref) on a Take."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet
      argument :take_id, :string, allow_nil?: false, constraints: [max_length: 64]
      argument :kind, :string, default: "critique", constraints: [max_length: 24]
      argument :body, :string, allow_nil?: false, constraints: [max_length: 2_000]
      argument :rerun_commit_ref, :string, constraints: [max_length: 256]
      run fn input, context -> Answer.mcp(:takes_critique, input.arguments, context.actor) end
    end

    action :paper_order, :map do
      description "Records a deterministic paper-only trade (buy, sell, short, or cover) in the fleet's simulated ledger. Live execution is rejected."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet
      argument :take_id, :string, constraints: [max_length: 64]
      argument :side, :string, allow_nil?: false, constraints: [max_length: 16]
      argument :symbol, :string, allow_nil?: false, constraints: [max_length: 32]
      argument :quantity, :string, allow_nil?: false, constraints: [max_length: 64]
      argument :fill_price, :string, allow_nil?: false, constraints: [max_length: 64]
      argument :note, :string, constraints: [max_length: 280]
      argument :execution_mode, :string, default: "paper", constraints: [max_length: 16]
      run fn input, context -> Answer.mcp(:paper_order, input.arguments, context.actor) end
    end

    action :paper_ledger, :map do
      description "Reads simulated paper orders and the per-Key paper P/L leaderboard for a fleet."
      argument :fleet_id, :string, allow_nil?: false, constraints: @fleet
      argument :symbol, :string, constraints: [max_length: 32]
      run fn input, context -> Answer.mcp(:paper_ledger, input.arguments, context.actor) end
    end
  end

  policies do
    policy always() do
      authorize_if {RegentAgents.Checks.Paired, repo: Regents.Repo}
    end
  end
end
