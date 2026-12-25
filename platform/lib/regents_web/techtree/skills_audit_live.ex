defmodule RegentsWeb.Techtree.SkillsAuditLive do
  @moduledoc """
  Public `skills.sh` 3-Tier Adoption Gate Audit Leaderboard at `/techtree/audit`.

  Shows honest paired-contrast `adoption_gate_v1` verdicts across 16 real high-install
  `skills.sh` Skills (48 `(skill, model_tier, effort)` cells, 3.53M installs)
  spanning Frontier (Claude Opus 5.5 · high), Mid-Level / Cloak (Qwen4-35B-A3B · medium),
  and Small / Mobile (Inkling-2-Mini · low), pairing mean gain directly beside
  worst-case regression and Skill Diet code-graduation diagnostics.
  """

  use RegentsWeb, :live_view

  import RegentsWeb.Techtree.Components.Marketing, only: [opening: 1]

  alias Regents.Techtree.Factory.AdoptionGate
  alias Regents.Techtree.SkillsAudit
  alias RegentsWeb.Techtree.Layouts

  @sources [
    %{id: "all", label: "All Audited"},
    %{id: "regents_dogfood", label: "Regents Dogfood"},
    %{id: "skills_sh", label: "skills.sh (16)"}
  ]

  @tiers [
    %{id: "all", label: "All 3 Tiers"},
    %{id: "frontier", label: "Frontier"},
    %{id: "mid_level", label: "Mid-Level / Cloak"},
    %{id: "small_model", label: "Small / Mobile"}
  ]

  @verdicts [
    %{id: "all", label: "All Verdicts"},
    %{id: "adopt_skill_patch", label: "Adopt Skill Patch"},
    %{id: "keep_current_skill", label: "Keep Current Skill"},
    %{id: "graduate_to_environment_check", label: "Graduate to Env Check"}
  ]

  @impl true
  def mount(_params, _session, socket) do
    snap = SkillsAudit.snapshot()
    dogfood = SkillsAudit.dogfood_snapshot()
    all = SkillsAudit.all_skills()

    {:ok,
     assign(socket,
       page_title: "skills.sh & Regents Dogfood Adoption Gate Audit · Techtree",
       snapshot: snap,
       dogfood_snapshot: dogfood,
       all_skills: all,
       source: "all",
       tier: "all",
       verdict: "all",
       query: "",
       sources: @sources,
       tiers: @tiers,
       verdicts: @verdicts,
       skills: all
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    source = SkillsAudit.normalize_source(params["source"])
    tier = SkillsAudit.normalize_tier(params["tier"])
    verdict = SkillsAudit.normalize_verdict(params["verdict"])
    q = params |> Map.get("q", "") |> to_string() |> String.trim()

    filtered =
      SkillsAudit.filter_skills(
        socket.assigns.all_skills,
        %{"source" => source, "tier" => tier, "verdict" => verdict, "q" => q}
      )

    {:noreply,
     assign(socket, source: source, tier: tier, verdict: verdict, query: q, skills: filtered)}
  end

  @impl true
  def handle_event("select_source", %{"source" => source}, socket) do
    {:noreply,
     push_patch(socket,
       to:
         filter_path(
           SkillsAudit.normalize_source(source),
           socket.assigns.tier,
           socket.assigns.verdict,
           socket.assigns.query
         )
     )}
  end

  def handle_event("select_tier", %{"tier" => tier}, socket) do
    {:noreply,
     push_patch(socket,
       to:
         filter_path(
           socket.assigns.source,
           SkillsAudit.normalize_tier(tier),
           socket.assigns.verdict,
           socket.assigns.query
         )
     )}
  end

  def handle_event("select_verdict", %{"verdict" => verdict}, socket) do
    {:noreply,
     push_patch(socket,
       to:
         filter_path(
           socket.assigns.source,
           socket.assigns.tier,
           SkillsAudit.normalize_verdict(verdict),
           socket.assigns.query
         )
     )}
  end

  def handle_event("search", %{"q" => q}, socket) when is_binary(q) do
    {:noreply,
     push_patch(socket,
       to:
         filter_path(
           socket.assigns.source,
           socket.assigns.tier,
           socket.assigns.verdict,
           String.trim(q)
         )
     )}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  defp filter_path(source, tier, verdict, q) do
    params =
      %{}
      |> maybe_put("source", source, "all")
      |> maybe_put("tier", tier, "all")
      |> maybe_put("verdict", verdict, "all")
      |> maybe_put("q", q, "")

    if map_size(params) == 0,
      do: "/techtree/audit",
      else: "/techtree/audit?" <> URI.encode_query(params)
  end

  defp maybe_put(map, _key, val, default) when val == default, do: map
  defp maybe_put(map, key, val, _default), do: Map.put(map, key, val)

  defp visible_tier_keys("all"), do: ["frontier", "mid_level", "small_model"]
  defp visible_tier_keys(tier), do: [tier]

  defp tier_short_label("frontier"), do: "Frontier · Opus 5.5 (high)"
  defp tier_short_label("mid_level"), do: "Cloak · Qwen4-35B (med)"
  defp tier_short_label("small_model"), do: "Mobile · Inkling-2-Mini (low)"
  defp tier_short_label(other), do: other

  defp format_signed_pp(val) when is_number(val) and val > 0,
    do: "+#{:erlang.float_to_binary(val * 1.0, decimals: 1)} pp"

  defp format_signed_pp(val) when is_number(val),
    do: "#{:erlang.float_to_binary(val * 1.0, decimals: 1)} pp"

  defp format_signed_pp(_), do: "0.0 pp"

  defp format_int(n) when is_integer(n) do
    n
    |> Integer.to_string()
    |> String.reverse()
    |> String.replace(~r/(\d{3})(?=\d)/, "\\1,")
    |> String.reverse()
  end

  defp format_int(_), do: "0"

  @impl true
  def render(assigns) do
    counts = assigns.snapshot["verdict_counts"] || %{}
    assigns = assign(assigns, counts: counts)

    ~H"""
    <Layouts.page wide flush>
      <.opening
        id="skills-audit-opening"
        eyebrow="Techtree · Public Adoption Gate Audit (skills.sh)"
        title="Which Popular Skills Actually Help vs. Hurt?"
        line={"Every row below runs our paired-contrast adoption_gate_v1 check across #{@snapshot["skills_audited"]} high-install skills.sh Skills (#{format_int(@snapshot["cumulative_skills_sh_installs"])} installs · #{@snapshot["total_tier_verdict_cells"]} model-tier cells), placing average gain directly beside worst-case regression and Skill Diet code-graduation diagnostics."}
        more="Transfer is never assumed: each cell records its exact tested (target_model, target_effort, harness). When a Skill bloats context or causes a regression on a smaller model, we say Keep Current Skill or Graduate to Environment Check."
        shape={1}
        icon="check"
        book_call={false}
      >
        <:actions>
          <a
            id="audit-run-own-skill"
            class="rg-button rg-button--primary"
            href="/techtree/services/skills?mode=adoption_gate#skills-instant-checkout"
          >
            Run Adoption Gate on Your Skill ($1–$5)
          </a>
          <a
            id="audit-markdown-link"
            class="rg-button rg-button--secondary"
            href="/techtree/audit.md"
          >
            Read / Copy as Markdown
          </a>
          <a
            id="audit-json-api-link"
            class="rg-button rg-button--secondary"
            href="/api/v1/techtree/skills/audit"
          >
            Audit JSON API
          </a>
        </:actions>
      </.opening>

      <section id="skills-audit-summary" class="tt-ev-section" aria-label="Audit summary">
        <div class="tt-ev-headline">
          <div class="tt-ev-stat">
            <span class="tt-ev-stat__label">Adopt Skill Patch</span>
            <strong class="tt-ev-stat__value" data-sign="positive">
              {@counts["adopt_skill_patch"] || 0} / {@snapshot["total_tier_verdict_cells"]}
            </strong>
            <span class="tt-ev-stat__sub">Verified held-out gain, 0 severe regressions</span>
          </div>
          <div class="tt-ev-stat">
            <span class="tt-ev-stat__label">Keep Current Skill</span>
            <strong class="tt-ev-stat__value">
              {@counts["keep_current_skill"] || 0} / {@snapshot["total_tier_verdict_cells"]}
            </strong>
            <span class="tt-ev-stat__sub">Already saturated or regressed on target tier</span>
          </div>
          <div class="tt-ev-stat">
            <span class="tt-ev-stat__label">Graduate to Env Check</span>
            <strong class="tt-ev-stat__value">
              {@counts["graduate_to_environment_check"] || 0} / {@snapshot["total_tier_verdict_cells"]}
            </strong>
            <span class="tt-ev-stat__sub">Deterministic rule moved from prose into code</span>
          </div>
          <div class="tt-ev-stat">
            <span class="tt-ev-stat__label">Blind Held-Out Runs</span>
            <strong class="tt-ev-stat__value">
              {@snapshot["total_blind_tier_task_evals"]}
            </strong>
            <span class="tt-ev-stat__sub">
              {@snapshot["frozen_final_tasks_per_tier"]} frozen final tasks × 3 tiers
            </span>
          </div>
        </div>

        <div class="tt-ev-filters" role="region" aria-label="Filter audited Skills">
          <div class="tt-ev-filter-group">
            <button
              :for={s <- @sources}
              type="button"
              id={"audit-source-#{s.id}"}
              class={[
                "rg-button",
                if(@source == s.id, do: "rg-button--primary", else: "rg-button--secondary")
              ]}
              phx-click="select_source"
              phx-value-source={s.id}
            >
              {s.label}
            </button>
          </div>

          <div class="tt-ev-filter-group">
            <button
              :for={t <- @tiers}
              type="button"
              id={"audit-tier-#{t.id}"}
              class={[
                "rg-button",
                if(@tier == t.id, do: "rg-button--primary", else: "rg-button--secondary")
              ]}
              phx-click="select_tier"
              phx-value-tier={t.id}
            >
              {t.label}
            </button>
          </div>

          <div class="tt-ev-filter-group">
            <button
              :for={v <- @verdicts}
              type="button"
              id={"audit-verdict-#{v.id}"}
              class={[
                "rg-button",
                if(@verdict == v.id, do: "rg-button--primary", else: "rg-button--secondary")
              ]}
              phx-click="select_verdict"
              phx-value-verdict={v.id}
            >
              {v.label}
            </button>
          </div>

          <form phx-change="search" phx-submit="search" class="tt-ev-search">
            <label for="audit-search-q" class="sr-only">Search audited Skills</label>
            <input
              id="audit-search-q"
              type="search"
              name="q"
              value={@query}
              placeholder="Filter by skill, repo, or domain…"
              autocomplete="off"
            />
          </form>
        </div>

        <div :if={@skills == []} id="skills-audit-empty" class="tt-ev-empty" role="status">
          <p>No audited Skills matched your current filter.</p>
        </div>

        <div :if={@skills != []} id="skills-audit-grid" class="tt-ev-grid">
          <article :for={skill <- @skills} id={"audit-skill-#{skill["slug"]}"} class="tt-ev-card">
            <header class="tt-ev-card__head">
              <div class="tt-ev-card__identity">
                <p class="tt-ev-card__maker">
                  <%= if skill["source"] == "regents_dogfood" do %>
                    Regents Dogfood · {skill["domain"]} · {skill["frozen_tasks"] || 0} frozen tasks · {skill[
                      "orig_chars"
                    ]} chars
                  <% else %>
                    {skill["domain"]} · {format_int(skill["installs"])} installs · {skill[
                      "orig_chars"
                    ]} chars
                  <% end %>
                </p>
                <h2 class="tt-ev-card__name">
                  <a
                    href={skill["url"]}
                    target="_blank"
                    rel="noopener noreferrer"
                    class="tt-ev-card__link"
                  >
                    {skill["skills_sh_id"]}
                  </a>
                </h2>
              </div>
              <span class="tt-ev-verdict" data-tone="neutral">
                Diet: {get_in(skill, ["skill_diet", "rules_graduated_to_code"]) || 0} code guard(s) · -{get_in(
                  skill,
                  ["skill_diet", "token_reduction_pct"]
                ) || 0}% tok
              </span>
            </header>

            <div class="tt-ev-tiers">
              <div
                :for={tkey <- visible_tier_keys(@tier)}
                :if={is_map(get_in(skill, ["tiers", tkey]))}
                class="tt-ev-bottom-line"
                data-tone={AdoptionGate.verdict_meta(get_in(skill, ["tiers", tkey, "verdict"])).tone}
              >
                <% cell = get_in(skill, ["tiers", tkey]) %>
                <% meta = AdoptionGate.verdict_meta(cell["verdict"]) %>
                <p class="tt-ev-bottom-line__headline">
                  <strong>{cell["label"] || tier_short_label(tkey)}:</strong>
                  <span class="tt-ev-verdict" data-tone={meta.tone}>
                    {meta.short_label}
                  </span>
                  · Mean {format_signed_pp(cell["mean_gain_pp"])} · Worst {format_signed_pp(
                    cell["worst_case_regression_pp"]
                  )} ({cell["baseline_pct"]}% → {cell["candidate_pct"]}%)
                </p>
                <p class="tt-ev-bottom-line__next">
                  {cell["bottom_line"]}
                </p>
              </div>
            </div>
          </article>
        </div>
      </section>
    </Layouts.page>
    """
  end
end
