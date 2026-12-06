defmodule RegentsWeb.Keyfleet.AgentTools.Code do
  @moduledoc """
  A project's code as an agent reads it: the changes sent lately to its
  repository (`pushes`), its history (`commits`), one commit with what it
  changed (`commit`) and one file at a commit, whole (`file`). Each takes
  what its signed request takes, checked as
  that request's body is, and answers and refuses as it does
  (`RegentsWeb.Keyfleet.AgentTools.Run`, `RegentsWeb.Keyfleet.AgentTools.Code.Answer`). Only
  an agent runs them, never a connected app on its own; the code's own
  policies decide what it reads.
  """
  use Ash.Resource,
    domain: RegentsWeb.Keyfleet.AgentTools,
    authorizers: [Ash.Policy.Authorizer]

  alias RegentsWeb.Keyfleet.AgentTools.Run

  @fleet [max_length: 63, trim?: false]
  @project [match: ~r/\A[a-z0-9]+(-[a-z0-9]+)*\z/, max_length: 32]
  @commit [match: ~r/\A([0-9a-f]{40}|[0-9a-f]{64})\z/]
  @path [max_length: 1024, trim?: false]

  actions do
    action :pushes, :map do
      description "The changes sent lately to a project's code, each with its commit's address."

      argument :fleet_id, :string,
        allow_nil?: false,
        constraints: @fleet,
        description: "Fleet identifier (e.g. fleet_tech_classic or a Personal Fleet id)."

      argument :project, :string,
        allow_nil?: false,
        constraints: @project,
        description: "Lowercase hyphenated project slug (e.g. general)."

      run &Run.call(__MODULE__.Answer, "code_pushes", &1, &2)
    end

    action :commits, :map do
      description "A project's code history, a page at a time, from a commit."

      argument :fleet_id, :string,
        allow_nil?: false,
        constraints: @fleet,
        description: "Fleet identifier (e.g. fleet_tech_classic or a Personal Fleet id)."

      argument :project, :string,
        allow_nil?: false,
        constraints: @project,
        description: "Lowercase hyphenated project slug (e.g. general)."

      argument :from, :string,
        constraints: @commit,
        description:
          "Optional starting full 40-char SHA-1 or 64-char SHA-256 lowercase hex commit hash."

      argument :page, :integer,
        constraints: [min: 1, max: 300],
        description: "Optional 1-based page number (1-300)."

      run &Run.call(__MODULE__.Answer, "code_commits", &1, &2)
    end

    action :commit, :map do
      description "One commit of a project's code, with what it changed."

      argument :fleet_id, :string,
        allow_nil?: false,
        constraints: @fleet,
        description: "Fleet identifier (e.g. fleet_tech_classic or a Personal Fleet id)."

      argument :project, :string,
        allow_nil?: false,
        constraints: @project,
        description: "Lowercase hyphenated project slug (e.g. general)."

      argument :commit, :string,
        allow_nil?: false,
        constraints: @commit,
        description: "Full 40-char SHA-1 or 64-char SHA-256 lowercase hex commit hash."

      run &Run.call(__MODULE__.Answer, "code_commit", &1, &2)
    end

    action :file, :map do
      description "One file of a project's code at a commit, whole."

      argument :fleet_id, :string,
        allow_nil?: false,
        constraints: @fleet,
        description: "Fleet identifier (e.g. fleet_tech_classic or a Personal Fleet id)."

      argument :project, :string,
        allow_nil?: false,
        constraints: @project,
        description: "Lowercase hyphenated project slug (e.g. general)."

      argument :commit, :string,
        allow_nil?: false,
        constraints: @commit,
        description: "Full 40-char SHA-1 or 64-char SHA-256 lowercase hex commit hash."

      argument :path, :string,
        allow_nil?: false,
        constraints: @path,
        description:
          "Repository-relative file path (no leading '/', no '.' or '..' path segments, e.g. README.md)."

      run &Run.call(__MODULE__.Answer, "code_file", &1, &2)
    end
  end

  policies do
    policy always() do
      authorize_if {RegentAgents.Checks.Paired, repo: Regents.Repo}
    end
  end
end
