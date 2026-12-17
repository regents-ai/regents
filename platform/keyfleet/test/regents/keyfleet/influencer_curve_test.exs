defmodule Regents.Keyfleet.InfluencerCurveTest do
  use ExUnit.Case, async: true

  alias Regents.Keyfleet.InfluencerCurve

  describe "constants match KeyfleetInfluencer.sol" do
    test "exposes exact micro-USDC bounds, supply cap, and fee basis points" do
      assert InfluencerCurve.usdc_decimals() == 6
      assert InfluencerCurve.default_base_price() == 1_000_000
      assert InfluencerCurve.default_quad_slope() == 10_000
      assert InfluencerCurve.min_base_price() == 100_000
      assert InfluencerCurve.max_base_price() == 1_000_000_000
      assert InfluencerCurve.min_quad_slope() == 100
      assert InfluencerCurve.max_quad_slope() == 1_000_000
      assert InfluencerCurve.max_paid_supply() == 1_000_000
      assert InfluencerCurve.creator_fee_bps() == 200
      assert InfluencerCurve.holders_fee_bps() == 200
      assert InfluencerCurve.stakers_fee_bps() == 100
      assert InfluencerCurve.bps_denominator() == 10_000
    end
  end

  describe "price_at/3 and reserve_at/3 exact integer match" do
    test "matches KeyfleetInfluencer.sol checkpoints bit-for-bit on default curve" do
      assert InfluencerCurve.price_at(0) == 1_000_000
      assert InfluencerCurve.price_at(1) == 1_010_000
      assert InfluencerCurve.price_at(9) == 1_810_000
      assert InfluencerCurve.price_at(49) == 25_010_000
      assert InfluencerCurve.price_at(99) == 99_010_000

      assert InfluencerCurve.reserve_at(0) == 0
      assert InfluencerCurve.reserve_at(1) == 1_000_000
      assert InfluencerCurve.reserve_at(2) == 2_010_000
      assert InfluencerCurve.reserve_at(10) == 12_850_000
      assert InfluencerCurve.reserve_at(50) == 454_250_000
      assert InfluencerCurve.reserve_at(100) == 3_383_500_000
    end

    test "closed-form reserve equals exact sum of marginal prices across custom parameters" do
      for {base, slope} <- [{100_000, 100}, {2_500_000, 25_000}, {1_000_000_000, 1_000_000}],
          supply <- [0, 1, 2, 7, 25, 64] do
        expected =
          if supply == 0 do
            0
          else
            Enum.reduce(0..(supply - 1), 0, fn step, acc ->
              acc + InfluencerCurve.price_at(step, base, slope)
            end)
          end

        assert InfluencerCurve.reserve_at(supply, base, slope) == expected
      end
    end

    test "handles MAX_PAID_SUPPLY without overflow" do
      max_supply = InfluencerCurve.max_paid_supply()
      reserve = InfluencerCurve.reserve_at(max_supply, 1_000_000_000, 1_000_000)
      assert reserve > 0
      assert InfluencerCurve.price_at(max_supply - 1) == 1_000_000 + 10_000 * 999_999 * 999_999
    end
  end

  describe "quote_buy/4 and quote_sell/4 symmetry and 2% / 2% / 1% fees" do
    test "computes exact principal, fee split, total cost, and post-buy spot price" do
      assert {:ok, quote} = InfluencerCurve.quote_buy(0, 1)
      assert quote.principal == 1_000_000
      assert quote.creator_fee == 20_000
      assert quote.holders_fee == 20_000
      assert quote.stakers_fee == 10_000
      assert quote.total_cost == 1_050_000
      assert quote.new_spot_price == 1_010_000

      assert {:ok, batch_buy} = InfluencerCurve.quote_buy(0, 100)
      assert batch_buy.principal == 3_383_500_000
      assert batch_buy.creator_fee == 67_670_000
      assert batch_buy.holders_fee == 67_670_000
      assert batch_buy.stakers_fee == 33_835_000
      assert batch_buy.total_cost == 3_552_675_000
      assert batch_buy.new_spot_price == InfluencerCurve.price_at(100)
    end

    test "batch buy principal equals sequential single-key buys and matches batch sell symmetry" do
      start_supply = 12
      amount = 15

      {:ok, batch_buy} = InfluencerCurve.quote_buy(start_supply, amount)

      sequential_principal =
        Enum.reduce(0..(amount - 1), 0, fn offset, acc ->
          {:ok, single} = InfluencerCurve.quote_buy(start_supply + offset, 1)
          acc + single.principal
        end)

      assert batch_buy.principal == sequential_principal

      {:ok, batch_sell} = InfluencerCurve.quote_sell(start_supply + amount, amount)
      assert batch_sell.principal == batch_buy.principal
      assert batch_sell.creator_fee == batch_buy.creator_fee
      assert batch_sell.holders_fee == batch_buy.holders_fee
      assert batch_sell.stakers_fee == batch_buy.stakers_fee
      assert batch_sell.remaining_reserve == InfluencerCurve.reserve_at(start_supply)
      assert batch_sell.net_payout < batch_buy.total_cost

      assert batch_sell.net_payout ==
               batch_sell.principal - batch_sell.creator_fee - batch_sell.holders_fee -
                 batch_sell.stakers_fee
    end

    test "matches Solidity integer division truncation for odd micro-USDC principals" do
      # Step 1 at base=100_000, slope=100 -> price = 100_100
      # creator_fee = div(100_100 * 200, 10_000) = 2_002
      # stakers_fee = div(100_100 * 100, 10_000) = 1_001
      assert {:ok, quote} = InfluencerCurve.quote_buy(1, 1, 100_000, 100)
      assert quote.principal == 100_100
      assert quote.creator_fee == 2_002
      assert quote.holders_fee == 2_002
      assert quote.stakers_fee == 1_001
      assert quote.total_cost == 105_105

      # Odd principal where integer division truncates: base=100_001, slope=100, step=0
      assert {:ok, odd} = InfluencerCurve.quote_buy(0, 1, 100_001, 100)
      assert odd.principal == 100_001
      assert odd.creator_fee == div(100_001 * 200, 10_000)
      assert odd.holders_fee == div(100_001 * 200, 10_000)
      assert odd.stakers_fee == div(100_001 * 100, 10_000)
      assert odd.creator_fee == 2_000
      assert odd.stakers_fee == 1_000
    end

    test "rejects out-of-bounds parameters, zero amounts, and supply violations" do
      assert InfluencerCurve.quote_buy(0, 0) == {:error, :zero_amount}
      assert InfluencerCurve.quote_sell(10, 0) == {:error, :zero_amount}
      assert InfluencerCurve.quote_sell(0, 1) == {:error, :insufficient_supply}
      assert InfluencerCurve.quote_sell(5, 6) == {:error, :insufficient_supply}
      assert InfluencerCurve.quote_buy(1_000_000, 1) == {:error, :max_supply_exceeded}
      assert InfluencerCurve.quote_buy(-1, 1) == {:error, :invalid_supply}

      assert InfluencerCurve.quote_buy(0, 1, 99_999, 10_000) ==
               {:error, :base_price_out_of_bounds}

      assert InfluencerCurve.quote_buy(0, 1, 1_000_000_001, 10_000) ==
               {:error, :base_price_out_of_bounds}

      assert InfluencerCurve.quote_buy(0, 1, 1_000_000, 99) == {:error, :quad_slope_out_of_bounds}

      assert InfluencerCurve.quote_buy(0, 1, 1_000_000, 1_000_001) ==
               {:error, :quad_slope_out_of_bounds}
    end
  end

  describe "sample_checkpoints/2, format_usdc/1, and parse_usdc/1" do
    test "returns formatted checkpoints for Keys #1, #10, #50, and #100" do
      checkpoints = InfluencerCurve.sample_checkpoints()

      assert Enum.map(checkpoints, fn cp ->
               {cp.key_number, cp.step, cp.price, cp.price_formatted, cp.reserve,
                cp.reserve_formatted}
             end) == [
               {1, 0, 1_000_000, "$1.00", 1_000_000, "$1.00"},
               {10, 9, 1_810_000, "$1.81", 12_850_000, "$12.85"},
               {50, 49, 25_010_000, "$25.01", 454_250_000, "$454.25"},
               {100, 99, 99_010_000, "$99.01", 3_383_500_000, "$3,383.50"}
             ]
    end

    test "formats micro-USDC with commas and exact sub-cent precision when non-zero" do
      assert InfluencerCurve.format_usdc(0) == "$0.00"
      assert InfluencerCurve.format_usdc(100) == "$0.0001"
      assert InfluencerCurve.format_usdc(18_100) == "$0.0181"
      assert InfluencerCurve.format_usdc(1_000_000) == "$1.00"
      assert InfluencerCurve.format_usdc(3_383_500_000) == "$3,383.50"
      assert InfluencerCurve.format_usdc(1_234_567_890_000) == "$1,234,567.89"
    end

    test "parses decimal USDC strings without floating-point drift" do
      assert InfluencerCurve.parse_usdc("1.00") == {:ok, 1_000_000}
      assert InfluencerCurve.parse_usdc("0.01") == {:ok, 10_000}
      assert InfluencerCurve.parse_usdc("0.0001") == {:ok, 100}
      assert InfluencerCurve.parse_usdc("$1,000.00") == {:ok, 1_000_000_000}
      assert InfluencerCurve.parse_usdc("25") == {:ok, 25_000_000}
      assert InfluencerCurve.parse_usdc("") == :error
      assert InfluencerCurve.parse_usdc("-1.00") == :error
      assert InfluencerCurve.parse_usdc("abc") == :error
    end
  end
end
