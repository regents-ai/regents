defmodule Regents.Patchbay.Forum.ReleaseAcceptedBounty do
  @moduledoc """
  Pays the accepted answer from escrow. The accept action queues the report,
  reply and the author’s wallet together. The signed bytes and hash are saved
  before broadcast. Retries check Base and may rebroadcast only those bytes
  while the result is unknown.
  """

  use Oban.Worker,
    queue: :patchbay_fees,
    max_attempts: 15,
    unique: [keys: [:report_id], period: :infinity, states: :incomplete]

  import Ecto.Query
  require Logger

  alias Regents.Patchbay.Escrow
  alias Regents.Patchbay.Forum
  alias Regents.Patchbay.Forum.{PriorityRefund, Report}
  alias Regents.Patchbay.Forum.Types.EscrowStatus
  alias Regents.Repo

  @system %Regents.Account.Actors.System{}
  @raw_key "escrow_release_raw_transaction"
  @deadline_key "escrow_release_broadcast_deadline"
  @nonce_key "escrow_release_nonce"
  @recovered_key "escrow_release_recovered"
  @broadcast_window_seconds 300
  @recovery_attempt_budget 5

  def new_payout(%Report{accepted_reply: reply} = report) do
    new(%{report_id: report.id, reply_id: reply.id, wallet: reply.author.wallet_address})
  end

  @impl Oban.Worker
  def perform(%Oban.Job{} = job), do: perform_with(job, Escrow)

  @doc false
  def perform_with(
        %Oban.Job{args: %{"report_id" => id, "reply_id" => reply_id, "wallet" => wallet}} = job,
        escrow
      ) do
    case pay(id, reply_id, wallet, job, escrow) do
      {:error, reason} = error when job.attempt >= job.max_attempts ->
        case update_release(id, reply_id, :release_failed, :keep) do
          {:ok, _report} -> error
          {:error, update_error} -> {:error, {:release_failed, reason, update_error}}
        end

      result ->
        result
    end
  end

  @doc "Records a payout the escrow watcher saw confirmed on Base."
  def record_confirmation(%Report{accepted_reply_id: reply_id} = report) when is_binary(reply_id),
    do: update_release(report.id, reply_id, :released, :keep)

  @doc "Wakes the original payout for an older acceptance once its credit is confirmed."
  def resume_after_credit(%Report{accepted_reply_id: reply_id} = report)
      when is_binary(reply_id) do
    case payout_job(report) do
      %Oban.Job{state: state} = job when state in ["cancelled", "discarded"] ->
        with :ok <- Oban.retry_job(job), do: {:ok, report}

      nil ->
        Logger.warning("Accepted Patchbay bounty #{report.id} has no retained payout job")
        update_release(report.id, reply_id, :release_failed, :keep)

      _job ->
        {:ok, report}
    end
  end

  def resume_after_credit(%Report{} = report), do: {:ok, report}

  @doc """
  Retries a discarded payout when its transaction is confirmed reverted, or when
  it never landed after its broadcast window expired (or failed before signing).
  """
  def retry_reverted(report, escrow \\ Escrow)

  def retry_reverted(%Report{escrow_release_tx_hash: hash} = report, escrow)
      when is_binary(hash) do
    case escrow.outcome(hash) do
      {:ok, :reverted} ->
        Repo.transact(fn -> retry_discarded(report, hash) end)

      {:error, :not_landed} ->
        retry_if_expired_unlanded(report, hash, escrow)

      _unresolved ->
        {:ok, report}
    end
  end

  def retry_reverted(
        %Report{escrow_status: :release_failed, escrow_release_tx_hash: nil} = report,
        _escrow
      ) do
    Repo.transact(fn -> retry_discarded(report, nil) end)
  end

  def retry_reverted(%Report{} = report, _escrow), do: {:ok, report}

  defp retry_if_expired_unlanded(report, hash, escrow) do
    if expired_unlanded_job?(report) and match?({:ok, _}, escrow.operator_nonce()) do
      Repo.transact(fn -> retry_discarded(report, hash) end)
    else
      {:ok, report}
    end
  end

  defp expired_unlanded_job?(report) do
    case payout_job(report) do
      %Oban.Job{state: "discarded", meta: meta} ->
        case Map.get(meta, @deadline_key) do
          deadline when is_integer(deadline) -> deadline <= System.os_time(:second)
          _missing -> true
        end

      _other ->
        false
    end
  end

  defp retry_discarded(report, hash) do
    with {:ok, %Report{escrow_status: :release_failed, escrow_release_tx_hash: ^hash} = current} <-
           Forum.lock_report(report.id, actor: @system),
         %Oban.Job{state: "discarded", meta: meta} = job <- payout_job(current),
         false <- Map.get(meta, @recovered_key, false),
         {:ok, updated} <-
           Forum.record_escrow_release(
             current,
             %{escrow_status: :release_failed, escrow_release_tx_hash: nil},
             actor: @system
           ),
         next_meta =
           meta
           |> Map.drop([@raw_key, @deadline_key, @nonce_key])
           |> Map.put(@recovered_key, true),
         {:ok, job} <-
           Oban.update_job(job, %{
             meta: next_meta,
             max_attempts: max(job.max_attempts, job.attempt + @recovery_attempt_budget)
           }),
         :ok <- Oban.retry_job(job) do
      {:ok, updated}
    else
      {:error, _reason} = error -> error
      _changed_or_no_job -> {:ok, report}
    end
  end

  defp payout_job(%Report{id: id, accepted_reply_id: reply_id}) do
    %{repo: repo, prefix: prefix} = Oban.config()
    worker = Oban.Worker.to_string(__MODULE__)

    from(job in Oban.Job,
      where:
        job.worker == ^worker and
          fragment("? @> ?", job.args, ^%{"report_id" => id, "reply_id" => reply_id}),
      order_by: [desc: job.id],
      limit: 1
    )
    |> repo.one(prefix: prefix)
  end

  defp pay(id, reply_id, wallet, job, escrow) do
    with {:ok, %Report{accepted_reply_id: ^reply_id} = report} <-
           Forum.get_report(id, actor: @system),
         :ok <- ready(report),
         {:ok, post} <- escrow.post(id) do
      advance(report, post, wallet, job, escrow)
    else
      {:ok, _missing} -> {:cancel, :accepted_reply_missing}
      other -> other
    end
  end

  defp ready(%Report{escrow_status: state}) do
    cond do
      EscrowStatus.held?(state) -> :ok
      EscrowStatus.pre_credit?(state) -> {:snooze, 60}
      true -> {:cancel, :bounty_not_held}
    end
  end

  defp advance(report, %{status: :released}, _wallet, _job, _escrow),
    do: record(report, :released, :keep)

  defp advance(report, %{status: :refunded}, _wallet, _job, _escrow) do
    case PriorityRefund.record(report, nil) do
      {:ok, _report} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  defp advance(
         %Report{escrow_release_tx_hash: hash} = report,
         %{status: :funded},
         wallet,
         job,
         escrow
       )
       when is_binary(hash) do
    case escrow.outcome(hash) do
      {:ok, :succeeded} ->
        record(report, :released, hash)

      {:ok, :reverted} when job.attempt >= job.max_attempts ->
        {:error, :release_reverted}

      {:ok, :reverted} ->
        with {:ok, {_report, _job}} <- clear_stale_submission(report, hash, job) do
          {:error, :release_reverted}
        end

      {:error, :not_landed} ->
        rebroadcast_or_resign(report, hash, wallet, job, escrow)

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp advance(report, %{status: :funded}, wallet, job, escrow) do
    sign_and_broadcast(report, wallet, job, [], escrow)
  end

  defp advance(_report, _post, _wallet, _job, _escrow), do: {:error, :escrow_unconfirmed}

  defp sign_and_broadcast(report, wallet, job, prepare_opts, escrow) do
    with {:ok, transaction} <- escrow.prepare_release(report.id, wallet, prepare_opts),
         {:ok, saved} <- save_submission(report, job, transaction) do
      broadcast(transaction.raw, escrow)
      |> case do
        {:snooze, seconds} ->
          {:snooze, seconds}

        other ->
          _ = saved
          other
      end
    end
  end

  defp save_submission(report, job, transaction) do
    Repo.transact(fn ->
      with {:ok, %Report{escrow_release_tx_hash: nil} = current} <-
             Forum.lock_report(report.id, actor: @system),
           true <- EscrowStatus.held?(current.escrow_status),
           true <- current.accepted_reply_id == report.accepted_reply_id,
           {:ok, _updated} <-
             Forum.record_escrow_release(
               current,
               %{escrow_status: :release_submitted, escrow_release_tx_hash: transaction.hash},
               actor: @system
             ) do
        meta =
          Map.merge(job.meta, %{
            @raw_key => transaction.raw,
            @deadline_key => System.os_time(:second) + @broadcast_window_seconds,
            @nonce_key => Map.get(transaction, :nonce)
          })

        Oban.update_job(job, %{meta: meta})
      else
        {:error, _reason} = error -> error
        _changed -> {:error, :payout_state_changed}
      end
    end)
  end

  defp clear_stale_submission(report, expected_hash, job) do
    Repo.transact(fn ->
      with {:ok, %Report{escrow_release_tx_hash: ^expected_hash} = current} <-
             Forum.lock_report(report.id, actor: @system),
           true <- EscrowStatus.held?(current.escrow_status),
           true <- current.accepted_reply_id == report.accepted_reply_id,
           {:ok, updated_report} <-
             Forum.record_escrow_release(
               current,
               %{escrow_status: :release_failed, escrow_release_tx_hash: nil},
               actor: @system
             ),
           {:ok, updated_job} <-
             Oban.update_job(job, %{
               meta: Map.drop(job.meta, [@raw_key, @deadline_key, @nonce_key])
             }) do
        {:ok, {updated_report, updated_job}}
      else
        {:error, _reason} = error -> error
        _changed -> {:error, :payout_state_changed}
      end
    end)
  end

  defp rebroadcast_or_resign(
         report,
         hash,
         wallet,
         %Oban.Job{meta: meta} = job,
         escrow
       ) do
    raw = Map.get(meta, @raw_key)
    deadline = Map.get(meta, @deadline_key)

    if is_binary(raw) and is_integer(deadline) and deadline > System.os_time(:second) do
      broadcast(raw, escrow)
    else
      resign_after_window(report, hash, wallet, job, escrow)
    end
  end

  # Once the broadcast window closes with no receipt, check whether the operator
  # nonce was already consumed on Base:
  # - If another transaction used the nonce (`confirmed_nonce > saved_nonce`),
  #   the old signed bytes can never land, so treat it as reverted and re-sign
  #   with a fresh pending nonce.
  # - If the nonce is still unused (`confirmed_nonce <= saved_nonce`), re-sign
  #   at the same nonce with fresh gas so at most one transaction can ever mine.
  defp resign_after_window(report, hash, wallet, %Oban.Job{meta: meta} = job, escrow) do
    saved_nonce = Map.get(meta, @nonce_key)

    case escrow.operator_nonce() do
      {:ok, confirmed_nonce} when is_integer(confirmed_nonce) ->
        prepare_opts =
          if is_integer(saved_nonce) and confirmed_nonce <= saved_nonce,
            do: [nonce: saved_nonce],
            else: []

        with {:ok, {cleared_report, cleared_job}} <- clear_stale_submission(report, hash, job) do
          sign_and_broadcast(cleared_report, wallet, cleared_job, prepare_opts, escrow)
        end

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp broadcast(raw, escrow) do
    case escrow.broadcast_signed(raw) do
      :ok -> {:snooze, 10}
      {:error, :broadcast_unconfirmed} -> {:snooze, 10}
      {:error, reason} -> {:error, reason}
    end
  end

  defp record(report, status, hash) do
    case update_release(report.id, report.accepted_reply_id, status, hash) do
      {:ok, _report} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  defp update_release(id, reply_id, status, hash) do
    Repo.transact(fn -> record_current(id, reply_id, status, hash) end)
  end

  defp record_current(id, reply_id, status, hash) do
    case Forum.lock_report(id, actor: @system) do
      {:ok, %Report{accepted_reply_id: ^reply_id} = current} ->
        maybe_record_release(current, status, hash)

      {:ok, closed} ->
        {:ok, closed}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp maybe_record_release(current, status, hash) do
    if EscrowStatus.held?(current.escrow_status) do
      hash = if hash == :keep, do: current.escrow_release_tx_hash, else: hash

      Forum.record_escrow_release(
        current,
        %{escrow_status: status, escrow_release_tx_hash: hash},
        actor: @system
      )
    else
      {:ok, current}
    end
  end
end
