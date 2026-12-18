defmodule Regents.Autolaunch.Stocks.ReadWeeklyVolumeTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias Regents.Autolaunch.Stocks.{Assets, MarketData, Stock, StockCandidate}
  alias Regents.Autolaunch.Stocks.Stock.ReadWeeklyVolume

  @token "0xb20000000000000000000016e38fd364d271ba28"
  @pool "0x1111111111111111111111111111111111111111"
  @pool_two "0x2222222222222222222222222222222222222222"

  defp usdc, do: elem(Stock.gecko_network(8453), 1)

  setup do
    {:ok, _} = Application.ensure_all_started(:phoenix_pubsub)
    {:ok, _} = Application.ensure_all_started(:req)
    unless Process.whereis(Regents.PubSub),
      do: start_supervised!({Phoenix.PubSub, name: Regents.PubSub})

    unless Process.whereis(Regents.ProductActivity),
      do: start_supervised!(Regents.ProductActivity)
    Regents.ProductActivity.touch(:autolaunch)

    old_req = Req.default_options()
    old_stock = Application.fetch_env(:regents, Stock)
    old_rwv = Application.fetch_env(:regents, ReadWeeklyVolume)
    Stock.reset_gecko_pace()

    on_exit(fn ->
      Req.default_options(old_req)
      Stock.reset_gecko_pace()

      case old_stock do
        {:ok, val} -> Application.put_env(:regents, Stock, val)
        :error -> Application.delete_env(:regents, Stock)
      end

      case old_rwv do
        {:ok, val} -> Application.put_env(:regents, ReadWeeklyVolume, val)
        :error -> Application.delete_env(:regents, ReadWeeklyVolume)
      end
    end)

    :ok
  end

  defp sample_stock do
    %Stock{
      id: Ecto.UUID.generate(),
      chain_id: 8453,
      address: @token,
      symbol: "AAPLc",
      name: "Apple Inc",
      admitted: true,
      weekly_volume_usd: Decimal.new("123.45"),
      weekly_volume_complete: true,
      weekly_volume_through: ~D[2026-11-29]
    }
  end

  defp run_read_weekly_volume(stock) do
    {changeset, _notifications} =
      stock
      |> Ash.Changeset.for_update(:read_weekly_volume, %{},
        actor: %Regents.Account.Actors.System{}
      )
      |> Ash.Changeset.run_before_actions()

    changeset
  end

  @tag timeout: 5_000
  test "429 with Retry-After: 0 honors header and degrades to a warning without failing the action" do
    attempts = :counters.new(1, [])

    Req.default_options(
      plug: fn conn ->
        :counters.add(attempts, 1, 1)

        conn
        |> Plug.Conn.put_resp_header("retry-after", "0")
        |> Plug.Conn.send_resp(429, "rate limited")
      end
    )

    stock = sample_stock()

    {changeset, log} =
      with_log(fn ->
        run_read_weekly_volume(stock)
      end)

    assert :counters.get(attempts, 1) == 3
    assert %Ash.Changeset{valid?: true, errors: []} = changeset
    assert Ash.Changeset.get_attribute(changeset, :weekly_volume_usd) == stock.weekly_volume_usd

    assert Ash.Changeset.get_attribute(changeset, :weekly_volume_through) ==
             stock.weekly_volume_through

    assert log =~ "weekly volume not read"
    assert log =~ "{:status, 429}"
  end

  test "429 with malformed Retry-After header falls back cleanly without raising" do
    attempts = :counters.new(1, [])

    Req.default_options(
      plug: fn conn ->
        :counters.add(attempts, 1, 1)

        conn
        |> Plug.Conn.put_resp_header("retry-after", "not-a-date")
        |> Plug.Conn.send_resp(429, "rate limited")
      end
    )

    {changeset, log} =
      with_log(fn ->
        run_read_weekly_volume(sample_stock())
      end)

    assert :counters.get(attempts, 1) == 3
    assert %Ash.Changeset{valid?: true, errors: []} = changeset
    assert log =~ "{:status, 429}"
  end

  test "404 from GeckoTerminal does not waste retries and warns instead of failing" do
    attempts = :counters.new(1, [])

    Req.default_options(
      plug: fn conn ->
        :counters.add(attempts, 1, 1)
        Plug.Conn.send_resp(conn, 404, "not found")
      end
    )

    {changeset, log} =
      with_log(fn ->
        run_read_weekly_volume(sample_stock())
      end)

    assert :counters.get(attempts, 1) == 1
    assert %Ash.Changeset{valid?: true, errors: []} = changeset
    assert log =~ "{:status, 404}"
  end

  test "GeckoTerminal 503 and transport timeout warn and leave the stock unchanged for the next sweep" do
    for scenario <- [:status_503, :timeout] do
      Req.default_options(
        plug: fn conn ->
          case scenario do
            :status_503 -> Plug.Conn.send_resp(conn, 503, "service unavailable")
            :timeout -> Req.Test.transport_error(conn, :timeout)
          end
        end
      )

      stock = sample_stock()

      {changeset, log} =
        with_log(fn ->
          run_read_weekly_volume(stock)
        end)

      assert %Ash.Changeset{valid?: true, errors: []} = changeset

      assert Ash.Changeset.get_attribute(changeset, :weekly_volume_through) ==
               stock.weekly_volume_through

      assert log =~ "weekly volume not read"
    end
  end

  test "unexpected GeckoTerminal payload shape and malformed candles fail loudly with UnknownError" do
    Req.default_options(
      plug: fn conn ->
        Req.Test.json(conn, %{"unexpected" => true})
      end
    )

    assert %Ash.Changeset{valid?: false, errors: [%Ash.Error.Unknown.UnknownError{}]} =
             run_read_weekly_volume(sample_stock())

    Req.default_options(
      plug: fn conn ->
        cond do
          String.ends_with?(conn.request_path, "/pools") ->
            Req.Test.json(conn, %{
              "data" => [
                %{
                  "attributes" => %{"address" => @pool},
                  "relationships" => %{
                    "base_token" => %{"data" => %{"id" => "base_#{@token}"}},
                    "quote_token" => %{"data" => %{"id" => "base_#{usdc()}"}}
                  }
                }
              ]
            })

          String.ends_with?(conn.request_path, "/ohlcv/day") ->
            Req.Test.json(conn, %{
              "data" => %{"attributes" => %{"ohlcv_list" => [["bad_candle"]]}}
            })
        end
      end
    )

    assert %Ash.Changeset{valid?: false, errors: [%Ash.Error.Unknown.UnknownError{}]} =
             run_read_weekly_volume(sample_stock())
  end

  test "successful GeckoTerminal pool + candle read computes 7-day USD volume" do
    yesterday = Date.add(Date.utc_today(), -1)
    day_unix = yesterday |> DateTime.new!(~T[00:00:00], "Etc/UTC") |> DateTime.to_unix()

    Req.default_options(
      plug: fn conn ->
        cond do
          String.ends_with?(conn.request_path, "/pools") ->
            Req.Test.json(conn, %{
              "data" => [
                %{
                  "attributes" => %{"address" => @pool},
                  "relationships" => %{
                    "base_token" => %{"data" => %{"id" => "base_#{@token}"}},
                    "quote_token" => %{"data" => %{"id" => "base_#{usdc()}"}}
                  }
                }
              ]
            })

          String.ends_with?(conn.request_path, "/ohlcv/day") ->
            Req.Test.json(conn, %{
              "data" => %{
                "attributes" => %{
                  "ohlcv_list" => [
                    [day_unix, 100.0, 101.0, 99.0, 100.5, 42_500.25]
                  ]
                }
              }
            })
        end
      end
    )

    assert %Ash.Changeset{valid?: true, errors: []} =
             changeset = run_read_weekly_volume(sample_stock())

    assert Decimal.eq?(
             Ash.Changeset.get_attribute(changeset, :weekly_volume_usd),
             Decimal.new("42500.25")
           )

    assert Ash.Changeset.get_attribute(changeset, :weekly_volume_complete) == true
    assert Ash.Changeset.get_attribute(changeset, :weekly_volume_through) == yesterday
  end

  test "Stock GeckoTerminal client enforces min_interval_ms pacing between sequential requests" do
    Application.put_env(:regents, Stock, gecko_min_interval_ms: 40, gecko_retry_base_ms: 0)
    Stock.reset_gecko_pace()

    Req.default_options(plug: fn conn -> Req.Test.json(conn, %{"data" => []}) end)

    t0 = System.monotonic_time(:millisecond)
    assert {:ok, %{"data" => []}} = Stock.gecko_get_once("/first")
    assert {:ok, %{"data" => []}} = Stock.gecko_get_once("/second")
    elapsed = System.monotonic_time(:millisecond) - t0

    assert elapsed >= 35
  end

  test "Stock read_weekly_volume and StockCandidate read_market share one GeckoTerminal queue" do
    [stock_trigger] = AshOban.Info.oban_triggers(Stock)
    [candidate_trigger] = AshOban.Info.oban_triggers(StockCandidate)

    assert stock_trigger.queue == :autolaunch_stock_volume
    assert candidate_trigger.queue == stock_trigger.queue
  end

  test "Stock.gecko_get_for_page skips background pacing and shares lock-free 429 cooldown" do
    Application.put_env(:regents, Stock,
      gecko_min_interval_ms: 400,
      gecko_retry_base_ms: 0,
      gecko_cooldown_ms: 500
    )

    Stock.reset_gecko_pace()
    hits = :counters.new(1, [])

    Req.default_options(
      plug: fn conn ->
        :counters.add(hits, 1, 1)

        if conn.request_path == "/api/v2/rate-limit-bg" do
          conn
          |> Plug.Conn.put_resp_header("retry-after", "5")
          |> Plug.Conn.send_resp(429, "rate limited")
        else
          Req.Test.json(conn, %{"data" => []})
        end
      end
    )

    assert {:ok, %{"data" => []}} = Stock.gecko_get_once("/bg-first")

    t0 = System.monotonic_time(:millisecond)
    assert {:ok, %{"data" => []}} = Stock.gecko_get_for_page("/page-fast")
    assert System.monotonic_time(:millisecond) - t0 < 200

    # Background 429 sets shared cooldown; page read short-circuits without hitting network.
    assert {:error, {:status, 429}} = Stock.gecko_get_once("/rate-limit-bg")
    hits_before_page = :counters.get(hits, 1)

    assert {:error, {:rate_limited, remaining}} = Stock.gecko_get_for_page("/page-blocked")
    assert remaining > 0
    assert :counters.get(hits, 1) == hits_before_page

    # Single-shot background reads (e.g. StockCandidate.ReadMarket) also short-circuit
    # instead of sleeping through a multi-second 429 cooldown and tripping Oban.TimeoutError.
    t1 = System.monotonic_time(:millisecond)
    assert {:error, {:rate_limited, once_remaining}} = Stock.gecko_get_once("/bg-blocked")
    assert once_remaining > 0
    assert System.monotonic_time(:millisecond) - t1 < 200
    assert :counters.get(hits, 1) == hits_before_page
  end

  test "MarketData Base venue reads honor shared GeckoTerminal cooldown without hammering" do
    {:ok, _} = Application.ensure_all_started(:cachex)
    unless Process.whereis(:autolaunch_stock_market_data), do: start_supervised!(MarketData)
    Cachex.clear!(:autolaunch_stock_market_data)

    unless Process.whereis(Assets.cache()),
      do: start_supervised!(Supervisor.child_spec({Cachex, name: Assets.cache()}, id: :assets_cache))

    {:ok, true} = Cachex.put(Assets.cache(), 8453, [])

    Application.put_env(:regents, Stock,
      gecko_min_interval_ms: 0,
      gecko_retry_base_ms: 0,
      gecko_cooldown_ms: 5_000
    )

    Stock.reset_gecko_pace()
    hits = :counters.new(1, [])

    Req.default_options(
      plug: fn conn ->
        :counters.add(hits, 1, 1)

        conn
        |> Plug.Conn.put_resp_header("retry-after", "10")
        |> Plug.Conn.send_resp(429, "rate limited")
      end
    )

    stock_a = %{address: @token, symbol: "AAPLc"}
    stock_b = %{address: "0xb200000000000000000000d9192b6b456483c2e8", symbol: "AMZNc"}

    assert %{venues: []} = MarketData.overview(:base, stock_a)
    assert :counters.get(hits, 1) == 1

    # Same stock is served from cache; a different stock is blocked by shared cooldown.
    assert %{venues: []} = MarketData.overview(:base, stock_a)
    assert %{venues: []} = MarketData.overview(:base, stock_b)
    assert :counters.get(hits, 1) == 1
  end

  test "ReadWeeklyVolume records a truthful lower-bound floor when budget expires mid-pool-list" do
    Application.put_env(:regents, ReadWeeklyVolume, budget_ms: 120)
    yesterday = Date.add(Date.utc_today(), -1)
    day_unix = yesterday |> DateTime.new!(~T[00:00:00], "Etc/UTC") |> DateTime.to_unix()
    pool_two_called = :counters.new(1, [])

    Req.default_options(
      plug: fn conn ->
        cond do
          String.ends_with?(conn.request_path, "/pools") ->
            Req.Test.json(conn, %{
              "data" => [
                dollar_pool_fixture(@pool),
                dollar_pool_fixture(@pool_two)
              ]
            })

          String.contains?(conn.request_path, @pool) ->
            Process.sleep(150)

            Req.Test.json(conn, %{
              "data" => %{
                "attributes" => %{
                  "ohlcv_list" => [[day_unix, 100.0, 101.0, 99.0, 100.5, 10_000.5]]
                }
              }
            })

          String.contains?(conn.request_path, @pool_two) ->
            :counters.add(pool_two_called, 1, 1)
            Req.Test.json(conn, %{"data" => %{"attributes" => %{"ohlcv_list" => []}}})
        end
      end
    )

    changeset = run_read_weekly_volume(sample_stock())

    assert %Ash.Changeset{valid?: true, errors: []} = changeset
    assert :counters.get(pool_two_called, 1) == 0

    assert Decimal.eq?(
             Ash.Changeset.get_attribute(changeset, :weekly_volume_usd),
             Decimal.new("10000.50")
           )

    assert Ash.Changeset.get_attribute(changeset, :weekly_volume_complete) == false
    assert Ash.Changeset.get_attribute(changeset, :weekly_volume_through) == yesterday
  end

  test "ReadWeeklyVolume never fabricates $0 when budget expires before any pool is read" do
    Application.put_env(:regents, ReadWeeklyVolume, budget_ms: 0)
    stock = sample_stock()

    # Case 1: budget already spent before first dollar pool candle read.
    Req.default_options(
      plug: fn conn ->
        Req.Test.json(conn, %{"data" => [dollar_pool_fixture(@pool)]})
      end
    )

    {changeset_a, log_a} = with_log(fn -> run_read_weekly_volume(stock) end)
    assert %Ash.Changeset{valid?: true, errors: []} = changeset_a
    assert Ash.Changeset.get_attribute(changeset_a, :weekly_volume_usd) == stock.weekly_volume_usd

    assert Ash.Changeset.get_attribute(changeset_a, :weekly_volume_through) ==
             stock.weekly_volume_through

    assert log_a =~ ":budget_exhausted"

    # Case 2: full page 1 of non-dollar pools and budget spent before page 2.
    non_dollar_pools =
      for i <- 1..20 do
        addr = "0x" <> String.pad_leading(Integer.to_string(i, 16), 40, "0")

        %{
          "attributes" => %{"address" => addr},
          "relationships" => %{
            "base_token" => %{"data" => %{"id" => "base_#{@token}"}},
            "quote_token" => %{
              "data" => %{"id" => "base_0x4200000000000000000000000000000000000006"}
            }
          }
        }
      end

    Req.default_options(plug: fn conn -> Req.Test.json(conn, %{"data" => non_dollar_pools}) end)

    {changeset_b, log_b} = with_log(fn -> run_read_weekly_volume(stock) end)
    assert %Ash.Changeset{valid?: true, errors: []} = changeset_b
    assert Ash.Changeset.get_attribute(changeset_b, :weekly_volume_usd) == stock.weekly_volume_usd

    assert Ash.Changeset.get_attribute(changeset_b, :weekly_volume_through) ==
             stock.weekly_volume_through

    assert log_b =~ ":budget_exhausted"
  end

  defp dollar_pool_fixture(address) do
    %{
      "attributes" => %{"address" => address},
      "relationships" => %{
        "base_token" => %{"data" => %{"id" => "base_#{@token}"}},
        "quote_token" => %{"data" => %{"id" => "base_#{usdc()}"}}
      }
    }
  end
end
