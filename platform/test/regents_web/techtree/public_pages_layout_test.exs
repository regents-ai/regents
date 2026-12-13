defmodule RegentsWeb.Techtree.PublicPagesLayoutTest do
  use ExUnit.Case, async: false

  import Phoenix.ConnTest, only: [html_response: 2]
  import Plug.Conn, only: [put_req_header: 3]
  import Plug.Test, only: [conn: 2]

  alias RegentsWeb.Endpoint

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

  test "controller-rendered Techtree pages render with Techtree.Layouts.app without __changed__" do
    for {path, idx} <- Enum.with_index(["/techtree/agents/pi", "/techtree/about"], 1) do
      conn =
        %{conn(:get, path) | remote_ip: {10, 244, 1, idx}}
        |> put_req_header("accept", "text/html")
        |> Endpoint.call(Endpoint.init([]))

      assert html_response(conn, 200) =~ "Skip to main content"
    end
  end
end
