defmodule Regents.Autolaunch.StockTradeTest do
  use ExUnit.Case, async: false

  alias RegentChain.{BuilderCode, Call}
  alias Regents.Autolaunch.Chain.Multicall
  alias Regents.Autolaunch.Trade.{Catalog, Quote, Steps, StockPool}

  @v3_quoter "0x514c8b5f54112481e28028f1166bd78501089259"
  @v3_router "0x698cb2b6dd822994581fea6ea4fc755d1363a92f"
  @meta_quoter "0x1ddfec5058180c207f55bb77d95acdd0d8227868"
  @meta_router "0x9ee35bf1bd69a03c6f0393582030fce8bb93d418"
  @meta_sig "quoteExactInputSingleV3(address,address,uint256,uint160)"
  @valid_sqrt 64_331_550_190_944_928_034_034_440_247
  @min_sqrt_limit 4_295_128_740
  @max_sqrt_limit 1_461_446_703_485_210_103_287_273_052_203_988_822_378_723_970_341
  @signer "0x0000000000000000000000000000000000000042"
  @hash "0x" <> String.duplicate("ab", 32)
  @request %{chain: "base", sell: "USDC", buy: "NVDAc", amount: "10"}
  @single "quoteExactInputSingle((address,address,uint256,int24,uint160))"

  setup do
    old = Req.default_options()

    settings = [
      autolaunch_base_deployment:
        Application.app_dir(:regents, "priv/autolaunch/deployment/base.json"),
      autolaunch_base_deployment_id: "base-mainnet"
    ]

    before = for {k, _} <- settings, do: {k, Application.fetch_env(:regents, k)}
    Application.put_all_env(regents: settings)

    on_exit(fn ->
      Req.default_options(old)

      for {k, prev} <- before do
        case prev do
          {:ok, v} -> Application.put_env(:regents, k, v)
          :error -> Application.delete_env(:regents, k)
        end
      end
    end)

    :ok
  end

  test "a quote can use only the spacing-10 pool on the newer Slipstream deployment" do
    stub_pool("USDC", "NVDAc", 10_000_000, 10, 20_000_000)
    assert {:ok, quote} = Quote.quote(@request)
    assert quote.best.router == @v3_router
    assert quote.best.params.tick_spacing == 10
    assert quote.best.formatted_out == "0.2"
    assert quote.formatted_min_out == "0.199"
    assert quote.quotes == [quote.best]
    assert quote.block.hash == @hash
  end

  test "small stock sales use the stock's eight-decimal units and spacing one" do
    stub_pool("WRDc", "USDC", 1, 1, 5)

    assert {:ok, quote} =
             Quote.quote(%{@request | sell: "WRDc", buy: "USDC", amount: "0.00000001"})

    assert quote.amount_in == 1
    assert quote.best.formatted_out == "0.000005"
    assert quote.best.params.tick_spacing == 1
  end

  test "preparation approves and swaps on the same router that produced the winning quote" do
    stub_pool("USDC", "NVDAc", 10_000_000, 10, 20_000_000)
    {:ok, %{steps: [approval, swap]} = prepared} = Steps.prepare(@request, @signer)
    assert is_nil(prepared.blocked)
    assert prepared.wallet_balance == 10_000_000
    assert approval.to == prepared.quote.sell.address

    assert approval.data ==
             BuilderCode.append(Call.encode("approve(address,uint256)", [@v3_router, 10_000_000]))

    assert swap.to == @v3_router
    assert swap.value == "0x0"

    expected =
      {prepared.quote.sell.address, prepared.quote.buy.address, 10, @signer, 1700, 10_000_000,
       19_900_000, 0}

    assert swap.data ==
             BuilderCode.append(
               Call.encode(
                 "exactInputSingle((address,address,int24,address,uint256,uint256,uint256,uint160))",
                 [expected]
               )
             )
  end

  test "pool evidence cannot manufacture a quote when every read reverts" do
    rpc(fn _to, _data -> {false, <<>>} end)
    assert {:error, :no_liquidity} = Quote.quote(@request)
  end

  test "a response with no output is ineligible even when the contract call succeeds" do
    stub_pool("USDC", "NVDAc", 10_000_000, 10, 0)
    assert {:error, :no_liquidity} = Quote.quote(@request)
  end

  test "independent quotes observe different block reads" do
    stub_pool("USDC", "NVDAc", 10_000_000, 10, 20_000_000)
    assert {:ok, %{best: %{amount_out: 20_000_000}}} = Quote.quote(@request)
    stub_pool("USDC", "NVDAc", 10_000_000, 10, 12_000_000)
    assert {:ok, %{best: %{amount_out: 12_000_000}}} = Quote.quote(@request)
  end

  test "the original Slipstream deployment is still quoted for existing pairs" do
    routers = Catalog.base_routers()
    data = quote_data("USDC", "WETH", 10_000_000, 100)

    rpc(fn target, call ->
      if target == routers.aerodrome_cl_quoter and call == data,
        do: {true, <<1234::256, 0::256, 0::256, 500::256>>},
        else: {false, <<>>}
    end)

    assert {:ok, %{best: best}} = Quote.quote(%{@request | buy: "WETH"})
    assert best.router == routers.aerodrome_cl_router
    assert best.params.tick_spacing == 100
  end

  test "a quote can use Aerodrome MetaDEX Slipstream via Metaquoter and beats V3 when output is higher" do
    v3_call = quote_data("USDC", "NVDAc", 10_000_000, 10)
    meta_call = meta_quote_data("USDC", "NVDAc", 10_000_000, 10)
    balance = Call.encode("balanceOf(address)", [@signer])
    allowance = Call.encode("allowance(address,address)", [@signer, @meta_router])
    {:ok, usdc} = Catalog.find_asset(:base, "USDC")

    rpc(fn target, call ->
      case {target, call} do
        {@v3_quoter, ^v3_call} -> {true, <<18_000_000::256, 0::256, 0::256, 500::256>>}
        {@meta_quoter, ^meta_call} -> {true, <<21_000_000::256, @valid_sqrt::256, 1::256>>}
        {addr, ^balance} when addr == usdc.address -> {true, <<10_000_000::256>>}
        {addr, ^allowance} when addr == usdc.address -> {true, <<0::256>>}
        _other -> {false, <<>>}
      end
    end)

    assert {:ok, %{steps: [approval, swap], quote: quote}} = Steps.prepare(@request, @signer)
    assert quote.best.venue_id == "aerodrome-cl-meta-10"
    assert quote.best.router == @meta_router
    assert quote.best.params.tick_spacing == 10
    assert quote.best.formatted_out == "0.21"
    assert length(quote.quotes) == 2

    assert approval.data ==
             BuilderCode.append(
               Call.encode("approve(address,uint256)", [@meta_router, 10_000_000])
             )

    assert swap.to == @meta_router

    expected =
      {quote.sell.address, quote.buy.address, 10, @signer, 1700, 10_000_000, 20_895_000, 0}

    assert swap.data ==
             BuilderCode.append(
               Call.encode(
                 "exactInputSingle((address,address,int24,address,uint256,uint256,uint256,uint160))",
                 [expected]
               )
             )
  end

  test "Metaquoter partial-fill quotes at TickMath sqrt price extremes are rejected" do
    meta_call = meta_quote_data("USDC", "NVDAc", 10_000_000, 10)

    for bad_sqrt <- [0, @min_sqrt_limit, @max_sqrt_limit] do
      rpc(fn
        @meta_quoter, ^meta_call -> {true, <<21_000_000::256, bad_sqrt::256, 1::256>>}
        _other, _data -> {false, <<>>}
      end)

      assert {:error, :no_liquidity} = Quote.quote(@request)
    end
  end

  test "newly unlocked MetaDEX Base stocks including ANTc and BRK.Bc can be quoted" do
    for symbol <- ~w(ANTc CRCLc INTCc TTWOc ORCLc HOODc BRK.Bc) do
      meta_call = meta_quote_data("USDC", symbol, 10_000_000, 10)

      rpc(fn
        @meta_quoter, ^meta_call -> {true, <<15_000_000::256, @valid_sqrt::256, 1::256>>}
        _other, _data -> {false, <<>>}
      end)

      assert {:ok, %{best: best}} = Quote.quote(%{@request | buy: symbol})
      assert best.router == @meta_router
      assert best.venue_id == "aerodrome-cl-meta-10"
      assert best.formatted_out == "0.15"
    end
  end

  test "native ETH <-> WETH wraps and unwraps 1:1 with zero approvals and wei value" do
    mc = Multicall.address()
    eth_bal = Call.encode("getEthBalance(address)", [@signer])
    weth_bal = Call.encode("balanceOf(address)", [@signer])
    weth = Catalog.weth_address()

    rpc(fn
      ^mc, ^eth_bal -> {true, <<2_000_000_000_000_000_000::256>>}
      ^weth, ^weth_bal -> {true, <<2_000_000_000_000_000_000::256>>}
      _other, _data -> {false, <<>>}
    end)

    assert {:ok, %{steps: [wrap], approved: true, quote: wrap_q}} =
             Steps.prepare(%{chain: "base", sell: "ETH", buy: "WETH", amount: "1"}, @signer)

    assert wrap_q.best.kind == :weth_wrap
    assert wrap_q.best.formatted_out == "1"
    assert wrap.step == "wrap"
    assert wrap.to == weth
    assert wrap.value == "0xde0b6b3a7640000"
    assert wrap.data == BuilderCode.append(Call.encode("deposit()", []))

    assert {:ok, %{steps: [unwrap], approved: true, quote: unwrap_q}} =
             Steps.prepare(%{chain: "base", sell: "WETH", buy: "ETH", amount: "1"}, @signer)

    assert unwrap_q.best.kind == :weth_unwrap
    assert unwrap.step == "unwrap"
    assert unwrap.to == weth
    assert unwrap.value == "0x0"
    assert unwrap.data == BuilderCode.append(Call.encode("withdraw(uint256)", [1_000_000_000_000_000_000]))
  end

  test "native ETH -> USDC prepares single-step swap with msg.value and zero approval, plus preflight gas simulation" do
    routers = Catalog.base_routers()
    {:ok, usdc} = Catalog.find_asset(:base, "USDC")
    amt = 100_000_000_000_000_000
    uni_quote =
      Call.encode("quoteExactInputSingle((address,address,uint256,uint24,uint160))", [
        {Catalog.weth_address(), usdc.address, amt, 500, 0}
      ])

    mc = Multicall.address()
    eth_bal = Call.encode("getEthBalance(address)", [@signer])

    rpc(fn
      target, ^uni_quote when target == routers.uniswap_v3_quoter ->
        {true, <<250_000_000::256, 0::256, 0::256, 120_000::256>>}

      ^mc, ^eth_bal ->
        {true, <<1_000_000_000_000_000_000::256>>}

      _other, _data ->
        {false, <<>>}
    end)

    assert {:ok, %{steps: [swap], approved: true, simulation: %{status: "ok", gas_estimate: 145_000}}} =
             Steps.prepare(%{chain: "base", sell: "ETH", buy: "USDC", amount: "0.1"}, @signer)

    assert swap.step == "swap"
    assert swap.to == routers.uniswap_v3_router
    assert swap.value == "0x16345785d8a0000"
  end

  test "USDC -> native ETH wraps exactInputSingle and unwrapWETH9 in router multicall" do
    routers = Catalog.base_routers()
    {:ok, usdc} = Catalog.find_asset(:base, "USDC")
    amt = 100_000_000

    uni_quote =
      Call.encode("quoteExactInputSingle((address,address,uint256,uint24,uint160))", [
        {usdc.address, Catalog.weth_address(), amt, 500, 0}
      ])

    bal = Call.encode("balanceOf(address)", [@signer])
    allow = Call.encode("allowance(address,address)", [@signer, routers.uniswap_v3_router])

    rpc(fn
      target, ^uni_quote when target == routers.uniswap_v3_quoter ->
        {true, <<40_000_000_000_000_000::256, 0::256, 0::256, 130_000::256>>}

      target, ^bal when target == usdc.address ->
        {true, <<amt::256>>}

      target, ^allow when target == usdc.address ->
        {true, <<0::256>>}

      _other, _data ->
        {false, <<>>}
    end)

    assert {:ok, %{steps: [approval, swap], approved: false, simulation: %{status: "pending_approval"}}} =
             Steps.prepare(%{chain: "base", sell: "USDC", buy: "ETH", amount: "100"}, @signer)

    assert approval.to == usdc.address
    assert swap.to == routers.uniswap_v3_router
    assert swap.value == "0x0"

    swap_inner =
      Call.encode("exactInputSingle((address,address,uint24,address,uint256,uint256,uint160))", [
        {usdc.address, Catalog.weth_address(), 500, routers.uniswap_v3_router, amt,
         39_800_000_000_000_000, 0}
      ])

    unwrap_inner = Call.encode("unwrapWETH9(uint256,address)", [39_800_000_000_000_000, @signer])
    expected_mc = BuilderCode.append(Call.encode("multicall(bytes[])", [[swap_inner, unwrap_inner]]))
    assert swap.data == expected_mc
  end

  test "Uniswap V3 2-hop routes AERO -> WETH -> USDC when direct pool has no liquidity" do
    routers = Catalog.base_routers()
    {:ok, aero} = Catalog.find_asset(:base, "AERO")
    {:ok, usdc} = Catalog.find_asset(:base, "USDC")
    {:ok, ab} = RegentChain.Address.decode(aero.address)
    {:ok, wb} = RegentChain.Address.decode(Catalog.weth_address())
    {:ok, ub} = RegentChain.Address.decode(usdc.address)

    path =
      "0x" <>
        Base.encode16(
          <<ab::binary-size(20), 3000::24, wb::binary-size(20), 500::24, ub::binary-size(20)>>,
          case: :lower
        )

    amt = 10_000_000_000_000_000_000
    two_hop_call = Call.encode("quoteExactInput(bytes,uint256)", [path, amt])
    bal = Call.encode("balanceOf(address)", [@signer])
    allow = Call.encode("allowance(address,address)", [@signer, routers.uniswap_v3_router])

    rpc(fn
      target, ^two_hop_call when target == routers.uniswap_v3_quoter ->
        {true, <<5_500_000::256, 128::256, 160::256, 185_000::256>>}

      target, ^bal when target == aero.address ->
        {true, <<amt::256>>}

      target, ^allow when target == aero.address ->
        {true, <<0::256>>}

      _other, _data ->
        {false, <<>>}
    end)

    assert {:ok, %{quote: q, steps: [_approval, swap]}} =
             Steps.prepare(%{chain: "base", sell: "AERO", buy: "USDC", amount: "10"}, @signer)

    assert q.best.kind == :uniswap_v3_two_hop
    assert q.best.params.path_symbols == ["AERO", "WETH", "USDC"]
    assert q.best.formatted_out == "5.5"

    expected =
      BuilderCode.append(
        Call.encode("exactInput((bytes,address,uint256,uint256))", [
          {path, @signer, amt, 5_472_500}
        ])
      )

    assert swap.data == expected
  end

  test "Base cross-venue 2-hop routes native ETH -> USDC -> NVDAc" do
    routers = Catalog.base_routers()
    {:ok, usdc} = Catalog.find_asset(:base, "USDC")
    {:ok, nvda} = Catalog.find_asset(:base, "NVDAc")
    amt = 100_000_000_000_000_000
    hop1_call =
      Call.encode("quoteExactInputSingle((address,address,uint256,uint24,uint160))", [
        {Catalog.weth_address(), usdc.address, amt, 500, 0}
      ])

    mc = Multicall.address()
    hop2_call = quote_data("USDC", "NVDAc", 200_000_000, 10)
    eth_bal = Call.encode("getEthBalance(address)", [@signer])

    rpc(fn
      target, ^hop1_call when target == routers.uniswap_v3_quoter ->
        {true, <<200_000_000::256, 0::256, 0::256, 110_000::256>>}

      @v3_quoter, ^hop2_call ->
        {true, <<150_000_000::256, 0::256, 0::256, 120_000::256>>}

      ^mc, ^eth_bal ->
        {true, <<1_000_000_000_000_000_000::256>>}

      _other, _data ->
        {false, <<>>}
    end)

    assert {:ok, %{quote: q, steps: [hop1_swap, usdc_approval, hop2_swap]}} =
             Steps.prepare(%{chain: "base", sell: "ETH", buy: "NVDAc", amount: "0.1"}, @signer)

    assert q.best.kind == :base_cross_two_hop
    assert q.best.params.path_symbols == ["ETH", "USDC", "NVDAc"]
    assert hop1_swap.step == "swap_hop_1"
    assert hop1_swap.value == "0x16345785d8a0000"
    assert usdc_approval.step == "usdc_approval"
    assert usdc_approval.to == usdc.address
    assert hop2_swap.step == "swap_hop_2"
    assert hop2_swap.to == @v3_router
    assert nvda.decimals == 8
  end

  test "arbitrary Base ERC-20 address resolves on-chain via Multicall3 and quotes" do
    routers = Catalog.base_routers()
    {:ok, usdc} = Catalog.find_asset(:base, "USDC")
    custom = "0x1111111111111111111111111111111111112222"
    sym_call = Call.encode("symbol()", [])
    name_call = Call.encode("name()", [])
    dec_call = Call.encode("decimals()", [])
    amt = 10_000_000

    uni_quote =
      Call.encode("quoteExactInputSingle((address,address,uint256,uint24,uint160))", [
        {usdc.address, custom, amt, 3000, 0}
      ])

    rpc(fn
      ^custom, ^sym_call -> {true, ABI.TypeEncoder.encode(["FOO"], [:string])}
      ^custom, ^name_call -> {true, ABI.TypeEncoder.encode(["Foo Token"], [:string])}
      ^custom, ^dec_call -> {true, <<18::256>>}
      target, ^uni_quote when target == routers.uniswap_v3_quoter ->
        {true, <<5_000_000_000_000_000_000::256, 0::256, 0::256, 110_000::256>>}
      _other, _data -> {false, <<>>}
    end)

    assert {:ok, q} = Quote.quote(%{chain: "base", sell: "USDC", buy: custom, amount: "10"})
    assert q.buy.symbol == "FOO"
    assert q.buy.name == "Foo Token"
    assert q.buy.decimals == 18
    assert q.buy.category == "custom"
    assert q.best.formatted_out == "5"
  end

  defp meta_quote_data(sell, buy, amount, spacing) do
    {:ok, a} = Catalog.find_asset(:base, sell)
    {:ok, b} = Catalog.find_asset(:base, buy)
    {:ok, pool} = StockPool.meta_address(a.address, b.address, spacing)
    Call.encode(@meta_sig, [pool, a.address, amount, 0])
  end

  defp stub_pool(sell, buy, amount, spacing, output) do
    wanted = quote_data(sell, buy, amount, spacing)
    balance = Call.encode("balanceOf(address)", [@signer])
    allowance = Call.encode("allowance(address,address)", [@signer, @v3_router])
    {:ok, asset} = Catalog.find_asset(:base, sell)

    rpc(fn target, data ->
      case {target, data} do
        {@v3_quoter, ^wanted} -> {true, <<output::256, 0::256, 0::256, 500::256>>}
        {address, ^balance} when address == asset.address -> {true, <<amount::256>>}
        {address, ^allowance} when address == asset.address -> {true, <<0::256>>}
        _other -> {false, <<>>}
      end
    end)
  end

  defp quote_data(sell, buy, amount, spacing) do
    {:ok, a} = Catalog.find_asset(:base, sell)
    {:ok, b} = Catalog.find_asset(:base, buy)
    Call.encode(@single, [{a.address, b.address, amount, spacing, 0}])
  end

  defp rpc(respond) do
    Req.default_options(
      plug: fn conn ->
        result = reply(conn.body_params, respond)
        Req.Test.json(conn, %{jsonrpc: "2.0", id: 1, result: result})
      end
    )
  end

  defp reply(%{"method" => "eth_chainId"}, _), do: "0x2105"
  defp reply(%{"method" => "eth_estimateGas"}, _), do: "0x23668"

  defp reply(%{"method" => "eth_getBlockByNumber", "params" => ["latest", false]}, _) do
    %{number: "0x42", timestamp: "0x44c", hash: @hash}
  end

  defp reply(
         %{
           "method" => "eth_call",
           "params" => [call, %{"blockHash" => @hash, "requireCanonical" => true}]
         },
         respond
       ) do
    assert call["to"] == Multicall.address()
    "0x82ad56cb" <> data = call["data"]
    [reads] = ABI.decode("aggregate3((address,bool,bytes)[])", Base.decode16!(data, case: :mixed))
    results = for {address, true, calldata} <- reads, do: respond.(hex(address), hex(calldata))
    hex(ABI.TypeEncoder.encode([results], [{:array, {:tuple, [:bool, :bytes]}}]))
  end

  defp hex(binary), do: "0x" <> Base.encode16(binary, case: :lower)
end
