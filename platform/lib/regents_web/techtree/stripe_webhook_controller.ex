defmodule RegentsWeb.Techtree.StripeWebhookController do
  @moduledoc """
  Inbound Stripe webhook receiver for Techtree Skill Uplift and Environment
  Uplift (`POST /api/v1/techtree/stripe/webhook`), modeled 1:1 on
  `SiwaServerWeb.StripeWebhookController`.

  Security & reliability guarantees:
  - Fails closed with HTTP 503 when Techtree Stripe billing is unconfigured
    (`RegentsWeb.Techtree.Plugs.BillingConfigured`).
  - Verifies `Stripe-Signature` HMAC-SHA256 (`±300s`, multi-`v1` secret rotation,
    constant-time compare) over exact raw bytes captured by `AgentBodyReader`
    (`conn.private[:techtree_stripe_raw_body]`, strictly `<= 65_536` bytes).
  - Never logs raw webhook payloads or signature headers.
  - On invalid signature: rate-limits quarantine writes (`10/min/IP`), persists
    plausible actionable deliveries into `techtree_app.webhook_quarantine`
    (capped at 500 pending rows with SHA-256 dedup), and responds HTTP 400.
  - On valid signature: atomically records `evt_...` in
    `techtree_app.stripe_events` and enqueues `StripeNoticeWorker` in one
    Postgres transaction, then answers HTTP 200.
  """

  use RegentsWeb, :controller

  alias Regents.Techtree.Billing.{Notice, WebhookQuarantine}
  alias RegentsWeb.ClientAddress
  alias RegentsWeb.Techtree.{ExactResponse, Outage}

  plug RegentsWeb.Techtree.Plugs.BillingConfigured

  @invalid_limit_per_min 10
  @invalid_window_seconds 60

  @doc "Receives and verifies signed Stripe webhook events."
  def webhook(conn, _params) do
    cfg = conn.assigns.techtree_stripe
    raw_body = conn.private[:techtree_stripe_raw_body]
    sig_headers = get_req_header(conn, "stripe-signature")
    now = System.os_time(:second)

    conn =
      conn
      |> ExactResponse.put_api_headers()
      |> put_resp_header("cache-control", "no-store")

    case Notice.verify(raw_body, sig_headers, cfg.webhook_secret, now) do
      :ok ->
        handle_verified_webhook(conn, raw_body)

      :error ->
        maybe_quarantine_invalid(conn, raw_body, sig_headers, now)

        ExactResponse.send_error(
          conn,
          400,
          :stripe_signature_invalid,
          "Stripe webhook signature verification failed.",
          "Check that TECHTREE_STRIPE_WEBHOOK_SECRET matches the active Stripe webhook endpoint."
        )
    end
  end

  defp handle_verified_webhook(conn, raw_body) do
    case Jason.decode(raw_body) do
      {:ok, %{} = payload} ->
        record_verified_payload(conn, payload)

      _bad_json ->
        ExactResponse.send_error(
          conn,
          400,
          :invalid_webhook_payload,
          "Verified webhook body was not a valid JSON object.",
          "Ensure the Stripe webhook endpoint sends raw JSON."
        )
    end
  end

  defp record_verified_payload(conn, payload) do
    case Outage.read(fn -> Notice.record(payload) end) do
      {:ok, {:ok, outcome}} ->
        json(conn, %{received: true, outcome: Atom.to_string(outcome)})

      {:ok, {:error, _reason}} ->
        ExactResponse.send_error(
          conn,
          503,
          :webhook_record_failed,
          "Webhook event could not be recorded right now.",
          "Stripe will retry delivery automatically."
        )

      :database_down ->
        ExactResponse.send_error(
          conn,
          503,
          :unavailable,
          "Techtree billing database is temporarily unavailable.",
          "Stripe will retry delivery automatically."
        )
    end
  end

  defp maybe_quarantine_invalid(conn, raw_body, sig_headers, now) do
    client_key = ClientAddress.key(conn)

    case Regents.RateLimiter.admit(
           {:techtree_stripe_webhook_invalid, client_key},
           @invalid_limit_per_min,
           @invalid_window_seconds
         ) do
      {:ok, _budget} ->
        source_ip_hash =
          :sha256
          |> :crypto.hash(inspect(client_key))
          |> Base.encode16(case: :lower)

        _ =
          WebhookQuarantine.quarantine("techtree_stripe", raw_body, sig_headers,
            now: now,
            source_ip_hash: source_ip_hash,
            reason: "signature_invalid"
          )

        :ok

      _limited ->
        :ok
    end
  end
end
