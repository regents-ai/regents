defmodule Regents.Techtree.Billing.QuarantinedWebhook do
  @moduledoc """
  Dead-letter storage for inbound Stripe webhooks that failed signature
  verification (`techtree_app.webhook_quarantine`), modeled 1:1 on `siwa-server`.

  Bounded against storage DoS by:
  - strict `octet_length(body) BETWEEN 1 AND 65536` check constraint
  - partial unique index `(source, body_sha256) WHERE status = 'pending'`
  - atomic 500 pending-row cap enforced in `WebhookQuarantine.quarantine/4`
  - 14-day retention pruning in `StripeSweepWorker`
  """

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Techtree.Billing,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    primary_read_warning?: false

  @statuses ~w(pending replayed discarded)

  postgres do
    table "webhook_quarantine"
    schema("techtree_app")
    repo(Regents.Repo)

    check_constraints do
      check_constraint(:body, "webhook_quarantine_body_size_check",
        check: "octet_length(body) BETWEEN 1 AND 65536",
        message: "must be between 1 and 65536 bytes"
      )

      check_constraint(:status, "webhook_quarantine_status_check",
        check: "status IN ('pending', 'replayed', 'discarded')",
        message: "must be pending, replayed, or discarded"
      )
    end

    custom_indexes do
      index([:received_at],
        where: "status = 'pending'",
        name: "webhook_quarantine_pending_received_at_idx"
      )

      index([:source, :body_sha256],
        unique: true,
        where: "status = 'pending'",
        name: "webhook_quarantine_pending_dedup_uidx"
      )
    end
  end

  actions do
    defaults [:read]

    read :pending do
      filter expr(status == "pending")
      prepare build(sort: [received_at: :asc, id: :asc])
    end
  end

  policies do
    policy always() do
      authorize_if actor_attribute_equals(:role, :system)
    end
  end

  validations do
    validate one_of(:status, @statuses)
  end

  attributes do
    uuid_primary_key :id

    attribute :source, :string,
      allow_nil?: false,
      default: "techtree_stripe",
      constraints: [max_length: 64]

    attribute :event_id, :string, constraints: [max_length: 255]
    attribute :event_type, :string, constraints: [max_length: 120]
    attribute :body, :string, allow_nil?: false, sensitive?: true
    attribute :body_sha256, :string, allow_nil?: false, constraints: [max_length: 64]

    attribute :signature_header, :string,
      allow_nil?: false,
      sensitive?: true,
      constraints: [max_length: 1024]

    attribute :received_at, :utc_datetime_usec, allow_nil?: false
    attribute :source_ip_hash, :string, constraints: [max_length: 64]
    attribute :error_reason, :string, allow_nil?: false, constraints: [max_length: 120]

    attribute :status, :string,
      allow_nil?: false,
      default: "pending",
      constraints: [max_length: 24]

    attribute :replayed_at, :utc_datetime_usec
    attribute :replay_error, :string, constraints: [max_length: 240]
    attribute :attempt_count, :integer, allow_nil?: false, default: 0, constraints: [min: 0]

    create_timestamp :inserted_at, type: :utc_datetime_usec
    update_timestamp :updated_at, type: :utc_datetime_usec
  end

  code_interface do
    define :list_pending_quarantined_webhooks,
      action: :pending,
      functions: [:action, :action!]

    define :get_quarantined_webhook,
      action: :read,
      get_by: [:id],
      get?: true,
      not_found_error?: false,
      functions: [:action, :action!]
  end
end
