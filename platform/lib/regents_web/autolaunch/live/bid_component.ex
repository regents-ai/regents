defmodule RegentsWeb.Autolaunch.BidComponent do
  @moduledoc false

  use RegentsWeb, :live_component

  import RegentsWeb.Autolaunch.Components.TokenLinks, only: [regent_market_links: 1]

  alias Phoenix.LiveView.{AsyncResult, JS}
  alias RegentChain.{Presses, Review}
  alias Regents.Autolaunch.{AuctionBook, BidActions, BidPrice, Lab, LabProjection}
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Robinhood.StockBidActions
  alias Regents.Autolaunch.Stocks.Lab, as: StocksLab
  alias Regents.Autolaunch.Stocks.MarketData
  alias Regents.Limits
  alias RegentsWeb.Autolaunch.Components.AuctionBook, as: Book
  alias RegentsWeb.Autolaunch.Components.{BidForm, BidPlaced, SwapForm}

  alias RegentsWeb.Autolaunch.{
    BidSettlementComponent,
    OnchainSteps,
    Paths,
    ShareCard,
    TokenDisplay,
    UsdValue
  }

  alias RegentsWeb.Live.Session

  @shared_copy %{
    authentication_required: "Sign in to bid from your wallet.",
    session_unavailable: "Sign in again to continue.",
    session_lease_required: "Sign in again to continue.",
    wrong_signer: "Your wallet changed during the press, so nothing was sent. Press again.",
    invalid_address: "Open one of your account's wallets in your wallet app, then press again.",
    invalid_slippage:
      "Enter a slippage percentage from 0 to 99.99, with at most two decimal places."
  }

  @copy %{
    base: %{
      bid_preparation_unavailable: "Bidding is not open on this auction yet.",
      chain_unavailable: "Base could not be read just now. Try again in a moment.",
      auction_currency_changed:
        "This auction's currency does not match its record. Bidding is paused here.",
      treasury_report_missing: "Bidding is not open on this auction yet.",
      treasury_security_changed:
        "Bidding is paused on this auction while its treasury is checked.",
      treasury_configuration_drift:
        "Bidding is paused on this auction while its treasury is checked.",
      amount_above_balance: "That is more than this wallet holds.",
      amount_required: "Enter an amount above zero.",
      invalid_amount: "Enter an amount with no more decimal places than the currency allows.",
      invalid_price: "Enter a maximum price above zero.",
      stock_not_admitted: "This stock token is not admitted for USDC bids right now.",
      usdc_bids_unavailable: "USDC bids are not available on this auction.",
      usdc_route_unavailable:
        "The USDC route did not return a usable estimate. Try a different amount.",
      price_below_admissible_tick:
        "Your maximum does not reach an allowed tick above the auction clearing price.",
      invalid_decimal: "Enter a maximum price above zero."
    },
    robinhood: %{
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
      stock_not_listed: "This auction's stock is not one this site lists."
    }
  }

  @generic "That did not go through. Try again in a moment."
  @told [:auction_currency_changed]

  def ended_copy(auction, force? \\ false)

  def ended_copy(%{state: :graduated, quote_token_symbol: s}, _),
    do:
      "The auction raised its minimum. Bidders can claim the tokens their bids bought and withdraw any unspent #{s}."

  def ended_copy(%{state: :failed, quote_token_symbol: s}, _),
    do:
      "The auction did not raise its minimum. Every bidder can withdraw their whole bid in #{s}."

  def ended_copy(%{state: st, minimum_reached: true, quote_token_symbol: s}, force?)
      when st == :ended or force?,
      do:
        "Bidding has ended and the auction raised its minimum. Its trading pool opens once the auction is finished. Bidders can withdraw any unspent #{s} and, once claims open, claim the tokens their bids bought."

  def ended_copy(%{state: st, quote_token_symbol: s}, force?) when st == :ended or force?,
    do:
      "Bidding has ended. If the final count stays below the minimum, every bidder can withdraw their whole bid in #{s}; if it reached the minimum, the trading pool opens once the auction is finished."

  def ended_copy(_, _), do: nil

  @impl true
  def mount(socket) do
    {:ok,
     socket
     |> Session.check_component_lease(&take_account/2)
     |> OnchainSteps.init()
     |> assign(
       chain: :base,
       wallet: nil,
       signer: nil,
       mismatch: nil,
       balances: nil,
       reading: nil,
       reading_for: nil,
       prepared: nil,
       prepared_for: nil,
       preparing: nil,
       reviews: %{},
       notice: nil,
       opens_at: nil,
       carried_note: nil,
       placed: nil,
       new_bid: false,
       told_outbid: nil,
       ended: nil,
       x_connection: nil,
       x_enabled: false
     )}
  end

  @impl true
  def update(%{recheck_onchain_step: hash}, socket), do: {:ok, OnchainSteps.recheck(socket, hash)}
  def update(%{refresh_bids: true}, socket), do: {:ok, read_wallet(socket)}
  def update(%{use_price: price}, socket), do: {:ok, at_price(socket, price)}
  def update(%{refresh_x: true}, socket), do: {:ok, load_x(socket)}

  def update(%{refresh_review: id}, socket) do
    if match?(%{id: ^id}, socket.assigns.review),
      do: {:ok, rebuilt(socket, nil)},
      else: {:ok, socket}
  end

  def update(assigns, socket) do
    chain = Map.get(assigns, :chain, socket.assigns.chain)
    seen = socket.assigns[:observed]

    socket =
      socket
      |> assign(assigns)
      |> assign(chain: chain)
      |> assign_new(:heading, fn -> "New bid" end)
      |> assign_new(:authenticated, fn -> false end)
      |> assign_new(:page, fn -> nil end)
      |> assign_new(:current_human_id, fn -> nil end)
      |> assign_new(:session_lease, fn -> nil end)
      |> assign_new(:draft_marker, fn -> false end)
      |> assign_new(:outbid_banner, fn -> false end)
      |> init_chain(chain, assigns)
      |> OnchainSteps.adopt()
      |> followed()
      |> rh_opening(seen)
      |> prepare_when_ready()
      |> told_outbid()

    {:ok, socket}
  end

  defp init_chain(socket, :robinhood, _assigns) do
    socket
    |> assign_new(:form, fn -> %{BidForm.blank() | pay_with: "USDG"} end)
    |> assign_rh_book_and_supply()
    |> assign_rh_usd_prices()
  end

  defp init_chain(socket, :base, assigns) do
    auction = assigns[:auction] || socket.assigns[:auction]

    socket
    |> assign(:usdc_bids?, usdc_bids?(auction))
    |> assign_new(:form, fn %{auction: a} -> %{BidForm.blank() | pay_with: bid_currency(a)} end)
    |> assign_base_book()
    |> assign_opening()
    |> assign_base_usd_rate()
    |> preset()
  end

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
      else: socket |> assign(wallet: wallet, balances: nil, reading: nil) |> read_wallet()
  end

  defp reviewed_for_signer(%{assigns: %{review: %{signer: s}}} = socket, s), do: socket
  defp reviewed_for_signer(%{assigns: %{review: nil}} = socket, _), do: socket
  defp reviewed_for_signer(socket, _), do: withdrawn(socket)

  defp withdrawn(socket),
    do: socket |> assign(prepared: nil, prepared_for: nil) |> put_review(nil, nil)

  @impl true
  def render(assigns) do
    rh? = assigns.chain == :robinhood
    steps = steps(assigns)
    next_step = next_step(assigns, steps)
    rate = usd_rate(assigns)
    pending = pending_hash(steps)
    progress = progress_copy(assigns.chain, steps, assigns.prepared)

    assigns =
      assign(assigns,
        rh?: rh?,
        rate: rate,
        steps: steps,
        next_step: next_step,
        progress: progress,
        pending_hash: pending,
        shown_prepared: if(assigns.prepared_for == bid_key(assigns), do: assigns.prepared),
        blocked: blocked(assigns),
        rows: if(rh?, do: rh_rows(assigns), else: []),
        title:
          if(rh?,
            do: if(assigns.ended, do: "Bidding ended", else: "New bid"),
            else: assigns.heading
          ),
        launch_rec: if(rh?, do: assigns.launch, else: assigns.auction),
        tok_sym: if(rh?, do: assigns.token_symbol, else: assigns.auction.token_symbol),
        sig_left: signatures_left(steps, next_step)
      )

    ~H"""
    <section id={@id} class="bid-panel" phx-hook="OnchainSteps">
      <BidForm.title id={@id} title={@title}>
        <:help :if={!@ended}>
          <p :if={!@rh?}>
            Bid <span :if={@usdc_bids?}><span class="ticker">USDC</span> or</span>
            <span class="ticker">{@auction.quote_token_symbol}</span> for this launch.
            Your max budget is the most you'll spend. Your max FDV is the most the whole token
            supply may be worth while your bid keeps buying.
          </p>
          <p :if={@rh?}>
            Bid with <span class="ticker">USDG</span>. It is converted into the auction's stock inside the bid, and any
            unspent part comes straight back.
          </p>
          <p :if={@rh?}>
            Your max budget is the most you'll spend. Your max FDV is the most the whole token
            supply may be worth while your bid keeps buying.
          </p>
          <p>Your wallet confirms every step.</p>
        </:help>
      </BidForm.title>
      <.regent_market_links :if={!@rh? && @auction.kind == :agent} />
      <p :if={@ended} class="bid-ended">
        <TokenDisplay.marked text={@ended} tickers={[@tok_sym, stock_symbol(@reading)]} />
      </p>
      <p
        :if={@rh?}
        class="launch-wallet-notice"
        role="status"
        hidden={!(@notice && (@ended || @placed))}
      >
        {@notice}
      </p>
      <p :if={!@authenticated} class="bid-empty">
        <Regent.Primitives.button type="button" data-account-target="sign-in">
          {if @ended, do: "Sign in to see your bids", else: "Sign in to bid"}
        </Regent.Primitives.button>
      </p>
      <div class="bid-body" hidden={!(@authenticated && @wallet)}>
        <p :if={@rh? && @ended && @reading && @reading.bids == []} class="bid-empty">
          This wallet placed no bids on this auction.
        </p>
        <section id={"#{@id}-placed"} class="bid-progress" aria-label="Bid placed" hidden={!@placed}>
          <%= if @placed do %>
            <BidPlaced.bid_placed
              id={"#{@id}-placed"}
              target={@myself}
              token_symbol={@tok_sym}
              chain={@chain}
              hash={@placed.hash}
              test_chain={test_chain?(@chain, @placed.chain_id)}
              auction_path={Paths.auction(@launch_rec)}
              auction_url={Paths.auction_url(@launch_rec)}
              share_image={ShareCard.auction_image_url(@launch_rec, DateTime.utc_now())}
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
        <p :if={@rh?} class="bid-form__note" hidden={!(@new_bid && !@ended && !@placed)}>
          This places a new bid with new money. Your first bid stays as it is.
        </p>
        <div class="bid-entry" hidden={!!(@ended || @placed)}>
          <BidForm.bid_form
            id={@id}
            target={@myself}
            form={@form}
            amount_unit={if @rh?, do: "USDG", else: @form.pay_with}
            pay_with={if @rh?, do: [], else: pay_with(@auction, @usdc_bids?)}
            price_unit={if @rh?, do: stock_symbol(@reading), else: @auction.quote_token_symbol}
            token_symbol={@tok_sym}
            book={@book}
            supply={if @rh?, do: supply(@supply), else: @auction.token_supply}
            rate={@rate}
            balance={
              if @rh?,
                do: @reading && @reading.usdg_balance,
                else: is_map(@balances) && @balances[@form.pay_with]
            }
          />
          <div class="bid-actions">
            <p :if={!@rh?} class="bid-form__note" role="status" hidden={@balances != :unread}>
              Your balance can't be read right now.
            </p>
            <p
              id={if !@rh?, do: "#{@id}-notice"}
              class="bid-notice"
              role="alert"
              phx-hook={if !@rh?, do: "MotionRefusal"}
              data-refused={!@rh?}
              hidden={!@notice}
            >
              {@notice}
            </p>
            <.summary
              chain={@chain}
              prepared={@shown_prepared}
              token_symbol={@tok_sym}
              rate={@rate}
              chain_name={@review && @review.chain.name}
            />
            <p class="bid-form__note" hidden={@sig_left < 2}>
              Your wallet asks {times(@sig_left)}: first to let the auction use your <span class="ticker">{if @rh?, do: "USDG", else: approval_currency(@prepared)}</span>, last to place the bid.
            </p>
            <p class="bid-progress__status" role="status" aria-live="polite" hidden={!@progress}>
              <TokenDisplay.marked text={@progress || ""} tickers={tickers(@chain, @prepared)} />
            </p>
            <a
              href={@pending_hash && BidPlaced.transaction_url(@chain, @pending_hash)}
              target="_blank"
              rel="noopener noreferrer"
              hidden={!@pending_hash || test_chain?(@chain, @review && @review.chain.chain_id)}
            >
              View on {if @rh?, do: "Blockscout", else: "Basescan"} ↗
            </a>
            <p class="bid-notice" role="status" hidden={!@press_note}>{@press_note}</p>
            <Regent.Primitives.button
              :if={@opens_at}
              id={"#{@id}-opens"}
              type="button"
              class="token-swap__submit bid-opens"
              disabled
              phx-hook=".OpensIn"
              data-opens-at={DateTime.to_unix(@opens_at, :millisecond)}
            >
              {opens_in(DateTime.diff(@opens_at, DateTime.utc_now(), :millisecond))}
            </Regent.Primitives.button>
            <SwapForm.wallet_step
              :if={!@opens_at}
              id={@id <> "-sender"}
              next_step={@next_step}
              steps={@steps}
              reverted={reverted(@chain, @steps)}
              signer={@review && @review.signer}
              chain_name={@review && @review.chain.name}
              mismatch={@mismatch}
              blocked={@blocked}
              check_event="check_again"
              target={@myself}
            />
          </div>
        </div>
        <.rh_bids
          :if={@rh? && @reading && @reading.bids != []}
          id={@id}
          rows={@rows}
          reading={@reading}
          book={@book}
          auction={@auction}
          launch={@launch}
          token_symbol={@tok_sym}
          stake_path={@stake_path}
          rate={@rate}
          current_human_id={@current_human_id}
          session_lease={@session_lease}
          target={@myself}
        />
      </div>
      <script :type={Phoenix.LiveView.ColocatedHook} name=".OpensIn">
        const pad = (v) => String(v).padStart(2, "0")
        const words = (left) => {
          const s = Math.max(Math.ceil(left / 1000), 0)
          const h = Math.floor(s / 3600)
          const c = `${pad(Math.floor((s % 3600) / 60))}:${pad(s % 60)}`
          return h > 0 ? `Opens in ${h}:${c}` : `Opens in ${c}`
        }
        export default {
          mounted() { this.asked = 0; this.tick(); this.timer = setInterval(() => this.tick(), 1000) },
          updated() { this.tick() },
          destroyed() { clearInterval(this.timer) },
          tick() {
            const left = Number(this.el.dataset.opensAt) - Date.now()
            const text = words(left)
            if (this.el.textContent !== text) this.el.textContent = text
            if (left <= 0 && Date.now() - this.asked >= 2000) {
              this.asked = Date.now()
              this.pushEventTo(this.el, "opening_due", {})
            }
          }
        }
      </script>
    </section>
    """
  end

  defp rh_bids(assigns) do
    ~H"""
    <section class="launch-wallet-settled" aria-label="Your bids">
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
            <UsdValue.usd amount={bid["stock_committed_units"]} rate={@rate} />
            <Regent.Primitives.status
              :if={standing in [:in, :sharing]}
              tone={if standing == :in, do: "success", else: "warning"}
            >
              {Book.standing_label(standing)}
            </Regent.Primitives.status>
            <span :if={is_nil(standing)}>
              · {bid_state(bid, (@book.ok? && @book.result) || nil, @reading)}
            </span>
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
            usd_rate={@rate}
            current_human_id={@current_human_id}
            session_lease={@session_lease}
          />
          <Regent.Primitives.button
            :if={standing == :outbid}
            type="button"
            phx-click={JS.push("raise_bid", value: %{bid_id: bid["bid_id"]}, target: @target)}
            variant="secondary"
          >
            Raise my bid to keep buying
          </Regent.Primitives.button>
          <Regent.Primitives.button
            :if={standing in [:in, :sharing]}
            type="button"
            phx-click={JS.push("add_to_bid", value: %{bid_id: bid["bid_id"]}, target: @target)}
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
            usd_rate={@rate}
            current_human_id={@current_human_id}
            session_lease={@session_lease}
          />
        </li>
      </ul>
    </section>
    """
  end

  defp summary(%{chain: :robinhood} = assigns) do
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

  defp summary(assigns) do
    ~H"""
    <dl class="bid-form__summary" aria-label="Your bid" hidden={!@prepared}>
      <%= if @prepared do %>
        <div>
          <dt>You pay</dt>
          <dd>
            <TokenDisplay.written value={@prepared.facts.pay} unit={@prepared.facts.pay_symbol} />
            <UsdValue.usd
              :if={@prepared.facts.pay_symbol == @prepared.facts.currency_symbol}
              amount={@prepared.facts.pay}
              rate={@rate}
            />
          </dd>
        </div>
        <div>
          <dt>You get</dt>
          <dd>
            <span class="ticker">{@prepared.facts.token_symbol}</span>
            at up to
            <TokenDisplay.price
              amount={@prepared.facts.max_price}
              unit={@prepared.facts.currency_symbol}
            /> each
          </dd>
        </div>
        <div>
          <dt>Network</dt><dd>{@chain_name}</dd>
        </div>
      <% end %>
    </dl>
    <p class="bid-form__note" hidden={!(@prepared && @prepared.facts.min_stock_out)}>
      <%= if @prepared && @prepared.facts.min_stock_out do %>
        <strong>Minimum stock received: {@prepared.facts.min_stock_out} <span class="ticker">{@prepared.facts.currency_symbol}</span></strong>.
        Slippage: {@prepared.facts.slippage_percent}%. Your USDC must buy at least this much
        stock to fund the bid, or the transaction reverts.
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

  def handle_event("prepare_and_send", %{"form" => inputs}, socket) when is_map(inputs) do
    socket = assign(socket, form: pressed_form(socket.assigns, inputs), notice: nil)

    case prepared_now(socket) do
      {:ok, %{assigns: %{review: %{} = review} = assigns} = socket} ->
        {:reply, to_send(assigns, review), socket}

      {:error, socket} ->
        {:reply, %{}, socket}
    end
  end

  def handle_event("use_price", %{"price" => price}, socket),
    do: {:noreply, at_price(socket, price)}

  def handle_event("raise_bid", %{"bid_id" => bid_id}, socket) do
    amount = socket.assigns |> own_bid(bid_id) |> usdg_worth(usd_rate(socket.assigns))
    {:noreply, new_bid_entered(socket, %{%{BidForm.blank() | pay_with: "USDG"} | amount: amount})}
  end

  def handle_event("add_to_bid", %{"bid_id" => bid_id}, socket) do
    limit = socket.assigns |> own_bid(bid_id) |> bid_max_price(socket.assigns.book)

    {:noreply,
     new_bid_entered(socket, BidForm.at_price(%{BidForm.blank() | pay_with: "USDG"}, limit))}
  end

  def handle_event("clear_bid", _, socket) do
    pay = if socket.assigns.chain == :robinhood, do: "USDG", else: socket.assigns.form.pay_with

    socket =
      socket
      |> assign(placed: nil, new_bid: false, form: %{BidForm.blank() | pay_with: pay})
      |> withdrawn()

    {:noreply, if(socket.assigns.chain == :base, do: read_wallet(socket), else: socket)}
  end

  def handle_event("step_sent", params, socket), do: {:noreply, OnchainSteps.sent(socket, params)}

  def handle_event("step_failed", params, socket) do
    {flow, net} =
      if socket.assigns.chain == :robinhood,
        do: {:robinhood_bid, RobinhoodLab.network_name(RobinhoodLab.chain_id())},
        else: {:bid, "Base"}

    {:noreply, OnchainSteps.failed(socket, params, flow, net)}
  end

  def handle_event("check_again", %{"hash" => hash}, socket) when is_binary(hash),
    do: {:noreply, OnchainSteps.check_again(socket, hash)}

  def handle_event("opening_due", _, socket), do: {:noreply, read_opening(socket)}
  def handle_event("share_opened", _, socket), do: {:noreply, load_x(socket)}

  @impl true
  def handle_async(:prepare, {:ok, {key, inputs, result}}, socket) do
    socket = assign(socket, preparing: nil)

    if key == bid_key(socket.assigns) and is_nil(socket.assigns.opens_at),
      do: {:noreply, reviewed(socket, key, inputs, result)},
      else: {:noreply, prepare_when_ready(socket)}
  end

  def handle_async(:prepare, {:exit, _}, socket),
    do: {:noreply, assign(socket, preparing: nil, notice: @generic)}

  def handle_async(:opening, {:ok, {:ok, opens_at}}, socket),
    do:
      {:noreply,
       socket
       |> assign(opens_at: opens_at, prepared_for: nil, notice: nil)
       |> prepare_when_ready()}

  def handle_async(:opening, _, socket), do: {:noreply, socket}

  def handle_async(:balance, {:ok, {wallet, read}}, %{assigns: %{wallet: wallet}} = socket) do
    case {read, socket.assigns.balances} do
      {{:ok, %{balances: balances}}, _} ->
        {:noreply, assign(socket, balances: balances)}

      {{:error, _}, shown} when is_map(shown) ->
        {:noreply, socket}

      {{:error, error}, _} ->
        reason = OnchainSteps.refusal(error)
        notice = if reason in @told, do: copy(:base, reason), else: socket.assigns.notice
        {:noreply, assign(socket, balances: :unread, notice: notice)}
    end
  end

  def handle_async(:balance, {:ok, _}, socket), do: {:noreply, socket}

  def handle_async(:balance, {:exit, _}, socket),
    do:
      {:noreply,
       if(is_map(socket.assigns.balances), do: socket, else: assign(socket, balances: :unread))}

  def handle_async(:bids, {:ok, {wallet, read}}, %{assigns: %{wallet: wallet}} = socket) do
    case read do
      {:ok, reading} ->
        {:noreply,
         socket
         |> assign(reading: reading, reading_for: wallet, notice: nil)
         |> prepare_when_ready()
         |> told_outbid()}

      {:error, error} ->
        {:noreply, assign(socket, notice: copy(:robinhood, OnchainSteps.refusal(error)))}
    end
  end

  def handle_async(:bids, {:ok, _}, socket), do: {:noreply, socket}

  def handle_async(:bids, {:exit, _}, socket),
    do: {:noreply, assign(socket, notice: copy(:robinhood, :chain_unavailable))}

  def handle_async({:onchain_step, hash}, result, socket),
    do: {:noreply, OnchainSteps.checked(socket, hash, result, &confirmed/2, &step_reverted/2)}

  def handle_async({:result, hash}, result, socket),
    do: {:noreply, placed(socket, hash, OnchainSteps.receipt_logs(result))}

  defp prepare_when_ready(%{assigns: a} = socket) do
    key = bid_key(a)

    cond do
      is_nil(key) or a.ended or a.placed or a.opens_at or a.preparing -> socket
      a.prepared_for in [key, {:refused, key}] -> socket
      true -> start_prepare(socket, key)
    end
  end

  defp start_prepare(socket, key) do
    chain = socket.assigns.chain
    inputs = inputs(socket.assigns)
    opts = OnchainSteps.opts(socket)

    socket
    |> assign(preparing: key)
    |> start_async(:prepare, fn -> {key, inputs, call_prepare(chain, key, opts)} end)
  end

  defp prepared_now(%{assigns: a} = socket) do
    case bid_key(a) do
      nil ->
        {:error, assign(socket, notice: incomplete(a))}

      key ->
        result = call_prepare(a.chain, key, OnchainSteps.opts(socket))
        socket = reviewed(socket, key, inputs(a), result)
        if match?({:ok, _}, result), do: {:ok, socket}, else: {:error, socket}
    end
  end

  defp call_prepare(:robinhood, {auction, signer, amount, max_price, slippage}, opts),
    do:
      StockBidActions.prepare(
        %{
          auction: auction,
          usdg_amount: amount,
          max_price: max_price,
          slippage_percent: slippage
        },
        signer,
        opts
      )

  defp call_prepare(:base, {id, signer, pay_with, amount, max_price, slippage}, opts),
    do:
      BidActions.prepare(
        %{
          auction_id: id,
          pay_with: pay_with,
          amount: amount,
          max_price: max_price,
          slippage_percent: slippage
        },
        signer,
        opts
      )

  defp reviewed(socket, key, inputs, {:ok, prepared}) do
    approval_key =
      case key do
        {a, s, amt, _, _} -> {a, s, amt}
        {id, s, pay, amt, _, _} -> {id, s, pay, amt}
      end

    {steps, socket} = OnchainSteps.with_approved(socket, approval_key, prepared.steps)
    review = Review.new(socket.assigns.id, socket.assigns.signer, prepared.chain, steps, inputs)

    socket
    |> assign(
      prepared_for: key,
      notice: nil,
      press_note: socket.assigns.carried_note,
      carried_note: nil
    )
    |> put_review(review, prepared)
    |> OnchainSteps.refresh_later()
  end

  defp reviewed(socket, key, _, {:error, error}),
    do:
      assign(socket,
        prepared_for: {:refused, key},
        notice: copy(socket.assigns.chain, OnchainSteps.refusal(error))
      )

  defp to_send(assigns, review) do
    case OnchainSteps.first_built(assigns, review) do
      step when step in ["bid", "usdc_bid"] ->
        if blocked(assigns), do: %{}, else: %{review: review, send: step}

      step ->
        %{review: review, send: step}
    end
  end

  defp put_review(socket, review, prepared) do
    socket = socket |> assign(prepared: prepared) |> OnchainSteps.put_review(review)

    if socket.assigns.chain == :base do
      followed =
        for %{review: %{id: id}} <- Presses.shown(socket.assigns.presses),
            into: MapSet.new(),
            do: id

      reviews =
        socket.assigns.reviews
        |> Map.filter(fn {id, _} -> MapSet.member?(followed, id) end)
        |> then(&if(review, do: Map.put(&1, review.id, prepared), else: &1))

      assign(socket, reviews: reviews)
    else
      socket
    end
  end

  defp rebuilt(%{assigns: %{review: review, presses: presses}} = socket, note) do
    if OnchainSteps.pending?(presses, review),
      do: OnchainSteps.refresh_later(socket),
      else: socket |> assign(prepared_for: nil, carried_note: note) |> prepare_when_ready()
  end

  defp pressed_form(assigns, inputs) do
    shown = inputs(assigns)

    base = %{
      "amount" => text(inputs["amount"]),
      "slippage_percent" =>
        text(Map.get(inputs, "slippage_percent", assigns.form.slippage_percent)),
      "basis" => assigns.form.basis,
      "price" => assigns.form.price,
      "fdv" => text(inputs["fdv"]),
      "fdv_shown" => shown["fdv"]
    }

    vals =
      if assigns.chain == :base,
        do: Map.put(base, "pay_with", inputs["pay_with"] || assigns.form.pay_with),
        else: base

    BidForm.values(vals, assigns.form, max_price(assigns))
  end

  defp text(v) when is_binary(v), do: String.slice(v, 0, 256)
  defp text(_), do: ""

  defp signatures_left(_, nil), do: 0

  defp signatures_left(steps, %{name: name}),
    do: steps |> Enum.drop_while(&(&1.name != name)) |> length()

  defp load_x(socket) do
    actor = OnchainSteps.actor(socket)
    if actor, do: send(self(), {:watch_linked_identities, __MODULE__, socket.assigns.id})
    assign(socket, x_connection: BidPlaced.x_account(actor), x_enabled: not Regents.read_only?())
  end

  defp inputs(%{chain: :robinhood} = a),
    do: BidForm.inputs(a.form, a.book, supply(a.supply), usd_rate(a), stock_symbol(a.reading), [])

  defp inputs(%{form: form, auction: a} = assigns),
    do:
      BidForm.inputs(
        form,
        assigns.book,
        a.token_supply,
        assigns.usd_rate.result,
        a.quote_token_symbol,
        pay_with(a, assigns.usdc_bids?)
      )

  defp incomplete(%{signer: nil}), do: nil
  defp incomplete(%{chain: c, form: %{amount: ""}}), do: copy(c, :amount_required)
  defp incomplete(%{chain: :robinhood}), do: copy(:robinhood, :max_price_required)
  defp incomplete(_), do: copy(:base, :invalid_price)

  defp bid_key(%{chain: chain, signer: signer, form: form, auction: auction} = assigns)
       when is_binary(signer) do
    with amount when amount != "" <- form.amount,
         max_price when is_binary(max_price) <- max_price(assigns) do
      if chain == :robinhood,
        do: {auction, signer, amount, max_price, form.slippage_percent},
        else: {auction.id, signer, form.pay_with, amount, max_price, form.slippage_percent}
    else
      _ -> nil
    end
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

  defp max_price(%{chain: :robinhood} = a) do
    {_, factor} = BidForm.fdv_currency("USDG", stock_symbol(a.reading), usd_rate(a))
    BidForm.max_price(a.form, a.book, supply(a.supply), factor)
  end

  defp max_price(%{form: form, auction: a} = assigns) do
    {_, factor} =
      BidForm.fdv_currency(form.pay_with, a.quote_token_symbol, assigns.usd_rate.result)

    BidForm.max_price(form, assigns.book, a.token_supply, factor)
  end

  defp confirmed(%{assigns: %{chain: :robinhood}} = socket, %{
         name: "usdg_bid",
         hash: hash,
         review: r
       }),
       do:
         socket
         |> assign(placed: %{hash: hash, chain_id: r.chain.chain_id}, new_bid: false)
         |> withdrawn()
         |> read_wallet()

  defp confirmed(socket, %{name: n} = entry) when n in ["bid", "usdc_bid"],
    do: OnchainSteps.read_receipt(socket, entry)

  defp confirmed(%{assigns: %{review: %{id: id}}} = socket, %{review: %{id: id}} = entry),
    do: socket |> OnchainSteps.approval_landed(entry) |> rebuilt(nil)

  defp confirmed(socket, entry),
    do:
      if(OnchainSteps.asked_again?(socket.assigns, entry), do: rebuilt(socket, nil), else: socket)

  defp step_reverted(%{assigns: %{review: %{id: id}, chain: c}} = socket, %{
         name: n,
         review: %{id: id}
       }),
       do: rebuilt(socket, reverted_copy(c, n))

  defp step_reverted(socket, _), do: socket

  defp placed(socket, hash, logs) do
    with %{name: name, review: %{id: id, chain: chain}} <-
           Enum.find(Presses.shown(socket.assigns.presses), &(&1.hash == hash)),
         %{context: ctx} <- Map.get(socket.assigns.reviews, id) do
      result = logs && BidActions.result(ctx, name, logs)
      if result, do: LabProjection.project_bid(ctx, result)

      socket
      |> assign(placed: %{hash: hash, chain_id: chain.chain_id}, notice: nil)
      |> withdrawn()
      |> read_wallet()
    else
      _ -> socket
    end
  end

  defp read_wallet(%{assigns: %{chain: :robinhood, wallet: w, auction: a}} = socket)
       when is_binary(w) do
    opts = OnchainSteps.opts(socket)
    start_async(socket, :bids, fn -> {w, StockBidActions.bids(a, w, opts)} end)
  end

  defp read_wallet(%{assigns: %{chain: :base, wallet: w, auction: a}} = socket)
       when is_binary(w) do
    opts = OnchainSteps.opts(socket)

    case Limits.spend(:wallet_read, {:human, socket.assigns.current_human_id}) do
      :ok ->
        start_async(socket, :balance, fn ->
          {w, Regents.Autolaunch.bid_position(a.id, w, opts)}
        end)

      :limited ->
        assign(socket, balances: socket.assigns.balances || :unread)
    end
  end

  defp read_wallet(socket), do: socket

  defp steps(%{review: %{} = review, prepared: prepared, presses: presses} = assigns) do
    Enum.map(review.steps, fn %{step: name} ->
      step = OnchainSteps.step(presses, review, name, step_label(name, prepared))
      if OnchainSteps.approved?(assigns, name), do: %{step | state: :done}, else: step
    end)
  end

  defp steps(_), do: []

  defp next_step(%{review: %{}}, steps),
    do: Enum.find(steps, &(&1.state in [:ready, :reverted, :other]))

  defp next_step(%{chain: :robinhood}, _), do: %{name: "usdg_bid", label: "Place bid"}
  defp next_step(_, _), do: %{name: "bid", label: "Place bid"}

  defp step_label("usdg_approval", _), do: "Approve USDG"
  defp step_label("usdc_approval", _), do: "Approve USDC"
  defp step_label("token_approval", p), do: "Approve #{p.facts.currency_symbol}"
  defp step_label("permit2_approval", p), do: "Allow #{p.facts.currency_symbol} for this bid"
  defp step_label(_, _), do: "Place bid"

  defp blocked(%{review: %{}, prepared: %{blocked: :auction_not_started, start_block: s}}),
    do: "Bidding opens at block #{s}."

  defp blocked(%{review: %{}, prepared: %{blocked: :bidding_ended}}), do: "Bidding has ended."
  defp blocked(_), do: nil

  defp approval?(n),
    do: n in ["token_approval", "permit2_approval", "usdc_approval", "usdg_approval"]

  defp approval_currency(%{facts: %{pay_symbol: s}}), do: s
  defp approval_currency(_), do: nil
  defp times(2), do: "twice"
  defp times(n), do: "#{n} times"

  defp progress_copy(chain, steps, prepared) do
    {net, cur} = progress_context(chain, prepared)
    sent = Enum.filter(steps, &(&1.state in [:sent, :stalled, :other]))

    case {List.last(sent), steps} do
      {%{state: :other}, _} ->
        "That transaction is not the one this page prepared, so it can't be followed here. Check it in your wallet activity."

      {%{state: :stalled}, _} ->
        "#{net} has not confirmed this yet. Check again, or look in your wallet activity."

      {%{name: n}, _} ->
        if approval?(n), do: "Approving #{cur}…", else: "Confirming your bid…"

      {nil, [%{state: :done} | _] = ss} ->
        if Enum.any?(ss, &(&1.state == :ready)), do: "#{cur} approved. Now place your bid."

      _ ->
        nil
    end
  end

  defp progress_context(:robinhood, _), do: {"Robinhood Chain", "USDG"}
  defp progress_context(:base, prepared), do: {"Base", approval_currency(prepared)}

  defp pending_hash(steps) do
    Enum.find_value(steps, fn
      %{state: s, entry: %{hash: h}, name: n} when s in [:sent, :stalled] ->
        if not approval?(n), do: h

      _ ->
        nil
    end)
  end

  defp reverted(chain, steps) do
    with %{name: n} <- Enum.find(steps, &(&1.state == :reverted)), do: reverted_copy(chain, n)
  end

  defp reverted_copy(chain, name) do
    if approval?(name) do
      "That approval did not go through. Press again."
    else
      net = if chain == :robinhood, do: "Robinhood Chain", else: "Base"

      "That bid did not go through on #{net}, so nothing was bought. Only the network fee was spent. You can send it again."
    end
  end

  defp tickers(:robinhood, _), do: ["USDG"]
  defp tickers(:base, %{facts: facts}), do: ["USDC", facts.currency_symbol]
  defp tickers(:base, _), do: ["USDC"]

  defp test_chain?(:robinhood, id), do: RobinhoodLab.test_chain?(id)
  defp test_chain?(:base, id), do: Lab.test_chain?(id)

  defp bid_currency(a), do: if(usdc_bids?(a), do: "USDC", else: a.quote_token_symbol)
  defp usdc_bids?(%{kind: :stocks}), do: StocksLab.configured?()
  defp usdc_bids?(_), do: false
  defp pay_with(a, true), do: ["USDC", a.quote_token_symbol]
  defp pay_with(_, false), do: []
  defp supply(%AsyncResult{ok?: true, result: s}), do: s
  defp supply(_), do: nil

  defp assign_base_book(%{assigns: %{book: %AsyncResult{}}} = s), do: s

  defp assign_base_book(%{assigns: %{auction: a}} = s),
    do:
      assign_async(s, :book, fn ->
        with {:ok, book} <- AuctionBook.base(a), do: {:ok, %{book: book}}
      end)

  defp assign_rh_book_and_supply(%{assigns: %{book: %AsyncResult{}, supply: %AsyncResult{}}} = s),
    do: s

  defp assign_rh_book_and_supply(%{assigns: %{auction: a}} = s) do
    s
    |> assign_async(:book, fn ->
      with {:ok, book} <- AuctionBook.robinhood(a), do: {:ok, %{book: book}}
    end)
    |> assign_async(:supply, fn ->
      with {:ok, l} <- Regents.Autolaunch.get_robinhood_auction(a, actor: nil),
           do: {:ok, %{supply: l && l.token_supply}}
    end)
  end

  defp assign_opening(%{assigns: %{auction: %{id: id}, opening_for: id}} = s), do: s

  defp assign_opening(%{assigns: %{auction: %{state: :created} = a}} = s),
    do: s |> assign(:opening_for, a.id) |> read_opening()

  defp assign_opening(%{assigns: %{auction: a}} = s),
    do: assign(s, opening_for: a.id, opens_at: nil)

  defp read_opening(%{assigns: %{auction: a}} = s),
    do: start_async(s, :opening, fn -> AuctionBook.opening(a) end)

  defp rh_opening(%{assigns: %{chain: :robinhood, observed: seen}} = s, seen), do: s

  defp rh_opening(
         %{assigns: %{chain: :robinhood, prepared: %{blocked: :auction_not_started}} = a} = s,
         _
       ) do
    key = bid_key(a)

    if a.prepared_for == key and is_nil(a.preparing) and
         not OnchainSteps.pending?(a.presses, a.review),
       do: start_prepare(s, key),
       else: rebuilt(s, nil)
  end

  defp rh_opening(s, _), do: s

  defp opens_in(left) do
    s = max(div(left + 999, 1000), 0)
    clock = "#{pad(div(rem(s, 3600), 60))}:#{pad(rem(s, 60))}"
    if div(s, 3600) == 0, do: "Opens in #{clock}", else: "Opens in #{div(s, 3600)}:#{clock}"
  end

  defp pad(v), do: v |> Integer.to_string() |> String.pad_leading(2, "0")

  defp preset(%{assigns: %{form: form} = a} = s) when not is_map_key(a, :preset_entered?) do
    form = if is_binary(a[:preset_amount]), do: %{form | amount: a[:preset_amount]}, else: form

    form =
      if is_binary(a[:preset_limit]), do: BidForm.at_price(form, a[:preset_limit]), else: form

    assign(s, form: form, preset_entered?: true)
  end

  defp preset(s), do: s

  defp assign_base_usd_rate(%{assigns: %{auction: %{id: id}, usd_rate_for: id}} = s), do: s

  defp assign_base_usd_rate(%{assigns: %{auction: a}} = s),
    do:
      s
      |> assign(:usd_rate_for, a.id)
      |> UsdValue.assign_rate(:usd_rate, :base, fn -> {:ok, %{usd_rate: UsdValue.rate(a)}} end)

  defp assign_rh_usd_prices(%{assigns: %{usd_prices: _}} = s), do: s

  defp assign_rh_usd_prices(s),
    do:
      UsdValue.assign_rate(s, :usd_prices, :robinhood, fn ->
        {:ok, %{usd_prices: MarketData.prices(:robinhood)}}
      end)

  defp usd_rate(%{chain: :robinhood, usd_prices: prices, reading: %{stock: %{"symbol" => s}}}),
    do: UsdValue.stock_rate(prices.result, s)

  defp usd_rate(%{chain: :base, usd_rate: r}), do: r.result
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

  defp rh_rows(%{reading: %{bids: bids} = r, book: book, ended: ended}),
    do: Enum.map(bids, &{&1, open_standing(&1, book, r, ended)})

  defp rh_rows(_), do: []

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

  defp told_outbid(%{assigns: %{chain: :robinhood, outbid_banner: true} = a} = socket) do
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

  defp copy(:base, :chain_unavailable) do
    if Lab.test_chain?(),
      do: "The Base fork could not be read just now. Check that it is still running.",
      else: @copy.base.chain_unavailable
  end

  defp copy(chain, reason),
    do: Map.get(@copy[chain], reason) || Map.get(@shared_copy, reason, @generic)
end
