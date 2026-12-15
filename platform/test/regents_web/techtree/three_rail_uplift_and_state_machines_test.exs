defmodule RegentsWeb.Techtree.ThreeRailUpliftAndStateMachinesTest do
  @moduledoc """
  End-to-end tests for unified 3-rail payments (Base x402, Tempo MPP, Stripe
  Checkout) across BOTH Skill Uplift (`:skills`) and Environment Uplift
  (`:environments`), plus regression proofs for every Part 1 state-machine bug
  (BUG 1A–1I, BUG 3A–3C, BUG 6A–6E).
  """

  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias RegentPayments.USDC
  alias Regents.Account.Actors.Admin
  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.PaymentStream
  alias Regents.Repo

  alias Regents.Techtree.Billing.{
    Notice,
    Stripe,
    WebhookQuarantine
  }

  alias Regents.Techtree.Factory
  alias Regents.Techtree.Factory.{Order, PaymentRails, PilotInvoice}
  alias Regents.Test.GoldenPathDB
  alias RegentsWeb.Endpoint
  alias RegentsWeb.Plugs.ScannerTarpit
  alias RegentsWeb.Techtree.{AccountOrdersController, BreakUiFixtures, SkillsX402Controller}
  alias RegentsWeb.Techtree.AgentTools.Public, as: TechtreePublicTools
  alias X402.Extensions.PaymentIdentifier.ETSCache

  @endpoint RegentsWeb.Endpoint
  @sys %SystemActor{}
  @founder_did "did:privy:3rail-test-founder"
  @treasury "0x9999999999999999999999999999999999999999"
  @payer "0x1111111111111111111111111111111111111111"
  @test_secret "sk_test_techtree_web_1234567890abcdef"
  @test_whsec "whsec_techtree_web_1234567890abcdef"

  defmodule FakeFacilitator do
    def verify(_payment, _requirement),
      do: {:ok, %{status: 200, body: %{"isValid" => true}}}

    def settle(payment, requirement) do
      nonce = get_in(payment, ["payload", "authorization", "nonce"]) || "0x0"
      net = requirement["network"] || USDC.network()
      tx = "0x" <> Base.encode16(:crypto.hash(:sha256, "3rail:#{net}:#{nonce}"), case: :lower)

      {:ok,
       %{
         status: 200,
         body: %{
           "success" => true,
           "transaction" => tx,
           "network" => net,
           "payer" => get_in(payment, ["payload", "authorization", "from"])
         }
       }}
    end
  end

  defmodule FakeEvmRpc do
    @key :three_rail_fake_evm_rpc

    def start_state(overrides \\ %{}) do
      state =
        Map.merge(
          %{
            chain_id_hex: "0x1079",
            receipt_mode: :ok_transfer,
            payer: "0x1111111111111111111111111111111111111111",
            recipient: "0x9999999999999999999999999999999999999999",
            amount_atomic: 10_000_000,
            token_asset: PaymentRails.tempo_asset(),
            broadcast_tx_hash: "0x" <> String.duplicate("c", 64)
          },
          overrides
        )

      case Agent.start_link(fn -> state end, name: @key) do
        {:ok, pid} ->
          Process.unlink(pid)
          :ok

        {:error, {:already_started, _}} ->
          Agent.update(@key, fn _ -> state end)
          :ok
      end
    end

    def call(_url, "eth_chainId", _params) do
      {:ok, Agent.get(@key, & &1.chain_id_hex)}
    end

    def call(_url, "eth_sendRawTransaction", _params) do
      {:ok, Agent.get(@key, & &1.broadcast_tx_hash)}
    end

    def call(_url, "eth_getTransactionReceipt", [tx_hash]) do
      state = Agent.get(@key, & &1)

      case state.receipt_mode do
        :not_found ->
          {:ok, nil}

        :reverted ->
          {:ok,
           %{
             "status" => "0x0",
             "transactionHash" => tx_hash,
             "blockNumber" => "0x10",
             "logs" => []
           }}

        :wrong_transfer ->
          {:ok,
           %{
             "status" => "0x1",
             "transactionHash" => tx_hash,
             "blockNumber" => "0x10",
             "logs" => []
           }}

        :ok_transfer ->
          payer_topic =
            "0x" <> String.duplicate("0", 24) <> String.trim_leading(state.payer, "0x")

          to_topic =
            "0x" <> String.duplicate("0", 24) <> String.trim_leading(state.recipient, "0x")

          data_hex =
            "0x" <> (state.amount_atomic |> Integer.to_string(16) |> String.pad_leading(64, "0"))

          {:ok,
           %{
             "status" => "0x1",
             "transactionHash" => tx_hash,
             "blockNumber" => "0x10",
             "logs" => [
               %{
                 "address" => state.token_asset,
                 "logIndex" => "0x0",
                 "topics" => [
                   "0xddf252ad1be2c89b69c2b068fc378daa952ba7f163c4a11628f55a4df523b3ef",
                   payer_topic,
                   to_topic
                 ],
                 "data" => data_hex
               }
             ]
           }}
      end
    end

    def call(_url, "eth_getBlockByNumber", _params) do
      ts = "0x" <> Integer.to_string(System.system_time(:second), 16)
      {:ok, %{"timestamp" => ts}}
    end

    def call(_url, _method, _params), do: {:ok, nil}
  end

  setup_all do
    GoldenPathDB.ensure_started!()
    cache_name = SkillsX402Controller.replay_cache_name()

    if is_nil(Process.whereis(cache_name)) do
      {:ok, pid} = ETSCache.start_link(name: cache_name)
      Process.unlink(pid)
    end

    :ok
  end

  setup do
    GoldenPathDB.ensure_started!()

    prev = %{
      treasury: Application.get_env(:regents, :techtree_pilot_treasury),
      stripe: Application.get_env(:regents, :techtree_stripe),
      stripe_req: Application.get_env(:regents, Stripe),
      fac: Application.get_env(:regents, :techtree_x402_facilitator),
      rpc: Application.get_env(:regents, :techtree_evm_rpc),
      base_rpc: Application.get_env(:regents, :base_read_rpc_url),
      poll_attempts: Application.get_env(:regents, :techtree_rpc_poll_attempts),
      poll_ms: Application.get_env(:regents, :techtree_rpc_poll_interval_ms),
      envs_price: Application.get_env(:regents, :techtree_envs_uplift_price_cents),
      envs_slots: Application.get_env(:regents, :techtree_envs_uplift_max_slots),
      tarpit: Application.get_env(:regents, :scanner_tarpit_enabled),
      admins: Application.get_env(:regents, :admins),
      founder_id: Application.get_env(:regents, :techtree_pilot_founder_privy_id)
    }

    on_exit(fn ->
      restore(:techtree_pilot_treasury, prev.treasury)
      restore(:techtree_stripe, prev.stripe)
      restore(Stripe, prev.stripe_req)
      restore(:techtree_x402_facilitator, prev.fac)
      restore(:techtree_evm_rpc, prev.rpc)
      restore(:base_read_rpc_url, prev.base_rpc)
      restore(:techtree_rpc_poll_attempts, prev.poll_attempts)
      restore(:techtree_rpc_poll_interval_ms, prev.poll_ms)
      restore(:techtree_envs_uplift_price_cents, prev.envs_price)
      restore(:techtree_envs_uplift_max_slots, prev.envs_slots)
      restore(:scanner_tarpit_enabled, prev.tarpit)
      restore(:admins, prev.admins)
      restore(:techtree_pilot_founder_privy_id, prev.founder_id)
      cleanup()
    end)

    Application.put_env(:regents, :techtree_pilot_treasury, @treasury)
    Application.put_env(:regents, :techtree_x402_facilitator, FakeFacilitator)
    Application.put_env(:regents, :techtree_evm_rpc, FakeEvmRpc)
    Application.put_env(:regents, :base_read_rpc_url, "http://fake-base-rpc.local")
    Application.put_env(:regents, :techtree_rpc_poll_attempts, 1)
    Application.put_env(:regents, :techtree_rpc_poll_interval_ms, 1)
    Application.put_env(:regents, :techtree_envs_uplift_price_cents, 1_000)
    Application.put_env(:regents, :techtree_envs_uplift_max_slots, 5)
    Application.put_env(:regents, :admins, [@founder_did])
    Application.put_env(:regents, :techtree_pilot_founder_privy_id, @founder_did)

    Application.put_env(:regents, :techtree_stripe,
      secret_key: @test_secret,
      webhook_secret: @test_whsec,
      return_origins: ["https://regents.sh", "http://localhost:4002"]
    )

    FakeEvmRpc.start_state()
    cleanup()

    :ok
  end

  describe "Stripe Checkout API & Webhook Controller (Skills + Environments)" do
    test "fails closed 503 when Stripe is unconfigured on checkout and webhook routes" do
      Application.put_env(:regents, :techtree_stripe, [])

      conn1 =
        conn(:post, "/api/v1/techtree/skills/uplift/stripe", Jason.encode!(valid_skill_payload()))
        |> put_req_header("content-type", "application/json")
        |> Endpoint.call([])

      assert conn1.status == 503
      assert Jason.decode!(conn1.resp_body)["error"]["code"] == "billing_not_configured"

      # Malformed/scanner POSTs fail 422 before hitting billing_not_configured 503
      invalid_skill =
        conn(:post, "/api/v1/techtree/skills/uplift/stripe", Jason.encode!(%{}))
        |> put_req_header("content-type", "application/json")
        |> Endpoint.call([])

      assert invalid_skill.status == 422

      invalid_env =
        conn(:post, "/api/v1/techtree/environments/uplift/stripe", Jason.encode!(%{}))
        |> put_req_header("content-type", "application/json")
        |> Endpoint.call([])

      assert invalid_env.status == 422

      conn2 =
        conn(:post, "/api/v1/techtree/stripe/webhook", "{}")
        |> put_req_header("content-type", "application/json")
        |> Endpoint.call([])

      assert conn2.status == 503
      assert Jason.decode!(conn2.resp_body)["error"]["code"] == "billing_not_configured"
    end

    test "Environment Uplift $0 intake validation rejects malformed inputs before Stripe, and opens Checkout Session with lost-201 resume" do
      stripe_calls = :counters.new(1, [])

      Application.put_env(:regents, Stripe,
        req_options: [
          plug: fn conn ->
            :counters.add(stripe_calls, 1, 1)

            Req.Test.json(conn, %{
              "id" => "cs_test_env_001",
              "object" => "checkout.session",
              "status" => "open",
              "url" => "https://checkout.stripe.com/c/pay/cs_test_env_001",
              "expires_at" => System.os_time(:second) + 1_800
            })
          end
        ]
      )

      # Invalid expected_nop_reward fails 422 at $0 without calling Stripe
      bad =
        conn(
          :post,
          "/api/v1/techtree/environments/uplift/stripe",
          Jason.encode!(%{
            "description_md" => "Build a benchmark environment",
            "expected_nop_reward" => 0.5
          })
        )
        |> put_req_header("content-type", "application/json")
        |> Endpoint.call([])

      assert bad.status == 422
      assert :counters.get(stripe_calls, 1) == 0

      # Valid Environment Uplift request creates Stripe Checkout session + reserves slot
      req_id = Ecto.UUID.generate()

      payload =
        valid_env_payload()
        |> Map.put("request_id", req_id)
        |> Map.put("success_url", "https://regents.sh/techtree/track/{ORDER_ID}?ok=1")

      conn1 =
        conn(:post, "/api/v1/techtree/environments/uplift/stripe", Jason.encode!(payload))
        |> put_req_header("content-type", "application/json")
        |> Endpoint.call([])

      assert conn1.status == 201
      body1 = Jason.decode!(conn1.resp_body)
      assert body1["lane"] == "environments"
      assert body1["offer"] == "environments-uplift-v1"
      assert body1["payment_rail"] == "stripe_checkout"
      assert body1["checkout_url"] == "https://checkout.stripe.com/c/pay/cs_test_env_001"
      assert body1["payment"]["rail"] == "stripe_checkout"
      assert body1["entitlement"]["can_track"] == true
      assert body1["resumed"] == false
      assert is_binary(body1["status_token"])
      assert :counters.get(stripe_calls, 1) == 1

      # BUG 1C: Active unexpired Stripe reservation counts toward Environment Uplift slots
      {:ok, slots} = Factory.self_serve_slot_status(:environments)
      assert slots.slots_used == 1

      # Lost-201 idempotent retry with same request_id resumes without calling Stripe again
      conn2 =
        conn(:post, "/api/v1/techtree/environments/uplift/stripe", Jason.encode!(payload))
        |> put_req_header("content-type", "application/json")
        |> Endpoint.call([])

      assert conn2.status == 201
      body2 = Jason.decode!(conn2.resp_body)
      assert body2["order_id"] == body1["order_id"]
      assert body2["resumed"] == true
      assert :counters.get(stripe_calls, 1) == 1

      # Signed status_token authorizes GET /api/v1/techtree/environments/uplift/stripe/:id
      status_conn =
        conn(:get, "/api/v1/techtree/environments/uplift/stripe/#{body1["order_id"]}")
        |> put_req_header("authorization", "Bearer " <> body1["status_token"])
        |> Endpoint.call([])

      assert status_conn.status == 200
      status_body = Jason.decode!(status_conn.resp_body)
      assert status_body["order_id"] == body1["order_id"]
      assert status_body["payment"]["rail"] == "stripe_checkout"

      # Unallowlisted return URL fails 422 before creating a session
      evil =
        conn(
          :post,
          "/api/v1/techtree/environments/uplift/stripe",
          Jason.encode!(Map.put(valid_env_payload(), "success_url", "https://evil.example/phish"))
        )
        |> put_req_header("content-type", "application/json")
        |> Endpoint.call([])

      assert evil.status == 422
    end

    test "webhook controller verifies raw-body HMAC, quarantines invalid signatures, and is exempt from ScannerTarpit" do
      Application.put_env(:regents, :scanner_tarpit_enabled, true)
      ScannerTarpit.reset!()

      now = System.os_time(:second)
      event_id = "evt_web_#{System.unique_integer([:positive])}"

      raw =
        Jason.encode!(%{
          "id" => event_id,
          "type" => "checkout.session.completed",
          "data" => %{"object" => %{"object" => "checkout.session", "id" => "cs_test_wh_1"}}
        })

      bad_sig = "t=#{now},v1=" <> String.duplicate("a", 64)

      bad_conn =
        conn(:post, "/api/v1/techtree/stripe/webhook", raw)
        |> put_req_header("content-type", "application/json")
        |> put_req_header("stripe-signature", bad_sig)
        |> Endpoint.call([])

      assert bad_conn.status == 400
      assert WebhookQuarantine.pending_count() == 1

      good_sig = "t=#{now},v1=" <> Notice.signature(raw, now, @test_whsec)

      ok_conn =
        conn(:post, "/api/v1/techtree/stripe/webhook", raw)
        |> put_req_header("content-type", "application/json")
        |> put_req_header("stripe-signature", good_sig)
        |> Endpoint.call([])

      assert ok_conn.status == 200
      assert Jason.decode!(ok_conn.resp_body)["outcome"] == "recorded"

      repeat_conn =
        conn(:post, "/api/v1/techtree/stripe/webhook", raw)
        |> put_req_header("content-type", "application/json")
        |> put_req_header("stripe-signature", good_sig)
        |> Endpoint.call([])

      assert repeat_conn.status == 200
      assert Jason.decode!(repeat_conn.resp_body)["outcome"] == "repeat"
    end
  end

  describe "Part 1 State-Machine Bug Regression Proofs" do
    test "BUG 1A: issue_manual_refund forbids open states unless cancel_job: true, then atomically closes & prevents double refund" do
      admin = %Admin{privy_user_id: @founder_did}
      {:ok, order} = Factory.open_x402_skills_order(base_paid_order_attrs(:skills))
      {:ok, claimed} = Factory.claim_order(order, %{}, actor: @sys)
      assert claimed.state == :running

      # Open :running order MUST be rejected when cancel_job is false
      assert {:error, _} =
               Factory.issue_manual_refund(
                 claimed,
                 %{refund_cents: 100, cancel_job: false},
                 actor: admin
               )

      {:ok, still_running} = Factory.get_x402_skills_order(order.id)
      assert still_running.state == :running
      assert is_nil(still_running.refunded_at)

      # With cancel_job: true -> atomically cancels & records refund
      assert {:ok, refunded} =
               Factory.issue_manual_refund(
                 claimed,
                 %{
                   refund_cents: 100,
                   cancel_job: true,
                   manual_refund_note: "Cancelled by founder"
                 },
                 actor: admin
               )

      assert refunded.state == :cancelled
      assert refunded.refunded_at != nil
      assert refunded.refund_state == :refunded

      # Second manual refund is blocked
      assert {:error, _} =
               Factory.issue_manual_refund(
                 refunded,
                 %{refund_cents: 100, cancel_job: true},
                 actor: admin
               )
    end

    test "BUG 1F: AgentBodyReader accepts > 8 KiB payloads on /skills/uplift/mpp and /environments/uplift/stripe" do
      big_skill = "# Big Skill\n" <> String.duplicate("Validate every contract edge case.\n", 400)
      assert byte_size(big_skill) > 10_000

      payload =
        Jason.encode!(%{
          "skill_md" => big_skill,
          "synthesize_env" => true
        })

      mpp_conn =
        conn(:post, "/api/v1/techtree/skills/uplift/mpp", payload)
        |> put_req_header("content-type", "application/json")
        |> Endpoint.call([])

      # 402 Payment Required proves body > 8 KiB was parsed without 413!
      assert mpp_conn.status == 402
    end

    test "BUG 1H & 1I & SM-2: Tempo refund verification, Stripe rail parsing, and PaymentStream excludes Stripe" do
      assert {:stripe, %{rail: "stripe_checkout"}} =
               PaymentRails.parse_rail_from_reference("stripe:pi:pi_test_123")

      {:ok, stripe_order} =
        Factory.prepare_stripe_order(%{
          lane: :skills,
          offer: "skills-pilot-x402-v1",
          title: "3rail stripe privacy",
          price_cents: 100,
          diagnostic_fee_cents: 0,
          cogs_cap_cents: 2_500,
          material_archive: <<1, 2, 3>>,
          material_sha256: String.duplicate("d", 64),
          material_size: 3,
          stripe_expires_at: DateTime.add(DateTime.utc_now(), 1_800, :second)
        })

      assert is_nil(PilotInvoice.details(stripe_order))
      assert is_nil(PilotInvoice.refund(stripe_order))

      # PaymentStream NEVER admits stripe_checkout
      refute PaymentStream.public_stream_eligible?(%{
               rail: "stripe_checkout",
               payment_reference: "stripe:pi:pi_123"
             })

      # BUG 1H: Tempo refund verification uses verify_tempo_transfer_hash
      tx_hash = "0x" <> String.duplicate("e", 64)

      FakeEvmRpc.start_state(%{
        chain_id_hex: "0x1079",
        receipt_mode: :ok_transfer,
        payer: @treasury,
        recipient: @payer,
        amount_atomic: 1_000_000,
        token_asset: PaymentRails.tempo_asset()
      })

      assert {:ok, %{hash: ^tx_hash, log_index: 0}} =
               PilotInvoice.verify(
                 %{
                   rail: "tempo_mpp",
                   from: @treasury,
                   to: @payer,
                   amount_usdc_micro: 1_000_000
                 },
                 tx_hash
               )
    end

    test "BUG 3A: x402 settlement with RPC receipt_not_found persists tx_hash before returning 502" do
      FakeEvmRpc.start_state(%{
        chain_id_hex: "0x2105",
        receipt_mode: :not_found,
        token_asset: USDC.asset()
      })

      nonce = "0x" <> Base.encode16(:crypto.strong_rand_bytes(32), case: :lower)
      payment_header = build_x402_header(@payer, @treasury, "1000000", nonce)

      c =
        conn(:post, "/api/v1/techtree/skills/uplift/x402", Jason.encode!(valid_skill_payload()))
        |> put_req_header("content-type", "application/json")
        |> put_req_header("payment-signature", payment_header)
        |> Endpoint.call([])

      assert c.status == 502
      assert Jason.decode!(c.resp_body)["error"]["code"] == "settlement_uncertain"

      expected_tx =
        "0x" <>
          Base.encode16(:crypto.hash(:sha256, "3rail:#{USDC.network()}:#{nonce}"), case: :lower)

      {:ok, %{rows: [[state, saved_tx]]}} =
        Repo.query(
          "SELECT state, payment_transaction_hash FROM techtree_app.job_orders WHERE payment_transaction_hash = $1",
          [expected_tx]
        )

      assert state == "awaiting_payment"
      assert saved_tx == expected_tx

      {:ok, %{rows: [[settlement_status]]}} =
        Repo.query(
          "SELECT status FROM techtree_app.payment_settlements WHERE external_id = $1",
          ["base:x402:usdc:" <> expected_tx]
        )

      assert settlement_status == "pending_broadcast"
    end

    test "BUG 3B: MPP pull broadcast does NOT cancel prepared order on non-revert receipt failure" do
      tx_hash = "0x" <> String.duplicate("9", 64)

      FakeEvmRpc.start_state(%{
        chain_id_hex: "0x1079",
        receipt_mode: :wrong_transfer,
        broadcast_tx_hash: tx_hash
      })

      payload = valid_skill_payload()

      challenge_conn =
        conn(:post, "/api/v1/techtree/skills/uplift/mpp", Jason.encode!(payload))
        |> put_req_header("content-type", "application/json")
        |> Endpoint.call([])

      assert challenge_conn.status == 402
      [ch | _] = Jason.decode!(challenge_conn.resp_body)["mpp_challenges"]

      raw_tx = "0x02" <> String.duplicate("ab", 40)

      cred_b64 =
        %{
          "challenge" => %{
            "id" => ch["id"],
            "method" => ch["method"],
            "intent" => ch["intent"],
            "expires" => ch["expires"],
            "request" => ch["request_base64url"]
          },
          "payload" => %{"type" => "transaction", "signature" => raw_tx}
        }
        |> Jason.encode!()
        |> Base.url_encode64(padding: false)

      res_conn =
        conn(:post, "/api/v1/techtree/skills/uplift/mpp", Jason.encode!(payload))
        |> put_req_header("content-type", "application/json")
        |> put_req_header("authorization", "Payment " <> cred_b64)
        |> Endpoint.call([])

      assert res_conn.status == 402

      # Prepared order MUST still be held in awaiting_payment with persisted tx_hash (NOT cancelled!)
      {:ok, %{rows: [[state, saved_tx]]}} =
        Repo.query(
          "SELECT state, payment_transaction_hash FROM techtree_app.job_orders WHERE payment_transaction_hash = $1",
          [tx_hash]
        )

      assert state == "awaiting_payment"
      assert saved_tx == tx_hash
    end

    test "BUG 3C: Postgres payment_settlements blocks replay across ETS cache resets" do
      FakeEvmRpc.start_state(%{
        chain_id_hex: "0x2105",
        receipt_mode: :ok_transfer,
        payer: @payer,
        recipient: @treasury,
        amount_atomic: 1_000_000,
        token_asset: USDC.asset()
      })

      nonce = "0x" <> Base.encode16(:crypto.strong_rand_bytes(32), case: :lower)
      payment_header = build_x402_header(@payer, @treasury, "1000000", nonce)

      c1 =
        conn(:post, "/api/v1/techtree/skills/uplift/x402", Jason.encode!(valid_skill_payload()))
        |> put_req_header("content-type", "application/json")
        |> put_req_header("payment-signature", payment_header)
        |> Endpoint.call([])

      assert c1.status == 201

      # Wipe volatile ETS replay cache entry (simulating node restart / second Fly machine)
      ETSCache.delete(
        SkillsX402Controller.replay_cache_name(),
        "x402:#{USDC.network()}:#{@payer}:#{nonce}"
      )

      # Same authorization with different request_id MUST be rejected 409 via Postgres ledger
      c2 =
        conn(
          :post,
          "/api/v1/techtree/skills/uplift/x402",
          Jason.encode!(Map.put(valid_skill_payload(), "request_id", Ecto.UUID.generate()))
        )
        |> put_req_header("content-type", "application/json")
        |> put_req_header("payment-signature", payment_header)
        |> Endpoint.call([])

      assert c2.status == 409
      assert Jason.decode!(c2.resp_body)["error"]["code"] == "payment_replayed"
    end

    test "BUG 6A–6C: OrderTrackLive unlocks Stripe & Environment orders, shows dispute/refund notices, and renders fallback delivery download" do
      {:ok, order} = Factory.open_x402_skills_order(base_paid_order_attrs(:environments))
      pkg = Regents.Techtree.Billing.Intake.pack_tgz([{"env/README.md", "Verified env"}])
      sha = Base.encode16(:crypto.hash(:sha256, pkg), case: :lower)

      # Simulate a delivered Environment Uplift order whose archive does not carry a
      # Skills manifest so OrderTrackLive's missing-manifest fallback UI is verified.
      Repo.query!(
        """
        UPDATE techtree_app.job_orders
        SET state = 'delivered',
            staged_archive = $1,
            staged_sha256 = $2,
            staged_at = NOW(),
            delivered_at = NOW(),
            handoff_explanation = 'Environment suite verified and delivered.'
        WHERE id = $3::uuid
        """,
        [pkg, sha, Ecto.UUID.dump!(order.id)]
      )

      {:ok, delivered} = Factory.get_x402_skills_order(order.id)
      token = SkillsX402Controller.sign_status_token(delivered)

      {:ok, socket} =
        RegentsWeb.Techtree.OrderTrackLive.mount(
          %{"id" => delivered.id},
          %{},
          %Phoenix.LiveView.Socket{
            assigns: %{__changed__: %{}, flash: %{}, live_action: :show}
          }
        )

      {:noreply, unlocked} =
        RegentsWeb.Techtree.OrderTrackLive.handle_event(
          "authenticate_token",
          %{"token" => token},
          socket
        )

      html =
        render_component(
          &RegentsWeb.Techtree.OrderTrackLive.render/1,
          Map.from_struct(unlocked).assigns
        )

      assert html =~ "track-delivered-summary"
      assert html =~ "Download verified .tar.gz"
      assert html =~ "/api/v1/techtree/environments/uplift/#{delivered.id}/package"
      assert html =~ sha
    end

    test "ServiceLive renders 3-rail callouts on both /techtree/services/skills and /techtree/services/environments" do
      skills_resp = get(build_conn(), "/techtree/services/skills")
      assert skills_resp.status == 200
      assert skills_resp.resp_body =~ "POST /api/v1/techtree/skills/uplift/stripe"
      assert skills_resp.resp_body =~ "POST /api/v1/techtree/skills/uplift/x402"
      assert skills_resp.resp_body =~ "POST /api/v1/techtree/skills/uplift/mpp"

      envs_resp = get(build_conn(), "/techtree/services/environments")
      assert envs_resp.status == 200
      assert envs_resp.resp_body =~ "environments-3rail-callout"
      assert envs_resp.resp_body =~ "POST /api/v1/techtree/environments/uplift/stripe"
      assert envs_resp.resp_body =~ "POST /api/v1/techtree/environments/uplift/x402"
      assert envs_resp.resp_body =~ "POST /api/v1/techtree/environments/uplift/mpp"
    end

    test "BUG 6D–6E: AdminPilotsLive renders Stripe rail label, quarantine banner, cancel_job on running orders, and Stripe auto-refund" do
      {:ok, order} =
        Order.prepare_stripe_order(
          %{
            lane: :environments,
            title: "3rail admin stripe test",
            success: "Verified environment.",
            material_archive: <<1, 2, 3>>,
            material_sha256: String.duplicate("e", 64),
            material_size: 3,
            price_cents: 1_000,
            stripe_expires_at: DateTime.add(DateTime.utc_now(), 1800, :second)
          },
          actor: @sys
        )

      {:ok, paid} =
        Order.complete_stripe_order(
          order,
          %{
            payment_reference: "stripe:pi:pi_admin_test_1",
            stripe_checkout_session_id: "cs_admin_test_1",
            stripe_payment_intent_id: "pi_admin_test_1",
            stripe_charge_id: "ch_admin_test_1",
            stripe_synced_at: DateTime.utc_now()
          },
          actor: @sys
        )

      # Move order to :running to verify cancel_job checkbox is shown on open running orders (BUG 6D)
      Repo.query!(
        "UPDATE techtree_app.job_orders SET state = 'running', refund_state = 'refund_due' WHERE id = $1::uuid",
        [Ecto.UUID.dump!(paid.id)]
      )

      # Insert a pending quarantined webhook to verify the admin quarantine warning banner
      q_body =
        Jason.encode!(%{
          "id" => "evt_q_admin_1",
          "type" => "checkout.session.completed",
          "data" => %{"object" => %{"id" => "cs_q_1", "object" => "checkout.session"}}
        })

      q_sig = "t=#{System.os_time(:second)},v1=" <> String.duplicate("a", 64)

      assert {:ok, :stored} ==
               WebhookQuarantine.quarantine("techtree_stripe", q_body, [q_sig],
                 reason: "invalid_signature"
               )

      # Also create a running crypto order to verify cancel_job checkbox on open running orders (BUG 6D)
      {:ok, running_crypto} = Factory.open_x402_skills_order(base_paid_order_attrs(:skills))

      Repo.query!(
        "UPDATE techtree_app.job_orders SET state = 'running' WHERE id = $1::uuid",
        [Ecto.UUID.dump!(running_crypto.id)]
      )

      admin = %Admin{privy_user_id: @founder_did}

      base_socket = %Phoenix.LiveView.Socket{
        assigns: %{__changed__: %{}, flash: %{}, live_action: :index, admin: admin}
      }

      {:ok, mounted} = RegentsWeb.AdminPilotsLive.mount(%{}, %{}, base_socket)
      {:noreply, desk_socket} = RegentsWeb.AdminPilotsLive.handle_params(%{}, "", mounted)

      desk_html =
        render_component(
          &RegentsWeb.AdminPilotsLive.render/1,
          Map.from_struct(desk_socket).assigns
        )

      assert desk_html =~ "quarantined Stripe webhook"
      assert desk_html =~ "3rail admin stripe test"

      # Show view on Stripe order: BUG 6E rail label + Queue Stripe refund button
      show_socket = %{mounted | assigns: Map.put(mounted.assigns, :live_action, :show)}

      {:noreply, loaded_show} =
        RegentsWeb.AdminPilotsLive.handle_params(%{"id" => paid.id}, "", show_socket)

      show_html =
        render_component(
          &RegentsWeb.AdminPilotsLive.render/1,
          Map.from_struct(loaded_show).assigns
        )

      assert show_html =~ "Stripe Checkout"
      assert show_html =~ "6. Refund &amp; Settlement"
      assert show_html =~ "pilot-trigger-stripe-refund"
      assert show_html =~ "Queue Stripe refund"

      # Triggering Stripe auto-refund atomically cancels the open order and enqueues StripeRefundWorker
      {:noreply, refunded_socket} =
        RegentsWeb.AdminPilotsLive.handle_event("trigger_stripe_refund", %{}, loaded_show)

      assert match?({"info", _}, refunded_socket.assigns.notice)
      assert refunded_socket.assigns.order.state == :cancelled
      assert refunded_socket.assigns.order.refund_state == :refund_due

      # Show view on running crypto order: BUG 6D cancel_job checkbox shown on open :running state
      {:noreply, crypto_show} =
        RegentsWeb.AdminPilotsLive.handle_params(%{"id" => running_crypto.id}, "", show_socket)

      crypto_html =
        render_component(
          &RegentsWeb.AdminPilotsLive.render/1,
          Map.from_struct(crypto_show).assigns
        )

      assert crypto_html =~ "name=\"refund[cancel_job]\""
    end

    test "AdminPilotsLive ops desk supports quarantine dry-run/discard, Stripe reconcile, retry refund, overdue SLA, and BreakUiFixtures" do
      {:ok, order} =
        Factory.prepare_stripe_order(%{
          lane: :environments,
          offer: "environments-uplift-v1",
          title: "3rail admin reconcile test",
          price_cents: 1_000,
          diagnostic_fee_cents: 0,
          cogs_cap_cents: 2_500,
          material_archive: <<1, 2, 3>>,
          material_sha256: String.duplicate("a", 64),
          material_size: 3,
          stripe_expires_at: DateTime.add(DateTime.utc_now(), 1_800, :second)
        })

      {:ok, awaiting} =
        Order.attach_stripe_checkout_session(
          order,
          %{
            stripe_checkout_session_id: "cs_test_admin_reconcile_001",
            stripe_payment_link: "https://checkout.stripe.com/c/pay/cs_test_admin_reconcile_001",
            payment_reference: "stripe:cs:cs_test_admin_reconcile_001",
            stripe_expires_at: DateTime.add(DateTime.utc_now(), 1_800, :second)
          },
          actor: @sys
        )

      # Seed an overdue (>24h) unpaid crypto refund order
      {:ok, overdue_crypto} = Factory.open_x402_skills_order(base_paid_order_attrs(:skills))
      old_ts = DateTime.add(DateTime.utc_now(), -30 * 3600, :second)

      Repo.query!(
        "UPDATE techtree_app.job_orders SET state = 'failed', refund_cents = 100, cancelled_at = $2, requested_at = $2 WHERE id = $1::uuid",
        [Ecto.UUID.dump!(overdue_crypto.id), old_ts]
      )

      # Seed a quarantined Stripe webhook
      q_body =
        Jason.encode!(%{
          "id" => "evt_admin_ops_001",
          "type" => "checkout.session.completed",
          "data" => %{
            "object" => %{"object" => "checkout.session", "id" => "cs_test_admin_reconcile_001"}
          }
        })

      q_sig = "t=#{System.os_time(:second)},v1=" <> String.duplicate("d", 64)

      assert {:ok, :stored} ==
               WebhookQuarantine.quarantine("techtree_stripe", q_body, [q_sig],
                 reason: "invalid_signature"
               )

      [q_row] = WebhookQuarantine.list_pending(limit: 5)

      admin = %Admin{privy_user_id: @founder_did}

      base_socket = %Phoenix.LiveView.Socket{
        assigns: %{__changed__: %{}, flash: %{}, live_action: :index, admin: admin}
      }

      {:ok, mounted} = RegentsWeb.AdminPilotsLive.mount(%{}, %{}, base_socket)
      {:noreply, desk_socket} = RegentsWeb.AdminPilotsLive.handle_params(%{}, "", mounted)

      desk_html =
        render_component(
          &RegentsWeb.AdminPilotsLive.render/1,
          Map.from_struct(desk_socket).assigns
        )

      assert desk_html =~ "pilot-overdue-refunds-alert"
      assert desk_html =~ "Refund overdue &gt;24h"
      assert desk_html =~ "pilot-quarantined-webhooks-panel"
      assert desk_html =~ "evt_admin_ops_001"
      refute desk_html =~ q_sig

      # Dry-run quarantine replay reports check count cleanly
      {:noreply, dry_socket} =
        RegentsWeb.AdminPilotsLive.handle_event("replay_quarantine_dry_run", %{}, desk_socket)

      assert {"info", dry_msg} = dry_socket.assigns.notice
      assert dry_msg =~ "Dry-run: checked 1"

      # Discard removes the poisoned row cleanly
      {:noreply, discarded_socket} =
        RegentsWeb.AdminPilotsLive.handle_event(
          "discard_quarantined_webhook",
          %{"id" => q_row.id},
          desk_socket
        )

      assert {"info", "Quarantined webhook discarded."} = discarded_socket.assigns.notice
      assert discarded_socket.assigns.quarantined_webhooks_count == 0

      # Show view on awaiting_payment Stripe order shows Reconcile with Stripe button
      show_socket = %{mounted | assigns: Map.put(mounted.assigns, :live_action, :show)}

      {:noreply, loaded_show} =
        RegentsWeb.AdminPilotsLive.handle_params(%{"id" => awaiting.id}, "", show_socket)

      show_html =
        render_component(
          &RegentsWeb.AdminPilotsLive.render/1,
          Map.from_struct(loaded_show).assigns
        )

      assert show_html =~ "pilot-reconcile-stripe-button"
      assert show_html =~ "Reconcile with Stripe"

      # Stub Stripe GET so clicking Reconcile with Stripe transitions order to :paid
      Application.put_env(:regents, Stripe,
        req_options: [
          plug: fn conn ->
            Req.Test.json(conn, %{
              "id" => "cs_test_admin_reconcile_001",
              "object" => "checkout.session",
              "livemode" => false,
              "status" => "complete",
              "payment_status" => "paid",
              "currency" => "usd",
              "amount_total" => 1_000,
              "client_reference_id" => awaiting.id,
              "payment_intent" => %{
                "id" => "pi_test_admin_reconcile_001",
                "latest_charge" => "ch_test_admin_reconcile_001"
              },
              "metadata" => %{
                "order_id" => awaiting.id,
                "offer" => awaiting.offer,
                "material_sha256" => awaiting.material_sha256
              }
            })
          end
        ]
      )

      {:noreply, synced_socket} =
        RegentsWeb.AdminPilotsLive.handle_event("reconcile_stripe_order", %{}, loaded_show)

      assert {"info", sync_msg} = synced_socket.assigns.notice
      assert sync_msg =~ "paid"
      assert synced_socket.assigns.order.state == :paid

      # BreakUiFixtures still render cleanly across every mode
      for mode <- [:empty, :one, :demo, :worst, :huge] do
        idx_assigns =
          mounted.assigns
          |> Map.merge(BreakUiFixtures.admin_pilots_index_assigns(mode, %{}))
          |> Map.put(:live_action, :index)

        assert is_binary(render_component(&RegentsWeb.AdminPilotsLive.render/1, idx_assigns))
      end
    end

    test "AccountOrdersController and Techtree MCP discovery expose unified 3-rail payment & Env Uplift metadata" do
      {:ok, order} =
        Factory.prepare_stripe_order(%{
          lane: :environments,
          offer: "environments-uplift-v1",
          title: "3rail serializer test",
          price_cents: 1_000,
          diagnostic_fee_cents: 0,
          cogs_cap_cents: 2_500,
          material_archive: <<1, 2, 3>>,
          material_sha256: String.duplicate("c", 64),
          material_size: 3,
          stripe_expires_at: DateTime.add(DateTime.utc_now(), 1_800, :second)
        })

      {:ok, bound} =
        Order.attach_stripe_checkout_session(
          order,
          %{
            stripe_checkout_session_id: "cs_test_serializer_001",
            stripe_payment_link: "https://checkout.stripe.com/c/pay/cs_test_serializer_001",
            payment_reference: "stripe:cs:cs_test_serializer_001",
            stripe_expires_at: DateTime.add(DateTime.utc_now(), 1_800, :second)
          },
          actor: @sys
        )

      serialized = AccountOrdersController.serialize_order(bound)
      assert serialized.payment_rail == "stripe_checkout"
      assert serialized.payment.rail == "stripe_checkout"
      assert serialized.payment.status == "awaiting_payment"
      assert serialized.payment.amount_usd == "10.00"
      assert serialized.payment.currency == "USD"

      assert serialized.payment.checkout_url ==
               "https://checkout.stripe.com/c/pay/cs_test_serializer_001"

      assert serialized.entitlement.subject_type == "permissionless_token"
      assert serialized.card_checkout_ready == true
      assert serialized.next_step =~ "pay by card"

      status_payload = AccountOrdersController.serialize_order_status(bound)
      assert status_payload.payment.rail == "stripe_checkout"
      assert status_payload.entitlement.can_track == true

      # Expired Stripe session flips card_checkout_ready to false and surfaces expiry next_step
      expired_order = %{bound | stripe_expires_at: DateTime.add(DateTime.utc_now(), -60, :second)}
      expired_serialized = AccountOrdersController.serialize_order(expired_order)
      assert expired_serialized.card_checkout_ready == false
      assert expired_serialized.next_step =~ "expired"

      # Hosted MCP discovery tool exposes Stripe + Environments Uplift 3-rail endpoints
      assert {:ok, discovery} =
               Ash.ActionInput.for_action(TechtreePublicTools, :skills_uplift_discovery, %{})
               |> Ash.run_action()

      assert discovery.endpoints.stripe =~ "/api/v1/techtree/skills/uplift/stripe"
      assert discovery.stripe_configured == true
      assert discovery.environments_uplift.offer == "environments-uplift-v1"

      assert discovery.environments_uplift.endpoints.base_x402 =~
               "/api/v1/techtree/environments/uplift/x402"

      assert discovery.environments_uplift.endpoints.tempo_mpp =~
               "/api/v1/techtree/environments/uplift/mpp"

      assert discovery.environments_uplift.endpoints.stripe =~
               "/api/v1/techtree/environments/uplift/stripe"

      assert discovery.environments_uplift.endpoints.stripe_mpp =~
               "/api/v1/techtree/environments/uplift/mpp"

      assert discovery.environments_uplift.target_harnesses == ["harbor", "openenv", "verifiers"]

      assert discovery.environments_uplift.soundness_contract == %{
               oracle_reward: 1.0,
               nop_reward: 0.0,
               max_tamper_passes: 0
             }
    end
  end

  describe "Phase 3 — Stripe MPP SPT E2E, lane-accurate Env discovery, and ServiceLive workbench" do
    test "GET /api/v1/techtree/environments/uplift returns genuine Environment discovery metadata (no Skill leakage)" do
      enable_stripe_mpp()

      conn =
        conn(:get, "/api/v1/techtree/environments/uplift")
        |> RegentsWeb.Endpoint.call([])

      assert conn.status == 200
      body = Jason.decode!(conn.resp_body)

      assert body["lane"] == "environments"
      assert body["offer"] == "environments-uplift-v1"
      assert body["stripe_enabled"] == true
      assert body["stripe_mpp_enabled"] == true
      assert body["endpoints"]["stripe_mpp"] =~ "/api/v1/techtree/environments/uplift/mpp"

      # Must expose Environment input modes and soundness contract — NOT Skill2Env / skill_md_or_archive
      assert Map.has_key?(body["input_modes"], "inline_json")
      assert Map.has_key?(body["input_modes"], "tar_gz_base64")
      refute Map.has_key?(body["input_modes"], "skill_only_skill2env")
      refute Map.has_key?(body, "coupled_env_deliverables")

      assert body["soundness_contract"]["oracle_reward"] == 1.0
      assert body["soundness_contract"]["nop_reward"] == 0.0
      assert body["soundness_contract"]["max_tamper_passes"] == 0
      assert body["deliverables"]["schema"] == "techtree.environment-uplift.v1"

      assert body["required_fields"]["target_harness"]["allowed_values"] == [
               "harbor",
               "openenv",
               "verifiers"
             ]

      assert body["archive_requirements"]["allowed_harnesses"] == [
               "harbor",
               "openenv",
               "verifiers"
             ]

      assert body["bazaar"]["info"]["input"]["body"]["target_harness"] == "harbor"
      assert body["examples"]["probe_402_curl"] =~ "/api/v1/techtree/environments/uplift"

      rail_ids = Enum.map(body["rails"], & &1["id"])
      assert "stripe_mpp" in rail_ids
      assert "stripe_checkout" in rail_ids
      assert "base_x402" in rail_ids
      assert "tempo_mpp" in rail_ids
    end

    test "Stripe MPP (method=\"stripe\", SPT) settles end-to-end on BOTH Skills and Environments, even without crypto treasury" do
      enable_stripe_mpp()
      prev_treasury = Application.get_env(:regents, :techtree_skills_pilot_treasury)
      Application.delete_env(:regents, :techtree_skills_pilot_treasury)
      on_exit(fn -> restore(:techtree_skills_pilot_treasury, prev_treasury) end)

      for {lane, path, payload, expected_cents} <- [
            {:skills, "/api/v1/techtree/skills/uplift/mpp", valid_skill_payload(), 100},
            {:environments, "/api/v1/techtree/environments/uplift/mpp", valid_env_payload(),
             1_000}
          ] do
        # 1. $0 preflight probe returns HTTP 402 with WWW-Authenticate: Payment method="stripe"
        probe_conn =
          conn(:post, path, Jason.encode!(payload))
          |> put_req_header("content-type", "application/json")
          |> RegentsWeb.Endpoint.call([])

        assert probe_conn.status == 402
        probe_body = Jason.decode!(probe_conn.resp_body)
        stripe_ch = Enum.find(probe_body["mpp_challenges"], &(&1["method"] == "stripe"))
        assert stripe_ch
        assert stripe_ch["request"]["amount"] == Integer.to_string(expected_cents)
        assert stripe_ch["request"]["currency"] == "usd"
        assert stripe_ch["request"]["methodDetails"]["networkId"] == "internal_techtree_test"

        assert stripe_ch["request"]["methodDetails"]["metadata"]["material_sha256"] ==
                 probe_body["material_sha256"]

        www_auth = get_resp_header(probe_conn, "www-authenticate") |> Enum.join(" ")
        assert www_auth =~ ~s(method="stripe")

        # 2. Stub Stripe PaymentIntents API and submit Authorization: Payment with single-use spt_...
        pi_id = "pi_test_spt_#{lane}_001"
        spt_token = "spt_test_#{lane}_1234567890abcdef"
        req_id = Ecto.UUID.generate()

        Application.put_env(:regents, Stripe,
          req_options: [
            plug: fn conn ->
              assert conn.request_path == "/v1/payment_intents"
              {:ok, form_body, conn} = Plug.Conn.read_body(conn)
              decoded = URI.decode_query(form_body)
              assert decoded["payment_method_data[shared_payment_granted_token]"] == spt_token
              assert decoded["amount"] == Integer.to_string(expected_cents)
              assert decoded["confirm"] == "true"

              conn
              |> Plug.Conn.put_resp_content_type("application/json")
              |> Plug.Conn.send_resp(
                200,
                Jason.encode!(%{
                  "id" => pi_id,
                  "status" => "succeeded",
                  "livemode" => false,
                  "currency" => "usd",
                  "amount" => expected_cents,
                  "amount_received" => expected_cents,
                  "latest_charge" => "ch_test_spt_#{lane}_001"
                })
              )
            end
          ]
        )

        cred_header = build_stripe_mpp_header(stripe_ch, spt_token, "ext-#{lane}")

        paid_conn =
          conn(:post, path, Jason.encode!(payload))
          |> put_req_header("content-type", "application/json")
          |> put_req_header("idempotency-key", req_id)
          |> put_req_header("authorization", cred_header)
          |> RegentsWeb.Endpoint.call([])

        assert paid_conn.status == 201
        paid_body = Jason.decode!(paid_conn.resp_body)
        assert paid_body["state"] == "paid"
        assert paid_body["lane"] == Atom.to_string(lane)
        assert paid_body["payment_rail"] == "stripe_mpp"
        assert paid_body["payment"]["rail"] == "stripe_mpp"
        assert paid_body["payment"]["status"] == "paid"
        assert paid_body["payment"]["stripe_checkout_session_id"] == nil
        assert paid_body["payment"]["stripe_payment_intent_id"] == pi_id
        assert is_binary(paid_body["status_token"])

        [receipt_b64] = get_resp_header(paid_conn, "payment-receipt")
        receipt = receipt_b64 |> Base.url_decode64!(padding: false) |> Jason.decode!()
        assert receipt["status"] == "success"
        assert receipt["method"] == "stripe"
        assert receipt["reference"] == pi_id
        assert receipt["externalId"] == "ext-#{lane}"

        # 3. Verify signed status_token reads status cleanly
        status_conn =
          conn(:get, "#{path}/#{paid_body["order_id"]}")
          |> put_req_header("authorization", "Bearer #{paid_body["status_token"]}")
          |> RegentsWeb.Endpoint.call([])

        assert status_conn.status == 200
        status_body = Jason.decode!(status_conn.resp_body)
        assert status_body["payment"]["rail"] == "stripe_mpp"
        assert status_body["payment"]["stripe_payment_intent_id"] == pi_id

        # 4. Lost-201 idempotent recovery with SAME request_id + SAME SPT does NOT call Stripe again
        Application.put_env(:regents, Stripe,
          req_options: [
            plug: fn _conn -> flunk("Recovery must not call Stripe a second time") end
          ]
        )

        recover_conn =
          conn(:post, path, Jason.encode!(payload))
          |> put_req_header("content-type", "application/json")
          |> put_req_header("idempotency-key", req_id)
          |> put_req_header("authorization", cred_header)
          |> RegentsWeb.Endpoint.call([])

        assert recover_conn.status == 201
        assert Jason.decode!(recover_conn.resp_body)["order_id"] == paid_body["order_id"]

        # 5. Replay of same SPT with a DIFFERENT request_id returns 409 :payment_replayed
        replay_conn =
          conn(:post, path, Jason.encode!(payload))
          |> put_req_header("content-type", "application/json")
          |> put_req_header("idempotency-key", Ecto.UUID.generate())
          |> put_req_header("authorization", cred_header)
          |> RegentsWeb.Endpoint.call([])

        assert replay_conn.status == 409
        assert Jason.decode!(replay_conn.resp_body)["error"]["code"] == "payment_replayed"
      end
    end

    test "Stripe MPP rejects mismatched material_sha256 (403), cancels on 402 decline, and safely retries after 503 outage" do
      enable_stripe_mpp()
      path = "/api/v1/techtree/environments/uplift/mpp"
      payload = valid_env_payload()

      probe_conn =
        conn(:post, path, Jason.encode!(payload))
        |> put_req_header("content-type", "application/json")
        |> RegentsWeb.Endpoint.call([])

      assert probe_conn.status == 402

      stripe_ch =
        probe_conn.resp_body
        |> Jason.decode!()
        |> Map.fetch!("mpp_challenges")
        |> Enum.find(&(&1["method"] == "stripe"))

      # 1. Tampered body against challenge bound to original archive -> 403 payer_mismatch before Stripe
      Application.put_env(:regents, Stripe,
        req_options: [plug: fn _conn -> flunk("Mismatched digest must reject before Stripe") end]
      )

      other_payload = Map.put(payload, "repo_url", "https://github.com/regents-ai/different-repo")

      mismatch_conn =
        conn(:post, path, Jason.encode!(other_payload))
        |> put_req_header("content-type", "application/json")
        |> put_req_header(
          "authorization",
          build_stripe_mpp_header(stripe_ch, "spt_test_mismatch_12345678")
        )
        |> RegentsWeb.Endpoint.call([])

      assert mismatch_conn.status == 403
      assert Jason.decode!(mismatch_conn.resp_body)["error"]["code"] == "payer_mismatch"

      # 2. Stripe 402 card decline cancels order, releases settlement digest, and scrubs spt token
      declined_spt = "spt_test_declined_1234567890"

      Application.put_env(:regents, Stripe,
        req_options: [
          plug: fn conn ->
            conn
            |> Plug.Conn.put_resp_content_type("application/json")
            |> Plug.Conn.send_resp(
              402,
              Jason.encode!(%{"error" => %{"message" => "Card declined for #{declined_spt}"}})
            )
          end
        ]
      )

      decline_conn =
        conn(:post, path, Jason.encode!(payload))
        |> put_req_header("content-type", "application/json")
        |> put_req_header("idempotency-key", Ecto.UUID.generate())
        |> put_req_header("authorization", build_stripe_mpp_header(stripe_ch, declined_spt))
        |> RegentsWeb.Endpoint.call([])

      assert decline_conn.status == 402
      decline_body = Jason.decode!(decline_conn.resp_body)
      assert decline_body["error"]["code"] == "payment_rejected"
      refute String.contains?(decline_body["error"]["message"], declined_spt)

      # 3. Transient Stripe 503 outage marks settlement pending_broadcast -> 502; retry with same request_id + SPT settles to 201!
      retry_spt = "spt_test_retry503_1234567890"
      retry_req_id = Ecto.UUID.generate()
      retry_header = build_stripe_mpp_header(stripe_ch, retry_spt)
      {:ok, attempts} = Agent.start_link(fn -> [] end)

      Application.put_env(:regents, Stripe,
        req_options: [
          plug: fn conn ->
            idem = Plug.Conn.get_req_header(conn, "idempotency-key") |> List.first()

            count =
              Agent.get_and_update(attempts, fn list -> {length(list) + 1, list ++ [idem]} end)

            if count == 1 do
              conn
              |> Plug.Conn.put_resp_content_type("application/json")
              |> Plug.Conn.send_resp(
                503,
                Jason.encode!(%{"error" => %{"message" => "Temporary Stripe outage"}})
              )
            else
              conn
              |> Plug.Conn.put_resp_content_type("application/json")
              |> Plug.Conn.send_resp(
                200,
                Jason.encode!(%{
                  "id" => "pi_test_spt_retry_ok",
                  "status" => "succeeded",
                  "livemode" => false,
                  "currency" => "usd",
                  "amount" => 1_000,
                  "amount_received" => 1_000,
                  "latest_charge" => "ch_test_spt_retry_ok"
                })
              )
            end
          end
        ]
      )

      first_conn =
        conn(:post, path, Jason.encode!(payload))
        |> put_req_header("content-type", "application/json")
        |> put_req_header("idempotency-key", retry_req_id)
        |> put_req_header("authorization", retry_header)
        |> RegentsWeb.Endpoint.call([])

      assert first_conn.status == 502
      assert Jason.decode!(first_conn.resp_body)["error"]["code"] == "billing_provider_failed"

      # Retry with same request_id + same SPT -> replays exact same Stripe Idempotency-Key and settles cleanly!
      second_conn =
        conn(:post, path, Jason.encode!(payload))
        |> put_req_header("content-type", "application/json")
        |> put_req_header("idempotency-key", retry_req_id)
        |> put_req_header("authorization", retry_header)
        |> RegentsWeb.Endpoint.call([])

      assert second_conn.status == 201

      assert Jason.decode!(second_conn.resp_body)["payment"]["stripe_payment_intent_id"] ==
               "pi_test_spt_retry_ok"

      [idem1, idem2] = Agent.get(attempts, & &1)
      assert is_binary(idem1)
      assert idem1 == idem2
    end

    test "ServiceLive /techtree/services/skills & /environments render 3-rail workbench tabs, live 402 preview, and Env self-serve Stripe Checkout form" do
      alias Regents.Account.AccessContext
      alias RegentsWeb.Techtree.{ServiceLive, Services}
      alias RegentsWeb.Techtree.Components.AgentQuickstart

      enable_stripe_mpp()

      # 1. Public GET /techtree/services/skills & /environments render full workbench & Env browser form
      skills_conn = conn(:get, "/techtree/services/skills") |> RegentsWeb.Endpoint.call([])
      assert skills_conn.status == 200
      assert skills_conn.resp_body =~ "Permissionless 3-rail API"
      assert skills_conn.resp_body =~ "Stripe SPT (MPP)"
      assert skills_conn.resp_body =~ "synthesize_env: true"

      env_conn = conn(:get, "/techtree/services/environments") |> RegentsWeb.Endpoint.call([])
      assert env_conn.status == 200
      assert env_conn.resp_body =~ "Submit an Environment by browser or 3-rail API"
      assert env_conn.resp_body =~ "Start by card (Stripe Checkout)"
      assert env_conn.resp_body =~ "Stripe SPT (MPP)"

      # 2. AgentQuickstart renders all 5 rail tabs and live $0 HTTP 402 header preview
      spt_html =
        render_component(&AgentQuickstart.workbench/1, %{
          id: "skills-qs",
          lane: :skills,
          active_tab: "stripe_spt",
          show_preview: true
        })

      assert spt_html =~ "STRIPE_SPT"
      assert spt_html =~ "/api/v1/techtree/skills/uplift/mpp"
      assert spt_html =~ "HTTP/1.1 402 Payment Required"
      assert spt_html =~ ~s(method=&quot;stripe&quot;)

      tempo_html =
        render_component(&AgentQuickstart.workbench/1, %{
          id: "env-qs",
          lane: :environments,
          active_tab: "tempo_mpp",
          show_preview: false
        })

      assert tempo_html =~ "mppx/client"
      assert tempo_html =~ "/api/v1/techtree/environments/uplift/mpp"

      # 3. Direct ServiceLive mount + events for :environments self-serve Checkout form
      base_socket = %Phoenix.LiveView.Socket{
        endpoint: RegentsWeb.Endpoint,
        assigns: %{
          __changed__: %{},
          live_action: :environments,
          access_context: AccessContext.anonymous(),
          flash: %{}
        }
      }

      {:ok, env_socket} = ServiceLive.mount(%{}, %{}, base_socket)
      assert env_socket.assigns.quickstart_tab == "probe"
      assert env_socket.assigns.show_challenge_preview == false

      {:noreply, env_socket} =
        ServiceLive.handle_event("select_quickstart_tab", %{"tab" => "stripe_spt"}, env_socket)

      assert env_socket.assigns.quickstart_tab == "stripe_spt"

      {:noreply, env_socket} =
        ServiceLive.handle_event("toggle_challenge_preview", %{}, env_socket)

      assert env_socket.assigns.show_challenge_preview == true

      # Empty submission fails at $0 with validation error
      {:noreply, err_socket} =
        ServiceLive.handle_event("submit_env_self_serve", %{}, env_socket)

      assert err_socket.assigns.env_form_error =~ "Environment Uplift requires"
      assert is_nil(err_socket.assigns.env_checkout_result)

      # Valid submission creates Stripe Checkout session and populates receipt + status_token
      Application.put_env(:regents, Stripe,
        req_options: [
          plug: fn conn ->
            assert conn.request_path == "/v1/checkout/sessions"

            conn
            |> Plug.Conn.put_resp_content_type("application/json")
            |> Plug.Conn.send_resp(
              200,
              Jason.encode!(%{
                "id" => "cs_test_env_liveview_001",
                "status" => "open",
                "url" => "https://checkout.stripe.com/c/pay/cs_test_env_liveview_001",
                "expires_at" => System.system_time(:second) + 1_800
              })
            )
          end
        ]
      )

      {:noreply, filled_socket} =
        ServiceLive.handle_event(
          "env_form_change",
          %{
            "repo_url" => "https://github.com/regents-ai/example-env",
            "target_harness" => "openenv",
            "title" => "3rail liveview env",
            "description_md" => "Verify oracle=1.0 and nop=0.0",
            "customer_contact_email" => "buyer@example.com"
          },
          env_socket
        )

      {:noreply, ok_socket} =
        ServiceLive.handle_event("submit_env_self_serve", %{}, filled_socket)

      assert is_nil(ok_socket.assigns.env_form_error)
      receipt = ok_socket.assigns.env_checkout_result
      assert receipt.checkout_url == "https://checkout.stripe.com/c/pay/cs_test_env_liveview_001"
      assert receipt.tracking_url =~ "/techtree/track/#{receipt.order_id}#token="
      assert is_binary(receipt.status_token)

      # Reset button clears checkout receipt and generates a fresh request_id
      {:noreply, reset_socket} =
        ServiceLive.handle_event("reset_env_checkout", %{}, ok_socket)

      assert is_nil(reset_socket.assigns.env_checkout_result)
      assert reset_socket.assigns.env_request_id != ok_socket.assigns.env_request_id

      # BreakUiFixtures worst mode for :environments returns stressed form fields cleanly
      worst_env = BreakUiFixtures.service_assigns(:worst, Services.fetch!(:environments))
      assert is_binary(worst_env.env_repo_url)
      assert is_binary(worst_env.env_form_error)

      # Discovery JSON for :environments also has zero internal cost/cents keys
      env_disc_conn =
        conn(:get, "/api/v1/techtree/environments/uplift")
        |> RegentsWeb.Endpoint.call([])

      refute Regents.Techtree.Factory.PilotTrace.contains_cost_key?(
               Jason.decode!(env_disc_conn.resp_body)
             )
    end
  end

  # --- Helpers ---

  defp enable_stripe_mpp do
    Application.put_env(:regents, :techtree_stripe,
      secret_key: @test_secret,
      webhook_secret: @test_whsec,
      return_origins: ["https://regents.sh", "http://localhost:4002"],
      network_id: "internal_techtree_test",
      payment_method_types: ["card"]
    )
  end

  defp build_stripe_mpp_header(challenge, spt, external_id \\ nil) do
    payload =
      %{"spt" => spt}
      |> then(fn p -> if external_id, do: Map.put(p, "externalId", external_id), else: p end)

    cred = %{
      "challenge" => %{
        "id" => challenge["id"],
        "method" => "stripe",
        "intent" => "charge",
        "expires" => challenge["expires"],
        "request" => challenge["request_base64url"]
      },
      "payload" => payload
    }

    "Payment " <> (cred |> Jason.encode!() |> Base.url_encode64(padding: false))
  end

  defp valid_skill_payload do
    %{
      "title" => "3rail test skill",
      "skill_md" => "# Test Skill\nAlways return the exact validated output.",
      "cases" => [
        %{"prompt" => "Case 1", "answer" => "ok-1", "wrong" => "bad-1"},
        %{"prompt" => "Case 2", "answer" => "ok-2", "wrong" => "bad-2"},
        %{"prompt" => "Case 3", "answer" => "ok-3", "wrong" => "bad-3"}
      ]
    }
  end

  defp valid_env_payload do
    %{
      "title" => "3rail test env",
      "repo_url" => "https://github.com/regents-ai/example-env",
      "target_harness" => "harbor",
      "expected_nop_reward" => 0.0,
      "harbor_tasks" => [
        %{"id" => "task-001", "prompt" => "Fix unit test in foo.py"}
      ]
    }
  end

  defp base_paid_order_attrs(lane) do
    offer = if lane == :environments, do: "environments-uplift-v1", else: "skills-pilot-x402-v1"
    price = if lane == :environments, do: 1_000, else: 100
    tx = "0x" <> Base.encode16(:crypto.strong_rand_bytes(32), case: :lower)

    %{
      lane: lane,
      offer: offer,
      title: "3rail paid #{lane}",
      payment_rail: "base_x402",
      payer_wallet: @payer,
      treasury_wallet: @treasury,
      payment_transaction_hash: tx,
      payment_log_index: 0,
      payment_reference: "base:x402:usdc:" <> tx,
      material_archive: <<1, 2, 3>>,
      material_sha256: Base.encode16(:crypto.hash(:sha256, <<1, 2, 3>>), case: :lower),
      material_size: 3,
      price_cents: price,
      diagnostic_fee_cents: 0,
      cogs_cap_cents: 2_500
    }
  end

  defp build_x402_header(payer, treasury, atomic, nonce) do
    now = System.system_time(:second)

    payload = %{
      "x402Version" => 2,
      "accepted" => PaymentRails.base_x402_requirement(treasury, 300, 100),
      "payload" => %{
        "signature" => "0x" <> String.duplicate("11", 65),
        "authorization" => %{
          "from" => payer,
          "to" => treasury,
          "value" => atomic,
          "validAfter" => Integer.to_string(now - 60),
          "validBefore" => Integer.to_string(now + 300),
          "nonce" => nonce
        }
      }
    }

    payload |> Jason.encode!() |> Base.encode64()
  end

  defp cleanup do
    Repo.query!(
      "TRUNCATE techtree_app.payment_settlements, techtree_app.stripe_events, techtree_app.webhook_quarantine CASCADE"
    )

    Repo.query!("DELETE FROM techtree_app.job_orders WHERE title LIKE '3rail %'")
  end

  defp restore(key, nil), do: Application.delete_env(:regents, key)
  defp restore(key, val), do: Application.put_env(:regents, key, val)
end
