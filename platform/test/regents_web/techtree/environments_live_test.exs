defmodule RegentsWeb.Techtree.EnvironmentsLiveTest do
  use ExUnit.Case, async: true

  alias RegentsWeb.{Endpoint, PublicDocuments}
  alias RegentsWeb.Techtree.{EnvironmentsLive, FrontierExchange, HomeLive, Layouts}

  describe "FrontierExchange compiled catalog and discovery registration" do
    test "exposes verified COGS-free catalog, SHA-256 digest, and category filters" do
      catalog = FrontierExchange.catalog()
      assert catalog["schema"] == "techtree.frontier_exchange.v1"
      assert byte_size(FrontierExchange.sha256()) == 64

      assert [_, _, _ | _] = FrontierExchange.packs("all")
      assert [_ | _] = FrontierExchange.packs("frontier_self_play")
      assert [_ | _] = FrontierExchange.packs("trace_refinery")
      assert [_ | _] = FrontierExchange.packs("harness_uplift")

      raw_json = FrontierExchange.json_binary()
      refute raw_json =~ "compute_units_used"
      refute raw_json =~ "spent_usd"
      refute raw_json =~ "cost_cents"

      md = FrontierExchange.markdown()
      assert md =~ "# Techtree Frontier RL Environment Exchange"
      assert md =~ "Frontier ZPD Self-Play"
      assert md =~ "Privacy-Preserving Trace Refinery"
      assert md =~ "4-Layer Harness Uplift"
    end

    test "registers description, sitemap, and llms.txt discovery links" do
      assert Layouts.description("/techtree/environments") =~ "Frontier RL Environment Exchange"
      assert PublicDocuments.sitemap() =~ "/techtree/environments</loc>"

      llms = RegentsWeb.Techtree.PublicDocuments.llms("https://regents.sh")
      assert llms =~ "https://regents.sh/techtree/environments"
      assert llms =~ "https://regents.sh/techtree/environments.json"
      assert llms =~ "https://regents.sh/techtree/environments.md"
    end
  end

  describe "Prominent Frontier Environment Exchange CTAs on /techtree and /techtree/app" do
    test "GET /techtree renders CTA button to /techtree/environments" do
      conn = Plug.Test.conn(:get, "/techtree") |> Endpoint.call(Endpoint.init([]))
      assert conn.status == 200
      assert {:ok, doc} = Floki.parse_document(conn.resp_body)

      cta = Floki.find(doc, "#pilot-offer a#techtree-exchange-cta")
      assert [_] = cta
      assert Floki.attribute(cta, "href") == ["/techtree/environments"]
      assert Floki.text(cta) =~ "Frontier Environment Exchange"
    end

    test "GET /techtree/app renders CTA button to /techtree/environments" do
      conn = Plug.Test.conn(:get, "/techtree/app") |> Endpoint.call(Endpoint.init([]))
      assert conn.status == 200
      assert {:ok, doc} = Floki.parse_document(conn.resp_body)

      cta = Floki.find(doc, "#pilot-offer a#techtree-app-exchange-cta")
      assert [_] = cta
      assert Floki.attribute(cta, "href") == ["/techtree/environments"]
      assert Floki.text(cta) =~ "Frontier Environment Exchange"
      assert HomeLive.markdown() =~ "[Frontier Environment Exchange](/techtree/environments)"
    end
  end

  describe "GET /techtree/environments, Markdown negotiation, and raw artifact endpoints" do
    test "GET /techtree/environments renders two-sided exchange cards, telemetry strip, and pack ledger" do
      conn = Plug.Test.conn(:get, "/techtree/environments") |> Endpoint.call(Endpoint.init([]))
      assert conn.status == 200
      assert {:ok, doc} = Floki.parse_document(conn.resp_body)

      assert Floki.find(doc, "#exchange-opening h1") |> Floki.text() =~
               "Frontier RL Environment Exchange"

      assert [_] = Floki.find(doc, "#exchange-side-diffusion")
      assert [_] = Floki.find(doc, "#exchange-side-training")
      assert [_] = Floki.find(doc, "#exchange-download-json")
      assert [_] = Floki.find(doc, "#exchange-copy-json")
      assert [_] = Floki.find(doc, "#exchange-copy-markdown")
      assert Floki.find(doc, "#exchange-packs-table tbody tr") |> length() >= 3
    end

    test "GET /techtree/environments?category=frontier_self_play filters packs cleanly" do
      conn =
        Plug.Test.conn(:get, "/techtree/environments?category=frontier_self_play")
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 200
      assert {:ok, doc} = Floki.parse_document(conn.resp_body)
      assert [_, _] = rows = Floki.find(doc, "#exchange-packs-table tbody tr")
      assert Floki.text(rows) =~ "Opus 5.5 Transitive Policy-Interval DAG"
      assert Floki.text(rows) =~ "Frontier ZPD Self-Play"
    end

    test "GET /techtree/environments with Accept: text/markdown returns Markdown edition" do
      conn =
        Plug.Test.conn(:get, "/techtree/environments")
        |> Plug.Conn.put_req_header("accept", "text/markdown")
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 200
      assert Plug.Conn.get_resp_header(conn, "content-type") |> List.first() =~ "text/markdown"
      assert conn.resp_body =~ EnvironmentsLive.markdown()
    end

    test "GET /techtree/environments.json and /techtree/environments.md serve exact downloadable artifacts" do
      json_conn =
        Plug.Test.conn(:get, "/techtree/environments.json?download=1")
        |> Endpoint.call(Endpoint.init([]))

      assert json_conn.status == 200

      assert Plug.Conn.get_resp_header(json_conn, "content-type") |> List.first() =~
               "application/json"

      assert Plug.Conn.get_resp_header(json_conn, "content-disposition") |> List.first() =~
               "attachment"

      assert {:ok, decoded} = Jason.decode(json_conn.resp_body)
      assert decoded["schema"] == "techtree.frontier_exchange.v1"

      md_conn =
        Plug.Test.conn(:get, "/techtree/environments.md")
        |> Endpoint.call(Endpoint.init([]))

      assert md_conn.status == 200
      assert Plug.Conn.get_resp_header(md_conn, "content-type") |> List.first() =~ "text/markdown"
      assert md_conn.resp_body =~ "# Techtree Frontier RL Environment Exchange"
    end
  end

  describe "Pack Detail LiveView (/techtree/environments/:id) and Public REST API (/api/v1/techtree/environments)" do
    test "GET /techtree/environments/:id renders verbatim Opus spec, task ledger, red-team checks, and rerun commands" do
      id = "frontier-self-play-opus-dag-v3"

      conn =
        Plug.Test.conn(:get, "/techtree/environments/#{id}")
        |> Endpoint.call(Endpoint.init([]))

      assert conn.status == 200
      assert {:ok, doc} = Floki.parse_document(conn.resp_body)

      assert Floki.find(doc, "#exchange-pack-opening h1") |> Floki.text() =~
               "Opus 5.5 Transitive Policy-Interval DAG"

      assert Floki.find(doc, "#pack-representative-spec") |> Floki.text() =~ "policy_eval.py"
      assert Floki.find(doc, "#pack-representative-spec") |> Floki.text() =~ "Decimal"
      assert [_] = Floki.find(doc, "#pack-task-policy_interval_dag_g1")
      assert [_] = Floki.find(doc, "#pack-task-ledger_idempotent_fx_g1")
      assert Floki.find(doc, "#pack-red-team-checks tbody tr") |> length() >= 10
      assert Floki.find(doc, "#pack-offline-rerun") |> Floki.text() =~ "self_play.cli"

      assert Layouts.description("/techtree/environments/#{id}") =~ "Opus 5.5"
      assert PublicDocuments.sitemap() =~ "/techtree/environments/#{id}</loc>"
    end

    test "GET /techtree/environments/:id returns 404 for unknown pack and serves Accept: text/markdown for valid pack" do
      id = "frontier-self-play-opus-dag-v3"

      md_conn =
        Plug.Test.conn(:get, "/techtree/environments/#{id}")
        |> Plug.Conn.put_req_header("accept", "text/markdown")
        |> Endpoint.call(Endpoint.init([]))

      assert md_conn.status == 200
      assert Plug.Conn.get_resp_header(md_conn, "content-type") |> List.first() =~ "text/markdown"
      assert md_conn.resp_body =~ "policy_interval_dag_g1"
      assert md_conn.resp_body =~ "4-Stage Adversarial Red-Team Fortress Checks"

      err =
        assert_raise RegentsWeb.NotFoundError, fn ->
          Plug.Test.conn(:get, "/techtree/environments/nonexistent-pack-id")
          |> Endpoint.call(Endpoint.init([]))
        end

      assert Plug.Exception.status(err) == 404
    end

    test "GET /techtree/environments/:id/pack.json and pack.md serve downloadable COGS-free artifacts" do
      id = "frontier-self-play-enterprise-systems-v1"

      json_conn =
        Plug.Test.conn(:get, "/techtree/environments/#{id}/pack.json?download=1")
        |> Endpoint.call(Endpoint.init([]))

      assert json_conn.status == 200

      assert Plug.Conn.get_resp_header(json_conn, "content-disposition") |> List.first() =~
               "attachment"

      assert {:ok, decoded} = Jason.decode(json_conn.resp_body)
      assert decoded["id"] == id
      assert Enum.count(decoded["tasks"]) == 7
      refute json_conn.resp_body =~ "spent_usd"
      refute json_conn.resp_body =~ "compute_units_used"

      md_conn =
        Plug.Test.conn(:get, "/techtree/environments/#{id}/pack.md")
        |> Endpoint.call(Endpoint.init([]))

      assert md_conn.status == 200
      assert md_conn.resp_body =~ "composed_policy_ledger_g2"

      missing_conn =
        Plug.Test.conn(:get, "/techtree/environments/nope/pack.json")
        |> Endpoint.call(Endpoint.init([]))

      assert missing_conn.status == 404
    end

    test "GET /api/v1/techtree/environments and /:id serve public COGS-free JSON API without colliding with /environments/uplift" do
      index_conn =
        Plug.Test.conn(:get, "/api/v1/techtree/environments?category=frontier_self_play")
        |> Endpoint.call(Endpoint.init([]))

      assert index_conn.status == 200
      assert {:ok, idx} = Jason.decode(index_conn.resp_body)
      assert idx["category"] == "frontier_self_play"
      assert [_, _] = idx["packs"]

      assert Enum.all?(
               idx["packs"],
               &String.starts_with?(&1["api_url"], "/api/v1/techtree/environments/")
             )

      show_conn =
        Plug.Test.conn(
          :get,
          "/api/v1/techtree/environments/cloak-privacy-trace-refinery-billing-v1"
        )
        |> Endpoint.call(Endpoint.init([]))

      assert show_conn.status == 200
      assert {:ok, pack} = Jason.decode(show_conn.resp_body)
      assert pack["id"] == "cloak-privacy-trace-refinery-billing-v1"
      assert byte_size(pack["pack_sha256"]) == 64
      refute show_conn.resp_body =~ "spent_usd"
      refute show_conn.resp_body =~ "compute_units_used"

      not_found_conn =
        Plug.Test.conn(:get, "/api/v1/techtree/environments/does-not-exist")
        |> Endpoint.call(Endpoint.init([]))

      assert not_found_conn.status == 404
      assert {:ok, %{"error" => "pack_not_found"}} = Jason.decode(not_found_conn.resp_body)

      # Existing call-less x402/MPP environments uplift route must remain untouched and reachable
      route =
        Phoenix.Router.route_info(
          RegentsWeb.Router,
          "GET",
          "/api/v1/techtree/environments/uplift",
          "regents.sh"
        )

      assert route.plug == RegentsWeb.Techtree.SkillsX402Controller
      assert route.plug_opts == :discovery

      llms = RegentsWeb.Techtree.PublicDocuments.llms("https://regents.sh")
      assert llms =~ "GET https://regents.sh/api/v1/techtree/environments"
    end

    test "4-way parity for techtree_environments and techtree_environment_show across MCP, WebMCP manifest, CLI, and OpenAPI" do
      mcp_names =
        RegentsWeb.Techtree.AgentTools
        |> AshAi.Info.tools()
        |> Enum.map(&Atom.to_string(&1.name))
        |> MapSet.new()

      manifest = File.read!("priv/techtree/tool_manifest.json") |> Jason.decode!()
      commands = File.read!("../cli/techtree/commands.json") |> Jason.decode!()
      openapi = File.read!("priv/techtree/openapi.json") |> Jason.decode!()

      for tool_name <- ~w(techtree_environments techtree_environment_show) do
        assert MapSet.member?(mcp_names, tool_name), "Missing #{tool_name} in AgentTools"

        manifest_entry = Enum.find(manifest["tools"], &(&1["name"] == tool_name))
        assert manifest_entry != nil, "Missing #{tool_name} in priv/techtree/tool_manifest.json"
        assert manifest_entry["interfaces"]["webmcp"] == tool_name
        assert manifest_entry["interfaces"]["mcp"] == tool_name

        cmd_entry = Enum.find(commands["commands"], &(&1["webmcp"] == tool_name))
        assert cmd_entry != nil, "Missing #{tool_name} in cli/techtree/commands.json"
        assert cmd_entry["path"] == manifest_entry["http"]["path"]
        assert cmd_entry["operation_id"] == manifest_entry["operation_id"]

        path_spec = openapi["paths"][manifest_entry["http"]["path"]]
        assert path_spec != nil, "Missing OpenAPI path #{manifest_entry["http"]["path"]}"
        assert path_spec["get"]["operationId"] == manifest_entry["operation_id"]
      end

      # Directly execute the read-only Ash MCP actions
      assert {:ok, list_res} =
               RegentsWeb.Techtree.AgentTools.Public
               |> Ash.ActionInput.for_action(:environments, %{category: "frontier_self_play"})
               |> Ash.run_action()

      assert list_res["category"] == "frontier_self_play"
      assert [_, _] = list_res["packs"]

      assert {:ok, show_res} =
               RegentsWeb.Techtree.AgentTools.Public
               |> Ash.ActionInput.for_action(:environment_show, %{
                 id: "frontier-self-play-opus-dag-v3"
               })
               |> Ash.run_action()

      assert show_res["id"] == "frontier-self-play-opus-dag-v3"
      assert byte_size(show_res["pack_sha256"]) == 64

      assert {:error, %Ash.Error.Invalid{errors: [err]}} =
               RegentsWeb.Techtree.AgentTools.Public
               |> Ash.ActionInput.for_action(:environment_show, %{id: "missing-pack"})
               |> Ash.run_action()

      assert err.body.error.code == "pack_not_found"
    end
  end
end
