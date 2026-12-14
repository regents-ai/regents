defmodule RegentsWeb.Cloak.StackLive do
  @moduledoc """
  Stateless `"My Cloak Stack"` interactive builder & shareable card route at
  `/cloak/stack`.

  Reads and writes strictly allowlisted query parameters (`local`, `cloud`,
  `agents`, `work`) via `RegentsWeb.Cloak.ShareCatalog` — never accepting
  arbitrary user text, preventing XSS/SSRF, and never exposing Private Funds
  or wallet state.
  """

  use RegentsWeb, :live_view

  alias RegentsWeb.{Cloak, PublicDocuments}
  alias RegentsWeb.Cloak.{CloakLive, ShareCatalog}
  alias RegentsWeb.Cloak.Components.ShareDialog
  alias RegentsWeb.Components.Marketing

  @impl true
  def mount(_params, _session, socket) do
    socket =
      socket
      |> assign(
        cloak_github_stars: Cloak.github_stars(),
        categories: ShareCatalog.stack_categories(),
        max_per_category: ShareCatalog.max_stack_per_category(),
        selection: ShareCatalog.default_stack(),
        resolved: [],
        selected_count: 0,
        share_url: "",
        share_card_path: "",
        share_text: ""
      )
      |> maybe_refresh_cloak_stars()

    {:ok, socket}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    selection = ShareCatalog.parse_stack(params)
    {:noreply, assign_selection(socket, selection)}
  end

  @impl true
  def handle_event("toggle_item", %{"category" => cat_str, "slug" => slug}, socket) do
    case parse_category(cat_str) do
      {:ok, cat} ->
        next = ShareCatalog.toggle_stack_item(socket.assigns.selection, cat, slug)
        {:noreply, push_patch(socket, to: stack_patch_target(next), replace: true)}

      :error ->
        {:noreply, socket}
    end
  end

  def handle_event("reset_default", _params, socket) do
    next = ShareCatalog.default_stack()
    {:noreply, push_patch(socket, to: ShareCatalog.stack_path(next), replace: true)}
  end

  def handle_event("clear_stack", _params, socket) do
    {:noreply,
     socket
     |> assign_selection(ShareCatalog.empty_stack())
     |> push_patch(to: "/cloak/stack?local=", replace: true)}
  end

  @impl true
  def handle_async(:cloak_github_stars, {:ok, {:ok, count}}, socket) do
    {:noreply, assign(socket, :cloak_github_stars, count)}
  end

  def handle_async(:cloak_github_stars, _result, socket), do: {:noreply, socket}

  defp stack_patch_target(selection) do
    case ShareCatalog.stack_query(selection) do
      "" -> "/cloak/stack?local="
      qs -> "/cloak/stack?" <> qs
    end
  end

  defp assign_selection(socket, selection) do
    page_path = ShareCatalog.stack_path(selection)
    card_path = ShareCatalog.stack_card_path(selection)
    share_url = PublicDocuments.url(page_path)
    summary = ShareCatalog.stack_summary(selection)

    assign(socket,
      selection: selection,
      resolved: ShareCatalog.resolve_stack(selection),
      selected_count: ShareCatalog.stack_count(selection),
      page_title: "Cloak · My Cloak Stack",
      page_description: summary,
      canonical: share_url,
      share_image: %{
        url: PublicDocuments.url(card_path),
        size: {1200, 630},
        alt: "My Cloak Stack — #{summary}"
      },
      share_url: share_url,
      share_card_path: card_path,
      share_text: ShareCatalog.stack_share_text(selection)
    )
  end

  defp parse_category("local"), do: {:ok, :local}
  defp parse_category("cloud"), do: {:ok, :cloud}
  defp parse_category("agents"), do: {:ok, :agents}
  defp parse_category("work"), do: {:ok, :work}
  defp parse_category(_), do: :error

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
    <div id="cloak-stack-page" data-marketing-page phx-hook="MarketingPage">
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
        <section class="cloak cks-shell" aria-labelledby="cloak-stack-heading">
          <nav class="cg-crumbs" aria-label="Breadcrumb">
            <ol>
              <li><.link navigate={~p"/cloak"}>Cloak</.link></li>
              <li><span aria-current="page">My Cloak Stack</span></li>
            </ol>
          </nav>

          <header class="cks-hero">
            <p class="cks-eyebrow">Stateless stack card · No login, no database, no UTMs</p>
            <h1 id="cloak-stack-heading" class="cks-title">Build your Cloak stack</h1>
            <p class="cks-lede">
              Pick up to {@max_per_category} items in each row. Your selections live cleanly in the URL and render a live 1200×630 card ready for X.
            </p>
          </header>

          <div class="cks-stack-layout">
            <div class="cks-stack-builder" aria-label="Stack selector">
              <section
                :for={cat <- @categories}
                class="cks-panel cks-stack-cat"
                aria-labelledby={"stack-cat-#{cat.param}"}
              >
                <% active_slugs = Map.get(@selection, cat.key, []) %>
                <div class="cks-stack-cat__head">
                  <div>
                    <h2 id={"stack-cat-#{cat.param}"}>{cat.label}</h2>
                    <p>{cat.hint}</p>
                  </div>
                  <span class="cks-stack-cat__count">
                    {length(active_slugs)}/{@max_per_category}
                  </span>
                </div>

                <div class="cks-stack-options" role="group" aria-label={"Choose #{cat.label}"}>
                  <button
                    :for={item <- cat.items}
                    id={"stack-opt-#{cat.param}-#{item.slug}"}
                    type="button"
                    class={[
                      "cks-stack-opt",
                      item.slug in active_slugs && "cks-stack-opt--active"
                    ]}
                    aria-pressed={to_string(item.slug in active_slugs)}
                    disabled={
                      item.slug not in active_slugs and length(active_slugs) >= @max_per_category
                    }
                    phx-click="toggle_item"
                    phx-value-category={cat.param}
                    phx-value-slug={item.slug}
                  >
                    <strong>{item.name}</strong>
                    <span>{item.detail}</span>
                  </button>
                </div>
              </section>

              <div class="cks-stack-controls">
                <button type="button" class="cks-quiet-btn" phx-click="reset_default">
                  Reset starter stack
                </button>
                <button
                  :if={@selected_count > 0}
                  type="button"
                  class="cks-quiet-btn"
                  phx-click="clear_stack"
                >
                  Clear all
                </button>
              </div>
            </div>

            <aside class="cks-panel cks-preview-aside cks-stack-aside" aria-label="Live stack card">
              <div class="cks-panel__head">
                <div>
                  <p class="cks-eyebrow">Live 1200×630 card</p>
                  <h2 class="cks-aside-title">
                    {if @selected_count == 1,
                      do: "1 module selected",
                      else: "#{@selected_count} modules selected"}
                  </h2>
                </div>
              </div>

              <figure class="cks-card-figure">
                <img
                  id="stack-og-preview"
                  src={@share_card_path}
                  alt="Live 1200×630 share card for your Cloak stack"
                  width="1200"
                  height="630"
                />
              </figure>

              <div class="cks-url-bar">
                <label for="stack-clean-url" class="cks-eyebrow">Shareable URL</label>
                <div class="cks-url-bar__row">
                  <input
                    id="stack-clean-url"
                    type="text"
                    class="cks-url-bar__input"
                    value={@share_url}
                    readonly
                  />
                  <button
                    id="stack-copy-url"
                    type="button"
                    class="cks-quiet-btn"
                    phx-hook="CopyCommand"
                    data-copy={@share_url}
                    data-copy-target="stack-clean-url"
                  >
                    Copy
                  </button>
                </div>
              </div>

              <div class="cks-aside-actions cks-aside-actions--stack">
                <ShareDialog.share_dialog
                  id="cloak-stack-share"
                  title="Share your Cloak stack"
                  eyebrow="My Cloak Stack · 1200×630 PNG"
                  label="Share on X"
                  message={@share_text}
                  url={@share_url}
                  image={@share_card_path}
                  image_alt="My Cloak Stack 1200×630 card"
                  button_class="cloak-button cloak-button--main"
                />
                <a
                  href={@share_card_path}
                  download="my-cloak-stack.png"
                  class="cloak-button"
                >
                  Download PNG
                </a>
              </div>

              <p class="cks-honest-note">
                Only allowlisted slugs appear in the link or image. No personal data, wallet addresses, or Private Funds state are ever included.
              </p>

              <.link navigate={~p"/cloak/download"} class="cks-text-link">
                Download Cloak free (MIT) →
              </.link>
            </aside>
          </div>

          <nav class="cloak-hero__links cg-footer-links" aria-label="Cloak resources">
            <.link navigate={~p"/cloak"}>Cloak overview</.link>
            <span aria-hidden="true">·</span>
            <.link navigate={~p"/cloak/fit"}>Hardware fit</.link>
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
