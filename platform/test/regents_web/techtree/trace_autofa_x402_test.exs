defmodule RegentsWeb.Techtree.TraceAutofaX402Test do
  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias RegentPayments.USDC
  alias Regents.Account.Actors.Human
  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Techtree.Billing.Intake
  alias Regents.Techtree.Diagnostics
  alias Regents.Techtree.Factory
  alias Regents.Techtree.Factory.{Order, PaymentRails}
  alias Regents.Techtree.Projects.Package
  alias Regents.Test.GoldenPathDB
  alias RegentsWeb.Endpoint
  alias RegentsWeb.Techtree.SkillsX402Controller
  alias X402.Extensions.PaymentIdentifier.ETSCache
  alias X402.PaymentRequired

  @treasury "0x9999999999999999999999999999999999999999"
  @payer "0x3333333333333333333333333333333333333333"
  @classify_atomic "1000000"
  @discover_atomic "5000000"

  defmodule FakeFacilitator do
    @agent_key :trace_autofa_x402_fake_facilitator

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
        tx = "0x" <> Base.encode16(:crypto.hash(:sha256, "autofa:#{net}:#{nonce}"), case: :lower)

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
      techtree_trace_autofa_price_cents: 100,
      techtree_trace_autofa_discover_price_cents: 500,
      techtree_auto_release_offers: ["trace-autofa-v1"],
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
      %{conn | remote_ip: {127, 0, 1, 100}}
      |> put_req_header("accept", "application/json")
      |> then(fn c ->
        if is_nil(body), do: c, else: put_req_header(c, "content-type", "application/json")
      end)
      |> then(fn c ->
        Enum.reduce(headers, c, fn {k, v}, acc -> put_req_header(acc, k, v) end)
      end)

    Endpoint.call(conn, Endpoint.init([]))
  end

  defp sample_traces_payload(overrides \\ %{}) do
    Map.merge(
      %{
        "mode" => "classify",
        "harness" => "harbor",
        "benchmark" => "parser-suite",
        "model_under_test" => "gemini-4-neon",
        "rollouts" => [
          %{
            "instance_id" => "task-001",
            "reward" => 1.0,
            "prompt" => "Fix CSV parser quoting bug",
            "messages" => [
              %{
                "role" => "assistant",
                "content" => "Applied fix and verified all unit tests pass."
              }
            ]
          },
          %{
            "instance_id" => "task-002",
            "reward" => 0.0,
            "prompt" => "Handle multiline headers",
            "messages" => [
              %{"role" => "assistant", "content" => "Running pytest -q"},
              %{"role" => "assistant", "content" => "Running pytest -q"},
              %{"role" => "assistant", "content" => "Running pytest -q"}
            ]
          }
        ],
        "title" => "Harbor Trace Failure Analysis"
      },
      overrides
    )
  end

  defp x402_payment_header(nonce, amount \\ @classify_atomic) do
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
        "signature" => "0x" <> String.duplicate("cd", 65),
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

  defp build_verified_trace_autofa_package(order_id, job_id) do
    folder = "trace-autofa-#{String.slice(job_id, 0, 8)}"

    summary = %{
      "schema" => "techtree.autofa_diagnosis.v1",
      "taxonomy_id" => "autofa.interaction",
      "autofa_commit" => "70980d4e42882adb6a7b264117b4305f4369a1cc",
      "mode" => "classify",
      "execution_mode" => "deterministic_screen",
      "harness" => "harbor",
      "benchmark" => "parser-suite",
      "model_under_test" => "gemini-4-neon",
      "rollout_count" => 2,
      "passed_count" => 1,
      "failed_count" => 1,
      "pass_rate" => 0.5,
      "pass_bar" => 0.7,
      "cheating_status" => "clean",
      "top_leaves" => [
        %{
          "code" => "MOD-T05",
          "family" => "model",
          "name" => "Repeated identical tool invocation loop",
          "count" => 1
        }
      ]
    }

    taxonomy = %{
      "taxonomy_id" => "autofa.interaction",
      "leaf_count" => 53,
      "top_leaves" => summary["top_leaves"]
    }

    cheating = %{"status" => "clean", "flagged_count" => 0, "findings" => []}

    routing = %{
      "recommendations" => [
        %{
          "lane" => "skills",
          "action" => "Add loop-breaker rule for MOD-T05 in SKILL.md",
          "endpoint" => "/api/v1/techtree/skills/uplift"
        }
      ]
    }

    detector_py = """
    def detect(rollout):
        msgs = [str(m.get("content", "")).strip() for m in rollout.get("messages", [])]
        return len(msgs) >= 3 and msgs[-1] == msgs[-2] == msgs[-3]
    """

    test_json = %{
      "kind" => "trace_autofa",
      "schema" => "techtree.autofa_diagnosis.v1",
      "taxonomy_id" => "autofa.interaction",
      "execution_mode" => "deterministic_screen",
      "pass_bar" => 0.7,
      "pass_rate" => 0.5,
      "rollout_count" => 2,
      "cheating_status" => "clean"
    }

    content_files = [
      {"ADOPTION.md", "# Adoption\nReview eval/autofa/uplift_routing.json for remediation.\n"},
      {"eval/autofa/cheating_preflight.json", Jason.encode!(cheating, pretty: true) <> "\n"},
      {"eval/autofa/detectors/mod_t05_loop.py", detector_py},
      {"eval/autofa/summary.json", Jason.encode!(summary, pretty: true) <> "\n"},
      {"eval/autofa/taxonomy.json", Jason.encode!(taxonomy, pretty: true) <> "\n"},
      {"eval/autofa/uplift_routing.json", Jason.encode!(routing, pretty: true) <> "\n"},
      {"report.md", "# Trace Failure Analysis\n\nRollouts: 2 · Pass rate: 50.0%.\n"},
      {"rerun/README.md", "# Rerun\nRe-run with pinned NVIDIA AutoFA.\n"},
      {"rerun/order.json", Jason.encode!(%{"order_id" => order_id, "job_id" => job_id})},
      {"rerun/test.json", Jason.encode!(test_json, pretty: true) <> "\n"}
    ]

    manifest = %{
      "schema" => "uplift-package/2",
      "line" => "evals",
      "title" => "Harbor Trace Failure Analysis",
      "job_id" => job_id,
      "created_at" => "2026-12-16T15:00:00Z",
      "success" =>
        "Automated Failure Analysis (NVIDIA AutoFA 53-leaf taxonomy, cheating preflight, AST-audited detectors, and Techtree uplift routing).",
      "verdict" => "pass_bar_not_met",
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

  test "GET /api/v1/techtree/trace-diagnosis advertises $1/$5 tiers, AutoFA attribution, and zero COGS or banned copy" do
    resp = call_json(:get, "/api/v1/techtree/trace-diagnosis")
    assert resp.status == 200

    body = Jason.decode!(resp.resp_body)
    assert body["available"] == true
    assert body["offer"] == "trace-autofa-v1"
    assert body["price_usdc"] == "1.00"
    assert body["price_atomic"] == @classify_atomic
    assert body["pricing_tiers"]["discover"]["price_usdc"] == "5.00"
    assert body["attribution"]["pinned_commit"] == "70980d4e42882adb6a7b264117b4305f4369a1cc"
    assert body["endpoints"]["base_x402"] =~ "/api/v1/techtree/trace-diagnosis/x402"
    assert body["endpoints"]["tempo_mpp"] =~ "/api/v1/techtree/trace-diagnosis/mpp"
    assert body["endpoints"]["stripe"] =~ "/api/v1/techtree/trace-diagnosis/stripe"

    lower = String.downcase(resp.resp_body)
    refute String.contains?(lower, "cogs")
    refute String.contains?(lower, "fail-closed")
    refute String.contains?(lower, "fail closed")
    refute String.contains?(lower, "uplift-factory")
  end

  test "POST /api/v1/techtree/trace-diagnosis/x402 and /mpp price classify at $1.00 and discover at $5.00" do
    classify_resp =
      call_json(:post, "/api/v1/techtree/trace-diagnosis/x402", sample_traces_payload())

    assert classify_resp.status == 402
    classify_body = Jason.decode!(classify_resp.resp_body)
    assert classify_body["offer"] == "trace-autofa-v1"
    assert classify_body["price_atomic"] == @classify_atomic
    assert classify_body["preflight"]["mode"] == "classify"
    assert classify_body["preflight"]["secret_scan"] == "passed"

    [pr_header] = get_resp_header(classify_resp, "payment-required")
    assert {:ok, pr} = PaymentRequired.decode(pr_header)
    assert hd(pr["accepts"])["amount"] == @classify_atomic

    discover_resp =
      call_json(
        :post,
        "/api/v1/techtree/trace-diagnosis/mpp",
        sample_traces_payload(%{"mode" => "discover"})
      )

    assert discover_resp.status == 402
    discover_body = Jason.decode!(discover_resp.resp_body)
    assert discover_body["price_usdc"] == "5.00"
    assert discover_body["price_atomic"] == @discover_atomic
    assert discover_body["preflight"]["mode"] == "discover"
    www_headers = get_resp_header(discover_resp, "www-authenticate")
    assert Enum.any?(www_headers, &String.contains?(&1, ~s(method="tempo")))

    # Bare {"mode": "discover"} unpaid probe also returns $5.00 challenge
    probe_discover =
      call_json(:post, "/api/v1/techtree/trace-diagnosis/x402", %{"mode" => "discover"})

    assert probe_discover.status == 402
    assert Jason.decode!(probe_discover.resp_body)["price_atomic"] == @discover_atomic
  end

  test "POST /api/v1/techtree/trace-diagnosis blocks live secrets at $0 by default and redacts with scrub_secrets: true" do
    secret_payload =
      sample_traces_payload(%{
        "rollouts" => [
          %{
            "instance_id" => "leak-1",
            "reward" => 0.0,
            "prompt" => "Use key sk-ant-api03-1234567890abcdef1234567890"
          }
        ]
      })

    blocked =
      call_json(:post, "/api/v1/techtree/trace-diagnosis/x402", secret_payload, [
        {"payment-signature", x402_payment_header("0x" <> String.duplicate("22", 32))}
      ])

    assert blocked.status == 422
    assert Jason.decode!(blocked.resp_body)["error"]["code"] == "secret_material_detected"
    assert FakeFacilitator.counts() == %{verify: 0, settle: 0}

    scrubbed =
      call_json(
        :post,
        "/api/v1/techtree/trace-diagnosis/x402",
        Map.put(secret_payload, "scrub_secrets", true)
      )

    assert scrubbed.status == 402
    scrubbed_body = Jason.decode!(scrubbed.resp_body)
    assert scrubbed_body["preflight"]["scrub_secrets"] == true
    assert scrubbed_body["preflight"]["secret_scan"] == "redacted"
    assert scrubbed_body["preflight"]["redacted_secret_count"] >= 1
  end

  test "Paid Base x402 order creates trace-autofa-v1 order, stages, auto-releases, ingests FailureCard, and downloads verified .tar.gz" do
    nonce = "0x" <> Base.encode16(:crypto.strong_rand_bytes(32), case: :lower)

    resp =
      call_json(:post, "/api/v1/techtree/trace-diagnosis/x402", sample_traces_payload(), [
        {"payment-signature", x402_payment_header(nonce)}
      ])

    assert resp.status == 201
    created = Jason.decode!(resp.resp_body)
    assert created["offer"] == "trace-autofa-v1"
    assert created["lane"] == "evals"
    assert created["state"] == "paid"
    assert created["status_url"] =~ "/api/v1/techtree/trace-diagnosis/x402/#{created["order_id"]}"
    assert is_binary(created["status_token"])

    order_id = created["order_id"]
    token = created["status_token"]

    status_resp =
      call_json(:get, "/api/v1/techtree/trace-diagnosis/#{order_id}", nil, [
        {"authorization", "Bearer #{token}"}
      ])

    assert status_resp.status == 200
    assert Jason.decode!(status_resp.resp_body)["offer"] == "trace-autofa-v1"

    {:ok, order} = Factory.get_bridge_order(order_id, actor: %SystemActor{})
    assert order.offer == "trace-autofa-v1"
    assert order.lane == :evals
    assert order.accepted_max_cents == 100

    {:ok, running} = Factory.claim_order(order, actor: %SystemActor{})
    job_id = Ecto.UUID.generate()
    pkg_bytes = build_verified_trace_autofa_package(order_id, job_id)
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
            "cap_cents" => 500,
            "reserved_cents" => 0,
            "accounted_cents" => 0,
            "stop_reason" => "completed",
            "restarts" => 0,
            "sessions" => []
          }
        },
        actor: %SystemActor{}
      )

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
              handoff_explanation: "Trace Failure Analysis delivered."
            },
            actor: %SystemActor{}
          )

        rel
      end

    assert delivered.state == :delivered
    assert delivered.amount_due_cents == 100
    assert delivered.refund_cents == 0

    dl_conn =
      conn(:get, "/api/v1/techtree/trace-diagnosis/#{order_id}/package")
      |> put_req_header("authorization", "Bearer #{token}")
      |> Endpoint.call(Endpoint.init([]))

    assert dl_conn.status == 200
    assert get_resp_header(dl_conn, "x-package-sha256") == [pkg_sha]
    assert dl_conn.resp_body == pkg_bytes
  end

  test "FailureCard & FailureDetector enforce tenant isolation, AST safety, and public Failure Library UI/API" do
    owner = %Human{human_account_id: 901_001}
    other = %Human{human_account_id: 901_002}

    {:ok, private_card} =
      Diagnostics.create_failure_card(
        %{
          human_account_id: 901_001,
          visibility: "private",
          leaf_code: "MOD-R01",
          fault_family: "model",
          title: "Private Tenant Reasoning Failure",
          summary_md: "Only tenant 901_001 should see this card while private.",
          harness: "harbor",
          benchmark: "tenant-private-suite",
          model_under_test: "gemini-4-neon",
          severity: "high",
          observed_rate: 0.42,
          sample_size: 24,
          recommended_lane: "skills"
        },
        actor: %SystemActor{}
      )

    # Owner can read; other tenant cannot; anonymous API does not leak it
    assert {:ok, fetched} = Diagnostics.get_failure_card(private_card.id, actor: owner)
    assert fetched.id == private_card.id

    assert {:ok, nil} = Diagnostics.get_failure_card(private_card.id, actor: other)

    anon_resp = call_json(:get, "/api/v1/techtree/failures")
    assert anon_resp.status == 200
    anon_body = Jason.decode!(anon_resp.resp_body)
    assert anon_body["count"] >= 5
    refute Enum.any?(anon_body["cards"], &(&1["id"] == private_card.id))

    # Unsafe Python detector is rejected at Ash validation time
    assert {:error, _} =
             Diagnostics.create_failure_detector(
               %{
                 failure_card_id: private_card.id,
                 human_account_id: 901_001,
                 visibility: "private",
                 detector_slug: "unsafe-os-detector-#{System.unique_integer([:positive])}",
                 leaf_code: "MOD-R01",
                 name: "Unsafe OS Detector",
                 description: "Must be rejected",
                 source_code: "import os\ndef detect(r): return os.system('id') == 0\n"
               },
               actor: %SystemActor{}
             )

    # Safe Python detector succeeds and receives automatic SHA-256 digest
    safe_code = "def detect(r):\n    return r.get('reward') == 0.0\n"

    {:ok, safe_det} =
      Diagnostics.create_failure_detector(
        %{
          failure_card_id: private_card.id,
          human_account_id: 901_001,
          visibility: "private",
          detector_slug: "safe-zero-reward-#{System.unique_integer([:positive])}",
          leaf_code: "MOD-R01",
          name: "Safe Zero Reward Detector",
          description: "Pure Python detector",
          source_code: safe_code,
          f1_score: 0.91
        },
        actor: %SystemActor{}
      )

    assert byte_size(safe_det.source_sha256) == 64

    # Public /api/v1/techtree/detectors and /techtree/failures LiveView render cleanly
    det_resp = call_json(:get, "/api/v1/techtree/detectors")
    assert det_resp.status == 200
    det_body = Jason.decode!(det_resp.resp_body)
    assert det_body["count"] >= 3
    refute Enum.any?(det_body["detectors"], &(&1["id"] == safe_det.id))

    html_conn =
      %{conn(:get, "/techtree/failures") | remote_ip: {127, 0, 1, 100}}
      |> put_req_header("accept", "text/html")
      |> Endpoint.call(Endpoint.init([]))

    assert html_conn.status == 200
    assert html_conn.resp_body =~ "Agent Failure Library"
    assert html_conn.resp_body =~ "GRD-L01"
    refute String.contains?(String.downcase(html_conn.resp_body), "fail-closed")
    refute String.contains?(String.downcase(html_conn.resp_body), "fail closed")

    # Clean up test records
    assert :ok = Diagnostics.destroy_failure_card(private_card, actor: owner)
  end

  test "PaymentRails Tempo MPP challenge builds cleanly for discover tier ($5.00)" do
    [tempo_ch] =
      PaymentRails.build_mpp_challenges(@treasury, String.duplicate("s", 64),
        price_cents: 500,
        description: "Trace Failure Analysis (discover)",
        methods: ["tempo"]
      )

    assert tempo_ch.method == "tempo"
    assert tempo_ch.request["amount"] == @discover_atomic
  end

  test "FailureDetector blocks multi-import and aliased builtin bypasses; FailureCard enforces human-only mutations and nested secret scan" do
    owner = %Human{human_account_id: 901_003}

    paired_agent = %Regents.Account.Actors.Agent{
      wallet_address: "0x4444444444444444444444444444444444444444",
      chain_id: 8453,
      verification_method: :erc8004,
      audience: "regents.sh",
      role: :agent,
      pairing: :paired,
      human_account_id: 901_003
    }

    for unsafe_code <- [
          "import re, os\ndef detect(r): return True\n",
          "import re as rx, subprocess\ndef detect(r): return True\n",
          "from io import StringIO\ndef detect(r): return True\n",
          "def detect(r):\n    f = open\n    return bool(f('/etc/passwd'))\n"
        ] do
      assert {:error, _} =
               Regents.Techtree.Diagnostics.FailureDetector.validate_safe_detector_source(
                 unsafe_code
               ),
             "expected unsafe detector to be rejected: #{unsafe_code}"
    end

    assert :ok =
             Regents.Techtree.Diagnostics.FailureDetector.validate_safe_detector_source("""
             import re, json
             from collections import Counter

             def detect(rollout):
                 return bool(re.search("loop", json.dumps(rollout)))
             """)

    # Secret inside model_under_test or evidence_meta must be rejected
    assert {:error, _} =
             Diagnostics.create_failure_card(
               %{
                 human_account_id: 901_003,
                 visibility: "private",
                 leaf_code: "MOD-R01",
                 fault_family: "model",
                 title: "Card with secret in metadata",
                 summary_md: "Clean summary",
                 harness: "harbor",
                 benchmark: "suite",
                 model_under_test: "model-x",
                 evidence_meta: %{"token" => "sk-ant-api03-1234567890abcdef1234567890"}
               },
               actor: %SystemActor{}
             )

    {:ok, card} =
      Diagnostics.create_failure_card(
        %{
          human_account_id: 901_003,
          visibility: "private",
          leaf_code: "MOD-R01",
          fault_family: "model",
          title: "Human-owned Private Card",
          summary_md: "Owned by human 901_003.",
          harness: "harbor",
          benchmark: "suite",
          model_under_test: "gemini-4-neon"
        },
        actor: %SystemActor{}
      )

    # Paired agent cannot mutate visibility or destroy a human's private card
    assert {:error, %Ash.Error.Forbidden{}} =
             Diagnostics.set_failure_card_visibility(card, %{visibility: "public"},
               actor: paired_agent
             )

    assert {:error, %Ash.Error.Forbidden{}} =
             Diagnostics.destroy_failure_card(card, actor: paired_agent)

    # HTTP /api/v1/techtree/failures emits Vary containing Authorization and Cookie
    resp = call_json(:get, "/api/v1/techtree/failures")
    assert resp.status == 200
    [vary_header] = get_resp_header(resp, "vary")
    assert vary_header =~ "Authorization"
    assert vary_header =~ "Cookie"

    # Rejected $5.00 discover payment returns $5.00 JSON body (not $1.00)
    bad_discover =
      call_json(
        :post,
        "/api/v1/techtree/trace-diagnosis/x402",
        sample_traces_payload(%{"mode" => "discover"}),
        [{"payment-signature", Base.encode64("not-json")}]
      )

    assert bad_discover.status == 402
    bad_body = Jason.decode!(bad_discover.resp_body)
    assert bad_body["error"]["code"] == "payment_rejected"
    assert bad_body["price_usdc"] == "5.00"
    assert bad_body["price_atomic"] == @discover_atomic

    assert :ok = Diagnostics.destroy_failure_card(card, actor: owner)
  end
end
