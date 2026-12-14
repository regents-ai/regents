defmodule Regents.Techtree.Billing.StripeRefundWorker do
  @moduledoc """
  Automated idempotent Stripe refund worker on the `:techtree_stripe` queue.

  Executes `POST /v1/refunds` ONLY when a Stripe-paid order is in a closed
  refundable state (`:delivered`, `:failed`, `:cancelled`) with `paid_at != nil`,
  `refund_cents > 0`, `refunded_at == nil`, and `refund_state` in
  `[:refund_due, :refund_submitted, :refund_failed]`.

  Preserves TLA+ `RefundOnlyWhenClosedAndPaid` strictly and uses deterministic
  idempotency keys (`"techtree-refund-<order_id>-<refund_cents>"`) so retries
  can never double-refund a customer.
  """

  use Oban.Worker,
    queue: :techtree_stripe,
    max_attempts: 10,
    unique: [
      keys: [:order_id],
      period: :infinity,
      states: [:available, :scheduled, :executing, :retryable]
    ]

  require Logger

  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Repo
  alias Regents.Techtree.Billing.{RailCoordinator, Stripe, StripeConfig}
  alias Regents.Techtree.Factory
  alias Regents.Techtree.Factory.Order

  @sys %SystemActor{}
  @refundable_states [:delivered, :failed, :cancelled]

  @doc "Enqueues an automated Stripe refund job for `order_id`."
  @spec enqueue(Ecto.UUID.t()) :: {:ok, Oban.Job.t()} | {:error, term()}
  def enqueue(order_id) when is_binary(order_id),
    do: %{order_id: order_id} |> new() |> Oban.insert()

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"order_id" => order_id}}) when is_binary(order_id) do
    if StripeConfig.configured?() do
      process_refund(order_id)
    else
      {:cancel, :billing_not_configured}
    end
  end

  def perform(%Oban.Job{}), do: {:cancel, :invalid_args}

  defp process_refund(order_id) do
    case claim_refund_intent(order_id) do
      {:proceed, order} ->
        execute_stripe_refund(order)

      {:check_existing, order} ->
        reconcile_submitted_refund(order)

      {:skip, _reason} ->
        :ok

      {:cancel, reason} ->
        {:cancel, reason}
    end
  end

  defp claim_refund_intent(order_id) do
    {:ok, result} =
      Repo.transaction(fn ->
        Factory
        |> Order.lock_for_update!(order_id)
        |> classify_locked_refund()
      end)

    result
  end

  defp classify_locked_refund(nil), do: {:cancel, :order_not_found}
  defp classify_locked_refund(%Order{refunded_at: %DateTime{}}), do: {:skip, :already_refunded}
  defp classify_locked_refund(%Order{refund_state: :refunded}), do: {:skip, :already_refunded}

  defp classify_locked_refund(%Order{state: state}) when state not in @refundable_states,
    do: {:cancel, :order_not_closed}

  defp classify_locked_refund(%Order{paid_at: nil}), do: {:cancel, :order_unpaid}

  defp classify_locked_refund(%Order{stripe_payment_intent_id: nil}),
    do: {:cancel, :missing_payment_intent}

  defp classify_locked_refund(%Order{refund_cents: cents})
       when not is_integer(cents) or cents <= 0,
       do: {:skip, :zero_refund}

  defp classify_locked_refund(
         %Order{refund_state: :refund_submitted, stripe_refund_reference: ref} = order
       )
       when is_binary(ref) and ref != "",
       do: {:check_existing, order}

  defp classify_locked_refund(%Order{} = order) do
    {:ok, submitted} = Order.mark_stripe_refund_submitted(order, %{}, actor: @sys)
    {:proceed, submitted}
  end

  defp execute_stripe_refund(order) do
    case Stripe.create_refund(order.stripe_payment_intent_id, order.refund_cents, order.id) do
      {:ok, %{"id" => refund_id, "status" => "succeeded"}} ->
        finalize_refund_succeeded(order.id, refund_id, order.refund_cents)

      {:ok, %{"id" => refund_id, "status" => status}}
      when status in ["pending", "requires_action"] ->
        _ =
          Order.mark_stripe_refund_submitted(
            order,
            %{stripe_refund_reference: refund_id},
            actor: @sys
          )

        {:snooze, 30}

      {:ok, %{"id" => refund_id, "status" => status}} when status in ["failed", "canceled"] ->
        finalize_refund_failed(order.id, refund_id)
        {:error, {:stripe_refund_failed, status}}

      {:error, {400, msg}} ->
        handle_stripe_400(order, msg)

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp handle_stripe_400(order, msg) do
    if String.contains?(String.downcase(msg), "already been refunded") do
      finalize_refund_succeeded(
        order.id,
        order.stripe_refund_reference || "re_already_refunded",
        order.refund_cents
      )
    else
      case finalize_refund_failed(order.id, order.stripe_refund_reference) do
        :ok -> {:cancel, {400, msg}}
        {:error, reason} -> {:error, reason}
      end
    end
  end

  defp reconcile_submitted_refund(order) do
    case Stripe.get_refund(order.stripe_refund_reference) do
      {:ok, %{"id" => refund_id, "status" => "succeeded"}} ->
        finalize_refund_succeeded(order.id, refund_id, order.refund_cents)

      {:ok, %{"status" => status}} when status in ["pending", "requires_action"] ->
        {:snooze, 30}

      {:ok, %{"id" => refund_id, "status" => status}} when status in ["failed", "canceled"] ->
        finalize_refund_failed(order.id, refund_id)
        {:error, {:stripe_refund_failed, status}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp finalize_refund_succeeded(order_id, refund_id, amount_cents) do
    now = db_clock_timestamp()

    case Repo.transaction(fn ->
           order_id
           |> lock_order()
           |> apply_refund_succeeded(refund_id, amount_cents, now)
         end) do
      {:ok, {:updated, updated}} ->
        Factory.broadcast_order_update(updated)

        :telemetry.execute(
          [:regents, :techtree, :billing, :refund],
          %{amount_cents: amount_cents},
          %{rail: "stripe_checkout", status: "succeeded", offer: updated.offer}
        )

        :ok

      {:ok, :already_refunded} ->
        :ok

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp apply_refund_succeeded(nil, _refund_id, _amount_cents, _now), do: :already_refunded

  defp apply_refund_succeeded(%Order{refunded_at: %DateTime{}}, _refund_id, _amount_cents, _now),
    do: :already_refunded

  defp apply_refund_succeeded(%Order{} = order, refund_id, amount_cents, now) do
    case Order.mark_stripe_refunded(
           order,
           %{
             stripe_refund_reference: refund_id,
             refund_cents: amount_cents,
             stripe_synced_at: now
           },
           actor: @sys
         ) do
      {:ok, done} ->
        _ =
          RailCoordinator.update_settlement_status_for_order(done, "refunded", %{
            "refund_id" => refund_id,
            "refund_cents" => amount_cents
          })

        {:updated, done}

      {:error, reason} ->
        Repo.rollback(reason)
    end
  end

  defp finalize_refund_failed(order_id, refund_id) do
    now = db_clock_timestamp()

    case Repo.transaction(fn ->
           order_id
           |> lock_order()
           |> apply_refund_failed(refund_id, now)
         end) do
      {:ok, {:updated, updated}} ->
        Factory.broadcast_order_update(updated)

        :telemetry.execute(
          [:regents, :techtree, :billing, :refund],
          %{amount_cents: updated.refund_cents || 0},
          %{rail: "stripe_checkout", status: "failed", offer: updated.offer}
        )

        :ok

      {:ok, :ignored} ->
        :ok

      {:error, reason} ->
        Logger.warning(
          "techtree stripe finalize_refund_failed failed order=#{order_id}: #{inspect(reason)}"
        )

        {:error, reason}
    end
  end

  defp apply_refund_failed(nil, _refund_id, _now), do: :ignored
  defp apply_refund_failed(%Order{refunded_at: %DateTime{}}, _refund_id, _now), do: :ignored
  defp apply_refund_failed(%Order{refund_state: :refund_failed}, _refund_id, _now), do: :ignored

  defp apply_refund_failed(%Order{state: state}, _refund_id, _now)
       when state not in @refundable_states,
       do: :ignored

  defp apply_refund_failed(%Order{} = order, refund_id, now) do
    case Order.mark_stripe_refund_failed(
           order,
           %{
             stripe_refund_reference: refund_id || order.stripe_refund_reference,
             stripe_synced_at: now
           },
           actor: @sys
         ) do
      {:ok, failed} -> {:updated, failed}
      {:error, reason} -> Repo.rollback(reason)
    end
  end

  defp lock_order(order_id), do: Order.lock_for_update!(Factory, order_id)

  defp db_clock_timestamp do
    %{rows: [[ts]]} = Repo.query!("SELECT clock_timestamp()")
    ts
  end
end
