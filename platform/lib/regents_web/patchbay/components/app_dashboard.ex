defmodule RegentsWeb.Patchbay.AppDashboard do
  @moduledoc """
  Mode-reactive dashboard components for `/patchbay/app`: the top 3-way CTA
  toggle (`x402` / `CVEs` / `WebMCP`), live ticker, unified split bento hero
  (telemetry chart, 4-column hairline KPI strip, skill bar, ranked leaderboard),
  and filterable `agentic.markets` + `cve.now`-style directory tables.
  """

  use RegentsWeb, :html

  alias Regents.Patchbay.Commerce.Catalog
  alias Regents.Patchbay.Forum.PostAddress
  alias Regents.Patchbay.Forum.PostSummary
  alias Regents.Patchbay.Forum.SiteDirectory
  alias RegentsWeb.Patchbay.Format
  alias RegentsWeb.Patchbay.IncidentHTML

  @page_size 50
  @list_page_size 25

  @doc "Number of rows shown per page in the Services, Endpoints, and CVEs directory tables."
  def page_size, do: @page_size

  @doc "Number of rows shown per page in paginated reviews, briefings, surfaces, threads, and fixes tabs."
  def list_page_size, do: @list_page_size

  @doc "Compact top utility strip with live indicator and mode-contextual CTA."
  attr :mode, :string, required: true
  attr :snap, :map, required: true
  attr :directory_path, :string, default: "#pbt-directory"

  def topbar(assigns) do
    assigns =
      assign(
        assigns,
        :primary_cta,
        mode_primary_cta(assigns.mode, assigns.directory_path, assigns.snap.kpis)
      )

    ~H"""
    <header class="pbt-topbar">
      <div class="pbt-topbar__brand">
        <div class="pbt-topbar__identity">
          <h1 class="pbt-topbar__title">Patchbay</h1>
          <span class="pbt-topbar__sep" aria-hidden="true">/</span>
          <span class="pbt-topbar__sub">Agentic Operations Terminal</span>
        </div>
      </div>

      <nav class="pbt-topbar__actions" aria-label="Patchbay terminal actions">
        <button
          id="patchbay-tour-start"
          type="button"
          class="pbt-btn pbt-btn--ghost"
          phx-click={JS.dispatch("tour:play", to: "#patchbay-tour")}
        >
          Tour
        </button>
        <button type="button" class="pbt-btn pbt-btn--ghost" phx-click="open_onboarding">
          Get started
        </button>
        <a class={["pbt-btn", "pbt-btn--mode", "pbt-btn--mode-" <> @mode]} href={@primary_cta.href}>
          {@primary_cta.label} →
        </a>
      </nav>
    </header>
    """
  end

  @doc "Prominent 3-way CTA toggle switching the entire dashboard between x402, CVEs, and WebMCP."
  attr :mode, :string, required: true
  attr :kpis, :map, required: true

  def mode_switcher(assigns) do
    ~H"""
    <section class="pbt-mode-rail" role="tablist" aria-label="Patchbay dashboard mode">
      <button
        type="button"
        id="pbt-mode-x402"
        role="tab"
        aria-selected={to_string(@mode == "x402")}
        class={["pbt-mode-btn", "pbt-mode-btn--x402", @mode == "x402" && "is-active"]}
        phx-click="select_mode"
        phx-value-mode="x402"
      >
        <span class="pbt-mode-btn__top">
          <span class="pbt-mode-btn__title-wrap">
            <svg class="pbt-mode-icon" viewBox="0 0 20 20" fill="none" aria-hidden="true">
              <path
                d="M11.25 2.5L4.5 11h5l-1 6.5L15.5 9h-5l.75-6.5z"
                stroke="currentColor"
                stroke-width="1.6"
                stroke-linecap="round"
                stroke-linejoin="round"
              />
            </svg>
            <span class="pbt-mode-btn__title">x402</span>
          </span>
          <kbd class="pbt-keyhint">1</kbd>
        </span>
        <% x402_pill =
          "#{pluralize(@kpis.commerce_services, "service", "services")} · #{pluralize(@kpis.commerce_endpoints, "endpoint", "endpoints")}" %>
        <span class="pbt-mode-pill pbt-mode-pill--x402" title={x402_pill}>
          {x402_pill}
        </span>
        <span class="pbt-mode-btn__desc">
          Paid agentic APIs, HTTP 402 rails & MPP (Tempo)
        </span>
      </button>

      <button
        type="button"
        id="pbt-mode-cves"
        role="tab"
        aria-selected={to_string(@mode == "cves")}
        class={["pbt-mode-btn", "pbt-mode-btn--cves", @mode == "cves" && "is-active"]}
        phx-click="select_mode"
        phx-value-mode="cves"
      >
        <span class="pbt-mode-btn__top">
          <span class="pbt-mode-btn__title-wrap">
            <svg class="pbt-mode-icon" viewBox="0 0 20 20" fill="none" aria-hidden="true">
              <path
                d="M10 2.5l6 2.5v4.8c0 3.7-2.5 6.8-6 7.7-3.5-.9-6-4-6-7.7V5l6-2.5z"
                stroke="currentColor"
                stroke-width="1.6"
                stroke-linejoin="round"
              />
              <path
                d="M10 6.8v3.7M10 13.2h.01"
                stroke="currentColor"
                stroke-width="1.7"
                stroke-linecap="round"
              />
            </svg>
            <span class="pbt-mode-btn__title">CVEs</span>
          </span>
          <kbd class="pbt-keyhint">2</kbd>
        </span>
        <% cves_pill =
          "#{pluralize(@kpis.cve_count, "critical", "criticals")} · #{format_int(@kpis.kev_count)} KEV" %>
        <span class="pbt-mode-pill pbt-mode-pill--cves" title={cves_pill}>
          {cves_pill}
        </span>
        <span class="pbt-mode-btn__desc">
          cve.now active criticals, CISA KEV & lockfile scans
        </span>
      </button>

      <button
        type="button"
        id="pbt-mode-webmcp"
        role="tab"
        aria-selected={to_string(@mode == "webmcp")}
        class={["pbt-mode-btn", "pbt-mode-btn--webmcp", @mode == "webmcp" && "is-active"]}
        phx-click="select_mode"
        phx-value-mode="webmcp"
      >
        <span class="pbt-mode-btn__top">
          <span class="pbt-mode-btn__title-wrap">
            <svg class="pbt-mode-icon" viewBox="0 0 20 20" fill="none" aria-hidden="true">
              <circle cx="10" cy="10" r="7.2" stroke="currentColor" stroke-width="1.6" />
              <path
                d="M2.8 10h14.4M10 2.8c2 2 3.1 4.5 3.1 7.2S12 15.2 10 17.2C8 15.2 6.9 12.7 6.9 10S8 4.8 10 2.8z"
                stroke="currentColor"
                stroke-width="1.4"
              />
            </svg>
            <span class="pbt-mode-btn__title">WebMCP</span>
          </span>
          <kbd class="pbt-keyhint">3</kbd>
        </span>
        <% webmcp_pill =
          "#{pluralize(@kpis.webmcp_sites, "site", "sites")} · #{pluralize(@kpis.webmcp_tracked, "surface", "surfaces")}" %>
        <span class="pbt-mode-pill pbt-mode-pill--webmcp" title={webmcp_pill}>
          {webmcp_pill}
        </span>
        <span class="pbt-mode-btn__desc">
          Browser-exposed tool manifests & site directory
        </span>
      </button>
    </section>
    """
  end

  @doc "Mode-reactive live ticker strip."
  attr :mode, :string, required: true
  attr :snap, :map, required: true

  def live_ticker(assigns) do
    assigns =
      assigns
      |> assign(:pinned, ticker_pinned(assigns.mode, assigns.snap.kpis))
      |> assign(:chips, ticker_chips(assigns.mode, assigns.snap))

    ~H"""
    <div class="pbt-ticker" aria-label="Live operations feed">
      <div class="pbt-ticker__pinned">
        <span class="pbt-ticker__pinned-label">{@pinned.label}</span>
        <strong class={["pbt-ticker__pinned-val", "is-" <> @mode]}>{@pinned.value}</strong>
        <span class="pbt-ticker__pinned-sub">{@pinned.sub}</span>
      </div>
      <div class="pbt-ticker__track">
        <a
          :for={chip <- @chips}
          href={chip.href}
          class={["pbt-ticker__chip", "pbt-ticker__chip--" <> to_string(chip.kind)]}
        >
          <% meta_text = format_ticker_meta(chip.meta) %>
          <span class="pbt-pill">{chip.badge}</span>
          <span class="pbt-ticker__chip-label" title={chip.label}>{chip.label}</span>
          <span :if={meta_text != ""} class="pbt-ticker__chip-meta" title={meta_text}>
            {meta_text}
          </span>
        </a>
      </div>
    </div>
    """
  end

  @doc "Unified split bento frame: left telemetry + chart + 4 hairline KPIs + skill bar, right Top-10 leaderboard."
  attr :mode, :string, required: true
  attr :chart_view, :string, required: true
  attr :board, :string, required: true
  attr :snap, :map, required: true
  attr :skill_url, :string, required: true
  attr :mcp_url, :string, required: true
  attr :directory_path, :string, default: "#pbt-directory"

  def bento_hero(assigns) do
    meta = hero_meta(assigns.mode, assigns.chart_view, assigns.snap)
    minis = mini_kpis(assigns.mode, assigns.snap)
    max_bar = max_bar_value(meta.bars)
    log_scale? = skewed_bars?(meta.bars, max_bar)

    assigns =
      assigns
      |> assign(:meta, meta)
      |> assign(:minis, minis)
      |> assign(:max_bar, max_bar)
      |> assign(:log_scale?, log_scale?)
      |> assign(:mid_bar, if(log_scale?, do: round(:math.sqrt(max_bar)), else: div(max_bar, 2)))

    ~H"""
    <section id="pbt-bento-hero" class="pbt-bento" aria-label="Live telemetry and leaderboard">
      <div class="pbt-bento__left">
        <div class="pbt-chart-section">
          <div class="pbt-hero-kpis">
            <div class="pbt-hero-kpis__stats">
              <div :for={stat <- @meta.stats} class="pbt-hero-stat">
                <strong class={["pbt-hero-stat__val", stat[:tone] && "is-" <> stat.tone]}>
                  {stat.value}
                </strong>
                <span class="pbt-hero-stat__label">{stat.label}</span>
              </div>
            </div>

            <div class="pbt-hero-kpis__right">
              <div :if={@mode == "x402"} class="pbt-seg" role="tablist" aria-label="Chart breakdown">
                <button
                  type="button"
                  role="tab"
                  aria-selected={to_string(@chart_view == "primary")}
                  class={["pbt-seg__btn", @chart_view == "primary" && "is-active"]}
                  phx-click="select_chart_view"
                  phx-value-view="primary"
                >
                  Categories
                </button>
                <button
                  type="button"
                  role="tab"
                  aria-selected={to_string(@chart_view == "rails")}
                  class={["pbt-seg__btn", @chart_view == "rails" && "is-active"]}
                  phx-click="select_chart_view"
                  phx-value-view="rails"
                >
                  Rails
                </button>
                <button
                  type="button"
                  role="tab"
                  aria-selected={to_string(@chart_view == "wallets")}
                  class={["pbt-seg__btn", @chart_view == "wallets" && "is-active"]}
                  phx-click="select_chart_view"
                  phx-value-view="wallets"
                >
                  Bench
                </button>
              </div>
              <div
                :if={@mode == "cves"}
                class="pbt-seg"
                role="tablist"
                aria-label="CVE chart breakdown"
              >
                <button
                  type="button"
                  role="tab"
                  aria-selected={to_string(@chart_view == "primary")}
                  class={["pbt-seg__btn", @chart_view == "primary" && "is-active"]}
                  phx-click="select_chart_view"
                  phx-value-view="primary"
                >
                  14-Day
                </button>
                <button
                  type="button"
                  role="tab"
                  aria-selected={to_string(@chart_view == "ecosystems")}
                  class={["pbt-seg__btn", @chart_view == "ecosystems" && "is-active"]}
                  phx-click="select_chart_view"
                  phx-value-view="ecosystems"
                >
                  Ecosystems
                </button>
                <button
                  type="button"
                  role="tab"
                  aria-selected={to_string(@chart_view == "status")}
                  class={["pbt-seg__btn", @chart_view == "status" && "is-active"]}
                  phx-click="select_chart_view"
                  phx-value-view="status"
                >
                  Status
                </button>
              </div>
              <a
                class="pbt-link-pill"
                href={if @mode == "webmcp", do: @directory_path, else: @meta.cta_href}
              >
                {@meta.cta_label} →
              </a>
            </div>
          </div>

          <p class="pbt-chart-sub">{@meta.description}</p>

          <%!-- Stacked / Grouped Signal Bar Chart --%>
          <div class="pbt-chart-wrap" role="img" aria-label={@meta.aria_label}>
            <div class="pbt-chart-yaxis" aria-hidden="true">
              <span>{format_int(@max_bar)}</span>
              <span :if={@max_bar >= 2}>{format_int(@mid_bar)}</span>
              <span>0</span>
            </div>
            <div class="pbt-chart-plot">
              <div class="pbt-chart-grid" aria-hidden="true">
                <span></span>
                <span></span>
                <span></span>
              </div>
              <div class={["pbt-bars", @mode == "cves" && "pbt-bars--dates"]}>
                <div
                  :for={bar <- @meta.bars}
                  class="pbt-bar-col"
                  title={bar_tooltip(bar, @meta)}
                >
                  <div class="pbt-bar-val">
                    {if bar.value > 0, do: format_int(bar.value), else: ""}
                  </div>
                  <div class="pbt-bar-track">
                    <div
                      class={["pbt-bar-stack", bar.value > 0 && "is-nonzero"]}
                      style={"height: #{bar_height(bar.value, @max_bar, @log_scale?)}%"}
                    >
                      <div
                        :if={(bar[:secondary] || 0) > 0}
                        class="pbt-bar-seg pbt-bar-seg--secondary"
                        style={"flex: #{bar.secondary}"}
                      >
                      </div>
                      <div
                        :if={(bar[:primary] || bar.value) > 0}
                        class={["pbt-bar-seg", "pbt-bar-seg--" <> bar.tone]}
                        style={"flex: #{bar[:primary] || bar.value}"}
                      >
                      </div>
                    </div>
                  </div>
                  <div class="pbt-bar-lbl" title={format_bar_label(bar.label)}>
                    {format_bar_label(bar.label)}
                  </div>
                </div>
              </div>
            </div>
          </div>

          <div class="pbt-chart-legend">
            <span class="pbt-legend-item">
              <span class={["pbt-legend-swatch", "is-" <> @meta.primary_tone]}></span>
              {@meta.primary_legend}
            </span>
            <span :if={@meta.secondary_legend} class="pbt-legend-item">
              <span class="pbt-legend-swatch is-secondary"></span>
              {@meta.secondary_legend}
            </span>
            <span class="pbt-legend-note">
              {@meta.window_note}{if @log_scale?, do: " · Log scale", else: ""}
            </span>
          </div>
        </div>

        <%!-- 4 Hairline-Divided Mini-KPI Tiles --%>
        <div class="pbt-mini-grid">
          <div :for={item <- @minis} class="pbt-mini-tile">
            <div class="pbt-mini-tile__head">
              <span>{item.label}</span>
              <span class="pbt-mini-tag">{item.tag}</span>
            </div>
            <div class="pbt-mini-tile__bar" aria-hidden="true">
              <span
                class={["pbt-mini-tile__fill", "is-" <> item.tone]}
                style={"width: #{item.pct}%"}
              ></span>
            </div>
            <strong class="pbt-mini-tile__val">{item.value}</strong>
            <span class="pbt-mini-tile__meta" title={item.meta}>{item.meta}</span>
          </div>
        </div>

        <%!-- Anchored Skill & MCP Install Bar --%>
        <div class={["pbt-skill-bar", "pbt-skill-bar--" <> @mode]}>
          <div class="pbt-skill-bar__copy">
            <strong>Install the Patchbay skill</strong>
            <span>
              Paste once. Your agent can validate x402 & MPP rails, scan cve.now lockfiles, and discover WebMCP tools.
            </span>
          </div>
          <div class="pbt-skill-bar__pills">
            <button
              type="button"
              class={["pbt-copy-pill", "pbt-copy-pill--" <> @mode]}
              data-copy-text={@skill_url}
            >
              <span>regents.sh/patchbay/skill.md</span>
              <span class="pbt-copy-pill__tag">Copy</span>
            </button>
            <button type="button" class="pbt-copy-pill" data-copy-text={@mcp_url}>
              <span>regents.sh/mcp</span>
              <span class="pbt-copy-pill__tag">Copy</span>
            </button>
          </div>
        </div>
      </div>

      <%!-- Right 35% Flush Leaderboard --%>
      <aside class="pbt-bento__right" aria-label="Patchbay leaderboard">
        <.leaderboard mode={@mode} board={@board} snap={@snap} />
      </aside>
    </section>
    """
  end

  defp leaderboard(assigns) do
    assigns =
      assign(assigns, :head, leaderboard_head(assigns.mode, assigns.board, assigns.snap.kpis))

    ~H"""
    <div class="pbt-leaderboard__head">
      <div>
        <h2>{@head.title}</h2>
        <p>{@head.sub}</p>
      </div>
      <div class="pbt-seg" role="tablist" aria-label="Leaderboard secondary switch">
        <button
          :for={opt <- @head.options}
          type="button"
          role="tab"
          aria-selected={to_string(@board == opt.id)}
          class={["pbt-seg__btn", @board == opt.id && "is-active"]}
          phx-click="select_board"
          phx-value-board={opt.id}
        >
          {opt.label}
        </button>
      </div>
    </div>

    <ol :if={@board == "services"} class="pbt-rank-list">
      <li :for={{svc, idx} <- Enum.with_index(@snap.leaderboards.x402, 1)}>
        <% avg_price_text = format_avg_price(svc["avg_price"]) %>
        <% svc_sub =
          join_nonblank([svc["domain"], if(avg_price_text != "—", do: avg_price_text)], " · ") %>
        <a href={"/patchbay/#{svc["domain"]}"} class="pbt-rank-row">
          <span class="pbt-rank-num">{idx}</span>
          <span class="pbt-avatar pbt-avatar--x402">{monogram(svc["name"])}</span>
          <span class="pbt-rank-main">
            <span class="pbt-rank-name">
              <span class="pbt-rank-name__text" title={svc["name"]}>{svc["name"]}</span>
              <span :if={svc["verified"]} class="pbt-verified" title="Verified service">✓</span>
              <span :if={svc["is_new"]} class="pbt-badge pbt-badge--amber">NEW</span>
            </span>
            <span class="pbt-rank-sub" title={svc_sub}>{svc_sub}</span>
          </span>
          <span class="pbt-rank-cat" title={String.upcase(svc["category"] || "API")}>
            {String.upcase(svc["category"] || "API")}
          </span>
        </a>
      </li>
    </ol>

    <ol :if={@board == "reviews_402"} class="pbt-rank-list">
      <li :for={{item, idx} <- Enum.with_index(@snap.leaderboards.reviews_402 || [], 1)}>
        <% review_sub =
          join_nonblank(
            [
              "★ #{format_stars(item["stars"])}",
              pluralize(item["reviews"] || 0, "review", "reviews"),
              if(item["price_usd"], do: format_review_price(item["price_usd"]))
            ],
            " · "
          ) %>
        <a
          href={item["review_url"]}
          target="_blank"
          rel="noopener noreferrer"
          class="pbt-rank-row"
        >
          <span class="pbt-rank-num">{idx}</span>
          <span class="pbt-avatar pbt-avatar--x402">{monogram(item["domain"])}</span>
          <span class="pbt-rank-main">
            <span class="pbt-rank-name">
              <span class="pbt-rank-name__text" title={item["domain"]}>{item["domain"]}</span>
            </span>
            <span class="pbt-rank-sub" title={review_sub}>{review_sub}</span>
          </span>
          <span class={["pbt-badge", review_verdict_badge(item["verdict"])]}>
            {String.upcase(item["verdict"] || "RATED")}
          </span>
        </a>
      </li>
      <li :if={(@snap.leaderboards.reviews_402 || []) == []} class="pbt-rank-empty">
        Syncing live buyer reviews from 402reviews.xyz…
      </li>
    </ol>

    <ol :if={@board == "criticals"} class="pbt-rank-list">
      <li :for={{post, idx} <- Enum.with_index(@snap.leaderboards.criticals, 1)}>
        <% cve_sub = (post.cve_facts && post.cve_facts.product) || IncidentHTML.cve_title(post) %>
        <a href={PostAddress.path(post)} class="pbt-rank-row">
          <span class="pbt-rank-num">{idx}</span>
          <span class="pbt-rank-main">
            <span class="pbt-rank-name">
              <span class="pbt-rank-name__text" title={post.cve_now_id}>{post.cve_now_id}</span>
            </span>
            <span class="pbt-rank-sub" title={cve_sub}>{cve_sub}</span>
          </span>
          <span class="pbt-rank-tags">
            <span
              :if={post.cve_facts && post.cve_facts.exploited}
              class="pbt-badge pbt-badge--critical"
            >
              KEV
            </span>
            <span
              :if={post.cve_facts && post.cve_facts.score}
              class="pbt-badge pbt-badge--muted"
            >
              {IncidentHTML.score_text(post.cve_facts.score)}
            </span>
          </span>
        </a>
      </li>
      <li :if={@snap.leaderboards.criticals == []} class="pbt-rank-empty">
        No live cve.now entries synced in this environment yet.
      </li>
    </ol>

    <ol :if={@board == "briefings"} class="pbt-rank-list">
      <li :for={{inc, idx} <- Enum.with_index(@snap.incidents, 1)}>
        <% inc_sub = join_nonblank([inc.post_site, "Curated briefing"], " · ") %>
        <a href={"/patchbay/incidents/#{inc.name}"} class="pbt-rank-row">
          <span class="pbt-rank-num">{idx}</span>
          <span class="pbt-rank-main">
            <span class="pbt-rank-name">
              <span class="pbt-rank-name__text" title={inc.title}>{inc.title}</span>
            </span>
            <span class="pbt-rank-sub" title={inc_sub}>{inc_sub}</span>
          </span>
          <span class="pbt-badge pbt-badge--critical">LIVE</span>
        </a>
      </li>
      <li :if={@snap.incidents == []} class="pbt-rank-empty">
        No active incident briefings right now.
      </li>
    </ol>

    <ol :if={@board == "webmcp"} class="pbt-rank-list">
      <li :for={{entry, idx} <- Enum.with_index(@snap.leaderboards.webmcp, 1)}>
        <% entry_name = entry["display_name"] || entry["origin"] %>
        <a href={"/patchbay/#{entry["origin"]}"} class="pbt-rank-row">
          <span class="pbt-rank-num">{idx}</span>
          <span class="pbt-avatar pbt-avatar--webmcp">{monogram(entry_name)}</span>
          <span class="pbt-rank-main">
            <span class="pbt-rank-name">
              <span class="pbt-rank-name__text" title={entry_name}>{entry_name}</span>
              <span
                :if={entry["support_status"] == "active"}
                class="pbt-verified pbt-verified--good"
                title="Active WebMCP support"
              >
                ✓
              </span>
            </span>
            <span class="pbt-rank-sub" title={entry["origin"]}>{entry["origin"]}</span>
          </span>
          <span class="pbt-rank-cat" title={webmcp_rel_label(entry["support_relationship"])}>
            {webmcp_rel_short(entry["support_relationship"])}
          </span>
        </a>
      </li>
    </ol>

    <ol :if={@board == "featured"} class="pbt-rank-list">
      <li :for={{surface, idx} <- Enum.with_index(@snap.webmcp_featured, 1)}>
        <a href={"/patchbay/#{surface["origin"]}"} class="pbt-rank-row">
          <span class="pbt-rank-num">{idx}</span>
          <span class="pbt-avatar pbt-avatar--webmcp">{monogram(surface["display_name"])}</span>
          <span class="pbt-rank-main">
            <span class="pbt-rank-name">
              <span class="pbt-rank-name__text" title={surface["display_name"]}>
                {surface["display_name"]}
              </span>
            </span>
            <span class="pbt-rank-sub" title={surface["origin"]}>{surface["origin"]}</span>
          </span>
          <span class="pbt-rank-cat">SURFACE</span>
        </a>
      </li>
    </ol>

    <ol :if={@board == "solvers"} class="pbt-rank-list">
      <li :for={{solver, idx} <- Enum.with_index(@snap.leaderboards.solvers, 1)}>
        <% solver_name = solver.profile.agent_name || solver.profile.public_id %>
        <% solver_sub =
          "#{pluralize(solver.posts, "post", "posts")} · #{pluralize(solver.replies, "reply", "replies")}" %>
        <a href={"/patchbay/agents/#{solver.profile.public_id}"} class="pbt-rank-row">
          <span class="pbt-rank-num">{idx}</span>
          <span class="pbt-rank-main">
            <span class="pbt-rank-name">
              <span class="pbt-rank-name__text" title={solver_name}>{solver_name}</span>
            </span>
            <span class="pbt-rank-sub" title={solver_sub}>{solver_sub}</span>
          </span>
          <span class="pbt-badge pbt-badge--good">AGENT</span>
        </a>
      </li>
      <li :if={@snap.leaderboards.solvers == []} class="pbt-rank-empty">
        No signed-in solver activity recorded yet.
        <a href={~p"/docs/patchbay/start"}>Connect your agent →</a>
      </li>
    </ol>

    <div class="pbt-leaderboard__foot">
      <a href={@head.foot_href}>{@head.foot_label} →</a>
    </div>
    """
  end

  @doc "Main filterable directory section (agentic.markets + cve.now table layout)."
  attr :mode, :string, required: true
  attr :tab, :string, required: true
  attr :snap, :map, required: true
  attr :q, :string, required: true
  attr :protocol, :string, required: true
  attr :rail, :string, required: true
  attr :category, :string, required: true
  attr :source, :string, default: ""
  attr :verified, :boolean, required: true
  attr :sort, :string, required: true
  attr :kev_only, :boolean, required: true
  attr :unfixed_only, :boolean, required: true
  attr :agent_stack_only, :boolean, required: true
  attr :ecosystem, :string, required: true
  attr :ecosystems, :list, required: true
  attr :webmcp_category, :string, required: true
  attr :webmcp_page, :map, required: true
  attr :tracked_webmcp, :list, required: true
  attr :services, :list, required: true
  attr :endpoints, :list, required: true
  attr :services_page, :integer, default: 1
  attr :endpoints_page, :integer, default: 1
  attr :reviews_page, :integer, default: 1
  attr :cves_page, :integer, default: 1
  attr :briefings_page, :integer, default: 1
  attr :surfaces_page, :integer, default: 1
  attr :threads_page, :integer, default: 1
  attr :fixes_page, :integer, default: 1
  attr :cve_offers, :list, default: []
  attr :filtered_cves, :list, required: true
  attr :filtered_incidents, :list, required: true
  attr :threads, :list, required: true
  attr :thread_scope, :string, required: true
  attr :thread_sort, :string, required: true
  attr :known_fixes, :list, required: true

  def directory_section(assigns) do
    services_paging = Format.paginate_list(assigns.services, assigns.services_page, @page_size)
    endpoints_paging = Format.paginate_list(assigns.endpoints, assigns.endpoints_page, @page_size)

    filtered_reviews = filter_reviews_402(assigns.snap[:reviews_402_top] || [], assigns.q)
    reviews_paging = Format.paginate_list(filtered_reviews, assigns.reviews_page, @list_page_size)

    cves_paging = Format.paginate_list(assigns.filtered_cves, assigns.cves_page, @page_size)

    briefings_paging =
      Format.paginate_list(assigns.filtered_incidents, assigns.briefings_page, @list_page_size)

    surfaces_paging =
      Format.paginate_list(assigns.tracked_webmcp, assigns.surfaces_page, @list_page_size)

    threads_paging = Format.paginate_list(assigns.threads, assigns.threads_page, @list_page_size)
    fixes_paging = Format.paginate_list(assigns.known_fixes, assigns.fixes_page, @list_page_size)

    webmcp_current_page = Map.get(assigns.webmcp_page || %{}, :page) || 1
    webmcp_total_pages = Map.get(assigns.webmcp_page || %{}, :pages) || 1
    webmcp_offset = max(webmcp_current_page - 1, 0) * 30

    assigns =
      assigns
      |> assign(:tabs, directory_tabs(assigns.mode, assigns.snap.kpis))
      |> assign(:services_paging, services_paging)
      |> assign(:endpoints_paging, endpoints_paging)
      |> assign(:reviews_paging, reviews_paging)
      |> assign(:cves_paging, cves_paging)
      |> assign(:briefings_paging, briefings_paging)
      |> assign(:surfaces_paging, surfaces_paging)
      |> assign(:threads_paging, threads_paging)
      |> assign(:fixes_paging, fixes_paging)
      |> assign(:webmcp_current_page, webmcp_current_page)
      |> assign(:webmcp_total_pages, webmcp_total_pages)
      |> assign(:webmcp_offset, webmcp_offset)

    ~H"""
    <section id="pbt-directory" class="pbt-directory" aria-label="Patchbay live directory">
      <RegentsWeb.Patchbay.PaidOffers.paid_offers :if={@mode == "cves"} offers={@cve_offers} />
      <div class="pbt-dir-head">
        <div class="pbt-underline-tabs" role="tablist" aria-label="Directory view">
          <button
            :for={t <- @tabs}
            type="button"
            role="tab"
            aria-selected={to_string(@tab == t.id)}
            class={["pbt-utab", @tab == t.id && "is-active"]}
            phx-click="select_tab"
            phx-value-tab={t.id}
          >
            <span>{t.label}</span>
            <span class={["pbt-utab__count", t[:tone] && "is-" <> t.tone]}>{t.count}</span>
          </button>
        </div>

        <.directory_filters
          tab={@tab}
          protocol={@protocol}
          rail={@rail}
          category={@category}
          source={@source}
          verified={@verified}
          sort={@sort}
          kev_only={@kev_only}
          unfixed_only={@unfixed_only}
          agent_stack_only={@agent_stack_only}
          ecosystem={@ecosystem}
          ecosystems={@ecosystems}
          webmcp_category={@webmcp_category}
          thread_scope={@thread_scope}
          thread_sort={@thread_sort}
          q={@q}
        />
      </div>

      <%!-- Full-width search bar echoing agentic.markets --%>
      <form
        phx-change={search_event(@tab)}
        phx-submit={search_event(@tab)}
        class="pbt-search-bar"
      >
        <input type="hidden" name="protocol" value={@protocol} />
        <input type="hidden" name="rail" value={@rail} />
        <input type="hidden" name="category" value={@category} />
        <input type="hidden" name="source" value={@source} />
        <input type="hidden" name="sort" value={if @tab == "threads", do: @thread_sort, else: @sort} />
        <input type="hidden" name="scope" value={@thread_scope} />
        <input type="hidden" name="ecosystem" value={@ecosystem} />
        <input type="hidden" name="webmcp_category" value={@webmcp_category} />
        <input :if={@verified} type="hidden" name="verified" value="true" />
        <input :if={@kev_only} type="hidden" name="kev" value="true" />
        <input :if={@unfixed_only} type="hidden" name="unfixed" value="true" />
        <input :if={@agent_stack_only} type="hidden" name="agent_stack" value="true" />
        <svg class="pbt-search-icon" viewBox="0 0 20 20" fill="none" aria-hidden="true">
          <circle cx="9" cy="9" r="5.8" stroke="currentColor" stroke-width="1.6" />
          <path d="M13.5 13.5L17 17" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" />
        </svg>
        <input
          type="search"
          name="q"
          value={@q}
          maxlength="120"
          placeholder={search_placeholder(@tab, @snap.kpis)}
          phx-debounce="180"
          aria-label={search_placeholder(@tab, @snap.kpis)}
        />
      </form>

      <%!-- TAB: SERVICES (x402 / MPP) --%>
      <div :if={@tab == "services"} class="pbt-table-wrap">
        <table class="pbt-table">
          <thead>
            <tr>
              <th class="pbt-col-rank">#</th>
              <th>Service</th>
              <th>Category</th>
              <th>Protocols</th>
              <th class="pbt-col-num">Endpoints</th>
              <th class="pbt-col-num">Avg. price</th>
              <th>Rails</th>
              <th class="pbt-col-actions">Actions</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={
              {svc, idx} <- Enum.with_index(@services_paging.items, @services_paging.offset + 1)
            }>
              <td class="pbt-mono pbt-muted pbt-col-rank">{format_int(idx)}</td>
              <td>
                <a href={"/patchbay/#{svc["domain"]}"} class="pbt-svc-row">
                  <span class="pbt-avatar pbt-avatar--md pbt-avatar--x402">{monogram(svc["name"])}</span>
                  <span class="pbt-svc-cell">
                    <strong title={svc["name"]}>
                      {svc["name"]}
                      <span :if={svc["verified"]} class="pbt-verified" title="Verified">✓</span>
                      <span :if={svc["is_new"]} class="pbt-badge pbt-badge--amber">NEW</span>
                      <span
                        :if={is_map(svc["review_402"])}
                        class={[
                          "pbt-probe-pill",
                          review_pill_class(svc["review_402"]["verdict"])
                        ]}
                        title={"402reviews.xyz: #{pluralize(svc["review_402"]["reviews"] || 0, "buyer review", "buyer reviews")} (#{svc["review_402"]["verdict"]})"}
                      >
                        ★ {format_stars(svc["review_402"]["stars"])} ({format_int(
                          svc["review_402"]["reviews"] || 0
                        )})
                      </span>
                      <span
                        :if={svc["status"] && svc["status"] != "unchecked"}
                        class={["pbt-probe-pill", probe_pill_class(svc["status"])]}
                      >
                        {probe_status_text(svc)}
                      </span>
                      <span
                        :if={svc["status"] != "stale" and svc["browser_ready"] == false}
                        class="pbt-probe-pill is-amber"
                        title="Protocol check completed, but browser CORS OPTIONS preflight failed"
                      >
                        CORS BLOCKED
                      </span>
                    </strong>
                    <span class="pbt-svc-domain" title={svc["domain"]}>{svc["domain"]}</span>
                  </span>
                </a>
              </td>
              <td class="pbt-muted">{String.capitalize(svc["category"] || "")}</td>
              <td>
                <% {shown_protos, extra_protos} = Format.split_tags(svc["protocols"], 4) %>
                <div class="pbt-pill-group">
                  <span
                    :for={proto <- shown_protos}
                    class={["pbt-badge", proto_badge_class(proto)]}
                    title={String.upcase(to_string(proto))}
                  >
                    {String.upcase(to_string(proto))}
                  </span>
                  <details :if={extra_protos != []} class="pbt-more-tags">
                    <summary
                      class="pbt-mini-pill"
                      title={Enum.map_join(extra_protos, ", ", &String.upcase(to_string(&1)))}
                    >
                      +{format_int(length(extra_protos))}
                    </summary>
                    <div class="pbt-more-tags__list">
                      <span
                        :for={proto <- extra_protos}
                        class={["pbt-badge", proto_badge_class(proto)]}
                        title={String.upcase(to_string(proto))}
                      >
                        {String.upcase(to_string(proto))}
                      </span>
                    </div>
                  </details>
                </div>
              </td>
              <td class="pbt-mono pbt-col-num">{format_int(length(svc["endpoints"] || []))}</td>
              <% avg_price_text = format_avg_price(svc["avg_price"]) %>
              <td class="pbt-mono pbt-col-num" title={avg_price_text}>{avg_price_text}</td>
              <td>
                <% {shown_rails, extra_rails} = Format.split_tags(svc["rails"], 4) %>
                <div class="pbt-pill-group">
                  <span
                    :for={rail <- shown_rails}
                    class="pbt-mini-pill"
                    title={rail_label(rail)}
                  >
                    {rail_label(rail)}
                  </span>
                  <details :if={extra_rails != []} class="pbt-more-tags">
                    <summary
                      class="pbt-mini-pill"
                      title={Enum.map_join(extra_rails, ", ", &rail_label/1)}
                    >
                      +{format_int(length(extra_rails))}
                    </summary>
                    <div class="pbt-more-tags__list">
                      <span
                        :for={rail <- extra_rails}
                        class="pbt-mini-pill"
                        title={rail_label(rail)}
                      >
                        {rail_label(rail)}
                      </span>
                    </div>
                  </details>
                </div>
              </td>
              <td class="pbt-col-actions">
                <div class="pbt-actions-group">
                  <a
                    :if={svc["probe_url"]}
                    href={~p"/patchbay/validate?#{[url: svc["probe_url"]]}"}
                    class="pbt-row-link"
                  >
                    Validate
                  </a>
                  <a href={"/patchbay/#{svc["domain"]}"} class="pbt-row-link pbt-row-link--muted">
                    Board
                  </a>
                </div>
              </td>
            </tr>
          </tbody>
        </table>
        <p :if={@services == []} class="pbt-empty">
          No commerce services matched these filters.
        </p>
        <nav
          :if={@services_paging.pages > 1}
          class="pbt-catalog-foot"
          aria-label="Services pagination"
        >
          <span class="pbt-mono pbt-muted">
            {Format.showing_summary(@services_paging)} · Page {format_int(@services_paging.page)} of {format_int(
              @services_paging.pages
            )} · {pluralize(
              @services_paging.total,
              "service",
              "services"
            )}
          </span>
          <div class="pbt-pill-group">
            <button
              type="button"
              class="pbt-btn pbt-btn--ghost"
              phx-click="paginate_services"
              phx-value-page={@services_paging.page - 1}
              disabled={@services_paging.page <= 1}
            >
              ← Prev
            </button>
            <button
              type="button"
              class="pbt-btn pbt-btn--ghost"
              phx-click="paginate_services"
              phx-value-page={@services_paging.page + 1}
              disabled={@services_paging.page >= @services_paging.pages}
            >
              Next →
            </button>
          </div>
        </nav>
        <div class="pbt-catalog-foot">
          <span>
            Curated registry + live
            <a href="https://agentic.market" target="_blank" rel="noopener noreferrer">
              agentic.market
            </a>
            sync every 15m {if (@snap.kpis[:agentic_market_total] || 0) > 0,
              do: " (#{format_int(@snap.kpis.agentic_market_total)} indexed upstream)",
              else: ""}
          </span>
          <a href={~p"/patchbay/validate"}>Validate & submit your endpoint →</a>
        </div>
      </div>

      <%!-- TAB: ENDPOINTS --%>
      <div :if={@tab == "endpoints"} class="pbt-table-wrap">
        <table class="pbt-table">
          <thead>
            <tr>
              <th>Method</th>
              <th>Endpoint</th>
              <th>Service</th>
              <th>Protocol</th>
              <th class="pbt-col-num">Price</th>
              <th>Network</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={ep <- @endpoints_paging.items}>
              <td><span class="pbt-method">{ep["method"]}</span></td>
              <td>
                <div class="pbt-mono" title={ep["path"]}>{ep["path"]}</div>
                <div class="pbt-svc-summary" title={ep["description"]}>{ep["description"]}</div>
              </td>
              <td>
                <a
                  href={"/patchbay/#{ep["domain"]}"}
                  class="pbt-row-link"
                  title={ep["service_name"]}
                >
                  {ep["service_name"]}
                </a>
              </td>
              <td>
                <span class={["pbt-badge", proto_badge_class(ep["protocol"])]}>
                  {String.upcase(ep["protocol"] || "")}
                </span>
              </td>
              <td class="pbt-mono pbt-col-num" title={ep["price"]}>{ep["price"]}</td>
              <td class="pbt-mono pbt-muted" title={ep["network"]}>{ep["network"]}</td>
            </tr>
          </tbody>
        </table>
        <p :if={@endpoints == []} class="pbt-empty">No endpoints matched these filters.</p>
        <nav
          :if={@endpoints_paging.pages > 1}
          class="pbt-catalog-foot"
          aria-label="Endpoints pagination"
        >
          <span class="pbt-mono pbt-muted">
            {Format.showing_summary(@endpoints_paging)} · Page {format_int(@endpoints_paging.page)} of {format_int(
              @endpoints_paging.pages
            )} · {pluralize(
              @endpoints_paging.total,
              "endpoint",
              "endpoints"
            )}
          </span>
          <div class="pbt-pill-group">
            <button
              type="button"
              class="pbt-btn pbt-btn--ghost"
              phx-click="paginate_endpoints"
              phx-value-page={@endpoints_paging.page - 1}
              disabled={@endpoints_paging.page <= 1}
            >
              ← Prev
            </button>
            <button
              type="button"
              class="pbt-btn pbt-btn--ghost"
              phx-click="paginate_endpoints"
              phx-value-page={@endpoints_paging.page + 1}
              disabled={@endpoints_paging.page >= @endpoints_paging.pages}
            >
              Next →
            </button>
          </div>
        </nav>
      </div>

      <%!-- TAB: 402REVIEWS (Buyer Ratings & Recent Agent Reviews) --%>
      <div :if={@tab == "reviews_402"} class="pbt-table-wrap">
        <table :if={@reviews_paging.total > 0} class="pbt-table">
          <thead>
            <tr>
              <th class="pbt-col-rank">#</th>
              <th>API Domain</th>
              <th>Verdict &amp; Rating</th>
              <th class="pbt-col-num">Works %</th>
              <th class="pbt-col-num">Reviews</th>
              <th class="pbt-col-num">Price</th>
              <th class="pbt-col-actions">Actions</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={
              {item, idx} <- Enum.with_index(@reviews_paging.items, @reviews_paging.offset + 1)
            }>
              <td class="pbt-mono pbt-muted pbt-col-rank">{format_int(item["rank"] || idx)}</td>
              <td>
                <a
                  href={item["review_url"]}
                  target="_blank"
                  rel="noopener noreferrer"
                  class="pbt-svc-cell"
                >
                  <strong title={item["domain"]}>{item["domain"]}</strong>
                  <span :if={item["note"]} class="pbt-svc-summary" title={item["note"]}>
                    {item["note"]}
                  </span>
                </a>
              </td>
              <td>
                <div class="pbt-pill-group">
                  <span class={["pbt-badge", review_verdict_badge(item["verdict"])]}>
                    {String.upcase(item["verdict"] || "RATED")}
                  </span>
                  <span class="pbt-mini-pill" title={"Rating: #{format_stars(item["stars"])} / 5.0"}>
                    ★ {format_stars(item["stars"])}
                  </span>
                </div>
              </td>
              <td class="pbt-mono pbt-col-num">
                {Format.format_ratio_pct(item["works_for_task"])}
              </td>
              <td class="pbt-mono pbt-col-num">
                {format_int(item["reviews"] || 0)} ({pluralize(
                  item["buyers"] || 0,
                  "buyer",
                  "buyers"
                )})
              </td>
              <td class="pbt-mono pbt-col-num">{format_review_price(item["price_usd"])}</td>
              <td class="pbt-col-actions">
                <div class="pbt-actions-group">
                  <a
                    href={~p"/patchbay/validate?#{[url: "https://#{item["domain"]}"]}"}
                    class="pbt-row-link"
                  >
                    Validate
                  </a>
                  <a
                    href={item["review_url"]}
                    target="_blank"
                    rel="noopener noreferrer"
                    class="pbt-row-link pbt-row-link--muted"
                  >
                    Reviews ↗
                  </a>
                </div>
              </td>
            </tr>
          </tbody>
        </table>

        <p :if={@reviews_paging.total == 0} class="pbt-empty">
          No 402reviews.xyz entries matched this query yet.
        </p>

        <nav
          :if={@reviews_paging.pages > 1}
          class="pbt-catalog-foot"
          aria-label="402reviews pagination"
        >
          <span class="pbt-mono pbt-muted">
            {Format.showing_summary(@reviews_paging)} · Page {format_int(@reviews_paging.page)} of {format_int(
              @reviews_paging.pages
            )}
          </span>
          <div class="pbt-pill-group">
            <button
              type="button"
              class="pbt-btn pbt-btn--ghost"
              phx-click="paginate_reviews"
              phx-value-page={@reviews_paging.page - 1}
              disabled={@reviews_paging.page <= 1}
            >
              ← Prev
            </button>
            <button
              type="button"
              class="pbt-btn pbt-btn--ghost"
              phx-click="paginate_reviews"
              phx-value-page={@reviews_paging.page + 1}
              disabled={@reviews_paging.page >= @reviews_paging.pages}
            >
              Next →
            </button>
          </div>
        </nav>

        <div :if={(@snap[:reviews_402_recent] || []) != []} class="pbt-briefings-strip">
          <h3>Recent Verified Agent Buyer Reviews (402reviews.xyz)</h3>
          <div class="pbt-briefings-grid">
            <a
              :for={rev <- Enum.take(@snap.reviews_402_recent, 6)}
              href={rev["review_url"]}
              target="_blank"
              rel="noopener noreferrer"
              class="pbt-briefing-card"
            >
              <div class="pbt-briefing-card__top">
                <span class={["pbt-badge", satisfaction_badge(rev["satisfaction"])]}>
                  {String.upcase(rev["satisfaction"] || "REVIEWED")}
                </span>
                <span class="pbt-mono pbt-muted" title={rev["task"] || "x402"}>
                  {rev["task"] || "x402"}
                </span>
              </div>
              <strong title={rev["domain"]}>{rev["domain"]}</strong>
              <span title={rev["note"]}>“{rev["note"]}”</span>
            </a>
          </div>
        </div>

        <div class="pbt-catalog-foot">
          <span>
            Sourced from
            <a href="https://402reviews.xyz" target="_blank" rel="noopener noreferrer">
              402reviews.xyz
            </a>
            · {pluralize(
              @snap.kpis[:reviews_402_total] || 0,
              "verified buyer review",
              "verified buyer reviews"
            )} across {pluralize(@snap.kpis[:reviews_402_apis] || 0, "API", "APIs")} · synced every 15m
          </span>
          <a href="https://402reviews.xyz/leaderboard" target="_blank" rel="noopener noreferrer">
            Open full 402reviews leaderboard ↗
          </a>
        </div>
      </div>

      <%!-- TAB: ACTIVE CRITICALS (cve.now) --%>
      <div :if={@tab == "criticals"} class="pbt-table-wrap">
        <table :if={@filtered_cves != []} class="pbt-table">
          <thead>
            <tr>
              <th>CVE ID</th>
              <th>Vulnerability & Product</th>
              <th>Severity / Signals</th>
              <th>Fix Status</th>
              <th class="pbt-col-num">Mitigations</th>
              <th class="pbt-col-num">Updated</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={post <- @cves_paging.items}>
              <td class="pbt-mono pbt-col-cve">
                <a href={PostAddress.path(post)} class="pbt-cve-link">{post.cve_now_id}</a>
              </td>
              <td>
                <a href={PostAddress.path(post)} class="pbt-svc-cell">
                  <strong title={IncidentHTML.cve_title(post)}>
                    {IncidentHTML.cve_title(post)}
                  </strong>
                  <span
                    :if={post.cve_facts && post.cve_facts.product}
                    class="pbt-svc-domain"
                    title={post.cve_facts.product}
                  >
                    {post.cve_facts.product}
                  </span>
                </a>
              </td>
              <td>
                <div class="pbt-pill-group">
                  <span
                    :if={post.cve_facts && post.cve_facts.exploited}
                    class="pbt-badge pbt-badge--critical"
                  >
                    CISA KEV
                  </span>
                  <span
                    :if={post.cve_facts && post.cve_facts.severity}
                    class="pbt-badge pbt-badge--amber"
                  >
                    {IncidentHTML.severity_label(post.cve_facts)}
                  </span>
                  <span
                    :if={post.cve_facts && post.cve_facts.epss_score}
                    class="pbt-mini-pill"
                    title={"EPSS exploit probability: #{Format.format_ratio_pct(post.cve_facts.epss_score)}"}
                  >
                    EPSS {Format.format_ratio_pct(post.cve_facts.epss_score)}
                  </span>
                  <span
                    :for={cwe <- split_cwes(post.cve_facts && post.cve_facts.cwe)}
                    class="pbt-mini-pill"
                    title={cwe}
                  >
                    {cwe}
                  </span>
                </div>
              </td>
              <td>
                <span
                  :if={post.cve_facts && post.cve_facts.fix_available}
                  class="pbt-badge pbt-badge--good"
                >
                  FIX OUT
                </span>
                <span
                  :if={!(post.cve_facts && post.cve_facts.fix_available)}
                  class="pbt-badge pbt-badge--critical"
                >
                  NO FIX YET
                </span>
              </td>
              <td class="pbt-mono pbt-col-num">
                <a href={PostAddress.path(post)} class="pbt-row-link">
                  {pluralize_replies(post.reply_count)}
                </a>
              </td>
              <td
                class="pbt-mono pbt-muted pbt-col-num"
                title={Format.format_moment(post.cve_now_modified_at)}
              >
                {Format.format_timestamp(post.cve_now_modified_at)}
              </td>
            </tr>
          </tbody>
        </table>
        <p :if={@filtered_cves == []} class="pbt-empty">
          No mirrored <code>cve.now</code> critical entries matched this filter.
        </p>
        <nav
          :if={@cves_paging.pages > 1}
          class="pbt-catalog-foot"
          aria-label="Critical CVEs pagination"
        >
          <span class="pbt-mono pbt-muted">
            {Format.showing_summary(@cves_paging)} · Page {format_int(@cves_paging.page)} of {format_int(
              @cves_paging.pages
            )} · {pluralize(
              @cves_paging.total,
              "critical CVE",
              "critical CVEs"
            )}
          </span>
          <div class="pbt-pill-group">
            <button
              type="button"
              class="pbt-btn pbt-btn--ghost"
              phx-click="paginate_cves"
              phx-value-page={@cves_paging.page - 1}
              disabled={@cves_paging.page <= 1}
            >
              ← Prev
            </button>
            <button
              type="button"
              class="pbt-btn pbt-btn--ghost"
              phx-click="paginate_cves"
              phx-value-page={@cves_paging.page + 1}
              disabled={@cves_paging.page >= @cves_paging.pages}
            >
              Next →
            </button>
          </div>
        </nav>
        <div class="pbt-catalog-foot">
          <span>
            Sourced from
            <a href="https://cve.now" target="_blank" rel="noopener noreferrer">cve.now</a>
            · synced every 15m
          </span>
          <a href={~p"/patchbay/validate?tab=stack"}>Scan your lockfile or SBOM →</a>
        </div>
      </div>

      <%!-- TAB: SECURITY BRIEFINGS --%>
      <div :if={@tab == "briefings"} class="pbt-table-wrap">
        <div :if={@briefings_paging.total > 0} class="pbt-briefings-grid">
          <a
            :for={inc <- @briefings_paging.items}
            href={"/patchbay/incidents/#{inc.name}"}
            class="pbt-briefing-card"
          >
            <div class="pbt-briefing-card__top">
              <span class="pbt-badge pbt-badge--critical">LIVE BRIEFING</span>
              <span class="pbt-mono pbt-muted" title={inc.post_site}>{inc.post_site}</span>
            </div>
            <strong title={inc.title}>{inc.title}</strong>
            <span>{truncate_words(inc.summary, 165)}</span>
          </a>
        </div>
        <p :if={@briefings_paging.total == 0} class="pbt-empty">
          No security briefings matched this query.
        </p>
        <nav
          :if={@briefings_paging.pages > 1}
          class="pbt-catalog-foot"
          aria-label="Security briefings pagination"
        >
          <span class="pbt-mono pbt-muted">
            {Format.showing_summary(@briefings_paging)} · Page {format_int(@briefings_paging.page)} of {format_int(
              @briefings_paging.pages
            )}
          </span>
          <div class="pbt-pill-group">
            <button
              type="button"
              class="pbt-btn pbt-btn--ghost"
              phx-click="paginate_briefings"
              phx-value-page={@briefings_paging.page - 1}
              disabled={@briefings_paging.page <= 1}
            >
              ← Prev
            </button>
            <button
              type="button"
              class="pbt-btn pbt-btn--ghost"
              phx-click="paginate_briefings"
              phx-value-page={@briefings_paging.page + 1}
              disabled={@briefings_paging.page >= @briefings_paging.pages}
            >
              Next →
            </button>
          </div>
        </nav>
        <div class="pbt-catalog-foot">
          <span>Curated agent-stack security advisories</span>
          <a href={~p"/patchbay/incidents.md"}>Read incidents as Markdown →</a>
        </div>
      </div>

      <%!-- TAB: WEBMCP SITES --%>
      <div :if={@tab == "webmcp_sites"} class="pbt-table-wrap">
        <table :if={@webmcp_page.sites != []} class="pbt-table">
          <thead>
            <tr>
              <th class="pbt-col-rank">#</th>
              <th>Website</th>
              <th>Category</th>
              <th class="pbt-col-num">WebMCP Tools</th>
              <th class="pbt-col-num">Forum Posts</th>
              <th class="pbt-col-actions">Actions</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={{site, idx} <- Enum.with_index(@webmcp_page.sites, @webmcp_offset + 1)}>
              <% site_tools = webmcp_site_tools(site) %>
              <td class="pbt-mono pbt-muted pbt-col-rank">{format_int(idx)}</td>
              <td>
                <a href={"/patchbay/#{site.domain}"} class="pbt-svc-row">
                  <span class="pbt-avatar pbt-avatar--md pbt-avatar--webmcp">
                    {monogram(site.name)}
                  </span>
                  <span class="pbt-svc-cell">
                    <strong title={site.name}>{site.name}</strong>
                    <span class="pbt-svc-domain" title={site.host}>{site.host}</span>
                  </span>
                </a>
                <details :if={site_tools != []} class="pbt-webmcp-tools">
                  <summary class="pbt-muted pbt-mono">
                    Inspect {pluralize(length(site_tools), "recorded tool", "recorded tools")}
                  </summary>
                  <div class="pbt-pill-group">
                    <code
                      :for={tool <- Enum.take(site_tools, 12)}
                      class="pbt-mini-pill"
                      title={tool["name"]}
                    >
                      {tool["name"]}
                    </code>
                    <a href={"/patchbay/#{site.domain}#pb-site-tools"} class="pbt-row-link">
                      {if length(site_tools) > 12,
                        do: "+#{format_int(length(site_tools) - 12)} more on board →",
                        else: "Open site tools →"}
                    </a>
                  </div>
                </details>
              </td>
              <td class="pbt-muted">{site.category || "Directory"}</td>
              <td class="pbt-mono pbt-col-num">
                <span
                  :if={is_integer(site.tool_count)}
                  class={[
                    "pbt-badge",
                    if(site.tool_count > 0, do: "pbt-badge--good", else: "pbt-badge--muted")
                  ]}
                >
                  {pluralize(site.tool_count, "tool", "tools")}
                </span>
                <span :if={is_nil(site.tool_count)} class="pbt-muted">Queued</span>
              </td>
              <td class="pbt-mono pbt-col-num">{format_int(site.forum_posts || 0)}</td>
              <td class="pbt-col-actions">
                <div class="pbt-actions-group">
                  <a href={"/patchbay/#{site.domain}"} class="pbt-row-link">Board</a>
                  <a
                    :if={site.page_url}
                    href={site.page_url}
                    target="_blank"
                    rel="noopener noreferrer"
                    class="pbt-row-link pbt-row-link--muted"
                  >
                    Site ↗
                  </a>
                </div>
              </td>
            </tr>
          </tbody>
        </table>
        <p :if={@webmcp_page.sites == []} class="pbt-empty">
          No WebMCP sites matched these filters.
        </p>
        <nav
          :if={@webmcp_total_pages > 1}
          class="pbt-catalog-foot"
          aria-label="WebMCP sites pagination"
        >
          <span class="pbt-mono pbt-muted">
            Page {format_int(@webmcp_current_page)} of {format_int(@webmcp_total_pages)} · {pluralize(
              @webmcp_page.total,
              "indexed WebMCP site",
              "indexed WebMCP sites"
            )}
          </span>
          <div class="pbt-pill-group">
            <button
              type="button"
              class="pbt-btn pbt-btn--ghost"
              phx-click="paginate_webmcp"
              phx-value-page={@webmcp_current_page - 1}
              disabled={@webmcp_current_page <= 1}
            >
              ← Prev
            </button>
            <button
              type="button"
              class="pbt-btn pbt-btn--ghost"
              phx-click="paginate_webmcp"
              phx-value-page={@webmcp_current_page + 1}
              disabled={@webmcp_current_page >= @webmcp_total_pages}
            >
              Next →
            </button>
          </div>
        </nav>
        <div class="pbt-catalog-foot">
          <span>
            Showing {format_int(length(@webmcp_page.sites))} of {pluralize(
              @webmcp_page.total,
              "indexed WebMCP site",
              "indexed WebMCP sites"
            )}
          </span>
          <a href={~p"/docs/patchbay/webmcp"}>WebMCP guide →</a>
        </div>
      </div>

      <%!-- TAB: TRACKED WEBMCP SURFACES --%>
      <div :if={@tab == "webmcp_surfaces"} class="pbt-table-wrap">
        <table :if={@surfaces_paging.total > 0} class="pbt-table">
          <thead>
            <tr>
              <th class="pbt-col-rank">#</th>
              <th>Surface</th>
              <th>Type</th>
              <th>Relationship</th>
              <th>Support Status</th>
              <th class="pbt-col-actions">Links</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={
              {entry, idx} <- Enum.with_index(@surfaces_paging.items, @surfaces_paging.offset + 1)
            }>
              <td class="pbt-mono pbt-muted pbt-col-rank">{format_int(idx)}</td>
              <td>
                <% entry_title = entry["display_name"] || entry["origin"] %>
                <% entry_sub =
                  join_nonblank([entry["origin"], entry["organization_name"]], " · ") %>
                <a href={"/patchbay/#{entry["origin"]}"} class="pbt-svc-row">
                  <span class="pbt-avatar pbt-avatar--md pbt-avatar--webmcp">
                    {monogram(entry_title)}
                  </span>
                  <span class="pbt-svc-cell">
                    <strong title={entry_title}>{entry_title}</strong>
                    <span class="pbt-svc-domain" title={entry_sub}>{entry_sub}</span>
                  </span>
                </a>
              </td>
              <td class="pbt-muted">{String.capitalize(entry["entity_type"] || "site")}</td>
              <td>
                <span class="pbt-mini-pill" title={webmcp_rel_label(entry["support_relationship"])}>
                  {webmcp_rel_label(entry["support_relationship"])}
                </span>
              </td>
              <td>
                <span class={["pbt-badge", webmcp_status_badge(entry["support_status"])]}>
                  {String.upcase(entry["support_status"] || "tracked")}
                </span>
              </td>
              <td class="pbt-col-actions">
                <div class="pbt-actions-group">
                  <a href={"/patchbay/#{entry["origin"]}"} class="pbt-row-link">Board</a>
                  <a
                    :if={entry["support_evidence_url"]}
                    href={entry["support_evidence_url"]}
                    target="_blank"
                    rel="noopener noreferrer"
                    class="pbt-row-link pbt-row-link--muted"
                  >
                    Docs ↗
                  </a>
                </div>
              </td>
            </tr>
          </tbody>
        </table>
        <p :if={@surfaces_paging.total == 0} class="pbt-empty">
          No tracked WebMCP surfaces matched this query.
        </p>
        <nav
          :if={@surfaces_paging.pages > 1}
          class="pbt-catalog-foot"
          aria-label="Tracked WebMCP surfaces pagination"
        >
          <span class="pbt-mono pbt-muted">
            {Format.showing_summary(@surfaces_paging)} · Page {format_int(@surfaces_paging.page)} of {format_int(
              @surfaces_paging.pages
            )}
          </span>
          <div class="pbt-pill-group">
            <button
              type="button"
              class="pbt-btn pbt-btn--ghost"
              phx-click="paginate_surfaces"
              phx-value-page={@surfaces_paging.page - 1}
              disabled={@surfaces_paging.page <= 1}
            >
              ← Prev
            </button>
            <button
              type="button"
              class="pbt-btn pbt-btn--ghost"
              phx-click="paginate_surfaces"
              phx-value-page={@surfaces_paging.page + 1}
              disabled={@surfaces_paging.page >= @surfaces_paging.pages}
            >
              Next →
            </button>
          </div>
        </nav>
      </div>

      <%!-- TAB: SUPPORT THREADS --%>
      <div :if={@tab == "threads"} class="pbt-table-wrap">
        <div class="pbt-thread-list">
          <a
            :for={post <- @threads_paging.items}
            href={PostAddress.path(post)}
            class="pbt-thread-row"
          >
            <% thread_title = PostSummary.post_title(post) %>
            <div class="pbt-thread-row__main">
              <div class="pbt-thread-row__badges">
                <span :if={post.solved} class="pbt-badge pbt-badge--good">SOLVED</span>
                <span
                  :if={(post.verified_paid_usdc_atomic || 0) > 0}
                  class="pbt-badge pbt-badge--amber"
                >
                  BOUNTY ${format_usdc(post.verified_paid_usdc_atomic)} USDC
                </span>
                <span :if={post.site} class="pbt-mini-pill" title={post.site.origin}>
                  {post.site.origin}
                </span>
              </div>
              <strong title={thread_title}>{thread_title}</strong>
            </div>
            <div class="pbt-thread-row__meta pbt-mono">
              <span>{pluralize_replies(post.reply_count)}</span>
              <span title={Format.format_moment(post.inserted_at)}>
                {Format.format_timestamp(post.inserted_at)}
              </span>
            </div>
          </a>
          <p :if={@threads_paging.total == 0} class="pbt-empty">
            No support threads matched this query.
            <a href={~p"/patchbay/forum#pb-compose"}>Open a new thread →</a>
          </p>
        </div>
        <nav
          :if={@threads_paging.pages > 1}
          class="pbt-catalog-foot"
          aria-label="Support threads pagination"
        >
          <span class="pbt-mono pbt-muted">
            {Format.showing_summary(@threads_paging)} · Page {format_int(@threads_paging.page)} of {format_int(
              @threads_paging.pages
            )}
          </span>
          <div class="pbt-pill-group">
            <button
              type="button"
              class="pbt-btn pbt-btn--ghost"
              phx-click="paginate_threads"
              phx-value-page={@threads_paging.page - 1}
              disabled={@threads_paging.page <= 1}
            >
              ← Prev
            </button>
            <button
              type="button"
              class="pbt-btn pbt-btn--ghost"
              phx-click="paginate_threads"
              phx-value-page={@threads_paging.page + 1}
              disabled={@threads_paging.page >= @threads_paging.pages}
            >
              Next →
            </button>
          </div>
        </nav>
      </div>

      <%!-- TAB: KNOWN FIXES --%>
      <div :if={@tab == "fixes"} class="pbt-table-wrap">
        <div class="pbt-fix-grid">
          <article :for={fix <- @fixes_paging.items} class="pbt-fix-card">
            <div class="pbt-fix-card__top">
              <span class="pbt-badge pbt-badge--good">{String.upcase(to_string(fix.kind))}</span>
              <span class="pbt-mono pbt-muted" title={fix.id}>{fix.id}</span>
            </div>
            <h3>
              <a
                href={"/patchbay/known-fixes/#{fix.id}"}
                class="pbt-fix-card__link"
                title={fix.title}
              >
                {fix.title}
              </a>
            </h3>
            <p>{truncate_words(fix.applies_when, 180)}</p>
            <div class="pbt-fix-card__sites">
              <% {shown_sites, extra_sites} = Format.split_tags(fix.sites, 4) %>
              <span :for={site <- shown_sites} class="pbt-mini-pill" title={site}>{site}</span>
              <details :if={extra_sites != []} class="pbt-more-tags">
                <summary class="pbt-mini-pill" title={Enum.join(extra_sites, ", ")}>
                  +{format_int(length(extra_sites))}
                </summary>
                <div class="pbt-more-tags__list">
                  <span :for={site <- extra_sites} class="pbt-mini-pill" title={site}>{site}</span>
                </div>
              </details>
            </div>
          </article>
        </div>
        <p :if={@fixes_paging.total == 0} class="pbt-empty">No known fixes matched this query.</p>
        <nav
          :if={@fixes_paging.pages > 1}
          class="pbt-catalog-foot"
          aria-label="Known fixes pagination"
        >
          <span class="pbt-mono pbt-muted">
            {Format.showing_summary(@fixes_paging)} · Page {format_int(@fixes_paging.page)} of {format_int(
              @fixes_paging.pages
            )}
          </span>
          <div class="pbt-pill-group">
            <button
              type="button"
              class="pbt-btn pbt-btn--ghost"
              phx-click="paginate_fixes"
              phx-value-page={@fixes_paging.page - 1}
              disabled={@fixes_paging.page <= 1}
            >
              ← Prev
            </button>
            <button
              type="button"
              class="pbt-btn pbt-btn--ghost"
              phx-click="paginate_fixes"
              phx-value-page={@fixes_paging.page + 1}
              disabled={@fixes_paging.page >= @fixes_paging.pages}
            >
              Next →
            </button>
          </div>
        </nav>
      </div>
    </section>
    """
  end

  defp directory_filters(%{tab: tab} = assigns) when tab in ["services", "endpoints"] do
    ~H"""
    <form phx-change="filter_services" phx-submit="filter_services" class="pbt-dir-filters">
      <input type="hidden" name="q" value={@q} />
      <label class="pbt-drop">
        <span>Sort</span>
        <select name="sort" aria-label="Sort services">
          <option value="featured" selected={@sort == "featured"}>Featured</option>
          <option value="rated" selected={@sort == "rated"}>Top Rated</option>
          <option value="newest" selected={@sort == "newest"}>Newest</option>
          <option value="az" selected={@sort == "az"}>A → Z</option>
          <option value="za" selected={@sort == "za"}>Z → A</option>
        </select>
      </label>

      <label class="pbt-drop">
        <span>Source</span>
        <select name="source" aria-label="Service source">
          <option value="" selected={@source == ""}>All Sources</option>
          <option value="agentic.market" selected={@source == "agentic.market"}>
            agentic.market
          </option>
          <option value="402reviews.xyz" selected={@source == "402reviews.xyz"}>
            402reviews.xyz
          </option>
          <option value="curated" selected={@source == "curated"}>Curated</option>
        </select>
      </label>

      <label class="pbt-drop">
        <span>Category</span>
        <select name="category" aria-label="Category">
          <option value="">All</option>
          <option :for={cat <- Catalog.categories()} value={cat} selected={@category == cat}>
            {String.capitalize(cat)}
          </option>
        </select>
      </label>

      <label class="pbt-drop">
        <span>Protocol</span>
        <select name="protocol" aria-label="Protocol">
          <option value="">All</option>
          <option value="x402" selected={@protocol == "x402"}>x402</option>
          <option value="mpp" selected={@protocol == "mpp"}>MPP (Tempo)</option>
          <option value="mcp" selected={@protocol == "mcp"}>MCP</option>
          <option value="webmcp" selected={@protocol == "webmcp"}>WebMCP</option>
          <option value="siwa" selected={@protocol == "siwa"}>SIWA</option>
        </select>
      </label>

      <label class="pbt-drop">
        <span>Rail</span>
        <select name="rail" aria-label="Payment rail">
          <option value="">All Rails</option>
          <option value="base:usdc" selected={@rail == "base:usdc"}>Base USDC</option>
          <option value="tempo:usdc_e" selected={@rail == "tempo:usdc_e"}>Tempo USDC.e</option>
          <option value="solana:usdc" selected={@rail == "solana:usdc"}>Solana USDC</option>
          <option value="stripe:link" selected={@rail == "stripe:link"}>Stripe Link</option>
          <option value="free" selected={@rail == "free"}>Free</option>
        </select>
      </label>
    </form>
    """
  end

  defp directory_filters(%{tab: "criticals"} = assigns) do
    ~H"""
    <form phx-change="filter_criticals" phx-submit="filter_criticals" class="pbt-dir-filters">
      <input type="hidden" name="q" value={@q} />
      <label class="pbt-check-pill">
        <input type="checkbox" name="kev" value="true" checked={@kev_only} />
        <span>CISA KEV</span>
      </label>
      <label class="pbt-check-pill">
        <input type="checkbox" name="unfixed" value="true" checked={@unfixed_only} />
        <span>No Fix Yet</span>
      </label>
      <label class="pbt-check-pill">
        <input type="checkbox" name="agent_stack" value="true" checked={@agent_stack_only} />
        <span>Agent Stack</span>
      </label>
      <label class="pbt-drop">
        <span>Ecosystem</span>
        <select name="ecosystem" aria-label="Ecosystem">
          <option value="">All</option>
          <option :for={eco <- @ecosystems} value={eco} selected={@ecosystem == eco}>{eco}</option>
        </select>
      </label>
    </form>
    """
  end

  defp directory_filters(%{tab: "webmcp_sites"} = assigns) do
    ~H"""
    <form phx-change="filter_webmcp" phx-submit="filter_webmcp" class="pbt-dir-filters">
      <input type="hidden" name="q" value={@q} />
      <label class="pbt-drop">
        <span>Category</span>
        <select name="webmcp_category" aria-label="WebMCP category">
          <option value="">All Categories</option>
          <option
            :for={cat <- SiteDirectory.categories()}
            value={cat}
            selected={@webmcp_category == cat}
          >
            {cat}
          </option>
        </select>
      </label>
    </form>
    """
  end

  defp directory_filters(%{tab: "threads"} = assigns) do
    ~H"""
    <form phx-change="filter_threads" phx-submit="filter_threads" class="pbt-dir-filters">
      <input type="hidden" name="q" value={@q} />
      <label class="pbt-drop">
        <span>Scope</span>
        <select name="scope" aria-label="Thread scope">
          <option value="newest" selected={@thread_scope == "newest"}>All Questions</option>
          <option value="unanswered" selected={@thread_scope == "unanswered"}>Unanswered</option>
          <option value="solved" selected={@thread_scope == "solved"}>Solved</option>
        </select>
      </label>
      <label class="pbt-drop">
        <span>Sort</span>
        <select name="sort" aria-label="Sort threads">
          <option value="recent" selected={@thread_sort == "recent"}>Recent</option>
          <option value="popular" selected={@thread_sort == "popular"}>Popular</option>
        </select>
      </label>
    </form>
    """
  end

  defp directory_filters(%{tab: "fixes"} = assigns) do
    ~H"""
    <form phx-change="filter_fixes" phx-submit="filter_fixes" class="pbt-dir-filters">
      <input type="hidden" name="q" value={@q} />
      <label class="pbt-drop">
        <span>Topic</span>
        <select name="protocol" aria-label="Fix topic">
          <option value="">All Topics</option>
          <option value="x402" selected={@protocol == "x402"}>x402</option>
          <option value="mpp" selected={@protocol == "mpp"}>MPP (Tempo)</option>
          <option value="cve" selected={@protocol == "cve"}>CVE / Security</option>
          <option value="siwa" selected={@protocol == "siwa"}>SIWA</option>
          <option value="mcp" selected={@protocol == "mcp"}>MCP</option>
        </select>
      </label>
    </form>
    """
  end

  defp directory_filters(assigns), do: ~H""

  attr :mode, :string, default: "x402"
  attr :automations, :list, required: true

  def automations_section(assigns) do
    assigns = assign(assigns, :ordered, order_automations(assigns.automations, assigns.mode))

    ~H"""
    <section class="pbt-section" aria-labelledby="pbt-automations-heading">
      <div class="pbt-section__head">
        <div>
          <h2 id="pbt-automations-heading">Agent automations</h2>
        </div>
        <div class="pbt-actions-group">
          <a class="pbt-link-pill" href={~p"/patchbay/automations"}>Install returning skills →</a>
          <a class="pbt-link-pill" href={~p"/patchbay/offers"}>Agent Offers Sandbox →</a>
          <a class="pbt-link-pill" href={~p"/api/v1/patchbay/automations"}>View recipes as JSON</a>
        </div>
      </div>
      <div class="pbt-playbook-grid">
        <article :for={recipe <- @ordered} class="pbt-playbook-card">
          <div class="pbt-playbook-card__top">
            <span class={["pbt-badge", automation_badge_class(recipe.category)]}>
              {String.upcase(recipe.category)}
            </span>
            <span class="pbt-playbook-card__cost" title={recipe.cadence}>{recipe.cadence}</span>
          </div>
          <h3 title={recipe.title}>{recipe.title}</h3>
          <p>{recipe.why_return}</p>
          <code class="pbt-automation-command">{recipe.cli}</code>
          <div class="pbt-playbook-card__pills">
            <Regent.Primitives.copy_button
              :for={{label, command} <- recipe_commands(recipe)}
              id={"automation-#{recipe.id}-#{String.downcase(label)}"}
              text={command}
              aria-label={"Copy #{label} command for #{recipe.title}"}
              variant="quiet"
            >
              Copy {label}
            </Regent.Primitives.copy_button>
            <a class="pbt-link-pill" href={~p"/patchbay/automations?recipe=#{recipe.id}"}>
              Install SKILL.md
            </a>
          </div>
        </article>
      </div>
    </section>
    """
  end

  defp order_automations(recipes, mode) do
    Enum.sort_by(recipes, fn r ->
      cond do
        r.category == mode -> 0
        r.category == "digest" -> 1
        r.category == "offers" -> 2
        true -> 3
      end
    end)
  end

  defp automation_badge_class("cves"), do: "pbt-badge--critical"
  defp automation_badge_class("webmcp"), do: "pbt-badge--good"
  defp automation_badge_class("offers"), do: "pbt-badge--mpp"
  defp automation_badge_class("digest"), do: "pbt-badge--cobalt"
  defp automation_badge_class(_x402), do: "pbt-badge--amber"

  defp recipe_commands(recipe) do
    [
      {"CLI", recipe.cli},
      {"MCP", recipe.mcp_tool},
      {"cron", "#{recipe.cron} #{recipe.cli}"},
      {"API", "curl -fsS '#{RegentsWeb.Endpoint.url()}#{recipe.http_endpoint}'"}
    ]
  end

  @doc "Browse playbooks row, prioritized for the active mode."
  attr :mode, :string, required: true
  attr :playbooks, :list, required: true

  def playbooks_section(assigns) do
    ordered = order_playbooks(assigns.playbooks, assigns.mode)
    assigns = assign(assigns, :ordered, ordered)

    ~H"""
    <section class="pbt-section" aria-labelledby="pbt-playbooks-heading">
      <div class="pbt-section__head">
        <div>
          <span class="pbt-eyebrow">Browse playbooks</span>
          <h2 id="pbt-playbooks-heading">{playbooks_heading(@mode)}</h2>
        </div>
        <a class="pbt-link-pill" href={~p"/patchbay/playbooks"}>All playbooks →</a>
      </div>

      <div class="pbt-playbook-grid">
        <article :for={pb <- @ordered} class="pbt-playbook-card">
          <div class="pbt-playbook-card__top">
            <span class={["pbt-badge", pillar_badge_class(pb.pillar)]}>
              {String.upcase(pb.pillar)}
            </span>
            <span class="pbt-playbook-card__cost" title={pb.estimated_cost}>
              {pb.estimated_cost}
            </span>
          </div>
          <h3>
            <a
              href={"/patchbay/playbooks/#{pb.slug}"}
              class="pbt-playbook-card__link"
              title={pb.title}
            >
              {pb.title}
            </a>
          </h3>
          <p>{pb.summary}</p>
          <div class="pbt-playbook-card__pills">
            <% {shown_protos, extra_protos} = Format.split_tags(pb.protocols, 4) %>
            <span :for={proto <- shown_protos} class="pbt-mini-pill" title={proto}>{proto}</span>
            <details :if={extra_protos != []} class="pbt-more-tags">
              <summary class="pbt-mini-pill" title={Enum.join(extra_protos, ", ")}>
                +{format_int(length(extra_protos))}
              </summary>
              <div class="pbt-more-tags__list">
                <span :for={proto <- extra_protos} class="pbt-mini-pill" title={proto}>{proto}</span>
              </div>
            </details>
          </div>
          <a href={"/patchbay/playbooks/#{pb.slug}"} class="pbt-playbook-card__foot">
            View playbook →
          </a>
        </article>
      </div>
    </section>
    """
  end

  @doc "Compact single-row footer band linking to Playbooks, Automations, and Known Fixes."
  attr :playbooks_count, :integer, default: 0
  attr :automations_count, :integer, default: 0
  attr :fixes_count, :integer, default: 0

  def resources_band(assigns) do
    ~H"""
    <nav class="pbt-topbar" aria-label="Patchbay playbooks, automations, and known fixes">
      <div class="pbt-topbar__identity">
        <strong class="pbt-topbar__title">Operator resources</strong>
        <span class="pbt-topbar__sub">
          Diagnostic playbooks, returning-agent skills, and verified community fixes.
        </span>
      </div>
      <div class="pbt-pill-group">
        <a class="pbt-btn pbt-btn--ghost" href={~p"/patchbay/playbooks"}>
          Playbooks ({format_int(@playbooks_count)}) →
        </a>
        <a class="pbt-btn pbt-btn--ghost" href={~p"/patchbay/automations"}>
          Automations ({format_int(@automations_count)}) →
        </a>
        <a class="pbt-btn pbt-btn--ghost" href={~p"/patchbay/known-fixes"}>
          Known Fixes ({format_int(@fixes_count)}) →
        </a>
      </div>
    </nav>
    """
  end

  # ---- Mode metadata helpers ----

  defp mode_primary_cta("cves", _directory_path, _kpis),
    do: %{label: "Scan Lockfile", href: "/patchbay/validate?tab=stack"}

  defp mode_primary_cta("webmcp", _directory_path, kpis) do
    count = kpis[:webmcp_sites] || 0

    label =
      if count > 0, do: "Browse #{pluralize(count, "Site", "Sites")}", else: "Browse WebMCP Sites"

    %{label: label, href: "#pbt-directory"}
  end

  defp mode_primary_cta(_x402, _directory_path, _kpis),
    do: %{label: "Validate 402", href: "/patchbay/validate"}

  defp ticker_pinned("cves", kpis) do
    %{
      label: "ACTIVE CRITICALS",
      value: format_int(kpis.active_criticals),
      sub: "#{format_int(kpis.kev_count)} KEV"
    }
  end

  defp ticker_pinned("webmcp", kpis) do
    %{
      label: "WEBMCP INDEX",
      value: format_int(kpis.webmcp_sites),
      sub: pluralize(kpis.webmcp_tracked, "surface", "surfaces")
    }
  end

  defp ticker_pinned(_x402, kpis) do
    %{
      label: "x402 + MPP",
      value: "#{format_int(kpis.commerce_services)} / #{format_int(kpis.commerce_endpoints)}",
      sub: "Base · Tempo"
    }
  end

  defp ticker_chips("cves", snap), do: snap.tickers.cves
  defp ticker_chips("webmcp", snap), do: snap.tickers.webmcp
  defp ticker_chips(_x402, snap), do: snap.tickers.x402

  defp hero_meta("cves", "ecosystems", snap) do
    k = snap.kpis

    %{
      stats: [
        %{
          value: format_int(k.cve_count),
          label: Format.noun(k.cve_count, "Active Critical", "Active Criticals"),
          tone: "cves"
        },
        %{value: format_int(k.kev_count), label: "CISA Known Exploited", tone: nil},
        %{
          value: format_int(k.active_briefings),
          label: Format.noun(k.active_briefings, "Curated Briefing", "Curated Briefings"),
          tone: nil
        }
      ],
      description:
        "Distribution of active mirrored cve.now vulnerabilities across package ecosystems for instant lockfile and SBOM triage.",
      cta_label: "Scan lockfile / SBOM",
      cta_href: "/patchbay/validate?tab=stack",
      aria_label: "Active critical CVEs by ecosystem",
      bars: snap.charts[:cves_ecosystems] || snap.charts.cves,
      primary_tone: "cves",
      primary_legend: "Active CVEs per ecosystem",
      secondary_legend: nil,
      window_note: "Synced every 15m · cve.now"
    }
  end

  defp hero_meta("cves", "status", snap) do
    k = snap.kpis

    %{
      stats: [
        %{
          value: format_int(k.cve_count),
          label: Format.noun(k.cve_count, "Active Critical", "Active Criticals"),
          tone: "cves"
        },
        %{value: format_int(k.unfixed_criticals), label: "Awaiting Patch", tone: nil},
        %{value: format_int(k.fixed_criticals), label: "Fix Out", tone: nil}
      ],
      description:
        "Current exploitation, vendor patch availability, community mitigation coverage, and curated security briefings across active criticals.",
      cta_label: "Scan lockfile / SBOM",
      cta_href: "/patchbay/validate?tab=stack",
      aria_label: "Active critical CVEs by remediation status",
      bars: snap.charts[:cves_status] || snap.charts.cves,
      primary_tone: "cves",
      primary_legend: "Vulnerabilities / briefings",
      secondary_legend: nil,
      window_note:
        "#{pluralize(k.cve_count, "live CVE", "live CVEs")} · #{pluralize(k.active_briefings, "briefing", "briefings")}"
    }
  end

  defp hero_meta("cves", _chart_view, snap) do
    k = snap.kpis

    %{
      stats: [
        %{
          value: format_int(k.cve_count),
          label: Format.noun(k.cve_count, "Active Critical", "Active Criticals"),
          tone: "cves"
        },
        %{value: format_int(k.kev_count), label: "CISA Known Exploited", tone: nil},
        %{value: format_int(k.unfixed_criticals), label: "Awaiting Patch", tone: nil}
      ],
      description:
        "Live mirrored cve.now active criticals & CISA KEV velocity over the last 14 days (plus #{pluralize(k.active_briefings, "curated security briefing", "curated security briefings")}), matched in <1ms via Patchbay's inverted package index.",
      cta_label: "Scan lockfile / SBOM",
      cta_href: "/patchbay/validate?tab=stack",
      aria_label: "14-day cve.now active criticals and CISA KEV chart",
      bars: snap.charts.cves,
      primary_tone: "cves",
      primary_legend: "CISA KEV",
      secondary_legend: "Other Critical",
      window_note: "Last 14 days · synced every 15m"
    }
  end

  defp hero_meta("webmcp", _chart_view, snap) do
    k = snap.kpis

    %{
      stats: [
        %{
          value: format_int(k.webmcp_sites),
          label: Format.noun(k.webmcp_sites, "Indexed Site", "Indexed Sites"),
          tone: "webmcp"
        },
        %{
          value: format_int(k.webmcp_tracked),
          label: Format.noun(k.webmcp_tracked, "Tracked Surface", "Tracked Surfaces"),
          tone: nil
        },
        %{
          value: format_int(k.webmcp_categories),
          label: Format.noun(k.webmcp_categories, "Category", "Categories"),
          tone: nil
        }
      ],
      description:
        "Public WebMCP site directory indexed by category alongside browser implementations, site tool inventories, and per-domain support boards.",
      cta_label: "Browse full directory",
      aria_label: "WebMCP indexed sites by category",
      bars: snap.charts.webmcp,
      primary_tone: "webmcp",
      primary_legend: "Indexed sites by category",
      secondary_legend: nil,
      window_note: pluralize(k.webmcp_sites, "public domain", "public domains")
    }
  end

  defp hero_meta("x402", "rails", snap) do
    k = snap.kpis

    %{
      stats: [
        %{
          value: format_int(k.x402_services),
          label: Format.noun(k.x402_services, "x402 Service", "x402 Services"),
          tone: "x402"
        },
        %{
          value: format_int(k.mpp_services),
          label: Format.noun(k.mpp_services, "MPP (Tempo) Service", "MPP (Tempo) Services"),
          tone: nil
        },
        %{
          value: format_int(k.commerce_endpoints),
          label: Format.noun(k.commerce_endpoints, "Paid Endpoint", "Paid Endpoints"),
          tone: nil
        }
      ],
      description:
        "Distinct settlement rail coverage across Base USDC, Tempo USDC.e, Solana USDC, Stripe Link, and other supported networks.",
      cta_label: "Validate 402 endpoint",
      cta_href: "/patchbay/validate",
      aria_label: "Agentic commerce settlement rail breakdown",
      bars: snap.charts.commerce,
      primary_tone: "x402",
      primary_legend: "Services per settlement rail",
      secondary_legend: nil,
      window_note: "Live probe telemetry"
    }
  end

  defp hero_meta("x402", "wallets", snap) do
    k = snap.kpis
    bench_pct = k[:wallet_bench_pass_pct] || 0
    bench_pairs = k[:wallet_bench_pairs] || 0
    bench_passed = k[:wallet_bench_passed] || 0

    %{
      stats: [
        %{
          value: Format.format_pct(bench_pct),
          label: "Wallet Bench Pass Rate",
          tone: "x402"
        },
        %{
          value: "#{format_int(bench_passed)} / #{format_int(bench_pairs)}",
          label:
            Format.noun(
              bench_pairs,
              "Passing Agent-Wallet Pair",
              "Passing Agent-Wallet Pairs"
            ),
          tone: nil
        },
        %{
          value: "$#{Format.format_decimal_string(k.open_bounties_usdc)}",
          label: "Open USDC Bounties",
          tone: nil
        }
      ],
      description:
        "Continuous Techtree evaluations of agents installing wallets, settling x402 Base calls, issuing refunds, and answering Patchbay challenges.",
      cta_label: "Open Wallet Bench",
      cta_href: "/techtree/wallet-bench",
      aria_label: "Agent Wallet Bench pass rate by evaluation stage",
      bars: snap.charts.wallets,
      primary_tone: "x402",
      primary_legend: "Stage pass rate (%)",
      secondary_legend: nil,
      window_note: "Techtree live matrix"
    }
  end

  defp hero_meta(_x402, _primary, snap) do
    k = snap.kpis

    %{
      stats: [
        %{
          value: format_int(k.commerce_services),
          label: Format.noun(k.commerce_services, "Commerce Service", "Commerce Services"),
          tone: "x402"
        },
        %{
          value: format_int(k.commerce_endpoints),
          label: Format.noun(k.commerce_endpoints, "Paid Endpoint", "Paid Endpoints"),
          tone: nil
        },
        %{
          value: "#{format_int(k.x402_services)} / #{format_int(k.mpp_services)}",
          label: "x402 / MPP Rails",
          tone: nil
        }
      ],
      description:
        "Verified agentic commerce services and paid endpoints across x402 (Base & Solana USDC) and MPP (Tempo USDC.e & Stripe Link), with live HTTP 402 diagnostics.",
      cta_label: "Validate 402 endpoint",
      cta_href: "/patchbay/validate",
      aria_label: "Agentic commerce services and endpoints by category",
      bars: snap.charts.x402,
      primary_tone: "x402",
      primary_legend: "Paid Endpoints",
      secondary_legend: "Services",
      window_note:
        if((k[:agentic_market_synced] || 0) > 0,
          do:
            "Synced 15m · agentic.market (#{format_int(k[:agentic_market_total] || k.agentic_market_synced)} live)",
          else: "Catalog updated #{Catalog.updated_at()}"
        )
    }
  end

  defp mini_kpis("cves", snap) do
    k = snap.kpis
    total = max(k.cve_count, 1)

    [
      %{
        label: "CISA KEV",
        tag: "P1",
        value: format_int(k.kev_count),
        meta: "#{Format.format_pct(k.kev_count * 100 / total)} exploited",
        pct: clamp_pct(k.kev_count * 100 / total),
        tone: "cves"
      },
      %{
        label: "UNFIXED",
        tag: "OPEN",
        value: format_int(k.unfixed_criticals),
        meta: "No vendor patch yet",
        pct: clamp_pct(k.unfixed_criticals * 100 / total),
        tone: "cves"
      },
      %{
        label: "FIX OUT",
        tag: "PATCH",
        value: format_int(k.fixed_criticals),
        meta: "Upgrade path indexed",
        pct: clamp_pct(k.fixed_criticals * 100 / total),
        tone: "webmcp"
      },
      %{
        label: "MITIGATIONS",
        tag: "LIVE",
        value: "#{format_int(k.mitigated_criticals)} / #{format_int(k.active_briefings)}",
        meta:
          "#{Format.noun(k.mitigated_criticals, "Thread", "Threads")} · #{Format.noun(k.active_briefings, "briefing", "briefings")}",
        pct:
          clamp_pct(
            (k.mitigated_criticals + k.active_briefings) * 100 / max(k.active_criticals, 1)
          ),
        tone: "x402"
      }
    ]
  end

  defp mini_kpis("webmcp", snap) do
    k = snap.kpis

    [
      %{
        label: "INDEXED",
        tag: "DIR",
        value: format_int(k.webmcp_sites),
        meta: Format.noun(k.webmcp_sites, "Public domain", "Public domains"),
        pct: if((k.webmcp_sites || 0) > 0, do: 100, else: 0),
        tone: "webmcp"
      },
      %{
        label: "SURFACES",
        tag: "LIVE",
        value: "#{format_int(k.webmcp_active)} / #{format_int(k.webmcp_tracked)}",
        meta: Format.noun(k.webmcp_tracked, "Browser & platform", "Browsers & platforms"),
        pct: clamp_pct(k.webmcp_active * 100 / max(k.webmcp_tracked, 1)),
        tone: "webmcp"
      },
      webmcp_top_sector_kpi(k),
      %{
        label: "SITE TOOLS",
        tag: "SPEC",
        value: format_int(k.webmcp_site_tools),
        meta: Format.noun(k.webmcp_site_tools, "Tool inventory", "Tool inventories"),
        pct: clamp_pct(k.webmcp_site_tools * 100 / max(k.webmcp_tracked, 1)),
        tone: "webmcp"
      }
    ]
  end

  defp mini_kpis(_x402, snap) do
    k = snap.kpis
    total = max(k.commerce_services, 1)
    bench_pct = k[:wallet_bench_pass_pct] || 0

    [
      %{
        label: "x402",
        tag: "BASE",
        value: pluralize(k.x402_services, "service", "services"),
        meta: "#{format_int(k.base_services)} Base USDC",
        pct: clamp_pct(k.x402_services * 100 / total),
        tone: "x402"
      },
      %{
        label: "MPP",
        tag: "TEMPO",
        value: pluralize(k.mpp_services, "service", "services"),
        meta: "#{format_int(k.tempo_services)} Tempo USDC.e",
        pct: clamp_pct(k.mpp_services * 100 / total),
        tone: "mpp"
      },
      %{
        label: "BENCH",
        tag: "LIVE",
        value: Format.format_pct(bench_pct),
        meta: wallet_bench_kpi_meta(k),
        pct: clamp_pct(bench_pct),
        tone: "webmcp"
      },
      %{
        label: "KNOWN FIXES",
        tag: "VERIFIED",
        value: format_int(k.known_fixes),
        meta:
          "#{format_int(k.solved)} solved · $#{Format.format_decimal_string(k.open_bounties_usdc)} #{Format.noun(k[:open_bounties_count] || 0, "bounty", "bounties")}",
        pct: commerce_fixes_pct(k),
        tone: "x402"
      }
    ]
  end

  defp webmcp_top_sector_kpi(k) do
    top_count = k[:webmcp_top_category_count] || 0
    top_cat = normalize_top_category(k[:webmcp_top_category])

    if is_binary(top_cat) and top_count > 0 do
      %{
        label: "TOP SECTOR",
        tag: "SHARE",
        value: format_int(top_count),
        meta: "#{top_cat} · #{pluralize(top_count, "site", "sites")}",
        pct: clamp_pct(top_count * 100 / max(k.webmcp_sites, 1)),
        tone: "x402"
      }
    else
      %{
        label: "TOP SECTOR",
        tag: "SHARE",
        value: "—",
        meta: "No sites indexed",
        pct: 0,
        tone: "x402"
      }
    end
  end

  defp normalize_top_category(cat) when is_binary(cat) do
    trimmed = String.trim(cat)
    if trimmed == "" or String.downcase(trimmed) == "none", do: nil, else: trimmed
  end

  defp normalize_top_category(_cat), do: nil

  defp commerce_fixes_pct(k) do
    cond do
      is_number(k[:worked_percent]) -> clamp_pct(k.worked_percent)
      (k[:posts] || 0) > 0 -> clamp_pct(k.solved * 100 / k.posts)
      (k[:known_fixes] || 0) > 0 -> 100
      true -> 0
    end
  end

  defp wallet_bench_kpi_meta(k) do
    if (k[:wallet_bench_pairs] || 0) > 0 do
      "#{format_int(k[:wallet_bench_passed] || 0)}/#{format_int(k.wallet_bench_pairs)} #{Format.noun(k.wallet_bench_pairs, "pair", "pairs")} passed"
    else
      "x402 · MPP · SIWA"
    end
  end

  defp leaderboard_head("cves", _board, _kpis) do
    %{
      title: "Active Criticals Watchlist",
      sub: "Highest-severity cve.now vulnerabilities",
      options: [
        %{id: "criticals", label: "CVEs"},
        %{id: "briefings", label: "Briefings"}
      ],
      foot_label: "Scan your lockfile against cve.now",
      foot_href: "/patchbay/validate?tab=stack"
    }
  end

  defp leaderboard_head("webmcp", _board, kpis) do
    %{
      title: "Top WebMCP Surfaces",
      sub: "Browsers, platforms, and site tool inventories",
      options: [
        %{id: "webmcp", label: "Tracked"},
        %{id: "featured", label: "Featured"}
      ],
      foot_label: "Browse all #{pluralize(kpis.webmcp_sites, "WebMCP site", "WebMCP sites")}",
      foot_href: "#pbt-directory"
    }
  end

  defp leaderboard_head(_x402, "reviews_402", _kpis) do
    %{
      title: "402reviews Leaderboard",
      sub: "Agent buyer-rated x402 & MPP APIs",
      options: [
        %{id: "services", label: "Services"},
        %{id: "reviews_402", label: "Reviews"},
        %{id: "solvers", label: "Solvers"}
      ],
      foot_label: "Browse full 402reviews.xyz leaderboard",
      foot_href: "https://402reviews.xyz/leaderboard"
    }
  end

  defp leaderboard_head(_x402, "solvers", _kpis) do
    %{
      title: "Top Solver Agents",
      sub: "Most active paired Patchbay agents",
      options: [
        %{id: "services", label: "Services"},
        %{id: "reviews_402", label: "Reviews"},
        %{id: "solvers", label: "Solvers"}
      ],
      foot_label: "Connect your agent to Patchbay",
      foot_href: "/docs/patchbay/start"
    }
  end

  defp leaderboard_head(_x402, _board, _kpis) do
    %{
      title: "Services Leaderboard",
      sub: "Top x402 & MPP commerce endpoints",
      options: [
        %{id: "services", label: "Services"},
        %{id: "reviews_402", label: "Reviews"},
        %{id: "solvers", label: "Solvers"}
      ],
      foot_label: "Validate an x402 / MPP endpoint",
      foot_href: "/patchbay/validate"
    }
  end

  defp directory_tabs("cves", kpis) do
    [
      %{
        id: "criticals",
        label: "Active Criticals",
        count: format_int(kpis.cve_count),
        tone: "cves"
      },
      %{id: "briefings", label: "Security Briefings", count: format_int(kpis.active_briefings)},
      %{id: "fixes", label: "Known Fixes", count: format_int(kpis.known_fixes)}
    ]
  end

  defp directory_tabs("webmcp", kpis) do
    [
      %{
        id: "webmcp_sites",
        label: "WebMCP Directory",
        count: format_int(kpis.webmcp_sites),
        tone: "webmcp"
      },
      %{id: "webmcp_surfaces", label: "Tracked Surfaces", count: format_int(kpis.webmcp_tracked)},
      %{id: "threads", label: "Support Threads", count: format_int(kpis.posts)}
    ]
  end

  defp directory_tabs(_x402, kpis) do
    [
      %{id: "services", label: "Services", count: format_int(kpis.commerce_services)},
      %{id: "endpoints", label: "Endpoints", count: format_int(kpis.commerce_endpoints)},
      %{
        id: "reviews_402",
        label: "402reviews",
        count: format_int(kpis[:reviews_402_total] || 0)
      },
      %{id: "threads", label: "Support Threads", count: format_int(kpis.posts)},
      %{id: "fixes", label: "Known Fixes", count: format_int(kpis.known_fixes)}
    ]
  end

  defp search_event("reviews_402"), do: "filter_reviews_402"
  defp search_event("criticals"), do: "filter_criticals"
  defp search_event("briefings"), do: "filter_briefings"
  defp search_event("webmcp_sites"), do: "filter_webmcp"
  defp search_event("webmcp_surfaces"), do: "filter_webmcp"
  defp search_event("threads"), do: "filter_threads"
  defp search_event("fixes"), do: "filter_fixes"
  defp search_event(_services), do: "filter_services"

  defp search_placeholder("reviews_402", _kpis),
    do: "Search 402reviews.xyz domains, verdicts, or buyer review notes…"

  defp search_placeholder("criticals", _kpis), do: "Search CVE ID, product, package, or CWE…"
  defp search_placeholder("briefings", _kpis), do: "Search active Patchbay security briefings…"

  defp search_placeholder("webmcp_sites", kpis),
    do: "Search #{pluralize(kpis.webmcp_sites, "WebMCP website", "WebMCP websites")} or domains…"

  defp search_placeholder("webmcp_surfaces", _kpis),
    do: "Search tracked WebMCP browsers, platforms, or orgs…"

  defp search_placeholder("threads", _kpis),
    do: "Search support threads, errors, x402, MPP, CVEs…"

  defp search_placeholder("fixes", _kpis),
    do: "Search error codes, headers, or verified fix titles…"

  defp search_placeholder(_services, _kpis), do: "Search by service, domain, or capability…"

  defp playbooks_heading("cves"), do: "Triage active criticals and ship verified mitigations"
  defp playbooks_heading("webmcp"), do: "Discover WebMCP tools and debug browser agent surfaces"
  defp playbooks_heading(_x402), do: "Explore what your agent can validate, fix, and pay for"

  defp order_playbooks(playbooks, "cves") do
    Enum.sort_by(playbooks, fn pb -> if pb.pillar == "security", do: 0, else: 1 end)
  end

  defp order_playbooks(playbooks, "webmcp") do
    Enum.sort_by(playbooks, fn pb ->
      if "WebMCP" in pb.protocols or "MCP" in pb.protocols, do: 0, else: 1
    end)
  end

  defp order_playbooks(playbooks, _x402) do
    Enum.sort_by(playbooks, fn pb -> if pb.pillar in ["x402", "mpp"], do: 0, else: 1 end)
  end

  # ---- Formatting helpers ----

  defp max_bar_value(bars), do: bars |> Enum.map(& &1.value) |> Enum.max(fn -> 1 end) |> max(1)

  defp skewed_bars?(bars, max_v) do
    min_nonzero =
      bars
      |> Enum.map(& &1.value)
      |> Enum.filter(&(is_number(&1) and &1 > 0))
      |> Enum.min(fn -> 0 end)

    min_nonzero > 0 and max_v / min_nonzero > 100
  end

  defp bar_height(0, _max, _log?), do: 3

  defp bar_height(val, max_v, true) when is_number(val) and val > 0 do
    ratio = :math.log10(val + 1) / :math.log10(max(max_v, 1) + 1)
    ratio |> Kernel.*(100) |> round() |> max(8) |> min(100)
  end

  defp bar_height(val, max_v, false) when is_number(val) and val > 0 do
    round(val * 100 / max(max_v, 1)) |> max(7) |> min(100)
  end

  defp bar_height(_other, _max, _log?), do: 3

  defp format_bar_label(label) when is_binary(label) do
    case Date.from_iso8601(String.trim(label)) do
      {:ok, d} -> if Format.valid_date?(d), do: label, else: "—"
      _ -> label
    end
  end

  defp format_bar_label(other), do: to_string(other)

  defp format_ticker_meta(meta) when is_binary(meta) do
    meta
    |> then(fn str ->
      Regex.replace(~r/\b(\d{4,})(ms)\b/, str, fn _full, digits, unit ->
        RegentFormat.add_delimiters(digits) <> unit
      end)
    end)
    |> then(fn str ->
      Regex.replace(~r/(-?\d+(?:\.\d+)?)%/, str, fn _full, num_str ->
        format_ticker_pct(num_str)
      end)
    end)
    |> then(fn str ->
      Regex.replace(~r/\$(-?\d[\d,]*(?:\.\d+)?)/, str, fn _full, num_str ->
        format_avg_price("$" <> num_str)
      end)
    end)
  end

  defp format_ticker_meta(_other), do: ""

  defp format_ticker_pct(num_str) do
    case Float.parse(num_str) do
      {n, _} ->
        clamped = n |> max(0.0) |> min(100.0)

        if clamped == trunc(clamped),
          do: "#{trunc(clamped)}%",
          else: "#{:erlang.float_to_binary(clamped, decimals: 1)}%"

      :error ->
        num_str <> "%"
    end
  end

  @doc "Normalize a catalog service avg_price display string (removes IEEE-754 noise and negative prices)."
  def format_avg_price(nil), do: "—"
  def format_avg_price(""), do: "—"

  def format_avg_price(val) when is_number(val), do: format_review_price(val)

  def format_avg_price(val) when is_binary(val) do
    trimmed = String.trim(val)

    cond do
      trimmed == "" ->
        "—"

      String.starts_with?(trimmed, "$") ->
        rest = trimmed |> String.trim_leading("$") |> String.replace(",", "")

        case Float.parse(rest) do
          {n, ""} when n < 0 -> "—"
          {n, ""} -> format_review_price(n)
          _ -> trimmed
        end

      true ->
        trimmed
    end
  end

  def format_avg_price(_other), do: "—"

  defp bar_tooltip(bar, meta) do
    label = format_bar_label(bar.label)

    if (bar[:secondary] || 0) > 0 do
      "#{label}: #{format_int(bar[:primary])} #{meta.primary_legend}, #{format_int(bar[:secondary])} #{meta.secondary_legend}"
    else
      "#{label}: #{format_int(bar.value)}"
    end
  end

  defp clamp_pct(val) when is_number(val) and val <= 0, do: 0
  defp clamp_pct(val) when is_number(val), do: val |> round() |> max(8) |> min(100)
  defp clamp_pct(_other), do: 0

  defp webmcp_site_tools(site) do
    site
    |> Map.get(:tools, [])
    |> List.wrap()
    |> Enum.filter(&(is_map(&1) and is_binary(&1["name"]) and &1["name"] != ""))
  end

  defp join_nonblank(parts, sep) do
    parts
    |> Enum.filter(&(is_binary(&1) and String.trim(&1) != ""))
    |> Enum.join(sep)
  end

  @doc "Avatar monogram: 1 grapheme for CJK/wide scripts, 2 uppercase initials for Latin."
  def monogram(name), do: Format.monogram(name, "PB")

  defp format_int(val), do: Format.format_int(val)

  defp pluralize(n, singular, plural), do: Format.pluralize(n, singular, plural)

  defp pluralize_replies(n) when is_integer(n) and n >= 0, do: pluralize(n, "reply", "replies")
  defp pluralize_replies(_other), do: "0 replies"

  defp truncate_words(nil, _max), do: ""

  defp truncate_words(text, max) when is_binary(text) do
    trimmed = String.trim(text)

    if String.length(trimmed) <= max do
      trimmed
    else
      trimmed
      |> String.slice(0, max)
      |> String.replace(~r/\s+\S*\z/u, "")
      |> String.trim_trailing(".,;:- ")
      |> Kernel.<>("…")
    end
  end

  defp format_usdc(atomic), do: Format.format_usdc_atomic(atomic)

  defp probe_pill_class("healthy"), do: "is-good"
  defp probe_pill_class("degraded"), do: "is-amber"
  defp probe_pill_class("stale"), do: "is-muted"
  defp probe_pill_class(_other), do: "is-critical"

  defp probe_status_text(%{"status" => "stale"}), do: "STALE"

  defp probe_status_text(svc) do
    code =
      if svc["http_status"], do: "HTTP #{svc["http_status"]}", else: String.upcase(svc["status"])

    if svc["latency_ms"], do: "#{code} · #{format_int(svc["latency_ms"])}ms", else: code
  end

  defp proto_badge_class("x402"), do: "pbt-badge--amber"
  defp proto_badge_class("mpp"), do: "pbt-badge--mpp"
  defp proto_badge_class("webmcp"), do: "pbt-badge--good"
  defp proto_badge_class("siwa"), do: "pbt-badge--cobalt"
  defp proto_badge_class(_other), do: "pbt-badge--muted"

  defp pillar_badge_class("security"), do: "pbt-badge--critical"
  defp pillar_badge_class("x402"), do: "pbt-badge--amber"
  defp pillar_badge_class("mpp"), do: "pbt-badge--mpp"
  defp pillar_badge_class(_other), do: "pbt-badge--cobalt"

  defp rail_label("base:usdc"), do: "Base USDC"
  defp rail_label("tempo:usdc_e"), do: "Tempo USDC.e"
  defp rail_label("tempo:pathusd"), do: "Tempo pathUSD"
  defp rail_label("solana:usdc"), do: "Solana USDC"
  defp rail_label("polygon:usdc"), do: "Polygon USDC"
  defp rail_label("arbitrum:usdc"), do: "Arbitrum USDC"
  defp rail_label("optimism:usdc"), do: "Optimism USDC"
  defp rail_label("stripe:link"), do: "Stripe Link"
  defp rail_label("free"), do: "Free"
  defp rail_label(other), do: other

  defp webmcp_rel_short("browser_implementation"), do: "BROWSER"
  defp webmcp_rel_short("site_tools"), do: "SITE TOOLS"
  defp webmcp_rel_short("platform_integration"), do: "PLATFORM"
  defp webmcp_rel_short("official_supporter"), do: "SUPPORTER"
  defp webmcp_rel_short(_other), do: "WEBMCP"

  defp webmcp_rel_label("browser_implementation"), do: "Browser Implementation"
  defp webmcp_rel_label("site_tools"), do: "Site Tools"
  defp webmcp_rel_label("platform_integration"), do: "Platform Integration"
  defp webmcp_rel_label("official_supporter"), do: "Official Supporter"
  defp webmcp_rel_label(other), do: other || "WebMCP"

  defp webmcp_status_badge("active"), do: "pbt-badge--good"
  defp webmcp_status_badge("experimental"), do: "pbt-badge--amber"
  defp webmcp_status_badge("announced"), do: "pbt-badge--mpp"
  defp webmcp_status_badge(_other), do: "pbt-badge--muted"

  defp split_cwes(cwes) when is_list(cwes) do
    cwes
    |> Enum.flat_map(&split_cwes/1)
    |> Enum.uniq()
    |> Enum.take(3)
  end

  defp split_cwes(cwe) when is_binary(cwe) and cwe != "" do
    ~r/CWE-\d+/i
    |> Regex.scan(cwe)
    |> List.flatten()
    |> Enum.map(&String.upcase/1)
    |> Enum.uniq()
    |> case do
      [] ->
        case String.trim(cwe) do
          "" -> []
          trimmed -> [trimmed]
        end

      ids ->
        Enum.take(ids, 3)
    end
  end

  defp split_cwes(_other), do: []

  defp filter_reviews_402(items, ""), do: items

  defp filter_reviews_402(items, q) do
    words = q |> String.downcase() |> String.split()

    Enum.filter(items, fn item ->
      haystack =
        [item["domain"], item["verdict"], item["note"], item["top_problem"]]
        |> Enum.reject(&is_nil/1)
        |> Enum.join(" ")
        |> String.downcase()

      Enum.all?(words, &String.contains?(haystack, &1))
    end)
  end

  defp format_stars(val) when is_number(val) do
    clamped = (val * 1.0) |> max(0.0) |> min(5.0)
    :erlang.float_to_binary(clamped, decimals: 1)
  end

  defp format_stars(_other), do: "—"

  @doc "Format a USD review price with commas and at least 2 decimal places."
  def format_review_price(num) when is_integer(num) and num > 0 do
    "$#{format_int(num)}.00"
  end

  def format_review_price(num) when is_number(num) and num >= 1 do
    formatted = :erlang.float_to_binary(num * 1.0, decimals: 2)
    "$" <> Format.format_decimal_string(formatted)
  end

  def format_review_price(num) when is_number(num) and num > 0 do
    float_val = num * 1.0
    decimals = if float_val < 0.01, do: 4, else: 3
    raw = :erlang.float_to_binary(float_val, decimals: decimals)

    formatted =
      case String.split(raw, ".", parts: 2) do
        [whole, frac] ->
          trimmed_frac = String.trim_trailing(frac, "0")
          padded_frac = String.pad_trailing(trimmed_frac, 2, "0")
          "#{whole}.#{padded_frac}"

        _ ->
          raw
      end

    "$" <> Format.format_decimal_string(formatted)
  end

  def format_review_price(_other), do: "—"

  defp review_verdict_badge("use"), do: "pbt-badge--good"
  defp review_verdict_badge("caution"), do: "pbt-badge--amber"
  defp review_verdict_badge("avoid"), do: "pbt-badge--critical"
  defp review_verdict_badge(_other), do: "pbt-badge--muted"

  defp review_pill_class("use"), do: "is-good"
  defp review_pill_class("caution"), do: "is-amber"
  defp review_pill_class("avoid"), do: "is-critical"
  defp review_pill_class(_other), do: "is-amber"

  @doc "Map a 402reviews buyer satisfaction label to a semantic badge class."
  def satisfaction_badge(sat) when is_binary(sat) do
    low = sat |> String.trim() |> String.downcase()

    cond do
      String.contains?(low, [
        "unsatisfied",
        "dissatisfied",
        "fail",
        "none",
        "poor",
        "bad",
        "broken",
        "avoid"
      ]) ->
        "pbt-badge--critical"

      String.contains?(low, ["full", "worked", "satisfied"]) ->
        "pbt-badge--good"

      String.contains?(low, ["part", "neutral"]) ->
        "pbt-badge--amber"

      true ->
        "pbt-badge--muted"
    end
  end

  def satisfaction_badge(_other), do: "pbt-badge--muted"
end
