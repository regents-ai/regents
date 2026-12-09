defmodule Regents.Patchbay.ReleaseAcceptedBountyRecoveryTest do
  use ExUnit.Case, async: false

  import Ecto.Query

  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Patchbay.Forum
  alias Regents.Patchbay.Forum.ReleaseAcceptedBounty
  alias Regents.Patchbay.Members
  alias Regents.Test.GoldenPathDB

  @sys %SystemActor{}
  @old_hash "0x" <> String.duplicate("a", 64)
  @new_hash "0x" <> String.duplicate("b", 64)
  @old_raw "0x02f801"
  @new_raw "0x02f802"

  defmodule FakeEscrow do
    def post(_report_id), do: Process.get(:fake_escrow_post, {:ok, %{status: :funded}})
    def outcome(_hash), do: Process.get(:fake_escrow_outcome, {:error, :not_landed})
    def operator_nonce, do: Process.get(:fake_escrow_nonce, {:ok, 7})

    def prepare_release(report_id, wallet, opts \\ []) do
      send(self(), {:prepare_release, report_id, wallet, opts})
      Process.get(:fake_escrow_prepare)
    end

    def broadcast_signed(raw) do
      send(self(), {:broadcast_signed, raw})
      Process.get(:fake_escrow_broadcast, :ok)
    end
  end

  setup_all do
    GoldenPathDB.ensure_started!()
    :ok
  end

  test "inside the 5-minute window, rebroadcasts the same bytes without re-signing" do
    GoldenPathDB.in_rollback(fn ->
      %{report: report, reply: reply, responder: responder, job: job} =
        seed_submitted_payout!(
          deadline: System.os_time(:second) + 120,
          nonce: 7
        )

      Process.put(:fake_escrow_outcome, {:error, :not_landed})

      assert {:snooze, 10} = ReleaseAcceptedBounty.perform_with(job, FakeEscrow)
      assert_received {:broadcast_signed, @old_raw}
      refute_received {:prepare_release, _, _, _}

      reloaded = Forum.get_report!(report.id, actor: @sys)
      assert reloaded.accepted_reply_id == reply.id
      assert reloaded.escrow_status == :release_submitted
      assert reloaded.escrow_release_tx_hash == @old_hash
      assert responder.wallet_address != nil
    end)
  end

  test "after the 5-minute window with nonce unused, re-signs at the same nonce and broadcasts" do
    GoldenPathDB.in_rollback(fn ->
      %{report: report, responder: responder, job: job} =
        seed_submitted_payout!(
          deadline: System.os_time(:second) - 30,
          nonce: 7
        )

      Process.put(:fake_escrow_outcome, {:error, :not_landed})
      Process.put(:fake_escrow_nonce, {:ok, 7})
      Process.put(:fake_escrow_prepare, {:ok, %{raw: @new_raw, hash: @new_hash, nonce: 7}})

      assert {:snooze, 10} = ReleaseAcceptedBounty.perform_with(job, FakeEscrow)

      wallet = responder.wallet_address
      assert_received {:prepare_release, report_id, ^wallet, [nonce: 7]}
      assert report_id == report.id
      assert_received {:broadcast_signed, @new_raw}

      reloaded = Forum.get_report!(report.id, actor: @sys)
      assert reloaded.escrow_status == :release_submitted
      assert reloaded.escrow_release_tx_hash == @new_hash

      updated_job = reload_job!(job.id)
      assert updated_job.meta["escrow_release_raw_transaction"] == @new_raw
      assert updated_job.meta["escrow_release_nonce"] == 7
      assert updated_job.meta["escrow_release_broadcast_deadline"] > System.os_time(:second)
    end)
  end

  test "after the 5-minute window with nonce already consumed by another tx, re-signs with a fresh pending nonce" do
    GoldenPathDB.in_rollback(fn ->
      %{report: report, responder: responder, job: job} =
        seed_submitted_payout!(
          deadline: System.os_time(:second) - 30,
          nonce: 7
        )

      Process.put(:fake_escrow_outcome, {:error, :not_landed})
      Process.put(:fake_escrow_nonce, {:ok, 9})
      Process.put(:fake_escrow_prepare, {:ok, %{raw: @new_raw, hash: @new_hash, nonce: 9}})

      assert {:snooze, 10} = ReleaseAcceptedBounty.perform_with(job, FakeEscrow)

      wallet = responder.wallet_address
      assert_received {:prepare_release, report_id, ^wallet, []}
      assert report_id == report.id
      assert_received {:broadcast_signed, @new_raw}

      reloaded = Forum.get_report!(report.id, actor: @sys)
      assert reloaded.escrow_status == :release_submitted
      assert reloaded.escrow_release_tx_hash == @new_hash

      updated_job = reload_job!(job.id)
      assert updated_job.meta["escrow_release_nonce"] == 9
    end)
  end

  test "retry_reverted recovers a discarded :release_failed payout whose tx expired unlanded and restores retry budget" do
    GoldenPathDB.in_rollback(fn ->
      %{report: report, job: job} =
        seed_submitted_payout!(
          deadline: System.os_time(:second) - 600,
          nonce: 7,
          status: :release_failed,
          job_state: "discarded",
          attempt: 15,
          max_attempts: 15
        )

      Process.put(:fake_escrow_outcome, {:error, :not_landed})
      Process.put(:fake_escrow_nonce, {:ok, 10})

      assert {:ok, updated} = ReleaseAcceptedBounty.retry_reverted(report, FakeEscrow)
      assert updated.escrow_release_tx_hash == nil
      assert updated.escrow_status == :release_failed

      revived = reload_job!(job.id)
      assert revived.state == "available"
      assert revived.max_attempts >= 20
      assert revived.meta["escrow_release_recovered"] == true
      refute Map.has_key?(revived.meta, "escrow_release_raw_transaction")
      refute Map.has_key?(revived.meta, "escrow_release_broadcast_deadline")
      refute Map.has_key?(revived.meta, "escrow_release_nonce")
    end)
  end

  defp seed_submitted_payout!(opts) do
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

    site = Forum.register_site!("pb-payout-#{uniq}.com")

    tool =
      Forum.observe_tool!(%{
        site_id: site.id,
        name: "payout_tool",
        contract_sha256: sha256("tool-#{uniq}"),
        title: "Payout Tool",
        description: "Tests bounty payout retry",
        address: "https://#{site.origin}/tool"
      })

    report =
      Forum.file_priority_report!(
        %{
          id: Ash.UUID.generate(),
          tool_id: tool.id,
          browser_session_id: Ash.UUID.generate(),
          arguments_sha256: sha256("args-#{uniq}"),
          verdict: :verified_failure,
          failure_code: "TIMEOUT",
          note: "Bounty payout recovery test",
          priority_amount_atomic: 100_000_000,
          payment_intent_id: Ash.UUID.generate()
        },
        actor: asker
      )

    reply =
      Forum.post_human_reply!(
        %{
          report_id: report.id,
          browser_session_id: Ash.UUID.generate(),
          body_markdown: "Verified answer."
        },
        actor: responder
      )

    {:ok, submitted} = Forum.claim_escrow_credit(report, actor: @sys)

    {:ok, credited} =
      Forum.confirm_escrow_credit(submitted, %{escrow_funded_at: DateTime.utc_now()}, actor: @sys)

    {:ok, accepted} =
      Forum.accept_reply(credited, reply.id, actor: asker, load: [accepted_reply: [:author]])

    {:ok, job} = Oban.insert(ReleaseAcceptedBounty.new_payout(accepted))

    status = Keyword.get(opts, :status, :release_submitted)

    {:ok, released_report} =
      Forum.record_escrow_release(
        accepted,
        %{escrow_status: status, escrow_release_tx_hash: @old_hash},
        actor: @sys
      )

    %{repo: repo, prefix: prefix} = Oban.config()

    meta = %{
      "escrow_release_raw_transaction" => @old_raw,
      "escrow_release_broadcast_deadline" => Keyword.fetch!(opts, :deadline),
      "escrow_release_nonce" => Keyword.fetch!(opts, :nonce)
    }

    job_state = Keyword.get(opts, :job_state, "executing")
    attempt = Keyword.get(opts, :attempt, 2)
    max_attempts = Keyword.get(opts, :max_attempts, 15)

    {1, [updated_job]} =
      from(j in Oban.Job, where: j.id == ^job.id, select: j)
      |> repo.update_all(
        [
          set: [
            meta: meta,
            state: job_state,
            attempt: attempt,
            max_attempts: max_attempts
          ]
        ],
        prefix: prefix
      )

    %{report: released_report, reply: reply, responder: responder, job: updated_job}
  end

  defp reload_job!(id) do
    %{repo: repo, prefix: prefix} = Oban.config()
    repo.get!(Oban.Job, id, prefix: prefix)
  end

  defp sha256(input), do: :crypto.hash(:sha256, input) |> Base.encode16(case: :lower)
end
