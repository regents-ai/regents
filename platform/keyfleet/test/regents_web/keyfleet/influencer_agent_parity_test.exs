defmodule RegentsWeb.Keyfleet.InfluencerAgentParityTest do
  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias Regents.Account.Actors.{Agent, Human}
  alias Regents.Keyfleet.{Capabilities, Fleets, Influencer, InfluencerCurve, SkillPacks}
  alias RegentsWeb.{Endpoint, McpConnectors, Router}
  alias RegentsWeb.Keyfleet.AgentTools
  alias RegentsWeb.Keyfleet.AgentTools.Influencer.Answer, as: InfluencerAnswer
  alias RegentsWeb.Keyfleet.AgentTools.Trading.Answer, as: TradingAnswer
  alias RegentsWeb.Keyfleet.Plugs.AgentRequest

  @fleet_addr "0x1111111111111111111111111111111111111111"
  @spoof_addr "0x2222222222222222222222222222222222222222"
  @creator_addr "0x3333333333333333333333333333333333333333"
  @subscriber_addr "0x4444444444444444444444444444444444444444"
  @outsider_addr "0x5555555555555555555555555555555555555555"
  @agent_addr "0x6666666666666666666666666666666666666666"

  # Verified byte-for-byte with Foundry `cast calldata`:
  # cast calldata "createInfluencerFleet((uint256,uint256,(string,string,string),string))" \
  #   '(1000000,10000,("Alpha","Desk",""),"")'
  @expected_deploy_calldata "0x2d98193c" <>
                              "0000000000000000000000000000000000000000000000000000000000000020" <>
                              "00000000000000000000000000000000000000000000000000000000000f4240" <>
                              "0000000000000000000000000000000000000000000000000000000000002710" <>
                              "0000000000000000000000000000000000000000000000000000000000000080" <>
                              "0000000000000000000000000000000000000000000000000000000000000180" <>
                              "0000000000000000000000000000000000000000000000000000000000000060" <>
                              "00000000000000000000000000000000000000000000000000000000000000a0" <>
                              "00000000000000000000000000000000000000000000000000000000000000e0" <>
                              "0000000000000000000000000000000000000000000000000000000000000005" <>
                              "416c706861000000000000000000000000000000000000000000000000000000" <>
                              "0000000000000000000000000000000000000000000000000000000000000004" <>
                              "4465736b00000000000000000000000000000000000000000000000000000000" <>
                              "0000000000000000000000000000000000000000000000000000000000000000" <>
                              "0000000000000000000000000000000000000000000000000000000000000000"

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)
    started_repo? = ensure_test_repo!()
    started_pubsub? = ensure_pubsub!()
    started_limiter? = ensure_rate_limiter!()
    started_endpoint? = ensure_endpoint!()

    on_exit(fn ->
      if started_endpoint?, do: stop_name(Endpoint)
      if started_limiter?, do: stop_name(Regents.RateLimiter)
      if started_pubsub?, do: stop_name(Regents.PubSub)
      if started_repo?, do: stop_genserver(Regents.Repo)
    end)

    :ok
  end

  setup do
    Influencer.clear_cache()
    prev_verifier = Application.get_env(:regents, :influencer_verifier)
    prev_state_reader = Application.get_env(:regents, :influencer_state_reader)

    on_exit(fn ->
      Influencer.clear_cache()
      restore_env(:influencer_verifier, prev_verifier)
      restore_env(:influencer_state_reader, prev_state_reader)
    end)

    :ok
  end

  defp restore_env(key, nil), do: Application.delete_env(:regents, key)
  defp restore_env(key, val), do: Application.put_env(:regents, key, val)

  defp stop_name(name) do
    if pid = Process.whereis(name) do
      try do
        Supervisor.stop(pid)
      catch
        :exit, _ -> :ok
      end
    end
  end

  defp stop_genserver(name) do
    if pid = Process.whereis(name) do
      try do
        GenServer.stop(pid)
      catch
        :exit, _ -> :ok
      end
    end
  end

  defp ensure_pubsub! do
    if Process.whereis(Regents.PubSub) do
      false
    else
      {:ok, _} =
        Supervisor.start_link([{Phoenix.PubSub, name: Regents.PubSub}], strategy: :one_for_one)

      true
    end
  end

  defp ensure_rate_limiter! do
    if Process.whereis(Regents.RateLimiter) do
      false
    else
      {:ok, _} = Supervisor.start_link([Regents.RateLimiter], strategy: :one_for_one)
      true
    end
  end

  defp ensure_endpoint! do
    if Process.whereis(Endpoint) do
      false
    else
      {:ok, _} = Supervisor.start_link([{Endpoint, server: false}], strategy: :one_for_one)
      true
    end
  end

  defp ensure_test_repo! do
    if Process.whereis(Regents.Repo) do
      migrate_keyfleet!()
      false
    else
      db_name = Elixir.System.get_env("REGENTS_INFLUENCER_TEST_DB", "regents_p5_parity_test")
      user = Elixir.System.get_env("USER") || "postgres"

      repo_opts = [
        username: user,
        password: nil,
        hostname: "127.0.0.1",
        port: 5432,
        database: db_name,
        pool_size: 5
      ]

      case Ecto.Adapters.Postgres.storage_up(repo_opts) do
        :ok -> :ok
        {:error, :already_up} -> :ok
        {:error, reason} -> raise "failed to ensure test DB #{db_name}: #{inspect(reason)}"
      end

      Application.put_env(:regents, Regents.Repo, repo_opts)
      {:ok, _pid} = Regents.Repo.start_link(repo_opts)
      migrate_keyfleet!()
      true
    end
  end

  defp migrate_keyfleet! do
    Regents.Release.prepare_database!(Regents.Repo)
    Fleets.bootstrap_catalog!()
    :ok
  end

  defp in_rollback(fun) do
    assert {:error, :checked} =
             Regents.Repo.transaction(fn ->
               fun.()
               Regents.Repo.rollback(:checked)
             end)
  end

  defp cleanup_personal_fleets(owner_account_id) do
    Regents.Repo.query!(
      "DELETE FROM keyfleet_app.rooms WHERE fleet_id IN (SELECT id FROM keyfleet_app.fleets WHERE kind = 'personal' AND owner_human_account_id = $1)",
      [owner_account_id]
    )

    Regents.Repo.query!(
      "DELETE FROM keyfleet_app.projects WHERE fleet_id IN (SELECT id FROM keyfleet_app.fleets WHERE kind = 'personal' AND owner_human_account_id = $1)",
      [owner_account_id]
    )

    Regents.Repo.query!(
      "DELETE FROM keyfleet_app.fleets WHERE kind = 'personal' AND owner_human_account_id = $1",
      [owner_account_id]
    )

    :ok
  end

  defp stub_verifier(overrides \\ %{}) do
    fn
      @fleet_addr ->
        {:ok,
         Map.merge(
           %{
             influencer_address: @fleet_addr,
             influencer_factory_address: Influencer.base_influencer_factory(),
             influencer_id: 77,
             creator_address: @creator_addr,
             base_price: 1_000_000,
             quad_slope: 10_000,
             paid_supply: 5,
             name: "Alpha Desk",
             description: "Sovereign Base research swarm",
             image_link: "",
             personal_fleet_slug: ""
           },
           overrides
         )}

      _other ->
        {:error, :not_factory_fleet}
    end
  end

  defp stub_state_reader(paid_supply) do
    fn _fleet, wallet ->
      keys =
        case wallet do
          @creator_addr -> 1
          @subscriber_addr -> 2
          _ -> 0
        end

      {:ok,
       %{
         live?: true,
         paid_supply: paid_supply,
         total_keys: 1 + paid_supply,
         spot_price: InfluencerCurve.price_at(paid_supply, 1_000_000, 10_000),
         curve_reserve: InfluencerCurve.reserve_at(paid_supply, 1_000_000, 10_000),
         stakers_fee_owed: 42_500,
         keys_held: keys,
         paid_keys_held: if(wallet == @subscriber_addr, do: 2, else: 0),
         pending_rewards: if(wallet == @subscriber_addr, do: 150_000, else: 0)
       }}
    end
  end

  defp get_json(path) do
    %{conn(:get, path) | remote_ip: unique_ip()}
    |> put_req_header("accept", "application/json")
    |> Endpoint.call(Endpoint.init([]))
  end

  defp post_json(path, body) do
    %{conn(:post, path, Jason.encode!(body)) | remote_ip: unique_ip()}
    |> put_req_header("accept", "application/json")
    |> put_req_header("content-type", "application/json")
    |> Endpoint.call(Endpoint.init([]))
  end

  defp mcp_call(connector, name, arguments) do
    version = "2026-07-28"
    wrapped = if map_size(arguments) == 0, do: %{}, else: %{input: arguments}

    rpc = %{
      jsonrpc: "2.0",
      id: 1,
      method: "tools/call",
      params: %{
        name: name,
        arguments: wrapped,
        _meta: %{
          "io.modelcontextprotocol/protocolVersion" => version,
          "io.modelcontextprotocol/clientCapabilities" => %{}
        }
      }
    }

    %{conn(:post, connector, Jason.encode!(rpc)) | remote_ip: unique_ip()}
    |> put_req_header("content-type", "application/json")
    |> put_req_header("mcp-protocol-version", version)
    |> put_req_header("mcp-method", "tools/call")
    |> put_req_header("mcp-name", name)
    |> Endpoint.call(Endpoint.init([]))
  end

  defp unique_ip do
    n = System.unique_integer([:positive])
    {10, 250, rem(div(n, 250), 250) + 1, rem(n, 250) + 1}
  end

  describe "pure ABI calldata helpers on Regents.Keyfleet.Influencer" do
    test "encode_deploy_steps matches cast calldata bit-for-bit and honors include_factory_deploy" do
      params = %{
        name: "Alpha",
        description: "Desk",
        image_link: "",
        personal_fleet_slug: "my-lab",
        base_price: 1_000_000,
        quad_slope: 10_000
      }

      assert {:ok, [factory_step, create_step]} = Influencer.encode_deploy_steps(params)
      assert factory_step.to == "0x4e59b44847b379578588920cA78FbF26c0B4956C"
      assert factory_step.data == Influencer.create2_calldata()
      assert factory_step.value == "0"
      assert create_step.to == "0x63F298495a3eBdD5A1DEC757cD16dd6E50640505"
      assert create_step.data == @expected_deploy_calldata
      assert create_step.value == "0"

      assert {:ok, [only_create]} =
               Influencer.encode_deploy_steps(params, include_factory_deploy: false)

      assert only_create.data == @expected_deploy_calldata
    end

    test "encode_buy_steps, encode_sell_step, encode_claim_step, and encode_flush_step emit exact selectors" do
      deadline = 1_800_000_000

      assert {:ok, [approve_step, buy_step]} =
               Influencer.encode_buy_steps(@fleet_addr, 2, 2_500_000, @subscriber_addr, deadline)

      assert approve_step.to == "0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913"
      assert String.starts_with?(approve_step.data, "0x095ea7b3")
      assert byte_size(approve_step.data) == 2 + 8 + 128
      assert approve_step.value == "0"

      assert buy_step.to == @fleet_addr
      assert String.starts_with?(buy_step.data, "0xe7c0a53b")
      assert byte_size(buy_step.data) == 2 + 8 + 256
      assert buy_step.value == "0"

      assert {:ok, sell_step} =
               Influencer.encode_sell_step(@fleet_addr, 2, 1_900_000, @subscriber_addr, deadline)

      assert sell_step.to == @fleet_addr
      assert String.starts_with?(sell_step.data, "0xdfc22077")
      assert byte_size(sell_step.data) == 2 + 8 + 256
      assert sell_step.value == "0"

      assert {:ok, sell_step_4} =
               Influencer.encode_sell_step(@fleet_addr, 1, 900_000, @subscriber_addr)

      assert String.starts_with?(sell_step_4.data, "0xdfc22077")

      assert {:ok, claim_step} = Influencer.encode_claim_step(@fleet_addr, @subscriber_addr)
      assert claim_step.to == @fleet_addr
      assert claim_step.data == "0xef5cfb8c" <> String.duplicate("0", 24) <> String.trim_leading(@subscriber_addr, "0x")
      assert claim_step.value == "0"

      assert {:ok, flush_step} = Influencer.encode_flush_step(@fleet_addr)
      assert flush_step.to == @fleet_addr
      assert flush_step.data == "0x6811406e"
      assert flush_step.value == "0"
    end

    test "rejects invalid addresses, empty names, and out-of-bounds curve parameters" do
      assert {:error, :invalid_name} = Influencer.encode_deploy_steps(%{name: "   "})

      assert {:error, :curve_out_of_bounds} =
               Influencer.encode_deploy_steps(%{name: "Bad", base_price: 50, quad_slope: 10_000})

      assert {:error, :invalid_address} = Influencer.encode_flush_step("not-an-address")

      assert {:error, :invalid_recipient} =
               Influencer.encode_claim_step(
                 @fleet_addr,
                 "0x0000000000000000000000000000000000000000"
               )
    end
  end

  describe "HTTP + Hosted MCP + WebMCP parity for all 5 Leader Fleet operations" do
    test "all 5 Leader tools + personal_fleets_create are registered across Capabilities, AshAi, McpConnectors, and Router" do
      manifest_by_name = Map.new(Capabilities.tools(), &{&1["name"], &1})
      hosted = MapSet.new(AshAi.Info.tools(AgentTools), &Atom.to_string(&1.name))
      keyfleet_allowed = MapSet.new(McpConnectors.allowed_tools(:keyfleet), &Atom.to_string/1)

      for name <- ~w(
            leader_fleets_list
            leader_fleet_show
            leader_quote
            leader_register
            leader_prepare_tx
            personal_fleets_create
          ) do
        tool = Map.fetch!(manifest_by_name, name)
        mcp_name = "keyfleet_#{name}"
        assert mcp_name in hosted
        assert mcp_name in keyfleet_allowed
        assert tool["interfaces"]["mcp"] == mcp_name

        [method, route_path] = String.split(tool["route"], " ", parts: 2)
        concrete_path = Regex.replace(~r/\{[^}]+\}/, route_path, "sample-slug")
        assert %{plug: _} = Phoenix.Router.route_info(Router, method, concrete_path, "regents.sh")
      end

      for public_mcp <- ~w(
            keyfleet_leader_fleets_list
            keyfleet_leader_fleet_show
            keyfleet_leader_quote
            keyfleet_leader_prepare_tx
          ) do
        refute McpConnectors.auth_required_tool?(:keyfleet, public_mcp)
      end

      assert McpConnectors.auth_required_tool?(:keyfleet, "keyfleet_leader_register")
      assert McpConnectors.auth_required_tool?(:keyfleet, "keyfleet_personal_fleets_create")
    end

    test "full HTTP + /mcp/keyfleet lifecycle: list, show, quote, register (anti-spoofing & anti-squatting), and prepare-tx" do
      Application.put_env(:regents, :influencer_verifier, stub_verifier())
      Application.put_env(:regents, :influencer_state_reader, stub_state_reader(5))

      in_rollback(fn ->
        # 1. Spoofed address is rejected cleanly on register
        spoof_resp = post_json("/api/v1/keyfleet/leader/register", %{fleet_address: @spoof_addr})
        assert spoof_resp.status == 422
        assert %{"error" => "not_factory_fleet"} = Jason.decode!(spoof_resp.resp_body)

        # 2. Anonymous HTTP register cannot squat a custom slug (and never stores forks)
        anon_resp =
          post_json("/api/v1/keyfleet/leader/register", %{
            fleet_address: @fleet_addr,
            slug: "official-regent",
            forked_from_fleet_id: "stolen-lab"
          })

        assert anon_resp.status == 201
        %{"fleet" => anon_fleet} = Jason.decode!(anon_resp.resp_body)
        assert anon_fleet["slug"] == "alpha-desk-77"
        refute Map.has_key?(anon_fleet, "forked_from_fleet_id")
        assert anon_fleet["curve_path"] == "/keyfleet/leader/alpha-desk-77/curve"
        assert anon_fleet["influencer_address"] == @fleet_addr

        slug = anon_fleet["slug"]

        # 3. GET /api/v1/keyfleet/leader (and legacy /influencer alias) return pinned Base factory + registered fleet
        list_resp = get_json("/api/v1/keyfleet/leader")
        assert list_resp.status == 200
        assert get_json("/api/v1/keyfleet/influencer").status == 200
        list_body = Jason.decode!(list_resp.resp_body)
        assert list_body["chain_id"] == 8453
        assert list_body["factory"]["factory_address"] == "0x63F298495a3eBdD5A1DEC757cD16dd6E50640505"
        assert list_body["factory"]["usdc_address"] == "0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913"
        assert list_body["factory"]["regent_staking_address"] == "0xb027Dc261636E30Cbc0fE25b2F8e1ed273354AB5"
        assert list_body["factory"]["default_base_price"] == 1_000_000
        assert list_body["factory"]["default_quad_slope"] == 10_000
        assert Enum.any?(list_body["fleets"], &(&1["slug"] == slug))

        # 4. GET /api/v1/keyfleet/leader/:slug returns live state, caller_keys, and #1/#10/#50/#100 checkpoints
        show_resp = get_json("/api/v1/keyfleet/leader/#{slug}?wallet=#{@subscriber_addr}")
        assert show_resp.status == 200
        show_body = Jason.decode!(show_resp.resp_body)
        assert show_body["live_state"]["paid_supply"] == 5
        assert show_body["live_state"]["total_keys"] == 6
        assert show_body["live_state"]["spot_price"] == InfluencerCurve.price_at(5, 1_000_000, 10_000)
        assert show_body["live_state"]["curve_reserve"] == InfluencerCurve.reserve_at(5, 1_000_000, 10_000)
        assert show_body["live_state"]["stakers_fee_owed"] == 42_500
        assert show_body["live_state"]["caller_keys"] == 2
        assert show_body["live_state"]["caller_pending_rewards"] == 150_000
        assert Enum.map(show_body["checkpoints"], & &1["key_number"]) == [1, 10, 50, 100]

        assert get_json("/api/v1/keyfleet/leader/does-not-exist").status == 404

        # 5. GET /api/v1/keyfleet/leader/:slug/quote (buy & sell)
        buy_q_resp = get_json("/api/v1/keyfleet/leader/#{slug}/quote?side=buy&amount=3")
        assert buy_q_resp.status == 200
        buy_q = Jason.decode!(buy_q_resp.resp_body)
        {:ok, expected_buy} = InfluencerCurve.quote_buy(5, 3, 1_000_000, 10_000)
        assert buy_q["side"] == "buy"
        assert buy_q["principal"] == expected_buy.principal
        assert buy_q["creator_fee"] == expected_buy.creator_fee
        assert buy_q["holders_fee"] == expected_buy.holders_fee
        assert buy_q["stakers_fee"] == expected_buy.stakers_fee
        assert buy_q["total_cost"] == expected_buy.total_cost
        assert buy_q["new_spot_price"] == expected_buy.new_spot_price
        assert buy_q["total_cost_formatted"] == InfluencerCurve.format_usdc(expected_buy.total_cost)

        sell_q_resp = get_json("/api/v1/keyfleet/leader/#{slug}/quote?side=sell&amount=2")
        assert sell_q_resp.status == 200
        sell_q = Jason.decode!(sell_q_resp.resp_body)
        {:ok, expected_sell} = InfluencerCurve.quote_sell(5, 2, 1_000_000, 10_000)
        assert sell_q["side"] == "sell"
        assert sell_q["net_payout"] == expected_sell.net_payout
        assert sell_q["remaining_reserve"] == expected_sell.remaining_reserve
        assert sell_q["net_payout_formatted"] == InfluencerCurve.format_usdc(expected_sell.net_payout)

        # 6. POST /api/v1/keyfleet/leader/prepare-tx across deploy, buy, sell, claim, flush
        deploy_tx =
          post_json("/api/v1/keyfleet/leader/prepare-tx", %{
            action: "deploy",
            name: "Alpha",
            description: "Desk"
          })

        assert deploy_tx.status == 200
        deploy_body = Jason.decode!(deploy_tx.resp_body)
        assert deploy_body["chain_id"] == 8453
        assert [s1, s2] = deploy_body["steps"]
        assert s1["to"] == "0x4e59b44847b379578588920cA78FbF26c0B4956C"
        assert s2["to"] == "0x63F298495a3eBdD5A1DEC757cD16dd6E50640505"
        assert s2["data"] == @expected_deploy_calldata

        # When the Base factory is already deployed on-chain, prepare-tx omits
        # the redundant CREATE2 step automatically unless explicitly requested.
        prev_factory_reader = Application.get_env(:regents, :influencer_factory_deployed_reader)

        try do
          Application.put_env(:regents, :influencer_factory_deployed_reader, fn -> true end)

          live_deploy_tx =
            post_json("/api/v1/keyfleet/leader/prepare-tx", %{
              action: "deploy",
              name: "Alpha",
              description: "Desk"
            })

          assert live_deploy_tx.status == 200
          live_deploy_body = Jason.decode!(live_deploy_tx.resp_body)
          assert live_deploy_body["factory_deployed"] == true
          assert live_deploy_body["include_factory_deploy"] == false
          assert [only_create] = live_deploy_body["steps"]
          assert only_create["data"] == @expected_deploy_calldata
        after
          restore_env(:influencer_factory_deployed_reader, prev_factory_reader)
        end

        buy_tx =
          post_json("/api/v1/keyfleet/leader/prepare-tx", %{
            action: "buy",
            slug: slug,
            amount: 2,
            recipient: @subscriber_addr
          })

        assert buy_tx.status == 200
        buy_body = Jason.decode!(buy_tx.resp_body)
        assert buy_body["chain_id"] == 8453
        assert [approve_step, buy_step] = buy_body["steps"]
        assert String.starts_with?(approve_step["data"], "0x095ea7b3")
        assert String.starts_with?(buy_step["data"], "0xe7c0a53b")

        sell_tx =
          post_json("/api/v1/keyfleet/leader/prepare-tx", %{
            action: "sell",
            slug: slug,
            amount: 1,
            recipient: @subscriber_addr
          })

        assert sell_tx.status == 200
        assert [%{"data" => "0xdfc22077" <> _}] = Jason.decode!(sell_tx.resp_body)["steps"]

        claim_tx =
          post_json("/api/v1/keyfleet/leader/prepare-tx", %{
            action: "claim",
            slug: slug,
            recipient: @subscriber_addr
          })

        assert claim_tx.status == 200
        assert [%{"data" => "0xef5cfb8c" <> _}] = Jason.decode!(claim_tx.resp_body)["steps"]

        flush_tx =
          post_json("/api/v1/keyfleet/leader/prepare-tx", %{
            action: "flush",
            slug: slug
          })

        assert flush_tx.status == 200
        assert [%{"data" => "0x6811406e"}] = Jason.decode!(flush_tx.resp_body)["steps"]

        # 7. Hosted MCP /mcp/keyfleet public read parity
        for {tool_name, args, check} <- [
              {"keyfleet_leader_fleets_list", %{}, &assert(&1["chain_id"] == 8453)},
              {"keyfleet_leader_fleet_show", %{slug: slug, wallet: @subscriber_addr},
               &assert(&1["live_state"]["caller_keys"] == 2)},
              {"keyfleet_leader_quote", %{slug: slug, side: "buy", amount: 3},
               &assert(&1["total_cost"] == expected_buy.total_cost)},
              {"keyfleet_leader_prepare_tx", %{action: "flush", slug: slug},
               &assert([%{"data" => "0x6811406e"}] = &1["steps"])}
            ] do
          resp = mcp_call("/mcp/keyfleet", tool_name, args)
          assert resp.status == 200
          %{"result" => %{"content" => [%{"text" => json}]}} = Jason.decode!(resp.resp_body)
          decoded = Jason.decode!(json)
          assert decoded["status"] == 200
          check.(decoded)
        end

        # Unauthenticated MCP write calls are challenged with 401
        assert mcp_call("/mcp/keyfleet", "keyfleet_leader_register", %{fleet_address: @fleet_addr}).status ==
                 401

        assert mcp_call("/mcp/keyfleet", "keyfleet_personal_fleets_create", %{name: "Blocked"}).status ==
                 401
      end)
    end

    test "paired agent matching on-chain creator gets chosen slug while outsider agent cannot squat (and forks are never stored)" do
      Application.put_env(:regents, :influencer_verifier, stub_verifier())

      creator_human = %Human{human_account_id: 901, wallet_addresses: [@creator_addr]}

      paired_creator_agent = %Agent{
        wallet_address: @agent_addr,
        chain_id: 8453,
        verification_method: :eoa_recovery,
        audience: "regents",
        pairing: creator_human,
        human_account_id: 901,
        wallet_addresses: [@creator_addr]
      }

      outsider_human = %Human{human_account_id: 902, wallet_addresses: [@outsider_addr]}

      outsider_agent = %Agent{
        wallet_address: @agent_addr,
        chain_id: 8453,
        verification_method: :eoa_recovery,
        audience: "regents",
        pairing: outsider_human,
        human_account_id: 902,
        wallet_addresses: [@outsider_addr]
      }

      in_rollback(fn ->
        assert {201, %{fleet: squatted}} =
                 InfluencerAnswer.answer(
                   :register,
                   %{
                     "fleet_address" => @fleet_addr,
                     "slug" => "squat-attempt",
                     "forked_from_fleet_id" => "someone-lab"
                   },
                   outsider_agent
                 )

        assert squatted.slug == "alpha-desk-77"
        refute Map.has_key?(squatted, :forked_from_fleet_id)
      end)

      in_rollback(fn ->
        assert {:ok, %{status: 201, fleet: claimed}} =
                 InfluencerAnswer.mcp(
                   :register,
                   %{
                     fleet_address: @fleet_addr,
                     slug: "creator-desk"
                   },
                   paired_creator_agent
                 )

        assert claimed.slug == "creator-desk"
        refute Map.has_key?(claimed, :forked_from_fleet_id)
      end)
    end
  end

  describe "personal_fleets_create paired-agent parity and 3-fleet limit" do
    test "paired agent can create up to 3 Personal Fleets for its human owner and is refused on the 4th" do
      owner = %Human{human_account_id: 999_001, wallet_addresses: [@creator_addr]}

      paired_agent = %Agent{
        wallet_address: @agent_addr,
        chain_id: 8453,
        verification_method: :eoa_recovery,
        audience: "regents",
        pairing: owner,
        human_account_id: owner.human_account_id,
        wallet_addresses: [@creator_addr]
      }

      assert :ok ==
               AgentRequest.check_body("/api/v1/keyfleet/agent/personal-fleets", %{
                 "name" => "Research Pod",
                 "description" => "Multi-agent pod",
                 "ui_mode" => "developer"
               })

      assert :invalid ==
               AgentRequest.check_body("/api/v1/keyfleet/agent/personal-fleets", %{
                 "name" => "Research Pod",
                 "unknown" => true
               })

      assert {403, %{error: %{code: "agent_not_paired"}}} =
               TradingAnswer.answer(:personal_fleets_create, %{"name" => "Anon"}, nil)

      assert {:ok, %{status: 422, error: %{code: "validation_failed", message: bad_mode_msg}}} =
               TradingAnswer.mcp(
                 :personal_fleets_create,
                 %{name: "Bad Mode", ui_mode: "invalid"},
                 paired_agent
               )

      assert bad_mode_msg =~ "ui_mode"

      cleanup_personal_fleets(owner.human_account_id)

      try do
        for idx <- 1..3 do
          mode = if idx == 1, do: "developer", else: "standard"

          assert {:ok, %{status: 201, personal_fleet: pf}} =
                   TradingAnswer.mcp(
                     :personal_fleets_create,
                     %{name: "Agent Pod #{idx}", description: "Pod #{idx}", ui_mode: mode},
                     paired_agent
                   )

          assert pf.visibility == :private
          assert pf.ui_mode == mode
          assert String.starts_with?(pf.path, "/keyfleet/personal/")
        end

        assert {:ok, %{status: 422, error: %{code: "validation_failed", message: msg}}} =
                 TradingAnswer.mcp(
                   :personal_fleets_create,
                   %{name: "Agent Pod 4"},
                   paired_agent
                 )

        assert msg =~ "3 active personal fleets"
      after
        cleanup_personal_fleets(owner.human_account_id)
      end
    end
  end

  describe "Skill Packs (leader & upgraded personal)" do
    test "serves leader SKILL.md (plus legacy influencer alias) and Automations pack selection with curve, workspace, and wallet-limit guidance" do
      assert pack = SkillPacks.get("leader")
      assert pack.title == "Leader Fleet Loop"
      assert SkillPacks.get("influencer").slug == "leader"

      skill =
        %{conn(:get, "/keyfleet/skills/leader/SKILL.md") | remote_ip: unique_ip()}
        |> put_req_header("accept", "text/markdown")
        |> Endpoint.call(Endpoint.init([]))

      assert skill.status == 200
      assert skill.resp_body =~ "name: regents-leader"
      assert skill.resp_body =~ "# Leader Fleet Loop"
      assert skill.resp_body =~ "https://regents.sh/keyfleet/leader"
      assert skill.resp_body =~ "keyfleet_leader_fleet_show"
      assert skill.resp_body =~ "caller_pending_rewards"
      assert skill.resp_body =~ "ActiveGraph"
      assert skill.resp_body =~ "Marimo"
      assert skill.resp_body =~ "keyfleet_leader_prepare_tx"
      assert skill.resp_body =~ "owner-approved wallet limits"

      legacy_skill =
        %{conn(:get, "/keyfleet/skills/influencer/SKILL.md") | remote_ip: unique_ip()}
        |> put_req_header("accept", "text/markdown")
        |> Endpoint.call(Endpoint.init([]))

      assert legacy_skill.status == 200
      assert legacy_skill.resp_body =~ "name: regents-leader"

      hub =
        %{conn(:get, "/keyfleet/automations?pack=leader") | remote_ip: unique_ip()}
        |> Endpoint.call(Endpoint.init([]))
      assert hub.status == 200
      doc = Floki.parse_document!(hub.resp_body)
      assert Floki.attribute(doc, "[phx-value-pack=leader]", "aria-pressed") == ["true"]
      assert Floki.attribute(doc, "a[download='SKILL.md']", "href") == ["/keyfleet/skills/leader/SKILL.md"]
    end

    test "personal SKILL.md documents SIWA_AGENT_HOME isolation and workspace join -> get -> submit handoff" do
      skill =
        %{conn(:get, "/keyfleet/skills/personal/SKILL.md") | remote_ip: unique_ip()}
        |> put_req_header("accept", "text/markdown")
        |> Endpoint.call(Endpoint.init([]))

      assert skill.status == 200
      assert skill.resp_body =~ "SIWA_AGENT_HOME"
      assert skill.resp_body =~ "SIWA_AGENT_HOME=~/.siwa-agent-<role>"
      assert skill.resp_body =~ "keyfleet_workspace_join"
      assert skill.resp_body =~ "keyfleet_workspace_show"
      assert skill.resp_body =~ "keyfleet_workspace_submit_task"
    end
  end
end
