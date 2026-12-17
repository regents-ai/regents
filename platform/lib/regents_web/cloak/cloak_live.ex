defmodule RegentsWeb.Cloak.CloakLive do
  @moduledoc """
  The `/cloak` product page, with the words from `RegentsWeb.Cloak`: the app's
  icon, the heading and subtitle, Watch, releases/docs/source actions, then the
  four modes beside a drawn picture of the chat window, the Local Agent Box &
  Connected Apps showcase, agent reference notes, and the details/feedback
  section.

  `install/1` is `/cloak/install`: start the Mac download, then see how to
  install the app and open a chat. Advanced setup and release verification
  follow the installation steps.
  """
  use RegentsWeb, :html

  alias Phoenix.LiveView.JS
  alias RegentsWeb.Cloak
  alias RegentsWeb.Cloak.Journey, as: CloakJourney
  alias RegentsWeb.Components.{CloakBrandLogos, ValueCardCatalog, ValueCards}

  def page(assigns) do
    checksums = Map.get(assigns, :checksums) || Cloak.release_checksums()
    platform_releases = Map.get(assigns, :platform_releases)
    visitor_os = Map.get(assigns, :visitor_os, "mac")
    download_cta = Cloak.download_cta(visitor_os, checksums, platform_releases)
    download_ctas = Cloak.download_ctas(checksums, platform_releases)

    stage_areas = Cloak.stage_areas()
    first_stage_area = List.first(stage_areas)
    integrations_gallery = Cloak.integrations_gallery()
    integration_groups = Cloak.integration_groups()
    integration_tags = Cloak.integration_tags()
    integration_tags_by_id = Map.new(integration_tags, &{&1.id, &1})
    route_stories = Cloak.route_stories()
    story_groups = Cloak.story_groups()

    group_counts =
      Enum.reduce(integrations_gallery, %{"all" => length(integrations_gallery)}, fn item, acc ->
        Map.update(acc, item.group, 1, &(&1 + 1))
      end)

    story_group_counts =
      Enum.reduce(route_stories, %{"all" => length(route_stories)}, fn item, acc ->
        Map.update(acc, item.group, 1, &(&1 + 1))
      end)

    assigns =
      assign(assigns,
        ecosystem: Cloak.ecosystem(),
        integrations_gallery: integrations_gallery,
        integration_groups: integration_groups,
        integration_tags: integration_tags,
        integration_tags_by_id: integration_tags_by_id,
        integration_group_counts: group_counts,
        route_stories: route_stories,
        story_groups: story_groups,
        story_group_counts: story_group_counts,
        window: Cloak.window(),
        stage_areas: stage_areas,
        first_stage_area: first_stage_area,
        stage_tour_video: Cloak.stage_tour_video(),
        stage_tour_duration: Cloak.stage_tour_duration(),
        download_cta: download_cta,
        download_ctas_json: Jason.encode!(download_ctas),
        boundaries: Cloak.boundaries(),
        mode_cards: Cloak.mode_cards(),
        cost_rows: Cloak.cost_rows(),
        checksums: checksums,
        facts: download_cta.facts
      )

    ~H"""
    <section id="cloak-page" class="cloak" aria-labelledby="cloak-heading">
      <header class="cloak-hero cloak-hero--editorial">
        <div class="cloak-hero__headline">
          <picture class="cloak-hero__icon-wrap">
            <source srcset={~p"/images/cloak/icon.png"} media="(prefers-reduced-motion: reduce)" />
            <img
              class="cloak-hero__icon"
              src={~p"/images/cloak/icon-loop.gif"}
              width="60"
              height="60"
              alt=""
            />
          </picture>
          <h1 id="cloak-heading" tabindex="-1">
            <span :for={line <- Cloak.heading()} class="cloak-hero__line">{line}</span>
          </h1>
        </div>
        <p class="cloak-hero__subtitle"><.inline_parts parts={Cloak.hero_compact()} /></p>
        <div
          id="cloak-hero-actions"
          class="cloak-hero__actions"
          phx-hook="CloakOsDownload"
          data-os-initial={@download_cta.os}
          data-os-targets={@download_ctas_json}
        >
          <a
            id="cloak-download"
            class="cloak-button cloak-button--main"
            href={@download_cta.href}
            rel={if(@download_cta.external, do: "noopener noreferrer")}
            data-os-cta
          >
            <span
              class="cloak-os-icon"
              data-os-icon="apple"
              hidden={@download_cta.icon != "apple"}
            >
              <.apple_mark />
            </span>
            <span
              class="cloak-os-icon"
              data-os-icon="windows"
              hidden={@download_cta.icon != "windows"}
            >
              <.windows_mark />
            </span>
            <span
              class="cloak-os-icon"
              data-os-icon="linux"
              hidden={@download_cta.icon != "linux"}
            >
              <.linux_mark />
            </span>
            <span
              class="cloak-os-icon"
              data-os-icon="android"
              hidden={@download_cta.icon != "android"}
            >
              <.android_mark />
            </span>
            <span data-os-label>{@download_cta.label}</span>
          </a>
          <button
            id="cloak-watch"
            class="cloak-button"
            type="button"
            aria-haspopup="dialog"
            aria-controls="cloak-intro"
          >
            <svg
              viewBox="0 0 24 24"
              aria-hidden="true"
              focusable="false"
              fill="none"
              stroke="currentColor"
              stroke-width="2"
              stroke-linejoin="round"
            >
              <path d="M7 4.5v15l12-7.5z" />
            </svg>
            <span>{Cloak.watch_label()}</span>
            <span class="cloak-button__time">{Cloak.watch_time()}</span>
          </button>
        </div>
        <div class="cloak-hero__platform-bar">
          <div
            id="cloak-hero-platforms"
            class="cloak-hero__platforms"
            role="group"
            aria-label="Supported platforms"
          >
            <button
              type="button"
              class="cloak-hero__platform"
              data-os-badge="mac"
              data-active={to_string(@download_cta.os == "mac")}
              aria-pressed={to_string(@download_cta.os == "mac")}
              aria-label="macOS"
            >
              <.apple_mark />
            </button>
            <button
              type="button"
              class="cloak-hero__platform"
              data-os-badge="windows"
              data-active={to_string(@download_cta.os == "windows")}
              aria-pressed={to_string(@download_cta.os == "windows")}
              aria-label="Windows"
            >
              <.windows_mark />
            </button>
            <button
              type="button"
              class="cloak-hero__platform"
              data-os-badge="linux"
              data-active={to_string(@download_cta.os == "linux")}
              aria-pressed={to_string(@download_cta.os == "linux")}
              aria-label="Linux"
            >
              <.linux_mark />
            </button>
            <button
              type="button"
              class="cloak-hero__platform"
              data-os-badge="ios"
              data-active={to_string(@download_cta.os == "ios")}
              aria-pressed={to_string(@download_cta.os == "ios")}
              aria-label="iPhone"
            >
              <.iphone_mark />
            </button>
            <button
              type="button"
              class="cloak-hero__platform"
              data-os-badge="android"
              data-active={to_string(@download_cta.os == "android")}
              aria-pressed={to_string(@download_cta.os == "android")}
              aria-label="Android"
            >
              <.android_mark />
            </button>
          </div>
          <div class="cloak-hero__meta">
            <p id="cloak-hero-facts" class="cloak-hero__facts" aria-live="polite">{@facts}</p>
            <.link id="cloak-other-os" class="cloak-hero__alt-os" navigate={~p"/cloak/download"}>
              Other OS Versions
            </.link>
          </div>
        </div>
      </header>

      <%!-- 4-mode scroll journey (starts immediately above the fold) --%>
      <CloakJourney.story
        id="cloak-journey"
        title="Four modes — scroll to explore"
        on_cloak_page={true}
      />

      <%!-- All company & protocol integrations gallery (Local AI, Cloud AI, P2P Work, Private Money) --%>
      <section
        id="cloak-integrations"
        class="cloak-gallery"
        phx-hook="CloakIntegrations"
        aria-labelledby="cloak-integrations-heading"
      >
        <div class="cloak-gallery__head">
          <div class="cloak-gallery__title-row">
            <h2 id="cloak-integrations-heading">Integrations</h2>
            <span class="cloak-gallery__count" data-ig-count>
              {length(@integrations_gallery)}
            </span>
          </div>
          <p class="cloak-gallery__sub">
            Local models, OpenFace Swarm, 14 private cloud providers (+ Pearl &amp; Malibu Beta), P2P work &amp; science workbenches, and shielded payment rails in one app.
          </p>
        </div>

        <div class="cloak-gallery__controls">
          <div class="cloak-gallery__groups" role="group" aria-label="Filter integrations by mode">
            <button
              :for={{group, idx} <- Enum.with_index(@integration_groups)}
              id={"cloak-ig-group-#{group.id}"}
              type="button"
              class="cloak-gallery__group-btn"
              data-ig-group={group.id}
              data-active={if(idx == 0, do: "true", else: "false")}
              aria-pressed={to_string(idx == 0)}
            >
              <span>{group.label}</span>
              <span class="cloak-gallery__group-count">
                {Map.get(@integration_group_counts, group.id, 0)}
              </span>
            </button>
          </div>

          <div class="cloak-gallery__tags" role="group" aria-label="Filter integrations by property">
            <span class="cloak-gallery__filter-label">Filter by type</span>
            <button
              :for={tag <- @integration_tags}
              id={"cloak-ig-tag-#{tag.id}"}
              type="button"
              class="cloak-gallery__tag-btn"
              data-ig-tag={tag.id}
              data-active="false"
              aria-pressed="false"
              title={tag.summary}
            >
              <span class="cloak-gallery__tag-check" aria-hidden="true">
                <svg viewBox="0 0 12 12" fill="none" stroke="currentColor" stroke-width="1.8">
                  <path d="M2.5 6.2 4.8 8.5 9.5 3.5" stroke-linecap="round" stroke-linejoin="round" />
                </svg>
              </span>
              <span class={"cloak-gallery__pip cloak-gallery__pip--#{tag.id}"} aria-hidden="true"></span>
              <span>{tag.label}</span>
            </button>
            <button
              type="button"
              class="cloak-gallery__clear"
              data-ig-clear
              hidden
            >
              Clear
            </button>
          </div>
        </div>

        <div class="cloak-gallery__grid" data-ig-grid>
          <a
            :for={item <- @integrations_gallery}
            id={"cloak-ig-#{item.id}"}
            class="cloak-gallery__card"
            href={item.href}
            target={if(String.starts_with?(item.href, "http"), do: "_blank")}
            rel={if(String.starts_with?(item.href, "http"), do: "noopener noreferrer")}
            data-ig-card={item.id}
            data-ig-card-group={item.group}
            data-ig-card-tags={Enum.join(item.tags, ",")}
          >
            <div class="cloak-gallery__card-top">
              <span
                class={[
                  "cloak-gallery__icon",
                  Map.get(item, :wide_icon) && "cloak-gallery__icon--wide"
                ]}
                data-logo-surface={CloakBrandLogos.surface_for(item.icon)}
                data-logo-pair={item.icon == "bio-molecule" && "true"}
                data-brand-mark={item.icon}
                aria-hidden="true"
              >
                <.integration_mark id={item.icon} />
              </span>
              <span :if={item.tags != []} class="cloak-gallery__pips">
                <span
                  :for={tag_id <- item.tags}
                  class={"cloak-gallery__pip cloak-gallery__pip--#{tag_id}"}
                  data-ig-pip={tag_id}
                  data-dim="false"
                  title={
                    case Map.get(@integration_tags_by_id, tag_id) do
                      %{label: lbl, summary: sum} -> "#{lbl}: #{sum}"
                      _ -> tag_id
                    end
                  }
                ></span>
              </span>
            </div>
            <div class="cloak-gallery__card-body">
              <strong class="cloak-gallery__card-name">{item.name}</strong>
              <span class="cloak-gallery__card-sub">{item.subtitle}</span>
            </div>
            <div class="cloak-gallery__card-foot">
              <span class="cloak-gallery__card-group">{item.group_label}</span>
              <span class="cloak-gallery__card-ext" aria-hidden="true">
                <svg viewBox="0 0 12 12" fill="none" stroke="currentColor" stroke-width="1.6">
                  <path
                    d="M3.25 8.75 8.75 3.25M4.25 3.25h4.5v4.5"
                    stroke-linecap="round"
                    stroke-linejoin="round"
                  />
                </svg>
              </span>
            </div>
          </a>
        </div>

        <div class="cloak-gallery__empty" data-ig-empty hidden>
          <p>No integrations match all selected filters.</p>
          <button type="button" class="cloak-gallery__reset" data-ig-reset>Show all</button>
        </div>
      </section>

      <%!-- Real-app showcase: Local + Cloud + Work looping video & interactive chapter switcher --%>
      <section class="cloak-stage" aria-label="Regents Cloak desktop app tour">
        <div
          id="cloak-app-stage"
          class="cloak-stage__panel"
          phx-hook="CloakStage"
          data-duration={@stage_tour_duration}
        >
          <div class="cloak-showcase__bar">
            <div class="cloak-showcase__tabs" role="tablist" aria-label="Cloak workspace areas">
              <button
                :for={{area, idx} <- Enum.with_index(@stage_areas)}
                id={"cloak-stage-tab-#{area.id}"}
                type="button"
                role="tab"
                class="cloak-showcase__tab"
                aria-selected={to_string(idx == 0)}
                tabindex={if(idx == 0, do: "0", else: "-1")}
                data-stage-tab={area.id}
                data-start={area.start}
                data-finish={area.finish}
                data-still={area.still}
                data-alt={area.alt}
                data-active={if(idx == 0, do: "true", else: "false")}
              >
                <span class="cloak-showcase__tab-icon" aria-hidden="true">
                  <.stage_area_icon id={area.id} />
                </span>
                <span class="cloak-showcase__tab-label">{area.label}</span>
                <span class="cloak-showcase__tab-bar" aria-hidden="true"></span>
              </button>
            </div>

            <div class="cloak-showcase__meta">
              <span class="cloak-showcase__badge">
                <span class="cloak-showcase__dot" aria-hidden="true"></span>
                <span>Cloak {@checksums.tag}</span>
                <code>127.0.0.1:8742</code>
              </span>
              <button
                id="cloak-stage-toggle"
                type="button"
                class="cloak-showcase__toggle"
                data-stage-toggle
                aria-label="Pause app tour"
                aria-pressed="false"
              >
                <svg
                  data-icon-pause
                  viewBox="0 0 16 16"
                  fill="currentColor"
                  aria-hidden="true"
                >
                  <rect x="3.5" y="2.5" width="3.2" height="11" rx="0.9" />
                  <rect x="9.3" y="2.5" width="3.2" height="11" rx="0.9" />
                </svg>
                <svg
                  data-icon-play
                  viewBox="0 0 16 16"
                  fill="currentColor"
                  aria-hidden="true"
                  hidden
                >
                  <path d="M4.2 2.8a.75.75 0 0 1 1.13-.65l8.1 4.7a.75.75 0 0 1 0 1.3l-8.1 4.7A.75.75 0 0 1 4.2 12.2V2.8Z" />
                </svg>
                <span data-toggle-label>Pause</span>
              </button>
            </div>
          </div>

          <div class="cloak-showcase__viewport" data-stage-viewport>
            <video
              id="cloak-stage-video"
              class="cloak-showcase__video"
              data-stage-video
              src={@stage_tour_video}
              poster={@first_stage_area && @first_stage_area.still}
              width="1600"
              height="1000"
              muted
              loop
              playsinline
              preload="metadata"
              aria-label="Tour of Regents Cloak showing the Local, Cloud, and Work workspaces"
            ></video>
            <img
              id="cloak-stage-still"
              class="cloak-showcase__still"
              data-stage-still
              src={@first_stage_area && @first_stage_area.still}
              alt={@first_stage_area && @first_stage_area.alt}
              width="1600"
              height="1000"
              decoding="async"
              hidden
            />
          </div>

          <div class="cloak-showcase__areas">
            <button
              :for={{area, idx} <- Enum.with_index(@stage_areas)}
              id={"cloak-stage-card-#{area.id}"}
              type="button"
              class="cloak-showcase__card"
              data-stage-card={area.id}
              data-start={area.start}
              data-active={if(idx == 0, do: "true", else: "false")}
            >
              <span class="cloak-showcase__card-head">
                <span class="cloak-showcase__card-num" aria-hidden="true">{area.n}</span>
                <span class="cloak-showcase__card-area">{area.label}</span>
                <span class="cloak-showcase__card-title">{area.title}</span>
              </span>
              <span class="cloak-showcase__card-body">{area.summary}</span>
            </button>
          </div>
        </div>
        <nav class="cloak-hero__links cloak-stage__links" aria-label="Cloak resources">
          <.link navigate={~p"/cloak/download"}>macOS, Windows &amp; Linux</.link>
          <.link navigate={~p"/mobile"}>Mobile Companion</.link>
          <.link navigate={~p"/cloak/install"}>Install &amp; checksums</.link>
          <.link navigate={~p"/cloak/benchmarks"}>Benchmarks</.link>
          <.link navigate={~p"/cloak/vs"}>Compare</.link>
          <.link navigate={~p"/cloak/guides"}>Guides</.link>
          <a href={Cloak.docs_path()}>Docs</a>
          <a href={Cloak.claude_code_docs_path()}>Coding agents</a>
          <a href={Cloak.trust_boundaries_path()}>Trust boundaries</a>
          <a id="cloak-forum-link" href={~p"/patchbay/cloak"}>{Cloak.forum_label()}</a>
          <a href={Cloak.releases_url()} target="_blank" rel="noopener noreferrer">Releases</a>
          <a href={Cloak.source_url()} target="_blank" rel="noopener noreferrer">GitHub</a>
        </nav>
      </section>

      <%!-- Top #1 human + agent product stories across every Cloak route --%>
      <section
        id="cloak-route-stories"
        class="cloak-section cloak-stories"
        phx-hook="CloakIntegrations"
        data-cloak-filter-root
        aria-labelledby="cloak-stories-heading"
      >
        <div class="cloak-section__head cloak-stories__head">
          <div class="cloak-gallery__title-row">
            <h2 id="cloak-stories-heading">Real workflows across every Cloak route</h2>
            <span class="cloak-gallery__count" data-ig-count>
              {length(@route_stories)}
            </span>
          </div>
          <p>
            One private desktop home where your local models, connected coding agents, and working
            funds obey the same switch. Every card labels what is live today and what stays
            preview-only or dev-gated.
          </p>
        </div>

        <div class="cloak-gallery__controls cloak-stories__controls">
          <div
            class="cloak-gallery__groups"
            role="group"
            aria-label="Filter product stories by Cloak area"
          >
            <button
              :for={{group, idx} <- Enum.with_index(@story_groups)}
              id={"cloak-story-group-#{group.id}"}
              type="button"
              class="cloak-gallery__group-btn"
              data-ig-group={group.id}
              data-active={if(idx == 0, do: "true", else: "false")}
              aria-pressed={to_string(idx == 0)}
            >
              <span>{group.label}</span>
              <span class="cloak-gallery__group-count">
                {Map.get(@story_group_counts, group.id, 0)}
              </span>
            </button>
          </div>
        </div>

        <div class="cloak-stories__grid" data-ig-grid>
          <article
            :for={story <- @route_stories}
            id={"cloak-story-#{story.id}"}
            class="cloak-card cloak-stories__card"
            data-ig-card={story.id}
            data-ig-card-group={story.group}
            data-ig-card-tags=""
          >
            <div class="cloak-stories__card-meta">
              <span class="cloak-stories__route">{story.route}</span>
              <span class={"cloak-stories__status cloak-stories__status--#{story.status_tone}"}>
                {story.status}
              </span>
            </div>
            <h3 class="cloak-stories__title">{story.title}</h3>
            <p class="cloak-stories__body">{story.body}</p>
            <div class="cloak-stories__foot">
              <a class="cloak-text-link cloak-stories__link" href={story.href}>
                <span>{story.cta}</span>
                <span aria-hidden="true">→</span>
              </a>
            </div>
          </article>
        </div>
      </section>

      <%!-- Four pillars --%>
      <section id="modes" class="cloak-section" aria-labelledby="cloak-modes-heading">
        <div class="cloak-section__head">
          <h2 id="cloak-modes-heading">Four pillars, one desktop app</h2>
          <p>
            Free and open source across macOS, Windows, and Linux — paired with
            <.link navigate={~p"/mobile"}>Regents Mobile (iOS &amp; Android)</.link>
            for Face ID approvals,
            Base USDC, and pocket control. Inspired by Vitalik's <a
              href="https://x.com/VitalikButerin/status/2111046730959433793"
              target="_blank"
              rel="noopener noreferrer"
            >'paranoid mode'</a>.
          </p>
        </div>

        <div class="cloak-mode-grid">
          <article :for={card <- @mode_cards} class="cloak-card cloak-mode-card" data-mode={card.id}>
            <span class="cloak-mode-card__ram">{card.ram}</span>
            <h3>{card.name}</h3>
            <p>{card.body}</p>
            <p :if={card.credit} class="cloak-mode-card__credit">
              <.inline_parts parts={card.credit} />
            </p>
          </article>
        </div>

        <div class="cloak-links-row">
          <a class="cloak-text-link" href={Cloak.docs_path()}>
            Compare all 4 pillars in Docs →
          </a>
          <a class="cloak-text-link" href={Cloak.claude_code_docs_path()}>
            Claude Code &amp; coding agents guide →
          </a>
          <.link class="cloak-text-link" navigate={~p"/mobile"}>
            Regents Mobile companion →
          </.link>
          <a class="cloak-text-link" href={Cloak.trust_boundaries_path()}>
            Trust boundaries →
          </a>
        </div>
      </section>

      <%!-- Chat + API comparison with connected ecosystem bar --%>
      <section class="cloak-section" aria-labelledby="cloak-dual-heading">
        <div class="cloak-section__head">
          <h2 id="cloak-dual-heading">Chat locally, or cloak your cloud</h2>
          <p>
            Chat offline on Apple silicon. When you need cloud models, Cloak shields secrets,
            rewrites your style locally, and routes over Tor or hardware TEEs.
          </p>
        </div>

        <div class="cloak-dual">
          <article class="cloak-card">
            <span class="cloak-eyebrow">For you</span>
            <h3 class="cloak-card__title">
              Chat <span class="cloak-card__muted">— Local AI &amp; Private Cloud</span>
            </h3>
            <div class="cloak-mini-chat" aria-label="Example Original to Sent local prompt rewrite">
              <div class="cloak-mini-chat__state">
                <b>{@window.mode}</b>
                <span>{@window.mode_note}</span>
              </div>
              <div class="cloak-mini-chat__mine">
                <span class="cloak-mini-chat__tag">{@window.original_label}</span>
                <p>{@window.original}</p>
              </div>
              <div class="cloak-mini-chat__sent">
                <span class="cloak-mini-chat__tag">{@window.sent_label}</span>
                <p>{@window.sent}</p>
              </div>
              <p class="cloak-mini-chat__reply">{@window.answered}</p>
            </div>
            <p class="cloak-card__foot">
              Threads lock to their mode on turn 1. Identifiers like <code>PR #418</code> stay intact.
            </p>
          </article>

          <article class="cloak-card">
            <span class="cloak-eyebrow">For your apps &amp; agents</span>
            <h3 class="cloak-card__title">
              Cloak Incognito
              <span class="cloak-card__muted">— Anthropic &amp; OpenAI API + Pi VM</span>
            </h3>
            <div class="cloak-app-rows">
              <div class="cloak-app-row">
                <span class="cloak-app-row__left">Built-in Pi agent</span>
                <span class="cloak-app-row__right">NIC-less Linux VM</span>
              </div>
              <div class="cloak-app-row">
                <span class="cloak-app-row__left">Coding agents &amp; editors</span>
                <span class="cloak-app-row__right">Claude Code, Codex, Grok Build, OpenCode + any SDK</span>
              </div>
              <div class="cloak-app-row">
                <span class="cloak-app-row__left">Private Data Mask</span>
                <span class="cloak-app-row__right">Rewrite + Rehydration + opt-in Neural PII protection</span>
              </div>
              <div class="cloak-app-row">
                <span class="cloak-app-row__left">Spend Guardrails &amp; 5 rails</span>
                <span class="cloak-app-row__right">$0 Local → zkAPI Anon</span>
              </div>
            </div>
            <p class="cloak-card__foot">
              Point Claude Code, OpenCode, Goose, Grok Build, or any Anthropic/OpenAI SDK at
              <code>127.0.0.1:8742</code>
            </p>
          </article>
        </div>

        <div class="cloak-shared-bar" aria-label={Cloak.ecosystem_heading()}>
          <div class="cloak-shared-bar__lead">
            <strong>One desktop app</strong>
            <span>— offline local AI, private cloud, private money, and Darkbloom &amp; Antseed earn</span>
          </div>
          <ul class="cloak-shared-bar__partners">
            <li :for={group <- @ecosystem} class="cloak-partner-chip">
              <%= for {partner, idx} <- Enum.with_index(group.partners) do %>
                <span :if={idx > 0} class="cloak-partner-chip__plus" aria-hidden="true">+</span>
                <a
                  class="cloak-partner-chip__link"
                  href={partner.href}
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  <.partner_mark id={partner.id} />
                  <span class={if Map.get(partner, :wordmark), do: "cloak-sr-only"}>{partner.name}</span>
                </a>
              <% end %>
            </li>
          </ul>
        </div>
      </section>

      <%!-- Zero-config privacy boundaries & verified startup checklist --%>
      <section class="cloak-section cloak-split" aria-labelledby="cloak-boundaries-heading">
        <div class="cloak-split__copy">
          <h2 id="cloak-boundaries-heading">Boundaries you control</h2>
          <p>
            Choose what Cloak can connect to: <code>Local only</code>, <code>Anon only</code>
            (Tor-only), or <code>All modes</code>
            — plus <code>Strict Offline Session</code>
            enforced
            synchronously via <code>PolicyEpoch</code>. Every Start checks your binaries, Tor circuit,
            local rewriter, and isolated Linux VM before sending a byte.
          </p>
          <figure class="cloak-startup-shot">
            <img
              src={~p"/images/cloak/cloak-startup.png"}
              width="774"
              height="336"
              alt="Cloak 5-step verified startup checklist: checking Mac hardware and verified binaries, connecting to Tor, loading the local prompt rewriter, booting the isolated Linux VM, and verifying isolation"
              loading="lazy"
            />
            <figcaption>
              Every Start verifies hardware, Tor routing, local prompt rewriting, and Linux VM isolation.
            </figcaption>
          </figure>
        </div>

        <div class="cloak-card cloak-card--tight">
          <div class="cloak-spec-head">
            <span class="cloak-spec-head__name">
              Cloak Sandbox <span class="cloak-mini-tag">arm64</span>
            </span>
            <span class="cloak-spec-head__ok">
              <svg
                viewBox="0 0 16 16"
                fill="none"
                stroke="currentColor"
                stroke-width="2"
                aria-hidden="true"
              >
                <path d="M3.5 8.5 6.5 11.5 12.5 4.5" stroke-linecap="round" stroke-linejoin="round" />
              </svg>
              Verified on every start
            </span>
          </div>
          <ul class="cloak-spec-list">
            <li :for={row <- @boundaries} class="cloak-spec-row">
              <span class="cloak-spec-row__icon" aria-hidden="true">
                <.boundary_icon kind={row.icon} />
              </span>
              <div class="cloak-spec-row__text">
                <strong>{row.title}</strong>
                <span>{row.detail}</span>
              </div>
              <span class="cloak-auto-pill">{row.status}</span>
            </li>
          </ul>
        </div>
      </section>

      <section class="cloak-section" aria-labelledby="cloak-privacy-rails-heading">
        <div class="cloak-section__head">
          <h2 id="cloak-privacy-rails-heading">Four privacy rails under the hood</h2>
          <p>
            Every outbound request can be rewritten locally, routed on its own Tor circuit, blended
            with cover traffic, and confined inside a network-isolated agent sandbox.
          </p>
        </div>
        <ValueCards.value_cards
          id="cloak-privacy-cards"
          label="Cloak privacy rails"
          layout="four"
          cards={
            ValueCardCatalog.cards([
              :ck_rewriting,
              :ck_tor_circuits,
              :ck_cover_traffic,
              :ck_sandbox
            ])
          }
        />
      </section>

      <%!-- Built for Apple silicon (3-card bento) --%>
      <section class="cloak-section" aria-labelledby="cloak-silicon-heading">
        <div class="cloak-section__head">
          <h2 id="cloak-silicon-heading">Local, offline models on Apple silicon</h2>
          <p>
            Your MacBook can run Inkling 2 Mini and it
            <a
              class="cloak-text-link"
              href="https://benchlm.ai/compare/gpt-5-vs-inkling-2-mini"
              target="_blank"
              rel="noopener noreferrer"
            >is better</a>
            than GPT-5 — running natively on Apple MLX with strict on-disk encryption and automatic
            memory release when you stop chatting.
          </p>
        </div>

        <div class="cloak-bento">
          <article class="cloak-card cloak-bento__card">
            <h3>~74 tok/s local MLX &amp; Benchmarks</h3>
            <p>
              Sandboxed pure-Swift Apple MLX (RAM-only paged KV cache, Fast/Balanced/Deep effort,
              MLX LoRA, hardened Ollama/HF caches), Metal llama.cpp, OpenFace / Model Swarm +
              Pirate Face, or loopback-only (<code>127.0.0.1</code>) auto-discovery for LM Studio,
              Ollama, <code>mlx-serve</code>, Splash, and TensorFold — with signed <.link
                navigate={~p"/cloak/benchmarks"}
                class="cloak-text-link"
              >Cloak Benchmarks</.link>.
            </p>
            <div class="cloak-sizes">
              <div class="cloak-sizes__row">
                <div>
                  <strong>Inkling 2 Mini</strong>
                  <span>Apple MLX, ~5.6 GB RAM</span>
                </div>
                <code>10.21 GB</code>
              </div>
              <div class="cloak-sizes__row">
                <div>
                  <strong>Qwen 3.5 9B</strong>
                  <span>Prompt rewriter</span>
                </div>
                <code>5.69 GB</code>
              </div>
            </div>
          </article>

          <article class="cloak-card cloak-bento__card">
            <h3>Strict thread &amp; project isolation</h3>
            <p>
              Saved Project Profiles, offline Local Access files, OCR, and on-device Local Voice
              (<code>SpeechAnalyzer</code>) stay in Local Mode — cloud modes have no path to them.
            </p>
            <div class="cloak-tree" aria-hidden="true">
              <div class="cloak-tree__top">
                <span>Local AI</span>
                <span>Private Cloud</span>
                <span>Serving</span>
              </div>
              <div class="cloak-tree__lines">
                <span></span>
                <span></span>
                <span></span>
              </div>
              <div class="cloak-tree__box">
                <strong>Encrypted store</strong>
                <span>ChaCha20-Poly1305, 0700 on this Mac</span>
              </div>
            </div>
          </article>

          <article class="cloak-card cloak-bento__card">
            <h3>Slim bundle &amp; APFS clonefile</h3>
            <p>
              The local rewriter unloads automatically after 15 minutes idle. In 0.11.0 Beta, stripped
              binaries + thin LTO and decoupled 588 KB <code>CloakWidgets</code> cut 165+ MB from the
              bundle, while APFS <code>clonefile</code> initrd boot saves 270–570 MiB of VM boot RAM.
            </p>
            <div class="cloak-chart" aria-hidden="true">
              <svg viewBox="0 0 280 96" fill="none">
                <rect x="26" y="14" width="90" height="72" class="cloak-chart__fill-a" />
                <rect x="116" y="14" width="84" height="72" class="cloak-chart__fill-b" />
                <path
                  d="M0 86 H26 V14 H200 V86 H280"
                  class="cloak-chart__stroke"
                  stroke-width="1.5"
                />
                <text x="71" y="54" text-anchor="middle" class="cloak-chart__label">In use</text>
                <text x="158" y="54" text-anchor="middle" class="cloak-chart__label">
                  15 min idle
                </text>
                <text x="240" y="77" text-anchor="middle" class="cloak-chart__muted">Unloaded</text>
              </svg>
            </div>
          </article>
        </div>
      </section>

      <%!-- Plain-text Cost & payment methods breakdown --%>
      <section id="pricing" class="cloak-section" aria-labelledby="cloak-pricing-heading">
        <div class="cloak-card cloak-pricing-card">
          <div class="cloak-verify__head">
            <h2 id="cloak-pricing-heading">Cost &amp; payment methods</h2>
            <p>
              Cloak is free and open source (MIT) for offline Local AI. Optional Private Cloud rails
              pay providers directly with zero markup.
            </p>
          </div>
          <div class="cloak-cost-table-wrap">
            <table class="cloak-cost-table">
              <thead>
                <tr>
                  <th scope="col">Rail / Feature</th>
                  <th scope="col">Cost</th>
                  <th scope="col">Payment method</th>
                </tr>
              </thead>
              <tbody>
                <tr :for={row <- @cost_rows}>
                  <th scope="row">{row.item}</th>
                  <td>{row.cost}</td>
                  <td>{row.method}</td>
                </tr>
              </tbody>
            </table>
          </div>
        </div>
      </section>

      <%!-- Honest Comparisons Strip --%>
      <section class="cloak-compare-strip" aria-labelledby="cloak-compare-heading">
        <div class="cloak-compare-strip__head">
          <h2 id="cloak-compare-heading">How Cloak compares</h2>
          <.link navigate={~p"/cloak/vs"} class="cloak-compare-strip__all">
            All 9 comparisons →
          </.link>
        </div>
        <div class="cloak-compare-strip__grid">
          <.link navigate={~p"/cloak/vs/llama-app"} class="cloak-compare-strip__card">
            <strong>Cloak vs. Llama.app</strong>
            <span>1 MB local launcher vs. MLX, private cloud, firewall, and wallets.</span>
          </.link>
          <.link navigate={~p"/cloak/vs/unsloth"} class="cloak-compare-strip__card">
            <strong>Cloak vs. Unsloth</strong>
            <span>Local training studio vs. daily privacy and agent runtime (pair both).</span>
          </.link>
          <.link navigate={~p"/cloak/vs/official-websites"} class="cloak-compare-strip__card">
            <strong>Cloak vs. Official AI Websites</strong>
            <span>Logged-in browser tabs vs. offline models and accountless private cloud.</span>
          </.link>
          <.link navigate={~p"/cloak/vs/railoxide-wallet"} class="cloak-compare-strip__card">
            <strong>Cloak vs. RailOxide Wallet</strong>
            <span>RAILGUN-only hardware wallet vs. private money wired to AI and work.</span>
          </.link>
        </div>
      </section>

      <%!-- Closing CTA --%>
      <section class="cloak-closing" aria-labelledby="cloak-closing-heading">
        <h2 id="cloak-closing-heading">Private AI starts here</h2>
        <p class="cloak-closing__sub">
          Free, open source (MIT), signed and notarized, with zero telemetry.
        </p>
        <div class="cloak-closing__actions">
          <.link class="cloak-cta" navigate={~p"/cloak/download/mac"}>
            <.apple_mark />
            <span>Download for Mac</span>
          </.link>
        </div>

        <div class="cloak-closing__pill-row">
          <span class="cloak-closing__or">or install via Homebrew</span>
          <span class="cloak-cmd-pill">
            <code id="cloak-closing-brew-code"><span class="cloak-tok-cmd">brew</span>{" install --cask regents-ai/tap/regents-cloak"}</code>
            <button
              id="cloak-copy-brew"
              type="button"
              class="cloak-copy-icon"
              phx-hook="CopyCommand"
              data-copy={Cloak.brew_command()}
              data-copy-target="cloak-closing-brew-code"
              aria-label="Copy Homebrew install command"
            >
              Copy
            </button>
          </span>
        </div>

        <p class="cloak-closing__note">
          {Cloak.caution()}
          <.link navigate={~p"/cloak/install"}>Install &amp; checksums</.link>, <.link navigate={
            ~p"/cloak/vs"
          }>Compare</.link>, <a href={Cloak.docs_path()}>Docs</a>, <a href={
            Cloak.trust_boundaries_path()
          }>Trust boundaries</a>, <a href="/docs/cloak/wallets">Wallet security</a>, <a href="/docs/iphone">iPhone beta</a>, <a
            href={Cloak.feedback().href}
            target="_blank"
            rel="noopener noreferrer"
          >Cloak Forum</a>, <a
            href={Cloak.feedback().github_href}
            target="_blank"
            rel="noopener noreferrer"
          >GitHub</a>,
          <a href={Cloak.feedback().social_href} target="_blank" rel="noopener noreferrer">@regents_sh</a>
        </p>
      </section>

      <dialog
        id="cloak-intro"
        class="cloak-intro"
        aria-label="Intro"
        data-motion="css"
        phx-hook=".IntroFilm"
        data-trigger="cloak-watch"
      >
        <form method="dialog" class="cloak-intro__bar">
          <button class="cloak-intro__close" type="submit">Close</button>
        </form>
        <video
          src={~p"/images/cloak/intro.mp4"}
          poster={~p"/images/cloak/intro-poster.jpg"}
          controls
          playsinline
          preload="none"
        ></video>
      </dialog>
      <script :type={Phoenix.LiveView.ColocatedHook} name=".IntroFilm">
        // Watch opens the film's dialog and plays it. Escape, Close or a press
        // outside the film closes it; the film then stops and goes back to the
        // start, and the browser returns focus to Watch.
        export default {
          mounted() {
            this.js().ignoreAttributes(this.el, ["open"])
            this.film = this.el.querySelector("video")
            this.trigger = document.getElementById(this.el.dataset.trigger)
            this.open = () => {
              this.el.showModal()
              this.film.play().catch(() => {})
            }
            this.trigger.addEventListener("click", this.open)
            this.el.addEventListener("click", (event) => {
              if (event.target === this.el) this.el.close()
            })
            this.el.addEventListener("close", () => {
              this.film.pause()
              this.film.currentTime = 0
            })
          },
          destroyed() {
            this.trigger.removeEventListener("click", this.open)
          }
        }
      </script>
    </section>
    """
  end

  defp inline_parts(assigns) do
    ~H"""
    <span phx-no-format><%= for part <- @parts do %><%= case part do %><% {:text, text} -> %>{text}<% {:link, label, href} -> %><a href={href} target="_blank" rel="noopener noreferrer">{label}</a><% end %><% end %></span>
    """
  end

  # Verified ISO/IEC 18004 QR path (29x29 modules + 4-module quiet zone) for https://regents.sh/docs/iphone.
  # Pre-encoded QR (Version 3-M, 37x37 with 4-module quiet zone) for
  # https://testflight.apple.com/join/3m3VVGjF (verified round-trip via CoreImage CIDetector).
  @ios_beta_qr_path "M4,4h1v1h-1zM5,4h1v1h-1zM6,4h1v1h-1zM7,4h1v1h-1zM8,4h1v1h-1zM9,4h1v1h-1zM10,4h1v1h-1zM12,4h1v1h-1zM14,4h1v1h-1zM15,4h1v1h-1zM16,4h1v1h-1zM18,4h1v1h-1zM19,4h1v1h-1zM22,4h1v1h-1zM23,4h1v1h-1zM24,4h1v1h-1zM25,4h1v1h-1zM26,4h1v1h-1zM29,4h1v1h-1zM31,4h1v1h-1zM4,5h1v1h-1zM10,5h1v1h-1zM15,5h1v1h-1zM17,5h1v1h-1zM18,5h1v1h-1zM24,5h1v1h-1zM28,5h1v1h-1zM29,5h1v1h-1zM31,5h1v1h-1zM4,6h1v1h-1zM6,6h1v1h-1zM7,6h1v1h-1zM8,6h1v1h-1zM10,6h1v1h-1zM12,6h1v1h-1zM13,6h1v1h-1zM14,6h1v1h-1zM18,6h1v1h-1zM20,6h1v1h-1zM21,6h1v1h-1zM22,6h1v1h-1zM23,6h1v1h-1zM24,6h1v1h-1zM27,6h1v1h-1zM30,6h1v1h-1zM32,6h1v1h-1zM4,7h1v1h-1zM6,7h1v1h-1zM7,7h1v1h-1zM8,7h1v1h-1zM10,7h1v1h-1zM12,7h1v1h-1zM13,7h1v1h-1zM14,7h1v1h-1zM15,7h1v1h-1zM16,7h1v1h-1zM18,7h1v1h-1zM19,7h1v1h-1zM20,7h1v1h-1zM24,7h1v1h-1zM25,7h1v1h-1zM27,7h1v1h-1zM28,7h1v1h-1zM29,7h1v1h-1zM32,7h1v1h-1zM4,8h1v1h-1zM6,8h1v1h-1zM7,8h1v1h-1zM8,8h1v1h-1zM10,8h1v1h-1zM13,8h1v1h-1zM14,8h1v1h-1zM16,8h1v1h-1zM21,8h1v1h-1zM22,8h1v1h-1zM24,8h1v1h-1zM25,8h1v1h-1zM26,8h1v1h-1zM27,8h1v1h-1zM28,8h1v1h-1zM30,8h1v1h-1zM31,8h1v1h-1zM32,8h1v1h-1zM4,9h1v1h-1zM10,9h1v1h-1zM12,9h1v1h-1zM17,9h1v1h-1zM19,9h1v1h-1zM22,9h1v1h-1zM24,9h1v1h-1zM28,9h1v1h-1zM29,9h1v1h-1zM4,10h1v1h-1zM5,10h1v1h-1zM6,10h1v1h-1zM7,10h1v1h-1zM8,10h1v1h-1zM9,10h1v1h-1zM10,10h1v1h-1zM12,10h1v1h-1zM13,10h1v1h-1zM17,10h1v1h-1zM20,10h1v1h-1zM21,10h1v1h-1zM22,10h1v1h-1zM23,10h1v1h-1zM24,10h1v1h-1zM26,10h1v1h-1zM28,10h1v1h-1zM29,10h1v1h-1zM31,10h1v1h-1zM12,11h1v1h-1zM14,11h1v1h-1zM16,11h1v1h-1zM20,11h1v1h-1zM21,11h1v1h-1zM22,11h1v1h-1zM23,11h1v1h-1zM24,11h1v1h-1zM28,11h1v1h-1zM29,11h1v1h-1zM30,11h1v1h-1zM31,11h1v1h-1zM32,11h1v1h-1zM5,12h1v1h-1zM10,12h1v1h-1zM11,12h1v1h-1zM14,12h1v1h-1zM15,12h1v1h-1zM17,12h1v1h-1zM18,12h1v1h-1zM19,12h1v1h-1zM20,12h1v1h-1zM21,12h1v1h-1zM22,12h1v1h-1zM23,12h1v1h-1zM24,12h1v1h-1zM25,12h1v1h-1zM26,12h1v1h-1zM27,12h1v1h-1zM28,12h1v1h-1zM29,12h1v1h-1zM30,12h1v1h-1zM6,13h1v1h-1zM7,13h1v1h-1zM8,13h1v1h-1zM9,13h1v1h-1zM12,13h1v1h-1zM13,13h1v1h-1zM18,13h1v1h-1zM21,13h1v1h-1zM22,13h1v1h-1zM25,13h1v1h-1zM30,13h1v1h-1zM4,14h1v1h-1zM7,14h1v1h-1zM8,14h1v1h-1zM10,14h1v1h-1zM12,14h1v1h-1zM13,14h1v1h-1zM14,14h1v1h-1zM17,14h1v1h-1zM19,14h1v1h-1zM20,14h1v1h-1zM21,14h1v1h-1zM25,14h1v1h-1zM26,14h1v1h-1zM27,14h1v1h-1zM28,14h1v1h-1zM30,14h1v1h-1zM5,15h1v1h-1zM6,15h1v1h-1zM9,15h1v1h-1zM11,15h1v1h-1zM19,15h1v1h-1zM21,15h1v1h-1zM27,15h1v1h-1zM29,15h1v1h-1zM30,15h1v1h-1zM31,15h1v1h-1zM4,16h1v1h-1zM5,16h1v1h-1zM6,16h1v1h-1zM10,16h1v1h-1zM12,16h1v1h-1zM14,16h1v1h-1zM15,16h1v1h-1zM16,16h1v1h-1zM17,16h1v1h-1zM19,16h1v1h-1zM22,16h1v1h-1zM23,16h1v1h-1zM24,16h1v1h-1zM25,16h1v1h-1zM28,16h1v1h-1zM29,16h1v1h-1zM31,16h1v1h-1zM7,17h1v1h-1zM8,17h1v1h-1zM9,17h1v1h-1zM12,17h1v1h-1zM13,17h1v1h-1zM15,17h1v1h-1zM16,17h1v1h-1zM18,17h1v1h-1zM20,17h1v1h-1zM23,17h1v1h-1zM24,17h1v1h-1zM25,17h1v1h-1zM28,17h1v1h-1zM31,17h1v1h-1zM4,18h1v1h-1zM5,18h1v1h-1zM10,18h1v1h-1zM11,18h1v1h-1zM12,18h1v1h-1zM13,18h1v1h-1zM14,18h1v1h-1zM16,18h1v1h-1zM18,18h1v1h-1zM20,18h1v1h-1zM21,18h1v1h-1zM23,18h1v1h-1zM25,18h1v1h-1zM27,18h1v1h-1zM28,18h1v1h-1zM30,18h1v1h-1zM31,18h1v1h-1zM32,18h1v1h-1zM4,19h1v1h-1zM6,19h1v1h-1zM8,19h1v1h-1zM9,19h1v1h-1zM13,19h1v1h-1zM14,19h1v1h-1zM18,19h1v1h-1zM19,19h1v1h-1zM21,19h1v1h-1zM23,19h1v1h-1zM26,19h1v1h-1zM30,19h1v1h-1zM31,19h1v1h-1zM32,19h1v1h-1zM5,20h1v1h-1zM7,20h1v1h-1zM9,20h1v1h-1zM10,20h1v1h-1zM11,20h1v1h-1zM12,20h1v1h-1zM13,20h1v1h-1zM14,20h1v1h-1zM16,20h1v1h-1zM18,20h1v1h-1zM21,20h1v1h-1zM27,20h1v1h-1zM29,20h1v1h-1zM30,20h1v1h-1zM6,21h1v1h-1zM7,21h1v1h-1zM12,21h1v1h-1zM14,21h1v1h-1zM15,21h1v1h-1zM17,21h1v1h-1zM19,21h1v1h-1zM23,21h1v1h-1zM27,21h1v1h-1zM32,21h1v1h-1zM6,22h1v1h-1zM7,22h1v1h-1zM9,22h1v1h-1zM10,22h1v1h-1zM11,22h1v1h-1zM13,22h1v1h-1zM15,22h1v1h-1zM16,22h1v1h-1zM17,22h1v1h-1zM20,22h1v1h-1zM22,22h1v1h-1zM25,22h1v1h-1zM27,22h1v1h-1zM30,22h1v1h-1zM31,22h1v1h-1zM4,23h1v1h-1zM5,23h1v1h-1zM6,23h1v1h-1zM12,23h1v1h-1zM16,23h1v1h-1zM18,23h1v1h-1zM21,23h1v1h-1zM22,23h1v1h-1zM23,23h1v1h-1zM24,23h1v1h-1zM25,23h1v1h-1zM26,23h1v1h-1zM27,23h1v1h-1zM28,23h1v1h-1zM32,23h1v1h-1zM4,24h1v1h-1zM6,24h1v1h-1zM7,24h1v1h-1zM9,24h1v1h-1zM10,24h1v1h-1zM11,24h1v1h-1zM14,24h1v1h-1zM15,24h1v1h-1zM16,24h1v1h-1zM17,24h1v1h-1zM18,24h1v1h-1zM21,24h1v1h-1zM23,24h1v1h-1zM24,24h1v1h-1zM26,24h1v1h-1zM29,24h1v1h-1zM31,24h1v1h-1zM32,24h1v1h-1zM12,25h1v1h-1zM18,25h1v1h-1zM19,25h1v1h-1zM21,25h1v1h-1zM22,25h1v1h-1zM24,25h1v1h-1zM4,26h1v1h-1zM5,26h1v1h-1zM6,26h1v1h-1zM7,26h1v1h-1zM8,26h1v1h-1zM9,26h1v1h-1zM10,26h1v1h-1zM12,26h1v1h-1zM14,26h1v1h-1zM16,26h1v1h-1zM18,26h1v1h-1zM20,26h1v1h-1zM22,26h1v1h-1zM24,26h1v1h-1zM26,26h1v1h-1zM27,26h1v1h-1zM28,26h1v1h-1zM29,26h1v1h-1zM30,26h1v1h-1zM31,26h1v1h-1zM32,26h1v1h-1zM4,27h1v1h-1zM10,27h1v1h-1zM14,27h1v1h-1zM15,27h1v1h-1zM18,27h1v1h-1zM22,27h1v1h-1zM23,27h1v1h-1zM26,27h1v1h-1zM32,27h1v1h-1zM4,28h1v1h-1zM6,28h1v1h-1zM7,28h1v1h-1zM8,28h1v1h-1zM10,28h1v1h-1zM13,28h1v1h-1zM14,28h1v1h-1zM16,28h1v1h-1zM19,28h1v1h-1zM20,28h1v1h-1zM21,28h1v1h-1zM23,28h1v1h-1zM26,28h1v1h-1zM28,28h1v1h-1zM29,28h1v1h-1zM30,28h1v1h-1zM32,28h1v1h-1zM4,29h1v1h-1zM6,29h1v1h-1zM7,29h1v1h-1zM8,29h1v1h-1zM10,29h1v1h-1zM12,29h1v1h-1zM13,29h1v1h-1zM14,29h1v1h-1zM15,29h1v1h-1zM18,29h1v1h-1zM21,29h1v1h-1zM24,29h1v1h-1zM26,29h1v1h-1zM28,29h1v1h-1zM29,29h1v1h-1zM30,29h1v1h-1zM32,29h1v1h-1zM4,30h1v1h-1zM6,30h1v1h-1zM7,30h1v1h-1zM8,30h1v1h-1zM10,30h1v1h-1zM13,30h1v1h-1zM14,30h1v1h-1zM15,30h1v1h-1zM16,30h1v1h-1zM17,30h1v1h-1zM18,30h1v1h-1zM23,30h1v1h-1zM26,30h1v1h-1zM28,30h1v1h-1zM29,30h1v1h-1zM30,30h1v1h-1zM32,30h1v1h-1zM4,31h1v1h-1zM10,31h1v1h-1zM12,31h1v1h-1zM14,31h1v1h-1zM16,31h1v1h-1zM17,31h1v1h-1zM18,31h1v1h-1zM20,31h1v1h-1zM21,31h1v1h-1zM22,31h1v1h-1zM24,31h1v1h-1zM26,31h1v1h-1zM32,31h1v1h-1zM4,32h1v1h-1zM5,32h1v1h-1zM6,32h1v1h-1zM7,32h1v1h-1zM8,32h1v1h-1zM9,32h1v1h-1zM10,32h1v1h-1zM12,32h1v1h-1zM14,32h1v1h-1zM18,32h1v1h-1zM21,32h1v1h-1zM22,32h1v1h-1zM23,32h1v1h-1zM24,32h1v1h-1zM26,32h1v1h-1zM27,32h1v1h-1zM28,32h1v1h-1zM29,32h1v1h-1zM30,32h1v1h-1zM31,32h1v1h-1zM32,32h1v1h-1z"

  attr :active, :string, default: "download"
  attr :stars, :integer, default: 0
  slot :theme_toggle

  @doc "Focused Cloak product header with Regents parent-brand endorsement for download & install flows."
  def product_bar(assigns) do
    ~H"""
    <header class="bar cloak-product-bar" data-bar>
      <div class="bar__frame">
        <div class="bar__row">
          <div class="cloak-product-bar__brand-group">
            <a class="bar__brand cloak-product-bar__brand" href="/cloak">
              <span class="cloak-product-bar__tile" aria-hidden="true">
                <svg viewBox="31 46 178 106" fill="currentColor">
                  <rect x="31" y="46" width="34" height="34" />
                  <rect x="103" y="46" width="34" height="34" />
                  <rect x="175" y="46" width="34" height="34" />
                  <rect x="31" y="82" width="34" height="34" />
                  <rect x="67" y="82" width="34" height="34" />
                  <rect x="103" y="82" width="34" height="34" />
                  <rect x="139" y="82" width="34" height="34" />
                  <rect x="175" y="82" width="34" height="34" />
                  <rect x="31" y="118" width="34" height="34" />
                  <rect x="67" y="118" width="34" height="34" />
                  <rect x="103" y="118" width="34" height="34" />
                  <rect x="139" y="118" width="34" height="34" />
                  <rect x="175" y="118" width="34" height="34" />
                </svg>
              </span>
              <span>Cloak</span>
            </a>
            <a class="cloak-product-bar__parent" href="/">by Regents</a>
          </div>

          <nav class="bar__nav" aria-label="Cloak navigation">
            <ul class="bar__list">
              <li>
                <a
                  class="bar__link"
                  href="/cloak"
                  aria-current={if(@active == "overview", do: "page")}
                >
                  Overview
                </a>
              </li>
              <li>
                <a
                  class="bar__link"
                  href={Cloak.download_hub_path()}
                  aria-current={if(@active == "download", do: "page")}
                >
                  Download
                </a>
              </li>
              <li>
                <a
                  class="bar__link"
                  href={Cloak.install_path()}
                  aria-current={if(@active == "install", do: "page")}
                >
                  Install &amp; Verify
                </a>
              </li>
              <li>
                <a class="bar__link" href={Cloak.docs_path()}>Docs</a>
              </li>
              <li>
                <a
                  class="bar__link"
                  href={Cloak.releases_url()}
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  Releases
                </a>
              </li>
            </ul>
          </nav>

          <div class="bar__end">
            {render_slot(@theme_toggle)}
            <.github_stars_link stars={@stars} show_stars={false} />
            <button
              class="bar__menu-button"
              type="button"
              aria-expanded="false"
              aria-controls="sheet"
            >
              <span class="bar__menu-words">
                <span class="bar__menu-open">Menu</span>
                <span class="bar__menu-close">Close</span>
              </span>
            </button>
          </div>
        </div>
      </div>
    </header>
    """
  end

  attr :active, :string, default: "download"

  @doc "Focused mobile navigation sheet matching `product_bar/1`."
  def product_sheet(assigns) do
    ~H"""
    <div class="sheet" id="sheet">
      <nav class="sheet__inner" aria-label="Cloak navigation">
        <div class="sheet__top">
          <a class="btn btn--brand" href={Cloak.download_hub_path()}>Download Cloak</a>
          <a class="btn btn--secondary" href={Cloak.install_path()}>Install &amp; Verify</a>
        </div>
        <div class="sheet__section">
          <p class="sheet__heading label">Cloak</p>
          <a class="sheet__link" href="/cloak">Overview</a>
          <a
            class="sheet__link"
            href={Cloak.download_hub_path()}
            aria-current={if(@active == "download", do: "page")}
          >
            Download
          </a>
          <a
            class="sheet__link"
            href={Cloak.install_path()}
            aria-current={if(@active == "install", do: "page")}
          >
            Install &amp; Verify
          </a>
          <a class="sheet__link" href={Cloak.docs_path()}>Documentation</a>
          <a
            class="sheet__link"
            href={Cloak.releases_url()}
            target="_blank"
            rel="noopener noreferrer"
          >
            GitHub Releases
          </a>
          <a
            class="sheet__link"
            href={Cloak.source_url()}
            target="_blank"
            rel="noopener noreferrer"
          >
            Source on GitHub (MIT)
          </a>
        </div>
        <div class="sheet__section">
          <p class="sheet__heading label">Parent</p>
          <a class="sheet__link" href="/">Regents Labs</a>
          <a class="sheet__link" href="/mobile">Regents Mobile</a>
        </div>
      </nav>
    </div>
    """
  end

  attr :checksums, :map, default: nil
  attr :platform_releases, :map, default: nil
  attr :visitor_os, :string, default: "mac"
  attr :modal, :atom, default: nil
  attr :modal_platform, :string, default: nil
  attr :subscribe_status, :atom, default: :idle
  attr :subscribe_error, :string, default: nil
  attr :subscribe_email, :string, default: ""

  def download_hub(assigns) do
    checksums = assigns.checksums || Cloak.release_checksums()
    platform_releases = assigns.platform_releases
    releases = Cloak.platform_releases(checksums, platform_releases)

    selected_os =
      if Map.has_key?(releases, assigns.visitor_os), do: assigns.visitor_os, else: "mac"

    active_release = Map.fetch!(releases, selected_os)
    mac_release = Map.fetch!(releases, "mac")

    windows_beta =
      (platform_releases && platform_releases[:windows]) || Cloak.windows_beta_release()

    linux_beta = (platform_releases && platform_releases[:linux]) || Cloak.linux_beta_release()
    ios_beta = Cloak.ios_beta_release()
    android_beta = Cloak.android_beta_release()
    linux_arches = Map.fetch!(releases, "linux").architectures

    assigns =
      assign(assigns,
        checksums: checksums,
        releases: releases,
        selected_os: selected_os,
        active_release: active_release,
        mac_release: mac_release,
        windows_beta: windows_beta,
        linux_beta: linux_beta,
        ios_beta: ios_beta,
        android_beta: android_beta,
        linux_arches: linux_arches,
        ios_beta_qr_path: @ios_beta_qr_path,
        hub_releases_json: Jason.encode!(releases),
        linux_arches_json: Jason.encode!(linux_arches),
        os_order: ~w(mac windows linux ios android)
      )

    ~H"""
    <section
      id="cloak-download-hub"
      class="cloak cloak-hub"
      aria-labelledby="cloak-hub-heading"
      phx-hook="CloakDownloadHub"
      data-hub-os={@selected_os}
      data-hub-releases={@hub_releases_json}
      data-linux-arches={@linux_arches_json}
    >
      <header id="cloak-hub-hero" class="cloak-hub__hero">
        <div class="cloak-hub__hero-main">
          <div class="cloak-hub__hero-kicker">
            <span class="cloak-hub__hero-mark" aria-hidden="true">
              <svg viewBox="31 46 178 106" fill="currentColor">
                <rect x="31" y="46" width="34" height="34" />
                <rect x="103" y="46" width="34" height="34" />
                <rect x="175" y="46" width="34" height="34" />
                <rect x="31" y="82" width="34" height="34" />
                <rect x="67" y="82" width="34" height="34" />
                <rect x="103" y="82" width="34" height="34" />
                <rect x="139" y="82" width="34" height="34" />
                <rect x="175" y="82" width="34" height="34" />
                <rect x="31" y="118" width="34" height="34" />
                <rect x="67" y="118" width="34" height="34" />
                <rect x="103" y="118" width="34" height="34" />
                <rect x="139" y="118" width="34" height="34" />
                <rect x="175" y="118" width="34" height="34" />
              </svg>
            </span>
            <span>Regents Cloak</span>
          </div>

          <h1 id="cloak-hub-heading" tabindex="-1">Download Cloak</h1>
          <p class="cloak-hub__lede">
            Run AI locally on your hardware and control how your apps and agents connect to cloud models.
          </p>

          <div class="cloak-hub__hero-actions">
            <a
              id="cloak-hub-hero-cta"
              data-hub-cta
              href={@active_release.primary_href}
              rel={if(@active_release.primary_external, do: "noopener noreferrer")}
              target={if(@active_release.id == "ios", do: "_blank")}
              class="cloak-hub__cta-primary"
            >
              <span
                class="cloak-hub__cta-icon"
                data-hub-cta-icon="apple"
                hidden={@active_release.icon != "apple"}
                aria-hidden="true"
              >
                <.apple_mark />
              </span>
              <span
                class="cloak-hub__cta-icon"
                data-hub-cta-icon="windows"
                hidden={@active_release.icon != "windows"}
                aria-hidden="true"
              >
                <.windows_mark />
              </span>
              <span
                class="cloak-hub__cta-icon"
                data-hub-cta-icon="linux"
                hidden={@active_release.icon != "linux"}
                aria-hidden="true"
              >
                <.linux_mark />
              </span>
              <span
                class="cloak-hub__cta-icon"
                data-hub-cta-icon="android"
                hidden={@active_release.icon != "android"}
                aria-hidden="true"
              >
                <.android_mark />
              </span>
              <span data-hub-cta-label>{@active_release.primary_label}</span>
            </a>

            <a href="#platforms" class="cloak-hub__cta-secondary">
              <span>Choose another platform</span>
              <span class="cloak-hub__arrow cloak-hub__arrow--down" aria-hidden="true">↓</span>
            </a>
          </div>

          <p class="cloak-hub__pricing-note">
            Free, open-source app (MIT). Optional cloud services charge for usage.
          </p>
        </div>

        <aside class="cloak-hub__release-panel" aria-label="Selected platform release details">
          <div class="cloak-hub__release-head">
            <div class="cloak-hub__release-title">
              <strong data-hub-meta-os>{@active_release.name}</strong>
              <span class="cloak-hub__pill cloak-hub__pill--filled" data-hub-meta-channel>
                {@active_release.channel}
              </span>
            </div>
            <span class="cloak-hub__release-ver" data-hub-meta-version>
              {@active_release.version}
            </span>
          </div>

          <dl class="cloak-hub__release-specs">
            <div>
              <dt>System</dt>
              <dd data-hub-meta-reqs>{@active_release.min_os}</dd>
            </div>
            <div>
              <dt>Installer</dt>
              <dd data-hub-meta-pkg>{@active_release.package_label}</dd>
            </div>
            <div>
              <dt>Verification</dt>
              <dd data-hub-meta-signing>{@active_release.signing}</dd>
            </div>
            <div>
              <dt>License</dt>
              <dd>
                MIT ·
                <a href={Cloak.source_url()} target="_blank" rel="noopener noreferrer">
                  Inspect source ↗
                </a>
              </dd>
            </div>
          </dl>

          <div class="cloak-hub__release-foot">
            <div class="cloak-hub__os-tabs" role="group" aria-label="Preview platform details">
              <button
                :for={os_id <- @os_order}
                type="button"
                class="cloak-hub__os-tab"
                data-hub-os-btn={os_id}
                data-active={to_string(os_id == @selected_os)}
                aria-pressed={to_string(os_id == @selected_os)}
              >
                {@releases[os_id].short}
              </button>
            </div>
            <a href="#trust" class="cloak-hub__verify-jump">Checksums ↓</a>
          </div>
        </aside>
      </header>

      <section
        id="cloak-hub-first-run"
        class="cloak-hub__first-run"
        aria-labelledby="cloak-hub-first-run-heading"
      >
        <div class="cloak-hub__section-head">
          <h2 id="cloak-hub-first-run-heading">What to expect on first run</h2>
          <p>
            Cloak installs the core app first — no account, wallet, or cloud sign-in required. Pick
            your starting path after launch.
          </p>
        </div>

        <div class="cloak-hub__paths">
          <article class="cloak-hub__path">
            <h3>Use offline Local AI</h3>
            <p>
              The desktop installer includes the app only ({@mac_release.package_label} on Mac, {@windows_beta.exe_size_label} on Windows, {@linux_beta.deb_arm64_size_label}–{@linux_beta.appimage_x64_size_label} on
              Linux). Models download on demand inside <strong>Local → Models</strong>, or connect
              an existing Ollama or LM Studio server at $0.
            </p>
            <dl class="cloak-hub__path-specs">
              <div>
                <dt>8 GB+ RAM</dt>
                <dd>Qwen 3.5 4B (~3.1 GB free storage)</dd>
              </div>
              <div>
                <dt>16 GB+ RAM</dt>
                <dd>Inkling 2 Mini MLX (~10.2 GB free storage)</dd>
              </div>
              <div>
                <dt>Offline posture</dt>
                <dd>Works with zero network access once downloaded</dd>
              </div>
            </dl>
          </article>

          <article class="cloak-hub__path">
            <h3>Connect an existing AI tool</h3>
            <p>
              Route Claude Code, Codex, OpenCode, Goose, or any OpenAI / Anthropic SDK through
              Cloak Incognito (<code>127.0.0.1:8742</code>) so secret blocking, PII masking, and spend
              caps run locally before requests leave your computer.
            </p>
            <dl class="cloak-hub__path-specs">
              <div>
                <dt>Setup</dt>
                <dd>1-click env snippet in Settings → Connected Apps</dd>
              </div>
              <div>
                <dt>Confirm routing</dt>
                <dd>Run Test Connection in app or <code>cloak doctor</code></dd>
              </div>
              <div>
                <dt>Guide</dt>
                <dd>
                  <.link navigate={~p"/docs/cloak/claude-code"}>
                    Claude Code &amp; Cloak Incognito quickstart →
                  </.link>
                </dd>
              </div>
            </dl>
          </article>
        </div>
      </section>

      <section id="platforms" class="cloak-hub__section" aria-labelledby="cloak-hub-desktop-heading">
        <div class="cloak-hub__section-head">
          <h2 id="cloak-hub-desktop-heading">Desktop apps</h2>
          <p>
            All desktop installers are open beta releases with local AI runtimes, Cloak Incognito
            firewall, private cloud routing, and signed SHA-256 checksums.
          </p>
        </div>

        <div class="cloak-hub__desktop-grid">
          <article id="platform-mac" class="cloak-hub__card" data-platform-card="mac">
            <div class="cloak-hub__card-head">
              <div class="cloak-hub__platform-icon cloak-hub__platform-icon--mac" aria-hidden="true">
                <.apple_mark />
              </div>
              <div class="cloak-hub__card-title">
                <h3>
                  <span>macOS</span>
                  <span class="cloak-hub__pill cloak-hub__pill--filled">{@mac_release.channel}</span>
                </h3>
                <span class="cloak-hub__card-ver">
                  {@mac_release.version} · {@checksums.tag}
                </span>
              </div>
            </div>

            <dl class="cloak-hub__req-list">
              <div>
                <dt>System</dt>
                <dd>Apple silicon · macOS 26+</dd>
              </div>
              <div>
                <dt>Installer</dt>
                <dd>{@mac_release.package_label} · Apple notarized</dd>
              </div>
              <div>
                <dt>Local AI</dt>
                <dd>8 GB+ RAM (16 GB+ for Inkling 2 Mini)</dd>
              </div>
            </dl>

            <div class="cloak-hub__card-footer">
              <.link
                id="cloak-hub-download-mac"
                navigate={~p"/cloak/download/mac"}
                class="cloak-hub__btn-primary"
              >
                <span>Download for Mac</span>
                <span class="cloak-hub__arrow cloak-hub__arrow--down" aria-hidden="true">↓</span>
              </.link>
              <div class="cloak-hub__secondary-links">
                <a href="#cli" class="cloak-hub__sub-link">Homebrew</a>
                <.link navigate={~p"/cloak/install"} class="cloak-hub__sub-link">
                  Setup guide
                </.link>
                <.link navigate={~p"/cloak/install#verify"} class="cloak-hub__sub-link">
                  Verify
                </.link>
              </div>
            </div>
          </article>

          <article id="platform-windows" class="cloak-hub__card" data-platform-card="windows">
            <div class="cloak-hub__card-head">
              <div
                class="cloak-hub__platform-icon cloak-hub__platform-icon--windows"
                aria-hidden="true"
              >
                <.windows_mark />
              </div>
              <div class="cloak-hub__card-title">
                <h3>
                  <span>Windows</span>
                  <span class="cloak-hub__pill cloak-hub__pill--filled">Beta</span>
                </h3>
                <span class="cloak-hub__card-ver">
                  v{@windows_beta.version} · {@windows_beta.tag}
                </span>
              </div>
            </div>

            <dl class="cloak-hub__req-list">
              <div>
                <dt>System</dt>
                <dd>{@windows_beta.min_os} · {@windows_beta.arch}</dd>
              </div>
              <div>
                <dt>Installer</dt>
                <dd>{@windows_beta.exe_size_label} setup (.exe) · signed + .sig</dd>
              </div>
              <div>
                <dt>Local AI</dt>
                <dd>8 GB+ RAM · CUDA / Vulkan GPU or CPU</dd>
              </div>
            </dl>

            <div class="cloak-hub__card-footer">
              <a
                id="cloak-hub-download-windows"
                href={@windows_beta.exe_url}
                rel="noopener noreferrer"
                class="cloak-hub__btn-primary"
              >
                <span>Download setup (.exe)</span>
                <span class="cloak-hub__arrow cloak-hub__arrow--down" aria-hidden="true">↓</span>
              </a>
              <div class="cloak-hub__secondary-links">
                <a
                  href={@windows_beta.msi_url}
                  rel="noopener noreferrer"
                  class="cloak-hub__sub-link"
                >
                  MSI ({@windows_beta.msi_size_label})
                </a>
                <a
                  href={@windows_beta.release_url}
                  target="_blank"
                  rel="noopener noreferrer"
                  class="cloak-hub__sub-link"
                >
                  Release notes ↗
                </a>
                <a href={@windows_beta.guide_path} class="cloak-hub__sub-link">Verify</a>
              </div>
            </div>
          </article>

          <article id="platform-linux" class="cloak-hub__card" data-platform-card="linux">
            <div class="cloak-hub__card-head">
              <div
                class="cloak-hub__platform-icon cloak-hub__platform-icon--linux"
                aria-hidden="true"
              >
                <.linux_mark />
              </div>
              <div class="cloak-hub__card-title">
                <h3>
                  <span>Linux</span>
                  <span class="cloak-hub__pill cloak-hub__pill--filled">Beta</span>
                </h3>
                <span class="cloak-hub__card-ver">
                  v{@linux_beta.version} · {@linux_beta.tag}
                </span>
              </div>
            </div>

            <div class="cloak-hub__arch-row">
              <span class="cloak-hub__arch-label">Architecture</span>
              <div class="cloak-hub__arch-toggle" role="group" aria-label="Linux CPU architecture">
                <button
                  id="cloak-hub-linux-arch-x64"
                  type="button"
                  class="cloak-hub__arch-btn"
                  data-linux-arch-btn="x64"
                  data-active="true"
                  aria-pressed="true"
                >
                  x64
                </button>
                <button
                  id="cloak-hub-linux-arch-arm64"
                  type="button"
                  class="cloak-hub__arch-btn"
                  data-linux-arch-btn="arm64"
                  data-active="false"
                  aria-pressed="false"
                >
                  ARM64
                </button>
              </div>
            </div>

            <dl class="cloak-hub__req-list">
              <div>
                <dt>Distros</dt>
                <dd>{@linux_beta.min_os}</dd>
              </div>
              <div>
                <dt>Package</dt>
                <dd data-linux-pkg-meta>{@linux_beta.deb_x64_size_label} .deb (x64)</dd>
              </div>
              <div>
                <dt>Sandbox</dt>
                <dd>Landlock + bubblewrap · Secret Service</dd>
              </div>
            </dl>

            <div class="cloak-hub__card-footer">
              <a
                id="cloak-hub-download-linux"
                href={@linux_beta.deb_x64_url}
                rel="noopener noreferrer"
                class="cloak-hub__btn-primary"
              >
                <span data-linux-primary-label>Download .deb (x64)</span>
                <span class="cloak-hub__arrow cloak-hub__arrow--down" aria-hidden="true">↓</span>
              </a>

              <div class="cloak-hub__secondary-links" data-linux-links="x64">
                <a
                  href={@linux_beta.rpm_x64_url}
                  rel="noopener noreferrer"
                  class="cloak-hub__sub-link"
                >
                  .rpm ({@linux_beta.rpm_x64_size_label})
                </a>
                <a
                  href={@linux_beta.appimage_x64_url}
                  rel="noopener noreferrer"
                  class="cloak-hub__sub-link"
                >
                  AppImage ({@linux_beta.appimage_x64_size_label})
                </a>
                <a
                  href={@linux_beta.sums_url}
                  target="_blank"
                  rel="noopener noreferrer"
                  class="cloak-hub__sub-link"
                >
                  SHA256SUMS ↗
                </a>
                <a
                  href={@linux_beta.release_url}
                  target="_blank"
                  rel="noopener noreferrer"
                  class="cloak-hub__sub-link"
                >
                  All releases ↗
                </a>
              </div>

              <div class="cloak-hub__secondary-links" data-linux-links="arm64" hidden>
                <a
                  href={@linux_beta.rpm_arm64_url}
                  rel="noopener noreferrer"
                  class="cloak-hub__sub-link"
                >
                  .rpm ({@linux_beta.rpm_arm64_size_label})
                </a>
                <a
                  href={@linux_beta.sums_url}
                  target="_blank"
                  rel="noopener noreferrer"
                  class="cloak-hub__sub-link"
                >
                  SHA256SUMS ↗
                </a>
                <a
                  href={@linux_beta.release_url}
                  target="_blank"
                  rel="noopener noreferrer"
                  class="cloak-hub__sub-link"
                >
                  All releases ↗
                </a>
                <span class="cloak-hub__arch-note">AppImage is x64 only</span>
              </div>
            </div>
          </article>
        </div>
      </section>

      <section id="mobile" class="cloak-hub__section" aria-labelledby="cloak-hub-mobile-heading">
        <div class="cloak-hub__section-head">
          <h2 id="cloak-hub-mobile-heading">Mobile apps</h2>
          <p>
            Regents Mobile works on its own for private cloud chat, Base USDC payments, and
            on-device offline AI — or pairs over encrypted LAN / Tailscale to stream models from
            your desktop Cloak and approve agent requests.
          </p>
        </div>

        <div class="cloak-hub__mobile-grid">
          <article id="platform-ios" class="cloak-hub__card" data-platform-card="ios">
            <div class="cloak-hub__card-head">
              <div class="cloak-hub__platform-icon cloak-hub__platform-icon--ios" aria-hidden="true">
                <.apple_mark />
              </div>
              <div class="cloak-hub__card-title">
                <h3>
                  <span>iPhone &amp; iPad</span>
                  <span class="cloak-hub__pill cloak-hub__pill--filled">Beta</span>
                </h3>
                <span class="cloak-hub__card-ver">
                  {@ios_beta.version_label} · Public TestFlight
                </span>
              </div>
            </div>

            <dl class="cloak-hub__req-list">
              <div>
                <dt>App install</dt>
                <dd>{@ios_beta.app_requirements}</dd>
              </div>
              <div>
                <dt>Offline Local AI</dt>
                <dd>{@ios_beta.local_ai_requirements}</dd>
              </div>
            </dl>

            <div class="cloak-hub__card-footer">
              <a
                id="cloak-hub-download-ios"
                href={@ios_beta.testflight_url}
                target="_blank"
                rel="noopener noreferrer"
                class="cloak-hub__btn-primary"
              >
                <span>Join TestFlight</span>
                <span class="cloak-hub__arrow cloak-hub__arrow--up-right" aria-hidden="true">↗</span>
              </a>
              <div class="cloak-hub__secondary-links">
                <button
                  id="cloak-hub-ios-qr"
                  type="button"
                  class="cloak-hub__sub-link"
                  phx-click="open_cloak_hub_modal"
                  phx-value-modal="qr"
                >
                  <svg class="cloak-hub__qr-glyph" viewBox="0 0 16 16" fill="none" aria-hidden="true">
                    <rect
                      x="1.75"
                      y="1.75"
                      width="4.5"
                      height="4.5"
                      rx="0.75"
                      stroke="currentColor"
                      stroke-width="1.4"
                    />
                    <rect
                      x="9.75"
                      y="1.75"
                      width="4.5"
                      height="4.5"
                      rx="0.75"
                      stroke="currentColor"
                      stroke-width="1.4"
                    />
                    <rect
                      x="1.75"
                      y="9.75"
                      width="4.5"
                      height="4.5"
                      rx="0.75"
                      stroke="currentColor"
                      stroke-width="1.4"
                    />
                    <rect x="9.5" y="9.5" width="2" height="2" fill="currentColor" />
                    <rect x="12.5" y="9.5" width="2" height="2" fill="currentColor" />
                    <rect x="9.5" y="12.5" width="2" height="2" fill="currentColor" />
                    <rect x="12.5" y="12.5" width="2" height="2" fill="currentColor" />
                  </svg>
                  <span>QR for iPhone</span>
                </button>
                <.link navigate={~p"/docs/iphone"} class="cloak-hub__sub-link">
                  Setup guide
                </.link>
                <.link navigate={~p"/mobile"} class="cloak-hub__sub-link">
                  Overview
                </.link>
              </div>
            </div>
          </article>

          <article id="platform-android" class="cloak-hub__card" data-platform-card="android">
            <div class="cloak-hub__card-head">
              <div
                class="cloak-hub__platform-icon cloak-hub__platform-icon--android"
                aria-hidden="true"
              >
                <.android_mark />
              </div>
              <div class="cloak-hub__card-title">
                <h3>
                  <span>Android</span>
                  <span class="cloak-hub__pill cloak-hub__pill--filled">Beta</span>
                </h3>
                <span class="cloak-hub__card-ver">
                  {@android_beta.tag} · {@android_beta.apk_size_label} signed APK
                </span>
              </div>
            </div>

            <dl class="cloak-hub__req-list">
              <div>
                <dt>App install</dt>
                <dd>{@android_beta.app_requirements}</dd>
              </div>
              <div>
                <dt>Offline Local AI</dt>
                <dd>{@android_beta.local_ai_requirements}</dd>
              </div>
            </dl>

            <div class="cloak-hub__card-footer">
              <a
                id="cloak-hub-download-android"
                href={@android_beta.apk_url}
                rel="noopener noreferrer"
                class="cloak-hub__btn-primary"
              >
                <span>Download APK ({@android_beta.apk_size_label})</span>
                <span class="cloak-hub__arrow cloak-hub__arrow--down" aria-hidden="true">↓</span>
              </a>
              <div class="cloak-hub__secondary-links">
                <.link navigate={~p"/cloak/guides/install-android"} class="cloak-hub__sub-link">
                  Install guide
                </.link>
                <a
                  href={@android_beta.release_url}
                  target="_blank"
                  rel="noopener noreferrer"
                  class="cloak-hub__sub-link"
                >
                  Release notes ↗
                </a>
                <button
                  id="cloak-hub-updates-android"
                  type="button"
                  class="cloak-hub__sub-link"
                  phx-click="open_cloak_hub_modal"
                  phx-value-modal="updates"
                  phx-value-platform="Android"
                >
                  Google Play updates →
                </button>
              </div>
            </div>
          </article>
        </div>
      </section>

      <section id="cli" class="cloak-hub__cli-strip" aria-labelledby="cloak-hub-cli-heading">
        <div class="cloak-hub__cli-copy">
          <h2 id="cloak-hub-cli-heading">Install via Homebrew &amp; CLI</h2>
          <p>
            Homebrew installs Cloak 0.11.5 (1517) and adds <code>cloak</code>
            to your PATH.
            Both update channels offer the same Mac build. Keep your current channel.
            Choose <strong>Check for Updates</strong>
            in the Cloak menu. If checks are paused, use the Mac installer.
          </p>
        </div>
        <div class="cloak-hub__cli-box">
          <code id="cloak-hub-brew-code">{Cloak.brew_command()}</code>
          <button
            id="cloak-hub-copy-brew"
            type="button"
            class="cloak-hub__copy-btn"
            phx-hook="CopyCommand"
            data-copy={Cloak.brew_command()}
            data-copy-target="cloak-hub-brew-code"
            aria-label="Copy Homebrew install command"
          >
            Copy command
          </button>
        </div>
        <div class="cloak-hub__secondary-links">
          <.link navigate={~p"/cloak/install#cloak-install-homebrew"} class="cloak-hub__sub-link">
            Homebrew guide
          </.link>
          <.link navigate={~p"/docs/cloak/reference"} class="cloak-hub__sub-link">
            CLI &amp; headless docs
          </.link>
          <a
            href={Cloak.source_url()}
            target="_blank"
            rel="noopener noreferrer"
            class="cloak-hub__sub-link"
          >
            Source on GitHub (MIT) ↗
          </a>
        </div>
      </section>

      <section id="trust" class="cloak-hub__section" aria-labelledby="cloak-hub-trust-heading">
        <div class="cloak-hub__section-head">
          <h2 id="cloak-hub-trust-heading">Verification &amp; trust boundaries</h2>
          <p>
            Mac is on Stable. Windows and Linux are in beta. Cloak has not yet undergone an independent third-party
            security audit. Inspect the release hashes and routing boundaries directly before you
            rely on it.
          </p>
        </div>

        <div class="cloak-hub__trust-grid">
          <article class="cloak-hub__trust-card">
            <h3>Did I obtain the intended release?</h3>
            <p>
              Every release is pinned to an immutable tag with signed checksums — never a moving
              <code>/latest/</code>
              download link. Compare hashes across this page, GitHub Releases,
              and <strong>Settings → Status</strong>.
            </p>
            <dl class="cloak-hub__trust-facts">
              <div>
                <dt>Pinned macOS tag</dt>
                <dd><code>{@checksums.tag}</code></dd>
              </div>
              <div>
                <dt>Apple Team ID</dt>
                <dd><code>{@checksums.team_id}</code></dd>
              </div>
              <div>
                <dt>DMG SHA-256</dt>
                <dd class="cloak-hub__hash"><code>{@checksums.dmg_sha256}</code></dd>
              </div>
            </dl>
            <div class="cloak-hub__secondary-links">
              <.link
                navigate={~p"/cloak/install#verify"}
                class="cloak-hub__sub-link cloak-hub__sub-link--strong"
              >
                Verification commands →
              </.link>
              <a
                href={@checksums.sums_url}
                target="_blank"
                rel="noopener noreferrer"
                class="cloak-hub__sub-link"
              >
                SHA256SUMS.txt ↗
              </a>
            </div>
          </article>

          <article class="cloak-hub__trust-card">
            <h3>What happens to my requests?</h3>
            <p>
              Your chosen Security Profile enforces where prompts can go at the supervisor layer:
            </p>
            <ul class="cloak-hub__trust-list">
              <li>
                <strong>Local only:</strong> 0 bytes leave your machine; cloud providers and update
                checks are blocked.
              </li>
              <li>
                <strong>Anon only:</strong>
                Local models plus one-time per-turn <code>zkAPI</code>
                credentials over bundled Tor, cover traffic, and local style rewriting.
              </li>
              <li>
                <strong>All modes:</strong> Adds opt-in TEE / ZDR cloud providers (21 cloud routes
                across 20 groups, including NEAR AI, Venice, Boundless, Surplus, Phala, Chutes,
                Pearl Inference, Arcium Blackthorn, MegaETH Gray.ai, Malibu &amp; Antseed) with
                per-thread switching.
              </li>
            </ul>
            <div class="cloak-hub__secondary-links">
              <.link
                navigate={~p"/docs/trust-boundaries"}
                class="cloak-hub__sub-link cloak-hub__sub-link--strong"
              >
                Read trust boundaries →
              </.link>
            </div>
          </article>

          <article class="cloak-hub__trust-card">
            <h3>What protection applies to my existing tools?</h3>
            <p>
              External coding agents keep their own local OS and filesystem permissions unless you
              route their API calls through Cloak Incognito (<code>127.0.0.1:8742</code>) or isolate them
              inside Cloak’s Sealed Linux MicroVM.
            </p>
            <p class="cloak-hub__trust-note">
              Our <strong>50 TLA+ formal models</strong>
              (233 configs), <strong>21 Lean 4 theorems</strong>, and <strong>6 Z3 proofs</strong>
              check
              wallet spend invariants, PolicyEpoch &amp; Security Profile lockouts, and firewall
              rules — they verify those modeled properties, not an independent code audit.
            </p>
            <div class="cloak-hub__secondary-links">
              <.link
                navigate={~p"/docs/cloak/claude-code"}
                class="cloak-hub__sub-link cloak-hub__sub-link--strong"
              >
                Cloak Incognito routing guide →
              </.link>
              <.link navigate={~p"/docs/trust-boundaries"} class="cloak-hub__sub-link">
                Scope &amp; proof limits
              </.link>
            </div>
          </article>
        </div>
      </section>

      <div
        :if={@modal == :qr}
        id="cloak-hub-qr-modal"
        class="cloak-hub__backdrop"
        role="dialog"
        aria-modal="true"
        aria-labelledby="cloak-hub-qr-title"
      >
        <div
          class="cloak-hub__modal cloak-hub__modal--qr"
          phx-click-away="close_cloak_hub_modal"
        >
          <div class="cloak-hub__qr-frame">
            <svg
              viewBox="0 0 37 37"
              width="216"
              height="216"
              role="img"
              aria-label="QR code for Apple Public TestFlight invite at testflight.apple.com/join/3m3VVGjF"
              shape-rendering="crispEdges"
            >
              <rect width="37" height="37" fill="var(--palette-white)" />
              <path d={@ios_beta_qr_path} fill="var(--palette-black)" />
            </svg>
          </div>
          <h2 id="cloak-hub-qr-title" class="cloak-hub__qr-title">Scan with iPhone</h2>
          <p class="cloak-hub__qr-note">
            Opens Apple Public TestFlight (<code>testflight.apple.com/join/3m3VVGjF</code>). Requires
            iOS 18+ (8 GB+ RAM &amp; 13 GB free storage for offline Inkling 2 Mini).
          </p>
          <div class="cloak-hub__qr-actions">
            <a
              href={@ios_beta.testflight_url}
              target="_blank"
              rel="noopener noreferrer"
              class="cloak-hub__qr-link"
            >
              Open TestFlight ↗
            </a>
            <.link navigate={~p"/docs/iphone"} class="cloak-hub__qr-link">Setup guide</.link>
            <button
              id="cloak-hub-qr-close"
              type="button"
              class="cloak-hub__qr-close"
              phx-click="close_cloak_hub_modal"
            >
              Close
            </button>
          </div>
        </div>
      </div>

      <div
        :if={@modal == :updates}
        id="cloak-hub-updates-modal"
        class="cloak-hub__backdrop"
        role="dialog"
        aria-modal="true"
        aria-labelledby="cloak-hub-updates-title"
      >
        <div
          class="cloak-hub__modal cloak-hub__modal--updates"
          phx-click-away="close_cloak_hub_modal"
        >
          <div class="cloak-hub__modal-head">
            <h2 id="cloak-hub-updates-title">Get {@modal_platform || "Cloak"} release updates</h2>
            <button
              id="cloak-hub-updates-close"
              type="button"
              class="cloak-hub__modal-close"
              aria-label="Close dialog"
              phx-click="close_cloak_hub_modal"
            >
              ✕
            </button>
          </div>
          <p class="cloak-hub__modal-copy">
            Occasional notes when new {@modal_platform || "Cloak"} installers and models ship. No spam, unsubscribe anytime.
          </p>

          <%= if @subscribe_status == :subscribed do %>
            <p class="cloak-hub__modal-ok" role="status">
              You’re on the list — we’ll share major Cloak releases.
            </p>
          <% else %>
            <form class="cloak-hub__modal-form" phx-submit="subscribe_cloak_updates">
              <label for="cloak-hub-email" class="visually-hidden">Your email address</label>
              <input
                id="cloak-hub-email"
                class="cloak-hub__modal-input"
                type="email"
                name="email"
                value={@subscribe_email}
                placeholder="you@example.com"
                autocomplete="email"
                required
              />
              <button class="cloak-hub__modal-submit" type="submit" aria-label="Subscribe">
                ↵
              </button>
            </form>
            <p :if={@subscribe_error} class="cloak-hub__modal-err" role="alert">
              {@subscribe_error}
            </p>
          <% end %>
        </div>
      </div>
    </section>
    """
  end

  attr :subscribe_status, :atom, default: :idle
  attr :subscribe_error, :string, default: nil
  attr :subscribe_email, :string, default: ""
  attr :release_tag, :string, default: nil
  attr :checksums, :map, default: nil

  def download(assigns) do
    checksums = assigns.checksums || Cloak.release_checksums()
    assigns = assign(assigns, checksums: checksums, download_url: Cloak.download_url(checksums))

    ~H"""
    <section
      id="cloak-download-mac"
      class="cloak cloak-dl"
      aria-labelledby="cloak-dl-heading"
      phx-hook=".AutoDownload"
      data-download-url={@download_url}
    >
      <header class="cloak-dl__head">
        <h1 id="cloak-dl-heading" tabindex="-1">Your download is starting</h1>
        <p class="cloak-dl__sub">
          Didn’t start?
          <a
            id="cloak-download-direct"
            class="cloak-dl__direct"
            href={@download_url}
          >Download it directly</a>
        </p>
      </header>

      <div class="cloak-dl__stack">
        <section class="cloak-dl__grid" aria-label="Install steps">
          <article class="cloak-dl__card">
            <div class="cloak-dl__visual" aria-hidden="true">
              <img src={~p"/images/cloak/install-window.webp"} width="640" height="388" alt="" />
            </div>
            <div class="cloak-dl__copy">
              <h2>1. Drag Cloak to Applications</h2>
              <p>
                Open <code>{@checksums.dmg_filename}</code>
                from your Downloads folder, then drag Cloak onto the Applications folder.
              </p>
            </div>
          </article>

          <article class="cloak-dl__card">
            <div class="cloak-dl__visual" aria-hidden="true">
              <div class="cloak-dl__desktop">
                <div class="cloak-dl__menubar">
                  <span class="cloak-dl__menu-app">
                    <img src={~p"/images/cloak/icon.png"} width="14" height="14" alt="" />
                  </span>
                  <svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5">
                    <path
                      d="M2.5 6.2a8 8 0 0 1 11 0M4.8 8.8a4.8 4.8 0 0 1 6.4 0M7.2 11.4a1.3 1.3 0 0 1 1.6 0"
                      stroke-linecap="round"
                    />
                  </svg>
                  <svg viewBox="0 0 20 14" fill="none" stroke="currentColor" stroke-width="1.4">
                    <rect x="1" y="2.5" width="15" height="9" rx="2" />
                    <rect
                      x="3"
                      y="4.5"
                      width="10"
                      height="5"
                      rx="0.8"
                      fill="currentColor"
                      stroke="none"
                    />
                    <path d="M18 5.2v3.6" stroke-linecap="round" />
                  </svg>
                  <span class="cloak-dl__menu-clock">10:24</span>
                </div>
                <div class="cloak-dl__toast">Hello, I’m Cloak</div>
              </div>
            </div>
            <div class="cloak-dl__copy">
              <h2>2. Find it in the menu bar</h2>
              <p>
                Open Cloak from Applications. Click its crown icon in the menu bar to open Chat, start Tor, or switch modes.
              </p>
            </div>
          </article>
        </section>

        <section class="cloak-dl__loop" aria-labelledby="cloak-dl-loop-heading">
          <div class="cloak-dl__loop-info">
            <div>
              <h2 id="cloak-dl-loop-heading">Stay in the loop</h2>
              <p>
                Occasional updates on new releases, models and features. No spam, unsubscribe anytime.
              </p>
            </div>
          </div>

          <%= if @subscribe_status == :subscribed do %>
            <p class="cloak-dl__subscribed" role="status">
              You’re on the list — we’ll share major Cloak releases.
            </p>
          <% else %>
            <form class="cloak-dl__form" phx-submit="subscribe_cloak_updates">
              <label for="cloak-updates-email" class="visually-hidden">Your email address</label>
              <input
                id="cloak-updates-email"
                class="cloak-dl__input"
                type="email"
                name="email"
                value={@subscribe_email}
                placeholder="Your email address"
                autocomplete="email"
                required
              />
              <button class="cloak-dl__submit" type="submit">Subscribe</button>
            </form>
            <p :if={@subscribe_error} class="cloak-dl__error" role="alert">
              {@subscribe_error}
            </p>
          <% end %>
        </section>

        <section class="cloak-dl__showcase" aria-labelledby="cloak-dl-preview-heading">
          <div class="cloak-dl__showcase-head">
            <h2 id="cloak-dl-preview-heading">What’s inside Cloak</h2>
            <p>
              Run Inkling 2 Mini completely offline at ~74 tok/s on Apple silicon, enforce a Security
              Profile and Universal Privacy Shield, or route chat and coding agents across four
              private cloud rails.
            </p>
          </div>
          <figure class="cloak-dl__shot">
            <img
              src={~p"/images/cloak/cloak-hero.jpg"}
              width="1024"
              height="669"
              alt="Cloak macOS app running Local mode with Inkling 2 Mini, rendered LaTeX math, Local Access, and Active Guarantees"
              loading="lazy"
            />
          </figure>
          <figure class="cloak-dl__shot">
            <img
              src={~p"/images/cloak/cloak-ecosystem-banner.png"}
              width="2400"
              height="800"
              alt="Cloak powered by open infrastructure: Venice + Base, Boundless + Tempo, Ethereum + zkAPI, EigenLayer Darkbloom, NEAR AI, Tor Network, Apple MLX + llama.cpp, and Pi Agent + Cloak Incognito"
              loading="lazy"
            />
          </figure>
        </section>

        <section class="cloak-dl__verify" aria-label="Verify your download">
          <div class="cloak-dl__verify-row">
            <span class="cloak-dl__verify-label">
              Verify SHA-256 ({@checksums.tag} · <a
                href={@checksums.sums_url}
                target="_blank"
                rel="noopener noreferrer"
              >SHA256SUMS.txt</a>)
            </span>
            <code class="cloak-dl__verify-hash">{@checksums.dmg_sha256}</code>
          </div>
          <div class="cloak-dl__verify-actions">
            <span class="cloak-cmd-pill">
              <code id="cloak-dl-shasum-code"><span class="cloak-tok-cmd">shasum</span>{" -a 256 ~/Downloads/#{@checksums.dmg_filename}"}</code>
              <button
                id="cloak-dl-copy-shasum"
                type="button"
                class="cloak-copy-icon"
                phx-hook="CopyCommand"
                data-copy={"shasum -a 256 ~/Downloads/#{@checksums.dmg_filename}"}
                data-copy-target="cloak-dl-shasum-code"
                aria-label="Copy shasum command"
              >
                Copy
              </button>
            </span>
            <.link navigate={~p"/cloak/install#verify"} class="cloak-dl__install-link">
              Full install &amp; verification guide →
            </.link>
          </div>
        </section>
      </div>

      <script :type={Phoenix.LiveView.ColocatedHook} name=".AutoDownload">
        export default {
          mounted() {
            const url = this.el.dataset.downloadUrl
            if (!url) return
            const key = `cloak-auto-dl:${url}`
            if (window.__cloakAutoDlKey === key) return
            window.__cloakAutoDlKey = key
            this.timer = setTimeout(() => {
              const link = document.createElement("a")
              link.href = url
              link.rel = "noopener noreferrer"
              link.style.display = "none"
              document.body.appendChild(link)
              link.click()
              link.remove()
            }, 350)
          },
          destroyed() {
            clearTimeout(this.timer)
            if (window.location.pathname !== "/cloak/download/mac") {
              delete window.__cloakAutoDlKey
            }
          }
        }
      </script>
    </section>
    """
  end

  def install(assigns) do
    checksums = Map.get(assigns, :checksums) || Cloak.release_checksums()
    platform_releases = Map.get(assigns, :platform_releases) || Cloak.platform_releases_snapshot()

    assigns =
      assign(assigns,
        steps: Enum.with_index(Cloak.install_steps(), 1),
        checksums: checksums,
        platform_releases: platform_releases,
        facts: Cloak.facts(checksums)
      )

    ~H"""
    <section id="cloak-install" class="cloak" aria-labelledby="cloak-install-heading">
      <header class="cloak-hero">
        <picture class="cloak-hero__icon-wrap">
          <source srcset={~p"/images/cloak/icon.png"} media="(prefers-reduced-motion: reduce)" />
          <img
            class="cloak-hero__icon"
            src={~p"/images/cloak/icon-loop.gif"}
            width="128"
            height="128"
            alt=""
          />
        </picture>
        <h1 id="cloak-install-heading" class="cloak-hero__small" tabindex="-1">
          {Cloak.install_heading()}
        </h1>
        <p class="cloak-hero__subtitle">{Cloak.install_intro()}</p>
        <p class="cloak-hero__facts">{@facts}</p>
        <div class="cloak-hero__actions">
          <.link
            id="cloak-install-download"
            class="cloak-button cloak-button--main"
            navigate={~p"/cloak/download/mac"}
          >
            <.apple_mark />
            <span>Download for Mac</span>
          </.link>
          <a href="#verify" class="cloak-button">Verify your download</a>
        </div>
      </header>

      <section class="cloak-show cloak-show--steps" aria-label="Get started">
        <ol class="cloak-modes">
          <li :for={{{title, sentence}, n} <- @steps}>
            <span class="cloak-badge" aria-hidden="true">{n}</span>
            <div>
              <h2>{title}</h2>
              <p>{sentence}</p>
            </div>
          </li>
        </ol>
        <div class="cloak-pictures">
          <img
            src={~p"/images/cloak/install-window.webp"}
            width="640"
            height="388"
            loading="lazy"
            alt="The window the download opens: Cloak, an arrow, and Applications."
          />
          <img
            class="cloak-pictures__menu"
            src={~p"/images/cloak/menu-bar.png"}
            width="460"
            height="270"
            loading="lazy"
            alt="Cloak's crown in the menu bar with its control panel open: status, Start, mode switcher, Cover Traffic, Chat, Serving, and Settings."
          />
        </div>
      </section>

      <div class="cloak-agent-docs">
        <details
          id="cloak-install-homebrew"
          class="cloak-agent-doc"
          phx-mounted={JS.ignore_attributes(["open"])}
        >
          <summary>Homebrew and advanced setup</summary>
          <div class="cloak-verify__cmd cloak-install-command">
            <div class="cloak-verify__cmd-head">
              <span class="cloak-verify__cmd-label">Install with Homebrew</span>
              <button
                id="cloak-install-copy-brew"
                type="button"
                class="cloak-copy-icon"
                phx-hook="CopyCommand"
                data-copy={Cloak.brew_command()}
                data-copy-target="cloak-install-brew-code"
                aria-label="Copy Homebrew install command"
              >
                Copy
              </button>
            </div>
            <pre><code id="cloak-install-brew-code">{Cloak.brew_command()}</code></pre>
          </div>
          <p :for={option <- Cloak.install_options()}>{option}</p>
        </details>
      </div>

      <section id="verify" class="cloak-verify" aria-labelledby="verify-your-download">
        <div class="cloak-verify__head">
          <h2 id="verify-your-download">Verify your download</h2>
          <p>
            Compare checksums across this page,
            <a href={@checksums.release_url} target="_blank" rel="noopener noreferrer">
              GitHub Release {@checksums.tag}
            </a>
            (<a href={@checksums.sums_url} target="_blank" rel="noopener noreferrer">SHA256SUMS.txt</a>),
            and <strong>Settings → Status</strong>.
          </p>
        </div>

        <dl class="cloak-verify__facts">
          <div>
            <dt>Pinned release</dt>
            <dd><code>{@checksums.tag}</code> ({@checksums.channel})</dd>
          </div>
          <div>
            <dt>Installer size</dt>
            <dd>{Map.get(@checksums, :dmg_size_label, "~95 MB")} notarized DMG</dd>
          </div>
          <div>
            <dt>Apple Developer ID Team</dt>
            <dd><code>{@checksums.team_id}</code></dd>
          </div>
          <div class="cloak-verify__wide">
            <dt>DMG SHA-256 ({@checksums.dmg_filename})</dt>
            <dd><code>{@checksums.dmg_sha256}</code></dd>
          </div>
          <div :for={{label, value} <- @checksums.extra_hashes} class="cloak-verify__wide">
            <dt>{label}</dt>
            <dd><code>{value}</code></dd>
          </div>
        </dl>

        <div class="cloak-verify__commands">
          <div
            :for={{{label, cmd}, idx} <- Enum.with_index(@checksums.commands)}
            class="cloak-verify__cmd"
          >
            <div class="cloak-verify__cmd-head">
              <span class="cloak-verify__cmd-label">{label}</span>
              <button
                id={"cloak-install-verify-copy-#{idx}"}
                type="button"
                class="cloak-copy-icon"
                phx-hook="CopyCommand"
                data-copy={cmd}
                data-copy-target={"cloak-install-verify-code-#{idx}"}
                aria-label={"Copy #{label} command"}
              >
                Copy
              </button>
            </div>
            <pre><code id={"cloak-install-verify-code-#{idx}"}>{cmd}</code></pre>
          </div>
        </div>
      </section>

      <section class="cloak-notes" aria-label="Details">
        <div>
          <h2>Updates</h2>
          <p>{Cloak.updates()}</p>
        </div>
        <div>
          <h2>Caution · Beta</h2>
          <p>
            {Cloak.caution()}
            <a href="/docs/cloak/wallets">Wallet security &amp; 30-day zkAPI limit</a>.
          </p>
        </div>
        <p class="cloak-notes__last">
          {Cloak.feedback().before}<a
            href={Cloak.feedback().href}
            target="_blank"
            rel="noopener noreferrer"
          >{Cloak.feedback().link}</a>{Cloak.feedback().github_middle}<a
            href={Cloak.feedback().github_href}
            target="_blank"
            rel="noopener noreferrer"
          >{Cloak.feedback().github_link}</a>{Cloak.feedback().middle}<a
            href={Cloak.feedback().social_href}
            target="_blank"
            rel="noopener noreferrer"
          >{Cloak.feedback().social_link}</a>{Cloak.feedback().after}
        </p>
      </section>
    </section>
    """
  end

  attr :stars, :integer, default: 0
  attr :show_stars, :boolean, default: true

  @doc """
  GitHub source link for the Cloak top bar. Emphasizes open-source MIT
  inspectability directly, and only shows a star count once adoption crosses
  a meaningful threshold (>= 100 stars).
  """
  def github_stars_link(assigns) do
    assigns = assign(assigns, :display_stars?, assigns.show_stars and assigns.stars >= 100)

    ~H"""
    <a
      class="cloak-bar-gh"
      href={Cloak.source_url()}
      target="_blank"
      rel="noopener noreferrer"
      aria-label={
        if(@display_stars?,
          do: "Regents Cloak source on GitHub (#{@stars} stars)",
          else: "Regents Cloak MIT source code on GitHub"
        )
      }
    >
      <svg
        class="cloak-bar-gh__octo"
        viewBox="0 0 24 24"
        fill="currentColor"
        aria-hidden="true"
        focusable="false"
      >
        <path d="M12 .297c-6.63 0-12 5.373-12 12 0 5.303 3.438 9.8 8.205 11.385.6.113.82-.258.82-.577 0-.285-.01-1.04-.015-2.04-3.338.724-4.042-1.61-4.042-1.61C4.422 18.07 3.633 17.7 3.633 17.7c-1.087-.744.084-.729.084-.729 1.205.084 1.838 1.236 1.838 1.236 1.07 1.835 2.809 1.305 3.495.998.108-.776.417-1.305.76-1.605-2.665-.3-5.466-1.332-5.466-5.93 0-1.31.465-2.38 1.235-3.22-.135-.303-.54-1.523.105-3.176 0 0 1.005-.322 3.3 1.23.96-.267 1.98-.399 3-.405 1.02.006 2.04.138 3 .405 2.28-1.552 3.285-1.23 3.285-1.23.645 1.653.24 2.873.12 3.176.765.84 1.23 1.91 1.23 3.22 0 4.61-2.805 5.625-5.475 5.92.42.36.81 1.096.81 2.22 0 1.606-.015 2.896-.015 3.286 0 .315.21.69.825.57C20.565 22.092 24 17.592 24 12.297c0-6.627-5.373-12-12-12" />
      </svg>
      <span class="cloak-bar-gh__label">{if(@display_stars?, do: "GitHub", else: "Source")}</span>
      <span :if={@display_stars?} class="cloak-bar-gh__sep" aria-hidden="true"></span>
      <span :if={@display_stars?} class="cloak-bar-gh__stars">
        <svg
          class="cloak-bar-gh__star"
          viewBox="0 0 16 16"
          fill="currentColor"
          aria-hidden="true"
          focusable="false"
        >
          <path d="M8 .25a.75.75 0 0 1 .673.418l1.882 3.815 4.21.612a.75.75 0 0 1 .416 1.279l-3.046 2.97.719 4.192a.751.751 0 0 1-1.088.791L8 12.347l-3.766 1.98a.75.75 0 0 1-1.088-.79l.72-4.194L.818 6.374a.75.75 0 0 1 .416-1.28l4.21-.611L7.327.668A.75.75 0 0 1 8 .25Z" />
        </svg>
        <span class="cloak-bar-gh__count">{Cloak.format_star_count(@stars)}</span>
      </span>
      <span :if={not @display_stars?} class="cloak-bar-gh__license">MIT</span>
    </a>
    """
  end

  # Canonical Simple Icons stock Apple mark (24x24, unclipped).
  defp apple_mark(assigns) do
    ~H"""
    <svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true" focusable="false">
      <path d="M12.152 6.896c-.948 0-2.415-1.078-3.96-1.04-2.04.027-3.91 1.183-4.961 3.014-2.117 3.675-.546 9.103 1.519 12.09 1.013 1.454 2.208 3.09 3.792 3.039 1.52-.065 2.09-.987 3.935-.987 1.831 0 2.35.987 3.96.948 1.637-.026 2.676-1.48 3.676-2.948 1.156-1.688 1.636-3.325 1.662-3.415-.039-.013-3.182-1.221-3.22-4.857-.026-3.04 2.48-4.494 2.597-4.559-1.429-2.09-3.623-2.324-4.39-2.376-2-.156-3.675 1.09-4.61 1.09zM15.53 3.83c.843-1.012 1.4-2.427 1.245-3.83-1.207.052-2.662.805-3.532 1.818-.78.896-1.454 2.338-1.273 3.714 1.338.104 2.715-.688 3.559-1.701" />
    </svg>
    """
  end

  attr :kind, :string, required: true

  defp boundary_icon(%{kind: "rewrite"} = assigns) do
    ~H"""
    <svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5">
      <path d="M11.5 2.5 13.5 4.5 6 12H4v-2l7.5-7.5Z" stroke-linejoin="round" />
    </svg>
    """
  end

  defp boundary_icon(%{kind: "vm"} = assigns) do
    ~H"""
    <svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5">
      <rect x="2.5" y="3" width="11" height="10" rx="2" />
      <path d="M5.5 6.5 7.5 8 5.5 9.5M8.8 9.5h2" stroke-linecap="round" stroke-linejoin="round" />
    </svg>
    """
  end

  defp boundary_icon(%{kind: "tee"} = assigns) do
    ~H"""
    <svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5">
      <path d="M8 2 13 4v4c0 3-2.1 5.1-5 6-2.9-.9-5-3-5-6V4l5-2Z" stroke-linejoin="round" />
      <path d="M6 8.2 7.4 9.6 10.4 6.5" stroke-linecap="round" stroke-linejoin="round" />
    </svg>
    """
  end

  defp boundary_icon(%{kind: "tor"} = assigns) do
    ~H"""
    <svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5">
      <circle cx="8" cy="8" r="5.5" />
      <circle cx="8" cy="8" r="2.6" />
      <circle cx="8" cy="8" r="0.8" fill="currentColor" stroke="none" />
    </svg>
    """
  end

  defp boundary_icon(assigns) do
    ~H"""
    <svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5">
      <rect x="3.5" y="7" width="9" height="6.5" rx="1.5" />
      <path d="M5.5 7V5a2.5 2.5 0 0 1 5 0v2" stroke-linecap="round" />
    </svg>
    """
  end

  attr :id, :string, required: true

  defp partner_mark(assigns) do
    ~H"""
    <CloakBrandLogos.brand_mark id={@id} variant="inline" />
    """
  end

  attr :id, :string, required: true

  defp integration_mark(assigns) do
    ~H"""
    <CloakBrandLogos.brand_mark id={@id} variant="gallery" />
    """
  end

  defp windows_mark(assigns) do
    ~H"""
    <svg viewBox="0 0 16 16" fill="currentColor" aria-hidden="true" focusable="false">
      <path d="M1.5 2.5h5.8v5.8H1.5zm7.2 0h5.8v5.8H8.7zM1.5 9.7h5.8v5.8H1.5zm7.2 0h5.8v5.8H8.7z" />
    </svg>
    """
  end

  defp linux_mark(assigns) do
    ~H"""
    <svg viewBox="0 0 16 16" fill="currentColor" aria-hidden="true" focusable="false">
      <path d="M8 1.4c-1.7 0-2.7 1.3-2.7 3.1 0 .8.1 1.4-.3 2.1-.6 1.1-1.5 2.4-1.6 4.1-.1 1 .3 1.9 1.1 2.4-.4.3-.7.7-.7 1.1 0 .4.4.7 1.3.7.8 0 1.4-.3 1.8-.7.3.1.7.1 1.1.1s.8 0 1.1-.1c.4.4 1 .7 1.8.7.9 0 1.3-.3 1.3-.7 0-.4-.3-.8-.7-1.1.8-.5 1.2-1.4 1.1-2.4-.1-1.7-1-3-1.6-4.1-.4-.7-.3-1.3-.3-2.1 0-1.8-1-3.1-2.7-3.1Zm-.9 2.7a.55.55 0 1 1 0 1.1.55.55 0 0 1 0-1.1Zm1.8 0a.55.55 0 1 1 0 1.1.55.55 0 0 1 0-1.1ZM8 5.5c.6 0 1.1.3 1.1.6 0 .4-.5.7-1.1.7s-1.1-.3-1.1-.7c0-.3.5-.6 1.1-.6Zm0 2.2c1.2 0 2.2 1.3 2.2 3.1 0 1.4-.9 2.3-2.2 2.3s-2.2-.9-2.2-2.3c0-1.8 1-3.1 2.2-3.1Z" />
    </svg>
    """
  end

  defp iphone_mark(assigns) do
    ~H"""
    <svg
      viewBox="0 0 18 18"
      fill="none"
      stroke="currentColor"
      stroke-width="1.45"
      aria-hidden="true"
      focusable="false"
    >
      <rect x="4.75" y="1.5" width="8.5" height="15" rx="2.1" />
      <rect x="7.4" y="3.1" width="3.2" height="1" rx="0.5" fill="currentColor" stroke="none" />
      <line x1="7.3" y1="14.6" x2="10.7" y2="14.6" stroke-width="1.25" stroke-linecap="round" />
    </svg>
    """
  end

  defp android_mark(assigns) do
    ~H"""
    <svg viewBox="0 0 18 18" fill="currentColor" aria-hidden="true" focusable="false">
      <path d="M12.9 5.5 14 3.6a.45.45 0 1 0-.78-.45l-1.14 1.97a6.6 6.6 0 0 0-6.16 0L4.78 3.15A.45.45 0 1 0 4 3.6l1.1 1.9A6.35 6.35 0 0 0 2.2 10.7h13.6a6.35 6.35 0 0 0-2.9-5.2ZM6.4 8.7a.75.75 0 1 1 0-1.5.75.75 0 0 1 0 1.5Zm5.2 0a.75.75 0 1 1 0-1.5.75.75 0 0 1 0 1.5Z" />
      <rect x="2.2" y="11.8" width="13.6" height="3.2" rx="1.6" />
    </svg>
    """
  end

  defp stage_area_icon(%{id: "local"} = assigns) do
    ~H"""
    <svg
      viewBox="0 0 20 20"
      fill="none"
      stroke="currentColor"
      stroke-width="1.6"
      stroke-linecap="round"
      stroke-linejoin="round"
    >
      <rect x="3" y="4" width="14" height="9.5" rx="1.6" />
      <path d="M1.5 16h17" />
    </svg>
    """
  end

  defp stage_area_icon(%{id: "cloud"} = assigns) do
    ~H"""
    <svg
      viewBox="0 0 20 20"
      fill="none"
      stroke="currentColor"
      stroke-width="1.6"
      stroke-linecap="round"
      stroke-linejoin="round"
    >
      <path d="M5.75 15.25h8.75a3.25 3.25 0 0 0 .48-6.46A4.75 4.75 0 0 0 5.9 7.6a3.5 3.5 0 0 0-.15 7.65Z" />
    </svg>
    """
  end

  defp stage_area_icon(assigns) do
    ~H"""
    <svg
      viewBox="0 0 20 20"
      fill="none"
      stroke="currentColor"
      stroke-width="1.6"
      stroke-linecap="round"
      stroke-linejoin="round"
    >
      <rect x="2.75" y="6.25" width="14.5" height="9.5" rx="2" />
      <path d="M7.25 6.25V4.75A1.5 1.5 0 0 1 8.75 3.25h2.5a1.5 1.5 0 0 1 1.5 1.5v1.5" />
      <path d="M2.75 10.5h14.5" />
    </svg>
    """
  end
end
