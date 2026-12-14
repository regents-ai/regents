defmodule Regents.Techtree.Billing.StripeSync do
  @moduledoc """
  Pull-verified Stripe synchronization for Techtree Skill & Environment Uplift
  orders, modeled 1:1 on `SiwaServer.Billing.Subscription.sync/2`.

  Safety invariants:
  1. Always reads `SELECT clock_timestamp()` BEFORE calling Stripe's GET API,
     then acquires a `FOR UPDATE` row lock on `techtree_app.job_orders` and
     drops stale reads (`fetched_at <= order.stripe_synced_at`).
  2. Verifies `livemode`, `currency == "usd"`, `amount_total == order.accepted_max_cents`,
     and `metadata["order_id"] == order.id` / `client_reference_id == order.id`
     before accepting settlement.
  3. Canonical Stripe payment references:
     - Pre-settlement Checkout session: `"stripe:cs:" <> session_id`
     - Settled PaymentIntent: `"stripe:pi:" <> pi_id`
  4. Enforces TLA+ `RecordCancelledPayment`: if Stripe payment completes AFTER
     the order is `:cancelled` or `:expired`, records payment proof on
     `:cancelled`, sets `refund_cents = amount_total` and `refund_state = :refund_due`,
     NEVER starts compute, and immediately enqueues `StripeRefundWorker`.
  5. Disputes (`charge.dispute.created`) stamp `disputed_at` so
     `Order.SelfServeAutoRelease` fails closed while a chargeback is open.
  """

  require Logger

  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Repo
  alias Regents.Techtree.Billing
  alias Regents.Techtree.Billing.{RailCoordinator, Stripe, StripeConfig, StripeRefundWorker}
  alias Regents.Techtree.Factory
  alias Regents.Techtree.Factory.Order

  @sys %SystemActor{}
  @open_refundable_states [:paid, :running, :awaiting_decision, :review]
  @refundable_states [:delivered, :failed, :cancelled]

  @doc """
  Fetches Checkout Session `session_id` from Stripe and synchronizes its bound
  order under a `FOR UPDATE` row lock using DB `clock_timestamp()` ordering.
  """
  @spec sync_checkout_session(String.t()) :: {:ok, atom()} | Stripe.error() | {:error, term()}
  def sync_checkout_session(session_id) when is_binary(session_id) and session_id != "" do
    with {:ok, cfg} <- fetch_config(),
         fetched_at = db_clock_timestamp(),
         {:ok, session} <- Stripe.get_checkout_session(session_id) do
      apply_checkout_session(session, cfg, fetched_at)
    end
  end

  @doc "Syncs refund status from a Stripe Charge ID (`charge.refunded`)."
  @spec sync_charge_refund(String.t()) :: {:ok, atom()} | Stripe.error() | {:error, term()}
  def sync_charge_refund(charge_id) when is_binary(charge_id) and charge_id != "" do
    with {:ok, _cfg} <- fetch_config(),
         fetched_at = db_clock_timestamp(),
         {:ok, charge} <- Stripe.get_charge(charge_id) do
      apply_charge_refund(charge, fetched_at)
    end
  end

  @doc "Syncs refund status from a Stripe Refund ID (`charge.refund.updated`)."
  @spec sync_refund(String.t()) :: {:ok, atom()} | Stripe.error() | {:error, term()}
  def sync_refund(refund_id) when is_binary(refund_id) and refund_id != "" do
    with {:ok, _cfg} <- fetch_config(),
         fetched_at = db_clock_timestamp(),
         {:ok, refund} <- Stripe.get_refund(refund_id) do
      apply_refund_object(refund, fetched_at)
    end
  end

  @doc "Syncs an open or closed Stripe Dispute (`charge.dispute.created` / `closed`)."
  @spec sync_dispute(String.t(), :created | :closed) ::
          {:ok, atom()} | Stripe.error() | {:error, term()}
  def sync_dispute(dispute_id, event_kind)
      when is_binary(dispute_id) and dispute_id != "" and event_kind in [:created, :closed] do
    with {:ok, _cfg} <- fetch_config(),
         fetched_at = db_clock_timestamp(),
         {:ok, dispute} <- Stripe.get_dispute(dispute_id) do
      apply_dispute(dispute, event_kind, fetched_at)
    end
  end

  # --- Checkout Session sync ---

  defp apply_checkout_session(session, cfg, fetched_at) do
    session_id = session["id"]
    order_id = session_order_id(session)

    case find_order_id_for_session(order_id, session_id) do
      nil ->
        {:ok, :not_ours}

      uuid ->
        uuid
        |> run_session_tx(session, cfg, fetched_at)
        |> finish_session_tx()
    end
  end

  defp run_session_tx(uuid, session, cfg, fetched_at) do
    Repo.transaction(fn ->
      take_in_session(uuid, session, cfg, fetched_at)
    end)
  end

  defp finish_session_tx({:ok, {:broadcast, outcome, %Order{} = updated, enqueue_refund?}}) do
    Factory.broadcast_order_update(updated)
    if enqueue_refund?, do: enqueue_refund_job(updated.id)
    emit_settlement_metric(outcome, updated)
    {:ok, outcome}
  end

  defp finish_session_tx({:ok, outcome}), do: {:ok, outcome}
  defp finish_session_tx({:error, reason}), do: {:error, reason}

  defp take_in_session(order_id, session, cfg, fetched_at) do
    case Order.lock_for_update!(Factory, order_id) do
      nil ->
        :not_ours

      %Order{} = order ->
        cond do
          stale_sync?(order, fetched_at) ->
            :older

          not session_matches_order?(order, session, cfg) ->
            record_mismatch(order, session)
            :mismatch

          session["payment_status"] == "paid" ->
            settle_or_refund_paid_session(order, session, fetched_at)

          session["status"] == "expired" ->
            expire_unpaid_session(order, session, fetched_at)

          true ->
            :unchanged
        end
    end
  end

  defp settle_or_refund_paid_session(order, session, fetched_at) do
    pi_id = extract_payment_intent_id(session)
    charge_id = extract_charge_id(session)

    payment_ref =
      if is_binary(pi_id), do: "stripe:pi:" <> pi_id, else: "stripe:cs:" <> session["id"]

    cond do
      not is_nil(order.paid_at) ->
        # Already paid — idempotent update of synced timestamp/charge_id only.
        {:ok, _} =
          Order.sync_stripe_metadata(
            order,
            %{
              stripe_synced_at: fetched_at,
              stripe_charge_id: charge_id || order.stripe_charge_id
            },
            actor: @sys
          )

        :already_paid

      order.state == :awaiting_payment ->
        {:ok, paid} =
          Order.complete_stripe_order(
            order,
            %{
              payment_reference: payment_ref,
              stripe_checkout_session_id: session["id"],
              stripe_payment_intent_id: pi_id,
              stripe_charge_id: charge_id,
              stripe_synced_at: fetched_at
            },
            actor: @sys
          )

        upsert_stripe_settlement(paid, session, pi_id, "settled", fetched_at)
        {:broadcast, :paid, paid, false}

      order.state in [:cancelled, :expired] ->
        # TLA+ RecordCancelledPayment invariant: late payment after cancellation/expiry
        # NEVER starts factory compute; immediately marks refund_due & triggers Stripe refund.
        {:ok, cancelled_paid} =
          Order.record_cancelled_stripe_payment(
            order,
            %{
              payment_reference: payment_ref,
              stripe_checkout_session_id: session["id"],
              stripe_payment_intent_id: pi_id,
              stripe_charge_id: charge_id,
              stripe_synced_at: fetched_at,
              refund_cents: session["amount_total"] || order.accepted_max_cents
            },
            actor: @sys
          )

        upsert_stripe_settlement(cancelled_paid, session, pi_id, "settled", fetched_at)
        {:broadcast, :late_payment_refund_due, cancelled_paid, true}

      true ->
        :ignored
    end
  end

  defp expire_unpaid_session(
         %Order{state: :awaiting_payment, paid_at: nil} = order,
         session,
         fetched_at
       ) do
    {:ok, expired} =
      Order.expire_self_serve_reservation(
        order,
        %{
          stripe_synced_at: fetched_at,
          reason: "Stripe Checkout session expired before payment."
        },
        actor: @sys
      )

    upsert_stripe_settlement(expired, session, nil, "cancelled", fetched_at)
    {:broadcast, :expired, expired, false}
  end

  defp expire_unpaid_session(_order, _session, _fetched_at), do: :unchanged

  # --- Refund & Dispute sync ---

  defp apply_charge_refund(charge, fetched_at) do
    pi_id = charge["payment_intent"]
    refunded_cents = charge["amount_refunded"] || 0
    refund_id = first_refund_id(charge)

    with true <- is_binary(pi_id) and pi_id != "",
         {:ok, %Order{} = found} <- Order.read_by_stripe_payment_intent(pi_id, actor: @sys) do
      sync_order_refund_state(found.id, refund_id, refunded_cents, "succeeded", fetched_at)
    else
      _ -> {:ok, :not_ours}
    end
  end

  defp apply_refund_object(refund, fetched_at) do
    pi_id = refund["payment_intent"]
    refund_id = refund["id"]
    amount = refund["amount"]
    status = refund["status"]

    with true <- is_binary(pi_id) and pi_id != "",
         {:ok, %Order{} = found} <- Order.read_by_stripe_payment_intent(pi_id, actor: @sys) do
      sync_order_refund_state(found.id, refund_id, amount, status, fetched_at)
    else
      _ -> {:ok, :not_ours}
    end
  end

  defp sync_order_refund_state(order_id, refund_id, amount_cents, stripe_status, fetched_at) do
    Repo.transaction(fn ->
      order_id
      |> lock_order()
      |> apply_locked_refund_state(refund_id, amount_cents, stripe_status, fetched_at)
    end)
    |> broadcast_tx_outcome()
  end

  defp apply_locked_refund_state(nil, _refund_id, _amount_cents, _status, _fetched_at),
    do: :not_ours

  defp apply_locked_refund_state(
         %Order{} = order,
         refund_id,
         amount_cents,
         stripe_status,
         fetched_at
       ) do
    cond do
      stale_sync?(order, fetched_at) ->
        :older

      stripe_status == "succeeded" and is_integer(amount_cents) and amount_cents > 0 ->
        mark_refund_succeeded(order, refund_id, amount_cents, fetched_at)

      stripe_status in ["failed", "canceled"] ->
        mark_refund_failed(order, refund_id, fetched_at)

      true ->
        :unchanged
    end
  end

  defp mark_refund_succeeded(%Order{paid_at: nil}, _refund_id, _amount_cents, _fetched_at),
    do: :ignored

  defp mark_refund_succeeded(%Order{refunded_at: %DateTime{}}, _refund_id, _amount_cents, _now),
    do: :already_refunded

  defp mark_refund_succeeded(
         %Order{state: state, payment_rail: "stripe_checkout", refunded_at: nil} = order,
         refund_id,
         amount_cents,
         fetched_at
       )
       when state in @open_refundable_states do
    case Order.cancel_stripe_order_for_refund(order, %{}, actor: @sys) do
      {:ok, cancelled} ->
        apply_mark_stripe_refunded(cancelled, refund_id, amount_cents, fetched_at)

      {:error, reason} ->
        Logger.warning(
          "techtree stripe cancel_stripe_order_for_refund failed order=#{order.id}: #{inspect(reason)}"
        )

        Repo.rollback(reason)
    end
  end

  defp mark_refund_succeeded(%Order{state: state} = order, refund_id, amount_cents, fetched_at)
       when state in @refundable_states do
    apply_mark_stripe_refunded(order, refund_id, amount_cents, fetched_at)
  end

  defp mark_refund_succeeded(_order, _refund_id, _amount_cents, _fetched_at), do: :ignored

  defp apply_mark_stripe_refunded(order, refund_id, amount_cents, fetched_at) do
    case Order.mark_stripe_refunded(
           order,
           %{
             stripe_refund_reference: refund_id || order.stripe_refund_reference,
             refund_cents: amount_cents,
             stripe_synced_at: fetched_at
           },
           actor: @sys
         ) do
      {:ok, updated} ->
        _ =
          RailCoordinator.update_settlement_status_for_order(updated, "refunded", %{
            "refund_id" => refund_id || updated.stripe_refund_reference,
            "refund_cents" => amount_cents
          })

        {:broadcast, :refunded, updated, false}

      {:error, reason} ->
        Logger.warning(
          "techtree stripe mark_stripe_refunded failed order=#{order.id}: #{inspect(reason)}"
        )

        Repo.rollback(reason)
    end
  end

  defp mark_refund_failed(%Order{refunded_at: %DateTime{}}, _refund_id, _fetched_at),
    do: :ignored

  defp mark_refund_failed(%Order{refund_state: :refund_failed}, _refund_id, _fetched_at),
    do: :already_refund_failed

  defp mark_refund_failed(%Order{paid_at: nil}, _refund_id, _fetched_at), do: :ignored

  defp mark_refund_failed(%Order{state: state}, _refund_id, _fetched_at)
       when state not in @refundable_states,
       do: :ignored

  defp mark_refund_failed(%Order{} = order, refund_id, fetched_at) do
    case Order.mark_stripe_refund_failed(
           order,
           %{
             stripe_refund_reference: refund_id || order.stripe_refund_reference,
             stripe_synced_at: fetched_at
           },
           actor: @sys
         ) do
      {:ok, updated} ->
        {:broadcast, :refund_failed, updated, false}

      {:error, reason} ->
        Logger.warning(
          "techtree stripe mark_stripe_refund_failed failed order=#{order.id}: #{inspect(reason)}"
        )

        Repo.rollback(reason)
    end
  end

  defp apply_dispute(dispute, event_kind, fetched_at) do
    pi_id = dispute["payment_intent"]

    with true <- is_binary(pi_id) and pi_id != "",
         {:ok, %Order{} = found} <- Order.read_by_stripe_payment_intent(pi_id, actor: @sys) do
      Repo.transaction(fn ->
        found.id
        |> lock_order()
        |> apply_locked_dispute(dispute, event_kind, fetched_at)
      end)
      |> broadcast_tx_outcome()
    else
      _ -> {:ok, :not_ours}
    end
  end

  defp apply_locked_dispute(nil, _dispute, _event_kind, _fetched_at), do: :not_ours

  defp apply_locked_dispute(%Order{} = order, dispute, event_kind, fetched_at) do
    if stale_sync?(order, fetched_at) do
      :older
    else
      disputed_at = preserve_disputed_at(order, event_kind, fetched_at)
      outcome = dispute_outcome(order, event_kind)
      note = "Stripe dispute #{dispute["id"]} (#{dispute["status"] || event_kind})"

      case Order.record_dispute_state(
             order,
             %{disputed_at: disputed_at, stripe_synced_at: fetched_at, dispute_note: note},
             actor: @sys
           ) do
        {:ok, updated} ->
          maybe_mark_settlement_disputed(updated, outcome, dispute)
          {:broadcast, outcome, updated, false}

        {:error, reason} ->
          Logger.warning(
            "techtree stripe record_dispute_state failed order=#{order.id}: #{inspect(reason)}"
          )

          Repo.rollback(reason)
      end
    end
  end

  defp preserve_disputed_at(%Order{disputed_at: existing}, :created, fetched_at),
    do: existing || fetched_at

  defp preserve_disputed_at(%Order{disputed_at: existing}, _event_kind, _fetched_at),
    do: existing

  defp dispute_outcome(%Order{disputed_at: nil}, :created), do: :created
  defp dispute_outcome(%Order{}, :created), do: :already_disputed
  defp dispute_outcome(%Order{}, event_kind), do: event_kind

  defp maybe_mark_settlement_disputed(updated, :created, dispute) do
    _ =
      RailCoordinator.update_settlement_status_for_order(updated, "disputed", %{
        "dispute_id" => dispute["id"],
        "dispute_status" => dispute["status"] || "created"
      })

    :ok
  end

  defp maybe_mark_settlement_disputed(_updated, _event_kind, _dispute), do: :ok

  defp lock_order(order_id), do: Order.lock_for_update!(Factory, order_id)

  defp broadcast_tx_outcome({:ok, {:broadcast, outcome, %Order{} = updated, _}}) do
    Factory.broadcast_order_update(updated)
    emit_post_sync_metric(outcome, updated)
    {:ok, outcome}
  end

  defp broadcast_tx_outcome({:ok, outcome}), do: {:ok, outcome}
  defp broadcast_tx_outcome({:error, reason}), do: {:error, reason}

  defp emit_post_sync_metric(:refunded, order) do
    :telemetry.execute(
      [:regents, :techtree, :billing, :refund],
      %{amount_cents: order.refund_cents || 0},
      %{rail: "stripe_checkout", status: "succeeded", offer: order.offer}
    )
  end

  defp emit_post_sync_metric(:refund_failed, order) do
    :telemetry.execute(
      [:regents, :techtree, :billing, :refund],
      %{amount_cents: order.refund_cents || 0},
      %{rail: "stripe_checkout", status: "failed", offer: order.offer}
    )
  end

  defp emit_post_sync_metric(:created, _order) do
    :telemetry.execute(
      [:regents, :techtree, :billing, :check_failures],
      %{count: 1},
      %{check: "stripe_dispute_opened"}
    )
  end

  defp emit_post_sync_metric(_outcome, _order), do: :ok

  # --- Validation & helpers ---

  defp fetch_config do
    case StripeConfig.get() do
      {:ok, cfg} -> {:ok, cfg}
      :error -> {:error, :billing_not_configured}
    end
  end

  defp db_clock_timestamp do
    %{rows: [[ts]]} = Repo.query!("SELECT clock_timestamp()")
    ts
  end

  defp stale_sync?(%Order{stripe_synced_at: %DateTime{} = last}, fetched_at),
    do: DateTime.compare(fetched_at, last) != :gt

  defp stale_sync?(_order, _fetched_at), do: false

  defp session_order_id(session) do
    get_in(session, ["metadata", "order_id"]) || session["client_reference_id"]
  end

  defp find_order_id_for_session(order_id, session_id) do
    case Ecto.UUID.cast(order_id || "") do
      {:ok, uuid} ->
        uuid

      :error ->
        case Order.read_by_stripe_checkout_session(session_id, actor: @sys) do
          {:ok, %Order{id: uuid}} -> uuid
          _ -> nil
        end
    end
  end

  defp session_matches_order?(%Order{} = order, session, cfg) do
    metadata = if is_map(session["metadata"]), do: session["metadata"], else: %{}

    order.payment_rail == "stripe_checkout" and
      session_id_matches?(order, session["id"], cfg.livemode) and
      is_boolean(session["livemode"]) and
      session["livemode"] == cfg.livemode and
      session_order_id(session) == order.id and
      required_metadata_matches?(metadata["offer"], order.offer) and
      required_metadata_matches?(metadata["material_sha256"], order.material_sha256) and
      paid_amount_matches?(order, session)
  end

  defp session_id_matches?(%Order{stripe_checkout_session_id: bound_id}, session_id, livemode)
       when is_binary(bound_id) and bound_id != "" and is_binary(session_id) do
    StripeConfig.session_mode_matches?(session_id, livemode) and bound_id == session_id
  end

  defp session_id_matches?(_order, _session_id, _livemode), do: false

  defp required_metadata_matches?(_actual, nil), do: true
  defp required_metadata_matches?(_actual, ""), do: true

  defp required_metadata_matches?(actual, expected)
       when is_binary(actual) and is_binary(expected),
       do: actual == expected

  defp required_metadata_matches?(_actual, _expected), do: false

  defp paid_amount_matches?(order, %{"payment_status" => "paid"} = session) do
    currency = session["currency"] |> to_string() |> String.downcase()
    amount_total = session["amount_total"]
    currency == "usd" and is_integer(amount_total) and amount_total == order.accepted_max_cents
  end

  defp paid_amount_matches?(_order, _session), do: true

  defp record_mismatch(order, session) do
    Logger.error(
      "techtree stripe check failed order=#{order.id} rail=#{inspect(order.payment_rail)} " <>
        "bound_session=#{inspect(order.stripe_checkout_session_id)} session=#{inspect(session["id"])} " <>
        "expected_cents=#{inspect(order.accepted_max_cents)} got_cents=#{inspect(session["amount_total"])} " <>
        "currency=#{inspect(session["currency"])} livemode=#{inspect(session["livemode"])}"
    )

    :telemetry.execute(
      [:regents, :techtree, :billing, :check_failures],
      %{count: 1},
      %{check: "stripe_session_mismatch"}
    )
  end

  defp extract_payment_intent_id(%{"payment_intent" => %{"id" => id}}) when is_binary(id), do: id
  defp extract_payment_intent_id(%{"payment_intent" => id}) when is_binary(id), do: id
  defp extract_payment_intent_id(_), do: nil

  defp extract_charge_id(%{"payment_intent" => %{"latest_charge" => id}}) when is_binary(id),
    do: id

  defp extract_charge_id(%{"payment_intent" => %{"latest_charge" => %{"id" => id}}})
       when is_binary(id),
       do: id

  defp extract_charge_id(_), do: nil

  defp first_refund_id(%{"refunds" => %{"data" => [%{"id" => id} | _]}}) when is_binary(id),
    do: id

  defp first_refund_id(_), do: nil

  defp upsert_stripe_settlement(order, session, pi_id, status, fetched_at) do
    external_id = stripe_external_id(pi_id, session["id"])
    session_key = "stripe:cs:" <> session["id"]
    settled_at = if status == "settled", do: order.paid_at || fetched_at

    receipt = %{
      "session_id" => session["id"],
      "payment_intent_id" => pi_id,
      "payment_status" => session["payment_status"],
      "status" => session["status"]
    }

    case Billing.get_settlement_by_rail_external_id("stripe_checkout", session_key, actor: @sys) do
      {:ok, %{} = existing} ->
        update_existing_stripe_settlement(
          existing,
          status,
          external_id,
          receipt,
          fetched_at,
          settled_at
        )

      _ ->
        reserve_new_stripe_settlement(
          order,
          status,
          external_id,
          session["id"],
          receipt,
          fetched_at,
          settled_at
        )
    end
  end

  defp stripe_external_id(pi_id, _session_id) when is_binary(pi_id), do: "stripe:pi:" <> pi_id
  defp stripe_external_id(_pi_id, session_id), do: "stripe:cs:" <> session_id

  defp update_existing_stripe_settlement(
         existing,
         status,
         external_id,
         receipt,
         fetched_at,
         settled_at
       ) do
    _ =
      Billing.mark_settlement_status(
        existing,
        %{
          status: status,
          external_id: external_id,
          raw_receipt: receipt,
          fetched_at: fetched_at,
          settled_at: settled_at
        },
        actor: @sys
      )
  end

  defp reserve_new_stripe_settlement(
         order,
         status,
         external_id,
         session_id,
         receipt,
         fetched_at,
         settled_at
       ) do
    _ =
      Billing.reserve_settlement(
        %{
          order_id: order.id,
          offer: order.offer || "skills-pilot-x402-v1",
          lane: Atom.to_string(order.lane),
          rail: "stripe_checkout",
          external_id: external_id,
          credential_digest: session_id,
          payer_ref: order.customer_contact_email || order.stripe_checkout_session_id,
          amount_cents: order.accepted_max_cents || 100,
          currency: "usd",
          status: status,
          raw_receipt: receipt,
          fetched_at: fetched_at,
          settled_at: settled_at
        },
        actor: @sys
      )
  end

  defp enqueue_refund_job(order_id) do
    _ = Oban.insert(StripeRefundWorker.new(%{order_id: order_id}))
    :ok
  end

  defp emit_settlement_metric(:paid, order) do
    :telemetry.execute(
      [:regents, :techtree, :billing, :settled],
      %{amount_cents: order.accepted_max_cents || 0},
      %{rail: "stripe_checkout", lane: order.lane, offer: order.offer}
    )
  end

  defp emit_settlement_metric(_outcome, _order), do: :ok
end
