defmodule Regents.Techtree.Billing.StripeAndWorkersTest do
  use ExUnit.Case, async: false

  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Repo
  alias Regents.Techtree.Billing

  alias Regents.Techtree.Billing.{
    Notice,
    RailCoordinator,
    Stripe,
    StripeConfig,
    StripeNoticeWorker,
    StripeReconcileWorker,
    StripeRefundWorker,
    StripeSetup,
    StripeSweepWorker,
    StripeSync,
    WebhookQuarantine
  }

  alias Regents.Techtree.Factory
  alias Regents.Techtree.Factory.Order
  alias Regents.Techtree.Factory.Order.SelfServeAutoRelease
  alias Regents.Test.GoldenPathDB

  @sys %SystemActor{}
  @test_secret "sk_test_techtree_unit_1234567890abcdef"
  @test_whsec "whsec_techtree_unit_1234567890abcdef"
  @test_origins ["https://regents.sh", "http://localhost:4002"]

  setup do
    GoldenPathDB.ensure_started!()
    prev_stripe = Application.get_env(:regents, :techtree_stripe)
    prev_req = Application.get_env(:regents, Stripe)
    prev_auto = Application.get_env(:regents, :techtree_auto_release_offers)

    configure_test_stripe()

    on_exit(fn ->
      restore_env(:techtree_stripe, prev_stripe)
      restore_env(Stripe, prev_req)
      restore_env(:techtree_auto_release_offers, prev_auto)
      cleanup_billing_rows()
    end)

    cleanup_billing_rows()
    :ok
  end

  describe "StripeConfig safety & redaction" do
    test "redacts secret_key and webhook_secret in Inspect" do
      assert {:ok, cfg} = StripeConfig.get()
      inspected = inspect(cfg)
      refute String.contains?(inspected, @test_secret)
      refute String.contains?(inspected, @test_whsec)
      assert cfg.livemode == false
    end

    test "classifies test/live/restricted keys and fails closed on missing config" do
      assert {:ok, false} == StripeConfig.classify_key_mode("sk_test_1234567890")
      assert {:ok, false} == StripeConfig.classify_key_mode("rk_test_1234567890")
      assert {:ok, false} == StripeConfig.classify_key_mode("rkcs_test_1234567890")
      assert {:ok, true} == StripeConfig.classify_key_mode("sk_live_1234567890")
      assert {:ok, true} == StripeConfig.classify_key_mode("rk_live_1234567890")
      assert :error == StripeConfig.classify_key_mode("pk_test_1234567890")
      assert :error == StripeConfig.classify_key_mode("")

      Application.put_env(:regents, :techtree_stripe, [])
      assert :error == StripeConfig.get()
      refute StripeConfig.configured?()
    end

    test "enforces session mode parity, checkout URL host/path, and return origin allowlist" do
      assert StripeConfig.session_mode_matches?("cs_test_abc123", false)
      refute StripeConfig.session_mode_matches?("cs_live_abc123", false)
      assert StripeConfig.session_mode_matches?("cs_live_abc123", true)
      refute StripeConfig.session_mode_matches?("cs_test_abc123", true)

      assert StripeConfig.valid_checkout_url?(
               "https://checkout.stripe.com/c/pay/cs_test_abc123#fidkd",
               "cs_test_abc123"
             )

      assert StripeConfig.valid_checkout_url?(
               "https://checkout.stripe.com/g/pay/cs_live_xyz999",
               "cs_live_xyz999"
             )

      refute StripeConfig.valid_checkout_url?(
               "https://evil.example/c/pay/cs_test_abc123",
               "cs_test_abc123"
             )

      refute StripeConfig.valid_checkout_url?(
               "https://user@checkout.stripe.com/c/pay/cs_test_abc123",
               "cs_test_abc123"
             )

      refute StripeConfig.valid_checkout_url?(
               "https://checkout.stripe.com/c/pay/cs_test_other",
               "cs_test_abc123"
             )

      assert {:ok, "https://regents.sh/techtree/track/123"} ==
               StripeConfig.validate_return_url(
                 "https://regents.sh/techtree/track/123",
                 @test_origins
               )

      assert {:error, _} =
               StripeConfig.validate_return_url("https://evil.example/cb", @test_origins)

      assert {:error, _} =
               StripeConfig.validate_return_url("http://regents.sh/cb", @test_origins)

      assert {:error, _} =
               StripeConfig.validate_return_url("https://user@regents.sh/cb", @test_origins)
    end

    test "normalizes trailing slashes and fails closed on invalid or non-https live return origins" do
      Application.put_env(:regents, :techtree_stripe,
        secret_key: @test_secret,
        webhook_secret: @test_whsec,
        return_origins: ["https://regents.sh/"]
      )

      assert {:ok, cfg} = StripeConfig.get()
      assert cfg.return_origins == ["https://regents.sh"]

      assert {:ok, "https://regents.sh/techtree/track/1"} ==
               StripeConfig.validate_return_url(
                 "https://regents.sh/techtree/track/1",
                 cfg.return_origins
               )

      # Non-localhost http:// fails closed even in test mode
      Application.put_env(:regents, :techtree_stripe,
        secret_key: @test_secret,
        webhook_secret: @test_whsec,
        return_origins: ["http://regents.sh"]
      )

      assert :error == StripeConfig.get()

      # Path suffix fails closed
      Application.put_env(:regents, :techtree_stripe,
        secret_key: @test_secret,
        webhook_secret: @test_whsec,
        return_origins: ["https://regents.sh/subpath"]
      )

      assert :error == StripeConfig.get()

      # Localhost http:// fails closed under live key
      Application.put_env(:regents, :techtree_stripe,
        secret_key: "sk_live_techtree_unit_1234567890abcdef",
        webhook_secret: @test_whsec,
        return_origins: ["http://localhost:4002"]
      )

      assert :error == StripeConfig.get()

      # parse_return_origins!/2 trims trailing slash and raises on invalid origins
      assert ["https://regents.sh"] ==
               StripeConfig.parse_return_origins!(" https://regents.sh/ ", allow_local?: false)

      assert_raise ArgumentError, fn ->
        StripeConfig.parse_return_origins!("http://localhost:4002", allow_local?: false)
      end
    end
  end

  describe "Stripe HTTP client" do
    test "sends pinned Stripe-Version, Idempotency-Key, bracket form pairs, and scrubs secrets" do
      test_pid = self()

      stub_stripe(fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)

        send(test_pid, {:stripe_req, conn.method, conn.request_path, conn.req_headers, body})

        conn
        |> Plug.Conn.put_status(400)
        |> Req.Test.json(%{
          "error" => %{
            "message" => "Bad request leaking #{@test_secret} and whsec_other_1234567890"
          }
        })
      end)

      assert {:error, {400, msg}} =
               Stripe.call(
                 :post,
                 "/v1/checkout/sessions",
                 %{mode: "payment", line_items: [%{price: "price_123", quantity: 1}]},
                 idempotency_key: "idem-key-1"
               )

      assert_received {:stripe_req, "POST", "/v1/checkout/sessions", headers, body}
      header_map = Map.new(headers)
      assert header_map["stripe-version"] == "2026-10-28.endive"
      assert header_map["authorization"] == "Bearer #{@test_secret}"
      assert header_map["idempotency-key"] == "idem-key-1"
      assert String.contains?(body, "mode=payment")
      assert String.contains?(body, "line_items%5B0%5D%5Bprice%5D=price_123")

      refute String.contains?(msg, @test_secret)
      refute String.contains?(msg, "whsec_other_1234567890")
      assert String.contains?(msg, "[key]")
    end
  end

  describe "Notice HMAC verification & WebhookQuarantine" do
    test "verifies valid HMAC, supports multi-v1 rotation, rejects stale timestamps, and deduplicates events" do
      now = System.os_time(:second)

      payload = %{
        "id" => "evt_unit_#{System.unique_integer([:positive])}",
        "type" => "checkout.session.completed",
        "data" => %{
          "object" => %{"object" => "checkout.session", "id" => "cs_test_unit_001"}
        }
      }

      raw = Jason.encode!(payload)
      sig = Notice.signature(raw, now, @test_whsec)
      rotated_header = "t=#{now},v1=#{String.duplicate("0", 64)},v1=#{sig}"

      assert :ok == Notice.verify(raw, [rotated_header], @test_whsec, now)
      assert :error == Notice.verify(raw, ["t=#{now - 301},v1=#{sig}"], @test_whsec, now)
      assert :error == Notice.verify(raw <> " ", [rotated_header], @test_whsec, now)

      assert {:ok, :recorded} == Notice.record(payload)
      assert {:ok, :repeat} == Notice.record(payload)

      assert {:ok, :ignored} ==
               Notice.record(%{
                 "id" => "evt_x",
                 "type" => "customer.created",
                 "data" => %{"object" => %{}}
               })
    end

    test "quarantines plausible failed webhooks with dedup, cap, and replays after secret fix" do
      now = System.os_time(:second)
      new_secret = "whsec_rotated_secret_9876543210"
      event_id = "evt_quarantine_#{System.unique_integer([:positive])}"

      payload = %{
        "id" => event_id,
        "type" => "checkout.session.completed",
        "data" => %{
          "object" => %{"object" => "checkout.session", "id" => "cs_test_q_001"}
        }
      }

      raw = Jason.encode!(payload)
      sig_with_new = "t=#{now},v1=#{Notice.signature(raw, now, new_secret)}"

      # Fails against old secret -> quarantine stores once, then deduplicates
      assert :error == Notice.verify(raw, [sig_with_new], @test_whsec, now)

      assert {:ok, :stored} ==
               WebhookQuarantine.quarantine("techtree_stripe", raw, [sig_with_new], now: now)

      assert {:ok, :duplicate} ==
               WebhookQuarantine.quarantine("techtree_stripe", raw, [sig_with_new], now: now)

      assert WebhookQuarantine.pending_count() == 1

      # Cap reached rejects second distinct event when max_pending: 1
      raw2 = Jason.encode!(Map.put(payload, "id", event_id <> "_2"))
      sig2 = "t=#{now},v1=#{Notice.signature(raw2, now, new_secret)}"

      assert {:ok, :cap_reached} ==
               WebhookQuarantine.quarantine("techtree_stripe", raw2, [sig2],
                 now: now,
                 max_pending: 1
               )

      # Unactionable payload is ignored without DB write
      unactionable =
        Jason.encode!(%{"id" => "evt_bad", "type" => "ping", "data" => %{"object" => %{}}})

      sig_unact = "t=#{now},v1=#{Notice.signature(unactionable, now, new_secret)}"

      assert {:ok, :ignored} ==
               WebhookQuarantine.quarantine("techtree_stripe", unactionable, [sig_unact],
                 now: now
               )

      # Dry run with rotated secret reports replayable without mutating
      assert {:ok, %{checked: 1, replayed: 1, dry_run: true}} =
               WebhookQuarantine.replay_quarantine(secret: new_secret, dry_run: true)

      assert WebhookQuarantine.pending_count() == 1

      # Real replay verifies & records into stripe_events
      assert {:ok, %{checked: 1, replayed: 1, recorded: 1, dry_run: false}} =
               WebhookQuarantine.replay_quarantine(secret: new_secret)

      assert WebhookQuarantine.pending_count() == 0
    end
  end

  describe "StripeSync, RefundWorker, ReconcileWorker, SweepWorker, and StripeSetup" do
    test "pull-verifies paid Checkout Session, drops stale reads, and blocks auto-release on dispute" do
      order = create_stripe_order(:skills, "cs_test_sync_paid_001", 100)

      stub_stripe(fn conn ->
        case {conn.method, conn.request_path} do
          {"GET", "/v1/checkout/sessions/cs_test_sync_paid_001"} ->
            Req.Test.json(conn, %{
              "id" => "cs_test_sync_paid_001",
              "object" => "checkout.session",
              "livemode" => false,
              "status" => "complete",
              "payment_status" => "paid",
              "currency" => "usd",
              "amount_total" => 100,
              "client_reference_id" => order.id,
              "metadata" => %{
                "order_id" => order.id,
                "offer" => order.offer,
                "material_sha256" => order.material_sha256
              },
              "payment_intent" => %{
                "id" => "pi_test_sync_001",
                "latest_charge" => "ch_test_sync_001"
              }
            })

          {"GET", "/v1/disputes/dp_test_001"} ->
            Req.Test.json(conn, %{
              "id" => "dp_test_001",
              "object" => "dispute",
              "status" => "needs_response",
              "charge" => "ch_test_sync_001",
              "payment_intent" => "pi_test_sync_001"
            })
        end
      end)

      assert :ok ==
               StripeNoticeWorker.perform(%Oban.Job{
                 args: %{
                   "kind" => "checkout_session",
                   "object_id" => "cs_test_sync_paid_001",
                   "event_id" => "evt_sync_1"
                 }
               })

      {:ok, paid} = Order.get_bridge_order(order.id, actor: @sys)
      assert paid.state == :paid
      assert paid.paid_at != nil
      assert paid.stripe_payment_intent_id == "pi_test_sync_001"
      assert paid.stripe_charge_id == "ch_test_sync_001"
      assert paid.payment_reference == "stripe:pi:pi_test_sync_001"

      # Repeating sync is idempotent
      assert {:ok, :already_paid} == StripeSync.sync_checkout_session("cs_test_sync_paid_001")

      # Dispute stamps disputed_at and blocks SelfServeAutoRelease even when offer is allowlisted
      Application.put_env(:regents, :techtree_auto_release_offers, ["skills-pilot-x402-v1"])

      assert {:ok, :created} == StripeSync.sync_dispute("dp_test_001", :created)
      {:ok, disputed} = Order.get_bridge_order(order.id, actor: @sys)
      assert disputed.disputed_at != nil

      review_disputed = %{disputed | state: :review, staged_sha256: String.duplicate("a", 64)}
      refute SelfServeAutoRelease.match?(@sys, %{changeset: %{data: review_disputed}}, [])
    end

    test "enforces TLA+ RecordCancelledPayment on late Stripe payment and executes StripeRefundWorker" do
      order = create_stripe_order(:environments, "cs_test_late_001", 1_000)

      # Expire the unpaid reservation first
      {:ok, expired} = Order.expire_self_serve_reservation(order, %{}, actor: @sys)
      assert expired.state == :expired

      stub_stripe(fn conn ->
        case {conn.method, conn.request_path} do
          {"GET", "/v1/checkout/sessions/cs_test_late_001"} ->
            Req.Test.json(conn, %{
              "id" => "cs_test_late_001",
              "object" => "checkout.session",
              "livemode" => false,
              "status" => "complete",
              "payment_status" => "paid",
              "currency" => "usd",
              "amount_total" => 1_000,
              "client_reference_id" => order.id,
              "metadata" => %{
                "order_id" => order.id,
                "offer" => order.offer,
                "material_sha256" => order.material_sha256
              },
              "payment_intent" => %{
                "id" => "pi_test_late_001",
                "latest_charge" => "ch_test_late_001"
              }
            })

          {"POST", "/v1/refunds"} ->
            Req.Test.json(conn, %{
              "id" => "re_test_late_001",
              "object" => "refund",
              "status" => "succeeded",
              "amount" => 1_000,
              "payment_intent" => "pi_test_late_001"
            })
        end
      end)

      assert {:ok, :late_payment_refund_due} ==
               StripeSync.sync_checkout_session("cs_test_late_001")

      {:ok, cancelled} = Factory.get_x402_skills_order(order.id)
      assert cancelled.state == :cancelled
      assert cancelled.paid_at != nil
      assert cancelled.started_at == nil
      assert cancelled.refund_cents == 1_000
      assert cancelled.refund_state == :refund_due

      # Execute StripeRefundWorker -> transitions to :refunded with Stripe refund reference
      assert :ok == StripeRefundWorker.perform(%Oban.Job{args: %{"order_id" => order.id}})

      {:ok, refunded} = Order.get_bridge_order(order.id, actor: @sys)
      assert refunded.refund_state == :refunded
      assert refunded.refunded_at != nil
      assert refunded.stripe_refund_reference == "re_test_late_001"
    end

    test "rejects mismatched amount or livemode on StripeSync" do
      order = create_stripe_order(:skills, "cs_test_mismatch_001", 100)

      stub_stripe(fn conn ->
        Req.Test.json(conn, %{
          "id" => "cs_test_mismatch_001",
          "object" => "checkout.session",
          "livemode" => false,
          "status" => "complete",
          "payment_status" => "paid",
          "currency" => "usd",
          "amount_total" => 50,
          "client_reference_id" => order.id,
          "metadata" => %{"order_id" => order.id},
          "payment_intent" => "pi_test_mismatch_001"
        })
      end)

      assert {:ok, :mismatch} == StripeSync.sync_checkout_session("cs_test_mismatch_001")
      {:ok, unchanged} = Factory.get_x402_skills_order(order.id)
      assert unchanged.state == :awaiting_payment
      assert is_nil(unchanged.paid_at)
    end

    test "fails closed (:mismatch) on unbound orders, non-Stripe x402 orders, missing metadata, and nil livemode" do
      # 1. Unbound Stripe order (stripe_checkout_session_id == nil)
      {:ok, unbound} =
        Factory.prepare_stripe_order(%{
          lane: :skills,
          offer: "skills-pilot-x402-v1",
          title: "Stripe test unbound",
          price_cents: 100,
          diagnostic_fee_cents: 0,
          cogs_cap_cents: 2_500,
          material_archive: <<1, 2, 3>>,
          material_sha256: String.duplicate("c", 64),
          material_size: 3,
          stripe_expires_at: DateTime.add(DateTime.utc_now(), 1_800, :second)
        })

      stub_stripe(fn conn ->
        Req.Test.json(conn, %{
          "id" => "cs_test_unbound_link_001",
          "object" => "checkout.session",
          "livemode" => false,
          "status" => "complete",
          "payment_status" => "paid",
          "currency" => "usd",
          "amount_total" => 100,
          "client_reference_id" => unbound.id,
          "metadata" => %{
            "order_id" => unbound.id,
            "offer" => unbound.offer,
            "material_sha256" => unbound.material_sha256
          },
          "payment_intent" => "pi_test_unbound_001"
        })
      end)

      assert {:ok, :mismatch} == StripeSync.sync_checkout_session("cs_test_unbound_link_001")
      {:ok, still_unbound} = Factory.get_x402_skills_order(unbound.id)
      assert still_unbound.state == :awaiting_payment
      assert is_nil(still_unbound.paid_at)

      # 2. Non-Stripe x402 order targeted by arbitrary Payment Link with ?client_reference_id=<order_id>
      {:ok, x402_order} =
        Factory.prepare_x402_skills_order(%{
          lane: :skills,
          offer: "skills-pilot-x402-v1",
          title: "Stripe test x402 cross-rail",
          price_cents: 100,
          diagnostic_fee_cents: 0,
          cogs_cap_cents: 2_500,
          material_archive: <<1, 2, 3>>,
          material_sha256: String.duplicate("d", 64),
          material_size: 3,
          payer_wallet: "0x1111111111111111111111111111111111111111",
          treasury_wallet: "0x2222222222222222222222222222222222222222",
          payment_reference: "pending:x402:test-cross-rail-1",
          payment_rail: "base_x402"
        })

      stub_stripe(fn conn ->
        Req.Test.json(conn, %{
          "id" => "cs_test_x402_spoof_001",
          "object" => "checkout.session",
          "livemode" => false,
          "status" => "complete",
          "payment_status" => "paid",
          "currency" => "usd",
          "amount_total" => 100,
          "client_reference_id" => x402_order.id,
          "metadata" => %{},
          "payment_intent" => "pi_test_x402_spoof_001"
        })
      end)

      assert {:ok, :mismatch} == StripeSync.sync_checkout_session("cs_test_x402_spoof_001")
      {:ok, still_x402} = Factory.get_x402_skills_order(x402_order.id)
      assert still_x402.state == :awaiting_payment
      assert is_nil(still_x402.paid_at)

      # 3. Bound Stripe order with missing metadata["offer"] or missing metadata["material_sha256"]
      bound = create_stripe_order(:skills, "cs_test_missing_meta_001", 100)

      for {label, payload} <- [
            {"missing offer",
             %{
               "id" => "cs_test_missing_meta_001",
               "object" => "checkout.session",
               "livemode" => false,
               "status" => "complete",
               "payment_status" => "paid",
               "currency" => "usd",
               "amount_total" => 100,
               "client_reference_id" => bound.id,
               "metadata" => %{"order_id" => bound.id, "material_sha256" => bound.material_sha256}
             }},
            {"missing material_sha256",
             %{
               "id" => "cs_test_missing_meta_001",
               "object" => "checkout.session",
               "livemode" => false,
               "status" => "complete",
               "payment_status" => "paid",
               "currency" => "usd",
               "amount_total" => 100,
               "client_reference_id" => bound.id,
               "metadata" => %{"order_id" => bound.id, "offer" => bound.offer}
             }},
            {"nil livemode",
             %{
               "id" => "cs_test_missing_meta_001",
               "object" => "checkout.session",
               "livemode" => nil,
               "status" => "complete",
               "payment_status" => "paid",
               "currency" => "usd",
               "amount_total" => 100,
               "client_reference_id" => bound.id,
               "metadata" => %{
                 "order_id" => bound.id,
                 "offer" => bound.offer,
                 "material_sha256" => bound.material_sha256
               }
             }}
          ] do
        stub_stripe(fn conn -> Req.Test.json(conn, payload) end)

        assert {:ok, :mismatch} == StripeSync.sync_checkout_session("cs_test_missing_meta_001"),
               "expected :mismatch for #{label}"
      end

      {:ok, still_bound} = Factory.get_x402_skills_order(bound.id)
      assert still_bound.state == :awaiting_payment
      assert is_nil(still_bound.paid_at)
    end

    test "handles out-of-band Dashboard refund on open :running order and ignores late refund failure without MatchError" do
      order = create_stripe_order(:environments, "cs_test_dash_refund_001", 1_000)

      {:ok, paid} =
        Order.complete_stripe_order(
          order,
          %{
            payment_reference: "stripe:pi:pi_test_dash_001",
            stripe_checkout_session_id: "cs_test_dash_refund_001",
            stripe_payment_intent_id: "pi_test_dash_001",
            stripe_charge_id: "ch_test_dash_001",
            stripe_synced_at: DateTime.add(DateTime.utc_now(), -60, :second)
          },
          actor: @sys
        )

      {:ok, running} = Order.claim_order(paid, %{}, actor: @sys)

      assert running.state == :running

      # 1. Refund failed webhook arriving while order is still :running -> cleanly :ignored (no MatchError)
      stub_stripe(fn conn ->
        Req.Test.json(conn, %{
          "id" => "re_test_early_fail_001",
          "object" => "refund",
          "status" => "failed",
          "amount" => 1_000,
          "payment_intent" => "pi_test_dash_001"
        })
      end)

      assert {:ok, :ignored} == StripeSync.sync_refund("re_test_early_fail_001")
      {:ok, still_running} = Order.get_bridge_order(order.id, actor: @sys)
      assert still_running.state == :running

      # 2. Out-of-band Stripe Dashboard refund succeeded while :running -> cancels atomically & marks :refunded
      stub_stripe(fn conn ->
        Req.Test.json(conn, %{
          "id" => "ch_test_dash_001",
          "object" => "charge",
          "payment_intent" => "pi_test_dash_001",
          "amount_refunded" => 1_000,
          "refunds" => %{"data" => [%{"id" => "re_test_dash_001"}]}
        })
      end)

      assert {:ok, :refunded} == StripeSync.sync_charge_refund("ch_test_dash_001")
      {:ok, refunded} = Order.get_bridge_order(order.id, actor: @sys)
      assert refunded.state == :cancelled
      assert refunded.refund_state == :refunded
      assert refunded.refunded_at != nil
      assert refunded.refund_cents == 1_000
      assert refunded.stripe_refund_reference == "re_test_dash_001"

      # 3. Late refund.updated (failed) arriving AFTER refunded_at is set -> cleanly :ignored (no MatchError)
      stub_stripe(fn conn ->
        Req.Test.json(conn, %{
          "id" => "re_test_late_fail_001",
          "object" => "refund",
          "status" => "failed",
          "amount" => 1_000,
          "payment_intent" => "pi_test_dash_001"
        })
      end)

      assert {:ok, :ignored} == StripeSync.sync_refund("re_test_late_fail_001")
      {:ok, final_order} = Order.get_bridge_order(order.id, actor: @sys)
      assert final_order.refund_state == :refunded
      assert final_order.stripe_refund_reference == "re_test_dash_001"
    end

    test "StripeReconcileWorker and StripeSweepWorker expire stale reservations" do
      past = DateTime.add(DateTime.utc_now(), -3_600, :second)
      order = create_stripe_order(:skills, "cs_test_expire_001", 100, stripe_expires_at: past)

      stub_stripe(fn conn ->
        case {conn.method, conn.request_path} do
          {"POST", "/v1/checkout/sessions/cs_test_expire_001/expire"} ->
            Req.Test.json(conn, %{"id" => "cs_test_expire_001", "status" => "expired"})

          {"GET", "/v1/checkout/sessions/cs_test_expire_001"} ->
            Req.Test.json(conn, %{
              "id" => "cs_test_expire_001",
              "object" => "checkout.session",
              "livemode" => false,
              "status" => "expired",
              "payment_status" => "unpaid",
              "currency" => "usd",
              "amount_total" => 100,
              "client_reference_id" => order.id,
              "metadata" => %{
                "order_id" => order.id,
                "offer" => order.offer,
                "material_sha256" => order.material_sha256
              }
            })
        end
      end)

      assert :ok ==
               StripeReconcileWorker.perform(%Oban.Job{
                 args: %{"order_id" => order.id, "expire_if_past" => true}
               })

      {:ok, expired} = Factory.get_x402_skills_order(order.id)
      assert expired.state == :expired

      assert :ok == StripeSweepWorker.perform(%Oban.Job{args: %{}})
    end

    test "StripeSetup creates missing prices, reuses matching prices, and fails closed on different_terms" do
      stub_stripe(fn conn ->
        case {conn.method, conn.request_path} do
          {"GET", "/v1/prices"} ->
            Req.Test.json(conn, %{"data" => []})

          {"POST", "/v1/prices"} ->
            {:ok, body, conn} = Plug.Conn.read_body(conn)
            params = URI.decode_query(body)

            Req.Test.json(conn, %{
              "id" => "price_created_" <> params["lookup_key"],
              "product" => "prod_" <> params["lookup_key"],
              "currency" => params["currency"],
              "unit_amount" => String.to_integer(params["unit_amount"]),
              "type" => "one_time"
            })
        end
      end)

      assert {:ok, %{skills: skills, environments: envs}} = StripeSetup.run()
      assert skills.price_id == "price_created_techtree_skills_uplift_v1"
      assert envs.price_id == "price_created_techtree_environments_uplift_v1"

      # Different terms fails closed
      stub_stripe(fn conn ->
        Req.Test.json(conn, %{
          "data" => [
            %{
              "id" => "price_wrong",
              "product" => "prod_wrong",
              "currency" => "usd",
              "unit_amount" => 99_999,
              "type" => "one_time"
            }
          ]
        })
      end)

      assert {:error, {:different_terms, msg}} = StripeSetup.ensure_lane_price(:skills)
      assert String.contains?(msg, "price_wrong")
    end
  end

  describe "Settlement ledger transitions, expiry, quarantine ops & Prometheus export" do
    test "RailCoordinator.settle_settlement transitions pending_broadcast -> settled without self-collision and blocks cross-order replay" do
      order1 = create_stripe_order(:environments, "cs_test_settle_001", 1_000)
      order2 = create_stripe_order(:environments, "cs_test_settle_002", 1_000)
      digest = "mpp:rawtx:" <> String.duplicate("9", 40)

      assert {:ok, pending} =
               RailCoordinator.reserve_settlement(order1, %{
                 rail: "tempo_mpp",
                 external_id: "tempo_mpp:tx:0xabc",
                 credential_digest: digest,
                 amount_cents: 1_000,
                 status: "pending_broadcast"
               })

      assert pending.status == "pending_broadcast"
      assert RailCoordinator.active_digest?("tempo_mpp", digest)

      # Cross-order replay with same digest MUST fail closed
      assert :already_claimed ==
               RailCoordinator.settle_settlement(order2, %{
                 rail: "tempo_mpp",
                 external_id: "tempo:mpp:usdc_e:0xdef",
                 credential_digest: digest,
                 amount_cents: 1_000
               })

      # Same order transitioning pending_broadcast -> settled MUST succeed cleanly in place
      assert {:ok, settled} =
               RailCoordinator.settle_settlement(order1, %{
                 rail: "tempo_mpp",
                 external_id: "tempo:mpp:usdc_e:0xabc",
                 credential_digest: digest,
                 payer_ref: "0x1111111111111111111111111111111111111111",
                 amount_cents: 1_000
               })

      assert settled.id == pending.id
      assert settled.status == "settled"
      assert settled.external_id == "tempo:mpp:usdc_e:0xabc"

      # Watchdog P1-1a: even when external_id matches order1, presenting a foreign
      # active credential_digest owned by order2 MUST return :already_claimed.
      foreign_digest = "mpp:rawtx:" <> String.duplicate("7", 40)

      assert {:ok, _order2_row} =
               RailCoordinator.reserve_settlement(order2, %{
                 rail: "tempo_mpp",
                 external_id: "tempo_mpp:tx:0x999",
                 credential_digest: foreign_digest,
                 amount_cents: 1_000,
                 status: "pending_broadcast"
               })

      assert :already_claimed ==
               RailCoordinator.settle_settlement(order1, %{
                 rail: "tempo_mpp",
                 external_id: "tempo:mpp:usdc_e:0xabc",
                 credential_digest: foreign_digest,
                 amount_cents: 1_000
               })

      # Watchdog P1-1b: terminal statuses (refunded, disputed, cancelled, failed)
      # MUST NEVER be resurrected back to "settled" via RailCoordinator or direct Ash update.
      for terminal <- ["refunded", "disputed", "cancelled", "failed"] do
        ext = "tempo:mpp:usdc_e:0x#{terminal}"

        assert {:ok, row} =
                 RailCoordinator.reserve_settlement(order1, %{
                   rail: "tempo_mpp",
                   external_id: ext,
                   amount_cents: 1_000,
                   status: terminal
                 })

        assert {:error, {:terminal_settlement, ^terminal}} =
                 RailCoordinator.settle_settlement(order1, %{
                   rail: "tempo_mpp",
                   external_id: ext,
                   amount_cents: 1_000
                 })

        assert {:error, _invalid} =
                 Billing.mark_settlement_settled(
                   row,
                   %{external_id: ext, fetched_at: DateTime.utc_now()},
                   actor: @sys
                 )

        assert {:ok, reloaded} =
                 Billing.get_settlement_by_rail_external_id("tempo_mpp", ext, actor: @sys)

        assert reloaded.status == terminal
      end

      # Cancelling a reserved settlement on order2 releases its digest slot
      digest2 = "x402:auth:" <> String.duplicate("8", 40)

      assert {:ok, reserved2} =
               RailCoordinator.reserve_settlement(order2, %{
                 rail: "base_x402",
                 external_id: "base_x402:auth:0x1",
                 credential_digest: digest2,
                 amount_cents: 1_000,
                 status: "reserved"
               })

      assert reserved2.status == "reserved"
      assert RailCoordinator.active_digest?("base_x402", digest2)
      assert {:ok, cancelled2} = RailCoordinator.cancel_settlement(order2, "cancelled")
      assert cancelled2.status == "cancelled"
      refute RailCoordinator.active_digest?("base_x402", digest2)
    end

    test "RailCoordinator.start_stripe_checkout rejects locally expired Stripe Checkout sessions on resume" do
      req_id = Ecto.UUID.generate()
      past = DateTime.add(DateTime.utc_now(), -300, :second)
      sha = Base.encode16(:crypto.hash(:sha256, <<1, 2, 3>>), case: :lower)

      {:ok, order} =
        Factory.prepare_stripe_order(%{
          request_id: req_id,
          lane: :skills,
          offer: "skills-pilot-x402-v1",
          title: "Stripe test expired resume",
          price_cents: 100,
          diagnostic_fee_cents: 0,
          cogs_cap_cents: 2_000,
          material_archive: <<1, 2, 3>>,
          material_sha256: sha,
          material_size: 3,
          stripe_expires_at: past
        })

      {:ok, _bound} =
        Order.attach_stripe_checkout_session(
          order,
          %{
            stripe_checkout_session_id: "cs_test_expired_resume_001",
            stripe_payment_link: "https://checkout.stripe.com/c/pay/cs_test_expired_resume_001",
            payment_reference: "stripe:cs:cs_test_expired_resume_001",
            stripe_expires_at: past
          },
          actor: @sys
        )

      {:ok, cfg} = StripeConfig.get()

      assert {:error, :checkout_session_expired, msg, _hint} =
               RailCoordinator.start_stripe_checkout(
                 :skills,
                 cfg,
                 %{bytes: <<1, 2, 3>>, sha256: sha, size: 3},
                 %{request_id: req_id, title: "Stripe test expired resume"},
                 "https://regents.sh/techtree/track/{ORDER_ID}",
                 "https://regents.sh/techtree/track/{ORDER_ID}"
               )

      assert msg =~ "expired"
    end

    test "StripeSync & StripeRefundWorker sync PaymentSettlement on refund/dispute and emit telemetry cleanly" do
      parent = self()
      handler_id = "billing-telemetry-test-#{System.unique_integer([:positive])}"

      :telemetry.attach_many(
        handler_id,
        [
          [:regents, :techtree, :billing, :refund],
          [:regents, :techtree, :billing, :check_failures],
          [:regents, :techtree, :billing, :overdue_refunds]
        ],
        fn event, meas, meta, _ -> send(parent, {:telemetry_event, event, meas, meta}) end,
        nil
      )

      on_exit(fn -> :telemetry.detach(handler_id) end)

      order = create_stripe_order(:skills, "cs_test_settlement_sync_001", 100)

      {:ok, paid} =
        Order.complete_stripe_order(
          order,
          %{
            payment_reference: "stripe:pi:pi_test_settle_sync_001",
            stripe_checkout_session_id: "cs_test_settlement_sync_001",
            stripe_payment_intent_id: "pi_test_settle_sync_001",
            stripe_charge_id: "ch_test_settle_sync_001",
            stripe_synced_at: DateTime.add(DateTime.utc_now(), -10, :second)
          },
          actor: @sys
        )

      {:ok, _} =
        RailCoordinator.reserve_settlement(paid, %{
          rail: "stripe_checkout",
          external_id: "stripe:pi:pi_test_settle_sync_001",
          credential_digest: "cs_test_settlement_sync_001",
          status: "settled",
          settled_at: paid.paid_at
        })

      # Dispute sets settlement status = "disputed" and emits check_failures telemetry
      stub_stripe(fn conn ->
        case {conn.method, conn.request_path} do
          {"GET", "/v1/disputes/dp_test_settle_001"} ->
            Req.Test.json(conn, %{
              "id" => "dp_test_settle_001",
              "payment_intent" => "pi_test_settle_sync_001",
              "status" => "needs_response"
            })

          {"GET", "/v1/refunds/re_test_settle_001"} ->
            Req.Test.json(conn, %{
              "id" => "re_test_settle_001",
              "payment_intent" => "pi_test_settle_sync_001",
              "amount" => 100,
              "status" => "succeeded"
            })

          {"GET", "/v1/charges/ch_test_settle_sync_001"} ->
            Req.Test.json(conn, %{
              "id" => "ch_test_settle_sync_001",
              "payment_intent" => "pi_test_settle_sync_001",
              "amount_refunded" => 100,
              "refunds" => %{"data" => [%{"id" => "re_test_settle_001"}]}
            })
        end
      end)

      assert {:ok, :created} == StripeSync.sync_dispute("dp_test_settle_001", :created)

      assert_receive {:telemetry_event, [:regents, :techtree, :billing, :check_failures],
                      %{count: 1}, %{check: "stripe_dispute_opened"}}

      {:ok, first_disputed} = Factory.get_x402_skills_order(paid.id)
      first_disputed_at = first_disputed.disputed_at
      assert %DateTime{} = first_disputed_at

      # Watchdog P1-2: duplicate/replayed dispute webhook MUST preserve original
      # disputed_at and MUST NOT double-count stripe_dispute_opened telemetry.
      assert {:ok, :already_disputed} == StripeSync.sync_dispute("dp_test_settle_001", :created)

      refute_receive {:telemetry_event, [:regents, :techtree, :billing, :check_failures], _,
                      %{check: "stripe_dispute_opened"}}

      {:ok, replayed_disputed} = Factory.get_x402_skills_order(paid.id)
      assert replayed_disputed.disputed_at == first_disputed_at

      {:ok, disputed_settlement} = Billing.get_latest_settlement_for_order(paid.id, actor: @sys)
      assert disputed_settlement.status == "disputed"

      # Webhook refund transitions settlement status = "refunded" and emits refund telemetry once
      assert {:ok, :refunded} == StripeSync.sync_refund("re_test_settle_001")

      assert_receive {:telemetry_event, [:regents, :techtree, :billing, :refund],
                      %{amount_cents: 100},
                      %{
                        rail: "stripe_checkout",
                        status: "succeeded",
                        offer: "skills-pilot-x402-v1"
                      }}

      # Watchdog P1-2: subsequent charge.refunded / charge.refund.updated webhooks MUST
      # short-circuit as :already_refunded with zero duplicate refund metrics.
      assert {:ok, :already_refunded} == StripeSync.sync_refund("re_test_settle_001")
      assert {:ok, :already_refunded} == StripeSync.sync_charge_refund("ch_test_settle_sync_001")
      refute_receive {:telemetry_event, [:regents, :techtree, :billing, :refund], _, _}

      {:ok, refunded_settlement} = Billing.get_latest_settlement_for_order(paid.id, actor: @sys)
      assert refunded_settlement.status == "refunded"

      # Re-running StripeRefundWorker after webhook already refunded is a clean idempotent :ok
      assert :ok == StripeRefundWorker.perform(%Oban.Job{args: %{"order_id" => paid.id}})
      refute_receive {:telemetry_event, [:regents, :techtree, :billing, :refund], _, _}

      # Watchdog P1-2: duplicate refund_failed webhooks short-circuit without double emission
      fail_order = create_stripe_order(:skills, "cs_test_fail_dedup_001", 100)

      {:ok, fail_paid} =
        Order.complete_stripe_order(
          fail_order,
          %{
            payment_reference: "stripe:pi:pi_test_fail_dedup_001",
            stripe_checkout_session_id: "cs_test_fail_dedup_001",
            stripe_payment_intent_id: "pi_test_fail_dedup_001",
            stripe_charge_id: "ch_test_fail_dedup_001",
            stripe_synced_at: DateTime.add(DateTime.utc_now(), -10, :second)
          },
          actor: @sys
        )

      {:ok, _cancelled} = Order.cancel_stripe_order_for_refund(fail_paid, %{}, actor: @sys)

      stub_stripe(fn conn ->
        Req.Test.json(conn, %{
          "id" => "re_test_fail_dedup_001",
          "payment_intent" => "pi_test_fail_dedup_001",
          "amount" => 100,
          "status" => "failed"
        })
      end)

      assert {:ok, :refund_failed} == StripeSync.sync_refund("re_test_fail_dedup_001")

      assert_receive {:telemetry_event, [:regents, :techtree, :billing, :refund],
                      %{amount_cents: 100},
                      %{rail: "stripe_checkout", status: "failed", offer: "skills-pilot-x402-v1"}}

      assert {:ok, :already_refund_failed} == StripeSync.sync_refund("re_test_fail_dedup_001")
      refute_receive {:telemetry_event, [:regents, :techtree, :billing, :refund], _, _}

      # StripeSweepWorker ALWAYS emits both crypto and stripe overdue gauges (0 when clear)
      assert :ok == StripeSweepWorker.perform(%Oban.Job{args: %{}})

      assert_receive {:telemetry_event, [:regents, :techtree, :billing, :overdue_refunds],
                      %{count: 0}, %{rail: "crypto"}}

      assert_receive {:telemetry_event, [:regents, :techtree, :billing, :overdue_refunds],
                      %{count: 0}, %{rail: "stripe"}}
    end

    test "StripeRefundWorker propagates DB errors on Stripe 400 instead of cancelling and stranding :refund_submitted" do
      order = create_stripe_order(:skills, "cs_test_400_retry_001", 100)

      {:ok, paid} =
        Order.complete_stripe_order(
          order,
          %{
            payment_reference: "stripe:pi:pi_test_400_retry_001",
            stripe_checkout_session_id: "cs_test_400_retry_001",
            stripe_payment_intent_id: "pi_test_400_retry_001",
            stripe_charge_id: "ch_test_400_retry_001",
            stripe_synced_at: DateTime.add(DateTime.utc_now(), -10, :second)
          },
          actor: @sys
        )

      {:ok, _cancelled} = Order.cancel_stripe_order_for_refund(paid, %{}, actor: @sys)

      # During the Stripe 400 response, simulate a finalize_refund_failed DB error by
      # putting an oversized stripe_refund_reference (>240 chars) on the order so
      # Order.mark_stripe_refund_failed rolls back instead of persisting :refund_failed.
      stub_stripe(fn conn ->
        Repo.query!(
          "UPDATE techtree_app.job_orders SET stripe_refund_reference = repeat('r', 250) WHERE id = $1::uuid",
          [Ecto.UUID.dump!(paid.id)]
        )

        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.send_resp(400, Jason.encode!(%{"error" => %{"message" => "charge expired"}}))
      end)

      assert {:error, _reason} =
               StripeRefundWorker.perform(%Oban.Job{args: %{"order_id" => paid.id}})

      # Once the transient DB error clears, retrying marks :refund_failed and cancels cleanly
      Repo.query!(
        "UPDATE techtree_app.job_orders SET stripe_refund_reference = NULL WHERE id = $1::uuid",
        [Ecto.UUID.dump!(paid.id)]
      )

      stub_stripe(fn conn ->
        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.send_resp(400, Jason.encode!(%{"error" => %{"message" => "charge expired"}}))
      end)

      assert {:cancel, {400, "charge expired"}} ==
               StripeRefundWorker.perform(%Oban.Job{args: %{"order_id" => paid.id}})

      {:ok, failed} = Factory.get_x402_skills_order(paid.id)
      assert failed.refund_state == :refund_failed
    end

    test "WebhookQuarantine.list_pending redacts secrets and discard marks row discarded" do
      body =
        Jason.encode!(%{
          "id" => "evt_q_ops_001",
          "type" => "checkout.session.completed",
          "data" => %{"object" => %{"object" => "checkout.session", "id" => "cs_test_q_ops_001"}}
        })

      sig = "t=#{System.os_time(:second)},v1=" <> String.duplicate("c", 64)

      assert {:ok, :stored} ==
               WebhookQuarantine.quarantine("techtree_stripe", body, [sig],
                 reason: "invalid_signature"
               )

      [row] = WebhookQuarantine.list_pending(limit: 10)
      assert row.event_id == "evt_q_ops_001"
      assert row.event_type == "checkout.session.completed"
      assert row.error_reason == "invalid_signature"
      refute Map.has_key?(row, :body)
      refute Map.has_key?(row, :signature_header)

      assert :ok == WebhookQuarantine.discard(row.id, "operator_verified_noise")
      assert WebhookQuarantine.pending_count() == 0
      assert :not_found == WebhookQuarantine.discard(row.id)
    end

    test "RegentsWeb.Telemetry exports Techtree billing Prometheus series and health gauges" do
      assert :ok == RegentsWeb.Telemetry.techtree_billing_health()

      :telemetry.execute(
        [:regents, :techtree, :billing, :settled],
        %{amount_cents: 1_000},
        %{rail: "tempo_mpp", lane: :environments, offer: "environments-uplift-v1"}
      )

      :telemetry.execute(
        [:regents, :techtree, :billing, :refund],
        %{amount_cents: 100},
        %{rail: "stripe_checkout", status: "succeeded", offer: "skills-pilot-x402-v1"}
      )

      :telemetry.execute(
        [:regents, :techtree, :billing, :check_failures],
        %{count: 1},
        %{check: "stripe_session_mismatch"}
      )

      scraped = RegentsWeb.Telemetry.scrape()
      assert scraped =~ "regents_techtree_billing_settled_total"
      assert scraped =~ "regents_techtree_billing_settled_cents_total"
      assert scraped =~ "regents_techtree_billing_refund_total"
      assert scraped =~ "regents_techtree_billing_check_failures_total"
      assert scraped =~ "health_techtree_webhook_quarantine_pending"
      assert scraped =~ "health_techtree_overdue_refunds_count"
    end
  end

  describe "Phase 3 — Stripe MPP (method=\"stripe\" Shared Payment Tokens)" do
    test "StripeConfig.mpp_config/0 fails closed without network_id and parses options when set" do
      assert :error == StripeConfig.mpp_config()
      refute StripeConfig.mpp_enabled?()

      Application.put_env(:regents, :techtree_stripe,
        secret_key: @test_secret,
        webhook_secret: @test_whsec,
        return_origins: @test_origins,
        network_id: "bad network with spaces!"
      )

      assert :error == StripeConfig.mpp_config()

      Application.put_env(:regents, :techtree_stripe,
        secret_key: @test_secret,
        webhook_secret: @test_whsec,
        return_origins: @test_origins,
        network_id: "internal_techtree_net",
        payment_method_types: ["card", "link", "bogus_pm"],
        spt_api_version: "2026-09-30.preview"
      )

      assert {:ok, mpp_cfg} = StripeConfig.mpp_config()
      assert StripeConfig.mpp_enabled?()
      assert mpp_cfg.network_id == "internal_techtree_net"
      assert mpp_cfg.payment_method_types == ["card", "link"]
      assert mpp_cfg.spt_api_version == "2026-09-30.preview"
      assert mpp_cfg.livemode == false
    end

    test "Stripe.create_spt_payment_intent/1 encodes SPT params, preview version, scrubs secrets, and omits COGS" do
      parent = self()

      stub_stripe(fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        send(parent, {:spt_req, conn.method, conn.request_path, conn.req_headers, body})

        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.send_resp(
          200,
          Jason.encode!(%{
            "id" => "pi_test_spt_001",
            "status" => "succeeded",
            "livemode" => false,
            "currency" => "usd",
            "amount" => 100,
            "amount_received" => 100,
            "latest_charge" => "ch_test_spt_001"
          })
        )
      end)

      assert Stripe.valid_spt?("spt_test_1234567890abcdef")
      refute Stripe.valid_spt?("pm_card_visa")

      refute String.contains?(
               Stripe.scrub("failed for spt_test_secret12345", nil),
               "spt_test_secret12345"
             )

      assert {:error, {400, _}} =
               Stripe.create_spt_payment_intent(%{
                 order_id: Ecto.UUID.generate(),
                 offer: "skills-pilot-x402-v1",
                 lane: :skills,
                 amount_cents: 100,
                 material_sha256: String.duplicate("a", 64),
                 description: "Techtree Skill Uplift",
                 spt: "not_an_spt"
               })

      assert {:ok, %{"id" => "pi_test_spt_001"}} =
               Stripe.create_spt_payment_intent(%{
                 order_id: "00000000-0000-4000-8000-000000000001",
                 offer: "skills-pilot-x402-v1",
                 lane: :skills,
                 amount_cents: 100,
                 material_sha256: String.duplicate("a", 64),
                 description: "Techtree Skill Uplift",
                 spt: "spt_test_1234567890abcdef",
                 payment_method_types: ["card"],
                 challenge_id: "mpp_ch_123",
                 external_id: "agent-run-42"
               })

      assert_receive {:spt_req, "POST", "/v1/payment_intents", headers, body}
      headers_map = Map.new(headers)
      assert headers_map["stripe-version"] == "2026-09-30.preview"
      assert headers_map["idempotency-key"] =~ "techtree-spt-00000000-0000-4000-8000-000000000001"

      decoded = URI.decode_query(body)
      assert decoded["amount"] == "100"
      assert decoded["currency"] == "usd"
      assert decoded["confirm"] == "true"
      assert decoded["payment_method_types[0]"] == "card"

      assert decoded["payment_method_data[shared_payment_granted_token]"] ==
               "spt_test_1234567890abcdef"

      assert decoded["metadata[machine_payment]"] == "true"
      assert decoded["metadata[mpp_challenge_id]"] == "mpp_ch_123"
      assert decoded["metadata[external_id]"] == "agent-run-42"
      refute Map.has_key?(decoded, "metadata[cogs_cap_cents]")
      refute Map.has_key?(decoded, "metadata[cogs_limit_cents]")
    end

    test "PaymentRails builds and verifies HMAC-bound method=\"stripe\" MPP challenges and Payment-Receipt" do
      alias Regents.Techtree.Factory.PaymentRails

      secret = "test-mpp-secret-key"
      sha = String.duplicate("d", 64)
      stripe_mpp = %{network_id: "internal_net_1", payment_method_types: ["card"]}

      [ch] =
        PaymentRails.build_mpp_challenges(nil, secret,
          price_cents: 1_000,
          description: "Techtree Environment Uplift",
          methods: ["stripe"],
          stripe_mpp: stripe_mpp,
          material_sha256: sha
        )

      assert ch.method == "stripe"
      assert ch.intent == "charge"
      assert ch.request["amount"] == "1000"
      assert ch.request["currency"] == "usd"
      assert ch.request["decimals"] == 2
      assert ch.request["methodDetails"]["networkId"] == "internal_net_1"
      assert ch.request["methodDetails"]["metadata"]["material_sha256"] == sha
      assert ch.header =~ ~s(method="stripe")

      cred_token =
        %{
          "challenge" => %{
            "id" => ch.id,
            "method" => "stripe",
            "intent" => "charge",
            "expires" => ch.expires,
            "request" => ch.request_b64
          },
          "payload" => %{"spt" => "spt_test_abcdef1234567890", "externalId" => "ext-9"}
        }
        |> Jason.encode!()
        |> Base.url_encode64(padding: false)

      assert {:ok, verified} =
               PaymentRails.decode_and_verify_mpp_credential(cred_token, nil, secret,
                 price_cents: 1_000,
                 stripe_mpp: stripe_mpp
               )

      assert verified.payload_type == :spt
      assert verified.spt == "spt_test_abcdef1234567890"
      assert verified.external_id == "ext-9"
      assert verified.challenge_material_sha256 == sha

      # Fail closed if stripe_mpp config is absent or network_id mismatches
      assert {:error, _} =
               PaymentRails.decode_and_verify_mpp_credential(cred_token, nil, secret,
                 price_cents: 1_000,
                 stripe_mpp: nil
               )

      assert {:error, _} =
               PaymentRails.decode_and_verify_mpp_credential(cred_token, nil, secret,
                 price_cents: 1_000,
                 stripe_mpp: %{network_id: "other_net"}
               )

      # Payment-Receipt encoding for method="stripe"
      receipt_b64 =
        PaymentRails.encode_payment_receipt(%{
          method: "stripe",
          reference: "pi_test_999",
          amount: "1000",
          challenge_id: ch.id,
          external_id: "ext-9"
        })

      receipt = receipt_b64 |> Base.url_decode64!(padding: false) |> Jason.decode!()
      assert receipt["status"] == "success"
      assert receipt["method"] == "stripe"
      assert receipt["reference"] == "pi_test_999"
      assert receipt["currency"] == "usd"
      assert receipt["amount"] == "1000"
      assert receipt["externalId"] == "ext-9"
    end

    test "StripeRefundWorker refunds an SPT-settled order and StripeReconcileWorker safely skips spt: orders" do
      {:ok, order} =
        Factory.prepare_stripe_order(%{
          lane: :skills,
          offer: "skills-pilot-x402-v1",
          title: "Stripe test spt refund",
          price_cents: 100,
          diagnostic_fee_cents: 0,
          cogs_cap_cents: 2_500,
          material_archive: <<1, 2, 3>>,
          material_sha256: String.duplicate("e", 64),
          material_size: 3,
          stripe_expires_at: DateTime.add(DateTime.utc_now(), 1_800, :second)
        })

      {:ok, paid} =
        Order.complete_stripe_order(
          order,
          %{
            payment_reference: "stripe:pi:pi_test_spt_ref_1",
            stripe_checkout_session_id: "spt:pi_test_spt_ref_1",
            stripe_payment_intent_id: "pi_test_spt_ref_1",
            stripe_charge_id: "ch_test_spt_ref_1",
            stripe_synced_at: DateTime.utc_now()
          },
          actor: @sys
        )

      assert RailCoordinator.resolve_rail_string(paid) == "stripe_mpp"
      serialized = RailCoordinator.serialize_payment(paid)
      assert serialized.rail == "stripe_mpp"
      assert serialized.stripe_checkout_session_id == nil
      assert serialized.stripe_payment_intent_id == "pi_test_spt_ref_1"

      # Reconcile worker must NOT call Stripe Checkout Sessions API for spt: orders
      stub_stripe(fn _conn ->
        flunk("StripeReconcileWorker should not call Stripe for spt: orders")
      end)

      assert :ok == StripeReconcileWorker.perform(%Oban.Job{args: %{"order_id" => paid.id}})

      # Now close as failed (100% refund due) and verify StripeRefundWorker refunds pi_test_spt_ref_1
      {:ok, failed} =
        Factory.fail_order(
          paid,
          %{external_job_id: "job-spt-fail-1"},
          actor: @sys
        )

      assert failed.refund_cents == 100
      assert failed.refund_state == :refund_due

      stub_stripe(fn conn ->
        assert conn.request_path == "/v1/refunds"
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        decoded = URI.decode_query(body)
        assert decoded["payment_intent"] == "pi_test_spt_ref_1"
        assert decoded["amount"] == "100"

        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.send_resp(
          200,
          Jason.encode!(%{"id" => "re_test_spt_001", "status" => "succeeded"})
        )
      end)

      assert :ok == StripeRefundWorker.perform(%Oban.Job{args: %{"order_id" => failed.id}})
      {:ok, refunded} = Factory.get_bridge_order(failed.id, actor: @sys)
      assert refunded.refund_state == :refunded
      assert refunded.stripe_refund_reference == "re_test_spt_001"
      assert %DateTime{} = refunded.refunded_at
    end
  end

  # --- Helpers ---

  defp configure_test_stripe do
    Application.put_env(:regents, :techtree_stripe,
      secret_key: @test_secret,
      webhook_secret: @test_whsec,
      return_origins: @test_origins
    )
  end

  defp stub_stripe(plug_fun) when is_function(plug_fun, 1) do
    Application.put_env(:regents, Stripe, req_options: [plug: plug_fun])
  end

  defp create_stripe_order(lane, session_id, price_cents, overrides \\ []) do
    offer = if lane == :environments, do: "environments-uplift-v1", else: "skills-pilot-x402-v1"

    expires_at =
      Keyword.get(overrides, :stripe_expires_at, DateTime.add(DateTime.utc_now(), 1_800, :second))

    {:ok, order} =
      Factory.prepare_stripe_order(%{
        lane: lane,
        offer: offer,
        title: "Stripe test #{lane}",
        price_cents: price_cents,
        diagnostic_fee_cents: 0,
        cogs_cap_cents: 2_500,
        material_archive: <<1, 2, 3>>,
        material_sha256: String.duplicate("b", 64),
        material_size: 3,
        stripe_expires_at: expires_at
      })

    {:ok, bound} =
      Order.attach_stripe_checkout_session(
        order,
        %{
          stripe_checkout_session_id: session_id,
          stripe_payment_link: "https://checkout.stripe.com/c/pay/#{session_id}",
          payment_reference: "stripe:cs:" <> session_id,
          stripe_expires_at: expires_at
        },
        actor: @sys
      )

    bound
  end

  defp cleanup_billing_rows do
    Repo.query!(
      "TRUNCATE techtree_app.payment_settlements, techtree_app.stripe_events, techtree_app.webhook_quarantine CASCADE"
    )

    Repo.query!("DELETE FROM techtree_app.job_orders WHERE title LIKE 'Stripe test %'")
  end

  defp restore_env(key, nil), do: Application.delete_env(:regents, key)
  defp restore_env(key, val), do: Application.put_env(:regents, key, val)
end
