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
  alias RegentsWeb.Autolaunch.{BidComponent, OnchainSteps, Paths, TokenDisplay, UsdValue}
  alias RegentsWeb.Autolaunch.Components.{AuctionBook, SwapForm}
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

  def update(%{refresh_review: id}, socket) do
    case socket.assigns.review do
      %{id: ^id} = r ->
        {:ok,
         if(started?(socket.assigns.presses, r),
           do: socket,
           else: socket |> withdrawn() |> assign(checked_at: nil) |> offer()
         )}

      _ ->
        {:ok, socket}
    end
  end

  def update(assigns, socket) do
    chain = Map.get(assigns, :chain, socket.assigns.chain)

    {:ok,
     socket
     |> assign(assigns)
     |> assign(chain: chain)
     |> assign_new(:early, fn -> false end)
     |> init_chain_assigns(chain, assigns)
     |> OnchainSteps.adopt()
     |> followed()
     |> offer()}
  end

  defp init_chain_assigns(s, :robinhood, _),
    do: s |> assign_new(:ended, fn -> false end) |> assign_new(:stake_path, fn -> nil end)

  defp init_chain_assigns(s, :base, assigns) do
    s
    |> assign_new(:market, fn -> market(assigns.position) end)
    |> assign(:stake_path, stake_path(assigns.position.auction))
    |> assign_usd_rate()
  end

  defp take_account(s, account),
    do: OnchainSteps.take_account(s, account, &(&1 |> followed() |> offer()))

  defp followed(socket) do
    %{linked: linked, active: active} = socket.assigns
    signer = OnchainSteps.signer(linked, active)
    socket = assign(socket, mismatch: OnchainSteps.mismatch_note(linked, active))

    if signer == socket.assigns.signer,
      do: socket,
      else: socket |> assign(signer: signer, checked_at: nil) |> reviewed_for_signer(signer)
  end

  defp reviewed_for_signer(%{assigns: %{review: %{signer: s}}} = socket, s), do: socket
  defp reviewed_for_signer(%{assigns: %{review: nil}} = socket, _), do: socket
  defp reviewed_for_signer(socket, _), do: withdrawn(socket)
  defp withdrawn(socket), do: socket |> assign(prepared_for: nil) |> put_review(nil, nil)
  defp offer(%{assigns: %{early: true}} = s), do: early_check(s)
  defp offer(s), do: prepare_when_ready(s)

  @impl true
  def render(%{early: true} = assigns) do
    rh? = assigns.chain == :robinhood
    auction = if rh?, do: assigns.launch, else: assigns.position.auction
    steps = steps(assigns)
    rate = if rh?, do: assigns.usd_rate, else: assigns.usd_rate.result

    assigns =
      assign(assigns,
        rh?: rh?,
        rate: rate,
        auction: auction,
        line: line(assigns.status, auction),
        steps: steps,
        next_step: early_next(assigns, steps),
        paid_to: payee(assigns),
        ret: returning(assigns.chain, assigns.prepared),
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
    stock_sym = rh_stock_sym(assigns)

    assigns =
      assign(assigns,
        steps: steps,
        next_step: next_step(assigns, steps, key && rh_offer_label(assigns)),
        open: !!(key || assigns.review),
        paid_to: payee(assigns),
        progress:
          progress_copy(:robinhood, steps, assigns.settled, assigns.token_symbol, stock_sym),
        tickers: rh_tickers(assigns.prepared, assigns.token_symbol),
        claimed: match?(%{"tokens_claimed_units" => _}, assigns.settled),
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
        <.summary
          id={@id <> "-summary"}
          chain={:robinhood}
          prepared={@prepared}
          token_symbol={@token_symbol}
          rate={@usd_rate}
          owner={@bid["owner"]}
          chain_info={@review && @review.chain}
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
        next_step: next_step(assigns, steps, action),
        paid_to: payee(assigns),
        claimed: base_claimed(assigns.settled, assigns.position),
        progress:
          progress_copy(
            :base,
            steps,
            assigns.settled,
            auction.token_symbol,
            auction.quote_token_symbol
          ),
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
          <dt>Tokens won</dt><dd>
            <TokenDisplay.tokens amount={@position.tokens_filled} unit={@auction.token_symbol} />
          </dd>
        </div>
        <div :if={positive?(@position.tokens_claimed)}>
          <dt>Tokens claimed</dt><dd>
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
        <.summary
          id={@id <> "-summary"}
          chain={:base}
          prepared={@prepared}
          token_symbol={@auction.token_symbol}
          rate={@rate}
          owner={@position.owner_address}
          chain_info={@review && @review.chain}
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

  defp summary(assigns) do
    assigns = assign(assigns, summary_fields(assigns))

    ~H"""
    <p :if={@rh?} class="bid-settlement__note" hidden={!(@f && !@f.graduated)}>
      <%= if @f && !@f.graduated do %>
        The auction for <span class="ticker">{@token_symbol}</span>
        did not meet its minimum raise, so your whole bid comes back in <span class="ticker">{@cur_sym}</span>.
      <% end %>
    </p>
    <dl class="bid-settlement__facts" aria-label="What you get" hidden={!@f}>
      <%= if @f do %>
        <div :if={@refund}>
          <dt>You get back</dt>
          <dd>
            <TokenDisplay.price amount={@refund} unit={@cur_sym} />
            <UsdValue.usd amount={@refund} rate={@rate} />
          </dd>
        </div>
        <div :if={@show_tokens?}>
          <dt>You get</dt><dd><TokenDisplay.tokens amount={@tokens} unit={@tok_sym} /></dd>
        </div>
        <div :if={@rh?}>
          <dt>Final price</dt>
          <dd>
            <TokenDisplay.price amount={@f.final_price} unit={@cur_sym} />
            <UsdValue.usd amount={@f.final_price} rate={@rate} per="per token" />
          </dd>
        </div>
        <div>
          <dt>Receiving wallet</dt>
          <dd>
            <Regent.Primitives.address id={"#{@id}-owner"} address={@owner} variant="compact" />
          </dd>
        </div>
        <div>
          <dt>Network</dt><dd>{@chain_info && @chain_info.name}</dd>
        </div>
      <% end %>
    </dl>
    """
  end

  defp summary_fields(%{chain: :robinhood, prepared: p, token_symbol: sym}) do
    f = p && p.facts
    tokens = f && (f.tokens_claimed || f.tokens_filled)

    [
      rh?: true,
      f: f,
      refund: f && f.stock_refunded,
      cur_sym: f && f.stock_symbol,
      tok_sym: sym,
      tokens: tokens,
      show_tokens?: positive?(tokens)
    ]
  end

  defp summary_fields(%{prepared: p}) do
    f = p && p.facts
    tokens = f && (f.tokens_claimed || f.tokens_filled)

    [
      rh?: false,
      f: f,
      refund: f && f.currency_refunded,
      cur_sym: f && f.currency_symbol,
      tok_sym: f && f.token_symbol,
      tokens: tokens,
      show_tokens?: !!tokens
    ]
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

  def handle_event("clear_settlement", _, socket) do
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

  def handle_async(:early, {:exit, _}, socket),
    do:
      {:noreply,
       assign(socket,
         status: :refused,
         checking: false,
         checked_at: System.monotonic_time(:second),
         notice: @generic
       )}

  def handle_async({:onchain_step, hash}, result, socket),
    do: {:noreply, OnchainSteps.checked(socket, hash, result, &confirmed/2, &step_reverted/2)}

  def handle_async({:result, hash}, result, socket),
    do: {:noreply, settled(socket, hash, OnchainSteps.receipt_logs(result))}

  defp prepare_when_ready(%{assigns: a} = socket) do
    key = settle_key(a)

    cond do
      is_nil(key) or a.preparing or held?(a) -> socket
      a.prepared_for in [key, {:refused, key}] -> socket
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

  defp call_prepare(%{chain: :robinhood} = a, {signer, _, _, _}, opts),
    do: StockBidSettlementActions.prepare(rh_request(a), signer, opts)

  defp call_prepare(_, {signer, pos_id, _}, opts),
    do: BidSettlementActions.prepare(pos_id, signer, opts)

  defp settle_key(%{chain: :robinhood, early: false, ended: true, signer: s, bid: b})
       when is_binary(s),
       do: if(!settled_bid?(b), do: {s, b["bid_id"], b["exited_block"], b["tokens_filled_now"]})

  defp settle_key(%{chain: :base, authenticated: true, signer: s, position: pos})
       when is_binary(s),
       do: if(action(pos, pos.auction), do: {s, pos.id, pos.status})

  defp settle_key(_), do: nil
  defp rh_request(%{auction: a, bid: %{"bid_id" => id}}), do: %{auction: a, bid_id: id}

  defp reviewed(socket, key, {:ok, prepared}) do
    review = Review.new(socket.assigns.id, elem(key, 0), prepared.chain, prepared.steps)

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

  defp reviewed(socket, key, {:error, err}),
    do:
      assign(socket,
        prepared_for: {:refused, key},
        notice: refusal_copy(socket.assigns, OnchainSteps.refusal(err)),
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
      |> then(&if(review, do: Map.put(&1, review.id, prepared), else: &1))

    assign(socket, reviews: reviews)
  end

  defp refresh_later(%{assigns: %{review: %{id: id}}} = socket) do
    send_update_after(
      self(),
      __MODULE__,
      [id: socket.assigns.id, refresh_review: id],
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

  defp early_check(%{assigns: a} = socket) do
    blocked? = if a.chain == :robinhood, do: a.linked in [nil, :unread], else: !a.authenticated

    if blocked? or a.checking or held?(a) or !early_due?(a),
      do: socket,
      else: start_early(socket)
  end

  defp early_due?(%{checked_at: nil}), do: true

  defp early_due?(%{checked_at: at}),
    do: System.monotonic_time(:second) - at >= @early_recheck_seconds

  defp start_early(%{assigns: a} = socket) do
    {signer, offered, opts} = {a.signer, if(a.review, do: :record), OnchainSteps.opts(socket)}

    {mod, arg, prep_arg} =
      if a.chain == :robinhood do
        req = Map.put(rh_request(a), :owner, a.bid["owner"])
        {StockBidSettlementActions, req, req}
      else
        {BidSettlementActions, a.position, a.position.id}
      end

    socket
    |> assign(checking: true)
    |> start_async(:early, fn ->
      {signer, early_offer(mod, arg, prep_arg, signer, offered, opts)}
    end)
  end

  defp early_offer(mod, arg, prep_arg, signer, offered, opts) do
    case mod.return_status(arg) do
      {:ok, s} when s in [:now, :record] and is_binary(signer) and s != offered ->
        {s, mod.prepare(prep_arg, signer, opts)}

      {:ok, s} ->
        {s, nil}

      {:error, err} ->
        {:refused, err}
    end
  end

  defp offered(s, _, nil), do: assign(s, carried_note: nil)

  defp offered(%{assigns: %{chain: :robinhood}} = s, {st, signer}, res),
    do: reviewed(s, {signer, s.assigns.bid["bid_id"], st, nil}, res)

  defp offered(s, {st, signer}, res), do: reviewed(s, {signer, s.assigns.position.id, st}, res)

  defp confirmed(s, %{name: "record"}),
    do: s |> assign(recorded: true, checked_at: nil) |> withdrawn() |> early_check()

  defp confirmed(s, entry), do: OnchainSteps.read_receipt(s, entry)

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
         %{context: ctx} <- Map.get(socket.assigns.reviews, id) do
      apply_settled(socket, ctx, name, logs)
    else
      _ -> socket
    end
  end

  defp apply_settled(%{assigns: %{chain: :robinhood}} = s, ctx, name, logs) do
    res = logs && StockBidSettlementActions.result(ctx, name, logs)
    send_update(BidComponent, id: s.assigns.parent_id, refresh_bids: true)
    assign(s, settled: res && Map.put(res, "step", name))
  end

  defp apply_settled(s, ctx, name, logs) do
    res = logs && BidSettlementActions.result(ctx, name, logs)
    if res, do: LabProjection.project_settlement(ctx, name, res)
    s |> assign(settled: res && Map.put(res, "step", name)) |> refreshed()
  end

  defp refreshed(s) do
    send(self(), {:bid_settlement_changed, s.assigns.position.id})
    s
  end

  defp steps(%{review: %{} = r, prepared: p, presses: ps, chain: c}),
    do: Enum.map(r.steps, &OnchainSteps.step(ps, r, &1.step, label(c, &1.step, p)))

  defp steps(_), do: []
  defp reviewed_next(steps), do: Enum.find(steps, &(&1.state in [:ready, :reverted, :other]))
  defp next_step(%{review: %{}}, steps, _), do: reviewed_next(steps)
  defp next_step(_, _, nil), do: nil
  defp next_step(_, _, label), do: %{name: "settle", label: label}

  defp rh_offer_label(%{
         graduated?: false,
         prepared: %{facts: %{stock_refunded: r, stock_symbol: s}}
       })
       when is_binary(r),
       do: refund_label(r, s)

  defp rh_offer_label(%{graduated?: false}), do: "Refund your stock"

  defp rh_offer_label(%{bid: %{"exited_block" => "0"}} = a),
    do: "Withdraw unspent #{rh_stock_sym(a)}"

  defp rh_offer_label(%{token_symbol: s}), do: "Claim #{s} to wallet"
  defp rh_stock_sym(%{prepared: %{facts: %{stock_symbol: s}}}), do: s
  defp rh_stock_sym(_), do: "your stock"

  defp early_next(%{review: %{}}, steps),
    do: with(%{} = step <- reviewed_next(steps), do: %{step | label: "Get my unspent money back"})

  defp early_next(_, _), do: nil
  defp finished?([]), do: false
  defp finished?(steps), do: Enum.all?(steps, &(&1.state == :done))

  defp chip(%{state: :ready, name: n}, %{name: n}), do: "Ready"
  defp chip(%{state: :ready}, _), do: "Waiting"
  defp chip(%{state: s}, _) when s in [:sent, :stalled], do: "Sent"
  defp chip(%{state: :done}, _), do: "Confirmed"
  defp chip(%{state: :reverted}, _), do: "Reverted"
  defp chip(%{state: :other}, _), do: "Unresolved"

  defp record_state(steps, recorded),
    do: step_chip(steps, "record", if(recorded, do: "Confirmed", else: "Waiting"))

  defp return_state(steps), do: step_chip(steps, "exit", "Next")

  defp step_chip(steps, name, fallback) do
    case Enum.find(steps, &(&1.name == name)) do
      nil -> fallback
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

  defp progress_copy(chain, steps, settled, tok_sym, quote_sym) do
    net = if chain == :robinhood, do: "Robinhood Chain", else: "Base"

    case Enum.filter(steps, &(&1.state in [:sent, :stalled, :other])) |> List.last() do
      %{state: :other} ->
        "That transaction is not the one this page prepared, so it can't be followed here. Check it in your wallet activity."

      %{state: :stalled} ->
        "#{net} has not confirmed this yet. Check again, or look in your wallet activity."

      %{name: "claim"} ->
        "Claiming your #{tok_sym}…"

      %{name: _} ->
        "Sending your #{quote_sym} back…"

      nil ->
        settled_copy(settled, tok_sym, quote_sym)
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

  defp settled_copy(%{"tokens_claimed_units" => t}, tok, _),
    do: "#{TokenDisplay.short(t)} #{tok} tokens were delivered to your wallet."

  defp settled_copy(%{"currency_refunded_units" => r}, _, q),
    do: "#{TokenDisplay.short(r)} #{q} was returned to your wallet."

  defp settled_copy(%{"stock_refunded_units" => r}, _, q),
    do: "#{TokenDisplay.short(r)} #{q} was returned to your wallet."

  defp settled_copy(_, _, _), do: nil

  defp reverted_copy("record", _),
    do: "Recording the price did not go through. Only the network fee was spent."

  defp reverted_copy("claim", sym),
    do: "That claim did not go through, so no #{sym} moved. Only the network fee was spent."

  defp reverted_copy(_, _),
    do: "That did not go through, so nothing came back. Only the network fee was spent."

  defp payee(%{chain: :robinhood, signer: s, bid: %{"owner" => o}}) when is_binary(s),
    do: if(Address.equal?(s, o), do: nil, else: o)

  defp payee(%{signer: s, position: %{owner_address: o}}) when is_binary(s),
    do: if(Address.equal?(s, o), do: nil, else: o)

  defp payee(_), do: nil

  defp line({:minimum, raised}, a) do
    missing = String.to_integer(a.required_currency_raised) - raised
    {:minimum, Rpc.format_units(max(missing, 0), a.quote_token_decimals)}
  end

  defp line(s, _) when s in [:now, :record, :buying], do: s
  defp line(_, _), do: nil

  defp stake_path(%{state: :graduated, id: id} = a) do
    if match?({:ok, %{}}, Regents.Autolaunch.get_public_token_by_auction(id)),
      do: Paths.token_stake(a)
  end

  defp stake_path(_), do: nil
  defp base_claimed(%{"tokens_claimed_units" => t}, _), do: t
  defp base_claimed(_, %{tokens_claimed: t}), do: if(positive?(t), do: t)
  defp settled_bid?(%{"exited_block" => e, "tokens_filled_now" => "0"}), do: e != "0"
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

  def spent?(%{status: :returnable, max_price: max, auction: %{state: :graduated} = a}) do
    with {:ok, m} <- BidActions.price_q96(max, a.quote_token_decimals),
         {:ok, p} <- BidActions.price_q96(a.current_clearing_price, a.quote_token_decimals),
         do: m > p,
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

  defp assign_usd_rate(%{assigns: %{position: %{auction: %{id: id}}, usd_rate_for: id}} = s),
    do: s

  defp assign_usd_rate(%{assigns: %{position: %{auction: a}}} = s),
    do:
      s
      |> assign(:usd_rate_for, a.id)
      |> UsdValue.assign_rate(:usd_rate, :base, fn -> {:ok, %{usd_rate: UsdValue.rate(a)}} end)
end
