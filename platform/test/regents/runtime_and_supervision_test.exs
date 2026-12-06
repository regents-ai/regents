defmodule Regents.RuntimeAndSupervisionTest do
  use ExUnit.Case, async: true

  alias Regents.Runtime

  test "Regents.Supervisor runs with :rest_for_one core spine and fault-isolated sub-supervisors" do
    assert Runtime.process_started?(Regents.Supervisor)
    assert Runtime.process_started?(Regents.SupportSupervisor)
    assert Runtime.process_started?(Regents.ProductsSupervisor)

    # :supervisor internal state record: {:state, name, strategy, ...}
    state = :sys.get_state(Regents.Supervisor)
    assert elem(state, 2) == :rest_for_one

    support_state = :sys.get_state(Regents.SupportSupervisor)
    assert elem(support_state, 2) == :one_for_one

    products_state = :sys.get_state(Regents.ProductsSupervisor)
    assert elem(products_state, 2) == :one_for_one

    # Supervisor.which_children/1 returns children newest-first, so reverse for startup order.
    startup_ids =
      Regents.Supervisor
      |> Supervisor.which_children()
      |> Enum.reverse()
      |> Enum.map(&elem(&1, 0))

    expected_order = [
      :regents_prometheus,
      Regents.EtsOwner,
      Regents.TaskSupervisor,
      Phoenix.PubSub.Supervisor,
      Regents.ProductActivity,
      Regents.SharedReading,
      Regents.SupportSupervisor,
      Regents.ProductsSupervisor,
      RegentsWeb.Endpoint
    ]

    indices =
      Enum.map(expected_order, fn id ->
        index = Enum.find_index(startup_ids, &(&1 == id))
        assert is_integer(index), "expected #{inspect(id)} in #{inspect(startup_ids)}"
        index
      end)

    assert indices == Enum.sort(indices)

    product_ids =
      Regents.ProductsSupervisor
      |> Supervisor.which_children()
      |> Enum.map(&elem(&1, 0))

    for id <- [
          Regents.Keyfleet.RootSupervisor,
          Regents.Autolaunch.RootSupervisor,
          Regents.Patchbay.RootSupervisor,
          Regents.Techtree.RootSupervisor,
          Regents.A2A.Supervisor
        ] do
      assert id in product_ids
    end
  end

  test "Regents.Runtime checks started processes and safely wraps PubSub operations" do
    assert Runtime.pubsub_started?()
    assert Runtime.rate_limiter_started?()
    assert Runtime.process_started?(Regents.EtsOwner)
    assert is_pid(Runtime.whereis(Regents.EtsOwner))

    refute Runtime.process_started?(:regents_nonexistent_test_process)
    assert Runtime.whereis(:regents_nonexistent_test_process) == nil

    topic = "runtime_test:#{System.unique_integer([:positive])}"
    assert :ok = Runtime.subscribe(topic)
    assert :ok = Runtime.broadcast(topic, :ping)
    assert_receive :ping

    assert :ok = Runtime.local_broadcast(topic, :local_ping)
    assert_receive :local_ping
  end
end
