defmodule RegentsWeb.PaperPictureController do
  @moduledoc "Serves a published Paper Pro Daily picture from the database, by its paper."
  use RegentsWeb, :controller

  alias Regents.PaperProDaily
  alias RegentsWeb.PaperProDaily.{Discovery, Feed, ShareCard}

  # The page asks for each picture at an address that changes whenever its paper is
  # saved again, so a browser may keep what it got for good. The type is one of the
  # three image types the paper allows, and nosniff keeps the browser to it.
  # sobelow_skip ["XSS.SendResp", "XSS.ContentType"]
  def show(conn, %{"id" => id}) do
    case PaperProDaily.get_picture(id) do
      {:ok, %{} = paper} ->
        conn
        |> put_resp_content_type(paper.picture_type, nil)
        |> put_resp_header("cache-control", "public, max-age=31536000, immutable")
        |> put_resp_header("x-content-type-options", "nosniff")
        |> send_resp(200, paper.picture)

      _missing ->
        # A scheduled picture may become available at midnight. Do not cache its 404.
        conn
        |> put_resp_header("cache-control", "no-store")
        |> put_resp_content_type("text/plain")
        |> send_resp(:not_found, "Not found")
    end
  end

  def page_share(conn, _params) do
    count =
      try do
        length(Feed.outline())
      rescue
        Ash.Error.Unknown -> nil
        DBConnection.ConnectionError -> nil
        Ecto.QueryError -> nil
      end

    share_picture(conn, ShareCard.page(count))
  end

  def map_share(conn, params) do
    filters =
      case Discovery.filters(Map.take(params, ["topic"])) do
        {:ok, parsed} ->
          parsed

        {:error, :invalid_filters} ->
          {:ok, empty} = Discovery.filters(%{})
          empty
      end

    exploration =
      try do
        Discovery.explore(filters)
      rescue
        Ash.Error.Unknown -> nil
        DBConnection.ConnectionError -> nil
        Ecto.QueryError -> nil
      end

    share_picture(conn, ShareCard.map(exploration), 3600)
  end

  def paper_share(conn, %{"paper" => anchor}) do
    case PaperProDaily.get_paper_by_anchor(anchor) do
      {:ok, %{} = paper} -> share_picture(conn, ShareCard.paper(paper))
      _missing -> send_resp(conn, :not_found, "Not found")
    end
  end

  defp share_picture(conn, png, max_age \\ 86_400) do
    conn
    |> put_resp_content_type("image/png", nil)
    |> put_resp_header("cache-control", "public, max-age=#{max_age}")
    |> send_resp(200, png)
  end
end
