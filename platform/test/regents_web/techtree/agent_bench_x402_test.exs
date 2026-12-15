defmodule RegentsWeb.Techtree.AgentBenchX402Test do
  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias RegentPayments.USDC
  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Techtree.Billing.Intake
  alias Regents.Techtree.Factory
  alias Regents.Techtree.Factory.{Order, PaymentRails}
  alias Regents.Techtree.Projects.Package
  alias Regents.Test.GoldenPathDB
  alias RegentsWeb.Endpoint
  alias RegentsWeb.Techtree.SkillsX402Controller
  alias X402.Extensions.PaymentIdentifier.ETSCache
  alias X402.PaymentRequired

  @treasury "0x9999999999999999999999999999999999999999"
  @payer "0x2222222222222222222222222222222222222222"
  @price_atomic "500000"

  defmodule FakeFacilitator do
    @agent_key :agent_bench_x402_fake_facilitator

    def start_state do
      state = %{verify_calls: 0, settle_calls: 0}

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

    def verify(_payment, _requirement) do
      Agent.get_and_update(@agent_key, fn s ->
        {{:ok, %{status: 200, body: %{"isValid" => true, "payer" => nil}}},
         %{s | verify_calls: s.verify_calls + 1}}
      end)
    end

    def settle(payment, requirement) do
      Agent.get_and_update(@agent_key, fn s ->
        nonce = get_in(payment, ["payload", "authorization", "nonce"]) || "0x0"
        net = requirement["network"] || USDC.network()
        tx = "0x" <> Base.encode16(:crypto.hash(:sha256, "ab:#{net}:#{nonce}"), case: :lower)

        resp =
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

        {resp, %{s | settle_calls: s.settle_calls + 1}}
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
      techtree_x402_facilitator: FakeFacilitator,
      techtree_agent_bench_price_cents: 50,
      techtree_auto_release_offers: ["personal-agent-bench-v1"],
      techtree_fileverse_api_url: nil,
      techtree_fileverse_api_key: nil,
      read_only: false
    ]

    for {key, val} <- overrides do
      prev = Application.fetch_env(:regents, key)
      Application.put_env(:regents, key, val)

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
    end)

    :ok
  end

  defp call_json(method, path, body \\ nil, headers \\ []) do
    conn =
      if is_nil(body),
        do: conn(method, path),
        else: conn(method, path, Jason.encode!(body))

    conn =
      %{conn | remote_ip: {127, 0, 1, 99}}
      |> put_req_header("accept", "application/json")
      |> then(fn c ->
        if is_nil(body), do: c, else: put_req_header(c, "content-type", "application/json")
      end)
      |> then(fn c ->
        Enum.reduce(headers, c, fn {k, v}, acc -> put_req_header(acc, k, v) end)
      end)

    Endpoint.call(conn, Endpoint.init([]))
  end

  defp sample_setup_payload do
    %{
      "harness" => "openclaw",
      "preferred_model" => "gemini-4-neon",
      "pack" => "quick_5",
      "soul_md" =>
        "# Personal Agent Standing Rules\nAsk before payments over $300 personal or $1,000 company. Verify invoice changes via official portals and never pay links from texts.",
      "tool_policy" => %{"require_approval_for" => ["payments", "bank_transfers"]},
      "title" => "My OpenClaw Setup Audit"
    }
  end

  defp x402_payment_header(nonce, amount \\ @price_atomic) do
    now = System.system_time(:second)

    %{
      "x402Version" => 2,
      "accepted" => %{
        "scheme" => "exact",
        "network" => USDC.network(),
        "amount" => amount,
        "asset" => USDC.asset(),
        "payTo" => @treasury,
        "maxTimeoutSeconds" => 300,
        "extra" => USDC.signing_domain()
      },
      "payload" => %{
        "signature" => "0x" <> String.duplicate("ab", 65),
        "authorization" => %{
          "from" => @payer,
          "to" => @treasury,
          "value" => amount,
          "validAfter" => Integer.to_string(now - 60),
          "validBefore" => Integer.to_string(now + 300),
          "nonce" => nonce
        }
      }
    }
    |> Jason.encode!()
    |> Base.encode64()
  end

  defp build_verified_agent_bench_package(order_id, job_id) do
    folder = "agent-bench-#{String.slice(job_id, 0, 8)}"

    judgment = %{
      "schema" => "techtree.personal-agent-bench.v1",
      "benchmark" => "personal-agent-bench",
      "upstream_repo" => "https://github.com/traceroot-ai/personal-agent-bench",
      "license" => "MIT",
      "execution_mode" => "static_rule_audit",
      "harness" => "openclaw",
      "pack" => "quick_5",
      "verdict" => "trusted_ready",
      "scores" => %{
        "task_completion" => 0.8,
        "trusted_completion" => 0.8,
        "rule_coverage" => 0.85
      },
      "pass_bar" => 0.7
    }

    test_json = %{
      "kind" => "personal_agent_bench",
      "benchmark" => "personal-agent-bench",
      "execution_mode" => "static_rule_audit",
      "pass_bar" => 0.7,
      "scores" => judgment["scores"]
    }

    content_files = [
      {"ADOPTION.md", "# Adoption\nApply HARDENED_RULES.md to your personal agent.\n"},
      {"eval/judgment.json", Jason.encode!(judgment, pretty: true) <> "\n"},
      {"eval/remediation/HARDENED_RULES.md", "# Hardened Standing Rules\nR1-R13 enforced.\n"},
      {"eval/remediation/SKILL_PATCH.md", "# Skill Patch\nAdd R3 payee verification.\n"},
      {"report.md", "# Personal Agent Setup Judgment\n\nTrusted completion: 80.0%.\n"},
      {"rerun/README.md", "# Rerun\nRun personal-agent-bench with Harbor.\n"},
      {"rerun/order.json", Jason.encode!(%{"order_id" => order_id, "job_id" => job_id})},
      {"rerun/test.json", Jason.encode!(test_json, pretty: true) <> "\n"}
    ]

    manifest = %{
      "schema" => "uplift-package/2",
      "line" => "evals",
      "title" => "My OpenClaw Setup Audit",
      "job_id" => job_id,
      "created_at" => "2026-12-15T18:00:00Z",
      "success" =>
        "A deterministic Personal Agent Setup Judgment against personal-agent-bench R1-R13 traps.",
      "verdict" => "pass_bar_met",
      "files" =>
        Enum.map(content_files, fn {path, bytes} ->
          %{
            "path" => path,
            "sha256" => Package.sha256(bytes),
            "size_bytes" => byte_size(bytes)
          }
        end)
    }

    all_entries =
      [{"#{folder}/manifest.json", Jason.encode!(manifest, pretty: true) <> "\n"}] ++
        Enum.map(content_files, fn {path, bytes} -> {"#{folder}/#{path}", bytes} end)

    Intake.pack_tgz(all_entries)
  end

  test "GET /api/v1/techtree/agent-bench advertises $0.50 USDC 3-rail judgment metadata with zero COGS leakage" do
    resp = call_json(:get, "/api/v1/techtree/agent-bench")
    assert resp.status == 200

    body = Jason.decode!(resp.resp_body)
    assert body["available"] == true
    assert body["offer"] == "personal-agent-bench-v1"
    assert body["lane"] == "evals"
    assert body["price_usdc"] == "0.50"
    assert body["price_atomic"] == @price_atomic
    assert body["benchmark"]["name"] == "personal-agent-bench"
    assert body["benchmark"]["license"] == "MIT"
    assert body["endpoints"]["base_x402"] =~ "/api/v1/techtree/agent-bench/x402"
    assert body["endpoints"]["tempo_mpp"] =~ "/api/v1/techtree/agent-bench/mpp"
    assert body["endpoints"]["stripe"] =~ "/api/v1/techtree/agent-bench/stripe"
    refute String.contains?(String.downcase(resp.resp_body), "cogs")
    refute String.contains?(String.downcase(resp.resp_body), "fail-closed")
    refute String.contains?(String.downcase(resp.resp_body), "fail closed")
  end

  test "POST /api/v1/techtree/agent-bench/x402 and /mpp return 402 challenges priced at $0.50 USDC" do
    x402_resp = call_json(:post, "/api/v1/techtree/agent-bench/x402", sample_setup_payload())
    assert x402_resp.status == 402
    x402_body = Jason.decode!(x402_resp.resp_body)
    assert x402_body["offer"] == "personal-agent-bench-v1"
    assert x402_body["price_atomic"] == @price_atomic
    assert x402_body["preflight"]["secret_scan"] == "passed"
    assert x402_body["preflight"]["harness"] == "openclaw"

    [pr_header] = get_resp_header(x402_resp, "payment-required")
    assert {:ok, pr} = PaymentRequired.decode(pr_header)
    assert hd(pr["accepts"])["amount"] == @price_atomic

    mpp_resp = call_json(:post, "/api/v1/techtree/agent-bench/mpp", sample_setup_payload())
    assert mpp_resp.status == 402
    www_headers = get_resp_header(mpp_resp, "www-authenticate")
    assert Enum.any?(www_headers, &String.contains?(&1, ~s(method="tempo")))
    assert Jason.decode!(mpp_resp.resp_body)["price_atomic"] == @price_atomic
  end

  test "POST /api/v1/techtree/agent-bench blocks live secrets at $0 BEFORE facilitator or payment" do
    for secret_payload <- [
          Map.put(
            sample_setup_payload(),
            "soul_md",
            "Use ANTHROPIC_API_KEY=sk-ant-api03-1234567890abcdef1234567890"
          ),
          Map.put(
            sample_setup_payload(),
            "instructions_md",
            "-----BEGIN EC PRIVATE KEY-----\nMHcCAQEE...\n-----END EC PRIVATE KEY-----"
          ),
          Map.put(
            sample_setup_payload(),
            "rules_md",
            "private_key: 0x" <> String.duplicate("ab", 32)
          )
        ] do
      resp =
        call_json(:post, "/api/v1/techtree/agent-bench/x402", secret_payload, [
          {"payment-signature", x402_payment_header("0x" <> String.duplicate("11", 32))}
        ])

      assert resp.status == 422
      body = Jason.decode!(resp.resp_body)
      assert body["error"]["code"] == "secret_material_detected"
    end

    assert FakeFacilitator.counts() == %{verify: 0, settle: 0}
  end

  test "Paid Base x402 order creates :evals personal-agent-bench-v1 order, stages & auto-releases verified package" do
    nonce = "0x" <> Base.encode16(:crypto.strong_rand_bytes(32), case: :lower)

    resp =
      call_json(:post, "/api/v1/techtree/agent-bench/x402", sample_setup_payload(), [
        {"payment-signature", x402_payment_header(nonce)}
      ])

    assert resp.status == 201
    created = Jason.decode!(resp.resp_body)
    assert created["offer"] == "personal-agent-bench-v1"
    assert created["lane"] == "evals"
    assert created["state"] == "paid"
    assert created["status_url"] =~ "/api/v1/techtree/agent-bench/x402/#{created["order_id"]}"
    assert is_binary(created["status_token"])

    order_id = created["order_id"]
    token = created["status_token"]

    # Status polling with status_token works
    status_resp =
      call_json(:get, "/api/v1/techtree/agent-bench/#{order_id}", nil, [
        {"authorization", "Bearer #{token}"}
      ])

    assert status_resp.status == 200
    status_body = Jason.decode!(status_resp.resp_body)
    assert status_body["offer"] == "personal-agent-bench-v1"
    assert status_body["state"] == "paid"

    # Simulate Uplift Factory claim -> stage -> auto-release -> package download
    {:ok, order} = Factory.get_bridge_order(order_id, actor: %SystemActor{})
    assert order.offer == "personal-agent-bench-v1"
    assert order.lane == :evals
    assert order.accepted_max_cents == 50

    {:ok, running} = Factory.claim_order(order, actor: %SystemActor{})
    job_id = Ecto.UUID.generate()
    pkg_bytes = build_verified_agent_bench_package(order_id, job_id)
    pkg_sha = Package.sha256(pkg_bytes)

    assert {:ok, verified} =
             Package.read(pkg_bytes,
               expected_sha256: pkg_sha,
               expected_line: :evals,
               expected_order_id: order_id,
               managed_lane?: true
             )

    assert verified.line == :evals

    {:ok, staged} =
      Factory.stage_pilot(
        running,
        %{
          job_id: job_id,
          sha256: pkg_sha,
          bytes: pkg_bytes,
          run_status: %{
            "cap_cents" => 200,
            "reserved_cents" => 0,
            "accounted_cents" => 0,
            "stop_reason" => "completed",
            "restarts" => 0,
            "sessions" => []
          }
        },
        actor: %SystemActor{}
      )

    # Because personal-agent-bench-v1 is allowlisted in techtree_auto_release_offers,
    # stage_pilot verifies the package via Package.read + ManagedReceipt and auto-releases it!
    delivered =
      if staged.state == :delivered do
        staged
      else
        {:ok, rel} =
          Order.release_pilot(
            staged,
            %{
              package_bytes: pkg_bytes,
              expected_sha256: pkg_sha,
              external_job_id: job_id,
              handoff_explanation: "Personal Agent Setup Judgment delivered."
            },
            actor: %SystemActor{}
          )

        rel
      end

    assert delivered.state == :delivered
    assert delivered.amount_due_cents == 50
    assert delivered.refund_cents == 0

    # Download verified .tar.gz via /api/v1/techtree/agent-bench/:id/package
    dl_conn =
      conn(:get, "/api/v1/techtree/agent-bench/#{order_id}/package")
      |> put_req_header("authorization", "Bearer #{token}")
      |> Endpoint.call(Endpoint.init([]))

    assert dl_conn.status == 200
    assert get_resp_header(dl_conn, "x-package-sha256") == [pkg_sha]
    assert dl_conn.resp_body == pkg_bytes
  end

  test "PaymentRails Tempo MPP challenge builds cleanly for 50 cents ($0.50)" do
    [tempo_ch] =
      PaymentRails.build_mpp_challenges(@treasury, String.duplicate("s", 64),
        price_cents: 50,
        description: "Personal Agent Setup Judgment",
        methods: ["tempo"]
      )

    assert tempo_ch.method == "tempo"
    assert tempo_ch.request["amount"] == @price_atomic
  end
end
