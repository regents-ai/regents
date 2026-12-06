defmodule Regents.Autolaunch.AuctionFinish.Discover do
  @moduledoc false
  require Logger
  alias Regents.Account.Actors.System
  alias Regents.Autolaunch.AuctionFinish.Launchpads
  alias Regents.Autolaunch.Chain.Rpc

  def run(_input, _context) do
    case Enum.flat_map(Launchpads.configured(), &discover/1) do
      [] -> :ok
      unrecorded -> {:error, {:launches_not_recorded, unrecorded}}
    end
  end

  defp discover(pad) do
    with {:ok, block} <- Rpc.latest_block(pad.opts),
         {:ok, last} <- Launchpads.last_launch_id(pad, block),
         {:ok, recorded} <- recorded(pad) do
      for launch_id <- 1..last//1,
          launch_id not in recorded,
          {:error, reason} <- [record(pad, launch_id, block)],
          do: unrecorded(pad, launch_id, reason)
    else
      {:error, reason} -> [unrecorded(pad, :launchpad, reason)]
    end
  end

  defp unrecorded(pad, which, reason) do
    Logger.warning(
      "Auction finisher: #{pad.launchpad} #{name(which)} on chain #{pad.chain_id} not recorded: #{inspect(reason)}"
    )

    {pad.launchpad, pad.chain_id, which}
  end

  defp name(:launchpad), do: "launchpad"
  defp name(launch_id), do: "launch #{launch_id}"

  defp recorded(pad) do
    with {:ok, finishes} <-
           Regents.Autolaunch.recorded_auction_finishes(pad.chain_id, pad.contract,
             actor: %System{}
           ),
         do: {:ok, MapSet.new(finishes, & &1.launch_id)}
  end

  defp record(pad, launch_id, block) do
    with {:ok, launch} <- Launchpads.launch(pad, launch_id, block) do
      Regents.Autolaunch.record_auction_finish(
        %{
          launchpad: pad.launchpad,
          chain_id: pad.chain_id,
          contract: pad.contract,
          launch_id: launch_id,
          auction: launch.auction,
          migration_block: launch.migration_block,
          state: launch.state
        },
        actor: %System{}
      )
    end
  end
end
