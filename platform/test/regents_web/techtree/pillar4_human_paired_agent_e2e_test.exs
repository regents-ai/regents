defmodule RegentsWeb.Techtree.Pillar4HumanPairedAgentE2ETest do
  @moduledoc """
  Pillar 4 signed-in human + paired agent E2E regression tests covering:

  1. Multi-rail $1 promo Skill Uplift (`skills-pilot-x402-v1`) across Base x402 v2,
     Tempo MPP, and Circle Arc USDC, verifying rail-accurate `PilotInvoice.details/1`
     and `AccountOrdersController.serialize_order/1` parity (`preferred_model`,
     `collateral_urls`, `live_progress`, `fileverse`, and `techtree_orders_trace` next step).
  2. Real-time `OrdersLive` PubSub delivery: preserves in-progress adoption plan
     form input during live progress updates, clears `#order-adoption-plan` and
     mounts `#order-adoption-report` immediately upon live delivery without reload,
     and renders zero-plugin `regents-cli 2.0.2` commands (`techtree_orders_show`,
     `techtree_account_project_package`, `techtree_orders_trace`).
  3. Delivered project `AdoptionCard` parity + `PilotTraceController.paired/2`
     structured JSON 404 `:trace_not_found` errors + cost-scrubbed trace handoff
     + Campaign 12 Qwen4 `TrainCopy.eval_name/1` and `SkillsX402Controller` CSRF hint.
  """

  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test
  import Phoenix.ConnTest

  alias RegentAgents.Agent, as: PairingAgent
  alias RegentAgents.{PairedAgent, PairingCode, Person}
  alias RegentPayments.USDC
  alias Regents.Account.AccessContext
  alias Regents.Account.Accounts.SessionAuthority
  alias Regents.Account.Actors.{Admin, Agent, Human}
  alias Regents.Account.Actors.System, as: SystemActor
  alias Regents.Techtree.Factory
  alias Regents.Techtree.Factory.{PaymentRails, PilotInvoice, SkillsX402Promo}
  alias Regents.Techtree.Projects.Package
  alias Regents.Test.GoldenPathDB
  alias RegentsWeb.Endpoint

  alias RegentsWeb.Techtree.{
    AccountOrdersController,
    OrdersLive,
    PilotTraceController,
    SkillsX402Controller,
    TrainCopy
  }

  alias RegentsWeb.Techtree.AgentTools.Account, as: TechtreeAgentAccount
  alias RegentsWeb.Techtree.Components.UpliftProcess
  alias X402.Extensions.PaymentIdentifier.ETSCache

  @endpoint RegentsWeb.Endpoint
  @founder_did "did:privy:pillar4-test-founder"
  @treasury "0x9999999999999999999999999999999999999999"
  @alice_wallet "0x1111111111111111111111111111111111111111"
  @bob_wallet "0x2222222222222222222222222222222222222222"
  @agent_wallet "0xaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"

  defmodule FakeFacilitator do
    def verify(_payment, _requirement), do: {:ok, %{status: 200, body: %{"isValid" => true}}}

    def settle(payment, requirement) do
      nonce = get_in(payment, ["payload", "authorization", "nonce"]) || "0x0"
      net = requirement["network"] || USDC.network()
      tx = "0x" <> Base.encode16(:crypto.hash(:sha256, "p4-tx:#{net}:#{nonce}"), case: :lower)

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

  defmodule FakeEvmRpc do
    @transfer_topic "0xddf252ad1be2c89b69c2b068fc378daa952ba7f163c4a11628f55a4df523b3ef"
    @treasury "0x9999999999999999999999999999999999999999"
    @payer "0x1111111111111111111111111111111111111111"

    def call(url, "eth_chainId", []) do
      cond do
        String.contains?(url, "tempo") -> {:ok, "0x" <> Integer.to_string(4217, 16)}
        String.contains?(url, "arc") -> {:ok, "0x" <> Integer.to_string(5042, 16)}
        true -> {:ok, "0x2105"}
      end
    end

    def call(url, "eth_getTransactionReceipt", [tx_hash]) do
      logs =
        if String.contains?(url, "tempo") do
          amt_hex =
            SkillsX402Promo.price_atomic_int()
            |> Integer.to_string(16)
            |> String.pad_leading(64, "0")

          pad_addr = fn "0x" <> hex ->
            "0x" <> String.pad_leading(String.downcase(hex), 64, "0")
          end

          [
            %{
              "address" => PaymentRails.tempo_asset(),
              "topics" => [@transfer_topic, pad_addr.(@payer), pad_addr.(@treasury)],
              "data" => "0x" <> amt_hex,
              "logIndex" => "0x0"
            }
          ]
        else
          []
        end

      {:ok,
       %{
         "status" => "0x1",
         "transactionHash" => tx_hash,
         "blockNumber" => "0x10",
         "logs" => logs
       }}
    end

    def call(_url, "eth_getBlockByNumber", [_block, false]) do
      ts = "0x" <> Integer.to_string(System.system_time(:second), 16)
      {:ok, %{"timestamp" => ts}}
    end

    def call(_url, "eth_getTransactionByHash", [tx_hash]) do
      wei_hex = "0x" <> Integer.to_string(SkillsX402Promo.arc_native_wei(), 16)

      {:ok,
       %{
         "hash" => tx_hash,
         "from" => @payer,
         "to" => @treasury,
         "value" => wei_hex
       }}
    end
  end

  defmodule FakeFileverse do
    def post_ddoc(_api_url, _api_key, %{"title" => title}) do
      id = "fv_p4_" <> Integer.to_string(System.unique_integer([:positive]))

      {:ok,
       %{
         "message" => "File created",
         "data" => %{
           "ddocId" => id,
           "title" => title,
           "syncStatus" => "synced",
           "link" => "https://ddocs.new/0xportal/#{id}#key=p4"
         }
       }}
    end

    def get_ddoc(_api_url, _api_key, id) do
      {:ok,
       %{
         "ddocId" => id,
         "syncStatus" => "synced",
         "link" => "https://ddocs.new/0xportal/#{id}#key=p4"
       }}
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
    overrides = [
      admins: [@founder_did],
      techtree_pilot_founder_privy_id: @founder_did,
      techtree_pilot_treasury: @treasury,
      techtree_x402_facilitator: FakeFacilitator,
      techtree_arc_x402_facilitator: FakeFacilitator,
      techtree_evm_rpc: FakeEvmRpc,
      techtree_skills_promo_price_cents: 100,
      techtree_skills_promo_diagnostic_fee_cents: 0,
      techtree_skills_promo_max_slots: 20,
      techtree_skills_promo_cogs_cap_cents: 500,
      techtree_fileverse_api_url: "https://fileverse.local.test",
      techtree_fileverse_api_key: "fv_p4_test_key",
      techtree_fileverse_client: FakeFileverse,
      techtree_fileverse_sync_poll_attempts: 1,
      techtree_fileverse_sync_poll_delay_ms: 0,
      techtree_tempo_mpp_pull_only: false,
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

  test "live PubSub delivery reconciles OrdersLive adoption forms, updates CLI commands, and pairs with rail-aware API & trace endpoints" do
    GoldenPathDB.in_rollback(fn ->
      sys = %SystemActor{}
      founder = %Admin{privy_user_id: @founder_did}
      alice = GoldenPathDB.seed_human_account(wallet_address: @alice_wallet)
      bob = GoldenPathDB.seed_human_account(wallet_address: @bob_wallet)
      alice_actor = Human.for_account(alice)

      alice_agent = seed_paired_agent!(alice, @agent_wallet, "Alice Paired Agent")

      bob_agent =
        seed_paired_agent!(
          bob,
          "0xbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
          "Bob Paired Agent"
        )

      # 1. Challenge at $0 and settle Base x402 v2, Tempo MPP, and Circle Arc USDC orders
      base_tgz = intake_tgz("base-live")

      c402 =
        post_uplift(
          %{
            "material_archive_base64" => Base.encode64(base_tgz),
            "preferred_model" => "qwen4-35b-a3b",
            "collateral_urls" => ["https://docs.example.com/qwen4-guide"],
            "title" => "Base Live Delivery Order"
          },
          [],
          alice_actor
        )

      assert c402.status == 402

      c_base =
        post_uplift(
          %{
            "material_archive_base64" => Base.encode64(base_tgz),
            "preferred_model" => "qwen4-35b-a3b",
            "collateral_urls" => ["https://docs.example.com/qwen4-guide"],
            "title" => "Base Live Delivery Order"
          },
          [{"payment-signature", build_x402_header(@alice_wallet)}],
          alice_actor
        )

      assert c_base.status == 201
      base_order_id = Jason.decode!(c_base.resp_body)["order_id"]

      tempo_tgz = intake_tgz("tempo-live")

      c402_tempo =
        post_uplift(
          %{
            "material_archive_base64" => Base.encode64(tempo_tgz),
            "preferred_model" => "qwen4-35b-a3b",
            "collateral_urls" => "none",
            "title" => "Tempo MPP Order"
          },
          [],
          alice_agent
        )

      assert c402_tempo.status == 402
      tempo_challenge =
        c402_tempo.resp_body
        |> Jason.decode!()
        |> Map.fetch!("mpp_challenges")
        |> Enum.find(&(&1["method"] == "tempo"))

      tempo_tx = "0x" <> Base.encode16(:crypto.strong_rand_bytes(32), case: :lower)

      tempo_cred =
        %{
          "challenge" => %{
            "id" => tempo_challenge["id"],
            "method" => tempo_challenge["method"],
            "intent" => tempo_challenge["intent"],
            "expires" => tempo_challenge["expires"],
            "request" => tempo_challenge["request_base64url"]
          },
          "payload" => %{"type" => "hash", "hash" => tempo_tx}
        }
        |> Jason.encode!()
        |> Base.url_encode64(padding: false)

      c_tempo =
        post_uplift(
          %{
            "material_archive_base64" => Base.encode64(tempo_tgz),
            "preferred_model" => "qwen4-35b-a3b",
            "collateral_urls" => "none",
            "title" => "Tempo MPP Order"
          },
          [{"authorization", "Payment " <> tempo_cred}],
          alice_agent
        )

      assert c_tempo.status == 201
      tempo_order_id = Jason.decode!(c_tempo.resp_body)["order_id"]

      arc_tx = "0x" <> Base.encode16(:crypto.strong_rand_bytes(32), case: :lower)

      c_arc =
        post_uplift(
          %{
            "material_archive_base64" => Base.encode64(intake_tgz("arc-live")),
            "preferred_model" => "qwen3-8b",
            "collateral_urls" => ["https://docs.example.com/arc"],
            "title" => "Circle Arc Order"
          },
          [{"x-arc-tx-hash", arc_tx}],
          alice_actor
        )

      assert c_arc.status == 201
      arc_order_id = Jason.decode!(c_arc.resp_body)["order_id"]

      # 2. Verify rail-accurate PilotInvoice.details/1 + AccountOrdersController.serialize_order/1 parity
      {:ok, base_order} = Factory.get_my_order(base_order_id, actor: alice_agent)
      {:ok, tempo_order} = Factory.get_my_order(tempo_order_id, actor: alice_agent)
      {:ok, arc_order} = Factory.get_my_order(arc_order_id, actor: alice_agent)

      base_invoice = PilotInvoice.details(base_order)
      assert base_invoice.chain_id == 8453
      assert base_invoice.status == "paid"

      tempo_invoice = PilotInvoice.details(tempo_order)
      assert tempo_invoice.rail == "tempo_mpp"
      assert tempo_invoice.network == "eip155:4217"
      assert tempo_invoice.chain_id == 4217
      assert tempo_invoice.asset == PaymentRails.tempo_asset()
      assert tempo_invoice.typed_data == nil

      arc_invoice = PilotInvoice.details(arc_order)
      assert arc_invoice.rail == "arc_usdc"
      assert arc_invoice.network == "eip155:5042"
      assert arc_invoice.chain_id == 5042
      assert arc_invoice.asset == PaymentRails.arc_asset()

      tempo_serialized = AccountOrdersController.serialize_order(tempo_order)
      assert tempo_serialized.preferred_model == "qwen4-35b-a3b"
      assert tempo_serialized.collateral_urls == []
      assert tempo_serialized.invoice.rail == "tempo_mpp"
      assert tempo_serialized.fileverse.initial.sync_status == "synced"
      assert tempo_serialized.fileverse.initial.url =~ "https://ddocs.new/"
      refute Jason.encode!(tempo_serialized) =~ "cogs_"

      # Verify UpliftProcess workbench reference uses zero-plugin CLI command
      wb = UpliftProcess.from_order(base_order)
      assert Enum.any?(wb.findings, &(&1.deliverable_ref =~ "regents call techtree_orders_show"))

      # 3. Verify OrdersLive SSR + live PubSub state & adoption form reconciliation
      alice_conn = build_session_conn(alice)
      open_resp = get(alice_conn, "/techtree/account/orders/#{base_order_id}")
      assert open_resp.status == 200

      assert open_resp.resp_body =~
               "regents call techtree_orders_show --scope techtree -a id=#{base_order_id} --json"

      assert open_resp.resp_body =~ "Base Mainnet (USDC)"
      assert open_resp.resp_body =~ "id=\"order-adoption-plan\""
      refute open_resp.resp_body =~ "id=\"order-adoption-report\""
      refute open_resp.resp_body =~ "id=\"order-cli-trace\""

      # Mount OrdersLive directly to exercise live PubSub delivery & adoption form reconciliation
      access_ctx = AccessContext.human(alice)

      {:ok, order_socket} =
        OrdersLive.mount(
          %{},
          %{"client_tag" => "pillar4-test-client"},
          %Phoenix.LiveView.Socket{
            assigns: %{
              __changed__: %{},
              access_context: access_ctx,
              live_action: :show,
              uploads: %{}
            }
          }
        )

      {:noreply, order_socket} =
        OrdersLive.handle_params(
          %{"id" => base_order_id},
          "http://localhost/techtree/account/orders/#{base_order_id}",
          order_socket
        )

      assert %Phoenix.HTML.Form{} = order_socket.assigns.plan_form
      assert is_nil(order_socket.assigns.report_form)

      # Type into adoption plan while open, then receive a non-terminal live progress PubSub event
      {:noreply, order_socket} =
        OrdersLive.handle_event(
          "validate_adoption",
          %{"adoption" => %{"adoption_workflow" => "Nightly PR triage draft"}},
          order_socket
        )

      {:ok, running} = Factory.claim_order(base_order, actor: sys)

      {:ok, running} =
        Factory.push_order_progress(
          running,
          %{
            stage: "eval",
            message: "Evaluating Qwen4 held-out cases",
            attempt: 2,
            max_attempts: 3
          },
          actor: sys
        )

      {:noreply, order_socket} =
        OrdersLive.handle_info({:account_order_updated, base_order_id}, order_socket)

      assert order_socket.assigns.order.state == :running
      assert order_socket.assigns.order.live_progress["stage"] == "eval"
      # In-progress form input is preserved across non-terminal live progress updates
      assert order_socket.assigns.plan_form[:adoption_workflow].value == "Nightly PR triage draft"
      assert is_nil(order_socket.assigns.report_form)

      # Submit adoption plan cleanly via LiveView handle_event
      {:noreply, order_socket} =
        OrdersLive.handle_event(
          "plan_adoption",
          %{
            "adoption" => %{
              "adoption_workflow" => "Nightly PR triage",
              "adoption_setup" => "Hermes + Qwen4-35B-A3B",
              "adoption_owner" => "Alice Platform",
              "adoption_target" => "+10 pp held-out with 0 regressions"
            }
          },
          order_socket
        )

      assert order_socket.assigns.action_notice == {"info", "Saved."}
      assert order_socket.assigns.order.adoption_workflow == "Nightly PR triage"

      # Deliver order live via PubSub while Alice's OrdersLive stays open
      pkg_bytes = delivery_package_tgz(base_order_id, "improved")
      pkg_sha = Package.sha256(pkg_bytes)
      trace_bytes = legacy_trace_json(base_order_id, base_order_id)

      {:ok, staged} =
        Factory.stage_pilot(
          running,
          %{job_id: base_order_id, sha256: pkg_sha, bytes: pkg_bytes, trace: trace_bytes},
          actor: sys
        )

      {:ok, delivered} =
        Factory.handoff_pilot(
          staged,
          %{
            handoff_explanation: "Verified +33 pp gain on Qwen4-35B-A3B.",
            include_trace: true
          },
          actor: founder
        )

      {:noreply, order_socket} =
        OrdersLive.handle_info({:account_order_updated, base_order_id}, order_socket)

      # Live PubSub delivery immediately clears stale plan_form and mounts report_form!
      assert order_socket.assigns.order.state == :delivered
      assert order_socket.assigns.order.delivered_project_id == delivered.delivered_project_id
      assert is_nil(order_socket.assigns.plan_form)
      assert %Phoenix.HTML.Form{} = order_socket.assigns.report_form

      # Submit adoption report immediately without page reload!
      {:noreply, order_socket} =
        OrdersLive.handle_event(
          "report_adoption",
          %{
            "report" => %{
              "adoption_status" => "revised",
              "return_trigger" => "Next Qwen4 checkpoint upgrade"
            }
          },
          order_socket
        )

      assert order_socket.assigns.action_notice == {"info", "Saved."}
      assert order_socket.assigns.order.adoption_status == :revised

      # Verify delivered SSR renders all 3 zero-plugin regents-cli 2.0.2 commands + trace download
      delivered_resp = get(alice_conn, "/techtree/account/orders/#{base_order_id}")
      assert delivered_resp.status == 200
      assert delivered_resp.resp_body =~ "id=\"order-delivered-project-link\""
      assert delivered_resp.resp_body =~ "id=\"order-trace-download\""
      refute delivered_resp.resp_body =~ "id=\"order-adoption-plan\""
      assert delivered_resp.resp_body =~ "id=\"order-adoption-report\""

      assert delivered_resp.resp_body =~
               "regents call techtree_account_project_package --scope techtree -a id=#{delivered.delivered_project_id} --json"

      assert delivered_resp.resp_body =~
               "regents call techtree_orders_trace --scope techtree -a id=#{base_order_id} --json"

      # 4. Verify delivered serialized order next_step mentions techtree_orders_trace
      {:ok, reloaded_delivered} = Factory.get_my_order(base_order_id, actor: alice_agent)
      delivered_json = AccountOrdersController.serialize_order(reloaded_delivered)
      assert delivered_json.next_step =~ "techtree_orders_trace"
      assert delivered_json.trace_url =~ "/api/v1/techtree/account/orders/#{base_order_id}/trace"

      # 5. Verify PilotTraceController.paired/2 + techtree_orders_trace MCP action
      trace_ok =
        conn(:get, "/api/v1/techtree/account/orders/#{base_order_id}/trace")
        |> assign(:actor, alice_agent)
        |> PilotTraceController.paired(%{"id" => base_order_id})

      assert trace_ok.status == 200
      refute trace_ok.resp_body =~ "cost_cents"
      refute trace_ok.resp_body =~ "cap_cents"
      refute trace_ok.resp_body =~ "accounted_cents"
      assert Jason.decode!(trace_ok.resp_body)["schema"] == "skills-run-trace/1"

      assert {:ok, mcp_trace} =
               TechtreeAgentAccount
               |> Ash.ActionInput.for_action(:orders_trace, %{id: base_order_id},
                 actor: alice_agent
               )
               |> Ash.run_action()

      assert mcp_trace["order_id"] == base_order_id
      assert mcp_trace["schema"] == "skills-run-trace/1"
      refute Jason.encode!(mcp_trace) =~ "cost_cents"

      assert {:error, mcp_bob_err} =
               TechtreeAgentAccount
               |> Ash.ActionInput.for_action(:orders_trace, %{id: base_order_id},
                 actor: bob_agent
               )
               |> Ash.run_action()

      assert inspect(mcp_bob_err) =~ "trace_not_found"

      trace_unreleased =
        conn(:get, "/api/v1/techtree/account/orders/#{tempo_order_id}/trace")
        |> assign(:actor, alice_agent)
        |> PilotTraceController.paired(%{"id" => tempo_order_id})

      assert trace_unreleased.status == 404
      err_body = Jason.decode!(trace_unreleased.resp_body)
      assert err_body["error"]["code"] == "trace_not_found"
      assert err_body["error"]["hint"] =~ "techtree_orders_show"

      trace_cross_user =
        conn(:get, "/api/v1/techtree/account/orders/#{base_order_id}/trace")
        |> assign(:actor, bob_agent)
        |> PilotTraceController.paired(%{"id" => base_order_id})

      assert trace_cross_user.status == 404
      assert Jason.decode!(trace_cross_user.resp_body)["error"]["code"] == "trace_not_found"

      # 6. Verify Tempo & Arc OrdersLive detail renders exact rail labels
      tempo_resp = get(alice_conn, "/techtree/account/orders/#{tempo_order_id}")
      assert tempo_resp.status == 200
      assert tempo_resp.resp_body =~ "Tempo Mainnet (USDC.e)"

      arc_resp = get(alice_conn, "/techtree/account/orders/#{arc_order_id}")
      assert arc_resp.status == 200
      assert arc_resp.resp_body =~ "Circle Arc Mainnet (USDC)"

      # 7. Verify delivered ProjectsLive renders AdoptionCard + Bob cross-user 404 isolation
      proj_resp = get(alice_conn, "/techtree/account/projects/#{delivered.delivered_project_id}")
      assert proj_resp.status == 200
      assert proj_resp.resp_body =~ "Use the revised Skill. It is in selected/ in the download."
      assert proj_resp.resp_body =~ "Tested with Qwen/Qwen4-35B-A3B."

      bob_conn = build_session_conn(bob)

      assert_error_sent 404, fn ->
        get(bob_conn, "/techtree/account/orders/#{base_order_id}")
      end

      assert_error_sent 404, fn ->
        get(bob_conn, "/techtree/account/projects/#{delivered.delivered_project_id}")
      end
    end)
  end

  test "Campaign 12 Qwen4 eval_name and unauthenticated x402 CSRF hint are accurate" do
    assert TrainCopy.eval_name(%{slug: "cloudflare-agents-sdk-qwen4-35b-a3b"}) ==
             "Cloudflare Agents SDK rule diagnosis (5-choice exact match)"

    payload =
      Jason.encode!(%{
        "material_archive_base64" => Base.encode64(intake_tgz("unauth-check")),
        "preferred_model" => "qwen4-35b-a3b",
        "collateral_urls" => "none"
      })

    unauth =
      conn(:post, "/api/v1/techtree/skills/uplift", payload)
      |> Map.put(:remote_ip, {198, 51, 100, 99})
      |> put_req_header("content-type", "application/json")
      |> put_req_header("accept", "application/json")
      |> Endpoint.call(Endpoint.init([]))

    assert unauth.status == 402
    body = Jason.decode!(unauth.resp_body)
    assert body["status"] == "payment_required"
    assert is_list(body["mpp_challenges"])
  end

  # --- Helpers ---

  defp seed_paired_agent!(human_account, agent_wallet, name) do
    person = %Person{privy_user_id: human_account.privy_user_id}
    assert {:ok, %PairingCode.Issued{code: code}} = RegentAgents.issue_pairing_code(actor: person)

    assert {:ok, %PairedAgent{}} =
             RegentAgents.pair_agent(code, name, :claude_code,
               actor: %PairingAgent{wallet: agent_wallet}
             )

    {:ok, paired} =
      Agent.with_pairing(%Agent{
        wallet_address: agent_wallet,
        chain_id: 8453,
        verification_method: :siwa,
        audience: "regents"
      })

    paired
  end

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

    conn = Enum.reduce(headers, conn, fn {k, v}, acc -> put_req_header(acc, k, v) end)
    Endpoint.call(conn, Endpoint.init([]))
  end

  defp build_x402_header(payer) do
    now = System.system_time(:second)
    amount = SkillsX402Promo.price_atomic()

    %{
      "x402Version" => 2,
      "accepted" => %{
        "scheme" => "exact",
        "network" => USDC.network(),
        "amount" => amount,
        "asset" => USDC.asset(),
        "payTo" => @treasury,
        "maxTimeoutSeconds" => 300,
        "extra" => USDC.signing_domain()
      },
      "payload" => %{
        "signature" => "0x" <> String.duplicate("a", 130),
        "authorization" => %{
          "from" => payer,
          "to" => @treasury,
          "value" => amount,
          "validAfter" => Integer.to_string(now - 60),
          "validBefore" => Integer.to_string(now + 300),
          "nonce" => "0x" <> Base.encode16(:crypto.strong_rand_bytes(32), case: :lower)
        }
      }
    }
    |> Jason.encode!()
    |> Base.encode64()
  end

  defp intake_tgz(tag) do
    make_tgz([
      {"skill-pack/SKILL.md", "---\nname: triage-#{tag}\ndescription: Triage\n---\n# #{tag}\n"},
      {"skill-pack/cases/c1.json",
       ~s({"prompt":"case 1 #{tag}","answer":"alpha","wrong":"beta"})},
      {"skill-pack/cases/c2.json",
       ~s({"prompt":"case 2 #{tag}","answer":"gamma","wrong":"delta"})},
      {"skill-pack/cases/c3.json",
       ~s({"prompt":"case 3 #{tag}","answer":"epsilon","wrong":"zeta"})},
      {"skill-pack/references/guide.md", "# Guide #{tag}\nReturn exact JSON.\n"}
    ])
  end

  defp delivery_package_tgz(order_id, verdict) do
    improved? = verdict == "improved"

    files = %{
      "original/SKILL.md" => "# Original Skill\nReturn plain text.\n",
      "selected/SKILL.md" =>
        if(improved?,
          do: "# Revised Skill\nReturn exact JSON.\n",
          else: "# Original Skill\nReturn plain text.\n"
        ),
      "report.md" => "# Uplift Report\n\nHeld-out rose from 67% to 100%, p = 0.004.\n",
      "rerun/README.md" => "# Rerun\n\n```bash\npython3 rerun/check.py\n```\n",
      "rerun/order.json" => Jason.encode!(%{"order_id" => order_id, "job_id" => order_id}),
      "rerun/qualification.json" =>
        Jason.encode!(%{
          "scope" => "working",
          "solved" => 6,
          "attempts" => 9,
          "threshold_percent" => 90,
          "case_ids" => ["case-alpha", "case-beta", "case-gamma"]
        })
    }

    manifest = %{
      "schema" => "uplift-package/1",
      "line" => "skills",
      "title" => "Improved Qwen4 Triage Skill",
      "job_id" => order_id,
      "created_at" => "2026-12-08T02:00:00Z",
      "success" => "Raise held-out accuracy with zero regressions.",
      "verdict" => verdict,
      "summary" => %{
        "final_cases" => 3,
        "repeats" => 3,
        "pass_bar" => 0.75,
        "pass_bar_met" => improved?,
        "original" => %{"solved" => 6, "attempts" => 9},
        "selected" => %{
          "candidate" => if(improved?, do: "skillopt", else: "original"),
          "solved" => if(improved?, do: 9, else: 6),
          "attempts" => 9
        },
        "difference" => if(improved?, do: 3, else: 0),
        "regressions" => 0,
        "p_value" => if(improved?, do: 0.004, else: 1.0),
        "attempts" => 18,
        "retries" => 0
      },
      "cases" => [
        %{
          "id" => "case-alpha",
          "original_solved" => 1,
          "selected_solved" => if(improved?, do: 3, else: 1),
          "repeats" => 3
        },
        %{
          "id" => "case-beta",
          "original_solved" => 2,
          "selected_solved" => if(improved?, do: 3, else: 2),
          "repeats" => 3
        },
        %{"id" => "case-gamma", "original_solved" => 3, "selected_solved" => 3, "repeats" => 3}
      ],
      "selection" => [
        %{
          "candidate" => "original",
          "solved" => 6,
          "attempts" => 9,
          "selected" => not improved?,
          "refused" => false
        },
        %{
          "candidate" => "skillopt",
          "solved" => if(improved?, do: 9, else: 6),
          "attempts" => 9,
          "selected" => improved?,
          "refused" => false
        }
      ],
      "setup" => %{
        "model" => "Qwen/Qwen4-35B-A3B",
        "tools" => [%{"maker" => "Prime Intellect", "name" => "Verifiers", "version" => "0.5.0"}],
        "limits" => %{"max_turns" => 1, "time_limit_seconds" => 120},
        "split" => %{
          "working" => 3,
          "selection" => 3,
          "final" => 3,
          "digest" => Package.sha256("p4-split-#{order_id}")
        }
      },
      "files" =>
        files
        |> Enum.sort_by(&elem(&1, 0))
        |> Enum.map(fn {p, c} ->
          %{"path" => p, "sha256" => Package.sha256(c), "size_bytes" => byte_size(c)}
        end)
    }

    entries =
      [{"pkg/manifest.json", Jason.encode!(manifest)}] ++
        Enum.map(Enum.sort_by(files, &elem(&1, 0)), fn {p, c} -> {"pkg/" <> p, c} end)

    make_tgz(entries)
  end

  defp legacy_trace_json(order_id, job_id) do
    Jason.encode!(%{
      "schema" => "skills-run-trace/1",
      "order_id" => order_id,
      "job_id" => job_id,
      "steps" => [
        %{
          "id" => "baseline",
          "kind" => "eval",
          "started_at" => "2026-12-08T01:00:00Z",
          "finished_at" => "2026-12-08T01:01:00Z",
          "cost_cents" => 77
        }
      ],
      "attempts" => [
        %{
          "step_id" => "baseline",
          "case_set" => "held_out",
          "case_id" => "case-alpha",
          "arm" => "candidate",
          "repeat" => 1,
          "outcome" => "solved",
          "score" => 1.0,
          "started_at" => "2026-12-08T01:00:05Z",
          "finished_at" => "2026-12-08T01:00:10Z",
          "cost_cents" => 19
        }
      ],
      "rounds" => [
        %{
          "round" => 1,
          "solved" => 9,
          "attempts" => 9,
          "kept" => true,
          "started_at" => "2026-12-08T01:00:00Z",
          "finished_at" => "2026-12-08T01:01:00Z"
        }
      ],
      "budget" => %{
        "cap_cents" => 500,
        "reserved_cents" => 120,
        "accounted_cents" => 96,
        "max_cents_per_hour" => 600,
        "session_seconds" => 60,
        "restarts" => 0,
        "stop_reason" => "completed",
        "sessions" => [
          %{
            "index" => 0,
            "reserved_cents" => 120,
            "accounted_cents" => 96,
            "seconds" => 60,
            "stop_confirmed" => true
          }
        ]
      }
    })
  end

  defp make_tgz(entries), do: entries |> make_raw_tar() |> :zlib.gzip()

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
    rem_b = rem(byte_size(bin), 512)
    if rem_b == 0, do: bin, else: bin <> :binary.copy(<<0>>, 512 - rem_b)
  end
end
