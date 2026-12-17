defmodule RegentsWeb.Techtree.TrainLive.Show do
  @moduledoc """
  One comparison, reached from Results, the home page's demonstrations and the
  services' tools: the Skill with its links, the task, the original and
  improved Skill's attempts solved on the final test as two bars with the
  verdict, the method with the choosing step's figures, every final-test case,
  the tools, and the report to download.

  The comparison is one committed file (`Regents.Techtree.Train.Comparisons`); a slug
  the folder has no file for is a 404.
  """

  use RegentsWeb, :live_view

  alias RegentsWeb.Techtree.{Format, Layouts}

  alias Regents.Techtree.Train.Comparisons
  alias RegentsWeb.Techtree.Components.{CaseMap, ShareDialog, UpliftProcess}
  alias RegentsWeb.Techtree.ShareCard.{Poster, Story}
  alias RegentsWeb.Techtree.TrainCopy, as: Copy

  @impl true
  def mount(%{"slug" => slug}, _session, socket) do
    case Comparisons.fetch(slug) do
      {:ok, comparison} ->
        share_story =
          case Story.from_comparison(comparison) do
            {:ok, story} -> story
            :error -> nil
          end

        assigns = [
          page_title: comparison.skill.name,
          comparison: comparison,
          share_story: share_story
        ]

        assigns =
          if share_story do
            Keyword.put(assigns, :share_image, %{
              url: Story.absolute_url(share_story.poster_path),
              size: Poster.size(),
              alt: share_story.alt
            })
          else
            assigns
          end

        {:ok, assign(socket, assigns)}

      :error ->
        raise RegentsWeb.NotFoundError, "no comparison has that name"
    end
  end

  # The map handles its own events.
  @impl true
  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.page wide>
      <div class="train">
        <p class="back-link"><.link navigate={~p"/techtree/results"}>← Results</.link></p>

        <header class="page-heading">
          <p class="eyebrow">Demonstration · {Copy.date(@comparison.date)}</p>
          <h1>{@comparison.skill.name}</h1>
          <p class="lede">{@comparison.skill.summary}</p>
          <p class="train-provenance">{Copy.provenance(@comparison)}</p>
          <p class="mk-links">
            <a class="text-link" href="#cases">Explore cases ↓</a>
            <a
              :if={@comparison.skill.improved_github_url}
              href={@comparison.skill.improved_github_url}
              class="text-link"
              target="_blank"
              rel="noopener noreferrer"
            >
              Improved Skill (GitHub) <span aria-hidden="true">↗</span>
            </a>
            <a
              href={@comparison.skill.github_url}
              class="text-link"
              target="_blank"
              rel="noopener noreferrer"
            >
              Base Skill (GitHub) <span aria-hidden="true">↗</span>
            </a>
            <a
              href={@comparison.skill.skills_sh_url}
              class="text-link"
              target="_blank"
              rel="noopener noreferrer"
            >
              skills.sh <span aria-hidden="true">↗</span>
            </a>
          </p>
        </header>

        <section id="task" class="section" aria-labelledby="task-title">
          <h2 id="task-title">Task</h2>
          <p class="train-reading">{@comparison.task}</p>
        </section>

        <section id="result" class="train-lead" aria-labelledby="result-title">
          <h2 id="result-title">Result</h2>
          <p class="train-note">{Copy.final_test(@comparison)}</p>
          <div class="train-bars">
            <.bar id="result-original" label="Original" side={@comparison.final.original} />
            <.bar
              id="result-improved"
              label="Revised"
              side={@comparison.final.improved}
              improved
            />
          </div>
          <dl class="train-facts">
            <div id="result-verdict" data-verdict={@comparison.verdict}>
              <dt>Verdict</dt>
              <dd>{Copy.verdict_name(@comparison)}</dd>
            </div>
            <div>
              <dt>Difference</dt>
              <dd>{Copy.difference(@comparison)}</dd>
            </div>
            <div>
              <dt>Cases</dt>
              <dd>{Copy.changes(@comparison)}</dd>
            </div>
            <div>
              <dt>Chance</dt>
              <dd>{Copy.odds(@comparison)}</dd>
            </div>
          </dl>
          <p class="train-note">{Copy.verdict(@comparison)} {Copy.chance(@comparison)}</p>
          <div :if={@share_story} class="actions">
            <ShareDialog.share_dialog
              id={"share-train-#{@comparison.slug}"}
              story={@share_story}
              label="Share card"
            />
          </div>
        </section>

        <section id="uplift-process" class="section" aria-labelledby="uplift-process-title">
          <h2 id="uplift-process-title">Uplift process</h2>
          <UpliftProcess.workbench
            id={"train-uplift-#{@comparison.slug}"}
            model={UpliftProcess.from_comparison(@comparison)}
            compact
          />
        </section>

        <section id="method" class="section" aria-labelledby="method-title">
          <h2 id="method-title">Method</h2>
          <ol class="train-steps">
            <li :for={{title, words, choices} <- Copy.method(@comparison)}>
              <h3>{title}</h3>
              <p>{words}</p>
              <div
                :if={choices != []}
                id="choosing"
                class="train-bars train-bars--small"
                role="group"
                aria-label={title}
              >
                <.bar
                  :for={{name, side, chosen} <- choices}
                  id={"choosing-#{String.downcase(name)}"}
                  label={name}
                  side={side}
                  improved={chosen}
                />
              </div>
            </li>
          </ol>
        </section>

        <section id="cases" class="section" aria-labelledby="cases-title">
          <h2 id="cases-title">Cases</h2>
          <.live_component
            module={CaseMap}
            id={"case-map-#{@comparison.slug}"}
            comparison={@comparison}
          />
          <h3>Cases by change · {Copy.date(@comparison.date)}</h3>
          <p class="train-note">
            {Copy.worse(@comparison)} Select a case to inspect the question and responses.
          </p>
          <div class="train-table" role="region" aria-labelledby="cases-title" tabindex="0">
            <table>
              <thead>
                <tr>
                  <th scope="col">Case</th>
                  <th scope="col">Original</th>
                  <th scope="col">Revised</th>
                  <th scope="col">Change</th>
                </tr>
              </thead>
              <tbody>
                <tr
                  :for={item <- Copy.by_change(@comparison)}
                  id={"case-#{item.id}"}
                  data-change={item.change}
                >
                  <th scope="row">
                    <.link
                      class="text-link"
                      navigate={~p"/techtree/train/#{@comparison.slug}/cases/#{item.id}"}
                    >
                      <bdi>{item.id}</bdi>
                    </.link>
                  </th>
                  <td>{Copy.solved(item.original, @comparison.repeats)}</td>
                  <td>{Copy.solved(item.improved, @comparison.repeats)}</td>
                  <td>
                    <span class={"train-change train-change--#{item.change}"}>
                      {Copy.change(item)}
                    </span>
                  </td>
                </tr>
              </tbody>
            </table>
          </div>
        </section>

        <section id="tools" class="section" aria-labelledby="tools-title">
          <h2 id="tools-title">Tools</h2>
          <dl class="train-tools">
            <div :for={{term, words} <- Copy.tools(@comparison)}>
              <dt>{term}</dt>
              <dd>{words}</dd>
            </div>
          </dl>
        </section>

        <section id="report" class="section" aria-labelledby="report-title">
          <h2 id="report-title">Report</h2>
          <p class="train-reading">
            The report lists every final-test case with the attempts each version solved, so the
            figures above can be counted again from it.
          </p>
          <div class="train-downloads">
            <a
              class="rg-button rg-button--primary rg-button--no-arrow"
              href={~p"/techtree/train/#{@comparison.slug}/report.json"}
              download={"#{@comparison.slug}.json"}
            >
              <Regent.Icons.icon name="download" /> Report
            </a>
          </div>
          <p class="mk-links">
            <.link
              navigate={~p"/techtree/docs/verify" <> "#blog-section-skill-comparisons"}
              class="text-link"
            >
              How to check it <span aria-hidden="true">→</span>
            </.link>
          </p>
        </section>
      </div>
    </Layouts.page>
    """
  end

  attr :id, :string, required: true
  attr :label, :string, required: true
  attr :side, :map, required: true
  attr :improved, :boolean, default: false

  # One version's row: its name, a bar whose fill is the share of attempts
  # solved, and the figure as text.
  defp bar(assigns) do
    ~H"""
    <div id={@id} class={["train-bar", @improved && "train-bar--improved"]}>
      <span class="train-bar__label">{@label}</span>
      <span class="train-bar__track" aria-hidden="true">
        <span
          class="train-bar__fill"
          style={"inline-size: #{Format.share_pct(@side.solved, @side.attempts)}%"}
        ></span>
      </span>
      <span class="train-bar__figure">
        <span class="train-bar__percent">{Copy.percent(@side)}</span>
        <span class="train-bar__count">{Copy.count(@side)}</span>
      </span>
    </div>
    """
  end
end
