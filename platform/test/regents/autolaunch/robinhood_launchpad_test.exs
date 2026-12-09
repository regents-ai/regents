defmodule Regents.Autolaunch.RobinhoodLaunchpadTest do
  use ExUnit.Case, async: false

  alias Regents.Autolaunch.LabAbi
  alias Regents.Autolaunch.Robinhood.{Lab, Launchpad}
  alias Regents.Autolaunch.Stocks.Assets

  @stock_addr "0x0000000000000000000000000000000000000101"
  @unknown_stock_addr "0x0000000000000000000000000000000000000999"
  @launcher "0x0000000000000000000000000000000000000201"
  @tok_good "0x0000000000000000000000000000000000000301"
  @auc_good "0x0000000000000000000000000000000000000401"
  @tok_garbled "0x0000000000000000000000000000000000000302"
  @auc_garbled "0x0000000000000000000000000000000000000402"
  @tok_broken "0x0000000000000000000000000000000000000303"
  @auc_broken "0x0000000000000000000000000000000000000403"
  @block_hash "0x" <> String.duplicate("b", 64)

  defmodule FakeRpcPlug do
    import Plug.Conn

    def init(opts), do: opts

    def call(conn, handler: handler) do
      {:ok, raw, conn} = read_body(conn)
      req = Jason.decode!(raw)

      case handler.(req["method"], req["params"]) do
        {:ok, result} ->
          conn
          |> put_resp_content_type("application/json")
          |> send_resp(200, Jason.encode!(%{jsonrpc: "2.0", id: req["id"], result: result}))

        {:status, status} ->
          send_resp(conn, status, "rpc outage")
      end
    end
  end

  setup do
    deployment_path =
      Application.app_dir(:regents, "priv/autolaunch/deployment/robinhood.json")

    prev_dep = Application.fetch_env(:regents, :autolaunch_robinhood_deployment)
    prev_kept = Application.fetch_env(:regents, :stock_list_kept_ms)

    Application.put_env(:regents, :autolaunch_robinhood_deployment, deployment_path)
    Application.put_env(:regents, :stock_list_kept_ms, 60_000)

    {:ok, config} = Lab.current()
    config = %{config | v1: nil}
    {:ok, v2} = Lab.contracts(config, :v2)

    stock = %{
      address: @stock_addr,
      symbol: "TSLA",
      decimals: 18,
      admitted: true
    }

    Cachex.put!(Assets.cache(), config.chain_id, [stock])

    on_exit(fn ->
      Assets.changed()
      restore_env(:autolaunch_robinhood_deployment, prev_dep)
      restore_env(:stock_list_kept_ms, prev_kept)
    end)

    {:ok, config: config, v2: v2}
  end

  defp restore_env(key, {:ok, val}), do: Application.put_env(:regents, key, val)
  defp restore_env(key, :error), do: Application.delete_env(:regents, key)

  defp start_fake_rpc(handler) do
    pid =
      start_supervised!(
        {Bandit,
         plug: {FakeRpcPlug, handler: handler}, ip: {127, 0, 0, 1}, port: 0, startup_log: false}
      )

    {:ok, {_ip, port}} = ThousandIsland.listener_info(pid)
    "http://127.0.0.1:#{port}"
  end

  defp abi_bytes_hex(bin) when is_binary(bin) do
    pad = rem(32 - rem(byte_size(bin), 32), 32)

    encoded =
      <<32::unsigned-big-256, byte_size(bin)::unsigned-big-256, bin::binary, 0::size(pad * 8)>>

    "0x" <> Base.encode16(encoded, case: :lower)
  end

  defp uint_hex(n), do: "0x" <> (n |> Integer.to_string(16) |> String.pad_leading(64, "0"))

  defp addr_word(addr) do
    addr |> String.trim_leading("0x") |> String.downcase() |> String.pad_leading(64, "0")
  end

  defp launch_record_hex(token, currency, auction) do
    words =
      [
        addr_word(@launcher),
        addr_word(token),
        addr_word(currency),
        addr_word(auction),
        String.pad_leading("a", 64, "0"),
        String.pad_leading("64", 64, "0"),
        String.pad_leading("6e", 64, "0"),
        String.pad_leading("78", 64, "0"),
        String.pad_leading("1", 64, "0")
      ] ++ List.duplicate(String.duplicate("0", 64), 11)

    "0x" <> Enum.join(words)
  end

  test "sanitizes invalid UTF-8 names/metadata and skips unreadable launches without hiding valid ones",
       %{config: config, v2: v2} do
    next_id_data = LabAbi.encode(v2.abis["launchpad"], "nextLaunchId()", [])
    launch1_data = LabAbi.encode(v2.abis["launchpad"], "launches(uint256)", [1])
    launch2_data = LabAbi.encode(v2.abis["launchpad"], "launches(uint256)", [2])
    launch3_data = LabAbi.encode(v2.abis["launchpad"], "launches(uint256)", [3])
    name_sel = LabAbi.selector("name()")
    sym_sel = LabAbi.selector("symbol()")
    uri_sel = LabAbi.selector("tokenURI()")
    clearing_sel = LabAbi.encode(Lab.abi!(config, :auction), "clearingPrice()", [])

    good_uri =
      "data:application/json;base64," <>
        Base.encode64(
          Jason.encode!(%{
            "description" => "Clean stock launch",
            "website" => "https://regents.sh"
          })
        )

    garbled_uri =
      "data:application/json;base64," <>
        Base.encode64(<<"{\"description\":\"bad", 0xFF, 0xFE, "\"}">>)

    rpc_url =
      start_fake_rpc(fn "eth_call", [%{"to" => to, "data" => data}, _block] ->
        to = String.downcase(to)

        cond do
          to == String.downcase(v2.launchpad) and data == next_id_data ->
            {:ok, uint_hex(4)}

          to == String.downcase(v2.launchpad) and data == launch1_data ->
            {:ok, launch_record_hex(@tok_good, @stock_addr, @auc_good)}

          to == String.downcase(v2.launchpad) and data == launch2_data ->
            {:ok, launch_record_hex(@tok_garbled, @stock_addr, @auc_garbled)}

          to == String.downcase(v2.launchpad) and data == launch3_data ->
            {:ok, launch_record_hex(@tok_broken, @unknown_stock_addr, @auc_broken)}

          to == @tok_good and data == name_sel ->
            {:ok, abi_bytes_hex("Good Launch")}

          to == @tok_good and data == sym_sel ->
            {:ok, abi_bytes_hex("GOOD")}

          to == @tok_good and data == uri_sel ->
            {:ok, abi_bytes_hex(good_uri)}

          to == @tok_garbled and data == name_sel ->
            {:ok, abi_bytes_hex(<<"Garbled", 0xFF, 0xFE, "Name">>)}

          to == @tok_garbled and data == sym_sel ->
            {:ok, abi_bytes_hex(<<"GB", 0xC3, 0x28>>)}

          to == @tok_garbled and data == uri_sel ->
            {:ok, abi_bytes_hex(garbled_uri)}

          to in [@auc_good, @auc_garbled] and data == clearing_sel ->
            {:ok, uint_hex(1_000_000)}
        end
      end)

    head = %{
      config: config,
      opts: [rpc_url: rpc_url, expected_chain_id: config.chain_id, log_scope: "test robinhood"],
      chain_id: config.chain_id,
      block: %{number: 20, hash: @block_hash, timestamp: 1_796_900_000},
      clock: 20
    }

    assert {:ok, auctions} = Launchpad.auctions(head)
    by_id = Map.new(auctions, &{&1.launch_id, &1})

    # Launch 1 (clean) is present intact
    assert by_id[1].name == "Good Launch"
    assert by_id[1].symbol == "GOOD"
    assert by_id[1].description == "Clean stock launch"

    # Launch 2 (invalid UTF-8 in name, symbol, and tokenURI JSON) is sanitized and preserved
    assert by_id[2].name == "GarbledName"
    assert by_id[2].symbol == "GB("
    assert by_id[2].description == "bad"
    assert String.valid?(by_id[2].name)
    assert String.valid?(by_id[2].symbol)

    # Launch 3 (unsupported stock) was skipped rather than failing the whole list
    refute Map.has_key?(by_id, 3)
  end

  test "still fails closed when the RPC endpoint is unavailable", %{config: config, v2: v2} do
    next_id_data = LabAbi.encode(v2.abis["launchpad"], "nextLaunchId()", [])

    rpc_url =
      start_fake_rpc(fn "eth_call", [%{"to" => to, "data" => data}, _block] ->
        if String.downcase(to) == String.downcase(v2.launchpad) and data == next_id_data do
          {:ok, uint_hex(2)}
        else
          {:status, 503}
        end
      end)

    head = %{
      config: config,
      opts: [rpc_url: rpc_url, expected_chain_id: config.chain_id, log_scope: "test robinhood"],
      chain_id: config.chain_id,
      block: %{number: 20, hash: @block_hash, timestamp: 1_796_900_000},
      clock: 20
    }

    assert {:error, :chain_unavailable} = Launchpad.auctions(head)
  end
end
