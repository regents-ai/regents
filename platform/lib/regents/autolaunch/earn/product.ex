defmodule Regents.Autolaunch.Earn.Product do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch.Earn,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Autolaunch.CoveredCalls.Signer
  alias Regents.Autolaunch.Earn
  alias Regents.Autolaunch.Earn.{Answer, Catalog, Chain, Refused, SharedTerms, Steps}
  alias Regents.BoundedTask

  @kinds [:deposit, :withdraw]
  @amount_max 1_000_000_000_000_000_000_000_000_000_000
  @amount [min: 1, max: @amount_max]
  @amount_union [
    types: [
      integer: [type: :integer, constraints: @amount],
      decimal_units: [type: :string, constraints: [match: ~r/\A[1-9][0-9]{0,30}\z/]]
    ]
  ]
  @product "The product's id exactly as earn_products (WebMCP: autolaunch_earn_products) lists it, such as morpho-gauntlet-usdc, aave-usdc, compound-usdc, or robinhood-morpho-steakhouse-usdg."
  @kind "deposit or withdraw."
  @units "The amount in the asset's smallest units (USDC/USDG/EURC have 6 decimals, cbBTC has 8, WETH has 18). Leave it out only to withdraw everything."
  @everything "true to withdraw the whole balance as it stands when the step lands, interest included. Only for withdraw, and never with an amount."
  @signer "Wallet address (0x), .base.eth Basename, or .eth ENS name to prepare unsigned ERC-8021 calldata for. Required when calling anonymously in zero-auth mode; when signed in as a paired agent, omit it to use your person's signed-in wallet."
  @quote_signer "Wallet address (0x), .base.eth Basename, or .eth ENS name to preview an Earn quote for (read-only; prepares no wallet calls). Required when calling anonymously in zero-auth mode; when signed in as a paired agent, omit it to use your person's signed-in wallet."
  @rebalance_units "The amount in the asset's smallest units (USDC/USDG/EURC have 6 decimals, cbBTC has 8, WETH has 18). Leave it out only when everything is true to rebalance the full balance."

  actions do
    action :terms, :map do
      argument :product, :string, allow_nil?: false

      run fn %{arguments: %{product: id}}, _ ->
        with {:ok, p} <- Catalog.product(id),
             {:ok, lab} <- Catalog.lab(p),
             {:ok, t} <- SharedTerms.read(p, lab) do
          {:ok, %{product: p, terms: t}}
        end
        |> __MODULE__.refused()
      end
    end

    action :position, :map do
      argument :product, :string, allow_nil?: false
      argument :wallet, :string

      run fn %{arguments: args}, %{actor: actor} ->
        with {:ok, w} <- Signer.public_or_wallet(actor, args[:wallet]),
             {:ok, p} <- Catalog.product(args.product),
             {:ok, lab} <- Catalog.lab(p),
             {:ok, t, h} <- Chain.read(p, lab, w) do
          {:ok, %{product: p, terms: t, holding: h}}
        end
        |> __MODULE__.refused()
      end
    end

    action :prepare, :map do
      argument :product, :string, allow_nil?: false
      argument :kind, :atom, allow_nil?: false, constraints: [one_of: @kinds]
      argument :signer, :string
      argument :amount, :integer, constraints: @amount
      argument :everything, :boolean
      argument :from_native_eth, :boolean

      run fn %{arguments: args}, %{actor: actor} ->
        with {:ok, s} <- Signer.public_or_step_wallet(actor, args[:signer]),
             {:ok, p} <- Steps.prepare(Map.delete(args, :signer), s) do
          {:ok, Map.put(p, :signer, s)}
        end
        |> __MODULE__.refused()
      end
    end

    action :products_answer, :map do
      description "Every Earn product across Base and Robinhood Chain with its live terms, APY, and risks."

      run fn _, ctx ->
        opts = Ash.Context.to_opts(ctx)

        Catalog.available_products()
        |> __MODULE__.read_concurrently(&Earn.read_earn_terms(&1.id, opts))
        |> Answer.products()
      end
    end

    action :positions_answer, :map do
      description "What the acting account's signed-in wallet holds in each Earn product across Base and Robinhood Chain."

      run fn _, ctx ->
        opts = Ash.Context.to_opts(ctx)

        Catalog.available_products()
        |> __MODULE__.read_concurrently(&Earn.read_earn_position(&1.id, %{}, opts))
        |> Answer.positions()
      end
    end

    action :quote_answer, :map do
      description "Preview what an Earn deposit or withdrawal comes to for an explicit signer address (zero-auth) or the paired account's wallet, without wallet calls."
      argument :product, :string, allow_nil?: false, description: @product
      argument :kind, :atom, allow_nil?: false, constraints: [one_of: @kinds], description: @kind
      argument :amount, :union, constraints: @amount_union, description: @units
      argument :everything, :boolean, description: @everything

      argument :from_native_eth, :boolean,
        description:
          "true to wrap native Base ETH into WETH ahead of depositing into a Base WETH vault."

      argument :signer, :string, description: @quote_signer
      run fn i, ctx -> __MODULE__.run_step_answer(i.arguments, ctx, &Answer.quote/1) end
    end

    action :prepare_answer, :map do
      description "Prepare unsigned ERC-8021 wallet steps for an Earn deposit or withdrawal, for an explicit signer address (zero-auth) or the paired account's wallet."
      argument :product, :string, allow_nil?: false, description: @product
      argument :kind, :atom, allow_nil?: false, constraints: [one_of: @kinds], description: @kind
      argument :amount, :union, constraints: @amount_union, description: @units
      argument :everything, :boolean, description: @everything

      argument :from_native_eth, :boolean,
        description:
          "true to wrap native Base ETH into WETH ahead of depositing into a Base WETH vault."

      argument :signer, :string, description: @signer
      run fn i, ctx -> __MODULE__.run_step_answer(i.arguments, ctx, &Answer.prepare/1) end
    end

    action :rebalance_answer, :map do
      description "Prepare 1-click unsigned [withdraw, approve, deposit] steps to move yield between two Earn vaults of the same asset on the same chain."

      argument :from_product, :string,
        allow_nil?: false,
        description: "Source Earn product id to withdraw from."

      argument :to_product, :string,
        allow_nil?: false,
        description: "Destination Earn product id (same chain and asset) to deposit into."

      argument :amount, :union, constraints: @amount_union, description: @rebalance_units

      argument :everything, :boolean,
        description: "true to withdraw and rebalance the entire balance from from_product."

      argument :signer, :string, description: @signer

      run fn %{arguments: args}, %{actor: actor} ->
        with {:ok, norm} <- __MODULE__.normalize_amount(args),
             {:ok, s} <- Signer.public_or_step_wallet(actor, norm[:signer]),
             {:ok, reb} <- Steps.prepare_rebalance(Map.delete(norm, :signer), s) do
          Answer.rebalance({:ok, Map.put(reb, :signer, s)})
        else
          err -> __MODULE__.refused(err)
        end
      end
    end

    action :aave_repay_answer, :map do
      description "Prepare unsigned [approve, IPool.repay] steps to repay variable-rate Aave V3 debt on Base."

      argument :asset, :string,
        allow_nil?: false,
        description:
          "Base Aave V3 debt asset symbol or address (USDC, WETH, cbBTC, EURC, cbETH, wstETH, weETH)."

      argument :amount, :union,
        allow_nil?: false,
        constraints: @amount_union,
        description: "Amount to repay in the debt asset's smallest units."

      argument :signer, :string, description: @signer

      run fn %{arguments: args}, %{actor: actor} ->
        with {:ok, norm} <- __MODULE__.normalize_amount(args),
             {:ok, s} <- Signer.public_or_step_wallet(actor, norm[:signer]),
             {:ok, rep} <- Steps.prepare_aave_repay(Map.delete(norm, :signer), s) do
          Answer.aave_repay({:ok, rep})
        else
          err -> __MODULE__.refused(err)
        end
      end
    end
  end

  def run_step_answer(%{product: p, kind: k} = args, ctx, format) do
    case normalize_amount(Map.drop(args, [:product, :kind])) do
      {:ok, norm} -> p |> Earn.prepare_earn_steps(k, norm, Ash.Context.to_opts(ctx)) |> format.()
      {:error, :invalid_amount} -> {:error, Refused.exception(reason: :invalid_amount)}
    end
  end

  def normalize_amount(%{amount: %Ash.Union{value: v}} = args),
    do: normalize_amount(%{args | amount: v})

  def normalize_amount(%{amount: v} = args) when is_binary(v) do
    case Integer.parse(v) do
      {u, ""} when u >= 1 and u <= @amount_max -> {:ok, %{args | amount: u}}
      _ -> {:error, :invalid_amount}
    end
  end

  def normalize_amount(%{amount: v} = args) when is_integer(v),
    do: if(v >= 1 and v <= @amount_max, do: {:ok, args}, else: {:error, :invalid_amount})

  def normalize_amount(args), do: {:ok, args}
  def refused({:error, r}) when is_atom(r), do: {:error, Refused.exception(reason: r)}
  def refused(res), do: res
  def read_concurrently([], _), do: [{:error, Refused.exception(reason: :earn_unavailable)}]

  def read_concurrently(products, fun) do
    products
    |> BoundedTask.async_stream(fun, max_concurrency: 8, timeout: 15_000, on_timeout: :kill_task)
    |> Enum.map(fn
      {:ok, res} -> res
      {:exit, _} -> {:error, Refused.exception(reason: :chain_unavailable)}
    end)
  end

  policies do
    policy action([:terms, :products_answer]), do: authorize_if(always())
    policy action([:position, :prepare]), do: authorize_if(actor_present())

    policy action([
             :products_answer,
             :quote_answer,
             :positions_answer,
             :prepare_answer,
             :rebalance_answer,
             :aave_repay_answer
           ]) do
      forbid_unless {Regents.Autolaunch.Checks.Offered, feature: Regents.Autolaunch.Earn.Catalog}
      forbid_if actor_attribute_equals(:role, :connected_app)
      authorize_if always()
    end

    policy action(:positions_answer) do
      forbid_if actor_attribute_equals(:pairing, :none)
      forbid_if actor_attribute_equals(:pairing, :person_not_here)
      authorize_if actor_attribute_equals(:role, :human)
      authorize_if actor_attribute_equals(:role, :agent)
    end

    policy action([:quote_answer, :prepare_answer]) do
      forbid_if actor_attribute_equals(:pairing, :none)
      forbid_if actor_attribute_equals(:pairing, :person_not_here)
      authorize_if actor_attribute_equals(:role, :agent)
      authorize_if actor_attribute_equals(:role, :public)
    end

    policy action([:rebalance_answer, :aave_repay_answer]) do
      forbid_if actor_attribute_equals(:pairing, :none)
      forbid_if actor_attribute_equals(:pairing, :person_not_here)
      authorize_if actor_attribute_equals(:role, :human)
      authorize_if actor_attribute_equals(:role, :agent)
      authorize_if actor_attribute_equals(:role, :public)
    end
  end

  code_interface do
    define :earn_products,
      action: :products_answer,
      functions: [:subject, :can, :can?, :action, :action!]

    define :earn_quote,
      action: :quote_answer,
      args: [:product, :kind],
      functions: [:subject, :can, :can?, :action, :action!]

    define :earn_positions,
      action: :positions_answer,
      functions: [:subject, :can, :can?, :action, :action!]

    define :prepare_earn,
      action: :prepare_answer,
      args: [:product, :kind],
      functions: [:subject, :can, :can?, :action, :action!]

    define :prepare_earn_rebalance,
      action: :rebalance_answer,
      args: [:from_product, :to_product],
      functions: [:subject, :can, :can?, :action, :action!]

    define :prepare_aave_repay,
      action: :aave_repay_answer,
      args: [:asset, :amount],
      functions: [:subject, :can, :can?, :action, :action!]

    define :read_earn_terms,
      action: :terms,
      args: [:product],
      functions: [:subject, :can, :can?, :action, :action!]

    define :read_earn_position,
      action: :position,
      args: [:product],
      functions: [:subject, :can, :can?, :action, :action!]

    define :prepare_earn_steps,
      action: :prepare,
      args: [:product, :kind],
      functions: [:subject, :can, :can?, :action, :action!]
  end
end
