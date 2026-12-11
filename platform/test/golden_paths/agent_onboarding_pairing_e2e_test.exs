defmodule Regents.GoldenPaths.AgentOnboardingPairingE2ETest do
  @moduledoc """
  Seeded-Postgres E2E and live Everystate TLA+ trace conformance suite for
  Golden Path #2 (`agent-onboarding-pairing`).

  Exercises real PostgreSQL `RegentAgents.PairingCode`, `RegentAgents.PairedAgent`,
  the `regent_agents.pairing_history` retention trigger, `Regents.Account.Actors.Agent`,
  and live ETS `Regents.A2A.Task` + `Regents.A2A.Protocol` transitions, then
  verifies the recorded real-execution state trace against
  `formal/agent_onboarding/models/AgentOnboardingLifecycle.tla`.
  """

  use ExUnit.Case, async: false

  alias RegentAgents.{Agent, PairedAgent, PairingCode, Person}
  alias Regents.A2A
  alias Regents.A2A.{Protocol, TaskLock}
  alias Regents.A2A.Task, as: A2ATask
  alias Regents.Account.Actors.Agent, as: PlatformAgent
  alias Regents.Account.Actors.Human
  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Repo
  alias Regents.Test.GoldenPathDB

  @sys %SystemActor{}
  @test_app_id "gp-agent-onboarding-test-app"

  setup_all do
    GoldenPathDB.ensure_started!()
    :ok
  end

  setup do
    prev_privy = Application.get_env(:regents, :privy)

    if is_nil(prev_privy) or is_nil(prev_privy[:app_id]) do
      Application.put_env(:regents, :privy, app_id: @test_app_id, verification_key: nil)

      on_exit(fn ->
        if is_nil(prev_privy) do
          Application.delete_env(:regents, :privy)
        else
          Application.put_env(:regents, :privy, prev_privy)
        end
      end)
    end

    :ok
  end

  describe "Agent pairing, pairing_history trigger, and A2A Task lifecycle E2E" do
    test "issue code -> single-use pair -> A2A submitted/working/canceled immutability -> unpair -> fail-closed lock conforms to AgentOnboardingLifecycle.tla" do
      trace =
        GoldenPathDB.in_rollback(fn ->
          account = GoldenPathDB.seed_human_account()
          person = %Person{privy_user_id: account.privy_user_id}

          agent_wallet = GoldenPathDB.unique_wallet("ab")
          second_wallet = GoldenPathDB.unique_wallet("ac")
          ra_agent = %Agent{wallet: agent_wallet}
          ra_agent_2 = %Agent{wallet: second_wallet}

          siwa_agent = %PlatformAgent{
            wallet_address: agent_wallet,
            chain_id: 8453,
            verification_method: :eoa_recovery,
            audience: "regents"
          }

          # Step 0: Issue real single-use PairingCode in Postgres; agent starts unpaired.
          assert {:ok, %PairingCode.Issued{code: code}} =
                   RegentAgents.issue_pairing_code(actor: person)

          code_hash = PairingCode.hash(code)
          assert observe_code_state(code_hash) == "unused"
          assert {:ok, %PlatformAgent{pairing: :none, pairing_id: nil}} =
                   PlatformAgent.with_pairing(siwa_agent)

          steps = [
            %{
              "state" => %{
                "codeState" => observe_code_state(code_hash),
                "codeUses" => count_paired_agents_for_person(account.privy_user_id),
                "agentState" => observe_agent_state(agent_wallet, nil),
                "oauthState" => "active",
                "taskState" => "none"
              }
            }
          ]

          # Step 1: Redeem PairingCode -> PairedAgent created, used_at stamped, pairing_history populated.
          assert {:ok, %PairedAgent{} = paired_record} =
                   RegentAgents.pair_agent(code, "Claw Runner", :claude_code, actor: ra_agent)

          assert paired_record.wallet == agent_wallet
          assert paired_record.privy_user_id == account.privy_user_id
          assert observe_code_state(code_hash) == "consumed"
          assert count_paired_agents_for_person(account.privy_user_id) == 1

          assert {:ok, %{id: history_id, revoked_at: nil}} =
                   RegentAgents.pairing_history(paired_record.id)

          assert history_id == paired_record.id

          # 2nd use of the same code must be rejected with zero extra pairings written.
          assert {:error, _refusal} =
                   RegentAgents.pair_agent(code, "Replay Agent", :codex, actor: ra_agent_2)

          assert {:ok, nil} = RegentAgents.current_pairing(actor: ra_agent_2)
          assert count_paired_agents_for_person(account.privy_user_id) == 1

          # Verify Agent.with_pairing/1 returns the paired %PlatformAgent{} bound to Human.
          assert {:ok,
                  %PlatformAgent{
                    pairing: %Human{human_account_id: resolved_account_id},
                    pairing_id: resolved_pairing_id,
                    privy_user_id: resolved_did
                  } = paired_actor} = PlatformAgent.with_pairing(siwa_agent)

          assert resolved_account_id == account.id
          assert resolved_pairing_id == paired_record.id
          assert resolved_did == account.privy_user_id
          assert PlatformAgent.valid?(paired_actor)
          assert {:ok, :ok} = Repo.transaction(fn -> PlatformAgent.lock_pairing(paired_actor) end)

          steps =
            steps ++
              [
                %{
                  "action" => "RedeemCode",
                  "state" => %{
                    "codeState" => observe_code_state(code_hash),
                    "codeUses" => count_paired_agents_for_person(account.privy_user_id),
                    "agentState" => observe_agent_state(agent_wallet, paired_record.id)
                  }
                }
              ]

          # Steps 2-5: Live ETS A2A.Task lifecycle (submitted -> working -> canceled -> stale completion refused).
          owner_key = "acct:" <> paired_actor.privy_user_id
          task_actor = %{a2a_owner_key: owner_key}

          caller = %{
            actor: paired_actor,
            task_actor: task_actor,
            authenticated?: true,
            owner_key: owner_key
          }

          context_id = "ctx-gp2-#{System.unique_integer([:positive])}"

          {:ok, %A2ATask{state: :submitted} = task_submitted} =
            A2A.create_task(
              %{
                context_id: context_id,
                skill_id: "cloak-local-private-ai",
                owner_key: owner_key,
                state: :submitted
              },
              actor: task_actor
            )

          try do
            assert {:ok, %{"status" => %{"state" => "TASK_STATE_SUBMITTED"}}} =
                     Protocol.get_task(task_submitted.id, %{}, caller)

            steps =
              steps ++
                [
                  %{
                    "action" => "CreateA2ATask",
                    "state" => %{
                      "taskState" => observe_task_state(task_submitted.id, task_actor),
                      "workerSnap" => "submitted"
                    }
                  }
                ]

            {:ok, %A2ATask{state: :working} = task_working} =
              A2A.transition_task(task_submitted, %{state: :working}, actor: @sys)

            stale_worker_snapshot = task_working

            steps =
              steps ++
                [
                  %{
                    "action" => "WorkerStartTask",
                    "state" => %{
                      "taskState" => observe_task_state(task_submitted.id, task_actor),
                      "workerSnap" => "working"
                    }
                  }
                ]

            assert {:ok, %{"status" => %{"state" => "TASK_STATE_CANCELED"}}} =
                     Protocol.cancel_task(task_working.id, caller)

            assert observe_task_state(task_submitted.id, task_actor) == "canceled"

            steps =
              steps ++
                [
                  %{
                    "action" => "CancelA2ATask",
                    "state" => %{
                      "taskState" => observe_task_state(task_submitted.id, task_actor),
                      "everTerminal" => "canceled"
                    }
                  }
                ]

            # Stale worker snapshot attempts completion after cancellation: must fail closed.
            assert {:error, _} =
                     A2A.transition_task(stale_worker_snapshot, %{state: :completed}, actor: @sys)

            assert {:error, _} =
                     A2A.transition_task(stale_worker_snapshot, %{state: :failed}, actor: @sys)

            assert {:error, :task_not_cancelable, _} =
                     Protocol.cancel_task(task_working.id, caller)

            assert observe_task_state(task_submitted.id, task_actor) == "canceled"

            steps =
              steps ++
                [
                  %{
                    "action" => "WorkerCompleteTask",
                    "state" => %{
                      "taskState" => observe_task_state(task_submitted.id, task_actor),
                      "workerSnap" => "none",
                      "terminalResurrected" => false
                    }
                  }
                ]

            # Step 6: Request admitted while pairing is still active.
            assert PlatformAgent.verify_pairing(paired_actor) == :ok

            steps =
              steps ++
                [
                  %{"action" => "AdmitAgentRequest", "state" => %{"reqInflight" => true}}
                ]

            # Step 7: Person unpairs agent -> PairedAgent deleted & pairing_history.revoked_at stamped by trigger.
            assert :ok = RegentAgents.unpair_agent(paired_record, actor: person)
            assert {:ok, nil} = RegentAgents.current_pairing(actor: ra_agent)
            assert {:ok, []} = RegentAgents.list_my_agents(actor: person)

            assert {:ok, %{id: ^history_id, revoked_at: %DateTime{}}} =
                     RegentAgents.pairing_history(paired_record.id)

            assert observe_agent_state(agent_wallet, paired_record.id) == "revoked"

            steps =
              steps ++
                [
                  %{
                    "action" => "UnpairAgent",
                    "state" => %{"agentState" => observe_agent_state(agent_wallet, paired_record.id)}
                  }
                ]

            # Step 8: Stale in-flight paired_actor fails closed inside transaction via Agent.lock_pairing/1.
            assert {:ok, {:error, :agent_not_paired}} =
                     Repo.transaction(fn -> PlatformAgent.lock_pairing(paired_actor) end)

            assert PlatformAgent.verify_pairing(paired_actor) == {:error, :agent_not_paired}
            refute PlatformAgent.valid?(paired_actor)

            steps =
              steps ++
                [
                  %{
                    "action" => "CommitAgentWrite",
                    "state" => %{"reqInflight" => false, "unpairedWriteOccurred" => false}
                  }
                ]

            # Step 9: Fresh Agent.with_pairing/1 returns :none and lock_pairing/1 fails closed.
            assert {:ok,
                    %PlatformAgent{
                      pairing: :none,
                      pairing_id: nil,
                      privy_user_id: nil,
                      human_account_id: nil
                    } = unpaired_actor} = PlatformAgent.with_pairing(siwa_agent)

            assert {:ok, {:error, :agent_not_paired}} =
                     Repo.transaction(fn -> PlatformAgent.lock_pairing(unpaired_actor) end)

            steps ++
              [
                %{
                  "action" => "RejectNoOp",
                  "state" => %{
                    "agentState" => observe_agent_state(agent_wallet, paired_record.id),
                    "taskState" => observe_task_state(task_submitted.id, task_actor)
                  }
                }
              ]
          after
            cleanup_a2a_task(task_submitted.id)
          end
        end)

      assert :ok == GoldenPathDB.assert_trace_conforms!("agent-onboarding-pairing", trace)
    end

    test "A2A.Protocol enforces paired-agent auth on paired skills while serving public Cloak skill" do
      GoldenPathDB.in_rollback(fn ->
        account = GoldenPathDB.seed_human_account()
        person = %Person{privy_user_id: account.privy_user_id}
        agent_wallet = GoldenPathDB.unique_wallet("ad")

        {:ok, %PairingCode.Issued{code: code}} = RegentAgents.issue_pairing_code(actor: person)

        {:ok, %PairedAgent{}} =
          RegentAgents.pair_agent(code, "A2A Paired Bot", :hermes,
            actor: %Agent{wallet: agent_wallet}
          )

        {:ok, paired_actor} =
          PlatformAgent.with_pairing(%PlatformAgent{
            wallet_address: agent_wallet,
            chain_id: 8453,
            verification_method: :eoa_recovery,
            audience: "regents"
          })

        paired_owner = "acct:" <> paired_actor.privy_user_id

        paired_caller = %{
          actor: paired_actor,
          task_actor: %{a2a_owner_key: paired_owner},
          authenticated?: true,
          owner_key: paired_owner
        }

        public_owner = "anon:gp2-public-#{System.unique_integer([:positive])}"

        public_caller = %{
          actor: %{role: :public},
          task_actor: %{a2a_owner_key: public_owner},
          authenticated?: false,
          owner_key: public_owner
        }

        paired_params = %{
          "message" => %{"parts" => [%{"text" => "participate on patchbay"}]},
          "metadata" => %{"skillId" => "patchbay-participate"}
        }

        assert {:auth_required, _msg} = Protocol.send_message(paired_params, public_caller)

        assert {:ok, %{"id" => paired_task_id, "status" => %{"state" => "TASK_STATE_COMPLETED"}}} =
                 Protocol.send_message(paired_params, paired_caller)

        cloak_params = %{
          "message" => %{"parts" => [%{"text" => "Describe Cloak Incognito"}]},
          "metadata" => %{"skillId" => "cloak-local-private-ai"}
        }

        assert {:ok, %{"id" => cloak_task_id, "status" => %{"state" => "TASK_STATE_COMPLETED"}}} =
                 Protocol.send_message(cloak_params, public_caller)

        cleanup_a2a_task(paired_task_id)
        cleanup_a2a_task(cloak_task_id)
      end)
    end
  end

  defp observe_code_state(code_hash) do
    %{rows: [[used_at, expires_at]]} =
      Ecto.Adapters.SQL.query!(
        Repo,
        "SELECT used_at, expires_at FROM regent_agents.pairing_codes WHERE code_hash = $1",
        [code_hash]
      )

    expires_dt =
      case expires_at do
        %DateTime{} = dt -> dt
        %NaiveDateTime{} = ndt -> DateTime.from_naive!(ndt, "Etc/UTC")
      end

    cond do
      not is_nil(used_at) -> "consumed"
      DateTime.compare(expires_dt, DateTime.utc_now()) == :gt -> "unused"
      true -> "expired"
    end
  end

  defp count_paired_agents_for_person(privy_user_id) do
    %{rows: [[count]]} =
      Ecto.Adapters.SQL.query!(
        Repo,
        "SELECT count(*) FROM regent_agents.paired_agents WHERE privy_user_id = $1",
        [privy_user_id]
      )

    count
  end

  defp observe_agent_state(wallet, pairing_id) do
    case RegentAgents.Authority.resolve(Repo, wallet) do
      {:ok, _active} ->
        "paired"

      {:error, :not_paired} ->
        if is_binary(pairing_id) and match?({:ok, %{revoked_at: %DateTime{}}}, RegentAgents.pairing_history(pairing_id)) do
          "revoked"
        else
          "unpaired"
        end
    end
  end

  defp observe_task_state(task_id, task_actor) do
    case A2A.get_task(task_id, actor: task_actor) do
      {:ok, %A2ATask{state: state}} -> Atom.to_string(state)
      _missing -> "none"
    end
  end

  defp cleanup_a2a_task(task_id) when is_binary(task_id) do
    TaskLock.synchronize(fn ->
      case A2A.get_task(task_id, actor: @sys) do
        {:ok, %A2ATask{} = task} -> A2A.delete_task(task, actor: @sys)
        _other -> :ok
      end
    end)
  end
end
