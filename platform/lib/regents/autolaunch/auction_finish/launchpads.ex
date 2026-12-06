defmodule Regents.Autolaunch.AuctionFinish.Launchpads do
  @moduledoc false
  require Logger
  alias RegentChain.Address
  alias Regents.Autolaunch.Chain.{Client, DefiCodec, Rpc}
  alias Regents.Autolaunch.{Lab, LabAbi, LabRpc}
  alias Regents.Autolaunch.Robinhood.BlockClock
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Robinhood.LabAbi, as: RobinhoodLabAbi
  alias Regents.Autolaunch.Stocks.Lab, as: StocksLab
  alias Regents.Autolaunch.Stocks.LabAbi, as: StocksLabAbi

  @scope "auction finisher"

  def configured do
    [
      Lab.configured?() && {:ok, revstake(Lab.current!())},
      StocksLab.configured?() &&
        with({:ok, c} <- StocksLab.current(), do: memestock(c, c.version)),
      RobinhoodLab.configured?() && robinhood(RobinhoodLab.current(), :v2)
    ]
    |> Enum.flat_map(fn
      {:ok, pad} -> [pad]
      _ -> []
    end)
  end

  def discover_all(pads, discover) do
    case Enum.flat_map(pads, discover) do
      [] -> :ok
      unrecorded -> {:error, {:launches_not_recorded, unrecorded}}
    end
  end

  def unrecorded(prefix, pad, which, r) do
    label = if which == :launchpad, do: "launchpad", else: "launch #{which}"

    Logger.warning(
      "#{prefix}: #{pad.launchpad} #{label} on chain #{pad.chain_id} not recorded: #{inspect(r)}"
    )

    {pad.launchpad, pad.chain_id, which}
  end

  def for_auction(%{chain_id: cid, kind: kind, contracts_version: ver}) do
    cond do
      RobinhoodLab.chain?(cid) ->
        robinhood(RobinhoodLab.current(), ver)

      cid != Lab.chain_id() ->
        {:error, :chain_not_described}

      kind == :agent ->
        with({:ok, c} <- Lab.current(), {:ok, l} <- Lab.contracts(c, ver), do: {:ok, revstake(l)})

      kind == :stocks ->
        with({:ok, c} <- StocksLab.current(), do: memestock(c, ver))
    end
  end

  def for_launch!(%{chain_id: cid, contract: contract}) do
    Enum.find(configured() ++ earlier(), &(&1.chain_id == cid and &1.contract == contract)) ||
      raise "no described launchpad is #{contract} on chain #{cid}"
  end

  def clock(%{launchpad: :robinhood_memestock} = pad, block), do: BlockClock.read(block, pad.opts)
  def clock(_, block), do: {:ok, block.number}

  def last_launch_id(pad, block) do
    with {:ok, next} <- call_uint(pad, "nextLaunchId()", [], block), do: {:ok, next - 1}
  end

  def launch(%{launchpad: :base_revstake} = pad, id, block) do
    with {:ok, w} <- words(pad, :contract, "launches(uint256)", [id], 5, block),
         do: distribution(pad, DefiCodec.word_address(Enum.at(w, 2)), block)
  end

  def launch(pad, id, block) do
    with {:ok, w} <-
           words(pad, :contract, "launches(uint256)", [id], pad.shape.record_words, block),
         l = pad.records.record(pad.shape, w),
         {:ok, st} <- finish_state(l.lifecycle) do
      {:ok,
       %{
         auction: DefiCodec.word_address(l.auction),
         migration_block: l.migration_block,
         state: st
       }}
    end
  end

  def launch_of_auction(%{launchpad: :base_revstake} = pad, auction, block),
    do: distribution(pad, auction, block)

  def launch_of_auction(pad, auction, block) do
    with {:ok, id} <- launch_id_of_auction(pad, auction, block),
         {:ok, l} <- launch(pad, id, block),
         true <- Address.equal?(l.auction, auction) || {:error, :launch_not_found},
         do: {:ok, Map.put(l, :launch_id, id)}
  end

  def migrate_call(%{launchpad: :base_revstake} = pad, l),
    do: %{
      to: pad.strategy,
      data: LabAbi.encode(pad.strategy_abi, "migrate(address)", [l.auction])
    }

  def migrate_call(pad, l),
    do: %{to: pad.contract, data: LabAbi.encode(pad.abi, "migrate(uint256)", [l.launch_id])}

  def words(pad, :contract, sig, args, n, block),
    do: Rpc.call_words(pad.contract, LabAbi.encode(pad.abi, sig, args), block, n, pad.opts)

  def words(pad, :strategy, sig, args, n, block),
    do:
      Rpc.call_words(pad.strategy, LabAbi.encode(pad.strategy_abi, sig, args), block, n, pad.opts)

  defp call_uint(pad, sig, args, block),
    do: Rpc.call_uint(pad.contract, LabAbi.encode(pad.abi, sig, args), block, pad.opts)

  defp earlier do
    rev =
      if Lab.configured?(),
        do: for({:ok, v2} <- [Lab.contracts(Lab.current!(), :v2)], do: revstake(v2)),
        else: []

    mem =
      if StocksLab.configured?(),
        do: for(v <- [:v1, :v2], {:ok, p} <- [memestock(StocksLab.current!(), v)], do: p),
        else: []

    rev ++ mem
  end

  defp launch_id_of_auction(pad, auction, block) do
    case call_uint(pad, "launchIdOfAuction(address)", [auction], block) do
      {:ok, 0} -> {:error, :launch_not_found}
      res -> res
    end
  end

  defp distribution(pad, auction, block) do
    with {:ok, w} <-
           words(
             pad,
             :strategy,
             "distribution(address)",
             [auction],
             LabAbi.distribution_words(),
             block
           ),
         d = LabAbi.distribution(w),
         {:ok, st} <- finish_state(d.lifecycle),
         do: {:ok, %{auction: auction, migration_block: d.migration_block, state: st}}
  end

  defp revstake(c) do
    %{
      launchpad: :base_revstake,
      chain_id: c.chain_id,
      chain: Client.chain(c),
      contract: Lab.address!(c, :factory),
      abi: Lab.abi!(c, :factory),
      strategy: Lab.address!(c, :strategy),
      strategy_abi: Lab.abi!(c, :strategy),
      opts: LabRpc.opts(c, @scope)
    }
  end

  defp memestock(c, ver),
    do:
      memestock_pad(
        :base_memestock,
        c,
        StocksLab.contracts(c, ver),
        StocksLabAbi,
        StocksLab.rpc_opts(c, @scope)
      )

  defp robinhood({:ok, c}, ver),
    do:
      memestock_pad(
        :robinhood_memestock,
        c,
        RobinhoodLab.contracts(c, ver),
        RobinhoodLabAbi,
        RobinhoodLab.rpc_opts(c)
      )

  defp robinhood(err, _), do: err

  defp memestock_pad(kind, c, {:ok, cts}, records, opts) do
    {:ok,
     %{
       launchpad: kind,
       chain_id: c.chain_id,
       run_id: c.run_id,
       chain: Client.chain(c),
       contract: cts.launchpad,
       abi: cts.abis["launchpad"],
       shape: cts,
       records: records,
       opts: opts
     }}
  end

  defp memestock_pad(_, _, err, _, _), do: err

  defp finish_state(lc) do
    case LabAbi.lifecycle(lc) do
      {:ok, :active} -> {:ok, :running}
      {:ok, fin} when fin in [:graduated, :failed] -> {:ok, fin}
      _ -> {:error, :launch_not_found}
    end
  end
end
