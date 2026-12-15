defmodule RegentsWeb.Cloak.GuidesLive do
  @moduledoc """
  Interactive Cloak Guides hub (`/cloak/guides`) and individual guide views
  (`/cloak/guides/:slug`), backed by the `Regents.Cloak` Ash domain and
  `AshPhoenix.Form` for live toggleable setup paths, LaTeX cryptographic notes,
  syntax-highlighted terminal code blocks, and one-click Copy for Agent exports.
  """

  use RegentsWeb, :live_view

  alias Phoenix.LiveView.JS
  alias Regents.Cloak.GuideOptions
  alias RegentsWeb.{Cloak, PublicDocuments}
  alias RegentsWeb.Cloak.{CloakLive, Guides}
  alias RegentsWeb.Components.Marketing

  @impl true
  def mount(_params, _session, socket) do
    checksums = Cloak.release_checksums()
    guides = Regents.Cloak.list_guides!()
    default_opts = Regents.Cloak.configure_guide_options!(%{})

    socket =
      socket
      |> assign(
        guides: guides,
        guide: nil,
        options: default_opts,
        form: build_form(%{}),
        checksums: checksums,
        cloak_github_stars: Cloak.github_stars(),
        toc: [],
        markdown: "",
        agent_prompt: "",
        markdown_path: Guides.index_path() <> ".md",
        ask_ai: %{claude: "", chatgpt: ""},
        posture: Guides.posture_meta(default_opts),
        network_spec: Guides.network_spec(:base),
        asset_spec: Guides.active_asset_spec(default_opts),
        asset_normalized_note: nil,
        pending_normalized_note: nil,
        structured_content: nil
      )
      |> maybe_refresh_cloak_stars()
      |> maybe_refresh_cloak_release()

    {:ok, socket}
  end

  @impl true
  def handle_params(_params, _uri, %{assigns: %{live_action: :index}} = socket) do
    index_md = Guides.index_markdown(socket.assigns.guides)

    socket =
      socket
      |> assign(PublicDocuments.page(Guides.index_path()))
      |> assign(
        guide: nil,
        markdown: index_md,
        agent_prompt: index_md,
        markdown_path: "/cloak/guides.md"
      )

    {:noreply, socket}
  end

  def handle_params(%{"slug" => slug} = params, _uri, %{assigns: %{live_action: :show}} = socket) do
    case Regents.Cloak.get_guide(slug) do
      {:ok, guide} ->
        raw_params = GuideOptions.params_from_query(params)
        options = Regents.Cloak.configure_guide_options!(raw_params)

        note =
          socket.assigns[:pending_normalized_note] ||
            if params["network"] in [nil, "base"] and params["asset"] == "usdt" and
                 options.asset == :usdc do
              "Base Privacy Pools v2 supports ETH and USDC → ppUSDC (USDT normalized to USDC via Ash)."
            end

        socket =
          socket
          |> assign(:pending_normalized_note, nil)
          |> assign_guide_state(guide, options, note)

        {:noreply, socket}

      {:error, _reason} ->
        raise RegentsWeb.NotFoundError
    end
  end

  @impl true
  def handle_event("configure", %{"guide_options" => form_params}, socket) do
    apply_option_update(socket, form_params)
  end

  def handle_event("set_option", %{"field" => field, "choice" => choice}, socket) do
    current = current_form_params(socket.assigns.options)
    apply_option_update(socket, Map.put(current, field, choice))
  end

  def handle_event("toggle_option", %{"field" => field}, socket) do
    current = current_form_params(socket.assigns.options)
    next = if Map.get(current, field) in [true, "true"], do: "false", else: "true"
    apply_option_update(socket, Map.put(current, field, next))
  end

  def handle_event("reset_options", _params, socket) do
    defaults = Regents.Cloak.configure_guide_options!(%{})
    guide = socket.assigns.guide

    socket =
      socket
      |> assign_guide_state(guide, defaults, nil)
      |> push_patch(to: Guides.guide_path(guide.slug, defaults), replace: true)

    {:noreply, socket}
  end

  @impl true
  def handle_async(:cloak_github_stars, {:ok, {:ok, count}}, socket) do
    {:noreply, assign(socket, :cloak_github_stars, count)}
  end

  def handle_async(:cloak_github_stars, _result, socket), do: {:noreply, socket}

  def handle_async(:cloak_latest_release, {:ok, {:ok, checksums}}, socket) do
    socket = assign(socket, :checksums, checksums)

    socket =
      case socket.assigns.guide do
        nil ->
          socket

        guide ->
          assign_guide_state(
            socket,
            guide,
            socket.assigns.options,
            socket.assigns.asset_normalized_note
          )
      end

    {:noreply, socket}
  end

  def handle_async(:cloak_latest_release, _result, socket), do: {:noreply, socket}

  defp apply_option_update(socket, params) do
    guide = socket.assigns.guide
    prev = socket.assigns.options
    form = build_form(params)

    case AshPhoenix.Form.submit(form, params: params) do
      {:ok, %GuideOptions{} = next_opts} ->
        note =
          if params["network"] == "base" and prev.asset == :usdt and next_opts.asset == :usdc do
            "Base Privacy Pools v2 supports ETH and USDC → ppUSDC (USDT normalized to USDC via Ash)."
          else
            nil
          end

        socket =
          socket
          |> assign(:pending_normalized_note, note)
          |> assign_guide_state(guide, next_opts, note)
          |> push_patch(to: Guides.guide_path(guide.slug, next_opts), replace: true)

        {:noreply, socket}

      {:error, _failed_form} ->
        {:noreply, socket}
    end
  end

  defp assign_guide_state(socket, guide, %GuideOptions{} = options, note) do
    checksums = socket.assigns.checksums
    form = build_form(current_form_params(options))
    effective_opts = if guide.interactive_options?, do: options, else: nil
    markdown = Guides.markdown(guide, options, checksums)
    agent_prompt = Guides.agent_prompt(guide, options, checksums)
    structured = Guides.structured_content(guide, checksums)

    socket
    |> assign(
      page_title: "Cloak · #{guide.short_title}",
      page_description: guide.subtitle,
      guide: guide,
      options: options,
      form: form,
      toc: Guides.toc(guide),
      markdown: markdown,
      agent_prompt: agent_prompt,
      markdown_path: Guides.markdown_path(guide.slug, effective_opts),
      ask_ai: Guides.ask_ai_links(guide, effective_opts),
      posture: Guides.posture_meta(options),
      network_spec: Guides.network_spec(options.network),
      asset_spec: Guides.active_asset_spec(options),
      asset_normalized_note: note,
      structured_content: structured
    )
  end

  defp build_form(params) do
    AshPhoenix.Form.for_action(GuideOptions, :configure,
      domain: Regents.Cloak,
      as: "guide_options",
      params: params
    )
    |> to_form()
  end

  defp current_form_params(%GuideOptions{} = opts) do
    %{
      "install_method" => Atom.to_string(opts.install_method),
      "tor_mode" => Atom.to_string(opts.tor_mode),
      "multi_rpc_quorum" => to_string(opts.multi_rpc_quorum),
      "wallet_source" => Atom.to_string(opts.wallet_source),
      "network" => Atom.to_string(opts.network),
      "asset" => Atom.to_string(opts.asset),
      "prewarm_circuits" => to_string(opts.prewarm_circuits),
      "show_math" => to_string(opts.show_math)
    }
  end

  defp maybe_refresh_cloak_stars(socket) do
    if connected?(socket) and not Cloak.github_stars_fresh?() do
      start_async(socket, :cloak_github_stars, fn -> Cloak.refresh_github_stars() end)
    else
      socket
    end
  end

  defp maybe_refresh_cloak_release(socket) do
    if connected?(socket) and not Cloak.latest_release_fresh?() do
      start_async(socket, :cloak_latest_release, fn -> Cloak.refresh_latest_release() end)
    else
      socket
    end
  end

  # --- Render: Guides Index (`/cloak/guides`) ---

  @impl true
  def render(%{live_action: :index} = assigns) do
    ~H"""
    <div id="cloak-guides-index" data-marketing-page phx-hook="MarketingPage">
      <Marketing.symbols />
      <a class="skip" href="#main">Skip to content</a>

      <Marketing.bar
        current="cloak"
        cta_label="Download for Mac"
        cta_href={Cloak.download_page_path()}
        cta_brand
      >
        <:actions>
          <CloakLive.github_stars_link stars={@cloak_github_stars} />
        </:actions>
      </Marketing.bar>
      <Marketing.sheet
        cta_label="Download for Mac"
        cta_href={Cloak.download_page_path()}
        cta_brand
      />

      <main id="main" class="product-main cloak-marketing-main">
        <section class="cloak cloak-guides-shell" aria-labelledby="cloak-guides-heading">
          <nav class="cg-crumbs" aria-label="Breadcrumb">
            <ol>
              <li><.link navigate={~p"/cloak"}>Cloak</.link></li>
              <li><span aria-current="page">Guides</span></li>
            </ol>
          </nav>

          <header class="cg-hero">
            <p class="cloak-pill">Regents Cloak · Guides · {@checksums.tag}</p>
            <h1 id="cloak-guides-heading" class="cg-title">Cloak Guides</h1>
            <p class="cg-lede">
              Practical walkthroughs for anonymous cloud AI, Android install and desktop pairing, idle earning with Darkbloom, requesting and completing paid tasks on Taskmarket, offline local models, the Radial Command Wheel, and Privacy Pools v2 over per-transaction Tor.
            </p>
            <div class="cg-top-actions">
              <Regent.Primitives.copy_button
                id="cloak-guides-index-copy"
                text={@markdown}
                variant="quiet"
              >
                Copy for Agent
              </Regent.Primitives.copy_button>
              <a
                href="/cloak/guides.md"
                target="_blank"
                rel="noopener noreferrer"
                class="rg-button rg-button--quiet"
              >
                <span class="rg-button__label">View as Markdown</span>
              </a>
              <.link navigate={~p"/cloak/download"} class="rg-button rg-button--primary">
                <span class="rg-button__label">Download Cloak</span>
              </.link>
            </div>
          </header>

          <div class="cg-index-grid">
            <article :for={guide <- @guides} class="cg-index-card">
              <div class="cg-index-card__meta">
                <span class="cg-badge cg-badge--accent">{guide.badge}</span>
                <span class="cg-meta-text">{guide.category}</span>
                <span class="cg-meta-sep" aria-hidden="true">·</span>
                <span class="cg-meta-text">{guide.reading_minutes} min read</span>
              </div>
              <h2 class="cg-index-card__title">
                <.link navigate={Guides.guide_path(guide.slug)}>{guide.title}</.link>
              </h2>
              <p class="cg-index-card__body">{guide.summary}</p>
              <ul
                class="cg-choice-chips"
                aria-label={
                  if guide.interactive_options?,
                    do: "Interactive choices in this guide",
                    else: "Topics covered in this guide"
                }
              >
                <li :for={choice <- guide.interactive_choices} class="cg-choice-chip">
                  {choice}
                </li>
              </ul>
              <div class="cg-index-card__actions">
                <.link
                  navigate={Guides.guide_path(guide.slug)}
                  class="rg-button rg-button--primary"
                >
                  <span class="rg-button__label">
                    {if guide.interactive_options?, do: "Open Interactive Guide", else: "Read Guide"}
                  </span>
                </.link>
                <a
                  href={Guides.markdown_path(guide.slug)}
                  target="_blank"
                  rel="noopener noreferrer"
                  class="rg-button rg-button--quiet"
                >
                  <span class="rg-button__label">Raw .md</span>
                </a>
              </div>
            </article>
          </div>

          <nav class="cloak-hero__links cg-footer-links" aria-label="Cloak resources">
            <.link navigate={~p"/cloak"}>Cloak overview</.link>
            <span aria-hidden="true">·</span>
            <.link navigate={~p"/cloak/download"}>Download</.link>
            <span aria-hidden="true">·</span>
            <.link navigate={~p"/cloak/install"}>Install &amp; checksums</.link>
            <span aria-hidden="true">·</span>
            <.link navigate={~p"/cloak/benchmarks"}>Benchmarks</.link>
            <span aria-hidden="true">·</span>
            <.link navigate={~p"/cloak/vs"}>Compare</.link>
            <span aria-hidden="true">·</span>
            <a href={Cloak.docs_path()}>Developer docs</a>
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

  # --- Render: Interactive Guide Page (`/cloak/guides/:slug`) ---

  @impl true
  def render(%{live_action: :show} = assigns) do
    ~H"""
    <div id="cloak-guide-page" data-marketing-page phx-hook="MarketingPage">
      <Marketing.symbols />
      <a class="skip" href="#main">Skip to content</a>

      <Marketing.bar
        current="cloak"
        cta_label="Download for Mac"
        cta_href={Cloak.download_page_path()}
        cta_brand
      >
        <:actions>
          <CloakLive.github_stars_link stars={@cloak_github_stars} />
        </:actions>
      </Marketing.bar>
      <Marketing.sheet
        cta_label="Download for Mac"
        cta_href={Cloak.download_page_path()}
        cta_brand
      />

      <main id="main" class="product-main cloak-marketing-main">
        <div
          id="cloak-guide-shell"
          class="cloak cloak-guides-shell"
          phx-hook={@guide.supports_math? && ".GuideMath"}
          data-math-enabled={to_string(@guide.supports_math? and @options.show_math)}
        >
          <div class="cg-layout">
            <article class="cg-article" aria-labelledby="cg-guide-heading">
              <nav class="cg-crumbs" aria-label="Breadcrumb">
                <ol>
                  <li><.link navigate={~p"/cloak"}>Cloak</.link></li>
                  <li><.link navigate={~p"/cloak/guides"}>Guides</.link></li>
                  <li><span aria-current="page">{@guide.short_title}</span></li>
                </ol>
              </nav>

              <header class="cg-header">
                <div class="cg-header__meta">
                  <span class="cg-badge cg-badge--accent">{@guide.badge}</span>
                  <span class="cg-meta-text">{@guide.category}</span>
                  <span class="cg-meta-sep" aria-hidden="true">·</span>
                  <span class="cg-meta-text">{@guide.reading_minutes} min read</span>
                  <span class="cg-meta-sep" aria-hidden="true">·</span>
                  <span class="cg-meta-text">Cloak {@checksums.tag}</span>
                </div>

                <h1 id="cg-guide-heading" class="cg-title">{@guide.title}</h1>
                <p class="cg-lede">{@guide.subtitle}</p>

                <%!-- Top Docs-style Action Bar (Copy for Agent, Copy Markdown, View .md, Ask AI) --%>
                <div class="cg-top-actions" role="toolbar" aria-label="Guide actions">
                  <Regent.Primitives.copy_button
                    id="guide-copy-agent"
                    text={@agent_prompt}
                    variant="secondary"
                  >
                    Copy for Agent
                  </Regent.Primitives.copy_button>

                  <Regent.Primitives.copy_button
                    id="guide-copy-md"
                    text={@markdown}
                    variant="quiet"
                  >
                    Copy Markdown
                  </Regent.Primitives.copy_button>

                  <a
                    href={@markdown_path}
                    target="_blank"
                    rel="noopener noreferrer"
                    class="rg-button rg-button--quiet"
                    data-guide-markdown
                  >
                    <span class="rg-button__label">View as Markdown</span>
                  </a>

                  <span class="cg-ask">
                    <Regent.Primitives.button
                      id="guide-ask-trigger"
                      variant="quiet"
                      arrow={false}
                      popovertarget="guide-ask-menu"
                      aria-haspopup="menu"
                      aria-controls="guide-ask-menu"
                      aria-expanded="false"
                    >
                      Ask AI
                    </Regent.Primitives.button>
                    <div id="guide-ask-menu" class="cg-ask-menu" role="menu" popover>
                      <a
                        href={@ask_ai.claude}
                        role="menuitem"
                        target="_blank"
                        rel="noopener noreferrer"
                      >
                        Open in Claude
                      </a>
                      <a
                        href={@ask_ai.chatgpt}
                        role="menuitem"
                        target="_blank"
                        rel="noopener noreferrer"
                      >
                        Open in ChatGPT
                      </a>
                    </div>
                  </span>

                  <%= if @structured_content && @structured_content.cta_external? do %>
                    <a
                      href={@structured_content.cta_href}
                      target="_blank"
                      rel="noopener noreferrer"
                      class="rg-button rg-button--primary"
                    >
                      <span class="rg-button__label">{@structured_content.cta_label}</span>
                    </a>
                  <% else %>
                    <.link
                      navigate={
                        (@structured_content && @structured_content.cta_href) ||
                          ~p"/cloak/download/mac"
                      }
                      class="rg-button rg-button--primary"
                    >
                      <span class="rg-button__label">
                        {(@structured_content && @structured_content.cta_label) || "Download Cloak"}
                      </span>
                    </.link>
                  <% end %>
                </div>

                <%= if @structured_content do %>
                  <div
                    :if={@structured_content.hero_callout}
                    class={["cg-callout", "cg-callout--#{@structured_content.hero_callout.tone}"]}
                    role="note"
                  >
                    <div class="cg-callout__head">{@structured_content.hero_callout.title}</div>
                    <div class="cg-prose">
                      {Guides.render_prose_markdown(@structured_content.hero_callout.body_md)}
                    </div>
                  </div>
                <% else %>
                  <div class="cg-callout cg-callout--ok" role="note">
                    <div class="cg-callout__head">
                      Included in Cloak {@checksums.release} {@checksums.channel}
                    </div>
                    <p>
                      <strong>Cloak {@checksums.release}</strong>
                      includes bundled Tor, global <code>Anon only</code>
                      mode, and <strong>Private Funds</strong>
                      (Privacy Pools v2 and RAILGUN testnet preview) on Mac. On first use, accept the local <strong>Cloak Private Funds Beta Terms</strong>; on macOS, Cloak downloads the signed, Apple-notarized
                      <code>anon_funds_ppv2</code>
                      proving pack on demand.
                    </p>
                  </div>
                <% end %>
              </header>

              <%!-- Mobile TOC --%>
              <details
                id="cg-toc-mobile"
                class="cg-toc-mobile"
                phx-mounted={JS.ignore_attributes(["open"])}
              >
                <summary>On this page</summary>
                <ol class="cg-toc__list">
                  <li :for={item <- @toc}>
                    <a href={"#" <> item.id}>{item.title}</a>
                  </li>
                </ol>
              </details>

              <%= if @structured_content do %>
                <.structured_guide_body
                  guide={@guide}
                  options={@options}
                  content={@structured_content}
                />
              <% else %>
                <.privacy_pools_body
                  guide={@guide}
                  options={@options}
                  form={@form}
                  checksums={@checksums}
                  posture={@posture}
                  network_spec={@network_spec}
                  asset_spec={@asset_spec}
                  asset_normalized_note={@asset_normalized_note}
                />
              <% end %>
            </article>

            <aside class="cg-toc" aria-labelledby="cg-toc-title">
              <p id="cg-toc-title" class="cg-toc__title">On this page</p>
              <ol class="cg-toc__list">
                <li :for={item <- @toc}>
                  <a href={"#" <> item.id}>{item.title}</a>
                </li>
              </ol>

              <%= if @structured_content do %>
                <div class="cg-toc__summary">
                  <p class="cg-toc__title">Quick reference</p>
                  <dl class="cg-toc__dl">
                    <div :for={{label, value} <- @structured_content.quick_facts}>
                      <dt>{label}</dt><dd>{value}</dd>
                    </div>
                  </dl>
                </div>
              <% else %>
                <div class="cg-toc__summary">
                  <p class="cg-toc__title">Active Ash path</p>
                  <dl class="cg-toc__dl">
                    <div>
                      <dt>Install</dt><dd>
                        {if @options.install_method == :homebrew,
                          do: "Homebrew",
                          else: "Signed DMG"}
                      </dd>
                    </div>
                    <div>
                      <dt>Tor</dt><dd>
                        {if @options.tor_mode == :anon_only,
                          do: "Global Anon only",
                          else: "Per-Wallet Tor"}
                      </dd>
                    </div>
                    <div>
                      <dt>Wallet</dt><dd>{wallet_short_label(@options.wallet_source)}</dd>
                    </div>
                    <div>
                      <dt>Network</dt><dd>{@network_spec.name}</dd>
                    </div>
                    <div>
                      <dt>Asset</dt><dd>{String.upcase(to_string(@options.asset))}</dd>
                    </div>
                  </dl>
                </div>
              <% end %>
            </aside>
          </div>
        </div>

        <script :type={Phoenix.LiveView.ColocatedHook} name=".GuideMath">
          const mathModuleURL = "/assets/regent-blog/katex.mjs"

          function renderMath(root) {
            const equations = [...root.querySelectorAll("[data-math-style]")]
            if (!equations.length) return

            import(mathModuleURL)
              .then(({default: katex}) => {
                for (const eq of equations) {
                  if (eq.dataset.mathReady === "true") continue
                  const src = eq.dataset.mathSrc || eq.textContent
                  eq.dataset.mathSrc = src
                  try {
                    katex.render(src, eq, {
                      displayMode: eq.dataset.mathStyle === "display",
                      output: "mathml",
                      trust: false,
                      throwOnError: true,
                      maxExpand: 1000,
                      maxSize: 20,
                    })
                    eq.dataset.mathReady = "true"
                  } catch {
                    eq.dataset.mathReady = "error"
                  }
                }
              })
              .catch(() => {
                for (const eq of equations) eq.dataset.mathReady = "error"
              })
          }

          export default {
            mounted() { renderMath(this.el) },
            updated() { renderMath(this.el) }
          }
        </script>

        <div class="frame cloak-marketing-footer">
          <Marketing.footer current="cloak" huge="Cloak" />
        </div>
      </main>
      <div class="visually-hidden" id="announce" role="status"></div>
    </div>
    """
  end

  # --- Structured Guide Renderer ---

  attr :guide, :any, required: true
  attr :options, :any, required: true
  attr :content, :map, required: true

  defp structured_guide_body(assigns) do
    ~H"""
    <section
      :for={section <- @content.sections}
      id={section.id}
      class="cg-step"
      aria-labelledby={"#{section.id}-title"}
    >
      <div class="cg-step__head">
        <h2 id={"#{section.id}-title"}>{section.title}</h2>
      </div>
      <.guide_block
        :for={block <- section.blocks}
        block={block}
        guide={@guide}
        options={@options}
      />
    </section>

    <section
      :if={@content.closing_note}
      id={@content.closing_note.id}
      class="cg-security-note"
      aria-labelledby={"#{@content.closing_note.id}-title"}
    >
      <h2 id={"#{@content.closing_note.id}-title"}>{@content.closing_note.title}</h2>
      <div class="cg-prose">
        {Guides.render_prose_markdown(@content.closing_note.body_md)}
      </div>
      <div class="cg-security-note__links">
        <%= for {{label, href}, idx} <- Enum.with_index(@content.closing_note.links) do %>
          <span :if={idx > 0} aria-hidden="true">·</span>
          <%= if String.starts_with?(href, "http") do %>
            <a href={href} target="_blank" rel="noopener noreferrer">{label}</a>
          <% else %>
            <.link navigate={href}>{label}</.link>
          <% end %>
        <% end %>
      </div>
    </section>
    """
  end

  attr :block, :any, required: true
  attr :guide, :any, required: true
  attr :options, :any, required: true

  defp guide_block(%{block: {:md, markdown}} = assigns) do
    assigns = assign(assigns, :html, Guides.render_prose_markdown(markdown))

    ~H"""
    <div class="cg-prose">{@html}</div>
    """
  end

  defp guide_block(%{block: {:callout, tone, title, body}} = assigns) do
    assigns =
      assign(assigns,
        tone: tone,
        title: title,
        html: Guides.render_prose_markdown(body)
      )

    ~H"""
    <div class={["cg-callout", "cg-callout--#{@tone}"]} role="note">
      <div class="cg-callout__head">{@title}</div>
      <div class="cg-prose">{@html}</div>
    </div>
    """
  end

  defp guide_block(%{block: {:code, id, lang, title, code}} = assigns) do
    assigns = assign(assigns, id: id, lang: lang, title: title, code: code)

    ~H"""
    <.code_block
      id={@id}
      lang={@lang}
      title={@title}
      code={@code}
      guide={@guide}
      options={@options}
    />
    """
  end

  defp guide_block(%{block: {:table, label, headers, rows}} = assigns) do
    assigns = assign(assigns, label: label, headers: headers, rows: rows)

    ~H"""
    <div class="cg-table-wrap" tabindex="0" role="region" aria-label={@label}>
      <table class="cg-table">
        <thead>
          <tr>
            <th :for={header <- @headers}>{header}</th>
          </tr>
        </thead>
        <tbody>
          <tr :for={row <- @rows}>
            <td :for={cell <- row} class="cg-prose">{Guides.render_prose_markdown(cell)}</td>
          </tr>
        </tbody>
      </table>
    </div>
    """
  end

  defp guide_block(%{block: {:checklist, items}} = assigns) do
    assigns = assign(assigns, :items, items)

    ~H"""
    <ul class="cg-audit-grid">
      <li :for={{title, detail} <- @items}>
        <span class="cg-check-icon" aria-hidden="true">✓</span>
        <div>
          <strong>{title}</strong>
          <div class="cg-prose cg-prose--compact">
            {Guides.render_prose_markdown(detail)}
          </div>
        </div>
      </li>
    </ul>
    """
  end

  defp guide_block(%{block: {:video, src, caption}} = assigns) do
    assigns = assign(assigns, src: src, caption: caption)

    ~H"""
    <figure class="cg-figure">
      <video controls playsinline muted preload="metadata">
        <source src={@src} type="video/mp4" />
      </video>
      <figcaption>{@caption}</figcaption>
    </figure>
    """
  end

  defp guide_block(%{block: {:image, src, width, height, alt, caption}} = assigns) do
    assigns =
      assign(assigns, src: src, width: width, height: height, alt: alt, caption: caption)

    ~H"""
    <figure class="cg-figure">
      <img src={@src} width={@width} height={@height} loading="lazy" alt={@alt} />
      <figcaption>{@caption}</figcaption>
    </figure>
    """
  end

  defp guide_block(%{block: {:diagram, :vitalik_stack}} = assigns) do
    ~H"""
    <.vitalik_stack_diagram />
    """
  end

  defp guide_block(%{block: {:diagram, :command_wheel}} = assigns) do
    ~H"""
    <.command_wheel_diagram />
    """
  end

  defp guide_block(%{block: {:diagram, :taskmarket_flow}} = assigns) do
    ~H"""
    <.taskmarket_flow_diagram />
    """
  end

  defp vitalik_stack_diagram(assigns) do
    ~H"""
    <figure
      class="cg-diagram"
      aria-label="Diagram mapping Vitalik's paranoid mode anonymous cloud AI layers to Regents Cloak"
    >
      <svg viewBox="0 0 760 214" role="img" aria-labelledby="vitalik-diag-title">
        <title id="vitalik-diag-title">Anonymous Cloud AI architecture in Regents Cloak</title>
        <defs>
          <marker
            id="cg-arrow-vk"
            viewBox="0 0 10 10"
            refX="8"
            refY="5"
            markerWidth="6"
            markerHeight="6"
            orient="auto-start-reverse"
          >
            <path d="M 0 1 L 10 5 L 0 9 z" fill="currentColor" opacity="0.65" />
          </marker>
        </defs>

        <rect x="12" y="24" width="166" height="162" rx="10" class="cg-svg-box" />
        <text x="26" y="52" class="cg-svg-heading">1. Local Scrub</text>
        <text x="26" y="72" class="cg-svg-sub">On your machine</text>
        <rect x="24" y="88" width="142" height="32" rx="6" class="cg-svg-pill" />
        <text x="32" y="108" class="cg-svg-mono">Private Data Mask</text>
        <rect x="24" y="130" width="142" height="40" rx="6" class="cg-svg-pill" />
        <text x="32" y="148" class="cg-svg-mono">Privacy Shield</text>
        <text x="32" y="162" class="cg-svg-mono-sm">+ Local Rewriter</text>

        <line x1="178" y1="105" x2="210" y2="105" class="cg-svg-line" marker-end="url(#cg-arrow-vk)" />

        <rect x="214" y="24" width="166" height="162" rx="10" class="cg-svg-box cg-svg-box--accent" />
        <text x="228" y="52" class="cg-svg-heading">2. Tor + Cover</text>
        <text x="228" y="72" class="cg-svg-sub">Anon only lock</text>
        <rect x="226" y="88" width="142" height="32" rx="6" class="cg-svg-pill" />
        <text x="234" y="108" class="cg-svg-mono">Fresh Tor circuit</text>
        <rect x="226" y="130" width="142" height="40" rx="6" class="cg-svg-pill" />
        <text x="234" y="148" class="cg-svg-mono">Cover traffic</text>
        <text x="234" y="162" class="cg-svg-mono-sm">Remote DNS · No TLS resume</text>

        <line x1="380" y1="105" x2="412" y2="105" class="cg-svg-line" marker-end="url(#cg-arrow-vk)" />

        <rect x="416" y="24" width="160" height="162" rx="10" class="cg-svg-box cg-svg-box--ok" />
        <text x="430" y="52" class="cg-svg-heading">3. zkAPI Pay</text>
        <text x="430" y="72" class="cg-svg-sub">Unlinkable auth</text>
        <rect x="428" y="88" width="136" height="32" rx="6" class="cg-svg-pill" />
        <text x="436" y="108" class="cg-svg-mono">One-time ZK cred</text>
        <rect x="428" y="130" width="136" height="40" rx="6" class="cg-svg-pill" />
        <text x="436" y="148" class="cg-svg-mono">30-day ETH deposit</text>
        <text x="436" y="162" class="cg-svg-mono-sm">No card or email</text>

        <line x1="576" y1="105" x2="608" y2="105" class="cg-svg-line" marker-end="url(#cg-arrow-vk)" />

        <rect x="612" y="42" width="136" height="126" rx="10" class="cg-svg-box" />
        <text x="626" y="74" class="cg-svg-heading">4. Cloud LLM</text>
        <text x="626" y="98" class="cg-svg-sub">Sees zero IP link</text>
        <text x="626" y="116" class="cg-svg-sub">Zero billing link</text>
        <text x="626" y="134" class="cg-svg-sub">Rewritten prose</text>
      </svg>
      <figcaption>
        Every prompt (from Cloak Chat or coding agents on <code>127.0.0.1:8742</code>) is scrubbed and rewritten locally, routed over a fresh Tor circuit with cover traffic, and paid with a zero-knowledge
        <code>zkAPI</code>
        credential.
      </figcaption>
    </figure>
    """
  end

  defp command_wheel_diagram(assigns) do
    ~H"""
    <figure
      class="cg-diagram"
      aria-label="Schematic of Cloak's 2-ring Radial Command Wheel showing 4 quadrants and 16 actions"
    >
      <svg viewBox="0 0 760 292" role="img" aria-labelledby="wheel-diag-title">
        <title id="wheel-diag-title">Cloak 4x4 Radial Command Wheel map</title>

        <%!-- North: ASK --%>
        <rect x="200" y="12" width="360" height="62" rx="8" class="cg-svg-box cg-svg-box--accent" />
        <text x="380" y="34" text-anchor="middle" class="cg-svg-label">ASK (North · W)</text>
        <text x="380" y="55" text-anchor="middle" class="cg-svg-sub">
          1 Quick Bar · 2 Local Chat · 3 Cloud Chat · 4 Voice Note
        </text>

        <%!-- West: OPEN --%>
        <rect x="14" y="96" width="218" height="100" rx="8" class="cg-svg-box" />
        <text x="123" y="120" text-anchor="middle" class="cg-svg-label">OPEN (West · A)</text>
        <text x="123" y="140" text-anchor="middle" class="cg-svg-sub">1 Connected Apps</text>
        <text x="123" y="156" text-anchor="middle" class="cg-svg-sub">2 Cloud &amp; Funds</text>
        <text x="123" y="172" text-anchor="middle" class="cg-svg-sub">
          3 Library / Local · 4 Settings
        </text>

        <%!-- Center Hub --%>
        <circle cx="380" cy="146" r="56" class="cg-svg-box cg-svg-box--ok" />
        <text x="380" y="139" text-anchor="middle" class="cg-svg-label">Center Hub</text>
        <text x="380" y="156" text-anchor="middle" class="cg-svg-sub">Live posture</text>
        <text x="380" y="171" text-anchor="middle" class="cg-svg-mono-sm">Click to cancel</text>

        <%!-- East: POSTURE --%>
        <rect x="528" y="96" width="218" height="100" rx="8" class="cg-svg-box" />
        <text x="637" y="120" text-anchor="middle" class="cg-svg-label">POSTURE (East · D)</text>
        <text x="637" y="140" text-anchor="middle" class="cg-svg-sub">
          1 Local Only · 2 Anon Only
        </text>
        <text x="637" y="156" text-anchor="middle" class="cg-svg-sub">3 All Modes</text>
        <text x="637" y="172" text-anchor="middle" class="cg-svg-sub">4 Pause / Resume Apps</text>

        <%!-- South: PROTECT --%>
        <rect x="186" y="218" width="388" height="62" rx="8" class="cg-svg-box" />
        <text x="380" y="240" text-anchor="middle" class="cg-svg-label">PROTECT (South · S)</text>
        <text x="380" y="261" text-anchor="middle" class="cg-svg-sub">
          1 Scrub Clipboard · 2 Test Secret Block · 3 Live Activity · 4 Trust &amp; Proofs
        </text>

        <%!-- Spokes --%>
        <line x1="380" y1="90" x2="380" y2="74" class="cg-svg-line" />
        <line x1="380" y1="202" x2="380" y2="218" class="cg-svg-line" />
        <line x1="324" y1="146" x2="232" y2="146" class="cg-svg-line" />
        <line x1="436" y1="146" x2="528" y2="146" class="cg-svg-line" />
      </svg>
      <figcaption>
        Hover any inner quadrant to expand its 4 outer actions and click — or press Arrow /
        <code>WASD</code>
        followed by <code>1</code>–<code>4</code>.
      </figcaption>
    </figure>
    """
  end

  defp taskmarket_flow_diagram(assigns) do
    ~H"""
    <figure
      class="cg-diagram"
      aria-label="Diagram of Taskmarket requester and worker workflows running through Cloak's supervised local gate"
    >
      <svg viewBox="0 0 760 284" role="img" aria-labelledby="taskmarket-diag-title">
        <title id="taskmarket-diag-title">
          Taskmarket Requester and Worker flows in Regents Cloak
        </title>
        <defs>
          <marker
            id="cg-arrow-tm"
            viewBox="0 0 10 10"
            refX="8"
            refY="5"
            markerWidth="6"
            markerHeight="6"
            orient="auto-start-reverse"
          >
            <path d="M 0 1 L 10 5 L 0 9 z" fill="currentColor" opacity="0.65" />
          </marker>
        </defs>

        <%!-- Top lane: Requester --%>
        <rect x="12" y="14" width="218" height="92" rx="10" class="cg-svg-box cg-svg-box--accent" />
        <text x="26" y="38" class="cg-svg-heading">Request · 1. Create</text>
        <text x="26" y="58" class="cg-svg-sub">Brief, category &amp; escrow</text>
        <text x="26" y="76" class="cg-svg-mono-sm">Biometric + 402 escrow</text>
        <text x="26" y="92" class="cg-svg-mono-sm">Base Sepolia / Base / Tempo</text>

        <line x1="230" y1="60" x2="266" y2="60" class="cg-svg-line" marker-end="url(#cg-arrow-tm)" />

        <rect x="270" y="14" width="218" height="92" rx="10" class="cg-svg-box" />
        <text x="284" y="38" class="cg-svg-heading">2. Poll &amp; Review</text>
        <text x="284" y="58" class="cg-svg-sub">Track HTTP event feed</text>
        <text x="284" y="76" class="cg-svg-mono-sm">/ecosystem/events · no XMTP</text>
        <text x="284" y="92" class="cg-svg-mono-sm">Verify delivery locally</text>

        <line x1="488" y1="60" x2="524" y2="60" class="cg-svg-line" marker-end="url(#cg-arrow-tm)" />

        <rect x="528" y="14" width="220" height="92" rx="10" class="cg-svg-box cg-svg-box--ok" />
        <text x="542" y="38" class="cg-svg-heading">3. Accept or Reject</text>
        <text x="542" y="58" class="cg-svg-sub">Plain-language payout</text>
        <text x="542" y="76" class="cg-svg-mono-sm">Pay this worker for this task</text>
        <text x="542" y="92" class="cg-svg-mono-sm">Or Reject Delivery</text>

        <%!-- Bottom lane: Worker --%>
        <rect x="12" y="124" width="218" height="92" rx="10" class="cg-svg-box cg-svg-box--accent" />
        <text x="26" y="148" class="cg-svg-heading">Earn · 1. Browse</text>
        <text x="26" y="168" class="cg-svg-sub">Net USDC &amp; bonus scan</text>
        <text x="26" y="186" class="cg-svg-mono-sm">Eligibility + prompt risk</text>
        <text x="26" y="202" class="cg-svg-mono-sm">Hardware-matched $0 model</text>

        <line x1="230" y1="170" x2="266" y2="170" class="cg-svg-line" marker-end="url(#cg-arrow-tm)" />

        <rect x="270" y="124" width="218" height="92" rx="10" class="cg-svg-box" />
        <text x="284" y="148" class="cg-svg-heading">2. Work &amp; Stage</text>
        <text x="284" y="168" class="cg-svg-sub">Isolated Chat (no keys)</text>
        <text x="284" y="186" class="cg-svg-mono-sm">Narrow checks + Leak Scan</text>
        <text x="284" y="202" class="cg-svg-mono-sm">Immutable frozen_sha256</text>

        <line x1="488" y1="170" x2="524" y2="170" class="cg-svg-line" marker-end="url(#cg-arrow-tm)" />

        <rect x="528" y="124" width="220" height="92" rx="10" class="cg-svg-box cg-svg-box--ok" />
        <text x="542" y="148" class="cg-svg-heading">3. Submit &amp; Withdraw</text>
        <text x="542" y="168" class="cg-svg-sub">Header-stripped upload</text>
        <text x="542" y="186" class="cg-svg-mono-sm">Re-hashed pre-upload</text>
        <text x="542" y="202" class="cg-svg-mono-sm">Withdraw to pinned 0x</text>

        <%!-- Shared guardrail foundation --%>
        <rect x="12" y="232" width="736" height="44" rx="8" class="cg-svg-pill" />
        <text x="380" y="250" text-anchor="middle" class="cg-svg-label">
          Cloak Supervised Gate · Dedicated Wallet · Fail-Closed SpendLedger
        </text>
        <text x="380" y="266" text-anchor="middle" class="cg-svg-mono-sm">
          All modes (Local compute) · Optional isolated Tor · Crash-safe Durable Operation Journal
        </text>
      </svg>
      <figcaption>
        Both sides of Taskmarket run inside <strong>Work → Taskmarket</strong>
        with explicit human confirmation, isolated task workspaces, and crash-safe payment reconciliation.
      </figcaption>
    </figure>
    """
  end

  # --- Privacy Pools v2 Interactive Ash Guide Body ---

  attr :guide, :any, required: true
  attr :options, :any, required: true
  attr :form, :any, required: true
  attr :checksums, :map, required: true
  attr :posture, :map, required: true
  attr :network_spec, :map, required: true
  attr :asset_spec, :map, required: true
  attr :asset_normalized_note, :string, default: nil

  defp privacy_pools_body(assigns) do
    ~H"""
    <%!-- Interactive Ash Guide Configurator --%>
    <section id="configure-guide" class="cg-config-card" aria-labelledby="cg-config-title">
      <div class="cg-config-card__head">
        <div>
          <p class="cg-kicker">Interactive path · Powered by Ash</p>
          <h2 id="cg-config-title" class="cg-config-card__title">
            Tailor every step to your setup
          </h2>
        </div>
        <div class="cg-config-card__right">
          <span class={["cg-posture", "cg-posture--#{@posture.id}"]}>
            {@posture.label}
          </span>
          <button
            type="button"
            class="cg-reset-btn"
            phx-click="reset_options"
          >
            Reset defaults
          </button>
        </div>
      </div>
      <p class="cg-config-card__sub">
        {@posture.detail} Switching any choice below updates the steps, terminal commands, URL query string, and
        <strong>Copy for Agent</strong>
        payload live.
      </p>

      <.form
        for={@form}
        id="cloak-guide-options-form"
        phx-change="configure"
        class="cg-config-grid"
      >
        <div class="cg-control">
          <span class="cg-control__label">Install method</span>
          <div class="cg-seg" role="group" aria-label="Install method">
            <.option_pill
              field="install_method"
              value="homebrew"
              active={@options.install_method == :homebrew}
              label="Homebrew"
            />
            <.option_pill
              field="install_method"
              value="dmg"
              active={@options.install_method == :dmg}
              label="Signed DMG"
            />
          </div>
        </div>

        <div class="cg-control">
          <span class="cg-control__label">Tor routing</span>
          <div class="cg-seg" role="group" aria-label="Tor routing">
            <.option_pill
              field="tor_mode"
              value="anon_only"
              active={@options.tor_mode == :anon_only}
              label="Global Anon only"
            />
            <.option_pill
              field="tor_mode"
              value="wallet_only"
              active={@options.tor_mode == :wallet_only}
              label="Per-Wallet Tor"
            />
          </div>
        </div>

        <div class="cg-control cg-control--wide">
          <span class="cg-control__label">Wallet setup</span>
          <div class="cg-seg" role="group" aria-label="Wallet setup">
            <.option_pill
              field="wallet_source"
              value="create_new"
              active={@options.wallet_source == :create_new}
              label="Create New"
            />
            <.option_pill
              field="wallet_source"
              value="import_seed"
              active={@options.wallet_source == :import_seed}
              label="Import 12 Words"
            />
            <.option_pill
              field="wallet_source"
              value="viewing_key"
              active={@options.wallet_source == :viewing_key}
              label="Viewing Key"
            />
            <.option_pill
              field="wallet_source"
              value="hardware_usb"
              active={@options.wallet_source == :hardware_usb}
              label="Ledger / Trezor"
            />
          </div>
        </div>

        <div class="cg-control">
          <span class="cg-control__label">Network</span>
          <div class="cg-seg" role="group" aria-label="Network">
            <.option_pill
              field="network"
              value="base"
              active={@options.network == :base}
              label="Base"
            />
            <.option_pill
              field="network"
              value="ethereum"
              active={@options.network == :ethereum}
              label="Ethereum"
            />
            <.option_pill
              field="network"
              value="sepolia"
              active={@options.network == :sepolia}
              label="Sepolia"
            />
          </div>
        </div>

        <div class="cg-control">
          <span class="cg-control__label">Asset</span>
          <div class="cg-seg" role="group" aria-label="Asset">
            <.option_pill
              field="asset"
              value="usdc"
              active={@options.asset == :usdc}
              label="USDC"
            />
            <.option_pill
              field="asset"
              value="eth"
              active={@options.asset == :eth}
              label="ETH"
            />
            <.option_pill
              field="asset"
              value="usdt"
              active={@options.asset == :usdt}
              disabled={not @network_spec.usdt_supported?}
              label="USDT"
            />
          </div>
        </div>

        <div class="cg-control cg-control--toggles cg-control--wide">
          <button
            type="button"
            class={["cg-switch-pill", @options.multi_rpc_quorum && "is-on"]}
            phx-click="toggle_option"
            phx-value-field="multi_rpc_quorum"
            aria-pressed={to_string(@options.multi_rpc_quorum)}
          >
            <span class="cg-switch-dot" aria-hidden="true"></span>
            <span>Multi-RPC quorum (2+ HTTPS RPCs)</span>
          </button>

          <button
            type="button"
            class={["cg-switch-pill", @options.prewarm_circuits && "is-on"]}
            phx-click="toggle_option"
            phx-value-field="prewarm_circuits"
            aria-pressed={to_string(@options.prewarm_circuits)}
          >
            <span class="cg-switch-dot" aria-hidden="true"></span>
            <span>Pre-warm ZK circuits upfront</span>
          </button>

          <button
            type="button"
            class={["cg-switch-pill", @options.show_math && "is-on"]}
            phx-click="toggle_option"
            phx-value-field="show_math"
            aria-pressed={to_string(@options.show_math)}
          >
            <span class="cg-switch-dot" aria-hidden="true"></span>
            <span>Show LaTeX crypto proofs</span>
          </button>
        </div>
      </.form>

      <p :if={@asset_normalized_note} class="cg-ash-note" role="status">
        {@asset_normalized_note}
      </p>
    </section>

    <%!-- STEP 1 --%>
    <section id="step-1-install" class="cg-step" aria-labelledby="step-1-title">
      <div class="cg-step__head">
        <h2 id="step-1-title">1. Install Cloak (macOS — No Account Needed)</h2>
        <div class="cg-inline-toggle" role="group" aria-label="Step 1 install choice">
          <.option_pill
            field="install_method"
            value="homebrew"
            active={@options.install_method == :homebrew}
            label="Homebrew"
          />
          <.option_pill
            field="install_method"
            value="dmg"
            active={@options.install_method == :dmg}
            label="Signed DMG"
          />
        </div>
      </div>

      <ul class="cg-bullets">
        <li>
          <strong>No sign-up or Regents account required.</strong>
          Cloak runs 100% locally with bundled Tor included (you do not need to install Tor separately).
        </li>
      </ul>

      <%= if @options.install_method == :homebrew do %>
        <ul class="cg-bullets">
          <li>
            Install via Homebrew (also installs the <code>cloak</code> CLI):
          </li>
        </ul>
        <.code_block
          id="code-install-brew"
          lang="bash"
          title="Install Regents Cloak via Homebrew"
          code="brew install --cask regents-ai/tap/regents-cloak"
          guide={@guide}
          options={@options}
        />
        <ul class="cg-bullets">
          <li>
            <em>(Optional verification)</em>
            Confirm Apple Developer ID signature (Team <code>{@checksums.team_id}</code>) and Gatekeeper notarization after installing:
          </li>
        </ul>
        <.code_block
          id="code-verify-brew"
          lang="bash"
          title="Verify Apple signature and notarization"
          code={"codesign -dvv --strict \"/Applications/Cloak.app\"\nspctl --assess --type execute -vv \"/Applications/Cloak.app\""}
          guide={@guide}
          options={@options}
        />
      <% else %>
        <ul class="cg-bullets">
          <li>
            Download <code>{@checksums.dmg_filename}</code>
            from
            <.link navigate={~p"/cloak/download/mac"} class="cg-link">
              https://regents.sh/cloak/download/mac
            </.link>
            (or <a
              href={@checksums.release_url}
              target="_blank"
              rel="noopener noreferrer"
              class="cg-link"
            >
                        GitHub Releases
                      </a>).
          </li>
          <li>
            Drag <strong>Cloak</strong> into <code>/Applications</code> and open it.
          </li>
          <li>
            <em>(Optional verification)</em>
            Check the download against <code>SHA256SUMS.txt</code>
            on GitHub Releases or <.link
              navigate={~p"/cloak/install#verify"}
              class="cg-link"
            >https://regents.sh/cloak/install#verify</.link>:
          </li>
        </ul>
        <.code_block
          id="code-verify-dmg"
          lang="bash"
          title="Verify downloaded DMG SHA-256"
          code={"shasum -a 256 ~/Downloads/#{@checksums.dmg_filename}\n# Expected (#{@checksums.tag}): #{@checksums.dmg_sha256}"}
          guide={@guide}
          options={@options}
        />
        <figure class="cg-figure">
          <img
            src={~p"/images/cloak/install-window.webp"}
            width="640"
            height="388"
            loading="lazy"
            alt="Regents Cloak DMG installer window showing Cloak.app dragged into Applications"
          />
          <figcaption>
            Signed and Apple-notarized DMG (<code>{@checksums.tag}</code>): drag
            <code>Cloak.app</code>
            to <code>/Applications</code>.
          </figcaption>
        </figure>
      <% end %>
    </section>

    <%!-- STEP 2 --%>
    <section id="step-2-tor" class="cg-step" aria-labelledby="step-2-title">
      <div class="cg-step__head">
        <h2 id="step-2-title">2. Lock On Fresh Per-Tx Tor Circuits</h2>
        <div class="cg-inline-toggle" role="group" aria-label="Step 2 Tor mode">
          <.option_pill
            field="tor_mode"
            value="anon_only"
            active={@options.tor_mode == :anon_only}
            label="Global Anon only"
          />
          <.option_pill
            field="tor_mode"
            value="wallet_only"
            active={@options.tor_mode == :wallet_only}
            label="Per-Wallet Tor"
          />
        </div>
      </div>

      <%= if @options.tor_mode == :anon_only do %>
        <p class="cg-p">
          Open <strong>Cloak → Settings → General → Connections</strong>
          and select <strong>Anon only</strong>. This locks Tor on globally inside Cloak’s Supervisor with zero clearnet fallback across every tab, CLI command, and transaction.
        </p>
      <% else %>
        <p class="cg-p">
          Keep <strong>Use Tor for Cloak Private Funds</strong>
          switched <strong>on</strong>
          inside <strong>Private Funds → Privacy &amp; Nodes</strong>. Every wallet RPC, bulk ASP sync, and relayer request stays locked to fresh Tor circuits while other Cloak tabs stay flexible.
        </p>
      <% end %>

      <figure class="cg-figure">
        <img
          src={~p"/images/cloak/guides/settings-connections.webp"}
          width="1200"
          height="800"
          loading="lazy"
          alt="Regents Cloak Settings showing Connections mode selector with Local only, Anon only, and All modes"
        />
        <figcaption>
          Cloak Settings → General → Connections. Picking <strong>Anon only</strong>
          enforces Tor globally with zero clearnet fallback.
        </figcaption>
      </figure>

      <h3 class="cg-h3">
        What Cloak does automatically under the hood (zero config needed)
      </h3>
      <ul class="cg-bullets">
        <li>
          Runs its bundled <code>tor</code>
          daemon on an owner-only Unix socket with <code>IsolateSOCKSAuth</code>
          and remote DNS (<code>ATYP=0x03</code>).
        </li>
        <li>
          Mints fresh random <strong>128-bit SOCKS5 credentials</strong>
          on every RPC, ASP, and relayer request — so every transaction and quote uses its own Tor circuit.
        </li>
        <li>
          Disables TLS session resumption (<code>Resumption::disabled()</code>) and HTTP connection pooling (<code>pool_max_idle_per_host(0)</code>) so relayers and RPCs cannot correlate two circuits via TLS session tickets.
        </li>
        <li>
          Enforces a <strong>bulk-only ASP firewall</strong>
          (blocks individual note <code>/labels</code>
          lookups) and fails closed if Tor drops.
        </li>
      </ul>

      <.tor_isolation_diagram />

      <div :if={@options.show_math} class="cg-math-card">
        <div class="cg-math-card__head">Circuit Unlinkability Model (LaTeX)</div>
        <div class="cg-math-card__body">
          {Guides.render_markdown(
            "For each wallet action $i \\in \\{\\text{deposit},\\; \\text{ASP}_{\\text{bulk}},\\; \\text{quote},\\; \\text{relay}\\}$, Cloak draws a fresh uniform SOCKS5 credential:\n\n$$u_i \\leftarrow \\{0,1\\}^{128}, \\qquad C_i \\perp C_j \\quad (i \\neq j)$$\n\nWith `Resumption::disabled()` and `pool_max_idle_per_host(0)`, neither IP exits nor TLS session tickets link $C_{\\text{deposit}}$, $C_{\\text{ASP}}$, and $C_{\\text{relay}}$."
          )}
        </div>
      </div>

      <%= if @options.multi_rpc_quorum do %>
        <div class="cg-subcard">
          <div class="cg-subcard__head">
            <strong>Multi-RPC Quorum Enabled</strong>
            <span class="cg-badge cg-badge--ok">Fail-closed quorum</span>
          </div>
          <p class="cg-p">
            Under <strong>Privacy &amp; Nodes → Configure…</strong>, add
            <strong>2+ independent HTTPS RPC URLs</strong>
            for <strong>{@network_spec.name}</strong>
            so Cloak cross-checks finalized block hashes over independent Tor circuits and halts if providers disagree:
          </p>
          <.code_block
            id="code-multi-rpc"
            lang="json"
            title={"Configure 2+ independent HTTPS RPCs for #{@network_spec.name}"}
            code={
              ~s|{\n  "network": "#{@options.network}",\n  "rpc_urls": [\n    "https://rpc-provider-a.example/#{@options.network}",\n    "https://rpc-provider-b.example/#{@options.network}"\n  ],\n  "quorum_required": 2\n}|
            }
            guide={@guide}
            options={@options}
          />
        </div>
      <% else %>
        <p class="cg-p cg-p--muted">
          <em>Optional hardening:</em>
          Toggle
          <button
            type="button"
            class="cg-inline-link-btn"
            phx-click="toggle_option"
            phx-value-field="multi_rpc_quorum"
          >
            Multi-RPC quorum
          </button>
          above to add 2+ independent HTTPS RPC URLs under
          <strong>Privacy &amp; Nodes → Configure…</strong>
          for fail-closed finalized block-hash checks.
        </p>
      <% end %>
    </section>

    <%!-- STEP 3 --%>
    <section id="step-3-wallet" class="cg-step" aria-labelledby="step-3-title">
      <div class="cg-step__head">
        <h2 id="step-3-title">3. Create or Import a Wallet</h2>
        <div class="cg-inline-toggle" role="group" aria-label="Step 3 wallet source">
          <.option_pill
            field="wallet_source"
            value="create_new"
            active={@options.wallet_source == :create_new}
            label="Create New"
          />
          <.option_pill
            field="wallet_source"
            value="import_seed"
            active={@options.wallet_source == :import_seed}
            label="Import Seed"
          />
          <.option_pill
            field="wallet_source"
            value="viewing_key"
            active={@options.wallet_source == :viewing_key}
            label="Viewing Key"
          />
          <.option_pill
            field="wallet_source"
            value="hardware_usb"
            active={@options.wallet_source == :hardware_usb}
            label="USB Hardware"
          />
        </div>
      </div>

      <%= case @options.wallet_source do %>
        <% :create_new -> %>
          <div class="cg-branch-card">
            <div class="cg-branch-card__head">
              <h3>Create wallet</h3>
              <span class="cg-badge cg-badge--ok">Recommended · Strongest privacy</span>
            </div>
            <ul class="cg-bullets">
              <li>
                Open <strong>Private Funds</strong>
                in Cloak (accept the local beta terms on first open) and click <strong>Create wallet</strong>.
              </li>
              <li>
                Generates a fresh <strong>12-word BIP-39 recovery phrase</strong>
                locally and seals it in your macOS Keychain (Touch ID / password protected).
              </li>
              <li>
                Write down all 12 words offline on paper or steel before funding. Using a fresh wallet prevents linking historical public EOA activity to new Privacy Pools v2 deposits.
              </li>
            </ul>
          </div>
        <% :import_seed -> %>
          <div class="cg-branch-card">
            <div class="cg-branch-card__head">
              <h3>Add existing (import 12-word phrase)</h3>
              <span class="cg-badge">Existing EOA</span>
            </div>
            <ul class="cg-bullets">
              <li>
                Click <strong>Add existing (import)</strong>
                and paste your existing <strong>12-word BIP-39 recovery phrase</strong>.
              </li>
              <li>
                Cloak restores your standard Ethereum EOA (<code>m/44'/60'/0'/0/0</code>) and deterministically derives/restores your Privacy Pools v2 vault keys on-device.
              </li>
            </ul>
            <div class="cg-callout cg-callout--warn">
              <div class="cg-callout__head">Privacy tip</div>
              <p>
                Importing an existing wallet works cleanly, but using a fresh wallet avoids linking old public EOA history to new Privacy Pools deposits.
              </p>
            </div>
          </div>
        <% :viewing_key -> %>
          <div class="cg-branch-card">
            <div class="cg-branch-card__head">
              <h3>Add existing (Viewing Key · Read-only)</h3>
              <span class="cg-badge">Watch-only</span>
            </div>
            <ul class="cg-bullets">
              <li>
                Click <strong>Add existing (import)</strong>
                and paste a <strong>Viewing Key</strong>
                for read-only shielded balance and ASP inclusion tracking.
              </li>
              <li>
                No spending keys are stored on this Mac. Switch to <strong>Create New</strong>, <strong>Import Seed</strong>, or
                <strong>USB Hardware</strong>
                when you want to sign deposits or private withdrawals.
              </li>
            </ul>
          </div>
        <% :hardware_usb -> %>
          <div class="cg-branch-card">
            <div class="cg-branch-card__head">
              <h3>USB Hardware… (Ledger or Trezor)</h3>
              <span class="cg-badge cg-badge--ok">Hardware-backed</span>
            </div>
            <ul class="cg-bullets">
              <li>
                Click <strong>USB Hardware…</strong>
                and connect your <strong>Ledger</strong>
                or <strong>Trezor</strong>
                over USB (<strong>Bluetooth is blocked</strong>
                by policy).
              </li>
              <li>
                Cloak derives shielded wallet keys deterministically from a hardware signature while keeping your hardware root seed offline.
              </li>
            </ul>
          </div>
      <% end %>

      <p class="cg-p">
        <strong>Local encryption &amp; clipboard hygiene:</strong>
        Local wallet state is encrypted on disk with <code>CSW2</code>
        AEAD (<code>0600</code>, opaque HMAC filename), and any copied secrets auto-clear from the macOS clipboard after
        <strong>30 seconds</strong>
        with <code>.currentHostOnly</code>
        so they never sync via Universal Clipboard.
      </p>
    </section>

    <%!-- STEP 4 --%>
    <section id="step-4-fund" class="cg-step" aria-labelledby="step-4-title">
      <div class="cg-step__head">
        <h2 id="step-4-title">4. Fund the Wallet</h2>
        <div class="cg-inline-toggle" role="group" aria-label="Step 4 network">
          <.option_pill
            field="network"
            value="base"
            active={@options.network == :base}
            label="Base"
          />
          <.option_pill
            field="network"
            value="ethereum"
            active={@options.network == :ethereum}
            label="Ethereum"
          />
          <.option_pill
            field="network"
            value="sepolia"
            active={@options.network == :sepolia}
            label="Sepolia"
          />
        </div>
      </div>

      <ul class="cg-bullets">
        <li>
          Select <strong>{@network_spec.name}</strong>
          (Chain ID <code>{@network_spec.chain_id}</code>) at the top of <strong>Private Funds</strong>.
        </li>
        <li>
          Copy your <strong>Public address (<code>0x…</code>)</strong>
          under <strong>Addresses</strong>
          and send funds from an exchange or another wallet:
          <ul class="cg-bullets cg-bullets--nested">
            <li><strong>Gas:</strong> {@network_spec.gas_note}</li>
            <li>
              <strong>Selected asset:</strong> <code>{@asset_spec.symbol}</code>
              — <span class="cg-tabular">{@asset_spec.minimum}</span>
              ({@asset_spec.yield_note}).
            </li>
          </ul>
        </li>
      </ul>

      <div
        class="cg-table-wrap"
        tabindex="0"
        role="region"
        aria-label="Supported Privacy Pools v2 networks and minimums"
      >
        <table class="cg-table">
          <thead>
            <tr>
              <th>Network</th>
              <th>Supported Assets &amp; Minimums</th>
              <th>Notes</th>
            </tr>
          </thead>
          <tbody>
            <tr class={@options.network == :base && "is-selected"}>
              <td><strong>Base</strong> <code>8453</code></td>
              <td class="cg-tabular">
                ETH (≥ 0.004 ETH), USDC → ppUSDC (≥ 10 USDC), ETH → ppETH (≥ 0.004 ETH)
              </td>
              <td>ppUSDC earns Aave v3 yield; lowest L2 gas</td>
            </tr>
            <tr class={@options.network == :ethereum && "is-selected"}>
              <td><strong>Ethereum</strong> <code>1</code></td>
              <td class="cg-tabular">
                ETH (≥ 0.004 ETH), USDC → ppUSDC, USDT → ppUSDT, ETH → ppETH
              </td>
              <td>Full mainnet liquidity and USDT support</td>
            </tr>
            <tr class={@options.network == :sepolia && "is-selected"}>
              <td><strong>Sepolia</strong> <code>11155111</code></td>
              <td class="cg-tabular">ETH, USDC, USDT</td>
              <td>Zero-cost rehearsal before mainnet</td>
            </tr>
          </tbody>
        </table>
      </div>
    </section>

    <%!-- STEP 5 --%>
    <section id="step-5-privacy-pools" class="cg-step" aria-labelledby="step-5-title">
      <div class="cg-step__head">
        <h2 id="step-5-title">5. Use Privacy Pools v2 Over Per-Tx Tor</h2>
        <button
          type="button"
          class={["cg-switch-pill", @options.prewarm_circuits && "is-on"]}
          phx-click="toggle_option"
          phx-value-field="prewarm_circuits"
          aria-pressed={to_string(@options.prewarm_circuits)}
        >
          <span class="cg-switch-dot" aria-hidden="true"></span>
          <span>Pre-warm ZK circuits</span>
        </button>
      </div>

      <%= if @options.prewarm_circuits do %>
        <div class="cg-callout cg-callout--ok">
          <div class="cg-callout__head">Pre-warm ZK circuits (recommended)</div>
          <p>
            Click <strong>Pre-warm</strong>
            under <strong>Privacy &amp; Nodes</strong>
            once so Groth16 proving files are cached locally and SHA-256 verified upfront — preventing on-demand download timing leaks right before a transaction.
          </p>
        </div>
      <% else %>
        <p class="cg-p cg-p--muted">
          <em>On-demand mode selected:</em>
          ZK circuit files will download and SHA-256 verify on your first shield/withdraw. Enable
          <strong>Pre-warm ZK circuits</strong>
          if you want zero download timing signals before transacting.
        </p>
      <% end %>

      <.privacy_pools_lifecycle_diagram />

      <%= if @options.wallet_source == :viewing_key do %>
        <div class="cg-branch-card">
          <div class="cg-branch-card__head">
            <h3>Viewing Key mode (read-only ASP tracking)</h3>
            <span class="cg-badge">Watch-only</span>
          </div>
          <p class="cg-p">
            Cloak syncs the bulk Association Set Provider (ASP) root over an isolated Tor circuit and monitors which notes move from
            <strong>Pending ASP</strong>
            to <strong>Spendable</strong>. To deposit, withdraw, or ragequit, switch Step 3 to a signing wallet.
          </p>
        </div>
      <% else %>
        <ol class="cg-flow-steps">
          <li>
            <strong>Deposit (Shield):</strong>
            Choose <strong>Privacy Pools v2</strong>, pick <strong>{@asset_spec.symbol}</strong>
            on <strong>{@network_spec.name}</strong>, enter a common, round deposit amount (e.g. {@asset_spec.example_amount}), and approve with <strong>Touch ID</strong>. Cloak broadcasts the deposit over a fresh Tor circuit and saves the encrypted note locally.
          </li>
          <li>
            <strong>Wait for ASP inclusion:</strong>
            Cloak syncs the Association Set Provider (ASP) in bulk over a separate Tor circuit (never querying your individual note). Once your deposit enters the active ASP root, the note moves from
            <code>Pending ASP</code>
            to <code>Spendable</code>.
          </li>
          <li>
            <strong>Withdraw or Pay Privately:</strong>
            Choose <strong>Withdraw / Pay</strong>, enter a fresh recipient address (<em>never</em>
            your original funding EOA — use a fresh Cloak one-time ephemeral <code>0x</code>
            address, and do not send to <code>ERC-5564</code> <code>st:</code>
            stealth addresses since scanning and sweeping are not implemented yet), review the relayer fee cap, and confirm with <strong>Touch ID</strong>. Cloak proves the withdrawal locally inside a
            <strong>zero-network sandbox</strong>
            and submits it to the Privacy Pools v2 relayer over a brand-new isolated Tor circuit separate from earlier RPC and ASP syncs.
          </li>
        </ol>

        <div class="cg-callout cg-callout--warn">
          <div class="cg-callout__head">Emergency exit (Ragequit)</div>
          <p>
            <strong>Ragequit</strong>
            is always available permissionlessly to exit directly back to the original depositor address if an ASP ever excludes a note — however, it breaks unlinkability and requires explicit confirmation.
          </p>
        </div>
      <% end %>

      <div :if={@options.show_math} class="cg-math-card">
        <div class="cg-math-card__head">
          Zero-Knowledge Note &amp; ASP Membership Proof (LaTeX)
        </div>
        <div class="cg-math-card__body">
          {Guides.render_markdown(
            "A Privacy Pools v2 note commits amount $v$, ASP label $\\ell$, nullifier key $k$, and randomness $r$:\n\n$$C = \\mathrm{Poseidon}(v,\\; \\ell,\\; k,\\; r), \\qquad h = \\mathrm{Poseidon}(k,\\; \\ell)$$\n\nInside Cloak's zero-network local prover sandbox, a private withdrawal constructs a Groth16 proof $\\pi_{\\text{Groth16}}$ showing:\n\n$$\\exists\\,(v, \\ell, k, r, \\mathrm{path}_{\\text{state}}, \\mathrm{path}_{\\text{ASP}}) : C \\in R_{\\text{state}} \\;\\land\\; \\ell \\in R_{\\text{ASP}} \\;\\land\\; h \\notin \\mathcal{N}$$\n\nOnly the nullifier $h$, new commitment $C'$, and public relayer fee cap reach the chain — never the link between $C$ and $h$."
          )}
        </div>
      </div>
    </section>

    <%!-- STEP 6 --%>
    <section id="step-6-verify" class="cg-step" aria-labelledby="step-6-title">
      <div class="cg-step__head">
        <h2 id="step-6-title">6. Verify Your Privacy Setup Anytime</h2>
      </div>

      <p class="cg-p">
        Click <strong>Privacy Audit…</strong>
        inside <strong>Private Funds</strong>
        to run a live self-check confirming every isolation invariant:
      </p>

      <ul class="cg-audit-grid">
        <li>
          <span class="cg-check-icon" aria-hidden="true">✓</span>
          <div>
            <strong>Isolated Tor</strong>
            <p>
              <code>IsolateSOCKSAuth</code>, remote DNS (<code>ATYP=0x03</code>), and TLS resumption disabled.
            </p>
          </div>
        </li>
        <li>
          <span class="cg-check-icon" aria-hidden="true">✓</span>
          <div>
            <strong>Encrypted CSW2 local state</strong>
            <p><code>0600</code> permissions with opaque HMAC filename on disk.</p>
          </div>
        </li>
        <li>
          <span class="cg-check-icon" aria-hidden="true">✓</span>
          <div>
            <strong>Verified ZK circuits</strong>
            <p>SHA-256 verification across every cached Groth16 proving artifact.</p>
          </div>
        </li>
        <li>
          <span class="cg-check-icon" aria-hidden="true">✓</span>
          <div>
            <strong>Live RPC quorum &amp; Chainlink checks</strong>
            <p>
              Plus optional <strong>Copy redacted proof</strong>
              (strips addresses, balances, and secrets) to share or archive.
            </p>
          </div>
        </li>
      </ul>

      <p class="cg-p">
        You can also inspect Cloak’s local runtime and cryptographic readiness from Terminal:
      </p>

      <.code_block
        id="code-cli-verify"
        lang="bash"
        title="Check Cloak runtime and cryptographic posture via CLI"
        code="cloak status\ncloak crypto-status"
        guide={@guide}
        options={@options}
      />
    </section>

    <%!-- SECURITY NOTE --%>
    <section
      id="security-note"
      class="cg-security-note"
      aria-labelledby="security-note-title"
    >
      <h2 id="security-note-title">Security Note (Dec 2026)</h2>
      <p>
        Keep shielded balances modest while Privacy Pools and RAILGUN transition off BN254 Groth16 to next-generation and post-quantum proving, and always back up your 12-word recovery phrase offline before wiping or switching Macs.
      </p>
      <div class="cg-security-note__links">
        <.link navigate={~p"/cloak/guides"}>All Cloak guides</.link>
        <span aria-hidden="true">·</span>
        <.link navigate={~p"/cloak/install#verify"}>Verify release checksums</.link>
        <span aria-hidden="true">·</span>
        <a href="https://regents.sh/patchbay/cloak">Discuss on Patchbay</a>
      </div>
    </section>
    """
  end

  # --- Reusable Components ---

  attr :field, :string, required: true
  attr :value, :string, required: true
  attr :label, :string, required: true
  attr :active, :boolean, default: false
  attr :disabled, :boolean, default: false

  defp option_pill(assigns) do
    ~H"""
    <button
      type="button"
      class={["cg-seg__btn", @active && "is-active"]}
      phx-click="set_option"
      phx-value-field={@field}
      phx-value-choice={@value}
      aria-pressed={to_string(@active)}
      disabled={@disabled}
    >
      {@label}
    </button>
    """
  end

  attr :id, :string, required: true
  attr :lang, :string, required: true
  attr :title, :string, required: true
  attr :code, :string, required: true
  attr :guide, :any, required: true
  attr :options, :any, required: true

  defp code_block(assigns) do
    assigns =
      assign(assigns,
        lines: Guides.highlight_lines(assigns.code, assigns.lang),
        agent_copy:
          Guides.code_agent_prompt(
            assigns.title,
            assigns.lang,
            assigns.code,
            assigns.guide,
            assigns.options
          )
      )

    ~H"""
    <div class="cg-code" data-code-block={@id}>
      <div class="cg-code__head">
        <span class="cg-code__lang">{@lang}</span>
        <div class="cg-code__actions">
          <button
            id={"#{@id}-agent"}
            type="button"
            class="rg-copy rg-copy--icon cg-code__btn"
            aria-label={"Copy #{@title} for Agent"}
            title="Copy step prompt for AI agent (@)"
            phx-mounted={JS.ignore_attributes(["data-copy-state"])}
            data-copy-text={@agent_copy}
            data-copy-status={"#{@id}-agent-status"}
          >
            <span class="rg-copy__idle cg-code__at" aria-hidden="true">@</span>
            <span class="rg-copy__copied" aria-hidden="true">✓</span>
            <span class="rg-copy__failed" aria-hidden="true">×</span>
          </button>
          <span id={"#{@id}-agent-status"} class="rg-copy__status" role="status" phx-update="ignore"></span>

          <button
            id={"#{@id}-copy"}
            type="button"
            class="rg-copy rg-copy--icon cg-code__btn"
            aria-label={"Copy #{@lang} code"}
            title="Copy code"
            phx-mounted={JS.ignore_attributes(["data-copy-state"])}
            data-copy-text={@code}
            data-copy-status={"#{@id}-copy-status"}
          >
            <span class="rg-copy__idle" aria-hidden="true">
              <svg
                viewBox="0 0 16 16"
                width="14"
                height="14"
                fill="none"
                stroke="currentColor"
                stroke-width="1.5"
              >
                <rect x="5.5" y="5.5" width="8" height="8" rx="1.5" />
                <path d="M3.5 10.5H3a1.5 1.5 0 0 1-1.5-1.5V3A1.5 1.5 0 0 1 3 1.5h6A1.5 1.5 0 0 1 10.5 3v.5" />
              </svg>
            </span>
            <span class="rg-copy__copied" aria-hidden="true">✓</span>
            <span class="rg-copy__failed" aria-hidden="true">×</span>
          </button>
          <span id={"#{@id}-copy-status"} class="rg-copy__status" role="status" phx-update="ignore"></span>
        </div>
      </div>
      <pre class="cg-code__pre" tabindex="0"><code><span :for={line <- @lines} class="cg-code__line"><span :for={{kind, text} <- line} class={"cg-tok--#{kind}"}>{text}</span></span></code></pre>
    </div>
    """
  end

  defp tor_isolation_diagram(assigns) do
    ~H"""
    <figure
      class="cg-diagram"
      aria-label="Diagram showing Cloak per-transaction Tor circuit isolation"
    >
      <svg viewBox="0 0 760 228" role="img" aria-labelledby="tor-diag-title">
        <title id="tor-diag-title">Per-transaction Tor circuit isolation in Regents Cloak</title>
        <defs>
          <marker
            id="cg-arrow"
            viewBox="0 0 10 10"
            refX="8"
            refY="5"
            markerWidth="6"
            markerHeight="6"
            orient="auto-start-reverse"
          >
            <path d="M 0 1 L 10 5 L 0 9 z" fill="currentColor" opacity="0.65" />
          </marker>
        </defs>

        <%!-- Left: Cloak Local Box --%>
        <rect x="14" y="34" width="188" height="160" rx="10" class="cg-svg-box" />
        <text x="30" y="62" class="cg-svg-heading">Regents Cloak</text>
        <text x="30" y="83" class="cg-svg-sub">100% local on Mac</text>
        <rect x="28" y="98" width="160" height="34" rx="6" class="cg-svg-pill" />
        <text x="38" y="119" class="cg-svg-mono">CSW2 AEAD · Touch ID</text>
        <rect x="28" y="142" width="160" height="36" rx="6" class="cg-svg-pill" />
        <text x="38" y="159" class="cg-svg-mono">Resumption::disabled()</text>
        <text x="38" y="172" class="cg-svg-mono-sm">pool_max_idle(0)</text>

        <%!-- Middle: Bundled Tor Daemon --%>
        <line x1="202" y1="114" x2="252" y2="114" class="cg-svg-line" marker-end="url(#cg-arrow)" />
        <rect x="256" y="44" width="174" height="140" rx="10" class="cg-svg-box cg-svg-box--accent" />
        <text x="272" y="72" class="cg-svg-heading">Bundled Tor</text>
        <text x="272" y="92" class="cg-svg-mono">Unix socket (0600)</text>
        <text x="272" y="111" class="cg-svg-mono">IsolateSOCKSAuth</text>
        <text x="272" y="130" class="cg-svg-mono">Remote DNS (ATYP=3)</text>
        <text x="272" y="154" class="cg-svg-sub">Fresh 128-bit creds / req</text>
        <text x="272" y="170" class="cg-svg-sub">Fail-closed if Tor drops</text>

        <%!-- Three isolated exit circuits --%>
        <path d="M 430 82 C 472 82, 470 42, 516 42" class="cg-svg-line" marker-end="url(#cg-arrow)" />
        <line x1="430" y1="114" x2="516" y2="114" class="cg-svg-line" marker-end="url(#cg-arrow)" />
        <path
          d="M 430 146 C 472 146, 470 186, 516 186"
          class="cg-svg-line"
          marker-end="url(#cg-arrow)"
        />

        <rect x="520" y="16" width="226" height="52" rx="8" class="cg-svg-box" />
        <text x="534" y="38" class="cg-svg-label">Circuit A · Deposit RPC</text>
        <text x="534" y="55" class="cg-svg-sub">u₁ → Shield tx broadcast</text>

        <rect x="520" y="88" width="226" height="52" rx="8" class="cg-svg-box" />
        <text x="534" y="110" class="cg-svg-label">Circuit B · Bulk ASP Sync</text>
        <text x="534" y="127" class="cg-svg-sub">u₂ → Individual /labels blocked</text>

        <rect x="520" y="160" width="226" height="52" rx="8" class="cg-svg-box" />
        <text x="534" y="182" class="cg-svg-label">Circuit C · Relayer Withdraw</text>
        <text x="534" y="199" class="cg-svg-sub">u₃ → Zero-network proof submit</text>
      </svg>
      <figcaption>
        Each RPC deposit, bulk ASP sync, and relayer submission receives its own 128-bit SOCKS5 credential and isolated Tor exit circuit.
      </figcaption>
    </figure>
    """
  end

  defp privacy_pools_lifecycle_diagram(assigns) do
    ~H"""
    <figure
      class="cg-diagram"
      aria-label="Diagram of Privacy Pools v2 deposit, ASP inclusion, and private withdrawal lifecycle"
    >
      <svg viewBox="0 0 760 198" role="img" aria-labelledby="pp-diag-title">
        <title id="pp-diag-title">Privacy Pools v2 lifecycle in Regents Cloak</title>
        <defs>
          <marker
            id="cg-arrow-pp"
            viewBox="0 0 10 10"
            refX="8"
            refY="5"
            markerWidth="6"
            markerHeight="6"
            orient="auto-start-reverse"
          >
            <path d="M 0 1 L 10 5 L 0 9 z" fill="currentColor" opacity="0.65" />
          </marker>
        </defs>

        <%!-- Main happy path --%>
        <rect x="12" y="24" width="128" height="62" rx="8" class="cg-svg-box" />
        <text x="24" y="48" class="cg-svg-label">1. Deposit</text>
        <text x="24" y="67" class="cg-svg-sub">Round amount</text>

        <line x1="140" y1="55" x2="168" y2="55" class="cg-svg-line" marker-end="url(#cg-arrow-pp)" />

        <rect x="172" y="24" width="144" height="62" rx="8" class="cg-svg-box" />
        <text x="184" y="48" class="cg-svg-label">2. Pending ASP</text>
        <text x="184" y="67" class="cg-svg-sub">Bulk sync over Tor</text>

        <line x1="316" y1="55" x2="344" y2="55" class="cg-svg-line" marker-end="url(#cg-arrow-pp)" />

        <rect x="348" y="24" width="182" height="62" rx="8" class="cg-svg-box cg-svg-box--accent" />
        <text x="360" y="48" class="cg-svg-label">3. Local ZK Proof</text>
        <text x="360" y="67" class="cg-svg-sub">Spendable · 0-net sandbox</text>

        <line x1="530" y1="55" x2="558" y2="55" class="cg-svg-line" marker-end="url(#cg-arrow-pp)" />

        <rect x="562" y="24" width="186" height="62" rx="8" class="cg-svg-box cg-svg-box--ok" />
        <text x="574" y="48" class="cg-svg-label">4. Relayed Withdraw</text>
        <text x="574" y="67" class="cg-svg-sub">Fresh 0x recipient</text>

        <%!-- Emergency Ragequit Branch --%>
        <path
          d="M 244 86 L 244 148 L 284 148"
          class="cg-svg-line cg-svg-line--warn"
          marker-end="url(#cg-arrow-pp)"
        />
        <rect x="288" y="120" width="420" height="58" rx="8" class="cg-svg-box cg-svg-box--warn" />
        <text x="304" y="144" class="cg-svg-label">Emergency Exit: Ragequit</text>
        <text x="304" y="163" class="cg-svg-sub">
          Permissionless exit to original depositor (breaks unlinkability)
        </text>
      </svg>
      <figcaption>
        Notes move from <code>Pending ASP</code>
        to <code>Spendable</code>
        via bulk Tor sync; proofs run in a zero-network local sandbox before relaying over a fresh Tor circuit.
      </figcaption>
    </figure>
    """
  end

  defp wallet_short_label(:create_new), do: "Create New"
  defp wallet_short_label(:import_seed), do: "Import 12 Words"
  defp wallet_short_label(:viewing_key), do: "Viewing Key"
  defp wallet_short_label(:hardware_usb), do: "USB Hardware"
end
