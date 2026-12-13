defmodule RegentsWeb.Techtree.EnvironmentsController do
  @moduledoc """
  Serves the committed Techtree Frontier RL Environment Exchange artifacts:

  - `GET /techtree/environments.json` — COGS-free structured Exchange telemetry catalog.
  - `GET /techtree/environments.md` — full Markdown edition (`text/markdown; charset=utf-8`).
  """

  use RegentsWeb, :controller

  alias RegentsWeb.Techtree.FrontierExchange

  def json_catalog(conn, params) do
    conn
    |> artifact_headers(params, "techtree-frontier-exchange.json")
    |> put_resp_content_type("application/json")
    |> send_resp(200, FrontierExchange.json_binary())
  end

  def markdown(conn, params) do
    conn
    |> artifact_headers(params, "techtree-frontier-exchange.md")
    |> put_resp_content_type("text/markdown")
    |> text(FrontierExchange.markdown())
  end

  defp artifact_headers(conn, params, filename) do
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
