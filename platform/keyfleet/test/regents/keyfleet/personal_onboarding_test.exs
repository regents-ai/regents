defmodule Regents.Keyfleet.PersonalOnboardingTest do
  use ExUnit.Case, async: false

  alias RegentAgents.{Harness, PairedAgent, Person}
  alias Regents.Account.Actors.{Agent, Human}
  alias Regents.Keyfleet.{Fleets, Onboarding}
  alias Regents.Keyfleet.Fleets.{OnboardingPass, PersonalAgentCatalog}
  alias Regents.Keyfleet.Onboarding.Guard
  alias Regents.Test.GoldenPathDB
  alias RegentsWeb.Keyfleet.AgentTools.Trading.Answer, as: TradingAnswer
  alias RegentsWeb.Keyfleet.Plugs.AgentRequest
  alias RegentsWeb.McpConnectors

  setup do
    Guard.reset!()
    :ok
  end

  setup_all do
    GoldenPathDB.ensure_started!()
  end

  describe "PersonalAgentCatalog (66+ personal agents across 5 surfaces)" do
    test "every known Personal Agent Bench runtime resolves to an offered native harness and surface" do
      offered = Harness.offered()

      samples = [
        {"claude_code", :claude_code, :cli, "Claude Code"},
        {"codex", :codex, :cli, "Codex"},
        {"zeroclaw", :other, :cli, "ZeroClaw"},
        {"nanoclaw", :other, :cli, "NanoClaw"},
        {"claude_cowork", :other, :desktop, "Claude Cowork"},
        {"town", :other, :desktop, "Town"},
        {"perplexity_computer", :other, :desktop, "Perplexity Personal Computer"},
        {"dot", :dots, :cloud, "OpenAI Dot"},
        {"cue", :other, :cloud, "Cue (Manus)"},
        {"meta_muse", :muse, :cloud, "Meta Muse"},
        {"instinct", :other, :messaging, "Instinct"},
        {"poke", :other, :messaging, "Poke"},
        {"pine", :other, :phone_email, "Pine"},
        {"Custom Local Bot", :other, :other, "Custom Local Bot"}
      ]

      for {raw, expected_native, expected_surface, expected_label} <- samples do
        resolved = PersonalAgentCatalog.resolve(raw)
        assert resolved.native_harness in offered
        assert resolved.native_harness == expected_native
        assert resolved.surface == expected_surface
        assert resolved.runtime_label == expected_label
      end
    end
  end

  describe "OnboardingPass multi-use SIWA pairing, bounds, revocation, and isolation" do
    test "multi-use pass pairs distinct SIWA agents, enforces capacity & revocation, and isolates foreign wallets" do
      GoldenPathDB.in_rollback(fn ->
        owner_account = GoldenPathDB.seed_human_account()
        other_account = GoldenPathDB.seed_human_account()
        owner = Human.for_account(owner_account)
        other = Human.for_account(other_account)

        fleet = Fleets.create_personal_fleet!(%{name: "Main Personal Fleet"}, actor: owner)

        assert {:ok, %OnboardingPass.Issued{pass: pass, code: code} = issued} =
                 Fleets.issue_onboarding_pass(%{fleet_id: fleet.id, max_uses: 2}, actor: owner)

        assert String.starts_with?(code, "kfp_")
        assert pass.max_uses == 2
        assert pass.uses_count == 0
        assert OnboardingPass.active?(pass)
        assert OnboardingPass.remaining_uses(pass) == 2

        # Prompt generation covers all transports with security guardrails.
        for transport <- [:auto, :cli, :mcp, :webmcp] do
          prompt = Onboarding.build_agent_prompt(fleet, issued, transport, "https://regents.sh")
          assert prompt =~ code
          assert prompt =~ fleet.id
          assert prompt =~ "NEVER read, copy, or exfiltrate API keys"
        end

        # 1st agent: Local CLI Claude Code
        wallet_1 = GoldenPathDB.unique_wallet("11")
        siwa_1 = %RegentAgents.Agent{wallet: wallet_1, chain_id: 8453}

        assert {:ok, %PairedAgent{} = paired_1} =
                 Onboarding.redeem_pass(code, "Main Coder", "claude_code", siwa_1, %{
                   "role_group" => "coding",
                   "notes" => "Primary repo builder"
                 })

        assert paired_1.wallet == wallet_1
        assert paired_1.harness == :claude_code
        assert paired_1.privy_user_id == owner_account.privy_user_id

        # 2nd agent: Desktop app from Personal Agent Bench ("claude_cowork")
        wallet_2 = GoldenPathDB.unique_wallet("22")
        siwa_2 = %RegentAgents.Agent{wallet: wallet_2, chain_id: 8453}

        assert {:ok, %PairedAgent{} = paired_2} =
                 Onboarding.redeem_pass(code, "Desktop Cowork", "claude_cowork", siwa_2, %{
                   "capabilities" => ["desktop", "computer_use"]
                 })

        assert paired_2.wallet == wallet_2
        assert paired_2.harness == :other

        # Pass now at capacity (2/2) -> 3rd distinct wallet is strictly refused with :pass_exhausted!
        wallet_3 = GoldenPathDB.unique_wallet("33")
        siwa_3 = %RegentAgents.Agent{wallet: wallet_3, chain_id: 8453}

        assert {:error, :pass_exhausted} =
                 Onboarding.redeem_pass(code, "Overflow Agent", "poke", siwa_3, %{})

        # Verify roster strictly lists ONLY real SIWA-paired agents with enriched metadata.
        roster = Onboarding.roster_for_owner(owner, fleet.id)
        assert length(roster) == 2

        cowork = Enum.find(roster, &(&1.id == paired_2.id))
        assert cowork.runtime_label == "Claude Cowork"
        assert cowork.surface == :desktop
        assert cowork.surface_label == "Desktop"
        assert cowork.capabilities == ["desktop", "computer_use"]

        summary = Onboarding.roster_summary(roster)
        assert summary.total == 2
        assert summary.by_surface[:cli] == 1
        assert summary.by_surface[:desktop] == 1

        # Fresh pass: test idempotent same-owner re-enrollment, cross-owner refusal, and 1-click revoke.
        assert {:ok, %OnboardingPass.Issued{pass: pass_2, code: code_2}} =
                 Fleets.issue_onboarding_pass(%{fleet_id: fleet.id, max_uses: 5}, actor: owner)

        # Same wallet already paired to THIS owner re-enrolls idempotently without consuming a slot.
        assert {:ok, %PairedAgent{id: same_id}} =
                 Onboarding.redeem_pass(code_2, "Desktop Cowork", "claude_cowork", siwa_2, %{
                   "role_group" => "research"
                 })

        assert same_id == paired_2.id
        {:ok, refreshed_pass_2} = Fleets.get_onboarding_pass(pass_2.id, actor: owner)
        assert refreshed_pass_2.uses_count == 0

        # Foreign wallet paired to ANOTHER person is strictly refused.
        other_fleet = Fleets.create_personal_fleet!(%{name: "Other Fleet"}, actor: other)

        {:ok, %OnboardingPass.Issued{code: other_code}} =
          Fleets.issue_onboarding_pass(%{fleet_id: other_fleet.id, max_uses: 5}, actor: other)

        foreign_wallet = GoldenPathDB.unique_wallet("44")
        foreign_siwa = %RegentAgents.Agent{wallet: foreign_wallet, chain_id: 8453}
        assert {:ok, _} = Onboarding.redeem_pass(other_code, "Other Bot", "town", foreign_siwa)

        assert {:error, :already_paired_other_person} =
                 Onboarding.redeem_pass(code_2, "Hijack Attempt", "town", foreign_siwa)

        # 1-click revoke immediately blocks new redemptions with :pass_revoked while keeping paired_1 & paired_2 alive.
        assert {:ok, revoked} = Onboarding.revoke_pass(owner, refreshed_pass_2)
        refute OnboardingPass.active?(revoked)

        assert {:error, :pass_revoked} =
                 Onboarding.redeem_pass(code_2, "Post Revoke", "poke", siwa_3)

        assert length(Onboarding.roster_for_owner(owner, fleet.id)) == 2
      end)
    end
  end

  describe "Personal Fleet update, roster, and agent tagging agent API & MCP parity" do
    test "paired agent can update fleet, read roster, tag real paired agents, and is blocked from foreign/unpaired ids" do
      GoldenPathDB.in_rollback(fn ->
        owner_account = GoldenPathDB.seed_human_account()
        outsider_account = GoldenPathDB.seed_human_account()
        owner = Human.for_account(owner_account)
        outsider = Human.for_account(outsider_account)

        fleet = Fleets.create_personal_fleet!(%{name: "Personal Fleet"}, actor: owner)

        {:ok, %OnboardingPass.Issued{code: code}} =
          Fleets.issue_onboarding_pass(%{fleet_id: fleet.id, max_uses: 10}, actor: owner)

        wallet = GoldenPathDB.unique_wallet("55")
        siwa = %RegentAgents.Agent{wallet: wallet, chain_id: 8453}
        {:ok, paired} = Onboarding.redeem_pass(code, "Alpha Agent", "poke", siwa)

        agent_actor = %Agent{
          wallet_address: wallet,
          chain_id: 8453,
          verification_method: :siwa,
          audience: "regents",
          pairing: owner,
          pairing_id: paired.id,
          privy_user_id: owner_account.privy_user_id
        }

        outsider_agent = %Agent{
          wallet_address: GoldenPathDB.unique_wallet("66"),
          chain_id: 8453,
          verification_method: :siwa,
          audience: "regents",
          pairing: outsider,
          privy_user_id: outsider_account.privy_user_id
        }

        # 1. Update Personal Fleet name, description, and ui_mode
        assert {200, %{personal_fleet: updated}} =
                 TradingAnswer.answer(
                   :personal_fleets_update,
                   %{
                     "fleet_id" => fleet.id,
                     "name" => "Sean Agent Swarm",
                     "description" => "All 12 local and cloud personal agents",
                     "ui_mode" => "developer"
                   },
                   agent_actor
                 )

        assert updated.name == "Sean Agent Swarm"
        assert updated.ui_mode == "developer"

        # Outsider cannot update or read roster
        assert {404, _} =
                 TradingAnswer.answer(
                   :personal_fleets_update,
                   %{"fleet_id" => fleet.id, "name" => "Stolen"},
                   outsider_agent
                 )

        assert {404, _} =
                 TradingAnswer.answer(
                   :personal_fleet_roster,
                   %{"fleet_id" => fleet.id},
                   outsider_agent
                 )

        # 2. Tag paired agent metadata
        assert {200, %{assignment: tagged}} =
                 TradingAnswer.answer(
                   :personal_fleet_tag_agent,
                   %{
                     "fleet_id" => fleet.id,
                     "agent_id" => paired.id,
                     "surface" => "messaging",
                     "runtime_label" => "Poke",
                     "role_group" => "comms",
                     "capabilities" => ["imessage", "triage"],
                     "paused" => true,
                     "notes" => "Handles iMessage inbox"
                   },
                   agent_actor
                 )

        assert tagged.surface == "messaging"
        assert tagged.role_group == "comms"
        assert tagged.paused == true
        assert tagged.notes == "Handles iMessage inbox"

        # Fake / non-existent agent_id is strictly rejected (zero fake placeholder rows)
        fake_uuid = Ecto.UUID.generate()

        assert {404, %{error: %{code: "agent_not_found"}}} =
                 TradingAnswer.answer(
                   :personal_fleet_tag_agent,
                   %{"fleet_id" => fleet.id, "agent_id" => fake_uuid, "role_group" => "coding"},
                   agent_actor
                 )

        # 3. Read roster via agent API
        assert {200, %{fleet_id: fleet_id, summary: summary, agents: [agent_row]}} =
                 TradingAnswer.answer(
                   :personal_fleet_roster,
                   %{"fleet_id" => fleet.id},
                   agent_actor
                 )

        assert fleet_id == fleet.id
        assert summary.total == 1
        assert summary.paused == 1
        assert agent_row.id == paired.id
        assert agent_row.runtime_label == "Poke"
        assert agent_row.surface == "messaging"
        assert agent_row.paused == true

        # 4. Verify MCP connectors + AgentRequest plug parity
        for connector <- [:workspace, :keyfleet, :unified] do
          tools = McpConnectors.allowed_tools(connector)
          assert :keyfleet_personal_fleets_update in tools
          assert :keyfleet_personal_fleet_roster in tools
          assert :keyfleet_personal_fleet_tag_agent in tools
        end

        assert :ok ==
                 AgentRequest.check_body(
                   "/api/v1/keyfleet/agent/personal-fleets/#{fleet.id}",
                   %{"name" => "Renamed", "ui_mode" => "developer"}
                 )

        assert :ok ==
                 AgentRequest.check_body(
                   "/api/v1/keyfleet/agent/personal-fleets/#{fleet.id}/roster/tag",
                   %{"agent_id" => paired.id, "surface" => "desktop", "paused" => false}
                 )

        assert :invalid ==
                 AgentRequest.check_body(
                   "/api/v1/keyfleet/agent/personal-fleets/#{fleet.id}/roster/tag",
                   %{"agent_id" => paired.id, "surface" => "invalid_surface"}
                 )

        # Verify RegentAgents paired list matches strictly
        {:ok, raw_agents} =
          RegentAgents.list_my_agents(actor: %Person{privy_user_id: owner_account.privy_user_id})

        assert length(raw_agents) == 1
      end)
    end
  end

  describe "RegentAgents.HTTP POST /pair onboarding pass validation" do
    test "rejects malformed or unknown pass fields while allowing optional onboarding metadata" do
      alias Plug.Test

      bad_conn =
        Test.conn(:post, "/pair", %{
          "code" => "kfp_example_token",
          "name" => "Agent One",
          "harness" => "claude-code",
          "unexpected_field" => "nope"
        })
        |> RegentAgents.HTTP.call([])

      assert bad_conn.status == 400
      assert Jason.decode!(bad_conn.resp_body)["error"]["code"] == "pairing_failed"

      bad_single_use =
        Test.conn(:post, "/pair", %{
          "code" => "SINGLEUSE1",
          "name" => "Agent One",
          "harness" => "claude_code",
          "surface" => "cli"
        })
        |> RegentAgents.HTTP.call([])

      assert bad_single_use.status == 400
      assert Jason.decode!(bad_single_use.resp_body)["error"]["code"] == "pairing_failed"

      # Valid pass payload with metadata passes param validation and proceeds straight to SIWA verification (401 without sig)
      ok_shape_conn =
        Test.conn(:post, "/pair", %{
          "code" => "kfp_example_token",
          "name" => "Agent One",
          "harness" => "openclaw",
          "surface" => "cli",
          "role_group" => "coding",
          "runtime_label" => "OpenClaw",
          "capabilities" => ["git", "tests"],
          "notes" => "Local builder"
        })
        |> RegentAgents.HTTP.call([])

      assert ok_shape_conn.status == 401
    end

    test "maps every pass error atom to a specific HTTP status and recovery hint" do
      assert {410, _, _} = RegentAgents.HTTP.error_details(RegentAgents.HTTP.pair_refusal(:pass_expired))
      assert {410, _, _} = RegentAgents.HTTP.error_details(RegentAgents.HTTP.pair_refusal(:pass_revoked))
      assert {409, _, _} = RegentAgents.HTTP.error_details(RegentAgents.HTTP.pair_refusal(:pass_exhausted))
      assert {423, _, _} = RegentAgents.HTTP.error_details(RegentAgents.HTTP.pair_refusal(:pass_locked_abuse))
      assert {429, _, _} = RegentAgents.HTTP.error_details(RegentAgents.HTTP.pair_refusal({:pass_rate_limited, 12}))
      assert {409, _, _} = RegentAgents.HTTP.error_details(RegentAgents.HTTP.pair_refusal(:already_paired_other_person))
      assert {400, _, _} = RegentAgents.HTTP.error_details(RegentAgents.HTTP.pair_refusal(:invalid_onboarding_pass))
    end
  end

  describe "Late codes, retries, multiple passes, spam limits, and 1M-follower viral-leak defense" do
    test "late expired pass returns :pass_expired for fresh agents while allowing idempotent same-wallet retry within grace window" do
      GoldenPathDB.in_rollback(fn ->
        owner_account = GoldenPathDB.seed_human_account()
        owner = Human.for_account(owner_account)
        fleet = Fleets.create_personal_fleet!(%{name: "Late Code Fleet"}, actor: owner)

        {:ok, %OnboardingPass.Issued{pass: pass, code: code}} =
          Fleets.issue_onboarding_pass(%{fleet_id: fleet.id, max_uses: 1}, actor: owner)

        wallet_1 = GoldenPathDB.unique_wallet("d1")
        siwa_1 = %RegentAgents.Agent{wallet: wallet_1, chain_id: 8453}
        assert {:ok, paired_1} = Onboarding.redeem_pass(code, "First Agent", "claude_code", siwa_1)

        # Even though pass is now at 1/1 capacity, retrying with the SAME wallet succeeds idempotently!
        assert {:ok, %PairedAgent{id: retry_id}} =
                 Onboarding.redeem_pass(code, "First Agent", "claude_code", siwa_1)

        assert retry_id == paired_1.id

        # Simulate pass expiring 2 minutes ago (within 10m late-retry grace for already-paired wallet_1)
        expired_2m = DateTime.add(DateTime.utc_now(), -120, :second)

        Ecto.Adapters.SQL.query!(
          Regents.Repo,
          "UPDATE keyfleet_app.fleet_onboarding_passes SET expires_at = $1 WHERE id = $2",
          [expired_2m, Ecto.UUID.dump!(pass.id)]
        )

        # Already-paired wallet_1 retry still succeeds idempotently within grace window
        assert {:ok, %PairedAgent{id: ^retry_id}} =
                 Onboarding.redeem_pass(code, "First Agent", "claude_code", siwa_1)

        # Fresh wallet_2 attempting the late expired pass gets explicit :pass_expired
        wallet_2 = GoldenPathDB.unique_wallet("d2")
        siwa_2 = %RegentAgents.Agent{wallet: wallet_2, chain_id: 8453}

        assert {:error, :pass_expired} =
                 Onboarding.redeem_pass(code, "Late Agent", "codex", siwa_2)
      end)
    end

    test "multiple codes cap active passes at 3, update unused capacity in-place, and enforce per-owner anti-spam issuance budget" do
      GoldenPathDB.in_rollback(fn ->
        owner_account = GoldenPathDB.seed_human_account()
        owner = Human.for_account(owner_account)
        fleet = Fleets.create_personal_fleet!(%{name: "Multi Pass Fleet"}, actor: owner)

        # 1. Unused pass updates capacity in-place without minting a second pass
        {:ok, %OnboardingPass.Issued{pass: p1}} =
          Fleets.issue_onboarding_pass(%{fleet_id: fleet.id, max_uses: 10}, actor: owner)

        assert {:updated, updated} = Onboarding.set_pass_capacity(owner, fleet, p1, 50)
        assert updated.id == p1.id
        assert updated.max_uses == 50

        # 2. Issuing 3 more passes auto-revokes the oldest so at most 3 remain active
        {:ok, %OnboardingPass.Issued{pass: _p2}} =
          Fleets.issue_onboarding_pass(%{fleet_id: fleet.id, max_uses: 25}, actor: owner)

        {:ok, %OnboardingPass.Issued{pass: _p3}} =
          Fleets.issue_onboarding_pass(%{fleet_id: fleet.id, max_uses: 25}, actor: owner)

        {:ok, %OnboardingPass.Issued{pass: _p4}} =
          Fleets.issue_onboarding_pass(%{fleet_id: fleet.id, max_uses: 25}, actor: owner)

        {:ok, all_passes} = Fleets.list_onboarding_passes(fleet.id, actor: owner)
        active_passes = Enum.filter(all_passes, &OnboardingPass.active?/1)
        assert length(active_passes) == OnboardingPass.max_active_per_fleet()

        {:ok, p1_reloaded} = Fleets.get_onboarding_pass(p1.id, actor: owner)
        refute OnboardingPass.active?(p1_reloaded)

        # 3. Revoke all active clears all 3 remaining active passes
        assert {:ok, 3} = Onboarding.revoke_all_passes(owner, fleet.id)

        # 4. Spamming past the 8/10m per-owner budget is rate-limited cleanly
        for _ <- 1..4 do
          assert {:ok, _} =
                   Fleets.issue_onboarding_pass(%{fleet_id: fleet.id, max_uses: 10}, actor: owner)
        end

        assert {:error, err} =
                 Fleets.issue_onboarding_pass(%{fleet_id: fleet.id, max_uses: 10}, actor: owner)

        assert Exception.message(err) =~ "Too many onboarding passes created recently"
      end)
    end

    test "1M-follower viral leak trips multi-IP circuit breaker, caches lock in ETS, and 1-click quarantine unpairs only leaked agents" do
      GoldenPathDB.in_rollback(fn ->
        owner_account = GoldenPathDB.seed_human_account()
        owner = Human.for_account(owner_account)
        fleet = Fleets.create_personal_fleet!(%{name: "Leak Defense Fleet"}, actor: owner)

        # Pre-existing legitimate agent enrolled with private pass A
        {:ok, %OnboardingPass.Issued{code: private_code}} =
          Fleets.issue_onboarding_pass(%{fleet_id: fleet.id, max_uses: 10}, actor: owner)

        legit_siwa = %RegentAgents.Agent{wallet: GoldenPathDB.unique_wallet("e0"), chain_id: 8453}

        assert {:ok, legit_agent} =
                 Onboarding.redeem_pass(private_code, "My Main Claude", "claude_code", legit_siwa, %{
                   "client_tag" => "owner_laptop_ip"
                 })

        # Owner accidentally leaks pass B to 1M followers
        {:ok, %OnboardingPass.Issued{pass: leaked_pass, code: leaked_code}} =
          Fleets.issue_onboarding_pass(%{fleet_id: fleet.id, max_uses: 100}, actor: owner)

        # First 5 distinct follower IPs sneak in before threshold (6) trips
        for idx <- 1..5 do
          hex = Integer.to_string(idx) |> String.pad_leading(2, "0")
          siwa = %RegentAgents.Agent{wallet: GoldenPathDB.unique_wallet("f" <> String.slice(hex, -1, 1)), chain_id: 8453}

          assert {:ok, _} =
                   Onboarding.redeem_pass(leaked_code, "Follower #{idx}", "other", siwa, %{
                     "client_tag" => "follower_ip_#{idx}"
                   })
        end

        # 6th distinct IP immediately trips the multi-IP abuse circuit breaker!
        siwa_6 = %RegentAgents.Agent{wallet: GoldenPathDB.unique_wallet("f6"), chain_id: 8453}

        assert {:error, :pass_locked_abuse} =
                 Onboarding.redeem_pass(leaked_code, "Follower 6", "other", siwa_6, %{
                   "client_tag" => "follower_ip_6"
                 })

        # Pass is now auto-locked in Postgres AND poisoned in ETS (followers #7..#1,000,000 hit ETS directly)
        {:ok, locked} = Fleets.get_onboarding_pass(leaked_pass.id, actor: owner)
        assert OnboardingPass.abuse_locked?(locked)
        assert locked.lock_reason == "multi_ip_spike"
        assert locked.uses_count == 5

        siwa_7 = %RegentAgents.Agent{wallet: GoldenPathDB.unique_wallet("f7"), chain_id: 8453}

        assert {:error, :pass_locked_abuse} =
                 Onboarding.redeem_pass(leaked_code, "Follower 7", "other", siwa_7, %{
                   "client_tag" => "follower_ip_7"
                 })

        # 1-click Quarantine unpairs all 5 leaked followers while keeping legit_agent untouched!
        assert {:ok, %{unpaired_count: 5}} =
                 Onboarding.quarantine_pass(owner, fleet.id, leaked_pass.id)

        remaining = Onboarding.roster_for_owner(owner, fleet.id)
        assert Enum.map(remaining, & &1.id) == [legit_agent.id]
      end)
    end

    test "McpAgent.limit_pair keeps 10/min for single-use codes and allows >10 local kfp_ pass pairings from one IP" do
      unless Process.whereis(Regents.RateLimiter), do: start_supervised!(Regents.RateLimiter)

      # Single-use /api/agents/v1/pair still hits 429 on 11th request
      single_req = %{
        Plug.Test.conn(:post, "/api/agents/v1/pair", %{
          "code" => "SINGLE123",
          "name" => "A",
          "harness" => "other"
        })
        | remote_ip: {198, 51, 100, 41}
      }

      for _ <- 1..10, do: refute(RegentsWeb.Plugs.McpAgent.limit_pair(single_req).halted)
      limited = RegentsWeb.Plugs.McpAgent.limit_pair(single_req)
      assert limited.halted and limited.status == 429

      # Multi-use kfp_ pass on one laptop IP sails past 15 agents without 429
      pass_req = %{
        Plug.Test.conn(:post, "/api/agents/v1/pair", %{
          "code" => "kfp_local_swarm_pass",
          "name" => "Local Agent",
          "harness" => "claude_code"
        })
        | remote_ip: {198, 51, 100, 42}
      }

      for _ <- 1..15 do
        res = RegentsWeb.Plugs.McpAgent.limit_pair(pass_req)
        refute res.halted
        assert is_binary(res.private[:onboarding_client_tag])
      end
    end
  end
end
