defmodule RegentsWeb.Autolaunch.RobinhoodStockBidComponent do
  @moduledoc false

  use RegentsWeb, :live_component

  alias Phoenix.LiveView.{AsyncResult, JS}
  alias RegentChain.Review
  alias Regents.Autolaunch.{AuctionBook, BidPrice}
  alias Regents.Autolaunch.Robinhood.{Lab, StockBidActions}
  alias Regents.Autolaunch.Stocks.MarketData
  alias RegentsWeb.Autolaunch.Components.AuctionBook, as: Book
  alias RegentsWeb.Autolaunch.Components.{BidForm, BidPlaced, SwapForm}

  alias RegentsWeb.Autolaunch.{
    BidComponent,
    BidSettlementComponent,
    OnchainSteps,
    Paths,
    ShareCard,
    TokenDisplay,
    UsdValue
  }

  alias RegentsWeb.Live.Session

  @copy %{
    authentication_required: "Sign in to bid from your wallet.",
    session_unavailable: "Sign in again to continue.",
    session_lease_required: "Sign in again to continue.",
    wrong_signer: "Your wallet changed during the press, so nothing was sent. Press again.",
    invalid_address: "Open one of your account's wallets in your wallet app, then press again.",
    chain_unavailable: "Robinhood could not be read just now. Try again in a moment.",
    invalid_chain_response: "Robinhood gave an incomplete answer. Try again in a moment.",
    invalid_block_header: "Robinhood gave an incomplete answer. Try again in a moment.",
    robinhood_unavailable: "Robinhood auctions are not open on this site.",
    invalid_auction: "This is not an auction address.",
    unknown_auction: "No Robinhood auction was found at this address.",
    amount_required: "Enter a USDG amount above zero.",
    invalid_amount: "Enter a USDG amount above zero.",
    amount_not_representable: "USDG amounts have at most 6 decimal places.",
    amount_above_balance: "This wallet holds less USDG than that.",
    max_price_required: "Enter a maximum price above zero.",
    invalid_decimal: "Enter the amount and the maximum price as plain numbers above zero.",
    price_below_admissible_tick:
      "Your maximum price is too low. Set it above the auction's current price.",
    price_out_of_range: "This maximum price cannot be used. Try a different one.",
    bid_preparation_unavailable:
      "This maximum price cannot be used. Set it above the auction's current price.",
    usdg_route_unavailable: "USDG cannot be converted for this auction right now.",
    stock_route_unavailable: "USDG cannot be converted for this auction right now.",
    quote_out_of_range: "USDG cannot be converted for this auction right now.",
    stock_not_listed: "This auction's stock is not one this site lists.",
    invalid_slippage:
      "Enter a slippage percentage from 0 to 99.99, with at most two decimal places."
  }

  @generic "That did not go through. Try again in a moment."

  @impl true
  def mount(socket) do
    {:ok,
     socket
     |> Session.check_component_lease(&take_account/2)
     |> OnchainSteps.init()
     |> assign(
       wallet: nil,
       signer: nil,
       mismatch: nil,
       reading: nil,
       reading_for: nil,
       prepared: nil,
       prepared_for: nil,
       preparing: nil,
       notice: nil,
       carried_note: nil,
       placed: nil,
       new_bid: false,
       told_outbid: nil,
       x_connection: nil,
       x_enabled: false
     )}
  end

  @impl true
  def update(%{recheck_onchain_step: hash}, socket), do: {:ok, OnchainSteps.recheck(socket, hash)}
  def update(%{refresh_bids: true}, socket), do: {:ok, read_bids(socket)}
  def update(%{refresh_x: true}, socket), do: {:ok, BidComponent.load_x(socket, __MODULE__)}
  def update(%{use_price: price}, socket), do: {:ok, at_price(socket, price)}

  def update(%{refresh_review: id}, socket) do
    if match?(%{id: ^id}, socket.assigns.review),
      do: {:ok, rebuilt(socket, nil)},
      else: {:ok, socket}
  end

  def update(%{observed: _clock} = assigns, socket) do
    seen = socket.assigns[:observed]

    {:ok,
     socket
     |> assign(assigns)
     |> assign_new(:outbid_banner, fn -> false end)
     |> assign_new(:draft_marker, fn -> false end)
     |> assign_new(:form, &blank/0)
     |> assign_book_and_supply()
     |> assign_usd_prices()
     |> OnchainSteps.adopt()
     |> followed()
     |> opening(seen)
     |> prepare_when_ready()
     |> told_outbid()}
  end

  def ended_copy(%{state: :graduated, quote_token_symbol: s}),
    do:
      "The auction raised its minimum. Bidders can claim the tokens their bids bought and withdraw any unspent #{s}."

  def ended_copy(%{state: :failed, quote_token_symbol: s}),
    do:
      "The auction did not raise its minimum. Every bidder can withdraw their whole bid in #{s}."

  def ended_copy(%{state: :ended, minimum_reached: true, quote_token_symbol: s}),
    do:
      "Bidding has ended and the auction raised its minimum. Its trading pool opens once the auction is finished. Bidders can withdraw any unspent #{s} and, once claims open, claim the tokens their bids bought."

  def ended_copy(%{state: :ended, quote_token_symbol: s}),
    do:
      "Bidding has ended. If the final count stays below the minimum, every bidder can withdraw their whole bid in #{s}; if it reached the minimum, the trading pool opens once the auction is finished."

  def ended_copy(_), do: nil

  defp opening(%{assigns: %{observed: seen}} = socket, seen), do: socket

  defp opening(%{assigns: %{prepared: %{blocked: :auction_not_started}} = a} = socket, _) do
    key = bid_key(a)

    if a.prepared_for == key and is_nil(a.preparing) and
         not OnchainSteps.pending?(a.presses, a.review),
       do: start_prepare(socket, key),
       else: rebuilt(socket, nil)
  end

  defp opening(socket, _), do: socket

  defp take_account(socket, account),
    do: OnchainSteps.take_account(socket, account, &(&1 |> followed() |> prepare_when_ready()))

  defp followed(socket) do
    %{linked: linked, active: active, signed_in: signed_in} = socket.assigns
    signer = OnchainSteps.signer(linked, active)
    wallet = signer || signed_in

    socket =
      socket
      |> assign(signer: signer, mismatch: OnchainSteps.mismatch_note(linked, active))
      |> reviewed_for_signer(signer)

    if wallet == socket.assigns.wallet,
      do: socket,
      else: socket |> assign(wallet: wallet, reading: nil) |> read_bids()
  end

  defp reviewed_for_signer(%{assigns: %{review: %{signer: s}}} = socket, s), do: socket
  defp reviewed_for_signer(%{assigns: %{review: nil}} = socket, _), do: socket
  defp reviewed_for_signer(socket, _), do: withdrawn(socket)

  defp withdrawn(socket),
    do: socket |> assign(prepared: nil, prepared_for: nil) |> OnchainSteps.put_review(nil)

  @impl true
  def render(assigns) do
    steps = steps(assigns)

    assigns =
      assign(assigns,
        usd_rate: usd_rate(assigns),
        rows: rows(assigns),
        steps: steps,
        next_step: next_step(assigns, steps),
        progress: progress_copy(steps),
        pending_hash: pending_hash(steps),
        shown_prepared: if(assigns.prepared_for == bid_key(assigns), do: assigns.prepared),
        blocked: blocked(assigns)
      )

    ~H"""
    <section id={@id} class="bid-panel" phx-hook="OnchainSteps">
      <BidForm.title id={@id} title={if @ended, do: "Bidding ended", else: "New bid"}>
        <:help :if={!@ended}>
          <p>
            Bid with <span class="ticker">USDG</span>. It is converted into the auction's stock inside the bid, and any
            unspent part comes straight back.
          </p>
          <p>
            Your max budget is the most you'll spend. Your max FDV is the most the whole token
            supply may be worth while your bid keeps buying.
          </p>
          <p>Your wallet confirms every step.</p>
        </:help>
      </BidForm.title>
      <p :if={@ended} class="bid-ended">
        <TokenDisplay.marked text={@ended} tickers={[@token_symbol, stock_symbol(@reading)]} />
      </p>
      <p class="launch-wallet-notice" role="status" hidden={!(@notice && (@ended || @placed))}>
        {@notice}
      </p>
      <p :if={!@authenticated} class="bid-empty">
        <Regent.Primitives.button type="button" data-account-target="sign-in">
          {if @ended, do: "Sign in to see your bids", else: "Sign in to bid"}
        </Regent.Primitives.button>
      </p>
      <div class="bid-body" hidden={!(@authenticated && @wallet)}>
        <p :if={@ended && @reading && @reading.bids == []} class="bid-empty">
          This wallet placed no bids on this auction.
        </p>
        <section id={"#{@id}-placed"} class="bid-progress" aria-label="Bid placed" hidden={!@placed}>
          <%= if @placed do %>
            <BidPlaced.bid_placed
              id={"#{@id}-placed"}
              target={@myself}
              token_symbol={@token_symbol}
              chain={:robinhood}
              hash={@placed.hash}
              test_chain={Lab.test_chain?(@placed.chain_id)}
              auction_path={Paths.auction(@launch)}
              auction_url={Paths.auction_url(@launch)}
              share_image={ShareCard.auction_image_url(@launch, DateTime.utc_now())}
              x_connection={@x_connection}
              x_enabled={@x_enabled}
              page={@page}
            />
          <% end %>
          <Regent.Primitives.button
            type="button"
            phx-click="clear_bid"
            phx-target={@myself}
            variant="secondary"
          >
            Place another bid
          </Regent.Primitives.button>
        </section>
        <p class="bid-form__note" hidden={!(@new_bid && !@ended && !@placed)}>
          This places a new bid with new money. Your first bid stays as it is.
        </p>
        <div class="bid-entry" hidden={!!(@ended || @placed)}>
          <BidForm.bid_form
            id={@id}
            target={@myself}
            form={@form}
            amount_unit="USDG"
            price_unit={stock_symbol(@reading)}
            token_symbol={@token_symbol}
            book={@book}
            supply={supply(@supply)}
            rate={@usd_rate}
            balance={@reading && @reading.usdg_balance}
          />
          <div class="bid-actions">
            <p class="bid-notice" role="alert" hidden={!@notice}>{@notice}</p>
            <.summary
              prepared={@shown_prepared}
              token_symbol={@token_symbol}
              chain_name={@review && @review.chain.name}
            />
            <p class="bid-form__note" hidden={BidComponent.signatures_left(@steps, @next_step) < 2}>
              Your wallet asks twice: first to let the auction use your <span class="ticker">USDG</span>, last to place the bid.
            </p>
            <p class="bid-progress__status" role="status" aria-live="polite" hidden={!@progress}>
              <TokenDisplay.marked text={@progress || ""} tickers={["USDG"]} />
            </p>
            <a
              href={@pending_hash && BidPlaced.transaction_url(:robinhood, @pending_hash)}
              target="_blank"
              rel="noopener noreferrer"
              hidden={!@pending_hash || Lab.test_chain?(@review && @review.chain.chain_id)}
            >
              View on Blockscout ↗
            </a>
            <p class="bid-notice" role="status" hidden={!@press_note}>{@press_note}</p>
            <SwapForm.wallet_step
              id={@id <> "-sender"}
              next_step={@next_step}
              steps={@steps}
              reverted={reverted(@steps)}
              signer={@review && @review.signer}
              chain_name={@review && @review.chain.name}
              mismatch={@mismatch}
              check_event="check_again"
              target={@myself}
              blocked={@blocked}
            />
          </div>
        </div>
        <section
          :if={@reading && @reading.bids != []}
          class="launch-wallet-settled"
          aria-label="Your bids"
        >
          <h3>Your bids</h3>
          <ul role="list">
            <li :for={{bid, standing} <- @rows} id={"#{@id}-bid-#{bid["bid_id"]}"}>
              <p>
                Bid <span class="figure__value">#{bid["bid_id"]}</span>
                ·
                <TokenDisplay.tokens
                  amount={bid["stock_committed_units"]}
                  unit={@reading.stock["symbol"]}
                />
                <UsdValue.usd amount={bid["stock_committed_units"]} rate={@usd_rate} />
                <Regent.Primitives.status
                  :if={standing in [:in, :sharing]}
                  tone={if standing == :in, do: "success", else: "warning"}
                >
                  {Book.standing_label(standing)}
                </Regent.Primitives.status>
                <span :if={is_nil(standing)}>· {bid_state(
                  bid,
                  (@book.ok? && @book.result) || nil,
                  @reading
                )}</span>
              </p>
              <Book.outbid_status
                :if={standing == :outbid}
                price={@book.result.clearing}
                unit={@reading.stock["symbol"]}
              />
              <.live_component
                :if={standing in [:outbid, :sharing]}
                module={BidSettlementComponent}
                chain={:robinhood}
                id={"#{@id}-early-#{bid["bid_id"]}"}
                parent_id={@id}
                early
                recheck={@book.result.block}
                auction={@auction}
                launch={@launch}
                bid={bid}
                graduated?={@reading.graduated?}
                token_symbol={@token_symbol}
                usd_rate={@usd_rate}
                current_human_id={@current_human_id}
                session_lease={@session_lease}
              />
              <Regent.Primitives.button
                :if={standing == :outbid}
                type="button"
                phx-click={JS.push("raise_bid", value: %{bid_id: bid["bid_id"]}, target: @myself)}
                variant="secondary"
              >
                Raise my bid to keep buying
              </Regent.Primitives.button>
              <Regent.Primitives.button
                :if={standing in [:in, :sharing]}
                type="button"
                phx-click={JS.push("add_to_bid", value: %{bid_id: bid["bid_id"]}, target: @myself)}
                variant="secondary"
              >
                Add to this bid
              </Regent.Primitives.button>
              <.live_component
                :if={is_nil(standing)}
                module={BidSettlementComponent}
                chain={:robinhood}
                id={"#{@id}-settle-#{bid["bid_id"]}"}
                parent_id={@id}
                ended={bidding_over?(@reading)}
                auction={@auction}
                bid={bid}
                graduated?={@reading.graduated?}
                stake_path={@stake_path}
                token_symbol={@token_symbol}
                usd_rate={@usd_rate}
                current_human_id={@current_human_id}
                session_lease={@session_lease}
              />
            </li>
          </ul>
        </section>
      </div>
    </section>
    """
  end

  defp summary(assigns) do
    ~H"""
    <dl class="bid-form__summary" aria-label="Your bid" hidden={!@prepared}>
      <%= if @prepared do %>
        <div>
          <dt>You pay</dt><dd>
            <TokenDisplay.written value={@prepared.facts.usdg_amount} unit="USDG" />
          </dd>
        </div>
        <div>
          <dt>Bid budget</dt>
          <dd>
            about
            <TokenDisplay.tokens
              amount={@prepared.facts.stock_quote}
              unit={@prepared.facts.stock_symbol}
            />
          </dd>
        </div>
        <div>
          <dt>You get</dt>
          <dd>
            <span class="ticker">{@token_symbol}</span>
            at up to
            <TokenDisplay.price
              amount={@prepared.facts.max_price}
              unit={@prepared.facts.stock_symbol}
            /> each
          </dd>
        </div>
        <div>
          <dt>Refunds in</dt><dd><span class="ticker">{@prepared.facts.stock_symbol}</span></dd>
        </div>
        <div>
          <dt>Network</dt><dd>{@chain_name}</dd>
        </div>
      <% end %>
    </dl>
    <p class="bid-form__note" hidden={!@prepared}>
      <%= if @prepared do %>
        <strong>Minimum stock received: {@prepared.facts.min_stock_out} <span class="ticker">{@prepared.facts.stock_symbol}</span></strong>.
        Slippage: {@prepared.facts.slippage_percent}%. Your USDG must buy at least this much
        stock to fund the bid, or the transaction reverts. Any part the auction does not
        spend comes back as <span class="ticker">{@prepared.facts.stock_symbol}</span>, not <span class="ticker">USDG</span>.
      <% end %>
    </p>
    <p class="bid-form__note" hidden={!(@prepared && @prepared.facts.max_price_adjusted)}>
      <%= if @prepared && @prepared.facts.max_price_adjusted do %>
        The most per token was brought down to the auction's price step below the {@prepared.facts.max_price_entered} you entered.
      <% end %>
    </p>
    """
  end

  @impl true
  def handle_event("onchain_active_wallet", params, socket),
    do:
      {:noreply, socket |> OnchainSteps.take_active(params) |> followed() |> prepare_when_ready()}

  def handle_event("bid_form_changed", params, socket) do
    form = BidForm.values(params, socket.assigns.form, max_price(socket.assigns))
    {:noreply, socket |> assign(form: form, notice: nil) |> drafted() |> prepare_when_ready()}
  end

  def handle_event("use_price", %{"price" => price}, socket),
    do: {:noreply, at_price(socket, price)}

  def handle_event("prepare_and_send", %{"form" => inputs}, socket) when is_map(inputs) do
    socket = assign(socket, form: pressed_form(socket.assigns, inputs), notice: nil)

    case prepared_now(socket) do
      {:ok, %{assigns: %{review: %{} = review} = assigns} = socket} ->
        {:reply, to_send(assigns, review), socket}

      {:error, socket} ->
        {:reply, %{}, socket}
    end
  end

  def handle_event("raise_bid", %{"bid_id" => bid_id}, socket) do
    amount = socket.assigns |> own_bid(bid_id) |> usdg_worth(usd_rate(socket.assigns))
    {:noreply, new_bid_entered(socket, %{blank() | amount: amount})}
  end

  def handle_event("add_to_bid", %{"bid_id" => bid_id}, socket) do
    limit = socket.assigns |> own_bid(bid_id) |> bid_max_price(socket.assigns.book)
    {:noreply, new_bid_entered(socket, BidForm.at_price(blank(), limit))}
  end

  def handle_event("clear_bid", _params, socket),
    do: {:noreply, socket |> assign(placed: nil, new_bid: false, form: blank()) |> withdrawn()}

  def handle_event("step_sent", params, socket), do: {:noreply, OnchainSteps.sent(socket, params)}

  def handle_event("step_failed", params, socket),
    do:
      {:noreply,
       OnchainSteps.failed(socket, params, :robinhood_bid, Lab.network_name(Lab.chain_id()))}

  def handle_event("check_again", %{"hash" => hash}, socket) when is_binary(hash),
    do: {:noreply, OnchainSteps.check_again(socket, hash)}

  def handle_event("share_opened", _params, socket),
    do: {:noreply, BidComponent.load_x(socket, __MODULE__)}

  @impl true
  def handle_async(:prepare, {:ok, {key, inputs, result}}, socket) do
    socket = assign(socket, preparing: nil)

    if key == bid_key(socket.assigns),
      do: {:noreply, reviewed(socket, key, inputs, result)},
      else: {:noreply, prepare_when_ready(socket)}
  end

  def handle_async(:prepare, {:exit, _}, socket),
    do: {:noreply, assign(socket, preparing: nil, notice: @generic)}

  def handle_async(:bids, {:ok, {wallet, read}}, %{assigns: %{wallet: wallet}} = socket) do
    case read do
      {:ok, reading} ->
        {:noreply,
         socket
         |> assign(reading: reading, reading_for: wallet, notice: nil)
         |> prepare_when_ready()
         |> told_outbid()}

      {:error, error} ->
        {:noreply, assign(socket, notice: copy(OnchainSteps.refusal(error)))}
    end
  end

  def handle_async(:bids, {:ok, _}, socket), do: {:noreply, socket}

  def handle_async(:bids, {:exit, _}, socket),
    do: {:noreply, assign(socket, notice: copy(:chain_unavailable))}

  def handle_async({:onchain_step, hash}, result, socket),
    do: {:noreply, OnchainSteps.checked(socket, hash, result, &confirmed/2, &step_reverted/2)}

  defp prepare_when_ready(%{assigns: a} = socket) do
    key = bid_key(a)

    cond do
      is_nil(key) or !is_nil(a.ended) or !is_nil(a.placed) or a.preparing -> socket
      a.prepared_for in [key, {:refused, key}] -> socket
      true -> start_prepare(socket, key)
    end
  end

  defp start_prepare(socket, key) do
    {signer, req} = request(key)
    inputs = inputs(socket.assigns)
    opts = OnchainSteps.opts(socket)

    socket
    |> assign(preparing: key)
    |> start_async(:prepare, fn -> {key, inputs, StockBidActions.prepare(req, signer, opts)} end)
  end

  defp prepared_now(%{assigns: assigns} = socket) do
    case bid_key(assigns) do
      nil ->
        {:error, assign(socket, notice: incomplete(assigns))}

      key ->
        {signer, req} = request(key)
        result = StockBidActions.prepare(req, signer, OnchainSteps.opts(socket))
        socket = reviewed(socket, key, inputs(assigns), result)
        if match?({:ok, _}, result), do: {:ok, socket}, else: {:error, socket}
    end
  end

  defp request({auction, signer, amount, max_price, slippage}),
    do:
      {signer,
       %{auction: auction, usdg_amount: amount, max_price: max_price, slippage_percent: slippage}}

  defp reviewed(socket, {auction, signer, amount, _, _} = key, inputs, {:ok, prepared}) do
    {steps, socket} =
      OnchainSteps.with_approved(socket, {auction, signer, amount}, prepared.steps)

    review = Review.new(socket.assigns.id, signer, prepared.chain, steps, inputs)

    socket
    |> assign(
      prepared: prepared,
      prepared_for: key,
      notice: nil,
      press_note: socket.assigns.carried_note,
      carried_note: nil
    )
    |> OnchainSteps.put_review(review)
    |> OnchainSteps.refresh_later()
  end

  defp reviewed(socket, key, _, {:error, error}),
    do: assign(socket, prepared_for: {:refused, key}, notice: copy(OnchainSteps.refusal(error)))

  defp rebuilt(%{assigns: %{review: review, presses: presses}} = socket, note) do
    if OnchainSteps.pending?(presses, review),
      do: OnchainSteps.refresh_later(socket),
      else: socket |> assign(prepared_for: nil, carried_note: note) |> prepare_when_ready()
  end

  defp pressed_form(assigns, inputs) do
    shown = inputs(assigns)

    BidForm.values(
      %{
        "amount" => BidComponent.text(inputs["amount"]),
        "slippage_percent" =>
          BidComponent.text(Map.get(inputs, "slippage_percent", assigns.form.slippage_percent)),
        "basis" => assigns.form.basis,
        "price" => assigns.form.price,
        "fdv" => BidComponent.text(inputs["fdv"]),
        "fdv_shown" => shown["fdv"]
      },
      assigns.form,
      max_price(assigns)
    )
  end

  defp inputs(a),
    do: BidForm.inputs(a.form, a.book, supply(a.supply), usd_rate(a), stock_symbol(a.reading), [])

  defp incomplete(%{signer: nil}), do: nil
  defp incomplete(%{form: %{amount: ""}}), do: copy(:amount_required)
  defp incomplete(_), do: copy(:max_price_required)

  defp bid_key(%{signer: signer, form: form, auction: auction} = assigns)
       when is_binary(signer) do
    with amount when amount != "" <- form.amount,
         max_price when is_binary(max_price) <- max_price(assigns),
         do: {auction, signer, amount, max_price, form.slippage_percent},
         else: (_ -> nil)
  end

  defp bid_key(_), do: nil

  defp at_price(socket, price) do
    form = BidForm.at_price(socket.assigns.form, price)
    socket |> assign(form: form, notice: nil) |> drafted() |> prepare_when_ready()
  end

  defp drafted(%{assigns: %{draft_marker: true}} = socket) do
    send(self(), {:bid_draft_price, max_price(socket.assigns)})
    socket
  end

  defp drafted(socket), do: socket

  defp max_price(a) do
    {_, factor} = BidForm.fdv_currency("USDG", stock_symbol(a.reading), usd_rate(a))
    BidForm.max_price(a.form, a.book, supply(a.supply), factor)
  end

  defp blank, do: %{BidForm.blank() | pay_with: "USDG"}
  defp supply(%AsyncResult{ok?: true, result: s}), do: s
  defp supply(_), do: nil

  defp confirmed(socket, %{name: "usdg_bid", hash: hash, review: r}),
    do:
      socket
      |> assign(placed: %{hash: hash, chain_id: r.chain.chain_id}, new_bid: false)
      |> withdrawn()
      |> read_bids()

  defp confirmed(%{assigns: %{review: %{id: id}}} = socket, %{review: %{id: id}} = entry),
    do: socket |> OnchainSteps.approval_landed(entry) |> rebuilt(nil)

  defp confirmed(socket, entry),
    do:
      if(OnchainSteps.asked_again?(socket.assigns, entry), do: rebuilt(socket, nil), else: socket)

  defp step_reverted(%{assigns: %{review: %{id: id}}} = socket, %{name: n, review: %{id: id}}),
    do: rebuilt(socket, reverted_copy(n))

  defp step_reverted(socket, _), do: socket

  defp read_bids(%{assigns: %{wallet: w, auction: a}} = socket) when is_binary(w) do
    opts = OnchainSteps.opts(socket)
    start_async(socket, :bids, fn -> {w, StockBidActions.bids(a, w, opts)} end)
  end

  defp read_bids(socket), do: socket

  defp steps(%{review: %{} = review, presses: presses} = assigns) do
    Enum.map(review.steps, fn %{step: name} ->
      label = if name == "usdg_approval", do: "Approve USDG", else: "Place bid"
      step = OnchainSteps.step(presses, review, name, label)
      if OnchainSteps.approved?(assigns, name), do: %{step | state: :done}, else: step
    end)
  end

  defp steps(_), do: []

  defp next_step(%{review: %{}}, steps),
    do: Enum.find(steps, &(&1.state in [:ready, :reverted, :other]))

  defp next_step(_, _), do: %{name: "usdg_bid", label: "Place bid"}

  defp blocked(%{review: %{}, prepared: %{blocked: :auction_not_started, start_block: s}}),
    do: "Bidding opens at block #{s}."

  defp blocked(%{review: %{}, prepared: %{blocked: :bidding_ended}}), do: "Bidding has ended."
  defp blocked(_), do: nil

  defp to_send(assigns, review) do
    case OnchainSteps.first_built(assigns, review) do
      "usdg_bid" = step -> if blocked(assigns), do: %{}, else: %{review: review, send: step}
      step -> %{review: review, send: step}
    end
  end

  defp progress_copy(steps) do
    sent = Enum.filter(steps, &(&1.state in [:sent, :stalled, :other]))

    case {List.last(sent), steps} do
      {%{state: :other}, _} ->
        "That transaction is not the one this page prepared, so it can't be followed here. Check it in your wallet activity."

      {%{state: :stalled}, _} ->
        "Robinhood Chain has not confirmed this yet. Check again, or look in your wallet activity."

      {%{name: "usdg_approval"}, _} ->
        "Approving USDG…"

      {%{name: _}, _} ->
        "Confirming your bid…"

      {nil, [%{state: :done} | _] = ss} ->
        if Enum.any?(ss, &(&1.state == :ready)), do: "USDG approved. Now place your bid."

      {nil, _} ->
        nil
    end
  end

  defp pending_hash(steps) do
    Enum.find_value(steps, fn
      %{state: s, entry: %{hash: h}, name: "usdg_bid"} when s in [:sent, :stalled] -> h
      _ -> nil
    end)
  end

  defp reverted(steps) do
    with %{name: n} <- Enum.find(steps, &(&1.state == :reverted)), do: reverted_copy(n)
  end

  defp reverted_copy("usdg_approval"), do: "That approval did not go through. Press again."

  defp reverted_copy(_),
    do:
      "That bid did not go through on Robinhood Chain, so nothing was bought. Only the network fee was spent. You can send it again."

  defp assign_book_and_supply(%{assigns: %{book: %AsyncResult{}, supply: %AsyncResult{}}} = s),
    do: s

  defp assign_book_and_supply(%{assigns: %{auction: a}} = socket) do
    socket
    |> assign_async(:book, fn ->
      with {:ok, book} <- AuctionBook.robinhood(a), do: {:ok, %{book: book}}
    end)
    |> assign_async(:supply, fn ->
      with {:ok, launch} <- Regents.Autolaunch.get_robinhood_auction(a, actor: nil),
           do: {:ok, %{supply: launch && launch.token_supply}}
    end)
  end

  defp assign_usd_prices(%{assigns: %{usd_prices: _}} = s), do: s

  defp assign_usd_prices(socket),
    do:
      UsdValue.assign_rate(socket, :usd_prices, :robinhood, fn ->
        {:ok, %{usd_prices: MarketData.prices(:robinhood)}}
      end)

  defp usd_rate(%{usd_prices: prices, reading: %{stock: %{"symbol" => s}}}),
    do: UsdValue.stock_rate(prices.result, s)

  defp usd_rate(_), do: nil
  defp stock_symbol(%{stock: %{"symbol" => s}}), do: s
  defp stock_symbol(_), do: "the auction's stock"

  defp bid_state(%{"exited_block" => b, "tokens_filled_now" => f}, _, _) when b != "0",
    do: if(f != "0", do: "Bid settled · tokens allocated", else: "Bid settled")

  defp bid_state(%{"exited_block" => "0", "max_price_q96" => p}, book, %{
         graduated?: true,
         clock: c,
         window: %{"end_block" => e}
       })
       when c >= e and not is_nil(book),
       do: p |> String.to_integer() |> AuctionBook.standing(book) |> Book.graduated_bid_status()

  defp bid_state(_, _, %{clock: c, window: %{"end_block" => e}}) when c >= e,
    do: "Bidding ended · review your return and token allocation"

  defp bid_state(%{"exited_block" => "0"}, _, _), do: "In the auction"
  defp bid_state(%{"exited_block" => b}, _, _), do: "Exited at block #{b}"
  defp bidding_over?(%{clock: c, window: %{"end_block" => e}}), do: c >= e

  defp rows(%{reading: %{bids: bids} = r, book: book, ended: ended}),
    do: Enum.map(bids, &{&1, open_standing(&1, book, r, ended)})

  defp rows(_), do: []

  defp open_standing(
         %{"exited_block" => "0", "max_price_q96" => p},
         %AsyncResult{ok?: true, result: book},
         %{clock: c, window: %{"end_block" => e}},
         nil
       )
       when c < e,
       do: p |> String.to_integer() |> AuctionBook.standing(book)

  defp open_standing(_, _, _, _), do: nil

  defp new_bid_entered(socket, form),
    do:
      socket
      |> assign(form: form, new_bid: true, placed: nil, notice: nil)
      |> prepare_when_ready()
      |> push_event("autolaunch:focus", %{to: "#{socket.assigns.id}-amount"})

  defp own_bid(%{reading: %{bids: bids}}, id), do: Enum.find(bids, &(&1["bid_id"] == id))
  defp own_bid(_, _), do: nil

  defp usdg_worth(%{"stock_committed_units" => u}, %Decimal{} = r),
    do:
      u
      |> Decimal.new(max_digits: :infinity)
      |> Decimal.mult(r)
      |> Decimal.round(2)
      |> Decimal.to_string(:normal)

  defp usdg_worth(_, _), do: ""

  defp bid_max_price(%{"max_price_q96" => p}, %AsyncResult{ok?: true, result: %{decimals: d}}),
    do:
      p
      |> String.to_integer()
      |> BidPrice.decimal(d)
      |> Decimal.new(max_digits: :infinity)
      |> Decimal.round(18, :ceiling)
      |> Decimal.to_string(:normal)
      |> String.trim_trailing("0")
      |> String.trim_trailing(".")

  defp bid_max_price(_, _), do: ""

  defp told_outbid(%{assigns: %{outbid_banner: true} = a} = socket) do
    outbid =
      with %{bids: bids} = r <- a.reading,
           %{"bid_id" => id} <-
             Enum.find(bids, &(open_standing(&1, a.book, r, a.ended) == :outbid)) do
        %{bid: "#{a.id}-bid-#{id}", graduated?: r.graduated?}
      else
        _ -> nil
      end

    if outbid != a.told_outbid, do: send(self(), {:robinhood_outbid, outbid})
    assign(socket, :told_outbid, outbid)
  end

  defp told_outbid(socket), do: socket
  defp copy(reason), do: Map.get(@copy, reason, @generic)
end
