defmodule RegentsWeb.Autolaunch.Components.AuctionPage do
  @moduledoc false
  use Phoenix.Component

  alias Phoenix.LiveView.JS
  alias Regents.Autolaunch.LaunchChain
  alias Regents.Autolaunch.Stocks.Amounts
  alias RegentsWeb.Autolaunch.Components.BidPlaced
  alias RegentsWeb.Autolaunch.TokenDisplay

  attr :history, Phoenix.LiveView.AsyncResult, required: true

  def history_note(assigns) do
    ~H"""
    <p :if={@history.failed} class="auction-history__failed" role="status">
      {if @history.ok?,
        do: "The bids could not be read again just now, so these are the last ones read.",
        else: "The bids could not be read just now."}
      <Regent.Primitives.button phx-click="retry_history" variant="secondary">Try again</Regent.Primitives.button>
    </p>
    """
  end

  attr :id, :string, required: true
  attr :bids, :list, required: true
  attr :symbol, :string, required: true
  attr :block, :integer, required: true
  attr :start_block, :integer, required: true
  attr :end_block, :integer, required: true
  attr :chain, :atom, required: true, values: LaunchChain.chains()
  attr :test_chain, :boolean, required: true

  def auction_activity(assigns) do
    now = assigns.block |> max(assigns.start_block) |> min(assigns.end_block)
    span = max(assigns.end_block - assigns.start_block, 1)

    assigns =
      assign(assigns,
        elapsed: min(div((now - assigns.start_block) * 100, span), 100),
        marks: Enum.map(assigns.bids, &share(&1.clock_block, assigns.start_block, span)),
        newest: Enum.reverse(assigns.bids),
        ended: assigns.block >= assigns.end_block
      )

    ~H"""
    <section id={@id} class="auction-history" aria-label="Bids and timeline">
      <.tabs id={"#{@id}-tabs"} label="Bids and timeline" class="auction-tabs--large">
        <:tab label="Activity">
          <div :if={@bids != []} class="auction-history__bids">
            <p class="auction-history__note">
              {if length(@bids) == 1, do: "1 bid", else: "#{length(@bids)} bids"}{if !@ended,
                do: " so far"}, newest first.
            </p>
            <div class="auction-history__table">
              <table>
                <thead>
                  <tr>
                    <th
                      :for={h <- ["Wallet", "When", "Paid", "Bid", "Most per token", "Block"]}
                      scope="col"
                    >
                      {h}
                    </th>
                  </tr>
                </thead>
                <tbody>
                  <tr :for={b <- @newest}>
                    <td>
                      <Regent.Primitives.address
                        id={"#{@id}-bidder-#{b.transaction_hash}"}
                        address={b.bidder}
                        chain={if @test_chain, do: "test", else: Atom.to_string(@chain)}
                      />
                    </td>
                    <td>
                      <time datetime={DateTime.to_iso8601(b.occurred_at)}>{RegentFormat.relative_time(
                        b.occurred_at,
                        DateTime.utc_now()
                      )}</time>
                    </td>
                    <td>
                      <TokenDisplay.price
                        amount={Decimal.to_string(b.display_amount, :normal)}
                        unit={b.display_symbol}
                      />
                    </td>
                    <td>
                      <TokenDisplay.price
                        amount={Decimal.to_string(b.amount, :normal)}
                        unit={@symbol}
                      />
                    </td>
                    <td>
                      <TokenDisplay.price
                        amount={Decimal.to_string(b.max_price, :normal)}
                        unit={@symbol}
                      />
                    </td>
                    <td>
                      <a
                        :if={!@test_chain}
                        href={BidPlaced.transaction_url(@chain, b.transaction_hash)}
                        target="_blank"
                        rel="noopener noreferrer"
                        aria-label={"View this bid's transaction on #{BidPlaced.explorer(@chain)}"}
                      >
                        {grouped(b.clock_block)}
                      </a>
                      <span :if={@test_chain}>{grouped(b.clock_block)}</span>
                    </td>
                  </tr>
                </tbody>
              </table>
            </div>
          </div>
          <p :if={@bids == []} class="auction-history__note">No bids yet.</p>
        </:tab>
        <:tab label="Timeline">
          <div class="auction-history__timeline">
            <div
              class="auction-history__track"
              role="img"
              aria-label={"#{@elapsed}% of bidding time has passed; #{length(@bids)} bids so far"}
            >
              <span class="auction-history__elapsed" style={"width: #{@elapsed}%"}></span>
              <span :for={m <- @marks} class="auction-history__mark" style={"left: #{m}%"}></span>
              <span class="auction-history__now" style={"left: #{@elapsed}%"}></span>
            </div>
            <div class="auction-history__ends">
              <span>Opened at block {grouped(@start_block)}</span>
              <span>{closing(@block, @end_block, @chain, @test_chain)}</span>
            </div>
            <p class="auction-history__note">
              {@elapsed}% of the bidding time has passed. Each mark is a bid; the line shows where bidding is now.
            </p>
          </div>
        </:tab>
      </.tabs>
    </section>
    """
  end

  defp share(b, start, span), do: Float.round(min(max(b - start, 0) * 100 / span, 100), 2)
  defp closing(b, eb, _, _) when b >= eb, do: "Bidding ended at block #{grouped(eb)}"
  defp closing(_, eb, _, true), do: "Ends at block #{grouped(eb)}"

  defp closing(b, eb, c, false),
    do: "Ends at block #{grouped(eb)}, in #{LaunchChain.time_estimate(c, eb - b)}"

  defp grouped(b), do: b |> Integer.to_string() |> Amounts.grouped()

  attr :id, :string, required: true
  attr :label, :string, required: true
  attr :class, :string, default: nil

  slot :tab, required: true do
    attr :label, :string, required: true
  end

  slot :aside

  defp tabs(assigns) do
    assigns = assign(assigns, :tabs, Enum.with_index(assigns.tab))

    ~H"""
    <div id={@id} class={["auction-tabs", @class]}>
      <div class="auction-tabs__bar">
        <div role="tablist" aria-label={@label} class="auction-tabs__list">
          <button
            :for={{tab, i} <- @tabs}
            type="button"
            role="tab"
            id={"#{@id}-tab-#{i}"}
            class="auction-tabs__tab"
            aria-controls={"#{@id}-panel-#{i}"}
            aria-selected={to_string(i == 0)}
            phx-click={chosen(@id, i, length(@tabs))}
          >
            {tab.label}
          </button>
        </div>
        {render_slot(@aside)}
      </div>
      <div class="auction-tabs__panels">
        <div
          :for={{tab, i} <- @tabs}
          role="tabpanel"
          id={"#{@id}-panel-#{i}"}
          class="auction-tabs__panel"
          aria-labelledby={"#{@id}-tab-#{i}"}
          hidden={i != 0}
        >
          {render_slot(tab)}
        </div>
      </div>
    </div>
    """
  end

  defp chosen(id, choice, count) do
    Enum.reduce(0..(count - 1), %JS{}, fn
      ^choice, js ->
        js
        |> JS.set_attribute({"aria-selected", "true"}, to: "##{id}-tab-#{choice}")
        |> JS.remove_attribute("hidden", to: "##{id}-panel-#{choice}")

      other, js ->
        js
        |> JS.set_attribute({"aria-selected", "false"}, to: "##{id}-tab-#{other}")
        |> JS.set_attribute({"hidden", ""}, to: "##{id}-panel-#{other}")
    end)
  end

  attr :id, :string, required: true
  slot :inner_block, required: true

  def details_window(assigns) do
    ~H"""
    <div
      id={@id}
      popover
      class="auction-details-window"
      {RegentsWeb.Motion.panel("sheet")}
      role="dialog"
      aria-modal="true"
      aria-label="Full auction details"
    >
      <.tabs id={"#{@id}-tabs"} label="Full auction details">
        <:tab label="Details">
          <div class="auction-details-window__details">{render_slot(@inner_block)}</div>
        </:tab>
        <:tab label="How it works">
          <div class="auction-how">
            <p>
              Tokens are released a little at a time while bidding is open, and everyone buying at that moment pays the same price.
            </p>
            <ol class="auction-how__steps">
              <li>
                <h3>Choose your budget and the most you'll pay</h3>
                <p>
                  Enter the most you want to spend, and a max FDV: the most the whole token supply may be worth while your bid keeps buying.
                </p>
              </li>
              <li>
                <h3>Your bid buys as tokens are released</h3>
                <p>
                  As bidding goes on, tokens go to the bids that pay the current price or more,
                  and they all pay that one price. The price rises only when bids ask for more tokens than
                  are being released. Your bid stops buying once the price passes the most you'll pay.
                </p>
              </li>
              <li>
                <h3>Claim your tokens and what you didn't spend</h3>
                <p>
                  When bidding ends, claim the tokens your bid bought, then withdraw the part it
                  didn't spend. If the auction doesn't reach its minimum, withdraw your whole bid.
                </p>
              </li>
            </ol>
            <p class="auction-how__note">
              Outbid while bidding is still open? You keep what your bid bought. Once the
              auction has reached its minimum and recorded a price above your bid, you can get the rest back early.
            </p>
          </div>
        </:tab>
        <:aside>
          <button
            type="button"
            class="auction-details-window__close"
            popovertarget={@id}
            popovertargetaction="hide"
            aria-label="Close"
          >×</button>
        </:aside>
      </.tabs>
    </div>
    """
  end
end
