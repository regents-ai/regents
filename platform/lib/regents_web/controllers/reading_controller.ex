defmodule RegentsWeb.ReadingController do
  @moduledoc "Public Reading records, through the same publication policies as their pages."
  use RegentsWeb, :controller

  alias Regents.{Blog, PaperProDaily}
  alias RegentsWeb.{Literature, PublicDocuments}
  alias RegentsWeb.PaperProDaily.{Discovery, Reading}

  @slug_pattern ~r/\A[a-z0-9]+(?:-[a-z0-9]+)*\z/

  def papers(conn, params), do: discovery_response(conn, Discovery.list(params))

  def paper_map(conn, params), do: discovery_response(conn, Discovery.map(params))

  def articles(conn, params) do
    with {:ok, after_cursor} <- pagination(params),
         {:ok, payload} <- read_articles(after_cursor) do
      json(conn, payload)
    else
      :error -> invalid_query(conn)
      {:error, :invalid_cursor} -> invalid_cursor(conn)
      {:error, :unavailable} -> unavailable(conn)
    end
  end

  def paper(conn, %{"id" => id}) do
    with :ok <- no_query(conn),
         {:ok, payload} <- read_paper(id) do
      json(conn, payload)
    else
      :error ->
        invalid_query(conn)

      {:error, :not_found} ->
        refuse(
          conn,
          404,
          "not_found",
          "That paper is not available.",
          "List published papers first."
        )

      {:error, :invalid_id} ->
        invalid_id(conn)

      {:error, :unavailable} ->
        unavailable(conn)
    end
  end

  def article(conn, %{"slug" => slug}) do
    with :ok <- no_query(conn),
         {:ok, payload} <- read_article(slug) do
      json(conn, payload)
    else
      :error ->
        invalid_query(conn)

      {:error, :not_found} ->
        refuse(
          conn,
          404,
          "not_found",
          "That article is not available.",
          "List published articles first."
        )

      {:error, :invalid_id} ->
        invalid_id(conn)

      {:error, :unavailable} ->
        unavailable(conn)
    end
  end

  def literature(conn, params) when map_size(params) == 0, do: json(conn, literature_payload())

  def literature(conn, _params), do: invalid_query(conn)

  @doc "Reads one published paper payload by UUID."
  @spec read_paper(String.t()) :: {:ok, map()} | {:error, :not_found | :invalid_id | :unavailable}
  def read_paper(id) do
    case PaperProDaily.get_paper(id) do
      {:ok, nil} ->
        {:error, :not_found}

      {:ok, paper} ->
        {:ok, %{paper: Map.put(Reading.summary(paper), :analysis_markdown, paper.answer)}}

      {:error, %Ash.Error.Invalid{}} ->
        {:error, :invalid_id}

      {:error, _} ->
        {:error, :unavailable}
    end
  end

  @doc "Reads one page of published articles using an optional keyset cursor."
  @spec read_articles(String.t() | nil) ::
          {:ok, map()} | {:error, :invalid_cursor | :unavailable}
  def read_articles(after_cursor \\ nil) do
    page = if after_cursor, do: [after: after_cursor], else: []

    case Blog.post_feed(page: page) do
      {:ok, result} ->
        {:ok,
         %{
           articles: Enum.map(result.results, &article_summary/1),
           pagination: %{
             has_more: result.more?,
             next_cursor:
               if(result.more?, do: List.last(result.results).__metadata__.keyset, else: nil)
           }
         }}

      {:error, %Ash.Error.Invalid{}} ->
        {:error, :invalid_cursor}

      {:error, _} ->
        {:error, :unavailable}
    end
  end

  @doc "Reads one published article payload by slug."
  @spec read_article(String.t()) ::
          {:ok, map()} | {:error, :not_found | :invalid_id | :unavailable}
  def read_article(slug) do
    if is_binary(slug) and byte_size(slug) in 1..63 and Regex.match?(@slug_pattern, slug) do
      case Blog.get_post(slug) do
        {:ok, nil} ->
          {:error, :not_found}

        {:ok, article} ->
          {:ok, %{article: Map.put(article_summary(article), :markdown, article.markdown)}}

        {:error, _} ->
          {:error, :unavailable}
      end
    else
      {:error, :invalid_id}
    end
  end

  @doc "Canonical AI & SCIFI reading list payload."
  @spec literature_payload() :: map()
  def literature_payload do
    books =
      Enum.map(
        Literature.books(),
        &Map.put(&1, :cover_url, PublicDocuments.url("/images/literature/#{&1.slug}.webp"))
      )

    %{
      books: books,
      scores: %{
        minimum: -10,
        maximum: 10,
        meaning:
          "Editorial readings of each book's themes, not measurements or claims about the author's beliefs."
      }
    }
  end

  @doc "Canonical summary projection for a published article."
  @spec article_summary(map()) :: map()
  def article_summary(article) do
    article
    |> Map.take([:slug, :title, :description, :date, :author, :author_x, :authors])
    |> Map.merge(%{
      url: PublicDocuments.url("/articles/#{article.slug}"),
      cover_url:
        PublicDocuments.url(
          "/articles/covers/#{article.slug}?v=#{DateTime.to_unix(article.updated_at, :microsecond)}"
        ),
      cover_alt: article.cover_alt
    })
  end

  defp discovery_response(conn, {:ok, result}), do: json(conn, result)

  defp discovery_response(conn, {:error, reason}) do
    {status, code, message, hint} = Discovery.refusal(reason)
    refuse(conn, status, code, message, hint)
  end

  defp pagination(params) when map_size(params) == 0, do: {:ok, nil}

  defp pagination(%{"after" => cursor} = params)
       when map_size(params) == 1 and is_binary(cursor) and byte_size(cursor) in 1..2048,
       do: {:ok, cursor}

  defp pagination(_params), do: :error

  defp no_query(%{query_params: params}) when map_size(params) == 0, do: :ok
  defp no_query(_conn), do: :error

  defp invalid_query(conn),
    do:
      refuse(
        conn,
        400,
        "invalid_query",
        "This read accepts only its documented query fields.",
        "Lists accept an optional after cursor; detail and literature reads take no query parameters."
      )

  defp invalid_id(conn),
    do:
      refuse(
        conn,
        400,
        "invalid_id",
        "That record identifier is not valid.",
        "Use the id or slug from the list response."
      )

  defp invalid_cursor(conn) do
    refuse(
      conn,
      400,
      "invalid_cursor",
      "That cursor is not valid.",
      "Start without after, then use pagination.next_cursor unchanged."
    )
  end

  defp unavailable(conn),
    do:
      refuse(
        conn,
        503,
        "unavailable",
        "The published records could not be read.",
        "Try again in a moment."
      )

  defp refuse(conn, status, code, message, hint),
    do: conn |> put_status(status) |> json(%{error: %{code: code, message: message, hint: hint}})
end
