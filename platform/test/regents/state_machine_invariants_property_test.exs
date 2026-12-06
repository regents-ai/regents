defmodule Regents.StateMachineInvariantsPropertyTest do
  use ExUnit.Case, async: false
  use ExUnitProperties

  alias Mix.Tasks.Regents.VerifyContracts.StateMachineProofs
  alias Regents.A2A
  alias Regents.A2A.Task, as: A2ATask
  alias Regents.A2A.TaskLock
  alias Regents.Account.Accounts.SessionAuthority
  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Patchbay.Forum.Report
  alias Regents.Techtree.Factory.Order

  @sys %SystemActor{}
  @max_gen 9_223_372_036_854_775_807

  describe "Exhaustive BFS formal proofs across all 4 state machines" do
    test "legacy models exhibit concrete counterexamples and hardened models prove 0 violations" do
      summary = StateMachineProofs.summary()

      for {name, %{legacy: legacy, hardened: hardened}} <- summary do
        assert legacy.violations >= 2,
               "#{name} legacy model should exhibit >= 2 counterexample classes, got #{legacy.violations}"

        assert hardened.violations == 0,
               "#{name} hardened counterexample: #{inspect(hardened.first_counterexample)}"

        assert hardened.liveness_counterexample == nil,
               "#{name} hardened liveness strand: #{inspect(hardened.liveness_counterexample)}"
      end

      assert StateMachineProofs.run() == []
    end
  end

  describe "Machine 1 (Patchbay Escrow): stateful StreamData transition-matrix proof" do
    @escrow_states [
      nil,
      :credit_submitted,
      :credit_failed,
      :credited,
      :refund_failed,
      :release_submitted,
      :release_failed,
      :released,
      :refunded
    ]

    property "no random action sequence can resurrect terminal states or roll back confirmed credits (1,000 runs)" do
      action_gen =
        one_of([
          tuple({constant(:record_escrow_credit), member_of([:credit_submitted, :credit_failed])}),
          constant({:confirm_escrow_credit, :credited}),
          tuple({constant(:record_escrow_release), member_of([:release_submitted, :release_failed, :released])}),
          tuple({constant(:record_escrow_refund), member_of([:refunded, :refund_failed])})
        ])

      check all(
              initial <- member_of(@escrow_states),
              ops <- list_of(action_gen, min_length: 1, max_length: 12),
              max_runs: 1_000
            ) do
        state0 = %{
          status: initial,
          ever_confirmed?: initial in [:credited, :refund_failed, :release_submitted, :release_failed, :released, :refunded],
          ever_terminal: if(initial in [:released, :refunded], do: initial)
        }

        Enum.reduce(ops, state0, fn {action, target}, acc ->
          report = %Report{id: Ash.UUID.generate(), escrow_status: acc.status}
          cs = build_report_changeset(report, action, target)

          if cs.valid? do
            next_status = Ash.Changeset.get_attribute(cs, :escrow_status)

            # Invariant 1: No terminal resurrection (terminal :released / :refunded can never change)
            if acc.ever_terminal != nil do
              assert next_status == acc.ever_terminal,
                     "Terminal resurrection: #{acc.ever_terminal} -> #{next_status} via #{action}"
            end

            # Invariant 2: Confirmed credits never roll back to pre-credit states
            if acc.ever_confirmed? do
              refute next_status in [nil, :credit_submitted, :credit_failed],
                     "Confirmed credit rolled back: #{acc.status} -> #{next_status} via #{action}"
            end

            # Invariant 3: Release actions never run before confirmation
            if action == :record_escrow_release do
              assert acc.status in [:credited, :refund_failed, :release_failed, :release_submitted]
            end

            %{
              status: next_status,
              ever_confirmed?: acc.ever_confirmed? or next_status == :credited,
              ever_terminal: acc.ever_terminal || if(next_status in [:released, :refunded], do: next_status)
            }
          else
            acc
          end
        end)
      end
    end
  end

  describe "Machine 2 (Techtree.Factory.Order): stateful StreamData guard proof" do
    @order_states [
      :requested,
      :checking,
      :quoted,
      :intake,
      :awaiting_payment,
      :paid,
      :running,
      :review,
      :delivered,
      :failed,
      :cancelled,
      :expired,
      :refused
    ]

    property "refunds only succeed on closed states and expire/mark_paid are strictly complementary (1,000 runs)" do
      check all(
              state <- member_of(@order_states),
              offer <- member_of([nil, "skills-pilot-v3", "skills-pilot-card-v1"]),
              paid? <- boolean(),
              refunded? <- boolean(),
              refund_cents <- member_of([nil, 0, 2000, 14_900]),
              delta_sec <- integer(-3600..3600),
              max_runs: 1_000
            ) do
        now = DateTime.utc_now()

        order = %Order{
          id: Ash.UUID.generate(),
          offer: offer,
          state: state,
          paid_at: if(paid?, do: now),
          refunded_at: if(refunded?, do: now),
          refund_cents: refund_cents,
          accepted_max_cents: 14_900,
          quote_expires_at: DateTime.add(now, delta_sec, :second),
          stripe_payment_link: "https://buy.stripe.com/test_123"
        }

        tx_hash = "0x" <> String.duplicate("b", 64)

        cs_pilot_refund =
          Ash.Changeset.for_update(
            order,
            :record_pilot_refund,
            %{refund_transaction_hash: tx_hash, refund_log_index: 0},
            actor: @sys
          )

        if cs_pilot_refund.valid? do
          assert state in [:delivered, :failed, :cancelled]
          assert paid? and not refunded? and is_integer(refund_cents) and refund_cents > 0
        end

        cs_promo_refund =
          Ash.Changeset.for_update(
            order,
            :record_skills_promo_refund,
            %{refund_reference: "re_test_123", amount_cents: refund_cents || 1},
            actor: @sys
          )

        if cs_promo_refund.valid? do
          assert offer == "skills-pilot-card-v1"
          assert state in [:delivered, :failed, :cancelled]
          assert paid? and not refunded?
        end

        if state == :quoted and abs(delta_sec) > 5 do
          cs_expire = Ash.Changeset.for_update(order, :expire, %{}, actor: @sys)
          cs_pay = Ash.Changeset.for_update(order, :mark_paid, %{}, actor: @sys)

          if delta_sec > 5 do
            refute cs_expire.valid?, "Unexpired quote must not expire"
            assert cs_pay.valid?, "Unexpired quote should be payable"
          else
            assert cs_expire.valid?, "Expired quote should expire"
            refute cs_pay.valid?, "Expired quote must not be payable"
          end
        end
      end
    end
  end

  describe "Machine 3 (Regents.A2A.Task): live ETS stateful property & concurrent race proofs" do
    @a2a_targets [:submitted, :working, :input_required, :completed, :failed, :canceled, :rejected]

    property "live ETS task strictly matches formal model under stale snapshots and reaper evictions (300 runs)" do
      op_gen =
        one_of([
          tuple({constant(:transition_live), member_of(@a2a_targets)}),
          tuple({constant(:transition_stale), member_of(@a2a_targets)}),
          constant({:cancel_live, :canceled}),
          constant({:cancel_stale, :canceled}),
          constant({:reaper_delete, nil})
        ])

      check all(ops <- list_of(op_gen, min_length: 1, max_length: 10), max_runs: 300) do
        owner_key = "prop:#{Ash.UUID.generate()}"
        owner = %{a2a_owner_key: owner_key}

        {:ok, t0} =
          A2A.create_task(%{context_id: "ctx-prop", skill_id: "patchbay-triage", owner_key: owner_key},
            actor: owner
          )

        model0 = %{
          live_state: :submitted,
          ever_terminal: nil,
          reaped?: false,
          stale: t0,
          latest: t0
        }

        final =
          Enum.reduce(ops, model0, fn {op, target}, acc ->
            case op do
              :transition_live ->
                res = A2A.transition_task(acc.latest, %{state: target}, actor: @sys)
                check_a2a_result(acc, acc.latest.state, target, res, owner)

              :transition_stale ->
                res = A2A.transition_task(acc.stale, %{state: target}, actor: @sys)
                check_a2a_result(acc, acc.stale.state, target, res, owner)

              :cancel_live ->
                res =
                  A2A.cancel_task(acc.latest, %{status_message: %{"text" => "stop"}}, actor: owner)

                check_a2a_result(acc, acc.latest.state, :canceled, res, owner)

              :cancel_stale ->
                res =
                  A2A.cancel_task(acc.stale, %{status_message: %{"text" => "stop"}}, actor: owner)

                check_a2a_result(acc, acc.stale.state, :canceled, res, owner)

              :reaper_delete ->
                if not acc.reaped? do
                  :ok = TaskLock.synchronize(fn -> A2A.delete_task(acc.latest, actor: @sys) end)
                end

                %{acc | live_state: :absent, reaped?: true}
            end
          end)

        # Clean up ETS entry if still present
        if not final.reaped? do
          _ = TaskLock.synchronize(fn -> A2A.delete_task(final.latest, actor: @sys) end)
        end
      end
    end

    test "concurrent CancelTask vs async completion races linearize to exactly one immutable terminal state" do
      for i <- 1..40 do
        owner_key = "race:#{i}:#{Ash.UUID.generate()}"
        owner = %{a2a_owner_key: owner_key}

        {:ok, t0} =
          A2A.create_task(%{context_id: "ctx-race", skill_id: "patchbay-triage", owner_key: owner_key},
            actor: owner
          )

        {:ok, t1} = A2A.transition_task(t0, %{state: :working}, actor: @sys)

        tasks = [
          Task.async(fn -> A2A.cancel_task(t1, %{status_message: %{"text" => "cancel"}}, actor: owner) end),
          Task.async(fn -> A2A.transition_task(t1, %{state: :completed}, actor: @sys) end),
          Task.async(fn -> A2A.transition_task(t1, %{state: :failed}, actor: @sys) end)
        ]

        results = Task.await_many(tasks, 5_000)
        winners = Enum.filter(results, &match?({:ok, _}, &1))

        assert length(winners) == 1,
               "Expected exactly 1 terminal winner under concurrent race, got #{inspect(results)}"

        [{:ok, winner}] = winners
        assert A2ATask.terminal?(winner.state)
        {:ok, live} = A2A.get_task(t0.id, actor: owner)
        assert live.state == winner.state

        # No subsequent transition from stale t1 may alter the terminal winner
        assert {:error, _} = A2A.transition_task(t1, %{state: :completed}, actor: @sys)
        assert {:error, _} = A2A.cancel_task(t1, %{status_message: %{"text" => "late"}}, actor: owner)
        {:ok, live_after} = A2A.get_task(t0.id, actor: owner)
        assert live_after.state == winner.state

        _ = TaskLock.synchronize(fn -> A2A.delete_task(live_after, actor: @sys) end)
      end
    end
  end

  describe "Machine 4 (SessionAuthority): StreamData invariant proof" do
    property "no post-revocation bind/advance, no wrap at MAX_INT64, no lapsed refresh, fail-closed claims (1,000 runs)" do
      check all(
              gen <- one_of([constant(0), integer(1..5), constant(@max_gen)]),
              bound? <- boolean(),
              revoked? <- boolean(),
              age_days <- one_of([constant(nil), integer(0..29), integer(31..60)]),
              bad_claim_gen <- one_of([integer(-10..-1), constant(@max_gen + 1)]),
              max_runs: 1_000
            ) do
        now = DateTime.utc_now()

        row = %SessionAuthority{
          id: Ash.UUID.generate(),
          lineage_digest: :crypto.strong_rand_bytes(32),
          generation: gen,
          human_account_id: if(bound?, do: 42),
          signed_in_at: if(is_integer(age_days), do: DateTime.add(now, -age_days, :day)),
          revoked_at: if(revoked?, do: now)
        }

        cs_bind = Ash.Changeset.for_update(row, :bind, %{account_id: 42}, actor: @sys)
        cs_adv = Ash.Changeset.for_update(row, :advance, %{}, actor: @sys)
        cs_rev = Ash.Changeset.for_update(row, :revoke, %{}, actor: @sys)

        if revoked? do
          refute cs_bind.valid?, "Revoked row must never bind"
          refute cs_adv.valid?, "Revoked row must never advance"
          refute cs_rev.valid?, "Revoked row must never revoke twice"
        end

        if cs_bind.valid? do
          assert gen == 0 and not bound? and not revoked?
        end

        if cs_adv.valid? do
          assert bound? and not revoked? and gen < @max_gen and is_integer(age_days) and age_days < 30
        end

        lineage = Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)

        assert SessionAuthority.exact(%{lineage: lineage, generation: bad_claim_gen}) ==
                 {:error, :reset}

        assert SessionAuthority.transact_exact(
                 %{lineage: lineage, generation: bad_claim_gen},
                 fn _ -> {:ok, :should_never_run} end
               ) == {:error, :stale_authority}
      end
    end
  end

  defp build_report_changeset(report, :record_escrow_credit, target) do
    Ash.Changeset.for_update(
      report,
      :record_escrow_credit,
      %{escrow_status: target, escrow_credit_tx_hash: if(target == :credit_submitted, do: "0x1")},
      actor: @sys
    )
  end

  defp build_report_changeset(report, :confirm_escrow_credit, _target) do
    Ash.Changeset.for_update(
      report,
      :confirm_escrow_credit,
      %{escrow_funded_at: DateTime.utc_now()},
      actor: @sys
    )
  end

  defp build_report_changeset(report, :record_escrow_release, target) do
    Ash.Changeset.for_update(
      report,
      :record_escrow_release,
      %{escrow_status: target, escrow_release_tx_hash: if(target != :release_failed, do: "0x2")},
      actor: @sys
    )
  end

  defp build_report_changeset(report, :record_escrow_refund, target) do
    Ash.Changeset.for_update(
      report,
      :record_escrow_refund,
      %{escrow_status: target, escrow_refund_tx_hash: if(target == :refunded, do: "0x3")},
      actor: @sys
    )
  end

  defp check_a2a_result(acc, passed_state, target, res, owner) do
    expected_ok? =
      not acc.reaped? and A2ATask.valid_transition?(passed_state, target) and
        A2ATask.valid_transition?(acc.live_state, target)

    if expected_ok? do
      assert {:ok, updated} = res,
             "Expected legal transition #{acc.live_state} -> #{target} to succeed, got #{inspect(res)}"

      assert updated.state == target
      {:ok, live} = A2A.get_task(updated.id, actor: owner)
      assert live.state == target

      %{
        acc
        | live_state: target,
          latest: updated,
          ever_terminal: acc.ever_terminal || if(A2ATask.terminal?(target), do: target)
      }
    else
      assert {:error, _} = res,
             "Expected illegal/stale/post-eviction transition #{acc.live_state} -> #{target} to fail, got #{inspect(res)}"

      if acc.reaped? do
        assert {:ok, nil} = A2A.get_task(acc.latest.id, actor: owner)
      else
        {:ok, live} = A2A.get_task(acc.latest.id, actor: owner)
        assert live.state == acc.live_state

        if acc.ever_terminal != nil do
          assert live.state == acc.ever_terminal
        end
      end

      acc
    end
  end
end
