defmodule RegentsWeb.Keyfleet.InfluencerLiveTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias Regents.Account.AccessContext
  alias Regents.Keyfleet.{Fleets, Influencer, InfluencerCurve}
  alias RegentsWeb.Components.AppSidebar
  alias RegentsWeb.Keyfleet.{HomeLive, InfluencerLive, PublicDocuments, RouteCatalog, ShellLive}
  alias RegentsWeb.NotFoundError

  @fleet_addr "0xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  @creator_addr "0xbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
  @spoof_addr "0xcccccccccccccccccccccccccccccccccccccccc"

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)

    children =
      if(Process.whereis(Regents.PubSub), do: [], else: [{Phoenix.PubSub, name: Regents.PubSub}]) ++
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

  setup do
    prev_verifier = Application.get_env(:regents, :influencer_verifier)
    prev_state = Application.get_env(:regents, :influencer_state_reader)

    on_exit(fn ->
      restore_env(:influencer_verifier, prev_verifier)
      restore_env(:influencer_state_reader, prev_state)
    end)

    :ok
  end

  defp restore_env(key, nil), do: Application.delete_env(:regents, key)
  defp restore_env(key, val), do: Application.put_env(:regents, key, val)

  defp parse!(html), do: Floki.parse_document!(html)

  defp text(doc, selector) do
    doc
    |> Floki.find(selector)
    |> Floki.text()
    |> String.replace(~r/\s+/, " ")
    |> String.trim()
  end

  defp base_socket(live_action) do
    control = %AccessContext.AccountControl{
      kind: :signed_out,
      label: "Sign in",
      profile_path: nil
    }

    Phoenix.Component.assign(%Phoenix.LiveView.Socket{}, %{
      live_action: live_action,
      account_control: control,
      access_context: AccessContext.anonymous()
    })
  end

  describe "routing, sidebar, public docs, and HomeLive integration" do
    test "routes /keyfleet/leader, /curve, RouteCatalog workspace subpaths, and 301-redirects legacy /keyfleet/influencer*" do
      assert %{phoenix_live_view: {InfluencerLive, :index, _, _}} =
               Phoenix.Router.route_info(
                 RegentsWeb.Router,
                 "GET",
                 "/keyfleet/leader",
                 "localhost"
               )

      assert %{
               phoenix_live_view: {InfluencerLive, :curve, _, _},
               path_params: %{"slug" => "alpha-1"}
             } =
               Phoenix.Router.route_info(
                 RegentsWeb.Router,
                 "GET",
                 "/keyfleet/leader/alpha-1/curve",
                 "localhost"
               )

      for {suffix, expected_live_action} <- [
            {"", :fleet},
            {"/workspace", :fleet_page},
            {"/projects/general", :fleet_page},
            {"/search", :fleet_page},
            {"/worldline", :fleet_page},
            {"/atlas", :fleet_page}
          ] do
        assert %{
                 phoenix_live_view: {ShellLive, ^expected_live_action, _, _},
                 path_params: %{"fleet_group" => "leader", "fleet_ref" => "alpha-1"}
               } =
                 Phoenix.Router.route_info(
                   RegentsWeb.Router,
                   "GET",
                   "/keyfleet/leader/alpha-1" <> suffix,
                   "localhost"
                 )
      end

      # Legacy /keyfleet/influencer* routes permanently redirect (301) to /keyfleet/leader*
      for {legacy_path, expected_location} <- [
            {"/keyfleet/influencer", "/keyfleet/leader"},
            {"/keyfleet/influencer/alpha-1/curve", "/keyfleet/leader/alpha-1/curve"},
            {"/keyfleet/influencer/alpha-1/workspace?place=docs",
             "/keyfleet/leader/alpha-1/workspace?place=docs"}
          ] do
        conn =
          Plug.Test.conn(:get, legacy_path)
          |> RegentsWeb.Router.call(RegentsWeb.Router.init([]))

        assert conn.status == 301
        assert Plug.Conn.get_resp_header(conn, "location") == [expected_location]
      end

      assert AppSidebar.workspace?("/keyfleet/leader")
      assert AppSidebar.workspace?("/keyfleet/leader/alpha-1/curve")
      assert %{markdown: md} = PublicDocuments.document("/keyfleet/leader")
      assert md =~ "Leader Fleets"
      assert md =~ "0x63F298495a3eBdD5A1DEC757cD16dd6E50640505"
      assert_raise NotFoundError, fn -> RouteCatalog.leader_id!("missing-slug") end
    end

    test "HomeLive.directory_entry formats deployed Leader Fleets cleanly" do
      entry = %{
        id: "inf_1_alpha",
        name: "Alpha Signal",
        kind: :influencer,
        path: "/keyfleet/leader/alpha-1",
        description: "Base quadratic curve fleet"
      }

      sale = %{coming_soon?: true, sales: %{deployed?: false, minted: 0}, failed?: false}
      rendered = HomeLive.directory_entry(entry, sale)

      assert rendered.kind == :influencer
      assert rendered.path == "/keyfleet/leader/alpha-1/curve"
      assert rendered.coming_soon? == false
      assert rendered.status == "Leader · Base"
    end

    test "HomeLive ?buy=1 opens buy_open directly and /personal/:slug/trading does not pipe through :keyfleet_sea" do
      {:noreply, opened} =
        HomeLive.handle_params(
          %{"buy" => "1"},
          "http://localhost/keyfleet/app?buy=1",
          %Phoenix.LiveView.Socket{
            assigns: %{__changed__: %{}, buy_open: false}
          }
        )

      assert opened.assigns.buy_open == true

      info =
        Phoenix.Router.route_info(
          RegentsWeb.Router,
          "GET",
          "/keyfleet/personal/90-regents/trading",
          "localhost"
        )

      assert %{pipe_through: pipes} = info
      refute :keyfleet_sea in pipes
    end
  end

  describe "/keyfleet/leader launchpad (:index)" do
    test "renders Base CREATE2 factory config, deploy form without fork choice, curve preview, and rejects spoofed registrations" do
      Application.put_env(:regents, :influencer_verifier, fn _addr ->
        {:error, :not_factory_fleet}
      end)

      {:ok, socket} = InfluencerLive.mount(%{}, %{}, base_socket(:index))
      doc = render_component(&InfluencerLive.render/1, socket.assigns) |> parse!()

      assert text(doc, "#influencer-launchpad-title") == "Leader Fleets"
      assert Floki.find(doc, "#influencer-deploy-personal-slug") == []
      assert Floki.find(doc, "[data-deploy-personal-slug]") == []
      refute Floki.text(doc) =~ "Fork from Personal Fleet"
      refute Floki.text(doc) =~ "personalFleetSlug"
      refute Floki.text(doc) =~ "Influencer Fleet"
      assert Floki.attribute(doc, "#influencer-launchpad", "phx-hook") == ["InfluencerWallet"]

      assert Floki.attribute(doc, "#influencer-launchpad", "data-factory") == [
               "0x63F298495a3eBdD5A1DEC757cD16dd6E50640505"
             ]

      assert Floki.find(
               doc,
               "#influencer-deploy-submit[data-influencer-action='deploy-influencer']"
             ) != []

      # Live curve preview updates cleanly
      {:noreply, updated} =
        InfluencerLive.handle_event(
          "update_deploy_form",
          %{"deploy" => %{"name" => "My Desk", "base_price" => "2.00", "quad_slope" => "0.02"}},
          socket
        )

      assert updated.assigns.deploy_form.base_price == 2_000_000
      assert updated.assigns.deploy_form.quad_slope == 20_000

      # Spoofed contract address is strictly refused on both events
      {:noreply, refused_1} =
        InfluencerLive.handle_event(
          "register_deployed_influencer",
          %{"fleet_address" => @spoof_addr},
          updated
        )

      assert refused_1.assigns.form_error =~
               "not deployed by the pinned Base KeyfleetInfluencerFactory"

      {:noreply, refused_2} =
        InfluencerLive.handle_event(
          "verify_existing_fleet",
          %{"verify" => %{"address" => @spoof_addr}},
          updated
        )

      assert refused_2.assigns.form_error =~
               "not deployed by the pinned Base KeyfleetInfluencerFactory"

      # Mode guards keep :curve-only events safe when invoked in :index mode
      assert {:noreply, ^updated} =
               InfluencerLive.handle_event(
                 "quote_trade",
                 %{"trade" => %{"amount" => "2"}},
                 updated
               )

      assert {:noreply, ^updated} =
               InfluencerLive.handle_event("refresh_curve", %{}, updated)

      # Honest factory deployment status badge reflects live factory state
      live_doc =
        render_component(
          &InfluencerLive.render/1,
          Map.put(socket.assigns, :factory_deployed?, true)
        )
        |> parse!()

      assert text(live_doc, "#influencer-factory-status") == "Base Mainnet · Factory Live"

      bootstrap_doc =
        render_component(
          &InfluencerLive.render/1,
          Map.put(socket.assigns, :factory_deployed?, false)
        )
        |> parse!()

      assert text(bootstrap_doc, "#influencer-factory-status") ==
               "Base Mainnet · First Deploy Auto-Bootstraps Factory"
    end
  end

  describe "/keyfleet/leader/:slug/curve (:curve)" do
    test "renders live bonding curve quotes, Buy/Sell/Claim/Flush wallet actions, and updates on trade" do
      fleet = %Fleets.Fleet{
        id: "inf_1_alpha",
        name: "Alpha Signal",
        slug: "alpha-1",
        path: "/keyfleet/leader/alpha-1",
        kind: :influencer,
        preset: :influencer,
        visibility: :public,
        coming_soon: false,
        description: "Live Base leader desk",
        influencer_address: @fleet_addr,
        influencer_factory_address: Influencer.base_influencer_factory(),
        creator_address: @creator_addr,
        influencer_id: 1,
        influencer_base_price: 1_000_000,
        influencer_quad_slope: 10_000,
        forked_from_fleet_id: nil
      }

      live_state = %{
        live?: true,
        paid_supply: 10,
        total_keys: 11,
        spot_price: InfluencerCurve.price_at(10),
        curve_reserve: InfluencerCurve.reserve_at(10),
        stakers_fee_owed: 500_000,
        keys_held: 2,
        paid_keys_held: 2,
        pending_rewards: 1_250_000
      }

      {:ok, expected_buy} = InfluencerCurve.quote_buy(10, 1)
      {:ok, expected_sell} = InfluencerCurve.quote_sell(10, 1)

      socket =
        base_socket(:curve)
        |> Phoenix.Component.assign(
          mode: :curve,
          deploy_config: Influencer.deployment_config(),
          fleet: fleet,
          wallet: @creator_addr,
          live_state: live_state,
          trade_amount: 1,
          quotes: %{buy: expected_buy, sell: expected_sell},
          checkpoints: InfluencerCurve.sample_checkpoints(),
          status_notice: nil,
          form_error: nil
        )

      doc = render_component(&InfluencerLive.render/1, socket.assigns) |> parse!()

      assert text(doc, "#influencer-fleet-title") == "Alpha Signal"

      assert text(doc, "#influencer-live-spot-price") ==
               InfluencerCurve.format_usdc(live_state.spot_price)

      assert text(doc, "#influencer-buy-total") ==
               InfluencerCurve.format_usdc(expected_buy.total_cost)

      assert text(doc, "#influencer-sell-payout") ==
               InfluencerCurve.format_usdc(expected_sell.net_payout)

      assert Floki.find(doc, "#influencer-buy-button[data-influencer-action='buy-keys']") != []
      assert Floki.find(doc, "#influencer-sell-button[data-influencer-action='sell-keys']") != []

      assert Floki.find(doc, "#influencer-claim-button[data-influencer-action='claim-rewards']") !=
               []

      assert Floki.find(
               doc,
               "#influencer-flush-button[data-influencer-action='flush-staker-fees']"
             ) != []

      # Quote updates when changing trade quantity
      {:noreply, quoted} =
        InfluencerLive.handle_event("quote_trade", %{"trade" => %{"amount" => "3"}}, socket)

      {:ok, expected_buy_3} = InfluencerCurve.quote_buy(10, 3)
      assert quoted.assigns.trade_amount == 3
      assert quoted.assigns.quotes.buy.total_cost == expected_buy_3.total_cost

      # Trade confirmation refreshes state & sets status notice
      Application.put_env(:regents, :influencer_state_reader, fn _f, _w ->
        {:ok, Map.put(live_state, :paid_supply, 13)}
      end)

      {:noreply, confirmed} =
        InfluencerLive.handle_event(
          "influencer_trade_confirmed",
          %{"action" => "buy", "amount" => "3", "tx_hash" => "0xabcdef123456"},
          quoted
        )

      assert confirmed.assigns.live_state.paid_supply == 13
      assert confirmed.assigns.status_notice =~ "Purchased 3 Key(s) on Base"

      # Invalid client wallet strings on trade confirmation are ignored cleanly
      {:noreply, safe_wallet} =
        InfluencerLive.handle_event(
          "influencer_trade_confirmed",
          %{"action" => "buy", "amount" => "1", "wallet" => "not-a-wallet"},
          confirmed
        )

      assert safe_wallet.assigns.wallet == @creator_addr

      # Offline live_state shows an honest offline preview notice
      offline_doc =
        render_component(
          &InfluencerLive.render/1,
          Map.put(socket.assigns, :live_state, Map.put(live_state, :live?, false))
        )
        |> parse!()

      assert text(offline_doc, "#influencer-offline-preview") =~ "Showing offline curve preview"
    end
  end
end
