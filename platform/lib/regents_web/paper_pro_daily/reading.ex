defmodule RegentsWeb.PaperProDaily.Reading do
  @moduledoc "Turns a paper's Markdown answer into the page's HTML: the whole answer, and its opening words."

  @excerpt_words 100
  @extension [table: true, strikethrough: true, math_dollars: true, inline_code_attributes: false]

  @doc "The short name that ends a paper's address."
  def anchor(paper), do: String.slice(paper.id, 0, 8)

  @doc "The full address that opens this paper on its page."
  def url(paper), do: RegentsWeb.PublicDocuments.url("/paper-pro-daily/#{anchor(paper)}")

  @doc "The cover's address changes when the paper is updated."
  def cover_path(paper),
    do:
      "/paper-pro-daily/pictures/#{paper.id}?v=#{DateTime.to_unix(paper.updated_at, :microsecond)}"

  @doc "Public metadata shared by the JSON, agent and browser discovery reads."
  def summary(paper) do
    %{
      id: paper.id,
      title: paper.title,
      date: paper.date,
      regents_posted_date_utc: paper.date,
      date_timezone: "UTC",
      authors: paper.authors,
      paper_url: paper.arxiv_url,
      original_paper_url: paper.arxiv_url,
      source_evidence_note:
        "Cite original_paper_url as primary source evidence; Regents daily commentary is generated analysis.",
      chatgpt_url: paper.chatgpt_url,
      chatgpt_model: paper.author,
      cover_url: RegentsWeb.PublicDocuments.url(cover_path(paper)),
      cover_alt: paper.picture_alt,
      url: url(paper)
    }
  end

  @doc "Plain-text opening of the analysis, without the paper's header and citation."
  def discovery_text(answer) do
    document = MDEx.parse_document!(answer, extension: @extension)
    {_opening, analysis} = split_opening(document.nodes)

    %{document | nodes: analysis}
    |> MDEx.to_html!(extension: @extension, render: [unsafe: false])
    |> Floki.parse_fragment!()
    |> Floki.text(sep: " ")
    |> String.split()
    |> Enum.join(" ")
  end

  @doc "A paper's authors for a shared link: all of up to three, or the first three."
  def byline(%{authors: [first, second, third, _fourth | _rest]}),
    do: Enum.join([first, second, third], ", ") <> " et al."

  def byline(%{authors: authors}) when is_list(authors), do: Enum.join(authors, ", ")
  def byline(_), do: ""

  @doc "A paper's details and complete, original analysis as Markdown."
  def details_markdown(paper) do
    authors_line =
      case byline(paper) do
        "" -> ""
        names -> "Authors: #{names}\n"
      end

    """
    ## #{paper.title}

    Date: #{Calendar.strftime(paper.date, "%m-%d-%Y")}
    #{authors_line}Canonical URL: #{url(paper)}
    Paper URL: #{paper.arxiv_url}
    ChatGPT URL: #{paper.chatgpt_url}
    ChatGPT model: #{paper.author}

    """ <> paper.answer
  end

  @doc "A single paper rendered as a standalone Markdown document (H1 title + metadata + full analysis)."
  def single_paper_markdown(paper) do
    authors_line =
      case byline(paper) do
        "" -> ""
        names -> "- **Authors:** #{names}\n"
      end

    """
    # #{paper.title}

    - **Publication:** Paper Pro Daily (Regents Labs)
    - **Date:** #{Date.to_iso8601(paper.date)}
    #{authors_line}- **Canonical URL:** #{url(paper)}
    - **Paper URL:** #{paper.arxiv_url}
    - **ChatGPT URL:** #{paper.chatgpt_url}
    - **Analysis model:** #{paper.author}
    - **RSS feed:** #{RegentsWeb.PublicDocuments.url("/paper-pro-daily/feed.xml")}
    - **JSON API:** `GET #{RegentsWeb.PublicDocuments.url("/api/v1/reading/papers/#{paper.id}")}`

    ---

    """ <> paper.answer
  end

  @doc "Recent published papers as a bounded Markdown digest, with pointers to cursor pagination and per-paper Markdown."
  def page_markdown(papers, opts \\ []) do
    origin = RegentsWeb.PublicDocuments.url("")
    shown = length(papers)
    total = Keyword.get(opts, :total_count, shown)

    scope_note =
      if total > shown do
        "Showing the latest #{shown} of #{total} published briefs. " <>
          "For the full archive, paginate `GET #{origin}/api/v1/reading/papers?after=<cursor>`, " <>
          "subscribe via RSS at #{origin}/paper-pro-daily/feed.xml, or fetch any individual paper with " <>
          "`Accept: text/markdown` at `#{origin}/paper-pro-daily/<id>` (or `#{origin}/paper-pro-daily/<id>.md`)."
      else
        "Showing #{shown} published briefs. Subscribe via RSS at #{origin}/paper-pro-daily/feed.xml or query `GET #{origin}/api/v1/reading/papers`."
      end

    "# Paper Pro Daily\n\nA research paper each day, read with ChatGPT Pro.\n\n#{scope_note}\n\n" <>
      Enum.map_join(papers, "\n\n---\n\n", &details_markdown/1)
  end

  @doc "The opening paper information, analysis HTML, excerpt, and whether there is more to read."
  def render(answer) do
    document = answer |> MDEx.parse_document!(extension: @extension) |> demote_headings()
    {opening, analysis} = split_opening(document.nodes)
    document = %{document | nodes: analysis}
    {excerpt, _words_left} = excerpt(document.nodes, @excerpt_words)

    %{
      opening_html: html(%{document | nodes: opening}),
      html: html(document),
      excerpt_html: html(%{document | nodes: excerpt}),
      more?: excerpt != document.nodes
    }
  end

  # Reviews open with a heading and optional citation paragraph. An assessment
  # belongs below the model credit, even when it shares the citation's paragraph.
  defp split_opening(nodes) do
    {headings, rest} = Enum.split_while(nodes, &match?(%MDEx.Heading{}, &1))

    case rest do
      [%MDEx.Paragraph{nodes: inline} = paragraph | tail] ->
        {citation, assessment} = Enum.split_while(inline, &(not assessment?(&1)))

        if assessment != [] or assessment_follows?(tail) or match?([%MDEx.Emph{} | _], inline) do
          {headings ++ part(paragraph, citation), part(paragraph, assessment) ++ tail}
        else
          {headings, rest}
        end

      _ ->
        {headings, rest}
    end
  end

  defp part(_paragraph, []), do: []
  defp part(paragraph, inline), do: [%{paragraph | nodes: inline}]

  defp assessment?(%MDEx.Strong{nodes: [%MDEx.Text{literal: text} | _]}),
    do: String.starts_with?(text, ["My assessment", "Overall assessment", "My verdict"])

  defp assessment?(_), do: false

  defp assessment_follows?([%MDEx.Paragraph{nodes: [first | _]} | _]), do: assessment?(first)
  defp assessment_follows?(_), do: false

  # Each paper's title is a level-two heading, so the answer's headings start at level three.
  defp demote_headings(%MDEx.Heading{} = heading),
    do: %{
      heading
      | level: min(max(heading.level + 1, 3), 6),
        nodes: Enum.map(heading.nodes, &demote_headings/1)
    }

  defp demote_headings(%{nodes: nodes} = node),
    do: %{node | nodes: Enum.map(nodes, &demote_headings/1)}

  defp demote_headings(node), do: node

  # The opening words of the answer, keeping its formatting: everything up to the
  # hundredth word, cut there with an ellipsis. Maths and code count as one word each.
  defp excerpt(nodes, budget) do
    {kept, budget} =
      Enum.reduce_while(nodes, {[], budget}, fn
        _node, {kept, 0} ->
          {:halt, {kept, 0}}

        %MDEx.Text{literal: literal} = text, {kept, budget} ->
          case Regex.scan(~r/\S+/u, literal, return: :index) do
            words when length(words) <= budget ->
              {:cont, {[text | kept], budget - length(words)}}

            words ->
              [{start, length}] = Enum.at(words, budget - 1)
              cut = binary_part(literal, 0, start + length) <> "…"
              {:halt, {[%{text | literal: cut} | kept], 0}}
          end

        %{nodes: children} = node, {kept, budget} ->
          {children, budget} = excerpt(children, budget)
          {:cont, {[%{node | nodes: children} | kept], budget}}

        %{literal: _} = leaf, {kept, budget} ->
          {:cont, {[leaf | kept], budget - 1}}

        node, {kept, budget} ->
          {:cont, {[node | kept], budget}}
      end)

    {Enum.reverse(kept), budget}
  end

  defp html(document) do
    document
    |> MDEx.to_html!(extension: @extension, render: [unsafe: false])
    |> Floki.parse_fragment!()
    |> Floki.traverse_and_update(fn
      {"table", attrs, children} ->
        {"div",
         [
           {"class", "rg-blog-table"},
           {"tabindex", "0"},
           {"role", "region"},
           {"aria-label", "Scrollable table"}
         ], [{"table", attrs, children}]}

      node ->
        node
    end)
    |> Floki.raw_html()
  end
end
