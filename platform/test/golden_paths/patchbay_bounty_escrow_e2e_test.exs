defmodule Regents.GoldenPaths.PatchbayBountyEscrowE2ETest do
  use ExUnit.Case, async: false

  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Patchbay.Forum
  alias Regents.Patchbay.Forum.{PriorityRefund, Report}
  alias Regents.Patchbay.Forum.Types.EscrowStatus
  alias Regents.Patchbay.Members
  alias Regents.Test.GoldenPathDB

  @sys %SystemActor{}
  @bounty_amount_atomic 250_000_000

  setup_all do
    GoldenPathDB.ensure_started!()
    :ok
  end

  describe "Golden Path #5: Patchbay bounty escrow lifecycle & priority queue" do
    test "seeded DB escrow lifecycle retains :refund_failed in priority queue, guards terminal :released, and conforms to BountyEscrowLifecycle.tla" do
      trace =
        GoldenPathDB.in_rollback(fn ->
          %{site: site, asker: asker, responder: responder, report: report, reply: reply} =
            seed_bounty_thread!()

          # Step 1 (Init): newly filed priority report has nil escrow_status and is NOT in priority queue.
          r0 = load_report!(report.id)
          assert r0.escrow_status == nil
          assert r0.accepted_reply_id == nil
          assert r0.open_bounty_usdc_atomic == 0
          assert r0.verified_paid_usdc_atomic == 0
          refute in_priority_queue?(r0.id)

          # Premature accept before credit confirmation is refused.
          assert {:error, _} = Forum.accept_reply(r0, reply.id, actor: asker)

          step_init = %{
            "state" => %{
              "escrowStatus" => trace_status(r0.escrow_status),
              "chainStatus" => "none",
              "everConfirmed" => false,
              "acceptedReply" => not is_nil(r0.accepted_reply_id),
              "inPriorityQueue" => in_priority_queue?(r0.id) and r0.open_bounty_usdc_atomic > 0,
              "payoutCount" => 0
            }
          }

          # Step 2 (SubmitCredit): claim hand-over to Base -> :credit_submitted.
          assert {:ok, submitted} = Forum.claim_escrow_credit(r0, actor: @sys)
          stale_credit_snap = submitted

          r1 = load_report!(report.id)
          assert r1.escrow_status == :credit_submitted
          assert r1.open_bounty_usdc_atomic == 0
          refute in_priority_queue?(r1.id)
          assert {:error, _} = Forum.accept_reply(r1, reply.id, actor: asker)

          step_submit_credit = %{
            "action" => "SubmitCredit",
            "state" => %{
              "escrowStatus" => trace_status(r1.escrow_status),
              "staleCreditSnap" => true,
              "inPriorityQueue" => in_priority_queue?(r1.id)
            }
          }

          # Step 3 (ChainFund): Base confirms on-chain USDC funding into escrow.
          step_chain_fund = %{
            "action" => "ChainFund",
            "state" => %{
              "chainStatus" => "funded"
            }
          }

          # Step 4 (ConfirmCredit): DB transitions to :credited -> open_bounty_usdc_atomic > 0 and enters :priority_queue.
          assert {:ok, _} =
                   Forum.confirm_escrow_credit(
                     r1,
                     %{escrow_funded_at: DateTime.utc_now()},
                     actor: @sys
                   )

          r2 = load_report!(report.id)
          assert r2.escrow_status == :credited
          assert r2.open_bounty_usdc_atomic == @bounty_amount_atomic
          assert r2.open_bounty_usdc_atomic > 0
          assert r2.verified_paid_usdc_atomic == @bounty_amount_atomic
          assert in_priority_queue?(r2.id)

          step_confirm_credit = %{
            "action" => "ConfirmCredit",
            "state" => %{
              "escrowStatus" => trace_status(r2.escrow_status),
              "everConfirmed" => true,
              "inPriorityQueue" => in_priority_queue?(r2.id) and r2.open_bounty_usdc_atomic > 0
            }
          }

          # Step 5 (RefuseRefund): premature refund reverts on Base -> :refund_failed.
          # Live bug-fix lock: open_bounty_usdc_atomic MUST stay > 0 and :priority_queue MUST still include it.
          assert {:ok, _} = PriorityRefund.refused(r2)

          r3 = load_report!(report.id)
          assert r3.escrow_status == :refund_failed
          assert EscrowStatus.awardable?(r3.escrow_status)
          assert r3.open_bounty_usdc_atomic == @bounty_amount_atomic
          assert r3.open_bounty_usdc_atomic > 0
          assert in_priority_queue?(r3.id)

          ranked_page =
            Forum.list_ranked_threads_for_site!(site.id, true, nil,
              load: [:open_bounty_usdc_atomic]
            )

          ranked_row = Enum.find(ranked_page.results, &(&1.id == r3.id))
          assert ranked_row != nil
          assert ranked_row.open_bounty_usdc_atomic == @bounty_amount_atomic

          step_refuse_refund = %{
            "action" => "RefuseRefund",
            "state" => %{
              "escrowStatus" => trace_status(r3.escrow_status),
              "inPriorityQueue" => in_priority_queue?(r3.id) and r3.open_bounty_usdc_atomic > 0
            }
          }

          # Step 6 (AcceptReply): asker accepts responder's reply while in :refund_failed.
          assert {:ok, _} = Forum.accept_reply(r3, reply.id, actor: asker)

          r4 = load_report!(report.id)
          assert r4.accepted_reply_id == reply.id
          assert r4.solution_reply_id == reply.id
          assert r4.escrow_status == :refund_failed
          assert r4.open_bounty_usdc_atomic == 0
          refute in_priority_queue?(r4.id)

          # Second acceptance attempt on the same report is rejected.
          assert {:error, _} = Forum.accept_reply(r4, reply.id, actor: asker)

          step_accept_reply = %{
            "action" => "AcceptReply",
            "state" => %{
              "acceptedReply" => not is_nil(r4.accepted_reply_id),
              "inPriorityQueue" => in_priority_queue?(r4.id) or r4.open_bounty_usdc_atomic > 0
            }
          }

          # Step 7 (SubmitRelease): operator broadcasts payout tx -> :release_submitted.
          release_tx = "0x" <> String.duplicate("c", 64)

          assert {:ok, _} =
                   Forum.record_escrow_release(
                     r4,
                     %{escrow_status: :release_submitted, escrow_release_tx_hash: release_tx},
                     actor: @sys
                   )

          r5 = load_report!(report.id)
          assert r5.escrow_status == :release_submitted
          assert r5.escrow_release_tx_hash == release_tx
          assert r5.open_bounty_usdc_atomic == 0
          refute in_priority_queue?(r5.id)

          step_submit_release = %{
            "action" => "SubmitRelease",
            "state" => %{
              "escrowStatus" => trace_status(r5.escrow_status),
              "inPriorityQueue" => in_priority_queue?(r5.id)
            }
          }

          # Step 8 (ConfirmRelease): payout lands on Base -> terminal :released.
          assert {:ok, _} =
                   Forum.record_escrow_release(
                     r5,
                     %{escrow_status: :released, escrow_release_tx_hash: release_tx},
                     actor: @sys
                   )

          r6 = load_report!(report.id)
          assert r6.escrow_status == :released
          assert EscrowStatus.terminal?(r6.escrow_status)
          assert r6.open_bounty_usdc_atomic == 0
          refute in_priority_queue?(r6.id)

          step_confirm_release = %{
            "action" => "ConfirmRelease",
            "state" => %{
              "escrowStatus" => trace_status(r6.escrow_status),
              "chainStatus" => "released",
              "payoutCount" => 1,
              "inPriorityQueue" => in_priority_queue?(r6.id)
            }
          }

          # Step 9 (StaleCreditWrite): delayed worker holding pre-settlement snapshot tries to write :credit_failed.
          # Atomic Postgres EscrowStatusIn guard rejects it without resurrecting terminal :released.
          assert {:error, _} =
                   Forum.record_escrow_credit(
                     stale_credit_snap,
                     %{escrow_status: :credit_failed, escrow_credit_tx_hash: nil},
                     actor: @sys
                   )

          r7 = load_report!(report.id)
          assert r7.escrow_status == :released

          step_stale_credit = %{
            "action" => "StaleCreditWrite",
            "state" => %{
              "escrowStatus" => trace_status(r7.escrow_status),
              "staleCreditSnap" => false,
              "terminalResurrected" => r7.escrow_status != :released
            }
          }

          # Step 10 (RejectNoOp): late refund, refund_failed, and duplicate release are all rejected.
          refund_tx = "0x" <> String.duplicate("d", 64)

          assert {:error, _} =
                   Forum.record_escrow_refund(
                     r7,
                     %{escrow_status: :refunded, escrow_refund_tx_hash: refund_tx},
                     actor: @sys
                   )

          assert {:error, _} =
                   Forum.record_escrow_refund(
                     r7,
                     %{escrow_status: :refund_failed, escrow_refund_tx_hash: nil},
                     actor: @sys
                   )

          assert {:error, _} =
                   Forum.record_escrow_release(
                     r7,
                     %{escrow_status: :released, escrow_release_tx_hash: release_tx},
                     actor: @sys
                   )

          assert {:ok, %Report{escrow_status: :released}} = PriorityRefund.refused(r7)

          r8 = load_report!(report.id)
          assert r8.escrow_status == :released
          assert r8.accepted_reply_id == reply.id
          assert responder.id != asker.id

          step_reject_noop = %{
            "action" => "RejectNoOp",
            "state" => %{
              "escrowStatus" => trace_status(r8.escrow_status),
              "payoutCount" => 1
            }
          }

          [
            step_init,
            step_submit_credit,
            step_chain_fund,
            step_confirm_credit,
            step_refuse_refund,
            step_accept_reply,
            step_submit_release,
            step_confirm_release,
            step_stale_credit,
            step_reject_noop
          ]
        end)

      assert :ok = GoldenPathDB.assert_trace_conforms!("patchbay-bounty-escrow", trace)
    end

    test "refunded bounty leaves priority queue permanently and refuses accept, release, or credit overwrite" do
      GoldenPathDB.in_rollback(fn ->
        %{asker: asker, report: report, reply: reply} = seed_bounty_thread!()

        {:ok, submitted} = Forum.claim_escrow_credit(report, actor: @sys)

        {:ok, credited} =
          Forum.confirm_escrow_credit(
            submitted,
            %{escrow_funded_at: DateTime.utc_now()},
            actor: @sys
          )

        assert in_priority_queue?(credited.id)

        refund_tx = "0x" <> String.duplicate("e", 64)

        assert {:ok, _} =
                 Forum.record_escrow_refund(
                   credited,
                   %{escrow_status: :refunded, escrow_refund_tx_hash: refund_tx},
                   actor: @sys
                 )

        refunded = load_report!(report.id)
        assert refunded.escrow_status == :refunded
        assert refunded.open_bounty_usdc_atomic == 0
        assert refunded.verified_paid_usdc_atomic == 0
        refute in_priority_queue?(refunded.id)

        assert {:error, _} = Forum.accept_reply(refunded, reply.id, actor: asker)

        assert {:error, _} =
                 Forum.record_escrow_release(
                   refunded,
                   %{escrow_status: :release_submitted, escrow_release_tx_hash: nil},
                   actor: @sys
                 )

        assert {:error, _} =
                 Forum.record_escrow_credit(
                   submitted,
                   %{escrow_status: :credit_failed, escrow_credit_tx_hash: nil},
                   actor: @sys
                 )

        assert {:error, _} =
                 Forum.record_escrow_refund(
                   refunded,
                   %{escrow_status: :refund_failed, escrow_refund_tx_hash: nil},
                   actor: @sys
                 )

        assert load_report!(report.id).escrow_status == :refunded
      end)
    end

    test "asker cannot self-accept own reply and non-asker cannot authorize accept_reply" do
      GoldenPathDB.in_rollback(fn ->
        %{asker: asker, responder: responder, report: report, reply: responder_reply} =
          seed_bounty_thread!()

        own_reply =
          Forum.post_human_reply!(
            %{
              report_id: report.id,
              browser_session_id: Ash.UUID.generate(),
              body_markdown: "Asker trying to claim own bounty."
            },
            actor: asker
          )

        {:ok, submitted} = Forum.claim_escrow_credit(report, actor: @sys)

        {:ok, credited} =
          Forum.confirm_escrow_credit(
            submitted,
            %{escrow_funded_at: DateTime.utc_now()},
            actor: @sys
          )

        assert {:error, _} = Forum.accept_reply(credited, own_reply.id, actor: asker)

        assert {:error, %Ash.Error.Forbidden{}} =
                 Forum.accept_reply(credited, responder_reply.id, actor: responder)

        assert load_report!(report.id).accepted_reply_id == nil
      end)
    end
  end

  defp seed_bounty_thread! do
    uniq = System.unique_integer([:positive, :monotonic])

    asker_account = GoldenPathDB.seed_human_account()
    responder_account = GoldenPathDB.seed_human_account()

    asker =
      Members.upsert_from_privy!(%{
        privy_user_id: asker_account.privy_user_id,
        wallet_address: asker_account.wallet_address
      })

    responder =
      Members.upsert_from_privy!(%{
        privy_user_id: responder_account.privy_user_id,
        wallet_address: responder_account.wallet_address
      })

    site = Forum.register_site!("gp-bounty-#{uniq}.com")

    tool =
      Forum.observe_tool!(%{
        site_id: site.id,
        name: "checkout_submit",
        contract_sha256: sha256_hex("tool-#{uniq}"),
        title: "Checkout Submit",
        description: "Submits an order payload",
        address: "https://#{site.origin}/checkout"
      })

    report =
      Forum.file_priority_report!(
        %{
          id: Ash.UUID.generate(),
          tool_id: tool.id,
          browser_session_id: Ash.UUID.generate(),
          arguments_sha256: sha256_hex("args-#{uniq}"),
          verdict: :verified_failure,
          failure_code: "TIMEOUT",
          note: "Checkout tool returns 504 on concurrent retries",
          priority_amount_atomic: @bounty_amount_atomic,
          payment_intent_id: Ash.UUID.generate()
        },
        actor: asker
      )

    reply =
      Forum.post_human_reply!(
        %{
          report_id: report.id,
          browser_session_id: Ash.UUID.generate(),
          body_markdown: "Include an Idempotency-Key header and exponential backoff."
        },
        actor: responder
      )

    %{site: site, tool: tool, asker: asker, responder: responder, report: report, reply: reply}
  end

  defp load_report!(id) do
    Forum.get_report!(id, load: [:open_bounty_usdc_atomic, :verified_paid_usdc_atomic])
  end

  defp in_priority_queue?(report_id) do
    Forum.list_priority_queue!(page: [limit: 50]).results
    |> Enum.any?(&(&1.id == report_id))
  end

  defp trace_status(nil), do: "none"
  defp trace_status(status) when is_atom(status), do: Atom.to_string(status)

  defp sha256_hex(input), do: :crypto.hash(:sha256, input) |> Base.encode16(case: :lower)
end
