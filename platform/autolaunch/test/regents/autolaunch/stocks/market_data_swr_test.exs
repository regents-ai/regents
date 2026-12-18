defmodule Regents.Autolaunch.Stocks.MarketDataSwrTest do
  use ExUnit.Case, async: false

  alias Regents.Autolaunch.Chain.Abi
  alias Regents.Autolaunch.Stocks.{Assets, MarketData}
  alias RegentsWeb.Autolaunch.UsdValue

  setup do
    {:ok, _} = Application.ensure_all_started(:cachex)
    {:ok, _} = Application.ensure_all_started(:req)
    unless Process.whereis(:autolaunch_stock_market_data), do: start_supervised!(MarketData)
    Cachex.clear!(:autolaunch_stock_market_data)

    unless Process.whereis(Regents.Autolaunch.TaskSupervisor),
      do: start_supervised!({Task.Supervisor, name: Regents.Autolaunch.TaskSupervisor})

    unless Process.whereis(Assets.cache()) do
      start_supervised!(
        Supervisor.child_spec({Cachex, name: Assets.cache()}, id: :assets_swr_cache)
      )
    end

    {:ok, true} = Cachex.put(Assets.cache(), 8453, [])
    {:ok, true} = Cachex.put(Assets.cache(), 46_630, [])

    prev_plug = Application.get_env(:regents, :base_read_rpc_url)
    prev_opts = Req.default_options()
    prev_chain = Application.get_env(:regents, :autolaunch_chain_id)
    prev_rh_chain = Application.get_env(:regents, :robinhood_chain_id)

    on_exit(fn ->
      Req.default_options(prev_opts)
      if prev_plug, do: Application.put_env(:regents, :base_read_rpc_url, prev_plug)
      if prev_chain, do: Application.put_env(:regents, :autolaunch_chain_id, prev_chain)
      if prev_rh_chain, do: Application.put_env(:regents, :robinhood_chain_id, prev_rh_chain)
    end)

    :ok
  end

  test "stale entries serve immediately without blocking and refresh asynchronously" do
    parent = self()
    stale_price = Decimal.new("0.001")
    fresh_price = Decimal.new("0.002")

    Req.default_options(
      plug: fn conn ->
        Process.sleep(150)
        send(parent, :dexscreener_called)

        Req.Test.json(conn, %{
          "pairs" => [
            %{
              "baseToken" => %{"address" => Abi.regent_address()},
              "priceUsd" => Decimal.to_string(fresh_price)
            }
          ]
        })
      end
    )

    # Seed a stale entry (refresh_at in the past, still inside stale TTL)
    stale_at = System.monotonic_time(:millisecond) - 5_000

    {:ok, true} =
      Cachex.put(:autolaunch_stock_market_data, :regent_price, {:kept, stale_price, stale_at},
        expire: 60_000
      )

    {elapsed_us, val} = :timer.tc(fn -> MarketData.regent_price() end)
    assert val == stale_price
    assert elapsed_us < 50_000

    assert_receive :dexscreener_called, 1_000

    # Wait briefly for Cachex.put to commit after the response
    eventually(fn -> MarketData.regent_price() == fresh_price end)
  end

  test "failed background refresh preserves last known good price" do
    parent = self()
    good_price = Decimal.new("0.00123")

    Req.default_options(
      plug: fn conn ->
        send(parent, :dexscreener_failed)
        Plug.Conn.send_resp(conn, 503, "upstream down")
      end
    )

    stale_at = System.monotonic_time(:millisecond) - 5_000

    {:ok, true} =
      Cachex.put(:autolaunch_stock_market_data, :regent_price, {:kept, good_price, stale_at},
        expire: 60_000
      )

    assert MarketData.regent_price() == good_price
    assert_receive :dexscreener_failed, 1_000

    Process.sleep(50)
    assert MarketData.regent_price() == good_price
  end

  test "UsdValue.cached_rates bounds cold-boot wait while still warming cache in background" do
    parent = self()
    fresh_price = Decimal.new("0.0033")

    Req.default_options(
      plug: fn conn ->
        Process.sleep(200)
        send(parent, :cold_dexscreener_finished)

        Req.Test.json(conn, %{
          "pairs" => [
            %{
              "baseToken" => %{"address" => Abi.regent_address()},
              "priceUsd" => Decimal.to_string(fresh_price)
            }
          ]
        })
      end
    )

    {elapsed_us, rates} = :timer.tc(fn -> UsdValue.cached_rates(40) end)
    assert elapsed_us < 120_000
    assert is_map(rates)

    # Background task was not killed and warms the cache for subsequent requests.
    assert_receive :cold_dexscreener_finished, 1_000
    eventually(fn -> UsdValue.cached_rates(40).regent == fresh_price end)
  end

  defp eventually(fun, attempts \\ 30)
  defp eventually(fun, 0), do: assert(fun.())

  defp eventually(fun, attempts) do
    if fun.() do
      :ok
    else
      Process.sleep(20)
      eventually(fun, attempts - 1)
    end
  end
end
