defmodule RegentsWeb.Techtree.Plugs.BillingConfigured do
  @moduledoc """
  Default-deny guard plug for Techtree Stripe billing endpoints, modeled 1:1 on
  `SiwaServerWeb.Plugs.BillingConfigured`.

  When Techtree Stripe configuration is absent or invalid (`StripeConfig.get/0`
  returns `:error`), refuses the request with HTTP 503 `:billing_not_configured`
  so x402 and MPP rails continue operating cleanly without partial Stripe state.
  """

  @behaviour Plug

  import Plug.Conn

  alias Regents.Techtree.Billing.StripeConfig
  alias RegentsWeb.Techtree.ExactResponse

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(conn, _opts) do
    case StripeConfig.get() do
      {:ok, cfg} ->
        assign(conn, :techtree_stripe, cfg)

      :error ->
        conn
        |> ExactResponse.put_api_headers()
        |> ExactResponse.send_error(
          503,
          :billing_not_configured,
          "Stripe Checkout billing for Techtree Uplift is not configured on this host.",
          "Pay with x402 (Base/Arc USDC) or MPP (Tempo USDC.e), or configure TECHTREE_STRIPE_SECRET_KEY, TECHTREE_STRIPE_WEBHOOK_SECRET, and TECHTREE_STRIPE_RETURN_ORIGINS."
        )
        |> halt()
    end
  end
end
