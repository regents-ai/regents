defmodule Regents.Autolaunch.CoveredCalls.Refused do
  @moduledoc false
  use Splode.Error, fields: [:reason], class: :unknown

  def message(%{reason: reason}), do: Atom.to_string(reason)
end

defmodule Regents.Autolaunch.CoveredCalls do
  @moduledoc false
  use Ash.Domain, otp_app: :regents, extensions: [AshAi]
  import Regents.AshDomain

  def reason(%{errors: [%Regents.Autolaunch.CoveredCalls.Refused{reason: reason} | _]}),
    do: reason

  def reason(reason) when is_atom(reason), do: reason
  def reason(_error), do: :chain_unavailable

  @tool_opts [
    read_only_hint: true,
    destructive_hint: false,
    idempotent_hint: true,
    open_world_hint: true
  ]

  tools do
    tool :covered_call_book, resource_ref(Regents.Autolaunch.CoveredCalls.Market), :book_answer do
      title("List covered calls on a stock")

      description "List the covered calls on one Base stock token, as its contract holds them at the latest block: the open listings, the best for a buyer first (the soonest expiry, then the lowest strike plus premium), each with its seller, strike_per_token and premium_per_token (micro-USDC per whole token), expiry (a Friday at 21:00 UTC, Unix seconds), amount, filled and available (raw token units, unit per whole token); the open bids, standing offers to buy calls whose premium is already escrowed, the best for a seller first (the soonest expiry, then the most a seller ends with per token at the reference price: the premium plus the strike, the strike counted no higher than that price), each with its bidder, strike_per_token, premium_per_token, expiry, amount, filled, available and min_sale (the fewest raw units one sale into it may be, unless it sells all that is left); only those on the expiries the site offers, at most fifty of each for each expiry, with listings_total and bids_total counting all that are open on those expiries, and no listing or bid with less than one whole token left; the stock's multiplier and its reference price; and market, which names the stock by its issuer, its chain and its exact address, beside the address of its covered-calls contract. Reads only. The reading is shared and may be up to five minutes old; read_at says when it was taken."

      annotations(@tool_opts)
    end

    tool :covered_call_quote, resource_ref(Regents.Autolaunch.CoveredCalls.Market), :quote do
      title("Suggest a covered-call premium")

      description "Quote a covered call on one Base stock token before listing it, for a weekly expiry: the stock it is on (market: its issuer, chain and exact addresses); the stock's reference price (spot_per_token, micro-USDC per whole token) and when its feed last updated it; the next four weekly expiries a listing may take, leaving out Fridays when the US stock market is shut or closes early, each with its exercise window (Unix seconds), and the chosen one's term in whole days (term_days); three suggested strikes above the reference price (presets), each with how far above it is as a fraction and a suggested premium per whole token; and, for the chosen strike (the middle suggestion when none is given) and premium (the suggestion when none is given), what a listing of amount raw token units pays if all of it is bought at once and all of it exercised (receipt): the premium, the 1% fee, what the seller keeps, the strike, the stock's worth at the reference price, and the premium kept as a fraction of that worth for the term (net_premium_yield, not a yearly rate). Without an amount the per-token figures still come back and the totals are null. Every USDC figure is what the contract counts, rounded up. A guide for a seller only: the contract enforces no suggestion, and the quote is refused while the reference price is more than four days old. Reads only."

      annotations(@tool_opts)
    end

    tool :covered_call_positions,
         resource_ref(Regents.Autolaunch.CoveredCalls.Market),
         :positions_answer do
      title("Read my covered calls on a stock")

      description "Read my person's covered calls on one Base stock token, for the wallet they signed in with, at the latest block: the stock they are on (market: its issuer, chain and exact addresses), the listings it sold, each with its stage (open, sold, exercise, closed or stopped), on every listing the calls it holds (held) with the strike_per_token to pay and the one day they can be exercised in (from expiry until exercise_closes_at; nothing is exercised automatically, and calls not exercised by then end with the premium not returned) and the stock it may claim now (claimable), every bid it made with its stage (open, sold, cancelled or expired) and the micro-USDC a refund would send it now (refundable), leaving out a bid stopped with nothing sold and nothing left to refund, and the stock in the wallet itself (balance), the most it can list now, in raw token units. A sale into a bid opens a listing like any other: it shows as the seller's sold listing and the bidder's held calls. Changes nothing."

      annotations(@tool_opts)
    end

    tool :prepare_covered_call,
         resource_ref(Regents.Autolaunch.CoveredCalls.Market),
         :prepare_answer do
      title("Prepare a covered-call step")

      description "Prepare the wallet steps for one covered-call action on a Base stock token: list (amount, strike_per_token, premium_per_token, expiry), fill (listing_id, amount), exercise (listing_id, amount), cancel, claim or collect_strike (listing_id); bid (amount, strike_per_token, premium_per_token, expiry: escrows the whole premium in USDC, and each sale into it must be at least one whole token, or the whole bid when it asks for less, unless it sells all that is left), raise_bid (bid_id, amount: asks for more at the same terms and escrows the premium that adds), sell_to_bid (bid_id, amount: locks the stock as calls held by the bidder and pays the premium less the 1% fee at once), cancel_bid or refund_bid (bid_id). facts gives the action's figures exactly as the contract counts them: for bid and raise_bid the escrow it takes, for sell_to_bid the premium, the fee and what lands in the wallet (receive). market names the stock by its issuer, its chain and its exact address, beside the address of its covered-calls contract. The steps are for one of my person's own wallets: signer when given, otherwise the wallet they signed in with; any other wallet is refused. The site only prepares: the wallet's own key signs and sends each step in turn (to, data, value on chain), and money moves only then. approved says whether the allowance already covers the action; blocked names, in code and words, a reason the chain's current state makes the action certain to fail, and the steps are still returned. Changes nothing."

      annotations(@tool_opts)
    end
  end

  resources do
    register_resource(Regents.Autolaunch.CoveredCalls.Market)
    register_resource(Regents.Autolaunch.CoveredCalls.Sale)
    register_resource(Regents.Autolaunch.CoveredCalls.Cursor)
  end

  delegate_interface(Regents.Autolaunch.CoveredCalls.Market, [
    {1..3,
     [
       :covered_call_book,
       :covered_call_book!,
       :covered_call_positions,
       :covered_call_positions!,
       :covered_call_quote,
       :covered_call_quote!,
       :read_covered_call_book,
       :read_covered_call_book!,
       :read_covered_call_positions,
       :read_covered_call_positions!
     ]},
    {2..4,
     [
       :can_covered_call_book,
       :can_covered_call_book?,
       :can_covered_call_positions,
       :can_covered_call_positions?,
       :can_covered_call_quote,
       :can_covered_call_quote?,
       :can_read_covered_call_book,
       :can_read_covered_call_book?,
       :can_read_covered_call_positions,
       :can_read_covered_call_positions?,
       :prepare_covered_call,
       :prepare_covered_call!,
       :prepare_covered_call_steps,
       :prepare_covered_call_steps!
     ]},
    {3..5,
     [
       :can_prepare_covered_call,
       :can_prepare_covered_call?,
       :can_prepare_covered_call_steps,
       :can_prepare_covered_call_steps?,
       :read_covered_call_offer,
       :read_covered_call_offer!
     ]},
    {4..6, [:can_read_covered_call_offer, :can_read_covered_call_offer?]}
  ])

  delegate_interface(Regents.Autolaunch.CoveredCalls.Sale, [
    {0..2,
     [
       :changeset_to_record_covered_call_sale,
       :record_covered_call_sale,
       :record_covered_call_sale!
     ]},
    {1..3,
     [
       :can_record_covered_call_sale,
       :can_record_covered_call_sale?,
       :get_covered_call_sale,
       :get_covered_call_sale!,
       :query_to_get_covered_call_sale
     ]},
    {2..4, [:can_get_covered_call_sale, :can_get_covered_call_sale?]},
    {5..7,
     [:query_to_seen_covered_call_sales, :seen_covered_call_sales, :seen_covered_call_sales!]},
    {6..8, [:can_seen_covered_call_sales, :can_seen_covered_call_sales?]}
  ])

  delegate_interface(Regents.Autolaunch.CoveredCalls.Cursor, [
    {0..2,
     [
       :changeset_to_open_covered_call_cursor,
       :open_covered_call_cursor,
       :open_covered_call_cursor!
     ]},
    {1..3,
     [
       :advance_covered_call_cursor,
       :advance_covered_call_cursor!,
       :can_open_covered_call_cursor,
       :can_open_covered_call_cursor?,
       :changeset_to_advance_covered_call_cursor
     ]},
    {2..4,
     [
       :can_advance_covered_call_cursor,
       :can_advance_covered_call_cursor?,
       :covered_call_cursor,
       :covered_call_cursor!,
       :query_to_covered_call_cursor
     ]},
    {3..5, [:can_covered_call_cursor, :can_covered_call_cursor?]}
  ])
end
