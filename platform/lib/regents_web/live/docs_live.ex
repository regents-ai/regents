defmodule RegentsWeb.DocsLive do
  @moduledoc """
  Unified developer documentation for every Regents Labs product inside the
  product shell: cross-product search, Ask AI, the vGPU + Anime.js central hero
  and clickable colorful company guides gallery on `/docs`, the guide prose,
  and its "On this page" list. The shared shell holds the guide navigation.

  Words come from `RegentsWeb.Docs`. The `Docs` hook runs cross-product search,
  the table of contents and the Ask AI menu.
  """

  use RegentsWeb, :html

  alias Phoenix.LiveView.JS
  alias RegentsWeb.{Cloak, Docs, PublicDocuments}
  alias RegentsWeb.Components.{CloakBrandLogos, RegentLinks, ValueCardCatalog, ValueCards}
  alias RegentsWeb.Docs.Pages

  # Order of product cards on the `/docs` overview hub (products in canonical
  # marketing order, followed by the shared Regents platform docs).
  @hub_product_order ~w(cloak techtree keyfleet autolaunch patchbay regents)

  @company_gallery_groups [
    %{id: "all", label: "All companies"},
    %{id: "local", label: "Local AI"},
    %{id: "cloud", label: "Cloud AI"},
    %{id: "work", label: "Work & Science"},
    %{id: "private", label: "Private Money"}
  ]

  @hero_modes [
    %{id: "all", label: "All Systems"},
    %{id: "cloak", label: "Cloak"},
    %{id: "techtree", label: "Techtree"},
    %{id: "protocols", label: "Protocols"}
  ]

  @doc "What the docs page at `path` shows."
  def read(path) do
    page = Pages.page(path)
    product = Pages.product(page.product)
    body = Docs.body(page)
    {html, toc} = Docs.render(page, body)
    {name, description} = Docs.heading(page)
    {previous, next} = Pages.neighbours(page)
    {github_url, github_name} = github_source(page.path, product)
    ask = "Read #{PublicDocuments.url(page.path)} so you can answer questions about it."
    brand_logos = CloakBrandLogos.docs_brands_for_path(page.path)
    company_gallery = company_gallery(page.path)

    %{
      page: page,
      dom_id: "docs-page-" <> String.replace(page.key || "overview", "/", "-"),
      product: product,
      brand_logos: brand_logos,
      brand_logos_stacked?: CloakBrandLogos.stacked_header?(brand_logos),
      is_home: page.path == "/docs",
      hub_cards: hub_cards(page.path),
      company_gallery: company_gallery,
      company_group_counts: company_group_counts(company_gallery),
      company_groups: @company_gallery_groups,
      hero_modes: @hero_modes,
      promo: promo_banner(page.path),
      value_cards: ValueCardCatalog.for_docs_page(page.path),
      html: html,
      toc: toc,
      markdown: Docs.markdown(page, body),
      markdown_path: page.path <> ".md",
      name: name,
      heading: if(page.path == "/docs", do: "Regents Labs Docs", else: name),
      description: description,
      previous: previous,
      next: next,
      github_url: github_url,
      github_label: "#{github_name} on GitHub",
      claude: "https://claude.ai/new?" <> URI.encode_query(q: ask),
      chatgpt: "https://chatgpt.com/?" <> URI.encode_query(q: ask)
    }
  end

  defp github_source("/docs", _product), do: {"https://github.com/regents-ai", "Regents Labs"}

  defp github_source("/docs/siwa", _product),
    do: {"https://github.com/regents-ai/siwa-server", "siwa-server"}

  defp github_source(_path, product), do: {product.github_url, product.name}

  defp promo_banner("/docs/cloak/cloud/boundless") do
    %{
      id: "docs-promo-boundless",
      eyebrow: "Boundless offer",
      code: "CLOAK",
      title: "20% Discount on Boundless LLM Plans",
      body:
        "Save 20% on prepaid Boundless plans for API key routing in Cloak, or pay per prompt with Tempo USDC.e and Base USDC x402.",
      cta_label: "Claim 20% off",
      href: "https://inference.boundless.network/plans?promo=CLOAK"
    }
  end

  defp promo_banner(_path), do: nil

  defp hub_cards("/docs") do
    for id <- @hub_product_order do
      product = Pages.product(id)

      %{
        id: id,
        name: product.name,
        tagline: product.tagline,
        link:
          if(id == "regents", do: [href: "#topic-pages"], else: [navigate: product.home_path]),
        count_label: page_count_label(product.page_count)
      }
    end
  end

  defp hub_cards(_path), do: []

  defp company_gallery(path) when path in ["/docs", "/docs/cloak"] do
    Enum.map(Cloak.integrations_gallery(), fn item ->
      guide_path = Map.fetch!(item, :guide_path)

      Map.merge(item, %{
        guide_path: guide_path,
        search_hay:
          String.downcase("#{item.name} #{item.subtitle} #{item.group_label} #{item.id}")
      })
    end)
  end

  defp company_gallery(_path), do: []

  defp company_group_counts([]), do: %{}

  defp company_group_counts(items) do
    Enum.reduce(items, %{"all" => length(items)}, fn item, acc ->
      Map.update(acc, item.group, 1, &(&1 + 1))
    end)
  end

  defp page_count_label(1), do: "1 page"
  defp page_count_label(count), do: "#{count} pages"

  attr :docs, :map, required: true

  def page(assigns) do
    assigns = assign(assigns, :iphone_beta?, assigns.docs.page.path == "/docs/iphone")

    ~H"""
    <div
      id={@docs.dom_id}
      class="docs"
      data-docs-product={@docs.product.id}
      phx-hook="Docs"
    >
      <div :if={!@iphone_beta?} class="docs-bar">
        <header class="docs-top">
          <a
            id="docs-github-link"
            class="docs-github"
            href={@docs.github_url}
            target="_blank"
            rel="noopener noreferrer"
            aria-label={"#{@docs.github_label}, opens in a new tab"}
          >
            <RegentLinks.source_icon kind={:github} />
            <span>GitHub</span>
          </a>
          <span class="docs-ask">
            <Regent.Primitives.button
              id="docs-ask-trigger"
              variant="secondary"
              arrow={false}
              popovertarget="docs-ask-menu"
              aria-haspopup="menu"
              aria-controls="docs-ask-menu"
              aria-expanded="false"
            >
              Ask AI
            </Regent.Primitives.button>
            <div id="docs-ask-menu" class="docs-menu" role="menu" popover>
              <a href={@docs.claude} role="menuitem" target="_blank" rel="noopener noreferrer">
                Claude
              </a>
              <a href={@docs.chatgpt} role="menuitem" target="_blank" rel="noopener noreferrer">
                ChatGPT
              </a>
            </div>
          </span>
        </header>
      </div>

      <div class={["docs-body", @docs.is_home && "docs-body--home"]}>
        <article
          id="docs-article"
          class={["docs-article", @docs.is_home && "docs-article--home"]}
          tabindex="-1"
        >
          <section
            :if={@docs.is_home}
            id="docs-hero"
            class="docs-hero"
            phx-hook="DocsHeroInteractive"
            data-docs-hero-mode="all"
            aria-labelledby="docs-hero-title"
          >
            <div
              id="docs-hero-stage"
              class="docs-hero__stage"
              phx-hook="DocsHeroShader"
              phx-mounted={JS.ignore_attributes(["data-docs-hero-ready", "data-docs-hero-mode"])}
              data-docs-hero-mode="all"
            >
              <div class="docs-hero__still" aria-hidden="true"></div>
              <canvas
                class="docs-hero__canvas"
                phx-update="ignore"
                id="docs-hero-canvas"
                aria-hidden="true"
              ></canvas>
            </div>

            <div class="docs-hero__chrome">
              <div class="docs-hero__topbar" data-docs-hero-reveal>
                <span class="docs-hero__eyebrow">
                  <span class="docs-hero__pulse" aria-hidden="true"></span>
                  <span>Regents Labs · Documentation</span>
                </span>

                <div class="docs-hero__controls">
                  <div class="docs-hero__modes" role="group" aria-label="Spectrum focus">
                    <button
                      :for={{mode, idx} <- Enum.with_index(@docs.hero_modes)}
                      type="button"
                      class="docs-hero__mode-btn"
                      data-docs-hero-mode={mode.id}
                      data-active={to_string(idx == 0)}
                      aria-pressed={to_string(idx == 0)}
                    >
                      {mode.label}
                    </button>
                  </div>
                  <button
                    type="button"
                    class="docs-hero__motion-btn"
                    data-docs-motion-toggle
                    data-label-pause="Pause motion"
                    data-label-resume="Play motion"
                    aria-pressed="false"
                  >
                    <span data-docs-motion-label>Pause motion</span>
                  </button>
                </div>
              </div>

              <div class="docs-hero__content">
                <h1 id="docs-hero-title" class="docs-hero__title" data-docs-hero-reveal>
                  {@docs.heading}
                </h1>
                <p class="docs-hero__lede" data-docs-hero-reveal>
                  {@docs.description}
                </p>

                <div class="docs-hero__actions" data-docs-hero-reveal>
                  <.link navigate={~p"/docs/cloak"} class="docs-hero__cta docs-hero__cta--primary">
                    Explore Cloak Docs
                  </.link>
                  <a href="#docs-company-gallery" class="docs-hero__cta docs-hero__cta--ghost">
                    Company Guides
                  </a>
                  <.guide_tools docs={@docs} />
                </div>
              </div>

              <div class="docs-hero__telemetry" data-docs-hero-reveal>
                <span class="docs-hero__stat">
                  <strong>6</strong> Product suites
                </span>
                <span class="docs-hero__stat">
                  <strong>{length(@docs.company_gallery)}</strong> Ecosystem guides
                </span>
                <span class="docs-hero__stat">
                  <a href={~p"/llms.txt"}>llms.txt</a>
                </span>
                <span class="docs-hero__stat">
                  <a href={~p"/openapi.json"}>OpenAPI</a>
                </span>
                <span class="docs-hero__stat">
                  <a href={@docs.product.app_path}>{@docs.product.app_label} →</a>
                </span>
              </div>
            </div>
          </section>

          <nav :if={!@docs.is_home} class="docs-crumbs" aria-label="Breadcrumb">
            <ol>
              <li><.link navigate={~p"/docs"}>Docs</.link></li>
              <li :if={@docs.page.path != "/docs"}>
                <.link navigate={@docs.product.home_path}>{@docs.product.name}</.link>
              </li>
              <li><span aria-current="page">{@docs.name}</span></li>
            </ol>
          </nav>

          <div
            :if={!@docs.is_home && @docs.brand_logos != []}
            class={[
              "docs-title-row",
              @docs.brand_logos_stacked? && "docs-title-row--stacked"
            ]}
          >
            <CloakBrandLogos.docs_header_logos brands={@docs.brand_logos} />
            <h1 class="docs-title">{@docs.heading}</h1>
          </div>
          <h1 :if={!@docs.is_home && @docs.brand_logos == []} class="docs-title">
            {@docs.heading}
          </h1>
          <p :if={!@docs.is_home} class="docs-lede">{@docs.description}</p>

          <div :if={@iphone_beta?} class="docs-actions">
            <a
              id="iphone-testflight"
              href="https://apps.apple.com/app/testflight/id899247664"
              class="rg-button rg-button--primary"
            >
              <span class="rg-button__label">Get TestFlight</span>
            </a>
          </div>

          <div :if={!@iphone_beta? && !@docs.is_home} class="docs-actions">
            <.guide_tools docs={@docs} />
            <a
              :if={@docs.product.id in ~w(keyfleet patchbay techtree autolaunch)}
              href={@docs.product.product_url}
              class="rg-button rg-button--quiet"
            >
              <span class="rg-button__label">{@docs.product.product_label}</span>
            </a>
            <a href={@docs.product.app_path} class="rg-button rg-button--primary">
              <span class="rg-button__label">{@docs.product.app_label}</span>
            </a>
          </div>

          <section :if={@docs.hub_cards != []} class="docs-hub" aria-label="Products">
            <.link
              :for={card <- @docs.hub_cards}
              {card.link}
              class="docs-hub__card"
              data-docs-product={card.id}
            >
              <span class="docs-hub__head">
                <span class="docs-hub__name">
                  <span class="docs-product-dot" aria-hidden="true"></span>
                  {card.name}
                </span>
                <span class="docs-hub__count">{card.count_label}</span>
              </span>
              <span class="docs-hub__tagline">{card.tagline}</span>
            </.link>
          </section>

          <.company_gallery_section
            :if={@docs.company_gallery != []}
            items={@docs.company_gallery}
            groups={@docs.company_groups}
            counts={@docs.company_group_counts}
            wide={@docs.is_home}
          />

          <details
            :if={!@iphone_beta? && @docs.toc != []}
            id="docs-toc-phone"
            class="docs-toc-phone"
            phx-mounted={JS.ignore_attributes(["open"])}
          >
            <summary>On this page</summary>
            <.toc id="docs-toc-phone-list" toc={@docs.toc} />
          </details>

          <section
            :if={@docs.value_cards}
            class="docs-value-cards"
            aria-labelledby={"#{@docs.dom_id}-cards-title"}
          >
            <h2 id={"#{@docs.dom_id}-cards-title"} class="docs-value-cards__title">
              {@docs.value_cards.heading}
            </h2>
            <ValueCards.value_cards
              id={"#{@docs.dom_id}-cards"}
              label={@docs.value_cards.heading}
              layout={@docs.value_cards.layout}
              cards={@docs.value_cards.cards}
            />
          </section>

          <aside
            :if={@docs.promo}
            id={@docs.promo.id}
            class="docs-promo"
            aria-labelledby={"#{@docs.promo.id}-title"}
          >
            <div class="docs-promo__copy">
              <div class="docs-promo__meta">
                <span class="docs-promo__eyebrow">{@docs.promo.eyebrow}</span>
                <span class="docs-promo__code">Code <code>{@docs.promo.code}</code></span>
              </div>
              <p id={"#{@docs.promo.id}-title"} class="docs-promo__title">{@docs.promo.title}</p>
              <p class="docs-promo__body">{@docs.promo.body}</p>
            </div>
            <a
              id={"#{@docs.promo.id}-cta"}
              href={@docs.promo.href}
              target="_blank"
              rel="noopener noreferrer"
              class="rg-button rg-button--primary docs-promo__cta"
              aria-label={"#{@docs.promo.cta_label}: #{@docs.promo.title} (code #{@docs.promo.code}), opens in a new tab"}
            >
              <span class="rg-button__label">{@docs.promo.cta_label}</span>
            </a>
          </aside>

          <div class="docs-prose">{@docs.html}</div>

          <Regent.Primitives.disclosure
            :if={@iphone_beta?}
            id="iphone-guide-tools"
            summary="Guide tools"
            phx-mounted={JS.ignore_attributes(["open"])}
          >
            <.guide_tools docs={@docs} />
          </Regent.Primitives.disclosure>

          <nav :if={@docs.previous || @docs.next} class="docs-pager" aria-label="More docs">
            <.link :if={@docs.previous} class="docs-pager__previous" navigate={@docs.previous.path}>
              <span>Previous</span>
              {@docs.previous.name}
            </.link>
            <.link :if={@docs.next} class="docs-pager__next" navigate={@docs.next.path}>
              <span>Next</span>
              {@docs.next.name}
            </.link>
          </nav>
        </article>

        <aside
          :if={!@iphone_beta? && @docs.toc != []}
          class="docs-toc"
          aria-labelledby="docs-toc-title"
        >
          <p id="docs-toc-title" class="docs-toc__title">On this page</p>
          <.toc id="docs-toc-spy" toc={@docs.toc} spy />
        </aside>
      </div>
    </div>
    """
  end

  attr :items, :list, required: true
  attr :groups, :list, required: true
  attr :counts, :map, required: true
  attr :wide, :boolean, default: false

  defp company_gallery_section(assigns) do
    ~H"""
    <section
      id="docs-company-gallery"
      class={["docs-gallery", @wide && "docs-gallery--wide"]}
      phx-hook="DocsGalleryInteractive"
      aria-labelledby="docs-company-gallery-heading"
    >
      <div class="docs-gallery__head">
        <div class="docs-gallery__title-wrap">
          <h2 id="docs-company-gallery-heading" class="docs-gallery__title">
            Company &amp; Integration Guides
          </h2>
          <span class="docs-gallery__count" data-docs-gallery-count>
            {length(@items)}
          </span>
        </div>
        <p class="docs-gallery__sub">
          Every model lab, local engine, private cloud provider, work network, and private payment rail integrated in Cloak — click any card to jump straight to its guide.
        </p>
      </div>

      <div class="docs-gallery__toolbar">
        <div class="docs-gallery__groups" role="group" aria-label="Filter guides by category">
          <button
            :for={{group, idx} <- Enum.with_index(@groups)}
            type="button"
            class="docs-gallery__group-btn"
            data-docs-gallery-group={group.id}
            data-active={to_string(idx == 0)}
            aria-pressed={to_string(idx == 0)}
          >
            <span>{group.label}</span>
            <span class="docs-gallery__group-count">
              {Map.get(@counts, group.id, 0)}
            </span>
          </button>
        </div>

        <div class="docs-gallery__search-wrap">
          <input
            type="search"
            class="docs-gallery__search"
            placeholder="Filter companies or rails…"
            aria-label="Filter company guides"
            data-docs-gallery-search
          />
          <button
            type="button"
            class="docs-gallery__clear"
            data-docs-gallery-clear
            hidden
          >
            Clear
          </button>
        </div>
      </div>

      <div class="docs-gallery__grid" data-docs-gallery-grid>
        <.link
          :for={item <- @items}
          id={"docs-company-#{item.id}"}
          navigate={item.guide_path}
          class="docs-gallery__card"
          data-docs-gallery-card={item.id}
          data-docs-gallery-card-group={item.group}
          data-docs-gallery-card-hay={item.search_hay}
          data-brand-mark={item.icon}
        >
          <div class="docs-gallery__card-top">
            <span
              class={[
                "docs-gallery__logo",
                Map.get(item, :wide_icon) && "docs-gallery__logo--wide"
              ]}
              data-brand-mark={item.icon}
              data-logo-surface={CloakBrandLogos.surface_for(item.icon)}
              data-logo-pair={item.icon == "bio-molecule" && "true"}
              aria-hidden="true"
            >
              <CloakBrandLogos.brand_mark id={item.icon} variant="gallery" />
            </span>
            <span class="docs-gallery__arrow" aria-hidden="true">→</span>
          </div>

          <div class="docs-gallery__card-body">
            <strong class="docs-gallery__card-name">{item.name}</strong>
            <span class="docs-gallery__card-sub">{item.subtitle}</span>
          </div>

          <div class="docs-gallery__card-foot">
            <span class="docs-gallery__card-group">{item.group_label}</span>
            <span class="docs-gallery__card-cta">Guide</span>
          </div>
        </.link>
      </div>

      <div class="docs-gallery__empty" data-docs-gallery-empty hidden>
        <p>No company guides match that filter.</p>
        <button type="button" class="docs-gallery__reset" data-docs-gallery-reset>
          Show all guides
        </button>
      </div>
    </section>
    """
  end

  attr :docs, :map, required: true

  defp guide_tools(assigns) do
    ~H"""
    <Regent.Primitives.copy_button id="docs-copy" text={@docs.markdown} variant="quiet">
      Copy for LLM
    </Regent.Primitives.copy_button>
    <a
      href={@docs.markdown_path}
      target="_blank"
      rel="noopener noreferrer"
      class="rg-button rg-button--quiet"
      data-docs-markdown
    >
      <span class="rg-button__label">View as Markdown</span>
    </a>
    """
  end

  attr :id, :string, required: true
  attr :toc, :list, required: true
  attr :spy, :boolean, default: false

  # The list the reader follows is marked by the hook, so patches leave it alone.
  defp toc(assigns) do
    ~H"""
    <ul id={@id} class="docs-toc__list" data-docs-spy={@spy} phx-update={@spy && "ignore"}>
      <li :for={entry <- @toc} class={entry.level == 3 && "docs-toc__sub"}>
        <a href={"#" <> entry.id}>{entry.title}</a>
      </li>
    </ul>
    """
  end
end
