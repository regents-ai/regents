defmodule RegentsWeb.Techtree.PublicPagesLayoutTest do
  use ExUnit.Case, async: false

  import Plug.Test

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
      conn = Endpoint.call(%{conn(:get, path) | remote_ip: {10, 244, 1, idx}}, Endpoint.init([]))
      assert conn.status == 200
      assert conn.resp_body =~ "Skip to main content"
    end
  end
end
