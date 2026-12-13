defmodule RegentsWeb.Techtree.SkillsPromoFileverseAndAdminTest do
  @moduledoc """
  Pre-deploy end-to-end verification of all 5 Skill Uplift $1 promo gaps and
  all concrete bugs/traps:

  1. Gap 1: Configurable $1 promo pricing + Postgres N-slot cap (410 Gone at $0).
  2. Gap 2: Required `preferred_model` allowlist + `collateral_urls` or in-archive
     `references/`/`collateral/` validation BEFORE HTTP 402 ($0 rejection).
  3. Gap 3 + Bugs 1 & 2: Cross-chain SIWA verification (`8453`, `4217`, `5042`),
     paired agent `agent_wallet` + `human_account_id` binding, and strict user
     account isolation (User A vs User B vs Founder Admin).
  4. Fileverse.io: Initial input dDoc creation, final output dDoc creation on
     staging/handoff, pending->synced refresh, and live clickable links across
     API status, Admin UI, and User Orders UI.
  5. Gap 4 + Bugs 6 & 7: Live progress heartbeats (`POST /factory/orders/:id/progress`),
     AdminPilotsLive all-users feed + state filter + stalled queue alert +
     founder manual $1 refund submission directly from the selected job UI.
  """

  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias RegentPayments.USDC
  alias Regents.Account.Accounts.SessionAuthority
  alias Regents.Account.Actors.{Admin, Agent, Human}
  alias Regents.Techtree.Factory
  alias Regents.Techtree.Factory.{Fileverse, Order, PaymentRails, Runbook, SkillsX402Promo}
  alias Regents.Test.GoldenPathDB
  alias RegentsWeb.Endpoint
  alias RegentsWeb.Techtree.SkillsX402Controller
  alias X402.Extensions.PaymentIdentifier.ETSCache

  @endpoint RegentsWeb.Endpoint
  @founder_did "did:privy:promo-test-founder"
  @treasury "0x9999999999999999999999999999999999999999"
  @payer "0x2222222222222222222222222222222222222222"
  @agent_wallet "0x3333333333333333333333333333333333333333"
  @operator_token "skills-promo-operator-secret"

  defmodule FakeFacilitator do
    def verify(_payment, _requirement),
      do: {:ok, %{status: 200, body: %{"isValid" => true}}}

    def settle(payment, requirement) do
      nonce = get_in(payment, ["payload", "authorization", "nonce"]) || "0x0"
      net = requirement["network"] || USDC.network()
      tx = "0x" <> Base.encode16(:crypto.hash(:sha256, "promo-tx:#{net}:#{nonce}"), case: :lower)

      {:ok,
       %{
         status: 200,
         body: %{
           "success" => true,
           "transaction" => tx,
           "network" => net,
           "payer" => get_in(payment, ["payload", "authorization", "from"])
         }
       }}
    end
  end

  defmodule FakeFileverseClient do
    @agent_key :skills_promo_fake_fileverse

    def start_state(overrides \\ %{}) do
      state =
        Map.merge(
          %{
            counter: 0,
            docs: %{},
            posts: [],
            sync_immediately: true
          },
          overrides
        )

      case Elixir.Agent.start_link(fn -> state end, name: @agent_key) do
        {:ok, pid} ->
          Process.unlink(pid)
          :ok

        {:error, {:already_started, _pid}} ->
          Elixir.Agent.update(@agent_key, fn _ -> state end)
          :ok
      end
    end

    def set_sync_immediately(flag) when is_boolean(flag) do
      Elixir.Agent.update(@agent_key, &%{&1 | sync_immediately: flag})
    end

    def posts, do: Elixir.Agent.get(@agent_key, &Enum.reverse(&1.posts))

    def mark_synced(ddoc_id, url) do
      Elixir.Agent.update(@agent_key, fn s ->
        doc = Map.get(s.docs, ddoc_id, %{"ddocId" => ddoc_id})
        updated = Map.merge(doc, %{"syncStatus" => "synced", "link" => url})
        %{s | docs: Map.put(s.docs, ddoc_id, updated)}
      end)
    end

    def post_ddoc(_api_url, _api_key, %{"title" => title, "content" => content} = payload) do
      Elixir.Agent.get_and_update(@agent_key, fn s ->
        n = s.counter + 1
        ddoc_id = "fv_ddoc_#{n}"

        {sync_status, link} =
          if s.sync_immediately do
            {"synced", "https://ddocs.new/0xportal/#{n}#key=testkey#{n}"}
          else
            {"pending", ""}
          end

        doc = %{
          "ddocId" => ddoc_id,
          "title" => title,
          "content" => content,
          "syncStatus" => sync_status,
          "link" => link
        }

        next = %{
          s
          | counter: n,
            docs: Map.put(s.docs, ddoc_id, doc),
            posts: [payload | s.posts]
        }

        {{:ok, %{"message" => "File created", "data" => doc}}, next}
      end)
    end

    def get_ddoc(_api_url, _api_key, ddoc_id) do
      case Elixir.Agent.get(@agent_key, &Map.get(&1.docs, ddoc_id)) do
        nil -> {:error, {:http_status, 404}}
        doc -> {:ok, doc}
      end
    end
  end

  setup_all do
    GoldenPathDB.ensure_started!()

    cache_name = SkillsX402Controller.replay_cache_name()

    if is_nil(Process.whereis(cache_name)) do
      {:ok, pid} = ETSCache.start_link(name: cache_name)
      Process.unlink(pid)
    end

    :ok
  end

  setup do
    FakeFileverseClient.start_state()

    overrides = [
      admins: [@founder_did],
      techtree_pilot_founder_privy_id: @founder_did,
      techtree_pilot_treasury: @treasury,
      techtree_factory_operator_token: @operator_token,
      techtree_x402_facilitator: FakeFacilitator,
      techtree_arc_x402_facilitator: FakeFacilitator,
      techtree_skills_promo_price_cents: 100,
      techtree_skills_promo_diagnostic_fee_cents: 0,
      techtree_skills_promo_max_slots: 2,
      techtree_skills_promo_cogs_cap_cents: 500,
      techtree_fileverse_api_url: "https://fileverse.test.local",
      techtree_fileverse_api_key: "fv_test_secret_key",
      techtree_fileverse_client: FakeFileverseClient,
      techtree_fileverse_sync_poll_attempts: 1,
      techtree_fileverse_sync_poll_delay_ms: 0,
      read_only: false
    ]

    for {key, value} <- overrides do
      prev = Application.fetch_env(:regents, key)
      Application.put_env(:regents, key, value)

      on_exit(fn ->
        case prev do
          {:ok, old} -> Application.put_env(:regents, key, old)
          :error -> Application.delete_env(:regents, key)
        end
      end)
    end

    prev_verifier = Application.fetch_env(:regent_payments, :receipt_verifier)
    Application.put_env(:regent_payments, :receipt_verifier, Regents.Test.FakeReceiptVerifier)

    on_exit(fn ->
      case prev_verifier do
        {:ok, old} -> Application.put_env(:regent_payments, :receipt_verifier, old)
        :error -> Application.delete_env(:regent_payments, :receipt_verifier)
      end
    end)

    :ok
  end

  describe "Gap 2: Intake preferred_model + collateral_urls + archive references/ gate at $0" do
    test "rejects missing/invalid preferred_model and missing/unsafe collateral_urls before HTTP 402" do
      GoldenPathDB.in_rollback(fn ->
        user = GoldenPathDB.seed_human_account(wallet_address: @payer)
        actor = Human.for_account(user)
        tgz = valid_skills_tgz("gate-1", with_collateral?: false)
        b64 = Base.encode64(tgz)

        # Missing preferred_model defaults cleanly to qwen3-4b -> 402
        c1 =
          post_uplift(
            %{
              "material_archive_base64" => b64,
              "collateral_urls" => ["https://docs.example.com"]
            },
            [],
            actor
          )

        assert c1.status == 402

        # Invalid preferred_model -> 422
        c2 =
          post_uplift(
            %{
              "material_archive_base64" => b64,
              "preferred_model" => "unknown-999b",
              "collateral_urls" => ["https://docs.example.com"]
            },
            [],
            actor
          )

        assert c2.status == 422
        assert Jason.decode!(c2.resp_body)["error"]["code"] == "invalid_preferred_model"

        # Missing collateral_urls defaults cleanly to [] -> 402
        c3 =
          post_uplift(
            %{"material_archive_base64" => b64, "preferred_model" => "qwen3-8b"},
            [],
            actor
          )

        assert c3.status == 402

        # Private/non-HTTPS collateral URL -> 422
        for bad_url <- [
              "http://example.com/docs",
              "https://127.0.0.1/secret",
              "https://169.254.169.254/latest/meta-data"
            ] do
          c_bad =
            post_uplift(
              %{
                "material_archive_base64" => b64,
                "preferred_model" => "qwen3-8b",
                "collateral_urls" => [bad_url]
              },
              [],
              actor
            )

          assert c_bad.status == 422
          assert Jason.decode!(c_bad.resp_body)["error"]["code"] == "invalid_collateral_url"
        end

        # Archive containing references/ or collateral/ passes without external collateral_urls -> 402
        tgz_with_ref = valid_skills_tgz("gate-ref", with_collateral?: true)

        c4 =
          post_uplift(
            %{
              "material_archive_base64" => Base.encode64(tgz_with_ref),
              "preferred_model" => "qwen4-35b-a3b"
            },
            [],
            actor
          )

        assert c4.status == 402
        assert Jason.decode!(c4.resp_body)["price_usdc"] == "1.00"

        # Explicit "none" collateral_urls also passes -> 402
        c5 =
          post_uplift(
            %{
              "material_archive_base64" => b64,
              "preferred_model" => "claude-sonnet-4",
              "collateral_urls" => "none"
            },
            [],
            actor
          )

        assert c5.status == 402
      end)
    end
  end

  describe "Gap 1 + Fileverse + Gap 3 + Manual $1 Refund + Slot Release" do
    test "enforces N-slot cap (410 Gone), uploads initial & final outputs to Fileverse.io, isolates user accounts, and supports manual $1 refunds" do
      GoldenPathDB.in_rollback(fn ->
        user_a = GoldenPathDB.seed_human_account(wallet_address: @payer)

        user_b =
          GoldenPathDB.seed_human_account(
            wallet_address: "0x4444444444444444444444444444444444444444"
          )

        founder = %Admin{privy_user_id: @founder_did}

        # Paired SIWA agent actor with distinct agent_wallet paying from @payer
        siwa_actor_a = %Agent{
          wallet_address: @agent_wallet,
          chain_id: 5042,
          audience: RegentAgents.Broker.audience(),
          verification_method: "eoa_recovery",
          human_account_id: user_a.id,
          privy_user_id: user_a.privy_user_id,
          pairing: Human.for_account(user_a)
        }

        tgz = valid_skills_tgz("promo-fv", with_collateral?: true)

        payload = %{
          "material_archive_base64" => Base.encode64(tgz),
          "preferred_model" => "qwen3-8b",
          "collateral_urls" => ["https://docs.example.com/rubric"],
          "title" => "Promo Skill #1"
        }

        # Order 1 (Base x402 via paired SIWA agent) -> 201 + Fileverse initial input dDoc
        c1 =
          post_uplift(
            payload,
            [
              {"payment-signature",
               build_x402_header(
                 unique_nonce(),
                 USDC.network(),
                 USDC.asset(),
                 USDC.signing_domain()
               )}
            ],
            siwa_actor_a
          )

        assert c1.status == 201
        r1 = Jason.decode!(c1.resp_body)
        order1_id = r1["order_id"]
        assert r1["preferred_model"] == "qwen3-8b"
        assert r1["collateral_urls"] == ["https://docs.example.com/rubric"]
        assert r1["agent_wallet"] == @agent_wallet
        assert r1["payer_wallet"] == @payer
        assert r1["initial_output_url"] =~ "https://ddocs.new/0xportal/1#key="
        assert r1["input_fileverse_ddoc_id"] == "fv_ddoc_1"
        assert r1["input_fileverse_sync_status"] == "synced"
        assert r1["promo"]["slots_used"] == 1
        assert r1["promo"]["slots_remaining"] == 1

        # Verify Fileverse initial document received SKILL.md, cases, references/, collateral_urls, preferred_model
        [fv_post] = FakeFileverseClient.posts()
        assert fv_post["content"] =~ "qwen3-8b"
        assert fv_post["content"] =~ "https://docs.example.com/rubric"
        assert fv_post["content"] =~ "references/style-guide.md"
        assert fv_post["content"] =~ "Triage Skill"

        # Order 2 (Arc x402 by User B) -> 201, fills slot 2 of 2
        c2 =
          post_uplift(
            Map.put(payload, "title", "Promo Skill #2"),
            [
              {"payment-signature",
               build_x402_header(
                 unique_nonce(),
                 PaymentRails.arc_network(),
                 PaymentRails.arc_asset(),
                 PaymentRails.arc_signing_domain()
               )}
            ],
            Human.for_account(user_b)
          )

        assert c2.status == 201
        r2 = Jason.decode!(c2.resp_body)
        order2_id = r2["order_id"]
        assert r2["promo"]["slots_used"] == 2
        assert r2["promo"]["slots_remaining"] == 0
        assert r2["promo"]["open"] == false

        # Order 3 while sold out -> 410 Gone at $0 cost!
        c3 = post_uplift(payload, [], siwa_actor_a)
        assert c3.status == 410
        assert Jason.decode!(c3.resp_body)["error"]["code"] == "promo_sold_out"

        # Strict user access isolation: User A sees ONLY order 1, User B sees ONLY order 2, Founder sees BOTH!
        orders_a = Factory.list_my_orders!(actor: Human.for_account(user_a))
        orders_b = Factory.list_my_orders!(actor: Human.for_account(user_b))
        orders_admin = Factory.list_admin_pilots!(actor: founder)

        assert Enum.map(orders_a, & &1.id) == [order1_id]
        assert Enum.map(orders_b, & &1.id) == [order2_id]
        assert Enum.any?(orders_admin, &(&1.id == order1_id))
        assert Enum.any?(orders_admin, &(&1.id == order2_id))
        assert Factory.get_my_order!(order2_id, actor: Human.for_account(user_a)) == nil

        # Live progress heartbeat endpoint updates live_progress & status API
        prog_conn =
          conn(
            :post,
            "/api/v1/techtree/factory/orders/#{order1_id}/progress",
            Jason.encode!(%{
              "stage" => "improving",
              "message" => "Round 2/4 on Colab L4 (+22pp working score)",
              "attempt" => 2,
              "max_attempts" => 4
            })
          )
          |> put_req_header("content-type", "application/json")
          |> put_req_header("authorization", "Bearer #{@operator_token}")
          |> Endpoint.call(Endpoint.init([]))

        assert prog_conn.status == 200
        prog_body = Jason.decode!(prog_conn.resp_body)
        assert prog_body["live_progress"]["stage"] == "improving"
        assert prog_body["live_progress"]["attempt"] == 2

        # Non-founder cannot issue manual $1 refund
        {:ok, order2_db} = Factory.get_admin_pilot(order2_id, actor: founder)

        assert {:error, "Founder access required."} ==
                 Factory.issue_manual_refund(order2_db, %{refund_cents: 100},
                   actor: Human.for_account(user_b)
                 )

        # Founder issues manual $1 refund on Order 2 (Arc x402) + cancels queued job -> frees promo slot!
        refund_tx = "0x" <> String.duplicate("b", 64)

        {:ok, refunded} =
          Factory.issue_manual_refund(
            order2_db,
            %{
              refund_cents: 100,
              refund_transaction_hash: refund_tx,
              manual_refund_note: "Manual $1 Arc promo test refund",
              cancel_job: true
            },
            actor: founder
          )

        assert refunded.state == :cancelled
        assert refunded.refund_cents == 100
        assert refunded.amount_due_cents == 0
        assert refunded.refund_transaction_hash == refund_tx
        assert refunded.refunded_at != nil

        # Double refund is rejected cleanly
        assert {:error, _} =
                 Factory.issue_manual_refund(refunded, %{refund_cents: 100}, actor: founder)

        # Promo slot is now open again (1/2 used)!
        {:ok, slots_after} = Factory.x402_promo_slot_status()
        assert slots_after.slots_used == 1
        assert slots_after.slots_remaining == 1
        assert slots_after.open == true

        # Fileverse pending -> synced refresh works cleanly
        FakeFileverseClient.set_sync_immediately(false)
        {:ok, order1_db} = Factory.get_admin_pilot(order1_id, actor: founder)

        {:ok, with_pending_out} =
          Factory.publish_final_fileverse(
            order1_db,
            %{
              verdict: "improved",
              sha256: String.duplicate("c", 64),
              report: "# Final Report\n+33pp gain.",
              files: %{"selected/SKILL.md" => "# Revised Skill\nClean rules."}
            },
            actor: founder
          )

        assert with_pending_out.output_fileverse_ddoc_id == "fv_ddoc_3"
        assert with_pending_out.output_fileverse_url == nil
        assert with_pending_out.output_fileverse_sync_status == "pending"

        FakeFileverseClient.mark_synced("fv_ddoc_3", "https://ddocs.new/0xportal/99#key=synced")
        {:ok, synced_out} = Factory.sync_order_fileverse(with_pending_out, actor: founder)
        assert synced_out.output_fileverse_url == "https://ddocs.new/0xportal/99#key=synced"
        assert synced_out.output_fileverse_sync_status == "synced"

        # Status API returns both initial_output_url and final_output_url + live_progress
        st_conn =
          conn(:get, "/api/v1/techtree/skills/uplift/#{order1_id}")
          |> put_req_header("authorization", "Bearer #{r1["status_token"]}")
          |> Endpoint.call(Endpoint.init([]))

        assert st_conn.status == 200
        st = Jason.decode!(st_conn.resp_body)
        assert st["initial_output_url"] =~ "https://ddocs.new/0xportal/1#key="
        assert st["final_output_url"] == "https://ddocs.new/0xportal/99#key=synced"
        assert st["live_progress"]["stage"] == "improving"
      end)
    end
  end

  describe "Bug 2: Cross-chain SIWA verification in RegentAgents.HTTP.Hooks" do
    test "accepts Base (8453), Tempo (4217), and Arc (5042) while rejecting unsupported chain IDs" do
      audience = RegentAgents.Broker.audience()

      for chain_id <- [8453, 4217, 5042] do
        data = %{
          "verified" => true,
          "principal" => %{
            "kind" => "wallet",
            "wallet_address" => @agent_wallet,
            "chain_id" => chain_id,
            "audience" => audience
          },
          "agentRegistration" => nil,
          "agentBook" => nil,
          "verificationMethod" => "eoa_recovery",
          "receiptExpiresAt" => "2026-12-08T00:00:00Z"
        }

        assert {:ok, conn} = RegentAgents.HTTP.Hooks.accept(conn(:post, "/"), data, nil)
        assert conn.assigns.regent_agent.wallet == @agent_wallet
        assert conn.assigns.regent_agent.chain_id == chain_id
      end

      for bad_chain <- [1, 84_532, 5_042_002] do
        bad = %{
          "verified" => true,
          "principal" => %{
            "kind" => "wallet",
            "wallet_address" => @agent_wallet,
            "chain_id" => bad_chain,
            "audience" => audience
          },
          "agentRegistration" => nil,
          "agentBook" => nil
        }

        assert {:error, %{reason: :invalid_principal}} =
                 RegentAgents.HTTP.Hooks.accept(conn(:post, "/"), bad, nil)
      end
    end

    test "AgentBodyReader captures raw_body and :siwa_body_complete for both call-less uplift routes" do
      body = Jason.encode!(%{"preferred_model" => "qwen3-8b", "collateral_urls" => "none"})

      for path <- ["/api/v1/techtree/skills/uplift", "/api/v1/techtree/skills/uplift/x402"] do
        req =
          conn(:post, path, body)
          |> put_req_header("content-type", "application/json")

        assert {:ok, ^body, updated} = RegentsWeb.Account.AgentBodyReader.read_body(req, [])
        assert updated.assigns[:raw_body] == body
        assert updated.private[:siwa_body_complete] == true
      end
    end
  end

  describe "AdminPilotsLive & OrdersLive UI verification" do
    test "AdminPilotsLive sees ALL users' jobs, renders Fileverse links & submits manual $1 refund, while OrdersLive strictly isolates users" do
      GoldenPathDB.in_rollback(fn ->
        founder_account =
          GoldenPathDB.seed_human_account(
            privy_user_id: @founder_did,
            wallet_address: "0x9999999999999999999999999999999999999991"
          )

        user_a = GoldenPathDB.seed_human_account(wallet_address: @payer)

        user_b =
          GoldenPathDB.seed_human_account(
            wallet_address: "0x5555555555555555555555555555555555555555"
          )

        tgz_a = valid_skills_tgz("ui-admin-a", with_collateral?: true)
        tgz_b = valid_skills_tgz("ui-admin-b", with_collateral?: true)

        c1 =
          post_uplift(
            %{
              "material_archive_base64" => Base.encode64(tgz_a),
              "preferred_model" => "qwen3-4b",
              "collateral_urls" => ["https://docs.example.com/ui-a"],
              "title" => "User A Promo Job"
            },
            [
              {"payment-signature",
               build_x402_header(
                 unique_nonce(),
                 USDC.network(),
                 USDC.asset(),
                 USDC.signing_domain()
               )}
            ],
            Human.for_account(user_a)
          )

        assert c1.status == 201
        order_a_id = Jason.decode!(c1.resp_body)["order_id"]

        c2 =
          post_uplift(
            %{
              "material_archive_base64" => Base.encode64(tgz_b),
              "preferred_model" => "qwen4-35b-a3b",
              "collateral_urls" => ["https://docs.example.com/ui-b"],
              "title" => "User B Arc Promo Job"
            },
            [
              {"payment-signature",
               build_x402_header(
                 unique_nonce(),
                 PaymentRails.arc_network(),
                 PaymentRails.arc_asset(),
                 PaymentRails.arc_signing_domain()
               )}
            ],
            Human.for_account(user_b)
          )

        assert c2.status == 201
        order_b_id = Jason.decode!(c2.resp_body)["order_id"]

        admin_conn = build_session_conn(founder_account)
        user_a_conn = build_session_conn(user_a)
        user_b_conn = build_session_conn(user_b)

        # 1. Non-admin user cannot access /admin/techtree/pilots at all (404 NoRouteError)
        assert get(user_a_conn, "/admin/techtree/pilots").status == 404

        # 2. Founder SSR HTTP GET on /admin/techtree/pilots sees BOTH User A and User B jobs,
        # rails, models, and Fileverse links
        admin_index_resp = get(admin_conn, "/admin/techtree/pilots")
        assert admin_index_resp.status == 200
        index_html = admin_index_resp.resp_body
        assert index_html =~ "$1.00 USDC"
        assert index_html =~ "User A Promo Job"
        assert index_html =~ "User B Arc Promo Job"
        assert index_html =~ "Base x402"
        assert index_html =~ "Arc x402"
        assert index_html =~ "qwen3-4b"
        assert index_html =~ "qwen4-35b-a3b"
        assert index_html =~ "Initial (Fileverse)"

        # Interactive AdminPilotsLive: state filter & manual $1 refund submission on selected job
        founder = %Admin{privy_user_id: @founder_did}

        {:ok, admin_socket} =
          RegentsWeb.AdminPilotsLive.mount(
            %{},
            %{},
            %Phoenix.LiveView.Socket{
              assigns: %{__changed__: %{}, admin: founder, live_action: :index}
            }
          )

        {:noreply, admin_socket} =
          RegentsWeb.AdminPilotsLive.handle_params(
            %{},
            "http://localhost/admin/techtree/pilots",
            admin_socket
          )

        {:noreply, filtered_socket} =
          RegentsWeb.AdminPilotsLive.handle_event(
            "filter_state",
            %{"state" => "refunded"},
            admin_socket
          )

        filtered_html =
          render_component(
            &RegentsWeb.AdminPilotsLive.render/1,
            Map.from_struct(filtered_socket).assigns
          )

        assert filtered_html =~ "No matching jobs yet."

        # Select User A's job (HTTP SSR + LiveView :show) -> verify Fileverse link + manual $1 refund form
        admin_show_resp = get(admin_conn, "/admin/techtree/pilots/#{order_a_id}")
        assert admin_show_resp.status == 200
        assert admin_show_resp.resp_body =~ "Open initial input on Fileverse.io"
        assert admin_show_resp.resp_body =~ "https://docs.example.com/ui-a"
        assert admin_show_resp.resp_body =~ "Submit manual $1.00 refund"

        show_socket = put_in(admin_socket.assigns.live_action, :show)

        {:noreply, show_socket} =
          RegentsWeb.AdminPilotsLive.handle_params(
            %{"id" => order_a_id},
            "http://localhost/admin/techtree/pilots/#{order_a_id}",
            show_socket
          )

        {:noreply, refunded_socket} =
          RegentsWeb.AdminPilotsLive.handle_event(
            "submit_manual_refund",
            %{
              "refund" => %{
                "amount_dollars" => "1.00",
                "transaction_hash" => "",
                "note" => "Sean clicked manual $1 refund in UI",
                "cancel_job" => "true"
              }
            },
            show_socket
          )

        after_html =
          render_component(
            &RegentsWeb.AdminPilotsLive.render/1,
            Map.from_struct(refunded_socket).assigns
          )

        assert after_html =~ "Manual $1.00 refund recorded."
        assert after_html =~ "Refunded $1.00"
        assert after_html =~ "Sean clicked manual $1 refund in UI"

        # 3. OrdersLive strictly isolates users via real HTTP SSR + SessionAuthority:
        #    User A sees ONLY User A's job (+ Fileverse link + refund), NOT User B's
        ua_idx_resp = get(user_a_conn, "/techtree/account/orders")
        assert ua_idx_resp.status == 200
        assert ua_idx_resp.resp_body =~ "User A Promo Job"
        refute ua_idx_resp.resp_body =~ "User B Arc Promo Job"

        ua_show_resp = get(user_a_conn, "/techtree/account/orders/#{order_a_id}")
        assert ua_show_resp.status == 200
        ua_show_html = ua_show_resp.resp_body
        assert ua_show_html =~ "User A Promo Job"
        assert ua_show_html =~ "qwen3-4b"
        assert ua_show_html =~ "https://docs.example.com/ui-a"
        assert ua_show_html =~ "Open initial input on Fileverse.io"
        assert ua_show_html =~ "https://ddocs.new/0xportal/1#key="
        assert ua_show_html =~ "Refund confirmed"
        assert ua_show_html =~ "$1.00"

        # User B sees ONLY User B's job, and opening User A's order URL returns 404 NotFoundError
        ub_idx_resp = get(user_b_conn, "/techtree/account/orders")
        assert ub_idx_resp.status == 200
        assert ub_idx_resp.resp_body =~ "User B Arc Promo Job"
        refute ub_idx_resp.resp_body =~ "User A Promo Job"

        assert_error_sent 404, fn ->
          get(user_b_conn, "/techtree/account/orders/#{order_a_id}")
        end

        # Verify User B's own detail view shows preferred_model and Fileverse initial link
        ub_show_resp = get(user_b_conn, "/techtree/account/orders/#{order_b_id}")
        assert ub_show_resp.status == 200
        assert ub_show_resp.resp_body =~ "User B Arc Promo Job"
        assert ub_show_resp.resp_body =~ "qwen4-35b-a3b"
        assert ub_show_resp.resp_body =~ "Open initial input on Fileverse.io"
      end)
    end

    test "Fileverse.HTTPClient enables inet6 automatically for private Fly .flycast and .internal hosts" do
      flycast_opts =
        Regents.Techtree.Factory.Fileverse.HTTPClient.req_opts(
          "http://regent-fileverse-api.flycast",
          json: %{"title" => "t"}
        )

      assert Keyword.get(flycast_opts, :connect_options) == [transport_opts: [inet6: true]]
      assert Keyword.get(flycast_opts, :json) == %{"title" => "t"}

      internal_opts =
        Regents.Techtree.Factory.Fileverse.HTTPClient.req_opts(
          "http://regent-fileverse-api.internal:8001"
        )

      assert Keyword.get(internal_opts, :connect_options) == [transport_opts: [inet6: true]]

      public_opts =
        Regents.Techtree.Factory.Fileverse.HTTPClient.req_opts("https://fileverse.example.com")

      refute Keyword.has_key?(public_opts, :connect_options)
    end

    test "blocks cross-rail tx hash replay (Arc x402 log_index 0 replayed via X-Arc-Tx-Hash log_index 1)" do
      GoldenPathDB.in_rollback(fn ->
        user = GoldenPathDB.seed_human_account(wallet_address: @payer)
        actor = Human.for_account(user)
        tgz1 = valid_skills_tgz("cross-rail-1", with_collateral?: true)
        tgz2 = valid_skills_tgz("cross-rail-2", with_collateral?: true)
        shared_tx = "0x" <> Base.encode16(:crypto.strong_rand_bytes(32), case: :lower)

        # 1. Create paid Arc x402 order with log_index: 0 and arc:x402:usdc: prefix
        assert {:ok, arc_x402_order} =
                 Factory.open_x402_skills_order(%{
                   title: "Arc x402 Original",
                   preferred_model: "qwen3-8b",
                   collateral_urls: ["https://regents.sh/techtree"],
                   payer_wallet: @payer,
                   treasury_wallet: @treasury,
                   payment_transaction_hash: shared_tx,
                   payment_log_index: 0,
                   payment_reference: PaymentRails.payment_reference(:arc_x402, shared_tx),
                   material_archive: tgz1,
                   material_sha256: Base.encode16(:crypto.hash(:sha256, tgz1), case: :lower),
                   material_size: byte_size(tgz1),
                   human_account_id: actor.human_account_id
                 })

        assert arc_x402_order.state == :paid

        # 2. Attempting to redeem the exact same Arc tx hash with log_index: 1 and
        #    arc:usdc: prefix for a second Skill MUST fail cleanly (cold cache + DB index!)
        assert {:error, msg} =
                 Factory.open_x402_skills_order(%{
                   title: "Arc Direct Replay Attack",
                   preferred_model: "qwen3-8b",
                   collateral_urls: ["https://regents.sh/techtree"],
                   payer_wallet: @payer,
                   treasury_wallet: @treasury,
                   payment_transaction_hash: shared_tx,
                   payment_log_index: 1,
                   payment_reference: PaymentRails.payment_reference(:arc_usdc, shared_tx),
                   material_archive: tgz2,
                   material_sha256: Base.encode16(:crypto.hash(:sha256, tgz2), case: :lower),
                   material_size: byte_size(tgz2),
                   human_account_id: actor.human_account_id
                 })

        assert msg =~ "already recorded"

        # 3. Direct DB insert bypassing open_x402_skills_order is also blocked by the
        #    Postgres partial unique index job_orders_x402_skills_payment_tx_unique
        assert {:error, _} =
                 Factory.create_x402_skills_order(
                   %{
                     title: "Concurrent Race Replay",
                     preferred_model: "qwen3-8b",
                     collateral_urls: [],
                     payer_wallet: @payer,
                     treasury_wallet: @treasury,
                     payment_transaction_hash: shared_tx,
                     payment_log_index: 2,
                     payment_reference: "arc:mpp:usdc:" <> shared_tx,
                     material_archive: tgz2,
                     material_sha256: Base.encode16(:crypto.hash(:sha256, tgz2), case: :lower),
                     material_size: byte_size(tgz2),
                     human_account_id: actor.human_account_id
                   },
                   actor: %Regents.Account.Actors.System{}
                 )
      end)
    end
  end

  describe "Fileverse.normalize_runbook_map/1 struct handling" do
    test "render_initial_markdown/2 handles populated and default %Runbook{} structs without Protocol.UndefinedError" do
      populated_runbook = %Runbook{
        target_effort: "high",
        env_mode: "synthesized_skill2env",
        repo_url: "https://github.com/regents-ai/example-skill"
      }

      order_struct = %Order{
        id: "11111111-2222-3333-4444-555555555555",
        title: "Struct Runbook Skill",
        preferred_model: "qwen3-8b",
        payment_reference: "base:x402:usdc:0xabc",
        collateral_urls: ["https://docs.example.com/spec"],
        runbook: populated_runbook
      }

      inspection = %{
        sha256: String.duplicate("a", 64),
        size: 1024,
        env_mode: "supplied_cases",
        skill_md: "# Sample Skill\nBe accurate.",
        cases: [],
        collateral_files: [],
        paths: ["skill-pack/SKILL.md"]
      }

      md = Fileverse.render_initial_markdown(order_struct, inspection)
      assert md =~ "`qwen3-8b` (`high` effort)"

      assert md =~
               "`synthesized_skill2env` · Repo2RLEnv: https://github.com/regents-ai/example-skill"

      assert md =~ "Struct Runbook Skill"

      # Default %Runbook{} struct (nil optional fields) also succeeds and falls back to inspection.env_mode
      default_md =
        Fileverse.render_initial_markdown(
          %{order_struct | runbook: %Runbook{}},
          inspection
        )

      assert default_md =~ "`qwen3-8b`\n"
      assert default_md =~ "**Environment Mode:** `supplied_cases`\n"
      refute default_md =~ "Repo2RLEnv:"

      # Plain map with %Runbook{} struct, string-keyed map, and nil runbook all render cleanly
      map_with_struct_md =
        Fileverse.render_initial_markdown(
          %{"title" => "Map With Struct", "runbook" => populated_runbook},
          inspection
        )

      assert map_with_struct_md =~ "`high` effort"
      assert map_with_struct_md =~ "`synthesized_skill2env`"

      nil_runbook_md =
        Fileverse.render_initial_markdown(
          %{"title" => "Nil Runbook", "runbook" => nil},
          inspection
        )

      assert nil_runbook_md =~ "**Environment Mode:** `supplied_cases`"
    end

    test "publish_initial_input/3 publishes an %Order{} carrying a %Runbook{} struct cleanly" do
      order_struct = %Order{
        id: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee",
        title: "Published Struct Runbook",
        preferred_model: "qwen3-8b",
        collateral_urls: ["https://docs.example.com/rubric"],
        runbook: %Runbook{
          target_effort: "medium",
          env_mode: "synthesized_skill2env",
          repo_url: "https://github.com/regents-ai/struct-check"
        }
      }

      inspection = %{
        sha256: String.duplicate("b", 64),
        size: 512,
        skill_md: "# Struct Check Skill\nReturn exact JSON.",
        cases: [],
        collateral_files: [],
        paths: ["skill-pack/SKILL.md"]
      }

      assert {:ok, %{ddoc_id: "fv_ddoc_1", sync_status: "synced", url: url}} =
               Fileverse.publish_initial_input(order_struct, inspection)

      assert url =~ "https://ddocs.new/"
      [posted] = FakeFileverseClient.posts()
      assert posted["content"] =~ "`qwen3-8b` (`medium` effort)"

      assert posted["content"] =~
               "`synthesized_skill2env` · Repo2RLEnv: https://github.com/regents-ai/struct-check"
    end
  end

  # --- Helpers ---

  defp build_session_conn(account) do
    claim0 = SessionAuthority.bootstrap()
    {:ok, :bind, claim1} = SessionAuthority.sign_in(claim0, account.id)

    build_conn()
    |> Map.put(:remote_ip, {198, 51, 100, rem(System.unique_integer([:positive]), 200) + 1})
    |> Phoenix.ConnTest.init_test_session(SessionAuthority.session(claim1))
  end

  defp post_uplift(body, headers, actor) do
    conn =
      conn(:post, "/api/v1/techtree/skills/uplift", Jason.encode!(body))
      |> Map.put(:remote_ip, {198, 51, 100, rem(System.unique_integer([:positive]), 200) + 1})
      |> put_req_header("content-type", "application/json")
      |> put_req_header("accept", "application/json")
      |> assign(:actor, actor)

    conn =
      Enum.reduce(headers, conn, fn {k, v}, acc ->
        put_req_header(acc, k, v)
      end)

    Endpoint.call(conn, Endpoint.init([]))
  end

  defp build_x402_header(nonce, network, asset, extra) do
    now = System.system_time(:second)
    amount = SkillsX402Promo.price_atomic()

    %{
      "x402Version" => 2,
      "accepted" => %{
        "scheme" => "exact",
        "network" => network,
        "amount" => amount,
        "asset" => asset,
        "payTo" => @treasury,
        "maxTimeoutSeconds" => 300,
        "extra" => extra
      },
      "payload" => %{
        "signature" => "0x" <> String.duplicate("a", 130),
        "authorization" => %{
          "from" => @payer,
          "to" => @treasury,
          "value" => amount,
          "validAfter" => Integer.to_string(now - 60),
          "validBefore" => Integer.to_string(now + 300),
          "nonce" => nonce
        }
      }
    }
    |> Jason.encode!()
    |> Base.encode64()
  end

  defp unique_nonce, do: "0x" <> Base.encode16(:crypto.strong_rand_bytes(32), case: :lower)

  defp valid_skills_tgz(version, opts) do
    base = [
      {"skill-pack/SKILL.md",
       "---\nname: triage\ndescription: Triage skill\n---\n# Triage Skill #{version}\n"},
      {"skill-pack/cases/c1.json",
       ~s({"prompt":"case 1 #{version}","answer":"alpha","wrong":"beta"})},
      {"skill-pack/cases/c2.json",
       ~s({"prompt":"case 2 #{version}","answer":"gamma","wrong":"delta"})},
      {"skill-pack/cases/c3.json",
       ~s({"prompt":"case 3 #{version}","answer":"epsilon","wrong":"zeta"})}
    ]

    entries =
      if Keyword.get(opts, :with_collateral?, false) do
        base ++
          [{"skill-pack/references/style-guide.md", "# Style Guide\nAlways return lowercase."}]
      else
        base
      end

    entries |> make_raw_tar() |> :zlib.gzip()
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
