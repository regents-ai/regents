defmodule RegentsWeb.Cloak.ComparisonsController do
  @moduledoc """
  Serves standalone Markdown twins for `/cloak/vs.md` and `/cloak/vs/:slug.md`
  so coding agents and CLI tools can fetch exact honest comparison briefings
  without scraping HTML.
  """
  use RegentsWeb, :controller

  alias RegentsWeb.Cloak.Comparisons
  alias RegentsWeb.PublicDocuments

  def index_md(conn, _params) do
    body = Comparisons.index_markdown()
    canonical = PublicDocuments.url(Comparisons.index_path())

    conn
    |> put_resp_content_type("text/markdown", "utf-8")
    |> put_resp_header("access-control-allow-origin", "*")
    |> put_resp_header("cache-control", "public, max-age=300")
    |> put_resp_header("link", ~s(<#{canonical}>; rel="canonical"))
    |> send_resp(200, body)
  end

  def show_md(conn, params) do
    slug = params["slug"] || conn.private[:slug] || ""

    case Comparisons.fetch(slug) do
      {:ok, comp} ->
        body = Comparisons.markdown(comp)
        canonical = PublicDocuments.url(Comparisons.comparison_path(comp.slug))

        conn
        |> put_resp_content_type("text/markdown", "utf-8")
        |> put_resp_header("access-control-allow-origin", "*")
        |> put_resp_header("cache-control", "public, max-age=300")
        |> put_resp_header("link", ~s(<#{canonical}>; rel="canonical"))
        |> send_resp(200, body)

      :error ->
        raise RegentsWeb.NotFoundError
    end
  end
end
