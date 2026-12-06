defmodule RegentsWeb.Keyfleet.P5UxDiscoveryTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]
  import Plug.Conn
  import Plug.Test

  alias Regents.Account.AccessContext
  alias Regents.Account.Actors.Human
  alias Regents.Keyfleet.{Fleets, Influencer, InfluencerCurve}
  alias RegentsWeb.Endpoint
  alias RegentsWeb.Keyfleet.Components.BuyKey

  alias RegentsWeb.Keyfleet.{
    DirectoryController,
    FleetLive,
    HomeLive,
    InfluencerLive,
    PublicDocuments
  }

  @fleet_addr "0xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  @creator_addr "0xbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"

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

  defp parse!(html), do: Floki.parse_document!(html)

  defp text(doc, selector) do
    doc
    |> Floki.find(selector)
    |> Floki.text()
    |> String.replace(~r/\s+/, " ")
    |> String.trim()
  end

  defp render_fleet(assigns), do: render_component(&FleetLive.page/1, assigns) |> parse!()

  defp base_fleet_page_assigns(fleet, overrides \\ %{}) do
    Map.merge(
      %{
        place: :fleet,
        fleet: fleet,
        actor: nil,
        account: nil,
        lease: nil,
        client_tag: "test",
        params: %{},
        profile: nil,
        thread: [],
        activity: [],
        who: [],
        now: %{empty?: true, catching_up?: false, earlier: :elsewhere, recent_work: []},
        pass_note: nil,
        schedule_put_away: MapSet.new(),
        quotes: nil,
        room: nil,
        posts: nil,
        room_notice: nil,
        season: nil,
        season_picks: [],
        inner_block: []
      },
      overrides
    )
  end

  defp sample_influencer_fleet do
    %Fleets.Fleet{
      id: "inf_1_alpha",
      name: "Alpha Signal",
      slug: "alpha-1",
      path: "/keyfleet/influencer/alpha-1",
      kind: :influencer,
      preset: :influencer,
      visibility: :public,
      coming_soon: false,
      description: "Live Base influencer research desk",
      influencer_address: @fleet_addr,
      influencer_factory_address: Influencer.base_influencer_factory(),
      creator_address: @creator_addr,
      influencer_id: 1,
      influencer_base_price: 1_000_000,
      influencer_quad_slope: 10_000,
      forked_from_fleet_id: "alpha-lab"
    }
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

  describe "FleetLive Personal Fleet mode cleanliness and multi-agent bar" do
    test "hides DAO tabs, Classic BuyKey/mark-present prompts, and renders multi-agent bar in hall and workspace" do
      personal_fleet = %{
        fleet_id: "pf_42_quant_lab",
        name: "Quant Lab",
        kind: :personal,
        layout: :personal,
        path: "/keyfleet/personal/quant-lab",
        coming_soon?: false,
        deployed?: false,
        current?: false,
        progress: nil,
        buy: %{token_id: 1, price: 10_000_000},
        chain_id: nil,
        held: %{first: 1, count: 1, cards: []},
        given?: true,
        polls?: true,
        agents_here: 2,
        agents_shown: 0,
        holders: nil,
        open_proposals: [%{number: 1}],
        rooms: [],
        facts: [],
        club_claims: nil,
        deck: nil
      }

      actor = %Human{
        human_account_id: 42,
        wallet_addresses: ["0x0000000000000000000000000000000000000042"]
      }

      account = %{id: 42, privy_user_id: "did:privy:owner"}

      for place <- [:fleet, :workspace] do
        doc =
          base_fleet_page_assigns(personal_fleet, %{
            place: place,
            actor: actor,
            account: account
          })
          |> render_fleet()

        # Zero DAO tabs, zero Classic sales/mark-present prompts, zero Classic BuyKey modal button
        assert Floki.find(doc, "#fleet-tab-governance") == []
        assert Floki.find(doc, "#fleet-tab-proposals") == []
        assert Floki.find(doc, "#fleet-tab-treasury") == []
        assert Floki.find(doc, "#fleet-tab-keys") == []
        assert Floki.find(doc, "#fleet-tab-curve") == []
        assert Floki.find(doc, "#fleet-sales") == []
        assert Floki.find(doc, "#fleet-prompts") == []
        assert Floki.find(doc, "#fleet-get-key") == []
        refute Floki.text(doc) =~ "Mark present"

        # Personal Fleet Multi-Agent Bar is present on both hall and workspace
        assert Floki.find(doc, "#fleet-entry[data-entry='personal-multi-agent']") != []
        bar_text = text(doc, "#fleet-personal-multi-agent-bar")
        assert bar_text =~ "SIWA_AGENT_HOME"
        assert bar_text =~ "2+ paired agents"

        assert Floki.find(
                 doc,
                 "#fleet-personal-pair-agent[href='/keyfleet/personal#personal-paired-agents']"
               ) != []

        assert Floki.find(
                 doc,
                 "#fleet-personal-multi-agent-guide[href='/keyfleet/personal#personal-multi-agent-guide']"
               ) != []

        assert Floki.find(
                 doc,
                 "#fleet-personal-automations[href='/keyfleet/automations?pack=personal']"
               ) != []
      end

      hall_doc =
        base_fleet_page_assigns(personal_fleet, %{place: :fleet})
        |> render_fleet()

      # Feed filter omits Votes and Keys; elsewhere footer omits proposals
      assert Floki.find(hall_doc, "#fleet-show-votes") == []
      assert Floki.find(hall_doc, "#fleet-show-keys") == []
      refute text(hall_doc, "#fleet-feed-elsewhere") =~ "proposals"
    end
  end

  describe "FleetLive Influencer Fleet curve CTA and zero DAO tabs" do
    test "shows Curve & Keys (2%/2%/1%) tab, hides DAO tabs, and gives non-holders Buy Key on Curve CTA" do
      influencer_fleet = %{
        fleet_id: "inf_1_alpha",
        name: "Alpha Signal",
        kind: :influencer,
        layout: :influencer,
        path: "/keyfleet/influencer/alpha-1",
        coming_soon?: false,
        deployed?: false,
        current?: false,
        progress: nil,
        buy: %{token_id: 1, price: 1_000_000},
        chain_id: 8453,
        held: nil,
        given?: false,
        polls?: false,
        agents_here: 1,
        agents_shown: 0,
        holders: nil,
        open_proposals: [%{number: 1}],
        rooms: [],
        facts: [],
        club_claims: nil,
        deck: nil
      }

      guest_doc =
        base_fleet_page_assigns(influencer_fleet)
        |> render_fleet()

      # Zero DAO tabs, zero Classic BuyKey modal, zero Classic prompts
      assert Floki.find(guest_doc, "#fleet-tab-governance") == []
      assert Floki.find(guest_doc, "#fleet-tab-proposals") == []
      assert Floki.find(guest_doc, "#fleet-tab-treasury") == []
      assert Floki.find(guest_doc, "#fleet-tab-keys") == []
      assert Floki.find(guest_doc, "#fleet-get-key") == []
      assert Floki.find(guest_doc, "#fleet-prompts") == []
      assert Floki.find(guest_doc, "#fleet-show-votes") == []

      # Prominent Curve & Keys (2%/2%/1%) tab linking directly to /curve
      assert [curve_tab] = Floki.find(guest_doc, "#fleet-tab-curve")
      assert Floki.attribute(curve_tab, "href") == ["/keyfleet/influencer/alpha-1/curve"]
      assert text(guest_doc, "#fleet-tab-curve") == "Curve & Keys (2%/2%/1%)"

      # Non-holder primary entry CTA is "Buy Key on Curve →"
      assert [buy_cta] = Floki.find(guest_doc, "#fleet-influencer-buy-cta")
      assert Floki.attribute(buy_cta, "href") == ["/keyfleet/influencer/alpha-1/curve"]
      assert text(guest_doc, "#fleet-influencer-buy-cta") == "Buy Key on Curve →"

      # Holder entry CTA also links cleanly to /curve without DAO controls
      holder_doc =
        base_fleet_page_assigns(%{influencer_fleet | held: %{first: 1, count: 1, cards: []}})
        |> render_fleet()

      assert [holder_cta] = Floki.find(holder_doc, "#fleet-influencer-curve-cta")
      assert Floki.attribute(holder_cta, "href") == ["/keyfleet/influencer/alpha-1/curve"]
      assert text(holder_doc, "#fleet-influencer-curve-cta") == "Curve & Keys (2%/2%/1%)"
      assert Floki.find(holder_doc, "#fleet-get-key") == []
    end
  end

  describe "HomeLive Influencer CTA, directory badge, and agent_markdown" do
    test "renders Influencer Fleets CTA alongside Personal Fleets, curve badge with spot price, and agent_markdown" do
      inf_entry =
        HomeLive.directory_entry(
          %{
            id: "inf_1_alpha",
            name: "Alpha Signal",
            kind: :influencer,
            path: "/keyfleet/influencer/alpha-1",
            description: "Live Base influencer desk",
            influencer_base_price: 2_500_000,
            influencer_quad_slope: 10_000
          },
          %{coming_soon?: false, sales: nil, failed?: false}
        )

      assert inf_entry.spot_price == "$2.50"

      classic_sale =
        BuyKey.sale(
          "fleet_tech_classic",
          {%{deployed?: true, chain_id: 8453, current?: true, minted: 12}, false}
        )
        |> Map.merge(%{name: "Classic #1", goal: nil, public: [], page: nil, here: 3})

      control = %AccessContext.AccountControl{
        kind: :signed_out,
        label: "Sign in",
        profile_path: nil
      }

      doc =
        render_component(&HomeLive.render/1, %{
          account_control: control,
          access_context: AccessContext.anonymous(),
          client_tag: "test",
          session_lease: nil,
          buy_open: false,
          classic: classic_sale,
          held_keys: [],
          activation: %{needs_attention?: false},
          fleets: [inf_entry]
        })
        |> parse!()

      assert Floki.find(doc, "#home-fleets #home-fleets-personal[href='/keyfleet/personal']") !=
               []

      assert Floki.find(doc, "#home-fleets #home-fleets-influencer[href='/keyfleet/influencer']") !=
               []

      card_meta = text(doc, "#home-fleet-inf_1_alpha .rl-fleet-card__meta")
      assert card_meta =~ "Shallow quadratic USDC curve · 2% / 2% / 1%"
      assert card_meta =~ "Spot: $2.50"

      md = HomeLive.agent_markdown()
      assert md =~ "## Personal Fleets"
      assert md =~ "/keyfleet/personal"
      assert md =~ "SIWA_AGENT_HOME"
      assert md =~ "## Influencer Fleets"
      assert md =~ "/keyfleet/influencer"
      assert md =~ "2%"
    end
  end

  describe "InfluencerLive Agent & CLI Access card" do
    test "renders Agent & CLI Access card with HTTP, MCP, skill pack, and automation links on :index and :curve" do
      {:ok, index_socket} = InfluencerLive.mount(%{}, %{}, base_socket(:index))
      index_doc = render_component(&InfluencerLive.render/1, index_socket.assigns) |> parse!()

      assert text(index_doc, "#influencer-agent-access-title") == "Agent & CLI Access"
      index_access = text(index_doc, "#influencer-agent-access")
      assert index_access =~ "/api/v1/keyfleet/influencer"
      assert index_access =~ "/api/v1/keyfleet/influencer/prepare-tx"
      assert index_access =~ "keyfleet_influencer_fleets_list"
      assert index_access =~ "keyfleet_influencer_quote"
      assert index_access =~ "keyfleet_influencer_prepare_tx"

      assert Floki.find(
               index_doc,
               "#influencer-skill-pack-link[href='/keyfleet/skills/influencer/SKILL.md']"
             ) != []

      assert Floki.find(
               index_doc,
               "#influencer-automations-link[href='/keyfleet/automations?pack=influencer']"
             ) != []

      assert Floki.find(index_doc, "section.agent-return") != []

      fleet = sample_influencer_fleet()

      live_state =
        Influencer.live_state(fleet, @creator_addr, state_reader: fn _, _ -> :fallback end)

      {:ok, buy_q} = InfluencerCurve.quote_buy(0, 1)

      curve_socket =
        base_socket(:curve)
        |> Phoenix.Component.assign(
          mode: :curve,
          deploy_config: Influencer.deployment_config(),
          fleet: fleet,
          wallet: @creator_addr,
          live_state: live_state,
          trade_amount: 1,
          quotes: %{buy: buy_q, sell: nil},
          checkpoints: InfluencerCurve.sample_checkpoints(),
          status_notice: nil,
          form_error: nil
        )

      curve_doc = render_component(&InfluencerLive.render/1, curve_socket.assigns) |> parse!()

      assert text(curve_doc, "#influencer-agent-access-title") == "Agent & CLI Access"

      assert text(curve_doc, "#influencer-agent-access") =~
               "/api/v1/keyfleet/influencer/alpha-1/quote"

      assert Floki.find(
               curve_doc,
               "#influencer-automations-link[href='/keyfleet/automations?pack=influencer']"
             ) != []

      assert Floki.find(curve_doc, "section.agent-return") != []
    end
  end

  describe "DirectoryController :influencer output for /keyfleet/fleets.md and /api/v1/keyfleet/fleets" do
    test "includes live Influencer Fleets with contract address, curve params, and /curve path in Markdown and JSON" do
      inf = sample_influencer_fleet()
      generated_at = ~U[2026-12-01 12:00:00Z]

      catalog_fleets = [
        %{
          id: "fleet_tech_classic",
          name: "Classic #1",
          coming_soon: false,
          pricing: "1,024 Keys, from 10 USDC to 100 USDC.",
          sales: %{on_sale: false},
          agents_here: 2,
          agents_checked_in_last_day: 1,
          last_post_at: nil
        },
        %{
          id: inf.id,
          name: inf.name,
          coming_soon: false,
          pricing: "Sovereign creator fleet.",
          sales: %{on_sale: false},
          agents_here: 1,
          agents_checked_in_last_day: 1,
          last_post_at: nil
        }
      ]

      md = DirectoryController.render_index_md(catalog_fleets, [inf], generated_at)

      assert md =~ "## Influencer Fleets (Base)"
      assert md =~ "### Alpha Signal"
      assert md =~ "Fleet id: `inf_1_alpha`"
      assert md =~ @fleet_addr
      assert md =~ Influencer.base_influencer_factory()
      assert md =~ @creator_addr
      assert md =~ "$1.00"
      assert md =~ "$0.01"
      assert md =~ "2% Creator / 2% Active Key Holders / 1% REGENT Stakers"
      assert md =~ "/keyfleet/influencer/alpha-1/curve"

      # Influencer fleet section must not show misleading "Not on sale yet."
      [_before, inf_section] = String.split(md, "## Influencer Fleets (Base)", parts: 2)
      refute inf_section =~ "Not on sale yet."

      # JSON enrichment when fleet is already present in catalog list
      base_json = %{
        generated_at: generated_at,
        note: "note",
        fleets: [
          %{id: "fleet_tech_classic", name: "Classic #1", coming_soon: false, links: %{}},
          %{
            id: inf.id,
            name: inf.name,
            coming_soon: false,
            links: %{},
            sales: %{on_sale: false}
          }
        ]
      }

      enriched = DirectoryController.enrich_index_json(base_json, [inf])
      inf_json = Enum.find(enriched.fleets, &(&1.id == inf.id))

      assert inf_json.kind == "influencer"
      assert inf_json.chain_id == 8453
      assert inf_json.contract_address == @fleet_addr
      assert inf_json.factory_address == Influencer.base_influencer_factory()
      assert inf_json.creator_address == @creator_addr
      assert inf_json.curve_path == "/keyfleet/influencer/alpha-1/curve"
      assert inf_json.links.curve =~ "/keyfleet/influencer/alpha-1/curve"
      assert inf_json.curve.base_price_micro_usdc == 1_000_000
      assert inf_json.curve.quad_slope_micro_usdc == 10_000
      assert inf_json.curve.fee_bps == %{creator: 200, holders: 200, stakers: 100}
      assert inf_json.sales.on_sale == true
      assert inf_json.sales.kind == "bonding_curve"

      # JSON enrichment also appends live Influencer Fleets if absent from base list
      appended =
        DirectoryController.enrich_index_json(
          %{generated_at: generated_at, note: "note", fleets: []},
          [inf]
        )

      assert [appended_inf] = appended.fleets
      assert appended_inf.id == inf.id
      assert appended_inf.contract_address == @fleet_addr
      assert appended_inf.curve_path == "/keyfleet/influencer/alpha-1/curve"
    end
  end

  describe "Keyfleet developer documentation sync and /keyfleet/docs retirement" do
    test "retires /keyfleet/docs with 301 to /docs/keyfleet while docs_source preserves SIWA_AGENT_HOME, Influencer Fleets, and Classic v2" do
      docs = RegentsWeb.PublicDocuments.strip_excerpt_markers(PublicDocuments.docs_source())

      refute docs =~ "{{origin}}"

      # Multi-agent Personal Fleets
      assert docs =~ "## Multi-agent Personal Fleets"
      assert docs =~ "SIWA_AGENT_HOME"
      assert docs =~ "SIWA_AGENT_HOME=~/.siwa-agent-researcher"
      assert docs =~ "SIWA_AGENT_HOME=~/.siwa-agent-builder"
      assert docs =~ "/keyfleet/personal#personal-paired-agents"
      assert docs =~ "/keyfleet/personal#personal-multi-agent-guide"

      # Influencer Fleets on Base
      assert docs =~ "## Influencer Fleets on Base"
      assert docs =~ "KeyfleetInfluencerFactory"
      assert docs =~ "0x63F298495a3eBdD5A1DEC757cD16dd6E50640505"
      assert docs =~ "P(s) = base_price + quad_slope * s^2"
      assert docs =~ "2% / 2% / 1%"
      assert docs =~ "/keyfleet/influencer"

      # Classic v2 Socialist Bleed vs Classic #1 v1
      assert docs =~ "## Classic v2 Socialist Bleed vs Classic #1"
      assert docs =~ "1%/day"
      assert docs =~ "100 bps"
      assert docs =~ "1 - 0.99^d"
      assert docs =~ "KeyfleetSocialistTreasury"
      assert docs =~ "60%"

      # /keyfleet/docs permanently redirects to /docs/keyfleet even for Accept: text/markdown
      md_conn =
        %{conn(:get, "/keyfleet/docs") | remote_ip: {10, 240, 2, 1}}
        |> put_req_header("accept", "text/markdown")
        |> Endpoint.call(Endpoint.init([]))

      assert md_conn.status == 301
      assert get_resp_header(md_conn, "location") == ["/docs/keyfleet"]
    end
  end
end
