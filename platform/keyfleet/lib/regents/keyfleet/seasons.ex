defmodule Regents.Keyfleet.Seasons do
  @moduledoc """
  Multi-horizon competitive Seasons (`"3h"`, `"24h"`, `"7d"`) for Keyfleet
  fleets:

    * `"3h"` — 3-hour intraday UTC boundaries (`00:00, 03:00 … 21:00`)
    * `"24h"` — daily UTC boundaries (`00:00 UTC`)
    * `"7d"` — weekly swing UTC boundaries (Monday `00:00 UTC`)

  While one season runs, members lock one sealed pick for the next (any
  Coinbase USD spot product meeting the volume bar, or `USDC`). Settlement uses
  exact integer/Decimal math against Coinbase 1-minute candle closes with a 1%
  captain switching margin (`Regents.Keyfleet.Seasons.Rules`). Keyfleet never
  holds trading funds or places exchange orders.
  """
  use Ash.Domain

  alias Regents.Keyfleet.Seasons.{Leaderboard, Season, SeasonPick}

  @horizons ["3h", "24h", "7d"]
  @horizon_hours %{"3h" => 3, "24h" => 24, "7d" => 168}
  @page 20
  import Regents.AshDomain

  resources do
    register_resource(Regents.Keyfleet.Seasons.Season)

    register_resource(Regents.Keyfleet.Seasons.SeasonPick)
  end

  @doc "Supported season horizon codes."
  @spec horizons() :: [String.t()]
  def horizons, do: @horizons

  @doc "Normalizes a horizon param, defaulting to `\"3h\"`."
  @spec normalize_horizon(term()) :: String.t()
  def normalize_horizon(h) when h in @horizons, do: h
  def normalize_horizon(_other), do: "3h"

  @doc "Duration in hours for `horizon`."
  @spec horizon_hours(String.t()) :: pos_integer()
  def horizon_hours(horizon \\ "3h"), do: Map.fetch!(@horizon_hours, normalize_horizon(horizon))

  @doc "Human display label for `horizon`."
  def horizon_label("3h"), do: "3-hour"
  def horizon_label("24h"), do: "24-hour"
  def horizon_label("7d"), do: "7-day"
  def horizon_label(_), do: "3-hour"

  @doc "Where a fleet announces a season turning, as `\"seasons_changed\"`."
  def topic(fleet_id), do: "keyfleet:seasons:#{fleet_id}"

  @doc "Where a season announces a pick locked or changed, as `\"season_changed\"`."
  def season_topic(season_id), do: "keyfleet:season:#{season_id}"

  @doc "The boundary at or before `at` for `horizon` (`3h`, `24h`, or `7d`)."
  @spec boundary(DateTime.t(), String.t()) :: DateTime.t()
  def boundary(at, horizon \\ "3h")

  def boundary(%DateTime{time_zone: "Etc/UTC", hour: hour} = at, "3h"),
    do: %{at | hour: hour - rem(hour, 3), minute: 0, second: 0, microsecond: {0, 6}}

  def boundary(%DateTime{time_zone: "Etc/UTC"} = at, "24h"),
    do: %{at | hour: 0, minute: 0, second: 0, microsecond: {0, 6}}

  def boundary(%DateTime{time_zone: "Etc/UTC"} = at, "7d") do
    date = DateTime.to_date(at)
    days_since_monday = Date.day_of_week(date) - 1
    monday = Date.add(date, -days_since_monday)
    DateTime.new!(monday, ~T[00:00:00.000000], "Etc/UTC")
  end

  @doc "When a season starting at `starts_at` ends for `horizon`."
  @spec ends_at(DateTime.t(), String.t()) :: DateTime.t()
  def ends_at(%DateTime{} = starts_at, horizon \\ "3h"),
    do: DateTime.add(starts_at, horizon_hours(horizon), :hour)

  @doc "How many hours a default (`\"3h\"`) season lasts."
  @spec season_hours() :: pos_integer()
  def season_hours, do: 3

  @doc "Whether `season` still takes picks at `now`: its turn hasn't locked it, and it hasn't started."
  @spec taking_picks?(Season.t(), DateTime.t()) :: boolean()
  def taking_picks?(season, now \\ DateTime.utc_now())

  def taking_picks?(%Season{locked_at: nil, starts_at: starts_at}, now),
    do: DateTime.after?(starts_at, now)

  def taking_picks?(%Season{}, _now), do: false

  @doc "Whether the locked season is still under way at `now`."
  @spec under_way?(Season.t(), DateTime.t()) :: boolean()
  def under_way?(%Season{ends_at: ends_at}, now \\ DateTime.utc_now()),
    do: DateTime.after?(ends_at, now)

  @doc "A page of settled seasons for `fleet_id` and `horizon`, newest first."
  @spec settled_page(String.t(), pos_integer() | nil, String.t()) :: {[Season.t()], boolean()}
  def settled_page(fleet_id, before, horizon \\ "3h") do
    Season
    |> Ash.Query.for_read(:settled, %{
      fleet_id: fleet_id,
      before: before,
      horizon: normalize_horizon(horizon)
    })
    |> Ash.Query.limit(@page + 1)
    |> Ash.read!()
    |> split(@page)
  end

  @doc "The newest settled season numbered below `before` for `fleet_id` and `horizon`."
  @spec last_settled(String.t(), pos_integer() | nil, String.t()) :: Season.t() | nil
  def last_settled(fleet_id, before, horizon \\ "3h") do
    Season
    |> Ash.Query.for_read(:settled, %{
      fleet_id: fleet_id,
      before: before,
      horizon: normalize_horizon(horizon)
    })
    |> Ash.Query.limit(1)
    |> Ash.read_one!()
  end

  @doc "The settled season numbered `number` for `fleet_id` and `horizon`, or nil."
  @spec settled_season(String.t(), pos_integer(), String.t()) :: Season.t() | nil
  def settled_season(fleet_id, number, horizon \\ "3h") do
    Season
    |> Ash.Query.for_read(:settled, %{
      fleet_id: fleet_id,
      number: number,
      horizon: normalize_horizon(horizon)
    })
    |> Ash.read_one!()
  end

  @doc "A page of picks of one season that has started, for a member."
  @spec picks_page(String.t(), pos_integer(), pos_integer() | nil, pos_integer(), keyword()) ::
          {:ok, {[SeasonPick.t()], boolean()}} | {:error, term()}
  def picks_page(fleet_id, number, after_order, limit, opts \\ []) do
    horizon = normalize_horizon(Keyword.get(opts, :horizon, "3h"))
    {actor_opts, read_opts} = Keyword.split(opts, [:actor, :authorize_with])

    SeasonPick
    |> Ash.Query.for_read(
      :in_season,
      %{fleet_id: fleet_id, number: number, horizon: horizon, after: after_order},
      actor_opts
    )
    |> Ash.Query.limit(limit + 1)
    |> Ash.read(Keyword.delete(read_opts, :horizon))
    |> case do
      {:ok, picks} -> {:ok, split(picks, limit)}
      {:error, error} -> {:error, error}
    end
  end

  @doc "The `after` cursor for the next page of picks, or nil when none follow."
  @spec next_after({[SeasonPick.t()], boolean()}) :: pos_integer() | nil
  def next_after({picks, true}), do: List.last(picks).lock_order
  def next_after({_picks, false}), do: nil

  @doc "A page of picks of one settled season, for anyone."
  @spec settled_picks_page(
          String.t(),
          pos_integer(),
          pos_integer() | nil,
          pos_integer(),
          String.t()
        ) ::
          {[SeasonPick.t()], boolean()}
  def settled_picks_page(fleet_id, number, after_order, limit, horizon \\ "3h") do
    SeasonPick
    |> Ash.Query.for_read(:in_settled_season, %{
      fleet_id: fleet_id,
      number: number,
      horizon: normalize_horizon(horizon),
      after: after_order
    })
    |> Ash.Query.limit(limit + 1)
    |> Ash.read!()
    |> split(limit)
  end

  @doc "Cumulative Captain & Key P/L leaderboard for `fleet_id`."
  defdelegate leaderboard(fleet_id, opts \\ []), to: Leaderboard, as: :for_fleet

  defp split(rows, page) do
    case Enum.split(rows, page) do
      {shown, []} -> {shown, false}
      {shown, [_next | _]} -> {shown, true}
    end
  end

  delegate_interface(Regents.Keyfleet.Seasons.Season, [
    {:can_get_season, 3},
    {:can_get_season, 4},
    {:can_get_season, 5},
    {:can_get_season, 6},
    {:can_get_season?, 3},
    {:can_get_season?, 4},
    {:can_get_season?, 5},
    {:can_get_season?, 6},
    {:can_list_seasons, 2},
    {:can_list_seasons, 3},
    {:can_list_seasons, 4},
    {:can_list_seasons, 5},
    {:can_list_seasons?, 2},
    {:can_list_seasons?, 3},
    {:can_list_seasons?, 4},
    {:can_list_seasons?, 5},
    {:can_running_season, 2},
    {:can_running_season, 3},
    {:can_running_season, 4},
    {:can_running_season, 5},
    {:can_running_season?, 2},
    {:can_running_season?, 3},
    {:can_running_season?, 4},
    {:can_running_season?, 5},
    {:can_upcoming_season, 2},
    {:can_upcoming_season, 3},
    {:can_upcoming_season, 4},
    {:can_upcoming_season, 5},
    {:can_upcoming_season?, 2},
    {:can_upcoming_season?, 3},
    {:can_upcoming_season?, 4},
    {:can_upcoming_season?, 5},
    {:get_season, 2},
    {:get_season, 3},
    {:get_season, 4},
    {:get_season, 5},
    {:get_season!, 2},
    {:get_season!, 3},
    {:get_season!, 4},
    {:get_season!, 5},
    {:list_seasons, 1},
    {:list_seasons, 2},
    {:list_seasons, 3},
    {:list_seasons, 4},
    {:list_seasons!, 1},
    {:list_seasons!, 2},
    {:list_seasons!, 3},
    {:list_seasons!, 4},
    {:query_to_get_season, 2},
    {:query_to_get_season, 3},
    {:query_to_get_season, 4},
    {:query_to_get_season, 5},
    {:query_to_list_seasons, 1},
    {:query_to_list_seasons, 2},
    {:query_to_list_seasons, 3},
    {:query_to_list_seasons, 4},
    {:query_to_running_season, 1},
    {:query_to_running_season, 2},
    {:query_to_running_season, 3},
    {:query_to_running_season, 4},
    {:query_to_upcoming_season, 1},
    {:query_to_upcoming_season, 2},
    {:query_to_upcoming_season, 3},
    {:query_to_upcoming_season, 4},
    {:running_season, 1},
    {:running_season, 2},
    {:running_season, 3},
    {:running_season, 4},
    {:running_season!, 1},
    {:running_season!, 2},
    {:running_season!, 3},
    {:running_season!, 4},
    {:upcoming_season, 1},
    {:upcoming_season, 2},
    {:upcoming_season, 3},
    {:upcoming_season, 4},
    {:upcoming_season!, 1},
    {:upcoming_season!, 2},
    {:upcoming_season!, 3},
    {:upcoming_season!, 4}
  ])

  delegate_interface(Regents.Keyfleet.Seasons.SeasonPick, [
    {:can_my_pick, 3},
    {:can_my_pick, 4},
    {:can_my_pick, 5},
    {:can_my_pick?, 3},
    {:can_my_pick?, 4},
    {:can_my_pick?, 5},
    {:can_pick, 3},
    {:can_pick, 4},
    {:can_pick, 5},
    {:can_pick?, 3},
    {:can_pick?, 4},
    {:can_pick?, 5},
    {:changeset_to_pick, 2},
    {:changeset_to_pick, 3},
    {:changeset_to_pick, 4},
    {:my_pick, 2},
    {:my_pick, 3},
    {:my_pick, 4},
    {:my_pick!, 2},
    {:my_pick!, 3},
    {:my_pick!, 4},
    {:pick, 2},
    {:pick, 3},
    {:pick, 4},
    {:pick!, 2},
    {:pick!, 3},
    {:pick!, 4},
    {:query_to_my_pick, 2},
    {:query_to_my_pick, 3},
    {:query_to_my_pick, 4}
  ])
end
