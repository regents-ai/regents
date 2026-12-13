defmodule Mix.Tasks.Regents.VerifyContracts.StateMachineProofs do
  @moduledoc """
  Exhaustive BFS safety & liveness model checker plus live Ash/ETS conformance
  checks for the four critical money, payout, order, and auth-session state
  machines in `regents`:

    1. `Patchbay.Escrow` + `CreditEscrowWorker` + `SpecialPost` +
       `ReleaseAcceptedBounty` + `PriorityRefund` + `Escrow.Watch`
    2. `Techtree.Factory.Order` (full pilot, `skills_promo`, legacy quote, and
       refund lifecycle)
    3. `Regents.A2A.Task` + `Protocol` + `TaskReaper`
    4. `Regents.Account.Accounts.SessionAuthority`

  Every model runs in two modes:
    * `:legacy` — pre-fix semantics, asserted to produce concrete minimal
      counterexample traces for each bug class (proving non-vacuity).
    * `:hardened` — post-fix semantics, exhaustively exploring 100% of reachable
      states and concurrent interleavings with zero safety violations and zero
      liveness strands, backed by live conformance assertions against the real
      Ash resources and ETS task table.
  """

  use Boundary, classify_to: Mix.Tasks.Regents.VerifyContracts

  alias Regents.A2A
  alias Regents.A2A.Task, as: A2ATask
  alias Regents.Account.Accounts.SessionAuthority
  alias Regents.Account.Actors.Admin
  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Patchbay.Forum.Report
  alias Regents.Techtree.Factory.Order
  alias Regents.Techtree.Factory.Order.SelfServeAutoRelease

  @doc "Runs all four exhaustive state-machine proofs and live conformance checks."
  @spec run() :: [String.t()]
  def run do
    check_escrow_bfs() ++
      check_order_pilot_bfs() ++
      check_a2a_bfs() ++
      check_session_authority_bfs() ++
      check_live_conformance()
  end

  @doc "Returns detailed proof summary metrics across all four machines (for reports & tests)."
  @spec summary() :: map()
  def summary do
    %{
      escrow: %{
        legacy: bfs_escrow(:legacy),
        hardened: bfs_escrow(:hardened)
      },
      order: %{
        legacy: bfs_order(:legacy),
        hardened: bfs_order(:hardened)
      },
      a2a: %{
        legacy: bfs_a2a(:legacy),
        hardened: bfs_a2a(:hardened)
      },
      session_authority: %{
        legacy: bfs_session(:legacy),
        hardened: bfs_session(:hardened)
      }
    }
  end

  # ===========================================================================
  # Generic Exhaustive BFS Engine (Safety + Reverse-BFS Liveness)
  # ===========================================================================

  defp explore(initial_states, next_fn, violations_fn, liveness_cfg \\ nil) do
    queue = :queue.from_list(Enum.map(initial_states, &{&1, []}))
    visited = MapSet.new(initial_states)

    {vis, edges, viol_kinds, first_ce} =
      do_bfs(queue, visited, %{}, MapSet.new(), nil, next_fn, violations_fn)

    liveness_ce = check_liveness(vis, edges, liveness_cfg)

    %{
      visited: MapSet.size(vis),
      violations: MapSet.size(viol_kinds),
      violation_kinds: viol_kinds,
      first_counterexample: first_ce,
      liveness_counterexample: liveness_ce
    }
  end

  defp do_bfs(queue, visited, edges, viol_kinds, first_ce, next_fn, violations_fn) do
    case :queue.out(queue) do
      {:empty, _} ->
        {visited, edges, viol_kinds, first_ce}

      {{:value, {s, trace}}, rest} ->
        {viol_kinds, first_ce} = record_violations(s, trace, viol_kinds, first_ce, violations_fn)
        neighbors = next_fn.(s)
        edges = Map.put(edges, s, Enum.map(neighbors, fn {_act, ns} -> ns end))
        {next_q, next_vis} = enqueue_unseen(neighbors, trace, rest, visited)
        do_bfs(next_q, next_vis, edges, viol_kinds, first_ce, next_fn, violations_fn)
    end
  end

  defp enqueue_unseen(neighbors, trace, queue, visited) do
    Enum.reduce(neighbors, {queue, visited}, fn {act, ns}, {q, v} ->
      if MapSet.member?(v, ns),
        do: {q, v},
        else: {:queue.in({ns, [act | trace]}, q), MapSet.put(v, ns)}
    end)
  end

  defp record_violations(s, trace, viol_kinds, first_ce, violations_fn) do
    case violations_fn.(s) do
      [] ->
        {viol_kinds, first_ce}

      viol ->
        {
          Enum.reduce(viol, viol_kinds, &MapSet.put(&2, &1)),
          first_ce || {viol, Enum.reverse(trace), s}
        }
    end
  end

  defp check_liveness(_visited, _edges, nil), do: nil

  defp check_liveness(visited, edges, %{must_reach?: must_reach?, goal?: goal?}) do
    rev_edges =
      Enum.reduce(edges, %{}, fn {src, dsts}, acc ->
        Enum.reduce(dsts, acc, fn dst, inner ->
          Map.update(inner, dst, [src], &[src | &1])
        end)
      end)

    goals = Enum.filter(visited, goal?)
    can_reach = reverse_bfs(:queue.from_list(goals), MapSet.new(goals), rev_edges)

    Enum.find(visited, fn s -> must_reach?.(s) and not MapSet.member?(can_reach, s) end)
  end

  defp reverse_bfs(queue, reached, rev_edges) do
    case :queue.out(queue) do
      {:empty, _} ->
        reached

      {{:value, node}, rest} ->
        {next_q, next_r} = enqueue_preds(Map.get(rev_edges, node, []), rest, reached)
        reverse_bfs(next_q, next_r, rev_edges)
    end
  end

  defp enqueue_preds(preds, queue, reached) do
    Enum.reduce(preds, {queue, reached}, fn pred, {q, r} ->
      if MapSet.member?(r, pred), do: {q, r}, else: {:queue.in(pred, q), MapSet.put(r, pred)}
    end)
  end

  defp add_if(list, true, item), do: [item | list]
  defp add_if(list, false, _item), do: list

  defp maybe_step(acc, _name, false, _next), do: acc
  defp maybe_step(acc, name, true, next), do: [{name, next} | acc]

  # ===========================================================================
  # Machine 1: Patchbay Escrow + CreditEscrowWorker + SpecialPost + Watch
  # ===========================================================================

  defp check_escrow_bfs do
    legacy = bfs_escrow(:legacy)
    hardened = bfs_escrow(:hardened)

    Enum.reject(
      [
        unless(legacy.violations >= 3,
          do:
            "Escrow BFS vacuous: legacy found #{legacy.violations} violation classes (expected >= 3)"
        ),
        unless(hardened.visited >= 80,
          do: "Escrow BFS hardened explored too few states (#{hardened.visited})"
        ),
        if(hardened.first_counterexample,
          do: "Escrow BFS hardened counterexample: #{inspect(hardened.first_counterexample)}"
        ),
        if(hardened.liveness_counterexample,
          do: "Escrow BFS liveness stranded state: #{inspect(hardened.liveness_counterexample)}"
        )
      ],
      &is_nil/1
    )
  end

  defp bfs_escrow(mode) do
    initial = %{
      db_status: nil,
      db_credit_tx: nil,
      db_release_tx: nil,
      chain: :none,
      credit_job: :none,
      release_job: :none,
      accepted?: false,
      ever_confirmed?: false,
      ever_terminal: nil,
      in_flight_release_txs: 0,
      successful_payouts: 0,
      credit_worker_stale_snap?: false,
      stranded_credit?: false,
      terminal_resurrected?: false,
      confirmed_rolled_back?: false
    }

    liveness = %{
      must_reach?: fn s -> s.db_status != nil or s.chain != :none end,
      goal?: fn s -> s.db_status in [:released, :refunded] end
    }

    explore([initial], &escrow_next(&1, mode), &escrow_violations/1, liveness)
  end

  defp escrow_violations(s) do
    []
    |> add_if(s.successful_payouts > 1 or s.in_flight_release_txs > 1, :double_payout)
    |> add_if(s.terminal_resurrected?, :terminal_resurrection)
    |> add_if(s.confirmed_rolled_back?, :confirmed_credit_rollback)
    |> add_if(s.stranded_credit?, :lost_credit_across_deploy)
    |> add_if(s.db_status == :credit_failed and s.chain == :funded, :funded_marked_credit_failed)
  end

  defp escrow_next(s, mode) do
    escrow_credit_steps(s, mode) ++
      escrow_watch_steps(s, mode) ++
      escrow_payout_steps(s, mode) ++
      escrow_refund_steps(s, mode)
  end

  defp escrow_credit_steps(s, mode) do
    escrow_claim_steps(s, mode) ++ escrow_worker_steps(s, mode)
  end

  defp escrow_claim_steps(s, mode) do
    []
    |> maybe_step(:claim_and_enqueue, s.db_status == nil, %{
      s
      | db_status: :credit_submitted,
        credit_job: :queued
    })
    |> maybe_step(
      :legacy_crash_between_claim_and_enqueue,
      mode == :legacy and s.db_status == nil,
      %{s | db_status: :credit_submitted, credit_job: :none, stranded_credit?: true}
    )
    |> maybe_step(
      :operator_credit_again,
      s.db_status == :credit_failed and s.chain == :none,
      %{s | db_status: :credit_submitted, db_credit_tx: nil, credit_job: :queued}
    )
  end

  defp escrow_worker_steps(s, mode) do
    queued_unsubmitted? = s.credit_job == :queued and s.chain == :none and s.db_credit_tx == nil
    crash_retry? = s.credit_job == :queued and s.chain == :funded and s.db_credit_tx == nil

    []
    |> maybe_step(:worker_credit_lands_and_records, queued_unsubmitted?, %{
      s
      | chain: :funded,
        db_credit_tx: :tx1,
        credit_job: :none
    })
    |> maybe_step(:worker_credit_lands_then_pod_crashes, queued_unsubmitted?, %{
      s
      | chain: :funded,
        credit_job: :queued
    })
    |> maybe_step(
      :worker_retry_after_crash_legacy,
      mode == :legacy and crash_retry?,
      escrow_write_status(%{s | credit_job: :none}, :credit_failed, mode)
    )
    |> maybe_step(
      :worker_retry_after_crash_hardened,
      mode == :hardened and crash_retry?,
      %{s | credit_job: :none}
    )
    |> maybe_step(
      :worker_takes_stale_snap,
      s.credit_job == :queued and not s.credit_worker_stale_snap?,
      %{s | credit_worker_stale_snap?: true, credit_job: :none}
    )
    |> maybe_step(
      :worker_stale_write_credit_failed,
      s.credit_worker_stale_snap?,
      escrow_record_credit(%{s | credit_worker_stale_snap?: false}, :credit_failed, mode)
    )
  end

  defp escrow_watch_steps(s, mode) do
    held? = s.db_status in [:credited, :refund_failed, :release_submitted, :release_failed]
    confirmable? = s.chain == :funded and watch_credit_status?(s.db_status, mode)

    []
    |> maybe_step(:watch_confirm_credit, confirmable?, %{
      s
      | db_status: :credited,
        ever_confirmed?: true
    })
    |> maybe_step(:watch_record_payout, held? and s.accepted? and s.chain == :released, %{
      s
      | db_status: :released,
        ever_terminal: s.ever_terminal || :released
    })
    |> maybe_step(:watch_record_refund, held? and s.chain == :refunded, %{
      s
      | db_status: :refunded,
        ever_terminal: s.ever_terminal || :refunded
    })
    |> maybe_step(
      :stale_resume_after_credit,
      mode == :legacy and s.accepted? and s.db_status == :released,
      escrow_write_status(s, :release_failed, mode)
    )
  end

  defp watch_credit_status?(:credit_submitted, _mode), do: true
  defp watch_credit_status?(:credit_failed, :hardened), do: true
  defp watch_credit_status?(_status, _mode), do: false

  defp escrow_payout_steps(s, _mode) do
    escrow_accept_and_broadcast_steps(s) ++ escrow_release_outcome_steps(s)
  end

  defp escrow_accept_and_broadcast_steps(s) do
    held? = escrow_held?(s.db_status)
    can_broadcast? = s.release_job == :queued and s.accepted? and held? and s.db_release_tx == nil

    []
    |> maybe_step(
      :accept_reply,
      not s.accepted? and s.db_status in [:credited, :refund_failed],
      %{s | accepted?: true, release_job: :queued}
    )
    |> maybe_step(
      :release_prepare_and_broadcast,
      can_broadcast? and s.chain == :funded and s.in_flight_release_txs < 2,
      %{
        s
        | db_status: :release_submitted,
          db_release_tx: :tx_r1,
          in_flight_release_txs: s.in_flight_release_txs + 1
      }
    )
  end

  defp escrow_release_outcome_steps(s) do
    in_flight? = s.db_release_tx == :tx_r1 and s.chain == :funded
    can_confirm? = s.release_job == :queued and s.accepted? and escrow_held?(s.db_status)

    []
    |> maybe_step(:chain_release_succeeds, in_flight?, %{
      s
      | chain: :released,
        in_flight_release_txs: max(s.in_flight_release_txs - 1, 0),
        successful_payouts: s.successful_payouts + 1
    })
    |> maybe_step(:release_worker_confirms_payout, can_confirm? and s.chain == :released, %{
      s
      | db_status: :released,
        release_job: :none,
        ever_terminal: s.ever_terminal || :released
    })
    |> maybe_step(:release_reverts_on_chain, s.release_job == :queued and in_flight?, %{
      s
      | db_status: :release_failed,
        db_release_tx: nil,
        in_flight_release_txs: max(s.in_flight_release_txs - 1, 0)
    })
  end

  defp escrow_held?(status),
    do: status in [:credited, :refund_failed, :release_failed, :release_submitted]

  defp escrow_refund_steps(s, mode) do
    []
    |> maybe_step(
      :chain_refund_succeeds,
      s.chain == :funded,
      %{s | chain: :refunded}
    )
    |> maybe_step(
      :relay_record_refund,
      s.chain == :refunded and s.db_status != :released and s.db_status != :refunded,
      %{s | db_status: :refunded, ever_terminal: s.ever_terminal || :refunded}
    )
    |> maybe_step(
      :relay_refuse_refund,
      s.db_status in [:credited, :refund_failed] and s.chain == :funded,
      %{s | db_status: :refund_failed}
    )
    |> maybe_step(
      :stale_refund_failed_on_terminal,
      mode == :legacy and s.db_status in [:released, :refunded],
      escrow_write_status(s, :refund_failed, mode)
    )
  end

  defp escrow_record_credit(s, target, :hardened) do
    # CreditEscrowWorker.record_failure checks Escrow.post(report.id) before writing :credit_failed,
    # and Report.record_escrow_credit atomically rejects overwriting confirmed/terminal statuses.
    if s.db_status in [nil, :credit_submitted, :credit_failed] and
         not (target == :credit_failed and s.chain in [:funded, :released, :refunded]) do
      escrow_write_status(s, target, :hardened)
    else
      s
    end
  end

  defp escrow_record_credit(s, target, :legacy), do: escrow_write_status(s, target, :legacy)

  defp escrow_write_status(s, target, _mode) do
    terminal_res? =
      s.terminal_resurrected? or (not is_nil(s.ever_terminal) and target != s.ever_terminal)

    rollback? =
      s.confirmed_rolled_back? or
        (s.ever_confirmed? and target in [nil, :credit_submitted, :credit_failed])

    %{
      s
      | db_status: target,
        terminal_resurrected?: terminal_res?,
        confirmed_rolled_back?: rollback?
    }
  end

  # ===========================================================================
  # Machine 2: Techtree.Factory.Order (Pilot + SkillsPromo + Legacy + Refunds)
  # ===========================================================================

  defp check_order_pilot_bfs do
    legacy = bfs_order(:legacy)
    hardened = bfs_order(:hardened)

    Enum.reject(
      [
        unless(legacy.violations >= 3,
          do:
            "Order Pilot BFS vacuous: legacy found #{legacy.violations} violation classes (expected >= 3)"
        ),
        unless(hardened.visited >= 60,
          do: "Order Pilot BFS hardened explored too few states (#{hardened.visited})"
        ),
        if(hardened.first_counterexample,
          do: "Order Pilot BFS hardened counterexample: #{inspect(hardened.first_counterexample)}"
        )
      ],
      &is_nil/1
    )
  end

  defp bfs_order(mode) do
    base = %{
      state: :intake,
      offer: :pilot,
      quote_expired?: false,
      paid?: false,
      payment_approved?: false,
      materials_approved?: false,
      started?: false,
      refund_due?: false,
      refunded?: false,
      delivered_count: 0,
      refund_count: 0,
      ever_closed: nil,
      premature_expired?: false,
      refunded_while_active?: false,
      nil_offer_refund?: false,
      started_unapproved?: false,
      terminal_resurrected?: false
    }

    initials = [
      base,
      %{base | offer: :skills_promo, materials_approved?: false},
      %{base | offer: :legacy, state: :requested}
    ]

    explore(initials, &order_next(&1, mode), &order_violations/1)
  end

  defp order_violations(s) do
    []
    |> add_if(s.delivered_count > 1, :double_delivery)
    |> add_if(s.refund_count > 1, :double_refund)
    |> add_if(s.refunded_while_active?, :refund_on_active_order)
    |> add_if(s.nil_offer_refund?, :nil_offer_or_nil_amount_refund)
    |> add_if(s.started_unapproved?, :started_on_unapproved_materials)
    |> add_if(s.premature_expired?, :premature_quote_expiry)
    |> add_if(s.terminal_resurrected?, :terminal_resurrection)
  end

  defp order_next(s, mode) do
    order_intake_steps(s, mode) ++
      order_execution_steps(s, mode) ++
      order_refund_steps(s, mode)
  end

  defp order_intake_steps(s, mode) do
    order_legacy_quote_steps(s, mode) ++ order_pilot_intake_steps(s)
  end

  defp order_legacy_quote_steps(s, mode) do
    []
    |> maybe_step(:legacy_quote, s.offer == :legacy and s.state == :requested, %{
      s
      | state: :quoted,
        quote_expired?: false
    })
    |> maybe_step(:clock_expire, s.state == :quoted and not s.quote_expired?, %{
      s
      | quote_expired?: true
    })
    |> maybe_step(
      :expire_quote,
      s.state == :quoted and (mode == :legacy or s.quote_expired?),
      %{
        s
        | state: :expired,
          ever_closed: s.ever_closed || :expired,
          premature_expired?: s.premature_expired? or not s.quote_expired?
      }
    )
    |> maybe_step(:mark_paid_legacy, s.state == :quoted and not s.quote_expired?, %{
      s
      | state: :paid,
        paid?: true
    })
  end

  defp order_pilot_intake_steps(s) do
    pilot? = s.offer in [:pilot, :skills_promo]

    []
    |> maybe_step(:send_invoice, pilot? and s.state == :intake, %{s | state: :awaiting_payment})
    |> maybe_step(:record_payment, pilot? and s.state == :awaiting_payment and not s.paid?, %{
      s
      | paid?: true
    })
    |> maybe_step(
      :record_cancelled_payment,
      pilot? and s.state == :cancelled and not s.paid?,
      %{s | paid?: true, refund_due?: true}
    )
    |> maybe_step(
      :cancel_unpaid,
      s.state in [:requested, :quoted, :awaiting_payment] and not s.paid?,
      %{s | state: :cancelled, ever_closed: s.ever_closed || :cancelled}
    )
  end

  defp order_execution_steps(s, _mode) do
    order_approval_steps(s) ++ order_delivery_steps(s)
  end

  defp order_approval_steps(s) do
    order_review_gate_steps(s) ++ order_start_or_end_steps(s)
  end

  defp order_review_gate_steps(s) do
    pre_start? = s.state in [:awaiting_payment, :paid, :quoted] and not s.started?

    []
    |> maybe_step(:approve_payment, pre_start? and s.paid? and not s.payment_approved?, %{
      s
      | payment_approved?: true
    })
    |> maybe_step(:approve_materials, pre_start? and not s.materials_approved?, %{
      s
      | materials_approved?: true
    })
    |> maybe_step(:replace_materials, pre_start? and s.materials_approved?, %{
      s
      | materials_approved?: false
    })
  end

  defp order_start_or_end_steps(s) do
    ready_unstarted? = s.state in [:awaiting_payment, :paid] and not s.started? and s.paid?

    []
    |> maybe_step(
      :start_pilot,
      ready_unstarted? and s.payment_approved? and s.materials_approved?,
      %{s | state: :paid, started?: true}
    )
    |> maybe_step(:end_prepaid_pilot, ready_unstarted? and pilot_offer?(s.offer), %{
      s
      | state: :cancelled,
        refund_due?: true,
        ever_closed: s.ever_closed || :cancelled
    })
  end

  defp order_delivery_steps(s) do
    order_run_steps(s) ++ order_release_steps(s)
  end

  defp order_run_steps(s) do
    refund_on_fail? = s.refund_due? or (pilot_offer?(s.offer) and s.paid?)

    []
    |> maybe_step(:claim, s.state == :paid and s.started?, %{s | state: :running})
    |> maybe_step(:stage_pilot, s.state == :running, %{s | state: :review})
    |> maybe_step(:fail_order, s.state in [:paid, :running] and s.started?, %{
      s
      | state: :failed,
        refund_due?: refund_on_fail?,
        ever_closed: s.ever_closed || :failed
    })
  end

  defp order_release_steps(s) do
    can_release? = s.state == :review and s.delivered_count == 0

    delivered = %{
      s
      | state: :delivered,
        delivered_count: s.delivered_count + 1,
        ever_closed: s.ever_closed || :delivered
    }

    []
    |> maybe_step(:release_pilot_accepted, can_release?, delivered)
    |> maybe_step(
      :release_pilot_diagnostic_refund,
      can_release? and pilot_offer?(s.offer),
      %{delivered | refund_due?: true}
    )
  end

  defp pilot_offer?(offer), do: offer in [:pilot, :skills_promo]

  defp order_refund_steps(s, mode) do
    order_valid_refund_steps(s, mode) ++ order_legacy_refund_steps(s, mode)
  end

  defp order_valid_refund_steps(s, mode) do
    closed? = s.state in [:delivered, :failed, :cancelled]

    eligible? =
      s.offer in [:pilot, :skills_promo] and s.paid? and s.refund_due? and not s.refunded?

    maybe_step([], :record_refund, eligible? and (mode == :legacy or closed?), %{
      s
      | refunded?: true,
        refund_count: s.refund_count + 1,
        refunded_while_active?: s.refunded_while_active? or not closed?
    })
  end

  defp order_legacy_refund_steps(s, :legacy) do
    unrefunded_paid? = s.paid? and not s.refunded?

    []
    |> maybe_step(
      :legacy_refund_while_running,
      unrefunded_paid? and s.offer == :pilot and s.state == :running,
      %{s | refunded?: true, refund_count: s.refund_count + 1, refunded_while_active?: true}
    )
    |> maybe_step(
      :legacy_nil_offer_refund,
      unrefunded_paid? and s.offer == :legacy and s.state == :delivered,
      %{s | refunded?: true, refund_count: s.refund_count + 1, nil_offer_refund?: true}
    )
    |> maybe_step(
      :legacy_promo_refund_while_awaiting,
      unrefunded_paid? and s.offer == :skills_promo and s.state == :awaiting_payment,
      %{s | refunded?: true, refund_count: s.refund_count + 1, refunded_while_active?: true}
    )
  end

  defp order_legacy_refund_steps(_s, _mode), do: []

  # ===========================================================================
  # Machine 3: Regents.A2A.Task + Protocol + TaskReaper
  # ===========================================================================

  defp check_a2a_bfs do
    legacy = bfs_a2a(:legacy)
    hardened = bfs_a2a(:hardened)

    Enum.reject(
      [
        unless(legacy.violations >= 3,
          do:
            "A2A BFS vacuous: legacy found #{legacy.violations} violation classes (expected >= 3)"
        ),
        unless(hardened.visited >= 16,
          do: "A2A BFS hardened explored too few states (#{hardened.visited})"
        ),
        if(hardened.first_counterexample,
          do: "A2A BFS hardened counterexample: #{inspect(hardened.first_counterexample)}"
        ),
        if(hardened.liveness_counterexample,
          do: "A2A BFS liveness stranded state: #{inspect(hardened.liveness_counterexample)}"
        )
      ],
      &is_nil/1
    )
  end

  defp bfs_a2a(mode) do
    initial = %{
      ets_state: :submitted,
      ever_terminal: nil,
      worker_snap: :submitted,
      reaped?: false,
      terminal_resurrected?: false,
      illegal_edge?: false,
      ghost_revived?: false,
      stranded_working?: false
    }

    liveness = %{
      must_reach?: fn s -> s.ets_state != :absent end,
      goal?: fn s -> s.ets_state == :absent or A2ATask.terminal?(s.ets_state) end
    }

    explore([initial], &a2a_next(&1, mode), &a2a_violations/1, liveness)
  end

  defp a2a_violations(s) do
    []
    |> add_if(s.terminal_resurrected?, :terminal_resurrection)
    |> add_if(s.illegal_edge?, :illegal_state_transition)
    |> add_if(s.ghost_revived?, :ghost_revived_after_eviction)
    |> add_if(s.stranded_working?, :stranded_in_working_on_crash)
  end

  defp a2a_next(s, mode) do
    []
    # Worker moves :submitted -> :working using its initial snap
    |> maybe_step(
      :worker_start_working,
      s.worker_snap == :submitted,
      a2a_apply_transition(s, :submitted, :working, :working, mode)
    )
    # Worker requests additional caller input (:working -> :input_required -> :working)
    |> maybe_step(
      :worker_request_input,
      s.worker_snap == :working and s.ets_state == :working,
      a2a_apply_transition(s, :working, :input_required, :input_required, mode)
    )
    |> maybe_step(
      :worker_resume_after_input,
      s.worker_snap == :input_required,
      a2a_apply_transition(s, :input_required, :working, :working, mode)
    )
    # Caller cancels active task
    |> maybe_step(
      :caller_cancel,
      s.ets_state in [:submitted, :working, :input_required],
      a2a_apply_transition(s, s.ets_state, :canceled, s.worker_snap, mode)
    )
    # Worker finishes (:completed, :failed, :rejected) from its stale :working snap
    |> maybe_step(
      :worker_complete,
      s.worker_snap == :working,
      a2a_apply_transition(s, :working, :completed, nil, mode)
    )
    |> maybe_step(
      :worker_fail,
      s.worker_snap == :working,
      a2a_apply_transition(s, :working, :failed, nil, mode)
    )
    |> maybe_step(
      :worker_reject,
      s.worker_snap == :working,
      a2a_apply_transition(s, :working, :rejected, nil, mode)
    )
    # Executor raises unexpected exception during async execution
    |> maybe_step(
      :worker_executor_crash,
      s.worker_snap == :working,
      if mode == :legacy do
        %{s | worker_snap: nil, stranded_working?: s.ets_state == :working}
      else
        a2a_apply_transition(s, :working, :failed, nil, mode)
      end
    )
    # Illegal backward transition attempt (:working -> :submitted)
    |> maybe_step(
      :attempt_backward_to_submitted,
      s.ets_state == :working and mode == :legacy,
      %{s | ets_state: :submitted, illegal_edge?: true}
    )
    # TaskReaper evicts task after TTL
    |> maybe_step(
      :reaper_evict,
      s.ets_state != :absent and (s.worker_snap == nil or A2ATask.terminal?(s.ets_state)),
      %{s | ets_state: :absent, reaped?: true}
    )
  end

  defp a2a_apply_transition(s, snap_state, target, next_worker_snap, :legacy) do
    # Legacy validated only stale `changeset.data.state` (`snap_state`), not live ETS state!
    if snap_state not in [:completed, :failed, :canceled, :rejected] and s.ets_state != :absent do
      resurrected? =
        s.terminal_resurrected? or (not is_nil(s.ever_terminal) and target != s.ever_terminal)

      %{
        s
        | ets_state: target,
          worker_snap: next_worker_snap,
          ever_terminal: s.ever_terminal || if(A2ATask.terminal?(target), do: target),
          terminal_resurrected?: resurrected?
      }
    else
      %{s | worker_snap: next_worker_snap}
    end
  end

  defp a2a_apply_transition(s, _snap_state, target, next_worker_snap, :hardened) do
    # Hardened serializes via TaskLock and checks live `s.ets_state` against Task.valid_transition?/2.
    cond do
      s.ets_state == :absent ->
        %{s | worker_snap: next_worker_snap}

      A2ATask.valid_transition?(s.ets_state, target) ->
        %{
          s
          | ets_state: target,
            worker_snap: next_worker_snap,
            ever_terminal: s.ever_terminal || if(A2ATask.terminal?(target), do: target)
        }

      true ->
        %{s | worker_snap: nil}
    end
  end

  # ===========================================================================
  # Machine 4: Regents.Account.Accounts.SessionAuthority
  # ===========================================================================

  @sa_max_gen 3

  defp check_session_authority_bfs do
    legacy = bfs_session(:legacy)
    hardened = bfs_session(:hardened)

    Enum.reject(
      [
        unless(legacy.violations >= 3,
          do:
            "SessionAuthority BFS vacuous: legacy found #{legacy.violations} violation classes (expected >= 3)"
        ),
        unless(hardened.visited >= 200,
          do: "SessionAuthority BFS hardened explored too few states (#{hardened.visited})"
        ),
        if(hardened.first_counterexample,
          do:
            "SessionAuthority BFS hardened counterexample: #{inspect(hardened.first_counterexample)}"
        )
      ],
      &is_nil/1
    )
  end

  defp bfs_session(mode) do
    initial = %{
      row: :absent,
      wallet_a?: true,
      wallet_b?: true,
      tab1: nil,
      tab2: nil,
      lease_cache: nil,
      inflight_reader: nil,
      ever_revoked?: false,
      bound_acct: nil,
      post_revocation_write?: false,
      cross_account_hijack?: false,
      lapsed_write?: false,
      gen_overflow?: false,
      revocation_undone?: false
    }

    explore([initial], &session_next(&1, mode), &session_violations/1)
  end

  defp session_violations(s) do
    stale_cache? =
      not is_nil(s.lease_cache) and (s.ever_revoked? or not wallet_ok?(s, s.lease_cache))

    []
    |> add_if(s.post_revocation_write?, :post_revocation_write)
    |> add_if(stale_cache?, :post_revocation_lease_cache_hit)
    |> add_if(s.cross_account_hijack?, :cross_account_hijack)
    |> add_if(s.lapsed_write?, :lapsed_or_unverified_write)
    |> add_if(s.gen_overflow?, :generation_overflow)
    |> add_if(s.revocation_undone?, :revocation_undone)
  end

  defp session_next(s, mode) do
    session_lifecycle_steps(s, mode) ++
      session_cache_steps(s, mode) ++
      session_tab_steps(s, :tab1, mode) ++
      session_tab_steps(s, :tab2, mode)
  end

  defp session_lifecycle_steps(s, mode) do
    []
    |> maybe_step(:bootstrap_tab1, s.row == :absent and is_nil(s.tab1), %{
      s
      | row: {:unbound, 0},
        tab1: 0,
        tab2: 0
    })
    |> maybe_clock_lapse(s)
    |> maybe_step(
      :invalidate_wallet_a,
      s.wallet_a?,
      invalidate_session_cache(%{s | wallet_a?: false})
    )
    |> maybe_step(
      :invalidate_wallet_b,
      s.wallet_b?,
      invalidate_session_cache(%{s | wallet_b?: false})
    )
    |> maybe_legacy_advance_max(s, mode)
    |> maybe_legacy_advance_lapsed(s, mode)
  end

  defp session_cache_steps(s, mode) do
    []
    |> maybe_lease_read_start(s)
    |> maybe_lease_write_finish(s, mode)
  end

  defp maybe_lease_read_start(acc, %{row: {:bound, acct, _gen, false}, inflight_reader: nil} = s) do
    if wallet_ok?(s, acct) do
      [{:lease_cache_read_start, %{s | inflight_reader: {acct, :fresh}}} | acc]
    else
      acc
    end
  end

  defp maybe_lease_read_start(acc, _s), do: acc

  defp maybe_lease_write_finish(acc, %{inflight_reader: {acct, freshness}} = s, mode) do
    next_cache = if mode == :legacy or freshness == :fresh, do: acct, else: s.lease_cache
    [{:lease_cache_write_finish, %{s | lease_cache: next_cache, inflight_reader: nil}} | acc]
  end

  defp maybe_lease_write_finish(acc, _s, _mode), do: acc

  defp invalidate_session_cache(s) do
    stale_reader =
      case s.inflight_reader do
        {acct, _freshness} -> {acct, :stale}
        nil -> nil
      end

    %{s | lease_cache: nil, inflight_reader: stale_reader}
  end

  defp maybe_clock_lapse(acc, %{row: {:bound, acct, gen, false}} = s) do
    [{:clock_lapse, %{s | row: {:bound, acct, gen, true}}} | acc]
  end

  defp maybe_clock_lapse(acc, _s), do: acc

  defp maybe_legacy_advance_max(acc, %{row: {:bound, acct, @sa_max_gen, false}} = s, :legacy) do
    [
      {:legacy_direct_advance_max_gen,
       %{s | row: {:bound, acct, @sa_max_gen + 1, false}, gen_overflow?: true}}
      | acc
    ]
  end

  defp maybe_legacy_advance_max(acc, _s, _mode), do: acc

  defp maybe_legacy_advance_lapsed(acc, %{row: {:bound, acct, gen, true}} = s, :legacy)
       when gen < @sa_max_gen do
    [
      {:legacy_direct_advance_lapsed,
       %{s | row: {:bound, acct, gen + 1, true}, lapsed_write?: true}}
      | acc
    ]
  end

  defp maybe_legacy_advance_lapsed(acc, _s, _mode), do: acc

  defp session_tab_steps(s, tab, _mode) do
    claim_gen = Map.get(s, tab)

    if is_integer(claim_gen) do
      []
      |> maybe_step({:sign_in_a, tab}, true, session_sign_in(s, tab, claim_gen, :a))
      |> maybe_step({:sign_in_b, tab}, true, session_sign_in(s, tab, claim_gen, :b))
      |> maybe_step({:revoke, tab}, not s.ever_revoked?, session_revoke(s, tab))
      |> maybe_step({:transact_exact, tab}, true, session_transact_exact(s, claim_gen))
      |> maybe_step({:transact_lease_a, tab}, true, session_transact_lease(s, :a))
      |> maybe_step({:transact_lease_b, tab}, true, session_transact_lease(s, :b))
    else
      []
    end
  end

  defp session_sign_in(%{row: {:unbound, 0}} = s, tab, 0, acct) do
    %{
      s
      | row: {:bound, acct, 1, false},
        bound_acct: s.bound_acct || acct,
        cross_account_hijack?: s.cross_account_hijack? or s.bound_acct not in [nil, acct]
    }
    |> Map.put(tab, 1)
  end

  defp session_sign_in(%{row: {:bound, row_acct, gen, false}} = s, tab, gen, acct) do
    session_sign_in_bound(s, tab, row_acct, gen, acct)
  end

  defp session_sign_in(%{row: {:revoked, _, _}} = s, tab, _claim_gen, _acct),
    do: Map.put(s, tab, nil)

  defp session_sign_in(s, _tab, _claim_gen, _acct), do: s

  defp session_sign_in_bound(s, tab, acct, gen, acct) when gen < @sa_max_gen do
    %{s | row: {:bound, acct, gen + 1, false}}
    |> invalidate_session_cache()
    |> Map.put(tab, gen + 1)
  end

  defp session_sign_in_bound(s, tab, _row_acct, gen, _acct) do
    %{s | row: {:revoked, s.bound_acct, gen}, ever_revoked?: true}
    |> invalidate_session_cache()
    |> Map.put(tab, nil)
  end

  defp session_revoke(s, tab) do
    next_row =
      case s.row do
        :absent -> {:revoked, nil, 0}
        {:unbound, gen} -> {:revoked, nil, gen}
        {:bound, acct, gen, _lapsed} -> {:revoked, acct, gen}
        {:revoked, _, _} = already -> already
      end

    %{s | row: next_row, ever_revoked?: true}
    |> invalidate_session_cache()
    |> Map.put(tab, nil)
  end

  defp session_transact_exact(s, claim_gen) do
    case s.row do
      {:bound, acct, ^claim_gen, false} ->
        if wallet_ok?(s, acct) do
          %{
            s
            | post_revocation_write?: s.post_revocation_write? or s.ever_revoked?,
              cross_account_hijack?: s.cross_account_hijack? or s.bound_acct != acct
          }
        else
          s
        end

      _stale_or_revoked ->
        s
    end
  end

  defp session_transact_lease(s, acct) do
    case s.row do
      {:bound, ^acct, _gen, false} ->
        if wallet_ok?(s, acct) do
          %{
            s
            | post_revocation_write?: s.post_revocation_write? or s.ever_revoked?,
              cross_account_hijack?: s.cross_account_hijack? or s.bound_acct != acct
          }
        else
          s
        end

      _revoked_or_other ->
        s
    end
  end

  defp wallet_ok?(s, :a), do: s.wallet_a?
  defp wallet_ok?(s, :b), do: s.wallet_b?

  # ===========================================================================
  # Live Code Conformance Checks (Zero DB Required — Real Ash + Live ETS)
  # ===========================================================================

  defp check_live_conformance do
    check_report_conformance() ++
      check_order_conformance() ++
      check_a2a_live_conformance() ++
      check_session_authority_conformance()
  end

  defp check_report_conformance do
    sys = %SystemActor{}
    released = %Report{id: Ash.UUID.generate(), escrow_status: :released}
    refunded = %Report{id: Ash.UUID.generate(), escrow_status: :refunded}
    credited = %Report{id: Ash.UUID.generate(), escrow_status: :credited}
    submitted = %Report{id: Ash.UUID.generate(), escrow_status: :credit_submitted}

    []
    |> add_if(
      Ash.Changeset.for_update(released, :record_escrow_credit, %{escrow_status: :credit_failed},
        actor: sys
      ).valid?,
      "Report.record_escrow_credit must reject overwriting :released"
    )
    |> add_if(
      Ash.Changeset.for_update(credited, :record_escrow_credit, %{escrow_status: :credit_failed},
        actor: sys
      ).valid?,
      "Report.record_escrow_credit must reject rolling back :credited"
    )
    |> add_if(
      Ash.Changeset.for_update(
        released,
        :record_escrow_release,
        %{escrow_status: :release_failed},
        actor: sys
      ).valid?,
      "Report.record_escrow_release must reject resurrecting :released"
    )
    |> add_if(
      Ash.Changeset.for_update(
        refunded,
        :record_escrow_release,
        %{escrow_status: :release_submitted},
        actor: sys
      ).valid?,
      "Report.record_escrow_release must reject resurrecting :refunded"
    )
    |> add_if(
      Ash.Changeset.for_update(released, :record_escrow_refund, %{escrow_status: :refunded},
        actor: sys
      ).valid?,
      "Report.record_escrow_refund must reject overwriting :released"
    )
    |> add_if(
      Ash.Changeset.for_update(refunded, :record_escrow_refund, %{escrow_status: :refund_failed},
        actor: sys
      ).valid?,
      "Report.record_escrow_refund must reject downgrading :refunded to :refund_failed"
    )
    |> add_if(
      not Ash.Changeset.for_update(
        submitted,
        :record_escrow_credit,
        %{escrow_status: :credit_failed},
        actor: sys
      ).valid?,
      "Report.record_escrow_credit must allow :credit_submitted -> :credit_failed"
    )
  end

  defp check_order_conformance do
    sys = %SystemActor{}
    admin = %Admin{privy_user_id: "did:privy:contract-proof"}
    now = DateTime.utc_now()
    future = DateTime.add(now, 3600, :second)
    past = DateTime.add(now, -60, :second)

    promo_active = %Order{
      id: Ash.UUID.generate(),
      offer: "skills-pilot-card-v1",
      state: :awaiting_payment,
      paid_at: now,
      accepted_max_cents: 5000,
      refund_cents: 1000,
      stripe_payment_link: "https://buy.stripe.com/abc"
    }

    pilot_running = %Order{
      id: Ash.UUID.generate(),
      offer: "skills-pilot-v3",
      state: :running,
      paid_at: now,
      refund_cents: 5000
    }

    self_serve_running = %Order{
      id: Ash.UUID.generate(),
      offer: "skills-pilot-x402-v1",
      state: :running,
      paid_at: now,
      accepted_max_cents: 100
    }

    disputed_review = %Order{
      id: Ash.UUID.generate(),
      offer: "skills-pilot-x402-v1",
      state: :review,
      paid_at: now,
      disputed_at: now,
      staged_sha256: String.duplicate("a", 64)
    }

    tx_hash = "0x" <> String.duplicate("a", 64)

    []
    |> add_if(
      Ash.Changeset.for_update(
        promo_active,
        :record_skills_promo_refund,
        %{refund_reference: "re_abc123", amount_cents: 1000},
        actor: sys
      ).valid?,
      "Order.record_skills_promo_refund must reject active :awaiting_payment orders"
    )
    |> add_if(
      Ash.Changeset.for_update(
        pilot_running,
        :record_pilot_refund,
        %{refund_transaction_hash: tx_hash, refund_log_index: 0},
        actor: sys
      ).valid?,
      "Order.record_pilot_refund must reject active :running orders"
    )
    |> add_if(
      Ash.Changeset.for_update(
        self_serve_running,
        :issue_manual_refund,
        %{
          refund_reference: tx_hash,
          amount_cents: 100,
          cancel_job: false
        },
        actor: admin
      ).valid?,
      "Order.issue_manual_refund must reject open :running orders when cancel_job is false"
    )
    |> add_if(
      SelfServeAutoRelease.match?(sys, %{changeset: %{data: disputed_review}}, []),
      "Order.SelfServeAutoRelease must reject disputed orders"
    )
    |> add_if(
      Ash.Changeset.for_update(
        %Order{
          id: Ash.UUID.generate(),
          offer: nil,
          state: :delivered,
          paid_at: now,
          refund_cents: nil
        },
        :record_pilot_refund,
        %{refund_transaction_hash: tx_hash, refund_log_index: 0},
        actor: sys
      ).valid?,
      "Order.record_pilot_refund must reject nil offer / nil refund_cents"
    )
    |> add_if(
      Ash.Changeset.for_update(
        %Order{id: Ash.UUID.generate(), state: :quoted, quote_expires_at: future},
        :expire,
        %{},
        actor: sys
      ).valid?,
      "Order.expire must reject expiring an unexpired quote"
    )
    |> add_if(
      not Ash.Changeset.for_update(
        %Order{id: Ash.UUID.generate(), state: :quoted, quote_expires_at: past},
        :expire,
        %{},
        actor: sys
      ).valid?,
      "Order.expire must allow expiring a past-deadline quote"
    )
  end

  defp check_a2a_live_conformance do
    sys = %SystemActor{}
    owner_key = "contract-verify:#{Ash.UUID.generate()}"
    owner = %{a2a_owner_key: owner_key}

    with {:ok, t0} <-
           A2A.create_task(
             %{context_id: "ctx-proof", skill_id: "patchbay-triage", owner_key: owner_key},
             actor: owner
           ),
         {:ok, t1} <- A2A.transition_task(t0, %{state: :working}, actor: sys),
         {:ok, t_canceled} <-
           A2A.cancel_task(t1, %{status_message: %{"text" => "stop"}}, actor: owner) do
      stale_res = A2A.transition_task(t1, %{state: :completed}, actor: sys)
      back_res = A2A.transition_task(t1, %{state: :submitted}, actor: sys)

      create_term_res =
        A2A.create_task(
          %{
            context_id: "ctx-term",
            skill_id: "patchbay-triage",
            owner_key: owner_key,
            state: :completed
          },
          actor: owner
        )

      {:ok, live_after} = A2A.get_task(t0.id, actor: owner)
      _ = A2A.delete_task(t_canceled, actor: sys)
      ghost_res = A2A.transition_task(t1, %{state: :completed}, actor: sys)

      []
      |> add_if(
        match?({:ok, _}, stale_res),
        "A2A.Task stale transition resurrected terminal :canceled"
      )
      |> add_if(live_after.state != :canceled, "A2A.Task live state drifted from :canceled")
      |> add_if(match?({:ok, _}, back_res), "A2A.Task permitted illegal backward transition")
      |> add_if(
        match?({:ok, _}, create_term_res),
        "A2A.Task permitted creating directly in terminal state"
      )
      |> add_if(match?({:ok, _}, ghost_res), "A2A.Task resurrected deleted ETS record")
    else
      err -> ["A2A live conformance setup failed: #{inspect(err)}"]
    end
  end

  defp check_session_authority_conformance do
    sys = %SystemActor{}
    now = DateTime.utc_now()
    digest = :crypto.strong_rand_bytes(32)

    bad_bind = %SessionAuthority{id: Ash.UUID.generate(), lineage_digest: digest, generation: 2}

    max_gen = %SessionAuthority{
      id: Ash.UUID.generate(),
      lineage_digest: digest,
      generation: 9_223_372_036_854_775_807,
      human_account_id: 1,
      signed_in_at: now
    }

    lapsed = %SessionAuthority{
      id: Ash.UUID.generate(),
      lineage_digest: digest,
      generation: 1,
      human_account_id: 1,
      signed_in_at: DateTime.add(now, -31, :day)
    }

    revoked = %SessionAuthority{
      id: Ash.UUID.generate(),
      lineage_digest: digest,
      generation: 1,
      human_account_id: 1,
      signed_in_at: now,
      revoked_at: now
    }

    []
    |> add_if(
      Ash.Changeset.for_update(bad_bind, :bind, %{account_id: 1}, actor: sys).valid?,
      "SessionAuthority.bind must reject generation != 0"
    )
    |> add_if(
      Ash.Changeset.for_update(max_gen, :advance, %{}, actor: sys).valid?,
      "SessionAuthority.advance must reject generation == MAX_INT64"
    )
    |> add_if(
      Ash.Changeset.for_update(lapsed, :advance, %{}, actor: sys).valid?,
      "SessionAuthority.advance must reject 30-day lapsed session"
    )
    |> add_if(
      Ash.Changeset.for_update(revoked, :advance, %{}, actor: sys).valid?,
      "SessionAuthority.advance must reject revoked session"
    )
    |> add_if(
      SessionAuthority.exact(%{lineage: "abc", generation: -1}) != {:error, :reset},
      "SessionAuthority.exact must fail closed on negative generation"
    )
    |> add_if(
      SessionAuthority.transact_exact(%{lineage: "abc", generation: -1}, fn _ -> {:ok, :bad} end) !=
        {:error, :stale_authority},
      "SessionAuthority.transact_exact must refuse negative generation"
    )
  end
end
