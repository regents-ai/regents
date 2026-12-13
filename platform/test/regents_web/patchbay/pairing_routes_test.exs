defmodule RegentsWeb.Patchbay.PairingRoutesTest do
  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test
  alias RegentsWeb.{Endpoint, Router}

  setup do
    unless Process.whereis(Regents.RateLimiter), do: start_supervised!(Regents.RateLimiter)

    # A fresh client per test, with one shared budget across its requests.
    <<a::16, b::16>> = <<System.unique_integer([:positive, :monotonic])::32>>
    Process.put(:pairing_client, {0x2001, 0xDB8, a, b, 0, 0, 0, 1})

    for {key, value} <- [app_surfaces: true, read_only: false, signed_per_minute: 20] do
      old = Application.fetch_env(:regents, key)
      Application.put_env(:regents, key, value)

      on_exit(fn ->
        case old do
          {:ok, previous} -> Application.put_env(:regents, key, previous)
          :error -> Application.delete_env(:regents, key)
        end
      end)
    end

    :ok
  end

  test "forum, known fix and payment reads share signed admission and preserve main edition" do
    for {method, path} <- [
          {:post, "/patchbay/known-fixes/retry"},
          {:get, "/api/agent/v1/patchbay/forum/subscriptions"},
          {:get, "/api/agent/v1/patchbay/payment_intents/example"}
        ] do
      conn = request(method, path)
      assert conn.status == 401
      assert conn.assigns.site_edition == :main
      assert Enum.any?(get_resp_header(conn, "ratelimit-policy"), &String.contains?(&1, "signed"))
      assert Jason.decode!(conn.resp_body)["error"]["hint"] =~ "regents-cli"
      assert conn.private[:paired_agent_proof][:query] == :signed
    end
  end

  test "unsigned attempts share one budget across Patchbay scopes" do
    Application.put_env(:regents, :signed_per_minute, 1)
    assert request(:post, "/patchbay/known-fixes/retry").status == 401
    limited = request(:get, "/api/agent/v1/patchbay/forum/subscriptions")
    assert limited.status == 429
    assert get_resp_header(limited, "retry-after") != []
  end

  test "read-only refusal precedes both the signed budget and the verifier" do
    Application.put_env(:regents, :read_only, true)
    conn = request(:get, "/api/agent/v1/patchbay/payment_intents/example")
    assert conn.status == 403
    assert Jason.decode!(conn.resp_body)["error"]["code"] == "read_only"
    assert get_resp_header(conn, "ratelimit-policy") == []
    refute Map.has_key?(conn.private, :paired_agent_proof)
  end

  test "payment authorization rejects an unsupported request before consulting the verifier" do
    conn = request(:post, "/api/agent/v1/patchbay/payment_intents")
    assert conn.status == 401
    assert Jason.decode!(conn.resp_body)["error"]["code"] == "unsupported_action"
    refute Enum.any?(get_resp_header(conn, "ratelimit-policy"), &String.contains?(&1, "payments"))
  end

  test "other products keep default pairing and payment execution keeps its wallet-author check" do
    path = "/api/agent/v1/patchbay/payment_intents/example/execute"
    execute = Phoenix.Router.route_info(Router, "POST", path, "regents.sh")
    assert :patchbay_wallet_author in execute.pipe_through
    assert :patchbay_agent_payment_admission in execute.pipe_through
    refute :paired_agent in execute.pipe_through
    conn = request(:get, "/api/agent/v1/autolaunch/positions?q=test")
    assert conn.status == 401
    refute Map.has_key?(conn.private, :paired_agent_proof)
    refute Map.has_key?(conn.assigns, :site_edition)
  end

  defp request(method, path) do
    %{conn(method, path) | remote_ip: Process.get(:pairing_client)}
    |> put_req_header("accept", "application/json")
    |> put_private(:phoenix_endpoint, Endpoint)
    |> Router.call(Router.init([]))
  end
end
