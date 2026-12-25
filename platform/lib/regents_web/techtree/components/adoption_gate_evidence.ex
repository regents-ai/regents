defmodule RegentsWeb.Techtree.Components.AdoptionGateEvidence do
  @moduledoc """
  Public "Inspect Before You Pay" Evidence Cards for `/techtree` and
  `/techtree/app`, plus the delivered `adoption_gate_v1` verdict card for
  `/techtree/track/:id` and `/techtree/account/orders/:id`.

  Every public evidence card displays:
  1. Honest verdict badge (`Adopt`, `Keep Current`, `Graduate to Env`, `Inconclusive`)
     and worst-case regression right next to average gain.
  2. Paired contrast preview: one concrete "Where this Skill helped" case beside
     one "Where it backed off or regressed" case.
  3. Explicit Tested Model x Harness matrix (never implying universal transfer).
  4. Copyable local verification command + `$0` preflight `curl` dry run.
  5. Single clear CTA into the self-serve Paired-Contrast Adoption Gate studio.
  """

  use Phoenix.Component

  alias Regent.Primitives
  alias Regents.Techtree.Factory.AdoptionGate

  @cta_href "/techtree/services/skills?mode=adoption_gate#skills-instant-checkout"
  @cta_label "Run Adoption Gate on Your Cases — $1 USDC (Base x402 / Tempo MPP) or Card (Stripe)"

  attr :id, :string, default: "adoption-gate-evidence"
  attr :cards, :list, required: true
  attr :surface, :atom, default: :app, values: [:app, :marketing]
  attr :heading, :string, default: "Inspect before you pay: paired-contrast Skill evidence"

  attr :lede, :string,
    default:
      "Every public run below puts average gain right beside worst-case regression, shows the exact (model, harness) cells tested, and includes a copyable verification check and $0 preflight dry run before you spend $1."

  def evidence_section(assigns) do
    assigns =
      assigns
      |> assign(:cta_href, @cta_href)
      |> assign(:cta_label, @cta_label)

    ~H"""
    <section
      id={@id}
      class={["tt-ev-section", @surface == :marketing && "section"]}
      aria-labelledby={"#{@id}-title"}
    >
      <header class={[
        "tt-ev-head",
        @surface == :marketing && "shead",
        @surface == :app && "mk-section__head"
      ]}>
        <p class="tt-ev-eyebrow">Inspect before you pay · adoption_gate_v1</p>
        <h2
          id={"#{@id}-title"}
          class={[@surface == :marketing && "shead__title", @surface == :app && "tt-ev-title"]}
        >
          {@heading}
        </h2>
        <p class={[@surface == :marketing && "shead__lede", @surface == :app && "tt-ev-lede"]}>
          {@lede}
          <a href="/techtree/audit" class="tt-ev-card__link">
            Browse the full 16-Skill × 3-tier skills.sh Adoption Audit →
          </a>
        </p>
      </header>

      <div :if={@cards == []} id={"#{@id}-empty"} class="tt-ev-empty" role="status">
        <p>No public Adoption Gate evidence cards are published yet.</p>
        <a class="tt-ev-cta tt-ev-cta--inline" href={@cta_href}>{@cta_label}</a>
      </div>

      <div :if={@cards != []} id={"#{@id}-grid"} class="tt-ev-grid">
        <.evidence_card
          :for={card <- @cards}
          id={"#{@id}-card-#{card.id}"}
          card={card}
          cta_href={@cta_href}
          cta_label={@cta_label}
        />
      </div>
    </section>
    """
  end

  attr :id, :string, required: true
  attr :card, :map, required: true
  attr :cta_href, :string, required: true
  attr :cta_label, :string, required: true

  defp evidence_card(assigns) do
    gate = assigns.card.adoption_gate
    metrics = gate["headline_metrics"] || %{}
    worst = metrics["worst_case_regression"] || %{}
    decision = gate["decision_record"] || %{}
    meta = AdoptionGate.verdict_meta(gate["verdict"])
    simple = gate["simple_summary"] || AdoptionGate.plain_summary(gate)
    paired = gate["paired_cases"] || []
    intervene = Enum.find(paired, &(&1["kind"] == "intervene")) || List.first(paired)

    back_off =
      Enum.find(paired, &(&1["kind"] == "back_off" and &1 != intervene)) ||
        Enum.find(paired, &(&1 != intervene))

    assigns =
      assigns
      |> assign(
        gate: gate,
        metrics: metrics,
        worst: worst,
        decision: decision,
        meta: meta,
        simple: simple,
        intervene: intervene,
        back_off: back_off
      )

    ~H"""
    <article
      id={@id}
      class="tt-ev-card"
      data-verdict={@gate["verdict"]}
      aria-labelledby={"#{@id}-name"}
    >
      <header class="tt-ev-card__head">
        <div class="tt-ev-card__identity">
          <p class="tt-ev-card__maker">
            {@card.maker} · {@card.final_cases} held-out cases × {@card.repeats} repeats
          </p>
          <h3 id={"#{@id}-name"} class="tt-ev-card__name">
            <a :if={is_binary(@card[:detail_href])} href={@card.detail_href} class="tt-ev-card__link">
              {@card.skill_name}
            </a>
            <span :if={!is_binary(@card[:detail_href])}>{@card.skill_name}</span>
          </h3>
        </div>
        <span class="tt-ev-verdict" data-tone={@meta.tone} title={@meta.summary}>
          {@meta.short_label} · {@meta.label}
        </span>
      </header>

      <div class="tt-ev-bottom-line" data-tone={@meta.tone}>
        <p class="tt-ev-bottom-line__headline">
          <strong>Bottom line:</strong> {@simple["headline"]}
        </p>
        <p class="tt-ev-bottom-line__next">
          <strong>Next step:</strong> {@simple["next_step"]}
        </p>
      </div>

      <div class="tt-ev-headline">
        <div class="tt-ev-stat">
          <span class="tt-ev-stat__label">Average gain</span>
          <strong
            class="tt-ev-stat__value"
            data-sign={delta_sign(@metrics["baseline_vs_candidate_mean_gain"])}
          >
            {format_signed_pp(@metrics["baseline_vs_candidate_mean_gain"])}
          </strong>
          <span class="tt-ev-stat__sub">
            {format_pct(@card.baseline_rate)} → {format_pct(@card.candidate_rate)}
          </span>
        </div>

        <div
          class="tt-ev-stat tt-ev-stat--regression"
          data-broken={(@worst["broken_cases_count"] || 0) > 0}
        >
          <span class="tt-ev-stat__label">Worst-case regression</span>
          <strong class="tt-ev-stat__value" data-sign={regression_sign(@worst["delta_pp"])}>
            {format_signed_pp(@worst["delta_pp"])}
          </strong>
          <span class="tt-ev-stat__sub">
            {@worst["broken_cases_count"] || 0} broken · {@worst["healthy_jobs_killed"] || 0} healthy killed
          </span>
        </div>

        <div class="tt-ev-stat">
          <span class="tt-ev-stat__label">Verified jobs</span>
          <strong class="tt-ev-stat__value">{@metrics["unattended_verified_jobs_completed"] || 0}</strong>
          <span class="tt-ev-stat__sub">stopped at budget</span>
        </div>

        <div class="tt-ev-stat">
          <span class="tt-ev-stat__label">Rescue / cost</span>
          <strong class="tt-ev-stat__value">{format_minutes(@metrics["human_rescue_minutes"])}</strong>
          <span class="tt-ev-stat__sub">{format_usd(@metrics["total_cost_usd"])} workflow</span>
        </div>
      </div>

      <p :if={present?(@worst["summary"])} class="tt-ev-regression-note">
        <strong>Worst-case check:</strong> {@worst["summary"]}
      </p>

      <div class="tt-ev-contrast" aria-label="Paired contrast preview">
        <div :if={@intervene} class="tt-ev-contrast__pane" data-kind="intervene">
          <p class="tt-ev-contrast__tag">Where this Skill helped</p>
          <p class="tt-ev-contrast__case"><code>{@intervene["case_id"]}</code></p>
          <p class="tt-ev-contrast__score">
            {@intervene["baseline_outcome"]} → <strong>{@intervene["candidate_outcome"]}</strong>
          </p>
          <p class="tt-ev-contrast__summary">{@intervene["summary"]}</p>
        </div>

        <div
          :if={@back_off}
          class="tt-ev-contrast__pane"
          data-kind={@back_off["status"] || "back_off"}
        >
          <p class="tt-ev-contrast__tag">
            {@back_off["label"] || "Where it backed off or regressed"}
          </p>
          <p class="tt-ev-contrast__case"><code>{@back_off["case_id"]}</code></p>
          <p class="tt-ev-contrast__score">
            {@back_off["baseline_outcome"]} → <strong>{@back_off["candidate_outcome"]}</strong>
          </p>
          <p class="tt-ev-contrast__summary">{@back_off["summary"]}</p>
        </div>
      </div>

      <div :if={present?(@gate["environment_check_snippet"])} class="tt-ev-snippet">
        <div class="tt-ev-cmd__head">
          <span class="tt-ev-cmd__label">Graduate to Environment Check — code guard snippet</span>
          <Primitives.copy_button
            id={"#{@id}-copy-env-snippet"}
            variant="secondary"
            text={@gate["environment_check_snippet"]}
          >
            Copy guard
          </Primitives.copy_button>
        </div>
        <pre class="tt-ev-code"><code>{@gate["environment_check_snippet"]}</code></pre>
      </div>

      <div class="tt-ev-matrix" aria-label="Tested model, effort, tier, and harness matrix">
        <div class="tt-ev-matrix__head">
          <span class="tt-ev-matrix__title">Tested Model × Effort × Harness Matrix</span>
          <span class="tt-ev-matrix__scope">No cross-model or cross-effort transfer claim</span>
        </div>
        <ul class="tt-ev-matrix__grid">
          <li
            :for={cell <- @card.matrix || []}
            class="tt-ev-matrix__cell"
            data-status={cell.status}
          >
            <span class="tt-ev-matrix__pair">
              <strong>{cell.model}</strong>
              <code>{cell[:effort] || "default"} · {cell[:tier] || "mid_level"} · {cell.harness}</code>
            </span>
            <span class="tt-ev-matrix__badge" data-status={cell.status}>
              {matrix_status_label(cell.status)}
            </span>
            <span class="tt-ev-matrix__note">{cell.note}</span>
          </li>
        </ul>
      </div>

      <div class="tt-ev-commands">
        <div :if={present?(@card[:runnable_check])} class="tt-ev-cmd">
          <div class="tt-ev-cmd__head">
            <span class="tt-ev-cmd__label">Runnable verification check</span>
            <Primitives.copy_button
              id={"#{@id}-copy-check"}
              variant="secondary"
              text={@card.runnable_check}
            >
              Copy check
            </Primitives.copy_button>
          </div>
          <pre class="tt-ev-code"><code>{@card.runnable_check}</code></pre>
        </div>

        <div :if={present?(@card[:dry_run_curl])} class="tt-ev-cmd">
          <div class="tt-ev-cmd__head">
            <span class="tt-ev-cmd__label">$0 preflight dry run (curl)</span>
            <Primitives.copy_button
              id={"#{@id}-copy-dry-run"}
              variant="secondary"
              text={@card.dry_run_curl}
            >
              Copy $0 dry run
            </Primitives.copy_button>
          </div>
          <pre class="tt-ev-code"><code>{@card.dry_run_curl}</code></pre>
        </div>
      </div>

      <details class="tt-ev-details">
        <summary>Decision record &amp; one-command rollback</summary>
        <dl class="tt-ev-decision">
          <div>
            <dt>Pre-experiment plausible gain</dt>
            <dd>{@decision["pre_experiment_plausible_gain"] || "—"}</dd>
          </div>
          <div>
            <dt>Limiting assumption</dt>
            <dd>
              <code>{@decision["limiting_assumption_type"] || "explicit_bound"}</code>
              — {@decision["limiting_assumption_note"] || "—"}
            </dd>
          </div>
          <div>
            <dt>Reopen trigger</dt>
            <dd>{@decision["reopen_trigger"] || "—"}</dd>
          </div>
          <div>
            <dt>Rollback command</dt>
            <dd class="tt-ev-rollback">
              <code>{@gate["rollback_command"]}</code>
              <Primitives.copy_button
                id={"#{@id}-copy-rollback"}
                variant="secondary"
                text={@gate["rollback_command"] || ""}
              >
                Copy rollback
              </Primitives.copy_button>
            </dd>
          </div>
        </dl>
      </details>

      <footer class="tt-ev-card__foot">
        <a id={"#{@id}-cta"} class="tt-ev-cta" href={@cta_href}>
          {@cta_label}
        </a>
      </footer>
    </article>
    """
  end

  @doc """
  Renders a live or delivered `adoption_gate_v1` verdict card inside
  `OrderTrackLive` (`/techtree/track/:id`) and `OrdersLive`.
  """
  attr :id, :string, default: "adoption-gate-result"
  attr :gate, :map, required: true

  def result_card(assigns) do
    metrics = assigns.gate["headline_metrics"] || %{}
    worst = metrics["worst_case_regression"] || %{}
    decision = assigns.gate["decision_record"] || %{}
    meta = AdoptionGate.verdict_meta(assigns.gate["verdict"])
    simple = assigns.gate["simple_summary"] || AdoptionGate.plain_summary(assigns.gate)
    paired = assigns.gate["paired_cases"] || []

    assigns =
      assign(assigns,
        metrics: metrics,
        worst: worst,
        decision: decision,
        meta: meta,
        simple: simple,
        paired: paired
      )

    ~H"""
    <section id={@id} class="account-panel tt-ev-result" aria-labelledby={"#{@id}-title"}>
      <div class="tt-ev-card__head">
        <div class="tt-ev-card__identity">
          <p class="tt-ev-card__maker">
            adoption_gate_v1 · <code>{@gate["target_model"]}</code>
            (<code>{@gate["target_effort"] || "default"}</code>
            · <code>{@gate["model_tier"] || "mid_level"}</code>)
            on <code>{@gate["target_harness"]}</code>
          </p>
          <h2 id={"#{@id}-title"} class="tt-ev-card__name">Paired-Contrast Skill Check Verdict</h2>
        </div>
        <span class="tt-ev-verdict" data-tone={@meta.tone}>
          {@meta.short_label} · {@meta.label}
        </span>
      </div>

      <div class="tt-ev-bottom-line" data-tone={@meta.tone}>
        <p class="tt-ev-bottom-line__headline">
          <strong>Bottom line:</strong> {@simple["headline"]}
        </p>
        <p class="tt-ev-bottom-line__next">
          <strong>Next step:</strong> {@simple["next_step"]}
        </p>
      </div>

      <p :if={present?(@gate["transfer_scope"])} class="project-note">
        {@gate["transfer_scope"]}
      </p>

      <div class="tt-ev-headline">
        <div class="tt-ev-stat">
          <span class="tt-ev-stat__label">Average gain</span>
          <strong
            class="tt-ev-stat__value"
            data-sign={delta_sign(@metrics["baseline_vs_candidate_mean_gain"])}
          >
            {format_signed_pp(@metrics["baseline_vs_candidate_mean_gain"])}
          </strong>
        </div>

        <div
          class="tt-ev-stat tt-ev-stat--regression"
          data-broken={(@worst["broken_cases_count"] || 0) > 0}
        >
          <span class="tt-ev-stat__label">Worst-case regression</span>
          <strong class="tt-ev-stat__value" data-sign={regression_sign(@worst["delta_pp"])}>
            {format_signed_pp(@worst["delta_pp"])}
          </strong>
          <span class="tt-ev-stat__sub">
            {@worst["broken_cases_count"] || 0} broken · {@worst["healthy_jobs_killed"] || 0} healthy killed
          </span>
        </div>

        <div class="tt-ev-stat">
          <span class="tt-ev-stat__label">Unattended verified jobs</span>
          <strong class="tt-ev-stat__value">{@metrics["unattended_verified_jobs_completed"] || 0}</strong>
        </div>

        <div class="tt-ev-stat">
          <span class="tt-ev-stat__label">Human rescue / workflow cost</span>
          <strong class="tt-ev-stat__value">{format_minutes(@metrics["human_rescue_minutes"])}</strong>
          <span class="tt-ev-stat__sub">{format_usd(@metrics["total_cost_usd"])}</span>
        </div>
      </div>

      <p :if={present?(@worst["summary"])} class="tt-ev-regression-note">
        <strong>Worst-case check:</strong> {@worst["summary"]}
      </p>

      <div :if={@paired != []} class="tt-ev-contrast">
        <div
          :for={item <- @paired}
          class="tt-ev-contrast__pane"
          data-kind={item["status"] || item["kind"]}
        >
          <p class="tt-ev-contrast__tag">{item["label"]} ({item["kind"]})</p>
          <p class="tt-ev-contrast__case"><code>{item["case_id"]}</code></p>
          <p class="tt-ev-contrast__score">
            {item["baseline_outcome"]} → <strong>{item["candidate_outcome"]}</strong>
          </p>
          <p class="tt-ev-contrast__summary">{item["summary"]}</p>
        </div>
      </div>

      <div :if={present?(@gate["environment_check_snippet"])} class="tt-ev-snippet">
        <div class="tt-ev-cmd__head">
          <span class="tt-ev-cmd__label">Environment check guard snippet</span>
          <Primitives.copy_button
            id={"#{@id}-copy-snippet"}
            variant="secondary"
            text={@gate["environment_check_snippet"]}
          >
            Copy guard
          </Primitives.copy_button>
        </div>
        <pre class="tt-ev-code"><code>{@gate["environment_check_snippet"]}</code></pre>
      </div>

      <div :if={present?(@gate["rollback_command"])} class="tt-ev-cmd">
        <div class="tt-ev-cmd__head">
          <span class="tt-ev-cmd__label">One-command rollback to current_skill_md</span>
          <Primitives.copy_button
            id={"#{@id}-copy-rollback"}
            variant="secondary"
            text={@gate["rollback_command"]}
          >
            Copy rollback
          </Primitives.copy_button>
        </div>
        <pre class="tt-ev-code"><code>{@gate["rollback_command"]}</code></pre>
      </div>

      <dl :if={map_size(@decision) > 0} class="tt-ev-decision">
        <div>
          <dt>Pre-experiment plausible gain</dt>
          <dd>{@decision["pre_experiment_plausible_gain"]}</dd>
        </div>
        <div>
          <dt>Limiting assumption</dt>
          <dd>
            <code>{@decision["limiting_assumption_type"]}</code>
            — {@decision["limiting_assumption_note"]}
          </dd>
        </div>
        <div>
          <dt>Reopen trigger</dt>
          <dd>{@decision["reopen_trigger"]}</dd>
        </div>
      </dl>
    </section>
    """
  end

  defp matrix_status_label("passed"), do: "Passed"
  defp matrix_status_label("regressed"), do: "Regressed"
  defp matrix_status_label(_), do: "Untested"

  defp delta_sign(val) when is_number(val) and val > 0, do: "pos"
  defp delta_sign(val) when is_number(val) and val < 0, do: "neg"
  defp delta_sign(_), do: "flat"

  defp regression_sign(val) when is_number(val) and val < 0, do: "neg"
  defp regression_sign(_), do: "flat"

  defp format_signed_pp(val) when is_number(val) do
    rounded = Float.round(val * 1.0, 1)
    prefix = if rounded > 0, do: "+", else: ""
    "#{prefix}#{:erlang.float_to_binary(rounded, decimals: 1)} pp"
  end

  defp format_signed_pp(_), do: "0.0 pp"

  defp format_pct(val) when is_number(val) do
    "#{:erlang.float_to_binary(Float.round(val * 1.0, 1), decimals: 1)}%"
  end

  defp format_pct(_), do: "—"

  defp format_minutes(val) when is_number(val) do
    rounded = Float.round(val * 1.0, 1)

    if rounded == Float.floor(rounded) do
      "#{trunc(rounded)} min"
    else
      "#{:erlang.float_to_binary(rounded, decimals: 1)} min"
    end
  end

  defp format_minutes(_), do: "0 min"

  defp format_usd(val) when is_number(val) do
    "$#{:erlang.float_to_binary(Float.round(val * 1.0, 2), decimals: 2)}"
  end

  defp format_usd(_), do: "$0.00"

  defp present?(val) when is_binary(val), do: String.trim(val) != ""
  defp present?(_), do: false
end
