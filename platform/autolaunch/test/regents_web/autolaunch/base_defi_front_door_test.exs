defmodule RegentsWeb.Autolaunch.BaseDefiFrontDoorTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest
  import Plug.Conn
  import Plug.Test

  alias Regents.Autolaunch.CoveredCalls.Signer
  alias Regents.Autolaunch.Earn
  alias RegentsWeb.Autolaunch.AgentTools.Account

  alias RegentsWeb.Autolaunch.{
    ApiError,
    CoveredCallsAnswer,
    HomeLive,
    OpenApi,
    Prelaunch,
    ToolManifest,
    TradeAnswer
  }

  alias RegentsWeb.Components.AppSidebar
  alias RegentsWeb.{Endpoint, McpConnectors}
  alias RegentsWeb.Plugs.McpAgent

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)

    unless Process.whereis(Regents.PubSub),
      do: start_supervised!({Phoenix.PubSub, name: Regents.PubSub})

    unless Process.whereis(Regents.RateLimiter),
      do: start_supervised!(Regents.RateLimiter)

    unless Process.whereis(Endpoint),
      do: start_supervised!({Endpoint, server: false})

    :ok
  end

  setup do
    keys = [
      :prelaunch_read_only,
      :earn,
      :autolaunch_base_deployment,
      :autolaunch_base_deployment_id
    ]

    previous = Enum.map(keys, &{&1, Application.fetch_env(:regents, &1)})

    on_exit(fn ->
      for {k, stored} <- previous do
        case stored do
          {:ok, v} -> Application.put_env(:regents, k, v)
          :error -> Application.delete_env(:regents, k)
        end
      end
    end)

    :ok
  end

  defp mcp_conn(rpc) do
    seed = System.unique_integer([:positive])
    ip = {203, 0, rem(div(seed, 250), 250) + 1, rem(seed, 250) + 1}

    conn(:post, "/mcp/autolaunch")
    |> Map.put(:remote_ip, ip)
    |> put_req_header("content-type", "application/json")
    |> Map.put(:body_params, rpc)
  end

  describe "Mixed-auth /mcp/autolaunch connector" do
    test "admits initialize, tools/list, ping, public reads, and stateless prepare tools anonymously as :public" do
      assert McpConnectors.fetch!(:autolaunch).auth_mode == :mixed

      for method <- ~w(initialize notifications/initialized ping tools/list) do
        res = McpAgent.call(mcp_conn(%{"method" => method}), :autolaunch)
        refute res.halted, "Expected /mcp/autolaunch to admit anonymous #{method}"
        assert Ash.PlugHelpers.get_actor(res) == %{role: :public}
      end

      for tool <- ~w(
            earn_products earn_quote prepare_earn
            autolaunch_trade_assets autolaunch_trade_quote autolaunch_trade_spreads
            autolaunch_strategy_plan autolaunch_trade_prepare
            autolaunch_wallet_xray autolaunch_prepare_revoke
            autolaunch_stocks autolaunch_opportunities autolaunch_automations
          ) do
        res =
          McpAgent.call(
            mcp_conn(%{"method" => "tools/call", "params" => %{"name" => tool}}),
            :autolaunch
          )

        refute res.halted, "Expected /mcp/autolaunch to admit anonymous tool #{tool}"
        assert Ash.PlugHelpers.get_actor(res) == %{role: :public}
      end
    end

    test "challenges private draft, account, and auction tools with 401 and no actor" do
      for tool <- ~w(
            autolaunch_revstake_draft autolaunch_revstake_draft_save
            autolaunch_memestock_draft autolaunch_my_positions
            autolaunch_bid_prepare autolaunch_launch_prepare
            earn_positions covered_call_positions prepare_covered_call
            pair_identity unknown_future_tool
          ) do
        res =
          McpAgent.call(
            mcp_conn(%{"method" => "tools/call", "params" => %{"name" => tool}}),
            :autolaunch
          )

        assert res.halted and res.status == 401,
               "Expected /mcp/autolaunch to require auth for #{tool}"

        refute Ash.PlugHelpers.get_actor(res)
      end
    end

    test "public actor requires explicit 0x signer and nil actor still fails closed" do
      addr = "0x1111111111111111111111111111111111111111"

      assert {:ok, ^addr} = Signer.public_or_step_wallet(%{role: :public}, addr)
      assert {:error, :wallet_required} = Signer.public_or_step_wallet(%{role: :public}, nil)
      assert {:error, :wallet_required} = Signer.public_or_step_wallet(%{role: :public}, "bad")
      assert {:error, :authentication_required} = Signer.public_or_step_wallet(nil, addr)

      Application.put_env(:regents, :earn, :on)
      Application.put_env(:regents, :prelaunch_read_only, true)

      Application.put_env(
        :regents,
        :autolaunch_base_deployment,
        Application.app_dir(:regents, "priv/autolaunch/deployment/base.json")
      )

      assert Ash.can?({Account, :trade_prepare}, %{role: :public}, maybe_is: false)
      refute Ash.can?({Account, :trade_prepare}, nil, maybe_is: false)
      refute Ash.can?({Account, :revstake_draft}, %{role: :public}, maybe_is: false)

      assert Ash.can?({Earn.Product, :prepare_answer}, %{role: :public}, maybe_is: false)
      refute Ash.can?({Earn.Product, :prepare_answer}, nil, maybe_is: false)
      refute Ash.can?({Earn.Product, :positions_answer}, %{role: :public}, maybe_is: false)
    end

    test "WebMCP manifest, OpenAPI, Prelaunch plug, and ApiError hints match zero-auth Base DeFi parity" do
      Application.put_env(:regents, :earn, :on)
      Application.put_env(:regents, :prelaunch_read_only, true)

      Application.put_env(
        :regents,
        :autolaunch_base_deployment,
        Application.app_dir(:regents, "priv/autolaunch/deployment/base.json")
      )

      catalog = Map.new(ToolManifest.catalog()["tools"], &{&1["name"], &1})
      openapi = OpenApi.document()

      for {tool, path} <- [
            {"autolaunch_trade_prepare", "/api/v1/autolaunch/trade/steps"},
            {"autolaunch_earn_quote", "/api/v1/autolaunch/earn/quote"},
            {"autolaunch_earn_prepare", "/api/v1/autolaunch/earn/steps"},
            {"autolaunch_earn_rebalance", "/api/v1/autolaunch/earn/rebalance/steps"},
            {"autolaunch_aave_repay", "/api/v1/autolaunch/earn/aave-repay/steps"},
            {"autolaunch_prepare_revoke", "/api/v1/autolaunch/wallet/revoke/steps"}
          ] do
        entry = Map.fetch!(catalog, tool)
        assert entry["authentication"] == "public", "#{tool} should be public for WebMCP"
        assert entry["requires"] == "none"
        assert entry["pairing_required"] == false
        assert entry["http"]["method"] == "POST"
        assert entry["http"]["path"] == path
        assert entry["description"] =~ ".base.eth"
        assert entry["input_schema"]["properties"]["signer"]["description"] =~ ".base.eth"

        op = get_in(openapi, ["paths", path, "post"])
        assert op["operationId"] == tool
        assert op["security"] == []

        segments = String.split(path, "/", trim: true)
        assert Prelaunch.open?("POST", segments), "Prelaunch must admit POST #{path}"
      end

      wrong_signer_body = ApiError.body("wrong_signer", "Not your wallet.")
      assert wrong_signer_body.error.hint =~ "Omit signer"
      assert wrong_signer_body.error.hint =~ "account_wallets"

      wallet_req_body = ApiError.body("wallet_required", "No wallet.")
      assert wallet_req_body.error.hint =~ ".base.eth"

      cc_body = CoveredCallsAnswer.body(:invalid_request)
      assert cc_body.error.hint =~ "covered_call_book"
      assert cc_body.error.hint =~ "expiry"

      {:error, plan_refusal} = TradeAnswer.plan(%{"goal" => "bogus", "amount" => "100"})
      assert plan_refusal.hint =~ "optimize_yield"
      assert plan_refusal.hint =~ "best_stock_execution"

      {:error, invalid_plan} = TradeAnswer.invalid_strategy_plan()
      assert invalid_plan.hint =~ "stock_rotation"
    end
  end

  describe "DeFi-first sidebar and /autolaunch/app command center" do
    test "AppSidebar consolidates Autolaunch to 5 primary rows with flyouts and searchable second-order links" do
      Application.put_env(:regents, :earn, :on)

      Application.put_env(
        :regents,
        :autolaunch_base_deployment,
        Application.app_dir(:regents, "priv/autolaunch/deployment/base.json")
      )

      {"autolaunch", _, _, links} =
        Enum.find(AppSidebar.groups(), &(elem(&1, 0) == "autolaunch"))

      assert links == [
               {"Overview", "/autolaunch/app"},
               {"Trade", "/autolaunch/trade"},
               {"Earn", "/autolaunch/earn"},
               {"Wallet", "/autolaunch/portfolio"},
               {"Docs", "/docs/autolaunch"}
             ]

      flyout_paths =
        AppSidebar.submenu_sections("autolaunch", "/autolaunch/trade")
        |> Enum.flat_map(& &1.links)
        |> Enum.map(&elem(&1, 1))

      assert "/autolaunch/stocks" in flyout_paths
      assert "/autolaunch/auctions" in flyout_paths
      assert "/autolaunch/tokens" in flyout_paths

      {"autolaunch", _, searchable} =
        Enum.find(AppSidebar.searchable_links(), &(elem(&1, 0) == "autolaunch"))

      searchable_paths = Enum.map(searchable, &elem(&1, 1))
      assert "/autolaunch/auctions" in searchable_paths
      assert "/autolaunch/tokens" in searchable_paths
    end

    test "HomeLive leads with the stock picker and keeps the Live launches band" do
      Application.put_env(
        :regents,
        :autolaunch_base_deployment,
        Application.app_dir(:regents, "priv/autolaunch/deployment/base.json")
      )

      html =
        render_component(&HomeLive.render/1, %{
          local_lab: false,
          backed: [],
          coming: [],
          earn_leader: nil,
          spread_leader: nil,
          values: RegentsWeb.Autolaunch.Components.HomeProducts.principles()
        })

      assert html =~ "The AiFi home for all onchain stocks on Base and Robinhood"
      assert html =~ "Trade stocks"
      assert html =~ ~s(href="#home-stock-search")
      assert html =~ ~s(id="home-stock-table")
      assert html =~ "Compare markets"
      refute html =~ "Browse stocks"
      refute html =~ "X-Ray"
      refute html =~ "Wallet scanner"

      assert html =~
               "claude mcp add --transport http autolaunch https://regents.sh/mcp/autolaunch"

      assert html =~ ~s(id="home-launches")
      assert html =~ ~s(href="/autolaunch/auctions")
      assert html =~ ~s(href="/autolaunch/tokens")
      refute html =~ ~s(id="home-filters")
      refute html =~ ~s(id="home-lists")
    end
  end
end
