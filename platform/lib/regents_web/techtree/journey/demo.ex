defmodule RegentsWeb.Techtree.Journey.Demo do
  @moduledoc """
  The demo that closes Techtree's journey: each published comparison as a choice, and
  the chosen one's final test case by case on a board, where any case can be picked.

  The component holds the chosen comparison and the picked case, and always renders
  the finished, true board. The `TechtreeDemo` hook only replays the final test toward
  it, so a patch that lands mid-replay ends on the truth.
  """

  use Phoenix.LiveComponent

  alias RegentsWeb.Components.{Journey, RegentLinks, TelemetryCard}
  alias RegentsWeb.Techtree.TrainCopy

  @impl true
  def update(%{reading: %{comparisons: comparisons, told: told}} = assigns, socket) do
    [first | _] = told.cases

    {:ok,
     socket
     |> assign(id: assigns.id, comparisons: comparisons)
     |> assign_new(:chosen, fn -> told end)
     |> assign_new(:picked, fn -> first end)}
  end

  @impl true
  def handle_event("choose", %{"slug" => slug}, socket) do
    case Enum.find(socket.assigns.comparisons, &(&1.slug == slug)) do
      nil ->
        {:noreply, socket}

      chosen when chosen.slug == socket.assigns.chosen.slug ->
        {:noreply, socket}

      %{cases: [first | _]} = chosen ->
        {:noreply, assign(socket, chosen: chosen, picked: first)}
    end
  end

  def handle_event("pick", %{"case" => id}, socket) do
    case Enum.find(socket.assigns.chosen.cases, &(&1.id == id)) do
      nil -> {:noreply, socket}
      picked -> {:noreply, assign(socket, picked: picked)}
    end
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  def render(assigns) do
    ~H"""
    <section id={@id} class="section journey ttj-palette ttj-demo" aria-labelledby={"#{@id}-title"}>
      <div class="shead">
        <h2 class="shead__title" id={"#{@id}-title"}>Held-out Skill diagnostics</h2>
        <p class="shead__lede">
          Diagnostic accuracy proof on public Skills using cases held back for the final test
          (held-out pass rate only — end-to-end Cost per Successful Task accounting is shown below).
        </p>
        <p class="ttj-eval-meta">
          <span>
            <span class="label">Model taking the eval</span>
            <strong>{TrainCopy.model_name(@chosen)}</strong>
            <code>{@chosen.agent.model}</code>
          </span>
          <span>
            <span class="label">Scorer</span>
            <strong>{TrainCopy.scorer_name(@chosen)}</strong> (held-out exact match)
          </span>
        </p>
      </div>

      <div class="ttj-picks">
        <div id={"#{@id}-picks-nav"} class="ttj-picks__bar" data-picks-nav phx-update="ignore">
          <span class="ttj-picks__count label">
            {length(@comparisons)} public Skill demonstrations — scroll to compare
          </span>
          <div class="ttj-picks__arrows">
            <button
              type="button"
              class="ttj-picks__nav"
              data-picks-dir="-1"
              aria-label="Scroll demonstrations left"
            >
              <Regent.Icons.icon name="chevron-left" class="icon" />
            </button>
            <button
              type="button"
              class="ttj-picks__nav"
              data-picks-dir="1"
              aria-label="Scroll demonstrations right"
            >
              <Regent.Icons.icon name="chevron-right" class="icon" />
            </button>
          </div>
        </div>
        <div
          id={"#{@id}-picks-rail"}
          class="ttj-picks__set"
          role="radiogroup"
          aria-label="Skill demonstrations"
          data-picks-rail
          phx-hook="TelemetryDeck"
        >
          <div
            :for={{comparison, index} <- Enum.with_index(@comparisons)}
            class="ttj-pick"
            data-chosen={comparison.slug == @chosen.slug}
            data-tcard
            data-card-tone={TelemetryCard.tone_for(index)}
            data-card-interactive
          >
            <button
              type="button"
              class="ttj-pick__select"
              role="radio"
              aria-checked={to_string(comparison.slug == @chosen.slug)}
              phx-click="choose"
              phx-value-slug={comparison.slug}
              phx-target={@myself}
            >
              <span class="rg-tcard__top ttj-pick__top">
                <span class="ttj-pick__eval">
                  {TrainCopy.model_name(comparison)} · {TrainCopy.eval_name(comparison)}
                </span>
                <TelemetryCard.glyph kind={TelemetryCard.glyph_for(index)} />
              </span>
              <TelemetryCard.bar_track
                rows={comparison_bars(comparison)}
                class="ttj-pick__bars"
              />
              <span class="ttj-pick__name">{comparison.skill.name}</span>
              <span class="ttj-pick__figures">
                <span class="ttj-pick__figure">
                  <span class="label">Original</span>
                  <strong data-telemetry-count>{TrainCopy.percent(comparison.final.original)}</strong>
                </span>
                <span class="ttj-pick__figure">
                  <span class="label">Revised</span>
                  <strong data-telemetry-count>{TrainCopy.percent(comparison.final.improved)}</strong>
                </span>
              </span>
              <span class="chip chip--on">{TrainCopy.verdict_name(comparison)}</span>
            </button>
            <div class="ttj-pick__actions">
              <a class="ttj-pick__results" href={"/techtree/train/#{comparison.slug}"}>
                Results <Regent.Icons.icon name="arrow-right" class="icon" />
              </a>
              <a
                :if={comparison.skill.improved_github_url}
                class="ttj-pick__github"
                href={comparison.skill.improved_github_url}
                target="_blank"
                rel="noopener noreferrer"
                aria-label={"Improved #{comparison.skill.name} Skill on GitHub, opens in a new tab"}
                title="Improved Skill on GitHub"
              >
                <RegentLinks.source_icon kind={:github} />
              </a>
              <a
                class="ttj-pick__base"
                href={comparison.skill.github_url}
                target="_blank"
                rel="noopener noreferrer"
              >
                Base Skill<span class="visually-hidden">, opens in a new tab</span>
                <Regent.Icons.icon name="arrow-up-right" class="icon" />
              </a>
            </div>
          </div>
        </div>
      </div>

      <div
        id={"#{@id}-board"}
        class="ttj-board"
        phx-hook="TechtreeDemo"
        data-slug={@chosen.slug}
      >
        <div class="ttj-board__test">
          <svg
            class="ttj-board__wire"
            viewBox="0 0 100 4"
            preserveAspectRatio="none"
            aria-hidden="true"
          >
            <Journey.wire name="attempts" d="M0 2 H100" comet />
          </svg>
          <div class="ttj-cases" role="group" aria-label="Final-test cases">
            <button
              :for={test_case <- @chosen.cases}
              type="button"
              class="ttj-case"
              data-change={test_case.change}
              aria-pressed={to_string(test_case.id == @picked.id)}
              aria-label={case_name(test_case, @chosen.repeats)}
              phx-click="pick"
              phx-value-case={test_case.id}
              phx-target={@myself}
            >
              <span class="ttj-case__row">
                <span
                  :for={attempt <- 1..@chosen.repeats}
                  class={["ttj-case__pip", attempt <= test_case.original && "ttj-case__pip--on"]}
                ></span>
              </span>
              <span class="ttj-case__row ttj-case__row--revised">
                <span
                  :for={attempt <- 1..@chosen.repeats}
                  class={["ttj-case__pip", attempt <= test_case.improved && "ttj-case__pip--on"]}
                ></span>
              </span>
            </button>
          </div>
          <p class="ttj-picked" aria-live="polite">
            <code class="ttj-picked__id">{@picked.id}</code>
            <span class="ttj-picked__figures">
              <span>Original {TrainCopy.solved(@picked.original, @chosen.repeats)}</span>
              <span>Revised {TrainCopy.solved(@picked.improved, @chosen.repeats)}</span>
              <span class="ttj-picked__change" data-change={@picked.change}>
                {TrainCopy.change(@picked)}
              </span>
            </span>
          </p>
          <button type="button" class="btn btn--secondary ttj-replay" data-replay>
            <Regent.Icons.icon name="rotate-ccw" class="icon" /> Replay
          </button>
        </div>

        <div class="ttj-board__summaries">
          <div
            :for={comparison <- @comparisons}
            class="ttj-summary"
            data-shown={comparison.slug == @chosen.slug}
          >
            <div class="ttj-summary__figures">
              <div class="ttj-summary__figure">
                <span class="label">Original</span>
                <strong data-count>{TrainCopy.percent(comparison.final.original)}</strong>
                <span>{TrainCopy.count(comparison.final.original)}</span>
              </div>
              <div class="ttj-summary__figure">
                <span class="label">Revised</span>
                <strong data-count>{TrainCopy.percent(comparison.final.improved)}</strong>
                <span>{TrainCopy.count(comparison.final.improved)}</span>
              </div>
            </div>
            <p class="ttj-summary__changes">{TrainCopy.changes(comparison)}</p>
            <dl class="ttj-summary__eval">
              <div>
                <dt class="label">Model</dt>
                <dd>
                  <strong>{TrainCopy.model_name(comparison)}</strong>
                  <code>{comparison.agent.model}</code>
                </dd>
              </div>
              <div>
                <dt class="label">Eval</dt>
                <dd>
                  <strong>{TrainCopy.eval_name(comparison)}</strong> — {comparison.task}
                </dd>
              </div>
            </dl>
            <p class="ttj-summary__line">
              {comparison.skill.maker}’s public Skill, on {comparison.split.final} held-out final-test cases asked {comparison.repeats} times each, scored with {TrainCopy.scorer_name(
                comparison
              )}.
            </p>
            <p class="chip chip--on ttj-summary__verdict" data-lit>
              <Journey.lit />{TrainCopy.verdict_name(comparison)}
            </p>
            <p class="ttj-summary__sentence">{outcome(comparison)}</p>
            <div class="ttj-summary__links">
              <a class="go" href={"/techtree/train/#{comparison.slug}"}>
                Results <Regent.Icons.icon name="arrow-right" class="icon" />
              </a>
              <a
                :if={comparison.skill.improved_github_url}
                class="go ttj-summary__github"
                href={comparison.skill.improved_github_url}
                target="_blank"
                rel="noopener noreferrer"
              >
                <RegentLinks.source_icon kind={:github} />
                Improved Skill<span class="visually-hidden">, opens in a new tab</span>
                <Regent.Icons.icon name="arrow-up-right" class="icon" />
              </a>
              <a
                class="go"
                href={comparison.skill.github_url}
                target="_blank"
                rel="noopener noreferrer"
              >
                Base Skill<span class="visually-hidden">, opens in a new tab</span>
                <Regent.Icons.icon name="arrow-up-right" class="icon" />
              </a>
              <a
                class="go"
                href={comparison.skill.skills_sh_url}
                target="_blank"
                rel="noopener noreferrer"
              >
                skills.sh<span class="visually-hidden">, opens in a new tab</span>
                <Regent.Icons.icon name="arrow-up-right" class="icon" />
              </a>
            </div>
          </div>
          <a class="go ttj-board__all" href="/techtree/results">
            All results <Regent.Icons.icon name="arrow-right" class="icon" />
          </a>
        </div>
      </div>

      <aside
        id={"#{@id}-cost-ledger"}
        class="ttj-ledger"
        aria-labelledby={"#{@id}-cost-ledger-title"}
      >
        <div class="ttj-ledger__head">
          <h3 id={"#{@id}-cost-ledger-title"}>
            How pilots report Cost per Successful Task (paired workflow ledger)
          </h3>
          <p class="ttj-ledger__scope">
            The public Skill runs above measure held-out diagnostic accuracy. Customer pilots also
            report a paired end-to-end execution ledger using the exact denominator rule below:
            <code>
              Total execution spend (including failed &amp; retried attempts) ÷ Distinct successful original tasks
            </code>
            — reported as <strong>undefined</strong>
            (never $0) when distinct successes are 0.
          </p>
        </div>
        <div class="ttj-ledger__table-wrap">
          <table class="ttj-ledger__table">
            <thead>
              <tr>
                <th scope="col">Paired run (illustrative)</th>
                <th scope="col">Execution spend (incl. retries)</th>
                <th scope="col">Distinct successful tasks</th>
                <th scope="col">Cost per successful task</th>
              </tr>
            </thead>
            <tbody>
              <tr>
                <td>Baseline workflow (100 tasks)</td>
                <td>$4.00</td>
                <td>80</td>
                <td><strong>$0.05</strong></td>
              </tr>
              <tr>
                <td>Lower-spend / lower-pass candidate (−25% spend)</td>
                <td>$3.00</td>
                <td>50</td>
                <td><strong>$0.06</strong> (+20% worse)</td>
              </tr>
              <tr>
                <td>Zero-success failure run</td>
                <td>$3.00</td>
                <td>0</td>
                <td><strong>undefined</strong> (never $0)</td>
              </tr>
            </tbody>
          </table>
        </div>
        <p class="ttj-ledger__footnote">
          Illustrative accounting example (not a customer claim). Ongoing execution spend is
          reported separately from any one-time pilot fee, pinned to provider list pricing dated
          2026-12-07.
        </p>
      </aside>
    </section>
    """
  end

  # Every comparison shown here is Improved, so the outcome needs only who improved
  # the Skill and by how many attempts.
  defp outcome(%{final: %{original: original, improved: improved}} = comparison),
    do:
      "#{improver(comparison)} solved #{improved.solved - original.solved} more attempts than the original."

  defp improver(%{selected: :rewrite}), do: "The Techtree rewrite"
  defp improver(comparison), do: TrainCopy.revision(comparison)

  defp comparison_bars(%{final: %{original: orig, improved: imp}, verdict: verdict}) do
    [
      %{
        label: "Original",
        value: TrainCopy.percent(orig),
        pct: ratio_pct(orig),
        highlight?: false
      },
      %{
        label: "Revised",
        value: TrainCopy.percent(imp),
        pct: ratio_pct(imp),
        highlight?: verdict == :improved
      }
    ]
  end

  defp ratio_pct(%{solved: solved, attempts: attempts}) when attempts > 0,
    do: Float.round(solved * 100 / attempts, 1)

  defp ratio_pct(_), do: 0.0

  defp case_name(test_case, repeats),
    do:
      "#{test_case.id}: Original #{TrainCopy.solved(test_case.original, repeats)}, " <>
        "Revised #{TrainCopy.solved(test_case.improved, repeats)}"
end
