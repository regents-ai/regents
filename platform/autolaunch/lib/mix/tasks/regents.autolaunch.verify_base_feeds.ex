defmodule Mix.Tasks.Regents.Autolaunch.VerifyBaseFeeds do
  use Boundary, top_level?: true, deps: [Regents.Autolaunch]
  use Mix.Task

  alias Regents.Autolaunch.Stocks.AdmissionBatch

  @shortdoc "Discovers Base equity feeds and optionally verifies the feed-ready rounds"
  @moduledoc """
  Run with --rdd-file PATH to match a local Chainlink Base directory, or omit
  it to fetch the public directory. Add --verify-ready to read the three
  catalog feed-ready stocks on Base. A failed round exits with an error after
  reporting every result. Discovery alone never changes admission or routing.
  """

  @directory "https://reference-data-directory.vercel.app/feeds-ethereum-mainnet-base-1.json"
  @requirements ["compile"]

  @impl Mix.Task
  def run(args) do
    {opts, rest} = OptionParser.parse!(args, strict: [rdd_file: :string, verify_ready: :boolean])
    if rest != [], do: Mix.raise("Use [--rdd-file PATH] [--verify-ready]")
    entries = directory(opts[:rdd_file])
    unless is_list(entries), do: Mix.raise("Expected an array of Base feed entries")
    matches = AdmissionBatch.match_chainlink_feeds(entries)

    checks =
      if opts[:verify_ready] do
        start_http()
        Enum.map(AdmissionBatch.candidates().ready_now, &check/1)
      else
        []
      end

    Mix.shell().info(Jason.encode!(%{feed_matches: matches, ready_rounds: checks}, pretty: true))

    if Enum.any?(checks, &Map.has_key?(&1, :error)),
      do: Mix.raise("Ready feed verification failed")
  end

  defp directory(nil) do
    start_http()

    case Req.get(@directory, redirect: false, retry: false, receive_timeout: 15_000) do
      {:ok, %{status: 200, body: body}} when is_binary(body) ->
        Jason.decode!(body)

      {:ok, %{status: 200, body: body}} ->
        body

      {:ok, %{status: status}} ->
        Mix.raise("Base feed directory returned HTTP #{status}")

      {:error, error} ->
        Mix.raise("Base feed directory request failed: #{Exception.message(error)}")
    end
  end

  defp directory(path), do: path |> File.read!() |> Jason.decode!()

  defp start_http do
    {:ok, _apps} = Application.ensure_all_started(:req)
  end

  defp check(row) do
    case AdmissionBatch.verify_feed_round(row.feed_address) do
      {:ok, round} -> Map.put(round, :symbol, row.symbol)
      {:error, reason} -> %{symbol: row.symbol, feed_address: row.feed_address, error: reason}
    end
  end
end
