defmodule Regents.BoundedTask do
  @moduledoc """
  Unlinked, time-bounded tasks supervised by `Regents.TaskSupervisor`.

  Unlike `Task.async/1`, which links the child process to the caller and kills
  the caller immediately if the work raises before `Task.yield/2` times out,
  `BoundedTask` isolates failures via `Task.Supervisor.async_nolink/2` (and an
  unlinked `spawn_monitor` fallback when `Regents.TaskSupervisor` is not started,
  such as in standalone Mix tasks or `--no-start` unit tests).
  """

  @supervisor Regents.TaskSupervisor

  @enforce_keys [:kind, :ref]
  defstruct [:kind, :ref, :task, :pid, :monitor]

  @type t :: %__MODULE__{
          kind: :supervised | :monitored,
          ref: reference(),
          task: Task.t() | nil,
          pid: pid() | nil,
          monitor: reference() | nil
        }

  @type outcome(result) :: {:ok, result} | {:exit, term()} | :timeout

  @doc "Runs `fun` in an unlinked task bounded by `timeout` milliseconds (or `:infinity`)."
  @spec run((-> result), timeout()) :: outcome(result) when result: var
  def run(fun, timeout) when is_function(fun, 0) do
    fun |> start() |> await(timeout)
  end

  @doc """
  Starts an unlinked fire-and-forget background task under `Regents.TaskSupervisor`
  (falling back to `Task.start/1` when the supervisor is not running).

  Unlike `start/1`, this does not monitor the task or send `{ref, result}` /
  `:DOWN` messages back to the caller's mailbox — use it for SWR cache
  refreshes and other background work triggered from LiveViews or GenServers.
  """
  @spec start_child((-> any())) :: {:ok, pid()} | {:error, term()}
  def start_child(fun) when is_function(fun, 0) do
    case Regents.Runtime.whereis(@supervisor) do
      pid when is_pid(pid) ->
        Task.Supervisor.start_child(@supervisor, fun)

      nil ->
        Task.start(fun)
    end
  end

  @doc "Starts `fun` in an unlinked task for concurrent work; finish with `await/2` or `cancel/1`."
  @spec start((-> any())) :: t()
  def start(fun) when is_function(fun, 0) do
    case Regents.Runtime.whereis(@supervisor) do
      pid when is_pid(pid) ->
        task = Task.Supervisor.async_nolink(@supervisor, fun)
        %__MODULE__{kind: :supervised, ref: task.ref, task: task}

      nil ->
        caller = self()
        ref = make_ref()

        {pid, monitor} =
          spawn_monitor(fn ->
            send(caller, {ref, fun.()})
          end)

        %__MODULE__{kind: :monitored, ref: ref, pid: pid, monitor: monitor}
    end
  end

  @doc """
  Waits up to `timeout` milliseconds (or `:infinity`) for `task`, brutally
  killing it on timeout. Returns `{:ok, result}`, `{:exit, reason}`, or `:timeout`.
  """
  @spec await(t(), timeout()) :: outcome(any())
  def await(%__MODULE__{kind: :supervised, task: task}, timeout) do
    case Task.yield(task, timeout) || Task.shutdown(task, :brutal_kill) do
      {:ok, result} -> {:ok, result}
      {:exit, reason} -> {:exit, reason}
      nil -> :timeout
    end
  end

  def await(%__MODULE__{kind: :monitored, ref: ref, pid: pid, monitor: monitor}, timeout) do
    receive do
      {^ref, result} ->
        Process.demonitor(monitor, [:flush])
        {:ok, result}

      {:DOWN, ^monitor, :process, ^pid, reason} ->
        {:exit, reason}
    after
      timeout ->
        kill_monitored(pid, monitor, ref)
        :timeout
    end
  end

  @doc "Cancels a running unlinked task and flushes any late reply or `:DOWN` message."
  @spec cancel(t()) :: :ok
  def cancel(%__MODULE__{kind: :supervised, task: task}) do
    _ = Task.shutdown(task, :brutal_kill)
    :ok
  end

  def cancel(%__MODULE__{kind: :monitored, ref: ref, pid: pid, monitor: monitor}) do
    kill_monitored(pid, monitor, ref)
    :ok
  end

  @doc """
  Streams `enumerable` through `fun` using unlinked supervised tasks when
  `Regents.TaskSupervisor` is running.
  """
  @spec async_stream(Enumerable.t(), (term() -> term()), keyword()) :: Enumerable.t()
  def async_stream(enumerable, fun, opts \\ []) when is_function(fun, 1) and is_list(opts) do
    case Regents.Runtime.whereis(@supervisor) do
      pid when is_pid(pid) ->
        Task.Supervisor.async_stream_nolink(@supervisor, enumerable, fun, opts)

      nil ->
        Task.async_stream(enumerable, fun, opts)
    end
  end

  defp kill_monitored(pid, monitor, ref) do
    Process.exit(pid, :kill)
    Process.demonitor(monitor, [:flush])

    receive do
      {^ref, _result} -> :ok
    after
      0 -> :ok
    end
  end
end
