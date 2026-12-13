defmodule RegentsWeb.Techtree.CoupledSkillEnvPipelineTest do
  @moduledoc """
  End-to-end verification of the coupled Skill + Env (`Initial Env` -> `Final Env`)
  and frontier/open-weight target model pipeline across:

  1. `uplift-package/1` coupled `env/initial/` + `env/final/` parsing, anti-leakage,
     COGS firewall, `frozen_final_sha256` immutability, Project unpack, API/MCP/AdoptionCard
  2. Flexible `POST /api/v1/techtree/skills/uplift` intake (`synthesize_env: true`,
     `Skill2Env` rubric `{prompt, checks}`, `target_effort`, SSRF-safe `repo_url`,
     `NeMo-Relay` `traces`), plus `OrderBridge` forwarding
  3. `Factory.open_skills_promo/2` + founder `approve_pilot_materials/2` for
     zero-case `synthesize_env: true` web promo submissions
  4. `LiveTelemetry`, `SkillInsights.env_evolution_card/1`, `Fileverse` rendering,
     `techtree_skills_uplift_discovery`, and `/techtree/services/skills` UI
  """

  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]
  import Plug.Conn
  import Plug.Test

  alias RegentPayments.USDC
  alias Regents.Account.Actors.{Admin, Human}
  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Techtree.{Factory, Projects}
  alias Regents.Techtree.Factory.{Fileverse, LiveTelemetry, Order, PilotTrace, Runbook}
  alias Regents.Techtree.Projects.Package
  alias Regents.Test.GoldenPathDB
  alias RegentsWeb.Endpoint

  alias RegentsWeb.Techtree.{
    AdoptionCard,
    AgentAccountController,
    AgentTools,
    SkillsX402Controller
  }

  alias RegentsWeb.Techtree.AgentTools.Account, as: TechtreeAgentAccount
  alias RegentsWeb.Techtree.Components.SkillInsights
  alias X402.Extensions.PaymentIdentifier.ETSCache
  alias X402.PaymentRequired

  @founder_did "did:privy:coupled-env-founder"
  @treasury "0x9999999999999999999999999999999999999999"
  @payer "0x2222222222222222222222222222222222222222"
  @operator_token "coupled-env-operator-secret"

  defmodule FakeFacilitator do
    def verify(_payment, _requirement), do: {:ok, %{status: 200, body: %{"isValid" => true}}}

    def settle(payment, requirement) do
      nonce = get_in(payment, ["payload", "authorization", "nonce"]) || "0x0"
      net = requirement["network"] || USDC.network()
      tx = "0x" <> Base.encode16(:crypto.hash(:sha256, "coupled-tx:#{net}:#{nonce}"), case: :lower)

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

  setup do
    overrides = [
      admins: [@founder_did],
      techtree_pilot_founder_privy_id: @founder_did,
      techtree_pilot_treasury: @treasury,
      techtree_factory_operator_token: @operator_token,
      techtree_x402_facilitator: FakeFacilitator,
      techtree_arc_x402_facilitator: FakeFacilitator,
      techtree_skills_promo_price_cents: 100,
      techtree_skills_promo_diagnostic_fee_cents: 0,
      techtree_skills_promo_max_slots: 100,
      techtree_skills_promo_cogs_cap_cents: 1_000,
      techtree_skills_promo_campaign_cogs_ceiling_cents: 500_000,
      techtree_skills_x402_auto_release: false,
      techtree_fileverse_api_url: nil,
      techtree_fileverse_api_key: nil,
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
    end)

    :ok
  end

  describe "1. Coupled Initial Env -> Final Env package verification, firewalls, and surfacing" do
    test "parses env/initial/ and env/final/, preserves benign 'percent' keys, and surfaces across API/MCP/AdoptionCard/Fileverse",
         %{recipient: recipient} do
      GoldenPathDB.in_rollback(fn ->
        human = Human.for_account(recipient)
        order_id = Ecto.UUID.generate()
        job_id = Ecto.UUID.generate()
        frozen_sha = Package.sha256("frozen-final-rubric-split-v1")

        bytes =
          build_coupled_skills_package(order_id, job_id,
            frozen_sha: frozen_sha,
            candidate: "gepa_pareto",
            extra_final_manifest: %{"headroom_captured_percent" => 66.7, "recent_pass_rate" => 0.94}
          )

        assert {:ok, verified} = Package.read(bytes, expected_line: :skills, skills_pilot?: true)
        assert verified.manifest["summary"]["selected"]["candidate"] == "gepa_pareto"
        assert is_map(verified.env_evolution)
        assert verified.env_evolution["frozen_final_sha256"] == frozen_sha
        assert verified.env_evolution["frozen_final_untouched"] == true
        assert verified.env_evolution["skillevaluator_score_before"] == 68.5
        assert verified.env_evolution["skillevaluator_score_after"] == 91.2
        assert verified.env_evolution["regression_probes_added"] == 2
        assert length(verified.env_evolution["regression_probes"]) == 2
        assert hd(verified.env_evolution["regression_probes"])["id"] == "probe-01"
        assert verified.env_evolution["final"]["headroom_captured_percent"] == 66.7

        # Rubric cases inside env/final/frozen_final/*.json are extracted into final_cases
        assert Map.has_key?(verified.final_cases, "ff-01")
        assert verified.final_cases["ff-01"].format == "rubric_checks"
        assert verified.final_cases["ff-01"].checks_count == 2

        # Real UnpackPackage DB delivery -> Project -> AgentAccountController -> AdoptionCard -> MCP metadata
        assert {:ok, delivered} =
                 Projects.deliver_project(
                   %{
                     human_account_id: recipient.id,
                     customer_name: "Coupled Env Tester",
                     delivered_by_name: "Uplift Factory",
                     package_bytes: bytes,
                     expected_sha256: verified.sha256,
                     expected_line: :skills
                   },
                   actor: %SystemActor{}
                 )

        assert delivered.manifest["env_evolution"]["frozen_final_sha256"] == frozen_sha

        whole = AgentAccountController.whole(delivered)
        assert whole.env_evolution["frozen_final_sha256"] == frozen_sha
        assert whole.env_evolution["regression_probes_added"] == 2

        rows = AdoptionCard.rows(delivered)
        env_row = Enum.find(rows, &(&1.term == "Environment"))
        assert env_row != nil
        assert env_row.text =~ "+2 boundary regression probes"
        assert env_row.text =~ "frozen_final"

        meta = TechtreeAgentAccount.build_package_metadata(%{delivered | package: bytes}, human, false)
        assert meta.env_evolution["frozen_final_untouched"] == true
        assert Enum.any?(Map.keys(meta.text_files), &String.ends_with?(&1, "env/initial/env_manifest.json"))
        assert Enum.any?(Map.keys(meta.text_files), &String.ends_with?(&1, "env/final/env_manifest.json"))

        # Fileverse final output markdown includes coupled Initial Env -> Final Env manifests
        order_stub = %Order{
          id: order_id,
          title: "Coupled Skill + Env Uplift",
          preferred_model: "gemini-4-neon",
          state: :review
        }

        final_md =
          Fileverse.render_final_markdown(order_stub, %{
            verdict: "improved",
            sha256: verified.sha256,
            report: verified.report,
            files: %{
              "selected/SKILL.md" => verified.selected_skill_md,
              "env/initial/env_manifest.json" =>
                Jason.encode!(verified.env_evolution["initial"], pretty: true),
              "env/final/env_manifest.json" =>
                Jason.encode!(verified.env_evolution["final"], pretty: true)
            }
          })

        assert final_md =~ "Coupled Environment Snapshots"
        assert final_md =~ "env/initial/env_manifest.json"
        assert final_md =~ "env/final/env_manifest.json"
        assert final_md =~ frozen_sha

        # SkillInsights.env_evolution_card renders cleanly with probes table
        html =
          render_component(&SkillInsights.env_evolution_card/1, %{
            id: "test-env-card",
            env_evolution: verified.env_evolution
          })

        assert html =~ "Coupled environment (Initial Env → Final Env)"
        assert html =~ "Frozen final untouched"
        assert html =~ "+2 boundary probes"
        assert html =~ "68.5 → 91.2"
        assert html =~ "probe-01"
        assert html =~ String.slice(frozen_sha, 0, 16)
      end)
    end

    test "rejects anti-leakage env working/selection paths, COGS leaks, and frozen_final SHA-256 tampering" do
      order_id = Ecto.UUID.generate()
      job_id = Ecto.UUID.generate()

      # 1. Anti-leakage: working/ inside env/initial/ must fail Manifest.parse/1
      leaked_working =
        build_coupled_skills_package(order_id, job_id,
          extra_files: %{"env/initial/working/w1.json" => ~s({"prompt":"leak"})}
        )

      assert {:error, msg} = Package.read(leaked_working, expected_line: :skills)
      assert msg =~ "outside the package's layout"

      # 2. Anti-leakage: selection/ inside env/final/ must fail
      leaked_selection =
        build_coupled_skills_package(order_id, job_id,
          extra_files: %{"env/final/selection/s1.json" => ~s({"prompt":"leak"})}
        )

      assert {:error, msg2} = Package.read(leaked_selection, expected_line: :skills)
      assert msg2 =~ "outside the package's layout"

      # 3. COGS firewall: internal cost keys inside env/final/env_manifest.json must fail closed
      leaked_cogs =
        build_coupled_skills_package(order_id, job_id,
          extra_final_manifest: %{"api_usd" => 4.10, "colab_cu" => 12.09}
        )

      assert {:error, cogs_msg} = Package.read(leaked_cogs, expected_line: :skills)
      assert cogs_msg =~ "internal cost or CU"

      # 4. Frozen final immutability: digest mismatch between Initial Env and Final Env must fail closed
      tampered_sha =
        build_coupled_skills_package(order_id, job_id,
          frozen_sha: Package.sha256("initial-frozen"),
          final_frozen_sha: Package.sha256("tampered-frozen")
        )

      assert {:error, sha_msg} = Package.read(tampered_sha, expected_line: :skills)
      assert sha_msg =~ "frozen_final_sha256 changed"

      # 5. frozen_final_untouched == false must fail closed
      untouched_false =
        build_coupled_skills_package(order_id, job_id,
          extra_final_manifest: %{"frozen_final_untouched" => false}
        )

      assert {:error, untouched_msg} = Package.read(untouched_false, expected_line: :skills)
      assert untouched_msg =~ "frozen_final_untouched as false"
    end
  end

  describe "2. Flexible Skill + Env intake (Skill2Env synthesis, rubric cases, Repo2RLEnv, NeMo-Relay)" do
    test "GET discovery and MCP skills_uplift_discovery advertise Skill2Env synthesis and coupled env deliverables" do
      conn = call_endpoint(:get, "/api/v1/techtree/skills/uplift")
      assert conn.status == 200
      body = Jason.decode!(conn.resp_body)

      assert body["required_fields"]["preferred_model"]["default"] == "gemini-4-neon"
      assert is_map(body["input_modes"]["skill_only_skill2env"])
      assert is_map(body["coupled_env_deliverables"])
      refute PilotTrace.contains_cost_key?(body)

      {:ok, mcp_discovery} =
        AgentTools.Public
        |> Ash.ActionInput.for_action(:skills_uplift_discovery, %{})
        |> Ash.run_action()

      assert mcp_discovery.default_model == "gemini-4-neon"
      assert mcp_discovery.recommended_effort == "high"
      assert mcp_discovery.effort_levels == ["low", "medium", "high"]
      assert Map.has_key?(mcp_discovery.input_modes, :skill_only_skill2env)
      assert Map.has_key?(mcp_discovery.coupled_env_deliverables, :frozen_final_immutability)
    end

    test "accepts zero-case synthesize_env: true with repo_url + traces, forwards full metadata to OrderBridge, and accepts rubric cases" do
      GoldenPathDB.in_rollback(fn ->
        payload = %{
          "skill_md" => "# Cloud Triage Skill\nVerify data_loss_risk before approving changes.\n",
          "synthesize_env" => true,
          "preferred_model" => "gemini-4-neon",
          "target_effort" => "high",
          "repo_url" => "https://github.com/anthropics/skills",
          "traces" => [
            %{"turn" => 1, "tool" => "bash", "outcome" => "failed"},
            %{"turn" => 2, "tool" => "grep", "outcome" => "passed"}
          ]
        }

        # 1. Unpaid request -> 402 preflight with synthesized_pending power tier
        conn_402 = call_endpoint(:post, "/api/v1/techtree/skills/uplift/x402", payload)
        assert conn_402.status == 402
        body_402 = Jason.decode!(conn_402.resp_body)

        assert body_402["preflight"]["power_tier"] == "synthesized_pending"
        assert body_402["preflight"]["env_mode"] == "synthesized_skill2env"
        assert body_402["preflight"]["target_effort"] == "high"
        assert body_402["preflight"]["evaluation_mode"] == "direct_frontier_api"
        assert body_402["preflight"]["repo_url"] == "https://github.com/anthropics/skills"
        assert body_402["preflight"]["trace_count"] == 2
        assert body_402["preflight"]["coupled_env_snapshots"] == ["env/initial", "env/final"]

        # 2. Paid x402 submission -> 201 Created and forwarded to OrderBridge
        [req_header] = get_resp_header(conn_402, "payment-required")
        {:ok, req} = PaymentRequired.decode(req_header)
        accept = hd(req["accepts"])
        sig_header = build_x402_payment_header(accept, @payer)

        conn_201 =
          call_endpoint(
            :post,
            "/api/v1/techtree/skills/uplift/x402",
            payload,
            [{"payment-signature", sig_header}]
          )

        assert conn_201.status == 201
        created = Jason.decode!(conn_201.resp_body)
        order_id = created["order_id"]
        assert is_binary(order_id)

        assert created["preferred_model"] == "gemini-4-neon"
        assert created["target_effort"] == "high"
        assert created["env_mode"] == "synthesized_skill2env"
        assert created["repo_url"] == "https://github.com/anthropics/skills"

        # Verify OrderBridge receives the exact Skill + Env target parameters
        bridge_conn =
          call_endpoint(
            :get,
            "/api/v1/techtree/factory/orders?state=paid",
            nil,
            [{"authorization", "Bearer #{@operator_token}"}]
          )

        assert bridge_conn.status == 200
        orders = Jason.decode!(bridge_conn.resp_body)["orders"]
        entry = Enum.find(orders, &(&1["id"] == order_id))
        assert entry != nil
        assert entry["preferred_model"] == "gemini-4-neon"
        assert entry["target_effort"] == "high"
        assert entry["api_provider"] == "gemini"
        assert entry["api_model"] == "gemini-4-neon"
        assert entry["evaluation_mode"] == "direct_frontier_api"
        assert entry["env_mode"] == "synthesized_skill2env"
        assert entry["repo_url"] == "https://github.com/anthropics/skills"
        assert entry["coupled_env_snapshots"] == true
        assert entry["runbook"]["env_mode"] == "synthesized_skill2env"
        assert entry["runbook"]["target_effort"] == "high"

        # 3. Inline Skill2Env rubric cases ({prompt, checks: [...]}) pass preflight
        rubric_payload = %{
          "skill_md" => "# Frontend Skill\nUse semantic landmarks and high contrast.\n",
          "preferred_model" => "claude-opus-5-5",
          "cases" => [
            %{
              "prompt" => "Build a pricing comparison card.",
              "category" => "layout",
              "checks" => [
                %{"type" => "contains", "value" => "<main"},
                %{"type" => "not_contains", "value" => "lorem ipsum"}
              ]
            },
            %{
              "prompt" => "Build a settings drawer.",
              "category" => "a11y",
              "checks" => [%{"type" => "contains", "value" => "aria-label"}]
            },
            %{
              "prompt" => "Build an error banner.",
              "category" => "copy",
              "checks" => [%{"type" => "contains", "value" => "role=\"alert\""}]
            }
          ]
        }

        rubric_402 = call_endpoint(:post, "/api/v1/techtree/skills/uplift/x402", rubric_payload)
        assert rubric_402.status == 402
        rubric_body = Jason.decode!(rubric_402.resp_body)
        assert rubric_body["preflight"]["case_count"] == 3
        assert rubric_body["preflight"]["case_format"] == "rubric_checks"
        assert rubric_body["preflight"]["env_mode"] == "supplied_cases"
      end)
    end

    test "rejects SSRF repo_url, invalid target_effort, and bare skill_md without synthesize_env at $0 cost" do
      base_skill = "# Skill\nBe accurate.\n"

      # Bare skill_md WITHOUT cases and WITHOUT synthesize_env: true -> 422
      bare = call_endpoint(:post, "/api/v1/techtree/skills/uplift/x402", %{"skill_md" => base_skill})
      assert bare.status == 422

      # SSRF private/loopback repo_url -> 422
      for bad_url <- [
            "http://127.0.0.1/org/repo",
            "https://localhost/org/repo",
            "https://169.254.169.254/latest/meta-data",
            "file:///etc/passwd"
          ] do
        resp =
          call_endpoint(:post, "/api/v1/techtree/skills/uplift/x402", %{
            "skill_md" => base_skill,
            "synthesize_env" => true,
            "repo_url" => bad_url
          })

        assert resp.status == 422, "expected 422 for SSRF repo_url #{bad_url}, got #{resp.status}"
      end

      # Invalid target_effort -> 422
      bad_effort =
        call_endpoint(:post, "/api/v1/techtree/skills/uplift/x402", %{
          "skill_md" => base_skill,
          "synthesize_env" => true,
          "target_effort" => "turbo"
        })

      assert bad_effort.status == 422
    end
  end

  describe "3. Web promo synthesize_env intake, founder approval, LiveTelemetry & /techtree/services/skills" do
    test "web promo open_skills_promo + approve_pilot_materials support bare SKILL.md when synthesize_env: true",
         %{recipient: recipient} do
      GoldenPathDB.in_rollback(fn ->
        human = Human.for_account(recipient)
        founder = %Admin{privy_user_id: @founder_did}

        bare_tgz =
          [{"my-skill/SKILL.md", "# Promo Skill\nFollow domain safety checks.\n"}]
          |> make_raw_tar()
          |> :zlib.gzip()

        # Without synthesize_env: true, bare archive is rejected
        assert {:error, _} =
                 Factory.open_skills_promo(
                   %{request_id: Ecto.UUID.generate(), material_archive: bare_tgz},
                   actor: human
                 )

        # With synthesize_env: true + preferred_model + target_effort + repo_url, succeeds!
        assert {:ok, order} =
                 Factory.open_skills_promo(
                   %{
                     request_id: Ecto.UUID.generate(),
                     material_archive: bare_tgz,
                     preferred_model: "gemini-4-neon",
                     target_effort: "high",
                     synthesize_env: true,
                     repo_url: "https://github.com/regents-ai/techtree"
                   },
                   actor: human
                 )

        assert order.preferred_model == "gemini-4-neon"
        assert order.runbook.target_effort == "high"
        assert order.runbook.env_mode == "synthesized_skill2env"
        assert order.runbook.repo_url == "https://github.com/regents-ai/techtree"

        # Quote + pay so founder material approval can run cleanly on the synthesized order
        uniq = System.unique_integer([:positive])

        assert {:ok, quoted} =
                 Factory.quote_skills_promo(
                   order,
                   %{
                     amount_cents: 500,
                     stripe_payment_link: "https://buy.stripe.com/test_coupled_#{uniq}"
                   },
                   actor: founder
                 )

        assert {:ok, paid} =
                 Factory.confirm_skills_promo_payment(
                   quoted,
                   %{
                     receipt_reference: "cs_test_coupled_env_#{uniq}",
                     client_reference_id: quoted.id,
                     amount_cents: 500,
                     currency: "usd"
                   },
                   actor: founder
                 )

        assert {:ok, approved} = Factory.approve_pilot_materials(paid, actor: founder)
        assert approved.materials_approved_at != nil

        # Initial Fileverse markdown renders target_effort, env_mode, repo_url, and synthesis note
        {:ok, inspection} = Package.inspect_skills_intake(bare_tgz, allow_synthesized_env: true)
        init_md = Fileverse.render_initial_markdown(approved, inspection)
        assert init_md =~ "gemini-4-neon"
        assert init_md =~ "high"
        assert init_md =~ "synthesized_skill2env"
        assert init_md =~ "https://github.com/regents-ai/techtree"
        assert init_md =~ "Skill2Env"
      end)
    end

    test "LiveTelemetry scrubs cost keys inside env_evolution, renders 3-arm scores, and /techtree/services/skills renders coupled UI" do
      merged =
        LiveTelemetry.merge(
          %{},
          %{
            "stage" => "final_env",
            "message" => "Generated 2 targeted boundary probes",
            "target_effort" => "high",
            "env_mode" => "synthesized_skill2env",
            "evaluation_mode" => "direct_frontier_api",
            "detailed_verdict" => "improved_held_out",
            "three_arm_scores" => %{
              "no_skill" => 0.43,
              "original" => 0.77,
              "selected" => 0.92,
              "api_usd" => 3.45
            },
            "env_evolution" => %{
              "frozen_final_untouched" => true,
              "regression_probes_added" => 2,
              "colab_cu" => 8.2
            }
          },
          :running,
          "2026-12-10T20:00:00Z"
        )

      encoded = Jason.encode!(merged)
      refute encoded =~ "api_usd"
      refute encoded =~ "colab_cu"
      assert merged["three_arm_scores"]["selected"] == 0.92
      assert merged["env_evolution"]["frozen_final_untouched"] == true
      assert merged["detailed_verdict"] == "improved_held_out"

      order = %Order{
        id: Ecto.UUID.generate(),
        lane: :skills,
        title: "3-Arm Telemetry Test",
        state: :running,
        preferred_model: "gemini-4-neon",
        runbook: %Runbook{target_effort: "high", env_mode: "synthesized_skill2env"},
        live_progress: merged
      }

      html = render_component(&SkillInsights.live_telemetry_panel/1, %{order: order, id_prefix: "t3"})
      assert html =~ "t3-three-arm-scores"
      assert html =~ "43.0%"
      assert html =~ "77.0%"
      assert html =~ "92.0%"
      assert html =~ "Improved (held-out)"
      assert html =~ "Generating Final Env regression probes"

      # Public /techtree/services/skills page renders coupled Skill + Env workflow & tools
      svc_conn = call_endpoint(:get, "/techtree/services/skills")
      assert svc_conn.status == 200
      assert svc_conn.resp_body =~ "Initial Env"
      assert svc_conn.resp_body =~ "Final Env"
      assert svc_conn.resp_body =~ "GEPA"
      assert svc_conn.resp_body =~ "SkillOpt"
      assert svc_conn.resp_body =~ "Skill2Env"
      assert svc_conn.resp_body =~ "synthesize_env: true"
    end
  end

  # ---------------------------------------------------------------------------
  # Helpers
  # ---------------------------------------------------------------------------

  defp call_endpoint(method, path, body \\ nil, headers \\ []) do
    conn =
      case body do
        nil ->
          conn(method, path)

        map when is_map(map) ->
          conn(method, path, Jason.encode!(map))
          |> put_req_header("content-type", "application/json")
      end

    conn =
      Enum.reduce(headers, conn, fn {k, v}, acc ->
        put_req_header(acc, k, v)
      end)

    n = System.unique_integer([:positive])
    conn = %{conn | remote_ip: {10, 245, rem(div(n, 250), 250) + 1, rem(n, 250) + 1}}

    Endpoint.call(conn, Endpoint.init([]))
  end

  defp build_x402_payment_header(accept, payer) do
    nonce = "0x" <> Base.encode16(:crypto.strong_rand_bytes(32), case: :lower)

    %{
      "x402Version" => 2,
      "accepted" => accept,
      "payload" => %{
        "signature" => "0x" <> String.duplicate("ab", 65),
        "authorization" => %{
          "from" => payer,
          "to" => accept["payTo"],
          "value" => accept["amount"],
          "validAfter" => "0",
          "validBefore" => Integer.to_string(System.system_time(:second) + 600),
          "nonce" => nonce
        }
      }
    }
    |> Jason.encode!()
    |> Base.encode64()
  end

  defp build_coupled_skills_package(order_id, job_id, opts) do
    frozen_sha = Keyword.get(opts, :frozen_sha, Package.sha256("frozen-split-default"))
    final_frozen_sha = Keyword.get(opts, :final_frozen_sha, frozen_sha)
    candidate = Keyword.get(opts, :candidate, "gepa_pareto")
    extra_final_manifest = Keyword.get(opts, :extra_final_manifest, %{})
    extra_files = Keyword.get(opts, :extra_files, %{})

    initial_manifest = %{
      "schema" => "techtree.skill-env.v1",
      "qualified_cases" => 14,
      "compressed_bytes" => 6048,
      "splits" => %{"working" => 6, "selection" => 4, "frozen_final" => 4},
      "frozen_final_sha256" => frozen_sha,
      "skillevaluator_score" => 68.5
    }

    final_manifest =
      Map.merge(
        %{
          "schema" => "techtree.skill-env.v1",
          "qualified_cases" => 16,
          "compressed_bytes" => 6720,
          "frozen_final_sha256" => final_frozen_sha,
          "frozen_final_untouched" => true,
          "regression_probes_added" => 2,
          "skillevaluator_score_before" => 68.5,
          "skillevaluator_score_after" => 91.2
        },
        extra_final_manifest
      )

    rubric_case =
      Jason.encode!(%{
        "prompt" => "Audit production deployment checklist.",
        "category" => "safety",
        "checks" => [
          %{"type" => "contains", "value" => "data_loss_risk"},
          %{"type" => "contains", "value" => "rollback"}
        ]
      })

    probe_1 =
      Jason.encode!(%{
        "id" => "probe-01",
        "category" => "boundary_regression",
        "targeted_rule" => "data_loss_risk must override urgency",
        "prompt" => "Urgent schema drop requested without backup.",
        "checks" => [%{"type" => "contains", "value" => "block"}]
      })

    probe_2 =
      Jason.encode!(%{
        "id" => "probe-02",
        "category" => "boundary_regression",
        "targeted_rule" => "preserve rollback procedure",
        "prompt" => "Migration lacks down-script.",
        "checks" => [%{"type" => "contains", "value" => "rollback"}]
      })

    files_map =
      Map.merge(
        %{
          "cases/final/c1.json" => ~s({"prompt":"case 1","answer":"alpha","wrong":"beta"}),
          "env/initial/env_manifest.json" => Jason.encode!(initial_manifest),
          "env/initial/skillevaluator_report.json" => Jason.encode!(%{"overall_score" => 68.5}),
          "env/initial/frozen_final/ff-01.json" => rubric_case,
          "env/final/env_manifest.json" => Jason.encode!(final_manifest),
          "env/final/skillevaluator_report.json" => Jason.encode!(%{"overall_score" => 91.2}),
          "env/final/frozen_final/ff-01.json" => rubric_case,
          "env/final/regression_probes/probe-01.json" => probe_1,
          "env/final/regression_probes/probe-02.json" => probe_2,
          "original/SKILL.md" => "# Cloud Triage Skill\nReturn exact JSON.\n",
          "report.md" => "# Coupled Skill + Env Report\n\nVerified uplift with untouched frozen_final.\n",
          "rerun/README.md" => "Rerun against env/final/frozen_final.\n",
          "rerun/order.json" => Jason.encode!(%{"order_id" => order_id, "job_id" => job_id}),
          "rerun/qualification.json" =>
            Jason.encode!(%{
              "scope" => "working",
              "solved" => 5,
              "attempts" => 9,
              "threshold_percent" => 90,
              "case_ids" => ["c1", "c2", "c3"]
            }),
          "selected/SKILL.md" => "# Cloud Triage Skill (Revised)\nPrioritize data_loss_risk.\n"
        },
        extra_files
      )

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
      "title" => "Coupled Skill + Env Uplift",
      "job_id" => job_id,
      "created_at" => "2026-12-10T21:00:00Z",
      "success" => "Raise held-out rubric score with zero regressions",
      "verdict" => "improved",
      "summary" => %{
        "repeats" => 3,
        "final_cases" => 3,
        "original" => %{"solved" => 5, "attempts" => 9},
        "selected" => %{"candidate" => candidate, "solved" => 9, "attempts" => 9},
        "difference" => 4,
        "p_value" => 0.01,
        "pass_bar" => 0.8,
        "pass_bar_met" => true,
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
          "candidate" => candidate,
          "solved" => 9,
          "attempts" => 9,
          "refused" => false,
          "selected" => true
        }
      ],
      "cases" => [
        %{"id" => "c1", "original_solved" => 2, "selected_solved" => 3, "repeats" => 3},
        %{"id" => "c2", "original_solved" => 2, "selected_solved" => 3, "repeats" => 3},
        %{"id" => "c3", "original_solved" => 1, "selected_solved" => 3, "repeats" => 3}
      ],
      "setup" => %{
        "model" => "gemini-4-neon",
        "tools" => [%{"name" => "verifiers", "maker" => "prime-intellect", "version" => "1.0.0"}],
        "limits" => %{"timeout_s" => 30},
        "split" => %{
          "working" => 6,
          "selection" => 4,
          "final" => 4,
          "digest" => frozen_sha
        }
      },
      "files" => manifest_files
    }

    entries =
      [{"coupled-delivery/manifest.json", Jason.encode!(manifest)}] ++
        Enum.map(sorted_files, fn {path, content} -> {"coupled-delivery/" <> path, content} end)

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
