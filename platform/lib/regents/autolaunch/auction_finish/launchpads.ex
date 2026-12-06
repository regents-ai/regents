defmodule Regents.Autolaunch.AuctionFinish.Launchpads do
  @moduledoc false

  alias RegentChain.Address
  alias Regents.Autolaunch.Chain.{Client, DefiCodec, Lifecycle, Rpc}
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
    with {:ok, next} <-
           Rpc.call_uint(
             pad.contract,
             LabAbi.encode(pad.abi, "nextLaunchId()", []),
             block,
             pad.opts
           ),
         do: {:ok, next - 1}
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
    case Rpc.call_uint(
           pad.contract,
           LabAbi.encode(pad.abi, "launchIdOfAuction(address)", [auction]),
           block,
           pad.opts
         ) do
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
         {:ok, st} <- finish_state(d.lifecycle) do
      {:ok, %{auction: auction, migration_block: d.migration_block, state: st}}
    end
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

  defp memestock(c, ver) do
    with {:ok, cts} <- StocksLab.contracts(c, ver) do
      {:ok,
       %{
         launchpad: :base_memestock,
         chain_id: c.chain_id,
         run_id: c.run_id,
         chain: Client.chain(c),
         contract: cts.launchpad,
         abi: cts.abis["launchpad"],
         shape: cts,
         records: StocksLabAbi,
         opts: StocksLab.rpc_opts(c, @scope)
       }}
    end
  end

  defp robinhood({:ok, c}, ver) do
    with {:ok, cts} <- RobinhoodLab.contracts(c, ver) do
      {:ok,
       %{
         launchpad: :robinhood_memestock,
         chain_id: c.chain_id,
         run_id: c.run_id,
         chain: Client.chain(c),
         contract: cts.launchpad,
         abi: cts.abis["launchpad"],
         shape: cts,
         records: RobinhoodLabAbi,
         opts: RobinhoodLab.rpc_opts(c)
       }}
    end
  end

  defp robinhood(err, _), do: err

  defp finish_state(lc) do
    case Lifecycle.fetch(lc) do
      {:ok, :active} -> {:ok, :running}
      {:ok, fin} when fin in [:graduated, :failed] -> {:ok, fin}
      _ -> {:error, :launch_not_found}
    end
  end
end
