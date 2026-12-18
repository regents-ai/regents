defmodule Mix.Tasks.Keyfleet.InactiveHolders do
  @shortdoc "Export Keyfleet Key holders segmented by activation state"
  @moduledoc """
  Reads current Keyfleet Key holders, linked Regent accounts and public social
  handles (X, Farcaster, GitHub, ENS), paired agents, and scheduled check-in
  state (`Regents.Keyfleet.Outreach`).

  ## Usage

      mix keyfleet.inactive_holders
      mix keyfleet.inactive_holders --fleet fleet_tech_classic --bucket needs_agent
      mix keyfleet.inactive_holders --format csv > inactive_holders.csv
      mix keyfleet.inactive_holders --format json

  Options:

    * `--fleet` — restrict to one fleet id (e.g. `fleet_tech_classic`)
    * `--bucket` — `inactive` (default), `all`, `no_account`, `needs_agent`,
      `needs_automation`, `paused`, `needs_presence_only`, or `active`
    * `--format` — `table` (default), `csv`, or `json`
    * `--origin` — base URL for activation links (default: endpoint URL)
  """

  use Boundary, classify_to: RegentsWeb
  use Mix.Task

  alias Regents.Keyfleet.Outreach

  @impl Mix.Task
  def run(args) do
    Mix.Task.run("app.start")

    {opts, _rest, _invalid} =
      OptionParser.parse(args,
        switches: [fleet: :string, bucket: :string, format: :string, origin: :string]
      )

    fleet_id = opts[:fleet]
    bucket = Outreach.parse_bucket(opts[:bucket] || "inactive")
    format = opts[:format] || "table"
    origin = opts[:origin] || RegentsWeb.Endpoint.url()

    cohort = Outreach.cohort(fleet_id: fleet_id, bucket: bucket)

    case format do
      "csv" ->
        IO.write(Outreach.to_csv(cohort.rows, origin))

      "json" ->
        payload = %{
          summary: cohort.summary,
          rows:
            Enum.map(cohort.rows, fn row ->
              Map.put(row, :outreach_message, Outreach.outreach_message(row, origin))
            end)
        }

        IO.puts(Jason.encode!(payload, pretty: true))

      _table ->
        print_table(cohort)
    end
  end

  defp print_table(%{summary: s, rows: rows}) do
    IO.puts(
      "Holders: #{s.total_holders} | Active: #{s.active} | Inactive: #{s.inactive} | " <>
        "Idle Keys: #{s.idle_keys}/#{s.total_keys}"
    )

    bucket_line =
      Enum.map_join(Outreach.buckets(), " · ", fn b ->
        "#{b}=#{Map.get(s.by_bucket, b, 0)}"
      end)

    IO.puts(bucket_line)
    IO.puts("")

    Enum.each(rows, fn row ->
      handles = format_handles(row.handles)
      name = row.display_name || row.ens_name || row.primary_wallet
      keys = Enum.map_join(row.token_ids, ",", &"##{&1}")

      IO.puts(
        "[#{row.bucket}] #{name} (#{row.primary_wallet}) | " <>
          "#{row.primary_fleet_name}: #{keys} (#{row.idle_keys_count} idle) | " <>
          "agents=#{row.paired_agents_count} | #{handles}"
      )
    end)
  end

  defp format_handles(handles) do
    [:x, :farcaster, :github]
    |> Enum.flat_map(&format_handle(&1, handles))
    |> Enum.join(" ")
  end

  defp format_handle(provider, handles) do
    case handles[provider] do
      nil -> []
      handle -> ["#{provider}:#{handle}"]
    end
  end
end
