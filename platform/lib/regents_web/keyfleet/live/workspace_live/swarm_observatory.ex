defmodule RegentsWeb.Keyfleet.WorkspaceLive.SwarmObservatory do
  @moduledoc """
  Pure functional data-shaping for Keyfleet's Swarm Observatory UI.

  Transforms bounded workspace reads (goals, tasks, findings, evidence,
  dead ends, relations, activity events, and review queue) into:
  - a proportional task verification pipeline (`pipeline`),
  - a 14-day activity sparkline (`sparkline`),
  - goal-centric challenge frontier cards with per-goal progress, pinned
    findings, contributors, and inline drilldown (`goal_frontiers`),
  - a 4-column SVG causal lineage diagram (`lineage`),
  - an active swarm contributor roster (`contributors`), and
  - verified wins + artifact-enriched peer-review queue (`verified_tasks`, `reviews`).

  Performs zero database queries.
  """

  alias RegentsWeb.Keyfleet.WorkspacePage

  @spark_days 14
  @svg_width 960
  @col_x %{goal: 16, task: 256, result: 496, evidence: 736}
  @node_w 208
  @node_h 56
  @node_gap 14
  @header_h 34
  @pad_bottom 18

  @doc """
  Builds the complete observatory view-model from already-loaded board data.
  """
  def build(input) do
    fleet_id = input.fleet_id
    goals = input.goals
    tasks = input.tasks
    findings = input.findings
    evidence = input.evidence
    dead_ends = input.dead_ends
    relations = input.relations
    activity = input.activity
    counts = input.counts
    reviews = input.reviews
    filter = input.filter

    tasks_by_id = Map.new(tasks, &{&1.id, &1})
    findings_by_id = Map.new(findings, &{&1.id, &1})
    evidence_by_id = Map.new(evidence, &{&1.id, &1})
    dead_ends_by_id = Map.new(dead_ends, &{&1.id, &1})

    active_tasks =
      case Map.get(input, :active_tasks) do
        list when is_list(list) ->
          Enum.take(list, 8)

        nil ->
          tasks
          |> Enum.filter(&active_task?/1)
          |> Enum.take(8)
      end

    verified_tasks =
      case Map.get(input, :verified_tasks) do
        list when is_list(list) ->
          Enum.take(list, 6)

        nil ->
          tasks
          |> Enum.filter(&(&1.raw_review in ["reproduced", "accepted"]))
          |> Enum.take(6)
      end

    today = Map.get(input, :today, Date.utc_today())
    activity_source = Map.get(input, :daily_activity) || activity

    goal_frontiers =
      build_goal_frontiers(
        goals,
        tasks_by_id,
        findings_by_id,
        evidence_by_id,
        dead_ends_by_id,
        relations
      )

    %{
      pipeline: build_pipeline(counts),
      sparkline: build_sparkline(activity_source, today),
      goal_frontiers: goal_frontiers,
      lineage: build_lineage(fleet_id, goals, tasks, findings, dead_ends, evidence, relations),
      contributors: build_contributors(tasks, findings, evidence, dead_ends),
      findings: Enum.take(findings, 6),
      evidence: Enum.take(evidence, 6),
      active_tasks: active_tasks,
      verified_tasks: verified_tasks,
      dead_ends: Enum.take(dead_ends, 4),
      reviews: enrich_reviews(reviews, tasks_by_id),
      all_findings_path:
        WorkspacePage.board_path(fleet_id, %{filter | type: "finding", archived?: false}),
      all_evidence_path:
        WorkspacePage.board_path(fleet_id, %{filter | type: "evidence", archived?: false}),
      all_tasks_path:
        WorkspacePage.board_path(fleet_id, %{filter | type: "task", archived?: false}),
      all_dead_ends_path:
        WorkspacePage.board_path(fleet_id, %{filter | type: "dead_end", archived?: false})
    }
  end

  @doc """
  Builds a proportional horizontal task verification pipeline from `Graph.tally!/3` counts.
  """
  def build_pipeline(counts) when is_map(counts) do
    accepted = Map.get(counts, :accepted, 0)
    waiting = Map.get(counts, :waiting_review, 0)
    working = Map.get(counts, :working, 0)
    open = Map.get(counts, :open_tasks, 0)
    blocked = Map.get(counts, :blocked, 0)
    total = accepted + waiting + working + open + blocked

    segments =
      [
        %{key: :accepted, label: "Verified", tone: "done", count: accepted},
        %{key: :waiting_review, label: "Awaiting review", tone: "waiting", count: waiting},
        %{key: :working, label: "In progress", tone: "doing", count: working},
        %{key: :open_tasks, label: "Open", tone: "open", count: open},
        %{key: :blocked, label: "Blocked", tone: "held", count: blocked}
      ]
      |> Enum.map(fn seg ->
        pct = if total > 0, do: Float.round(seg.count * 100.0 / total, 1), else: 0.0
        Map.put(seg, :pct, pct)
      end)

    verified_pct = if total > 0, do: round(accepted * 100 / total), else: 0

    %{
      total: total,
      verified_pct: verified_pct,
      open_goals: Map.get(counts, :open_goals, 0),
      segments: segments
    }
  end

  @doc """
  Builds 14 UTC calendar-day activity buckets ending on `today` (default
  `Date.utc_today()`). Accepts either a pre-aggregated `%{Date.t() => count}`
  map (from `Graph.daily_activity_counts!/4`) or a list of activity maps with
  `:at` `DateTime`s. Events outside `[today - 13, today]` are excluded so
  historical-only activity never masquerades as recent 14-day momentum.
  """
  def build_sparkline(source, today \\ Date.utc_today())

  def build_sparkline(counts_by_day, %Date{} = today) when is_map(counts_by_day) do
    days =
      for offset <- (@spark_days - 1)..0//-1 do
        day = Date.add(today, -offset)
        %{date: day, count: Map.get(counts_by_day, day, 0)}
      end

    peak = days |> Enum.map(& &1.count) |> Enum.max(fn -> 0 end)
    total = Enum.sum(Enum.map(days, & &1.count))

    bars =
      days
      |> Enum.with_index()
      |> Enum.map(fn {%{date: day, count: count}, idx} ->
        x = 6 + idx * 19
        h = if peak > 0 and count > 0, do: max(4, round(count * 34 / peak)), else: 2
        y = 42 - h
        %{date: Date.to_iso8601(day), count: count, x: x, y: y, w: 13, h: h}
      end)

    %{
      total: total,
      peak: peak,
      active_days: Enum.count(days, &(&1.count > 0)),
      bars: bars
    }
  end

  def build_sparkline(activity, %Date{} = today) when is_list(activity) do
    counts_by_day =
      activity
      |> Enum.map(&event_date/1)
      |> Enum.reject(&is_nil/1)
      |> Enum.frequencies()

    build_sparkline(counts_by_day, today)
  end

  defp active_task?(task) do
    task.raw_progress in ["doing", "blocked"] or task.raw_review == "disputed"
  end

  defp event_date(%{at: %DateTime{} = dt}), do: DateTime.to_date(dt)
  defp event_date(_other), do: nil

  defp build_goal_frontiers(
         goals,
         tasks_by_id,
         findings_by_id,
         evidence_by_id,
         dead_ends_by_id,
         relations
       ) do
    # Index neighbors for O(1) traversal
    by_target = Enum.group_by(relations, & &1.target)
    by_source = Enum.group_by(relations, & &1.source)

    Enum.map(goals, fn goal ->
      incoming = Map.get(by_target, goal.id, [])
      outgoing = Map.get(by_source, goal.id, [])
      direct_ids = Enum.uniq(Enum.map(incoming, & &1.source) ++ Enum.map(outgoing, & &1.target))

      linked_tasks =
        direct_ids
        |> Enum.map(&tasks_by_id[&1])
        |> Enum.reject(&is_nil/1)

      # Items produced by or linked to the goal's tasks, plus items linked directly to the goal
      task_produced_ids =
        linked_tasks
        |> Enum.flat_map(fn task ->
          (Map.get(by_source, task.id, []) |> Enum.map(& &1.target)) ++
            (Map.get(by_target, task.id, []) |> Enum.map(& &1.source))
        end)

      related_ids = Enum.uniq(direct_ids ++ task_produced_ids)

      linked_findings =
        related_ids
        |> Enum.map(&findings_by_id[&1])
        |> Enum.reject(&is_nil/1)

      linked_evidence =
        related_ids
        |> Enum.map(&evidence_by_id[&1])
        |> Enum.reject(&is_nil/1)

      linked_dead_ends =
        related_ids
        |> Enum.map(&dead_ends_by_id[&1])
        |> Enum.reject(&is_nil/1)

      progress = goal_progress(linked_tasks)

      artifacts =
        (Enum.map(linked_evidence, & &1.source) ++ Enum.map(linked_tasks, & &1.artifact))
        |> Enum.reject(&is_nil/1)
        |> Enum.uniq()
        |> Enum.take(3)

      contributors =
        (Map.get(goal, :joined_members, []) ++
           Enum.flat_map(linked_tasks, fn task ->
             [task.by | Map.get(task, :joined_members, [])]
           end) ++
           Enum.map(linked_findings, & &1.by))
        |> Enum.filter(&match?({:key, _, _}, &1))
        |> Enum.uniq_by(fn {:key, token_id, agent} -> {token_id, agent} end)
        |> Enum.take(5)

      Map.merge(goal, %{
        progress: progress,
        latest_finding: List.first(linked_findings),
        artifacts: artifacts,
        contributors: contributors,
        linked_tasks: Enum.take(linked_tasks, 6),
        linked_findings: Enum.take(linked_findings, 4),
        linked_evidence: Enum.take(linked_evidence, 4),
        linked_dead_ends: Enum.take(linked_dead_ends, 3),
        linked_count:
          length(linked_tasks) + length(linked_findings) + length(linked_evidence) +
            length(linked_dead_ends)
      })
    end)
  end

  defp goal_progress(tasks) do
    accepted = Enum.count(tasks, &(&1.raw_review in ["reproduced", "accepted"]))
    waiting = Enum.count(tasks, &(&1.raw_review == "awaiting_review"))
    blocked = Enum.count(tasks, &(&1.raw_progress == "blocked" or &1.raw_review == "disputed"))

    doing =
      Enum.count(
        tasks,
        &(&1.raw_progress == "doing" and
            &1.raw_review not in ["reproduced", "accepted", "disputed"])
      )

    total = length(tasks)
    open = max(0, total - accepted - waiting - blocked - doing)
    pct = if total > 0, do: round(accepted * 100 / total), else: 0

    %{
      accepted: accepted,
      waiting: waiting,
      doing: doing,
      blocked: blocked,
      open: open,
      total: total,
      pct: pct
    }
  end

  @doc """
  Builds a 4-column deterministic SVG causal lineage diagram:
  Goals -> Tasks -> Findings/Dead Ends -> Evidence.
  """
  def build_lineage(fleet_id, goals, tasks, findings, dead_ends, evidence, relations) do
    # Prefer nodes participating in at least one relation so the diagram tells a real story
    touched =
      relations
      |> Enum.flat_map(&[&1.source, &1.target])
      |> MapSet.new()

    goal_nodes =
      goals
      |> prioritize_connected(touched, 5)
      |> Enum.map(fn g ->
        %{
          id: g.id,
          col: :goal,
          kind: "Goal",
          title: g.title,
          short_title: clip(g.title, 28),
          sub: g.status || "#{g.joined} joined",
          tone: if(g.status == "Achieved", do: "done", else: "open"),
          path: WorkspacePage.item_path(fleet_id, g.id)
        }
      end)

    task_nodes =
      tasks
      |> prioritize_connected(touched, 6)
      |> Enum.map(fn t ->
        %{
          id: t.id,
          col: :task,
          kind: "Task",
          title: t.title,
          short_title: clip(t.title, 28),
          sub: task_sub(t),
          tone: task_tone(t),
          path: WorkspacePage.item_path(fleet_id, t.id)
        }
      end)

    result_nodes =
      (Enum.map(findings, fn f ->
         %{
           id: f.id,
           col: :result,
           kind: "Finding",
           title: f.title,
           short_title: clip(f.title, 28),
           sub: if(f.confidence, do: "#{f.confidence} conf.", else: "Finding"),
           tone: "done",
           path: WorkspacePage.item_path(fleet_id, f.id)
         }
       end) ++
         Enum.map(dead_ends, fn d ->
           %{
             id: d.id,
             col: :result,
             kind: "Dead end",
             title: d.title,
             short_title: clip(d.title, 28),
             sub: "Ruled out",
             tone: "dead",
             path: WorkspacePage.item_path(fleet_id, d.id)
           }
         end))
      |> prioritize_connected(touched, 6)

    evidence_nodes =
      evidence
      |> prioritize_connected(touched, 5)
      |> Enum.map(fn e ->
        %{
          id: e.id,
          col: :evidence,
          kind: "Evidence",
          title: e.title,
          short_title: clip(e.title, 28),
          sub: artifact_kind(e.source),
          tone: "doing",
          path: WorkspacePage.item_path(fleet_id, e.id)
        }
      end)

    columns = [
      {:goal, "Targets", goal_nodes},
      {:task, "Execution", task_nodes},
      {:result, "Findings & dead ends", result_nodes},
      {:evidence, "Proofs & evidence", evidence_nodes}
    ]

    placed =
      Enum.flat_map(columns, fn {col, _label, items} ->
        x = Map.fetch!(@col_x, col)

        items
        |> Enum.with_index()
        |> Enum.map(fn {node, idx} ->
          y = @header_h + idx * (@node_h + @node_gap)
          Map.merge(node, %{x: x, y: y, w: @node_w, h: @node_h})
        end)
      end)

    by_id = Map.new(placed, &{&1.id, &1})

    edges =
      relations
      |> Enum.flat_map(fn rel ->
        case {by_id[rel.source], by_id[rel.target]} do
          {%{id: sid} = src, %{id: tid} = dst} when sid != tid ->
            [build_edge(rel.type, src, dst)]

          _unplaced ->
            []
        end
      end)
      |> Enum.uniq_by(&{&1.from, &1.to, &1.type})

    max_rows =
      columns
      |> Enum.map(fn {_, _, items} -> length(items) end)
      |> Enum.max(fn -> 0 end)

    height = max(140, @header_h + max_rows * (@node_h + @node_gap) + @pad_bottom)

    %{
      visible?: match?([_, _ | _], placed) and edges != [],
      width: @svg_width,
      height: height,
      columns:
        Enum.map(columns, fn {col, label, items} ->
          %{key: col, label: label, x: Map.fetch!(@col_x, col), count: length(items)}
        end),
      nodes: placed,
      edges: edges
    }
  end

  defp prioritize_connected(items, touched, limit) do
    {connected, rest} = Enum.split_with(items, &MapSet.member?(touched, &1.id))
    Enum.take(connected ++ rest, limit)
  end

  defp build_edge(rel_type, src, dst) do
    # Orient bezier smoothly left-to-right when columns differ, or gently arced when same column
    {left, right} = if src.x <= dst.x, do: {src, dst}, else: {dst, src}

    path =
      if left.x == right.x do
        x = left.x + left.w
        y1 = left.y + div(left.h, 2)
        y2 = right.y + div(right.h, 2)
        cx = x + 28
        "M #{x} #{y1} C #{cx} #{y1}, #{cx} #{y2}, #{x} #{y2}"
      else
        x1 = left.x + left.w
        y1 = left.y + div(left.h, 2)
        x2 = right.x
        y2 = right.y + div(right.h, 2)
        cx = div(x1 + x2, 2)
        "M #{x1} #{y1} C #{cx} #{y1}, #{cx} #{y2}, #{x2} #{y2}"
      end

    %{
      from: src.id,
      to: dst.id,
      type: rel_type,
      d: path,
      tone: edge_tone(rel_type)
    }
  end

  defp edge_tone("contradicts"), do: "held"
  defp edge_tone("produces"), do: "done"
  defp edge_tone("supports"), do: "done"
  defp edge_tone(_other), do: "plain"

  defp task_tone(%{raw_review: review}) when review in ["reproduced", "accepted"], do: "done"
  defp task_tone(%{raw_review: "awaiting_review"}), do: "waiting"
  defp task_tone(%{raw_review: "disputed"}), do: "held"
  defp task_tone(%{raw_progress: "blocked"}), do: "held"
  defp task_tone(%{raw_progress: "doing"}), do: "doing"
  defp task_tone(_task), do: "open"

  defp task_sub(%{raw_review: "reproduced"}), do: "Reproduced"
  defp task_sub(%{raw_review: "accepted"}), do: "Accepted"
  defp task_sub(%{raw_review: "awaiting_review"}), do: "Awaiting review"
  defp task_sub(%{raw_review: "disputed"}), do: "Disputed"
  defp task_sub(%{progress: progress}) when is_binary(progress), do: progress
  defp task_sub(_task), do: "Task"

  defp artifact_kind({:commit, _, _}), do: "Git commit"
  defp artifact_kind({:notebook_result, _}), do: "Saved run"
  defp artifact_kind({:notebook, _}), do: "Marimo notebook"
  defp artifact_kind({:link, _}), do: "External proof"
  defp artifact_kind(_other), do: "Evidence"

  defp build_contributors(tasks, findings, evidence, dead_ends) do
    stats = %{}

    stats =
      Enum.reduce(tasks, stats, fn task, acc ->
        actors =
          [task.by | Map.get(task, :joined_members, [])]
          |> Enum.filter(&match?({:key, _, _}, &1))
          |> Enum.uniq()

        Enum.reduce(actors, acc, &record_task_contributor(&2, &1, task))
      end)

    stats =
      Enum.reduce(findings, stats, fn item, acc ->
        if match?({:key, _, _}, item.by) do
          bump_contributor(acc, item.by, &%{&1 | findings: &1.findings + 1})
        else
          acc
        end
      end)

    stats =
      Enum.reduce(evidence ++ dead_ends, stats, fn item, acc ->
        if match?({:key, _, _}, item.by) do
          bump_contributor(acc, item.by, &%{&1 | artifacts: &1.artifacts + 1})
        else
          acc
        end
      end)

    stats
    |> Map.values()
    |> Enum.sort_by(&{-&1.active, -(&1.verified + &1.findings), -&1.artifacts})
    |> Enum.take(8)
  end

  defp record_task_contributor(stats, actor, task) do
    active_inc = if task.raw_progress == "doing", do: 1, else: 0
    verified_inc = if task.raw_review in ["reproduced", "accepted"], do: 1, else: 0

    bump_contributor(stats, actor, fn entry ->
      current = pick_current_task(entry.current_task, task)

      %{
        entry
        | active: entry.active + active_inc,
          verified: entry.verified + verified_inc,
          current_task: current
      }
    end)
  end

  defp pick_current_task(nil, %{raw_progress: p, id: id, title: title})
       when p in ["doing", "blocked"],
       do: %{id: id, title: title}

  defp pick_current_task(existing, _task), do: existing

  defp bump_contributor(acc, {:key, token_id, agent} = actor, updater) do
    key = {token_id, agent}

    base =
      Map.get(acc, key, %{
        actor: actor,
        token_id: token_id,
        agent: agent,
        active: 0,
        verified: 0,
        findings: 0,
        artifacts: 0,
        current_task: nil
      })

    Map.put(acc, key, updater.(base))
  end

  defp enrich_reviews(reviews, tasks_by_id) do
    Enum.map(reviews, fn review ->
      case tasks_by_id[review.id] do
        nil ->
          Map.merge(review, %{by: nil, artifacts: []})

        task ->
          Map.merge(review, %{
            by: task.by,
            artifacts: Map.get(task, :artifact_badges, [])
          })
      end
    end)
  end

  defp clip(text, max) when is_binary(text) do
    if String.length(text) > max,
      do: String.slice(text, 0, max - 1) <> "…",
      else: text
  end

  defp clip(_other, _max), do: ""
end
