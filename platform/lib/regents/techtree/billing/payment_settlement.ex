defmodule Regents.Techtree.Billing.PaymentSettlement do
  @moduledoc """
  Canonical per-order 3-rail settlement & cross-machine replay ledger in
  `techtree_app.payment_settlements`.

  Every `x402`, `MPP`, and `Stripe` settlement reserves or records an exact
  order payment here before any irreversible external call (`Facilitator.settle`,
  `eth_sendRawTransaction`, or Stripe Checkout creation), backed by Postgres
  partial unique indexes so multi-machine deployments cannot replay credentials
  or double-settle a single order.
  """

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Techtree.Billing,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    primary_read_warning?: false

  alias Regents.Techtree.Factory.Order

  @rails ~w(base_x402 tempo_mpp arc_x402 arc_mpp arc_direct stripe_checkout manual_usdc)
  @statuses ~w(reserved pending_broadcast settled failed cancelled refunded disputed)
  @currencies ~w(usdc usdc_e usd)

  postgres do
    table "payment_settlements"
    schema("techtree_app")
    repo(Regents.Repo)

    migration_defaults(raw_receipt: "fragment(\"'{}'::jsonb\")")

    check_constraints do
      check_constraint(:amount_cents, "payment_settlements_amount_cents_positive",
        check: "amount_cents > 0",
        message: "must be positive"
      )

      check_constraint(:status, "payment_settlements_status_check",
        check:
          "status IN ('reserved', 'pending_broadcast', 'settled', 'failed', 'cancelled', 'refunded', 'disputed')",
        message: "must be a valid settlement status"
      )

      check_constraint(:rail, "payment_settlements_rail_check",
        check:
          "rail IN ('base_x402', 'tempo_mpp', 'arc_x402', 'arc_mpp', 'arc_direct', 'stripe_checkout', 'manual_usdc')",
        message: "must be a supported payment rail"
      )
    end

    custom_indexes do
      index([:rail, :external_id],
        unique: true,
        name: "payment_settlements_rail_external_id_uidx"
      )

      index([:rail, :credential_digest],
        unique: true,
        where:
          "credential_digest IS NOT NULL AND status IN ('reserved', 'pending_broadcast', 'settled')",
        name: "payment_settlements_credential_digest_uidx"
      )

      index([:order_id],
        unique: true,
        where: "status = 'settled'",
        name: "payment_settlements_order_settled_uidx"
      )
    end
  end

  actions do
    defaults [:read]

    create :reserve do
      accept [
        :order_id,
        :offer,
        :lane,
        :rail,
        :external_id,
        :credential_digest,
        :payer_ref,
        :amount_cents,
        :currency,
        :status,
        :raw_receipt,
        :fetched_at,
        :settled_at
      ]
    end

    update :mark_pending_broadcast do
      accept [:external_id, :raw_receipt, :fetched_at]
      change set_attribute(:status, "pending_broadcast")
    end

    update :mark_settled do
      accept [:external_id, :payer_ref, :raw_receipt, :fetched_at, :settled_at]
      require_atomic? false

      validate fn changeset, _context ->
        if changeset.data.status in ["reserved", "pending_broadcast", "settled"] do
          :ok
        else
          {:error,
           field: :status,
           message:
             "cannot transition terminal settlement status #{changeset.data.status} to settled"}
        end
      end

      change set_attribute(:status, "settled")
    end

    update :mark_status do
      accept [:status, :external_id, :raw_receipt, :fetched_at, :settled_at]
    end

    read :by_rail_external_id do
      get? true
      argument :rail, :string, allow_nil?: false
      argument :external_id, :string, allow_nil?: false
      filter expr(rail == ^arg(:rail) and external_id == ^arg(:external_id))
    end

    read :active_by_digest do
      get? true
      argument :rail, :string, allow_nil?: false
      argument :credential_digest, :string, allow_nil?: false

      filter expr(
               rail == ^arg(:rail) and credential_digest == ^arg(:credential_digest) and
                 status in ["reserved", "pending_broadcast", "settled"]
             )

      prepare build(sort: [inserted_at: :desc, id: :desc], limit: 1)
    end

    read :by_order_id do
      get? true
      argument :order_id, :uuid, allow_nil?: false
      filter expr(order_id == ^arg(:order_id))
      prepare build(sort: [inserted_at: :desc, id: :desc], limit: 1)
    end
  end

  policies do
    policy always() do
      authorize_if actor_attribute_equals(:role, :system)
    end
  end

  validations do
    validate one_of(:rail, @rails)
    validate one_of(:currency, @currencies)
    validate one_of(:status, @statuses)
  end

  attributes do
    uuid_primary_key :id

    attribute :offer, :string, allow_nil?: false, constraints: [max_length: 80]
    attribute :lane, :string, allow_nil?: false, constraints: [max_length: 40]

    attribute :rail, :string,
      allow_nil?: false,
      constraints: [max_length: 40]

    attribute :external_id, :string, allow_nil?: false, constraints: [max_length: 240]
    attribute :credential_digest, :string, constraints: [max_length: 128]
    attribute :payer_ref, :string, constraints: [max_length: 240]
    attribute :amount_cents, :integer, allow_nil?: false, constraints: [min: 1]

    attribute :currency, :string,
      allow_nil?: false,
      default: "usdc",
      constraints: [max_length: 16]

    attribute :status, :string,
      allow_nil?: false,
      default: "reserved",
      constraints: [max_length: 32]

    attribute :raw_receipt, :map, allow_nil?: false, default: %{}
    attribute :fetched_at, :utc_datetime_usec
    attribute :settled_at, :utc_datetime_usec

    create_timestamp :inserted_at, type: :utc_datetime_usec
    update_timestamp :updated_at, type: :utc_datetime_usec
  end

  relationships do
    belongs_to :order, Order do
      allow_nil? false
      attribute_writable? true
    end
  end

  code_interface do
    define :reserve_settlement,
      action: :reserve,
      functions: [:action, :action!]

    define :mark_settlement_pending_broadcast,
      action: :mark_pending_broadcast,
      functions: [:action, :action!]

    define :mark_settlement_settled,
      action: :mark_settled,
      functions: [:action, :action!]

    define :mark_settlement_status,
      action: :mark_status,
      functions: [:action, :action!]

    define :get_settlement_by_rail_external_id,
      action: :by_rail_external_id,
      args: [:rail, :external_id],
      get?: true,
      not_found_error?: false,
      functions: [:action, :action!]

    define :get_active_settlement_by_digest,
      action: :active_by_digest,
      args: [:rail, :credential_digest],
      get?: true,
      not_found_error?: false,
      functions: [:action, :action!]

    define :get_latest_settlement_for_order,
      action: :by_order_id,
      args: [:order_id],
      get?: true,
      not_found_error?: false,
      functions: [:action, :action!]
  end
end
