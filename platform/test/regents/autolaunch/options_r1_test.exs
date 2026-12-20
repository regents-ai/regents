defmodule Regents.Autolaunch.OptionsR1Test do
  use ExUnit.Case, async: false

  alias Regents.Account.Actors.{Agent, Human}
  alias Regents.Autolaunch.Chain.Abi
  alias Regents.Autolaunch.Options
  alias Regents.Autolaunch.Options.Adapters.{Greek, V2}
  alias Regents.Autolaunch.Options.{Compare, Config, Math, Service}

  @fixture_path Path.expand(
                  "../../fixtures/autolaunch/Autolaunch-Greek-Base-2026-12-16.json",
                  __DIR__
                )
  @fixture @fixture_path |> File.read!() |> Jason.decode!()
  @cbbtc "0xcbb7c0000ab88b473b1f5afd9ef808440eed33bf"
  @amznc "0xb200000000000000000000d9192b6b456483c2e8"
  @wallet "0x0000000000000000000000000000000000000042"
  @other_wallet "0x0000000000000000000000000000000000000099"
  @active_factory "0x999999999999c45b20e740009ae8aa33ddc50d55"
  @retired_factory "0x9999999999906a9a5b3cfb1151ac6812b3042191"
  @now_s 1_797_444_769

  @env_keys [
    :autolaunch_options,
    :autolaunch_options_greek,
    :autolaunch_options_greek_writes,
    :autolaunch_options_greek_buyback,
    :autolaunch_options_greek_settlement,
    :autolaunch_options_greek_create,
    :autolaunch_options_r3_book,
    :autolaunch_options_admitted_assets,
    :autolaunch_options_greek_active_factories,
    :autolaunch_options_greek_retired_factories,
    :autolaunch_options_fixture_path
  ]

  @forbidden_keys MapSet.new(~w(
    calldata private_key signature transaction_request steps spender authorization
  ))

  setup do
    previous = Enum.map(@env_keys, &{&1, Application.fetch_env(:regents, &1)})
    Enum.each(@env_keys, &Application.delete_env(:regents, &1))

    on_exit(fn ->
      for {key, stored} <- previous do
        case stored do
          {:ok, value} -> Application.put_env(:regents, key, value)
          :error -> Application.delete_env(:regents, key)
        end
      end
    end)

    :ok
  end

  defp usdc, do: Abi.usdc_address() |> String.downcase()

  describe "default-off capability flags" do
    test "all 7 capability flags default off and sub-flags stay off without master" do
      for {_flag, enabled?} <- Config.flags_snapshot() do
        refute enabled?
      end

      Application.put_env(:regents, :autolaunch_options_greek, :on)
      Application.put_env(:regents, :autolaunch_options_greek_writes, :on)
      refute Config.enabled?()
      refute Config.greek_enabled?()
      refute Config.greek_writes_enabled?()
      refute Config.r3_book_enabled?()

      Application.put_env(:regents, :autolaunch_options, :on)
      assert Config.enabled?()
      assert Config.greek_enabled?()
      assert Config.base_chain_id() == 8453
    end
  end

  describe "T01 historical Greek fixture replay" do
    test "loads 18 unique series (9 calls, 9 puts, 14 positive indicative) with no execution" do
      Application.put_env(:regents, :autolaunch_options, :on)

      opts = [fixture: @fixture_path, native_books: [@fixture["native"]], now_s: @now_s]

      assert {:ok, res} =
               Options.options_markets(%{},
                 actor: %{role: :public},
                 context: %{options_opts: opts}
               )

      assert res.chain_id == 8453
      assert res.executable == false
      assert res.atomic_roll_enabled == false
      assert res.buy_to_open_enabled == false
      assert res.partial == false
      assert res.incomplete == false
      assert res.total == 18

      rows = res.markets
      assert Enum.count_until(rows, 19) == 18
      assert rows |> Enum.map(& &1.instrument) |> Enum.uniq() |> Enum.count_until(19) == 18
      assert rows |> Enum.count(&(&1.option_type == "call")) == 9
      assert rows |> Enum.count(&(&1.option_type == "put")) == 9
      assert rows |> Enum.count(& &1.has_positive_indicative_bid) == 14

      for row <- rows do
        assert row.executable == false
        assert row.new_orders_allowed == false
        assert row.buy_to_open_enabled == false
        assert row.atomic_roll_enabled == false
        assert row.exercise_window_s == 3_600
        assert row.boundary == "inclusive"
        refute row.price_kind in ["firm_quote", "filled"]

        assert {:ok, encoded} =
                 Math.encode_strike_raw(row.option_type, row.strike_usdc_per_underlying)

        assert Integer.to_string(encoded) == row.strike_raw
      end

      assert_no_forbidden_keys(res)

      # Cursor pagination returns disjoint slices cleanly
      assert {:ok, p1} = Service.markets(%{"limit" => 10}, opts)
      assert Enum.count_until(p1.markets, 11) == 10
      assert is_binary(p1.next_cursor)
      assert {:ok, p2} = Service.markets(%{"limit" => 10, "cursor" => p1.next_cursor}, opts)
      assert Enum.count_until(p2.markets, 9) == 8
      assert p2.next_cursor == nil
    end

    test "chains response ignores upstream roll=true and enforces atomic_roll_enabled: false" do
      transport = fn _url ->
        {:ok,
         %{
           "chains" => [
             %{
               "chainId" => 8453,
               "roll" => true,
               "capabilities" => %{"roll" => true, "preview" => true}
             }
           ]
         }}
      end

      assert {:ok, %{atomic_roll_enabled: false, chains: [chain]}} =
               Greek.fetch_chains(transport: transport)

      assert chain["atomic_roll_enabled"] == false
      assert chain["roll_reported_by_upstream"] == true
      assert chain["capabilities"]["roll"] == false
    end
  end

  describe "T02 pagination, dedup, symbol collisions, and retired factory filtering" do
    test "deduplicates addresses, stops on repeated cursor, flags collisions, hides retired rows" do
      calls = :counters.new(1, [:atomics])
      inst_a = "0x1111111111111111111111111111111111111111"
      inst_b = "0x2222222222222222222222222222222222222222"
      inst_ret = "0x3333333333333333333333333333333333333333"
      tok_1 = "0xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
      tok_2 = "0xbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"

      page1 = %{
        "updatedAt" => "2026-12-16T18:10:00Z",
        "nextCursor" => "cursor-loop",
        "items" => [
          sample_instrument(inst_a, @active_factory, tok_1, "DUP", true),
          sample_instrument(String.upcase(inst_a), @active_factory, tok_1, "DUP", true)
        ]
      }

      page2 = %{
        "updatedAt" => "2026-12-16T18:10:00Z",
        "nextCursor" => "cursor-loop",
        "items" => [
          sample_instrument(inst_b, @active_factory, tok_2, "DUP", true),
          sample_instrument(inst_ret, @retired_factory, tok_1, "DUP", true)
        ]
      }

      transport = fn url ->
        cond do
          String.contains?(url, "/instruments") and not String.contains?(url, "cursor=") ->
            :counters.add(calls, 1, 1)
            {:ok, page1}

          String.contains?(url, "cursor=cursor-loop") ->
            :counters.add(calls, 1, 1)
            {:ok, page2}

          true ->
            {:ok, %{}}
        end
      end

      assert {:ok, inst} =
               Greek.fetch_instruments(
                 transport: transport,
                 active_factories: [@active_factory],
                 retired_factories: [@retired_factory]
               )

      assert :counters.get(calls, 1) == 2
      assert inst.incomplete == true
      assert inst.reason == "repeated_cursor"
      assert Enum.count_until(inst.series, 4) == 3

      by_addr = Map.new(inst.series, &{&1.instrument, &1})
      assert by_addr[inst_a].symbol_collision == true
      assert by_addr[inst_b].symbol_collision == true
      assert by_addr[inst_a].underlying != by_addr[inst_b].underlying
      assert by_addr[inst_ret].retired == true
      assert by_addr[inst_ret].can_sell == true
      assert by_addr[inst_ret].new_orders_allowed == false
      assert by_addr[inst_ret].reason == "retired_market"

      # Default Service.markets hides retired series; include_retired=true shows it
      Application.put_env(:regents, :autolaunch_options, :on)
      Application.put_env(:regents, :autolaunch_options_greek, :on)

      full_transport = fn url ->
        cond do
          String.contains?(url, "/instruments") -> transport.(url)
          String.contains?(url, "/options") -> {:ok, %{"options" => []}}
          String.contains?(url, "/assets") -> {:ok, %{"assets" => []}}
          String.contains?(url, "/chains") -> {:ok, %{"chains" => []}}
          true -> {:error, :unexpected_url}
        end
      end

      svc_opts = [
        transport: full_transport,
        native_books: [],
        active_factories: [@active_factory],
        retired_factories: [@retired_factory],
        now_s: @now_s
      ]

      assert {:ok, default_res} = Service.markets(%{}, svc_opts)
      assert default_res.incomplete == true
      assert "repeated_cursor" in default_res.reasons
      assert Enum.count_until(default_res.markets, 3) == 2
      refute Enum.any?(default_res.markets, & &1.retired)

      assert {:ok, all_res} = Service.markets(%{"include_retired" => true}, svc_opts)
      assert Enum.count_until(all_res.markets, 4) == 3
      retired_row = Enum.find(all_res.markets, & &1.retired)
      assert retired_row.instrument == inst_ret
      assert retired_row.new_orders_allowed == false

      # Positions retain retired-factory holdings by default
      pos_transport = fn url ->
        assert String.contains?(url, "/wallets/#{@wallet}/positions")

        {:ok,
         %{
           "updatedAt" => "2026-12-16T18:12:00Z",
           "positions" => [
             %{
               "instrument" => inst_ret,
               "factory" => @retired_factory,
               "underlying" => tok_1,
               "underlyingSymbol" => "DUP",
               "optionType" => "call",
               "balance" => "100000000",
               "strike" => "260",
               "expiration" => @now_s + 3_600,
               "exerciseDeadline" => @now_s + 7_200,
               "calldata" => "0xdeadbeef"
             }
           ]
         }}
      end

      actor = %Human{human_account_id: 1, wallet_addresses: [@wallet]}

      assert {:ok, pos_res} =
               Service.positions(actor, %{},
                 wallet_resolver: fn _, _ -> {:ok, @wallet} end,
                 native_positions_reader: fn _ -> {:ok, []} end,
                 transport: pos_transport,
                 active_factories: [@active_factory],
                 retired_factories: [@retired_factory],
                 now_s: @now_s
               )

      assert [pos] = pos_res.positions
      assert pos.retired == true
      assert pos.settlement_only == true
      assert pos.new_orders_allowed == false
      assert pos.next_action == "settle_or_redeem"
      assert_no_forbidden_keys(pos_res)
    end
  end

  describe "T03 Walkthrough A empty native AMZNc book with quotable Greek stock" do
    test "reports no funded bids and indicative preview support without fabricating series" do
      Application.put_env(:regents, :autolaunch_options, :on)
      opts = [fixture: @fixture_path, native_books: [@fixture["native"]], now_s: @now_s]

      assert {:ok, preview} =
               Service.preview(
                 %{
                   "intent" => "sell_covered_call",
                   "underlying" => "AMZNc",
                   "amount" => "1",
                   "strike_usdc_per_underlying" => "260"
                 },
                 opts
               )

      assert preview.executable == false
      assert preview.underlying == @amznc
      assert preview.underlying_decimals == 8
      assert preview.collateral_amount_raw == "100000000"
      assert preview.empty_book_notice == "No funded bids for these terms"
      assert preview.v2_list_url == "/autolaunch/stock/covered-call"
      assert preview.indicative_preview_supported == true
      assert preview.matching_offers == []
      assert preview.different_terms == []
      assert preview.price_kind == "none"
      assert "no_bid" in preview.reasons
      assert_no_forbidden_keys(preview)
    end
  end

  describe "T04 offer comparison policy" do
    test "separates 1h vs 24h windows with exact headline and blocks mismatched best_price" do
      base = %{
        chain_id: 8453,
        venue: "covered_calls_v2",
        underlying: @amznc,
        settlement_asset: usdc(),
        option_type: "call",
        direction: "sell",
        amount_raw: "100000000",
        strike_usdc_per_underlying: "260",
        style: "european",
        expiry_s: 1_798_185_600,
        exercise_deadline_s: 1_798_272_000,
        exercise_window_s: 86_400,
        multiplier: "1000000000000000000",
        delivery_terms: "physical"
      }

      greek_1h =
        Map.merge(base, %{
          id: "g-1h",
          venue: "greek",
          exercise_deadline_s: 1_798_189_200,
          exercise_window_s: 3_600,
          price_kind: "indicative_price",
          indicative_bid: "9.0"
        })

      diff_mult =
        Map.merge(base, %{
          id: "g-mult",
          venue: "greek",
          multiplier: "2000000000000000000",
          price_kind: "funded_bid",
          price_raw: "12000000"
        })

      diff_settle =
        Map.merge(base, %{
          id: "g-settle",
          venue: "greek",
          settlement_asset: "0x4200000000000000000000000000000000000006",
          price_kind: "funded_bid",
          price_raw: "15000000"
        })

      part = Compare.partition_offers(base, [greek_1h, diff_mult, diff_settle])
      assert part.matched == []
      assert part.best_price_offer_id == nil
      assert Enum.count_until(part.different_terms, 4) == 3

      [o_1h | _] = part.different_terms
      assert o_1h.comparison.comparable == false
      assert o_1h.comparison.best_price_allowed == false
      assert o_1h.comparison.headline == "You would have 1 hour to exercise instead of 24."
      assert Enum.count_until(o_1h.comparison.structural_differences, 5) == 4
    end

    test "refuses best_price across different price_kinds even when economic terms match" do
      target = %{
        chain_id: 8453,
        underlying: @amznc,
        settlement_asset: usdc(),
        option_type: "call",
        direction: "sell",
        amount_raw: "100000000",
        strike_usdc_per_underlying: "260",
        style: "european",
        expiry_s: 1_798_185_600,
        exercise_deadline_s: 1_798_272_000,
        exercise_window_s: 86_400,
        multiplier: "1000000000000000000",
        delivery_terms: "physical"
      }

      a = Map.merge(target, %{id: "a", price_kind: "funded_bid", price_raw: "5000000"})
      b = Map.merge(target, %{id: "b", price_kind: "indicative_price", indicative_bid: "7000000"})

      part = Compare.partition_offers(target, [a, b])
      assert Enum.count_until(part.matched, 3) == 2
      assert part.best_price_offer_id == nil
    end
  end

  describe "T05 exact integer math, fee comparison, and exercise boundaries" do
    test "Walkthrough B (0.01 cbBTC put @ 45000, 0.04 indication) matches exact raw values" do
      Application.put_env(:regents, :autolaunch_options, :on)
      opts = [fixture: @fixture_path, native_books: [], now_s: @now_s]

      assert {:ok, res} =
               Service.preview(
                 %{
                   "intent" => "sell_cash_secured_put",
                   "underlying" => @cbbtc,
                   "amount" => "0.01",
                   "strike_usdc_per_underlying" => "45000",
                   "indication_per_collateral_unit" => "0.04",
                   "expiry_s" => 1_798_185_600,
                   "exercise_deadline_s" => 1_798_189_200
                 },
                 opts
               )

      assert res.executable == false
      assert res.underlying_decimals == 8
      assert res.underlying_amount_raw == "1000000"
      assert res.collateral == usdc()
      assert res.collateral_decimals == 6
      assert res.collateral_amount_raw == "450000000"
      assert res.gross_premium_usdc_raw == "18000000"
      assert res.strike_raw == "22222222222222"
      assert res.effective_cost_before_fees_usdc_raw == "432000000"
      assert res.price_kind == "indicative"
      assert res.price_label == "Indicative price"

      assert res.summary_text ==
               "You lock 450 USDC. If fully exercised, you receive approximately 0.01 cbBTC. " <>
                 "Its market value could fall below 450 USDC."

      assert [matched] = res.matching_offers
      assert matched.instrument == "0x07ae24a2847d21fe6ef99d95729c3adc3db6b51b"
      assert_no_forbidden_keys(res)
    end

    test "fee comparison highlights different bases (50000 V2 vs 260000 hypothetical Greek)" do
      fees =
        Math.fee_comparison(
          strike_usdc_raw: 260_000_000,
          gross_premium_usdc_raw: 5_000_000,
          underlying_raw: 100_000_000,
          greek_redemption_fee_bps: 10
        )

      assert fees.fee_bases_differ == true
      assert fees.v2_fee_basis == "premium"
      assert fees.v2_fee_bps == 100
      assert fees.v2_premium_fee_usdc_raw == 50_000
      assert fees.v2_net_premium_usdc_raw == 4_950_000
      assert fees.greek_fee_basis == "redemption_payout"
      assert fees.greek_exercise_fee_usdc_raw == 260_000
      assert fees.greek_return_collateral_fee_raw == 100_000
    end

    test "tiny sizes across 6, 8, and 18 decimals round collateral up with zero floats" do
      assert {:ok, 1} = Math.parse_positive_decimal_raw("0.000001", 6)
      assert {:ok, 1} = Math.parse_positive_decimal_raw("0.00000001", 8)
      assert {:ok, 1} = Math.parse_positive_decimal_raw("0.000000000000000001", 18)
      assert Math.put_collateral_raw(1, 6, 1) == 1
      assert Math.put_collateral_raw(1, 8, 1) == 1
      assert Math.put_collateral_raw(1, 18, 1) == 1
      assert :error = Math.parse_positive_decimal_raw("0", 6)
      assert :error = Math.parse_positive_decimal_raw("1e-6", 6)
    end

    test "exercise boundary is inclusive for Greek, exclusive for V2, pause never extends" do
      exp = 1_798_185_600
      dl = 1_798_189_200

      assert %{stage: :before_expiry, open: false} =
               Math.exercise_boundary("greek", exp, dl, exp - 1)

      assert %{stage: :exercise, open: true, boundary: "inclusive"} =
               Math.exercise_boundary("greek", exp, dl, dl)

      assert %{stage: :closed, open: false} =
               Math.exercise_boundary("greek", exp, dl, dl + 1)

      assert %{stage: :exercise, open: false, paused: true, reason: "action_paused"} =
               Math.exercise_boundary("greek", exp, dl, dl, true)

      assert %{stage: :closed, open: false, paused: true} =
               Math.exercise_boundary("greek", exp, dl, dl + 1, true)

      assert %{stage: :exercise, open: true, boundary: "exclusive"} =
               Math.exercise_boundary("covered_calls_v2", exp, dl, dl - 1)

      assert %{stage: :closed, open: false, boundary: "exclusive"} =
               Math.exercise_boundary("covered_calls_v2", exp, dl, dl)
    end
  end

  describe "T06 degraded isolation and staleness" do
    test "maker feed failure leaves healthy V2 data intact; RPC failure leaves Greek intact" do
      Application.put_env(:regents, :autolaunch_options, :on)
      Application.put_env(:regents, :autolaunch_options_greek, :on)

      assert {:ok, v2_only} =
               Service.markets(%{},
                 transport: fn _url -> {:error, :timeout} end,
                 native_books: [@fixture["native"]],
                 now_s: @now_s
               )

      assert v2_only.partial == true
      assert v2_only.venues.covered_calls_v2.status == "ok"
      assert v2_only.venues.greek.status == "unavailable"
      assert "source_unavailable" in v2_only.reasons

      assert {:ok, greek_only} =
               Service.markets(%{},
                 fixture: @fixture_path,
                 native_reader: fn _ -> {:error, :rpc_down} end,
                 now_s: @now_s
               )

      assert greek_only.partial == true
      assert greek_only.venues.covered_calls_v2.status == "unavailable"
      assert greek_only.venues.greek.status == "ok"
      assert greek_only.total == 18

      assert {:error, err} =
               Service.markets(%{},
                 transport: fn _url -> {:error, :timeout} end,
                 native_reader: fn _ -> {:error, :rpc_down} end,
                 now_s: @now_s
               )

      assert %{status: 503, code: "source_unavailable", retryable: true} =
               Options.extract_error(err)
    end

    test "positions sets dealer_offline when Greek position endpoint fails and keeps V2" do
      actor = %Human{human_account_id: 7, wallet_addresses: [@wallet]}

      v2_pos = %{
        id: "v2:1",
        venue: "covered_calls_v2",
        expiry_s: @now_s + 100,
        exercise_deadline_s: @now_s + 200
      }

      assert {:ok, res} =
               Service.positions(actor, %{},
                 wallet_resolver: fn _, _ -> {:ok, @wallet} end,
                 native_positions_reader: fn _ -> {:ok, [v2_pos]} end,
                 greek_positions_reader: fn _, _ -> {:error, :dealer_down} end,
                 now_s: @now_s
               )

      assert res.dealer_offline == true
      assert res.partial == true
      assert res.venues.greek.status == "unavailable"
      assert [pos] = res.positions
      assert pos.venue == "covered_calls_v2"
      assert pos.buyback_available == false
      assert [warn] = res.deadline_warnings
      assert warn.kind == "deadline_approaching"
    end

    test "V2.normalize_book marks books older than 300s stale" do
      fresh = V2.normalize_book(@fixture["native"], @now_s)
      refute fresh.stale

      stale = V2.normalize_book(@fixture["native"], @now_s + 301)
      assert stale.stale
    end

    test "Greek.merge_maker_indications marks indications older than 15s stale" do
      fixture = Greek.from_fixture(@fixture)
      [first | _] = fixture.series
      now_s = 1_797_444_769
      stale_ts = DateTime.from_unix!(now_s - 20) |> DateTime.to_iso8601()

      [merged] =
        Greek.merge_maker_indications(
          [first],
          [%{"instrument" => first.instrument, "bid" => "1.25", "updatedAt" => stale_ts}],
          now_s: now_s
        )

      assert merged.stale == true
    end
  end

  describe "T07 domain policy and wallet scoping" do
    test "enforces flag gate, actor roles, pairing, and wrong_wallet rejection" do
      public = %{role: :public}
      connected_app = %{role: :connected_app}
      human = %Human{human_account_id: 1, wallet_addresses: [@wallet]}

      unpaired = %Agent{
        wallet_address: @wallet,
        chain_id: 8453,
        verification_method: :erc8004,
        audience: "regents.sh",
        role: :agent,
        pairing: :none
      }

      paired = %Agent{
        wallet_address: @wallet,
        chain_id: 8453,
        verification_method: :erc8004,
        audience: "regents.sh",
        role: :agent,
        pairing: :paired,
        human_account_id: 1
      }

      refute Options.can_options_markets?(public, %{})
      refute Options.can_options_preview?(public, %{})
      refute Options.can_options_positions?(human, %{})

      Application.put_env(:regents, :autolaunch_options, :on)

      assert Options.can_options_markets?(public, %{})
      assert Options.can_options_markets?(nil, %{})
      assert Options.can_options_preview?(public, %{})
      refute Options.can_options_markets?(connected_app, %{})
      refute Options.can_options_preview?(connected_app, %{})

      refute Options.can_options_positions?(nil, %{})
      refute Options.can_options_positions?(public, %{})
      refute Options.can_options_positions?(connected_app, %{})
      refute Options.can_options_positions?(unpaired, %{})
      assert Options.can_options_positions?(human, %{})
      assert Options.can_options_positions?(paired, %{})

      assert {:error, err} =
               Service.positions(human, %{"wallet" => @other_wallet},
                 wallet_resolver: fn _, _ -> {:error, :wrong_signer} end
               )

      assert %{status: 403, code: "wrong_wallet"} = Options.extract_error(err)
    end

    test "Greek.load_snapshot caches live snapshots via single-flight Cachex" do
      Application.put_env(:regents, :autolaunch_options, :on)
      Application.put_env(:regents, :autolaunch_options_greek, :on)

      cache_name = Regents.Autolaunch.Options.Adapters.GreekHoldings

      if Process.whereis(cache_name) == nil do
        start_supervised!({Cachex, name: cache_name})
      else
        Cachex.clear(cache_name)
      end

      calls = :counters.new(1, [:atomics])
      base_url = "https://cache-test-#{System.unique_integer([:positive])}.greek.local"

      transport = fn url ->
        :counters.add(calls, 1, 1)

        cond do
          String.contains?(url, "/chains") ->
            {:ok, %{"chains" => [%{"chainId" => 8453, "factory" => @active_factory}]}}

          String.contains?(url, "/instruments") ->
            {:ok, %{"items" => [], "updatedAt" => "2026-12-16T18:10:00Z"}}

          String.contains?(url, "/assets") ->
            {:ok, %{"assets" => []}}

          String.contains?(url, "/options") ->
            {:ok, %{"options" => []}}
        end
      end

      opts = [
        base_url: base_url,
        transport: transport,
        use_cache: true,
        active_factories: [@active_factory],
        retired_factories: [@retired_factory]
      ]

      assert {:ok, snap1} = Greek.load_snapshot(opts)
      assert {:ok, snap2} = Greek.load_snapshot(opts)
      assert {:ok, snap3} = Greek.load_snapshot(opts)
      assert snap1 == snap2
      assert snap2 == snap3
      # Exactly 4 endpoint calls once (not 12 across 3 snapshot loads)
      assert :counters.get(calls, 1) == 4
    end
  end

  defp sample_instrument(instrument, factory, underlying, symbol, can_sell) do
    %{
      "chainId" => 8453,
      "instrument" => instrument,
      "factory" => factory,
      "underlying" => underlying,
      "underlyingSymbol" => symbol,
      "optionType" => "call",
      "exerciseStyle" => "european",
      "strike" => "100",
      "strikeRaw" => "100000000000000000000",
      "expiration" => 1_798_185_600,
      "exerciseDeadline" => 1_798_189_200,
      "exerciseWindowSeconds" => 3_600,
      "collateral" => underlying,
      "collateralDecimals" => 8,
      "settlement" => usdc(),
      "settlementDecimals" => 6,
      "canSell" => can_sell,
      "canBuy" => false
    }
  end

  defp assert_no_forbidden_keys(%{} = map) do
    for {k, v} <- map do
      refute MapSet.member?(@forbidden_keys, to_string(k)), "forbidden key #{inspect(k)}"
      assert_no_forbidden_keys(v)
    end
  end

  defp assert_no_forbidden_keys(list) when is_list(list),
    do: Enum.each(list, &assert_no_forbidden_keys/1)

  defp assert_no_forbidden_keys(_other), do: :ok
end
