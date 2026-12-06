defmodule Regents.Autolaunch.Stocks.FeedVerifier do
  @moduledoc false
  alias RegentChain.Address
  alias Regents.Autolaunch.Chain.Rpc
  alias Regents.Autolaunch.Stocks.AdmissionBatch

  @max_age 604_800
  @coinbase_usd ~r/\ACoinbase ([A-Z0-9.]{1,12})(?: \/ USD|-USD)?\z/
  @checklist [
    "Confirm the stock and USDC addresses, pool bytecode, tick spacing and current liquidity on Base.",
    "Confirm the feed prices this Coinbase stock in USD. Verify its latest round and eight decimals.",
    "Check the route bytecode and its stock, pool and oracle bindings. Confirm the stock still needs admission.",
    "Simulate admitStock(stock, route) from the governance Safe on Base (8453). Review the launchpad, calldata and zero value before signing."
  ]

  def match_chainlink_feeds(entries) do
    match_entries(entries, AdmissionBatch.candidates().awaiting_feed)
  end

  defp match_entries(entries, awaiting) do
    feeds =
      for %{"name" => name} = entry <- entries,
          is_binary(name),
          [_, ticker] <- [Regex.run(@coinbase_usd, name)],
          equity?(Map.get(entry, "docs")),
          Map.get(entry, "decimals", 8) in [8, "8"],
          {:ok, address} <- [Address.normalize(entry["proxyAddress"] || entry["contractAddress"])],
          do: {ticker, name, address}

    by_ticker = Enum.group_by(Enum.uniq(feeds), &elem(&1, 0))

    for %{feed_address: nil} = row <- awaiting,
        {ticker, name, address} <- Map.get(by_ticker, row.ticker, []) do
      row
      |> Map.take([:symbol, :stock_address, :liquidity_usd])
      |> Map.merge(%{ticker: ticker, feed_name: name, feed_address: address})
    end
  end

  defp equity?(%{"assetClass" => class}), do: class in ~w(Equity equity Equities equities)
  defp equity?(docs), do: is_nil(docs) or is_map(docs)

  def verify_feed_round(feed_address, opts \\ []) do
    case Address.normalize(feed_address) do
      {:ok, address} -> read_round(address, opts)
      :error -> {:error, :invalid_address}
    end
  end

  defp read_round(address, opts) do
    rpc =
      Keyword.get(opts, :rpc, &Rpc.request("eth_call", [%{to: address, data: &1}, "latest"], []))

    now = Keyword.get(opts, :now, System.os_time(:second))

    with {:ok, payload} <- read(rpc, "0xfeaf968c", 160),
         {:ok, <<decimals::256>>} <- read(rpc, "0x313ce567", 32),
         :ok <- supported_decimals(decimals),
         {:ok, answer, updated} <-
           valid_round(payload, now, Keyword.get(opts, :max_age_seconds, @max_age)),
         {:ok, timestamp} <- DateTime.from_unix(updated) do
      {:ok,
       %{
         feed_address: address,
         price_usd: Decimal.new(1, answer, -8),
         decimals: 8,
         updated_at: timestamp,
         age_seconds: now - updated
       }}
    else
      {:error, :invalid_unix_time} -> {:error, :malformed_response}
      error -> error
    end
  end

  defp read(rpc, selector, size) do
    case rpc.(selector) do
      {:error, _reason} ->
        {:error, :rpc_error}

      {:ok, "0x" <> hex} when byte_size(hex) == size * 2 ->
        case Base.decode16(hex, case: :mixed) do
          {:ok, _bytes} = ok -> ok
          :error -> {:error, :malformed_response}
        end

      _ ->
        {:error, :malformed_response}
    end
  end

  defp supported_decimals(8), do: :ok
  defp supported_decimals(_), do: {:error, :unsupported_decimals}

  defp valid_round(
         <<0::176, round::80, answer::signed-256, _started::256, updated::256, 0::176,
           answered::80>>,
         now,
         max_age
       )
       when is_integer(now) and is_integer(max_age) and max_age >= 0 do
    cond do
      answer <= 0 ->
        {:error, :invalid_price}

      round not in 1..answered//1 or updated not in 1..now//1 ->
        {:error, :malformed_response}

      now - updated > max_age ->
        {:error, :stale_round}

      true ->
        {:ok, answer, updated}
    end
  end

  defp valid_round(_payload, _now, _max_age), do: {:error, :malformed_response}

  def preflight_report(opts \\ []) do
    candidates = AdmissionBatch.candidates()
    ready = Enum.map(candidates.ready_now, &Map.put(&1, :route_checklist, @checklist))

    report =
      Map.merge(candidates, %{
        ready_now: ready,
        runbook: [
          "Discover new feeds with mix regents.autolaunch.verify_base_feeds --rdd-file PATH (omit --rdd-file for the live Base directory).",
          "Run mix regents.autolaunch.verify_base_feeds --verify-ready to check all catalog-ready rounds on Base.",
          "Complete the route checklist for each selected stock. Stop on any failed or missing check.",
          "Export reviewed routes with mix regents.autolaunch.base_admission_batch --routes SYMBOL=ROUTE --out PATH. Import the unsigned JSON into the named governance Safe to simulate and review."
        ]
      })

    report =
      if entries = opts[:rdd_entries],
        do: Map.put(report, :feed_matches, match_entries(entries, candidates.awaiting_feed)),
        else: report

    if opts[:rpc] do
      rows = ready ++ Map.get(report, :feed_matches, [])
      checks = Enum.map(rows, &round_check(&1, opts))
      Map.put(report, :round_checks, checks)
    else
      report
    end
  end

  defp round_check(row, opts) do
    case verify_feed_round(row.feed_address, opts) do
      {:ok, round} ->
        Map.merge(round, %{symbol: row.symbol, status: :verified})

      {:error, reason} ->
        %{symbol: row.symbol, feed_address: row.feed_address, status: :failed, reason: reason}
    end
  end
end
