defmodule RegentsWeb.Techtree.ProceduresLive do
  @moduledoc """
  Experimental Procedures Paper viewer at `/techtree/procedures`.

  Shows the paper as a PDF, rendered Markdown, or LaTeX source.
  The URL selects the reading format and defaults to PDF.
  """

  use RegentsWeb, :live_view

  import RegentsWeb.Techtree.Components.Marketing, only: [opening: 1]

  alias RegentsWeb.Techtree.{Format, Layouts, ProceduresPaper}

  @views ~w(pdf markdown latex)

  @tabs [
    %{id: "pdf", label: "PDF Viewer"},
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
       rendered_html: ProceduresPaper.rendered_html_safe()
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
    {:noreply, push_patch(socket, to: view_path(view))}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  defp view_path("pdf"), do: "/techtree/procedures"
  defp view_path(view), do: "/techtree/procedures?view=#{view}"

  @doc "Full Markdown representation served when `/techtree/procedures` is fetched with `Accept: text/markdown`."
  @spec markdown() :: String.t()
  def markdown, do: ProceduresPaper.markdown()

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.page wide flush>
      <.opening
        id="procedures-opening"
        eyebrow={"Technical whitepaper · #{Format.plural(@meta.pages, "page", "pages")} · Revision v5.0 · December 2026"}
        title="Experimental Procedures Paper"
        line={@meta.subtitle}
        more="The 48 exported files contained 33 byte-distinct texts. Strict passes rose from 45 to 55 on Frontier, 38 to 39 on Cloak and 28 to 31 on Mobile. Grouping tasks by Skill left the evidence for improvement inconclusive on all three tiers."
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

        <dl class="proc-meta" dir="ltr" aria-label="Paper metadata and artifacts">
          <div class="proc-meta__item">
            <dt>Format &amp; Length</dt>
            <dd>{Format.plural(@meta.pages, "page", "pages")} · {Format.int(@meta.pdf_kb)} KB PDF</dd>
          </div>
          <div class="proc-meta__item">
            <dt>Campaign 14</dt>
            <dd>76 tasks × 3 tiers · 228 task-tier pairs</dd>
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
            <.link
              :for={tab <- @tabs}
              id={"procedures-tab-#{tab.id}"}
              patch={view_path(tab.id)}
              role="tab"
              class={["rg-button rg-button--quiet proc-tab", @view == tab.id && "proc-tab--active"]}
              aria-selected={to_string(@view == tab.id)}
              aria-controls={"procedures-panel-#{tab.id}"}
              phx-key=" "
              phx-keydown={JS.patch(view_path(tab.id))}
            >
              {tab.label}{if tab.id == "pdf", do: " (#{Format.plural(@meta.pages, "page", "pages")})"}
            </.link>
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
              Download .tex ({Format.plural(@meta.latex_lines, "line", "lines")})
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
            The PDF has {Format.plural(@meta.pages, "page", "pages")}. If your browser does not render embedded PDFs, <a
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
              Complete Markdown edition ({Format.plural(@meta.markdown_lines, "line", "lines")}) · also available via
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
          <article
            id="procedures-markdown-article"
            class="prose proc-prose"
            dir="ltr"
          >
            {@rendered_html}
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
              Canonical LaTeX source ({Format.plural(@meta.latex_lines, "line", "lines")}) · compiles cleanly with
              <code>pdflatex</code>
              to {Format.plural(@meta.pages, "page", "pages")} (0 warnings, 0 overfull boxes)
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
