defmodule Regents.Autolaunch.Options.Adapters.GreekHoldings do
  @moduledoc false

  alias RegentChain.Call
  alias Regents.Autolaunch.Chain.{DefiCodec, Multicall, Rpc}
  alias Regents.Autolaunch.Options.{Config, Math}

  @getters ~w[option() collateral() consideration() expirationDate() exerciseDeadline() isPut() isEuro() strike() decimals() consDecimals() feeBps() consBacked()]
  @check_count length(@getters) + 4

  # Greek v1.3 and v1.4 share these reads. The public catalogue is discovery
  # only. A trade history misses transfers of either ERC-20, and may outlive both.
  def read(wallet, catalog, opts) do
    known = Config.active_factories() ++ Config.retired_factories()
    series = Enum.filter(catalog.series, &supported?(&1, known))
    partial = catalog.incomplete or length(series) != length(catalog.series)
    rpc = Keyword.take(opts, [:rpc_url]) ++ [expected_chain_id: Config.base_chain_id()]

    with {:ok, block} <- Rpc.latest_block(rpc),
         {:ok, positions, incomplete} <- holdings(series, wallet, block, rpc),
         {:ok, true} <- Rpc.canonical?(block, rpc) do
      partial = partial or incomplete

      {:ok,
       %{
         positions: positions,
         partial: partial,
         dealer_offline: Map.get(catalog, :dealer_offline, false),
         status: if(partial, do: "partial", else: "ok"),
         source_time: timestamp(block)
       }}
    else
      _ -> {:error, :chain_unavailable}
    end
  end

  defp supported?(row, known) do
    row.chain_id == Config.base_chain_id() and row.factory in known and
      row.option_type in ["call", "put"] and row.style == "european" and
      match?({:ok, _}, Config.normalize_address(row.instrument)) and
      match?({:ok, _}, Config.normalize_address(row.receipt))
  end

  defp holdings(series, wallet, block, rpc) do
    data = Call.encode("balancesOf(address)", [wallet])
    reads = Enum.map(series, &{&1.instrument, data})

    with {:ok, balances} <- balances(reads, block, rpc) do
      held =
        for {row, <<collateral::256, funds::256, long::256, receipt::256>>} <-
              Enum.zip(series, balances),
            long > 0 or receipt > 0,
            do: %{row: row, collateral: collateral, funds: funds, long: long, receipt: receipt}

      incomplete = Enum.any?(balances, &(not match?(<<_::1024>>, &1)))

      checked_holdings(held, wallet, block, rpc, incomplete)
    end
  end

  defp checked_holdings(held, wallet, block, rpc, incomplete) do
    with {:ok, results} <- Multicall.read(Enum.flat_map(held, &checks/1), block, rpc),
         checked = Enum.zip_with(held, Enum.chunk_every(results, @check_count), &verify/2),
         verified = Enum.reject(checked, &is_nil/1),
         {:ok, positions} <- payouts(verified, wallet, block, rpc) do
      {:ok, positions, incomplete or length(positions) != length(held)}
    end
  end

  @balance_batch_size 64

  # A Base node can report a new head before its read replicas know it.
  # Retry once on the same hash, never combine answers from different heads.
  defp balances([], _block, _rpc), do: {:ok, []}

  defp balances(reads, block, rpc) do
    reads
    |> Enum.chunk_every(@balance_batch_size)
    |> Enum.reduce_while({:ok, []}, fn batch, {:ok, acc} ->
      case read_batch_with_retry(batch, block, rpc) do
        {:ok, results} -> {:cont, {:ok, acc ++ results}}
        error -> {:halt, error}
      end
    end)
  end

  defp read_batch_with_retry(batch, block, rpc) do
    case Multicall.read(batch, block, rpc) do
      {:error, :chain_unavailable} ->
        Process.sleep(500)
        with {:ok, true} <- Rpc.canonical?(block, rpc), do: Multicall.read(batch, block, rpc)

      result ->
        result
    end
  end

  # Confirm factory membership and both sides of the pair before using any
  # balances. Read terms, pause bits, payment and backing at the same block.
  defp checks(%{row: row, long: long}) do
    [
      {row.factory, Call.encode("receipts(address)", [row.receipt])},
      {row.factory, Call.encode("pausedActions()", [])},
      {row.instrument, Call.encode("receipt()", [])},
      {row.receipt, Call.encode("toConsideration(uint256,bool)", [long, true])}
      | Enum.map(@getters, &{row.receipt, Call.encode(&1, [])})
    ]
  end

  defp verify(%{row: row} = holding, words) do
    with {:ok,
          [
            1,
            mask,
            receipt,
            payment,
            option,
            col,
            cons,
            opens,
            closes,
            put,
            1,
            strike,
            decimals,
            cons_decimals,
            fee,
            backed
          ]} <- DefiCodec.each(words, &DefiCodec.uint/1),
         true <-
           DefiCodec.word_address(receipt) == row.receipt and
             DefiCodec.word_address(option) == row.instrument,
         true <-
           DefiCodec.word_address(col) == row.collateral and
             DefiCodec.word_address(cons) == row.settlement_asset,
         true <-
           opens == row.expiry_s and closes == row.exercise_deadline_s and
             to_string(strike) == row.strike_raw,
         true <- decimals == row.collateral_decimals and cons_decimals == row.settlement_decimals,
         true <- pair?(row, put) do
      Map.merge(holding, %{
        mask: mask,
        payment: payment,
        fee: fee,
        backed: min(holding.receipt, backed)
      })
    else
      _ -> nil
    end
  end

  defp pair?(%{option_type: "call"} = row, 0),
    do: row.collateral == row.underlying and row.settlement_asset == Config.usdc_address()

  defp pair?(%{option_type: "put"} = row, 1),
    do: row.collateral == Config.usdc_address() and row.settlement_asset == row.underlying

  defp pair?(_, _), do: false

  defp payouts(held, wallet, block, rpc) do
    reads =
      for h <- held,
          h.backed > 0,
          do: {h.row.receipt, Call.encode("toConsideration(uint256,bool)", [h.backed, false])}

    with {:ok, values} <- Multicall.read(reads, block, rpc) do
      payments =
        held
        |> Enum.filter(&(&1.backed > 0))
        |> Enum.map(& &1.row.receipt)
        |> Enum.zip(values)
        |> Map.new()

      positions =
        for h <- held,
            <<proceeds::256>> <- [Map.get(payments, h.row.receipt, <<0::256>>)],
            do: position(h, wallet, block, proceeds)

      {:ok, positions}
    end
  end

  defp position(%{row: row, long: long, receipt: receipt} = h, wallet, block, proceeds)
       when is_integer(long) and is_integer(receipt) do
    fields = ~w(venue chain_id instrument receipt factory underlying underlying_symbol
                underlying_decimals option_type strike_usdc_per_underlying expiry_s
                exercise_deadline_s boundary retired new_orders_allowed executable)a

    row
    |> Map.take(fields)
    |> Map.merge(%{
      id: "greek:pos:#{row.instrument}",
      wallet: wallet,
      wallet_balance_raw:
        to_string(if(row.option_type == "put", do: h.funds, else: h.collateral)),
      role: if(long > 0, do: "holder", else: "writer"),
      long_balance_raw: if(long > 0, do: to_string(long)),
      receipt_balance_raw: if(receipt > 0, do: to_string(receipt)),
      matched_balance_raw: to_string(min(long, receipt)),
      exercise_payment_raw: if(long > 0, do: to_string(h.payment)),
      funding_needed_raw: if(long > 0, do: to_string(max(h.payment - h.funds, 0))),
      paused: Bitwise.band(h.mask, 2) != 0,
      redemption_paused: Bitwise.band(h.mask, 4) != 0,
      pair_burn_paused: Bitwise.band(h.mask, 8) != 0,
      settlement_only: row.retired,
      block_number: block.number,
      block_hash: block.hash,
      chain_time_s: block.timestamp,
      source_time: timestamp(block)
    })
    |> Map.merge(redemption(h, block.timestamp, proceeds))
  end

  defp redemption(%{receipt: 0}, _, _), do: %{}

  defp redemption(h, now, proceeds) do
    # Consideration pays first. Remaining collateral unlocks strictly after
    # the inclusive close. The fee rounds up separately on each payout.
    collateral = if now > h.row.exercise_deadline_s, do: h.receipt - h.backed, else: 0

    {usdc, asset} =
      if h.row.option_type == "put", do: {collateral, proceeds}, else: {proceeds, collateral}

    fee_usdc = Math.ceil_div(usdc * h.fee, 10_000)
    fee_asset = Math.ceil_div(asset * h.fee, 10_000)

    %{
      redemption_fee_bps: h.fee,
      redemption_fee_usdc_raw: to_string(fee_usdc),
      redemption_fee_underlying_raw: to_string(fee_asset),
      redeemable_usdc_raw: to_string(usdc - fee_usdc),
      redeemable_underlying_raw: to_string(asset - fee_asset),
      locked_backing_raw: to_string(h.receipt - h.backed - collateral)
    }
  end

  defp timestamp(block), do: block.timestamp |> DateTime.from_unix!() |> DateTime.to_iso8601()
end
