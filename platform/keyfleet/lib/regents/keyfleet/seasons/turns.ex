defmodule Regents.Keyfleet.Seasons.Turns do
  @moduledoc """
  Every ten minutes, queues a `Regents.Keyfleet.Seasons.Turn` for each
  deployed or trading-enabled fleet across every horizon configured on that
  fleet (`"3h"`, `"24h"`, `"7d"`).
  """
  use Oban.Worker,
    queue: :keyfleet_default,
    max_attempts: 1,
    unique: [period: :infinity, states: :incomplete]

  alias Regents.Account.Actors.System
  alias Regents.Keyfleet.{Fleets, Seasons}
  alias Regents.Keyfleet.Seasons.Turn

  @impl Oban.Worker
  def perform(%Oban.Job{} = job) do
    if Regents.ProductActivity.cron_allowed?(:keyfleet, job) do
      now = DateTime.utc_now()

      Fleets.list_seasons_fleets!(actor: %System{})
      |> Enum.each(&enqueue_fleet_horizons(&1, now))
    end

    :ok
  end

  defp enqueue_fleet_horizons(fleet, now) do
    horizons = fleet.season_horizons || ["3h"]

    Enum.each(horizons, fn horizon ->
      boundary = now |> Seasons.boundary(horizon) |> DateTime.to_iso8601()
      Oban.insert!(Turn.new(%{fleet_id: fleet.id, horizon: horizon, boundary: boundary}))
    end)
  end
end
