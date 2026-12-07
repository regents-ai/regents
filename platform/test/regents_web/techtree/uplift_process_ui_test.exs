defmodule RegentsWeb.Techtree.UpliftProcessUiTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias Regents.Techtree.Factory.Order
  alias Regents.Techtree.Train.Comparisons
  alias RegentsWeb.Techtree.Components.UpliftProcess
  alias RegentsWeb.Techtree.HomeLive
  alias RegentsWeb.Techtree.Journey.Demo

  test "HomeLive renders the UpliftProcess workbench with real Skill runs and Factory lanes" do
    {:ok, socket} = HomeLive.mount(%{}, %{"client_tag" => "test"}, %Phoenix.LiveView.Socket{})
    html = render_component(&HomeLive.render/1, socket.assigns)

    assert html =~ ~s(id="home-uplift-process")
    assert html =~ ~s(phx-hook="UpliftProcess")
    assert html =~ ~s(phx-hook="UpliftProcessField")
    assert html =~ "Uplift map"
    assert html =~ "Findings"
    assert html =~ "Deliverables"
    assert html =~ "Replay process"
    assert html =~ "Spotlight chain"
    assert html =~ "Chained"

    {:noreply, lane_socket} =
      HomeLive.handle_event("select_uplift_target", %{"target" => "lane:models"}, socket)

    assert lane_socket.assigns.uplift_model.key == "lane:models"
    lane_html = render_component(&HomeLive.render/1, lane_socket.assigns)
    assert lane_html =~ "workflow.open-weight-lora"
    assert lane_html =~ "/multi-turn-prime-rl"
  end

  test "UpliftProcess builds valid models from real comparisons, all four lanes, orders, and projects" do
    for comp <- Comparisons.list() do
      model = UpliftProcess.from_comparison(comp)
      assert model.counts.total == length(comp.cases)
      assert length(model.branches) in 1..3
      assert Enum.any?(model.findings, &(&1.chain_role == :chained))
    end

    for lane <- [:skills, :evals, :environments, :models] do
      model = UpliftProcess.from_lane(lane)
      assert model.counts.total >= 10
      assert length(model.branches) == 3
      assert Enum.any?(model.findings, &(&1.chain_role == :chained))
    end

    order = %Order{
      id: "11111111-2222-3333-4444-555555555555",
      lane: :skills,
      title: "Customer Triage Skill Uplift",
      state: :running,
      success: "Raise held-out pass rate by >= 15 pp",
      material_sha256: String.duplicate("a", 64)
    }

    order_model = UpliftProcess.from_order(order)
    assert order_model.root_label == "Customer Triage Skill Uplift"
    assert order_model.counts.total == 12
    assert length(order_model.branches) == 3

    project = %{
      id: "22222222-3333-4444-5555-666666666666",
      line: :skills,
      title: "Delivered Postgres Skill",
      verdict: :improved,
      package_sha256: String.duplicate("b", 64),
      manifest: %{
        "success" => "Beat baseline on held-out SQL cases",
        "summary" => %{"pass_bar_met" => true},
        "cases" => [
          %{"id" => "case-alpha", "original_solved" => 1, "selected_solved" => 3, "repeats" => 3},
          %{"id" => "case-beta", "original_solved" => 2, "selected_solved" => 2, "repeats" => 3},
          %{"id" => "case-gamma", "original_solved" => 3, "selected_solved" => 1, "repeats" => 3}
        ]
      }
    }

    project_model = UpliftProcess.from_project(project)
    assert project_model.counts.total == 3
    assert project_model.counts.flagged == 1
  end

  test "Techtree public demonstrations separate diagnostic pass rate from Cost per Successful Task accounting" do
    {:ok, socket} = HomeLive.mount(%{}, %{"client_tag" => "test"}, %Phoenix.LiveView.Socket{})
    app_html = render_component(&HomeLive.render/1, socket.assigns)

    assert app_html =~ ~s(id="demonstration-cost-ledger")
    assert app_html =~ "Held-out Skill diagnostics"
    assert app_html =~ "Cost per Successful Task"
    assert app_html =~ "$0.05"
    assert app_html =~ "$0.06"
    assert app_html =~ "undefined"
    assert app_html =~ "2026-12-07"

    comps = Comparisons.list()

    marketing_html =
      render_component(Demo,
        id: "demonstrations",
        reading: %{comparisons: comps, told: hd(comps)}
      )

    assert marketing_html =~ ~s(id="demonstrations-cost-ledger")
    assert marketing_html =~ "Held-out Skill diagnostics"
    assert marketing_html =~ "Cost per Successful Task"
    assert marketing_html =~ "never $0"
    assert marketing_html =~ "2026-12-07"
  end
end
