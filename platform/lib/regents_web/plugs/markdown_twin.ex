defmodule RegentsWeb.Plugs.MarkdownTwin do
  @moduledoc """
  Serves .md aliases of the site's public documents. Existing file routes retain
  their own content, headers and access checks.
  """
  @behaviour Plug

  import Plug.Conn

  alias RegentsWeb.Plugs.LaunchGate
  alias RegentsWeb.{PublicDocuments, PublicResponse}

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(%Plug.Conn{method: method, request_path: path} = conn, _opts)
      when method in ["GET", "HEAD"] do
    with true <- String.ends_with?(path, ".md"),
         false <- file_route?(path, conn.host),
         canonical = canonical_path(path),
         true <- PublicDocuments.markdown_twin(canonical) == path,
         false <- PublicDocuments.private_route?(canonical),
         %{markdown: markdown} <- LaunchGate.document(canonical) do
      conn
      |> maybe_public_cors(canonical)
      |> PublicResponse.markdown_twin(canonical, markdown)
      |> halt()
    else
      _ -> conn
    end
  end

  def call(conn, _opts), do: conn

  defp maybe_public_cors(conn, "/docs/" <> _rest),
    do: put_resp_header(conn, "access-control-allow-origin", "*")

  defp maybe_public_cors(conn, _canonical), do: conn

  defp canonical_path(path) do
    if String.ends_with?(path, "/agents/index.md"),
      do: String.replace_suffix(path, "/index.md", ""),
      else: String.replace_suffix(path, ".md", "")
  end

  defp file_route?(path, host) do
    case Phoenix.Router.route_info(RegentsWeb.Router, "GET", path, host) do
      %{route: route} -> String.ends_with?(route, ".md")
      :error -> false
    end
  end
end
