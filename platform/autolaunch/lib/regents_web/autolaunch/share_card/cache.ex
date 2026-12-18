defmodule RegentsWeb.Autolaunch.ShareCard.Cache do
  @moduledoc false
  use GenServer

  def start_link(_opts), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  def get(key, version) do
    case :ets.lookup(__MODULE__, key) do
      [{^key, ^version, png}] -> {:ok, png}
      _ -> :miss
    end
  end

  def put(key, version, png) when is_binary(png) do
    :ets.insert(__MODULE__, {key, version, png})
    :ok
  end

  def fetch(key, version, draw) do
    with :miss <- get(key, version), {:ok, png} = hit <- draw.() do
      put(key, version, png)
      hit
    end
  end

  @impl true
  def init(nil) do
    :ets.new(__MODULE__, [:named_table, :public, :set, read_concurrency: true])
    {:ok, nil}
  end
end
