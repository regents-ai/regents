defmodule Regents.Autolaunch.BaseEarnTerminalTest do
  use ExUnit.Case, async: false

  alias RegentChain.{BuilderCode, Call}
  alias Regents.Autolaunch.Chain.Multicall
  alias Regents.Autolaunch.Earn
  alias Regents.Autolaunch.Earn.{Catalog, Chain, Steps}

  @signer "0x0000000000000000000000000000000000000042"
  @weth "0x4200000000000000000000000000000000000006"
  @usdc "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913"
  @aave_pool "0xa238dd80c259a72e81d7e4664a9801593f98d1c5"
  @ausdc "0x4e65fe4dba92790696d040ac24aa414708f5c0ab"
  @aweth "0xd4a0e0b9149bcee3c920d2e00b5de09138fd8bb7"
  @morpho_gauntlet "0xee8f4ec5672f09119b96ab6fb59c27e1b7e44b61"
  @hash "0x" <> String.duplicate("ef", 32)
  @ray Integer.pow(10, 27)

  setup do
    old = Req.default_options()

    settings = [
      earn: :on,
      earn_external_rewards: false,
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

  test "expanded Base Earn catalog includes all 23 verified Base vaults across Aave, Morpho, Spark, Compound, and Fluid" do
    base_ids =
      Catalog.products()
      |> Enum.filter(&(&1.chain_id == 8453))
      |> Enum.map(& &1.id)

    assert length(base_ids) == 23

    for id <- ~w(
          aave-usdc aave-weth aave-cbbtc aave-eurc aave-cbeth aave-wsteth aave-weeth
          morpho-moonwell-usdc morpho-spark-usdc morpho-steakhouse-eurc morpho-moonwell-eurc
          morpho-gauntlet-weth morpho-moonwell-cbbtc morpho-gauntlet-cbbtc
          compound-usdc compound-weth compound-aero fluid-weth spark-susdc
        ) do
      assert id in base_ids
    end
  end

  test "parse_merkl_opportunities extracts highest positive APR per Base vault address" do
    items = [
      %{"identifier" => "0xee8f4ec5672f09119b96ab6fb59c27e1b7e44b61WHITELIST", "apr" => 1.5},
      %{"identifier" => "0xee8f4ec5672f09119b96ab6fb59c27e1b7e44b61", "apr" => 2.5},
      %{"identifier" => "invalid", "apr" => 10.0},
      %{"identifier" => "0xa238dd80c259a72e81d7e4664a9801593f98d1c5", "apr" => 0}
    ]

    parsed = Chain.parse_merkl_opportunities(items)
    assert Map.keys(parsed) == [@morpho_gauntlet]
    assert parsed[@morpho_gauntlet] == trunc(0.025 * @ray)
  end

  test "native ETH deposit into Base WETH vault prepends WETH.deposit() ahead of approve and supply" do
    mc = Multicall.address()
    eth_bal = Call.encode("getEthBalance(address)", [@signer])
    units = 500_000_000_000_000_000

    stub_aave_and_morpho(fn
      ^mc, ^eth_bal -> {true, <<1_000_000_000_000_000_000::256>>}
      _t, _d -> nil
    end)

    assert {:ok, prep} =
             Steps.prepare(
               %{product: "aave-weth", kind: :deposit, amount: units, from_native_eth: true},
               @signer
             )

    assert is_nil(prep.blocked)
    assert [wrap, approve, supply] = prep.steps
    assert wrap.step == "wrap_eth"
    assert wrap.to == @weth
    assert wrap.value == "0x" <> String.downcase(Integer.to_string(units, 16))
    assert wrap.data == BuilderCode.append(Call.encode("deposit()", []))
    assert approve.step == "asset_approval"
    assert supply.step == "supply"

    # Rejects from_native_eth on non-WETH vaults
    assert {:error, :native_eth_unsupported} =
             Steps.prepare(
               %{product: "aave-usdc", kind: :deposit, amount: 10_000_000, from_native_eth: true},
               @signer
             )
  end

  test "prepare_earn_rebalance emits [withdraw, approve, supply] across Aave -> Morpho USDC vaults for public signer" do
    stub_aave_and_morpho()
    units = 250_000_000

    assert {:ok, reb} =
             Earn.prepare_earn_rebalance(
               "aave-usdc",
               "morpho-gauntlet-usdc",
               %{amount: units, signer: @signer},
               actor: %{role: :public}
             )

    assert reb.kind == :rebalance
    assert is_nil(reb.blocked)
    assert reb.amount == units
    assert [withdraw, approve, supply] = reb.steps
    assert withdraw.step == "withdraw"
    assert withdraw.to == @aave_pool
    assert approve.step == "rebalance_approval"
    assert approve.to == @usdc
    assert approve.data == BuilderCode.append(Call.encode("approve(address,uint256)", [@morpho_gauntlet, units]))
    assert supply.step == "supply"
    assert supply.to == @morpho_gauntlet
    assert supply.data == BuilderCode.append(Call.encode("deposit(uint256,address)", [units, @signer]))

    # Cross-asset rebalance is rejected cleanly
    assert {:error, _} =
             Earn.prepare_earn_rebalance(
               "aave-usdc",
               "aave-weth",
               %{amount: units, signer: @signer},
               actor: %{role: :public}
             )
  end

  test "prepare_aave_repay emits [repay_approval, IPool.repay] with variable rate mode 2 and Builder Code" do
    units = 100_000_000
    bal = Call.encode("balanceOf(address)", [@signer])
    allow = Call.encode("allowance(address,address)", [@signer, @aave_pool])

    stub_aave_and_morpho(fn
      @usdc, ^bal -> {true, <<500_000_000::256>>}
      @usdc, ^allow -> {true, <<0::256>>}
      _t, _d -> nil
    end)

    assert {:ok, rep} =
             Earn.prepare_aave_repay(
               "USDC",
               units,
               %{signer: @signer},
               actor: %{role: :public}
             )

    assert rep.kind == :aave_repay
    assert rep.asset == "USDC"
    assert rep.formatted_amount == "100"
    assert is_nil(rep.blocked)
    assert [approve, repay] = rep.steps
    assert approve.step == "repay_approval"
    assert approve.to == @usdc
    assert approve.data == BuilderCode.append(Call.encode("approve(address,uint256)", [@aave_pool, units]))
    assert repay.step == "repay"
    assert repay.to == @aave_pool

    assert repay.data ==
             BuilderCode.append(
               Call.encode("repay(address,uint256,uint256,address)", [@usdc, units, 2, @signer])
             )

    # Fails closed for nil actor
    assert {:error, %Ash.Error.Forbidden{}} =
             Earn.prepare_aave_repay("USDC", units, %{signer: @signer}, actor: nil)
  end

  defp stub_aave_and_morpho(override \\ fn _, _ -> nil end) do
    aave_usdc_res = Call.encode("getReserveData(address)", [@usdc])
    aave_weth_res = Call.encode("getReserveData(address)", [@weth])
    norm_usdc = Call.encode("getReserveNormalizedIncome(address)", [@usdc])
    norm_weth = Call.encode("getReserveNormalizedIncome(address)", [@weth])
    virt_usdc = Call.encode("getVirtualUnderlyingBalance(address)", [@usdc])
    virt_weth = Call.encode("getVirtualUnderlyingBalance(address)", [@weth])
    tot_sup = Call.encode("totalSupply()", [])
    scaled_sup = Call.encode("scaledTotalSupply()", [])
    bal_call = Call.encode("balanceOf(address)", [@signer])
    asset_call = Call.encode("asset()", [])
    tot_assets = Call.encode("totalAssets()", [])
    max_dep = Call.encode("maxDeposit(address)", [@signer])
    max_wd = Call.encode("maxWithdraw(address)", [@signer])
    conv_1e18 = Call.encode("convertToAssets(uint256)", [Integer.pow(10, 18)])

    respond = fn target, data ->
      case override.(target, data) do
        {ok, bin} ->
          {ok, bin}

        nil ->
          case {target, data} do
            {@aave_pool, ^aave_usdc_res} ->
              {true, reserve_words(6, @ausdc, div(3 * @ray, 100))}

            {@aave_pool, ^aave_weth_res} ->
              {true, reserve_words(18, @aweth, div(2 * @ray, 100))}

            {@aave_pool, call} when call in [norm_usdc, norm_weth] ->
              {true, <<@ray::256>>}

            {@aave_pool, call} when call in [virt_usdc, virt_weth] ->
              {true, <<10_000_000_000_000_000_000::256>>}

            {tok, call} when tok in [@ausdc, @aweth] and call in [tot_sup, scaled_sup] ->
              {true, <<5_000_000_000::256>>}

            {@ausdc, ^bal_call} ->
              {true, <<1_000_000_000::256>>}

            {@morpho_gauntlet, ^asset_call} ->
              {true, pad_addr_bin(@usdc)}

            {@morpho_gauntlet, ^tot_assets} ->
              {true, <<50_000_000_000::256>>}

            {@morpho_gauntlet, ^max_dep} ->
              {true, <<Integer.pow(2, 255)::256>>}

            {@morpho_gauntlet, ^max_wd} ->
              {true, <<0::256>>}

            {@morpho_gauntlet, ^conv_1e18} ->
              {true, <<1_050_000::256>>}

            _ ->
              {true, <<0::256>>}
          end
      end
    end

    Req.default_options(
      plug: fn conn ->
        result = reply(conn.body_params, respond)
        Req.Test.json(conn, %{jsonrpc: "2.0", id: 1, result: result})
      end
    )
  end

  defp reserve_words(decimals, "0x" <> a_hex, rate) do
    cfg = Bitwise.bsl(decimals, 48) + Bitwise.bsl(1, 56)
    atoken_word = String.to_integer(a_hex, 16)

    words = [cfg, 0, rate, 0, 0, 0, 0, 0, atoken_word, 0, 0, 0, 0, 0, 0]
    IO.iodata_to_binary(for w <- words, do: <<w::256>>)
  end

  defp pad_addr_bin("0x" <> hex), do: <<0::96, Base.decode16!(hex, case: :mixed)::binary-size(20)>>

  defp reply(%{"method" => "eth_chainId"}, _), do: "0x2105"

  defp reply(%{"method" => "eth_getBlockByNumber", "params" => ["latest", false]}, _) do
    %{number: "0x10000", timestamp: "0x69340000", hash: @hash}
  end

  defp reply(%{"method" => "eth_getBlockByNumber"}, _) do
    %{number: "0x5000", timestamp: "0x69320000", hash: @hash}
  end

  defp reply(%{"method" => "eth_call", "params" => [%{"to" => to, "data" => data}, _]}, respond) do
    if to == Multicall.address() do
      "0x82ad56cb" <> raw = data
      [reads] = ABI.decode("aggregate3((address,bool,bytes)[])", Base.decode16!(raw, case: :mixed))
      results = for {addr, true, cd} <- reads, do: respond.(hex(addr), hex(cd))
      hex(ABI.TypeEncoder.encode([results], [{:array, {:tuple, [:bool, :bytes]}}]))
    else
      case respond.(String.downcase(to), String.downcase(data)) do
        {true, bin} -> hex(bin)
        _ -> "0x"
      end
    end
  end

  defp hex(binary), do: "0x" <> Base.encode16(binary, case: :lower)
end
