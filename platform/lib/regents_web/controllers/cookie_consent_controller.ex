defmodule RegentsWeb.CookieConsentController do
  @moduledoc """
  Records the visitor's cookie consent choice (`accepted` or `rejected`) and,
  when rejected, clears optional first-party cookies including the HttpOnly
  `_visit` session grouping cookie.
  """

  use RegentsWeb, :controller

  alias RegentsWeb.Plugs.BrowserPreferences

  @max_age 60 * 60 * 24 * 365
  @optional_cookies ["_visit", BrowserPreferences.sidebar_cookie(), "regent_theme"]

  def create(conn, %{"decision" => decision}) when decision in ["accepted", "rejected"] do
    conn =
      conn
      |> put_resp_header("cache-control", "private, no-store")
      |> put_resp_cookie(BrowserPreferences.consent_cookie(), decision,
        max_age: @max_age,
        path: "/",
        same_site: "Lax",
        http_only: false,
        secure: conn.scheme == :https
      )
      |> maybe_clear_optional_cookies(decision)

    send_resp(conn, :no_content, "")
  end

  def create(conn, _params) do
    conn
    |> put_resp_header("cache-control", "private, no-store")
    |> put_status(:bad_request)
    |> json(%{
      error: %{
        code: "invalid_cookie_consent",
        message: "Choose accepted or rejected for cookie preferences.",
        hint: "Send {\"decision\": \"accepted\"} or {\"decision\": \"rejected\"}."
      }
    })
  end

  defp maybe_clear_optional_cookies(conn, "rejected") do
    Enum.reduce(@optional_cookies, conn, fn name, acc ->
      delete_resp_cookie(acc, name, path: "/")
    end)
  end

  defp maybe_clear_optional_cookies(conn, _decision), do: conn
end
