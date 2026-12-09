defmodule Regents.PaymentStreamTest do
  use ExUnit.Case, async: false

  alias Regents.PaymentStream

  setup do
    PaymentStream.clear_cache()
    :ok = PaymentStream.attach_telemetry()
    on_exit(fn -> PaymentStream.clear_cache() end)
    :ok
  end

  test "formats USDC atomic units and truncates addresses and tx hashes safely" do
    assert PaymentStream.format_usdc(0) == "0.00"
    assert PaymentStream.format_usdc(10_000) == "0.01"
    assert PaymentStream.format_usdc(100_000) == "0.10"
    assert PaymentStream.format_usdc(1_000_000) == "1.00"
    assert PaymentStream.format_usdc(1_234_567_890) == "1,234.56789"

    assert PaymentStream.truncate_address("0xAbCdEf0123456789012345678901234567891234") ==
             "0xabcd…1234"

    assert PaymentStream.truncate_address("not-an-address") == nil

    tx = "0x" <> String.duplicate("a1", 32)
    assert PaymentStream.truncate_tx(tx) == "0xa1a1a1…a1a1"
    assert PaymentStream.explorer_url("eip155:8453", tx) == "https://basescan.org/tx/" <> tx
    assert PaymentStream.explorer_url("eip155:4217", tx) == "https://explore.tempo.xyz/tx/" <> tx
    assert PaymentStream.explorer_url("eip155:5042", tx) == "https://explorer.arc.io/tx/" <> tx
  end

  test "captures x402 and MPP settlements via telemetry, deduplicates, and updates rail totals" do
    base_tx = "0x" <> String.duplicate("11", 32)
    tempo_tx = "0x" <> String.duplicate("22", 32)
    arc_tx = "0x" <> String.duplicate("33", 32)
    sandbox_tx = "0x" <> String.duplicate("44", 32)
    now = DateTime.utc_now()

    # 1. RegentPayments x402 settlement (usdc -> captured; credits -> ignored)
    :telemetry.execute(
      [:regent_payments, :payment, :settled],
      %{amount_atomic: 250_000},
      %{
        id: "rp-1",
        site: "patchbay",
        kind: :agent_tip,
        network: "eip155:8453",
        asset: "0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913",
        payer_address: "0x1111111111111111111111111111111111112222",
        transaction_hash: base_tx,
        settled_at: now,
        paid_with: "usdc"
      }
    )

    :telemetry.execute(
      [:regent_payments, :payment, :settled],
      %{amount_atomic: 500_000},
      %{
        id: "rp-credits",
        site: "patchbay",
        kind: :agent_tip,
        network: nil,
        asset: nil,
        payer_address: nil,
        transaction_hash: nil,
        settled_at: now,
        paid_with: "credits"
      }
    )

    # 2. Techtree Tempo MPP settlement
    :telemetry.execute(
      [:regents, :techtree, :x402_mpp_settled],
      %{amount_atomic: 1_000_000},
      %{
        order_id: "ord-tempo",
        lane: :skills,
        payment_reference: "tempo:mpp:usdc_e:" <> tempo_tx,
        payer_wallet: "0x3333333333333333333333333333333333334444",
        transaction_hash: tempo_tx,
        paid_at: DateTime.add(now, 1, :second)
      }
    )

    # 3. Techtree Arc x402 settlement
    :telemetry.execute(
      [:regents, :techtree, :x402_mpp_settled],
      %{amount_atomic: 1_000_000},
      %{
        order_id: "ord-arc",
        lane: :skills,
        payment_reference: "arc:x402:usdc:" <> arc_tx,
        payer_wallet: "0x5555555555555555555555555555555555556666",
        transaction_hash: arc_tx,
        paid_at: DateTime.add(now, 2, :second)
      }
    )

    # 4. Patchbay x402-test $0.01 settlement + duplicate replay ignored
    for _ <- 1..2 do
      :telemetry.execute(
        [:regents, :patchbay, :x402_test_settled],
        %{amount_atomic: 10_000},
        %{
          network: "eip155:8453",
          payer_address: "0x7777777777777777777777777777777777778888",
          transaction_hash: sandbox_tx,
          settled_at: DateTime.add(now, 3, :second)
        }
      )
    end

    snap = PaymentStream.snapshot()
    summary = snap["summary"]
    payments = snap["payments"]

    assert length(payments) == 4
    assert summary["total_count"] == 4
    assert summary["x402_count"] == 3
    assert summary["mpp_count"] == 1
    assert summary["total_usdc"] == "2.26"
    assert summary["x402_usdc"] == "1.26"
    assert summary["mpp_usdc"] == "1.00"
    assert summary["count_24h"] == 4

    assert length(summary["daily_30d"]) == 30
    last_day = List.last(summary["daily_30d"])
    assert last_day["cumulative_usdc_atomic"] == summary["total_usdc_atomic"]
    assert last_day["count"] == 4

    by_prod = Map.new(summary["by_product"], &{&1["product"], &1})
    assert by_prod["Techtree"]["usdc"] == "2.00"
    assert by_prod["Techtree"]["count"] == 2
    assert by_prod["Patchbay"]["usdc"] == "0.26"
    assert by_prod["Patchbay"]["count"] == 2

    # Never leaks full 40-char wallet addresses anywhere in JSON payload
    encoded = Jason.encode!(snap)
    refute Regex.match?(~r/0x[0-9a-fA-F]{40}(?![0-9a-fA-F])/, encoded)
    assert encoded =~ "0x1111…2222"
    assert encoded =~ "https://explore.tempo.xyz/tx/" <> tempo_tx
    assert encoded =~ "https://explorer.arc.io/tx/" <> arc_tx
    assert encoded =~ "https://basescan.org/tx/" <> base_tx
  end

  test "broadcasts live payment events over PubSub when PubSub is running" do
    unless Process.whereis(Regents.PubSub) do
      start_supervised!({Phoenix.PubSub, name: Regents.PubSub})
    end

    :ok = PaymentStream.subscribe()
    tx = "0x" <> String.duplicate("99", 32)

    :telemetry.execute(
      [:regents, :techtree, :x402_mpp_settled],
      %{amount_atomic: 1_000_000},
      %{
        order_id: "ord-live",
        lane: :skills,
        payment_reference: "tempo:mpp:usdc_e:" <> tx,
        payer_wallet: "0xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa1234",
        transaction_hash: tx,
        paid_at: DateTime.utc_now()
      }
    )

    assert_receive {:payment_stream_event, event, summary}, 500
    assert event["protocol"] == "mpp"
    assert event["network_label"] == "Tempo"
    assert event["amount_usdc"] == "1.00"
    assert event["payer"] == "0xaaaa…1234"
    assert summary["mpp_count"] == 1
  end

  test "excludes private-rail and non-public receipt visibility events from public stream and PubSub" do
    unless Process.whereis(Regents.PubSub) do
      start_supervised!({Phoenix.PubSub, name: Regents.PubSub})
    end

    :ok = PaymentStream.subscribe()
    tx = "0x" <> String.duplicate("cc", 32)
    now = DateTime.utc_now()

    assert PaymentStream.public_stream_eligible?(%{protocol: "x402", rail: "base_x402"})
    assert PaymentStream.public_stream_eligible?(%{visibility: "public_stream_allowed"})

    refute PaymentStream.public_stream_eligible?(%{
             receipt_visibility: :private_local_encrypted_only
           })

    refute PaymentStream.public_stream_eligible?(%{
             receipt_visibility: "merchant_scoped_redacted"
           })

    refute PaymentStream.public_stream_eligible?(%{rail: "privacy_pools_v2"})
    refute PaymentStream.public_stream_eligible?(%{rail: "railgun"})
    refute PaymentStream.public_stream_eligible?(%{rail: "zcash"})
    refute PaymentStream.public_stream_eligible?(%{rail: "lean_pcs"})
    refute PaymentStream.public_stream_eligible?(%{shielded: true})

    assert :ignored ==
             PaymentStream.record_live(%{
               id: "priv-1",
               protocol: "x402",
               rail: "privacy_pools_v2",
               amount_atomic: 1_000_000,
               tx_hash: tx,
               settled_at: now
             })

    assert :ignored ==
             PaymentStream.record_live(%{
               id: "priv-2",
               protocol: "x402",
               rail: "base_x402",
               receipt_visibility: "private_local_encrypted_only",
               amount_atomic: 1_000_000,
               tx_hash: tx,
               settled_at: now
             })

    :telemetry.execute(
      [:regent_payments, :payment, :settled],
      %{amount_atomic: 500_000},
      %{
        id: "rp-private",
        site: "cloak",
        kind: :agent_tip,
        network: "eip155:8453",
        receipt_visibility: "merchant_scoped_redacted",
        transaction_hash: tx,
        settled_at: now,
        paid_with: "usdc"
      }
    )

    :telemetry.execute(
      [:regents, :techtree, :x402_mpp_settled],
      %{amount_atomic: 500_000},
      %{
        order_id: "ord-ppv2",
        lane: :skills,
        payment_reference: "privacy_pools_v2:eth:" <> tx,
        transaction_hash: tx,
        paid_at: now
      }
    )

    refute_receive {:payment_stream_event, _, _}, 100
    snap = PaymentStream.snapshot()
    assert snap["payments"] == []
    assert snap["summary"]["total_count"] == 0
  end
end
