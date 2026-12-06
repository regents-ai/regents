defmodule Regents.Autolaunch.Robinhood.Lab do
  @moduledoc false
  alias Regents.Autolaunch.Chain.DeploymentLoader, as: Loader
  alias Regents.Autolaunch.{Lab, LabRpcUrl}
  alias Regents.Autolaunch.Robinhood.LabAbi, as: RobinhoodLabAbi

  @test_chain_id 31_338
  @address_keys ~w(
    stocks_launchpad stocks_hook stocks_locker stocks_splitter_implementation bid_adapter usdg
    inbox hook_factory pool_manager position_manager cca_factory uerc20_factory permit2 admin_safe
  )
  @swap_address_keys ~w(swap_router quoter)
  @abi_keys ~w(stocks_launchpad stocks_hook stocks_locker splitter bid_adapter stock_route auction erc20)
  @contract_keys ~w(hook launchpad locker)
  @v1_address_keys ~w(bid_adapter hook launchpad locker)

  @type t :: %{
          path: String.t(),
          rpc_url: String.t(),
          public_rpc_url: String.t(),
          chain_id: pos_integer(),
          run_id: String.t(),
          addresses: %{required(String.t()) => String.t()},
          abis: %{required(String.t()) => [map()]},
          v1: map() | nil
        }

  def configured?, do: match?({:ok, _path}, path())
  def test_chain?, do: chain_id() == @test_chain_id
  def test_chain?(chain_id), do: chain_id == @test_chain_id

  def network_name(chain_id),
    do: if(test_chain?(chain_id), do: "Robinhood test network", else: "Robinhood Chain")

  def chain_id do
    case current() do
      {:ok, config} -> config.chain_id
      {:error, :robinhood_deployment_missing} -> nil
    end
  end

  def chain?(chain_id), do: not is_nil(chain_id) and chain_id == chain_id()

  def current do
    case path() do
      {:ok, path} -> {:ok, Lab.loaded!(__MODULE__, path)}
      :error -> {:error, :robinhood_deployment_missing}
    end
  end

  defp path, do: Application.fetch_env(:regents, :autolaunch_robinhood_deployment)

  def load!(path),
    do: Loader.unwrap!(load(path), "Autolaunch Robinhood deployment description is invalid")

  def load(path) do
    with {:ok, decoded} <- Loader.read_json(path),
         rpc_candidate =
           Application.get_env(:regents, :autolaunch_robinhood_rpc_url) || decoded["rpc_url"],
         {:ok, rpc_url} <- LabRpcUrl.admitted(rpc_candidate),
         {:ok, public_rpc_url} <- LabRpcUrl.public(decoded["public_rpc_url"], rpc_url),
         {:ok, chain_id} <- Lab.chain_id(decoded["chain_id"]),
         {:ok, run_id} <- run_id(decoded["run_id"]),
         {:ok, addresses} <-
           Loader.exact_addresses(decoded["addresses"], [
             @address_keys,
             @address_keys ++ @swap_address_keys
           ]),
         {:ok, abis} <- Loader.exact_abis(decoded["abis"], @abi_keys),
         :ok <- RobinhoodLabAbi.validate(abis),
         {:ok, v1} <-
           Loader.version_section(decoded["v1"], %{
             address_keys: @v1_address_keys,
             abi_keys: @contract_keys,
             validate: &RobinhoodLabAbi.validate_v1/1,
             error: :invalid_v1,
             build: fn a, section_abis ->
               %{
                 launchpad: a["launchpad"],
                 hook: a["hook"],
                 locker: a["locker"],
                 bid_adapter: a["bid_adapter"],
                 abis: section_abis
               }
             end
           }) do
      {:ok,
       %{
         path: path,
         rpc_url: rpc_url,
         public_rpc_url: public_rpc_url,
         chain_id: chain_id,
         run_id: run_id,
         addresses: addresses,
         abis: abis,
         v1: v1
       }}
    end
  end

  def address!(config, key), do: Map.fetch!(config.addresses, to_string(key))
  def abi!(config, key), do: Map.fetch!(config.abis, to_string(key))

  def swap_addresses(%{addresses: %{"swap_router" => router, "quoter" => quoter}}),
    do: {:ok, %{router: router, quoter: quoter}}

  def swap_addresses(_config), do: :error

  def swap_configured? do
    case current() do
      {:ok, config} -> match?({:ok, _addresses}, swap_addresses(config))
      {:error, _reason} -> false
    end
  end

  def contracts(config, :v2) do
    {:ok,
     :v2
     |> RobinhoodLabAbi.shape()
     |> Map.merge(%{
       version: :v2,
       launchpad: address!(config, :stocks_launchpad),
       hook: address!(config, :stocks_hook),
       locker: address!(config, :stocks_locker),
       bid_adapter: address!(config, :bid_adapter),
       abis: %{
         "launchpad" => abi!(config, :stocks_launchpad),
         "hook" => abi!(config, :stocks_hook),
         "locker" => abi!(config, :stocks_locker)
       }
     })}
  end

  def contracts(%{v1: %{} = v1}, :v1),
    do: {:ok, :v1 |> RobinhoodLabAbi.shape() |> Map.merge(v1) |> Map.put(:version, :v1)}

  def contracts(_config, :v1), do: {:error, :v1_contracts_missing}
  def versions(%{v1: nil}), do: [:v2]
  def versions(_config), do: [:v2, :v1]

  def rpc_opts(config) do
    [
      rpc_url: config.rpc_url,
      expected_chain_id: config.chain_id,
      log_scope: "autolaunch robinhood lab"
    ]
  end

  defp run_id(value) when is_binary(value) and value != "", do: {:ok, value}
  defp run_id(_value), do: {:error, :invalid_run_id}
end

defmodule Regents.Autolaunch.Robinhood.BlockClock do
  @moduledoc false
  alias Regents.Autolaunch.Chain.Rpc
  alias Regents.Autolaunch.LabAbi
  @arb_sys "0x0000000000000000000000000000000000000064"
  def read(block, opts),
    do: Rpc.call_uint(@arb_sys, LabAbi.selector("arbBlockNumber()"), block, opts)
end
