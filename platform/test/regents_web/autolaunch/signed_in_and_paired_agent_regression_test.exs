defmodule RegentsWeb.Autolaunch.SignedInAndPairedAgentRegressionTest do
  use ExUnit.Case, async: false

  alias Phoenix.LiveView.Socket
  alias Regents.A2A.Executor
  alias Regents.Account.Actors.Agent
  alias Regents.Autolaunch.{CoveredCalls, Earn}
  alias RegentsWeb.Autolaunch.AgentTools.{Account, Market}
  alias RegentsWeb.Autolaunch.{EarnAnswer, EarnComponent, TradeLive}
  alias RegentsWeb.Components.AppSidebar
  alias RegentsWeb.McpInputCheck
  alias RegentsWeb.Patchbay.OffersLive.{Buy, Claim}
  alias RegentsWeb.ProductCapabilitiesController

  setup do
    keys = [
      :prelaunch_read_only,
      :autolaunch_base_deployment,
      :autolaunch_robinhood_deployment,
      :earn,
      :covered_calls,
      :exposure,
      :agent_bids,
      :agent_robinhood_bids,
      :agent_launches,
      :agent_finish,
      :agent_staking
    ]

    previous = Enum.map(keys, &{&1, Application.fetch_env(:regents, &1)})

    on_exit(fn ->
      for {key, stored} <- previous do
        case stored do
          {:ok, value} -> Application.put_env(:regents, key, value)
          :error -> Application.delete_env(:regents, key)
        end
      end
    end)

    :ok
  end

  test "EarnComponent stays open during prelaunch_read_only and supports direct connected wallets" do
    Application.put_env(:regents, :prelaunch_read_only, true)
    wallet = "0x1111111111111111111111111111111111111111"
    product = hd(Earn.Catalog.products())

    socket = %Socket{
      assigns: %{__changed__: %{}, myself: %Phoenix.LiveComponent.CID{cid: 1}},
      private: %{lifecycle: %Phoenix.LiveView.Lifecycle{}, live_temp: %{}}
    }

    {:ok, socket} = EarnComponent.mount(socket)

    {:ok, socket} =
      EarnComponent.update(
        %{
          id: "earn-test-panel",
          product: product,
          decimals: product.decimals,
          kind: :deposit,
          reads: 1,
          session_lease: nil,
          current_human_id: nil
        },
        socket
      )

    socket = Phoenix.Component.assign(socket, linked: nil, active: wallet)

    html =
      socket.assigns
      |> EarnComponent.render()
      |> Phoenix.HTML.Safe.to_iodata()
      |> IO.iodata_to_binary()

    refute html =~ "Deposit opens soon"
    assert html =~ ~s(id="earn-test-panel-review")
  end

  test "TradeLive preview_strategy trims whitespace-only optional fields and ignores _csrf_token" do
    socket =
      Phoenix.Component.assign(%Socket{},
        strategy_inputs: %{},
        plan: nil
      )

    params = %{
      "_csrf_token" => "csrf-123",
      "goal" => "best_stock_execution",
      "amount" => "100",
      "symbol" => "NVDA",
      "execution_quotes" => "   \n  ",
      "slippage_bps" => "50"
    }

    assert {:noreply, updated} = TradeLive.handle_event("preview_strategy", params, socket)
    assert {:ok, %{goal: "best_stock_execution"}} = updated.assigns.plan
  end

  test "AppSidebar omits Trade when disabled and omits Create flyouts during prelaunch" do
    Application.put_env(:regents, :prelaunch_read_only, true)
    Application.delete_env(:regents, :autolaunch_base_deployment)
    Application.delete_env(:regents, :autolaunch_robinhood_deployment)

    {"autolaunch", _, _, links_closed} =
      Enum.find(AppSidebar.groups(), &(elem(&1, 0) == "autolaunch"))

    {"autolaunch", _, searchable_closed} =
      Enum.find(AppSidebar.searchable_links(), &(elem(&1, 0) == "autolaunch"))

    paths_closed = Enum.map(links_closed, &elem(&1, 1))
    searchable_paths_closed = Enum.map(searchable_closed, &elem(&1, 1))
    refute "/autolaunch/trade" in paths_closed
    assert "/autolaunch/stocks" in paths_closed
    refute "/autolaunch/create" in searchable_paths_closed
    refute "/autolaunch/agent-business" in searchable_paths_closed

    Application.put_env(:regents, :prelaunch_read_only, false)

    Application.put_env(
      :regents,
      :autolaunch_base_deployment,
      Path.expand("../../../priv/autolaunch/deployment/base.json", __DIR__)
    )

    {"autolaunch", _, _, links_open} =
      Enum.find(AppSidebar.groups(), &(elem(&1, 0) == "autolaunch"))

    {"autolaunch", _, searchable_open} =
      Enum.find(AppSidebar.searchable_links(), &(elem(&1, 0) == "autolaunch"))

    paths_open = Enum.map(links_open, &elem(&1, 1))
    searchable_paths_open = Enum.map(searchable_open, &elem(&1, 1))
    assert "/autolaunch/trade" in paths_open
    assert "/autolaunch/create" in searchable_paths_open
    assert "/autolaunch/agent-business" in searchable_paths_open
  end

  test "Patchbay OffersLive.Buy and Claim accept address param from OnchainSteps hook" do
    wallet = "0x1111111111111111111111111111111111111111"
    other = "0x9999999999999999999999999999999999999999"

    claim_socket =
      Phoenix.Component.assign(%Socket{},
        id: "claim-1",
        wallet: wallet,
        presses: RegentChain.Presses.new(),
        review: nil,
        press_note: nil,
        claimable: nil
      )

    # Mismatched address should hit the wallet check (setting press_note) instead of silently falling through
    assert {:reply, %{}, after_mismatch} =
             Claim.handle_event(
               "prepare_and_send",
               %{"step" => "claim", "address" => other},
               claim_socket
             )

    assert {:address, wallet} in after_mismatch.assigns.press_note

    buy_socket =
      Phoenix.Component.assign(%Socket{},
        id: "buy-1",
        campaigns: [],
        campaign: nil,
        amount: "",
        presses: RegentChain.Presses.new(),
        review: nil,
        press_note: nil
      )

    assert {:reply, %{}, updated_buy} =
             Buy.handle_event(
               "prepare_and_send",
               %{
                 "step" => "buy",
                 "form" => %{"campaign" => "", "amount" => "1"},
                 "address" => wallet
               },
               buy_socket
             )

    assert updated_buy.assigns.amount == "1"
    assert updated_buy.assigns.press_note == ["Choose a campaign, then press again."]
  end

  test "McpInputCheck returns invalid_request (never identity_request_refused) for Trade & Wallet X-Ray MCP tools" do
    for {resource, action_name, bad_input} <- [
          {Market, :trade_assets, %{"chain" => "polygon"}},
          {Market, :trade_quote, %{"chain" => "base", "sell" => "USDC", "buy" => "WETH", "amount" => 100}},
          {Market, :wallet_xray, %{"address" => 123}},
          {Account, :trade_prepare, %{"chain" => "base", "sell" => "USDC", "buy" => "WETH", "amount" => 100}},
          {Account, :prepare_revoke, %{"token" => 123, "spender" => "0x1"}}
        ] do
      action = Ash.Resource.Info.action(resource, action_name)
      tool = %AshAi.Tool{domain: RegentsWeb.Autolaunch.AgentTools, resource: resource, action: action}
      assert {:error, json_text} = McpInputCheck.check(tool, %{"input" => bad_input}, %{})
      decoded = Jason.decode!(json_text)
      assert decoded["error"]["code"] == "invalid_request"
      refute decoded["error"]["code"] == "identity_request_refused"
    end

    # Unwrapped flat args return invalid_request with a self-correcting {"input": ...} hint (never identity_request_refused).
    xray_action = Ash.Resource.Info.action(Market, :wallet_xray)
    xray_tool = %AshAi.Tool{domain: RegentsWeb.Autolaunch.AgentTools, resource: Market, action: xray_action}
    assert {:error, flat_json} = McpInputCheck.check(xray_tool, %{"address" => "jesse.base.eth"}, %{})
    flat_err = Jason.decode!(flat_json)["error"]
    assert flat_err["code"] == "invalid_request"
    assert flat_err["hint"] =~ ~s({"input":)
  end

  test "Earn HTTP and MCP inputs accept both integer and 18-decimal WETH base-10 string amounts" do
    weth_wei = "1000000000000000000"

    assert {:ok, "aave-weth", "deposit", %{"amount" => ^weth_wei}} =
             EarnAnswer.input(%{"product" => "aave-weth", "kind" => "deposit", "amount" => weth_wei})

    assert {:ok, "aave-usdc", "deposit", %{"amount" => 1_000_000}} =
             EarnAnswer.input(%{"product" => "aave-usdc", "kind" => "deposit", "amount" => 1_000_000})

    for bad <- ["0", "-1", "1.5", "01", "abc", "", true] do
      assert :error ==
               EarnAnswer.input(%{"product" => "aave-weth", "kind" => "deposit", "amount" => bad})
    end

    assert {:ok, %{amount: 1_000_000_000_000_000_000}} =
             Earn.Product.normalize_amount(%{amount: weth_wei})

    assert {:ok, %{amount: 1_000_000}} = Earn.Product.normalize_amount(%{amount: 1_000_000})

    quote_action = Ash.Resource.Info.action(Earn.Product, :quote_answer)
    tool = %AshAi.Tool{domain: Regents.Autolaunch.Earn, resource: Earn.Product, action: quote_action}

    assert {:ok, _} =
             McpInputCheck.check(
               tool,
               %{"input" => %{"product" => "aave-weth", "kind" => "deposit", "amount" => weth_wei}},
               %{}
             )

    assert {:ok, _} =
             McpInputCheck.check(
               tool,
               %{"input" => %{"product" => "aave-usdc", "kind" => "deposit", "amount" => 1_000_000}},
               %{}
             )
  end

  test "Earn.Product and CoveredCalls.Market policies reject unpaired %Agent{} actors" do
    Application.put_env(:regents, :prelaunch_read_only, false)
    Application.put_env(:regents, :earn, :on)
    Application.put_env(:regents, :covered_calls, :on)

    for pairing <- [:none, :person_not_here] do
      unpaired = %Agent{
        wallet_address: "0x2222222222222222222222222222222222222222",
        chain_id: 8453,
        verification_method: :eoa_recovery,
        audience: "regents",
        pairing: pairing
      }

      for action <- [:positions_answer, :quote_answer, :prepare_answer] do
        refute Ash.can?({Earn.Product, action}, unpaired, maybe_is: false)
      end

      for action <- [:positions_answer, :prepare_answer] do
        refute Ash.can?({CoveredCalls.Market, action}, unpaired, maybe_is: false)
      end
    end
  end

  test "AgentTools.Market hides disabled trade and exposure tools via Ash policies" do
    Application.delete_env(:regents, :autolaunch_base_deployment)
    Application.delete_env(:regents, :autolaunch_robinhood_deployment)
    Application.put_env(:regents, :exposure, :off)

    refute Ash.can?({Market, :trade_assets}, nil, maybe_is: false)
    refute Ash.can?({Market, :trade_quote}, nil, maybe_is: false)
    refute Ash.can?({Market, :after_hour_stocks_list}, nil, maybe_is: false)
    refute Ash.can?({Market, :after_hour_stocks_series}, nil, maybe_is: false)

    Application.put_env(
      :regents,
      :autolaunch_base_deployment,
      Path.expand("../../../priv/autolaunch/deployment/base.json", __DIR__)
    )

    assert Ash.can?({Market, :trade_assets}, nil, maybe_is: false)
    assert Ash.can?({Market, :trade_quote}, nil, maybe_is: false)
  end

  test "A2A Executor does not prelaunch-block Base trade_prepare during prelaunch_read_only" do
    Application.put_env(:regents, :prelaunch_read_only, true)

    caller = %{
      actor: %Agent{
        wallet_address: "0x2222222222222222222222222222222222222222",
        chain_id: 8453,
        verification_method: :eoa_recovery,
        audience: "regents",
        pairing: %Regents.Account.Actors.Human{human_account_id: 1}
      },
      authenticated?: true,
      owner_key: "agent:test"
    }

    msg = %{
      "parts" => [
        %{
          "data" => %{
            "operation" => "trade_prepare",
            "chain" => "base",
            "sell" => "USDC",
            "buy" => "WETH",
            "amount" => "10"
          }
        }
      ]
    }

    result = Executor.run("autolaunch-prepare", msg, caller)
    refute result == {:error, "Autolaunch opens soon."}
  end

  test "ProductCapabilitiesController publishes prelaunch_read_only for autolaunch" do
    for flag <- [true, false] do
      Application.put_env(:regents, :prelaunch_read_only, flag)

      conn =
        Plug.Test.conn(:get, "/api/v1/autolaunch/capabilities")
        |> Plug.Conn.put_private(:product, "autolaunch")
        |> ProductCapabilitiesController.show(%{})

      assert conn.status == 200
      assert Jason.decode!(conn.resp_body)["prelaunch_read_only"] == flag
    end
  end
end
