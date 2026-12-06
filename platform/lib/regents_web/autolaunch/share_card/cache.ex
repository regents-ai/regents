defmodule RegentsWeb.Autolaunch.ShareCard.Cache do
  @moduledoc """
  The finished share pictures, one per auction, token, covered-call market and
  Isolated Exposure to After-hours Stocks series, each kept with the version of its figures it was
  drawn for (`RegentsWeb.Autolaunch.ShareCard`). A request at a newer version draws the
  picture again and replaces the kept one, so the table never holds more than
  one picture for each.
  The version is the server's own, never the `v` a request's address carries.
  """

  use GenServer

  @table __MODULE__

  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(_opts), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  @doc "Looks up a kept PNG for `key` at `version` directly from ETS."
  @spec get(term(), String.t()) :: {:ok, binary()} | :miss
  def get(key, version) do
    case :ets.lookup(@table, key) do
      [{^key, ^version, png}] -> {:ok, png}
      _missing_or_older -> :miss
    end
  end

  @doc "Stores a rendered PNG for `key` at `version` in ETS."
  @spec put(term(), String.t(), binary()) :: :ok
  def put(key, version, png) when is_binary(png) do
    :ets.insert(@table, {key, version, png})
    :ok
  end

  @doc "The picture kept for `key` at `version`, or the one `draw` makes, kept when it succeeds."
  @spec fetch(term(), String.t(), (-> {:ok, binary()} | {:error, term()})) ::
          {:ok, binary()} | {:error, term()}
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
