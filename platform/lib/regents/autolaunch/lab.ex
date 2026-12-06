defmodule Regents.Autolaunch.Lab do
  @moduledoc false
  alias Regents.Autolaunch.Chain.DeploymentLoader, as: Loader
  alias Regents.Autolaunch.{LabAbi, LabRpc}

  @test_chain_id 31_337
  @five_pow_96 Integer.pow(5, 96)
  @address_keys ~w(
    cca_factory escrow_implementation factory governance_safe hook lp_locker permit2
    pool_manager position_manager receiver_implementation regent splitter_implementation
    strategy uerc20_factory
  )
  @abi_keys ~w(auction escrow factory hook lp_locker permit2 receiver splitter strategy token)
  @version_keys ~w(factory hook lp_locker strategy)

  def configured?, do: match?({:ok, _path}, path())
  def test_chain?, do: chain_id() == @test_chain_id
  def test_chain?(chain_id), do: chain_id == @test_chain_id
  def label, do: "Local Base fork"

  def network_name(chain_id),
    do: if(test_chain?(chain_id), do: "#{label()} · chain #{@test_chain_id}", else: "Base")

  def chain_id do
    case path() do
      {:ok, path} -> loaded!(__MODULE__, path).chain_id
      :error -> nil
    end
  end

  def current do
    case path() do
      {:ok, path} -> with_run_id(loaded!(__MODULE__, path))
      :error -> {:error, :deployment_missing}
    end
  end

  def current_feature(mod, env_key, off_err, missing_err) do
    with true <- mod.enabled?() || {:error, off_err},
         path when is_binary(path) <-
           Application.get_env(:regents, env_key) || {:error, missing_err},
         {:ok, lab} <- current(),
         {:ok, config} <- loaded(mod, path),
         true <- config.chain_id == lab.chain_id || {:error, :base_deployment_mismatch},
         do: {:ok, Map.put(config, :lab, lab)}
  end

  def memestock_contracts(kind, version, %{} = extra),
    do:
      {:ok,
       LabAbi.memestock_shape(kind, version) |> Map.merge(extra) |> Map.put(:version, version)}

  def memestock_contracts(kind, version, config, {lp, hk, lk}) do
    memestock_contracts(kind, version, %{
      launchpad: address!(config, lp),
      hook: address!(config, hk),
      locker: address!(config, lk),
      bid_adapter: address!(config, :bid_adapter),
      abis: %{
        "launchpad" => abi!(config, lp),
        "hook" => abi!(config, hk),
        "locker" => abi!(config, lk)
      }
    })
  end

  defp path, do: Application.fetch_env(:regents, :autolaunch_base_deployment)

  defp with_run_id(config) do
    case Application.fetch_env(:regents, :autolaunch_base_deployment_id) do
      {:ok, run_id} when is_binary(run_id) and run_id != "" ->
        {:ok, Map.put(config, :run_id, run_id)}

      _invalid ->
        {:error, :missing_deployment_id}
    end
  end

  def current!,
    do: Loader.unwrap!(current(), "Autolaunch Base deployment description is unavailable")

  def load!(path),
    do: Loader.unwrap!(load(path), "Autolaunch Base deployment description is invalid")

  def loaded(module, path) do
    {:ok, loaded!(module, path)}
  rescue
    _error -> :error
  end

  def loaded!(module, path) do
    key = {module, path}

    case :persistent_term.get(key, nil) do
      nil ->
        config = module.load!(path)
        :persistent_term.put(key, config)
        config

      config ->
        config
    end
  end

  def load(path) do
    with {:ok, decoded} <- Loader.read_json(path),
         {:ok, public_rpc_url} <- LabRpc.public_rpc(decoded["public_rpc_url"]),
         {:ok, chain_id} <- chain_id(decoded["chain_id"]),
         {:ok, addresses} <- Loader.exact_addresses(decoded["addresses"], @address_keys),
         {:ok, abis} <- Loader.exact_abis(decoded["abis"], @abi_keys),
         :ok <- LabAbi.validate(abis),
         {:ok, v2} <-
           Loader.version_section(decoded["v2"], %{
             address_keys: @version_keys,
             abi_keys: @version_keys,
             validate: &LabAbi.validate_v2/1,
             build: &%{addresses: &1, abis: &2},
             error: :invalid_v2
           }) do
      {:ok,
       %{
         path: path,
         public_rpc_url: public_rpc_url,
         chain_id: chain_id,
         version: :v3,
         addresses: addresses,
         abis: abis,
         v2: v2
       }}
    end
  end

  def format_price(q96) when is_integer(q96) and q96 >= 0,
    do: (q96 * @five_pow_96) |> plain(-96) |> Decimal.to_string(:normal)

  defp plain(0, _exp), do: Decimal.new(0)
  defp plain(coef, exp) when rem(coef, 10) == 0, do: plain(div(coef, 10), exp + 1)
  defp plain(coef, exp), do: Decimal.new(1, coef, exp)
  def address!(config, key), do: Map.fetch!(config.addresses, to_string(key))
  def abi!(config, key), do: Map.fetch!(config.abis, to_string(key))
  def contracts(%{version: version} = config, version), do: {:ok, config}

  def contracts(%{v2: %{} = v2} = config, :v2) do
    {:ok,
     %{
       config
       | version: :v2,
         addresses: Map.merge(config.addresses, v2.addresses),
         abis: Map.merge(config.abis, v2.abis)
     }}
  end

  def contracts(_config, _version), do: {:error, :contracts_missing}
  def rpc_opts(config, scope \\ "autolaunch local lab"), do: LabRpc.opts(config, scope)
  def chain_id(value) when is_integer(value) and value > 0, do: {:ok, value}
  def chain_id(_value), do: {:error, :invalid_chain_id}
end
