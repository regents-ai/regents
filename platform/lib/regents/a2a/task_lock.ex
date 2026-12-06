defmodule Regents.A2A.TaskLock do
  @moduledoc """
  Serializes ETS-backed `Regents.A2A.Task` state mutations and TTL evictions so
  concurrent `transition`, `cancel`, and `TaskReaper.sweep` calls linearize
  strictly against the live ETS record without read-modify-write races.
  """

  use GenServer

  @call_timeout_ms 15_000

  @doc false
  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, :ok, name: Keyword.get(opts, :name, __MODULE__))
  end

  @doc "Executes `fun` under the A2A task mutation lock when the lock process is running."
  @spec synchronize((-> result)) :: result when result: term()
  def synchronize(fun) when is_function(fun, 0) do
    case Process.whereis(__MODULE__) do
      pid when is_pid(pid) ->
        case GenServer.call(pid, {:synchronize, fun}, @call_timeout_ms) do
          {:ok, result} -> result
          {:raise, exception, stacktrace} -> reraise exception, stacktrace
          {:exit, reason} -> exit(reason)
          {:throw, value} -> throw(value)
        end

      nil ->
        fun.()
    end
  end

  @impl true
  def init(:ok), do: {:ok, :ok}

  @impl true
  def handle_call({:synchronize, fun}, _from, :ok) do
    reply =
      try do
        {:ok, fun.()}
      rescue
        exception -> {:raise, exception, __STACKTRACE__}
      catch
        :exit, reason -> {:exit, reason}
        :throw, value -> {:throw, value}
      end

    {:reply, reply, :ok}
  end
end
