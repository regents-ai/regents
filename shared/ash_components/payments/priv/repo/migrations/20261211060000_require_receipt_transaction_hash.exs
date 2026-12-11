defmodule RegentPayments.Migrations.RequireReceiptTransactionHash do
  @moduledoc """
  Every settled payment receipt must carry a verified lowercase 0x-prefixed
  32-byte transaction hash. Enforces NOT NULL and hex format at the database
  layer so a blank or malformed facilitator response can never be persisted.
  """

  use Ecto.Migration

  def up do
    execute("""
    UPDATE regent_payments.payment_receipts
    SET transaction_hash = lower(trim(transaction_hash))
    WHERE transaction_hash IS NOT NULL
      AND transaction_hash <> lower(trim(transaction_hash))
    """)

    alter table(:payment_receipts, prefix: "regent_payments") do
      modify(:transaction_hash, :text, null: false)
    end

    create constraint(:payment_receipts, :transaction_hash_format,
             prefix: "regent_payments",
             check: "transaction_hash ~ '^0x[0-9a-f]{64}$'"
           )
  end

  def down do
    drop(constraint(:payment_receipts, :transaction_hash_format, prefix: "regent_payments"))

    alter table(:payment_receipts, prefix: "regent_payments") do
      modify(:transaction_hash, :text, null: true)
    end
  end
end
