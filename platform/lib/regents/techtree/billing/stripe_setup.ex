defmodule Regents.Techtree.Billing.StripeSetup do
  @moduledoc """
  Idempotently finds or provisions Techtree's one-time Stripe Products & Prices
  in the Stripe account opened by `TECHTREE_STRIPE_SECRET_KEY`
  (`mix regents.techtree.stripe_setup`), modeled 1:1 on `SiwaServer.Billing.StripeSetup`.

  Uses stable `lookup_key` names in the `techtree_*` namespace (completely
  isolated from `siwa_*`):
  - `techtree_skills_uplift_v1` (one-time USD price matching `SelfServe.price_cents(:skills)`)
  - `techtree_environments_uplift_v1` (one-time USD price matching `SelfServe.price_cents(:environments)`)

  If an existing active price for a lookup key has different currency, billing
  type, or unit amount, fails closed with `{:error, {:different_terms, ...}}`
  and never mutates live prices in place.
  """

  alias Regents.Techtree.Billing.{SelfServe, Stripe}

  @specs [
    %{
      lane: :skills,
      lookup_key: "techtree_skills_uplift_v1",
      product_name: "Techtree Skill Uplift",
      nickname: "Techtree Skill Uplift (one-time, v1)"
    },
    %{
      lane: :environments,
      lookup_key: "techtree_environments_uplift_v1",
      product_name: "Techtree Environment Uplift",
      nickname: "Techtree Environment Uplift (one-time, v1)"
    },
    %{
      lane: :evals,
      lookup_key: "techtree_personal_agent_bench_v1",
      product_name: "Techtree Personal Agent Setup Judgment",
      nickname: "Techtree Personal Agent Setup Judgment (one-time, v1)"
    },
    %{
      lane: :trace_autofa,
      lookup_key: "techtree_trace_autofa_v1",
      product_name: "Techtree Automated Failure Analysis (AutoFA)",
      nickname: "Techtree Automated Failure Analysis (one-time, v1)"
    },
    %{
      lane: :codebase_rl,
      lookup_key: "techtree_codebase_rl_v1",
      product_name: "Techtree Tier 1 Codebase RL",
      nickname: "Techtree Tier 1 Codebase RL (one-time, v1)"
    }
  ]

  @type price_result :: %{
          lane: :skills | :environments | :evals | :trace_autofa | :codebase_rl,
          lookup_key: String.t(),
          price_id: String.t(),
          product_id: String.t(),
          unit_amount: pos_integer(),
          currency: String.t()
        }

  @doc "Finds or creates both Techtree Skill Uplift and Environment Uplift Stripe Prices."
  @spec run(keyword()) ::
          {:ok, %{skills: price_result(), environments: price_result()}} | {:error, term()}
  def run(opts \\ []) do
    with {:ok, skills} <- ensure_lane_price(:skills, opts),
         {:ok, environments} <- ensure_lane_price(:environments, opts) do
      {:ok, %{skills: skills, environments: environments}}
    end
  end

  @doc "Finds or creates the Stripe Price for one lane (`:skills`, `:environments`, `:evals`, `:trace_autofa`, or `:codebase_rl`)."
  @spec ensure_lane_price(
          :skills | :environments | :evals | :trace_autofa | :codebase_rl,
          keyword()
        ) ::
          {:ok, price_result()} | {:error, term()}
  def ensure_lane_price(lane, opts \\ [])
      when lane in [:skills, :environments, :evals, :trace_autofa, :codebase_rl] do
    spec = Enum.find(@specs, &(&1.lane == lane))
    expected_cents = Keyword.get(opts, :unit_amount, SelfServe.price_cents(lane))

    with {:ok, %{"data" => found}} <-
           Stripe.call(
             :get,
             "/v1/prices",
             %{lookup_keys: [spec.lookup_key], active: true},
             opts
           ) do
      case found do
        [] ->
          create_price(spec, expected_cents, opts)

        [price | _] ->
          verify_terms(price, spec, expected_cents)
      end
    end
  end

  defp create_price(spec, unit_amount, opts) do
    with {:ok, price} <-
           Stripe.call(
             :post,
             "/v1/prices",
             %{
               currency: "usd",
               unit_amount: unit_amount,
               lookup_key: spec.lookup_key,
               nickname: spec.nickname,
               product_data: %{name: spec.product_name}
             },
             Keyword.put_new(
               opts,
               :idempotency_key,
               "techtree-setup-#{spec.lookup_key}-#{unit_amount}"
             )
           ) do
      {:ok, format_result(spec, price)}
    end
  end

  defp verify_terms(price, spec, expected_cents) do
    currency = price["currency"]
    amount = price["unit_amount"]
    type = price["type"]

    if currency == "usd" and amount == expected_cents and type == "one_time" do
      {:ok, format_result(spec, price)}
    else
      {:error,
       {:different_terms,
        "price #{price["id"]} (#{spec.lookup_key}) has terms #{inspect(%{currency: currency, unit_amount: amount, type: type})}, expected one_time usd #{expected_cents} cents"}}
    end
  end

  defp format_result(spec, price) do
    %{
      lane: spec.lane,
      lookup_key: spec.lookup_key,
      price_id: price["id"],
      product_id: price["product"],
      unit_amount: price["unit_amount"],
      currency: price["currency"]
    }
  end
end
