defmodule Regents.Keyfleet.InfluencerTest do
  use ExUnit.Case, async: false

  alias Regents.Account.Actors.Human
  alias Regents.Keyfleet.{Access, Chain, Fleets, Influencer, Keys, Rooms}
  alias RegentsWeb.Keyfleet.RouteCatalog

  @fleet_addr "0x1111111111111111111111111111111111111111"
  @spoof_addr "0x2222222222222222222222222222222222222222"
  @creator_addr "0x3333333333333333333333333333333333333333"
  @subscriber_addr "0x4444444444444444444444444444444444444444"
  @outsider_addr "0x5555555555555555555555555555555555555555"

  setup_all do
    started_repo? = ensure_test_repo!()
    started_pubsub? = ensure_pubsub!()

    on_exit(fn ->
      if started_repo? do
        try do
          if pid = Process.whereis(Regents.Repo), do: GenServer.stop(pid)
        catch
          :exit, _ -> :ok
        end
      end

      if started_pubsub? do
        try do
          if pid = Process.whereis(Regents.PubSub), do: Supervisor.stop(pid)
        catch
          :exit, _ -> :ok
        end
      end
    end)

    :ok
  end

  setup do
    Influencer.clear_cache()
    prev_verifier = Application.get_env(:regents, :influencer_verifier)
    prev_keys_reader = Application.get_env(:regents, :influencer_keys_reader)

    on_exit(fn ->
      Influencer.clear_cache()
      restore_env(:influencer_verifier, prev_verifier)
      restore_env(:influencer_keys_reader, prev_keys_reader)
    end)

    :ok
  end

  defp restore_env(key, nil), do: Application.delete_env(:regents, key)
  defp restore_env(key, val), do: Application.put_env(:regents, key, val)

  defp ensure_pubsub! do
    if Process.whereis(Regents.PubSub) do
      false
    else
      {:ok, _} =
        Supervisor.start_link([{Phoenix.PubSub, name: Regents.PubSub}], strategy: :one_for_one)

      true
    end
  end

  defp ensure_test_repo! do
    if Process.whereis(Regents.Repo) do
      migrate_keyfleet!()
      false
    else
      db_name = Elixir.System.get_env("REGENTS_INFLUENCER_TEST_DB", "regents_p4_influencer_test")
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

  defp abi_uint(n), do: "0x" <> (n |> Integer.to_string(16) |> String.pad_leading(64, "0"))
  defp abi_bool(true), do: abi_uint(1)
  defp abi_bool(false), do: abi_uint(0)

  defp abi_addr("0x" <> hex),
    do: "0x" <> String.duplicate("0", 24) <> String.downcase(hex)

  defp abi_string(str) do
    len = byte_size(str)
    pad = rem(32 - rem(len, 32), 32)
    padded = str <> :binary.copy(<<0>>, pad)

    "0x" <>
      Base.encode16(
        <<32::unsigned-big-256, len::unsigned-big-256, padded::binary>>,
        case: :lower
      )
  end

  defp abi_profile(name, desc, img) do
    pack = fn s ->
      len = byte_size(s)
      pad = rem(32 - rem(len, 32), 32)
      <<len::unsigned-big-256, s::binary, :binary.copy(<<0>>, pad)::binary>>
    end

    p_name = pack.(name)
    p_desc = pack.(desc)
    p_img = pack.(img)

    off_name = 96
    off_desc = off_name + byte_size(p_name)
    off_img = off_desc + byte_size(p_desc)

    body =
      <<32::unsigned-big-256, off_name::unsigned-big-256, off_desc::unsigned-big-256,
        off_img::unsigned-big-256, p_name::binary, p_desc::binary, p_img::binary>>

    "0x" <> Base.encode16(body, case: :lower)
  end

  describe "Base mainnet deterministic CREATE2 bindings" do
    test "pins exact Base 8453 factory address, bindings, salt, and 15,610-byte CREATE2 calldata" do
      assert Influencer.base_chain_id() == 8453
      assert Influencer.base_usdc() == "0x833589fcd6edb6e08f4c7c32d4f71b54bda02913"
      assert Influencer.base_regent_staking() == "0xb027dc261636e30cbc0fe25b2f8e1ed273354ab5"
      assert Influencer.create2_deployer() == "0x4e59b44847b379578588920ca78fbf26c0b4956c"

      assert Influencer.influencer_factory_salt() ==
               "0x1992de8ab239d148d1b6514602f517fd98f6b8d0a6fb931db12456a4e4b96f30"

      assert Influencer.base_influencer_factory() ==
               "0x63f298495a3ebdd5a1dec757cd16dd6e50640505"

      calldata = Influencer.create2_calldata()
      assert String.starts_with?(calldata, Influencer.influencer_factory_salt())
      # 0x prefix + 2 hex chars per byte * 15,610 bytes
      assert byte_size(calldata) == 2 + 15_610 * 2
    end
  end

  describe "on-chain RPC verification (anti-spoofing)" do
    test "verifies a genuine factory-deployed Influencer Fleet via Base RPC ABI decoding" do
      factory = Influencer.base_influencer_factory()

      rpc = fn
        ^factory, "0x6c2e5da5" <> _ -> {:ok, abi_bool(true)}
        @fleet_addr, "0x2dd31000" -> {:ok, abi_addr(factory)}
        @fleet_addr, "0x459570db" -> {:ok, abi_uint(7)}
        @fleet_addr, "0x02d05d3f" -> {:ok, abi_addr(@creator_addr)}
        @fleet_addr, "0xf86325ed" -> {:ok, abi_uint(1_500_000)}
        @fleet_addr, "0x67396c84" -> {:ok, abi_uint(12_000)}
        @fleet_addr, "0x631525c3" -> {:ok, abi_uint(4)}
        @fleet_addr, "0xab60636c" -> {:ok, abi_profile("Alpha Signal", "Live base swarm", "")}
        @fleet_addr, "0x839c0c1c" -> {:ok, abi_string("quant-lab")}
      end

      assert {:ok, verified} = Influencer.verify_deployed_fleet(@fleet_addr, rpc_caller: rpc)
      assert verified.influencer_address == @fleet_addr
      assert verified.influencer_factory_address == factory
      assert verified.influencer_id == 7
      assert verified.creator_address == @creator_addr
      assert verified.base_price == 1_500_000
      assert verified.quad_slope == 12_000
      assert verified.paid_supply == 4
      assert verified.name == "Alpha Signal"
      assert verified.description == "Live base swarm"
      assert verified.personal_fleet_slug == "quant-lab"
    end

    test "rejects spoofed contract addresses when factory reports isInfluencerFleet == false" do
      factory = Influencer.base_influencer_factory()

      rpc = fn
        ^factory, "0x6c2e5da5" <> _ -> {:ok, abi_bool(false)}
      end

      assert {:error, :not_factory_fleet} =
               Influencer.verify_deployed_fleet(@spoof_addr, rpc_caller: rpc)
    end

    test "rejects contract whose FACTORY() mismatches the pinned Base factory" do
      factory = Influencer.base_influencer_factory()

      rpc = fn
        ^factory, "0x6c2e5da5" <> _ -> {:ok, abi_bool(true)}
        @spoof_addr, "0x2dd31000" -> {:ok, abi_addr(@outsider_addr)}
      end

      assert {:error, :factory_mismatch} =
               Influencer.verify_deployed_fleet(@spoof_addr, rpc_caller: rpc)
    end

    test "returns :factory_not_deployed when factory eth_call returns empty 0x and caches factory_deployed?/1" do
      factory = Influencer.base_influencer_factory()

      empty_rpc = fn
        ^factory, "0x6c2e5da5" <> _ -> {:ok, "0x"}
      end

      assert {:error, :factory_not_deployed} =
               Influencer.verify_deployed_fleet(@fleet_addr, rpc_caller: empty_rpc)

      assert Influencer.error_message(:factory_not_deployed) =~ "not deployed on-chain yet"

      assert Influencer.factory_deployed?(
               skip_cache: true,
               code_reader: fn ^factory -> {:ok, "0x"} end
             ) ==
               false

      assert Influencer.factory_deployed?(
               skip_cache: true,
               code_reader: fn ^factory -> {:ok, "0x60806040"} end
             ) == true

      # Cached value returns true without invoking code_reader again.
      assert Influencer.factory_deployed?(code_reader: fn _ -> flunk("expected cache hit") end) ==
               true
    end
  end

  describe "DB registration, RouteCatalog, and Key holder / creator access" do
    test "registers verified Influencer Fleet, rejects spoofed address, and enforces Key access" do
      verifier = fn
        @fleet_addr ->
          {:ok,
           %{
             influencer_address: @fleet_addr,
             influencer_factory_address: Influencer.base_influencer_factory(),
             influencer_id: 42,
             creator_address: @creator_addr,
             base_price: 1_000_000,
             quad_slope: 10_000,
             paid_supply: 3,
             name: "Verified Quant Swarm",
             description: "Sovereign Base influencer fleet",
             image_link: "",
             personal_fleet_slug: "my-lab"
           }}

        _other ->
          {:error, :not_factory_fleet}
      end

      keys_reader = fn
        @fleet_addr, @subscriber_addr -> {:ok, 2}
        @fleet_addr, @creator_addr -> {:ok, 1}
        @fleet_addr, _other -> {:ok, 0}
      end

      Application.put_env(:regents, :influencer_keys_reader, keys_reader)

      in_rollback(fn ->
        assert {:error, :not_factory_fleet} =
                 Influencer.register_verified_fleet(@spoof_addr, verifier: verifier)

        assert {:ok, fleet} =
                 Influencer.register_verified_fleet(@fleet_addr, verifier: verifier)

        assert fleet.kind == :influencer
        assert fleet.preset == :influencer
        assert fleet.visibility == :public
        assert fleet.coming_soon == false
        assert fleet.influencer_address == @fleet_addr
        assert fleet.creator_address == @creator_addr
        assert fleet.influencer_id == 42
        assert fleet.influencer_base_price == 1_000_000
        assert fleet.influencer_quad_slope == 10_000
        assert is_nil(fleet.forked_from_fleet_id)
        assert fleet.card_label == "LEADER"
        assert Fleets.key_name(fleet.id, 1) == "LEADER—001"
        assert fleet.path == "/keyfleet/leader/#{fleet.slug}"

        # Idempotent re-registration returns the exact same fleet
        assert {:ok, same_fleet} =
                 Influencer.register_verified_fleet(@fleet_addr, verifier: verifier)

        assert same_fleet.id == fleet.id

        # Publicly resolvable via RouteCatalog & Fleets
        assert Fleets.get_leader_by_slug(fleet.slug).id == fleet.id
        assert Fleets.get_influencer_by_slug(fleet.slug).id == fleet.id
        assert Chain.fresh?(fleet.id)

        assert RouteCatalog.fetch!("/keyfleet/leader/:slug", %{"slug" => fleet.slug}).fleet_id ==
                 fleet.id

        assert %{slug: "general"} = Rooms.get_room!(fleet.id, "general", actor: nil)

        assert {:ok, %Regents.Keyfleet.Projects.Project{name: "general", state: :active, key: 1}} =
                 Regents.Keyfleet.Projects.open(fleet.id, "general")

        creator = %Human{human_account_id: 101, wallet_addresses: [@creator_addr]}
        subscriber = %Human{human_account_id: 102, wallet_addresses: [@subscriber_addr]}
        outsider = %Human{human_account_id: 103, wallet_addresses: [@outsider_addr]}

        # Creator holds Genesis Key #1 and full member standing (even if RPC fails)
        assert %{token_id: 1, wallet: @creator_addr} = Keys.identity(creator, fleet.id)
        assert [%{token_id: 1, ownership_epoch: 1}] = Keys.held_keys(creator, fleet.id)
        assert Access.member?(creator, fleet.id)
        assert Access.allowed?(creator, :write, :workspace, fleet.id)

        assert {:ok, 1} =
                 Influencer.onchain_keys_of(@fleet_addr, @creator_addr,
                   creator_address: @creator_addr,
                   keys_reader: fn _, _ -> {:error, :rpc_down} end
                 )

        # On-chain subscriber Key holder gets subscriber standing (>= 2)
        assert %{token_id: sub_tid, wallet: @subscriber_addr} =
                 Keys.identity(subscriber, fleet.id)

        assert sub_tid >= 2
        assert [%{token_id: ^sub_tid, ownership_epoch: 1}] = Keys.held_keys(subscriber, fleet.id)
        assert Access.member?(subscriber, fleet.id)
        assert Access.allowed?(subscriber, :write, :rooms, fleet.id)

        # Outsider is NOT a member, cannot access private workspace, but public can read general room
        assert is_nil(Keys.identity(outsider, fleet.id))
        assert [] = Keys.held_keys(outsider, fleet.id)
        refute Access.member?(outsider, fleet.id)
        refute Access.allowed?(outsider, :read, :workspace, fleet.id)
        assert Access.allowed?(outsider, :read, :general_room, fleet.id)
        assert Access.allowed?(nil, :read, :general_room, fleet.id)
      end)
    end

    test "ignores a caller-chosen slug unless the signed-in claimant is the on-chain creator" do
      verifier = fn
        @fleet_addr ->
          {:ok,
           %{
             influencer_address: @fleet_addr,
             influencer_factory_address: Influencer.base_influencer_factory(),
             influencer_id: 43,
             creator_address: @creator_addr,
             base_price: 1_000_000,
             quad_slope: 10_000,
             name: "Squat Target",
             personal_fleet_slug: ""
           }}
      end

      in_rollback(fn ->
        assert {:ok, squatted} =
                 Influencer.register_verified_fleet(@fleet_addr,
                   verifier: verifier,
                   slug: "regent-official",
                   forked_from_fleet_id: "someone-elses-lab",
                   claimant_wallets: [@outsider_addr]
                 )

        assert squatted.slug == "squat-target-43"
        assert is_nil(squatted.forked_from_fleet_id)
      end)

      in_rollback(fn ->
        assert {:ok, claimed} =
                 Influencer.register_verified_fleet(@fleet_addr,
                   verifier: verifier,
                   slug: "my-desk",
                   forked_from_fleet_id: "my-lab",
                   claimant_wallets: [@creator_addr]
                 )

        assert claimed.slug == "my-desk"
        assert is_nil(claimed.forked_from_fleet_id)

        # A creator who handed off creatorship on-chain (keysOf == 0) loses
        # Genesis Key standing; an unreachable RPC still floors the creator to 1.
        creator = %Human{human_account_id: 201, wallet_addresses: [@creator_addr]}
        Application.put_env(:regents, :influencer_keys_reader, fn _, _ -> {:ok, 0} end)
        assert is_nil(Keys.identity(creator, claimed.id))
        refute Access.member?(creator, claimed.id)

        Application.put_env(:regents, :influencer_keys_reader, fn _, _ -> {:error, :rpc_down} end)
        assert %{token_id: 1} = Keys.identity(creator, claimed.id)

        # Re-registering after an on-chain creator handoff syncs creator_address cleanly.
        handoff_verifier = fn
          @fleet_addr ->
            {:ok,
             %{
               influencer_address: @fleet_addr,
               influencer_factory_address: Influencer.base_influencer_factory(),
               influencer_id: 43,
               creator_address: @subscriber_addr,
               base_price: 1_000_000,
               quad_slope: 10_000,
               name: "Squat Target",
               personal_fleet_slug: ""
             }}
        end

        assert {:ok, synced} =
                 Influencer.register_verified_fleet(@fleet_addr, verifier: handoff_verifier)

        assert synced.id == claimed.id
        assert synced.creator_address == @subscriber_addr

        # Reserved route slugs and colliding vanity slugs are auto-disambiguated safely.
        second_addr = "0x9999999999999999999999999999999999999999"

        reserved_verifier = fn
          ^second_addr ->
            {:ok,
             %{
               influencer_address: second_addr,
               influencer_factory_address: Influencer.base_influencer_factory(),
               influencer_id: 44,
               creator_address: @creator_addr,
               base_price: 1_000_000,
               quad_slope: 10_000,
               name: "Prepare Desk",
               personal_fleet_slug: ""
             }}
        end

        assert {:ok, safe_reserved} =
                 Influencer.register_verified_fleet(second_addr,
                   verifier: reserved_verifier,
                   slug: "prepare-tx",
                   claimant_wallets: [@creator_addr]
                 )

        refute safe_reserved.slug == "prepare-tx"
        assert safe_reserved.slug == "prepare-tx-44"

        third_addr = "0x8888888888888888888888888888888888888888"

        collision_verifier = fn
          ^third_addr ->
            {:ok,
             %{
               influencer_address: third_addr,
               influencer_factory_address: Influencer.base_influencer_factory(),
               influencer_id: 45,
               creator_address: @creator_addr,
               base_price: 1_000_000,
               quad_slope: 10_000,
               name: "Collision Desk",
               personal_fleet_slug: ""
             }}
        end

        assert {:ok, disambiguated} =
                 Influencer.register_verified_fleet(third_addr,
                   verifier: collision_verifier,
                   slug: "my-desk",
                   claimant_wallets: [@creator_addr]
                 )

        assert disambiguated.slug == "my-desk-45"
      end)
    end

    test "assigns unique persistent subscriber Key numbers even for wallets colliding under phash2" do
      {wallet_a, wallet_b} = find_phash2_colliding_wallets()

      assert 2 + rem(:erlang.phash2(wallet_a), 999_998) ==
               2 + rem(:erlang.phash2(wallet_b), 999_998)

      verifier = fn
        @fleet_addr ->
          {:ok,
           %{
             influencer_address: @fleet_addr,
             influencer_factory_address: Influencer.base_influencer_factory(),
             influencer_id: 99,
             creator_address: @creator_addr,
             base_price: 1_000_000,
             quad_slope: 10_000,
             name: "Unique Keys Desk",
             personal_fleet_slug: ""
           }}
      end

      Application.put_env(:regents, :influencer_keys_reader, fn
        @fleet_addr, w when w in [@creator_addr, wallet_a, wallet_b] -> {:ok, 1}
        _, _ -> {:ok, 0}
      end)

      in_rollback(fn ->
        assert {:ok, fleet} =
                 Influencer.register_verified_fleet(@fleet_addr, verifier: verifier)

        sub_a = %Human{human_account_id: 301, wallet_addresses: [wallet_a]}
        sub_b = %Human{human_account_id: 302, wallet_addresses: [wallet_b]}

        assert %{token_id: 2, wallet: ^wallet_a} = Keys.identity(sub_a, fleet.id)
        assert %{token_id: 3, wallet: ^wallet_b} = Keys.identity(sub_b, fleet.id)

        # Stable across repeated reads
        assert %{token_id: 2, wallet: ^wallet_a} = Keys.identity(sub_a, fleet.id)
        assert %{token_id: 3, wallet: ^wallet_b} = Keys.identity(sub_b, fleet.id)
        assert [%{token_id: 2, wallet: ^wallet_a}] = Keys.held_keys(sub_a, fleet.id)
        assert [%{token_id: 3, wallet: ^wallet_b}] = Keys.held_keys(sub_b, fleet.id)

        # IssuedKey permits Genesis Key #1 and allocated subscriber Keys #2, #3, and rejects unissued #4
        for tid <- [1, 2, 3] do
          cs =
            Ash.Changeset.for_create(
              Regents.Keyfleet.Rooms.Mute,
              :mute,
              %{fleet_id: fleet.id, token_id: tid},
              actor: sub_a
            )

          assert :ok == Regents.Keyfleet.Rooms.Validations.IssuedKey.validate(cs, [], %{})
        end

        unissued =
          Ash.Changeset.for_create(
            Regents.Keyfleet.Rooms.Mute,
            :mute,
            %{fleet_id: fleet.id, token_id: 4},
            actor: sub_a
          )

        assert {:error, _} =
                 Regents.Keyfleet.Rooms.Validations.IssuedKey.validate(unissued, [], %{})

        # Database unique index forbids assigning Key #2 to another wallet
        Regents.Repo.query!("SAVEPOINT dup_token")

        dup_res =
          Regents.Repo.query(
            "INSERT INTO keyfleet_app.influencer_subscriber_keys (fleet_id, wallet, token_id) VALUES ($1, $2, $3)",
            [fleet.id, @outsider_addr, 2]
          )

        Regents.Repo.query!("ROLLBACK TO SAVEPOINT dup_token")

        assert {:error,
                %Postgrex.Error{
                  postgres: %{
                    code: :unique_violation,
                    constraint: "influencer_subscriber_keys_unique_token_index"
                  }
                }} = dup_res
      end)
    end
  end

  defp find_phash2_colliding_wallets do
    Enum.reduce_while(1..20_000, %{}, fn i, seen ->
      wallet =
        "0x" <> (i |> Integer.to_string(16) |> String.downcase() |> String.pad_leading(40, "0"))

      bucket = rem(:erlang.phash2(wallet), 999_998)

      case Map.fetch(seen, bucket) do
        {:ok, prior} -> {:halt, {prior, wallet}}
        :error -> {:cont, Map.put(seen, bucket, wallet)}
      end
    end)
  end
end
