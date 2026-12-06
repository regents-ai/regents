defmodule RegentsWeb.Autolaunch.ShareCard.Cache do
  @moduledoc false
  use GenServer

  @table __MODULE__

  def start_link(_opts), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  def get(key, version) do
    case :ets.lookup(@table, key) do
      [{^key, ^version, png}] -> {:ok, png}
      _missing_or_older -> :miss
    end
  end

  def put(key, version, png) when is_binary(png) do
    :ets.insert(@table, {key, version, png})
    :ok
  end

  def fetch(key, version, draw) do
    case get(key, version) do
      {:ok, _png} = hit -> hit
      :miss -> draw.() |> keep(key, version)
    end
  end

  defp keep({:ok, png} = drawn, key, version) do
    put(key, version, png)
    drawn
  end

  defp keep(error, _key, _version), do: error

  @impl true
  def init(nil) do
    :ets.new(@table, [:named_table, :public, :set, read_concurrency: true])
    {:ok, nil}
  end
end
