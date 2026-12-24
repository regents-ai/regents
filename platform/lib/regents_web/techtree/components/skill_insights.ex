defmodule RegentsWeb.Techtree.Components.SkillInsights do
  @moduledoc """
  Shared live and post-delivery Skill Uplift insight panels rendered across:
  - `/techtree/account/orders/:id` (`OrdersLive`)
  - `/techtree/track/:id` (`OrderTrackLive`)
  - `/techtree/account/projects/:id` (`ProjectsLive`)

  Follows Techtree's restrained neutral palette, tabular numerals, and single
  chart accent (`--color-chart-line`), keeping comparison deltas in plain
  secondary text and never exposing internal compute-unit or COGS keys.
  """

  use RegentsWeb, :html

  alias Regent.Primitives
  alias Regents.Techtree.Factory.LiveTelemetry
  alias RegentsWeb.Techtree.{CoreComponents, Format}

  @rounds_preview_limit 25
  @tags_visible_limit 4
  @cases_page_size 25

  # ---------------------------------------------------------------------------
  # 1. Live Search Telemetry & Score-vs-Round Plateau Curve (#2)
  # ---------------------------------------------------------------------------

  attr :order, :map, required: true
  attr :id_prefix, :string, default: "order"

  def live_telemetry_panel(assigns) do
    lp = LiveTelemetry.strip_internal_keys(assigns.order.live_progress || %{})
    summary = LiveTelemetry.summary(assigns.order.state, lp)
    chart = LiveTelemetry.chart_series(lp)
    rounds = if is_list(lp["rounds"]), do: lp["rounds"], else: []

    progress_percent = round(Format.clamp_pct(summary.progress_percent))
    {visible_rounds, extra_rounds} = Enum.split(rounds, @rounds_preview_limit)

    assigns =
      assign(assigns,
        lp: lp,
        summary: summary,
        progress_percent: progress_percent,
        chart: chart,
        rounds: rounds,
        visible_rounds: visible_rounds,
        extra_rounds: extra_rounds,
        has_telemetry?:
          is_number(summary.baseline_rate) or is_number(summary.best_rate) or
            is_integer(summary.attempt) or chart != nil or
            (is_binary(lp["stage"]) and lp["stage"] != "")
      )

    ~H"""
    <div :if={@has_telemetry?} id={"#{@id_prefix}-live-telemetry"} class="skill-telemetry">
      <div class="skill-telemetry__bar" aria-label="Pipeline progress">
        <div class="skill-telemetry__bar-head">
          <span class="skill-telemetry__stage">{human_stage(@summary.stage)}</span>
          <span class="skill-telemetry__pct">{@progress_percent}%</span>
        </div>
        <div
          class="skill-telemetry__track"
          role="progressbar"
          aria-valuenow={@progress_percent}
          aria-valuemin="0"
          aria-valuemax="100"
          aria-label="Uplift pipeline completion"
        >
          <span
            class="skill-telemetry__fill"
            style={"inline-size: #{@progress_percent}%"}
          />
        </div>
      </div>

      <dl class="project-facts project-facts--row skill-telemetry__kpis">
        <div>
          <dt>Baseline</dt>
          <dd>{format_rate(@summary.baseline_rate, @summary.baseline_score)}</dd>
        </div>
        <div>
          <dt>Current best</dt>
          <dd>
            {format_rate(@summary.best_rate, @summary.best_score)}
            <span
              :if={is_number(@summary.baseline_rate) and is_number(@summary.best_rate)}
              class="project-note"
            >
              {format_pp_delta(@summary.best_rate - @summary.baseline_rate)}
            </span>
          </dd>
        </div>
        <div>
          <dt>Search rounds</dt>
          <dd>{format_rounds(@summary.attempt, @summary.max_attempts, @summary.rounds_completed)}</dd>
        </div>
        <div>
          <dt>Elapsed</dt>
          <dd>{format_elapsed(@summary.elapsed_seconds)}</dd>
        </div>
      </dl>

      <dl
        :if={is_map(@summary.three_arm_scores)}
        id={"#{@id_prefix}-three-arm-scores"}
        class="project-facts project-facts--row"
      >
        <div :if={is_number(@summary.three_arm_scores["no_skill"])}>
          <dt>No Skill</dt>
          <dd>{format_rate(@summary.three_arm_scores["no_skill"], nil)}</dd>
        </div>
        <div :if={is_number(@summary.three_arm_scores["original"])}>
          <dt>Original Skill</dt>
          <dd>{format_rate(@summary.three_arm_scores["original"], nil)}</dd>
        </div>
        <div :if={is_number(@summary.three_arm_scores["selected"])}>
          <dt>Selected Skill</dt>
          <dd>{format_rate(@summary.three_arm_scores["selected"], nil)}</dd>
        </div>
        <div :if={is_binary(@summary.detailed_verdict)}>
          <dt>Verdict</dt>
          <dd>{human_verdict(@summary.detailed_verdict)}</dd>
        </div>
      </dl>

      <div :if={@chart} id={"#{@id_prefix}-plateau-chart"} class="skill-chart">
        <div class="skill-chart__head">
          <div>
            <h3 class="skill-chart__title">Search curve &amp; plateau telemetry</h3>
            <p class="project-note">
              Working-split score across search rounds
              <span :if={@chart.peak_round > 0}>
                · peak reached on round {Format.int(@chart.peak_round)} ({Format.fixed(
                  Format.clamp_pct(@chart.peak_pct),
                  1
                )}%)
              </span>
            </p>
          </div>
          <span :if={@chart.stop_label} class="skill-chart__stop">
            {@chart.stop_label}
          </span>
        </div>

        <svg
          class="skill-chart__svg"
          viewBox={"0 0 #{@chart.width} #{@chart.height}"}
          role="img"
          aria-label={"Score progression across #{Format.plural(@chart.rounds_count, "search round", "search rounds")}, peaking at #{Format.fixed(Format.clamp_pct(@chart.peak_pct), 1)}%"}
        >
          <line
            x1={@chart.pad_x}
            y1="14"
            x2={@chart.width - @chart.pad_x}
            y2="14"
            class="skill-chart__grid"
          />
          <line
            x1={@chart.pad_x}
            y1="75"
            x2={@chart.width - @chart.pad_x}
            y2="75"
            class="skill-chart__grid"
          />
          <line
            x1={@chart.pad_x}
            y1={@chart.bottom_y}
            x2={@chart.width - @chart.pad_x}
            y2={@chart.bottom_y}
            class="skill-chart__axis"
          />
          <line
            :if={@chart.baseline_y}
            x1={@chart.pad_x}
            y1={@chart.baseline_y}
            x2={@chart.width - @chart.pad_x}
            y2={@chart.baseline_y}
            class="skill-chart__baseline"
          />
          <polygon points={@chart.area_polygon} class="skill-chart__area" />
          <polyline points={@chart.best_polyline} class="skill-chart__line" />
          <circle
            :for={pt <- @chart.coords}
            cx={pt.x}
            cy={pt.y_work}
            r={if pt.kept, do: "4", else: "3"}
            class={
              if pt.kept, do: "skill-chart__dot skill-chart__dot--kept", else: "skill-chart__dot"
            }
          >
            <title>
              Round {Format.int(pt.round)} ({pt.family || "trial"}): working {Format.fixed(
                Format.clamp_pct(pt.working_pct),
                1
              )}%, best {Format.fixed(Format.clamp_pct(pt.best_pct), 1)}%
            </title>
          </circle>
          <circle
            :if={@chart.peak_round > 0}
            cx={@chart.peak_x}
            cy={@chart.peak_y}
            r="6"
            class="skill-chart__peak"
          >
            <title>
              Peak round {Format.int(@chart.peak_round)}: {Format.fixed(
                Format.clamp_pct(@chart.peak_pct),
                1
              )}%
            </title>
          </circle>
          <text x="4" y="18" class="skill-chart__label">100%</text>
          <text x="8" y="79" class="skill-chart__label">50%</text>
          <text x="14" y={@chart.bottom_y + 3} class="skill-chart__label">0%</text>
          <text
            :for={pt <- label_ticks(@chart.coords)}
            x={pt.x}
            y={@chart.height - 5}
            text-anchor="middle"
            class="skill-chart__label"
          >
            {if pt.round == 0, do: "Base", else: "R#{pt.round}"}
          </text>
        </svg>

        <details :if={@rounds != []} class="skill-chart__details">
          <summary>Round-by-round breakdown ({Format.int(length(@rounds))})</summary>
          <p :if={@extra_rounds != []} class="project-note">
            Showing first {Format.int(length(@visible_rounds))} of {Format.plural(
              length(@rounds),
              "round",
              "rounds"
            )}.
          </p>
          <div class="project-table" tabindex="0">
            <table>
              <thead>
                <tr>
                  <th scope="col">Round</th>
                  <th scope="col">Strategy</th>
                  <th scope="col">Working</th>
                  <th scope="col">Best</th>
                  <th scope="col">Lift</th>
                  <th scope="col">Outcome</th>
                </tr>
              </thead>
              <tbody>
                <tr :for={r <- @visible_rounds}>
                  <th scope="row">R{r["round"]}</th>
                  <td>{r["family"] || r["variant"] || "candidate"}</td>
                  <td class="project-table__num">
                    {format_rate(r["working_rate"], r["working_score"])}
                  </td>
                  <td class="project-table__num">{format_rate(r["best_working_rate"], nil)}</td>
                  <td class="project-table__num">{format_signed_pp(r["cumulative_gain_pp"])}</td>
                  <td>{round_outcome(r)}</td>
                </tr>
              </tbody>
            </table>
          </div>
          <details :if={@extra_rounds != []} class="skill-chart__details">
            <summary>
              Show remaining {Format.plural(length(@extra_rounds), "round", "rounds")}
            </summary>
            <div class="project-table" tabindex="0">
              <table>
                <thead>
                  <tr>
                    <th scope="col">Round</th>
                    <th scope="col">Strategy</th>
                    <th scope="col">Working</th>
                    <th scope="col">Best</th>
                    <th scope="col">Lift</th>
                    <th scope="col">Outcome</th>
                  </tr>
                </thead>
                <tbody>
                  <tr :for={r <- @extra_rounds}>
                    <th scope="row">R{r["round"]}</th>
                    <td>{r["family"] || r["variant"] || "candidate"}</td>
                    <td class="project-table__num">
                      {format_rate(r["working_rate"], r["working_score"])}
                    </td>
                    <td class="project-table__num">{format_rate(r["best_working_rate"], nil)}</td>
                    <td class="project-table__num">{format_signed_pp(r["cumulative_gain_pp"])}</td>
                    <td>{round_outcome(r)}</td>
                  </tr>
                </tbody>
              </table>
            </div>
          </details>
        </details>
      </div>
    </div>
    """
  end

  # ---------------------------------------------------------------------------
  # 2. Upfront Zero-CU Preflight, Target-Model Proof & Power Meter (#5)
  # ---------------------------------------------------------------------------

  attr :preflight, :map, required: true
  attr :lane, :atom, default: :skills
  attr :id, :string, default: "order-preflight-card"

  def preflight_contract_card(assigns) do
    split = assigns.preflight[:split]
    vc = assigns.preflight[:verifier_checks] || %{}

    assigns =
      assign(assigns,
        split: split,
        split_pcts: split_percentages(split),
        vc: vc,
        has_verifiers?:
          is_boolean(vc[:oracle_ok]) or is_boolean(vc[:nop_ok]) or is_boolean(vc[:leakage_ok])
      )

    ~H"""
    <section
      :if={@lane == :skills}
      id={@id}
      class="account-panel account-details skill-preflight"
      aria-labelledby={"#{@id}-title"}
    >
      <div class="project-verdict__head">
        <h2 id={"#{@id}-title"}>Run contract &amp; preflight</h2>
        <Primitives.status tone={power_tone(@preflight.power_tier)}>
          {@preflight.power_label}
        </Primitives.status>
      </div>

      <Primitives.notice
        :if={@preflight.underpowered}
        id={"#{@id}-power-warning"}
        tone="warning"
      >
        <strong>Low statistical power:</strong> {@preflight.power_note}
      </Primitives.notice>

      <Primitives.notice
        :if={
          @preflight.model_parity == "mismatch" and
            @preflight.resolved_model != @preflight.active_model
        }
        id={"#{@id}-model-mismatch"}
        tone="warning"
      >
        <strong>Target model mismatch detected:</strong>
        Requested <code>{@preflight.resolved_model}</code>, but runner reported <code>{@preflight.active_model}</code>.
      </Primitives.notice>

      <Primitives.notice
        :if={@preflight.max_length_ok == false}
        id={"#{@id}-truncation-warning"}
        tone="warning"
      >
        <strong>Context length warning:</strong>
        <code>SKILL.md</code>
        is ~{Format.plural(@preflight.skill_tokens_est, "token", "tokens")} (over {Format.int(
          @preflight.max_safe_skill_tokens
        )} recommended), which risks prompt truncation on smaller context windows.
      </Primitives.notice>

      <dl class="project-facts project-facts--row">
        <div>
          <dt>Requested target model</dt>
          <dd>
            <code>{@preflight.resolved_model}</code>
            <span :if={is_binary(@preflight[:target_effort])} class="project-note">
              · {@preflight[:target_effort]} effort
            </span>
            <span class="project-note">
              ({eval_mode_label(@preflight[:evaluation_mode], @preflight.recommended_gpu)})
            </span>
          </dd>
        </div>
        <div>
          <dt>Model parity</dt>
          <dd>
            <span class="skill-parity-label">{parity_label(@preflight.model_parity)}</span>
            <span :if={@preflight.active_model} class="project-note">
              · {@preflight.active_model}
            </span>
          </dd>
        </div>
        <div>
          <dt>Environment &amp; split</dt>
          <dd>
            {format_env_and_cases(@preflight[:env_mode], @preflight.case_count, @split)}
          </dd>
        </div>
        <div :if={is_integer(@preflight.skill_tokens_est)}>
          <dt>SKILL.md size</dt>
          <dd>
            ~{Format.plural(@preflight.skill_tokens_est, "token", "tokens")}
            <span class="project-note">
              {if @preflight.max_length_ok == false, do: "· high", else: "· fits context"}
            </span>
          </dd>
        </div>
        <div :if={is_binary(@preflight[:repo_url]) and @preflight[:repo_url] != ""}>
          <dt>Repo2RLEnv source</dt>
          <dd>
            <a href={@preflight[:repo_url]} target="_blank" rel="noopener noreferrer">
              {@preflight[:repo_url]}
            </a>
          </dd>
        </div>
        <div :if={is_integer(@preflight[:trace_count]) and @preflight[:trace_count] > 0}>
          <dt>NeMo-Relay traces</dt>
          <dd>{Format.plural(@preflight[:trace_count], "trajectory", "trajectories")}</dd>
        </div>
      </dl>

      <div :if={@split_pcts} class="skill-split-bar" aria-label="Three-way dataset split">
        <div class="skill-split-bar__track">
          <span
            class="skill-split-bar__seg skill-split-bar__seg--working"
            style={"inline-size: #{@split_pcts.working}%"}
            title={"Working split: #{@split["working"]}"}
          />
          <span
            class="skill-split-bar__seg skill-split-bar__seg--choosing"
            style={"inline-size: #{@split_pcts.choosing}%"}
            title={"Choosing split: #{@split["choosing"]}"}
          />
          <span
            class="skill-split-bar__seg skill-split-bar__seg--final"
            style={"inline-size: #{@split_pcts.final}%"}
            title={"Frozen held-out split: #{@split["final"]}"}
          />
        </div>
        <p class="project-note">{@preflight.power_note}</p>
      </div>

      <div :if={@has_verifiers?} class="skill-verifiers">
        <span class="project-note">Verifier sanity checks:</span>
        <span :if={is_boolean(@vc[:oracle_ok])} class="skill-verifier-item">
          Oracle: {if @vc[:oracle_ok], do: "verified", else: "flagged"}
        </span>
        <span :if={is_boolean(@vc[:nop_ok])} class="skill-verifier-item">
          No-op: {if @vc[:nop_ok], do: "zero baseline", else: "flagged"}
        </span>
        <span :if={is_boolean(@vc[:leakage_ok])} class="skill-verifier-item">
          Split leakage: {if @vc[:leakage_ok], do: "clean", else: "flagged"}
        </span>
      </div>
    </section>
    """
  end

  # ---------------------------------------------------------------------------
  # 3. Interactive Side-by-Side / Unified SKILL.md Diff Viewer (#3)
  # ---------------------------------------------------------------------------

  attr :id, :string, default: "skill-diff"
  attr :diff, :map, required: true
  attr :mode, :string, default: "side_by_side"

  def skill_diff_viewer(assigns) do
    mode = if assigns.mode in ["unified", "side_by_side"], do: assigns.mode, else: "side_by_side"
    assigns = assign(assigns, :mode, mode)

    ~H"""
    <section
      :if={@diff}
      id={@id}
      class="account-panel skill-diff"
      aria-labelledby={"#{@id}-title"}
    >
      <div class="skill-diff__head">
        <div>
          <h2 id={"#{@id}-title"}>SKILL.md diff</h2>
          <p class="project-note">
            <span class="skill-diff__stat">+{Format.int(@diff.stats.added_lines)}</span>
            /
            <span class="skill-diff__stat">
              −{Format.plural(@diff.stats.removed_lines, "line", "lines")}
            </span>
            <span :if={is_integer(@diff.stats.token_delta)}>
              · {format_signed_int(@diff.stats.token_delta)} est. {if abs(@diff.stats.token_delta) ==
                                                                        1,
                                                                      do: "token",
                                                                      else: "tokens"} ({Format.int(
                @diff.stats.original_tokens_est
              )}
              <span class="tt-dir-arrow" aria-hidden="true">→</span> {Format.int(
                @diff.stats.revised_tokens_est
              )})
            </span>
          </p>
        </div>

        <div class="skill-diff__controls">
          <div class="skill-segmented" role="group" aria-label="Diff layout">
            <button
              type="button"
              class={["skill-segmented__btn", @mode == "side_by_side" && "is-active"]}
              phx-click="set_diff_mode"
              phx-value-mode="side_by_side"
              aria-pressed={to_string(@mode == "side_by_side")}
            >
              Side by side
            </button>
            <button
              type="button"
              class={["skill-segmented__btn", @mode == "unified" && "is-active"]}
              phx-click="set_diff_mode"
              phx-value-mode="unified"
              aria-pressed={to_string(@mode == "unified")}
            >
              Unified
            </button>
          </div>
          <Primitives.copy_icon
            :if={is_binary(@diff.revised_md) and @diff.revised_md != ""}
            id={"#{@id}-copy-revised"}
            text={@diff.revised_md}
            label="Copy revised SKILL.md"
          />
        </div>
      </div>

      <div :if={@diff.rationale != []} class="skill-diff__rationale">
        <h3>Why each edit mattered</h3>
        <ul>
          <li :for={item <- @diff.rationale}>
            <strong>{item.label}:</strong> {item.detail}
          </li>
        </ul>
      </div>

      <div :if={@mode == "unified"} class="skill-diff__scroll" tabindex="0">
        <table class="skill-diff__table skill-diff__table--unified">
          <thead>
            <tr>
              <th scope="col" class="skill-diff__ln">Old</th>
              <th scope="col" class="skill-diff__ln">New</th>
              <th scope="col">Content</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={line <- @diff.unified_lines} class={"skill-diff__row--#{line.kind}"}>
              <td class="skill-diff__ln">{line.old_line || ""}</td>
              <td class="skill-diff__ln">{line.new_line || ""}</td>
              <td class="skill-diff__code">
                <span class="skill-diff__sigil">{diff_sigil(line.kind)}</span><code>{line.text}</code>
              </td>
            </tr>
          </tbody>
        </table>
      </div>

      <div :if={@mode == "side_by_side"} class="skill-diff__scroll" tabindex="0">
        <table class="skill-diff__table skill-diff__table--split">
          <thead>
            <tr>
              <th scope="col" class="skill-diff__ln">Old</th>
              <th scope="col">Original SKILL.md</th>
              <th scope="col" class="skill-diff__ln">New</th>
              <th scope="col">Revised SKILL.md</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={row <- @diff.side_by_side_rows}>
              <td class={["skill-diff__ln", row.left && "skill-diff__cell--#{row.left.kind}"]}>
                {row.left && row.left.line}
              </td>
              <td class={["skill-diff__code", row.left && "skill-diff__cell--#{row.left.kind}"]}>
                <code :if={row.left}>{row.left.text}</code>
              </td>
              <td class={["skill-diff__ln", row.right && "skill-diff__cell--#{row.right.kind}"]}>
                {row.right && row.right.line}
              </td>
              <td class={["skill-diff__code", row.right && "skill-diff__cell--#{row.right.kind}"]}>
                <code :if={row.right}>{row.right.text}</code>
              </td>
            </tr>
          </tbody>
        </table>
      </div>

      <p :if={@diff.truncated?} class="project-note">
        Showing first {Format.int(length(@diff.unified_lines))} of {Format.plural(
          @diff.total_diff_lines,
          "line",
          "lines"
        )}. Download the verified package for the full files.
      </p>
    </section>
    """
  end

  # ---------------------------------------------------------------------------
  # 4. Expandable Per-Case Flip Matrix & Failure Autopsy Drawer (#4)
  # ---------------------------------------------------------------------------

  defp case_row(item, intake_cases) do
    id = to_string(item["id"] || "")
    intake = Map.get(intake_cases, id) || %{}

    Map.merge(case_scores(item), %{
      id: id,
      prompt: item["prompt"] || intake[:prompt],
      answer: item["answer"] || intake[:answer],
      wrong: item["wrong"] || intake[:wrong],
      baseline_output: item["original_output"] || item["baseline_output"],
      revised_output: item["selected_output"] || item["revised_output"],
      autopsy: item["autopsy"] || item["failure_reason"]
    })
  end

  defp case_scores(item) do
    orig = item["original_solved"] || 0
    sel = item["selected_solved"] || 0
    rep = max(1, item["repeats"] || 1)
    change = case_change(orig, sel)
    flaky? = (orig > 0 and orig < rep) or (sel > 0 and sel < rep)

    %{
      original_solved: orig,
      selected_solved: sel,
      repeats: rep,
      change: change,
      flaky?: flaky?,
      tags: case_tags(item["failure_tags"], change, flaky?, sel)
    }
  end

  defp case_tags([_ | _] = tags, _, _, _), do: tags
  defp case_tags(_, :worse, _, _), do: ["regression"]
  defp case_tags(_, _, true, _), do: ["repeat_variance"]
  defp case_tags(_, _, _, selected), do: if(selected == 0, do: ["unsolved"], else: [])

  attr :id, :string, default: "project-cases"
  attr :cases, :list, required: true
  attr :intake_cases, :map, default: %{}
  attr :filter, :string, default: "all"
  attr :page, :integer, default: 1
  attr :page_size, :integer, default: @cases_page_size
  attr :selected_case, :string, default: nil

  def case_flip_matrix(assigns) do
    enriched = Enum.map(assigns.cases, &case_row(&1, assigns.intake_cases))

    counts = %{
      all: length(enriched),
      improved: Enum.count(enriched, &(&1.change == :better)),
      regressed: Enum.count(enriched, &(&1.change == :worse)),
      flaky: Enum.count(enriched, & &1.flaky?),
      same: Enum.count(enriched, &(&1.change == :same))
    }

    filter =
      if assigns.filter in ~w(all improved regressed flaky same), do: assigns.filter, else: "all"

    filtered =
      case filter do
        "improved" -> Enum.filter(enriched, &(&1.change == :better))
        "regressed" -> Enum.filter(enriched, &(&1.change == :worse))
        "flaky" -> Enum.filter(enriched, & &1.flaky?)
        "same" -> Enum.filter(enriched, &(&1.change == :same))
        _ -> enriched
      end

    pagination = Format.paginate(filtered, assigns.page, assigns.page_size)

    assigns =
      assign(assigns,
        counts: counts,
        filter: filter,
        filtered: filtered,
        pagination: pagination,
        tags_visible_limit: @tags_visible_limit
      )

    ~H"""
    <section
      :if={@counts.all > 0}
      class="account-panel"
      aria-labelledby={"#{@id}-title"}
    >
      <div class="skill-diff__head">
        <div>
          <h2 id={"#{@id}-title"}>Held-out case flip matrix</h2>
          <p class="project-note">
            Click any case to inspect its prompt, expected answer, and failure autopsy.
          </p>
        </div>

        <div class="skill-filters" role="group" aria-label="Filter cases">
          <button
            :for={
              {key, label, count} <- [
                {"all", "All", @counts.all},
                {"improved", "Improved", @counts.improved},
                {"regressed", "Regressed", @counts.regressed},
                {"flaky", "Flaky", @counts.flaky},
                {"same", "Unchanged", @counts.same}
              ]
            }
            type="button"
            class={["skill-filter-btn", @filter == key && "is-active"]}
            phx-click="filter_cases"
            phx-value-filter={key}
            aria-pressed={to_string(@filter == key)}
          >
            {label} <span class="skill-filter-btn__count">{Format.int(count)}</span>
          </button>
        </div>
      </div>

      <div class="project-table" role="region" aria-labelledby={"#{@id}-title"} tabindex="0">
        <table id={@id}>
          <thead>
            <tr>
              <th scope="col">Case</th>
              <th scope="col">Before</th>
              <th scope="col">After</th>
              <th scope="col">Change</th>
              <th scope="col">Signals</th>
            </tr>
          </thead>
          <tbody>
            <tr :if={@pagination.items == []}>
              <td colspan="5" class="project-note">No cases match this filter.</td>
            </tr>
            <%= for item <- @pagination.items do %>
              <tr
                data-change={item.change}
                class={["skill-case-row", @selected_case == item.id && "is-selected"]}
              >
                <th scope="row" phx-click="toggle_case" phx-value-case={item.id}>
                  <button
                    type="button"
                    class="skill-case-trigger"
                    aria-expanded={to_string(@selected_case == item.id)}
                  >
                    <span class="skill-case-chevron" aria-hidden="true">
                      {if @selected_case == item.id, do: "▾", else: "▸"}
                    </span>
                    <bdi title={item.id}>{item.id}</bdi>
                  </button>
                </th>
                <td class="project-table__num" phx-click="toggle_case" phx-value-case={item.id}>
                  <span class="skill-dots" aria-hidden="true">
                    <span
                      :for={idx <- 1..min(item.repeats, 10)}
                      class={["skill-dot", idx <= item.original_solved && "is-solved"]}
                    />
                  </span>
                  <span>{Format.int(item.original_solved)} of {Format.int(item.repeats)}</span>
                </td>
                <td class="project-table__num" phx-click="toggle_case" phx-value-case={item.id}>
                  <span class="skill-dots" aria-hidden="true">
                    <span
                      :for={idx <- 1..min(item.repeats, 10)}
                      class={[
                        "skill-dot",
                        idx <= item.selected_solved && "is-solved skill-dot--after"
                      ]}
                    />
                  </span>
                  <span>{Format.int(item.selected_solved)} of {Format.int(item.repeats)}</span>
                </td>
                <td class="project-table__num" phx-click="toggle_case" phx-value-case={item.id}>
                  {change_text(item.change, item.selected_solved - item.original_solved)}
                </td>
                <td>
                  <span :if={item.tags == []} class="project-note">—</span>
                  <% visible_tags = Enum.take(item.tags, @tags_visible_limit) %>
                  <% extra_tags = Enum.drop(item.tags, @tags_visible_limit) %>
                  <div :if={item.tags != []} class="skill-tags">
                    <span :for={tag <- visible_tags} class="skill-tag" title={tag}>{tag}</span>
                    <details :if={extra_tags != []} class="skill-tags__more">
                      <summary>+{Format.int(length(extra_tags))}</summary>
                      <div class="skill-tags__more-list">
                        <span :for={tag <- extra_tags} class="skill-tag" title={tag}>{tag}</span>
                      </div>
                    </details>
                  </div>
                </td>
              </tr>

              <tr :if={@selected_case == item.id} class="skill-case-drawer-row">
                <td colspan="5">
                  <div class="skill-case-drawer">
                    <dl class="project-facts">
                      <div :if={is_binary(item.prompt)}>
                        <dt>Prompt</dt>
                        <dd class="project-goal">{item.prompt}</dd>
                      </div>
                      <div :if={is_binary(item.answer)}>
                        <dt>Expected answer</dt>
                        <dd><code>{item.answer}</code></dd>
                      </div>
                      <div :if={is_binary(item.wrong)}>
                        <dt>Contrast (wrong) answer</dt>
                        <dd><code>{item.wrong}</code></dd>
                      </div>
                      <div :if={is_binary(item.baseline_output)}>
                        <dt>Baseline output</dt>
                        <dd><pre class="skill-case-pre">{item.baseline_output}</pre></dd>
                      </div>
                      <div :if={is_binary(item.revised_output)}>
                        <dt>Revised output</dt>
                        <dd><pre class="skill-case-pre">{item.revised_output}</pre></dd>
                      </div>
                      <div :if={is_binary(item.autopsy)}>
                        <dt>Failure autopsy</dt>
                        <dd>{item.autopsy}</dd>
                      </div>
                    </dl>
                    <p
                      :if={
                        is_nil(item.prompt) and is_nil(item.baseline_output) and
                          is_nil(item.revised_output)
                      }
                      class="project-note"
                    >
                      This archive stored aggregate repeat counts ({Format.int(item.original_solved)}/{Format.int(
                        item.repeats
                      )}
                      <span class="tt-dir-arrow" aria-hidden="true">→</span> {Format.int(
                        item.selected_solved
                      )}/{Format.int(item.repeats)}) without per-attempt response transcripts.
                    </p>
                  </div>
                </td>
              </tr>
            <% end %>
          </tbody>
        </table>
      </div>
      <CoreComponents.pager
        id={"#{@id}-pager"}
        pagination={@pagination}
        event="cases_page"
        noun="cases"
      />
    </section>
    """
  end

  # ---------------------------------------------------------------------------
  # 5. Post-Delivery Drop-In Compatibility & Next-Step Guardrails (#6)
  # ---------------------------------------------------------------------------

  defp target_model(setup, preflight) do
    get_in(setup || %{}, ["model"]) ||
      (preflight && (preflight[:active_model] || preflight[:resolved_model])) ||
      "the evaluated target model"
  end

  defp selected_rate(%{"selected_rate" => rate}) when is_number(rate), do: rate

  defp selected_rate(%{"selected" => %{"solved" => s, "attempts" => a}})
       when is_integer(s) and is_integer(a) and a > 0, do: s / a

  defp selected_rate(_), do: nil

  defp plateaued_below_bar?(summary, live_progress) do
    rate = selected_rate(summary)
    pass_bar = get_in(summary || %{}, ["pass_bar"])
    stop_reason = (live_progress || %{})["stop_reason"]

    (is_number(rate) and ((is_number(pass_bar) and rate < pass_bar) or rate < 0.90)) or
      stop_reason == "plateau"
  end

  attr :id, :string, default: "skill-deployment-guardrails"
  attr :verdict, :any, default: nil
  attr :setup, :map, default: %{}
  attr :summary, :map, default: %{}
  attr :preflight, :map, default: nil
  attr :live_progress, :map, default: %{}

  def deployment_guardrails_card(assigns) do
    model_name = target_model(assigns.setup, assigns.preflight)
    underpowered? = is_map(assigns.preflight) and assigns.preflight[:underpowered] == true
    verdict_str = to_string(assigns.verdict || "")
    plateaued_below_bar? = plateaued_below_bar?(assigns.summary, assigns.live_progress)

    rerun_cmd = "tar -xzf skill-uplift.tar.gz && cd */ && ./rerun.sh"

    assigns =
      assign(assigns,
        model_name: model_name,
        underpowered?: underpowered?,
        verdict_str: verdict_str,
        plateaued_below_bar?: plateaued_below_bar?,
        rerun_cmd: rerun_cmd
      )

    ~H"""
    <section
      id={@id}
      class="account-panel account-details skill-guardrails"
      aria-labelledby={"#{@id}-title"}
    >
      <h2 id={"#{@id}-title"}>Drop-in compatibility &amp; next steps</h2>

      <Primitives.notice id={"#{@id}-model-scope"} tone="info">
        <strong>Target-model scope:</strong>
        This Skill was verified on <code>{@model_name}</code>. Controlled 2×2 factorial runs show
        Skill edits do not transfer identically across model families—re-evaluate before deploying
        on a different model or serving runtime.
      </Primitives.notice>

      <dl class="project-facts">
        <div>
          <dt>Verify locally before installing</dt>
          <dd class="project-checksum">
            <code>{@rerun_cmd}</code>
            <Primitives.copy_icon
              id={"#{@id}-copy-rerun"}
              text={@rerun_cmd}
              label="Copy local rerun command"
            />
          </dd>
        </div>
        <div>
          <dt>Recommended next step</dt>
          <dd>
            <%= cond do %>
              <% @underpowered? and @verdict_str in ["not_improved", "inconclusive", "insufficient_tasks"] -> %>
                Your evaluation had fewer than 12 cases, which limits statistical power. Re-run with
                at least 12 distinct test cases so held-out significance can be measured cleanly.
                <div class="skill-guardrails__actions">
                  <a href="/techtree/services/skills" class="rg-button rg-button--secondary">
                    Run again with ≥12 cases <span class="tt-dir-arrow" aria-hidden="true">→</span>
                  </a>
                </div>
              <% @plateaued_below_bar? -> %>
                Prompt-only Skill edits reached a ceiling on <code>{@model_name}</code>. To push past
                a prompt plateau while keeping this Skill co-packaged, graduate to a specialist
                adapter or Model-Climb run.
                <div class="skill-guardrails__actions">
                  <a href="/techtree/services/models" class="rg-button rg-button--secondary">
                    Graduate to Models lane <span class="tt-dir-arrow" aria-hidden="true">→</span>
                  </a>
                </div>
              <% true -> %>
                Drop the revised <code>SKILL.md</code> into your agent harness with the same target
                model and record adoption once it runs in production.
            <% end %>
          </dd>
        </div>
      </dl>
    </section>
    """
  end

  # ---------------------------------------------------------------------------
  # 6. Coupled Environment Evolution Card (`env/initial/` -> `env/final/`)
  # ---------------------------------------------------------------------------

  defp regression_probes(env, final) do
    probes =
      case Map.get(env, "regression_probes") do
        list when is_list(list) -> list
        _ -> []
      end

    count =
      Map.get(env, "regression_probes_added") ||
        Map.get(final, "regression_probes_added") || length(probes)

    {probes, count}
  end

  defp frozen_split(env, initial, final) do
    sha =
      Map.get(env, "frozen_final_sha256") ||
        Map.get(final, "frozen_final_sha256") || Map.get(initial, "frozen_final_sha256")

    untouched? =
      Map.get(env, "frozen_final_untouched") == true or
        Map.get(final, "frozen_final_untouched") == true

    {sha, untouched?}
  end

  attr :id, :string, default: "skill-env-evolution"
  attr :env_evolution, :map, default: nil

  def env_evolution_card(assigns) do
    env = if is_map(assigns.env_evolution), do: assigns.env_evolution, else: nil
    env_map = env || %{}
    initial = Map.get(env_map, "initial") || %{}
    final = Map.get(env_map, "final") || %{}

    {probes, probes_added} = regression_probes(env_map, final)
    {frozen_sha, frozen_untouched?} = frozen_split(env_map, initial, final)

    score_before =
      Map.get(env_map, "skillevaluator_score_before") || Map.get(initial, "skillevaluator_score")

    score_after =
      Map.get(env_map, "skillevaluator_score_after") ||
        Map.get(final, "skillevaluator_score_after")

    assigns =
      assign(assigns,
        env: env,
        initial: initial,
        final: final,
        probes: probes,
        probes_added: probes_added,
        frozen_sha: frozen_sha,
        frozen_untouched?: frozen_untouched?,
        score_before: score_before,
        score_after: score_after
      )

    ~H"""
    <section
      :if={@env}
      id={@id}
      class="account-panel account-details skill-env-evolution"
      aria-labelledby={"#{@id}-title"}
    >
      <div class="project-verdict__head">
        <h2 id={"#{@id}-title"}>Coupled environment (Initial Env → Final Env)</h2>
        <Primitives.status tone={if @frozen_untouched?, do: "success", else: "info"}>
          {if @frozen_untouched?, do: "Frozen final untouched", else: "Environment snapshot"}
        </Primitives.status>
      </div>
      <p class="project-note">
        Every Skill uplift co-evolves a paired evaluation environment: <code>env/initial/</code>
        freezes the blind held-out proof split before tuning, and <code>env/final/</code>
        appends
        targeted boundary regression probes without altering a single byte of <code>frozen_final/</code>.
      </p>

      <dl class="project-facts project-facts--row">
        <div>
          <dt>Initial Env</dt>
          <dd>
            {format_env_snapshot(@initial)}
          </dd>
        </div>
        <div>
          <dt>Final Env</dt>
          <dd>
            +{Format.plural(@probes_added, "boundary probe", "boundary probes")}
            <span :if={env_compressed_kb(@final)} class="project-note">
              · {Format.number(env_compressed_kb(@final), 2)} KB
            </span>
          </dd>
        </div>
        <div :if={is_number(@score_before) or is_number(@score_after)}>
          <dt>SkillEvaluator</dt>
          <dd>{format_eval_scores(@score_before, @score_after)}</dd>
        </div>
        <div :if={is_binary(@frozen_sha) and @frozen_sha != ""}>
          <dt>Frozen final SHA-256</dt>
          <dd class="project-checksum">
            <code id={"#{@id}-frozen-sha"}>{String.slice(@frozen_sha, 0, 16)}…</code>
            <Primitives.copy_icon
              id={"#{@id}-copy-frozen-sha"}
              text={@frozen_sha}
              label="Copy frozen_final SHA-256"
            />
          </dd>
        </div>
      </dl>

      <details :if={@probes != []} id={"#{@id}-probes"} class="skill-chart__details">
        <summary>Targeted Final Env regression probes ({Format.int(length(@probes))})</summary>
        <div class="project-table" tabindex="0">
          <table>
            <thead>
              <tr>
                <th scope="col">Probe</th>
                <th scope="col">Category</th>
                <th scope="col">Targeted rule / prompt</th>
                <th scope="col">Checks</th>
              </tr>
            </thead>
            <tbody>
              <tr :for={probe <- @probes}>
                <th scope="row"><code>{probe["id"]}</code></th>
                <td>{probe["category"] || "boundary"}</td>
                <td>{probe["targeted_rule"] || probe["prompt"] || "—"}</td>
                <td>{Format.int(probe["checks_count"] || 0)}</td>
              </tr>
            </tbody>
          </table>
        </div>
      </details>
    </section>
    """
  end

  attr :id, :string, default: "specialization-verification"
  attr :verification, :map, default: nil

  def specialization_verification_card(assigns) do
    assigns = assign(assigns, prepare_spec_verification(assigns.verification))

    ~H"""
    <section
      :if={@doc}
      id={@id}
      class="account-panel account-details specialization-verification"
      aria-labelledby={"#{@id}-title"}
    >
      <div class="project-verdict__head">
        <h2 id={"#{@id}-title"}>Independent audit &amp; strategy provenance</h2>
        <Primitives.status tone={spec_status_tone(@vetoed?, @baseline_retained?)}>
          {spec_status_label(@vetoed?, @baseline_retained?)}
        </Primitives.status>
      </div>

      <p :if={@vetoed? and is_binary(@auditor["veto_reason"])} class="project-goal">
        Blocked by independent auditor: {@auditor["veto_reason"]}
      </p>
      <p
        :if={!@vetoed? and @baseline_retained? and is_binary(@strategy["retention_reason"])}
        class="project-goal"
      >
        Untuned baseline retained: {@strategy["retention_reason"]}
      </p>
      <p :if={is_binary(@strategy["routing_rationale"])} class="project-note">
        {@strategy["routing_rationale"]}
      </p>

      <dl class="project-facts project-facts--row">
        <div>
          <dt>Independent auditor</dt>
          <dd>
            {if @vetoed?, do: "Hard veto", else: "Passed"}
            <span class="project-note">
              · {Format.plural(length(@receipts), "sandbox receipt", "sandbox receipts")}
            </span>
          </dd>
        </div>
        <div>
          <dt>Strategy selected</dt>
          <dd>
            {human_strategy_class(@strategy["selected_strategy"])}
            <span :if={is_binary(@strategy["strategy_method"])} class="project-note">
              · <code>{@strategy["strategy_method"]}</code>
            </span>
          </dd>
        </div>
        <div>
          <dt>Data hygiene &amp; splits</dt>
          <dd>
            {human_hygiene_status(@hygiene)}
          </dd>
        </div>
        <div>
          <dt>Single-flaw gate</dt>
          <dd>
            {Format.plural(
              if(is_integer(@gate["flaw_count"]), do: @gate["flaw_count"], else: 0),
              "flaw",
              "flaws"
            )}
            <span class="project-note">
              · {if @gate["status"] == "pass", do: "Passed", else: "Rejected"}
            </span>
          </dd>
        </div>
        <div :if={is_binary(@imbalance["selected_metric"])}>
          <dt>Evaluation metric</dt>
          <dd>
            <code>{@imbalance["selected_metric"]}</code>
            <span
              :if={@imbalance["metric_overridden"] == true}
              class="project-note"
            >
              · imbalance-adjusted
            </span>
          </dd>
        </div>
        <div :if={is_binary(@node["evaluated_split_sha256"])}>
          <dt>Evaluated split SHA-256</dt>
          <dd class="project-checksum">
            <code id={"#{@id}-split-sha"}>{String.slice(@node["evaluated_split_sha256"], 0, 19)}…</code>
            <Primitives.copy_icon
              id={"#{@id}-copy-split-sha"}
              text={@node["evaluated_split_sha256"]}
              label="Copy evaluated split SHA-256"
            />
          </dd>
        </div>
      </dl>

      <p :if={@flaw_codes != []} class="project-note">
        Flagged flaw codes:
        <span :for={code <- @flaw_codes}>
          <code>{code}</code>{" "}
        </span>
      </p>

      <details :if={@candidates != []} id={"#{@id}-candidates"} class="skill-chart__details">
        <summary>
          Evaluated strategies on this task ({Format.int(length(@candidates))})
        </summary>
        <div class="project-table" tabindex="0">
          <table>
            <thead>
              <tr>
                <th scope="col">Strategy</th>
                <th scope="col">Method</th>
                <th scope="col">Primary metric</th>
                <th scope="col">Selected</th>
                <th scope="col">Receipt</th>
              </tr>
            </thead>
            <tbody>
              <tr :for={cand <- @candidates}>
                <th scope="row">{human_strategy_class(cand["strategy_class"])}</th>
                <td><code>{cand["strategy_method"]}</code></td>
                <td>{format_metric_number(cand["primary_metric_value"])}</td>
                <td>{if cand["selected"], do: "Selected", else: "Compared"}</td>
                <td><code>{short_digest(cand["receipt_sha256"])}</code></td>
              </tr>
            </tbody>
          </table>
        </div>
      </details>
    </section>
    """
  end

  defp prepare_spec_verification(doc) when is_map(doc) do
    auditor = map_or_empty(doc["auditor"])
    hygiene = map_or_empty(doc["data_hygiene"])
    strategy = map_or_empty(doc["strategy_provenance"])
    gate = map_or_empty(doc["flaw_gate"])

    %{
      doc: doc,
      auditor: auditor,
      hygiene: hygiene,
      imbalance: map_or_empty(hygiene["class_imbalance"]),
      strategy: strategy,
      gate: gate,
      node: map_or_empty(doc["node_provenance"]),
      vetoed?: auditor["verdict"] == "hard_veto" or gate["status"] == "rejected",
      baseline_retained?: strategy["baseline_retained"] == true,
      flaw_codes: collect_flaw_codes(auditor, gate),
      candidates: strategy["candidates_evaluated"] |> list_or_empty() |> Enum.filter(&is_map/1),
      receipts: list_or_empty(auditor["sandbox_receipt_digests"])
    }
  end

  defp prepare_spec_verification(_other) do
    %{
      doc: nil,
      auditor: %{},
      hygiene: %{},
      imbalance: %{},
      strategy: %{},
      gate: %{},
      node: %{},
      vetoed?: false,
      baseline_retained?: false,
      flaw_codes: [],
      candidates: [],
      receipts: []
    }
  end

  defp map_or_empty(val) when is_map(val), do: val
  defp map_or_empty(_), do: %{}

  defp list_or_empty(val) when is_list(val), do: val
  defp list_or_empty(_), do: []

  defp collect_flaw_codes(auditor, gate) do
    (list_or_empty(auditor["flaw_codes"]) ++ list_or_empty(gate["flaw_codes"]))
    |> Enum.filter(&is_binary/1)
    |> Enum.uniq()
  end

  defp spec_status_tone(true, _retained?), do: "error"
  defp spec_status_tone(false, true), do: "info"
  defp spec_status_tone(false, false), do: "success"

  defp spec_status_label(true, _retained?), do: "Blocked by Auditor"
  defp spec_status_label(false, true), do: "Untuned baseline retained"
  defp spec_status_label(false, false), do: "Auditor verified"

  defp human_strategy_class("baseline"), do: "Untuned baseline"
  defp human_strategy_class("apo_skill"), do: "Skill optimization (APO)"
  defp human_strategy_class("sft_weights"), do: "Fine-tuned weights (SFT)"
  defp human_strategy_class("rl_weights"), do: "RL specialist weights"
  defp human_strategy_class(other) when is_binary(other), do: other
  defp human_strategy_class(_), do: "—"

  defp human_hygiene_status(hygiene) when is_map(hygiene) do
    group = map_or_empty(hygiene["group_split_integrity"])
    overlaps = group["group_overlap_count"]
    raw_status = hygiene["status"]
    status = if is_binary(raw_status) and raw_status != "", do: raw_status, else: "unknown"

    if is_integer(overlaps) do
      "#{String.capitalize(status)} · #{Format.int(overlaps)} group overlaps"
    else
      String.capitalize(status)
    end
  end

  defp human_hygiene_status(_), do: "—"

  defp short_digest(val) when is_binary(val) and val != "", do: "#{String.slice(val, 0, 16)}…"
  defp short_digest(_), do: "—"

  defp format_metric_number(val) when is_number(val), do: Format.number(val * 1.0, 4)
  defp format_metric_number(_), do: "—"

  # ---------------------------------------------------------------------------
  # Helpers
  # ---------------------------------------------------------------------------

  @stage_labels %{
    "paid" => "Payment settled · queued for pickup",
    "claimed" => "Claimed by Uplift Factory",
    "preflight" => "Zero-CU preflight checks",
    "data_hygiene" => "Checking split integrity & data hygiene",
    "skill_check" => "Checking SKILL.md intake",
    "skillevaluator" => "Running NVIDIA SkillEvaluator audit",
    "scoring_check" => "Validating verifier & splits",
    "env_synthesis" => "Synthesizing Initial Env (Skill2Env)",
    "skill2env" => "Synthesizing Initial Env (Skill2Env)",
    "repo2rlenv" => "Mining repository tasks (Repo2RLEnv)",
    "initial_env" => "Freezing Initial Env & held-out SHA-256",
    "baseline" => "Measuring 3-arm baseline on target model",
    "no_skill_baseline" => "Measuring No-Skill & Original baselines",
    "strategy_routing" => "Selecting APO vs. SFT vs. RL strategy",
    "skill_colab" => "Running GEPA Pareto + SkillOpt search",
    "gepa_pareto" => "Running GEPA Pareto reflective search",
    "skillopt" => "Running bounded SkillOpt patch search",
    "search" => "Running Skill search rounds",
    "selection" => "Screening finalists on choosing split",
    "final_test" => "Running blind frozen_final proof",
    "final_env" => "Generating Final Env regression probes",
    "regression_probes" => "Qualifying Final Env boundary probes",
    "auditor" => "Running independent receipt-grounded auditor",
    "flaw_gate" => "Enforcing zero-tolerance flaw gate",
    "packaging" => "Assembling SHA-256 Skill + Env package",
    "review" => "Verifying delivery package",
    "delivered" => "Delivered"
  }

  @doc "Formats a pipeline stage key into human-readable copy."
  @spec human_stage(String.t() | atom() | nil) :: String.t()
  def human_stage(nil), do: "Queued"

  def human_stage(stage) when is_atom(stage), do: stage |> Atom.to_string() |> human_stage()

  def human_stage(stage) when is_binary(stage) do
    trimmed = String.trim(stage)

    if trimmed == "" do
      "Queued"
    else
      key = String.downcase(trimmed)
      @stage_labels[key] || trimmed |> String.replace("_", " ") |> String.capitalize()
    end
  end

  def human_stage(_), do: "Queued"

  @doc "Formats a runbook `env_mode` string into human-readable copy."
  @spec human_env_mode(String.t() | nil) :: String.t()
  def human_env_mode("synthesized_skill2env"), do: "Skill2Env auto-synthesis"
  def human_env_mode("supplied_cases"), do: "Supplied cases"
  def human_env_mode("adoption_gate"), do: "Paired-Contrast Adoption Gate ($1)"

  def human_env_mode("adoption_gate_extended"),
    do: "Paired-Contrast Adoption Gate ($3 · Extended)"

  def human_env_mode("adoption_gate_deep"), do: "Paired-Contrast Adoption Gate ($5 · Deep)"
  def human_env_mode("repo2rlenv"), do: "Repo2RLEnv synthesis"
  def human_env_mode("harbor"), do: "Harbor tasks"
  def human_env_mode("openenv"), do: "OpenEnv tasks"
  def human_env_mode("verifiers"), do: "Verifiers tasks"

  def human_env_mode(mode) when is_binary(mode) do
    trimmed = String.trim(mode)
    if trimmed == "", do: "—", else: trimmed |> String.replace("_", " ") |> String.capitalize()
  end

  def human_env_mode(_), do: "—"

  defp human_verdict("improved_held_out"), do: "Improved (held-out)"
  defp human_verdict("certified_uplift"), do: "Certified uplift"
  defp human_verdict("original_saturated"), do: "Original saturated"
  defp human_verdict("rejected_at_selection"), do: "Rejected at selection"
  defp human_verdict("no_candidate_found"), do: "No candidate found"
  defp human_verdict("observed_regression"), do: "Observed regression"

  defp human_verdict(other) when is_binary(other),
    do: other |> String.replace("_", " ") |> String.capitalize()

  defp eval_mode_label("direct_frontier_api", _gpu), do: "direct frontier API"
  defp eval_mode_label(_mode, gpu) when is_binary(gpu) and gpu != "", do: "#{gpu} tier"
  defp eval_mode_label(_, _), do: "target profile"

  defp format_env_and_cases("synthesized_skill2env", n, _split) when is_nil(n) or n == 0,
    do: "Skill2Env auto-synthesis (0 supplied → 12–16 qualified)"

  defp format_env_and_cases(_mode, n, split), do: format_case_count(n, split)

  defp format_env_snapshot(initial) when is_map(initial) do
    cases = initial["qualified_cases"]
    kb = env_compressed_kb(initial)
    splits = initial["splits"]

    split_txt =
      case splits do
        %{"working" => w, "selection" => s, "frozen_final" => f} ->
          " (#{Format.int(w)}/#{Format.int(s)}/#{Format.int(f)})"

        %{"working" => w, "choosing" => c, "final" => f} ->
          " (#{Format.int(w)}/#{Format.int(c)}/#{Format.int(f)})"

        _ ->
          ""
      end

    case {cases, kb} do
      {n, k} when is_integer(n) and not is_nil(k) ->
        "#{Format.plural(n, "qualified task", "qualified tasks")}#{split_txt} · #{Format.number(k, 2)} KB"

      {n, nil} when is_integer(n) ->
        "#{Format.plural(n, "qualified task", "qualified tasks")}#{split_txt}"

      {nil, k} when not is_nil(k) ->
        "Snapshot ready · #{Format.number(k, 2)} KB"

      _ ->
        "Bundled in env/initial/"
    end
  end

  defp format_env_snapshot(_), do: "Bundled in env/initial/"

  defp env_compressed_kb(%{"size" => %{"compressed_kb" => kb}}) when is_number(kb),
    do: Float.round(kb * 1.0, 2)

  defp env_compressed_kb(%{"size" => %{"compressed_bytes" => b}}) when is_integer(b) and b > 0,
    do: Float.round(b / 1024.0, 2)

  defp env_compressed_kb(_), do: nil

  defp format_eval_scores(b, a) when is_number(b) and is_number(a),
    do: "#{Format.number(b, 1)} → #{Format.number(a, 1)} / 100"

  defp format_eval_scores(b, nil) when is_number(b), do: "#{Format.number(b, 1)} / 100"
  defp format_eval_scores(nil, a) when is_number(a), do: "#{Format.number(a, 1)} / 100"
  defp format_eval_scores(_, _), do: "—"

  defp format_rate(rate, _score) when is_number(rate) do
    raw_pct = if rate <= 1.0, do: rate * 100.0, else: rate * 1.0
    "#{Format.fixed(Format.clamp_pct(raw_pct), 1)}%"
  end

  defp format_rate(_rate, score) when is_number(score), do: Format.number(score, 3)
  defp format_rate(_, _), do: "—"

  defp format_pp_delta(delta) when is_number(delta) do
    pp = Float.round(delta * 100.0, 1)

    cond do
      pp > 0 -> "(+#{Format.fixed(pp, 1)} pp)"
      pp < 0 -> "(−#{Format.fixed(abs(pp), 1)} pp)"
      true -> "(0.0 pp)"
    end
  end

  defp format_signed_pp(val) when is_number(val) do
    rounded = Float.round(val * 1.0, 1)

    cond do
      rounded > 0 -> "+#{Format.fixed(rounded, 1)} pp"
      rounded < 0 -> "−#{Format.fixed(abs(rounded), 1)} pp"
      true -> "0.0 pp"
    end
  end

  defp format_signed_pp(_), do: "—"

  defp format_signed_int(n) when is_integer(n) and n > 0, do: "+#{Format.int(n)}"
  defp format_signed_int(n) when is_integer(n) and n < 0, do: "−#{Format.int(abs(n))}"
  defp format_signed_int(0), do: "0"

  defp format_rounds(a, m, _completed) when is_integer(a) and is_integer(m),
    do: "#{Format.int(a)} of #{Format.int(m)}"

  defp format_rounds(_a, _m, completed) when is_integer(completed) and completed > 0,
    do: "#{Format.int(completed)} measured"

  defp format_rounds(_, _, _), do: "—"

  defp format_elapsed(sec), do: Format.duration_elapsed(sec)

  defp round_outcome(%{"kept" => true}), do: "Kept (new best)"

  defp round_outcome(%{"status" => status}) when is_binary(status) and status != "",
    do: String.replace(status, "_", " ") |> String.capitalize()

  defp round_outcome(_), do: "Not kept"

  defp label_ticks(coords) do
    last_idx = length(coords) - 1

    if last_idx < 7 do
      coords
    else
      step = div(last_idx, 5)
      for {pt, idx} <- Enum.with_index(coords), idx == last_idx or rem(idx, step) == 0, do: pt
    end
  end

  defp power_tone("confirmatory"), do: "success"
  defp power_tone("synthesized_pending"), do: "info"
  defp power_tone("directional"), do: "info"
  defp power_tone("smoke_test"), do: "warning"
  defp power_tone(_), do: "neutral"

  defp parity_label("verified"), do: "Verified match"
  defp parity_label("mismatch"), do: "Mismatch flagged"
  defp parity_label(_), do: "Pending runner confirmation"

  defp format_case_count(nil, _), do: "Pending archive"

  defp format_case_count(n, %{"working" => w, "choosing" => c, "final" => f})
       when is_integer(n),
       do: "#{Format.int(n)} total (#{Format.int(w)} / #{Format.int(c)} / #{Format.int(f)})"

  defp format_case_count(n, _) when is_integer(n), do: "#{Format.int(n)} total"

  defp split_percentages(%{"working" => w, "choosing" => c, "final" => f})
       when is_integer(w) and is_integer(c) and is_integer(f) and w + c + f > 0 do
    total = w + c + f
    wp = Float.round(w / total * 100.0, 1)
    cp = Float.round(c / total * 100.0, 1)
    fp = Float.round(max(0.0, 100.0 - wp - cp), 1)
    %{working: wp, choosing: cp, final: fp}
  end

  defp split_percentages(_), do: nil

  defp diff_sigil(:ins), do: "+"
  defp diff_sigil(:del), do: "−"
  defp diff_sigil(:hunk), do: "@"
  defp diff_sigil(_), do: " "

  defp case_change(orig, sel) when sel > orig, do: :better
  defp case_change(orig, sel) when sel < orig, do: :worse
  defp case_change(_, _), do: :same

  defp change_text(:better, diff), do: "Better (+#{Format.int(diff)})"
  defp change_text(:worse, diff), do: "Worse (−#{Format.int(abs(diff))})"
  defp change_text(:same, _), do: "Same"
end
