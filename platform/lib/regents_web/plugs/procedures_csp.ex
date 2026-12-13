defmodule RegentsWeb.Plugs.ProceduresCsp do
  @moduledoc """
  Overrides `content-security-policy` on `/techtree/procedures` so the page can
  frame its own same-origin PDF while keeping the Techtree browser pipeline's
  secure defaults intact.
  """

  @behaviour Plug

  import Plug.Conn, only: [put_resp_header: 3]

  alias RegentsWeb.ContentSecurityPolicy

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts) do
    put_resp_header(conn, "content-security-policy", ContentSecurityPolicy.procedures())
  end
end
