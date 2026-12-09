defmodule Regents.Autolaunch.SafeStorageSlotsTest do
  use ExUnit.Case, async: true

  alias Regents.Autolaunch.TreasurySecurity
  alias Regents.Patchbay.Security.AuthorityInventory

  @safe_addr "0x1111111111111111111111111111111111111111"
  @owner_1 "0xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  @owner_2 "0xbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
  @owner_3 "0xcccccccccccccccccccccccccccccccccccccccc"
  @singleton "0x41675c099f32341bf84bfc5382af534df5c7461a"
  @guard_addr "0xdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef"
  @fallback_addr "0xcafebabecafebabecafebabecafebabecafebabe"
  @zero_word "0x" <> String.duplicate("0", 64)
  @block_hash "0x" <> String.duplicate("c", 64)

  # Published Safe 1.4.1 slots:
  #   GUARD_STORAGE_SLOT            = keccak256("guard_manager.guard.address")
  #   FALLBACK_HANDLER_STORAGE_SLOT = keccak256("fallback_manager.handler.address")
  @expected_guard_slot "0x4a204f620c8c5ccdca3fd54d003badd85ba500436a431f0cbda4f558c93c34c8"
  @expected_fallback_slot "0x6c9a6c4a39284e37ed1cf53d337577d14212a4870fb976a4366c693b939918d5"
  @wrong_guard_slot "0x4a204f620c8c5ccdca3fd54d003badd85ba500436a431f0cbda4f558c93c34c7"
  @wrong_fallback_slot "0x6c9a6c4a39284e37ed1cf53d337577d14212a4870fb976a4366c693b939918d4"

  defmodule FakeSafeRpcPlug do
    import Plug.Conn

    def init(opts), do: opts

    def call(conn, handler: handler) do
      {:ok, raw, conn} = read_body(conn)
      req = Jason.decode!(raw)
      result = handler.(req["method"], req["params"])

      conn
      |> put_resp_content_type("application/json")
      |> send_resp(200, Jason.encode!(%{jsonrpc: "2.0", id: req["id"], result: result}))
    end
  end

  defp keccak_slot(label),
    do: "0x" <> Base.encode16(ExKeccak.hash_256(label), case: :lower)

  defp addr_word(addr),
    do: "0x" <> String.pad_leading(String.trim_leading(addr, "0x"), 64, "0")

  defp encode_address_array(addrs) do
    head = <<32::unsigned-big-256, length(addrs)::unsigned-big-256>>

    body =
      Enum.map_join(addrs, fn "0x" <> hex ->
        <<0::96, Base.decode16!(hex, case: :mixed)::binary>>
      end)

    "0x" <> Base.encode16(head <> body, case: :lower)
  end

  defp encode_string(str) do
    pad = rem(32 - rem(byte_size(str), 32), 32)

    bin =
      <<32::unsigned-big-256, byte_size(str)::unsigned-big-256, str::binary, 0::size(pad * 8)>>

    "0x" <> Base.encode16(bin, case: :lower)
  end

  defp start_fake_safe_rpc(storage_map) do
    owners_hex = encode_address_array([@owner_1, @owner_2, @owner_3])
    version_hex = encode_string("1.4.1")

    empty_modules_hex =
      "0x" <>
        Base.encode16(
          <<64::unsigned-big-256, 1::unsigned-big-256, 0::unsigned-big-256>>,
          case: :lower
        )

    handler = fn
      "eth_chainId", [] ->
        "0x2105"

      "eth_getBlockByNumber", ["latest", false] ->
        %{"number" => "0x3039", "hash" => @block_hash, "timestamp" => "0x69380000"}

      "eth_getCode", [addr, _blk] ->
        if String.downcase(addr) == @safe_addr, do: "0x6080604052", else: "0x"

      "eth_getTransactionCount", [_addr, _blk] ->
        "0x0"

      "eth_getStorageAt", [_addr, slot, _blk] ->
        Map.get(storage_map, String.downcase(slot), @zero_word)

      "eth_call", [%{"data" => data}, _blk] ->
        cond do
          data == "0xa0e67e2b" -> owners_hex
          data == "0xe75235b8" -> "0x" <> String.pad_leading("2", 64, "0")
          data == "0xffa1ad74" -> version_hex
          String.starts_with?(data, "0xcc2f8452") -> empty_modules_hex
          true -> "0x"
        end
    end

    pid =
      start_supervised!(
        {Bandit,
         plug: {FakeSafeRpcPlug, handler: handler},
         ip: {127, 0, 0, 1},
         port: 0,
         startup_log: false}
      )

    {:ok, {_ip, port}} = ThousandIsland.listener_info(pid)
    "http://127.0.0.1:#{port}"
  end

  test "Safe guard and fallback storage slots match exact keccak256 hashes in YAML and compiled TreasurySecurity" do
    assert keccak_slot("guard_manager.guard.address") == @expected_guard_slot
    assert keccak_slot("fallback_manager.handler.address") == @expected_fallback_slot

    manifest =
      Application.app_dir(:regents, "priv/autolaunch/contracts/treasury-security-evidence.yaml")
      |> YamlElixir.read_from_file!()

    assert get_in(manifest, ["safe", "storage_slots", "guard"]) == @expected_guard_slot

    assert get_in(manifest, ["safe", "storage_slots", "fallback_handler"]) ==
             @expected_fallback_slot

    assert TreasurySecurity.storage_slots() == %{
             guard: @expected_guard_slot,
             fallback_handler: @expected_fallback_slot
           }
  end

  test "AuthorityInventory.probe_onchain reads the real Safe guard and fallback slots instead of off-by-one slots" do
    rpc_url =
      start_fake_safe_rpc(%{
        "0x0" => addr_word(@singleton),
        @expected_guard_slot => addr_word(@guard_addr),
        @expected_fallback_slot => addr_word(@fallback_addr),
        @wrong_guard_slot => @zero_word,
        @wrong_fallback_slot => @zero_word
      })

    assert {:ok, report} =
             AuthorityInventory.probe_onchain(@safe_addr, chain_id: 8453, rpc_url: rpc_url)

    guard_surface = Enum.find(report.surfaces, &(&1.surface == "Safe Modules & Guard"))
    assert guard_surface.note =~ "guard active"

    fallback_check = Enum.find(report.checks, &(&1.code == "safe_fallback_handler_set"))
    assert fallback_check != nil
    assert fallback_check.message =~ "0xcafe…babe"

    # Control: values parked only at the old wrong slots (...c7 / ...d4) must NOT trigger detection
    wrong_slots_url =
      start_fake_safe_rpc(%{
        "0x0" => addr_word(@singleton),
        @expected_guard_slot => @zero_word,
        @expected_fallback_slot => @zero_word,
        @wrong_guard_slot => addr_word(@guard_addr),
        @wrong_fallback_slot => addr_word(@fallback_addr)
      })

    assert {:ok, clean_report} =
             AuthorityInventory.probe_onchain(@safe_addr,
               chain_id: 8453,
               rpc_url: wrong_slots_url
             )

    clean_guard_surface =
      Enum.find(clean_report.surfaces, &(&1.surface == "Safe Modules & Guard"))

    assert clean_guard_surface.note =~ "guard none"
    refute Enum.any?(clean_report.checks, &(&1.code == "safe_fallback_handler_set"))
  end
end
