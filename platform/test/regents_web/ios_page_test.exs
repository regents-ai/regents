defmodule RegentsWeb.IosPageTest do
  use ExUnit.Case, async: false

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import Plug.Conn

  @endpoint RegentsWeb.Endpoint

  alias RegentsWeb.{Endpoint, Ios, MarketingProductLive, PublicDocuments}
  alias RegentsWeb.Ios.IosLive

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)

    children =
      if(Process.whereis(Regents.PubSub), do: [], else: [{Phoenix.PubSub, name: Regents.PubSub}]) ++
        if(Process.whereis(Regents.RateLimiter), do: [], else: [Regents.RateLimiter]) ++
        if(Process.whereis(RegentsWeb.Endpoint),
          do: [],
          else: [{RegentsWeb.Endpoint, server: false}]
        )

    case children do
      [] ->
        :ok

      list ->
        {:ok, sup} = Supervisor.start_link(list, strategy: :one_for_one)

        on_exit(fn ->
          try do
            if Process.alive?(sup), do: Supervisor.stop(sup)
          catch
            :exit, _ -> :ok
          end
        end)

        :ok
    end
  end

  describe "GET /mobile HTTP & LiveView mount (and 301 /ios redirect)" do
    test "GET /ios permanently redirects (301) to /mobile and /ios.md redirects to /mobile.md" do
      conn =
        build_conn()
        |> put_req_header("accept", "text/html")
        |> get("/ios")

      assert conn.status == 301
      assert get_resp_header(conn, "location") == ["/mobile"]

      md_conn =
        build_conn()
        |> put_req_header("accept", "text/markdown")
        |> get("/ios.md")

      assert md_conn.status == 301
      assert get_resp_header(md_conn, "location") == ["/mobile.md"]
    end

    test "GET /mobile returns 200 HTML with all 7 sections, iOS TestFlight, and Android alpha direct download" do
      conn =
        build_conn()
        |> put_req_header("accept", "text/html")
        |> get("/mobile")

      assert conn.status == 200
      body = conn.resp_body

      # Core heading, iOS TestFlight & Android Alpha direct download
      assert body =~ ~s(id="ios-page")
      assert body =~ ~s(id="ios-hero-heading")
      assert body =~ "Meet Regents Mobile."
      assert body =~ "Private AI, Base USDC, and Cloak Desktop in your pocket."
      assert body =~ "Android — Alpha testing: direct download"
      assert body =~ ~s(id="mobile-hero-android-cta")
      assert body =~ ~s(id="mobile-cta-android-link")
      assert body =~ Ios.android_release().apk_url
      assert body =~ "Public TestFlight 24 (Approved)"
      assert body =~ Ios.latest_release().version
      assert body =~ "Cloak Desktop Companion"
      assert body =~ "RAILGUN"
      assert body =~ "Darkbloom"
      assert body =~ "Antseed"

      # Exact hook mount points coordinated with vgpu 0.6.0 & animejs 5.0.0 layer
      assert body =~ ~s(phx-hook="IosSplashInteractive")
      assert body =~ ~s(phx-hook="IosHeroShader")
      assert body =~ ~s(phx-hook="IosMatrixShader")
      assert body =~ ~s(data-ios-shader-variant="companion")
      assert body =~ ~s(data-ios-shader-variant="phone")
      assert body =~ ~s(data-ios-shader-variant="matrix")
      assert body =~ ~s(data-ios-shader-variant="sheen")
      assert body =~ ~s(class="ios-shader-canvas" phx-update="ignore")

      # Interactive phone twin, slide-to-sign, 6 accordion items, 4 surfaces, 4 security layers, motion toggle
      for tab <- ~w(wallet chat agents requests) do
        assert body =~ ~s(data-ios-phone-tab="#{tab}")
        assert body =~ ~s(data-ios-phone-panel="#{tab}")
      end

      assert body =~ "data-ios-slide-demo"
      assert body =~ "data-ios-slide-thumb"

      for idx <- 0..5 do
        assert body =~ ~s(data-ios-accordion-item="#{idx}")
        assert body =~ ~s(data-ios-accordion-trigger="#{idx}")
        assert body =~ ~s(data-ios-accordion-stage="#{idx}")
      end

      for surface <- ~w(iphone island widgets mac) do
        assert body =~ ~s(data-ios-surface-tab="#{surface}")
        assert body =~ ~s(data-ios-surface-panel="#{surface}")
      end

      assert body =~ "data-ios-stack-stage"

      for idx <- 0..3 do
        assert body =~ ~s(data-ios-stack-layer="#{idx}")
      end

      assert body =~ "data-ios-motion-toggle"
      assert body =~ "Try Regents Mobile on iOS &amp; Android"
      assert body =~ ~s(href="/changelog/ios")
      assert body =~ ~s(href="/cloak/guides/install-android")
      assert body =~ ~s(href="/docs/iphone")
      assert body =~ ~s(href="/cloak")
    end

    test "MarketingProductLive mounts :ios cleanly and validates TestFlight invite form input" do
      socket = %Phoenix.LiveView.Socket{
        endpoint: Endpoint,
        assigns: %{__changed__: %{}, live_action: :ios}
      }

      {:ok, mounted} =
        MarketingProductLive.mount(%{}, %{"client_tag" => "ios-page-test"}, socket)

      assert mounted.assigns.product == :ios
      assert mounted.assigns.ios_testflight_url == Ios.testflight_url()
      assert mounted.assigns.ios_latest_release.version == Ios.latest_release().version
      assert mounted.assigns.subscribe_status == :idle

      html = mounted.assigns |> MarketingProductLive.render() |> rendered_to_string()
      assert html =~ ~s(id="marketing-ios")
      assert html =~ ~s(id="ios-testflight-form")
      assert html =~ ~s(id="ios-cta-testflight-link")

      # Submitting a malformed email returns a clear validation error without crashing
      {:noreply, updated} =
        MarketingProductLive.handle_event(
          "subscribe_ios_testflight",
          %{"email" => "not-an-email"},
          mounted
        )

      assert updated.assigns.subscribe_status == :idle
      assert updated.assigns.subscribe_error =~ "Enter a valid email address"

      updated_html = updated.assigns |> MarketingProductLive.render() |> rendered_to_string()
      assert updated_html =~ ~s(id="ios-invite-error")
      assert updated_html =~ "Enter a valid email address"
    end

    test "IosLive.page/1 renders subscribed confirmation state cleanly" do
      html =
        render_component(&IosLive.page/1,
          testflight_url: Ios.testflight_url(),
          direct_testflight?: false,
          latest_release: Ios.latest_release(),
          subscribe_status: :subscribed,
          subscribe_error: nil,
          subscribe_email: ""
        )

      assert html =~ ~s(id="ios-invite-confirmed")
      refute html =~ ~s(id="ios-testflight-form")
    end

    test "LaunchGate keeps /mobile publicly readable when app_surfaces is false" do
      original = Application.get_env(:regents, :app_surfaces)
      Application.put_env(:regents, :app_surfaces, false)

      on_exit(fn ->
        if is_nil(original),
          do: Application.delete_env(:regents, :app_surfaces),
          else: Application.put_env(:regents, :app_surfaces, original)
      end)

      conn =
        Plug.Test.conn(:get, "/mobile")
        |> put_req_header("accept", "text/html")
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 200
      assert conn.resp_body =~ "Meet Regents Mobile."
    end
  end

  describe "TestFlight URL resolution" do
    test "falls back to Apple TestFlight App Store URL when unset or invalid, and uses IOS_TESTFLIGHT_URL when valid HTTPS" do
      prev_env = System.get_env("IOS_TESTFLIGHT_URL")
      prev_cfg = Application.get_env(:regents, :ios_testflight_url)

      on_exit(fn ->
        if is_nil(prev_env),
          do: System.delete_env("IOS_TESTFLIGHT_URL"),
          else: System.put_env("IOS_TESTFLIGHT_URL", prev_env)

        if is_nil(prev_cfg),
          do: Application.delete_env(:regents, :ios_testflight_url),
          else: Application.put_env(:regents, :ios_testflight_url, prev_cfg)
      end)

      System.delete_env("IOS_TESTFLIGHT_URL")
      Application.delete_env(:regents, :ios_testflight_url)

      assert Ios.testflight_url() == "https://apps.apple.com/app/testflight/id899247664"
      refute Ios.direct_testflight_invite?()

      # Non-HTTPS value is safely ignored
      System.put_env("IOS_TESTFLIGHT_URL", "javascript:alert(1)")
      assert Ios.testflight_url() == "https://apps.apple.com/app/testflight/id899247664"
      refute Ios.direct_testflight_invite?()

      # Valid HTTPS invite link is surfaced directly
      invite = "https://testflight.apple.com/join/RegentsBeta18"
      System.put_env("IOS_TESTFLIGHT_URL", invite)
      assert Ios.testflight_url() == invite
      assert Ios.direct_testflight_invite?()

      html =
        render_component(&IosLive.page/1,
          testflight_url: invite,
          direct_testflight?: true,
          latest_release: Ios.latest_release(),
          subscribe_status: :idle,
          subscribe_error: nil,
          subscribe_email: ""
        )

      assert html =~ ~s(href="#{invite}")
      assert html =~ "Join TestFlight"
    end
  end

  describe "Markdown mirror, SEO, OG, sitemap, and SoftwareApplication JSON-LD" do
    test "GET /mobile with Accept: text/markdown serves canonical Markdown parity with Vary: Accept" do
      conn =
        Plug.Test.conn(:get, "/mobile")
        |> put_req_header("accept", "text/markdown")
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 200
      assert [ct | _] = get_resp_header(conn, "content-type")
      assert String.starts_with?(ct, "text/markdown")

      assert conn
             |> get_resp_header("vary")
             |> Enum.any?(&String.contains?(String.downcase(&1), "accept"))

      assert conn.resp_body =~ "# Meet Regents Mobile."
      assert conn.resp_body =~ "Android — Alpha testing: direct download"
      assert conn.resp_body =~ Ios.android_release().apk_url
      assert conn.resp_body =~ "Inkling 2 Mini"
      assert conn.resp_body =~ "Coinbase App2App"
      assert conn.resp_body =~ Ios.latest_release().version

      meta = PublicDocuments.metadata("/mobile", "Regents Mobile", "Test")
      assert meta.markdown? == true
    end

    test "emits SoftwareApplication JSON-LD for iOS & Android, OG metadata, and /mobile sitemap entry" do
      sd = Ios.structured_data()
      software = Enum.find(sd["@graph"], &(&1["@type"] == "SoftwareApplication"))

      assert software != nil
      assert software["name"] == "Regents Mobile"
      assert software["operatingSystem"] == "iOS 18.0 or later, Android 9.0 or later"
      assert software["softwareVersion"] == Ios.latest_release().version
      assert software["offers"]["price"] == "0"
      assert software["url"] =~ "/mobile"

      conn =
        build_conn()
        |> put_req_header("accept", "text/html")
        |> get("/mobile")

      assert conn.status == 200
      assert conn.resp_body =~ ~s("@type":"SoftwareApplication")
      assert conn.resp_body =~ "Regents Mobile"
      assert conn.resp_body =~ ~s(rel="alternate" type="text/markdown")
      assert conn.resp_body =~ ~s(property="og:title")

      assert conn.resp_body =~
               ~r/property="og:image"[^>]*content="[^"]*\/images\/share\/ios[^"]*\.jpg"/

      assert conn.resp_body =~ ~s(property="og:image:width" content="1200")
      assert conn.resp_body =~ ~s(property="og:image:height" content="630")

      sitemap = PublicDocuments.sitemap()
      assert sitemap =~ "/mobile</loc>"
      refute sitemap =~ ~r|<loc>https?://[^/]+/ios</loc>|
    end

    test "contains zero forbidden words across HTML, Markdown, JSON-LD, and CSS" do
      html =
        render_component(&IosLive.page/1,
          testflight_url: Ios.testflight_url(),
          direct_testflight?: false,
          latest_release: Ios.latest_release(),
          subscribe_status: :idle,
          subscribe_error: nil,
          subscribe_email: ""
        )

      css = File.read!(Path.expand("../../assets/css/pages/ios.css", __DIR__))
      json_ld = Jason.encode!(Ios.structured_data())
      md = Ios.markdown()

      banned_a = Enum.join(["spot", "ify"])
      banned_b = Enum.join(["wrap", "ped"])

      for {label, content} <- [html: html, md: md, json_ld: json_ld, css: css] do
        down = String.downcase(content)

        refute String.contains?(down, banned_a),
               "forbidden term found in #{label}"

        refute String.contains?(down, banned_b),
               "forbidden term found in #{label}"
      end
    end
  end
end
