-- Founder-only DDL for regent_payments.payment_receipts (table owner: regent-founder).
-- Apply once on regents-platform-prod (Fly MPG cluster kzpwm0j91dgr4nv3) as regent-founder.
-- Idempotent: safe to re-run; normalizes any existing mixed-case hashes, enforces NOT NULL,
-- and adds a lowercase 32-byte hex format CHECK constraint.

BEGIN;

UPDATE regent_payments.payment_receipts
SET transaction_hash = lower(trim(transaction_hash))
WHERE transaction_hash IS NOT NULL
  AND transaction_hash <> lower(trim(transaction_hash));

ALTER TABLE regent_payments.payment_receipts
  ALTER COLUMN transaction_hash SET NOT NULL;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_constraint c
    JOIN pg_class t ON c.conrelid = t.oid
    JOIN pg_namespace n ON t.relnamespace = n.oid
    WHERE n.nspname = 'regent_payments'
      AND t.relname = 'payment_receipts'
      AND c.conname = 'transaction_hash_format'
  ) THEN
    ALTER TABLE regent_payments.payment_receipts
      ADD CONSTRAINT transaction_hash_format
      CHECK (transaction_hash ~ '^0x[0-9a-f]{64}$');
  END IF;
END
$$;

COMMIT;
