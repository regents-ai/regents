defmodule RegentsWeb.Techtree.PilotTraceAndAdoptionParityTest do
  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias Regents.Account.Actors.{Agent, Human}
  alias Regents.Techtree.Factory.{Order, PilotTrace, SkillsPromo}
  alias RegentsWeb.Account.AgentBodyReader
  alias RegentsWeb.{Endpoint, Router}
  alias RegentsWeb.Techtree.AccountOrdersController
  alias RegentsWeb.Techtree.AgentTools.Account, as: TechtreeAgentAccount

  @order_id "11111111-2222-3333-4444-555555555555"
  @job_id "job-skills-1205"

  @unpaired_agent %Agent{
    wallet_address: "0x00000000000000000000000000000000000000bb",
    audience: "regents",
    verification_method: :siwa,
    chain_id: 8453
  }

  @paired_agent_actor %Agent{
    wallet_address: "0xAbCdEf00000000000000000000000000000000CC",
    audience: "regents",
    verification_method: :siwa,
    chain_id: 8453,
    pairing_id: "pair_1205",
    privy_user_id: "did:privy:owner1205",
    human_account_id: 42
  }

  setup do
    unless Process.whereis(Regents.RateLimiter), do: start_supervised!(Regents.RateLimiter)

    unless Process.whereis(Regents.PubSub),
      do: start_supervised!({Phoenix.PubSub, name: Regents.PubSub})

    unless Process.whereis(Endpoint),
      do: start_supervised!({Endpoint, server: false})

    for {key, value} <- [app_surfaces: true, read_only: false, signed_per_minute: 30] do
      old = Application.fetch_env(:regents, key)
      Application.put_env(:regents, key, value)

      on_exit(fn ->
        case old do
          {:ok, previous} -> Application.put_env(:regents, key, previous)
          :error -> Application.delete_env(:regents, key)
        end
      end)
    end

    :ok
  end

  describe "PilotTrace validation and customer cost scrubbing" do
    test "accepts customer-safe traces across Skills and factory lanes without cost fields" do
      skills_order = %Order{id: @order_id, lane: :skills, cogs_cap_cents: 800}

      customer_skills_trace =
        Jason.encode!(%{
          "schema" => "skills-run-trace/1",
          "order_id" => @order_id,
          "job_id" => @job_id,
          "steps" => [
            %{
              "id" => "baseline",
              "kind" => "eval",
              "started_at" => "2026-12-05T12:00:00Z",
              "finished_at" => "2026-12-05T12:01:00Z"
            }
          ],
          "attempts" => [
            %{
              "step_id" => "baseline",
              "case_set" => "held_out",
              "case_id" => "invoice_cents_rounding",
              "arm" => "candidate",
              "repeat" => 1,
              "outcome" => "solved",
              "score" => 1.0,
              "started_at" => "2026-12-05T12:00:05Z",
              "finished_at" => "2026-12-05T12:00:10Z"
            }
          ],
          "rounds" => [
            %{
              "round" => 1,
              "solved" => 10,
              "attempts" => 12,
              "kept" => true,
              "started_at" => "2026-12-05T12:00:00Z",
              "finished_at" => "2026-12-05T12:01:00Z"
            }
          ],
          "budget" => %{
            "stop_reason" => "completed",
            "restarts" => 1,
            "session_seconds" => 60,
            "max_lifetime_seconds" => 1800,
            "sessions" => [
              %{"index" => 0, "seconds" => 60, "stop_confirmed" => true}
            ]
          }
        })

      assert {:ok, ^customer_skills_trace, sha} =
               PilotTrace.validate(customer_skills_trace, skills_order, @job_id)

      assert byte_size(sha) == 64

      assert {:ok, safe_bytes} = PilotTrace.customer_bytes(customer_skills_trace)
      decoded = Jason.decode!(safe_bytes)

      assert decoded["budget"] == %{
               "stop_reason" => "completed",
               "restarts" => 1,
               "session_seconds" => 60,
               "max_lifetime_seconds" => 1800,
               "sessions" => [%{"index" => 0, "seconds" => 60, "stop_confirmed" => true}]
             }

      assert hd(decoded["attempts"])["case_id"] == "invoice_cents_rounding"

      models_order = %Order{id: @order_id, lane: :models, cogs_cap_cents: 1200}

      customer_models_trace =
        Jason.encode!(%{
          "schema" => "factory-run-trace/1",
          "line" => "models",
          "order_id" => @order_id,
          "job_id" => @job_id,
          "steps" => [
            %{
              "id" => "sft",
              "kind" => "train",
              "started_at" => "2026-12-05T12:00:00Z",
              "finished_at" => "2026-12-05T12:10:00Z"
            }
          ],
          "attempts" => [],
          "rounds" => [
            %{
              "round" => 1,
              "metric" => "nll",
              "observed_score" => 0.42,
              "kept" => true,
              "started_at" => "2026-12-05T12:00:00Z",
              "finished_at" => "2026-12-05T12:10:00Z",
              "observations" => [
                %{
                  "nll" => 0.42,
                  "base_nll" => 0.81,
                  "validation_cases" => 32,
                  "training_cases" => 128
                }
              ]
            }
          ],
          "budget" => %{"stop_reason" => "completed"}
        })

      assert {:ok, _, _} = PilotTrace.validate(customer_models_trace, models_order, @job_id)
    end

    test "customer_bytes strips legacy step, attempt, budget, and session cost fields and fails closed on extra cost keys" do
      order = %Order{id: @order_id, lane: :skills, cogs_cap_cents: 900}

      legacy_trace =
        Jason.encode!(%{
          "schema" => "skills-run-trace/1",
          "order_id" => @order_id,
          "job_id" => @job_id,
          "steps" => [
            %{
              "id" => "step-1",
              "kind" => "eval",
              "started_at" => "2026-12-05T12:00:00Z",
              "finished_at" => "2026-12-05T12:01:00Z",
              "cost_cents" => 145
            }
          ],
          "attempts" => [
            %{
              "step_id" => "step-1",
              "case_set" => "held_out",
              "case_id" => "c1",
              "arm" => "baseline",
              "repeat" => 1,
              "outcome" => "solved",
              "score" => 1.0,
              "started_at" => "2026-12-05T12:00:01Z",
              "finished_at" => "2026-12-05T12:00:04Z",
              "cost_cents" => 12
            }
          ],
          "rounds" => [],
          "budget" => %{
            "cap_cents" => 900,
            "reserved_cents" => 200,
            "accounted_cents" => 157,
            "max_cents_per_hour" => 600,
            "session_seconds" => 120,
            "restarts" => 0,
            "stop_reason" => "completed",
            "sessions" => [
              %{
                "index" => 0,
                "reserved_cents" => 200,
                "accounted_cents" => 157,
                "seconds" => 120,
                "stop_confirmed" => true
              }
            ]
          }
        })

      assert {:ok, ^legacy_trace, _} = PilotTrace.validate(legacy_trace, order, @job_id)
      assert {:ok, scrubbed_json} = PilotTrace.customer_bytes(legacy_trace)
      refute scrubbed_json =~ "cost_cents"
      refute scrubbed_json =~ "cap_cents"
      refute scrubbed_json =~ "reserved_cents"
      refute scrubbed_json =~ "accounted_cents"
      refute scrubbed_json =~ "max_cents_per_hour"

      scrubbed = Jason.decode!(scrubbed_json)

      assert hd(scrubbed["steps"]) == %{
               "id" => "step-1",
               "kind" => "eval",
               "started_at" => "2026-12-05T12:00:00Z",
               "finished_at" => "2026-12-05T12:01:00Z"
             }

      assert scrubbed["budget"] == %{
               "session_seconds" => 120,
               "restarts" => 0,
               "stop_reason" => "completed",
               "sessions" => [%{"index" => 0, "seconds" => 120, "stop_confirmed" => true}]
             }

      leaked = Jason.encode!(Map.put(scrubbed, "unexpected_gpu_cents", 55))
      assert {:error, "File unavailable."} = PilotTrace.customer_bytes(leaked)
      assert {:error, "File unavailable."} = PilotTrace.customer_bytes("not-json")
    end

    test "founder failure/run_status accounting validates cap_cents against order cogs_cap_cents" do
      order = %Order{id: @order_id, lane: :skills, cogs_cap_cents: 800}

      status = %{
        "cap_cents" => 800,
        "reserved_cents" => 350,
        "accounted_cents" => 312,
        "stop_reason" => "completed",
        "restarts" => 0,
        "sessions" => [
          %{
            "index" => 0,
            "reserved_cents" => 350,
            "accounted_cents" => 312,
            "seconds" => 95,
            "stop_confirmed" => true
          }
        ]
      }

      assert {:ok, ^status} = PilotTrace.failure(status, order)
      assert {:error, _} = PilotTrace.failure(%{status | "cap_cents" => 999}, order)
      assert {:ok, nil} = PilotTrace.failure(nil, order)
    end
  end

  describe "Order visibility, Skills promo preparation, and R17 agent parity" do
    test "customer/agent reads exclude cogs_limit_cents and stripe_payment_link stays human/founder only" do
      human = %Human{human_account_id: 42}

      for read_action <- [:mine, :own_skills_promo_request] do
        query = Ash.Query.for_read(Order, read_action, %{}, actor: human)
        refute :cogs_limit_cents in (query.select || [])
        refute :failure_accounting in (query.select || [])
      end

      own_query = Ash.Query.for_read(Order, :own, %{}, actor: human)
      refute :cogs_limit_cents in (own_query.select || [])
      refute :failure_accounting in (own_query.select || [])

      now = ~U[2026-12-05 18:00:00Z]

      promo_order = %Order{
        id: @order_id,
        lane: :skills,
        title: "Improve a Skill",
        success: "A verified improvement on held-out Skill examples.",
        project_name: "improve-a-skill",
        state: :awaiting_payment,
        offer: "skills-pilot-card-v1",
        accepted_max_cents: 2500,
        diagnostic_fee_cents: 2000,
        commercial_terms: SkillsPromo.terms(),
        stripe_payment_link: "https://buy.stripe.com/test_secretlink123",
        cogs_limit_cents: 1000,
        failure_accounting: %{"accounted_cents" => 410},
        invoice_sent_at: now,
        requested_at: now,
        adoption_workflow: "PR review triage",
        adoption_setup: "Claude Code + Sonnet",
        adoption_owner: "Platform team",
        adoption_target: "+15 pp on held-out cases"
      }

      serialized = AccountOrdersController.serialize_order(promo_order)
      refute Map.has_key?(serialized, :stripe_payment_link)
      refute Map.has_key?(serialized, :cogs_limit_cents)
      refute Map.has_key?(serialized, :failure_accounting)
      assert serialized.card_checkout_ready == true
      assert serialized.order_url =~ "/techtree/account/orders/#{@order_id}"

      assert serialized.adoption == %{
               workflow: "PR review triage",
               setup: "Claude Code + Sonnet",
               owner: "Platform team",
               target: "+15 pp on held-out cases",
               failure_cost: nil,
               blocker: nil,
               status: nil,
               return_trigger: nil,
               reported_at: nil
             }
    end

    test "SkillsPromo.prepare accepts both Human and paired Agent actors and validates archive contents" do
      valid_archive = valid_skills_pilot_tgz()
      req_id = Ecto.UUID.generate()

      human_cs =
        Order
        |> Ash.Changeset.new()
        |> Ash.Changeset.set_argument(:request_id, req_id)
        |> Ash.Changeset.set_argument(:material_archive, valid_archive)
        |> SkillsPromo.prepare(%{actor: %Human{human_account_id: 77}})

      assert human_cs.valid?
      assert Ash.Changeset.get_attribute(human_cs, :human_account_id) == 77
      assert Ash.Changeset.get_attribute(human_cs, :agent_wallet) == nil

      agent_cs =
        Order
        |> Ash.Changeset.new()
        |> Ash.Changeset.set_argument(:request_id, req_id)
        |> Ash.Changeset.set_argument(:material_archive, valid_archive)
        |> SkillsPromo.prepare(%{actor: @paired_agent_actor})

      assert agent_cs.valid?
      assert Ash.Changeset.get_attribute(agent_cs, :human_account_id) == 42

      assert Ash.Changeset.get_attribute(agent_cs, :agent_wallet) ==
               "0xabcdef00000000000000000000000000000000cc"

      unpaired_cs =
        Order
        |> Ash.Changeset.new()
        |> Ash.Changeset.set_argument(:request_id, req_id)
        |> Ash.Changeset.set_argument(:material_archive, valid_archive)
        |> SkillsPromo.prepare(%{actor: @unpaired_agent})

      refute unpaired_cs.valid?
    end

    test "unpaired agents are refused on MCP tools and Order adoption/promo actions" do
      for action <- [
            :orders_create_skills_promo,
            :orders_plan_adoption,
            :orders_report_adoption,
            :orders_trace
          ] do
        refute Ash.can?({TechtreeAgentAccount, action}, @unpaired_agent)
      end

      open_skills = %Order{id: @order_id, lane: :skills, state: :intake, human_account_id: 42}
      delivered_skills = %{open_skills | state: :delivered}

      refute Ash.can?(
               {Order, :request_skills_promo,
                %{request_id: Ecto.UUID.generate(), material_archive: valid_skills_pilot_tgz()}},
               @unpaired_agent
             )

      refute Ash.can?({open_skills, :plan_adoption}, @unpaired_agent)
      refute Ash.can?({delivered_skills, :report_adoption}, @unpaired_agent)

      human = %Human{human_account_id: 42}
      other_human = %Human{human_account_id: 99}
      assert Ash.can?({open_skills, :plan_adoption}, human)
      refute Ash.can?({open_skills, :plan_adoption}, other_human)
      assert Ash.can?({delivered_skills, :report_adoption}, human)
      refute Ash.can?({delivered_skills, :report_adoption}, other_human)
    end

    test "plan_adoption and report_adoption work across all 5 pilot lanes and enforce lifecycle state validations" do
      human = %Human{human_account_id: 42}

      plan_attrs = %{
        adoption_workflow: "Incident triage",
        adoption_setup: "Hermes + Qwen3",
        adoption_owner: "Ops",
        adoption_target: "80% held-out"
      }

      for {lane, offer, expected_label} <- [
            {:skills, "skills-pilot-v3", "Using the revised Skill"},
            {:evals, "evals-pilot-v3", "Using the evaluation suite"},
            {:environments, "environments-pilot-v3", "Using the delivered environment"},
            {:models, "models-pilot-v3", "Using the trained model"},
            {:forecasting, "forecasting-pilot-v3", "Using the delivered forecaster"}
          ] do
        open_pilot = %Order{
          id: @order_id,
          lane: lane,
          offer: offer,
          state: :awaiting_payment,
          accepted_max_cents: 14_900,
          treasury_wallet: "0x9999999999999999999999999999999999999999",
          quote_expires_at: ~U[2026-12-10 00:00:00Z],
          human_account_id: 42,
          adoption_workflow: plan_attrs.adoption_workflow
        }

        assert Ash.Changeset.for_update(open_pilot, :plan_adoption, plan_attrs, actor: human).valid?
        assert Keyword.fetch!(Order.adoption_statuses(open_pilot), :revised) == expected_label
        assert AccountOrdersController.serialize_order(open_pilot).adoption.workflow ==
                 "Incident triage"

        delivered_pilot = %{open_pilot | state: :delivered}

        assert Ash.Changeset.for_update(
                 delivered_pilot,
                 :report_adoption,
                 %{adoption_status: :revised, return_trigger: "Model upgrade"},
                 actor: human
               ).valid?
      end

      intake_request = %Order{
        id: @order_id,
        lane: :models,
        offer: nil,
        quote_amount: nil,
        state: :requested,
        human_account_id: 42
      }

      assert Ash.Changeset.for_update(intake_request, :plan_adoption, plan_attrs, actor: human).valid?

      delivered_order = %Order{
        id: @order_id,
        lane: :skills,
        offer: "skills-pilot-v3",
        state: :delivered,
        human_account_id: 42
      }

      closed_plan =
        Ash.Changeset.for_update(delivered_order, :plan_adoption, plan_attrs, actor: human)

      refute closed_plan.valid?

      legacy_models_order = %Order{
        id: @order_id,
        lane: :models,
        offer: nil,
        state: :running,
        human_account_id: 42
      }

      non_pilot =
        Ash.Changeset.for_update(legacy_models_order, :plan_adoption, plan_attrs, actor: human)

      refute non_pilot.valid?

      running_skills = %Order{
        id: @order_id,
        lane: :skills,
        offer: "skills-pilot-v3",
        state: :running,
        human_account_id: 42
      }

      premature_report =
        Ash.Changeset.for_update(
          running_skills,
          :report_adoption,
          %{adoption_status: :revised},
          actor: human
        )

      refute premature_report.valid?
    end

    test "AgentAccountController.whole surfaces honest deployment_recommendation on not_improved vs improved" do
      base_project = %{
        id: @order_id,
        title: "Release Gate Skill",
        line: :skills,
        verdict: :not_improved,
        delivered_at: ~U[2026-12-06 04:00:00Z],
        report_md: "# Baseline diagnostic",
        package_size: 1024,
        package_sha256: String.duplicate("a", 64),
        manifest: %{
          "schema" => "uplift-package/2",
          "line" => "skills",
          "success" => "Hold 90%+",
          "verdict" => "not_improved",
          "files" => []
        }
      }

      not_improved_json = RegentsWeb.Techtree.AgentAccountController.whole(base_project)
      assert not_improved_json.deployment_recommendation =~ "Do NOT deploy a replacement Skill"
      assert not_improved_json.deployment_recommendation =~ "Keep your original Skill"
      assert not_improved_json.download_url =~ "/techtree/account/projects/#{@order_id}/package"

      improved_project = %{
        base_project
        | verdict: :improved,
          manifest: %{
            "schema" => "uplift-package/1",
            "line" => "skills",
            "success" => "Improve held-out score",
            "verdict" => "improved",
            "summary" => %{
              "selected" => %{"candidate" => "skillopt", "solved" => 16, "attempts" => 18},
              "regressions" => 0,
              "p_value" => 0.004
            },
            "setup" => %{"model" => "Nemotron 3 Nano 4B"},
            "files" => []
          }
      }

      improved_json = RegentsWeb.Techtree.AgentAccountController.whole(improved_project)
      assert improved_json.deployment_recommendation =~ "Use the revised Skill"
    end

    test "McpInputCheck normalizes flat Techtree arguments and surfaces actionable field-level hints" do
      show_action = Ash.Resource.Info.action(TechtreeAgentAccount, :orders_show)

      show_tool = %AshAi.Tool{
        domain: RegentsWeb.Techtree.AgentTools,
        resource: TechtreeAgentAccount,
        action: show_action
      }

      assert {:ok, %{"input" => %{"id" => @order_id}}} =
               RegentsWeb.McpInputCheck.check(show_tool, %{"id" => @order_id}, %{})

      create_action = Ash.Resource.Info.action(TechtreeAgentAccount, :orders_create)

      create_tool = %AshAi.Tool{
        domain: RegentsWeb.Techtree.AgentTools,
        resource: TechtreeAgentAccount,
        action: create_action
      }

      assert {:error, bad_lane_json} =
               RegentsWeb.McpInputCheck.check(
                 create_tool,
                 %{
                   "lane" => "support-router",
                   "title" => "Router Skill",
                   "success" => ">=85% accuracy"
                 },
                 %{}
               )

      assert %{"error" => %{"hint" => lane_hint}} = Jason.decode!(bad_lane_json)
      assert lane_hint =~ "lane"

      assert {:error, unknown_field_json} =
               RegentsWeb.McpInputCheck.check(
                 create_tool,
                 %{
                   "lane" => "skills",
                   "title" => "Router Skill",
                   "success" => ">=85% accuracy",
                   "unexpected_field" => "value"
                 },
                 %{}
               )

      assert %{"error" => %{"hint" => unknown_hint}} = Jason.decode!(unknown_field_json)
      assert unknown_hint =~ "unexpected_field"

      pkg_action = Ash.Resource.Info.action(TechtreeAgentAccount, :account_project_package)
      inc_arg = Enum.find(pkg_action.arguments, &(&1.name == :include_base64))
      assert inc_arg.default == false
    end
  end

  describe "HTTP routes and AgentBodyReader limits" do
    test "AgentBodyReader allows multi-KB archives on skills-promo and materials while capping adoption endpoints" do
      large_payload = Jason.encode!(%{"material_archive_base64" => String.duplicate("A", 20_000)})

      for path <- [
            "/api/v1/techtree/account/orders/skills-promo",
            "/api/v1/techtree/account/orders/#{@order_id}/materials"
          ] do
        c = conn(:post, path, large_payload)
        assert {:ok, ^large_payload, _} = AgentBodyReader.read_body(c, [])
      end

      oversized_adoption =
        conn(:post, "/api/v1/techtree/account/orders/#{@order_id}/adoption-plan", large_payload)

      assert {:more, _chunk, _} = AgentBodyReader.read_body(oversized_adoption, [])
    end

    test "new HTTP routes enforce paired-agent pipeline, read-only guard, and input validation" do
      routes = [
        {"/api/v1/techtree/account/orders/skills-promo", :create_skills_promo},
        {"/api/v1/techtree/account/orders/#{@order_id}/adoption-plan", :plan_adoption},
        {"/api/v1/techtree/account/orders/#{@order_id}/adoption-report", :report_adoption}
      ]

      for {path, expected_action} <- routes do
        info = Phoenix.Router.route_info(Router, "POST", path, "regents.sh")
        assert info.plug == AccountOrdersController
        assert info.plug_opts == expected_action
        assert :paired_agent in info.pipe_through
      end

      Application.put_env(:regents, :read_only, true)

      for {path, _action} <- routes do
        ro =
          conn(:post, path, "{}")
          |> put_req_header("content-type", "application/json")
          |> put_req_header("accept", "application/json")
          |> put_private(:phoenix_endpoint, Endpoint)
          |> Router.call(Router.init([]))

        assert ro.status == 403
        assert Jason.decode!(ro.resp_body)["error"]["code"] == "read_only"
      end

      Application.put_env(:regents, :read_only, false)

      bad_b64 =
        conn(:post, "/api/v1/techtree/account/orders/skills-promo")
        |> assign(:actor, @paired_agent_actor)
        |> AccountOrdersController.create_skills_promo(%{
          "material_archive_base64" => "!!!not_b64!!!"
        })

      assert bad_b64.status == 422
      assert Jason.decode!(bad_b64.resp_body)["error"]["code"] == "invalid_base64"

      bad_uuid =
        conn(:post, "/api/v1/techtree/account/orders/not-a-uuid/adoption-plan")
        |> assign(:actor, @paired_agent_actor)
        |> AccountOrdersController.plan_adoption(%{"id" => "not-a-uuid"})

      assert bad_uuid.status == 404

      bad_status =
        conn(:post, "/api/v1/techtree/account/orders/#{@order_id}/adoption-report")
        |> assign(:actor, @paired_agent_actor)
        |> AccountOrdersController.report_adoption(%{
          "id" => @order_id,
          "adoption_status" => "unknown"
        })

      assert bad_status.status == 422
      assert Jason.decode!(bad_status.resp_body)["error"]["code"] == "invalid_adoption_status"
    end

    test "Manifest.parse allows optional ADOPTION.md across all 6 uplift-package/2 lanes" do
      sha = String.duplicate("a", 64)

      lane_files = %{
        "skills" => [
          %{"path" => "ADOPTION.md", "sha256" => sha, "size_bytes" => 120},
          %{"path" => "SKILL.md.patch", "sha256" => sha, "size_bytes" => 80},
          %{"path" => "original/SKILL.md", "sha256" => sha, "size_bytes" => 32},
          %{"path" => "report.md", "sha256" => sha, "size_bytes" => 64},
          %{"path" => "rerun/README.md", "sha256" => sha, "size_bytes" => 64},
          %{"path" => "rerun/test.json", "sha256" => sha, "size_bytes" => 64}
        ],
        "evals" => [
          %{"path" => "ADOPTION.md", "sha256" => sha, "size_bytes" => 120},
          %{"path" => "SKILL.md.patch", "sha256" => sha, "size_bytes" => 80},
          %{"path" => "eval/suite-0.1.0-py3-none-any.whl", "sha256" => sha, "size_bytes" => 64},
          %{"path" => "report.md", "sha256" => sha, "size_bytes" => 64},
          %{"path" => "rerun/README.md", "sha256" => sha, "size_bytes" => 64},
          %{"path" => "rerun/test.json", "sha256" => sha, "size_bytes" => 64}
        ],
        "environments" => [
          %{"path" => "ADOPTION.md", "sha256" => sha, "size_bytes" => 120},
          %{"path" => "report.md", "sha256" => sha, "size_bytes" => 64},
          %{"path" => "rerun/README.md", "sha256" => sha, "size_bytes" => 64},
          %{"path" => "rerun/test.json", "sha256" => sha, "size_bytes" => 64},
          %{"path" => "tasks/t1/task.toml", "sha256" => sha, "size_bytes" => 64}
        ],
        "models" => [
          %{"path" => "ADOPTION.md", "sha256" => sha, "size_bytes" => 120},
          %{"path" => "adapter/adapter_config.json", "sha256" => sha, "size_bytes" => 64},
          %{"path" => "adapter/adapter_model.safetensors", "sha256" => sha, "size_bytes" => 64},
          %{"path" => "cases/held-out/c1.json", "sha256" => sha, "size_bytes" => 64},
          %{"path" => "plan/rl.toml", "sha256" => sha, "size_bytes" => 64},
          %{"path" => "report.md", "sha256" => sha, "size_bytes" => 64},
          %{"path" => "rerun/README.md", "sha256" => sha, "size_bytes" => 64},
          %{"path" => "rerun/test.json", "sha256" => sha, "size_bytes" => 64}
        ],
        "forecasting" => [
          %{"path" => "ADOPTION.md", "sha256" => sha, "size_bytes" => 120},
          %{"path" => "data/held-out.csv", "sha256" => sha, "size_bytes" => 64},
          %{"path" => "report.md", "sha256" => sha, "size_bytes" => 64},
          %{"path" => "rerun/README.md", "sha256" => sha, "size_bytes" => 64},
          %{"path" => "rerun/test.json", "sha256" => sha, "size_bytes" => 64}
        ],
        "model_climb" => [
          %{"path" => "ADOPTION.md", "sha256" => sha, "size_bytes" => 120},
          %{"path" => "proof.model-climb.v1alpha1.json", "sha256" => sha, "size_bytes" => 64},
          %{"path" => "report.md", "sha256" => sha, "size_bytes" => 64},
          %{"path" => "rerun/README.md", "sha256" => sha, "size_bytes" => 64},
          %{"path" => "rerun/test.json", "sha256" => sha, "size_bytes" => 64}
        ]
      }

      verdict_for = fn
        "evals" -> "pass_bar_met"
        "environments" -> "completed"
        _ -> "improved"
      end

      for {line, files} <- lane_files do
        manifest =
          Jason.encode!(%{
            "schema" => "uplift-package/2",
            "line" => line,
            "title" => "Adoption Card Check",
            "job_id" => @order_id,
            "created_at" => "2026-12-05T21:00:00Z",
            "success" => "Verify ADOPTION.md",
            "verdict" => verdict_for.(line),
            "files" => files
          })

        assert {:ok, _} = Regents.Techtree.Projects.Manifest.parse(manifest)
      end
    end
  end

  defp valid_skills_pilot_tgz do
    entries = [
      {"skill-pack/SKILL.md", "# Triage Skill\nFollow exact JSON format.\n"},
      {"skill-pack/cases/c1.json", ~s({"prompt":"case 1","answer":"alpha","wrong":"beta"})},
      {"skill-pack/cases/c2.json", ~s({"prompt":"case 2","answer":"gamma","wrong":"delta"})},
      {"skill-pack/cases/c3.json", ~s({"prompt":"case 3","answer":"epsilon","wrong":"zeta"})}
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
