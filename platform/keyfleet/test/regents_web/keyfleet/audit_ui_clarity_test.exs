defmodule RegentsWeb.Keyfleet.AuditUiClarityTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias Regents.Account.AccessContext
  alias RegentsWeb.Keyfleet.Components.BuyKey
  alias RegentsWeb.Keyfleet.{HomeLive, TradingLive, TreasuryLive}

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

  defp base_trading_assigns(overrides) do
    Map.merge(
      %{
        account_control: nil,
        fleet_id: "trading_alpha",
        fleet: %{id: "trading_alpha", name: "Trading #1", evidence_gate_required: true},
        horizon: "24h",
        state_filter: nil,
        forbidden?: false,
        can_write?: false,
        viewer_token_id: nil,
        personal_owner?: false,
        form_error: nil,
        status_notice: nil,
        leaderboard: %{
          fleet_id: "trading_alpha",
          horizon: "24h",
          seasons_settled: 0,
          fleet_compounded_return: nil,
          entries: []
        },
        takes: [],
        buzz: [],
        paper_orders: [],
        paper_leaderboard: []
      },
      overrides
    )
  end

  defp parse!(html), do: Floki.parse_document!(html)

  defp text(doc, selector) do
    doc
    |> Floki.find(selector)
    |> Floki.text()
    |> String.replace(~r/\s+/, " ")
    |> String.trim()
  end

  defp render_trading(assigns), do: render_component(&TradingLive.render/1, assigns)

  describe "P0.1 TradingLive honest verification badges and author-only controls" do
    test "distinguishes peer review, owner self-review, and unreviewed attached evidence" do
      public_doc =
        base_trading_assigns(%{
          takes: [
            %{
              id: "take-peer",
              fleet_id: "trading_alpha",
              title: "SOL-USD volume breakout",
              thesis: "Backtested across 90d Coinbase candles",
              symbol: "SOL-USD",
              direction: :long,
              horizon: "24h",
              version: 2,
              verified_version: 2,
              verification_kind: :peer_key,
              token_id: 3,
              state: :verified,
              verified_by_key: 9,
              notebook_commit_ref: "commit:deadbeef",
              evidence_url: nil
            },
            %{
              id: "take-active-ev",
              fleet_id: "trading_alpha",
              title: "ETH-USD mean reversion",
              thesis: "Attached backtest awaiting independent review",
              symbol: "ETH-USD",
              direction: :short,
              horizon: "3h",
              version: 1,
              token_id: 5,
              state: :active,
              verified_by_key: nil,
              notebook_commit_ref: nil,
              evidence_url: "https://example.test/notebook/run-1"
            }
          ]
        })
        |> render_trading()
        |> parse!()

      assert text(public_doc, "#take-take-peer [data-take-badge]") == "Reviewed by Key #9 (v2)"

      assert text(public_doc, "#take-take-active-ev [data-take-badge]") ==
               "Evidence attached (unreviewed v1)"

      tab_labels =
        public_doc
        |> Floki.find("#trading-takes-board [aria-label='Filter Takes by state'] button")
        |> Enum.map(&(Floki.text(&1) |> String.trim()))

      assert "Reviewed" in tab_labels
      refute "Verified" in tab_labels

      personal_doc =
        base_trading_assigns(%{
          fleet_id: "pf_42_quant_lab",
          fleet: %{id: "pf_42_quant_lab", name: "Quant Lab", evidence_gate_required: false},
          takes: [
            %{
              id: "take-owner",
              fleet_id: "pf_42_quant_lab",
              title: "BTC-USD private memo",
              thesis: "Private strategy backtest",
              symbol: "BTC-USD",
              direction: :long,
              horizon: "7d",
              version: 3,
              verified_version: 3,
              verification_kind: :owner_self,
              token_id: 1,
              state: :verified,
              verified_by_key: 1,
              notebook_commit_ref: "commit:112233",
              evidence_url: nil
            }
          ]
        })
        |> render_trading()
        |> parse!()

      assert text(personal_doc, "#take-take-owner [data-take-badge]") == "Owner reviewed (v3)"
    end

    test "renders Revise/Close/Falsify only for original author and Fork/Critique for peers" do
      take = %{
        id: "take-1",
        fleet_id: "trading_alpha",
        title: "BTC-USD trend continuation",
        thesis: "Breakout above 20d high with notebook rerun",
        symbol: "BTC-USD",
        direction: :long,
        horizon: "24h",
        version: 1,
        token_id: 3,
        state: :active,
        verified_by_key: nil,
        notebook_commit_ref: "commit:abc123",
        evidence_url: nil
      }

      author_doc =
        base_trading_assigns(%{
          can_write?: true,
          viewer_token_id: 3,
          personal_owner?: false,
          takes: [take]
        })
        |> render_trading()
        |> parse!()

      assert Floki.find(author_doc, "#take-close-take-1") != []
      assert Floki.find(author_doc, "#take-revise-take-1") != []
      assert Floki.find(author_doc, "#take-falsify-take-1") != []
      assert Floki.find(author_doc, "#take-fork-take-1") == []
      assert Floki.find(author_doc, "#take-critique-take-1") == []
      assert Floki.find(author_doc, "#take-verify-take-1") == []

      peer_doc =
        base_trading_assigns(%{
          can_write?: true,
          viewer_token_id: 9,
          personal_owner?: false,
          takes: [take]
        })
        |> render_trading()
        |> parse!()

      assert Floki.find(peer_doc, "#take-close-take-1") == []
      assert Floki.find(peer_doc, "#take-revise-take-1") == []
      assert Floki.find(peer_doc, "#take-falsify-take-1") == []
      assert Floki.find(peer_doc, "#take-fork-take-1") != []
      assert Floki.find(peer_doc, "#take-critique-take-1") != []
      assert Floki.find(peer_doc, "#take-verify-take-1") != []

      guest_doc =
        base_trading_assigns(%{can_write?: false, viewer_token_id: nil, takes: [take]})
        |> render_trading()
        |> parse!()

      assert Floki.find(guest_doc, "#take-close-take-1") == []
      assert Floki.find(guest_doc, "#take-revise-take-1") == []
      assert Floki.find(guest_doc, "#take-falsify-take-1") == []
      assert Floki.find(guest_doc, "#take-fork-take-1") == []
      assert Floki.find(guest_doc, "#take-critique-take-1") == []

      personal_take = %{take | id: "take-pf", fleet_id: "pf_42_quant_lab", token_id: 1}

      personal_owner_doc =
        base_trading_assigns(%{
          fleet_id: "pf_42_quant_lab",
          fleet: %{id: "pf_42_quant_lab", name: "Quant Lab", evidence_gate_required: false},
          can_write?: true,
          viewer_token_id: 1,
          personal_owner?: true,
          takes: [personal_take]
        })
        |> render_trading()
        |> parse!()

      assert Floki.find(personal_owner_doc, "#take-close-take-pf") != []
      assert Floki.find(personal_owner_doc, "#take-revise-take-pf") != []
      assert Floki.find(personal_owner_doc, "#take-falsify-take-pf") != []
      assert text(personal_owner_doc, "#take-verify-take-pf") == "Owner review"
      assert Floki.find(personal_owner_doc, "#take-fork-take-pf") == []
    end
  end

  describe "P0.2 TradingLive Self-Reported Paper Journal and external risk boundary" do
    test "labels paper journal honestly, surfaces unmarked quotes, and clarifies external risk limits" do
      doc =
        base_trading_assigns(%{
          paper_leaderboard: [
            %{
              rank: 1,
              token_id: 3,
              orders_count: 14,
              open_positions_count: 2,
              unmarked_positions_count: 2,
              realized_pnl_usd: Decimal.new("150.00"),
              unrealized_pnl_usd: Decimal.new("0.00"),
              win_rate_bps: 7_500
            },
            %{
              rank: 2,
              token_id: 7,
              orders_count: 6,
              open_positions_count: 1,
              unmarked_positions_count: 0,
              realized_pnl_usd: Decimal.new("50.00"),
              unrealized_pnl_usd: Decimal.new("125.50"),
              win_rate_bps: 5_000
            }
          ]
        })
        |> render_trading()
        |> parse!()

      assert text(doc, "#trading-paper-title") == "Self-Reported Paper Journal"

      disclaimer = text(doc, "#trading-paper-disclaimer")
      assert disclaimer =~ "author-entered"
      assert disclaimer =~ "Seasons"
      assert disclaimer =~ "Coinbase spot"

      assert text(doc, "#trading-paper-scope") ==
               "Showing latest 200 orders · Rankings reflect full fleet history"

      unmarked_cell = text(doc, "tr[data-paper-key='3'] .trading-paper__unrealized")
      assert unmarked_cell == "2 open position(s) awaiting live quote"
      refute unmarked_cell =~ "$0.00"

      marked_cell = text(doc, "tr[data-paper-key='7'] .trading-paper__unrealized")
      assert marked_cell == "$125.50"

      risk_note = text(doc, "#trading-external-risk-note")
      assert risk_note =~ "enforced by your own external wallet or Coinbase configuration"

      assert risk_note =~
               "Keyfleet never holds keys, executes live orders, or enforces external account risk limits"
    end
  end

  describe "P1.4 TradingLive empty states, Season lifecycle, and HomeLive fleet readiness" do
    test "separates public Trading #1 Key publishing from private Personal Fleet practice" do
      doc =
        base_trading_assigns(%{
          can_write?: false,
          takes: [],
          leaderboard: %{
            fleet_id: "trading_alpha",
            horizon: "3h",
            seasons_settled: 0,
            fleet_compounded_return: Decimal.new("0"),
            entries: []
          }
        })
        |> render_trading()
        |> parse!()

      history_note = text(doc, "#trading-season-history-empty")
      assert history_note =~ "No performance history yet"
      refute history_note =~ "0.00%"
      assert Floki.find(doc, "#trading-season-compounded") == []

      flow_text = text(doc, "#trading-season-flow")

      assert flow_text =~
               "Thesis + evidence → Lock deadline → Peer review → Observed Coinbase spot settlement → Simulated Season return"

      captain_text = text(doc, "#trading-season-captain-note")

      assert captain_text =~
               "Top settled Season return serves as Captain for the next cycle — simulated rank only, never custody over member funds"

      choices =
        doc
        |> Floki.find("#trading-takes-guest-choices li")
        |> Enum.map(&(Floki.text(&1) |> String.trim()))

      assert length(choices) == 2
      assert Enum.any?(choices, &(&1 =~ "Hold a Trading #1 Key to publish on this public board"))
      assert Enum.any?(choices, &(&1 =~ "Practice privately in a free Personal Fleet"))
      assert Floki.find(doc, "#trading-takes-guest-choices a[href='/keyfleet/personal']") != []
    end

    test "HomeLive directory card shows paper-board-live readiness for undeployed trading_alpha" do
      trading_seed = %{
        id: "trading_alpha",
        name: "Trading #1",
        kind: :trading,
        path: "/keyfleet/trading/1",
        description: "Sovereign non-custodial Trading Fleet."
      }

      undeployed_sale =
        BuyKey.sale(
          "trading_alpha",
          {%{deployed?: false, chain_id: nil, current?: false, minted: 0}, false}
        )

      undeployed_entry = HomeLive.directory_entry(trading_seed, undeployed_sale)

      deployed_sale =
        BuyKey.sale(
          "trading_alpha",
          {%{deployed?: true, chain_id: 8453, current?: true, minted: 5}, false}
        )

      deployed_entry = HomeLive.directory_entry(trading_seed, deployed_sale)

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
          fleets: [undeployed_entry]
        })
        |> parse!()

      meta_text = text(doc, "#home-fleet-trading_alpha .rl-fleet-card__meta")
      assert meta_text == "Paper board live · Key sale coming soon"
      refute meta_text =~ "Keys · Next:"

      assert deployed_entry.paper_board_only? == false
      assert deployed_entry.status == "Live"
    end
  end

  describe "P1.5 Classic #1 TreasuryLive and BuyKey governance risk rules" do
    test "TreasuryLive renders visible governance rules outside disclosures with exact 60% math and overdue split status" do
      now = ~U[2026-12-01 12:00:00Z]
      overdue_since = DateTime.add(now, -30, :hour)

      base_page = %{
        fleet_id: "fleet_tech_classic",
        fleet_name: "Classic #1",
        deployed?: true,
        chain_id: 8453,
        catching_up?: false,
        present_keys: 7,
        manager_address: "0x1111111111111111111111111111111111111111",
        carried: [],
        usage: nil,
        progress: %{
          total_minted: 12,
          max_supply: 1024,
          completed_levels: nil,
          next_price: 11_000_000
        },
        treasury: %{
          address: "0x2222222222222222222222222222222222222222",
          read?: true,
          as_of: now,
          waiting: %{text: "0 USDC", token: nil, symbol?: true},
          balances: [],
          split_rate: "1%",
          next_run_at: overdue_since,
          waiting_since: %{split: overdue_since, send_share: nil, convert: nil},
          advances: [],
          history: [],
          earlier?: false,
          convert_typed: ""
        }
      }

      doc =
        render_component(&TreasuryLive.page/1, %{
          page: base_page,
          actor: nil,
          lease: nil,
          client_tag: "test",
          connected: false,
          reread: 0,
          resting?: false
        })
        |> parse!()

      # Must be visible directly on the page — NOT inside a collapsed <details> disclosure
      assert Floki.find(doc, "#treasury-governance-rules") != []
      assert Floki.find(doc, "details #treasury-governance-rules") == []

      panel_text = text(doc, "#treasury-governance-rules")
      assert panel_text =~ "Governance & Treasury Risk Rules"
      assert panel_text =~ "7 counted · 5 Yes votes needed"
      assert panel_text =~ "60% Yes"
      assert panel_text =~ "KEY_MATURITY = 2 days"
      assert panel_text =~ "24h voting window + 24h No-challenge window"
      assert panel_text =~ "Up to 99% per-asset proposal spending limit"
      assert panel_text =~ "inactive or concentrated fleet"
      assert panel_text =~ "1%/day (0.5% USDC to mature Keys, 0.5% swapped to REGENT)"

      overdue_text = text(doc, "#treasury-split-overdue")
      assert overdue_text =~ "Daily treasury split overdue: open for 30h"

      # When daily split waited <= 24h, overdue notice is not rendered
      fresh_since = DateTime.add(now, -5, :hour)

      fresh_doc =
        render_component(&TreasuryLive.page/1, %{
          page: put_in(base_page, [:treasury, :waiting_since, :split], fresh_since),
          actor: nil,
          lease: nil,
          client_tag: "test",
          connected: false,
          reread: 0,
          resting?: false
        })
        |> parse!()

      assert Floki.find(fresh_doc, "#treasury-split-overdue") == []
    end

    test "BuyKey.window surfaces Governance & Treasury Risk Rules visibly before buying a Classic Key" do
      now = ~U[2026-12-01 12:00:00Z]
      overdue_since = DateTime.add(now, -28, :hour)

      sale =
        BuyKey.sale(
          "fleet_tech_classic",
          {%{deployed?: false, chain_id: nil, current?: true, minted: 10}, false}
        )
        |> Map.merge(%{
          present_keys: 10,
          treasury: %{
            read?: true,
            as_of: now,
            next_run_at: overdue_since,
            waiting_since: %{split: overdue_since}
          }
        })

      doc =
        render_component(&BuyKey.window/1, %{
          sale: sale,
          actor: nil,
          lease: nil,
          client_tag: "test"
        })
        |> parse!()

      assert Floki.find(doc, "#buy-key-governance-rules") != []
      assert Floki.find(doc, "details #buy-key-governance-rules") == []

      rules_text = text(doc, "#buy-key-governance-rules")
      assert rules_text =~ "Governance & Treasury Risk Rules"
      assert rules_text =~ "Present counted Keys: 10"
      assert rules_text =~ "6 Yes votes needed"
      assert rules_text =~ "60% Yes"
      assert rules_text =~ "KEY_MATURITY = 2 days"
      assert rules_text =~ "24h voting window + 24h No-challenge window"
      assert rules_text =~ "Up to 99% per-asset proposal spending limit"
      assert rules_text =~ "inactive or concentrated fleet"
      assert rules_text =~ "1%/day"
      assert rules_text =~ "0.5% USDC to mature Keys, 0.5% swapped to REGENT"
      assert text(doc, "#buy-key-split-overdue") =~ "Daily treasury split overdue: open for 28h"

      assert Floki.find(doc, "#buy-key-governance-rules a[href='/keyfleet/classic/1/treasury']") !=
               []
    end
  end
end
