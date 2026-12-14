defmodule RegentsWeb.Techtree.MonetizedMcpAndFiveWayParityTest do
  use ExUnit.Case, async: false

  alias Regents.Repo
  alias Regents.Techtree.Billing.Stripe
  alias Regents.Techtree.Factory.PilotTrace
  alias Regents.Test.GoldenPathDB
  alias RegentsWeb.Techtree.{AgentTools, SkillsX402Controller}
  alias RegentsWeb.Techtree.AgentTools.Public
  alias X402.Extensions.PaymentIdentifier.ETSCache

  @treasury "0x0cb27e883e207905ad2a94f9b6ef0c7a99223c37"
  @test_secret "sk_test_techtree_phase6_mcp_00000000000001"
  @test_whsec "whsec_techtree_phase6_mcp_00000000000001"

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
    GoldenPathDB.ensure_started!()

    prev_stripe = Application.get_env(:regents, :techtree_stripe)
    prev_stripe_mod = Application.get_env(:regents, Stripe)
    prev_treasury = Application.get_env(:regents, :techtree_pilot_treasury)
    prev_mpp_secret = Application.get_env(:regents, :techtree_mpp_challenge_secret)

    Application.put_env(:regents, :techtree_pilot_treasury, @treasury)
    Application.put_env(:regents, :techtree_mpp_challenge_secret, "phase6-test-mpp-secret")

    Application.put_env(:regents, :techtree_stripe,
      secret_key: @test_secret,
      webhook_secret: @test_whsec,
      return_origins: ["https://regents.sh", "http://localhost:4002"],
      network_id: "internal_techtree_test",
      payment_method_types: ["card"]
    )

    cleanup()

    on_exit(fn ->
      restore(:techtree_stripe, prev_stripe)
      restore(Stripe, prev_stripe_mod)
      restore(:techtree_pilot_treasury, prev_treasury)
      restore(:techtree_mpp_challenge_secret, prev_mpp_secret)
      cleanup()
    end)

    :ok
  end

  describe "Hosted MCP 3-rail discovery & monetized submission" do
    test "techtree_environments_uplift_discovery returns lane-accurate zero-COGS Environment metadata" do
      {:ok, result} =
        Public
        |> Ash.ActionInput.for_action(:environments_uplift_discovery, %{})
        |> Ash.run_action()

      assert result["offer"] == "environments-uplift-v1"
      assert result["lane"] == "environments"
      assert result["price_usdc"] == "10.00"
      assert result["stripe_enabled"] == true
      assert result["stripe_mpp_enabled"] == true
      assert result["endpoints"]["dual"] =~ "/api/v1/techtree/environments/uplift"
      assert result["endpoints"]["base_x402"] =~ "/api/v1/techtree/environments/uplift/x402"
      assert result["endpoints"]["tempo_mpp"] =~ "/api/v1/techtree/environments/uplift/mpp"
      assert result["endpoints"]["stripe_mpp"] =~ "/api/v1/techtree/environments/uplift/mpp"
      assert result["endpoints"]["stripe"] =~ "/api/v1/techtree/environments/uplift/stripe"
      refute PilotTrace.contains_cost_key?(result)
    end

    test "techtree_skills_uplift_submit preflights ($0 -> 402), settles Stripe MPP SPT (201), and starts Stripe Checkout (201)" do
      # 1. Invalid rail refuses cleanly at $0
      assert {:error, err} =
               Public
               |> Ash.ActionInput.for_action(:skills_uplift_submit, %{rail: "bogus"})
               |> Ash.run_action()

      assert Exception.message(err) =~ "Unsupported payment rail"

      # 2. $0 preflight with zero-case Skill2Env returns actionable HTTP 402 with x402 + Tempo + Stripe MPP challenges
      {:ok, preflight} =
        Public
        |> Ash.ActionInput.for_action(:skills_uplift_submit, %{
          title: "Phase6 MCP Skill",
          skill_md: "# Phase6 Skill\nAlways validate JSON schemas strictly.\n",
          synthesize_env: true,
          preferred_model: "gemini-4-neon",
          target_effort: "high"
        })
        |> Ash.run_action()

      assert preflight.http_status == 402
      assert preflight.lane == "skills"
      assert is_binary(preflight.payment_required_header)
      assert is_list(preflight.www_authenticate_headers)
      assert is_binary(preflight.body["material_sha256"])

      stripe_ch = Enum.find(preflight.body["mpp_challenges"], &(&1["method"] == "stripe"))
      assert stripe_ch != nil
      assert stripe_ch["request"]["amount"] == "100"
      assert stripe_ch["request"]["currency"] == "usd"

      # 3. Settle over Stripe MPP SPT via mpp_credential -> atomic RailCoordinator settlement
      spt = "spt_phase6_mcp_skill_001"

      stub_stripe_payment_intent("pi_phase6_mcp_skill_001", spt, 100)

      {:ok, settled} =
        Public
        |> Ash.ActionInput.for_action(:skills_uplift_submit, %{
          rail: "mpp",
          title: "Phase6 MCP Skill",
          skill_md: "# Phase6 Skill\nAlways validate JSON schemas strictly.\n",
          synthesize_env: true,
          preferred_model: "gemini-4-neon",
          target_effort: "high",
          request_id: Ecto.UUID.generate(),
          mpp_credential: build_stripe_mpp_header(stripe_ch, spt)
        })
        |> Ash.run_action()

      assert settled.http_status == 201
      assert is_binary(settled.payment_receipt_header)
      assert settled.body["state"] == "paid"
      assert settled.body["lane"] == "skills"
      assert settled.body["payment_rail"] == "stripe_mpp"
      assert is_binary(settled.body["order_id"])
      assert is_binary(settled.body["status_token"])
      assert is_binary(settled.body["tracking_url"])
      refute PilotTrace.contains_cost_key?(settled.body)

      # 4. Hosted Stripe Checkout via rail: "stripe"
      stub_stripe_checkout_session("cs_test_phase6_mcp_skill_001")

      {:ok, checkout} =
        Public
        |> Ash.ActionInput.for_action(:skills_uplift_submit, %{
          rail: "stripe",
          title: "Phase6 MCP Skill Checkout",
          skill_md: "# Phase6 Skill\nAlways validate JSON schemas strictly.\n",
          synthesize_env: true,
          request_id: Ecto.UUID.generate()
        })
        |> Ash.run_action()

      assert checkout.http_status == 201
      assert checkout.body["payment_rail"] == "stripe_checkout"

      assert checkout.body["checkout_url"] ==
               "https://checkout.stripe.com/c/pay/cs_test_phase6_mcp_skill_001"

      assert is_binary(checkout.body["status_token"])
      refute PilotTrace.contains_cost_key?(checkout.body)
    end

    test "techtree_environments_uplift_submit preflights ($0 -> 402), settles Stripe MPP SPT (201), and starts Stripe Checkout (201)" do
      env_args = %{
        title: "Phase6 MCP Env",
        repo_url: "https://github.com/regents-ai/example-env",
        target_harness: "harbor",
        expected_nop_reward: 0.0,
        harbor_tasks: [%{"id" => "task-001", "prompt" => "Fix unit test in foo.py"}]
      }

      {:ok, preflight} =
        Public
        |> Ash.ActionInput.for_action(:environments_uplift_submit, env_args)
        |> Ash.run_action()

      assert preflight.http_status == 402
      assert preflight.lane == "environments"
      stripe_ch = Enum.find(preflight.body["mpp_challenges"], &(&1["method"] == "stripe"))
      assert stripe_ch != nil
      assert stripe_ch["request"]["amount"] == "1000"

      spt = "spt_phase6_mcp_env_001"
      stub_stripe_payment_intent("pi_phase6_mcp_env_001", spt, 1_000)

      {:ok, settled} =
        Public
        |> Ash.ActionInput.for_action(
          :environments_uplift_submit,
          Map.merge(env_args, %{
            rail: "mpp",
            request_id: Ecto.UUID.generate(),
            mpp_credential: build_stripe_mpp_header(stripe_ch, spt)
          })
        )
        |> Ash.run_action()

      assert settled.http_status == 201
      assert settled.body["state"] == "paid"
      assert settled.body["lane"] == "environments"
      assert settled.body["offer"] == "environments-uplift-v1"
      assert settled.body["payment_rail"] == "stripe_mpp"
      assert is_binary(settled.payment_receipt_header)
      refute PilotTrace.contains_cost_key?(settled.body)

      stub_stripe_checkout_session("cs_test_phase6_mcp_env_001")

      {:ok, checkout} =
        Public
        |> Ash.ActionInput.for_action(
          :environments_uplift_submit,
          Map.merge(env_args, %{
            rail: "stripe",
            title: "Phase6 MCP Env Checkout",
            request_id: Ecto.UUID.generate()
          })
        )
        |> Ash.run_action()

      assert checkout.http_status == 201
      assert checkout.body["offer"] == "environments-uplift-v1"

      assert checkout.body["checkout_url"] ==
               "https://checkout.stripe.com/c/pay/cs_test_phase6_mcp_env_001"

      refute PilotTrace.contains_cost_key?(checkout.body)
    end
  end

  describe "5-way parity across Ash MCP, WebMCP TS, tool_manifest.json, CLI commands.json, and OpenAPI" do
    test "all 4 self-serve uplift tools and 14 3-rail HTTP paths are synchronized with zero drift" do
      mcp_tools =
        AgentTools
        |> AshAi.Info.tools()
        |> Map.new(&{Atom.to_string(&1.name), &1})

      manifest = File.read!("priv/techtree/tool_manifest.json") |> Jason.decode!()
      commands = File.read!("../cli/techtree/commands.json") |> Jason.decode!()
      openapi = File.read!("priv/techtree/openapi.json") |> Jason.decode!()
      webmcp_ts = File.read!("assets/js/product_webmcp.ts")

      for tool_name <- ~w(
            techtree_skills_uplift_discovery
            techtree_environments_uplift_discovery
            techtree_skills_uplift_submit
            techtree_environments_uplift_submit
          ) do
        ash_tool = Map.get(mcp_tools, tool_name)
        assert ash_tool != nil, "Missing #{tool_name} in AgentTools"

        manifest_entry = Enum.find(manifest["tools"], &(&1["name"] == tool_name))
        assert manifest_entry != nil, "Missing #{tool_name} in priv/techtree/tool_manifest.json"
        assert manifest_entry["interfaces"]["mcp"] == tool_name
        assert manifest_entry["interfaces"]["webmcp"] == tool_name

        # Exact argument set equality between Ash action and tool_manifest.json
        action = Ash.Resource.Info.action(ash_tool.resource, ash_tool.action)
        ash_arg_names = action.arguments |> MapSet.new(&Atom.to_string(&1.name))

        manifest_prop_names =
          manifest_entry
          |> get_in(["input_schema", "properties"])
          |> Kernel.||(%{})
          |> Map.keys()
          |> MapSet.new()

        assert ash_arg_names == manifest_prop_names

        # Browser WebMCP registration
        assert webmcp_ts =~ ~s(name: "#{tool_name}")

        # CLI commands.json parity
        cmd_entry = Enum.find(commands["commands"], &(&1["webmcp"] == tool_name))
        assert cmd_entry != nil, "Missing #{tool_name} in cli/techtree/commands.json"
        assert cmd_entry["path"] == manifest_entry["http"]["path"]
        assert cmd_entry["operation_id"] == manifest_entry["operation_id"]

        # OpenAPI 3.1 parity
        http_method = String.downcase(manifest_entry["http"]["method"])
        path_spec = openapi["paths"][manifest_entry["http"]["path"]]
        assert path_spec != nil, "Missing OpenAPI path #{manifest_entry["http"]["path"]}"
        assert path_spec[http_method]["operationId"] == manifest_entry["operation_id"]
      end

      # All 14 3-rail HTTP endpoints across skills & environments are present in OpenAPI
      for lane <- ~w(skills environments),
          suffix <- ["", "/x402", "/mpp", "/stripe", "/{id}", "/{id}/events", "/{id}/package"] do
        full_path = "/api/v1/techtree/#{lane}/uplift#{suffix}"
        assert Map.has_key?(openapi["paths"], full_path), "Missing OpenAPI path #{full_path}"
      end
    end

    test "McpUpliftDispatch accepts canonical discovery rail IDs (stripe_mpp, tempo_mpp, base_x402, stripe_checkout)" do
      alias RegentsWeb.Techtree.McpUpliftDispatch

      for {alias_rail, expected_rail} <- [
            {"stripe_mpp", "mpp"},
            {"tempo_mpp", "mpp"},
            {"base_x402", "x402"}
          ] do
        assert {:ok, %{http_status: 402, rail: ^expected_rail}} =
                 McpUpliftDispatch.submit(
                   :environments,
                   %{
                     rail: alias_rail,
                     repo_url: "https://github.com/regents-ai/example-env",
                     target_harness: "harbor",
                     expected_nop_reward: 0.0
                   },
                   %{}
                 )
      end

      stub_stripe_checkout_session("cs_test_mcp_alias_001")

      assert {:ok, %{http_status: 201, rail: "stripe", body: %{"checkout_url" => url}}} =
               McpUpliftDispatch.submit(
                 :environments,
                 %{
                   rail: "stripe_checkout",
                   title: "Phase6 MCP alias checkout",
                   repo_url: "https://github.com/regents-ai/example-env",
                   target_harness: "harbor",
                   expected_nop_reward: 0.0
                 },
                 %{}
               )

      assert url == "https://checkout.stripe.com/c/pay/cs_test_mcp_alias_001"
    end
  end

  defp stub_stripe_payment_intent(pi_id, expected_spt, expected_cents) do
    Application.put_env(:regents, Stripe,
      req_options: [
        plug: fn conn ->
          assert conn.request_path == "/v1/payment_intents"
          {:ok, form_body, conn} = Plug.Conn.read_body(conn)
          decoded = URI.decode_query(form_body)
          assert decoded["payment_method_data[shared_payment_granted_token]"] == expected_spt
          assert decoded["amount"] == Integer.to_string(expected_cents)
          assert decoded["confirm"] == "true"

          conn
          |> Plug.Conn.put_resp_content_type("application/json")
          |> Plug.Conn.send_resp(
            200,
            Jason.encode!(%{
              "id" => pi_id,
              "status" => "succeeded",
              "livemode" => false,
              "currency" => "usd",
              "amount" => expected_cents,
              "amount_received" => expected_cents,
              "latest_charge" => "ch_" <> pi_id
            })
          )
        end
      ]
    )
  end

  defp stub_stripe_checkout_session(session_id) do
    Application.put_env(:regents, Stripe,
      req_options: [
        plug: fn conn ->
          assert conn.request_path == "/v1/checkout/sessions"

          conn
          |> Plug.Conn.put_resp_content_type("application/json")
          |> Plug.Conn.send_resp(
            200,
            Jason.encode!(%{
              "id" => session_id,
              "url" => "https://checkout.stripe.com/c/pay/" <> session_id,
              "mode" => "payment",
              "currency" => "usd",
              "livemode" => false,
              "status" => "open",
              "payment_status" => "unpaid",
              "expires_at" => System.system_time(:second) + 1_800
            })
          )
        end
      ]
    )
  end

  defp build_stripe_mpp_header(challenge, spt) do
    cred = %{
      "challenge" => %{
        "id" => challenge["id"],
        "method" => "stripe",
        "intent" => "charge",
        "expires" => challenge["expires"],
        "request" => challenge["request_base64url"]
      },
      "payload" => %{"spt" => spt}
    }

    "Payment " <> (cred |> Jason.encode!() |> Base.url_encode64(padding: false))
  end

  defp cleanup do
    Repo.query!(
      "TRUNCATE techtree_app.payment_settlements, techtree_app.stripe_events, techtree_app.webhook_quarantine CASCADE"
    )

    Repo.query!("DELETE FROM techtree_app.job_orders WHERE title LIKE 'Phase6 MCP %'")
  end

  defp restore(key, nil), do: Application.delete_env(:regents, key)
  defp restore(key, val), do: Application.put_env(:regents, key, val)
end
