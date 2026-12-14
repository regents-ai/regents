defmodule Regents.Techtree.Billing.Stripe do
  @moduledoc """
  Direct `Req`-based Stripe HTTP client for Techtree Skill & Environment Uplift
  orders, modeled 1:1 on `SiwaServer.Billing.Stripe` (`c8931e8`):

  - Pinned `Stripe-Version: 2026-10-28.endive`
  - Recursive bracket form encoding (`form_pairs/1`)
  - `retry: false`, `5s` connect / `15s` receive timeout (Oban handles retries)
  - Strict key & secret scrubbing (`scrub/2`) on every error string
  - Explicit idempotency keys on every mutating call
  - Zero third-party Stripe SDK dependency; testable offline via `Req.Test`
    (`config :regents, Regents.Techtree.Billing.Stripe, req_options: [plug: ...]`).
  """

  alias Regents.Techtree.Billing.StripeConfig

  @api "https://api.stripe.com"
  @version "2026-10-28.endive"
  @receive_timeout_ms 15_000
  @connect_timeout_ms 5_000
  @key_shape ~r/\b(?:(sk|rk|rkcs|pk|whsec)_(test_|live_)?[A-Za-z0-9*._]+|spt_[A-Za-z0-9_]+)/
  @spt_shape ~r/\Aspt_[A-Za-z0-9_]{8,}\z/

  @type error :: {:error, {pos_integer() | :unreachable | :unconfigured, String.t()}}
  @type answer :: {:ok, map()} | error()

  @doc "The pinned Stripe API version sent on every request."
  @spec version() :: String.t()
  def version, do: @version

  @doc "Whether `token` matches Stripe's Shared Payment Token (`spt_...`) format."
  @spec valid_spt?(term()) :: boolean()
  def valid_spt?(token) when is_binary(token) and byte_size(token) in 12..256 do
    Regex.match?(@spt_shape, String.trim(token))
  end

  def valid_spt?(_), do: false

  @doc """
  Creates and immediately confirms a one-time Stripe `PaymentIntent` funded by
  a client-supplied Shared Payment Token (`spt_...`) for MPP `method="stripe"`
  machine payments. Never emits internal COGS or compute keys into metadata.
  """
  @spec create_spt_payment_intent(map()) :: answer()
  def create_spt_payment_intent(
        %{
          order_id: order_id,
          offer: offer,
          lane: lane,
          amount_cents: amount_cents,
          material_sha256: material_sha256,
          description: description,
          spt: spt
        } = attrs
      )
      when is_binary(order_id) and is_integer(amount_cents) and amount_cents > 0 do
    if valid_spt?(spt) do
      trimmed_spt = String.trim(spt)

      payment_method_types =
        case Map.get(attrs, :payment_method_types) do
          [_ | _] = types -> types
          _ -> ["card"]
        end

      metadata =
        %{
          order_id: order_id,
          offer: offer,
          lane: to_string(lane),
          material_sha256: material_sha256,
          amount_cents: Integer.to_string(amount_cents),
          machine_payment: "true"
        }
        |> maybe_put_metadata(:mpp_challenge_id, Map.get(attrs, :challenge_id))
        |> maybe_put_metadata(:external_id, Map.get(attrs, :external_id))

      params = %{
        amount: amount_cents,
        currency: "usd",
        confirm: true,
        payment_method_types: payment_method_types,
        payment_method_data: %{shared_payment_granted_token: trimmed_spt},
        description: String.slice(to_string(description), 0, 240),
        metadata: metadata
      }

      idempotency_key =
        Map.get(attrs, :idempotency_key) || "techtree-spt-#{order_id}-#{material_sha256}"

      api_version = Map.get(attrs, :api_version) || StripeConfig.default_spt_api_version()

      call(:post, "/v1/payment_intents", params,
        idempotency_key: idempotency_key,
        api_version: api_version
      )
    else
      {:error, {400, "Invalid Stripe Shared Payment Token format."}}
    end
  end

  @doc """
  Creates a one-time `mode: "payment"` Stripe Checkout Session bound to a single
  frozen Techtree order (`order_id`, `offer`, `lane`, `material_sha256`, exact
  `amount_cents`). Never emits internal COGS or compute keys into metadata.
  """
  @spec create_checkout_session(map()) :: answer()
  def create_checkout_session(
        %{
          order_id: order_id,
          offer: offer,
          lane: lane,
          amount_cents: amount_cents,
          material_sha256: material_sha256,
          product_name: product_name,
          product_description: product_description,
          success_url: success_url,
          cancel_url: cancel_url,
          expires_at: expires_at
        } = attrs
      )
      when is_binary(order_id) and is_integer(amount_cents) and amount_cents > 0 do
    line_item =
      case Map.get(attrs, :price_id) do
        price_id when is_binary(price_id) and price_id != "" ->
          %{price: price_id, quantity: 1}

        _inline ->
          %{
            quantity: 1,
            price_data: %{
              currency: "usd",
              unit_amount: amount_cents,
              product_data: %{
                name: String.slice(product_name, 0, 120),
                description: String.slice(product_description, 0, 240)
              }
            }
          }
      end

    metadata = %{
      order_id: order_id,
      offer: offer,
      lane: to_string(lane),
      material_sha256: material_sha256,
      amount_cents: Integer.to_string(amount_cents)
    }

    params = %{
      mode: "payment",
      client_reference_id: order_id,
      line_items: [line_item],
      success_url: success_url,
      cancel_url: cancel_url,
      expires_at: expires_at,
      customer_email: Map.get(attrs, :customer_email),
      metadata: metadata,
      payment_intent_data: %{metadata: metadata}
    }

    idempotency_key =
      Map.get(attrs, :idempotency_key) || "techtree-checkout-#{order_id}-#{material_sha256}"

    call(:post, "/v1/checkout/sessions", params, idempotency_key: idempotency_key)
  end

  @doc "Fetches a Stripe Checkout Session expanded with its `payment_intent`."
  @spec get_checkout_session(String.t()) :: answer()
  def get_checkout_session(session_id) when is_binary(session_id) and session_id != "" do
    call(:get, "/v1/checkout/sessions/#{URI.encode_www_form(session_id)}", %{
      expand: ["payment_intent"]
    })
  end

  @doc "Expires an open Stripe Checkout Session so abandoned slots are released cleanly."
  @spec expire_checkout_session(String.t()) :: answer()
  def expire_checkout_session(session_id) when is_binary(session_id) and session_id != "" do
    call(:post, "/v1/checkout/sessions/#{URI.encode_www_form(session_id)}/expire", %{},
      idempotency_key: "techtree-expire-#{session_id}"
    )
  end

  @doc "Fetches a PaymentIntent by ID."
  @spec get_payment_intent(String.t()) :: answer()
  def get_payment_intent(pi_id) when is_binary(pi_id) and pi_id != "" do
    call(:get, "/v1/payment_intents/#{URI.encode_www_form(pi_id)}", %{})
  end

  @doc "Fetches a Charge by ID."
  @spec get_charge(String.t()) :: answer()
  def get_charge(charge_id) when is_binary(charge_id) and charge_id != "" do
    call(:get, "/v1/charges/#{URI.encode_www_form(charge_id)}", %{})
  end

  @doc "Fetches a Dispute by ID."
  @spec get_dispute(String.t()) :: answer()
  def get_dispute(dispute_id) when is_binary(dispute_id) and dispute_id != "" do
    call(:get, "/v1/disputes/#{URI.encode_www_form(dispute_id)}", %{})
  end

  @doc """
  Issues an idempotent Stripe refund against `payment_intent_id` for exact
  `amount_cents`.
  """
  @spec create_refund(String.t(), pos_integer(), String.t(), keyword()) :: answer()
  def create_refund(payment_intent_id, amount_cents, order_id, opts \\ [])
      when is_binary(payment_intent_id) and is_integer(amount_cents) and amount_cents > 0 and
             is_binary(order_id) do
    reason = Keyword.get(opts, :reason, "requested_by_customer")

    idempotency_key =
      Keyword.get(opts, :idempotency_key, "techtree-refund-#{order_id}-#{amount_cents}")

    call(
      :post,
      "/v1/refunds",
      %{
        payment_intent: payment_intent_id,
        amount: amount_cents,
        reason: reason,
        metadata: %{order_id: order_id}
      },
      idempotency_key: idempotency_key
    )
  end

  @doc "Fetches a Refund by ID."
  @spec get_refund(String.t()) :: answer()
  def get_refund(refund_id) when is_binary(refund_id) and refund_id != "" do
    call(:get, "/v1/refunds/#{URI.encode_www_form(refund_id)}", %{})
  end

  @doc "Fetches a Price by ID."
  @spec get_price(String.t()) :: answer()
  def get_price(price_id) when is_binary(price_id) and price_id != "" do
    call(:get, "/v1/prices/#{URI.encode_www_form(price_id)}", %{})
  end

  @doc "General form-encoded Stripe API call used by billing and `StripeSetup`."
  @spec call(:get | :post | :delete, String.t(), map(), keyword()) :: answer()
  def call(method, path, params, opts \\ [])
      when method in [:get, :post, :delete] and is_binary(path) and is_map(params) do
    case Keyword.get(opts, :secret_key) || StripeConfig.secret_key() do
      nil ->
        {:error, {:unconfigured, "Techtree Stripe secret key is not configured"}}

      key ->
        do_call(method, path, params, key, opts)
    end
  end

  defp do_call(method, path, params, key, opts) do
    pairs = form_pairs(params)

    {url, body} =
      case method do
        :post -> {@api <> path, URI.encode_query(pairs)}
        _get_or_delete -> {build_url(path, pairs), nil}
      end

    api_version = Keyword.get(opts, :api_version) || @version

    headers =
      [
        {"authorization", "Bearer " <> key},
        {"stripe-version", api_version},
        {"content-type", "application/x-www-form-urlencoded"}
      ] ++ idempotency_header(opts[:idempotency_key])

    extra_req_opts =
      :regents
      |> Application.get_env(__MODULE__, [])
      |> Keyword.get(:req_options, [])
      |> Keyword.merge(Keyword.get(opts, :req_options, []))

    [
      method: method,
      url: url,
      headers: headers,
      body: body,
      retry: false,
      receive_timeout: @receive_timeout_ms,
      connect_options: [timeout: @connect_timeout_ms]
    ]
    |> Keyword.merge(extra_req_opts)
    |> Req.request()
    |> parse_answer(key)
  end

  defp parse_answer({:ok, %Req.Response{status: status, body: %{} = body}}, _key)
       when status in 200..299,
       do: {:ok, body}

  defp parse_answer({:ok, %Req.Response{status: status, body: body}}, key) do
    message =
      case body do
        %{"error" => %{"message" => message}} when is_binary(message) -> message
        _other -> "Stripe answered #{status}"
      end

    {:error, {status, scrub(message, key)}}
  end

  defp parse_answer({:error, exception}, key),
    do: {:error, {:unreachable, scrub(Exception.message(exception), key)}}

  @doc "Removes `key` and anything shaped like a Stripe API key or signing secret from `text`."
  @spec scrub(String.t(), String.t() | nil) :: String.t()
  def scrub(text, key) when is_binary(text) do
    text = if is_binary(key) and key != "", do: String.replace(text, key, "[key]"), else: text
    Regex.replace(@key_shape, text, "[key]")
  end

  def scrub(_, _), do: ""

  @doc """
  Encodes nested maps and lists into Stripe's bracketed form pairs
  (`line_items[0][price]`), dropping `nil` entries and sorting deterministically.
  """
  @spec form_pairs(map()) :: [{String.t(), String.t()}]
  def form_pairs(params) when is_map(params),
    do: params |> Enum.flat_map(&pairs(&1, nil)) |> Enum.sort()

  defp pairs({_name, nil}, _parent), do: []

  defp pairs({name, value}, parent) when is_map(value),
    do: Enum.flat_map(value, &pairs(&1, key(parent, name)))

  defp pairs({name, value}, parent) when is_list(value) do
    value
    |> Enum.with_index()
    |> Enum.flat_map(fn {item, index} -> pairs({index, item}, key(parent, name)) end)
  end

  defp pairs({name, value}, parent), do: [{key(parent, name), to_string(value)}]

  defp key(nil, name), do: to_string(name)
  defp key(parent, name), do: "#{parent}[#{name}]"

  defp build_url(path, []), do: @api <> path
  defp build_url(path, pairs), do: @api <> path <> "?" <> URI.encode_query(pairs)

  defp idempotency_header(nil), do: []
  defp idempotency_header(key), do: [{"idempotency-key", key}]

  defp maybe_put_metadata(map, _key, nil), do: map
  defp maybe_put_metadata(map, _key, ""), do: map

  defp maybe_put_metadata(map, key, val) when is_binary(val),
    do: Map.put(map, key, String.slice(String.trim(val), 0, 128))

  defp maybe_put_metadata(map, _key, _val), do: map
end
