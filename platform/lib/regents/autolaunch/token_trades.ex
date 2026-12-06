defmodule Regents.Autolaunch.TokenTrades do
  @moduledoc false
  use Oban.Worker,
    queue: :autolaunch_chain,
    max_attempts: 20,
    unique: [keys: [:token_id], period: :infinity, states: :incomplete]

  @behaviour Regents.Chain.Refresh
  require Ash.Query
  require Logger

  alias RegentChain.Address
  alias Regents.Account.Actors.System
  alias Regents.Autolaunch.Chain.{LogScanner, Rpc}
  alias Regents.Autolaunch.{ChainWatch, LabAbi, Token, TokenRevenue, TokenStake, TokenTrade}
  alias Regents.Chain.Refresh, as: ChainRefresh
  alias Regents.Repo

  @actor %System{}
  @unavailable [
    :chain_unavailable,
    :logs_unavailable,
    :header_unavailable,
    :headers_unavailable,
    :transactions_unavailable,
    :history_unavailable,
    :head_moved
  ]
  @swap "Swap(bytes32,address,int128,int128,uint160,uint128,int24,uint24)"
  @revenue "RevenueRecognized(address,address,bytes32,uint256,uint256,uint256,uint256,uint256)"
  @staked "Staked(address,uint256)"
  @range 2_000
  @lookup_cap 40
  @round_budget 3_000
  @lookups_budget 60_000
  @lookup_timeout 5_000
  @token_decimals 18
  @topic "token_trades"

  def subscribe, do: Phoenix.PubSub.subscribe(Regents.PubSub, @topic)

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"token_id" => id}}) do
    if Regents.ProductActivity.active?(:autolaunch), do: perform_token(id), else: :ok
  end

  defp perform_token(id) do
    case Ash.get(Token, id, action: :trades, actor: @actor, not_found_error?: false) do
      {:ok, nil} -> {:cancel, :not_listed}
      {:ok, token} -> next_trade_pass(token, id)
      {:error, error} -> {:error, error}
    end
  end

  defp next_trade_pass(token, id) do
    case read(token) do
      {:ok, :behind} ->
        {:snooze, 1}

      {:ok, :caught_up} ->
        {:snooze, 300}

      {:error, reason} when reason in @unavailable ->
        Logger.warning("Trades for token #{id} not read (#{reason}); reading again in a minute")
        {:snooze, 60}

      {:error, reason} ->
        {:error, reason}
    end
  end

  @impl Oban.Worker
  def backoff(%Oban.Job{}), do: 60

  def jobs, do: Enum.map(listed(), &new(%{token_id: &1.id}))

  @impl ChainRefresh
  def refresh(chain_id) do
    if not Regents.Autolaunch.Prelaunch.read_only?() do
      Token
      |> Ash.Query.filter(auction.chain_id == ^chain_id)
      |> listed()
      |> Enum.each(&ChainWatch.soon(new(%{token_id: &1.id})))
    end

    :ok
  end

  defp listed(query \\ Token) do
    query
    |> Ash.Query.for_read(:trades, %{}, actor: @actor)
    |> Ash.Query.select([:id])
    |> Ash.read!()
  end

  def read(token) do
    with {:ok, venue} <- venue(token.auction),
         {:ok, head} <- Rpc.latest_block(venue.opts),
         {:ok, pool} <- swap_source(venue, token.auction, head),
         {:ok, first} <- first_block(token, pool, head, venue.opts),
         :ok <-
           LogScanner.cursor_valid(
             token.trades_next_block,
             token.trades_last_hash,
             head,
             venue.opts
           ),
         {:ok, last, {logs, splitter_logs}} <-
           logs(pool, first, min(first + @range - 1, head.number), venue.opts),
         {:ok, headers} <- LogScanner.headers(logs ++ splitter_logs, last, venue.opts),
         {:ok, trades} <- LogScanner.map_ok(logs, &trade(token, pool, headers, &1)),
         {stake_logs, revenue_logs} =
           Enum.split_with(splitter_logs, &(LogScanner.topic0(&1) == LabAbi.topic(@staked))),
         {:ok, revenue} <- LogScanner.map_ok(revenue_logs, &revenue(token, pool, headers, &1)),
         {:ok, stakes} <- LogScanner.map_ok(stake_logs, &stake(token, pool, headers, &1)),
         trades = Enum.reject(trades, &is_nil/1),
         {:ok, last, senders} <- traders(token, first, last, trades, venue.opts),
         {:ok, headers} <- LogScanner.ensure_header(headers, last, venue.opts) do
      trades =
        for t <- trades,
            t.block_number <= last,
            do: Map.put(t, :trader, senders[t.transaction_hash])

      revenue = Enum.filter(revenue, &(&1.block_number <= last))
      stakes = for %{} = s <- stakes, s.block_number <= last, do: s

      token
      |> commit(first, last, headers[last].hash, {trades, revenue, stakes})
      |> indexed(token, trades, last, head.number)
    else
      {:error, :cursor_changed} -> invalidate(token)
      {:error, reason} -> {:error, reason}
    end
  end

  defp indexed(:ok, token, trades, last, head) do
    chain_id = token.auction.chain_id

    with {:ok, oldest} when is_integer(oldest) <- oldest_next_block(chain_id),
         do: LogScanner.emit_lag(:token_trades, chain_id, max(head - (oldest - 1), 0))

    if last == head,
      do: LogScanner.emit_recorded(:trade, chain_id, trades, token.trades_next_block)

    {:ok, if(last == head, do: :caught_up, else: :behind)}
  end

  defp indexed(error, _, _, _, _), do: error

  defp oldest_next_block(chain_id) do
    Token
    |> Ash.Query.for_read(:listed, %{}, actor: @actor)
    |> Ash.Query.filter(auction.chain_id == ^chain_id)
    |> Ash.min(:trades_next_block, actor: @actor)
  end

  @spec decode_swap(map(), boolean()) ::
          {:ok, %{side: :buy | :sell, token: pos_integer(), currency: pos_integer()} | nil}
          | {:error, :invalid_swap}
  def decode_swap(%{"data" => "0x" <> data}, token_is_currency0?) do
    case Base.decode16(data, case: :mixed) do
      {:ok, <<a0::signed-256, a1::signed-256, _::binary-size(128)>>} ->
        {token, currency} = if token_is_currency0?, do: {a0, a1}, else: {a1, a0}

        cond do
          token == 0 or currency == 0 -> {:ok, nil}
          token > 0 -> {:ok, %{side: :buy, token: token, currency: -currency}}
          true -> {:ok, %{side: :sell, token: -token, currency: currency}}
        end

      _ ->
        {:error, :invalid_swap}
    end
  end

  def decode_swap(_, _), do: {:error, :invalid_swap}

  def venue(auction) do
    with {:ok, v} <- LogScanner.venue(auction, "token trades"),
         do: {:ok, Map.take(v, [:module, :config, :opts])}
  end

  defp swap_source(%{module: Regents.Autolaunch.Robinhood.Lab} = v, auction, head),
    do: Regents.Autolaunch.Robinhood.Pool.swap_source(auction, v.config, head, v.opts)

  defp swap_source(v, auction, head),
    do: Regents.Autolaunch.Pool.swap_source(auction, v.config, head, v.opts)

  defp first_block(%{trades_next_block: next}, _, head, _) when is_integer(next),
    do: {:ok, min(next, head.number)}

  defp first_block(_, %{from_block: from}, head, _) when is_integer(from),
    do: {:ok, min(from, head.number)}

  defp first_block(token, _, head, opts),
    do: Rpc.deployment_block(token.auction.auction_address, head.number, opts)

  defp logs(pool, first, last, opts) do
    LogScanner.narrow_range(first, last, fn from, to ->
      swap_filter = %{
        address: pool.pool_manager,
        fromBlock: LogScanner.hex(from),
        toBlock: LogScanner.hex(to),
        topics: [LabAbi.topic(@swap), pool.pool_id]
      }

      events = if Map.has_key?(pool, :revenue_assets), do: [@staked, @revenue], else: [@staked]

      splitter_filter = %{
        address: pool.splitter,
        fromBlock: LogScanner.hex(from),
        toBlock: LogScanner.hex(to),
        topics: [Enum.map(events, &LabAbi.topic/1)]
      }

      with {:ok, swaps} <- LogScanner.get_logs(swap_filter, opts),
           true <- from == to or Enum.count_until(swaps, 201) <= 200,
           {:ok, splitter_logs} <- LogScanner.get_logs(splitter_filter, opts) do
        {:ok, {swaps, splitter_logs}}
      else
        false -> :narrow
        error -> error
      end
    end)
  end

  defp stake(token, pool, headers, log) do
    with false <- log["removed"],
         [_staked, "0x" <> account] <- log["topics"],
         {:ok, <<0::96, staker::binary-size(20)>>} <- Base.decode16(account, case: :mixed),
         "0x" <> data <- log["data"],
         {:ok, <<amount::256>>} <- Base.decode16(data, case: :mixed),
         {:ok, number} <- LogScanner.quantity(log["blockNumber"]),
         {:ok, index} <- LogScanner.quantity(log["logIndex"]),
         block_hash when is_binary(block_hash) <- log["blockHash"] do
      cond do
        String.downcase(block_hash) != headers[number].hash ->
          {:error, :head_moved}

        amount == 0 ->
          {:ok, nil}

        true ->
          {:ok,
           %{
             token_id: token.id,
             chain_id: token.auction.chain_id,
             splitter: pool.splitter,
             staker: "0x" <> Base.encode16(staker, case: :lower),
             amount: Decimal.new(amount),
             transaction_hash: String.downcase(log["transactionHash"]),
             log_index: index,
             block_number: number,
             block_hash: headers[number].hash,
             occurred_at: DateTime.from_unix!(headers[number].timestamp)
           }}
      end
    else
      _ -> {:error, :invalid_stake}
    end
  end

  @spec decode_revenue(map()) ::
          {:ok, %{asset: String.t(), gross: non_neg_integer(), staker_share: non_neg_integer()}}
          | {:error, :invalid_revenue}
  def decode_revenue(%{"topics" => [_event, "0x" <> word | _], "data" => "0x" <> data})
      when byte_size(word) == 64 do
    case Base.decode16(data, case: :mixed) do
      {:ok, <<gross::256, _::256, _::256, staker_share::256, _::256>>} ->
        {:ok,
         %{
           asset: "0x" <> String.downcase(String.slice(word, 24, 40)),
           gross: gross,
           staker_share: staker_share
         }}

      _ ->
        {:error, :invalid_revenue}
    end
  end

  def decode_revenue(_), do: {:error, :invalid_revenue}

  defp revenue(token, pool, headers, log) do
    with {:ok, number, index, header} <- LogScanner.log_position(log, headers, :invalid_revenue),
         {:ok, rev} <- decode_revenue(log),
         {symbol, decimals} <- Map.get(pool.revenue_assets, rev.asset) do
      {:ok,
       %{
         token_id: token.id,
         transaction_hash: String.downcase(log["transactionHash"]),
         block_hash: header.hash,
         block_number: number,
         log_index: index,
         occurred_at: DateTime.from_unix!(header.timestamp),
         asset_symbol: symbol,
         amount: Decimal.new(Rpc.format_units(rev.gross, decimals)),
         staker_share: Decimal.new(Rpc.format_units(rev.staker_share, decimals))
       }}
    else
      _ -> {:error, :invalid_revenue}
    end
  end

  defp traders(_, _, last, [], _), do: {:ok, last, %{}}

  defp traders(token, first, last, trades, opts) do
    hashes = trades |> Enum.map(& &1.transaction_hash) |> Enum.uniq()

    saved =
      TokenTrade
      |> Ash.Query.for_read(:projection, %{}, actor: @actor)
      |> Ash.Query.filter(token_id == ^token.id and transaction_hash in ^hashes)
      |> Ash.Query.select([:transaction_hash, :log_index])
      |> Ash.read!()
      |> MapSet.new(&{&1.transaction_hash, &1.log_index})

    fresh =
      for t <- trades,
          {t.transaction_hash, t.log_index} not in saved,
          do: {t.block_number, t.transaction_hash}

    senders(fresh, first, last, :erlang.monotonic_time(:millisecond) + @lookups_budget, opts)
  end

  defp senders(fresh, first, last, deadline, opts) do
    hashes = for {block, hash} <- fresh, block <= last, uniq: true, do: hash
    narrower = div(first + last, 2)

    cond do
      hashes == [] ->
        {:ok, last, %{}}

      first < last and length(hashes) > @lookup_cap ->
        senders(fresh, first, narrower, deadline, opts)

      true ->
        case lookups(hashes, budget(hashes, deadline), opts) do
          {:ok, found} -> {:ok, last, found}
          _failed when first < last -> senders(fresh, first, narrower, deadline, opts)
          failed -> failed
        end
    end
  end

  defp budget(hashes, deadline) do
    rounds = div(length(hashes) + 3, 4) * @round_budget

    if length(hashes) > @lookup_cap,
      do: rounds,
      else: min(rounds, deadline - :erlang.monotonic_time(:millisecond))
  end

  defp lookups(_, budget, _) when budget <= 0, do: {:error, :transactions_unavailable}

  defp lookups(hashes, budget, opts) do
    task =
      Task.Supervisor.async_nolink(Regents.Autolaunch.TaskSupervisor, fn ->
        LogScanner.read_each(
          hashes,
          &sender(&1, opts),
          @lookup_timeout,
          :transactions_unavailable
        )
      end)

    case Task.yield(task, budget) || Task.shutdown(task, :brutal_kill) do
      {:ok, {:ok, found}} -> {:ok, found}
      _ -> {:error, :transactions_unavailable}
    end
  end

  defp sender(hash, opts) do
    case Rpc.request("eth_getTransactionByHash", [hash], opts) do
      {:ok, %{"from" => from}} ->
        {:ok,
         {hash,
          case(Address.normalize(from),
            do: (
              {:ok, t} -> t
              :error -> nil
            )
          )}}

      _ ->
        {:error, :transaction_unavailable}
    end
  end

  defp trade(token, pool, headers, log) do
    with {:ok, number, index, header} <- LogScanner.log_position(log, headers, :invalid_swap),
         [_swap, id | _] <- log["topics"],
         true <- String.downcase(id) == String.downcase(pool.pool_id),
         {:ok, swap} <- decode_swap(log, pool.token_is_currency0?) do
      {:ok,
       swap &&
         %{
           token_id: token.id,
           transaction_hash: String.downcase(log["transactionHash"]),
           block_hash: header.hash,
           block_number: number,
           log_index: index,
           occurred_at: DateTime.from_unix!(header.timestamp),
           side: swap.side,
           currency_amount: Decimal.new(Rpc.format_units(swap.currency, pool.currency_decimals)),
           currency_symbol: pool.currency_symbol,
           token_amount: Decimal.new(Rpc.format_units(swap.token, @token_decimals))
         }}
    else
      _ -> {:error, :invalid_swap}
    end
  end

  defp commit(token, first, last, hash, {trades, revenue, stakes}) do
    Repo.transaction(fn ->
      current = locked(token)
      read = MapSet.new(trades, &{&1.transaction_hash, &1.log_index})

      gone =
        TokenTrade
        |> Ash.Query.for_read(:projection, %{}, actor: @actor)
        |> Ash.Query.filter(token_id == ^token.id and block_number >= ^first)
        |> Ash.Query.select([:id, :transaction_hash, :log_index])
        |> Ash.read!()
        |> Enum.reject(&({&1.transaction_hash, &1.log_index} in read))
        |> Enum.map(& &1.id)

      if gone != [] do
        TokenTrade
        |> Ash.Query.for_read(:projection, %{}, actor: @actor)
        |> Ash.Query.filter(id in ^gone)
        |> Ash.bulk_destroy!(:purge, %{}, actor: @actor, strategy: :atomic, return_errors?: true)
      end

      purge(TokenRevenue, token.id, first)
      Ash.bulk_create!(revenue, TokenRevenue, :record, actor: @actor, return_errors?: true)
      Ash.bulk_create!(stakes, TokenStake, :record, actor: @actor, return_errors?: true)

      %{notifications: notifications} =
        Ash.bulk_create!(trades, TokenTrade, :record,
          actor: @actor,
          return_errors?: true,
          return_notifications?: true
        )

      {_token, refreshed} =
        Ash.update!(
          current,
          %{trades_next_block: last + 1, trades_last_hash: hash},
          actor: @actor,
          action: :refresh_trades,
          return_notifications?: true
        )

      Enum.filter(notifications, &(&1.data.block_number >= (token.trades_next_block || 0))) ++
        refreshed
    end)
    |> LogScanner.notified(:ok)
  end

  defp invalidate(token) do
    Repo.transaction(fn ->
      current = locked(token)
      for res <- [TokenTrade, TokenRevenue], do: purge(res, token.id, nil)

      Ash.update!(
        current,
        %{trades_next_block: nil, trades_last_hash: nil},
        actor: @actor,
        action: :refresh_trades,
        return_notifications?: true
      )
    end)
    |> LogScanner.notified({:ok, :behind})
  end

  defp purge(resource, token_id, first) do
    q =
      resource
      |> Ash.Query.for_read(:projection, %{}, actor: @actor)
      |> Ash.Query.filter(token_id == ^token_id)

    q = if first, do: Ash.Query.filter(q, block_number >= ^first), else: q
    Ash.bulk_destroy!(q, :purge, %{}, actor: @actor, strategy: :atomic, return_errors?: true)
  end

  defp locked(token) do
    current =
      Token
      |> Ash.Query.for_read(:listed, %{}, actor: @actor)
      |> Ash.Query.filter(id == ^token.id)
      |> Ash.Query.lock(:for_update)
      |> Ash.read_one!()

    if current.trades_next_block != token.trades_next_block,
      do: Repo.rollback(:superseded),
      else: current
  end
end
