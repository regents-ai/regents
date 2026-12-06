defmodule Regents.Keyfleet.Graph.Supervisor do
  @moduledoc """
  Runs one graph writer per catalog fleet.

  A writer replaces its own failed host with backoff and never exits because a
  host failed, so one fleet's failing host leaves the other fleets alone. The
  writers share a `one_for_one` supervisor.

  Every level restarts what it runs, so a burst of writer crashes can never
  leave the graph stopped while the site keeps serving. The writers'
  supervisor allows three restarts per fleet in five seconds, which lets one
  fleet's writer crash a few times without touching the others; past that
  this supervisor restarts all the writers, past its own limit the
  application restarts the whole graph, and a crash loop that outlasts even
  that stops the application, so the machine restarts with it. While a level
  restarts, graph requests answer `{:error, :unavailable}`.

  Options default to the `:graph` application environment: `:data_dir` holds
  one SQLite file per fleet, `:python` is the graph host's interpreter,
  `:hello_timeout` and `:reply_timeout` are how long a writer waits for a new
  host to answer and for a reply, `:check_timeout` is how long a write's
  ownership check may spend reading, and `:restart_min` and `:restart_max` bound
  the delay before a failed host is replaced. `:fleets` defaults to the fixed
  catalog, and `:starting_goals`, the goals every workspace starts with, to
  `Regents.Keyfleet.GoalIdeas.starting_goals/0`.
  """
  use Supervisor

  alias Regents.Keyfleet.Fleets
  alias Regents.Keyfleet.Graph.{Processes, Projectors, Writer}

  @writer_opts [
    :data_dir,
    :python,
    :hello_timeout,
    :reply_timeout,
    :check_timeout,
    :restart_min,
    :restart_max,
    :starting_goals
  ]

  def start_link(opts \\ []) do
    Supervisor.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc "Starts the writer and projector for a known fleet, including fleets created after boot."
  def ensure_started(fleet_id) do
    with :ok <- ensure_worker(__MODULE__.Dynamic, Writer, fleet_id),
         do: Projectors.ensure_started(fleet_id)
  end

  @doc false
  def ensure_worker(supervisor, worker, fleet_id) do
    cond do
      not Regents.Runtime.process_started?(Processes) -> {:error, :unavailable}
      Registry.lookup(Processes, {worker, fleet_id}) != [] -> :ok
      not Regents.Runtime.process_started?(supervisor) -> {:error, :unavailable}
      not Fleets.known?(fleet_id) -> {:error, :unavailable}
      true -> start_worker(supervisor, worker, fleet_id)
    end
  end

  defp start_worker(supervisor, worker, fleet_id) do
    child = %{id: {worker, fleet_id}, start: {__MODULE__, :start_fleet, [worker, fleet_id]}}

    case DynamicSupervisor.start_child(supervisor, child) do
      {:ok, _pid} -> :ok
      {:error, {:already_started, _pid}} -> :ok
      {:error, _reason} -> {:error, :unavailable}
    end
  catch
    :exit, {:noproc, _call} -> {:error, :unavailable}
    :exit, {:shutdown, _call} -> {:error, :unavailable}
  end

  @doc false
  def start_fleet(opts, boot_fleets, worker, fleet_id) do
    if fleet_id in boot_fleets,
      do: {:error, :boot_child_restarting},
      else: worker.start_link([{:fleet_id, fleet_id} | opts])
  end

  @impl true
  def init(opts) do
    opts =
      :regents
      |> Application.fetch_env!(:keyfleet_graph)
      |> Keyword.merge(opts)
      |> Keyword.put_new_lazy(:starting_goals, &Regents.Keyfleet.GoalIdeas.starting_goals/0)

    writer_opts = Keyword.take(opts, @writer_opts)

    boot_fleets = Keyword.get_lazy(opts, :fleets, &Regents.Keyfleet.Fleets.catalog_ids/0)
    writers = Enum.map(boot_fleets, &{Writer, [{:fleet_id, &1} | writer_opts]})

    Supervisor.init(
      [
        {DynamicSupervisor,
         name: __MODULE__.Dynamic,
         strategy: :one_for_one,
         extra_arguments: [writer_opts, boot_fleets]},
        %{
          id: :writers,
          type: :supervisor,
          start: {Supervisor, :start_link, [writers, writers_options(writers)]}
        }
      ],
      strategy: :one_for_one
    )
  end

  # Three restarts per fleet in five seconds; see the moduledoc.
  defp writers_options(writers),
    do: [strategy: :one_for_one, max_restarts: 3 * length(writers), max_seconds: 5]
end
