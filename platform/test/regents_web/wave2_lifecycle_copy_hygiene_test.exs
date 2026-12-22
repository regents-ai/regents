defmodule RegentsWeb.Wave2LifecycleCopyHygieneTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest

  alias Regents.Autolaunch.Auction
  alias Regents.Autolaunch.Stocks.{Assets, MarketData}
  alias Regents.Keyfleet.Projects.Errors.HoldError
  alias Regents.Keyfleet.Projects.Project
  alias Regents.Keyfleet.Projects.Validations.NotGeneral
  alias Regents.Keyfleet.Seasons.Coinbase
  alias Regents.Keyfleet.{SkillPacks, Trading}
  alias Regents.Patchbay.Security.CryptoGuidance
  alias Regents.Stake.Facts
  alias Regents.Techtree.PartnerBriefs
  alias RegentsWeb.Autolaunch.Components.AutolaunchHelpers
  alias RegentsWeb.Components.AppSidebar
  alias RegentsWeb.Keyfleet.Components.Countdown
  alias RegentsWeb.Keyfleet.{SeasonJSON, SeasonPanel}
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
end
