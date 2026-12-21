defmodule RegentsWeb.Techtree.ArchitectureController do
  @moduledoc """
  Serves the committed Techtree + Uplift Factory Architecture Map exports via
  `Regents.Techtree.Architecture`:

  - `GET /techtree/architecture.md` — full Markdown edition (`text/markdown; charset=utf-8`),
    used both by direct download (`?download=1`) and the page's Copy as Markdown control.
  - `GET /techtree/architecture.json` — canonical machine-readable snapshot JSON
    (`application/json; charset=utf-8`).
  """

  use RegentsWeb, :controller

  alias Regents.Techtree.Architecture

  @md_filename "techtree-uplift-architecture-map.md"
  @json_filename "techtree-uplift-architecture-map.json"

  def markdown(conn, params) do
    conn
    |> export_headers(params, @md_filename)
    |> put_resp_content_type("text/markdown")
    |> text(Architecture.markdown!())
  end

  def json_snapshot(conn, params) do
    conn
    |> export_headers(params, @json_filename)
    |> put_resp_content_type("application/json")
    |> text(Architecture.json!())
  end

  defp export_headers(conn, params, filename) do
    conn =
      conn
      |> put_resp_header("cache-control", "public, max-age=300")
      |> put_resp_header("x-content-type-options", "nosniff")
      |> put_resp_header("x-frame-options", "DENY")
      |> put_resp_header("content-security-policy", "default-src 'none'; frame-ancestors 'none'")

    if download?(params) do
      put_resp_header(conn, "content-disposition", ~s(attachment; filename="#{filename}"))
    else
      conn
    end
  end

  defp download?(%{"download" => value}) when value in ["1", "true", "yes"], do: true
  defp download?(_params), do: false
end
