defmodule Regents.Autolaunch.Stocks.Stock.SyncAdmissions do
  @moduledoc false
  require Logger
  alias Regents.Autolaunch.AuctionFinish.Launchpads
  alias Regents.Autolaunch.Chain.{Abi, LogScanner, Rpc}
  alias Regents.Autolaunch.{LabAbi, LabRpc}
  alias Regents.Autolaunch.Stocks.Assets

  @admitted %{
    base_memestock: "StockAdmitted(address,uint8)",
    robinhood_memestock: "StockAdmitted(address,uint8,address)"
  }
  @range_blocks 2_000
  @ranges_per_run 250
  @reorg_margin 1_000
  @log_read_ms :timer.minutes(3)
  @facts [:symbol, :name, :decimals, :route, :feed, :admitted]
  @actor %Regents.Account.Actors.System{}

  def run do
    if Regents.ProductActivity.active?(:autolaunch) do
      stop = System.monotonic_time(:millisecond) + @log_read_ms
      pads = Enum.filter(Launchpads.configured(), &is_map_key(@admitted, &1.launchpad))

      Enum.find(
        Enum.map(pads, &refresh_saved/1) ++ Enum.map(pads, &read_admitted(&1, stop)),
        :ok,
        &match?({:error, _}, &1)
      )
    else
      :ok
    end
  end

  defp refresh_saved(pad) do
    with {:ok, head} <- Rpc.latest_block(pad.opts),
         {:ok, saved} <- saved(pad) do
      {_, res} = record(pad, head, saved, Map.keys(saved))
      res
    end
  end

  defp read_admitted(pad, stop) do
    with {:ok, head} <- Rpc.latest_block(pad.opts),
         {:ok, scan} <-
           Regents.Autolaunch.stock_admission_scan(pad.chain_id, pad.contract, pad.run_id,
             actor: @actor
           ),
         {:ok, first} <- first_block(scan, pad, head),
         last = min(first + @range_blocks * @ranges_per_run - 1, head.number),
         {logged, next_blk, read} = logged_stocks(pad, first, last, stop),
         {:ok, saved} <- saved(pad),
         named =
           Enum.reject(
             MapSet.union(logged, if(scan, do: MapSet.new(scan.unread), else: MapSet.new())),
             &is_map_key(saved, &1)
           ),
         {unread, rec} = record(pad, head, saved, named),
         next_blk = if(scan, do: max(scan.next_block, next_blk), else: next_blk),
         {:ok, _} <-
           Regents.Autolaunch.advance_stock_admission_scan(
             %{
               chain_id: pad.chain_id,
               launchpad: pad.contract,
               run_id: pad.run_id,
               next_block: next_blk,
               unread: unread
             },
             actor: @actor
           ),
         :ok <- read,
         :ok <- rec,
         do:
           LogScanner.emit_lag(
             :stock_admissions,
             pad.chain_id,
             max(head.number + 1 - next_blk, 0)
           )
  end

  defp saved(pad) do
    with {:ok, stks} <- Regents.Autolaunch.chain_stocks(Assets.stock_chain_id(pad), actor: @actor),
         do: {:ok, Map.new(stks, &{&1.address, &1})}
  end

  defp first_block(nil, pad, head), do: Rpc.deployment_block(pad.contract, head.number, pad.opts)

  defp first_block(scan, _, head),
    do: {:ok, (scan.next_block - @reorg_margin) |> max(0) |> min(head.number)}

  defp logged_stocks(pad, first, last, stop) do
    first
    |> Stream.iterate(&(&1 + @range_blocks))
    |> Stream.take_while(&(&1 <= last))
    |> Enum.reduce_while({MapSet.new(), first, :ok}, fn from, {stks, _, :ok} ->
      to = min(from + @range_blocks - 1, last)

      with true <- System.monotonic_time(:millisecond) < stop,
           {:ok, found} <- range_stocks(pad, from, to) do
        {:cont, {MapSet.union(stks, found), to + 1, :ok}}
      else
        false -> {:halt, {stks, from, :ok}}
        {:error, r} -> {:halt, {stks, from, {:error, r}}}
      end
    end)
  end

  defp range_stocks(pad, from, to) do
    f = %{
      address: pad.contract,
      fromBlock: LogScanner.hex(from),
      toBlock: LogScanner.hex(to),
      topics: [Abi.topic0(Map.fetch!(@admitted, pad.launchpad))]
    }

    case Rpc.request("eth_getLogs", [f], pad.opts) do
      {:ok, logs} when is_list(logs) -> named_stocks(logs)
      {:ok, _} -> {:error, :invalid_chain_response}
      err -> err
    end
  end

  defp named_stocks(logs) do
    Enum.reduce_while(logs, {:ok, MapSet.new()}, fn log, {:ok, acc} ->
      case named_stock(log) do
        {:ok, s} -> {:cont, {:ok, MapSet.put(acc, s)}}
        :error -> {:halt, {:error, :invalid_chain_response}}
      end
    end)
  end

  defp named_stock(%{"topics" => [_, "0x" <> w | _]}) when byte_size(w) == 64 do
    case Integer.parse(w, 16) do
      {v, ""} -> Abi.word_address(v)
      _ -> :error
    end
  end

  defp named_stock(_), do: :error

  defp record(pad, head, saved, stks) do
    cid = Assets.stock_chain_id(pad)

    res =
      stks
      |> Task.async_stream(&{&1, admission(pad, &1, head)},
        max_concurrency: 4,
        ordered: false,
        timeout: 60_000,
        on_timeout: :kill_task,
        zip_input_on_exit: true
      )
      |> Enum.map(fn
        {:ok, {s, {:ok, adm}}} -> {s, write(cid, s, saved[s], adm)}
        {:ok, {s, {:error, r}}} -> {s, {:error, r}}
        {:exit, {s, _}} -> {s, {:error, :chain_unavailable}}
      end)

    if Enum.any?(res, &match?({_, {:ok, 1}}, &1)), do: Assets.changed()

    case for {s, {:error, r}} <- res, do: {s, r} do
      [] ->
        {[], :ok}

      [{_, r} | _] = failed ->
        unread = Enum.map(failed, &elem(&1, 0))
        Logger.warning("stocks not read on chain #{cid}: #{Enum.join(unread, ", ")}")
        {unread, {:error, r}}
    end
  end

  defp admission(pad, stk, head) do
    with {:ok, [adm, dec, rt]} <-
           LabRpc.abi_words(
             pad.contract,
             pad.abi,
             "stockAdmission(address)",
             [stk],
             3,
             head,
             pad.opts
           ) do
      case Abi.word_address(rt) do
        {:ok, r} -> facts(stk, adm == 1, dec, r, head, pad.opts)
        :error when rt == 0 -> {:ok, :never_admitted}
        :error -> {:error, :invalid_chain_response}
      end
    end
  end

  defp facts(stk, adm, dec, rt, head, opts) do
    with {:ok, [f]} <- Rpc.call_words(rt, LabAbi.selector("feed()"), head, 1, opts),
         {:ok, feed} <- feed_address(f),
         {:ok, name} <- Rpc.call_string(stk, LabAbi.selector("name()"), head, opts),
         {:ok, sym} <- Rpc.call_string(stk, LabAbi.selector("symbol()"), head, opts),
         do:
           {:ok, %{symbol: sym, name: name, decimals: dec, route: rt, feed: feed, admitted: adm}}
  end

  defp feed_address(0), do: {:ok, nil}

  defp feed_address(f),
    do: with(:error <- Abi.word_address(f), do: {:error, :invalid_chain_response})

  defp write(_, _, %{admitted: true} = s, :never_admitted),
    do: written(Regents.Autolaunch.withdraw_stock_admission(s, actor: @actor))

  defp write(_, _, _, :never_admitted), do: {:ok, 0}

  defp write(cid, stk, saved, f) do
    if saved && Map.take(saved, @facts) == f,
      do: {:ok, 0},
      else:
        f
        |> Map.merge(%{chain_id: cid, address: stk})
        |> Regents.Autolaunch.record_stock_admission(actor: @actor)
        |> written()
  end

  defp written({:ok, _}), do: {:ok, 1}
  defp written({:error, r}), do: {:error, r}
end
