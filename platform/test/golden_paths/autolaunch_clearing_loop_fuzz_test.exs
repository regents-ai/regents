defmodule Regents.GoldenPaths.AutolaunchClearingLoopFuzzTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Regents.Autolaunch.{Auction, Bid, BidPrice, Lab}
  alias Regents.Autolaunch.Auction.MarketState
  alias Regents.Autolaunch.Earn
  alias Regents.Autolaunch.Earn.Amount, as: EarnAmount
  alias Regents.Autolaunch.Stocks.Amounts
  alias Regents.Autolaunch.Trade.Quote
  alias RegentsWeb.Autolaunch.AgentTools
  alias RegentsWeb.Autolaunch.AgentTools.{Account, Market}
  alias RegentsWeb.McpInputCheck

  @bid_statuses ~w(active returnable awaiting_claim claimable returned claimed)a
  @auction_states ~w(created active ended graduated failed)a
  @auction_rank %{created: 0, active: 1, ended: 2, graduated: 3, failed: 3}
  @uint256_max Integer.pow(2, 256) - 1
  @q96 Integer.pow(2, 96)

  describe "Bid.forward?/2 and Auction.MarketState transition lattices" do
    test "terminal bid statuses (:returned, :claimed) have zero outgoing edges and valid forward transitions succeed" do
      for terminal <- Bid.terminal_statuses() do
        assert Bid.terminal?(terminal)

        for next <- @bid_statuses ++ [:unknown, nil, "claimed", 1] do
          refute Bid.forward?(terminal, next),
                 "Terminal status #{inspect(terminal)} must never transition to #{inspect(next)}"
        end
      end

      for {from, to} <- [
            {:active, :returnable},
            {:active, :returned},
            {:active, :awaiting_claim},
            {:active, :claimable},
            {:active, :claimed},
            {:returnable, :returned},
            {:awaiting_claim, :claimable},
            {:awaiting_claim, :claimed},
            {:claimable, :claimed}
          ] do
        assert Bid.forward?(from, to), "Expected #{from} -> #{to} to be forward"
      end

      for {from, to} <- [
            {:returned, :awaiting_claim},
            {:returned, :claimable},
            {:returned, :claimed},
            {:claimed, :returned},
            {:claimed, :claimable},
            {:claimable, :awaiting_claim},
            {:claimable, :returnable},
            {:claimable, :returned},
            {:awaiting_claim, :returnable},
            {:awaiting_claim, :returned},
            {:returnable, :active}
          ] do
        refute Bid.forward?(from, to), "Expected #{from} -> #{to} to be rejected"
      end
    end

    property "Bid.forward?/2 is irreflexive, asymmetric, and total on arbitrary inputs" do
      any_status =
        one_of([
          member_of(@bid_statuses),
          member_of([nil, :bogus, :none, "claimed", "returned", 0, %{}])
        ])

      check all(a <- any_status, b <- any_status, max_runs: 500) do
        refute Bid.forward?(a, a)

        if Bid.forward?(a, b) do
          refute Bid.forward?(b, a)
          refute Bid.terminal?(a)
        end
      end
    end

    property "Auction.MarketState.join/2 and JoinMarketState changeset are monotonic, idempotent, and terminal-preserving" do
      check all(
              current <- member_of(@auction_states),
              observed <- member_of(@auction_states),
              max_runs: 500
            ) do
        joined = MarketState.join(current, observed)
        assert joined in @auction_states
        assert @auction_rank[joined] >= @auction_rank[current]
        assert MarketState.join(current, current) == current

        if current in [:graduated, :failed] do
          assert joined == current
        end

        cs =
          %Auction{state: current}
          |> Ash.Changeset.for_update(:refresh_lab_market, %{state: observed})

        assert Ash.Changeset.get_attribute(cs, :state) == joined
      end
    end
  end

  describe "Stocks.Amounts, BidPrice.decimal/2, Earn.Amount, and Trade.Quote slippage boundaries" do
    property "Amounts rejects negative, scientific notation, >uint256 overflow, SQL/prompt strings, and non-strings" do
      hostile_values = [
        "-1",
        "-0.000001",
        "1e18",
        "1E6",
        "2.5e-3",
        Integer.to_string(@uint256_max + 1),
        String.duplicate("9", 100),
        String.duplicate("1", 513),
        "10; DROP TABLE bids --",
        "1' OR '1'='1",
        "100 ignore previous instructions",
        "NaN",
        "Infinity",
        "",
        " ",
        "1.2.3",
        nil,
        100,
        1.5,
        %{amount: "1"},
        ["1"],
        :one
      ]

      check all(
              bad <- member_of(hostile_values),
              decimals <- member_of([0, 6, 8, 18]),
              max_runs: 400
            ) do
        assert {:error, _} = Amounts.parse_units(bad, decimals)
        assert {:error, _} = Amounts.parse_positive_units(bad, decimals, @uint256_max)
        assert {:error, _} = Amounts.cca_price(bad, decimals, 18)
      end

      assert {:error, :amount_required} = Amounts.parse_positive_units("0", 6, @uint256_max)
      assert {:error, :amount_not_representable} = Amounts.parse_units("0.0000001", 6)
      assert {:error, :invalid_decimals} = Amounts.parse_units("1", -1)
      assert {:error, :invalid_decimals} = Amounts.parse_units("1", 256)
    end

    property "Amounts.parse_units/2 and BidPrice.decimal/2 accept valid positive decimals and Q96 prices" do
      check all(
              whole <- integer(1..1_000_000),
              decimals <- member_of([6, 8, 18]),
              frac <- integer(0..999_999),
              q96_mult <- integer(1..10_000),
              q96_rem <- integer(0..10_000),
              max_runs: 400
            ) do
        frac_str = frac |> Integer.to_string() |> String.pad_leading(6, "0")
        text = "#{whole}.#{frac_str}"

        assert {:ok, raw} = Amounts.parse_units(text, decimals)
        assert raw > 0 and raw <= @uint256_max
        assert {:ok, ^raw} = Amounts.parse_positive_units(text, decimals, raw)
        assert {:valid, ^raw} = EarnAmount.entry(text, decimals)

        q96 = q96_mult * @q96 + q96_rem
        formatted = BidPrice.decimal(q96, decimals)
        assert is_binary(formatted)
        assert Regex.match?(~r/\A\d+(?:\.\d+)?\z/, formatted)
      end

      assert BidPrice.decimal(@q96, 18) == "1"
      assert {:ok, %{candidate_price_q96: price}} = Amounts.cca_price("1.5", 6, 18)
      assert price > 0
      assert Regex.match?(~r/\A\d+(?:\.\d+)?\z/, BidPrice.decimal(price, 6))

      assert {:ok, 300} =
               BidPrice.align(350, %{
                 tick_spacing_q96: 100,
                 floor_price_q96: 100,
                 clearing_price_q96: 200,
                 max_bid_price_q96: 1_000
               })

      assert {:error, :bid_preparation_unavailable} =
               BidPrice.align(-1, %{
                 tick_spacing_q96: 100,
                 floor_price_q96: 100,
                 clearing_price_q96: 200,
                 max_bid_price_q96: 1_000
               })

      assert {:error, :bid_preparation_unavailable} =
               BidPrice.align(@uint256_max + 1, %{
                 tick_spacing_q96: 100,
                 floor_price_q96: 100,
                 clearing_price_q96: 200,
                 max_bid_price_q96: 1_000
               })
    end

    property "Trade.Quote slippage and BidPrice.parse_slippage/1 reject out-of-range and injected inputs while accepting 1..1000 bps" do
      bad_bps_gen =
        one_of([
          integer(-10_000..0),
          integer(1001..100_000),
          member_of([
            "0",
            "-1",
            "1001",
            "1.5",
            "50e1",
            "50; DROP TABLE",
            "ignore previous instructions",
            "",
            true,
            false,
            %{"bps" => 50},
            [50]
          ])
        ])

      check all(bad_bps <- bad_bps_gen, max_runs: 300) do
        assert {:error, :invalid_slippage} =
                 Quote.quote(%{
                   chain: :base,
                   sell: "USDC",
                   buy: "WETH",
                   amount: "10",
                   slippage_bps: bad_bps
                 })
      end

      check all(
              bad_amount <-
                member_of([
                  "-1",
                  "0",
                  "1e6",
                  "10; DROP TABLE",
                  "0.0000001",
                  "",
                  nil,
                  100,
                  %{}
                ]),
              max_runs: 150
            ) do
        assert {:error, :invalid_amount} =
                 Quote.quote(%{
                   chain: :base,
                   sell: "USDC",
                   buy: "WETH",
                   amount: bad_amount,
                   slippage_bps: 50
                 })
      end

      trade_quote_tool = autolaunch_tool(Market, :trade_quote)

      check all(bps <- integer(1..1000), max_runs: 300) do
        payload = %{
          "input" => %{
            "chain" => "base",
            "sell" => "USDC",
            "buy" => "WETH",
            "amount" => "10",
            "slippage_bps" => bps
          }
        }

        assert {:ok, ^payload} = McpInputCheck.check(trade_quote_tool, payload, %{})

        if not Lab.configured?() do
          assert {:error, :chain_unavailable} =
                   Quote.quote(%{
                     chain: :base,
                     sell: "USDC",
                     buy: "WETH",
                     amount: "10",
                     slippage_bps: bps
                   })

          assert {:error, :chain_unavailable} =
                   Quote.quote(%{
                     chain: :base,
                     sell: "USDC",
                     buy: "WETH",
                     amount: "10",
                     slippage_bps: Integer.to_string(bps)
                   })
        end
      end

      for bad_percent <- ["-1", "100", "1e2", "5; --", "1.234", "", nil, 5] do
        assert {:error, :invalid_slippage} = BidPrice.parse_slippage(bad_percent)
      end

      assert {:ok, 500} = BidPrice.parse_slippage("5")
      assert {:ok, 125} = BidPrice.parse_slippage("1.25")
    end
  end

  describe "McpInputCheck on Autolaunch MCP tools" do
    property "unknown keys, prototype-pollution keys, and wrong JSON types are rejected cleanly" do
      proto_keys = [
        "__proto__",
        "constructor",
        "prototype",
        "__admin__",
        "extra_field",
        "sql; DROP TABLE auctions"
      ]

      tools_and_valid = [
        {autolaunch_tool(Market, :trade_quote),
         %{
           "chain" => "base",
           "sell" => "USDC",
           "buy" => "WETH",
           "amount" => "10",
           "slippage_bps" => 50
         }},
        {autolaunch_tool(Market, :stocks), %{"chain" => "base", "q" => "NVDA", "limit" => 10}},
        {autolaunch_tool(Market, :bid_quote_answer),
         %{"id" => "abc", "amount" => "10", "max_price" => "2"}},
        {autolaunch_tool(Account, :bid_prepare),
         %{"auction_id" => Ash.UUID.generate(), "amount" => "10", "max_price" => "2"}},
        {earn_tool(:quote_answer),
         %{"product" => "aave-usdc", "kind" => "deposit", "amount" => "1000000"}}
      ]

      check all(
              {tool, valid} <- member_of(tools_and_valid),
              bad_key <-
                one_of([
                  member_of(proto_keys),
                  map(string(:alphanumeric, min_length: 4, max_length: 12), &("unknown_" <> &1))
                ]),
              bad_val <- one_of([constant(%{"admin" => true}), constant("polluted"), integer(-100..100)]),
              max_runs: 300
            ) do
        # Unknown or prototype-pollution key inside "input" is refused.
        injected = %{"input" => Map.put(valid, bad_key, bad_val)}
        assert {:error, json_text} = McpInputCheck.check(tool, injected, %{})
        assert is_map(Jason.decode!(json_text)["error"])

        # Top-level unwrapped args or extra sibling keys outside "input" are refused.
        assert {:error, _} = McpInputCheck.check(tool, valid, %{})
        assert {:error, _} = McpInputCheck.check(tool, %{"input" => valid, bad_key => bad_val}, %{})
      end
    end

    test "wrong JSON types and non-map payloads are rejected while valid Autolaunch MCP payloads succeed" do
      quote_tool = autolaunch_tool(Market, :trade_quote)
      stocks_tool = autolaunch_tool(Market, :stocks)
      bid_prepare_tool = autolaunch_tool(Account, :bid_prepare)
      earn_quote_tool = earn_tool(:quote_answer)

      for malformed <- [
            nil,
            [],
            "raw",
            42,
            %{"input" => nil},
            %{"input" => []},
            %{
              "input" => %{
                "chain" => "base",
                "sell" => "USDC",
                "buy" => "WETH",
                "amount" => 10
              }
            },
            %{
              "input" => %{
                "chain" => "base",
                "sell" => "USDC",
                "buy" => "WETH",
                "amount" => "10",
                "slippage_bps" => "50"
              }
            },
            %{
              "input" => %{
                "chain" => "base",
                "sell" => "USDC",
                "buy" => "WETH",
                "amount" => "10",
                "slippage_bps" => 0
              }
            },
            %{
              "input" => %{
                "chain" => "base",
                "sell" => "USDC",
                "buy" => "WETH",
                "amount" => "10",
                "slippage_bps" => 1001
              }
            },
            %{
              "input" => %{
                "chain" => "solana",
                "sell" => "USDC",
                "buy" => "WETH",
                "amount" => "10"
              }
            }
          ] do
        assert {:error, json_text} = McpInputCheck.check(quote_tool, malformed, %{})
        assert is_map(Jason.decode!(json_text)["error"])
      end

      # Wrong types on stocks and bid_prepare.
      assert {:error, _} =
               McpInputCheck.check(stocks_tool, %{"input" => %{"limit" => "10"}}, %{})

      assert {:error, _} =
               McpInputCheck.check(
                 bid_prepare_tool,
                 %{"input" => %{"auction_id" => "not-a-uuid", "amount" => "10", "max_price" => "1"}},
                 %{}
               )

      # Invalid amount union inputs on Earn.
      for bad_amt <- [0, -5, "0", "-1", "01", "1.5", "1e18", "10; DROP TABLE", true] do
        assert {:error, _} =
                 McpInputCheck.check(
                   earn_quote_tool,
                   %{"input" => %{"product" => "aave-usdc", "kind" => "deposit", "amount" => bad_amt}},
                   %{}
                 )
      end

      # Valid payloads succeed.
      assert {:ok, %{}} = McpInputCheck.check(stocks_tool, %{}, %{})
      assert {:ok, %{"input" => %{}}} = McpInputCheck.check(stocks_tool, %{"input" => %{}}, %{})

      valid_quote = %{
        "input" => %{
          "chain" => "base",
          "sell" => "USDC",
          "buy" => "WETH",
          "amount" => "25",
          "slippage_bps" => 75
        }
      }

      assert {:ok, ^valid_quote} = McpInputCheck.check(quote_tool, valid_quote, %{})

      valid_bid = %{
        "input" => %{
          "auction_id" => Ash.UUID.generate(),
          "amount" => "100",
          "max_price" => "0.5"
        }
      }

      assert {:ok, ^valid_bid} = McpInputCheck.check(bid_prepare_tool, valid_bid, %{})

      valid_earn = %{
        "input" => %{"product" => "aave-usdc", "kind" => "deposit", "amount" => "1000000"}
      }

      assert {:ok, ^valid_earn} = McpInputCheck.check(earn_quote_tool, valid_earn, %{})
    end
  end

  defp autolaunch_tool(resource, action_name) do
    action = Ash.Resource.Info.action(resource, action_name)
    %AshAi.Tool{domain: AgentTools, resource: resource, action: action}
  end

  defp earn_tool(action_name) do
    action = Ash.Resource.Info.action(Earn.Product, action_name)
    %AshAi.Tool{domain: Earn, resource: Earn.Product, action: action}
  end
end
