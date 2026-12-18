defmodule Mix.Tasks.Regents.Autolaunch.BaseAdmissionBatch do
  use Boundary, top_level?: true, check: [out: false]
  use Mix.Task

  alias Regents.Autolaunch.Stocks.AdmissionBatch

  @shortdoc "Lists Base admission candidates or prints an unsigned Safe batch for supplied routes"
  @moduledoc """
  Run `mix regents.autolaunch.base_admission_batch` for the candidate summary.

  Pass `--routes SYMBOL=0x...,SYMBOL2=0x...` to print an unsigned Safe
  Transaction Builder JSON file to standard output. Supply reviewed admission
  route contracts for candidates with a catalog feed. Add `--out PATH` to
  create a new JSON file. Run with --preflight for the founder checklist.
  """

  @requirements ["compile"]
  @impl Mix.Task
  def run(args) do
    {opts, rest} =
      OptionParser.parse!(args, strict: [routes: :keep, out: :string, preflight: :boolean])

    case {Enum.sort(opts), rest} do
      {[], []} ->
        summary(AdmissionBatch.candidates())

      {[preflight: true], []} ->
        Mix.shell().info(Jason.encode!(AdmissionBatch.preflight_report(), pretty: true))

      {[routes: routes], []} ->
        print_batch(routes, nil)

      {[out: path, routes: routes], []} ->
        print_batch(routes, path)

      _ ->
        Mix.raise("Use --preflight or --routes SYMBOL=0x...,SYMBOL2=0x... [--out PATH]")
    end
  end

  defp summary(candidates) do
    Mix.shell().info(
      "Base launchpad #{candidates.launchpad}\nGovernance Safe #{candidates.governance_safe}"
    )

    show("Ready for route review", candidates.ready_now, length(candidates.ready_now))

    show(
      "Awaiting feed",
      Enum.take(candidates.awaiting_feed, 10),
      length(candidates.awaiting_feed)
    )
  end

  defp show(group, entries, total) do
    Mix.shell().info("\n#{group} (#{total}), by deepest observed pool")

    Enum.each(
      entries,
      &Mix.shell().info(
        "  #{&1.symbol}  $#{Decimal.to_string(&1.liquidity_usd, :normal)}  #{&1.stock_address}"
      )
    )
  end

  defp print_batch(routes, path) do
    ready = Map.new(AdmissionBatch.candidates().ready_now, &{&1.symbol, &1})
    entries = Enum.map(String.split(routes, ","), &route_entry(&1, ready))

    case AdmissionBatch.safe_batch(entries) do
      {:ok, batch} -> output(batch, path)
      {:error, reason} -> Mix.raise("Invalid admission batch (#{reason})")
    end
  end

  defp output(batch, nil), do: Mix.shell().info(Jason.encode!(batch, pretty: true))

  defp output(batch, path) do
    File.write!(path, [Jason.encode!(batch, pretty: true), "\n"], [:exclusive])

    Mix.shell().info(
      "Wrote #{length(batch["transactions"])} transactions to #{Path.expand(path)}"
    )
  end

  defp route_entry(text, ready) do
    with [symbol, route] <- String.split(text, "=", parts: 2),
         {:ok, entry} <- Map.fetch(ready, String.trim(symbol)) do
      Map.put(entry, :route_address, String.trim(route))
    else
      _ -> Mix.raise("Each route must be SYMBOL=0x... for a listed, feed-ready stock")
    end
  end
end
