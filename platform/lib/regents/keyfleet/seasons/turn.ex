defmodule Regents.Keyfleet.Seasons.Turn do
  @moduledoc """
  Horizon-aware season turn worker (`"3h"`, `"24h"`, `"7d"`), queued by
  `Regents.Keyfleet.Seasons.Turns`. Brings a fleet's seasons on one horizon up
  to `boundary` sequentially inside serializable row-locked Ash transactions.
  """
  use Oban.Worker,
    queue: :keyfleet_seasons,
    max_attempts: 10,
    unique: [keys: [:fleet_id, :horizon, :boundary], period: :infinity, states: :incomplete]

  require Ash.Query

  alias Regents.Account.Actors.System
  alias Regents.Keyfleet.Seasons
  alias Regents.Keyfleet.Seasons.{Coinbase, Rules, Season, SeasonPick}

  @usdc "USDC"

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"fleet_id" => fleet_id, "boundary" => boundary} = args}) do
    horizon = Seasons.normalize_horizon(Map.get(args, "horizon", "3h"))
    {:ok, boundary, 0} = DateTime.from_iso8601(boundary)
    turn(fleet_id, horizon, boundary)
  end

  defp turn(fleet_id, horizon, boundary) do
    case latest(fleet_id, horizon) do
      nil -> open(fleet_id, horizon, 1, Seasons.ends_at(boundary, horizon))
      %Season{locked_at: nil} = starting -> catch_up(starting, boundary)
    end
  end

  defp catch_up(%Season{starts_at: starts_at} = starting, boundary) do
    if DateTime.after?(starts_at, boundary) do
      :ok
    else
      with :ok <- step(starting), do: turn(starting.fleet_id, starting.horizon, boundary)
    end
  end

  defp step(%Season{} = starting) do
    ended = ended(starting)
    scored = if ended, do: locked_picks(ended), else: []
    asked = starting |> picks() |> Enum.map(& &1.product) |> Enum.uniq()

    with {:ok, eligible} <- Coinbase.eligible_among(asked),
         {:ok, prices} <-
           prices(priced(ended, scored, eligible), starting.starts_at, starting.horizon),
         read = %{asked: asked, eligible: eligible, prices: prices},
         {:ok, :ok} <-
           Ash.transact([Season, SeasonPick], fn -> turn_over(starting, ended, scored, read) end),
         do: :ok
  end

  defp turn_over(starting, ended, scored, read) do
    with %Season{locked_at: nil} = starting <- for_update(starting),
         {:ok, picks} <- asked_about(picks(starting), read.asked) do
      crown = settle(ended, scored, read.prices)
      lock(starting, picks, crown, read)
      open(starting.fleet_id, starting.horizon, starting.number + 1, starting.ends_at)
    else
      %Season{} -> :ok
      {:error, _changed} = error -> error
    end
  end

  defp settle(nil, [], _prices), do: Rules.crown(nil, [])

  defp settle(%Season{} = ended, picks, prices) do
    closed = Enum.map(picks, &update!(&1, :close, Rules.closing(&1, prices)))
    close = Map.fetch!(prices, ended.holding)

    ended
    |> update!(:settle, %{
      holding_close_price: close,
      holding_result: Rules.result(ended.holding_open_price, close)
    })
    |> Rules.crown(closed)
  end

  defp lock(starting, picks, {holding, captain}, %{eligible: eligible, prices: prices}) do
    Enum.each(picks, &update!(&1, :open, Rules.opening(&1, eligible, prices)))

    update!(starting, :lock, %{
      holding: holding,
      captain_key: captain,
      holding_open_price: Map.fetch!(prices, holding)
    })
  end

  defp open(fleet_id, horizon, number, starts_at) do
    Season
    |> Ash.Changeset.for_create(
      :open,
      %{fleet_id: fleet_id, horizon: horizon, number: number, starts_at: starts_at},
      actor: %System{}
    )
    |> Ash.create!()

    :ok
  end

  defp update!(record, action, attributes),
    do: record |> Ash.Changeset.for_update(action, attributes, actor: %System{}) |> Ash.update!()

  defp priced(ended, scored, eligible) do
    Enum.uniq(
      [@usdc] ++
        if(ended, do: [ended.holding], else: []) ++
        Enum.map(scored, & &1.product) ++ MapSet.to_list(eligible)
    )
  end

  defp prices(products, boundary, horizon) do
    Enum.reduce_while(products, {:ok, %{}}, fn product, {:ok, prices} ->
      case Coinbase.price(product, boundary, horizon) do
        {:ok, price} -> {:cont, {:ok, Map.put(prices, product, price)}}
        {:error, _unread} = error -> {:halt, error}
      end
    end)
  end

  defp asked_about(picks, asked) do
    if Enum.all?(picks, &(&1.product in asked)),
      do: {:ok, picks},
      else: {:error, :picks_changed}
  end

  defp latest(fleet_id, horizon) do
    Season
    |> Ash.Query.for_read(:read, %{}, actor: %System{})
    |> Ash.Query.filter(fleet_id == ^fleet_id and horizon == ^horizon)
    |> Ash.Query.sort(number: :desc)
    |> Ash.Query.limit(1)
    |> Ash.read_one!()
  end

  defp ended(%Season{number: 1}), do: nil

  defp ended(%Season{fleet_id: fleet_id, horizon: horizon, number: number}) do
    Season
    |> Ash.Query.for_read(:read, %{}, actor: %System{})
    |> Ash.Query.filter(fleet_id == ^fleet_id and horizon == ^horizon and number == ^(number - 1))
    |> Ash.read_one!()
  end

  defp for_update(%Season{id: id}) do
    Season
    |> Ash.Query.for_read(:read, %{}, actor: %System{})
    |> Ash.Query.filter(id == ^id)
    |> Ash.Query.lock("FOR UPDATE")
    |> Ash.read_one!()
  end

  defp picks(%Season{id: season_id}) do
    SeasonPick
    |> Ash.Query.for_read(:read, %{}, actor: %System{})
    |> Ash.Query.filter(season_id == ^season_id)
    |> Ash.Query.sort(lock_order: :asc)
    |> Ash.read!()
  end

  defp locked_picks(%Season{id: season_id}) do
    SeasonPick
    |> Ash.Query.for_read(:read, %{}, actor: %System{})
    |> Ash.Query.filter(season_id == ^season_id and not is_nil(open_price))
    |> Ash.Query.sort(lock_order: :asc)
    |> Ash.read!()
  end
end
