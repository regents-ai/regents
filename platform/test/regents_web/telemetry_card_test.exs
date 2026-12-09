defmodule RegentsWeb.TelemetryCardTest do
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest
  import Plug.Conn
  import Plug.Test

  alias Regents.Test.GoldenPathDB
  alias RegentsWeb.Components.TelemetryCard
  alias RegentsWeb.Endpoint

  setup_all do
    GoldenPathDB.ensure_started!()
    :ok
  end

  defp get_html(path, octet) do
    resp =
      %{conn(:get, path) | remote_ip: {10, 241, 44, octet}}
      |> put_req_header("accept", "text/html")
      |> Endpoint.call(Endpoint.init([]))

    assert resp.status == 200, "expected 200 for #{path}, got #{resp.status}"
    resp.resp_body
  end

  test "renders all four geometric telemetry glyph families" do
    for kind <- [:bars, :matrix, :orbit, :triad] do
      html = render_component(&TelemetryCard.glyph/1, kind: kind)
      assert html =~ "rg-tglyph--#{kind}"
      assert html =~ "aria-hidden=\"true\""
    end
  end

  test "renders bar tracks with clamped percentages and GPU sweep markers" do
    html =
      render_component(&TelemetryCard.bar_track/1,
        label: "Pass rate",
        rows: [
          %{label: "Original", value: "35%", pct: 35, highlight?: false},
          %{label: "Revised", value: "100%", pct: 140, highlight?: true}
        ]
      )

    assert html =~ "rg-tbars"
    assert html =~ "data-telemetry-bar"
    assert html =~ "--tc-fill: 35.0%"
    assert html =~ "--tc-fill: 100.0%"
    assert html =~ "rg-tbar--highlight"
  end

  test "renders stepped sparklines with drawable pathLength and leading marker" do
    html =
      render_component(&TelemetryCard.sparkline/1,
        points: [10, 22, 48, 70.5],
        label: "Frontier progress"
      )

    assert html =~ "rg-tspark"
    assert html =~ "data-telemetry-line"
    assert html =~ "pathLength=\"1\""
    assert html =~ "data-telemetry-dot"
    assert html =~ "aria-label=\"Frontier progress\""
  end

  test "product marketing pages render TelemetryDeck hooks and tonal card variance" do
    for {path, expected_id, octet} <- [
          {"/techtree", "techtree-services-deck", 10},
          {"/keyfleet", "keyfleet-highlights-deck", 11},
          {"/autolaunch", "autolaunch-highlights-deck", 12}
        ] do
      body = get_html(path, octet)

      assert body =~ expected_id
      assert body =~ "phx-hook=\"TelemetryDeck\""
      assert body =~ "data-card-tone=\"1\""
      assert body =~ "data-card-tone=\"2\""
      assert body =~ "rg-tglyph"
    end
  end

  test "Techtree, Keyfleet, and Autolaunch app homes render tonal telemetry cards" do
    for {path, expected_id, octet} <- [
          {"/techtree/app", "services-list", 20},
          {"/techtree/results", "exp-kpi-strip", 21},
          {"/keyfleet/app", "home-fleets-list", 22},
          {"/autolaunch/app", "autolaunch-command-deck", 23}
        ] do
      body = get_html(path, octet)

      assert body =~ expected_id
      assert body =~ "phx-hook=\"TelemetryDeck\""
      assert body =~ "data-card-tone="
      assert body =~ "rg-tglyph"
    end
  end
end
