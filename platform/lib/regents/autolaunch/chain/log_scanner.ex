defmodule Regents.Autolaunch.Chain.LogScanner do
  @moduledoc false
  require Ash.Query
  alias RegentChain.Abi, as: ChainAbi
  alias Regents.Account.Actors.System
  alias Regents.Autolaunch.Chain.{Abi, Rpc}
  alias Regents.Autolaunch.{ChainWatch, Lab, LabRpc, Prelaunch}
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Stocks.Lab, as: StocksLab
  alias Regents.BoundedTask

  @actor %System{}

  def hex(v), do: "0x" <> (v |> max(0) |> Integer.to_string(16) |> String.downcase())

  def word_hex(v),
    do: "0x" <> (v |> Integer.to_string(16) |> String.downcase() |> String.pad_leading(64, "0"))

  def quantity(v) do
    case ChainAbi.quantity(v) do
      {:ok, n} -> {:ok, n}
      :error -> {:error, :invalid_quantity}
    end
  end

  def address_topic(addr),
    do:
      "0x" <>
        (addr |> String.trim_leading("0x") |> String.downcase() |> String.pad_leading(64, "0"))

  def topic_address("0x000000000000000000000000" <> addr) when byte_size(addr) == 40,
    do: {:ok, "0x" <> String.downcase(addr)}

  def topic_address(_), do: :error

  def word_address(w) do
    case Abi.word_address(w) do
      {:ok, a} -> {:ok, a}
      :error -> {:error, :invalid_chain_response}
    end
  end

  def words("0x" <> data) when rem(byte_size(data), 64) == 0 do
    case Base.decode16(data, case: :mixed) do
      {:ok, bytes} -> {:ok, for(<<w::256 <- bytes>>, do: w)}
      :error -> {:error, :invalid_word}
    end
  end

  def words(_), do: {:error, :invalid_word}
  def topic0(%{"topics" => [t | _]}) when is_binary(t), do: String.downcase(t)
  def topic0(_), do: nil

  def map_ok(items, read) do
    items
    |> Enum.reduce_while({:ok, []}, fn item, {:ok, acc} ->
      case read.(item) do
        {:ok, v} -> {:cont, {:ok, [v | acc]}}
        err -> {:halt, err}
      end
    end)
    |> case do
      {:ok, acc} -> {:ok, Enum.reverse(acc)}
      err -> err
    end
  end

  def read_each(keys, read, timeout, err) do
    keys
    |> Enum.uniq()
    |> BoundedTask.async_stream(read,
      max_concurrency: 4,
      timeout: timeout,
      on_timeout: :kill_task
    )
    |> Enum.reduce_while({:ok, %{}}, fn
      {:ok, {:ok, {k, v}}}, {:ok, acc} -> {:cont, {:ok, Map.put(acc, k, v)}}
      _, _ -> {:halt, {:error, err}}
    end)
  end

  def get_logs(filter, opts) do
    case Rpc.request("eth_getLogs", [filter], opts) do
      {:ok, rows} when is_list(rows) -> {:ok, rows}
      _ -> {:error, :logs_unavailable}
    end
  end

  def narrow_range(first, last, read) do
    case read.(first, last) do
      {:ok, res} -> {:ok, last, res}
      _ when first < last -> narrow_range(first, div(first + last, 2), read)
      :narrow -> {:error, :logs_unavailable}
      err -> err
    end
  end

  def header(num, opts) do
    with {:ok, %{"hash" => h, "timestamp" => ts}} <-
           Rpc.request("eth_getBlockByNumber", [hex(num), false], opts),
         true <- Rpc.valid_hash?(h),
         {:ok, s} <- quantity(ts) do
      {:ok, %{hash: String.downcase(h), timestamp: s}}
    else
      _ -> {:error, :header_unavailable}
    end
  end

  def headers(logs, last, opts) do
    with {:ok, nums} <- map_ok(logs, &quantity(&1["blockNumber"])),
         do: read_each(nums ++ [last], &numbered_header(&1, opts), 15_000, :headers_unavailable)
  end

  def ensure_header(hs, last, _opts) when is_map_key(hs, last), do: {:ok, hs}

  def ensure_header(hs, last, opts) do
    with {:ok, v} <- header(last, opts), do: {:ok, Map.put(hs, last, v)}
  end

  def cursor_valid(nil, _, _, _), do: :ok
  def cursor_valid(next, _, %{number: head}, _) when next > head + 1, do: {:error, :head_moved}

  def cursor_valid(next, last_hash, _, opts) do
    case header(next - 1, opts) do
      {:ok, %{hash: ^last_hash}} -> :ok
      {:ok, _} -> {:error, :cursor_changed}
      _ -> {:error, :history_unavailable}
    end
  end

  def log_position(log, hs, err) do
    with false <- log["removed"],
         {:ok, num} <- quantity(log["blockNumber"]),
         {:ok, idx} <- quantity(log["logIndex"]),
         bh when is_binary(bh) <- log["blockHash"],
         true <- String.downcase(bh) == hs[num].hash do
      {:ok, num, idx, hs[num]}
    else
      _ -> {:error, err}
    end
  end

  def venue(%{chain_id: chain, kind: kind}, scope) do
    {mod, net} =
      cond do
        RobinhoodLab.chain?(chain) -> {RobinhoodLab, :robinhood}
        kind == :stocks -> {StocksLab, :base}
        true -> {Lab, :base}
      end

    with {:ok, c} <- mod.current(),
         true <- c.chain_id == chain do
      opts = if mod == Lab, do: LabRpc.opts(c, scope), else: mod.rpc_opts(c)
      {:ok, %{module: mod, config: c, opts: opts, chain: net}}
    else
      _ -> {:error, :chain_unavailable}
    end
  end

  def listed_ids(query, action) do
    query
    |> Ash.Query.for_read(action, %{}, actor: @actor)
    |> Ash.Query.select([:id])
    |> Ash.read!()
  end

  def refresh_listed(query, action, job_fn) do
    unless Prelaunch.read_only?() do
      query |> listed_ids(action) |> Enum.each(&ChainWatch.soon(job_fn.(&1.id)))
    end

    :ok
  end

  def purge(res, field, id, first) do
    q =
      res
      |> Ash.Query.for_read(:projection, %{}, actor: @actor)
      |> Ash.Query.filter(^[{field, id}])

    q = if first, do: Ash.Query.filter(q, block_number >= ^first), else: q
    Ash.bulk_destroy!(q, :purge, %{}, actor: @actor, strategy: :atomic, return_errors?: true)
  end

  def bulk_record!(rows, res),
    do: Ash.bulk_create!(rows, res, :record, actor: @actor, return_errors?: true)

  def emit_lag(idx, chain_id, blocks),
    do:
      :telemetry.execute([:regents, :indexer, :lag], %{blocks: blocks}, %{
        indexer: idx,
        chain_id: chain_id
      })

  def emit_recorded(kind, chain_id, events, next_blk) when is_integer(next_blk) do
    now = DateTime.utc_now()

    for %{block_number: n, occurred_at: at} <- events, n >= next_blk do
      :telemetry.execute(
        [:regents, :chain_event, :recorded],
        %{delay_ms: max(DateTime.diff(now, at, :millisecond), 0)},
        %{kind: kind, chain_id: chain_id}
      )
    end

    :ok
  end

  def emit_recorded(_, _, _, _), do: :ok

  def notified({:ok, {_upd, notes}}, ans) when is_list(notes) do
    Ash.Notifier.notify(notes)
    ans
  end

  def notified({:ok, notes}, ans) when is_list(notes) do
    Ash.Notifier.notify(notes)
    ans
  end

  def notified(err, _), do: err

  defp numbered_header(num, opts) do
    with {:ok, v} <- header(num, opts), do: {:ok, {num, v}}
  end
end
