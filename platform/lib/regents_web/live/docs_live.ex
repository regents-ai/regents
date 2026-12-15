defmodule RegentsWeb.DocsLive do
  @moduledoc """
  Unified developer documentation for every Regents Labs product inside the
  product shell: cross-product search, Ask AI, the page and its "On this page"
  list. The shared shell holds the guide navigation.

  Words come from `RegentsWeb.Docs`. The `Docs` hook runs cross-product search,
  the table of contents and the Ask AI menu.
  """

  use RegentsWeb, :html

  alias Phoenix.LiveView.JS
  alias RegentsWeb.Components.{CloakBrandLogos, RegentLinks, ValueCardCatalog, ValueCards}
  alias RegentsWeb.{Docs, Docs.Pages, PublicDocuments}

  # Order of product cards on the `/docs` overview hub (products in canonical
  # marketing order, followed by the shared Regents platform docs).
  @hub_product_order ~w(cloak techtree keyfleet autolaunch patchbay regents)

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

    %{
      page: page,
      dom_id: "docs-page-" <> String.replace(page.key || "overview", "/", "-"),
      product: product,
      brand_logos: brand_logos,
      brand_logos_stacked?: CloakBrandLogos.stacked_header?(brand_logos),
      hub_cards: hub_cards(page.path),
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

      <div class="docs-body">
        <article id="docs-article" class="docs-article" tabindex="-1">
          <nav class="docs-crumbs" aria-label="Breadcrumb">
            <ol>
              <li><.link navigate={~p"/docs"}>Docs</.link></li>
              <li :if={@docs.page.path != "/docs"}>
                <.link navigate={@docs.product.home_path}>{@docs.product.name}</.link>
              </li>
              <li><span aria-current="page">{@docs.name}</span></li>
            </ol>
          </nav>

          <div
            :if={@docs.brand_logos != []}
            class={[
              "docs-title-row",
              @docs.brand_logos_stacked? && "docs-title-row--stacked"
            ]}
          >
            <CloakBrandLogos.docs_header_logos brands={@docs.brand_logos} />
            <h1 class="docs-title">{@docs.heading}</h1>
          </div>
          <h1 :if={@docs.brand_logos == []} class="docs-title">{@docs.heading}</h1>
          <p class="docs-lede">{@docs.description}</p>

          <div :if={@iphone_beta?} class="docs-actions">
            <a
              id="iphone-testflight"
              href="https://apps.apple.com/app/testflight/id899247664"
              class="rg-button rg-button--primary"
            >
              <span class="rg-button__label">Get TestFlight</span>
            </a>
          </div>

          <div :if={!@iphone_beta?} class="docs-actions">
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

          <nav
            :if={@docs.page.path == "/docs"}
            class="docs-resources"
            aria-label="Developer resources"
          >
            <a href={~p"/llms.txt"}>llms.txt</a>
            <a href={~p"/openapi.json"}>OpenAPI</a>
          </nav>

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
