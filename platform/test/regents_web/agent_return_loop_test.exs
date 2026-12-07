defmodule RegentsWeb.AgentReturnLoopTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias RegentsWeb.Components.AgentReturnLoop
  alias RegentsWeb.{PublicDocuments, VisitLogController}

  test "each routine offers three independently copyable prompts for the same paired read" do
    for routine <- [:stake, :points, :overview, :redeem] do
      html = render_component(&AgentReturnLoop.return_loop/1, routine: routine)
      doc = Floki.parse_fragment!(html)
      prompts = Floki.find(doc, "[data-transport]")
      assert Floki.attribute(prompts, "data-transport") == ~w(cli mcp webmcp)

      assert Floki.attribute(doc, "input[type=radio]", "name") |> Enum.uniq() == [
               "routine-#{routine}-transport"
             ]

      assert Floki.attribute(doc, "input[checked]", "value") == ["cli"]

      {cli_call, tool} =
        if routine == :redeem,
          do: {"regents call regents_redeem_summary --scope unified --json", "regents_redeem_summary"},
          else: {"regents brief --json", "regents_return_brief"}

      for {transport, call} <- [
            {"cli", cli_call},
            {"mcp", tool},
            {"webmcp", tool}
          ] do
        details = Floki.find(doc, "[data-transport=#{transport}]")

        [target] =
          details
          |> Floki.find("button.rg-copy[data-copy=prompt][data-visit-step=skill_copied]")
          |> Floki.attribute("data-copy-target")

        text = details |> Floki.find("##{target}") |> Floki.text()
        assert text =~ call
        if transport == "cli", do: assert(text =~ "If your installed CLI is older than 2.0.1")
      end
    end
  end

  test "the browser can report a copied skill but cannot report a successful name claim" do
    lines = for step <- ~w(skill_copied name_claimed), do: %{"name" => "step", "where" => step}

    assert VisitLogController.lines(%{"lines" => lines}, "localhost") == [
             {"step", "skill_copied", nil}
           ]
  end

  test "the visit funnel counts successful tool calls on both hosted MCP routes" do
    for path <- ["/mcp", "/mcp/workspace", "/patchbay/chatgpt/mcp"], status <- [200, 401, 403] do
      conn =
        Plug.Test.conn(:post, path, %{"method" => "tools/call"}) |> Plug.Conn.resp(status, "{}")

      log =
        ExUnit.CaptureLog.capture_log([level: :info], fn ->
          RegentsWeb.VisitLog.Events.handle(
            [:phoenix, :endpoint, :stop],
            %{duration: 1},
            %{conn: conn},
            nil
          )
        end)

      assert log =~ "step mcp_tool_called" == (status == 200)
    end
  end

  test "private route matching respects path boundaries" do
    assert Enum.all?(
             ~w(/account /account/points /oauth/authorize /admin/errors /pair /keyfleet/personal/my-fleet /api/agents/v1/pair /keyfleet/activate /autolaunch/create /autolaunch/agent-business /patchbay/pair),
             &PublicDocuments.private_route?/1
           )

    refute Enum.any?(
             ~w(/accounting /docs/pairing /articles /stake /pairing /agents /keyfleet/personal /keyfleet/influencer),
             &PublicDocuments.private_route?/1
           )
  end
end
