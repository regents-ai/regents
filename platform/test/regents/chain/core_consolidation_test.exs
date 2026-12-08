defmodule Regents.Chain.CoreConsolidationTest do
  use ExUnit.Case, async: false

  alias RegentChain.Call
  alias Regents.Account.Ens
  alias Regents.Chain.{BaseSpenders, Format, NameResolver}
  alias Regents.Stake.Steps, as: StakeSteps
  alias RegentsWeb.Chain.TokenDisplay
  alias RegentsWeb.Keyfleet.AgentTools.Influencer.Answer, as: InfluencerAnswer
  alias RegentsWeb.Keyfleet.ToolErrors, as: KeyfleetToolErrors
  alias RegentsWeb.{McpInputCheck, McpInputHints}

  @jesse_addr "0x2211d1d0020daea8039e46cf1367962070d77da9"
  @other_addr "0x0000000000000000000000000000000000000099"
  @fleet_addr "0x1111111111111111111111111111111111111111"
  @zero_addr "0x0000000000000000000000000000000000000000"
  @block_hash "0x" <> String.duplicate("ab", 32)
  @reverse_node "0x32ac9b4c5ef8d4742ed765a7e069ea31f043ee8d666b9009d74b2de6d02ff182"

  setup do
    old_req = Req.default_options()
    prev_base_rpc = Application.fetch_env(:regents, :base_read_rpc_url)

    NameResolver.clear_cache()

    on_exit(fn ->
      NameResolver.clear_cache()
      Req.default_options(old_req)

      case prev_base_rpc do
        {:ok, v} -> Application.put_env(:regents, :base_read_rpc_url, v)
        :error -> Application.delete_env(:regents, :base_read_rpc_url)
      end
    end)

    :ok
  end

  describe "Regents.Chain.NameResolver" do
    test "identifies .eth and .base.eth names and normalizes hex addresses without RPC" do
      assert NameResolver.name?("jesse.base.eth")
      assert NameResolver.name?("  vitalik.eth  ")
      refute NameResolver.name?(".eth")
      refute NameResolver.name?(@jesse_addr)

      assert NameResolver.basename?("jesse.base.eth")
      refute NameResolver.basename?("vitalik.eth")
      refute NameResolver.basename?(".base.eth")

      "0x" <> hex = @jesse_addr

      assert {:ok, %{address: @jesse_addr, name: nil}} =
               NameResolver.resolve("0x" <> String.upcase(hex))

      assert {:error, :invalid_address} = NameResolver.resolve(@zero_addr)
      assert {:error, :invalid_address} = NameResolver.resolve("not-an-address")
      assert {:error, :invalid_wallet} = NameResolver.resolve_wallet("0xAbCdEf0123456789012345678901234567890123")
      assert {:ok, @jesse_addr} = NameResolver.resolve_wallet(@jesse_addr)
    end

    test "resolves .base.eth forward and performs forward-verified Base L2 reverse lookup" do
      Application.put_env(:regents, :base_read_rpc_url, "https://base.rpc.test")
      stub_base_basenames(forward_addr: @jesse_addr, reverse_name: "jesse.base.eth")

      assert {:ok, %{address: @jesse_addr, name: "jesse.base.eth"}} =
               NameResolver.resolve("Jesse.Base.ETH", fresh: true)

      assert {:ok, @jesse_addr} = NameResolver.resolve_wallet("jesse.base.eth", fresh: true)
      assert {:ok, "jesse.base.eth"} = NameResolver.reverse_basename(@jesse_addr, fresh: true)
    end

    test "rejects spoofed Base L2 reverse Basenames whose forward record points to another wallet" do
      Application.put_env(:regents, :base_read_rpc_url, "https://base.rpc.test")
      stub_base_basenames(forward_addr: @other_addr, reverse_name: "jesse.base.eth")

      assert {:ok, nil} = NameResolver.reverse_basename(@jesse_addr, fresh: true)
    end

    test "returns {:error, :ens_unavailable} cleanly when Base RPC is unconfigured" do
      Application.delete_env(:regents, :base_read_rpc_url)

      assert {:error, :ens_unavailable} = NameResolver.resolve("jesse.base.eth", fresh: true)
      assert {:error, :ens_unavailable} = NameResolver.reverse_basename(@jesse_addr, fresh: true)
    end
  end

  describe "Regents.Account.Ens Base L2 Basename fallback" do
    test "resolves Base L2 Basename when mainnet ENS is unconfigured or returns no name" do
      stub_base_basenames(forward_addr: @jesse_addr, reverse_name: "jesse.base.eth")

      assert {:ok, %{ens_name: "jesse.base.eth", ens_avatar_url: nil}} =
               Ens.lookup_identity(@jesse_addr, nil, "https://base.rpc.test")

      # Mainnet returns empty reverse record -> falls back to verified Base L2 Basename.
      stub_mainnet_and_base(
        mainnet_mode: :empty_reverse,
        base_forward: @jesse_addr,
        base_reverse: "jesse.base.eth"
      )

      assert {:ok, %{ens_name: "jesse.base.eth", ens_avatar_url: nil}} =
               Ens.lookup_identity(@jesse_addr, "https://eth.rpc.test", "https://base.rpc.test")
    end

    test "blocks spoofed Base Basename fallback and preserves error on mainnet outage with no Basename" do
      stub_mainnet_and_base(
        mainnet_mode: :empty_reverse,
        base_forward: @other_addr,
        base_reverse: "jesse.base.eth"
      )

      assert {:ok, %{ens_name: nil, ens_avatar_url: nil}} =
               Ens.lookup_identity(@jesse_addr, "https://eth.rpc.test", "https://base.rpc.test")

      stub_mainnet_and_base(
        mainnet_mode: :rpc_error,
        base_forward: @jesse_addr,
        base_reverse: ""
      )

      assert {:error, _reason} =
               Ens.lookup_identity(@jesse_addr, "https://eth.rpc.test", "https://base.rpc.test")
    end
  end

  describe "Cross-app Basename resolution in Stake and Keyfleet" do
    test "Stake.Steps.other_address/1 accepts .base.eth and rejects the staking contract" do
      Application.put_env(:regents, :base_read_rpc_url, "https://base.rpc.test")
      stub_base_basenames(forward_addr: @jesse_addr, reverse_name: "jesse.base.eth")

      assert StakeSteps.other_address("jesse.base.eth") == @jesse_addr
      assert StakeSteps.other_address(@zero_addr) == :error
      assert StakeSteps.other_address(Regents.Chain.Abi.staking_address()) == :error
    end

    test "Keyfleet Influencer prepare_tx resolves .base.eth recipient to lowercase 0x address" do
      Application.put_env(:regents, :base_read_rpc_url, "https://base.rpc.test")
      stub_base_basenames(forward_addr: @jesse_addr, reverse_name: "jesse.base.eth")

      {200, body} =
        InfluencerAnswer.answer(
          :prepare_tx,
          %{
            "action" => "buy",
            "fleet_address" => @fleet_addr,
            "amount" => 1,
            "max_total_cost" => 1_050_000,
            "recipient" => "jesse.base.eth",
            "deadline" => 1_900_000_000
          },
          %{role: :public}
        )

      assert body.recipient == @jesse_addr
      assert [_, _] = body.steps
    end
  end

  describe "Regents.Chain.BaseSpenders and Regents.Chain.Format" do
    test "BaseSpenders exposes canonical spenders, unlimited threshold, and ERC-4626 uncapped ceiling" do
      labels = Enum.map(BaseSpenders.ecosystem_spenders(), &elem(&1, 0))
      assert "Permit2" in labels
      assert "CoW VaultRelayer" in labels
      assert "Aave V3 Base Pool" in labels

      refute BaseSpenders.unlimited?(BaseSpenders.unlimited_threshold() - 1)
      assert BaseSpenders.unlimited?(BaseSpenders.unlimited_threshold())
      assert BaseSpenders.unlimited?(Integer.pow(2, 256) - 1)

      refute BaseSpenders.uncapped_ceiling?(999_999_999 * 1_000_000, 6)
      assert BaseSpenders.uncapped_ceiling?(1_000_000_000 * 1_000_000, 6)
      assert BaseSpenders.uncapped_ceiling?(Integer.pow(2, 184) - 1, 6)
    end

    test "Format and TokenDisplay format USD, balances, counts, and adaptive swap quotes consistently" do
      assert Format.group_int(44_332_155) == "44,332,155"
      assert TokenDisplay.count(44_332_155) == "44,332,155"

      assert Format.usd_plain(Decimal.new("12345.678")) == "12345.68"
      assert Format.usd_commas(Decimal.new("12345.678")) == "12,345.68"
      assert TokenDisplay.usd("12345.68") == "$12,345.68"
      assert TokenDisplay.usd("-400.00") == "-$400.00"
      assert TokenDisplay.usd(Decimal.new("9999.5")) == "$9,999.50"

      assert TokenDisplay.compact_decimal("0.0000004") == "<0.000001"
      assert TokenDisplay.compact_decimal("12345.120000") == "12,345.12"
      assert TokenDisplay.compact_decimal("1000.000000") == "1,000"

      assert TokenDisplay.quote_amount("0.0004123456") == "0.000412"
      assert TokenDisplay.quote_amount("12.345678") == "12.3456"
      assert TokenDisplay.quote_amount("12345.6789") == "12,345.67"
    end
  end

  describe "RegentsWeb.McpInputHints across Keyfleet, Autolaunch, and Patchbay" do
    test "bounds hostile oversized unwrapped keys across Keyfleet and generic MCP checks" do
      secret_value = "NEVER_REFLECT_" <> String.duplicate("X", 200)

      hostile_args =
        Map.new(1..15, fn i ->
          {"k#{i}_\n" <> String.duplicate("a", 80), secret_value}
        end)

      hint = McpInputHints.unwrapped_hint(:fleet_show, hostile_args)
      assert hint =~ ~s({"input":)
      assert hint =~ "+7 more"
      refute hint =~ secret_value
      refute hint =~ "\n"

      kf_action = Ash.Resource.Info.action(RegentsWeb.Keyfleet.AgentTools.Influencer, :fleet_show)

      kf_tool = %AshAi.Tool{
        domain: RegentsWeb.Keyfleet.AgentTools,
        resource: RegentsWeb.Keyfleet.AgentTools.Influencer,
        action: kf_action
      }

      assert {:error, json} = KeyfleetToolErrors.check_input(kf_tool, hostile_args, %{})
      decoded = Jason.decode!(json)
      assert decoded["error"]["code"] == "invalid_request"
      assert decoded["error"]["hint"] =~ ~s({"input":)
      assert decoded["error"]["hint"] =~ "+7 more"
      refute decoded["error"]["hint"] =~ secret_value

      xray_action =
        Ash.Resource.Info.action(RegentsWeb.Autolaunch.AgentTools.Market, :wallet_xray)

      xray_tool = %AshAi.Tool{
        domain: RegentsWeb.Autolaunch.AgentTools,
        resource: RegentsWeb.Autolaunch.AgentTools.Market,
        action: xray_action
      }

      assert {:error, al_json} =
               McpInputCheck.check(xray_tool, %{"address" => "jesse.base.eth"}, %{})

      al_err = Jason.decode!(al_json)["error"]
      assert al_err["code"] == "invalid_request"
      assert al_err["hint"] =~ ~s({"input": {address}})
    end
  end

  defp stub_base_basenames(opts) do
    forward_addr = Keyword.fetch!(opts, :forward_addr)
    reverse_name = Keyword.fetch!(opts, :reverse_name)

    Req.default_options(
      plug: fn conn ->
        {:ok, raw, conn} = Plug.Conn.read_body(conn)
        body = Jason.decode!(raw)
        result = handle_base_rpc(body, forward_addr, reverse_name)
        json_resp(conn, 200, %{jsonrpc: "2.0", id: body["id"], result: result})
      end
    )
  end

  defp stub_mainnet_and_base(opts) do
    mainnet_mode = Keyword.fetch!(opts, :mainnet_mode)
    base_forward = Keyword.fetch!(opts, :base_forward)
    base_reverse = Keyword.fetch!(opts, :base_reverse)

    Req.default_options(
      plug: fn conn ->
        {:ok, raw, conn} = Plug.Conn.read_body(conn)
        body = Jason.decode!(raw)

        case conn.host do
          "base.rpc.test" ->
            result = handle_base_rpc(body, base_forward, base_reverse)
            json_resp(conn, 200, %{jsonrpc: "2.0", id: body["id"], result: result})

          "eth.rpc.test" ->
            handle_eth_rpc(conn, body, mainnet_mode)
        end
      end
    )
  end

  defp handle_eth_rpc(conn, %{"id" => id}, :rpc_error) do
    json_resp(conn, 503, %{jsonrpc: "2.0", id: id, error: %{code: -32_000, message: "down"}})
  end

  defp handle_eth_rpc(
         conn,
         %{"id" => id, "method" => "eth_call", "params" => [%{"data" => data} | _]},
         :empty_reverse
       ) do
    result =
      cond do
        String.starts_with?(data, "0x0178b8bf") ->
          pad_address("0x231b0ee14048e9dccd1d247744d114a4eb5e8e63")

        String.starts_with?(data, "0x691f3431") ->
          abi_encode_string("")

        true ->
          "0x" <> String.duplicate("0", 64)
      end

    json_resp(conn, 200, %{jsonrpc: "2.0", id: id, result: result})
  end

  defp json_resp(conn, status, payload) do
    conn
    |> Plug.Conn.put_resp_content_type("application/json")
    |> Plug.Conn.resp(status, Jason.encode!(payload))
  end

  defp handle_base_rpc(%{"method" => "eth_chainId"}, _fwd, _rev), do: "0x2105"

  defp handle_base_rpc(%{"method" => "eth_getBlockByNumber"}, _fwd, _rev) do
    %{"number" => "0x2a47560", "hash" => @block_hash, "timestamp" => "0x67a00000"}
  end

  defp handle_base_rpc(
         %{"method" => "eth_call", "params" => [%{"to" => to, "data" => data} | _]},
         forward_addr,
         reverse_name
       ) do
    {:ok, node} = AgentEns.Verify.namehash("jesse.base.eth")
    addr_call = Call.encode("addr(bytes32)", ["0x" <> Base.encode16(node, case: :lower)])
    node_call = Call.encode("node(address)", [@jesse_addr])
    name_call = Call.encode("name(bytes32)", [@reverse_node])

    cond do
      to == NameResolver.basenames_l2_resolver() and data == addr_call ->
        pad_address(forward_addr)

      to == NameResolver.basenames_l2_reverse_registrar() and data == node_call ->
        @reverse_node

      to == NameResolver.basenames_l2_resolver() and data == name_call ->
        abi_encode_string(reverse_name)

      true ->
        "0x" <> String.duplicate("0", 64)
    end
  end

  defp pad_address("0x" <> hex), do: "0x" <> String.duplicate("0", 24) <> String.downcase(hex)

  defp abi_encode_string(str) do
    len = byte_size(str)
    padded_len = if rem(len, 32) == 0, do: len, else: len + (32 - rem(len, 32))
    padded = str <> :binary.copy(<<0>>, padded_len - len)

    "0x" <>
      (32 |> Integer.to_string(16) |> String.pad_leading(64, "0")) <>
      (len |> Integer.to_string(16) |> String.pad_leading(64, "0")) <>
      Base.encode16(padded, case: :lower)
  end
end
