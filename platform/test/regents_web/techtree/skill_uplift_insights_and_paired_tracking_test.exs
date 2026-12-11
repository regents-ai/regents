defmodule RegentsWeb.Techtree.SkillUpliftInsightsAndPairedTrackingTest do
  @moduledoc """
  End-to-end verification of all 6 Skill Uplift Insight features, paired-agent
  real-time visibility for Privy users, and CLI/MCP/WebMCP/OpenAPI tracking
  parity:

  1. Token-authenticated `/techtree/track/:id` LiveView + SSE streams + form POST download + owner claim
  2. Live search curve, plateau telemetry, strict internal COGS/CU scrubbing, and live-wired `UpliftProcess` stages
  3. Side-by-side & unified `SKILL.md` diff viewer (`SkillDiff`)
  4. Expandable per-case flip matrix & failure autopsy drawer (`SkillInsights.case_flip_matrix`)
  5. Upfront zero-CU preflight, target-model parity, and statistical power meter (`SkillPreflight` + `402` preflight)
  6. Post-delivery drop-in compatibility & next-step guardrails (`SkillInsights.deployment_guardrails_card`)
  7. Paired-agent wallet resolution (non-SIWA x402/MPP -> linked Privy human account + live PubSub broadcast)
  8. Paired-agent tracking tools (`techtree_orders_active`, `techtree_orders_past`, `techtree_orders_track`, `techtree_orders_list` filters, SSE `/orders/:id/events`, and 3-way manifest parity).
  """

  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]
  import Plug.Conn
  import Plug.Test

  alias RegentAgents.Agent, as: PairingAgent
  alias RegentAgents.{PairedAgent, PairingCode, Person}
  alias RegentPayments.USDC
  alias Regents.Account.Actors.{Agent, Human}
  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Techtree.Factory

  alias Regents.Techtree.Factory.{
    LiveTelemetry,
    Order,
    SkillDiff,
    SkillPreflight,
    SkillsX402Promo
  }

  alias Regents.Test.GoldenPathDB
  alias RegentsWeb.Endpoint

  alias RegentsWeb.Techtree.{
    AccountOrdersController,
    AgentTools,
    OrderTrackLive,
    SkillsX402Controller
  }

  alias RegentsWeb.Techtree.AgentTools.Account, as: TechtreeAgentAccount
  alias RegentsWeb.Techtree.Components.{SkillInsights, UpliftProcess}
  alias X402.Extensions.PaymentIdentifier.ETSCache

  @endpoint RegentsWeb.Endpoint
  @treasury "0x9999999999999999999999999999999999999999"

  defmodule FakeFacilitator do
    def verify(_payment, _requirement), do: {:ok, %{status: 200, body: %{"isValid" => true}}}

    def settle(payment, requirement) do
      nonce = get_in(payment, ["payload", "authorization", "nonce"]) || "0x0"
      net = requirement["network"] || USDC.network()
      tx = "0x" <> Base.encode16(:crypto.hash(:sha256, "insight-tx:#{net}:#{nonce}"), case: :lower)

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

    :ok
  end

  setup do
    overrides = [
      techtree_pilot_treasury: @treasury,
      techtree_x402_facilitator: FakeFacilitator,
      techtree_skills_promo_price_cents: 100,
      techtree_skills_promo_diagnostic_fee_cents: 0,
      techtree_skills_promo_max_slots: 100,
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

  describe "1. LiveTelemetry cost scrubbing, plateau chart, and live UpliftProcess workbench" do
    test "strips all internal COGS/CU/cent keys while preserving plateau curve and advancing workbench nodes" do
      merged =
        LiveTelemetry.merge(
          %{},
          %{
            "stage" => "skill_colab",
            "message" => "Round 3 of 6 complete",
            "attempt" => 3,
            "max_attempts" => 6,
            "baseline_score" => 6,
            "baseline_attempts" => 12,
            "baseline_rate" => 0.5,
            "best_score" => 10,
            "best_rate" => 0.8333,
            "elapsed_seconds" => 142,
            "target_model" => "Qwen/Qwen3-8B",
            "gpu" => "L4",
            "stop_reason" => "plateau",
            "cap_cents" => 2000,
            "accounted_cents" => 640,
            "colab_cu" => 4.2,
            "curve" => [
              %{
                "round" => 1,
                "family" => "diagnostic_patch",
                "kept" => true,
                "working_rate" => 0.6667,
                "best_working_rate" => 0.6667,
                "marginal_gain_pp" => 16.67,
                "cumulative_gain_pp" => 16.67,
                "estimated_cents_cumulative" => 180,
                "round_cents" => 180,
                "cents_per_pp_to_date" => 10.8
              },
              %{
                "round" => 2,
                "family" => "format_canonicalizer",
                "kept" => true,
                "working_rate" => 0.8333,
                "best_working_rate" => 0.8333,
                "marginal_gain_pp" => 16.66,
                "cumulative_gain_pp" => 33.33,
                "estimated_cents_cumulative" => 390,
                "round_cents" => 210
              },
              %{
                "round" => 3,
                "family" => "minimal_diff",
                "kept" => false,
                "working_rate" => 0.75,
                "best_working_rate" => 0.8333,
                "marginal_gain_pp" => 0.0,
                "cumulative_gain_pp" => 33.33,
                "estimated_cents_cumulative" => 640,
                "round_cents" => 250
              }
            ],
            "plateau" => %{
              "peak_reached_round" => 2,
              "peak_reached_cents" => 390,
              "first_gain_round" => 1,
              "first_gain_cents" => 180,
              "total_gain_pp" => 33.33,
              "post_peak_wasted_cents" => 250,
              "stop_reason" => "plateau"
            },
            "preflight" => %{
              "oracle_ok" => true,
              "nop_ok" => true,
              "leakage_ok" => true,
              "cost_usd" => 1.5
            }
          },
          :running,
          "2026-12-10T15:00:00Z"
        )

      encoded = Jason.encode!(merged)
      refute encoded =~ "cap_cents"
      refute encoded =~ "accounted_cents"
      refute encoded =~ "round_cents"
      refute encoded =~ "estimated_cents_cumulative"
      refute encoded =~ "cents_per_pp"
      refute encoded =~ "peak_reached_cents"
      refute encoded =~ "colab_cu"
      refute encoded =~ "cost_usd"

      assert merged["stage"] == "skill_colab"
      assert merged["target_model"] == "Qwen/Qwen3-8B"
      assert merged["stop_reason"] == "plateau"
      assert length(merged["rounds"]) == 3
      assert merged["plateau"]["peak_round"] == 2
      assert merged["plateau"]["plateaued"] == true
      assert merged["preflight"]["oracle_ok"] == true

      # Verify UpliftProcess advances live nodes based on live_progress stage
      order = %Order{
        id: Ecto.UUID.generate(),
        lane: :skills,
        title: "SQL Policy Skill",
        state: :running,
        preferred_model: "qwen3-8b",
        live_progress: merged
      }

      model = UpliftProcess.from_order(order)
      exec_branch = Enum.find(model.branches, &(&1.id == "execution"))
      base_leaf = Enum.find(exec_branch.leaves, &(&1.id == "run-base"))
      uplift_leaf = Enum.find(exec_branch.leaves, &(&1.id == "run-uplift"))
      screen_leaf = Enum.find(exec_branch.leaves, &(&1.id == "run-screen"))

      assert base_leaf.state == :improved
      assert uplift_leaf.state == :same
      assert uplift_leaf.detail =~ "Search round 3 of 6"
      assert screen_leaf.state == :queued

      # Verify live telemetry component renders SVG plateau curve without cost leaks
      html = render_component(&SkillInsights.live_telemetry_panel/1, %{order: order, id_prefix: "t"})
      assert html =~ "t-plateau-chart"
      assert html =~ "peak reached on round 2 (83.3%)"
      assert html =~ "Stopped at uplift plateau"
      assert html =~ "50.0%"
      assert html =~ "83.3%"
      refute html =~ "accounted_cents"
    end
  end

  describe "2. SkillPreflight, SkillDiff, CaseFlipMatrix, and DeploymentGuardrails" do
    test "SkillPreflight flags smoke-test power for 3 cases and confirmatory power for 12 cases" do
      smoke = SkillPreflight.assess(case_count: 3, skill_md: "# Skill\nBe concise.", preferred_model: "qwen3-8b")
      assert smoke.power_tier == "smoke_test"
      assert smoke.underpowered == true
      assert smoke.split == %{"working" => 1, "choosing" => 1, "final" => 1}
      assert smoke.resolved_model == "Qwen/Qwen3-8B"
      assert smoke.recommended_gpu == "L4"

      conf =
        SkillPreflight.assess(
          case_count: 12,
          skill_md: "# Skill\nRules.",
          preferred_model: "qwen3-8b",
          live_progress: %{"target_model" => "Qwen/Qwen3-8B"}
        )

      assert conf.power_tier == "confirmatory"
      assert conf.underpowered == false
      assert conf.model_parity == "verified"

      html = render_component(&SkillInsights.preflight_contract_card/1, %{preflight: smoke, lane: :skills})
      assert html =~ "Smoke-test power"
      assert html =~ "Qwen/Qwen3-8B"
      assert html =~ "Low statistical power"
    end

    test "SkillDiff computes side-by-side and unified diffs and renders cleanly" do
      diff =
        SkillDiff.build(
          "# Billing Skill\nReturn JSON.\nUse net-30.",
          "# Billing Skill\nReturn exact canonical JSON without prose.\nUse net-30 unless enterprise override applies.",
          rationale: [%{label: "Round 1 · format_canonicalizer", detail: "Removed prose wrapper."}]
        )

      assert diff.changed? == true
      assert diff.stats.added_lines == 2
      assert diff.stats.removed_lines == 2
      assert diff.stats.unchanged_lines == 1

      split_html = render_component(&SkillInsights.skill_diff_viewer/1, %{diff: diff, mode: "side_by_side"})
      assert split_html =~ "SKILL.md diff"
      assert split_html =~ "Why each edit mattered"
      assert split_html =~ "Original SKILL.md"
      assert split_html =~ "Revised SKILL.md"

      unified_html = render_component(&SkillInsights.skill_diff_viewer/1, %{diff: diff, mode: "unified"})
      assert unified_html =~ "Return exact canonical JSON without prose."
    end

    test "CaseFlipMatrix filters cases and expands inline prompt and failure autopsy drawer" do
      cases = [
        %{
          "id" => "c1",
          "original_solved" => 0,
          "selected_solved" => 3,
          "repeats" => 3,
          "original_output" => "Sure! Here is ok.",
          "selected_output" => "ok"
        },
        %{
          "id" => "c2",
          "original_solved" => 3,
          "selected_solved" => 1,
          "repeats" => 3,
          "autopsy" => "Over-compressed edge-case clause."
        }
      ]

      intake_cases = %{
        "c1" => %{prompt: "Return status for valid payload", answer: "ok", wrong: "bad"},
        "c2" => %{prompt: "Handle enterprise override", answer: "net-60", wrong: "net-30"}
      }

      html =
        render_component(&SkillInsights.case_flip_matrix/1, %{
          cases: cases,
          intake_cases: intake_cases,
          filter: "all",
          selected_case: "c2"
        })

      assert html =~ "Held-out case flip matrix"
      assert html =~ "Handle enterprise override"
      assert html =~ "Over-compressed edge-case clause."
      assert html =~ "regression"

      regressed_only =
        render_component(&SkillInsights.case_flip_matrix/1, %{
          cases: cases,
          intake_cases: intake_cases,
          filter: "regressed",
          selected_case: nil
        })

      assert regressed_only =~ "c2"
      refute regressed_only =~ "c1"
    end

    test "DeploymentGuardrails renders model scope warning and smart upgrade CTA" do
      html =
        render_component(&SkillInsights.deployment_guardrails_card/1, %{
          verdict: :improved,
          setup: %{"model" => "Qwen/Qwen3-8B"},
          summary: %{"selected_rate" => 0.78, "pass_bar" => 0.90},
          live_progress: %{"stop_reason" => "plateau"}
        })

      assert html =~ "Target-model scope"
      assert html =~ "Qwen/Qwen3-8B"
      assert html =~ "./rerun.sh"
      assert html =~ "Graduate to Models lane"
    end
  end

  describe "3. Paired-agent linking, live tracker, SSE, and CLI/MCP/WebMCP" do
    test "paired-agent x402 order links to Privy user live, unlocks tracker, and tracks via API/MCP" do
      GoldenPathDB.in_rollback(fn ->
      # 1. Create Privy human user + pair a fresh agent wallet to them
      human_wallet = random_wallet()
      agent_wallet = random_wallet()
      human_account = GoldenPathDB.seed_human_account(wallet_address: human_wallet)

      pair_paired_agent!(human_account.privy_user_id, agent_wallet, "ScoutBot")

      # Subscribe as the paired Privy user's OrdersLive would!
      Phoenix.PubSub.subscribe(Regents.PubSub, Factory.account_orders_topic(human_account.id))

      # 2. First inspect $0 preflight 402 with 3 cases -> surfaces smoke_test power warning!
      inline_payload = %{
        "title" => "Paired Agent Skill Run",
        "preferred_model" => "qwen3-8b",
        "skill_md" => "# Paired Skill\nReturn exact JSON.\n",
        "cases" => [
          %{"id" => "c1", "prompt" => "Check 1", "answer" => "ok", "wrong" => "bad"},
          %{"id" => "c2", "prompt" => "Check 2", "answer" => "yes", "wrong" => "no"},
          %{"id" => "c3", "prompt" => "Check 3", "answer" => "true", "wrong" => "false"}
        ]
      }

      preflight_conn =
        conn(:post, "/api/v1/techtree/skills/uplift/x402", Jason.encode!(inline_payload))
        |> put_req_header("content-type", "application/json")
        |> put_req_header("accept", "application/json")
        |> Endpoint.call(Endpoint.init([]))

      assert preflight_conn.status == 402
      preflight_body = Jason.decode!(preflight_conn.resp_body)
      assert preflight_body["preflight"]["power_tier"] == "smoke_test"
      assert preflight_body["preflight"]["underpowered"] == true
      assert preflight_body["preflight"]["resolved_model"] == "Qwen/Qwen3-8B"

      # 3. Paired agent pays from its paired agent wallet WITHOUT SIWA headers!
      payment_sig = build_x402_signature(agent_wallet, "0x" <> Base.encode16(:crypto.strong_rand_bytes(32), case: :lower))

      paid_conn =
        conn(:post, "/api/v1/techtree/skills/uplift/x402", Jason.encode!(inline_payload))
        |> put_req_header("content-type", "application/json")
        |> put_req_header("accept", "application/json")
        |> put_req_header("payment-signature", payment_sig)
        |> Endpoint.call(Endpoint.init([]))

      assert paid_conn.status == 201
      created = Jason.decode!(paid_conn.resp_body)
      order_id = created["order_id"]
      status_token = created["status_token"]

      # Key guarantee: auto-linked to paired Privy user + live broadcast received immediately!
      assert created["owner_linked"] == true
      assert created["owner_order_url"] =~ "/techtree/account/orders/#{order_id}"
      assert created["agent_wallet"] == agent_wallet
      assert created["tracking_url"] =~ "/techtree/track/#{order_id}#token=#{status_token}"
      assert created["events_url"] =~ "/api/v1/techtree/skills/uplift/x402/#{order_id}/events"
      assert_receive {:account_order_updated, ^order_id}, 1_000

      # 4. Push live progress heartbeat -> arrives on BOTH account_orders_topic and order_topic!
      Phoenix.PubSub.subscribe(Regents.PubSub, Factory.order_topic(order_id))
      {:ok, order} = Factory.get_x402_skills_order(order_id)

      {:ok, _updated} =
        Factory.push_order_progress(
          order,
          %{
            "stage" => "skill_colab",
            "message" => "Round 1 of 4 scored 80%",
            "attempt" => 1,
            "max_attempts" => 4,
            "baseline_rate" => 0.5,
            "best_rate" => 0.8,
            "target_model" => "Qwen/Qwen3-8B",
            "cap_cents" => 2000
          },
          actor: %SystemActor{}
        )

      assert_receive {:account_order_updated, ^order_id}, 1_000
      assert_receive {:order_updated, ^order_id}, 1_000

      # 5. Verify SSE stream emits snapshot event with scrubbed telemetry
      sse_conn =
        conn(:get, "/api/v1/techtree/skills/uplift/x402/#{order_id}/events?once=1")
        |> put_req_header("authorization", "Bearer #{status_token}")
        |> Endpoint.call(Endpoint.init([]))

      assert sse_conn.status == 200
      assert get_resp_header(sse_conn, "content-type") |> hd() =~ "text/event-stream"
      assert sse_conn.resp_body =~ "event: snapshot"
      assert sse_conn.resp_body =~ "skill_colab"
      refute sse_conn.resp_body =~ "cap_cents"

      # 6. Verify HTTP GET /techtree/track/:id renders 200 through full Router + Layouts.description/1
      track_http =
        conn(:get, "/techtree/track/#{order_id}")
        |> put_req_header("accept", "text/html")
        |> Endpoint.call(Endpoint.init([]))

      assert track_http.status == 200
      assert track_http.resp_body =~ "OrderTrackToken"
      assert track_http.resp_body =~ "Live pipeline progress, search plateau curve"

      # And verify /techtree/track/:id unlocks cleanly via token AND renders full unlocked template without KeyError!
      {:ok, track_socket} =
        OrderTrackLive.mount(%{"id" => order_id}, %{}, %Phoenix.LiveView.Socket{
          assigns: %{__changed__: %{}}
        })

      assert track_socket.assigns.auth_mode == :locked

      {:noreply, unlocked} =
        OrderTrackLive.handle_event("authenticate_token", %{"token" => status_token}, track_socket)

      assert unlocked.assigns.auth_mode == :token
      assert unlocked.assigns.order.id == order_id
      assert unlocked.assigns.agent_name == "ScoutBot"
      assert unlocked.assigns.preflight.model_parity == "verified"

      unlocked_html = render_component(&OrderTrackLive.render/1, unlocked.assigns)
      assert unlocked_html =~ "order-track-live-view"
      assert unlocked_html =~ "ScoutBot"
      assert unlocked_html =~ "track-live-telemetry"
      assert unlocked_html =~ "track-preflight-card"

      # 7. Verify paired agent tracking tools (MCP actions + AccountOrdersController)
      {:ok, paired_actor} =
        Agent.with_pairing(%Agent{
          wallet_address: agent_wallet,
          chain_id: 8453,
          verification_method: :siwa,
          audience: "regents"
        })

      {:ok, active_res} =
        TechtreeAgentAccount
        |> Ash.ActionInput.for_action(:orders_active, %{}, actor: paired_actor)
        |> Ash.run_action()

      assert active_res.scope == "active"
      assert active_res.counts.active == 1
      assert active_res.counts.past == 0
      assert [active_order] = active_res.orders
      assert active_order.id == order_id
      assert active_order.submitted_by_agent_wallet == agent_wallet
      assert active_order.progress_summary.stage == "skill_colab"

      {:ok, past_res} =
        TechtreeAgentAccount
        |> Ash.ActionInput.for_action(:orders_past, %{}, actor: paired_actor)
        |> Ash.run_action()

      assert past_res.scope == "past"
      assert past_res.orders == []

      {:ok, tracked} =
        TechtreeAgentAccount
        |> Ash.ActionInput.for_action(:orders_track, %{id: order_id}, actor: paired_actor)
        |> Ash.run_action()

      assert tracked.order_id == order_id
      assert tracked.active == true
      assert tracked.owner_order_url =~ "/techtree/account/orders/#{order_id}"
      assert tracked.events_url =~ "/api/v1/techtree/account/orders/#{order_id}/events"
      assert tracked.progress_summary.stage == "skill_colab"
      assert tracked.preflight.model_parity == "verified"

      # Verify HTTP controller endpoints directly (active, past, status, SSE once=1)
      active_http =
        conn(:get, "/api/v1/techtree/account/orders/active")
        |> assign(:actor, paired_actor)
        |> AccountOrdersController.active(%{})

      assert active_http.status == 200
      assert Jason.decode!(active_http.resp_body)["counts"]["active"] == 1

      status_http =
        conn(:get, "/api/v1/techtree/account/orders/#{order_id}/status")
        |> assign(:actor, paired_actor)
        |> AccountOrdersController.status(%{"id" => order_id})

      assert status_http.status == 200
      assert Jason.decode!(status_http.resp_body)["order_id"] == order_id

      events_http =
        conn(:get, "/api/v1/techtree/account/orders/#{order_id}/events")
        |> assign(:actor, paired_actor)
        |> AccountOrdersController.events(%{"id" => order_id, "once" => "1"})

      assert events_http.status == 200
      assert events_http.resp_body =~ "event: snapshot"
      assert events_http.resp_body =~ order_id
      end)
    end

    test "anonymous wallet-only x402 order can be claimed into a signed-in Privy user's account" do
      GoldenPathDB.in_rollback(fn ->
      human_account = GoldenPathDB.seed_human_account(wallet_address: random_wallet())
      anon_wallet = random_wallet()

      payload = %{
        "title" => "Anonymous Promo Run",
        "skill_md" => "# Anon Skill\nReturn ok.\n",
        "cases" => [
          %{"id" => "a1", "prompt" => "One", "answer" => "ok", "wrong" => "no"},
          %{"id" => "a2", "prompt" => "Two", "answer" => "yes", "wrong" => "no"},
          %{"id" => "a3", "prompt" => "Three", "answer" => "go", "wrong" => "stop"}
        ]
      }

      sig = build_x402_signature(anon_wallet, "0x" <> Base.encode16(:crypto.strong_rand_bytes(32), case: :lower))

      res =
        conn(:post, "/api/v1/techtree/skills/uplift/x402", Jason.encode!(payload))
        |> put_req_header("content-type", "application/json")
        |> put_req_header("accept", "application/json")
        |> put_req_header("payment-signature", sig)
        |> Endpoint.call(Endpoint.init([]))

      assert res.status == 201
      body = Jason.decode!(res.resp_body)
      assert body["owner_linked"] == false

      {:ok, order} = Factory.get_x402_skills_order(body["order_id"])
      assert is_nil(order.human_account_id)

      Phoenix.PubSub.subscribe(Regents.PubSub, Factory.account_orders_topic(human_account.id))

      {:ok, claimed} =
        Factory.claim_x402_order_for_human(order, %Human{human_account_id: human_account.id})

      assert claimed.human_account_id == human_account.id
      order_id = order.id
      assert_receive {:account_order_updated, ^order_id}, 1_000
      end)
    end

    test "3-way parity across Ash MCP AgentTools, WebMCP tool_manifest.json, CLI commands.json, and OpenAPI" do
      mcp_names =
        AgentTools
        |> AshAi.Info.tools()
        |> Enum.map(&Atom.to_string(&1.name))
        |> MapSet.new()

      manifest =
        File.read!("priv/techtree/tool_manifest.json")
        |> Jason.decode!()

      commands =
        File.read!("../cli/techtree/commands.json")
        |> Jason.decode!()

      openapi =
        File.read!("priv/techtree/openapi.json")
        |> Jason.decode!()

      for tool_name <- ~w(techtree_orders_list techtree_orders_active techtree_orders_past techtree_orders_show techtree_orders_track) do
        assert MapSet.member?(mcp_names, tool_name), "Missing #{tool_name} in AgentTools"

        manifest_entry = Enum.find(manifest["tools"], &(&1["name"] == tool_name))
        assert manifest_entry != nil, "Missing #{tool_name} in priv/techtree/tool_manifest.json"
        assert manifest_entry["interfaces"]["webmcp"] == tool_name
        assert manifest_entry["interfaces"]["mcp"] == tool_name

        cmd_entry = Enum.find(commands["commands"], &(&1["webmcp"] == tool_name))
        assert cmd_entry != nil, "Missing #{tool_name} in cli/techtree/commands.json"
        assert cmd_entry["path"] == manifest_entry["http"]["path"]
        assert cmd_entry["operation_id"] == manifest_entry["operation_id"]

        path_spec = openapi["paths"][manifest_entry["http"]["path"]]
        assert path_spec != nil, "Missing OpenAPI path #{manifest_entry["http"]["path"]}"
        assert path_spec["get"]["operationId"] == manifest_entry["operation_id"]
      end

      assert openapi["paths"]["/api/v1/techtree/account/orders/{id}/events"]["get"]["operationId"] ==
               "streamTechtreeOrderEvents"
    end
  end

  defp pair_paired_agent!(privy_did, agent_wallet, name) do
    person = %Person{privy_user_id: privy_did}
    {:ok, %PairingCode.Issued{code: code}} = RegentAgents.issue_pairing_code(actor: person)

    {:ok, %PairedAgent{}} =
      RegentAgents.pair_agent(code, name, :claude_code,
        actor: %PairingAgent{wallet: agent_wallet}
      )

    :ok
  end

  defp random_wallet do
    "0x" <> Base.encode16(:crypto.strong_rand_bytes(20), case: :lower)
  end

  defp build_x402_signature(payer, nonce) do
    now = System.system_time(:second)

    payload = %{
      "x402Version" => 2,
      "accepted" => %{
        "scheme" => "exact",
        "network" => USDC.network(),
        "amount" => SkillsX402Promo.price_atomic(),
        "asset" => USDC.asset(),
        "payTo" => @treasury,
        "maxTimeoutSeconds" => 300,
        "extra" => USDC.signing_domain()
      },
      "payload" => %{
        "signature" => "0x" <> String.duplicate("ab", 65),
        "authorization" => %{
          "from" => payer,
          "to" => @treasury,
          "value" => SkillsX402Promo.price_atomic(),
          "validAfter" => Integer.to_string(now - 60),
          "validBefore" => Integer.to_string(now + 300),
          "nonce" => nonce
        }
      }
    }

    payload |> Jason.encode!() |> Base.encode64()
  end
end
