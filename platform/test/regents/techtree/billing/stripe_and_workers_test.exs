defmodule Regents.Techtree.Billing.StripeAndWorkersTest do
  use ExUnit.Case, async: false

  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Repo
  alias Regents.Techtree.Billing.{
    Notice,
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
      assert {:ok, :ignored} == Notice.record(%{"id" => "evt_x", "type" => "customer.created", "data" => %{"object" => %{}}})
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
      assert {:ok, :stored} == WebhookQuarantine.quarantine("techtree_stripe", raw, [sig_with_new], now: now)
      assert {:ok, :duplicate} == WebhookQuarantine.quarantine("techtree_stripe", raw, [sig_with_new], now: now)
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
      unactionable = Jason.encode!(%{"id" => "evt_bad", "type" => "ping", "data" => %{"object" => %{}}})
      sig_unact = "t=#{now},v1=#{Notice.signature(unactionable, now, new_secret)}"
      assert {:ok, :ignored} == WebhookQuarantine.quarantine("techtree_stripe", unactionable, [sig_unact], now: now)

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
    expires_at = Keyword.get(overrides, :stripe_expires_at, DateTime.add(DateTime.utc_now(), 1_800, :second))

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
    Repo.query!("TRUNCATE techtree_app.payment_settlements, techtree_app.stripe_events, techtree_app.webhook_quarantine CASCADE")
    Repo.query!("DELETE FROM techtree_app.job_orders WHERE title LIKE 'Stripe test %'")
  end

  defp restore_env(key, nil), do: Application.delete_env(:regents, key)
  defp restore_env(key, val), do: Application.put_env(:regents, key, val)
end
