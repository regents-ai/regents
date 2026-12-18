defmodule Regents.Keyfleet.PaperMathAuditTest do
  use ExUnit.Case, async: true

  alias Regents.Keyfleet.Trading
  alias Regents.Keyfleet.Trading.{PaperMath, Take}

  describe "PaperMath.portfolio_summary/2 mark coverage" do
    test "reports marked_positions_count and unmarked_positions_count with partial/missing marks" do
      t1 = ~U[2026-12-01 00:01:00Z]
      t2 = ~U[2026-12-01 00:02:00Z]
      t3 = ~U[2026-12-01 00:03:00Z]
      t4 = ~U[2026-12-01 00:04:00Z]

      orders = [
        # Open BTC-USD long (marked)
        %{
          id: "o1",
          token_id: 1,
          side: :buy,
          symbol: "BTC-USD",
          quantity: Decimal.new("1"),
          fill_price: Decimal.new("90000"),
          inserted_at: t1
        },
        # Open SOL-USD short (unmarked)
        %{
          id: "o2",
          token_id: 1,
          side: :short,
          symbol: "SOL-USD",
          quantity: Decimal.new("10"),
          fill_price: Decimal.new("200"),
          inserted_at: t2
        },
        # Closed ETH-USD long (must not count as open, marked, or unmarked)
        %{
          id: "o3",
          token_id: 1,
          side: :buy,
          symbol: "ETH-USD",
          quantity: Decimal.new("2"),
          fill_price: Decimal.new("3000"),
          inserted_at: t3
        },
        %{
          id: "o4",
          token_id: 1,
          side: :sell,
          symbol: "ETH-USD",
          quantity: Decimal.new("2"),
          fill_price: Decimal.new("3100"),
          inserted_at: t4
        }
      ]

      # Partial marks: BTC-USD has Decimal mark, SOL-USD is missing
      partial = PaperMath.portfolio_summary(orders, %{"BTC-USD" => Decimal.new("95000")})
      assert partial.open_positions_count == 2
      assert partial.marked_positions_count == 1
      assert partial.unmarked_positions_count == 1
      assert Decimal.eq?(partial.realized_pnl_usd, Decimal.new("200"))
      assert Decimal.eq?(partial.unrealized_pnl_usd, Decimal.new("5000"))
      assert Decimal.eq?(partial.total_pnl_usd, Decimal.new("5200"))
      assert partial.positions["SOL-USD"].mark_price == nil
      assert partial.positions["SOL-USD"].unrealized_pnl_usd == nil

      # Missing marks (including non-Decimal value ignored safely)
      missing = PaperMath.portfolio_summary(orders, %{"BTC-USD" => "not-a-decimal"})
      assert missing.open_positions_count == 2
      assert missing.marked_positions_count == 0
      assert missing.unmarked_positions_count == 2
      assert Decimal.eq?(missing.unrealized_pnl_usd, Decimal.new("0"))
      assert Decimal.eq?(missing.total_pnl_usd, Decimal.new("200"))

      # Full marks
      full =
        PaperMath.portfolio_summary(orders, %{
          "BTC-USD" => Decimal.new("95000"),
          "SOL-USD" => Decimal.new("190")
        })

      assert full.open_positions_count == 2
      assert full.marked_positions_count == 2
      assert full.unmarked_positions_count == 0
      # BTC +5000, SOL short +100 -> +5100 unrealized, +200 realized = +5300
      assert Decimal.eq?(full.unrealized_pnl_usd, Decimal.new("5100"))
      assert Decimal.eq?(full.total_pnl_usd, Decimal.new("5300"))
    end

    test "sorts DateTime timestamps chronologically across second boundaries (not struct-field order)" do
      buy_at_42_9 = %{
        id: "o-buy",
        token_id: 1,
        side: :buy,
        symbol: "ETH-USD",
        quantity: Decimal.new("1"),
        fill_price: Decimal.new("3000"),
        inserted_at: ~U[2026-12-01 12:00:42.900000Z]
      }

      sell_at_43_1 = %{
        id: "o-sell",
        token_id: 1,
        side: :sell,
        symbol: "ETH-USD",
        quantity: Decimal.new("1"),
        fill_price: Decimal.new("3250"),
        inserted_at: ~U[2026-12-01 12:00:43.100000Z]
      }

      summary = PaperMath.portfolio_summary([sell_at_43_1, buy_at_42_9], %{})
      assert summary.open_positions_count == 0
      assert summary.closed_trades == 1
      assert Decimal.eq?(summary.realized_pnl_usd, Decimal.new("250"))
    end

    test "rank_by_key/2 preserves exact cost basis across 205 orders" do
      base = ~U[2026-12-01 00:00:00Z]

      order_1 = %{
        id: "ord-001",
        token_id: 7,
        side: :buy,
        symbol: "BTC-USD",
        quantity: Decimal.new("2"),
        fill_price: Decimal.new("50000"),
        inserted_at: base
      }

      middle_orders =
        for i <- 2..204 do
          %{
            id: "ord-#{String.pad_leading(Integer.to_string(i), 3, "0")}",
            token_id: 7,
            side: if(rem(i, 2) == 0, do: :buy, else: :sell),
            symbol: "ETH-USD",
            quantity: Decimal.new("1"),
            fill_price: Decimal.new("3000"),
            inserted_at: DateTime.add(base, i, :second)
          }
        end

      order_205 = %{
        id: "ord-205",
        token_id: 7,
        side: :sell,
        symbol: "BTC-USD",
        quantity: Decimal.new("2"),
        fill_price: Decimal.new("75000"),
        inserted_at: DateTime.add(base, 205, :second)
      }

      [entry] = PaperMath.rank_by_key([order_1 | middle_orders] ++ [order_205], %{})
      assert entry.orders_count == 205
      # BTC buy 2 @ 50k -> sell 2 @ 75k = +50,000 realized; ETH flat at 3k = 0
      assert Decimal.eq?(entry.realized_pnl_usd, Decimal.new("50000"))
      assert entry.open_positions_count == 1
      assert entry.unmarked_positions_count == 1
      assert entry.marked_positions_count == 0
    end
  end

  describe "Take.verification_label/1 and Take.content_digest/1" do
    test "distinguishes Personal Fleet owner review from public peer Key review and rejects stale versions" do
      personal_take = %{
        fleet_id: "pf_42_lab",
        state: :verified,
        version: 1,
        verified_by_key: 1,
        verified_version: 1,
        verification_kind: :owner_self
      }

      assert Take.verification_label(personal_take) == "Owner reviewed (v1)"

      # Backwards-compatible fallback when verification_kind/verified_version are nil on personal fleet
      assert Take.verification_label(%{
               fleet_id: "pf_42_lab",
               state: :verified,
               version: 2,
               verified_by_key: 1,
               verified_version: nil,
               verification_kind: nil
             }) == "Owner reviewed (v2)"

      public_take = %{
        fleet_id: "trading_alpha",
        state: :verified,
        version: 1,
        verified_by_key: 2,
        verified_version: 1,
        verification_kind: :peer_key
      }

      assert Take.verification_label(public_take) == "Reviewed by Key #2 (v1)"

      # Stale verification (verified_version != version) yields nil
      assert Take.verification_label(%{public_take | version: 2}) == nil

      # Non-verified states yield nil
      assert Take.verification_label(%{public_take | state: :active}) == nil
      assert Take.verification_label(%{public_take | state: :falsified}) == nil
      assert Take.verification_label(%{public_take | state: :closed}) == nil
      assert Take.verification_label(%{public_take | verified_by_key: nil}) == nil
    end

    test "content_digest/1 matches PaperMath.content_sha256/1 canonical payload" do
      take = %{
        fleet_id: "trading_alpha",
        title: "BTC breakout",
        thesis: "Confirmed spot accumulation and notebook backtest",
        symbol: "BTC-USD",
        direction: :long,
        horizon: "24h",
        evidence_url: "https://example.com/chart",
        notebook_commit_ref: "commit:abc123",
        version: 3
      }

      assert Take.content_digest(take) ==
               PaperMath.content_sha256(%{
                 fleet_id: "trading_alpha",
                 title: "BTC breakout",
                 thesis: "Confirmed spot accumulation and notebook backtest",
                 symbol: "BTC-USD",
                 direction: :long,
                 horizon: "24h",
                 evidence_ref: "commit:abc123",
                 version_number: 3
               })
    end
  end

  describe "Trading.spot_marks_for_symbols/2" do
    test "avoids external HTTP in :test by default and safely handles injected price_fn errors" do
      assert Trading.spot_marks_for_symbols(["BTC-USD", "ETH-USD"]) == %{}
      assert Trading.spot_marks_for_symbols([]) == %{}

      parent = self()

      marks =
        Trading.spot_marks_for_symbols(
          ["BTC-USD", "ETH-USD", "SOL-USD", "BAD-USD", "CRASH-USD", "EXIT-USD"],
          price_fn: fn symbol, boundary ->
            send(parent, {:boundary, boundary})

            case symbol do
              "BTC-USD" -> {:ok, Decimal.new("95000.50")}
              "ETH-USD" -> {:ok, nil}
              "SOL-USD" -> {:error, :offline}
              "BAD-USD" -> {:ok, "not-a-decimal"}
              "CRASH-USD" -> raise "coinbase unreachable"
              "EXIT-USD" -> exit(:timeout)
            end
          end
        )

      assert marks == %{"BTC-USD" => Decimal.new("95000.50")}

      assert_receive {:boundary, %DateTime{second: 0, microsecond: {0, 0}}}
    end
  end
end
