defmodule RegentsWeb.Techtree.PublicPagesLayoutTest do
  use ExUnit.Case, async: true

  import Phoenix.ConnTest, only: [html_response: 2]
  import Plug.Conn, only: [put_req_header: 3]
  import Plug.Test, only: [conn: 2]

  alias RegentsWeb.Endpoint

  test "controller-rendered Techtree pages render with Techtree.Layouts.app without __changed__" do
    for path <- ["/techtree/agents/pi", "/techtree/about"] do
      conn =
        :get
        |> conn(path)
        |> put_req_header("accept", "text/html")
        |> Endpoint.call(Endpoint.init([]))

      assert html_response(conn, 200) =~ "Skip to main content"
    end
  end
end
