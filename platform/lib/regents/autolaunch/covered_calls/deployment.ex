defmodule Regents.Autolaunch.CoveredCalls.Deployment do
  @moduledoc false

  alias RegentChain.Address
  alias Regents.Autolaunch.Chain.DeploymentLoader, as: Loader
  alias Regents.Autolaunch.Lab

  @market_keys ~w(contract feed stock symbol)
  @chain "Base"

  @type market :: %{
          symbol: String.t(),
          chain_id: pos_integer(),
          stock: String.t(),
          contract: String.t(),
          feed: String.t()
        }
  @type identity :: %{
          symbol: String.t(),
          issuer: String.t(),
          chain: String.t(),
          chain_id: pos_integer(),
          stock: String.t(),
          contract: String.t()
        }

  def enabled?, do: Application.get_env(:regents, :covered_calls, :off) == :on

  def current do
    with true <- enabled?() || {:error, :covered_calls_off},
         path when is_binary(path) <-
           Application.get_env(:regents, :autolaunch_base_covered_calls_deployment) ||
             {:error, :covered_calls_deployment_missing},
         {:ok, lab} <- Lab.current(),
         {:ok, config} <- Lab.loaded(__MODULE__, path),
         true <- config.chain_id == lab.chain_id || {:error, :base_deployment_mismatch} do
      {:ok, Map.put(config, :lab, lab)}
    end
  end

  def market(symbol) when is_binary(symbol) do
    with {:ok, config} <- current() do
      case Enum.find(config.markets, &(&1.symbol == symbol)) do
        nil -> {:error, :unknown_market}
        market -> {:ok, market}
      end
    end
  end

  def market(_symbol), do: {:error, :unknown_market}

  def identity(market) do
    market
    |> Map.take([:symbol, :chain_id, :stock, :contract])
    |> Map.merge(%{issuer: Regents.Autolaunch.Stocks.Assets.issuer(:base), chain: @chain})
  end

  def load!(path),
    do: Loader.unwrap!(load(path), "Autolaunch covered calls description is invalid")

  def load(path) do
    with {:ok, %{"chain_id" => chain_id, "markets" => markets} = decoded}
         when map_size(decoded) == 2 <- Loader.read_json(path),
         {:ok, chain_id} <- Lab.chain_id(chain_id),
         {:ok, markets} <- markets(markets) do
      {:ok,
       %{
         path: path,
         chain_id: chain_id,
         markets: Enum.map(markets, &Map.put(&1, :chain_id, chain_id))
       }}
    else
      {:ok, _other} -> {:error, :invalid_shape}
      {:error, reason} -> {:error, reason}
    end
  end

  defp markets([_ | _] = markets) do
    parsed = Enum.map(markets, &market_entry/1)

    with false <- :error in parsed,
         kept = Enum.map(parsed, &elem(&1, 1)),
         symbols = Enum.map(kept, & &1.symbol),
         true <- Enum.uniq(symbols) == symbols do
      {:ok, kept}
    else
      _ -> {:error, :invalid_markets}
    end
  end

  defp markets(_markets), do: {:error, :invalid_markets}

  defp market_entry(%{"symbol" => symbol} = entry) when is_binary(symbol) and symbol != "" do
    with true <- Enum.sort(Map.keys(entry)) == @market_keys,
         {:ok, stock} <- Address.normalize(entry["stock"]),
         {:ok, contract} <- Address.normalize(entry["contract"]),
         {:ok, feed} <- Address.normalize(entry["feed"]) do
      {:ok, %{symbol: symbol, stock: stock, contract: contract, feed: feed}}
    else
      _ -> :error
    end
  end

  defp market_entry(_entry), do: :error
end
