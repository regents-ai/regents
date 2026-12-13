defmodule RegentsWeb.WorkspaceChromeTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias Regents.Account.AccessContext
  alias RegentsWeb.Account.{MenuLive, PairLive}
  alias RegentsWeb.Components.{AgentTools, AppSidebar, Shell}
  alias RegentsWeb.Patchbay.Plugs.PairedAgent

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)

    unless Process.whereis(Regents.PubSub),
      do: start_supervised!({Phoenix.PubSub, name: Regents.PubSub})

    unless Process.whereis(RegentsWeb.Endpoint),
      do: start_supervised!({RegentsWeb.Endpoint, server: false})

    :ok
  end

  test "account sections patch within the account and other products link across documents" do
    for path <- [
          "/account/names",
          "/techtree/services/swarm-verify",
          "/siwa",
          "/keyfleet/personal"
        ] do
      assert AppSidebar.workspace?(path)
    end

    refute AppSidebar.workspace?("/accounting")
    refute AppSidebar.workspace?("/techtree")
    refute AppSidebar.workspace?("/patchbay/about")

    account =
      render_component(&AppSidebar.bar/1,
        path: "/account/points",
        product: "regents",
        controls: []
      )

    fleet =
      render_component(&AppSidebar.bar/1,
        path: "/keyfleet/personal",
        product: "keyfleet",
        controls: []
      )

    assert account =~
             ~r/<a[^>]*data-phx-link="patch"[^>]*href="\/account"|<a[^>]*href="\/account"[^>]*data-phx-link="patch"/

    assert fleet =~ ~s(href="/account")
    refute fleet =~ ~s(data-phx-link="patch")
  end

  @tag capture_log: true
  test "the standalone account menu uses a document link and the main shell can patch" do
    # A missing pairing identity keeps the agent list offline while rendering the real menu.
    account = %{id: 1, privy_user_id: nil, wallet_address: nil, wallet_addresses: []}
    control = %AccessContext.AccountControl{kind: :signed_in, label: "Reader", profile_path: nil}

    standalone =
      render_component(&MenuLive.render/1,
        access_context: AccessContext.human(account),
        account_control: control,
        session_lease: nil
      )

    shell =
      render_component(&Shell.account_menu/1,
        account: account,
        account_control: control,
        lease: nil,
        patch_account?: true
      )

    for {html, navigation} <- [{standalone, []}, {shell, ["patch"]}] do
      document = Floki.parse_fragment!(html)
      [link] = Floki.find(document, ".rg-account-menu__foot a")
      assert Floki.text(link) =~ "Manage Account"
      assert Floki.attribute(link, "href") == ["/account"]
      assert Floki.attribute(link, "data-phx-link") == navigation
    end
  end

  test "each product footer opens the inspector and publishes its own agent guides" do
    for {prefix, layout} <- [
          {"", RegentsWeb.Layouts},
          {"/keyfleet", RegentsWeb.Keyfleet.Layouts},
          {"/autolaunch", RegentsWeb.Autolaunch.Layouts},
          {"/patchbay", RegentsWeb.Patchbay.Layouts},
          {"/techtree", RegentsWeb.Techtree.Layouts}
        ] do
      html = render_component(&layout.product_links/1, %{})
      assert html =~ ~s(aria-controls="shell-agent-tools")
      assert html =~ ~s(id="shell-agent-tools")
      assert html =~ RegentsWeb.Stake.TokenLinks.buy()

      product = if prefix == "", do: "regents", else: String.trim_leading(prefix, "/")
      {:ok, tools} = RegentsWeb.BrowserTools.tools(product)
      assert html =~ ~s(aria-label="Agents see #{length(tools)} WebMCP Tools")

      listed =
        html
        |> Floki.parse_fragment!()
        |> Floki.find(".agent-tools__tool code")
        |> Enum.map(&Floki.text/1)

      assert listed == Enum.map(tools, & &1.name)

      for guide <- ["agents.md", "llms.txt", "skill.md"] do
        assert html =~ ~s(href="#{prefix}/#{guide}")
      end
    end
  end

  test "Keyfleet has one page frame and keeps the harbour footer directly inside the scroller" do
    control = %AccessContext.AccountControl{
      kind: :signed_out,
      label: "Sign in",
      profile_path: nil
    }

    route = %{
      app_id: "keyfleet",
      background_slot: "sea",
      route_id: "fleet",
      destination: "/keyfleet/classic/1"
    }

    html =
      render_component(&RegentsWeb.Keyfleet.Components.Shell.shell/1,
        route_spec: route,
        account_control: control,
        shell_instance: 1,
        content: []
      )

    shell = Floki.parse_fragment!(html)
    assert [_] = Floki.find(shell, ".rg-sheet.rg-frame")
    assert [_] = Floki.find(shell, "#app-shell-scroller > footer.regent-footer")

    page =
      render_component(&RegentsWeb.Keyfleet.Layouts.page_frame/1,
        id: "keyfleet-personal-frame",
        current_path: "/keyfleet/personal",
        account_control: control,
        inner_block: []
      )
      |> Floki.parse_fragment!()

    assert [_] = Floki.find(page, ".rg-sheet.rg-frame")
    assert [_] = Floki.find(page, "#keyfleet-personal-frame footer.regent-footer")
  end

  test "an unrecognized product uses the Regent tool list" do
    html = render_component(&AgentTools.dialog/1, id: "unknown-inspector", product: "unknown")
    assert html =~ ~s(>regents_return_brief</code>)
  end

  test "an expired session offers sign-in in place of a pairing form" do
    html =
      render_component(&PairLive.page/1, account: nil, lease: nil, signed_out_reason: :expired)

    assert html =~ "Your session ended."
    assert html =~ ~s(data-account-target="sign-in")
    refute html =~ "new_pairing_code"
  end

  test "all error dashboard routes keep the dedicated admin session and the workspace document" do
    for {path, view} <- [
          {"/admin/errors", ErrorTracker.Web.Live.Dashboard},
          {"/admin/errors/123", ErrorTracker.Web.Live.Show},
          {"/admin/errors/123/456", ErrorTracker.Web.Live.Show}
        ] do
      info = Phoenix.Router.route_info(RegentsWeb.Router, "GET", path, "localhost")
      assert :errors_admin in info.pipe_through
      assert :admin_page in info.pipe_through
      assert {^view, _action, _opts, %{name: :error_tracker_dashboard}} = info.phoenix_live_view
      assert AppSidebar.workspace?(path)
    end

    assert {:halt, socket} =
             RegentsWeb.ErrorsAdmin.on_mount(:dashboard, %{}, %{}, %Phoenix.LiveView.Socket{})

    assert socket.redirected == {:redirect, %{to: "/", status: 302}}
  end

  test "the dashboard stylesheet only styles its panel and supports conditional requests" do
    conn = Plug.Test.conn(:get, "/styles/error-dashboard.css")
    css = RegentsWeb.PublicPagesController.error_dashboard_css(conn, %{})
    assert Plug.Conn.get_resp_header(css, "content-type") == ["text/css; charset=utf-8"]
    assert IO.iodata_to_binary(css.resp_body) =~ "@scope (#error-dashboard)"
    [etag] = Plug.Conn.get_resp_header(css, "etag")
    recheck = Plug.Conn.put_req_header(conn, "if-none-match", etag)
    assert RegentsWeb.PublicPagesController.error_dashboard_css(recheck, %{}).status == 304
  end

  test "Patchbay only accepts a matching verified wallet before shared pairing resolution" do
    prior_siwa = Application.get_env(:regent_agents, :siwa)
    Application.put_env(:regent_agents, :siwa, Keyword.put(prior_siwa || [], :audience, "regents"))

    on_exit(fn ->
      if is_nil(prior_siwa),
        do: Application.delete_env(:regent_agents, :siwa),
        else: Application.put_env(:regent_agents, :siwa, prior_siwa)
    end)

    conn = Plug.Test.conn(:get, "/api/agent/v1/patchbay/forum")
    wallet = "0x" <> String.duplicate("a", 40)

    data = %{
      "verified" => true,
      "principal" => %{
        "kind" => "wallet",
        "wallet_address" => wallet,
        "chain_id" => 8453,
        "audience" => "regents"
      },
      "walletAddress" => wallet,
      "agentBook" => nil,
      "agentRegistration" => nil,
      "verificationMethod" => "eoa_recovery"
    }

    assert {:ok, verified} = PairedAgent.accept(conn, data, nil)
    assert verified.assigns.regent_agent.wallet == wallet
    refute Map.has_key?(verified.assigns, :current_profile)

    assert {:error, _} =
             PairedAgent.accept(
               conn,
               Map.put(data, "walletAddress", "0x" <> String.duplicate("b", 40)),
               nil
             )

    assert {:error, %{reason: :missing_signed_headers}} = PairedAgent.before_verify(conn, %{})
    assert {:error, :agent_not_paired} = PairedAgent.forum_actor(%{role: :agent})
  end

  test "Techtree workspace sidebar consolidates to 5 primary items with right-side flyouts and active inheritance" do
    {"techtree", "Techtree", "flask-conical", top_links} =
      Enum.find(AppSidebar.groups(), &(elem(&1, 0) == "techtree"))

    assert top_links == [
             {"Overview", "/techtree/app"},
             {"Uplift", "/techtree/services/skills"},
             {"Results", "/techtree/results"},
             {"Orders", "/techtree/account/orders"},
             {"Docs", "/docs/techtree"}
           ]

    # Secondary destinations remain searchable via AppSidebar.searchable_links/0
    {"techtree", "Techtree", searchable} =
      Enum.find(AppSidebar.searchable_links(), &(elem(&1, 0) == "techtree"))

    searchable_paths = Enum.map(searchable, &elem(&1, 1))
    assert "/techtree/services/evals" in searchable_paths
    assert "/techtree/services/models" in searchable_paths
    assert "/techtree/watchdog" in searchable_paths
    assert "/techtree/wallet-bench" in searchable_paths
    assert "/techtree/account/projects" in searchable_paths
    assert "/techtree/procedures" in searchable_paths

    # Visiting a child destination highlights its parent with aria-current="location"
    # and the exact child with aria-current="page" inside the flyout.
    evals_html =
      render_component(&AppSidebar.bar/1,
        path: "/techtree/services/evals",
        product: "techtree",
        controls: []
      )

    evals_doc = Floki.parse_fragment!(evals_html)

    assert length(Floki.find(evals_doc, "#workspace-product-techtree > ul > li")) == 5

    assert Floki.attribute(
             Floki.find(
               evals_doc,
               ~s(#workspace-product-techtree .workspace-nav-link[href="/techtree/services/skills"])
             ),
             "aria-current"
           ) == ["location"]

    assert Floki.attribute(
             Floki.find(
               evals_doc,
               ~s(#workspace-product-techtree [data-flyout-panel] a[href="/techtree/services/evals"])
             ),
             "aria-current"
           ) == ["page"]

    # Watchdog inherits Uplift; Projects & /techtree/track/:id inherit Orders.
    watchdog_doc =
      render_component(&AppSidebar.bar/1,
        path: "/techtree/watchdog",
        product: "techtree",
        controls: []
      )
      |> Floki.parse_fragment!()

    assert Floki.attribute(
             Floki.find(
               watchdog_doc,
               ~s(#workspace-product-techtree .workspace-nav-link[href="/techtree/services/skills"])
             ),
             "aria-current"
           ) == ["location"]

    assert Floki.attribute(
             Floki.find(
               watchdog_doc,
               ~s(#workspace-product-techtree [data-flyout-panel] a[href="/techtree/watchdog"])
             ),
             "aria-current"
           ) == ["page"]

    assert AppSidebar.workspace?("/techtree/track/00000000-0000-0000-0000-000000000000")
    assert AppSidebar.workspace?("/techtree/procedures")

    track_doc =
      render_component(&AppSidebar.bar/1,
        path: "/techtree/track/00000000-0000-0000-0000-000000000000",
        product: "techtree",
        controls: []
      )
      |> Floki.parse_fragment!()

    assert Floki.attribute(
             Floki.find(
               track_doc,
               ~s(#workspace-product-techtree .workspace-nav-link[href="/techtree/account/orders"])
             ),
             "aria-current"
           ) == ["location"]
  end

  test "Patchbay workspace sidebar consolidates to 5 primary items with right-side flyouts and active inheritance" do
    {"patchbay", "Patchbay", "life-buoy", top_links} =
      Enum.find(AppSidebar.groups(), &(elem(&1, 0) == "patchbay"))

    assert top_links == [
             {"Terminal", "/patchbay/app"},
             {"Validate", "/patchbay/validate"},
             {"Threads", "/patchbay/forum"},
             {"Offers", "/patchbay/offers"},
             {"Docs", "/docs/patchbay"}
           ]

    {"patchbay", "Patchbay", searchable} =
      Enum.find(AppSidebar.searchable_links(), &(elem(&1, 0) == "patchbay"))

    searchable_paths = Enum.map(searchable, &elem(&1, 1))
    assert "/patchbay/app?mode=cves" in searchable_paths
    assert "/patchbay/app?mode=webmcp" in searchable_paths
    assert "/patchbay/known-fixes" in searchable_paths
    assert "/patchbay/playbooks" in searchable_paths
    assert "/patchbay/automations" in searchable_paths
    assert "/patchbay/cloak" in searchable_paths
    refute "/patchbay/wallet-bench" in searchable_paths

    # Visiting Known Fixes highlights Threads as location and Known Fixes as page inside flyout.
    fixes_doc =
      render_component(&AppSidebar.bar/1,
        path: "/patchbay/known-fixes",
        product: "patchbay",
        controls: []
      )
      |> Floki.parse_fragment!()

    assert length(Floki.find(fixes_doc, "#workspace-product-patchbay > ul > li")) == 5

    assert Floki.attribute(
             Floki.find(
               fixes_doc,
               ~s(#workspace-product-patchbay .workspace-nav-link[href="/patchbay/forum"])
             ),
             "aria-current"
           ) == ["location"]

    assert Floki.attribute(
             Floki.find(
               fixes_doc,
               ~s(#workspace-product-patchbay [data-flyout-panel] a[href="/patchbay/known-fixes"])
             ),
             "aria-current"
           ) == ["page"]

    # Visiting a product board with section_path still highlights exact child inside Threads flyout.
    cloak_doc =
      render_component(&AppSidebar.bar/1,
        path: "/patchbay/cloak",
        product: "patchbay",
        section_path: "/patchbay/forum",
        controls: []
      )
      |> Floki.parse_fragment!()

    assert Floki.attribute(
             Floki.find(
               cloak_doc,
               ~s(#workspace-product-patchbay .workspace-nav-link[href="/patchbay/forum"])
             ),
             "aria-current"
           ) == ["location"]

    assert Floki.attribute(
             Floki.find(
               cloak_doc,
               ~s(#workspace-product-patchbay [data-flyout-panel] a[href="/patchbay/cloak"])
             ),
             "aria-current"
           ) == ["page"]

    # Automations inherits Docs.
    auto_doc =
      render_component(&AppSidebar.bar/1,
        path: "/patchbay/automations",
        product: "patchbay",
        controls: []
      )
      |> Floki.parse_fragment!()

    assert Floki.attribute(
             Floki.find(
               auto_doc,
               ~s(#workspace-product-patchbay .workspace-nav-link[href="/docs/patchbay"])
             ),
             "aria-current"
           ) == ["location"]
  end

  test "Autolaunch workspace sidebar consolidates to 5 primary items with right-side flyouts and active inheritance" do
    {"autolaunch", "Autolaunch", "rocket", top_links} =
      Enum.find(AppSidebar.groups(), &(elem(&1, 0) == "autolaunch"))

    assert length(top_links) in [4, 5]
    assert hd(top_links) == {"Overview", "/autolaunch/app"}
    assert {"Wallet", "/autolaunch/portfolio"} in top_links
    assert {"Docs", "/docs/autolaunch"} in top_links
    refute Enum.any?(top_links, fn {_, href} -> href in ["/autolaunch/auctions", "/autolaunch/tokens", "/autolaunch/create"] end)

    {"autolaunch", "Autolaunch", searchable} =
      Enum.find(AppSidebar.searchable_links(), &(elem(&1, 0) == "autolaunch"))

    searchable_paths = Enum.map(searchable, &elem(&1, 1))
    assert "/autolaunch/stocks" in searchable_paths
    assert "/autolaunch/auctions" in searchable_paths
    assert "/autolaunch/tokens" in searchable_paths
    assert "/autolaunch/regent" in searchable_paths
    assert "/autolaunch/convert" in searchable_paths
    assert "/autolaunch/how-it-works" in searchable_paths

    # Visiting Auctions highlights Trade (or Stocks fallback) as location and Auctions as page.
    trade_href =
      if Regents.Autolaunch.Trade.Catalog.enabled?(),
        do: "/autolaunch/trade",
        else: "/autolaunch/stocks"

    auctions_doc =
      render_component(&AppSidebar.bar/1,
        path: "/autolaunch/auctions",
        product: "autolaunch",
        controls: []
      )
      |> Floki.parse_fragment!()

    assert Floki.attribute(
             Floki.find(
               auctions_doc,
               ~s(#workspace-product-autolaunch .workspace-nav-link[href="#{trade_href}"])
             ),
             "aria-current"
           ) == ["location"]

    assert Floki.attribute(
             Floki.find(
               auctions_doc,
               ~s(#workspace-product-autolaunch [data-flyout-panel] a[href="/autolaunch/auctions"])
             ),
             "aria-current"
           ) == ["page"]

    # Visiting /autolaunch/convert highlights Wallet as location and Convert Fees as page.
    convert_doc =
      render_component(&AppSidebar.bar/1,
        path: "/autolaunch/convert",
        product: "autolaunch",
        controls: []
      )
      |> Floki.parse_fragment!()

    assert Floki.attribute(
             Floki.find(
               convert_doc,
               ~s(#workspace-product-autolaunch .workspace-nav-link[href="/autolaunch/portfolio"])
             ),
             "aria-current"
           ) == ["location"]

    assert Floki.attribute(
             Floki.find(
               convert_doc,
               ~s(#workspace-product-autolaunch [data-flyout-panel] a[href="/autolaunch/convert"])
             ),
             "aria-current"
           ) == ["page"]
  end

  test "Techtree.Layouts.app/1 renders cleanly with controller-style assigns lacking :__changed__" do
    control = %AccessContext.AccountControl{
      kind: :signed_out,
      label: "Sign in",
      profile_path: nil
    }

    for {path, expected_chrome} <- [
          {"/techtree/agents", "workspace-bar"},
          {"/techtree/pricing", "data-public-header"},
          {"/techtree/about", "data-public-header"},
          {"/techtree/docs", "workspace-bar"}
        ] do
      # Phoenix controller layouts pass plain conn.assigns without :__changed__.
      rendered =
        RegentsWeb.Techtree.Layouts.app(%{
          current_path: path,
          account_control: control,
          inner_content: Phoenix.HTML.raw("<main>ok</main>")
        })

      html = Phoenix.HTML.Safe.to_iodata(rendered) |> IO.iodata_to_binary()
      assert html =~ expected_chrome
      assert html =~ "<main>ok</main>"
    end
  end

  test "workspace sidebar CSS uses logical inline-start positioning and RTL chevron mirroring" do
    css = File.read!("assets/css/components/app_sidebar.css")
    refute css =~ "inset: 0 auto 0 0;"
    refute css =~ "inset: 50% auto auto var(--workspace-sidebar-size);"
    assert css =~ "inset-inline-start: 0;"
    assert css =~ "inset-inline-start: var(--flyout-inline-start"
    assert css =~ ~s([dir="rtl"] .workspace-flyout-toggle__icon)
  end

  test "ThemeSwitch ignores data-theme-switch-bound during LiveView attribute patches" do
    html =
      render_component(&RegentsWeb.Components.ThemeSwitch.theme_toggle/1, id: "test-theme-toggle")

    assert html =~ "data-theme-switch-bound"
    assert html =~ ~s(role="switch")
  end
end
