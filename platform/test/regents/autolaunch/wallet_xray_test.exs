defmodule Regents.Autolaunch.WalletXrayTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest
  import Plug.Conn
  import Plug.Test

  alias RegentChain.{BuilderCode, Call}
  alias Regents.Autolaunch.Chain.Multicall
  alias Regents.Autolaunch.Trade.Catalog, as: TradeCatalog
  alias Regents.Autolaunch.WalletXray
  alias RegentsWeb.Autolaunch.PortfolioLive
  alias RegentsWeb.Endpoint

  @wallet "0x0000000000000000000000000000000000000042"
  @usdc "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913"
  @ausdc "0x4e65fe4dba92790696d040ac24aa414708f5c0ab"
  @aave_pool "0xa238dd80c259a72e81d7e4664a9801593f98d1c5"
  @uni_router "0x2626664c2603336e57b271c5c0b26f421741e481"
  @eth_feed "0x71041dddad3595f9ced3dccfbe3d1f4b0a16bb70"
  @usdc_feed "0x7e860098f58bbfc8648a4311b374b1d669a2bc6b"
  @basenames_resolver "0xc6d566a56a1aff6508b41f6c90ff131615583bcd"
  @hash "0x" <> String.duplicate("cd", 32)
  @max_uint256 Integer.pow(2, 256) - 1

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)
    unless Process.whereis(Endpoint), do: start_supervised!({Endpoint, server: false})
    :ok
  end

  setup do
    old = Req.default_options()

    settings = [
      autolaunch_base_deployment:
        Application.app_dir(:regents, "priv/autolaunch/deployment/base.json"),
      autolaunch_base_deployment_id: "base-mainnet",
      prelaunch_read_only: true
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

  test "scans Base spot balances, Aave health factor, Earn supply, and unlimited approvals in one block" do
    stub_wallet_rpc(@wallet)

    assert {:ok, snap} = WalletXray.scan(@wallet, fresh: true)
    assert snap.address == @wallet
    assert snap.block.hash == @hash

    # Spot balances: 1 ETH ($2,500) + 500 USDC ($500)
    assert Enum.map(snap.spot_balances, & &1.symbol) == ["ETH", "USDC"]
    assert snap.summary.spot_usd == "3000.00"
    assert snap.summary.idle_cash_usd == "3000.00"

    # Earn position: 1,000 aUSDC on Aave V3
    assert [%{product_id: "aave-usdc", balance: "1000", usd_value: "1000.00"}] =
             snap.earn_positions

    # Aave borrow & health factor: $400 debt, HF 1.25 -> at_risk
    assert snap.borrow_positions.aave_v3.status == "at_risk"
    assert snap.borrow_positions.aave_v3.health_factor == "1.25"
    assert snap.summary.health_status == "at_risk"
    assert snap.summary.debt_usd == "400.00"
    assert snap.summary.net_worth_usd == "3600.00"

    # Approvals: unlimited USDC -> SwapRouter02
    assert [%{token_symbol: "USDC", spender_address: @uni_router, unlimited?: true}] =
             snap.approvals

    assert snap.summary.unlimited_approvals == 1

    kinds = Enum.map(snap.recommendations, & &1.kind)
    assert "health_factor" in kinds
    assert "approval_hygiene" in kinds
  end

  test "resolves .base.eth Basenames directly against Base L2 Resolver" do
    {:ok, node} = AgentEns.Verify.namehash("alice.base.eth")
    node_hex = "0x" <> Base.encode16(node, case: :lower)
    addr_call = Call.encode("addr(bytes32)", [node_hex])
    stub_wallet_rpc(@wallet, %{@basenames_resolver => %{addr_call => pad_address(@wallet)}})

    assert {:ok, snap} = WalletXray.scan("alice.base.eth", fresh: true)
    assert snap.address == @wallet
    assert snap.input_name == "alice.base.eth"
  end

  test "prepare_revoke_for_actor emits Builder-Code approve(spender, 0) for public signer and fails closed for nil" do
    assert {:error, :authentication_required} =
             WalletXray.prepare_revoke_for_actor(
               %{token: @usdc, spender: @uni_router, signer: @wallet},
               nil
             )

    assert {:error, :wallet_required} =
             WalletXray.prepare_revoke_for_actor(
               %{token: @usdc, spender: @uni_router},
               %{role: :public}
             )

    assert {:error, :invalid_token} =
             WalletXray.prepare_revoke_for_actor(
               %{token: TradeCatalog.native_address(), spender: @uni_router, signer: @wallet},
               %{role: :public}
             )

    assert {:ok, prep} =
             WalletXray.prepare_revoke_for_actor(
               %{token: @usdc, spender: @uni_router, signer: @wallet},
               %{role: :public}
             )

    assert [step] = prep.steps
    assert step.step == "revoke"
    assert step.to == @usdc
    assert step.value == "0x0"
    assert step.data == BuilderCode.append(Call.encode("approve(address,uint256)", [@uni_router, 0]))
  end

  test "HTTP GET /api/v1/autolaunch/wallet/:address and POST /api/v1/autolaunch/wallet/revoke/steps work keyless" do
    stub_wallet_rpc(@wallet)

    get_conn =
      conn(:get, "/api/v1/autolaunch/wallet/#{@wallet}?fresh=true")
      |> put_req_header("accept", "application/json")
      |> Endpoint.call(Endpoint.init([]))

    assert get_conn.status == 200
    body = Jason.decode!(get_conn.resp_body)
    assert body["data"]["address"] == @wallet
    assert body["data"]["summary"]["health_status"] == "at_risk"

    post_conn =
      conn(:post, "/api/v1/autolaunch/wallet/revoke/steps", %{
        "token" => @usdc,
        "spender" => @uni_router,
        "signer" => @wallet
      })
      |> put_req_header("content-type", "application/json")
      |> put_req_header("accept", "application/json")
      |> Endpoint.call(Endpoint.init([]))

    assert post_conn.status == 200
    revoke_body = Jason.decode!(post_conn.resp_body)
    assert [step] = revoke_body["data"]["steps"]
    assert step["to"] == @usdc
    assert step["step"] == "revoke"
  end

  test "PortfolioLive renders zero-login Base Wallet X-Ray panel alongside sign-in prompt" do
    socket = %Phoenix.LiveView.Socket{
      endpoint: Endpoint,
      assigns: %{
        __changed__: %{},
        account_control: %{kind: :sign_in},
        access_context: nil,
        session_lease: nil
      }
    }

    {:ok, mounted} = PortfolioLive.mount(%{}, %{}, socket)
    html = render_component(&PortfolioLive.render/1, mounted.assigns)

    assert html =~ "Base Wallet X-Ray"
    assert html =~ ~s(id="wallet-xray-form")
    assert html =~ "Sign in to see your portfolio"
  end

  defp stub_wallet_rpc(wallet, direct_calls \\ %{}) do
    mc = Multicall.address()
    eth_bal = Call.encode("getEthBalance(address)", [wallet])
    erc20_bal = Call.encode("balanceOf(address)", [wallet])
    latest_round = Call.encode("latestRoundData()", [])
    aave_uad = Call.encode("getUserAccountData(address)", [wallet])
    usdc_allow = Call.encode("allowance(address,address)", [wallet, @uni_router])

    respond = fn target, data ->
      case {target, data} do
        {@eth_feed, ^latest_round} ->
          {true, <<1::256, 250_000_000_000::256, 0::256, 1700::256, 1::256>>}

        {@usdc_feed, ^latest_round} ->
          {true, <<1::256, 100_000_000::256, 0::256, 1700::256, 1::256>>}

        {^mc, ^eth_bal} ->
          {true, <<1_000_000_000_000_000_000::256>>}

        {@usdc, ^erc20_bal} ->
          {true, <<500_000_000::256>>}

        {@ausdc, ^erc20_bal} ->
          {true, <<1_000_000_000::256>>}

        {@aave_pool, ^aave_uad} ->
          # $1000 collateral, $400 debt, $400 avail, 8000 liq thr, 7500 ltv, 1.25 HF
          {true,
           <<100_000_000_000::256, 40_000_000_000::256, 40_000_000_000::256, 8000::256, 7500::256,
             1_250_000_000_000_000_000::256>>}

        {@usdc, ^usdc_allow} ->
          {true, <<@max_uint256::256>>}

        _ ->
          {true, <<0::256>>}
      end
    end

    Req.default_options(
      plug: fn conn ->
        result = reply(conn.body_params, respond, direct_calls)
        Req.Test.json(conn, %{jsonrpc: "2.0", id: 1, result: result})
      end
    )
  end

  defp reply(%{"method" => "eth_chainId"}, _, _), do: "0x2105"

  defp reply(%{"method" => "eth_getBlockByNumber", "params" => ["latest", false]}, _, _) do
    %{number: "0x42", timestamp: "0x69340000", hash: @hash}
  end

  defp reply(%{"method" => "eth_call", "params" => [%{"to" => to, "data" => data}, _]}, respond, direct) do
    cond do
      to == Multicall.address() ->
        "0x82ad56cb" <> raw = data
        [reads] = ABI.decode("aggregate3((address,bool,bytes)[])", Base.decode16!(raw, case: :mixed))
        results = for {addr, true, cd} <- reads, do: respond.(hex(addr), hex(cd))
        hex(ABI.TypeEncoder.encode([results], [{:array, {:tuple, [:bool, :bytes]}}]))

      ans = get_in(direct, [String.downcase(to), String.downcase(data)]) ->
        ans

      true ->
        "0x" <> String.duplicate("00", 32)
    end
  end

  defp pad_address("0x" <> hex_addr), do: "0x" <> String.pad_leading(hex_addr, 64, "0")
  defp hex(binary), do: "0x" <> Base.encode16(binary, case: :lower)
end
