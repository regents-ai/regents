defmodule RegentsWeb.Techtree.Components.UpliftProcess do
  @moduledoc """
  Techtree's Uplift Process workbench component, modeled on the clean floating
  card, 3-column branching bezier tree, confirmed/chained findings stack, and
  stamped deliverables aesthetic.

  Renders real data across four Techtree app contexts:
  - `/techtree/app` (`HomeLive`): interactive multi-target workbench spanning all
    published Skill Uplift runs (`Comparisons.list/0`) and all four Uplift Factory
    lanes (`Skills`, `Evals`, `Environments`, `Models`).
  - `/techtree/train/:slug` (`TrainLive.Show`): real held-out case map, confirmed
    diagnoses/chain, and GitHub/report deliverables for one comparison.
  - `/techtree/account/orders/:id` (`OrdersLive`): live customer order pipeline
    from intake and materials through baseline, uplift run, held-out gate, and handover.
  - `/techtree/account/projects/:id` (`ProjectsLive`): delivered project case map
    and verified SHA-256 package artifacts.

  Progressive enhancement: the server renders every node, finding, and deliverable
  whole and readable without JavaScript; `UpliftProcess` (Anime.js 5) draws live
  cubic Bezier connectors, animated tab indicator, chain bracket, and interruptible
  process replay, while `UpliftProcessField` (`vgpu 0.6.0`) backs the stage with a
  demand-rendered WebGPU micro-dot optical field.
  """

  use RegentsWeb, :html

  alias Regents.Techtree.Factory.{LiveTelemetry, Order}
  alias Regents.Techtree.Train.Comparisons
  alias RegentsWeb.Techtree.{Format, Services, TrainCopy}

  @max_map_leaves 24

  @type leaf :: %{
          id: String.t(),
          tag: String.t(),
          label: String.t(),
          state: :improved | :same | :worse | :queued,
          detail: String.t(),
          badge: String.t()
        }

  @type branch :: %{
          id: String.t(),
          name: String.t(),
          improved_count: non_neg_integer(),
          flagged_count: non_neg_integer(),
          leaves: [leaf()]
        }

  @type finding :: %{
          id: String.t(),
          code: String.t(),
          tone: :accent | :warning | :error | :violet,
          title: String.t(),
          status: String.t(),
          chain_role: nil | :source_a | :chained | :source_b,
          deliverable_ref: String.t(),
          deliverable_href: String.t() | nil,
          external: boolean()
        }

  @type model :: %{
          key: String.t(),
          kind: :comparison | :lane | :order | :project,
          eyebrow: String.t(),
          root_label: String.t(),
          root_badge: String.t(),
          root_meta: String.t(),
          summary_line: String.t(),
          counts: %{
            total: non_neg_integer(),
            queued: non_neg_integer(),
            verified: non_neg_integer(),
            flagged: non_neg_integer(),
            findings: non_neg_integer(),
            deliverables: non_neg_integer()
          },
          legend_labels: {String.t(), String.t(), String.t()},
          branches: [branch()],
          findings: [finding()]
        }

  @doc "Target selector entries for `/techtree/app` combining featured improved Skill runs and Factory lanes."
  @spec home_targets([Comparisons.t()]) :: [
          %{key: String.t(), group: :skill | :lane, label: String.t(), meta: String.t()}
        ]
  def home_targets(comparisons) do
    skill_targets =
      comparisons
      |> Enum.filter(&(&1.verdict == :improved))
      |> Enum.map(fn comp ->
        %{
          key: "skill:" <> comp.slug,
          group: :skill,
          label: comp.skill.name,
          meta:
            "#{TrainCopy.percent(comp.final.original)} → #{TrainCopy.percent(comp.final.improved)}"
        }
      end)

    lane_targets = [
      %{key: "lane:skills", group: :lane, label: "Skills", meta: "Skill + Env"},
      %{key: "lane:evals", group: :lane, label: "Evals", meta: "Verifiers"},
      %{key: "lane:environments", group: :lane, label: "Environments", meta: "Harbor"},
      %{key: "lane:models", group: :lane, label: "Models", meta: "LoRA + RL"}
    ]

    skill_targets ++ lane_targets
  end

  @doc "Resolves a target key from `/techtree/app` into a full workbench model."
  @spec resolve_home_model(String.t() | nil, [Comparisons.t()]) :: model()
  def resolve_home_model("lane:" <> lane_str, _comparisons)
      when lane_str in ~w(skills evals environments models) do
    from_lane(String.to_existing_atom(lane_str))
  end

  def resolve_home_model("skill:" <> slug, comparisons) do
    case Enum.find(comparisons, &(&1.slug == slug)) do
      nil -> default_home_model(comparisons)
      comp -> from_comparison(comp)
    end
  end

  def resolve_home_model(_other, comparisons), do: default_home_model(comparisons)

  defp default_home_model(comparisons) do
    preferred =
      Enum.find(comparisons, &String.starts_with?(&1.slug, "supabase-postgres")) ||
        List.first(comparisons)

    if preferred, do: from_comparison(preferred), else: from_lane(:skills)
  end

  @doc "Builds a workbench model directly from a real committed Skill Comparison."
  @spec from_comparison(Comparisons.t()) :: model()
  def from_comparison(comp) do
    cases = comp.cases
    repeats = comp.repeats
    total = length(cases)
    visible_cases = Enum.take(cases, @max_map_leaves)
    chunk_size = max(1, ceil(length(visible_cases) / 3))

    branch_names = ["held-out.batch-a", "held-out.batch-b", "held-out.batch-c"]

    branches =
      visible_cases
      |> Enum.chunk_every(chunk_size)
      |> Enum.with_index()
      |> Enum.map(fn {slice, idx} ->
        leaves =
          Enum.map(slice, fn c ->
            state =
              case c.change do
                :better -> :improved
                :worse -> :worse
                :same -> :same
              end

            %{
              id: c.id,
              tag: TrainCopy.change(c),
              label: "/" <> c.id,
              state: state,
              detail:
                "Original #{TrainCopy.solved(c.original, repeats)} → Revised #{TrainCopy.solved(c.improved, repeats)} · #{TrainCopy.model_name(comp)} · #{TrainCopy.scorer_name(comp)}",
              badge:
                case state do
                  :improved -> "Improved #{TrainCopy.change(c)}"
                  :worse -> "Regression #{TrainCopy.change(c)}"
                  :same -> "Held steady (#{TrainCopy.solved(c.improved, repeats)})"
                end
            }
          end)

        %{
          id: "branch-#{idx + 1}",
          name: Enum.at(branch_names, idx, "held-out.batch-#{idx + 1}"),
          improved_count: Enum.count(leaves, &(&1.state in [:improved, :same])),
          flagged_count: Enum.count(leaves, &(&1.state == :worse)),
          leaves: leaves
        }
      end)

    orig_pct = TrainCopy.percent(comp.final.original)
    rev_pct = TrainCopy.percent(comp.final.improved)
    diff_str = TrainCopy.difference(comp)
    slug_short = short_slug(comp.slug)

    findings =
      [
        %{
          id: "finding-split",
          code: "S",
          tone: :warning,
          title:
            "Frozen 3-way split locked before tuning (#{Format.int(comp.split.working)} working · #{Format.int(comp.split.choosing)} choosing · #{Format.int(comp.split.final)} held-out)",
          status: "Confirmed",
          chain_role: :source_a,
          deliverable_ref: "report.json",
          deliverable_href: ~p"/techtree/train/#{comp.slug}/report.json",
          external: false
        },
        %{
          id: "finding-chain",
          code: "C",
          tone: :violet,
          title:
            "Verified held-out uplift: #{orig_pct} → #{rev_pct} (#{diff_str}, #{TrainCopy.odds(comp)})",
          status: "Chained",
          chain_role: :chained,
          deliverable_ref: "Results · #{slug_short}",
          deliverable_href: ~p"/techtree/train/#{comp.slug}",
          external: false
        },
        %{
          id: "finding-revision",
          code: "R",
          tone: :accent,
          title:
            "#{String.capitalize(TrainCopy.revision(comp))} beat baseline on #{Format.int(comp.changes.better)} of #{Format.plural(total, "held-out case", "held-out cases")}",
          status: "Confirmed",
          chain_role: :source_b,
          deliverable_ref:
            if(comp.skill.improved_github_url,
              do: "skill-uplifts/#{slug_short}",
              else: "Base Skill"
            ),
          deliverable_href: comp.skill.improved_github_url || comp.skill.github_url,
          external: true
        },
        %{
          id: "finding-eval",
          code: "E",
          tone: :accent,
          title:
            "Evaluated #{TrainCopy.model_name(comp)} with #{TrainCopy.scorer_name(comp)} (#{Format.plural(comp.final.original.attempts, "attempt", "attempts")}/side)",
          status: "Confirmed",
          chain_role: nil,
          deliverable_ref: "Base Skill",
          deliverable_href: comp.skill.github_url,
          external: true
        },
        %{
          id: "finding-regressions",
          code: if(comp.changes.worse > 0, do: "G", else: "V"),
          tone: if(comp.changes.worse > 0, do: :error, else: :accent),
          title: TrainCopy.worse(comp),
          status: "Confirmed",
          chain_role: nil,
          deliverable_ref: "skills.sh",
          deliverable_href: comp.skill.skills_sh_url,
          external: true
        }
      ]

    %{
      key: "skill:" <> comp.slug,
      kind: :comparison,
      eyebrow: "Held-out Skill Uplift · #{TrainCopy.model_name(comp)}",
      root_label: comp.skill.name,
      root_badge: TrainCopy.verdict_name(comp),
      root_meta:
        "#{orig_pct} → #{rev_pct} · #{Format.plural(comp.split.final, "held-out case", "held-out cases")} × #{Format.int(repeats)}",
      summary_line: "#{TrainCopy.eval_name(comp)} · #{TrainCopy.scorer_name(comp)}",
      counts: %{
        total: total,
        queued: 0,
        verified: comp.changes.better + comp.changes.same,
        flagged: comp.changes.worse,
        findings: length(findings),
        deliverables: length(findings)
      },
      legend_labels: {"Queued", "Improved / Steady", "Regressed"},
      branches: branches,
      findings: findings
    }
  end

  @doc "Builds a workbench model for one of Techtree's four Uplift Factory lanes."
  @spec from_lane(:skills | :evals | :environments | :models) :: model()
  def from_lane(lane) do
    service = Services.fetch!(lane)
    {root_label, root_meta, branches, findings} = lane_spec(lane)
    leaves = Enum.flat_map(branches, & &1.leaves)

    %{
      key: "lane:#{lane}",
      kind: :lane,
      eyebrow: "Uplift Factory · #{service.name} Lane",
      root_label: root_label,
      root_badge: "Verified Protocol",
      root_meta: root_meta,
      summary_line: service.promise,
      counts: %{
        total: length(leaves),
        queued: Enum.count(leaves, &(&1.state == :queued)),
        verified: Enum.count(leaves, &(&1.state in [:improved, :same])),
        flagged: Enum.count(leaves, &(&1.state == :worse)),
        findings: length(findings),
        deliverables: length(findings)
      },
      legend_labels: {"Queued", "Verified", "Gate Check"},
      branches: branches,
      findings: findings
    }
  end

  @doc "Builds a live order pipeline workbench for `/techtree/account/orders/:id` and `/techtree/track/:id`."
  @spec from_order(Order.t()) :: model()
  def from_order(%Order{} = order) do
    lane_name = Services.fetch!(order.lane).name
    lp = if is_map(order.live_progress), do: LiveTelemetry.strip_internal_keys(order.live_progress), else: %{}
    stage_rank = LiveTelemetry.stage_rank(order.state, lp)

    step = fn id, tag, label, needed_rank, detail ->
      state =
        cond do
          order.state in [:cancelled, :failed, :refused, :expired] and needed_rank == stage_rank ->
            :worse

          stage_rank > needed_rank ->
            :improved

          stage_rank == needed_rank ->
            :same

          true ->
            :queued
        end

      badge =
        case state do
          :improved -> "Completed"
          :same -> "In progress"
          :worse -> "Halted"
          :queued -> "Queued"
        end

      %{id: id, tag: tag, label: label, state: state, detail: detail, badge: badge}
    end

    baseline_detail =
      case lp["baseline_rate"] || lp["baseline_score"] do
        val when is_number(val) ->
          raw_pct = if val <= 1.0, do: val * 100.0, else: val * 1.0
          "Multi-repeat baseline measured: #{Format.fixed(Format.clamp_pct(raw_pct), 1)}%."

        _ ->
          "Multi-repeat baseline measured on your current setup."
      end

    uplift_detail =
      case {lp["attempt"], lp["max_attempts"], lp["best_rate"] || lp["best_score"]} do
        {a, m, best} when is_integer(a) and is_integer(m) and is_number(best) ->
          raw_pct = if best <= 1.0, do: best * 100.0, else: best * 1.0

          "Search round #{Format.int(a)} of #{Format.int(m)} · current best #{Format.fixed(Format.clamp_pct(raw_pct), 1)}%."

        {a, m, _} when is_integer(a) and is_integer(m) ->
          "Executing search round #{Format.int(a)} of #{Format.int(m)} inside cap."

        _ ->
          "Candidate revision or training run executed inside budget cap."
      end

    intake_leaves = [
      step.("intake-req", "REQ", "/order-request", 1, "Order submitted for #{lane_name} lane."),
      step.(
        "intake-mat",
        "MAT",
        "/materials-intake",
        2,
        if(order.material_sha256,
          do: "Archive attached (#{String.slice(order.material_sha256, 0, 12)}…)",
          else: "Upload workflow examples & baseline artifacts."
        )
      ),
      step.(
        "intake-quote",
        "CAP",
        "/fixed-cap-quote",
        3,
        "Scope, scoring metric, and upfront fixed cap confirmed."
      ),
      step.(
        "intake-pay",
        "PAY",
        "/authorization",
        4,
        if(order.paid_at,
          do: "Payment verified and cleared for execution.",
          else: "Awaiting payment authorization before compute begins."
        )
      )
    ]

    run_leaves = [
      step.(
        "run-split",
        "ENV",
        if(order.lane == :skills, do: "/initial-env-freeze", else: "/freeze-heldout"),
        7,
        if(order.lane == :skills,
          do: "SkillEvaluator audit + Initial Env split locked by frozen_final SHA-256.",
          else: "Working, choosing, and held-out splits frozen by digest."
        )
      ),
      step.(
        "run-base",
        "BAS",
        "/multi-repeat-base",
        9,
        baseline_detail
      ),
      step.(
        "run-uplift",
        "RUN",
        if(order.lane == :skills, do: "/gepa-and-skillopt", else: "/uplift-lever"),
        10,
        uplift_detail
      ),
      step.(
        "run-screen",
        "CHK",
        "/tamper-and-leak",
        11,
        "Screened for split overlap, protected-rule regressions, and scoring variance."
      )
    ]

    gate_leaves = [
      step.(
        "gate-final",
        "TST",
        "/held-out-final",
        12,
        "Blind final test on untouched frozen_final cases with identical target settings."
      ),
      step.(
        "gate-verdict",
        "VRD",
        if(order.lane == :skills, do: "/final-env-probes", else: "/honest-verdict"),
        13,
        if(order.lane == :skills,
          do: "Dual statistical gate + Final Env targeted boundary regression probes.",
          else: "Statistical significance & cost-per-successful-task check."
        )
      ),
      step.(
        "gate-pack",
        "PKG",
        "/sha256-package",
        14,
        if(order.lane == :skills,
          do: "Signed Skill + Initial/Final Env archive with rollback patch and local rerun.",
          else: "Signed deliverable archive with rollback kit and local rerun command."
        )
      ),
      step.(
        "gate-adopt",
        "ADP",
        "/adoption-report",
        15,
        "Team adoption plan & live production rollout tracking."
      )
    ]

    branches = [
      make_branch("intake", "01.intake-and-scope", intake_leaves),
      make_branch("execution", "02.baseline-and-uplift", run_leaves),
      make_branch("handover", "03.heldout-and-handover", gate_leaves)
    ]

    all_leaves = intake_leaves ++ run_leaves ++ gate_leaves

    findings = [
      %{
        id: "ord-scope",
        code: "S",
        tone: :warning,
        title:
          "Success bar locked: #{truncate(order.success || "Measured Task Success & Cost per Successful Task", 96)}",
        tooltip:
          "Success bar locked: #{order.success || "Measured Task Success & Cost per Successful Task"}",
        status: "Confirmed",
        chain_role: :source_a,
        deliverable_ref: "regents call techtree_orders_show (#{String.slice(order.id, 0, 8)}…)",
        deliverable_href: "#order-cli-title",
        external: false
      },
      %{
        id: "ord-verdict",
        code: "C",
        tone: :violet,
        title: "Current order state: #{human_order_state(order.state)} (#{lane_name} lane)",
        status: "Chained",
        chain_role: :chained,
        deliverable_ref:
          if(order.delivered_project_id,
            do: "Open delivered project →",
            else: "Status & milestones"
          ),
        deliverable_href:
          if(order.delivered_project_id,
            do: ~p"/techtree/account/projects/#{order.delivered_project_id}",
            else: "#order-status-title"
          ),
        external: false
      },
      %{
        id: "ord-materials",
        code: "M",
        tone: :accent,
        title:
          if(order.material_sha256,
            do: "Materials SHA-256 pinned (#{String.slice(order.material_sha256, 0, 16)}…)",
            else: "Materials archive slot ready for encrypted intake"
          ),
        status: if(order.material_sha256, do: "Confirmed", else: "Pending"),
        chain_role: :source_b,
        deliverable_ref: "Materials & runbook",
        deliverable_href: "#order-materials-title",
        external: false
      }
    ]

    %{
      key: "order:" <> order.id,
      kind: :order,
      eyebrow: "Active Uplift Order · #{lane_name}",
      root_label: order.title,
      root_badge: human_order_state(order.state),
      root_meta: "#{lane_name} · Order #{String.slice(order.id, 0, 8)}",
      summary_line: order.success || "Reproducible uplift run with 100% artifact ownership.",
      counts: %{
        total: length(all_leaves),
        queued: Enum.count(all_leaves, &(&1.state == :queued)),
        verified: Enum.count(all_leaves, &(&1.state in [:improved, :same])),
        flagged: Enum.count(all_leaves, &(&1.state == :worse)),
        findings: length(findings),
        deliverables: length(findings)
      },
      legend_labels: {"Queued", "Completed / Active", "Blocked"},
      branches: branches,
      findings: findings
    }
  end

  @doc "Builds a delivered project held-out case workbench for `/techtree/account/projects/:id`."
  @spec from_project(map()) :: model() | nil
  def from_project(%{manifest: %{"cases" => cases}} = project)
      when is_list(cases) and cases != [] do
    total = length(cases)

    {verified_total, flagged_total} =
      Enum.reduce(cases, {0, 0}, fn item, {ver, flg} ->
        orig = item["original_solved"] || 0
        sel = item["selected_solved"] || 0
        if sel < orig, do: {ver, flg + 1}, else: {ver + 1, flg}
      end)

    visible_cases = Enum.take(cases, @max_map_leaves)
    chunk_size = max(1, ceil(length(visible_cases) / 3))
    branch_names = ["final.slice-a", "final.slice-b", "final.slice-c"]

    branches =
      visible_cases
      |> Enum.chunk_every(chunk_size)
      |> Enum.with_index()
      |> Enum.map(fn {slice, idx} ->
        leaves =
          Enum.map(slice, fn item ->
            orig = item["original_solved"] || 0
            sel = item["selected_solved"] || 0
            rep = item["repeats"] || 1
            delta = sel - orig

            state =
              cond do
                delta > 0 -> :improved
                delta < 0 -> :worse
                true -> :same
              end

            tag =
              cond do
                delta > 0 -> "+#{delta}"
                delta < 0 -> "−#{-delta}"
                true -> "0"
              end

            %{
              id: to_string(item["id"]),
              tag: tag,
              label: "/" <> to_string(item["id"]),
              state: state,
              detail: "Before #{orig} of #{rep} → After #{sel} of #{rep}",
              badge:
                case state do
                  :improved -> "Improved #{tag}"
                  :worse -> "Worse #{tag}"
                  :same -> "Same (#{sel}/#{rep})"
                end
            }
          end)

        make_branch(
          "proj-branch-#{idx + 1}",
          Enum.at(branch_names, idx, "final.slice-#{idx + 1}"),
          leaves
        )
      end)

    summary = project.manifest["summary"] || %{}

    sha_short =
      if is_binary(project.package_sha256),
        do: String.slice(project.package_sha256, 0, 12) <> "…",
        else: "verified"

    findings = [
      %{
        id: "proj-goal",
        code: "S",
        tone: :warning,
        title:
          "Agreed success bar: #{truncate(project.manifest["success"] || "Held-out uplift verification", 92)}",
        tooltip:
          "Agreed success bar: #{project.manifest["success"] || "Held-out uplift verification"}",
        status: "Confirmed",
        chain_role: :source_a,
        deliverable_ref: "Project report",
        deliverable_href: "#project-verdict-title",
        external: false
      },
      %{
        id: "proj-verdict",
        code: "C",
        tone: :violet,
        title:
          "Delivered verdict: #{String.capitalize(to_string(project.verdict))} across #{Format.plural(total, "held-out case", "held-out cases")}",
        status: "Chained",
        chain_role: :chained,
        deliverable_ref: "Download package ↓",
        deliverable_href: ~p"/techtree/account/projects/#{project.id}/package",
        external: false
      },
      %{
        id: "proj-sha",
        code: "V",
        tone: :accent,
        title:
          proj_sha_finding_title(sha_short, summary, project.manifest["env_evolution"]),
        status: "Confirmed",
        chain_role: :source_b,
        deliverable_ref: "sha256:#{sha_short}",
        deliverable_href: "#project-download-title",
        external: false
      }
    ]

    %{
      key: "project:" <> to_string(project.id),
      kind: :project,
      eyebrow: "Delivered Uplift Package · #{Services.fetch!(project.line).name}",
      root_label: project.title,
      root_badge: String.capitalize(to_string(project.verdict)),
      root_meta:
        "#{Format.plural(total, "held-out case", "held-out cases")} · SHA-256 #{sha_short}",
      summary_line:
        project.manifest["success"] || "Verified final-test comparison and rollback package.",
      counts: %{
        total: total,
        queued: 0,
        verified: verified_total,
        flagged: flagged_total,
        findings: length(findings),
        deliverables: length(findings)
      },
      legend_labels: {"Queued", "Improved / Same", "Worse"},
      branches: branches,
      findings: findings
    }
  end

  def from_project(_project), do: nil

  attr :id, :string, required: true
  attr :model, :map, required: true
  attr :targets, :list, default: []
  attr :select_event, :string, default: nil
  attr :compact, :boolean, default: false

  @doc "Renders the full UImodel.mp4-style Uplift Process workbench."
  def workbench(assigns) do
    first_leaf =
      assigns.model.branches
      |> Enum.flat_map(& &1.leaves)
      |> List.first()

    assigns = assign(assigns, :first_leaf, first_leaf)

    ~H"""
    <div
      id={@id}
      class={["up-workbench", @compact && "up-workbench--compact"]}
      phx-hook="UpliftProcess"
      data-up-root
      data-up-tab="map"
      data-up-key={@model.key}
    >
      <div
        id={"#{@id}-gpu"}
        class="up-gpu"
        phx-hook="UpliftProcessField"
        phx-mounted={JS.ignore_attributes(["data-uplift-gpu-ready"])}
        aria-hidden="true"
      >
        <div class="up-gpu__still"></div>
        <canvas id={"#{@id}-canvas"} class="up-gpu__canvas" phx-update="ignore" data-uplift-canvas></canvas>
      </div>

      <div class="up-shell">
        <div
          :if={@targets != []}
          class="up-switcher"
          role="group"
          aria-label="Choose uplift run or lane"
        >
          <div class="up-switcher__group">
            <span class="up-switcher__label">Runs</span>
            <button
              :for={item <- Enum.filter(@targets, &(&1.group == :skill))}
              type="button"
              class="up-target-chip"
              aria-pressed={to_string(item.key == @model.key)}
              phx-click={@select_event}
              phx-value-target={item.key}
            >
              <span class="up-target-chip__name" title={item.label}>{item.label}</span>
              <span class="up-target-chip__meta">{item.meta}</span>
            </button>
          </div>
          <div class="up-switcher__group">
            <span class="up-switcher__label">Lanes</span>
            <button
              :for={item <- Enum.filter(@targets, &(&1.group == :lane))}
              type="button"
              class="up-target-chip up-target-chip--lane"
              aria-pressed={to_string(item.key == @model.key)}
              phx-click={@select_event}
              phx-value-target={item.key}
            >
              <span class="up-target-chip__name" title={item.label}>{item.label}</span>
              <span class="up-target-chip__meta">{item.meta}</span>
            </button>
          </div>
        </div>

        <header class="up-topbar">
          <div class="up-tabs" role="tablist" aria-label="Uplift process views" data-up-tablist>
            <span class="up-tabs__pill" aria-hidden="true" data-up-tab-pill></span>
            <button
              type="button"
              role="tab"
              id={"#{@id}-tab-map"}
              class="up-tab"
              aria-selected="true"
              aria-controls={"#{@id}-panel-map"}
              data-up-tab-btn="map"
            >
              <span>Uplift map</span>
              <span
                class="up-tab__count"
                data-up-tab-count="map"
                data-up-count-final={@model.counts.total}
              >
                {Format.int(@model.counts.total)}
              </span>
            </button>
            <button
              type="button"
              role="tab"
              id={"#{@id}-tab-findings"}
              class="up-tab"
              aria-selected="false"
              aria-controls={"#{@id}-panel-findings"}
              tabindex="-1"
              data-up-tab-btn="findings"
            >
              <span>Findings</span>
              <span
                class="up-tab__count"
                data-up-tab-count="findings"
                data-up-count-final={@model.counts.findings}
              >
                {@model.counts.findings}
              </span>
            </button>
            <button
              type="button"
              role="tab"
              id={"#{@id}-tab-deliverables"}
              class="up-tab"
              aria-selected="false"
              aria-controls={"#{@id}-panel-deliverables"}
              tabindex="-1"
              data-up-tab-btn="deliverables"
            >
              <span>Deliverables</span>
              <span
                class="up-tab__count"
                data-up-tab-count="deliverables"
                data-up-count-final={@model.counts.deliverables}
              >
                {@model.counts.deliverables}
              </span>
            </button>
          </div>

          <div class="up-topbar__actions">
            <button
              type="button"
              class="up-replay-btn"
              aria-pressed="false"
              data-up-replay
            >
              <Regent.Icons.icon name="play" class="up-replay-btn__icon" />
              <span data-up-replay-label>Replay process</span>
            </button>
          </div>
        </header>

        <div class="up-legend" aria-live="polite">
          <span class="up-legend__pill">
            <span class="up-dot up-dot--queued" aria-hidden="true"></span>
            <span>{elem(@model.legend_labels, 0)}</span>
            <strong data-up-legend="queued" data-up-count-final={@model.counts.queued}>
              {Format.int(@model.counts.queued)}
            </strong>
          </span>
          <span class="up-legend__pill">
            <span class="up-dot up-dot--improved" aria-hidden="true"></span>
            <span>{elem(@model.legend_labels, 1)}</span>
            <strong data-up-legend="improved" data-up-count-final={@model.counts.verified}>
              {Format.int(@model.counts.verified)}
            </strong>
          </span>
          <span class="up-legend__pill">
            <span class="up-dot up-dot--worse" aria-hidden="true"></span>
            <span>{elem(@model.legend_labels, 2)}</span>
            <strong data-up-legend="flagged" data-up-count-final={@model.counts.flagged}>
              {Format.int(@model.counts.flagged)}
            </strong>
          </span>
        </div>

        <%!-- VIEW 1: 3-column branching bezier Uplift Map --%>
        <div
          id={"#{@id}-panel-map"}
          role="tabpanel"
          aria-labelledby={"#{@id}-tab-map"}
          class="up-panel up-panel--map"
          data-up-panel="map"
        >
          <div class="up-tree" data-up-tree>
            <svg
              id={"#{@id}-wires"}
              class="up-tree__wires"
              aria-hidden="true"
              phx-update="ignore"
              data-up-wires
            ></svg>

            <div class="up-tree__root-col">
              <div class="up-root-card" data-up-root-node>
                <div class="up-root-card__head">
                  <span class="up-root-card__icon" aria-hidden="true">
                    <Regent.Icons.icon name="globe" />
                  </span>
                  <span class="up-root-card__title" title={@model.root_label}>
                    {@model.root_label}
                  </span>
                  <span class="up-verified-pill" data-up-verified>
                    <Regent.Icons.icon name="check" class="up-verified-pill__check" />
                    <span>{@model.root_badge}</span>
                  </span>
                </div>
                <p class="up-root-card__meta">{@model.root_meta}</p>
              </div>
            </div>

            <div class="up-tree__branches">
              <div :for={branch <- @model.branches} class="up-branch" data-up-branch>
                <div class="up-group-card" data-up-group-card>
                  <span class="up-group-card__name" title={branch.name}>{branch.name}</span>
                  <span
                    class="up-group-card__tallies"
                    aria-label={"#{branch.improved_count} verified, #{branch.flagged_count} flagged"}
                  >
                    <span class="up-mini-tally">
                      <span class="up-dot up-dot--improved" aria-hidden="true"></span>
                      {branch.improved_count}
                    </span>
                    <span :if={branch.flagged_count > 0} class="up-mini-tally">
                      <span class="up-dot up-dot--worse" aria-hidden="true"></span>
                      {branch.flagged_count}
                    </span>
                  </span>
                </div>

                <div class="up-leaf-grid">
                  <button
                    :for={leaf <- branch.leaves}
                    type="button"
                    class="up-leaf"
                    data-up-leaf
                    data-up-state={leaf.state}
                    data-up-leaf-id={leaf.id}
                    data-up-leaf-detail={leaf.detail}
                    data-up-leaf-badge={leaf.badge}
                    aria-pressed={to_string(@first_leaf != nil and leaf.id == @first_leaf.id)}
                    title={"#{leaf.id}: #{leaf.detail}"}
                  >
                    <span class="up-leaf__status" aria-hidden="true">
                      <span class="up-leaf__dot"></span>
                      <span class="up-leaf__runner">
                        <span class="up-leaf__runner-core"></span>
                      </span>
                    </span>
                    <span class="up-leaf__tag">{leaf.tag}</span>
                    <span class="up-leaf__label">{leaf.label}</span>
                  </button>
                </div>
              </div>
            </div>
          </div>

          <div :if={@first_leaf} class="up-inspector" data-up-inspector aria-live="polite">
            <span class="up-inspector__eyebrow">{@model.eyebrow}</span>
            <code class="up-inspector__id" data-up-insp-id title={@first_leaf.id}>
              {@first_leaf.id}
            </code>
            <span class="up-inspector__detail" data-up-insp-detail>{@first_leaf.detail}</span>
            <span class="up-inspector__badge" data-up-insp-badge data-up-state={@first_leaf.state}>
              {@first_leaf.badge}
            </span>
          </div>
        </div>

        <%!-- VIEW 2: Stacked Confirmed Findings & Compound Chain Bracket --%>
        <div
          id={"#{@id}-panel-findings"}
          role="tabpanel"
          aria-labelledby={"#{@id}-tab-findings"}
          class="up-panel up-panel--stack"
          hidden
          data-up-panel="findings"
        >
          <div class="up-stack-bar">
            <p class="up-stack-bar__note">{@model.summary_line}</p>
            <button
              type="button"
              class="up-chain-btn"
              aria-pressed="false"
              data-up-chain-toggle
            >
              <Regent.Icons.icon name="link-2" class="up-chain-btn__icon" />
              <span>Spotlight chain</span>
            </button>
          </div>

          <div class="up-findings-wrap" data-up-findings-list>
            <svg
              id={"#{@id}-chain-svg"}
              class="up-chain-bracket"
              aria-hidden="true"
              phx-update="ignore"
              data-up-chain-svg
            ></svg>

            <ol class="up-stack">
              <li
                :for={finding <- @model.findings}
                id={"#{@id}-#{finding.id}"}
                class="up-row"
                data-up-finding
                data-layout-id={"#{@id}-#{finding.id}"}
                data-up-chain-role={chain_role_attr(finding.chain_role)}
              >
                <span class={["up-sev", "up-sev--#{finding.tone}"]} aria-hidden="true">
                  {finding.code}
                </span>
                <span class="up-row__title" title={Map.get(finding, :tooltip, finding.title)}>
                  {finding.title}
                </span>
                <span
                  class={[
                    "up-status-pill",
                    finding.chain_role == :chained && "up-status-pill--chained"
                  ]}
                  data-up-chain-badge={finding.chain_role == :chained}
                >
                  <Regent.Icons.icon
                    :if={finding.chain_role == :chained}
                    name="link-2"
                    class="up-status-pill__icon"
                  />
                  {finding.status}
                </span>
              </li>
            </ol>
          </div>
        </div>

        <%!-- VIEW 3: Stamped Deliverables & Verified Artifacts --%>
        <div
          id={"#{@id}-panel-deliverables"}
          role="tabpanel"
          aria-labelledby={"#{@id}-tab-deliverables"}
          class="up-panel up-panel--stack"
          hidden
          data-up-panel="deliverables"
        >
          <div class="up-stack-bar">
            <p class="up-stack-bar__note">
              Every verified finding maps directly to an inspectable artifact, held-out report, or reproducible command.
            </p>
          </div>

          <ol class="up-stack">
            <li :for={finding <- @model.findings} class="up-row up-row--deliverable">
              <span class={["up-sev", "up-sev--#{finding.tone}"]} aria-hidden="true">
                {finding.code}
              </span>
              <span class="up-row__title">{finding.title}</span>
              <span class={[
                "up-status-pill",
                finding.chain_role == :chained && "up-status-pill--chained"
              ]}>
                {finding.status}
              </span>
              <span
                class="up-deliverable-stamp"
                data-up-deliverable-stamp
                title={finding.deliverable_ref}
              >
                <Regent.Icons.icon name="git-pull-request" class="up-deliverable-stamp__icon" />
                <a
                  :if={finding.deliverable_href && finding.external}
                  href={finding.deliverable_href}
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  {finding.deliverable_ref} <span aria-hidden="true">↗</span>
                </a>
                <a
                  :if={finding.deliverable_href && !finding.external}
                  href={finding.deliverable_href}
                >
                  {finding.deliverable_ref}
                </a>
                <span :if={!finding.deliverable_href}>{finding.deliverable_ref}</span>
              </span>
            </li>
          </ol>
        </div>
      </div>
    </div>
    """
  end

  defp make_branch(id, name, leaves) do
    %{
      id: id,
      name: name,
      improved_count: Enum.count(leaves, &(&1.state in [:improved, :same])),
      flagged_count: Enum.count(leaves, &(&1.state == :worse)),
      leaves: leaves
    }
  end

  defp chain_role_attr(:source_a), do: "source-a"
  defp chain_role_attr(:chained), do: "chained"
  defp chain_role_attr(:source_b), do: "source-b"
  defp chain_role_attr(_), do: nil

  defp short_slug(slug) do
    slug
    |> String.replace(~r/-v2-nemotron-.*$/, "")
    |> String.replace(~r/-nemotron-.*$/, "")
  end

  defp truncate(str, max) when is_binary(str) and byte_size(str) > max do
    String.slice(str, 0, max - 1) <> "…"
  end

  defp truncate(str, _max), do: str

  defp human_order_state(:requested), do: "Requested"
  defp human_order_state(:checking), do: "Checking"
  defp human_order_state(:quoted), do: "Quoted"
  defp human_order_state(:accepted), do: "Accepted"
  defp human_order_state(:awaiting_payment), do: "Awaiting payment"
  defp human_order_state(:paid), do: "Paid"
  defp human_order_state(:running), do: "Running"
  defp human_order_state(:review), do: "In review"
  defp human_order_state(:awaiting_decision), do: "Awaiting decision"
  defp human_order_state(:delivered), do: "Delivered"

  defp human_order_state(other),
    do: other |> to_string() |> String.replace("_", " ") |> String.capitalize()

  defp proj_sha_finding_title(sha_short, summary, %{"frozen_final_untouched" => true} = env) do
    probes = env["regression_probes_added"] || 0
    pass_txt = if summary["pass_bar_met"], do: "Pass bar met", else: "Full evidence archived"

    "SHA-256 pinned (#{sha_short}) · Initial → Final Env (+#{probes} probes, frozen_final untouched) · #{pass_txt}"
  end

  defp proj_sha_finding_title(sha_short, summary, _env) do
    "Immutable SHA-256 package checksum pinned (#{sha_short}) · #{if summary["pass_bar_met"], do: "Pass bar met", else: "Full evidence archived"}"
  end

  defp lane_spec(:skills) do
    {
      "workflow.skill-and-env-uplift",
      "Skill2Env + SkillEvaluator · GEPA Pareto + SkillOpt · Initial Env → Final Env",
      [
        make_branch("sk-intake", "01.initial-env-baseline", [
          leaf(
            "sk-lint",
            "AUD",
            "/skill-evaluator",
            :improved,
            "Audit SKILL.md offline with NVIDIA SkillEvaluator before spending compute.",
            "Screened"
          ),
          leaf(
            "sk-examples",
            "ENV",
            "/skill2env-initial",
            :improved,
            "Ingest supplied cases, Repo2RLEnv repos, or NeMo-Relay traces—or synthesize Initial Env via Skill2Env.",
            "Initial Env"
          ),
          leaf(
            "sk-split",
            "SPL",
            "/freeze-final-sha256",
            :improved,
            "Qualify oracle=1.0 / no-op=0.0 and lock working, selection, and frozen_final splits by SHA-256.",
            "Locked"
          ),
          leaf(
            "sk-base",
            "BAS",
            "/three-arm-baseline",
            :improved,
            "Measure No-Skill and Original Skill directly on the customer's declared target model & effort.",
            "Measured"
          )
        ]),
        make_branch("sk-tune", "02.gepa-and-skillopt", [
          leaf(
            "sk-gepa",
            "GPA",
            "/gepa-pareto-search",
            :improved,
            "Reflective Pareto frontier search over working-split failure trajectories.",
            "Primary"
          ),
          leaf(
            "sk-opt",
            "OPT",
            "/skillopt-patches",
            :improved,
            "Bounded patch mutations with leave-one-out protected-rule regression guards.",
            "Guarded"
          ),
          leaf(
            "sk-choose",
            "SEL",
            "/selection-split-gate",
            :improved,
            "Gate every candidate on untouched selection cases before touching frozen_final.",
            "Winner picked"
          ),
          leaf(
            "sk-cross",
            "REG",
            "/protected-rule-check",
            :worse,
            "Block text-space catastrophic forgetting and cross-model regressions.",
            "Gate check"
          )
        ]),
        make_branch("sk-final", "03.final-env-handover", [
          leaf(
            "sk-blind",
            "TST",
            "/blind-frozen-final",
            :improved,
            "Single blind proof on untouched frozen_final with identical target model & effort.",
            "Untouched"
          ),
          leaf(
            "sk-odds",
            "SIG",
            "/dual-stat-gate",
            :improved,
            "Verify paired permutation + McNemar/CMH significance and zero regressions.",
            "Verified"
          ),
          leaf(
            "sk-fenv",
            "PRB",
            "/final-env-probes",
            :improved,
            "Co-evolve Final Env by appending targeted boundary regression probes alongside frozen_final.",
            "Final Env"
          ),
          leaf(
            "sk-diff",
            "PKG",
            "/skill-env-kit",
            :improved,
            "Deliver SKILL.md, SKILL.md.patch, env/initial/, env/final/, ADOPTION.md, and one-command rerun.",
            "Packaged"
          )
        ])
      ],
      [
        %{
          id: "sk-f1",
          code: "E",
          tone: :warning,
          title:
            "Initial Env locks oracle=1.0 / no-op=0.0 tasks and pins frozen_final SHA-256 before any Skill edit",
          status: "Confirmed",
          chain_role: :source_a,
          deliverable_ref: "Skills lane spec",
          deliverable_href: ~p"/techtree/services/skills",
          external: false
        },
        %{
          id: "sk-f2",
          code: "C",
          tone: :violet,
          title:
            "GEPA Pareto + bounded SkillOpt patches clear blind frozen_final gate on the declared target model",
          status: "Chained",
          chain_role: :chained,
          deliverable_ref: "Published proofs",
          deliverable_href: ~p"/techtree/results",
          external: false
        },
        %{
          id: "sk-f3",
          code: "R",
          tone: :accent,
          title:
            "100% artifact ownership: revised SKILL.md, patch, coupled Initial Env → Final Env probes, and rollback kit",
          status: "Confirmed",
          chain_role: :source_b,
          deliverable_ref: "skill-uplifts/ (GitHub)",
          deliverable_href: "https://github.com/regents-ai/techtree/tree/main/skill-uplifts",
          external: true
        }
      ]
    }
  end

  defp lane_spec(:evals) do
    {
      "workflow.verifiers-eval",
      "Multi-repeat Verifiers · AutoFA variance · NeMo-Relay screen",
      [
        make_branch("ev-intake", "01.rubric-and-cases", [
          leaf(
            "ev-trace",
            "LOG",
            "/prod-failure-logs",
            :improved,
            "Convert production tickets & failures into deterministic tasks.",
            "Ingested"
          ),
          leaf(
            "ev-split",
            "SPL",
            "/disjoint-splits",
            :improved,
            "Enforce disjoint train/val/held-out digest separation.",
            "Locked"
          ),
          leaf(
            "ev-oracle",
            "ORC",
            "/oracle-check-1.0",
            :improved,
            "Verify golden oracle achieves 1.0 on every task.",
            "1.0 verified"
          ),
          leaf(
            "ev-nop",
            "NOP",
            "/nop-baseline-0.0",
            :improved,
            "Verify empty no-op baseline scores strictly 0.0.",
            "0.0 verified"
          )
        ]),
        make_branch("ev-audit", "02.tamper-and-variance", [
          leaf(
            "ev-autofa",
            "AFA",
            "/autofa-audit",
            :improved,
            "Screen rubric for false positives and brittle regex matches.",
            "Screened"
          ),
          leaf(
            "ev-relay",
            "RLY",
            "/nemo-relay-screen",
            :worse,
            "Probe grader against prompt-injection & reward-hacking payloads.",
            "Hardened"
          ),
          leaf(
            "ev-var",
            "VAR",
            "/repeat-variance",
            :improved,
            "Measure pass@1 / pass^k spread across repeated trials.",
            "Calibrated"
          ),
          leaf(
            "ev-cost",
            "CST",
            "/cost-per-success",
            :improved,
            "Compute token and latency cost per verified solved task.",
            "Tracked"
          )
        ]),
        make_branch("ev-ship", "03.ci-and-handover", [
          leaf(
            "ev-vf",
            "VER",
            "/verifiers-suite",
            :improved,
            "Native Prime Intellect Verifiers package ready for CI.",
            "Packaged"
          ),
          leaf(
            "ev-ci",
            "CIG",
            "/release-gate-cmd",
            :improved,
            "Single CLI command gates model, prompt, and Skill changes.",
            "CI ready"
          ),
          leaf(
            "ev-report",
            "RPT",
            "/eval-audit-md",
            :improved,
            "Written report of baseline scores, failure taxonomy, and caveats.",
            "Delivered"
          )
        ])
      ],
      [
        %{
          id: "ev-f1",
          code: "E",
          tone: :warning,
          title: "Oracle = 1.0 and NOP = 0.0 checks eliminate broken graders before scoring",
          status: "Confirmed",
          chain_role: :source_a,
          deliverable_ref: "Evals lane spec",
          deliverable_href: ~p"/techtree/services/evals",
          external: false
        },
        %{
          id: "ev-f2",
          code: "C",
          tone: :violet,
          title:
            "Tamper-screened Verifiers suite establishes a trustworthy release & training gate",
          status: "Chained",
          chain_role: :chained,
          deliverable_ref: "Factory guide",
          deliverable_href: ~p"/techtree/docs/factory",
          external: false
        },
        %{
          id: "ev-f3",
          code: "G",
          tone: :error,
          title: "AutoFA & NeMo-Relay catches prompt-injection grading leaks early",
          status: "Confirmed",
          chain_role: :source_b,
          deliverable_ref: "Trust boundaries",
          deliverable_href: ~p"/docs/trust-boundaries",
          external: false
        }
      ]
    }
  end

  defp lane_spec(:environments) do
    {
      "workflow.sealed-env",
      "Harbor / Verifiers Docker · network_mode=none · Anti-cheat",
      [
        make_branch("en-seal", "01.container-seal", [
          leaf(
            "en-img",
            "IMG",
            "/pinned-base-sha",
            :improved,
            "Pin container base digest and deterministic toolchain.",
            "Pinned"
          ),
          leaf(
            "en-net",
            "NET",
            "/network-mode-none",
            :improved,
            "Execute every rollout with zero outbound network access.",
            "Offline"
          ),
          leaf(
            "en-git",
            "GIT",
            "/scrub-git-history",
            :worse,
            "Strip future commits and solution leaks from git history.",
            "Leak check"
          ),
          leaf(
            "en-seed",
            "DET",
            "/deterministic-run",
            :improved,
            "Verify deterministic grader outputs across repeated runs.",
            "Verified"
          )
        ]),
        make_branch("en-verify", "02.harbor-screening", [
          leaf(
            "en-oracle",
            "ORC",
            "/oracle-1.0-pass",
            :improved,
            "Reference patch solves 100% of container assertions.",
            "1.0"
          ),
          leaf(
            "en-nop",
            "NOP",
            "/nop-0.0-fail",
            :improved,
            "Unmodified repo fails 100% of container assertions.",
            "0.0"
          ),
          leaf(
            "en-hack",
            "HCK",
            "/reward-hack-probe",
            :worse,
            "Test that modifying test files or env vars cannot spoof score.",
            "Hardened"
          ),
          leaf(
            "en-res",
            "CPU",
            "/timeout-and-oom",
            :improved,
            "Enforce per-rollout CPU, memory, and wall-clock caps.",
            "Bounded"
          )
        ]),
        make_branch("en-ship", "03.factory-ready", [
          leaf(
            "en-vf",
            "HBR",
            "/harbor-verifiers",
            :improved,
            "Export clean Harbor & Verifiers compatible task bundle.",
            "Exported"
          ),
          leaf(
            "en-rl",
            "RLR",
            "/prime-rl-rollout",
            :improved,
            "Ready for single- and multi-turn verifier-reward RL.",
            "RL ready"
          ),
          leaf(
            "en-doc",
            "RUN",
            "/local-docker-cmd",
            :improved,
            "One local command builds, runs, and verifies every container.",
            "Handed over"
          )
        ])
      ],
      [
        %{
          id: "en-f1",
          code: "E",
          tone: :warning,
          title:
            "Sealed network_mode=none Docker tasks block web lookups and git-history shortcuts",
          status: "Confirmed",
          chain_role: :source_a,
          deliverable_ref: "Environments spec",
          deliverable_href: ~p"/techtree/services/environments",
          external: false
        },
        %{
          id: "en-f2",
          code: "C",
          tone: :violet,
          title:
            "Anti-cheat verified environments produce clean RL reward signals without collapse",
          status: "Chained",
          chain_role: :chained,
          deliverable_ref: "Prime Intellect brief",
          deliverable_href: ~p"/techtree/building-on-primeintellect",
          external: false
        },
        %{
          id: "en-f3",
          code: "V",
          tone: :accent,
          title: "Oracle = 1.0 / NOP = 0.0 parity proved across every task before GPU spend",
          status: "Confirmed",
          chain_role: :source_b,
          deliverable_ref: "16,126-trial proof",
          deliverable_href: ~p"/techtree/blog/uplift-factory-four-lanes-proof",
          external: false
        }
      ]
    }
  end

  defp lane_spec(:models) do
    {
      "workflow.open-weight-lora",
      "3B–14B PEFT LoRA · SFT / Distill / prime-rl · vLLM serve/",
      [
        make_branch("md-data", "01.split-and-distill", [
          leaf(
            "md-dig",
            "DIG",
            "/digest-isolation",
            :improved,
            "Verify zero train/val/held-out overlap by content digest.",
            "Disjoint"
          ),
          leaf(
            "md-base",
            "BAS",
            "/teacher-vs-student",
            :improved,
            "Benchmark 32B-Thinking teacher vs 4B/14B student baseline.",
            "Measured"
          ),
          leaf(
            "md-tra",
            "TRJ",
            "/verified-rollouts",
            :improved,
            "Retain only verifier-passing trajectories for distillation.",
            "Filtered"
          ),
          leaf(
            "md-tok",
            "TOK",
            "/prompt-alignment",
            :improved,
            "Lock exact chat template and tool schema across train & serve.",
            "Aligned"
          )
        ]),
        make_branch("md-train", "02.lora-and-rl", [
          leaf(
            "md-sft",
            "SFT",
            "/peft-lora-sft",
            :improved,
            "Train compact PEFT LoRA adapter on pinned open weights.",
            "Converged"
          ),
          leaf(
            "md-rl",
            "PRL",
            "/multi-turn-prime-rl",
            :improved,
            "Optimize multi-turn tool use directly against sealed verifiers.",
            "7.5× lift"
          ),
          leaf(
            "md-mrg",
            "MRG",
            "/merge-soundness",
            :worse,
            "Confirm merged weights match adapter score within tolerance.",
            "Soundness gate"
          ),
          leaf(
            "md-lat",
            "LAT",
            "/speed-and-tokens",
            :improved,
            "Measure 11–23× speed and 12–29× token savings on single L4.",
            "Benchmarked"
          )
        ]),
        make_branch("md-serve", "03.weights-and-serve", [
          leaf(
            "md-vllm",
            "VLM",
            "/serve-vllm-yaml",
            :improved,
            "Bundled serve/ configs for self-hosted vLLM or Prime Intellect.",
            "Zero rewrite"
          ),
          leaf(
            "md-sha",
            "SHA",
            "/weights-checksum",
            :improved,
            "Immutable SHA-256 artifact manifest & rollback checkpoint.",
            "Signed"
          ),
          leaf(
            "md-repro",
            "CLI",
            "/recipe-and-rerun",
            :improved,
            "Native prime-rl recipe + one local held-out verification command.",
            "100% owned"
          )
        ])
      ],
      [
        %{
          id: "md-f1",
          code: "M",
          tone: :warning,
          title: "Digest-isolated splits guarantee held-out test cases never enter SFT or RL",
          status: "Confirmed",
          chain_role: :source_a,
          deliverable_ref: "Models lane spec",
          deliverable_href: ~p"/techtree/services/models",
          external: false
        },
        %{
          id: "md-f2",
          code: "C",
          tone: :violet,
          title:
            "4B & 14B specialists beat 32B-Thinking up to 91.2%–98.4% (11–23× faster, 12–29× fewer tokens)",
          status: "Chained",
          chain_role: :chained,
          deliverable_ref: "Campaign 4 receipts",
          deliverable_href: ~p"/techtree/results",
          external: false
        },
        %{
          id: "md-f3",
          code: "R",
          tone: :accent,
          title:
            "Multi-turn prime-rl lifted 4B tool-using coding/ops 7.5× on unseen episodes (p = 2.97e-04)",
          status: "Confirmed",
          chain_role: :source_b,
          deliverable_ref: "NVIDIA brief",
          deliverable_href: ~p"/techtree/building-on-nvidia",
          external: false
        }
      ]
    }
  end

  defp leaf(id, tag, label, state, detail, badge) do
    %{id: id, tag: tag, label: label, state: state, detail: detail, badge: badge}
  end
end
