defmodule Regents.Techtree.Billing.FileversePublishWorker do
  @moduledoc """
  Decoupled Oban worker (`queue: :techtree_fileverse`) for asynchronous
  Fileverse.io initial-input and final-output dDoc publication & retry.

  Ensures external Fileverse HTTP calls never hold a Postgres transaction open
  and never roll back a committed `:delivered` or `:paid` order transition.
  """

  use Oban.Worker,
    queue: :techtree_fileverse,
    max_attempts: 5,
    unique: [
      keys: [:order_id, :kind],
      period: 300,
      states: [:available, :scheduled, :executing, :retryable]
    ]

  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Techtree.Factory
  alias Regents.Techtree.Factory.{Fileverse, Order}
  alias Regents.Techtree.Projects.Package

  @sys %SystemActor{}

  @doc "Enqueues a Fileverse publication job (`initial` or `final`) for `order_id`."
  @spec enqueue(Ecto.UUID.t(), String.t()) :: {:ok, Oban.Job.t()} | {:error, term()}
  def enqueue(order_id, kind) when is_binary(order_id) and kind in ["initial", "final"] do
    %{order_id: order_id, kind: kind} |> new() |> Oban.insert()
  end

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"order_id" => order_id, "kind" => kind}})
      when is_binary(order_id) and kind in ["initial", "final"] do
    if Fileverse.configured?() do
      publish(order_id, kind)
    else
      :ok
    end
  end

  def perform(%Oban.Job{}), do: {:cancel, :invalid_args}

  defp publish(order_id, "initial") do
    with {:ok, %Order{} = order} <- Factory.get_order_artifacts_for_insight(order_id),
         true <- is_nil(order.input_fileverse_ddoc_id) and is_binary(order.material_archive),
         {:ok, inspection} <- inspect_intake(order),
         {:ok, fv} <- Fileverse.publish_initial_input(order, inspection),
         {:ok, updated} <-
           Factory.record_fileverse_links(
             order,
             %{
               input_fileverse_ddoc_id: fv.ddoc_id,
               input_fileverse_url: fv.url,
               input_fileverse_sync_status: fv.sync_status
             },
             actor: @sys
           ) do
      Factory.broadcast_order_update(updated)
      :ok
    else
      {:ok, nil} -> :ok
      false -> :ok
      {:error, :not_configured} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  defp publish(order_id, "final") do
    with {:ok, %Order{} = order} <- Factory.get_order_artifacts_for_insight(order_id),
         true <- is_nil(order.output_fileverse_ddoc_id) and is_binary(order.staged_report),
         {:ok, fv} <-
           Fileverse.publish_final_output(order, %{
             report: order.staged_report,
             sha256: order.staged_sha256,
             verdict: order.staged_verdict
           }),
         {:ok, updated} <-
           Factory.record_fileverse_links(
             order,
             %{
               output_fileverse_ddoc_id: fv.ddoc_id,
               output_fileverse_url: fv.url,
               output_fileverse_sync_status: fv.sync_status
             },
             actor: @sys
           ) do
      Factory.broadcast_order_update(updated)
      :ok
    else
      {:ok, nil} -> :ok
      false -> :ok
      {:error, :not_configured} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  defp inspect_intake(%Order{lane: :skills} = order) do
    Package.inspect_skills_intake(order.material_archive,
      allow_synthesized_env: Order.synthesized_env?(order)
    )
  end

  defp inspect_intake(%Order{} = order) do
    {:ok,
     %{
       sha256: order.material_sha256,
       size: order.material_size || byte_size(order.material_archive),
       skill_md: "",
       cases: [],
       collateral_files: [],
       paths: []
     }}
  end
end
