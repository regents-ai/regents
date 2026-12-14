defmodule RegentsWeb.Techtree.EnvironmentsController do
  @moduledoc """
  Serves the committed Techtree Frontier RL Environment Exchange artifacts and
  public REST API endpoints (strictly COGS-free):

  - `GET /techtree/environments.json` — Exchange catalog JSON.
  - `GET /techtree/environments.md` — full Markdown edition (`text/markdown; charset=utf-8`).
  - `GET /techtree/environments/:id/pack.json` — exact committed pack detail JSON.
  - `GET /techtree/environments/:id/pack.md` — pack detail Markdown edition.
  - `GET /api/v1/techtree/environments` — public JSON API catalog (`?category=...`).
  - `GET /api/v1/techtree/environments/:id` — public JSON API pack detail.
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

  def pack_json(conn, %{"id" => id} = params) do
    case FrontierExchange.pack_json_binary(id) do
      {:ok, raw} ->
        conn
        |> artifact_headers(params, "#{safe_filename(id)}.json")
        |> put_resp_content_type("application/json")
        |> send_resp(200, raw)

      :error ->
        conn
        |> put_status(:not_found)
        |> json(%{error: "pack_not_found"})
    end
  end

  def pack_markdown(conn, %{"id" => id} = params) do
    case FrontierExchange.pack_markdown(id) do
      {:ok, md} ->
        conn
        |> artifact_headers(params, "#{safe_filename(id)}.md")
        |> put_resp_content_type("text/markdown")
        |> text(md)

      :error ->
        conn
        |> put_status(:not_found)
        |> put_resp_content_type("text/plain")
        |> text("pack not found")
    end
  end

  def api_index(conn, params) do
    payload = FrontierExchange.api_catalog(params["category"])

    conn
    |> put_resp_header("cache-control", "public, max-age=300")
    |> json(payload)
  end

  def api_show(conn, %{"id" => id}) do
    case FrontierExchange.fetch_pack(id) do
      {:ok, pack} ->
        {:ok, sha} = FrontierExchange.pack_sha256(id)

        conn
        |> put_resp_header("cache-control", "public, max-age=300")
        |> json(Map.put(pack, "pack_sha256", sha))

      :error ->
        conn
        |> put_status(:not_found)
        |> json(%{error: "pack_not_found"})
    end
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

  defp safe_filename(id) do
    String.replace(id, ~r/[^a-zA-Z0-9._-]/, "_")
  end

  defp download?(%{"download" => value}) when value in ["1", "true", "yes"], do: true
  defp download?(_params), do: false
end
