defmodule RegentsWeb.Cloak.FitLive do
  @moduledoc """
  Interactive `"What Can My Mac / GPU Run?"` local model recommender at
  `/cloak/fit` and `/cloak/fit/:profile`.

  Lets visitors pick a hardware profile, inspect grounded open-weight models
  from Cloak's catalog (clearly labeled as recommended fit and typical reference
  ranges, never fabricated live device telemetry), download the right Cloak
  build in one click, and share a dynamic `1200×630` card on X with zero UTMs.
  """

  use RegentsWeb, :live_view

  alias RegentsWeb.{Cloak, PublicDocuments}
  alias RegentsWeb.Cloak.{CloakLive, ShareCatalog, ShareFilm}
  alias RegentsWeb.Cloak.Components.ShareDialog
  alias RegentsWeb.Components.Marketing

  @impl true
  def mount(_params, _session, socket) do
    socket =
      socket
      |> assign(
        cloak_github_stars: Cloak.github_stars(),
        profile_groups: ShareCatalog.hardware_profiles_by_group(),
        profile: nil,
        share_url: "",
        share_card_path: "",
        share_text: "",
        film_presets: ShareFilm.presets(),
        use_cases: ShareCatalog.use_cases()
      )
      |> maybe_refresh_cloak_stars()

    {:ok, socket}
  end

  @impl true
  def handle_params(_params, _uri, %{assigns: %{live_action: :index}} = socket) do
    {:ok, profile} = ShareCatalog.fetch_hardware_profile(ShareCatalog.default_fit_profile_slug())
    {:noreply, assign_profile(socket, profile, "/cloak/fit")}
  end

  def handle_params(%{"profile" => slug}, _uri, %{assigns: %{live_action: :show}} = socket) do
    case ShareCatalog.fetch_hardware_profile(slug) do
      {:ok, profile} ->
        {:noreply, assign_profile(socket, profile, ShareCatalog.fit_path(profile))}

      :error ->
        raise RegentsWeb.NotFoundError
    end
  end

  @impl true
  def handle_event("select_profile", %{"profile" => slug}, socket) do
    case ShareCatalog.fetch_hardware_profile(slug) do
      {:ok, profile} ->
        {:noreply, push_patch(socket, to: ShareCatalog.fit_path(profile))}

      :error ->
        {:noreply, socket}
    end
  end

  @impl true
  def handle_async(:cloak_github_stars, {:ok, {:ok, count}}, socket) do
    {:noreply, assign(socket, :cloak_github_stars, count)}
  end

  def handle_async(:cloak_github_stars, _result, socket), do: {:noreply, socket}

  defp assign_profile(socket, profile, canonical_path) do
    card_path = ShareCatalog.fit_card_path(profile)
    card_url = PublicDocuments.url(card_path)
    share_url = PublicDocuments.url(ShareCatalog.fit_path(profile))
    top_names = profile.models |> Enum.take(3) |> Enum.map_join(", ", & &1.name)

    assign(socket,
      profile: profile,
      page_title: "Cloak · What runs on #{profile.short_name}",
      page_description:
        "Recommended offline local AI models for #{profile.name}: #{top_names}. Free, open-source Cloak app with zero telemetry.",
      canonical: PublicDocuments.url(canonical_path),
      share_image: %{
        url: card_url,
        size: {1200, 630},
        alt: "Regents Cloak hardware fit for #{profile.name}: #{top_names}"
      },
      share_url: share_url,
      share_card_path: card_path,
      share_text: ShareCatalog.fit_share_text(profile)
    )
  end

  defp maybe_refresh_cloak_stars(socket) do
    if connected?(socket) and not Cloak.github_stars_fresh?() do
      start_async(socket, :cloak_github_stars, fn -> Cloak.refresh_github_stars() end)
    else
      socket
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div id="cloak-fit-page" data-marketing-page phx-hook="MarketingPage">
      <Marketing.symbols />
      <a class="skip" href="#main">Skip to content</a>

      <Marketing.bar
        current="cloak"
        cta_label="Download Cloak"
        cta_href={Cloak.download_hub_path()}
        cta_brand
      >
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
        <section class="cloak cks-shell" aria-labelledby="cloak-fit-heading">
          <nav class="cg-crumbs" aria-label="Breadcrumb">
            <ol>
              <li><.link navigate={~p"/cloak"}>Cloak</.link></li>
              <li><span aria-current="page">Hardware fit</span></li>
            </ol>
          </nav>

          <header class="cks-hero">
            <p class="cks-eyebrow">Local AI hardware guide · Offline &amp; $0</p>
            <h1 id="cloak-fit-heading" class="cks-title">
              What can your Mac, GPU, or phone run locally?
            </h1>
            <p class="cks-lede">
              Pick your hardware to see open-weight models from Cloak&rsquo;s catalog that fit comfortably in memory. Speed ranges below are typical hardware reference ranges&nbsp;&mdash; run Cloak Benchmarks to measure your own machine.
            </p>
          </header>

          <section class="cks-picker" aria-label="Choose your hardware profile">
            <div :for={{group, profiles} <- @profile_groups} class="cks-picker__group">
              <p class="cks-picker__label">{group.label}</p>
              <div class="cks-chip-row" role="list">
                <.link
                  :for={item <- profiles}
                  id={"fit-profile-#{item.slug}"}
                  patch={ShareCatalog.fit_path(item)}
                  class={[
                    "cks-chip",
                    item.slug == @profile.slug && "cks-chip--active"
                  ]}
                  aria-current={if(item.slug == @profile.slug, do: "page")}
                >
                  <span>{item.short_name}</span>
                </.link>
              </div>
            </div>
          </section>

          <div class="cks-fit-grid">
            <article class="cks-panel cks-fit-main" aria-labelledby="fit-selected-heading">
              <div class="cks-panel__head">
                <div>
                  <p class="cks-eyebrow">{@profile.platform_label}</p>
                  <h2 id="fit-selected-heading" class="cks-panel__title">{@profile.name}</h2>
                  <p class="cks-panel__meta">
                    <span>{@profile.memory_label}</span>
                    <span aria-hidden="true">·</span>
                    <span>{@profile.runtime_label}</span>
                  </p>
                </div>
                <ShareDialog.share_dialog
                  id="cloak-fit-share"
                  title={"Share #{@profile.short_name} fit"}
                  eyebrow="Cloak · Hardware Fit Card"
                  label="Share on X"
                  message={@share_text}
                  url={@share_url}
                  image={@share_card_path}
                  image_alt={"Cloak hardware fit card for #{@profile.name}"}
                  film_url={
                    if @profile.benchmark_slug,
                      do: "/cloak/share-film/benchmark/#{@profile.benchmark_slug}.mp4?download=1"
                  }
                  film_label="Download speed film (MP4)"
                />
              </div>

              <p class="cks-panel__summary">{@profile.summary}</p>

              <ul class="cks-model-list" aria-label={"Recommended models for #{@profile.name}"}>
                <li
                  :for={{model, idx} <- Enum.with_index(@profile.models)}
                  class={["cks-model-row", idx == 0 && "cks-model-row--featured"]}
                >
                  <div class="cks-model-row__main">
                    <div class="cks-model-row__top">
                      <strong>{model.name}</strong>
                      <span class="cks-model-row__tier">{model.fit_tier}</span>
                    </div>
                    <p class="cks-model-row__desc">
                      <span>{model.runtime}</span>
                      <span aria-hidden="true">·</span>
                      <span>{model.best_for}</span>
                    </p>
                  </div>
                  <div class="cks-model-row__metrics">
                    <span class="cks-model-row__speed">{model.typical_range}</span>
                    <span class="cks-model-row__ram">{model.ram_estimate}</span>
                  </div>
                </li>
              </ul>

              <p class="cks-honest-note">
                Recommended fits and speed ranges reflect typical 4-bit MLX, CUDA, or LiteRT-LM reference runs rather than live per-device telemetry. Actual speeds vary with context length, thermals, and open apps.
              </p>

              <div class="cks-cta-row">
                <.link
                  id="fit-download-cta"
                  navigate={@profile.download_href}
                  class="cloak-button cloak-button--main"
                >
                  <span>{@profile.download_label}</span>
                </.link>
                <.link navigate={~p"/cloak/benchmarks"} class="cloak-button">
                  <span>View signed benchmarks</span>
                </.link>
                <.link navigate={~p"/cloak/stack"} class="cks-text-link">
                  Build your Cloak stack →
                </.link>
              </div>
            </article>

            <aside class="cks-panel cks-preview-aside" aria-label="Share card preview">
              <p class="cks-eyebrow">1200×630 share card</p>
              <h3 class="cks-aside-title">Ready for X &amp; group chats</h3>
              <p class="cks-aside-copy">
                Clean URL with zero tracking parameters. Sharing this link renders the hardware card below automatically.
              </p>
              <figure class="cks-card-figure">
                <img
                  id="fit-og-preview"
                  src={@share_card_path}
                  alt={"1200×630 share card showing local AI models for #{@profile.name}"}
                  width="1200"
                  height="630"
                  loading="lazy"
                />
              </figure>
              <div class="cks-aside-actions">
                <a
                  href={@share_card_path}
                  download={"cloak-fit-#{@profile.slug}.png"}
                  class="cks-quiet-btn"
                >
                  Download PNG
                </a>
                <.link navigate={~p"/cloak/for/benchmarks"} class="cks-quiet-btn">
                  Motion films (MP4)
                </.link>
              </div>
            </aside>
          </div>

          <section class="cks-sub-strip" aria-labelledby="fit-more-heading">
            <div class="cks-sub-strip__head">
              <h2 id="fit-more-heading">Share a specific Cloak workflow</h2>
              <.link navigate={~p"/cloak/stack"} class="cks-text-link">
                Or compose your full stack →
              </.link>
            </div>
            <div class="cks-for-links">
              <.link
                :for={uc <- @use_cases}
                navigate={ShareCatalog.for_path(uc)}
                class="cks-for-pill"
              >
                <strong>{uc.label}</strong>
                <span>{uc.headline}</span>
              </.link>
            </div>
          </section>

          <nav class="cloak-hero__links cg-footer-links" aria-label="Cloak resources">
            <.link navigate={~p"/cloak"}>Cloak overview</.link>
            <span aria-hidden="true">·</span>
            <.link navigate={~p"/cloak/stack"}>My Cloak Stack</.link>
            <span aria-hidden="true">·</span>
            <.link navigate={~p"/cloak/benchmarks"}>Benchmarks</.link>
            <span aria-hidden="true">·</span>
            <.link navigate={~p"/cloak/download"}>Download</.link>
            <span aria-hidden="true">·</span>
            <a href={Cloak.trust_boundaries_path()}>Trust boundaries</a>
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
end
