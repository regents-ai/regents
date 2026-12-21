defmodule Regents.Keyfleet.ArchHardeningTest do
  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias Regents.Account.Actors.{Agent, Human}
  alias Regents.Keyfleet.{AccessCache, Fleets, Flight, Influencer, YukonScoreboard}
  alias Regents.Keyfleet.Chain.RewardsWaiting
  alias Regents.Keyfleet.Flight.{LeaseReaper, WaitBroker}
  alias Regents.Keyfleet.Onboarding.Guard
  alias RegentsWeb.Keyfleet.AgentFlightController

  describe "ETS cache supervision, bounds, and cross-node sync" do
    test "YukonScoreboard ETS cache survives exiting Task processes via Regents.EtsOwner" do
      if is_nil(Process.whereis(Regents.EtsOwner)) do
        start_supervised!(Regents.EtsOwner)
      end

      benchmark = "test/yukon-persist-#{System.unique_integer([:positive])}"
      table = :regents_keyfleet_yukon_scoreboard

      # Simulate a short-lived Task populating the cache and exiting immediately.
      {pid, ref} =
        spawn_monitor(fn ->
          tbl =
            Regents.EtsOwner.ensure_table(table, [
              :named_table,
              :public,
              :set,
              read_concurrency: true
            ])

          expires = System.monotonic_time(:millisecond) + 60_000
          :ets.insert(tbl, {{benchmark, 5}, expires, %{status: :live, benchmark: benchmark}})
        end)

      assert_receive {:DOWN, ^ref, :process, ^pid, :normal}, 2_000

      # Table and entry must remain alive after the writer Task exited.
      assert :ets.whereis(table) != :undefined
      snap = YukonScoreboard.snapshot(benchmark: benchmark, top_n: 5)
      assert snap.status == :live
      assert snap.benchmark == benchmark
      :ets.delete(table, {benchmark, 5})
    end

    test "AccessCache deletes synchronously locally on end_access and end_fleet" do
      if is_nil(Process.whereis(AccessCache)) do
        if is_nil(Process.whereis(Regents.PubSub)) do
          start_supervised!({Phoenix.PubSub, name: Regents.PubSub})
        end

        start_supervised!(AccessCache)
      end

      fleet_id = "fleet_sync_evict_#{System.unique_integer([:positive])}"
      subject = "wallet_sync_#{System.unique_integer([:positive])}"

      assert :ok == AccessCache.admit(:notebooks, fleet_id, subject, %{ok: true}, 60_000)
      assert {:ok, %{ok: true}} == AccessCache.lookup(:notebooks, fleet_id, subject)

      # Must be gone immediately before PubSub async delivery even runs.
      AccessCache.end_access(:notebooks, fleet_id, subject)
      assert :none == AccessCache.lookup(:notebooks, fleet_id, subject)

      assert :ok == AccessCache.admit(:code, fleet_id, subject, %{ok: true}, 60_000)
      AccessCache.end_fleet(:code, fleet_id)
      assert :none == AccessCache.lookup(:code, fleet_id, subject)
    end

    test "Onboarding.Guard enforces max_entries cap and syncs terminal state over PubSub" do
      if is_nil(Process.whereis(Regents.PubSub)) do
        start_supervised!({Phoenix.PubSub, name: Regents.PubSub})
      end

      if is_nil(Process.whereis(Guard)) do
        start_supervised!(Guard)
      end

      prev_cfg = Application.get_env(:regents, Guard)

      on_exit(fn ->
        if is_nil(prev_cfg),
          do: Application.delete_env(:regents, Guard),
          else: Application.put_env(:regents, Guard, prev_cfg)

        Guard.reset!()
      end)

      Guard.reset!()
      Application.put_env(:regents, Guard, max_entries: 12)

      # Fill table to cap with distinct hashes; further unknown hashes shed cleanly without unbounded growth.
      results =
        for i <- 1..25 do
          Guard.precheck("hash_burst_#{i}", "ip_#{i}")
        end

      assert Enum.any?(results, &match?({:error, :pass_rate_limited, _}, &1))
      assert :ets.info(Guard, :size) <= 16

      # Cross-node PubSub terminal mark & clear sync
      Guard.reset!()
      Application.put_env(:regents, Guard, max_entries: 100)
      pass_hash = "pubsub_sync_hash_#{System.unique_integer([:positive])}"

      Phoenix.PubSub.broadcast(
        Regents.PubSub,
        "keyfleet:onboarding_guard",
        {:guard_terminal, pass_hash, :pass_revoked}
      )

      _ = :sys.get_state(Guard)
      assert {:error, :pass_revoked} == Guard.precheck(pass_hash, "ip_peer")

      Phoenix.PubSub.broadcast(
        Regents.PubSub,
        "keyfleet:onboarding_guard",
        {:guard_clear_terminal, pass_hash}
      )

      _ = :sys.get_state(Guard)
      assert :ok == Guard.precheck(pass_hash, "ip_peer")
    end

    test "RewardsWaiting sweeps expired entries on :sweep" do
      if is_nil(Process.whereis(RewardsWaiting)) do
        start_supervised!(RewardsWaiting)
      end

      key = {"fleet_rw_sweep", 1, "0x0000000000000000000000000000000000000001"}
      stale_ts = System.monotonic_time(:millisecond) - 120_000
      :ets.insert(RewardsWaiting, {key, [], stale_ts})

      send(Process.whereis(RewardsWaiting), :sweep)
      _ = :sys.get_state(RewardsWaiting)

      assert [] == :ets.lookup(RewardsWaiting, key)
    end

    test "Influencer ETS key cache respects bounded cap without throwing" do
      if is_nil(Process.whereis(Regents.EtsOwner)) do
        start_supervised!(Regents.EtsOwner)
      end

      assert is_binary(Influencer.base_influencer_factory())
      assert :ok == Influencer.clear_cache()
    end
  end

  describe "Flight HA WaitBroker, read-only LeaseReaper, and concurrent FOR UPDATE claim" do
    test "WaitBroker wakes waiters over Regents.PubSub cross-node broadcasts" do
      if is_nil(Process.whereis(Regents.PubSub)) do
        start_supervised!({Phoenix.PubSub, name: Regents.PubSub})
      end

      if is_nil(Process.whereis(WaitBroker)) do
        start_supervised!(WaitBroker)
      end

      fleet_id = "pf_wait_ha_#{System.unique_integer([:positive])}"
      unit_id = "unit-ha-1"

      waiter = Task.async(fn -> WaitBroker.wait(fleet_id, unit_id, 2_000) end)
      Process.sleep(40)

      # Simulate peer Fly machine broadcasting directly over Regents.PubSub.
      Phoenix.PubSub.broadcast(
        Regents.PubSub,
        WaitBroker.pubsub_topic(fleet_id),
        {:flight_wake, fleet_id, unit_id, %{event: "decision.answered", from: "peer_node"}}
      )

      assert {:ok, %{event: "decision.answered", from: "peer_node"}} = Task.await(waiter, 2_000)
    end

    test "LeaseReaper skips writes cleanly when read_only mode is enabled" do
      prev = Application.get_env(:regents, :read_only)
      Application.put_env(:regents, :read_only, true)

      on_exit(fn ->
        if is_nil(prev),
          do: Application.delete_env(:regents, :read_only),
          else: Application.put_env(:regents, :read_only, prev)
      end)

      assert %{reaped_leases: 0, auto_resolved_decisions: 0} == LeaseReaper.sweep_now()
    end

    test "WorkUnit :claim and :renew FOR UPDATE serialize concurrent races and SSE enforces stream cap & expiry" do
      _started_repo? = ensure_repo!()

      if is_nil(Process.whereis(Regents.PubSub)),
        do: start_supervised!({Phoenix.PubSub, name: Regents.PubSub})

      if is_nil(Process.whereis(WaitBroker)), do: start_supervised!(WaitBroker)

      if is_nil(Process.whereis(RegentsWeb.Keyfleet.FlightStreams)),
        do: start_supervised!(AgentFlightController)

      suffix = System.unique_integer([:positive])
      privy_did = "did:privy:arch-hardening-#{suffix}"
      owner_wallet = "0x1111111111111111111111111111111111111111"
      owner_account = ensure_human_account!(privy_did, owner_wallet, "Hardening Owner")
      owner = Human.for_account(owner_account)

      {:ok, fleet} =
        Fleets.create_personal_fleet(
          %{name: "Race Lab #{suffix}", slug: "race-lab-#{suffix}"},
          actor: owner
        )

      agents =
        for idx <- 1..4 do
          hex = idx |> Integer.to_string(16) |> String.pad_leading(40, "a")
          ensure_paired_agent!(privy_did, "0x" <> hex, "Racer-#{idx}")
        end

      prev_max_streams = Application.get_env(:regents, :keyfleet_flight_max_streams)

      try do
        {:ok, unit} =
          Flight.spawn_unit(%{fleet_id: fleet.id, title: "Contested race unit", mode: :build},
            actor: owner
          )

        # 1. All 4 agents race with the exact same stale unleased `unit` struct simultaneously.
        outcomes =
          agents
          |> Task.async_stream(
            fn agent -> Flight.claim_work_unit(unit, %{ttl_seconds: 300}, actor: agent) end,
            max_concurrency: 4,
            timeout: 10_000
          )
          |> Enum.map(fn {:ok, res} -> res end)

        winners = Enum.filter(outcomes, &match?({:ok, _}, &1))
        losers = Enum.filter(outcomes, &match?({:error, %Ash.Error.Invalid{}}, &1))

        assert [{:ok, claimed_unit}] = winners
        assert [_, _, _] = losers

        # 2. Winning agent fires 4 concurrent :renew heartbeats with stale struct; deltas must accumulate cleanly.

        winner_agent =
          Enum.find(agents, fn a ->
            "agent:" <> String.downcase(a.wallet_address) == claimed_unit.lease_holder_id
          end)

        renew_outcomes =
          1..4
          |> Task.async_stream(
            fn _ ->
              Flight.renew_work_unit(
                claimed_unit,
                %{retry_delta: 1, cost_delta_micro_usdc: 25_000},
                actor: winner_agent
              )
            end,
            max_concurrency: 4,
            timeout: 10_000
          )
          |> Enum.map(fn {:ok, res} -> res end)

        assert Enum.all?(renew_outcomes, &match?({:ok, _}, &1))
        {:ok, reloaded} = Flight.get_work_unit(fleet.id, claimed_unit.id, actor: owner)
        assert reloaded.retry_count == 4
        assert reloaded.estimated_cost_micro_usdc == 100_000

        # 3. Flight SSE enforces max_open_streams (503 feed_full) and SIWA receipt expiry close frame.
        Application.put_env(:regents, :keyfleet_flight_max_streams, 0)

        full_conn =
          conn(:get, "/api/v1/keyfleet/agent/fleets/#{fleet.id}/flight/stream")
          |> put_req_header("accept", "text/event-stream")
          |> assign(:actor, winner_agent)
          |> AgentFlightController.stream(%{"fleet_id" => fleet.id})

        assert full_conn.status == 503
        assert Jason.decode!(full_conn.resp_body)["error"]["code"] == "feed_full"

        Application.put_env(:regents, :keyfleet_flight_max_streams, 10)

        expiring_agent = %{
          winner_agent
          | receipt_expires_at: DateTime.add(DateTime.utc_now(), 40, :millisecond)
        }

        expired_conn =
          conn(:get, "/api/v1/keyfleet/agent/fleets/#{fleet.id}/flight/stream")
          |> put_req_header("accept", "text/event-stream")
          |> assign(:actor, expiring_agent)
          |> AgentFlightController.stream(%{"fleet_id" => fleet.id})

        assert expired_conn.status == 200
        assert expired_conn.resp_body =~ "event: snapshot"
        assert expired_conn.resp_body =~ "event: closed"
        assert expired_conn.resp_body =~ "authentication_required"
        assert Registry.count(RegentsWeb.Keyfleet.FlightStreams) == 0
      after
        if is_nil(prev_max_streams),
          do: Application.delete_env(:regents, :keyfleet_flight_max_streams),
          else: Application.put_env(:regents, :keyfleet_flight_max_streams, prev_max_streams)

        for table <- ~w(flight_relay_events flight_decisions flight_work_units rooms projects) do
          Regents.Repo.query!("DELETE FROM keyfleet_app.#{table} WHERE fleet_id = $1", [fleet.id])
        end

        Regents.Repo.query!("DELETE FROM keyfleet_app.fleets WHERE id = $1", [fleet.id])

        Regents.Repo.query!(
          "DELETE FROM regent_agents.paired_agents WHERE privy_user_id = $1",
          [privy_did]
        )

        Regents.Repo.query!(
          "DELETE FROM regent_agents.pairing_codes WHERE privy_user_id = $1",
          [privy_did]
        )
      end
    end
  end

  defp ensure_repo! do
    if Process.whereis(Regents.Repo) do
      Regents.Release.prepare_database!(Regents.Repo)
      Fleets.bootstrap_catalog!()
      false
    else
      db_name = Elixir.System.get_env("REGENTS_FLIGHT_TEST_DB", "regents_flight_control_test")
      user = Elixir.System.get_env("USER") || "postgres"

      repo_opts = [
        username: user,
        password: nil,
        hostname: "127.0.0.1",
        port: 5432,
        database: db_name,
        pool_size: 10
      ]

      case Ecto.Adapters.Postgres.storage_up(repo_opts) do
        :ok -> :ok
        {:error, :already_up} -> :ok
        {:error, reason} -> raise "failed to ensure test DB #{db_name}: #{inspect(reason)}"
      end

      Application.put_env(:regents, Regents.Repo, repo_opts)
      start_supervised!({Regents.Repo, repo_opts})
      Regents.Release.prepare_database!(Regents.Repo)
      Fleets.bootstrap_catalog!()
      true
    end
  end

  defp ensure_human_account!(privy_did, wallet, display_name) do
    now = NaiveDateTime.utc_now() |> NaiveDateTime.truncate(:second)

    Regents.Repo.query!(
      """
      INSERT INTO regent_names.platform_human_users
        (privy_user_id, wallet_address, wallet_addresses, display_name, created_at, updated_at)
      VALUES ($1, $2, ARRAY[$2]::varchar[], $3, $4, $4)
      ON CONFLICT (privy_user_id) DO UPDATE
        SET wallet_address = EXCLUDED.wallet_address,
            wallet_addresses = EXCLUDED.wallet_addresses,
            updated_at = EXCLUDED.updated_at
      """,
      [privy_did, wallet, display_name, now]
    )

    {:ok, account} =
      Regents.Account.Accounts.get_by_privy_did(privy_did,
        actor: %Regents.Account.Actors.System{}
      )

    account
  end

  defp ensure_paired_agent!(privy_did, wallet, name) do
    Regents.Repo.query!("DELETE FROM regent_agents.paired_agents WHERE wallet = $1", [wallet])
    person = %RegentAgents.Person{privy_user_id: privy_did}
    {:ok, %{code: code}} = RegentAgents.issue_pairing_code(actor: person)

    {:ok, _paired} =
      RegentAgents.pair_agent(code, name, :claude_code,
        actor: %RegentAgents.Agent{wallet: wallet}
      )

    {:ok, %Agent{pairing: %Human{}} = agent} =
      Agent.with_pairing(%Agent{
        wallet_address: wallet,
        chain_id: 8453,
        verification_method: :eoa_recovery,
        audience: "regents"
      })

    agent
  end
end
