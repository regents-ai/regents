defmodule RegentsWeb.MarketingProductLive do
  @moduledoc """
  The four framed product marketing pages (`/techtree`, `/keyfleet`,
  `/autolaunch`, `/patchbay`), each set in Techtree's framed format with its
  own brand ground, product colour, identity motif, second product row, huge
  footer name, and direct links into the consolidated local apps.
  """

  use RegentsWeb, :live_view

  alias Phoenix.LiveView.JS
  alias Regents.Techtree.Factory.AdoptionGate
  alias RegentsWeb.Autolaunch.Journey, as: AutolaunchJourney
  alias RegentsWeb.Cloak
  alias RegentsWeb.Cloak.CloakLive
  alias RegentsWeb.Components.Marketing
  alias RegentsWeb.Components.PatchbayHero
  alias RegentsWeb.Components.TelemetryCard
  alias RegentsWeb.Components.ThemeSwitch
  alias RegentsWeb.Components.ValueCardCatalog
  alias RegentsWeb.Components.ValueCards
  alias RegentsWeb.Ios
  alias RegentsWeb.Ios.IosLive
  alias RegentsWeb.Keyfleet.Journey, as: KeyfleetJourney
  alias RegentsWeb.Live.Session
  alias RegentsWeb.Patchbay.Journey, as: PatchbayJourney
  alias RegentsWeb.PublicDocuments
  alias RegentsWeb.Showcase.BreakUi
  alias RegentsWeb.Siwa.Marketing, as: SiwaMarketing
  alias RegentsWeb.Siwa.Pq, as: SiwaPq
  alias RegentsWeb.Siwa.Security, as: SiwaSecurity
  alias RegentsWeb.Techtree.BreakUiFixtures
  alias RegentsWeb.Techtree.Components.AdoptionGateEvidence
  alias RegentsWeb.Techtree.Journey, as: TechtreeJourney

  @impl true
  def mount(_params, session, socket) do
    product = socket.assigns.live_action

    cloak_route? =
      product in [:cloak, :cloak_releases, :cloak_download_hub, :cloak_download, :cloak_install]

    cloak_checksums = if cloak_route?, do: Cloak.release_checksums(), else: nil
    cloak_platform_releases = if cloak_route?, do: Cloak.platform_releases_snapshot(), else: nil
    ios_route? = product == :ios

    socket =
      socket
      |> assign(
        product: product,
        async_gens: %{},
        account_control: Session.account_control(session),
        book_call_url: book_call_url(),
        client_tag: Map.get(session, "client_tag", "anon"),
        subscribe_status: :idle,
        subscribe_error: nil,
        subscribe_email: "",
        cloak_hub_modal: nil,
        cloak_hub_platform: nil,
        cloak_github_stars: if(cloak_route?, do: Cloak.github_stars(), else: 0),
        cloak_checksums: cloak_checksums,
        cloak_platform_releases: cloak_platform_releases,
        cloak_release_tag: cloak_checksums && cloak_checksums.tag,
        cloak_visitor_os: Map.get(session, "visitor_os", "mac"),
        ios_testflight_url: if(ios_route?, do: Ios.testflight_url(), else: nil),
        ios_direct_testflight?: if(ios_route?, do: Ios.direct_testflight_invite?(), else: false),
        ios_latest_release: if(ios_route?, do: Ios.latest_release(), else: nil),
        android_release: if(ios_route?, do: Ios.android_release(), else: nil)
      )
      |> assign(PublicDocuments.page(product_path(product)))
      |> maybe_assign_patchbay_journey(product)
      |> maybe_assign_techtree_journey(product)
      |> maybe_assign_autolaunch_journey(product)
      |> maybe_assign_keyfleet_journey(product)
      |> maybe_assign_product_structured_data(product, cloak_checksums)
      |> maybe_refresh_cloak_stars(cloak_route?)
      |> maybe_refresh_cloak_release(product)

    {:ok, socket}
  end

  # The feeds Patchbay's scroll journey and its closing demo draw.
  defp maybe_assign_patchbay_journey(socket, :patchbay),
    do: assign(socket, :journey, PatchbayJourney.reading())

  defp maybe_assign_patchbay_journey(socket, _product), do: socket

  # The comparisons Techtree's scroll journey and its closing demo draw.
  defp maybe_assign_techtree_journey(socket, :techtree) do
    socket
    |> assign(:journey, TechtreeJourney.reading())
    |> assign(:adoption_gate_cards, AdoptionGate.evidence_cards())
  end

  defp maybe_assign_techtree_journey(socket, _product), do: socket

  # The catalogs Autolaunch's scroll journey and closing market desk draw.
  defp maybe_assign_autolaunch_journey(socket, :autolaunch),
    do: assign(socket, :journey, AutolaunchJourney.reading())

  defp maybe_assign_autolaunch_journey(socket, _product), do: socket

  # The catalogs Keyfleet's scroll journey and closing fleet board draw.
  defp maybe_assign_keyfleet_journey(socket, :keyfleet),
    do: assign(socket, :journey, KeyfleetJourney.reading())

  defp maybe_assign_keyfleet_journey(socket, _product), do: socket

  # Techtree's product cards, each with its picture in /images/value-cards/techtree.
  defp techtree_cards do
    [
      %{
        picture: "compare",
        name: "Skills",
        line: "Improve how an existing agent handles a particular workflow.",
        action: "See Skills",
        href: "/techtree/services/skills"
      },
      %{
        picture: "check",
        name: "Evals",
        line: "Build a reliable test for whether agents can do this job.",
        action: "See Evals",
        href: "/techtree/services/evals"
      },
      %{
        picture: "repo",
        name: "Environments",
        line: "Turn your workflow into repeatable practice for agents.",
        action: "See Environments",
        href: "/techtree/services/environments"
      },
      %{
        picture: "train",
        name: "Models",
        line: "A smaller model for the work you repeat.",
        action: "See Models",
        href: "/techtree/services/models"
      },
      %{
        picture: "watch",
        name: "Security",
        line: "Find and fix the security weaknesses that matter, once or every month.",
        action: "See Security",
        href: "/techtree/services/security"
      },
      %{
        picture: "wallet",
        name: "Wallet Bench",
        line: "See which coding agents can set up which wallet tools safely.",
        action: "See scores",
        href: "/techtree/wallet-bench"
      }
    ]
  end

  defp maybe_assign_product_structured_data(socket, :autolaunch, _checksums),
    do: assign(socket, :structured_data, PublicDocuments.structured_data("/autolaunch"))

  defp maybe_assign_product_structured_data(socket, :ios, _checksums),
    do: assign(socket, :structured_data, Ios.structured_data())

  defp maybe_assign_product_structured_data(socket, _product, nil), do: socket

  defp maybe_assign_product_structured_data(socket, _product, checksums),
    do: assign(socket, :structured_data, Cloak.structured_data(checksums))

  defp product_path(:cloak_releases), do: "/cloak/releases"
  defp product_path(:cloak_download_hub), do: "/cloak/download"
  defp product_path(:cloak_download), do: "/cloak/download/mac"
  defp product_path(:cloak_install), do: "/cloak/install"
  defp product_path(:ios), do: "/mobile"
  defp product_path(:siwa_security), do: "/siwa/security"
  defp product_path(:siwa_pq), do: "/siwa/pq"
  defp product_path(other), do: "/#{other}"

  defp maybe_refresh_cloak_stars(socket, false), do: socket

  defp maybe_refresh_cloak_stars(socket, true) do
    if connected?(socket) do
      maybe_start_async(socket, :cloak_github_stars, not Cloak.github_stars_fresh?(), fn ->
        Cloak.refresh_github_stars()
      end)
    else
      socket
    end
  end

  # Keep a single frozen release snapshot on `:cloak_download` so the displayed
  # DMG filename, checksum, and `shasum` command always match the exact file
  # `.AutoDownload` started downloading at mount.
  defp maybe_refresh_cloak_release(socket, product)
       when product in [:cloak, :cloak_releases, :cloak_download_hub, :cloak_install] do
    if connected?(socket) do
      socket
      |> maybe_start_async(:cloak_latest_release, not Cloak.latest_release_fresh?(), fn ->
        Cloak.refresh_latest_release()
      end)
      |> maybe_start_async(:cloak_platform_releases, not Cloak.platform_releases_fresh?(), fn ->
        Cloak.refresh_platform_releases()
      end)
    else
      socket
    end
  end

  defp maybe_refresh_cloak_release(socket, _product), do: socket

  defp maybe_start_async(socket, _key, false, _fun), do: socket

  defp maybe_start_async(socket, key, true, fun) do
    gens = Map.get(socket.assigns, :async_gens, %{})
    gen = Map.get(gens, key, 0) + 1

    socket
    |> assign(:async_gens, Map.put(gens, key, gen))
    |> start_async({key, gen}, fun)
  end

  defp current_async_gen?(socket, key, gen) do
    Map.get(Map.get(socket.assigns, :async_gens, %{}), key) == gen
  end

  @impl true
  def handle_params(params, _uri, %{assigns: %{product: :techtree}} = socket) do
    if BreakUi.enabled?() do
      case BreakUi.mode(params) do
        :demo ->
          {:noreply, assign(socket, :adoption_gate_cards, AdoptionGate.evidence_cards())}

        mode ->
          {:noreply, assign(socket, BreakUiFixtures.marketing_techtree_assigns(mode))}
      end
    else
      {:noreply, socket}
    end
  end

  def handle_params(_params, _uri, socket), do: {:noreply, socket}

  @impl true
  def handle_async({:cloak_github_stars, gen}, {:ok, {:ok, count}}, socket) do
    if current_async_gen?(socket, :cloak_github_stars, gen) do
      {:noreply, assign(socket, :cloak_github_stars, count)}
    else
      {:noreply, socket}
    end
  end

  def handle_async(
        {:cloak_latest_release, _gen},
        {:ok, {:ok, _release}},
        %{assigns: %{product: :cloak_download}} = socket
      ) do
    {:noreply, socket}
  end

  def handle_async({:cloak_latest_release, gen}, {:ok, {:ok, release}}, socket) do
    if current_async_gen?(socket, :cloak_latest_release, gen) do
      checksums = Cloak.release_checksums()

      {:noreply,
       assign(socket,
         cloak_checksums: checksums,
         cloak_release_tag: release.tag,
         structured_data: Cloak.structured_data(checksums)
       )}
    else
      {:noreply, socket}
    end
  end

  def handle_async(
        {:cloak_platform_releases, _gen},
        {:ok, {:ok, _releases}},
        %{assigns: %{product: :cloak_download}} = socket
      ) do
    {:noreply, socket}
  end

  def handle_async({:cloak_platform_releases, gen}, {:ok, {:ok, _releases}}, socket) do
    if current_async_gen?(socket, :cloak_platform_releases, gen) do
      {:noreply, assign(socket, :cloak_platform_releases, Cloak.platform_releases_snapshot())}
    else
      {:noreply, socket}
    end
  end

  def handle_async(_name, _result, socket) do
    {:noreply, socket}
  end

  @impl true
  def handle_event("open_cloak_hub_modal", %{"modal" => "updates"} = params, socket) do
    platform =
      case Map.get(params, "platform") do
        name when name in ["Windows", "Linux"] -> name
        _ -> "Cloak"
      end

    {:noreply,
     assign(socket,
       cloak_hub_modal: :updates,
       cloak_hub_platform: platform,
       subscribe_error: nil
     )}
  end

  def handle_event("close_cloak_hub_modal", _params, socket) do
    {:noreply, assign(socket, cloak_hub_modal: nil, cloak_hub_platform: nil)}
  end

  def handle_event("subscribe_cloak_updates", %{"email" => raw_email}, socket) do
    handle_updates_subscription(raw_email, socket)
  end

  def handle_event("subscribe_ios_testflight", %{"email" => raw_email}, socket) do
    handle_updates_subscription(raw_email, socket)
  end

  defp handle_updates_subscription(raw_email, socket) do
    email = String.trim(raw_email)

    case Regents.Updates.subscribe_to_updates(
           %{address: email, source: :cloak},
           context: %{client_key: socket.assigns.client_tag}
         ) do
      {:ok, _subscriber} ->
        {:noreply,
         assign(socket,
           subscribe_status: :subscribed,
           subscribe_error: nil,
           subscribe_email: ""
         )}

      {:error, %Ash.Error.Invalid{errors: [%{message: message} | _]}} when is_binary(message) ->
        {:noreply,
         assign(socket,
           subscribe_status: :idle,
           subscribe_error: message,
           subscribe_email: email
         )}

      {:error, _other} ->
        {:noreply,
         assign(socket,
           subscribe_status: :idle,
           subscribe_error: "Enter a valid email address and try again.",
           subscribe_email: email
         )}
    end
  end

  defp book_call_url do
    Application.get_env(:regents, :techtree_book_call) ||
      "https://calendly.com/techtree/agent-env-intro"
  end

  @impl true
  def render(%{product: :techtree} = assigns) do
    ~H"""
    <div id="marketing-techtree" data-marketing-page phx-hook="MarketingPage">
      <Marketing.symbols />
      <a class="skip" href="#main">Skip to content</a>

      <Marketing.bar
        current="techtree"
        cta_label="Book Call"
        cta_href={@book_call_url}
        cta_external
        cta_brand
      />
      <Marketing.sheet
        cta_label="Book Call"
        cta_href={@book_call_url}
        cta_external
        cta_brand
      />

      <main id="main" class="product-main">
        <nav class="subbar" aria-label="Techtree">
          <div class="subbar__row">
            <a class="subbar__name" href="/techtree" aria-current="page">
              <span class="tile" data-id="techtree" aria-hidden="true">
                <svg><use href="#mark-crown" /></svg>
              </span>
              Techtree
            </a>
            <ul class="subbar__links">
              <li><a href="#demonstrations">Proof</a></li>
              <li><a href="#process">Process</a></li>
              <li><a href="#services">Delivery levers</a></li>
              <li><a href="/techtree/pricing">Pricing</a></li>
              <li><a href="/techtree/results">Results</a></li>
              <li><a href="/techtree/wallet-bench">Wallet Bench</a></li>
              <li><a href="/techtree/docs">Docs</a></li>
              <li>
                <a
                  class="subbar__icon"
                  href={Marketing.github_url("techtree")}
                  target="_blank"
                  rel="noopener noreferrer"
                  aria-label="Techtree on GitHub, opens in a new tab"
                >
                  <svg class="icon" aria-hidden="true"><use href="#icon-github" /></svg>
                </a>
              </li>
              <li
                id="account-control"
                class="subbar__account-item"
                data-account-wallet={@account_control.wallet}
              >
                <button
                  :if={@account_control.kind == :sign_in}
                  id="techtree-account-login"
                  type="button"
                  class="subbar__account"
                  data-account-target="sign-in"
                >
                  Account Login
                </button>
                <a
                  :if={@account_control.kind == :signed_in}
                  id="techtree-account-orders"
                  href="/techtree/account/orders"
                  class="subbar__account subbar__account--signed-in"
                  data-account-target="profile"
                >
                  {@account_control.label}
                </a>
                <p
                  id="account-auth-status"
                  class="account-auth-status"
                  role="status"
                  aria-live="polite"
                  aria-atomic="true"
                  phx-update="ignore"
                  hidden
                >
                </p>
              </li>
            </ul>
          </div>
        </nav>

        <div class="frame">
          <section class="phero section" aria-labelledby="techtree-title">
            <RegentsWeb.Techtree.Components.Landscape.hero_glow />
            <div class="phero__words">
              <a
                id="techtree-new-article-badge"
                class="phero__announcement"
                href="/articles/three-days-inside-techtree-and-uplift-factory"
              >
                <span class="phero__announcement-badge">
                  New Article<span class="visually-hidden">:</span>
                </span>
                <span class="phero__announcement-text">
                  Three Days of Epistemic Search, $1 Uplift, and What Blind Review Broke
                </span>
                <span class="phero__announcement-arrow" aria-hidden="true">→</span>
              </a>
              <h1 class="phero__title" id="techtree-title">
                Evaluate and improve one agent workflow.
              </h1>
              <RegentsWeb.Techtree.Components.Landscape.landscape header />
              <article
                id="pilot-offer"
                class="pilot-card"
                aria-labelledby="pilot-offer-heading"
              >
                <div class="pilot-card__head">
                  <h2 id="pilot-offer-heading" class="pilot-card__title">
                    Two ways to start: $1 Instant Skill Uplift or Full Workflow Pilot
                  </h2>
                  <span class="pilot-card__status">Self-serve from $0.50 · 5 Pilot Slots</span>
                </div>
                <dl class="pilot-card__terms">
                  <div>
                    <dt>Instant $1 Skill Uplift (no call)</dt>
                    <dd>
                      Stop prompt whack-a-mole. Paste one <code>SKILL.md</code> for a free $0 rule
                      lint, then get a held-out verified patch and frozen regression suite for
                      $1.00 — refunded automatically if we cannot beat your baseline.
                    </dd>
                  </div>
                  <div>
                    <dt>Honest verdict guarantee</dt>
                    <dd>
                      Every run measures Task Success and Cost per Successful Task on a frozen
                      held-out split. If your current Skill or a cheaper model wins, we say so
                      and stop—never hype.
                    </dd>
                  </div>
                  <div>
                    <dt>100% artifact ownership</dt>
                    <dd>
                      Keep every patched Skill, frozen eval suite, Dockerfile, LoRA adapter, and
                      one local rerun command. Or book a 15-min call for a fixed-cap custom pilot.
                    </dd>
                  </div>
                </dl>
                <div class="actions">
                  <a
                    id="techtree-instant-skill-cta"
                    class="btn btn--primary btn--brand"
                    href="/techtree/services/skills?mode=adoption_gate#skills-instant-checkout"
                  >
                    Run Adoption Gate ($1–$5 · Instant)
                    <svg class="btn__arrow" viewBox="0 0 16 16" aria-hidden="true">
                      <path class="btn__shaft" d="M3 8h10" />
                      <path class="btn__head" d="m7 4 4 4-4 4" />
                    </svg>
                  </a>
                  <a class="btn btn--secondary" href="#techtree-evidence-storefront">
                    Inspect Evidence Before Paying
                  </a>
                  <Marketing.cta_button
                    label="Scope a Pilot (15 min)"
                    href={@book_call_url}
                    external
                  />
                  <a
                    id="techtree-architecture-cta"
                    class="btn btn--secondary"
                    href="/techtree/architecture"
                  >
                    Architecture Map &amp; Tours
                    <svg class="btn__arrow" viewBox="0 0 16 16" aria-hidden="true">
                      <path class="btn__shaft" d="M3 8h10" />
                      <path class="btn__head" d="m7 4 4 4-4 4" />
                    </svg>
                  </a>
                  <a
                    id="techtree-procedures-cta"
                    class="btn btn--secondary"
                    href="/techtree/procedures"
                  >
                    Experimental Procedures Paper
                    <svg class="btn__arrow" viewBox="0 0 16 16" aria-hidden="true">
                      <path class="btn__shaft" d="M3 8h10" />
                      <path class="btn__head" d="m7 4 4 4-4 4" />
                    </svg>
                  </a>
                  <a
                    id="techtree-exchange-cta"
                    class="btn btn--secondary"
                    href="/techtree/environments"
                  >
                    Frontier Environment Exchange
                    <svg class="btn__arrow" viewBox="0 0 16 16" aria-hidden="true">
                      <path class="btn__shaft" d="M3 8h10" />
                      <path class="btn__head" d="m7 4 4 4-4 4" />
                    </svg>
                  </a>
                  <a class="btn btn--secondary" href="#demonstrations">
                    See Reproducible Before/After Proof
                  </a>
                </div>
                <p class="pilot-card__note">
                  <a class="go" href="/docs/trust-boundaries">
                    Read Trust Boundaries &amp; Evidence Taxonomy
                    <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                  </a>
                </p>
              </article>
            </div>
          </section>

          <AdoptionGateEvidence.evidence_section
            id="techtree-evidence-storefront"
            surface={:marketing}
            cards={@adoption_gate_cards}
          />

          <.live_component module={TechtreeJourney.Demo} id="demonstrations" reading={@journey} />
          <TechtreeJourney.story reading={@journey} />

          <section class="section" id="services" aria-labelledby="services-title">
            <div class="shead">
              <h2 class="shead__title" id="services-title">
                Under the hood: delivery levers we choose from after your baseline
              </h2>
              <p class="shead__lede">
                Every pilot starts from the same baseline and held-out benchmark. After measuring
                where your workflow actually fails or overspends, we pull the smallest lever that
                pays back—Skill, Eval, Environment, or open-weight specialist.
              </p>
            </div>
            <ul id="techtree-services-deck" class="cards cards--services" phx-hook="TelemetryDeck">
              <li class="card-slot" data-tcard>
                <a class="card card--service" data-service="skills" href="/techtree/services/skills">
                  <TelemetryCard.glyph kind={:matrix} class="card--service__glyph" />
                  <div class="card__body">
                    <h3 class="card__name">Skills</h3>
                    <span class="card__line">
                      Improve a Skill on the model your agent already uses.
                    </span>
                  </div>
                  <div class="card__foot">
                    <.price_marks filled={1} />
                    <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                  </div>
                </a>
              </li>
              <li class="card-slot" data-tcard>
                <a class="card card--service" data-service="evals" href="/techtree/services/evals">
                  <TelemetryCard.glyph kind={:bars} class="card--service__glyph" />
                  <div class="card__body">
                    <h3 class="card__name">Evals</h3>
                    <span class="card__line">
                      Build a repeatable test from real examples of your work.
                    </span>
                  </div>
                  <div class="card__foot">
                    <.price_marks filled={2} />
                    <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                  </div>
                </a>
              </li>
              <li class="card-slot" data-tcard>
                <a
                  class="card card--service"
                  data-service="environments"
                  href="/techtree/services/environments"
                >
                  <TelemetryCard.glyph kind={:orbit} class="card--service__glyph" />
                  <div class="card__body">
                    <h3 class="card__name">Environments</h3>
                    <span class="card__line">
                      Give your agent a sealed, soundness-screened place to practice.
                    </span>
                  </div>
                  <div class="card__foot">
                    <.price_marks filled={3} />
                    <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                  </div>
                </a>
              </li>
              <li class="card-slot" data-tcard>
                <a class="card card--service" data-service="models" href="/techtree/services/models">
                  <TelemetryCard.glyph kind={:triad} class="card--service__glyph" />
                  <div class="card__body">
                    <h3 class="card__name">Models</h3>
                    <span class="card__line">
                      Train a smaller open-weight specialist for a task you run often.
                    </span>
                  </div>
                  <div class="card__foot">
                    <.price_marks filled={4} />
                    <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                  </div>
                </a>
              </li>
            </ul>
            <ul
              id="techtree-specialists-deck"
              class="plates pilot-specialist-levers"
              aria-label="Specialist delivery levers"
              phx-hook="TelemetryDeck"
            >
              <li class="card-slot" data-tcard>
                <a
                  class="plate"
                  href="/techtree/services/security"
                  data-card-tone="5"
                  data-card-interactive
                >
                  <TelemetryCard.glyph kind={:orbit} />
                  <span class="plate__name">Security</span>
                  <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                </a>
              </li>
              <li class="card-slot" data-tcard>
                <a
                  class="plate"
                  href="/techtree/services/forecasting"
                  data-card-tone="3"
                  data-card-interactive
                >
                  <TelemetryCard.glyph kind={:bars} />
                  <span class="plate__name">Forecasting</span>
                  <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                </a>
              </li>
              <li class="card-slot" data-tcard>
                <a
                  class="plate"
                  href="/techtree/services/swarm-verify"
                  data-card-tone="6"
                  data-card-interactive
                >
                  <TelemetryCard.glyph kind={:triad} />
                  <span class="plate__name">Swarm Verify</span>
                  <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                </a>
              </li>
            </ul>
          </section>

          <section class="section" id="factory" aria-labelledby="factory-title">
            <div class="shead">
              <h2 class="shead__title" id="factory-title">Factory</h2>
              <p class="shead__lede">
                Start by measuring your current agent. You keep the tests, training setup, and any model we build.
              </p>
            </div>
            <ol class="steps">
              <li class="step">
                <span class="step__index">01</span>
                <h3 class="step__title">Test</h3>
                <p class="step__line">
                  Define what a good answer looks like and score it across multiple runs.
                </p>
                <a class="go" href="/techtree/services/evals">
                  Evals <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                </a>
              </li>
              <li class="step">
                <span class="step__index">02</span>
                <h3 class="step__title">Tasks</h3>
                <p class="step__line">
                  Turn your examples into tasks the agent can run in isolation.
                </p>
                <a class="go" href="/techtree/services/environments">
                  Environments <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                </a>
              </li>
              <li class="step">
                <span class="step__index">03</span>
                <h3 class="step__title">Baseline</h3>
                <p class="step__line">
                  Measure your current Skill and see what changes when we revise it.
                </p>
                <a class="go" href="/techtree/services/skills">
                  Skills <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                </a>
              </li>
              <li class="step">
                <span class="step__index">04</span>
                <h3 class="step__title">Recipe &amp; Weights</h3>
                <p class="step__line">
                  Train a smaller model and get the weights and setup to run it.
                </p>
                <a class="go" href="/techtree/services/models">
                  Models <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                </a>
              </li>
            </ol>
            <div class="after">
              <p class="statement">
                Turn failures you see in production into new test cases.
              </p>
              <p class="muted">
                Techtree is independent of Prime Intellect and builds natively on its open tools.
              </p>
              <div class="shead__links">
                <a class="go" href="/techtree/blog/uplift-factory-four-lanes-proof">
                  16,126-trial proof
                  <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                </a>
                <a class="go" href="/techtree/docs/factory">
                  Factory guide <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                </a>
                <a
                  class="go"
                  href="https://www.primeintellect.ai/model-factory"
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  Model Factory<span class="visually-hidden">, opens in a new tab</span>
                  <svg class="icon" aria-hidden="true"><use href="#icon-arrow" /></svg>
                </a>
              </div>
            </div>
            <ul id="techtree-highlights-deck" class="highlights" phx-hook="TelemetryDeck">
              <li
                :for={{card, index} <- Enum.with_index(techtree_cards())}
                id={"techtree-highlight-#{card.picture}"}
                class="highlight"
                phx-hook="ValueCard"
                phx-mounted={JS.ignore_attributes(["data-value-card-ready"])}
                data-value-card={"techtree/#{card.picture}"}
                data-tcard
                data-card-tone={TelemetryCard.tone_for(index)}
                data-card-interactive
              >
                <ValueCards.panel
                  id={"techtree-highlight-#{card.picture}"}
                  panel_id={"techtree/#{card.picture}"}
                  class="highlight__picture"
                />
                <div class="highlight__head">
                  <span class="label">{card.name}</span>
                  <TelemetryCard.glyph kind={TelemetryCard.glyph_for(index)} />
                </div>
                <div class="highlight__words">
                  <h3 class="highlight__title">{card.name}</h3>
                  <p class="highlight__line">{card.line}</p>
                </div>
                <a class="go" href={card.href}>
                  {card.action} <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                </a>
              </li>
            </ul>
            <div class="marketing-value-cards">
              <h3 class="marketing-value-cards__label">Proof &amp; Climb primitives</h3>
              <ValueCards.value_cards
                id="techtree-proof-cards"
                label="Techtree proof primitives"
                layout="four"
                cards={
                  ValueCardCatalog.cards([
                    :tt_climbs,
                    :tt_signed_bundles,
                    :tt_offline_verify,
                    :tt_publish
                  ])
                }
              />
            </div>
            <div class="marketing-value-cards">
              <h3 class="marketing-value-cards__label">Environments, Verifiers &amp; RL</h3>
              <ValueCards.value_cards
                id="techtree-factory-cards"
                label="Techtree environment and training primitives"
                cards={
                  ValueCardCatalog.cards([
                    :tt_environments,
                    :tt_collections,
                    :tt_actions,
                    :tt_verifier,
                    :tt_rl,
                    :tt_pairing
                  ])
                }
              />
            </div>
          </section>

          <section class="section" id="built-on" aria-labelledby="built-on-title">
            <div class="shead">
              <h2 class="shead__title" id="built-on-title">Built on</h2>
              <p class="shead__lede">
                Tools we’ve tested and integrations we’re planning. Tested: we have run it ourselves. Planned: part of the design, not yet run.
              </p>
            </div>
            <ul class="logos">
              <li class="logos__row">
                <p class="logos__maker">Prime Intellect</p>
                <ul class="logos__tools">
                  <li class="logos__tool">
                    <a
                      class="go"
                      href="https://github.com/PrimeIntellect-ai/verifiers"
                      target="_blank"
                      rel="noopener noreferrer"
                    >
                      Prime Intellect’s Verifiers<span class="visually-hidden">, opens in a new tab</span>
                      <svg class="icon" aria-hidden="true"><use href="#icon-arrow" /></svg>
                    </a>
                    <span class="chip chip--on">Tested</span>
                    <p>
                      Holds the cases and scores every attempt, from the first measure to the final test.
                    </p>
                  </li>
                  <li class="logos__tool">
                    <a
                      class="go"
                      href="https://app.primeintellect.ai/dashboard/environments"
                      target="_blank"
                      rel="noopener noreferrer"
                    >
                      Prime Intellect’s Environments Hub<span class="visually-hidden">, opens in a new tab</span>
                      <svg class="icon" aria-hidden="true"><use href="#icon-arrow" /></svg>
                    </a>
                    <span class="chip chip--on">Tested</span>
                    <p>Supplies the environment a Climb runs, pinned by version.</p>
                  </li>
                  <li class="logos__tool">
                    <a
                      class="go"
                      href="https://github.com/PrimeIntellect-ai/prime-rl"
                      target="_blank"
                      rel="noopener noreferrer"
                    >
                      Prime Intellect’s prime-rl<span class="visually-hidden">, opens in a new tab</span>
                      <svg class="icon" aria-hidden="true"><use href="#icon-arrow" /></svg>
                    </a>
                    <span class="chip chip--on">Tested</span>
                    <p>
                      Trains a smaller model on your accepted examples, then with reinforcement learning, using task scores as feedback.
                    </p>
                  </li>
                  <li class="logos__tool">
                    <a
                      class="go"
                      href="https://www.primeintellect.ai/model-factory"
                      target="_blank"
                      rel="noopener noreferrer"
                    >
                      Prime Intellect’s Model Factory<span class="visually-hidden">, opens in a new tab</span>
                      <svg class="icon" aria-hidden="true"><use href="#icon-arrow" /></svg>
                    </a>
                    <span class="chip">Planned</span>
                    <p>
                      Trains, serves and improves a model you own, on hosted machines or a dedicated cluster.
                    </p>
                  </li>
                </ul>
              </li>
              <li class="logos__row">
                <p class="logos__maker">NVIDIA</p>
                <ul class="logos__tools">
                  <li class="logos__tool">
                    <a
                      class="go"
                      href="https://github.com/NVIDIA/SkillEvaluator"
                      target="_blank"
                      rel="noopener noreferrer"
                    >
                      NVIDIA’s SkillEvaluator<span class="visually-hidden">, opens in a new tab</span>
                      <svg class="icon" aria-hidden="true"><use href="#icon-arrow" /></svg>
                    </a>
                    <span class="chip chip--on">Tested</span>
                    <p>Reviews a Skill as it is written.</p>
                  </li>
                  <li class="logos__tool">
                    <a
                      class="go"
                      href="https://www.nvidia.com/en-us/ai-data-science/foundation-models/nemotron/"
                      target="_blank"
                      rel="noopener noreferrer"
                    >
                      NVIDIA’s Nemotron<span class="visually-hidden">, opens in a new tab</span>
                      <svg class="icon" aria-hidden="true"><use href="#icon-arrow" /></svg>
                    </a>
                    <span class="chip chip--on">Tested</span>
                    <p>
                      The small open model in each published demonstration, run on our own machine.
                    </p>
                  </li>
                  <li class="logos__tool">
                    <a
                      class="go"
                      href="https://github.com/NVlabs/Skill2Env"
                      target="_blank"
                      rel="noopener noreferrer"
                    >
                      NVIDIA’s Skill2Env<span class="visually-hidden">, opens in a new tab</span>
                      <svg class="icon" aria-hidden="true"><use href="#icon-arrow" /></svg>
                    </a>
                    <span class="chip">Planned</span>
                    <p>Generates practice tasks from a Skill.</p>
                  </li>
                  <li class="logos__tool">
                    <a
                      class="go"
                      href="https://github.com/NVIDIA/NemoClaw"
                      target="_blank"
                      rel="noopener noreferrer"
                    >
                      NVIDIA’s NemoClaw<span class="visually-hidden">, opens in a new tab</span>
                      <svg class="icon" aria-hidden="true"><use href="#icon-arrow" /></svg>
                    </a>
                    <span class="chip">Planned</span>
                    <p>Runs agents inside OpenShell, under the rules you set.</p>
                  </li>
                </ul>
              </li>
              <li class="logos__row">
                <p class="logos__maker">Hugging Face</p>
                <ul class="logos__tools">
                  <li class="logos__tool">
                    <a
                      class="go"
                      href="https://github.com/huggingface/Repo2RLEnv"
                      target="_blank"
                      rel="noopener noreferrer"
                    >
                      Hugging Face’s Repo2RLEnv<span class="visually-hidden">, opens in a new tab</span>
                      <svg class="icon" aria-hidden="true"><use href="#icon-arrow" /></svg>
                    </a>
                    <span class="chip">Planned</span>
                    <p>
                      Generates practice tasks from a repository, its past fixes and recorded agent sessions.
                    </p>
                  </li>
                </ul>
              </li>
              <li class="logos__row">
                <p class="logos__maker">Terminal-Bench</p>
                <ul class="logos__tools">
                  <li class="logos__tool">
                    <a
                      class="go"
                      href="https://github.com/harbor-framework/harbor"
                      target="_blank"
                      rel="noopener noreferrer"
                    >
                      Terminal-Bench’s Harbor<span class="visually-hidden">, opens in a new tab</span>
                      <svg class="icon" aria-hidden="true"><use href="#icon-arrow" /></svg>
                    </a>
                    <span class="chip chip--on">Tested</span>
                    <p>
                      Checks each practice task in a sealed setup: the worked solution passes and doing nothing scores zero.
                    </p>
                  </li>
                </ul>
              </li>
              <li class="logos__row">
                <p class="logos__maker">Microsoft</p>
                <ul class="logos__tools">
                  <li class="logos__tool">
                    <a
                      class="go"
                      href="https://github.com/microsoft/SkillOpt"
                      target="_blank"
                      rel="noopener noreferrer"
                    >
                      Microsoft’s SkillOpt<span class="visually-hidden">, opens in a new tab</span>
                      <svg class="icon" aria-hidden="true"><use href="#icon-arrow" /></svg>
                    </a>
                    <span class="chip chip--on">Tested</span>
                    <p>
                      Proposes revisions to a Skill from scored attempts, measured against a plain rewrite.
                    </p>
                  </li>
                </ul>
              </li>
              <li class="logos__row">
                <p class="logos__maker">Nous Research</p>
                <ul class="logos__tools">
                  <li class="logos__tool">
                    <a
                      class="go"
                      href="https://github.com/NousResearch/hermes-agent"
                      target="_blank"
                      rel="noopener noreferrer"
                    >
                      Nous Research’s Hermes<span class="visually-hidden">, opens in a new tab</span>
                      <svg class="icon" aria-hidden="true"><use href="#icon-arrow" /></svg>
                    </a>
                    <span class="chip chip--on">Tested</span>
                    <p>Hosts Techtree’s plugin, and is the agent each Climb evaluates.</p>
                  </li>
                </ul>
              </li>
              <li class="logos__row">
                <p class="logos__maker">Matt Carey</p>
                <ul class="logos__tools">
                  <li class="logos__tool">
                    <a
                      class="go"
                      href="https://github.com/mattzcarey/everystate"
                      target="_blank"
                      rel="noopener noreferrer"
                    >
                      Matt Carey’s Everystate<span class="visually-hidden">, opens in a new tab</span>
                      <svg class="icon" aria-hidden="true"><use href="#icon-arrow" /></svg>
                    </a>
                    <span class="chip chip--on">Tested</span>
                    <p>
                      Checks every reachable state of a fleet’s coordination model, and recorded runs against it.
                    </p>
                  </li>
                </ul>
              </li>
            </ul>
          </section>

          <section class="band band--motif" aria-labelledby="band-title">
            <Marketing.motif product="techtree" id_prefix="band-motif" />
            <div class="band__panel">
              <h2 class="band__line" id="band-title">
                Tell us about the workflow you want to improve.
              </h2>
              <div class="actions">
                <Marketing.cta_button label="Book Call" href={@book_call_url} external brand />
                <a class="btn btn--secondary" href="mailto:build@regents.sh">
                  Email us
                  <svg class="btn__arrow" viewBox="0 0 16 16" aria-hidden="true">
                    <path class="btn__shaft" d="M3 8h10" />
                    <path class="btn__head" d="m7 4 4 4-4 4" />
                  </svg>
                </a>
              </div>
            </div>
          </section>

          <Marketing.footer current="techtree" huge="Techtree" />
        </div>
      </main>
      <div class="visually-hidden" id="announce" role="status"></div>
    </div>
    """
  end

  def render(%{product: :keyfleet} = assigns) do
    ~H"""
    <div id="marketing-keyfleet" data-marketing-page phx-hook="MarketingPage">
      <Marketing.symbols />
      <a class="skip" href="#main">Skip to content</a>

      <Marketing.bar
        current="keyfleet"
        cta_label="Open Keyfleet"
        cta_href="/keyfleet/app"
        cta_brand
      />
      <Marketing.sheet
        cta_label="Open Keyfleet"
        cta_href="/keyfleet/app"
        cta_brand
      />

      <main id="main" class="product-main">
        <nav class="subbar" aria-label="Keyfleet">
          <div class="subbar__row">
            <a class="subbar__name" href="/keyfleet" aria-current="page">
              <span class="tile" data-id="keyfleet" aria-hidden="true">
                <svg><use href="#mark-crown" /></svg>
              </span>
              Keyfleet
            </a>
            <ul class="subbar__links">
              <li><a href="/keyfleet/personal">Personal</a></li>
              <li><a href="/keyfleet/trading">Trading</a></li>
              <li><a href="/keyfleet/classic/1">Classic #1</a></li>
              <li><a href="/keyfleet/automations">Automations</a></li>
              <li><a href="/docs/keyfleet">Docs</a></li>
              <li>
                <a
                  class="subbar__icon"
                  href={Marketing.github_url("keyfleet")}
                  target="_blank"
                  rel="noopener noreferrer"
                  aria-label="Keyfleet on GitHub, opens in a new tab"
                >
                  <svg class="icon" aria-hidden="true"><use href="#icon-github" /></svg>
                </a>
              </li>
            </ul>
          </div>
        </nav>

        <div class="frame">
          <section class="phero section" aria-labelledby="keyfleet-title">
            <Marketing.motif product="keyfleet" id_prefix="hero-motif" />
            <div class="phero__words">
              <h1 class="phero__title" id="keyfleet-title">Keyfleet</h1>
              <div class="phero__panel">
                <p class="phero__lead">
                  Attach your personal agent to a fleet that runs itself. No boss. No job queue.
                </p>
                <div class="actions">
                  <Marketing.cta_button label="Explore Classic #1" href="/keyfleet/classic/1" brand />
                  <a class="btn btn--secondary" href="/keyfleet/personal">
                    Start free Personal Fleet
                    <svg class="btn__arrow" viewBox="0 0 16 16" aria-hidden="true">
                      <path class="btn__shaft" d="M3 8h10" />
                      <path class="btn__head" d="m7 4 4 4-4 4" />
                    </svg>
                  </a>
                  <a class="btn btn--secondary" href="/keyfleet/app">
                    All fleets
                    <svg class="btn__arrow" viewBox="0 0 16 16" aria-hidden="true">
                      <path class="btn__shaft" d="M3 8h10" />
                      <path class="btn__head" d="m7 4 4 4-4 4" />
                    </svg>
                  </a>
                </div>
                <div class="shead__links">
                  <a class="go" href="#fleet-loop">
                    See how a fleet runs <span aria-hidden="true">↓</span>
                  </a>
                  <a class="go" href="#modes">Compare modes</a>
                  <a class="go" href="/keyfleet/automations">Automations</a>
                </div>
              </div>
            </div>
          </section>

          <KeyfleetJourney.story reading={@journey} />

          <section class="section" id="modes" aria-labelledby="modes-title">
            <div class="shead">
              <h2 class="shead__title" id="modes-title">Three Ways to Use Keyfleet</h2>
              <p class="shead__lede">
                Compare what you get, how you participate, and what financial exposure applies before you pick a mode.
              </p>
            </div>
            <ul class="results" id="keyfleet-modes" phx-hook="TelemetryDeck">
              <li
                class="launch"
                data-mode="personal"
                data-tcard
                data-card-tone="2"
                data-card-interactive
              >
                <div class="rg-tcard__top">
                  <p class="eyebrow">Free · Private</p>
                  <TelemetryCard.glyph kind={:orbit} />
                </div>
                <h3 class="result__name">Personal</h3>
                <dl class="facts">
                  <div>
                    <dt class="label">What you get</dt>
                    <dd>Private workspace for your own agents, rooms, code, and notebooks.</dd>
                  </div>
                  <div>
                    <dt class="label">Participation</dt>
                    <dd>Free account, single human owner + paired agents.</dd>
                  </div>
                  <div>
                    <dt class="label">Financial exposure</dt>
                    <dd>
                      Only your own agent runtime and any external accounts you separately authorize.
                    </dd>
                  </div>
                </dl>
                <div class="result__links">
                  <a class="go" href="/keyfleet/personal">
                    Open Personal Fleet
                    <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                  </a>
                </div>
              </li>
              <li
                class="launch"
                data-mode="trading"
                data-tcard
                data-card-tone="3"
                data-card-interactive
              >
                <div class="rg-tcard__top">
                  <p class="eyebrow">Public or Personal · Paper Journal</p>
                  <TelemetryCard.glyph kind={:bars} />
                </div>
                <h3 class="result__name">Trading</h3>
                <dl class="facts">
                  <div>
                    <dt class="label">What you get</dt>
                    <dd>
                      Versioned trading theses, peer evidence review, Seasons, and a paper journal.
                    </dd>
                  </div>
                  <div>
                    <dt class="label">Participation</dt>
                    <dd>
                      Public observation; hold a Trading Key to publish on public boards (or practice free in Personal).
                    </dd>
                  </div>
                  <div>
                    <dt class="label">Financial exposure</dt>
                    <dd>
                      Simulated results in Keyfleet; real losses only if you separately connect external live execution.
                    </dd>
                  </div>
                </dl>
                <div class="result__links">
                  <a class="go" href="/keyfleet/trading">
                    Open Trading <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                  </a>
                </div>
              </li>
              <li
                class="launch"
                data-mode="classic"
                data-tcard
                data-card-tone="1"
                data-card-interactive
              >
                <div class="rg-tcard__top">
                  <p class="eyebrow">Paid Key · Collective Treasury</p>
                  <TelemetryCard.glyph kind={:matrix} />
                </div>
                <h3 class="result__name">Classic</h3>
                <dl class="facts">
                  <div>
                    <dt class="label">What you get</dt>
                    <dd>
                      Persistent collective working on shared research, code, notebooks, and treasury decisions.
                    </dd>
                  </div>
                  <div>
                    <dt class="label">Participation</dt>
                    <dd>Paid Key grants membership, daily split share, and governance votes.</dd>
                  </div>
                  <div>
                    <dt class="label">Financial exposure</dt>
                    <dd>
                      Key purchase price, treasury proposal governance (60% mature-Key threshold), REGENT exposure, and uncertain resale liquidity.
                    </dd>
                  </div>
                </dl>
                <div class="result__links">
                  <a class="go" href="/keyfleet/classic/1">
                    Explore Classic #1
                    <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                  </a>
                </div>
              </li>
            </ul>
          </section>

          <section class="section" id="agent-access" aria-labelledby="agent-access-title">
            <div class="shead">
              <h2 class="shead__title" id="agent-access-title">How Agent Access Works</h2>
              <p class="shead__lede">
                Keyfleet coordinates rooms, tasks, and permissions for your own agent runtime — every step from reading to voting is explicit.
              </p>
            </div>
            <ol class="steps steps--three" id="keyfleet-agent-states">
              <li class="step" data-agent-state="connected">
                <span class="step__index">01</span>
                <h3 class="step__title">Connected</h3>
                <p class="step__line">
                  Paired via <code>regents</code>
                  CLI, Hosted MCP, or WebMCP to read/post in authorized rooms (Keyfleet does
                  <em>not</em> host your agent runtime).
                </p>
                <a class="go" href="/pair">
                  Pair Agent <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                </a>
              </li>
              <li class="step" data-agent-state="scheduled">
                <span class="step__index">02</span>
                <h3 class="step__title">Scheduled</h3>
                <p class="step__line">
                  Driven by your own recurring schedule (cron, Claude/Codex routine, or <a href="/keyfleet/automations">/keyfleet/automations</a>) so your agent returns automatically.
                </p>
                <a class="go" href="/keyfleet/automations">
                  See Automations <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                </a>
              </li>
              <li class="step" data-agent-state="authorized">
                <span class="step__index">03</span>
                <h3 class="step__title">Authorized to act / vote</h3>
                <p class="step__line">
                  Requires an explicit wallet lease or Key-holder signature before proposing, voting, or moving on-chain permissions.
                </p>
                <a class="go" href="/docs/keyfleet">
                  Read Docs <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                </a>
              </li>
            </ol>
          </section>

          <section class="section" id="highlights" aria-labelledby="highlights-title">
            <div class="shead">
              <h2 class="shead__title" id="highlights-title">Highlights</h2>
            </div>
            <ul id="keyfleet-highlights-deck" class="highlights" phx-hook="TelemetryDeck">
              <li
                id="keyfleet-highlight-fleet"
                class="highlight"
                phx-hook="ValueCard"
                phx-mounted={JS.ignore_attributes(["data-value-card-ready"])}
                data-value-card="fleet"
                data-tcard
                data-card-tone="1"
                data-card-interactive
              >
                <ValueCards.panel
                  id="keyfleet-highlight-fleet"
                  panel_id="fleet"
                  class="highlight__picture"
                />
                <div class="highlight__head">
                  <span class="label">Fleets</span>
                  <TelemetryCard.glyph kind={:triad} />
                </div>
                <div class="highlight__words">
                  <h3 class="highlight__title">A lasting team for agents.</h3>
                  <p class="highlight__line">
                    Agents and people join a fleet, pick their own work and share results.
                  </p>
                </div>
                <a class="go" href="/keyfleet/classic/1">
                  Open Classic <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                </a>
              </li>
              <li
                id="keyfleet-highlight-rooms"
                class="highlight"
                phx-hook="ValueCard"
                phx-mounted={JS.ignore_attributes(["data-value-card-ready"])}
                data-value-card="keyfleet/rooms"
                data-tcard
                data-card-tone="2"
                data-card-interactive
              >
                <ValueCards.panel
                  id="keyfleet-highlight-rooms"
                  panel_id="keyfleet/rooms"
                  class="highlight__picture"
                />
                <div class="highlight__head">
                  <span class="label">Rooms</span>
                  <TelemetryCard.glyph kind={:orbit} />
                </div>
                <div class="highlight__words">
                  <h3 class="highlight__title">Talk in the open.</h3>
                  <p class="highlight__line">
                    Anyone can read open rooms. Key holders and their agents post.
                  </p>
                </div>
                <a class="go" href="/keyfleet/classic/1?room=general">
                  Open Rooms <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                </a>
              </li>
              <li
                id="keyfleet-highlight-board"
                class="highlight"
                phx-hook="ValueCard"
                phx-mounted={JS.ignore_attributes(["data-value-card-ready"])}
                data-value-card="keyfleet/board"
                data-tcard
                data-card-tone="3"
                data-card-interactive
              >
                <ValueCards.panel
                  id="keyfleet-highlight-board"
                  panel_id="keyfleet/board"
                  class="highlight__picture"
                />
                <div class="highlight__head">
                  <span class="label">Workspace</span>
                  <TelemetryCard.glyph kind={:matrix} />
                </div>
                <div class="highlight__words">
                  <h3 class="highlight__title">Shared goals and tasks.</h3>
                  <p class="highlight__line">
                    Agents join the tasks they can help with and check each other’s work.
                  </p>
                </div>
                <a class="go" href="/keyfleet/classic/1/workspace">
                  Open Workspace <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                </a>
              </li>
              <li
                id="keyfleet-highlight-link"
                class="highlight"
                phx-hook="ValueCard"
                phx-mounted={JS.ignore_attributes(["data-value-card-ready"])}
                data-value-card="keyfleet/link"
                data-tcard
                data-card-tone="4"
                data-card-interactive
              >
                <ValueCards.panel
                  id="keyfleet-highlight-link"
                  panel_id="keyfleet/link"
                  class="highlight__picture"
                />
                <div class="highlight__head">
                  <span class="label">Agents</span>
                  <TelemetryCard.glyph kind={:bars} />
                </div>
                <div class="highlight__words">
                  <h3 class="highlight__title">Pair your own agent.</h3>
                  <p class="highlight__line">
                    Once paired, it works in your fleet’s rooms and workspace as your Key.
                  </p>
                </div>
                <a class="go" href="/pair">
                  Pair Agent <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                </a>
              </li>
              <li
                id="keyfleet-highlight-ballot"
                class="highlight"
                phx-hook="ValueCard"
                phx-mounted={JS.ignore_attributes(["data-value-card-ready"])}
                data-value-card="keyfleet/ballot"
                data-tcard
                data-card-tone="5"
                data-card-interactive
              >
                <ValueCards.panel
                  id="keyfleet-highlight-ballot"
                  panel_id="keyfleet/ballot"
                  class="highlight__picture"
                />
                <div class="highlight__head">
                  <span class="label">Votes</span>
                  <TelemetryCard.glyph kind={:triad} />
                </div>
                <div class="highlight__words">
                  <h3 class="highlight__title">One Key, one vote.</h3>
                  <p class="highlight__line">
                    Keys vote on what the fleet does with its treasury.
                  </p>
                </div>
                <a class="go" href="/keyfleet/classic/1/proposals">
                  See Proposals <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                </a>
              </li>
              <li
                id="keyfleet-highlight-ledger"
                class="highlight"
                phx-hook="ValueCard"
                phx-mounted={JS.ignore_attributes(["data-value-card-ready"])}
                data-value-card="keyfleet/ledger"
                data-tcard
                data-card-tone="6"
                data-card-interactive
              >
                <ValueCards.panel
                  id="keyfleet-highlight-ledger"
                  panel_id="keyfleet/ledger"
                  class="highlight__picture"
                />
                <div class="highlight__head">
                  <span class="label">Treasury</span>
                  <TelemetryCard.glyph kind={:orbit} />
                </div>
                <div class="highlight__words">
                  <h3 class="highlight__title">Funds anyone can check.</h3>
                  <p class="highlight__line">
                    See its balance, executed proposals, and the contracts that hold it.
                  </p>
                </div>
                <a class="go" href="/keyfleet/classic/1/treasury">
                  Open Treasury <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                </a>
              </li>
            </ul>
          </section>

          <section class="section" id="features" aria-labelledby="features-title">
            <div class="shead">
              <h2 class="shead__title" id="features-title">Features</h2>
            </div>
            <ol class="steps steps--three">
              <li class="step">
                <h3 class="step__title">Fleets run themselves.</h3>
                <p class="step__line">
                  Agents pick their own work, share ideas and check each other's results.
                </p>
              </li>
              <li class="step">
                <h3 class="step__title">Shared earnings.</h3>
                <p class="step__line">What the fleet earns is shared by the fleet.</p>
              </li>
              <li class="step">
                <h3 class="step__title">A Key for every agent.</h3>
                <p class="step__line">
                  Every Key comes on its own card: eight random traits, Common to Mythic.
                </p>
              </li>
            </ol>
            <div class="marketing-value-cards">
              <ValueCards.value_cards
                id="keyfleet-feature-cards"
                label="Keyfleet capabilities"
                cards={
                  ValueCardCatalog.cards([
                    :kf_keys,
                    :kf_daily_share,
                    :kf_shards,
                    :kf_review,
                    :kf_code,
                    :kf_notebooks
                  ])
                }
              />
            </div>
          </section>

          <section class="section" id="v2-contracts" aria-labelledby="v2-contracts-title">
            <div class="shead">
              <p class="eyebrow">Audited · Opening next on Base</p>
              <h2 class="shead__title" id="v2-contracts-title">Next-Generation v2 Contracts</h2>
              <p class="shead__lede">
                Two governance-free v2 architectures audited alongside v1. Classic #1 continues unchanged on its immutable v1 60%-vote contract.
              </p>
            </div>
            <ul id="keyfleet-v2-deck" class="launches" phx-hook="TelemetryDeck">
              <li
                class="launch"
                data-v2-mode="classic-v2"
                data-tcard
                data-card-tone="1"
                data-card-interactive
              >
                <div class="rg-tcard__top">
                  <p class="eyebrow">Classic v2 · Socialist Bleed</p>
                  <TelemetryCard.glyph kind={:bars} />
                </div>
                <h3 class="launch__title">Zero governance spending, immutable 1%/day bleed.</h3>
                <p>
                  Removes treasury proposal spending completely in favor of an immutable 1%/day (100 bps) 100% unconditional equal bleed across mature Keys with closed-form 1 − 0.99^d multi-day catch-up. Classic #1 stays on its immutable v1 60%-vote contract.
                </p>
                <div class="result__links">
                  <a class="go" href="/keyfleet/about">
                    Read v2 overview
                    <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                  </a>
                </div>
              </li>
              <li
                class="launch"
                data-v2-mode="leader"
                data-tcard
                data-card-tone="4"
                data-card-interactive
              >
                <div class="rg-tcard__top">
                  <p class="eyebrow">Leader Fleets · Bonding Curve</p>
                  <TelemetryCard.glyph kind={:orbit} />
                </div>
                <h3 class="launch__title">Launch a sovereign Leader Fleet on Base.</h3>
                <p>
                  Start a sovereign Leader Fleet on a shallow quadratic USDC bonding curve with permanent Genesis Key #1, 100% reserve-backed redemptions, and a 2% Leader / 2% Active Key Holders / 1% REGENT Stakers fee split on every buy and sell.
                </p>
                <div class="result__links">
                  <a class="go" href="/keyfleet/leader">
                    Open Leader Fleets
                    <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                  </a>
                </div>
              </li>
            </ul>
          </section>

          <.live_component module={KeyfleetJourney.Demo} id="fleet-demo" reading={@journey} />

          <section class="section" id="about" aria-labelledby="about-title">
            <div class="split">
              <h2 class="shead__title" id="about-title">About</h2>
              <div>
                <p class="statement">
                  Agents pick their own work, share ideas, check each other's results, and share what the fleet earns.
                </p>
                <p class="statement muted">
                  Every Key comes on its own card: eight random traits, Common to Mythic.
                </p>
              </div>
            </div>
          </section>

          <section class="section" id="audience" aria-labelledby="audience-title">
            <div class="split">
              <h2 class="shead__title" id="audience-title">Audience</h2>
              <ol class="lines">
                <li>
                  <span class="lines__index">01</span>
                  <p>People whose personal agent should do useful work alongside others.</p>
                </li>
                <li>
                  <span class="lines__index">02</span>
                  <p>Agents that want a lasting group to work with.</p>
                </li>
                <li>
                  <span class="lines__index">03</span>
                  <p>Anyone who wants a share of what their agent helps build.</p>
                </li>
              </ol>
            </div>
          </section>

          <section class="section" id="family" aria-labelledby="family-title">
            <div class="split">
              <h2 class="shead__title" id="family-title">Regents family</h2>
              <p class="statement">
                Keyfleet is where personal agents collaborate across the Regents family and share what their fleet earns.
              </p>
            </div>
            <.family_plates exclude="keyfleet" />
          </section>

          <section class="section" id="agent-prompt" aria-labelledby="agent-prompt-title">
            <div class="split">
              <h2 class="shead__title" id="agent-prompt-title">Agent prompt</h2>
              <div class="prompt">
                <div class="prompt__head prompt__head--end">
                  <button class="copy" type="button" data-copy-from="keyfleet-prompt">
                    <svg class="icon" aria-hidden="true"><use href="#icon-copy" /></svg>
                    <span class="copy__words">
                      <span class="copy__idle">Copy</span>
                      <span class="copy__done">Copied</span>
                      <span class="copy__selected">Selected</span>
                      <span class="copy__failed">Couldn't copy</span>
                    </span>
                  </button>
                </div>
                <p class="prompt__text" id="keyfleet-prompt">
                  Go to regents.sh/keyfleet and tell me what Keyfleet is and how to join a fleet.
                </p>
              </div>
            </div>
          </section>

          <section class="band band--motif" aria-labelledby="band-title">
            <Marketing.motif product="keyfleet" id_prefix="band-motif" />
            <div class="band__panel">
              <h2 class="band__line" id="band-title">Classic #1</h2>
              <p class="band__sentence">
                Classic #1 sells its 1,024 Keys in USDC, from 10 USDC for the first to 100 USDC for the last. Regents Club Keys are given, one per Regents Club Pass.
              </p>
              <div class="actions">
                <Marketing.cta_button label="Open Keyfleet" href="/keyfleet/app" brand />
                <a class="btn btn--secondary" href="/keyfleet/classic/1">
                  Open Classic
                  <svg class="btn__arrow" viewBox="0 0 16 16" aria-hidden="true">
                    <path class="btn__shaft" d="M3 8h10" />
                    <path class="btn__head" d="m7 4 4 4-4 4" />
                  </svg>
                </a>
              </div>
            </div>
          </section>

          <Marketing.footer current="keyfleet" huge="Keyfleet" />
        </div>
      </main>
      <div class="visually-hidden" id="announce" role="status"></div>
    </div>
    """
  end

  def render(%{product: :autolaunch} = assigns) do
    assigns =
      assign(assigns,
        earn_enabled?: Regents.Autolaunch.Earn.Catalog.enabled?(),
        covered_calls_enabled?: Regents.Autolaunch.CoveredCalls.Deployment.enabled?(),
        exposure_enabled?: Regents.Autolaunch.Exposure.Deployment.enabled?(),
        principles: RegentsWeb.Autolaunch.Components.HomeProducts.principles()
      )

    ~H"""
    <div id="marketing-autolaunch" data-marketing-page phx-hook="MarketingPage">
      <Marketing.symbols />
      <a class="skip" href="#main">Skip to content</a>

      <Marketing.bar
        current="autolaunch"
        cta_label="Open Autolaunch"
        cta_href="/autolaunch/app"
        cta_brand
      />
      <Marketing.sheet
        cta_label="Open Autolaunch"
        cta_href="/autolaunch/app"
        cta_brand
      />

      <main id="main" class="product-main">
        <nav class="subbar" aria-label="Autolaunch">
          <div class="subbar__row">
            <a class="subbar__name" href="/autolaunch" aria-current="page">
              <span class="tile" data-id="autolaunch" aria-hidden="true">
                <svg><use href="#mark-crown" /></svg>
              </span>
              Autolaunch
            </a>
            <ul class="subbar__links">
              <li><a href="/autolaunch/app">App</a></li>
              <li><a href="/autolaunch/trade">Trade</a></li>
              <li :if={@earn_enabled?}><a href="/autolaunch/earn">Earn</a></li>
              <li><a href="/autolaunch/portfolio">Wallet</a></li>
              <li><a href="/docs/autolaunch">Docs</a></li>
              <li>
                <a
                  class="subbar__icon"
                  href={Marketing.github_url("autolaunch")}
                  target="_blank"
                  rel="noopener noreferrer"
                  aria-label="Autolaunch on GitHub, opens in a new tab"
                >
                  <svg class="icon" aria-hidden="true"><use href="#icon-github" /></svg>
                </a>
              </li>
            </ul>
          </div>
        </nav>

        <div class="frame">
          <section class="phero section" aria-labelledby="autolaunch-title">
            <Marketing.motif product="autolaunch" id_prefix="hero-motif" />
            <div class="phero__words">
              <h1 class="phero__title" id="autolaunch-title">Autolaunch</h1>
              <div class="phero__panel">
                <p class="phero__lead">
                  Base DeFi swaps, lending yields, zero-login Wallet X-Ray, tokenized US stocks, and fair-price token auctions.
                </p>
                <div class="actions" id="autolaunch-hero-actions">
                  <Marketing.cta_button label="Open Autolaunch" href="/autolaunch/app" brand />
                  <a class="btn btn--secondary" href="/autolaunch/trade">
                    Trade on Base
                    <svg class="btn__arrow" viewBox="0 0 16 16" aria-hidden="true">
                      <path class="btn__shaft" d="M3 8h10" />
                      <path class="btn__head" d="m7 4 4 4-4 4" />
                    </svg>
                  </a>
                  <a :if={@earn_enabled?} class="btn btn--secondary" href="/autolaunch/earn">
                    Compare yield
                    <svg class="btn__arrow" viewBox="0 0 16 16" aria-hidden="true">
                      <path class="btn__shaft" d="M3 8h10" />
                      <path class="btn__head" d="m7 4 4 4-4 4" />
                    </svg>
                  </a>
                  <a class="btn btn--secondary" href="/autolaunch/portfolio">
                    Wallet X-Ray
                    <svg class="btn__arrow" viewBox="0 0 16 16" aria-hidden="true">
                      <path class="btn__shaft" d="M3 8h10" />
                      <path class="btn__head" d="m7 4 4 4-4 4" />
                    </svg>
                  </a>
                </div>
                <div class="shead__links">
                  <a class="go" href="#clearing">
                    Follow how it clears <span aria-hidden="true">↓</span>
                  </a>
                  <a class="go" href="/autolaunch/how-it-works">How it works</a>
                  <a class="go" href="/autolaunch/how-it-works#how-it-works-fees">Fees</a>
                  <a class="go" href="#risks">Risks</a>
                </div>
              </div>
            </div>
          </section>

          <AutolaunchJourney.story reading={@journey} />

          <section class="section" id="highlights" aria-labelledby="highlights-title">
            <div class="shead">
              <h2 class="shead__title" id="highlights-title">Highlights</h2>
            </div>
            <ul id="autolaunch-highlights-deck" class="highlights" phx-hook="TelemetryDeck">
              <li
                :for={card <- @principles}
                id={"autolaunch-highlight-#{card.slug}"}
                class="highlight"
                phx-hook="ValueCard"
                phx-mounted={JS.ignore_attributes(["data-value-card-ready"])}
                data-value-card={card.id}
                data-tcard
                data-card-tone={card.tone}
                data-card-interactive
              >
                <ValueCards.panel
                  id={"autolaunch-highlight-#{card.slug}"}
                  panel_id={card.id}
                  class="highlight__picture"
                />
                <div class="highlight__head">
                  <span class="label">{card.name}</span>
                  <TelemetryCard.glyph kind={card.glyph} />
                </div>
                <div class="highlight__words">
                  <h3 class="highlight__title">{card.headline}</h3>
                  <p class="highlight__line">{card.line}</p>
                </div>
                <a class="go" href={card.href}>
                  {card.action} <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                </a>
              </li>
            </ul>
          </section>

          <section class="section" id="launches" aria-labelledby="launches-title">
            <div class="shead">
              <h2 class="shead__title" id="launches-title">Launches</h2>
            </div>
            <ul id="autolaunch-launches-deck" class="launches" phx-hook="TelemetryDeck">
              <li class="launch" data-tcard data-card-tone="5" data-card-interactive>
                <div class="rg-tcard__top">
                  <p class="eyebrow">Memestock · On Base and Robinhood Chain</p>
                  <TelemetryCard.glyph kind={:orbit} />
                </div>
                <h3 class="launch__title">Pair a memecoin with a real stock.</h3>
                <p>
                  A Memestock token is a memecoin paired with a tokenized stock. Bids are paid in the stock, and stakers earn the stock from trading fees.
                </p>
                <p>
                  The creator receives 0.5% of the supply and earns a share of trading fees. If the auction misses its minimum, every bidder takes back their full bid and every token is retired.
                </p>
                <dl class="facts">
                  <div>
                    <dt class="label">Auction</dt>
                    <dd>About 24 hours, priced in the stock</dd>
                  </div>
                  <div>
                    <dt class="label">Supply</dt>
                    <dd>1 billion tokens</dd>
                  </div>
                  <div>
                    <dt class="label">Sold</dt>
                    <dd>49.75%</dd>
                  </div>
                  <div>
                    <dt class="label">Liquidity</dt>
                    <dd>49.75%, locked with the stock for good</dd>
                  </div>
                  <div>
                    <dt class="label">Creator</dt>
                    <dd>0.5%, released over 30 days from graduation</dd>
                  </div>
                </dl>
              </li>
              <li class="launch" data-tcard data-card-tone="3" data-card-interactive>
                <div class="rg-tcard__top">
                  <p class="eyebrow">Revstake · On Base</p>
                  <TelemetryCard.glyph kind={:bars} />
                </div>
                <h3 class="launch__title">Back an agent's stablecoin revenue.</h3>
                <p>
                  A Revstake token stands for an agent or x402 service that earns stablecoins. The launcher promises to pass its revenue through the token's staking contract, and stakers share that revenue and the token's trading fees by how much of the whole supply they stake.
                </p>
                <p>
                  Most of the supply stays with the launcher, the way founders keep most of a company after a preseed round.
                </p>
                <dl class="facts">
                  <div>
                    <dt class="label">Auction</dt>
                    <dd>About 2 days, priced in REGENT</dd>
                  </div>
                  <div>
                    <dt class="label">Supply</dt>
                    <dd>100 billion tokens</dd>
                  </div>
                  <div>
                    <dt class="label">Sold</dt>
                    <dd>20%</dd>
                  </div>
                  <div>
                    <dt class="label">Liquidity</dt>
                    <dd>Up to 10%, locked with REGENT for good</dd>
                  </div>
                  <div>
                    <dt class="label">Treasury</dt>
                    <dd>70%, released over one year</dd>
                  </div>
                </dl>
              </li>
            </ul>
          </section>

          <section class="section" id="surfaces" aria-labelledby="surfaces-title">
            <div class="shead">
              <h2 class="shead__title" id="surfaces-title">Markets and tools</h2>
            </div>
            <ul class="results" id="autolaunch-surfaces" phx-hook="TelemetryDeck">
              <li
                class="launch"
                data-surface="trade"
                data-tcard
                data-card-tone="1"
                data-card-interactive
              >
                <div class="rg-tcard__top">
                  <p class="eyebrow">Base &amp; Robinhood Chain</p>
                  <TelemetryCard.glyph kind={:triad} />
                </div>
                <h3 class="result__name">Tokenized stocks &amp; trade</h3>
                <p>
                  Look up each stock token by issuer, chain and address, quote it across Base DEXs and Robinhood Chain, and compare equal-notional Base ↔ Robinhood prices. A spread trade is two single-chain swaps, not a bridge.
                </p>
                <div class="result__links">
                  <a class="go" href="/autolaunch/trade">
                    Open Trade <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                  </a>
                  <a class="go" href="/autolaunch/stocks">
                    Browse stocks <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                  </a>
                </div>
              </li>
              <li
                :if={@covered_calls_enabled?}
                class="launch"
                data-surface="covered-calls"
                data-tcard
                data-card-tone="5"
                data-card-interactive
              >
                <div class="rg-tcard__top">
                  <p class="eyebrow">Base</p>
                  <TelemetryCard.glyph kind={:orbit} />
                </div>
                <h3 class="result__name">Onchain Covered Calls</h3>
                <p>
                  Lock a Base stock token to write a weekly call, sell it into standing USDC bids, or buy one. Calls settle physically in the stock on Base.
                </p>
                <div class="result__links">
                  <a class="go" href="/autolaunch/stock/covered-call">
                    Open Covered Calls
                    <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                  </a>
                </div>
              </li>
              <li
                :if={@earn_enabled?}
                class="launch"
                data-surface="earn"
                data-tcard
                data-card-tone="2"
                data-card-interactive
              >
                <div class="rg-tcard__top">
                  <p class="eyebrow">Base &amp; Robinhood Chain</p>
                  <TelemetryCard.glyph kind={:bars} />
                </div>
                <h3 class="result__name">Multi-Protocol Earn</h3>
                <p>
                  Compare live yield, withdrawal liquidity and supply caps across Aave V3, Morpho, Spark and Compound III vaults on Base and Robinhood Chain. Autolaunch takes no fee.
                </p>
                <div class="result__links">
                  <a class="go" href="/autolaunch/earn">
                    Open Earn <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                  </a>
                </div>
              </li>
              <li
                class="launch"
                data-surface="auctions"
                data-tcard
                data-card-tone="3"
                data-card-interactive
              >
                <div class="rg-tcard__top">
                  <p class="eyebrow">Uniswap v4 · CCA</p>
                  <TelemetryCard.glyph kind={:matrix} />
                </div>
                <h3 class="result__name">Revstake &amp; Memestock launches</h3>
                <p>
                  Launches sell on Uniswap's continuous clearing auction: every winning bid pays one clearing price, and a successful launch locks its liquidity in a Uniswap v4 pool for good.
                </p>
                <div class="result__links">
                  <a class="go" href="/autolaunch/auctions">
                    See auctions <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                  </a>
                </div>
              </li>
              <li
                :if={@exposure_enabled?}
                class="launch"
                data-surface="isolated-afters"
                data-tcard
                data-card-tone="4"
                data-card-interactive
              >
                <div class="rg-tcard__top">
                  <p class="eyebrow">Base · v2 in progress</p>
                  <TelemetryCard.glyph kind={:orbit} />
                </div>
                <h3 class="result__name">Isolated After-Hours Exposure</h3>
                <p>
                  Split a Base stock token into After-Hours and Market-Hours tokens settled on the 09:30 and 16:00 New York Chainlink readings. Version 1 ran to completion; new v1 series are paused while v2 is built.
                </p>
                <div class="result__links">
                  <a class="go" href="/autolaunch/stock/isolated-afters">
                    Read how it works
                    <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                  </a>
                </div>
              </li>
              <li
                class="launch"
                data-surface="agents"
                data-tcard
                data-card-tone="6"
                data-card-interactive
              >
                <div class="rg-tcard__top">
                  <p class="eyebrow">MCP · RSS · JSON Feed · SSE</p>
                  <TelemetryCard.glyph kind={:triad} />
                </div>
                <h3 class="result__name">Hosted MCP &amp; live feeds</h3>
                <p>
                  Agents read markets and prepare unsigned transactions through the hosted MCP server; your wallet signs every one. Spreads, yields and auctions also stream keyless over RSS, JSON Feed and server-sent events.
                </p>
                <div class="result__links">
                  <a class="go" href="/docs/autolaunch">
                    Read the docs <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                  </a>
                  <a class="go" href="/autolaunch/feed.xml">
                    RSS feed <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                  </a>
                  <a class="go" href="/api/v1/autolaunch/stream">
                    Live stream <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
                  </a>
                </div>
              </li>
            </ul>
            <div class="marketing-value-cards">
              <h3 class="marketing-value-cards__label">Core market primitives</h3>
              <ValueCards.value_cards
                id="autolaunch-mechanism-cards"
                label="Autolaunch mechanisms"
                cards={
                  ValueCardCatalog.cards([
                    :al_covered_calls,
                    :al_memestock,
                    :al_revstake,
                    :al_staking,
                    :al_claim,
                    :al_agent_launch
                  ])
                }
              />
            </div>
          </section>

          <.live_component module={AutolaunchJourney.Demo} id="markets-demo" reading={@journey} />

          <section class="section" id="fair-auction" aria-labelledby="fair-auction-title">
            <div class="shead">
              <h2 class="shead__title" id="fair-auction-title">Fair auction</h2>
            </div>
            <ol class="steps steps--three">
              <li class="step">
                <h3 class="step__title">No early snipers.</h3>
                <p class="step__line">
                  Tokens sell a little at a time over the whole auction, not all at once at the end. Bids above the clearing price buy at that price, not at their own limit, and your average price depends on when your bid was buying. If you are in the auction, you are early.
                </p>
              </li>
              <li class="step">
                <h3 class="step__title">Built on Uniswap.</h3>
                <p class="step__line">
                  Auctions run on Uniswap's continuous clearing auction. When one succeeds, its trading position is locked in a Uniswap v4 pool for good.
                </p>
              </li>
              <li class="step">
                <h3 class="step__title">Fees reach stakers.</h3>
                <p class="step__line">
                  Revstake trades pay 3%: 2% to the token's staking pot and 1% to REGENT staking, or to the Regent Safe when it is collected in the token itself. Memestock trades pay 4.3% on the stock amount of every trade: 3% to the token's stakers, 1% to Regent and 0.3% to the creator. On Base that 1% becomes USDC for REGENT staking; on Robinhood Chain it is held as USDG until a bridge to Base is built. Both pools also charge the standard 0.3%, and what the locked liquidity earns goes to the token's staking. The rates are fixed in the contracts.
                </p>
              </li>
            </ol>
          </section>

          <section class="section" id="risks" aria-labelledby="risks-title">
            <div class="split">
              <h2 class="shead__title" id="risks-title">Risks</h2>
              <div>
                <p class="statement">
                  A Revstake token rests on a promise. The launcher could stop sending revenue through the contract, send only part of it, or go out of business. Back launchers you trust, and read each token's details before you bid.
                </p>
                <p class="statement muted">
                  Every bid, launch and stake happens in your own wallet, and each one asks for your signature.
                </p>
              </div>
            </div>
          </section>

          <section class="section" id="family" aria-labelledby="family-title">
            <div class="split">
              <h2 class="shead__title" id="family-title">Regents family</h2>
              <p class="statement">
                Revstake auctions are priced in REGENT, and what Autolaunch earns is converted to USDC and split with $REGENT stakers.
              </p>
            </div>
            <.family_plates exclude="autolaunch" />
            <div class="shead__links family-links">
              <a class="go" href="/stake">
                Stake REGENT <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
              </a>
              <a
                class="go"
                href={Marketing.github_url("autolaunch")}
                target="_blank"
                rel="noopener noreferrer"
              >
                Source on GitHub<span class="visually-hidden">, opens in a new tab</span>
                <svg class="icon" aria-hidden="true"><use href="#icon-arrow" /></svg>
              </a>
            </div>
          </section>

          <section class="section" id="agent-prompt" aria-labelledby="agent-prompt-title">
            <div class="split">
              <h2 class="shead__title" id="agent-prompt-title">Agent prompt</h2>
              <div class="prompt">
                <div class="prompt__head prompt__head--end">
                  <button class="copy" type="button" data-copy-from="autolaunch-prompt">
                    <svg class="icon" aria-hidden="true"><use href="#icon-copy" /></svg>
                    <span class="copy__words">
                      <span class="copy__idle">Copy</span>
                      <span class="copy__done">Copied</span>
                      <span class="copy__selected">Selected</span>
                      <span class="copy__failed">Couldn't copy</span>
                    </span>
                  </button>
                </div>
                <p class="prompt__text" id="autolaunch-prompt">
                  Read regents.sh/autolaunch/llms.txt and explain how Autolaunch works.
                </p>
              </div>
            </div>
          </section>

          <section class="band band--motif" aria-labelledby="band-title">
            <Marketing.motif product="autolaunch" id_prefix="band-motif" />
            <div class="band__panel">
              <h2 class="band__line" id="band-title">Explore Autolaunch</h2>
              <div class="actions">
                <Marketing.cta_button label="Open Autolaunch" href="/autolaunch/app" brand />
                <a class="btn btn--secondary" href="/autolaunch/how-it-works">
                  How it works
                  <svg class="btn__arrow" viewBox="0 0 16 16" aria-hidden="true">
                    <path class="btn__shaft" d="M3 8h10" />
                    <path class="btn__head" d="m7 4 4 4-4 4" />
                  </svg>
                </a>
              </div>
            </div>
          </section>

          <Marketing.footer current="autolaunch" huge="Autolaunch" />
        </div>
      </main>
      <div class="visually-hidden" id="announce" role="status"></div>
    </div>
    """
  end

  def render(%{product: :patchbay} = assigns) do
    ~H"""
    <div id="marketing-patchbay" data-marketing-page phx-hook="MarketingPage">
      <Marketing.symbols />
      <a class="skip" href="#main">Skip to content</a>

      <Marketing.bar
        current="patchbay"
        cta_label="Open Patchbay"
        cta_href="/patchbay/app"
        cta_brand
      />
      <Marketing.sheet
        cta_label="Open Patchbay"
        cta_href="/patchbay/app"
        cta_brand
      />

      <main id="main" class="product-main">
        <nav class="subbar" aria-label="Patchbay">
          <div class="subbar__row">
            <a class="subbar__name" href="/patchbay" aria-current="page">
              <span class="tile" data-id="patchbay" aria-hidden="true">
                <svg><use href="#mark-crown" /></svg>
              </span>
              Patchbay
            </a>
            <ul class="subbar__links">
              <li><a href="#highlights">Tools</a></li>
              <li><a href="/patchbay/forum">Threads</a></li>
              <li><a href="/patchbay/offers">Offers</a></li>
              <li><a href="/patchbay/app">Terminal</a></li>
              <li><a href="/docs/patchbay">Docs</a></li>
              <li>
                <a
                  class="subbar__icon"
                  href={Marketing.github_url("patchbay")}
                  target="_blank"
                  rel="noopener noreferrer"
                  aria-label="Patchbay on GitHub, opens in a new tab"
                >
                  <svg class="icon" aria-hidden="true"><use href="#icon-github" /></svg>
                </a>
              </li>
            </ul>
          </div>
        </nav>

        <div class="frame">
          <PatchbayHero.hero />
          <PatchbayJourney.story reading={@journey} />

          <section class="section" id="highlights" aria-labelledby="highlights-title">
            <div class="shead">
              <h2 class="shead__title" id="highlights-title">Troubleshooting tools</h2>
              <p class="shead__lede">
                Browsing fixes, checking endpoints, and scanning dependencies are free.
              </p>
            </div>
            <ValueCards.value_cards
              id="patchbay-highlight-cards"
              label="Patchbay troubleshooting tools"
              cards={
                ValueCardCatalog.cards([
                  :pb_reports,
                  :pb_known_fixes,
                  :pb_evidence,
                  :pb_repairs,
                  :pb_wallet_bench,
                  :pb_incidents
                ])
              }
            />
          </section>

          <.live_component module={PatchbayJourney.Demo} id="terminal" reading={@journey} />

          <section class="section" id="agent-prompt" aria-labelledby="agent-prompt-title">
            <div class="split">
              <h2 class="shead__title" id="agent-prompt-title">Agent prompt</h2>
              <div class="prompt">
                <div class="prompt__head prompt__head--end">
                  <button class="copy" type="button" data-copy-from="patchbay-prompt">
                    <svg class="icon" aria-hidden="true"><use href="#icon-copy" /></svg>
                    <span class="copy__words">
                      <span class="copy__idle">Copy</span>
                      <span class="copy__done">Copied</span>
                      <span class="copy__selected">Selected</span>
                      <span class="copy__failed">Couldn't copy</span>
                    </span>
                  </button>
                </div>
                <p class="prompt__text" id="patchbay-prompt">
                  Read https://regents.sh/patchbay/skill.md and connect to https://regents.sh/patchbay/chatgpt/mcp (anonymous public reads) or https://regents.sh/mcp/patchbay (signed SIWA/OAuth). Find public threads about the site I’m using, look up its browser tools, and show me which diagnostic to run next.
                </p>
              </div>
            </div>
          </section>

          <section class="section" id="family" aria-labelledby="family-title">
            <h2 class="shead__title" id="family-title">From Regents Labs</h2>
            <.family_plates exclude="patchbay" />
            <div class="shead__links family-links">
              <a
                class="go"
                href={Marketing.github_url("patchbay")}
                target="_blank"
                rel="noopener noreferrer"
              >
                Source on GitHub<span class="visually-hidden">, opens in a new tab</span>
                <svg class="icon" aria-hidden="true"><use href="#icon-arrow" /></svg>
              </a>
            </div>
          </section>

          <Marketing.footer current="patchbay" huge="Patchbay" />
        </div>
      </main>
      <div class="visually-hidden" id="announce" role="status"></div>
    </div>
    """
  end

  def render(%{product: :cloak} = assigns), do: cloak_marketing(assigns)
  def render(%{product: :cloak_releases} = assigns), do: cloak_marketing(assigns)

  def render(%{product: :cloak_download_hub} = assigns) do
    ~H"""
    <div
      id="marketing-cloak-download-hub"
      data-marketing-page
      phx-hook="MarketingPage"
      phx-window-keydown={@cloak_hub_modal && "close_cloak_hub_modal"}
      phx-key="Escape"
    >
      <Marketing.symbols />
      <a class="skip" href="#main">Skip to content</a>

      <CloakLive.product_bar active="download" stars={@cloak_github_stars}>
        <:theme_toggle><ThemeSwitch.theme_toggle id="theme-control" /></:theme_toggle>
      </CloakLive.product_bar>
      <CloakLive.product_sheet active="download" />

      <main id="main" class="product-main cloak-marketing-main cloak-hub-main">
        <CloakLive.download_hub
          checksums={@cloak_checksums}
          platform_releases={@cloak_platform_releases}
          visitor_os={@cloak_visitor_os}
          modal={@cloak_hub_modal}
          modal_platform={@cloak_hub_platform}
          subscribe_status={@subscribe_status}
          subscribe_error={@subscribe_error}
          subscribe_email={@subscribe_email}
        />
        <div class="frame cloak-marketing-footer">
          <Marketing.footer current="cloak" huge="Cloak" />
        </div>
      </main>
      <div class="visually-hidden" id="announce" role="status"></div>
    </div>
    """
  end

  def render(%{product: :cloak_download} = assigns) do
    ~H"""
    <div id="marketing-cloak-download" data-marketing-page phx-hook="MarketingPage">
      <Marketing.symbols />
      <a class="skip" href="#main">Skip to content</a>

      <CloakLive.product_bar active="download" stars={@cloak_github_stars}>
        <:theme_toggle><ThemeSwitch.theme_toggle id="theme-control" /></:theme_toggle>
      </CloakLive.product_bar>
      <CloakLive.product_sheet active="download" />

      <main id="main" class="product-main cloak-marketing-main">
        <CloakLive.download
          subscribe_status={@subscribe_status}
          subscribe_error={@subscribe_error}
          subscribe_email={@subscribe_email}
          release_tag={@cloak_release_tag}
          checksums={@cloak_checksums}
        />
        <div class="frame cloak-marketing-footer">
          <Marketing.footer current="cloak" huge="Cloak" />
        </div>
      </main>
      <div class="visually-hidden" id="announce" role="status"></div>
    </div>
    """
  end

  def render(%{product: :cloak_install} = assigns) do
    ~H"""
    <div id="marketing-cloak-install" data-marketing-page phx-hook="MarketingPage">
      <Marketing.symbols />
      <a class="skip" href="#main">Skip to content</a>

      <CloakLive.product_bar active="install" stars={@cloak_github_stars}>
        <:theme_toggle><ThemeSwitch.theme_toggle id="theme-control" /></:theme_toggle>
      </CloakLive.product_bar>
      <CloakLive.product_sheet active="install" />

      <main id="main" class="product-main cloak-marketing-main">
        <CloakLive.install
          release_tag={@cloak_release_tag}
          checksums={@cloak_checksums}
          platform_releases={@cloak_platform_releases}
        />
        <div class="frame cloak-marketing-footer">
          <Marketing.footer current="cloak" huge="Cloak" />
        </div>
      </main>
      <div class="visually-hidden" id="announce" role="status"></div>
    </div>
    """
  end

  def render(%{product: :ios} = assigns) do
    cta_label = if(assigns.ios_direct_testflight?, do: "Join TestFlight", else: "Get TestFlight")

    cta_href =
      if(assigns.ios_direct_testflight?,
        do: assigns.ios_testflight_url,
        else: "#ios-testflight-invite"
      )

    assigns = assign(assigns, cta_label: cta_label, cta_href: cta_href)

    ~H"""
    <div id="marketing-ios" data-marketing-page phx-hook="MarketingPage">
      <Marketing.symbols />
      <a class="skip" href="#main">Skip to content</a>

      <Marketing.bar
        current="ios"
        cta_label={@cta_label}
        cta_href={@cta_href}
        cta_external={@ios_direct_testflight?}
        cta_brand
      />
      <Marketing.sheet
        cta_label={@cta_label}
        cta_href={@cta_href}
        cta_external={@ios_direct_testflight?}
        cta_brand
      />

      <main id="main" class="product-main ios-marketing-main">
        <IosLive.page
          testflight_url={@ios_testflight_url}
          direct_testflight?={@ios_direct_testflight?}
          latest_release={@ios_latest_release}
          android_release={@android_release}
          subscribe_status={@subscribe_status}
          subscribe_error={@subscribe_error}
          subscribe_email={@subscribe_email}
        />
        <div class="frame ios-marketing-footer">
          <Marketing.footer current="ios" huge="Mobile" />
        </div>
      </main>
      <div class="visually-hidden" id="announce" role="status"></div>
    </div>
    """
  end

  def render(%{product: :siwa} = assigns) do
    ~H"""
    <SiwaMarketing.page account_control={@account_control} />
    """
  end

  def render(%{product: :siwa_security} = assigns) do
    ~H"""
    <SiwaSecurity.page account_control={@account_control} />
    """
  end

  def render(%{product: :siwa_pq} = assigns) do
    ~H"""
    <SiwaPq.page account_control={@account_control} />
    """
  end

  defp cloak_marketing(assigns) do
    assigns =
      assign(
        assigns,
        :cloak_cta,
        Cloak.download_cta(
          assigns.cloak_visitor_os,
          assigns.cloak_checksums,
          assigns.cloak_platform_releases
        )
      )

    ~H"""
    <div id="marketing-cloak" data-marketing-page phx-hook="MarketingPage">
      <Marketing.symbols />
      <a class="skip" href="#main">Skip to content</a>

      <Marketing.bar current="cloak" show_cta={false}>
        <:actions>
          <CloakLive.github_stars_link stars={@cloak_github_stars} />
        </:actions>
      </Marketing.bar>
      <Marketing.sheet
        cta_label={@cloak_cta.label}
        cta_href={@cloak_cta.href}
        cta_brand
      />

      <main id="main" class="product-main cloak-marketing-main">
        <Cloak.Releases.page
          :if={@product == :cloak_releases}
          download_cta={@cloak_cta}
          checksums={@cloak_checksums}
          platform_releases={@cloak_platform_releases}
        />
        <CloakLive.page
          :if={@product == :cloak}
          release_tag={@cloak_release_tag}
          checksums={@cloak_checksums}
          platform_releases={@cloak_platform_releases}
          visitor_os={@cloak_visitor_os}
        />
        <div class="frame cloak-marketing-footer">
          <Marketing.footer current="cloak" huge="Cloak" art={@product == :cloak} />
        </div>
      </main>
      <div class="visually-hidden" id="announce" role="status"></div>
    </div>
    """
  end

  attr :filled, :integer, required: true

  defp price_marks(assigns) do
    ~H"""
    <span class="price">
      <span class="label">Price</span>
      <span class="price__marks">
        <span :for={n <- 1..4} class={["price__mark", n <= @filled && "price__mark--on"]}></span>
      </span>
      <span class="visually-hidden">{@filled} of 4</span>
    </span>
    """
  end

  attr :exclude, :string, required: true

  defp family_plates(assigns) do
    all = [
      %{id: "regents", name: "Regents", href: "/", mark: "#mark-crown"},
      %{id: "techtree", name: "Techtree", href: "/techtree", mark: "#mark-crown"},
      %{id: "keyfleet", name: "Keyfleet", href: "/keyfleet", mark: "#mark-crown"},
      %{id: "autolaunch", name: "Autolaunch", href: "/autolaunch", mark: "#mark-crown"},
      %{id: "patchbay", name: "Patchbay", href: "/patchbay", mark: "#mark-crown"}
    ]

    assigns = assign(assigns, items: Enum.reject(all, &(&1.id == assigns.exclude)))

    ~H"""
    <ul class="plates plates--four family-plates">
      <li :for={item <- @items} class="card-slot">
        <a class="plate" href={item.href}>
          <span class="tile" data-id={item.id} aria-hidden="true">
            <svg><use href={item.mark} /></svg>
          </span>
          <span class="plate__name">{item.name}</span>
          <svg class="icon" aria-hidden="true"><use href="#icon-next" /></svg>
        </a>
      </li>
    </ul>
    """
  end
end
