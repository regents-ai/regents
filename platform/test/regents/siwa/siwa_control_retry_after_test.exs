defmodule Regents.SiwaControlRetryAfterTest do
  use ExUnit.Case, async: false

  alias Regents.SiwaControl
  alias Regents.SiwaControl.Refusal

  setup do
    orig = Application.fetch_env!(:regent_agents, :siwa)
    on_exit(fn -> Application.put_env(:regent_agents, :siwa, orig) end)
    {:ok, orig: orig}
  end

  defp serve_once(status_line, headers, body) do
    {:ok, listen} =
      :gen_tcp.listen(0, [:binary, active: false, reuseaddr: true, ip: {127, 0, 0, 1}])

    {:ok, {_ip, port}} = :inet.sockname(listen)

    Task.start(fn ->
      case :gen_tcp.accept(listen, 5_000) do
        {:ok, sock} ->
          _ = :gen_tcp.recv(sock, 0, 5_000)

          header_lines =
            headers
            |> Enum.map_join("", fn {k, v} -> "#{k}: #{v}\r\n" end)

          response =
            "HTTP/1.1 #{status_line}\r\n" <>
              "content-type: application/json\r\n" <>
              "content-length: #{byte_size(body)}\r\n" <>
              "connection: close\r\n" <>
              header_lines <>
              "\r\n" <>
              body

          :gen_tcp.send(sock, response)
          :gen_tcp.close(sock)

        _ ->
          :ok
      end

      :gen_tcp.close(listen)
    end)

    "http://127.0.0.1:#{port}"
  end

  test "captures Retry-After seconds from 429 control refusal and clamps to 3600s", %{orig: orig} do
    body = Jason.encode!(%{error: %{code: "rate_limited", message: "too fast"}})

    url1 = serve_once("429 Too Many Requests", [{"Retry-After", "17"}], body)
    Application.put_env(:regent_agents, :siwa, Keyword.put(orig, :url, url1))

    assert {:error, %Refusal{status: 429, code: "rate_limited", retry_after: 17}} =
             SiwaControl.account("tok")

    url2 = serve_once("429 Too Many Requests", [{"retry-after", "999999"}], body)
    Application.put_env(:regent_agents, :siwa, Keyword.put(orig, :url, url2))

    assert {:error, %Refusal{status: 429, code: "rate_limited", retry_after: 3_600}} =
             SiwaControl.account("tok")

    url3 = serve_once("429 Too Many Requests", [{"retry-after", "0"}], body)
    Application.put_env(:regent_agents, :siwa, Keyword.put(orig, :url, url3))

    assert {:error, %Refusal{status: 429, code: "rate_limited", retry_after: nil}} =
             SiwaControl.account("tok")
  end
end
