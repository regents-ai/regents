defmodule RegentsWeb.Techtree.SkillsX402ControllerTest do
  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias RegentPayments.USDC
  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Techtree.Factory
  alias Regents.Techtree.Factory.{Order, PilotInvoice, PilotTrace}
  alias Regents.Techtree.Projects.Package
  alias Regents.Test.GoldenPathDB
  alias RegentsWeb.Endpoint
  alias RegentsWeb.Techtree.SkillsX402Controller
  alias X402.Extensions.PaymentIdentifier.ETSCache
  alias X402.PaymentRequired
  alias X402.PaymentResponse

  @treasury "0x9999999999999999999999999999999999999999"
  @payer "0x1111111111111111111111111111111111111111"
  @operator_token "skills-x402-test-operator-secret"
  @price_atomic "149000000"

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
        {:ok, _pid} ->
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

    def settle(payment, _requirement) do
      Agent.get_and_update(@agent_key, fn s ->
        result =
          case s.settle_result do
            nil ->
              nonce = get_in(payment, ["payload", "authorization", "nonce"]) || "0x0"
              tx = "0x" <> Base.encode16(:crypto.hash(:sha256, "tx:" <> nonce), case: :lower)

              {:ok,
               %{
                 status: 200,
                 body: %{
                   "success" => true,
                   "transaction" => tx,
                   "network" => USDC.network(),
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
    FakeFacilitator.start_state()

    overrides = [
      techtree_pilot_treasury: @treasury,
      techtree_factory_operator_token: @operator_token,
      techtree_x402_facilitator: FakeFacilitator,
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

      body = Jason.decode!(conn.resp_body)
      assert body["available"] == true
      assert body["offer"] == "skills-pilot-x402-v1"
      assert body["price_usdc"] == "149.00"
      assert body["price_atomic"] == @price_atomic
      assert body["network"] == USDC.network()
      assert body["asset"] == USDC.asset()
      assert body["pay_to"] == @treasury
      assert body["x402_version"] == 2
      assert body["scheme"] == "exact"
      assert is_map(body["archive_requirements"])
      assert body["archive_requirements"]["max_bytes"] == 5_242_880

      assert body["refund_policy"]["diagnostic_fee_usdc"] == "20.00"
      assert body["refund_policy"]["no_gain_refund_usdc"] == "129.00"
      assert body["refund_policy"]["failure_refund_usdc"] == "149.00"
      assert body["refund_policy"]["prepaid_max_usdc"] == "149.00"

      assert is_map(body["bazaar"]["info"])
      assert is_map(body["bazaar"]["schema"])
      assert is_map(body["instructions"]["step_1"])
      assert is_map(body["instructions"]["step_2"])
      assert_no_internal_cost_keys(body)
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
    test "rejects missing, malformed, incomplete, and digest-mismatched archives before 402 or facilitator" do
      # Missing archive
      conn1 = call_json(:post, "/api/v1/techtree/skills/uplift/x402", %{})
      assert conn1.status == 422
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

  describe "3. POST valid archive unpaid -> 402 with decodable PAYMENT-REQUIRED" do
    test "returns 402 Payment Required with canonical x402 v2 PAYMENT-REQUIRED header and Bazaar metadata" do
      tgz = valid_skills_pilot_tgz("unpaid")
      sha = Package.sha256(tgz)

      conn =
        call_json(:post, "/api/v1/techtree/skills/uplift/x402", %{
          "material_archive_base64" => Base.encode64(tgz),
          "material_sha256" => sha,
          "title" => "Triage Skill Uplift"
        })

      assert conn.status == 402
      assert get_resp_header(conn, "access-control-allow-origin") == ["*"]
      assert [expose] = get_resp_header(conn, "access-control-expose-headers")
      assert expose =~ "PAYMENT-REQUIRED"

      [encoded_required] = get_resp_header(conn, "payment-required")
      assert {:ok, decoded} = PaymentRequired.decode(encoded_required)
      assert decoded["x402Version"] == 2
      assert [accept] = decoded["accepts"]
      assert accept["scheme"] == "exact"
      assert accept["network"] == USDC.network()
      assert accept["asset"] == USDC.asset()
      assert accept["payTo"] == @treasury
      assert accept["amount"] == @price_atomic
      assert accept["maxTimeoutSeconds"] == 300
      assert accept["extra"] == USDC.signing_domain()
      assert is_map(decoded["extensions"]["bazaar"])

      body = Jason.decode!(conn.resp_body)
      assert body["status"] == "payment_required"
      assert body["offer"] == "skills-pilot-x402-v1"
      assert body["price_usdc"] == "149.00"
      assert body["material_sha256"] == sha
      assert body["material_size"] == byte_size(tgz)
      assert body["refund_policy"]["diagnostic_fee_usdc"] == "20.00"
      assert body["refund_policy"]["no_gain_refund_usdc"] == "129.00"
      assert body["refund_policy"]["failure_refund_usdc"] == "149.00"
      assert_no_internal_cost_keys(body)

      assert FakeFacilitator.counts() == %{verify: 0, settle: 0}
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
        assert body["refund_policy"]["no_gain_refund_usdc"] == "129.00"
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
        assert bridge_order["quote_cents"] == 14_900
        assert bridge_order["cogs_cap_cents"] == 1_000
        assert bridge_order["manual_started_at"] != nil
        assert bridge_order["success"] == "Raise held-out exact-match pass rate above baseline"
        assert bridge_order["runbook"]["mode"] == "auto"
        assert bridge_order["runbook"]["auto_deliver"] == false
        assert bridge_order["runbook"]["max_gpu_cents"] == 1_000

        # Verify PilotInvoice.refund/1 & refund_due bridge endpoint work on terminal failure
        {:ok, db_order} = Factory.get_bridge_order(order_id, actor: %SystemActor{})
        assert Order.skills_x402?(db_order)
        assert Order.managed_pilot?(db_order)
        assert Order.pilot?(db_order)
        assert Order.skills_pilot?(db_order)
        assert is_nil(db_order.human_account_id)

        {:ok, failed} =
          Factory.fail_order(db_order, %{external_job_id: "job-x402-fail-1"},
            actor: %SystemActor{}
          )

        assert failed.state == :failed
        assert failed.refund_cents == 14_900
        assert failed.amount_due_cents == 0

        refund = PilotInvoice.refund(failed)
        assert refund != nil
        assert refund.status == "due"
        assert refund.from == @treasury
        assert refund.to == @payer
        assert refund.amount_usdc_micro == 149_000_000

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

      underpay_header = build_payment_header(unique_nonce(), value: "1000000")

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
        assert status_body["accepted_max_usdc"] == "149.00"
        assert status_body["diagnostic_fee_usdc"] == "20.00"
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

  # Helpers

  defp call_endpoint(method, path, headers \\ []) do
    conn =
      Enum.reduce(headers, conn(method, path), fn {k, v}, acc ->
        put_req_header(acc, k, v)
      end)

    Endpoint.call(conn, Endpoint.init([]))
  end

  defp call_json(method, path, body, headers \\ []) do
    conn =
      conn(method, path, Jason.encode!(body))
      |> put_req_header("content-type", "application/json")
      |> put_req_header("accept", "application/json")

    conn =
      Enum.reduce(headers, conn, fn {k, v}, acc ->
        put_req_header(acc, k, v)
      end)

    Endpoint.call(conn, Endpoint.init([]))
  end

  defp build_payment_header(nonce, opts \\ []) do
    now = System.system_time(:second)
    from = Keyword.get(opts, :from, @payer)
    to = Keyword.get(opts, :to, @treasury)
    value = Keyword.get(opts, :value, @price_atomic)

    payment = %{
      "x402Version" => 2,
      "accepted" => %{
        "scheme" => "exact",
        "network" => USDC.network(),
        "amount" => @price_atomic,
        "asset" => USDC.asset(),
        "payTo" => @treasury,
        "maxTimeoutSeconds" => 300,
        "extra" => USDC.signing_domain()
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
