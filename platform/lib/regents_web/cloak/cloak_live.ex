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
  alias RegentsWeb.Components.{ValueCardCatalog, ValueCards}

  def page(assigns) do
    checksums = Cloak.release_checksums()
    visitor_os = Map.get(assigns, :visitor_os, "mac")
    download_cta = Cloak.download_cta(visitor_os, checksums)
    download_ctas = Cloak.download_ctas(checksums)

    stage_areas = Cloak.stage_areas()
    first_stage_area = List.first(stage_areas)

    assigns =
      assign(assigns,
        ecosystem: Cloak.ecosystem(),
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
              width="52"
              height="52"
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
        <div class="cloak-hero__row">
          <div class="cloak-hero__copy">
            <p class="cloak-hero__subtitle"><.inline_parts parts={Cloak.hero_compact()} /></p>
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
            <p id="cloak-hero-facts" class="cloak-hero__facts" aria-live="polite">{@facts}</p>
          </div>
          <div
            id="cloak-hero-actions"
            class="cloak-hero__actions"
            phx-hook="CloakOsDownload"
            data-os-initial={@download_cta.os}
            data-os-targets={@download_ctas_json}
          >
            <div class="cloak-hero__download-col">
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
              <.link id="cloak-other-os" class="cloak-hero__alt-os" navigate={~p"/cloak/download"}>
                Other OS Versions
              </.link>
            </div>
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
        </div>
      </header>

      <%!-- 4-mode scroll journey (starts immediately above the fold) --%>
      <CloakJourney.story
        id="cloak-journey"
        title="Four modes · scroll to explore"
        on_cloak_page={true}
      />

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
              autoplay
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
          <.link navigate={~p"/ios"}>iPhone Companion</.link>
          <span aria-hidden="true">·</span>
          <.link navigate={~p"/cloak/install"}>Install &amp; checksums</.link>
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

      <%!-- Four pillars --%>
      <section id="modes" class="cloak-section" aria-labelledby="cloak-modes-heading">
        <div class="cloak-section__head">
          <h2 id="cloak-modes-heading">Four pillars, one desktop app</h2>
          <p>
            Free and open source across macOS, Windows, and Linux — paired with
            <.link navigate={~p"/ios"}>Regents Mobile on iPhone</.link>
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
          <.link class="cloak-text-link" navigate={~p"/ios"}>
            Regents for iPhone companion →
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
              CloakDoor <span class="cloak-card__muted">· Anthropic &amp; OpenAI API + Pi VM</span>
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
            Choose what Cloak can connect to: <code>Local Mac only</code>, <code>zkAPI only</code>,
            or <code>Cloud allowed</code>. Every Start checks your binaries, Tor circuit, local
            rewriter, and isolated Linux VM before sending a byte.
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
            <h3>~74 tok/s local MLX</h3>
            <p>
              Sandboxed pure-Swift Apple MLX (RAM-only paged KV cache, Fast/Balanced/Deep effort),
              Metal llama.cpp, or loopback-only (<code>127.0.0.1</code>) auto-discovery for LM
              Studio, Ollama, mlx-serve, Splash, and TensorFold.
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
            <h3>Unloads when idle</h3>
            <p>
              The local rewriter loads on demand and automatically frees unified memory after 15 minutes idle.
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
          <span class="cloak-closing__or">or via Homebrew</span>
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
        <video src={~p"/images/cloak/intro.mp4"} controls playsinline preload="none"></video>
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
  @ios_beta_qr_path "M4,4h1v1h-1zM5,4h1v1h-1zM6,4h1v1h-1zM7,4h1v1h-1zM8,4h1v1h-1zM9,4h1v1h-1zM10,4h1v1h-1zM14,4h1v1h-1zM17,4h1v1h-1zM18,4h1v1h-1zM19,4h1v1h-1zM23,4h1v1h-1zM24,4h1v1h-1zM26,4h1v1h-1zM27,4h1v1h-1zM28,4h1v1h-1zM29,4h1v1h-1zM30,4h1v1h-1zM31,4h1v1h-1zM32,4h1v1h-1zM4,5h1v1h-1zM10,5h1v1h-1zM17,5h1v1h-1zM18,5h1v1h-1zM19,5h1v1h-1zM20,5h1v1h-1zM21,5h1v1h-1zM22,5h1v1h-1zM24,5h1v1h-1zM26,5h1v1h-1zM32,5h1v1h-1zM4,6h1v1h-1zM6,6h1v1h-1zM7,6h1v1h-1zM8,6h1v1h-1zM10,6h1v1h-1zM12,6h1v1h-1zM13,6h1v1h-1zM16,6h1v1h-1zM17,6h1v1h-1zM19,6h1v1h-1zM23,6h1v1h-1zM26,6h1v1h-1zM28,6h1v1h-1zM29,6h1v1h-1zM30,6h1v1h-1zM32,6h1v1h-1zM4,7h1v1h-1zM6,7h1v1h-1zM7,7h1v1h-1zM8,7h1v1h-1zM10,7h1v1h-1zM12,7h1v1h-1zM15,7h1v1h-1zM16,7h1v1h-1zM18,7h1v1h-1zM19,7h1v1h-1zM21,7h1v1h-1zM22,7h1v1h-1zM26,7h1v1h-1zM28,7h1v1h-1zM29,7h1v1h-1zM30,7h1v1h-1zM32,7h1v1h-1zM4,8h1v1h-1zM6,8h1v1h-1zM7,8h1v1h-1zM8,8h1v1h-1zM10,8h1v1h-1zM12,8h1v1h-1zM13,8h1v1h-1zM14,8h1v1h-1zM15,8h1v1h-1zM19,8h1v1h-1zM20,8h1v1h-1zM21,8h1v1h-1zM22,8h1v1h-1zM23,8h1v1h-1zM24,8h1v1h-1zM26,8h1v1h-1zM28,8h1v1h-1zM29,8h1v1h-1zM30,8h1v1h-1zM32,8h1v1h-1zM4,9h1v1h-1zM10,9h1v1h-1zM12,9h1v1h-1zM14,9h1v1h-1zM16,9h1v1h-1zM21,9h1v1h-1zM24,9h1v1h-1zM26,9h1v1h-1zM32,9h1v1h-1zM4,10h1v1h-1zM5,10h1v1h-1zM6,10h1v1h-1zM7,10h1v1h-1zM8,10h1v1h-1zM9,10h1v1h-1zM10,10h1v1h-1zM12,10h1v1h-1zM14,10h1v1h-1zM16,10h1v1h-1zM18,10h1v1h-1zM20,10h1v1h-1zM22,10h1v1h-1zM24,10h1v1h-1zM26,10h1v1h-1zM27,10h1v1h-1zM28,10h1v1h-1zM29,10h1v1h-1zM30,10h1v1h-1zM31,10h1v1h-1zM32,10h1v1h-1zM12,11h1v1h-1zM14,11h1v1h-1zM15,11h1v1h-1zM18,11h1v1h-1zM20,11h1v1h-1zM23,11h1v1h-1zM24,11h1v1h-1zM4,12h1v1h-1zM6,12h1v1h-1zM7,12h1v1h-1zM8,12h1v1h-1zM9,12h1v1h-1zM10,12h1v1h-1zM13,12h1v1h-1zM15,12h1v1h-1zM16,12h1v1h-1zM20,12h1v1h-1zM21,12h1v1h-1zM23,12h1v1h-1zM26,12h1v1h-1zM27,12h1v1h-1zM28,12h1v1h-1zM29,12h1v1h-1zM30,12h1v1h-1zM4,13h1v1h-1zM5,13h1v1h-1zM8,13h1v1h-1zM14,13h1v1h-1zM15,13h1v1h-1zM16,13h1v1h-1zM17,13h1v1h-1zM18,13h1v1h-1zM19,13h1v1h-1zM21,13h1v1h-1zM22,13h1v1h-1zM23,13h1v1h-1zM24,13h1v1h-1zM25,13h1v1h-1zM26,13h1v1h-1zM27,13h1v1h-1zM28,13h1v1h-1zM32,13h1v1h-1zM4,14h1v1h-1zM5,14h1v1h-1zM7,14h1v1h-1zM8,14h1v1h-1zM10,14h1v1h-1zM11,14h1v1h-1zM13,14h1v1h-1zM14,14h1v1h-1zM15,14h1v1h-1zM16,14h1v1h-1zM17,14h1v1h-1zM18,14h1v1h-1zM19,14h1v1h-1zM20,14h1v1h-1zM22,14h1v1h-1zM26,14h1v1h-1zM27,14h1v1h-1zM28,14h1v1h-1zM4,15h1v1h-1zM5,15h1v1h-1zM9,15h1v1h-1zM11,15h1v1h-1zM12,15h1v1h-1zM13,15h1v1h-1zM17,15h1v1h-1zM19,15h1v1h-1zM24,15h1v1h-1zM25,15h1v1h-1zM26,15h1v1h-1zM27,15h1v1h-1zM28,15h1v1h-1zM29,15h1v1h-1zM31,15h1v1h-1zM5,16h1v1h-1zM6,16h1v1h-1zM7,16h1v1h-1zM9,16h1v1h-1zM10,16h1v1h-1zM15,16h1v1h-1zM16,16h1v1h-1zM18,16h1v1h-1zM19,16h1v1h-1zM21,16h1v1h-1zM29,16h1v1h-1zM30,16h1v1h-1zM9,17h1v1h-1zM12,17h1v1h-1zM13,17h1v1h-1zM15,17h1v1h-1zM19,17h1v1h-1zM20,17h1v1h-1zM23,17h1v1h-1zM24,17h1v1h-1zM26,17h1v1h-1zM27,17h1v1h-1zM28,17h1v1h-1zM32,17h1v1h-1zM5,18h1v1h-1zM6,18h1v1h-1zM7,18h1v1h-1zM8,18h1v1h-1zM9,18h1v1h-1zM10,18h1v1h-1zM11,18h1v1h-1zM13,18h1v1h-1zM22,18h1v1h-1zM24,18h1v1h-1zM27,18h1v1h-1zM29,18h1v1h-1zM30,18h1v1h-1zM4,19h1v1h-1zM5,19h1v1h-1zM6,19h1v1h-1zM7,19h1v1h-1zM8,19h1v1h-1zM11,19h1v1h-1zM13,19h1v1h-1zM14,19h1v1h-1zM15,19h1v1h-1zM16,19h1v1h-1zM18,19h1v1h-1zM20,19h1v1h-1zM22,19h1v1h-1zM23,19h1v1h-1zM24,19h1v1h-1zM25,19h1v1h-1zM27,19h1v1h-1zM28,19h1v1h-1zM31,19h1v1h-1zM4,20h1v1h-1zM7,20h1v1h-1zM9,20h1v1h-1zM10,20h1v1h-1zM12,20h1v1h-1zM15,20h1v1h-1zM16,20h1v1h-1zM20,20h1v1h-1zM21,20h1v1h-1zM23,20h1v1h-1zM29,20h1v1h-1zM30,20h1v1h-1zM4,21h1v1h-1zM7,21h1v1h-1zM8,21h1v1h-1zM12,21h1v1h-1zM13,21h1v1h-1zM14,21h1v1h-1zM15,21h1v1h-1zM17,21h1v1h-1zM18,21h1v1h-1zM19,21h1v1h-1zM21,21h1v1h-1zM22,21h1v1h-1zM23,21h1v1h-1zM26,21h1v1h-1zM27,21h1v1h-1zM28,21h1v1h-1zM30,21h1v1h-1zM32,21h1v1h-1zM4,22h1v1h-1zM6,22h1v1h-1zM7,22h1v1h-1zM9,22h1v1h-1zM10,22h1v1h-1zM12,22h1v1h-1zM17,22h1v1h-1zM18,22h1v1h-1zM19,22h1v1h-1zM20,22h1v1h-1zM22,22h1v1h-1zM25,22h1v1h-1zM27,22h1v1h-1zM28,22h1v1h-1zM30,22h1v1h-1zM4,23h1v1h-1zM6,23h1v1h-1zM8,23h1v1h-1zM9,23h1v1h-1zM11,23h1v1h-1zM15,23h1v1h-1zM17,23h1v1h-1zM19,23h1v1h-1zM22,23h1v1h-1zM26,23h1v1h-1zM27,23h1v1h-1zM28,23h1v1h-1zM31,23h1v1h-1zM4,24h1v1h-1zM8,24h1v1h-1zM9,24h1v1h-1zM10,24h1v1h-1zM12,24h1v1h-1zM14,24h1v1h-1zM16,24h1v1h-1zM18,24h1v1h-1zM19,24h1v1h-1zM21,24h1v1h-1zM23,24h1v1h-1zM24,24h1v1h-1zM25,24h1v1h-1zM26,24h1v1h-1zM27,24h1v1h-1zM28,24h1v1h-1zM30,24h1v1h-1zM31,24h1v1h-1zM32,24h1v1h-1zM12,25h1v1h-1zM13,25h1v1h-1zM14,25h1v1h-1zM16,25h1v1h-1zM19,25h1v1h-1zM20,25h1v1h-1zM21,25h1v1h-1zM22,25h1v1h-1zM24,25h1v1h-1zM28,25h1v1h-1zM29,25h1v1h-1zM30,25h1v1h-1zM31,25h1v1h-1zM32,25h1v1h-1zM4,26h1v1h-1zM5,26h1v1h-1zM6,26h1v1h-1zM7,26h1v1h-1zM8,26h1v1h-1zM9,26h1v1h-1zM10,26h1v1h-1zM13,26h1v1h-1zM14,26h1v1h-1zM16,26h1v1h-1zM21,26h1v1h-1zM23,26h1v1h-1zM24,26h1v1h-1zM26,26h1v1h-1zM28,26h1v1h-1zM29,26h1v1h-1zM30,26h1v1h-1zM4,27h1v1h-1zM10,27h1v1h-1zM12,27h1v1h-1zM18,27h1v1h-1zM20,27h1v1h-1zM23,27h1v1h-1zM24,27h1v1h-1zM28,27h1v1h-1zM31,27h1v1h-1zM32,27h1v1h-1zM4,28h1v1h-1zM6,28h1v1h-1zM7,28h1v1h-1zM8,28h1v1h-1zM10,28h1v1h-1zM12,28h1v1h-1zM13,28h1v1h-1zM15,28h1v1h-1zM21,28h1v1h-1zM24,28h1v1h-1zM25,28h1v1h-1zM26,28h1v1h-1zM27,28h1v1h-1zM28,28h1v1h-1zM30,28h1v1h-1zM32,28h1v1h-1zM4,29h1v1h-1zM6,29h1v1h-1zM7,29h1v1h-1zM8,29h1v1h-1zM10,29h1v1h-1zM12,29h1v1h-1zM18,29h1v1h-1zM19,29h1v1h-1zM21,29h1v1h-1zM22,29h1v1h-1zM23,29h1v1h-1zM24,29h1v1h-1zM25,29h1v1h-1zM29,29h1v1h-1zM30,29h1v1h-1zM4,30h1v1h-1zM6,30h1v1h-1zM7,30h1v1h-1zM8,30h1v1h-1zM10,30h1v1h-1zM12,30h1v1h-1zM13,30h1v1h-1zM15,30h1v1h-1zM16,30h1v1h-1zM17,30h1v1h-1zM18,30h1v1h-1zM19,30h1v1h-1zM20,30h1v1h-1zM21,30h1v1h-1zM25,30h1v1h-1zM26,30h1v1h-1zM27,30h1v1h-1zM28,30h1v1h-1zM29,30h1v1h-1zM30,30h1v1h-1zM31,30h1v1h-1zM4,31h1v1h-1zM10,31h1v1h-1zM13,31h1v1h-1zM15,31h1v1h-1zM16,31h1v1h-1zM17,31h1v1h-1zM19,31h1v1h-1zM20,31h1v1h-1zM22,31h1v1h-1zM23,31h1v1h-1zM24,31h1v1h-1zM26,31h1v1h-1zM29,31h1v1h-1zM31,31h1v1h-1zM4,32h1v1h-1zM5,32h1v1h-1zM6,32h1v1h-1zM7,32h1v1h-1zM8,32h1v1h-1zM9,32h1v1h-1zM10,32h1v1h-1zM12,32h1v1h-1zM13,32h1v1h-1zM15,32h1v1h-1zM19,32h1v1h-1zM21,32h1v1h-1zM23,32h1v1h-1zM25,32h1v1h-1zM26,32h1v1h-1zM28,32h1v1h-1zM29,32h1v1h-1zM30,32h1v1h-1z"

  attr :checksums, :map, default: nil
  attr :modal, :atom, default: nil
  attr :modal_platform, :string, default: nil
  attr :subscribe_status, :atom, default: :idle
  attr :subscribe_error, :string, default: nil
  attr :subscribe_email, :string, default: ""

  def download_hub(assigns) do
    checksums = assigns.checksums || Cloak.release_checksums()

    assigns =
      assign(assigns,
        checksums: checksums,
        windows_beta: Cloak.windows_beta_release(),
        linux_beta: Cloak.linux_beta_release(),
        android_beta: Cloak.android_beta_release(),
        ios_beta_qr_path: @ios_beta_qr_path
      )

    ~H"""
    <section id="cloak-download-hub" class="cloak cloak-hub" aria-labelledby="cloak-hub-heading">
      <header class="cloak-hub__hero">
        <div class="cloak-hub__hero-inner">
          <h1 id="cloak-hub-heading" tabindex="-1">Download Cloak</h1>
          <p class="cloak-hub__lede">
            <span>Cloak is free and open source.</span>
            <span>Your prompts, files, and keys stay yours.</span>
          </p>
        </div>
      </header>

      <div class="cloak-hub__platforms" aria-label="Platforms">
        <section class="cloak-hub__row cloak-hub__row--apps" aria-labelledby="cloak-hub-apps">
          <div class="cloak-hub__label-tile">
            <h2 id="cloak-hub-apps">Apps</h2>
            <p>Includes local AI &amp; firewall</p>
          </div>

          <div class="cloak-hub__cards">
            <article class="cloak-hub__card cloak-hub__card--primary">
              <div class="cloak-hub__mark cloak-hub__mark--macos" aria-hidden="true">
                <svg class="cloak-hub__crown-svg" viewBox="31 46 178 106" fill="currentColor">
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
              </div>
              <div class="cloak-hub__meta">
                <h3>
                  <span class="cloak-hub__os-glyph" aria-hidden="true"><.apple_mark /></span>
                  <span>macOS</span>
                </h3>
                <p>Requires Apple silicon · macOS 26 or later</p>
              </div>
              <div class="cloak-hub__actions">
                <.link
                  id="cloak-hub-download-mac"
                  navigate={~p"/cloak/download/mac"}
                  class="cloak-hub__action cloak-hub__action--primary"
                >
                  <span>Download</span>
                  <span class="cloak-hub__arrow cloak-hub__arrow--down" aria-hidden="true">↓</span>
                </.link>
                <.link navigate={~p"/cloak/install"} class="cloak-hub__action">
                  <span>Guide</span>
                  <span class="cloak-hub__arrow cloak-hub__arrow--up-right" aria-hidden="true">↗</span>
                </.link>
              </div>
            </article>

            <article class="cloak-hub__card">
              <div class="cloak-hub__mark cloak-hub__mark--windows" aria-hidden="true">
                <svg class="cloak-hub__crown-svg cloak-hub__crown-svg--bare" viewBox="31 46 178 106">
                  <defs>
                    <linearGradient id="cloak-hub-win-grad" x1="0" y1="0" x2="0.85" y2="1">
                      <stop offset="0%" class="cloak-hub__grad-win-a" />
                      <stop offset="100%" class="cloak-hub__grad-win-b" />
                    </linearGradient>
                  </defs>
                  <g fill="url(#cloak-hub-win-grad)">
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
                  </g>
                </svg>
              </div>
              <div class="cloak-hub__meta">
                <h3>
                  <span class="cloak-hub__os-glyph" aria-hidden="true">
                    <svg viewBox="0 0 16 16" fill="currentColor">
                      <path d="M1.5 2.5h5.8v5.8H1.5zm7.2 0h5.8v5.8H8.7zM1.5 9.7h5.8v5.8H1.5zm7.2 0h5.8v5.8H8.7z" />
                    </svg>
                  </span>
                  <span>Windows</span>
                  <span class="cloak-hub__pill cloak-hub__pill--filled">Beta</span>
                </h3>
                <p>Requires Windows 10/11 · x64</p>
              </div>
              <div class="cloak-hub__actions">
                <a
                  id="cloak-hub-download-windows"
                  href={@windows_beta.exe_url}
                  rel="noopener noreferrer"
                  class="cloak-hub__action cloak-hub__action--primary"
                >
                  <span>Download</span>
                  <span class="cloak-hub__arrow cloak-hub__arrow--down" aria-hidden="true">↓</span>
                </a>
                <a
                  href={@windows_beta.msi_url}
                  rel="noopener noreferrer"
                  class="cloak-hub__action"
                >
                  <span>MSI</span>
                  <span class="cloak-hub__arrow cloak-hub__arrow--down" aria-hidden="true">↓</span>
                </a>
                <a
                  href={@windows_beta.release_url}
                  target="_blank"
                  rel="noopener noreferrer"
                  class="cloak-hub__action"
                >
                  <span>Notes</span>
                  <span class="cloak-hub__arrow cloak-hub__arrow--up-right" aria-hidden="true">↗</span>
                </a>
              </div>
            </article>

            <article class="cloak-hub__card">
              <div class="cloak-hub__mark cloak-hub__mark--linux" aria-hidden="true">
                <svg class="cloak-hub__crown-svg cloak-hub__crown-svg--bare" viewBox="31 46 178 106">
                  <defs>
                    <linearGradient id="cloak-hub-linux-grad" x1="0" y1="0" x2="0" y2="1">
                      <stop offset="0%" class="cloak-hub__grad-linux-a" />
                      <stop offset="100%" class="cloak-hub__grad-linux-b" />
                    </linearGradient>
                  </defs>
                  <g fill="url(#cloak-hub-linux-grad)">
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
                  </g>
                </svg>
              </div>
              <div class="cloak-hub__meta">
                <h3>
                  <span class="cloak-hub__os-glyph" aria-hidden="true">
                    <svg viewBox="0 0 16 16" fill="currentColor">
                      <path d="M8 1.4c-1.7 0-2.7 1.3-2.7 3.1 0 .8.1 1.4-.3 2.1-.6 1.1-1.5 2.4-1.6 4.1-.1 1 .3 1.9 1.1 2.4-.4.3-.7.7-.7 1.1 0 .4.4.7 1.3.7.8 0 1.4-.3 1.8-.7.3.1.7.1 1.1.1s.8 0 1.1-.1c.4.4 1 .7 1.8.7.9 0 1.3-.3 1.3-.7 0-.4-.3-.8-.7-1.1.8-.5 1.2-1.4 1.1-2.4-.1-1.7-1-3-1.6-4.1-.4-.7-.3-1.3-.3-2.1 0-1.8-1-3.1-2.7-3.1Zm-.9 2.7a.55.55 0 1 1 0 1.1.55.55 0 0 1 0-1.1Zm1.8 0a.55.55 0 1 1 0 1.1.55.55 0 0 1 0-1.1ZM8 5.5c.6 0 1.1.3 1.1.6 0 .4-.5.7-1.1.7s-1.1-.3-1.1-.7c0-.3.5-.6 1.1-.6Zm0 2.2c1.2 0 2.2 1.3 2.2 3.1 0 1.4-.9 2.3-2.2 2.3s-2.2-.9-2.2-2.3c0-1.8 1-3.1 2.2-3.1Z" />
                    </svg>
                  </span>
                  <span>Linux</span>
                  <span class="cloak-hub__pill cloak-hub__pill--filled">Beta</span>
                </h3>
                <p>Ubuntu 24.04+ · Debian · Fedora · x64 &amp; ARM64</p>
              </div>
              <div class="cloak-hub__actions">
                <a
                  id="cloak-hub-download-linux"
                  href={@linux_beta.deb_x64_url}
                  rel="noopener noreferrer"
                  class="cloak-hub__action cloak-hub__action--primary"
                >
                  <span>.deb</span>
                  <span class="cloak-hub__arrow cloak-hub__arrow--down" aria-hidden="true">↓</span>
                </a>
                <a
                  href={@linux_beta.rpm_x64_url}
                  rel="noopener noreferrer"
                  class="cloak-hub__action"
                >
                  <span>.rpm</span>
                  <span class="cloak-hub__arrow cloak-hub__arrow--down" aria-hidden="true">↓</span>
                </a>
                <a
                  href={@linux_beta.appimage_x64_url}
                  rel="noopener noreferrer"
                  class="cloak-hub__action"
                >
                  <span>AppImage</span>
                  <span class="cloak-hub__arrow cloak-hub__arrow--down" aria-hidden="true">↓</span>
                </a>
                <a
                  href={@linux_beta.release_url}
                  target="_blank"
                  rel="noopener noreferrer"
                  class="cloak-hub__action"
                >
                  <span>All</span>
                  <span class="cloak-hub__arrow cloak-hub__arrow--up-right" aria-hidden="true">↗</span>
                </a>
              </div>
            </article>
          </div>
        </section>

        <section class="cloak-hub__row cloak-hub__row--mobile" aria-labelledby="cloak-hub-mobile">
          <div class="cloak-hub__label-tile">
            <h2 id="cloak-hub-mobile">Mobile</h2>
            <p>Pairs with desktop Cloak</p>
          </div>

          <div class="cloak-hub__cards">
            <article class="cloak-hub__card">
              <div class="cloak-hub__outline-icon cloak-hub__outline-icon--devices" aria-hidden="true">
                <svg
                  viewBox="0 0 34 26"
                  fill="none"
                  stroke="currentColor"
                  stroke-width="1.6"
                  stroke-linecap="round"
                  stroke-linejoin="round"
                >
                  <rect x="1.5" y="2.5" width="18" height="21" rx="2.5" />
                  <rect
                    x="18.5"
                    y="7.5"
                    width="13.5"
                    height="16"
                    rx="2.2"
                    fill="var(--cloak-hub-tile)"
                  />
                  <line x1="23.5" y1="20.5" x2="27" y2="20.5" />
                </svg>
              </div>
              <div class="cloak-hub__meta">
                <h3>iPhone &amp; iPad</h3>
                <p>iPhone 13+, 16 GB+ Memory Recommended</p>
              </div>
              <div class="cloak-hub__actions">
                <.link
                  navigate={~p"/docs/iphone"}
                  class="cloak-hub__action cloak-hub__action--primary"
                >
                  <span>TestFlight</span>
                  <span class="cloak-hub__arrow cloak-hub__arrow--up-right" aria-hidden="true">↗</span>
                </.link>
                <button
                  id="cloak-hub-ios-qr"
                  type="button"
                  class="cloak-hub__action cloak-hub__action--primary"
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
                  <span>QR</span>
                </button>
              </div>
            </article>

            <article class="cloak-hub__card">
              <div class="cloak-hub__outline-icon cloak-hub__outline-icon--phone" aria-hidden="true">
                <svg
                  viewBox="0 0 20 26"
                  fill="none"
                  stroke="currentColor"
                  stroke-width="1.6"
                  stroke-linecap="round"
                  stroke-linejoin="round"
                >
                  <rect x="2.5" y="2" width="15" height="22" rx="2.5" />
                  <line x1="8" y1="20.5" x2="12" y2="20.5" />
                </svg>
              </div>
              <div class="cloak-hub__meta">
                <h3>
                  <span>Android</span>
                  <span class="cloak-hub__pill cloak-hub__pill--filled">Beta</span>
                </h3>
                <p>Android 9+ (ARM64), 8 GB+ Memory Recommended</p>
              </div>
              <div class="cloak-hub__actions">
                <a
                  id="cloak-hub-download-android"
                  href={@android_beta.apk_url}
                  rel="noopener noreferrer"
                  class="cloak-hub__action cloak-hub__action--primary"
                >
                  <span>Download .apk</span>
                  <span class="cloak-hub__arrow cloak-hub__arrow--down" aria-hidden="true">↓</span>
                </a>
                <.link navigate={~p"/cloak/guides/install-android"} class="cloak-hub__action">
                  <span>Guide</span>
                  <span class="cloak-hub__arrow cloak-hub__arrow--up-right" aria-hidden="true">
                    ↗
                  </span>
                </.link>
                <a
                  href={@android_beta.release_url}
                  target="_blank"
                  rel="noopener noreferrer"
                  class="cloak-hub__action"
                >
                  <span>Notes</span>
                  <span class="cloak-hub__arrow cloak-hub__arrow--up-right" aria-hidden="true">↗</span>
                </a>
                <button
                  id="cloak-hub-updates-android"
                  type="button"
                  class="cloak-hub__action"
                  phx-click="open_cloak_hub_modal"
                  phx-value-modal="updates"
                  phx-value-platform="Android"
                >
                  <span>Google Play updates</span>
                  <span class="cloak-hub__arrow cloak-hub__arrow--right" aria-hidden="true">→</span>
                </button>
              </div>
            </article>
          </div>
        </section>

        <section class="cloak-hub__row cloak-hub__row--cli" aria-labelledby="cloak-hub-cli">
          <div class="cloak-hub__label-tile">
            <h2 id="cloak-hub-cli">CLI &amp; Verify</h2>
            <p>Headless proxy &amp; proofs</p>
          </div>

          <div class="cloak-hub__cards">
            <article class="cloak-hub__card cloak-hub__card--compact">
              <div class="cloak-hub__row-icon" aria-hidden="true">
                <svg
                  viewBox="0 0 24 24"
                  fill="none"
                  stroke="currentColor"
                  stroke-width="1.6"
                  stroke-linecap="round"
                  stroke-linejoin="round"
                >
                  <path d="M12 2.75 20.25 7.5v9L12 21.25 3.75 16.5v-9L12 2.75Z" />
                  <path d="m3.75 7.5 8.25 4.75 8.25-4.75" />
                  <path d="M12 12.25v9" />
                </svg>
              </div>
              <div class="cloak-hub__meta">
                <h3>Homebrew</h3>
                <p>Installs Cloak and links the <code>cloak</code> CLI onto PATH</p>
              </div>
              <div class="cloak-hub__actions">
                <button
                  id="cloak-hub-copy-brew"
                  type="button"
                  class="cloak-hub__action cloak-hub__action--primary"
                  phx-hook="CopyCommand"
                  data-copy={Cloak.brew_command()}
                  aria-label="Copy Homebrew install command"
                >
                  Copy command
                </button>
                <.link navigate={~p"/cloak/install#cloak-install-homebrew"} class="cloak-hub__action">
                  <span>Guide</span>
                  <span class="cloak-hub__arrow cloak-hub__arrow--up-right" aria-hidden="true">↗</span>
                </.link>
              </div>
            </article>

            <article class="cloak-hub__card cloak-hub__card--compact">
              <div class="cloak-hub__row-icon" aria-hidden="true">
                <svg
                  viewBox="0 0 24 24"
                  fill="none"
                  stroke="currentColor"
                  stroke-width="1.6"
                  stroke-linecap="round"
                  stroke-linejoin="round"
                >
                  <rect x="3" y="4.5" width="18" height="15" rx="2.5" />
                  <path d="m7.5 9.5 3 2.5-3 2.5" />
                  <path d="M12.5 14.5h4" />
                </svg>
              </div>
              <div class="cloak-hub__meta">
                <h3>CLI &amp; Headless</h3>
                <p>macOS, Linux &amp; Windows local proxy, firewall &amp; doctor</p>
              </div>
              <div class="cloak-hub__actions">
                <a
                  href={Cloak.source_url()}
                  target="_blank"
                  rel="noopener noreferrer"
                  class="cloak-hub__action cloak-hub__action--primary"
                >
                  <span>Source</span>
                  <span class="cloak-hub__arrow cloak-hub__arrow--up-right" aria-hidden="true">↗</span>
                </a>
                <.link navigate={~p"/docs/cloak/reference"} class="cloak-hub__action">
                  <span>Docs</span>
                  <span class="cloak-hub__arrow cloak-hub__arrow--up-right" aria-hidden="true">↗</span>
                </.link>
              </div>
            </article>

            <article class="cloak-hub__card cloak-hub__card--compact">
              <div class="cloak-hub__row-icon" aria-hidden="true">
                <svg
                  viewBox="0 0 24 24"
                  fill="none"
                  stroke="currentColor"
                  stroke-width="1.6"
                  stroke-linecap="round"
                  stroke-linejoin="round"
                >
                  <path d="M12 3 4.5 6.25v5.25c0 4.6 3.2 8.7 7.5 9.75 4.3-1.05 7.5-5.15 7.5-9.75V6.25L12 3Z" />
                  <path d="m8.75 12.25 2.25 2.25 4.5-4.75" />
                </svg>
              </div>
              <div class="cloak-hub__meta">
                <h3>
                  <span>Verify &amp; Proofs</span>
                  <span class="cloak-hub__pill">{@checksums.tag}</span>
                </h3>
                <p>Apple notarized · SHA-256 · 23 formal models</p>
              </div>
              <div class="cloak-hub__actions">
                <.link
                  navigate={~p"/cloak/install#verify"}
                  class="cloak-hub__action cloak-hub__action--primary"
                >
                  <span>Checksums</span>
                  <span class="cloak-hub__arrow cloak-hub__arrow--right" aria-hidden="true">→</span>
                </.link>
                <a
                  href={@checksums.sums_url}
                  target="_blank"
                  rel="noopener noreferrer"
                  class="cloak-hub__action"
                >
                  <span>SHA256SUMS</span>
                  <span class="cloak-hub__arrow cloak-hub__arrow--up-right" aria-hidden="true">↗</span>
                </a>
              </div>
            </article>
          </div>
        </section>
      </div>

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
              aria-label="QR code for Regents iOS beta guide at regents.sh/docs/iphone"
              shape-rendering="crispEdges"
            >
              <rect width="37" height="37" fill="var(--palette-white)" />
              <path d={@ios_beta_qr_path} fill="var(--palette-black)" />
            </svg>
          </div>
          <h2 id="cloak-hub-qr-title" class="cloak-hub__qr-title">Scan with iPhone</h2>
          <p class="cloak-hub__qr-note">
            Opens the Regents iOS companion guide at regents.sh/docs/iphone
          </p>
          <div class="cloak-hub__qr-actions">
            <.link navigate={~p"/docs/iphone"} class="cloak-hub__qr-link">Open guide ↗</.link>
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
              alt="Cloak powered by open infrastructure: Venice + Base, Boundless + Tempo, Ethereum + zkAPI, EigenLayer Darkbloom, NEAR AI, Tor Network, Apple MLX + llama.cpp, and Pi Agent + CloakDoor"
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
            <dd><code>{@checksums.tag}</code></dd>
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

  @doc "Prominent GitHub link with live star count for the Cloak top bar."
  def github_stars_link(assigns) do
    ~H"""
    <a
      class="cloak-bar-gh"
      href={Cloak.source_url()}
      target="_blank"
      rel="noopener noreferrer"
      aria-label={"Regents Cloak on GitHub (#{@stars} stars)"}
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
      <span class="cloak-bar-gh__label">GitHub</span>
      <span class="cloak-bar-gh__sep" aria-hidden="true"></span>
      <span class="cloak-bar-gh__stars">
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
