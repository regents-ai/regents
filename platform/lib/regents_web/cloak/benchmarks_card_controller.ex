defmodule RegentsWeb.Cloak.BenchmarksCardController do
  @moduledoc """
  Serves dynamic Vix/Vips PNG share cards (`1200x630` and `?format=poster`)
  and canonical Markdown twins for `/cloak/benchmarks`.
  """

  use RegentsWeb, :controller

  alias Regents.Cloak.Benchmarks
  alias RegentsWeb.Cloak.BenchmarksCard
  alias RegentsWeb.PublicDocuments

  def show(conn, %{"file" => file} = params) do
    format = if params["format"] == "poster", do: :poster, else: :card

    with true <- String.ends_with?(file, ".png"),
         id when id != "" <- String.replace_suffix(file, ".png", ""),
         {:ok, profile} <- Benchmarks.machine_profile(id) do
      png = BenchmarksCard.render_png(profile, format)

      conn
      |> put_resp_content_type("image/png", nil)
      |> put_resp_header("cache-control", "public, max-age=300")
      |> put_resp_header("x-content-type-options", "nosniff")
      |> send_resp(200, png)
    else
      _ ->
        conn
        |> put_resp_header("cache-control", "no-store")
        |> put_resp_content_type("text/plain")
        |> send_resp(:not_found, "Not found")
    end
  end

  def index_md(conn, _params) do
    body = BenchmarksCard.index_markdown()

    conn
    |> put_resp_content_type("text/markdown", "utf-8")
    |> put_resp_header("access-control-allow-origin", "*")
    |> put_resp_header("cache-control", "public, max-age=300")
    |> put_resp_header("link", ~s(<#{PublicDocuments.url("/cloak/benchmarks")}>; rel="canonical"))
    |> send_resp(200, body)
  end

  def show_md(conn, %{"id" => id}) do
    case Benchmarks.machine_profile(id) do
      {:ok, profile} ->
        body = BenchmarksCard.machine_markdown(profile)
        canonical = PublicDocuments.url(profile.permalink)

        conn
        |> put_resp_content_type("text/markdown", "utf-8")
        |> put_resp_header("access-control-allow-origin", "*")
        |> put_resp_header("cache-control", "public, max-age=300")
        |> put_resp_header("link", ~s(<#{canonical}>; rel="canonical"))
        |> send_resp(200, body)

      {:error, :not_found} ->
        raise RegentsWeb.NotFoundError
    end
  end
end
