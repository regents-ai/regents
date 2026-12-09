defmodule RegentsWeb.Account.BrokerTest do
  use ExUnit.Case, async: false

  alias RegentAgents.Broker

  setup do
    previous = Application.get_env(:regent_agents, :siwa)

    on_exit(fn ->
      if is_nil(previous) do
        Application.delete_env(:regent_agents, :siwa)
      else
        Application.put_env(:regent_agents, :siwa, previous)
      end
    end)

    :ok
  end

  test "returns :siwa_not_configured instead of crashing when SIWA url is nil or blank" do
    for url <- [nil, "", "   "] do
      Application.put_env(:regent_agents, :siwa, url: url, audience: "regents")

      assert {:error, :siwa_not_configured} =
               Broker.verify_http_request(%{"method" => "GET"}, audience: "regents")
    end
  end

  test "returns :siwa_not_configured when audience is nil or blank" do
    Application.put_env(:regent_agents, :siwa, url: "https://siwa.regents.sh", audience: nil)

    for audience <- [nil, "", "   "] do
      assert {:error, :siwa_not_configured} =
               Broker.verify_http_request(%{"method" => "GET"}, audience: audience)
    end
  end

  test "returns malformed_utf8 before calling the SIWA broker on invalid UTF-8" do
    Application.put_env(:regent_agents, :siwa, url: nil, audience: nil)

    assert {:error, %{reason: :malformed_utf8, source: :siwa_plug}} =
             Broker.verify_http_request(%{"headers" => %{"x-siwa-receipt" => <<0xC0, 0xA7>>}},
               audience: nil
             )
  end

  test "PairedAgent fails closed with 503 siwa_request_failed when SIWA is unconfigured" do
    Application.put_env(:regent_agents, :siwa, url: nil, audience: nil)

    conn =
      Plug.Test.conn(:get, "/api/v1/keyfleet/agent/personal-fleets")
      |> RegentsWeb.Account.PairedAgent.call([])

    assert conn.halted
    assert conn.status == 503
    assert %{"error" => %{"code" => "siwa_request_failed"}} = Jason.decode!(conn.resp_body)
  end
end
