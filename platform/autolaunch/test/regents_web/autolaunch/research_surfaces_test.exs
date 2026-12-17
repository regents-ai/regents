defmodule RegentsWeb.Autolaunch.ResearchSurfacesTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias Regents.Autolaunch.Automations
  alias RegentsWeb.Autolaunch.AgentTools.Market

  alias RegentsWeb.Autolaunch.{MarketAnswer, TradeAnswer, TradeLive}
  alias RegentsWeb.{Endpoint, McpConnectors, Router}

  setup_all do
    Application.ensure_all_started(:phoenix)
    unless Process.whereis(Regents.PubSub),
      do: start_supervised!({Phoenix.PubSub, name: Regents.PubSub})

    unless Process.whereis(Endpoint),
      do: start_supervised!({Endpoint, server: false})

    Application.ensure_all_started(:cachex)

    unless Process.whereis(MarketAnswer.cache()),
      do: start_supervised!({Cachex, name: MarketAnswer.cache()})

    unless Process.whereis(Regents.Autolaunch.TaskSupervisor),
      do: start_supervised!({Task.Supervisor, name: Regents.Autolaunch.TaskSupervisor})
    :ok
  end

  setup do
    # This fixture covers the base feed without another test's live market readings.
    Cachex.del(:autolaunch_market_intelligence, :snapshot)

    # A public auction title is untrusted text, even when syndicated.
    Cachex.put!(MarketAnswer.cache(), %{"limit" => "20", "sort" => "newest"}, %{
      data: [
        %{
          id: "auction-1",
          title: "A & B <script>",
          chain: "base",
          state: "graduated",
          token_symbol: "ABC"
        }
      ]
    })

    :ok
  end

  test "RSS parses and decodes an untrusted auction title as text" do
    conn = get("/autolaunch/feed.xml", "application/rss+xml")
    assert conn.status == 200
    assert [media] = Plug.Conn.get_resp_header(conn, "content-type")
    assert media =~ "application/rss+xml"
    rss = parse_rss(conn.resp_body)
    assert rss["root"] == "rss"
    assert rss["version"] == "2.0"
    assert "A & B <script>" in rss["titles"]
    assert rss["scripts"] == 0
  end

  test "JSON Feed has persistent unique IDs and carries the same entries as RSS" do
    conn = get("/api/v1/autolaunch/feed.json", "application/feed+json")
    assert conn.status == 200
    assert [media] = Plug.Conn.get_resp_header(conn, "content-type")
    assert media =~ "application/feed+json"
    feed = Jason.decode!(conn.resp_body)
    assert feed["version"] == "https://jsonfeed.org/version/1.1"
    assert feed["feed_url"] == Endpoint.url() <> "/api/v1/autolaunch/feed.json"
    ids = Enum.map(feed["items"], & &1["id"])
    assert ids == Enum.uniq(ids)

    assert Enum.sort(Enum.uniq(Enum.flat_map(feed["items"], & &1["tags"]))) ==
             ~w(Auction Automation Earn Stock)

    xml_conn = get("/autolaunch/feed.xml")
    assert parse_rss(xml_conn.resp_body)["ids"] == ids
    assert Enum.all?(feed["items"], &(&1["content_text"] != "" and URI.parse(&1["url"]).host))
  end

  test "repeat feed polling honors the exact document ETag" do
    first = get("/api/v1/autolaunch/feed.json")
    [tag] = Plug.Conn.get_resp_header(first, "etag")
    second = get("/api/v1/autolaunch/feed.json", "*/*", [{"if-none-match", tag}])
    assert second.status == 304
    assert second.resp_body == ""
  end

  test "every listed bundle downloads a parseable skill with matching calls and schedule" do
    index = get("/api/v1/autolaunch/automations").resp_body |> Jason.decode!()
    assert index["timezone"] == "UTC"

    for row <- index["automations"] do
      conn = get(row["bundle_url"], "text/markdown")
      assert conn.status == 200
      assert ["", yaml, instructions] = String.split(conn.resp_body, "---\n", parts: 3)
      assert %{"name" => name, "description" => description} = YamlElixir.read_from_string!(yaml)
      assert name == row["slug"]
      assert description != ""
      for field <- ~w(cron cli http), do: assert(instructions =~ row[field])

      for field <- ~w(mcp webmcp) do
        assert instructions =~ row[field]["name"]
        assert row[field]["arguments"] == row["arguments"]
      end

      [_, params] = Regex.run(~r/```json\n([^\n]+)\n```/, instructions)
      fields = row["arguments"]
      args = if fields == %{}, do: %{}, else: %{"input" => fields}
      assert Jason.decode!(params) == %{"name" => row["mcp"]["name"], "arguments" => args}
      assert instructions =~ "UTC"
      assert row["http"] |> URI.parse() |> Map.fetch!(:path) |> is_binary()
    end
  end

  test "an unknown skill and an arbitrary filename cannot select files" do
    for name <- ["missing.md", "config.exs", "cross-chain-stock-spread-watch.md.md"] do
      assert get("/autolaunch/automations/" <> name).status == 404
    end
  end

  test "hosted MCP and HTTP return the same plan for every goal" do
    for {goal, specific} <- [
          {"optimize_yield", %{"current_apy_bps" => "125", "gas_usd" => "0.17"}},
          {"idle_cash_to_tbill_sgov", %{"preference" => "steakhouse"}},
          {"stock_rotation", %{"sell" => "AAPL", "buy" => "NVDA"}},
          {"best_stock_execution", %{"symbol" => "MSFT"}}
        ] do
      args = Map.merge(%{"goal" => goal, "amount" => "101.001"}, specific)
      http = get("/api/v1/autolaunch/strategies/plan?" <> URI.encode_query(args)) |> payload()
      assert http == hosted(:strategy_plan, args)
      assert http["non_custodial"]
    end
  end

  test "spread scan preserves both venue failures through HTTP and MCP without RPC" do
    for key <- [:autolaunch_base_deployment, :autolaunch_robinhood_deployment] do
      old = Application.fetch_env(:regents, key)
      Application.delete_env(:regents, key)

      on_exit(fn ->
        if match?({:ok, _}, old), do: Application.put_env(:regents, key, elem(old, 1))
      end)
    end

    result = get("/api/v1/autolaunch/trade/spreads?symbols=AAPL") |> payload()
    assert result == hosted(:trade_spreads, %{symbols: "AAPL"})
    assert result["spreads"] == []
    assert Enum.sort(Enum.map(result["errors"], & &1["chain"])) == ~w(base robinhood)
  end

  test "a structured yield observation and its JSON encoding produce the same plan" do
    rates = %{"robinhood-morpho-steakhouse-usdg" => 520}

    args = %{
      "goal" => "optimize_yield",
      "amount" => "100",
      "asset" => "USDG",
      "current_apy_bps" => "400"
    }

    http_args = Map.put(args, "vault_apys", Jason.encode!(rates))
    http = get("/api/v1/autolaunch/strategies/plan?" <> URI.encode_query(http_args)) |> payload()
    assert http == hosted(:strategy_plan, Map.put(args, "vault_apys", rates))
    assert Enum.any?(http["comparison"]["candidates"], &(&1["observed_apy_bps"] == 520))
  end

  test "structured execution observations select the same result through HTTP and hosted MCP" do
    obs = %{
      "as_of" => 160,
      "base" => %{
        "timestamp" => 130,
        "funded" => true,
        "symbol" => "NVDAc",
        "amount" => "100",
        "gas_usd" => "1",
        "min_shares" => "0.5"
      }
    }

    args = %{"goal" => "best_stock_execution", "amount" => "100", "symbol" => "NVDA"}
    query = URI.encode_query(Map.put(args, "execution_quotes", Jason.encode!(obs)))
    http = get("/api/v1/autolaunch/strategies/plan?" <> query) |> payload()
    assert http == hosted(:strategy_plan, Map.put(args, "execution_quotes", obs))
    assert http["comparison"]["selected"] == "base"
  end

  test "the adapter treats omitted and nil optionals alike while refusing unknown keys" do
    args = %{goal: "stock_rotation", sell: "AAPL", buy: "NVDA", amount: "1"}
    assert {:ok, plan} = TradeAnswer.plan(args)

    assert {:ok, ^plan} =
             TradeAnswer.plan(Map.merge(args, %{vault_apys: nil, slippage_bps: nil, chain: nil}))

    assert {:error, %{code: "invalid_request"}} = TradeAnswer.plan(Map.put(args, :bogus, nil))
    assert {:error, %{code: "invalid_request"}} = TradeAnswer.spreads(%{bogus: nil})

    assert {:error, %{code: "invalid_symbols"}} =
             TradeAnswer.spreads(%{amount: nil, symbols: "UNKNOWN"})

    for invalid <- [[], false, 1.2] do
      assert {:error, %{code: "invalid_request"}} =
               TradeAnswer.plan(Map.put(args, :execution_quotes, invalid))

      assert {:error, %{code: "invalid_request"}} = TradeAnswer.spreads(%{amount: invalid})
    end
  end

  test "hosted input checks accept optional nulls and only object observations" do
    [tool] = AshAi.exposed_tools(actions: [{Market, [:strategy_plan]}])
    schema = AshAi.Tools.parameter_schema(tool, strict: false)

    for field <- ~w(vault_apys execution_quotes) do
      choices = get_in(schema, ["properties", "input", "properties", field, "anyOf"])
      assert Enum.sort(Enum.map(choices, & &1["type"])) == ["object", "string"]
    end

    input = %{"goal" => "optimize_yield", "amount" => "5", "current_apy_bps" => nil}

    for rates <- [nil, %{}, "{}"] do
      args = %{"input" => Map.put(input, "vault_apys", rates)}
      assert {:ok, ^args} = Router.mcp_check_input(tool, args, %{})
      assert {:ok, _, %{goal: "optimize_yield"}} = AshAi.Tools.execute(tool, args, %{})
    end

    for bad <- [%{"extra" => nil}, %{"vault_apys" => "null"}, %{"vault_apys" => []}] do
      assert {:error, _} = Router.mcp_check_input(tool, %{"input" => Map.merge(input, bad)}, %{})
    end
  end

  test "nested query parameters cannot change the contracted tool argument types" do
    assert get("/api/v1/autolaunch/trade/spreads?symbols[]=AAPL").status == 422

    assert get("/api/v1/autolaunch/strategies/plan?goal=optimize_yield&amount=1&vault_apys[x]=80").status ==
             422
  end

  test "public schemas and CLI flags match the hosted tools and routed HTTP methods" do
    cli = File.read!("../cli/autolaunch/commands.json") |> Jason.decode!()
    {:ok, manifest} = Regents.SiteTools.manifest("autolaunch")
    openapi = RegentsWeb.PublicDocuments.openapi()

    for {tool, action} <- [
          {"autolaunch_trade_spreads", :trade_spreads},
          {"autolaunch_strategy_plan", :strategy_plan},
          {"autolaunch_automations", :automations}
        ] do
      browser = Enum.find(manifest["tools"], &(&1["name"] == tool))
      command = Enum.find(cli["commands"], &(&1["webmcp"] == tool))
      path = command["path"]
      schema = get_in(openapi, ["paths", path, "get"])
      assert command["method"] == "GET"
      assert schema["operationId"] == command["operation_id"]
      assert browser["interfaces"]["cli"]["command"] == "regents call #{tool} --scope autolaunch"
      assert browser["interfaces"]["http"] == "GET " <> path
      assert browser["interfaces"]["mcp"] == tool
      assert tool in Enum.map(McpConnectors.allowed_tools(:autolaunch), &to_string/1)
      assert %{plug: _} = Phoenix.Router.route_info(Router, "GET", path, "localhost")
      keys = browser["input_schema"]["properties"] |> Map.keys() |> Enum.sort()
      assert keys == Enum.sort(Enum.map(command["flags"], & &1["field"]))
      assert keys == Enum.sort(Enum.map(schema["parameters"] || [], & &1["name"]))
      action = Ash.Resource.Info.action(Market, action)
      assert keys == Enum.sort(Enum.map(action.arguments, &Atom.to_string(&1.name)))
    end

    assert hosted(:automations, %{}) ==
             Jason.decode!(get("/api/v1/autolaunch/automations").resp_body)
  end

  test "every skill references a public tool from the actual hosted and browser catalogs" do
    {:ok, manifest} = Regents.SiteTools.manifest("autolaunch")
    allowed = Enum.map(McpConnectors.allowed_tools(:autolaunch), &to_string/1)

    {:ok, %{automations: rows}} = Automations.list()

    for row <- rows do
      assert row.mcp.name in allowed
      assert tool = Enum.find(manifest["tools"], &(&1["name"] == row.webmcp.name))
      assert tool["interfaces"]["mcp"] == row.mcp.name
      assert tool["authentication"] == "public"
    end
  end

  test "served product discovery links point to each scoped connector and the A2A card" do
    for product <- ~w(patchbay techtree autolaunch keyfleet), doc <- ~w(llms.txt skill.md) do
      conn = get("/#{product}/#{doc}")
      assert conn.status == 200
      assert conn.resp_body =~ "/mcp/#{product}", "#{product}/#{doc}"
      assert conn.resp_body =~ "/.well-known/agent-card.json", "#{product}/#{doc}"

      if product == "autolaunch" do
        for path <- [
              "/autolaunch/feed.xml",
              "/api/v1/autolaunch/feed.json",
              "/api/v1/autolaunch/automations"
            ],
            do: assert(conn.resp_body =~ path)
      end
    end
  end

  test "the Trade planner previews the actual rotation and names the confirmed receipt for the next leg" do
    params = %{"goal" => "stock_rotation", "amount" => "1.5", "sell" => "AAPL", "buy" => "NVDA"}
    socket = %Phoenix.LiveView.Socket{assigns: %{__changed__: %{}, scan: nil}}
    {:noreply, preview} = TradeLive.handle_event("preview_strategy", params, socket)

    html =
      render_component(
        &TradeLive.research/1,
        Map.take(preview.assigns, [:plan, :scan, :strategy_inputs])
      )

    {:ok, page} = Floki.parse_document(html)
    assert Floki.find(page, "#strategy select[name=chain]") != []

    assert Enum.map(Floki.find(page, "#strategy ol code"), &Floki.text/1) ==
             ~w(autolaunch_trade_quote autolaunch_trade_quote autolaunch_trade_prepare autolaunch_trade_quote autolaunch_trade_prepare)

    assert Floki.text(page) =~ "USDG"
    assert Floki.text(page) =~ "autolaunch_trade_prepare"

    {:noreply, changed} =
      TradeLive.handle_event("strategy_inputs", %{"goal" => "optimize_yield"}, preview)

    assert is_nil(changed.assigns.plan)
  end

  test "the spread panel displays both prices, signed basis points and a missing venue" do
    scan = %{
      amount: "100",
      spreads: [
        %{ticker: "NVDA", spread_bps: -25, base_price_usd: "198.5", robinhood_price_usd: "199"}
      ],
      errors: [%{ticker: "AAPL", chain: "robinhood", reason: "stale_quote"}]
    }

    html =
      render_component(&TradeLive.research/1, plan: nil, scan: {:ok, scan}, strategy_inputs: %{})

    {:ok, page} = Floki.parse_document(html)
    text = page |> Floki.find("#spreads") |> Floki.text()

    for field <- ["NVDA", "-25 bps", "198.5 USDC", "199 USDG", "AAPL", "stale quote"],
        do: assert(text =~ field)
  end

  defp parse_rss(body) do
    # The offline evaluator already requires Python. Parse with its strict XML reader.
    reader = """
    import sys, json, xml.etree.ElementTree as ET
    root = ET.fromstring(sys.argv[1])
    items = root.findall("channel/item")
    print(json.dumps(dict(root=root.tag, version=root.get("version"),
      titles=[i.findtext("title") for i in items], ids=[i.findtext("guid") for i in items],
      scripts=len(root.findall(".//script")))))
    """

    {json, 0} = System.cmd("python3", ["-c", reader, body])
    Jason.decode!(json)
  end

  defp hosted(action, args) do
    {:ok, data} = Market |> Ash.ActionInput.for_action(action, args) |> Ash.run_action(actor: nil)
    data |> Jason.encode!() |> Jason.decode!()
  end

  defp get(path, accept \\ "*/*", headers \\ []) do
    conn =
      Plug.Test.conn(:get, path)
      |> Plug.Conn.fetch_query_params()
      |> Plug.Conn.put_private(:phoenix_endpoint, Endpoint)

    [{"accept", accept} | headers]
    |> Enum.reduce(conn, fn {name, value}, req -> Plug.Conn.put_req_header(req, name, value) end)
    |> Router.call(Router.init([]))
  end

  defp payload(conn) do
    assert conn.status == 200, conn.resp_body
    Jason.decode!(conn.resp_body)["data"]
  end
end
