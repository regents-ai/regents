defmodule RegentsWeb.KeyfleetAgentAccessTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]
  import Plug.Conn
  import Plug.Test

  alias Phoenix.LiveView.{Lifecycle, Socket}
  alias RegentsWeb.Components.AgentReturnKit
  alias RegentsWeb.{Endpoint, Router}
  alias RegentsWeb.Keyfleet.Layouts
  alias RegentsWeb.Patchbay.Plugs.PairedAgent

  setup_all do
    {:ok, _apps} = Application.ensure_all_started(:phoenix)

    unless Process.whereis(Regents.PubSub),
      do: start_supervised!({Phoenix.PubSub, name: Regents.PubSub})

    unless Process.whereis(Regents.RateLimiter), do: start_supervised!(Regents.RateLimiter)
    unless Process.whereis(Endpoint), do: start_supervised!({Endpoint, server: false})
    :ok
  end

  test "Keyfleet navigation updates the selected path on every patch and drops the query" do
    socket = %Socket{router: Router, private: %{lifecycle: %Lifecycle{}}}
    {:cont, mounted} = Layouts.on_mount(:page, %{}, %{}, socket)

    {:cont, first} = Lifecycle.handle_params(%{}, "https://regents.sh/keyfleet/app", mounted)
    assert first.assigns.current_path == "/keyfleet/app"

    {:cont, second} =
      Lifecycle.handle_params(%{}, "https://regents.sh/keyfleet/trading?horizon=3h", first)

    assert second.assigns.current_path == "/keyfleet/trading"
  end

  test "the shared guide shows the selected product endpoint, CLI read and recurring task" do
    for {product, command, expected_cli} <- [
          {"keyfleet", "personal-fleets list",
           "regents call keyfleet_personal_fleets_list --scope keyfleet --json"},
          {"techtree", "results list", "regents call techtree_publications --scope techtree --json"},
          {"patchbay", "inbox read", "regents call patchbay_get_updates --scope patchbay --json"},
          {"autolaunch", "auctions list",
           "regents call autolaunch_auctions --scope autolaunch --json"}
        ] do
      html =
        render_component(&AgentReturnKit.access/1,
          product: product,
          command: command,
          inner_block: [%{inner_block: fn _, _ -> "Check hourly." end}]
        )

      assert html =~ "/mcp/#{product}"
      assert html =~ expected_cli
      assert html =~ "document.modelContext"
      assert html =~ "Check hourly."
    end
  end

  test "the hosted Keyfleet connector admits anonymous public reads and challenges private tools" do
    for name <-
          ~w(keyfleet_skills_list keyfleet_fleet_season keyfleet_fleet_seasons_leaderboard keyfleet_fleet_trading_takes) do
      result = unsigned_tool_call(name)
      refute result.halted
      assert %{role: :public} = Ash.PlugHelpers.get_actor(result)
    end

    for name <- ~w(keyfleet_personal_fleets_list keyfleet_trading_takes_open unknown_future_tool) do
      result = unsigned_tool_call(name)
      assert result.halted
      assert result.status == 401
      refute Ash.PlugHelpers.get_actor(result)
    end
  end

  test "other unified tools still require credentials" do
    for name <- ~w(keyfleet_personal_fleets_list keyfleet_fleet_trading_takes unknown_future_tool) do
      response = unsigned_tool_call(name, :unified)
      assert response.halted
      assert response.status == 401
    end
  end

  defp unsigned_tool_call(name, connector \\ :keyfleet) do
    rpc = %{
      "jsonrpc" => "2.0",
      "id" => 1,
      "method" => "tools/call",
      "params" => %{"name" => name}
    }

    path = if connector == :unified, do: "/mcp", else: "/mcp/keyfleet"
    request = conn(:post, path) |> put_req_header("content-type", "application/json")
    RegentsWeb.Plugs.McpAgent.call(%{request | body_params: rpc}, connector)
  end

  test "Patchbay counts unsigned requests before shared verification and keeps its refusal" do
    result =
      conn(:get, "/api/agent/v1/patchbay/forum/subscriptions?limit=1")
      |> put_req_header("accept", "application/json")
      |> Endpoint.call(Endpoint.init([]))

    {status, code, _message} = Siwa.Contract.refusal(:missing_signed_headers)
    assert result.status == status
    assert %{"error" => %{"code" => ^code}} = Jason.decode!(result.resp_body)
    assert ["no-store"] = get_resp_header(result, "cache-control")
    assert [_] = get_resp_header(result, "ratelimit")
    assert result.assigns.site_edition == :main
    refute Map.has_key?(result.assigns, :agent_actor)
  end

  test "Patchbay refuses an invalid assist payload before sending it to the verifier" do
    result =
      conn(:post, "/api/agent/v1/patchbay/assists", ~s({"unexpected":true}))
      |> put_req_header("content-type", "application/json")
      |> Endpoint.call(Endpoint.init([]))

    assert result.halted
    assert %{"error" => %{"code" => "unsupported_action"}} = Jason.decode!(result.resp_body)
  end

  test "Patchbay member projection refuses a request without a shared paired actor" do
    result = conn(:get, "/") |> assign(:current_profile, %{id: "browser"}) |> PairedAgent.call([])
    assert result.halted
    assert result.status == 403
    assert %{"error" => %{"code" => "agent_not_paired"}} = Jason.decode!(result.resp_body)
  end

  test "the returning-agent guide is Markdown with usable fleet and runtime instructions" do
    result = conn(:get, "/keyfleet/automations.md") |> Endpoint.call(Endpoint.init([]))
    assert result.status == 200
    assert [type] = get_resp_header(result, "content-type")
    assert type =~ "text/markdown"

    assert result.resp_body == Regents.Keyfleet.SkillPacks.handbook()

    for example <- [
          "regents call keyfleet_workspace_pulse --scope workspace -a fleet_id=fleet_tech_classic --json",
          "regents call keyfleet_fleets_sync --scope keyfleet --json",
          "keyfleet_fleets_sync",
          "fleets_sync",
          "fleet_tech_classic",
          "trading_alpha",
          "regents call keyfleet_personal_fleets_list --scope keyfleet --json",
          "regents call keyfleet_fleet_seasons_leaderboard --scope keyfleet -a fleet_id=trading_alpha --json",
          "Claude Code",
          "Codex",
          "openclaw cron add",
          "*/30 * * * *"
        ] do
      assert result.resp_body =~ example
    end

    refute result.resp_body =~ "regents keyfleet "

    refute result.resp_body =~ "{{origin}}"
  end

  test "AgentReturnKit keeps horizontal panel padding inside full-bleed bordered containers" do
    fleet_css = File.read!("assets/css/keyfleet/pages/fleet.css")
    kit_css = File.read!("assets/css/components/agent_return_kit.css")
    techtree_docs = File.read!("lib/regents_web/techtree/docs_live.ex")

    assert fleet_css =~ ~r/\.fleet-view\s*>\s*\.agent-return\s*\{[^}]*var\(--rg-panel-padding\)/s
    assert fleet_css =~ ".fleet-view:has(> .agent-return)"
    assert kit_css =~ "> .agent-return:first-child"
    assert techtree_docs =~ ~r/<section class="mk-section">\s*<RegentsWeb\.Components\.AgentReturnKit\.access/s
  end
end
