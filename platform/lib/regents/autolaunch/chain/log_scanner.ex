defmodule Regents.Autolaunch.Chain.LogScanner do
  @moduledoc false

  alias RegentChain.Abi, as: ChainAbi
  alias Regents.Autolaunch.Chain.{Abi, Rpc}
  alias Regents.Autolaunch.{Lab, LabRpc}
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Stocks.Lab, as: StocksLab

  def hex(value), do: "0x" <> (value |> max(0) |> Integer.to_string(16) |> String.downcase())

  def word_hex(value),
    do:
      "0x" <> (value |> Integer.to_string(16) |> String.downcase() |> String.pad_leading(64, "0"))

  def quantity(value) do
    case ChainAbi.quantity(value) do
      {:ok, number} -> {:ok, number}
      :error -> {:error, :invalid_quantity}
    end
  end

  def address_topic(address) do
    "0x" <>
      (address |> String.trim_leading("0x") |> String.downcase() |> String.pad_leading(64, "0"))
  end

  def topic_address("0x000000000000000000000000" <> address) when byte_size(address) == 40,
    do: {:ok, "0x" <> String.downcase(address)}

  def topic_address(_topic), do: :error

  def word_address(word) do
    case Abi.word_address(word) do
      {:ok, address} -> {:ok, address}
      :error -> {:error, :invalid_chain_response}
    end
  end

  def words("0x" <> data) when rem(byte_size(data), 64) == 0 do
    case Base.decode16(data, case: :mixed) do
      {:ok, bytes} -> {:ok, for(<<word::256 <- bytes>>, do: word)}
      :error -> {:error, :invalid_word}
    end
  end

  def words(_data), do: {:error, :invalid_word}

  def topic0(%{"topics" => [topic | _]}) when is_binary(topic), do: String.downcase(topic)
  def topic0(_log), do: nil

  def map_ok(items, read) do
    items
    |> Enum.reduce_while({:ok, []}, fn item, {:ok, acc} ->
      case read.(item) do
        {:ok, value} -> {:cont, {:ok, [value | acc]}}
        error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, acc} -> {:ok, Enum.reverse(acc)}
      error -> error
    end
  end

  def read_each(keys, read, timeout, error) do
    keys
    |> Enum.uniq()
    |> Task.async_stream(read, max_concurrency: 4, timeout: timeout, on_timeout: :kill_task)
    |> Enum.reduce_while({:ok, %{}}, fn
      {:ok, {:ok, {key, value}}}, {:ok, acc} -> {:cont, {:ok, Map.put(acc, key, value)}}
      _, _ -> {:halt, {:error, error}}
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
      {:ok, result} -> {:ok, last, result}
      _ when first < last -> narrow_range(first, div(first + last, 2), read)
      :narrow -> {:error, :logs_unavailable}
      error -> error
    end
  end

  def scan_ranges(first, last, range_blocks, stop_at_ms, read_range) do
    first
    |> Stream.iterate(&(&1 + range_blocks))
    |> Stream.take_while(&(&1 <= last))
    |> Enum.reduce_while({MapSet.new(), first, :ok}, fn from, {found, _next, :ok} ->
      to = min(from + range_blocks - 1, last)

      with true <- System.monotonic_time(:millisecond) < stop_at_ms,
           {:ok, batch} <- read_range.(from, to) do
        {:cont, {MapSet.union(found, batch), to + 1, :ok}}
      else
        false -> {:halt, {found, from, :ok}}
        {:error, reason} -> {:halt, {found, from, {:error, reason}}}
      end
    end)
  end

  def header(number, opts) do
    with {:ok, %{"hash" => hash, "timestamp" => timestamp}} <-
           Rpc.request("eth_getBlockByNumber", [hex(number), false], opts),
         true <- Rpc.valid_hash?(hash),
         {:ok, seconds} <- quantity(timestamp) do
      {:ok, %{hash: String.downcase(hash), timestamp: seconds}}
    else
      _ -> {:error, :header_unavailable}
    end
  end

  def headers(logs, last, opts) do
    with {:ok, numbers} <- map_ok(logs, &quantity(&1["blockNumber"])),
         do:
           read_each(numbers ++ [last], &numbered_header(&1, opts), 15_000, :headers_unavailable)
  end

  def ensure_header(headers, last, _opts) when is_map_key(headers, last), do: {:ok, headers}

  def ensure_header(headers, last, opts) do
    with {:ok, value} <- header(last, opts), do: {:ok, Map.put(headers, last, value)}
  end

  def cursor_valid(nil, _last_hash, _head, _opts), do: :ok

  def cursor_valid(next, _last_hash, %{number: head}, _opts) when next > head + 1,
    do: {:error, :head_moved}

  def cursor_valid(next, last_hash, _head, opts) do
    case header(next - 1, opts) do
      {:ok, %{hash: ^last_hash}} -> :ok
      {:ok, _other} -> {:error, :cursor_changed}
      _ -> {:error, :history_unavailable}
    end
  end

  def log_position(log, headers, error) do
    with false <- log["removed"],
         {:ok, number} <- quantity(log["blockNumber"]),
         {:ok, index} <- quantity(log["logIndex"]),
         block_hash when is_binary(block_hash) <- log["blockHash"],
         true <- String.downcase(block_hash) == headers[number].hash do
      {:ok, number, index, headers[number]}
    else
      _ -> {:error, error}
    end
  end

  def venue(%{chain_id: chain, kind: kind}, scope) do
    {module, network} =
      cond do
        RobinhoodLab.chain?(chain) -> {RobinhoodLab, :robinhood}
        kind == :stocks -> {StocksLab, :base}
        true -> {Lab, :base}
      end

    with {:ok, config} <- module.current(),
         true <- config.chain_id == chain do
      opts = if module == Lab, do: LabRpc.opts(config, scope), else: module.rpc_opts(config)
      {:ok, %{module: module, config: config, opts: opts, chain: network}}
    else
      _unavailable -> {:error, :chain_unavailable}
    end
  end

  def emit_lag(indexer, chain_id, blocks) do
    :telemetry.execute(
      [:regents, :indexer, :lag],
      %{blocks: blocks},
      %{indexer: indexer, chain_id: chain_id}
    )
  end

  def emit_recorded(kind, chain_id, events, next_block) when is_integer(next_block) do
    now = DateTime.utc_now()

    for %{block_number: number, occurred_at: at} <- events,
        number >= next_block,
        do:
          :telemetry.execute(
            [:regents, :chain_event, :recorded],
            %{delay_ms: DateTime.diff(now, at, :millisecond)},
            %{kind: kind, chain_id: chain_id}
          )

    :ok
  end

  def emit_recorded(_kind, _chain_id, _events, _next_block), do: :ok

  def notified({:ok, {_updated, notifications}}, answer) when is_list(notifications) do
    Ash.Notifier.notify(notifications)
    answer
  end

  def notified({:ok, notifications}, answer) when is_list(notifications) do
    Ash.Notifier.notify(notifications)
    answer
  end

  def notified(error, _answer), do: error

  defp numbered_header(number, opts) do
    with {:ok, value} <- header(number, opts), do: {:ok, {number, value}}
  end
end
