defmodule RegentsWeb.Keyfleet.InfluencerGraduationLiveTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias Regents.Account.AccessContext
  alias Regents.Keyfleet.InfluencerCurve
  alias RegentsWeb.{MarketingProductLive, PublicDocuments}
  alias RegentsWeb.Keyfleet.PersonalFleetsLive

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

  defp parse!(html), do: Floki.parse_document!(html)

  defp render_personal(socket) do
    render_component(&PersonalFleetsLive.render/1, socket.assigns) |> parse!()
  end

  defp text(doc, selector) do
    doc
    |> Floki.find(selector)
    |> Floki.text()
    |> String.replace(~r/\s+/, " ")
    |> String.trim()
  end

  defp mounted_socket(overrides \\ %{}) do
    control = %AccessContext.AccountControl{
      kind: :signed_out,
      label: "Sign in",
      profile_path: nil
    }

    base_socket =
      Phoenix.Component.assign(
        %Phoenix.LiveView.Socket{},
        Map.merge(
          %{
            account_control: control,
            access_context: AccessContext.anonymous()
          },
          overrides
        )
      )

    {:ok, socket} = PersonalFleetsLive.mount(%{}, %{}, base_socket)
    socket
  end

  describe "/keyfleet/personal #influencer-graduation-preview" do
    test "renders defaults, exact micro-USDC quotes, checkpoints, and honesty callout" do
      socket = mounted_socket()
      doc = render_personal(socket)

      assert Floki.find(doc, "#influencer-graduation-preview") != []

      assert text(doc, "#influencer-graduation-title") ==
               "Launch a Leader Fleet · Deploy on Base"

      # Default params: base $1.00, slope $0.01, current supply 25, trade size 1
      # P(25) = 1_000_000 + 10_000 * 625 = 7_250_000 ($7.25)
      # R(25) = 25_000_000 + 10_000 * div(24 * 25 * 49, 6) = 74_000_000 ($74.00)
      assert text(doc, "#influencer-sim-spot-price") == "$7.25"
      assert text(doc, "#influencer-sim-reserve") == "$74.00"

      {:ok, expected_buy} = InfluencerCurve.quote_buy(25, 1)
      {:ok, expected_sell} = InfluencerCurve.quote_sell(25, 1)

      assert text(doc, "#influencer-sim-buy-total") ==
               InfluencerCurve.format_usdc(expected_buy.total_cost)

      assert text(doc, "#influencer-sim-sell-payout") ==
               InfluencerCurve.format_usdc(expected_sell.net_payout)

      buy_panel = text(doc, "#influencer-sim-buy-fees")
      assert buy_panel =~ "Leader fee (2%)"
      assert buy_panel =~ "Active Key Holders fee (2%)"
      assert buy_panel =~ "REGENT Stakers fee (1%)"
      assert buy_panel =~ InfluencerCurve.format_usdc(expected_buy.creator_fee)
      assert buy_panel =~ InfluencerCurve.format_usdc(expected_buy.stakers_fee)

      assert text(doc, "tr[data-checkpoint-key='1']") =~ "$1.00"
      assert text(doc, "tr[data-checkpoint-key='10']") =~ "$1.81"
      assert text(doc, "tr[data-checkpoint-key='50']") =~ "$25.01"
      assert text(doc, "tr[data-checkpoint-key='100']") =~ "$99.01"
      assert text(doc, "tr[data-checkpoint-key='100']") =~ "$3,383.50"

      callout = text(doc, "#influencer-graduation-callout")
      assert callout =~ "KeyfleetInfluencer.sol"
      assert callout =~ "deterministic Base factory"
      assert callout =~ "Personal Fleets remain free and private"

      assert Floki.find(
               doc,
               "#personal-deploy-influencer-button[data-influencer-action='deploy-influencer']"
             ) != []

      assert Floki.find(doc, "#influencer-graduation-preview a[href='/keyfleet/leader']") !=
               []

      # No Personal Fleet fork dropdown or copy is ever offered
      assert Floki.find(doc, "#influencer-sim-slug") == []
      refute Floki.text(doc) =~ "Personal Fleet to fork"
      refute Floki.text(doc) =~ "personalFleetSlug"
    end

    test "simulate_influencer updates quotes, clamps bounds safely, and handles zero-supply sell" do
      socket = mounted_socket()

      {:noreply, updated} =
        PersonalFleetsLive.handle_event(
          "simulate_influencer",
          %{
            "sim" => %{
              "base_price" => "2.50",
              "quad_slope" => "0.02",
              "current_supply" => "50",
              "trade_size" => "5"
            }
          },
          socket
        )

      {:ok, expected_buy} = InfluencerCurve.quote_buy(50, 5, 2_500_000, 20_000)
      {:ok, expected_sell} = InfluencerCurve.quote_sell(50, 5, 2_500_000, 20_000)

      doc = render_personal(updated)

      assert text(doc, "#influencer-sim-spot-price") ==
               InfluencerCurve.format_usdc(InfluencerCurve.price_at(50, 2_500_000, 20_000))

      assert text(doc, "#influencer-sim-reserve") ==
               InfluencerCurve.format_usdc(InfluencerCurve.reserve_at(50, 2_500_000, 20_000))

      assert text(doc, "#influencer-sim-buy-total") ==
               InfluencerCurve.format_usdc(expected_buy.total_cost)

      assert text(doc, "#influencer-sim-sell-payout") ==
               InfluencerCurve.format_usdc(expected_sell.net_payout)

      assert text(doc, "tr[data-checkpoint-key='1']") =~ "$2.50"
      assert text(doc, "tr[data-checkpoint-key='100']") =~ "$198.52"

      # Out-of-bounds clamping & zero supply disables sell quote cleanly
      {:noreply, clamped} =
        PersonalFleetsLive.handle_event(
          "simulate_influencer",
          %{
            "sim" => %{
              "base_price" => "0.01",
              "quad_slope" => "50.00",
              "current_supply" => "0",
              "trade_size" => "2"
            }
          },
          updated
        )

      assert clamped.assigns.influencer_sim.base_price == InfluencerCurve.min_base_price()
      assert clamped.assigns.influencer_sim.quad_slope == InfluencerCurve.max_quad_slope()
      assert clamped.assigns.influencer_sim.current_supply == 0
      assert clamped.assigns.influencer_sim.sell_quote == nil

      clamped_doc = render_personal(clamped)

      assert text(clamped_doc, "#influencer-sim-sell-payout") == "—"

      assert text(clamped_doc, "#influencer-sim-sell-fees") =~
               "Genesis Key #1 is permanently non-sellable"
    end

    test "signed-in viewer with Personal Fleets is never offered a Personal Fleet fork dropdown" do
      account = %{
        id: 77,
        privy_user_id: "did:privy:creator",
        wallet_address: "0x0000000000000000000000000000000000000077",
        wallet_addresses: ["0x0000000000000000000000000000000000000077"]
      }

      fleet = %{
        id: "pf_77_alpha_desk",
        slug: "alpha-desk",
        name: "Alpha Desk",
        description: "Private quant desk",
        quotas: %{
          code_repos_used: 1,
          code_repos_limit: 3,
          notebook_spaces_used: 1,
          notebook_spaces_limit: 3,
          notebook_runs_limit_per_day: 25
        }
      }

      socket =
        mounted_socket()
        |> Phoenix.Component.assign(
          account: account,
          access_context: %{principal: {:human, account}},
          fleets: [fleet]
        )

      {:noreply, updated} =
        PersonalFleetsLive.handle_event(
          "simulate_influencer",
          %{
            "sim" => %{
              "personal_fleet_slug" => "alpha-desk",
              "base_price" => "1.00",
              "quad_slope" => "0.01",
              "current_supply" => "10",
              "trade_size" => "1"
            }
          },
          socket
        )

      doc = render_personal(updated)

      assert Floki.find(doc, "#influencer-sim-slug") == []
      assert Floki.find(doc, "#influencer-sim-selected-slug") == []
      assert Floki.find(doc, "[data-deploy-personal-slug]") == []
      refute Floki.text(doc) =~ "Personal Fleet to fork"
      refute Floki.text(doc) =~ "Fork slug"
    end
  end

  describe "/keyfleet/personal multi-agent pairing roster and 4-step playbook" do
    test "renders #personal-paired-agents roster, SIWA_AGENT_HOME multi-agent CLI/MCP/WebMCP setup, and 4-step playbook" do
      socket = mounted_socket()
      doc = render_personal(socket)

      # Pairing card & transports
      assert Floki.find(doc, "#personal-paired-agents") != []
      assert Floki.find(doc, "#personal-pair-new-agent[href='/pair']") != []
      pairing_text = text(doc, "#personal-paired-agents")
      assert pairing_text =~ "SIWA_AGENT_HOME=~/.siwa-agent-researcher"
      assert pairing_text =~ "SIWA_AGENT_HOME=~/.siwa-agent-builder"
      assert pairing_text =~ "claude mcp add --transport http regents-keyfleet"
      assert pairing_text =~ "codex mcp add regents-keyfleet --url"
      assert pairing_text =~ "regents browser --site keyfleet"

      # 4-step multi-agent test playbook (sample fleet when signed out)
      assert Floki.find(doc, "#personal-multi-agent-guide") != []
      guide_text = text(doc, "#personal-multi-agent-guide")
      assert guide_text =~ "pf_demo_my_lab"
      assert guide_text =~ "my-lab"
      assert guide_text =~ "regents call keyfleet_personal_fleets_list --scope keyfleet --json"
      assert guide_text =~ "regents call keyfleet_rooms_post --scope workspace --json"
      assert guide_text =~ "regents call keyfleet_workspace_create --scope workspace --json"
      assert guide_text =~ "regents call keyfleet_notebooks_create --scope keyfleet --json"
      assert guide_text =~ "regents call keyfleet_workspace_submit_task --scope workspace --json"
      assert guide_text =~
               "regents call keyfleet_workspace_board --scope workspace -a fleet_id=pf_demo_my_lab --json"
      assert guide_text =~
               "regents call keyfleet_code_commits --scope workspace -a fleet_id=pf_demo_my_lab -a project=general --json"
      assert guide_text =~
               "regents call keyfleet_notebooks_list --scope workspace -a fleet_id=pf_demo_my_lab -a project=general --json"
      assert guide_text =~ "regents call keyfleet_fleets_sync --scope keyfleet --json"
      refute guide_text =~ "--input -"
      refute guide_text =~ "regents keyfleet "
      refute guide_text =~ "keyfleet_trading_takes_open"
    end

    test "renders signed-in paired agents roster and pre-fills playbook with selected Personal Fleet" do
      account = %{
        id: 77,
        privy_user_id: "did:privy:creator",
        wallet_address: "0x0000000000000000000000000000000000000077",
        wallet_addresses: ["0x0000000000000000000000000000000000000077"]
      }

      fleet_a = %{
        id: "pf_77_alpha_desk",
        slug: "77-alpha-desk",
        name: "Alpha Desk",
        description: "Quant desk A",
        quotas: %{
          code_repos_used: 1,
          code_repos_limit: 3,
          notebook_spaces_used: 1,
          notebook_spaces_limit: 3,
          notebook_runs_limit_per_day: 25
        }
      }

      fleet_b = %{
        id: "pf_77_beta_lab",
        slug: "77-beta-lab",
        name: "Beta Lab",
        description: "Quant desk B",
        quotas: %{
          code_repos_used: 0,
          code_repos_limit: 3,
          notebook_spaces_used: 0,
          notebook_spaces_limit: 3,
          notebook_runs_limit_per_day: 25
        }
      }

      paired_agents = [
        %{
          id: "ag_researcher",
          name: "Researcher",
          harness: :claude_code,
          wallet: "0x00000000000000000000000000000000000000a1"
        },
        %{
          id: "ag_builder",
          name: "Builder",
          harness: :codex,
          wallet: "0x00000000000000000000000000000000000000b2"
        }
      ]

      socket =
        mounted_socket()
        |> Phoenix.Component.assign(
          account: account,
          access_context: %{principal: {:human, account}},
          fleets: [fleet_a, fleet_b],
          paired_agents: paired_agents
        )

      doc = render_personal(socket)

      roster = text(doc, "#personal-paired-agents-list")
      assert roster =~ "Researcher"
      assert roster =~ "Builder"
      assert roster =~ "0x00000000000000000000000000000000000000a1"
      assert roster =~ "0x00000000000000000000000000000000000000b2"
      assert text(doc, "#personal-multi-agent-guide") =~ "pf_77_alpha_desk"
      # Personal fleet cards must not show Trading board pill
      refute text(doc, "#personal-fleets-list") =~ "Trading board"

      {:noreply, switched} =
        PersonalFleetsLive.handle_event(
          "select_playbook_fleet",
          %{"playbook" => %{"fleet_id" => "pf_77_beta_lab"}},
          socket
        )

      assert text(render_personal(switched), "#personal-multi-agent-guide") =~ "pf_77_beta_lab"
    end
  end

  describe "/keyfleet/about and /keyfleet v2 contracts sync" do
    test "/keyfleet/about documents Classic v2 Socialist Bleed and Leader Fleets cleanly" do
      %{markdown: about} = PublicDocuments.document("/keyfleet/about")

      assert about =~ "Keyfleet v2 Contracts (Leader Fleets & Classic v2)"
      assert about =~ "Classic v2 (Socialist Bleed)"
      assert about =~ "1%/day"
      assert about =~ "100 bps"
      assert about =~ "1 - 0.99^d"
      assert about =~ "Classic #1"
      assert about =~ "immutable v1 `60%`-vote contract"
      assert about =~ "Leader Fleets"
      assert about =~ "/keyfleet/leader"
      refute about =~ "Fork a Personal Fleet"
    end

    test "/keyfleet marketing page notes v2 contracts without disturbing the 3-mode comparison" do
      html =
        render_component(&MarketingProductLive.render/1, %{
          product: :keyfleet,
          journey: RegentsWeb.Keyfleet.Journey.reading(),
          book_call_url: "https://calendly.com/techtree/agent-env-intro",
          client_tag: "test",
          subscribe_status: :idle,
          subscribe_error: nil,
          subscribe_email: "",
          cloak_github_stars: 0,
          cloak_checksums: nil,
          cloak_release_tag: nil
        })

      doc = parse!(html)

      assert length(Floki.find(doc, "#keyfleet-modes > li[data-mode]")) == 3
      assert Floki.find(doc, "#v2-contracts") != []

      v2_text = text(doc, "#v2-contracts")
      assert v2_text =~ "Next-Generation v2 Contracts"
      assert v2_text =~ "Classic v2 · Socialist Bleed"
      assert v2_text =~ "1%/day (100 bps)"
      assert v2_text =~ "Classic #1 stays on its immutable v1 60%-vote contract"
      assert v2_text =~ "Leader Fleets"
      assert v2_text =~ "2% Leader / 2% Active Key Holders / 1% REGENT Stakers"
      refute v2_text =~ "Fork a Personal Fleet"
      refute v2_text =~ "Graduate a Personal Fleet"

      assert Floki.find(
               doc,
               "#v2-contracts a[href='/keyfleet/leader']"
             ) != []
    end
  end
end
