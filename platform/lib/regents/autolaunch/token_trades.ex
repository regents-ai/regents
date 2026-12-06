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
  alias Regents.Autolaunch.{LabAbi, Token, TokenRevenue, TokenStake, TokenTrade}
  alias Regents.Chain.Refresh, as: ChainRefresh
  alias Regents.Repo

  @actor %System{}
  @unavailable ~w[chain_unavailable logs_unavailable header_unavailable headers_unavailable
    transactions_unavailable history_unavailable head_moved]a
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
      {:ok, tok} -> next_pass(tok, id)
      {:error, err} -> {:error, err}
    end
  end

  defp next_pass(tok, id) do
    case read(tok) do
      {:ok, :behind} ->
        {:snooze, 1}

      {:ok, :caught_up} ->
        {:snooze, 300}

      {:error, r} when r in @unavailable ->
        Logger.warning("Trades for token #{id} not read (#{r}); reading again in a minute")
        {:snooze, 60}

      {:error, r} ->
        {:error, r}
    end
  end

  @impl Oban.Worker
  def backoff(%Oban.Job{}), do: 60
  def jobs, do: Enum.map(LogScanner.listed_ids(Token, :trades), &new(%{token_id: &1.id}))

  @impl ChainRefresh
  def refresh(chain_id) do
    Token
    |> Ash.Query.filter(auction.chain_id == ^chain_id)
    |> LogScanner.refresh_listed(:trades, &new(%{token_id: &1}))
  end

  def read(tok) do
    with {:ok, v} <- venue(tok.auction),
         {:ok, head} <- Rpc.latest_block(v.opts),
         {:ok, pool} <- swap_source(v, tok.auction, head),
         {:ok, first} <- first_block(tok, pool, head, v.opts),
         :ok <- LogScanner.cursor_valid(tok.trades_next_block, tok.trades_last_hash, head, v.opts),
         {:ok, last, {logs, sp_logs}} <-
           logs(pool, first, min(first + @range - 1, head.number), v.opts),
         {:ok, hs} <- LogScanner.headers(logs ++ sp_logs, last, v.opts),
         {:ok, trades} <- LogScanner.map_ok(logs, &trade(tok, pool, hs, &1)),
         {st_logs, rev_logs} =
           Enum.split_with(sp_logs, &(LogScanner.topic0(&1) == LabAbi.topic(@staked))),
         {:ok, rev} <- LogScanner.map_ok(rev_logs, &revenue(tok, pool, hs, &1)),
         {:ok, stakes} <- LogScanner.map_ok(st_logs, &stake(tok, pool, hs, &1)),
         trades = Enum.reject(trades, &is_nil/1),
         {:ok, last, senders} <- traders(tok, first, last, trades, v.opts),
         {:ok, hs} <- LogScanner.ensure_header(hs, last, v.opts) do
      trades =
        for t <- trades,
            t.block_number <= last,
            do: Map.put(t, :trader, senders[t.transaction_hash])

      rev = Enum.filter(rev, &(&1.block_number <= last))
      stakes = for %{} = s <- stakes, s.block_number <= last, do: s

      tok
      |> commit(first, last, hs[last].hash, {trades, rev, stakes})
      |> indexed(tok, trades, last, head.number)
    else
      {:error, :cursor_changed} -> invalidate(tok)
      err -> err
    end
  end

  defp indexed(:ok, tok, trades, last, head) do
    cid = tok.auction.chain_id

    with {:ok, oldest} when is_integer(oldest) <- oldest_next_block(cid),
         do: LogScanner.emit_lag(:token_trades, cid, max(head - (oldest - 1), 0))

    if last == head, do: LogScanner.emit_recorded(:trade, cid, trades, tok.trades_next_block)
    {:ok, if(last == head, do: :caught_up, else: :behind)}
  end

  defp indexed(err, _, _, _, _), do: err

  defp oldest_next_block(cid) do
    Token
    |> Ash.Query.for_read(:listed, %{}, actor: @actor)
    |> Ash.Query.filter(auction.chain_id == ^cid)
    |> Ash.min(:trades_next_block, actor: @actor)
  end

  def decode_swap(%{"data" => "0x" <> data}, t0?) do
    case Base.decode16(data, case: :mixed) do
      {:ok, <<a0::signed-256, a1::signed-256, _::binary-size(128)>>} ->
        {tok, cur} = if t0?, do: {a0, a1}, else: {a1, a0}

        cond do
          tok == 0 or cur == 0 -> {:ok, nil}
          tok > 0 -> {:ok, %{side: :buy, token: tok, currency: -cur}}
          true -> {:ok, %{side: :sell, token: -tok, currency: cur}}
        end

      _ ->
        {:error, :invalid_swap}
    end
  end

  def decode_swap(_, _), do: {:error, :invalid_swap}

  def venue(a) do
    with {:ok, v} <- LogScanner.venue(a, "token trades"),
         do: {:ok, Map.take(v, [:module, :config, :opts])}
  end

  defp swap_source(%{module: Regents.Autolaunch.Robinhood.Lab} = v, a, head),
    do: Regents.Autolaunch.Robinhood.Pool.swap_source(a, v.config, head, v.opts)

  defp swap_source(v, a, head), do: Regents.Autolaunch.Pool.swap_source(a, v.config, head, v.opts)

  defp first_block(%{trades_next_block: n}, _, head, _) when is_integer(n),
    do: {:ok, min(n, head.number)}

  defp first_block(_, %{from_block: f}, head, _) when is_integer(f),
    do: {:ok, min(f, head.number)}

  defp first_block(tok, _, head, opts),
    do: Rpc.deployment_block(tok.auction.auction_address, head.number, opts)

  defp logs(pool, first, last, opts) do
    evs = if Map.has_key?(pool, :revenue_assets), do: [@staked, @revenue], else: [@staked]
    sp_topics = [Enum.map(evs, &LabAbi.topic/1)]

    LogScanner.narrow_range(first, last, fn from, to ->
      r = %{fromBlock: LogScanner.hex(from), toBlock: LogScanner.hex(to)}

      sw_f =
        Map.merge(r, %{address: pool.pool_manager, topics: [LabAbi.topic(@swap), pool.pool_id]})

      sp_f = Map.merge(r, %{address: pool.splitter, topics: sp_topics})

      with {:ok, swaps} <- LogScanner.get_logs(sw_f, opts),
           true <- from == to or Enum.count_until(swaps, 201) <= 200,
           {:ok, sp_logs} <- LogScanner.get_logs(sp_f, opts) do
        {:ok, {swaps, sp_logs}}
      else
        false -> :narrow
        err -> err
      end
    end)
  end

  defp stake(tok, pool, hs, log) do
    with false <- log["removed"],
         [_, "0x" <> acct] <- log["topics"],
         {:ok, <<0::96, staker::binary-size(20)>>} <- Base.decode16(acct, case: :mixed),
         "0x" <> data <- log["data"],
         {:ok, <<amt::256>>} <- Base.decode16(data, case: :mixed),
         {:ok, n} <- LogScanner.quantity(log["blockNumber"]),
         {:ok, i} <- LogScanner.quantity(log["logIndex"]),
         bh when is_binary(bh) <- log["blockHash"] do
      cond do
        String.downcase(bh) != hs[n].hash ->
          {:error, :head_moved}

        amt == 0 ->
          {:ok, nil}

        true ->
          {:ok,
           Map.merge(log_base(tok.id, hs[n], n, i, log), %{
             chain_id: tok.auction.chain_id,
             splitter: pool.splitter,
             staker: "0x" <> Base.encode16(staker, case: :lower),
             amount: Decimal.new(amt)
           })}
      end
    else
      _ -> {:error, :invalid_stake}
    end
  end

  def decode_revenue(%{"topics" => [_, "0x" <> w | _], "data" => "0x" <> data})
      when byte_size(w) == 64 do
    case Base.decode16(data, case: :mixed) do
      {:ok, <<gross::256, _::256, _::256, share::256, _::256>>} ->
        {:ok,
         %{
           asset: "0x" <> String.downcase(String.slice(w, 24, 40)),
           gross: gross,
           staker_share: share
         }}

      _ ->
        {:error, :invalid_revenue}
    end
  end

  def decode_revenue(_), do: {:error, :invalid_revenue}

  defp revenue(tok, pool, hs, log) do
    with {:ok, n, i, h} <- LogScanner.log_position(log, hs, :invalid_revenue),
         {:ok, rev} <- decode_revenue(log),
         {sym, dec} <- Map.get(pool.revenue_assets, rev.asset) do
      {:ok,
       Map.merge(log_base(tok.id, h, n, i, log), %{
         asset_symbol: sym,
         amount: Decimal.new(Rpc.format_units(rev.gross, dec)),
         staker_share: Decimal.new(Rpc.format_units(rev.staker_share, dec))
       })}
    else
      _ -> {:error, :invalid_revenue}
    end
  end

  defp traders(_, _, last, [], _), do: {:ok, last, %{}}

  defp traders(tok, first, last, trades, opts) do
    hashes = trades |> Enum.map(& &1.transaction_hash) |> Enum.uniq()

    saved =
      TokenTrade
      |> Ash.Query.for_read(:projection, %{}, actor: @actor)
      |> Ash.Query.filter(token_id == ^tok.id and transaction_hash in ^hashes)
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
    hashes = for {b, h} <- fresh, b <= last, uniq: true, do: h
    mid = div(first + last, 2)

    cond do
      hashes == [] ->
        {:ok, last, %{}}

      first < last and length(hashes) > @lookup_cap ->
        senders(fresh, first, mid, deadline, opts)

      true ->
        case lookups(hashes, budget(hashes, deadline), opts) do
          {:ok, found} -> {:ok, last, found}
          _ when first < last -> senders(fresh, first, mid, deadline, opts)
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

  defp lookups(_, b, _) when b <= 0, do: {:error, :transactions_unavailable}

  defp lookups(hashes, b, opts) do
    task =
      Task.Supervisor.async_nolink(Regents.Autolaunch.TaskSupervisor, fn ->
        LogScanner.read_each(
          hashes,
          &sender(&1, opts),
          @lookup_timeout,
          :transactions_unavailable
        )
      end)

    case Task.yield(task, b) || Task.shutdown(task, :brutal_kill) do
      {:ok, {:ok, found}} -> {:ok, found}
      _ -> {:error, :transactions_unavailable}
    end
  end

  defp sender(hash, opts) do
    case Rpc.request("eth_getTransactionByHash", [hash], opts) do
      {:ok, %{"from" => from}} ->
        norm =
          case Address.normalize(from),
            do: (
              {:ok, t} -> t
              :error -> nil
            )

        {:ok, {hash, norm}}

      _ ->
        {:error, :transaction_unavailable}
    end
  end

  defp trade(tok, pool, hs, log) do
    with {:ok, n, i, h} <- LogScanner.log_position(log, hs, :invalid_swap),
         [_, id | _] <- log["topics"],
         true <- String.downcase(id) == String.downcase(pool.pool_id),
         {:ok, sw} <- decode_swap(log, pool.token_is_currency0?) do
      {:ok,
       sw &&
         Map.merge(log_base(tok.id, h, n, i, log), %{
           side: sw.side,
           currency_amount: Decimal.new(Rpc.format_units(sw.currency, pool.currency_decimals)),
           currency_symbol: pool.currency_symbol,
           token_amount: Decimal.new(Rpc.format_units(sw.token, @token_decimals))
         })}
    else
      _ -> {:error, :invalid_swap}
    end
  end

  defp log_base(tid, h, n, i, log) do
    %{
      token_id: tid,
      transaction_hash: String.downcase(log["transactionHash"]),
      block_hash: h.hash,
      block_number: n,
      log_index: i,
      occurred_at: DateTime.from_unix!(h.timestamp)
    }
  end

  defp commit(tok, first, last, hash, {trades, rev, stakes}) do
    Repo.transaction(fn ->
      cur = locked(tok)
      read = MapSet.new(trades, &{&1.transaction_hash, &1.log_index})

      gone =
        TokenTrade
        |> Ash.Query.for_read(:projection, %{}, actor: @actor)
        |> Ash.Query.filter(token_id == ^tok.id and block_number >= ^first)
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

      LogScanner.purge(TokenRevenue, :token_id, tok.id, first)
      LogScanner.bulk_record!(rev, TokenRevenue)
      LogScanner.bulk_record!(stakes, TokenStake)

      %{notifications: notes} =
        Ash.bulk_create!(trades, TokenTrade, :record,
          actor: @actor,
          return_errors?: true,
          return_notifications?: true
        )

      {_, refreshed} =
        Ash.update!(cur, %{trades_next_block: last + 1, trades_last_hash: hash},
          actor: @actor,
          action: :refresh_trades,
          return_notifications?: true
        )

      Enum.filter(notes, &(&1.data.block_number >= (tok.trades_next_block || 0))) ++ refreshed
    end)
    |> LogScanner.notified(:ok)
  end

  defp invalidate(tok) do
    Repo.transaction(fn ->
      cur = locked(tok)
      for res <- [TokenTrade, TokenRevenue], do: LogScanner.purge(res, :token_id, tok.id, nil)

      Ash.update!(cur, %{trades_next_block: nil, trades_last_hash: nil},
        actor: @actor,
        action: :refresh_trades,
        return_notifications?: true
      )
    end)
    |> LogScanner.notified({:ok, :behind})
  end

  defp locked(tok) do
    cur =
      Token
      |> Ash.Query.for_read(:listed, %{}, actor: @actor)
      |> Ash.Query.filter(id == ^tok.id)
      |> Ash.Query.lock(:for_update)
      |> Ash.read_one!()

    if cur.trades_next_block != tok.trades_next_block, do: Repo.rollback(:superseded), else: cur
  end
end
