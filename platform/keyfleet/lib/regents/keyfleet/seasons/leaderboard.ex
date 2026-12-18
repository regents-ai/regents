defmodule Regents.Keyfleet.Seasons.Leaderboard do
  @moduledoc """
  Cumulative Captain & Key P/L leaderboard across settled Seasons for one
  fleet and horizon (`"3h"`, `"24h"`, `"7d"`, or `"all"`).

  Computes exact-Decimal compounded returns (no floats), captain tenure counts,
  season wins, hit rate, and best/worst individual Season picks for every
  participating Key.
  """
  require Ash.Query

  alias Regents.Account.Actors.System
  alias Regents.Keyfleet.Seasons
  alias Regents.Keyfleet.Seasons.{Rules, Season, SeasonPick}

  @max_seasons 500
  @zero Decimal.new(0)
  @one Decimal.new(1)

  @doc """
  Reads settled seasons and scored picks for `fleet_id`, returning:
  `%{fleet_id, horizon, seasons_settled, fleet_compounded_return, entries}`.
  """
  @spec for_fleet(String.t(), keyword()) :: map()
  def for_fleet(fleet_id, opts \\ []) when is_binary(fleet_id) do
    horizon = Keyword.get(opts, :horizon, "3h")
    limit = Keyword.get(opts, :limit, 50)

    seasons = settled_seasons(fleet_id, horizon)
    season_ids = Enum.map(seasons, & &1.id)
    picks = scored_picks(season_ids)

    ranked = rank(seasons, picks)

    %{
      fleet_id: fleet_id,
      horizon: horizon,
      seasons_settled: length(seasons),
      fleet_compounded_return: Rules.compounded(seasons),
      entries: Enum.take(ranked, limit)
    }
  end

  @doc """
  Pure leaderboard aggregation over settled `seasons` and their scored `picks`.
  Ranks Keys by compounded pick return descending, then crowns held descending,
  then picks scored descending, then Key number ascending.
  """
  @spec rank([map()], [map()]) :: [map()]
  def rank(seasons, picks) do
    crowns_by_key = count_crowns(seasons)
    winners_by_season = best_pick_by_season(picks)
    picks_by_key = Enum.group_by(picks, & &1.token_id)

    all_keys =
      (Map.keys(picks_by_key) ++ Map.keys(crowns_by_key))
      |> Enum.uniq()

    all_keys
    |> Enum.map(fn token_id ->
      key_picks = Map.get(picks_by_key, token_id, [])
      build_entry(token_id, key_picks, Map.get(crowns_by_key, token_id, 0), winners_by_season)
    end)
    |> Enum.sort_by(
      fn entry ->
        {
          Decimal.negate(entry.compounded_return || @zero),
          -entry.crowns_held,
          -entry.wins,
          -entry.picks_scored,
          entry.token_id
        }
      end,
      &sort_tuple/2
    )
    |> Enum.with_index(1)
    |> Enum.map(fn {entry, rank_num} -> Map.put(entry, :rank, rank_num) end)
  end

  defp build_entry(token_id, picks, crowns_held, winners_by_season) do
    scored = Enum.filter(picks, &scored_pick?/1)
    wins = Enum.count(scored, &(Map.get(winners_by_season, &1.season_id) == token_id))
    positive = Enum.count(scored, &(Decimal.compare(&1.result, @zero) == :gt))
    results = Enum.map(scored, & &1.result)

    %{
      token_id: token_id,
      picks_scored: length(scored),
      wins: wins,
      crowns_held: crowns_held,
      positive_picks: positive,
      hit_rate_bps: hit_rate_bps(positive, length(scored)),
      compounded_return: compound_results(results),
      best_return: max_decimal(results),
      worst_return: min_decimal(results),
      latest_product: latest_product(scored)
    }
  end

  defp compound_results([]), do: nil

  defp compound_results(results) do
    results
    |> Enum.reduce(@one, fn r, acc -> Decimal.mult(acc, Decimal.add(@one, r)) end)
    |> Decimal.sub(@one)
    |> Decimal.round(8)
  end

  defp count_crowns(seasons) do
    seasons
    |> Enum.map(& &1.captain_key)
    |> Enum.reject(&is_nil/1)
    |> Enum.frequencies()
  end

  defp best_pick_by_season(picks) do
    picks
    |> Enum.group_by(& &1.season_id)
    |> Map.new(fn {season_id, sp} ->
      best = Rules.best(sp)
      {season_id, best && best.token_id}
    end)
  end

  defp scored_pick?(%{result: %Decimal{}, open_price: %Decimal{}, close_price: %Decimal{}}),
    do: true

  defp scored_pick?(_other), do: false

  defp hit_rate_bps(_positive, 0), do: 0
  defp hit_rate_bps(positive, total), do: div(positive * 10_000, total)

  defp max_decimal([]), do: nil
  defp max_decimal(list), do: Enum.max(list, Decimal)

  defp min_decimal([]), do: nil
  defp min_decimal(list), do: Enum.min(list, Decimal)

  defp latest_product([]), do: nil

  defp latest_product(scored) do
    scored
    |> Enum.max_by(&Map.get(&1, :lock_order, 0))
    |> Map.get(:product)
  end

  defp sort_tuple({neg_a, c_a, w_a, p_a, k_a}, {neg_b, c_b, w_b, p_b, k_b}) do
    case Decimal.compare(neg_a, neg_b) do
      :lt -> true
      :gt -> false
      :eq -> {c_a, w_a, p_a, k_a} <= {c_b, w_b, p_b, k_b}
    end
  end

  defp settled_seasons(fleet_id, "all") do
    Season
    |> Ash.Query.for_read(:read, %{}, actor: %System{})
    |> Ash.Query.filter(fleet_id == ^fleet_id and not is_nil(settled_at))
    |> Ash.Query.sort(settled_at: :desc)
    |> Ash.Query.limit(@max_seasons)
    |> Ash.read!()
  end

  defp settled_seasons(fleet_id, horizon) do
    h = Seasons.normalize_horizon(horizon)

    Season
    |> Ash.Query.for_read(:read, %{}, actor: %System{})
    |> Ash.Query.filter(fleet_id == ^fleet_id and horizon == ^h and not is_nil(settled_at))
    |> Ash.Query.sort(number: :desc)
    |> Ash.Query.limit(@max_seasons)
    |> Ash.read!()
  end

  defp scored_picks([]), do: []

  defp scored_picks(season_ids) do
    SeasonPick
    |> Ash.Query.for_read(:read, %{}, actor: %System{})
    |> Ash.Query.filter(season_id in ^season_ids and not is_nil(result))
    |> Ash.read!()
  end
end
