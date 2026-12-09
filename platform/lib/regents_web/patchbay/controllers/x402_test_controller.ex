defmodule RegentsWeb.Patchbay.X402TestController do
  @moduledoc """
  The Wallet Bench's paid-call test page. `RegentsWeb.Patchbay.Plugs.X402Test` stands
  in front of it, so this answer is reached only by a request that paid, and
  is sent only once that payment has settled.
  """

  use RegentsWeb, :controller

  def preflight(conn, _params) do
    conn
    |> put_resp_header("access-control-allow-origin", "*")
    |> put_resp_header("access-control-allow-methods", "GET, HEAD, OPTIONS")
    |> put_resp_header(
      "access-control-allow-headers",
      "Payment-Signature, X-Payment, Authorization, Content-Type"
    )
    |> put_resp_header(
      "access-control-expose-headers",
      "PAYMENT-REQUIRED, PAYMENT-RESPONSE, X-PAYMENT-RESPONSE"
    )
    |> put_resp_header("access-control-max-age", "600")
    |> put_resp_header("vary", "Origin, Access-Control-Request-Headers")
    |> send_resp(:no_content, "")
  end

  def show(conn, _params) do
    emit_settled_telemetry(conn)

    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_header("access-control-allow-origin", "*")
    |> put_resp_header(
      "access-control-expose-headers",
      "PAYMENT-REQUIRED, PAYMENT-RESPONSE, X-PAYMENT-RESPONSE"
    )
    |> json(%{message: "test passed"})
  end

  defp emit_settled_telemetry(conn) do
    receipt = decode_payment_response(conn)

    :telemetry.execute(
      [:regents, :patchbay, :x402_test_settled],
      %{amount_atomic: 10_000},
      %{
        network: receipt["network"] || "eip155:8453",
        payer_address: receipt["payer"],
        transaction_hash: receipt["transaction"],
        settled_at: DateTime.utc_now()
      }
    )
  rescue
    _ -> :ok
  end

  defp decode_payment_response(conn) do
    raw =
      List.first(get_resp_header(conn, "payment-response")) ||
        List.first(get_resp_header(conn, "x-payment-response"))

    with header when is_binary(header) <- raw,
         {:ok, decoded} <- decode_base64_any(header),
         {:ok, map} when is_map(map) <- Jason.decode(decoded) do
      map
    else
      _ -> %{}
    end
  end

  defp decode_base64_any(raw) do
    case Base.decode64(raw, ignore: :whitespace) do
      {:ok, bytes} -> {:ok, bytes}
      :error -> Base.url_decode64(raw, padding: false)
    end
  end
end
