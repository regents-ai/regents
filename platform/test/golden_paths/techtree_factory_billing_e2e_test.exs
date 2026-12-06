defmodule Regents.GoldenPaths.TechtreeFactoryBillingE2ETest do
  @moduledoc """
  Seeded-PostgreSQL E2E and live TLA+ trace conformance suite for Golden Path #4
  (`techtree-factory-billing`: full managed pilot billing, dual-approval gate,
  material replacement approval invalidation, factory claim/stage/handoff
  delivery creating a real `techtree_app.projects` row, closed-state refund
  enforcement, shared operator Bearer auth, `AgentBodyReader` limits, and
  `Experiments.api_payload/2`).
  """

  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias Regents.Account.Actors.{Admin, Human}
  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Techtree.{Experiments, Factory, Projects}
  alias Regents.Techtree.Factory.PilotTrace
  alias Regents.Techtree.Projects.Package
  alias Regents.Test.GoldenPathDB
  alias RegentsWeb.Account.AgentBodyReader
  alias RegentsWeb.Endpoint

  @moduletag :golden_path

  @sys %SystemActor{}
  @treasury_wallet "0x9999999999999999999999999999999999999999"
  @operator_token "gp-factory-operator-secret-1206"

  setup_all do
    GoldenPathDB.ensure_started!()
    :ok
  end

  setup do
    founder_privy_id = "did:privy:gp_founder_#{System.unique_integer([:positive, :monotonic])}"
    existing_admins = Application.get_env(:regents, :admins, [])

    env_overrides = [
      admins: [founder_privy_id | existing_admins],
      techtree_pilot_founder_privy_id: founder_privy_id,
      techtree_pilot_treasury: @treasury_wallet,
      techtree_factory_operator_token: @operator_token,
      read_only: false
    ]

    for {key, value} <- env_overrides do
      previous = Application.fetch_env(:regents, key)
      Application.put_env(:regents, key, value)

      on_exit(fn ->
        case previous do
          {:ok, old} -> Application.put_env(:regents, key, old)
          :error -> Application.delete_env(:regents, key)
        end
      end)
    end

    {:ok, founder: %Admin{privy_user_id: founder_privy_id}}
  end

  describe "Golden Path #4: seeded DB pilot lifecycle & OrderPilotLifecycle conformance" do
    test "full pilot billing, delivery, refund lifecycle conforms to OrderPilotLifecycle",
         %{founder: founder} do
      payment_tx = "0x" <> String.duplicate("1", 64)
      refund_tx = "0x" <> String.duplicate("2", 64)
      second_refund_tx = "0x" <> String.duplicate("3", 64)

      trace =
        GoldenPathDB.in_rollback(fn ->
          account = GoldenPathDB.seed_human_account()
          human = Human.for_account(account)

          # Step 0: Intake (`:open_pilot`)
          assert {:ok, order0} =
                   Factory.open_pilot(
                     %{
                       human_account_id: account.id,
                       request_id: Ecto.UUID.generate(),
                       payer_wallet: account.wallet_address,
                       lane: :skills,
                       title: "Golden Path Skills Pilot",
                       success: "Verify held-out Skill uplift under strict diagnostic refund terms",
                       customer_company: "Regents QA Labs",
                       customer_contact_name: "Alice Operator",
                       customer_contact_email: "alice@example.com"
                     },
                     actor: founder
                   )

          assert order0.state == :intake
          assert order0.offer == "skills-pilot-v3"
          assert order0.accepted_max_cents == 14_900
          assert order0.diagnostic_fee_cents == 2_000
          assert is_nil(order0.paid_at)

          # Refund on unpaid intake order must be rejected
          assert {:error, _} =
                   Factory.record_pilot_refund(
                     order0,
                     %{refund_transaction_hash: refund_tx, refund_log_index: 0},
                     actor: @sys,
                     rollback_on_error?: false
                   )

          steps = [%{"state" => observe_pilot(order0)}]

          # Step 1: Send invoice (`:intake` -> `:awaiting_payment`)
          assert {:ok, order1} = Factory.send_pilot_invoice(order0, actor: founder)
          assert order1.state == :awaiting_payment
          assert order1.treasury_wallet == @treasury_wallet
          assert not is_nil(order1.invoice_sent_at)

          steps = steps ++ [%{"action" => "SendInvoice", "state" => observe_pilot(order1)}]

          # Step 2: Record verified payment receipt (sets `paid_at`, keeps `:awaiting_payment`)
          assert {:ok, order2} =
                   Factory.record_pilot_receipt(
                     order1,
                     %{payment_transaction_hash: payment_tx, payment_log_index: 3},
                     actor: @sys
                   )

          assert order2.state == :awaiting_payment
          assert not is_nil(order2.paid_at)
          assert order2.payment_transaction_hash == payment_tx

          steps = steps ++ [%{"action" => "RecordPayment", "state" => observe_pilot(order2)}]

          # Negative check: starting pilot before payment & materials approvals must fail
          assert {:error, _} =
                   Factory.record_start(
                     order2,
                     %{cogs_cap_cents: 600},
                     actor: founder,
                     rollback_on_error?: false
                   )

          reloaded2 = Factory.get_admin_pilot!(order2.id, actor: founder)
          assert is_nil(reloaded2.started_at)

          steps = steps ++ [%{"action" => "RejectNoOp", "state" => observe_pilot(reloaded2)}]

          # Step 3: Approve payment
          assert {:ok, order3} = Factory.approve_pilot_payment(order2, actor: founder)
          assert not is_nil(order3.payment_approved_at)

          # Negative check: starting with payment approved but no materials approved must still fail
          assert {:error, _} =
                   Factory.record_start(
                     order3,
                     %{cogs_cap_cents: 600},
                     actor: founder,
                     rollback_on_error?: false
                   )

          steps = steps ++ [%{"action" => "ApprovePayment", "state" => observe_pilot(order3)}]

          # Step 4: Upload materials v1 and approve materials
          mat_v1 = valid_skills_pilot_tgz("v1")

          assert {:ok, order_mat1} =
                   Factory.submit_pilot_materials(order3.id, Base.encode64(mat_v1), actor: human)

          assert order_mat1.material_sha256 == Package.sha256(mat_v1)
          assert is_nil(order_mat1.materials_approved_at)

          assert {:ok, order4} = Factory.approve_pilot_materials(order_mat1, actor: founder)
          assert not is_nil(order4.materials_approved_at)

          steps = steps ++ [%{"action" => "ApproveMaterials", "state" => observe_pilot(order4)}]

          # Step 5: Replace materials v2 -> MUST clear `materials_approved_at` atomically
          mat_v2 = valid_skills_pilot_tgz("v2")

          assert {:ok, order5} =
                   Factory.submit_pilot_materials(order4.id, Base.encode64(mat_v2), actor: human)

          assert order5.material_sha256 == Package.sha256(mat_v2)
          assert order5.material_sha256 != order4.material_sha256
          assert is_nil(order5.materials_approved_at)

          steps = steps ++ [%{"action" => "ReplaceMaterials", "state" => observe_pilot(order5)}]

          # Negative checks: stale v1 digest approval fails, and unapproved start fails
          assert {:error, _} =
                   Factory.approve_material_digest(
                     order5,
                     %{reviewed_sha256: order4.material_sha256},
                     actor: founder,
                     rollback_on_error?: false
                   )

          assert {:error, _} =
                   Factory.record_start(
                     order5,
                     %{cogs_cap_cents: 600},
                     actor: founder,
                     rollback_on_error?: false
                   )

          reloaded5 = Factory.get_admin_pilot!(order5.id, actor: founder)
          assert is_nil(reloaded5.materials_approved_at)
          assert is_nil(reloaded5.started_at)

          steps = steps ++ [%{"action" => "RejectNoOp", "state" => observe_pilot(reloaded5)}]

          # Step 6: Re-approve replacement materials v2
          assert {:ok, order6} = Factory.approve_pilot_materials(reloaded5, actor: founder)
          assert not is_nil(order6.materials_approved_at)

          steps = steps ++ [%{"action" => "ApproveMaterials", "state" => observe_pilot(order6)}]

          # Step 7: Start pilot (rejects over-cap allocation, succeeds within lane cap)
          assert {:error, _} =
                   Factory.record_start(
                     order6,
                     %{cogs_cap_cents: 50_000},
                     actor: founder,
                     rollback_on_error?: false
                   )

          assert {:ok, order7} = Factory.start_pilot(order6, %{cogs_cap_cents: 600}, actor: founder)
          assert order7.state == :paid
          assert not is_nil(order7.started_at)
          assert order7.cogs_cap_cents == 600
          assert order7.runbook.mode == :supervised
          assert order7.runbook.auto_deliver == false

          steps = steps ++ [%{"action" => "StartPilot", "state" => observe_pilot(order7)}]

          # Step 8: Factory claims paid & started order (`:paid` -> `:running`)
          assert {:ok, order8} = Factory.claim_order(order7, actor: @sys)
          assert order8.state == :running
          assert not is_nil(order8.claimed_at)

          steps = steps ++ [%{"action" => "Claim", "state" => observe_pilot(order8)}]

          # Negative check: refund on active `:running` paid order must be rejected
          assert {:error, _} =
                   Factory.record_pilot_refund(
                     order8,
                     %{refund_transaction_hash: refund_tx, refund_log_index: 0},
                     actor: @sys,
                     rollback_on_error?: false
                   )

          reloaded8 = Factory.get_admin_pilot!(order8.id, actor: founder)
          assert is_nil(reloaded8.refunded_at)

          steps = steps ++ [%{"action" => "RejectNoOp", "state" => observe_pilot(reloaded8)}]

          # Step 9: Stage review package + legacy-cost trace (`:running` -> `:review`)
          job_id = Ecto.UUID.generate()
          pkg_bytes = valid_skills_baseline_package(order8.id, job_id)
          pkg_sha = Package.sha256(pkg_bytes)
          trace_json = valid_legacy_skills_trace(order8.id, job_id, 600)

          assert {:ok, order9} =
                   Factory.stage_pilot(
                     order8,
                     %{job_id: job_id, sha256: pkg_sha, bytes: pkg_bytes, trace: trace_json},
                     actor: @sys
                   )

          assert order9.state == :review
          assert order9.staged_sha256 == pkg_sha
          assert order9.staged_verdict == "not_improved"
          assert not is_nil(order9.trace_sha256)

          steps = steps ++ [%{"action" => "StagePilot", "state" => observe_pilot(order9)}]

          # Negative check: refund on `:review` order must still be rejected
          assert {:error, _} =
                   Factory.record_pilot_refund(
                     order9,
                     %{refund_transaction_hash: refund_tx, refund_log_index: 0},
                     actor: @sys,
                     rollback_on_error?: false
                   )

          reloaded9 = Factory.get_admin_pilot!(order9.id, actor: founder)
          assert is_nil(reloaded9.refunded_at)

          steps = steps ++ [%{"action" => "RejectNoOp", "state" => observe_pilot(reloaded9)}]

          # Step 10: Founder releases pilot (`:review` -> `:delivered`, creates real `techtree_app.projects` row)
          assert {:ok, order10} =
                   Factory.handoff_pilot(
                     order9,
                     %{
                       handoff_explanation:
                         "Baseline reached 100% on qualification; delivering diagnostic report with partial refund.",
                       include_trace: true
                     },
                     actor: founder
                   )

          assert order10.state == :delivered
          assert is_binary(order10.delivered_project_id)
          assert order10.amount_due_cents == 2_000
          assert order10.refund_cents == 12_900

          # Confirm real `techtree_app.projects` row belongs to the customer and matches the staged archive
          assert {:ok, project} = Projects.get_my_project(order10.delivered_project_id, actor: human)
          assert project.id == order10.delivered_project_id
          assert project.line == :skills
          assert project.verdict == :not_improved
          assert project.package_sha256 == pkg_sha

          # Confirm customer-facing trace download strips all internal cost/budget keys
          assert {:ok, safe_trace_bytes} = Factory.get_released_trace(order10.id, actor: human)
          refute PilotTrace.contains_cost_key?(Jason.decode!(safe_trace_bytes))

          steps =
            steps ++ [%{"action" => "ReleasePilotWithRefund", "state" => observe_pilot(order10)}]

          # Step 11: Record refund on closed + paid order with positive `refund_cents`
          assert {:ok, order11} =
                   Factory.record_pilot_refund(
                     order10,
                     %{refund_transaction_hash: refund_tx, refund_log_index: 7},
                     actor: @sys
                   )

          assert not is_nil(order11.refunded_at)
          assert order11.refund_transaction_hash == refund_tx
          assert order11.refund_log_index == 7

          steps = steps ++ [%{"action" => "RecordRefund", "state" => observe_pilot(order11)}]

          # Step 12: Second refund attempt on already-refunded order must be rejected
          assert {:error, _} =
                   Factory.record_pilot_refund(
                     order11,
                     %{refund_transaction_hash: second_refund_tx, refund_log_index: 8},
                     actor: @sys,
                     rollback_on_error?: false
                   )

          reloaded11 = Factory.get_admin_pilot!(order11.id, actor: founder)
          assert reloaded11.refund_transaction_hash == refund_tx

          steps ++ [%{"action" => "RejectNoOp", "state" => observe_pilot(reloaded11)}]
        end)

      assert :ok =
               GoldenPathDB.assert_trace_conforms!(
                 "techtree-factory-billing:OrderPilotLifecycle",
                 trace
               )
    end
  end

  describe "Shared operator Bearer auth, AgentBodyReader limits, and Experiments.api_payload/2" do
    test "Factory.authorize_operator_headers/1 and AgentBodyReader enforce shared constant-time operator auth" do
      order_id = Ecto.UUID.generate()
      large_payload = Jason.encode!(%{"archive_base64" => String.duplicate("A", 16_384)})
      assert byte_size(large_payload) > 8_192

      # Valid configured Bearer token succeeds and unlocks factory result body limits
      assert :ok = Factory.authorize_operator_headers(["Bearer #{@operator_token}"])
      assert Factory.valid_operator_headers?(["Bearer #{@operator_token}"])

      for action <- ["deliver", "fail"] do
        authed_conn =
          conn(:post, "/api/v1/techtree/factory/orders/#{order_id}/#{action}", large_payload)
          |> put_req_header("authorization", "Bearer #{@operator_token}")

        assert {:ok, ^large_payload, _} = AgentBodyReader.read_body(authed_conn, [])
      end

      # Wrong or missing Bearer token is refused and stays capped at 8 KiB
      assert {:error, :unauthorized} = Factory.authorize_operator_headers(["Bearer wrong-token"])
      assert {:error, :unauthorized} = Factory.authorize_operator_headers([])
      refute Factory.valid_operator_headers?(["Bearer wrong-token"])

      unauth_conn =
        conn(:post, "/api/v1/techtree/factory/orders/#{order_id}/deliver", large_payload)
        |> put_req_header("authorization", "Bearer wrong-token")

      assert {:more, _chunk, _} = AgentBodyReader.read_body(unauth_conn, [])

      # Unconfigured operator token fails closed (`:unconfigured`) and caps body reads
      Application.delete_env(:regents, :techtree_factory_operator_token)
      assert {:error, :unconfigured} = Factory.authorize_operator_headers(["Bearer #{@operator_token}"])
      refute Factory.valid_operator_headers?(["Bearer #{@operator_token}"])

      unconfigured_conn =
        conn(:post, "/api/v1/techtree/factory/orders/#{order_id}/deliver", large_payload)
        |> put_req_header("authorization", "Bearer #{@operator_token}")

      assert {:more, _chunk, _} = AgentBodyReader.read_body(unconfigured_conn, [])
    end

    test "Experiments.api_payload/2 and GET /api/v1/techtree/experiments serve structured receipts with zero cost keys" do
      payload =
        Experiments.api_payload(
          %{"track" => "post_crypto", "lane" => "environments"},
          "https://regents.sh"
        )

      assert payload.schema_version == "techtree.experiments.v1"
      assert payload.filters == %{track: "post_crypto", lane: "environments", verdict: "all", q: nil}
      assert payload.summary.count == length(payload.experiments)
      assert payload.experiments != []

      for exp <- payload.experiments do
        assert exp.track == "post_crypto"
        assert "environments" in exp.lanes
        assert is_map(exp.condition)
        assert is_map(exp.diff)
        assert is_map(exp.result)
        assert String.starts_with?(exp.rerun.receipt_url, "https://regents.sh/techtree/results?open=")
      end

      refute PilotTrace.contains_cost_key?(payload)

      http_conn =
        conn(:get, "/api/v1/techtree/experiments?lane=forecasting")
        |> Map.put(:remote_ip, {198, 51, 100, 44})
        |> put_req_header("accept", "application/json")
        |> Endpoint.call(Endpoint.init([]))

      assert http_conn.status == 200
      assert get_resp_header(http_conn, "access-control-allow-origin") == ["*"]

      decoded = Jason.decode!(http_conn.resp_body)
      assert decoded["schema_version"] == "techtree.experiments.v1"
      assert decoded["filters"]["lane"] == "forecasting"
      assert decoded["experiments"] != []
      refute PilotTrace.contains_cost_key?(decoded)
    end
  end

  defp observe_pilot(order) do
    paid = not is_nil(order.paid_at)
    payment_approved = not is_nil(order.payment_approved_at)
    materials_approved = not is_nil(order.materials_approved_at)
    started = not is_nil(order.started_at)
    refund_due = is_integer(order.refund_cents) and order.refund_cents > 0
    refund_count = if(is_nil(order.refunded_at), do: 0, else: 1)
    delivered_count = if(is_nil(order.delivered_project_id), do: 0, else: 1)

    %{
      "orderState" => Atom.to_string(order.state),
      "paid" => paid,
      "paymentApproved" => payment_approved,
      "materialsApproved" => materials_approved,
      "started" => started,
      "refundDue" => refund_due,
      "refundCount" => refund_count,
      "deliveredCount" => delivered_count,
      "refundedWhileActiveOrUnpaid" =>
        refund_count > 0 and (order.state not in [:delivered, :failed, :cancelled] or not paid),
      "startedUnapproved" => started and not (payment_approved and materials_approved)
    }
  end

  defp valid_skills_pilot_tgz(version) do
    entries = [
      {"skill-pack/SKILL.md", "# Triage Skill #{version}\nReturn exact JSON.\n"},
      {"skill-pack/cases/c1.json", ~s({"prompt":"case 1 #{version}","answer":"alpha","wrong":"beta"})},
      {"skill-pack/cases/c2.json", ~s({"prompt":"case 2 #{version}","answer":"gamma","wrong":"delta"})},
      {"skill-pack/cases/c3.json", ~s({"prompt":"case 3 #{version}","answer":"epsilon","wrong":"zeta"})}
    ]

    entries |> make_raw_tar() |> :zlib.gzip()
  end

  defp valid_skills_baseline_package(order_id, job_id) do
    content_files =
      [
        {"original/SKILL.md", "# Original Skill\nReturn exact JSON.\n"},
        {"report.md", "# Baseline Diagnostic Report\nQualification score met 90%.\n"},
        {"rerun/README.md", "# Rerun\nRun python3 rerun/customer_test.py\n"},
        {"rerun/customer_test.py", "print('ok')\n"},
        {"rerun/order.json", Jason.encode!(%{"order_id" => order_id, "job_id" => job_id})},
        {"rerun/qualification/c1.json", ~s({"case_id":"c1","prompt":"p1","answer":"a1"})},
        {"rerun/test.json",
         Jason.encode!(%{
           "kind" => "skills_baseline",
           "qualification" => %{
             "scope" => "working",
             "solved" => 3,
             "attempts" => 3,
             "threshold_percent" => 90,
             "case_ids" => ["c1"]
           }
         })}
      ]
      |> Enum.sort_by(&elem(&1, 0))

    manifest =
      Jason.encode!(%{
        "schema" => "uplift-package/2",
        "line" => "skills",
        "title" => "Golden Path Skills Diagnostic",
        "job_id" => job_id,
        "created_at" => "2026-12-06T12:00:00Z",
        "success" => "Verify held-out Skill uplift under strict diagnostic refund terms",
        "verdict" => "not_improved",
        "files" =>
          Enum.map(content_files, fn {path, bytes} ->
            %{
              "path" => path,
              "sha256" => Package.sha256(bytes),
              "size_bytes" => byte_size(bytes)
            }
          end)
      })

    entries =
      [{"skills-baseline/manifest.json", manifest}] ++
        Enum.map(content_files, fn {path, bytes} -> {"skills-baseline/#{path}", bytes} end)

    entries |> make_raw_tar() |> :zlib.gzip()
  end

  defp valid_legacy_skills_trace(order_id, job_id, cap_cents) do
    Jason.encode!(%{
      "schema" => "skills-run-trace/1",
      "order_id" => order_id,
      "job_id" => job_id,
      "steps" => [
        %{
          "id" => "baseline",
          "kind" => "eval",
          "started_at" => "2026-12-06T12:00:00Z",
          "finished_at" => "2026-12-06T12:01:00Z",
          "cost_cents" => 45
        }
      ],
      "attempts" => [],
      "rounds" => [],
      "budget" => %{
        "cap_cents" => cap_cents,
        "reserved_cents" => 100,
        "accounted_cents" => 45,
        "stop_reason" => "completed",
        "restarts" => 0,
        "sessions" => [
          %{
            "index" => 0,
            "reserved_cents" => 100,
            "accounted_cents" => 45,
            "seconds" => 60,
            "stop_confirmed" => true
          }
        ]
      }
    })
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
