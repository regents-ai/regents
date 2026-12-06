defmodule RegentsWeb.AgentContractWave1Wave2Test do
  use ExUnit.Case, async: true

  import Plug.Test
  import Plug.Conn

  alias RegentsWeb.{AgentContract, Endpoint, ProductDirectory, PublicDocuments}
  alias RegentsWeb.AgentTools.ReturnBrief
  alias RegentsWeb.Techtree.AccountOrdersController

  describe "Wave 1: /api/v1/products covers all 7 Regents products with execution_location" do
    test "lists all 7 products including chainagent and defend and conforms to OpenAPI Product schemas" do
      conn =
        conn(:get, "/api/v1/products")
        |> put_req_header("accept", "application/json")
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 200
      %{"products" => products} = Jason.decode!(conn.resp_body)
      slugs = Enum.map(products, & &1["slug"])

      assert slugs == ~w(keyfleet autolaunch patchbay techtree cloak chainagent defend)

      by_slug = Map.new(products, &{&1["slug"], &1})
      assert by_slug["keyfleet"]["execution_location"] == "hosted_and_workspace"
      assert by_slug["autolaunch"]["execution_location"] == "hosted_service"
      assert by_slug["patchbay"]["execution_location"] == "hosted_service"
      assert by_slug["techtree"]["execution_location"] == "hosted_and_local"
      assert by_slug["cloak"]["execution_location"] == "local_machine"
      assert by_slug["chainagent"]["execution_location"] == "hosted_external_origin"
      assert by_slug["chainagent"]["site"] == "https://chainagent.ai"
      assert by_slug["defend"]["execution_location"] == "local_machine"
      assert by_slug["defend"]["github"] == "https://github.com/regents-ai/regents-cli"

      schema = PublicDocuments.openapi() |> get_in(["components", "schemas", "Product"])
      allowed = schema |> Map.fetch!("properties") |> Map.keys() |> MapSet.new()
      required = schema |> Map.fetch!("required") |> MapSet.new()

      for slug <- ProductDirectory.slugs() do
        {:ok, entry} = ProductDirectory.fetch(slug)
        keys = entry |> Map.keys() |> Enum.map(&Atom.to_string/1) |> MapSet.new()

        assert MapSet.subset?(required, keys), "missing required keys for #{slug}"
        assert MapSet.subset?(keys, allowed), "unexpected keys for #{slug}"

        show_conn =
          conn(:get, "/api/v1/products/#{slug}")
          |> put_req_header("accept", "application/json")
          |> Endpoint.call(Endpoint.init([]))

        assert show_conn.status == 200
        %{"product" => body} = Jason.decode!(show_conn.resp_body)
        assert body["slug"] == slug
        assert is_binary(body["execution_location"])
      end
    end
  end

  describe "Wave 2: unified /api/v1/agent-contract and per-product capabilities" do
    test "GET /api/v1/agent-contract publishes products, connectors, aliases, evidence levels, recovery, watch plan, and upload limits" do
      conn =
        conn(:get, "/api/v1/agent-contract")
        |> put_req_header("accept", "application/json")
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 200
      doc = Jason.decode!(conn.resp_body)

      assert doc["contract_version"] == "regents.agent-contract.v1"
      assert doc["min_cli_version"] == "2.0.1"
      assert length(doc["products"]) == 7
      assert Enum.any?(doc["connectors"], &(&1["name"] == "regents-keyfleet"))

      aliases = doc["transport_bindings"]["cross_transport_aliases"]

      assert Enum.any?(
               aliases,
               &(&1["hosted_mcp"] == "keyfleet_workspace_board" and
                   &1["webmcp"] == "workspace_board")
             )

      assert Enum.any?(
               aliases,
               &(&1["hosted_mcp"] == "earn_products" and
                   &1["webmcp"] == "autolaunch_earn_products")
             )

      evidence_ids = Enum.map(doc["evidence_levels"], & &1["id"])
      assert "digest_match" in evidence_ids
      assert "check_reproduced" in evidence_ids
      assert "held_out_uplift" in evidence_ids
      assert "paper_simulation" in evidence_ids

      recovery = doc["error_recovery"]
      assert recovery["credential_expired"]["retryable"] == true
      assert recovery["pairing_revoked"]["retryable"] == false
      assert recovery["fleet_membership_missing"]["resolved_by"] == "owner"

      assert doc["watch_plan_contract"]["entry_tool"] == "regents_return_brief"
      assert doc["techtree_upload_limits"]["max_raw_bytes"] == 5_242_880
      assert doc["techtree_upload_limits"]["max_mcp_base64_chars"] == 500_000
    end

    test "GET /api/v1/agent-contract rejects query params with structured recovery" do
      conn =
        conn(:get, "/api/v1/agent-contract?foo=bar")
        |> put_req_header("accept", "application/json")
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 400
      %{"error" => err} = Jason.decode!(conn.resp_body)
      assert err["code"] == "invalid_query"
      assert err["recovery"]["category"] == "invalid_input"
    end

    test "GET /api/v1/<product>/capabilities embeds shared contract metadata and execution_location" do
      for {product, expected_loc} <- [
            {"patchbay", "hosted_service"},
            {"autolaunch", "hosted_service"},
            {"keyfleet", "hosted_and_workspace"},
            {"techtree", "hosted_and_local"}
          ] do
        conn =
          conn(:get, "/api/v1/#{product}/capabilities")
          |> put_req_header("accept", "application/json")
          |> Endpoint.call(Endpoint.init([]))

        assert conn.status == 200
        body = Jason.decode!(conn.resp_body)
        assert body["contract_version"] == "regents.agent-contract.v1"
        assert body["execution_location"] == expected_loc
        assert body["agent_contract_url"] =~ "/api/v1/agent-contract"
        assert is_map(body["transport_access"])

        if product == "techtree" do
          assert body["upload_preflight_endpoint"] =~ "/api/v1/techtree/upload-preflight"
          assert body["upload_limits"]["max_raw_bytes"] == 5_242_880
        end
      end
    end
  end

  describe "Wave 2: recovery taxonomy, first-minute orientation, and return-brief watch plan" do
    test "unauthenticated MCP refusal carries structured recovery guidance" do
      conn =
        conn(
          :post,
          "/mcp/patchbay",
          Jason.encode!(%{jsonrpc: "2.0", id: 1, method: "initialize"})
        )
        |> put_req_header("content-type", "application/json")
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 401
      %{"error" => err} = Jason.decode!(conn.resp_body)
      assert err["code"] in ["connection_required", "agent_auth_required"]
      assert err["recovery"]["category"] == "credential_expired"
      assert err["recovery"]["connector"] == "patchbay"
      assert err["recovery"]["transport_access"]["anonymousInitialize"] == false
    end

    test "first_minute separates identity, pairing, fleet, repo, prepare, and spend authority" do
      unpaired = AgentContract.first_minute(:unpaired)
      paired = AgentContract.first_minute(:paired)

      assert unpaired.authority.identity == "signed_agent"
      assert unpaired.authority.paired == false
      assert unpaired.authority.fleet_access == "none"
      assert unpaired.authority.signing_or_spend == "never_automatic_owner_wallet_only"

      assert paired.authority.paired == true
      assert paired.authority.fleet_access == "check_per_fleet"
      assert paired.authority.transaction_prepare == "unsigned_only"
      assert Enum.any?(paired.related_apps, &(&1.slug == "chainagent"))
      assert Enum.any?(paired.related_apps, &(&1.slug == "defend"))
    end

    test "ReturnBrief.digest embeds consolidated watch_plan with scheduler_verified: false" do
      overview =
        {:ok,
         %{
           next_steps: [],
           account: %{paired_agents_status: "ready", paired_agents_count: 1, paired_agents: []},
           points: %{status: "ready", open_daily_actions: []},
           autolaunch: %{status: "ready", bids_count: 0, bids_to_settle_count: 0, drafts_count: 1},
           techtree: %{status: "ready", projects_count: 2, watchdog_hosts_count: 0},
           patchbay: %{status: "ready", posts_count: 3, replies_count: 1},
           keyfleet: %{
             status: "ready",
             primary_fleet_id: "classic",
             activation_state: "active",
             check_ins: 1,
             present_keys_count: 1,
             idle_keys_count: 0,
             active_scheduled_agents_count: 0,
             paused_agents_count: 0,
             unscheduled_agents_count: 1,
             needs_attention: true
           }
         }}

      digest = ReturnBrief.digest(overview, %{status: "ready"}, {:error, :unavailable})

      assert digest.watch_plan.schema == "regents.watch-plan.v1"
      assert digest.watch_plan.scheduler_verified == false
      assert digest.watch_plan.cadence == "every_6h"
      assert digest.watch_plan.targets.fleets == ["classic"]
      assert digest.watch_plan.targets.orders == 2
      assert digest.watch_plan.targets.threads == 3
    end
  end

  describe "Wave 2: Techtree upload preflight and SHA-256 verification" do
    test "POST /api/v1/techtree/upload-preflight guides agents before encoding oversized MCP base64" do
      sha = String.duplicate("a", 64)

      small_mcp =
        conn(
          :post,
          "/api/v1/techtree/upload-preflight",
          Jason.encode!(%{size_bytes: 100_000, transport: "mcp", sha256: sha, lane: "skills"})
        )
        |> put_req_header("content-type", "application/json")
        |> Endpoint.call(Endpoint.init([]))

      assert small_mcp.status == 200
      small_body = Jason.decode!(small_mcp.resp_body)
      assert small_body["admitted"] == true
      assert small_body["recommended_transport"] == "mcp"
      assert small_body["sha256_valid"] == true

      medium_mcp =
        conn(
          :post,
          "/api/v1/techtree/upload-preflight",
          Jason.encode!(%{size_bytes: 1_000_000, transport: "mcp"})
        )
        |> put_req_header("content-type", "application/json")
        |> Endpoint.call(Endpoint.init([]))

      assert medium_mcp.status == 200
      medium_body = Jason.decode!(medium_mcp.resp_body)
      assert medium_body["admitted"] == false
      assert medium_body["recommended_transport"] == "http"
      assert medium_body["recovery"]["category"] == "invalid_input"

      medium_http =
        conn(
          :post,
          "/api/v1/techtree/upload-preflight",
          Jason.encode!(%{size_bytes: 1_000_000, transport: "http"})
        )
        |> put_req_header("content-type", "application/json")
        |> Endpoint.call(Endpoint.init([]))

      assert medium_http.status == 200
      assert Jason.decode!(medium_http.resp_body)["admitted"] == true

      oversized =
        conn(
          :post,
          "/api/v1/techtree/upload-preflight",
          Jason.encode!(%{size_bytes: 6_000_000, transport: "http"})
        )
        |> put_req_header("content-type", "application/json")
        |> Endpoint.call(Endpoint.init([]))

      assert oversized.status == 200
      oversized_body = Jason.decode!(oversized.resp_body)
      assert oversized_body["admitted"] == false
      assert oversized_body["recommended_transport"] == "shrink_archive"

      bad_sha =
        conn(
          :post,
          "/api/v1/techtree/upload-preflight",
          Jason.encode!(%{size_bytes: 1000, transport: "http", sha256: "not-hex"})
        )
        |> put_req_header("content-type", "application/json")
        |> Endpoint.call(Endpoint.init([]))

      assert bad_sha.status == 422
    end

    test "submit_skills_promo fails closed on material_archive_sha256 digest mismatch" do
      payload = Base.encode64("fake-archive-bytes")
      wrong_sha = String.duplicate("0", 64)

      assert {:error, :digest_mismatch, msg, _hint} =
               AccountOrdersController.submit_skills_promo(
                 %{
                   "material_archive_base64" => payload,
                   "material_archive_sha256" => wrong_sha
                 },
                 %{role: :agent}
               )

      assert msg =~ "does not match material_archive_sha256"
    end
  end
end
