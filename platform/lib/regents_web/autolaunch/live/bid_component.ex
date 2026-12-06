defmodule RegentsWeb.Autolaunch.BidComponent do
  @moduledoc false

  use RegentsWeb, :live_component

  import RegentsWeb.Autolaunch.Components.TokenLinks, only: [regent_market_links: 1]

  alias Phoenix.LiveView.AsyncResult
  alias RegentChain.{Presses, Review}
  alias Regents.Autolaunch.{AuctionBook, BidActions, Lab, LabProjection}
  alias Regents.Autolaunch.Stocks.Lab, as: StocksLab
  alias Regents.Limits
  alias RegentsWeb.Autolaunch.Components.{BidForm, BidPlaced, SwapForm}
  alias RegentsWeb.Autolaunch.{OnchainSteps, Paths, ShareCard, TokenDisplay, UsdValue}
  alias RegentsWeb.Live.Session

  @copy %{
    authentication_required: "Sign in to bid from your wallet.",
    bid_preparation_unavailable: "Bidding is not open on this auction yet.",
    chain_unavailable: "Base could not be read just now. Try again in a moment.",
    wrong_signer: "Your wallet changed during the press, so nothing was sent. Press again.",
    invalid_address: "Open one of your account's wallets in your wallet app, then press again.",
    session_unavailable: "Sign in again to continue.",
    session_lease_required: "Sign in again to continue.",
    auction_currency_changed:
      "This auction's currency does not match its record. Bidding is paused here.",
    treasury_report_missing: "Bidding is not open on this auction yet.",
    treasury_security_changed: "Bidding is paused on this auction while its treasury is checked.",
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
    invalid_decimal: "Enter a maximum price above zero.",
    invalid_slippage:
      "Enter a slippage percentage from 0 to 99.99, with at most two decimal places."
  }

  @generic "That did not go through. Try again in a moment."
  @told [:auction_currency_changed]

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
       balances: nil,
       prepared: nil,
       prepared_for: nil,
       preparing: nil,
       reviews: %{},
       notice: nil,
       opens_at: nil,
       carried_note: nil,
       placed: nil,
       x_connection: nil,
       x_enabled: false
     )}
  end

  @impl true
  def update(%{recheck_onchain_step: hash}, socket), do: {:ok, OnchainSteps.recheck(socket, hash)}
  def update(%{use_price: price}, socket), do: {:ok, at_price(socket, price)}
  def update(%{refresh_x: true}, socket), do: {:ok, load_x(socket, __MODULE__)}

  def update(%{refresh_review: id}, socket) do
    if match?(%{id: ^id}, socket.assigns.review),
      do: {:ok, rebuilt(socket, nil)},
      else: {:ok, socket}
  end

  def update(assigns, socket) do
    {:ok,
     socket
     |> assign(assigns)
     |> assign_new(:heading, fn -> "New bid" end)
     |> assign_new(:authenticated, fn -> false end)
     |> assign_new(:page, fn -> nil end)
     |> assign_new(:current_human_id, fn -> nil end)
     |> assign_new(:session_lease, fn -> nil end)
     |> assign_new(:draft_marker, fn -> false end)
     |> assign(:usdc_bids?, usdc_bids?(assigns[:auction] || socket.assigns[:auction]))
     |> assign_new(:form, fn %{auction: a} -> %{BidForm.blank() | pay_with: bid_currency(a)} end)
     |> assign_book()
     |> assign_opening()
     |> assign_usd_rate()
     |> preset()
     |> OnchainSteps.adopt()
     |> followed()
     |> prepare_when_ready()}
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
      else: socket |> assign(wallet: wallet, balances: nil) |> read_balance()
  end

  defp reviewed_for_signer(%{assigns: %{review: %{signer: s}}} = socket, s), do: socket
  defp reviewed_for_signer(%{assigns: %{review: nil}} = socket, _), do: socket
  defp reviewed_for_signer(socket, _), do: withdrawn(socket)

  defp withdrawn(socket),
    do: socket |> assign(prepared: nil, prepared_for: nil) |> put_review(nil, nil)

  @impl true
  def render(assigns) do
    steps = steps(assigns)

    assigns =
      assign(assigns,
        rate: assigns.usd_rate.result,
        steps: steps,
        next_step: next_step(assigns, steps),
        shown_prepared: if(assigns.prepared_for == bid_key(assigns), do: assigns.prepared),
        blocked:
          if(match?(%{review: %{}, prepared: %{blocked: :bidding_ended}}, assigns),
            do: "Bidding has ended."
          )
      )

    ~H"""
    <section id={@id} class="bid-panel" phx-hook="OnchainSteps">
      <BidForm.title id={@id} title={@heading}>
        <:help>
          <p>
            Bid <span :if={@usdc_bids?}><span class="ticker">USDC</span> or</span>
            <span class="ticker">{@auction.quote_token_symbol}</span> for this launch.
            Your max budget is the most you'll spend. Your max FDV is the most the whole token
            supply may be worth while your bid keeps buying.
          </p>
          <p>Your wallet confirms every step.</p>
        </:help>
      </BidForm.title>
      <.regent_market_links :if={@auction.kind == :agent} />
      <p :if={!@authenticated} class="bid-empty">
        <Regent.Primitives.button type="button" data-account-target="sign-in">Sign in to bid</Regent.Primitives.button>
      </p>
      <div class="bid-body" hidden={!(@authenticated && @wallet)}>
        <section id={"#{@id}-placed"} class="bid-progress" aria-label="Bid placed" hidden={!@placed}>
          <%= if @placed do %>
            <BidPlaced.bid_placed
              id={"#{@id}-placed"}
              target={@myself}
              token_symbol={@auction.token_symbol}
              chain={:base}
              hash={@placed.hash}
              test_chain={Lab.test_chain?(@placed.chain_id)}
              auction_path={Paths.auction(@auction)}
              auction_url={Paths.auction_url(@auction)}
              share_image={ShareCard.auction_image_url(@auction, DateTime.utc_now())}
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
        <div class="bid-entry" hidden={!!@placed}>
          <BidForm.bid_form
            id={@id}
            target={@myself}
            form={@form}
            amount_unit={@form.pay_with}
            pay_with={pay_with(@auction, @usdc_bids?)}
            price_unit={@auction.quote_token_symbol}
            token_symbol={@auction.token_symbol}
            book={@book}
            supply={@auction.token_supply}
            rate={@rate}
            balance={is_map(@balances) && @balances[@form.pay_with]}
          />
          <div class="bid-actions">
            <p class="bid-form__note" role="status" hidden={@balances != :unread}>
              Your balance can't be read right now.
            </p>
            <p
              id={"#{@id}-notice"}
              class="bid-notice"
              role="alert"
              phx-hook="MotionRefusal"
              data-refused
              hidden={!@notice}
            >
              {@notice}
            </p>
            <.summary
              prepared={@shown_prepared}
              rate={@rate}
              chain_name={@review && @review.chain.name}
            />
            <p class="bid-form__note" hidden={signatures_left(@steps, @next_step) < 2}>
              Your wallet asks {times(signatures_left(@steps, @next_step))}: first to let the auction use your <span class="ticker">{approval_currency(@prepared)}</span>, last to place the bid.
            </p>
            <p
              class="bid-progress__status"
              role="status"
              aria-live="polite"
              hidden={!progress_copy(@steps, @prepared)}
            >
              <TokenDisplay.marked
                text={progress_copy(@steps, @prepared) || ""}
                tickers={tickers(@prepared)}
              />
            </p>
            <a
              href={pending_hash(@steps) && BidPlaced.transaction_url(:base, pending_hash(@steps))}
              target="_blank"
              rel="noopener noreferrer"
              hidden={!pending_hash(@steps) || Lab.test_chain?(@review && @review.chain.chain_id)}
            >
              View on Basescan ↗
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
              reverted={reverted(@steps)}
              signer={@review && @review.signer}
              chain_name={@review && @review.chain.name}
              mismatch={@mismatch}
              blocked={@blocked}
              check_event="check_again"
              target={@myself}
            />
          </div>
        </div>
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

  def handle_event("clear_bid", _params, socket),
    do:
      {:noreply,
       socket
       |> assign(placed: nil, form: %{BidForm.blank() | pay_with: socket.assigns.form.pay_with})
       |> withdrawn()
       |> read_balance()}

  def handle_event("step_sent", params, socket), do: {:noreply, OnchainSteps.sent(socket, params)}

  def handle_event("step_failed", params, socket),
    do: {:noreply, OnchainSteps.failed(socket, params, :bid, "Base")}

  def handle_event("check_again", %{"hash" => hash}, socket) when is_binary(hash),
    do: {:noreply, OnchainSteps.check_again(socket, hash)}

  def handle_event("opening_due", _params, socket), do: {:noreply, read_opening(socket)}
  def handle_event("share_opened", _params, socket), do: {:noreply, load_x(socket, __MODULE__)}

  @impl true
  def handle_async(:prepare, {:ok, {key, inputs, result}}, socket) do
    socket = assign(socket, preparing: nil)

    if key == bid_key(socket.assigns) and is_nil(socket.assigns.opens_at),
      do: {:noreply, reviewed(socket, key, inputs, result)},
      else: {:noreply, prepare_when_ready(socket)}
  end

  def handle_async(:opening, {:ok, {:ok, opens_at}}, socket),
    do:
      {:noreply,
       socket
       |> assign(opens_at: opens_at, prepared_for: nil, notice: nil)
       |> prepare_when_ready()}

  def handle_async(:opening, _, socket), do: {:noreply, socket}

  def handle_async(:prepare, {:exit, _}, socket),
    do: {:noreply, assign(socket, preparing: nil, notice: @generic)}

  def handle_async(:balance, {:ok, {wallet, read}}, %{assigns: %{wallet: wallet}} = socket) do
    case {read, socket.assigns.balances} do
      {{:ok, %{balances: balances}}, _} ->
        {:noreply, assign(socket, balances: balances)}

      {{:error, _}, shown} when is_map(shown) ->
        {:noreply, socket}

      {{:error, error}, _} ->
        reason = OnchainSteps.refusal(error)
        notice = if reason in @told, do: copy(reason), else: socket.assigns.notice
        {:noreply, assign(socket, balances: :unread, notice: notice)}
    end
  end

  def handle_async(:balance, {:ok, _}, socket), do: {:noreply, socket}

  def handle_async(:balance, {:exit, _}, socket),
    do:
      {:noreply,
       if(is_map(socket.assigns.balances), do: socket, else: assign(socket, balances: :unread))}

  def handle_async({:onchain_step, hash}, result, socket),
    do: {:noreply, OnchainSteps.checked(socket, hash, result, &confirmed/2, &step_reverted/2)}

  def handle_async({:result, hash}, result, socket),
    do: {:noreply, placed(socket, hash, OnchainSteps.receipt_logs(result))}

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

  defp prepare_when_ready(%{assigns: assigns} = socket) do
    key = bid_key(assigns)

    cond do
      is_nil(key) or assigns.placed or assigns.opens_at or assigns.preparing -> socket
      assigns.prepared_for in [key, {:refused, key}] -> socket
      true -> start_prepare(socket, key)
    end
  end

  defp start_prepare(socket, key) do
    {signer, req} = request(key)
    inputs = inputs(socket.assigns)
    opts = OnchainSteps.opts(socket)

    socket
    |> assign(preparing: key)
    |> start_async(:prepare, fn -> {key, inputs, BidActions.prepare(req, signer, opts)} end)
  end

  defp prepared_now(%{assigns: assigns} = socket) do
    case bid_key(assigns) do
      nil ->
        {:error, assign(socket, notice: incomplete(assigns))}

      key ->
        {signer, req} = request(key)
        result = BidActions.prepare(req, signer, OnchainSteps.opts(socket))
        socket = reviewed(socket, key, inputs(assigns), result)
        if match?({:ok, _}, result), do: {:ok, socket}, else: {:error, socket}
    end
  end

  defp request({id, signer, pay_with, amount, max_price, slippage}),
    do:
      {signer,
       %{
         auction_id: id,
         pay_with: pay_with,
         amount: amount,
         max_price: max_price,
         slippage_percent: slippage
       }}

  defp reviewed(socket, {id, signer, pay_with, amount, _, _} = key, inputs, {:ok, prepared}) do
    {steps, socket} =
      OnchainSteps.with_approved(socket, {id, signer, pay_with, amount}, prepared.steps)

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

  defp reviewed(socket, key, _inputs, {:error, error}),
    do: assign(socket, prepared_for: {:refused, key}, notice: copy(OnchainSteps.refusal(error)))

  defp to_send(assigns, review) do
    case OnchainSteps.first_built(assigns, review) do
      step when step in ["bid", "usdc_bid"] ->
        if match?(%{review: %{}, prepared: %{blocked: :bidding_ended}}, assigns),
          do: %{},
          else: %{review: review, send: step}

      step ->
        %{review: review, send: step}
    end
  end

  defp put_review(socket, review, prepared) do
    socket = socket |> assign(prepared: prepared) |> OnchainSteps.put_review(review)

    followed =
      for %{review: %{id: id}} <- Presses.shown(socket.assigns.presses),
          into: MapSet.new(),
          do: id

    reviews =
      socket.assigns.reviews
      |> Map.filter(fn {id, _} -> MapSet.member?(followed, id) end)
      |> then(&if review, do: Map.put(&1, review.id, prepared), else: &1)

    assign(socket, reviews: reviews)
  end

  defp rebuilt(%{assigns: %{review: review, presses: presses}} = socket, note) do
    if OnchainSteps.pending?(presses, review),
      do: OnchainSteps.refresh_later(socket),
      else: socket |> assign(prepared_for: nil, carried_note: note) |> prepare_when_ready()
  end

  defp pressed_form(assigns, inputs) do
    shown = inputs(assigns)

    BidForm.values(
      %{
        "amount" => text(inputs["amount"]),
        "slippage_percent" =>
          text(Map.get(inputs, "slippage_percent", assigns.form.slippage_percent)),
        "pay_with" => inputs["pay_with"] || assigns.form.pay_with,
        "basis" => assigns.form.basis,
        "price" => assigns.form.price,
        "fdv" => text(inputs["fdv"]),
        "fdv_shown" => shown["fdv"]
      },
      assigns.form,
      max_price(assigns)
    )
  end

  @doc false
  def text(v) when is_binary(v), do: String.slice(v, 0, 256)
  def text(_), do: ""

  @doc false
  def signatures_left(_steps, nil), do: 0

  def signatures_left(steps, %{name: name}),
    do: steps |> Enum.drop_while(&(&1.name != name)) |> length()

  @doc false
  def load_x(socket, mod) do
    actor = OnchainSteps.actor(socket)
    if actor, do: send(self(), {:watch_linked_identities, mod, socket.assigns.id})
    assign(socket, x_connection: BidPlaced.x_account(actor), x_enabled: not Regents.read_only?())
  end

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
  defp incomplete(%{form: %{amount: ""}}), do: copy(:amount_required)
  defp incomplete(_), do: copy(:invalid_price)

  defp bid_key(%{signer: signer, form: form, auction: auction} = assigns)
       when is_binary(signer) do
    with amount when amount != "" <- form.amount,
         max_price when is_binary(max_price) <- max_price(assigns),
         do: {auction.id, signer, form.pay_with, amount, max_price, form.slippage_percent},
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

  defp max_price(%{form: form, auction: a} = assigns) do
    {_, factor} =
      BidForm.fdv_currency(form.pay_with, a.quote_token_symbol, assigns.usd_rate.result)

    BidForm.max_price(form, assigns.book, a.token_supply, factor)
  end

  defp confirmed(socket, %{name: n} = entry) when n in ["bid", "usdc_bid"],
    do: OnchainSteps.read_receipt(socket, entry)

  defp confirmed(%{assigns: %{review: %{id: id}}} = socket, %{review: %{id: id}} = entry),
    do: socket |> OnchainSteps.approval_landed(entry) |> rebuilt(nil)

  defp confirmed(socket, entry),
    do:
      if(OnchainSteps.asked_again?(socket.assigns, entry), do: rebuilt(socket, nil), else: socket)

  defp step_reverted(%{assigns: %{review: %{id: id}}} = socket, %{name: name, review: %{id: id}}),
    do: rebuilt(socket, reverted_copy(name))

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
      |> read_balance()
    else
      _ -> socket
    end
  end

  defp read_balance(%{assigns: %{wallet: wallet, auction: auction}} = socket)
       when is_binary(wallet) do
    opts = OnchainSteps.opts(socket)

    case Limits.spend(:wallet_read, {:human, socket.assigns.current_human_id}) do
      :ok ->
        start_async(socket, :balance, fn ->
          {wallet, Regents.Autolaunch.bid_position(auction.id, wallet, opts)}
        end)

      :limited ->
        assign(socket, balances: socket.assigns.balances || :unread)
    end
  end

  defp read_balance(socket), do: socket

  defp steps(%{review: %{} = review, prepared: prepared, presses: presses} = assigns) do
    Enum.map(review.steps, fn %{step: name} ->
      step = OnchainSteps.step(presses, review, name, step_label(name, prepared))
      if OnchainSteps.approved?(assigns, name), do: %{step | state: :done}, else: step
    end)
  end

  defp steps(_), do: []

  defp next_step(%{review: %{}}, steps),
    do: Enum.find(steps, &(&1.state in [:ready, :reverted, :other]))

  defp next_step(_, _), do: %{name: "bid", label: "Place bid"}

  defp step_label("usdc_approval", _), do: "Approve USDC"
  defp step_label("token_approval", p), do: "Approve #{p.facts.currency_symbol}"
  defp step_label("permit2_approval", p), do: "Allow #{p.facts.currency_symbol} for this bid"
  defp step_label(_, _), do: "Place bid"

  defp approval?(name), do: name in ["token_approval", "permit2_approval", "usdc_approval"]
  defp approval_currency(%{facts: %{pay_symbol: s}}), do: s
  defp approval_currency(_), do: nil
  defp times(2), do: "twice"
  defp times(n), do: "#{n} times"

  defp progress_copy(steps, prepared) do
    sent = Enum.filter(steps, &(&1.state in [:sent, :stalled, :other]))

    case {List.last(sent), steps} do
      {%{state: :other}, _} ->
        "That transaction is not the one this page prepared, so it can't be followed here. Check it in your wallet activity."

      {%{state: :stalled}, _} ->
        "Base has not confirmed this yet. Check again, or look in your wallet activity."

      {%{name: n}, _} ->
        if approval?(n),
          do: "Approving #{approval_currency(prepared)}…",
          else: "Confirming your bid…"

      {nil, [%{state: :done} | _] = ss} ->
        if Enum.any?(ss, &(&1.state == :ready)),
          do: "#{approval_currency(prepared)} approved. Now place your bid."

      {nil, _} ->
        nil
    end
  end

  defp pending_hash(steps) do
    Enum.find_value(steps, fn
      %{state: s, entry: %{hash: h}, name: n} when s in [:sent, :stalled] ->
        if not approval?(n), do: h

      _ ->
        nil
    end)
  end

  defp reverted(steps) do
    with %{name: n} <- Enum.find(steps, &(&1.state == :reverted)), do: reverted_copy(n)
  end

  defp reverted_copy(name) do
    if approval?(name),
      do: "That approval did not go through. Press again.",
      else:
        "That bid did not go through on Base, so nothing was bought. Only the network fee was spent. You can send it again."
  end

  defp tickers(%{facts: facts}), do: ["USDC", facts.currency_symbol]
  defp tickers(_), do: ["USDC"]
  defp bid_currency(a), do: if(usdc_bids?(a), do: "USDC", else: a.quote_token_symbol)
  defp usdc_bids?(%{kind: :stocks}), do: StocksLab.configured?()
  defp usdc_bids?(_), do: false
  defp pay_with(a, true), do: ["USDC", a.quote_token_symbol]
  defp pay_with(_, false), do: []

  defp assign_book(%{assigns: %{book: %AsyncResult{}}} = socket), do: socket

  defp assign_book(%{assigns: %{auction: a}} = socket),
    do:
      assign_async(socket, :book, fn ->
        with {:ok, book} <- AuctionBook.base(a), do: {:ok, %{book: book}}
      end)

  defp assign_opening(%{assigns: %{auction: %{id: id}, opening_for: id}} = socket), do: socket

  defp assign_opening(%{assigns: %{auction: %{state: :created} = a}} = socket),
    do: socket |> assign(:opening_for, a.id) |> read_opening()

  defp assign_opening(%{assigns: %{auction: a}} = socket),
    do: assign(socket, opening_for: a.id, opens_at: nil)

  defp read_opening(%{assigns: %{auction: a}} = socket),
    do: start_async(socket, :opening, fn -> AuctionBook.opening(a) end)

  defp opens_in(left) do
    s = max(div(left + 999, 1000), 0)
    clock = "#{pad(div(rem(s, 3600), 60))}:#{pad(rem(s, 60))}"
    if div(s, 3600) == 0, do: "Opens in #{clock}", else: "Opens in #{div(s, 3600)}:#{clock}"
  end

  defp pad(v), do: v |> Integer.to_string() |> String.pad_leading(2, "0")

  defp preset(%{assigns: %{form: form} = assigns} = socket)
       when not is_map_key(assigns, :preset_entered?) do
    form =
      if is_binary(assigns[:preset_amount]),
        do: %{form | amount: assigns[:preset_amount]},
        else: form

    form =
      if is_binary(assigns[:preset_limit]),
        do: BidForm.at_price(form, assigns[:preset_limit]),
        else: form

    assign(socket, form: form, preset_entered?: true)
  end

  defp preset(socket), do: socket

  defp copy(:chain_unavailable) do
    if Lab.test_chain?(),
      do: "The Base fork could not be read just now. Check that it is still running.",
      else: @copy.chain_unavailable
  end

  defp copy(reason), do: Map.get(@copy, reason, @generic)

  defp assign_usd_rate(%{assigns: %{auction: %{id: id}, usd_rate_for: id}} = socket), do: socket

  defp assign_usd_rate(%{assigns: %{auction: a}} = socket) do
    socket
    |> assign(:usd_rate_for, a.id)
    |> UsdValue.assign_rate(:usd_rate, :base, fn -> {:ok, %{usd_rate: UsdValue.rate(a)}} end)
  end
end
