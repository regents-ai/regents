defmodule RegentsWeb.Ios.IosLive do
  @moduledoc """
  The `/ios` launch splash page for Regents for iPhone.

  Composed as an editorial dark-bento architecture with clean mount points for
  the `IosHeroShader` and `IosMatrixShader` vgpu 0.6.0 WebGPU islands and the
  `IosSplashInteractive` animejs 5.0.0 motion layer.
  """
  use RegentsWeb, :html

  alias Phoenix.LiveView.JS
  alias RegentsWeb.Ios

  attr :testflight_url, :string, required: true
  attr :direct_testflight?, :boolean, required: true
  attr :latest_release, :map, required: true
  attr :android_release, :map, default: nil
  attr :subscribe_status, :atom, default: :idle
  attr :subscribe_error, :string, default: nil
  attr :subscribe_email, :string, default: ""

  def page(assigns) do
    assigns =
      assigns
      |> assign_new(:android_release, fn -> Ios.android_release() end)
      |> assign(
        capabilities: Ios.capabilities(),
        companion_wallets: Ios.companion_wallets(),
        phone_tabs: Ios.phone_tabs(),
        onboarding_steps: Ios.onboarding_steps(),
        accordion_items: Ios.accordion_items(),
        surfaces: Ios.surfaces(),
        security_layers: Ios.security_layers(),
        capsules: Ios.capsules(),
        privacy_pillars: Ios.privacy_pillars(),
        craft_grid: Ios.craft_grid(),
        build_label: Ios.build_label()
      )
      |> update(:android_release, fn
        nil -> Ios.android_release()
        rel -> rel
      end)

    ~H"""
    <section
      id="ios-page"
      class="ios-page"
      phx-hook="IosSplashInteractive"
      aria-labelledby="ios-hero-heading"
    >
      <%!-- Section 1: 3-Card Bento Hero --%>
      <section class="ios-section ios-hero" aria-label="Regents Mobile overview">
        <div class="ios-hero-grid">
          <%!-- Hero Left Card: App Icon, Two-Tone H1, CTAs & Capability Badges --%>
          <article class="ios-bento-card ios-hero-card ios-hero-card--intro">
            <div class="ios-hero-intro__top">
              <.app_icon size="lg" />
              <span class="ios-build-pill">{@build_label}</span>
            </div>

            <div class="ios-hero-intro__copy">
              <h1 id="ios-hero-heading" class="ios-hero-title" tabindex="-1">
                <span class="ios-hero-title__lead">{Ios.heading_lead()}</span>
                <span class="ios-hero-title__muted">{Ios.heading_muted()}</span>
              </h1>
              <p class="ios-hero-lead">
                Complementary to Regents Cloak on macOS, Windows, and Linux: offline on-device AI chat, gasless Base USDC, biometric Slide-to-Sign, and zero-config Cloak Desktop companion control for iOS and Android.
              </p>
            </div>

            <div class="ios-hero-actions">
              <%= if @direct_testflight? do %>
                <a
                  id="ios-hero-primary-cta"
                  class="ios-pill-btn ios-pill-btn--primary"
                  href={@testflight_url}
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  <.apple_glyph />
                  <span>Join TestFlight</span>
                  <span class="visually-hidden">, opens in a new tab</span>
                </a>
              <% else %>
                <a
                  id="ios-hero-primary-cta"
                  class="ios-pill-btn ios-pill-btn--primary"
                  href="#ios-testflight-invite"
                >
                  <.apple_glyph />
                  <span>Request TestFlight Invite</span>
                </a>
              <% end %>

              <a
                id="mobile-hero-android-cta"
                class="ios-pill-btn ios-pill-btn--android"
                href={@android_release.apk_url}
                download={@android_release.apk_filename}
                rel="noopener noreferrer"
              >
                <.android_glyph />
                <span>Android — Alpha testing: direct download</span>
              </a>

              <a class="ios-pill-btn ios-pill-btn--dark" href={Ios.changelog_path()}>
                <span>Changelog</span>
              </a>
              <a class="ios-pill-btn ios-pill-btn--dark" href={Ios.docs_path()}>
                <span>Docs</span>
              </a>
              <a class="ios-pill-btn ios-pill-btn--dark" href={@android_release.guide_path}>
                <span>Android Guide</span>
              </a>
            </div>

            <ul class="ios-cap-badges" aria-label="Key capabilities">
              <li :for={badge <- @capabilities} class="ios-cap-badge">{badge}</li>
            </ul>
          </article>

          <%!-- Hero Center Card: WGSL Aurora + Live Cloak Mac Companion --%>
          <article
            id="ios-hero-companion-shader"
            class="ios-bento-card ios-hero-card ios-hero-card--companion ios-shader-host"
            phx-hook="IosHeroShader"
            phx-mounted={JS.ignore_attributes(["data-ios-hero-ready"])}
            data-ios-shader-variant="companion"
            data-ios-chapter="lilac"
          >
            <div class="ios-shader-still ios-shader-still--companion" aria-hidden="true"></div>
            <canvas
              id="ios-hero-companion-canvas"
              class="ios-shader-canvas"
              phx-update="ignore"
              aria-hidden="true"
            ></canvas>

            <div class="ios-card-foreground ios-companion-shell">
              <div class="ios-companion-head">
                <span class="ios-kicker-tag">Cloak Desktop Companion</span>
                <span class="ios-live-pill">LAN · 4ms</span>
              </div>

              <div class="ios-companion-panel">
                <div class="ios-companion-panel__top">
                  <div>
                    <p class="ios-companion-panel__title">Cloak Desktop · macOS / Win / Linux</p>
                    <p class="ios-companion-panel__sub">
                      <code>_cloak-handoff._tcp</code> · Tailscale failover ready
                    </p>
                  </div>
                  <span class="ios-mini-chip ios-mini-chip--lilac">Paired</span>
                </div>

                <ul class="ios-vault-list" aria-label="Cloak Desktop local wallets">
                  <li :for={wallet <- @companion_wallets} class="ios-vault-row">
                    <div class="ios-vault-row__meta">
                      <div>
                        <p class="ios-vault-row__name">{wallet.name}</p>
                        <p class="ios-vault-row__rail">{wallet.rail}</p>
                      </div>
                    </div>
                    <div class="ios-vault-row__right">
                      <span class="ios-vault-row__bal">{wallet.balance}</span>
                      <span class="ios-vault-row__status">{wallet.status}</span>
                    </div>
                  </li>
                </ul>

                <div class="ios-companion-refill">
                  <div class="ios-companion-refill__text">
                    <span class="ios-companion-refill__label">1-tap iPhone refill</span>
                    <span class="ios-companion-refill__sub">Base Smart Account → Cloak Desktop</span>
                  </div>
                  <span class="ios-refill-chip">Refill · Gasless</span>
                </div>
              </div>
            </div>
          </article>

          <%!-- Hero Right Card: WGSL Chapter Field + Interactive iPhone Twin --%>
          <article
            id="ios-hero-phone-shader"
            class="ios-bento-card ios-hero-card ios-hero-card--phone ios-shader-host"
            phx-hook="IosHeroShader"
            phx-mounted={JS.ignore_attributes(["data-ios-hero-ready"])}
            data-ios-shader-variant="phone"
            data-ios-chapter="lime"
          >
            <div class="ios-shader-still ios-shader-still--phone" aria-hidden="true"></div>
            <canvas
              id="ios-hero-phone-canvas"
              class="ios-shader-canvas"
              phx-update="ignore"
              aria-hidden="true"
            ></canvas>

            <div class="ios-card-foreground ios-phone-stage">
              <div class="ios-phone-frame" aria-label="Interactive Regents iPhone preview">
                <div class="ios-phone-status" aria-hidden="true">
                  <span class="ios-phone-status__time">9:41</span>
                  <span class="ios-phone-island">
                    <span class="ios-phone-island__lens"></span>
                  </span>
                  <span class="ios-phone-status__icons">
                    <span>5G</span>
                    <span class="ios-phone-battery"><i></i></span>
                  </span>
                </div>

                <div class="ios-phone-screens">
                  <%!-- Tab 1: Wallet (lime chapter) --%>
                  <div
                    class="ios-phone-panel"
                    data-ios-phone-panel="wallet"
                    data-active="true"
                    role="tabpanel"
                    aria-label="Wallet screen"
                  >
                    <div class="ios-screen-head">
                      <span class="ios-screen-kicker">Base Smart Account</span>
                      <span class="ios-screen-pill ios-screen-pill--lime">Gasless</span>
                    </div>
                    <div class="ios-wallet-hero">
                      <p class="ios-wallet-amount">
                        1,248.50 <span class="ios-wallet-unit">USDC</span>
                      </p>
                      <p class="ios-wallet-sub">Unified Regents Account · Base Mainnet</p>
                    </div>
                    <div class="ios-wallet-actions">
                      <span class="ios-phone-action ios-phone-action--solid">Add Funds</span>
                      <span class="ios-phone-action">Send</span>
                      <span class="ios-phone-action">Scan QR</span>
                    </div>
                    <div class="ios-phone-drawer">
                      <div class="ios-phone-drawer__head">
                        <span>Connected vaults</span>
                        <span class="ios-phone-drawer__count">3 active</span>
                      </div>
                      <div class="ios-phone-drawer__row">
                        <span>Boundless Tempo</span>
                        <span>$84.20</span>
                      </div>
                      <div class="ios-phone-drawer__row">
                        <span>Surplus Base</span>
                        <span>$312.00</span>
                      </div>
                      <div class="ios-phone-drawer__row">
                        <span>Venice x402</span>
                        <span>42.8 DIEM</span>
                      </div>
                    </div>
                  </div>

                  <%!-- Tab 2: Chat (lilac chapter) --%>
                  <div
                    class="ios-phone-panel"
                    data-ios-phone-panel="chat"
                    data-active="false"
                    role="tabpanel"
                    aria-label="On-device Inkling chat screen"
                    hidden
                  >
                    <div class="ios-screen-head">
                      <span class="ios-screen-kicker">Inkling 2 Mini</span>
                      <span class="ios-screen-pill ios-screen-pill--lilac">Offline · MLX</span>
                    </div>
                    <div class="ios-chat-stream">
                      <div class="ios-chat-msg ios-chat-msg--user">
                        Summarize Q4 treasury spend across our paired Base agents.
                      </div>
                      <div class="ios-chat-msg ios-chat-msg--ai">
                        <span class="ios-chat-msg__badge">On-device · 0 bytes sent</span>
                        <p>
                          Across 3 paired agents, Base USDC spend totaled $142.80 this week — 68% under your daily guardrails with zero rejected signatures.
                        </p>
                      </div>
                    </div>
                    <div class="ios-chat-composer">
                      <span>Ask Inkling offline…</span>
                      <span class="ios-chat-speed">MLX · Local</span>
                    </div>
                  </div>

                  <%!-- Tab 3: Agents (coral chapter) --%>
                  <div
                    class="ios-phone-panel"
                    data-ios-phone-panel="agents"
                    data-active="false"
                    role="tabpanel"
                    aria-label="Agents spend guardrails screen"
                    hidden
                  >
                    <div class="ios-screen-head">
                      <span class="ios-screen-kicker">Spend Guardrails</span>
                      <span class="ios-screen-pill ios-screen-pill--coral">Enforced</span>
                    </div>
                    <div class="ios-guard-card">
                      <div class="ios-guard-card__top">
                        <span>Daily combined spend</span>
                        <strong>$14.20 / $50.00</strong>
                      </div>
                      <div class="ios-meter-track" aria-hidden="true">
                        <span class="ios-meter-fill ios-meter-fill--coral"></span>
                      </div>
                    </div>
                    <div class="ios-agent-mini-list">
                      <div class="ios-agent-mini">
                        <div>
                          <p class="ios-agent-mini__name">Hermes Coder</p>
                          <p class="ios-agent-mini__sub">Venice x402 · $9.40 today</p>
                        </div>
                        <span class="ios-kill-pill">Pause</span>
                      </div>
                      <div class="ios-agent-mini">
                        <div>
                          <p class="ios-agent-mini__name">Cloak Desktop</p>
                          <p class="ios-agent-mini__sub">Bonjour LAN · $4.80 today</p>
                        </div>
                        <span class="ios-kill-pill">Pause</span>
                      </div>
                    </div>
                  </div>

                  <%!-- Tab 4: Requests (lilac chapter + interactive Slide-to-Sign) --%>
                  <div
                    class="ios-phone-panel"
                    data-ios-phone-panel="requests"
                    data-active="false"
                    role="tabpanel"
                    aria-label="Slide to sign payment request screen"
                    hidden
                  >
                    <div class="ios-screen-head">
                      <span class="ios-screen-kicker">Payment Request</span>
                      <span class="ios-screen-pill ios-screen-pill--lilac">Face ID</span>
                    </div>
                    <div class="ios-req-card">
                      <p class="ios-req-card__merchant">Venice x402 Top-Up</p>
                      <p class="ios-req-card__amount">12.00 USDC</p>
                      <p class="ios-req-card__meta">Base Smart Account · Gasless · Within cap</p>
                    </div>

                    <div
                      class="ios-slide-demo"
                      data-ios-slide-demo
                      data-signed="false"
                    >
                      <div class="ios-slide-track" data-ios-slide-track>
                        <div class="ios-slide-fill" data-ios-slide-fill aria-hidden="true"></div>
                        <span class="ios-slide-label" data-ios-slide-label>
                          Slide to Sign · Face ID
                        </span>
                        <button
                          type="button"
                          class="ios-slide-thumb"
                          data-ios-slide-thumb
                          aria-label="Slide or press to simulate Face ID signing"
                        >
                          <.faceid_glyph />
                        </button>
                      </div>
                      <p class="ios-slide-status" data-ios-slide-status aria-live="polite">
                        Drag handle across to sign on Base
                      </p>
                    </div>
                  </div>
                </div>

                <div class="ios-phone-tabbar" role="tablist" aria-label="iPhone screens">
                  <button
                    :for={{tab, idx} <- Enum.with_index(@phone_tabs)}
                    type="button"
                    class="ios-phone-tab"
                    role="tab"
                    data-ios-phone-tab={tab.id}
                    data-ios-chapter={tab.chapter}
                    data-active={if(idx == 0, do: "true", else: "false")}
                    aria-selected={if(idx == 0, do: "true", else: "false")}
                  >
                    <.phone_tab_icon id={tab.id} />
                    <span>{tab.label}</span>
                  </button>
                </div>
              </div>
            </div>
          </article>
        </div>
      </section>

      <%!-- Section 2: 60-Second First Dollar Statement + Interactive Funding Rail --%>
      <section class="ios-section ios-story-row" aria-labelledby="ios-story-heading">
        <div class="ios-bento-card ios-story-card">
          <div class="ios-story-top">
            <div class="ios-story-copy">
              <h2 id="ios-story-heading" class="ios-section-title">
                <span>From TestFlight to funded Base USDC in under a minute.</span>
                <span class="ios-section-title__muted">
                  Zero seed phrases. Zero gas prompts. Hardware-attested from tap one.
                </span>
              </h2>
            </div>

            <button
              id="ios-motion-toggle"
              type="button"
              class="ios-motion-btn"
              data-ios-motion-toggle
              aria-pressed="false"
            >
              <span data-ios-motion-label>Pause motion</span>
            </button>
          </div>

          <ol class="ios-flow-grid">
            <li :for={step <- @onboarding_steps} class="ios-flow-step">
              <div class="ios-flow-step__head">
                <span class="ios-flow-step__num">{step.step}</span>
                <span class="ios-flow-step__kicker">{step.kicker}</span>
              </div>
              <h3 class="ios-flow-step__title">{step.title}</h3>
              <p class="ios-flow-step__body">{step.body}</p>
            </li>
          </ol>
        </div>
      </section>

      <%!-- Section 3: Interactive 6-Row Accordion + Live Twin with IosMatrixShader --%>
      <section class="ios-section ios-accordion-section" aria-labelledby="ios-accordion-heading">
        <div class="ios-bento-card ios-accordion-card">
          <div class="ios-accordion-card__head">
            <h2 id="ios-accordion-heading" class="ios-section-title">
              <span>An iPhone built to drive your agents and Cloak Desktop.</span>
            </h2>
          </div>

          <div class="ios-accordion-grid">
            <div class="ios-accordion-list">
              <div
                :for={item <- @accordion_items}
                class="ios-acc-row"
                data-ios-accordion-item={item.index}
                data-active={if(item.index == 0, do: "true", else: "false")}
              >
                <button
                  type="button"
                  class="ios-acc-trigger"
                  data-ios-accordion-trigger={item.index}
                  aria-expanded={if(item.index == 0, do: "true", else: "false")}
                  aria-controls={"ios-acc-body-#{item.index}"}
                >
                  <span class="ios-acc-trigger__title">{item.title}</span>
                  <span class="ios-acc-trigger__chevron" aria-hidden="true">
                    <svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.6">
                      <path d="M4 6l4 4 4-4" stroke-linecap="round" stroke-linejoin="round" />
                    </svg>
                  </span>
                </button>
                <div
                  id={"ios-acc-body-#{item.index}"}
                  class="ios-acc-body"
                  data-ios-accordion-body={item.index}
                  hidden={item.index != 0}
                >
                  <p>{item.summary}</p>
                </div>
              </div>
            </div>

            <div
              id="ios-accordion-matrix-shader"
              class="ios-accordion-stage ios-shader-host"
              phx-hook="IosMatrixShader"
              phx-mounted={JS.ignore_attributes(["data-ios-matrix-ready"])}
              data-ios-shader-variant="matrix"
              data-ios-active-row="0"
            >
              <div class="ios-shader-still ios-shader-still--matrix" aria-hidden="true"></div>
              <canvas
                id="ios-accordion-matrix-canvas"
                class="ios-shader-canvas"
                phx-update="ignore"
                aria-hidden="true"
              ></canvas>

              <div class="ios-card-foreground ios-stage-viewport">
                <%!-- Stage 0: Slide-to-Sign --%>
                <div
                  class="ios-stage-panel"
                  data-ios-accordion-stage="0"
                  data-active="true"
                >
                  <span class="ios-stage-badge">Face ID · Secure Enclave</span>
                  <div class="ios-stage-card">
                    <p class="ios-stage-card__kicker">Pending signature</p>
                    <h3 class="ios-stage-card__title">Venice x402 Top-Up</h3>
                    <p class="ios-stage-card__value">12.00 USDC</p>
                    <div class="ios-stage-pills">
                      <span>Base Smart Account</span>
                      <span>$0.00 gas</span>
                      <span>Policy OK</span>
                    </div>
                    <div class="ios-stage-fake-slider" aria-hidden="true">
                      <span class="ios-stage-fake-slider__knob"><.faceid_glyph /></span>
                      <span>Slide to Sign with Face ID</span>
                    </div>
                  </div>
                </div>

                <%!-- Stage 1: Universal 4-in-1 QR Scanner --%>
                <div
                  class="ios-stage-panel"
                  data-ios-accordion-stage="1"
                  data-active="false"
                  hidden
                >
                  <span class="ios-stage-badge">Universal 4-in-1 QR</span>
                  <div class="ios-stage-card">
                    <div class="ios-qr-frame" aria-hidden="true">
                      <span class="ios-qr-corner ios-qr-corner--tl"></span>
                      <span class="ios-qr-corner ios-qr-corner--tr"></span>
                      <span class="ios-qr-corner ios-qr-corner--bl"></span>
                      <span class="ios-qr-corner ios-qr-corner--br"></span>
                      <code>regents://pair/siwa</code>
                    </div>
                    <ul class="ios-stage-list">
                      <li><span>regents.sh Web Sign-In</span><code>Passkey</code></li>
                      <li><span>Cloak Desktop Companion</span><code>LAN / TS</code></li>
                      <li><span>Agent Pairing</span><code>SIWA</code></li>
                      <li><span>Base Payment URI</span><code>EIP-681</code></li>
                    </ul>
                  </div>
                </div>

                <%!-- Stage 2: Cloak Local Wallets in Your Pocket --%>
                <div
                  class="ios-stage-panel"
                  data-ios-accordion-stage="2"
                  data-active="false"
                  hidden
                >
                  <span class="ios-stage-badge">Bonjour LAN · Tailscale Failover</span>
                  <div class="ios-stage-card">
                    <p class="ios-stage-card__kicker">Connected Vaults</p>
                    <h3 class="ios-stage-card__title">Cloak Desktop (macOS / Win / Linux)</h3>
                    <ul class="ios-stage-list">
                      <li><span>Boundless Tempo</span><code>$84.20</code></li>
                      <li><span>Surplus Base</span><code>$312.00</code></li>
                      <li><span>Venice DIEM</span><code>42.8 DIEM</code></li>
                      <li><span>.cloakvault Guardian</span><code>Enclave</code></li>
                    </ul>
                  </div>
                </div>

                <%!-- Stage 3: Just-in-Time Funding Waterfall --%>
                <div
                  class="ios-stage-panel"
                  data-ios-accordion-stage="3"
                  data-active="false"
                  hidden
                >
                  <span class="ios-stage-badge">Inline Funding Waterfall</span>
                  <div class="ios-stage-card">
                    <p class="ios-stage-card__kicker">Zero abandoned checkouts</p>
                    <h3 class="ios-stage-card__title">Shortfall resolved in place</h3>
                    <ul class="ios-stage-list">
                      <li><span>1. Smart Account balance</span><code>$8.50</code></li>
                      <li><span>2. Coinbase App2App top-up</span><code>+$10.00</code></li>
                      <li><span>3. Request #418 settled</span><code>12.00 USDC</code></li>
                    </ul>
                  </div>
                </div>

                <%!-- Stage 4: Spend Guardrails & Kill Switch --%>
                <div
                  class="ios-stage-panel"
                  data-ios-accordion-stage="4"
                  data-active="false"
                  hidden
                >
                  <span class="ios-stage-badge">Fail-Closed Policy</span>
                  <div class="ios-stage-card">
                    <p class="ios-stage-card__kicker">Per-agent ceilings</p>
                    <h3 class="ios-stage-card__title">Live Daily Guardrails</h3>
                    <div class="ios-stage-meter-group">
                      <div class="ios-stage-meter">
                        <div class="ios-stage-meter__row">
                          <span>Hermes Coder</span>
                          <code>$9.40 / $30</code>
                        </div>
                        <div class="ios-meter-track">
                          <span class="ios-meter-fill ios-meter-fill--lilac"></span>
                        </div>
                      </div>
                      <div class="ios-stage-meter">
                        <div class="ios-stage-meter__row">
                          <span>Cloak Incognito Gateway</span>
                          <code>$4.80 / $20</code>
                        </div>
                        <div class="ios-meter-track">
                          <span class="ios-meter-fill ios-meter-fill--lime"></span>
                        </div>
                      </div>
                    </div>
                  </div>
                </div>

                <%!-- Stage 5: Widgets, Dynamic Island & Action Button --%>
                <div
                  class="ios-stage-panel"
                  data-ios-accordion-stage="5"
                  data-active="false"
                  hidden
                >
                  <span class="ios-stage-badge">iOS 18+ System Extensions</span>
                  <div class="ios-stage-card">
                    <div class="ios-island-preview">
                      <span class="ios-island-preview__name">Inkling 2 Mini</span>
                      <code class="ios-island-preview__val">SHA-256 ✓</code>
                    </div>
                    <div class="ios-stage-pills">
                      <span>Lock Screen Widgets</span>
                      <span>Control Center</span>
                      <span>Action Button</span>
                      <span>Share Extension</span>
                    </div>
                  </div>
                </div>
              </div>
            </div>
          </div>
        </div>
      </section>

      <%!-- Section 4: Pair Row (Surface Switcher + 3D Hardware-Security Stack) --%>
      <section class="ios-section ios-pair-section" aria-label="Surfaces and hardware security">
        <div class="ios-pair-row">
          <%!-- Left Card: Surface Switcher --%>
          <article class="ios-bento-card ios-surfaces-card">
            <h2 class="ios-card-heading">Made for every surface you carry.</h2>

            <div class="ios-surface-tabs" role="tablist" aria-label="Apple surfaces">
              <button
                :for={{surface, idx} <- Enum.with_index(@surfaces)}
                type="button"
                class="ios-surface-tab"
                role="tab"
                data-ios-surface-tab={surface.id}
                data-active={if(idx == 0, do: "true", else: "false")}
                aria-selected={if(idx == 0, do: "true", else: "false")}
              >
                {surface.label}
              </button>
            </div>

            <div class="ios-surface-panels">
              <div
                :for={{surface, idx} <- Enum.with_index(@surfaces)}
                class="ios-surface-panel"
                data-ios-surface-panel={surface.id}
                data-active={if(idx == 0, do: "true", else: "false")}
                role="tabpanel"
                hidden={idx != 0}
              >
                <p class="ios-surface-panel__eyebrow">{surface.eyebrow}</p>
                <h3 class="ios-surface-panel__title">{surface.headline}</h3>
                <p class="ios-surface-panel__body">{surface.body}</p>
                <dl class="ios-surface-metrics">
                  <div :for={metric <- surface.metrics} class="ios-surface-metric">
                    <dt>{metric.label}</dt>
                    <dd>{metric.value}</dd>
                  </div>
                </dl>
              </div>
            </div>
          </article>

          <%!-- Right Card: 3D Translucent Stacked Hardware-Security Layers + IosMatrixShader Sheen --%>
          <article
            id="ios-stack-sheen-shader"
            class="ios-bento-card ios-stack-card ios-shader-host"
            phx-hook="IosMatrixShader"
            phx-mounted={JS.ignore_attributes(["data-ios-matrix-ready"])}
            data-ios-shader-variant="sheen"
          >
            <div class="ios-shader-still ios-shader-still--sheen" aria-hidden="true"></div>
            <canvas
              id="ios-stack-sheen-canvas"
              class="ios-shader-canvas"
              phx-update="ignore"
              aria-hidden="true"
            ></canvas>

            <div class="ios-card-foreground ios-stack-foreground">
              <div class="ios-stack-head">
                <h2 class="ios-card-heading">Four layers of hardware-bound security.</h2>
              </div>

              <div class="ios-stack-stage" data-ios-stack-stage>
                <div
                  :for={layer <- @security_layers}
                  class={["ios-stack-layer", "ios-stack-layer--#{layer.index}"]}
                  data-ios-stack-layer={layer.index}
                >
                  <div class="ios-stack-layer__head">
                    <span class="ios-stack-layer__badge">{layer.badge}</span>
                    <span class="ios-stack-layer__title">{layer.title}</span>
                  </div>
                  <p class="ios-stack-layer__detail">{layer.detail}</p>
                </div>
              </div>
            </div>
          </article>
        </div>
      </section>

      <%!-- Section 5: Floating Protocol & Privacy Capsules --%>
      <section class="ios-section ios-capsules-section" aria-labelledby="ios-privacy-heading">
        <div class="ios-bento-card ios-capsules-card">
          <div class="ios-capsules-head">
            <h2 id="ios-privacy-heading" class="ios-section-title">
              <span>Built on open rails.</span>
              <span class="ios-section-title__muted">Shielded at the hardware boundary.</span>
            </h2>
          </div>

          <ul class="ios-capsules-cloud" aria-label="Supported protocols and runtimes">
            <li
              :for={cap <- @capsules}
              class={["ios-capsule", "ios-capsule--#{cap.accent}"]}
            >
              <span>{cap.label}</span>
            </li>
          </ul>

          <div class="ios-privacy-grid">
            <article :for={pillar <- @privacy_pillars} class="ios-privacy-col">
              <p class="ios-eyebrow">{pillar.eyebrow}</p>
              <h3>{pillar.title}</h3>
              <p>{pillar.body}</p>
            </article>
          </div>
        </div>
      </section>

      <%!-- Section 6: 4x2 Apple-Native Craft Grid --%>
      <section class="ios-section ios-features-section" aria-labelledby="ios-features-heading">
        <div class="ios-bento-card ios-features-card">
          <div class="ios-features-head">
            <h2 id="ios-features-heading" class="ios-section-title">
              <span>Every detail tuned for iPhone.</span>
            </h2>
          </div>

          <div class="ios-craft-grid">
            <article :for={card <- @craft_grid} class="ios-craft-item">
              <span class="ios-craft-item__icon" aria-hidden="true">
                <.craft_icon kind={card.icon} />
              </span>
              <h3 class="ios-craft-item__title">{card.title}</h3>
              <p class="ios-craft-item__body">{card.body}</p>
            </article>
          </div>
        </div>
      </section>

      <%!-- Section 7: Bottom iOS TestFlight & Android Alpha Conversion CTA --%>
      <section
        id="ios-testflight-invite"
        class="ios-section ios-cta-section"
        aria-labelledby="ios-cta-heading"
      >
        <div class="ios-bento-card ios-cta">
          <.app_icon size="md" />
          <p class="ios-eyebrow">
            iOS {@latest_release.version} ({Date.to_iso8601(@latest_release.date)}) · Android {@android_release.tag} Alpha
          </p>
          <h2 id="ios-cta-heading" class="ios-cta__title">Try Regents Mobile on iOS &amp; Android</h2>
          <p class="ios-cta__lead">
            iOS requires iOS 18+ (8 GB+ RAM iPhone for offline Inkling 2 Mini). Android Alpha requires Android 11+ ARM64 (7.5 GB+ RAM for offline models).
          </p>

          <div class="ios-cta__actions">
            <a
              id="ios-cta-testflight-link"
              class="ios-pill-btn ios-pill-btn--primary"
              href={@testflight_url}
              target="_blank"
              rel="noopener noreferrer"
            >
              <.apple_glyph />
              <span>{if(@direct_testflight?, do: "Join TestFlight Now", else: "Get Apple TestFlight")}</span>
              <span class="visually-hidden">, opens in a new tab</span>
            </a>

            <a
              id="mobile-cta-android-link"
              class="ios-pill-btn ios-pill-btn--android"
              href={@android_release.apk_url}
              download={@android_release.apk_filename}
              rel="noopener noreferrer"
            >
              <.android_glyph />
              <span>Android — Alpha testing: direct download</span>
            </a>
          </div>

          <p class="ios-cta__android-note">
            Android signed APK ({@android_release.apk_size_label} · Zero Firebase) ·
            <a href={@android_release.guide_path}>Install guide</a>
            ·
            <a href={@android_release.sums_url} target="_blank" rel="noopener noreferrer">
              SHA256SUMS.txt<span class="visually-hidden">, opens in a new tab</span>
            </a>
          </p>

          <div class="ios-cta__invite">
            <p class="ios-cta__invite-label">
              Need an iOS invite link sent to your Apple ID email? Drop it below for the next TestFlight wave.
            </p>
            <%= if @subscribe_status == :subscribed do %>
              <p id="ios-invite-confirmed" class="ios-cta__confirmed" role="status">
                You're on the TestFlight invite list — we'll send your Regents iOS invite as soon as the next wave opens.
              </p>
            <% else %>
              <form
                id="ios-testflight-form"
                class="ios-cta__form"
                phx-submit="subscribe_ios_testflight"
              >
                <label for="ios-testflight-email" class="visually-hidden">
                  Your Apple ID email address
                </label>
                <input
                  id="ios-testflight-email"
                  class="ios-cta__input"
                  type="email"
                  name="email"
                  value={@subscribe_email}
                  placeholder="you@icloud.com"
                  autocomplete="email"
                  required
                />
                <button class="ios-pill-btn ios-pill-btn--primary ios-cta__submit" type="submit">
                  Request Invite
                </button>
              </form>
              <p :if={@subscribe_error} id="ios-invite-error" class="ios-cta__error" role="alert">
                {@subscribe_error}
              </p>
            <% end %>
          </div>

          <nav class="ios-cta__links" aria-label="Regents Mobile resources">
            <a href={Ios.changelog_path()}>iOS Changelog</a>
            <span aria-hidden="true">·</span>
            <a href={@android_release.guide_path}>Android Install Guide</a>
            <span aria-hidden="true">·</span>
            <a href={Ios.cloak_path()}>Cloak Desktop</a>
            <span aria-hidden="true">·</span>
            <a href={Ios.docs_path()}>iPhone Docs</a>
            <span aria-hidden="true">·</span>
            <a href={Ios.source_url()} target="_blank" rel="noopener noreferrer">
              iOS GitHub<span class="visually-hidden">, opens in a new tab</span>
            </a>
            <span aria-hidden="true">·</span>
            <a href={Ios.android_source_url()} target="_blank" rel="noopener noreferrer">
              Android GitHub<span class="visually-hidden">, opens in a new tab</span>
            </a>
          </nav>
        </div>
      </section>
    </section>
    """
  end

  attr :size, :string, default: "lg"

  defp app_icon(assigns) do
    ~H"""
    <span class={["ios-app-icon", "ios-app-icon--#{@size}"]} aria-hidden="true">
      <svg viewBox="0 0 88 88" fill="none" focusable="false">
        <defs>
          <linearGradient
            id={"ios-icon-bg-#{@size}"}
            x1="12"
            y1="6"
            x2="76"
            y2="84"
            gradientUnits="userSpaceOnUse"
          >
            <stop offset="0%" class="ios-icon-stop-a" />
            <stop offset="52%" class="ios-icon-stop-b" />
            <stop offset="100%" class="ios-icon-stop-c" />
          </linearGradient>
        </defs>
        <rect x="2" y="2" width="84" height="84" rx="20" fill={"url(#ios-icon-bg-#{@size})"} />
        <rect
          x="2.75"
          y="2.75"
          width="82.5"
          height="82.5"
          rx="19.25"
          class="ios-icon-stroke"
          stroke-width="1.5"
        />
        <g transform="translate(18 29) scale(0.29)" class="ios-icon-crown">
          <rect x="0" y="0" width="34" height="34" rx="4" />
          <rect x="72" y="0" width="34" height="34" rx="4" />
          <rect x="144" y="0" width="34" height="34" rx="4" />
          <rect x="0" y="36" width="34" height="34" rx="4" />
          <rect x="36" y="36" width="34" height="34" rx="4" />
          <rect x="72" y="36" width="34" height="34" rx="4" />
          <rect x="108" y="36" width="34" height="34" rx="4" />
          <rect x="144" y="36" width="34" height="34" rx="4" />
          <rect x="0" y="72" width="34" height="34" rx="4" />
          <rect x="36" y="72" width="34" height="34" rx="4" />
          <rect x="72" y="72" width="34" height="34" rx="4" />
          <rect x="108" y="72" width="34" height="34" rx="4" />
          <rect x="144" y="72" width="34" height="34" rx="4" />
        </g>
      </svg>
    </span>
    """
  end

  defp apple_glyph(assigns) do
    ~H"""
    <svg
      class="ios-glyph"
      viewBox="0 0 24 24"
      fill="currentColor"
      aria-hidden="true"
      focusable="false"
    >
      <path d="M16.365 1.43c0 1.14-.465 2.21-1.225 3.01-.785.83-2.065 1.47-3.175 1.38-.14-1.1.415-2.26 1.15-3.01.79-.82 2.14-1.43 3.25-1.38zm3.315 16.09c-.525 1.16-.775 1.68-1.45 2.71-.94 1.42-2.265 3.19-3.905 3.21-1.46.02-1.835-.95-3.815-.94-1.98.01-2.395.96-3.855.94-1.64-.02-2.895-1.62-3.835-3.04-2.63-3.99-2.905-8.68-1.285-11.17 1.15-1.77 2.97-2.81 4.68-2.81 1.74 0 2.835.96 4.275.96 1.395 0 2.245-.96 4.26-.96 1.52 0 3.13.83 4.28 2.26-3.76 2.06-3.15 7.42.655 8.84z" />
    </svg>
    """
  end

  defp android_glyph(assigns) do
    ~H"""
    <svg
      class="ios-glyph"
      viewBox="0 0 18 18"
      fill="currentColor"
      aria-hidden="true"
      focusable="false"
    >
      <path d="M12.9 5.5 14 3.6a.45.45 0 1 0-.78-.45l-1.14 1.97a6.6 6.6 0 0 0-6.16 0L4.78 3.15A.45.45 0 1 0 4 3.6l1.1 1.9A6.35 6.35 0 0 0 2.2 10.7h13.6a6.35 6.35 0 0 0-2.9-5.2ZM6.4 8.7a.75.75 0 1 1 0-1.5.75.75 0 0 1 0 1.5Zm5.2 0a.75.75 0 1 1 0-1.5.75.75 0 0 1 0 1.5Z" />
      <rect x="2.2" y="11.8" width="13.6" height="3.2" rx="1.6" />
    </svg>
    """
  end

  defp faceid_glyph(assigns) do
    ~H"""
    <svg
      class="ios-glyph"
      viewBox="0 0 20 20"
      fill="none"
      stroke="currentColor"
      stroke-width="1.5"
      stroke-linecap="round"
      stroke-linejoin="round"
      aria-hidden="true"
      focusable="false"
    >
      <path d="M3 6.5V4.5A1.5 1.5 0 0 1 4.5 3h2" />
      <path d="M13.5 3h2A1.5 1.5 0 0 1 17 4.5v2" />
      <path d="M17 13.5v2a1.5 1.5 0 0 1-1.5 1.5h-2" />
      <path d="M6.5 17h-2A1.5 1.5 0 0 1 3 15.5v-2" />
      <path d="M7.5 7.5v1.2M12.5 7.5v1.2M10 8v2.5h-.8M7.5 12.6a3.4 3.4 0 0 0 5 0" />
    </svg>
    """
  end

  attr :id, :string, required: true

  defp phone_tab_icon(%{id: "wallet"} = assigns) do
    ~H"""
    <svg viewBox="0 0 18 18" fill="none" stroke="currentColor" stroke-width="1.4" aria-hidden="true">
      <rect x="2.2" y="4.2" width="13.6" height="9.6" rx="2.2" />
      <path d="M11.5 9h4.3" stroke-linecap="round" />
    </svg>
    """
  end

  defp phone_tab_icon(%{id: "chat"} = assigns) do
    ~H"""
    <svg viewBox="0 0 18 18" fill="none" stroke="currentColor" stroke-width="1.4" aria-hidden="true">
      <path d="M3 9a6 6 0 1 1 2.1 4.6L2.8 14.5l.8-2.4A5.9 5.9 0 0 1 3 9Z" stroke-linejoin="round" />
    </svg>
    """
  end

  defp phone_tab_icon(%{id: "agents"} = assigns) do
    ~H"""
    <svg viewBox="0 0 18 18" fill="none" stroke="currentColor" stroke-width="1.4" aria-hidden="true">
      <path
        d="M9 2.5 14.5 5v4.3c0 3.2-2.2 5.3-5.5 6.2-3.3-.9-5.5-3-5.5-6.2V5L9 2.5Z"
        stroke-linejoin="round"
      />
    </svg>
    """
  end

  defp phone_tab_icon(assigns) do
    ~H"""
    <svg viewBox="0 0 18 18" fill="none" stroke="currentColor" stroke-width="1.4" aria-hidden="true">
      <path d="M4.5 9.2 7.6 12.3 13.8 6.1" stroke-linecap="round" stroke-linejoin="round" />
    </svg>
    """
  end

  attr :kind, :string, required: true

  defp craft_icon(%{kind: "swiftui"} = assigns) do
    ~H"""
    <svg
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      stroke-width="1.35"
      stroke-linecap="round"
      stroke-linejoin="round"
    >
      <rect x="6" y="2.5" width="12" height="19" rx="3" />
      <path d="M10 5.5h4M10.5 18.5h3" />
    </svg>
    """
  end

  defp craft_icon(%{kind: "metal"} = assigns) do
    ~H"""
    <svg
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      stroke-width="1.35"
      stroke-linecap="round"
      stroke-linejoin="round"
    >
      <path d="M12 3 4 7.5v9L12 21l8-4.5v-9L12 3Z" />
      <path d="M4 7.5 12 12l8-4.5M12 12v9" />
    </svg>
    """
  end

  defp craft_icon(%{kind: "inkling"} = assigns) do
    ~H"""
    <svg
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      stroke-width="1.35"
      stroke-linecap="round"
      stroke-linejoin="round"
    >
      <rect x="5" y="5" width="14" height="14" rx="3" />
      <path d="M9 9h6v6H9zM9 2.5v2.5M15 2.5v2.5M9 19v2.5M15 19v2.5M2.5 9H5M2.5 15H5M19 9h2.5M19 15h2.5" />
    </svg>
    """
  end

  defp craft_icon(%{kind: "coinbase"} = assigns) do
    ~H"""
    <svg
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      stroke-width="1.35"
      stroke-linecap="round"
      stroke-linejoin="round"
    >
      <circle cx="12" cy="12" r="9" />
      <path d="M14.8 9.2a4 4 0 1 0 0 5.6" />
    </svg>
    """
  end

  defp craft_icon(%{kind: "faceid"} = assigns) do
    ~H"""
    <.faceid_glyph />
    """
  end

  defp craft_icon(%{kind: "island"} = assigns) do
    ~H"""
    <svg
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      stroke-width="1.35"
      stroke-linecap="round"
      stroke-linejoin="round"
    >
      <rect x="3" y="4.5" width="18" height="6" rx="3" />
      <circle cx="7.5" cy="7.5" r="1" fill="currentColor" stroke="none" />
      <rect x="3" y="13.5" width="8" height="6" rx="2" />
      <rect x="13" y="13.5" width="8" height="6" rx="2" />
    </svg>
    """
  end

  defp craft_icon(%{kind: "cloak"} = assigns) do
    ~H"""
    <svg
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      stroke-width="1.35"
      stroke-linecap="round"
      stroke-linejoin="round"
    >
      <rect x="3" y="5" width="14" height="10" rx="2" />
      <path d="M2 18h16" />
      <rect x="15" y="10" width="6" height="10" rx="1.5" />
    </svg>
    """
  end

  defp craft_icon(assigns) do
    ~H"""
    <svg
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      stroke-width="1.35"
      stroke-linecap="round"
      stroke-linejoin="round"
    >
      <circle cx="12" cy="8.5" r="3.5" />
      <path d="M5 19.5a7 7 0 0 1 14 0" />
    </svg>
    """
  end
end
