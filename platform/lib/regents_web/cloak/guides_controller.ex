defmodule RegentsWeb.Cloak.GuidesController do
  @moduledoc """
  Serves standalone Markdown twins for `/cloak/guides.md` and
  `/cloak/guides/:slug.md`, applying any Ash toggle query parameters so agents
  and CLI tools can fetch the exact tailored guide directly.
  """
  use RegentsWeb, :controller

  alias Regents.Cloak.GuideOptions
  alias RegentsWeb.{Cloak, PublicDocuments}
  alias RegentsWeb.Cloak.Guides

  def index_md(conn, _params) do
    guides = Regents.Cloak.list_guides!()
    body = Guides.index_markdown(guides)

    conn
    |> put_resp_content_type("text/markdown", "utf-8")
    |> put_resp_header("access-control-allow-origin", "*")
    |> put_resp_header("cache-control", "public, max-age=300")
    |> put_resp_header("link", ~s(<#{PublicDocuments.url(Guides.index_path())}>; rel="canonical"))
    |> send_resp(200, body)
  end

  def show_md(conn, params) do
    slug = params["slug"] || conn.private[:slug] || ""

    case Regents.Cloak.get_guide(slug) do
      {:ok, guide} ->
        opts =
          params
          |> GuideOptions.params_from_query()
          |> Regents.Cloak.configure_guide_options!()

        checksums = Cloak.release_checksums()
        effective_opts = if guide.interactive_options?, do: opts, else: nil
        body = Guides.markdown(guide, opts, checksums)
        canonical = PublicDocuments.url(Guides.guide_path(guide.slug, effective_opts))

        conn
        |> put_resp_content_type("text/markdown", "utf-8")
        |> put_resp_header("access-control-allow-origin", "*")
        |> put_resp_header("cache-control", "public, max-age=300")
        |> put_resp_header("link", ~s(<#{canonical}>; rel="canonical"))
        |> send_resp(200, body)

      {:error, _reason} ->
        raise RegentsWeb.NotFoundError
    end
  end
end
