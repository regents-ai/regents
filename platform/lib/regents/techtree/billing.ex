defmodule Regents.Techtree.Billing do
  @moduledoc """
  Unified 3-rail payment domain (`x402`, `MPP`, and `Stripe`) for Techtree
  Skill Uplift and Environment Uplift orders (`techtree_app`).

  Owns:
  - `Regents.Techtree.Billing.PaymentSettlement` (`techtree_app.payment_settlements`)
  - `Regents.Techtree.Billing.StripeEvent` (`techtree_app.stripe_events`)
  - `Regents.Techtree.Billing.QuarantinedWebhook` (`techtree_app.webhook_quarantine`)

  Uses `Regents.AshDomain` runtime resource registration so adding billing
  resources introduces zero compile-connected module cycles.
  """

  use Ash.Domain, otp_app: :regents
  import Regents.AshDomain

  resources do
    register_resource(Regents.Techtree.Billing.PaymentSettlement)
    register_resource(Regents.Techtree.Billing.StripeEvent)
    register_resource(Regents.Techtree.Billing.QuarantinedWebhook)
  end

  delegate_interface(Regents.Techtree.Billing.PaymentSettlement, [
    {1..2, [:reserve_settlement, :get_latest_settlement_for_order]},
    {2..3,
     [
       :mark_settlement_pending_broadcast,
       :mark_settlement_settled,
       :mark_settlement_status,
       :get_settlement_by_rail_external_id,
       :get_active_settlement_by_digest
     ]}
  ])

  delegate_interface(Regents.Techtree.Billing.StripeEvent, [
    {1..2, [:record_stripe_event, :get_stripe_event]}
  ])

  delegate_interface(Regents.Techtree.Billing.QuarantinedWebhook, [
    {0..1, [:list_pending_quarantined_webhooks]},
    {1..2, [:get_quarantined_webhook]}
  ])
end
