defmodule RegentsWeb.Patchbay.PlaybookHTML do
  @moduledoc "HTML templates for Patchbay Agent Support Playbooks."

  use RegentsWeb, :html

  alias RegentsWeb.Patchbay.Format

  def index(assigns) do
    playbooks_paging =
      assigns[:playbooks_paging] ||
        Format.paginate_list(assigns.playbooks, 1, max(length(assigns.playbooks), 25))

    preserved_params = assigns[:preserved_params] || []

    assigns =
      Map.merge(assigns, %{
        playbooks_paging: playbooks_paging,
        preserved_params: preserved_params
      })

    ~H"""
    <div class="pbt-shell">
      <header class="pbt-subpage-head">
        <div>
          <span class="pbt-eyebrow">Agent support playbooks</span>
          <h1>Composable Prompts for Commerce & Security</h1>
          <p>
            Copyable multi-step agent prompts and verification checklists covering x402, MPP (Tempo), Agentic Commerce, and live
            <code>cve.now</code>
            critical CVE triage.
          </p>
        </div>
        <a class="pbt-btn pbt-btn--ghost" href={~p"/patchbay/app"}>← Back to Terminal</a>
      </header>

      <div :if={@playbooks_paging.total > 0} class="pbt-playbook-grid">
        <article :for={pb <- @playbooks_paging.items} class="pbt-playbook-card">
          <div class="pbt-playbook-card__top">
            <span class="pbt-badge pbt-badge--cobalt">{String.upcase(pb.pillar)}</span>
            <span class="pbt-playbook-card__cost" title={pb.estimated_cost}>
              {pb.estimated_cost}
            </span>
          </div>
          <h2>
            <a
              href={"/patchbay/playbooks/#{pb.slug}"}
              class="pbt-playbook-card__link"
              title={pb.title}
            >
              {pb.title}
            </a>
          </h2>
          <p>{pb.summary}</p>
          <div :if={(pb.protocols || []) != []} class="pbt-playbook-card__pills">
            <% {shown_protos, extra_protos} = Format.split_tags(pb.protocols, 4) %>
            <span :for={proto <- shown_protos} class="pbt-mini-pill" title={proto}>{proto}</span>
            <details :if={extra_protos != []} class="pbt-more-tags">
              <summary class="pbt-mini-pill" title={Enum.join(extra_protos, ", ")}>
                +{Format.format_int(length(extra_protos))}
              </summary>
              <div class="pbt-more-tags__list">
                <span :for={proto <- extra_protos} class="pbt-mini-pill" title={proto}>{proto}</span>
              </div>
            </details>
          </div>
          <a href={"/patchbay/playbooks/#{pb.slug}"} class="pbt-playbook-card__foot">
            Open playbook →
          </a>
        </article>
      </div>
      <nav
        :if={@playbooks_paging.pages > 1}
        class="pbt-catalog-foot"
        aria-label="Playbooks pagination"
      >
        <span class="pbt-mono pbt-muted">
          {Format.showing_summary(@playbooks_paging)} · Page {Format.format_int(
            @playbooks_paging.page
          )} of {Format.format_int(@playbooks_paging.pages)}
        </span>
        <div class="pbt-pill-group">
          <a
            :if={@playbooks_paging.page > 1}
            class="pbt-btn pbt-btn--ghost"
            href={page_href(@preserved_params, @playbooks_paging.page - 1)}
          >
            ← Prev
          </a>
          <span
            :if={@playbooks_paging.page <= 1}
            class="pbt-btn pbt-btn--ghost"
            aria-disabled="true"
          >
            ← Prev
          </span>
          <a
            :if={@playbooks_paging.page < @playbooks_paging.pages}
            class="pbt-btn pbt-btn--ghost"
            href={page_href(@preserved_params, @playbooks_paging.page + 1)}
          >
            Next →
          </a>
          <span
            :if={@playbooks_paging.page >= @playbooks_paging.pages}
            class="pbt-btn pbt-btn--ghost"
            aria-disabled="true"
          >
            Next →
          </span>
        </div>
      </nav>
      <p :if={@playbooks_paging.total == 0} class="pbt-empty">No playbooks available yet.</p>
    </div>
    """
  end

  def show(assigns) do
    ~H"""
    <div class="pbt-shell">
      <nav class="pbt-breadcrumb rg-link-row" aria-label="Breadcrumb">
        <a href={~p"/patchbay/app"}>PATCHBAY</a>
        <span>/</span>
        <a href={~p"/patchbay/playbooks"}>PLAYBOOKS</a>
        <span>/</span>
        <span>{String.upcase(@playbook.slug)}</span>
      </nav>

      <div class="pbt-playbook-layout">
        <main class="pbt-panel pbt-playbook-main">
          <div class="pbt-playbook-card__top">
            <span class="pbt-badge pbt-badge--cobalt">{String.upcase(@playbook.pillar)}</span>
            <a class="pbt-row-link" href={"/patchbay/playbooks/#{@playbook.slug}.md"}>
              View Markdown (.md)
            </a>
          </div>
          <h1>{@playbook.title}</h1>
          <p class="pbt-playbook-lead">{@playbook.summary}</p>
          <p :if={@playbook.objective != ""}>
            <.inline_code text={@playbook.objective} />
          </p>

          <section
            :if={is_binary(@playbook.prompt) and String.trim(@playbook.prompt) != ""}
            class="pbt-prompt-box"
          >
            <div class="pbt-prompt-box__head">
              <div class="pbt-prompt-box__title">
                <span>AGENT PROMPT</span>
                <span class="pbt-mono pbt-muted">
                  Paste directly into Claude Code, Codex, Hermes, or Cursor
                </span>
              </div>
              <button
                type="button"
                class="rg-copy pbt-btn pbt-btn--contrast pbt-btn--sm"
                data-copy-target="pbt-playbook-prompt"
              >
                Copy prompt
              </button>
            </div>
            <pre id="pbt-playbook-prompt"><code>{@playbook.prompt}</code></pre>
          </section>

          <section :if={@playbook.checks != []} class="pbt-checks-box">
            <h2>Included Patchbay Tools & Checks</h2>
            <ul>
              <li :for={line <- @playbook.checks}>
                <.inline_code text={line} />
              </li>
            </ul>
          </section>

          <section
            :for={sec <- Map.get(@playbook, :extra_sections, [])}
            class="pbt-checks-box"
          >
            <h2>{sec.heading}</h2>
            <%= for block <- sec.blocks do %>
              <.paragraph_or_code :if={block.kind == "paragraph"} text={block.text} />
              <pre :if={block.kind == "code"}><code>{block.text}</code></pre>
              <ul :if={block.kind == "list"}>
                <li :for={item <- block.items}>
                  <.inline_code text={item} />
                </li>
              </ul>
            <% end %>
          </section>
        </main>

        <aside class="pbt-playbook-side">
          <div class="pbt-panel pbt-snapshot-card">
            <h2>Snapshot</h2>
            <dl class="pbt-kv">
              <div>
                <dt>ESTIMATED COST</dt>
                <dd class="pbt-mono" title={@playbook.estimated_cost}>{@playbook.estimated_cost}</dd>
              </div>
              <div>
                <dt>PILLAR</dt>
                <dd class="pbt-mono">{String.upcase(@playbook.pillar)}</dd>
              </div>
              <div :if={(@playbook.protocols || []) != []}>
                <dt>PROTOCOLS</dt>
                <% {shown_protos, extra_protos} = Format.split_tags(@playbook.protocols, 4) %>
                <dd class="pbt-pill-group">
                  <span :for={p <- shown_protos} class="pbt-mini-pill" title={p}>{p}</span>
                  <details :if={extra_protos != []} class="pbt-more-tags">
                    <summary class="pbt-mini-pill" title={Enum.join(extra_protos, ", ")}>
                      +{Format.format_int(length(extra_protos))}
                    </summary>
                    <div class="pbt-more-tags__list">
                      <span :for={p <- extra_protos} class="pbt-mini-pill" title={p}>{p}</span>
                    </div>
                  </details>
                </dd>
              </div>
              <div :if={(@playbook.services || []) != []}>
                <dt>SERVICES IN PLAYBOOK</dt>
                <% {shown_services, extra_services} = Format.split_tags(@playbook.services, 4) %>
                <dd class="pbt-pill-group">
                  <span :for={s <- shown_services} class="pbt-mini-pill" title={s}>{s}</span>
                  <details :if={extra_services != []} class="pbt-more-tags">
                    <summary class="pbt-mini-pill" title={Enum.join(extra_services, ", ")}>
                      +{Format.format_int(length(extra_services))}
                    </summary>
                    <div class="pbt-more-tags__list">
                      <span :for={s <- extra_services} class="pbt-mini-pill" title={s}>{s}</span>
                    </div>
                  </details>
                </dd>
              </div>
            </dl>
            <div class="pbt-snapshot-actions">
              <a
                class="pbt-btn pbt-btn--contrast"
                href={
                  if @playbook.slug in [
                       "ecc-pqc-migration-audit",
                       "techtree-formal-crypto-verification"
                     ],
                     do: ~p"/patchbay/validate?tab=crypto",
                     else: ~p"/patchbay/validate"
                }
              >
                Open Live Validator →
              </a>
              <a class="pbt-btn pbt-btn--ghost" href={~p"/patchbay/app"}>
                Return to Terminal
              </a>
            </div>
          </div>

          <div :if={@others != []} class="pbt-panel pbt-snapshot-card">
            <h2>Other Playbooks</h2>
            <ul class="pbt-side-links">
              <li :for={pb <- @others}>
                <a href={"/patchbay/playbooks/#{pb.slug}"}>{pb.title} →</a>
              </li>
            </ul>
          </div>
        </aside>
      </div>
    </div>
    """
  end

  attr :text, :string, required: true

  defp paragraph_or_code(assigns) do
    assigns = assign(assigns, :blocks, split_fenced_blocks(assigns.text))

    ~H"""
    <%= for {kind, value} <- @blocks do %>
      <pre :if={kind == :code_block}><code>{value}</code></pre>
      <p :if={kind == :p}><.inline_code text={value} /></p>
    <% end %>
    """
  end

  defp split_fenced_blocks(text) when is_binary(text) do
    {blocks, open_fence} =
      text
      |> String.split("\n")
      |> Enum.reduce({[], nil}, &accumulate_fenced_line/2)

    blocks
    |> close_trailing_fence(open_fence)
    |> Enum.reverse()
  end

  defp split_fenced_blocks(_other), do: []

  defp accumulate_fenced_line(raw_line, {acc, fence}) do
    trimmed = String.trim(raw_line)

    cond do
      is_list(fence) and String.starts_with?(trimmed, "```") ->
        {[{:code_block, fence |> Enum.reverse() |> Enum.join("\n")} | acc], nil}

      is_list(fence) ->
        {acc, [raw_line | fence]}

      String.starts_with?(trimmed, "```") ->
        {acc, []}

      trimmed == "" ->
        {acc, nil}

      true ->
        {append_paragraph_line(acc, trimmed), nil}
    end
  end

  defp append_paragraph_line([{:p, prev} | rest], trimmed),
    do: [{:p, prev <> " " <> trimmed} | rest]

  defp append_paragraph_line(acc, trimmed), do: [{:p, trimmed} | acc]

  defp close_trailing_fence(blocks, nil), do: blocks

  defp close_trailing_fence(blocks, lines),
    do: [{:code_block, lines |> Enum.reverse() |> Enum.join("\n")} | blocks]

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

  defp page_href(preserved_params, page) do
    query =
      preserved_params
      |> Kernel.++(if(page > 1, do: [{"page", Integer.to_string(page)}], else: []))

    if query == [],
      do: "/patchbay/playbooks",
      else: "/patchbay/playbooks?" <> URI.encode_query(query)
  end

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
end
