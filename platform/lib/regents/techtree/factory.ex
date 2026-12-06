defmodule Regents.Techtree.Factory do
  @moduledoc """
  Techtree Uplift Factory order intake, state machine, and `OrderBridge`
  operator domain (`techtree_app.job_orders`).

  All callers (controllers, LiveViews, MCP tools) interact exclusively through
  these Ash domain code interfaces rather than calling `Ash.*` or `Repo.*`
  directly.
  """

  use Ash.Domain, otp_app: :regents, extensions: [AshPhoenix]

  alias Regents.Account.Actors.Admin
  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Techtree.Factory.{Order, PilotAttemptNotes, PilotInvoice, PilotTrace, SkillsPromo}
  alias Regents.Techtree.Projects.Package

  resources do
    resource Regents.Techtree.Factory.Order do
      define :save_legacy_payment, action: :record_legacy_payment
      define :adopt_pilot, action: :adopt_pilot
      define :create_pilot, action: :open_pilot
      define :create_skills_promo, action: :request_skills_promo

      define :get_skills_promo_request,
        action: :own_skills_promo_request,
        get_by: [:request_id],
        not_found_error?: false

      define :admin_pilot_by_key,
        action: :admin_pilots,
        get_by: [:human_account_id, :request_id],
        not_found_error?: false

      define :admin_pilot_by_enquiry,
        action: :admin_pilots,
        get_by: [:enquiry_id],
        not_found_error?: false

      define :list_admin_pilots, action: :admin_pilots
      define :get_admin_pilot, action: :admin_pilot_detail, get_by: [:id], not_found_error?: false
      define :log_pilot_call, action: :log_pilot_call
      define :record_pilot_invoice, action: :send_pilot_invoice
      define :save_skills_promo_quote, action: :quote_skills_promo
      define :record_skills_promo_payment, action: :record_skills_promo_payment
      define :record_skills_promo_refund, action: :record_skills_promo_refund
      define :approve_pilot_payment, action: :approve_pilot_payment
      define :approve_material_digest, action: :approve_pilot_materials
      define :record_start, action: :start_pilot
      define :record_prestart_cancellation, action: :end_prepaid_pilot
      define :save_pilot_materials, action: :save_pilot_materials
      define :store_pilot_stage, action: :stage_pilot
      define :release_pilot, action: :release_pilot

      define :read_pilot_materials,
        action: :admin_materials,
        get_by: [:id],
        not_found_error?: false

      define :read_pilot_stage, action: :admin_review_file, get_by: [:id], not_found_error?: false
      define :read_founder_trace, action: :admin_trace, get_by: [:id], not_found_error?: false
      define :read_released_trace, action: :released_trace, get_by: [:id], not_found_error?: false
      define :request_order, action: :request
      define :list_pilot_refunds, action: :refunds_due
      define :list_my_orders, action: :mine
      define :get_my_order, action: :own, get_by: [:id], not_found_error?: false

      define :get_order_for_project,
        action: :delivery_order_for_project,
        args: [:project_id],
        not_found_error?: false

      define :cancel_order, action: :cancel
      define :plan_adoption, action: :plan_adoption
      define :report_adoption, action: :report_adoption
      define :record_handling, action: :record_handling

      define :list_bridge_orders, action: :bridge_list
      define :get_bridge_order, action: :bridge_get, get_by: [:id], not_found_error?: false
      define :lock_order, action: :bridge_lock, get_by: [:id], not_found_error?: false

      define :get_bridge_materials,
        action: :bridge_materials,
        get_by: [:id],
        not_found_error?: false

      define :check_order, action: :check
      define :quote_order, action: :set_quote

      define :authorization_order,
        action: :bridge_authorization,
        get_by: [:id],
        not_found_error?: false

      define :store_charge_authorization, action: :authorize_payment
      define :record_cancelled_payment, action: :record_cancelled_payment
      define :record_pilot_refund, action: :record_pilot_refund
      define :record_pilot_receipt, action: :record_pilot_receipt
      define :mark_order_paid, action: :mark_paid
      define :expire_order, action: :expire
      define :refuse_order, action: :refuse
      define :claim_order, action: :claim
      define :deliver_order, action: :deliver
      define :fail_order, action: :fail
    end
  end

  @doc "The card promotion's terms, as each of its orders records them."
  @spec skills_promo_terms() :: String.t()
  defdelegate skills_promo_terms, to: SkillsPromo, as: :terms

  def open_skills_promo(input, actor: %{human_account_id: owner_id} = actor)
      when is_integer(owner_id) do
    case Regents.Limits.spend(:techtree_enquiries, {:skills_promo, owner_id}) do
      :ok ->
        case create_skills_promo(input, actor: actor) do
          {:error, _} = error -> replay_skills_promo_request(input, actor, error)
          result -> result
        end

      :limited ->
        replay_skills_promo_request(input, actor, {:error, "Too many uploads. Try again later."})
    end
  end

  def open_skills_promo(_, _), do: {:error, "Sign in to submit your Skill."}

  defp replay_skills_promo_request(input, actor, error) do
    with id when is_binary(id) <- field(input, :request_id),
         bytes when is_binary(bytes) and byte_size(bytes) <= 5_242_880 <-
           field(input, :material_archive),
         {:ok, %Order{} = order} <- get_skills_promo_request(id, actor: actor),
         true <- order.material_sha256 == Package.sha256(bytes) do
      {:ok, order}
    else
      _ -> error
    end
  end

  def quote_skills_promo(order, attrs, opts) do
    with_locked_skills_promo(order, opts, fn current, actor ->
      if not is_nil(current.invoice_sent_at) and
           current.accepted_max_cents == field(attrs, :amount_cents) and
           SkillsPromo.checkout_url(current.stripe_payment_link, current.id) ==
             SkillsPromo.checkout_url(field(attrs, :stripe_payment_link), current.id) do
        {:ok, current}
      else
        save_skills_promo_quote(current, attrs, actor: actor)
      end
    end)
  end

  def confirm_skills_promo_payment(order, attrs, opts) do
    result = with_locked_skills_promo(order, opts, &confirm_payment(&1, attrs, &2))
    notify_verified(:charge, result)
  end

  defp confirm_payment(current, attrs, actor) do
    receipt = field(attrs, :receipt_reference)

    if not is_nil(current.paid_at) and current.legacy_receipt_ref == receipt and
         SkillsPromo.receipt_matches?(
           receipt,
           field(attrs, :client_reference_id),
           field(attrs, :amount_cents),
           field(attrs, :currency),
           current
         ) do
      {:ok, {:existing, current}}
    else
      with {:ok, updated} <- record_skills_promo_payment(current, attrs, actor: actor) do
        {:ok, {:recorded, updated}}
      end
    end
  end

  def confirm_skills_promo_refund(order, attrs, opts) do
    with_locked_skills_promo(order, opts, fn current, actor ->
      reference = field(attrs, :refund_reference)

      if not is_nil(current.refunded_at) and current.stripe_refund_reference == reference and
           SkillsPromo.refund_matches?(reference, field(attrs, :amount_cents), current) do
        {:ok, current}
      else
        record_skills_promo_refund(current, attrs, actor: actor)
      end
    end)
  end

  defp with_locked_skills_promo(%Order{id: id}, [actor: %Admin{} = actor], action) do
    if Regents.pilot_founder?(actor) do
      Order
      |> Ash.transact(fn -> locked_skills_promo(id, actor, action) end)
      |> unwrap_transact_result()
    else
      {:error, "Founder access required."}
    end
  end

  defp with_locked_skills_promo(_, _, _), do: {:error, "Founder access required."}

  defp unwrap_transact_result({:ok, {:ok, value}}), do: {:ok, value}
  defp unwrap_transact_result(other), do: other

  defp locked_skills_promo(id, actor, action) do
    with %Order{} <- Order.lock_for_update!(__MODULE__, id),
         {:ok, %Order{} = current} <- get_admin_pilot(id, actor: actor),
         true <- Order.skills_promo?(current) do
      action.(current, actor)
    else
      _ -> {:error, "Skills promo order unavailable."}
    end
  end

  defp field(attrs, name), do: Map.get(attrs, name, Map.get(attrs, Atom.to_string(name)))

  def open_pilot(input, opts) do
    case create_pilot(input, opts) do
      {:error, _} = error -> retry_open(input, opts, error)
      result -> result
    end
  end

  defp retry_open(input, opts, error) do
    params = Map.new(input, fn {key, value} -> {to_string(key), value} end)

    with {:ok, owner} <-
           Order.OpenPilot.owner(params["human_account_id"], params["payer_wallet"], opts[:actor]),
         {:ok, %Order{human_account_id: id} = existing} when id == owner.id <-
           prior_intake(params, owner.id, opts),
         true <- matching_intake?(existing, params) do
      {:ok, existing}
    else
      _ -> error
    end
  end

  defp prior_intake(%{"enquiry_id" => enquiry}, _, opts) when is_binary(enquiry),
    do: admin_pilot_by_enquiry(enquiry, opts)

  defp prior_intake(%{"request_id" => key}, id, opts) when is_binary(key),
    do: admin_pilot_by_key(id, key, opts)

  defp prior_intake(_, _, _), do: :error

  defp matching_intake?(order, params) do
    fields = [
      :title,
      :success,
      :enquiry_id,
      :customer_company,
      :customer_contact_name,
      :customer_contact_email
    ]

    matching_offer?(order, params) and
      Enum.all?(fields, &(Map.get(order, &1) == params[to_string(&1)])) and
      (is_nil(params["payer_wallet"]) or
         Regents.Chain.Address.equal?(order.payer_wallet, params["payer_wallet"]))
  end

  defp matching_offer?(order, params) do
    fee = params["diagnostic_fee_cents"] || if(order.lane == :skills, do: 2000)

    to_string(order.lane) == to_string(params["lane"] || "skills") and
      to_string(order.model_tier) == to_string(params["model_tier"]) and
      to_string(order.diagnostic_fee_cents) == to_string(fee)
  end

  def record_legacy_payment(order, attrs, opts) do
    case save_legacy_payment(order, attrs, opts) do
      {:error, _} = error -> replay_legacy_receipt(order.id, attrs, opts, error)
      result -> result
    end
  end

  defp replay_legacy_receipt(id, attrs, opts, error) do
    attrs = Map.new(attrs, fn {key, value} -> {to_string(key), value} end)

    with {:ok, %Order{offer: nil, paid_at: %DateTime{}} = paid} <- get_admin_pilot(id, opts),
         true <-
           paid.payment_reference == attrs["quote_payment_ref"],
         true <-
           paid.legacy_receipt_ref == attrs["receipt_reference"],
         true <- matching_receipt_time?(attrs["receipt_paid_at"], paid.paid_at) do
      {:ok, paid}
    else
      _ -> error
    end
  end

  defp matching_receipt_time?(nil, _), do: true
  defp matching_receipt_time?(%DateTime{} = time, paid), do: DateTime.compare(time, paid) == :eq

  defp matching_receipt_time?(time, paid) when is_binary(time) do
    case DateTime.from_iso8601(time) do
      {:ok, parsed, _} -> matching_receipt_time?(parsed, paid)
      _ -> false
    end
  end

  defp matching_receipt_time?(_, _), do: false

  def send_pilot_invoice(order, opts) do
    case record_pilot_invoice(order, opts) do
      {:error, _} = error ->
        case get_admin_pilot(order.id, opts) do
          {:ok, %Order{invoice_sent_at: %DateTime{}} = issued} -> {:ok, issued}
          _ -> error
        end

      result ->
        result
    end
  end

  def start_pilot(order, input, opts) do
    case record_start(order, input, opts) do
      {:error, _} = error ->
        with {:ok, %Order{started_at: %DateTime{}} = started} <- get_admin_pilot(order.id, opts),
             cap = Map.get(input, :cogs_cap_cents, input["cogs_cap_cents"]),
             true <- to_string(started.cogs_cap_cents) == to_string(cap) do
          {:ok, started}
        else
          _ -> error
        end

      result ->
        result
    end
  end

  def end_prepaid_pilot(order, opts) do
    case record_prestart_cancellation(order, opts) do
      {:error, _} = error ->
        case get_admin_pilot(order.id, opts) do
          {:ok,
           %Order{
             state: :cancelled,
             started_at: nil,
             amount_due_cents: 0,
             refund_cents: refund,
             accepted_max_cents: refund
           } = closed}
          when is_integer(refund) ->
            {:ok, closed}

          _ ->
            error
        end

      result ->
        result
    end
  end

  def approve_pilot_materials(order, opts) do
    with {:ok, bytes} <- pilot_review_materials(order.id, opts),
         {:ok, material} <- Package.check_intake_archive(bytes, intake_mode(order)),
         true <- material.sha256 == order.material_sha256 do
      approve_material_digest(order, %{reviewed_sha256: material.sha256}, opts)
    else
      false -> {:error, "Materials changed. Review the current upload."}
      error -> error
    end
  end

  def submit_pilot_materials(id, encoded, actor: actor) do
    with {:ok, %Order{} = order} <- read_invoice(id, actor),
         true <- Order.pilot?(order) or not is_nil(order.quote_amount),
         true <- is_binary(encoded) and byte_size(encoded) <= 6_990_512,
         {:ok, bytes} <- Base.decode64(encoded),
         {:ok, material} <- Package.check_intake_archive(bytes, intake_mode(order)),
         {:ok, _} <- Ash.transact(Order, fn -> replace_materials(order.id, bytes, material) end) do
      read_invoice(id, actor)
    else
      {:error, error} -> {:error, error}
      _ -> {:error, "The order or material archive is unavailable."}
    end
  end

  defp intake_mode(%{offer: nil}), do: :intake
  defp intake_mode(%{lane: :skills}), do: :skills_pilot
  defp intake_mode(%{lane: lane}), do: lane

  defp replace_materials(id, bytes, material) do
    case Order.lock_for_update!(__MODULE__, id) do
      %{state: state, started_at: nil} = order
      when state in [:awaiting_payment, :paid, :quoted] ->
        if order.material_sha256 == material.sha256,
          do: {:ok, order},
          else:
            save_pilot_materials(
              order,
              %{
                material_archive: bytes,
                material_sha256: material.sha256,
                material_size: material.size
              },
              actor: %SystemActor{}
            )

      _ ->
        {:error, "This pilot no longer accepts materials."}
    end
  end

  def pilot_review_materials(id, opts),
    do: file_bytes(read_pilot_materials(id, opts), :material_archive)

  def pilot_review_package(id, opts), do: file_bytes(read_pilot_stage(id, opts), :staged_archive)
  def pilot_review_trace(id, opts), do: file_bytes(read_founder_trace(id, opts), :staged_trace)

  def get_released_trace(id, opts) do
    with {:ok, bytes} <- file_bytes(read_released_trace(id, opts), :staged_trace) do
      PilotTrace.customer_bytes(bytes)
    end
  end

  def pilot_review_notes(%Order{trace_sha256: sha} = order, opts) when is_binary(sha) do
    case pilot_review_trace(order.id, opts) do
      {:ok, bytes} -> PilotAttemptNotes.for_review(bytes, order)
      _ -> []
    end
  end

  def pilot_review_notes(_, _), do: []

  defp file_bytes({:ok, %Order{} = row}, field) do
    case Map.get(row, field) do
      bytes when is_binary(bytes) -> {:ok, bytes}
      _ -> {:error, "File unavailable."}
    end
  end

  defp file_bytes(_, _), do: {:error, "File unavailable."}

  def stage_pilot(order, %{job_id: job, sha256: sha, bytes: bytes} = payload,
        actor: %SystemActor{} = actor
      ) do
    with {:ok, verified} <-
           Package.read(bytes,
             expected_sha256: sha,
             expected_line: order.lane,
             skills_pilot?: Order.skills_pilot?(order),
             expected_order_id: if(Order.managed_pilot?(order), do: order.id),
             managed_lane?: Order.managed_pilot?(order) and order.lane != :skills
           ),
         true <- verified.manifest["job_id"] == job,
         {:ok, accounting} <- PilotTrace.failure(payload[:run_status], order),
         :ok <- PilotTrace.availability(payload[:trace], payload[:trace_unavailable]),
         {:ok, trace, trace_sha} <- PilotTrace.validate(payload[:trace], order, job) do
      store_pilot_stage(
        order,
        %{
          external_job_id: job,
          staged_archive: bytes,
          staged_sha256: sha,
          staged_report: verified.report,
          staged_verdict: verified.manifest["verdict"],
          staged_trace: trace,
          trace_unavailable: payload[:trace_unavailable],
          trace_sha256: trace_sha,
          failure_accounting: accounting
        },
        actor: actor
      )
    else
      false -> {:error, "The report belongs to a different factory job."}
      error -> error
    end
  end

  def handoff_pilot(order, attrs, actor: %Admin{} = admin) do
    case get_admin_pilot(order.id, actor: admin) do
      {:ok, %Order{} = current} -> release_staged(current, attrs, admin)
      _ -> {:error, "Order unavailable."}
    end
  end

  def handoff_pilot(_, _, _), do: {:error, "Founder access required."}

  defp release_staged(%{state: :delivered} = order, attrs, _) do
    if Map.get(attrs, :handoff_explanation, attrs["handoff_explanation"]) ==
         order.handoff_explanation and
         (Map.get(attrs, :include_trace, attrs["include_trace"]) || false) in [
           order.include_trace,
           to_string(order.include_trace)
         ] do
      {:ok, order}
    else
      {:error, "This handoff has already been delivered."}
    end
  end

  defp release_staged(%{state: :review} = order, attrs, admin) do
    with {:ok, bytes} <- pilot_review_package(order.id, actor: admin) do
      input = %{
        handoff_explanation: Map.get(attrs, :handoff_explanation, attrs["handoff_explanation"]),
        include_trace: Map.get(attrs, :include_trace, attrs["include_trace"]) || false,
        actual_cost_cents: field(attrs, :actual_cost_cents),
        package_bytes: bytes,
        expected_sha256: order.staged_sha256,
        external_job_id: order.external_job_id
      }

      case release_pilot(order, input, actor: admin) do
        {:error, _} = original ->
          retry_handoff(order.id, attrs, admin, original)

        result ->
          result
      end
    end
  end

  defp release_staged(_, _, _), do: {:error, "Only a staged report can be released."}

  defp retry_handoff(id, attrs, admin, original) do
    case get_admin_pilot(id, actor: admin) do
      {:ok, %{state: :delivered} = delivered} -> release_staged(delivered, attrs, admin)
      _ -> original
    end
  end

  def authorize_pilot_payment(id, signature, expires, actor: actor) do
    with {:ok, %Order{state: :awaiting_payment, paid_at: nil} = order} <-
           get_my_order(id, actor: actor),
         {:ok, sealed} <- PilotInvoice.sealed_charge(order, signature, expires),
         {:ok, _} <- Ash.transact(Order, fn -> save_and_watch_payment(order, sealed) end) do
      get_my_order(id, actor: actor)
    else
      {:error, message} when is_binary(message) -> {:error, message}
      _ -> {:error, "This order cannot accept a payment authorization."}
    end
  end

  defp save_and_watch_payment(order, sealed) do
    with {:ok, _} <-
           store_charge_authorization(order, %{payment_authorization: sealed},
             actor: %SystemActor{}
           ) do
      Regents.Techtree.Factory.PilotPaymentWatch.enqueue(order.id)
    end
  end

  def pilot_charge_authorization(id, actor: operator) do
    with {:ok, %Order{} = order} <- authorization_order(id, actor: operator),
         %{} = invoice <- PilotInvoice.details(order) do
      authorization = PilotInvoice.open_charge(order)

      invoice =
        if authorization, do: %{invoice | typed_data: authorization.typed_data}, else: invoice

      {:ok, %{invoice: invoice, authorization: authorization}}
    else
      _ -> {:error, "Order unavailable."}
    end
  end

  def pilot_failure_payload(params, order, job) do
    with {:ok, status} <- PilotTrace.failure(params["run_status"], order),
         :ok <- PilotTrace.availability(params["trace"], params["trace_unavailable"]),
         {:ok, trace, sha} <- PilotTrace.validate(params["trace"], order, job) do
      {:ok,
       %{
         external_job_id: job,
         failure_accounting: status,
         staged_trace: trace,
         trace_sha256: sha,
         trace_unavailable: params["trace_unavailable"]
       }}
    end
  end

  def pilot_run_status(status, order), do: PilotTrace.failure(status, order)

  def pilot_refund(order), do: PilotInvoice.refund(order)

  def confirm_pilot_payment(id, hash, actor: actor), do: confirm(id, hash, actor, :charge)

  def confirm_pilot_refund(id, hash, actor: %SystemActor{} = actor),
    do: confirm(id, hash, actor, :refund)

  def confirm_pilot_refund(id, hash, actor: %Admin{} = actor),
    do: confirm(id, hash, actor, :refund)

  def confirm_pilot_refund(_, _, _), do: {:error, "Operator access required."}

  defp confirm(id, hash, actor, direction) do
    with {:ok, normalized} <- RegentChain.Abi.hash(hash),
         {:ok, %Order{} = order} <- read_invoice(id, actor) do
      if recorded_hash(order, direction) == normalized,
        do: {:ok, order},
        else: verify_and_record(order, actor, direction, normalized)
    else
      _ -> {:error, "Order or transaction unavailable."}
    end
  end

  defp verify_and_record(order, actor, direction, hash) do
    with :ok <- admit_verification(actor),
         {:ok, receipt} <- PilotInvoice.verify(terms(order, direction), hash),
         {:ok, result} <-
           Ash.transact(Order, fn -> record_locked(order.id, direction, receipt) end) do
      notify_verified(direction, result)
    end
  end

  defp notify_verified(:charge, {:ok, {:recorded, order}}) do
    Phoenix.PubSub.broadcast(
      Regents.PubSub,
      "techtree:pilot_payments",
      {:pilot_payment_verified, order.id}
    )

    {:ok, order}
  end

  defp notify_verified(_, {:ok, {_status, order}}), do: {:ok, order}
  defp notify_verified(_, result), do: result

  defp record_locked(id, direction, receipt) do
    order = Order.lock_for_update!(__MODULE__, id)

    if recorded_hash(order, direction) == receipt.hash do
      {:ok, {:existing, order}}
    else
      with {:ok, updated} <- record(order, direction, receipt), do: {:ok, {:recorded, updated}}
    end
  end

  defp read_invoice(id, %SystemActor{} = actor), do: get_bridge_order(id, actor: actor)
  defp read_invoice(id, %Admin{} = actor), do: get_admin_pilot(id, actor: actor)
  defp read_invoice(id, actor), do: get_my_order(id, actor: actor)

  defp admit_verification(%SystemActor{}), do: :ok

  defp admit_verification(%Admin{}), do: :ok

  defp admit_verification(actor) do
    case Regents.Limits.spend(:techtree_project_reads, "skills-payment:#{actor.human_account_id}") do
      :ok -> :ok
      _ -> {:error, "Too many verification requests. Try again in a moment."}
    end
  end

  defp terms(order, :charge), do: PilotInvoice.details(order)
  defp terms(order, :refund), do: PilotInvoice.refund(order)
  defp recorded_hash(order, :charge), do: order.payment_transaction_hash
  defp recorded_hash(order, :refund), do: order.refund_transaction_hash

  defp record(order, :charge, receipt) do
    attrs = %{payment_transaction_hash: receipt.hash, payment_log_index: receipt.log_index}

    case order.state do
      :awaiting_payment -> record_pilot_receipt(order, attrs, actor: %SystemActor{})
      :cancelled -> record_cancelled_payment(order, attrs, actor: %SystemActor{})
      _ -> {:error, "This order cannot accept another payment."}
    end
  end

  defp record(order, :refund, receipt) do
    record_pilot_refund(
      order,
      %{refund_transaction_hash: receipt.hash, refund_log_index: receipt.log_index},
      actor: %SystemActor{}
    )
  end

  @doc """
  Flattens an Ash error into a clean, user-safe message string with zero
  stacktraces or Ash Bread Crumbs.
  """
  @spec format_error(term(), String.t()) :: String.t()
  def format_error(error, fallback),
    do: Regents.Techtree.Factory.Order.format_error(error, fallback)
end
