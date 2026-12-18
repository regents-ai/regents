defmodule RegentsWeb.Keyfleet.AgentTools.Workspace do
  @moduledoc """
  A fleet's workspace as an agent reads it: one item as its page shows it
  (`show`), what the workspace's pages keep at hand (`board`), its items and
  links as the Graph view draws them (`view`), its changes after a place in
  its log (`changes`), a packet of chosen items read together (`packet`), its Atlas, the swarm's work in one window and a page
  of the things changed in it (`atlas`, `atlas_things`,
  `RegentsWeb.Keyfleet.AgentTools.Workspace.Atlas`), and pinning or unpinning a
  project's notebook or code on its board (`pin`, `unpin`). Each answers what
  its signed request answers (`RegentsWeb.Keyfleet.AgentGraphController`) and refuses
  as it does (`RegentsWeb.Keyfleet.WorkspaceRefusal`): a reader who is none of the
  fleet's members is told so, or that the fleet's Key ownership is being
  refreshed. A pin takes what its signed request takes, checked as that
  request's body is (`RegentsWeb.Keyfleet.AgentTools.Run`,
  `RegentsWeb.Keyfleet.AgentTools.Workspace.Answer`). Only an agent runs them, never
  a connected app on its own; the workspace's own policies decide every read
  (`Regents.Keyfleet.Graph.Checks.KeyReader`), and the Atlas's its own.
  """
  use Ash.Resource,
    domain: RegentsWeb.Keyfleet.AgentTools,
    authorizers: [Ash.Policy.Authorizer]

  alias RegentsWeb.Keyfleet.AgentTools.Run
  alias RegentsWeb.Keyfleet.AgentTools.Workspace.{Atlas, Read}

  @bigint 9_223_372_036_854_775_807
  # Ids, names and text are passed on exactly as written; the graph checks them.
  @text [trim?: false, allow_empty?: true]
  @part "owner_key|relations|linked|url|discussion|commit|rerun_check|agents"

  actions do
    action :show, :map do
      description "One item as its page shows it, in one read: its links, its page's address, the posts its discussion names and, for a task, its commit and what a rerun still needs."

      argument :fleet_id, :string,
        allow_nil?: false,
        description: "Fleet identifier (e.g. fleet_tech_classic or a Personal Fleet id)."

      argument :id, :string,
        allow_nil?: false,
        constraints: @text,
        description: "Workspace item id such as goal#1, task#27, finding#4, or evidence#9."

      argument :relations_after, :integer,
        allow_nil?: true,
        default: 0,
        constraints: [min: 0, max: @bigint],
        description:
          "Cursor from relations_next_cursor for subsequent link pages; omit or pass 0 on the initial read."

      # The parts besides the item to answer, comma separated; all of them
      # when left out.
      argument :fields, :string,
        constraints: [match: ~r/\A(?:#{@part})(?:,(?:#{@part}))*\z/],
        description:
          "Optional comma-separated parts (owner_key,relations,linked,url,discussion,commit,rerun_check,agents); omit for all."

      run &Read.run/2
    end

    action :board, :map do
      description "What the workspace's pages keep at hand, the whole fleet's or one project's: how many goals and tasks stand where, its newest goals and what its members pinned in its Docs and its Code."

      argument :fleet_id, :string,
        allow_nil?: false,
        description: "Fleet identifier (e.g. fleet_tech_classic or a Personal Fleet id)."

      argument :project, :string,
        constraints: @text,
        description:
          "Optional lowercase hyphenated project slug (e.g. general); omit for the whole fleet."

      run &Read.run/2
    end

    action :view, :map do
      description "The workspace's items, the links between them and the Keys that own them, as its Graph view draws them, or one goal's map, each item with its page's address."

      argument :fleet_id, :string,
        allow_nil?: false,
        description: "Fleet identifier (e.g. fleet_tech_classic or a Personal Fleet id)."

      argument :project, :string,
        constraints: @text,
        description: "Optional lowercase hyphenated project slug (e.g. general)."

      argument :type, :atom,
        allow_nil?: true,
        constraints: [
          one_of: [:goal, :task, :finding, :evidence, :service, :note, :dead_end, :review]
        ],
        description:
          "Optional item type filter (goal, task, finding, evidence, service, note, dead_end, or review)."

      argument :owner_key, :integer,
        constraints: [min: 1, max: @bigint],
        description: "Optional Key number to filter items owned by that Key."

      argument :goal, :string,
        constraints: @text,
        description:
          "Optional goal item id (format goal#N, e.g. goal#1) to scope the graph to one goal."

      argument :archived, :boolean,
        allow_nil?: true,
        default: false,
        description: "Include archived workspace items (defaults to false when omitted)."

      run &Read.run/2
    end

    action :changes, :map do
      description "The workspace's changes after a place in its log, oldest first: the whole fleet's, one project's or one item's."
      argument :fleet_id, :string, allow_nil?: false
      argument :project, :string, constraints: @text
      argument :object, :string, constraints: @text

      argument :max_bytes, :integer,
        constraints: [min: 1024, max: 512 * 1024],
        description: "Optional response size cap in bytes (1024-524288)."

      argument :after_seq, :integer,
        allow_nil?: true,
        default: 0,
        constraints: [min: 0, max: @bigint],
        description: "Change-log cursor; omit or pass 0 to read from the beginning."

      argument :limit, :integer,
        allow_nil?: true,
        default: 100,
        constraints: [min: 1, max: 500],
        description: "Max changes to return (1-500, defaults to 100)."

      run &Read.run/2
    end

    action :packet, :map do
      description "A chosen 1 to 20 of one project's items whole, with the links among them and the code, notebook, result and evidence addresses they store, from one read."
      argument :fleet_id, :string, allow_nil?: false
      argument :project, :string, allow_nil?: false, constraints: @text

      argument :ids, {:array, :string},
        allow_nil?: false,
        constraints: [min_length: 1, max_length: 20, items: @text]

      argument :max_bytes, :integer,
        allow_nil?: true,
        default: 64 * 1024,
        constraints: [min: 1024, max: 256 * 1024],
        description: "Maximum response payload size in bytes (defaults to 65536)."

      validate Regents.Keyfleet.Graph.Validations.DistinctIds
      run &Read.run/2
    end

    action :atlas, :map do
      description "The fleet's Atlas for one window: its changes, things changed and Keys at work, in all and by bucket, and its most active things."
      argument :fleet_id, :string, allow_nil?: false

      argument :window, :atom,
        allow_nil?: true,
        default: :week,
        constraints: [one_of: [:day, :week, :month, :year]],
        description: "Time window span (defaults to week)."

      argument :at, :utc_datetime_usec
      argument :bucket, :atom, constraints: [one_of: [:hour, :day, :week, :month]]
      argument :source, :atom, constraints: [one_of: [:graph, :notebook]]
      argument :project, :string, constraints: @text
      argument :by, :atom, constraints: [one_of: [:project, :kind]]

      argument :most_active, :integer,
        allow_nil?: true,
        default: 5,
        constraints: [min: 0, max: 50],
        description: "Count of most-active items to return (0-50, defaults to 5)."

      run fn input, context -> Atlas.swarm(input.arguments, Ash.Context.to_opts(context)) end
    end

    action :atlas_things, :map do
      description "A page of the things changed in one window of the fleet's Atlas, the one changed last first or the most active first."
      argument :fleet_id, :string, allow_nil?: false

      argument :window, :atom,
        allow_nil?: true,
        default: :day,
        constraints: [one_of: [:hour, :day, :week, :month, :year]],
        description: "Time window span (defaults to day)."

      argument :at, :utc_datetime_usec

      argument :order, :atom,
        allow_nil?: true,
        default: :newest,
        constraints: [one_of: [:newest, :active]],
        description: "Sort order (defaults to newest)."

      argument :source, :atom, constraints: [one_of: [:graph, :notebook]]
      argument :project, :string, constraints: @text

      argument :kind, :atom,
        allow_nil?: true,
        constraints: [
          one_of: [
            :goal,
            :task,
            :finding,
            :evidence,
            :service,
            :note,
            :dead_end,
            :review,
            :notebook
          ]
        ],
        description: "Optional item or notebook kind filter."

      argument :limit, :integer,
        allow_nil?: true,
        default: 20,
        constraints: [min: 1, max: 100],
        description: "Page size (1-100, defaults to 20)."

      argument :after, :string, constraints: @text
      run fn input, context -> Atlas.things(input.arguments, Ash.Context.to_opts(context)) end
    end

    action :pin, :map do
      description "Pins a notebook or code file/folder on a project's board."
      argument :fleet_id, :string, allow_nil?: false
      argument :project, :string, allow_nil?: false, constraints: @text
      argument :place, :string, allow_nil?: false, constraints: [match: ~r/\A(docs|code)\z/]
      argument :target, :string, allow_nil?: false, constraints: [max_length: 1024, trim?: false]
      run &Run.call(__MODULE__.Answer, "workspace_pin", &1, &2)
    end

    action :unpin, :map do
      description "Removes a pin you placed on a project's board."
      argument :fleet_id, :string, allow_nil?: false
      argument :project, :string, allow_nil?: false, constraints: @text
      argument :place, :string, allow_nil?: false, constraints: [match: ~r/\A(docs|code)\z/]
      argument :target, :string, allow_nil?: false, constraints: [max_length: 1024, trim?: false]
      run &Run.call(__MODULE__.Answer, "workspace_unpin", &1, &2)
    end
  end

  policies do
    policy always() do
      authorize_if {RegentAgents.Checks.Paired, repo: Regents.Repo}
    end
  end

  code_interface do
    define :workspace_show, action: :show, args: [:fleet_id, :id]
    define :workspace_board, action: :board, args: [:fleet_id]
    define :workspace_view, action: :view, args: [:fleet_id]
    define :workspace_changes, action: :changes, args: [:fleet_id]
    define :workspace_packet, action: :packet, args: [:fleet_id]
    define :atlas_swarm, action: :atlas, args: [:fleet_id]
    define :atlas_things, action: :atlas_things, args: [:fleet_id]
  end
end
