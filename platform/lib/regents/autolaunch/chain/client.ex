defmodule Regents.Autolaunch.Chain.Client do
  @moduledoc false
  alias Regents.Autolaunch.Chain.Rpc
  alias Regents.Autolaunch.Lab
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab

  def chain(%{chain_id: chain_id, public_rpc_url: rpc_url}),
    do: %{chain_id: chain_id, name: network_name(chain_id), rpc_url: rpc_url}

  def chains do
    case {Lab.current(), RobinhoodLab.current()} do
      {{:ok, base}, {:ok, robinhood}} -> [chain(base), chain(robinhood)]
      {{:ok, base}, {:error, _reason}} -> [chain(base)]
      {{:error, _reason}, _robinhood} -> []
    end
  end

  def network_name(chain_id) do
    if RobinhoodLab.chain?(chain_id),
      do: RobinhoodLab.network_name(chain_id),
      else: Lab.network_name(chain_id)
  end

  def transaction(chain, hash), do: read(chain, "eth_getTransactionByHash", [hash])
  def receipt(chain, hash), do: read(chain, "eth_getTransactionReceipt", [hash])

  defp read(%{chain_id: chain_id}, method, params) do
    with {:ok, config} <- deployment(chain_id) do
      Rpc.request(method, params, rpc_opts(config))
    end
  end

  defp deployment(chain_id) do
    cond do
      RobinhoodLab.chain?(chain_id) -> RobinhoodLab.current()
      chain_id == Lab.chain_id() -> Lab.current()
      true -> {:error, :unknown_chain}
    end
  end

  defp rpc_opts(%{chain_id: chain_id} = config) do
    if RobinhoodLab.chain?(chain_id),
      do: RobinhoodLab.rpc_opts(config),
      else: Lab.rpc_opts(config)
  end
end
