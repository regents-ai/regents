defmodule Regents.Autolaunch.Exposure.Deployment do
  @moduledoc false
  alias RegentChain.Address
  alias Regents.Autolaunch.Chain.DeploymentLoader, as: Loader
  alias Regents.Autolaunch.Lab

  @keys ~w(chain_id pool_factory router series usdc)

  def enabled?, do: Application.get_env(:regents, :exposure, :off) == :on

  def current,
    do:
      Lab.current_feature(
        __MODULE__,
        :autolaunch_base_exposure_deployment,
        :exposure_off,
        :exposure_deployment_missing
      )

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
         {:ok, series} <-
           Loader.unique_list(decoded["series"], &Address.normalize/1, & &1, :invalid_series) do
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

  defp address(value) do
    case Address.normalize(value) do
      {:ok, address} -> {:ok, address}
      :error -> {:error, :invalid_address}
    end
  end
end
