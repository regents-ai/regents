defmodule Regents.Techtree.Billing.StripeSweepWorker do
  @moduledoc """
  Periodic 5-minute maintenance & reconciliation sweep on `:techtree_billing`
  (modeled 1:1 on `SiwaServer.Billing.SweepWorker`):

  1. Prunes `techtree_app.stripe_events` older than 30 days.
  2. Prunes `techtree_app.webhook_quarantine` older than 14 days.
  3. Expires stale unpaid self-serve x402/MPP reservations (`> 30 min`) so
     abandoned attempts never permanently leak promo slots.
  4. When Stripe is configured:
     - Enqueues `StripeReconcileWorker` for `:awaiting_payment` Stripe orders
       older than 2 minutes (recovers missed webhooks & expires abandoned checkouts).
     - Enqueues `StripeRefundWorker` for closed Stripe orders with
       `refund_state IN ('refund_due', 'refund_submitted')`.
  5. Emits overdue refund alert telemetry for unpaid x402/MPP refunds older than 24h.
  """

  use Oban.Worker,
    queue: :techtree_billing,
    max_attempts: 1,
    unique: [period: :infinity, states: [:available, :scheduled, :executing, :retryable]]

  import Ecto.Query

  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Repo

  alias Regents.Techtree.Billing.{
    SelfServe,
    StripeConfig,
    StripeReconcileWorker,
    StripeRefundWorker,
    WebhookQuarantine
  }

  alias Regents.Techtree.Factory
  alias Regents.Techtree.Factory.Order

  @sys %SystemActor{}
  @notice_days 30
  @reservation_ttl_minutes 30
  @reconcile_grace_seconds 120
  @overdue_refund_hours 24

  @impl Oban.Worker
  def perform(%Oban.Job{}) do
    forget_old_notices()
    WebhookQuarantine.prune()
    expire_stale_crypto_reservations()
    emit_overdue_crypto_refund_metrics()

    if StripeConfig.configured?() do
      enqueue_pending_stripe_reconciliations()
      enqueue_pending_stripe_refunds()
    end

    :ok
  end

  # Retention purge against the non-Ash `techtree_app.stripe_events` ledger.
  defp forget_old_notices do
    Repo.delete_all(
      from(e in "stripe_events",
        where: e.inserted_at < fragment("now() - make_interval(days => ?)", ^@notice_days)
      ),
      prefix: "techtree_app"
    )
  end

  # Schemaless ID-only sweep query so expired reservations are transitioned via
  # `Order.expire_self_serve_reservation/3` without loading archive blobs.
  defp expire_stale_crypto_reservations do
    cutoff = DateTime.add(DateTime.utc_now(), -@reservation_ttl_minutes * 60, :second)
    offers = SelfServe.offers()

    ids =
      Repo.all(
        from(o in "job_orders",
          where:
            o.offer in ^offers and o.state == "awaiting_payment" and is_nil(o.paid_at) and
              (is_nil(o.payment_rail) or o.payment_rail != "stripe_checkout") and
              is_nil(o.payment_transaction_hash) and
              o.requested_at < ^cutoff,
          select: o.id,
          limit: 100
        ),
        prefix: "techtree_app"
      )

    Enum.each(ids, fn raw_id ->
      with {:ok, uuid} <- Ecto.UUID.load(raw_id),
           {:ok, %Order{} = order} <- Factory.get_bridge_order(uuid, actor: @sys) do
        _ =
          Order.expire_self_serve_reservation(
            order,
            %{
              reason:
                "Unpaid x402/MPP reservation expired after #{@reservation_ttl_minutes} minutes."
            },
            actor: @sys
          )
      end
    end)
  end

  # Schemaless ID-only sweep query to enqueue `StripeReconcileWorker` without
  # loading full Ash Order records or binary archives.
  defp enqueue_pending_stripe_reconciliations do
    cutoff = DateTime.add(DateTime.utc_now(), -@reconcile_grace_seconds, :second)

    ids =
      Repo.all(
        from(o in "job_orders",
          where:
            o.payment_rail == "stripe_checkout" and o.state == "awaiting_payment" and
              is_nil(o.paid_at) and not is_nil(o.stripe_checkout_session_id) and
              o.requested_at < ^cutoff,
          select: o.id,
          limit: 100
        ),
        prefix: "techtree_app"
      )

    Enum.each(ids, fn raw_id ->
      with {:ok, uuid} <- Ecto.UUID.load(raw_id) do
        _ = StripeReconcileWorker.enqueue(uuid)
      end
    end)
  end

  # Schemaless ID-only sweep query to enqueue `StripeRefundWorker` for closed
  # Stripe orders with an unpaid refund balance.
  defp enqueue_pending_stripe_refunds do
    ids =
      Repo.all(
        from(o in "job_orders",
          where:
            o.payment_rail == "stripe_checkout" and
              o.state in ["delivered", "failed", "cancelled"] and
              not is_nil(o.paid_at) and is_nil(o.refunded_at) and
              o.refund_cents > 0 and
              o.refund_state in ["refund_due", "refund_submitted"] and
              not is_nil(o.stripe_payment_intent_id),
          select: o.id,
          limit: 100
        ),
        prefix: "techtree_app"
      )

    Enum.each(ids, fn raw_id ->
      with {:ok, uuid} <- Ecto.UUID.load(raw_id) do
        _ = StripeRefundWorker.enqueue(uuid)
      end
    end)
  end

  # Read-only aggregate count for overdue crypto refund telemetry.
  defp emit_overdue_crypto_refund_metrics do
    cutoff = DateTime.add(DateTime.utc_now(), -@overdue_refund_hours * 3600, :second)

    overdue =
      Repo.one(
        from(o in "job_orders",
          where:
            (is_nil(o.payment_rail) or o.payment_rail != "stripe_checkout") and
              o.state in ["delivered", "failed", "cancelled"] and
              not is_nil(o.paid_at) and is_nil(o.refunded_at) and
              o.refund_cents > 0 and
              coalesce(o.delivered_at, coalesce(o.cancelled_at, o.requested_at)) < ^cutoff,
          select: count(o.id)
        ),
        prefix: "techtree_app"
      ) || 0

    if overdue > 0 do
      :telemetry.execute(
        [:regents, :techtree, :billing, :overdue_refunds],
        %{count: overdue},
        %{rail: "crypto"}
      )
    end
  end
end
