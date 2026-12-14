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
  alias RegentsWeb.Cloak.ShareCatalog
  alias RegentsWeb.Components.{ValueCardCatalog, ValueCards}

  def page(assigns) do
    checksums = Cloak.release_checksums()
    visitor_os = Map.get(assigns, :visitor_os, "mac")
    download_cta = Cloak.download_cta(visitor_os, checksums)
    download_ctas = Cloak.download_ctas(checksums)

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
        facts: download_cta.facts,
        share_use_cases: ShareCatalog.use_cases()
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
            <span class="cloak-hero__first">{List.first(Cloak.heading())}</span>
            <span :if={length(Cloak.heading()) > 1} class="cloak-hero__second">
              {List.last(Cloak.heading())}
            </span>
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
        title="Four modes · scroll to explore"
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
                <span aria-hidden="true">·</span>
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
          <span aria-hidden="true">·</span>
          <.link navigate={~p"/mobile"}>Mobile Companion</.link>
          <span aria-hidden="true">·</span>
          <.link navigate={~p"/cloak/install"}>Install &amp; checksums</.link>
          <span aria-hidden="true">·</span>
          <.link navigate={~p"/cloak/benchmarks"}>Benchmarks</.link>
          <span aria-hidden="true">·</span>
          <.link navigate={~p"/cloak/fit"}>Hardware fit</.link>
          <span aria-hidden="true">·</span>
          <.link navigate={~p"/cloak/stack"}>My Cloak Stack</.link>
          <span aria-hidden="true">·</span>
          <.link navigate={~p"/cloak/guides"}>Guides</.link>
          <span aria-hidden="true">·</span>
          <a href={Cloak.docs_path()}>Docs</a>
          <span aria-hidden="true">·</span>
          <a href={Cloak.claude_code_docs_path()}>Coding agents</a>
          <span aria-hidden="true">·</span>
          <a href={Cloak.trust_boundaries_path()}>Trust boundaries</a>
          <span aria-hidden="true">·</span>
          <a id="cloak-forum-link" href={~p"/patchbay/cloak"}>{Cloak.forum_label()}</a>
          <span aria-hidden="true">·</span>
          <a href={Cloak.releases_url()} target="_blank" rel="noopener noreferrer">Releases</a>
          <span aria-hidden="true">·</span>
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
              Chat <span class="cloak-card__muted">· Local AI &amp; Private Cloud</span>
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
              <span class="cloak-card__muted">· Anthropic &amp; OpenAI API + Pi VM</span>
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
                <span class="cloak-app-row__right">Rewrite + Rehydration + opt-in fail-closed Neural PII</span>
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
            <span>· offline local AI, private cloud, private money, and Darkbloom &amp; Antseed earn</span>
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
                  <span>Apple MLX · ~5.6 GB RAM</span>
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
                <span>ChaCha20-Poly1305 · 0700 on this Mac</span>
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

      <%!-- Quiet share links to clean, UTM-free Cloak routes --%>
      <section
        id="cloak-share-bar"
        class="cloak-section cloak-share-bar"
        aria-labelledby="cloak-share-bar-heading"
      >
        <div class="cloak-share-bar__inner">
          <div class="cloak-share-bar__head">
            <h2 id="cloak-share-bar-heading">Share a clean link</h2>
            <p>
              Focused pages with live 1200×630 cards and zero tracking parameters.
            </p>
          </div>
          <nav class="cloak-share-bar__links" aria-label="Shareable Cloak routes">
            <.link navigate={~p"/cloak/fit"} class="cloak-share-bar__chip">
              <span>What can my Mac / GPU run?</span>
            </.link>
            <.link navigate={~p"/cloak/stack"} class="cloak-share-bar__chip">
              <span>My Cloak Stack</span>
            </.link>
            <.link
              :for={uc <- @share_use_cases}
              navigate={ShareCatalog.for_path(uc)}
              class="cloak-share-bar__chip"
            >
              <span>Share: {uc.label}</span>
            </.link>
          </nav>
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
          <span class="cloak-closing__or">or install 0.10.8 via Homebrew</span>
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
          <.link navigate={~p"/cloak/install"}>Install &amp; checksums</.link>
          · <a href={Cloak.docs_path()}>Docs</a>
          · <a href={Cloak.trust_boundaries_path()}>Trust boundaries</a>
          · <a href="/docs/cloak/wallets">Wallet security</a>
          · <a href="/docs/iphone">iPhone beta</a>
          · <a href={Cloak.feedback().href} target="_blank" rel="noopener noreferrer">Cloak Forum</a>
          ·
          <a href={Cloak.feedback().github_href} target="_blank" rel="noopener noreferrer">GitHub</a>
          ·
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
  attr :visitor_os, :string, default: "mac"
  attr :modal, :atom, default: nil
  attr :modal_platform, :string, default: nil
  attr :subscribe_status, :atom, default: :idle
  attr :subscribe_error, :string, default: nil
  attr :subscribe_email, :string, default: ""

  def download_hub(assigns) do
    checksums = assigns.checksums || Cloak.release_checksums()
    releases = Cloak.platform_releases(checksums)

    selected_os =
      if Map.has_key?(releases, assigns.visitor_os), do: assigns.visitor_os, else: "mac"

    active_release = Map.fetch!(releases, selected_os)
    mac_release = Map.fetch!(releases, "mac")
    windows_beta = Cloak.windows_beta_release()
    linux_beta = Cloak.linux_beta_release()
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
            Homebrew installs Cloak 0.10.8 and adds <code>cloak</code> to your PATH.
            Choose <strong>Check for Updates</strong> in Cloak to get 0.10.10.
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
            Cloak is open-source beta software and has not yet undergone an independent third-party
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
                <strong>All modes:</strong> Adds opt-in TEE / ZDR cloud providers (14 providers
                including NEAR AI, Venice, Boundless, Surplus, Phala, Chutes — plus Pearl Inference
                &amp; Malibu in 0.11.0 Beta) with per-thread switching.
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
              Our <strong>44 TLA+ formal models</strong>
              on main (46 in 0.11.0 Beta), <strong>13 Lean 4 theorems</strong>, and
              <strong>6 Z3 proofs</strong>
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
    checksums = Cloak.release_checksums()

    assigns =
      assign(assigns,
        steps: Enum.with_index(Cloak.install_steps(), 1),
        checksums: checksums,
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

  defp partner_mark(%{id: "thinking-machines"} = assigns) do
    ~H"""
    <svg
      class="cloak-ecosystem__wordmark"
      viewBox="0 0 332 126"
      aria-hidden="true"
      focusable="false"
    >
      <g fill="currentColor" fill-rule="evenodd">
        <path d="M14 2H48V9H34.5V47H27.5V9H14Z" />
        <path d="M57 2H64V21H85V2H92V47H85V28H64V47H57Z" />
        <path d="M104 2H111V47H104Z" />
        <path d="M124 2H131L151 34V2H158V47H151L131 15V47H124Z" />
        <path d="M171 2H178V21H185L197 2H205.5L191.5 24.5L206 47H197.5L185 28H178V47H171Z" />
        <path d="M215 2H222V47H215Z" />
        <path d="M234 2H241L262 34V2H269V47H262L241 15V47H234Z" />
        <path d="M288 2H309L316 9V15H309V11.5L306.5 9H290.5L288 11.5V37.5L290.5 40H306.5L309 37.5V29H299V22.5H316V40L309 47H288L281 40V9Z" />
        <path d="M2 79H10L23 108L36 79H44V124H36.5V95.5L26 118H20L9.5 95.5V124H2Z" />
        <path d="M67.5 79H75.5L91 124H83.5L80 113.5H63L59.5 124H52ZM65.2 106.8H77.8L71.5 87.5Z" />
        <path d="M104.5 79H126L133 86V92H125.5V88.5L123 86H107.5L105 88.5V114.5L107.5 117H123L125.5 114.5V111H133V117L126 124H104.5L97.5 117V86Z" />
        <path d="M143 79H150V98H171V79H178V124H171V105H150V124H143Z" />
        <path d="M190 79H197V124H190Z" />
        <path d="M210 79H217L237 111V79H244V124H237L217 92V124H210Z" />
        <path d="M257 79H288V86H264V98H286V104.5H264V117H288V124H257Z" />
        <path d="M303.5 79H323.5L330 85.5V91H322.5V88L320.5 86H306.5L304.5 88V95.5L306.5 97.5H323.5L330 104V117.5L323.5 124H303.5L297 117.5V111H304.5V115L306.5 117H320.5L322.5 115V106.5L320.5 104.5H303.5L297 98V85.5Z" />
      </g>
    </svg>
    """
  end

  defp partner_mark(%{id: "near"} = assigns) do
    ~H"""
    <svg class="cloak-ecosystem__mark" viewBox="0 0 90 90" aria-hidden="true" focusable="false">
      <path
        fill="currentColor"
        d="M70.6 5.2L53.4 33.1c-1.3 1.9 1.2 4.2 3 2.6L74.9 17.6c.5-.4 1.2-.1 1.2.6v52.2c0 .7-.9 1-1.3.5L21.9 5.5C19.6 2.7 16.3 1 12.7 1H11C4.9 1 0 5.9 0 12v66c0 6.1 4.9 11 11 11 3.8 0 7.4-2 9.4-5.2l16.2-26.9c1.3-1.9-1.2-4.2-3-2.6L15.1 72.4c-.5.4-1.2.1-1.2-.6V19.6c0-.7.9-1 1.3-.5l52.9 65.4c2.3 2.8 5.6 4.5 9.2 4.5H79c6.1 0 11-4.9 11-11V12c0-6.1-4.9-11-11-11-3.8 0-7.4 2-9.4 4.2Z"
      />
    </svg>
    """
  end

  defp partner_mark(%{id: "boundless"} = assigns) do
    ~H"""
    <svg class="cloak-ecosystem__mark" viewBox="0 0 535 511" aria-hidden="true" focusable="false">
      <path
        fill="currentColor"
        fill-rule="evenodd"
        d="M55.9661 122.74C105.006 91.6142 170.953 105.998 219.334 130.138C245.394 143.142 269.246 159.267 291.515 177.932C254.427 160.141 215.636 144.803 173.846 146.054C152.492 147.086 134.815 156.423 131.243 178.414C129.586 188.612 131.07 198.526 133.652 208.282C140.707 234.956 159.304 269.077 175.459 291.316L186.927 307.108C208.129 336.302 233.016 362.212 260.481 385.829C293.293 414.041 331.744 437.021 374.804 446.523C428.665 458.407 484.762 442.444 516.595 394.814C523.489 384.501 528.346 374.118 533.192 362.275C534.943 375.024 535.795 387.671 534.018 400.843C529.874 431.632 511.107 460.181 485.815 479.047C467.469 492.728 446.617 501.581 424.312 506.442C346.86 523.323 261.301 490.716 196.722 451.3C175.107 438.109 154.988 423.757 135.851 407.281C105.186 380.874 77.7052 351.53 54.9108 318.148C33.7289 287.127 14.843 248.948 12.5502 210.862C10.426 175.606 25.1856 142.278 55.9661 122.74ZM102.604 151.823C66.4523 164.559 52.2959 192.689 60.216 229.083C67.3155 261.698 86.5295 293.72 106.757 320.122C151.71 378.791 215.458 428.135 284.88 456.558C286.465 457.208 288.623 455.916 289.016 455.055C289.409 454.194 289.211 451.794 288.329 451.247C228.942 414.448 177.897 369.798 138.358 312.184C117.684 282.06 99.9723 248.94 93.113 212.727C89.2096 192.123 90.3014 170.221 102.604 151.823Z"
      />
      <path
        fill="currentColor"
        fill-rule="evenodd"
        d="M73.1511 16.0515C114.648 -2.06201 160.812 -3.64356 204.194 5.3295C231.545 10.9876 257.1 19.3091 282.475 30.4655C314.871 44.7061 345.575 61.4151 373.885 82.417C392.863 96.5004 410.136 111.821 427.097 128.192C464.073 163.883 500.496 211.167 516.584 260.357C526.079 289.391 527.662 323.354 514.147 351.846C501.795 377.891 478.647 396.804 451.077 404.945C395.01 421.499 331.701 395.204 286.124 364.038C270.887 353.34 256.662 342.401 242.636 329.66C274.85 345.364 306.456 360.365 342.15 363.394C359.136 364.837 377.757 362.436 388.948 348.833C402.486 332.376 400.624 309.642 395.397 290.033C386.304 255.896 366.091 221.188 344.698 193.259C327.353 170.611 308.129 150.212 286.338 131.699C259.831 109.184 230.28 91.0555 197.505 78.583C160.824 64.6278 118.458 58.2813 80.0496 70.6508C51.6501 79.7965 27.8247 98.7641 13.1506 124.701C9.31342 131.482 6.69038 137.613 3.24451 145.255L1.41311 134.944C-5.2781 97.2572 12.3117 58.2347 43.1983 34.1713C52.6468 26.8105 62.1696 20.8451 73.1511 16.0515ZM249.504 55.1847C247.982 54.5921 245.876 55.4397 245.215 56.4913C244.609 57.4604 245.134 59.8681 246.356 60.5912C264.262 71.1805 281.328 81.9404 298.336 93.9205L329.401 118.067C360.89 144.562 387.858 175.356 408.807 210.836C427.051 241.74 440.919 279.207 438.698 315.847C437.568 334.468 431.257 351.421 419.65 366.716C433.389 364.548 445.409 359.583 456.073 351.232L458.06 349.552C467.752 341.009 473.694 330.462 476.769 318.16C482.157 293.134 474.082 266.201 463.234 243.738C456.004 228.767 448.165 214.671 437.87 201.702L414.023 171.656C389.834 144.47 363.032 120.063 333.068 99.0095C307.154 80.8032 279.039 66.6706 249.504 55.1847Z"
      />
    </svg>
    """
  end

  defp partner_mark(%{id: "tempo"} = assigns) do
    ~H"""
    <svg class="cloak-ecosystem__mark" viewBox="0 0 730 750" aria-hidden="true" focusable="false">
      <path fill="currentColor" d="M258 750L447 170L677 170L730 0L53 0L0 170L243 170L53 750Z" />
    </svg>
    """
  end

  defp partner_mark(%{id: "venice"} = assigns) do
    ~H"""
    <svg class="cloak-ecosystem__mark" viewBox="0 0 79 89" aria-hidden="true" focusable="false">
      <path
        fill="currentColor"
        fill-rule="evenodd"
        d="M25.5614 59.6096C24.1058 58.5274 22.3489 57.6207 20.4061 57.0699C18.4633 56.5191 16.3346 56.3243 14.2531 56.5552C12.1716 56.7861 10.1374 57.4427 8.36251 58.4059C6.58769 59.369 5.07223 60.6388 3.88911 62.0137C2.70275 63.3858 1.66918 65.0712 0.976934 66.9682C0.284683 68.8652 -0.066254 70.9738 0.0108757 73.0666C0.0879638 75.1594 0.59312 77.2365 1.42305 79.0774C2.25301 80.9183 3.40779 82.5231 4.69195 83.8042C5.97303 85.0883 7.57779 86.2431 9.4187 87.0731C11.2596 87.903 13.3367 88.4081 15.4295 88.4852C17.5223 88.5624 19.6309 88.2114 21.5279 87.5192C23.4249 86.8269 25.1103 85.7934 26.4824 84.607C27.8573 83.4239 29.1271 81.9084 30.0903 80.1336C31.0534 78.3587 31.71 76.3245 31.9409 74.243C32.1718 72.1615 31.977 70.0328 31.4262 68.09C30.8755 66.1472 29.9687 64.3904 28.8865 62.9347L32.4611 59.3601L35.063 61.962H36.5408L38.3244 60.1784V58.7006L35.7225 56.0987L39.5 52.3212L43.2775 56.0987L40.6756 58.7006V60.1784L42.4592 61.962H43.937L46.5389 59.3601L50.1135 62.9347C49.0313 64.3904 48.1245 66.1472 47.5738 68.09C47.023 70.0328 46.8282 72.1615 47.0591 74.243C47.29 76.3245 47.9466 78.3587 48.9097 80.1336C49.8729 81.9084 51.1427 83.4239 52.5176 84.607C53.8897 85.7934 55.5751 86.8269 57.4721 87.5192C59.3691 88.2114 61.4777 88.5624 63.5705 88.4852C65.6633 88.4081 67.7403 87.903 69.5813 87.0731C71.4222 86.2431 73.027 85.0883 74.308 83.8042C75.5922 82.5231 76.747 80.9183 77.5769 79.0774C78.4069 77.2365 78.912 75.1594 78.9891 73.0666C79.0663 70.9738 78.7153 68.8652 78.0231 66.9682C77.3308 65.0712 76.2972 63.3858 75.1109 62.0137C73.9278 60.6388 72.4123 59.369 70.6374 58.4059C68.8626 57.4427 66.8284 56.7861 64.7469 56.5552C62.6654 56.3243 60.5367 56.5191 58.5939 57.0699C56.6511 57.6207 54.8942 58.5274 53.4386 59.6096L49.9305 56.0959L52.531 53.4954V52.0176L50.6837 50.1703H49.2059L46.604 52.7722L42.8251 48.9961L62.6362 29.185L70.6558 37.2045V28.8603H79L70.9804 20.8408L79 12.8212V11.3434L77.1527 9.49612H75.6749L39.5 45.671L3.32508 9.49612H1.84728L0 11.3434V12.8212L8.01957 20.8408L0 28.8603H8.34422V37.2045L16.3637 29.185L36.1749 48.9961L32.396 52.7722L29.7941 50.1703H28.3163L26.469 52.0176V53.4954L29.0695 56.0959L25.5614 59.6096ZM57.7097 77.9616C56.894 79.6349 57.0634 81.9536 58.1137 83.4906C59.0787 85.0824 61.1198 86.1956 62.9806 86.1449C64.8415 86.1956 66.8826 85.0824 67.8476 83.4906C68.8979 81.9536 69.0674 79.6349 68.2516 77.9616L68.4548 77.7428C70.1279 78.5629 72.4501 78.3968 73.9895 77.3469C75.584 76.3828 76.6997 74.3394 76.6488 72.4767C76.6997 70.6141 75.584 68.5708 73.9895 67.6066C72.4501 66.5567 70.1279 66.3906 68.4548 67.2107L68.2516 66.992C69.0674 65.3187 68.8979 62.9999 67.8476 61.463C66.8826 59.8711 64.8415 58.7579 62.9806 58.8087C61.1198 58.7579 59.0787 59.8711 58.1137 61.463C57.0634 62.9999 56.894 65.3187 57.7097 66.992L57.5066 67.2107C55.8334 66.3906 53.5112 66.5567 51.9718 67.6066C50.3773 68.5708 49.2616 70.6141 49.3126 72.4767C49.2616 74.3394 50.3773 76.3828 51.9718 77.3469C53.5112 78.3968 55.8334 78.5629 57.5066 77.7428L57.7097 77.9616ZM20.8855 83.4906C21.9358 81.9536 22.1052 79.6349 21.2895 77.9616L21.4927 77.7428C23.1658 78.5629 25.488 78.3968 27.0274 77.3469C28.6219 76.3828 29.7376 74.3394 29.6867 72.4767C29.7376 70.6141 28.6219 68.5708 27.0274 67.6066C25.488 66.5567 23.1658 66.3906 21.4927 67.2107L21.2895 66.992C22.1052 65.3187 21.9358 62.9999 20.8855 61.463C19.9205 59.8711 17.8794 58.7579 16.0185 58.8087C14.1577 58.7579 12.1166 59.8711 11.1516 61.463C10.1013 62.9999 9.93188 65.3187 10.7476 66.992L10.5445 67.2107C8.87131 66.3906 6.54913 66.5567 5.00974 67.6066C3.41523 68.5708 2.29949 70.6141 2.35045 72.4767C2.29949 74.3394 3.41523 76.3828 5.00974 77.3469C6.54913 78.3968 8.87131 78.5629 10.5445 77.7428L10.7476 77.9616C9.93188 79.6349 10.1013 81.9536 11.1516 83.4906C12.1166 85.0824 14.1577 86.1956 16.0185 86.1449C17.8794 86.1956 19.9205 85.0824 20.8855 83.4906Z"
      />
      <path
        fill="currentColor"
        fill-rule="evenodd"
        d="M39.4736 9.49609L48.9698 0L53.6721 4.70237V20.5533L40.6492 33.5761H38.2981L25.2751 20.5533V4.70237L29.9775 0L39.4736 9.49609ZM29.9776 3.32509L38.2981 11.6456V26.926L29.9776 18.6055V3.32509ZM40.6496 11.6456L48.9702 3.32509V18.6055L40.6496 26.926V11.6456Z"
      />
    </svg>
    """
  end

  defp partner_mark(%{id: "base"} = assigns) do
    ~H"""
    <svg class="cloak-ecosystem__mark" viewBox="0 0 111 111" aria-hidden="true" focusable="false">
      <path
        fill="currentColor"
        d="M54.921 110.034C85.359 110.034 110.034 85.402 110.034 55.017C110.034 24.6319 85.359 0 54.921 0C26.0432 0 2.35281 22.1714 0 50.3923H72.8467V59.6416H0C2.35281 87.8625 26.0432 110.034 54.921 110.034Z"
      />
    </svg>
    """
  end

  defp partner_mark(%{id: "eigenlayer"} = assigns) do
    ~H"""
    <svg class="cloak-ecosystem__mark" viewBox="0 0 166 191" aria-hidden="true" focusable="false">
      <path
        fill="currentColor"
        d="M94.8571 95.5122H71.1433V143.254H47.4237V0H0V191H142.286V143.254H94.8571V95.5122Z"
      />
      <path fill="currentColor" d="M166 0H142.291V47.7512H166V0Z" />
      <path
        fill="currentColor"
        d="M118.573 0L72.106 0.00501858V23.8781H94.8584L94.8571 95.5122L142.287 95.4878L142.291 47.7512L118.573 47.7362V0Z"
      />
    </svg>
    """
  end

  defp partner_mark(%{id: "ethereum"} = assigns) do
    ~H"""
    <svg class="cloak-ecosystem__mark" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <path fill="currentColor" d="M12 2.2 5.8 12.3 12 16l6.2-3.7L12 2.2Z" />
      <path fill="currentColor" opacity="0.65" d="M12 17.5 5.8 13.8 12 21.8l6.2-8L12 17.5Z" />
    </svg>
    """
  end

  defp partner_mark(assigns) do
    ~H"""
    <svg class="cloak-ecosystem__mark" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <circle cx="12" cy="12" r="7" fill="currentColor" opacity="0.7" />
    </svg>
    """
  end

  attr :id, :string, required: true

  defp integration_mark(%{id: "thinking-machines"} = assigns) do
    ~H"""
    <.partner_mark id="thinking-machines" />
    """
  end

  defp integration_mark(%{id: "qwen"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <path
        fill="currentColor"
        d="M19.713 2.825H13.806C13.806 2.574 13.74 2.322 13.61 2.097L12.819 0.728C12.558 0.278 12.079 0.001 11.559 0H9.979C9.459 0 8.979 0.275 8.719 0.728L6.299 4.918C6.039 5.367 6.039 5.922 6.299 6.371L7.09 7.741C7.35 8.189 7.83 8.468 8.35 8.468H19.71C20.23 8.468 20.71 8.193 20.97 7.74L21.76 6.37C22.019 5.921 22.019 5.368 21.76 4.919L20.97 3.549C20.709 3.099 20.23 2.822 19.71 2.821Z"
      />
      <path
        fill="currentColor"
        d="M0.195 9.905L3.146 15.02C2.926 15.148 2.743 15.331 2.615 15.551L1.824 16.921C1.564 17.37 1.564 17.924 1.824 18.373L2.614 19.743C2.874 20.191 3.354 20.47 3.874 20.47H8.714C9.234 20.47 9.714 20.195 9.974 19.742L10.764 18.372C11.023 17.923 11.023 17.37 10.764 16.921L5.086 7.083C4.825 6.633 4.346 6.356 3.826 6.355H2.246C1.726 6.355 1.246 6.631 0.986 7.083L0.196 8.453C-0.064 8.902 -0.064 9.456 0.196 9.905Z"
      />
      <path
        fill="currentColor"
        d="M16.084 23.272L19.035 18.157C19.252 18.282 19.504 18.353 19.763 18.353H21.345C21.865 18.353 22.345 18.078 22.605 17.625L23.395 16.255C23.654 15.806 23.654 15.253 23.395 14.804L20.975 10.613C20.715 10.164 20.235 9.887 19.716 9.885H18.134C17.614 9.885 17.134 10.161 16.875 10.613L11.197 20.451C10.937 20.9 10.937 21.454 11.197 21.903L11.987 23.273C12.247 23.721 12.727 24 13.247 24H14.829C15.349 24 15.829 23.725 16.089 23.272Z"
      />
    </svg>
    """
  end

  defp integration_mark(%{id: "apple"} = assigns) do
    ~H"""
    <.apple_mark />
    """
  end

  defp integration_mark(%{id: "llama-cpp"} = assigns) do
    ~H"""
    <svg
      class="cloak-ig-mark"
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      stroke-width="1.8"
      stroke-linecap="round"
      stroke-linejoin="round"
      aria-hidden="true"
      focusable="false"
    >
      <rect x="3" y="4" width="18" height="16" rx="3" />
      <path d="M7.5 9.5 10.5 12l-3 2.5" />
      <path d="M13 14.5h3.5" />
    </svg>
    """
  end

  defp integration_mark(%{id: "ollama"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <path
        fill="currentColor"
        d="M16.361 10.26a.894.894 0 0 0-.558.47l-.072.148.001.207c0 .193.004.217.059.353.076.193.152.312.291.448.24.238.51.3.872.205a.86.86 0 0 0 .517-.436.752.752 0 0 0 .08-.498c-.064-.453-.33-.782-.724-.897a1.06 1.06 0 0 0-.466 0zm-9.203.005c-.305.096-.533.32-.65.639a1.187 1.187 0 0 0-.06.52c.057.309.31.59.598.667.362.095.632.033.872-.205.14-.136.215-.255.291-.448.055-.136.059-.16.059-.353l.001-.207-.072-.148a.894.894 0 0 0-.565-.472 1.02 1.02 0 0 0-.474.007Zm4.184 2c-.131.071-.223.25-.195.383.031.143.157.288.353.407.105.063.112.072.117.136.004.038-.01.146-.029.243-.02.094-.036.194-.036.222.002.074.07.195.143.253.064.052.076.054.255.059.164.005.198.001.264-.03.169-.082.212-.234.15-.525-.052-.243-.042-.28.087-.355.137-.08.281-.219.324-.314a.365.365 0 0 0-.175-.48.394.394 0 0 0-.181-.033c-.126 0-.207.03-.355.124l-.085.053-.053-.032c-.219-.13-.259-.145-.391-.143a.396.396 0 0 0-.193.032zm.39-2.195c-.373.036-.475.05-.654.086-.291.06-.68.195-.951.328-.94.46-1.589 1.226-1.787 2.114-.04.176-.045.234-.045.53 0 .294.005.357.043.524.264 1.16 1.332 2.017 2.714 2.173.3.033 1.596.033 1.896 0 1.11-.125 2.064-.727 2.493-1.571.114-.226.169-.372.22-.602.039-.167.044-.23.044-.523 0-.297-.005-.355-.045-.531-.288-1.29-1.539-2.304-3.072-2.497a6.873 6.873 0 0 0-.855-.031zm.645.937a3.283 3.283 0 0 1 1.44.514c.223.148.537.458.671.662.166.251.26.508.303.82.02.143.01.251-.043.482-.08.345-.332.705-.672.957a3.115 3.115 0 0 1-.689.348c-.382.122-.632.144-1.525.138-.582-.006-.686-.01-.853-.042-.57-.107-1.022-.334-1.35-.68-.264-.28-.385-.535-.45-.946-.03-.192.025-.509.137-.776.136-.326.488-.73.836-.963.403-.269.934-.46 1.422-.512.187-.02.586-.02.773-.002zm-5.503-11a1.653 1.653 0 0 0-.683.298C5.617.74 5.173 1.666 4.985 2.819c-.07.436-.119 1.04-.119 1.503 0 .544.064 1.24.155 1.721.02.107.031.202.023.208a8.12 8.12 0 0 1-.187.152 5.324 5.324 0 0 0-.949 1.02 5.49 5.49 0 0 0-.94 2.339 6.625 6.625 0 0 0-.023 1.357c.091.78.325 1.438.727 2.04l.13.195-.037.064c-.269.452-.498 1.105-.605 1.732-.084.496-.095.629-.095 1.294 0 .67.009.803.088 1.266.095.555.288 1.143.503 1.534.071.128.243.393.264.407.007.003-.014.067-.046.141a7.405 7.405 0 0 0-.548 1.873c-.062.417-.071.552-.071.991 0 .56.031.832.148 1.279L3.42 24h1.478l-.05-.091c-.297-.552-.325-1.575-.068-2.597.117-.472.25-.819.498-1.296l.148-.29v-.177c0-.165-.003-.184-.057-.293a.915.915 0 0 0-.194-.25 1.74 1.74 0 0 1-.385-.543c-.424-.92-.506-2.286-.208-3.451.124-.486.329-.918.544-1.154a.787.787 0 0 0 .223-.531c0-.195-.07-.355-.224-.522a3.136 3.136 0 0 1-.817-1.729c-.14-.96.114-2.005.69-2.834.563-.814 1.353-1.336 2.237-1.475.199-.033.57-.028.776.01.226.04.367.028.512-.041.179-.085.268-.19.374-.431.093-.215.165-.333.36-.576.234-.29.46-.489.822-.729.413-.27.884-.467 1.352-.561.17-.035.25-.04.569-.04.319 0 .398.005.569.04a4.07 4.07 0 0 1 1.914.997c.117.109.398.457.488.602.034.057.095.177.132.267.105.241.195.346.374.43.14.068.286.082.503.045.343-.058.607-.053.943.016 1.144.23 2.14 1.173 2.581 2.437.385 1.108.276 2.267-.296 3.153-.097.15-.193.27-.333.419-.301.322-.301.722-.001 1.053.493.539.801 1.866.708 3.036-.062.772-.26 1.463-.533 1.854a2.096 2.096 0 0 1-.224.258.916.916 0 0 0-.194.25c-.054.109-.057.128-.057.293v.178l.148.29c.248.476.38.823.498 1.295.253 1.008.231 2.01-.059 2.581a.845.845 0 0 0-.044.098c0 .006.329.009.732.009h.73l.02-.074.036-.134c.019-.076.057-.3.088-.516.029-.217.029-1.016 0-1.258-.11-.875-.295-1.57-.597-2.226-.032-.074-.053-.138-.046-.141.008-.005.057-.074.108-.152.376-.569.607-1.284.724-2.228.031-.26.031-1.378 0-1.628-.083-.645-.182-1.082-.348-1.525a6.083 6.083 0 0 0-.329-.7l-.038-.064.131-.194c.402-.604.636-1.262.727-2.04a6.625 6.625 0 0 0-.024-1.358 5.512 5.512 0 0 0-.939-2.339 5.325 5.325 0 0 0-.95-1.02 8.097 8.097 0 0 1-.186-.152.692.692 0 0 1 .023-.208c.208-1.087.201-2.443-.017-3.503-.19-.924-.535-1.658-.98-2.082-.354-.338-.716-.482-1.15-.455-.996.059-1.8 1.205-2.116 3.01a6.805 6.805 0 0 0-.097.726c0 .036-.007.066-.015.066a.96.96 0 0 1-.149-.078A4.857 4.857 0 0 0 12 3.03c-.832 0-1.687.243-2.456.698a.958.958 0 0 1-.148.078c-.008 0-.015-.03-.015-.066a6.71 6.71 0 0 0-.097-.725C8.997 1.392 8.337.319 7.46.048a2.096 2.096 0 0 0-.585-.041Zm.293 1.402c.248.197.523.759.682 1.388.03.113.06.244.069.292.007.047.026.152.041.233.067.365.098.76.102 1.24l.002.475-.12.175-.118.178h-.278c-.324 0-.646.041-.954.124l-.238.06c-.033.007-.038-.003-.057-.144a8.438 8.438 0 0 1 .016-2.323c.124-.788.413-1.501.696-1.711.067-.05.079-.049.157.013zm9.825-.012c.17.126.358.46.498.888.28.854.36 2.028.212 3.145-.019.14-.024.151-.057.144l-.238-.06a3.693 3.693 0 0 0-.954-.124h-.278l-.119-.178-.119-.175.002-.474c.004-.669.066-1.19.214-1.772.157-.623.434-1.185.68-1.382.078-.062.09-.063.159-.012z"
      />
    </svg>
    """
  end

  defp integration_mark(%{id: "lm-studio"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <path
        fill="currentColor"
        d="M14.025 0c3.492 0 5.237 0 6.571.68a6.24 6.24 0 0 1 2.725 2.724C24 4.738 24 6.484 24 9.975v4.05c0 3.492 0 5.237-.68 6.571a6.24 6.24 0 0 1-2.724 2.725c-1.334.679-3.08.679-6.571.679h-4.05c-3.492 0-5.237 0-6.571-.68A6.24 6.24 0 0 1 .68 20.597C0 19.262 0 17.516 0 14.025v-4.05c0-3.492 0-5.237.68-6.571A6.23 6.23 0 0 1 3.404.68C4.738 0 6.484 0 9.975 0zM7.688 16.313a1.313 1.313 0 0 0 0 2.625h11.625a1.313 1.313 0 0 0 0-2.625zm-3-3.75a1.313 1.313 0 0 0 0 2.624h11.625a1.313 1.313 0 0 0 0-2.624zm3-3.75a1.313 1.313 0 0 0 0 2.624h11.625a1.313 1.313 0 0 0 0-2.624zm-3-3.75a1.313 1.313 0 0 0 0 2.625h11.625a1.313 1.313 0 0 0 0-2.625z"
      />
    </svg>
    """
  end

  defp integration_mark(%{id: "zkapi"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <circle cx="12" cy="12" r="10" fill="none" stroke="currentColor" stroke-width="1.6" />
      <path fill="currentColor" d="M12 5.4 7.8 12.2 12 14.7l4.2-2.5L12 5.4Z" />
      <path fill="currentColor" opacity="0.65" d="M12 15.8 7.8 13.3 12 18.7l4.2-5.4L12 15.8Z" />
    </svg>
    """
  end

  defp integration_mark(%{id: "near"} = assigns) do
    ~H"""
    <.partner_mark id="near" />
    """
  end

  defp integration_mark(%{id: "venice"} = assigns) do
    ~H"""
    <.partner_mark id="venice" />
    """
  end

  defp integration_mark(%{id: "chutes"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 62 41" aria-hidden="true" focusable="false">
      <path
        fill="currentColor"
        fill-rule="evenodd"
        d="M38.01 39.6943C37.1263 41.1364 35.2525 41.4057 34.0442 40.2642L28.6738 35.1904C27.4656 34.049 27.4843 32.0273 28.7133 30.9115L34.1258 25.9979C40.1431 20.5352 48.069 18.406 55.6129 20.2255L59.6853 21.2078C59.8306 21.2428 59.9654 21.3165 60.0771 21.422C60.6663 21.9787 60.3364 23.0194 59.552 23.078L59.465 23.0845C52.0153 23.6409 45.1812 27.9913 40.9759 34.8542L38.01 39.6943Z"
      />
      <path
        fill="currentColor"
        fill-rule="evenodd"
        d="M15.296 36.5912C14.1726 37.8368 12.2763 37.7221 11.2913 36.349L0.547139 21.3709C-0.432786 20.0048 -0.0547272 18.0273 1.34794 17.1822L22.7709 4.27482C29.6029 0.158495 37.7319 -0.277291 44.8086 3.0934L60.3492 10.4956C60.5897 10.6101 60.7997 10.7872 60.9599 11.0106C61.8149 12.2025 60.8991 13.9056 59.5058 13.7148L50.2478 12.4467C42.8554 11.4342 35.4143 14.2848 30.1165 20.1587L15.296 36.5912Z"
      />
    </svg>
    """
  end

  defp integration_mark(%{id: "orbio"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <circle cx="12" cy="12" r="9" fill="none" stroke="currentColor" stroke-width="2.2" />
      <circle cx="12" cy="12" r="3.6" fill="currentColor" />
    </svg>
    """
  end

  defp integration_mark(%{id: "opengradient"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <path
        fill="currentColor"
        fill-rule="evenodd"
        d="M12 2.4 4.2 5.6v5.7c0 4.9 3.3 9.1 7.8 10.3 4.5-1.2 7.8-5.4 7.8-10.3V5.6L12 2.4Zm3.7 7.4a.95.95 0 0 0-1.36-1.32l-3.28 3.38-1.4-1.42a.95.95 0 1 0-1.35 1.34l2.08 2.1a.95.95 0 0 0 1.36 0l3.95-4.08Z"
      />
    </svg>
    """
  end

  defp integration_mark(%{id: "boundless"} = assigns) do
    ~H"""
    <.partner_mark id="boundless" />
    """
  end

  defp integration_mark(%{id: "surplus"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <path
        fill="currentColor"
        fill-rule="evenodd"
        d="M9.2 2H20.8C21.5 2 21.8 2.8 21.3 3.3L14.2 10.2H18.4C20.5 10.2 22 11.8 22 13.9C22 15 21.5 16.1 20.7 16.9L15.4 22H3.2C2.5 22 2.2 21.2 2.7 20.7L9.8 13.8H5.6C3.5 13.8 2 12.2 2 10.1C2 9 2.5 7.9 3.3 7.1L9.2 2ZM10.7 8.4V10.7H8.4V13.3H10.7V15.6H13.3V13.3H15.6V10.7H13.3V8.4H10.7Z"
      />
    </svg>
    """
  end

  defp integration_mark(%{id: "engy"} = assigns) do
    ~H"""
    <svg
      class="cloak-ig-mark cloak-ig-mark--engy"
      viewBox="0 0 1024 1024"
      aria-hidden="true"
      focusable="false"
    >
      <rect x="205" y="246" width="472" height="132" rx="66" fill="currentColor" />
      <rect x="347" y="444" width="472" height="134" rx="67" fill="currentColor" />
      <rect x="205" y="647" width="472" height="132" rx="66" fill="currentColor" />
    </svg>
    """
  end

  defp integration_mark(%{id: "openrouter"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="19.82 17.2 366 259" aria-hidden="true" focusable="false">
      <path
        fill="currentColor"
        fill-rule="evenodd"
        d="M303.95 17.2C346.74 17.2 381.44 51.89 381.44 94.69C381.44 137.48 346.74 172.18 303.95 172.18L380.81 249.04C390.57 258.8 383.66 275.5 369.85 275.5H148.97C77.64 275.5 19.82 217.68 19.82 146.35C19.82 75.02 77.64 17.2 148.97 17.2H303.95ZM148.97 68.86C106.17 68.86 71.48 103.55 71.48 146.35C71.48 189.14 106.17 223.84 148.97 223.84C191.76 223.84 226.46 189.14 226.46 146.35C226.46 103.55 191.76 68.86 148.97 68.86Z"
      />
    </svg>
    """
  end

  defp integration_mark(%{id: "prime"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 33 21" aria-hidden="true" focusable="false">
      <path
        fill="currentColor"
        fill-rule="evenodd"
        d="M22.83 9.55C22.8 9.55 22.75 9.56 22.69 9.56L22.69 9.55C22.53 9.59 22.33 9.57 22.12 9.56C21.51 9.52 20.87 9.48 21.08 10.72C21.13 11 20.8 11.07 20.58 11.08C19.95 11.11 19.32 11.13 18.69 11.11C18.57 11.11 18.45 11.01 18.34 10.92L18.29 10.87C18.27 10.86 18.34 10.65 18.38 10.65C18.99 10.61 19.21 10.2 19.43 9.78C19.55 9.58 19.66 9.37 19.82 9.21C21.27 7.77 22.76 6.35 24.46 5.19C24.62 5.08 24.82 4.97 24.96 5.17C25.07 5.32 24.97 5.41 24.87 5.5L24.75 5.62C24.65 5.78 24.46 5.9 24.28 6.02C23.93 6.26 23.58 6.49 23.84 7.04C24.06 7.51 23.86 7.6 23.55 7.73L23.13 7.89C22.84 8 22.55 8.1 22.29 8.26C22.03 8.42 21.91 8.73 22.33 8.91C23.26 9.3 25.68 8.67 26.15 7.8C26.59 6.98 27.24 6.37 27.9 5.77L28.97 4.71C29.68 3.9 30.51 3.19 31.35 2.49L32.58 1.42C32.88 1.15 33 0.79 32.77 0.39C32.53 0 32.13 -0.05 31.76 0.04C29.3 0.62 26.92 1.4 24.8 2.86C21.43 5.19 18.05 7.51 14.64 9.8C13.48 10.57 12.77 10.19 12.39 8.85C11.52 5.85 10.26 3.24 6.64 2.84C5.31 2.69 4.34 3.52 4.53 4.83C4.63 5.5 4.54 6.13 4.22 6.76L4 7.17C3.51 8.13 3.01 9.1 2.7 10.11L2.62 10.38C2.34 11.22 1.99 12.28 3.66 12.33C3.73 12.34 3.86 12.51 3.85 12.57C3.81 12.73 3.74 12.91 3.62 12.99C2.01 14.18 0.69 15.61 0.13 17.55C-0.16 18.53 0.03 19.54 0.86 20.3C1.46 20.84 2.23 21.16 2.9 20.7C3.51 20.29 4.18 20.01 4.85 19.73C5.44 19.48 6.02 19.24 6.57 18.9L7.02 18.67C7.47 18.46 7.93 18.25 7.85 17.86C7.72 17.25 7.08 16.68 6.54 16.24C6.01 15.8 4.66 12.84 4.82 12.13C5.04 11.14 5.55 10.28 6.06 9.42C6.49 8.68 6.93 7.95 7.19 7.13C7.3 6.79 7.71 6.6 8.1 6.74C8.37 6.83 8.33 7.08 8.29 7.31L7.81 9.98L7.57 11.31C7.52 11.59 7.61 11.82 7.9 11.88C8.47 11.99 8.45 12.24 8.2 12.68C7.93 13.15 7.89 13.71 8.19 14.14C8.5 14.57 9.01 14.66 9.52 14.4C9.84 14.24 10.1 14.39 10.09 14.71C10.07 16.45 10.8 16.06 11.68 15.3L12.04 15.13L12.29 15.04C13.95 14.45 15.61 13.86 16.55 12.16C16.63 12.03 16.86 11.96 17.08 11.9C18.16 11.61 19.25 11.61 20.35 11.6C21.17 11.6 21.99 11.6 22.81 11.47C23.61 11.35 24.48 10.88 24.49 10.11C24.49 9.48 24.02 9.52 23.54 9.56C23.33 9.58 23.13 9.59 22.96 9.56L22.83 9.55Z"
      />
      <path
        fill="currentColor"
        fill-rule="evenodd"
        d="M10.21 18.29C10.01 19.62 10.51 20.75 12.58 20.73C14.35 20.66 16.35 19.59 18.3 18.22C19.59 17.32 20.7 16.37 21.43 14.96C21.96 13.93 21.68 13.1 20.88 12.37C20.53 12.05 20.19 12.02 19.8 12.4C18.39 13.78 16.64 14.53 14.85 15.28C14.39 15.47 13.87 15.57 13.35 15.67C11.95 15.92 10.52 16.19 10.21 18.29Z"
      />
    </svg>
    """
  end

  defp integration_mark(%{id: "deepinfra"} = assigns) do
    ~H"""
    <svg
      class="cloak-ig-mark cloak-ig-mark--deepinfra"
      viewBox="0 0 24 24"
      aria-hidden="true"
      focusable="false"
    >
      <g stroke="currentColor" stroke-width="1.6" stroke-linecap="round" opacity="0.82">
        <line x1="6.2" y1="5.3" x2="9.8" y2="4.0" />
        <line x1="6.2" y1="7.1" x2="9.8" y2="8.3" />
        <line x1="6.2" y1="11.1" x2="9.8" y2="9.9" />
        <line x1="6.2" y1="12.9" x2="9.8" y2="14.1" />
        <line x1="6.2" y1="16.9" x2="9.8" y2="15.7" />
        <line x1="6.2" y1="18.7" x2="9.8" y2="19.9" />
        <line x1="14.2" y1="4.0" x2="17.8" y2="5.3" />
        <line x1="14.2" y1="8.3" x2="17.8" y2="7.1" />
        <line x1="14.2" y1="9.9" x2="17.8" y2="11.1" />
        <line x1="14.2" y1="14.1" x2="17.8" y2="12.9" />
        <line x1="14.2" y1="15.7" x2="17.8" y2="16.9" />
        <line x1="14.2" y1="19.9" x2="17.8" y2="18.7" />
      </g>
      <g fill="currentColor">
        <circle cx="4.2" cy="6.2" r="2.05" />
        <circle cx="4.2" cy="12" r="2.05" />
        <circle cx="4.2" cy="17.8" r="2.05" />
        <circle cx="12" cy="3.2" r="2.05" />
        <circle cx="12" cy="9.1" r="2.05" />
        <circle cx="12" cy="14.9" r="2.05" />
        <circle cx="12" cy="20.8" r="2.05" />
        <circle cx="19.8" cy="6.2" r="2.05" />
        <circle cx="19.8" cy="12" r="2.05" />
        <circle cx="19.8" cy="17.8" r="2.05" />
      </g>
    </svg>
    """
  end

  defp integration_mark(%{id: "akashml"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 16 16" aria-hidden="true" focusable="false">
      <path
        fill="currentColor"
        d="M8.26 13C8.43 13 8.57 12.86 8.57 12.69V5.45C8.57 5.08 8.51 4.74 8.38 4.44C8.25 4.14 8.07 3.88 7.84 3.67C7.62 3.45 7.35 3.29 7.04 3.17C6.73 3.06 6.39 3 6.03 3C5.54 3 5.09 3.14 4.68 3.41C4.28 3.68 3.99 4.06 3.82 4.55L1.02 12.47C0.93 12.73 1.12 13 1.39 13H2.51C2.68 13 2.83 12.89 2.88 12.73L5.39 5.39C5.46 5.19 5.54 5.03 5.62 4.92C5.71 4.81 5.83 4.75 5.99 4.75C6.48 4.75 6.73 5.04 6.73 5.62V12.69C6.73 12.86 6.87 13 7.04 13H8.26Z"
      />
      <path
        fill="currentColor"
        d="M13.19 7.54C13.26 7.33 13.58 7.35 13.62 7.58L13.62 7.61C13.76 8.42 14.4 9.06 15.21 9.2L15.28 9.21C15.47 9.28 15.47 9.56 15.28 9.63L15.21 9.65C14.45 9.78 13.84 10.35 13.65 11.09L13.62 11.27C13.58 11.5 13.27 11.51 13.19 11.31L13.17 11.24C13.15 11.1 13.11 10.91 12.99 10.71C12.87 10.52 12.67 10.32 12.31 10.17C11.9 10 11.26 9.88 10.42 9.8C9.58 9.73 8.53 9.69 7.33 9.69H5C4.83 9.69 4.7 9.57 4.7 9.43C4.71 9.3 4.82 9.18 5.03 9.18H7.33C8.68 9.18 9.78 9.13 10.64 9.04C11.5 8.94 12.12 8.79 12.49 8.59C13.01 8.31 13.13 7.85 13.17 7.61L13.19 7.54Z"
      />
    </svg>
    """
  end

  defp integration_mark(%{id: "darkbloom"} = assigns) do
    ~H"""
    <svg
      class="cloak-ig-mark cloak-ig-mark--darkbloom"
      viewBox="0 0 166 191"
      aria-hidden="true"
      focusable="false"
    >
      <path
        fill="currentColor"
        d="M94.8571 95.5122H71.1433V143.254H47.4237V0H0V191H142.286V143.254H94.8571V95.5122Z"
      />
      <path fill="currentColor" d="M166 0H142.291V47.7512H166V0Z" />
      <path
        fill="currentColor"
        d="M118.573 0L72.106 0.00501858V23.8781H94.8584L94.8571 95.5122L142.287 95.4878L142.291 47.7512L118.573 47.7362V0Z"
      />
    </svg>
    """
  end

  defp integration_mark(%{id: "taskmarket"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 612 612" aria-hidden="true" focusable="false">
      <g fill="currentColor">
        <rect x="0" y="0" width="100" height="100" rx="20" />
        <rect x="128" y="0" width="100" height="100" rx="20" />
        <rect x="0" y="128" width="100" height="100" rx="20" />
        <rect x="128" y="128" width="100" height="100" rx="20" />
        <rect x="256" y="128" width="100" height="100" rx="20" />
        <rect x="128" y="256" width="100" height="100" rx="20" />
        <rect x="256" y="384" width="100" height="100" rx="20" />
        <rect x="384" y="384" width="100" height="100" rx="20" />
        <rect x="512" y="384" width="100" height="100" rx="20" />
        <rect x="384" y="512" width="100" height="100" rx="20" />
        <rect x="512" y="512" width="100" height="100" rx="20" />
      </g>
      <g fill="none" stroke="currentColor" stroke-width="18" opacity="0.34">
        <rect x="265" y="9" width="82" height="82" rx="16" />
        <rect x="393" y="9" width="82" height="82" rx="16" />
        <rect x="521" y="9" width="82" height="82" rx="16" />
        <rect x="393" y="137" width="82" height="82" rx="16" />
        <rect x="521" y="137" width="82" height="82" rx="16" />
        <rect x="9" y="265" width="82" height="82" rx="16" />
        <rect x="265" y="265" width="82" height="82" rx="16" />
        <rect x="393" y="265" width="82" height="82" rx="16" />
        <rect x="521" y="265" width="82" height="82" rx="16" />
        <rect x="9" y="393" width="82" height="82" rx="16" />
        <rect x="137" y="393" width="82" height="82" rx="16" />
        <rect x="9" y="521" width="82" height="82" rx="16" />
        <rect x="137" y="521" width="82" height="82" rx="16" />
        <rect x="265" y="521" width="82" height="82" rx="16" />
      </g>
    </svg>
    """
  end

  defp integration_mark(%{id: "antseed"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 30.4 30.4" aria-hidden="true" focusable="false">
      <g fill="currentColor">
        <path d="M10.5752 5.12884C11.0999 5.12884 11.5252 4.7035 11.5252 4.17882C11.5252 3.65414 11.0999 3.22881 10.5752 3.22881C10.0505 3.22881 9.62517 3.65414 9.62517 4.17882C9.62517 4.7035 10.0505 5.12884 10.5752 5.12884Z" />
        <path d="M19.6961 5.12903C20.2207 5.12903 20.6461 4.7037 20.6461 4.17902C20.6461 3.65434 20.2207 3.229 19.6961 3.229C19.1714 3.229 18.7461 3.65434 18.7461 4.17902C18.7461 4.7037 19.1714 5.12903 19.6961 5.12903Z" />
        <path d="M6.77423 11.2091C7.29891 11.2091 7.72424 10.7838 7.72424 10.2591C7.72424 9.73441 7.29891 9.30908 6.77423 9.30908C6.24955 9.30908 5.82422 9.73441 5.82422 10.2591C5.82422 10.7838 6.24955 11.2091 6.77423 11.2091Z" />
        <path d="M23.4949 11.2091C24.0195 11.2091 24.4449 10.7838 24.4449 10.2591C24.4449 9.73441 24.0195 9.30908 23.4949 9.30908C22.9702 9.30908 22.5449 9.73441 22.5449 10.2591C22.5449 10.7838 22.9702 11.2091 23.4949 11.2091Z" />
        <path d="M5.2547 18.049C5.77938 18.049 6.20471 17.6236 6.20471 17.0989C6.20471 16.5742 5.77938 16.1489 5.2547 16.1489C4.73002 16.1489 4.30469 16.5742 4.30469 17.0989C4.30469 17.6236 4.73002 18.049 5.2547 18.049Z" />
        <path d="M25.0145 18.049C25.539 18.049 25.9645 17.6236 25.9645 17.0989C25.9645 16.5742 25.539 16.1489 25.0145 16.1489C24.4898 16.1489 24.0645 16.5742 24.0645 17.0989C24.0645 17.6236 24.4898 18.049 25.0145 18.049Z" />
        <path d="M6.01447 25.649C6.53915 25.649 6.96448 25.2237 6.96448 24.699C6.96448 24.1743 6.53915 23.749 6.01447 23.749C5.48979 23.749 5.06445 24.1743 5.06445 24.699C5.06445 25.2237 5.48979 25.649 6.01447 25.649Z" />
        <path d="M24.2547 25.649C24.7793 25.649 25.2047 25.2237 25.2047 24.699C25.2047 24.1743 24.7793 23.749 24.2547 23.749C23.73 23.749 23.3047 24.1743 23.3047 24.699C23.3047 25.2237 23.73 25.649 24.2547 25.649Z" />
        <path d="M15.1344 12.349C16.1837 12.349 17.0345 11.4133 17.0345 10.259C17.0345 9.10469 16.1837 8.16895 15.1344 8.16895C14.0851 8.16895 13.2344 9.10469 13.2344 10.259C13.2344 11.4133 14.0851 12.349 15.1344 12.349Z" />
        <path d="M15.1346 18.6192C16.6037 18.6192 17.7948 17.2581 17.7948 15.5791C17.7948 13.9001 16.6037 12.5391 15.1346 12.5391C13.6655 12.5391 12.4746 13.9001 12.4746 15.5791C12.4746 17.2581 13.6655 18.6192 15.1346 18.6192Z" />
        <path d="M15.135 27.3592C17.0239 27.3592 18.5552 25.3175 18.5552 22.7991C18.5552 20.2806 17.0239 18.239 15.135 18.239C13.2462 18.239 11.715 20.2806 11.715 22.7991C11.715 25.3175 13.2462 27.3592 15.135 27.3592Z" />
        <path d="M10.4241 3.91428C10.5702 3.79471 10.7857 3.81608 10.9054 3.96214L14.3254 8.1422C14.445 8.28835 14.4236 8.50389 14.2776 8.62351C14.1314 8.74309 13.9159 8.72171 13.7962 8.57565L10.3762 4.39559C10.2566 4.24946 10.278 4.0339 10.4241 3.91428Z" />
        <path d="M19.4956 3.96204C19.6153 3.81599 19.8308 3.79461 19.977 3.91418C20.1231 4.0338 20.1444 4.24936 20.0249 4.39549L16.6049 8.57555C16.4852 8.72161 16.2697 8.743 16.1235 8.62342C15.9774 8.50379 15.9561 8.28825 16.0756 8.1421L19.4956 3.96204Z" />
        <path d="M6.53797 10.0989C6.62634 9.93198 6.83305 9.8684 6.99998 9.95677L13.4601 13.3768C13.627 13.4652 13.6906 13.6719 13.6022 13.8388C13.5138 14.0058 13.3071 14.0693 13.1402 13.981L6.68009 10.5609C6.51317 10.4725 6.44959 10.2658 6.53797 10.0989Z" />
        <path d="M23.3999 9.95683C23.5668 9.86845 23.7735 9.93203 23.8619 10.099C23.9503 10.2659 23.8866 10.4726 23.7197 10.561L17.2596 13.981C17.0928 14.0694 16.886 14.0058 16.7977 13.8389C16.7092 13.672 16.7728 13.4652 16.9398 13.3769L23.3999 9.95683Z" />
        <path d="M12.5052 15.9985C12.6929 15.9788 12.8613 16.1153 12.8811 16.3031C12.9007 16.4909 12.7642 16.6592 12.5764 16.6791L5.35632 17.4391C5.16855 17.4587 5.00016 17.3222 4.9804 17.1344C4.96073 16.9466 5.09729 16.7782 5.28507 16.7585L12.5052 15.9985Z" />
        <path d="M17.8954 15.9985L25.1155 16.7585C25.3033 16.7782 25.4398 16.9466 25.4202 17.1344C25.4005 17.3222 25.232 17.4587 25.0443 17.4391L17.8242 16.6791C17.6363 16.6592 17.4998 16.4909 17.5195 16.3031C17.5392 16.1153 17.7076 15.9788 17.8954 15.9985Z" />
        <path d="M12.7816 21.3464C12.9542 21.2698 13.1561 21.3475 13.2328 21.5201C13.3095 21.6927 13.2317 21.8947 13.0592 21.9713L6.21906 25.0113C6.04648 25.0881 5.84451 25.0103 5.76781 24.8377C5.69114 24.6651 5.76891 24.4632 5.94148 24.3864L12.7816 21.3464Z" />
        <path d="M17.1682 21.5201C17.2449 21.3475 17.447 21.2698 17.6195 21.3464L24.4596 24.3864C24.6321 24.4632 24.7099 24.6651 24.6333 24.8377C24.5565 25.0103 24.3545 25.0881 24.182 25.0113L17.3419 21.9713C17.1692 21.8947 17.0916 21.6927 17.1682 21.5201Z" />
      </g>
    </svg>
    """
  end

  defp integration_mark(%{id: "railgun"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 112.1 112.1" aria-hidden="true" focusable="false">
      <path
        fill="currentColor"
        d="M80.84,57.44c-1.77,2.36-4.72,4.13-9.15,5.17.44.59.89,1.18,1.03,1.48l10.19,13.29h-16.98c-1.77-3.25-4.72-7.82-8.71-13.73h-9.15v13.73h-14.76c.3-7.68.44-14.76.44-21.41s-.15-13.88-.44-21.41h27.61c8.42,0,14.32,1.33,17.57,3.84,3.4,2.51,5.02,6.05,5.02,10.48,0,3.25-.89,6.2-2.66,8.56ZM48.07,45.77v6.79h8.42c3.54,0,6.2-.15,7.97-.3,1.77-.15,3.1-.59,3.84-1.03.74-.44,1.03-1.18,1.03-2.07s-.3-1.48-1.03-2.07c-.74-.44-1.92-.74-3.69-1.03-1.77-.15-4.58-.3-8.12-.3,0,0-8.42,0-8.42,0Z"
      />
      <path
        fill="currentColor"
        d="M56.19,3.11C27.1,3.11,3.48,26.73,3.48,55.81s23.62,52.71,52.71,52.71,52.71-23.62,52.71-52.71S85.27,3.11,56.19,3.11ZM56.19,101.73c-25.25,0-45.77-20.52-45.77-45.91S30.94,10.04,56.19,10.04s45.91,20.52,45.91,45.77-20.52,45.91-45.91,45.91Z"
      />
    </svg>
    """
  end

  defp integration_mark(%{id: "privacy-pools"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 312 312" aria-hidden="true" focusable="false">
      <path
        fill="currentColor"
        d="M306.3,125.42c-2-9.8-5-19.5-8.9-28.7-3.8-9.1-8.6-17.8-14.1-26-5.5-8.1-11.7-15.7-18.7-22.6-6.9-6.9-14.5-13.2-22.6-18.7-8.2-5.5-16.9-10.3-26-14.1-9.2-3.9-18.9-6.9-28.7-8.9-10.1-2.1-20.4-3.1-30.8-3.1s-20.7,1-30.8,3.1c-9.8,2-19.5,5-28.7,8.9-9.1,3.8-17.8,8.6-26,14.1-8.1,5.5-15.7,11.7-22.6,18.7-6.9,6.9-13.2,14.5-18.7,22.6-5.5,8.2-10.3,16.9-14.1,26-3.9,9.2-6.9,18.9-8.9,28.7-2.1,10.1-3.1,20.4-3.1,30.8s1,20.7,3.1,30.8c2,9.8,5,19.5,8.9,28.7,3.8,9.1,8.6,17.8,14.1,26,5.5,8.1,11.7,15.7,18.7,22.6,6.9,6.9,14.5,13.2,22.6,18.7,8.2,5.5,16.9,10.3,26,14.1,9.2,3.9,18.9,6.9,28.7,8.9,10.1,2.1,20.4,3.1,30.8,3.1s20.7-1,30.8-3.1c9.8-2,19.5-5,28.7-8.9,9.1-3.8,17.8-8.6,26-14.1,8.1-5.5,15.7-11.7,22.6-18.7,6.9-6.9,13.2-14.5,18.7-22.6,5.5-8.2,10.3-16.9,14.1-26,3.9-9.2,6.9-18.9,8.9-28.7,2.1-10.1,3.1-20.4,3.1-30.8s-1-20.7-3.1-30.8h0Z M20.9,156.22c0-18.3,3.8-36,10.8-52.7,3.4-8,7.6-15.8,12.5-23,4.8-7.2,10.4-13.9,16.5-20.1,6.1-6.1,12.9-11.7,20.1-16.5,7.2-4.9,15-9.1,23-12.5,16.7-7.1,34.4-10.6,52.7-10.6s36,3.6,52.7,10.6c8,3.4,15.8,7.6,23,12.5,7.2,4.8,13.9,10.4,20.1,16.5,6.1,6.1,11.7,12.9,16.5,20.1,4.9,7.2,9.1,15,12.5,23,5.1,11.9,8.3,24.4,9.8,37.3h-50.6l.4-30.1h0c0-13.6-4.2-26.3-11.8-35.9-3.8-4.9-8.4-8.8-13.4-11.5-5.4-2.9-11.2-4.4-17.2-4.4s-11.8,1.5-17.2,4.4c-5.1,2.7-9.6,6.6-13.4,11.5-7.6,9.7-11.8,22.4-11.8,35.8v30.2h-7l.4-30.1h0c0-13.6-4.2-26.3-11.8-35.9-3.8-4.9-8.4-8.8-13.4-11.5-5.4-2.9-11.2-4.4-17.2-4.4s-11.8,1.5-17.2,4.4c-5.1,2.7-9.6,6.6-13.4,11.5-7.6,9.7-11.8,22.4-11.8,35.8v129.5h-14.6c-2.1-2.6-4.2-5.3-6.1-8.2-4.9-7.2-9.1-15-12.5-23-7.1-16.7-10.6-34.4-10.6-52.7h-.05.05Z M223.4,140.82h-50v-30.2c0-4.9.7-9.6,2.2-14,1.4-4.2,3.3-7.9,5.8-11,4.7-6,10.8-9.3,17.2-9.3s12.4,3.3,17.2,9.3c2.5,3.2,4.4,6.9,5.8,11,1.5,4.4,2.2,9.1,2.2,13.9l-.4,30.3Z M132.1,140.82h-50v-30.2c0-4.9.7-9.6,2.2-14,1.4-4.2,3.3-7.9,5.8-11,4.7-6,10.8-9.3,17.2-9.3s12.4,3.3,17.2,9.3c2.5,3.2,4.4,6.9,5.8,11,1.5,4.4,2.2,9.1,2.2,13.9l-.4,30.3Z M82.1,240.02v-81.8h74.1v81.3l-74.1.6h0v-.1Z M281.4,208.92c-3.4,8-7.6,15.8-12.5,23-1.5,2.3-3.1,4.5-4.8,6.6l-90.7.7v-81.2h118.6c-.2,17.6-3.8,34.7-10.6,50.8h0v.1h0Z"
      />
    </svg>
    """
  end

  defp integration_mark(%{id: "zcash"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 65 65" aria-hidden="true" focusable="false">
      <circle cx="32.5" cy="32.5" r="29" fill="none" stroke="currentColor" stroke-width="4.4" />
      <path
        fill="currentColor"
        transform="translate(21 13)"
        d="M8.591,0V5.146H0v6.2H13.33L0,28.974v4.667H8.591v5.113H13.87V33.641H22.46v-6.2H9.131L22.46,9.813V5.146H13.87V0Z"
      />
    </svg>
    """
  end

  defp integration_mark(%{id: "tor"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <path
        fill="currentColor"
        d="M11.9124 17.1581zM17.9817 1.14a8.419 8.419 0 00-4.4695 3.1196A21.4277 21.4277 0 0116.512 0a12.4187 12.4187 0 00-3.9996 4.3595l.64-2.5497a14.6284 14.6284 0 00-1.8998 5.3494l1.1198.48a33.1264 33.1264 0 015.6094-6.4993zm.82 13.0686c-.82-1.5199-2.9197-3.0097-5.1295-4.3896-.51-.3-.61-1.4098-.53-1.8898l-.5099-.24a6.3693 6.3693 0 00.16 2.3898c.24.75.9999 1.5998 1.5198 2.7997a18.158 18.158 0 01.72 2.9197 13.1686 13.1686 0 01-.54 6.1193 4.2595 4.2595 0 01-1.4298 1.9198l-.24.16c4.1595.13 8.829-4.6295 5.9793-9.789zm-5.3995 4.7894a6.6193 6.6193 0 00-.42-1.9997 12.4087 12.4087 0 00-.7498-1.4399 6.2293 6.2293 0 01-.16-2.0698 6.9992 6.9992 0 00.32 1.9398 11.0788 11.0788 0 01.6899 1.2999 8.999 8.999 0 01.5899 2.2697 10.4289 10.4289 0 01-.35 2.9997 5.1094 5.1094 0 01-.4 1 4.8495 4.8495 0 00.7-1.52 12.4187 12.4187 0 00.36-4.4794 11.6087 11.6087 0 00-.46-1.8898c-.44-1.2-1.0699-2.2298-1.1499-2.4698a16.2082 16.2082 0 01-.39-3.3596 14.3084 14.3084 0 00.44 3.1197c.08.24.8 1.3798 1.2999 2.5797a7.4692 7.4692 0 01.48 1.7298 10.7188 10.7188 0 01-.53 5.1594 3.9996 3.9996 0 01-.35.82 3.7196 3.7196 0 00.8-1.41 16.1382 16.1382 0 000-8.109c-.42-1.2799-1.4099-2.3998-1.6499-3.1697a7.6792 7.6792 0 01-.08-2.3897l-2.1497-1c.56 1.44.6599 2.5598.08 2.9998-2.2598 1.8698-5.9994 3.9995-5.9994 7.1092 0 3.3196 1.9998 6.9092 7.0492 7.1792a12.9986 12.9986 0 01-1.6998-.56 3.4496 3.4496 0 01-1.3098-.8998l-.13-.14A9.339 9.339 0 016.233 18.658a2.7097 2.7097 0 01-.08-1.5199 6.6793 6.6793 0 013.2797-3.9995 10.099 10.099 0 00.9999-.61c.4699-.29.7699-1.5298 1.0798-2.5297-.16.77-.34 2.2598-1.0599 2.8197-.29.22-.6099.43-.9299.64-1.2798.8798-2.5397 1.6998-3.1696 3.8095a2.8197 2.8197 0 00.08 1.3799 9.319 9.319 0 001.9498 3.5096s.13.13.13.16a2.9997 2.9997 0 001.9397 1.1499c-.29-.16-.5299-.35-.7399-.48a4.3595 4.3595 0 01-1.9998-3.5996 3.6996 3.6996 0 012.1798-3.3896 3.5796 3.5796 0 001.6798-2.3798 3.1197 3.1197 0 01-1.5898 2.4998 3.9996 3.9996 0 00-2.0998 3.1696 5.6594 5.6594 0 001.8898 3.3996 4.0796 4.0796 0 001.5898.72 2.8897 2.8897 0 01-.4799-.5 4.9995 4.9995 0 01-.45-.9999 2.9997 2.9997 0 01-.27-.9999 3.5996 3.5996 0 01.64-2.3697 2.8397 2.8397 0 00.9-1.3499 2.8697 2.8697 0 01-.72 1.5099 2.9997 2.9997 0 00-.56 2.2397 4.0596 4.0596 0 00.29.93 3.9996 3.9996 0 00.51.9998c.18.21.26.37.5499.48a6.4793 6.4793 0 00.49-2.3498 9.519 9.519 0 000-1.7598c-.13-.7999-.4-1.5998-.4-2.2397.12.5899.43 1.3798.61 2.2097a5.6294 5.6294 0 01.11 1.7298c0 .56-.08 1-.16 1.4899a1.9998 1.9998 0 01-.45.9299 3.2097 3.2097 0 001.1099-1.9998 7.8991 7.8991 0 00.32-2.3598z"
      />
    </svg>
    """
  end

  defp integration_mark(%{id: "base"} = assigns) do
    ~H"""
    <.partner_mark id="base" />
    """
  end

  defp integration_mark(%{id: "tempo"} = assigns) do
    ~H"""
    <.partner_mark id="tempo" />
    """
  end

  defp integration_mark(%{id: "phala"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <rect
        x="4"
        y="4"
        width="16"
        height="16"
        rx="3"
        fill="none"
        stroke="currentColor"
        stroke-width="2"
      />
      <path
        d="M9 17V7h4.2a2.8 2.8 0 0 1 0 5.6H9"
        fill="none"
        stroke="currentColor"
        stroke-width="2"
        stroke-linecap="round"
        stroke-linejoin="round"
      />
    </svg>
    """
  end

  defp integration_mark(%{id: "pearl"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <circle cx="12" cy="12" r="8" fill="none" stroke="currentColor" stroke-width="2" />
      <circle cx="12" cy="12" r="3.2" fill="currentColor" />
    </svg>
    """
  end

  defp integration_mark(%{id: "malibu"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <path
        d="M3 15.5c2-2 4-2 6 0s4 2 6 0 4-2 6 0M5 10.5 9 6.5l3 3.5 3-3.5 4 4"
        fill="none"
        stroke="currentColor"
        stroke-width="2"
        stroke-linecap="round"
        stroke-linejoin="round"
      />
    </svg>
    """
  end

  defp integration_mark(%{id: "openface"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <circle cx="12" cy="5.5" r="2.2" fill="currentColor" />
      <circle cx="5.5" cy="17.5" r="2.2" fill="currentColor" />
      <circle cx="18.5" cy="17.5" r="2.2" fill="currentColor" />
      <path
        d="M12 7.7v4.3m0 0-5 4.2m5-4.2 5 4.2"
        fill="none"
        stroke="currentColor"
        stroke-width="1.8"
        stroke-linecap="round"
      />
    </svg>
    """
  end

  defp integration_mark(%{id: "marimo"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <rect
        x="4"
        y="4"
        width="16"
        height="6"
        rx="1.6"
        fill="none"
        stroke="currentColor"
        stroke-width="1.9"
      />
      <rect
        x="4"
        y="14"
        width="16"
        height="6"
        rx="1.6"
        fill="none"
        stroke="currentColor"
        stroke-width="1.9"
      />
      <path d="M12 10v4" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" />
    </svg>
    """
  end

  defp integration_mark(%{id: "benchmarks"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <path
        d="M4 19h16M7 16v-5m5 5V6m5 10v-8"
        fill="none"
        stroke="currentColor"
        stroke-width="2.1"
        stroke-linecap="round"
      />
    </svg>
    """
  end

  defp integration_mark(%{id: "bio-molecule"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <polygon
        points="12,3.5 19,7.5 19,16.5 12,20.5 5,16.5 5,7.5"
        fill="none"
        stroke="currentColor"
        stroke-width="1.9"
        stroke-linejoin="round"
      />
      <circle cx="12" cy="12" r="2.4" fill="currentColor" />
    </svg>
    """
  end

  defp integration_mark(%{id: "yukon"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <path
        d="M3.5 18 9.5 8l4 6 2.5-3.5 4.5 7.5z"
        fill="none"
        stroke="currentColor"
        stroke-width="1.9"
        stroke-linejoin="round"
      />
    </svg>
    """
  end

  defp integration_mark(%{id: "arkhai"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <path
        d="M12 3.5 20 8v8l-8 4.5L4 16V8z"
        fill="none"
        stroke="currentColor"
        stroke-width="1.9"
        stroke-linejoin="round"
      />
      <path d="M4 8l8 4.5L20 8M12 12.5V20.5" fill="none" stroke="currentColor" stroke-width="1.7" />
    </svg>
    """
  end

  defp integration_mark(%{id: "imd"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <circle cx="12" cy="12" r="8" fill="none" stroke="currentColor" stroke-width="1.9" />
      <path
        d="M8 12h2.5l1.5-3 2 6 1.5-3H18"
        fill="none"
        stroke="currentColor"
        stroke-width="1.8"
        stroke-linecap="round"
        stroke-linejoin="round"
      />
    </svg>
    """
  end

  defp integration_mark(%{id: "poidh"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <rect
        x="3.5"
        y="5.5"
        width="17"
        height="13"
        rx="2.5"
        fill="none"
        stroke="currentColor"
        stroke-width="1.9"
      />
      <circle cx="12" cy="12" r="3" fill="none" stroke="currentColor" stroke-width="1.9" />
    </svg>
    """
  end

  defp integration_mark(%{id: "aztec"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <path
        d="M12 3.5 20.5 19h-17z"
        fill="none"
        stroke="currentColor"
        stroke-width="1.9"
        stroke-linejoin="round"
      />
      <path d="M8.5 14h7" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" />
    </svg>
    """
  end

  defp integration_mark(%{id: "tacit"} = assigns) do
    ~H"""
    <svg class="cloak-ig-mark" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <path
        d="M12 3.5v17M3.5 12h17M6.2 6.2l11.6 11.6M17.8 6.2 6.2 17.8"
        fill="none"
        stroke="currentColor"
        stroke-width="1.8"
        stroke-linecap="round"
      />
    </svg>
    """
  end

  defp integration_mark(assigns) do
    ~H"""
    <.partner_mark id={@id} />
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
