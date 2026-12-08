defmodule RegentsWeb.Plugs.ParsersTest do
  use ExUnit.Case, async: true
  import Plug.Test
  import Plug.Conn

  alias RegentsWeb.Endpoint

  test "returns 413 JSON cleanly with security headers and drains a 128 KiB body on /api/agent/v1/claims" do
    body = Jason.encode!(%{"padding" => String.duplicate("A", 131_072)})

    conn =
      conn(:post, "/api/agent/v1/claims", body)
      |> put_req_header("content-type", "application/json")
      |> put_req_header("content-length", Integer.to_string(byte_size(body)))
      |> Endpoint.call(Endpoint.init([]))

    assert conn.halted
    assert conn.status == 413
    assert get_resp_header(conn, "connection") == []
    assert get_resp_header(conn, "x-content-type-options") == ["nosniff"]
    assert get_resp_header(conn, "content-security-policy") != []
    assert get_resp_header(conn, "referrer-policy") != []

    assert {:ok, %{"error" => %{"code" => "request_entity_too_large"}}} =
             Jason.decode(conn.resp_body)

    # All unread bytes were drained cleanly (zero leftover bytes on the adapter).
    assert {:ok, "", _conn} = read_body(conn)
  end

  test "sets connection: close without draining when content-length exceeds 1 MiB DoS cap" do
    body = Jason.encode!(%{"padding" => String.duplicate("A", 16_384)})

    conn =
      conn(:post, "/api/agent/v1/claims", body)
      |> put_req_header("content-type", "application/json")
      |> put_req_header("content-length", Integer.to_string(2 * 1024 * 1024))
      |> Endpoint.call(Endpoint.init([]))

    assert conn.halted
    assert conn.status == 413
    assert get_resp_header(conn, "connection") == ["close"]

    assert {:ok, %{"error" => %{"code" => "request_entity_too_large"}}} =
             Jason.decode(conn.resp_body)
  end

  test "renders 413 HTML cleanly when an HTML request exceeds the endpoint body limit" do
    body = "field=" <> String.duplicate("B", 1_050_000)

    conn =
      conn(:post, "/contact", body)
      |> put_req_header("content-type", "application/x-www-form-urlencoded")
      |> put_req_header("accept", "text/html")
      |> Endpoint.call(Endpoint.init([]))

    assert conn.halted
    assert conn.status == 413
    assert conn.resp_body =~ "Regents Labs"
  end

  test "preserves keepalive HTTP/1.1 socket without TCP RST over real Bandit on 128 KiB 413" do
    port = 40_000 + :rand.uniform(15_000)

    start_supervised!(
      {Bandit, plug: Endpoint, ip: {127, 0, 0, 1}, port: port, startup_log: false}
    )

    body = Jason.encode!(%{"padding" => String.duplicate("A", 131_072)})

    {:ok, sock} =
      :gen_tcp.connect(~c"127.0.0.1", port, [:binary, active: false, packet: :raw], 5_000)

    on_exit(fn -> :gen_tcp.close(sock) end)

    req1_head =
      [
        "POST /api/agent/v1/claims HTTP/1.1\r\n",
        "Host: localhost:#{port}\r\n",
        "Content-Type: application/json\r\n",
        "Content-Length: #{byte_size(body)}\r\n",
        "Connection: keep-alive\r\n\r\n"
      ]

    <<first_chunk::binary-size(16_384), rest_body::binary>> = body

    # Stream in two TCP writes separated by 10ms so Bandit has already hit the
    # 8 KiB limit before the tail arrives — reproducing the Fly Proxy [PU02]
    # write-vs-RST race.
    assert :ok = :gen_tcp.send(sock, [req1_head, first_chunk])
    Process.sleep(10)
    assert :ok = :gen_tcp.send(sock, rest_body)

    {:ok, resp1} = recv_http_response(sock, "")
    assert resp1 =~ "HTTP/1.1 413 Request Entity Too Large"
    assert resp1 =~ "x-content-type-options: nosniff"
    assert resp1 =~ "request_entity_too_large"
    refute String.downcase(resp1) =~ "connection: close"

    # Follow-up request on the exact same TCP socket succeeds cleanly — proving
    # Bandit drained the 128 KiB body with zero TCP RST and intact keepalive.
    req2 =
      "GET /robots.txt HTTP/1.1\r\nHost: localhost:#{port}\r\nConnection: close\r\n\r\n"

    assert :ok = :gen_tcp.send(sock, req2)
    {:ok, resp2} = recv_http_response(sock, "")
    assert resp2 =~ "HTTP/1.1 200 OK"
  end

  defp recv_http_response(sock, acc) do
    case :binary.split(acc, "\r\n\r\n") do
      [head, rest] ->
        content_length =
          case Regex.run(~r/content-length:\s*(\d+)/i, head) do
            [_, n] -> String.to_integer(n)
            _ -> 0
          end

        if byte_size(rest) >= content_length do
          {:ok, acc}
        else
          case :gen_tcp.recv(sock, 0, 5_000) do
            {:ok, chunk} -> recv_http_response(sock, acc <> chunk)
            other -> other
          end
        end

      _ ->
        case :gen_tcp.recv(sock, 0, 5_000) do
          {:ok, chunk} -> recv_http_response(sock, acc <> chunk)
          other -> other
        end
    end
  end
end
