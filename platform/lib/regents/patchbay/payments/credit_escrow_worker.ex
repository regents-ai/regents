defmodule Regents.Patchbay.Payments.CreditEscrowWorker do
  @moduledoc """
  Submits a paid priority report's escrow credit to Base once the payer's USDC
  transfer has landed in a block.

  Replaces inline `Process.sleep/1` polling with durable Oban `{:snooze, 1}`
  rechecks so deploys or restarts never strand a paid priority credit and web
  requests never block waiting on chain finality.
  """

  use Oban.Worker,
    queue: :patchbay_default,
    max_attempts: 5,
    unique: [
      period: :infinity,
      keys: [:report_id],
      states: [:available, :scheduled, :executing, :retryable]
    ]

  require Logger

  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Patchbay.Escrow
  alias Regents.Patchbay.Forum
  alias Regents.Patchbay.Forum.Report

  @max_landing_polls 30

  @settled_or_confirmed [
    :credited,
    :refund_failed,
    :release_submitted,
    :release_failed,
    :released,
    :refunded
  ]

  @doc "Enqueues an idempotent escrow credit job for a paid priority report."
  @spec enqueue(Ash.UUID.t(), String.t() | nil, String.t(), pos_integer()) ::
          {:ok, Oban.Job.t()} | {:error, Ecto.Changeset.t()}
  def enqueue(report_id, tx_hash, payer_address, amount_atomic) do
    %{
      report_id: report_id,
      tx_hash: tx_hash,
      payer_address: payer_address,
      amount_atomic: amount_atomic
    }
    |> new()
    |> Oban.insert()
  end

  @impl Oban.Worker
  def perform(%Oban.Job{
        attempt: attempt,
        args: %{
          "report_id" => report_id,
          "tx_hash" => tx_hash,
          "payer_address" => payer_address,
          "amount_atomic" => amount_atomic
        }
      }) do
    case Forum.get_report(report_id, actor: %SystemActor{}, not_found_error?: false) do
      {:ok, nil} ->
        :ok

      {:ok, %Report{escrow_credit_tx_hash: hash}} when is_binary(hash) ->
        :ok

      {:ok, %Report{escrow_status: status}} when status in @settled_or_confirmed ->
        :ok

      {:ok, %Report{} = report} ->
        credit_when_landed(report, tx_hash, payer_address, amount_atomic, attempt)

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp credit_when_landed(report, tx_hash, payer_address, amount_atomic, attempt) do
    case Escrow.check_landed(tx_hash) do
      :ok ->
        reconcile_or_submit_credit(report, payer_address, amount_atomic)

      {:error, :not_landed} when attempt < @max_landing_polls ->
        {:snooze, 1}

      {:error, reason} ->
        record_failure(report, reason)
    end
  end

  # Observe Base first so a crash/deploy right after broadcasting a credit tx
  # never broadcasts twice or downgrades a chain-funded bounty to :credit_failed.
  defp reconcile_or_submit_credit(report, payer_address, amount_atomic) do
    case Escrow.post(report.id) do
      {:ok, %{status: status}} when status in [:funded, :released, :refunded] ->
        :ok

      {:ok, %{status: :none}} ->
        submit_credit(report, payer_address, amount_atomic)

      {:error, :not_configured} ->
        record_failure(report, :not_configured)

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp submit_credit(report, payer_address, amount_atomic) do
    case Escrow.credit(report.id, payer_address, amount_atomic) do
      {:ok, credit_tx_hash} ->
        record_credit(report, :credit_submitted, credit_tx_hash)

      {:error, reason} ->
        record_failure(report, reason)
    end
  end

  defp record_failure(report, reason) do
    case Escrow.post(report.id) do
      {:ok, %{status: status}} when status in [:funded, :released, :refunded] ->
        :ok

      _not_funded ->
        Logger.warning(
          "Escrow credit for report #{report.id} was not handed to Base: #{inspect(reason)}"
        )

        record_credit(report, :credit_failed, nil)
    end
  end

  defp record_credit(report, status, tx_hash) do
    case Forum.record_escrow_credit(
           report,
           %{escrow_status: status, escrow_credit_tx_hash: tx_hash},
           actor: %SystemActor{}
         ) do
      {:ok, _updated} ->
        :ok

      {:error, reason} ->
        settle_or_retry(report.id, reason)
    end
  end

  defp settle_or_retry(report_id, reason) do
    case Forum.get_report(report_id, actor: %SystemActor{}, not_found_error?: false) do
      {:ok, %Report{escrow_status: current}} when current in @settled_or_confirmed -> :ok
      {:ok, nil} -> :ok
      _still_pending -> {:error, reason}
    end
  end
end
