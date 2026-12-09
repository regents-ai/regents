defmodule RegentsWeb.Plugs.BrowserPreferences do
  @moduledoc """
  Reads lightweight first-party browser preference cookies so the first server
  render already honours them with no layout flash:

  - `regent_cookie_consent`: `"accepted"`, `"rejected"`, or `nil` (undecided).
  - `regent_sidebar`: `"collapsed"` or `"expanded"` (defaults to expanded when
    absent, invalid, or when optional cookies are rejected).
  """

  @behaviour Plug

  import Plug.Conn

  @consent_cookie "regent_cookie_consent"
  @sidebar_cookie "regent_sidebar"

  @doc "Cookie name storing the visitor's cookie consent choice."
  def consent_cookie, do: @consent_cookie

  @doc "Cookie name storing the visitor's workspace sidebar state."
  def sidebar_cookie, do: @sidebar_cookie

  @doc "Whether the visitor explicitly rejected optional cookies."
  def rejected?(%Plug.Conn{} = conn) do
    conn = fetch_cookies(conn)
    conn.req_cookies[@consent_cookie] == "rejected"
  end

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(conn, _opts) do
    conn = fetch_cookies(conn)
    consent = parse_consent(conn.req_cookies[@consent_cookie])

    sidebar_collapsed? =
      consent != "rejected" and conn.req_cookies[@sidebar_cookie] == "collapsed"

    conn
    |> assign(:cookie_consent, consent)
    |> assign(:sidebar_collapsed, sidebar_collapsed?)
  end

  defp parse_consent(value) when value in ["accepted", "rejected"], do: value
  defp parse_consent(_value), do: nil
end
