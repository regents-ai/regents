defmodule RegentsWeb.Techtree.ProceduresLive do
  @moduledoc """
  Experimental Procedures Paper viewer at `/techtree/procedures`.

  Publishes the 9-page Techtree + Uplift Factory technical whitepaper (v4.1:
  Coupled Skill + Environment Uplift, decoupled GEPA Pareto & Microsoft SkillOpt
  search, zero-case Skill2Env synthesis from Initial to Final Env, Campaign 13
  controlled 120-case & 10-Skill skills.sh arenas, exploratory self-meta-test of
  the `techtree-uplift-1m-blueprint` Skill, metered clean-room reconstruction +
  dual blind audit, Appendix A reproduction guide, reconciled Campaigns 1–12,
  official M5 Max Yukon `mlx.fast`, and Vercel Racing League) with an inline PDF viewer, direct PDF download, one-click Copy as
  Markdown, one-click Copy as LaTeX, and readable Markdown / raw LaTeX tabs.
  """

  use RegentsWeb, :live_view

  import Phoenix.HTML, only: [raw: 1]
  import RegentsWeb.Techtree.Components.Marketing, only: [opening: 1]

  alias RegentsWeb.Techtree.{Layouts, ProceduresPaper}

  @views ~w(pdf markdown latex)

  @tabs [
    %{id: "pdf", label: "PDF Viewer (9 pages)"},
    %{id: "markdown", label: "Read as Markdown"},
    %{id: "latex", label: "LaTeX Source"}
  ]

  @impl true
  def mount(_params, _session, socket) do
    meta = ProceduresPaper.metadata()

    {:ok,
     assign(socket,
       page_title: "Experimental Procedures Paper · Techtree",
       meta: meta,
       view: "pdf",
       tabs: @tabs,
       latex: ProceduresPaper.latex(),
       rendered_html: ProceduresPaper.rendered_html()
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    view =
      case params["view"] do
        v when v in @views -> v
        _other -> "pdf"
      end

    {:noreply, assign(socket, :view, view)}
  end

  @impl true
  def handle_event("select_view", %{"view" => view}, socket) when view in @views do
    path =
      case view do
        "pdf" -> "/techtree/procedures"
        other -> "/techtree/procedures?view=#{other}"
      end

    {:noreply, push_patch(socket, to: path)}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @doc "Full Markdown representation served when `/techtree/procedures` is fetched with `Accept: text/markdown`."
  @spec markdown() :: String.t()
  def markdown, do: ProceduresPaper.markdown()

  # rendered_html/0 is compiled exclusively from committed priv/techtree/procedures/techtree_uplift_whitepaper.md.
  # sobelow_skip ["XSS.Raw"]
  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.page wide flush>
      <.opening
        id="procedures-opening"
        eyebrow="Technical Whitepaper · 9 Pages · Revision v4.1 · December 2026"
        title="Experimental Procedures Paper"
        line={@meta.subtitle}
        more="Centered on Coupled Skill + Environment Uplift (GEPA Pareto + Microsoft SkillOpt + zero-case Skill2Env), Campaign 13 arenas, the executable techtree-uplift-1m-blueprint Skill (exploratory self-meta-test 0/6 -> 3/6 -> 6/6 strict, p=0.25 vs orig; metered clean-room build 527k uncached / 1.00M w/ dual blind review, 9.55M cache-inclusive), Appendix A guide, Campaigns 1–12, Yukon mlx.fast, and VRC."
        shape={1}
        icon="file-text"
        book_call={false}
      >
        <:actions>
          <a
            id="procedures-download-pdf"
            class="rg-button rg-button--primary"
            href="/techtree/procedures.pdf?download=1"
            download={@meta.pdf_filename}
          >
            Download PDF
          </a>
          <a
            id="procedures-open-pdf"
            class="rg-button rg-button--secondary"
            href="/techtree/procedures.pdf"
            target="_blank"
            rel="noopener"
          >
            View PDF<span class="visually-hidden">, opens in a new tab</span>
          </a>
          <Regent.Primitives.copy_button
            id="procedures-copy-markdown"
            variant="secondary"
            url="/techtree/procedures.md"
          >
            Copy as Markdown
          </Regent.Primitives.copy_button>
          <Regent.Primitives.copy_button
            id="procedures-copy-latex"
            variant="secondary"
            url="/techtree/procedures.tex"
          >
            Copy as LaTeX
          </Regent.Primitives.copy_button>
        </:actions>
      </.opening>

      <section
        id="procedures-document"
        class="mk-section proc-section"
        aria-labelledby="procedures-doc-heading"
      >
        <h2 id="procedures-doc-heading" class="visually-hidden">Paper viewer and source formats</h2>

        <dl class="proc-meta" aria-label="Paper metadata and artifacts">
          <div class="proc-meta__item">
            <dt>Format &amp; Length</dt>
            <dd>{@meta.pages} pages · {@meta.pdf_kb} KB PDF</dd>
          </div>
          <div class="proc-meta__item">
            <dt>Empirical Coverage</dt>
            <dd>Skill + Env (C13 + Meta) · C1–C12 · Yukon <code>mlx.fast</code> · VRC · Appendix A</dd>
          </div>
          <div class="proc-meta__item">
            <dt>PDF SHA-256</dt>
            <dd>
              <code class="proc-meta__digest" title={@meta.pdf_sha256}>{@meta.pdf_sha256_short}</code>
            </dd>
          </div>
          <div class="proc-meta__item">
            <dt>Direct Downloads</dt>
            <dd class="proc-meta__links">
              <a href="/techtree/procedures.pdf?download=1" download={@meta.pdf_filename}>.pdf</a>
              <span aria-hidden="true">·</span>
              <a href="/techtree/procedures.md?download=1" download={@meta.md_filename}>.md</a>
              <span aria-hidden="true">·</span>
              <a href="/techtree/procedures.tex?download=1" download={@meta.tex_filename}>.tex</a>
            </dd>
          </div>
        </dl>

        <div class="proc-bar">
          <div class="proc-tabs" role="tablist" aria-label="Paper reading format">
            <button
              :for={tab <- @tabs}
              id={"procedures-tab-#{tab.id}"}
              type="button"
              role="tab"
              class={["proc-tab", @view == tab.id && "proc-tab--active"]}
              aria-selected={to_string(@view == tab.id)}
              aria-controls={"procedures-panel-#{tab.id}"}
              phx-click="select_view"
              phx-value-view={tab.id}
            >
              {tab.label}
            </button>
          </div>

          <div class="proc-bar__actions">
            <a
              :if={@view == "pdf"}
              class="proc-link"
              href="/techtree/procedures.pdf"
              target="_blank"
              rel="noopener"
            >
              Open full-screen PDF <span aria-hidden="true">↗</span>
            </a>
            <a
              :if={@view == "markdown"}
              class="proc-link"
              href="/techtree/procedures.md?download=1"
              download={@meta.md_filename}
            >
              Download .md
            </a>
            <a
              :if={@view == "latex"}
              class="proc-link"
              href="/techtree/procedures.tex?download=1"
              download={@meta.tex_filename}
            >
              Download .tex ({@meta.latex_lines} lines)
            </a>
          </div>
        </div>

        <div
          :if={@view == "pdf"}
          id="procedures-panel-pdf"
          role="tabpanel"
          aria-labelledby="procedures-tab-pdf"
          class="proc-viewer"
        >
          <iframe
            id="procedures-pdf-frame"
            src="/techtree/procedures.pdf#view=FitH"
            title="Techtree + Uplift Factory Experimental Procedures Paper (PDF)"
            class="proc-pdf__frame"
          ></iframe>
          <p class="proc-pdf__fallback">
            Viewing the {@meta.pages}-page PDF inline. If your browser does not render embedded PDFs, <a
              href="/techtree/procedures.pdf"
              target="_blank"
              rel="noopener"
            >open the PDF directly</a>, <a
              href="/techtree/procedures.pdf?download=1"
              download={@meta.pdf_filename}
            >download it</a>,
            or switch to the
            <button
              type="button"
              class="proc-inline-switch"
              phx-click="select_view"
              phx-value-view="markdown"
            >
              Markdown
            </button>
            or
            <button
              type="button"
              class="proc-inline-switch"
              phx-click="select_view"
              phx-value-view="latex"
            >
              LaTeX
            </button>
            view above.
          </p>
        </div>

        <div
          :if={@view == "markdown"}
          id="procedures-panel-markdown"
          role="tabpanel"
          aria-labelledby="procedures-tab-markdown"
          class="proc-panel"
        >
          <div class="proc-panel__head">
            <p class="proc-panel__meta">
              Complete Markdown edition ({@meta.markdown_lines} lines) · also available via
              <code>Accept: text/markdown</code>
              at <code>/techtree/procedures</code>
            </p>
            <div class="proc-panel__controls">
              <Regent.Primitives.copy_button
                id="procedures-panel-copy-md"
                variant="secondary"
                url="/techtree/procedures.md"
              >
                Copy as Markdown
              </Regent.Primitives.copy_button>
            </div>
          </div>
          <article id="procedures-markdown-article" class="public-document rg-blog__prose proc-prose">
            {raw(@rendered_html)}
          </article>
        </div>

        <div
          :if={@view == "latex"}
          id="procedures-panel-latex"
          role="tabpanel"
          aria-labelledby="procedures-tab-latex"
          class="proc-panel"
        >
          <div class="proc-panel__head">
            <p class="proc-panel__meta">
              Canonical LaTeX source ({@meta.latex_lines} lines) · compiles cleanly with
              <code>pdflatex</code>
              to {@meta.pages} pages (0 warnings, 0 overfull boxes)
            </p>
            <div class="proc-panel__controls">
              <Regent.Primitives.copy_button
                id="procedures-panel-copy-tex"
                variant="secondary"
                url="/techtree/procedures.tex"
              >
                Copy as LaTeX
              </Regent.Primitives.copy_button>
            </div>
          </div>
          <pre id="procedures-latex-source" class="proc-code"><code>{@latex}</code></pre>
        </div>

        <nav class="proc-next" aria-label="Related Techtree pages">
          <a class="proc-next__link" href="/techtree/results">
            Published Results <span aria-hidden="true">→</span>
          </a>
          <a class="proc-next__link" href="/techtree/app">
            Techtree App <span aria-hidden="true">→</span>
          </a>
          <a class="proc-next__link" href="/techtree">
            Techtree Overview <span aria-hidden="true">→</span>
          </a>
          <a class="proc-next__link" href="/techtree/formal">
            Formal Registry <span aria-hidden="true">→</span>
          </a>
        </nav>
      </section>
    </Layouts.page>
    """
  end
end
