defmodule Regents.Autolaunch.ArchitectureImprovementsTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog
  import Plug.Conn
  import Plug.Test

  alias RegentChain.Call
  alias Regents.Autolaunch.Chain.{Abi, Multicall}
  alias Regents.Autolaunch.{Pool, ReadCache, WalletXray}
  alias Regents.Autolaunch.Pool.Math, as: PoolMath
  alias Regents.Autolaunch.Trade.Catalog, as: TradeCatalog
  alias RegentsWeb.Autolaunch.ShareCard.Cache, as: ShareCardCache
  alias RegentsWeb.Endpoint

  @wallet "0x0000000000000000000000000000000000000099"
  @custom_token "0x0000000000000000000000000000000000001234"
  @eth_feed "0x71041dddad3595f9ced3dccfbe3d1f4b0a16bb70"
  @usdc_feed "0x7e860098f58bbfc8648a4311b374b1d669a2bc6b"
  @aave_pool "0xa238dd80c259a72e81d7e4664a9801593f98d1c5"
  @hash "0x" <> String.duplicate("ab", 32)
  @max_uint256 Integer.pow(2, 256) - 1

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)
    {:ok, _} = Application.ensure_all_started(:cachex)

    unless Process.whereis(Regents.RateLimiter) do
      start_supervised!(Regents.RateLimiter)
    end

    unless Process.whereis(Regents.TaskSupervisor) do
      start_supervised!({Task.Supervisor, name: Regents.TaskSupervisor})
    end

    unless Process.whereis(Endpoint) do
      start_supervised!({Endpoint, server: false})
    end

    :ok
  end

  setup do
    unless ReadCache.started?() do
      start_supervised!(ReadCache)
    end

    ReadCache.clear!()
    Regents.Chain.NameResolver.clear_cache()

    old_req = Req.default_options()

    settings = [
      autolaunch_base_deployment:
        Application.app_dir(:regents, "priv/autolaunch/deployment/base.json"),
      autolaunch_base_deployment_id: "base-mainnet",
      prelaunch_read_only: true
    ]

    before = for {k, _} <- settings, do: {k, Application.fetch_env(:regents, k)}
    Application.put_all_env(regents: settings)

    on_exit(fn ->
      ReadCache.clear!()
      Req.default_options(old_req)

      for {k, prev} <- before do
        case prev do
          {:ok, v} -> Application.put_env(:regents, k, v)
          :error -> Application.delete_env(:regents, k)
        end
      end
    end)

    :ok
  end

  test "ReadCache coalesces 20 concurrent misses into one call, expires with Cachex 4.x expire:, and never caches :no_cache or errors" do
    cache = :"read_cache_test_#{System.unique_integer([:positive])}"
    start_supervised!({ReadCache, name: cache, max_entries: 50, interval: 20})

    parent = self()
    calls = :counters.new(1, [])

    loader = fn ->
      n = :counters.get(calls, 1) + 1
      :counters.add(calls, 1, 1)
      send(parent, {:loaded, n, self()})

      receive do
        :release -> {:ok, %{v: n}}
      after
        2_000 -> {:ok, %{v: n}}
      end
    end

    tasks =
      for _ <- 1..20 do
        Task.async(fn -> ReadCache.fetch(:hot_key, 80, [cache: cache], loader) end)
      end

    assert_receive {:loaded, 1, loader_pid}, 1_000
    Process.sleep(20)
    assert :counters.get(calls, 1) == 1
    send(loader_pid, :release)

    results = Enum.map(tasks, &Task.await/1)
    assert Enum.all?(results, &(&1 == {:ok, %{v: 1}}))
    assert :counters.get(calls, 1) == 1

    # Immediate warm hit does not invoke loader.
    assert {:ok, %{v: 1}} =
             ReadCache.fetch(:hot_key, 80, [cache: cache], fn ->
               :counters.add(calls, 1, 1)
               {:ok, %{v: 99}}
             end)

    assert :counters.get(calls, 1) == 1

    # Fresh bypass overwrites cache.
    assert {:ok, %{v: 2}} =
             ReadCache.fetch(:hot_key, 60, [cache: cache, fresh: true], fn ->
               {:ok, %{v: 2}}
             end)

    assert {:ok, %{v: 2}} = ReadCache.get(:hot_key, cache)

    # Real Cachex 4.x `expire:` evicts after TTL.
    Process.sleep(95)
    assert :miss == ReadCache.get(:hot_key, cache)

    # :no_cache and {:error, _} never populate cache.
    assert {:ok, :partial} =
             ReadCache.fetch(:incomplete_key, 10_000, [cache: cache], fn ->
               {:ok, :partial, :no_cache}
             end)

    assert :miss == ReadCache.get(:incomplete_key, cache)

    assert {:error, :rpc_down} =
             ReadCache.fetch(:err_key, 10_000, [cache: cache], fn ->
               {:error, :rpc_down}
             end)

    assert :miss == ReadCache.get(:err_key, cache)
  end

  test "every Cachex child in Autolaunch.Supervisor defines Cachex.Limit.Scheduled and ReadCache replaces dead :autolaunch_stocks_assets" do
    {:ok, {_flags, children}} = Regents.Autolaunch.Supervisor.init(serving?: false)
    ids = Enum.map(children, & &1.id)

    assert ReadCache.name() in ids
    refute :autolaunch_stocks_assets in ids

    cachex_children =
      Enum.filter(children, fn %{start: {mod, _fun, _args}} -> mod == Cachex end)

    assert [_, _, _, _, _, _, _, _] = cachex_children

    for %{id: id, start: {Cachex, :start_link, [opts]}} <- cachex_children do
      hooks = Keyword.get(opts, :hooks, [])

      assert Enum.any?(hooks, fn h ->
               is_tuple(h) and elem(h, 0) == :hook and elem(h, 1) == Cachex.Limit.Scheduled
             end),
             "expected Cachex.Limit.Scheduled hook on #{inspect(id)}"

      assert Keyword.get(opts, :expiration) != nil,
             "expected expiration sweep config on #{inspect(id)}"
    end
  end

  test "WalletXray caches complete scans, skips caching incomplete scans, and WalletController sets cache-control: no-store for fresh or incomplete reads" do
    rpc_hits = :counters.new(1, [])
    stub_wallet_rpc(@wallet, rpc_hits, fail_aave?: false)

    # First complete scan populates ReadCache and responds public, max-age=15.
    conn1 =
      conn(:get, "/api/v1/autolaunch/wallet/#{@wallet}")
      |> put_req_header("accept", "application/json")
      |> Endpoint.call(Endpoint.init([]))

    assert conn1.status == 200
    assert get_resp_header(conn1, "cache-control") == ["public, max-age=15"]
    hits_after_first = :counters.get(rpc_hits, 1)
    assert hits_after_first > 0

    # Second scan hits ReadCache with 0 RPC calls.
    conn2 =
      conn(:get, "/api/v1/autolaunch/wallet/#{@wallet}")
      |> put_req_header("accept", "application/json")
      |> Endpoint.call(Endpoint.init([]))

    assert conn2.status == 200
    assert get_resp_header(conn2, "cache-control") == ["public, max-age=15"]
    assert :counters.get(rpc_hits, 1) == hits_after_first

    # fresh=true bypasses cache and returns cache-control: no-store.
    conn3 =
      conn(:get, "/api/v1/autolaunch/wallet/#{@wallet}?fresh=true")
      |> put_req_header("accept", "application/json")
      |> Endpoint.call(Endpoint.init([]))

    assert conn3.status == 200
    assert get_resp_header(conn3, "cache-control") == ["no-store"]
    assert :counters.get(rpc_hits, 1) > hits_after_first

    # Incomplete scan is neither cached in ReadCache nor marked publicly cacheable.
    ReadCache.clear!()
    incomplete_hits = :counters.new(1, [])
    stub_wallet_rpc(@wallet, incomplete_hits, fail_aave?: true)

    conn4 =
      conn(:get, "/api/v1/autolaunch/wallet/#{@wallet}")
      |> put_req_header("accept", "application/json")
      |> Endpoint.call(Endpoint.init([]))

    assert conn4.status == 200
    assert get_resp_header(conn4, "cache-control") == ["no-store"]
    assert :miss == ReadCache.get({:wallet_xray, @wallet})
    first_incomplete = :counters.get(incomplete_hits, 1)
    assert {:ok, _} = WalletXray.scan(@wallet)
    assert :counters.get(incomplete_hits, 1) > first_incomplete
  end

  test "Trade.Catalog.resolve_asset caches custom Base ERC-20 metadata in ReadCache" do
    rpc_hits = :counters.new(1, [])
    sym_call = Call.encode("symbol()", [])
    name_call = Call.encode("name()", [])
    dec_call = Call.encode("decimals()", [])

    Req.default_options(
      plug: fn conn ->
        :counters.add(rpc_hits, 1, 1)

        result =
          case conn.body_params do
            %{"method" => "eth_chainId"} ->
              "0x2105"

            %{"method" => "eth_call", "params" => [%{"data" => "0x82ad56cb" <> raw}, _]} ->
              [reads] =
                ABI.decode(
                  "aggregate3((address,bool,bytes)[])",
                  Base.decode16!(raw, case: :mixed)
                )

              answers =
                for {_addr, true, cd} <- reads do
                  case "0x" <> Base.encode16(cd, case: :lower) do
                    ^sym_call -> {true, ABI.TypeEncoder.encode(["TEST"], [:string])}
                    ^name_call -> {true, ABI.TypeEncoder.encode(["Test Token"], [:string])}
                    ^dec_call -> {true, <<18::256>>}
                  end
                end

              "0x" <>
                Base.encode16(
                  ABI.TypeEncoder.encode([answers], [{:array, {:tuple, [:bool, :bytes]}}]),
                  case: :lower
                )
          end

        Req.Test.json(conn, %{jsonrpc: "2.0", id: 1, result: result})
      end
    )

    {:ok, lab} = TradeCatalog.lab(:base)
    rpc_opts = TradeCatalog.rpc_opts(:base, lab)
    blk = %{number: 100, timestamp: 1_700_000_000, hash: @hash}

    assert {:ok, %{symbol: "TEST", name: "Test Token", decimals: 18}} =
             TradeCatalog.resolve_asset(:base, @custom_token, blk, rpc_opts)

    hits = :counters.get(rpc_hits, 1)
    assert hits > 0

    # Second resolution hits ReadCache with zero RPC calls.
    assert {:ok, %{symbol: "TEST", name: "Test Token", decimals: 18}} =
             TradeCatalog.resolve_asset(:base, @custom_token, blk, rpc_opts)

    assert :counters.get(rpc_hits, 1) == hits
  end

  test "ShareCard.Cache enforces strict entry and byte ceilings with lock-free reads" do
    name = :"share_card_cache_test_#{System.unique_integer([:positive])}"
    start_supervised!({ShareCardCache, name: name, max_entries: 3, max_bytes: 20})

    # Insert 3 entries of 6 bytes each (18 bytes <= 20, 3 <= 3).
    assert :ok == ShareCardCache.put(name, :k1, "v1", "111111")
    assert :ok == ShareCardCache.put(name, :k2, "v1", "222222")
    assert :ok == ShareCardCache.put(name, :k3, "v1", "333333")
    assert %{entries: 3, bytes: 18} = ShareCardCache.stats(name)
    assert {:ok, "111111"} = ShareCardCache.get(name, :k1, "v1")

    # 4th entry evicts oldest (:k1) to stay within both entry cap and byte budget.
    assert :ok == ShareCardCache.put(name, :k4, "v1", "444444")
    assert :miss == ShareCardCache.get(name, :k1, "v1")
    assert {:ok, "444444"} = ShareCardCache.get(name, :k4, "v1")
    assert %{entries: 3, bytes: 18} = ShareCardCache.stats(name)

    # Larger entry (15 bytes) evicts oldest keys until total bytes <= 20.
    assert :ok == ShareCardCache.put(name, :big, "v1", String.duplicate("x", 15))
    assert :miss == ShareCardCache.get(name, :k2, "v1")
    assert :miss == ShareCardCache.get(name, :k3, "v1")
    assert :miss == ShareCardCache.get(name, :k4, "v1")
    assert {:ok, _} = ShareCardCache.get(name, :big, "v1")
    assert %{entries: 1, bytes: 15} = ShareCardCache.stats(name)

    # Single payload exceeding max_bytes is ignored without corrupting cache state.
    assert :ok == ShareCardCache.put(name, :huge, "v1", String.duplicate("y", 25))
    assert :miss == ShareCardCache.get(name, :huge, "v1")
    assert %{entries: 1, bytes: 15} = ShareCardCache.stats(name)
  end

  test "Multicall.read isolates unexpected worker crashes without killing the caller process" do
    Req.default_options(
      plug: fn _conn ->
        raise "simulated rpc worker crash"
      end
    )

    {:ok, lab} = TradeCatalog.lab(:base)
    rpc_opts = TradeCatalog.rpc_opts(:base, lab)
    blk = %{number: 100, timestamp: 1_700_000_000, hash: @hash}
    reads = [{@custom_token, Call.encode("decimals()", [])}]

    {result, _log} =
      with_log(fn ->
        Multicall.read(reads, blk, rpc_opts)
      end)

    assert result == {:error, :chain_unavailable}
  end

  test "Pool.Math preserves exact Q96/Q192, tick math, signed decoding, and quote truncation" do
    q96 = PoolMath.q96()
    assert Pool.price_ratio(q96, true, 18, 18) == PoolMath.price_ratio(q96, true, 18, 18)
    assert {:ok, %{value: "1", exact?: true}} = PoolMath.currency_per_token(q96, true, 18, 18)
    assert {:error, :invalid_sqrt_price} = PoolMath.currency_per_token(0, true, 18, 18)

    assert PoolMath.sqrt_at_tick(0) == q96
    assert PoolMath.sqrt_at_tick(60) > q96
    assert PoolMath.sqrt_at_tick(-60) < q96

    {a0, a1} = PoolMath.range_amounts(%{lower: -60, upper: 60, liquidity: 1_000_000}, q96)
    assert a0 > 0
    assert a1 > 0

    assert PoolMath.signed(0xFFFFFF, 24) == -1
    assert PoolMath.signed(0x7FFFFF, 24) == 8_388_607
    assert Pool.cut("1.234000000000000000999…") == "1.234"
  end

  defp stub_wallet_rpc(wallet, counter, opts) do
    ctx = %{
      fail_aave?: Keyword.get(opts, :fail_aave?, false),
      usdc: String.downcase(Abi.usdc_address()),
      mc: Multicall.address(),
      eth_bal: Call.encode("getEthBalance(address)", [wallet]),
      erc20_bal: Call.encode("balanceOf(address)", [wallet]),
      latest_round: Call.encode("latestRoundData()", []),
      aave_uad: Call.encode("getUserAccountData(address)", [wallet])
    }

    Req.default_options(
      plug: fn conn ->
        :counters.add(counter, 1, 1)
        Req.Test.json(conn, %{jsonrpc: "2.0", id: 1, result: rpc_reply(conn.body_params, ctx)})
      end
    )
  end

  defp rpc_reply(%{"method" => "eth_chainId"}, _ctx), do: "0x2105"

  defp rpc_reply(%{"method" => "eth_getBlockByNumber", "params" => ["latest", false]}, _ctx),
    do: %{number: "0x42", timestamp: "0x69340000", hash: @hash}

  defp rpc_reply(
         %{"method" => "eth_call", "params" => [%{"to" => to, "data" => "0x82ad56cb" <> raw}, _]},
         %{mc: to} = ctx
       ) do
    [reads] =
      ABI.decode("aggregate3((address,bool,bytes)[])", Base.decode16!(raw, case: :mixed))

    answers =
      for {addr, true, cd} <- reads do
        stub_call(
          "0x" <> Base.encode16(addr, case: :lower),
          "0x" <> Base.encode16(cd, case: :lower),
          ctx
        )
      end

    "0x" <>
      Base.encode16(
        ABI.TypeEncoder.encode([answers], [{:array, {:tuple, [:bool, :bytes]}}]),
        case: :lower
      )
  end

  defp rpc_reply(_, _ctx), do: "0x" <> String.duplicate("00", 32)

  defp stub_call(@eth_feed, data, %{latest_round: data}),
    do: {true, <<1::256, 250_000_000_000::256, 0::256, 1700::256, 1::256>>}

  defp stub_call(@usdc_feed, data, %{latest_round: data}),
    do: {true, <<1::256, 100_000_000::256, 0::256, 1700::256, 1::256>>}

  defp stub_call(mc, data, %{mc: mc, eth_bal: data}),
    do: {true, <<1_000_000_000_000_000_000::256>>}

  defp stub_call(usdc, data, %{usdc: usdc, erc20_bal: data}),
    do: {true, <<500_000_000::256>>}

  defp stub_call(@aave_pool, data, %{aave_uad: data, fail_aave?: true}),
    do: {false, <<>>}

  defp stub_call(@aave_pool, data, %{aave_uad: data}),
    do: {true, <<0::256, 0::256, 0::256, 0::256, 0::256, @max_uint256::256>>}

  defp stub_call(_target, _data, _ctx), do: {true, <<0::256>>}
end
