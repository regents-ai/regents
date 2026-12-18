defmodule Regents.Autolaunch.Stocks.StockCandidateIssuerTest do
  use ExUnit.Case, async: false

  alias Regents.Autolaunch.Chain.Multicall
  alias Regents.Autolaunch.LabAbi
  alias Regents.Autolaunch.Stocks.StockCandidate.ReadMarket

  @head %{number: 64_420_525, hash: "0x" <> String.duplicate("cd", 32), timestamp: 1_796_076_000}
  @coinbase_admin "38467be00970af18076fd08f6b4cf38ba91572b1"
  @has_role_call LabAbi.selector("hasRole(bytes32,address)") <>
                   String.duplicate("0", 64) <>
                   String.duplicate("0", 24) <> @coinbase_admin
  @symbol_call LabAbi.selector("symbol()")
  @ant_token "0xb20000000000000000000016e38fd364d271ba28"
  @impostor_b20 "0xb200000000000000000000deadbeefdeadbeef"
  @non_b20 "0x1111111111111111111111111111111111111111"

  setup do
    old = Req.default_options()
    on_exit(fn -> Req.default_options(old) end)
    :ok
  end

  test "genuine Coinbase B20 token with DEFAULT_ADMIN_ROLE and matching symbol passes" do
    rpc(
      multicall: fn @ant_token, @has_role_call -> {true, <<1::256>>} end,
      direct: fn @ant_token, @symbol_call -> encode_string("ANTc") end
    )

    assert {:ok, true} =
             ReadMarket.issuer_token?(:base, @ant_token, "ANTc", @head, rpc_url: "http://rpc.test")
  end

  test "permissionless 0xb200 impostor with matching symbol but without Coinbase admin role is rejected" do
    rpc(
      multicall: fn @impostor_b20, @has_role_call -> {true, <<0::256>>} end,
      direct: fn _to, _data -> flunk("symbol() must not be called after hasRole returns false") end
    )

    assert {:ok, false} =
             ReadMarket.issuer_token?(:base, @impostor_b20, "ANTc", @head,
               rpc_url: "http://rpc.test"
             )
  end

  test "impostor 0xb200 contract reverting on hasRole is skipped as false rather than aborting" do
    rpc(
      multicall: fn @impostor_b20, @has_role_call -> {false, <<>>} end,
      direct: fn _to, _data -> flunk("symbol() must not be called after hasRole reverts") end
    )

    assert {:ok, false} =
             ReadMarket.issuer_token?(:base, @impostor_b20, "ANTc", @head,
               rpc_url: "http://rpc.test"
             )
  end

  test "non-B20 address is rejected immediately without any RPC calls" do
    Req.default_options(plug: fn _conn -> flunk("unexpected RPC request") end)

    assert {:ok, false} =
             ReadMarket.issuer_token?(:base, @non_b20, "ANTc", @head, rpc_url: "http://rpc.test")
  end

  test "genuine Coinbase admin token with mismatched symbol is rejected" do
    rpc(
      multicall: fn @ant_token, @has_role_call -> {true, <<1::256>>} end,
      direct: fn @ant_token, @symbol_call -> encode_string("NVDAc") end
    )

    assert {:ok, false} =
             ReadMarket.issuer_token?(:base, @ant_token, "ANTc", @head, rpc_url: "http://rpc.test")
  end

  test "RPC outages propagate :chain_unavailable instead of silently returning false" do
    Req.default_options(
      plug: fn conn ->
        Plug.Conn.send_resp(conn, 503, "upstream down")
      end
    )

    assert {:error, :chain_unavailable} =
             ReadMarket.issuer_token?(:base, @ant_token, "ANTc", @head, rpc_url: "http://rpc.test")
  end

  defp rpc(handlers) do
    mc_handler = Keyword.fetch!(handlers, :multicall)
    direct_handler = Keyword.fetch!(handlers, :direct)

    Req.default_options(
      plug: fn conn ->
        %{
          "method" => "eth_call",
          "params" => [call, %{"blockHash" => hash, "requireCanonical" => true}]
        } = conn.body_params

        assert hash == @head.hash

        result =
          if call["to"] == Multicall.address() do
            "0x82ad56cb" <> data = call["data"]

            [reads] =
              ABI.decode("aggregate3((address,bool,bytes)[])", Base.decode16!(data, case: :mixed))

            answers =
              for {address, true, calldata} <- reads do
                mc_handler.(hex(address), hex(calldata))
              end

            hex(ABI.TypeEncoder.encode([answers], [{:array, {:tuple, [:bool, :bytes]}}]))
          else
            direct_handler.(call["to"], call["data"])
          end

        Req.Test.json(conn, %{jsonrpc: "2.0", id: 1, result: result})
      end
    )
  end

  defp encode_string(str) do
    hex(ABI.TypeEncoder.encode([str], [:string]))
  end

  defp hex(binary), do: "0x" <> Base.encode16(binary, case: :lower)
end
