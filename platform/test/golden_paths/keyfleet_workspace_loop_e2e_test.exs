defmodule Regents.GoldenPaths.KeyfleetWorkspaceLoopE2ETest do
  @moduledoc """
  Seeded-Postgres E2E and live Everystate TLA+ trace conformance suite for
  Golden Path #6 (`keyfleet-workspace-loop`).

  Seeds real `keyfleet_app` Postgres records for a public fleet
  (`fleet_tech_classic`), a private personal fleet (`pf_*`), and an influencer
  fleet (`inf_*`), along with Key holder, paired agent, and outsider principals.
  Verifies:
  - Private `pf_*` outsider probes return uniform `UnknownFleetError` /
    `404 fleet_unknown` byte-for-byte identical to nonexistent fleets across
    `Access`, `Fleets`, `Workspace.Read`, `ToolErrors`, and `Trading.Answer`.
  - Influencer `inf_*` creator, subscriber, and paired agents resolve standing
    through `KeyActor` and `Keys.agent_keys/3` while outsiders are refused.
  - Real Postgres `Projects.Project` lifecycle
    (`active -> archived -> takeover -> archived -> deleted`) enforces
    1-active-per-Key, creator-only delete, immutable `general`, and permanent
    name reservation, alongside `Trading.Take` independent peer review.
  - Recorded real Postgres/policy observations conform to
    `formal/keyfleet/models/WorkspaceLifecycle.tla`.
  """

  use ExUnit.Case, async: false

  alias RegentAgents.{Agent, PairedAgent, PairingCode, Person}
  alias Regents.Account.Actors.Agent, as: PlatformAgent
  alias Regents.Account.Actors.Human
  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Keyfleet.{Access, Chain, Fleets, Influencer, Keys, Projects, Trading}
  alias Regents.Keyfleet.Graph.Checks.KeyActor
  alias Regents.Keyfleet.Graph.Errors.{NotKeyHolderError, UnknownFleetError}
  alias Regents.Keyfleet.Projects.Errors.{HoldError, NameTakenError}
  alias Regents.Keyfleet.Projects.Project
  alias Regents.Keyfleet.Trading.Take
  alias Regents.Test.GoldenPathDB
  alias RegentsWeb.Keyfleet.{AgentTools, ToolErrors, WorkspaceRefusal}
  alias RegentsWeb.Keyfleet.AgentTools.Trading.Answer, as: TradingAnswer
  alias RegentsWeb.Keyfleet.AgentTools.Workspace.Read, as: WorkspaceRead

  @moduletag :golden_path

  @sys %SystemActor{}
  @check_timeout_ms 2_000
  @nonexistent_fleet "fleet_does_not_exist_gp6"

  setup_all do
    GoldenPathDB.ensure_started!()
    :ok
  end

  setup do
    prev_keys_reader = Application.get_env(:regents, :influencer_keys_reader)
    Influencer.clear_cache()

    on_exit(fn ->
      Influencer.clear_cache()

      if is_nil(prev_keys_reader) do
        Application.delete_env(:regents, :influencer_keys_reader)
      else
        Application.put_env(:regents, :influencer_keys_reader, prev_keys_reader)
      end
    end)

    :ok
  end

  describe "Keyfleet fleet visibility, influencer standing, project lifecycle, and TLA+ conformance" do
    test "public classic + private pf_* anti-oracle + influencer inf_* standing + real Postgres project lifecycle conform to WorkspaceLifecycle.tla" do
      trace =
        GoldenPathDB.in_rollback(fn ->
          # Seed real human accounts for K1, K2, private owner, influencer subscriber, and outsider.
          k1_account = GoldenPathDB.seed_human_account(wallet_address: GoldenPathDB.unique_wallet("a1"))
          k2_account = GoldenPathDB.seed_human_account(wallet_address: GoldenPathDB.unique_wallet("a2"))
          sub_account = GoldenPathDB.seed_human_account(wallet_address: GoldenPathDB.unique_wallet("a3"))
          outsider_account = GoldenPathDB.seed_human_account(wallet_address: GoldenPathDB.unique_wallet("a4"))

          k1_human = Human.for_account(k1_account)
          k2_human = Human.for_account(k2_account)
          sub_human = Human.for_account(sub_account)
          outsider_human = Human.for_account(outsider_account)

          k1_agent = seed_paired_agent!(k1_account, GoldenPathDB.unique_wallet("b1"), "K1 Runner")
          sub_agent = seed_paired_agent!(sub_account, GoldenPathDB.unique_wallet("b3"), "Sub Runner")
          outsider_agent =
            seed_paired_agent!(outsider_account, GoldenPathDB.unique_wallet("b4"), "Outsider Runner")

          # 1. Seed public fleet (`fleet_tech_classic`) with deployment, fresh cursor, and Keys #10 (K1) & #20 (K2).
          {k1_token, k2_token} = {10, 20}

          seed_public_classic_fleet!(%{
            k1_token => k1_account.wallet_address,
            k2_token => k2_account.wallet_address
          })

          assert Chain.fresh?("fleet_tech_classic")
          assert Access.member?(k1_human, "fleet_tech_classic")
          assert Access.member?(k2_human, "fleet_tech_classic")
          assert Access.member?(k1_agent, "fleet_tech_classic")
          refute Access.member?(outsider_human, "fleet_tech_classic")

          # 2. Seed private personal fleet (`pf_*`) owned by K1.
          assert {:ok, personal_fleet} =
                   Fleets.create_personal_fleet(
                     %{name: "GP6 Private Lab", description: "Owner-only workspace"},
                     actor: k1_human
                   )

          assert String.starts_with?(personal_fleet.id, "pf_")
          assert personal_fleet.visibility == :private
          assert personal_fleet.owner_human_account_id == k1_account.id
          assert Access.visible?(k1_human, personal_fleet.id)
          assert Access.visible?(k1_agent, personal_fleet.id)

          # 3. Seed public influencer fleet (`inf_*`) created by K1 with live subscriber & paired-agent keys.
          inf_addr = GoldenPathDB.unique_wallet("c1")
          inf_id = System.unique_integer([:positive, :monotonic])

          assert {:ok, influencer_fleet} =
                   Fleets.register_influencer_fleet(
                     %{
                       name: "GP6 Alpha Influencer",
                       description: "Live standing parity fleet",
                       influencer_address: inf_addr,
                       influencer_factory_address: Influencer.base_influencer_factory(),
                       creator_address: k1_account.wallet_address,
                       influencer_id: inf_id,
                       influencer_base_price: 1_000_000,
                       influencer_quad_slope: 10_000
                     },
                     actor: @sys
                   )

          assert String.starts_with?(influencer_fleet.id, "inf_")
          assert influencer_fleet.kind == :influencer
          assert influencer_fleet.visibility == :public

          creator_wallet = k1_account.wallet_address
          sub_wallet = sub_account.wallet_address

          Application.put_env(:regents, :influencer_keys_reader, fn
            ^inf_addr, ^creator_wallet -> {:ok, 1}
            ^inf_addr, ^sub_wallet -> {:ok, 2}
            ^inf_addr, _other -> {:ok, 0}
          end)

          verify_influencer_standing!(
            influencer_fleet.id,
            inf_addr,
            k1_human,
            k1_agent,
            sub_human,
            sub_agent,
            outsider_human,
            outsider_agent
          )

          # Prepare unique project names inside `fleet_tech_classic` for the real Postgres lifecycle.
          suffix = rem(System.unique_integer([:positive, :monotonic]), 100_000)
          p1_name = "gp6-alpha-#{suffix}"
          p2_name = "gp6-beta-#{suffix}"

          assert observe_project_state("fleet_tech_classic", p1_name) == "none"
          assert observe_project_state("fleet_tech_classic", p2_name) == "none"

          steps = [
            %{
              "state" => %{
                "visibility" => Atom.to_string(personal_fleet.visibility),
                "projState" => %{
                  "P1" => observe_project_state("fleet_tech_classic", p1_name),
                  "P2" => observe_project_state("fleet_tech_classic", p2_name)
                },
                "projCreator" => %{"P1" => "none", "P2" => "none"},
                "projHolder" => %{"P1" => "none", "P2" => "none"},
                "archivedCount" => %{
                  "K1" => count_archived("fleet_tech_classic", k1_token),
                  "K2" => count_archived("fleet_tech_classic", k2_token)
                },
                "taskSubmitter" => "none",
                "taskReviewer" => "none",
                "nonCreatorDeleted" => false,
                "selfReviewOccurred" => false,
                "privateOracleLeaked" => false
              }
            }
          ]

          # Step 1: Outsider probe on private `pf_*` fleet must match nonexistent fleet uniformly.
          oracle_leaked? =
            verify_private_fleet_anti_oracle!(personal_fleet.id, outsider_human, outsider_agent)

          refute oracle_leaked?

          steps =
            steps ++
              [
                %{
                  "action" => "OutsiderProbePrivate",
                  "state" => %{"privateOracleLeaked" => oracle_leaked?}
                }
              ]

          # Step 2: K1 starts P1 in real Postgres (`active`, created_by_key=K1, key=K1).
          assert {:ok, %Project{state: :active, created_by_key: ^k1_token, key: ^k1_token}} =
                   Projects.start_project(
                     "fleet_tech_classic",
                     k1_token,
                     p1_name,
                     "Alpha Project",
                     actor: k1_human
                   )

          steps =
            steps ++
              [
                %{
                  "action" => "StartProject",
                  "params" => ["K1", "P1"],
                  "state" => project_snapshot("fleet_tech_classic", p1_name, p2_name, k1_token, k2_token)
                }
              ]

          # Verify 1-active-per-Key guard: K1 starting P2 while P1 is active must be refused (`:active_held`).
          assert {:error, second_start_err} =
                   Projects.start_project(
                     "fleet_tech_classic",
                     k1_token,
                     p2_name,
                     "Second Active Project",
                     actor: k1_human
                   )

          assert %HoldError{code: :active_held} = extract_error_struct(second_start_err, HoldError)
          assert observe_project_state("fleet_tech_classic", p2_name) == "none"

          steps =
            steps ++
              [
                %{
                  "action" => "RejectNoOp",
                  "state" => project_snapshot("fleet_tech_classic", p1_name, p2_name, k1_token, k2_token)
                }
              ]

          # Step 3: K1 archives P1 (`active -> archived`, archivedCount["K1"] == 1).
          assert {:ok, %Project{name: ^p1_name, state: :archived, created_by_key: ^k1_token, key: ^k1_token}} =
                   Projects.archive_project("fleet_tech_classic", k1_token, actor: k1_human)

          steps =
            steps ++
              [
                %{
                  "action" => "ArchiveProject",
                  "params" => ["K1", "P1"],
                  "state" => project_snapshot("fleet_tech_classic", p1_name, p2_name, k1_token, k2_token)
                }
              ]

          # Step 4: K2 takes over archived P1 (`archived -> active`, creator remains K1, holder becomes K2).
          assert {:ok, %Project{name: ^p1_name, state: :active, created_by_key: ^k1_token, key: ^k2_token}} =
                   Projects.take_over_project("fleet_tech_classic", k2_token, p1_name, actor: k2_human)

          steps =
            steps ++
              [
                %{
                  "action" => "TakeOverProject",
                  "params" => ["K2", "P1"],
                  "state" => project_snapshot("fleet_tech_classic", p1_name, p2_name, k1_token, k2_token)
                }
              ]

          # Step 5: K2 opens a real Postgres Trading.Take inside the fleet (SubmitTask("K2")).
          assert {:ok, %Take{state: :active, token_id: ^k2_token, version: 1} = take} =
                   Trading.open_take(
                     %{
                       fleet_id: "fleet_tech_classic",
                       title: "Base Liquidity Convergence",
                       thesis: "Observed sustained spread convergence across Base DEX pools with clean execution depth.",
                       symbol: "ETH-USD",
                       direction: :long,
                       horizon: "24h",
                       confidence_bps: 7_500,
                       evidence_url: "https://regents.sh/evidence/gp6-take"
                     },
                     actor: k2_human
                   )

          steps =
            steps ++
              [
                %{
                  "action" => "SubmitTask",
                  "params" => ["K2"],
                  "state" => %{
                    "taskSubmitter" => key_label(take.token_id, k1_token, k2_token),
                    "taskReviewer" => key_label(take.verified_by_key, k1_token, k2_token)
                  }
                }
              ]

          # Self-review refusal: K2 cannot verify its own Take (`IndependentReviewer`).
          assert {:error, self_review_err} =
                   Trading.verify_take_evidence(
                     take,
                     %{verification_note: "Attempting self review"},
                     actor: k2_human
                   )

          assert Exception.message(self_review_err) =~ "Independent verification required"
          assert {:ok, %Take{state: :active, verified_by_key: nil}} =
                   Trading.get_take(take.id, actor: k1_human)

          steps =
            steps ++
              [
                %{
                  "action" => "RejectNoOp",
                  "state" => %{
                    "taskSubmitter" => "K2",
                    "taskReviewer" => "none",
                    "selfReviewOccurred" => false
                  }
                }
              ]

          # Step 6: Independent peer K1 verifies K2's Take (ReviewTask("K1")).
          assert {:ok,
                  %Take{
                    state: :verified,
                    token_id: ^k2_token,
                    verified_by_key: ^k1_token,
                    verification_kind: :peer_key
                  } = verified_take} =
                   Trading.verify_take_evidence(
                     take,
                     %{verification_note: "Independently reproduced backtest"},
                     actor: k1_human
                   )

          steps =
            steps ++
              [
                %{
                  "action" => "ReviewTask",
                  "params" => ["K1"],
                  "state" => %{
                    "taskSubmitter" => key_label(verified_take.token_id, k1_token, k2_token),
                    "taskReviewer" => key_label(verified_take.verified_by_key, k1_token, k2_token),
                    "selfReviewOccurred" => verified_take.verified_by_key == verified_take.token_id
                  }
                }
              ]

          # Step 7: K2 archives P1 (`active -> archived`, holder K2, creator still K1).
          assert {:ok, %Project{name: ^p1_name, state: :archived, created_by_key: ^k1_token, key: ^k2_token}} =
                   Projects.archive_project("fleet_tech_classic", k2_token, actor: k2_human)

          steps =
            steps ++
              [
                %{
                  "action" => "ArchiveProject",
                  "params" => ["K2", "P1"],
                  "state" => project_snapshot("fleet_tech_classic", p1_name, p2_name, k1_token, k2_token)
                }
              ]

          # Non-creator delete refusal: takeover holder K2 MUST NOT delete P1 (`:not_creator`).
          assert {:error, non_creator_err} =
                   Projects.delete_project("fleet_tech_classic", k2_token, p1_name, actor: k2_human)

          assert %HoldError{code: :not_creator} = extract_error_struct(non_creator_err, HoldError)
          assert observe_project_state("fleet_tech_classic", p1_name) == "archived"

          steps =
            steps ++
              [
                %{
                  "action" => "RejectNoOp",
                  "state" =>
                    Map.put(
                      project_snapshot("fleet_tech_classic", p1_name, p2_name, k1_token, k2_token),
                      "nonCreatorDeleted",
                      false
                    )
                }
              ]

          # Step 8: Creator K1 deletes archived P1 (`archived -> deleted`).
          assert {:ok, %Project{name: ^p1_name, state: :deleted, created_by_key: ^k1_token}} =
                   Projects.delete_project("fleet_tech_classic", k1_token, p1_name, actor: k1_human)

          assert {:ok, nil} = Projects.project("fleet_tech_classic", p1_name, actor: k1_human)
          assert observe_project_state("fleet_tech_classic", p1_name) == "deleted"

          steps =
            steps ++
              [
                %{
                  "action" => "DeleteProject",
                  "params" => ["K1", "P1"],
                  "state" =>
                    Map.put(
                      project_snapshot("fleet_tech_classic", p1_name, p2_name, k1_token, k2_token),
                      "nonCreatorDeleted",
                      false
                    )
                }
              ]

          # Deleted project name stays permanently reserved (`NameTakenError`) and `general` cannot be deleted.
          assert {:error, reuse_err} =
                   Projects.start_project(
                     "fleet_tech_classic",
                     k1_token,
                     p1_name,
                     "Reused Alpha",
                     actor: k1_human
                   )

          assert %NameTakenError{} = extract_error_struct(reuse_err, NameTakenError)

          assert {:error, general_err} =
                   Projects.delete_project("fleet_tech_classic", k1_token, "general", actor: k1_human)

          assert %HoldError{code: :general_kept} = extract_error_struct(general_err, HoldError)

          steps ++
            [
              %{
                "action" => "RejectNoOp",
                "state" => project_snapshot("fleet_tech_classic", p1_name, p2_name, k1_token, k2_token)
              }
            ]
        end)

      assert :ok == GoldenPathDB.assert_trace_conforms!("keyfleet-workspace-loop", trace)
    end
  end

  defp verify_private_fleet_anti_oracle!(private_fleet_id, outsider_human, outsider_agent) do
    refute Access.visible?(outsider_human, private_fleet_id)
    refute Access.visible?(outsider_agent, private_fleet_id)
    refute Access.visible?(nil, private_fleet_id)

    assert {:ok, nil} = Fleets.get_fleet(private_fleet_id, actor: outsider_human)
    assert {:ok, nil} = Fleets.get_fleet(private_fleet_id, actor: outsider_agent)
    assert {:ok, nil} = Fleets.get_fleet(@nonexistent_fleet, actor: outsider_agent)

    # Workspace.Read.known_fleet/2 -> identical UnknownFleetError / 404 fleet_unknown.
    assert {:error, %UnknownFleetError{} = pf_err} =
             WorkspaceRead.known_fleet(private_fleet_id, outsider_agent)

    assert {:error, %UnknownFleetError{} = missing_err} =
             WorkspaceRead.known_fleet(@nonexistent_fleet, outsider_agent)

    pf_ws_refusal = WorkspaceRefusal.for_error(pf_err)
    missing_ws_refusal = WorkspaceRefusal.for_error(missing_err)
    assert {404, %{error: %{code: "fleet_unknown"}}} = pf_ws_refusal
    assert pf_ws_refusal == missing_ws_refusal

    # ToolErrors.check_input/3 on Graph write tool (`keyfleet_workspace_join`) -> byte-for-byte identical JSON.
    join_tool =
      Enum.find(AshAi.Info.tools(Regents.Keyfleet.Graph), &(&1.name == :keyfleet_workspace_join))

    refute is_nil(join_tool)

    assert {:error, pf_join_json} =
             ToolErrors.check_input(
               join_tool,
               %{
                 "input" => %{
                   "fleet_id" => private_fleet_id,
                   "as_key" => 1,
                   "command_id" => "cmd-gp6-pf",
                   "id" => "task#1"
                 }
               },
               %{actor: outsider_agent}
             )

    assert {:error, missing_join_json} =
             ToolErrors.check_input(
               join_tool,
               %{
                 "input" => %{
                   "fleet_id" => @nonexistent_fleet,
                   "as_key" => 1,
                   "command_id" => "cmd-gp6-missing",
                   "id" => "task#1"
                 }
               },
               %{actor: outsider_agent}
             )

    assert %{"error" => %{"code" => "fleet_unknown"}} = Jason.decode!(pf_join_json)
    assert pf_join_json == missing_join_json

    # ToolErrors.check_input/3 on AgentTools read tool (`keyfleet_workspace_board`) hits `opened/2` directly.
    board_tool = Enum.find(AshAi.Info.tools(AgentTools), &(&1.name == :keyfleet_workspace_board))
    refute is_nil(board_tool)

    assert {:error, pf_board_json} =
             ToolErrors.check_input(
               board_tool,
               %{"input" => %{"fleet_id" => private_fleet_id}},
               %{actor: outsider_agent}
             )

    assert pf_board_json == missing_join_json

    # Trading.Answer operations return identical `{404, %{error: %{code: "fleet_unknown"}}}`.
    trading_mismatch? =
      Enum.any?(
        [
          {:takes_list, %{}},
          {:seasons_leaderboard, %{}},
          {:paper_ledger, %{}},
          {:paper_order, %{"execution_mode" => "live"}}
        ],
        fn {op, extra} ->
          pf_ans = TradingAnswer.answer(op, Map.put(extra, "fleet_id", private_fleet_id), outsider_agent)
          missing_ans = TradingAnswer.answer(op, Map.put(extra, "fleet_id", @nonexistent_fleet), outsider_agent)
          assert {404, %{error: %{code: "fleet_unknown"}}} = pf_ans
          pf_ans != missing_ans
        end
      )

    trading_mismatch? or pf_ws_refusal != missing_ws_refusal or pf_join_json != missing_join_json
  end

  defp verify_influencer_standing!(
         inf_fleet_id,
         inf_addr,
         creator_human,
         creator_agent,
         sub_human,
         sub_agent,
         outsider_human,
         outsider_agent
       ) do
    assert Chain.fresh?(inf_fleet_id)

    # Creator human holds Genesis Key #1 and resolves through KeyActor.
    assert {:ok, true} = KeyActor.member(creator_human, inf_fleet_id, @check_timeout_ms)

    assert {:ok, %{token_id: 1, restricted?: false}} =
             KeyActor.membership(creator_human, inf_fleet_id, @check_timeout_ms)

    assert {:ok, %{auth: %{kind: "human", key: %{contract: ^inf_addr, token_id: 1}}}} =
             KeyActor.command(creator_human, inf_fleet_id, 1, "cmd-inf-creator", @check_timeout_ms)

    # Paired agent of creator resolves Key #1 through BOTH Keys.agent_keys/3 and KeyActor.
    assert {:ok, [%{token_id: 1, ownership_epoch: 1, for_person: true}]} =
             Keys.agent_keys(creator_agent, inf_fleet_id)

    assert {:ok, true} = KeyActor.member(creator_agent, inf_fleet_id, @check_timeout_ms)

    assert {:ok, %{token_id: 1, restricted?: false}} =
             KeyActor.membership(creator_agent, inf_fleet_id, @check_timeout_ms)

    assert {:ok, %{auth: %{kind: "agent", key: %{contract: ^inf_addr, token_id: 1}}}} =
             KeyActor.command(creator_agent, inf_fleet_id, 1, "cmd-inf-agent", @check_timeout_ms)

    # Subscriber human and paired subscriber agent resolve deterministic subscriber token_id >= 2.
    assert {:ok, [%{token_id: sub_token_id, ownership_epoch: 1, for_person: true}]} =
             Keys.agent_keys(sub_agent, inf_fleet_id)

    assert is_integer(sub_token_id) and sub_token_id >= 2
    assert {:ok, true} = KeyActor.member(sub_human, inf_fleet_id, @check_timeout_ms)

    assert {:ok, %{token_id: ^sub_token_id, restricted?: false}} =
             KeyActor.membership(sub_agent, inf_fleet_id, @check_timeout_ms)

    assert {:ok, %{auth: %{kind: "agent", key: %{contract: ^inf_addr, token_id: ^sub_token_id}}}} =
             KeyActor.command(
               sub_agent,
               inf_fleet_id,
               sub_token_id,
               "cmd-inf-sub-agent",
               @check_timeout_ms
             )

    # Outsider human & outsider paired agent hold 0 keys and are refused cleanly.
    assert {:ok, []} = Keys.agent_keys(outsider_agent, inf_fleet_id)
    assert {:ok, false} = KeyActor.member(outsider_human, inf_fleet_id, @check_timeout_ms)
    assert {:ok, nil} = KeyActor.membership(outsider_agent, inf_fleet_id, @check_timeout_ms)

    assert {:error, %NotKeyHolderError{}} =
             KeyActor.command(outsider_agent, inf_fleet_id, 1, "cmd-inf-outsider", @check_timeout_ms)
  end

  defp seed_public_classic_fleet!(owners_by_token) do
    Fleets.bootstrap_catalog!()
    classic = Fleets.get_fleet!("fleet_tech_classic", actor: @sys)

    if is_nil(classic.manager_address) do
      shared =
        case Fleets.list_deployed_fleets!(actor: @sys) do
          [existing | _] ->
            Map.take(existing, [
              :chain_id,
              :keys_address,
              :shards_address,
              :usdc_address,
              :regent_address,
              :regent_staking_address,
              :autolaunch_factory_address,
              :club_claims_address,
              :trait_table_hash
            ])

          [] ->
            %{
              chain_id: 8453,
              keys_address: GoldenPathDB.unique_wallet("d1"),
              shards_address: GoldenPathDB.unique_wallet("d2"),
              usdc_address: GoldenPathDB.unique_wallet("d3"),
              regent_address: GoldenPathDB.unique_wallet("d4"),
              regent_staking_address: GoldenPathDB.unique_wallet("d5"),
              autolaunch_factory_address: GoldenPathDB.unique_wallet("d6"),
              club_claims_address: GoldenPathDB.unique_wallet("d7"),
              trait_table_hash: "0x" <> String.duplicate("c", 64)
            }
        end

      # deck_size: 1 keeps minted Keys >= 10 past the deck so QueuePicture skips static deck files.
      deployment =
        Map.merge(shared, %{
          chain_fleet_id: 1,
          manager_address: GoldenPathDB.unique_wallet("e1"),
          votes_address: GoldenPathDB.unique_wallet("e2"),
          treasury_address: GoldenPathDB.unique_wallet("e3"),
          rewards_address: GoldenPathDB.unique_wallet("e4"),
          deployed_block: 100,
          deck_hash: "0x" <> String.duplicate("d", 64),
          deck_size: 1
        })

      Fleets.record_deployment!(classic, deployment, actor: @sys)
    end

    cursor =
      case Chain.get_cursor("fleet_tech_classic", actor: @sys) do
        {:ok, nil} ->
          Chain.open_cursor!(%{fleet_id: "fleet_tech_classic", next_block: 100}, actor: @sys)

        {:ok, existing} ->
          existing
      end

    next_block = max(cursor.next_block, 100) + 5

    assert {:ok, _cursor} =
             Chain.advance_cursor(cursor, %{
               next_block: next_block,
               head_block: next_block,
               head_block_hash: "0x" <> String.duplicate("a", 64),
               observed_at: DateTime.utc_now()
             })

    owners_by_token
    |> Enum.with_index()
    |> Enum.each(fn {{token_id, wallet}, idx} ->
      uniq = System.unique_integer([:positive, :monotonic])
      tx_hex = uniq |> Integer.to_string(16) |> String.downcase() |> String.pad_leading(64, "0")

      assert {:ok, _epoch} =
               Keys.record_epoch(
                 %{
                   fleet_id: "fleet_tech_classic",
                   token_id: token_id,
                   ownership_epoch: 1,
                   owner_wallet: wallet,
                   block_number: 101 + idx,
                   block_hash: "0x" <> String.duplicate("b", 64),
                   transaction_hash: "0x" <> tx_hex,
                   log_index: idx
                 },
                 actor: @sys
               )
    end)

    :ok
  end

  defp seed_paired_agent!(human_account, agent_wallet, name) do
    person = %Person{privy_user_id: human_account.privy_user_id}
    assert {:ok, %PairingCode.Issued{code: code}} = RegentAgents.issue_pairing_code(actor: person)

    assert {:ok, %PairedAgent{}} =
             RegentAgents.pair_agent(code, name, :claude_code, actor: %Agent{wallet: agent_wallet})

    {:ok, paired} =
      PlatformAgent.with_pairing(%PlatformAgent{
        wallet_address: agent_wallet,
        chain_id: 8453,
        verification_method: :eoa_recovery,
        audience: "regents"
      })

    assert %Human{} = paired.pairing
    paired
  end

  defp observe_project(fleet_id, name) do
    Project
    |> Ash.Query.for_read(:ever_named, %{fleet_id: fleet_id, name: name}, actor: @sys)
    |> Ash.read_one!()
  end

  defp observe_project_state(fleet_id, name) do
    case observe_project(fleet_id, name) do
      nil -> "none"
      %Project{state: state} -> Atom.to_string(state)
    end
  end

  defp count_archived(fleet_id, token_id) do
    Project
    |> Ash.Query.for_read(:held, %{fleet_id: fleet_id, key: token_id, state: :archived}, actor: @sys)
    |> Ash.read!()
    |> length()
  end

  defp project_snapshot(fleet_id, p1_name, p2_name, k1_token, k2_token) do
    p1 = observe_project(fleet_id, p1_name)
    p2 = observe_project(fleet_id, p2_name)

    %{
      "projState" => %{
        "P1" => if(p1, do: Atom.to_string(p1.state), else: "none"),
        "P2" => if(p2, do: Atom.to_string(p2.state), else: "none")
      },
      "projCreator" => %{
        "P1" => key_label(p1 && p1.created_by_key, k1_token, k2_token),
        "P2" => key_label(p2 && p2.created_by_key, k1_token, k2_token)
      },
      "projHolder" => %{
        "P1" => key_label(p1 && p1.key, k1_token, k2_token),
        "P2" => key_label(p2 && p2.key, k1_token, k2_token)
      },
      "archivedCount" => %{
        "K1" => count_archived(fleet_id, k1_token),
        "K2" => count_archived(fleet_id, k2_token)
      }
    }
  end

  defp key_label(nil, _k1, _k2), do: "none"
  defp key_label(token, k1, _k2) when token == k1, do: "K1"
  defp key_label(token, _k1, k2) when token == k2, do: "K2"

  defp extract_error_struct(%{__struct__: mod} = err, mod), do: err

  defp extract_error_struct(%{errors: errors}, mod) when is_list(errors) do
    Enum.find_value(errors, &extract_error_struct(&1, mod))
  end

  defp extract_error_struct(_other, _mod), do: nil
end
