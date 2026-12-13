defmodule RegentsWeb.Techtree.SixLaneOutreachAndGatesTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias Regents.Account.Accounts
  alias Regents.Account.Actors.{Admin, Agent, Human}
  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Techtree.{Canonical, Enquiries, Factory, Projects}
  alias Regents.Techtree.Catalog.Digest
  alias Regents.Techtree.Enquiries.Enquiry
  alias Regents.Techtree.Factory.{Offer, Order, Outreach}
  alias Regents.Techtree.Projects.{ManagedReceipt, Package}
  alias RegentsWeb.AdminPilotsLive
  alias RegentsWeb.Techtree.{
    AccountOrdersController,
    AdoptionCard,
    AgentAccountController,
    Services
  }
  alias RegentsWeb.Techtree.AgentTools.Account, as: TechtreeAgentAccount

  @founder_did "did:privy:founder-gates-1206"
  @other_admin_did "did:privy:other-admin-1206"
  @treasury_wallet "0x9999999999999999999999999999999999999999"
  @customer_wallet "0x1111111111111111111111111111111111111111"
  @customer_wallet_2 "0x2222222222222222222222222222222222222222"
  @proof_version "techtree.model-climb.proof.v1alpha1"

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)

    unless Process.whereis(Regents.PubSub),
      do: start_supervised!({Phoenix.PubSub, name: Regents.PubSub})

    unless Process.whereis(Regents.RateLimiter),
      do: start_supervised!(Regents.RateLimiter)

    unless Process.whereis(RegentsWeb.Endpoint),
      do: start_supervised!({RegentsWeb.Endpoint, server: false})

    {db_ready?, started_repo?} = maybe_start_test_repo()

    on_exit(fn ->
      if started_repo? do
        try do
          if pid = Process.whereis(Regents.Repo), do: GenServer.stop(pid)
        catch
          :exit, _ -> :ok
        end
      end
    end)

    {:ok, db_ready?: db_ready?}
  end

  setup do
    prev_admins = Application.get_env(:regents, :admins)
    prev_founder = Application.get_env(:regents, :techtree_pilot_founder_privy_id)
    prev_treasury = Application.get_env(:regents, :techtree_pilot_treasury)
    prev_ro = Application.get_env(:regents, :read_only)

    Application.put_env(:regents, :admins, [@founder_did, @other_admin_did])
    Application.put_env(:regents, :techtree_pilot_founder_privy_id, @founder_did)
    Application.put_env(:regents, :techtree_pilot_treasury, @treasury_wallet)
    Application.put_env(:regents, :read_only, false)

    on_exit(fn ->
      restore_env(:admins, prev_admins)
      restore_env(:techtree_pilot_founder_privy_id, prev_founder)
      restore_env(:techtree_pilot_treasury, prev_treasury)
      restore_env(:read_only, prev_ro)
    end)

    :ok
  end

  describe "Gate A3b: 6th-lane Model-Climb Offer, Order, Manifest, ManagedReceipt & AdoptionCard" do
    test "Offer, Order, Enquiry, and AccountOrdersController support all 6 lanes including model_climb" do
      assert Offer.lanes() == [
               :skills,
               :evals,
               :environments,
               :models,
               :forecasting,
               :model_climb
             ]

      assert Order.lanes() == Offer.lanes()
      assert :model_climb in Enquiry.services()
      assert Services.fetch!(:model_climb).name == "Model Climb"
      assert Services.factory_price(:model_climb) == "$2,490"

      climb_offer = Offer.details(:model_climb, nil)
      assert climb_offer.offer == "model-climb-pilot-v1"
      assert climb_offer.price_cents == 249_000
      assert climb_offer.cogs_max_cents == 25_000
      assert Offer.accepted?(:model_climb, :improved)
      refute Offer.accepted?(:model_climb, :inconclusive)
      refute Offer.accepted?(:model_climb, :not_improved)

      assert Order.bridge_kind(:model_climb) == "model_climb"

      assert Keyword.fetch!(Order.adoption_statuses(:model_climb), :revised) ==
               "Using the climbed model artifact"

      assert {:ok, req_input} =
               AccountOrdersController.build_request_input(%{
                 "lane" => "model_climb",
                 "title" => "Climb Qwen3-8B Specialist",
                 "success" => "Beat pinned parent by >= 5 pp under signed proof",
                 "adoption_workflow" => "Production triage router",
                 "adoption_setup" => "vLLM + Qwen3-8B",
                 "adoption_owner" => "ML Platform",
                 "adoption_target" => "+5 pp release_gate=pass",
                 "adoption_failure_cost" => "18 min manual review per bad route",
                 "adoption_blocker" => "Security sign-off on OpenShell policy"
               })

      assert req_input.lane == :model_climb
      assert req_input.adoption_failure_cost == "18 min manual review per bad route"
      assert req_input.adoption_blocker == "Security sign-off on OpenShell policy"
    end

    test "Package.read & ManagedReceipt verify signed model_climb proof and reject tampered or cost-bearing proofs" do
      job_id = Ecto.UUID.generate()
      order_id = Ecto.UUID.generate()
      {proof_doc, _priv, report_obj} = build_signed_model_climb_proof("uplift", "pass")
      proof_bytes = Canonical.encode!(proof_doc)

      receipt = %{
        "kind" => "model_climb",
        "report_digest" => report_obj["digest"],
        "signer_key_id" => proof_doc["manifest"]["payload"]["signer"]["key_id"],
        "proof_sha256" => Package.sha256(proof_bytes)
      }

      files = %{
        "ADOPTION.md" => "# Model Climb Adoption\nUse the climbed artifact.\n",
        "artifact/weights_ref.json" => ~s({"revision":"0123456789abcdef0123456789abcdef01234567"}),
        "proof.model-climb.v1alpha1.json" => proof_bytes,
        "report.md" => "# Climbed Specialist Report\nVerified uplift.\n",
        "rerun/README.md" => "regents techtree proof verify proof.model-climb.v1alpha1.json\n",
        "rerun/order.json" => Jason.encode!(%{"order_id" => order_id, "job_id" => job_id}),
        "rerun/test.json" => Jason.encode!(receipt)
      }

      tgz = build_v2_package("model_climb", "improved", job_id, files)

      assert {:ok, verified} =
               Package.read(tgz,
                 expected_line: :model_climb,
                 expected_order_id: order_id,
                 managed_lane?: true
               )

      assert verified.line == :model_climb
      assert verified.adoption_md =~ "Model Climb Adoption"

      # Tampered signature / digest in proof must be rejected
      [first_obj | rest_objs] = proof_doc["objects"]
      tampered_obj = put_in(first_obj, ["spec", "results", "outcome"], "regression")
      tampered_doc = %{proof_doc | "objects" => [tampered_obj | rest_objs]}

      tampered_tgz =
        build_v2_package(
          "model_climb",
          "improved",
          job_id,
          Map.put(files, "proof.model-climb.v1alpha1.json", Jason.encode!(tampered_doc))
        )

      assert {:error, _} =
               Package.read(tampered_tgz,
                 expected_line: :model_climb,
                 expected_order_id: order_id,
                 managed_lane?: true
               )

      # Verdict mismatch (proof is regression/fail but manifest claims improved) must be rejected
      {neg_doc, _priv, neg_report} = build_signed_model_climb_proof("regression", "fail")
      neg_bytes = Canonical.encode!(neg_doc)

      neg_receipt = %{
        "kind" => "model_climb",
        "report_digest" => neg_report["digest"]
      }

      neg_files =
        files
        |> Map.put("proof.model-climb.v1alpha1.json", neg_bytes)
        |> Map.put("rerun/test.json", Jason.encode!(neg_receipt))

      mismatch_tgz = build_v2_package("model_climb", "improved", job_id, neg_files)
      assert {:error, _} = Package.read(mismatch_tgz, expected_line: :model_climb)

      valid_neg_tgz = build_v2_package("model_climb", "not_improved", job_id, neg_files)
      assert {:ok, _} = Package.read(valid_neg_tgz, expected_line: :model_climb)

      # Internal cost/CU keys in receipt OR inside proof operational map must be rejected
      leaked_receipt = Map.put(receipt, "cu_spent", 12.4)
      assert {:error, _} = ManagedReceipt.check(:model_climb, "improved", leaked_receipt, files)

      [rep | others] = proof_doc["objects"]
      cost_in_proof = %{proof_doc | "objects" => [put_in(rep, ["operational", "cost_cents"], 450) | others]}
      cost_proof_bytes = Canonical.encode!(cost_in_proof)

      cost_files =
        files
        |> Map.put("proof.model-climb.v1alpha1.json", cost_proof_bytes)
        |> Map.put("rerun/test.json", Jason.encode!(%{"kind" => "model_climb"}))

      assert {:error, _} =
               ManagedReceipt.check(:model_climb, "improved", %{"kind" => "model_climb"}, cost_files)
    end

    test "Manifest, ManagedReceipt & Package accept SKILL.md.patch, rerun/check.sh, rerun/requalify.py, and models openshell policy" do
      job_id = Ecto.UUID.generate()

      skills_files = %{
        "ADOPTION.md" => "# Adopt Skill\nApply SKILL.md.patch.\n",
        "SKILL.md.patch" => "--- a/SKILL.md\n+++ b/SKILL.md\n@@ -1 +1,2 @@\n # Skill\n+Always verify JSON.\n",
        "original/SKILL.md" => "# Skill\n",
        "report.md" => "# Continuous Skill Report\n",
        "rerun/README.md" => "bash rerun/check.sh\n",
        "rerun/check.sh" => "#!/usr/bin/env bash\npython3 rerun/requalify.py\n",
        "rerun/requalify.py" => "print('requalified')\n",
        "rerun/test.json" => ~s({"scoring":{"rule":"brier","p_value":0.01}}),
        "selected/SKILL.md" => "# Skill\nAlways verify JSON.\n"
      }

      skills_tgz = build_v2_package("skills", "improved", job_id, skills_files)
      assert {:ok, verified_skill} = Package.read(skills_tgz, expected_line: :skills)
      assert verified_skill.adoption_md =~ "Adopt Skill"
      assert verified_skill.skill_patch =~ "+++ b/SKILL.md"

      # Models uplift-package/2 with serve/openshell_policy.yaml, serve/nemoclaw_run.sh, and "openshell" receipt
      policy_yaml = "version: 1\nnetwork: none\nfilesystem:\n  read_only: true\n"
      launcher_sh = "#!/usr/bin/env bash\nopenshell run --policy serve/openshell_policy.yaml -- ./serve/vllm.sh\n"

      models_receipt = %{
        "kind" => "model",
        "inference_prompt_mode" => "no_skill",
        "source_weights" => %{"revision" => String.duplicate("b", 40)},
        "cases" => ["c1", "c2"],
        "repeats" => 3,
        "held_out_result" => %{
          "solved" => %{"c1" => %{"before" => 1, "after" => 3}, "c2" => %{"before" => 0, "after" => 3}},
          "p_value" => 0.002,
          "level" => 0.05,
          "training_bar" => 0.2
        },
        "openshell" => %{
          "policy_path" => "serve/openshell_policy.yaml",
          "launcher_path" => "serve/nemoclaw_run.sh",
          "policy_sha256" => "sha256:" <> Package.sha256(policy_yaml),
          "launcher_sha256" => Package.sha256(launcher_sh)
        }
      }

      models_files = %{
        "ADOPTION.md" => "# Adopt Specialist Model\n",
        "adapter/adapter_config.json" => ~s({"r":16}),
        "adapter/adapter_model.safetensors" => "safetensors-bytes",
        "cases/held-out/c1.json" => ~s({"prompt":"p1","answer":"a1"}),
        "cases/held-out/c2.json" => ~s({"prompt":"p2","answer":"a2"}),
        "plan/rl.toml" => "[rl]\nsteps=50\n",
        "report.md" => "# Models Report\n",
        "rerun/README.md" => "python3 rerun/customer_test.py\n",
        "rerun/customer_test.py" => "print('ok')\n",
        "rerun/test.json" => Jason.encode!(models_receipt),
        "serve/check_prompt_mode.py" => "print('aligned')\n",
        "serve/merge_lora.py" => "print('merged')\n",
        "serve/nemoclaw_run.sh" => launcher_sh,
        "serve/openshell_policy.yaml" => policy_yaml,
        "serve/vllm.sh" => "#!/usr/bin/env bash\n"
      }

      models_tgz = build_v2_package("models", "improved", job_id, models_files)

      assert {:ok, verified_models} =
               Package.read(models_tgz, expected_line: :models, managed_lane?: true)

      assert verified_models.adoption_md =~ "Adopt Specialist Model"

      # Missing serve/openshell_policy.yaml when "openshell" receipt is present must fail ManagedReceipt
      assert {:error, _} =
               ManagedReceipt.check(
                 :models,
                 "improved",
                 models_receipt,
                 Map.delete(models_files, "serve/openshell_policy.yaml")
               )
    end

    test "AdoptionCard.rows/1 renders accurate adoption cards across all 6 lanes for positive and diagnostic outcomes" do
      cases = [
        {:skills, :improved,
         %{
           "schema" => "uplift-package/2",
           "files" => [%{"path" => "SKILL.md.patch"}, %{"path" => "selected/SKILL.md"}],
           "setup" => %{"model" => "Nemotron 3 Nano 4B"}
         }, "Use the revised Skill", "SKILL.md.patch"},
        {:skills, :not_improved, %{"schema" => "uplift-package/2", "files" => []},
         "Keep your original Skill", "Nothing to install"},
        {:evals, :pass_bar_met,
         %{"rerun_test" => %{"scorer" => "exact", "cases" => ["c1", "c2"]}},
         "Use the delivered evaluation suite", "Install the wheel in eval/"},
        {:environments, :completed,
         %{"rerun_test" => %{"tasks" => ["t1", "t2"], "sound_bar" => 1.0}},
         "Use the delivered environment", "tasks/"},
        {:environments, :insufficient_tasks, %{"rerun_test" => %{}},
         "Do not train on this environment yet", "Nothing to deploy"},
        {:models, :improved,
         %{
           "files" => [%{"path" => "serve/nemoclaw_run.sh"}],
           "rerun_test" => %{
             "inference_prompt_mode" => "no_skill",
             "source_weights" => %{"revision" => String.duplicate("c", 40)},
             "held_out_result" => %{"p_value" => 0.001}
           }
         }, "Use the trained specialist adapter", "nemoclaw_run.sh"},
        {:forecasting, :improved,
         %{"rerun_test" => %{"scoring" => %{"p_value" => 0.004}}},
         "Use the delivered forecaster", "Deploy the forecaster"},
        {:model_climb, :improved, %{"rerun_test" => %{"kind" => "model_climb"}},
         "Use the climbed model artifact", "proof.model-climb.v1alpha1.json"},
        {:model_climb, :not_improved, %{"rerun_test" => %{"kind" => "model_climb"}},
         "Keep the pinned parent model artifact", "Nothing to promote"}
      ]

      for {lane, verdict, manifest, expected_version, expected_install} <- cases do
        rows = AdoptionCard.rows(%{line: lane, verdict: verdict, manifest: manifest})
        assert is_list(rows) and length(rows) >= 6, "Expected rows for #{lane} #{verdict}"
        by_term = Map.new(rows, &{&1.term, &1.text})
        assert by_term["Version"] =~ expected_version
        assert by_term["Install"] =~ expected_install
        assert is_binary(by_term["Rollback"])
        assert is_binary(by_term["Check"])
      end
    end
  end

  describe "Gate A4b & 573(d): Outreach policies, DoD scoreboard, and Contribution-per-Job math" do
    test "Outreach strictly denies anonymous, Human, paired/unpaired Agent, and non-founder Admin actors" do
      founder = %Admin{privy_user_id: @founder_did}
      other_admin = %Admin{privy_user_id: @other_admin_did}
      human = %Human{human_account_id: 42}

      unpaired_agent = %Agent{
        wallet_address: "0xabcdef0000000000000000000000000000000099",
        chain_id: 8453,
        verification_method: :siwa,
        audience: "regents"
      }

      paired_agent = %{
        unpaired_agent
        | pairing_id: "pair_gates_1206",
          privy_user_id: "did:privy:owner1206",
          human_account_id: 42
      }

      assert Ash.can?({Outreach, :list}, founder)
      assert Ash.can?({Outreach, :create, %{company: "Acme"}}, founder)
      assert Ash.can?({Outreach, :list}, %SystemActor{})

      for forbidden_actor <- [nil, human, unpaired_agent, paired_agent, other_admin] do
        refute Ash.can?({Outreach, :list}, forbidden_actor),
               "Actor #{inspect(forbidden_actor)} must be denied Outreach :list"

        refute Ash.can?({Outreach, :create, %{company: "Acme"}}, forbidden_actor),
               "Actor #{inspect(forbidden_actor)} must be denied Outreach :create"
      end
    end

    test "AdminPilotsLive.contribution_per_job and dod_scoreboard compute exact 5/3/1 and $150/hr handling metrics" do
      now = ~U[2026-12-06 12:00:00Z]

      # $149 net receipts - $6.50 compute - 20 min * $2.50/min ($50.00) = $92.50 (9_250 cents)
      positive_order = %Order{
        id: Ecto.UUID.generate(),
        lane: :skills,
        offer: "skills-pilot-v3",
        state: :delivered,
        paid_at: now,
        accepted_max_cents: 14_900,
        amount_due_cents: 14_900,
        refund_cents: 0,
        staged_verdict: "improved",
        failure_accounting: %{"accounted_cents" => 650},
        handling_minutes: 20,
        adoption_status: :revised,
        customer_company: "Alpha Labs",
        human_account_id: 101
      }

      c1 = AdminPilotsLive.contribution_per_job(positive_order)
      assert c1.net_receipts_cents == 14_900
      assert c1.accounted_compute_cents == 650
      assert c1.handling_cost_cents == 5_000
      assert c1.contribution_cents == 9_250

      # Negative-result diagnostic: $20 retained ($129 refunded), $4.00 compute, 10 min ($25.00) => -$9.00 (-900 cents)
      diag_order = %Order{
        id: Ecto.UUID.generate(),
        lane: :skills,
        offer: "skills-pilot-v3",
        state: :delivered,
        paid_at: now,
        accepted_max_cents: 14_900,
        amount_due_cents: 2_000,
        refund_cents: 12_900,
        staged_verdict: "not_improved",
        failure_accounting: %{"accounted_cents" => 400},
        handling_minutes: 10,
        adoption_status: :test,
        customer_company: "Alpha Labs",
        human_account_id: 101
      }

      c2 = AdminPilotsLive.contribution_per_job(diag_order)
      assert c2.net_receipts_cents == 2_000
      assert c2.contribution_cents == -900

      # Cancelled full-refund order should NOT count as a Paid Pilot in 5/3/1 DoD
      cancelled_order = %Order{
        id: Ecto.UUID.generate(),
        lane: :evals,
        offer: "evals-pilot-v3",
        state: :cancelled,
        paid_at: now,
        accepted_max_cents: 39_900,
        amount_due_cents: 0,
        refund_cents: 39_900,
        customer_company: "Beta Corp",
        human_account_id: 202
      }

      dod = AdminPilotsLive.dod_scoreboard([positive_order, diag_order, cancelled_order])
      assert dod.paid_pilots == 2
      assert dod.paid_target == 5
      assert dod.adopted_pilots == 2
      assert dod.adopted_target == 3
      assert dod.repeat_paid_teams == 1
      assert dod.repeat_target == 1
      assert dod.negative_diagnostics_paid == 1

      figs = AdminPilotsLive.figures([positive_order, diag_order, cancelled_order], [:o1, :o2, :o3, :o4])
      assert {"Qualified Outreach", 4} in figs
      assert {"Orders Requested", 3} in figs
    end
  end

  describe "Public Service Status Gates (Services)" do
    test "Repo2RLEnv, NemoClaw, and Models Handover are :tested while Model Factory stays :planned and zero :delivered" do
      libs = Map.new(Services.libraries(), &{&1.name, &1})

      repo2 = Map.fetch!(libs, "Repo2RLEnv")
      assert repo2.status == :tested
      assert repo2.line =~ "git history"
      assert repo2.line =~ ".git-stripped Harbor"

      nemoclaw = Map.fetch!(libs, "NemoClaw")
      assert nemoclaw.status == :tested
      assert nemoclaw.line =~ "OpenShell / NemoClaw"

      model_factory = Map.fetch!(libs, "Model Factory")
      assert model_factory.status == :planned

      models_service = Enum.find(Services.all(), &(&1.id == :models))
      handover = Enum.find(models_service.steps, &(&1.name == "Handover"))
      assert handover.status == :tested

      refute Enum.any?(Services.libraries(), &(&1.status == :delivered))

      for svc <- Services.all(), step <- svc.steps do
        refute step.status == :delivered
      end
    end
  end

  describe "End-to-end PostgreSQL 17 integration: 6th-lane Model-Climb, skill_patch, Outreach CRUD & AdminPilotsLive" do
    test "executes full Model-Climb pilot lifecycle, skill_patch package inspection, Outreach CRUD, and AdminPilotsLive desk",
         %{db_ready?: db_ready?} do
      if not db_ready? do
        if System.get_env("PGPORT") || System.get_env("REGENTS_REQUIRE_TEST_DB") == "1" do
          flunk("PostgreSQL test database was required via PGPORT/REGENTS_REQUIRE_TEST_DB but could not connect")
        end
      else
        in_rollback(fn ->
          founder = %Admin{privy_user_id: @founder_did}
          other_admin = %Admin{privy_user_id: @other_admin_did}

          {:ok, customer} =
            Accounts.register_verified(
              "did:privy:climb-customer-1",
              @customer_wallet,
              [@customer_wallet],
              actor: %SystemActor{}
            )

          {:ok, customer_2} =
            Accounts.register_verified(
              "did:privy:climb-customer-2",
              @customer_wallet_2,
              [@customer_wallet_2],
              actor: %SystemActor{}
            )

          human = Human.for_account(customer)

          # 1. Outreach CRUD & strict DB-level authorization refusal for non-founder
          assert {:error, %Ash.Error.Forbidden{}} =
                   Factory.create_pilot_outreach(%{company: "Unauthorized Co"}, actor: other_admin)

          assert {:error, %Ash.Error.Forbidden{}} =
                   Factory.list_pilot_outreach(actor: human)

          {:ok, outreach_1} =
            Factory.create_pilot_outreach(
              %{
                company: "ClimbAI Labs",
                contact_name: "Dana",
                contact_email: "dana@climb.ai",
                lane: :model_climb,
                agent_setup: "Claude Code + Sonnet",
                notes: "Wants Qwen3-8B climb verified against parent"
              },
              actor: founder
            )

          assert outreach_1.stage == :contacted
          assert outreach_1.lane == :model_climb

          {:ok, outreach_1} =
            Factory.update_pilot_outreach(outreach_1, %{stage: :committed}, actor: founder)

          assert outreach_1.stage == :committed
          assert {:ok, [listed_outreach]} = Factory.list_pilot_outreach(actor: founder)
          assert listed_outreach.id == outreach_1.id

          # 2. Enquiry supports :model_climb
          {:ok, climb_enquiry} =
            Enquiries.send_enquiry(
              %{
                name: "Dana",
                email: "dana@climb.ai",
                company: "ClimbAI Labs",
                service: :model_climb,
                goal: "Lift routing accuracy by 8 pp over pinned Qwen3-8B parent."
              },
              context: %{client_key: "test-climb-ip"}
            )

          assert climb_enquiry.service == :model_climb

          # 3. Customer requests a :model_climb order with Move #1 failure_cost & blocker
          {:ok, requested} =
            Factory.request_order(
              %{
                lane: :model_climb,
                title: "Climb Qwen3-8B Router",
                success: "Verified +8 pp over parent checkpoint",
                adoption_workflow: "Inbound ticket triage",
                adoption_setup: "vLLM + OpenShell",
                adoption_owner: "Dana",
                adoption_target: ">= 88% exact match",
                adoption_failure_cost: "$4,200/mo in manual escalation retries",
                adoption_blocker: "Infosec review of sandbox policy"
              },
              actor: human
            )

          assert requested.lane == :model_climb
          assert requested.adoption_failure_cost == "$4,200/mo in manual escalation retries"
          assert requested.adoption_blocker == "Infosec review of sandbox policy"

          # 4. Founder opens a managed :model_climb pilot ($2,490 USDC / $250 compute cap)
          {:ok, pilot} =
            Factory.open_pilot(
              %{
                "lane" => :model_climb,
                "human_account_id" => customer.id,
                "payer_wallet" => @customer_wallet,
                "diagnostic_fee_cents" => 25_000,
                "customer_company" => "ClimbAI Labs",
                "customer_contact_name" => "Dana",
                "customer_contact_email" => "dana@climb.ai",
                "title" => "Qwen3-8B Router Climb Pilot",
                "success" => "Pass release_gate under signed Model Climb proof"
              },
              actor: founder
            )

          assert pilot.offer == "model-climb-pilot-v1"
          assert pilot.accepted_max_cents == 249_000
          assert pilot.cogs_limit_cents == 25_000

          # Backward-compatible 4-field plan_adoption AND 6-field plan_adoption both succeed
          {:ok, pilot} =
            Factory.plan_adoption(
              pilot,
              %{
                adoption_workflow: "Router gate",
                adoption_setup: "vLLM",
                adoption_owner: "Dana",
                adoption_target: "+8 pp"
              },
              actor: human
            )

          {:ok, pilot} =
            Factory.plan_adoption(
              pilot,
              %{
                adoption_workflow: "Router gate",
                adoption_setup: "vLLM",
                adoption_owner: "Dana",
                adoption_target: "+8 pp",
                adoption_failure_cost: "High retry latency",
                adoption_blocker: "Canary rollout window"
              },
              actor: human
            )

          assert pilot.adoption_failure_cost == "High retry latency"
          assert pilot.adoption_blocker == "Canary rollout window"

          serialized_pilot = AccountOrdersController.serialize_order(pilot)
          assert serialized_pilot.adoption.failure_cost == "High retry latency"
          assert serialized_pilot.adoption.blocker == "Canary rollout window"
          refute Jason.encode!(serialized_pilot) =~ "cogs_"
          refute Jason.encode!(serialized_pilot) =~ "handling_minutes"

          # Send invoice, upload materials, record payment, approve, start, claim, stage & release!
          {:ok, pilot} = Factory.send_pilot_invoice(pilot, actor: founder)

          intake_tgz =
            make_tgz([
              {"climb-pack/description.md", "# Parent: Qwen3-8B @ sha256:parent\n"},
              {"climb-pack/cases/c1.json", ~s({"prompt":"route 1","answer":"billing"})},
              {"climb-pack/cases/c2.json", ~s({"prompt":"route 2","answer":"security"})},
              {"climb-pack/cases/c3.json", ~s({"prompt":"route 3","answer":"infra"})}
            ])

          {:ok, pilot} =
            Factory.submit_pilot_materials(pilot.id, Base.encode64(intake_tgz), actor: human)

          {:ok, pilot} =
            Factory.record_pilot_receipt(
              pilot,
              %{
                payment_transaction_hash: "0x" <> String.duplicate("a", 64),
                payment_log_index: 1
              },
              actor: %SystemActor{}
            )

          {:ok, pilot} = Factory.approve_pilot_payment(pilot, actor: founder)
          {:ok, pilot} = Factory.approve_pilot_materials(pilot, actor: founder)
          {:ok, pilot} = Factory.start_pilot(pilot, %{cogs_cap_cents: 25_000}, actor: founder)
          {:ok, pilot} = Factory.claim_order(pilot, actor: %SystemActor{})

          job_id = Ecto.UUID.generate()
          {proof_doc, _priv, report_obj} = build_signed_model_climb_proof("uplift", "pass")
          proof_bytes = Canonical.encode!(proof_doc)

          delivery_files = %{
            "ADOPTION.md" => "# Promote Climbed Qwen3-8B\nVerified +8.5 pp.\n",
            "proof.model-climb.v1alpha1.json" => proof_bytes,
            "report.md" => "# Model Climb Report\nPassed release gate.\n",
            "rerun/README.md" => "regents techtree proof verify proof.model-climb.v1alpha1.json\n",
            "rerun/order.json" => Jason.encode!(%{"order_id" => pilot.id, "job_id" => job_id}),
            "rerun/test.json" =>
              Jason.encode!(%{
                "kind" => "model_climb",
                "report_digest" => report_obj["digest"]
              })
          }

          pkg_bytes = build_v2_package("model_climb", "improved", job_id, delivery_files)
          pkg_sha = Package.sha256(pkg_bytes)

          {:ok, staged} =
            Factory.stage_pilot(
              pilot,
              %{
                job_id: job_id,
                sha256: pkg_sha,
                bytes: pkg_bytes,
                run_status: %{
                  "cap_cents" => 25_000,
                  "reserved_cents" => 9_000,
                  "accounted_cents" => 7_400,
                  "stop_reason" => "completed",
                  "restarts" => 0,
                  "sessions" => [
                    %{
                      "index" => 0,
                      "reserved_cents" => 9_000,
                      "accounted_cents" => 7_400,
                      "seconds" => 600,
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
              %{handoff_explanation: "Climbed checkpoint passed release gate.", include_trace: false},
              actor: founder
            )

          assert delivered.state == :delivered
          assert delivered.amount_due_cents == 249_000
          assert delivered.refund_cents == 0
          assert is_binary(delivered.delivered_project_id)

          {:ok, delivered} =
            Factory.record_handling(delivered, %{handling_minutes: 30}, actor: founder)

          {:ok, delivered} =
            Factory.report_adoption(
              delivered,
              %{adoption_status: :revised, return_trigger: "New parent Qwen checkpoint"},
              actor: human
            )

          assert delivered.adoption_status == :revised

          # Verify delivered Model-Climb project via AgentAccountController.whole
          {:ok, climb_project} =
            Projects.get_my_project(delivered.delivered_project_id, actor: human)

          whole_climb = AgentAccountController.whole(climb_project)
          assert whole_climb.service == :model_climb
          assert whole_climb.adoption_md =~ "Promote Climbed Qwen3-8B"
          assert is_list(whole_climb.adoption) and length(whole_climb.adoption) >= 6
          assert whole_climb.deployment_recommendation =~ "signed Model Climb proof"

          # 5. Deliver a Skills package with SKILL.md.patch & ADOPTION.md and verify skill_patch exposure
          skill_job_id = Ecto.UUID.generate()
          patch_text = "--- a/SKILL.md\n+++ b/SKILL.md\n@@ -1 +1,2 @@\n # Router\n+Check schema.\n"

          skill_pkg =
            build_v2_package("skills", "improved", skill_job_id, %{
              "ADOPTION.md" => "# Adopt Patched Skill\n",
              "SKILL.md.patch" => patch_text,
              "original/SKILL.md" => "# Router\n",
              "report.md" => "# Skill Report\n",
              "rerun/README.md" => "bash rerun/check.sh\n",
              "rerun/check.sh" => "#!/usr/bin/env bash\nexit 0\n",
              "rerun/requalify.py" => "print('ok')\n",
              "rerun/test.json" => ~s({"scoring":{"rule":"brier","p_value":0.01}}),
              "selected/SKILL.md" => "# Router\nCheck schema.\n"
            })

          {:ok, skill_project} =
            Projects.deliver_project(
              %{
                human_account_id: customer_2.id,
                customer_name: "Beta Team",
                delivered_by_name: "Uplift Factory",
                package_bytes: skill_pkg,
                expected_sha256: Package.sha256(skill_pkg),
                expected_line: :skills
              },
              actor: %SystemActor{}
            )

          whole_skill = AgentAccountController.whole(skill_project)
          assert whole_skill.skill_patch == patch_text
          assert whole_skill.adoption_md == "# Adopt Patched Skill\n"

          # Also test techtree_account_project_package action run directly
          pkg_action = Ash.Resource.Info.action(TechtreeAgentAccount, :account_project_package)
          {Ash.Resource.Action.ImplementationFunction, [fun: run_pkg]} = pkg_action.run

          {:ok, mcp_pkg_result} =
            run_pkg.(
              %{arguments: %{id: skill_project.id, include_base64: false}},
              %{actor: Human.for_account(customer_2)}
            )

          assert mcp_pkg_result.skill_patch == patch_text
          assert mcp_pkg_result.adoption_md == "# Adopt Patched Skill\n"
          assert mcp_pkg_result.text_files["SKILL.md.patch"] == patch_text
          assert mcp_pkg_result.text_files["rerun/check.sh"] =~ "#!/usr/bin/env bash"

          # 6. Verify AdminPilotsLive renders Separated Outreach vs Orders, 5/3/1 DoD Scoreboard,
          #    Outreach Log, and Founder Contribution-per-Job ($2,490 - $74.00 - $75.00 = $2,341.00)
          {:ok, socket} = AdminPilotsLive.mount(%{}, %{}, %Phoenix.LiveView.Socket{assigns: %{__changed__: %{}, admin: founder, live_action: :index}})
          {:noreply, socket} = AdminPilotsLive.handle_params(%{}, "http://localhost/admin/techtree/pilots", socket)

          {:noreply, socket} =
            AdminPilotsLive.handle_event(
              "log_outreach",
              %{
                "outreach" => %{
                  "company" => "Second Team AI",
                  "lane" => "evals",
                  "stage" => "replied",
                  "agent_setup" => "Codex + GPT-5"
                }
              },
              socket
            )

          second_outreach = Enum.find(socket.assigns.outreach, &(&1.company == "Second Team AI"))
          assert second_outreach.stage == :replied

          {:noreply, socket} =
            AdminPilotsLive.handle_event(
              "update_outreach_stage",
              %{"outreach_id" => second_outreach.id, "stage" => "pilot_opened"},
              socket
            )

          updated_row = Enum.find(socket.assigns.outreach, &(&1.id == second_outreach.id))
          assert updated_row.stage == :pilot_opened

          index_html = render_component(&AdminPilotsLive.render/1, Map.from_struct(socket).assigns)
          assert index_html =~ "Qualified Outreach"
          assert index_html =~ "Orders Requested"
          assert index_html =~ "Commercial Pilot DoD (5 / 3 / 1)"
          assert index_html =~ "Paid Pilots"
          assert index_html =~ "Independently Adopted"
          assert index_html =~ "Repeat Paid Teams"
          assert index_html =~ "Negative-Result Diagnostics Paid"
          assert index_html =~ "Contribution"
          assert index_html =~ "$2,341.00"

          # Also verify :show detail renders Contribution breakdown & Move #1 adoption answers
          show_socket = put_in(socket.assigns.live_action, :show)
          {:noreply, show_socket} = AdminPilotsLive.handle_params(%{"id" => delivered.id}, "http://localhost/admin/techtree/pilots/#{delivered.id}", show_socket)
          show_html = render_component(&AdminPilotsLive.render/1, Map.from_struct(show_socket).assigns)
          assert show_html =~ "High retry latency"
          assert show_html =~ "Canary rollout window"
          assert show_html =~ "Founder contribution"
          assert show_html =~ "$2,341.00"
        end)
      end
    end
  end

  # -- Helpers ----------------------------------------------------------------

  defp maybe_start_test_repo do
    if Process.whereis(Regents.Repo) do
      Regents.Release.prepare_database!(Regents.Repo)
      {true, false}
    else
      port = String.to_integer(System.get_env("PGPORT", "5432"))
      db_name = System.get_env("REGENTS_GATES_TEST_DB", "regents_gates_dod_test")
      user = System.get_env("USER") || "postgres"

      case :gen_tcp.connect({127, 0, 0, 1}, port, [:binary, active: false], 500) do
        {:ok, sock} ->
          :gen_tcp.close(sock)

          repo_opts = [
            username: user,
            password: nil,
            hostname: "127.0.0.1",
            port: port,
            database: db_name,
            pool_size: 5
          ]

          case Ecto.Adapters.Postgres.storage_up(repo_opts) do
            :ok -> :ok
            {:error, :already_up} -> :ok
            {:error, reason} -> raise "failed to create test DB #{db_name}: #{inspect(reason)}"
          end

          Application.put_env(:regents, Regents.Repo, repo_opts)
          {:ok, _pid} = Regents.Repo.start_link(repo_opts)
          Regents.Release.prepare_database!(Regents.Repo)
          {true, true}

        {:error, _} ->
          {false, false}
      end
    end
  end

  defp in_rollback(fun) do
    assert {:error, :checked} =
             Regents.Repo.transaction(fn ->
               fun.()
               Regents.Repo.rollback(:checked)
             end)
  end

  defp restore_env(key, nil), do: Application.delete_env(:regents, key)
  defp restore_env(key, val), do: Application.put_env(:regents, key, val)

  defp build_signed_model_climb_proof(outcome, release_gate) do
    artifact = climb_object("ModelArtifact", %{"parent_revision" => String.duplicate("1", 40)})
    benchmark = climb_object("BenchmarkRelease", %{"suite" => "router-climb-v1"})

    report_spec = %{
      "artifact" => artifact["digest"],
      "benchmark_release" => benchmark["digest"],
      "evaluator_outputs" => [Digest.hash_bytes("eval-output")],
      "paired_outcomes" => %{
        "cases" => 10,
        "positives" => 8,
        "negatives" => 2,
        "both_correct" => 5,
        "base_only_correct" => 0,
        "candidate_only_correct" => 3,
        "neither_correct" => 2
      },
      "uncertainty" => %{
        "method" => "bootstrap",
        "confidence" => 0.95,
        "interval_low" => 0.05,
        "interval_high" => 0.45
      },
      "results" => %{
        "execution" => "succeeded",
        "integrity" => "verified",
        "comparison" => "valid",
        "outcome" => outcome,
        "release_gate" => release_gate,
        "attestation" => "participant"
      },
      "limitations" => ["Evaluated on single-turn routing prompts."]
    }

    report = climb_object("ModelUpliftReport", report_spec)
    objects = [report, artifact, benchmark]
    {public, private} = :crypto.generate_key(:eddsa, :ed25519)

    payload = %{
      "schema_version" => @proof_version,
      "report" => report["digest"],
      "objects" => Enum.sort(Enum.map(objects, & &1["digest"])),
      "signer" => %{
        "kind" => "local_ed25519",
        "algorithm" => "ed25519",
        "key_id" => Digest.hash_bytes(public),
        "public_key" => Base.encode64(public)
      }
    }

    digest = payload |> Canonical.encode!() |> Digest.hash_bytes()
    signature = :crypto.sign(:eddsa, :none, digest, [private, :ed25519])

    doc = %{
      "schema_version" => @proof_version,
      "objects" => objects,
      "manifest" => %{
        "payload" => payload,
        "payload_digest" => digest,
        "signature" => %{
          "algorithm" => "ed25519",
          "key_id" => payload["signer"]["key_id"],
          "signature" => Base.encode64(signature)
        }
      }
    }

    {doc, private, report}
  end

  defp climb_object(kind, spec) do
    body = %{"schema_version" => "techtree.model-climb.v1alpha1", "kind" => kind, "spec" => spec}
    digest = body |> Canonical.encode!() |> Digest.hash_bytes()
    Map.merge(body, %{"digest" => digest, "operational" => %{}})
  end

  defp build_v2_package(line, verdict, job_id, files) do
    manifest = %{
      "schema" => "uplift-package/2",
      "line" => line,
      "title" => "Verified #{line} Package",
      "job_id" => job_id,
      "created_at" => "2026-12-06T12:00:00Z",
      "success" => "Meet held-out target bar",
      "verdict" => verdict,
      "files" =>
        files
        |> Enum.sort_by(&elem(&1, 0))
        |> Enum.map(fn {path, content} ->
          %{
            "path" => path,
            "sha256" => Package.sha256(content),
            "size_bytes" => byte_size(content)
          }
        end)
    }

    entries =
      [{"pkg-out/manifest.json", Jason.encode!(manifest)}] ++
        Enum.map(Enum.sort_by(files, &elem(&1, 0)), fn {p, c} -> {"pkg-out/" <> p, c} end)

    make_tgz(entries)
  end

  defp make_tgz(entries), do: entries |> make_raw_tar() |> :zlib.gzip()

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
