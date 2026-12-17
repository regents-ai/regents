defmodule Regents.Autolaunch.WalletXrayTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest
  import Plug.Conn
  import Plug.Test

  alias Phoenix.LiveView.AsyncResult
  alias RegentChain.{BuilderCode, Call}
  alias Regents.Autolaunch.Chain.{Abi, Multicall}
  alias Regents.Autolaunch.Trade.Catalog, as: TradeCatalog
  alias Regents.Autolaunch.WalletXray
  alias RegentsWeb.Autolaunch.PortfolioLive
  alias RegentsWeb.Endpoint

  @wallet "0x0000000000000000000000000000000000000042"
  @aero "0x940181a94a35a4569e4529a3cdfb74e38fd98631"
  @uni_quoter "0x3d4e44eb1374240ce5f1b871ab261cd16335b76a"
  @ausdc "0x4e65fe4dba92790696d040ac24aa414708f5c0ab"
  @aave_pool "0xa238dd80c259a72e81d7e4664a9801593f98d1c5"
  @uni_router "0x2626664c2603336e57b271c5c0b26f421741e481"
  @eth_feed "0x71041dddad3595f9ced3dccfbe3d1f4b0a16bb70"
  @usdc_feed "0x7e860098f58bbfc8648a4311b374b1d669a2bc6b"
  @comet_weth "0x46e6b214b524310239732d51387075e0e70970bf"
  @comet_aero "0x784efeb622244d2348d4f2522f8860b96fbece89"
  @basenames_resolver "0xc6d566a56a1aff6508b41f6c90ff131615583bcd"
  @hash "0x" <> String.duplicate("cd", 32)
  @max_uint256 Integer.pow(2, 256) - 1

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)

    unless Process.whereis(Regents.RateLimiter),
      do: start_supervised!(Regents.RateLimiter)

    unless Process.whereis(Endpoint), do: start_supervised!({Endpoint, server: false})
    :ok
  end

  setup do
    Regents.Chain.NameResolver.clear_cache()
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
    assert snap.summary.totals_complete? == true
    assert snap.summary.approvals_status == "ok"
    assert snap.summary.incomplete_reads == []
    assert snap.summary.warning == nil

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
    usdc = usdc_address()

    assert {:error, :authentication_required} =
             WalletXray.prepare_revoke_for_actor(
               %{token: usdc, spender: @uni_router, signer: @wallet},
               nil
             )

    assert {:error, :wallet_required} =
             WalletXray.prepare_revoke_for_actor(
               %{token: usdc, spender: @uni_router},
               %{role: :public}
             )

    assert {:error, :invalid_token} =
             WalletXray.prepare_revoke_for_actor(
               %{token: TradeCatalog.native_address(), spender: @uni_router, signer: @wallet},
               %{role: :public}
             )

    assert {:ok, prep} =
             WalletXray.prepare_revoke_for_actor(
               %{token: usdc, spender: @uni_router, signer: @wallet},
               %{role: :public}
             )

    assert [step] = prep.steps
    assert step.step == "revoke"
    assert step.to == usdc
    assert step.value == "0x0"

    assert step.data ==
             BuilderCode.append(Call.encode("approve(address,uint256)", [@uni_router, 0]))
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

    usdc = usdc_address()

    post_conn =
      conn(:post, "/api/v1/autolaunch/wallet/revoke/steps", %{
        "token" => usdc,
        "spender" => @uni_router,
        "signer" => @wallet
      })
      |> put_req_header("content-type", "application/json")
      |> put_req_header("accept", "application/json")
      |> Endpoint.call(Endpoint.init([]))

    assert post_conn.status == 200
    revoke_body = Jason.decode!(post_conn.resp_body)
    assert [step] = revoke_body["data"]["steps"]
    assert step["to"] == usdc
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

  test "failed Aave and allowance reads inside a successful batch report unknown debt/health/approvals and incomplete totals across UI and agent replies" do
    stub_wallet_rpc(@wallet, %{}, fail_aave?: true, fail_allowances?: true)

    assert {:ok, snap} = WalletXray.scan(@wallet, fresh: true)

    assert snap.summary.spot_usd == "3000.00"
    assert snap.summary.earn_usd == "1000.00"
    assert snap.summary.debt_usd == nil
    assert snap.summary.net_worth_usd == nil
    assert snap.summary.totals_complete? == false
    assert snap.summary.health_status == "unknown"
    assert snap.summary.health_factor == nil
    assert snap.summary.active_approvals == nil
    assert snap.summary.unlimited_approvals == nil
    assert snap.summary.approvals_status == "unknown"
    assert snap.summary.incomplete_reads == ["aave_v3", "approvals"]
    assert snap.summary.warning =~ "debt and health factor are unknown"
    assert snap.summary.warning =~ "active approvals are unknown"
    assert snap.summary.warning =~ "net worth totals are incomplete"

    assert snap.borrow_positions.aave_v3.status == "unknown"
    assert snap.borrow_positions.aave_v3.debt_usd == nil
    assert snap.borrow_positions.aave_v3.collateral_usd == nil
    assert snap.borrow_positions.aave_v3.health_factor == nil
    assert Enum.any?(snap.recommendations, &(&1.kind == "incomplete_scan"))

    # HTTP/REST agent reply reports unknown debt/health/approvals and incomplete totals.
    get_conn =
      conn(:get, "/api/v1/autolaunch/wallet/#{@wallet}?fresh=true")
      |> put_req_header("accept", "application/json")
      |> Endpoint.call(Endpoint.init([]))

    assert get_conn.status == 200
    rest_summary = Jason.decode!(get_conn.resp_body)["data"]["summary"]
    assert rest_summary["health_status"] == "unknown"
    assert rest_summary["debt_usd"] == nil
    assert rest_summary["net_worth_usd"] == nil
    assert rest_summary["totals_complete?"] == false
    assert rest_summary["active_approvals"] == nil
    assert rest_summary["approvals_status"] == "unknown"
    assert rest_summary["incomplete_reads"] == ["aave_v3", "approvals"]
    assert rest_summary["warning"] =~ "debt and health factor are unknown"
    assert rest_summary["warning"] =~ "net worth totals are incomplete"

    # MCP agent tool reply reports the same unknown debt/health and incomplete totals.
    mcp_payload = %{
      "jsonrpc" => "2.0",
      "id" => 1,
      "method" => "tools/call",
      "params" => %{
        "name" => "autolaunch_wallet_xray",
        "arguments" => %{"input" => %{"address" => @wallet, "fresh" => true}}
      }
    }

    mcp_conn =
      conn(:post, "/mcp/autolaunch", Jason.encode!(mcp_payload))
      |> Map.put(:remote_ip, {203, 0, 113, 77})
      |> put_req_header("content-type", "application/json")
      |> put_req_header("accept", "application/json, text/event-stream")
      |> Endpoint.call(Endpoint.init([]))

    assert mcp_conn.status == 200
    mcp_reply = Jason.decode!(mcp_conn.resp_body)
    refute mcp_reply["result"]["isError"]
    [%{"text" => tool_text} | _] = mcp_reply["result"]["content"]
    mcp_data = Jason.decode!(tool_text)
    assert mcp_data["summary"]["health_status"] == "unknown"
    assert mcp_data["summary"]["debt_usd"] == nil
    assert mcp_data["summary"]["net_worth_usd"] == nil
    assert mcp_data["summary"]["totals_complete?"] == false
    assert mcp_data["summary"]["active_approvals"] == nil
    assert mcp_data["summary"]["approvals_status"] == "unknown"
    assert mcp_data["summary"]["warning"] =~ "debt and health factor are unknown"
    assert mcp_data["summary"]["warning"] =~ "net worth totals are incomplete"

    # UI renders unknown debt/health/approvals and incomplete totals (never $4,000 or No debt).
    html = render_xray_ui(snap)
    assert html =~ "debt and health factor are unknown"
    assert html =~ "net worth totals are incomplete"
    assert html =~ "Incomplete"
    assert html =~ "Unknown"
    assert html =~ "Debt &amp; health unknown"
    assert html =~ "Active approvals are unknown"
    refute html =~ "$4,000.00"
    refute html =~ "$4000.00"
    refute html =~ "No debt"
    refute html =~ "No active allowances found"
    refute html =~ "Repay debt"
  end

  test "successful read of zero debt and zero approvals still reports $0 debt, No debt, and 0 approvals" do
    stub_wallet_rpc(@wallet, %{}, zero_aave?: true, zero_allowances?: true)

    assert {:ok, snap} = WalletXray.scan(@wallet, fresh: true)
    assert snap.borrow_positions.aave_v3.status == "no_debt"
    assert snap.borrow_positions.aave_v3.debt_usd == "0.00"
    assert snap.summary.health_status == "no_debt"
    assert snap.summary.debt_usd == "0.00"
    assert snap.summary.net_worth_usd == "4000.00"
    assert snap.summary.totals_complete? == true
    assert snap.summary.active_approvals == 0
    assert snap.summary.unlimited_approvals == 0
    assert snap.summary.approvals_status == "ok"
    assert snap.summary.incomplete_reads == []
    assert snap.summary.warning == nil

    html = render_xray_ui(snap)
    assert html =~ "$4,000.00"
    assert html =~ "No debt"
    assert html =~ "No active allowances found across known Base routers and lending pools."
    refute html =~ "Debt &amp; health unknown"
    refute html =~ "Base scan incomplete"
  end

  test "partial allowance failures keep readable approvals visible while marking approval counts incomplete" do
    stub_wallet_rpc(@wallet, %{}, fail_other_allowances?: true)

    assert {:ok, snap} = WalletXray.scan(@wallet, fresh: true)
    assert snap.summary.approvals_status == "incomplete"
    assert snap.summary.active_approvals == nil
    assert snap.summary.unlimited_approvals == nil
    assert snap.summary.incomplete_reads == ["approvals"]
    assert snap.summary.totals_complete? == true
    assert snap.summary.net_worth_usd == "3600.00"
    assert [%{token_symbol: "USDC", unlimited?: true}] = snap.approvals

    html = render_xray_ui(snap)
    assert html =~ "Incomplete (1+)"
    assert html =~ "active approvals shown below are incomplete"
    refute html =~ "No active allowances found"
  end

  test "missing ETH quote keeps readable ETH balance and Aave health while marking USD totals incomplete" do
    stub_wallet_rpc(@wallet, %{}, fail_eth_feed?: true)

    assert {:ok, snap} = WalletXray.scan(@wallet, fresh: true)

    # Readable balances and Aave health stay intact.
    assert [
             %{symbol: "USDC", balance: "500", usd_value: "500.00"},
             %{symbol: "ETH", balance: "1", usd_value: nil}
           ] = snap.spot_balances

    assert [%{product_id: "aave-usdc", balance: "1000", usd_value: "1000.00"}] =
             snap.earn_positions

    assert snap.borrow_positions.aave_v3.status == "at_risk"
    assert snap.borrow_positions.aave_v3.health_factor == "1.25"
    assert snap.borrow_positions.aave_v3.debt_usd == "400.00"
    assert snap.summary.health_status == "at_risk"
    assert snap.summary.health_factor == "1.25"

    # USD totals affected by the unpriced 1 ETH must fail closed (never $1,100 complete).
    assert snap.summary.spot_usd == nil
    assert snap.summary.idle_cash_usd == nil
    assert snap.summary.earn_usd == "1000.00"
    assert snap.summary.debt_usd == "400.00"
    assert snap.summary.net_worth_usd == nil
    assert snap.summary.totals_complete? == false
    assert snap.summary.incomplete_reads == ["prices"]
    assert snap.summary.warning =~ "missing price quote"
    assert snap.summary.warning =~ "net worth totals are incomplete"

    # HTTP/REST and LiveView UI never display $1,100.00 as complete net worth.
    get_conn =
      conn(:get, "/api/v1/autolaunch/wallet/#{@wallet}?fresh=true")
      |> put_req_header("accept", "application/json")
      |> Endpoint.call(Endpoint.init([]))

    assert get_conn.status == 200
    rest_summary = Jason.decode!(get_conn.resp_body)["data"]["summary"]
    assert rest_summary["net_worth_usd"] == nil
    assert rest_summary["spot_usd"] == nil
    assert rest_summary["idle_cash_usd"] == nil
    assert rest_summary["totals_complete?"] == false
    assert rest_summary["health_factor"] == "1.25"
    assert rest_summary["incomplete_reads"] == ["prices"]

    html = render_xray_ui(snap)
    assert html =~ "Incomplete"
    assert html =~ "1.25"
    assert html =~ "ETH"
    refute html =~ "$1100.00"
    refute html =~ "$3600.00"
  end

  test "nonzero unpriced Compound III borrow keeps readable borrow and Aave health while marking debt and net worth incomplete" do
    stub_wallet_rpc(@wallet, %{}, comet_aero_borrow: 10_000_000_000_000_000_000)

    assert {:ok, snap} = WalletXray.scan(@wallet, fresh: true)

    assert [%{protocol: "Compound III", asset: "AERO", debt: "10", usd_value: nil}] =
             snap.borrow_positions.compound_v3

    assert snap.borrow_positions.aave_v3.status == "at_risk"
    assert snap.borrow_positions.aave_v3.health_factor == "1.25"
    assert snap.summary.health_status == "at_risk"
    assert snap.summary.health_factor == "1.25"
    assert snap.summary.spot_usd == "3000.00"
    assert snap.summary.earn_usd == "1000.00"
    assert snap.summary.debt_usd == nil
    assert snap.summary.net_worth_usd == nil
    assert snap.summary.totals_complete? == false
    assert snap.summary.incomplete_reads == ["prices"]
    assert snap.summary.warning =~ "Compound III borrow USD value is unpriced"

    html = render_xray_ui(snap)
    assert html =~ "Compound III AERO Borrow"
    assert html =~ "Incomplete"
    refute html =~ "Debt unknown"
    refute html =~ "$3600.00"

    # Same invariant when a normally-quoted Compound III WETH borrow loses its ETH feed.
    stub_wallet_rpc(
      @wallet,
      %{},
      zero_eth?: true,
      fail_eth_feed?: true,
      comet_weth_borrow: 1_000_000_000_000_000_000
    )

    assert {:ok, weth_snap} = WalletXray.scan(@wallet, fresh: true)

    assert [%{protocol: "Compound III", asset: "WETH", debt: "1", usd_value: nil}] =
             weth_snap.borrow_positions.compound_v3

    assert weth_snap.summary.spot_usd == "500.00"
    assert weth_snap.summary.earn_usd == "1000.00"
    assert weth_snap.summary.debt_usd == nil
    assert weth_snap.summary.net_worth_usd == nil
    assert weth_snap.summary.totals_complete? == false
    assert weth_snap.summary.incomplete_reads == ["prices"]
    assert weth_snap.summary.health_factor == "1.25"
    assert weth_snap.summary.health_status == "at_risk"
  end

  test "missing ETH quote does not invalidate a wallet with zero ETH/WETH exposure" do
    stub_wallet_rpc(@wallet, %{}, zero_eth?: true, fail_eth_feed?: true)

    assert {:ok, snap} = WalletXray.scan(@wallet, fresh: true)

    assert [%{symbol: "USDC", balance: "500", usd_value: "500.00"}] = snap.spot_balances
    assert snap.summary.spot_usd == "500.00"
    assert snap.summary.idle_cash_usd == "500.00"
    assert snap.summary.earn_usd == "1000.00"
    assert snap.summary.debt_usd == "400.00"
    assert snap.summary.net_worth_usd == "1100.00"
    assert snap.summary.totals_complete? == true
    assert snap.summary.incomplete_reads == []
    assert snap.summary.warning == nil
    assert snap.summary.health_status == "at_risk"
    assert snap.summary.health_factor == "1.25"
  end

  test "prices nonzero non-Chainlink Base tokens via on-chain DEX spot quotes at the pinned block" do
    stub_wallet_rpc(
      @wallet,
      %{},
      aero_balance: 100_000_000_000_000_000_000,
      aero_usdc_quote: 500_000
    )

    assert {:ok, snap} = WalletXray.scan(@wallet, fresh: true)

    assert Enum.any?(
             snap.spot_balances,
             &(&1.symbol == "AERO" and &1.balance == "100" and &1.usd_value == "50.00")
           )

    assert snap.summary.spot_usd == "3050.00"
    assert snap.summary.earn_usd == "1000.00"
    assert snap.summary.debt_usd == "400.00"
    assert snap.summary.net_worth_usd == "3650.00"
    assert snap.summary.totals_complete? == true
    assert snap.summary.incomplete_reads == []
    assert snap.summary.warning == nil
  end

  test "resolves .base.eth Basenames as signer and token symbols in prepare_revoke_for_actor" do
    {:ok, node} = AgentEns.Verify.namehash("jesse.base.eth")
    node_hex = "0x" <> Base.encode16(node, case: :lower)
    addr_call = Call.encode("addr(bytes32)", [node_hex])
    permit2 = "0x000000000022d473030f116ddee9f6b43ac78ba3"
    stub_wallet_rpc(@wallet, %{@basenames_resolver => %{addr_call => pad_address(@wallet)}})

    assert {:ok, prep} =
             WalletXray.prepare_revoke_for_actor(
               %{token: "USDC", spender: permit2, signer: "jesse.base.eth"},
               %{role: :public}
             )

    assert prep.signer == @wallet
    assert prep.token == usdc_address()
    assert prep.spender == permit2
    assert [%{step: "revoke", to: tok}] = prep.steps
    assert tok == usdc_address()
  end

  test "detects unlimited Permit2 USDC approvals and populates Earn APYs & non-full idle yield recs from MarketIntelligence cache" do
    permit2 = "0x000000000022d473030f116ddee9f6b43ac78ba3"
    permit2_allow = Call.encode("allowance(address,address)", [@wallet, permit2])

    unless Process.whereis(:autolaunch_market_intelligence) do
      start_supervised!({Cachex, name: :autolaunch_market_intelligence})
    end

    Regents.Autolaunch.MarketIntelligence.put_snapshot(%{
      observed_at: DateTime.utc_now(:second),
      spreads: [],
      auctions: [],
      covered_calls: [],
      earn_leaders: [
        %{
          id: "aave-usdc",
          protocol: "Aave",
          asset: "USDC",
          apy_percent: "3.20",
          capacity: 10_000_000_000
        },
        %{
          id: "morpho-clearstar-usdc",
          protocol: "Morpho",
          asset: "USDC",
          apy_percent: "6.11",
          capacity: 0
        },
        %{
          id: "morpho-gauntlet-usdc",
          protocol: "Morpho",
          asset: "USDC",
          apy_percent: "3.89",
          capacity: nil
        },
        %{
          id: "morpho-moonwell-weth",
          protocol: "Morpho",
          asset: "WETH",
          apy_percent: "1.66",
          capacity: nil
        }
      ]
    })

    on_exit(fn ->
      if Process.whereis(:autolaunch_market_intelligence) do
        Cachex.del(:autolaunch_market_intelligence, :snapshot)
      end
    end)

    ctx = build_stub_ctx(@wallet, zero_allowances?: true)

    respond = fn target, data ->
      if target == ctx.usdc and data == permit2_allow do
        {true, <<@max_uint256::256>>}
      else
        stub_answer(target, data, ctx)
      end
    end

    Req.default_options(
      plug: fn conn ->
        result = reply(conn.body_params, respond, %{})
        Req.Test.json(conn, %{jsonrpc: "2.0", id: 1, result: result})
      end
    )

    assert {:ok, snap} = WalletXray.scan(@wallet, fresh: true)

    assert [%{token_symbol: "USDC", spender_label: "Permit2", unlimited?: true}] = snap.approvals
    assert [%{product_id: "aave-usdc", apy_percent: 3.2}] = snap.earn_positions

    idle_recs = Enum.filter(snap.recommendations, &(&1.kind == "idle_cash"))
    assert length(idle_recs) == 2
    assert Enum.any?(idle_recs, &(&1.product_id == "morpho-gauntlet-usdc" and &1.tool == "prepare_earn"))
    assert Enum.any?(idle_recs, &(&1.product_id == "morpho-moonwell-weth" and &1.tool == "prepare_earn"))
    refute Enum.any?(idle_recs, &(&1.product_id == "morpho-clearstar-usdc"))

    assert Enum.any?(
             snap.recommendations,
             &(&1.kind == "approval_hygiene" and &1.tool == "autolaunch_prepare_revoke")
           )
  end

  defp render_xray_ui(snap) do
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

    assigns =
      mounted.assigns
      |> Map.put(:xray, AsyncResult.ok(snap))
      |> Map.put(:xray_query, @wallet)

    render_component(&PortfolioLive.render/1, assigns)
  end

  defp stub_wallet_rpc(wallet, direct_calls \\ %{}, opts \\ []) do
    ctx = build_stub_ctx(wallet, opts)
    respond = fn target, data -> stub_answer(target, data, ctx) end

    Req.default_options(
      plug: fn conn ->
        result = reply(conn.body_params, respond, direct_calls)
        Req.Test.json(conn, %{jsonrpc: "2.0", id: 1, result: result})
      end
    )
  end

  defp build_stub_ctx(wallet, opts) do
    usdc_allow = Call.encode("allowance(address,address)", [wallet, @uni_router])

    %{
      mc: Multicall.address(),
      usdc: usdc_address(),
      eth_bal: Call.encode("getEthBalance(address)", [wallet]),
      erc20_bal: Call.encode("balanceOf(address)", [wallet]),
      comet_borrow: Call.encode("borrowBalanceOf(address)", [wallet]),
      latest_round: Call.encode("latestRoundData()", []),
      aave_uad: Call.encode("getUserAccountData(address)", [wallet]),
      usdc_allow: usdc_allow,
      allow_selector: binary_part(usdc_allow, 0, 10),
      aave_mode: aave_stub_mode(opts),
      allowance_mode: allowance_stub_mode(opts),
      fail_eth_feed?: Keyword.get(opts, :fail_eth_feed?, false),
      zero_eth?: Keyword.get(opts, :zero_eth?, false),
      comet_weth_borrow: Keyword.get(opts, :comet_weth_borrow, 0),
      comet_aero_borrow: Keyword.get(opts, :comet_aero_borrow, 0),
      aero_balance: Keyword.get(opts, :aero_balance, 0),
      aero_usdc_quote: Keyword.get(opts, :aero_usdc_quote, 0)
    }
  end

  defp aave_stub_mode(opts) do
    cond do
      Keyword.get(opts, :fail_aave?, false) -> :fail
      Keyword.get(opts, :zero_aave?, false) -> :zero
      true -> :at_risk
    end
  end

  defp allowance_stub_mode(opts) do
    cond do
      Keyword.get(opts, :fail_allowances?, false) -> :fail_all
      Keyword.get(opts, :fail_other_allowances?, false) -> :fail_others
      Keyword.get(opts, :zero_allowances?, false) -> :zero
      true -> :unlimited_usdc
    end
  end

  defp stub_answer(@eth_feed, data, %{latest_round: data, fail_eth_feed?: true}),
    do: {false, <<>>}

  defp stub_answer(@eth_feed, data, %{latest_round: data}),
    do: {true, <<1::256, 250_000_000_000::256, 0::256, 1700::256, 1::256>>}

  defp stub_answer(@usdc_feed, data, %{latest_round: data}),
    do: {true, <<1::256, 100_000_000::256, 0::256, 1700::256, 1::256>>}

  defp stub_answer(mc, data, %{mc: mc, eth_bal: data, zero_eth?: true}),
    do: {true, <<0::256>>}

  defp stub_answer(mc, data, %{mc: mc, eth_bal: data}),
    do: {true, <<1_000_000_000_000_000_000::256>>}

  defp stub_answer(usdc, data, %{usdc: usdc, erc20_bal: data}),
    do: {true, <<500_000_000::256>>}

  defp stub_answer(@ausdc, data, %{erc20_bal: data}),
    do: {true, <<1_000_000_000::256>>}

  defp stub_answer(@aero, data, %{erc20_bal: data, aero_balance: bal}) when bal > 0,
    do: {true, <<bal::256>>}

  defp stub_answer(@uni_quoter, "0xc6a5026a" <> _rest, %{aero_usdc_quote: q}) when q > 0,
    do: {true, <<q::256, 0::256, 0::256, 120_000::256>>}

  defp stub_answer(@comet_weth, data, %{comet_borrow: data, comet_weth_borrow: amt}),
    do: {true, <<amt::256>>}

  defp stub_answer(@comet_aero, data, %{comet_borrow: data, comet_aero_borrow: amt}),
    do: {true, <<amt::256>>}

  defp stub_answer(@aave_pool, data, %{aave_uad: data, aave_mode: mode}),
    do: stub_aave_answer(mode)

  defp stub_answer(target, data, ctx) do
    if String.starts_with?(data, ctx.allow_selector),
      do: stub_allowance_answer(target, data, ctx),
      else: {true, <<0::256>>}
  end

  defp stub_aave_answer(:fail), do: {false, <<>>}

  defp stub_aave_answer(:zero),
    do: {true, <<0::256, 0::256, 0::256, 0::256, 0::256, @max_uint256::256>>}

  defp stub_aave_answer(:at_risk) do
    {true,
     <<100_000_000_000::256, 40_000_000_000::256, 40_000_000_000::256, 8000::256, 7500::256,
       1_250_000_000_000_000_000::256>>}
  end

  defp stub_allowance_answer(_target, _data, %{allowance_mode: :fail_all}), do: {false, <<>>}
  defp stub_allowance_answer(_target, _data, %{allowance_mode: :zero}), do: {true, <<0::256>>}

  defp stub_allowance_answer(usdc, allow, %{usdc: usdc, usdc_allow: allow}),
    do: {true, <<@max_uint256::256>>}

  defp stub_allowance_answer(_target, _data, %{allowance_mode: :fail_others}), do: {false, <<>>}
  defp stub_allowance_answer(_target, _data, _ctx), do: {true, <<0::256>>}

  defp reply(%{"method" => "eth_chainId"}, _, _), do: "0x2105"

  defp reply(%{"method" => "eth_getBlockByNumber", "params" => ["latest", false]}, _, _) do
    %{number: "0x42", timestamp: "0x69340000", hash: @hash}
  end

  defp reply(
         %{"method" => "eth_call", "params" => [%{"to" => to, "data" => data}, _]},
         respond,
         direct
       ) do
    cond do
      to == Multicall.address() ->
        "0x82ad56cb" <> raw = data

        [reads] =
          ABI.decode("aggregate3((address,bool,bytes)[])", Base.decode16!(raw, case: :mixed))

        results = for {addr, true, cd} <- reads, do: respond.(hex(addr), hex(cd))
        hex(ABI.TypeEncoder.encode([results], [{:array, {:tuple, [:bool, :bytes]}}]))

      ans = get_in(direct, [String.downcase(to), String.downcase(data)]) ->
        ans

      true ->
        "0x" <> String.duplicate("00", 32)
    end
  end

  defp usdc_address, do: String.downcase(Abi.usdc_address())
  defp pad_address("0x" <> hex_addr), do: "0x" <> String.pad_leading(hex_addr, 64, "0")
  defp hex(binary), do: "0x" <> Base.encode16(binary, case: :lower)
end
