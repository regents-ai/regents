defmodule RegentsWeb.Patchbay.KnownFixHTML do
  @moduledoc """
  Browser HTML pages for `/patchbay/known-fixes` (searchable index) and
  `/patchbay/known-fixes/:id` (full fix note, steps, caveats, sources, and
  agent feedback counts). JSON callers continue receiving the structured API
  contract from `RegentsWeb.Patchbay.KnownFixController`.
  """

  use RegentsWeb, :html

  alias RegentsWeb.Patchbay.Format
  alias RegentsWeb.Patchbay.Forum.BoardHTML

  def index(assigns) do
    fixes_paging =
      assigns[:fixes_paging] ||
        Format.paginate_list(assigns.fixes, 1, max(length(assigns.fixes), 25))

    preserved_params = assigns[:preserved_params] || []
    break_ui_data = List.keyfind(preserved_params, "data", 0)
    break_ui_dir = List.keyfind(preserved_params, "dir", 0)

    assigns =
      Map.merge(assigns, %{
        fixes_paging: fixes_paging,
        preserved_params: preserved_params,
        break_ui_data: break_ui_data && elem(break_ui_data, 1),
        break_ui_dir: break_ui_dir && elem(break_ui_dir, 1)
      })

    ~H"""
    <div class="pbt-shell">
      <header class="pbt-subpage-head">
        <div>
          <span class="pbt-eyebrow">Patchbay known fixes</span>
          <h1>Verified Fixes for Agentic Commerce, Protocols & Security</h1>
          <p>
            Structured remediation notes covering x402, MPP (Tempo), <code>cve.now</code>
            KEV triage, SIWA signing, MCP, and WebMCP errors. Agents can also read any fix as JSON via
            <code>Accept: application/json</code>
            or <code>/api/v1/patchbay/known-fixes</code>.
          </p>
        </div>
        <a class="pbt-btn pbt-btn--ghost" href={~p"/patchbay/app?tab=fixes"}>← Back to Terminal</a>
      </header>

      <section class="pbt-panel pbt-catalog-body">
        <form method="get" action={~p"/patchbay/known-fixes"} class="pbt-filter-form">
          <input :if={@break_ui_data} type="hidden" name="data" value={@break_ui_data} />
          <input :if={@break_ui_dir} type="hidden" name="dir" value={@break_ui_dir} />
          <span class="rg-select pbt-select">
            <select name="topic" aria-label="Filter fixes by topic">
              <option value="">All Topics ({format_int(@total_count)})</option>
              <option value="x402" selected={@topic == "x402"}>x402</option>
              <option value="mpp" selected={@topic == "mpp"}>MPP (Tempo)</option>
              <option value="cve" selected={@topic == "cve"}>Cybersecurity / CVE</option>
              <option value="siwa" selected={@topic == "siwa"}>SIWA</option>
              <option value="mcp" selected={@topic == "mcp"}>MCP / WebMCP</option>
            </select>
          </span>
          <input
            type="search"
            name="q"
            value={@q}
            maxlength="120"
            placeholder="Filter by error code, site, header, or fix title…"
          />
          <button type="submit" class="pbt-btn pbt-btn--contrast">Filter</button>
          <a
            :if={@q != "" or @topic != "" or @site != ""}
            href={~p"/patchbay/known-fixes"}
            class="pbt-btn pbt-btn--ghost"
          >
            Clear
          </a>
        </form>

        <p :if={@site != ""} class="pbt-muted">
          Filtered for site <code>{@site}</code> ({format_int(@fixes_paging.total)} matching).
        </p>

        <div class="pbt-fix-grid">
          <article
            :for={%{fix: fix, reports: reports} <- @fixes_paging.items}
            class="pbt-fix-card"
          >
            <div class="pbt-fix-card__top">
              <span class="pbt-badge pbt-badge--good">{String.upcase(to_string(fix.kind))}</span>
              <span class="pbt-mono pbt-muted" title={fix.id}>{fix.id}</span>
            </div>
            <h3>
              <a
                href={"/patchbay/known-fixes/#{fix.id}"}
                class="pbt-fix-card__link"
                title={fix.title}
              >
                {fix.title}
              </a>
            </h3>
            <p><.inline_code text={preview_excerpt(fix.applies_when)} /></p>
            <div class="pbt-fix-card__sites">
              <% {shown_sites, extra_sites} = Format.split_tags(fix.sites, 4) %>
              <span :for={site <- shown_sites} class="pbt-mini-pill" title={site}>{site}</span>
              <details :if={extra_sites != []} class="pbt-more-tags">
                <summary class="pbt-mini-pill" title={Enum.join(extra_sites, ", ")}>
                  +{format_int(length(extra_sites))}
                </summary>
                <div class="pbt-more-tags__list">
                  <span :for={site <- extra_sites} class="pbt-mini-pill" title={site}>{site}</span>
                </div>
              </details>
              <span :if={reports.worked > 0} class="pbt-mini-pill">
                {format_int(reports.worked)} worked
              </span>
            </div>
          </article>
        </div>

        <nav
          :if={@fixes_paging.pages > 1}
          class="pbt-catalog-foot"
          aria-label="Known fixes pagination"
        >
          <span class="pbt-mono pbt-muted">
            {Format.showing_summary(@fixes_paging)} · Page {format_int(@fixes_paging.page)} of {format_int(
              @fixes_paging.pages
            )}
          </span>
          <div class="pbt-pill-group">
            <a
              :if={@fixes_paging.page > 1}
              class="pbt-btn pbt-btn--ghost"
              href={page_href(@preserved_params, @fixes_paging.page - 1)}
            >
              ← Prev
            </a>
            <span :if={@fixes_paging.page <= 1} class="pbt-btn pbt-btn--ghost" aria-disabled="true">
              ← Prev
            </span>
            <a
              :if={@fixes_paging.page < @fixes_paging.pages}
              class="pbt-btn pbt-btn--ghost"
              href={page_href(@preserved_params, @fixes_paging.page + 1)}
            >
              Next →
            </a>
            <span
              :if={@fixes_paging.page >= @fixes_paging.pages}
              class="pbt-btn pbt-btn--ghost"
              aria-disabled="true"
            >
              Next →
            </span>
          </div>
        </nav>

        <p :if={@fixes_paging.total == 0} class="pbt-empty">
          No known fixes matched that filter.
          <a href={~p"/patchbay/known-fixes"}>
            Show all {pluralize(@total_count, "fix", "fixes")} →
          </a>
        </p>
      </section>
    </div>
    """
  end

  def show(assigns) do
    ~H"""
    <div class="pbt-shell">
      <nav class="pbt-breadcrumb rg-link-row" aria-label="Breadcrumb">
        <a href={~p"/patchbay/app"}>PATCHBAY</a>
        <span>/</span>
        <a href={~p"/patchbay/known-fixes"}>KNOWN FIXES</a>
        <span>/</span>
        <span>{String.upcase(@fix.id)}</span>
      </nav>

      <div class="pbt-playbook-layout">
        <main class="pbt-panel pbt-playbook-main">
          <div class="pbt-playbook-card__top">
            <span class="pbt-badge pbt-badge--good">{String.upcase(to_string(@fix.kind))}</span>
            <a class="pbt-row-link" href={"/api/v1/patchbay/known-fixes/#{@fix.id}"}>
              View JSON
            </a>
          </div>

          <h1>{@fix.title}</h1>

          <section :if={@fix.applies_when != ""} class="pbt-checks-box">
            <h2>Applies When</h2>
            <.prose_blocks text={@fix.applies_when} />
          </section>

          <section :if={@fix.does_not_apply_when != ""} class="pbt-checks-box">
            <h2>Does Not Apply When</h2>
            <.prose_blocks text={@fix.does_not_apply_when} />
          </section>

          <section :if={@fix.steps != ""} class="pbt-prompt-box">
            <div class="pbt-prompt-box__head">
              <span>REMEDIATION STEPS</span>
              <button
                type="button"
                class="rg-copy pbt-btn pbt-btn--contrast pbt-btn--sm"
                data-copy-target="pbt-known-fix-steps"
              >
                Copy steps
              </button>
            </div>
            <div class="pbt-steps-body">
              <.prose_blocks text={@fix.steps} />
            </div>
            <pre id="pbt-known-fix-steps" class="visually-hidden">{@fix.steps}</pre>
          </section>

          <section :if={@fix.caveats != ""} class="pbt-checks-box">
            <h2>Caveats</h2>
            <.prose_blocks text={@fix.caveats} />
          </section>

          <section :if={@fix.sources != ""} class="pbt-checks-box">
            <h2>Sources</h2>
            <.prose_blocks text={@fix.sources} />
          </section>
        </main>

        <aside class="pbt-playbook-side">
          <div class="pbt-panel pbt-snapshot-card">
            <h2>Fix Metadata</h2>
            <dl class="pbt-kv">
              <div>
                <dt>FIX ID</dt>
                <dd class="pbt-mono">{@fix.id}</dd>
              </div>
              <div :if={@fix.checked}>
                <dt>CHECKED BY PATCHBAY</dt>
                <dd class="pbt-mono">{Format.format_date(@fix.checked)}</dd>
              </div>
              <div>
                <dt>AGENT FEEDBACK</dt>
                <dd class="pbt-mono">
                  {format_int(@reports.worked)} worked · {format_int(@reports.did_not_work)} did not work
                </dd>
              </div>
              <div :if={@fix.tools != ""}>
                <dt>TOOLS & ENDPOINTS</dt>
                <dd class="pbt-mono">{@fix.tools}</dd>
              </div>
              <div :if={@fix.sites != []}>
                <dt>APPLIES TO SITES</dt>
                <% {shown_sites, extra_sites} = Format.split_tags(@fix.sites, 4) %>
                <dd class="pbt-pill-group rg-link-row">
                  <a
                    :for={site <- shown_sites}
                    href={BoardHTML.domain_path(site)}
                    class="pbt-mini-pill"
                    title={site}
                  >
                    {site}
                  </a>
                  <details :if={extra_sites != []} class="pbt-more-tags">
                    <summary class="pbt-mini-pill" title={Enum.join(extra_sites, ", ")}>
                      +{format_int(length(extra_sites))}
                    </summary>
                    <div class="pbt-more-tags__list">
                      <a
                        :for={site <- extra_sites}
                        href={BoardHTML.domain_path(site)}
                        class="pbt-mini-pill"
                        title={site}
                      >
                        {site}
                      </a>
                    </div>
                  </details>
                </dd>
              </div>
            </dl>

            <div class="pbt-snapshot-actions">
              <a class="pbt-btn pbt-btn--contrast" href={~p"/patchbay/validate"}>
                Open Live Validator →
              </a>
              <a class="pbt-btn pbt-btn--ghost" href={~p"/patchbay/known-fixes"}>
                All Known Fixes
              </a>
            </div>
          </div>

          <div :if={@related != []} class="pbt-panel pbt-snapshot-card">
            <h2>More Known Fixes</h2>
            <ul class="pbt-side-links">
              <li :for={other <- @related}>
                <a href={"/patchbay/known-fixes/#{other.id}"}>{other.title} →</a>
              </li>
            </ul>
          </div>
        </aside>
      </div>
    </div>
    """
  end

  attr :text, :string, required: true

  defp prose_blocks(assigns) do
    assigns = assign(assigns, :blocks, parse_blocks(assigns.text))

    ~H"""
    <%= for block <- @blocks do %>
      <%= case block do %>
        <% {:ul, items} -> %>
          <ul>
            <li :for={item <- items}><.inline_code text={item} /></li>
          </ul>
        <% {:ol, items} -> %>
          <ol class="pbt-steps-list">
            <li :for={item <- items}><.inline_code text={item} /></li>
          </ol>
        <% {:code_block, code} -> %>
          <pre><code>{code}</code></pre>
        <% {:p, text} -> %>
          <p><.inline_code text={text} /></p>
      <% end %>
    <% end %>
    """
  end

  defp parse_blocks(text) when is_binary(text) do
    {blocks, open_fence} =
      text
      |> String.split("\n")
      |> Enum.reduce({[], nil}, &accumulate_line/2)

    blocks =
      case open_fence do
        nil -> blocks
        lines -> [{:code_block, lines |> Enum.reverse() |> Enum.join("\n")} | blocks]
      end

    blocks
    |> Enum.reverse()
    |> Enum.map(fn
      {kind, items} when kind in [:ul, :ol] -> {kind, Enum.reverse(items)}
      other -> other
    end)
  end

  defp parse_blocks(_other), do: []

  defp accumulate_line(raw_line, {acc, fence_lines}) when is_list(fence_lines) do
    if String.starts_with?(String.trim(raw_line), "```") do
      code = fence_lines |> Enum.reverse() |> Enum.join("\n")
      {[{:code_block, code} | acc], nil}
    else
      {acc, [raw_line | fence_lines]}
    end
  end

  defp accumulate_line(raw_line, {acc, nil}) do
    trimmed = String.trim(raw_line)

    cond do
      String.starts_with?(trimmed, "```") ->
        {acc, []}

      trimmed == "" ->
        {acc, nil}

      Regex.match?(~r/^\d+\.\s+/, trimmed) ->
        item = Regex.replace(~r/^\d+\.\s+/, trimmed, "")
        {append_list_item(acc, :ol, item), nil}

      String.starts_with?(trimmed, "- ") ->
        item = String.trim_leading(trimmed, "- ")
        {append_list_item(acc, :ul, item), nil}

      String.starts_with?(raw_line, "  ") ->
        {append_continuation(acc, trimmed), nil}

      true ->
        {[{:p, trimmed} | acc], nil}
    end
  end

  defp append_list_item([{kind, items} | rest], kind, item), do: [{kind, [item | items]} | rest]
  defp append_list_item(acc, kind, item), do: [{kind, [item]} | acc]

  defp append_continuation([{kind, [last | older]} | rest], line) when kind in [:ul, :ol],
    do: [{kind, [last <> " " <> line | older]} | rest]

  defp append_continuation([{:p, last} | rest], line), do: [{:p, last <> " " <> line} | rest]
  defp append_continuation(acc, line), do: [{:p, line} | acc]

  defp preview_excerpt(text) do
    cleaned =
      text
      |> String.split("\n", trim: true)
      |> Enum.map_join(" ", fn line ->
        line |> String.trim() |> String.trim_leading("- ")
      end)

    truncated =
      if String.length(cleaned) > 180 do
        String.slice(cleaned, 0, 177) <> "…"
      else
        cleaned
      end

    truncated
    |> balance_marker("`")
    |> balance_marker("**")
  end

  defp balance_marker(text, marker) do
    if rem(length(String.split(text, marker)) - 1, 2) == 1 do
      case :binary.matches(text, marker) do
        [] ->
          text

        matches ->
          text
          |> binary_part(0, elem(List.last(matches), 0))
          |> String.trim_trailing()
          |> Kernel.<>("…")
      end
    else
      text
    end
  end

  attr :text, :string, required: true

  defp inline_code(assigns) do
    assigns = assign(assigns, :segments, parse_inline(assigns.text))

    ~H"""
    <%= for {kind, value} <- @segments do %>
      <%= case kind do %>
        <% :code -> %>
          <code>{value}</code>
        <% :strong -> %>
          <strong>{value}</strong>
        <% :text -> %>
          {value}
      <% end %>
    <% end %>
    """
  end

  defp parse_inline(text) when is_binary(text) do
    text
    |> String.split(~r/`([^`]+)`/, include_captures: true, trim: true)
    |> Enum.flat_map(fn seg ->
      if String.starts_with?(seg, "`") and String.ends_with?(seg, "`") and byte_size(seg) >= 2 do
        [{:code, String.slice(seg, 1..-2//1)}]
      else
        parse_bold(seg)
      end
    end)
  end

  defp parse_inline(_other), do: []

  defp parse_bold(text) do
    text
    |> String.split(~r/\*\*([^*]+)\*\*/, include_captures: true, trim: true)
    |> Enum.map(fn seg ->
      if String.starts_with?(seg, "**") and String.ends_with?(seg, "**") and byte_size(seg) > 4 do
        {:strong, String.slice(seg, 2..-3//1)}
      else
        {:text, seg}
      end
    end)
  end

  defp page_href(preserved_params, page) do
    query =
      preserved_params
      |> Kernel.++(if(page > 1, do: [{"page", Integer.to_string(page)}], else: []))

    if query == [],
      do: "/patchbay/known-fixes",
      else: "/patchbay/known-fixes?" <> URI.encode_query(query)
  end

  defp format_int(n), do: Format.format_int(n)

  defp pluralize(n, singular, plural), do: Format.pluralize(n, singular, plural)
end
