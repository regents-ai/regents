defmodule Regents.Autolaunch.LaunchReviews do
  @moduledoc false
  alias Regents.Account.Actors.System
  alias Regents.Autolaunch.{LabLaunchChainClient, LabProjection, LaunchedDrafts, LaunchOperation}
  alias Regents.Autolaunch.Stocks.LabLaunchChainClient, as: StocksLabLaunchChainClient
  alias Regents.Autolaunch.Stocks.LabProjection, as: StocksLabProjection
  alias Regents.Autolaunch.Stocks.LaunchOperation, as: StocksLaunchOperation

  @system %System{}

  # A read that cannot be this review's transaction.
  @not_this_review [:transaction_mismatch, :invalid_confirmation]
  @type kind :: :launch | :stocks_launch
  @type answer :: {:listed, integer(), map()} | {:unlisted, atom()} | {:pending, term()}

  def recover(kind, %{chain_id: chain_id, launcher: launcher, transaction_hash: hash}) do
    case candidates(kind, chain_id, launcher) do
      {:ok, reviews} -> match(kind, reviews, String.downcase(hash), :no_matching_review)
      {:error, reason} -> {:pending, reason}
    end
  end

  def confirm(kind, action_id, hash) do
    case by_action_id(kind, action_id) do
      {:ok, nil} -> {:unlisted, :no_matching_review}
      {:ok, review} -> match(kind, [review], String.downcase(hash), :no_matching_review)
      {:error, reason} -> {:pending, reason}
    end
  end

  defp by_action_id(:launch, action_id),
    do: Regents.Autolaunch.get_launch_review_by_action_id(action_id, actor: @system)

  defp by_action_id(:stocks_launch, action_id),
    do: Regents.Autolaunch.get_stocks_launch_review_by_action_id(action_id, actor: @system)

  defp candidates(:launch, chain_id, launcher),
    do: Regents.Autolaunch.list_launch_reviews_for_signer(launcher, chain_id, actor: @system)

  defp candidates(:stocks_launch, chain_id, launcher),
    do:
      Regents.Autolaunch.list_stocks_launch_reviews_for_signer(launcher, chain_id, actor: @system)

  defp match(_kind, [], _hash, :no_matching_review), do: {:unlisted, :no_matching_review}
  defp match(_kind, [], _hash, reason), do: {:pending, reason}

  defp match(kind, [review | rest], hash, waiting) do
    case client(kind).verify(review.review, hash) do
      {:ok, %{outcome: :confirmed, result: result}} -> adopt(kind, review.id, result)
      {:ok, %{outcome: :pending}} -> match(kind, rest, hash, :chain_pending)
      {:ok, %{outcome: _not_this_review}} -> match(kind, rest, hash, waiting)
      {:error, reason} when reason in @not_this_review -> match(kind, rest, hash, waiting)
      {:error, reason} -> match(kind, rest, hash, reason)
    end
  end

  # Under the review's lock, so a page's confirmation and discovery of the same
  # listing. The listing's notifications are sent once the transaction has
  defp adopt(kind, id, result) do
    Ash.transaction(resource(kind), fn ->
      with {:ok, review} <- locked(kind, id),
           {:ok, notifications} <- project(kind, review, result),
           {:ok, review} <- verified(kind, review, result),
           :ok <- start_over(kind, review) do
        {review.human_account_id, result, notifications}
      else
        {:error, reason} -> Ash.DataLayer.rollback(resource(kind), reason)
      end
    end)
    |> case do
      {:ok, {account_id, result, notifications}} ->
        Ash.Notifier.notify(notifications)
        {:listed, account_id, result}

      {:error, error} ->
        {:pending, error}
    end
  end

  defp locked(:launch, id), do: Regents.Autolaunch.lock_launch_review(id, actor: @system)

  defp locked(:stocks_launch, id),
    do: Regents.Autolaunch.lock_stocks_launch_review(id, actor: @system)

  defp verified(:launch, %{state: :prepared} = review, result),
    do: Regents.Autolaunch.verify_launch_review(review, %{result: result}, actor: @system)

  defp verified(:stocks_launch, %{state: :prepared} = review, result),
    do: Regents.Autolaunch.verify_stocks_launch_review(review, %{result: result}, actor: @system)

  defp verified(_kind, review, _result), do: {:ok, review}

  defp start_over(kind, %{human_account_id: account_id, review: %{"facts" => facts}}),
    do: LaunchedDrafts.clear(draft_kind(kind), account_id, facts["name"], facts["symbol"])

  defp draft_kind(:launch), do: :revstake
  defp draft_kind(:stocks_launch), do: :memestock
  defp project(:launch, review, result), do: LabProjection.project_launch(review, result)

  defp project(:stocks_launch, review, result),
    do: StocksLabProjection.project_launch(review, result)

  defp resource(:launch), do: LaunchOperation
  defp resource(:stocks_launch), do: StocksLaunchOperation
  defp client(:launch), do: LabLaunchChainClient
  defp client(:stocks_launch), do: StocksLabLaunchChainClient
end
