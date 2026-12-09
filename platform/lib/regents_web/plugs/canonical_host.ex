defmodule RegentsWeb.Plugs.CanonicalHost do
  @moduledoc """
  The site lives at one canonical origin (`regents.sh`).

  Consolidates every retired standalone domain redirect (`autolaunch.sh`,
  `techtree.sh`, `patchbay.help`, `open.patchbay.help`, `news.regents.sh`,
  `www.*`, and legacy `keyfleet.ai` docs/skills/OAuth discovery paths) directly
  into `regents-sh-web` so standalone Caddy redirector apps can be retired with
  zero behavior loss:

    * Preserves HTTP methods cleanly (`301` on `GET`/`HEAD`, `308` on non-`GET`).
    * Emits strict security headers (`HSTS`, `CSP default-src 'none'`,
      `nosniff`, `DENY`, `no-referrer`) on every legacy redirect.
    * Preserves `410 Gone` + `Link` successor header on retired
      `techtree.sh/api/model-climb/v1/*` paths.
  """

  @behaviour Plug

  import Plug.Conn

  alias RegentsWeb.Endpoint

  @legacy_security_headers [
    {"strict-transport-security", "max-age=31536000"},
    {"content-security-policy", "default-src 'none'; frame-ancestors 'none'"},
    {"x-content-type-options", "nosniff"},
    {"x-frame-options", "DENY"},
    {"referrer-policy", "no-referrer"}
  ]

  @shared_discovery_paths MapSet.new([
                            "/openapi.json",
                            "/api-contract.openapiv3.yaml",
                            "/robots.txt",
                            "/sitemap.xml",
                            "/.well-known/security.txt",
                            "/.well-known/oauth-protected-resource",
                            "/.well-known/oauth-protected-resource/mcp",
                            "/.well-known/oauth-authorization-server",
                            "/.well-known/api-catalog",
                            "/.well-known/ai-catalog.json",
                            "/.well-known/mcp/server-card.json",
                            "/mcp/server-card",
                            "/server.json"
                          ])

  @shared_root_exact MapSet.new([
                       "/account",
                       "/pair",
                       "/api/v1/health",
                       "/api/v1/account",
                       "/api/v1/profile",
                       "/api/agent/v1/account",
                       "/api/agent/v1/claims",
                       "/api/agent/v1/staking/position"
                     ])

  @shared_root_prefixes [
    "/account/",
    "/api/agents/v1/",
    "/api/v1/account/",
    "/api/v1/profile/",
    "/api/v1/messages/",
    "/api/agent/v1/account/"
  ]

  @impl Plug
  def init(opts), do: opts

  # --- Legacy keyfleet.ai convenience & OAuth discovery redirects ---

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

  # --- Canonical www. / news. regents.sh redirects ---

  def call(%Plug.Conn{host: "www." <> host} = conn, _opts)
      when host not in ["autolaunch.sh", "techtree.sh", "patchbay.help"] do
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

  # --- Retired standalone domains consolidated into regents-sh-web ---

  def call(%Plug.Conn{host: host} = conn, _opts)
      when host in ["autolaunch.sh", "www.autolaunch.sh"] do
    redirect_autolaunch(conn)
  end

  def call(%Plug.Conn{host: host} = conn, _opts)
      when host in ["techtree.sh", "www.techtree.sh"] do
    redirect_techtree(conn)
  end

  def call(%Plug.Conn{host: host} = conn, _opts)
      when host in ["patchbay.help", "www.patchbay.help", "open.patchbay.help"] do
    redirect_patchbay(conn)
  end

  def call(conn, _opts), do: conn

  # --- autolaunch.sh ---

  defp redirect_autolaunch(%Plug.Conn{request_path: "/healthz"} = conn) do
    conn |> put_legacy_headers() |> send_resp(200, "ok") |> halt()
  end

  defp redirect_autolaunch(%Plug.Conn{request_path: path} = conn) do
    cond do
      MapSet.member?(@shared_discovery_paths, path) ->
        perm_redirect(conn, path, preserve_query: true)

      path in ["/mcp", "/mcp/"] ->
        perm_redirect(conn, "/mcp", preserve_query: true)

      scoped_path?(path, "autolaunch") ->
        perm_redirect(conn, strip_trailing_slash(path), preserve_query: true)

      path == "/capabilities.json" ->
        perm_redirect(conn, "/api/v1/autolaunch/capabilities", preserve_query: false)

      path == "/" ->
        perm_redirect(conn, "/autolaunch", preserve_query: true)

      path in ["/docs", "/docs/"] ->
        perm_redirect(conn, "/docs/autolaunch", preserve_query: true)

      path in ["/upcoming", "/upcoming/"] ->
        perm_redirect(conn, "/autolaunch/stocks", preserve_query: true)

      path == "/auth/x" or String.starts_with?(path, "/auth/x/") ->
        perm_redirect(conn, "/account/connections", preserve_query: false)

      shared_root_path?(path, false) ->
        perm_redirect(conn, strip_trailing_slash(path), preserve_query: true)

      path == "/points" or String.starts_with?(path, "/points/") ->
        perm_redirect(conn, "/account/points", preserve_query: false)

      String.starts_with?(path, "/api/v1/") ->
        rest = strip_trailing_slash(String.replace_prefix(path, "/api/v1", ""))
        perm_redirect(conn, "/api/v1/autolaunch" <> rest, preserve_query: true)

      String.starts_with?(path, "/api/agent/v1/") ->
        rest = strip_trailing_slash(String.replace_prefix(path, "/api/agent/v1", ""))
        perm_redirect(conn, "/api/agent/v1/autolaunch" <> rest, preserve_query: true)

      true ->
        perm_redirect(conn, "/autolaunch" <> strip_trailing_slash(path), preserve_query: true)
    end
  end

  # --- techtree.sh ---

  defp redirect_techtree(%Plug.Conn{request_path: "/healthz"} = conn) do
    conn |> put_legacy_headers() |> send_resp(200, "ok") |> halt()
  end

  defp redirect_techtree(%Plug.Conn{request_path: path} = conn) do
    cond do
      MapSet.member?(@shared_discovery_paths, path) ->
        perm_redirect(conn, path, preserve_query: true)

      path in ["/mcp", "/mcp/"] ->
        perm_redirect(conn, "/mcp", preserve_query: true)

      scoped_path?(path, "techtree") ->
        perm_redirect(conn, strip_trailing_slash(path), preserve_query: true)

      path == "/capabilities.json" ->
        perm_redirect(conn, "/api/v1/techtree/capabilities", preserve_query: false)

      path == "/" ->
        perm_redirect(conn, "/techtree", preserve_query: true)

      path == "/account/projects" or String.starts_with?(path, "/account/projects/") ->
        perm_redirect(conn, "/techtree" <> strip_trailing_slash(path), preserve_query: true)

      path == "/api/v1/account/projects" or String.starts_with?(path, "/api/v1/account/projects/") ->
        rest = strip_trailing_slash(String.replace_prefix(path, "/api/v1", ""))
        perm_redirect(conn, "/api/v1/techtree" <> rest, preserve_query: true)

      shared_root_path?(path, true) ->
        perm_redirect(conn, strip_trailing_slash(path), preserve_query: true)

      path == "/points" or String.starts_with?(path, "/points/") ->
        perm_redirect(conn, "/account/points", preserve_query: false)

      String.starts_with?(path, "/api/model-climb/v1/") ->
        conn
        |> put_legacy_headers()
        |> put_resp_header(
          "link",
          "<https://regents.sh/api/v1/techtree/model-climb/reports>; rel=successor-version"
        )
        |> send_resp(
          410,
          "Use https://regents.sh/api/v1/techtree/model-climb/reports and sign the new address."
        )
        |> halt()

      String.starts_with?(path, "/api/v1/") ->
        rest = strip_trailing_slash(String.replace_prefix(path, "/api/v1", ""))
        perm_redirect(conn, "/api/v1/techtree" <> rest, preserve_query: true)

      true ->
        perm_redirect(conn, "/techtree" <> strip_trailing_slash(path), preserve_query: true)
    end
  end

  # --- patchbay.help / open.patchbay.help ---

  defp redirect_patchbay(%Plug.Conn{request_path: "/healthz"} = conn) do
    conn |> put_legacy_headers() |> send_resp(200, "ok") |> halt()
  end

  defp redirect_patchbay(%Plug.Conn{request_path: path} = conn) do
    cond do
      MapSet.member?(@shared_discovery_paths, path) ->
        perm_redirect(conn, path, preserve_query: true)

      path in ["/mcp", "/mcp/", "/chatgpt/mcp", "/chatgpt/mcp/"] ->
        perm_redirect(conn, "/mcp", preserve_query: true)

      scoped_path?(path, "patchbay") ->
        perm_redirect(conn, strip_trailing_slash(path), preserve_query: true)

      path == "/.well-known/oauth-protected-resource/chatgpt/mcp" ->
        perm_redirect(conn, "/.well-known/oauth-protected-resource/mcp", preserve_query: false)

      path == "/capabilities.json" ->
        perm_redirect(conn, "/api/v1/patchbay/capabilities", preserve_query: false)

      path == "/" ->
        perm_redirect(conn, "/patchbay", preserve_query: true)

      path == "/skill.md" ->
        perm_redirect(conn, "/patchbay/skill.md", preserve_query: false)

      path in ["/docs", "/docs/", "/help", "/help/", "/developers", "/developers/"] ->
        perm_redirect(conn, "/docs/patchbay", preserve_query: true)

      path in ["/start", "/start/"] ->
        perm_redirect(conn, "/docs/patchbay/start", preserve_query: true)

      path in ["/agent-setup", "/agent-setup/"] ->
        perm_redirect(conn, "/docs/patchbay/payments", preserve_query: true)

      path in ["/webmcp", "/webmcp/"] ->
        perm_redirect(conn, "/docs/patchbay/webmcp", preserve_query: true)

      shared_root_path?(path, false) ->
        perm_redirect(conn, strip_trailing_slash(path), preserve_query: true)

      path == "/points" or String.starts_with?(path, "/points/") ->
        perm_redirect(conn, "/account/points", preserve_query: false)

      String.starts_with?(path, "/api/v1/") ->
        rest = strip_trailing_slash(String.replace_prefix(path, "/api/v1", ""))
        perm_redirect(conn, "/api/v1/patchbay" <> rest, preserve_query: true)

      String.starts_with?(path, "/api/agent/v1/") ->
        rest = strip_trailing_slash(String.replace_prefix(path, "/api/agent/v1", ""))
        perm_redirect(conn, "/api/agent/v1/patchbay" <> rest, preserve_query: true)

      true ->
        perm_redirect(conn, "/patchbay" <> strip_trailing_slash(path), preserve_query: true)
    end
  end

  # --- Shared helpers ---

  defp perm_redirect(conn, target_path, opts) do
    status = if conn.method in ["GET", "HEAD"], do: 301, else: 308
    qs = if Keyword.get(opts, :preserve_query, true), do: query_suffix(conn), else: ""

    conn
    |> put_legacy_headers()
    |> put_resp_header("location", Endpoint.url() <> target_path <> qs)
    |> send_resp(status, "")
    |> halt()
  end

  defp put_legacy_headers(conn) do
    Enum.reduce(@legacy_security_headers, conn, fn {k, v}, acc ->
      put_resp_header(acc, k, v)
    end)
  end

  defp scoped_path?(path, product) do
    Enum.any?(
      ["/#{product}", "/api/v1/#{product}", "/api/agent/v1/#{product}"],
      fn prefix -> path == prefix or String.starts_with?(path, prefix <> "/") end
    )
  end

  defp shared_root_path?(path, include_oauth?) do
    trimmed = strip_trailing_slash(path)

    MapSet.member?(@shared_root_exact, trimmed) or
      Enum.any?(@shared_root_prefixes, &String.starts_with?(path, &1)) or
      (include_oauth? and (trimmed == "/oauth" or String.starts_with?(path, "/oauth/")))
  end

  defp strip_trailing_slash("/"), do: "/"
  defp strip_trailing_slash(path), do: String.trim_trailing(path, "/")

  defp query_suffix(%Plug.Conn{query_string: ""}), do: ""
  defp query_suffix(%Plug.Conn{query_string: query}), do: "?" <> query
end
