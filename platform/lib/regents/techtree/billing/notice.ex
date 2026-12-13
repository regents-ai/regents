defmodule Regents.Techtree.Billing.Notice do
  @moduledoc """
  Verifies and records inbound Stripe webhook notices for Techtree
  (`POST /api/v1/techtree/stripe/webhook`), modeled 1:1 on `SiwaServer.Billing.Notice`.

  - Verifies `Stripe-Signature: t=<unix>,v1=<hex>` using HMAC-SHA256 over
    `"<t>.<raw_body>"` with constant-time comparison (`Plug.Crypto.secure_compare/2`),
    supporting multiple `v1=` signatures during webhook secret rotation and a
    strict `±300s` replay window.
  - Records each actionable `evt_...` once in `techtree_app.stripe_events` and
    enqueues `Regents.Techtree.Billing.StripeNoticeWorker` in the same Postgres
    transaction so duplicate deliveries are idempotent no-ops.
  - Never trusts mutable payload fields: the worker always fetches the latest
    object directly from Stripe (`StripeSync`).
  """

  alias Regents.Repo
  alias Regents.Techtree.Billing.StripeNoticeWorker

  @tolerance_seconds 300
  @max_signature_header_bytes 1_024
  @hex_signature_regex ~r/\A[0-9a-fA-F]{64}\z/

  @kinds %{
    "checkout.session.completed" => "checkout_session",
    "checkout.session.async_payment_succeeded" => "checkout_session",
    "checkout.session.async_payment_failed" => "checkout_session",
    "checkout.session.expired" => "checkout_session",
    "charge.refunded" => "charge_refund",
    "charge.refund.updated" => "refund",
    "charge.dispute.created" => "dispute_created",
    "charge.dispute.closed" => "dispute_closed"
  }

  @doc "Event types handled by Techtree Stripe webhooks."
  @spec actionable_event_types() :: [String.t()]
  def actionable_event_types, do: Map.keys(@kinds) |> Enum.sort()

  @doc "Verifies `Stripe-Signature` over exact `raw_body` bytes at `now` (unix seconds)."
  @spec verify(binary() | nil, [String.t()], String.t(), integer()) :: :ok | :error
  def verify(body, [header], secret, now)
      when is_binary(body) and is_binary(header) and is_binary(secret) and is_integer(now) do
    with {:ok, timestamp, signatures} <- parse(header),
         true <- abs(now - timestamp) <= @tolerance_seconds,
         expected = signature(body, timestamp, secret),
         true <-
           Enum.any?(signatures, fn sig ->
             byte_size(sig) == byte_size(expected) and
               Plug.Crypto.secure_compare(String.downcase(sig), expected)
           end) do
      :ok
    else
      _refused -> :error
    end
  end

  def verify(_body, _headers, _secret, _now), do: :error

  @doc """
  Checks whether `header` carries a syntactically valid Stripe timestamp and
  64-hex `v1` signature within the `±300s` window (when `now` is provided).
  Used by `WebhookQuarantine` to reject unauthenticated garbage before DB writes.
  """
  @spec well_formed_signature?(term(), integer() | nil) :: boolean()
  def well_formed_signature?(header, now \\ nil)

  def well_formed_signature?(header, now)
      when is_binary(header) and byte_size(header) in 1..@max_signature_header_bytes do
    case parse(header) do
      {:ok, timestamp, signatures} when timestamp > 0 ->
        within_window?(timestamp, now) and
          Enum.any?(signatures, &Regex.match?(@hex_signature_regex, &1))

      _malformed ->
        false
    end
  end

  def well_formed_signature?(_other, _now), do: false

  @doc "Whether `raw_body` decodes to an actionable Stripe event payload for Techtree."
  @spec actionable_payload?(binary()) :: boolean()
  def actionable_payload?(raw_body) when is_binary(raw_body) do
    case Jason.decode(raw_body) do
      {:ok, %{"id" => id, "type" => type, "data" => %{"object" => object}}}
      when is_binary(id) and byte_size(id) in 1..255 ->
        not is_nil(job(@kinds[type], object))

      _other ->
        false
    end
  end

  def actionable_payload?(_other), do: false

  @doc "Computes Stripe's lowercase hex HMAC-SHA256 `v1` signature for `body` at `timestamp`."
  @spec signature(binary(), integer(), String.t()) :: String.t()
  def signature(body, timestamp, secret)
      when is_binary(body) and is_integer(timestamp) and is_binary(secret) do
    :hmac
    |> :crypto.mac(:sha256, secret, "#{timestamp}.#{body}")
    |> Base.encode16(case: :lower)
  end

  @doc """
  Records a verified Stripe event once in `techtree_app.stripe_events` and
  atomically enqueues `StripeNoticeWorker`.

  Returns `{:ok, :recorded}`, `{:ok, :repeat}`, or `{:ok, :ignored}`.
  """
  @spec record(map()) :: {:ok, :recorded | :repeat | :ignored} | {:error, term()}
  def record(%{"id" => id, "type" => type, "data" => %{"object" => object}})
      when is_binary(id) and byte_size(id) in 1..255 do
    case job(@kinds[type], object) do
      nil ->
        {:ok, :ignored}

      args ->
        Repo.transaction(fn -> record_once(id, type, args) end)
    end
  end

  def record(_other), do: {:ok, :ignored}

  # Direct Repo.insert_all targets the non-Ash `techtree_app.stripe_events`
  # deduplication table so `ON CONFLICT DO NOTHING` and `Oban.insert/1` commit
  # atomically in one transaction.
  defp record_once(id, type, args) do
    now = DateTime.utc_now()

    case Repo.insert_all(
           "stripe_events",
           [%{id: id, type: type, inserted_at: now}],
           prefix: "techtree_app",
           on_conflict: :nothing
         ) do
      {1, _rows} ->
        job_args = Map.merge(args, %{event_id: id, event_type: type})
        {:ok, _job} = Oban.insert(StripeNoticeWorker.new(job_args))
        :recorded

      {0, _rows} ->
        :repeat
    end
  end

  defp job("checkout_session", %{"object" => "checkout.session", "id" => id})
       when is_binary(id) and id != "",
       do: %{kind: "checkout_session", object_id: id}

  defp job("charge_refund", %{"object" => "charge", "id" => id})
       when is_binary(id) and id != "",
       do: %{kind: "charge_refund", object_id: id}

  defp job("refund", %{"object" => "refund", "id" => id})
       when is_binary(id) and id != "",
       do: %{kind: "refund", object_id: id}

  defp job(kind, %{"object" => "dispute", "id" => id})
       when kind in ["dispute_created", "dispute_closed"] and is_binary(id) and id != "",
       do: %{kind: kind, object_id: id}

  defp job(_kind, _object), do: nil

  defp within_window?(_timestamp, nil), do: true

  defp within_window?(timestamp, now) when is_integer(now),
    do: abs(now - timestamp) <= @tolerance_seconds

  defp parse(header) do
    pairs =
      header
      |> String.split(",")
      |> Enum.map(&String.split(String.trim(&1), "=", parts: 2))

    with [timestamp] <- for(["t", value] <- pairs, do: value),
         {timestamp, ""} <- Integer.parse(timestamp),
         [_ | _] = signatures <- for(["v1", value] <- pairs, do: value) do
      {:ok, timestamp, signatures}
    else
      _malformed -> :error
    end
  end
end
