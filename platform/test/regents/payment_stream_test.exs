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

  test "default-deny boundary requires affirmative public visibility and allowlisted rail/protocol across live and DB paths" do
    unless Process.whereis(Regents.PubSub) do
      start_supervised!({Phoenix.PubSub, name: Regents.PubSub})
    end

    :ok = PaymentStream.subscribe()
    tx = "0x" <> String.duplicate("cc", 32)
    pub_tx = "0x" <> String.duplicate("dd", 32)
    now = DateTime.utc_now()

    # Affirmative public classification + allowlisted public rail & protocol passes:
    assert PaymentStream.public_stream_eligible?(%{
             visibility: "public_stream_allowed",
             protocol: "x402",
             rail: "base_x402"
           })

    # Default-deny: missing visibility, missing rail/protocol, or unrecognized rail/protocol fails closed:
    refute PaymentStream.public_stream_eligible?(%{protocol: "x402", rail: "base_x402"})
    refute PaymentStream.public_stream_eligible?(%{visibility: "public_stream_allowed"})

    refute PaymentStream.public_stream_eligible?(%{
             visibility: "public_stream_allowed",
             protocol: "x402",
             rail: "unknown_future_rail"
           })

    refute PaymentStream.public_stream_eligible?(%{
             visibility: "public_stream_allowed",
             protocol: "custom_proto",
             rail: "base_x402"
           })

    # Conflicting private + public visibility keys fail closed:
    refute PaymentStream.public_stream_eligible?(%{
             receipt_visibility: :private_local_encrypted_only,
             visibility: "public_stream_allowed",
             protocol: "x402",
             rail: "base_x402"
           })

    refute PaymentStream.public_stream_eligible?(%{
             receipt_visibility: "merchant_scoped_redacted",
             protocol: "x402",
             rail: "base_x402"
           })

    for bad_rail <- ["privacy_pools_v2", "railgun", "zcash", "lean_pcs"] do
      refute PaymentStream.public_stream_eligible?(%{
               visibility: "public_stream_allowed",
               protocol: "x402",
               rail: bad_rail
             })
    end

    refute PaymentStream.public_stream_eligible?(%{
             visibility: "public_stream_allowed",
             protocol: "x402",
             rail: "base_x402",
             shielded: true
           })

    # Direct record_live without affirmative visibility or with unknown/private rails is ignored:
    assert :ignored ==
             PaymentStream.record_live(%{
               id: "unclassified-1",
               protocol: "x402",
               rail: "base_x402",
               amount_atomic: 1_000_000,
               tx_hash: tx,
               settled_at: now
             })

    assert :ignored ==
             PaymentStream.record_live(%{
               id: "unknown-rail-1",
               visibility: "public_stream_allowed",
               protocol: "x402",
               rail: "unrecognized_rail",
               amount_atomic: 1_000_000,
               tx_hash: tx,
               settled_at: now
             })

    assert :ignored ==
             PaymentStream.record_live(%{
               id: "priv-1",
               visibility: "public_stream_allowed",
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

    # Telemetry events with private visibility, unknown network, or unrecognized reference fail closed:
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
      [:regent_payments, :payment, :settled],
      %{amount_atomic: 500_000},
      %{
        id: "rp-unknown-net",
        site: "cloak",
        kind: :agent_tip,
        network: "eip155:999999",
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

    :telemetry.execute(
      [:regents, :techtree, :x402_mpp_settled],
      %{amount_atomic: 500_000},
      %{
        order_id: "ord-unknown-ref",
        lane: :skills,
        payment_reference: "new_unclassified_rail:usdc:" <> tx,
        transaction_hash: tx,
        paid_at: now
      }
    )

    refute_receive {:payment_stream_event, _, _}, 100
    snap = PaymentStream.snapshot()
    assert snap["payments"] == []
    assert snap["summary"]["total_count"] == 0

    # Database-backed reconstruction drops unknown/private rows and aggregates while preserving allowlisted public rows:
    day = Date.to_iso8601(Date.utc_today())

    rp_source =
      PaymentStream.build_regent_payments_source(
        [
          [
            "1",
            "patchbay",
            "agent_tip",
            "eip155:8453",
            "USDC",
            250_000,
            "0x1111111111111111111111111111111111112222",
            pub_tx,
            now
          ],
          [
            "2",
            "cloak",
            "agent_tip",
            "zcash:mainnet",
            "ZEC",
            900_000,
            "0x1111111111111111111111111111111111112222",
            tx,
            now
          ]
        ],
        [
          ["eip155:8453", "patchbay", 1, 250_000, 1, 250_000],
          ["eip155:999999", "cloak", 1, 900_000, 1, 900_000]
        ],
        [
          [day, "eip155:8453", 1, 250_000],
          [day, "eip155:999999", 1, 900_000]
        ]
      )

    assert length(rp_source.events) == 1
    assert hd(rp_source.events)["rail"] == "base_x402"
    assert rp_source.rails == %{"base_x402" => %{count: 1, atomic: 250_000}}
    assert rp_source.count_24h == 1

    tt_source =
      PaymentStream.build_techtree_source(
        [
          [
            "10",
            "skills",
            "tempo:mpp:usdc_e:" <> pub_tx,
            1_000_000,
            "0x3333333333333333333333333333333333334444",
            pub_tx,
            now
          ],
          [
            "11",
            "skills",
            "privacy_pools_v2:eth:" <> tx,
            500_000,
            "0x3333333333333333333333333333333333334444",
            tx,
            now
          ],
          [
            "12",
            "skills",
            "unknown_rail:usdc:" <> tx,
            500_000,
            "0x3333333333333333333333333333333333334444",
            tx,
            now
          ]
        ],
        [
          ["tempo_mpp", 1, 1_000_000, 1, 1_000_000],
          ["privacy_pools_v2", 1, 500_000, 1, 500_000],
          ["unknown_rail", 1, 500_000, 1, 500_000]
        ],
        [
          [day, "mpp", 1, 1_000_000],
          [day, "privacy_pools_v2", 1, 500_000]
        ]
      )

    assert length(tt_source.events) == 1
    assert hd(tt_source.events)["rail"] == "tempo_mpp"
    assert tt_source.rails == %{"tempo_mpp" => %{count: 1, atomic: 1_000_000}}
    assert tt_source.count_24h == 1
  end

  test "default-deny guards reject private flags, unknown legacy producers, and unrecognized Patchbay DB rows" do
    now = DateTime.utc_now()
    day = Date.to_iso8601(Date.utc_today())
    pub_tx = "0x" <> String.duplicate("ee", 32)
    priv_tx = "0x" <> String.duplicate("ff", 32)

    for attrs <- [
          %{
            visibility: "public_stream_allowed",
            protocol: "x402",
            rail: "base_x402",
            private: true
          },
          %{
            "visibility" => "public_stream_allowed",
            "protocol" => "x402",
            "rail" => "base_x402",
            "shielded" => true
          },
          %{
            visibility: "public_stream_allowed",
            protocol: "x402",
            rail: "base_x402",
            is_private: true
          },
          %{
            visibility: "public_stream_allowed",
            protocol: "x402",
            rail: "base_x402",
            payment_reference: "0zk:shielded:" <> priv_tx
          },
          %{
            visibility: "public_stream_allowed",
            protocol: "x402",
            rail: "base_x402",
            paid_with: "ppv2_note"
          }
        ] do
      refute PaymentStream.public_stream_eligible?(attrs)
    end

    assert :error ==
             PaymentStream.normalize_legacy_public_attrs(
               :unknown_producer,
               %{},
               %{protocol: "x402", rail: "base_x402"}
             )

    assert :error ==
             PaymentStream.normalize_legacy_public_attrs(
               :legacy_regent_payments_usdc,
               %{private: true},
               %{protocol: "x402", rail: "base_x402"}
             )

    assert :error ==
             PaymentStream.normalize_legacy_public_attrs(
               :legacy_techtree_x402_mpp,
               %{payment_reference: "railgun:0zk:" <> priv_tx},
               %{protocol: "x402", rail: "base_x402"}
             )

    pb_source =
      PaymentStream.build_patchbay_source(
        [
          [
            "1",
            "agent_tip",
            "eip155:8453",
            100_000,
            "0x1111111111111111111111111111111111112222",
            pub_tx,
            now
          ],
          [
            "2",
            "agent_tip",
            "privacy_pools_v2:base",
            750_000,
            "0x1111111111111111111111111111111111112222",
            priv_tx,
            now
          ]
        ],
        [
          ["eip155:8453", 1, 100_000, 1, 100_000],
          ["privacy_pools_v2:base", 1, 750_000, 1, 750_000]
        ],
        [
          [day, "eip155:8453", 1, 100_000],
          [day, "privacy_pools_v2:base", 1, 750_000]
        ]
      )

    assert length(pb_source.events) == 1
    assert hd(pb_source.events)["rail"] == "base_x402"
    assert pb_source.rails == %{"base_x402" => %{count: 1, atomic: 100_000}}
    assert pb_source.count_24h == 1
  end

  test "rejects string/integer private flags, string paid_with credits, and zcash/ZEC metadata; preserves concurrent live writes" do
    now = DateTime.utc_now()
    tx = "0x" <> String.duplicate("ab", 32)

    for private_override <- [
          %{private: "true"},
          %{"private" => "TRUE"},
          %{shielded: "1"},
          %{"shielded" => 1},
          %{is_private: "yes"},
          %{private: "on"},
          %{network: "zcash:mainnet"},
          %{asset: "ZEC"},
          %{"asset" => "zec"}
        ] do
      attrs =
        Map.merge(
          %{visibility: "public_stream_allowed", protocol: "x402", rail: "base_x402"},
          private_override
        )

      refute PaymentStream.public_stream_eligible?(attrs),
             "expected #{inspect(private_override)} to fail closed"
    end

    # String-keyed "paid_with" => "CREDITS " in telemetry must be ignored
    :telemetry.execute(
      [:regent_payments, :payment, :settled],
      %{amount_atomic: 250_000},
      %{
        "id" => "rp-str-credits",
        "site" => "patchbay",
        "kind" => "agent_tip",
        "network" => "eip155:8453",
        "asset" => "0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913",
        "transaction_hash" => tx,
        "settled_at" => now,
        "paid_with" => " CREDITS "
      }
    )

    assert PaymentStream.snapshot()["payments"] == []

    # 20 concurrent record_live calls must lose zero events (atomic per-event ETS live buffer)
    tasks =
      for i <- 1..20 do
        Task.async(fn ->
          tx_i = "0x" <> String.pad_leading(Integer.to_string(i, 16), 64, "0")

          PaymentStream.record_live(%{
            id: "concurrent-#{i}",
            visibility: "public_stream_allowed",
            protocol: "x402",
            rail: "base_x402",
            network: "eip155:8453",
            product: "Patchbay",
            action: "Agent tip",
            amount_atomic: 10_000,
            payer: "0x1111111111111111111111111111111111112222",
            tx_hash: tx_i,
            settled_at: DateTime.add(now, i, :millisecond)
          })
        end)
      end

    results = Task.await_many(tasks, 5_000)
    assert Enum.all?(results, &match?({:ok, _}, &1))

    snap = PaymentStream.snapshot()
    assert length(snap["payments"]) == 20
    assert snap["summary"]["total_count"] == 20
  end

  test "R05: nil refresh sentinel allows first async refresh under negative monotonic time" do
    negative_now = -576_460_752_303
    parent = self()
    starter = fn _fun -> send(parent, :refresh_started) end

    # First stale refresh with negative monotonic time must trigger immediately
    assert :triggered == PaymentStream.maybe_refresh_async(negative_now, starter)
    assert_received :refresh_started

    # Second attempt within throttle window (5_000 ms) is throttled
    assert :throttled == PaymentStream.maybe_refresh_async(negative_now + 1_000, starter)
    refute_received :refresh_started

    # Attempt after throttle window triggers again
    assert :triggered == PaymentStream.maybe_refresh_async(negative_now + 5_000, starter)
    assert_received :refresh_started
  end

  test "R05: snapshot stale-while-revalidate records negative monotonic refresh attempt" do
    PaymentStream.clear_cache()
    negative_now = -576_460_700_000
    stale_fetched_at = negative_now - 45_000

    # Prime a stale cached DB snapshot directly in ETS (age 45s: > 30s fresh, < 5m stale)
    _ = PaymentStream.snapshot(now_ms: stale_fetched_at)
    :ets.delete(:regents_payment_stream, :last_refresh_attempt)

    _ = PaymentStream.snapshot(now_ms: negative_now)

    assert [{:last_refresh_attempt, ^negative_now}] =
             :ets.lookup(:regents_payment_stream, :last_refresh_attempt)

    # Background SWR refresh must not leak {ref, %{events: ...}} or :DOWN into a LiveView mailbox.
    refute_receive _, 50
  end
end
