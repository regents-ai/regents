defmodule Regents.A2A.Supervisor do
  @moduledoc """
  Supervises A2A v1.0 background execution (`Regents.A2A.TaskSupervisor`) and
  ETS task TTL eviction (`Regents.A2A.TaskReaper`).
  """

  use Supervisor

  def start_link(opts \\ []) do
    Supervisor.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @impl true
  def init(_opts) do
    children = [
      Regents.A2A.TaskLock,
      {Task.Supervisor, name: Regents.A2A.TaskSupervisor},
      Regents.A2A.TaskReaper
    ]

    Supervisor.init(children, strategy: :one_for_one)
  end
end
