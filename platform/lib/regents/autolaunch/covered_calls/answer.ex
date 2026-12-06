defmodule Regents.Autolaunch.CoveredCalls.Answer do
  @moduledoc false

  alias Regents.Autolaunch.CoveredCalls
  alias Regents.Autolaunch.CoveredCalls.{Deployment, Refused, Terms}

  @blocked %{
    corporate_action:
      "A change to the stock's share count is scheduled before the exercise window closes, so the contract takes no new listings, purchases, bids or sales into bids until it has happened.",
    not_enough_stock: "This wallet holds less of the stock than this step locks.",
    approve_first:
      "Approve the amount first; the next step can be sent once the approval is on the chain.",
    fills_closed: "This listing has reached its expiry, so it can no longer be bought.",
    sold_out: "Less is left on this listing than the amount asked for.",
    not_enough_usdc: "This wallet holds less USDC than this step pays.",
    exercise_not_open:
      "Calls can be exercised only in the 24 hours after their Friday expiry, which hasn't come yet.",
    exercise_closed:
      "The 24 hours after this listing's expiry have passed; its calls have lapsed.",
    more_than_held: "This wallet holds fewer calls on this listing than the amount asked for.",
    not_seller: "Only the wallet that made this listing can do this.",
    nothing_to_cancel: "Nothing is left unsold to cancel.",
    nothing_to_claim: "This wallet has no stock to claim on this listing right now.",
    nothing_to_collect: "No strike payment is waiting to be collected on this listing.",
    not_bidder: "Only the wallet that made this bid can do this.",
    bid_expired: "This bid has reached its expiry, so it can no longer be raised or sold into.",
    more_than_bid: "This bid asks for less than the amount to sell.",
    below_minimum_sale:
      "A sale into this bid must be at least its minimum sale, unless it sells all that is left.",
    nothing_to_refund: "No refund is waiting on this bid right now."
  }

  def book({:ok, book}) do
    linked? = desk_market?(book.market)

    {:ok,
     %{
       symbol: book.market.symbol,
       market: Deployment.identity(book.market),
       block: book.block,
       now: book.now,
       read_at: book.read_at,
       unit: book.unit,
       multiplier: book.multiplier,
       multiplier_change_at: book.effective_at,
       reference_price: book.price,
       expiries: Terms.expiries(book.now),
       listings: Enum.map(book.listings, &listing(&1, book.now, linked?)),
       listings_total: book.listings_total,
       bids: Enum.map(book.bids, &bid(&1, book.now, linked?)),
       bids_total: book.bids_total
     }}
  end

  def book({:error, error}), do: refused(error)

  def positions({:ok, pos}) do
    linked? = desk_market?(pos.market)

    {:ok,
     %{
       symbol: pos.market.symbol,
       market: Deployment.identity(pos.market),
       wallet: pos.wallet,
       now: pos.now,
       read_at: pos.read_at,
       unit: pos.unit,
       sold: Enum.map(pos.sold, &listing(&1, pos.now, linked?)),
       holdings: Enum.map(pos.holdings, &holding(&1, pos.now)),
       bids:
         Enum.map(pos.bids, &(&1 |> bid(pos.now, linked?) |> Map.put(:refundable, &1.refundable))),
       balance: pos.balance
     }}
  end

  def positions({:error, error}), do: refused(error)

  def prepare({:ok, p}),
    do:
      {:ok,
       p
       |> Map.take([:kind, :signer, :market, :chain, :steps, :approved, :facts])
       |> Map.put(:blocked, blocked(p.blocked))}

  def prepare({:error, error}), do: refused(error)

  defp refused(error), do: {:error, Refused.exception(reason: CoveredCalls.reason(error))}
  defp blocked(nil), do: nil
  defp blocked(reason), do: %{code: reason, message: Map.fetch!(@blocked, reason)}

  defp listing(l, now, linked?) do
    l
    |> Map.take(
      ~w(id seller expiry amount filled exercised strike_per_token premium_per_token stock_returned)a
    )
    |> Map.merge(%{
      stage: Terms.stage(l, now),
      available: Terms.available(l),
      exercise_closes_at: l.expiry + Terms.exercise_window(),
      strike_due: Terms.strike_due(l)
    })
    |> offer_link(:listing, linked?)
  end

  defp holding(%{listing: l} = h, now) do
    h
    |> Map.take([:listing_id, :held, :claimable])
    |> Map.merge(%{
      strike_per_token: l.strike_per_token,
      expiry: l.expiry,
      exercise_closes_at: l.expiry + Terms.exercise_window(),
      stage: Terms.stage(l, now)
    })
  end

  defp bid(b, now, linked?) do
    b
    |> Map.take(~w(id bidder expiry amount filled strike_per_token premium_per_token min_sale)a)
    |> Map.merge(%{stage: Terms.bid_stage(b, now), available: Terms.available(b)})
    |> offer_link(:bid, linked?)
  end

  defp desk_market?(%{symbol: s, contract: c}),
    do: match?({:ok, %{markets: [%{symbol: ^s, contract: ^c} | _]}}, Deployment.current())

  defp offer_link(offer, kind, true),
    do:
      Map.put(
        offer,
        :url,
        Regents.Autolaunch.site_url() <> "/autolaunch/stock/covered-call?#{kind}=#{offer.id}"
      )

  defp offer_link(offer, _kind, false), do: offer
end
