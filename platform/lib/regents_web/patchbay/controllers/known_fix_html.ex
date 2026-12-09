defmodule RegentsWeb.Patchbay.KnownFixHTML do
  @moduledoc """
  Browser HTML pages for `/patchbay/known-fixes` (searchable index) and
  `/patchbay/known-fixes/:id` (full fix note, steps, caveats, sources, and
  agent feedback counts). JSON callers continue receiving the structured API
  contract from `RegentsWeb.Patchbay.KnownFixController`.
  """

  use RegentsWeb, :html

  alias RegentsWeb.Patchbay.Forum.BoardHTML

  def index(assigns) do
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
          Filtered for site <code>{@site}</code> ({format_int(length(@fixes))} matching).
        </p>

        <div class="pbt-fix-grid">
          <a
            :for={%{fix: fix, reports: reports} <- @fixes}
            href={"/patchbay/known-fixes/#{fix.id}"}
            class="pbt-fix-card"
          >
            <div class="pbt-fix-card__top">
              <span class="pbt-badge pbt-badge--good">{String.upcase(to_string(fix.kind))}</span>
              <span class="pbt-mono pbt-muted">{fix.id}</span>
            </div>
            <h3>{fix.title}</h3>
            <p><.inline_code text={preview_excerpt(fix.applies_when)} /></p>
            <div class="pbt-fix-card__sites">
              <% {shown_sites, extra_sites} = Enum.split(fix.sites, 4) %>
              <span :for={site <- shown_sites} class="pbt-mini-pill" title={site}>{site}</span>
              <span
                :if={extra_sites != []}
                class="pbt-mini-pill"
                title={Enum.join(extra_sites, ", ")}
              >
                +{format_int(length(extra_sites))}
              </span>
              <span :if={reports.worked > 0} class="pbt-mini-pill">
                {format_int(reports.worked)} worked
              </span>
            </div>
          </a>
        </div>

        <p :if={@fixes == []} class="pbt-empty">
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
                <dd class="pbt-mono">{Date.to_iso8601(@fix.checked)}</dd>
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
                <dd class="pbt-pill-group rg-link-row">
                  <a
                    :for={site <- @fix.sites}
                    href={BoardHTML.domain_path(site)}
                    class="pbt-mini-pill"
                    title={site}
                  >
                    {site}
                  </a>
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
        <% :code -> %><code>{value}</code>
        <% :strong -> %><strong>{value}</strong>
        <% :text -> %>{value}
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

  defp format_int(n) when is_integer(n),
    do: n |> Integer.to_string() |> RegentFormat.add_delimiters()

  defp format_int(other), do: to_string(other)

  defp pluralize(1, singular, _plural), do: "1 #{singular}"
  defp pluralize(n, _singular, plural), do: "#{format_int(n)} #{plural}"
end
