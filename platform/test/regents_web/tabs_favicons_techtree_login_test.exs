defmodule RegentsWeb.TabsFaviconsTechtreeLoginTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest
  import Plug.Conn
  import Plug.Test

  alias Regents.Account.AccessContext.AccountControl
  alias RegentsWeb.{Endpoint, MarketingProductLive, PublicDocuments, TabBadge}

  @favicon_dir Path.expand("../../priv/static/images/favicons", __DIR__)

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

  defp call_get(path) do
    octet = rem(System.unique_integer([:positive]), 250) + 1

    %{conn(:get, path) | remote_ip: {10, 241, 9, octet}}
    |> put_req_header("accept", "text/html")
    |> Endpoint.call(Endpoint.init([]))
  end

  describe "colored product favicons" do
    test "all 7 Regents-hosted product favicons ship unique SVG, PNG, and ICO crown tiles matching the Products menu" do
      expected_tiles = %{
        "regents" => {"#E5E3D2", "#161616"},
        "cloak" => {"#A97BF0", "#161616"},
        "ios" => {"#A97BF0", "#FFFFFF"},
        "techtree" => {"#2FA866", "#0F1B14"},
        "patchbay" => {"#9BB4FF", "#142247"},
        "autolaunch" => {"#FF5B19", "#FFFFFF"},
        "keyfleet" => {"#FF5B19", "#161616"}
      }

      tiles_seen =
        for {slug, {bg, mark}} <- expected_tiles do
          svg_path = Path.join(@favicon_dir, "#{slug}.svg")
          png_path = Path.join(@favicon_dir, "#{slug}-32.png")
          ico_path = Path.join(@favicon_dir, "#{slug}.ico")

          assert File.exists?(svg_path), "missing #{svg_path}"
          assert File.exists?(png_path), "missing #{png_path}"
          assert File.exists?(ico_path), "missing #{ico_path}"
          assert File.stat!(png_path).size > 100
          assert File.stat!(ico_path).size > 100

          svg = File.read!(svg_path)
          assert svg =~ ~s(rx="72" fill="#{bg}")
          assert svg =~ ~s(<g fill="#{mark}">)
          assert svg =~ ~s(<rect x="76.8" y="150.4" width="64" height="64"/>)
          {bg, mark}
        end

      assert length(Enum.uniq(tiles_seen)) == 7
    end

    test "maps routes and site_product to the exact product favicon" do
      assert PublicDocuments.favicon_product("regents", "/") == "regents"
      assert PublicDocuments.favicon_product("regents", "/app") == "regents"
      assert PublicDocuments.favicon_product("regents", "/mobile") == "ios"
      assert PublicDocuments.favicon_product("ios", "/mobile") == "ios"
      assert PublicDocuments.favicon_product("regents", "/ios") == "ios"
      assert PublicDocuments.favicon_product("regents", "/docs/iphone") == "ios"
      assert PublicDocuments.favicon_product("cloak", "/cloak") == "cloak"
      assert PublicDocuments.favicon_product("cloak", "/cloak/download") == "cloak"
      assert PublicDocuments.favicon_product("regents", "/docs/cloak") == "cloak"
      assert PublicDocuments.favicon_product("techtree", "/techtree") == "techtree"
      assert PublicDocuments.favicon_product("techtree", "/techtree/app") == "techtree"
      assert PublicDocuments.favicon_product("patchbay", "/patchbay") == "patchbay"
      assert PublicDocuments.favicon_product("patchbay", "/patchbay/app") == "patchbay"
      assert PublicDocuments.favicon_product("autolaunch", "/autolaunch") == "autolaunch"
      assert PublicDocuments.favicon_product("autolaunch", "/autolaunch/app") == "autolaunch"
      assert PublicDocuments.favicon_product("keyfleet", "/keyfleet") == "keyfleet"
      assert PublicDocuments.favicon_product("keyfleet", "/keyfleet/app") == "keyfleet"
    end
  end

  describe "marketing and app browser tab titles" do
    @route_expectations [
      {"/", "Regents", "regents"},
      {"/app", "Regents · Overview", "regents"},
      {"/mobile", "Regents · Mobile", "ios"},
      {"/cloak", "Cloak", "cloak"},
      {"/cloak/download", "Cloak · Download", "cloak"},
      {"/techtree", "Techtree", "techtree"},
      {"/techtree/app", "Techtree · App", "techtree"},
      {"/keyfleet", "Keyfleet", "keyfleet"},
      {"/keyfleet/app", "Keyfleet · App", "keyfleet"},
      {"/patchbay", "Patchbay", "patchbay"},
      {"/patchbay/app", "Patchbay · App", "patchbay"},
      {"/autolaunch", "Autolaunch", "autolaunch"},
      {"/autolaunch/stocks", "Autolaunch · Stocks", "autolaunch"}
    ]

    for {path, expected_title, expected_favicon} <- @route_expectations do
      test "GET #{path} renders title #{inspect(expected_title)} and #{expected_favicon} favicon" do
        conn = call_get(unquote(path))
        assert conn.status == 200
        doc = Floki.parse_document!(conn.resp_body)

        assert Floki.text(Floki.find(doc, "title")) == unquote(expected_title)

        icon_hrefs = Floki.attribute(doc, ~s(link[rel="icon"]), "href")

        assert Enum.any?(
                 icon_hrefs,
                 &String.contains?(&1, "/images/favicons/#{unquote(expected_favicon)}.svg")
               )

        assert Enum.any?(
                 icon_hrefs,
                 &String.contains?(&1, "/images/favicons/#{unquote(expected_favicon)}-32.png")
               )

        assert Enum.any?(
                 icon_hrefs,
                 &String.contains?(&1, "/images/favicons/#{unquote(expected_favicon)}.ico")
               )
      end
    end

    test "homepage preserves the on-page Local AI. Cloud power. Private money. hero headline" do
      conn = call_get("/")
      assert conn.status == 200
      assert conn.resp_body =~ "Local AI. Cloud power. Private money."
    end

    test "/autolaunch/app resolves to Autolaunch · App with autolaunch favicon" do
      [page_title: title, page_description: desc] =
        RegentsWeb.Autolaunch.PublicDocuments.page("/autolaunch/app")

      assert title == "App"
      meta = PublicDocuments.metadata("/autolaunch/app", title, desc)
      assert meta.title == "Autolaunch · App"
      assert meta.prefix == "Autolaunch · "
      assert PublicDocuments.favicon_product("autolaunch", "/autolaunch/app") == "autolaunch"
    end
  end

  describe "/techtree Account Login CTA" do
    test "GET /techtree includes an Account Login CTA wired to Privy sign-in when signed out" do
      conn = call_get("/techtree")
      assert conn.status == 200
      doc = Floki.parse_document!(conn.resp_body)

      [button] = Floki.find(doc, "#techtree-account-login")
      assert String.trim(Floki.text(button)) == "Account Login"
      assert Floki.attribute(button, "data-account-target") == ["sign-in"]
      assert Floki.find(doc, "#account-auth-status") != []
    end

    test "renders signed-in account pill linking to /techtree/account/orders" do
      {:ok, socket} =
        MarketingProductLive.mount(
          %{},
          %{"client_tag" => "test"},
          %Phoenix.LiveView.Socket{assigns: %{__changed__: %{}, live_action: :techtree}}
        )

      signed_in_control = %AccountControl{
        kind: :signed_in,
        label: "sean.regent.eth",
        wallet: "0x1111111111111111111111111111111111111111",
        profile_path: "/account"
      }

      html =
        render_component(
          &MarketingProductLive.render/1,
          Map.put(socket.assigns, :account_control, signed_in_control)
        )

      doc = Floki.parse_document!(html)
      [link] = Floki.find(doc, "#techtree-account-orders")
      assert String.trim(Floki.text(link)) == "sean.regent.eth"
      assert Floki.attribute(link, "href") == ["/techtree/account/orders"]
      assert Floki.attribute(link, "data-account-target") == ["profile"]
    end
  end

  describe "TabBadge LiveView push helpers" do
    test "pushes tab_unread and tab_notify events only when connected" do
      disconnected = %Phoenix.LiveView.Socket{}
      assert TabBadge.set_unread(disconnected, 3) == disconnected
      assert TabBadge.notify(disconnected, reason: "room_message") == disconnected

      connected = %Phoenix.LiveView.Socket{transport_pid: self()}

      updated =
        connected
        |> TabBadge.set_unread(2)
        |> TabBadge.notify(delta: 1, reason: "order_updated")

      events = updated.private.live_temp[:push_events]
      assert ["tab_unread", %{count: 2}] in events
      assert ["tab_notify", %{delta: 1, reason: "order_updated"}] in events
    end
  end
end
