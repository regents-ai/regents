defmodule RegentsWeb.PaperProDaily.Discovery do
  @moduledoc "Shared search, previews and relationships for the published research archive."

  alias Regents.PaperProDaily
  alias RegentsWeb.PaperProDaily.{Feed, MapLayout, Reading}
  alias RegentsWeb.PublicDocuments

  @filter_keys ~w(q topic from to latest)
  @query_limit 120
  @recent_days 6
  @max_neighbors 3
  @common_terms ~w(
    about agent agents approach based benchmark beyond from into language large learning
    local method methods model models more most over paper research results study system systems
    than their them these they this those through towards using what when where which
    while with without
  )

  @doc "Parses public URL parameters and tool arguments into one set of filters."
  def filters(input) when is_map(input) do
    input = string_keys(input)

    with true <- Enum.all?(Map.keys(input), &(&1 in @filter_keys)),
         {:ok, q} <- keyword(input["q"]),
         {:ok, topic} <- topic(input["topic"]),
         {:ok, from} <- date(input["from"]),
         {:ok, to} <- date(input["to"]),
         true <- is_nil(from) or is_nil(to) or Date.compare(from, to) != :gt,
         {:ok, latest} <- latest(input["latest"]) do
      {:ok, %{q: q, topic: topic, from: from, to: to, latest: latest}}
    else
      _ -> {:error, :invalid_filters}
    end
  end

  def filters(_input), do: {:error, :invalid_filters}

  @doc "Encodes a normalized set of filters for sharing or calling the search again."
  def params(filters) do
    [
      {"q", filters.q},
      {"topic", filters.topic},
      {"from", filters.from && Date.to_iso8601(filters.from)},
      {"to", filters.to && Date.to_iso8601(filters.to)},
      {"latest", if(filters.latest, do: "1")}
    ]
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end

  @doc "Builds the cached public search catalog from bounded paper openings and the map layout."
  def catalog(papers, graph) do
    nodes = Map.new(graph.nodes, &{&1.id, &1})
    topics = Map.new(graph.clusters, &{&1.key, &1.label})
    first_recent_day = Date.add(Date.utc_today(), -@recent_days)

    entries =
      Enum.map(papers, fn paper ->
        node = Map.fetch!(nodes, paper.id)
        topic = Map.fetch!(topics, node.topic)
        text = Reading.discovery_text(paper.discovery_opening)
        fields = [paper.title, Enum.join(paper.authors, ", "), topic, text]

        result =
          paper
          |> Reading.summary()
          |> Map.merge(%{
            anchor: node.anchor,
            cover_path: Reading.cover_path(paper),
            topic: node.topic,
            preview: short(text, 230),
            recent?: Date.compare(paper.date, first_recent_day) != :lt,
            match_excerpt: nil
          })

        %{result: result, fields: fields, searchable: fields |> Enum.join("\n") |> normalize()}
      end)

    by_id = Map.new(entries, &{&1.result.id, &1.result})

    graph =
      Map.merge(graph, %{
        nodes: Enum.map(graph.nodes, &Map.put(&1, :recent?, by_id[&1.id].recent?)),
        relationships: relationships(papers)
      })

    %{graph: graph, entries: entries, by_id: by_id}
  end

  @doc "Returns matching papers while keeping the map's full layout in place."
  def explore(filters) do
    %{graph: graph, entries: entries} = Feed.discovery()
    terms = if filters.q, do: filters.q |> normalize() |> String.split(), else: []

    results =
      for %{result: paper} = entry <- entries,
          matches_filters?(paper, filters),
          Enum.all?(terms, &String.contains?(entry.searchable, &1)),
          do: %{paper | match_excerpt: match_excerpt(entry.fields, terms)}

    %{graph: graph, results: results, filters: filters}
  end

  @doc "Returns one published paper's compact preview, including dimmed papers."
  def preview(id), do: Feed.discovery().by_id[id]

  @doc "Lists published papers with the existing keyset cursor and optional discovery filters."
  def list(input) when is_map(input) do
    {after_cursor, input} = input |> string_keys() |> Map.pop("after")

    with {:ok, filters} <- filters(input),
         {:ok, cursor} <- pagination(after_cursor) do
      if map_size(params(filters)) == 0 do
        read_page(cursor, nil, filters)
      else
        matches = Map.new(explore(filters).results, &{&1.id, &1})
        read_page(cursor, matches, filters)
      end
    end
  rescue
    Ash.Error.Forbidden -> {:error, :unavailable}
    Ash.Error.Framework -> {:error, :unavailable}
    Ash.Error.Invalid -> {:error, :unavailable}
    Ash.Error.Unknown -> {:error, :unavailable}
  end

  def list(_input), do: {:error, :invalid_filters}

  @doc "Returns compact, versioned graph data for the same matching papers."
  def map(input) do
    with {:ok, filters} <- filters(input) do
      %{graph: graph, results: results} = explore(filters)
      positions = Map.new(graph.nodes, &{&1.id, Map.take(&1, [:x, :y])})
      ids = MapSet.new(results, & &1.id)
      counts = Enum.frequencies_by(results, & &1.topic)

      encoded_filters = params(filters)
      query = URI.encode_query(encoded_filters)

      share_url =
        PublicDocuments.url(
          if(query == "", do: "/paper-pro-daily/map", else: "/paper-pro-daily/map?" <> query)
        )

      {:ok,
       %{
         version: 1,
         timezone: "UTC",
         date_filter_basis: "regents_posting_date_utc",
         exported_at: DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601(),
         filters: encoded_filters,
         share_url: share_url,
         topics:
           Enum.map(graph.clusters, fn topic ->
             topic
             |> Map.take([:key, :label, :x, :y, :count])
             |> Map.put(:matched_count, Map.get(counts, topic.key, 0))
           end),
         papers:
           Enum.map(results, fn paper ->
             paper
             |> Map.take([
               :id,
               :title,
               :date,
               :regents_posted_date_utc,
               :authors,
               :topic,
               :url,
               :paper_url,
               :original_paper_url,
               :chatgpt_url,
               :match_excerpt
             ])
             |> Map.merge(Map.fetch!(positions, paper.id))
             |> Map.put(:recent, paper.recent?)
           end),
         relationships:
           Enum.filter(graph.relationships, fn relationship ->
             MapSet.member?(ids, relationship.source_id) and
               MapSet.member?(ids, relationship.target_id)
           end)
       }}
    end
  rescue
    Ash.Error.Forbidden -> {:error, :unavailable}
    Ash.Error.Framework -> {:error, :unavailable}
    Ash.Error.Invalid -> {:error, :unavailable}
    Ash.Error.Unknown -> {:error, :unavailable}
  end

  @doc "The HTTP and tool refusal for an unsuccessful research read."
  def refusal(:invalid_filters) do
    {400, "invalid_query", "Those research filters are not valid.",
     "Use q, topic, ISO dates from and to, and latest=1. The paper list also accepts after."}
  end

  def refusal(:invalid_cursor) do
    {400, "invalid_cursor", "That cursor is not valid.",
     "Start without after, then use pagination.next_cursor unchanged."}
  end

  def refusal(:unavailable) do
    {503, "unavailable", "The published records could not be read.", "Try again in a moment."}
  end

  @doc "The matching paper list with links to the full published analyses."
  def markdown(%{filters: filters, graph: graph, results: results}) do
    topics = Map.new(graph.clusters, &{&1.key, &1.label})
    url_query = URI.encode_query(params(filters))
    suffix = if url_query == "", do: "", else: "?" <> url_query
    map_url = PublicDocuments.url("/paper-pro-daily/map" <> suffix)
    data_url = PublicDocuments.url("/api/v1/reading/papers/map" <> suffix)

    lines =
      Enum.map_join(results, "\n", fn paper ->
        context = [Date.to_iso8601(paper.date), topics[paper.topic] | paper.authors]
        details = markdown_text(Enum.join(context, " · "))

        excerpt =
          if paper.match_excerpt, do: "\n  " <> markdown_text(paper.match_excerpt), else: ""

        "- [#{markdown_text(paper.title)}](#{paper.url}) · #{details}#{excerpt}"
      end)

    """
    # Research Map

    #{length(results)} matching papers · [Open map](#{map_url}) · [Graph data](#{data_url})

    #{lines}
    """
  end

  defp read_page(cursor, matches, filters) do
    opts = [page: cursor]
    query = if matches, do: [filter: [id: [in: Map.keys(matches)]]], else: []
    encoded_filters = params(filters)
    query_str = URI.encode_query(encoded_filters)

    share_url =
      PublicDocuments.url(
        if(query_str == "",
          do: "/paper-pro-daily/map",
          else: "/paper-pro-daily/map?" <> query_str
        )
      )

    case PaperProDaily.paper_feed(Keyword.put(opts, :query, query)) do
      {:ok, result} ->
        {:ok,
         %{
           timezone: "UTC",
           date_filter_basis: "regents_posting_date_utc",
           exported_at: DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601(),
           filters: encoded_filters,
           share_url: share_url,
           papers: Enum.map(result.results, &search_summary(&1, matches)),
           pagination: %{
             has_more: result.more?,
             next_cursor: if(result.more?, do: List.last(result.results).__metadata__.keyset)
           }
         }}

      {:error, %Ash.Error.Invalid{}} ->
        {:error, :invalid_cursor}

      {:error, _} ->
        {:error, :unavailable}
    end
  end

  defp search_summary(paper, nil), do: Reading.summary(paper)

  defp search_summary(paper, matches) do
    match = Map.fetch!(matches, paper.id)
    Map.merge(Reading.summary(paper), Map.take(match, [:topic, :match_excerpt]))
  end

  defp pagination(nil), do: {:ok, []}

  defp pagination(cursor) when is_binary(cursor) and byte_size(cursor) in 1..2048,
    do: {:ok, [after: cursor]}

  defp pagination(_cursor), do: {:error, :invalid_filters}

  defp string_keys(input) do
    Map.new(input, fn
      {key, value} when is_atom(key) -> {Atom.to_string(key), value}
      pair -> pair
    end)
  end

  defp keyword(nil), do: {:ok, nil}

  defp keyword(value) when is_binary(value) and byte_size(value) <= @query_limit * 4 do
    if String.valid?(value) do
      q = value |> String.split() |> Enum.join(" ")

      case String.length(q) do
        0 -> {:ok, nil}
        length when length <= @query_limit -> {:ok, q}
        _ -> :error
      end
    else
      :error
    end
  end

  defp keyword(_value), do: :error

  defp topic(value) when value in [nil, ""], do: {:ok, nil}
  defp topic(value), do: if(value in MapLayout.topic_keys(), do: {:ok, value}, else: :error)

  defp date(value) when value in [nil, ""], do: {:ok, nil}
  defp date(value) when is_binary(value) and byte_size(value) == 10, do: Date.from_iso8601(value)
  defp date(%Date{} = value), do: {:ok, value}
  defp date(_value), do: :error

  defp latest(value) when value in [nil, "", false], do: {:ok, false}
  defp latest(value) when value in [true, "1"], do: {:ok, true}
  defp latest(_value), do: :error

  defp matches_filters?(paper, filters) do
    (is_nil(filters.topic) or paper.topic == filters.topic) and
      (is_nil(filters.from) or Date.compare(paper.date, filters.from) != :lt) and
      (is_nil(filters.to) or Date.compare(paper.date, filters.to) != :gt) and
      (not filters.latest or paper.recent?)
  end

  defp match_excerpt(_fields, []), do: nil

  defp match_excerpt(fields, terms) do
    text =
      Enum.max_by(fields, fn field ->
        folded = normalize(field)
        Enum.count(terms, &String.contains?(folded, &1))
      end)

    words = String.split(text)

    match =
      Enum.find_index(words, fn word ->
        folded = normalize(word)
        Enum.any?(terms, &String.contains?(folded, &1))
      end) || 0

    start = max(0, match - 7)
    tail = if start > 0, do: "… ", else: ""
    tail <> short(Enum.drop(words, start) |> Enum.join(" "), 170)
  end

  defp normalize(text), do: text |> String.downcase() |> String.normalize(:nfc)

  defp short(text, size) do
    if String.length(text) > size do
      text |> String.slice(0, size) |> String.replace(~r/\s+\S*$/u, "") |> Kernel.<>("…")
    else
      text
    end
  end

  defp markdown_text(text) do
    text
    |> String.split()
    |> Enum.join(" ")
    |> String.replace(["\\", "[", "]", "<", ">"], &("\\" <> &1))
  end

  defp relationships(papers) do
    terms = Enum.map(papers, fn paper -> {paper.id, title_terms(paper.title)} end)
    frequency = terms |> Enum.flat_map(&MapSet.to_list(elem(&1, 1))) |> Enum.frequencies()
    cutoff = max(4, div(length(papers), 8))

    candidates =
      for {{source, words}, position} <- Enum.with_index(terms),
          {target, other_words} <- Enum.drop(terms, position + 1),
          shared =
            words
            |> MapSet.intersection(other_words)
            |> Enum.reject(&(frequency[&1] > cutoff))
            |> Enum.sort_by(&{frequency[&1], &1}),
          shared != [] do
        rank = {-length(shared), Enum.sum(Enum.map(shared, &frequency[&1])), source, target}
        {rank, source, target, Enum.take(shared, 3)}
      end

    {links, _degrees} =
      candidates
      |> Enum.sort_by(&elem(&1, 0))
      |> Enum.reduce({[], %{}}, fn {_rank, source, target, words}, {links, degrees} = acc ->
        if Map.get(degrees, source, 0) < @max_neighbors and
             Map.get(degrees, target, 0) < @max_neighbors do
          link = %{
            source_id: source,
            target_id: target,
            kind: "shared_terms",
            reason: "Both titles mention " <> Enum.map_join(words, ", ", &"“#{&1}”") <> "."
          }

          degrees =
            degrees |> Map.update(source, 1, &(&1 + 1)) |> Map.update(target, 1, &(&1 + 1))

          {[link | links], degrees}
        else
          acc
        end
      end)

    Enum.reverse(links)
  end

  defp title_terms(title) do
    ~r/[\p{L}][\p{L}\p{N}]+/u
    |> Regex.scan(normalize(title), capture: :first)
    |> Enum.map(&hd/1)
    |> Enum.filter(&(String.length(&1) >= 4 and &1 not in @common_terms))
    |> MapSet.new()
  end
end
