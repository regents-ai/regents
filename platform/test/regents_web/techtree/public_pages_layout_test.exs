defmodule RegentsWeb.Techtree.PublicPagesLayoutTest do
  use RegentsWeb.ConnCase, async: true

  test "controller-rendered Techtree pages render with Techtree.Layouts.app without __changed__", %{
    conn: conn
  } do
    for path <- ["/techtree/agents/pi", "/techtree/about"] do
      conn = get(conn, path)
      assert html_response(conn, 200) =~ "Skip to main content"
    end
  end
end
