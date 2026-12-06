defmodule Regents.EtsOwner do
  @moduledoc """
  Long-lived supervised owner for named ETS tables created on demand.

  In Erlang/OTP, an ETS table's lifetime is tied to the process that calls
  `:ets.new/2`. Creating a named table lazily inside an HTTP request, LiveView,
  or short-lived `Task` causes the BEAM to destroy the table as soon as that
  caller exits. Calling `ensure_table/2` delegates creation to this supervised
  process while keeping the hot path lock-free via `:ets.whereis/1`.
  """
  use GenServer

  @default_opts [:named_table, :public, :set, read_concurrency: true]

  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  @doc """
  Returns the ETS table reference for `name`, creating it under `Regents.EtsOwner`
  if it does not yet exist.

  Reads hit `:ets.whereis/1` directly without going through the GenServer. Only
  the first caller creating a missing table makes a synchronous call.
  """
  @spec ensure_table(atom(), list()) :: :ets.table() | atom()
  def ensure_table(name, opts \\ @default_opts) when is_atom(name) and is_list(opts) do
    case :ets.whereis(name) do
      :undefined -> create_owned(name, opts)
      tid -> tid
    end
  end

  defp create_owned(name, opts) do
    case GenServer.whereis(__MODULE__) do
      nil ->
        # Fallback strictly for `--no-start` unit tests where Regents.Application
        # is not running.
        create_table(name, opts)

      pid ->
        GenServer.call(pid, {:ensure_table, name, opts})
    end
  end

  @impl GenServer
  def init(opts) do
    for {name, table_opts} <- Keyword.get(opts, :tables, []) do
      create_table(name, table_opts)
    end

    {:ok, %{}}
  end

  @impl GenServer
  def handle_call({:ensure_table, name, opts}, _from, state) do
    {:reply, create_table(name, opts), state}
  end

  defp create_table(name, opts) do
    case :ets.whereis(name) do
      :undefined ->
        try do
          :ets.new(name, opts)
        rescue
          ArgumentError -> :ok
        end

        case :ets.whereis(name) do
          :undefined -> name
          tid -> tid
        end

      tid ->
        tid
    end
  end
end
