defmodule Regents.Autolaunch.FinishActions do
  @moduledoc false
  require Logger
  alias RegentChain.Review
  alias Regents.Autolaunch.AuctionFinish.Launchpads
  alias Regents.Autolaunch.Chain.Rpc

  def read(auction) do
    with {:ok, pad} <- launchpad(auction),
         {:ok, block} <- Rpc.latest_block(pad.opts),
         {:ok, clock} <- Launchpads.clock(pad, block),
         {:ok, launch} <- Launchpads.launch_of_auction(pad, auction.auction_address, block) do
      call = Launchpads.migrate_call(pad, launch)

      {:ok,
       %{
         state: launch.state,
         block: block.number,
         migration_block: launch.migration_block,
         clock: clock,
         chain: pad.chain,
         steps: [Review.step("finish", call.to, call.data)],
         blocked: blocked(launch, clock)
       }}
    else
      {:error, :launch_not_found} -> {:error, :launch_not_found}
      {:error, _reason} -> {:error, :chain_unavailable}
    end
  end

  # for each person who opens the page or each block it reads again at.
  defp launchpad(auction) do
    with {:error, reason} <- Launchpads.for_auction(auction) do
      undescribed(auction, reason)
      {:error, reason}
    end
  end

  defp undescribed(%{chain_id: chain_id, kind: kind, contracts_version: version}, reason) do
    key = {__MODULE__, :undescribed, chain_id, kind, version, reason}

    if not :persistent_term.get(key, false) do
      Logger.error(
        "auction finish: no launchpad is described for #{kind} #{version} auctions on chain #{chain_id}: #{inspect(reason)}"
      )

      :persistent_term.put(key, true)
    end
  end

  # Every launchpad's `migrate` reverts while its clock is before the launch's
  # migration block: the block itself on Base, the rollup block on Robinhood
  # Chain. Read at the latest block, a finish sent now lands at the clock's
  # before the migration block, or once the launch is finished. One step
  # before the migration block it may land in time.
  defp blocked(%{state: :running, migration_block: migration_block}, clock)
       when clock + 1 < migration_block,
       do: :finish_not_open

  defp blocked(%{state: :running}, _clock), do: nil

  defp blocked(%{state: finished}, _clock) when finished in [:graduated, :failed],
    do: :auction_finished
end
