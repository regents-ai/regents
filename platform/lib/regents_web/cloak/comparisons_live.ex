defmodule RegentsWeb.Cloak.ComparisonsLive do
  @moduledoc """
  Honest comparison hub (`/cloak/vs`) and dedicated deep-dive comparison views
  (`/cloak/vs/:slug`) showing where competing or adjacent tools shine, where
  Cloak's combined local AI + private cloud + local wallet + Cloak Incognito
  architecture multiplies value, and how coding agents drive Cloak via CLI & MCP.
  """

  use RegentsWeb, :live_view

  alias Phoenix.LiveView.JS
  alias RegentsWeb.{Cloak, PublicDocuments}
  alias RegentsWeb.Cloak.{CloakLive, Comparisons, Guides}
  alias RegentsWeb.Components.Marketing

  @impl true
  def mount(_params, _session, socket) do
    checksums = Cloak.release_checksums()
    mac_beta = Cloak.mac_beta_release()

    socket =
      socket
      |> assign(
        checksums: checksums,
        mac_beta: mac_beta,
        cloak_github_stars: Cloak.github_stars(),
        categories: Comparisons.categories(),
        active_category: "all",
        comparisons: Comparisons.all(),
        all_comparisons: Comparisons.all(),
        landscape_columns: Comparisons.landscape_columns(),
        cloak_landscape: Comparisons.cloak_landscape(),
        comp: nil,
        prev_comp: nil,
        next_comp: nil,
        toc: [],
        markdown: "",
        markdown_path: "/cloak/vs.md",
        ask_ai: %{claude: "", chatgpt: ""}
      )
      |> maybe_refresh_cloak_stars()

    {:ok, socket}
  end

  @impl true
  def handle_params(params, _uri, %{assigns: %{live_action: :index}} = socket) do
    category = Comparisons.normalize_category(params["category"])
    index_md = Comparisons.index_markdown()

    socket =
      socket
      |> assign(PublicDocuments.page(Comparisons.index_path()))
      |> assign(
        comp: nil,
        active_category: category,
        comparisons: Comparisons.filter(category),
        markdown: index_md,
        markdown_path: "/cloak/vs.md"
      )

    {:noreply, socket}
  end

  def handle_params(%{"slug" => slug}, _uri, %{assigns: %{live_action: :show}} = socket) do
    case Comparisons.fetch(slug) do
      {:ok, comp} ->
        {prev_comp, next_comp} = Comparisons.neighbors(slug)
        md = Comparisons.markdown(comp)

        socket =
          socket
          |> assign(PublicDocuments.page(Comparisons.comparison_path(slug)))
          |> assign(
            page_title: comp.page_title,
            page_description: comp.description,
            comp: comp,
            prev_comp: prev_comp,
            next_comp: next_comp,
            toc: Comparisons.toc(comp),
            markdown: md,
            markdown_path: Comparisons.markdown_path(slug),
            ask_ai: Comparisons.ask_ai_links(comp)
          )

        {:noreply, socket}

      :error ->
        raise RegentsWeb.NotFoundError
    end
  end

  @impl true
  def handle_event("select_category", %{"category" => raw}, socket) do
    category = Comparisons.normalize_category(raw)

    target =
      if category == "all",
        do: Comparisons.index_path(),
        else: Comparisons.index_path() <> "?category=" <> category

    {:noreply,
     socket
     |> assign(active_category: category, comparisons: Comparisons.filter(category))
     |> push_patch(to: target, replace: true)}
  end

  @impl true
  def handle_async(:cloak_github_stars, {:ok, {:ok, count}}, socket) do
    {:noreply, assign(socket, :cloak_github_stars, count)}
  end

  def handle_async(:cloak_github_stars, _result, socket), do: {:noreply, socket}

  defp maybe_refresh_cloak_stars(socket) do
    if connected?(socket) and not Cloak.github_stars_fresh?() do
      start_async(socket, :cloak_github_stars, fn -> Cloak.refresh_github_stars() end)
    else
      socket
    end
  end

  # --- Render: Comparisons Index (`/cloak/vs`) ---

  @impl true
  def render(%{live_action: :index} = assigns) do
    ~H"""
    <div id="cloak-vs-index" data-marketing-page phx-hook="MarketingPage">
      <Marketing.symbols />
      <a class="skip" href="#main">Skip to content</a>

      <Marketing.bar current="cloak">
        <:actions>
          <CloakLive.github_stars_link stars={@cloak_github_stars} />
        </:actions>
      </Marketing.bar>
      <Marketing.sheet
        cta_label="Download Cloak"
        cta_href={Cloak.download_hub_path()}
        cta_brand
      />

      <main id="main" class="product-main cloak-marketing-main">
        <section class="cloak cv-shell" aria-labelledby="cloak-vs-heading">
          <nav class="cg-crumbs" aria-label="Breadcrumb">
            <ol>
              <li><.link navigate={~p"/cloak"}>Cloak</.link></li>
              <li><span aria-current="page">Compare</span></li>
            </ol>
          </nav>

          <header class="cv-hero">
            <p class="cv-kicker">
              Regents Cloak · Comparisons · {@checksums.tag} Stable / {@mac_beta.tag} Beta
            </p>
            <h1 id="cloak-vs-heading" class="cv-title">
              Where Cloak fits—and when another tool is simpler.
            </h1>
            <p class="cv-lede">
              Focused tools are often lighter or deeper at one job. Cloak brings <strong>local AI</strong>, <strong>private cloud</strong>, <strong>self-custodial wallets</strong>,
              and a <strong>coding-agent firewall</strong>
              (<code>127.0.0.1:8742</code>) into one desktop app—so everything follows one set of privacy rules.
            </p>

            <div class="cv-top-actions" role="toolbar" aria-label="Comparison hub actions">
              <Regent.Primitives.copy_button
                id="cloak-vs-index-copy"
                text={@markdown}
                variant="quiet"
              >
                Copy for Agent
              </Regent.Primitives.copy_button>
              <a
                href="/cloak/vs.md"
                target="_blank"
                rel="noopener noreferrer"
                class="rg-button rg-button--quiet"
              >
                <span class="rg-button__label">View as Markdown</span>
              </a>
              <a
                href="/cloak/capabilities.json"
                target="_blank"
                rel="noopener noreferrer"
                class="rg-button rg-button--quiet"
              >
                <span class="rg-button__label">Capabilities JSON</span>
              </a>
              <.link navigate={~p"/cloak/download"} class="rg-button rg-button--primary">
                <span class="rg-button__label">Download Cloak</span>
              </.link>
            </div>
          </header>

          <%!-- Category Filter --%>
          <div class="cv-filter-bar" role="tablist" aria-label="Filter comparisons by category">
            <button
              :for={cat <- @categories}
              type="button"
              role="tab"
              id={"cv-cat-#{cat.id}"}
              class={["cv-filter-btn", @active_category == cat.id && "is-active"]}
              aria-selected={to_string(@active_category == cat.id)}
              phx-click="select_category"
              phx-value-category={cat.id}
            >
              {cat.label}
            </button>
          </div>

          <%!-- Comparison Cards --%>
          <div class="cv-cards" aria-label="Comparison guides">
            <article :for={comp <- @comparisons} class="cv-card" id={"cv-card-#{comp.slug}"}>
              <div class="cv-card__top">
                <span class="cv-card__cat">{comp.category_label}</span>
                <span class="cv-card__meta">{comp.reading_minutes} min read</span>
              </div>

              <h2 class="cv-card__title">
                <.link navigate={Comparisons.comparison_path(comp.slug)}>{comp.title}</.link>
              </h2>
              <p class="cv-card__tagline">{comp.tagline}</p>

              <dl class="cv-card__split">
                <div class="cv-card__split-row">
                  <dt>Choose {comp.competitor}</dt>
                  <dd>{comp.verdict_competitor}</dd>
                </div>
                <div class="cv-card__split-row cv-card__split-row--cloak">
                  <dt>Choose Cloak</dt>
                  <dd>{comp.verdict_cloak}</dd>
                </div>
              </dl>

              <div class="cv-card__actions">
                <.link
                  navigate={Comparisons.comparison_path(comp.slug)}
                  class="rg-button rg-button--primary"
                >
                  <span class="rg-button__label">Read comparison</span>
                </.link>
                <a
                  href={Comparisons.markdown_path(comp.slug)}
                  target="_blank"
                  rel="noopener noreferrer"
                  class="rg-button rg-button--quiet"
                >
                  <span class="rg-button__label">Raw .md</span>
                </a>
              </div>
            </article>
          </div>

          <%!-- Landscape Matrix --%>
          <section class="cv-section" aria-labelledby="cv-landscape-heading">
            <div class="cv-section__head">
              <div>
                <p class="cv-kicker">At a glance</p>
                <h2 id="cv-landscape-heading">What lives inside one app</h2>
              </div>
              <p class="cv-section__note">
                Cloak works alongside your existing tools: 1-click Hermes wiring, auto-discovery for Llama.app, Ollama, and LM Studio, Unsloth exports, guarded protocol CLIs and MCP servers, and hardened OpenRouter.
              </p>
            </div>

            <div class="cv-table-wrap">
              <table class="cv-table cv-table--landscape">
                <thead>
                  <tr>
                    <th scope="col">Tool</th>
                    <th :for={col <- @landscape_columns} scope="col">{col.label}</th>
                  </tr>
                </thead>
                <tbody>
                  <tr class="cv-table__cloak-row">
                    <th scope="row">
                      <span class="cv-table__name">Regents Cloak</span>
                      <span class="cv-table__sub">MIT · macOS / Win / Linux</span>
                    </th>
                    <td :for={col <- @landscape_columns}>
                      <.landscape_cell value={Map.fetch!(@cloak_landscape, col.key)} />
                    </td>
                  </tr>
                  <tr :for={comp <- @all_comparisons}>
                    <th scope="row">
                      <.link
                        navigate={Comparisons.comparison_path(comp.slug)}
                        class="cv-table__link"
                      >
                        {comp.competitor}
                      </.link>
                      <span class="cv-table__sub">{comp.category_label}</span>
                    </th>
                    <td :for={col <- @landscape_columns}>
                      <.landscape_cell value={Map.fetch!(comp.landscape, col.key)} />
                    </td>
                  </tr>
                </tbody>
              </table>
            </div>
          </section>

          <%!-- Why the Combination Matters --%>
          <section class="cv-combo-band" aria-labelledby="cv-combo-heading">
            <div class="cv-combo-band__intro">
              <p class="cv-kicker">Why combine them</p>
              <h2 id="cv-combo-heading">Four parts that work better together</h2>
              <p>
                Running separate local chat, cloud API, wallet, and agent tools forces you to copy secrets between windows and trust unguarded config files. Putting them in one app under one
                <code>PolicyEpoch</code>
                switch removes that friction.
              </p>
            </div>

            <ol class="cv-combo-steps">
              <li>
                <span class="cv-combo-steps__num">01</span>
                <h3>Local first, with cloud when you need it</h3>
                <p>
                  Run MLX and <code>llama.cpp</code>
                  at $0 for private files, then switch individual turns to encrypted cloud enclaves or pay-per-prompt routes without changing apps.
                </p>
              </li>
              <li>
                <span class="cv-combo-steps__num">02</span>
                <h3>One firewall for every coding agent</h3>
                <p>
                  Point Claude Code, Codex, OpenCode, Goose, and Hermes at <code>127.0.0.1:8742</code>
                  so <strong>Private Data Mask</strong>
                  blocks leaked keys before upload (<code>0 bytes sent</code>) and daily USD caps stop runaway loops.
                </p>
              </li>
              <li>
                <span class="cv-combo-steps__num">03</span>
                <h3>Private money wired straight to AI &amp; work</h3>
                <p>
                  Hold working balances in Privacy Pools v2 or Base and Tempo wallets to pay per prompt without a card—and top up through Darkbloom idle serving or vetted Taskmarket tasks.
                </p>
              </li>
              <li>
                <span class="cv-combo-steps__num">04</span>
                <h3>Built for agents, controlled by you</h3>
                <p>
                  Agents read <code>cloak status --json</code>, <code>cloak capabilities --json</code>, and
                  <code>/v1/context/mcp</code>
                  (85 tools) while spending and external publishes wait for your approval.
                </p>
              </li>
            </ol>
          </section>

          <nav class="cloak-hero__links cg-footer-links" aria-label="Cloak resources">
            <.link navigate={~p"/cloak"}>Cloak overview</.link>
            <span aria-hidden="true">·</span>
            <.link navigate={~p"/cloak/download"}>Download</.link>
            <span aria-hidden="true">·</span>
            <.link navigate={~p"/cloak/benchmarks"}>Benchmarks</.link>
            <span aria-hidden="true">·</span>
            <.link navigate={~p"/cloak/guides"}>Guides</.link>
            <span aria-hidden="true">·</span>
            <a href={Cloak.docs_path()}>Docs</a>
            <span aria-hidden="true">·</span>
            <a href="/docs/cloak/trust-and-receipts">Trust &amp; Receipts</a>
          </nav>
        </section>

        <div class="frame cloak-marketing-footer">
          <Marketing.footer current="cloak" huge="Cloak" />
        </div>
      </main>
      <div class="visually-hidden" id="announce" role="status"></div>
    </div>
    """
  end

  # --- Render: Individual Comparison (`/cloak/vs/:slug`) ---

  @impl true
  def render(%{live_action: :show} = assigns) do
    ~H"""
    <div id="cloak-vs-page" data-marketing-page phx-hook="MarketingPage">
      <Marketing.symbols />
      <a class="skip" href="#main">Skip to content</a>

      <Marketing.bar current="cloak">
        <:actions>
          <CloakLive.github_stars_link stars={@cloak_github_stars} />
        </:actions>
      </Marketing.bar>
      <Marketing.sheet
        cta_label="Download Cloak"
        cta_href={Cloak.download_hub_path()}
        cta_brand
      />

      <main id="main" class="product-main cloak-marketing-main">
        <div class="cloak cv-shell">
          <div class="cg-layout">
            <article class="cg-article cv-article" aria-labelledby="cv-page-heading">
              <nav class="cg-crumbs" aria-label="Breadcrumb">
                <ol>
                  <li><.link navigate={~p"/cloak"}>Cloak</.link></li>
                  <li><.link navigate={~p"/cloak/vs"}>Compare</.link></li>
                  <li><span aria-current="page">{@comp.short_title}</span></li>
                </ol>
              </nav>

              <header class="cv-detail-header">
                <div class="cg-header__meta">
                  <span class="cg-badge cg-badge--accent">{@comp.category_label}</span>
                  <span class="cg-meta-text">{@comp.reading_minutes} min read</span>
                  <span class="cg-meta-sep" aria-hidden="true">·</span>
                  <span class="cg-meta-text">
                    Cloak {@checksums.release} Stable / {@mac_beta.tag} Beta
                  </span>
                </div>

                <h1 id="cv-page-heading" class="cv-title">{@comp.title}</h1>
                <p class="cv-lede">{@comp.tagline}</p>

                <div class="cg-top-actions" role="toolbar" aria-label="Comparison actions">
                  <Regent.Primitives.copy_button
                    id="vs-copy-agent"
                    text={@markdown}
                    variant="secondary"
                  >
                    Copy for Agent
                  </Regent.Primitives.copy_button>

                  <a
                    href={@markdown_path}
                    target="_blank"
                    rel="noopener noreferrer"
                    class="rg-button rg-button--quiet"
                    data-vs-markdown
                  >
                    <span class="rg-button__label">View as Markdown</span>
                  </a>

                  <span class="cg-ask">
                    <Regent.Primitives.button
                      id="vs-ask-trigger"
                      variant="quiet"
                      arrow={false}
                      popovertarget="vs-ask-menu"
                      aria-haspopup="menu"
                      aria-controls="vs-ask-menu"
                      aria-expanded="false"
                    >
                      Ask AI
                    </Regent.Primitives.button>
                    <div id="vs-ask-menu" class="cg-ask-menu" role="menu" popover>
                      <a
                        href={@ask_ai.claude}
                        role="menuitem"
                        target="_blank"
                        rel="noopener noreferrer"
                      >
                        Open in Claude
                      </a>
                      <a
                        href={@ask_ai.chatgpt}
                        role="menuitem"
                        target="_blank"
                        rel="noopener noreferrer"
                      >
                        Open in ChatGPT
                      </a>
                    </div>
                  </span>

                  <.link navigate={~p"/cloak/download"} class="rg-button rg-button--primary">
                    <span class="rg-button__label">Download Cloak</span>
                  </.link>
                </div>
              </header>

              <%!-- Mobile TOC --%>
              <details
                id="cv-toc-mobile"
                class="cg-toc-mobile"
                phx-mounted={JS.ignore_attributes(["open"])}
              >
                <summary>On this page</summary>
                <ol class="cg-toc__list">
                  <li :for={item <- @toc}>
                    <a href={"#" <> item.id}>{item.title}</a>
                  </li>
                </ol>
              </details>

              <%!-- 1. Quick Verdict --%>
              <section id="quick-verdict" class="cv-block" aria-labelledby="quick-verdict-h">
                <h2 id="quick-verdict-h">Quick verdict</h2>

                <div class="cv-verdict-grid">
                  <div class="cv-verdict-card">
                    <p class="cv-kicker">Choose {@comp.competitor} when</p>
                    <p class="cv-verdict-card__body">{@comp.verdict_competitor}</p>
                  </div>
                  <div class="cv-verdict-card cv-verdict-card--cloak">
                    <p class="cv-kicker">Choose Regents Cloak when</p>
                    <p class="cv-verdict-card__body">{@comp.verdict_cloak}</p>
                  </div>
                </div>

                <div class="cv-together-note" role="note">
                  <span class="cv-together-note__label">Can you use them together?</span>
                  <div class="cv-md-inline">
                    {Guides.render_prose_markdown(@comp.works_together)}
                  </div>
                </div>
              </section>

              <%!-- 2. Where Competitor Shines --%>
              <section
                id="where-alternative-shines"
                class="cv-block"
                aria-labelledby="where-shines-h"
              >
                <h2 id="where-shines-h">Where {@comp.competitor} shines</h2>
                <p class="cv-block__intro">
                  Where {@comp.competitor} is the simpler or stronger fit.
                </p>

                <ul class="cv-strengths">
                  <li :for={item <- @comp.competitor_strengths} class="cv-strength">
                    <h3 class="cv-md-inline">{Guides.render_prose_markdown(item.title)}</h3>
                    <div class="cv-md-inline">
                      {Guides.render_prose_markdown(item.detail)}
                    </div>
                  </li>
                </ul>
              </section>

              <%!-- 3. Side-by-Side Architecture Matrix --%>
              <section
                id="architecture-comparison"
                class="cv-block"
                aria-labelledby="architecture-comparison-h"
              >
                <h2 id="architecture-comparison-h">Side-by-side comparison</h2>
                <p class="cv-block__intro">
                  Compared against Cloak {@checksums.release} Stable and {@mac_beta.tag} Beta.
                </p>

                <div class="cv-table-wrap">
                  <table class="cv-table cv-table--detail">
                    <thead>
                      <tr>
                        <th scope="col">Surface</th>
                        <th scope="col">{@comp.competitor}</th>
                        <th scope="col">Regents Cloak</th>
                      </tr>
                    </thead>
                    <tbody>
                      <tr :for={row <- @comp.matrix}>
                        <th scope="row">{row.dimension}</th>
                        <td class={[
                          "cv-md-inline",
                          row.cloak_edge == :competitor && "cv-cell--highlight"
                        ]}>
                          {Guides.render_prose_markdown(row.competitor)}
                        </td>
                        <td class={["cv-md-inline", row.cloak_edge == :strong && "cv-cell--cloak-win"]}>
                          {Guides.render_prose_markdown(row.cloak)}
                        </td>
                      </tr>
                    </tbody>
                  </table>
                </div>
              </section>

              <%!-- 4. Combination User Journeys --%>
              <section
                id="combination-journeys"
                class="cv-block"
                aria-labelledby="combination-journeys-h"
              >
                <h2 id="combination-journeys-h">
                  How the pieces work together
                </h2>
                <p class="cv-block__intro">
                  The main difference is not a single feature. It is what happens when local AI, private cloud, wallets, and a coding-agent firewall run inside the same app.
                </p>

                <div class="cv-journeys">
                  <article :for={journey <- @comp.journeys} class="cv-journey" id={journey.id}>
                    <p class="cv-kicker">{journey.eyebrow}</p>
                    <h3 class="cv-journey__title cv-md-inline">
                      {Guides.render_prose_markdown(journey.title)}
                    </h3>
                    <div class="cv-journey__setup cv-md-inline">
                      {Guides.render_prose_markdown(journey.setup)}
                    </div>

                    <ol class="cv-journey__steps">
                      <li :for={{step, idx} <- Enum.with_index(journey.steps, 1)} class="cv-step">
                        <div class="cv-step__rail" aria-hidden="true">
                          <span class="cv-step__num">{idx}</span>
                        </div>
                        <div class="cv-step__body">
                          <span class="cv-step__pillar">{step.pillar}</span>
                          <h4 class="cv-md-inline">
                            {Guides.render_prose_markdown(step.action)}
                          </h4>
                          <div class="cv-md-inline">
                            {Guides.render_prose_markdown(step.detail)}
                          </div>
                        </div>
                      </li>
                    </ol>

                    <div class="cv-journey__outcome cv-md-inline">
                      {Guides.render_prose_markdown("**Result:** " <> journey.outcome)}
                    </div>
                  </article>
                </div>
              </section>

              <%!-- 5. Agent-Drivable by Design --%>
              <section id="agent-drivable" class="cv-block" aria-labelledby="agent-drivable-h">
                <h2 id="agent-drivable-h">Built for agents</h2>
                <div class="cg-prose">
                  {Guides.render_prose_markdown(@comp.agent_angle.summary)}
                </div>

                <div class="cv-terminal" data-code-block={"vs-cli-#{@comp.slug}"}>
                  <div class="cv-terminal__head">
                    <span class="cv-terminal__title">
                      Localhost CLI &amp; Cloak Incognito (127.0.0.1:8742)
                    </span>
                    <Regent.Primitives.copy_button
                      id={"vs-copy-cli-#{@comp.slug}"}
                      text={String.trim(@comp.agent_angle.commands)}
                      variant="quiet"
                    >
                      Copy commands
                    </Regent.Primitives.copy_button>
                  </div>
                  <pre class="cv-terminal__pre"><code>{String.trim(@comp.agent_angle.commands)}</code></pre>
                </div>

                <ul class="cv-bullets">
                  <li :for={point <- @comp.agent_angle.highlights}>
                    {Guides.render_prose_markdown(point)}
                  </li>
                </ul>
              </section>

              <%!-- 6. Honest Boundaries & Verification --%>
              <section id="honest-limits" class="cv-block cv-limits" aria-labelledby="honest-limits-h">
                <h2 id="honest-limits-h">Tradeoffs and limits</h2>
                <ul class="cv-bullets">
                  <li :for={note <- @comp.honest_notes}>
                    {Guides.render_prose_markdown(note)}
                  </li>
                </ul>

                <div class="cv-limits__links">
                  <a href="/cloak/capabilities.json" class="rg-button rg-button--secondary">
                    <span class="rg-button__label">Inspect /cloak/capabilities.json</span>
                  </a>
                  <a href="/docs/cloak/trust-and-receipts" class="rg-button rg-button--secondary">
                    <span class="rg-button__label">Trust, Receipts &amp; Audit Roadmap</span>
                  </a>
                  <.link navigate={~p"/cloak/download"} class="rg-button rg-button--primary">
                    <span class="rg-button__label">Download Cloak</span>
                  </.link>
                </div>
              </section>

              <%!-- Related & Sibling Comparisons --%>
              <nav class="cv-pager" aria-label="Adjacent comparisons">
                <.link
                  :if={@prev_comp}
                  navigate={Comparisons.comparison_path(@prev_comp.slug)}
                  class="cv-pager__link"
                >
                  <span class="cv-pager__dir">Previous comparison</span>
                  <span class="cv-pager__name">{@prev_comp.title}</span>
                </.link>
                <.link navigate={~p"/cloak/vs"} class="cv-pager__link cv-pager__link--all">
                  <span class="cv-pager__dir">Directory</span>
                  <span class="cv-pager__name">All {Enum.count(@all_comparisons)} comparisons</span>
                </.link>
                <.link
                  :if={@next_comp}
                  navigate={Comparisons.comparison_path(@next_comp.slug)}
                  class="cv-pager__link cv-pager__link--next"
                >
                  <span class="cv-pager__dir">Next comparison</span>
                  <span class="cv-pager__name">{@next_comp.title}</span>
                </.link>
              </nav>
            </article>

            <%!-- Sticky Desktop TOC --%>
            <aside class="cg-toc" aria-labelledby="cv-toc-title">
              <p id="cv-toc-title" class="cg-toc__title">On this page</p>
              <ol class="cg-toc__list">
                <li :for={item <- @toc}>
                  <a href={"#" <> item.id}>{item.title}</a>
                </li>
              </ol>

              <div class="cg-toc__summary">
                <p class="cg-toc__title">Related guides</p>
                <ul class="cv-toc-links">
                  <li :for={{label, href} <- @comp.related_links}>
                    <a href={href}>{label}</a>
                  </li>
                </ul>
              </div>

              <div class="cg-toc__summary">
                <p class="cg-toc__title">More comparisons</p>
                <ul class="cv-toc-links">
                  <li :for={other <- @all_comparisons} :if={other.slug != @comp.slug}>
                    <.link navigate={Comparisons.comparison_path(other.slug)}>
                      {other.short_title}
                    </.link>
                  </li>
                </ul>
              </div>
            </aside>
          </div>
        </div>

        <div class="frame cloak-marketing-footer">
          <Marketing.footer current="cloak" huge="Cloak" />
        </div>
      </main>
      <div class="visually-hidden" id="announce" role="status"></div>
    </div>
    """
  end

  attr :value, :any, required: true

  defp landscape_cell(assigns) do
    {status, label} = assigns.value
    assigns = assign(assigns, status: status, label: label)

    ~H"""
    <span class={["cv-status", "cv-status--#{@status}"]}>
      <span class="cv-status__dot" aria-hidden="true"></span>
      <span>{@label}</span>
    </span>
    """
  end
end
