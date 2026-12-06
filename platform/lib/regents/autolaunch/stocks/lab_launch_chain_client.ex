defmodule Regents.Autolaunch.Stocks.LabLaunchChainClient do
  @moduledoc false

  alias Regents.Autolaunch.Chain.{Rpc, StockVenue}
  alias Regents.Autolaunch.{LabAbi, LabRpc}
  alias Regents.Autolaunch.Stocks.Lab
  alias Regents.Autolaunch.Stocks.LabAbi, as: StocksLabAbi

  @spec snapshot(map()) :: {:ok, map()} | {:error, atom()}
  def snapshot(%{stock: stock}) do
    StockVenue.launch_snapshot(%{
      lab: Lab,
      launchpad_key: :launchpad,
      hook_key: :hook,
      stock: stock,
      strict?: false
    })
  end

  @spec launches_paused() :: {:ok, boolean()} | {:error, atom()}
  def launches_paused do
    with {:ok, config} <- Lab.current(),
         opts <- Lab.rpc_opts(config),
         {:ok, block} <- Rpc.latest_block(opts) do
      Rpc.call_bool(
        Lab.address!(config, :launchpad),
        LabAbi.encode(Lab.abi!(config, :launchpad), "launchesPaused()", []),
        block,
        opts
      )
    end
  end

  @spec verify(map(), String.t()) :: {:ok, map()} | {:error, atom()}
  def verify(%{"signer" => signer, "step" => step, "facts" => facts}, hash) do
    with {:ok, config} <- Lab.current(),
         {:ok, outcome} <- LabRpc.outcome(Lab.rpc_opts(config), signer, step, hash) do
      StockVenue.verify_launch(
        %{
          lab: Lab,
          launchpad_key: :launchpad,
          event_sig: StocksLabAbi.launch_created_signature(),
          shape: &StocksLabAbi.shape(&1.version),
          record: &StocksLabAbi.record/2,
          stock_field: :stock
        },
        outcome,
        signer,
        facts,
        config
      )
    end
  end
end
