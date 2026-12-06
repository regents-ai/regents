defmodule Regents.BoundedTaskTest do
  use ExUnit.Case, async: true

  alias Regents.BoundedTask

  test "run/2 returns {:ok, result} for normal work" do
    assert {:ok, 42} == BoundedTask.run(fn -> 21 * 2 end, 1_000)
  end

  test "run/2 isolates exceptions without crashing or killing the caller" do
    assert {:exit, {%RuntimeError{message: "boom"}, _stack}} =
             BoundedTask.run(fn -> raise "boom" end, 1_000)

    assert Process.alive?(self())
    refute_receive _, 20
  end

  test "run/2 kills hung work on timeout and returns :timeout" do
    parent = self()

    assert :timeout ==
             BoundedTask.run(
               fn ->
                 send(parent, {:worker_pid, self()})
                 Process.sleep(:infinity)
               end,
               30
             )

    assert_receive {:worker_pid, worker_pid}, 1_000
    Process.sleep(10)
    refute Process.alive?(worker_pid)
    refute_receive _, 20
  end

  test "start/1 + cancel/1 kills running work and leaves no stray messages" do
    parent = self()

    handle =
      BoundedTask.start(fn ->
        send(parent, {:cancel_pid, self()})
        Process.sleep(:infinity)
      end)

    assert_receive {:cancel_pid, worker_pid}, 1_000
    assert :ok == BoundedTask.cancel(handle)
    Process.sleep(10)
    refute Process.alive?(worker_pid)
    refute_receive _, 20
  end

  test "async_stream/3 isolates crashing items without killing the caller" do
    results =
      [1, :crash, 3]
      |> BoundedTask.async_stream(
        fn
          :crash -> raise "item boom"
          n -> n * 10
        end,
        max_concurrency: 3,
        ordered: true,
        timeout: 1_000,
        on_timeout: :kill_task
      )
      |> Enum.to_list()

    assert [{:ok, 10}, {:exit, {%RuntimeError{message: "item boom"}, _}}, {:ok, 30}] = results
  end
end
