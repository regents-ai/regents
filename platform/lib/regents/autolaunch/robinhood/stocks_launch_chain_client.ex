defmodule Regents.Autolaunch.Robinhood.StocksLaunchChainClient do
  @moduledoc false

  alias Regents.Autolaunch.Chain.{Rpc, StockVenue}
  alias Regents.Autolaunch.Robinhood.Lab
  alias Regents.Autolaunch.Robinhood.LabAbi, as: RobinhoodLabAbi

  @spec snapshot(map()) :: {:ok, map()} | {:error, atom()}
  def snapshot(%{stock: stock}) do
    StockVenue.launch_snapshot(%{
      lab: Lab,
      launchpad_key: :stocks_launchpad,
      hook_key: :stocks_hook,
      stock: stock,
      strict?: true
    })
  end

  @spec verify(String.t(), map(), map(), String.t()) :: {:ok, map()} | {:error, atom()}
  def verify(signer, %{to: to, data: data}, facts, hash) do
    with {:ok, config} <- Lab.current(),
         opts <- Lab.rpc_opts(config),
         {:ok, block} <- Rpc.latest_block(opts),
         {:ok, outcome} <- Rpc.canonical_outcome(hash, signer, to, data, block, opts) do
      StockVenue.verify_launch(
        %{
          lab: Lab,
          launchpad_key: :stocks_launchpad,
          event_sig: RobinhoodLabAbi.stock_launch_created_signature(),
          shape: fn _ -> RobinhoodLabAbi.shape(:v2) end,
          record: &RobinhoodLabAbi.record/2,
          stock_field: :currency
        },
        outcome,
        signer,
        facts,
        config
      )
    end
  end
end
