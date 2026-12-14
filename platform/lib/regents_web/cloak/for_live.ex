defmodule RegentsWeb.Cloak.ForLive do
  @moduledoc """
  Surgical, clean use-case landing pages at `/cloak/for/:slug` designed for
  focused X replies and rich `1200×630` Open Graph embeds.

  Supported slugs: `claude-code`, `anon-ai`, `idle-mac`, `bio`, `benchmarks`.
  Any other slug raises `RegentsWeb.NotFoundError` (HTTP 404).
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
        use_case: nil,
        other_use_cases: [],
        share_url: "",
        share_card_path: "",
        film_presets: ShareFilm.presets()
      )
      |> maybe_refresh_cloak_stars()

    {:ok, socket}
  end

  @impl true
  def handle_params(%{"slug" => slug}, _uri, socket) do
    case ShareCatalog.fetch_use_case(slug) do
      {:ok, use_case} ->
        card_path = ShareCatalog.for_card_path(use_case)
        page_path = ShareCatalog.for_path(use_case)
        share_url = PublicDocuments.url(page_path)

        socket =
          assign(socket,
            use_case: use_case,
            other_use_cases: Enum.reject(ShareCatalog.use_cases(), &(&1.slug == use_case.slug)),
            page_title: "Cloak · #{use_case.label}",
            page_description: use_case.description,
            canonical: share_url,
            share_image: %{
              url: PublicDocuments.url(card_path),
              size: {1200, 630},
              alt: "#{use_case.title} — #{use_case.headline}"
            },
            share_url: share_url,
            share_card_path: card_path
          )

        {:noreply, socket}

      :error ->
        raise RegentsWeb.NotFoundError
    end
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

  @impl true
  def render(assigns) do
    ~H"""
    <div id={"cloak-for-#{@use_case.slug}"} data-marketing-page phx-hook="MarketingPage">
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
        <section class="cloak cks-shell" aria-labelledby="cloak-for-heading">
          <nav class="cg-crumbs" aria-label="Breadcrumb">
            <ol>
              <li><.link navigate={~p"/cloak"}>Cloak</.link></li>
              <li><span aria-current="page">{@use_case.label}</span></li>
            </ol>
          </nav>

          <header class="cks-hero cks-hero--split">
            <div class="cks-hero__copy">
              <p class="cks-eyebrow">{@use_case.eyebrow}</p>
              <h1 id="cloak-for-heading" class="cks-title">{@use_case.headline}</h1>
              <p class="cks-lede">{@use_case.description}</p>

              <div class="cks-cta-row">
                <.link navigate={@use_case.primary_cta.href} class="cloak-button cloak-button--main">
                  <span>{@use_case.primary_cta.label}</span>
                </.link>

                <a
                  :if={String.starts_with?(@use_case.secondary_cta.href, "/docs/")}
                  href={@use_case.secondary_cta.href}
                  class="cloak-button"
                >
                  <span>{@use_case.secondary_cta.label}</span>
                </a>
                <.link
                  :if={not String.starts_with?(@use_case.secondary_cta.href, "/docs/")}
                  navigate={@use_case.secondary_cta.href}
                  class="cloak-button"
                >
                  <span>{@use_case.secondary_cta.label}</span>
                </.link>

                <ShareDialog.share_dialog
                  id={"cloak-for-share-#{@use_case.slug}"}
                  title={"Share #{@use_case.label}"}
                  eyebrow="Regents Cloak · Share link"
                  label="Share"
                  message={@use_case.share_text}
                  url={@share_url}
                  image={@share_card_path}
                  image_alt={"1200×630 share card for #{@use_case.title}"}
                  film_url={
                    if @use_case.film_kind,
                      do: "/cloak/share-film/#{@use_case.film_kind}.mp4?download=1"
                  }
                  film_label="Download speed film (MP4)"
                />
              </div>
            </div>

            <figure class="cks-card-figure cks-card-figure--hero">
              <img
                id={"for-og-preview-#{@use_case.slug}"}
                src={@share_card_path}
                alt={"1200×630 share card: #{@use_case.headline}"}
                width="1200"
                height="630"
                loading="eager"
              />
            </figure>
          </header>

          <section class="cks-highlights" aria-label="Key capabilities">
            <article
              :for={{item, idx} <- Enum.with_index(@use_case.highlights)}
              class={["cks-highlight", idx == 0 && "cks-highlight--lead"]}
            >
              <span class="cks-highlight__num" aria-hidden="true">0{idx + 1}</span>
              <h2>{item.title}</h2>
              <p>{item.detail}</p>
            </article>
          </section>

          <section
            :if={@use_case.snippet}
            class="cks-snippet-box"
            aria-label={@use_case.snippet_label}
          >
            <div class="cks-snippet-box__head">
              <span>{@use_case.snippet_label}</span>
              <button
                id={"copy-for-snippet-#{@use_case.slug}"}
                type="button"
                class="cks-quiet-btn"
                phx-hook="CopyCommand"
                data-copy={@use_case.snippet}
                data-copy-target={"for-snippet-code-#{@use_case.slug}"}
              >
                Copy command
              </button>
            </div>
            <pre class="cks-snippet-box__code"><code id={"for-snippet-code-#{@use_case.slug}"}>{@use_case.snippet}</code></pre>
          </section>

          <section
            :if={@use_case.slug == "benchmarks"}
            class="cks-films"
            aria-labelledby="cloak-films-heading"
          >
            <div class="cks-sub-strip__head">
              <div>
                <p class="cks-eyebrow">1080×1350 · 30fps H.264 MP4</p>
                <h2 id="cloak-films-heading">Shareable motion films</h2>
              </div>
              <p class="cks-films__note">
                Public benchmark, Techtree uplift, and protocol staking films rendered on demand.
              </p>
            </div>
            <div class="cks-films__grid">
              <article :for={film <- @film_presets} class="cks-film-card" data-accent={film.accent}>
                <h3>{film.title}</h3>
                <p>{film.description}</p>
                <div class="cks-film-card__actions">
                  <a
                    href={film.mp4_path}
                    target="_blank"
                    rel="noopener noreferrer"
                    class="cks-quiet-btn"
                  >
                    Preview MP4 ↗
                  </a>
                  <a href={film.download_path} download class="cks-quiet-btn">
                    Download MP4
                  </a>
                </div>
              </article>
            </div>
          </section>

          <section class="cks-sub-strip" aria-labelledby="for-other-heading">
            <div class="cks-sub-strip__head">
              <h2 id="for-other-heading">More focused Cloak links</h2>
              <div class="cks-inline-links">
                <.link navigate={~p"/cloak/fit"} class="cks-text-link">Hardware fit →</.link>
                <.link navigate={~p"/cloak/stack"} class="cks-text-link">My Cloak Stack →</.link>
              </div>
            </div>
            <div class="cks-for-links">
              <.link
                :for={uc <- @other_use_cases}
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
            <.link navigate={~p"/cloak/fit"}>Hardware fit</.link>
            <span aria-hidden="true">·</span>
            <.link navigate={~p"/cloak/stack"}>My Cloak Stack</.link>
            <span aria-hidden="true">·</span>
            <.link navigate={~p"/cloak/benchmarks"}>Benchmarks</.link>
            <span aria-hidden="true">·</span>
            <.link navigate={~p"/cloak/download"}>Download</.link>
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
