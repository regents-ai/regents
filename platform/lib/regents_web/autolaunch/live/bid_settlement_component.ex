defmodule RegentsWeb.Autolaunch.BidSettlementComponent do
  @moduledoc false

  use RegentsWeb, :live_component

  import RegentsWeb.Autolaunch.Components.AutolaunchHelpers, only: [display_time: 1]
  import RegentsWeb.Autolaunch.Components.StepState

  alias RegentChain.{Address, Presses, Review}
  alias Regents.Autolaunch.{BidActions, BidSettlementActions, Lab, LabProjection}
  alias Regents.Autolaunch.Chain.Rpc
  alias Regents.Autolaunch.Robinhood.Lab, as: RobinhoodLab
  alias Regents.Autolaunch.Robinhood.StockBidSettlementActions
  alias RegentsWeb.Autolaunch.Components.{AuctionBook, SwapForm}

  alias RegentsWeb.Autolaunch.{
    OnchainSteps,
    Paths,
    RobinhoodStockBidComponent,
    TokenDisplay,
    UsdValue
  }

  alias RegentsWeb.Live.Session

  @shared_copy %{
    authentication_required: "Sign in to settle this bid.",
    session_unavailable: "Sign in again to continue.",
    session_lease_required: "Sign in again to continue.",
    wrong_signer: "Your wallet changed during the press, so nothing was sent. Press again.",
    invalid_address: "Open one of your account's wallets in your wallet app, then press again.",
    not_your_bid: "This bid is not held by a wallet on your account.",
    bid_not_found: "The auction has no record of this bid.",
    auction_not_started: "Bidding has not started on this auction.",
    already_exited: "This bid has already been returned.",
    claim_not_open: "Tokens cannot be claimed yet.",
    nothing_to_claim: "This bid has no tokens to claim.",
    bid_not_exited: "Return this bid before claiming its tokens.",
    bid_needs_partial_exit_hints_unavailable:
      "This bid was only partly filled and the auction's records for it could not be traced. Try again in a moment.",
    price_history_long:
      "This auction's price history is long, and only part of it could be read just now. Press again to read on.",
    settlement_reverted: "The auction refused this right now."
  }

  @chain_copy %{
    base: %{
      position_not_on_chain: "This bid has no on-chain record to settle.",
      chain_unavailable: "Base could not be read just now. Try again in a moment.",
      auction_not_ended: "Bidding has not ended on this auction."
    },
    robinhood: %{
      chain_unavailable: "Robinhood could not be read just now. Try again in a moment.",
      invalid_chain_response: "Robinhood gave an incomplete answer. Try again in a moment.",
      robinhood_unavailable: "Robinhood auctions are not open on this site.",
      invalid_auction: "This is not an auction address.",
      auction_not_found: "This auction was not made by a Memestock launchpad.",
      stock_not_listed: "This auction's stock is not one this site lists.",
      auction_not_ended: "This bid stays in the auction until bidding ends.",
      failed_bid_returned:
        "Your bid was returned in full. This launch did not raise enough, and there are no tokens to claim."
    }
  }

  @early_history_long "This auction's price history is long, and only part of it could be read just now. Reload the page to read on."
  @generic "That did not go through. Try again in a moment."
  @early_recheck_seconds 30
  @refresh_ms 8 * 60_000

  @impl true
  def mount(socket) do
    {:ok,
     socket
     |> Session.check_component_lease(&take_account/2)
     |> OnchainSteps.init()
     |> assign(
       chain: :base,
       signer: nil,
       mismatch: nil,
       prepared: nil,
       prepared_for: nil,
       preparing: nil,
       reviews: %{},
       notice: nil,
       settled: nil,
       status: nil,
       checking: false,
       checked_at: nil,
       recorded: false,
       carried_note: nil
     )}
  end

  @impl true
  def update(%{recheck_onchain_step: hash}, socket), do: {:ok, OnchainSteps.recheck(socket, hash)}

  def update(%{refresh_review: review_id}, socket) do
    case socket.assigns.review do
      %{id: ^review_id} = review ->
        if started?(socket.assigns.presses, review),
          do: {:ok, socket},
          else: {:ok, socket |> withdrawn() |> assign(checked_at: nil) |> offer()}

      _ ->
        {:ok, socket}
    end
  end

  def update(assigns, socket) do
    chain = Map.get(assigns, :chain, socket.assigns.chain)

    socket =
      socket
      |> assign(assigns)
      |> assign(chain: chain)
      |> assign_new(:early, fn -> false end)
      |> init_chain_assigns(chain, assigns)
      |> OnchainSteps.adopt()
      |> followed()
      |> offer()

    {:ok, socket}
  end

  defp init_chain_assigns(socket, :robinhood, _assigns),
    do: socket |> assign_new(:ended, fn -> false end) |> assign_new(:stake_path, fn -> nil end)

  defp init_chain_assigns(socket, :base, assigns) do
    socket
    |> assign_new(:market, fn -> market(assigns.position) end)
    |> assign(:stake_path, stake_path(assigns.position.auction))
    |> assign_usd_rate()
  end

  defp take_account(socket, account),
    do: OnchainSteps.take_account(socket, account, &(&1 |> followed() |> offer()))

  defp followed(socket) do
    %{linked: linked, active: active} = socket.assigns
    signer = OnchainSteps.signer(linked, active)
    socket = assign(socket, mismatch: OnchainSteps.mismatch_note(linked, active))

    if signer == socket.assigns.signer,
      do: socket,
      else: socket |> assign(signer: signer, checked_at: nil) |> reviewed_for_signer(signer)
  end

  defp reviewed_for_signer(%{assigns: %{review: %{signer: s}}} = socket, s), do: socket
  defp reviewed_for_signer(%{assigns: %{review: nil}} = socket, _s), do: socket
  defp reviewed_for_signer(socket, _s), do: withdrawn(socket)
  defp withdrawn(socket), do: socket |> assign(prepared_for: nil) |> put_review(nil, nil)

  defp offer(%{assigns: %{early: true}} = socket), do: early_check(socket)
  defp offer(socket), do: prepare_when_ready(socket)

  @impl true
  def render(%{early: true} = assigns) do
    rh? = assigns.chain == :robinhood
    auction = if rh?, do: assigns.launch, else: assigns.position.auction
    steps = steps(assigns)
    rate = if rh?, do: assigns.usd_rate, else: assigns.usd_rate.result
    ret = returning(assigns.chain, assigns.prepared)

    assigns =
      assign(assigns,
        rh?: rh?,
        rate: rate,
        auction: auction,
        line: line(assigns.status, auction),
        steps: steps,
        next_step: early_next(assigns, steps),
        paid_to: payee(assigns),
        ret: ret,
        early_msg: early_progress(assigns.chain, steps, assigns.settled),
        early_tickers: if(rh?, do: [], else: base_tickers(auction))
      )

    ~H"""
    <div id={@id} class="bid-early-return" phx-hook="OnchainSteps">
      <div hidden={!@line}>
        <AuctionBook.return_line
          :if={@line}
          id={"#{@id}-when"}
          status={@line}
          unit={@auction.quote_token_symbol}
          usd_rate={@rate}
          ends_at={@auction.estimated_end_at}
        />
      </div>
      <p class="bid-notice" role="status" hidden={!@notice}>{@notice}</p>
      <div class="bid-early-return__offer" hidden={!@rh? && !@authenticated}>
        <p hidden={!@ret}>
          <%= if @ret do %>
            <TokenDisplay.price amount={elem(@ret, 0)} unit={elem(@ret, 1)} />
            <UsdValue.usd amount={elem(@ret, 0)} rate={@rate} />
            comes back to your wallet now. The tokens this bid has bought are yours to claim after the auction.
          <% end %>
        </p>
        <ol
          class="bid-steps"
          role="list"
          aria-label="Getting your money back"
          hidden={!(recording?(@review) || @recorded)}
        >
          <li data-step="record">
            <span>Record the new price</span><.step_state state={record_state(@steps, @recorded)} />
          </li>
          <li data-step="exit">
            <span>Send your unspent money back</span><.step_state state={return_state(@steps)} />
          </li>
        </ol>
        <p role="status" aria-live="polite" hidden={!@early_msg}>
          <TokenDisplay.marked :if={!@rh?} text={@early_msg || ""} tickers={@early_tickers} />
          <span :if={@rh?}>{@early_msg}</span>
        </p>
        <.paid_to id={@id <> "-paid-to"} owner={@paid_to} chain={Atom.to_string(@chain)} />
        <p class="bid-notice" role="status" hidden={!@press_note}>{@press_note}</p>
        <SwapForm.wallet_step
          id={@id <> "-sender"}
          next_step={@next_step}
          steps={@steps}
          signer={@review && @review.signer}
          chain_name={@review && @review.chain.name}
          mismatch={@mismatch}
          check_event="check_again"
          target={@myself}
        />
      </div>
    </div>
    """
  end

  def render(%{chain: :robinhood} = assigns) do
    steps = steps(assigns)
    key = settle_key(assigns)

    assigns =
      assign(assigns,
        steps: steps,
        next_step: rh_next_step(assigns, steps, key),
        open: !!(key || assigns.review),
        paid_to: payee(assigns),
        progress:
          rh_progress_copy(steps, assigns.settled, assigns.prepared, assigns.token_symbol),
        tickers: rh_tickers(assigns.prepared, assigns.token_symbol),
        claimed: rh_claimed(assigns.settled),
        returned: !assigns.graduated? and settled_bid?(assigns.bid)
      )

    ~H"""
    <div id={@id} class="bid-settlement-row" phx-hook="OnchainSteps" data-onchain-prepare>
      <p class="launch-wallet-settled" role="status" hidden={!@returned}>
        {copy(:robinhood, :failed_bid_returned)}
      </p>
      <.link
        :if={@stake_path && (@claimed || (@graduated? && settled_bid?(@bid)))}
        navigate={@stake_path}
        class="rg-button rg-button--secondary"
      >
        Memestock {@token_symbol}
      </.link>
      <section
        id={"#{@id}-review"}
        class="bid-review"
        aria-label={"Settle bid ##{@bid["bid_id"]}"}
        hidden={!@open}
      >
        <.rh_summary
          id={@id <> "-summary"}
          prepared={@prepared}
          token_symbol={@token_symbol}
          rate={@usd_rate}
          owner={@bid["owner"]}
          chain={@review && @review.chain}
        />
        <.review_footer
          id={@id}
          steps={@steps}
          next_step={@next_step}
          tickers={@tickers}
          notice={@notice}
          progress={@progress}
          paid_to={@paid_to}
          chain_str="robinhood"
          press_note={@press_note}
          review={@review}
          mismatch={@mismatch}
          target={@myself}
        />
      </section>
    </div>
    """
  end

  def render(assigns) do
    auction = assigns.position.auction
    action = action(assigns.position, auction)
    steps = steps(assigns)

    assigns =
      assign(assigns,
        auction: auction,
        action: action,
        standing: standing(assigns.position, auction),
        rate: assigns.usd_rate.result,
        steps: steps,
        next_step: base_next_step(assigns, steps, action),
        paid_to: payee(assigns),
        claimed: base_claimed(assigns.settled, assigns.position),
        progress: base_progress_copy(steps, assigns.settled, auction),
        tickers: base_tickers(auction)
      )

    ~H"""
    <article id={@id} class="bid-settlement" phx-hook="OnchainSteps" data-onchain-prepare>
      <header class="bid-settlement__head">
        <Regent.Primitives.status tone={elem(@standing, 1)}>
          {elem(@standing, 0)}
        </Regent.Primitives.status>
        <span class="bid-settlement__updated">Updated {display_time(@position.updated_at)}</span>
      </header>
      <dl class="bid-settlement__facts">
        <div>
          <dt>Your bid</dt>
          <dd>
            <TokenDisplay.price amount={@position.amount} unit={@auction.quote_token_symbol} />
            <UsdValue.usd amount={@position.amount} rate={@rate} />
          </dd>
        </div>
        <div>
          <dt>Max price</dt>
          <dd>
            <TokenDisplay.price amount={@position.max_price} unit={@auction.quote_token_symbol} />
            <UsdValue.usd amount={@position.max_price} rate={@rate} per="per token" />
          </dd>
        </div>
        <div :if={@position.currency_refunded}>
          <dt>Returned</dt>
          <dd>
            <TokenDisplay.price
              amount={@position.currency_refunded}
              unit={@auction.quote_token_symbol}
            />
            <UsdValue.usd amount={@position.currency_refunded} rate={@rate} />
          </dd>
        </div>
        <div :if={positive?(@position.tokens_filled)}>
          <dt>Tokens won</dt>
          <dd>
            <TokenDisplay.tokens amount={@position.tokens_filled} unit={@auction.token_symbol} />
          </dd>
        </div>
        <div :if={positive?(@position.tokens_claimed)}>
          <dt>Tokens claimed</dt>
          <dd>
            <TokenDisplay.tokens amount={@position.tokens_claimed} unit={@auction.token_symbol} />
          </dd>
        </div>
        <div>
          <dt>Wallet</dt>
          <dd>
            <Regent.Primitives.address
              id={"#{@id}-owner"}
              address={@position.owner_address}
              variant="compact"
            />
          </dd>
        </div>
      </dl>
      <p
        :for={reason <- reasons(@position, @market, @auction)}
        class="bid-settlement__note"
        role="status"
      >
        <TokenDisplay.marked text={reason} tickers={@tickers} />
      </p>
      <p
        class="bid-settlement__note"
        hidden={!(@auction.state == :failed && @position.status == :returnable)}
      >
        The auction for <span class="ticker">{@auction.token_symbol}</span>
        did not meet its minimum raise, so your whole bid comes back in
        <span class="ticker">{@auction.quote_token_symbol}</span>
        to the wallet above.
      </p>
      <.link :if={@stake_path && @claimed} navigate={@stake_path} class="rg-button rg-button--primary">
        {if @auction.kind == :agent, do: "Revstake", else: "Memestock"} {@auction.token_symbol}
      </.link>
      <p :if={@action && !@authenticated} class="bid-empty">Sign in to settle this bid.</p>
      <section
        id={"#{@id}-review"}
        class="bid-review"
        aria-label="Settlement"
        hidden={!(@authenticated && (@action || @review))}
      >
        <.base_summary
          id={@id <> "-summary"}
          prepared={@prepared}
          rate={@rate}
          position={@position}
          chain={@review && @review.chain}
        />
        <.review_footer
          id={@id}
          steps={@steps}
          next_step={@next_step}
          tickers={@tickers}
          notice={@notice}
          progress={@progress}
          paid_to={@paid_to}
          chain_str="base"
          press_note={@press_note}
          review={@review}
          mismatch={@mismatch}
          target={@myself}
        />
      </section>
    </article>
    """
  end

  defp review_footer(assigns) do
    ~H"""
    <ol class="bid-steps" role="list" aria-label="Settlement progress" hidden={@steps == []}>
      <li :for={step <- @steps} data-step={step.name}>
        <span><TokenDisplay.marked text={step.label} tickers={@tickers} /></span>
        <.step_state state={chip(step, @next_step)} />
      </li>
    </ol>
    <p class="bid-notice" role="status" hidden={!@notice}>{@notice}</p>
    <p class="bid-progress__status" role="status" aria-live="polite" hidden={!@progress}>
      <TokenDisplay.marked text={@progress || ""} tickers={@tickers} />
    </p>
    <.paid_to id={@id <> "-paid-to"} owner={@paid_to} chain={@chain_str} />
    <p class="bid-notice" role="status" hidden={!@press_note}>{@press_note}</p>
    <SwapForm.wallet_step
      id={@id <> "-sender"}
      next_step={@next_step}
      steps={@steps}
      signer={@review && @review.signer}
      chain_name={@review && @review.chain.name}
      mismatch={@mismatch}
      check_event="check_again"
      target={@target}
    />
    <Regent.Primitives.button
      type="button"
      phx-click="clear_settlement"
      phx-target={@target}
      variant="secondary"
      hidden={!finished?(@steps)}
    >
      Done
    </Regent.Primitives.button>
    """
  end

  defp base_summary(assigns) do
    ~H"""
    <dl class="bid-settlement__facts" aria-label="What you get" hidden={!@prepared}>
      <%= if @prepared do %>
        <div :if={@prepared.facts.currency_refunded}>
          <dt>You get back</dt>
          <dd>
            <TokenDisplay.price
              amount={@prepared.facts.currency_refunded}
              unit={@prepared.facts.currency_symbol}
            />
            <UsdValue.usd amount={@prepared.facts.currency_refunded} rate={@rate} />
          </dd>
        </div>
        <div :if={@prepared.facts.tokens_claimed || @prepared.facts.tokens_filled}>
          <dt>You get</dt>
          <dd>
            <TokenDisplay.tokens
              amount={@prepared.facts.tokens_claimed || @prepared.facts.tokens_filled}
              unit={@prepared.facts.token_symbol}
            />
          </dd>
        </div>
        <div>
          <dt>Receiving wallet</dt>
          <dd>
            <Regent.Primitives.address
              id={"#{@id}-owner"}
              address={@position.owner_address}
              variant="compact"
            />
          </dd>
        </div>
        <div>
          <dt>Network</dt><dd>{@chain && @chain.name}</dd>
        </div>
      <% end %>
    </dl>
    """
  end

  defp rh_summary(assigns) do
    ~H"""
    <p class="bid-settlement__note" hidden={!(@prepared && !@prepared.facts.graduated)}>
      <%= if @prepared && !@prepared.facts.graduated do %>
        The auction for <span class="ticker">{@token_symbol}</span>
        did not meet its minimum raise, so your whole bid comes back in <span class="ticker">{@prepared.facts.stock_symbol}</span>.
      <% end %>
    </p>
    <dl class="bid-settlement__facts" aria-label="What you get" hidden={!@prepared}>
      <%= if @prepared do %>
        <div :if={@prepared.facts.stock_refunded}>
          <dt>You get back</dt>
          <dd>
            <TokenDisplay.price
              amount={@prepared.facts.stock_refunded}
              unit={@prepared.facts.stock_symbol}
            />
            <UsdValue.usd amount={@prepared.facts.stock_refunded} rate={@rate} />
          </dd>
        </div>
        <div :if={positive?(@prepared.facts.tokens_claimed || @prepared.facts.tokens_filled)}>
          <dt>You get</dt>
          <dd>
            <TokenDisplay.tokens
              amount={@prepared.facts.tokens_claimed || @prepared.facts.tokens_filled}
              unit={@token_symbol}
            />
          </dd>
        </div>
        <div>
          <dt>Final price</dt>
          <dd>
            <TokenDisplay.price
              amount={@prepared.facts.final_price}
              unit={@prepared.facts.stock_symbol}
            />
            <UsdValue.usd amount={@prepared.facts.final_price} rate={@rate} per="per token" />
          </dd>
        </div>
        <div>
          <dt>Receiving wallet</dt>
          <dd>
            <Regent.Primitives.address id={"#{@id}-owner"} address={@owner} variant="compact" />
          </dd>
        </div>
        <div>
          <dt>Network</dt><dd>{@chain && @chain.name}</dd>
        </div>
      <% end %>
    </dl>
    """
  end

  attr :id, :string, required: true
  attr :owner, :string, default: nil
  attr :chain, :string, default: "base"

  def paid_to(assigns) do
    ~H"""
    <p role="status" hidden={!@owner}>
      <%= if @owner do %>
        This bid pays out to
        <Regent.Primitives.address id={@id} address={@owner} chain={@chain} variant="compact" />, the wallet that placed it.
      <% end %>
    </p>
    """
  end

  @impl true
  def handle_event("onchain_active_wallet", params, socket),
    do: {:noreply, socket |> OnchainSteps.take_active(params) |> followed() |> offer()}

  def handle_event("prepare_and_send", %{"form" => _}, socket) do
    case prepared_now(socket) do
      {:ok, %{assigns: %{review: %{steps: [%{step: first} | _]} = review}} = socket} ->
        {:reply, %{review: review, send: first}, socket}

      {:error, socket} ->
        {:reply, %{}, socket}
    end
  end

  def handle_event("step_sent", params, socket), do: {:noreply, OnchainSteps.sent(socket, params)}

  def handle_event("step_failed", params, socket) do
    {flow, net} =
      if socket.assigns.chain == :robinhood,
        do: {:robinhood_bid_settlement, RobinhoodLab.network_name(RobinhoodLab.chain_id())},
        else: {:bid_settlement, "Base"}

    {:noreply, OnchainSteps.failed(socket, params, flow, net)}
  end

  def handle_event("check_again", %{"hash" => hash}, socket) when is_binary(hash),
    do: {:noreply, OnchainSteps.check_again(socket, hash)}

  def handle_event("clear_settlement", _params, socket) do
    socket = socket |> assign(settled: nil, notice: nil) |> withdrawn()
    socket = if socket.assigns.chain == :base, do: refreshed(socket), else: socket
    {:noreply, offer(socket)}
  end

  @impl true
  def handle_async(:prepare, {:ok, {key, result}}, socket) do
    socket = assign(socket, preparing: nil)

    if key == settle_key(socket.assigns),
      do: {:noreply, reviewed(socket, key, result)},
      else: {:noreply, prepare_when_ready(socket)}
  end

  def handle_async(:prepare, {:exit, _}, socket),
    do: {:noreply, assign(socket, preparing: nil, notice: @generic)}

  def handle_async(:early, {:ok, {signer, {status, prepared}}}, socket) do
    socket = assign(socket, checking: false, checked_at: System.monotonic_time(:second))

    cond do
      signer != socket.assigns.signer ->
        {:noreply, socket |> assign(checked_at: nil) |> early_check()}

      status == :refused ->
        {:noreply,
         assign(socket,
           status: :refused,
           notice: refusal_copy(socket.assigns, OnchainSteps.refusal(prepared)),
           carried_note: nil
         )}

      held?(socket.assigns) ->
        {:noreply, assign(socket, status: status)}

      true ->
        {:noreply,
         socket |> assign(status: status, notice: nil) |> offered({status, signer}, prepared)}
    end
  end

  def handle_async(:early, {:exit, _}, socket) do
    {:noreply,
     assign(socket,
       status: :refused,
       checking: false,
       checked_at: System.monotonic_time(:second),
       notice: @generic
     )}
  end

  def handle_async({:onchain_step, hash}, result, socket),
    do: {:noreply, OnchainSteps.checked(socket, hash, result, &confirmed/2, &step_reverted/2)}

  def handle_async({:result, hash}, result, socket),
    do: {:noreply, settled(socket, hash, OnchainSteps.receipt_logs(result))}

  defp prepare_when_ready(%{assigns: assigns} = socket) do
    key = settle_key(assigns)

    cond do
      is_nil(key) or assigns.preparing or held?(assigns) -> socket
      assigns.prepared_for in [key, {:refused, key}] -> socket
      true -> start_prepare(socket, key)
    end
  end

  defp prepared_now(%{assigns: %{review: %{}}} = socket), do: {:ok, socket}

  defp prepared_now(socket) do
    case settle_key(socket.assigns) do
      nil ->
        {:error, socket}

      key ->
        result = call_prepare(socket.assigns, key, OnchainSteps.opts(socket))
        socket = reviewed(socket, key, result)
        if match?({:ok, _}, result), do: {:ok, socket}, else: {:error, socket}
    end
  end

  defp start_prepare(socket, key) do
    assigns = socket.assigns
    opts = OnchainSteps.opts(socket)

    socket
    |> assign(preparing: key)
    |> start_async(:prepare, fn -> {key, call_prepare(assigns, key, opts)} end)
  end

  defp call_prepare(%{chain: :robinhood} = assigns, {signer, _, _, _}, opts),
    do: StockBidSettlementActions.prepare(rh_request(assigns), signer, opts)

  defp call_prepare(_assigns, {signer, position_id, _}, opts),
    do: BidSettlementActions.prepare(position_id, signer, opts)

  defp settle_key(%{chain: :robinhood, early: false, ended: true, signer: signer, bid: bid})
       when is_binary(signer) do
    if !settled_bid?(bid),
      do: {signer, bid["bid_id"], bid["exited_block"], bid["tokens_filled_now"]}
  end

  defp settle_key(%{chain: :base, authenticated: true, signer: signer, position: pos})
       when is_binary(signer) do
    if action(pos, pos.auction), do: {signer, pos.id, pos.status}
  end

  defp settle_key(_), do: nil

  defp rh_request(%{auction: auction, bid: %{"bid_id" => bid_id}}),
    do: %{auction: auction, bid_id: bid_id}

  defp reviewed(socket, key, {:ok, prepared}) do
    signer = elem(key, 0)
    review = Review.new(socket.assigns.id, signer, prepared.chain, prepared.steps)

    socket
    |> assign(
      prepared_for: key,
      notice: nil,
      press_note: socket.assigns.carried_note,
      carried_note: nil
    )
    |> put_review(review, prepared)
    |> refresh_later()
  end

  defp reviewed(socket, key, {:error, error}),
    do:
      assign(socket,
        prepared_for: {:refused, key},
        notice: refusal_copy(socket.assigns, OnchainSteps.refusal(error)),
        carried_note: nil
      )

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

  defp refresh_later(%{assigns: %{review: %{id: review_id}}} = socket) do
    send_update_after(
      self(),
      __MODULE__,
      [id: socket.assigns.id, refresh_review: review_id],
      @refresh_ms
    )

    socket
  end

  defp refresh_later(socket), do: socket

  defp held?(%{review: nil}), do: false
  defp held?(%{early: true, review: r, presses: p}), do: started?(p, r) or not recording?(r)
  defp held?(%{review: r, presses: p}), do: started?(p, r)

  defp started?(presses, review),
    do: Enum.any?(review.steps, &OnchainSteps.entry(presses, review, &1.step))

  defp recording?(%{steps: [%{step: "record"}]}), do: true
  defp recording?(_), do: false

  defp early_check(%{assigns: assigns} = socket) do
    blocked_auth? =
      if assigns.chain == :robinhood,
        do: assigns.linked in [nil, :unread],
        else: !assigns.authenticated

    if blocked_auth? or assigns.checking or held?(assigns) or !early_due?(assigns),
      do: socket,
      else: start_early(socket)
  end

  defp early_due?(%{checked_at: nil}), do: true

  defp early_due?(%{checked_at: at}),
    do: System.monotonic_time(:second) - at >= @early_recheck_seconds

  defp start_early(%{assigns: assigns} = socket) do
    signer = assigns.signer
    offered = if assigns.review, do: :record
    opts = OnchainSteps.opts(socket)

    fun =
      if assigns.chain == :robinhood do
        req = Map.put(rh_request(assigns), :owner, assigns.bid["owner"])
        fn -> {signer, early_offer(:robinhood, req, signer, offered, opts)} end
      else
        pos = assigns.position
        fn -> {signer, early_offer(:base, pos, signer, offered, opts)} end
      end

    socket |> assign(checking: true) |> start_async(:early, fun)
  end

  defp early_offer(:robinhood, req, signer, offered, opts) do
    case StockBidSettlementActions.return_status(req) do
      {:ok, s} when s in [:now, :record] and is_binary(signer) and s != offered ->
        {s, StockBidSettlementActions.prepare(req, signer, opts)}

      {:ok, s} ->
        {s, nil}

      {:error, err} ->
        {:refused, err}
    end
  end

  defp early_offer(:base, pos, signer, offered, opts) do
    case BidSettlementActions.return_status(pos) do
      {:ok, s} when s in [:now, :record] and is_binary(signer) and s != offered ->
        {s, BidSettlementActions.prepare(pos.id, signer, opts)}

      {:ok, s} ->
        {s, nil}

      {:error, err} ->
        {:refused, err}
    end
  end

  defp offered(socket, _key, nil), do: assign(socket, carried_note: nil)

  defp offered(%{assigns: %{chain: :robinhood}} = socket, {status, signer}, result),
    do: reviewed(socket, {signer, socket.assigns.bid["bid_id"], status, nil}, result)

  defp offered(socket, {status, signer}, result),
    do: reviewed(socket, {signer, socket.assigns.position.id, status}, result)

  defp confirmed(socket, %{name: "record"}),
    do: socket |> assign(recorded: true, checked_at: nil) |> withdrawn() |> early_check()

  defp confirmed(socket, entry), do: OnchainSteps.read_receipt(socket, entry)

  defp step_reverted(socket, %{name: name} = entry) do
    sym =
      if socket.assigns.chain == :robinhood,
        do: socket.assigns.token_symbol,
        else: socket.assigns.position.auction.token_symbol

    note = reverted_copy(name, sym)

    OnchainSteps.rebuild_reverted(socket, entry, note, fn s ->
      s
      |> assign(carried_note: OnchainSteps.rebuilt_words(note), checked_at: nil)
      |> withdrawn()
      |> offer()
    end)
  end

  defp settled(socket, hash, logs) do
    with %{name: name, review: %{id: id}} <-
           Enum.find(Presses.shown(socket.assigns.presses), &(&1.hash == hash)),
         %{context: context} <- Map.get(socket.assigns.reviews, id) do
      apply_settled(socket, context, name, logs)
    else
      _ -> socket
    end
  end

  defp apply_settled(%{assigns: %{chain: :robinhood}} = socket, context, name, logs) do
    result = logs && StockBidSettlementActions.result(context, name, logs)
    send_update(RobinhoodStockBidComponent, id: socket.assigns.parent_id, refresh_bids: true)
    assign(socket, settled: result && Map.put(result, "step", name))
  end

  defp apply_settled(socket, context, name, logs) do
    result = logs && BidSettlementActions.result(context, name, logs)
    if result, do: LabProjection.project_settlement(context, name, result)
    socket |> assign(settled: result && Map.put(result, "step", name)) |> refreshed()
  end

  defp refreshed(socket) do
    send(self(), {:bid_settlement_changed, socket.assigns.position.id})
    socket
  end

  defp steps(%{review: %{} = review, prepared: prepared, presses: presses, chain: chain}),
    do:
      Enum.map(
        review.steps,
        &OnchainSteps.step(presses, review, &1.step, label(chain, &1.step, prepared))
      )

  defp steps(_), do: []
  defp reviewed_next(steps), do: Enum.find(steps, &(&1.state in [:ready, :reverted, :other]))
  defp base_next_step(%{review: %{}}, steps, _), do: reviewed_next(steps)
  defp base_next_step(_, _, nil), do: nil
  defp base_next_step(_, _, action), do: %{name: "settle", label: action}
  defp rh_next_step(%{review: %{}}, steps, _), do: reviewed_next(steps)
  defp rh_next_step(_, _, nil), do: nil
  defp rh_next_step(assigns, _, _), do: %{name: "settle", label: rh_offer_label(assigns)}

  defp rh_offer_label(%{
         graduated?: false,
         prepared: %{facts: %{stock_refunded: r, stock_symbol: s}}
       })
       when is_binary(r),
       do: refund_label(r, s)

  defp rh_offer_label(%{graduated?: false}), do: "Refund your stock"

  defp rh_offer_label(%{bid: %{"exited_block" => "0"}} = assigns),
    do: "Withdraw unspent #{rh_stock_sym(assigns)}"

  defp rh_offer_label(%{token_symbol: s}), do: "Claim #{s} to wallet"
  defp rh_stock_sym(%{prepared: %{facts: %{stock_symbol: s}}}), do: s
  defp rh_stock_sym(_), do: "your stock"

  defp early_next(%{review: %{}}, steps) do
    with %{} = step <- reviewed_next(steps), do: %{step | label: "Get my unspent money back"}
  end

  defp early_next(_, _), do: nil
  defp finished?([]), do: false
  defp finished?(steps), do: Enum.all?(steps, &(&1.state == :done))

  defp chip(%{state: :ready, name: n}, %{name: n}), do: "Ready"
  defp chip(%{state: :ready}, _), do: "Waiting"
  defp chip(%{state: s}, _) when s in [:sent, :stalled], do: "Sent"
  defp chip(%{state: :done}, _), do: "Confirmed"
  defp chip(%{state: :reverted}, _), do: "Reverted"
  defp chip(%{state: :other}, _), do: "Unresolved"

  defp record_state(steps, recorded) do
    case Enum.find(steps, &(&1.name == "record")) do
      nil -> if recorded, do: "Confirmed", else: "Waiting"
      step -> chip(step, reviewed_next(steps))
    end
  end

  defp return_state(steps) do
    case Enum.find(steps, &(&1.name == "exit")) do
      nil -> "Next"
      step -> chip(step, reviewed_next(steps))
    end
  end

  defp label(_, "record", _), do: "Record the new price"

  defp label(:robinhood, "exit", %{facts: %{graduated: false} = f}),
    do: refund_label(f.stock_refunded, f.stock_symbol)

  defp label(:robinhood, "exit", %{facts: f}), do: "Withdraw unspent #{f.stock_symbol}"
  defp label(:robinhood, "claim", _), do: "Claim tokens to wallet"

  defp label(:base, "exit", %{facts: %{graduated: false} = f}),
    do: refund_label(f.currency_refunded, f.currency_symbol)

  defp label(:base, "exit", %{facts: f}), do: "Withdraw unspent #{f.currency_symbol}"
  defp label(:base, "claim", %{facts: f}), do: "Claim #{f.token_symbol} to wallet"

  defp returning(:robinhood, %{facts: %{stock_refunded: r, stock_symbol: s}}) when is_binary(r),
    do: {r, s}

  defp returning(:base, %{facts: %{currency_refunded: r, currency_symbol: s}}) when is_binary(r),
    do: {r, s}

  defp returning(_, _), do: nil

  defp base_progress_copy(steps, settled, auction) do
    case Enum.filter(steps, &(&1.state in [:sent, :stalled, :other])) |> List.last() do
      %{state: :other} ->
        "That transaction is not the one this page prepared, so it can't be followed here. Check it in your wallet activity."

      %{state: :stalled} ->
        "Base has not confirmed this yet. Check again, or look in your wallet activity."

      %{name: "claim"} ->
        "Claiming your #{auction.token_symbol}…"

      %{name: _} ->
        "Sending your #{auction.quote_token_symbol} back…"

      nil ->
        base_settled_copy(settled, auction)
    end
  end

  defp rh_progress_copy(steps, settled, prepared, sym) do
    case Enum.filter(steps, &(&1.state in [:sent, :stalled, :other])) |> List.last() do
      %{state: :other} ->
        "That transaction is not the one this page prepared, so it can't be followed here. Check it in your wallet activity."

      %{state: :stalled} ->
        "Robinhood Chain has not confirmed this yet. Check again, or look in your wallet activity."

      %{name: "claim"} ->
        "Claiming your #{sym}…"

      %{name: _} ->
        "Sending your #{rh_stock_sym(%{prepared: prepared})} back…"

      nil ->
        rh_settled_copy(settled, prepared, sym)
    end
  end

  defp early_progress(chain, steps, settled) do
    {net, thing} =
      if chain == :robinhood, do: {"Robinhood Chain", "stock"}, else: {"Base", "money"}

    case Enum.filter(steps, &(&1.state in [:sent, :stalled, :other])) |> List.last() do
      %{state: :other} ->
        "That transaction is not the one this page prepared, so it can't be followed here. Check it in your wallet activity."

      %{state: :stalled} ->
        "#{net} has not confirmed this yet. Check again, or look in your wallet activity."

      %{name: "record"} ->
        "Recording the new price…"

      %{name: _} ->
        "Sending your #{thing} back…"

      nil ->
        settled && "Your unspent #{thing} is back in your wallet."
    end
  end

  defp base_settled_copy(%{"tokens_claimed_units" => t}, a),
    do: "#{TokenDisplay.short(t)} #{a.token_symbol} tokens were delivered to your wallet."

  defp base_settled_copy(%{"currency_refunded_units" => r}, a),
    do: "#{TokenDisplay.short(r)} #{a.quote_token_symbol} was returned to your wallet."

  defp base_settled_copy(_, _), do: nil

  defp rh_settled_copy(%{"tokens_claimed_units" => t}, _, sym),
    do: "#{TokenDisplay.short(t)} #{sym} tokens were delivered to your wallet."

  defp rh_settled_copy(%{"stock_refunded_units" => r}, p, _),
    do: "#{TokenDisplay.short(r)} #{rh_stock_sym(%{prepared: p})} was returned to your wallet."

  defp rh_settled_copy(_, _, _), do: nil

  defp reverted_copy("record", _),
    do: "Recording the price did not go through. Only the network fee was spent."

  defp reverted_copy("claim", sym),
    do: "That claim did not go through, so no #{sym} moved. Only the network fee was spent."

  defp reverted_copy(_, _),
    do: "That did not go through, so nothing came back. Only the network fee was spent."

  defp payee(%{chain: :robinhood, signer: s, bid: %{"owner" => owner}}) when is_binary(s),
    do: if(Address.equal?(s, owner), do: nil, else: owner)

  defp payee(%{signer: s, position: %{owner_address: owner}}) when is_binary(s),
    do: if(Address.equal?(s, owner), do: nil, else: owner)

  defp payee(_), do: nil

  defp line({:minimum, raised}, auction) do
    missing = String.to_integer(auction.required_currency_raised) - raised
    {:minimum, Rpc.format_units(max(missing, 0), auction.quote_token_decimals)}
  end

  defp line(status, _) when status in [:now, :record, :buying], do: status
  defp line(_, _), do: nil

  defp stake_path(%{state: :graduated, id: id} = auction) do
    if match?({:ok, %{}}, Regents.Autolaunch.get_public_token_by_auction(id)),
      do: Paths.token_stake(auction)
  end

  defp stake_path(_), do: nil
  defp base_claimed(%{"tokens_claimed_units" => t}, _), do: t
  defp base_claimed(_, %{tokens_claimed: t}), do: if(positive?(t), do: t)
  defp rh_claimed(%{"tokens_claimed_units" => t}), do: t
  defp rh_claimed(_), do: nil

  defp settled_bid?(%{"exited_block" => exited, "tokens_filled_now" => "0"}), do: exited != "0"
  defp settled_bid?(_), do: false

  defp action(%{status: :returnable} = pos, %{state: :failed, quote_token_symbol: s}),
    do: refund_label(pos.amount, s)

  defp action(%{status: :returnable} = pos, a),
    do:
      if(spent?(pos),
        do: "Claim #{a.token_symbol}",
        else: "Withdraw unspent #{a.quote_token_symbol}"
      )

  defp action(%{status: :claimable}, %{token_symbol: s}), do: "Claim #{s}"
  defp action(_, _), do: nil

  defp standing(%{status: :active}, _), do: {"In the auction", "neutral"}
  defp standing(%{status: :returnable}, %{state: :failed}), do: {"Refund ready", "info"}

  defp standing(%{status: :returnable} = pos, _),
    do: if(spent?(pos), do: {"Ready to claim", "info"}, else: {"Ready to withdraw", "info"})

  defp standing(%{status: :claimable}, _), do: {"Ready to claim", "info"}
  defp standing(%{status: :awaiting_claim}, _), do: {"Claim opens soon", "neutral"}
  defp standing(%{status: s}, _) when s in [:returned, :claimed], do: {"Completed", "success"}

  def spent?(%{status: :returnable, max_price: max, auction: %{state: :graduated} = auction}) do
    dec = auction.quote_token_decimals

    with {:ok, max} <- BidActions.price_q96(max, dec),
         {:ok, price} <- BidActions.price_q96(auction.current_clearing_price, dec),
         do: max > price,
         else: (_ -> false)
  end

  def spent?(_), do: false

  def settle_label(%{status: :returnable, auction: %{state: :failed} = a} = pos),
    do: refund_label(pos.amount, a.quote_token_symbol)

  def settle_label(%{status: :returnable, auction: a} = pos),
    do: if(spent?(pos), do: "Claim #{a.token_symbol}", else: "Withdraw")

  def settle_label(%{status: :claimable, auction: a}), do: "Claim #{a.token_symbol}"
  def settle_label(_), do: nil

  def refund_label(amount, symbol), do: "Refund #{TokenDisplay.short(amount)} #{symbol}"

  defp market(%{auction: %{id: id}}) do
    case Regents.Autolaunch.get_auction_reading(id, actor: nil) do
      {:ok, %{market: market}} -> market
      {:ok, nil} -> nil
    end
  end

  defp reasons(%{status: :active}, %{end_block: b}, _), do: ["Bidding ends at block #{b}."]
  defp reasons(%{status: :active}, _, _), do: ["Bidding has not ended on this auction."]

  defp reasons(%{status: :awaiting_claim}, %{claim_block: b}, _),
    do: ["Tokens can be claimed from block #{b}."]

  defp reasons(%{status: :returned, currency_refunded: "0"}, _, _),
    do: ["Your bid was fully spent; nothing to return."]

  defp reasons(_, _, _), do: []

  defp positive?(v) when is_binary(v) and v != "", do: Decimal.gt?(Decimal.new(v), 0)
  defp positive?(_), do: false

  defp base_tickers(a), do: [a.token_symbol, a.quote_token_symbol]
  defp rh_tickers(%{facts: %{stock_symbol: s}}, sym), do: [s, sym]
  defp rh_tickers(_, sym), do: [sym]

  defp copy(:base, :chain_unavailable) do
    if Lab.test_chain?(),
      do: "The Base fork could not be read just now. Check that it is still running.",
      else: @chain_copy.base.chain_unavailable
  end

  defp copy(chain, reason),
    do: Map.get(@chain_copy[chain], reason) || Map.get(@shared_copy, reason, @generic)

  defp refusal_copy(%{early: true}, :price_history_long), do: @early_history_long
  defp refusal_copy(%{chain: chain}, reason), do: copy(chain, reason)

  defp assign_usd_rate(%{assigns: %{position: %{auction: %{id: id}}, usd_rate_for: id}} = socket),
    do: socket

  defp assign_usd_rate(%{assigns: %{position: %{auction: auction}}} = socket) do
    socket
    |> assign(:usd_rate_for, auction.id)
    |> UsdValue.assign_rate(:usd_rate, :base, fn -> {:ok, %{usd_rate: UsdValue.rate(auction)}} end)
  end
end
