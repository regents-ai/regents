defmodule Regents.Autolaunch.Earn.Product do
  @moduledoc """
  The Earn operations, so every surface answers with the same figures and the
  same refusals:

    * `:terms` — a product's market at a recent block, one reading every
      visitor shares for ten seconds (`Regents.Autolaunch.Earn.SharedTerms`; public)
    * `:position` — the market at the latest block, with what a wallet of the
      acting account holds in it
    * `:prepare` — the wallet steps for a deposit or withdrawal, for a wallet of
      the acting account

  The page reads those as they are. Every agent surface (the HTTP routes, which
  the browser tools call, and the hosted MCP tools) runs `:products_answer`,
  `:quote_answer`, `:positions_answer` and `:prepare_answer`: the same reads,
  each answer shaped once (`Regents.Autolaunch.Earn.Answer`), only while the site
  offers Earn (`Regents.Autolaunch.Earn.Checks.Offered`), and the steps only once the
  site has left prelaunch read-only mode
  (`Regents.Autolaunch.LaunchesOpen`). A person's balances go only
  to them, signed in here (their own route runs `:positions_answer` too), and
  to the agent paired with them; a quote and the steps only to that agent. A
  quote is the steps' preview without the calls: it reserves nothing, and
  both, like a position, are read again at the latest block on every ask. A
  refusal is an `Regents.Autolaunch.Earn.Refused` naming its reason.

  Nothing is stored: the chain is the record. The acting account comes from the
  actor the caller authenticated; a wallet named in the request is only ever
  one of that account's own (`Regents.Autolaunch.CoveredCalls.Signer`).
  """

  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch.Earn,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Autolaunch.CoveredCalls.Signer
  alias Regents.Autolaunch.Earn
  alias Regents.Autolaunch.Earn.{Answer, Catalog, Chain, Refused, SharedTerms, Steps}

  # Upper bound in smallest units (10^30) so 18-decimal assets (WETH) and
  # 6/8-decimal assets (USDC, USDG, EURC, cbBTC) are all accepted cleanly.
  # Agent/MCP surfaces also accept positive base-10 digit strings so 18-decimal
  # WETH amounts above JS Number.MAX_SAFE_INTEGER (2^53 - 1) never lose precision.
  @kinds [:deposit, :withdraw]
  @amount_max 1_000_000_000_000_000_000_000_000_000_000
  @amount [min: 1, max: @amount_max]
  @amount_union [
    types: [
      integer: [type: :integer, constraints: @amount],
      decimal_units: [type: :string, constraints: [match: ~r/\A[1-9][0-9]{0,30}\z/]]
    ]
  ]

  # What each input of the hosted tools is, in the browser tools' words
  # (priv/autolaunch/earn_tools.json).
  @product "The product's id exactly as autolaunch_earn_products lists it, such as morpho-gauntlet-usdc, aave-usdc, compound-usdc, or robinhood-morpho-steakhouse-usdg."
  @kind "deposit or withdraw."
  @units "The amount in the asset's smallest units (USDC/USDG/EURC have 6 decimals, cbBTC has 8, WETH has 18). Leave it out only to withdraw everything."
  @everything "true to withdraw the whole balance as it stands when the step lands, interest included. Only for withdraw, and never with an amount."
  @signer "One of my person's own wallet addresses, 0x and 40 hex digits. Omit it to use the wallet they signed in with."

  actions do
    action :terms, :map do
      argument :product, :string, allow_nil?: false

      run fn %{arguments: %{product: id}}, _context ->
        with {:ok, product} <- Catalog.product(id),
             {:ok, lab} <- Catalog.lab(product),
             {:ok, terms} <- SharedTerms.read(product, lab) do
          {:ok, %{product: product, terms: terms}}
        end
        |> __MODULE__.refused()
      end
    end

    action :position, :map do
      argument :product, :string, allow_nil?: false
      argument :wallet, :string

      run fn %{arguments: arguments}, %{actor: actor} ->
        with {:ok, wallet} <- Signer.wallet(actor, arguments[:wallet]),
             {:ok, product} <- Catalog.product(arguments.product),
             {:ok, lab} <- Catalog.lab(product),
             {:ok, terms, holding} <- Chain.read(product, lab, wallet) do
          {:ok, %{product: product, terms: terms, holding: holding}}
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

      run fn %{arguments: arguments}, %{actor: actor} ->
        with {:ok, signer} <- Signer.step_wallet(actor, arguments[:signer]),
             {:ok, prepared} <- Steps.prepare(Map.delete(arguments, :signer), signer) do
          {:ok, Map.put(prepared, :signer, signer)}
        end
        |> __MODULE__.refused()
      end
    end

    action :products_answer, :map do
      description "Every Earn product across Base and Robinhood Chain with its live terms, APY, and risks."

      run fn _input, context ->
        opts = Ash.Context.to_opts(context)

        Catalog.available_products()
        |> __MODULE__.read_concurrently(&Earn.read_earn_terms(&1.id, opts))
        |> Answer.products()
      end
    end

    action :positions_answer, :map do
      description "What the acting account's signed-in wallet holds in each Earn product across Base and Robinhood Chain."

      run fn _input, context ->
        opts = Ash.Context.to_opts(context)

        Catalog.available_products()
        |> __MODULE__.read_concurrently(&Earn.read_earn_position(&1.id, %{}, opts))
        |> Answer.positions()
      end
    end

    action :quote_answer, :map do
      description "What a deposit or withdrawal comes to for a wallet of the acting account, without its calls."

      argument :product, :string, allow_nil?: false, description: @product

      argument :kind, :atom,
        allow_nil?: false,
        constraints: [one_of: @kinds],
        description: @kind

      argument :amount, :union, constraints: @amount_union, description: @units
      argument :everything, :boolean, description: @everything
      argument :signer, :string, description: @signer

      run fn %{arguments: %{product: product, kind: kind} = arguments}, context ->
        case __MODULE__.normalize_amount(Map.drop(arguments, [:product, :kind])) do
          {:ok, args} ->
            product
            |> Earn.prepare_earn_steps(kind, args, Ash.Context.to_opts(context))
            |> Answer.quote()

          {:error, :invalid_amount} ->
            {:error, Refused.exception(reason: :invalid_amount)}
        end
      end
    end

    action :prepare_answer, :map do
      description "The wallet steps for a deposit or withdrawal, for a wallet of the acting account."

      argument :product, :string, allow_nil?: false, description: @product

      argument :kind, :atom,
        allow_nil?: false,
        constraints: [one_of: @kinds],
        description: @kind

      argument :amount, :union, constraints: @amount_union, description: @units
      argument :everything, :boolean, description: @everything
      argument :signer, :string, description: @signer

      run fn %{arguments: %{product: product, kind: kind} = arguments}, context ->
        case __MODULE__.normalize_amount(Map.drop(arguments, [:product, :kind])) do
          {:ok, args} ->
            product
            |> Earn.prepare_earn_steps(kind, args, Ash.Context.to_opts(context))
            |> Answer.prepare()

          {:error, :invalid_amount} ->
            {:error, Refused.exception(reason: :invalid_amount)}
        end
      end
    end
  end

  @doc false
  def normalize_amount(%{amount: %Ash.Union{value: value}} = args),
    do: normalize_amount(%{args | amount: value})

  def normalize_amount(%{amount: value} = args) when is_binary(value) do
    case Integer.parse(value) do
      {units, ""} when units >= 1 and units <= @amount_max -> {:ok, %{args | amount: units}}
      _other -> {:error, :invalid_amount}
    end
  end

  def normalize_amount(%{amount: value} = args) when is_integer(value) do
    if value >= 1 and value <= @amount_max, do: {:ok, args}, else: {:error, :invalid_amount}
  end

  def normalize_amount(args), do: {:ok, args}

  # Ash turns a bare `{:error, atom}` into text, so a refusal is handed over as
  # an error that keeps its atom (`Regents.Autolaunch.Earn.reason/1`).
  @doc false
  def refused({:error, reason}) when is_atom(reason),
    do: {:error, Refused.exception(reason: reason)}

  def refused(result), do: result

  @doc false
  def read_concurrently([], _fun), do: [{:error, Refused.exception(reason: :earn_unavailable)}]

  def read_concurrently(products, fun) do
    products
    |> Task.async_stream(fun, max_concurrency: 8, timeout: 15_000, on_timeout: :kill_task)
    |> Enum.map(fn
      {:ok, result} -> result
      {:exit, _reason} -> {:error, Refused.exception(reason: :chain_unavailable)}
    end)
  end

  policies do
    policy action([:terms, :products_answer]) do
      authorize_if always()
    end

    policy action([:position, :prepare]) do
      authorize_if actor_present()
    end

    # What every agent surface runs, only while the site offers Earn, and never
    # by an app connected to a person's account calling as itself: its token is
    # for its identity tools alone (`Regents.Autolaunch.Agents.Connection`). Paired, it
    # calls as its agent instead.
    policy action([:products_answer, :quote_answer, :positions_answer, :prepare_answer]) do
      forbid_unless {Regents.Autolaunch.Checks.Offered, feature: Regents.Autolaunch.Earn.Catalog}
      forbid_if actor_attribute_equals(:role, :connected_app)
      authorize_if always()
    end

    # A person's own balances go to them, signed in here, and to the agent
    # paired with them; a preview and the wallet steps to that agent alone, as
    # their doors say (`Regents.Autolaunch.AgentAccount` alike).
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
    end

    # Wallet steps wait for the site to leave prelaunch read-only mode, as the
    # HTTP steps route does (`RegentsWeb.Autolaunch.Prelaunch`).
    policy action(:prepare_answer) do
      authorize_if Regents.Autolaunch.LaunchesOpen
    end
  end
end
