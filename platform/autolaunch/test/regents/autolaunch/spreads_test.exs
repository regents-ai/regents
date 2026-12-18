defmodule Regents.Autolaunch.Trade.SpreadsTest do
  use ExUnit.Case, async: true

  alias Regents.Autolaunch.Earn.Amount
  alias Regents.Autolaunch.Trade.{Catalog, Spreads}

  defp base(out),
    do: %{symbol: "AAPLc", amount_in: 100_000_000, in_decimals: 6, amount_out: out, decimals: 8}

  defp rh(out),
    do: %{symbol: "AAPL", amount_in: 100_000_000, in_decimals: 6, amount_out: out, decimals: 18}

  test "all sixteen verified dual-listed stocks have distinct addresses and a routed counterparty" do
    assert Enum.map(Spreads.pairs(), & &1.ticker) ==
             ~w(AAPL AMD AMZN CRCL GME GOOGL INTC META MSFT MSTR MU NVDA PLTR SNDK SPCX TSLA)

    for pair <- Spreads.pairs() do
      assert {:ok, %{decimals: 8} = b} = Catalog.find_asset(:base, pair.base_symbol)

      assert {:ok, %{decimals: 18, route: "0x" <> _} = r} =
               Catalog.find_asset(:robinhood, pair.robinhood_symbol)

      refute b.address == r.address
      assert {:ok, ^b} = Catalog.find_asset(:base, b.address)
    end
  end

  test "liquid Base-only stocks are searchable without a Robinhood spread pair while unverified COINc is excluded" do
    assert {:ok, %{category: "stock"}} = Catalog.find_asset(:base, "HOODc")
    assert {:ok, %{category: "stock"}} = Catalog.find_asset(:base, "NFLXc")
    assert {:error, :unknown_asset} = Catalog.find_asset(:base, "COINc")
    refute Enum.any?(Spreads.pairs(), &(&1.ticker in ["HOOD", "NFLX"]))
    assert Enum.any?(Spreads.pairs(), &(&1.ticker == "MU"))
    assert Enum.any?(Spreads.pairs(), &(&1.ticker == "PLTR"))
  end

  test "equal shares give exact parity across eight and eighteen decimals" do
    assert %{
             spread_bps: 0,
             direction: "neutral",
             cheaper_chain: "parity",
             base_price_usd: "250",
             robinhood_price_usd: "250"
           } =
             Spreads.compute_spread(base(40_000_000), rh(400_000_000_000_000_000))
  end

  test "signed midpoint is symmetric when the two prices trade places" do
    first = Spreads.compute_spread(base(40_000_000), rh(404_000_000_000_000_000))
    second = Spreads.compute_spread(base(40_400_000), rh(400_000_000_000_000_000))
    assert first.spread_bps == 99
    assert second.spread_bps == -99
    assert first.direction == "buy_robinhood_sell_base"
    assert second.direction == "buy_base_sell_robinhood"
  end

  test "non-terminating implied prices preserve their exact rational value on the wire" do
    row = Spreads.compute_spread(base(300_000_000), rh(10 ** 18))
    assert row.base_price_ratio == %{numerator: "100", denominator: "3"}
    assert row.base_price_usd == "33.333333333333333333"
    assert row.robinhood_price_ratio == %{numerator: "100", denominator: "1"}
  end

  test "a single smallest-unit difference beyond float precision still determines direction" do
    row = Spreads.compute_spread(base(100_000_000), rh(10 ** 18 + 1))
    assert row.spread_bps == 0
    assert row.cheaper_chain == "robinhood"

    assert row.robinhood_price_ratio == %{
             numerator: Integer.to_string(100 * 10 ** 18),
             denominator: Integer.to_string(10 ** 18 + 1)
           }
  end

  test "extreme price skew stays within the finite midpoint range" do
    assert %{spread_bps: 19_999} = Spreads.compute_spread(base(1), rh(10 ** 70))
    assert %{spread_bps: -19_999} = Spreads.compute_spread(base(10 ** 70), rh(1))
  end

  test "equal settlement notionals in different decimals remain comparable" do
    assert %{cheaper_chain: "parity"} =
             Spreads.compute_spread(base(10 ** 8), %{
               rh(10 ** 18)
               | in_decimals: 2,
                 amount_in: 10_000
             })
  end

  test "a one-unit difference in input notionals is refused" do
    assert {:error, :unbalanced_notional} =
             Spreads.compute_spread(base(200), %{rh(300) | amount_in: 100_000_001})
  end

  test "an explicit stale flag on either chain prevents a comparison" do
    assert {:error, :stale_quote} = Spreads.compute_spread(Map.put(base(1), :stale, true), rh(1))
    assert {:error, :stale_quote} = Spreads.compute_spread(base(1), Map.put(rh(1), :stale, true))
  end

  test "block pairs more than two minutes apart are stale without consulting the wall clock" do
    a = Map.put(base(20), :timestamp, 123)
    assert {:error, :stale_quote} = Spreads.compute_spread(a, Map.put(rh(50), :timestamp, 244))
    assert %{cheaper_chain: _} = Spreads.compute_spread(a, Map.put(rh(50), :timestamp, 243))
  end

  test "zero and negative raw inputs or outputs cannot produce prices" do
    for invalid <- [0, -1] do
      assert {:error, :nonpositive_quote} = Spreads.compute_spread(base(invalid), rh(1))

      assert {:error, :nonpositive_quote} =
               Spreads.compute_spread(base(1), %{rh(1) | amount_in: invalid})
    end
  end

  test "malformed quotes and out-of-range decimals fail without exponentiation" do
    for invalid <- [nil, %{}, base(1.2), %{base(1) | decimals: 256}, %{base(1) | in_decimals: -1}] do
      assert {:error, :invalid_quote} = Spreads.compute_spread(invalid, rh(1))
    end
  end

  test "quotes for different equities cannot generate an apparent opportunity" do
    assert {:error, :mismatched_symbols} =
             Spreads.compute_spread(base(5), %{rh(5) | symbol: "AMZN"})
  end

  describe "scan" do
    setup do
      {:ok, tasks: start_supervised!(Task.Supervisor)}
    end

    test "unfiltered scan uses $100 and calls both chains for every pair", %{tasks: tasks} do
      me = self()

      read = fn p ->
        send(me, {:read, p.chain, p.buy, p.amount})
        result(p)
      end

      assert {:ok, %{amount: "100", errors: [], spreads: rows}} = Spreads.scan(%{}, read, tasks)
      assert length(rows) == 16

      for pair <- Spreads.pairs() do
        assert_received {:read, :base, base_symbol, "100"} when base_symbol == pair.base_symbol

        assert_received {:read, :robinhood, rh_symbol, "100"}
                        when rh_symbol == pair.robinhood_symbol
      end

      assert Enum.all?(rows, &is_nil(&1.prepare))
    end

    test "both chains can start before either responds", %{tasks: tasks} do
      me = self()

      read = fn params ->
        send(me, {:ready, params.chain, self()})

        receive do
          :release -> result(params)
        end
      end

      scan = Task.async(fn -> Spreads.scan(%{symbols: "AAPL"}, read, tasks) end)
      assert_receive {:ready, :base, b}
      assert_receive {:ready, :robinhood, r}
      send(b, :release)
      send(r, :release)
      assert {:ok, %{errors: [], spreads: [_]}} = Task.await(scan)
    end

    test "filters normalize and deduplicate tickers including Base aliases", %{tasks: tasks} do
      assert {:ok, %{amount: "0.01", spreads: [a, b]}} =
               Spreads.scan(
                 %{"amount" => ".010", "symbols" => "aapl, AAPLc , msft"},
                 &result/1,
                 tasks
               )

      assert [a.ticker, b.ticker] == ["AAPL", "MSFT"]
    end

    test "invalid filters and unknown parameters fail before chain reads", %{tasks: tasks} do
      read = fn _ -> flunk("unexpected read") end

      for bad <- ["", "AAPL,bogus", [], [:AAPL], 3] do
        assert {:error, :invalid_symbols} = Spreads.scan(%{symbols: bad}, read, tasks)
      end

      assert {:error, :invalid_request} = Spreads.scan(%{fee: "50"}, read, tasks)

      for amount <- [100, nil, "0", "-10", "0.0000001", "1e3"] do
        assert {:error, :invalid_amount} = Spreads.scan(%{amount: amount}, read, tasks)
      end
    end

    test "loss of one chain preserves completed pairs and reports each failed leg", %{
      tasks: tasks
    } do
      read = fn
        %{buy: "AAPLc"} -> {:error, :no_liquidity}
        %{buy: "AAPL"} -> {:error, :rpc_timeout}
        params -> result(params)
      end

      assert {:ok, %{spreads: [%{ticker: "MSFT"}], errors: errors}} =
               Spreads.scan(%{symbols: ["MSFT", "AAPL"]}, read, tasks)

      assert errors == [
               %{ticker: "AAPL", chain: "base", reason: "no_liquidity"},
               %{ticker: "AAPL", chain: "robinhood", reason: "rpc_timeout"}
             ]
    end

    test "one missing venue retains the available buy observation without a direction", %{
      tasks: tasks
    } do
      read = fn
        %{chain: :base} -> {:error, :no_liquidity}
        request -> result(request)
      end

      assert {:ok, %{spreads: [], errors: [missing]}} =
               Spreads.scan(%{symbols: "NVDA"}, read, tasks)

      assert missing.chain == "base"
      assert missing.available_quote.robinhood.stock.chain_id == 4663
      assert missing.available_quote.robinhood.shares == "1"
      refute Map.has_key?(missing, :prepare)
    end

    test "stale or future chain heads cannot advertise an executable spread", %{tasks: tasks} do
      read = fn p ->
        {:ok, q} = result(p)
        offset = if p.chain == :base, do: -1000, else: 1000
        {:ok, update_in(q.block.timestamp, &(&1 + offset))}
      end

      assert {:ok, %{spreads: [], errors: [%{reason: "stale_quote"}, %{reason: "stale_quote"}]}} =
               Spreads.scan(%{symbols: "AAPL"}, read, tasks)
    end

    test "opposite spreads rank by absolute size and prepare a matched quantity on the other chain",
         %{tasks: tasks} do
      read = fn
        %{buy: "TSLAc"} = p -> result(p, 2 * 10 ** 8)
        %{buy: "AAPL"} = p -> result(p, 123_456_789_999_999_999 + 10 ** 18)
        p -> result(p)
      end

      assert {:ok, %{spreads: [tesla, apple]}} =
               Spreads.scan(%{symbols: "AAPL,TSLA"}, read, tasks)

      assert tesla.ticker == "TSLA"
      assert tesla.spread_bps < apple.spread_bps and abs(tesla.spread_bps) > apple.spread_bps
      assert tesla.prepare.buy == %{chain: "base", sell: "USDC", buy: "TSLAc", amount: "100"}
      assert tesla.prepare.sell == %{chain: "robinhood", sell: "TSLA", buy: "USDG", amount: "2"}
      assert apple.prepare.buy == %{chain: "robinhood", sell: "USDG", buy: "AAPL", amount: "100"}

      assert apple.prepare.sell == %{
               chain: "base",
               sell: "AAPLc",
               buy: "USDC",
               amount: "1.12345678"
             }

      refute Map.has_key?(apple, :rpc_opts)
    end
  end

  defp result(params, out \\ nil) do
    {:ok, buy} = Catalog.find_asset(params.chain, params.buy)
    {:ok, sell} = Catalog.find_asset(params.chain, params.sell)
    {:valid, units} = Amount.entry(params.amount, sell.decimals)

    {:ok,
     %{
       buy: buy,
       sell: sell,
       amount_in: units,
       best: %{amount_out: out || 10 ** buy.decimals},
       block: %{number: 10, hash: "0xabc", timestamp: System.system_time(:second)}
     }}
  end
end
