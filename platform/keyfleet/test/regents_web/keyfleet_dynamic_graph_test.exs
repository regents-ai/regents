defmodule RegentsWeb.KeyfleetDynamicGraphTest do
  use ExUnit.Case, async: false

  alias Regents.Keyfleet.Graph
  alias Regents.Keyfleet.Graph.{Processes, Projector, Projectors, Writer}

  @moduletag :capture_log
  @tag :tmp_dir
  test "concurrent first use starts one writer and projector with the supervisor's options", %{
    tmp_dir: data_dir
  } do
    start_supervised!({Registry, keys: :unique, name: Processes})

    start_supervised!(
      {Graph.Supervisor, fleets: [], python: "/bin/false", data_dir: data_dir, starting_goals: []}
    )

    start_supervised!({Projectors, fleets: [], catch_up_interval: 60_000})

    fleet_id = "trading_alpha"

    for result <- Task.async_stream(1..8, fn _ -> Graph.Supervisor.ensure_started(fleet_id) end),
        do: assert(result == {:ok, :ok})

    assert [{writer, _}] = Registry.lookup(Processes, {Writer, fleet_id})
    assert [{projector, _}] = Registry.lookup(Processes, {Projector, fleet_id})
    assert :sys.get_state(writer).data_dir == data_dir
    assert :sys.get_state(projector).interval == 60_000
    assert :ok = Projectors.ensure_started(fleet_id)
    assert Registry.lookup(Processes, {Projector, fleet_id}) == [{projector, nil}]
    assert %{active: 1} = DynamicSupervisor.count_children(Graph.Supervisor.Dynamic)
    assert %{active: 1} = DynamicSupervisor.count_children(Projectors.Dynamic)
    assert {:error, :unavailable} = Graph.Supervisor.ensure_started("pf_unknown")
    assert [] == Registry.lookup(Processes, {Writer, "pf_unknown"})
  end
end
