defmodule Regents.Autolaunch.LaunchDiscovery.Discover do
  @moduledoc false

  @behaviour Regents.Chain.Refresh

  require Logger

  alias Regents.Account.Actors.System
  alias Regents.Autolaunch.AuctionFinish.Launchpads
  alias Regents.Autolaunch.Chain.{Abi, DefiCodec, LaunchAbi, Rpc}
  alias Regents.Autolaunch.LabAbi
  alias Regents.Autolaunch.LaunchDiscovery.Count
  alias Regents.Autolaunch.Stocks.LabAbi, as: StocksLabAbi
  alias Regents.Autolaunch.Stocks.LaunchActions, as: StocksLaunchActions

  @launchpads [:base_revstake, :base_memestock]

  @impl true
  def refresh(chain_id) do
    if not Regents.Autolaunch.Prelaunch.read_only?() and
         Enum.any?(launchpads(), &(&1.chain_id == chain_id)),
       do: AshOban.schedule(Regents.Autolaunch.LaunchDiscovery, :discover)

    :ok
  end

  def run(_input, _context) do
    case Enum.flat_map(launchpads(), &discover/1) do
      [] -> :ok
      unrecorded -> {:error, {:launches_not_recorded, unrecorded}}
    end
  end

  def launchpads, do: Enum.filter(Launchpads.configured(), &(&1.launchpad in @launchpads))

  def standing(pad) do
    with {:ok, block} <- Rpc.latest_block(pad.opts),
         {:ok, made} <- Launchpads.last_launch_id(pad, block),
         {:ok, recs} <-
           Regents.Autolaunch.recorded_launch_discoveries(pad.chain_id, pad.contract,
             actor: %System{}
           ) do
      seen = MapSet.new(recs, & &1.launch_id)
      missing = Enum.reject(1..made//1, &MapSet.member?(seen, &1))
      {:ok, %{block: block, made: made, recorded: made - length(missing), missing: missing}}
    end
  end

  defp discover(pad) do
    case standing(pad) do
      {:ok, %{block: block, missing: missing}} ->
        unrecorded =
          for id <- missing, {:error, r} <- [record(pad, id, block)], do: unrecorded(pad, id, r)

        if length(unrecorded) < length(missing), do: Count.read_again()

        if unrecorded == [],
          do:
            :telemetry.execute([:regents, :indexer, :lag], %{blocks: 0}, %{
              indexer: :launch_discovery,
              chain_id: pad.chain_id
            })

        unrecorded

      {:error, r} ->
        [unrecorded(pad, :launchpad, r)]
    end
  end

  defp unrecorded(pad, which, r) do
    label = if which == :launchpad, do: "launchpad", else: "launch #{which}"

    Logger.warning(
      "Launch discovery: #{pad.launchpad} #{label} on chain #{pad.chain_id} not recorded: #{inspect(r)}"
    )

    {pad.launchpad, pad.chain_id, which}
  end

  defp record(pad, id, block) do
    with {:ok, l} <- created(pad, id, block),
         {:ok, hash} <- creation_tx(pad, id, l.created_block) do
      Regents.Autolaunch.record_launch_discovery(
        %{
          launchpad: pad.launchpad,
          chain_id: pad.chain_id,
          contract: pad.contract,
          launch_id: id,
          launcher: l.launcher,
          auction: l.auction,
          transaction_hash: hash
        },
        actor: %System{}
      )
    end
  end

  defp created(%{launchpad: :base_revstake} = pad, id, block) do
    with {:ok, [launcher, _, auction | _]} <-
           Launchpads.words(pad, :contract, "launches(uint256)", [id], 5, block),
         {:ok, launcher} <- addr(launcher),
         {:ok, auction} <- addr(auction),
         {:ok, dist} <-
           Launchpads.words(
             pad,
             :strategy,
             "distribution(address)",
             [auction],
             LabAbi.distribution_words(),
             block
           ),
         {:ok, [delay]} <- Launchpads.words(pad, :strategy, "START_DELAY_BLOCKS()", [], 1, block) do
      {:ok,
       %{
         launcher: launcher,
         auction: auction,
         created_block: LabAbi.distribution(dist).start_block - delay
       }}
    end
  end

  defp created(%{launchpad: :base_memestock} = pad, id, block) do
    with {:ok, [launcher, _, _, auction, _, sb | _]} <-
           Launchpads.words(
             pad,
             :contract,
             "launches(uint256)",
             [id],
             pad.shape.record_words,
             block
           ),
         {:ok, launcher} <- addr(launcher),
         {:ok, auction} <- addr(auction) do
      lead = StocksLaunchActions.schedule(:base, pad.shape.version).opens
      {:ok, %{launcher: launcher, auction: auction, created_block: sb - lead}}
    end
  end

  defp creation_tx(pad, id, blk) do
    topic0 =
      if pad.launchpad == :base_revstake,
        do: LaunchAbi.selector(:launch_created),
        else: Abi.topic0(StocksLabAbi.launch_created_signature())

    q = "0x" <> String.downcase(Integer.to_string(blk, 16))

    filter = %{
      address: pad.contract,
      fromBlock: q,
      toBlock: q,
      topics: [topic0, "0x" <> DefiCodec.hex_pad(id, 64)]
    }

    case Rpc.request("eth_getLogs", [filter], pad.opts) do
      {:ok, [%{"transactionHash" => h}]} when is_binary(h) -> {:ok, String.downcase(h)}
      {:ok, _} -> {:error, {:launch_log_not_found, id}}
      {:error, r} -> {:error, r}
    end
  end

  defp addr(w), do: with(:error <- Abi.word_address(w), do: {:error, :invalid_chain_response})
end
