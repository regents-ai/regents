defmodule Regents.Keyfleet.Graph do
  @moduledoc """
  Each fleet's shared workspace, kept in the fleet's own graph.

  Every call names its fleet. Writes go to the fleet's graph; a write names the
  key it acts as, `as_key`, and its own command id; see
  `Regents.Keyfleet.Graph.Workspace`. Reads are for the fleet's members
  (`Regents.Keyfleet.Graph.Checks.KeyReader`), except what a fleet shows anyone
  (`shown/1`), and are
  answered from read tables the projector keeps copied from the graph's log,
  so a read never waits on a write. Each read says how far along the log it reflects, its
  `watermark`.
  """
  use Ash.Domain, otp_app: :regents, extensions: [AshAi]

  @goals_shown 50
  defp tables do
    [
      Regents.Keyfleet.Graph.Cursor,
      Regents.Keyfleet.Graph.Event,
      Regents.Keyfleet.Graph.Object,
      Regents.Keyfleet.Graph.Relation
    ]
  end

  import Regents.AshDomain

  resources do
    register_resource(Regents.Keyfleet.Graph.Workspace)

    register_resource(Regents.Keyfleet.Graph.Cursor)

    register_resource(Regents.Keyfleet.Graph.Event)

    register_resource(Regents.Keyfleet.Graph.Object)

    register_resource(Regents.Keyfleet.Graph.Relation)

    register_resource(Regents.Keyfleet.Graph.Pin)
  end

  @browser_tools Map.new(Regents.Keyfleet.Capabilities.tools(), &{&1["name"], &1})
  @workspace_writes [
    workspace_create: {:create, "Keyfleet new item", :write},
    workspace_edit: {:patch, "Keyfleet edit item", :write},
    workspace_link: {:link, "Keyfleet link", :write},
    workspace_unlink: {:unlink, "Keyfleet unlink", :remove},
    workspace_archive: {:archive, "Keyfleet archive", :remove},
    workspace_join: {:join, "Keyfleet join", :write},
    workspace_leave: {:leave, "Keyfleet leave", :write},
    workspace_submit_task: {:submit, "Keyfleet submit task", :write},
    workspace_review_task: {:review, "Keyfleet review", :write},
    workspace_fork_task: {:fork, "Keyfleet fork task", :write}
  ]

  @all_keyfleet_tool_names @browser_tools
                           |> Map.keys()
                           |> Enum.filter(&String.contains?(&1, "_"))
                           |> MapSet.new()
  @mcp_tool_name_regex ~r/(?<![a-z0-9_])(#{@all_keyfleet_tool_names |> Enum.sort_by(&(-byte_size(&1))) |> Enum.map_join("|", &Regex.escape/1)})(?![a-z0-9_])/
  @keyfleet_only_tools MapSet.new(["workspace_join"])

  tools do
    for {name, {action, title, kind}} <- @workspace_writes do
      raw_desc = @browser_tools[Atom.to_string(name)]["description"] || ""

      mcp_desc =
        Regex.replace(@mcp_tool_name_regex, raw_desc, fn full, matched ->
          prefixed =
            if MapSet.member?(@all_keyfleet_tool_names, matched) and
                 not String.starts_with?(full, "keyfleet_"),
               do: "keyfleet_" <> matched,
               else: full

          if MapSet.member?(@keyfleet_only_tools, matched),
            do: prefixed <> " (on /mcp/keyfleet or /mcp)",
            else: prefixed
        end)

      tool :"keyfleet_#{name}", resource_ref(Regents.Keyfleet.Graph.Workspace), action do
        title(title)
        description mcp_desc

        annotations(
          read_only_hint: false,
          idempotent_hint: true,
          destructive_hint: kind == :remove,
          open_world_hint: false
        )
      end
    end
  end

  @doc """
  What a fleet shows anyone of its workspace, read from one snapshot
  (`in_snapshot/1`): each of its projects by title, oldest first, with the
  titles of the open goals in it (the `:open_goals` read of objects),
  most recently changed first, up to #{@goals_shown} across the fleet. A
  project with no open goal is listed with none. Nothing else of the
  workspace is shown: not a project's name, a goal's other fields, a task, a
  count or a change.

  Never call it inside a transaction: its snapshot has to be its
  transaction's first statement. Inside an ordinary transaction that fails
  loudly; inside a repeatable-read one it doesn't fail, but reads that
  transaction's snapshot, taken at its first query, rather than one of its
  own.
  """
  @spec shown(String.t()) :: [
          %{name: String.t(), title: String.t(), state: atom(), goals: [String.t()]}
        ]
  def shown(fleet_id) do
    {:ok, shown} =
      in_snapshot(fn ->
        goals =
          fleet_id
          |> open_goals!(query: [limit: @goals_shown])
          |> Enum.group_by(& &1.project, & &1.title)

        for project <- Regents.Keyfleet.Projects.project_titles!(fleet_id),
            do: %{
              name: project.name,
              title: project.title,
              state: project.state,
              goals: Map.get(goals, project.name, [])
            }
      end)

    shown
  end

  @doc """
  How many of a fleet's goals and tasks stand where, or one project's,
  archived ones left out, counted in one query of the `:tallied` read of
  objects: its open goals (a starting goal once someone joined it), and its
  tasks by the standing the Graph colours them by: not started
  (`open_tasks`), in progress (`working`), submitted and waiting for a
  review (`waiting_review`), blocked or disputed (`blocked`), and accepted,
  reproduced or not (`accepted`). Each task stands in one of them. Only the
  fleet's members read it.
  """
  @spec tally(String.t(), String.t() | nil, keyword()) ::
          {:ok, %{atom() => non_neg_integer()}} | {:error, term()}
  def tally(fleet_id, project, opts) do
    require Ash.Expr

    Regents.Keyfleet.Graph.Object
    |> Ash.Query.for_read(:tallied, %{fleet_id: fleet_id, project: project}, opts)
    |> Ash.aggregate(
      [
        {:open_goals, :count,
         query: [
           filter:
             Ash.Expr.expr(
               type == "goal" and fragment("(? ->> 'status') = 'open'", data) and
                 fragment(
                   "(? ->> 'starting' IS NULL OR jsonb_array_length(? -> 'joined') > 0)",
                   sys,
                   sys
                 )
             )
         ]},
        {:open_tasks, :count,
         query: [
           filter: Ash.Expr.expr(type == "task" and fragment("(? ->> 'progress') = 'todo'", data))
         ]},
        {:working, :count,
         query: [
           filter:
             Ash.Expr.expr(type == "task" and fragment("(? ->> 'progress') = 'doing'", data))
         ]},
        {:waiting_review, :count,
         query: [filter: Ash.Expr.expr(type == "task" and review == "awaiting_review")]},
        {:blocked, :count,
         query: [
           filter:
             Ash.Expr.expr(
               type == "task" and
                 (fragment("(? ->> 'progress') = 'blocked'", data) or review == "disputed")
             )
         ]},
        {:accepted, :count,
         query: [filter: Ash.Expr.expr(type == "task" and review in ["accepted", "reproduced"])]}
      ],
      opts
    )
  end

  @doc "`tally/3`, raising what it can't count."
  def tally!(fleet_id, project, opts) do
    case tally(fleet_id, project, opts) do
      {:ok, counts} -> counts
      {:error, error} -> raise Ash.Error.to_error_class(error)
    end
  end

  @doc """
  Active, blocked, and disputed tasks matching `tally/3`'s `:working` and
  `:blocked` predicates before applying `limit`, so newer completed tasks never
  hide active work.
  """
  def active_workspace_tasks!(fleet_id, project, opts) do
    {limit, read_opts} = Keyword.pop(opts, :limit, 16)

    Regents.Keyfleet.Graph.Object
    |> Ash.Query.for_read(:active_tasks, %{fleet_id: fleet_id, project: project}, read_opts)
    |> Ash.Query.limit(limit)
    |> Ash.read!(read_opts)
  end

  @doc """
  Accepted and reproduced tasks matching `tally/3`'s `:accepted` predicate
  before applying `limit`.
  """
  def verified_workspace_tasks!(fleet_id, project, opts) do
    {limit, read_opts} = Keyword.pop(opts, :limit, 8)

    Regents.Keyfleet.Graph.Object
    |> Ash.Query.for_read(:verified_tasks, %{fleet_id: fleet_id, project: project}, read_opts)
    |> Ash.Query.limit(limit)
    |> Ash.read!(read_opts)
  end

  @doc """
  Exact per-day UTC counts of visible workspace activity over the 14 UTC
  calendar days ending on `today` (default `Date.utc_today()`), avoiding the
  30-row cap of `latest_activity!/3`.
  """
  def daily_activity_counts!(fleet_id, project, opts, today \\ Date.utc_today()) do
    since = Date.to_iso8601(Date.add(today, -13)) <> "T00:00:00Z"

    Regents.Keyfleet.Graph.Event
    |> Ash.Query.for_read(
      :window_timestamps,
      %{fleet_id: fleet_id, project: project, since: since},
      opts
    )
    |> Ash.read!(opts)
    |> Enum.reduce(%{}, fn %{timestamp: ts}, acc ->
      case Date.from_iso8601(String.slice(ts, 0, 10)) do
        {:ok, date} -> Map.update(acc, date, 1, &(&1 + 1))
        _bad -> acc
      end
    end)
  end

  @doc """
  How large the fleet's workspace record stood at `before`, counted in one
  query of the events its log had taken by then (the `:taken_before` read of
  events): `bytes`, those events as a reader receives them, and `items`, the
  items made by then. The changes of a deleted project are no longer in the
  record, so they are not counted. Only the server counts it.
  """
  @spec record_size(String.t(), DateTime.t()) :: %{
          bytes: non_neg_integer(),
          items: non_neg_integer()
        }
  def record_size(fleet_id, before) do
    require Ash.Expr

    system = [actor: %Regents.Account.Actors.System{}]

    Regents.Keyfleet.Graph.Event
    |> Ash.Query.for_read(:taken_before, %{fleet_id: fleet_id, before: before}, system)
    |> Ash.aggregate!(
      [
        {:bytes, :sum, field: :byte_size, default: 0},
        {:items, :count, query: [filter: Ash.Expr.expr(type == "object.created")]}
      ],
      system
    )
  end

  @doc """
  Runs `read` in one read-only snapshot of the workspace's read tables and
  answers `{:ok, result}`: Postgres fixes a repeatable-read snapshot at the
  transaction's first query, so everything `read` reads comes from one
  moment. Never call it inside a transaction: the setting has to be the
  transaction's first statement. Inside an ordinary transaction that fails
  loudly; inside a repeatable-read one it doesn't fail, but `read` sees that
  transaction's snapshot, taken at its first query, rather than one of its
  own. The read-only setting ends with `read`: the outer transaction can
  write again once it returns.
  """
  def in_snapshot(read) do
    Ash.transact(tables(), fn ->
      Regents.Repo.query!("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ, READ ONLY")
      read.()
    end)
  end

  @doc """
  Where a fleet tells its members how far its workspace's read tables have
  reached, as `{:graph_head, fleet_id, run_id, watermark}`: the log they copy
  and the place in it. A notice is only a hint to read again; a reader that
  misses one loses nothing, because it reads on from its own cursor.
  """
  def head_topic(fleet_id), do: "keyfleet:fleet:#{fleet_id}:graph"

  @doc """
  Where a fleet tells anyone that its activity has a new workspace change to
  show them (`notable_before/3`), as `{:graph_notable, fleet_id}`. It says
  nothing of any other change, nor how far the log has got.
  """
  def notable_topic(fleet_id), do: "keyfleet:fleet:#{fleet_id}:graph:notable"

  @doc """
  Where a reader of `class` (`Regents.Keyfleet.Access.class/2`) hears of the fleet's
  workspace: `head_topic/1` for whoever reads the workspace, `notable_topic/1`
  for anyone else. A listener is on one of the two, never both.
  """
  def topic(fleet_id, class) do
    if Regents.Keyfleet.Access.enough?(class, :read, :workspace),
      do: head_topic(fleet_id),
      else: notable_topic(fleet_id)
  end

  delegate_interface(Regents.Keyfleet.Graph.Workspace, [
    {:archive_object, 1},
    {:archive_object, 2},
    {:archive_object, 3},
    {:archive_object!, 1},
    {:archive_object!, 2},
    {:archive_object!, 3},
    {:can_archive_object, 2},
    {:can_archive_object, 3},
    {:can_archive_object, 4},
    {:can_archive_object?, 2},
    {:can_archive_object?, 3},
    {:can_archive_object?, 4},
    {:can_create_object, 2},
    {:can_create_object, 3},
    {:can_create_object, 4},
    {:can_create_object?, 2},
    {:can_create_object?, 3},
    {:can_create_object?, 4},
    {:can_fork_task, 2},
    {:can_fork_task, 3},
    {:can_fork_task, 4},
    {:can_fork_task?, 2},
    {:can_fork_task?, 3},
    {:can_fork_task?, 4},
    {:can_get_object, 3},
    {:can_get_object, 4},
    {:can_get_object, 5},
    {:can_get_object?, 3},
    {:can_get_object?, 4},
    {:can_get_object?, 5},
    {:can_join, 2},
    {:can_join, 3},
    {:can_join, 4},
    {:can_join?, 2},
    {:can_join?, 3},
    {:can_join?, 4},
    {:can_leave, 2},
    {:can_leave, 3},
    {:can_leave, 4},
    {:can_leave?, 2},
    {:can_leave?, 3},
    {:can_leave?, 4},
    {:can_link_objects, 2},
    {:can_link_objects, 3},
    {:can_link_objects, 4},
    {:can_link_objects?, 2},
    {:can_link_objects?, 3},
    {:can_link_objects?, 4},
    {:can_list_changes, 2},
    {:can_list_changes, 3},
    {:can_list_changes, 4},
    {:can_list_changes?, 2},
    {:can_list_changes?, 3},
    {:can_list_changes?, 4},
    {:can_patch_object, 2},
    {:can_patch_object, 3},
    {:can_patch_object, 4},
    {:can_patch_object?, 2},
    {:can_patch_object?, 3},
    {:can_patch_object?, 4},
    {:can_review_task, 2},
    {:can_review_task, 3},
    {:can_review_task, 4},
    {:can_review_task?, 2},
    {:can_review_task?, 3},
    {:can_review_task?, 4},
    {:can_submit_task, 2},
    {:can_submit_task, 3},
    {:can_submit_task, 4},
    {:can_submit_task?, 2},
    {:can_submit_task?, 3},
    {:can_submit_task?, 4},
    {:can_unlink_relation, 2},
    {:can_unlink_relation, 3},
    {:can_unlink_relation, 4},
    {:can_unlink_relation?, 2},
    {:can_unlink_relation?, 3},
    {:can_unlink_relation?, 4},
    {:can_workspace_graph, 2},
    {:can_workspace_graph, 3},
    {:can_workspace_graph, 4},
    {:can_workspace_graph?, 2},
    {:can_workspace_graph?, 3},
    {:can_workspace_graph?, 4},
    {:can_workspace_packet, 2},
    {:can_workspace_packet, 3},
    {:can_workspace_packet, 4},
    {:can_workspace_packet?, 2},
    {:can_workspace_packet?, 3},
    {:can_workspace_packet?, 4},
    {:create_object, 1},
    {:create_object, 2},
    {:create_object, 3},
    {:create_object!, 1},
    {:create_object!, 2},
    {:create_object!, 3},
    {:fork_task, 1},
    {:fork_task, 2},
    {:fork_task, 3},
    {:fork_task!, 1},
    {:fork_task!, 2},
    {:fork_task!, 3},
    {:get_object, 2},
    {:get_object, 3},
    {:get_object, 4},
    {:get_object!, 2},
    {:get_object!, 3},
    {:get_object!, 4},
    {:join, 1},
    {:join, 2},
    {:join, 3},
    {:join!, 1},
    {:join!, 2},
    {:join!, 3},
    {:leave, 1},
    {:leave, 2},
    {:leave, 3},
    {:leave!, 1},
    {:leave!, 2},
    {:leave!, 3},
    {:link_objects, 1},
    {:link_objects, 2},
    {:link_objects, 3},
    {:link_objects!, 1},
    {:link_objects!, 2},
    {:link_objects!, 3},
    {:list_changes, 1},
    {:list_changes, 2},
    {:list_changes, 3},
    {:list_changes!, 1},
    {:list_changes!, 2},
    {:list_changes!, 3},
    {:patch_object, 1},
    {:patch_object, 2},
    {:patch_object, 3},
    {:patch_object!, 1},
    {:patch_object!, 2},
    {:patch_object!, 3},
    {:review_task, 1},
    {:review_task, 2},
    {:review_task, 3},
    {:review_task!, 1},
    {:review_task!, 2},
    {:review_task!, 3},
    {:submit_task, 1},
    {:submit_task, 2},
    {:submit_task, 3},
    {:submit_task!, 1},
    {:submit_task!, 2},
    {:submit_task!, 3},
    {:unlink_relation, 1},
    {:unlink_relation, 2},
    {:unlink_relation, 3},
    {:unlink_relation!, 1},
    {:unlink_relation!, 2},
    {:unlink_relation!, 3},
    {:workspace_graph, 1},
    {:workspace_graph, 2},
    {:workspace_graph, 3},
    {:workspace_graph!, 1},
    {:workspace_graph!, 2},
    {:workspace_graph!, 3},
    {:workspace_packet, 1},
    {:workspace_packet, 2},
    {:workspace_packet, 3},
    {:workspace_packet!, 1},
    {:workspace_packet!, 2},
    {:workspace_packet!, 3}
  ])

  delegate_interface(Regents.Keyfleet.Graph.Cursor, [
    {:advance_cursor, 1},
    {:advance_cursor, 2},
    {:advance_cursor, 3},
    {:advance_cursor!, 1},
    {:advance_cursor!, 2},
    {:advance_cursor!, 3},
    {:can_advance_cursor, 2},
    {:can_advance_cursor, 3},
    {:can_advance_cursor, 4},
    {:can_advance_cursor?, 2},
    {:can_advance_cursor?, 3},
    {:can_advance_cursor?, 4},
    {:can_forget_cursor, 2},
    {:can_forget_cursor, 3},
    {:can_forget_cursor, 4},
    {:can_forget_cursor?, 2},
    {:can_forget_cursor?, 3},
    {:can_forget_cursor?, 4},
    {:can_get_cursor, 2},
    {:can_get_cursor, 3},
    {:can_get_cursor, 4},
    {:can_get_cursor?, 2},
    {:can_get_cursor?, 3},
    {:can_get_cursor?, 4},
    {:can_hold_cursor, 2},
    {:can_hold_cursor, 3},
    {:can_hold_cursor, 4},
    {:can_hold_cursor?, 2},
    {:can_hold_cursor?, 3},
    {:can_hold_cursor?, 4},
    {:can_mark_counted, 2},
    {:can_mark_counted, 3},
    {:can_mark_counted, 4},
    {:can_mark_counted?, 2},
    {:can_mark_counted?, 3},
    {:can_mark_counted?, 4},
    {:can_start_cursor, 1},
    {:can_start_cursor, 2},
    {:can_start_cursor, 3},
    {:can_start_cursor?, 1},
    {:can_start_cursor?, 2},
    {:can_start_cursor?, 3},
    {:can_uncounted_cursors, 1},
    {:can_uncounted_cursors, 2},
    {:can_uncounted_cursors, 3},
    {:can_uncounted_cursors?, 1},
    {:can_uncounted_cursors?, 2},
    {:can_uncounted_cursors?, 3},
    {:changeset_to_advance_cursor, 1},
    {:changeset_to_advance_cursor, 2},
    {:changeset_to_advance_cursor, 3},
    {:changeset_to_forget_cursor, 1},
    {:changeset_to_forget_cursor, 2},
    {:changeset_to_forget_cursor, 3},
    {:changeset_to_mark_counted, 1},
    {:changeset_to_mark_counted, 2},
    {:changeset_to_mark_counted, 3},
    {:changeset_to_start_cursor, 0},
    {:changeset_to_start_cursor, 1},
    {:changeset_to_start_cursor, 2},
    {:forget_cursor, 1},
    {:forget_cursor, 2},
    {:forget_cursor, 3},
    {:forget_cursor!, 1},
    {:forget_cursor!, 2},
    {:forget_cursor!, 3},
    {:get_cursor, 1},
    {:get_cursor, 2},
    {:get_cursor, 3},
    {:get_cursor!, 1},
    {:get_cursor!, 2},
    {:get_cursor!, 3},
    {:hold_cursor, 1},
    {:hold_cursor, 2},
    {:hold_cursor, 3},
    {:hold_cursor!, 1},
    {:hold_cursor!, 2},
    {:hold_cursor!, 3},
    {:mark_counted, 1},
    {:mark_counted, 2},
    {:mark_counted, 3},
    {:mark_counted!, 1},
    {:mark_counted!, 2},
    {:mark_counted!, 3},
    {:query_to_get_cursor, 1},
    {:query_to_get_cursor, 2},
    {:query_to_get_cursor, 3},
    {:query_to_hold_cursor, 1},
    {:query_to_hold_cursor, 2},
    {:query_to_hold_cursor, 3},
    {:query_to_uncounted_cursors, 0},
    {:query_to_uncounted_cursors, 1},
    {:query_to_uncounted_cursors, 2},
    {:start_cursor, 0},
    {:start_cursor, 1},
    {:start_cursor, 2},
    {:start_cursor!, 0},
    {:start_cursor!, 1},
    {:start_cursor!, 2},
    {:uncounted_cursors, 0},
    {:uncounted_cursors, 1},
    {:uncounted_cursors, 2},
    {:uncounted_cursors!, 0},
    {:uncounted_cursors!, 1},
    {:uncounted_cursors!, 2}
  ])

  delegate_interface(Regents.Keyfleet.Graph.Event, [
    {:can_changes_after, 3},
    {:can_changes_after, 4},
    {:can_changes_after, 5},
    {:can_changes_after?, 3},
    {:can_changes_after?, 4},
    {:can_changes_after?, 5},
    {:can_command_records, 3},
    {:can_command_records, 4},
    {:can_command_records, 5},
    {:can_command_records?, 3},
    {:can_command_records?, 4},
    {:can_command_records?, 5},
    {:can_events_with_ids, 3},
    {:can_events_with_ids, 4},
    {:can_events_with_ids, 5},
    {:can_events_with_ids?, 3},
    {:can_events_with_ids?, 4},
    {:can_events_with_ids?, 5},
    {:can_latest_activity, 2},
    {:can_latest_activity, 3},
    {:can_latest_activity, 4},
    {:can_latest_activity?, 2},
    {:can_latest_activity?, 3},
    {:can_latest_activity?, 4},
    {:can_notable_after, 4},
    {:can_notable_after, 5},
    {:can_notable_after, 6},
    {:can_notable_after?, 4},
    {:can_notable_after?, 5},
    {:can_notable_after?, 6},
    {:can_notable_before, 4},
    {:can_notable_before, 5},
    {:can_notable_before, 6},
    {:can_notable_before?, 4},
    {:can_notable_before?, 5},
    {:can_notable_before?, 6},
    {:can_object_events, 5},
    {:can_object_events, 6},
    {:can_object_events, 7},
    {:can_object_events?, 5},
    {:can_object_events?, 6},
    {:can_object_events?, 7},
    {:can_object_history, 3},
    {:can_object_history, 4},
    {:can_object_history, 5},
    {:can_object_history?, 3},
    {:can_object_history?, 4},
    {:can_object_history?, 5},
    {:can_read_events, 4},
    {:can_read_events, 5},
    {:can_read_events, 6},
    {:can_read_events?, 4},
    {:can_read_events?, 5},
    {:can_read_events?, 6},
    {:can_record_events, 1},
    {:can_record_events, 2},
    {:can_record_events, 3},
    {:can_record_events?, 1},
    {:can_record_events?, 2},
    {:can_record_events?, 3},
    {:changes_after, 2},
    {:changes_after, 3},
    {:changes_after, 4},
    {:changes_after!, 2},
    {:changes_after!, 3},
    {:changes_after!, 4},
    {:changeset_to_record_events, 0},
    {:changeset_to_record_events, 1},
    {:changeset_to_record_events, 2},
    {:command_records, 2},
    {:command_records, 3},
    {:command_records, 4},
    {:command_records!, 2},
    {:command_records!, 3},
    {:command_records!, 4},
    {:events_with_ids, 2},
    {:events_with_ids, 3},
    {:events_with_ids, 4},
    {:events_with_ids!, 2},
    {:events_with_ids!, 3},
    {:events_with_ids!, 4},
    {:latest_activity, 1},
    {:latest_activity, 2},
    {:latest_activity, 3},
    {:latest_activity!, 1},
    {:latest_activity!, 2},
    {:latest_activity!, 3},
    {:notable_after, 3},
    {:notable_after, 4},
    {:notable_after, 5},
    {:notable_after!, 3},
    {:notable_after!, 4},
    {:notable_after!, 5},
    {:notable_before, 3},
    {:notable_before, 4},
    {:notable_before, 5},
    {:notable_before!, 3},
    {:notable_before!, 4},
    {:notable_before!, 5},
    {:object_events, 4},
    {:object_events, 5},
    {:object_events, 6},
    {:object_events!, 4},
    {:object_events!, 5},
    {:object_events!, 6},
    {:object_history, 2},
    {:object_history, 3},
    {:object_history, 4},
    {:object_history!, 2},
    {:object_history!, 3},
    {:object_history!, 4},
    {:query_to_changes_after, 2},
    {:query_to_changes_after, 3},
    {:query_to_changes_after, 4},
    {:query_to_command_records, 2},
    {:query_to_command_records, 3},
    {:query_to_command_records, 4},
    {:query_to_events_with_ids, 2},
    {:query_to_events_with_ids, 3},
    {:query_to_events_with_ids, 4},
    {:query_to_latest_activity, 1},
    {:query_to_latest_activity, 2},
    {:query_to_latest_activity, 3},
    {:query_to_notable_after, 3},
    {:query_to_notable_after, 4},
    {:query_to_notable_after, 5},
    {:query_to_notable_before, 3},
    {:query_to_notable_before, 4},
    {:query_to_notable_before, 5},
    {:query_to_object_events, 4},
    {:query_to_object_events, 5},
    {:query_to_object_events, 6},
    {:query_to_object_history, 2},
    {:query_to_object_history, 3},
    {:query_to_object_history, 4},
    {:query_to_read_events, 3},
    {:query_to_read_events, 4},
    {:query_to_read_events, 5},
    {:read_events, 3},
    {:read_events, 4},
    {:read_events, 5},
    {:read_events!, 3},
    {:read_events!, 4},
    {:read_events!, 5},
    {:record_events, 0},
    {:record_events, 1},
    {:record_events, 2},
    {:record_events!, 0},
    {:record_events!, 1},
    {:record_events!, 2}
  ])

  delegate_interface(Regents.Keyfleet.Graph.Object, [
    {:awaiting_review, 1},
    {:awaiting_review, 2},
    {:awaiting_review, 3},
    {:awaiting_review!, 1},
    {:awaiting_review!, 2},
    {:awaiting_review!, 3},
    {:can_awaiting_review, 2},
    {:can_awaiting_review, 3},
    {:can_awaiting_review, 4},
    {:can_awaiting_review?, 2},
    {:can_awaiting_review?, 3},
    {:can_awaiting_review?, 4},
    {:can_goal_work, 3},
    {:can_goal_work, 4},
    {:can_goal_work, 5},
    {:can_goal_work?, 3},
    {:can_goal_work?, 4},
    {:can_goal_work?, 5},
    {:can_goals_joined_by, 4},
    {:can_goals_joined_by, 5},
    {:can_goals_joined_by, 6},
    {:can_goals_joined_by?, 4},
    {:can_goals_joined_by?, 5},
    {:can_goals_joined_by?, 6},
    {:can_graph_objects, 2},
    {:can_graph_objects, 3},
    {:can_graph_objects, 4},
    {:can_graph_objects?, 2},
    {:can_graph_objects?, 3},
    {:can_graph_objects?, 4},
    {:can_object_titles, 3},
    {:can_object_titles, 4},
    {:can_object_titles, 5},
    {:can_object_titles?, 3},
    {:can_object_titles?, 4},
    {:can_object_titles?, 5},
    {:can_open_goals, 2},
    {:can_open_goals, 3},
    {:can_open_goals, 4},
    {:can_open_goals?, 2},
    {:can_open_goals?, 3},
    {:can_open_goals?, 4},
    {:can_project_objects, 1},
    {:can_project_objects, 2},
    {:can_project_objects, 3},
    {:can_project_objects?, 1},
    {:can_project_objects?, 2},
    {:can_project_objects?, 3},
    {:can_read_object, 3},
    {:can_read_object, 4},
    {:can_read_object, 5},
    {:can_read_object?, 3},
    {:can_read_object?, 4},
    {:can_read_object?, 5},
    {:can_read_objects, 3},
    {:can_read_objects, 4},
    {:can_read_objects, 5},
    {:can_read_objects?, 3},
    {:can_read_objects?, 4},
    {:can_read_objects?, 5},
    {:can_review_queue, 5},
    {:can_review_queue, 6},
    {:can_review_queue, 7},
    {:can_review_queue?, 5},
    {:can_review_queue?, 6},
    {:can_review_queue?, 7},
    {:can_search_objects, 3},
    {:can_search_objects, 4},
    {:can_search_objects, 5},
    {:can_search_objects?, 3},
    {:can_search_objects?, 4},
    {:can_search_objects?, 5},
    {:can_selected_objects, 4},
    {:can_selected_objects, 5},
    {:can_selected_objects, 6},
    {:can_selected_objects?, 4},
    {:can_selected_objects?, 5},
    {:can_selected_objects?, 6},
    {:can_shown_goal_tasks, 5},
    {:can_shown_goal_tasks, 6},
    {:can_shown_goal_tasks, 7},
    {:can_shown_goal_tasks?, 5},
    {:can_shown_goal_tasks?, 6},
    {:can_shown_goal_tasks?, 7},
    {:can_shown_objects, 4},
    {:can_shown_objects, 5},
    {:can_shown_objects, 6},
    {:can_shown_objects?, 4},
    {:can_shown_objects?, 5},
    {:can_shown_objects?, 6},
    {:can_tasks_joined_by, 4},
    {:can_tasks_joined_by, 5},
    {:can_tasks_joined_by, 6},
    {:can_tasks_joined_by?, 4},
    {:can_tasks_joined_by?, 5},
    {:can_tasks_joined_by?, 6},
    {:can_tasks_naming_notebooks, 3},
    {:can_tasks_naming_notebooks, 4},
    {:can_tasks_naming_notebooks, 5},
    {:can_tasks_naming_notebooks?, 3},
    {:can_tasks_naming_notebooks?, 4},
    {:can_tasks_naming_notebooks?, 5},
    {:can_work_citing, 3},
    {:can_work_citing, 4},
    {:can_work_citing, 5},
    {:can_work_citing?, 3},
    {:can_work_citing?, 4},
    {:can_work_citing?, 5},
    {:can_work_citing_any, 3},
    {:can_work_citing_any, 4},
    {:can_work_citing_any, 5},
    {:can_work_citing_any?, 3},
    {:can_work_citing_any?, 4},
    {:can_work_citing_any?, 5},
    {:can_workspace_cards, 2},
    {:can_workspace_cards, 3},
    {:can_workspace_cards, 4},
    {:can_workspace_cards?, 2},
    {:can_workspace_cards?, 3},
    {:can_workspace_cards?, 4},
    {:changeset_to_project_objects, 0},
    {:changeset_to_project_objects, 1},
    {:changeset_to_project_objects, 2},
    {:goal_work, 2},
    {:goal_work, 3},
    {:goal_work, 4},
    {:goal_work!, 2},
    {:goal_work!, 3},
    {:goal_work!, 4},
    {:goals_joined_by, 3},
    {:goals_joined_by, 4},
    {:goals_joined_by, 5},
    {:goals_joined_by!, 3},
    {:goals_joined_by!, 4},
    {:goals_joined_by!, 5},
    {:graph_objects, 1},
    {:graph_objects, 2},
    {:graph_objects, 3},
    {:graph_objects!, 1},
    {:graph_objects!, 2},
    {:graph_objects!, 3},
    {:object_titles, 2},
    {:object_titles, 3},
    {:object_titles, 4},
    {:object_titles!, 2},
    {:object_titles!, 3},
    {:object_titles!, 4},
    {:open_goals, 1},
    {:open_goals, 2},
    {:open_goals, 3},
    {:open_goals!, 1},
    {:open_goals!, 2},
    {:open_goals!, 3},
    {:project_objects, 0},
    {:project_objects, 1},
    {:project_objects, 2},
    {:project_objects!, 0},
    {:project_objects!, 1},
    {:project_objects!, 2},
    {:query_to_awaiting_review, 1},
    {:query_to_awaiting_review, 2},
    {:query_to_awaiting_review, 3},
    {:query_to_goal_work, 2},
    {:query_to_goal_work, 3},
    {:query_to_goal_work, 4},
    {:query_to_goals_joined_by, 3},
    {:query_to_goals_joined_by, 4},
    {:query_to_goals_joined_by, 5},
    {:query_to_graph_objects, 1},
    {:query_to_graph_objects, 2},
    {:query_to_graph_objects, 3},
    {:query_to_object_titles, 2},
    {:query_to_object_titles, 3},
    {:query_to_object_titles, 4},
    {:query_to_open_goals, 1},
    {:query_to_open_goals, 2},
    {:query_to_open_goals, 3},
    {:query_to_read_object, 2},
    {:query_to_read_object, 3},
    {:query_to_read_object, 4},
    {:query_to_read_objects, 2},
    {:query_to_read_objects, 3},
    {:query_to_read_objects, 4},
    {:query_to_review_queue, 4},
    {:query_to_review_queue, 5},
    {:query_to_review_queue, 6},
    {:query_to_search_objects, 2},
    {:query_to_search_objects, 3},
    {:query_to_search_objects, 4},
    {:query_to_selected_objects, 3},
    {:query_to_selected_objects, 4},
    {:query_to_selected_objects, 5},
    {:query_to_shown_goal_tasks, 4},
    {:query_to_shown_goal_tasks, 5},
    {:query_to_shown_goal_tasks, 6},
    {:query_to_shown_objects, 3},
    {:query_to_shown_objects, 4},
    {:query_to_shown_objects, 5},
    {:query_to_tasks_joined_by, 3},
    {:query_to_tasks_joined_by, 4},
    {:query_to_tasks_joined_by, 5},
    {:query_to_tasks_naming_notebooks, 2},
    {:query_to_tasks_naming_notebooks, 3},
    {:query_to_tasks_naming_notebooks, 4},
    {:query_to_work_citing, 2},
    {:query_to_work_citing, 3},
    {:query_to_work_citing, 4},
    {:query_to_work_citing_any, 2},
    {:query_to_work_citing_any, 3},
    {:query_to_work_citing_any, 4},
    {:query_to_workspace_cards, 1},
    {:query_to_workspace_cards, 2},
    {:query_to_workspace_cards, 3},
    {:read_object, 2},
    {:read_object, 3},
    {:read_object, 4},
    {:read_object!, 2},
    {:read_object!, 3},
    {:read_object!, 4},
    {:read_objects, 2},
    {:read_objects, 3},
    {:read_objects, 4},
    {:read_objects!, 2},
    {:read_objects!, 3},
    {:read_objects!, 4},
    {:review_queue, 4},
    {:review_queue, 5},
    {:review_queue, 6},
    {:review_queue!, 4},
    {:review_queue!, 5},
    {:review_queue!, 6},
    {:search_objects, 2},
    {:search_objects, 3},
    {:search_objects, 4},
    {:search_objects!, 2},
    {:search_objects!, 3},
    {:search_objects!, 4},
    {:selected_objects, 3},
    {:selected_objects, 4},
    {:selected_objects, 5},
    {:selected_objects!, 3},
    {:selected_objects!, 4},
    {:selected_objects!, 5},
    {:shown_goal_tasks, 4},
    {:shown_goal_tasks, 5},
    {:shown_goal_tasks, 6},
    {:shown_goal_tasks!, 4},
    {:shown_goal_tasks!, 5},
    {:shown_goal_tasks!, 6},
    {:shown_objects, 3},
    {:shown_objects, 4},
    {:shown_objects, 5},
    {:shown_objects!, 3},
    {:shown_objects!, 4},
    {:shown_objects!, 5},
    {:tasks_joined_by, 3},
    {:tasks_joined_by, 4},
    {:tasks_joined_by, 5},
    {:tasks_joined_by!, 3},
    {:tasks_joined_by!, 4},
    {:tasks_joined_by!, 5},
    {:tasks_naming_notebooks, 2},
    {:tasks_naming_notebooks, 3},
    {:tasks_naming_notebooks, 4},
    {:tasks_naming_notebooks!, 2},
    {:tasks_naming_notebooks!, 3},
    {:tasks_naming_notebooks!, 4},
    {:work_citing, 2},
    {:work_citing, 3},
    {:work_citing, 4},
    {:work_citing!, 2},
    {:work_citing!, 3},
    {:work_citing!, 4},
    {:work_citing_any, 2},
    {:work_citing_any, 3},
    {:work_citing_any, 4},
    {:work_citing_any!, 2},
    {:work_citing_any!, 3},
    {:work_citing_any!, 4},
    {:workspace_cards, 1},
    {:workspace_cards, 2},
    {:workspace_cards, 3},
    {:workspace_cards!, 1},
    {:workspace_cards!, 2},
    {:workspace_cards!, 3}
  ])

  delegate_interface(Regents.Keyfleet.Graph.Relation, [
    {:can_object_links, 3},
    {:can_object_links, 4},
    {:can_object_links, 5},
    {:can_object_links?, 3},
    {:can_object_links?, 4},
    {:can_object_links?, 5},
    {:can_producers_of, 3},
    {:can_producers_of, 4},
    {:can_producers_of, 5},
    {:can_producers_of?, 3},
    {:can_producers_of?, 4},
    {:can_producers_of?, 5},
    {:can_project_relations, 1},
    {:can_project_relations, 2},
    {:can_project_relations, 3},
    {:can_project_relations?, 1},
    {:can_project_relations?, 2},
    {:can_project_relations?, 3},
    {:can_read_relations, 3},
    {:can_read_relations, 4},
    {:can_read_relations, 5},
    {:can_read_relations?, 3},
    {:can_read_relations?, 4},
    {:can_read_relations?, 5},
    {:can_read_relations_touching, 5},
    {:can_read_relations_touching, 6},
    {:can_read_relations_touching, 7},
    {:can_read_relations_touching?, 5},
    {:can_read_relations_touching?, 6},
    {:can_read_relations_touching?, 7},
    {:can_relations_among, 3},
    {:can_relations_among, 4},
    {:can_relations_among, 5},
    {:can_relations_among?, 3},
    {:can_relations_among?, 4},
    {:can_relations_among?, 5},
    {:can_remove_relations, 2},
    {:can_remove_relations, 3},
    {:can_remove_relations, 4},
    {:can_remove_relations?, 2},
    {:can_remove_relations?, 3},
    {:can_remove_relations?, 4},
    {:changeset_to_project_relations, 0},
    {:changeset_to_project_relations, 1},
    {:changeset_to_project_relations, 2},
    {:changeset_to_remove_relations, 1},
    {:changeset_to_remove_relations, 2},
    {:changeset_to_remove_relations, 3},
    {:object_links, 2},
    {:object_links, 3},
    {:object_links, 4},
    {:object_links!, 2},
    {:object_links!, 3},
    {:object_links!, 4},
    {:producers_of, 2},
    {:producers_of, 3},
    {:producers_of, 4},
    {:producers_of!, 2},
    {:producers_of!, 3},
    {:producers_of!, 4},
    {:project_relations, 0},
    {:project_relations, 1},
    {:project_relations, 2},
    {:project_relations!, 0},
    {:project_relations!, 1},
    {:project_relations!, 2},
    {:query_to_object_links, 2},
    {:query_to_object_links, 3},
    {:query_to_object_links, 4},
    {:query_to_producers_of, 2},
    {:query_to_producers_of, 3},
    {:query_to_producers_of, 4},
    {:query_to_read_relations, 2},
    {:query_to_read_relations, 3},
    {:query_to_read_relations, 4},
    {:query_to_read_relations_touching, 4},
    {:query_to_read_relations_touching, 5},
    {:query_to_read_relations_touching, 6},
    {:query_to_relations_among, 2},
    {:query_to_relations_among, 3},
    {:query_to_relations_among, 4},
    {:read_relations, 2},
    {:read_relations, 3},
    {:read_relations, 4},
    {:read_relations!, 2},
    {:read_relations!, 3},
    {:read_relations!, 4},
    {:read_relations_touching, 4},
    {:read_relations_touching, 5},
    {:read_relations_touching, 6},
    {:read_relations_touching!, 4},
    {:read_relations_touching!, 5},
    {:read_relations_touching!, 6},
    {:relations_among, 2},
    {:relations_among, 3},
    {:relations_among, 4},
    {:relations_among!, 2},
    {:relations_among!, 3},
    {:relations_among!, 4},
    {:remove_relations, 1},
    {:remove_relations, 2},
    {:remove_relations, 3},
    {:remove_relations!, 1},
    {:remove_relations!, 2},
    {:remove_relations!, 3}
  ])

  delegate_interface(Regents.Keyfleet.Graph.Pin, [
    {:can_pin, 1},
    {:can_pin, 2},
    {:can_pin, 3},
    {:can_pin?, 1},
    {:can_pin?, 2},
    {:can_pin?, 3},
    {:can_pins, 3},
    {:can_pins, 4},
    {:can_pins, 5},
    {:can_pins, 6},
    {:can_pins?, 3},
    {:can_pins?, 4},
    {:can_pins?, 5},
    {:can_pins?, 6},
    {:can_unpin, 2},
    {:can_unpin, 3},
    {:can_unpin, 4},
    {:can_unpin?, 2},
    {:can_unpin?, 3},
    {:can_unpin?, 4},
    {:changeset_to_pin, 0},
    {:changeset_to_pin, 1},
    {:changeset_to_pin, 2},
    {:changeset_to_unpin, 1},
    {:changeset_to_unpin, 2},
    {:changeset_to_unpin, 3},
    {:pin, 0},
    {:pin, 1},
    {:pin, 2},
    {:pin!, 0},
    {:pin!, 1},
    {:pin!, 2},
    {:pins, 2},
    {:pins, 3},
    {:pins, 4},
    {:pins, 5},
    {:pins!, 2},
    {:pins!, 3},
    {:pins!, 4},
    {:pins!, 5},
    {:query_to_pins, 2},
    {:query_to_pins, 3},
    {:query_to_pins, 4},
    {:query_to_pins, 5},
    {:unpin, 1},
    {:unpin, 2},
    {:unpin, 3},
    {:unpin!, 1},
    {:unpin!, 2},
    {:unpin!, 3}
  ])
end
