defmodule RegentsWeb.Autolaunch.BidComponent do
  @moduledoc false
  use RegentsWeb, :live_component
  import RegentsWeb.Autolaunch.Components.AutolaunchHelpers, only: [regent_market_links: 1]
  alias Phoenix.LiveView.{AsyncResult, JS}
  alias RegentChain.Review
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

  @shared_copy %{
    authentication_required: "Sign in to bid from your wallet.",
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
    OnchainSteps.mount(socket, &take_account/2,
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
    )
  end

  @impl true
  def update(%{recheck_onchain_step: h}, s), do: {:ok, OnchainSteps.recheck(s, h)}
  def update(%{refresh_bids: true}, s), do: {:ok, read_wallet(s)}
  def update(%{use_price: price}, s), do: {:ok, at_price(s, price)}
  def update(%{refresh_x: true}, s), do: {:ok, load_x(s)}

  def update(%{refresh_review: id}, %{assigns: %{review: %{id: id}}} = s),
    do: {:ok, rebuilt(s, nil)}

  def update(%{refresh_review: _}, s), do: {:ok, s}

  def update(assigns, socket) do
    chain = Map.get(assigns, :chain, socket.assigns.chain)
    seen = socket.assigns[:observed]

    {:ok,
     socket
     |> assign(assigns)
     |> assign(chain: chain)
     |> OnchainSteps.defaults(
       heading: "New bid",
       authenticated: false,
       page: nil,
       current_human_id: nil,
       session_lease: nil,
       draft_marker: false,
       outbid_banner: false
     )
     |> init_chain(chain, assigns)
     |> OnchainSteps.adopt()
     |> followed()
     |> rh_opening(seen)
     |> prepare_when_ready()
     |> told_outbid()}
  end

  defp init_chain(s, :robinhood, _),
    do:
      s
      |> assign_new(:form, fn -> %{BidForm.blank() | pay_with: "USDG"} end)
      |> assign_rh_book_and_supply()
      |> assign_rh_usd_prices()

  defp init_chain(s, :base, assigns) do
    a = assigns[:auction] || s.assigns[:auction]

    s
    |> assign(:usdc_bids?, usdc_bids?(a))
    |> assign_new(:form, fn %{auction: a} -> %{BidForm.blank() | pay_with: bid_currency(a)} end)
    |> assign_base_book()
    |> assign_opening()
    |> assign_base_usd_rate()
    |> preset()
  end

  defp take_account(s, acct),
    do: OnchainSteps.take_account(s, acct, &(&1 |> followed() |> prepare_when_ready()))

  defp followed(s),
    do:
      OnchainSteps.follow_wallet(
        s,
        &withdrawn/1,
        &(&1 |> assign(wallet: &2, balances: nil, reading: nil) |> read_wallet())
      )

  defp withdrawn(s),
    do:
      s
      |> assign(prepared_for: nil)
      |> OnchainSteps.track_review(nil, nil, s.assigns.chain == :base)

  @impl true
  def render(assigns) do
    rh? = assigns.chain == :robinhood
    steps = steps(assigns)
    next_step = next_step(assigns, steps)
    rate = usd_rate(assigns)

    assigns =
      assign(assigns,
        rh?: rh?,
        rate: rate,
        steps: steps,
        next_step: next_step,
        progress: progress_copy(assigns.chain, steps, assigns.prepared),
        pending_hash: pending_hash(steps),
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
            Bid with <span class="ticker">USDG</span>. It is converted into the auction's stock inside the bid, and any unspent part comes straight back.
          </p>
          <p :if={@rh?}>
            Your max budget is the most you'll spend. Your max FDV is the most the whole token supply may be worth while your bid keeps buying.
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
        <SwapForm.sign_in_button
          class=""
          label={if @ended, do: "Sign in to see your bids", else: "Sign in to bid"}
        />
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
          >Place another bid</Regent.Primitives.button>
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
              {OnchainSteps.wallet_step_assigns(assigns, next_step: @next_step, reverted: reverted(@chain, @steps), blocked: @blocked)}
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
            usd_rate={@rate}
            current_human_id={@current_human_id}
            session_lease={@session_lease}
          />
          <Regent.Primitives.button
            :if={standing == :outbid}
            type="button"
            phx-click={JS.push("raise_bid", value: %{bid_id: bid["bid_id"]}, target: @target)}
            variant="secondary"
          >Raise my bid to keep buying</Regent.Primitives.button>
          <Regent.Primitives.button
            :if={standing in [:in, :sharing]}
            type="button"
            phx-click={JS.push("add_to_bid", value: %{bid_id: bid["bid_id"]}, target: @target)}
            variant="secondary"
          >Add to this bid</Regent.Primitives.button>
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
        <% f = @prepared.facts %>
        <div>
          <dt>You pay</dt><dd><TokenDisplay.written value={f.usdg_amount} unit="USDG" /></dd>
        </div>
        <div>
          <dt>Bid budget</dt><dd>
            about <TokenDisplay.tokens amount={f.stock_quote} unit={f.stock_symbol} />
          </dd>
        </div>
        <div>
          <dt>You get</dt><dd>
            <span class="ticker">{@token_symbol}</span>
            at up to <TokenDisplay.price amount={f.max_price} unit={f.stock_symbol} /> each
          </dd>
        </div>
        <div>
          <dt>Refunds in</dt><dd><span class="ticker">{f.stock_symbol}</span></dd>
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
        <% f = @prepared.facts %>
        <div>
          <dt>You pay</dt>
          <dd>
            <TokenDisplay.written value={f.pay} unit={f.pay_symbol} />
            <UsdValue.usd :if={f.pay_symbol == f.currency_symbol} amount={f.pay} rate={@rate} />
          </dd>
        </div>
        <div>
          <dt>You get</dt><dd>
            <span class="ticker">{f.token_symbol}</span>
            at up to <TokenDisplay.price amount={f.max_price} unit={f.currency_symbol} /> each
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
        Slippage: {@prepared.facts.slippage_percent}%. Your USDC must buy at least this much stock to fund the bid, or the transaction reverts.
      <% end %>
    </p>
    """
  end

  @impl true
  def handle_event(ev, p, s)
      when ev in ~w(onchain_active_wallet step_sent step_failed check_again) do
    {flow, net} =
      if s.assigns.chain == :robinhood,
        do: {:robinhood_bid, RobinhoodLab.network_name(RobinhoodLab.chain_id())},
        else: {:bid, "Base"}

    OnchainSteps.step_event(ev, p, s,
      on_active: &(&1 |> followed() |> prepare_when_ready()),
      flow: flow,
      network: net
    )
  end

  def handle_event("bid_form_changed", p, s) do
    form = BidForm.values(p, s.assigns.form, max_price(s.assigns))
    {:noreply, s |> assign(form: form, notice: nil) |> drafted() |> prepare_when_ready()}
  end

  def handle_event("prepare_and_send", %{"form" => inputs}, s) when is_map(inputs) do
    s = assign(s, form: pressed_form(s.assigns, inputs), notice: nil)

    case prepared_now(s) do
      {:ok, %{assigns: %{review: %{} = r} = a} = s} -> {:reply, to_send(a, r), s}
      {:error, s} -> {:reply, %{}, s}
    end
  end

  def handle_event("use_price", %{"price" => p}, s), do: {:noreply, at_price(s, p)}

  def handle_event("raise_bid", %{"bid_id" => id}, s) do
    amt = s.assigns |> own_bid(id) |> usdg_worth(usd_rate(s.assigns))
    {:noreply, new_bid_entered(s, %{%{BidForm.blank() | pay_with: "USDG"} | amount: amt})}
  end

  def handle_event("add_to_bid", %{"bid_id" => id}, s) do
    lim = s.assigns |> own_bid(id) |> bid_max_price(s.assigns.book)
    {:noreply, new_bid_entered(s, BidForm.at_price(%{BidForm.blank() | pay_with: "USDG"}, lim))}
  end

  def handle_event("clear_bid", _, s) do
    pay = if s.assigns.chain == :robinhood, do: "USDG", else: s.assigns.form.pay_with

    s =
      s
      |> assign(placed: nil, new_bid: false, form: %{BidForm.blank() | pay_with: pay})
      |> withdrawn()

    {:noreply, if(s.assigns.chain == :base, do: read_wallet(s), else: s)}
  end

  def handle_event("opening_due", _, s), do: {:noreply, read_opening(s)}
  def handle_event("share_opened", _, s), do: {:noreply, load_x(s)}

  @impl true
  def handle_async(:prepare, {:ok, {key, inputs, res}}, s) do
    s = assign(s, preparing: nil)

    if key == bid_key(s.assigns) and is_nil(s.assigns.opens_at),
      do: {:noreply, reviewed(s, key, inputs, res)},
      else: {:noreply, prepare_when_ready(s)}
  end

  def handle_async(:prepare, {:exit, _}, s),
    do: {:noreply, assign(s, preparing: nil, notice: OnchainSteps.copy(:unavailable))}

  def handle_async(:opening, {:ok, {:ok, at}}, s),
    do:
      {:noreply,
       s |> assign(opens_at: at, prepared_for: nil, notice: nil) |> prepare_when_ready()}

  def handle_async(:opening, _, s), do: {:noreply, s}

  def handle_async(:balance, res, s) do
    {:noreply,
     OnchainSteps.handle_wallet_read(res, s, :balances,
       unwrap: & &1.balances,
       on_error: fn s, err ->
         r = OnchainSteps.refusal(err)

         assign(s,
           balances: :unread,
           notice: if(r in @told, do: copy(:base, r), else: s.assigns.notice)
         )
       end
     )}
  end

  def handle_async(:bids, {:ok, {w, {:ok, rd}}}, %{assigns: %{wallet: w}} = s),
    do:
      {:noreply,
       s
       |> assign(reading: rd, reading_for: w, notice: nil)
       |> prepare_when_ready()
       |> told_outbid()}

  def handle_async(:bids, {:ok, {w, {:error, err}}}, %{assigns: %{wallet: w}} = s),
    do: {:noreply, assign(s, notice: copy(:robinhood, OnchainSteps.refusal(err)))}

  def handle_async(:bids, {:ok, _}, s), do: {:noreply, s}

  def handle_async(:bids, {:exit, _}, s),
    do: {:noreply, assign(s, notice: copy(:robinhood, :chain_unavailable))}

  def handle_async({:onchain_step, h}, res, s),
    do: {:noreply, OnchainSteps.checked(s, h, res, &confirmed/2, &step_reverted/2)}

  def handle_async({:result, h}, res, s),
    do: {:noreply, placed(s, h, OnchainSteps.receipt_logs(res))}

  defp prepare_when_ready(%{assigns: a} = s) do
    key = bid_key(a)

    cond do
      is_nil(key) or a.ended or a.placed or a.opens_at or a.preparing -> s
      a.prepared_for in [key, {:refused, key}] -> s
      true -> start_prepare(s, key)
    end
  end

  defp start_prepare(s, key) do
    {ch, ins, opts} = {s.assigns.chain, inputs(s.assigns), OnchainSteps.opts(s)}

    s
    |> assign(preparing: key)
    |> start_async(:prepare, fn -> {key, ins, call_prepare(ch, key, opts)} end)
  end

  defp prepared_now(%{assigns: a} = s) do
    case bid_key(a) do
      nil ->
        {:error, assign(s, notice: incomplete(a))}

      key ->
        res = call_prepare(a.chain, key, OnchainSteps.opts(s))
        s = reviewed(s, key, inputs(a), res)
        if match?({:ok, _}, res), do: {:ok, s}, else: {:error, s}
    end
  end

  defp call_prepare(:robinhood, {a, sig, amt, mp, sl}, opts),
    do:
      StockBidActions.prepare(
        %{auction: a, usdg_amount: amt, max_price: mp, slippage_percent: sl},
        sig,
        opts
      )

  defp call_prepare(:base, {id, sig, pay, amt, mp, sl}, opts),
    do:
      BidActions.prepare(
        %{auction_id: id, pay_with: pay, amount: amt, max_price: mp, slippage_percent: sl},
        sig,
        opts
      )

  defp reviewed(s, key, inputs, {:ok, p}) do
    app_key =
      if tuple_size(key) == 5,
        do: {elem(key, 0), elem(key, 1), elem(key, 2)},
        else: {elem(key, 0), elem(key, 1), elem(key, 2), elem(key, 3)}

    {steps, s} = OnchainSteps.with_approved(s, app_key, p.steps)
    review = Review.new(s.assigns.id, s.assigns.signer, p.chain, steps, inputs)

    s
    |> assign(
      prepared_for: key,
      notice: nil,
      press_note: s.assigns.carried_note,
      carried_note: nil
    )
    |> OnchainSteps.track_review(review, p, s.assigns.chain == :base)
    |> OnchainSteps.refresh_later()
  end

  defp reviewed(s, key, _, {:error, err}),
    do:
      assign(s,
        prepared_for: {:refused, key},
        notice: copy(s.assigns.chain, OnchainSteps.refusal(err))
      )

  defp to_send(a, r) do
    case OnchainSteps.first_built(a, r) do
      st when st in ["bid", "usdc_bid"] -> if blocked(a), do: %{}, else: %{review: r, send: st}
      st -> %{review: r, send: st}
    end
  end

  defp rebuilt(%{assigns: %{review: r, presses: ps}} = s, note) do
    if OnchainSteps.pending?(ps, r),
      do: OnchainSteps.refresh_later(s),
      else: s |> assign(prepared_for: nil, carried_note: note) |> prepare_when_ready()
  end

  defp pressed_form(a, ins) do
    base = %{
      "amount" => OnchainSteps.limited(ins["amount"]),
      "slippage_percent" =>
        OnchainSteps.limited(Map.get(ins, "slippage_percent", a.form.slippage_percent)),
      "basis" => a.form.basis,
      "price" => a.form.price,
      "fdv" => OnchainSteps.limited(ins["fdv"]),
      "fdv_shown" => inputs(a)["fdv"]
    }

    vals =
      if a.chain == :base,
        do: Map.put(base, "pay_with", ins["pay_with"] || a.form.pay_with),
        else: base

    BidForm.values(vals, a.form, max_price(a))
  end

  defp signatures_left(_, nil), do: 0

  defp signatures_left(steps, %{name: n}),
    do: steps |> Enum.drop_while(&(&1.name != n)) |> length()

  defp load_x(s) do
    actor = OnchainSteps.actor(s)
    if actor, do: send(self(), {:watch_linked_identities, __MODULE__, s.assigns.id})
    assign(s, x_connection: BidPlaced.x_account(actor), x_enabled: not Regents.read_only?())
  end

  defp inputs(%{chain: :robinhood} = a),
    do: BidForm.inputs(a.form, a.book, supply(a.supply), usd_rate(a), stock_symbol(a.reading), [])

  defp inputs(%{form: f, auction: a} = as),
    do:
      BidForm.inputs(
        f,
        as.book,
        a.token_supply,
        as.usd_rate.result,
        a.quote_token_symbol,
        pay_with(a, as.usdc_bids?)
      )

  defp incomplete(%{signer: nil}), do: nil
  defp incomplete(%{chain: c, form: %{amount: ""}}), do: copy(c, :amount_required)
  defp incomplete(%{chain: :robinhood}), do: copy(:robinhood, :max_price_required)
  defp incomplete(_), do: copy(:base, :invalid_price)

  defp bid_key(%{chain: ch, signer: sig, form: f, auction: a} = as) when is_binary(sig) do
    with amt when amt != "" <- f.amount, mp when is_binary(mp) <- max_price(as) do
      if ch == :robinhood,
        do: {a, sig, amt, mp, f.slippage_percent},
        else: {a.id, sig, f.pay_with, amt, mp, f.slippage_percent}
    else
      _ -> nil
    end
  end

  defp bid_key(_), do: nil

  defp at_price(s, p),
    do:
      s
      |> assign(form: BidForm.at_price(s.assigns.form, p), notice: nil)
      |> drafted()
      |> prepare_when_ready()

  defp drafted(%{assigns: %{draft_marker: true}} = s) do
    send(self(), {:bid_draft_price, max_price(s.assigns)})
    s
  end

  defp drafted(s), do: s

  defp max_price(%{chain: :robinhood} = a) do
    {_, fac} = BidForm.fdv_currency("USDG", stock_symbol(a.reading), usd_rate(a))
    BidForm.max_price(a.form, a.book, supply(a.supply), fac)
  end

  defp max_price(%{form: f, auction: a} = as) do
    {_, fac} = BidForm.fdv_currency(f.pay_with, a.quote_token_symbol, as.usd_rate.result)
    BidForm.max_price(f, as.book, a.token_supply, fac)
  end

  defp confirmed(%{assigns: %{chain: :robinhood}} = s, %{name: "usdg_bid", hash: h, review: r}),
    do:
      s
      |> assign(placed: %{hash: h, chain_id: r.chain.chain_id}, new_bid: false)
      |> withdrawn()
      |> read_wallet()

  defp confirmed(s, %{name: n} = e) when n in ["bid", "usdc_bid"],
    do: OnchainSteps.read_receipt(s, e)

  defp confirmed(%{assigns: %{review: %{id: id}}} = s, %{review: %{id: id}} = e),
    do: s |> OnchainSteps.approval_landed(e) |> rebuilt(nil)

  defp confirmed(s, e),
    do: if(OnchainSteps.asked_again?(s.assigns, e), do: rebuilt(s, nil), else: s)

  defp step_reverted(%{assigns: %{review: %{id: id}, chain: c}} = s, %{name: n, review: %{id: id}}),
       do: rebuilt(s, reverted_copy(c, n))

  defp step_reverted(s, _), do: s

  defp placed(s, h, logs) do
    with %{name: n, review: %{id: id, chain: ch}} <- OnchainSteps.find_press(s.assigns.presses, h),
         %{context: ctx} <- Map.get(s.assigns.reviews, id) do
      res = logs && BidActions.result(ctx, n, logs)
      if res, do: LabProjection.project_bid(ctx, res)

      s
      |> assign(placed: %{hash: h, chain_id: ch.chain_id}, notice: nil)
      |> withdrawn()
      |> read_wallet()
    else
      _ -> s
    end
  end

  defp read_wallet(%{assigns: %{chain: :robinhood, wallet: w, auction: a}} = s)
       when is_binary(w) do
    opts = OnchainSteps.opts(s)
    start_async(s, :bids, fn -> {w, StockBidActions.bids(a, w, opts)} end)
  end

  defp read_wallet(%{assigns: %{chain: :base, wallet: w, auction: a}} = s) when is_binary(w) do
    opts = OnchainSteps.opts(s)

    case Limits.spend(:wallet_read, {:human, s.assigns.current_human_id}) do
      :ok ->
        start_async(s, :balance, fn -> {w, Regents.Autolaunch.bid_position(a.id, w, opts)} end)

      :limited ->
        assign(s, balances: s.assigns.balances || :unread)
    end
  end

  defp read_wallet(s), do: s

  defp steps(%{review: %{} = r, prepared: p, presses: ps} = a) do
    Enum.map(r.steps, fn %{step: n} ->
      st = OnchainSteps.step(ps, r, n, step_label(n, p))
      if OnchainSteps.approved?(a, n), do: %{st | state: :done}, else: st
    end)
  end

  defp steps(_), do: []
  defp next_step(%{review: %{}}, steps), do: OnchainSteps.next_step(steps)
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
  defp approval?(n), do: n in ~w(token_approval permit2_approval usdc_approval usdg_approval)
  defp approval_currency(%{facts: %{pay_symbol: s}}), do: s
  defp approval_currency(_), do: nil
  defp times(2), do: "twice"
  defp times(n), do: "#{n} times"

  defp progress_copy(ch, steps, p) do
    {net, cur} =
      if ch == :robinhood, do: {"Robinhood Chain", "USDG"}, else: {"Base", approval_currency(p)}

    OnchainSteps.step_progress(
      steps,
      net,
      &if(approval?(&1.name), do: "Approving #{cur}…", else: "Confirming your bid…"),
      fn ->
        if match?([%{state: :done} | _], steps) and Enum.any?(steps, &(&1.state == :ready)),
          do: "#{cur} approved. Now place your bid."
      end
    )
  end

  defp pending_hash(steps) do
    Enum.find_value(steps, fn
      %{state: st, entry: %{hash: h}, name: n} when st in [:sent, :stalled] ->
        if not approval?(n), do: h

      _ ->
        nil
    end)
  end

  defp reverted(ch, steps),
    do: with(%{name: n} <- Enum.find(steps, &(&1.state == :reverted)), do: reverted_copy(ch, n))

  defp reverted_copy(ch, n) do
    if approval?(n),
      do: "That approval did not go through. Press again.",
      else:
        "That bid did not go through on #{if ch == :robinhood, do: "Robinhood Chain", else: "Base"}, so nothing was bought. Only the network fee was spent. You can send it again."
  end

  defp tickers(:robinhood, _), do: ["USDG"]
  defp tickers(:base, %{facts: f}), do: ["USDC", f.currency_symbol]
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
      assign_async(s, :book, fn -> with {:ok, b} <- AuctionBook.base(a), do: {:ok, %{book: b}} end)

  defp assign_rh_book_and_supply(%{assigns: %{book: %AsyncResult{}, supply: %AsyncResult{}}} = s),
    do: s

  defp assign_rh_book_and_supply(%{assigns: %{auction: a}} = s) do
    s
    |> assign_async(:book, fn ->
      with {:ok, b} <- AuctionBook.robinhood(a), do: {:ok, %{book: b}}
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
    c = "#{pad(div(rem(s, 3600), 60))}:#{pad(rem(s, 60))}"
    if div(s, 3600) == 0, do: "Opens in #{c}", else: "Opens in #{div(s, 3600)}:#{c}"
  end

  defp pad(v), do: v |> Integer.to_string() |> String.pad_leading(2, "0")

  defp preset(%{assigns: %{form: f} = a} = s) when not is_map_key(a, :preset_entered?) do
    f = if is_binary(a[:preset_amount]), do: %{f | amount: a[:preset_amount]}, else: f
    f = if is_binary(a[:preset_limit]), do: BidForm.at_price(f, a[:preset_limit]), else: f
    assign(s, form: f, preset_entered?: true)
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

  defp usd_rate(%{chain: :robinhood, usd_prices: ps, reading: %{stock: %{"symbol" => s}}}),
    do: UsdValue.stock_rate(ps.result, s)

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

  defp rh_rows(%{reading: %{bids: bs} = r, book: b, ended: e}),
    do: Enum.map(bs, &{&1, open_standing(&1, b, r, e)})

  defp rh_rows(_), do: []

  defp open_standing(
         %{"exited_block" => "0", "max_price_q96" => p},
         %AsyncResult{ok?: true, result: b},
         %{clock: c, window: %{"end_block" => e}},
         nil
       )
       when c < e,
       do: p |> String.to_integer() |> AuctionBook.standing(b)

  defp open_standing(_, _, _, _), do: nil

  defp new_bid_entered(s, form),
    do:
      s
      |> assign(form: form, new_bid: true, placed: nil, notice: nil)
      |> prepare_when_ready()
      |> push_event("autolaunch:focus", %{to: "#{s.assigns.id}-amount"})

  defp own_bid(%{reading: %{bids: bs}}, id), do: Enum.find(bs, &(&1["bid_id"] == id))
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

  defp told_outbid(%{assigns: %{chain: :robinhood, outbid_banner: true} = a} = s) do
    outbid =
      with %{bids: bs} = r <- a.reading,
           %{"bid_id" => id} <- Enum.find(bs, &(open_standing(&1, a.book, r, a.ended) == :outbid)) do
        %{bid: "#{a.id}-bid-#{id}", graduated?: r.graduated?}
      else
        _ -> nil
      end

    if outbid != a.told_outbid, do: send(self(), {:robinhood_outbid, outbid})
    assign(s, :told_outbid, outbid)
  end

  defp told_outbid(s), do: s

  defp copy(:base, :chain_unavailable),
    do: OnchainSteps.base_fork_copy(@copy.base.chain_unavailable)

  defp copy(ch, r),
    do:
      Map.get(@copy[ch], r) ||
        OnchainSteps.copy(r, Map.merge(OnchainSteps.press_copy(), @shared_copy))
end
