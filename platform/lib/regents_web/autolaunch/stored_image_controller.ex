defmodule RegentsWeb.Autolaunch.StoredImageController do
  @moduledoc false
  use RegentsWeb, :controller
  alias Regents.Autolaunch.StoredImage

  @types ["image/png", "image/jpeg", "image/webp"]
  @alone %{
    "content-security-policy" => "default-src 'none'; frame-ancestors 'none'",
    "x-frame-options" => "DENY",
    "referrer-policy" => "no-referrer"
  }

  def launch(conn, _params), do: picture(conn, "images", conn.path_params)
  def stock(conn, _params), do: picture(conn, "stock-images", conn.path_params)

  defp picture(conn, lane, %{"id" => id, "digest" => digest, "size" => size}) do
    with {:ok, width} <- StoredImage.width(size),
         {:ok, key} <- StoredImage.key(lane, id, digest),
         {:ok, webp} <- StoredImage.sized_bytes(key, width) do
      send_picture(conn, "image/webp", webp, ~s("sha256-#{digest}-#{width}"))
    else
      _not_exact -> not_found(conn)
    end
  end

  defp picture(conn, lane, %{"id" => id, "digest" => digest}) do
    with {:ok, key} <- StoredImage.key(lane, id, digest),
         {:ok, %{content_type: type, bytes: bytes}} when type in @types <-
           StoredImage.original(key) do
      send_picture(conn, type, bytes, ~s("sha256-#{digest}"))
    else
      _not_exact -> not_found(conn)
    end
  end

  # The type is one of the three above and nosniff keeps the browser to it;
  # the policy lets the bytes run nothing.
  # sobelow_skip ["XSS.ContentType", "XSS.SendResp"]
  defp send_picture(conn, type, bytes, etag) do
    conn
    |> put_resp_content_type(type, nil)
    |> put_resp_header("cache-control", "public, max-age=31536000, immutable")
    |> put_resp_header("etag", etag)
    |> merge_resp_headers(@alone)
    |> send_resp(200, bytes)
  end

  defp not_found(conn), do: send_resp(conn, :not_found, "Not found")
end
