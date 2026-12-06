defmodule RegentsWeb.Keyfleet.PublicPagesController do
  @moduledoc """
  Keyfleet's public discovery and contract endpoints: `/keyfleet/llms.txt`,
  `/keyfleet/agents.md`, `/keyfleet/help`, `/keyfleet/capabilities.json`,
  `/keyfleet/openapi.json`, `/keyfleet/api-contract.openapiv3.yaml`, and legacy
  `/keyfleet/oauth/*` cutover redirects (`/keyfleet/mcp` is handled by
  `RegentsWeb.CutoverRedirectController`); no account or database reads.
  """
  use RegentsWeb, :controller

  alias Regents.Keyfleet.Capabilities
  alias RegentsWeb.Keyfleet.PublicDocuments

  def llms(conn, _params) do
    body =
      PublicDocuments.llms() <> "\n" <> RegentsWeb.PublicDocuments.product_playbook("keyfleet")

    conn |> cached(body) |> put_resp_content_type("text/plain") |> send_resp(200, body)
  end

  def agents(conn, _params) do
    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_content_type("text/markdown")
    |> send_resp(200, PublicDocuments.agents())
  end

  def help(conn, _params) do
    body = PublicDocuments.help()
    conn |> cached(body) |> put_resp_content_type("text/markdown") |> send_resp(200, body)
  end

  def capabilities(conn, _params) do
    body =
      Capabilities.manifest()
      |> Map.put("build", Application.fetch_env!(:regents, :build))
      |> Map.put("versions", Capabilities.versions())
      |> Jason.encode!()

    conn |> cached(body) |> put_resp_content_type("application/json") |> send_resp(200, body)
  end

  def openapi(conn, _params) do
    body = Jason.encode!(PublicDocuments.openapi())
    conn |> cached(body) |> put_resp_content_type("application/json") |> send_resp(200, body)
  end

  # Static YAML contract committed in priv/keyfleet/public; Sobelow cannot verify
  # non-HTML content types on send_resp.
  # sobelow_skip ["XSS.SendResp"]
  def api_contract(conn, _params) do
    body = PublicDocuments.api_contract()
    conn |> cached(body) |> put_resp_content_type("application/yaml") |> send_resp(200, body)
  end

  def about_json(conn, _params) do
    %{markdown: markdown} = PublicDocuments.document("/keyfleet/about")
    page = PublicDocuments.page(:about)
    body = Jason.encode!(%{title: page[:page_title], markdown: markdown})
    conn |> cached(body) |> put_resp_content_type("application/json") |> send_resp(200, body)
  end

  def docs_json(conn, _params) do
    markdown = RegentsWeb.PublicDocuments.strip_excerpt_markers(PublicDocuments.docs_source())
    page = PublicDocuments.page(:docs)
    body = Jason.encode!(%{title: page[:page_title], markdown: markdown})
    conn |> cached(body) |> put_resp_content_type("application/json") |> send_resp(200, body)
  end

  @doc "Permanent `301` redirect retiring the `/keyfleet/docs` monolith in favor of `/docs/keyfleet`."
  def redirect_docs(conn, _params), do: permanent_redirect(conn, "/docs/keyfleet")

  @doc "Permanent `301` redirect deduplicating `/keyfleet/skills` onto `/keyfleet/automations`."
  def redirect_skills(conn, _params), do: permanent_redirect(conn, "/keyfleet/automations")

  @doc "Permanent `301` redirect from `/keyfleet/regents-club` to the canonical Regents Club fleet URL."
  def redirect_regents_club(conn, _params),
    do: permanent_redirect(conn, "/keyfleet/app/fleets/regents_club")

  @doc "Permanent redirect for legacy `keyfleet.ai/oauth/*` cutover requests."
  def redirect_oauth(conn, %{"rest" => segments}) when is_list(segments) do
    target =
      case segments do
        ["register"] -> ~p"/oauth/register"
        ["token"] -> ~p"/oauth/token"
        ["revoke"] -> ~p"/oauth/revoke"
        ["authorize"] -> ~p"/oauth/authorize"
        ["connections"] -> ~p"/oauth/connections"
        ["connections", "revoke"] -> ~p"/oauth/connections/revoke"
        _other -> ~p"/oauth/authorize"
      end

    location = if conn.query_string == "", do: target, else: target <> "?" <> conn.query_string

    conn
    |> put_resp_header("location", location)
    |> send_resp(308, "")
  end

  @doc "Permanent `308` redirect for legacy `keyfleet.ai/.well-known/oauth-protected-resource*` cutover requests."
  def redirect_oauth_protected_resource(conn, _params) do
    target = "/.well-known/oauth-protected-resource/mcp/keyfleet"
    location = if conn.query_string == "", do: target, else: target <> "?" <> conn.query_string

    conn
    |> put_resp_header("location", location)
    |> send_resp(308, "")
  end

  @doc "Permanent `308` redirect for legacy `keyfleet.ai/.well-known/oauth-authorization-server` cutover requests."
  def redirect_oauth_authorization_server(conn, _params) do
    target = "/.well-known/oauth-authorization-server"
    location = if conn.query_string == "", do: target, else: target <> "?" <> conn.query_string

    conn
    |> put_resp_header("location", location)
    |> send_resp(308, "")
  end

  defp permanent_redirect(conn, target) do
    location = if conn.query_string == "", do: target, else: target <> "?" <> conn.query_string

    conn
    |> put_resp_header("location", location)
    |> send_resp(:moved_permanently, "")
  end

  # These documents change only with a release: a sha256 ETag of the body and a
  # five-minute public cache, as `RegentsWeb.Keyfleet.AgentFilesController` sends.
  defp cached(conn, body) do
    conn
    |> put_resp_header("etag", ~s("#{Base.encode16(:crypto.hash(:sha256, body), case: :lower)}"))
    |> put_resp_header("cache-control", "public, max-age=300")
    |> put_resp_header("access-control-allow-origin", "*")
  end
end
