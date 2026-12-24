defmodule Regents.Techtree.Billing.RailCoordinator do
  @moduledoc """
  Unified 3-rail payment coordinator & response serializer shared by Techtree
  Skill Uplift (`:skills`) and Environment Uplift (`:environments`) across
  `x402` (Base & Arc), `MPP` (Tempo & Arc), and `Stripe Checkout`.

  Responsibilities:
  - Durable cross-machine settlement reservation & status updates in
    `techtree_app.payment_settlements` (backing volatile ETS replay caches).
  - Stripe Checkout Session creation & idempotent lost-201 recovery for both
    `:skills` and `:environments`.
  - Canonical `payment`, `entitlement`, and `urls` serialization shared across
    all 3 rails and both lanes.
  """

  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Techtree.Billing
  alias Regents.Techtree.Billing.{SelfServe, Stripe, StripeConfig, StripeReconcileWorker}
  alias Regents.Techtree.Factory
  alias Regents.Techtree.Factory.{Order, PaymentRails}

  @sys %SystemActor{}
  @checkout_ttl_seconds 1_800

  @doc """
  Reserves a durable settlement row in `techtree_app.payment_settlements` before
  calling an external rail (x402 facilitator, EVM RPC broadcast, or Stripe).
  Returns `{:ok, settlement}` or `:already_claimed`.
  """
  @spec reserve_settlement(Order.t(), map()) :: {:ok, map()} | :already_claimed | {:error, term()}
  def reserve_settlement(%Order{} = order, attrs) when is_map(attrs) do
    rail = Map.fetch!(attrs, :rail)
    external_id = Map.fetch!(attrs, :external_id)

    payload = %{
      order_id: order.id,
      offer: order.offer || SelfServe.offer_for_lane(order.lane),
      lane: Atom.to_string(order.lane),
      rail: rail,
      external_id: external_id,
      credential_digest: Map.get(attrs, :credential_digest),
      payer_ref: Map.get(attrs, :payer_ref) || order.payer_wallet,
      amount_cents: Map.get(attrs, :amount_cents) || order.accepted_max_cents || 100,
      currency: Map.get(attrs, :currency, default_currency(rail)),
      status: Map.get(attrs, :status, "reserved"),
      raw_receipt: Map.get(attrs, :raw_receipt, %{}),
      fetched_at: DateTime.utc_now(),
      settled_at: Map.get(attrs, :settled_at)
    }

    case Billing.reserve_settlement(payload, actor: @sys) do
      {:ok, settlement} ->
        {:ok, settlement}

      {:error, error} ->
        if unique_violation?(error) do
          :already_claimed
        else
          {:error, error}
        end
    end
  end

  @doc "Checks whether `credential_digest` is already actively reserved or settled in Postgres."
  @spec active_digest?(String.t(), String.t()) :: boolean()
  def active_digest?(rail, digest) when is_binary(rail) and is_binary(digest) and digest != "" do
    match?({:ok, %{}}, find_active_settlement_by_digest(rail, digest))
  end

  def active_digest?(_, _), do: false

  @doc "Finds an active (`reserved`, `pending_broadcast`, or `settled`) settlement row by `(rail, credential_digest)`."
  @spec find_active_settlement_by_digest(String.t(), String.t()) ::
          {:ok, map() | nil} | {:error, term()}
  def find_active_settlement_by_digest(rail, digest)
      when is_binary(rail) and is_binary(digest) and digest != "" do
    Billing.get_active_settlement_by_digest(rail, digest, actor: @sys)
  end

  def find_active_settlement_by_digest(_, _), do: {:ok, nil}

  @doc """
  Marks an order's settlement as `"settled"` in `techtree_app.payment_settlements`.

  If this exact `order.id` already has a `"reserved"`, `"pending_broadcast"`, or
  `"settled"` row matching `(rail, external_id)` or `(rail, credential_digest)`,
  transitions that existing row in place (preventing false self-collisions on
  `payment_settlements_credential_digest_uidx` after `pending_broadcast`).
  If the same `(rail, external_id)` or `(rail, credential_digest)` belongs to a
  different order, returns `:already_claimed`.
  """
  @spec settle_settlement(Order.t(), map()) :: {:ok, map()} | :already_claimed | {:error, term()}
  def settle_settlement(%Order{} = order, attrs) when is_map(attrs) do
    rail = Map.fetch!(attrs, :rail)
    external_id = Map.fetch!(attrs, :external_id)
    digest = Map.get(attrs, :credential_digest)

    case locate_settlement_for_settle(order.id, rail, external_id, digest) do
      :already_claimed ->
        :already_claimed

      {:ok, existing} ->
        update_existing_to_settled(existing, order, attrs, external_id)

      :none ->
        reserve_settlement(order, Map.put(attrs, :status, "settled"))
    end
  end

  @doc """
  Transitions an unsettled `"reserved"` or `"pending_broadcast"` settlement row
  belonging to `order` into `"cancelled"` or `"failed"`, cleanly releasing its
  `credential_digest` partial unique index slot.
  """
  @spec cancel_settlement(Order.t(), String.t()) :: {:ok, map() | :none} | {:error, term()}
  def cancel_settlement(%Order{} = order, target_status \\ "cancelled")
      when target_status in ["cancelled", "failed"] do
    case Billing.get_latest_settlement_for_order(order.id, actor: @sys) do
      {:ok, %{status: status} = existing} when status in ["reserved", "pending_broadcast"] ->
        Billing.mark_settlement_status(
          existing,
          %{status: target_status, fetched_at: DateTime.utc_now()},
          actor: @sys
        )

      {:ok, _other} ->
        {:ok, :none}

      {:error, reason} ->
        {:error, reason}
    end
  end

  @doc """
  Updates the latest `PaymentSettlement` row for `order` (e.g. to `"refunded"`
  or `"disputed"` after Stripe webhook/worker transitions).
  """
  @spec update_settlement_status_for_order(Order.t(), String.t(), map()) ::
          {:ok, map() | :none} | {:error, term()}
  def update_settlement_status_for_order(%Order{} = order, status, extra_receipt \\ %{})
      when is_binary(status) and is_map(extra_receipt) do
    case Billing.get_latest_settlement_for_order(order.id, actor: @sys) do
      {:ok, %{} = existing} ->
        merged_receipt = Map.merge(existing.raw_receipt || %{}, extra_receipt)

        Billing.mark_settlement_status(
          existing,
          %{status: status, raw_receipt: merged_receipt, fetched_at: DateTime.utc_now()},
          actor: @sys
        )

      {:ok, nil} ->
        {:ok, :none}

      {:error, reason} ->
        {:error, reason}
    end
  end

  @settleable_statuses ["reserved", "pending_broadcast", "settled"]

  defp locate_settlement_for_settle(order_id, rail, external_id, digest) do
    ext_match = match_settlement_owner(lookup_by_external_id(rail, external_id), order_id)
    dig_match = match_settlement_owner(lookup_by_digest(rail, digest), order_id)

    cond do
      ext_match == :already_claimed or dig_match == :already_claimed ->
        :already_claimed

      match?({:ok, _}, ext_match) ->
        ext_match

      match?({:ok, _}, dig_match) ->
        dig_match

      true ->
        lookup_active_for_order(order_id, rail)
    end
  end

  defp lookup_by_external_id(rail, external_id) do
    case Billing.get_settlement_by_rail_external_id(rail, external_id, actor: @sys) do
      {:ok, %{} = found} -> {:ok, found}
      _ -> :none
    end
  end

  defp lookup_by_digest(rail, digest) when is_binary(digest) and digest != "" do
    case Billing.get_active_settlement_by_digest(rail, digest, actor: @sys) do
      {:ok, %{} = found} -> {:ok, found}
      _ -> :none
    end
  end

  defp lookup_by_digest(_rail, _digest), do: :none

  defp lookup_active_for_order(order_id, rail) do
    case Billing.get_latest_settlement_for_order(order_id, actor: @sys) do
      {:ok, %{rail: ^rail, status: status} = found} when status in @settleable_statuses ->
        {:ok, found}

      _ ->
        :none
    end
  end

  defp match_settlement_owner(:none, _order_id), do: :none
  defp match_settlement_owner({:ok, %{order_id: id} = found}, id), do: {:ok, found}
  defp match_settlement_owner({:ok, _other}, _order_id), do: :already_claimed

  defp update_existing_to_settled(%{status: status}, _order, _attrs, _external_id)
       when status not in @settleable_statuses do
    {:error, {:terminal_settlement, status}}
  end

  defp update_existing_to_settled(existing, order, attrs, external_id) do
    merged_receipt = Map.merge(existing.raw_receipt || %{}, Map.get(attrs, :raw_receipt, %{}))

    update_attrs = %{
      external_id: external_id,
      payer_ref: Map.get(attrs, :payer_ref) || order.payer_wallet || existing.payer_ref,
      raw_receipt: merged_receipt,
      fetched_at: DateTime.utc_now(),
      settled_at: Map.get(attrs, :settled_at) || order.paid_at || DateTime.utc_now()
    }

    case Billing.mark_settlement_settled(existing, update_attrs, actor: @sys) do
      {:ok, settled} ->
        {:ok, settled}

      {:error, error} ->
        if unique_violation?(error), do: :already_claimed, else: {:error, error}
    end
  end

  @doc """
  Executes a synchronous MPP `method="stripe"` Shared Payment Token (`spt_...`)
  settlement for either `:skills` or `:environments`:

  1. Checks durable Postgres `PaymentSettlement` by `credential_digest` for
     cross-machine replay protection and idempotent lost-201 recovery.
  2. Checks lane promo slot availability before touching Stripe.
  3. Reserves an `:awaiting_payment` order and `"reserved"` settlement row.
  4. Confirms `POST /v1/payment_intents` with `payment_method_data[shared_payment_granted_token]`.
  5. Verifies `status == "succeeded"`, `livemode`, `currency == "usd"`, and exact cents,
     then transitions the order `:awaiting_payment -> :paid` and settles the ledger.
  """
  @spec execute_stripe_spt(SelfServe.lane(), StripeConfig.t(), map(), map(), map()) ::
          {:ok, :settled | :recovered, Order.t()}
          | {:error, :payment_replayed | :settlement_pending | :duplicate_request_id}
          | {:error, {:promo_sold_out, map()}}
          | {:error, {:payment_rejected, String.t()}}
          | {:error, {:provider_unavailable, String.t()}}
          | {:error, {:order_failed, String.t()}}
  def execute_stripe_spt(lane, %StripeConfig{} = cfg, cred, material, buyer_attrs)
      when lane in [:skills, :environments, :evals, :trace_autofa, :codebase_rl] and is_map(cred) do
    offer = SelfServe.offer_for_lane(lane)
    spt_hash = :crypto.hash(:sha256, cred.spt) |> Base.encode16(case: :lower)
    spt_digest = "stripe_spt:" <> spt_hash

    case lookup_existing_spt_settlement(spt_digest, offer, material, buyer_attrs) do
      {:recovered, existing} ->
        {:ok, :recovered, existing}

      {:retry_pending, existing, settlement} ->
        call_and_finalize_spt(existing, settlement, lane, cfg, cred, spt_hash, spt_digest)

      :proceed ->
        reserve_and_charge_spt(lane, cfg, cred, material, buyer_attrs, spt_hash, spt_digest)

      error ->
        error
    end
  end

  defp lookup_existing_spt_settlement(spt_digest, offer, material, buyer_attrs) do
    case find_active_settlement_by_digest("stripe_checkout", spt_digest) do
      {:ok, %{status: "settled", order_id: order_id}} ->
        recover_settled_spt_order(order_id, offer, material, buyer_attrs)

      {:ok, %{status: "pending_broadcast", order_id: order_id} = settlement} ->
        maybe_retry_pending_spt_order(order_id, settlement, offer, material, buyer_attrs)

      {:ok, %{status: "reserved"}} ->
        {:error, :settlement_pending}

      {:ok, nil} ->
        :proceed

      {:error, _reason} ->
        {:error, {:provider_unavailable, "Settlement ledger is temporarily unavailable."}}
    end
  end

  defp maybe_retry_pending_spt_order(order_id, settlement, offer, material, buyer_attrs) do
    req_id = buyer_attrs[:request_id]

    case Factory.get_x402_skills_order(order_id) do
      {:ok, %Order{paid_at: %DateTime{}} = existing} ->
        if spt_recovery_matches?(existing, req_id, offer, material),
          do: {:recovered, existing},
          else: {:error, :payment_replayed}

      {:ok, %Order{state: :awaiting_payment, paid_at: nil} = existing} ->
        if spt_recovery_matches?(existing, req_id, offer, material),
          do: {:retry_pending, existing, settlement},
          else: {:error, :settlement_pending}

      _ ->
        {:error, :settlement_pending}
    end
  end

  defp spt_recovery_matches?(existing, req_id, offer, material) do
    is_binary(req_id) and req_id != "" and
      existing.request_id == req_id and
      existing.offer == offer and
      existing.material_sha256 == material.sha256
  end

  defp recover_settled_spt_order(order_id, offer, material, buyer_attrs) do
    req_id = buyer_attrs[:request_id]

    case Factory.get_x402_skills_order(order_id) do
      {:ok, %Order{paid_at: %DateTime{}} = existing}
      when is_binary(req_id) and req_id != "" ->
        if existing.request_id == req_id and existing.offer == offer and
             existing.material_sha256 == material.sha256 do
          {:recovered, existing}
        else
          {:error, :payment_replayed}
        end

      _ ->
        {:error, :payment_replayed}
    end
  end

  defp reserve_and_charge_spt(lane, cfg, cred, material, buyer_attrs, spt_hash, spt_digest) do
    with {:ok, slot_status} <- check_lane_slots(lane),
         true <- slot_status.open || {:promo_sold_out, slot_status},
         {:ok, order, newly_created?} <- prepare_spt_order(lane, material, buyer_attrs) do
      charge_prepared_spt_order(order, newly_created?, lane, cfg, cred, spt_hash, spt_digest)
    else
      {:promo_sold_out, promo} ->
        {:error, {:promo_sold_out, promo}}

      {:recovered, existing} ->
        {:ok, :recovered, existing}

      {:error, code} when code in [:duplicate_request_id, :payment_replayed] ->
        {:error, code}

      {:error, reason} ->
        {:error, {:order_failed, Factory.format_error(reason, "Could not reserve order.")}}
    end
  end

  defp prepare_spt_order(lane, material, buyer_attrs) do
    reserve_attrs = build_stripe_reserve_attrs(lane, material, buyer_attrs)

    case Factory.prepare_stripe_order(reserve_attrs) do
      {:ok, %Order{} = order} ->
        {:ok, order, true}

      {:existing, %Order{paid_at: %DateTime{}} = existing} ->
        {:recovered, existing}

      {:existing, %Order{state: :awaiting_payment, stripe_checkout_session_id: nil} = existing} ->
        {:ok, existing, false}

      {:existing, _other} ->
        {:error, :duplicate_request_id}

      {:error, :request_conflict} ->
        {:error, :duplicate_request_id}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp build_stripe_reserve_attrs(lane, material, buyer_attrs) do
    mode_or_tier = resolve_stripe_mode_or_tier(material, buyer_attrs)
    price_cents = buyer_attrs[:price_cents] || SelfServe.price_cents_for_mode(lane, mode_or_tier)

    cogs_cap =
      buyer_attrs[:cogs_cap_cents] || SelfServe.cogs_cap_cents_for_mode(lane, mode_or_tier)

    expires_dt = DateTime.add(DateTime.utc_now(), @checkout_ttl_seconds, :second)

    buyer_attrs
    |> Map.drop([:price_cents, :cogs_cap_cents])
    |> Map.merge(%{
      lane: SelfServe.db_lane(lane),
      offer: SelfServe.offer_for_lane(lane),
      price_cents: price_cents,
      diagnostic_fee_cents: SelfServe.diagnostic_fee_cents(lane),
      cogs_cap_cents: cogs_cap,
      material_archive: material.bytes,
      material_sha256: material.sha256,
      material_size: material.size,
      stripe_expires_at: expires_dt,
      env_mode: buyer_attrs[:env_mode] || material[:env_mode],
      repo_url: material[:repo_url] || buyer_attrs[:repo_url],
      case_format: buyer_attrs[:case_format] || material[:case_format]
    })
  end

  defp resolve_stripe_mode_or_tier(material, buyer_attrs) do
    material[:model_tier] ||
      material[:autofa_mode] ||
      material[:gate_tier] ||
      buyer_attrs[:env_mode] ||
      material[:env_mode]
  end

  defp charge_prepared_spt_order(order, newly_created?, lane, cfg, cred, spt_hash, spt_digest) do
    payer_ref = order.customer_contact_email || "stripe_spt:" <> String.slice(spt_hash, 0, 12)

    reserve_res =
      reserve_settlement(order, %{
        rail: "stripe_checkout",
        external_id: "pending:stripe_spt:" <> spt_hash,
        credential_digest: spt_digest,
        payer_ref: payer_ref,
        amount_cents: order.accepted_max_cents,
        currency: "usd",
        status: "reserved",
        raw_receipt: %{"protocol" => "mpp_spt", "challenge_id" => cred.challenge_id}
      })

    case reserve_res do
      {:ok, settlement} ->
        call_and_finalize_spt(order, settlement, lane, cfg, cred, spt_hash, spt_digest)

      :already_claimed ->
        if newly_created?, do: _ = Factory.cancel_unsettled_x402_order(order)
        {:error, :payment_replayed}

      {:error, reason} ->
        if newly_created?, do: _ = Factory.cancel_unsettled_x402_order(order)
        {:error, {:order_failed, Factory.format_error(reason, "Could not reserve settlement.")}}
    end
  end

  defp call_and_finalize_spt(order, settlement, lane, cfg, cred, spt_hash, spt_digest) do
    pi_params = %{
      order_id: order.id,
      offer: order.offer,
      lane: lane,
      amount_cents: order.accepted_max_cents,
      material_sha256: order.material_sha256,
      description: SelfServe.description(lane, order.accepted_max_cents),
      spt: cred.spt,
      payment_method_types: cfg.payment_method_types,
      challenge_id: cred.challenge_id,
      external_id: cred[:external_id],
      api_version: cfg.spt_api_version,
      idempotency_key: "techtree-spt-#{order.id}-#{String.slice(spt_hash, 0, 24)}"
    }

    case Stripe.create_spt_payment_intent(pi_params) do
      {:ok, pi} ->
        handle_spt_payment_intent_response(order, pi, cfg, cred, spt_digest)

      {:error, {status, msg}} when is_integer(status) and status in 400..499 ->
        abort_spt_reservation(order)
        {:error, {:payment_rejected, "Stripe declined the Shared Payment Token (#{msg})."}}

      {:error, {_status, msg}} ->
        _ = mark_spt_settlement_pending_retry(settlement, msg)

        {:error,
         {:provider_unavailable,
          "Stripe could not confirm the Shared Payment Token right now (#{msg})."}}
    end
  end

  defp mark_spt_settlement_pending_retry(settlement, msg) do
    merged =
      Map.merge(settlement.raw_receipt || %{}, %{
        "last_error" => String.slice(to_string(msg), 0, 240)
      })

    Billing.mark_settlement_pending_broadcast(
      settlement,
      %{
        external_id: settlement.external_id,
        raw_receipt: merged,
        fetched_at: DateTime.utc_now()
      },
      actor: @sys
    )
  end

  defp handle_spt_payment_intent_response(
         order,
         %{"status" => "succeeded"} = pi,
         cfg,
         cred,
         digest
       ) do
    if spt_payment_intent_matches?(pi, order, cfg) do
      complete_spt_paid_order(order, pi, cred, digest)
    else
      :telemetry.execute(
        [:regents, :techtree, :billing, :check_failures],
        %{count: 1},
        %{check: "spt_integrity_mismatch"}
      )

      {:error,
       {:provider_unavailable,
        "Stripe returned a PaymentIntent whose mode, currency, or amount did not match order terms."}}
    end
  end

  defp handle_spt_payment_intent_response(order, pi, _cfg, _cred, _digest) do
    status = Map.get(pi, "status", "unknown")
    abort_spt_reservation(order)

    {:error, {:payment_rejected, "Stripe PaymentIntent did not succeed (status: #{status})."}}
  end

  defp complete_spt_paid_order(order, pi, cred, spt_digest) do
    pi_id = pi["id"]
    charge_id = extract_pi_charge_id(pi)
    now = DateTime.utc_now()

    complete_attrs = %{
      payment_reference: "stripe:pi:" <> pi_id,
      stripe_checkout_session_id: "spt:" <> pi_id,
      stripe_payment_intent_id: pi_id,
      stripe_charge_id: charge_id,
      stripe_synced_at: now
    }

    case Order.complete_stripe_order(order, complete_attrs, actor: @sys) do
      {:ok, paid} ->
        _ =
          settle_settlement(paid, %{
            rail: "stripe_checkout",
            external_id: "stripe:pi:" <> pi_id,
            credential_digest: spt_digest,
            payer_ref: paid.customer_contact_email || "stripe:pi:" <> pi_id,
            amount_cents: paid.accepted_max_cents,
            currency: "usd",
            settled_at: paid.paid_at || now,
            raw_receipt: %{
              "protocol" => "mpp_spt",
              "challenge_id" => cred.challenge_id,
              "payment_intent_id" => pi_id,
              "charge_id" => charge_id,
              "external_id" => cred[:external_id]
            }
          })

        Factory.broadcast_order_update(paid)
        {:ok, :settled, paid}

      {:error, reason} ->
        {:error,
         {:order_failed,
          Factory.format_error(
            reason,
            "Stripe PaymentIntent #{pi_id} succeeded but could not finalize the order."
          )}}
    end
  end

  defp abort_spt_reservation(order) do
    _ = Factory.cancel_unsettled_x402_order(order)
    _ = cancel_settlement(order, "cancelled")
    :ok
  end

  defp spt_payment_intent_matches?(pi, order, cfg) do
    pi_id = pi["id"]
    currency = pi["currency"]
    amount = pi["amount_received"] || pi["amount"]

    is_binary(pi_id) and String.starts_with?(pi_id, "pi_") and
      pi["livemode"] == cfg.livemode and
      is_binary(currency) and String.downcase(currency) == "usd" and
      amount == order.accepted_max_cents
  end

  defp extract_pi_charge_id(%{"latest_charge" => %{"id" => id}}) when is_binary(id), do: id
  defp extract_pi_charge_id(%{"latest_charge" => id}) when is_binary(id) and id != "", do: id
  defp extract_pi_charge_id(_), do: nil

  @doc """
  Creates an `:awaiting_payment` order and opens a Stripe Checkout Session
  (`mode: "payment"`) bound to that exact order & `material_sha256`.

  Supports idempotent lost-201 recovery: if the caller retries with the same
  `request_id` and matching `material_sha256` & `offer`, resumes the existing
  order and returns its active Checkout URL (or paid status) without creating
  a duplicate Stripe session.
  """
  @spec start_stripe_checkout(
          SelfServe.lane(),
          StripeConfig.t(),
          map(),
          map(),
          String.t(),
          String.t()
        ) ::
          {:ok, Order.t(), String.t() | nil, boolean()}
          | {:error, atom(), String.t(), String.t()}
  def start_stripe_checkout(
        lane,
        %StripeConfig{} = cfg,
        material,
        buyer_attrs,
        success_url,
        cancel_url
      )
      when lane in [:skills, :environments, :evals, :trace_autofa, :codebase_rl] do
    expires_dt = DateTime.add(DateTime.utc_now(), @checkout_ttl_seconds, :second)

    with {:ok, valid_success} <- validate_return(success_url, cfg),
         {:ok, valid_cancel} <- validate_return(cancel_url, cfg),
         {:ok, slot_status} <- check_lane_slots(lane),
         true <- slot_status.open || {:promo_sold_out, slot_status} do
      reserve_attrs =
        build_stripe_reserve_attrs(lane, material, buyer_attrs)
        |> Map.put(:stripe_expires_at, expires_dt)

      case Factory.prepare_stripe_order(reserve_attrs) do
        {:ok, %Order{} = order} ->
          open_and_bind_checkout(order, lane, cfg, valid_success, valid_cancel, expires_dt)

        {:existing, %Order{} = existing} ->
          resume_existing_stripe_order(
            existing,
            lane,
            cfg,
            valid_success,
            valid_cancel,
            expires_dt
          )

        {:error, :request_conflict} ->
          {:error, :request_conflict,
           "This request_id is already bound to a different order or archive.",
           "Use a fresh UUID request_id for a new upload, or retry with the exact same archive."}

        {:error, reason} ->
          {:error, :order_reservation_failed,
           Factory.format_error(reason, "Could not reserve order before Stripe Checkout."),
           "Retry in a moment."}
      end
    else
      {:promo_sold_out, promo} ->
        {:error, :promo_sold_out,
         "All #{promo.max_slots} self-serve #{lane} uplift slots are currently filled.",
         "No card was charged. Check discovery later or contact build@regents.sh."}

      {:error, :invalid_return_url, msg} ->
        {:error, :invalid_return_url, msg,
         "Use an https return URL on an allowlisted Techtree origin."}

      {:error, reason} ->
        {:error, :unavailable, Factory.format_error(reason, "Unable to check slot availability."),
         "Retry in a moment."}
    end
  end

  defp open_and_bind_checkout(order, lane, cfg, success_url, cancel_url, expires_dt) do
    price_id = checkout_price_id(lane, order, cfg)
    {product_name, product_description} = checkout_product_copy(lane, order)

    session_params = %{
      order_id: order.id,
      offer: order.offer,
      lane: lane,
      amount_cents: order.accepted_max_cents,
      material_sha256: order.material_sha256,
      product_name: product_name,
      product_description: product_description,
      success_url: append_order_id(success_url, order.id),
      cancel_url: append_order_id(cancel_url, order.id),
      expires_at: DateTime.to_unix(expires_dt),
      customer_email: order.customer_contact_email,
      price_id: price_id
    }

    with {:ok, %{"id" => session_id, "url" => checkout_url} = session} <-
           Stripe.create_checkout_session(session_params),
         true <- StripeConfig.session_mode_matches?(session_id, cfg.livemode),
         true <- StripeConfig.valid_checkout_url?(checkout_url, session_id),
         {:ok, bound} <-
           Order.attach_stripe_checkout_session(
             order,
             %{
               stripe_checkout_session_id: session_id,
               stripe_payment_link: checkout_url,
               payment_reference: "stripe:cs:" <> session_id,
               stripe_expires_at: parse_unix_or(session["expires_at"], expires_dt)
             },
             actor: @sys
           ) do
      _ =
        reserve_settlement(bound, %{
          rail: "stripe_checkout",
          external_id: "stripe:cs:" <> session_id,
          credential_digest: session_id,
          currency: "usd",
          status: "reserved",
          raw_receipt: %{"session_id" => session_id, "status" => session["status"]}
        })

      Factory.broadcast_order_update(bound)
      {:ok, bound, checkout_url, false}
    else
      {:error, {_status, msg}} ->
        _ = Factory.cancel_unsettled_x402_order(order)

        {:error, :billing_provider_failed, "Stripe could not open a checkout session (#{msg}).",
         "No card was charged. Retry in a moment."}

      false ->
        _ = Factory.cancel_unsettled_x402_order(order)

        {:error, :invalid_checkout_response,
         "Stripe returned a checkout URL or session mode that failed safety validation.",
         "No card was charged. Contact support if this persists."}

      {:error, reason} ->
        {:error, :checkout_bind_failed,
         Factory.format_error(reason, "Could not bind Stripe checkout session to order."),
         "Retry with the same request_id."}
    end
  end

  defp checkout_price_id(:environments, _order, cfg), do: cfg.environments_price_id
  defp checkout_price_id(:evals, _order, cfg), do: cfg.evals_price_id

  defp checkout_price_id(:skills, order, cfg) do
    if order.accepted_max_cents == SelfServe.price_cents(:skills), do: cfg.skills_price_id
  end

  defp checkout_price_id(:trace_autofa, order, cfg) do
    if order.accepted_max_cents == SelfServe.price_cents(:trace_autofa),
      do: cfg.trace_autofa_price_id
  end

  defp checkout_price_id(:codebase_rl, order, cfg) do
    if order.accepted_max_cents == SelfServe.price_cents(:codebase_rl),
      do: cfg.codebase_rl_price_id
  end

  defp checkout_product_copy(:skills, order) do
    env_mode = order.runbook && order.runbook.env_mode

    if Regents.Techtree.Factory.AdoptionGate.adoption_gate_env_mode?(env_mode) do
      {"Techtree Skill Adoption Gate",
       Regents.Techtree.Factory.SkillsX402Promo.adoption_gate_description(
         order.accepted_max_cents
       )}
    else
      {SelfServe.product_name(:skills), SelfServe.description(:skills, order.accepted_max_cents)}
    end
  end

  defp checkout_product_copy(lane, order) do
    {SelfServe.product_name(lane), SelfServe.description(lane, order.accepted_max_cents)}
  end

  defp resume_existing_stripe_order(%Order{paid_at: %DateTime{}} = existing, _, _, _, _, _) do
    {:ok, existing, nil, true}
  end

  defp resume_existing_stripe_order(
         %Order{
           state: :awaiting_payment,
           stripe_checkout_session_id: sid,
           stripe_payment_link: link
         } = existing,
         _lane,
         cfg,
         _success_url,
         _cancel_url,
         _expires_dt
       )
       when is_binary(sid) and is_binary(link) do
    cond do
      stripe_session_expired?(existing) ->
        _ = StripeReconcileWorker.enqueue(existing.id)

        {:error, :checkout_session_expired,
         "The existing checkout session for this request_id has expired.",
         "Submit a fresh request_id to start a new Stripe Checkout session."}

      StripeConfig.valid_checkout_url?(link, sid) and
          StripeConfig.session_mode_matches?(sid, cfg.livemode) ->
        {:ok, existing, link, true}

      true ->
        {:error, :checkout_session_expired,
         "The existing checkout session for this request_id is no longer active.",
         "Submit a fresh request_id to start a new Stripe Checkout session."}
    end
  end

  defp resume_existing_stripe_order(
         %Order{state: :awaiting_payment} = existing,
         lane,
         cfg,
         s,
         c,
         exp
       ) do
    open_and_bind_checkout(existing, lane, cfg, s, c, exp)
  end

  defp resume_existing_stripe_order(_existing, _lane, _cfg, _s, _c, _exp) do
    {:error, :order_closed, "This request_id belongs to a closed order.",
     "Use a new request_id to open a new order."}
  end

  defp stripe_session_expired?(%Order{stripe_expires_at: %DateTime{} = expires_at}) do
    DateTime.compare(expires_at, DateTime.utc_now()) != :gt
  end

  defp stripe_session_expired?(_order), do: false

  @doc "Unified `payment` map serialized across all 3 rails and both lanes."
  @spec serialize_payment(Order.t(), String.t() | nil) :: map()
  def serialize_payment(%Order{} = order, checkout_url \\ nil) do
    rail = resolve_rail_string(order)

    amount_cents =
      loaded_int(order.accepted_max_cents) || Order.quote_cents(loaded_int(order.quote_amount))

    refund_cents = loaded_int(order.refund_cents) || 0

    %{
      rail: rail,
      status: payment_status(order),
      amount_usd: format_cents_usd(amount_cents),
      currency: rail_currency_label(rail),
      reference: loaded_binary(order.payment_reference),
      tx_hash: loaded_binary(order.payment_transaction_hash),
      stripe_checkout_session_id: visible_checkout_session_id(order.stripe_checkout_session_id),
      stripe_payment_intent_id: loaded_binary(order.stripe_payment_intent_id),
      checkout_url:
        loaded_binary(checkout_url) || loaded_binary(Order.stripe_checkout_url(order)),
      expires_at: loaded_datetime(order.stripe_expires_at),
      paid_at: loaded_datetime(order.paid_at),
      refund_usd: format_cents_usd(refund_cents),
      refund_state: Atom.to_string(loaded_atom(order.refund_state) || :not_due),
      refunded_at: loaded_datetime(order.refunded_at),
      refund_reference:
        loaded_binary(order.refund_transaction_hash) ||
          loaded_binary(order.stripe_refund_reference),
      disputed_at: loaded_datetime(order.disputed_at)
    }
  end

  @doc "Unified `entitlement` map serialized across all 3 rails and both lanes."
  @spec serialize_entitlement(Order.t()) :: map()
  def serialize_entitlement(%Order{} = order) do
    human_id = loaded_int(order.human_account_id)

    %{
      subject_type: if(is_integer(human_id), do: "paired_account", else: "permissionless_token"),
      human_account_id: human_id,
      agent_wallet: loaded_binary(order.agent_wallet),
      payer_wallet: loaded_binary(order.payer_wallet),
      can_track: true,
      can_download_package: order.state == :delivered,
      auto_release_eligible:
        SelfServe.auto_release_enabled?(order.offer) and
          is_nil(loaded_datetime(order.disputed_at)),
      package_sha256:
        if(order.state == :delivered, do: loaded_binary(order.staged_sha256), else: nil),
      output_fileverse_url: loaded_binary(order.output_fileverse_url)
    }
  end

  defp loaded_binary(val) when is_binary(val), do: val
  defp loaded_binary(_), do: nil

  defp loaded_int(val) when is_integer(val), do: val
  defp loaded_int(_), do: nil

  defp loaded_datetime(%DateTime{} = val), do: val
  defp loaded_datetime(_), do: nil

  defp loaded_atom(val) when is_atom(val) and not is_nil(val), do: val
  defp loaded_atom(_), do: nil

  defp format_cents_usd(cents) when is_integer(cents) and cents >= 0 do
    whole = div(cents, 100)
    frac = cents |> rem(100) |> Integer.to_string() |> String.pad_leading(2, "0")
    "#{whole}.#{frac}"
  end

  defp format_cents_usd(_), do: nil

  @doc "Determines the canonical rail string for any order."
  @spec resolve_rail_string(Order.t()) :: String.t()
  def resolve_rail_string(%Order{
        payment_rail: "stripe_checkout",
        stripe_checkout_session_id: "spt:" <> _
      }),
      do: "stripe_mpp"

  def resolve_rail_string(%Order{payment_rail: rail}) when is_binary(rail) and rail != "",
    do: rail

  def resolve_rail_string(%Order{offer: "skills-pilot-card-v1"}), do: "stripe_checkout"

  def resolve_rail_string(%Order{payment_reference: ref}) when is_binary(ref) do
    case PaymentRails.parse_rail_from_reference(ref) do
      {:stripe, _} -> "stripe_checkout"
      {:tempo, _} -> "tempo_mpp"
      {:arc, %{rail: rail}} -> rail
      :base -> if String.starts_with?(ref, "base:x402:"), do: "base_x402", else: "manual_usdc"
    end
  end

  def resolve_rail_string(_), do: "manual_usdc"

  defp payment_status(%Order{disputed_at: %DateTime{}}), do: "disputed"
  defp payment_status(%Order{refunded_at: %DateTime{}}), do: "refunded"
  defp payment_status(%Order{refund_state: :refunded}), do: "refunded"
  defp payment_status(%Order{refund_state: :refund_due}), do: "refund_due"
  defp payment_status(%Order{refund_state: :refund_submitted}), do: "refund_due"
  defp payment_status(%Order{refund_state: :refund_failed}), do: "refund_failed"
  defp payment_status(%Order{paid_at: %DateTime{}}), do: "paid"
  defp payment_status(%Order{state: :expired}), do: "expired"
  defp payment_status(%Order{state: :cancelled}), do: "cancelled"
  defp payment_status(_), do: "awaiting_payment"

  defp rail_currency_label("stripe_checkout"), do: "USD"
  defp rail_currency_label("stripe_mpp"), do: "USD"
  defp rail_currency_label("tempo_mpp"), do: "USDC.e"
  defp rail_currency_label(_), do: "USDC"

  defp default_currency("stripe_checkout"), do: "usd"
  defp default_currency("stripe_mpp"), do: "usd"
  defp default_currency("tempo_mpp"), do: "usdc_e"
  defp default_currency(_), do: "usdc"

  defp visible_checkout_session_id("cs_" <> _ = sid), do: sid
  defp visible_checkout_session_id(_), do: nil

  defp check_lane_slots(:skills), do: Factory.x402_promo_slot_status()

  defp check_lane_slots(lane) when lane in [:environments, :evals, :trace_autofa, :codebase_rl],
    do: Factory.self_serve_slot_status(lane)

  defp validate_return(url, cfg) when is_binary(url) do
    probe =
      url
      |> String.replace("{ORDER_ID}", "00000000-0000-4000-8000-000000000000")
      |> String.replace("{CHECKOUT_SESSION_ID}", "cs_test_placeholder")

    case StripeConfig.validate_return_url(probe, cfg.return_origins) do
      {:ok, _valid} -> {:ok, String.trim(url)}
      {:error, msg} -> {:error, :invalid_return_url, msg}
    end
  end

  defp validate_return(_url, _cfg) do
    {:error, :invalid_return_url, "return_url must be a valid https URL under 2048 bytes"}
  end

  defp append_order_id(url, order_id) do
    if String.contains?(url, "{ORDER_ID}") do
      String.replace(url, "{ORDER_ID}", order_id)
    else
      url
    end
  end

  defp parse_unix_or(ts, _fallback) when is_integer(ts) and ts > 0 do
    DateTime.from_unix!(ts)
  end

  defp parse_unix_or(_, fallback), do: fallback

  defp unique_violation?(error) do
    msg = inspect(error)
    String.contains?(msg, "unique") or String.contains?(msg, "already been taken")
  end
end
