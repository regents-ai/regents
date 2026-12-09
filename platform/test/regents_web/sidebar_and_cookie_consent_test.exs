defmodule RegentsWeb.SidebarAndCookieConsentTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest
  import Plug.Conn
  import Plug.Test

  alias RegentsWeb.Components.CookieConsent
  alias RegentsWeb.CookieConsentController
  alias RegentsWeb.Plugs.{BrowserPreferences, Theme}
  alias RegentsWeb.VisitLog

  describe "BrowserPreferences and Theme plugs" do
    test "defaults sidebar to expanded and consent to undecided when no cookies are sent" do
      conn =
        conn(:get, "/app")
        |> BrowserPreferences.call(BrowserPreferences.init([]))

      assert conn.assigns.cookie_consent == nil
      assert conn.assigns.sidebar_collapsed == false
    end

    test "honours saved regent_sidebar=collapsed cookie when consent is accepted or undecided" do
      for consent <- [nil, "accepted"] do
        cookie_header =
          if consent,
            do: "regent_cookie_consent=#{consent}; regent_sidebar=collapsed",
            else: "regent_sidebar=collapsed"

        conn =
          conn(:get, "/app")
          |> put_req_header("cookie", cookie_header)
          |> BrowserPreferences.call(BrowserPreferences.init([]))

        assert conn.assigns.sidebar_collapsed == true
      end
    end

    test "falls back to expanded sidebar and nil theme when optional cookies are rejected" do
      conn =
        conn(:get, "/app")
        |> put_req_header(
          "cookie",
          "regent_cookie_consent=rejected; regent_sidebar=collapsed; regent_theme=light"
        )
        |> Theme.call(Theme.init([]))
        |> BrowserPreferences.call(BrowserPreferences.init([]))

      assert conn.assigns.cookie_consent == "rejected"
      assert conn.assigns.sidebar_collapsed == false
      assert conn.assigns.theme == nil
    end

    test "ignores arbitrary or malformed sidebar and consent cookie values" do
      conn =
        conn(:get, "/app")
        |> put_req_header(
          "cookie",
          "regent_cookie_consent=maybe; regent_sidebar=invalid"
        )
        |> BrowserPreferences.call(BrowserPreferences.init([]))

      assert conn.assigns.cookie_consent == nil
      assert conn.assigns.sidebar_collapsed == false
    end
  end

  describe "VisitLog cookie rejection enforcement" do
    test "does not set _visit cookie and expires existing _visit when consent is rejected" do
      conn =
        conn(:get, "/app")
        |> put_req_header("accept", "text/html")
        |> put_req_header(
          "cookie",
          "regent_cookie_consent=rejected; _visit=abc1234567890123456789"
        )
        |> VisitLog.call(VisitLog.init([]))

      assert conn.assigns.visit == nil
      assert conn.assigns.gpc == true
      assert conn.resp_cookies["_visit"].max_age == 0
    end
  end

  describe "CookieConsentController" do
    test "stores accepted decision without deleting optional cookies" do
      conn =
        %{conn(:post, "/cookie-consent") | params: %{"decision" => "accepted"}}
        |> CookieConsentController.call(CookieConsentController.init(:create))

      assert conn.status == 204
      assert conn.resp_cookies["regent_cookie_consent"].value == "accepted"
      refute Map.has_key?(conn.resp_cookies, "_visit")
      refute Map.has_key?(conn.resp_cookies, "regent_sidebar")
    end

    test "stores rejected decision and clears optional cookies including _visit" do
      conn =
        %{conn(:post, "/cookie-consent") | params: %{"decision" => "rejected"}}
        |> CookieConsentController.call(CookieConsentController.init(:create))

      assert conn.status == 204
      assert conn.resp_cookies["regent_cookie_consent"].value == "rejected"
      assert conn.resp_cookies["_visit"].max_age == 0
      assert conn.resp_cookies["regent_sidebar"].max_age == 0
      assert conn.resp_cookies["regent_theme"].max_age == 0
    end

    test "returns 400 on invalid decision payload" do
      conn =
        %{conn(:post, "/cookie-consent") | params: %{"decision" => "bogus"}}
        |> CookieConsentController.call(CookieConsentController.init(:create))

      assert conn.status == 400
      assert %{"error" => %{"code" => "invalid_cookie_consent"}} = Jason.decode!(conn.resp_body)
    end
  end

  describe "CookieConsent.banner/1 component" do
    test "renders visible dialog when undecided and hidden when already decided" do
      undecided = render_component(&CookieConsent.banner/1, %{consent: nil})
      assert undecided =~ ~s(id="cookie-consent-modal")
      assert undecided =~ ~s(data-cookie-consent-action="accepted")
      assert undecided =~ ~s(data-cookie-consent-action="rejected")
      assert undecided =~ ~s(href="/privacy")
      refute undecided =~ " hidden"

      accepted = render_component(&CookieConsent.banner/1, %{consent: "accepted"})
      assert accepted =~ ~s(data-cookie-consent-state="accepted")
      assert accepted =~ "hidden"
    end
  end

  describe "Sidebar CSS structural invariants" do
    test "locks collapsed width and label hiding together on body.workspace-page.workspace-collapsed" do
      css = File.read!("assets/css/components/app_sidebar.css")
      assert css =~ "body.workspace-page.workspace-collapsed"
      assert css =~ ":is(body.workspace-page.workspace-collapsed .workspace-bar"
      assert css =~ "overflow-x: hidden;"
    end
  end
end
