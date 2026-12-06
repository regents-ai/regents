defmodule Regents.Autolaunch.Exposure.Deployment do
  @moduledoc false

  alias RegentChain.Address
  alias Regents.Autolaunch.Chain.DeploymentLoader, as: Loader
  alias Regents.Autolaunch.Lab

  @keys ~w(chain_id pool_factory router series usdc)

  def enabled?, do: Application.get_env(:regents, :exposure, :off) == :on

  def current do
    with true <- enabled?() || {:error, :exposure_off},
         path when is_binary(path) <-
           Application.get_env(:regents, :autolaunch_base_exposure_deployment) ||
             {:error, :exposure_deployment_missing},
         {:ok, lab} <- Lab.current(),
         {:ok, config} <- Lab.loaded(__MODULE__, path),
         true <- config.chain_id == lab.chain_id || {:error, :base_deployment_mismatch} do
      {:ok, Map.put(config, :lab, lab)}
    end
  end

  def series(address) when is_binary(address) do
    with {:ok, config} <- current() do
      case Enum.find(config.series, &Address.equal?(&1, address)) do
        nil -> {:error, :unknown_series}
        series -> {:ok, series}
      end
    end
  end

  def series(_address), do: {:error, :unknown_series}

  def load!(path), do: Loader.unwrap!(load(path), "Autolaunch Exposure description is invalid")

  def load(path) do
    with {:ok, decoded} <- Loader.read_json(path),
         true <- Enum.sort(Map.keys(decoded)) == @keys || {:error, :invalid_shape},
         {:ok, chain_id} <- Lab.chain_id(decoded["chain_id"]),
         {:ok, usdc} <- address(decoded["usdc"]),
         {:ok, pool_factory} <- address(decoded["pool_factory"]),
         {:ok, router} <- address(decoded["router"]),
         {:ok, series} <- series_list(decoded["series"]) do
      {:ok,
       %{
         path: path,
         chain_id: chain_id,
         usdc: usdc,
         pool_factory: pool_factory,
         router: router,
         series: series
       }}
    end
  end

  defp series_list([_ | _] = entries) do
    parsed = Enum.map(entries, &Address.normalize/1)

    with false <- :error in parsed,
         series = Enum.map(parsed, &elem(&1, 1)),
         true <- Enum.uniq(series) == series do
      {:ok, series}
    else
      _ -> {:error, :invalid_series}
    end
  end

  defp series_list(_entries), do: {:error, :invalid_series}

  defp address(value) do
    case Address.normalize(value) do
      {:ok, address} -> {:ok, address}
      :error -> {:error, :invalid_address}
    end
  end
end
