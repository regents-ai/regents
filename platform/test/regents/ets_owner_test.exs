defmodule Regents.EtsOwnerTest do
  use ExUnit.Case, async: false

  alias Regents.EtsOwner

  test "tables created from ephemeral processes survive after the caller exits" do
    table = :ets_owner_ephemeral_test
    on_exit(fn -> if :ets.whereis(table) != :undefined, do: :ets.delete(table) end)

    {pid, ref} =
      spawn_monitor(fn ->
        tid = EtsOwner.ensure_table(table)
        :ets.insert(tid, {:key, :persisted})
      end)

    assert_receive {:DOWN, ^ref, :process, ^pid, :normal}, 1_000
    assert :ets.whereis(table) != :undefined
    assert :ets.info(table, :owner) == Process.whereis(EtsOwner)
    assert [{:key, :persisted}] == :ets.lookup(table, :key)
  end

  test "concurrent ensure_table calls converge on one supervised table" do
    table = :ets_owner_concurrent_test
    on_exit(fn -> if :ets.whereis(table) != :undefined, do: :ets.delete(table) end)

    tids =
      1..12
      |> Task.async_stream(fn _ -> EtsOwner.ensure_table(table) end, max_concurrency: 12)
      |> Enum.map(fn {:ok, tid} -> tid end)

    assert length(Enum.uniq(tids)) == 1
    assert :ets.info(table, :owner) == Process.whereis(EtsOwner)
  end

  test "Techtree PostMath registry ETS table is owned by Regents.EtsOwner" do
    {pid, ref} =
      spawn_monitor(fn ->
        Regents.Techtree.PostMath.Registry.ensure_table()
      end)

    assert_receive {:DOWN, ^ref, :process, ^pid, :normal}, 1_000
    assert :ets.info(:techtree_formal_proof_registry, :owner) == Process.whereis(EtsOwner)
  end
end
