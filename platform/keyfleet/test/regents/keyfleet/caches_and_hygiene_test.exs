defmodule Regents.Keyfleet.CachesAndHygieneTest do
  use ExUnit.Case, async: false

  alias Regents.Keyfleet.AccessCache
  alias Regents.Keyfleet.Fleets.Cache, as: FleetsCache

  test "AccessCache sweeps expired entries on :sweep" do
    key_subject = "sweep-test-#{System.unique_integer([:positive])}"
    assert :ok == AccessCache.admit(:code, "fleet_sweep_test", key_subject, %{ok: true}, 1)
    Process.sleep(10)

    send(Process.whereis(AccessCache), :sweep)
    # Synchronize via :sys.get_state so the GenServer has finished handling :sweep
    _ = :sys.get_state(AccessCache)

    assert [] == :ets.lookup(AccessCache, {:code, "fleet_sweep_test", key_subject})
    assert :none == AccessCache.lookup(:code, "fleet_sweep_test", key_subject)
  end

  test "Fleets.Cache coalesces concurrent misses into a single loader call" do
    prev_ttl = Application.get_env(:regents, :fleets_cache_ttl_ms)
    Application.put_env(:regents, :fleets_cache_ttl_ms, 5_000)
    FleetsCache.invalidate_all()

    on_exit(fn ->
      FleetsCache.invalidate_all()

      if is_nil(prev_ttl),
        do: Application.delete_env(:regents, :fleets_cache_ttl_ms),
        else: Application.put_env(:regents, :fleets_cache_ttl_ms, prev_ttl)
    end)

    counter = :counters.new(1, [])
    fleet_id = "fleet_coalesce_#{System.unique_integer([:positive])}"
    fake_fleet = %Regents.Keyfleet.Fleets.Fleet{id: fleet_id}

    results =
      1..8
      |> Task.async_stream(
        fn _ ->
          FleetsCache.fetch_fleet(fleet_id, fn ->
            :counters.add(counter, 1, 1)
            Process.sleep(40)
            fake_fleet
          end)
        end,
        max_concurrency: 8
      )
      |> Enum.map(fn {:ok, val} -> val end)

    assert Enum.all?(results, &(&1.id == fleet_id))
    assert :counters.get(counter, 1) == 1
  end

  test "Keyfleet Oban workers declare unique constraints" do
    workers = [
      Regents.Keyfleet.Code.Sent,
      Regents.Keyfleet.Notebooks.DailyBackup,
      Regents.Keyfleet.Notebooks.Reconcile,
      Regents.Keyfleet.Notebooks.RunPagePruner,
      Regents.Keyfleet.Atlas.ReadHubs,
      Regents.Keyfleet.Chain.Watch,
      Regents.Keyfleet.Keys.DeckEndCheck,
      Regents.Keyfleet.Keys.PresenceTimer,
      Regents.Keyfleet.Seasons.Turns,
      Regents.Keyfleet.Usage.Count
    ]

    for worker <- workers do
      opts = worker.__opts__()
      assert Keyword.has_key?(opts, :unique), "expected #{inspect(worker)} to configure :unique"
    end
  end
end
