defmodule Regents.PaymentStreamReconciliationTest do
  @moduledoc """
  Regression test for R04: persisted payments in the 60-event live buffer that
  fall outside the 40-event UI display page must never be added a second time
  onto full database aggregates.
  """
  use ExUnit.Case, async: false

  alias Regents.PaymentStream
  alias Regents.Repo
  alias Regents.Test.GoldenPathDB

  setup_all do
    GoldenPathDB.ensure_started!()
    :ok
  end

  setup do
    PaymentStream.clear_cache()
    :ok = PaymentStream.attach_telemetry()
    on_exit(fn -> PaymentStream.clear_cache() end)
    :ok
  end

  test "R04: 60 persisted events in live buffer are reconciled against DB totals without double counting" do
    GoldenPathDB.in_rollback(fn ->
      # Clear any pre-existing rows inside this rollback transaction so totals are exact.
      Repo.query!("DELETE FROM regent_payments.payment_receipts")
      Repo.query!("DELETE FROM patchbay_app.payment_receipts")
      Repo.query!("DELETE FROM techtree_app.job_orders")

      base_time = DateTime.truncate(DateTime.utc_now(), :second)
      amount_atomic = 100_000
      intent_id = Ecto.UUID.generate()
      actor_profile_id = Ecto.UUID.generate()
      target_id = Ecto.UUID.generate()
      expires_at = DateTime.add(base_time, 3600, :second)

      Repo.query!(
        """
        INSERT INTO patchbay_app.payment_intents
          (id, payment_identifier, kind, actor_profile_id, target_type, target_id,
           amount_atomic, asset, network, payload, payload_digest, recipient_snapshot,
           effect_summary, status, expires_at, inserted_at, updated_at)
        VALUES ($1, $2, 'agent_tip', $3, 'post', $4, $5, 'USDC', 'eip155:8453',
                '{}'::jsonb, 'sha256:test', ARRAY[]::jsonb[], 'Agent tip', 'settled', $6, $7, $7)
        """,
        [
          Ecto.UUID.dump!(intent_id),
          "intent-r04-#{System.unique_integer([:positive])}",
          Ecto.UUID.dump!(actor_profile_id),
          Ecto.UUID.dump!(target_id),
          amount_atomic,
          expires_at,
          base_time
        ]
      )

      # Seed 60 persisted receipts in Postgres AND record all 60 in the live buffer.
      for i <- 1..60 do
        receipt_id = Ecto.UUID.generate()
        tx = "0x" <> String.pad_leading(Integer.to_string(i, 16), 64, "0")
        settled_at = DateTime.add(base_time, -(60 - i), :second)

        Repo.query!(
          """
          INSERT INTO patchbay_app.payment_receipts
            (id, payment_identifier, payer_address, network, asset, amount_atomic,
             facilitator, transaction_hash, payment_response, settled_at,
             inserted_at, updated_at, payment_intent_id)
          VALUES ($1, $2, $3, 'eip155:8453', 'USDC', $4, 'x402', $5, '{}'::jsonb, $6, $6, $6, $7)
          """,
          [
            Ecto.UUID.dump!(receipt_id),
            "r04-receipt-#{i}",
            "0x1111111111111111111111111111111111112222",
            amount_atomic,
            tx,
            settled_at,
            Ecto.UUID.dump!(intent_id)
          ]
        )

        assert {:ok, _} =
                 PaymentStream.record_live(%{
                   id: "pb:" <> receipt_id,
                   visibility: "public_stream_allowed",
                   protocol: "x402",
                   rail: "base_x402",
                   network: "eip155:8453",
                   product: "Patchbay",
                   action: "Agent tip",
                   amount_atomic: amount_atomic,
                   payer: "0x1111…2222",
                   tx_hash: tx,
                   settled_at: settled_at
                 })
      end

      snap = PaymentStream.snapshot(fresh: true)
      summary = snap["summary"]

      # Display page stays capped at 40, while all aggregates equal exactly 60 (never 80).
      assert length(snap["payments"]) == 40
      assert summary["total_count"] == 60
      assert summary["x402_count"] == 60
      assert summary["mpp_count"] == 0
      assert summary["total_usdc_atomic"] == 60 * amount_atomic
      assert summary["x402_usdc_atomic"] == 60 * amount_atomic
      assert summary["count_24h"] == 60
      assert summary["usdc_24h_atomic"] == 60 * amount_atomic

      [patchbay_prod] = Enum.filter(summary["by_product"], &(&1["product"] == "Patchbay"))
      assert patchbay_prod["count"] == 60
      assert patchbay_prod["usdc_atomic"] == 60 * amount_atomic

      [base_rail] = Enum.filter(summary["rails"], &(&1["id"] == "base_x402"))
      assert base_rail["count"] == 60
      assert base_rail["usdc_atomic"] == 60 * amount_atomic

      assert List.last(summary["daily_30d"])["cumulative_usdc_atomic"] == 60 * amount_atomic

      # A genuinely unpersisted live event #61 is still counted exactly once on top of the 60.
      unpersisted_tx = "0x" <> String.duplicate("f1", 32)

      assert {:ok, _} =
               PaymentStream.record_live(%{
                 id: "x402t:" <> unpersisted_tx,
                 visibility: "public_stream_allowed",
                 protocol: "x402",
                 rail: "base_x402",
                 network: "eip155:8453",
                 product: "Patchbay",
                 action: "x402 Sandbox",
                 amount_atomic: 10_000,
                 payer: "0x1111…2222",
                 tx_hash: unpersisted_tx,
                 settled_at: DateTime.add(base_time, 1, :second)
               })

      snap_after = PaymentStream.snapshot(fresh: true)
      assert snap_after["summary"]["total_count"] == 61
      assert snap_after["summary"]["total_usdc_atomic"] == 60 * amount_atomic + 10_000
    end)
  end
end
