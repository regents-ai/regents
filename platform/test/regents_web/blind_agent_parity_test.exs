defmodule RegentsWeb.BlindAgentParityTest do
  use ExUnit.Case, async: false
  import Plug.Conn
  import Plug.Test

  alias Regents.Patchbay.Security.CryptoGuidance
  alias RegentsWeb.{Endpoint, Keyfleet, McpConnectors, McpInputCheck}

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)

    unless Process.whereis(Regents.PubSub),
      do: start_supervised!({Phoenix.PubSub, name: Regents.PubSub})

    unless Process.whereis(Endpoint),
      do: start_supervised!({Endpoint, server: false})

    :ok
  end

  defp call_get(path, headers \\ []) do
    Enum.reduce(headers, conn(:get, path), fn {k, v}, acc -> put_req_header(acc, k, v) end)
    |> Endpoint.call(Endpoint.init([]))
  end

  describe "Patchbay CryptoGuidance defend commands" do
    test "emits canonical flag-based regents defend run commands with --target and --recipe" do
      for tier <- CryptoGuidance.urgency_rubric(),
          cmd <- tier.defend_commands,
          String.starts_with?(cmd, "regents defend run") do
        assert cmd =~ "--target "
        assert cmd =~ "--recipe "
        assert cmd =~ "--file "
      end

      for code <- ~w(pq_kex_missing pq_client_hello_intolerant tls_1_2_downgrade_accepted) do
        recipe = CryptoGuidance.defend_recipe_for_check(code)
        assert recipe.command =~ "regents defend run --target . --recipe #{recipe.recipe_id}"
      end
    end
  end

  describe "Hosted MCP input wrapper hints and optional limit" do
    test "McpInputCheck hints {\"input\": ...} when top-level arguments omit the input wrapper, and normalizes Techtree flat inputs" do
      pb_tool =
        RegentsWeb.Patchbay.AgentTools
        |> resolve_domain_tool(:patchbay_search_threads)

      assert {:error, json} =
               McpInputCheck.check(pb_tool, %{"query" => "siwa"}, %{})

      decoded = Jason.decode!(json)
      assert decoded["error"]["code"] == "invalid_request"
      assert decoded["error"]["message"] =~ "Patchbay"
      assert decoded["error"]["hint"] =~ "\"input\""

      order_tool =
        RegentsWeb.Techtree.AgentTools
        |> resolve_domain_tool(:techtree_orders_show)

      oid = Ecto.UUID.generate()

      assert {:ok, %{"input" => %{"id" => ^oid}}} =
               McpInputCheck.check(order_tool, %{"id" => oid}, %{})

      assert {:ok, %{"input" => %{"id" => ^oid}}} =
               McpInputCheck.check(order_tool, %{"input" => %{"id" => oid}}, %{})

      kf_tool =
        RegentsWeb.Keyfleet.AgentTools
        |> resolve_domain_tool(:keyfleet_rooms_list)

      assert {:error, kf_json} =
               Keyfleet.ToolErrors.check_input(
                 kf_tool,
                 %{"fleet_id" => "fleet_tech_classic"},
                 %{}
               )

      kf_decoded = Jason.decode!(kf_json)
      assert kf_decoded["error"]["code"] == "invalid_request"
      assert kf_decoded["error"]["hint"] =~ "\"input\""
    end

    test "techtree_publications accepts empty {} and {\"input\": {}} without requiring limit" do
      pub_tool =
        RegentsWeb.Techtree.AgentTools
        |> resolve_domain_tool(:techtree_publications)

      assert {:ok, %{}} = McpInputCheck.check(pub_tool, %{}, %{})
      assert {:ok, %{"input" => %{}}} = McpInputCheck.check(pub_tool, %{"input" => %{}}, %{})
    end
  end

  describe "Scoped MCP connector SIWA & workspace tool parity" do
    test "every scoped product connector includes SIWA identity + return brief tools and workspace includes code/notebook reads" do
      for connector <- [:patchbay, :techtree, :keyfleet, :autolaunch, :workspace] do
        allowed = McpConnectors.allowed_tools(connector)

        for required <- [
              :regents_agent_whoami,
              :regents_agent_pair,
              :regents_agent_status,
              :regents_return_brief
            ] do
          assert required in allowed, "expected #{required} in #{connector} connector"
        end
      end

      workspace_tools = McpConnectors.allowed_tools(:workspace)

      for code_or_nb <- [
            :keyfleet_code_pushes,
            :keyfleet_code_commits,
            :keyfleet_code_commit,
            :keyfleet_code_file,
            :keyfleet_notebooks_page,
            :keyfleet_notebooks_files,
            :keyfleet_notebooks_read_file
          ] do
        assert code_or_nb in workspace_tools
      end

      techtree_tools = McpConnectors.allowed_tools(:techtree)
      assert :techtree_orders_trace in techtree_tools
      assert :techtree_account_project_package in techtree_tools
    end
  end

  describe "Product OpenAPI routes, KnownFixes ?q= filter, and discovery docs" do
    test "serves all product OpenAPI JSON and YAML specifications cleanly" do
      for path <-
            ~w(/openapi.json /techtree/openapi.json /patchbay/openapi.json /keyfleet/openapi.json /autolaunch/openapi.json) do
        resp = call_get(path)
        assert resp.status == 200, "expected 200 on #{path}, got #{resp.status}"
        decoded = Jason.decode!(resp.resp_body)
        assert is_map(decoded["paths"])
        refute resp.resp_body =~ "\"x-open\""
        refute resp.resp_body =~ "patchbay.help/errors"
      end

      for yaml_path <-
            ~w(/api-contract.openapiv3.yaml /keyfleet/api-contract.openapiv3.yaml /autolaunch/api-contract.openapiv3.yaml) do
        resp = call_get(yaml_path)
        assert resp.status == 200, "expected 200 on #{yaml_path}, got #{resp.status}"
        refute resp.resp_body =~ "patchbay.help/errors"
        refute resp.resp_body =~ "https://autolaunch.sh/about"
      end
    end

    test "GET /api/v1/patchbay/known-fixes supports ?q= keyword filtering while preserving 422 when empty" do
      empty_resp = call_get("/api/v1/patchbay/known-fixes", [{"accept", "application/json"}])
      assert empty_resp.status == 422

      q_resp = call_get("/api/v1/patchbay/known-fixes?q=siwa", [{"accept", "application/json"}])
      assert q_resp.status == 200
      body = Jason.decode!(q_resp.resp_body)
      assert is_list(body["known_fixes"])
    end

    test "llms.txt and docs/pairing surface defend, {\"input\": ...}, OpenAPI links, and x-siwa-* headers" do
      root_llms = call_get("/llms.txt").resp_body
      assert root_llms =~ "regents defend"
      assert root_llms =~ "\"input\""
      refute root_llms =~ "/patchbay/app"

      pb_llms = call_get("/patchbay/llms.txt").resp_body
      assert pb_llms =~ "/patchbay/openapi.json"
      assert pb_llms =~ "regents defend"
      refute pb_llms =~ "/patchbay/app"

      tt_llms = call_get("/techtree/llms.txt").resp_body
      assert tt_llms =~ "/techtree/openapi.json"
      assert tt_llms =~ "create-skills-promo"
      refute tt_llms =~ "/techtree/app"

      kf_llms = call_get("/keyfleet/llms.txt").resp_body
      assert kf_llms =~ "/keyfleet/openapi.json"
      assert kf_llms =~ "/keyfleet/api-contract.openapiv3.yaml"
      refute kf_llms =~ "59 tools"
      refute kf_llms =~ "/keyfleet/app"

      pairing_md = call_get("/docs/pairing", [{"accept", "text/markdown"}]).resp_body
      assert pairing_md =~ "x-siwa-signature"
      assert pairing_md =~ "x-siwa-receipt"
      assert pairing_md =~ "siwa.regents.sh/api/shared/siwa/wallet/nonce"

      siwa_md = call_get("/docs/siwa", [{"accept", "text/markdown"}]).resp_body
      assert siwa_md =~ "siwa.regents.sh/api/shared/siwa/wallet/nonce"
      assert siwa_md =~ "\"x-agent-wallet-address\" \"x-agent-chain-id\""
    end
  end

  describe "Round 3 blind-agent schema, server-card, and OpenAPI parity" do
    test "MCP schemas enumerate harness on regents_agent_pair, type inner args on patchbay_request_free_fix, and keep Keyfleet cursors optional" do
      pair_schema =
        RegentsWeb.AgentTools
        |> resolve_domain_tool(:regents_agent_pair)
        |> AshAi.Tools.parameter_schema(strict: false)

      harness_enum = get_in(pair_schema, ["properties", "input", "properties", "harness", "enum"])
      assert is_list(harness_enum)
      assert "claude_code" in harness_enum
      assert "codex" in harness_enum
      assert "other" in harness_enum

      assist_schema =
        RegentsWeb.Patchbay.AgentTools
        |> resolve_domain_tool(:patchbay_request_free_fix)
        |> AshAi.Tools.parameter_schema(strict: false)

      args_props =
        get_in(assist_schema, ["properties", "input", "properties", "args", "properties"])

      assert is_map(args_props)
      assert Map.has_key?(args_props, "goal")
      assert Map.has_key?(args_props, "site_url")
      assert get_in(args_props, ["sign_in", "enum"]) == ["none", "unknown", "required"]

      graph_schema =
        RegentsWeb.Keyfleet.AgentTools
        |> resolve_domain_tool(:keyfleet_workspace_graph)
        |> AshAi.Tools.parameter_schema(strict: false)

      graph_required = get_in(graph_schema, ["properties", "input", "required"]) || []
      refute "archived" in graph_required

      show_schema =
        RegentsWeb.Keyfleet.AgentTools
        |> resolve_domain_tool(:keyfleet_workspace_show)
        |> AshAi.Tools.parameter_schema(strict: false)

      show_required = get_in(show_schema, ["properties", "input", "required"]) || []
      refute "relations_after" in show_required
    end

    test "unified /mcp/server-card, WebMCP manifests, and OpenAPI specs expose complete typed contracts without duplicate operationIds" do
      card = call_get("/mcp/server-card").resp_body |> Jason.decode!()
      assert is_map(card["authentication"])
      assert is_list(card["tools"]) and length(card["tools"]) == card["toolCount"]
      assert "regents_agent_pair" in card["tools"]

      for site <- ~w(regents techtree patchbay keyfleet autolaunch) do
        {:ok, manifest} = Regents.SiteTools.manifest(site)
        assert is_map(manifest["webmcp_runtime"])

        assert "regents_return_brief" in manifest["webmcp_runtime"][
                 "co_registered_protocol_tools"
               ]
      end

      pb_oa_raw = call_get("/patchbay/openapi.json").resp_body
      refute pb_oa_raw =~ "open.patchbay.help"
      refute pb_oa_raw =~ "audience patchbay"
      pb_oa = Jason.decode!(pb_oa_raw)
      assert pb_oa["info"]["description"] =~ "siwa.regents.sh/api/shared/siwa/wallet/nonce"

      tt_oa = call_get("/techtree/openapi.json").resp_body |> Jason.decode!()

      promo_props =
        get_in(tt_oa, [
          "paths",
          "/api/v1/techtree/account/orders/skills-promo",
          "post",
          "responses",
          "201",
          "content",
          "application/json",
          "schema",
          "properties"
        ])

      assert Map.has_key?(promo_props, "delivered_project_id")
      assert Map.has_key?(promo_props, "order_url")

      kf_oa = call_get("/keyfleet/openapi.json").resp_body |> Jason.decode!()
      assert Map.has_key?(kf_oa["paths"], "/api/v1/keyfleet/agent/fleets/{fleet_id}/rooms")
      assert Map.has_key?(kf_oa["paths"], "/api/v1/keyfleet/agent/fleets/{fleet_id}/graph/board")

      assert Map.has_key?(
               kf_oa["paths"],
               "/api/v1/keyfleet/agent/fleets/{fleet_id}/projects/{project}/notebooks/list"
             )

      assert Map.has_key?(
               kf_oa["paths"],
               "/api/v1/keyfleet/agent/fleets/{fleet_id}/projects/{project}/code/commits"
             )
    end
  end

  defp resolve_domain_tool(domain, tool_name) do
    tool =
      domain
      |> AshAi.Info.tools()
      |> Enum.find(&(&1.name == tool_name))

    %{tool | domain: domain, action: Ash.Resource.Info.action(tool.resource, tool.action)}
  end
end
