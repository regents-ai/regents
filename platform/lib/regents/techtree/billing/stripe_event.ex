defmodule Regents.Techtree.Billing.StripeEvent do
  @moduledoc """
  Idempotency ledger for verified inbound Techtree Stripe webhook notices
  (`techtree_app.stripe_events`), matching `siwa-server`'s `stripe_events`
  pattern.

  Each actionable `evt_...` ID is inserted once in the same transaction that
  enqueues `Regents.Techtree.Billing.StripeNoticeWorker`, so Stripe retries are
  answered HTTP 200 without duplicating work. Rows older than 30 days are pruned
  by `Regents.Techtree.Billing.StripeSweepWorker`.
  """

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Techtree.Billing,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    primary_read_warning?: false

  postgres do
    table "stripe_events"
    schema("techtree_app")
    repo(Regents.Repo)
  end

  actions do
    defaults [:read]

    create :record do
      accept [:id, :type]
    end
  end

  policies do
    policy always() do
      authorize_if actor_attribute_equals(:role, :system)
    end
  end

  attributes do
    attribute :id, :string,
      primary_key?: true,
      allow_nil?: false,
      writable?: true,
      constraints: [min_length: 1, max_length: 255]

    attribute :type, :string,
      allow_nil?: false,
      constraints: [min_length: 1, max_length: 120]

    create_timestamp :inserted_at, type: :utc_datetime_usec
  end

  code_interface do
    define :record_stripe_event, action: :record, functions: [:action, :action!]

    define :get_stripe_event,
      action: :read,
      get_by: [:id],
      get?: true,
      not_found_error?: false,
      functions: [:action, :action!]
  end
end
