defmodule RegentsWeb.PaperProDailyLive do
  @moduledoc "The Paper Pro Daily page in the product shell; `RegentsWeb.ShellLive.PaperProDaily` keeps its feed."
  use Phoenix.Component

  alias Phoenix.LiveView.JS
  alias RegentsWeb.Components.PaperActivityCalendar
  alias RegentsWeb.PaperProDaily.{Discovery, Reading}

  @analysis_prompt """
  Please read and analyze this paper in full: [paper link]

  After your review, write the following responses. Keep your ideas concise and result-backed from the paper.

  1. General ideation on the impact and Importance of the paper
  2. Specific ideation related to the Regents Labs products (regents.sh and related web platforms), and any connections to agentic research, agentic science, agentic commerce, agentic onchain finance, and AI swarms/fleets.
  3. Any negative issues or problems you see in the results, methodology or experiments in the paper.
  4. The next steps you would research or test in order to extend the results of the paper, either new directions of research, or to verify or falsify certain claims.
  5. A conclusion on why this paper matters now in 2026, and what would have to happen for it to become a well-known paper in 2031.

  Be honest in all responses.
  """

  attr(:paper, :map, default: nil)
  attr(:research_list, :list, required: true)
  attr(:research_list_expanded?, :boolean, required: true)
  attr(:streams, :map, required: true)
  attr(:more?, :boolean, required: true)
  attr(:shown, :integer, required: true)

  def page(assigns) do
    assigns = assign(assigns, :analysis_prompt, @analysis_prompt)

    ~H"""
    <div
      id="paper-daily-top"
      tabindex="-1"
      phx-hook=".PaperNavigation"
      data-paper={@paper && @paper.anchor}
    >
      <section
        :if={@paper}
        id="paper-daily-detail"
        class="rg-blog rg-sheet paper-daily"
        aria-labelledby="paper-reading-title"
      >
        <.link patch="/paper-pro-daily">All research</.link>
        <.paper id={"reading-#{@paper.id}"} paper={@paper} standalone />
      </section>
      <section
        :if={is_nil(@paper) || @shown > 0}
        id="paper-daily-feed"
        hidden={not is_nil(@paper)}
        class="rg-blog rg-sheet paper-daily"
        aria-labelledby="paper-daily-title"
      >
        <header class="rg-blog__intro">
          <h1 id="paper-daily-title">Paper Pro Daily</h1>
          <p>
            A research paper each day, read with ChatGPT Astra 6 Pro. Archive dates show Regents posting date (UTC), separate from each paper's original publication date — cite the original paper link as primary source evidence.
          </p>
          <.view_switch active={:list} />
          <div class="paper-daily__actions">
            <Regent.Primitives.copy_button
              id="paper-daily-copy-page"
              url="/paper-pro-daily.md"
            >
              Copy Page
            </Regent.Primitives.copy_button>
            <Regent.Primitives.button
              id="paper-daily-view-prompt"
              variant="secondary"
              aria-haspopup="dialog"
              aria-controls="paper-daily-prompt-dialog"
              phx-click={JS.dispatch("regents:open", to: "#paper-daily-prompt-dialog")}
            >
              View Prompt
            </Regent.Primitives.button>
          </div>
        </header>

        <PaperActivityCalendar.render
          id="paper-list-activity"
          papers={@research_list}
          mode={:list}
        />

        <nav
          :if={@research_list != []}
          id="paper-daily-research"
          class="paper-daily__research"
          aria-labelledby="paper-daily-research-title"
        >
          <h2 id="paper-daily-research-title">Research List</h2>
          <ol
            id="paper-daily-research-list"
            tabindex={if @research_list_expanded?, do: "0"}
            class={[
              "paper-daily__research-list",
              @research_list_expanded? && "paper-daily__research-list--expanded"
            ]}
          >
            <li
              :for={{paper, index} <- Enum.with_index(@research_list)}
              hidden={!@research_list_expanded? && index >= 5}
            >
              <.link patch={"/paper-pro-daily/#{paper.anchor}"} data-paper-link>{paper.title}</.link>
            </li>
          </ol>
          <p
            :if={@research_list_expanded?}
            id="paper-daily-research-scroll-cue"
            class="paper-daily__scroll-cue"
            phx-hook="ResearchScrollCue"
            data-scroll-target="paper-daily-research-list"
          >
            <span data-scroll-chevron aria-hidden="true">
              <svg viewBox="0 0 24 24" fill="none">
                <path d="m6 9 6 6 6-6" stroke="currentColor" stroke-width="2" />
              </svg>
            </span>
            <span>Scroll for more papers</span>
          </p>
          <Regent.Primitives.button
            :if={length(@research_list) > 5}
            id="paper-daily-research-toggle"
            variant="secondary"
            aria-controls="paper-daily-research-list"
            aria-expanded={to_string(@research_list_expanded?)}
            phx-click="toggle_research_list"
          >
            {if @research_list_expanded?, do: "Show less", else: "Show more"}
          </Regent.Primitives.button>
        </nav>

        <ol id="paper-daily-list" class="paper-daily__list" phx-update="stream" role="list">
          <li :for={{dom_id, day} <- @streams.days} id={dom_id}>
            <.day id={dom_id} papers={day.papers} />
          </li>
        </ol>

        <p
          :if={@more?}
          id="paper-daily-more"
          class="paper-daily__more"
          role="status"
          phx-hook="InfiniteScroll"
          data-event="load_more"
          data-cursor={@shown}
        >
          Loading more papers…
        </p>
        <p :if={@shown == 0} class="paper-daily__more">No papers yet.</p>
        <div :if={!@more? && @shown > 0} class="paper-daily__end">
          <a
            href="#paper-daily-top"
            class="rg-button rg-button--secondary"
            id="paper-daily-return-top"
          >
            Return to top
          </a>
        </div>
      </section>
    </div>
    <Regent.Structure.dialog
      id="paper-daily-prompt-dialog"
      class="paper-daily__prompt-dialog"
      aria-labelledby="paper-daily-prompt-title"
      phx-hook="InfoDialog"
    >
      <h2 id="paper-daily-prompt-title">Prompt to ChatGPT Pro for Paper Analysis</h2>
      <pre id="paper-daily-analysis-prompt">{@analysis_prompt}</pre>
      <div class="paper-daily__actions">
        <Regent.Primitives.copy_button
          id="paper-daily-copy-prompt"
          target="paper-daily-analysis-prompt"
        >
          Copy prompt
        </Regent.Primitives.copy_button>
        <form method="dialog">
          <Regent.Primitives.button variant="secondary" type="submit">Close</Regent.Primitives.button>
        </form>
      </div>
    </Regent.Structure.dialog>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".PaperNavigation">
      export default {
        mounted() {
          this.reading = this.el.dataset.paper
          this.scroller = this.el.closest("#app-shell-scroller")
          this.rememberDay = event => {
            const link = event.target instanceof Element && event.target.closest("[data-paper-link]")
            if (link) this.activityOrigin = {
              href: link.getAttribute("href"),
              day: link.dataset.activityDay
            }
          }
          this.el.addEventListener("click", this.rememberDay, true)
          this.remember = () => {
            if (this.el.dataset.paper) return
            this.scroll = {
              shell: this.scroller.scrollTop,
              page: window.scrollY,
              list: document.getElementById("paper-daily-research-list")?.scrollTop || 0
            }
          }
          // Capture before the shell resets the scroller for a new destination,
          // including a browser Forward after the reader has moved in the feed.
          window.addEventListener("phx:before-navigate", this.remember)
        },
        updated() {
          const reading = this.el.dataset.paper
          if (reading === this.reading) return
          const previous = this.reading
          this.reading = reading
          if (reading) {
            document.getElementById("paper-reading-title")?.focus({preventScroll: true})
            this.el.scrollIntoView({block: "start", behavior: "instant"})
          } else if (this.scroll) {
            const href = `/paper-pro-daily/${previous}`
            const day = this.activityOrigin?.href === href && this.activityOrigin.day
            const trigger = day && this.el.querySelector(
              `[data-activity-cell][data-activity-day="${CSS.escape(day)}"]`
            )
            const listLink = this.el.querySelector(
              `#paper-daily-research-list [data-paper-link][href="${href}"]`
            )
            const returnFocus = trigger || listLink
            returnFocus?.focus({preventScroll: true})
            const list = document.getElementById("paper-daily-research-list")
            if (list) list.scrollTop = this.scroll.list
            this.scroller.scrollTop = this.scroll.shell
            window.scrollTo({top: this.scroll.page, behavior: "instant"})
          }
        },
        destroyed() {
          window.removeEventListener("phx:before-navigate", this.remember)
          this.el.removeEventListener("click", this.rememberDay, true)
        }
      }
    </script>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".PaperMath">
      // The same local KaTeX the blog uses; a paper added by scrolling gets its maths too.
      const mathModuleURL = "/assets/regent-blog/katex.mjs"

      export default {
        mounted() {
          const equations = [...this.el.querySelectorAll("[data-math-style]")]
          if (!equations.length) return

          import(mathModuleURL)
            .then(({default: katex}) => {
              for (const equation of equations) {
                try {
                  katex.render(equation.textContent, equation, {
                    displayMode: equation.dataset.mathStyle === "display",
                    output: "mathml", trust: false, throwOnError: true, maxExpand: 1000, maxSize: 20,
                  })
                  equation.dataset.mathReady = "true"
                } catch {
                  equation.dataset.mathReady = "error"
                }
              }
            })
            .catch(() => {
              for (const equation of equations) equation.dataset.mathReady = "error"
            })
        }
      }
    </script>
    """
  end

  attr(:exploration, :map, required: true)
  attr(:selected, :map, default: nil)
  attr(:preview, :map, default: nil)
  attr(:focus?, :boolean, default: false)
  attr(:filter_error?, :boolean, default: false)

  def map(assigns) do
    %{graph: graph, results: results, filters: filters} = assigns.exploration
    nodes = Map.new(graph.nodes, &{&1.id, &1})
    matches = MapSet.new(results, & &1.id)
    preview_id = if assigns.preview, do: assigns.preview.id

    connections =
      if assigns.focus?, do: connections(graph.relationships, nodes, preview_id), else: []

    pattern = highlight_pattern(filters.q)

    assigns =
      assign(assigns,
        graph: graph,
        results: results,
        filters: filters,
        pattern: pattern,
        matches: matches,
        counts: Enum.frequencies_by(results, & &1.topic),
        filtering?: map_size(Discovery.params(filters)) > 0,
        connections: connections,
        connected_ids: MapSet.new(connections, & &1.node.id)
      )

    ~H"""
    <section class="paper-map rg-sheet" aria-labelledby="paper-map-title">
      <header class="paper-map__intro">
        <div>
          <p class="paper-map__collection">Paper Pro Daily</p>
          <h1 id="paper-map-title">Research Map</h1>
          <p>
            Filter the archive by topic or Regents posting date (UTC) — active filters persist in this URL for sharing and reproducible API exports.
          </p>
        </div>
        <.view_switch active={:map} />
      </header>

      <div
        id="paper-map-explore"
        class="paper-map__figure"
        phx-hook="PaperMap"
        phx-mounted={JS.ignore_attributes(["data-map-ui-ready", "data-map-sheet-open"])}
        data-map-query={@filters.q}
        data-map-filtering={to_string(@filtering?)}
        data-map-focused={to_string(@focus?)}
      >
        <PaperActivityCalendar.render
          id="paper-map-activity"
          papers={@graph.nodes}
          mode={:map}
        />

        <.map_filters
          filters={@filters}
          graph={@graph}
          counts={@counts}
          filtering?={@filtering?}
          error?={@filter_error?}
        />

        <Regent.Primitives.button
          id="paper-map-browse"
          class="paper-map__sheet-open"
          variant="secondary"
          arrow={false}
          data-map-sheet="open"
          aria-controls="paper-map-browser"
          aria-expanded="false"
          phx-mounted={JS.ignore_attributes(["aria-expanded", "hidden"])}
        >
          <Regent.Icons.icon name="list" /> Browse {paper_count(length(@results))}
        </Regent.Primitives.button>

        <div class="paper-map__layout">
          <div
            id="paper-map"
            class="paper-map__board"
            data-map-board
            phx-mounted={JS.ignore_attributes(["data-map-ready"])}
          >
            <canvas id="paper-map-canvas" data-map-canvas phx-update="ignore" aria-hidden="true"></canvas>

            <p :if={@graph.nodes != []} id="paper-map-help" class="paper-map__help">
              Drag to move. Scroll or pinch to zoom.
            </p>
            <p :if={@graph.nodes == []} id="paper-map-help" class="paper-map__help">
              No published papers yet.
            </p>

            <div class="paper-map__controls" aria-label="Map controls" role="group">
              <button type="button" data-map-control="out" aria-label="Zoom out">
                <Regent.Icons.icon name="minus" />
              </button>
              <output id="paper-map-zoom" phx-update="ignore" data-map-zoom aria-label="Zoom">
                100%
              </output>
              <button type="button" data-map-control="in" aria-label="Zoom in">
                <Regent.Icons.icon name="plus" />
              </button>
              <button type="button" data-map-control="reset" aria-label="Reset view">
                <Regent.Icons.icon name="scan" />
              </button>
            </div>

            <div
              class="paper-map__viewport"
              data-map-viewport
              tabindex="0"
              role="region"
              aria-label="Paper network"
              aria-describedby="paper-map-help"
            >
              <svg
                class="paper-map__svg"
                data-map-svg
                viewBox="-420 -420 840 840"
                xmlns="http://www.w3.org/2000/svg"
              >
                <g
                  id="paper-map-world"
                  data-map-world
                  phx-mounted={JS.ignore_attributes(["transform"])}
                >
                  <g class="paper-map__rings" aria-hidden="true">
                    <circle :for={r <- [72, 144, 216, 288, 360]} r={r} />
                    <path d="M-378 0h756M0-378v756" />
                    <circle r="4" class="paper-map__center" />
                  </g>
                  <g class="paper-map__edges" aria-hidden="true">
                    <line
                      :for={edge <- @graph.edges}
                      x1={edge.x1}
                      y1={edge.y1}
                      x2={edge.x2}
                      y2={edge.y2}
                      data-kind={edge.kind}
                      data-topic={edge.topic}
                    />
                  </g>
                  <g :for={topic <- @graph.clusters} data-topic={topic.key} aria-hidden="true">
                    <circle class="paper-map__hub" cx={topic.x} cy={topic.y} r="15" />
                    <circle class="paper-map__hub-core" cx={topic.x} cy={topic.y} r="4" />
                    <text class="paper-map__topic-label" x={topic.label_x} y={topic.label_y}>
                      {topic.label}
                    </text>
                  </g>
                  <g class="paper-map__related-lines" aria-hidden="true">
                    <line
                      :for={connection <- @connections}
                      x1={connection.origin.x}
                      y1={connection.origin.y}
                      x2={connection.node.x}
                      y2={connection.node.y}
                    />
                  </g>
                  <a
                    :for={node <- @graph.nodes}
                    id={"map-node-#{node.id}"}
                    class={[
                      "paper-map__node",
                      @filtering? && MapSet.member?(@matches, node.id) && "is-match",
                      !MapSet.member?(@matches, node.id) && "is-muted",
                      MapSet.member?(@connected_ids, node.id) && "is-related",
                      @preview && @preview.id == node.id && "is-previewed"
                    ]}
                    href={"/paper-pro-daily/#{node.anchor}"}
                    data-map-paper={node.id}
                    data-topic={node.topic}
                    data-title={node.title}
                    data-byline={node.byline}
                    data-date={Calendar.strftime(node.date, "%b %-d, %Y")}
                    data-recent={node.recent?}
                    aria-label={node.title}
                    aria-haspopup="dialog"
                    tabindex={if MapSet.member?(@matches, node.id), do: "0", else: "-1"}
                  >
                    <circle
                      :if={node.recent?}
                      class="paper-map__recent"
                      cx={node.x}
                      cy={node.y}
                      r="8"
                    />
                    <circle class="paper-map__hit" cx={node.x} cy={node.y} r="13" />
                    <circle class="paper-map__point" cx={node.x} cy={node.y} r="5" />
                  </a>
                </g>
              </svg>
            </div>

            <div id="paper-map-tip" class="paper-map__tip" phx-update="ignore" data-map-tip hidden>
              <strong data-map-tip-title></strong>
              <span data-map-tip-meta></span>
            </div>
          </div>

          <aside
            id="paper-map-browser"
            class="paper-map__browser"
            aria-labelledby="paper-map-results-title"
            tabindex="-1"
          >
            <header class="paper-map__browser-heading">
              <div>
                <h2 id="paper-map-results-title">Papers</h2>
                <p id="paper-map-count" role="status">
                  {paper_count(length(@results))}
                  <span :if={@filtering?}>of {length(@graph.nodes)}</span>
                </p>
              </div>
              <button
                type="button"
                class="paper-map__sheet-close"
                data-map-sheet="close"
                aria-label="Close papers panel"
              >
                <Regent.Icons.icon name="x" />
              </button>
            </header>
            <div class="paper-map__browser-scroll" tabindex="0" aria-label="Paper results">
              <.map_preview
                :if={@preview}
                paper={@preview}
                focus?={@focus?}
                connections={@connections}
              />
              <p :if={@filtering? and @results == []} class="paper-map__empty">
                No papers match these filters.
                <.link patch="/paper-pro-daily/map" data-map-filter="clear">Clear filters</.link>
              </p>
              <ol class="paper-map__results" id="paper-map-results">
                <.map_result
                  :for={result <- @results}
                  paper={result}
                  pattern={@pattern}
                  current?={@focus? && @preview && @preview.id == result.id}
                />
              </ol>
            </div>
          </aside>
        </div>

        <div class="paper-map__caption">
          <p :if={@graph.nodes != []} class="paper-map__caption-key">
            <span class="paper-map__recent-key" aria-hidden="true"></span> Posted in the last 7 days
          </p>
          <nav class="paper-map__export" aria-label="Map data">
            <Regent.Primitives.copy_button
              id="paper-map-export"
              url={map_url(@filters, "/paper-pro-daily/map.md")}
            >
              Copy Results as Markdown
            </Regent.Primitives.copy_button>
            <a href={map_url(@filters, "/api/v1/reading/papers/map")}>Map JSON</a>
          </nav>
        </div>
      </div>

      <Regent.Structure.dialog
        :if={@selected}
        id="paper-map-dialog"
        class="paper-map__dialog"
        aria-labelledby={@selected.anchor}
        phx-hook="InfoDialog"
        data-open
        data-close-event="close_map_paper"
      >
        <form method="dialog" class="paper-map__close">
          <Regent.Primitives.button variant="secondary" type="submit" arrow={false} autofocus>
            Close
          </Regent.Primitives.button>
        </form>
        <.paper id={"map-paper-#{@selected.id}"} paper={@selected} full? />
      </Regent.Structure.dialog>
    </section>
    """
  end

  attr(:filters, :map, required: true)
  attr(:graph, :map, required: true)
  attr(:counts, :map, required: true)
  attr(:filtering?, :boolean, required: true)
  attr(:error?, :boolean, required: true)

  defp map_filters(assigns) do
    ~H"""
    <form
      id="paper-map-search-form"
      class="paper-map__filters"
      action="/paper-pro-daily/map"
      method="get"
      phx-submit="map_filters"
    >
      <label class="paper-map__search">
        <Regent.Icons.icon name="search" />
        <span class="visually-hidden">Search papers</span>
        <input
          id="paper-map-search"
          type="search"
          name="q"
          value={@filters.q}
          maxlength="120"
          autocomplete="off"
          placeholder="Search titles, authors, or analysis"
          aria-describedby="paper-map-search-help"
          phx-debounce="180"
          phx-change="map_filter_field"
          aria-controls="paper-map-results"
        />
      </label>
      <span id="paper-map-search-help" class="visually-hidden">
        Search titles, authors, topics, and analysis openings.
      </span>
      <input :if={@filters.topic} type="hidden" name="topic" value={@filters.topic} />
      <input :if={@filters.latest} type="hidden" name="latest" value="1" />

      <details
        id="paper-map-dates"
        class="paper-map__dates"
        phx-mounted={JS.ignore_attributes(["open"])}
      >
        <summary>
          <Regent.Icons.icon name="calendar" />
          {if @filters.from || @filters.to, do: "Date range set", else: "Date range"}
        </summary>
        <div class="paper-map__date-inputs">
          <label>From
          <input
            name="from"
            type="date"
            phx-debounce="blur"
            phx-change="map_filter_field"
            value={@filters.from}
          /></label>
          <label>To
          <input
            name="to"
            type="date"
            phx-debounce="blur"
            phx-change="map_filter_field"
            value={@filters.to}
          /></label>
          <Regent.Primitives.button type="submit" variant="secondary" arrow={false}>
            Apply
          </Regent.Primitives.button>
        </div>
      </details>

      <.link
        :if={@filtering?}
        patch="/paper-pro-daily/map"
        class="paper-map__clear"
        data-map-filter="clear"
      >
        Clear filters
      </.link>
    </form>

    <p :if={@error?} class="paper-map__filter-error" role="alert">
      Enter a valid search and date range. The end date must be on or after the start date.
    </p>

    <nav aria-label="Filter papers">
      <ul class="paper-map__legend">
        <li>
          <.link
            data-map-filter="latest"
            patch={map_url(%{@filters | latest: !@filters.latest})}
            aria-current={if @filters.latest, do: "true"}
            title="Papers posted in the last seven UTC days"
          >
            <Regent.Icons.icon name="calendar" /> Latest
          </.link>
        </li>
        <li :for={topic <- @graph.clusters} data-topic={topic.key}>
          <.link
            data-map-filter={topic.key}
            patch={map_url(%{@filters | topic: if(@filters.topic != topic.key, do: topic.key)})}
            aria-current={if @filters.topic == topic.key, do: "true"}
          >
            <span aria-hidden="true"></span>{topic.label}
            <small aria-label={paper_count(Map.get(@counts, topic.key, 0))}>
              {Map.get(@counts, topic.key, 0)}
            </small>
          </.link>
        </li>
      </ul>
    </nav>
    """
  end

  attr(:paper, :map, required: true)
  attr(:pattern, :any, default: nil)
  attr(:current?, :boolean, default: false)

  defp map_result(assigns) do
    ~H"""
    <li
      id={"map-result-#{@paper.id}"}
      class="paper-map__result"
      data-map-current={to_string(@current?)}
    >
      <div>
        <p class="paper-map__result-meta">
          <time datetime={Date.to_iso8601(@paper.date)}>
            {Calendar.strftime(@paper.date, "%b %-d, %Y")}
          </time>
          <span :if={@paper.authors != []}>{Reading.byline(@paper)}</span>
        </p>
        <a href={@paper.url} data-map-open={@paper.id} aria-haspopup="dialog">
          <.highlighted text={@paper.title} pattern={@pattern} />
        </a>
        <p
          :if={@pattern && @paper.match_excerpt && @paper.match_excerpt != @paper.title}
          class="paper-map__result-excerpt"
        >
          <.highlighted text={@paper.match_excerpt} pattern={@pattern} />
        </p>
      </div>
      <button
        type="button"
        data-map-locate={@paper.id}
        aria-label={"Locate #{@paper.title} on map"}
        title="Locate on map"
      >
        <Regent.Icons.icon name="scan" />
      </button>
    </li>
    """
  end

  attr(:paper, :map, required: true)
  attr(:connections, :list, required: true)
  attr(:focus?, :boolean, required: true)

  defp map_preview(assigns) do
    ~H"""
    <article
      id="paper-map-preview"
      class="paper-map__preview"
      data-map-preview={@paper.id}
      aria-labelledby="paper-map-preview-title"
      tabindex="-1"
    >
      <div class="paper-map__preview-heading">
        <img src={@paper.cover_path} alt={@paper.cover_alt || ""} />
        <div>
          <p class="paper-map__result-meta">
            <time datetime={Date.to_iso8601(@paper.date)}>
              {Calendar.strftime(@paper.date, "%b %-d, %Y")}
            </time>
            <span :if={@paper.authors != []}>{Reading.byline(@paper)}</span>
          </p>
          <h3 id="paper-map-preview-title">{@paper.title}</h3>
        </div>
        <button
          :if={@focus?}
          type="button"
          class="paper-map__preview-clear"
          data-map-clear-focus
          phx-click="clear_map_focus"
          aria-label="Clear selected paper"
        >
          <Regent.Icons.icon name="x" />
        </button>
      </div>
      <p :if={@paper.preview} class="paper-map__takeaway">
        <span>From the analysis</span>
        {@paper.preview}
      </p>
      <a
        href={@paper.url}
        data-map-open={@paper.id}
        aria-haspopup="dialog"
        class="rg-button rg-button--primary rg-button--no-arrow"
      >
        Open Analysis <Regent.Icons.icon name="arrow-up-right" />
      </a>
      <div :if={@connections != []} class="paper-map__connections">
        <h4>Related papers</h4>
        <ul>
          <li :for={connection <- @connections}>
            <a
              href={"/paper-pro-daily/#{connection.node.anchor}"}
              data-map-locate={connection.node.id}
            >
              {connection.node.title}
            </a>
            <p>{connection.reason}</p>
          </li>
        </ul>
      </div>
    </article>
    """
  end

  attr(:text, :string, required: true)
  attr(:pattern, :any, default: nil)

  defp highlighted(assigns) do
    fragments =
      for {text, match?} <- highlighted_parts(assigns.text, assigns.pattern) do
        {:safe, escaped} = Phoenix.HTML.html_escape(text)
        if match?, do: ["<mark>", escaped, "</mark>"], else: escaped
      end

    assigns = assign(assigns, :marked_text, {:safe, fragments})

    ~H"""
    {@marked_text}
    """
  end

  @highlight_word_split ~r/([\p{L}\p{N}]+)/u

  defp highlighted_parts(text, nil), do: [{text, false}]

  defp highlighted_parts(text, words) when is_list(words) do
    @highlight_word_split
    |> Regex.split(String.normalize(text, :nfc), include_captures: true, trim: true)
    |> Enum.flat_map(&highlight_token(&1, words))
    |> coalesce_highlight_parts()
  end

  defp highlight_pattern(nil), do: nil

  defp highlight_pattern(query) do
    words =
      Regex.scan(~r/[\p{L}\p{N}]+/u, String.normalize(query, :nfc))
      |> List.flatten()
      |> Enum.map(&String.downcase/1)
      |> Enum.uniq()
      |> Enum.sort_by(&String.length/1, :desc)
      |> Enum.take(32)

    if words == [], do: nil, else: words
  end

  defp highlight_token(token, words) do
    down = String.downcase(token)

    if Enum.any?(words, &String.contains?(down, &1)) do
      token |> String.graphemes() |> split_graphemes_by_words(words, [])
    else
      [{token, false}]
    end
  end

  defp split_graphemes_by_words([], _words, acc), do: Enum.reverse(acc)

  defp split_graphemes_by_words(graphemes, words, acc) do
    down_rest = graphemes |> Enum.join() |> String.downcase()

    case Enum.find(words, &String.starts_with?(down_rest, &1)) do
      nil ->
        [head | tail] = graphemes
        split_graphemes_by_words(tail, words, [{head, false} | acc])

      matched ->
        len = String.length(matched)
        {taken, tail} = Enum.split(graphemes, len)
        split_graphemes_by_words(tail, words, [{Enum.join(taken), true} | acc])
    end
  end

  defp coalesce_highlight_parts([{a, flag}, {b, flag} | rest]) do
    coalesce_highlight_parts([{a <> b, flag} | rest])
  end

  defp coalesce_highlight_parts([head | rest]), do: [head | coalesce_highlight_parts(rest)]
  defp coalesce_highlight_parts([]), do: []

  defp connections(_links, _nodes, nil), do: []

  defp connections(links, nodes, id) do
    origin = Map.get(nodes, id)

    links
    |> Enum.flat_map(fn
      %{source_id: ^id, target_id: target, reason: reason} ->
        connect(origin, nodes[target], reason)

      %{target_id: ^id, source_id: source, reason: reason} ->
        connect(origin, nodes[source], reason)

      _ ->
        []
    end)
    |> Enum.take(5)
  end

  defp connect(nil, _target, _reason), do: []
  defp connect(_origin, nil, _reason), do: []
  defp connect(origin, target, reason), do: [%{origin: origin, node: target, reason: reason}]

  defp map_url(filters, path \\ "/paper-pro-daily/map") do
    case filters |> Discovery.params() |> URI.encode_query() do
      "" -> path
      query -> path <> "?" <> query
    end
  end

  defp paper_count(1), do: "1 paper"
  defp paper_count(count), do: "#{count} papers"

  attr(:active, :atom, required: true)

  defp view_switch(assigns) do
    ~H"""
    <nav class="paper-daily__views" aria-label="Paper views">
      <.link patch="/paper-pro-daily" aria-current={if @active == :list, do: "page"}>
        <Regent.Icons.icon name="list" /> List
      </.link>
      <.link patch="/paper-pro-daily/map" aria-current={if @active == :map, do: "page"}>
        <Regent.Icons.icon name="network" /> Map
      </.link>
    </nav>
    """
  end

  attr(:id, :string, required: true)
  attr(:papers, :list, required: true)

  # A day with several papers opens with a choice of them above the first one;
  # choosing another shows it in the first one's place, at once in the page and
  # moving as the site's tabs do (`PaperPicks`).
  defp day(assigns) do
    ~H"""
    <div
      :if={length(@papers) > 1}
      id={"#{@id}-picks"}
      class={["paper-daily__picks", "paper-daily__picks--#{min(length(@papers), 4)}"]}
      role="group"
      aria-label={
        Enum.find_value(
          @papers,
          "Papers",
          &("Papers for " <> Calendar.strftime(&1.date, "%B %-d, %Y"))
        )
      }
      phx-hook="PaperPicks"
      data-variant={RegentsWeb.Motion.standard("tabs")}
    >
      <button
        :for={{paper, index} <- Enum.with_index(@papers)}
        id={"paper-#{paper.id}-pick"}
        type="button"
        class="paper-daily__pick"
        aria-pressed={to_string(index == 0)}
        aria-controls={"paper-#{paper.id}"}
        phx-click={pick(@id, paper.id)}
      >
        <img
          class="paper-daily__pick-image"
          src={paper.picture}
          alt=""
          loading="lazy"
          decoding="async"
        />
        <span class="paper-daily__pick-title">{short_title(paper.title)}</span>
        <span :if={paper.authors != []} class="paper-daily__pick-authors">
          {Enum.join(paper.authors, ", ")}
        </span>
        <span class="paper-daily__pick-mark" aria-hidden="true"></span>
      </button>
    </div>
    <div
      :for={{paper, index} <- Enum.with_index(@papers)}
      id={"paper-#{paper.id}"}
      class="paper-daily__panel"
      hidden={index > 0}
    >
      <.paper id={"paper-#{paper.id}"} paper={paper} />
    </div>
    """
  end

  defp pick(day_id, paper_id) do
    JS.set_attribute({"hidden", ""}, to: "##{day_id} .paper-daily__panel")
    |> JS.remove_attribute("hidden", to: "#paper-#{paper_id}")
    |> JS.set_attribute({"aria-pressed", "false"}, to: "##{day_id} .paper-daily__pick")
    |> JS.set_attribute({"aria-pressed", "true"}, to: "#paper-#{paper_id}-pick")
  end

  defp short_title(title) do
    if String.length(title) > 40,
      do: String.trim_trailing(String.slice(title, 0, 40)) <> "…",
      else: title
  end

  attr(:id, :string, required: true)
  attr(:paper, :map, required: true)
  attr(:standalone, :boolean, default: false)
  attr(:full?, :boolean, default: false)

  defp paper(assigns) do
    assigns = assign(assigns, :full?, assigns.full? || assigns.standalone)

    ~H"""
    <article
      class="paper-daily__item"
      aria-labelledby={if(@standalone, do: "paper-reading-title", else: @paper.anchor)}
    >
      <img
        class="paper-daily__image"
        src={@paper.picture}
        alt={@paper.picture_alt}
        loading="lazy"
        decoding="async"
      />
      <div class="paper-daily__copy">
        <time datetime={Date.to_iso8601(@paper.date)}>{Calendar.strftime(@paper.date, "%B %-d, %Y")}</time>
        <h1 :if={@standalone} id="paper-reading-title" tabindex="-1">{@paper.title}</h1>
        <h2 :if={!@standalone} id={@paper.anchor} tabindex="-1">{@paper.title}</h2>
        <p class="paper-daily__links">
          <a href={@paper.arxiv_url} rel="noopener noreferrer">Paper Link</a>
          <a href={@paper.chatgpt_url} rel="noopener noreferrer">ChatGPT Thread</a>
        </p>
        <div class="paper-daily__actions paper-daily__paper-actions">
          <.icon_copy id={"#{@id}-copy-details"} text={@paper.markdown} icon="copy">
            Copy Details
          </.icon_copy>
          <.icon_copy id={"#{@id}-share"} text={@paper.url} icon="share">Share</.icon_copy>
        </div>
        <div
          id={"#{@id}-opening"}
          class="rg-blog__prose paper-daily__text"
          phx-hook=".PaperMath"
          phx-update="ignore"
        >
          {markdown_html(@paper.opening_html)}
        </div>
        <hr class="paper-daily__analysis-rule" />
        <p class="paper-daily__author">Analysis by {@paper.author}</p>
        <div
          :if={!@full?}
          id={"#{@id}-excerpt"}
          class="rg-blog__prose paper-daily__text"
          phx-hook=".PaperMath"
          phx-update="ignore"
        >
          {markdown_html(@paper.excerpt_html)}
        </div>
        <div
          :if={@paper.more? || @full?}
          id={"#{@id}-full"}
          class="rg-blog__prose paper-daily__text"
          tabindex="-1"
          hidden={!@full?}
          phx-hook=".PaperMath"
          phx-update="ignore"
        >
          {markdown_html(@paper.html)}
          <Regent.Primitives.button
            :if={!@full?}
            id={"#{@id}-show-less"}
            variant="secondary"
            class="paper-daily__read-more"
            aria-controls={"#{@id}-full"}
            phx-click={show_less(@id)}
          >
            Show less
          </Regent.Primitives.button>
        </div>
        <button
          :if={@paper.more? && !@full?}
          id={"#{@id}-read-more"}
          type="button"
          class="rg-button rg-button--secondary paper-daily__read-more"
          aria-controls={"#{@id}-full"}
          aria-expanded="false"
          phx-click={read_more(@id)}
        >
          <span class="rg-button__label">Read more</span>
        </button>
      </div>
    </article>
    """
  end

  attr(:id, :string, required: true)
  attr(:text, :string, required: true)
  attr(:icon, :string, required: true)
  slot(:inner_block, required: true)

  defp icon_copy(assigns) do
    ~H"""
    <Regent.Primitives.copy_button id={@id} text={@text}>
      <span class="paper-daily__copy-label">
        <Regent.Icons.icon name={@icon} />
        {render_slot(@inner_block)}
      </span>
    </Regent.Primitives.copy_button>
    """
  end

  # The whole answer takes the opening's place, and reading carries on from its start.
  defp read_more(id) do
    JS.set_attribute({"hidden", ""}, to: "##{id}-excerpt")
    |> JS.remove_attribute("hidden", to: "##{id}-full")
    |> JS.set_attribute({"hidden", ""}, to: "##{id}-read-more")
    |> JS.set_attribute({"aria-expanded", "true"}, to: "##{id}-read-more")
    |> JS.focus(to: "##{id}-full")
  end

  defp show_less(id) do
    JS.set_attribute({"hidden", ""}, to: "##{id}-full")
    |> JS.remove_attribute("hidden", to: "##{id}-excerpt")
    |> JS.remove_attribute("hidden", to: "##{id}-read-more")
    |> JS.set_attribute({"aria-expanded", "false"}, to: "##{id}-read-more")
    |> JS.focus(to: "##{id}-read-more")
  end

  # The HTML is MDEx-rendered with raw HTML switched off, from papers only a release command writes.
  # sobelow_skip ["XSS.Raw"]
  defp markdown_html(html), do: Phoenix.HTML.raw(html)
end
