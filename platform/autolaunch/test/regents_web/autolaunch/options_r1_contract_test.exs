defmodule RegentsWeb.Autolaunch.OptionsR1ContractTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]
  import Plug.Conn
  import Plug.Test

  alias Regents.Autolaunch.Options.{Config, Service}
  alias RegentsWeb.Autolaunch.{OpenApi, OptionsLive, Prelaunch, ToolManifest}
  alias RegentsWeb.{Endpoint, McpConnectors, NotFoundError}

  @fixture_path Path.expand(
                  "../../fixtures/autolaunch/Autolaunch-Greek-Base-2026-12-16.json",
                  __DIR__
                )
  @fixture @fixture_path |> File.read!() |> Jason.decode!()
  @cbbtc "0xcbb7c0000ab88b473b1f5afd9ef808440eed33bf"
  @wallet "0x0000000000000000000000000000000000000042"
  @now_s 1_797_444_769

  @env_keys [
    :prelaunch_read_only,
    :autolaunch_options,
    :autolaunch_options_greek,
    :covered_calls_deployment
  ]

  setup_all do
    {:ok, _} = Application.ensure_all_started(:phoenix)

    unless Process.whereis(Regents.PubSub),
      do: start_supervised!({Phoenix.PubSub, name: Regents.PubSub})

    unless Process.whereis(Regents.RateLimiter),
      do: start_supervised!(Regents.RateLimiter)

    unless Process.whereis(Endpoint),
      do: start_supervised!({Endpoint, server: false})

    :ok
  end

  setup do
    previous = Enum.map(@env_keys, &{&1, Application.fetch_env(:regents, &1)})
    Enum.each(@env_keys, &Application.delete_env(:regents, &1))

    on_exit(fn ->
      for {key, stored} <- previous do
        case stored do
          {:ok, value} -> Application.put_env(:regents, key, value)
          :error -> Application.delete_env(:regents, key)
        end
      end
    end)

    :ok
  end

  describe "T07 flag-off isolation across HTTP, MCP, ToolManifest, and OptionsLive" do
    test "flags off by default return 404/503, hide all 3 tools, and raise NotFoundError on UI" do
      refute Config.enabled?()

      assert get_json("/api/v1/autolaunch/options/markets").status == 404
      assert post_json("/api/v1/autolaunch/options/preview", %{}).status in [404, 503]

      Application.put_env(:regents, :prelaunch_read_only, false)
      prev_off = post_json("/api/v1/autolaunch/options/preview", %{})
      assert prev_off.status == 404
      assert Jason.decode!(prev_off.resp_body)["error"]["code"] == "options_disabled"
      assert ["no-store"] = get_resp_header(prev_off, "cache-control")

      assert get_json("/api/v1/autolaunch/me/options").status == 404

      tool_names = MapSet.new(ToolManifest.page_tools(), & &1["name"])
      allowed = MapSet.new(McpConnectors.allowed_tools(:autolaunch))
      public_names = MapSet.new(McpConnectors.public_tool_names(:autolaunch))

      for {name, atom} <- [
            {"autolaunch_options_markets", :autolaunch_options_markets},
            {"autolaunch_options_preview", :autolaunch_options_preview},
            {"autolaunch_options_positions", :autolaunch_options_positions}
          ] do
        refute MapSet.member?(tool_names, name)
        refute MapSet.member?(allowed, atom)
        refute MapSet.member?(public_names, name)
      end

      assert_raise NotFoundError, fn ->
        OptionsLive.mount(%{}, %{}, build_socket())
      end
    end
  end

  describe "T07 flag-on HTTP, OpenAPI, CLI, prelaunch, and Hosted MCP parity" do
    test "exposes all 4 OpenAPI routes, respects prelaunch read-only, and keeps V2 intact" do
      spec = OpenApi.document()

      for {path, method, op_id} <- [
            {"/api/v1/autolaunch/options/markets", "get", "listAutolaunchOptionsMarkets"},
            {"/api/v1/autolaunch/options/preview", "post", "previewAutolaunchOption"},
            {"/api/v1/autolaunch/me/options", "get", "listMyAutolaunchOptions"},
            {"/api/agent/v1/autolaunch/options/positions", "get",
             "listAgentAutolaunchOptionsPositions"}
          ] do
        assert get_in(spec, ["paths", path, method, "operationId"]) == op_id
      end

      # Existing V2 read route still exists in OpenAPI
      assert is_map(get_in(spec, ["paths", "/api/v1/autolaunch/covered-calls/{symbol}", "get"]))

      # No R2/R3 write routes exposed
      refute Map.has_key?(spec["paths"], "/api/v1/autolaunch/options/quote")
      refute Map.has_key?(spec["paths"], "/api/v1/autolaunch/options/orders")
      refute Map.has_key?(spec["paths"], "/api/v1/autolaunch/options/markets/create")

      Application.put_env(:regents, :autolaunch_options, :on)
      Application.put_env(:regents, :prelaunch_read_only, true)
      assert Prelaunch.open?("POST", ~w(api v1 autolaunch options preview))

      # Markets rejects unknown query key and unsupported chain
      bad_key = get_json("/api/v1/autolaunch/options/markets?bogus=1")
      assert bad_key.status == 422
      assert ["no-store"] = get_resp_header(bad_key, "cache-control")

      bad_chain = get_json("/api/v1/autolaunch/options/markets?chain_id=1")
      assert bad_chain.status == 422
      bad_chain_body = Jason.decode!(bad_chain.resp_body)
      assert bad_chain_body["error"]["code"] == "unsupported_chain"
      assert bad_chain_body["error"]["field"] == "chain_id"

      # Empty disabled-venues response returns 200 with executable: false
      ok_mkts = get_json("/api/v1/autolaunch/options/markets")
      assert ok_mkts.status == 200
      mkts_body = Jason.decode!(ok_mkts.resp_body)
      assert mkts_body["data"]["executable"] == false
      assert mkts_body["data"]["markets"] == []
      assert ["public, max-age=15"] = get_resp_header(ok_mkts, "cache-control")

      # Unauthenticated human endpoint returns 401
      me_conn = get_json("/api/v1/autolaunch/me/options")
      assert me_conn.status == 401
      assert ["no-store"] = get_resp_header(me_conn, "cache-control")

      # Preview works over HTTP under prelaunch read-only with no-store
      preview_req = %{
        "intent" => "sell_cash_secured_put",
        "underlying" => @cbbtc,
        "underlying_decimals" => 8,
        "amount" => "0.01",
        "strike_usdc_per_underlying" => "45000",
        "indication_per_collateral_unit" => "0.04"
      }

      prev_conn = post_json("/api/v1/autolaunch/options/preview", preview_req)
      assert prev_conn.status == 200
      assert ["no-store"] = get_resp_header(prev_conn, "cache-control")
      prev_body = Jason.decode!(prev_conn.resp_body)
      assert prev_body["data"]["collateral_amount_raw"] == "450000000"
      assert prev_body["data"]["gross_premium_usdc_raw"] == "18000000"
      assert prev_body["data"]["strike_raw"] == "22222222222222"
      assert prev_body["data"]["executable"] == false

      # Unknown body key rejected with 422
      assert post_json("/api/v1/autolaunch/options/preview", Map.put(preview_req, "x", 1)).status ==
               422

      # ToolManifest & McpConnectors expose all 3 tools when flag is on (only 2 public)
      tool_names = MapSet.new(ToolManifest.page_tools(), & &1["name"])
      allowed = MapSet.new(McpConnectors.allowed_tools(:autolaunch))
      public_names = MapSet.new(McpConnectors.public_tool_names(:autolaunch))

      assert MapSet.member?(tool_names, "autolaunch_options_markets")
      assert MapSet.member?(tool_names, "autolaunch_options_preview")
      assert MapSet.member?(tool_names, "autolaunch_options_positions")
      assert MapSet.member?(allowed, :autolaunch_options_markets)
      assert MapSet.member?(allowed, :autolaunch_options_preview)
      assert MapSet.member?(allowed, :autolaunch_options_positions)
      assert MapSet.member?(public_names, "autolaunch_options_markets")
      assert MapSet.member?(public_names, "autolaunch_options_preview")
      refute MapSet.member?(public_names, "autolaunch_options_positions")

      # Hosted MCP calls return pure JSON (including Refused errors with field!)
      session_id = init_mcp_session()

      mcp_ok =
        call_mcp("autolaunch_options_preview", %{"input" => preview_req}, session_id)

      refute mcp_ok["isError"] == true
      mcp_data = mcp_ok["content"] |> List.first() |> Map.fetch!("text") |> Jason.decode!()
      assert mcp_data == prev_body["data"]

      mcp_err =
        call_mcp("autolaunch_options_markets", %{"input" => %{"chain_id" => 1}}, session_id)

      assert mcp_err["isError"] == true
      err_text = mcp_err["content"] |> List.first() |> Map.fetch!("text")
      refute String.starts_with?(err_text, "chain_id:")
      err_json = Jason.decode!(err_text)
      assert err_json["error"]["code"] == "unsupported_chain"
      assert err_json["error"]["field"] == "chain_id"

      # Anonymous MCP call to autolaunch_options_positions is rejected with HTTP 401
      mcp_pos_conn =
        post_mcp(
          %{
            "jsonrpc" => "2.0",
            "id" => 99,
            "method" => "tools/call",
            "params" => %{
              "name" => "autolaunch_options_positions",
              "arguments" => %{"input" => %{}}
            }
          },
          session_id
        )

      assert mcp_pos_conn.status == 401
    end
  end

  describe "T06 OptionsLive renders Walkthroughs A, B, C, degraded state, and no signing hooks" do
    test "renders safely with zero signing controls, zero banned copy, and stale-gen drop" do
      Application.put_env(:regents, :autolaunch_options, :on)
      opts = [fixture: @fixture_path, native_books: [@fixture["native"]], now_s: @now_s]

      {:ok, socket} = OptionsLive.mount(%{}, %{}, build_socket())
      assert socket.assigns.markets == []

      {:noreply, socket} =
        OptionsLive.handle_params(%{}, "https://regents.sh/autolaunch/options", socket)

      # Walkthrough A preview + degraded Greek banner
      Application.put_env(:regents, :autolaunch_options_greek, :on)

      {:ok, degraded_markets} =
        Service.markets(%{},
          transport: fn _ -> {:error, :down} end,
          native_books: [@fixture["native"]],
          now_s: @now_s
        )

      {:noreply, s_deg} =
        OptionsLive.handle_async(
          {:markets, socket.assigns.markets_gen},
          {:ok, {false, {:ok, degraded_markets}}},
          socket
        )

      # Stale generation update must be ignored
      {:noreply, s_deg_after} =
        OptionsLive.handle_async(
          {:markets, socket.assigns.markets_gen + 99},
          {:ok, {false, {:ok, %{markets: [], partial: false, venues: %{}}}}},
          s_deg
        )

      assert s_deg_after.assigns.markets_meta.partial == true

      {:ok, prev_a} =
        Service.preview(
          %{
            "intent" => "sell_covered_call",
            "underlying" => "AMZNc",
            "amount" => "1",
            "strike_usdc_per_underlying" => "260"
          },
          opts
        )

      {:noreply, s_a} =
        OptionsLive.handle_async(
          {:preview, s_deg.assigns.preview_gen},
          {:ok, {:ok, prev_a}},
          s_deg
        )

      html_a = render_component(&OptionsLive.render/1, Map.put(s_a.assigns, :socket, s_a))
      assert html_a =~ "Some markets are unavailable"
      assert html_a =~ "No funded bids for these terms"
      assert html_a =~ "Set your own price"
      assert html_a =~ "Check indicative price"
      assert_safe_r1_html(html_a)

      # Walkthrough B preview + 18-row fixture markets
      {:ok, full_markets} = Service.markets(%{}, opts)

      {:noreply, s_mkts} =
        OptionsLive.handle_async(
          {:markets, s_a.assigns.markets_gen},
          {:ok, {false, {:ok, full_markets}}},
          s_a
        )

      {:ok, prev_b} =
        Service.preview(
          %{
            "intent" => "sell_cash_secured_put",
            "underlying" => @cbbtc,
            "amount" => "0.01",
            "strike_usdc_per_underlying" => "45000",
            "indication_per_collateral_unit" => "0.04",
            "expiry_s" => 1_798_185_600,
            "exercise_deadline_s" => 1_798_189_200
          },
          opts
        )

      {:noreply, s_b} =
        OptionsLive.handle_async(
          {:preview, s_mkts.assigns.preview_gen},
          {:ok, {:ok, prev_b}},
          s_mkts
        )

      html_b = render_component(&OptionsLive.render/1, Map.put(s_b.assigns, :socket, s_b))
      assert html_b =~ "You lock 450 USDC."
      assert html_b =~ "Indicative price"
      assert html_b =~ "22222222222222"
      assert html_b =~ "<details"
      assert_safe_r1_html(html_b)

      # Walkthrough C signed-in positions with retired holding + dealer_offline
      signed_in_socket = build_socket(human_id: 42)
      {:ok, s_pos} = OptionsLive.mount(%{}, %{}, signed_in_socket)

      {:noreply, s_pos} =
        OptionsLive.handle_params(
          %{"tab" => "positions"},
          "https://regents.sh/autolaunch/options?tab=positions",
          s_pos
        )

      pos_payload = %{
        chain_id: 8453,
        wallet: @wallet,
        observed_at: "2026-12-16T18:12:49Z",
        partial: true,
        dealer_offline: true,
        venues: %{
          covered_calls_v2: %{status: "ok", source_time: "2026-12-16T18:12:49Z"},
          greek: %{status: "unavailable", source_time: nil}
        },
        positions: [
          %{
            id: "g:ret:1",
            venue: "greek",
            underlying_symbol: "cbBTC",
            option_type: "put",
            retired: true,
            new_orders_allowed: false,
            balance_raw: "450000000",
            exercise_deadline_s: @now_s + 1_800,
            exercise_stage: :exercise,
            next_action: "settle_or_redeem",
            funding_needed_raw: nil,
            executable: false
          }
        ],
        deadline_warnings: [
          %{
            position_id: "g:ret:1",
            venue: "greek",
            kind: "deadline_approaching",
            deadline_s: @now_s + 1_800,
            seconds_remaining: 1_800,
            message: "Exercise deadline is within 48 hours."
          }
        ],
        v2_manage_url: "/autolaunch/stock/covered-call",
        executable: false
      }

      {:noreply, s_pos} =
        OptionsLive.handle_async(
          {:positions, s_pos.assigns.positions_gen},
          {:ok, {:ok, pos_payload}},
          s_pos
        )

      html_c = render_component(&OptionsLive.render/1, Map.put(s_pos.assigns, :socket, s_pos))
      assert html_c =~ "Exercise deadline is within 48 hours."
      assert html_c =~ "Retired"
      assert_safe_r1_html(html_c)
    end
  end

  defp assert_safe_r1_html(html) do
    refute html =~ ~r/fail[- ]closed/i
    refute html =~ "OnchainSteps"
    refute html =~ "OnchainCalls"
    refute html =~ "Sign and send"
    refute html =~ "Buy an option"
    refute html =~ "New order"
    refute html =~ "best price"
  end

  defp build_socket(opts \\ []) do
    access =
      case Keyword.get(opts, :human_id) do
        nil -> %{principal: :anonymous}
        id -> %{principal: {:human, %{id: id}}}
      end

    %Phoenix.LiveView.Socket{
      endpoint: Endpoint,
      assigns: %{__changed__: %{}, flash: %{}, access_context: access, session_lease: nil}
    }
  end

  defp get_json(path, headers \\ []) do
    seed = System.unique_integer([:positive])
    ip = {198, 51, rem(div(seed, 250), 250) + 1, rem(seed, 250) + 1}

    conn =
      conn(:get, path)
      |> Map.put(:remote_ip, ip)
      |> put_req_header("accept", "application/json")

    conn = Enum.reduce(headers, conn, fn {k, v}, c -> put_req_header(c, k, v) end)
    Endpoint.call(conn, Endpoint.init([]))
  end

  defp post_json(path, payload) do
    seed = System.unique_integer([:positive])
    ip = {198, 51, rem(div(seed, 250), 250) + 1, rem(seed, 250) + 1}

    conn(:post, path, Jason.encode!(payload))
    |> Map.put(:remote_ip, ip)
    |> put_req_header("content-type", "application/json")
    |> put_req_header("accept", "application/json")
    |> Endpoint.call(Endpoint.init([]))
  end

  defp init_mcp_session do
    conn =
      post_mcp(%{
        "jsonrpc" => "2.0",
        "id" => 1,
        "method" => "initialize",
        "params" => %{
          "protocolVersion" => "2025-11-25",
          "capabilities" => %{},
          "clientInfo" => %{"name" => "options-r1-test", "version" => "0.1"}
        }
      })

    assert conn.status == 200
    conn |> get_resp_header("mcp-session-id") |> List.first()
  end

  defp call_mcp(tool_name, arguments, session_id) do
    conn =
      post_mcp(
        %{
          "jsonrpc" => "2.0",
          "id" => System.unique_integer([:positive]),
          "method" => "tools/call",
          "params" => %{"name" => tool_name, "arguments" => arguments}
        },
        session_id
      )

    assert conn.status == 200
    decode_mcp_body(conn) |> Map.fetch!("result")
  end

  defp post_mcp(payload, session_id \\ nil) do
    seed = System.unique_integer([:positive])
    ip = {203, 0, rem(div(seed, 250), 250) + 1, rem(seed, 250) + 1}

    conn =
      conn(:post, "/mcp/autolaunch", Jason.encode!(payload))
      |> Map.put(:remote_ip, ip)
      |> put_req_header("content-type", "application/json")
      |> put_req_header("accept", "application/json, text/event-stream")

    conn =
      if is_binary(session_id),
        do: put_req_header(conn, "mcp-session-id", session_id),
        else: conn

    Endpoint.call(conn, Endpoint.init([]))
  end

  defp decode_mcp_body(conn) do
    case Regex.run(~r/^data:\s*(.+)$/m, conn.resp_body) do
      [_, json] -> Jason.decode!(json)
      nil -> Jason.decode!(conn.resp_body)
    end
  end
end
