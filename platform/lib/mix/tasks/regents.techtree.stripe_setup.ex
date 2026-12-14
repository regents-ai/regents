defmodule Mix.Tasks.Regents.Techtree.StripeSetup do
  @moduledoc """
  Idempotently finds or provisions Techtree's one-time Stripe Prices for Skill
  Uplift (`techtree_skills_uplift_v1`) and Environment Uplift
  (`techtree_environments_uplift_v1`) in the Stripe account opened by
  `TECHTREE_STRIPE_SECRET_KEY`.

      TECHTREE_STRIPE_SECRET_KEY=rk_test_... mix regents.techtree.stripe_setup

  Prints copy-pasteable environment variable assignments without printing any
  secret keys. Fails closed if an existing lookup key has mismatched terms.
  """

  use Boundary, classify_to: Regents.Release
  use Mix.Task

  alias Regents.Techtree.Billing.StripeSetup

  @shortdoc "Finds or provisions Techtree Skill & Environment Uplift Stripe Prices"
  @requirements ["app.config"]

  @impl Mix.Task
  def run(args) do
    if args != [] do
      Mix.raise("Usage: TECHTREE_STRIPE_SECRET_KEY=... mix regents.techtree.stripe_setup")
    end

    {:ok, _} = Application.ensure_all_started(:req)

    case StripeSetup.run() do
      {:ok, %{skills: skills, environments: envs}} ->
        Mix.shell().info("""
        TECHTREE_STRIPE_SKILLS_PRICE_ID=#{skills.price_id}
        TECHTREE_STRIPE_ENVIRONMENTS_PRICE_ID=#{envs.price_id}
        # skills:       #{skills.lookup_key} (#{skills.unit_amount} #{skills.currency}, product=#{skills.product_id})
        # environments: #{envs.lookup_key} (#{envs.unit_amount} #{envs.currency}, product=#{envs.product_id})
        # optional Stripe MPP (method="stripe" Shared Payment Tokens):
        #   TECHTREE_STRIPE_NETWORK_ID=<your-stripe-business-network-id>
        #   TECHTREE_STRIPE_MPP_PAYMENT_METHOD_TYPES=card
        """)

      {:error, {code, message}} ->
        Mix.raise("Techtree Stripe setup failed (#{inspect(code)}): #{message}")
    end
  end
end
