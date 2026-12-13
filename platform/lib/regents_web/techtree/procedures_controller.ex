defmodule RegentsWeb.Techtree.ProceduresController do
  @moduledoc """
  Serves the committed Experimental Procedures Paper artifacts:

  - `GET /techtree/procedures.pdf` — inline PDF (`frame-ancestors 'self'`) or
    attachment when `?download=1` is passed.
  - `GET /techtree/procedures.tex` — raw LaTeX source (`text/plain; charset=utf-8`),
    used both by direct download and the page's Copy as LaTeX control.
  - `GET /techtree/procedures.md` — full Markdown edition (`text/markdown; charset=utf-8`),
    used both by direct download and the page's Copy as Markdown control.
  """

  use RegentsWeb, :controller

  alias RegentsWeb.Techtree.ProceduresPaper

  def pdf(conn, params) do
    meta = ProceduresPaper.metadata()
    disposition = if download?(params), do: :attachment, else: :inline

    conn
    |> paper_headers()
    |> put_resp_header("x-frame-options", "SAMEORIGIN")
    |> put_resp_header("content-security-policy", "default-src 'none'; frame-ancestors 'self'")
    |> send_download({:binary, ProceduresPaper.pdf_binary()},
      filename: meta.pdf_filename,
      disposition: disposition,
      content_type: "application/pdf",
      charset: nil
    )
  end

  def latex(conn, params) do
    conn
    |> source_headers(params, ProceduresPaper.metadata().tex_filename)
    |> text(ProceduresPaper.latex())
  end

  def markdown(conn, params) do
    conn
    |> source_headers(params, ProceduresPaper.metadata().md_filename)
    |> put_resp_content_type("text/markdown")
    |> text(ProceduresPaper.markdown())
  end

  defp paper_headers(conn) do
    conn
    |> put_resp_header("cache-control", "public, max-age=300")
    |> put_resp_header("x-content-type-options", "nosniff")
  end

  defp source_headers(conn, params, filename) do
    conn =
      conn
      |> paper_headers()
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
