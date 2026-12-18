defmodule Regents.Autolaunch.LaunchReviews do
  @moduledoc false
  alias Regents.Account.Actors.System
  alias Regents.Autolaunch.{LabProjection, LaunchActions, LaunchOperation}
  alias Regents.Autolaunch.Stocks.LaunchActions, as: StocksLaunchActions
  alias Regents.Autolaunch.Stocks.LaunchOperation, as: StocksLaunchOperation

  @system %System{}
  @not_this_review [:transaction_mismatch, :invalid_confirmation]

  def recover(kind, %{chain_id: cid, launcher: lr, transaction_hash: hash}) do
    case candidates(kind, cid, lr) do
      {:ok, revs} -> match_reviews(kind, revs, String.downcase(hash), :no_matching_review)
      {:error, r} -> {:pending, r}
    end
  end

  def confirm(kind, aid, hash) do
    case by_action_id(kind, aid) do
      {:ok, nil} -> {:unlisted, :no_matching_review}
      {:ok, rev} -> match_reviews(kind, [rev], String.downcase(hash), :no_matching_review)
      {:error, r} -> {:pending, r}
    end
  end

  defp by_action_id(:launch, id),
    do: Regents.Autolaunch.get_launch_review_by_action_id(id, actor: @system)

  defp by_action_id(:stocks_launch, id),
    do: Regents.Autolaunch.get_stocks_launch_review_by_action_id(id, actor: @system)

  defp candidates(:launch, cid, lr),
    do: Regents.Autolaunch.list_launch_reviews_for_signer(lr, cid, actor: @system)

  defp candidates(:stocks_launch, cid, lr),
    do: Regents.Autolaunch.list_stocks_launch_reviews_for_signer(lr, cid, actor: @system)

  defp match_reviews(_, [], _, :no_matching_review), do: {:unlisted, :no_matching_review}
  defp match_reviews(_, [], _, r), do: {:pending, r}

  defp match_reviews(kind, [rev | rest], hash, wait) do
    case verify(kind, rev.review, hash) do
      {:ok, %{outcome: :confirmed, result: res}} -> adopt(kind, rev.id, res)
      {:ok, %{outcome: :pending}} -> match_reviews(kind, rest, hash, :chain_pending)
      {:ok, %{outcome: _}} -> match_reviews(kind, rest, hash, wait)
      {:error, r} when r in @not_this_review -> match_reviews(kind, rest, hash, wait)
      {:error, r} -> match_reviews(kind, rest, hash, r)
    end
  end

  defp adopt(kind, id, res) do
    Ash.transaction(resource(kind), fn ->
      with {:ok, rev} <- locked(kind, id),
           {:ok, notes} <- project(kind, rev, res),
           {:ok, rev} <- verified(kind, rev, res),
           :ok <-
             clear_draft(
               draft_kind(kind),
               rev.human_account_id,
               rev.review["facts"]["name"],
               rev.review["facts"]["symbol"]
             ) do
        {rev.human_account_id, res, notes}
      else
        {:error, r} -> Ash.DataLayer.rollback(resource(kind), r)
      end
    end)
    |> case do
      {:ok, {aid, res, notes}} ->
        Ash.Notifier.notify(notes)
        {:listed, aid, res}

      {:error, err} ->
        {:pending, err}
    end
  end

  defp locked(:launch, id), do: Regents.Autolaunch.lock_launch_review(id, actor: @system)

  defp locked(:stocks_launch, id),
    do: Regents.Autolaunch.lock_stocks_launch_review(id, actor: @system)

  defp verified(:launch, %{state: :prepared} = r, res),
    do: Regents.Autolaunch.verify_launch_review(r, %{result: res}, actor: @system)

  defp verified(:stocks_launch, %{state: :prepared} = r, res),
    do: Regents.Autolaunch.verify_stocks_launch_review(r, %{result: res}, actor: @system)

  defp verified(_, r, _), do: {:ok, r}
  defp project(:launch, r, res), do: LabProjection.project_launch(r, res)
  defp project(:stocks_launch, r, res), do: LabProjection.project_stocks_launch(r, res)
  defp resource(:launch), do: LaunchOperation
  defp resource(:stocks_launch), do: StocksLaunchOperation
  defp verify(:launch, rev, hash), do: LaunchActions.verify_launch(rev, hash)
  defp verify(:stocks_launch, rev, hash), do: StocksLaunchActions.verify_launch(rev, hash)
  defp draft_kind(:launch), do: :revstake
  defp draft_kind(:stocks_launch), do: :memestock

  def clear_draft(kind, account_id, name, symbol) do
    res =
      case kind do
        :revstake ->
          account_id
          |> Regents.Autolaunch.query_to_launch_draft_naming_listed_launch(name, symbol,
            actor: @system
          )
          |> Regents.Autolaunch.clear_launch_draft(actor: @system)

        :memestock ->
          account_id
          |> Regents.Autolaunch.query_to_stocks_launch_draft_naming_listed_launch(name, symbol,
            actor: @system
          )
          |> Regents.Autolaunch.clear_stocks_launch_draft(actor: @system)
      end

    case res do
      %Ash.BulkResult{status: :success} -> :ok
      %Ash.BulkResult{errors: errors} -> {:error, Ash.Error.to_error_class(errors)}
    end
  end
end
