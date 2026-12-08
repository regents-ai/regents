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

  # Committed compiled PDF binary from priv/techtree/procedures/.
  # sobelow_skip ["XSS.ContentType", "Traversal.SendFile"]
  def pdf(conn, params) do
    meta = ProceduresPaper.metadata()
    disposition = content_disposition(params, meta.pdf_filename)

    conn
    |> put_resp_header("cache-control", "public, max-age=300")
    |> put_resp_header("x-content-type-options", "nosniff")
    |> put_resp_header("x-frame-options", "SAMEORIGIN")
    |> put_resp_header("content-security-policy", "default-src 'none'; frame-ancestors 'self'")
    |> put_resp_header("content-disposition", disposition)
    |> put_resp_content_type("application/pdf", nil)
    |> send_file(200, ProceduresPaper.pdf_path())
  end

  # Committed LaTeX source from priv/techtree/procedures/.
  # sobelow_skip ["XSS.ContentType", "XSS.SendResp"]
  def latex(conn, params) do
    meta = ProceduresPaper.metadata()

    conn
    |> put_resp_header("cache-control", "public, max-age=300")
    |> put_resp_header("x-content-type-options", "nosniff")
    |> put_resp_header("x-frame-options", "DENY")
    |> put_resp_header("content-security-policy", "default-src 'none'; frame-ancestors 'none'")
    |> maybe_attachment(params, meta.tex_filename)
    |> put_resp_content_type("text/plain", "utf-8")
    |> send_resp(200, ProceduresPaper.latex())
  end

  # Committed Markdown edition from priv/techtree/procedures/.
  # sobelow_skip ["XSS.ContentType", "XSS.SendResp"]
  def markdown(conn, params) do
    meta = ProceduresPaper.metadata()

    conn
    |> put_resp_header("cache-control", "public, max-age=300")
    |> put_resp_header("x-content-type-options", "nosniff")
    |> put_resp_header("x-frame-options", "DENY")
    |> put_resp_header("content-security-policy", "default-src 'none'; frame-ancestors 'none'")
    |> maybe_attachment(params, meta.md_filename)
    |> put_resp_content_type("text/markdown", "utf-8")
    |> send_resp(200, ProceduresPaper.markdown())
  end

  defp content_disposition(params, filename) do
    if download?(params) do
      ~s(attachment; filename="#{filename}")
    else
      ~s(inline; filename="#{filename}")
    end
  end

  defp maybe_attachment(conn, params, filename) do
    if download?(params) do
      put_resp_header(conn, "content-disposition", ~s(attachment; filename="#{filename}"))
    else
      conn
    end
  end

  defp download?(%{"download" => value}) when value in ["1", "true", "yes"], do: true
  defp download?(_params), do: false
end
