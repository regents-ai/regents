defmodule Regents.Account.Points.ChainClient do
  @moduledoc """
  Regent Points' reads on Base: the latest block and NFT balances at it, through
  `Regents.Chain.Client` under the `"points"` telemetry scope.
  """

  @behaviour RegentPoints.ChainClient

  alias Regents.Chain.Client

  @impl true
  def rpc(%{chain_id: 8453} = chain, method, params) do
    case Client.rpc(chain, method, params, "points") do
      {:error, {:rpc, _error}} -> {:error, :chain_unavailable}
      result -> result
    end
  end
end
