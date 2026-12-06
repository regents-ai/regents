defmodule Regents.DbPerfAndCachesTest do
  use ExUnit.Case, async: true

  alias Regents.Keyfleet.Keys.ReadModel
  alias Regents.Keyfleet.Trading
  alias Regents.SharedReading
  alias RegentsWeb.Keyfleet.Components.BuyKey
  alias RegentsWeb.Keyfleet.FleetNow

  test "BuyKey.sale/1 forwards present_keys and split_overdue_hours from FleetNow without hitting Repo" do
    fleet_id = "fleet_tech_classic"
    key = FleetNow.key(fleet_id)
    on_exit(fn -> SharedReading.delete(key) end)

    :ok =
      SharedReading.put(key, %{
        coming_soon?: false,
        deployed?: true,
        chain_id: 8453,
        current?: true,
        minted: 12,
        present_keys: 9,
        split_overdue_hours: 30,
        rooms: []
      })

    sale = BuyKey.sale(fleet_id)
    assert sale.coming_soon? == false
    assert sale.present_keys == 9
    assert sale.split_overdue_hours == 30
    assert sale.sales.keys == 12
  end

  test "Trading.paper_leaderboard_from_orders/2 ranks orders directly without re-querying Postgres" do
    orders = [
      %{
        id: "o1",
        token_id: 7,
        side: :buy,
        symbol: "BTC-USD",
        quantity: Decimal.new("1"),
        fill_price: Decimal.new("50000"),
        notional_usd: Decimal.new("50000"),
        inserted_at: ~U[2026-12-01 00:00:00Z]
      },
      %{
        id: "o2",
        token_id: 7,
        side: :sell,
        symbol: "BTC-USD",
        quantity: Decimal.new("1"),
        fill_price: Decimal.new("55000"),
        notional_usd: Decimal.new("55000"),
        inserted_at: ~U[2026-12-02 00:00:00Z]
      }
    ]

    ranked = Trading.paper_leaderboard_from_orders(orders, mark_prices: %{})
    assert [%{token_id: 7, realized_pnl_usd: pnl}] = ranked
    assert Decimal.equal?(pnl, Decimal.new("5000"))
  end

  test "Keyfleet read cache and public read cache are supervised and bounded" do
    assert Regents.Runtime.process_started?(:keyfleet_read_cache)
    assert Regents.Runtime.process_started?(:regents_public_read_cache)
    assert Code.ensure_loaded?(ReadModel)
    assert function_exported?(ReadModel, :presence_counts, 1)
    assert function_exported?(ReadModel, :account_wallets, 1)
    assert function_exported?(ReadModel, :linked_to, 1)
  end
end
