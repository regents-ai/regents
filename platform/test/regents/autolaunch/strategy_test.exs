defmodule Regents.Autolaunch.Trade.StrategyTest do
  use ExUnit.Case, async: true

  alias RegentChain.BuilderCode
  alias Regents.Autolaunch.Trade.Strategy

  defp plan(goal, more \\ %{}) do
    Strategy.plan(Map.merge(%{goal: goal, amount: "1000"}, more))
  end

  defp rotation(more), do: plan("stock_rotation", Map.merge(%{sell: "AAPL", buy: "NVDA"}, more))

  defp yield_row(result, product),
    do: Enum.find(result.comparison.candidates, &(&1.product == product))

  test "empty observations preserve unknown rate, uplift and gas recovery" do
    assert {:ok, result} = plan("optimize_yield")
    assert result.comparison.selected == nil
    assert Enum.all?(result.comparison.candidates, &is_nil(&1.observed_apy_bps))
    row = yield_row(result, "aave-usdc")
    assert row.uplift_bps == nil and row.gas_breakeven_days == nil

    assert Enum.any?(
             result.comparison.candidates,
             &(&1.product == "robinhood-morpho-steakhouse-usdg")
           )

    assert MapSet.new(result.comparison.candidates, & &1.protocol) ==
             MapSet.new(~w(Aave Morpho Compound Spark))
  end

  test "nonzero gas rounds the required holding period up even when it is below one day" do
    assert {:ok, plan} =
             plan("optimize_yield", %{
               asset: "USDC",
               current_apy_bps: 150,
               gas_usd: "0.01",
               vault_apys: ~s({"aave-usdc":200})
             })

    row = yield_row(plan, "aave-usdc")
    assert row.uplift_bps == 50 and row.gas_breakeven_days == 1
    assert plan.comparison.selected == nil
  end

  test "gas breakeven uses the rate difference in basis points and a year of days" do
    assert {:ok, result} =
             plan("optimize_yield", %{
               current_apy_bps: 200,
               gas_usd: "1.000001",
               vault_apys: %{"aave-usdc" => 300}
             })

    assert yield_row(result, "aave-usdc").gas_breakeven_days == 37
  end

  test "positive, zero and negative uplift are distinguished at zero gas" do
    assert {:ok, result} =
             plan("optimize_yield", %{
               current_apy_bps: 300,
               gas_usd: "0",
               vault_apys: %{"aave-usdc" => 400, "compound-usdc" => 300, "spark-susdc" => 250}
             })

    assert yield_row(result, "aave-usdc").gas_breakeven_days == 0
    assert yield_row(result, "compound-usdc").gas_breakeven_days == nil
    assert yield_row(result, "spark-susdc").uplift_bps == -50
    assert yield_row(result, "spark-susdc").gas_breakeven_days == nil
  end

  test "an unknown gas estimate is never treated as free" do
    assert {:ok, result} =
             plan("optimize_yield", %{current_apy_bps: 100, vault_apys: %{"spark-susdc" => 250}})

    assert yield_row(result, "spark-susdc").gas_breakeven_days == nil
  end

  test "malformed rates, bogus product ids and negative or excessive gas are rejected" do
    for arg <- [
          "[100]",
          "{",
          "null",
          %{"aave-usdc" => -1},
          %{"aave-usdc" => 50.5},
          %{"fake" => 5000}
        ] do
      assert {:error, :invalid_rates} = plan("optimize_yield", %{vault_apys: arg})
    end

    for gas <- ["-1", "0.0000001", false, "1e999", ""] do
      assert {:error, :invalid_gas} = plan("optimize_yield", %{gas_usd: gas})
    end
  end

  test "refuses invalid baselines and invalid amounts for stablecoins" do
    assert {:error, :invalid_rate} = plan("optimize_yield", %{current_apy_bps: "1.5"})

    for amount <- ["0", "1e4", "-1", "0.0000001", 0.1, nil, String.duplicate("9", 1000)] do
      assert {:error, :invalid_amount} = plan("idle_cash_to_tbill_sgov", %{amount: amount})
    end
  end

  test "only compares settlement assets the caller can fund" do
    assert {:ok, result} = plan("optimize_yield", %{chain: "robinhood"})
    assert Enum.all?(result.comparison.candidates, &(&1.chain_id == 4663 and &1.asset == "USDG"))
    assert {:error, :unknown_asset} = plan("optimize_yield", %{chain: "base", asset: "USDG"})
  end

  test "complete rates can select a candidate with exact deposit calls" do
    rates = %{
      "robinhood-morpho-steakhouse-usdg" => 180,
      "robinhood-morpho-yearn-usdg" => 220,
      "robinhood-morpho-galaxy-usdg" => 210
    }

    assert {:ok, result} =
             plan("optimize_yield", %{
               asset: "USDG",
               vault_apys: rates,
               current_apy_bps: 150,
               gas_usd: "0.1",
               amount: "5.000001"
             })

    assert result.comparison.selected == "robinhood-morpho-yearn-usdg"
    assert [quote, prepare] = Enum.take(result.steps, -2)
    assert [quote.tool, prepare.tool] == ["earn_quote", "prepare_earn"]

    assert quote.arguments == %{
             amount: 5_000_001,
             kind: "deposit",
             product: "robinhood-morpho-yearn-usdg"
           }

    assert prepare.arguments == quote.arguments
  end

  test "a complete comparison with no improvement has no prepare step" do
    rates = %{
      "robinhood-morpho-steakhouse-usdg" => 99,
      "robinhood-morpho-yearn-usdg" => 100,
      "robinhood-morpho-galaxy-usdg" => 50
    }

    assert {:ok, result} =
             plan("optimize_yield", %{asset: "USDG", current_apy_bps: 100, vault_apys: rates})

    assert result.comparison.decision == "hold"
    assert Enum.all?(result.steps, &(&1.tool in ["earn_products", "earn_positions"]))
  end

  test "SGOV order and scale match the trade tools" do
    assert {:ok, result} =
             plan("idle_cash_to_tbill_sgov", %{amount: "00.010000", slippage_bps: 15})

    assert [quote, prepare] = result.steps
    assert quote.tool == "autolaunch_trade_quote" and prepare.tool == "autolaunch_trade_prepare"

    assert quote.arguments == %{
             chain: "robinhood",
             sell: "USDG",
             buy: "SGOV",
             amount: "0.01",
             slippage_bps: 15
           }

    assert quote.arguments == prepare.arguments
  end

  test "Steakhouse alternatives never spend the cash a second time on SGOV" do
    assert {:ok, result} =
             plan("idle_cash_to_tbill_sgov", %{preference: "steakhouse", amount: ".000001"})

    assert [_, quote, prepare] = result.steps
    assert quote.arguments.amount == 1
    assert quote.arguments.product == "robinhood-morpho-steakhouse-usdg"
    assert quote.webmcp == "autolaunch_earn_quote"
    assert prepare.webmcp == "autolaunch_earn_prepare"
    assert Enum.all?(result.steps, &(not String.contains?(&1.tool, "trade")))
    assert {:error, :invalid_preference} = plan("idle_cash_to_tbill_sgov", %{preference: "both"})
  end

  test "cash parking requires USDG on Robinhood" do
    assert {:error, :unknown_asset} = plan("idle_cash_to_tbill_sgov", %{asset: "USDC"})
    assert {:error, :unknown_chain} = plan("idle_cash_to_tbill_sgov", %{chain: "base"})
  end

  test "rotation requires two distinct admitted stocks on that chain" do
    for {sell, buy, reason} <- [
          {"aapl", "AAPL", :same_asset},
          {"USDG", "AAPL", :unknown_asset},
          {"META", "USDC", :unknown_asset},
          {"FAKE", "NVDA", :unknown_asset}
        ] do
      assert {:error, ^reason} = rotation(%{sell: sell, buy: buy})
    end
  end

  test "Robinhood stock inputs use their actual decimals and retain the end-to-end market" do
    assert {:ok, result} = rotation(%{amount: "0.00000001"})
    assert result.comparison.route == ["AAPL", "USDG", "NVDA"]
    assert [sale, preview, prepare_sale, requote, purchase] = result.steps
    assert sale.arguments.amount == "0.00000001"
    assert sale.arguments.sell == "AAPL" and sale.arguments.buy == "USDG"
    assert prepare_sale.arguments == sale.arguments
    assert preview.bindings.amount =~ "buy.min_amount"
    assert requote.arguments.buy == "NVDA" and requote.arguments.sell == "USDG"
    assert purchase.bindings.amount =~ "Confirmed"
    assert purchase.bindings == requote.bindings
  end

  test "Base rotation only commits the second purchase against confirmed first-sale proceeds" do
    assert {:ok, result} = rotation(%{chain: "base", slippage_bps: 51})
    assert result.comparison.route == ["AAPLc", "USDC", "NVDAc"]
    assert result.comparison.leg_slippage_bps == [25, 26]
    assert [sale, preview, _prepare_sale, refreshed, purchase] = result.steps
    assert sale.arguments.amount == "1000"
    assert preview.bindings.amount =~ "buy.min_amount"
    assert purchase.bindings == refreshed.bindings
    assert purchase.bindings.amount =~ "Confirmed"
    refute Map.has_key?(purchase.arguments, :amount)
    assert purchase.condition =~ "original"
    assert {:error, :insufficient_leg_slippage} = rotation(%{chain: "base", slippage_bps: 1})
  end

  test "an invalid slippage guard cannot be silently defaulted" do
    for slip <- [0, "1001", 7.5, "1e2", "", false] do
      assert {:error, :invalid_slippage} = rotation(%{slippage_bps: slip})
    end
  end

  test "execution compares the same notional and distinct token identities before either prepare" do
    assert {:ok, result} = plan("best_stock_execution", %{symbol: " nvda ", amount: "5.25"})
    assert [spread, base, rh, prep_base, prep_rh] = result.steps
    assert spread.arguments == %{symbols: "NVDA", amount: "5.25"}
    assert base.arguments.buy == "NVDAc" and base.arguments.sell == "USDC"
    assert rh.arguments.buy == "NVDA" and rh.arguments.sell == "USDG"
    assert base.arguments.amount == rh.arguments.amount
    assert prep_base.arguments == base.arguments and prep_rh.arguments == rh.arguments
    assert result.comparison.selected == nil
    assert prep_base.condition =~ "Only if" and prep_rh.condition =~ "Only if"
  end

  test "execution refuses instruments without a comparable issuer on both chains" do
    for symbol <- ["USDG", "WETH", "", nil, %{}] do
      assert {:error, :unknown_asset} = plan("best_stock_execution", %{symbol: symbol})
    end
  end

  test "goals never accept authority or sign and return deterministic instructions" do
    for {goal, args} <- [
          {"optimize_yield", %{}},
          {"idle_cash_to_tbill_sgov", %{}},
          {"stock_rotation", %{sell: "AAPL", buy: "NVDA"}},
          {"best_stock_execution", %{symbol: "NVDA"}}
        ] do
      assert {:ok, a} = plan(goal, args)
      assert {:ok, ^a} = plan(goal, args)
      assert a.non_custodial and a.builder_code == BuilderCode.code()
      assert a.builder_suffix == BuilderCode.suffix()
      assert Enum.all?(a.steps, &(is_binary(&1.condition) and &1.condition != ""))
      assert {:error, :invalid_request} = plan(goal, Map.put(args, :execute, true))
    end
  end

  test "HTTP string keys and Ash atom keys return the same result" do
    assert {:ok, result} = plan("stock_rotation", %{sell: "AAPL", buy: "TSLA", slippage_bps: 5})

    assert {:ok, ^result} =
             Strategy.plan(%{
               "goal" => "stock_rotation",
               "amount" => "1000",
               "sell" => "AAPL",
               "buy" => "TSLA",
               "slippage_bps" => "5"
             })

    assert {:error, :invalid_request} = Strategy.plan([])
    assert {:error, :unknown_goal} = plan("borrow")
  end

  defp evidence(base, rh) do
    entries = [{"base", base}, {"robinhood", rh}]
    Map.new([{"as_of", 1_000} | Enum.reject(entries, fn {_chain, quote} -> is_nil(quote) end)])
  end

  defp observation(symbol, shares, gas) do
    %{
      "symbol" => symbol,
      "amount" => "1000",
      "min_shares" => shares,
      "gas_usd" => gas,
      "timestamp" => 990,
      "funded" => true
    }
  end

  defp execute(base, rh) do
    plan("best_stock_execution", %{
      symbol: "NVDA",
      execution_quotes: Jason.encode!(evidence(base, rh))
    })
  end

  test "gas can reverse the gross share ranking at the same notional" do
    assert {:ok, result} =
             execute(observation("NVDAc", "2.001", "5"), observation("NVDA", "2", "0.01"))

    assert result.comparison.selected == "robinhood"
    assert result.comparison.decision == "lower_total_cost"
    [_, rh] = result.comparison.venues
    assert rh.usd_per_min_share == "500.005"
    assert [prep] = Enum.filter(result.steps, &(&1.tool == "autolaunch_trade_prepare"))
    assert prep.arguments.chain == "robinhood"
  end

  test "cross-multiplication detects parity and a one-unit price difference across token scales" do
    base = observation("NVDAc", "2.00000000", "0")
    assert {:ok, equal} = execute(base, observation("NVDA", "2", "0.000000"))
    assert equal.comparison.decision == "parity" and is_nil(equal.comparison.selected)
    {:ok, asset} = Regents.Autolaunch.Trade.Catalog.find_asset(:robinhood, "NVDA")
    larger = "2." <> String.duplicate("0", asset.decimals - 1) <> "1"
    assert {:ok, close} = execute(base, observation("NVDA", larger, "0"))
    assert close.comparison.selected == "robinhood"
  end

  test "missing, stale, future and unfunded quotes never establish a lower total cost" do
    base = observation("NVDAc", "2", "0")
    rh = observation("NVDA", "2", "0")

    for absent <- [
          nil,
          %{rh | "timestamp" => 879},
          %{rh | "timestamp" => 1001},
          %{rh | "funded" => false}
        ] do
      assert {:ok, partial} = execute(base, absent)
      assert partial.comparison.decision == "only_eligible_venue"
      assert partial.comparison.selected == "base"
    end

    assert {:ok, none} = execute(%{base | "timestamp" => 1001}, nil)
    assert none.comparison.decision == "no_eligible_venue"
    refute Enum.any?(none.steps, &(&1.tool == "autolaunch_trade_prepare"))
  end

  test "quotes cannot substitute a different ticker, notional, precision or unknown gas" do
    base = observation("NVDAc", "2", "0")

    for invalid <- [
          %{base | "symbol" => "AAPLc"},
          %{base | "amount" => "1000.1"},
          %{base | "gas_usd" => nil},
          %{base | "min_shares" => "0.000000001"},
          %{base | "funded" => "yes"},
          %{base | "min_shares" => "0"}
        ] do
      assert {:error, :invalid_execution_quotes} = execute(invalid, nil)
    end
  end

  test "a named position stages a guarded withdrawal and compares protocol exposure" do
    args = %{
      current_product: "aave-usdc",
      current_apy_bps: 200,
      vault_apys: %{
        "morpho-gauntlet-usdc" => 240,
        "morpho-clearstar-usdc" => 210,
        "morpho-steakhouse-usdc" => 215,
        "morpho-moonwell-usdc" => 225,
        "morpho-spark-usdc" => 230,
        "compound-usdc" => 195,
        "spark-susdc" => 270
      }
    }

    assert {:ok, result} = plan("optimize_yield", args)
    assert result.comparison.selected == "spark-susdc"
    assert yield_row(result, "spark-susdc").risk_delta.changes_protocol
    refute yield_row(result, "aave-usdc").risk_delta.changes_protocol
    assert Enum.all?(result.comparison.candidates, &(&1.asset == "USDC"))
    assert [q1, p1, q2, p2] = Enum.take(result.steps, -4)
    assert q1.arguments.kind == "withdraw" and q1.arguments.product == "aave-usdc"
    assert q1.arguments == p1.arguments
    assert q2.arguments.kind == "deposit" and q2.arguments.product == "spark-susdc"
    assert q2.arguments == p2.arguments
    assert q2.condition =~ "confirmed withdrawal"
    assert {:error, :invalid_current_product} = plan("optimize_yield", %{current_product: "fake"})

    assert {:error, :invalid_rate} =
             plan("optimize_yield", %{
               current_product: "aave-usdc",
               current_apy_bps: 150,
               vault_apys: %{"aave-usdc" => 160}
             })
  end

  test "integer tool arguments remain exactly representable in browser JSON" do
    for {goal, args} <- [
          {"optimize_yield", %{}},
          {"idle_cash_to_tbill_sgov", %{preference: "steakhouse"}}
        ] do
      assert {:error, :invalid_amount} = plan(goal, Map.put(args, :amount, "9007199254.740992"))
      assert {:ok, result} = plan(goal, Map.put(args, :amount, "9007199254.740991"))
      assert List.last(result.steps).arguments.amount == 9_007_199_254_740_991
    end
  end

  test "all goals reject malformed amounts, irrelevant selectors and conflicting duplicate keys" do
    for {goal, args} <- [
          {"optimize_yield", %{}},
          {"idle_cash_to_tbill_sgov", %{}},
          {"stock_rotation", %{sell: "AAPL", buy: "NVDA"}},
          {"best_stock_execution", %{symbol: "NVDA"}}
        ] do
      assert {:error, :invalid_amount} = plan(goal, Map.put(args, :amount, %{}))
    end

    assert {:error, :invalid_request} =
             plan("best_stock_execution", %{chain: "base", symbol: "NVDA"})

    assert {:error, :invalid_request} = plan("idle_cash_to_tbill_sgov", %{vault_apys: "{}"})

    assert {:error, :invalid_request} =
             plan("stock_rotation", %{"amount" => "100", sell: "AAPL", buy: "NVDA"})
  end
end
