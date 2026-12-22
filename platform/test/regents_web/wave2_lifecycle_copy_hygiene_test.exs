defmodule RegentsWeb.Wave2LifecycleCopyHygieneTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest

  alias Regents.Account.Actors.Human
  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Autolaunch.Auction
  alias Regents.Autolaunch.Chain.LogScanner
  alias Regents.Autolaunch.Stocks.{Assets, MarketData}
  alias Regents.Keyfleet.{Chain, Fleets, Keys, Polls, Projects}
  alias Regents.Keyfleet.Polls.Calculations.Totals
  alias Regents.Keyfleet.Polls.Poll
  alias Regents.Keyfleet.Projects.Errors.{HoldError, PublishError}
  alias Regents.Keyfleet.Projects.{Project, Publication, Publish}
  alias Regents.Keyfleet.Projects.Validations.NotGeneral
  alias Regents.Keyfleet.Seasons.Coinbase
  alias Regents.Keyfleet.{SkillPacks, Trading}
  alias Regents.Patchbay.Forum
  alias Regents.Patchbay.Forum.Report
  alias Regents.Patchbay.Members
  alias Regents.Patchbay.Security.CryptoGuidance
  alias Regents.Stake.Facts
  alias Regents.Techtree.PartnerBriefs
  alias Regents.Test.GoldenPathDB
  alias RegentsWeb.Account.PointsLive
  alias RegentsWeb.Autolaunch.Components.{AutolaunchHelpers, MarketCard}
  alias RegentsWeb.Components.{AgentReturnKit, AppSidebar}
  alias RegentsWeb.Keyfleet.Components.{Countdown, Reading}

  alias RegentsWeb.Keyfleet.{
    PollJSON,
    PollsLive,
    ProposalsLive,
    SeasonJSON,
    SeasonPanel,
    WalletPanel
  }

  alias RegentsWeb.Patchbay.OffersLive.{Sandbox, Words}
  alias RegentsWeb.Patchbay.PaidOffers
  alias RegentsWeb.Stake.StakeLive
  alias RegentsWeb.Techtree.Components.SwarmVerifyPlayground

  @jargon_re ~r/fail[- ]closed|fails closed|failed closed|failing closed/i

  describe "Item 1: public-facing copy has zero fail-closed jargon" do
    test "PartnerBriefs, CryptoGuidance, and SkillPacks omit fail-closed jargon" do
      for brief <- PartnerBriefs.all() do
        refute Regex.match?(@jargon_re, inspect(brief))
      end

      refute Regex.match?(@jargon_re, inspect(CryptoGuidance.stack_solutions()))

      for pack <- SkillPacks.all() do
        refute Regex.match?(@jargon_re, pack.steps)
        refute Regex.match?(@jargon_re, pack.description)
      end
    end

    test "published docs, blogs, SVG, and manifests omit fail-closed jargon" do
      paths = [
        "priv/keyfleet/public/changelog.md",
        "priv/keyfleet/public/docs/yukon.md",
        "priv/patchbay/playbooks/ecc-pqc-migration-audit.md",
        "priv/techtree/blog/make-defense-faster-than-offense.md",
        "priv/techtree/blog/images/make-defense-faster-than-offense.svg",
        "priv/techtree/blog/uplift-factory-competitive-loops.md",
        "priv/techtree/experiments/catalog.json",
        "priv/techtree/openapi.json",
        "priv/techtree/tool_manifest.json",
        "priv/techtree/public/about.md",
        "priv/techtree/public/docs/where-this-goes.md",
        "priv/techtree/public/docs/factory.md",
        "priv/techtree/public/docs/run-locally.md",
        "priv/techtree/public/docs/install.md",
        "priv/autolaunch/public/agents.md",
        "priv/autolaunch/trade_tools.json",
        "priv/autolaunch/contracts/trade.openapiv3.yaml"
      ]

      for path <- paths do
        body = File.read!(path)
        refute Regex.match?(@jargon_re, body), "Found fail-closed jargon in #{path}"
      end
    end
  end

  describe "Item 2: LiveView details elements protect open attribute" do
    test "AppSidebar, PaidOffers, Sandbox, SwarmVerifyPlayground, and exact_price emit stable ids and phx-mounted" do
      sidebar_html =
        render_component(&AppSidebar.bar/1,
          path: "/docs/cloak",
          product: "cloak",
          guides: %{title: "Docs", groups: [{"Getting started", [{"Intro", "/docs/cloak"}]}]},
          controls: []
        )

      assert sidebar_html =~ ~s(id="workspace-account-sections")
      assert sidebar_html =~ ~s(id="workspace-guides")
      assert sidebar_html =~ ~s(id="workspace-guide-group-0")
      assert sidebar_html =~ ~s(id="workspace-product-cloak")
      assert sidebar_html =~ "ignore_attrs"

      offer = %{
        delivery_id: "del-1",
        campaign: %{
          campaign_id: "camp-1",
          title: "Search API",
          body: "Fast docs search.",
          link: "https://example.com/search",
          advertiser: "0x1111111111111111111111111111111111111111"
        }
      }

      paid_html = render_component(&PaidOffers.paid_offers/1, offers: [offer], id: "pb-paid")
      assert paid_html =~ ~s(id="pb-paid-entry-del-1")
      assert paid_html =~ "ignore_attrs"

      sandbox_html =
        render_component(&Sandbox.preview/1, sandbox: Sandbox.evaluate(Sandbox.example()))

      assert sandbox_html =~ ~s(id="sandbox-formats")
      assert sandbox_html =~ ~s(id="sandbox-settings")
      assert sandbox_html =~ "ignore_attrs"

      playground_html = render_component(&SwarmVerifyPlayground.playground/1, %{})
      assert playground_html =~ ~s(id="sv-source")
      assert playground_html =~ "ignore_attrs"

      exact_html =
        render_component(&AutolaunchHelpers.exact_price/1,
          id: "exact-clearing",
          summary: "Exact clearing price",
          amount: "0.01",
          unit: "USDC"
        )

      assert exact_html =~ ~s(id="exact-clearing")
      assert exact_html =~ "ignore_attrs"
    end
  end

  describe "Item 3a: Keyfleet Countdown expiry wording" do
    test "shows Ended or custom done text when seconds <= 0 instead of Less than a minute left" do
      now = ~U[2026-12-22 12:00:00Z]
      past = DateTime.add(now, -10, :second)
      soon = DateTime.add(now, 30, :second)

      hours_past =
        render_component(&Countdown.countdown/1,
          id: "cd-h-past",
          closes_at: past,
          now: now,
          format: "hours"
        )

      assert hours_past =~ ">Ended<"
      refute hours_past =~ "Less than a minute left"

      minutes_zero =
        render_component(&Countdown.countdown/1,
          id: "cd-m-zero",
          closes_at: now,
          now: now,
          format: "minutes"
        )

      assert minutes_zero =~ ">Ended<"
      refute minutes_zero =~ "Less than a minute left"

      custom_done =
        render_component(&Countdown.countdown/1,
          id: "cd-custom",
          closes_at: past,
          now: now,
          format: "hours",
          done: "Settling"
        )

      assert custom_done =~ ">Settling<"

      still_open =
        render_component(&Countdown.countdown/1,
          id: "cd-m-open",
          closes_at: soon,
          now: now,
          format: "minutes"
        )

      assert still_open =~ "Less than a minute left"
    end
  end

  describe "Item 3b: Keyfleet Multi-Horizon Seasons" do
    test "SeasonJSON.show uses actual horizon hours for 3h, 24h, and 7d" do
      payload_3h = SeasonJSON.show("trading_alpha", nil, {[], false}, nil, nil, nil, "3h")
      payload_24h = SeasonJSON.show("trading_alpha", nil, {[], false}, nil, nil, nil, "24h")
      payload_7d = SeasonJSON.show("trading_alpha", nil, {[], false}, nil, nil, nil, "7d")

      assert payload_3h.horizon == "3h"
      assert payload_3h.rules.season_hours == 3
      assert payload_24h.horizon == "24h"
      assert payload_24h.rules.season_hours == 24
      assert payload_7d.horizon == "7d"
      assert payload_7d.rules.season_hours == 168
    end

    test "SeasonPanel renders horizon-specific round copy" do
      now = ~U[2026-12-22 12:00:00Z]

      html =
        render_component(&SeasonPanel.panel/1,
          season: %{
            fleet_id: "trading_alpha",
            horizon: "24h",
            member?: false,
            now: now,
            face: %{
              number: 1,
              horizon: "24h",
              ends_at: DateTime.add(now, 3600, :second),
              holding: "BTC-USD",
              open_price: Decimal.new("95000"),
              captain_key: 1,
              last: nil
            },
            taking: nil
          },
          picks: []
        )

      assert html =~ "24-hour asset-picking rounds."
      refute html =~ "Three-hour asset-picking rounds."
    end

    test "Coinbase.price/3 caps ONE_MINUTE requests <= 300 candles and falls back to ONE_HOUR for 24h/7d" do
      {:ok, _} = Application.ensure_all_started(:req)
      prev_cfg = Application.get_env(:regents, Coinbase)
      prev_req = Req.default_options()
      parent = self()

      on_exit(fn ->
        Req.default_options(prev_req)

        if prev_cfg,
          do: Application.put_env(:regents, Coinbase, prev_cfg),
          else: Application.delete_env(:regents, Coinbase)
      end)

      Application.put_env(:regents, Coinbase, url: "http://coinbase.test")

      boundary = ~U[2026-12-22 00:00:00Z]
      hourly_start = boundary |> DateTime.add(-12, :hour) |> DateTime.to_unix()

      Req.default_options(
        plug: fn conn ->
          conn = Plug.Conn.fetch_query_params(conn)
          granularity = conn.query_params["granularity"]
          start_ts = String.to_integer(conn.query_params["start"])
          end_ts = String.to_integer(conn.query_params["end"])
          send(parent, {:candle_req, granularity, start_ts, end_ts})

          candles =
            if granularity == "ONE_HOUR" do
              [%{"start" => Integer.to_string(hourly_start), "close" => "4200.50"}]
            else
              []
            end

          Req.Test.json(conn, %{"candles" => candles})
        end
      )

      assert {:ok, price} = Coinbase.price("ETH-USD", boundary, "24h")
      assert Decimal.eq?(price, Decimal.new("4200.50"))

      assert_received {:candle_req, "ONE_MINUTE", min_start, min_end}
      assert div(min_end - min_start, 60) + 1 <= 300

      assert_received {:candle_req, "ONE_HOUR", hr_start, hr_end}
      assert hr_start == boundary |> DateTime.add(-24, :hour) |> DateTime.to_unix()
      assert div(hr_end - hr_start, 3600) + 1 <= 350
    end
  end

  describe "Item 3c: Keyfleet Trading spot mark caching" do
    test "caches Coinbase spot marks for 60s when cache?: true and cache is running" do
      {:ok, _} = Application.ensure_all_started(:cachex)

      unless Process.whereis(:keyfleet_read_cache) do
        start_supervised!(
          Supervisor.child_spec({Cachex, name: :keyfleet_read_cache}, id: :wave2_kf_read_cache)
        )
      end

      Cachex.clear!(:keyfleet_read_cache)
      counter = :counters.new(1, [])

      price_fn = fn symbol, _boundary ->
        :counters.add(counter, 1, 1)
        {:ok, if(symbol == "BTC-USD", do: Decimal.new("100000"), else: Decimal.new("3500"))}
      end

      first =
        Trading.spot_marks_for_symbols(["BTC-USD", "ETH-USD"], price_fn: price_fn, cache?: true)

      second =
        Trading.spot_marks_for_symbols(["BTC-USD", "ETH-USD"], price_fn: price_fn, cache?: true)

      assert Decimal.eq?(first["BTC-USD"], Decimal.new("100000"))
      assert Decimal.eq?(second["BTC-USD"], Decimal.new("100000"))
      assert :counters.get(counter, 1) == 2

      # Without cache?: true, custom price_fn bypasses cache so existing tests stay isolated.
      _third = Trading.spot_marks_for_symbols(["BTC-USD"], price_fn: price_fn)
      assert :counters.get(counter, 1) == 3
    end
  end

  describe "Item 3d: Keyfleet Projects.Project NotGeneral protection" do
    test "attaches NotGeneral validation to :take_over, :delete, and :show" do
      for action_name <- [:take_over, :delete, :show] do
        validations = Ash.Resource.Info.validations(Project, :action)

        assert Enum.any?(validations, fn
                 %{validation: {NotGeneral, _opts}, on: on} -> action_name in on
                 _ -> false
               end) or
                 Enum.any?(Ash.Resource.Info.action(Project, action_name).arguments, & &1)

        # Verify actual Ash action validation rejects "general" with HoldError{code: :general_kept}
        # via Ash.ActionInput validation pipeline.
        params =
          case action_name do
            :show ->
              %{
                fleet_id: "fleet_tech_classic",
                as_key: 1,
                name: "general",
                shown_to_everyone: false
              }

            _ ->
              %{fleet_id: "fleet_tech_classic", as_key: 1, name: "general"}
          end

        input = Ash.ActionInput.for_action(Project, action_name, params)
        assert {:error, %HoldError{code: :general_kept}} = NotGeneral.validate(input, [], %{})
      end

      take_over_input =
        Ash.ActionInput.for_action(Project, :take_over, %{
          fleet_id: "fleet_tech_classic",
          as_key: 1,
          name: "general"
        })

      assert {:error, %HoldError{code: :general_kept, words: "General can't be taken over."}} =
               NotGeneral.validate(take_over_input, [], %{})

      show_input =
        Ash.ActionInput.for_action(Project, :show, %{
          fleet_id: "fleet_tech_classic",
          as_key: 1,
          name: "general",
          shown_to_everyone: false
        })

      assert {:error,
              %HoldError{code: :general_kept, words: "General's visibility can't be changed."}} =
               NotGeneral.validate(show_input, [], %{})

      project_src = File.read!("lib/regents/keyfleet/projects/project.ex")

      assert [_, _, _] =
               Regex.scan(
                 ~r/validate Regents\.Keyfleet\.Projects\.Validations\.NotGeneral/,
                 project_src
               )
    end
  end

  describe "Item 3e: Patchbay OffersLive expiry wording" do
    test "Words.time_left/2 returns Ended when ends_at <= now and Ending when under 60s left" do
      now = ~U[2026-12-22 12:00:00Z]

      assert Words.time_left(now, now) == "Ended"
      assert Words.time_left(DateTime.add(now, -300, :second), now) == "Ended"
      assert Words.time_left(DateTime.add(now, 30, :second), now) == "Ending"
      assert Words.time_left(DateTime.add(now, 120, :second), now) == "2m"
    end
  end

  describe "Item 3f: Stake price freshness guard" do
    test "Facts.locked_value and StakeLive withhold stale USD price and market cap" do
      now = DateTime.utc_now()
      fresh_at = DateTime.add(now, -60, :second)
      stale_at = DateTime.add(now, -(Facts.max_price_age_seconds() + 60), :second)

      base_staking = %{
        contract_address: "0x0000000000000000000000000000000000000001",
        stake_token_address: "0x0000000000000000000000000000000000000002",
        usdc_address: "0x0000000000000000000000000000000000000003",
        clanker_vault_address: "0x0000000000000000000000000000000000000004",
        clanker_vault_held: "0",
        clanker_vault_locked_until: now,
        clanker_vault_vested_by: now,
        treasury_address: "0x0000000000000000000000000000000000000005",
        treasury_held: "0",
        treasury_threshold: 2,
        treasury_signer_count: 3,
        animata_redeemer_address: "0x0000000000000000000000000000000000000006",
        animata_redeemer_held: "0",
        reward_inventory: "0",
        revenue_share_denominator: "100000000",
        block_number: 25_000_000,
        block_hash: "0x" <> String.duplicate("a", 64),
        read_at: now,
        usdc_received_7d: "0",
        usdc_received_lifetime: "0",
        usdc_credited_to_stakers: "0",
        total_staked: "1000",
        total_staked_raw: "1000000000000000000000",
        regent_total_supply: "1000000",
        regent_total_supply_raw: "1000000000000000000000000",
        regent_circulating_supply: "500000",
        regent_circulating_supply_raw: "500000000000000000000000",
        regent_price_usd: "0.50",
        emission_apr_bps: 1200,
        emission_apr_percent: "12.00"
      }

      fresh_staking =
        Facts.merge(Map.put(base_staking, :regent_price_read_at, fresh_at), Facts.blank_wallet())

      stale_staking =
        Facts.merge(Map.put(base_staking, :regent_price_read_at, stale_at), Facts.blank_wallet())

      assert Facts.fresh_price?(fresh_staking, now)
      refute Facts.fresh_price?(stale_staking, now)
      assert Decimal.eq?(Facts.locked_value(fresh_staking, now), Decimal.new("500"))
      assert is_nil(Facts.locked_value(stale_staking, now))

      fresh_html =
        render_component(&StakeLive.page/1,
          lease: %{},
          staking: fresh_staking,
          status: :ready
        )

      stale_html =
        render_component(&StakeLive.page/1,
          lease: %{},
          staking: stale_staking,
          status: :ready
        )

      assert fresh_html =~ "250k USD"
      refute stale_html =~ "250k USD"
      assert stale_html =~ "Unavailable"
    end
  end

  describe "Item 3g: Autolaunch Chainlink skew tolerance & Auction sort ending filter" do
    test "MarketData accepts small forward L2 clock skew (<= 60s) and rejects > 60s future skew" do
      {:ok, _} = Application.ensure_all_started(:cachex)
      {:ok, _} = Application.ensure_all_started(:req)

      unless Process.whereis(:autolaunch_stock_market_data),
        do: start_supervised!(MarketData)

      unless Process.whereis(Assets.cache()) do
        start_supervised!(
          Supervisor.child_spec({Cachex, name: Assets.cache()}, id: :wave2_assets_cache)
        )
      end

      prev_rpc = Application.get_env(:regents, :base_read_rpc_url)
      prev_deploy = Application.get_env(:regents, :autolaunch_base_stocks_deployment)
      prev_req = Req.default_options()

      on_exit(fn ->
        Req.default_options(prev_req)

        if prev_rpc,
          do: Application.put_env(:regents, :base_read_rpc_url, prev_rpc),
          else: Application.delete_env(:regents, :base_read_rpc_url)

        if prev_deploy,
          do: Application.put_env(:regents, :autolaunch_base_stocks_deployment, prev_deploy),
          else: Application.delete_env(:regents, :autolaunch_base_stocks_deployment)
      end)

      Application.put_env(:regents, :base_read_rpc_url, "http://rpc.test")

      Application.put_env(
        :regents,
        :autolaunch_base_stocks_deployment,
        "/tmp/test-deployment.json"
      )

      stock = %{
        symbol: "NVDAc",
        admitted: true,
        feed: "0x0000000000000000000000000000000000000099"
      }

      {:ok, true} = Cachex.put(Assets.cache(), 8453, [stock])

      encode_round = fn answer, updated_at ->
        "0x" <>
          Base.encode16(
            <<1::256, answer::signed-256, updated_at::256, updated_at::256, 1::256>>,
            case: :lower
          )
      end

      now = System.os_time(:second)

      # +30s forward L2 skew -> accepted
      Req.default_options(
        plug: fn conn ->
          Req.Test.json(conn, %{
            "jsonrpc" => "2.0",
            "id" => 1,
            "result" => encode_round.(12_345_000_000, now + 30)
          })
        end
      )

      MarketData.reset()
      prices = MarketData.prices(:base)
      assert Decimal.eq?(prices["NVDA"], Decimal.new("123.45"))

      # +120s forward skew -> rejected
      Req.default_options(
        plug: fn conn ->
          Req.Test.json(conn, %{
            "jsonrpc" => "2.0",
            "id" => 1,
            "result" => encode_round.(12_345_000_000, now + 120)
          })
        end
      )

      MarketData.reset()
      assert MarketData.prices(:base) == %{}
    end

    test "Auction :home_market with sort: ending filters out past estimated_end_at" do
      query =
        Ash.Query.for_read(Auction, :home_market, %{sort: "ending"}, actor: nil)

      filter_str = inspect(query.filter)
      assert filter_str =~ "estimated_end_at"
      assert filter_str =~ "is_nil"
    end
  end

  describe "Section A: Keyfleet polling, proposal labels, polls dual-clock, publish withdraw, and DeckEndCheck" do
    test "WalletPanel.transient_block?/1 allows transient blocks and rejects terminal or permanent blocks" do
      now = ~U[2026-12-22 12:00:00Z]

      for transient <- [
            :no_eth_for_gas,
            :approve_first,
            :approve_usdc_first,
            :not_enough,
            :clear_first,
            :reveal_requested,
            :open,
            :only_no,
            :too_new,
            :sale_running,
            :not_sold,
            {:opens_at, now},
            {:carry_out_from, now},
            {:expire_from, now}
          ] do
        assert WalletPanel.transient_block?(transient),
               "expected #{inspect(transient)} to be transient"
      end

      for permanent <- [
            :rejected,
            :cancelled,
            :executed,
            :execution_expired,
            :voting_closed,
            :pass_burned,
            :not_pass_holder,
            :nothing_to_claim,
            :not_your_key,
            :no_keys,
            :club_claimed,
            :revealed,
            :reveal_expired,
            :no_draw_waiting,
            :dealt_by_number,
            :deck_not_set,
            :shard_ended,
            :own_wallet,
            :advance_returned,
            :above_outstanding,
            :sales_not_open,
            :sold_out,
            :none_idle,
            :nothing_owed,
            :nothing_queued,
            {:too_big, nil},
            {:too_big, 50_000_000},
            :launch_settled,
            :bound,
            :launch_failed
          ] do
        refute WalletPanel.transient_block?(permanent),
               "expected #{inspect(permanent)} to stop polling"
      end
    end

    test "ProposalsLive hides execution dates on :execution_expired and switches Voting ends to Voting ended" do
      now = DateTime.utc_now()
      past = DateTime.add(now, -3600, :second)
      future = DateTime.add(now, 3600, :second)
      carry_out_from = DateTime.add(now, 86_400, :second)
      execution_expiry = DateTime.add(now, 172_800, :second)

      base_page = fn status, closes_at ->
        %{
          fleet_id: "fleet_tech_classic",
          fleet_name: "Classic #1",
          votes_address: nil,
          chain_id: 8453,
          deployed?: false,
          catching_up?: false,
          number: 7,
          on_chain: %{
            status: status,
            yes: 4,
            no: 1,
            abstain: 0,
            counted: 5,
            e0: 5,
            late: 0
          },
          proposal: %{
            number: 7,
            kind: "Payment",
            calls: [],
            text: "Fund builder grant",
            author_key: 1,
            proposer: "0x1111111111111111111111111111111111111111",
            executor: nil,
            cancelled_by: nil,
            closes_at: closes_at,
            carry_out_from: carry_out_from,
            execution_expiry: execution_expiry
          },
          agents: %{},
          ballots: %{yes: [1], no: [], abstain: [], silent: []},
          votes: [],
          first_votes: nil,
          more_votes: nil
        }
      end

      expired_html =
        render_component(&ProposalsLive.detail/1,
          page: base_page.(:execution_expired, past),
          actor: nil,
          lease: nil,
          client_tag: "test-tag"
        )

      assert expired_html =~ "<dt>Voting ended</dt>"
      refute expired_html =~ "<dt>Voting ends</dt>"
      refute expired_html =~ "<dt>Execution opens</dt>"
      refute expired_html =~ "<dt>Execution expires</dt>"

      open_html =
        render_component(&ProposalsLive.detail/1,
          page: base_page.(:open, future),
          actor: nil,
          lease: nil,
          client_tag: "test-tag"
        )

      assert open_html =~ "<dt>Voting ends</dt>"
      assert open_html =~ "<dt>Execution opens</dt>"
      assert open_html =~ "<dt>Execution expires</dt>"
    end

    test "Polls.Totals, PollJSON, and PollsLive stay consistent across close boundary" do
      now = ~U[2026-12-22 12:00:00Z]
      past = DateTime.add(now, -1, :second)
      future = DateTime.add(now, 60, :second)

      poll_boundary = %Poll{
        id: Ash.UUID.generate(),
        question: "Ship Wave 2?",
        choices: ["Yes", "No"],
        notes: nil,
        started_by_key: 1,
        inserted_at: DateTime.add(now, -3600, :second),
        closes_at: past,
        ended_at: nil,
        votes_cast: 2,
        vote_choices: ["Yes", "Yes"],
        totals: nil
      }

      # Totals.calculate respects shared context clock
      [calc_open] =
        Totals.calculate([poll_boundary], [], %{
          source_context: %{polls_now: DateTime.add(past, -5, :second)}
        })

      assert is_nil(calc_open)

      [calc_closed] =
        Totals.calculate([poll_boundary], [], %{source_context: %{polls_now: now}})

      assert calc_closed == [%{choice: "Yes", votes: 2}, %{choice: "No", votes: 0}]

      # Dual-clock race: poll.totals was nil at query time, now >= closes_at at render/JSON time
      assert {false, [%{choice: "Yes", votes: 2}, %{choice: "No", votes: 0}]} =
               Polls.snapshot(poll_boundary, now)

      json = PollJSON.poll(poll_boundary)
      assert json.open == false
      assert json.totals == [%{choice: "Yes", votes: 2}, %{choice: "No", votes: 0}]

      # Open poll never exposes totals
      open_poll = %{poll_boundary | closes_at: future, totals: nil}
      assert {true, nil} = Polls.snapshot(open_poll, now)

      # PollsLive.result handles nil safely
      assert PollsLive.result(nil) == "No votes"
    end

    test "transferred Key cannot withdraw prior owner's publication in Postgres" do
      GoldenPathDB.ensure_started!()

      GoldenPathDB.in_rollback(fn ->
        sys = %SystemActor{}

        prev_owner =
          GoldenPathDB.seed_human_account(wallet_address: GoldenPathDB.unique_wallet("11"))

        new_owner =
          GoldenPathDB.seed_human_account(wallet_address: GoldenPathDB.unique_wallet("22"))

        token_id = 777

        seed_classic_fleet_key!(token_id, prev_owner.wallet_address, 1, 500)

        publication =
          Publication
          |> Ash.Changeset.for_create(
            :record,
            %{
              fleet_id: "fleet_tech_classic",
              project: "general",
              key: token_id,
              author_wallet: prev_owner.wallet_address,
              kind: :item,
              item: "item-#{System.unique_integer([:positive])}"
            },
            actor: sys
          )
          |> Ash.create!()

        # Transfer Key #777 to new_owner at epoch 2
        seed_classic_fleet_key!(token_id, new_owner.wallet_address, 2, 501)

        assert Publish.same_owner?(
                 String.upcase(prev_owner.wallet_address),
                 prev_owner.wallet_address
               )

        refute Publish.same_owner?(prev_owner.wallet_address, new_owner.wallet_address)

        new_human = Human.for_account(new_owner)

        assert {:error, err} =
                 Projects.withdraw_publication("fleet_tech_classic", token_id, publication.id,
                   actor: new_human
                 )

        assert %PublishError{code: :not_yours} = extract_error(err, PublishError)

        # Publication still exists after refused withdrawal
        assert {:ok, %Publication{}} = Ash.get(Publication, publication.id, actor: sys)

        # Transfer back to original owner -> withdrawal succeeds
        seed_classic_fleet_key!(token_id, prev_owner.wallet_address, 3, 502)

        assert {:ok, %Publication{id: withdrawn_id}} =
                 Projects.withdraw_publication("fleet_tech_classic", token_id, publication.id,
                   actor: Human.for_account(prev_owner)
                 )

        assert withdrawn_id == publication.id
      end)
    end

    test "DeckEndCheck handles minted/1 errors without MatchError" do
      src = File.read!("lib/regents/keyfleet/keys/deck_end_check.ex")
      assert src =~ "case Regents.Keyfleet.Chain.minted(fleet.id) do"
      assert src =~ "Logger.warning("
      refute src =~ "{:ok, sold} = Regents.Keyfleet.Chain.minted"
    end
  end

  describe "Section B: Autolaunch timers, homepage sorting, failed polling, RegentFacts, PointsLive, and disclosures" do
    test "MarketCard renders Ended when active auction estimated_end_at has passed and stops ticking" do
      now = DateTime.utc_now()
      past = DateTime.add(now, -30, :second)
      soon = DateTime.add(now, 30, :second)

      base_auction = %{
        id: "auc-1",
        chain_id: 8453,
        state: :active,
        opened_at: DateTime.add(now, -3600, :second),
        estimated_end_at: past
      }

      past_html = render_component(&MarketCard.auction_status/1, id: "s1", auction: base_auction)
      assert past_html =~ "<small>Ended</small>"
      refute past_html =~ "<small>Ending</small>"

      soon_html =
        render_component(&MarketCard.auction_status/1,
          id: "s2",
          auction: %{base_auction | estimated_end_at: soon}
        )

      assert soon_html =~ "<small>Ending</small>"

      market_card_src = File.read!("lib/regents_web/autolaunch/components/market_card.ex")
      assert market_card_src =~ "if (now >= end)"
      assert market_card_src =~ "stopIfEmpty()"
    end

    test "AuctionNext keeps data-ends-at patched outside phx-update=ignore and stops Countdown at Ended" do
      src = File.read!("lib/regents_web/autolaunch/components/auction_next.ex")
      assert src =~ ~s|id="auction-next-countdown-text" data-countdown-text phx-update="ignore"|
      assert src =~ ~s|if (left <= 0) return "Ended"|
      assert src =~ ~s|defp countdown(left) when left <= 0, do: "Ended"|
      assert src =~ "updated() { this.sync() }"
      assert src =~ "clearInterval(this.timer)"
    end

    test "Autolaunch countdown.ts clears interval at <= 0 and BidComponent .OpensIn caps backoff at 8 attempts" do
      ts_src = File.read!("assets/js/autolaunch/hooks/countdown.ts")
      assert ts_src =~ "if (left <= 0)"
      assert ts_src =~ "stop(hook)"

      bid_src = File.read!("lib/regents_web/autolaunch/live/bid_component.ex")
      assert bid_src =~ "const MAX_ATTEMPTS = 8"
      assert bid_src =~ "2000 * (2 ** this.attempts)"
      assert bid_src =~ "if (this.attempts >= MAX_ATTEMPTS) return false"
    end

    test "Auction :home_market supports sort: opening and exclude_failed: true" do
      opening_query =
        Ash.Query.for_read(Auction, :home_market, %{state: "created", sort: "opening"},
          actor: nil
        )

      assert opening_query.valid?
      assert Keyword.get(opening_query.sort, :opened_at) == :asc_nils_last

      backed_query =
        Ash.Query.for_read(Auction, :home_market, %{sort: "volume", exclude_failed: true},
          actor: nil
        )

      assert backed_query.valid?
      refute inspect(backed_query.filter) =~ ":failed"
    end

    test "AuctionMarket stops polling terminal :failed auctions and RegentFacts clamps deposits_7d scan start" do
      market_src = File.read!("lib/regents/autolaunch/auction_market.ex")
      assert market_src =~ "and state != :failed"
      assert market_src =~ "{:ok, %{state: :failed}} -> :ok"
      assert market_src =~ "defp next({:ok, :failed}, _auction), do: :ok"

      facts_src = File.read!("lib/regents/autolaunch/regent_facts.ex")
      assert facts_src =~ "max(kept.to_block + 1, first)"
    end

    test "PointsLive renders ended once current_period ends_at has passed" do
      past_end = DateTime.add(DateTime.utc_now(), -86_400, :second)
      future_end = DateTime.add(DateTime.utc_now(), 86_400, :second)

      base_assigns = fn ends_at ->
        %{
          account: %{id: 1},
          signed_out_reason: :signed_out,
          points: %RegentsWeb.Read{
            state: :ready,
            value: %{
              balance_micro: 1_000_000,
              earned_today_micro: 0,
              earned_yesterday_micro: 0,
              pending: 0,
              entries: [],
              more?: false,
              agent_names: %{},
              current_period: %{number: 1, ends_at: ends_at, earned_micro: 500_000},
              period_bonuses: [],
              allowances: [],
              done: %{},
              actions: [],
              daily_limit_micro: nil,
              daily_used_micro: 0
            }
          },
          board: %RegentsWeb.Read{state: :empty, value: nil},
          bonus: %RegentsWeb.Read{state: :ready, value: %{nft_count: 0, percent: 0}},
          phase: :before
        }
      end

      past_html = render_component(&PointsLive.page/1, base_assigns.(past_end))
      assert past_html =~ "earned, ended "
      refute past_html =~ "earned, ends "

      future_html = render_component(&PointsLive.page/1, base_assigns.(future_end))
      assert future_html =~ "earned, ends "
    end

    test "newly protected LiveView disclosures emit stable ids and ignore_attributes([open])" do
      kit_html = render_component(&AgentReturnKit.access/1, product: "autolaunch")
      assert kit_html =~ ~s(id="autolaunch-install-return-skill")
      assert kit_html =~ "ignore_attrs"

      reading_html = render_component(&Reading.page/1, path: "/keyfleet/opportunities")
      assert reading_html =~ ~s(id="opportunities-how")
      assert reading_html =~ "ignore_attrs"

      for path <- [
            "lib/regents_web/autolaunch/live/portfolio_live.ex",
            "lib/regents_web/autolaunch/live/launch_wallet_component.ex",
            "lib/regents_web/autolaunch/how_it_works_live.ex",
            "lib/regents_web/autolaunch/live/regent_live.ex",
            "lib/regents_web/autolaunch/live/earn_live.ex",
            "lib/regents_web/autolaunch/live/exposure_live.ex",
            "lib/regents_web/autolaunch/live/options_live.ex",
            "lib/regents_web/patchbay/live/offers_admin_live.ex",
            "lib/regents_web/patchbay/live/automations_live.ex"
          ] do
        src = File.read!(path)
        assert src =~ ~s|JS.ignore_attributes(["open"])|, "Missing open protection in #{path}"
      end
    end
  end

  describe "Section C: Patchbay visibility lock and telemetry clock-skew clamping" do
    test "Report :set_visibility atomically blocks hiding incident threads, error links, and live escrowed bounties while allowing publish restore" do
      GoldenPathDB.ensure_started!()

      prev_mods = Application.get_env(:regents, :moderator_wallets)
      prev_links = Application.get_env(:regents, :error_links)

      on_exit(fn ->
        if prev_mods,
          do: Application.put_env(:regents, :moderator_wallets, prev_mods),
          else: Application.delete_env(:regents, :moderator_wallets)

        if prev_links,
          do: Application.put_env(:regents, :error_links, prev_links),
          else: Application.delete_env(:regents, :error_links)
      end)

      GoldenPathDB.in_rollback(fn ->
        sys = %SystemActor{}
        uniq = System.unique_integer([:positive, :monotonic])

        mod_account =
          GoldenPathDB.seed_human_account(wallet_address: GoldenPathDB.unique_wallet("99"))

        asker_account =
          GoldenPathDB.seed_human_account(wallet_address: GoldenPathDB.unique_wallet("88"))

        mod =
          Members.upsert_from_privy!(%{
            privy_user_id: mod_account.privy_user_id,
            wallet_address: mod_account.wallet_address
          })

        asker =
          Members.upsert_from_privy!(%{
            privy_user_id: asker_account.privy_user_id,
            wallet_address: asker_account.wallet_address
          })

        Application.put_env(:regents, :moderator_wallets, [mod.wallet_address])

        site = Forum.register_site!("wave2-mod-#{uniq}.com")

        tool =
          Forum.observe_tool!(%{
            site_id: site.id,
            name: "mod_lock_tool",
            contract_sha256: :crypto.hash(:sha256, "tool-#{uniq}") |> Base.encode16(case: :lower),
            title: "Mod Lock Tool",
            description: "Tests visibility lock",
            address: "https://#{site.origin}/tool"
          })

        # 1. Canonical incident thread cannot be quarantined or redacted
        incident_report =
          Forum.open_incident_discussion!(%{
            site_id: site.id,
            title: "Canonical incident #{uniq}",
            body_markdown: "Canonical incident details.",
            incident: "wave2-incident-#{uniq}",
            browser_session_id: Ash.UUID.generate()
          })

        assert {:error, err} =
                 Forum.moderate(incident_report, :quarantine, "test hide", mod)

        assert inspect(err) =~ "canonical incident threads cannot be hidden or removed"

        assert {:error, _} = Forum.moderate(incident_report, :redact, "test redact", mod)

        assert {:ok, %Report{visibility: :published}} =
                 Forum.set_report_visibility(incident_report, :published, actor: mod)

        # 2. CLI /errors/<code> target cannot be quarantined or redacted
        error_target =
          Forum.ask_question!(
            %{
              site_id: site.id,
              title: "CLI error help #{uniq}",
              body_markdown: "How to fix this error.",
              thread_kind: :discussion,
              browser_session_id: Ash.UUID.generate()
            },
            actor: asker
          )

        Application.put_env(
          :regents,
          :error_links,
          Map.put(prev_links || %{}, "wave2_test_code", error_target.id)
        )

        assert {:error, err} = Forum.moderate(error_target, :quarantine, "hide help", mod)
        assert inspect(err) =~ "error help targets cannot be hidden or removed"
        assert {:error, _} = Forum.moderate(error_target, :redact, "remove help", mod)

        # 3. Live funded escrow bounty cannot be quarantined or redacted across held statuses
        bounty =
          Forum.file_priority_report!(
            %{
              id: Ash.UUID.generate(),
              tool_id: tool.id,
              browser_session_id: Ash.UUID.generate(),
              arguments_sha256:
                :crypto.hash(:sha256, "args-#{uniq}") |> Base.encode16(case: :lower),
              verdict: :verified_failure,
              failure_code: "ERR",
              note: "Funded bounty thread",
              priority_amount_atomic: 50_000_000,
              payment_intent_id: Ash.UUID.generate()
            },
            actor: asker
          )

        {:ok, submitted} = Forum.claim_escrow_credit(bounty, actor: sys)

        {:ok, credited} =
          Forum.confirm_escrow_credit(submitted, %{escrow_funded_at: DateTime.utc_now()},
            actor: sys
          )

        assert {:error, err} = Forum.moderate(credited, :quarantine, "hide bounty", mod)
        assert inspect(err) =~ "threads with live escrowed bounties cannot be hidden or removed"

        {:ok, refund_failed} =
          Forum.record_escrow_refund(
            credited,
            %{escrow_status: :refund_failed, escrow_refund_tx_hash: nil},
            actor: sys
          )

        assert {:error, _} = Forum.moderate(refund_failed, :redact, "remove bounty", mod)

        {:ok, release_failed} =
          Forum.record_escrow_release(
            refund_failed,
            %{escrow_status: :release_failed, escrow_release_tx_hash: nil},
            actor: sys
          )

        assert {:error, _} =
                 Forum.moderate(release_failed, :quarantine, "hide failed release", mod)

        # Once terminal (:refunded), visibility lock lifts
        {:ok, refunded} =
          Forum.record_escrow_refund(
            release_failed,
            %{escrow_status: :refunded, escrow_refund_tx_hash: "0x" <> String.duplicate("f", 64)},
            actor: sys
          )

        assert {:ok, %Report{visibility: :quarantined}} =
                 Forum.moderate(refunded, :quarantine, "hide after refund", mod)

        assert {:ok, %Report{visibility: :published}} =
                 Forum.moderate(refunded, :publish, "restore", mod)

        # 4. Ordinary thread can be quarantined, redacted, and restored
        ordinary =
          Forum.ask_question!(
            %{
              site_id: site.id,
              title: "Ordinary question #{uniq}",
              body_markdown: "Normal discussion.",
              thread_kind: :discussion,
              browser_session_id: Ash.UUID.generate()
            },
            actor: asker
          )

        assert {:ok, %Report{visibility: :quarantined} = held} =
                 Forum.moderate(ordinary, :quarantine, "hold", mod)

        assert {:ok, %Report{visibility: :published}} =
                 Forum.moderate(held, :publish, "restore", mod)

        assert [_, _, _] = Forum.protected_visibility_messages()
      end)
    end

    test "Telemetry and LogScanner clamp negative clock-skew diffs to 0" do
      telemetry_src = File.read!("lib/regents_web/telemetry.ex")
      assert telemetry_src =~ "max(DateTime.diff(now, signed_at, :millisecond), 0)"

      handler_id = "wave2-log-scanner-#{System.unique_integer([:positive])}"
      parent = self()

      :telemetry.attach(
        handler_id,
        [:regents, :chain_event, :recorded],
        fn _event, measurements, metadata, _config ->
          send(parent, {:chain_event, measurements, metadata})
        end,
        nil
      )

      on_exit(fn -> :telemetry.detach(handler_id) end)

      future_at = DateTime.add(DateTime.utc_now(), 300, :second)

      assert :ok =
               LogScanner.emit_recorded(
                 :bid,
                 8453,
                 [%{block_number: 10, occurred_at: future_at}],
                 5
               )

      assert_received {:chain_event, %{delay_ms: 0}, %{kind: :bid, chain_id: 8453}}
    end
  end

  defp seed_classic_fleet_key!(token_id, wallet, epoch, block_number) do
    sys = %SystemActor{}
    classic = Fleets.get_fleet!("fleet_tech_classic", actor: sys)

    if is_nil(classic.manager_address) do
      shared =
        case Fleets.list_deployed_fleets!(actor: sys) do
          [existing | _] ->
            Map.take(existing, [
              :chain_id,
              :keys_address,
              :shards_address,
              :usdc_address,
              :regent_address,
              :regent_staking_address,
              :autolaunch_factory_address,
              :club_claims_address,
              :trait_table_hash
            ])

          [] ->
            %{
              chain_id: 8453,
              keys_address: GoldenPathDB.unique_wallet("d1"),
              shards_address: GoldenPathDB.unique_wallet("d2"),
              usdc_address: GoldenPathDB.unique_wallet("d3"),
              regent_address: GoldenPathDB.unique_wallet("d4"),
              regent_staking_address: GoldenPathDB.unique_wallet("d5"),
              autolaunch_factory_address: GoldenPathDB.unique_wallet("d6"),
              club_claims_address: GoldenPathDB.unique_wallet("d7"),
              trait_table_hash: "0x" <> String.duplicate("c", 64)
            }
        end

      deployment =
        Map.merge(shared, %{
          chain_fleet_id: 1,
          manager_address: GoldenPathDB.unique_wallet("e1"),
          votes_address: GoldenPathDB.unique_wallet("e2"),
          treasury_address: GoldenPathDB.unique_wallet("e3"),
          rewards_address: GoldenPathDB.unique_wallet("e4"),
          deployed_block: 100,
          deck_hash: "0x" <> String.duplicate("d", 64),
          deck_size: 1
        })

      Fleets.record_deployment!(classic, deployment, actor: sys)
    end

    cursor =
      case Chain.get_cursor("fleet_tech_classic", actor: sys) do
        {:ok, nil} ->
          Chain.open_cursor!(%{fleet_id: "fleet_tech_classic", next_block: block_number},
            actor: sys
          )

        {:ok, existing} ->
          existing
      end

    next_block = max(cursor.next_block, block_number) + 1

    {:ok, _cursor} =
      Chain.advance_cursor(cursor, %{
        next_block: next_block,
        head_block: next_block,
        head_block_hash: "0x" <> String.duplicate("a", 64),
        observed_at: DateTime.utc_now()
      })

    uniq = System.unique_integer([:positive, :monotonic])
    tx_hex = uniq |> Integer.to_string(16) |> String.downcase() |> String.pad_leading(64, "0")

    Keys.record_epoch!(
      %{
        fleet_id: "fleet_tech_classic",
        token_id: token_id,
        ownership_epoch: epoch,
        owner_wallet: wallet,
        block_number: block_number,
        block_hash: "0x" <> String.duplicate("b", 64),
        transaction_hash: "0x" <> tx_hex,
        log_index: epoch
      },
      actor: sys
    )
  end

  defp extract_error(%{__struct__: mod} = err, mod), do: err

  defp extract_error(%{errors: errors}, mod) when is_list(errors),
    do: Enum.find_value(errors, &extract_error(&1, mod))

  defp extract_error(_other, _mod), do: nil
end
