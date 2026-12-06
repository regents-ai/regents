defmodule Regents.Autolaunch.Stocks.Lab do
  @moduledoc false

  alias Regents.Autolaunch.Chain.DeploymentLoader, as: Loader
  alias Regents.Autolaunch.{Lab, LabRpcUrl}
  alias Regents.Autolaunch.Stocks.LabAbi, as: StocksLabAbi
  alias Regents.Chain.Address

  @test_chain_id 31_337
  @address_keys ~w(
    launchpad hook locker splitter_implementation bid_adapter usdc regent permit2
    cca_factory pool_manager position_manager live_staking governance_safe agent_factory
  )
  @abi_keys ~w(launchpad hook locker splitter bid_adapter route auction erc20 permit2)
  @faucet_keys ~w(regent_holder regent_amount stock_amount_units usdc_holder usdc_amount)
  @contract_keys ~w(hook launchpad locker)
  @section_address_keys ~w(bid_adapter hook launchpad locker)
  @shared_agent_keys [
    {"agent_factory", "factory"},
    {"regent", "regent"},
    {"permit2", "permit2"},
    {"governance_safe", "governance_safe"},
    {"cca_factory", "cca_factory"},
    {"pool_manager", "pool_manager"},
    {"position_manager", "position_manager"}
  ]

  @type version :: :v1 | :v2 | :v3
  @type t :: %{
          path: String.t(),
          public_rpc_url: String.t(),
          chain_id: pos_integer(),
          version: :v3,
          addresses: %{required(String.t()) => String.t()},
          faucet: %{required(String.t()) => String.t()} | nil,
          abis: %{required(String.t()) => [map()]},
          v1: map() | nil,
          v2: map() | nil
        }

  def configured?, do: match?({:ok, _path}, path())

  def current do
    with {:ok, path} <- path(),
         {:ok, agent} <- Lab.current(),
         config = Lab.loaded!(__MODULE__, path),
         true <- config.chain_id == agent.chain_id || {:error, :agent_lab_mismatch},
         true <- config.public_rpc_url == agent.public_rpc_url || {:error, :agent_lab_mismatch},
         true <- same_agent_addresses?(config, agent) || {:error, :agent_lab_mismatch} do
      {:ok, Map.put(config, :run_id, agent.run_id)}
    end
  end

  defp path do
    case Application.fetch_env(:regents, :autolaunch_base_stocks_deployment) do
      {:ok, path} -> {:ok, path}
      :error -> {:error, :stocks_deployment_missing}
    end
  end

  def current!,
    do: Loader.unwrap!(current(), "Autolaunch Base Stocks deployment description is unavailable")

  def load!(path),
    do: Loader.unwrap!(load(path), "Autolaunch Base Stocks deployment description is invalid")

  def load(path) do
    with {:ok, decoded} <- Loader.read_json(path),
         {:ok, public_rpc_url} <- LabRpcUrl.public(decoded["public_rpc_url"]),
         {:ok, chain_id} <- Lab.chain_id(decoded["chain_id"]),
         {:ok, addresses} <- Loader.exact_addresses(decoded["addresses"], @address_keys),
         {:ok, faucet} <- faucet_section(decoded["faucet"], chain_id),
         {:ok, abis} <- Loader.exact_abis(decoded["abis"], @abi_keys),
         :ok <- StocksLabAbi.validate(abis),
         {:ok, v1} <- version_section(decoded["v1"], :v1),
         {:ok, v2} <- version_section(decoded["v2"], :v2) do
      {:ok,
       %{
         path: path,
         public_rpc_url: public_rpc_url,
         chain_id: chain_id,
         version: :v3,
         addresses: addresses,
         faucet: faucet,
         abis: abis,
         v1: v1,
         v2: v2
       }}
    end
  end

  def address!(config, key), do: Map.fetch!(config.addresses, to_string(key))
  def abi!(config, key), do: Map.fetch!(config.abis, to_string(key))

  @spec contracts(t(), version()) :: {:ok, map()} | {:error, :contracts_missing}
  def contracts(%{version: version} = config, version) do
    {:ok,
     version
     |> StocksLabAbi.shape()
     |> Map.merge(%{
       version: version,
       launchpad: address!(config, :launchpad),
       hook: address!(config, :hook),
       locker: address!(config, :locker),
       bid_adapter: address!(config, :bid_adapter),
       abis: Map.take(config.abis, @contract_keys)
     })}
  end

  def contracts(config, version) when version in [:v1, :v2] do
    case Map.fetch!(config, version) do
      %{} = section ->
        {:ok, version |> StocksLabAbi.shape() |> Map.merge(section) |> Map.put(:version, version)}

      nil ->
        {:error, :contracts_missing}
    end
  end

  def contracts(_config, _version), do: {:error, :contracts_missing}

  def chain_id, do: Lab.chain_id()

  def rpc_opts(config, scope \\ "autolaunch stocks lab"),
    do: [chain_id: config.chain_id, scope: scope]

  defp same_agent_addresses?(config, agent) do
    Enum.all?(@shared_agent_keys, fn {stocks_key, agent_key} ->
      Address.equal?(config.addresses[stocks_key], agent.addresses[agent_key])
    end)
  end

  defp faucet_section(faucet, @test_chain_id) when is_map(faucet) do
    with true <- Enum.sort(Map.keys(faucet)) == Enum.sort(@faucet_keys),
         true <- Loader.valid_address?(faucet["regent_holder"]),
         true <- Loader.valid_address?(faucet["usdc_holder"]),
         true <- Enum.all?(~w(regent_amount stock_amount_units usdc_amount), &digits?(faucet[&1])) do
      {:ok,
       faucet
       |> Map.update!("regent_holder", &String.downcase/1)
       |> Map.update!("usdc_holder", &String.downcase/1)}
    else
      _ -> {:error, :invalid_faucet}
    end
  end

  defp faucet_section(nil, chain_id) when chain_id != @test_chain_id, do: {:ok, nil}
  defp faucet_section(_faucet, _chain_id), do: {:error, :invalid_faucet}

  defp version_section(raw, version) do
    {validator, error} =
      if version == :v1,
        do: {&StocksLabAbi.validate_v1/1, :invalid_v1},
        else: {&StocksLabAbi.validate_v2/1, :invalid_v2}

    Loader.version_section(raw, %{
      address_keys: @section_address_keys,
      abi_keys: @contract_keys,
      validate: validator,
      error: error,
      build: fn a, abis ->
        %{
          launchpad: a["launchpad"],
          hook: a["hook"],
          locker: a["locker"],
          bid_adapter: a["bid_adapter"],
          abis: abis
        }
      end
    })
  end

  defp digits?(value) when is_binary(value), do: Regex.match?(~r/\A[0-9]+\z/, value)
  defp digits?(_value), do: false
end
