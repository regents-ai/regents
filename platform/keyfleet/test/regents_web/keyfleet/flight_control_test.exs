defmodule RegentsWeb.Keyfleet.FlightControlTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]
  import Plug.Conn
  import Plug.Test

  alias Regents.Account.Actors.{Agent, Human}
  alias Regents.Keyfleet.{Fleets, Flight}
  alias Regents.Keyfleet.Flight.{LeaseReaper, WaitBroker}
  alias RegentsWeb.{Endpoint, McpConnectors}
  alias RegentsWeb.Keyfleet.{AgentFlightController, AgentTools, PersonalFleetsLive, WorkspaceLive}
  alias RegentsWeb.Keyfleet.AgentTools.Flight.Answer, as: FlightAnswer
  alias RegentsWeb.Keyfleet.Plugs.AgentRequest
  alias RegentsWeb.Live.Session

  @owner_privy_did "did:privy:flight-control-owner"
  @outsider_privy_did "did:privy:flight-control-outsider"
  @owner_wallet "0x9999999999999999999999999999999999999999"
  @outsider_wallet_human "0x8888888888888888888888888888888888888888"
  @agent_a_wallet "0xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  @agent_b_wallet "0xbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
  @outsider_wallet "0xcccccccccccccccccccccccccccccccccccccccc"

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)
    started_repo? = ensure_test_repo!()
    started_pubsub? = ensure_pubsub!()
    started_wait_broker? = ensure_wait_broker!()
    started_reaper? = ensure_lease_reaper!()
    started_limiter? = ensure_rate_limiter!()
    started_endpoint? = ensure_endpoint!()

    on_exit(fn ->
      if started_endpoint?, do: stop_name(Endpoint)
      if started_limiter?, do: stop_name(Regents.RateLimiter)
      if started_reaper?, do: stop_genserver(LeaseReaper)
      if started_wait_broker?, do: stop_name(WaitBroker)
      if started_pubsub?, do: stop_name(Regents.PubSub)
      if started_repo?, do: stop_genserver(Regents.Repo)
    end)

    :ok
  end

  setup do
    owner_account = ensure_human_account!(@owner_privy_did, @owner_wallet, "Flight Owner")

    outsider_account =
      ensure_human_account!(@outsider_privy_did, @outsider_wallet_human, "Outsider")

    cleanup_personal_fleets(owner_account.id)
    cleanup_personal_fleets(outsider_account.id)

    on_exit(fn ->
      cleanup_personal_fleets(owner_account.id)
      cleanup_personal_fleets(outsider_account.id)

      Regents.Repo.query!(
        "DELETE FROM regent_agents.paired_agents WHERE privy_user_id IN ($1, $2)",
        [@owner_privy_did, @outsider_privy_did]
      )

      Regents.Repo.query!(
        "DELETE FROM regent_agents.pairing_codes WHERE privy_user_id IN ($1, $2)",
        [@owner_privy_did, @outsider_privy_did]
      )
    end)

    owner = Human.for_account(owner_account)
    outsider = Human.for_account(outsider_account)

    agent_a = ensure_paired_agent!(@owner_privy_did, @agent_a_wallet, "Researcher-A")
    agent_b = ensure_paired_agent!(@owner_privy_did, @agent_b_wallet, "Verifier-B")
    outsider_agent = ensure_paired_agent!(@outsider_privy_did, @outsider_wallet, "Outsider-C")

    {:ok, fleet} =
      Fleets.create_personal_fleet(
        %{
          name: "Flight Lab",
          slug: "flight-lab-test",
          description: "Private multi-agent flight lab"
        },
        actor: owner
      )

    {:ok,
     fleet: fleet,
     owner_account: owner_account,
     owner: owner,
     outsider: outsider,
     agent_a: agent_a,
     agent_b: agent_b,
     outsider_agent: outsider_agent}
  end

  describe "Personal Fleet ui_mode (Standard vs Developer mode)" do
    test "defaults to :standard, toggles cleanly for owner, and rejects outsiders", %{
      fleet: fleet,
      owner: owner,
      outsider: outsider
    } do
      assert fleet.ui_mode == :standard

      {:ok, dev_fleet} =
        Fleets.set_fleet_ui_mode(fleet, %{ui_mode: :developer}, actor: owner)

      assert dev_fleet.ui_mode == :developer

      {:ok, std_fleet} =
        Fleets.set_fleet_ui_mode(dev_fleet, %{ui_mode: :standard}, actor: owner)

      assert std_fleet.ui_mode == :standard

      assert {:error, %Ash.Error.Forbidden{}} =
               Fleets.set_fleet_ui_mode(std_fleet, %{ui_mode: :developer}, actor: outsider)
    end
  end

  describe "Flight Control engine: Board leases, dependencies, dead ends, tripwires, 403 self_review & WaitBroker" do
    test "enforces atomic leases, dependency gates, dead-end injection, 403 self_review, and WaitBroker wakeup",
         %{fleet: fleet, owner: owner, agent_a: agent_a, agent_b: agent_b} do
      # 1. Spawn work unit A and dependent work unit B
      {:ok, unit_a} =
        Flight.spawn_unit(
          %{
            fleet_id: fleet.id,
            title: "Optimize Metal KV stride",
            mode: :build,
            scale: :durable
          },
          actor: agent_a
        )

      {:ok, unit_b} =
        Flight.spawn_unit(
          %{
            fleet_id: fleet.id,
            title: "Run end-to-end throughput verification",
            mode: :verify,
            scale: :durable,
            depends_on_ids: [unit_a.id]
          },
          actor: agent_b
        )

      # Dependency gate: B cannot be claimed until A is :shipped
      assert {:error, %Flight.Errors.DependenciesUnmetError{pending_ids: pending}} =
               Flight.claim_with_context(unit_b, %{ttl_seconds: 300}, actor: agent_b)

      assert pending == [unit_a.id]

      # 2. Record a dead end so sibling claims automatically receive it
      {:ok, failed_probe} =
        Flight.spawn_unit(
          %{fleet_id: fleet.id, title: "Naive RMSNorm+RoPE fusion", mode: :probe},
          actor: agent_a
        )

      {:ok, _dead_end} =
        Flight.mark_work_unit_dead_end(
          failed_probe,
          %{dead_end_reason: "Regressed decode -3.2% due to M3 register spills."},
          actor: agent_a
        )

      # 3. Agent A atomically claims unit A and receives the dead end automatically
      {:ok, claim_ctx} =
        Flight.claim_with_context(unit_a, %{ttl_seconds: 300, current_step: "editing kernel"},
          actor: agent_a
        )

      assert claim_ctx.work_unit.stage == :execute
      assert claim_ctx.work_unit.lease_holder_id == "agent:#{@agent_a_wallet}"
      assert Enum.any?(claim_ctx.dead_ends, &(&1.id == failed_probe.id))

      # Concurrent claim by Agent B is rejected (Board-style atomic lease)
      assert {:error, %Ash.Error.Invalid{}} =
               Flight.claim_with_context(claim_ctx.work_unit, %{ttl_seconds: 300}, actor: agent_b)

      # 4. Stuck-loop tripwire: hitting retry_count >= 3 automatically opens a :tripwire DecisionRequest
      {:ok, hb} =
        Flight.heartbeat(
          claim_ctx.work_unit,
          %{current_step: "retry #3", retry_delta: 3, cost_delta_micro_usdc: 120_000},
          actor: agent_a
        )

      assert hb.work_unit.retry_count == 3
      assert hb.work_unit.estimated_cost_micro_usdc == 120_000
      assert hb.tripwire_decision != nil
      assert hb.tripwire_decision.kind == :tripwire

      # 5. Live human steer note arrives on unit
      {:ok, steered} =
        Flight.steer_unit(hb.work_unit, "Use 128-byte aligned stride.", actor: owner)

      assert length(steered.steer_notes) == 1

      # 6. Lease expiry + LeaseReaper sweep releases stale lease
      past = DateTime.add(DateTime.utc_now(), -60, :second)

      Regents.Repo.query!(
        "UPDATE keyfleet_app.flight_work_units SET lease_expires_at = $1 WHERE id = $2",
        [past, Ecto.UUID.dump!(steered.id)]
      )

      assert %{reaped_leases: reaped} = LeaseReaper.sweep_now()
      assert reaped >= 1

      {:ok, reaped_unit} = Flight.get_work_unit(fleet.id, steered.id, actor: owner)
      assert is_nil(reaped_unit.lease_holder_id)

      # Agent A re-claims and submits completed work -> enters :review
      {:ok, %{work_unit: reclaimed}} =
        Flight.claim_with_context(reaped_unit, %{ttl_seconds: 300}, actor: agent_a)

      {:ok, %{work_unit: submitted}} =
        Flight.submit_work(
          reclaimed,
          %{verification_receipt: %{"tests_passed" => true, "tok_per_s" => "+14%"}},
          actor: agent_a
        )

      assert submitted.stage == :review

      # 7. Independent peer verification: Author Agent A gets 403 self_review even inside same Personal Fleet!
      assert {:error, %Ash.Error.Forbidden{errors: [%Flight.Errors.SelfReviewError{}]} = self_err} =
               Flight.review_work(submitted, "approved", %{}, actor: agent_a)

      assert Exception.message(self_err) =~
               "Independent peer verification requires a different agent identity"

      # Sibling Agent B (different wallet, same Personal Fleet!) succeeds -> enters :approve + opens :ship_approval
      {:ok, %{work_unit: reviewed, decision: ship_decision}} =
        Flight.review_work(submitted, "approved", %{}, actor: agent_b)

      assert reviewed.stage == :approve
      assert reviewed.reviewer_actor_id == "agent:#{@agent_b_wallet}"
      assert ship_decision != nil
      assert ship_decision.kind == :ship_approval

      # 8. Zero-polling OTP WaitBroker wakes immediately when human answers Decision Queue
      waiter =
        Task.async(fn ->
          WaitBroker.wait(fleet.id, ship_decision.id, 5_000)
        end)

      # Give the spawned task a brief moment to register in WaitBroker Registry
      Process.sleep(30)

      {:ok, %{decision: answered, work_unit: shipped}} =
        Flight.answer_and_apply(
          ship_decision,
          %{chosen_option_id: "approve", steer_note: "Ship it cleanly."},
          actor: owner
        )

      assert answered.state == :answered
      assert shipped.stage == :shipped

      assert {:ok, %{event: "decision.answered", chosen_option_id: "approve"}} =
               Task.await(waiter, 2_000)

      # 9. Dependency unlocked: Agent B can now claim unit B!
      {:ok, %{work_unit: claimed_b}} =
        Flight.claim_with_context(unit_b, %{ttl_seconds: 300}, actor: agent_b)

      assert claimed_b.stage == :execute
    end
  end

  describe "REST API, MCP tools, zero-latency hooks, Vercel Board & Block Buzz bridges, and anti-oracle isolation" do
    test "executes full REST + Board + Buzz + Hook + PR bundle lifecycle and blocks outsiders with 404 fleet_unknown",
         %{
           fleet: fleet,
           owner: owner,
           agent_a: agent_a,
           agent_b: agent_b,
           outsider_agent: outsider
         } do
      # MCP tool registration & descriptions
      flight_tools =
        AgentTools
        |> AshAi.Info.tools()
        |> Enum.filter(&String.starts_with?(Atom.to_string(&1.name), "keyfleet_flight_"))

      assert length(flight_tools) == 11
      assert Enum.all?(flight_tools, &(is_binary(&1.description) and &1.description != ""))
      assert McpConnectors.auth_required_tool?(:workspace, "keyfleet_flight_radar")
      assert McpConnectors.auth_required_tool?(:workspace, "keyfleet_flight_fanout")
      assert McpConnectors.auth_required_tool?(:keyfleet, "keyfleet_flight_claim")

      # 0. AgentRequest plug admits Flight Control, Board, and Buzz POST routes
      for {path, body} <- [
            {"/api/v1/keyfleet/agent/fleets/#{fleet.id}/flight/units", %{"title" => "Unit"}},
            {"/api/v1/keyfleet/agent/fleets/#{fleet.id}/flight/hooks",
             %{"harness" => "claude-code"}},
            {"/api/v1/keyfleet/agent/fleets/#{fleet.id}/bridges/board/threads",
             %{"title" => "Thread"}},
            {"/api/v1/keyfleet/agent/fleets/#{fleet.id}/bridges/buzz/events", %{"kind" => 30_400}}
          ] do
        assert :ok == AgentRequest.check_body(path, body)
      end

      # 1. Zero-latency async hook auto-spawns ephemeral unit and returns pending steer_notes
      hook_conn =
        controller_call(
          :hook,
          %{
            "fleet_id" => fleet.id,
            "harness" => "claude-code",
            "event" => "PostToolUse",
            "tool_name" => "Edit",
            "step" => "PostToolUse: Edit"
          },
          agent_a
        )

      assert hook_conn.status == 200
      hook_body = Jason.decode!(hook_conn.resp_body)
      assert hook_body["work_unit"]["scale"] == "ephemeral"
      assert hook_body["steer_notes"] == []

      # Steer from owner -> returned on next async hook call
      {:ok, hook_unit} =
        Flight.get_work_unit(fleet.id, hook_body["work_unit"]["id"], actor: owner)

      {:ok, _} =
        Flight.steer_unit(hook_unit, "Skip Cloak proxy, keep 0ms direct calls.", actor: owner)

      hook_conn_2 =
        controller_call(
          :hook,
          %{
            "fleet_id" => fleet.id,
            "work_unit_id" => hook_unit.id,
            "harness" => "claude-code",
            "step" => "PostToolUse: Bash"
          },
          agent_a
        )

      assert hook_conn_2.status == 200
      hook_body_2 = Jason.decode!(hook_conn_2.resp_body)
      assert Enum.any?(hook_body_2["steer_notes"], &(&1["note"] =~ "0ms direct calls"))

      # 2. Vercel Board bridge: create thread -> list threads -> atomic claim -> reply
      board_create =
        controller_call(
          :board_post,
          %{"fleet_id" => fleet.id, "title" => "Board bridged benchmark task", "mode" => "probe"},
          agent_a
        )

      assert board_create.status == 201
      thread_id = Jason.decode!(board_create.resp_body)["thread"]["id"]

      board_list = controller_call(:board_threads, %{"fleet_id" => fleet.id}, agent_b)
      assert board_list.status == 200
      assert Enum.any?(Jason.decode!(board_list.resp_body)["threads"], &(&1["id"] == thread_id))

      board_claim =
        controller_call(
          :board_claim,
          %{"fleet_id" => fleet.id, "thread_id" => thread_id, "ttl_seconds" => 180},
          agent_a
        )

      assert board_claim.status == 200

      # Second agent gets 409 task_claimed on Board bridge too!
      board_claim_conflict =
        controller_call(
          :board_claim,
          %{"fleet_id" => fleet.id, "thread_id" => thread_id, "ttl_seconds" => 180},
          agent_b
        )

      assert board_claim_conflict.status == 409
      assert Jason.decode!(board_claim_conflict.resp_body)["error"]["code"] == "task_claimed"

      # 3. Block Buzz Nostr bridge: publish signed envelope -> list envelopes
      buzz_pub =
        controller_call(
          :buzz_publish,
          %{
            "fleet_id" => fleet.id,
            "kind" => 30_400,
            "event_type" => "agent.progress",
            "tags" => [["t", "keyfleet"], ["m", "probe"]],
            "content" => %{"status" => "Metal profiler attached"},
            "signature" => "0xsig_buzz_test"
          },
          agent_a
        )

      assert buzz_pub.status == 201
      buzz_env = Jason.decode!(buzz_pub.resp_body)["event"]
      assert is_binary(buzz_env["id"]) and byte_size(buzz_env["id"]) == 64
      assert buzz_env["sig"] == "0xsig_buzz_test"

      buzz_list = controller_call(:buzz_events, %{"fleet_id" => fleet.id}, agent_b)
      assert buzz_list.status == 200

      assert Enum.any?(
               Jason.decode!(buzz_list.resp_body)["events"],
               &(&1["id"] == buzz_env["id"])
             )

      # 4. GitHub PR Proof Bundle endpoint + MCP radar parity
      pr_conn =
        controller_call(
          :github_pr_bundle,
          %{"fleet_id" => fleet.id, "work_unit_id" => thread_id},
          agent_a
        )

      assert pr_conn.status == 200
      pr_body = Jason.decode!(pr_conn.resp_body)
      assert pr_body["markdown"] =~ "Board bridged benchmark task"
      assert pr_body["pr_body_markdown"] =~ "Keyfleet Flight Control"

      assert {:ok, %{status: 200, fleet_id: fleet_id_resp}} =
               FlightAnswer.mcp(:radar, %{fleet_id: fleet.id}, agent_a)

      assert fleet_id_resp == fleet.id

      # 5. Anti-oracle private fleet isolation: outsider gets 404 fleet_unknown across ALL endpoints
      for {action, params} <- [
            {:radar, %{"fleet_id" => fleet.id}},
            {:spawn, %{"fleet_id" => fleet.id, "title" => "Probe"}},
            {:hook, %{"fleet_id" => fleet.id, "harness" => "codex"}},
            {:board_threads, %{"fleet_id" => fleet.id}},
            {:buzz_events, %{"fleet_id" => fleet.id}}
          ] do
        conn = controller_call(action, params, outsider)
        assert conn.status == 404
        assert Jason.decode!(conn.resp_body)["error"]["code"] == "fleet_unknown"
      end
    end
  end

  describe "Standard Mode vs Developer Mode UI components" do
    test "WorkspaceLive.board renders calm Agent Inbox in Standard Mode and full Flight Control Radar in Developer Mode",
         %{fleet: fleet, agent_a: agent_a} do
      {:ok, unit} =
        Flight.spawn_unit(
          %{fleet_id: fleet.id, title: "Fix Stripe webhook race", mode: :build, scale: :durable},
          actor: agent_a
        )

      {:ok, %{work_unit: claimed}} =
        Flight.claim_with_context(unit, %{ttl_seconds: 300}, actor: agent_a)

      {:ok, _hb} =
        Flight.heartbeat(claimed, %{current_step: "retry #3", retry_delta: 3}, actor: agent_a)

      {:ok, snap} = Flight.radar(fleet.id, actor: agent_a, include_ephemeral: true)

      base_board = %{
        fleet_id: fleet.id,
        fleet_name: fleet.name,
        ui_mode: :standard,
        personal_owner?: true,
        open_decisions_count: snap.counts.open_decisions,
        place: :flight,
        project: nil,
        active?: true,
        projects: [],
        you: nil,
        ready?: true,
        flight: snap
      }

      # Standard Mode lens
      std_html = render_component(&WorkspaceLive.board/1, board: base_board)
      assert std_html =~ "Agent Inbox"
      assert std_html =~ "Needs your input"
      assert std_html =~ "What your agents are working on"
      assert std_html =~ "Fix Stripe webhook race"
      refute std_html =~ "kf-radar-table"
      refute std_html =~ "Board · Buzz · SSE · Zero-latency hooks"

      # Developer Mode lens
      dev_html =
        render_component(&WorkspaceLive.board/1, board: %{base_board | ui_mode: :developer})

      assert dev_html =~ "Flight Control"
      assert dev_html =~ "Decision Queue"
      assert dev_html =~ "Fleet Radar"
      assert dev_html =~ "kf-radar-table"
      assert dev_html =~ "3x"
      assert dev_html =~ "Dead-end memory (auto-injected on claim)"
      assert dev_html =~ "Board · Buzz · SSE · Zero-latency hooks"
    end

    test "PersonalFleetsLive renders Standard | Developer mode toggle and direct Inbox / Flight Control links",
         %{fleet: fleet, owner_account: owner_account} do
      account = %{
        id: owner_account.id,
        privy_user_id: @owner_privy_did,
        wallet_address: nil,
        wallet_addresses: []
      }

      row = %{
        id: fleet.id,
        name: fleet.name,
        slug: fleet.slug,
        path: "/keyfleet/personal/#{fleet.slug}",
        description: fleet.description,
        ui_mode: :developer,
        open_decisions_count: 2,
        quotas: %{
          code_repos_used: 0,
          code_repos_limit: 3,
          notebook_spaces_used: 0,
          notebook_spaces_limit: 3,
          notebook_runs_limit_per_day: 25
        }
      }

      html =
        render_component(&PersonalFleetsLive.render/1, %{
          account_control: Session.account_control(%{}),
          access_context: %{principal: {:human, account}},
          account: account,
          fleets: [row],
          paired_agents: [],
          playbook_fleet_id: fleet.id,
          seeded_sprints: %{},
          seeding_fleet_id: nil,
          form_name: "",
          form_slug: "",
          form_description: "",
          form_ui_mode: "standard",
          form_error: nil,
          status_notice: nil
        })

      assert html =~ "Flight Control"
      assert html =~ "2 waiting"
      assert html =~ "personal-mode-#{fleet.id}-developer"
      assert html =~ "Developer mode: zero-latency hooks, Board/Buzz bridges"
      assert html =~ "kf top --fleet #{fleet.id}"
    end
  end

  describe "Phases 4-6: Fan-out, gates, NIP-01, SSE & DAG UI" do
    test "spawns fan-out with barrier, updates gates, syncs graph, serves channels & DAG UI",
         %{fleet: fleet, owner: owner, agent_a: agent_a, agent_b: agent_b} do
      # 1. Swarm fan-out via controller + MCP
      fanout_conn =
        controller_call(
          :fanout,
          %{
            "fleet_id" => fleet.id,
            "template" => "anti_basin_4lens",
            "title" => "Cut Inkling2 Metal decode latency"
          },
          agent_a
        )

      assert fanout_conn.status == 201
      fanout = Jason.decode!(fanout_conn.resp_body)
      assert fanout["parent"]["title"] == "Cut Inkling2 Metal decode latency"
      assert length(fanout["branches"]) == 4
      assert length(fanout["verifier"]["depends_on_ids"]) == 4

      # Verifier barrier cannot be claimed until all 4 branches ship
      verifier_claim =
        controller_call(
          :claim,
          %{"fleet_id" => fleet.id, "work_unit_id" => fanout["verifier"]["id"]},
          agent_b
        )

      assert verifier_claim.status == 409
      assert Jason.decode!(verifier_claim.resp_body)["error"]["code"] == "dependencies_unmet"

      # 2. Live gate policy update sanitizes valid keys/values
      first_branch_id = hd(fanout["branches"])["id"]

      gate_conn =
        controller_call(
          :gate_policy,
          %{
            "fleet_id" => fleet.id,
            "work_unit_id" => first_branch_id,
            "gate_policy" => %{"ship" => "auto", "review" => "peer_gate", "bogus" => "evil"}
          },
          agent_a
        )

      assert gate_conn.status == 200
      updated_policy = Jason.decode!(gate_conn.resp_body)["work_unit"]["gate_policy"]
      assert updated_policy["ship"] == "auto"
      assert updated_policy["review"] == "peer_gate"
      refute Map.has_key?(updated_policy, "bogus")

      # 3. ActiveGraph bi-directional sync degrades cleanly when graph listener is offline
      sync_conn =
        controller_call(
          :sync_graph,
          %{"fleet_id" => fleet.id, "work_unit_id" => first_branch_id},
          agent_a
        )

      assert sync_conn.status == 200
      sync_body = Jason.decode!(sync_conn.resp_body)
      assert sync_body["fleet_id"] == fleet.id

      # 4. Vercel Board channels discovery rollup
      channels_conn = controller_call(:board_channels, %{"fleet_id" => fleet.id}, agent_a)
      assert channels_conn.status == 200
      [general_channel] = Jason.decode!(channels_conn.resp_body)["channels"]
      assert general_channel["channel"] == "general"
      assert general_channel["total"] == 6

      # 5. Canonical Nostr NIP-01 SHA-256 event digest verification
      buzz_conn = controller_call(:buzz_events, %{"fleet_id" => fleet.id}, agent_a)
      assert buzz_conn.status == 200
      [latest_ev | _] = Jason.decode!(buzz_conn.resp_body)["events"]

      expected_nip01 =
        Flight.Bridges.nip01_event_id(
          latest_ev["pubkey"],
          latest_ev["created_at"],
          latest_ev["kind"],
          latest_ev["tags"],
          latest_ev["content"]
        )

      assert latest_ev["nip01_id"] == expected_nip01
      assert byte_size(expected_nip01) == 64

      # 6. Developer Mode UI: Causal DAG view + Work Unit Inspector + Fan-Out launcher
      {:ok, snap} = Flight.radar(fleet.id, actor: owner, include_ephemeral: true)

      board = %{
        fleet_id: fleet.id,
        fleet_name: fleet.name,
        ui_mode: :developer,
        personal_owner?: true,
        open_decisions_count: snap.counts.open_decisions,
        place: :flight,
        project: nil,
        active?: true,
        projects: [],
        you: nil,
        ready?: true,
        flight: snap
      }

      dag_html =
        render_component(&WorkspaceLive.board/1,
          board: board,
          flight_view: "dag",
          flight_selected_unit_id: fanout["verifier"]["id"]
        )

      assert dag_html =~ "KeyfleetFlightKeys"
      assert dag_html =~ "kf-flight-telemetry"
      assert dag_html =~ "kf-causal-dag"
      assert dag_html =~ "Waits on:"
      assert dag_html =~ "kf-unit-inspector"
      assert dag_html =~ "Copy GitHub PR proof bundle"
      assert dag_html =~ "Gate contract (live autonomy dials)"
      assert dag_html =~ "Swarm fan-out launcher"

      # Standard Mode hides developer telemetry, DAG, inspector, and fan-out launcher
      std_html =
        render_component(&WorkspaceLive.board/1,
          board: %{board | ui_mode: :standard},
          flight_view: "dag",
          flight_selected_unit_id: fanout["verifier"]["id"]
        )

      refute std_html =~ "kf-flight-telemetry"
      refute std_html =~ "kf-causal-dag"
      refute std_html =~ "kf-unit-inspector"
      refute std_html =~ "kf-fanout-panel"
    end

    test "SSE /flight/stream pushes snapshot + live events and blocks outsiders with 404",
         %{fleet: fleet, agent_a: agent_a, agent_b: agent_b, outsider_agent: outsider} do
      # Outsider receives anti-oracle 404 fleet_unknown
      outsider_conn =
        conn(:get, "/api/v1/keyfleet/agent/fleets/#{fleet.id}/flight/stream")
        |> put_req_header("accept", "text/event-stream")
        |> assign(:actor, outsider)
        |> AgentFlightController.stream(%{"fleet_id" => fleet.id, "max_events" => "1"})

      assert outsider_conn.status == 404
      assert Jason.decode!(outsider_conn.resp_body)["error"]["code"] == "fleet_unknown"

      # Member receives 200 text/event-stream with initial snapshot + live BEAM PubSub push
      stream_task =
        Task.async(fn ->
          conn(:get, "/api/v1/keyfleet/agent/fleets/#{fleet.id}/flight/stream")
          |> put_req_header("accept", "text/event-stream")
          |> assign(:actor, agent_a)
          |> AgentFlightController.stream(%{"fleet_id" => fleet.id, "max_events" => "2"})
        end)

      Process.sleep(50)

      {:ok, _spawned} =
        Flight.spawn_unit(
          %{fleet_id: fleet.id, title: "Live SSE push check", mode: :probe},
          actor: agent_b
        )

      sse_conn = Task.await(stream_task, 5_000)
      assert sse_conn.status == 200
      assert get_resp_header(sse_conn, "content-type") |> hd() =~ "text/event-stream"
      assert sse_conn.resp_body =~ "event: snapshot"
      assert sse_conn.resp_body =~ "event: flight_changed"
    end
  end

  describe "Review findings R11, R12, and R15 regressions" do
    test "R11: dependency-blocked newest-first verifier does not starve runnable fanout branches",
         %{fleet: fleet, agent_a: agent_a} do
      {:ok, %{branches: branches, verifier: verifier}} =
        Flight.spawn_fanout(
          %{
            fleet_id: fleet.id,
            template: "pr_hardening",
            title: "Ship R11 fix"
          },
          actor: agent_a
        )

      # Radar sorts updated_at DESC, so the blocked verifier is first.
      {:ok, snap} = Flight.radar(fleet.id, actor: agent_a)
      assert hd(snap.work_units).id == verifier.id

      # Claimable list excludes the dependency-blocked verifier while keeping runnable branches.
      {:ok, claimable} = Flight.list_claimable_work_units(fleet.id, actor: agent_a)
      claimable_ids = Enum.map(claimable, & &1.id)
      refute verifier.id in claimable_ids

      for branch <- branches do
        assert branch.id in claimable_ids
      end

      # Claiming next runnable work succeeds on a runnable branch without stalling on the verifier.
      {:ok, %{work_unit: claimed}} =
        Flight.claim_next_work_unit(fleet.id, %{ttl_seconds: 120}, actor: agent_a, mode: :build)

      assert claimed.stage == :execute
      assert claimed.id != verifier.id
      assert claimed.id in Enum.map(branches, & &1.id)
    end

    test "R12: released, reaped, and expired execute-stage units are recoverable while active/review/terminal units are excluded",
         %{fleet: fleet, owner: owner, agent_a: agent_a, agent_b: agent_b} do
      # 1. Released execute unit
      {:ok, released_src} =
        Flight.spawn_unit(%{fleet_id: fleet.id, title: "Released exec unit", mode: :build},
          actor: agent_a
        )

      {:ok, %{work_unit: claimed_for_release}} =
        Flight.claim_with_context(released_src, %{ttl_seconds: 300}, actor: agent_a)

      {:ok, released} = Flight.release_work_unit(claimed_for_release, %{}, actor: agent_a)
      assert released.stage == :execute
      assert is_nil(released.lease_holder_id)

      # 2. Expired (unreaped) execute unit
      {:ok, expired_src} =
        Flight.spawn_unit(%{fleet_id: fleet.id, title: "Expired exec unit", mode: :build},
          actor: agent_a
        )

      {:ok, %{work_unit: claimed_for_expiry}} =
        Flight.claim_with_context(expired_src, %{ttl_seconds: 300}, actor: agent_a)

      past = DateTime.add(DateTime.utc_now(), -120, :second)

      Regents.Repo.query!(
        "UPDATE keyfleet_app.flight_work_units SET lease_expires_at = $1 WHERE id = $2",
        [past, Ecto.UUID.dump!(claimed_for_expiry.id)]
      )

      # 3. Active execute unit (must stay excluded)
      {:ok, active_src} =
        Flight.spawn_unit(%{fleet_id: fleet.id, title: "Active exec unit", mode: :build},
          actor: agent_a
        )

      {:ok, %{work_unit: active_exec}} =
        Flight.claim_with_context(active_src, %{ttl_seconds: 300}, actor: agent_a)

      # 4. Verification and terminal stages (must stay excluded AND reject claim)
      {:ok, review_src} =
        Flight.spawn_unit(%{fleet_id: fleet.id, title: "In review unit", mode: :build},
          actor: agent_a
        )

      {:ok, %{work_unit: in_review}} =
        Flight.submit_work(review_src, %{verification_receipt: %{"tests_passed" => true}},
          actor: agent_a
        )

      assert in_review.stage == :review

      {:ok, shipped_src} =
        Flight.spawn_unit(%{fleet_id: fleet.id, title: "Shipped unit", mode: :build},
          actor: agent_a
        )

      {:ok, shipped} = Flight.approve_ship_work_unit(shipped_src, %{}, actor: owner)
      assert shipped.stage == :shipped

      {:ok, dead_src} =
        Flight.spawn_unit(%{fleet_id: fleet.id, title: "Dead end unit", mode: :build},
          actor: agent_a
        )

      {:ok, dead_end} =
        Flight.mark_work_unit_dead_end(dead_src, %{dead_end_reason: "Regressed"}, actor: agent_a)

      {:ok, claimable} = Flight.list_claimable_work_units(fleet.id, actor: agent_b)
      claimable_ids = Enum.map(claimable, & &1.id)

      assert released.id in claimable_ids
      assert claimed_for_expiry.id in claimable_ids
      refute active_exec.id in claimable_ids
      refute in_review.id in claimable_ids
      refute shipped.id in claimable_ids
      refute dead_end.id in claimable_ids

      # Agent B cleanly reclaims BOTH the released execute unit and the expired execute unit.
      {:ok, %{work_unit: reclaimed_released}} =
        Flight.claim_with_context(released, %{ttl_seconds: 180}, actor: agent_b)

      assert reclaimed_released.stage == :execute
      assert reclaimed_released.lease_holder_id == "agent:#{@agent_b_wallet}"

      {:ok, expired_reloaded} =
        Flight.get_work_unit(fleet.id, claimed_for_expiry.id, actor: agent_b)

      {:ok, %{work_unit: reclaimed_expired}} =
        Flight.claim_with_context(expired_reloaded, %{ttl_seconds: 180}, actor: agent_b)

      assert reclaimed_expired.stage == :execute
      assert reclaimed_expired.lease_holder_id == "agent:#{@agent_b_wallet}"

      # Claiming verification or terminal units is rejected by the WorkUnit state machine.
      assert {:error, %Ash.Error.Invalid{}} =
               Flight.claim_with_context(in_review, %{ttl_seconds: 180}, actor: agent_b)

      assert {:error, %Ash.Error.Invalid{}} =
               Flight.claim_with_context(shipped, %{ttl_seconds: 180}, actor: agent_b)

      assert {:error, %Ash.Error.Invalid{}} =
               Flight.claim_with_context(dead_end, %{ttl_seconds: 180}, actor: agent_b)
    end

    test "R15: consecutive hooks with same external_ref reuse one open unit while explicit work_unit_id takes precedence",
         %{fleet: fleet, owner: owner, agent_a: agent_a} do
      # First hook call without work_unit_id spawns an ephemeral unit tagged with external_ref.
      conn_1 =
        controller_call(
          :hook,
          %{
            "fleet_id" => fleet.id,
            "harness" => "claude-code",
            "event" => "PostToolUse",
            "tool_name" => "Read",
            "step" => "PostToolUse: Read",
            "external_ref" => "claude-session-r15",
            "cost_delta_micro_usdc" => 10_000
          },
          agent_a
        )

      assert conn_1.status == 200
      body_1 = Jason.decode!(conn_1.resp_body)
      unit_id = body_1["work_unit_id"]
      assert is_binary(unit_id)

      # Owner leaves a live steer note on that session's work unit.
      {:ok, unit_1} = Flight.get_work_unit(fleet.id, unit_id, actor: owner)
      {:ok, _} = Flight.steer_unit(unit_1, "Keep tests deterministic.", actor: owner)

      # Second consecutive hook call omits work_unit_id and sends only the same external_ref.
      conn_2 =
        controller_call(
          :hook,
          %{
            "fleet_id" => fleet.id,
            "harness" => "claude-code",
            "event" => "PostToolUse",
            "tool_name" => "Bash",
            "step" => "PostToolUse: Bash",
            "external_ref" => "claude-session-r15",
            "retry_delta" => 1,
            "cost_delta_micro_usdc" => 25_000
          },
          agent_a
        )

      assert conn_2.status == 200
      body_2 = Jason.decode!(conn_2.resp_body)
      assert body_2["work_unit_id"] == unit_id
      assert body_2["work_unit"]["current_step"] == "PostToolUse: Bash"
      assert body_2["work_unit"]["retry_count"] == 1
      assert body_2["work_unit"]["estimated_cost_micro_usdc"] == 35_000
      assert Enum.any?(body_2["steer_notes"], &(&1["note"] =~ "Keep tests deterministic."))

      # Explicit work_unit_id (e.g., KF_WORK_UNIT_ID) takes precedence over matching external_ref.
      {:ok, explicit_unit} =
        Flight.spawn_unit(%{fleet_id: fleet.id, title: "Explicit target unit", mode: :build},
          actor: agent_a
        )

      conn_3 =
        controller_call(
          :hook,
          %{
            "fleet_id" => fleet.id,
            "work_unit_id" => explicit_unit.id,
            "harness" => "claude-code",
            "step" => "PostToolUse: Edit",
            "external_ref" => "claude-session-r15"
          },
          agent_a
        )

      assert conn_3.status == 200
      body_3 = Jason.decode!(conn_3.resp_body)
      assert body_3["work_unit_id"] == explicit_unit.id

      # Once the original session unit is closed (:shipped), a subsequent hook starts a fresh unit.
      {:ok, unit_1_fresh} = Flight.get_work_unit(fleet.id, unit_id, actor: owner)
      {:ok, _shipped} = Flight.approve_ship_work_unit(unit_1_fresh, %{}, actor: owner)

      # Also ship explicit_unit so no open unit holds external_ref "claude-session-r15".
      {:ok, explicit_fresh} = Flight.get_work_unit(fleet.id, explicit_unit.id, actor: owner)
      {:ok, _shipped_2} = Flight.approve_ship_work_unit(explicit_fresh, %{}, actor: owner)

      conn_4 =
        controller_call(
          :hook,
          %{
            "fleet_id" => fleet.id,
            "harness" => "claude-code",
            "step" => "PostToolUse: Grep",
            "external_ref" => "claude-session-r15"
          },
          agent_a
        )

      assert conn_4.status == 200
      body_4 = Jason.decode!(conn_4.resp_body)
      refute body_4["work_unit_id"] in [unit_id, explicit_unit.id]
    end
  end

  # --- Helpers ---

  defp ensure_human_account!(privy_did, wallet, display_name) do
    now = NaiveDateTime.utc_now() |> NaiveDateTime.truncate(:second)

    Regents.Repo.query!(
      """
      INSERT INTO regent_names.platform_human_users
        (privy_user_id, wallet_address, wallet_addresses, display_name, created_at, updated_at)
      VALUES ($1, $2, ARRAY[$2]::varchar[], $3, $4, $4)
      ON CONFLICT (privy_user_id) DO UPDATE
        SET wallet_address = EXCLUDED.wallet_address,
            wallet_addresses = EXCLUDED.wallet_addresses,
            updated_at = EXCLUDED.updated_at
      """,
      [privy_did, wallet, display_name, now]
    )

    {:ok, account} =
      Regents.Account.Accounts.get_by_privy_did(privy_did,
        actor: %Regents.Account.Actors.System{}
      )

    account
  end

  defp ensure_paired_agent!(privy_did, wallet, name) do
    Regents.Repo.query!("DELETE FROM regent_agents.paired_agents WHERE wallet = $1", [wallet])
    person = %RegentAgents.Person{privy_user_id: privy_did}
    {:ok, %{code: code}} = RegentAgents.issue_pairing_code(actor: person)

    {:ok, _paired} =
      RegentAgents.pair_agent(code, name, :claude_code,
        actor: %RegentAgents.Agent{wallet: wallet}
      )

    {:ok, %Agent{pairing: %Human{}} = agent} =
      Agent.with_pairing(%Agent{
        wallet_address: wallet,
        chain_id: 8453,
        verification_method: :eoa_recovery,
        audience: "regents"
      })

    agent
  end

  defp controller_call(action, params, actor) do
    conn(:post, "/flight-test")
    |> put_req_header("accept", "application/json")
    |> assign(:actor, actor)
    |> then(&apply(AgentFlightController, action, [&1, params]))
  end

  defp ensure_test_repo! do
    if Process.whereis(Regents.Repo) do
      migrate_keyfleet!()
      false
    else
      db_name = Elixir.System.get_env("REGENTS_FLIGHT_TEST_DB", "regents_flight_control_test")
      user = Elixir.System.get_env("USER") || "postgres"

      repo_opts = [
        username: user,
        password: nil,
        hostname: "127.0.0.1",
        port: 5432,
        database: db_name,
        pool_size: 5
      ]

      case Ecto.Adapters.Postgres.storage_up(repo_opts) do
        :ok -> :ok
        {:error, :already_up} -> :ok
        {:error, reason} -> raise "failed to ensure test DB #{db_name}: #{inspect(reason)}"
      end

      Application.put_env(:regents, Regents.Repo, repo_opts)
      {:ok, _pid} = Regents.Repo.start_link(repo_opts)
      migrate_keyfleet!()
      true
    end
  end

  defp migrate_keyfleet! do
    Regents.Release.prepare_database!(Regents.Repo)
    Fleets.bootstrap_catalog!()
    :ok
  end

  defp cleanup_personal_fleets(owner_account_id) do
    for table <- ~w(flight_relay_events flight_decisions flight_work_units rooms projects) do
      Regents.Repo.query!(
        "DELETE FROM keyfleet_app.#{table} WHERE fleet_id IN (SELECT id FROM keyfleet_app.fleets WHERE kind = 'personal' AND owner_human_account_id = $1)",
        [owner_account_id]
      )
    end

    Regents.Repo.query!(
      "DELETE FROM keyfleet_app.fleets WHERE kind = 'personal' AND owner_human_account_id = $1",
      [owner_account_id]
    )

    :ok
  end

  defp ensure_pubsub! do
    if Process.whereis(Regents.PubSub) do
      false
    else
      {:ok, _} =
        Supervisor.start_link([{Phoenix.PubSub, name: Regents.PubSub}], strategy: :one_for_one)

      true
    end
  end

  defp ensure_wait_broker! do
    if Process.whereis(WaitBroker) do
      false
    else
      {:ok, _} = Supervisor.start_link([WaitBroker], strategy: :one_for_one)
      true
    end
  end

  defp ensure_lease_reaper! do
    if Process.whereis(LeaseReaper) do
      false
    else
      {:ok, _} = LeaseReaper.start_link([])
      true
    end
  end

  defp ensure_rate_limiter! do
    if Process.whereis(Regents.RateLimiter) do
      false
    else
      {:ok, _} = Supervisor.start_link([Regents.RateLimiter], strategy: :one_for_one)
      true
    end
  end

  defp ensure_endpoint! do
    if Process.whereis(Endpoint) do
      false
    else
      {:ok, _} = Supervisor.start_link([{Endpoint, server: false}], strategy: :one_for_one)
      true
    end
  end

  defp stop_name(name) do
    if pid = Process.whereis(name) do
      try do
        Supervisor.stop(pid)
      catch
        :exit, _ -> :ok
      end
    end
  end

  defp stop_genserver(name) do
    if pid = Process.whereis(name) do
      try do
        GenServer.stop(pid)
      catch
        :exit, _ -> :ok
      end
    end
  end
end
