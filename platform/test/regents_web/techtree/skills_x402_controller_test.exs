defmodule RegentsWeb.Techtree.SkillsX402ControllerTest do
  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias RegentPayments.USDC
  alias Regents.Account.Actors.{Admin, Human}
  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Patchbay.Probes.PaymentEndpoint
  alias Regents.Techtree.{Factory, Projects}
  alias Regents.Techtree.Factory.{Order, PaymentRails, PilotInvoice, PilotTrace}
  alias Regents.Techtree.Projects.Package
  alias Regents.Test.GoldenPathDB
  alias RegentsWeb.Endpoint
  alias RegentsWeb.Techtree.SkillsX402Controller
  alias X402.Extensions.PaymentIdentifier.ETSCache
  alias X402.PaymentRequired
  alias X402.PaymentResponse

  @founder_did "did:privy:skills-x402-founder"
  @treasury "0x9999999999999999999999999999999999999999"
  @payer "0x1111111111111111111111111111111111111111"
  @operator_token "skills-x402-test-operator-secret"
  @price_atomic "1000000"
  @transfer_topic "0xddf252ad1be2c89b69c2b068fc378daa952ba7f163c4a11628f55a4df523b3ef"

  defmodule FakeFacilitator do
    @agent_key :skills_x402_fake_facilitator

    def start_state(overrides \\ %{}) do
      state =
        Map.merge(
          %{
            verify_calls: 0,
            settle_calls: 0,
            verify_result: {:ok, %{status: 200, body: %{"isValid" => true, "payer" => nil}}},
            settle_result: nil
          },
          overrides
        )

      case Agent.start_link(fn -> state end, name: @agent_key) do
        {:ok, pid} ->
          Process.unlink(pid)
          :ok

        {:error, {:already_started, _pid}} ->
          Agent.update(@agent_key, fn _ -> state end)
          :ok
      end
    end

    def counts do
      Agent.get(@agent_key, fn s -> %{verify: s.verify_calls, settle: s.settle_calls} end)
    end

    def set_results(overrides) do
      Agent.update(@agent_key, &Map.merge(&1, overrides))
    end

    def verify(_payment, _requirement) do
      Agent.get_and_update(@agent_key, fn s ->
        {s.verify_result, %{s | verify_calls: s.verify_calls + 1}}
      end)
    end

    def settle(payment, requirement) do
      Agent.get_and_update(@agent_key, fn s ->
        result =
          case s.settle_result do
            nil ->
              nonce = get_in(payment, ["payload", "authorization", "nonce"]) || "0x0"
              net = requirement["network"] || USDC.network()

              tx =
                "0x" <> Base.encode16(:crypto.hash(:sha256, "tx:#{net}:#{nonce}"), case: :lower)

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

            custom ->
              custom
          end

        {result, %{s | settle_calls: s.settle_calls + 1}}
      end)
    end
  end

  defmodule FakeEvmRpc do
    @agent_key :skills_x402_fake_evm_rpc

    def start_state(handler \\ nil) do
      state = %{calls: [], handler: handler || (&default_handler/3)}

      case Agent.start_link(fn -> state end, name: @agent_key) do
        {:ok, pid} ->
          Process.unlink(pid)
          :ok

        {:error, {:already_started, _pid}} ->
          Agent.update(@agent_key, fn _ -> state end)
          :ok
      end
    end

    def set_handler(handler) when is_function(handler, 3) do
      Agent.update(@agent_key, &%{&1 | handler: handler})
    end

    def calls do
      Agent.get(@agent_key, fn s -> Enum.reverse(s.calls) end)
    end

    def call(url, method, params) do
      handler =
        Agent.get_and_update(@agent_key, fn s ->
          {s.handler, %{s | calls: [{url, method, params} | s.calls]}}
        end)

      handler.(url, method, params)
    end

    defp default_handler(_url, _method, _params), do: {:error, :rpc_unavailable}
  end

  setup_all do
    GoldenPathDB.ensure_started!()

    cache_name = SkillsX402Controller.replay_cache_name()

    if is_nil(Process.whereis(cache_name)) do
      {:ok, pid} = ETSCache.start_link(name: cache_name)
      Process.unlink(pid)
    end

    recipient = GoldenPathDB.seed_human_account(wallet_address: @payer)

    {:ok, recipient: recipient}
  end

  setup %{recipient: recipient} do
    FakeFacilitator.start_state()
    FakeEvmRpc.start_state()
    Process.put(:skills_x402_default_actor, Human.for_account(recipient))

    overrides = [
      admins: [@founder_did],
      techtree_pilot_founder_privy_id: @founder_did,
      techtree_pilot_treasury: @treasury,
      techtree_factory_operator_token: @operator_token,
      techtree_x402_facilitator: FakeFacilitator,
      techtree_arc_x402_facilitator: FakeFacilitator,
      techtree_evm_rpc: FakeEvmRpc,
      techtree_rpc_poll_attempts: 3,
      techtree_rpc_poll_interval_ms: 0,
      techtree_skills_promo_price_cents: 100,
      techtree_skills_promo_diagnostic_fee_cents: 0,
      techtree_skills_promo_max_slots: 20,
      techtree_skills_promo_cogs_cap_cents: 500,
      techtree_skills_promo_campaign_cogs_ceiling_cents: 500_000,
      techtree_skills_x402_auto_release: false,
      techtree_tempo_mpp_pull_only: false,
      techtree_fileverse_api_url: nil,
      techtree_fileverse_api_key: nil,
      techtree_fileverse_client: Regents.Techtree.Factory.Fileverse.HTTPClient,
      read_only: false
    ]

    for {key, value} <- overrides do
      prev = Application.fetch_env(:regents, key)
      Application.put_env(:regents, key, value)

      on_exit(fn ->
        case prev do
          {:ok, old} -> Application.put_env(:regents, key, old)
          :error -> Application.delete_env(:regents, key)
        end
      end)
    end

    prev_verifier = Application.fetch_env(:regent_payments, :receipt_verifier)
    Application.put_env(:regent_payments, :receipt_verifier, Regents.Test.FakeReceiptVerifier)

    on_exit(fn ->
      case prev_verifier do
        {:ok, old} -> Application.put_env(:regent_payments, :receipt_verifier, old)
        :error -> Application.delete_env(:regent_payments, :receipt_verifier)
      end

      Process.delete(:skills_x402_default_actor)
    end)

    :ok
  end

  describe "1. GET /api/v1/techtree/skills/uplift/x402 discovery" do
    test "returns 200 OK with x402 v2 discovery, Bazaar metadata, CORS expose headers, and zero COGS keys" do
      conn = call_endpoint(:get, "/api/v1/techtree/skills/uplift/x402")

      assert conn.status == 200
      assert get_resp_header(conn, "access-control-allow-origin") == ["*"]

      [expose] = get_resp_header(conn, "access-control-expose-headers")
      assert expose =~ "PAYMENT-REQUIRED"
      assert expose =~ "PAYMENT-RESPONSE"
      assert expose =~ "X-PAYMENT-RESPONSE"
      assert expose =~ "WWW-Authenticate"
      assert expose =~ "Payment-Receipt"
      assert expose =~ "X-Package-SHA256"

      body = Jason.decode!(conn.resp_body)
      assert body["available"] == true
      assert body["offer"] == "skills-pilot-x402-v1"
      assert body["recipient_account_required"] == false
      assert body["authentication"]["required"] == false
      assert body["authentication"]["optional"] == true
      assert body["price_usdc"] == "1.00"
      assert body["price_atomic"] == @price_atomic
      assert body["network"] == USDC.network()
      assert body["asset"] == USDC.asset()
      assert body["pay_to"] == @treasury
      assert body["x402_version"] == 2
      assert body["scheme"] == "exact"
      assert body["endpoints"]["base_x402"] =~ "/api/v1/techtree/skills/uplift/x402"
      assert body["endpoints"]["tempo_mpp"] =~ "/api/v1/techtree/skills/uplift/mpp"
      assert is_list(body["rails"])
      rail_ids = Enum.map(body["rails"], & &1["id"])
      assert rail_ids == ["base_x402", "arc_usdc"]

      arc_rail = Enum.find(body["rails"], &(&1["id"] == "arc_usdc"))
      assert arc_rail["network"] == "eip155:5042"
      assert arc_rail["asset"] == PaymentRails.arc_asset()
      assert arc_rail["circle_domain"] == 26
      assert arc_rail["price_atomic"] == @price_atomic
      assert arc_rail["price_native_wei"] == "1000000000000000000"

      assert is_map(body["archive_requirements"])
      assert body["archive_requirements"]["max_bytes"] == 5_242_880

      assert body["refund_policy"]["diagnostic_fee_usdc"] == "0.00"
      assert body["refund_policy"]["no_gain_refund_usdc"] == "1.00"
      assert body["refund_policy"]["failure_refund_usdc"] == "1.00"
      assert body["refund_policy"]["prepaid_max_usdc"] == "1.00"

      assert is_map(body["bazaar"]["info"])
      assert is_map(body["bazaar"]["schema"])
      assert is_map(body["instructions"]["step_1"])
      assert is_map(body["instructions"]["step_2"])
      assert is_map(body["instructions"]["step_3"])
      assert_no_internal_cost_keys(body)
    end

    test "clean alias GET /api/v1/techtree/skills/uplift and GET /mpp return rail-scoped discovery with zero COGS keys" do
      conn = call_endpoint(:get, "/api/v1/techtree/skills/uplift")

      assert conn.status == 200
      body = Jason.decode!(conn.resp_body)
      assert body["available"] == true
      assert body["offer"] == "skills-pilot-x402-v1"
      assert body["recipient_account_required"] == false
      assert body["endpoint"] =~ "/api/v1/techtree/skills/uplift"
      refute body["endpoint"] =~ "/uplift/x402"
      assert Enum.map(body["rails"], & &1["id"]) == ["base_x402", "tempo_mpp", "arc_usdc"]

      tempo_rail = Enum.find(body["rails"], &(&1["id"] == "tempo_mpp"))
      assert tempo_rail["network"] == "eip155:4217"
      assert tempo_rail["asset"] == PaymentRails.tempo_asset()
      assert tempo_rail["price_atomic"] == @price_atomic
      assert_no_internal_cost_keys(body)

      mpp_conn = call_endpoint(:get, "/api/v1/techtree/skills/uplift/mpp")
      assert mpp_conn.status == 200
      mpp_body = Jason.decode!(mpp_conn.resp_body)
      assert mpp_body["mode"] == "mpp"
      assert mpp_body["network"] == "eip155:4217"
      assert mpp_body["asset"] == PaymentRails.tempo_asset()
      assert Enum.map(mpp_body["rails"], & &1["id"]) == ["tempo_mpp", "arc_usdc"]
      assert_no_internal_cost_keys(mpp_body)
    end

    test "reports available: false when treasury is unconfigured" do
      Application.delete_env(:regents, :techtree_pilot_treasury)

      conn = call_endpoint(:get, "/api/v1/techtree/skills/uplift/x402")
      assert conn.status == 200

      body = Jason.decode!(conn.resp_body)
      assert body["available"] == false
      assert body["pay_to"] == nil
    end
  end

  describe "2. POST invalid archive -> 422 at $0 cost" do
    test "rejects paid-missing, malformed, incomplete, and digest-mismatched archives before facilitator or RPC" do
      # Missing archive WITH a payment header -> 422 at $0 cost (never settles empty submission)
      sig_header = build_payment_header(unique_nonce())

      conn1 =
        call_json(
          :post,
          "/api/v1/techtree/skills/uplift/x402",
          %{},
          [{"payment-signature", sig_header}],
          actor: :none
        )

      assert conn1.status == 422
      assert Jason.decode!(conn1.resp_body)["error"]["code"] == "missing_materials"
      assert get_resp_header(conn1, "payment-required") == []

      # Bad base64
      conn2 =
        call_json(:post, "/api/v1/techtree/skills/uplift/x402", %{
          "material_archive_base64" => "%%%not-base64%%%"
        })

      assert conn2.status == 422

      # Valid gzip tar but missing cases/
      bad_tgz = [{"skill/SKILL.md", "# Only SKILL"}] |> make_raw_tar() |> :zlib.gzip()

      conn3 =
        call_json(:post, "/api/v1/techtree/skills/uplift/x402", %{
          "material_archive_base64" => Base.encode64(bad_tgz)
        })

      assert conn3.status == 422

      # Valid archive but wrong material_sha256
      good_tgz = valid_skills_pilot_tgz("mismatch")

      conn4 =
        call_json(:post, "/api/v1/techtree/skills/uplift/x402", %{
          "material_archive_base64" => Base.encode64(good_tgz),
          "material_sha256" => String.duplicate("a", 64)
        })

      assert conn4.status == 422
      assert Jason.decode!(conn4.resp_body)["error"]["code"] == "material_sha256_mismatch"

      assert FakeFacilitator.counts() == %{verify: 0, settle: 0}
    end
  end

  describe "3. POST valid archive unpaid -> 402 with PAYMENT-REQUIRED + WWW-Authenticate (dual-rail)" do
    test "returns 402 with Base + Arc x402 accepts, Tempo + Arc MPP challenges, and passes PaymentEndpoint.analyze_wire/1" do
      tgz = valid_skills_pilot_tgz("unpaid")
      sha = Package.sha256(tgz)

      conn =
        call_json(:post, "/api/v1/techtree/skills/uplift", %{
          "material_archive_base64" => Base.encode64(tgz),
          "material_sha256" => sha,
          "title" => "Triage Skill Uplift"
        })

      assert conn.status == 402
      assert get_resp_header(conn, "access-control-allow-origin") == ["*"]
      assert get_resp_header(conn, "cache-control") == ["no-store"]
      assert [vary] = get_resp_header(conn, "vary")
      assert vary =~ "Authorization"
      assert [expose] = get_resp_header(conn, "access-control-expose-headers")
      assert expose =~ "PAYMENT-REQUIRED"
      assert expose =~ "WWW-Authenticate"
      assert expose =~ "Payment-Receipt"

      [encoded_required] = get_resp_header(conn, "payment-required")
      assert {:ok, decoded} = PaymentRequired.decode(encoded_required)
      assert decoded["x402Version"] == 2
      assert [base_accept, arc_accept] = decoded["accepts"]

      assert base_accept["scheme"] == "exact"
      assert base_accept["network"] == USDC.network()
      assert base_accept["asset"] == USDC.asset()
      assert base_accept["payTo"] == @treasury
      assert base_accept["amount"] == @price_atomic
      assert base_accept["maxTimeoutSeconds"] == 300
      assert base_accept["extra"] == USDC.signing_domain()

      assert arc_accept["scheme"] == "exact"
      assert arc_accept["network"] == "eip155:5042"
      assert arc_accept["asset"] == PaymentRails.arc_asset()
      assert arc_accept["payTo"] == @treasury
      assert arc_accept["amount"] == @price_atomic
      assert arc_accept["maxTimeoutSeconds"] == 300
      assert arc_accept["extra"] == %{"name" => "USDC", "version" => "2"}
      assert is_map(decoded["extensions"]["bazaar"])

      www_auth_headers = get_resp_header(conn, "www-authenticate")
      assert length(www_auth_headers) == 2

      assert Enum.any?(
               www_auth_headers,
               &(&1 =~ ~s(method="tempo") and &1 =~ ~s(intent="charge"))
             )

      assert Enum.any?(www_auth_headers, &(&1 =~ ~s(method="arc") and &1 =~ ~s(intent="charge")))

      # Run Patchbay's live wire conformance analyzer against this exact 402 + OPTIONS capture
      pf_conn = call_endpoint(:options, "/api/v1/techtree/skills/uplift")
      assert pf_conn.status == 204

      analysis =
        PaymentEndpoint.analyze_wire(%{
          url: "https://regents.sh/api/v1/techtree/skills/uplift",
          method: "POST",
          status: conn.status,
          headers: conn.resp_headers,
          body: conn.resp_body,
          preflight: %{status: pf_conn.status, headers: pf_conn.resp_headers}
        })

      assert analysis.verdict == :pass
      assert analysis.detected_protocols == ["x402", "mpp"]
      assert analysis.x402.accepts_valid? == true
      assert analysis.x402.accepts_count == 2
      assert analysis.mpp.valid? == true
      assert analysis.mpp.count == 2
      assert Enum.all?(analysis.mpp.challenges, & &1.valid?)
      assert analysis.cors.preflight_ok == true
      assert Enum.any?(analysis.checks, &(&1.code == "dual_protocol" and &1.level == :pass))
      refute Enum.any?(analysis.checks, &(&1.code == "dual_price_mismatch"))
      refute Enum.any?(analysis.checks, &(&1.level == :fail))

      body = Jason.decode!(conn.resp_body)
      assert body["status"] == "payment_required"
      assert body["offer"] == "skills-pilot-x402-v1"
      assert body["price_usdc"] == "1.00"
      assert body["material_sha256"] == sha
      assert body["material_size"] == byte_size(tgz)
      assert length(body["mpp_challenges"]) == 2
      assert body["refund_policy"]["diagnostic_fee_usdc"] == "0.00"
      assert body["refund_policy"]["no_gain_refund_usdc"] == "1.00"
      assert body["refund_policy"]["failure_refund_usdc"] == "1.00"
      assert_no_internal_cost_keys(body)

      assert FakeFacilitator.counts() == %{verify: 0, settle: 0}
      assert FakeEvmRpc.calls() == []
    end
  end

  describe "4. POST valid archive + valid payment -> 201 + OrderBridge visibility + refund eligibility" do
    test "settles once, returns 201 with PAYMENT-RESPONSE and zero COGS keys, and exposes order to OrderBridge" do
      GoldenPathDB.in_rollback(fn ->
        tgz = valid_skills_pilot_tgz("paid-e2e")
        sha = Package.sha256(tgz)
        nonce = unique_nonce()
        sig_header = build_payment_header(nonce)

        conn =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift/x402",
            %{
              "material_archive_base64" => Base.encode64(tgz),
              "material_sha256" => sha,
              "title" => "Autonomous Triage Skill",
              "success" => "Raise held-out exact-match pass rate above baseline",
              "customer_company" => "Agentic Labs",
              "customer_contact_name" => "Bot Buyer",
              "customer_contact_email" => "bot@agenticlabs.test"
            },
            [{"payment-signature", sig_header}]
          )

        assert conn.status == 201
        assert [encoded_response] = get_resp_header(conn, "payment-response")
        assert {:ok, payment_resp} = PaymentResponse.decode(encoded_response)
        assert payment_resp["success"] == true
        assert is_binary(payment_resp["transaction"])

        body = Jason.decode!(conn.resp_body)
        assert body["offer"] == "skills-pilot-x402-v1"
        assert body["state"] == "paid"
        assert body["payer_wallet"] == @payer
        assert body["treasury_wallet"] == @treasury
        assert body["payment_transaction_hash"] == String.downcase(payment_resp["transaction"])
        assert body["material_sha256"] == sha
        assert body["material_size"] == byte_size(tgz)
        assert is_binary(body["paid_at"])
        assert body["status_url"] =~ "/api/v1/techtree/skills/uplift/x402/#{body["order_id"]}"
        assert is_binary(body["status_token"])
        assert body["refund_policy"]["no_gain_refund_usdc"] == "1.00"
        assert_no_internal_cost_keys(body)

        assert FakeFacilitator.counts() == %{verify: 1, settle: 1}

        # Verify OrderBridge (`GET /api/v1/techtree/factory/orders?state=paid`) immediately sees it
        bridge_conn =
          call_endpoint(
            :get,
            "/api/v1/techtree/factory/orders?state=paid",
            [{"authorization", "Bearer #{@operator_token}"}]
          )

        assert bridge_conn.status == 200
        %{"orders" => bridge_orders} = Jason.decode!(bridge_conn.resp_body)
        order_id = body["order_id"]
        bridge_order = Enum.find(bridge_orders, &(&1["id"] == order_id))
        assert bridge_order != nil
        assert bridge_order["offer"] == "skills-pilot-x402-v1"
        assert bridge_order["kind"] == "skill"
        assert bridge_order["quote_cents"] == 100
        assert bridge_order["cogs_cap_cents"] == 500
        assert bridge_order["manual_started_at"] != nil
        assert bridge_order["success"] == "Raise held-out exact-match pass rate above baseline"
        assert bridge_order["runbook"]["mode"] == "auto"
        assert bridge_order["runbook"]["auto_deliver"] == false
        assert bridge_order["runbook"]["max_gpu_cents"] == 500

        # Verify PilotInvoice.refund/1 & refund_due bridge endpoint work on terminal failure
        {:ok, db_order} = Factory.get_bridge_order(order_id, actor: %SystemActor{})
        assert Order.skills_x402?(db_order)
        assert Order.managed_pilot?(db_order)
        assert Order.pilot?(db_order)
        assert Order.skills_pilot?(db_order)
        assert is_integer(db_order.human_account_id)

        {:ok, failed} =
          Factory.fail_order(db_order, %{external_job_id: "job-x402-fail-1"},
            actor: %SystemActor{}
          )

        assert failed.state == :failed
        assert failed.refund_cents == 100
        assert failed.amount_due_cents == 0

        refund = PilotInvoice.refund(failed)
        assert refund != nil
        assert refund.status == "due"
        assert refund.from == @treasury
        assert refund.to == @payer
        assert refund.amount_usdc_micro == 1_000_000

        refund_conn =
          call_endpoint(
            :get,
            "/api/v1/techtree/factory/orders?state=refund_due",
            [{"authorization", "Bearer #{@operator_token}"}]
          )

        assert refund_conn.status == 200
        %{"orders" => refund_orders} = Jason.decode!(refund_conn.resp_body)
        assert Enum.any?(refund_orders, &(&1["id"] == order_id))
      end)
    end

    test "rejects a replayed settlement tx_hash with 409 payment_replayed even under a fresh authorization nonce" do
      GoldenPathDB.in_rollback(fn ->
        tgz = valid_skills_pilot_tgz("replayed-tx")
        sha = Package.sha256(tgz)
        reused_tx = "0x" <> Base.encode16(:crypto.strong_rand_bytes(32), case: :lower)

        # Pre-claim the canonical network+tx replay key as if already settled by another rail/order.
        assert :ok =
                 ETSCache.put_new(
                   SkillsX402Controller.replay_cache_name(),
                   "skills:tx:#{USDC.network()}:#{reused_tx}",
                   {:bound, sha}
                 )

        FakeFacilitator.set_results(%{
          settle_result:
            {:ok,
             %{
               status: 200,
               body: %{
                 "success" => true,
                 "transaction" => reused_tx,
                 "network" => USDC.network(),
                 "payer" => @payer
               }
             }}
        })

        conn =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift/x402",
            %{
              "material_archive_base64" => Base.encode64(tgz),
              "material_sha256" => sha,
              "title" => "Replayed Settlement Tx Guard"
            },
            [{"payment-signature", build_payment_header(unique_nonce())}]
          )

        assert conn.status == 409
        body = Jason.decode!(conn.resp_body)
        assert body["error"]["code"] == "payment_replayed"
      end)
    end
  end

  describe "5. Replay rejection & structural guards" do
    test "rejects replayed EIP-3009 authorization with 409 without calling facilitator again" do
      GoldenPathDB.in_rollback(fn ->
        tgz = valid_skills_pilot_tgz("replay")
        nonce = unique_nonce()
        sig_header = build_payment_header(nonce)
        payload = %{"material_archive_base64" => Base.encode64(tgz)}

        conn1 =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift/x402",
            payload,
            [{"payment-signature", sig_header}]
          )

        assert conn1.status == 201
        assert FakeFacilitator.counts() == %{verify: 1, settle: 1}

        conn2 =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift/x402",
            payload,
            [{"payment-signature", sig_header}]
          )

        assert conn2.status == 409
        assert Jason.decode!(conn2.resp_body)["error"]["code"] == "payment_replayed"
        assert FakeFacilitator.counts() == %{verify: 1, settle: 1}
      end)
    end

    test "releases replay claim on pre-settlement verification failure, but keeps claim on ambiguous settle error" do
      GoldenPathDB.in_rollback(fn ->
        tgz = valid_skills_pilot_tgz("verify-fail")
        nonce_retry = unique_nonce()
        sig_retry = build_payment_header(nonce_retry)
        payload = %{"material_archive_base64" => Base.encode64(tgz)}

        FakeFacilitator.set_results(%{
          verify_result:
            {:ok,
             %{status: 200, body: %{"isValid" => false, "invalidReason" => "insufficient_funds"}}}
        })

        conn_fail =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift/x402",
            payload,
            [{"payment-signature", sig_retry}]
          )

        assert conn_fail.status == 402
        assert FakeFacilitator.counts() == %{verify: 1, settle: 0}

        # Same nonce can retry cleanly after pre-settlement verify failure
        FakeFacilitator.set_results(%{
          verify_result: {:ok, %{status: 200, body: %{"isValid" => true}}}
        })

        conn_ok =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift/x402",
            payload,
            [{"payment-signature", sig_retry}]
          )

        assert conn_ok.status == 201
        assert FakeFacilitator.counts() == %{verify: 2, settle: 1}

        # Ambiguous settlement timeout keeps claim held so retry returns 409
        nonce_timeout = unique_nonce()
        sig_timeout = build_payment_header(nonce_timeout)
        FakeFacilitator.set_results(%{settle_result: {:error, :timeout}})

        conn_timeout =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift/x402",
            payload,
            [{"payment-signature", sig_timeout}]
          )

        assert conn_timeout.status == 502

        conn_replay_after_timeout =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift/x402",
            payload,
            [{"payment-signature", sig_timeout}]
          )

        assert conn_replay_after_timeout.status == 409
        assert FakeFacilitator.counts() == %{verify: 3, settle: 2}
      end)
    end

    test "rejects payer == treasury and wrong amount before touching facilitator" do
      tgz = valid_skills_pilot_tgz("bad-payment")
      payload = %{"material_archive_base64" => Base.encode64(tgz)}

      self_pay_header = build_payment_header(unique_nonce(), from: @treasury)

      conn1 =
        call_json(:post, "/api/v1/techtree/skills/uplift/x402", payload, [
          {"payment-signature", self_pay_header}
        ])

      assert conn1.status == 402

      underpay_header = build_payment_header(unique_nonce(), value: "500000")

      conn2 =
        call_json(:post, "/api/v1/techtree/skills/uplift/x402", payload, [
          {"payment-signature", underpay_header}
        ])

      assert conn2.status == 402
      assert FakeFacilitator.counts() == %{verify: 0, settle: 0}
    end
  end

  describe "6. GET /api/v1/techtree/skills/uplift/x402/:id status auth" do
    test "authenticates Bearer and x-order-status-token, blocks invalid/mismatched tokens with 401, and 404s unknown orders" do
      GoldenPathDB.in_rollback(fn ->
        tgz = valid_skills_pilot_tgz("status-read")
        sig = build_payment_header(unique_nonce())

        create_conn =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift/x402",
            %{"material_archive_base64" => Base.encode64(tgz)},
            [{"payment-signature", sig}]
          )

        assert create_conn.status == 201
        receipt = Jason.decode!(create_conn.resp_body)
        order_id = receipt["order_id"]
        token = receipt["status_token"]

        # Valid Bearer token
        conn_bearer =
          call_endpoint(
            :get,
            "/api/v1/techtree/skills/uplift/x402/#{order_id}",
            [{"authorization", "Bearer #{token}"}]
          )

        assert conn_bearer.status == 200
        status_body = Jason.decode!(conn_bearer.resp_body)
        assert status_body["order_id"] == order_id
        assert status_body["offer"] == "skills-pilot-x402-v1"
        assert status_body["state"] == "paid"
        assert status_body["payer_wallet"] == @payer
        assert status_body["accepted_max_usdc"] == "1.00"
        assert status_body["diagnostic_fee_usdc"] == "0.00"
        assert status_body["refund"]["status"] == "none"
        assert status_body["delivery"]["verdict"] == nil
        assert_no_internal_cost_keys(status_body)

        # Valid x-order-status-token header
        conn_header =
          call_endpoint(
            :get,
            "/api/v1/techtree/skills/uplift/x402/#{order_id}",
            [{"x-order-status-token", token}]
          )

        assert conn_header.status == 200

        # Missing token -> 401
        conn_missing = call_endpoint(:get, "/api/v1/techtree/skills/uplift/x402/#{order_id}")
        assert conn_missing.status == 401

        # Invalid token -> 401
        conn_invalid =
          call_endpoint(
            :get,
            "/api/v1/techtree/skills/uplift/x402/#{order_id}",
            [{"authorization", "Bearer invalid.token.value"}]
          )

        assert conn_invalid.status == 401

        # Token for different order id -> 401
        other_id = Ecto.UUID.generate()

        conn_wrong_order =
          call_endpoint(
            :get,
            "/api/v1/techtree/skills/uplift/x402/#{other_id}",
            [{"authorization", "Bearer #{token}"}]
          )

        assert conn_wrong_order.status == 401

        # Valid token for non-existent order -> 404
        ghost_id = Ecto.UUID.generate()

        ghost_token =
          Phoenix.Token.sign(Endpoint, SkillsX402Controller.status_token_salt(), %{
            order_id: ghost_id,
            payer_wallet: @payer
          })

        conn_not_found =
          call_endpoint(
            :get,
            "/api/v1/techtree/skills/uplift/x402/#{ghost_id}",
            [{"authorization", "Bearer #{ghost_token}"}]
          )

        assert conn_not_found.status == 404

        # Verify Factory.get_x402_skills_order/1 never loads staff/COGS fields
        {:ok, public_order} = Factory.get_x402_skills_order(order_id)
        assert match?(%Ash.NotLoaded{}, public_order.cogs_cap_cents)
        assert match?(%Ash.NotLoaded{}, public_order.cogs_limit_cents)
        assert match?(%Ash.NotLoaded{}, public_order.staged_verdict)
      end)
    end
  end

  describe "7. Unconfigured treasury -> 503" do
    test "fails closed with 503 on POST when treasury is not configured" do
      Application.delete_env(:regents, :techtree_pilot_treasury)
      tgz = valid_skills_pilot_tgz("unconfigured")

      conn =
        call_json(:post, "/api/v1/techtree/skills/uplift/x402", %{
          "material_archive_base64" => Base.encode64(tgz)
        })

      assert conn.status == 503
      assert Jason.decode!(conn.resp_body)["error"]["code"] == "x402_not_configured"
      assert FakeFacilitator.counts() == %{verify: 0, settle: 0}
    end
  end

  describe "8. Tempo Mainnet (eip155:4217) MPP USDC.e rail" do
    test "settles via Authorization: Payment (type: hash) on /api/v1/techtree/skills/uplift, returns Payment-Receipt, OrderBridge visibility, and Tempo refund metadata" do
      GoldenPathDB.in_rollback(fn ->
        tgz = valid_skills_pilot_tgz("tempo-hash")
        sha = Package.sha256(tgz)
        tx_hash = unique_tx_hash("tempo-hash-1")
        now_ts = System.system_time(:second)

        FakeEvmRpc.set_handler(
          mock_rpc_handler(%{
            chain_id: 4217,
            block_timestamp: now_ts - 15,
            receipts: %{
              tx_hash =>
                erc20_receipt(
                  tx_hash,
                  PaymentRails.tempo_asset(),
                  @payer,
                  @treasury,
                  1_000_000,
                  3
                )
            }
          })
        )

        challenge = fetch_mpp_challenge(tgz, "tempo")
        auth_header = build_mpp_auth_header(challenge, %{"type" => "hash", "hash" => tx_hash})

        conn =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift",
            %{
              "material_archive_base64" => Base.encode64(tgz),
              "material_sha256" => sha,
              "title" => "Tempo MPP Skill Uplift"
            },
            [{"authorization", auth_header}]
          )

        assert conn.status == 201
        assert [encoded_receipt] = get_resp_header(conn, "payment-receipt")
        receipt = decode_b64url_json!(encoded_receipt)
        assert receipt["status"] == "success"
        assert receipt["method"] == "tempo"
        assert receipt["reference"] == tx_hash
        assert receipt["challengeId"] == challenge["id"]
        assert receipt["network"] == "eip155:4217"
        assert receipt["asset"] == PaymentRails.tempo_asset()
        assert receipt["amount"] == @price_atomic
        assert receipt["payer"] == @payer
        assert is_binary(receipt["timestamp"])

        body = Jason.decode!(conn.resp_body)
        assert body["state"] == "paid"
        assert body["payment_rail"] == "tempo_mpp"
        assert body["payment_network"] == "eip155:4217"
        assert body["payment_reference"] == "tempo:mpp:usdc_e:" <> tx_hash
        assert body["payment_transaction_hash"] == tx_hash
        assert body["payer_wallet"] == @payer
        assert body["status_url"] =~ "/api/v1/techtree/skills/uplift/#{body["order_id"]}"
        assert_no_internal_cost_keys(body)

        # Status read works on clean alias /api/v1/techtree/skills/uplift/:id
        status_conn =
          call_endpoint(
            :get,
            "/api/v1/techtree/skills/uplift/#{body["order_id"]}",
            [{"authorization", "Bearer #{body["status_token"]}"}]
          )

        assert status_conn.status == 200
        status_body = Jason.decode!(status_conn.resp_body)
        assert status_body["payment_reference"] == "tempo:mpp:usdc_e:" <> tx_hash

        # OrderBridge sees the Tempo-paid order immediately
        bridge_conn =
          call_endpoint(
            :get,
            "/api/v1/techtree/factory/orders?state=paid",
            [{"authorization", "Bearer #{@operator_token}"}]
          )

        assert bridge_conn.status == 200
        %{"orders" => bridge_orders} = Jason.decode!(bridge_conn.resp_body)
        assert Enum.any?(bridge_orders, &(&1["id"] == body["order_id"]))

        # PilotInvoice.refund/1 carries exact Tempo rail metadata on terminal failure
        {:ok, db_order} = Factory.get_bridge_order(body["order_id"], actor: %SystemActor{})
        assert db_order.payment_reference == "tempo:mpp:usdc_e:" <> tx_hash
        assert db_order.payment_log_index == 3

        {:ok, failed} =
          Factory.fail_order(db_order, %{external_job_id: "job-tempo-fail"},
            actor: %SystemActor{}
          )

        refund = PilotInvoice.refund(failed)
        assert refund.status == "due"
        assert refund.rail == "tempo_mpp"
        assert refund.network == "eip155:4217"
        assert refund.chain_id == 4217
        assert refund.asset == PaymentRails.tempo_asset()
        assert refund.from == @treasury
        assert refund.to == @payer
        assert refund.amount_usdc_micro == 1_000_000

        # Replay of the same Tempo tx hash is rejected with 409
        replay_conn =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift",
            %{"material_archive_base64" => Base.encode64(tgz)},
            [{"authorization", auth_header}]
          )

        assert replay_conn.status == 409
        assert Jason.decode!(replay_conn.resp_body)["error"]["code"] == "payment_replayed"
      end)
    end

    test "broadcasts and verifies Tempo MPP (type: transaction) and blocks replay via both transaction and resulting hash" do
      GoldenPathDB.in_rollback(fn ->
        tgz = valid_skills_pilot_tgz("tempo-rawtx")
        tx_hash = unique_tx_hash("tempo-rawtx-1")
        raw_tx = "0x02f870" <> String.duplicate("ab", 40)
        now_ts = System.system_time(:second)

        FakeEvmRpc.set_handler(
          mock_rpc_handler(%{
            chain_id: 4217,
            block_timestamp: now_ts - 5,
            broadcast_tx_hash: tx_hash,
            receipts: %{
              tx_hash =>
                erc20_receipt(
                  tx_hash,
                  PaymentRails.tempo_asset(),
                  @payer,
                  @treasury,
                  1_000_000,
                  1
                )
            }
          })
        )

        challenge = fetch_mpp_challenge(tgz, "tempo")

        # Also exercise top-level method/payload tolerance with valid HMAC challenge
        top_level_cred =
          %{
            "id" => challenge["id"],
            "method" => "tempo",
            "intent" => "charge",
            "expires" => challenge["expires"],
            "request" => challenge["request_base64url"],
            "payload" => %{"type" => "transaction", "signature" => raw_tx}
          }
          |> Jason.encode!()
          |> Base.url_encode64(padding: false)

        conn =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift",
            %{"material_archive_base64" => Base.encode64(tgz)},
            [{"authorization", "Payment " <> top_level_cred}]
          )

        assert conn.status == 201
        assert [encoded_receipt] = get_resp_header(conn, "payment-receipt")
        receipt = decode_b64url_json!(encoded_receipt)
        assert receipt["method"] == "tempo"
        assert receipt["reference"] == tx_hash

        assert Enum.any?(FakeEvmRpc.calls(), fn {_url, method, params} ->
                 method == "eth_sendRawTransaction" and params == [raw_tx]
               end)

        # Replaying the resulting hash is blocked with 409
        hash_header = build_mpp_auth_header(challenge, %{"type" => "hash", "hash" => tx_hash})

        replay_hash =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift",
            %{"material_archive_base64" => Base.encode64(tgz)},
            [{"authorization", hash_header}]
          )

        assert replay_hash.status == 409
      end)
    end

    test "fails closed on forged challenge ID, expired challenge, wrong chain ID, wrong token, underpayment, and stale block" do
      tgz = valid_skills_pilot_tgz("tempo-neg")
      payload = %{"material_archive_base64" => Base.encode64(tgz)}
      challenge = fetch_mpp_challenge(tgz, "tempo")
      tx_hash = unique_tx_hash("tempo-neg-1")
      now_ts = System.system_time(:second)

      # 1. Forged challenge ID fails closed before touching RPC
      forged = Map.put(challenge, "id", "mpp_forged_challenge_id")

      conn_forged =
        call_json(:post, "/api/v1/techtree/skills/uplift", payload, [
          {"authorization", build_mpp_auth_header(forged, %{"type" => "hash", "hash" => tx_hash})}
        ])

      assert conn_forged.status == 402
      assert FakeEvmRpc.calls() == []

      # 2. Expired challenge (valid HMAC but past expires) fails closed before touching RPC
      secret = Application.fetch_env!(:regents, Endpoint)[:secret_key_base]

      past_expires =
        DateTime.add(DateTime.utc_now(), -60, :second)
        |> DateTime.truncate(:second)
        |> DateTime.to_iso8601()

      expired_id =
        PaymentRails.compute_challenge_id(
          secret,
          "tempo",
          "charge",
          past_expires,
          challenge["request_base64url"]
        )

      expired_ch = Map.merge(challenge, %{"id" => expired_id, "expires" => past_expires})

      conn_expired =
        call_json(:post, "/api/v1/techtree/skills/uplift", payload, [
          {"authorization",
           build_mpp_auth_header(expired_ch, %{"type" => "hash", "hash" => tx_hash})}
        ])

      assert conn_expired.status == 402
      assert FakeEvmRpc.calls() == []

      auth_header = build_mpp_auth_header(challenge, %{"type" => "hash", "hash" => tx_hash})

      # 3. Wrong chain ID (Base 8453 instead of Tempo 4217)
      FakeEvmRpc.set_handler(
        mock_rpc_handler(%{
          chain_id: 8453,
          block_timestamp: now_ts - 10,
          receipts: %{
            tx_hash =>
              erc20_receipt(
                tx_hash,
                PaymentRails.tempo_asset(),
                @payer,
                @treasury,
                1_000_000,
                0
              )
          }
        })
      )

      assert call_json(:post, "/api/v1/techtree/skills/uplift", payload, [
               {"authorization", auth_header}
             ]).status == 402

      # 4. Wrong token address
      FakeEvmRpc.set_handler(
        mock_rpc_handler(%{
          chain_id: 4217,
          block_timestamp: now_ts - 10,
          receipts: %{
            tx_hash => erc20_receipt(tx_hash, USDC.asset(), @payer, @treasury, 1_000_000, 0)
          }
        })
      )

      assert call_json(:post, "/api/v1/techtree/skills/uplift", payload, [
               {"authorization", auth_header}
             ]).status == 402

      # 5. Insufficient amount
      FakeEvmRpc.set_handler(
        mock_rpc_handler(%{
          chain_id: 4217,
          block_timestamp: now_ts - 10,
          receipts: %{
            tx_hash =>
              erc20_receipt(
                tx_hash,
                PaymentRails.tempo_asset(),
                @payer,
                @treasury,
                999_999,
                0
              )
          }
        })
      )

      assert call_json(:post, "/api/v1/techtree/skills/uplift", payload, [
               {"authorization", auth_header}
             ]).status == 402

      # 6. Stale block (> 24 hours old)
      FakeEvmRpc.set_handler(
        mock_rpc_handler(%{
          chain_id: 4217,
          block_timestamp: now_ts - 90_000,
          receipts: %{
            tx_hash =>
              erc20_receipt(
                tx_hash,
                PaymentRails.tempo_asset(),
                @payer,
                @treasury,
                1_000_000,
                0
              )
          }
        })
      )

      assert call_json(:post, "/api/v1/techtree/skills/uplift", payload, [
               {"authorization", auth_header}
             ]).status == 402

      # 7. Self-payment (from == treasury)
      FakeEvmRpc.set_handler(
        mock_rpc_handler(%{
          chain_id: 4217,
          block_timestamp: now_ts - 10,
          receipts: %{
            tx_hash =>
              erc20_receipt(
                tx_hash,
                PaymentRails.tempo_asset(),
                @treasury,
                @treasury,
                1_000_000,
                0
              )
          }
        })
      )

      assert call_json(:post, "/api/v1/techtree/skills/uplift", payload, [
               {"authorization", auth_header}
             ]).status == 402

      # 8. Invalid archive fails with 422 BEFORE touching RPC even when MPP Authorization is present
      FakeEvmRpc.start_state()

      conn_bad_archive =
        call_json(:post, "/api/v1/techtree/skills/uplift", %{}, [{"authorization", auth_header}])

      assert conn_bad_archive.status == 422
      assert FakeEvmRpc.calls() == []
    end
  end

  describe "9. Circle Arc Mainnet (eip155:5042) USDC rails (MPP ERC-20, native 18-dec, direct header/body, and x402)" do
    test "verifies Arc MPP ERC-20 6-dec Transfer, native 18-dec transfer, X-Arc-Tx-Hash, and blocks Arc Testnet (5042002) & replays" do
      GoldenPathDB.in_rollback(fn ->
        tgz = valid_skills_pilot_tgz("arc-rails")
        now_ts = System.system_time(:second)
        erc20_tx = unique_tx_hash("arc-erc20-1")
        native_tx = unique_tx_hash("arc-native-1")
        direct_tx = unique_tx_hash("arc-direct-1")

        FakeEvmRpc.set_handler(
          mock_rpc_handler(%{
            chain_id: 5042,
            block_timestamp: now_ts - 20,
            receipts: %{
              erc20_tx =>
                erc20_receipt(
                  erc20_tx,
                  PaymentRails.arc_asset(),
                  @payer,
                  @treasury,
                  1_000_000,
                  2
                ),
              native_tx => empty_logs_receipt(native_tx),
              direct_tx =>
                erc20_receipt(
                  direct_tx,
                  PaymentRails.arc_asset(),
                  @payer,
                  @treasury,
                  1_000_000,
                  0
                )
            },
            transactions: %{
              native_tx => %{
                "hash" => native_tx,
                "from" => @payer,
                "to" => @treasury,
                "value" => "0x" <> Integer.to_string(1_000_000_000_000_000_000, 16)
              }
            }
          })
        )

        # Path B1: Authorization: Payment (method="arc", ERC-20 6-dec Transfer)
        arc_challenge = fetch_mpp_challenge(tgz, "arc")

        arc_erc20_auth =
          build_mpp_auth_header(arc_challenge, %{"type" => "hash", "hash" => erc20_tx})

        conn_erc20 =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift",
            %{"material_archive_base64" => Base.encode64(tgz)},
            [{"authorization", arc_erc20_auth}]
          )

        assert conn_erc20.status == 201
        assert [encoded_receipt] = get_resp_header(conn_erc20, "payment-receipt")
        receipt = decode_b64url_json!(encoded_receipt)
        assert receipt["status"] == "success"
        assert receipt["method"] == "arc"
        assert receipt["network"] == "eip155:5042"
        assert receipt["asset"] == PaymentRails.arc_asset()
        assert receipt["reference"] == erc20_tx
        assert receipt["payer"] == @payer

        erc20_body = Jason.decode!(conn_erc20.resp_body)
        assert erc20_body["payment_rail"] == "arc_usdc"
        assert erc20_body["payment_reference"] == "arc:usdc:" <> erc20_tx
        assert_no_internal_cost_keys(erc20_body)

        # Cross-path replay via X-Arc-Tx-Hash is rejected with 409
        cross_replay =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift",
            %{"material_archive_base64" => Base.encode64(tgz)},
            [{"x-arc-tx-hash", erc20_tx}]
          )

        assert cross_replay.status == 409

        # Path B2: Authorization: Payment (method="arc", native 18-dec Arc USDC transfer)
        arc_native_auth =
          build_mpp_auth_header(arc_challenge, %{"type" => "hash", "hash" => native_tx})

        conn_native =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift",
            %{"material_archive_base64" => Base.encode64(tgz)},
            [{"authorization", arc_native_auth}]
          )

        assert conn_native.status == 201
        native_body = Jason.decode!(conn_native.resp_body)
        assert native_body["payment_rail"] == "arc_usdc"
        assert native_body["payment_transaction_hash"] == native_tx
        assert native_body["payment_reference"] == "arc:usdc:" <> native_tx

        # OrderBridge sees native Arc order & PilotInvoice.refund/1 carries Arc rail metadata
        {:ok, db_native} =
          Factory.get_bridge_order(native_body["order_id"], actor: %SystemActor{})

        {:ok, failed_arc} =
          Factory.fail_order(db_native, %{external_job_id: "job-arc-fail"}, actor: %SystemActor{})

        refund = PilotInvoice.refund(failed_arc)
        assert refund.rail == "arc_usdc"
        assert refund.network == "eip155:5042"
        assert refund.chain_id == 5042
        assert refund.asset == PaymentRails.arc_asset()
        assert refund.to == @payer

        # Path B3: Direct JSON arc_tx_hash
        conn_direct =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift",
            %{
              "material_archive_base64" => Base.encode64(tgz),
              "arc_tx_hash" => direct_tx
            }
          )

        assert conn_direct.status == 201
        assert [_] = get_resp_header(conn_direct, "payment-receipt")

        # Arc Testnet (chain_id 5042002) is strictly rejected!
        testnet_tx = unique_tx_hash("arc-testnet-1")

        FakeEvmRpc.set_handler(
          mock_rpc_handler(%{
            chain_id: 5_042_002,
            block_timestamp: now_ts - 5,
            receipts: %{
              testnet_tx =>
                erc20_receipt(
                  testnet_tx,
                  PaymentRails.arc_asset(),
                  @payer,
                  @treasury,
                  1_000_000,
                  0
                )
            }
          })
        )

        conn_testnet =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift",
            %{"material_archive_base64" => Base.encode64(tgz)},
            [{"x-arc-tx-hash", testnet_tx}]
          )

        assert conn_testnet.status == 402
        assert Jason.decode!(conn_testnet.resp_body)["error"]["message"] =~ "chain ID"

        # Underpaid native Arc USDC (< 1 * 10^18 wei) is rejected with 402
        underpaid_native_tx = unique_tx_hash("arc-native-underpaid")

        FakeEvmRpc.set_handler(
          mock_rpc_handler(%{
            chain_id: 5042,
            block_timestamp: now_ts - 5,
            receipts: %{underpaid_native_tx => empty_logs_receipt(underpaid_native_tx)},
            transactions: %{
              underpaid_native_tx => %{
                "hash" => underpaid_native_tx,
                "from" => @payer,
                "to" => @treasury,
                "value" => "0x" <> Integer.to_string(999_000_000_000_000_000, 16)
              }
            }
          })
        )

        assert call_json(
                 :post,
                 "/api/v1/techtree/skills/uplift",
                 %{"material_archive_base64" => Base.encode64(tgz)},
                 [{"x-arc-tx-hash", underpaid_native_tx}]
               ).status == 402

        # Arc MPP (type: transaction) broadcasts and settles cleanly
        arc_raw_tx = "0x02f871" <> String.duplicate("cd", 40)
        arc_bcast_tx = unique_tx_hash("arc-bcast-1")

        FakeEvmRpc.set_handler(
          mock_rpc_handler(%{
            chain_id: 5042,
            block_timestamp: now_ts - 5,
            broadcast_tx_hash: arc_bcast_tx,
            receipts: %{
              arc_bcast_tx =>
                erc20_receipt(
                  arc_bcast_tx,
                  PaymentRails.arc_asset(),
                  @payer,
                  @treasury,
                  1_000_000,
                  0
                )
            }
          })
        )

        arc_tx_auth =
          build_mpp_auth_header(arc_challenge, %{
            "type" => "transaction",
            "signature" => arc_raw_tx
          })

        conn_arc_bcast =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift",
            %{"material_archive_base64" => Base.encode64(tgz)},
            [{"authorization", arc_tx_auth}]
          )

        assert conn_arc_bcast.status == 201
        assert [bcast_receipt_b64] = get_resp_header(conn_arc_bcast, "payment-receipt")
        assert decode_b64url_json!(bcast_receipt_b64)["reference"] == arc_bcast_tx
      end)
    end

    test "settles Arc USDC via x402 PAYMENT-SIGNATURE (eip155:5042) with PAYMENT-RESPONSE and arc:x402:usdc payment_reference" do
      GoldenPathDB.in_rollback(fn ->
        tgz = valid_skills_pilot_tgz("arc-x402")
        nonce = unique_nonce()

        sig_header =
          build_payment_header(nonce,
            network: "eip155:5042",
            asset: PaymentRails.arc_asset(),
            extra: PaymentRails.arc_signing_domain()
          )

        conn =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift",
            %{"material_archive_base64" => Base.encode64(tgz)},
            [{"payment-signature", sig_header}]
          )

        assert conn.status == 201
        assert [encoded_response] = get_resp_header(conn, "payment-response")
        assert {:ok, payment_resp} = PaymentResponse.decode(encoded_response)
        assert payment_resp["success"] == true
        assert payment_resp["network"] == "eip155:5042"

        body = Jason.decode!(conn.resp_body)
        assert body["payment_rail"] == "arc_x402"
        assert body["payment_network"] == "eip155:5042"

        assert body["payment_reference"] ==
                 "arc:x402:usdc:" <> String.downcase(payment_resp["transaction"])

        assert_no_internal_cost_keys(body)

        {:ok, db_order} = Factory.get_bridge_order(body["order_id"], actor: %SystemActor{})

        {:ok, failed} =
          Factory.fail_order(db_order, %{external_job_id: "job-arc-x402-fail"},
            actor: %SystemActor{}
          )

        refund = PilotInvoice.refund(failed)
        assert refund.rail == "arc_x402"
        assert refund.network == "eip155:5042"
        assert refund.chain_id == 5042
        assert refund.asset == PaymentRails.arc_asset()

        # Replay of the same Arc x402 signature is blocked with 409
        replay_conn =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift",
            %{"material_archive_base64" => Base.encode64(tgz)},
            [{"payment-signature", sig_header}]
          )

        assert replay_conn.status == 409
      end)
    end
  end

  describe "10. Permissionless /x402 & /mpp endpoints" do
    test "empty unpaid probes return HTTP 402 and satisfy PaymentEndpoint.analyze_wire/1" do
      for {path, expected_protocols} <- [
            {"/api/v1/techtree/skills/uplift", ["x402", "mpp"]},
            {"/api/v1/techtree/skills/uplift/x402", ["x402"]},
            {"/api/v1/techtree/skills/uplift/mpp", ["mpp"]}
          ] do
        conn = call_json(:post, path, %{}, [], actor: :none)
        assert conn.status == 402

        pf_conn = call_endpoint(:options, path)
        assert pf_conn.status == 204

        analysis =
          PaymentEndpoint.analyze_wire(%{
            url: "https://regents.sh" <> path,
            method: "POST",
            status: conn.status,
            headers: conn.resp_headers,
            body: conn.resp_body,
            preflight: %{status: pf_conn.status, headers: pf_conn.resp_headers}
          })

        assert analysis.verdict == :pass,
               "expected :pass for #{path}, got #{inspect(analysis.checks)}"

        assert Enum.sort(analysis.detected_protocols) == Enum.sort(expected_protocols)
      end

      assert FakeFacilitator.counts() == %{verify: 0, settle: 0}
      assert FakeEvmRpc.calls() == []
    end

    test "wallet-only Base x402 settles, delivers, and downloads verified .tar.gz" do
      GoldenPathDB.in_rollback(fn ->
        founder = %Admin{privy_user_id: @founder_did}
        anon_payer = "0x4444444444444444444444444444444444444444"
        tgz = valid_skills_pilot_tgz("permissionless-x402")
        sha = Package.sha256(tgz)
        sig_header = build_payment_header(unique_nonce(), from: anon_payer)

        create_conn =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift/x402",
            %{
              "material_archive_base64" => Base.encode64(tgz),
              "material_sha256" => sha,
              "title" => "Permissionless Base x402 Skill"
            },
            [{"payment-signature", sig_header}],
            actor: :none,
            raw_body: true
          )

        assert create_conn.status == 201
        assert [pr] = get_resp_header(create_conn, "payment-response")
        assert get_resp_header(create_conn, "x-payment-response") == [pr]

        created = Jason.decode!(create_conn.resp_body)
        order_id = created["order_id"]
        status_token = created["status_token"]
        assert created["payer_wallet"] == anon_payer
        assert created["preferred_model"] == "gemini-4-neon"

        assert created["package_download_url"] =~
                 "/api/v1/techtree/skills/uplift/x402/#{order_id}/package"

        {:ok, db_order} = Factory.get_x402_skills_order(order_id)
        assert is_nil(db_order.human_account_id)

        # Claim -> Stage -> Deliver via founder handoff without requiring human_account_id
        {:ok, bridge_order} = Factory.get_bridge_order(order_id, actor: %SystemActor{})
        assert is_nil(bridge_order.human_account_id)

        {:ok, claimed} = Factory.claim_order(bridge_order, actor: %SystemActor{})
        job_id = Ecto.UUID.generate()
        pkg_bytes = build_skills_delivery_package(order_id, job_id)
        pkg_sha = Package.sha256(pkg_bytes)

        {:ok, staged_order} =
          Factory.stage_pilot(
            claimed,
            %{
              job_id: job_id,
              sha256: pkg_sha,
              bytes: pkg_bytes,
              run_status: %{
                "cap_cents" => 500,
                "reserved_cents" => 300,
                "accounted_cents" => 210,
                "stop_reason" => "completed",
                "restarts" => 0,
                "sessions" => [
                  %{
                    "index" => 0,
                    "reserved_cents" => 300,
                    "accounted_cents" => 210,
                    "seconds" => 180,
                    "stop_confirmed" => true
                  }
                ]
              }
            },
            actor: %SystemActor{}
          )

        assert staged_order.state == :review

        assert {:ok, delivered_order} =
                 Factory.handoff_pilot(
                   staged_order,
                   %{
                     handoff_explanation: "Verified uplift ready for permissionless download.",
                     include_trace: false
                   },
                   actor: founder
                 )

        assert delivered_order.state == :delivered
        assert is_nil(delivered_order.delivered_project_id)

        # Status exposes package_download_url and package endpoint streams exact verified bytes
        status_conn =
          call_endpoint(
            :get,
            "/api/v1/techtree/skills/uplift/x402/#{order_id}",
            [{"authorization", "Bearer #{status_token}"}]
          )

        assert status_conn.status == 200
        status_body = Jason.decode!(status_conn.resp_body)
        assert status_body["state"] == "delivered"

        assert status_body["delivery"]["package_download_url"] =~
                 "/api/v1/techtree/skills/uplift/x402/#{order_id}/package"

        dl_conn =
          call_endpoint(
            :get,
            "/api/v1/techtree/skills/uplift/x402/#{order_id}/package",
            [{"authorization", "Bearer #{status_token}"}]
          )

        assert dl_conn.status == 200
        assert get_resp_header(dl_conn, "x-package-sha256") == [pkg_sha]
        assert dl_conn.resp_body == pkg_bytes
      end)
    end

    test "Tempo MPP (/mpp) accepts inline JSON and mppx object challenge.request" do
      GoldenPathDB.in_rollback(fn ->
        inline_payload = %{
          "title" => "Inline Tempo Skill",
          "skill_md" => "# Inline Skill\nAlways return the exact verified token.\n",
          "cases" => [
            %{"id" => "c1", "prompt" => "What is 2+2?", "answer" => "4", "wrong" => "5"},
            %{"id" => "c2", "prompt" => "What is 3+3?", "answer" => "6", "wrong" => "7"},
            %{"id" => "c3", "prompt" => "What is 4+4?", "answer" => "8", "wrong" => "9"}
          ],
          "references" => %{"notes.md" => "# Reference\nCheck arithmetic carefully.\n"}
        }

        # 1. Unpaid preflight on /mpp validates inline JSON and returns single Tempo MPP challenge
        pre_conn =
          call_json(:post, "/api/v1/techtree/skills/uplift/mpp", inline_payload, [], actor: :none)

        assert pre_conn.status == 402
        assert get_resp_header(pre_conn, "payment-required") == []
        assert [www_auth] = get_resp_header(pre_conn, "www-authenticate")
        assert www_auth =~ ~s(method="tempo")
        assert www_auth =~ ~s(intent="charge")

        pre_body = Jason.decode!(pre_conn.resp_body)
        assert is_binary(pre_body["material_sha256"])
        assert [challenge] = pre_body["mpp_challenges"]
        assert challenge["request"]["methodDetails"]["feePayer"] == false

        assert challenge["request"]["methodDetails"]["memo"] ==
                 "0x" <> pre_body["material_sha256"]

        assert challenge["request"]["decimals"] == 6

        # 2. Retry using wevm/mppx-style credential where challenge.request is a decoded JSON object
        tx_hash = unique_tx_hash("tempo-inline-mppx")
        tempo_payer = "0x5555555555555555555555555555555555555555"

        FakeEvmRpc.set_handler(
          mock_rpc_handler(%{
            chain_id: PaymentRails.tempo_chain_id(),
            block_timestamp: System.system_time(:second) - 30,
            receipts: %{
              tx_hash =>
                erc20_memo_receipt(
                  tx_hash,
                  PaymentRails.tempo_asset(),
                  tempo_payer,
                  @treasury,
                  1_000_000,
                  challenge["request"]["methodDetails"]["memo"],
                  0
                )
            }
          })
        )

        mppx_cred = %{
          "challenge" => %{
            "id" => challenge["id"],
            "realm" => challenge["realm"],
            "method" => challenge["method"],
            "intent" => challenge["intent"],
            "expires" => challenge["expires"],
            "request" => challenge["request"]
          },
          "payload" => %{"type" => "hash", "hash" => tx_hash}
        }

        auth_header =
          "Payment " <> (mppx_cred |> Jason.encode!() |> Base.url_encode64(padding: false))

        paid_conn =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift/mpp",
            inline_payload,
            [{"authorization", auth_header}],
            actor: :none
          )

        assert paid_conn.status == 201
        assert [receipt_b64] = get_resp_header(paid_conn, "payment-receipt")
        receipt = decode_b64url_json!(receipt_b64)
        assert receipt["status"] == "success"
        assert receipt["method"] == "tempo"
        assert receipt["reference"] == tx_hash

        created = Jason.decode!(paid_conn.resp_body)
        assert created["payment_rail"] == "tempo_mpp"
        assert created["payer_wallet"] == tempo_payer
        assert created["preferred_model"] == "gemini-4-neon"

        assert created["status_url"] =~
                 "/api/v1/techtree/skills/uplift/mpp/#{created["order_id"]}"
      end)
    end

    test "CDP HTTP 400 X402.Facilitator.Error returns 402 payment_rejected" do
      FakeFacilitator.set_results(%{
        verify_result:
          {:error,
           %X402.Facilitator.Error{
             type: :http_error,
             status: 400,
             body: %{
               "isValid" => false,
               "invalidReason" => "invalid_exact_evm_payload_signature",
               "invalidMessage" => "invalid signature"
             }
           }}
      })

      tgz = valid_skills_pilot_tgz("cdp-400")
      sig_header = build_payment_header(unique_nonce(), from: @payer)

      conn =
        call_json(
          :post,
          "/api/v1/techtree/skills/uplift/x402",
          %{"material_archive_base64" => Base.encode64(tgz)},
          [{"payment-signature", sig_header}],
          actor: :none
        )

      assert conn.status == 402
      body = Jason.decode!(conn.resp_body)
      assert body["error"]["code"] == "payment_rejected"
      assert body["error"]["message"] =~ "signature could not be verified"
      assert FakeFacilitator.counts() == %{verify: 1, settle: 0}
    end

    test "linked account settles once, completes DeliverPackage handoff, and downloads verified package with matching SHA-256" do
      GoldenPathDB.in_rollback(fn ->
        recipient = GoldenPathDB.seed_human_account(wallet_address: @payer)
        actor = Human.for_account(recipient)
        founder = %Admin{privy_user_id: @founder_did}

        tgz = valid_skills_pilot_tgz("linked-deliver")
        sha = Package.sha256(tgz)
        sig_header = build_payment_header(unique_nonce())

        create_conn =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift",
            %{
              "material_archive_base64" => Base.encode64(tgz),
              "material_sha256" => sha,
              "title" => "Linked Account Skill Uplift",
              "success" => "Raise held-out exact-match pass rate"
            },
            [{"payment-signature", sig_header}],
            actor: actor
          )

        assert create_conn.status == 201
        assert FakeFacilitator.counts() == %{verify: 1, settle: 1}

        receipt = Jason.decode!(create_conn.resp_body)
        order_id = receipt["order_id"]
        status_token = receipt["status_token"]

        # Package download before delivery fails cleanly with 409 package_not_delivered (GET & POST)
        pre_dl_conn =
          call_endpoint(
            :get,
            "/api/v1/techtree/skills/uplift/#{order_id}/package",
            [{"authorization", "Bearer #{status_token}"}]
          )

        assert pre_dl_conn.status == 409
        assert Jason.decode!(pre_dl_conn.resp_body)["error"]["code"] == "package_not_delivered"

        pre_post_conn =
          call_form(
            "/api/v1/techtree/skills/uplift/#{order_id}/package",
            %{"status_token" => status_token}
          )

        assert pre_post_conn.status == 409
        assert Jason.decode!(pre_post_conn.resp_body)["error"]["code"] == "package_not_delivered"

        # Claim -> Stage -> Handoff (DeliverPackage) succeeds because human_account_id is linked
        {:ok, db_order} = Factory.get_bridge_order(order_id, actor: %SystemActor{})
        assert db_order.human_account_id == recipient.id

        {:ok, claimed} = Factory.claim_order(db_order, actor: %SystemActor{})
        job_id = Ecto.UUID.generate()
        pkg_bytes = build_skills_delivery_package(claimed.id, job_id)
        pkg_sha = Package.sha256(pkg_bytes)

        {:ok, staged} =
          Factory.stage_pilot(
            claimed,
            %{
              job_id: job_id,
              sha256: pkg_sha,
              bytes: pkg_bytes,
              run_status: %{
                "cap_cents" => 500,
                "reserved_cents" => 300,
                "accounted_cents" => 210,
                "stop_reason" => "completed",
                "restarts" => 0,
                "sessions" => [
                  %{
                    "index" => 0,
                    "reserved_cents" => 300,
                    "accounted_cents" => 210,
                    "seconds" => 180,
                    "stop_confirmed" => true
                  }
                ]
              }
            },
            actor: %SystemActor{}
          )

        assert staged.state == :review

        {:ok, delivered} =
          Factory.handoff_pilot(
            staged,
            %{
              handoff_explanation: "Verified +33 pp uplift on held-out cases.",
              include_trace: false
            },
            actor: founder
          )

        assert delivered.state == :delivered
        assert delivered.amount_due_cents == 100
        assert delivered.refund_cents == 0
        assert is_binary(delivered.delivered_project_id)

        # Status endpoint exposes package_download_url, account_package_url, and browser_download_url
        status_conn =
          call_endpoint(
            :get,
            "/api/v1/techtree/skills/uplift/#{order_id}",
            [{"authorization", "Bearer #{status_token}"}]
          )

        assert status_conn.status == 200
        status_body = Jason.decode!(status_conn.resp_body)
        assert status_body["state"] == "delivered"
        assert status_body["delivery"]["verdict"] == "improved"
        assert status_body["delivery"]["delivered_project_id"] == delivered.delivered_project_id

        assert status_body["delivery"]["package_download_url"] =~
                 "/api/v1/techtree/skills/uplift/#{order_id}/package"

        assert status_body["delivery"]["account_package_url"] =~
                 "/api/v1/techtree/account/projects/#{delivered.delivered_project_id}/package"

        assert status_body["delivery"]["browser_download_url"] =~
                 "/techtree/account/projects/#{delivered.delivered_project_id}/package"

        assert_no_internal_cost_keys(status_body)

        # Unauthenticated or bad-token package downloads fail closed with 401
        assert call_endpoint(:get, "/api/v1/techtree/skills/uplift/#{order_id}/package").status ==
                 401

        assert call_endpoint(
                 :get,
                 "/api/v1/techtree/skills/uplift/#{order_id}/package",
                 [{"authorization", "Bearer invalid.token"}]
               ).status == 401

        # Authenticated status_token download streams the exact verified gzip archive + SHA-256
        dl_conn =
          call_endpoint(
            :get,
            "/api/v1/techtree/skills/uplift/#{order_id}/package",
            [{"authorization", "Bearer #{status_token}"}]
          )

        assert dl_conn.status == 200
        assert [ct] = get_resp_header(dl_conn, "content-type")
        assert String.starts_with?(ct, "application/gzip")
        assert get_resp_header(dl_conn, "x-package-sha256") == [pkg_sha]
        assert dl_conn.resp_body == pkg_bytes
        assert Package.sha256(dl_conn.resp_body) == pkg_sha

        # x402 alias + x-order-status-token header also downloads the identical package
        dl_alias =
          call_endpoint(
            :get,
            "/api/v1/techtree/skills/uplift/x402/#{order_id}/package",
            [{"x-order-status-token", status_token}]
          )

        assert dl_alias.status == 200
        assert get_resp_header(dl_alias, "x-package-sha256") == [pkg_sha]
        assert Package.sha256(dl_alias.resp_body) == pkg_sha

        # GET must never accept status_token in URL query strings
        assert call_endpoint(
                 :get,
                 "/api/v1/techtree/skills/uplift/#{order_id}/package?status_token=#{URI.encode_www_form(status_token)}"
               ).status == 401

        # POST form submission routes through :download_package identically to GET :package
        for path <- [
              "/api/v1/techtree/skills/uplift/#{order_id}/package",
              "/api/v1/techtree/skills/uplift/x402/#{order_id}/package",
              "/api/v1/techtree/skills/uplift/mpp/#{order_id}/package"
            ] do
          assert call_form(path, %{}).status == 401
          assert call_form(path, %{"status_token" => "invalid.token"}).status == 401

          post_dl = call_form(path, %{"status_token" => status_token})
          assert post_dl.status == 200
          assert [post_ct] = get_resp_header(post_dl, "content-type")
          assert String.starts_with?(post_ct, "application/gzip")
          assert get_resp_header(post_dl, "x-package-sha256") == [pkg_sha]
          assert post_dl.resp_body == pkg_bytes
          assert Package.sha256(post_dl.resp_body) == pkg_sha
        end

        # Linked human account also owns the delivered project directly
        owned_pkg = Projects.get_my_package!(delivered.delivered_project_id, actor: actor)
        assert owned_pkg.package_sha256 == pkg_sha
        assert owned_pkg.package == pkg_bytes
      end)
    end
  end

  describe "12. Auto-release (:review -> :delivered) and $20 COGS cap for skills-pilot-x402-v1" do
    test "defaults COGS cap to $10 (1000c), supports up to $20 (2000c), and auto-releases verified x402 packages without founder handoff" do
      alias Regents.Techtree.Factory.SkillsX402Promo

      GoldenPathDB.in_rollback(fn ->
        Application.delete_env(:regents, :techtree_skills_promo_cogs_cap_cents)
        Application.delete_env(:regents, :techtree_skills_x402_auto_release)

        assert SkillsX402Promo.cogs_cap_cents() == 1_000
        assert SkillsX402Promo.max_cogs_cap_cents() == 2_000
        # Defaults to false for controlled cohort rollout before enabling unattended release
        assert SkillsX402Promo.auto_release?() == false

        Application.put_env(:regents, :techtree_skills_x402_auto_release, true)
        assert SkillsX402Promo.auto_release?() == true

        Application.put_env(:regents, :techtree_skills_promo_cogs_cap_cents, 2_000)
        assert SkillsX402Promo.cogs_cap_cents() == 2_000

        # Permissionless wallet-only buyer pays $1.00 USDC on /x402
        anon_wallet = "0x3333333333333333333333333333333333333333"
        tgz = valid_skills_pilot_tgz("auto-release-20usd")
        nonce = "0x" <> Base.encode16(:crypto.strong_rand_bytes(32), case: :lower)
        payment_header = build_payment_header(nonce, from: anon_wallet)

        create_conn =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift/x402",
            %{
              "material_archive_base64" => Base.encode64(tgz),
              "preferred_model" => "qwen3-8b",
              "title" => "Auto-Release E2E Skill"
            },
            [{"payment-signature", payment_header}],
            actor: :none
          )

        assert create_conn.status == 201
        receipt = Jason.decode!(create_conn.resp_body)
        order_id = receipt["order_id"]
        status_token = receipt["status_token"]
        assert_no_internal_cost_keys(receipt)

        # Operator bridge sees $20 (2000c) COGS cap and claims immediately
        list_conn =
          call_endpoint(
            :get,
            "/api/v1/techtree/factory/orders?state=paid",
            [{"authorization", "Bearer #{@operator_token}"}]
          )

        assert list_conn.status == 200
        paid_orders = Jason.decode!(list_conn.resp_body)["orders"]
        bridged = Enum.find(paid_orders, &(&1["id"] == order_id))
        assert bridged["cogs_cap_cents"] == 2_000
        assert bridged["runbook"]["max_gpu_cents"] == 2_000
        assert bridged["preferred_model"] == "qwen3-8b"
        assert bridged["eval_hf_model"] == "Qwen/Qwen3-8B"
        assert bridged["recommended_gpu"] == "L4"

        claim_conn =
          call_endpoint(
            :post,
            "/api/v1/techtree/factory/orders/#{order_id}/claim",
            [{"authorization", "Bearer #{@operator_token}"}]
          )

        assert claim_conn.status == 200

        # Factory delivers verified package -> auto-releases directly to :delivered
        job_id = Ecto.UUID.generate()
        pkg_bytes = build_skills_delivery_package(order_id, job_id)
        pkg_sha = Package.sha256(pkg_bytes)

        deliver_payload = %{
          "job_id" => job_id,
          "sha256" => pkg_sha,
          "size_bytes" => byte_size(pkg_bytes),
          "filename" => "package.tar.gz",
          "archive_base64" => Base.encode64(pkg_bytes),
          "run_status" => %{
            "cap_cents" => 2_000,
            "reserved_cents" => 400,
            "accounted_cents" => 320,
            "stop_reason" => "plateau",
            "restarts" => 0,
            "sessions" => [
              %{
                "index" => 1,
                "reserved_cents" => 400,
                "accounted_cents" => 320,
                "seconds" => 600,
                "stop_confirmed" => true
              }
            ]
          }
        }

        deliver_conn =
          call_json(
            :post,
            "/api/v1/techtree/factory/orders/#{order_id}/deliver",
            deliver_payload,
            [{"authorization", "Bearer #{@operator_token}"}],
            actor: :none,
            raw_body: true
          )

        assert deliver_conn.status == 200
        deliver_body = Jason.decode!(deliver_conn.resp_body)
        assert deliver_body["status"] == "staged"
        assert deliver_body["order_state"] == "delivered"
        assert deliver_body["auto_released"] == true
        assert deliver_body["idempotent"] == false

        # Idempotent replay on already-delivered order remains 200 OK
        replay_conn =
          call_json(
            :post,
            "/api/v1/techtree/factory/orders/#{order_id}/deliver",
            deliver_payload,
            [{"authorization", "Bearer #{@operator_token}"}],
            actor: :none,
            raw_body: true
          )

        assert replay_conn.status == 200
        replay_body = Jason.decode!(replay_conn.resp_body)
        assert replay_body["status"] == "staged"
        assert replay_body["order_state"] == "delivered"
        assert replay_body["idempotent"] == true

        # Buyer immediately gets 200 OK on status and verified .tar.gz download with zero founder clicks
        status_conn =
          call_endpoint(
            :get,
            "/api/v1/techtree/skills/uplift/x402/#{order_id}",
            [{"authorization", "Bearer #{status_token}"}]
          )

        assert status_conn.status == 200
        status_body = Jason.decode!(status_conn.resp_body)
        assert status_body["state"] == "delivered"
        assert status_body["delivery"]["verdict"] == "improved"
        assert status_body["delivery"]["package_download_url"] =~ "/package"
        assert_no_internal_cost_keys(status_body)

        dl_conn =
          call_endpoint(
            :get,
            "/api/v1/techtree/skills/uplift/x402/#{order_id}/package",
            [{"authorization", "Bearer #{status_token}"}]
          )

        assert dl_conn.status == 200
        assert get_resp_header(dl_conn, "x-package-sha256") == [pkg_sha]
        assert dl_conn.resp_body == pkg_bytes
      end)
    end

    test "SystemActor remains forbidden from calling release_pilot on non-x402 offers" do
      GoldenPathDB.in_rollback(fn ->
        founder = %Admin{privy_user_id: @founder_did}

        recipient =
          GoldenPathDB.seed_human_account(
            wallet_address: "0x4444444444444444444444444444444444444444"
          )

        {:ok, order} =
          Factory.open_pilot(
            %{
              human_account_id: recipient.id,
              lane: :skills,
              title: "Standard v3 Pilot",
              success: "Improve held-out score"
            },
            actor: founder
          )

        assert order.offer == "skills-pilot-v3"
        refute Order.can_release_pilot?(%SystemActor{}, order)
        assert Order.can_release_pilot?(founder, order)

        # Even if a non-x402 order reached :review with matching package bytes, SystemActor is forbidden
        job_id = Ecto.UUID.generate()
        pkg_bytes = build_skills_delivery_package(order.id, job_id)
        pkg_sha = Package.sha256(pkg_bytes)

        staged_v3 =
          struct!(order, state: :review, staged_sha256: pkg_sha, external_job_id: job_id)

        assert {:error, %Ash.Error.Forbidden{}} =
                 Order.release_pilot(
                   staged_v3,
                   %{
                     handoff_explanation: "Unauthorized system release attempt",
                     include_trace: false,
                     package_bytes: pkg_bytes,
                     expected_sha256: pkg_sha,
                     external_job_id: job_id
                   },
                   actor: %SystemActor{}
                 )
      end)
    end
  end

  defmodule FailingFileverseClient do
    def post_ddoc(_api_url, _api_key, _payload), do: {:error, {:http_status, 500}}
    def get_ddoc(_api_url, _api_key, _ddoc_id), do: {:error, {:http_status, 500}}
  end

  describe "13. v2 protocol compliance, lost-response recovery, COGS ceiling, & failure modes" do
    test "recovers a dropped 201 Base x402 response across cold ETS restart and full slots, while rejecting changed payload or missing request_id" do
      GoldenPathDB.in_rollback(fn ->
        Application.put_env(:regents, :techtree_skills_promo_max_slots, 1)

        tgz = valid_skills_pilot_tgz("x402-lost-201")
        other_tgz = valid_skills_pilot_tgz("x402-changed-material")
        req_id = Ecto.UUID.generate()
        nonce = unique_nonce()
        sig_header = build_payment_header(nonce)

        payload = %{
          "material_archive_base64" => Base.encode64(tgz),
          "preferred_model" => "qwen3-8b",
          "request_id" => req_id
        }

        conn1 =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift/x402",
            payload,
            [{"payment-signature", sig_header}],
            actor: :none
          )

        assert conn1.status == 201
        first_body = Jason.decode!(conn1.resp_body)
        assert FakeFacilitator.counts() == %{verify: 1, settle: 1}

        # Simulate Fly restart wiping ETS replay cache AND promo slots now 1/1 full
        ETSCache.delete(
          SkillsX402Controller.replay_cache_name(),
          "x402:#{USDC.network()}:#{@payer}:#{nonce}"
        )

        # Retry exact credential + same request_id + same archive -> 201 recovery with 0 extra facilitator calls
        conn_recover =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift/x402",
            payload,
            [{"payment-signature", sig_header}],
            actor: :none
          )

        assert conn_recover.status == 201
        rec_body = Jason.decode!(conn_recover.resp_body)
        assert rec_body["order_id"] == first_body["order_id"]
        assert is_binary(rec_body["status_token"])
        assert FakeFacilitator.counts() == %{verify: 1, settle: 1}

        # Recovered status_token authorizes GET status
        st_conn =
          call_endpoint(
            :get,
            "/api/v1/techtree/skills/uplift/x402/#{rec_body["order_id"]}",
            [{"authorization", "Bearer #{rec_body["status_token"]}"}]
          )

        assert st_conn.status == 200

        # Same request_id + credential with changed archive -> 409 conflict
        conn_changed =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift/x402",
            %{
              "material_archive_base64" => Base.encode64(other_tgz),
              "preferred_model" => "qwen3-8b",
              "request_id" => req_id
            },
            [{"payment-signature", sig_header}],
            actor: :none
          )

        assert conn_changed.status == 409
        assert Jason.decode!(conn_changed.resp_body)["error"]["code"] == "payment_replayed"

        # Same credential without request_id -> 409 conflict
        conn_no_id =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift/x402",
            %{
              "material_archive_base64" => Base.encode64(tgz),
              "preferred_model" => "qwen3-8b"
            },
            [{"payment-signature", sig_header}],
            actor: :none
          )

        assert conn_no_id.status == 409
        assert FakeFacilitator.counts() == %{verify: 1, settle: 1}
      end)
    end

    test "enforces draft-tempo-charge-00 pull-only mode with memo, reconciles receipt_timeout without double-broadcast, and recovers dropped 201" do
      alias Regents.Techtree.Factory.SkillsX402Promo

      GoldenPathDB.in_rollback(fn ->
        Application.delete_env(:regents, :techtree_tempo_mpp_pull_only)
        assert SkillsX402Promo.tempo_pull_only?() == true

        tgz = valid_skills_pilot_tgz("tempo-pull-only")
        sha = Package.sha256(tgz)
        memo = "0x" <> sha
        tx_hash = unique_tx_hash("tempo-pull-reconcile")
        raw_tx = "0x02f870" <> String.duplicate("ef", 40)
        req_id = Ecto.UUID.generate()
        now_ts = System.system_time(:second)

        challenge = fetch_mpp_challenge(tgz, "tempo")
        assert get_in(challenge, ["request", "methodDetails", "memo"]) == memo
        assert get_in(challenge, ["request", "methodDetails", "supportedModes"]) == ["pull"]

        # 1. Push/hash credential is rejected with 402 per draft-tempo-charge-00
        hash_header = build_mpp_auth_header(challenge, %{"type" => "hash", "hash" => tx_hash})

        conn_hash =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift/mpp",
            %{"material_archive_base64" => Base.encode64(tgz), "request_id" => req_id},
            [{"authorization", hash_header}],
            actor: :none
          )

        assert conn_hash.status == 402
        assert Jason.decode!(conn_hash.resp_body)["error"]["message"] =~ "pull mode"
        assert FakeEvmRpc.calls() == []

        # 2. First pull submission broadcasts tx, but receipt polling times out -> 502 settlement_uncertain
        FakeEvmRpc.set_handler(
          mock_rpc_handler(%{
            chain_id: 4217,
            block_timestamp: now_ts - 5,
            broadcast_tx_hash: tx_hash,
            receipts: %{}
          })
        )

        tx_header =
          build_mpp_auth_header(challenge, %{"type" => "transaction", "signature" => raw_tx})

        payload = %{
          "material_archive_base64" => Base.encode64(tgz),
          "preferred_model" => "qwen3-8b",
          "request_id" => req_id
        }

        conn_timeout =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift/mpp",
            payload,
            [{"authorization", tx_header}],
            actor: :none
          )

        assert conn_timeout.status == 502
        assert Jason.decode!(conn_timeout.resp_body)["error"]["code"] == "settlement_uncertain"

        broadcasts_after_first =
          Enum.count(FakeEvmRpc.calls(), fn {_u, m, _p} -> m == "eth_sendRawTransaction" end)

        assert broadcasts_after_first == 1

        # 3. Transaction mines with matching TIP-20 TransferWithMemo -> retrying exact pull credential reconciles to 201 WITHOUT re-broadcasting!
        FakeEvmRpc.set_handler(
          mock_rpc_handler(%{
            chain_id: 4217,
            block_timestamp: now_ts - 5,
            broadcast_tx_hash: tx_hash,
            receipts: %{
              tx_hash =>
                erc20_memo_receipt(
                  tx_hash,
                  PaymentRails.tempo_asset(),
                  @payer,
                  @treasury,
                  1_000_000,
                  memo,
                  0
                )
            }
          })
        )

        conn_reconciled =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift/mpp",
            payload,
            [{"authorization", tx_header}],
            actor: :none
          )

        assert conn_reconciled.status == 201
        reconciled_body = Jason.decode!(conn_reconciled.resp_body)
        assert reconciled_body["payment_transaction_hash"] == tx_hash
        assert reconciled_body["payer_wallet"] == @payer

        broadcasts_after_reconcile =
          Enum.count(FakeEvmRpc.calls(), fn {_u, m, _p} -> m == "eth_sendRawTransaction" end)

        assert broadcasts_after_reconcile == 1

        # 4. Dropped 201 recovery with exact same pull credential + request_id returns original order_id with 0 extra broadcasts
        conn_recover =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift/mpp",
            payload,
            [{"authorization", tx_header}],
            actor: :none
          )

        assert conn_recover.status == 201
        assert Jason.decode!(conn_recover.resp_body)["order_id"] == reconciled_body["order_id"]

        broadcasts_after_recover =
          Enum.count(FakeEvmRpc.calls(), fn {_u, m, _p} -> m == "eth_sendRawTransaction" end)

        assert broadcasts_after_recover == 1
      end)
    end

    test "enforces aggregate campaign COGS ceiling with 410 promo_sold_out and zero internal cost key leaks" do
      GoldenPathDB.in_rollback(fn ->
        Application.put_env(:regents, :techtree_skills_promo_max_slots, 50)
        Application.put_env(:regents, :techtree_skills_promo_cogs_cap_cents, 1_000)
        Application.put_env(:regents, :techtree_skills_promo_campaign_cogs_ceiling_cents, 1_500)

        # First $1 order reserves 1000c COGS -> succeeds (1000 <= 1500)
        tgz1 = valid_skills_pilot_tgz("cogs-cap-1")

        conn1 =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift/x402",
            %{"material_archive_base64" => Base.encode64(tgz1)},
            [{"payment-signature", build_payment_header(unique_nonce())}],
            actor: :none
          )

        assert conn1.status == 201

        # Second order would push aggregate COGS to 2000c > 1500c ceiling -> 410 promo_sold_out at $0!
        tgz2 = valid_skills_pilot_tgz("cogs-cap-2")

        conn2 =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift/x402",
            %{"material_archive_base64" => Base.encode64(tgz2)},
            [{"payment-signature", build_payment_header(unique_nonce())}],
            actor: :none
          )

        assert conn2.status == 410
        body2 = Jason.decode!(conn2.resp_body)
        assert body2["error"]["code"] == "promo_sold_out"
        assert body2["promo"]["open"] == false
        assert body2["promo"]["slots_remaining"] == 0
        assert_no_internal_cost_keys(body2)
        assert FakeFacilitator.counts() == %{verify: 1, settle: 1}
      end)
    end

    test "keeps :delivered committed on Fileverse HTTP 500, delivers inconclusive with $1 refund due, and passes unpacked .tar.gz privacy audit" do
      GoldenPathDB.in_rollback(fn ->
        Application.put_env(:regents, :techtree_skills_x402_auto_release, true)
        Application.put_env(:regents, :techtree_fileverse_api_url, "https://fileverse.test")
        Application.put_env(:regents, :techtree_fileverse_api_key, "fv-test-key")
        Application.put_env(:regents, :techtree_fileverse_client, FailingFileverseClient)

        anon_wallet = "0x5555555555555555555555555555555555555555"
        tgz = valid_skills_pilot_tgz("inconclusive-fv-500")
        sig = build_payment_header(unique_nonce(), from: anon_wallet)

        create_conn =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift/x402",
            %{"material_archive_base64" => Base.encode64(tgz), "preferred_model" => "qwen3-8b"},
            [{"payment-signature", sig}],
            actor: :none
          )

        assert create_conn.status == 201

        %{"order_id" => order_id, "status_token" => status_token} =
          Jason.decode!(create_conn.resp_body)

        assert call_endpoint(
                 :post,
                 "/api/v1/techtree/factory/orders/#{order_id}/claim",
                 [{"authorization", "Bearer #{@operator_token}"}]
               ).status == 200

        job_id = Ecto.UUID.generate()
        pkg_bytes = build_skills_delivery_package(order_id, job_id, verdict: "inconclusive")
        pkg_sha = Package.sha256(pkg_bytes)

        deliver_conn =
          call_json(
            :post,
            "/api/v1/techtree/factory/orders/#{order_id}/deliver",
            %{
              "job_id" => job_id,
              "sha256" => pkg_sha,
              "size_bytes" => byte_size(pkg_bytes),
              "filename" => "package.tar.gz",
              "archive_base64" => Base.encode64(pkg_bytes)
            },
            [{"authorization", "Bearer #{@operator_token}"}],
            actor: :none,
            raw_body: true
          )

        assert deliver_conn.status == 200
        deliver_body = Jason.decode!(deliver_conn.resp_body)
        # Fileverse returned HTTP 500, yet DB delivery stays committed as :delivered
        assert deliver_body["order_state"] == "delivered"
        assert deliver_body["auto_released"] == true

        status_conn =
          call_endpoint(
            :get,
            "/api/v1/techtree/skills/uplift/x402/#{order_id}",
            [{"authorization", "Bearer #{status_token}"}]
          )

        assert status_conn.status == 200
        status_body = Jason.decode!(status_conn.resp_body)
        assert status_body["state"] == "delivered"
        assert status_body["amount_due_usdc"] == "0.00"
        assert status_body["refund"]["status"] == "due"
        assert status_body["refund"]["refund_usdc"] == "1.00"
        assert status_body["delivery"]["verdict"] == "diagnostic_only"
        assert_no_internal_cost_keys(status_body)

        # Buyer downloads complete .tar.gz; unpack EVERY entry and verify zero internal cost/CU keys
        dl_conn =
          call_endpoint(
            :get,
            "/api/v1/techtree/skills/uplift/x402/#{order_id}/package",
            [{"authorization", "Bearer #{status_token}"}]
          )

        assert dl_conn.status == 200
        assert get_resp_header(dl_conn, "x-package-sha256") == [pkg_sha]

        {:ok, entries} = :erl_tar.extract({:binary, dl_conn.resp_body}, [:compressed, :memory])
        assert length(entries) >= 7

        for {entry_name, entry_bytes} <- entries do
          name = to_string(entry_name)
          refute name =~ "spend_plateau"
          refute name =~ "improvement.json"
          refute entry_bytes =~ "cogs_cap_cents"
          refute entry_bytes =~ "accounted_cents"
          refute entry_bytes =~ "reserved_cents"
          refute entry_bytes =~ "provisional_cap_heuristic_cents"

          if String.ends_with?(name, ".json") do
            decoded = Jason.decode!(entry_bytes)
            refute PilotTrace.contains_cost_key?(decoded)
          end
        end
      end)
    end

    test "router splits GET .../package (:package) from POST .../package (:download_package) across all uplift aliases" do
      for path <- [
            "/api/v1/techtree/skills/uplift/00000000-0000-0000-0000-000000000001/package",
            "/api/v1/techtree/skills/uplift/x402/00000000-0000-0000-0000-000000000001/package",
            "/api/v1/techtree/skills/uplift/mpp/00000000-0000-0000-0000-000000000001/package"
          ] do
        get_info = Phoenix.Router.route_info(RegentsWeb.Router, "GET", path, "regents.sh")
        post_info = Phoenix.Router.route_info(RegentsWeb.Router, "POST", path, "regents.sh")

        assert get_info.plug == SkillsX402Controller
        assert get_info.plug_opts == :package
        assert get_info.pipe_through == [:techtree_api_download]

        assert post_info.plug == SkillsX402Controller
        assert post_info.plug_opts == :download_package
        assert post_info.pipe_through == [:techtree_api_download]
      end
    end
  end

  # Helpers

  defp call_form(path, form_params, headers \\ []) do
    conn =
      conn(:post, path, URI.encode_query(form_params))
      |> Map.put(:remote_ip, unique_remote_ip())
      |> put_req_header("content-type", "application/x-www-form-urlencoded")

    conn =
      Enum.reduce(headers, conn, fn {k, v}, acc ->
        put_req_header(acc, k, v)
      end)

    Endpoint.call(conn, Endpoint.init([]))
  end

  defp call_endpoint(method, path, headers \\ []) do
    conn =
      Enum.reduce(headers, conn(method, path), fn {k, v}, acc ->
        put_req_header(acc, k, v)
      end)
      |> Map.put(:remote_ip, unique_remote_ip())

    Endpoint.call(conn, Endpoint.init([]))
  end

  defp call_json(method, path, body, headers \\ [], opts \\ []) do
    body =
      if not Keyword.get(opts, :raw_body, false) and is_map(body) and
           Map.has_key?(body, "material_archive_base64") do
        body
        |> Map.put_new("preferred_model", "qwen3-8b")
        |> Map.put_new("collateral_urls", "none")
      else
        body
      end

    conn =
      conn(method, path, Jason.encode!(body))
      |> Map.put(:remote_ip, unique_remote_ip())
      |> put_req_header("content-type", "application/json")
      |> put_req_header("accept", "application/json")

    conn =
      Enum.reduce(headers, conn, fn {k, v}, acc ->
        put_req_header(acc, k, v)
      end)

    conn =
      case Keyword.get(opts, :actor, :default) do
        :none ->
          conn

        :default ->
          case Process.get(:skills_x402_default_actor) do
            nil -> conn
            actor -> assign(conn, :actor, actor)
          end

        actor ->
          assign(conn, :actor, actor)
      end

    Endpoint.call(conn, Endpoint.init([]))
  end

  defp unique_remote_ip do
    n = System.unique_integer([:positive])
    {198, 51, rem(div(n, 250), 250) + 1, rem(n, 250) + 1}
  end

  defp build_payment_header(nonce, opts \\ []) do
    now = System.system_time(:second)
    from = Keyword.get(opts, :from, @payer)
    to = Keyword.get(opts, :to, @treasury)
    value = Keyword.get(opts, :value, @price_atomic)
    network = Keyword.get(opts, :network, USDC.network())
    asset = Keyword.get(opts, :asset, USDC.asset())
    extra = Keyword.get(opts, :extra, USDC.signing_domain())

    payment = %{
      "x402Version" => 2,
      "accepted" => %{
        "scheme" => "exact",
        "network" => network,
        "amount" => @price_atomic,
        "asset" => asset,
        "payTo" => @treasury,
        "maxTimeoutSeconds" => 300,
        "extra" => extra
      },
      "payload" => %{
        "signature" => "0x" <> String.duplicate("a", 130),
        "authorization" => %{
          "from" => from,
          "to" => to,
          "value" => value,
          "validAfter" => Integer.to_string(now - 60),
          "validBefore" => Integer.to_string(now + 300),
          "nonce" => nonce
        }
      }
    }

    payment |> Jason.encode!() |> Base.encode64()
  end

  defp fetch_mpp_challenge(tgz, method) do
    conn =
      call_json(:post, "/api/v1/techtree/skills/uplift", %{
        "material_archive_base64" => Base.encode64(tgz)
      })

    assert conn.status == 402
    body = Jason.decode!(conn.resp_body)
    Enum.find(body["mpp_challenges"], &(&1["method"] == method))
  end

  defp build_mpp_auth_header(challenge, payload) do
    cred = %{
      "challenge" => %{
        "id" => challenge["id"],
        "method" => challenge["method"],
        "intent" => challenge["intent"],
        "expires" => challenge["expires"],
        "request" => challenge["request_base64url"]
      },
      "payload" => payload
    }

    "Payment " <> (cred |> Jason.encode!() |> Base.url_encode64(padding: false))
  end

  defp decode_b64url_json!(encoded) do
    {:ok, raw} = Base.url_decode64(encoded, padding: false)
    Jason.decode!(raw)
  end

  defp unique_tx_hash(label) do
    "0x" <>
      Base.encode16(
        :crypto.hash(:sha256, label <> ":" <> Base.encode16(:crypto.strong_rand_bytes(8))),
        case: :lower
      )
  end

  defp mock_rpc_handler(config) do
    chain_hex = "0x" <> Integer.to_string(config.chain_id, 16)
    block_ts_hex = "0x" <> Integer.to_string(config.block_timestamp, 16)
    receipts = Map.get(config, :receipts, %{})
    transactions = Map.get(config, :transactions, %{})
    broadcast_tx_hash = Map.get(config, :broadcast_tx_hash)

    fn _url, method, params ->
      case {method, params} do
        {"eth_chainId", []} ->
          {:ok, chain_hex}

        {"eth_sendRawTransaction", [_raw]} when is_binary(broadcast_tx_hash) ->
          {:ok, broadcast_tx_hash}

        {"eth_getTransactionReceipt", [hash]} ->
          {:ok, Map.get(receipts, String.downcase(hash))}

        {"eth_getTransactionByHash", [hash]} ->
          {:ok, Map.get(transactions, String.downcase(hash))}

        {"eth_getBlockByNumber", [_block, false]} ->
          {:ok, %{"timestamp" => block_ts_hex}}

        _ ->
          {:error, :rpc_unavailable}
      end
    end
  end

  describe "11. On-chain payment ownership binding (anti-front-running)" do
    test "blocks unsigned treasury watcher from stealing another buyer's Arc tx hash, then allows real payer via EIP-712 WalletProof" do
      GoldenPathDB.in_rollback(fn ->
        priv_key =
          "0x4c0883a69102937d6231471b5dbb6204fe5129617082792ae468d01a3f362318"

        {:ok, [alice_wallet]} = Ethers.Signer.Local.accounts(private_key: priv_key)
        alice_wallet = String.downcase(alice_wallet)

        alice_tgz = valid_skills_pilot_tgz("alice-real-skill")
        mallory_tgz = valid_skills_pilot_tgz("mallory-stolen-skill")
        tx_hash = unique_tx_hash("arc-front-run")

        FakeEvmRpc.set_handler(
          mock_rpc_handler(%{
            chain_id: PaymentRails.arc_chain_id(),
            block_timestamp: System.system_time(:second) - 10,
            receipts: %{
              tx_hash =>
                erc20_receipt(
                  tx_hash,
                  PaymentRails.arc_asset(),
                  alice_wallet,
                  @treasury,
                  1_000_000,
                  0
                )
            }
          })
        )

        # Mallory (unsigned) tries to claim Alice's tx hash for Mallory's Skill -> 401 payer_proof_required
        mallory_conn =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift",
            %{"material_archive_base64" => Base.encode64(mallory_tgz)},
            [{"x-arc-tx-hash", tx_hash}],
            actor: :none
          )

        assert mallory_conn.status == 401
        mallory_body = Jason.decode!(mallory_conn.resp_body)
        assert mallory_body["error"]["code"] == "payer_proof_required"
        assert is_binary(mallory_body["wallet_proof"]["challenge"])

        # Alice (unsigned) requests challenge for her own Skill, signs EIP-712 with her key, and claims -> 201
        alice_challenge_conn =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift",
            %{"material_archive_base64" => Base.encode64(alice_tgz)},
            [{"x-arc-tx-hash", tx_hash}],
            actor: :none
          )

        assert alice_challenge_conn.status == 401

        %{"wallet_proof" => %{"challenge" => challenge, "typed_data" => typed_data}} =
          Jason.decode!(alice_challenge_conn.resp_body)

        {:ok, digest} = RegentChain.Typed.digest(typed_data)
        priv_bytes = Ethers.Utils.hex_decode!(priv_key)
        {:ok, {r, s, recovery_id}} = Ethers.secp256k1_module().sign(digest, priv_bytes)
        signature = Ethers.Utils.hex_encode(r <> s <> <<recovery_id + 27>>)

        alice_claim_conn =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift",
            %{"material_archive_base64" => Base.encode64(alice_tgz)},
            [
              {"x-arc-tx-hash", tx_hash},
              {"x-payer-challenge", challenge},
              {"x-payer-signature", signature}
            ],
            actor: :none
          )

        assert alice_claim_conn.status == 201
        created = Jason.decode!(alice_claim_conn.resp_body)
        assert created["payer_wallet"] == alice_wallet
        assert created["material_sha256"] == Package.sha256(alice_tgz)
      end)
    end

    test "blocks signed-in stranger and mismatched TransferWithMemo archive without burning replay keys" do
      GoldenPathDB.in_rollback(fn ->
        alice_tgz = valid_skills_pilot_tgz("alice-memo-skill")
        mallory_tgz = valid_skills_pilot_tgz("mallory-memo-skill")
        alice_sha = Package.sha256(alice_tgz)
        stranger_account = GoldenPathDB.seed_human_account()
        stranger_actor = Human.for_account(stranger_account)
        tx_hash = unique_tx_hash("tempo-memo-theft")

        FakeEvmRpc.set_handler(
          mock_rpc_handler(%{
            chain_id: PaymentRails.tempo_chain_id(),
            block_timestamp: System.system_time(:second) - 10,
            receipts: %{
              tx_hash =>
                erc20_memo_receipt(
                  tx_hash,
                  PaymentRails.tempo_asset(),
                  @payer,
                  @treasury,
                  1_000_000,
                  "0x" <> alice_sha,
                  0
                )
            }
          })
        )

        # Signed-in Mallory submits Alice's memo-bound Tempo payment with Mallory's Skill -> 403 payer_mismatch
        mallory_challenge = fetch_mpp_challenge(mallory_tgz, "tempo")

        mallory_auth =
          build_mpp_auth_header(mallory_challenge, %{"type" => "hash", "hash" => tx_hash})

        mallory_conn =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift",
            %{"material_archive_base64" => Base.encode64(mallory_tgz)},
            [{"authorization", mallory_auth}],
            actor: stranger_actor
          )

        assert mallory_conn.status == 403
        assert Jason.decode!(mallory_conn.resp_body)["error"]["code"] == "payer_mismatch"

        # Alice (even unsigned!) submits her exact archive matching the on-chain TransferWithMemo -> 201
        alice_challenge = fetch_mpp_challenge(alice_tgz, "tempo")

        alice_auth =
          build_mpp_auth_header(alice_challenge, %{"type" => "hash", "hash" => tx_hash})

        alice_conn =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift",
            %{"material_archive_base64" => Base.encode64(alice_tgz)},
            [{"authorization", alice_auth}],
            actor: :none
          )

        assert alice_conn.status == 201
        assert Jason.decode!(alice_conn.resp_body)["material_sha256"] == alice_sha
      end)
    end
  end

  describe "12. Pre-settlement order reservation (record before settle)" do
    test "rejects duplicate request_id with 409 before calling facilitator settle and lets the buyer retry with a fresh request_id" do
      GoldenPathDB.in_rollback(fn ->
        tgz = valid_skills_pilot_tgz("dup-request-id")
        request_id = Ecto.UUID.generate()
        first_sig = build_payment_header(unique_nonce())

        conn1 =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift/x402",
            %{"material_archive_base64" => Base.encode64(tgz), "request_id" => request_id},
            [{"payment-signature", first_sig}]
          )

        assert conn1.status == 201
        assert FakeFacilitator.counts() == %{verify: 1, settle: 1}

        # Reuse the same request_id with a brand-new EIP-3009 authorization -> must fail
        # with 409 duplicate_request_id BEFORE calling facilitator_settle!
        second_nonce = unique_nonce()
        second_sig = build_payment_header(second_nonce)

        conn_dup =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift/x402",
            %{"material_archive_base64" => Base.encode64(tgz), "request_id" => request_id},
            [{"payment-signature", second_sig}]
          )

        assert conn_dup.status == 409
        assert Jason.decode!(conn_dup.resp_body)["error"]["code"] == "duplicate_request_id"
        assert FakeFacilitator.counts() == %{verify: 2, settle: 1}

        # Because settlement never ran and the replay claim was released, the buyer can
        # reuse that exact authorization with a new request_id and succeed!
        conn_retry =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift/x402",
            %{
              "material_archive_base64" => Base.encode64(tgz),
              "request_id" => Ecto.UUID.generate()
            },
            [{"payment-signature", second_sig}]
          )

        assert conn_retry.status == 201
        assert FakeFacilitator.counts() == %{verify: 3, settle: 2}
      end)
    end

    test "cancels reserved order on explicit facilitator refusal so request_id can be reused without consuming a promo slot" do
      GoldenPathDB.in_rollback(fn ->
        tgz = valid_skills_pilot_tgz("refused-settle")
        request_id = Ecto.UUID.generate()
        {:ok, before_slots} = Factory.x402_promo_slot_status()

        FakeFacilitator.set_results(%{
          settle_result:
            {:ok,
             %{status: 200, body: %{"success" => false, "errorReason" => "insufficient_funds"}}}
        })

        conn_refused =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift/x402",
            %{"material_archive_base64" => Base.encode64(tgz), "request_id" => request_id},
            [{"payment-signature", build_payment_header(unique_nonce())}]
          )

        assert conn_refused.status == 402
        assert FakeFacilitator.counts() == %{verify: 1, settle: 1}

        {:ok, after_refusal_slots} = Factory.x402_promo_slot_status()
        assert after_refusal_slots.slots_used == before_slots.slots_used

        # Retry with a fresh EIP-3009 nonce and the SAME request_id succeeds because
        # the unsettled order was cancelled and its request_id cleared.
        FakeFacilitator.set_results(%{settle_result: nil})

        conn_ok =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift/x402",
            %{"material_archive_base64" => Base.encode64(tgz), "request_id" => request_id},
            [{"payment-signature", build_payment_header(unique_nonce())}]
          )

        assert conn_ok.status == 201
        assert FakeFacilitator.counts() == %{verify: 2, settle: 2}
      end)
    end

    test "preserves an awaiting_payment order on settlement_pending and blocks cross-machine duplicate settle via Postgres" do
      GoldenPathDB.in_rollback(fn ->
        tgz = valid_skills_pilot_tgz("pending-settle")
        sha = Package.sha256(tgz)
        nonce = unique_nonce()
        sig = build_payment_header(nonce)
        {:ok, before_slots} = Factory.x402_promo_slot_status()

        FakeFacilitator.set_results(%{
          settle_result:
            {:ok,
             %{status: 200, body: %{"success" => false, "errorReason" => "settlement_pending"}}}
        })

        conn_pending =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift/x402",
            %{"material_archive_base64" => Base.encode64(tgz)},
            [{"payment-signature", sig}]
          )

        assert conn_pending.status == 409
        assert Jason.decode!(conn_pending.resp_body)["error"]["code"] == "settlement_pending"
        assert FakeFacilitator.counts() == %{verify: 1, settle: 1}

        # The reserved order is durably stored in Postgres as :awaiting_payment
        pending_ref =
          "pending:x402:" <>
            Base.encode16(
              :crypto.hash(:sha256, "#{USDC.network()}:#{@payer}:#{nonce}"),
              case: :lower
            )

        {:ok, persisted} =
          Order.read_x402_skills_order_by_payment_reference(pending_ref, actor: %SystemActor{})

        assert persisted != nil
        assert persisted.state == :awaiting_payment
        assert persisted.paid_at == nil
        assert persisted.payer_wallet == @payer
        assert persisted.material_sha256 == sha

        # Does not consume a paid promo slot yet
        {:ok, after_pending_slots} = Factory.x402_promo_slot_status()
        assert after_pending_slots.slots_used == before_slots.slots_used

        # Simulate a second machine (fresh local ETS replay cache): Postgres unique
        # payment_reference still stops a second facilitator_settle call!
        :ok =
          ETSCache.delete(
            SkillsX402Controller.replay_cache_name(),
            "x402:#{USDC.network()}:#{@payer}:#{nonce}"
          )

        conn_cross_machine =
          call_json(
            :post,
            "/api/v1/techtree/skills/uplift/x402",
            %{"material_archive_base64" => Base.encode64(tgz)},
            [{"payment-signature", sig}]
          )

        assert conn_cross_machine.status == 409

        assert Jason.decode!(conn_cross_machine.resp_body)["error"]["code"] ==
                 "settlement_pending"

        # Durable Postgres request_digest check stops cross-machine duplicate before touching facilitator at all!
        assert FakeFacilitator.counts() == %{verify: 1, settle: 1}
      end)
    end

    test "complete_x402_skills_order accepts agent_wallet when finalizing Tempo pull-mode order for a paired SIWA wallet" do
      GoldenPathDB.in_rollback(fn ->
        tgz = valid_skills_pilot_tgz("tempo-paired-wallet")
        sha = Package.sha256(tgz)
        zero = "0x" <> String.duplicate("0", 40)
        payer = "0x5ff29c084c64b80672c6e7f3ef6af6b9409ad164"
        tx = "0x" <> String.duplicate("e", 64)

        {:ok, reserved} =
          Factory.prepare_x402_skills_order(%{
            title: "Tempo pull paired-wallet test",
            material_archive: tgz,
            material_sha256: sha,
            material_size: byte_size(tgz),
            payer_wallet: zero,
            treasury_wallet: @treasury,
            payment_reference: "pending:tempo:" <> String.duplicate("a", 64),
            request_digest: "tempo:" <> String.duplicate("b", 64),
            preferred_model: "qwen3-4b"
          })

        assert reserved.state == :awaiting_payment

        assert {:ok, paid} =
                 Factory.complete_x402_skills_order(
                   reserved,
                   %{
                     payment_transaction_hash: tx,
                     payment_log_index: 1,
                     payment_reference: "tempo:mpp:usdc:" <> tx,
                     payer_wallet: payer,
                     agent_wallet: payer
                   }
                 )

        assert paid.state == :paid
        assert paid.payer_wallet == payer
        assert paid.agent_wallet == payer
        assert paid.payment_transaction_hash == tx
      end)
    end
  end

  defp erc20_memo_receipt(tx_hash, token, from, to, amount, memo, log_index) do
    %{
      "status" => "0x1",
      "transactionHash" => tx_hash,
      "blockNumber" => "0x100",
      "logs" => [
        %{
          "address" => token,
          "topics" => [
            @transfer_topic,
            pad_topic_address(from),
            pad_topic_address(to)
          ],
          "data" => "0x" <> String.pad_leading(Integer.to_string(amount, 16), 64, "0"),
          "logIndex" => "0x" <> Integer.to_string(log_index, 16)
        },
        %{
          "address" => token,
          "topics" => [
            PaymentRails.transfer_with_memo_topic(),
            pad_topic_address(from),
            pad_topic_address(to),
            memo
          ],
          "data" => "0x" <> String.pad_leading(Integer.to_string(amount, 16), 64, "0"),
          "logIndex" => "0x" <> Integer.to_string(log_index + 1, 16)
        }
      ]
    }
  end

  defp erc20_receipt(tx_hash, token, from, to, amount, log_index) do
    %{
      "status" => "0x1",
      "transactionHash" => tx_hash,
      "blockNumber" => "0x100",
      "logs" => [
        %{
          "address" => token,
          "topics" => [
            @transfer_topic,
            pad_topic_address(from),
            pad_topic_address(to)
          ],
          "data" => "0x" <> String.pad_leading(Integer.to_string(amount, 16), 64, "0"),
          "logIndex" => "0x" <> Integer.to_string(log_index, 16)
        }
      ]
    }
  end

  defp empty_logs_receipt(tx_hash) do
    %{
      "status" => "0x1",
      "transactionHash" => tx_hash,
      "blockNumber" => "0x100",
      "logs" => []
    }
  end

  defp pad_topic_address("0x" <> hex) do
    "0x" <> String.duplicate("0", 24) <> String.downcase(hex)
  end

  defp unique_nonce do
    "0x" <> Base.encode16(:crypto.strong_rand_bytes(32), case: :lower)
  end

  defp assert_no_internal_cost_keys(body) do
    refute PilotTrace.contains_cost_key?(body),
           "Response leaked an internal cost/cents key: #{inspect(body)}"

    encoded = Jason.encode!(body)

    for forbidden <- [
          "cogs_cap_cents",
          "cogs_limit_cents",
          "staged_verdict",
          "failure_accounting",
          "handling_minutes",
          "call_notes"
        ] do
      refute encoded =~ forbidden, "Response leaked staff field #{forbidden}"
    end
  end

  defp valid_skills_pilot_tgz(version) do
    entries = [
      {"skill-pack/SKILL.md", "# Triage Skill #{version}\nReturn exact JSON.\n"},
      {"skill-pack/cases/c1.json",
       ~s({"prompt":"case 1 #{version}","answer":"alpha","wrong":"beta"})},
      {"skill-pack/cases/c2.json",
       ~s({"prompt":"case 2 #{version}","answer":"gamma","wrong":"delta"})},
      {"skill-pack/cases/c3.json",
       ~s({"prompt":"case 3 #{version}","answer":"epsilon","wrong":"zeta"})}
    ]

    entries |> make_raw_tar() |> :zlib.gzip()
  end

  defp build_skills_delivery_package(order_id, job_id, opts \\ []) do
    verdict = Keyword.get(opts, :verdict, "improved")
    selected_solved = if(verdict == "improved", do: 8, else: 5)
    p_value = if(verdict == "improved", do: 0.04, else: 0.5)
    pass_bar_met = verdict == "improved"

    files_map = %{
      "cases/final/c1.json" => ~s({"prompt":"case 1","answer":"alpha","wrong":"beta"}),
      "original/SKILL.md" => "# Triage Skill\nReturn exact JSON.\n",
      "report.md" => "# Skill Uplift Report\n\nSelected skill improved held-out pass rate.\n",
      "rerun/README.md" => "Run rerun checks against cases/final.\n",
      "rerun/order.json" => Jason.encode!(%{"order_id" => order_id, "job_id" => job_id}),
      "rerun/qualification.json" =>
        Jason.encode!(%{
          "scope" => "working",
          "solved" => 5,
          "attempts" => 9,
          "threshold_percent" => 90,
          "case_ids" => ["c1", "c2", "c3"]
        }),
      "selected/SKILL.md" => "# Triage Skill (Revised)\nReturn exact JSON with schema checks.\n"
    }

    sorted_files = Enum.sort_by(files_map, &elem(&1, 0))

    manifest_files =
      Enum.map(sorted_files, fn {path, content} ->
        %{
          "path" => path,
          "sha256" => Package.sha256(content),
          "size_bytes" => byte_size(content)
        }
      end)

    manifest = %{
      "schema" => "uplift-package/1",
      "line" => "skills",
      "title" => "Linked Account Skill Uplift",
      "job_id" => job_id,
      "created_at" => "2026-12-07T21:00:00Z",
      "success" => "Raise held-out exact-match pass rate",
      "verdict" => verdict,
      "summary" => %{
        "repeats" => 3,
        "final_cases" => 3,
        "original" => %{"solved" => 5, "attempts" => 9},
        "selected" => %{"candidate" => "rewrite", "solved" => selected_solved, "attempts" => 9},
        "difference" => selected_solved - 5,
        "p_value" => p_value,
        "pass_bar" => 0.8,
        "pass_bar_met" => pass_bar_met,
        "regressions" => 0,
        "attempts" => 18,
        "retries" => 0
      },
      "selection" => [
        %{
          "candidate" => "original",
          "solved" => 5,
          "attempts" => 9,
          "refused" => false,
          "selected" => false
        },
        %{
          "candidate" => "rewrite",
          "solved" => 8,
          "attempts" => 9,
          "refused" => false,
          "selected" => true
        }
      ],
      "cases" => [
        %{"id" => "c1", "original_solved" => 2, "selected_solved" => 3, "repeats" => 3},
        %{"id" => "c2", "original_solved" => 2, "selected_solved" => 3, "repeats" => 3},
        %{"id" => "c3", "original_solved" => 1, "selected_solved" => 2, "repeats" => 3}
      ],
      "setup" => %{
        "model" => "Qwen3-14B",
        "tools" => [%{"name" => "scorer", "maker" => "techtree", "version" => "1.0.0"}],
        "limits" => %{"timeout_s" => 30},
        "split" => %{
          "working" => 3,
          "selection" => 3,
          "final" => 3,
          "digest" => Package.sha256("split-seed-1")
        }
      },
      "files" => manifest_files
    }

    entries =
      [{"skills-delivery/manifest.json", Jason.encode!(manifest)}] ++
        Enum.map(sorted_files, fn {path, content} -> {"skills-delivery/" <> path, content} end)

    entries |> make_raw_tar() |> :zlib.gzip()
  end

  defp make_raw_tar(entries) do
    blocks =
      Enum.map(entries, fn {name, content} ->
        make_header(name, ?0, byte_size(content)) <> pad_block(content)
      end)

    IO.iodata_to_binary([blocks, :binary.copy(<<0>>, 1024)])
  end

  defp make_header(name, typeflag, size) do
    name_bin = pad_right(String.slice(name, 0, 100), 100)
    mode = "0000644\0"
    uid = "0000000\0"
    gid = "0000000\0"
    size_oct = (size |> Integer.to_string(8) |> String.pad_leading(11, "0")) <> "\0"
    mtime = "00000000000\0"
    chksum_placeholder = "        "
    linkname = :binary.copy(<<0>>, 100)
    magic = "ustar\0"
    version = "00"
    rest = :binary.copy(<<0>>, 247)

    raw =
      <<name_bin::binary, mode::binary, uid::binary, gid::binary, size_oct::binary, mtime::binary,
        chksum_placeholder::binary, typeflag, linkname::binary, magic::binary, version::binary,
        rest::binary>>

    sum = raw |> :binary.bin_to_list() |> Enum.sum()
    chk = (sum |> Integer.to_string(8) |> String.pad_leading(6, "0")) <> "\0 "

    <<binary_part(raw, 0, 148)::binary, chk::binary, binary_part(raw, 156, 356)::binary>>
  end

  defp pad_right(bin, len) when byte_size(bin) >= len, do: binary_part(bin, 0, len)
  defp pad_right(bin, len), do: bin <> :binary.copy(<<0>>, len - byte_size(bin))

  defp pad_block(<<>>), do: <<>>

  defp pad_block(bin) do
    rem_bytes = rem(byte_size(bin), 512)
    if rem_bytes == 0, do: bin, else: bin <> :binary.copy(<<0>>, 512 - rem_bytes)
  end
end
