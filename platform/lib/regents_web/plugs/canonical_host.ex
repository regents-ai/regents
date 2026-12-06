defmodule RegentsWeb.Plugs.CanonicalHost do
  @moduledoc """
  The site lives at one address. A visit to its `www.` name is sent to the same
  page there, because a page opened on `www.` could never connect back to the
  server: every reading, wallet and account on it would stay unloaded.

  Visits to the retired `news.` publication host are permanently redirected to
  `/articles` so legacy blog links land cleanly on the canonical archive.

  Legacy `keyfleet.ai/docs` and `keyfleet.ai/skills` requests are permanently
  redirected (`301`) directly to `/docs/keyfleet` and `/keyfleet/automations` on
  the canonical host without an extra hop through the retired `/keyfleet/docs`
  monolith.
  """

  @behaviour Plug

  import Plug.Conn

  alias RegentsWeb.Endpoint

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(%Plug.Conn{host: host, request_path: path} = conn, _opts)
      when host in ["keyfleet.ai", "www.keyfleet.ai"] and path in ["/docs", "/docs/"] do
    conn
    |> put_resp_header("location", Endpoint.url() <> "/docs/keyfleet" <> query_suffix(conn))
    |> send_resp(:moved_permanently, "")
    |> halt()
  end

  def call(%Plug.Conn{host: host, request_path: path} = conn, _opts)
      when host in ["keyfleet.ai", "www.keyfleet.ai"] and path in ["/skills", "/skills/"] do
    conn
    |> put_resp_header(
      "location",
      Endpoint.url() <> "/keyfleet/automations" <> query_suffix(conn)
    )
    |> send_resp(:moved_permanently, "")
    |> halt()
  end

  def call(%Plug.Conn{host: host, request_path: path} = conn, _opts)
      when host in ["keyfleet.ai", "www.keyfleet.ai"] and
             (path == "/.well-known/oauth-protected-resource" or
                binary_part(path, 0, min(byte_size(path), 39)) ==
                  "/.well-known/oauth-protected-resource/") do
    conn
    |> put_resp_header(
      "location",
      Endpoint.url() <> "/.well-known/oauth-protected-resource/mcp/keyfleet" <> query_suffix(conn)
    )
    |> send_resp(308, "")
    |> halt()
  end

  def call(%Plug.Conn{host: host, request_path: path} = conn, _opts)
      when host in ["keyfleet.ai", "www.keyfleet.ai"] and
             path in [
               "/.well-known/oauth-authorization-server",
               "/.well-known/openid-configuration"
             ] do
    conn
    |> put_resp_header(
      "location",
      Endpoint.url() <> "/.well-known/oauth-authorization-server" <> query_suffix(conn)
    )
    |> send_resp(308, "")
    |> halt()
  end

  def call(%Plug.Conn{host: "www." <> host} = conn, _opts) do
    if host == Endpoint.host() do
      conn
      |> put_resp_header("location", Endpoint.url() <> conn.request_path <> query_suffix(conn))
      |> send_resp(:moved_permanently, "")
      |> halt()
    else
      conn
    end
  end

  def call(%Plug.Conn{host: "news." <> host} = conn, _opts) do
    if host == Endpoint.host() do
      conn
      |> put_resp_header("location", Endpoint.url() <> "/articles")
      |> send_resp(:moved_permanently, "")
      |> halt()
    else
      conn
    end
  end

  def call(%Plug.Conn{host: host} = conn, _opts)
      when host in ["autolaunch.sh", "www.autolaunch.sh"] do
    target =
      case conn.request_path do
        "/" -> "/autolaunch"
        "/docs" -> "/docs/autolaunch"
        "/upcoming" -> "/autolaunch/stocks"
        "/autolaunch" <> _rest = prefixed -> prefixed
        other -> "/autolaunch" <> other
      end

    conn
    |> put_resp_header("location", Endpoint.url() <> target <> query_suffix(conn))
    |> send_resp(:moved_permanently, "")
    |> halt()
  end

  def call(%Plug.Conn{host: host} = conn, _opts)
      when host in ["patchbay.help", "www.patchbay.help"] do
    target =
      case conn.request_path do
        "/" ->
          "/patchbay"

        path when path in ["/docs", "/docs/", "/help", "/help/", "/developers"] ->
          "/docs/patchbay"

        path when path in ["/start", "/start/"] ->
          "/docs/patchbay/start"

        path when path in ["/agent-setup", "/agent-setup/"] ->
          "/docs/patchbay/payments"

        path when path in ["/webmcp", "/webmcp/"] ->
          "/docs/patchbay/webmcp"

        "/patchbay" <> _rest = prefixed ->
          prefixed

        other ->
          "/patchbay" <> other
      end

    conn
    |> put_resp_header("location", Endpoint.url() <> target <> query_suffix(conn))
    |> send_resp(:moved_permanently, "")
    |> halt()
  end

  def call(conn, _opts), do: conn

  defp query_suffix(%Plug.Conn{query_string: ""}), do: ""
  defp query_suffix(%Plug.Conn{query_string: query}), do: "?" <> query
end
