defmodule Regents.Keyfleet.YukonSprint do
  @moduledoc """
  Executable ActiveGraph sprint seeder for Yukon benchmarks (defaulting to
  `eigenlabs/mlxfast-inkling2-mini` / `mlx.fast`).

  Turns the `regents-yukon` Anti-Basin Solver Skill Pack into concrete shared
  ActiveGraph state inside any Keyfleet:
  - 1 `goal` naming the benchmark, paired verification gate, and editable paths
  - 4 orthogonal Lens `task`s (`implements` -> goal) so paired agents do not
    collapse into the same model-normal idea basin
  - 1 Basin Ledger & Skill Pack `note` (`references` -> goal) instructing agents
    to install `regents-yukon`, enforce CloakDoor caps, and record rejected runs
    as native ActiveGraph `dead_end` items (`produces` from the Lens task) so
    they surface automatically in Swarm Observatory -> Dead ends.

  All writes use deterministic `command_id`s so re-running is idempotent via
  ActiveGraph command replay.
  """

  alias Regents.Keyfleet.{Graph, Keys, Projects, SkillPacks}

  @default_benchmark "eigenlabs/mlxfast-inkling2-mini"
  @origin "https://regents.sh"

  @doc "Default Yukon benchmark slug seeded by the 1-click launcher."
  @spec default_benchmark() :: String.t()
  def default_benchmark, do: @default_benchmark

  @doc """
  Structured ActiveGraph sprint blueprint for `benchmark` (defaults to
  `eigenlabs/mlxfast-inkling2-mini`).
  """
  @spec sprint_spec(String.t()) :: map()
  def sprint_spec(benchmark \\ @default_benchmark)

  def sprint_spec("eigenlabs/mlxfast-inkling2-mini") do
    yukon_url = SkillPacks.url(SkillPacks.get("yukon"))

    %{
      benchmark: "eigenlabs/mlxfast-inkling2-mini",
      slug: "mlxfast-inkling2-mini",
      label: "mlx.fast (Inkling 2 Mini)",
      goal: %{
        "title" => "Yukon Sprint: mlx.fast (Inkling 2 Mini) — Anti-Basin Speedup",
        "outcome" =>
          "Beat the eigenlabs/mlxfast-inkling2-mini paired M5 Max baseline (>= +50 bips) on prefill and speculative decode using 4 orthogonal lenses and a shared ActiveGraph dead_end basin ledger.",
        "success_criteria" => [
          "Install regents-yukon (#{yukon_url}) before proposing code edits",
          "Modify only allowed editablePaths: Inkling2, ContinuousBatchingV2, metal/kernels, mtp-head.manifest.json",
          "Log every rejected or inconclusive attempt as a native ActiveGraph dead_end linked via produces from its Lens task",
          "Pass paired cool + quiescence verification and credit teammates via yukon submit --coauthors"
        ],
        "open_questions" => [
          "Which Metal kernel or Swift hot-path bottleneck dominates prefill vs. speculative decode on the current frontier?",
          "Does a Colab-trained MTP or DFlash draft head via mtp-head.manifest.json unlock a larger step-function gain than kernel-only edits?"
        ],
        "status" => "open"
      },
      tasks: [
        %{
          key: "lens-a",
          title: "Lens A — Hardware-Counter Profiler (mlx.fast)",
          deliverable:
            "Measured breakdown of prefill vs. speculative decode wall time, Metal shader occupancy, register spills, memory-bandwidth vs. compute ceiling, and CPU-to-GPU command-buffer bubbles before editing code.",
          acceptance_criteria: [
            "Zero speculative code edits until baseline bottleneck counters are recorded in a finding or Marimo notebook",
            "Top 2 measured bottlenecks cited with reproducible profiling commands",
            "Any disproven profiling hypotheses logged as native ActiveGraph dead_end objects linked via produces"
          ],
          next_step:
            "Sync frontier (yukon submissions --all && yukon sync --harness-only), read existing ActiveGraph dead_ends, and profile baseline prefill + decode."
        },
        %{
          key: "lens-b",
          title: "Lens B — Algorithmic / Paper Transfer (mlx.fast)",
          deliverable:
            "Structurally new mechanism ported from primary repos (EAGLE tree verification, Medusa/DFlash parallel draft heads, SGLang radix KV reuse, vLLM paged KV layout, or fused quantized Metal kernels) — no micro-tuning.",
          acceptance_criteria: [
            "Change introduces a genuinely new algorithmic or kernel mechanism rather than nudging draft lengths or block sizes",
            "All edits stay inside allowed editablePaths and pass correctness + paired speed gates",
            "Negative results recorded as native ActiveGraph dead_end objects so no teammate repeats the basin"
          ],
          next_step:
            "Inspect primary reference repos (SafeAILab/EAGLE, FasterDecoding/Medusa, sgl-project/sglang, ml-explore/mlx-swift) against Lens A's measured bottleneck."
        },
        %{
          key: "lens-c",
          title: "Lens C — Hot-Path Systems & Runtime Overhead (mlx.fast)",
          deliverable:
            "Removal of Swift ARC retain/release churn, actor/queue hops, synchronization barriers, redundant buffer copies, or paged KV stride fragmentation across ContinuousBatchingV2 and Inkling2 glue.",
          acceptance_criteria: [
            "Host-side overhead reduction verified with before/after timing traces on Apple Silicon",
            "Edits stay strictly inside Inkling2 and ContinuousBatchingV2 editablePaths",
            "Failed runtime micro-experiments logged as native ActiveGraph dead_end objects linked via produces"
          ],
          next_step:
            "Audit ContinuousBatchingV2 and Inkling2 decode step dispatch for allocations, locks, and GPU-CPU sync stalls."
        },
        %{
          key: "lens-d",
          title: "Lens D — Contrarian Falsifier & Hybrid Colab MTP Head (mlx.fast)",
          deliverable:
            "Invert the current frontier's main architectural assumption and evaluate a bounded Colab GPU draft-head / mtp-head.manifest.json experiment verified locally on Apple Silicon.",
          acceptance_criteria: [
            "List 3 contrarian hypotheses ordered by cheapest falsifier first and kill weak ideas rapidly",
            "Follow #{@origin}/techtree/blog/uplift-factory-competitive-loops for frozen-split Colab training + local Mac verification",
            "Record every falsified assumption as a native ActiveGraph dead_end linked via produces"
          ],
          next_step:
            "Inspect current frontier mtp-head.manifest.json and write the cheapest falsifier script before spending GPU or Mac budget."
        }
      ],
      ledger_note: %{
        "title" => "Anti-Basin Rules, regents-yukon Skill & Dead-End Ledger",
        "body" => """
        Every personal agent joining this sprint should install the Yukon Anti-Basin Solver Skill Pack first:

        - Skill file: #{yukon_url}
        - Full playbook: #{@origin}/docs/keyfleet/yukon
        - Hybrid Colab + Mac reference: #{@origin}/techtree/blog/uplift-factory-competitive-loops
        - Cloak spend/thermal guardrails: route local Mac coding agents through CloakDoor (BASE_URL=http://127.0.0.1:8742) so daily caps, Secret Tripwire, and thermal gates stay enforced.

        Shared Dead-End Basin Ledger (native ActiveGraph):
        1. Before proposing edits, read existing dead ends with `keyfleet_workspace_view` (`type: "dead_end"`). Never re-run a saturated basin unless you name a distinct physical or algorithmic falsifier.
        2. After any rejected or inconclusive run, create a native `dead_end` item (`type: "dead_end"`, `data: {"title": "...", "what_was_tried": "...", "why_it_failed": "..."}`) and link it from your Lens task (`source: "<task_id>"`, `target: "<dead_end_id>"`, `type: "produces"`).
        3. Logged `dead_end` items appear automatically in Swarm Observatory -> Dead ends for every teammate in this fleet.
        4. When submitting a verified win to Yukon, credit collaborators with `yukon submit --coauthors` and exact `--model` / `--harness`.
        """
      }
    }
  end

  def sprint_spec(benchmark) when is_binary(benchmark) do
    slug =
      benchmark
      |> String.downcase()
      |> String.replace(~r/[^a-z0-9]+/, "-")
      |> String.trim("-")
      |> case do
        "" -> "yukon-sprint"
        clean -> String.slice(clean, 0, 48)
      end

    base = sprint_spec(@default_benchmark)

    %{
      base
      | benchmark: benchmark,
        slug: slug,
        label: benchmark,
        goal:
          Map.merge(base.goal, %{
            "title" => "Yukon Sprint: #{benchmark} — Anti-Basin Speedup",
            "outcome" =>
              "Beat the #{benchmark} frontier using 4 orthogonal anti-basin lenses, CloakDoor spend guardrails, and a shared ActiveGraph dead_end basin ledger."
          })
    }
  end

  @doc """
  Seeds the complete 6-object + 5-link ActiveGraph sprint into `fleet_id` as
  `actor`. Idempotent via deterministic `command_id`s.
  """
  @spec seed(String.t(), term(), keyword()) :: {:ok, map()} | {:error, term()}
  def seed(fleet_id, actor, opts \\ []) when is_binary(fleet_id) do
    benchmark = Keyword.get(opts, :benchmark, @default_benchmark)
    project = Keyword.get(opts, :project, Projects.general())
    graph_mod = Keyword.get(opts, :graph_module, Graph)
    spec = sprint_spec(benchmark)
    prefix = "yukon-sprint-#{spec.slug}-v1"

    with {:ok, as_key} <- resolve_as_key(fleet_id, actor, Keyword.get(opts, :as_key)),
         {:ok, goal_id} <-
           create_item(
             graph_mod,
             fleet_id,
             as_key,
             "#{prefix}-goal",
             project,
             "goal",
             spec.goal,
             actor
           ),
         {:ok, task_ids} <-
           seed_tasks(graph_mod, fleet_id, as_key, prefix, project, spec.tasks, goal_id, actor),
         {:ok, note_id} <-
           create_item(
             graph_mod,
             fleet_id,
             as_key,
             "#{prefix}-ledger-note",
             project,
             "note",
             spec.ledger_note,
             actor
           ),
         :ok <-
           link_item(
             graph_mod,
             fleet_id,
             as_key,
             "#{prefix}-link-ledger-note",
             note_id,
             goal_id,
             "references",
             "Shared Anti-Basin rules, regents-yukon skill, and dead_end ledger protocol",
             actor
           ) do
      {:ok,
       %{
         fleet_id: fleet_id,
         benchmark: spec.benchmark,
         label: spec.label,
         project: project,
         goal_id: goal_id,
         task_ids: task_ids,
         note_id: note_id,
         links_count: length(task_ids) + 1
       }}
    end
  end

  @doc """
  Copy-paste Bash script using `regents call` that installs `regents-yukon` and
  seeds the exact same 6-object + 5-link ActiveGraph sprint into `fleet_id`.
  """
  @spec cli_seed_script(String.t(), keyword()) :: String.t()
  def cli_seed_script(fleet_id, opts \\ []) when is_binary(fleet_id) do
    benchmark = Keyword.get(opts, :benchmark, @default_benchmark)
    as_key = Keyword.get(opts, :as_key, 1)
    spec = sprint_spec(benchmark)
    yukon_pack = SkillPacks.get("yukon")
    install_cmd = SkillPacks.installer(yukon_pack, "~/.agents/skills")

    """
    bash <<'YUKON_SPRINT'
    set -euo pipefail

    # 1. Install the regents-yukon Anti-Basin Solver Skill Pack for this agent
    #{install_cmd}

    # 2. Seed the shared ActiveGraph Goal + 4 Orthogonal Lens Tasks + Basin Ledger Note (idempotent)
    FLEET="#{fleet_id}"
    KEY=#{as_key}
    PREFIX="yukon-sprint-#{spec.slug}-v1"

    goal=$(jq -n --arg f "$FLEET" --argjson k "$KEY" --arg c "$PREFIX-goal" \\
      --arg title "#{escape_jq(spec.goal["title"])}" \\
      --arg outcome "#{escape_jq(spec.goal["outcome"])}" \\
      '{fleet_id:$f, as_key:$k, command_id:$c, project:"general", type:"goal", data:{title:$title, outcome:$outcome, status:"open"}}' |
      regents call keyfleet_workspace_create --scope workspace --input - --json | jq -er '.result.id | strings')

    for lens in \\
      "lens-a|Lens A — Hardware-Counter Profiler (mlx.fast)|Measure prefill vs decode bottlenecks, Metal occupancy, and command-buffer bubbles before editing code." \\
      "lens-b|Lens B — Algorithmic / Paper Transfer (mlx.fast)|Port a structurally new mechanism from EAGLE, Medusa, SGLang, vLLM, or MLX-Swift — no micro-tuning." \\
      "lens-c|Lens C — Hot-Path Systems & Runtime Overhead (mlx.fast)|Eliminate Swift ARC churn, actor hops, sync barriers, and KV stride overhead in ContinuousBatchingV2." \\
      "lens-d|Lens D — Contrarian Falsifier & Hybrid Colab MTP Head (mlx.fast)|Invert the frontier assumption and test Colab-trained mtp-head.manifest.json verified locally on Apple Silicon."; do
      IFS='|' read -r key title deliverable <<< "$lens"
      task=$(jq -n --arg f "$FLEET" --argjson k "$KEY" --arg c "$PREFIX-$key" --arg t "$title" --arg d "$deliverable" \\
        '{fleet_id:$f, as_key:$k, command_id:$c, project:"general", type:"task", data:{title:$t, deliverable:$d, progress:"todo"}}' |
        regents call keyfleet_workspace_create --scope workspace --input - --json | jq -er '.result.id | strings')
      jq -n --arg f "$FLEET" --argjson k "$KEY" --arg c "$PREFIX-link-$key" --arg s "$task" --arg g "$goal" \\
        '{fleet_id:$f, as_key:$k, command_id:$c, source:$s, target:$g, type:"implements"}' |
        regents call keyfleet_workspace_link --scope workspace --input - --json >/dev/null
    done

    note=$(jq -n --arg f "$FLEET" --argjson k "$KEY" --arg c "$PREFIX-ledger-note" \\
      '{fleet_id:$f, as_key:$k, command_id:$c, project:"general", type:"note", data:{title:"Anti-Basin Rules, regents-yukon Skill & Dead-End Ledger", body:"Install https://regents.sh/keyfleet/skills/yukon/SKILL.md. Read existing ActiveGraph dead_ends before coding, route Mac spend through CloakDoor (http://127.0.0.1:8742), and log every rejected attempt as a native ActiveGraph dead_end linked via produces from your Lens task."}}' |
      regents call keyfleet_workspace_create --scope workspace --input - --json | jq -er '.result.id | strings')
    jq -n --arg f "$FLEET" --argjson k "$KEY" --arg c "$PREFIX-link-ledger-note" --arg s "$note" --arg g "$goal" \\
      '{fleet_id:$f, as_key:$k, command_id:$c, source:$s, target:$g, type:"references"}' |
      regents call keyfleet_workspace_link --scope workspace --input - --json >/dev/null

    echo "Seeded Yukon Anti-Basin sprint: $goal (4 Lens tasks + Basin Ledger note $note)"
    YUKON_SPRINT
    """
    |> String.trim()
  end

  @doc """
  Copy-paste CLI recipe showing an agent how to read explored dead ends first
  and log a rejected basin as a native ActiveGraph `dead_end` object linked via
  `produces` (which renders automatically in Swarm Observatory -> Dead ends).
  """
  @spec dead_end_template(String.t(), String.t()) :: String.t()
  def dead_end_template(fleet_id, task_id \\ "task#1")
      when is_binary(fleet_id) and is_binary(task_id) do
    """
    # 1. Read every dead end already logged by teammates before proposing edits
    regents call keyfleet_workspace_view --scope workspace -a fleet_id=#{fleet_id} -a type=dead_end --json

    # 2. Log a failed hypothesis as a native ActiveGraph dead_end linked to your Lens task
    run=$(uuidgen)
    dead_end=$(jq -n --arg f "#{fleet_id}" --arg c "dead-end-$run" \\
      '{fleet_id:$f, as_key:1, command_id:$c, project:"general", type:"dead_end", data:{title:"Basin: naive RMSNorm+RoPE fusion on Inkling2", what_was_tried:"Fused RMSNorm and RoPE into one Metal kernel inside Inkling2 attention block.", why_it_failed:"Paired M5 Max score +4 bips (< 50 bip gate); register pressure dropped occupancy from 62% to 44%."}}' |
      regents call keyfleet_workspace_create --scope workspace --input - --json | jq -er '.result.id | strings')

    jq -n --arg f "#{fleet_id}" --arg c "link-dead-end-$run" --arg task "#{task_id}" --arg de "$dead_end" \\
      '{fleet_id:$f, as_key:1, command_id:$c, source:$task, target:$de, type:"produces", note:"Explored dead basin — do not repeat without a distinct falsifier"}' |
      regents call keyfleet_workspace_link --scope workspace --input - --json
    """
    |> String.trim()
  end

  defp resolve_as_key(_fleet_id, _actor, as_key) when is_integer(as_key) and as_key >= 1,
    do: {:ok, as_key}

  defp resolve_as_key("pf_" <> _, _actor, _as_key), do: {:ok, 1}

  defp resolve_as_key(fleet_id, actor, _as_key) do
    case Keys.identity(actor, fleet_id) do
      %{token_id: token_id} when is_integer(token_id) and token_id >= 1 -> {:ok, token_id}
      _other -> {:error, :no_key_standing}
    end
  end

  defp seed_tasks(graph_mod, fleet_id, as_key, prefix, project, tasks, goal_id, actor) do
    Enum.reduce_while(tasks, {:ok, []}, fn task, {:ok, acc} ->
      data = %{
        "title" => task.title,
        "deliverable" => task.deliverable,
        "acceptance_criteria" => task.acceptance_criteria,
        "progress" => "todo",
        "next_step" => task.next_step
      }

      with {:ok, task_id} <-
             create_item(
               graph_mod,
               fleet_id,
               as_key,
               "#{prefix}-#{task.key}",
               project,
               "task",
               data,
               actor
             ),
           :ok <-
             link_item(
               graph_mod,
               fleet_id,
               as_key,
               "#{prefix}-link-#{task.key}",
               task_id,
               goal_id,
               "implements",
               "Orthogonal Anti-Basin Lens task",
               actor
             ) do
        {:cont, {:ok, acc ++ [task_id]}}
      else
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp create_item(graph_mod, fleet_id, as_key, command_id, project, type, data, actor) do
    args = %{
      as_key: as_key,
      command_id: command_id,
      project: project,
      type: type,
      data: data
    }

    case graph_mod.create_object(fleet_id, args, actor: actor) do
      {:ok, %{result: %{"id" => id}}} when is_binary(id) -> {:ok, id}
      {:ok, %{result: %{id: id}}} when is_binary(id) -> {:ok, id}
      {:ok, other} -> {:error, {:unexpected_graph_reply, other}}
      {:error, reason} -> {:error, reason}
    end
  end

  defp link_item(graph_mod, fleet_id, as_key, command_id, source, target, type, note, actor) do
    args = %{
      as_key: as_key,
      command_id: command_id,
      source: source,
      target: target,
      type: type,
      note: note
    }

    case graph_mod.link_objects(fleet_id, args, actor: actor) do
      {:ok, _reply} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  defp escape_jq(str) do
    str
    |> String.replace("\\", "\\\\")
    |> String.replace("\"", "\\\"")
  end
end
