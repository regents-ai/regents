defmodule Regents.Autolaunch.CoveredCalls.Market do
  @moduledoc false
  use Ash.Resource,
    otp_app: :regents,
    domain: Regents.Autolaunch.CoveredCalls,
    authorizers: [Ash.Policy.Authorizer]

  alias Regents.Autolaunch.CoveredCalls
  alias Regents.Autolaunch.CoveredCalls.{Answer, Book, Quote, Refused, Signer, Steps}

  @amount [min: 1, max: 2 ** 128 - 1]
  @expiry [min: 0, max: 2 ** 64 - 1]
  @kinds ~w(list fill cancel exercise claim collect_strike bid raise_bid cancel_bid refund_bid sell_to_bid)a
  @symbol "The stock token's symbol exactly as the site lists it, such as AMZNc."

  actions do
    action :book, :map do
      argument :symbol, :string, allow_nil?: false
      run fn i, _ -> i.arguments.symbol |> Book.read() |> __MODULE__.refused() end
    end

    action :offer, :map do
      argument :symbol, :string, allow_nil?: false
      argument :kind, :atom, allow_nil?: false, constraints: [one_of: [:listing, :bid]]
      argument :id, :integer, allow_nil?: false, constraints: [min: 1]

      run fn %{arguments: %{symbol: s, kind: k, id: id}}, _ ->
        s |> Book.one(k, id) |> __MODULE__.refused()
      end
    end

    action :quote, :map do
      argument :symbol, :string, allow_nil?: false, description: @symbol

      argument :expiry, :integer,
        allow_nil?: false,
        constraints: @expiry,
        description:
          "One of the next four Fridays at 21:00 UTC a quote offers, as Unix seconds; Fridays when the US stock market is shut or closes early are left out, and listings take no other expiry."

      argument :amount, :integer,
        constraints: @amount,
        description:
          "Raw stock units to list; unit raw units make one whole token. Leave it out for the per-token figures only."

      argument :strike_per_token, :integer,
        constraints: @amount,
        description:
          "The strike in micro-USDC (6 decimals) per whole token. Leave it out for the middle suggested strike."

      argument :premium_per_token, :integer,
        constraints: @amount,
        description:
          "The premium the listing asks, in micro-USDC per whole token. Leave it out for the suggested premium."

      run fn i, _ -> i.arguments |> Quote.read() |> __MODULE__.refused() end
    end

    action :positions, :map do
      argument :symbol, :string, allow_nil?: false
      argument :wallet, :string

      run fn i, %{actor: actor} ->
        with(
          {:ok, w} <- Signer.wallet(actor, i.arguments[:wallet]),
          do: Book.positions(i.arguments.symbol, w)
        )
        |> __MODULE__.refused()
      end
    end

    action :prepare, :map do
      argument :symbol, :string, allow_nil?: false
      argument :kind, :atom, allow_nil?: false, constraints: [one_of: @kinds]
      argument :signer, :string
      argument :listing_id, :integer, constraints: @amount
      argument :bid_id, :integer, constraints: @amount
      argument :amount, :integer, constraints: @amount
      argument :strike_per_token, :integer, constraints: @amount
      argument :premium_per_token, :integer, constraints: @amount
      argument :expiry, :integer, constraints: @expiry

      run fn i, %{actor: actor} ->
        with {:ok, s} <- Signer.step_wallet(actor, i.arguments[:signer]),
             {:ok, p} <- i.arguments |> Map.drop([:signer]) |> Steps.prepare(s) do
          {:ok, Map.put(p, :signer, s)}
        end
        |> __MODULE__.refused()
      end
    end

    action :book_answer, :map do
      description "A market's listings and open bids, as its contract holds them at the latest block."
      argument :symbol, :string, allow_nil?: false, description: @symbol

      run fn i, ctx ->
        i.arguments.symbol
        |> CoveredCalls.read_covered_call_book(Ash.Context.to_opts(ctx))
        |> Answer.book()
      end
    end

    action :positions_answer, :map do
      description "What the acting account's wallet sold, holds and bid on a market."
      argument :symbol, :string, allow_nil?: false, description: @symbol

      run fn i, ctx ->
        i.arguments.symbol
        |> CoveredCalls.read_covered_call_positions(Ash.Context.to_opts(ctx))
        |> Answer.positions()
      end
    end

    action :prepare_answer, :map do
      description "The wallet steps for one covered-call action, for a wallet of the acting account."
      argument :symbol, :string, allow_nil?: false, description: @symbol

      argument :kind, :atom,
        allow_nil?: false,
        constraints: [one_of: @kinds],
        description:
          "The action: list, fill, cancel, exercise, claim, collect_strike, bid, raise_bid, cancel_bid, refund_bid or sell_to_bid."

      argument :signer, :string,
        description:
          "One of my person's own wallet addresses, 0x and 40 hex digits. Omit it to use the wallet they signed in with."

      argument :listing_id, :integer,
        constraints: @amount,
        description:
          "The listing's number on this market, for fill, cancel, exercise, claim and collect_strike."

      argument :bid_id, :integer,
        constraints: @amount,
        description:
          "The bid's number on this market, for raise_bid, cancel_bid, refund_bid and sell_to_bid."

      argument :amount, :integer,
        constraints: @amount,
        description:
          "Raw stock token units: to list, to buy (fill), to exercise, to bid for, to add to a bid (raise_bid) or to sell into a bid (sell_to_bid)."

      argument :strike_per_token, :integer,
        constraints: @amount,
        description: "For list and bid: the strike in micro-USDC per whole token."

      argument :premium_per_token, :integer,
        constraints: @amount,
        description:
          "For list: the minimum premium; for bid: the premium offered; in micro-USDC per whole token."

      argument :expiry, :integer,
        constraints: @expiry,
        description:
          "For list and bid: one of the next four Fridays at 21:00 UTC a quote offers, as Unix seconds; Fridays when the US stock market is shut or closes early are left out."

      run fn %{arguments: %{symbol: s, kind: k} = args}, ctx ->
        s
        |> CoveredCalls.prepare_covered_call_steps(
          k,
          Map.drop(args, [:symbol, :kind]),
          Ash.Context.to_opts(ctx)
        )
        |> Answer.prepare()
      end
    end
  end

  def refused({:error, r}) when is_atom(r), do: {:error, Refused.exception(reason: r)}
  def refused(res), do: res

  policies do
    policy action([:book, :offer, :quote, :book_answer]), do: authorize_if(always())
    policy action([:positions, :prepare]), do: authorize_if(actor_present())

    policy action([:book_answer, :quote, :positions_answer, :prepare_answer]) do
      forbid_unless {Regents.Autolaunch.Checks.Offered,
                     feature: Regents.Autolaunch.CoveredCalls.Deployment}

      forbid_if actor_attribute_equals(:role, :connected_app)
      authorize_if always()
    end

    policy action(:positions_answer) do
      forbid_if actor_attribute_equals(:pairing, :none)
      forbid_if actor_attribute_equals(:pairing, :person_not_here)
      authorize_if actor_attribute_equals(:role, :human)
      authorize_if actor_attribute_equals(:role, :agent)
    end

    policy action(:prepare_answer) do
      forbid_if actor_attribute_equals(:pairing, :none)
      forbid_if actor_attribute_equals(:pairing, :person_not_here)
      authorize_if actor_attribute_equals(:role, :agent)
    end

    policy action(:prepare_answer), do: authorize_if(Regents.Autolaunch.LaunchesOpen)
  end

  code_interface do
    define :covered_call_book,
      action: :book_answer,
      args: [:symbol],
      functions: [:subject, :can, :can?, :action, :action!]

    define :covered_call_quote,
      action: :quote,
      args: [:symbol],
      functions: [:subject, :can, :can?, :action, :action!]

    define :covered_call_positions,
      action: :positions_answer,
      args: [:symbol],
      functions: [:subject, :can, :can?, :action, :action!]

    define :prepare_covered_call,
      action: :prepare_answer,
      args: [:symbol, :kind],
      functions: [:subject, :can, :can?, :action, :action!]

    define :read_covered_call_book,
      action: :book,
      args: [:symbol],
      functions: [:subject, :can, :can?, :action, :action!]

    define :read_covered_call_offer,
      action: :offer,
      args: [:symbol, :kind, :id],
      functions: [:subject, :can, :can?, :action, :action!]

    define :read_covered_call_positions,
      action: :positions,
      args: [:symbol],
      functions: [:subject, :can, :can?, :action, :action!]

    define :prepare_covered_call_steps,
      action: :prepare,
      args: [:symbol, :kind],
      functions: [:subject, :can, :can?, :action, :action!]
  end
end
