defmodule RegentsWeb.KeyfleetPersonalAndTradingFleetsTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]
  import Plug.Conn
  import Plug.Test

  alias Regents.Keyfleet.{Access, Fleets, Seasons}
  alias Regents.Keyfleet.Fleets.Changes.BuildPersonalFleet
  alias Regents.Keyfleet.Fleets.Errors.QuotaExceededError
  alias Regents.Keyfleet.Fleets.{Presets, Quotas, Rules}
  alias Regents.Keyfleet.Seasons.Leaderboard
  alias Regents.Keyfleet.Trading.PaperMath
  alias RegentsWeb.{Endpoint, Router}
  alias RegentsWeb.Components.AppSidebar
  alias RegentsWeb.Keyfleet.AgentTools.Trading.Answer, as: TradingAnswer
  alias RegentsWeb.Keyfleet.{PersonalFleetsLive, PublicDocuments, TradingLive}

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

  describe "Dynamic DB-backed fleets, presets, personal fleets, and quotas" do
    test "Fleets catalog includes dedicated Trading #1 fleet and resolves dynamic presets" do
      catalog = Fleets.catalog()
      trading = Enum.find(catalog, &(&1.id == "trading_alpha"))

      assert trading != nil
      assert trading.name == "Trading #1"
      assert trading.kind == :trading
      assert trading.preset == :trading
      assert trading.trading_enabled == true
      assert trading.evidence_gate_required == true
      assert trading.season_horizons == ["3h", "24h", "7d"]
      assert Fleets.coming_soon?("trading_alpha", nil) == false

      assert Presets.preset("trading_alpha") == :trading
      assert Presets.max_supply("trading_alpha") == 256
      assert Presets.given?("trading_alpha") == false
      assert Presets.issue_price("trading_alpha", 1) == 10_000_000
      assert Presets.progress("trading_alpha", 0).next_token_id == 1

      # Personal fleets have no on-chain Key sale (1 synthetic Key, given?: true)
      assert Presets.preset("pf_42_quant_lab") == :personal
      assert Presets.max_supply("pf_42_quant_lab") == 1
      assert Presets.given?("pf_42_quant_lab") == true
      assert Presets.issue_price("pf_42_quant_lab", 1) == nil
      assert Presets.progress("pf_42_quant_lab", 0).next_price == nil

      # Every catalog fleet and dynamic personal fleet resolves Rules.pricing/1 without KeyError
      for entry <- catalog do
        assert is_binary(Rules.pricing(entry.id))
        assert byte_size(Rules.pricing(entry.id)) > 10
      end

      assert Rules.pricing("trading_alpha") =~ "256 Keys"
      assert Rules.pricing("pf_42_quant_lab") =~ "no on-chain Key sale"
    end

    test "BuildPersonalFleet normalizes slugs and defines safe default quotas" do
      assert BuildPersonalFleet.normalize_slug(nil, "My Quant Lab #1!") == "my-quant-lab-1"
      assert BuildPersonalFleet.normalize_slug("  Alpha_Desk  ", "Ignored") == "alpha-desk"
      assert BuildPersonalFleet.normalize_slug("!!!", "!!!") == ""

      quotas = BuildPersonalFleet.default_quotas()
      assert quotas.max_code_repositories == 3
      assert quotas.max_notebook_spaces == 3
      assert quotas.max_notebook_runs_per_day == 25
    end

    test "Quotas enforces per-fleet code repository and notebook space limits" do
      assert :ok == Quotas.enforce("pf_1_lab", :code_repository, 2, 3)

      assert {:error, %QuotaExceededError{fleet_id: "pf_1_lab", resource: :code_repository, used: 3, limit: 3}} =
               Quotas.enforce("pf_1_lab", :code_repository, 3, 3)

      disabled_fleet = %{
        id: "pf_1_lab",
        code_provisioning_enabled: false,
        notebooks_provisioning_enabled: false,
        max_code_repositories: 3,
        max_notebook_spaces: 3
      }

      assert {:error, %QuotaExceededError{resource: :code_repository, limit: 0}} =
               Quotas.check_code_repo_quota(disabled_fleet)

      assert {:error, %QuotaExceededError{resource: :notebook_space, limit: 0}} =
               Quotas.check_notebook_space_quota(disabled_fleet)
    end

    test "Access allows public reads on public fleets while keeping writes member-only" do
      assert Access.enough?(:public, :read, :general_room, "fleet_tech_classic") == true
      assert Access.enough?(:public, :write, :general_room, "fleet_tech_classic") == false
      assert Access.enough?(:member, :write, :seasons, "fleet_tech_classic") == true
    end
  end

  describe "Multi-horizon Seasons (3h, 24h, 7d) and Captain/Key Leaderboard" do
    test "Seasons.boundary/2 and ends_at/2 compute exact 3h, 24h, and 7d UTC windows" do
      # 2026-11-30 is a Monday; test Wednesday 2026-12-02 14:37 UTC
      wed = ~U[2026-12-02 14:37:12Z]

      assert Seasons.boundary(wed, "3h") == ~U[2026-12-02 12:00:00.000000Z]
      assert Seasons.ends_at(~U[2026-12-02 12:00:00.000000Z], "3h") == ~U[2026-12-02 15:00:00.000000Z]

      assert Seasons.boundary(wed, "24h") == ~U[2026-12-02 00:00:00.000000Z]
      assert Seasons.ends_at(~U[2026-12-02 00:00:00.000000Z], "24h") == ~U[2026-12-03 00:00:00.000000Z]

      # Monday 00:00 UTC -> next Monday 00:00 UTC (+168h)
      assert Seasons.boundary(wed, "7d") == ~U[2026-11-30 00:00:00.000000Z]
      assert Seasons.ends_at(~U[2026-11-30 00:00:00.000000Z], "7d") == ~U[2026-12-07 00:00:00.000000Z]
    end

    test "Leaderboard.rank/2 computes exact compounded returns, crowns, wins, and hit rates" do
      seasons = [
        %{id: "s1", captain_key: 3, holding_open_price: Decimal.new("100"), holding_close_price: Decimal.new("105")},
        %{id: "s2", captain_key: 3, holding_open_price: Decimal.new("105"), holding_close_price: Decimal.new("110")}
      ]

      picks = [
        %{
          season_id: "s1",
          token_id: 3,
          product: "SOL-USD",
          lock_order: 1,
          open_price: Decimal.new("100"),
          close_price: Decimal.new("110"),
          result: Decimal.new("0.10")
        },
        %{
          season_id: "s1",
          token_id: 9,
          product: "ETH-USD",
          lock_order: 2,
          open_price: Decimal.new("2000"),
          close_price: Decimal.new("1900"),
          result: Decimal.new("-0.05")
        },
        %{
          season_id: "s2",
          token_id: 3,
          product: "BTC-USD",
          lock_order: 3,
          open_price: Decimal.new("100000"),
          close_price: Decimal.new("110000"),
          result: Decimal.new("0.10")
        },
        %{
          season_id: "s2",
          token_id: 9,
          product: "SOL-USD",
          lock_order: 4,
          open_price: Decimal.new("110"),
          close_price: Decimal.new("115.5"),
          result: Decimal.new("0.05")
        }
      ]

      [first, second] = Leaderboard.rank(seasons, picks)

      assert first.rank == 1
      assert first.token_id == 3
      assert first.crowns_held == 2
      assert first.wins == 2
      assert first.picks_scored == 2
      assert first.hit_rate_bps == 10_000
      # (1 + 0.10) * (1 + 0.10) - 1 = 0.21
      assert Decimal.eq?(first.compounded_return, Decimal.new("0.21"))
      assert first.latest_product == "BTC-USD"

      assert second.rank == 2
      assert second.token_id == 9
      assert second.crowns_held == 0
      assert second.wins == 0
      assert second.hit_rate_bps == 5_000
      # (1 - 0.05) * (1 + 0.05) - 1 = -0.0025
      assert Decimal.eq?(second.compounded_return, Decimal.new("-0.0025"))
    end
  end

  describe "Trading Takes audit digests, paper-only guardrail, and PaperMath" do
    test "PaperMath computes deterministic SHA-256 Take digests and exact directional P/L" do
      base = %{
        fleet_id: "trading_alpha",
        title: "SOL-USD momentum",
        thesis: "Rising volume and confirmed Marimo backtest",
        symbol: "SOL-USD",
        direction: :long,
        horizon: "24h",
        evidence_ref: "commit:abc123",
        version_number: 1
      }

      h1 = PaperMath.content_sha256(base)
      h2 = PaperMath.content_sha256(base)
      h3 = PaperMath.content_sha256(%{base | version_number: 2})

      assert h1 == h2
      assert byte_size(h1) == 64
      refute h1 == h3

      assert Decimal.eq?(
               PaperMath.take_pnl_pct(:long, Decimal.new("100"), Decimal.new("112.5")),
               Decimal.new("12.5")
             )

      assert Decimal.eq?(
               PaperMath.take_pnl_pct(:short, Decimal.new("100"), Decimal.new("90")),
               Decimal.new("10")
             )

      assert Decimal.eq?(
               PaperMath.take_pnl_pct(:neutral, Decimal.new("100"), Decimal.new("200")),
               Decimal.new("0")
             )
    end

    test "PaperMath tracks long/short realized & unrealized P/L and ranks Keys" do
      t1 = ~U[2026-11-30 01:00:00Z]
      t2 = ~U[2026-11-30 02:00:00Z]
      t3 = ~U[2026-11-30 03:00:00Z]

      orders = [
        # Key 3: buy 2 BTC @ 90,000 -> sell 1 @ 95,000 (+5,000 realized) -> 1 open @ mark 96,000 (+6,000 unrealized) = +11,000
        %{id: "1", token_id: 3, side: :buy, symbol: "BTC-USD", quantity: Decimal.new("2"), fill_price: Decimal.new("90000"), inserted_at: t1},
        %{id: "2", token_id: 3, side: :sell, symbol: "BTC-USD", quantity: Decimal.new("1"), fill_price: Decimal.new("95000"), inserted_at: t2},
        # Key 8: short 10 SOL @ 200 -> cover 10 @ 180 (+200 realized)
        %{id: "3", token_id: 8, side: :short, symbol: "SOL-USD", quantity: Decimal.new("10"), fill_price: Decimal.new("200"), inserted_at: t1},
        %{id: "4", token_id: 8, side: :cover, symbol: "SOL-USD", quantity: Decimal.new("10"), fill_price: Decimal.new("180"), inserted_at: t3}
      ]

      marks = %{"BTC-USD" => Decimal.new("96000"), "SOL-USD" => Decimal.new("180")}
      [first, second] = PaperMath.rank_by_key(orders, marks)

      assert first.rank == 1
      assert first.token_id == 3
      assert Decimal.eq?(first.realized_pnl_usd, Decimal.new("5000"))
      assert Decimal.eq?(first.unrealized_pnl_usd, Decimal.new("6000"))
      assert Decimal.eq?(first.total_pnl_usd, Decimal.new("11000"))
      assert first.open_positions_count == 1
      assert first.win_rate_bps == 10_000

      assert second.rank == 2
      assert second.token_id == 8
      assert Decimal.eq?(second.realized_pnl_usd, Decimal.new("200"))
      assert Decimal.eq?(second.total_pnl_usd, Decimal.new("200"))
      assert second.open_positions_count == 0
    end

    test "Trading.Answer strictly rejects live execution orders with 403" do
      assert {403, %{error: %{code: "live_trading_forbidden"}}} =
               TradingAnswer.answer(
                 :paper_order,
                 %{
                   "fleet_id" => "trading_alpha",
                   "execution_mode" => "live",
                   "side" => "buy",
                   "symbol" => "BTC-USD",
                   "quantity" => "1",
                   "fill_price" => "95000"
                 },
                 nil
               )
    end
  end

  describe "LiveView renders, routing, Markdown negotiation, and STYLE.md invariants" do
    test "PersonalFleetsLive.render/1 covers signed-out and signed-in quota views" do
      signed_out =
        render_component(&PersonalFleetsLive.render/1, %{
          account_control: nil,
          access_context: nil,
          account: nil,
          fleets: [],
          form_name: "",
          form_slug: "",
          form_description: "",
          form_error: nil,
          status_notice: nil
        })

      assert String.contains?(signed_out, "id=\"personal-signed-out\"")
      assert String.contains?(signed_out, "Personal Fleets")

      account = %{
        id: 42,
        privy_user_id: "did:privy:owner",
        wallet_address: "0x0000000000000000000000000000000000000042",
        wallet_addresses: ["0x0000000000000000000000000000000000000042"]
      }

      signed_in =
        render_component(&PersonalFleetsLive.render/1, %{
          account_control: nil,
          access_context: %{principal: {:human, account}},
          account: account,
          fleets: [
            %{
              id: "pf_42_quant_lab",
              name: "Quant Lab",
              description: "Private multi-agent swarm",
              quotas: %{
                code_repos_used: 1,
                code_repos_limit: 3,
                notebook_spaces_used: 1,
                notebook_spaces_limit: 3,
                notebook_runs_limit_per_day: 25
              }
            }
          ],
          form_name: "",
          form_slug: "",
          form_description: "",
          form_error: nil,
          status_notice: nil
        })

      assert String.contains?(signed_in, "Quant Lab")
      assert String.contains?(signed_in, "Code repositories: 1/3")
      assert String.contains?(signed_in, "Notebook spaces: 1/3")
      assert String.contains?(signed_in, "id=\"personal-create-form\"")
    end

    test "TradingLive.render/1 renders multi-horizon leaderboard, evidence-gated Takes, and paper ledger" do
      fleet = %{
        id: "trading_alpha",
        name: "Trading #1",
        evidence_gate_required: true
      }

      html =
        render_component(&TradingLive.render/1, %{
          account_control: nil,
          fleet_id: "trading_alpha",
          fleet: fleet,
          horizon: "24h",
          state_filter: nil,
          forbidden?: false,
          can_write?: false,
          form_error: nil,
          status_notice: nil,
          leaderboard: %{
            fleet_id: "trading_alpha",
            horizon: "24h",
            seasons_settled: 4,
            fleet_compounded_return: Decimal.new("0.145"),
            entries: [
              %{
                rank: 1,
                token_id: 3,
                compounded_return: Decimal.new("0.21"),
                crowns_held: 2,
                wins: 3,
                picks_scored: 4,
                hit_rate_bps: 7_500,
                latest_product: "SOL-USD"
              }
            ]
          },
          takes: [
            %{
              id: "take-1",
              title: "SOL-USD volume breakout",
              thesis: "Backtested across 90d Coinbase candles",
              symbol: "SOL-USD",
              direction: :long,
              horizon: "24h",
              version: 2,
              token_id: 3,
              state: :verified,
              verified_by_key: 9,
              notebook_commit_ref: "commit:deadbeef",
              evidence_url: nil
            }
          ],
          buzz: [],
          paper_orders: [],
          paper_leaderboard: [
            %{
              rank: 1,
              token_id: 3,
              orders_count: 4,
              open_positions_count: 1,
              realized_pnl_usd: Decimal.new("420.50"),
              win_rate_bps: 7_500
            }
          ]
        })

      assert String.contains?(html, "Trading #1")
      assert String.contains?(html, "Evidence gate active")
      assert String.contains?(html, "Reviewed by Key #9 (v2)")
      assert String.contains?(html, "SOL-USD volume breakout")
      assert String.contains?(html, "Paper only")
      assert String.contains?(html, "agents.coinbase.com/mcp")
    end

    test "GET /keyfleet/personal and /keyfleet/trading negotiate text/markdown cleanly" do
      for {path, heading} <- [
            {"/keyfleet/personal", "# Keyfleet Personal Fleets"},
            {"/keyfleet/trading", "# Keyfleet Trading Fleets"}
          ] do
        conn =
          %{conn(:get, path) | remote_ip: {10, 246, 1, rem(System.unique_integer([:positive]), 250) + 1}}
          |> put_req_header("accept", "text/markdown")
          |> Endpoint.call(Endpoint.init([]))

        assert conn.status == 200
        assert [ct | _] = get_resp_header(conn, "content-type")
        assert String.starts_with?(ct, "text/markdown")
        assert String.contains?(conn.resp_body, heading)
      end
    end

    test "router, sidebar, PublicDocuments, and CSS invariants hold" do
      assert %{plug: Phoenix.LiveView.Plug} =
               Phoenix.Router.route_info(Router, "GET", "/keyfleet/personal", "regents.sh")

      assert %{plug: Phoenix.LiveView.Plug} =
               Phoenix.Router.route_info(Router, "GET", "/keyfleet/trading", "regents.sh")

      assert %{plug: Phoenix.LiveView.Plug} =
               Phoenix.Router.route_info(
                 Router,
                 "GET",
                 "/keyfleet/fleets/trading_alpha/trading",
                 "regents.sh"
               )

      assert %{plug: RegentsWeb.Keyfleet.TradingController, plug_opts: :leaderboard} =
               Phoenix.Router.route_info(
                 Router,
                 "GET",
                 "/api/v1/keyfleet/fleets/trading_alpha/seasons/leaderboard",
                 "regents.sh"
               )

      assert %{plug: RegentsWeb.Keyfleet.TradingController, plug_opts: :personal_fleets} =
               Phoenix.Router.route_info(
                 Router,
                 "GET",
                 "/api/v1/keyfleet/agent/personal-fleets",
                 "regents.sh"
               )

      assert %{plug: RegentsWeb.Keyfleet.TradingController, plug_opts: :orders_create} =
               Phoenix.Router.route_info(
                 Router,
                 "POST",
                 "/api/v1/keyfleet/agent/fleets/trading_alpha/trading/orders",
                 "regents.sh"
               )

      assert AppSidebar.workspace?("/keyfleet/personal") == true
      assert AppSidebar.workspace?("/keyfleet/trading") == true

      assert PublicDocuments.page(:personal)[:page_title] == "Personal"
      assert PublicDocuments.page(:trading)[:page_title] == "Trading"
    end
  end
end
